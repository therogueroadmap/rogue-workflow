. "$PSScriptRoot\_assert.ps1"
. "$PSScriptRoot\..\driver-common.ps1"
$m = Join-Path (Get-DriverRoot) 'modules'
Import-Module "$m\DriverStatus.psm1", "$m\DriverControl.psm1" -Force
$send = "$PSScriptRoot\..\driver-send.ps1"
$r0 = Join-Path ([IO.Path]::GetTempPath()) "orq-$([guid]::NewGuid().ToString('N'))"
$plans = "$r0\docs\superpowers\plans"; New-Item -ItemType Directory -Force $plans | Out-Null
$status = "$plans\.driver-status.json"; $ctl = "$plans\.driver-control.json"; $txt = "$r0\answer.txt"
function Set-Status([string]$State = 'AWAITING', [int]$ProcId = $PID, [string[]]$Allowed = @('answer', 'retry', 'stop', 'set-params')) {
    @{ globalStatus = $State; updatedAt = (Get-Date).ToString('o'); awaiting = @{ origin = 'BLOCKED'; allowed = $Allowed }
       driver = @{ pid = $ProcId; processStartedAt = (Get-Process -Id $PID).StartTime.ToUniversalTime().ToString('o') } } | ConvertTo-Json -Depth 5 | Set-Content $status
}
function Send([string[]]$P) { Invoke-Script $send (@('-Repo', $r0) + $P) }
function Take { $o = Read-DriverControl -Path $ctl; Assert-True ($o.Valid) "valid order: $($o.Detail)"; $o }

Set-Status
Set-Content $txt 'close with PLAN_STATUS: COMPLETE'
$r = Send @('-Action', 'answer', '-TextFile', $txt)
Assert-True ($r.Code -eq 1 -and $r.Out -match 'ERROR TEXT' -and -not (Test-Path $ctl)) "text $($r.Out)"

$answer = 'Use "See you soon"; no more changes.'
Set-Content $txt $answer -NoNewline
$r = Send @('-Action', 'answer', '-TextFile', $txt, '-WaitSeconds', '1')
Assert-True ($r.Code -eq 2 -and (Test-Path $ctl)) "no confirmation $($r.Out)"
$r = Send @('-Action', 'stop')
Assert-True ($r.Code -eq 1 -and $r.Out -match 'ERROR PENDING_ORDER') "pending $($r.Out)"
$o = Take; Assert-True ($o.Action -ceq 'answer' -and $o.Params['text'] -ceq $answer) 'full text'

$r = Send @('-Action', 'retry'); Assert-True ($r.Out -match 'ERROR PARAMETER' -and -not (Test-Path $ctl)) "retry without mode $($r.Out)"
$null = Send @('-Action', 'retry', '-Mode', 'level', '-WaitSeconds', '1'); Assert-True ((Take).Params['mode'] -ceq 'level') 'mode'
$null = Send @('-Action', 'stop', '-WaitSeconds', '1'); Assert-True ((Take).Action -ceq 'stop') 'stop'
$null = Send @('-Action', 'set-params', '-MaxCostUsd', '40', '-WaitSeconds', '1'); Assert-True ((Take).Params['maxCostUsd'] -eq 40) 'cap'

$job = Start-Job -ArgumentList $m, $ctl, $status -ScriptBlock {
    param($m, $ctl, $status)
    Import-Module "$m\DriverStatus.psm1", "$m\DriverControl.psm1" -Force
    foreach ($i in 1..200) {
        $o = Read-DriverControl -Path $ctl
        if ($o) { Add-DriverStatusAction -StatusPath $status -Entry (New-DriverControlEntry -Order $o -Result applied -Detail 'stopped'); break }
        Start-Sleep -Milliseconds 100
    }
}
$r = Send @('-Action', 'stop')
Assert-True ($r.Code -eq 0 -and $r.Out -match 'applied: stopped') "applied $($r.Out)"
$job | Wait-Job | Remove-Job

Set-Status 'RUNNING'; $r = Send @('-Action', 'answer', '-TextFile', $txt); Assert-True ($r.Out -match 'ERROR STATE') "state $($r.Out)"
Set-Status 'AWAITING' $PID @('retry', 'stop'); $r = Send @('-Action', 'answer', '-TextFile', $txt); Assert-True ($r.Out -match 'ERROR STATE') "not allowed $($r.Out)"
Set-Status 'AWAITING' 999999; $r = Send @('-Action', 'stop'); Assert-True ($r.Out -match 'ERROR NO_DRIVER') "dead $($r.Out)"

