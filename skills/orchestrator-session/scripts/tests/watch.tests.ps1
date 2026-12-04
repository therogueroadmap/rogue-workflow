. "$PSScriptRoot\_assert.ps1"
$watch = "$PSScriptRoot\..\driver-watch.ps1"
$root = Join-Path ([IO.Path]::GetTempPath()) "orq-$([guid]::NewGuid().ToString('N'))"
function New-Repo([string]$Name, [string]$State, [int]$ProcId = $PID, [int]$BeatAgo = 0, $Awaiting = $null, $BeatEvery = $null) {
    $plans = "$root\$Name\docs\superpowers\plans"; New-Item -ItemType Directory -Force $plans | Out-Null
    if ($State) {
        $driver = @{ pid = $ProcId; processStartedAt = (Get-Process -Id $PID).StartTime.ToUniversalTime().ToString('o'); heartbeatAt = (Get-Date).ToUniversalTime().AddSeconds(-$BeatAgo).ToString('o') }
        if ($null -ne $BeatEvery) { $driver.heartbeatSeconds = $BeatEvery }
        @{ globalStatus = $State; totalLevels = 3; awaiting = $Awaiting; driver = $driver } | ConvertTo-Json -Depth 5 | Set-Content "$plans\.driver-status.json"
        Set-Content "$plans\.controller-state.json" '{"plan":"p.md","completed_levels":[0]}'
    }
    "$root\$Name"
}
function Once([string]$Repos) { (Invoke-Script $watch @('-Repos', $Repos, '-Once')).Out.Trim() }

Assert-True ((Once (New-Repo 'a' 'RUNNING')) -ceq 'a | RUNNING | level 1/3') 'running'
$o = Once (New-Repo 'b' 'AWAITING' $PID 0 @{ origin = 'BLOCKED'; reason = "the farewell`ntext is missing" })
Assert-True ($o -match '^b \| AWAITING \| level 1/3 \| BLOCKED: the farewell text is missing$') "awaiting $o"
Assert-True ((Once (New-Repo 'c' 'RUNNING' 999999)) -match 'DRIVER_DOWN.*pid 999999') 'dead pid'
Assert-True ((Once (New-Repo 'd' 'RUNNING' $PID 600)) -match 'DRIVER_DOWN.*heartbeat') 'stopped heartbeat'
Assert-True ((Once (New-Repo 'e' 'DONE' 999999 600)) -match '^e \| DONE ') 'finished is not down'
Assert-True ((Once (New-Repo 'f' $null)) -match '^f \| NO_STATUS') 'no status'
Assert-True (@((Once "$root\a;$root\e") -split "`r?`n").Count -eq 2) 'two repos'
$r = Invoke-Script $watch @('-Repos', "$root\c;$root\e", '-PollSeconds', '1')
Assert-True ($r.Code -eq 0 -and @($r.Out.Trim() -split "`r?`n").Count -eq 2) "exits when finished $($r.Out)"

# Loop tests: watching runs in a separate process, with bounded waits.
function Start-Watch([string]$Repos) {
    $info = [Diagnostics.ProcessStartInfo]::new('pwsh')
    foreach ($arg in '-NoProfile', '-File', $watch, '-Repos', $Repos, '-PollSeconds', '1') { $info.ArgumentList.Add($arg) }
    $info.RedirectStandardOutput = $true
    $info.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
    [Diagnostics.Process]::Start($info)
}
# Next watch line; $null if it ended or does not arrive within 20 s.
function Read-WatchLine($Process) {
    $task = $Process.StandardOutput.ReadLineAsync()
    if ($task.Wait(20000)) { $task.Result }
}
function Stop-Watch($Process) { if (-not $Process.HasExited) { $Process.Kill($true); $Process.WaitForExit() } }

# Late heartbeat with a live PID (no heartbeatSeconds) that renews within the grace period. The second
# repository is already finished: its line confirms the first one was evaluated with the late heartbeat.
$late = New-Repo 'g' 'RUNNING' $PID 600
$p = Start-Watch "$late;$root\e"
try {
    $first = Read-WatchLine $p
    Assert-True ($first -cmatch '^e \| DONE ') "late heartbeat is not reported immediately: $first"
    $null = New-Repo 'g' 'RUNNING'
    $next = Read-WatchLine $p
    Assert-True ($next -ceq 'g | RUNNING | level 1/3') "heartbeat renewed within the grace period: $next"
    $null = New-Repo 'g' 'DONE'
    $last = Read-WatchLine $p
    Assert-True ($last -ceq 'g | DONE | level 1/3') "no DRIVER_DOWN after renewing: $last"
    Assert-True ($p.WaitForExit(20000) -and $p.ExitCode -eq 0) 'exits with 0 after renewing'
}
finally { Stop-Watch $p }

# Heartbeat still late with a live PID: reported when the grace period expires (heartbeatSeconds + 5).
$stuck = New-Repo 'h' 'RUNNING' $PID 600 $null 1
$p = Start-Watch "$stuck;$root\e"
try {
    $first = Read-WatchLine $p
    Assert-True ($first -cmatch '^e \| DONE ') "grace period before reporting: $first"
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $next = Read-WatchLine $p
    $waited = $clock.Elapsed.TotalSeconds
    Assert-True ($next -cmatch '^h \| DRIVER_DOWN \| .*heartbeat') "heartbeat still late: $next"
    Assert-True ($waited -ge 4 -and $waited -lt 15) "grace period respected: $waited s"
    Assert-True ($p.WaitForExit(20000) -and $p.ExitCode -eq 0) 'exits with 0 after DRIVER_DOWN'
}
finally { Stop-Watch $p }

Remove-Item $root -Recurse -Force
Write-Host "OK $script:count"
