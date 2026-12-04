#Requires -Version 7
# Copies a plan and what it references to <repo>\docs\superpowers\ and prints the driver
# command. The plan folder is the source; the copy is disposable. It first checks everything
# (without writing) and only copies if there is no error. Never pushes, merges or switches branches.
param(
    [Parameter(Mandatory = $true)][string]$SourcePlan,
    [Parameter(Mandatory = $true)][string]$Repo,
    [Parameter(Mandatory = $true)][string]$Branch,
    [double]$MaxCostUsd = 0,
    [switch]$CheckOnly
)
$ErrorActionPreference = 'Stop'
# UTF-8 output: without it, whoever captures the output gets non-ASCII characters in the OEM code page.
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. "$PSScriptRoot\driver-common.ps1"
$driverRoot = Get-DriverRoot
Import-Module "$driverRoot\modules\PlanProgress.psm1", "$driverRoot\modules\GitWorkspace.psm1" -Force

$errors = [Collections.Generic.List[string]]::new()
function Add-Failure([string]$Code, [string]$Reason) { $errors.Add("ERROR ${Code}: $Reason") }

# Validates the Dependency Map table the way the driver will read it. Returns the levels or the reason.
function Read-DependencyMap([string]$PlanPath) {
    $fail = { param($Reason) [pscustomobject]@{ Levels = @(); Reason = $Reason } }
    $tables = [Collections.Generic.List[object]]::new()
    $table = $null; $inMap = $false; $hasMap = $false
    foreach ($line in (Get-Content -LiteralPath $PlanPath)) {
        if ($line -match '^##\s+Dependency Map\b') { $inMap = $true; $hasMap = $true; $table = $null; continue }
        if ($line -match '^##\s') { $inMap = $false }
        if (-not $inMap -or $line -notmatch '^\s*\|') { $table = $null; continue }
        if ($null -eq $table) { $table = [Collections.Generic.List[string]]::new(); $tables.Add($table) }
        $table.Add($line)
    }
    if (-not $hasMap) { return (& $fail 'the ## Dependency Map section is missing') }

    $levels = [Collections.Generic.List[int]]::new()
    $found = $false
    foreach ($t in $tables) {
        # The level column may be named Level or Nivel (plans can be in Spanish).
        $cells = @(($t[0].Trim() -replace '^\||(?<!\\)\|$', '') -split '(?<!\\)\|' | ForEach-Object { $_.Trim(' ', '*', '`') })
        if (-not ($cells -match '^(Nivel|Level)$')) { continue }
        $found = $true
        if ($cells[-1] -notmatch '^(Nivel|Level)$') { return (& $fail 'the level column is not the last one in the table') }
        foreach ($row in ($t | Select-Object -Skip 1)) {
            if ($row -match '^\s*\|[\s:|-]*$') { continue }
            # Same expression as Get-PlanProgress.
            if ($row -notmatch '^\|.*\|\s*(\d+)\s*\|\s*$') { return (& $fail "row that does not end in a number: $row") }
            $levels.Add([int]$Matches[1])
        }
    }
    if (-not $found) { return (& $fail 'there is no table with a Level (or Nivel) column in the section') }
    $distinct = @($levels | Sort-Object -Unique)
    if ($distinct.Count -eq 0) { return (& $fail 'the levels table has no rows') }
    if ($distinct[0] -ne 0 -or $distinct[-1] -ne $distinct.Count - 1) { return (& $fail "levels are not contiguous from 0: $($distinct -join ', ')") }
    $total = (Get-PlanProgress -PlanFilePath $PlanPath).TotalLevels
    if ($total -ne $distinct.Count) { return (& $fail "the driver reads $total levels and the tables with a Level (or Nivel) column declare $($distinct.Count); check other tables in the section that end in a number") }
    return [pscustomobject]@{ Levels = $distinct; Reason = $null }
}

# A backtick span with spaces may be a command. It counts as a path if it exists in the
# source, or if it is a .md with no options and no second path (so a missing .md still fails).
function Test-SinglePathSpan([string]$Span) {
    if ($Span -notmatch '\s') { return $true }
    try { if (Test-Path -LiteralPath ([IO.Path]::GetFullPath($Span, $sourceDir))) { return $true } }
    catch { return $false }
    return $Span -match '(?i)\.md$' -and $Span -notmatch '\s(-|\.\.[\\/]|[A-Za-z]:|\\\\)'
}

