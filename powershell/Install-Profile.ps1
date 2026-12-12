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
      3. Copies missing profile.d\*.example files next to it.
      4. Writes the Windows PowerShell 5.1 loader,
         Documents\WindowsPowerShell\profile.ps1, which dot-sources the
         PowerShell 7 file (backing up any other file it replaces).
      5. Builds the completion cache (Update-ProfileCompletion) in a child
         pwsh process.
    -Uninstall undoes the latest recorded installation and preserves edited
    files. profile.d\ and the completion cache are left in place.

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

$DocumentsPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($DocumentsPath)
$target = Join-Path $DocumentsPath 'PowerShell\profile.ps1'
$completionName = 'profile-completion.ps1'
$completionTarget = Join-Path (Split-Path -Parent $target) $completionName
$loader = Join-Path $DocumentsPath 'WindowsPowerShell\profile.ps1'
$installDir = Split-Path -Parent $target
$paths = [ordered]@{ profile = $target; 'completion script' = $completionTarget; '5.1 loader' = $loader }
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

function Unblock-CurrentScript {
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Item, [string]$Path, [string]$Action)
    if ('Zone.Identifier' -in (Get-Item -LiteralPath $Path -Stream *).Stream) {
        if ($PSCmdlet.ShouldProcess($Path, 'Remove Mark of the Web')) {
            Unblock-File -LiteralPath $Path -Confirm:$false
            $Action += '; unblocked'
        }
        elseif ($WhatIfPreference) { $Action += '; would unblock' }
        else { $Action += '; unblock skipped' }
    }
    Write-Step $Item $Action $Path
}

function Get-ProfileFileVersion {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $m = Select-String -LiteralPath $Path -Pattern "^\`$global:ProfileVersion\s*=\s*'([^']+)'" | Select-Object -First 1
    if ($m) { $m.Matches[0].Groups[1].Value } else { 'unversioned' }
}

# The ending names the owner, so these files can't be confused with other .bak
# files. Through r1.4.0 the ending was .bak; -Uninstall accepts both.
$backupExtension = '.profile-backup'
function Get-BackupPattern {
    # Regex for the names of this installer's backups of Path.
    param([string]$Path)
    '^' + [regex]::Escape((Split-Path -Leaf $Path)) + '\.\d{8}-\d{6}(z\d+)?\.(profile-backup|bak)$'
}

function Backup-File {
    # Copies Path to Path.<timestamp>.profile-backup and returns the backup's path.
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Path)
    $prefix = '{0}.{1}' -f $Path, (Get-Date -Format 'yyyyMMdd-HHmmss')
    $backup = $prefix + $backupExtension
    $sequence = 0
    while (Test-Path -LiteralPath $backup) {
        $sequence++
        $backup = '{0}z{1:D6}{2}' -f $prefix, $sequence, $backupExtension
    }
    if ($PSCmdlet.ShouldProcess($Path, "Back up to $backup")) {
        Copy-Item -LiteralPath $Path -Destination $backup
    }
    elseif (-not $WhatIfPreference) { throw "Backup declined for $Path. Installation stopped." }
    $backup
}

