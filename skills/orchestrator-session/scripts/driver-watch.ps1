#Requires -Version 7
# Watches the drivers of one or more repositories (separated by ';') and prints one line per
# repository only when it changes: Monitor runs it and each line is an event. It only reads
# .driver-status.json and .controller-state.json; never logs, diffs or transcripts.
param(
    [Parameter(Mandatory = $true)][string]$Repos,
    [ValidateRange(1, 3600)][int]$PollSeconds = 30,
    [ValidateRange(1, 86400)][int]$StaleSeconds = 180,
    [switch]$Once
)
$ErrorActionPreference = 'Stop'
# UTF-8 output: without it, whoever captures the output gets non-ASCII characters in the OEM code page.
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. "$PSScriptRoot\driver-common.ps1"

$liveStates = 'RUNNING', 'PAUSED', 'AWAITING'
$finalStates = 'DONE', 'BLOCKED', 'FAILED', 'STOPPED', 'STOPPED_MAX_ITERATIONS', 'DRIVER_DOWN'

# Seconds since the last heartbeat; $null if missing or not a date.
function Get-BeatAge($Stamp) {
    if (-not $Stamp) { return $null }
    try {
        # As in Test-DriverAlive: ConvertFrom-Json already returns [datetime] for ISO dates.
        $beat = if ($Stamp -is [datetime]) { $Stamp.ToUniversalTime() }
        else { [datetimeoffset]::Parse([string]$Stamp, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal).UtcDateTime }
    }
    catch { return $null }
    return [long][Math]::Max(0, [Math]::Floor(([datetime]::UtcNow - $beat).TotalSeconds))
}

# "<origin>: <reason>" on a single line, with the reason cut to 200 characters. The origin
# comes from the awaiting block; without it (pause and final states), from cause or the state itself.
function Get-Motive($Status) {
    $state = [string]$Status.globalStatus
    if ($state -ceq 'RUNNING') { return '' }
    $block = if ($state -ceq 'AWAITING') { $Status.awaiting } elseif ($state -ceq 'PAUSED') { $Status.paused }
    $reason = if ($block.reason) { [string]$block.reason } else { [string]$Status.reason }
    $reason = ($reason -replace '[\s\p{Cc}]+', ' ').Trim()
    if ($reason.Length -gt 200) { $reason = $reason.Substring(0, 200) }
    if (-not $reason) { return [string]$block.origin }
    $origin = if ($block.origin) { $block.origin } elseif ($Status.cause) { $Status.cause } else { $state }
    return "${origin}: $reason"
}

# Key decides whether the line changed; Line is what gets printed.
function New-Report($Repo, [string]$State, [string]$Total, [string]$Motive, [bool]$Terminal) {
    $line = "$($Repo.Name) | $State | level $($Repo.Completed)/$Total"
    if ($Motive) { $line += " | $Motive" }
    [pscustomobject]@{ Key = $line; Line = $line; Terminal = $Terminal }
}

