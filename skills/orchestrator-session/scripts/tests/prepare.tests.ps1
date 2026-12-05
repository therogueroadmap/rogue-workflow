. "$PSScriptRoot\_assert.ps1"
. "$PSScriptRoot\..\driver-common.ps1"
$m = Join-Path (Get-DriverRoot) 'modules'
Import-Module "$m\PlanProgress.psm1", "$m\GitWorkspace.psm1" -Force
$prep = "$PSScriptRoot\..\driver-prepare.ps1"; $close = "$PSScriptRoot\..\driver-close.ps1"

$script:roots = @()
function New-Fixture {
    $r = Join-Path ([IO.Path]::GetTempPath()) "orq-$([guid]::NewGuid().ToString('N'))"
    $script:roots += $r
    $src = "$r\source\part"; $repo = "$r\repo"; $plans = "$repo\docs\superpowers\plans"
    New-Item -ItemType Directory -Force $src, $plans | Out-Null
    git -C $repo init -q -b master
    Set-Content "$repo\.gitignore" 'docs/'
    git -C $repo add .gitignore
    git -C $repo -c user.name=t -c user.email=t@t commit -qm init
    git -C $repo checkout -qb hotfix/x-rc
    Set-Content "$src\plan-x.md" @'
# Plan x
Prohibited: push, merge and deployment.
Spec: `..\spec.md`. Part: `part-a.md`.

## Dependency Map

| Task | Depends on | Level |
|---|---|---|
| T1: a | none | 0 |
| T2: b | T1 | 1 |
| T3: c | T2 | 2 |
'@
    Set-Content "$src\part-a.md" '# Part'
    Set-Content "$r\source\spec.md" '# Spec'
    Set-Content "$src\.controller-state.json" '{"plan":"plan-x.md","completed_levels":[0],"current_level":1}'
    [pscustomobject]@{ Root = $r; Src = $src; Plan = "$src\plan-x.md"; Repo = $repo; Plans = $plans }
}
function Prep($F, [string[]]$Extra = @()) { Invoke-Script $prep (@('-SourcePlan', $F.Plan, '-Repo', $F.Repo, '-Branch', 'hotfix/x-rc') + $Extra) }
function Completed($Path) { @((Get-Content $Path -Raw | ConvertFrom-Json).completed_levels).Count }

# Get-DriverRoot: the therogueroadmap key wins, any other marketplace is the fallback, none is a clear error
$pj = Join-Path ([IO.Path]::GetTempPath()) "orq-plugins-$([guid]::NewGuid().ToString('N')).json"
Set-Content $pj '{"plugins":{"other@x":[{"installPath":"C:\\o"}],"multisession-dev-plugin@fork":[{"installPath":"C:\\fork"}]}}'
Assert-True ((Get-DriverRoot $pj) -eq 'C:\fork\scripts') "wildcard fallback $(Get-DriverRoot $pj)"
Set-Content $pj '{"plugins":{"multisession-dev-plugin@fork":[{"installPath":"C:\\fork"}],"multisession-dev-plugin@therogueroadmap":[{"installPath":"C:\\main"}]}}'
Assert-True ((Get-DriverRoot -InstalledPluginsPath $pj) -eq 'C:\main\scripts') 'therogueroadmap key wins'
Set-Content $pj '{"plugins":{"other@x":[{"installPath":"C:\\o"}]}}'
$err = try { Get-DriverRoot $pj; '' } catch { $_.Exception.Message }
Assert-True ($err -match 'multisession-dev-plugin is not installed' -and $err -match [regex]::Escape('/plugin install multisession-dev-plugin@therogueroadmap') -and $err -match 'one subagent per level') "missing plugin: $err"
Remove-Item $pj
$err = try { Get-DriverRoot $pj; '' } catch { $_.Exception.Message }
Assert-True ($err -match 'multisession-dev-plugin is not installed') "missing json: $err"

# Check only: counts levels and writes nothing
$f = New-Fixture; $r = Prep $f @('-CheckOnly')
Assert-True ($r.Code -eq 0 -and $r.Out -match 'levels: total=3 completed=1 pending=2') "check-only $($r.Out)"
Assert-True (-not (Test-Path "$($f.Plans)\plan-x.md")) 'check-only does not copy'