# Send in a child pwsh with a prior hook that interleaves another process at an exact point.
function Send-Hooked([string]$Hook) {
    $cmd = "$Hook`n& '$send' -Repo '$r0' -Action stop -WaitSeconds 1`nexit `$LASTEXITCODE"
    $o = (& pwsh -NoProfile -Command $cmd 2>&1 | Out-String)
    [pscustomobject]@{ Out = $o; Code = $LASTEXITCODE }
}
# Hook that runs right before the rename line. It runs in the script scope,
# so its variables cannot be named like those of driver-send.ps1 (e.g. $status).
function Hook-Move([string]$Body) {
    $path = (Resolve-Path -LiteralPath $send).Path
    $line = @(Select-String -LiteralPath $path -SimpleMatch '[IO.File]::Move(')[0].LineNumber
    "`$ctl = '$ctl'; `$statusFile = '$status'; `$null = Set-PSBreakpoint -Script '$path' -Line $line -Action { $Body }"
}
function Test-OneError($R, [string]$Code) {
    $lines = @($R.Out -split '\r?\n' | Where-Object { $_.Trim() })
    $R.Code -eq 1 -and $lines.Count -eq 1 -and $lines[0] -cmatch "^ERROR ${Code}: "
}
$tmp = "$ctl.tmp"

# The status is missing on the first read (the driver is replacing it) and appears before the retry.
Set-Status; Move-Item -Force -LiteralPath $status -Destination "$status.next"
$r = Send-Hooked @"
function global:Start-Sleep([int]`$Milliseconds) {
    if (Test-Path -LiteralPath '$status.next') { Move-Item -LiteralPath '$status.next' -Destination '$status' }
    Microsoft.PowerShell.Utility\Start-Sleep -Milliseconds `$Milliseconds
}
"@
Assert-True ($r.Code -eq 2 -and $r.Out -notmatch 'NO_DRIVER' -and (Test-Path $ctl)) "status missing for a moment $($r.Out)"
$null = Take

# Another writer has the .tmp open exclusively: it is neither overwritten nor deleted.
Set-Status; Set-Content -LiteralPath $tmp 'foreign' -NoNewline
$lock = [IO.File]::Open($tmp, 'Open', 'ReadWrite', 'None')
try { $r = Send @('-Action', 'stop', '-WaitSeconds', '1') } finally { $lock.Dispose() }
Assert-True (Test-OneError $r 'PENDING_ORDER') "tmp in use $($r.Out)"
Assert-True ((Get-Content -LiteralPath $tmp -Raw) -ceq 'foreign' -and -not (Test-Path $ctl)) 'foreign tmp intact'
Remove-Item -LiteralPath $tmp

# Another writer publishes the .tmp with this order before the rename: what remains is to wait for the confirmation.
$r = Send-Hooked (Hook-Move '[IO.File]::Move("$ctl.tmp", $ctl)')
$o = Take
Assert-True ($r.Code -eq 2 -and $r.Out -match "no confirmation in 1 s \(order $($o.Id)\)" -and $r.Out -notmatch 'ERROR') "published by another $($r.Out)"

# Same, and in addition the driver already consumed and confirmed it.
$r = Send-Hooked (Hook-Move @'
$id = (Get-Content -LiteralPath "$ctl.tmp" -Raw | ConvertFrom-Json).id
$s = Get-Content -LiteralPath $statusFile -Raw | ConvertFrom-Json
$s | Add-Member control @{ last = @{ id = $id; result = 'applied'; detail = 'consumed' } }
$s | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $statusFile
Remove-Item -LiteralPath "$ctl.tmp"
'@)
Assert-True ($r.Code -eq 0 -and $r.Out -match 'applied: consumed' -and $r.Out -notmatch 'ERROR') "consumed $($r.Out)"

# Same, but another writer already left a new .tmp: the rename fails because the target exists
# and only the id in the control file shows that the order was published.
Set-Status
$r = Send-Hooked (Hook-Move @'
Move-Item -LiteralPath "$ctl.tmp" -Destination $ctl
Set-Content -LiteralPath "$ctl.tmp" 'foreign' -NoNewline
'@)
$o = Take
Assert-True ($r.Code -eq 2 -and $r.Out -match "no confirmation in 1 s \(order $($o.Id)\)" -and $r.Out -notmatch 'ERROR') "published with a foreign .tmp $($r.Out)"
Assert-True ((Get-Content -LiteralPath $tmp -Raw) -ceq 'foreign') 'new tmp intact'
Remove-Item -LiteralPath $tmp

# Another order arrives before the rename: it is kept and the own .tmp is deleted.
Set-Status
$r = Send-Hooked (Hook-Move 'Set-Content -LiteralPath $ctl ''{"id":"other"}''')
Assert-True ((Test-OneError $r 'PENDING_ORDER') -and (Get-Content $ctl -Raw) -match '"other"' -and -not (Test-Path $tmp)) "other order $($r.Out)"
Remove-Item -LiteralPath $ctl

# Any other write failure (here the .tmp is a folder) comes out with a code on one line.
$null = New-Item -ItemType Directory $tmp
$r = Send @('-Action', 'stop', '-WaitSeconds', '1')
Assert-True ((Test-OneError $r 'STATE') -and -not (Test-Path $ctl) -and (Test-Path $tmp)) "write failure $($r.Out)"
Remove-Item -LiteralPath $tmp

Remove-Item $r0 -Recurse -Force
Write-Host "OK $script:count"
