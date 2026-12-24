#Requires -Version 7.6
<#
.SYNOPSIS
    Install or update the PowerShell profile, undo one update, or uninstall.
.DESCRIPTION
    Run from a checkout on Windows. Both profile.ps1 and profile-completion.ps1
    are installed together. Numbered copies in PowerShell\profile-backups
    preserve the previous files. Recovery retains these copies and stops on
    edits. Move an edited file somewhere safe before retrying recovery.
    A retry can finish an interrupted install using the staged files even
    after the checkout moves. A further install still requires both sources.
    Examples and the completion cache are left in place during recovery.
.PARAMETER Source
    Profile script. The completion script and profile.d are beside this file.
.PARAMETER DocumentsPath
    Override the current user's Documents location, for example for testing.
.PARAMETER SkipCompletionCache
    Skip building the cache in a fresh pwsh process.
.PARAMETER Undo
    Reverse the most recent active install or update.
.PARAMETER Uninstall
    Return both files to their state before the first active installation.
.EXAMPLE
    .\Install-Profile.ps1 -WhatIf
.EXAMPLE
    .\Install-Profile.ps1 -Undo
.EXAMPLE
    .\Install-Profile.ps1 -Uninstall
#>
[CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Install')]
param(
    [Parameter(ParameterSetName = 'Install')]
    [string]$Source = (Join-Path $PSScriptRoot 'profile.ps1'),

    [string]$DocumentsPath = [Environment]::GetFolderPath('MyDocuments'),

    [Parameter(ParameterSetName = 'Install')]
    [switch]$SkipCompletionCache,

    [Parameter(ParameterSetName = 'Undo', Mandatory)]
    [switch]$Undo,

    [Parameter(ParameterSetName = 'Uninstall', Mandatory)]
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'

$DocumentsPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($DocumentsPath)
$target = Join-Path $DocumentsPath 'PowerShell\profile.ps1'
$installDir = Split-Path -Parent $target
$backupDir = Join-Path $installDir 'profile-backups'
# Install the dependency before its consumer. Receipt fields never supply paths.
$files = @(
    @{ Item = 'completion script'; Leaf = 'profile-completion.ps1' }
    @{ Item = 'profile'; Leaf = 'profile.ps1' }
)
foreach ($file in $files) { $file.Path = Join-Path $installDir $file.Leaf }

# pwsh -File has no calling line. Emit text there because exit 1 can
# discard a buffered table. PowerShell callers still receive step objects.
$fileReport = -not $MyInvocation.Line -and $MyInvocation.InvocationName -eq $PSCommandPath
function Write-Step {
    param([string]$Item, [string]$Action, [string]$Path)
    if ($fileReport) { return ('{0,-18} {1} {2}' -f $Item, $Action, $Path).TrimEnd() }
    [pscustomobject]@{ Item = $Item; Action = $Action; Path = $Path }
}

function Get-ProfileFileVersion {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $m = Select-String -LiteralPath $Path -Pattern "^\`$global:ProfileVersion\s*=\s*'([^']+)'" | Select-Object -First 1
    if ($m) { $m.Matches[0].Groups[1].Value } else { 'unversioned' }
}

# Junctions, symbolic links, and unknown reparse points could lead a read,
# write, or delete somewhere else. Cloud files, such as OneDrive's, are reparse
# points too, but only lead to their own contents. PowerShell shows them like
# an unknown type, so ask fsutil for the number (0x9000?01A is a cloud file).
function Assert-NotLink($Entry) {
    if (-not ($Entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return }
    if (-not $Entry.LinkTarget) {
        $tool = Join-Path ([Environment]::SystemDirectory) 'fsutil.exe'
        $answer = @(& $tool reparsepoint query $Entry.FullName 2>$null)
        if ($answer.Count -and $answer[0] -match '0x9000[0-9a-f]01a\s*$') { return }
    }
    throw "Unexpected link: $($Entry.FullName)"
}

# r1 also installed a loader for Windows PowerShell 5.1. It now fails on this
# profile's #Requires line. Only report it: 5.1's folder isn't managed here.
function Write-OldLoaderWarning {
    $path = Join-Path $DocumentsPath 'WindowsPowerShell\profile.ps1'
    try { $first = @([IO.File]::ReadAllLines($path))[0] }
    catch { return }   # absent or unreadable: nothing to report
    if ($first -notlike '# Loader written by Install-Profile.ps1*') { return }
    Write-Warning ("An earlier version left a loader that makes Windows PowerShell 5.1 (powershell.exe) fail on this profile. " +
        'If you added lines of your own to it, remove only the loader lines. Otherwise run: ' +
        "Rename-Item -LiteralPath '$($path.Replace("'", "''"))' -NewName profile.ps1.old")
}

# A link here would redirect everything beneath it. The Documents folder itself
# may be redirected; that is the user's choice. DirectoryInfo also sees a link
# whose target is gone. Attributes is -1 when nothing exists.
function Assert-InstallFolder {
    $paths = @($installDir)
    # Recovery never touches profile.d.
    if (-not ($Undo -or $Uninstall)) { $paths += Join-Path $installDir 'profile.d' }
    foreach ($path in $paths) {
        $entry = [IO.DirectoryInfo]::new($path)
        if ([int]$entry.Attributes -ne -1) { Assert-NotLink $entry }
    }
}

# A staged copy can inherit ReadOnly from the source. Delete only validated
# installer-owned files, keeping the original attribute if deletion fails.
function Remove-OwnedFile($Path) {
    $entry = [IO.FileInfo]::new($Path)
    if (-not $entry.Exists) { return }
    Assert-NotLink $entry
    $readOnly = $entry.IsReadOnly
    if ($readOnly) { $entry.IsReadOnly = $false }
    try { $entry.Delete() }
    catch {
        if ($readOnly) { $entry.IsReadOnly = $true }
        throw
    }
}

function Get-Digest($Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return '' }
    $entry = Get-Item -LiteralPath $Path -Force
    if ($entry.PSIsContainer) { throw "Expected a regular file at $Path" }
    Assert-NotLink $entry
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}

function Assert-Digest($Path, $Expected) {
    if ((Get-Digest $Path) -ne $Expected) { throw "Missing or changed file: $Path" }
}

function Get-LiveState {
    $state = @{}
    foreach ($file in $files) { $state[$file.Item] = Get-Digest $file.Path }
    $state
}

function Read-Record($Folder, $Name) {
    $path = Join-Path $Folder.Path $Name
    try {
        $rows = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($path)) -NoEnumerate
        if ($Name -eq 'staging.json') {
            if ($rows -is [array] -or $rows.Folder -isnot [string] -or $rows.Folder -cne $Folder.Name) { throw 'Folder mismatch' }
            $rows = $rows.Files
        }
        if ($rows -isnot [array] -or $rows.Count -ne 2) { throw 'Expected two records' }
        $index = @{}
        # The hashes come from Get-FileHash, which writes uppercase. -notmatch ignores
        # case on purpose: a hash that only differs in case is still the same hash.
        foreach ($row in $rows) {
            if ($row -isnot [pscustomobject] -or $row.Item -isnot [string] -or $row.Item -notin $files.ForEach({ $_.Item }) -or $index.ContainsKey($row.Item) -or
                $row.InstalledHash -isnot [string] -or $row.InstalledHash -notmatch '^[a-f0-9]{64}\z' -or
                $row.PreviousHash -isnot [string] -or $row.PreviousHash -notmatch '^(?:[a-f0-9]{64})?\z') {
                throw 'Invalid item or hash'
            }
            $index[$row.Item] = $row
        }
        $Folder.Rows = $index
    } catch { throw "Invalid record $path. $($_.Exception.Message)" }
}

function Publish-File($Path, $Content = '') {
    $temp = "$Path.partial"
    if (Test-Path -LiteralPath $temp) { Remove-OwnedFile $temp }
    $stream = [IO.File]::Open($temp, 'CreateNew', 'Write')
    try { $stream.Write([Text.Encoding]::UTF8.GetBytes($Content)) }
    finally { $stream.Dispose() }
    [IO.File]::Move($temp, $Path)
}

function Assert-Copies($Folder, [switch]$Incoming) {
    foreach ($file in $files) {
        $row = $Folder.Rows[$file.Item]
        Assert-Digest (Join-Path $Folder.Path $file.Leaf) $row.PreviousHash
        if ($Incoming) {
            Assert-Digest (Join-Path $Folder.Path "incoming\$($file.Leaf)") $row.InstalledHash
        }
    }
}

function Get-TemporaryPath($File, $Folder, $Operation) {
    "$($File.Path).$($Folder.Name).$Operation.partial"
}

function Set-LiveFile($File, $Folder, $Operation, $From, $Expected, $Current) {
    $path = $File.Path
    [void][IO.Directory]::CreateDirectory($installDir)
    $temp = Get-TemporaryPath $File $Folder $Operation
    Remove-OwnedFile $temp
    try {
        if ($Expected) {
            Copy-Item -LiteralPath $From -Destination $temp -Confirm:$false
            Assert-Digest $temp $Expected
            if ($Operation -eq 'install') {
                $copy = [IO.FileInfo]::new($temp)
                if ($copy.IsReadOnly) { $copy.IsReadOnly = $false }
                Unblock-File -LiteralPath $temp -Confirm:$false
            }
        }
        Assert-Digest $path $Current
        $original = [IO.FileInfo]::new($path)
        $readOnly = $original.Exists -and $original.IsReadOnly
        if ($readOnly) { $original.IsReadOnly = $false }
        try {
            if ($Expected) { [IO.File]::Move($temp, $path, $true) }
            else { [IO.File]::Delete($path) }
        } catch {
            $failure = $_
            if ($readOnly) {
                try {
                    Assert-Digest $path $Current
                    $original.IsReadOnly = $true
                } catch { Write-Warning "Could not restore read-only attribute on $path. $_" }
            }
            throw $failure
        }
    } finally {
        if ([IO.File]::Exists($temp)) { Remove-OwnedFile $temp }
    }
}

# Check every entry before cleanup. Never descend through links or recursively
# delete a directory, even when the receipt is already authoritative.
function Assert-Layout($Folder, [switch]$Published) {
    $allowed = $files.Leaf + @('staging.json','staging.json.partial','ready','ready.partial','install.json.partial')
    if ($Published) { $allowed += 'install.json','undone.json','uninstalled','uninstalled.partial' }
    foreach ($entry in Get-ChildItem -LiteralPath $Folder.Path -Force) {
        Assert-NotLink $entry
        if ($entry.PSIsContainer -and $entry.Name -eq 'incoming') {
            foreach ($child in Get-ChildItem -LiteralPath $entry.FullName -Force) {
                if ($child.PSIsContainer -or $child.Name -notin $files.Leaf) {
                    throw "Unexpected entry: $($child.FullName)"
                }
                Assert-NotLink $child
            }
        } elseif ($entry.PSIsContainer -or $entry.Name -notin $allowed) {
            throw "Unexpected entry: $($entry.FullName)"
        }
    }
}

function Remove-Staging($Folder, [switch]$Discard) {
    $dir = $Folder.Path
    Assert-Layout $Folder -Published:(-not $Discard)
    if ($Discard -and $Folder.Rows) {
        foreach ($file in $files) { Assert-Digest $file.Path $Folder.Rows[$file.Item].PreviousHash }
    }
    # Without ready, interruption during discard is incomplete preparation.
    # Leave the manifest until the folder is otherwise empty.
    Remove-OwnedFile "$dir\ready"
    foreach ($file in $files) {
        foreach ($operation in 'install','rollback') {
            Remove-OwnedFile (Get-TemporaryPath $file $Folder $operation)
        }
        if ([IO.Directory]::Exists("$dir\incoming")) { Remove-OwnedFile "$dir\incoming\$($file.Leaf)" }
    }
    if ([IO.Directory]::Exists("$dir\incoming")) { [IO.Directory]::Delete("$dir\incoming") }
    if ($Discard) {
        foreach ($file in $files) { Remove-OwnedFile "$dir\$($file.Leaf)" }
    }
    foreach ($leaf in 'ready.partial','install.json.partial','staging.json.partial','staging.json') {
        Remove-OwnedFile "$dir\$leaf"
    }
    if ($Discard) { [IO.Directory]::Delete($dir) }
}

function Clear-PublishedStaging($Folder) {
    try { Remove-Staging $Folder }
    catch { Write-Warning "Cleanup pending in $($Folder.Path). $_" }
}

function Complete-Installation($Folder) {
    $rows = foreach ($file in $files) {
        $row = $Folder.Rows[$file.Item]
        Assert-Digest $file.Path $row.InstalledHash
        $row
    }
    Publish-File "$($Folder.Path)\install.json" (ConvertTo-Json -InputObject $rows)
    Clear-PublishedStaging $Folder
}

function Get-HistoryIndex {
    $folders = @()
    if (Test-Path -LiteralPath $backupDir) {
        Assert-NotLink (Get-Item -LiteralPath $backupDir -Force)
        $folders = @(foreach ($dir in Get-ChildItem -LiteralPath $backupDir -Force -Directory) {
            if ($dir.Name -notmatch '^(\d+)_') { continue }
            Assert-NotLink $dir
            [pscustomobject]@{ Path=$dir.FullName; Name=$dir.Name; Number=[long]$Matches[1]; Rows=$null }
        })
    }
    $duplicates = @($folders | Group-Object Number | Where-Object Count -gt 1)
    if ($duplicates) { throw "Duplicate backup numbers: $($duplicates.Group.Path -join ', ')" }
    $active = @()
    $unfinished = @()
    $cleanup = @()
    $last = 0
    $previous = 0
    foreach ($folder in $folders | Sort-Object Number) {
        $previous = $last
        $last = $folder.Number
        $dir = $folder.Path
        $names = @(Get-ChildItem -LiteralPath $dir -Force -Name)
        $installed = 'install.json' -in $names
        $undone = 'undone.json' -in $names
        if ($installed -and $undone) { throw "Conflicting receipts in $dir" }
        if ($installed) { $active += $folder }
        if ('uninstalled' -in $names) {
            if (-not $installed -or -not [IO.File]::Exists("$dir\uninstalled")) { throw "Invalid cutoff in $dir" }
            $active = @()
        }
        if (-not ($installed -or $undone)) { $unfinished += $folder }
        elseif ($names -match '^(staging\.json|ready|incoming|install\.json\.partial)') {
            $cleanup += $folder
        }
    }
    if ($unfinished.Count -gt 1 -or ($unfinished.Count -and $unfinished[0].Number -ne $last)) {
        throw "Ambiguous unfinished folders: $($unfinished.Path -join ', ')"
    }
    @{Active=$active; Pending=$unfinished[0]; Last=$last; Previous=$previous; Cleanup=$cleanup}
}

# Planning is read-only. Project the active receipts and live bytes before
# deciding whether recovery can proceed, without consulting the checkout.
function Get-Reconciliation($Folder, $Live) {
    $dir = $Folder.Path
    Assert-Layout $Folder
    if (-not [IO.File]::Exists("$dir\staging.json")) {
        if (Get-ChildItem -LiteralPath $dir -Force | Where-Object Name -ne 'staging.json.partial') {
            throw "Missing manifest in $dir. Recovery copies may remain."
        }
        return 'discard'
    }
    Read-Record $Folder staging.json
    if (-not [IO.File]::Exists("$dir\ready")) {
        foreach ($file in $files) {
            $row = $Folder.Rows[$file.Item]
            $copy = Get-Digest "$dir\$($file.Leaf)"
            if ($copy -and -not $row.PreviousHash) { throw "Unexpected copy of $($file.Leaf) in $dir" }
            if ($Live[$file.Item] -ne $row.PreviousHash) {
                $detail = if ($copy -and $copy -eq $row.PreviousHash) { 'Earlier bytes verified' } else { 'Copy incomplete' }
                throw "$detail in $dir. $($file.Path) no longer matches its recorded state."
            }
        }
        return 'discard'
    }
    Assert-Copies $Folder -Incoming
    $previous = $true
    $installed = $true
    foreach ($file in $files) {
        $row = $Folder.Rows[$file.Item]
        $current = $Live[$file.Item]
        if ($current -notin @($row.PreviousHash,$row.InstalledHash)) {
            throw "Edited file $($file.Path) during install in $dir. Preserve your changes before retrying."
        }
        if ($current -ne $row.PreviousHash) { $previous = $false }
        if ($current -ne $row.InstalledHash) { $installed = $false }
    }
    if ($previous) { return 'discard' }
    if ($installed) { return 'publish' }
    'finish'
}

function Invoke-Reconciliation($Folder, $Action) {
    if ($Action -eq 'discard') { Remove-Staging $Folder -Discard; return }
    foreach ($file in $files) {
        $row = $Folder.Rows[$file.Item]
        $current = Get-Digest $file.Path
        if ($current -eq $row.InstalledHash) { continue }
        if ($current -ne $row.PreviousHash) { throw "Edited file $($file.Path) during recovery of $($Folder.Path)" }
        Set-LiveFile $file $Folder install "$($Folder.Path)\incoming\$($file.Leaf)" $row.InstalledHash $current
    }
    Complete-Installation $Folder
}

function Undo-FailedWrite($Folder, $Started) {
    $complete = $true
    foreach ($file in $Started) {
        $row = $Folder.Rows[$file.Item]
        try {
            $current = Get-Digest $file.Path
            if ($current -eq $row.PreviousHash) { continue }
            if ($current -ne $row.InstalledHash) { throw 'Unexpected edit or deletion' }
            Set-LiveFile $file $Folder rollback "$($Folder.Path)\$($file.Leaf)" $row.PreviousHash $current
        } catch {
            $complete = $false
            Write-Warning "Rollback stopped for $($file.Path). $_"
        }
    }
    if ($complete) {
        try { Remove-Staging $Folder -Discard; return }
        catch { Write-Warning "Rollback verification or cleanup failed. $_" }
    }
    Write-Warning "Incomplete rollback. Retained $($Folder.Path)"
}

function Install-Update($Number, $Live) {
    $name = '{0:D4}_{1:yyyyMMdd-HHmmss}' -f $Number,(Get-Date)
    $dir = Join-Path $backupDir $name
    $folder = @{Path=$dir; Name=$name}
    $rows = foreach ($file in $files) {
        @{Item=$file.Item; PreviousHash=$Live[$file.Item]; InstalledHash=$file.Hash}
    }
    $null = New-Item -ItemType Directory -Path $dir -Confirm:$false
    Publish-File "$dir\staging.json" (ConvertTo-Json -InputObject @{Folder=$name; Files=$rows} -Depth 4)
    Read-Record $folder staging.json
    [void][IO.Directory]::CreateDirectory("$dir\incoming")
    foreach ($file in $files) {
        if ($Live[$file.Item]) { [IO.File]::Copy($file.Path, "$dir\$($file.Leaf)") }
        [IO.File]::Copy($file.Source, "$dir\incoming\$($file.Leaf)")
    }
    Assert-Copies $folder -Incoming
    foreach ($file in $files) { Assert-Digest $file.Path $Live[$file.Item] }
    Publish-File "$dir\ready"
    $started = @()
    $edited = $false
    try {
        foreach ($file in $files) {
            $current = Get-Digest $file.Path
            if ($current -notin @($Live[$file.Item], $file.Hash)) {
                $edited = $true
                throw "Edited file $($file.Path). Retained $dir"
            }
            $started += $file
            Set-LiveFile $file $folder install "$dir\incoming\$($file.Leaf)" $file.Hash $current
        }
        Complete-Installation $folder
    } catch {
        $failure = $_
        if (-not $edited -and -not [IO.File]::Exists("$dir\install.json")) {
            Undo-FailedWrite $folder $started
        }
        throw $failure
    }
}

function Get-RecoveryPlan($Active, $Live) {
    $latest = $Active[-1]
    $restore = if ($Undo) { $latest } else { $Active[0] }
    foreach ($folder in $latest,$restore) {
        if (-not $folder.Rows) { Read-Record $folder install.json }
    }
    Assert-Copies $restore
    $actions = foreach ($file in $files) {
        $current = $Live[$file.Item]
        $prior = $restore.Rows[$file.Item].PreviousHash
        $action = if ($current -eq $prior) { 'already restored' }
        elseif ($current -and $current -ne $latest.Rows[$file.Item].InstalledHash) {
            throw "Edited file $($file.Path). Move it somewhere safe and retry. Backups: $($restore.Path)"
        } elseif ($prior) { 'restore' } else { 'remove' }
        @{File=$file; Action=$action; Current=$current; Prior=$prior; From="$($restore.Path)\$($file.Leaf)"}
    }
    @{Latest=$latest; Actions=$actions}
}

function Invoke-Recovery($Plan, $Operation) {
    $folder = $Plan.Latest
    foreach ($step in $Plan.Actions) {
        $file = $step.File
        if ($step.Action -eq 'already restored') {
            Remove-OwnedFile (Get-TemporaryPath $file $folder $Operation)
        } else {
            Set-LiveFile $file $folder $Operation $step.From $step.Prior $step.Current
        }
        Write-Step $file.Item $step.Action $file.Path
    }
    foreach ($step in $Plan.Actions) { Assert-Digest $step.File.Path $step.Prior }
    if ($Undo) {
        [IO.File]::Move("$($folder.Path)\install.json","$($folder.Path)\undone.json")
    } else {
        Publish-File "$($folder.Path)\uninstalled"
        Write-Step 'backups' 'retained' $backupDir
    }
}

function Invoke-ApprovedCleanup($Folders) {
    foreach ($folder in $Folders) {
        try {
            $receipt = if ([IO.File]::Exists("$($folder.Path)\install.json")) { 'install.json' } else { 'undone.json' }
            Read-Record $folder $receipt
            Clear-PublishedStaging $folder
        } catch { Write-Warning "Cleanup skipped for $($folder.Path). $_" }
    }
}

function Invoke-ProfileSetup {
    [CmdletBinding(SupportsShouldProcess)]
    param()
    $index = Get-HistoryIndex
    $pending = $index.Pending
    $active = $index.Active
    $live = Get-LiveState
    $reconcile = ''
    if ($pending) {
        $reconcile = Get-Reconciliation $pending $live
        # From here $live holds what the files will be once the interrupted
        # install is finished, for planning and previews. It is not proof of
        # what is on disk: every write checks the file's hash first and stops
        # if it differs (Set-LiveFile, Install-Update).
        if ($reconcile -ne 'discard') {
            $active += $pending
            foreach ($file in $files) { $live[$file.Item] = $pending.Rows[$file.Item].InstalledHash }
        }
    }
    $description = if ($pending) { "$reconcile interrupted install in $($pending.Path)" }
    if ($Undo -or $Uninstall) {
        $operation = if ($Undo) { 'undo' } else { 'uninstall' }
        $plan = if ($active.Count) { Get-RecoveryPlan $active $live }
        $summary = @($description)
        if ($plan) {
            $summary += foreach ($step in $plan.Actions) { "$($step.Action) $($step.File.Path)" }
            $summary += "$operation using $($plan.Latest.Path)"
        }
        if ($index.Cleanup) { $summary += 'clean up staging leftovers' }
        if ($pending -or $plan -or $index.Cleanup) {
            # Under -WhatIf, ShouldProcess prints one generic line, so each step is
            # previewed with Write-Step instead. The ShouldProcess calls further down
            # pair with an elseif ($WhatIfPreference) branch for the same reason.
            # Change -WhatIf or -Confirm handling in both places together.
            if ($WhatIfPreference) {
                if ($pending) { Write-Step 'reconciliation' "would $description" $pending.Path }
                if ($plan) {
                    foreach ($step in $plan.Actions) {
                        $action = if ($step.Action -eq 'already restored') { $step.Action } else { "would $($step.Action)" }
                        Write-Step $step.File.Item $action $step.File.Path
                    }
                    Write-Step 'history' "would $operation" $backupDir
                    return
                }
            } else {
                if (-not $PSCmdlet.ShouldProcess($installDir, ($summary -join ', '))) { return }
                if ($pending) { Invoke-Reconciliation $pending $reconcile }
                Invoke-ApprovedCleanup $index.Cleanup
                if ($plan) { Invoke-Recovery $plan $operation; return }
            }
        }
        $text = if ($Undo) { 'nothing to undo' } else { 'nothing to restore' }
        Write-Step 'history' $text $backupDir
        foreach ($file in $files) {
            if ($live[$file.Item]) { Write-Step $file.Item 'left alone' $file.Path }
        }
        return
    }

    # The interrupted attempt has its own approval and never depends on Source.
    if ($pending) {
        if ($WhatIfPreference) { Write-Step 'reconciliation' "would $description" $pending.Path }
        elseif ($PSCmdlet.ShouldProcess($pending.Path, $description)) {
            Invoke-Reconciliation $pending $reconcile
            Write-Step 'reconciliation' $reconcile $pending.Path
        } else { return }
    }

    $Source = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Source)
    $changed = $false
    $marked = @()
    foreach ($file in $files) {
        $file.Source = if ($file.Item -eq 'profile') { $Source } else { Join-Path (Split-Path $Source -Parent) $file.Leaf }
        $file.Hash = Get-Digest $file.Source
        if (-not $file.Hash) {
            $outcome = if ($pending) {
                if ($reconcile -eq 'discard') { 'discarded' } else { 'published' }
            }
            if ($WhatIfPreference -and $pending) { $outcome = "would be $outcome" }
            $prefix = if ($pending) { "$($pending.Path) $outcome. " }
            throw "$($prefix)Missing source $($file.Source). No new update was made."
        }
        if ($live[$file.Item] -ne $file.Hash) { $changed = $true }
        elseif ([IO.File]::Exists($file.Path) -and 'Zone.Identifier' -in (Get-Item -LiteralPath $file.Path -Stream *).Stream) {
            $marked += $file.Path
        }
    }

    # Execution policy: report only; changing it is the user's decision.
    $policy = Get-ExecutionPolicy
    if ($policy -in 'Restricted', 'AllSigned', 'Undefined') {
        Write-Warning ("Execution policy is $policy, which blocks an unsigned profile. " +
            'Run: Set-ExecutionPolicy RemoteSigned -Scope CurrentUser.')
    }
    Write-OldLoaderWarning
    $version = Get-ProfileFileVersion $Source
    $tasks = @()
    if ($changed) { $tasks += "Back up and install $($files.Leaf -join ', ') and publish receipt" }
    elseif ($marked) { $tasks += "Unblock $($marked -join ', ')" }
    if ($index.Cleanup) { $tasks += 'clean up staging leftovers' }
    if ($WhatIfPreference -and $tasks) {
        Write-Step 'plan' ($tasks -join ', ') $installDir
    }
    if ($tasks -and -not $WhatIfPreference) {
        if (-not $PSCmdlet.ShouldProcess($installDir, ($tasks -join ', '))) { return }
        Invoke-ApprovedCleanup $index.Cleanup
        if ($changed) {
            $last = if ($reconcile -eq 'discard') { $index.Previous } else { $index.Last }
            Install-Update ($last + 1) $live
        }
    }
    foreach ($file in $files) {
        $action = if ($changed) {
            if ($WhatIfPreference) { 'would install' } else { 'installed' }
        } elseif ($file.Path -in $marked) {
            if ($WhatIfPreference) { 'up to date, would unblock' }
            else {
                Assert-Digest $file.Path $file.Hash
                Unblock-File -LiteralPath $file.Path -Confirm:$false
                'up to date, unblocked'
            }
        } else { 'up to date' }
        if ($file.Item -eq 'profile' -and $changed) { $action += " $version" }
        Write-Step $file.Item $action $file.Path
    }

    # profile.d examples (never a real *.ps1: those are the user's).
    $exampleDir = Join-Path (Split-Path -Parent $Source) 'profile.d'
    $targetDir = Join-Path (Split-Path -Parent $target) 'profile.d'
    foreach ($example in Get-ChildItem -LiteralPath $exampleDir -Filter '*.example' -ErrorAction SilentlyContinue) {
        $dest = Join-Path $targetDir $example.Name
        if (Test-Path -LiteralPath $dest) {
            Write-Step 'profile.d example' 'kept existing example' $dest
            continue
        }
        if ($PSCmdlet.ShouldProcess($dest, 'Copy example')) {
            New-Item -ItemType Directory -Confirm:$false -Force -Path $targetDir | Out-Null
            [IO.File]::Copy($example.FullName, $dest, $false)
            Write-Step 'profile.d example' 'copied' $dest
        } elseif ($WhatIfPreference) { Write-Step 'profile.d example' 'would copy' $dest }   # -WhatIf preview; see reconciliation
    }

    # Completion cache, built by the installed profile in a clean child process.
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
            $failure = [InvalidOperationException]::new("Completion cache process failed (exit $LASTEXITCODE): $($result -join ', ')")
            $PSCmdlet.ThrowTerminatingError([Management.Automation.ErrorRecord]::new(
                $failure, 'CompletionCacheFailed', 'InvalidOperation', $target))
        }
        $cached = @($result | Where-Object { $_ -like '*=cached' } | ForEach-Object { ($_ -split '=')[0] })
        $failed = @($result | Where-Object { $_ -like '*=failed' } | ForEach-Object { ($_ -split '=')[0] })
        $summary = 'cached: ' + $(if ($cached) { $cached -join ', ' } else { 'none' })
        if ($failed) { $summary += '; failed: ' + ($failed -join ', ') }
        Write-Step 'completion cache' $summary ''
    }
    elseif ($WhatIfPreference) { Write-Step 'completion cache' 'would update' '' }

    if (-not $WhatIfPreference) {
        Write-Host 'Done. Open a new tab, then check $ProfileVersion and $ProfileLoadMs.'
    }
}