# Current state of a repository, or $null if it is decided in a later round: the read
# failed, or the heartbeat is late with the PID alive and still within the grace period. No wait is
# indefinite: with no status, or an unreadable status, for more than StaleSeconds the repository
# ends in terminal NO_STATUS; once the grace period expires, in DRIVER_DOWN.
function Get-RepoReport($Repo) {
    $plans = Join-Path $Repo.Path 'docs\superpowers\plans'
    $statusFile = Join-Path $plans '.driver-status.json'
    $status = Read-JsonRetry $statusFile

    if (-not $status.globalStatus) {
        $now = [datetime]::UtcNow
        if (-not (Test-Path -LiteralPath $statusFile)) {
            $Repo.UnreadableSince = $null
            if ($null -eq $Repo.MissingSince) { $Repo.MissingSince = $now }
            return New-Report $Repo 'NO_STATUS' '?' '' (($now - $Repo.MissingSince).TotalSeconds -gt $StaleSeconds)
        }
        $Repo.MissingSince = $null
        if ($null -eq $Repo.UnreadableSince) { $Repo.UnreadableSince = $now }
        $expired = ($now - $Repo.UnreadableSince).TotalSeconds -gt $StaleSeconds
        # With -Once there is no later round: report in this one.
        if (-not ($expired -or $Once)) { return $null }
        return New-Report $Repo 'NO_STATUS' '?' 'unreadable status' $expired
    }
    $Repo.MissingSince = $null
    $Repo.UnreadableSince = $null

    $age = $null
    $down = $false
    $alive = $false
    if ($liveStates -ccontains $status.globalStatus) {
        $age = Get-BeatAge $status.driver.heartbeatAt
        $alive = Test-DriverAlive $status
        $down = -not $alive -or $null -eq $age -or $age -gt $StaleSeconds
        if ($down) {
            # The driver writes the final state right before exiting: reread before declaring it down.
            $again = Read-JsonRetry $statusFile
            if ($again.globalStatus -and $liveStates -cnotcontains $again.globalStatus) { $status = $again; $down = $false }
        }
    }

    # A late heartbeat with the PID alive may come from a machine that just resumed: before reporting,
    # wait one heartbeat interval plus 5 s. Without a valid heartbeatSeconds, 30 s is used, the driver's
    # default. With -Once or with the PID dead, report in this round.
    if (-not $down) { $Repo.StaleSince = $null }
    elseif ($alive -and -not $Once) {
        if ($null -eq $Repo.StaleSince) { $Repo.StaleSince = [datetime]::UtcNow }
        $beatEvery = $status.driver.heartbeatSeconds -as [int]
        if (-not ($beatEvery -gt 0)) { $beatEvery = 30 }
        $grace = [Math]::Max($PollSeconds, $beatEvery + 5)
        if (([datetime]::UtcNow - $Repo.StaleSince).TotalSeconds -lt $grace) { return $null }
    }

    # A missing checkpoint means 0 levels; an unreadable one keeps the last value read.
    $checkpointFile = Join-Path $plans '.controller-state.json'
    $checkpoint = Read-JsonRetry $checkpointFile
    if ($checkpoint) { $Repo.Completed = @(Get-CompletedLevels $checkpoint).Count }
    elseif (-not (Test-Path -LiteralPath $checkpointFile)) { $Repo.Completed = 0 }
    $total = if ($null -ne $status.totalLevels) { [string]$status.totalLevels } else { '?' }

    if ($down) {
        $processId = if ($status.driver.pid) { $status.driver.pid } else { '?' }
        $report = New-Report $Repo 'DRIVER_DOWN' $total "pid $processId" $true
        # The heartbeat age is shown but does not count as a change: it stays out of Key.
        $report.Line += ", heartbeat $(if ($null -ne $age) { $age } else { '?' }) s ago"
        return $report
    }
    $state = [string]$status.globalStatus
    return New-Report $Repo $state $total (Get-Motive $status) ($finalStates -ccontains $state)
}

$watched = @(foreach ($item in ($Repos -split ';')) {
        if (-not $item.Trim()) { continue }
        $path = Resolve-FullPath $item.Trim()
        [pscustomobject]@{
            Path = $path; Name = Split-Path -Leaf $path; Completed = '?'
            LastKey = $null; MissingSince = $null; UnreadableSince = $null; StaleSince = $null
        }
    })
if (-not $watched) {
    [Console]::Error.WriteLine('ERROR REPOS: -Repos contains no path.')
    exit 1
}

while ($true) {
    $pending = 0
    foreach ($repo in $watched) {
        $report = Get-RepoReport $repo
        if ($null -eq $report) { $pending++; continue }
        if ($report.Key -cne $repo.LastKey) {
            [Console]::Out.WriteLine($report.Line)
            [Console]::Out.Flush()
            $repo.LastKey = $report.Key
        }
        if (-not $report.Terminal) { $pending++ }
    }
    if ($Once -or $pending -eq 0) { exit 0 }
    Start-Sleep -Seconds $PollSeconds
}