# Copy, references and contract with the driver
$r = Prep $f @('-MaxCostUsd', '12')
Assert-True ($r.Code -eq 0) "prepare $($r.Out)"
foreach ($p in "$($f.Plans)\plan-x.md", "$($f.Plans)\part-a.md", "$($f.Repo)\docs\superpowers\spec.md", "$($f.Plans)\.driver-copy.plan-x.json") { Assert-True (Test-Path $p) "missing $p" }
Assert-True ($r.Out -match '-PlanFile "plan-x\.md" -UseCurrentBranch -BranchName "hotfix/x-rc" -MaxCostUsd 12') "command $($r.Out)"
$cs = "$($f.Plans)\.controller-state.json"
$d = Get-PlanBootstrapDecision -PlanFilePath "$($f.Plans)\plan-x.md" -ControllerStatePath $cs -FinalReviewMarkerPath "$($f.Plans)\.final-review-plan-x.md"
Assert-True ($d.Mode -eq 'continue') "resumes $($d.Mode)"
Assert-True ((Get-PlanBranchName -PlanFilePath "$($f.Plans)\plan-x.md" -Override 'hotfix/x-rc') -eq 'hotfix/x-rc') 'branch'
Assert-True (Test-WorkingTreeClean -RepoRoot $f.Repo) 'clean tree'

# Repeated copy: does not move the checkpoint back and does update the source
Set-Content $cs '{"plan":"plan-x.md","completed_levels":[0,1],"current_level":2}'
Add-Content "$($f.Src)\part-a.md" 'addendum'
$r = Prep $f
Assert-True ($r.Code -eq 0 -and (Completed $cs) -eq 2) "no going back $($r.Out)"
Assert-True ((Get-Content "$($f.Plans)\part-a.md" -Raw) -match 'addendum') 'copies the part again'

# Checkpoint and status from another plan: archived
$g = New-Fixture
Set-Content "$($g.Plans)\.controller-state.json" '{"plan":"other.md","completed_levels":[0]}'
Set-Content "$($g.Plans)\.driver-status.json" '{"planFile":"C:\\x\\other.md","globalStatus":"DONE","workBranch":"old"}'
$r = Prep $g
Assert-True ((Test-Path "$($g.Plans)\.controller-state.other.done.json") -and (Test-Path "$($g.Plans)\.driver-status.other.done.json")) "archives $($r.Out)"
Assert-True ((Completed "$($g.Plans)\.controller-state.json") -eq 1) 'source checkpoint'

# Status of the same plan with another work branch: archived without overwriting a previous archive
$g = New-Fixture
Set-Content "$($g.Plans)\.driver-status.json" '{"planFile":"C:\\x\\plan-x.md","globalStatus":"STOPPED","workBranch":"hotfix/old"}'
Set-Content "$($g.Plans)\.driver-status.plan-x.done.json" 'previous archive'
$r = Prep $g
Assert-True ($r.Code -eq 0 -and -not (Test-Path "$($g.Plans)\.driver-status.json")) "other branch: status does not stay $($r.Out)"
Assert-True ((Get-Content "$($g.Plans)\.driver-status.plan-x-2.done.json" -Raw) -match 'hotfix/old') "other branch: archives $($r.Out)"
Assert-True ((Get-Content "$($g.Plans)\.driver-status.plan-x.done.json" -Raw) -match 'previous archive') 'other branch: does not overwrite the archive'
# Same plan and same branch: it stays
$g = New-Fixture
Set-Content "$($g.Plans)\.driver-status.json" '{"planFile":"C:\\x\\plan-x.md","globalStatus":"STOPPED","workBranch":"hotfix/x-rc"}'
$r = Prep $g
Assert-True ($r.Code -eq 0 -and (Test-Path "$($g.Plans)\.driver-status.json") -and -not (Test-Path "$($g.Plans)\.driver-status.plan-x.done.json")) "same branch: it stays $($r.Out)"

