<#
.SYNOPSIS
    Install, update, or remove the annotated PowerShell profile (profile.ps1).

.DESCRIPTION
    Install (the default):
      1. Warns if the execution policy would block the profile.
      2. Places profile-completion.ps1 and profile.ps1 under Documents\PowerShell
         and unblocks the installed scripts. On update, dated backups preserve
         the previous shared scripts and managed loader for rollback. If steps
         2 to 4 fail, the files are put back as they were and the error is
         rethrown, so a retry starts from the previous installation.
      3. Copies the profile.d\*.example files next to it.
      4. Writes the Windows PowerShell 5.1 loader,
         Documents\WindowsPowerShell\profile.ps1, which dot-sources the
         PowerShell 7 file (backing up any other file it replaces).
      5. Builds the completion cache (Update-ProfileCompletion) in a child
         pwsh process.
    -Uninstall restores the newest backups, or removes the files if there
    are none. profile.d\ and the completion cache are left in place.

    Run it from a checkout of this folder. If the folder came from a ZIP
    download, first:  Get-ChildItem -Recurse | Unblock-File
    Works in Windows PowerShell 5.1 and PowerShell 7. ASCII only.

.PARAMETER DocumentsPath
    The Documents folder to install into. Defaults to the real one (which
    follows OneDrive redirection); the tests point it at a scratch folder.

.EXAMPLE
    .\Install-Profile.ps1 -WhatIf
    Shows what would change, changing nothing.

.EXAMPLE
    .\Install-Profile.ps1
    Installs or updates; prints one line per step.

.EXAMPLE
    .\Install-Profile.ps1 -Uninstall
    Puts back what was there before.
