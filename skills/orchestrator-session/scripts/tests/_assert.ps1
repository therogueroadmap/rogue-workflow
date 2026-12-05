$ErrorActionPreference = 'Stop'
$script:count = 0
function Assert-True($Cond, [string]$Msg) { if (-not $Cond) { Write-Host "FAIL: $Msg"; exit 1 }; $script:count++ }
function Invoke-Script([string]$File, [string[]]$Params) {
    $o = (& pwsh -NoProfile -File $File @Params 2>&1 | Out-String)
    [pscustomobject]@{ Out = $o; Code = $LASTEXITCODE }
}