# Plan in Spanish: Nivel column and despliegue are accepted
$g = New-Fixture
(Get-Content $g.Plan) -replace '^Prohibited.*$', 'Prohibido: push y despliegue.' -replace '\| Level \|$', '| Nivel |' | Set-Content $g.Plan
$r = Prep $g @('-CheckOnly')
Assert-True ($r.Code -eq 0 -and $r.Out -match 'levels: total=3') "plan in Spanish $($r.Out)"
# Other English and Spanish forms of push and deploy
foreach ($line in 'Never pushes; no deploying.', 'Sin pushear ni desplegarlo.') {
    $g = New-Fixture
    (Get-Content $g.Plan) -replace '^Prohibited.*$', $line | Set-Content $g.Plan
    $r = Prep $g @('-CheckOnly')
    Assert-True ($r.Code -eq 0) "prohibitions '$line' $($r.Out)"
}

# Failures: they copy nothing
function Assert-Fails($F, [string]$Code, [string[]]$Params) {
    $r = if ($Params) { Invoke-Script $prep $Params } else { Prep $F }
    Assert-True ($r.Code -eq 1 -and $r.Out -match "ERROR $Code") "$Code $($r.Out)"
    Assert-True (-not (Test-Path "$($F.Plans)\.driver-copy.plan-x.json")) "$Code does not copy"
}
$h = New-Fixture; (Get-Content $h.Plan) -replace '^(\|.*\|)$', '$1 N |' | Set-Content $h.Plan; Assert-Fails $h 'MAP'
$h = New-Fixture; Assert-Fails $h 'BRANCH' @('-SourcePlan', $h.Plan, '-Repo', $h.Repo, '-Branch', 'other')
$h = New-Fixture; Set-Content "$($h.Repo)\loose.txt" 'x'; Assert-Fails $h 'TREE'
$h = New-Fixture; Set-Content "$($h.Plans)\part-a.md" 'foreign'; Assert-Fails $h 'COLLISION'
Assert-True ((Get-Content "$($h.Plans)\part-a.md" -Raw) -match 'foreign') 'does not overwrite foreign files'
$h = New-Fixture; Set-Content "$($h.Plans)\.final-review-plan-x.md" 'x'; Assert-Fails $h 'PRIOR_REVIEW'
$h = New-Fixture; (Get-Content $h.Plan) -replace '^Prohibited.*$', '' | Set-Content $h.Plan; Assert-Fails $h 'PROHIBITIONS'
$h = New-Fixture; Remove-Item "$($h.Root)\source\spec.md"; Assert-Fails $h 'REFERENCE'
$h = New-Fixture
$live = @{ planFile = "$($h.Plans)\plan-x.md"; globalStatus = 'RUNNING'; driver = @{ pid = $PID; processStartedAt = (Get-Process -Id $PID).StartTime.ToUniversalTime().ToString('o') } }
$live | ConvertTo-Json | Set-Content "$($h.Plans)\.driver-status.json"; Assert-Fails $h 'DRIVER_ALIVE'

# Close
$r = Invoke-Script $close @('-SourcePlan', $f.Plan, '-Repo', $f.Repo)
Assert-True ($r.Code -eq 1 -and $r.Out -match 'ERROR NO_DONE' -and (Test-Path "$($f.Plans)\plan-x.md")) "does not close without DONE $($r.Out)"
@{ planFile = "$($f.Plans)\plan-x.md"; globalStatus = 'DONE' } | ConvertTo-Json | Set-Content "$($f.Plans)\.driver-status.json"
# Veredicto, Severidad and Rama base are the headings of the driver's final review.
Set-Content "$($f.Plans)\.final-review-plan-x.md" "**Veredicto:** ready`n`n| # | Severidad | Location | Description | Suggested fix |`n|---|---|---|---|---|`n| 1 | MINOR | a:1 | d | f |`n`n## Close`n- Rama base: releaseCandidate`n`n## Rulings`nNone."
Set-Content "$($f.Plans)\foreign.md" 'x'
# A source different from the manifest's (even if its folder exists) touches nothing
$r = Invoke-Script $close @('-SourcePlan', "$($f.Root)\source\plan-x.md", '-Repo', $f.Repo)
Assert-True ($r.Code -eq 1 -and $r.Out -match 'ERROR NO_DONE' -and $r.Out -match "is not the manifest's") "different source $($r.Out)"
Assert-True (-not (Test-Path "$($f.Root)\source\.final-review-plan-x.md") -and -not (Test-Path "$($f.Root)\source\.controller-state.plan-x.done.json")) 'different source: writes nothing'
Assert-True ((Test-Path "$($f.Plans)\plan-x.md") -and (Test-Path "$($f.Plans)\.final-review-plan-x.md") -and (Test-Path $cs) -and (Test-Path "$($f.Src)\.controller-state.json")) 'different source: deletes nothing'
$r = Invoke-Script $close @('-SourcePlan', $f.Plan, '-Repo', $f.Repo)
Assert-True ($r.Code -eq 0 -and $r.Out -match 'Veredicto' -and $r.Out -match 'Rama base: releaseCandidate' -and $r.Out -match 'MINOR' -and $r.Out -notmatch 'Rulings') "output $($r.Out)"
Assert-True ((Test-Path "$($f.Src)\.controller-state.plan-x.done.json") -and (Test-Path "$($f.Src)\.final-review-plan-x.md") -and -not (Test-Path "$($f.Src)\.controller-state.json")) 'back to the source'
Assert-True (-not (Test-Path "$($f.Plans)\plan-x.md") -and -not (Test-Path "$($f.Repo)\docs\superpowers\spec.md") -and -not (Test-Path $cs)) 'deletes the copy'
Assert-True (Test-Path "$($f.Plans)\foreign.md") 'keeps foreign files'