#>
[CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Install')]
param(
    [Parameter(ParameterSetName = 'Install')]
    [string]$Source = (Join-Path $PSScriptRoot 'profile.ps1'),

    [string]$DocumentsPath = [Environment]::GetFolderPath('MyDocuments'),

    [Parameter(ParameterSetName = 'Install')]
    [switch]$SkipLoader,

    [Parameter(ParameterSetName = 'Install')]
    [switch]$SkipCompletionCache,

    [Parameter(ParameterSetName = 'Uninstall', Mandatory)]
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'

$target = Join-Path $DocumentsPath 'PowerShell\profile.ps1'
$completionName = 'profile-completion.ps1'
$completionTarget = Join-Path (Split-Path -Parent $target) $completionName
$loader = Join-Path $DocumentsPath 'WindowsPowerShell\profile.ps1'
$marker = '# Loader written by Install-Profile.ps1'
# The loader finds the PowerShell 7 profile relative to its own folder, so it
# keeps working when OneDrive moves Documents.
$loaderText = @'
# Loader written by Install-Profile.ps1 for Windows PowerShell 5.1.
# Load the shared PowerShell\profile.ps1 relative to this Documents folder,
# including when Documents is redirected. Put machine-specific settings in
# PowerShell\profile.d\90-local.ps1 so both editions pick them up.
$__profileShared = Join-Path (Split-Path -Parent $PSScriptRoot) 'PowerShell\profile.ps1'
if (Test-Path -LiteralPath $__profileShared) { . $__profileShared }
Remove-Variable -Name __profileShared -ErrorAction SilentlyContinue
'@

function Write-Step {
    param([string]$Item, [string]$Action, [string]$Path)
    [pscustomobject]@{ Item = $Item; Action = $Action; Path = $Path }
}

function Get-ProfileFileVersion {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $m = Select-String -LiteralPath $Path -Pattern "^\`$global:ProfileVersion\s*=\s*'([^']+)'" | Select-Object -First 1
    if ($m) { $m.Matches[0].Groups[1].Value } else { 'unversioned' }
}

function Backup-File {
    # Copies Path to Path.<timestamp>.bak and returns the backup's path.
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Path)
    $prefix = '{0}.{1}' -f $Path, (Get-Date -Format 'yyyyMMdd-HHmmss')
    $backup = "$prefix.bak"
    $sequence = 0
    while (Test-Path -LiteralPath $backup) {
        $sequence++
        $backup = '{0}z{1:D6}.bak' -f $prefix, $sequence
    }
    if ($PSCmdlet.ShouldProcess($Path, "Back up to $backup")) {
        Copy-Item -LiteralPath $Path -Destination $backup
    }
    $backup
}

function Restore-NewestBackup {
    # Puts back the newest Path.*.bak; removes Path if there is none.
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Item, [string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return (Write-Step $Item 'not installed' $Path) }
    $dir = Split-Path -Parent $Path
    $leaf = Split-Path -Leaf $Path
    $newest = Get-ChildItem -LiteralPath $dir -Filter "$leaf.*.bak" -ErrorAction SilentlyContinue |
        Sort-Object Name | Select-Object -Last 1
    if ($newest) {
        if ($PSCmdlet.ShouldProcess($Path, "Restore $($newest.Name)")) {
            Move-Item -LiteralPath $newest.FullName -Destination $Path -Force
        }
        Write-Step $Item "restored $($newest.Name)" $Path
    }
    else {
        if ($PSCmdlet.ShouldProcess($Path, 'Remove')) { Remove-Item -LiteralPath $Path }
        Write-Step $Item 'removed' $Path
    }
}

# --- Uninstall ------------------------------------------------------------------
if ($Uninstall) {
    $usesCompletion = (Test-Path -LiteralPath $target) -and (Select-String -LiteralPath $target -SimpleMatch $completionName -Quiet)
    $profileBackup = Get-ChildItem -LiteralPath (Split-Path -Parent $target) -Filter 'profile.ps1.*.bak' -ErrorAction SilentlyContinue |
        Sort-Object Name | Select-Object -Last 1
    $stillNeeded = $profileBackup -and (Select-String -LiteralPath $profileBackup.FullName -SimpleMatch $completionName -Quiet)
    Restore-NewestBackup -Item 'profile' -Path $target
    if ($usesCompletion) {
        $completionBackup = Get-ChildItem -LiteralPath (Split-Path -Parent $target) -Filter "$completionName.*.bak" | Select-Object -First 1
        if ($completionBackup -or -not $stillNeeded) {
            Restore-NewestBackup -Item 'completion script' -Path $completionTarget
        }
    }
    if ((Test-Path -LiteralPath $loader) -and (Select-String -LiteralPath $loader -SimpleMatch $marker -Quiet)) {
        Restore-NewestBackup -Item '5.1 loader' -Path $loader
    }
    else {
        Write-Step '5.1 loader' 'left alone (not ours, or absent)' $loader
    }
    Write-Step 'profile.d, completion cache' 'left in place' (Join-Path (Split-Path -Parent $target) 'profile.d')
    return
}

# --- Install --------------------------------------------------------------------
if (-not (Test-Path -LiteralPath $Source)) { throw "Source profile not found: $Source" }
$newVersion = Get-ProfileFileVersion -Path $Source

# 1. Execution policy: report only; changing it is the user's decision.
$policy = Get-ExecutionPolicy
if ($policy -in 'Restricted', 'AllSigned', 'Undefined') {
    Write-Warning ("Execution policy is $policy, which blocks an unsigned profile. " +
        'Run: Set-ExecutionPolicy RemoteSigned -Scope CurrentUser (in each edition you use).')
}

$profileMatches = (Test-Path -LiteralPath $target) -and
    (Get-FileHash -LiteralPath $target).Hash -eq (Get-FileHash -LiteralPath $Source).Hash
$usesCompletion = Select-String -LiteralPath $Source -SimpleMatch $completionName -Quiet
if ($usesCompletion) {
    $completionSource = Join-Path (Split-Path -Parent (Get-Item -LiteralPath $Source).FullName) $completionName
    if (-not (Test-Path -LiteralPath $completionSource)) { throw "Missing completion script: $completionSource" }
    $completionMatches = (Test-Path -LiteralPath $completionTarget) -and
        (Get-FileHash -LiteralPath $completionSource).Hash -eq (Get-FileHash -LiteralPath $completionTarget).Hash
}
$loaderMatches = (Test-Path -LiteralPath $loader) -and ((Get-Content -LiteralPath $loader -Raw).Trim() -eq $loaderText.Trim())

# Keep the shared scripts and existing loader from the same installation
# together, even when just one file changes.
$backups = @{}
if (-not $profileMatches -or ($usesCompletion -and -not $completionMatches) -or (-not $SkipLoader -and -not $loaderMatches)) {
    if (Test-Path -LiteralPath $target) { $backups[$target] = Backup-File -Path $target }
    if ($usesCompletion -and (Test-Path -LiteralPath $completionTarget)) { $backups[$completionTarget] = Backup-File -Path $completionTarget }
    if ((Test-Path -LiteralPath $loader) -and (-not $SkipLoader -or $loaderMatches)) { $backups[$loader] = Backup-File -Path $loader }
}
# Files this run may write, and whether each was there before, so a failed
# run can leave the previous installation intact. Otherwise a retry would
# back up a half-updated set, and -Uninstall would restore that mix.
$written = @($target) + @(if ($usesCompletion) { $completionTarget }) + @(if (-not $SkipLoader) { $loader })
$existed = @{}
foreach ($path in $written) { $existed[$path] = Test-Path -LiteralPath $path }

try {
    # Deploy the dependency first so a fresh profile can load immediately.
    if ($usesCompletion) {
        if ($completionMatches) {
            Write-Step 'completion script' 'up to date' $completionTarget
        }
        else {
            if ($PSCmdlet.ShouldProcess($completionTarget, 'Install completion script')) {
                New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
                Copy-Item -LiteralPath $completionSource -Destination $completionTarget -Force
                Unblock-File -LiteralPath $completionTarget
            }
            Write-Step 'completion script' 'installed' $completionTarget
        }
    }

    # 2. The profile.
    $oldVersion = Get-ProfileFileVersion -Path $target
    if ($profileMatches) {
        Write-Step 'profile' "up to date ($newVersion)" $target
    }
    else {
        if ($PSCmdlet.ShouldProcess($target, "Install profile $newVersion")) {
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
            Copy-Item -LiteralPath $Source -Destination $target -Force
            Unblock-File -LiteralPath $target
        }
        $action = if ($oldVersion -eq $newVersion) { "updated (edited copy of $newVersion replaced)" }
                  elseif ($oldVersion) { "updated $oldVersion -> $newVersion" }
                  else { "installed $newVersion" }
        Write-Step 'profile' $action $target
    }

    # 3. profile.d examples (never a real *.ps1: those are the user's).
    $exampleDir = Join-Path (Split-Path -Parent $Source) 'profile.d'
    $targetDir = Join-Path (Split-Path -Parent $target) 'profile.d'
    foreach ($example in Get-ChildItem -LiteralPath $exampleDir -Filter '*.example' -ErrorAction SilentlyContinue) {
        $dest = Join-Path $targetDir $example.Name
        if ((Test-Path -LiteralPath $dest) -and (Get-FileHash -LiteralPath $dest).Hash -eq (Get-FileHash -LiteralPath $example.FullName).Hash) {
            Write-Step 'profile.d example' 'up to date' $dest
            continue
        }
        if ($PSCmdlet.ShouldProcess($dest, 'Copy example')) {
            New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
            Copy-Item -LiteralPath $example.FullName -Destination $dest -Force
        }
        Write-Step 'profile.d example' 'copied' $dest
    }

    # 4. The Windows PowerShell 5.1 loader.
    if ($SkipLoader) {
        Write-Step '5.1 loader' 'skipped' $loader
    }
    elseif ($loaderMatches) {
        Write-Step '5.1 loader' 'up to date' $loader
    }
    else {
        if ($PSCmdlet.ShouldProcess($loader, 'Write the 5.1 loader')) {
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $loader) | Out-Null
            Set-Content -LiteralPath $loader -Value $loaderText -Encoding ascii
        }
        Write-Step '5.1 loader' 'written' $loader
    }
}
catch {
    # Put back this run's backups and remove files it created, then fail.
    $failure = $_
    foreach ($path in $backups.Keys) {
        try {
            if (Test-Path -LiteralPath $backups[$path]) { Move-Item -LiteralPath $backups[$path] -Destination $path -Force }
        }
        catch { Write-Warning "Could not restore $path from $($backups[$path]): $($_.Exception.Message)" }
    }
    foreach ($path in $written) {
        try {
            if (-not $existed[$path] -and (Test-Path -LiteralPath $path)) { Remove-Item -LiteralPath $path }
        }
        catch { Write-Warning "Could not remove $($path): $($_.Exception.Message)" }
    }
    Write-Warning 'Install failed. The previous profile, completion script, and loader were put back.'
    throw $failure
}