# References in a Markdown file: in backticks, in links and as bare ..\...md. A .. or absolute
# path in backticks or in a link counts with any extension; names without a folder and the
# bare form, only if they are .md.
function Get-MarkdownReferences([string]$Text) {
    # Strips anchors and line numbers.
    $clean = { $_.Trim() -replace '(?i)(\.md)#.*$|(\.\w+)#[^\\/]*$', '$1$2' -replace ':\d+([-:]\d+)?$' }
    $found = @(
        [regex]::Matches($Text, '(?<!`)`([^`\r\n]+)`(?!`)') | ForEach-Object { $_.Groups[1].Value } | ForEach-Object $clean | Where-Object { Test-SinglePathSpan $_ }
        [regex]::Matches($Text, '\]\(\s*<?([^()<>"\r\n]+?)>?(?:\s+"[^"\r\n]*")?\s*\)') | ForEach-Object { [uri]::UnescapeDataString(($_.Groups[1].Value -replace '#[^\\/]*$')) } | ForEach-Object $clean
        [regex]::Matches($Text, '(?<![\w.\\/])\.\.[\\/][^\s`''"()\[\]<>|]*?\.md(?!\w|\.\w)') | ForEach-Object { $_.Value }
    )
    # Wildcards, placeholders such as <plan> and URLs are discarded.
    $found | Where-Object { ($_ -match '^(\.\.[\\/]|[A-Za-z]:[\\/]|\\\\)' -or $_ -match '(?i)\.md$') -and $_ -notmatch '[<>*?|"…]' -and $_ -notmatch '^[A-Za-z][\w+.-]+:' } |
        Select-Object -Unique
}

$source = Resolve-FullPath $SourcePlan
$repoRoot = Resolve-FullPath $Repo
if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
    Write-Host "ERROR REFERENCE: the source plan '$source' does not exist"
    exit 1
}
$sourceDir = Split-Path -Parent $source
$planName = Split-Path -Leaf $source
$planLeaf = Get-PlanLeaf $source
$superDir = Join-Path $repoRoot 'docs\superpowers'
$plansDir = Join-Path $superDir 'plans'
$manifestPath = Join-Path $plansDir ".driver-copy.$planLeaf.json"
$statePath = Join-Path $plansDir '.controller-state.json'
$statusPath = Join-Path $plansDir '.driver-status.json'
function Get-RepoRelative([string]$Path) { [IO.Path]::GetRelativePath($repoRoot, $Path) }

# --- Checks (read-only) ---

$isRepo = Test-GitRepo -RepoRoot $repoRoot
$current = if ($isRepo) { Get-CurrentBranch -RepoRoot $repoRoot }
if (-not $isRepo) { Add-Failure 'BRANCH' "'$repoRoot' is not a git repository" }
elseif ($current -cne $Branch) { Add-Failure 'BRANCH' "the current branch is '$current' and '$Branch' was expected" }
if ($isRepo -and -not (Test-WorkingTreeClean -RepoRoot $repoRoot)) { Add-Failure 'TREE' 'the working tree has uncommitted changes' }

$map = Read-DependencyMap $source
if ($map.Reason) { Add-Failure 'MAP' $map.Reason }

$planText = Get-Content -LiteralPath $source -Raw
# The plan must mention push and deploy among its prohibitions; Spanish words are accepted too.
# deploy, desplegar, despliegue and despliega match by prefix (deployment, deploying, desplegarlo...).
if ($planText -notmatch '\bpush(es|ed|ing|ear)?\b' -or $planText -notmatch '\b(deploy|despleg|desplieg)') {
    Add-Failure 'PROHIBITIONS' 'the plan must prohibit push and deploy (deployment; in Spanish, desplegar or despliegue)'
}