# Serialize installer runs for this Documents folder, including backup selection.
# Global\ covers every logon session: SSH and the desktop are different ones.
$hash = [Security.Cryptography.SHA256]::Create()
try {
    $identity = [IO.Path]::GetFullPath($target).ToUpperInvariant()
    $mutexName = 'Global\InstallProfile-' + [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($identity)))
}
finally { $hash.Dispose() }
$mutex = $null
$locked = $false
try {
    try {
        $mutex = [Threading.Mutex]::new($false, $mutexName)
        $locked = $mutex.WaitOne(0)
    }
    # The previous installer was killed. The lock is ours; its work is settled below.
    catch [Threading.AbandonedMutexException] { $locked = $true }
    catch [UnauthorizedAccessException] {
        throw 'Could not get the installer lock: access was denied. Another installer may be running with different permissions, for example elevated. Nothing was changed.'
    }
    if (-not $locked) { throw 'Another profile installation or uninstall is running.' }
    if ($PSCmdlet.ParameterSetName -ne 'Install' -and -not ($Undo -or $Uninstall)) {
        throw 'Specify -Undo or -Uninstall to recover files.'
    }
    Assert-InstallFolder
    Invoke-ProfileSetup
    # Let the pipeline finish while reporting success to calling scripts.
    $global:LASTEXITCODE = 0
} catch {
    # The profile is installed; only its completion cache failed. An error, not
    # the warning below, lets a calling script tell the two apart.
    if ($_.FullyQualifiedErrorId -like 'CompletionCacheFailed,*') { throw }
    Write-Warning $_.Exception.Message
    exit 1
}
finally {
    if ($locked) { $mutex.ReleaseMutex() }
    if ($mutex) { $mutex.Dispose() }
}
