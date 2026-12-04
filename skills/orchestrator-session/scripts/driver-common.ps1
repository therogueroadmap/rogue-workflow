# Functions shared by the driver-*.ps1 scripts. Loaded with dot-source, so it only
# defines functions: no param, no global preferences and no exit.

# scripts folder of the installed multisession-dev-plugin. The therogueroadmap marketplace key
# wins; otherwise any multisession-dev-plugin@<marketplace> key is accepted.
function Get-DriverRoot([string]$InstalledPluginsPath = (Join-Path $HOME '.claude\plugins\installed_plugins.json')) {
    $plugins = (Read-JsonRetry $InstalledPluginsPath).plugins
    $keys = @('multisession-dev-plugin@therogueroadmap') +
        @($plugins.PSObject.Properties.Name | Where-Object { $_ -like 'multisession-dev-plugin@*' } | Sort-Object)
    foreach ($key in $keys) {
        $path = @($plugins.$key)[0].installPath
        if ($path) { return (Join-Path $path 'scripts') }
    }
    throw ("multisession-dev-plugin is not installed (not found in '$InstalledPluginsPath'). It is the recommended " +
        "setup for plans with three or more levels; install it with '/plugin install multisession-dev-plugin@therogueroadmap'. " +
        'Without it, the orchestrator runs one subagent per level instead of the driver.')
}

function Get-PlanLeaf([string]$Path) { [IO.Path]::GetFileNameWithoutExtension($Path) }

# Absolute path relative to the current PowerShell location, without a trailing separator.
function Resolve-FullPath([string]$Path) {
    $full = [IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path))
    return [IO.Path]::TrimEndingDirectorySeparator($full)
}

# $true if $Path is $Dir or is inside $Dir (both absolute).
function Test-PathUnder([string]$Path, [string]$Dir) {
    return "$Path\".StartsWith("$Dir\", [StringComparison]::OrdinalIgnoreCase)
}

# JSON that another process may be rewriting: 5 attempts 100 ms apart and, failing that, $null.
function Read-JsonRetry([string]$Path) {
    for ($i = 1; $i -le 5; $i++) {
        try {
            $value = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
            if ($null -ne $value) { return $value }
        }
        catch { }
        if ($i -lt 5) { Start-Sleep -Milliseconds 100 }
    }
    return $null
}

# The driver.pid process exists and started when the status says (5 s margin): this way a
# PID reused by another process does not count as a live driver.
function Test-DriverAlive($Status) {
    $driver = $Status.driver
    if (-not $driver.pid -or -not $driver.processStartedAt) { return $false }
    try {
        $actual = (Get-Process -Id ([int]$driver.pid) -ErrorAction Stop).StartTime.ToUniversalTime()
        # ConvertFrom-Json turns ISO dates into [datetime]; text is accepted too.
        $stamp = $driver.processStartedAt
        $declared = if ($stamp -is [datetime]) { $stamp.ToUniversalTime() }
        else { [datetimeoffset]::Parse([string]$stamp, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal).UtcDateTime }
    }
    catch { return $false }
    return ([Math]::Abs(($actual - $declared).TotalSeconds) -le 5)
}

# File name of the plan declared by a checkpoint (plan) or a status (planFile).
function Get-DeclaredPlanName($Value) {
    if ([string]::IsNullOrWhiteSpace([string]$Value)) { return $null }
    return (Split-Path -Leaf ([string]$Value))
}

# Completed levels of a checkpoint; without the property they are 0 (not 1, as @($null) would give).
function Get-CompletedLevels($State) {
    if ($null -eq $State.completed_levels) { return }
    return $State.completed_levels
}