# Another close of the same plan: the previous one is kept with -N and the base names hold the new one
$doneState = "$($f.Src)\.controller-state.plan-x.done.json"; $doneReview = "$($f.Src)\.final-review-plan-x.md"
function Close-Again([string]$ReviewText, [string]$SourcePath) {
    $r = Prep $f
    Assert-True ($r.Code -eq 0) "prepare again $($r.Out)"
    Set-Content $cs '{"plan":"plan-x.md","completed_levels":[0,1,2],"current_level":3}'
    Set-Content "$($f.Plans)\.final-review-plan-x.md" "**Veredicto:** $ReviewText"
    $r = Invoke-Script $close @('-SourcePlan', $SourcePath, '-Repo', $f.Repo)
    Assert-True ($r.Code -eq 0) "close again $($r.Out)"
}
Close-Again 'second' $f.Plan
Assert-True ((Completed $doneState) -eq 3 -and (Get-Content $doneReview -Raw) -match 'second') 'base names with the new one'
Assert-True ((Completed "$($f.Src)\.controller-state.plan-x-2.done.json") -eq 2) 'keeps the previous checkpoint'
$old = Get-Content "$($f.Src)\.final-review-plan-x-2.md" -Raw
Assert-True ($old -match 'ready' -and $old -match 'MINOR' -and $old -notmatch 'second') 'keeps the previous review'
# Third close, with the path in uppercase: next free name; identical content is not duplicated
Close-Again 'third' "$($f.Src.ToUpper())\plan-x.md"
Assert-True ((Get-Content "$($f.Src)\.final-review-plan-x-3.md" -Raw) -match 'second' -and (Get-Content "$($f.Src)\.final-review-plan-x-2.md" -Raw) -match 'ready' -and (Get-Content $doneReview -Raw) -match 'third') 'next free name'
Assert-True (-not (Test-Path "$($f.Src)\.controller-state.plan-x-3.done.json")) 'identical checkpoint: not duplicated'

