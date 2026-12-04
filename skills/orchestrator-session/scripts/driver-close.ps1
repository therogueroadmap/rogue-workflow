#Requires -Version 7
# Closes a plan with the driver in DONE: returns checkpoint and final review to the
# source folder, deletes the copy from the repository and shows verdict and findings.
# Never pushes, merges or switches branches.
param(
    [Parameter(Mandatory = $true)][string]$SourcePlan,
    [Parameter(Mandatory = $true)][string]$Repo
)
$ErrorActionPreference = 'Stop'
# UTF-8 output: without it, whoever captures the output gets non-ASCII characters in the OEM code page.
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. "$PSScriptRoot\driver-common.ps1"

$source = Resolve-FullPath $SourcePlan
$repoRoot = Resolve-FullPath $Repo
$sourceDir = Split-Path -Parent $source
$planName = Split-Path -Leaf $source
$planLeaf = Get-PlanLeaf $source
$superDir = Join-Path $repoRoot 'docs\superpowers'
$plansDir = Join-Path $superDir 'plans'
$manifestPath = Join-Path $plansDir ".driver-copy.$planLeaf.json"
$statePath = Join-Path $plansDir '.controller-state.json'
$statusPath = Join-Path $plansDir '.driver-status.json'
$reviewName = ".final-review-$planLeaf.md"
$reviewPath = Join-Path $plansDir $reviewName

$manifest = if (Test-Path -LiteralPath $manifestPath) { Read-JsonRetry $manifestPath }
$status = if (Test-Path -LiteralPath $statusPath) { Read-JsonRetry $statusPath }
$reason = if (-not $manifest) { "there is no readable manifest at '$manifestPath'" }
# -ne is case-insensitive, like Windows paths.
elseif ($source -ne [string]$manifest.source) { "the source '$source' is not the manifest's ('$($manifest.source)')" }
elseif ((Get-DeclaredPlanName $status.planFile) -ne $planName -or $status.globalStatus -ne 'DONE') { "the driver is not in DONE for '$planName'" }
elseif (-not (Test-Path -LiteralPath $reviewPath -PathType Leaf)) { "'$reviewName' is missing" }
elseif (-not (Test-Path -LiteralPath $sourceDir -PathType Container) -or (Test-PathUnder $sourceDir $superDir)) { "the source folder '$sourceDir' does not exist or is inside the copy" }
if ($reason) {
    Write-Host "ERROR NO_DONE: $reason"
    exit 1
}

# Copies to the source as <Head><Tail> and verifies before deleting anything. A previous target with
# other content (another close of this plan) first moves to the first free name <Head>-2<Tail>, -3...
function Copy-Verified([string]$From, [string]$Head, [string]$Tail) {
    $To = Join-Path $sourceDir "$Head$Tail"
    if ((Test-Path -LiteralPath $To -PathType Leaf) -and (Get-FileHash -LiteralPath $To).Hash -ne (Get-FileHash -LiteralPath $From).Hash) {
        for ($n = 2; Test-Path -LiteralPath (Join-Path $sourceDir "$Head-$n$Tail"); $n++) { }
        Move-Item -LiteralPath $To -Destination (Join-Path $sourceDir "$Head-$n$Tail")
    }
    Copy-Item -LiteralPath $From -Destination $To -Force
    if (-not (Test-Path -LiteralPath $To) -or (Get-FileHash -LiteralPath $To).Hash -ne (Get-FileHash -LiteralPath $From).Hash) {
        throw "The copy '$To' does not match '$From'; nothing was deleted."
    }
}
$ownState = (Test-Path -LiteralPath $statePath) -and (Get-DeclaredPlanName (Read-JsonRetry $statePath).plan) -eq $planName
if ($ownState) { Copy-Verified $statePath ".controller-state.$planLeaf" '.done.json' }
Copy-Verified $reviewPath ".final-review-$planLeaf" '.md'
$review = Get-Content -LiteralPath $reviewPath

$sourceStatePath = Join-Path $sourceDir '.controller-state.json'
if ($ownState -and (Test-Path -LiteralPath $sourceStatePath) -and (Get-DeclaredPlanName (Read-JsonRetry $sourceStatePath).plan) -eq $planName) {
    Remove-Item -LiteralPath $sourceStatePath -Force
}

# The review and the manifest go last: if a deletion fails, the close can be repeated.
$doomed = @(foreach ($relative in $manifest.files) {
        $full = [IO.Path]::GetFullPath($relative, $repoRoot)
        if (Test-PathUnder $full $superDir) { $full } else { Write-Host "WARNING: '$relative' is outside docs\superpowers\; not deleted" }
    })
$doomed += Join-Path $plansDir ".final-review-$planLeaf.draft.md"
if ($ownState) { $doomed += $statePath }
$doomed += $reviewPath, $manifestPath
foreach ($path in $doomed) {
    if (Test-Path -LiteralPath $path -PathType Leaf) { Remove-Item -LiteralPath $path -Force }
}

# Output: verdict, base branch and rows of the findings table. Veredicto, Rama base and Severidad
# are the headings that multisession-dev-plugin's final review prompt asks for.
$verdict = $review | Where-Object { $_ -match '^\s*\**\s*Veredicto\s*\**\s*:' } | Select-Object -First 1
if ($verdict) { Write-Host $verdict }
else { Write-Host "WARNING: no verdict line; check '$(Join-Path $sourceDir $reviewName)'" }
$base = $review | Where-Object { $_ -match '^\s*(-\s*)?\**Rama base\**\s*:' } | Select-Object -First 1
if ($base) { Write-Host $base }
$inTable = $false
foreach ($line in $review) {
    if (-not $inTable) { $inTable = $line -match '^\|.*\bSeveridad\b.*\|'; continue }
    if ($line -notmatch '^\|') { break }
    if ($line -notmatch '^\|[\s:|-]*$') { Write-Host $line }
}
exit 0