# Target -> source. Only files copied flat (all from $sourceDir) are traversed.
$copies = [ordered]@{ (Join-Path $plansDir $planName) = $source }
$queue = [Collections.Generic.Queue[string]]::new()
$queue.Enqueue($source)
$warnings = [Collections.Generic.List[string]]::new()
while ($queue.Count -gt 0) {
    $file = $queue.Dequeue()
    foreach ($ref in (Get-MarkdownReferences (Get-Content -LiteralPath $file -Raw))) {
        if ($ref -match '^([A-Za-z]:[\\/]|\\\\)') {
            # Absolute paths keep pointing at the source: they are not copied.
            if (-not (Test-Path -LiteralPath $ref)) { $warnings.Add("WARNING REFERENCE: '$ref' does not exist (cited in $(Split-Path -Leaf $file))") }
        }
        elseif ($ref -match '^\.\.[\\/]') {
            $from = [IO.Path]::GetFullPath($ref, $sourceDir)
            $to = [IO.Path]::GetFullPath($ref, $plansDir)
            # The driver writes the target's control files: a reference neither copies nor overwrites them.
            if ((Split-Path -Leaf $to) -match '^\.(controller-state|driver-|final-review-)') { continue }
            # A folder that exists in the source is not copied and is not an error.
            if (Test-Path -LiteralPath $from -PathType Container) { continue }
            if (-not (Test-Path -LiteralPath $from -PathType Leaf)) { Add-Failure 'REFERENCE' "'$ref' does not exist in the source (cited in $(Split-Path -Leaf $file))" }
            elseif (-not (Test-PathUnder $to $superDir)) { Add-Failure 'REFERENCE' "'$ref' would leave the repository's docs\superpowers\" }
            elseif (-not $copies.Contains($to)) { $copies[$to] = $from }
            elseif ($copies[$to] -ne $from) { Add-Failure 'COLLISION' "two different sources for '$(Get-RepoRelative $to)'" }
        }
        elseif ($ref -notmatch '[\\/]' -and $ref -notmatch '^\.(controller-state|driver-|final-review-)') {
            $from = Join-Path $sourceDir $ref
            if (-not (Test-Path -LiteralPath $from -PathType Leaf)) { continue }
            $to = Join-Path $plansDir $ref
            if (-not $copies.Contains($to)) { $copies[$to] = $from; $queue.Enqueue($from) }
            elseif ($copies[$to] -ne $from) { Add-Failure 'COLLISION' "two different sources for '$(Get-RepoRelative $to)'" }
        }
    }
}

$oldFiles = @()
if (Test-Path -LiteralPath $manifestPath) { $oldFiles = @((Read-JsonRetry $manifestPath).files | Where-Object { $_ }) }
foreach ($to in $copies.Keys) {
    $from = $copies[$to]
    # With the source inside the copy, closing would delete the original.
    if (Test-PathUnder $from $superDir) { Add-Failure 'COLLISION' "the source '$from' is inside the repository's docs\superpowers\" }
    elseif ((Test-Path -LiteralPath $to) -and $oldFiles -notcontains (Get-RepoRelative $to) -and
        ((Test-Path -LiteralPath $to -PathType Container) -or (Get-FileHash -LiteralPath $to).Hash -ne (Get-FileHash -LiteralPath $from).Hash)) {
        Add-Failure 'COLLISION' "'$(Get-RepoRelative $to)' already exists with other content and does not belong to this plan"
    }
}

foreach ($review in ".final-review-$planLeaf.md", ".final-review-$planLeaf.draft.md") {
    if (Test-Path -LiteralPath (Join-Path $plansDir $review)) { Add-Failure 'PRIOR_REVIEW' "'$review' exists in the target" }
}

$status = if (Test-Path -LiteralPath $statusPath) { Read-JsonRetry $statusPath }
if (Test-DriverAlive $status) { Add-Failure 'DRIVER_ALIVE' "a driver is running in this repository (PID $($status.driver.pid))" }

# First free name <prefix>.<name>.<tag>.json in the target, with -2, -3... if it already exists.
function Get-FreeName([string]$Prefix, [string]$Name, [string]$Tag) {
    $path = Join-Path $plansDir "$Prefix.$Name.$Tag.json"
    for ($n = 2; Test-Path -LiteralPath $path; $n++) { $path = Join-Path $plansDir "$Prefix.$Name-$n.$Tag.json" }
    return $path
}

# Checkpoint that will be in effect. The source one counts only if it belongs to this plan.
$sourceStatePath = Join-Path $sourceDir '.controller-state.json'
$sourceState = $null
if (Test-Path -LiteralPath $sourceStatePath) {
    $sourceState = Read-JsonRetry $sourceStatePath
    if ($null -eq $sourceState) { $warnings.Add("WARNING CHECKPOINT: '$sourceStatePath' cannot be read; it is not copied") }
    elseif ((Get-DeclaredPlanName $sourceState.plan) -ne $planName) { $sourceState = $null }
}
$renames = [ordered]@{}
$copyState = $null -ne $sourceState
$effectiveState = $sourceState
if (Test-Path -LiteralPath $statePath) {
    $targetState = Read-JsonRetry $statePath
    $targetPlan = Get-DeclaredPlanName $targetState.plan
    if ($targetPlan -ne $planName) {
        $other = if ($targetPlan) { Get-PlanLeaf $targetPlan } else { 'unknown' }
        $renames[$statePath] = Get-FreeName '.controller-state' $other 'done'
    }
    elseif ($copyState -and @(Get-CompletedLevels $sourceState).Count -gt @(Get-CompletedLevels $targetState).Count) {
        $renames[$statePath] = Get-FreeName '.controller-state' $planLeaf 'prev'
    }
    else {
        # Same plan with equal or more completed levels: never go backwards.
        $copyState = $false
        $effectiveState = $targetState
    }
}
if ($status) {
    $statusPlan = Get-DeclaredPlanName $status.planFile
    # With another work branch, the driver would prefer it over -BranchName and abort on resume.
    if ($statusPlan -ne $planName -or ($status.workBranch -and $status.workBranch -cne $Branch)) {
        $other = if ($statusPlan) { Get-PlanLeaf $statusPlan } else { 'no-plan' }
        $renames[$statusPath] = Get-FreeName '.driver-status' $other 'done'
    }
}

if ($isRepo) {
    $targets = @($copies.Keys) + @($manifestPath, $statePath) + @($renames.Values)
    $exposed = @(foreach ($t in $targets) {
            $relative = (Get-RepoRelative $t) -replace '\\', '/'
            git -C $repoRoot check-ignore -q -- $relative 2>$null
            if ($LASTEXITCODE -ne 0) { $relative }
        })
    if ($exposed.Count -gt 0) { Add-Failure 'TREE' "targets not ignored by git: $($exposed -join ', ')" }
}

# --- Report ---

foreach ($w in ($warnings | Select-Object -Unique)) { Write-Host $w }
if (-not $map.Reason) {
    $completed = @(Get-CompletedLevels $effectiveState)
    $pending = @($map.Levels | Where-Object { $completed -notcontains $_ }).Count
    Write-Host "levels: total=$($map.Levels.Count) completed=$($map.Levels.Count - $pending) pending=$pending"
}
if ($errors.Count -gt 0) {
    $errors | Select-Object -Unique | ForEach-Object { Write-Host $_ }
    exit 1
}
if ($CheckOnly) { exit 0 }

# --- Writing ---

New-Item -ItemType Directory -Force -Path $plansDir | Out-Null
# The manifest goes first: if the copy is interrupted, the retry recognizes what was already copied.
# It keeps entries from earlier copies still on disk, so closing deletes them too.
$files = @(@($copies.Keys | ForEach-Object { Get-RepoRelative $_ }) +
    @($oldFiles | Where-Object { Test-Path -LiteralPath (Join-Path $repoRoot $_) }) | Select-Object -Unique)
[ordered]@{ plan = $planName; source = $source; files = $files } | ConvertTo-Json | Set-Content -LiteralPath $manifestPath
foreach ($from in $renames.Keys) { Move-Item -LiteralPath $from -Destination $renames[$from] }
foreach ($to in $copies.Keys) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $to) | Out-Null
    Copy-Item -LiteralPath $copies[$to] -Destination $to -Force
}
if ($copyState) { Copy-Item -LiteralPath $sourceStatePath -Destination $statePath -Force }

$command = "pwsh -NoProfile -File `"$driverRoot\plan-session-driver.ps1`" -ProjectPath `"$repoRoot`" -PlanFile `"$planName`" -UseCurrentBranch -BranchName `"$current`""
if ($MaxCostUsd -gt 0) { $command += " -MaxCostUsd $($MaxCostUsd.ToString([cultureinfo]::InvariantCulture))" }
Write-Host "copied: $($copies.Count)"
Write-Host "command: $command"
exit 0