# 5. Completion cache, built by the installed profile in a clean child process.
$pwsh = Get-Command -Name pwsh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($SkipCompletionCache) {
    Write-Step 'completion cache' 'skipped' ''
}
elseif (-not $pwsh) {
    Write-Step 'completion cache' 'skipped (pwsh not found)' ''
}
elseif ($PSCmdlet.ShouldProcess('completion cache', 'Update-ProfileCompletion')) {
    $command = "try { Import-Module PSReadLine -ErrorAction Stop; . '$($target.Replace("'", "''"))'; " +
        "Update-ProfileCompletion -ErrorAction Stop | ForEach-Object { '{0}={1}' -f `$_.Tool, `$_.Status } } " +
        "catch { Write-Output `$_.Exception.Message; exit 1 }"
    $result = & $pwsh.Source -NoProfile -NonInteractive -Command $command
    if ($LASTEXITCODE -ne 0) {
        throw "Completion cache process failed (exit $LASTEXITCODE): $($result -join ', ')"
    }
    $cached = @($result | Where-Object { $_ -like '*=cached' } | ForEach-Object { ($_ -split '=')[0] })
    $failed = @($result | Where-Object { $_ -like '*=failed' } | ForEach-Object { ($_ -split '=')[0] })
    $summary = 'cached: ' + $(if ($cached) { $cached -join ', ' } else { 'none' })
    if ($failed) { $summary += '; failed: ' + ($failed -join ', ') }
    Write-Step 'completion cache' $summary ''
}

if (-not $WhatIfPreference) {
    Write-Host 'Done. Open a new tab, then check $ProfileVersion and $ProfileLoadMs.'
}