# .. references of any extension; folders, commands and wildcards neither copy nor fail
function Add-PlanLines($F, [string]$Lines) {
    (Get-Content $F.Plan -Raw).Replace('## Dependency Map', "$Lines`n`n## Dependency Map") | Set-Content $F.Plan
}
$g = New-Fixture
New-Item -ItemType Directory -Force "$($g.Root)\source\data", "$($g.Root)\source\folder", "$($g.Root)\source\design notes" | Out-Null
foreach ($p in 'data\x.json', 'data\y.yaml', 'folder\inside.txt', 'design notes\final plan.md', 'design notes\data v2.json') { Set-Content "$($g.Root)\source\$p" 'x' }
Set-Content "$($g.Src)\contract.json" '{}'
Add-PlanLines $g @'
Data: `..\data\x.json:12`, [y](../data/y.yaml#sec), `..\folder`, [folder](../folder/#sec) and `contract.json`.
Commands: `..\scripts\run.ps1 -Mode x`, `..\scripts\run.ps1 -Output report.md`, `..\gradlew build`,
`..\data\*.json`, `../data/<name>.json` and `..\a.ps1 "b c" | d`.
With spaces: `..\design notes\final plan.md` and `..\design notes\data v2.json`. Bare: ..\data\bare.json
'@
$r = Prep $g
Assert-True ($r.Code -eq 0) "valid references $($r.Out)"
$super = "$($g.Repo)\docs\superpowers"
foreach ($p in 'data\x.json', 'data\y.yaml', 'design notes\final plan.md', 'design notes\data v2.json') { Assert-True (Test-Path "$super\$p") "missing reference $p $($r.Out)" }
Assert-True (-not (Test-Path "$super\folder") -and -not (Test-Path "$($g.Plans)\contract.json")) 'does not copy folders or bare names that are not .md'

# .. references that are not Markdown and are missing or leave docs\superpowers\
$h = New-Fixture
Set-Content "$($h.Root)\outside.txt" 'x'
Add-PlanLines $h @'
Missing: `..\data\missing.json`, [z](<../data/not here.yaml>) and `..\other notes\does not exist.md`. Outside: `..\..\outside.txt`.
'@
$r = Prep $h
foreach ($missing in '..\data\missing.json', '../data/not here.yaml', '..\other notes\does not exist.md') {
    Assert-True ($r.Code -eq 1 -and $r.Out -match [regex]::Escape("ERROR REFERENCE: '$missing' does not exist")) "missing without error: $missing $($r.Out)"
}
Assert-True ($r.Out -match [regex]::Escape("ERROR REFERENCE: '..\..\outside.txt' would leave")) "outside without error $($r.Out)"
Assert-True (-not (Test-Path "$($h.Plans)\.driver-copy.plan-x.json")) 'broken references: does not copy'

# A missing absolute path, of any extension, only warns
$h = New-Fixture
Add-PlanLines $h 'Data: `Q:\does\not\exist\a.json`.'
$r = Prep $h @('-CheckOnly')
Assert-True ($r.Code -eq 0 -and $r.Out -match [regex]::Escape("WARNING REFERENCE: 'Q:\does\not\exist\a.json' does not exist")) "absolute path warning $($r.Out)"

# A source folder named plans: a .. reference to a target control file does not overwrite it
$r = Join-Path ([IO.Path]::GetTempPath()) "orq-$([guid]::NewGuid().ToString('N'))"
$script:roots += $r
$src = "$r\plans"; $repo = "$r\repo"; $plans = "$repo\docs\superpowers\plans"
New-Item -ItemType Directory -Force $src, $plans | Out-Null
git -C $repo init -q -b master
Set-Content "$repo\.gitignore" 'docs/'
git -C $repo add .gitignore
git -C $repo -c user.name=t -c user.email=t@t commit -qm init
git -C $repo checkout -qb hotfix/x-rc
Set-Content "$src\plan-x.md" @'
# Plan x
Prohibited: push, merge and deploy.
State: `..\plans\.controller-state.json`.

## Dependency Map

| Task | Depends on | Level |
|---|---|---|
| T1: a | none | 0 |
| T2: b | T1 | 1 |
'@
Set-Content "$src\.controller-state.json" '{"plan":"plan-x.md","completed_levels":[0],"current_level":1}'
$cs = "$plans\.controller-state.json"
$r = Invoke-Script $prep @('-SourcePlan', "$src\plan-x.md", '-Repo', $repo, '-Branch', 'hotfix/x-rc')
Assert-True ($r.Code -eq 0 -and (Completed $cs) -eq 1) "reference to the checkpoint: first copy $($r.Out)"
Set-Content $cs '{"plan":"plan-x.md","completed_levels":[0,1],"current_level":2}'
$r = Invoke-Script $prep @('-SourcePlan', "$src\plan-x.md", '-Repo', $repo, '-Branch', 'hotfix/x-rc')
Assert-True ($r.Code -eq 0 -and (Completed $cs) -eq 2) "reference to the checkpoint: no going back $($r.Out)"

$script:roots | Remove-Item -Recurse -Force
Write-Host "OK $script:count"
