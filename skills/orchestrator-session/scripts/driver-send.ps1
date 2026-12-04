#Requires -Version 7
# Sends an order to the running driver through .driver-control.json and waits for its
# confirmation in the status's control.last. Exit: 0 applied, 1 rejected or not sent, 2 no
# confirmation. Never pushes, merges or switches branches.
param(
    [Parameter(Mandatory = $true)][string]$Repo,
    # No ValidateSet: an invalid value must come out as ERROR PARAMETER.
    [Parameter(Mandatory = $true)][string]$Action,
    [string]$TextFile,
    [string]$Mode,
    [double]$MaxCostUsd,
    # The driver reads orders every second at its control points; 30 s covers the pauses between them.
    [int]$WaitSeconds = 30
)
$ErrorActionPreference = 'Stop'
# UTF-8 output: without it, whoever captures the output gets non-ASCII characters in the OEM code page.
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. "$PSScriptRoot\driver-common.ps1"

function Stop-Send([string]$Code, [string]$Why) {
    Write-Host "ERROR ${Code}: $Why"
    exit 1
}

# The driver compares action and mode case-sensitively.
if ($Action -cnotin 'answer', 'retry', 'stop', 'set-params') { Stop-Send PARAMETER "-Action '$Action' is not answer, retry, stop or set-params" }
if ($Action -ceq 'retry' -and $Mode -cnotin 'session', 'level') { Stop-Send PARAMETER 'retry requires -Mode session or level' }
# The range is the driver's; this way NaN or infinity never reach the order either.
if ($Action -ceq 'set-params' -and (-not $PSBoundParameters.ContainsKey('MaxCostUsd') -or -not ($MaxCostUsd -ge 0 -and $MaxCostUsd -le 1000))) {
    Stop-Send PARAMETER 'set-params requires -MaxCostUsd between 0 and 1000'
}
if ($Action -ceq 'answer' -and (-not $TextFile -or -not (Test-Path -LiteralPath $TextFile -PathType Leaf))) {
    Stop-Send PARAMETER "answer requires -TextFile with an existing file ('$TextFile')"
}

$plansDir = Join-Path (Resolve-FullPath $Repo) 'docs\superpowers\plans'
$statusPath = Join-Path $plansDir '.driver-status.json'
$controlPath = Join-Path $plansDir '.driver-control.json'

# No prior Test-Path: while the driver replaces the status, the file is missing for an
# instant and the Read-JsonRetry retries cover that window.
$status = Read-JsonRetry $statusPath
if (-not $status -or -not (Test-DriverAlive $status)) { Stop-Send NO_DRIVER "no live driver according to '$statusPath'" }
$pending = "there is already an unread order in '$controlPath'"
if (Test-Path -LiteralPath $controlPath) { Stop-Send PENDING_ORDER $pending }
if ($Action -cin 'answer', 'retry' -and ($status.globalStatus -cne 'AWAITING' -or @($status.awaiting.allowed) -cnotcontains $Action)) {
    Stop-Send STATE "$Action requires AWAITING and being listed in awaiting.allowed (state: $($status.globalStatus); allowed: $(@($status.awaiting.allowed) -join ', '))"
}

$order = [ordered]@{ id = [guid]::NewGuid().ToString(); action = $Action }
switch ($Action) {
    'answer' {
        Import-Module (Join-Path (Get-DriverRoot) 'modules\DriverControl.psm1')
        # The text travels exactly as it is in the file.
        $text = [string](Get-Content -LiteralPath $TextFile -Raw)
        $why = Test-DriverAnswerText -Text $text
        if ($why) { Stop-Send TEXT $why }
        $order.params = @{ text = $text }
    }
    'retry' { $order.params = @{ mode = $Mode } }
    'set-params' { $order.params = @{ maxCostUsd = $MaxCostUsd } }
}
$order.requestedAt = (Get-Date).ToUniversalTime().ToString('o')

# Same .tmp as the dashboard (the driver ignores it in git and cleans it at startup). The
# rename does not overwrite: if another order arrived meanwhile, the existing one is kept.
$tmpPath = "$controlPath.tmp"
$written = $false
try {
    [IO.File]::WriteAllText($tmpPath, ($order | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
    $written = $true
    [IO.File]::Move($tmpPath, $controlPath, $false)
}
catch {
    $err = $_.Exception.GetBaseException()
    # Since the .tmp is shared, another writer may have renamed it with this order inside (and the
    # driver may have consumed it already): then keep waiting for the confirmation.
    $published = $written -and ($err -is [IO.FileNotFoundException] -or (Read-JsonRetry $controlPath).id -ceq $order.id)
    if (-not $published) {
        # 32 and 33: file in use or locked by another process. That .tmp is not deleted.
        if (($err.HResult -band 0xFFFF) -in 32, 33) {
            Stop-Send PENDING_ORDER "'$tmpPath' is in use by another process; check the status before resending"
        }
        if ($written) { Remove-Item -LiteralPath $tmpPath -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $controlPath) { Stop-Send PENDING_ORDER $pending }
        Stop-Send STATE "could not confirm the publication of order $($order.id) ($($err.Message -replace '\s+', ' ')); check the status before resending"
    }
}

# Poll every 500 ms: reading more often may get in the driver's way when it replaces the status.
$limit = (Get-Date).AddSeconds($WaitSeconds)
do {
    Start-Sleep -Milliseconds 500
    $last = (Read-JsonRetry $statusPath).control.last
    if ($last.id -ceq $order.id) {
        Write-Host "$($last.result): $($last.detail)"
        exit ($last.result -ceq 'applied' ? 0 : 1)
    }
} while ((Get-Date) -lt $limit)
# The order is not deleted: the driver may still read it.
Write-Host "no confirmation in $WaitSeconds s (order $($order.id))"
exit 2