# Serialize installer runs for this Documents folder, including backup selection.
$hash = [Security.Cryptography.SHA256]::Create()
try {
    $identity = [IO.Path]::GetFullPath($target).ToUpperInvariant()
    $mutexName = 'InstallProfile-' + [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($identity)))
}
finally { $hash.Dispose() }
$mutex = [Threading.Mutex]::new($false, $mutexName)
try {
try { $locked = $mutex.WaitOne(0) }
catch [Threading.AbandonedMutexException] { $locked = $true }
if (-not $locked) { throw 'Another profile installation or uninstall is running.' }

# One receipt per update keeps earlier rollback points available. Publish it
# only after the scripts are in place. An idempotent run adds no receipt.
$latest = Get-ChildItem -LiteralPath $installDir -Filter 'profile-install-*.json' -File -ErrorAction SilentlyContinue |
    Where-Object Name -Match '^profile-install-[0-9]{10}\.json$' | Sort-Object Name | Select-Object -Last 1
if ($Uninstall) {
    if ($latest) {
        $entries = Get-Content -LiteralPath $latest.FullName -Raw | ConvertFrom-Json
        $pending = @()
        foreach ($entry in $entries) {
            $path = $paths[$entry.Item]
            if (-not $path -or $entry.Hash -notmatch '^[a-f0-9]{64}$') { throw "Invalid installation receipt: $latest" }
            $current = if (Test-Path -LiteralPath $path) { (Get-FileHash -LiteralPath $path).Hash }
            $backup = $null
            if ($entry.Backup) {
                if ($entry.Backup -notmatch (Get-BackupPattern $path)) { throw "Invalid backup name in $latest" }
                $backup = Join-Path (Split-Path -Parent $path) $entry.Backup
                if (-not (Test-Path -LiteralPath $backup)) {
                    if ($current -and $current -eq $entry.PreviousHash) { continue } # already restored on a prior attempt
                    throw "Cannot restore $path because its recorded backup is missing: $backup"
                }
                if ((Get-FileHash -LiteralPath $backup).Hash -ne $entry.PreviousHash) { throw "Backup has changed: $backup" }
            }
            if ($current -and $current -ne $entry.Hash) {
                Write-Warning "Uninstall paused. Preserve or move your edited file before retrying: $path"
                Write-Step $entry.Item 'left alone (edited)' $path
                exit 1   # nothing was undone; callers must not read this as success
            }
            $pending += [pscustomobject]@{ Item = $entry.Item; Path = $path; Backup = $backup; Exists = [bool]$current }
        }
        if ($PSCmdlet.ShouldProcess($DocumentsPath, "Undo installation recorded in $($latest.Name)")) {
            foreach ($file in $pending) {
                if ($file.Backup) {
                    Move-Item -LiteralPath $file.Backup -Destination $file.Path -Force
                    Write-Step $file.Item "restored $(Split-Path -Leaf $file.Backup)" $file.Path
                }
                elseif ($file.Exists) {
                    Remove-Item -LiteralPath $file.Path
                    Write-Step $file.Item 'removed' $file.Path
                }
            }
            Remove-Item -LiteralPath $latest.FullName
        }
        elseif ($WhatIfPreference) {
            foreach ($file in $pending) {
                if ($file.Backup) { Write-Step $file.Item "would restore $(Split-Path -Leaf $file.Backup)" $file.Path }
                elseif ($file.Exists) { Write-Step $file.Item 'would remove' $file.Path }
            }
        }
    }
    else {
        # Legacy installations do not prove ownership of a surviving target.
        $survivors = @()
        foreach ($item in $paths.Keys) {
            $path = $paths[$item]
            $leaf = Split-Path -Leaf $path
            $pattern = Get-BackupPattern $path
            $backup = Get-ChildItem -LiteralPath (Split-Path -Parent $path) -Filter "$leaf.*" -File -ErrorAction SilentlyContinue |
                Where-Object Name -Match $pattern | Sort-Object Name | Select-Object -Last 1
            if ($backup -and -not (Test-Path -LiteralPath $path)) {
                if ($PSCmdlet.ShouldProcess($path, "Restore $($backup.Name)")) {
                    Move-Item -LiteralPath $backup.FullName -Destination $path
                    Write-Step $item "restored $($backup.Name)" $path
                }
                elseif ($WhatIfPreference) { Write-Step $item "would restore $($backup.Name)" $path }
            }
            elseif (Test-Path -LiteralPath $path) {
                $survivors += $path
                Write-Step $item 'left alone (no install record)' $path
            }
            else { Write-Step $item 'not installed' $path }
        }
        if ($survivors) {
            Write-Warning ("No install record is left to undo, so these files stay. " +
                "If you don't need them, delete them yourself (guide section 5, 'Removing the profile completely'): " +
                ($survivors -join ', '))
        }
    }
    Write-Step 'profile.d, completion cache' 'left in place' (Join-Path $installDir 'profile.d')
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
# Files this run may write, and whether each was there before, so a failed
# run can leave the previous installation intact. Otherwise a retry would
# back up a half-updated set, and -Uninstall would restore that mix.
$written = @($target) + @(if ($usesCompletion) { $completionTarget }) + @(if (-not $SkipLoader) { $loader })
$changed = @{}
$existed = @{}
foreach ($path in $written) { $existed[$path] = Test-Path -LiteralPath $path }

try {
    if (-not $profileMatches -or ($usesCompletion -and -not $completionMatches) -or (-not $SkipLoader -and -not $loaderMatches)) {
        if (Test-Path -LiteralPath $target) { $backups[$target] = Backup-File -Path $target }
        if ($usesCompletion -and (Test-Path -LiteralPath $completionTarget)) { $backups[$completionTarget] = Backup-File -Path $completionTarget }
        if ((Test-Path -LiteralPath $loader) -and (-not $SkipLoader -or $loaderMatches)) { $backups[$loader] = Backup-File -Path $loader }
    }

    # Deploy the dependency first so a fresh profile can load immediately.
    if ($usesCompletion) {
        if ($completionMatches) {
            Unblock-CurrentScript -Item 'completion script' -Path $completionTarget -Action 'up to date'
        }
        else {
            if ($PSCmdlet.ShouldProcess($completionTarget, 'Install completion script')) {
                New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
                Copy-Item -LiteralPath $completionSource -Destination $completionTarget -Force
                Unblock-File -LiteralPath $completionTarget
                $changed[$completionTarget] = $true
            }
            Write-Step 'completion script' 'installed' $completionTarget
        }
    }

    # 2. The profile.
    $oldVersion = Get-ProfileFileVersion -Path $target
    if ($profileMatches) {
        Unblock-CurrentScript -Item 'profile' -Path $target -Action "up to date ($newVersion)"
    }
    else {
        if ($PSCmdlet.ShouldProcess($target, "Install profile $newVersion")) {
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
            Copy-Item -LiteralPath $Source -Destination $target -Force
            Unblock-File -LiteralPath $target
            $changed[$target] = $true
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
        if (Test-Path -LiteralPath $dest) {
            Write-Step 'profile.d example' 'kept existing example' $dest
            continue
        }
        if ($PSCmdlet.ShouldProcess($dest, 'Copy example')) {
            New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
            [IO.File]::Copy($example.FullName, $dest, $false)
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
            $changed[$loader] = $true
        }
        Write-Step '5.1 loader' 'written' $loader
    }
    if ($changed.Count) {
        $entries = foreach ($item in $paths.Keys) {
            $path = $paths[$item]
            if (-not $changed[$path] -and -not $backups[$path]) { continue }
            $backup = $backups[$path]
            if ($backup -and -not (Test-Path -LiteralPath $backup)) { throw "Missing installation backup: $backup" }
            $backupName = if ($backup) { Split-Path -Leaf $backup }
            $previousHash = if ($backup) { (Get-FileHash -LiteralPath $backup).Hash }
            [pscustomobject]@{
                Item = $item
                Hash = (Get-FileHash -LiteralPath $path).Hash
                Backup = [string]$backupName
                PreviousHash = [string]$previousHash
            }
        }
        $sequence = if ($latest) { 1 + [long]($latest.BaseName.Substring('profile-install-'.Length)) } else { 1 }
        $receipt = Join-Path $installDir ('profile-install-{0:D10}.json' -f $sequence)
        $tempReceipt = Join-Path $installDir ([IO.Path]::GetRandomFileName())
        try {
            [IO.File]::WriteAllText($tempReceipt, (ConvertTo-Json -InputObject @($entries)))
            [IO.File]::Move($tempReceipt, $receipt)
        }
        finally { if ([IO.File]::Exists($tempReceipt)) { [IO.File]::Delete($tempReceipt) } }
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
    $command = "try { `$ProfileFailFast = `$true; Import-Module PSReadLine -ErrorAction Stop; . '$($target.Replace("'", "''"))'; " +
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
}
finally {
    if ($locked) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
