#Requires -Version 7.6
<#
.SYNOPSIS
    Annotated PowerShell profile: the Windows equivalent of ~/.profile + ~/.bashrc.

.DESCRIPTION
    Master copy for powershell-profile-guide.md. Deploy it as the
    CurrentUserAllHosts profile, so it loads in every host (console,
    Windows Terminal, VS Code) for the current user:

        PowerShell 7    Documents\PowerShell\profile.ps1

    Run  $PROFILE.CurrentUserAllHosts  to see the exact path; OneDrive can
    move the Documents folder.

    Layout, mirroring the bash split:
      Part 1  Every session (like ~/.profile): environment variables, PATH.
              Runs for pwsh -Command and pwsh -File as well, so it must be
              quick and silent.
      Part 2  Interactive sessions only (like ~/.bashrc): PSReadLine,
              aliases, functions, tab completion, prompt, profile.d
              snippets. The completion definitions live in profile-completion.ps1
              beside this file. For machine-specific settings, copy the
              profile.d\90-local.ps1.example template to profile.d\90-local.ps1.

    Requires PowerShell 7.6 or later on Windows.

.NOTES
    Version and history: see powershell-profile-guide-CHANGELOG.md.
    Quick reference: powershell-profile-cheat-sheet.md. Credits: README.md.
#>

# The profile is dot-sourced into the global scope, exactly like
# "source ~/.bashrc": every variable created here stays in the session.
# Helper variables below use a $__profile prefix and are removed at the end.
$__profileTimer = [System.Diagnostics.Stopwatch]::StartNew()

# Edit-Profile opens the file that actually ran.
$global:ProfileSource = $PSCommandPath

# This file's revision, the same as the guide's front matter. Install-Profile.ps1
# compares it with the repository copy.
$global:ProfileVersion = 'r2.4.5'

# ===========================================================================
# Part 1 - every session (the ~/.profile half)
# ===========================================================================

# --- 1.1 Environment variables ---------------------------------------------
# $env:NAME changes the current process only, like "export NAME=value" in a
# startup file. Child processes (git, ssh, code) inherit it.
if (-not $env:EDITOR) {
    if (Get-Command code -ErrorAction SilentlyContinue) {
        $env:EDITOR = 'code --wait'
    }
    else {
        $env:EDITOR = 'notepad'
    }
}

# --- 1.2 PATH --------------------------------------------------------------
# Prepend $HOME\bin (like PATH="$HOME/bin:$PATH") only if it exists and is
# not already present, so reloading the profile does not grow PATH.
$__profileBin = Join-Path $HOME 'bin'
if ((Test-Path -LiteralPath $__profileBin) -and
    (($env:PATH -split ';') -notcontains $__profileBin)) {
    $env:PATH = $__profileBin + ';' + $env:PATH
}

# ===========================================================================
# Interactive check
# ===========================================================================
# PowerShell runs profiles for "pwsh -Command ..." and "pwsh -File ..." too
# (bash does not read ~/.bashrc for "bash -c"). The console host imports
# PSReadLine before the profile runs only when it will show a prompt, so a
# loaded PSReadLine means "interactive". Checked on PowerShell 7.7.
if (-not (Get-Module -Name PSReadLine)) {
    Remove-Variable -Name __profileTimer, __profileBin -ErrorAction SilentlyContinue
    return   # ends this script only; later profiles still run
}

# ===========================================================================
# Part 2 - interactive sessions (the ~/.bashrc half)
# ===========================================================================

# --- 2.1 Console encoding --------------------------------------------------
# Native programs (git, ssh, python) write bytes; PowerShell decodes them
# with [Console]::OutputEncoding, which defaults to the OEM code page (437).
# UTF-8 keeps non-ASCII file names and git log output intact.
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new()
$OutputEncoding = [System.Text.UTF8Encoding]::new()

# --- 2.2 PSReadLine (the ~/.inputrc of PowerShell) --------------------------
$__profilePsrl = (Get-Module -Name PSReadLine).Version
$__profilePsrlOptions = @{
    EditMode                      = 'Emacs'   # bash keys: Ctrl+A/E/K/U/W, Ctrl+R
    BellStyle                     = 'None'
    HistoryNoDuplicates           = $true     # like HISTCONTROL=ignoredups
    MaximumHistoryCount           = 10000     # like HISTSIZE
    HistorySearchCursorMovesToEnd = $true
    # Shown while a command continues, like bash's PS2. The default, ">> ",
    # is one symbol in fonts with ligatures.
    ContinuationPrompt            = '> '
}
Set-PSReadLineOption @__profilePsrlOptions
# Engine history is separate from PSReadLine's saved command history.
$MaximumHistoryCount = 10000

# Windows Terminal: show Write-Progress on the tab and taskbar too (OSC 9;4).
# Other terminals can give that sequence another meaning, so leave them alone.
if ($env:WT_SESSION) { $PSStyle.Progress.UseOSCIndicator = $true }

# History prediction needs PSReadLine 2.1+; list view keeps suggestions
# distinct from filename completion. Prediction can also throw when the
# console has no virtual terminal support, so failure is ignored.
function Test-ProfileModule {
    # Looking for a module's folder is faster than Get-Module -ListAvailable.
    param([string]$Name)
    foreach ($dir in $env:PSModulePath -split ';') {
        if ($dir -and [IO.Directory]::Exists("$dir\$Name")) { return $true }
    }
    $false
}
function Enable-ProfilePredictor {
    # Adds CompletionPredictor's parameter and path suggestions if "installdeps"
    # (2.6) installed it.
    if (-not (Test-ProfileModule CompletionPredictor)) { return }
    Import-Module -Name CompletionPredictor -ErrorAction Stop
    Set-PSReadLineOption -PredictionSource HistoryAndPlugin -ErrorAction Stop
}
if ($__profilePsrl -ge [version]'2.1.0') {
    try {
        Set-PSReadLineOption -PredictionSource History -PredictionViewStyle ListView
        Enable-ProfilePredictor
    }
    catch { Write-Verbose "History prediction not available: $_" }
}

# Up/Down search history for lines that start with what is already typed,
# like "history-search-backward" in ~/.inputrc.
Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward
Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward
# Tab uses Bash-style prefix completion; Ctrl+Space opens the selectable menu.
Set-PSReadLineKeyHandler -Key Tab -Function Complete
Set-PSReadLineKeyHandler -Key Ctrl+Spacebar -Function MenuComplete

# A line typed with a leading space stays out of the history FILE, like
# bash's HISTCONTROL=ignorespace: a quick way to keep a one-off secret off
# disk. PSReadLine 2.2+ keeps it for Up-arrow in this session (MemoryOnly)
# and still applies its built-in filter for lines that look like secrets.
# 2.0.0 only understands true/false, so there it is dropped entirely.
if ($__profilePsrl -ge [version]'2.2.0') {
    Set-PSReadLineOption -AddToHistoryHandler {
        param([string]$line)
        if ($line -match '^\s') { return [Microsoft.PowerShell.AddToHistoryOption]::MemoryOnly }
        [Microsoft.PowerShell.PSConsoleReadLine]::GetDefaultAddToHistoryOption($line)
    }
}
else {
    Set-PSReadLineOption -AddToHistoryHandler { param([string]$line) $line -notmatch '^\s' }
}

# --- 2.3 Aliases -----------------------------------------------------------
# A PowerShell alias is a name for ONE command, with no arguments, so
# "alias ll='ls -la'" has no direct equivalent: use a function (2.4).
Set-Alias -Name which -Value Get-Command
Set-Alias -Name np -Value notepad.exe

# --- 2.4 Functions (aliases that take arguments) -----------------------------
# @args passes through whatever was typed after the function name.
function ll { Get-ChildItem -Force @args }            # ls -la
function .. {                                         # cd .. && ls
    Set-Location ..
    if ($?) { Show-ProfileLocation $MyInvocation.CommandOrigin }
}
function ... {                                        # cd ../.. && ls
    Set-Location ..\..
    if ($?) { Show-ProfileLocation $MyInvocation.CommandOrigin }
}
function mkcd {                                        # mkdir -p X && cd X
    param([Parameter(Mandatory)][string]$Path)
    # Enter only after creation succeeds. Brackets in a name such as build[1]
    # are literal here, including when a sibling named build1 already exists.
    New-Item -ItemType Directory -Force -Path $Path -ErrorAction Stop | Out-Null
    Set-Location -LiteralPath $Path -ErrorAction Stop
}
Set-Alias -Name mcd -Value mkcd

# cd, .., and ... list the folder they enter, like bash's
# 'cd() { builtin cd "$@" && ls; }'. They list only when typed at the prompt
# (CommandOrigin Runspace): a script or function that runs them changes
# folders without printing. The listing goes to the screen, not the pipeline.
# $ProfileCdList = $false turns it off.
$global:ProfileCdList = $true
function Show-ProfileLocation {                        # the listing after cd, .., ...
    param([Management.Automation.CommandOrigin]$Origin)
    if ($global:ProfileCdList -and $Origin -eq 'Runspace' -and
        (Get-Location).Provider.Name -eq 'FileSystem') {
        Get-ChildItem | Out-Host
    }
}
function Enter-Location {                              # cd DIR && ls
    [CmdletBinding(DefaultParameterSetName = 'Path')]
    param(
        [Parameter(ParameterSetName = 'Path', Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [string]$Path,
        [Parameter(ParameterSetName = 'LiteralPath', Mandatory, ValueFromPipelineByPropertyName)]
        [Alias('PSPath', 'LP')]
        [string]$LiteralPath,
        [switch]$PassThru
    )
    process {
        Set-Location @PSBoundParameters
        if ($?) { Show-ProfileLocation $MyInvocation.CommandOrigin }
    }
}
# cd is a built-in AllScope alias for Set-Location, but not ReadOnly, so it can
# be pointed at the function. Set-Location itself is unchanged.
Set-Alias -Name cd -Value Enter-Location -Option AllScope -Force
function touch {                                       # touch FILE...
    # ForEach-Object unrolls "touch a, b" (one array argument) as well as "touch a b".
    foreach ($file in @($args | ForEach-Object { $_ })) {
        if (Test-Path -LiteralPath $file) {
            (Get-Item -LiteralPath $file).LastWriteTime = Get-Date
        }
        else {
            New-Item -ItemType File -Path $file | Out-Null
        }
    }
}

# rm accepts GNU-style -r, -f, -rf, and -fr as well as Remove-Item's own
# parameters (-Recurse, -Force, -r -fo, -WhatIf). Without flags it is plain
# Remove-Item, which asks before deleting a folder that isn't empty. -r maps to
# -Recurse, -f to -Force (hidden and read-only items), -rf to both. A missing
# path is still an error. Paths can be separated by spaces or commas. The
# built-in rm alias would win over a function, so it is removed first; del, ri,
# erase, rd, and rmdir stay Remove-Item.
Remove-Item -Path Alias:rm -Force -ErrorAction SilentlyContinue
function rm {                                          # rm [-r] [-f] [-rf] PATH...
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '',
        Justification = '-WhatIf and -Confirm are passed on to Remove-Item, which calls ShouldProcess')]
    [CmdletBinding(DefaultParameterSetName = 'Path', SupportsShouldProcess)]
    param(
        [Parameter(ParameterSetName = 'Path', Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [string[]]$Path,
        [Parameter(ParameterSetName = 'LiteralPath', Mandatory, ValueFromPipelineByPropertyName)]
        [Alias('PSPath', 'LP')]
        [string[]]$LiteralPath,
        [Alias('r')]
        [switch]$Recurse,
        [Alias('f')]
        [switch]$Force,
        [Alias('fr')]
        [switch]$rf,
        [string]$Filter,
        [string[]]$Include,
        [string[]]$Exclude,
        [Parameter(ParameterSetName = 'Path', ValueFromRemainingArguments, DontShow)]
        [object[]]$MorePath
    )
    begin {
        # "rm a b" puts b here, but so does a mistyped option and its value:
        # "rm logs -Exlude *.txt" must not delete *.txt. Dashes include the
        # longer ones that PowerShell also accepts.
        $more = @(foreach ($item in $MorePath) { foreach ($name in $item) { "$name" } })
        $problem = if ($bad = $more -match '^[-\u2013-\u2015]' | Select-Object -First 1) {
            "Unknown option $bad. For a name that starts with a dash, use .\$bad"
        }
        elseif ($more -and ($Filter -or $Include -or $Exclude)) {
            'With -Filter, -Include, or -Exclude, separate the names with commas.'
        }
        if ($problem) {
            $PSCmdlet.ThrowTerminatingError([Management.Automation.ErrorRecord]::new(
                    [ArgumentException]::new("Nothing was deleted. $problem"), 'RmArgument', 'InvalidArgument', $null))
        }
    }
    process {
        $splat = @{}
        foreach ($key in $PSBoundParameters.Keys) { $splat[$key] = $PSBoundParameters[$key] }
        if ($splat.ContainsKey('rf')) {
            if ($rf) { $splat['Recurse'] = $true; $splat['Force'] = $true }
            $splat.Remove('rf')
        }
        if ($more) {
            $splat['Path'] = @($Path) + $more
            $splat.Remove('MorePath')
        }
        Remove-Item @splat
    }
}
function Invoke-ProfileEditor {
    # Opens Path in $env:EDITOR, or Notepad when EDITOR isn't set. Shared by
    # Edit-Profile and sshconfig, so both follow the same rule.
    param([Parameter(Mandatory)][string]$Path)
    $editor = $env:EDITOR
    if ([string]::IsNullOrWhiteSpace($editor)) { $editor = 'notepad' }
    if ([IO.File]::Exists($editor)) {
        # A full executable path alone can contain spaces even without quotes.
        & $editor $Path
        return
    }
    # Tokenize in argument position so quoted paths and options stay together.
    # Pass the resulting words literally, with the profile path as the last argument.
    $errorsFound = $null
    $parts = @([System.Management.Automation.PSParser]::Tokenize("editor $editor", [ref]$errorsFound) |
        Select-Object -Skip 1)
    if ($errorsFound -or -not $parts -or
        @($parts | Where-Object { $_.Type -notin 'CommandArgument', 'CommandParameter', 'String', 'Number' }).Count) {
        throw 'Set EDITOR to an executable followed by optional literal arguments. Quote paths that contain spaces.'
    }
    $editorArgs = @($parts | Select-Object -Skip 1 -ExpandProperty Content)
    & ($parts[0].Content) @editorArgs $Path
}
function Edit-Profile { Invoke-ProfileEditor $ProfileSource }   # $EDITOR ~/.bashrc
# No "reload" function: dot-sourcing inside a function loads into that
# function's scope, which is discarded. Reload by typing:  . $PROFILE.CurrentUserAllHosts

# Names in 2.5-2.8 were checked against the built-in aliases of PowerShell 7.
# gl, gp, gc, gm, and gcm are built-in READ-ONLY aliases (Get-Location,
# Get-ItemProperty, Get-Content, Get-Member, Get-Command), and an alias wins
# over a function of the same name, so the zsh-style git names gl/gp/gc are
# not used. sudo is not defined: Windows 11 ships sudo.exe.
# Where each idea came from: README.md, "Credits".

# --- 2.5 Files and search ---------------------------------------------------
function grep {                                        # grep [-v] [-r] [-s] PATTERN [FILE...]
    # Files:     grep error *.log         grep -r TODO .   (recursive)
    # Pipeline:  Get-Service | grep sql   (matches the lines as displayed)
    # Regex, case-insensitive unless -s (-CaseSensitive); -v inverts.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)][string]$Pattern,
        [Parameter(Position = 1, ValueFromRemainingArguments)][string[]]$Path,
        [Alias('v')][switch]$NotMatch,
        [Alias('r')][switch]$Recurse,
        [Alias('s')][switch]$CaseSensitive,
        [Parameter(ValueFromPipeline)]$InputObject
    )
    begin {
        $ss = @{ Pattern = $Pattern; NotMatch = $NotMatch; CaseSensitive = $CaseSensitive }
        $matcher = $null
    }
    process {
        if ($null -ne $InputObject) {
            if ($null -eq $matcher) {
                # Keep one formatting and matching pipeline for the whole input.
                # Live log lines can reach the caller while the producer is running,
                # and objects still share their usual table headers and formatting.
                $matcher = {
                    Out-String -Stream | ForEach-Object { $_.TrimEnd() } | Select-String @ss
                }.GetSteppablePipeline()
                $matcher.Begin($true)
            }
            $matcher.Process($InputObject)
        }
    }
    end {
        if ($null -ne $matcher) { $matcher.End() }
        elseif ($Recurse) {
            if (-not $Path) { $Path = @('.') }
            Get-ChildItem -Path $Path -Recurse -File -ErrorAction SilentlyContinue | Select-String @ss
        }
        elseif ($Path) {
            Select-String @ss -Path $Path
        }
    }
}
function ff {                                          # find . -iname '*NAME*'
    param([Parameter(Mandatory)][string]$Name, [string]$Path = '.')
    Get-ChildItem -Path $Path -Filter "*$Name*" -Recurse -Force -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty FullName
}
function lt { Get-ChildItem @args | Sort-Object LastWriteTime -Descending }   # ls -lt
function head {                                        # head [-n N] FILE  |  ... | head
    param([string]$Path, [Alias('n')][int]$Lines = 10)
    if ($Path) { Get-Content -LiteralPath $Path -TotalCount $Lines }
    else { $input | Select-Object -First $Lines }
}
function tail {                                        # tail [-n N] [-f] FILE  |  ... | tail
    param([string]$Path, [Alias('n')][int]$Lines = 10, [Alias('f')][switch]$Follow)
    if ($Path) { Get-Content -LiteralPath $Path -Tail $Lines -Wait:$Follow }
    else { $input | Select-Object -Last $Lines }
}
function wc {                                          # wc FILE...  |  ... | wc
    if ($args) {
        foreach ($file in $args) {
            $m = Get-Content -LiteralPath $file | Measure-Object -Line -Word -Character
            [pscustomobject]@{ Lines = $m.Lines; Words = $m.Words; Chars = $m.Characters; File = $file }
        }
    }
    else {
        $input | Out-String -Stream | Measure-Object -Line -Word -Character |
            Select-Object Lines, Words, Characters
    }
}
function du {                                          # du -sh *  (largest first)
    param([string]$Path = '.')
    Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue | ForEach-Object {
        if ($_.PSIsContainer) {
            $bytes = (Get-ChildItem -LiteralPath $_.FullName -Recurse -Force -File -ErrorAction SilentlyContinue |
                Measure-Object -Property Length -Sum).Sum
        }
        else { $bytes = $_.Length }
        [pscustomobject]@{ Bytes = [long]$bytes; Name = $_.Name }
    } | Sort-Object Bytes -Descending | ForEach-Object {
        # Round only for display so files with the same displayed size stay in size order.
        [pscustomobject]@{ SizeMB = [math]::Round(($_.Bytes / 1MB), 1); Name = $_.Name }
    }
}
function open {                                        # xdg-open PATH|URL  (open . = Explorer)
    param([string]$Target = '.')
    # "mailto:x" is a URI, but "C:\x", "HKLM:\x", and "FileSystem::C:\x" are paths.
    if ($Target -match '^([a-z][a-z0-9+.-]+):(?!:)' -and
        -not (Get-PSDrive -Name $Matches[1] -ErrorAction SilentlyContinue)) { Start-Process -FilePath $Target }
    else { Invoke-Item -LiteralPath $Target }
}

# --- 2.6 System -------------------------------------------------------------
function df {                                          # df -h  (display only)
    Get-Volume | Where-Object { $_.DriveLetter -and $_.Size } | Sort-Object DriveLetter |
        Format-Table -AutoSize @{ n = 'Drive'; e = { "$($_.DriveLetter):" } },
            @{ n = 'Label'; e = { $_.FileSystemLabel } }, FileSystem,
            @{ n = 'SizeGB'; e = { [math]::Round($_.Size / 1GB, 1) } },
            @{ n = 'FreeGB'; e = { [math]::Round($_.SizeRemaining / 1GB, 1) } },
            @{ n = 'Use%'; e = { [math]::Round(100 * ($_.Size - $_.SizeRemaining) / $_.Size) } }
}
function uptime {                                      # uptime
    $boot = (Get-CimInstance -ClassName Win32_OperatingSystem).LastBootUpTime
    $up = (Get-Date) - $boot
    '{0}  up {1} days, {2:hh\:mm}  (booted {3:yyyy-MM-dd HH:mm})' -f (Get-Date -Format 'HH:mm:ss'), $up.Days, $up, $boot
}
function Get-ProfileRestartReason {
    # Why Windows is waiting for a restart, from keys a normal user can read.
    # PendingFileRenameOperations is left out: it is often filled when no
    # restart is due (58 entries on the lab host with nothing pending).
    $base = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion'
    if (Test-Path "$base\WindowsUpdate\Auto Update\RebootRequired") { 'Windows Update' }
    if (Test-Path "$base\Component Based Servicing\RebootPending") { 'Windows component servicing' }
    $names = 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName'
    $active = (Get-ItemProperty "$names\ActiveComputerName" -ErrorAction SilentlyContinue).ComputerName
    $next = (Get-ItemProperty "$names\ComputerName" -ErrorAction SilentlyContinue).ComputerName
    if ($active -and $next -and $active -ne $next) { "computer rename to $next" }
}
function Get-ProfileToolInfo {
    # Versions of Python and common tools, for sysinfo -Tools. Each program
    # found on PATH is run once; missing ones are left out. The Microsoft
    # Store's python.exe placeholder in WindowsApps isn't run: it opens the
    # Store instead of Python.
    $info = [ordered]@{}
    $run = {
        param([string]$Exe, [string[]]$Arguments)
        $output = @(& $Exe @Arguments 2>$null)
        if ($LASTEXITCODE -eq 0) { "$($output | Where-Object { "$_" -match '\S' } | Select-Object -First 1)".Trim() }
    }
    $python = Get-Command python -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $storePython = [IO.Directory]::Exists((Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps')) -and
    @(Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps') -Directory -Filter 'PythonSoftwareFoundation.Python.*' -ErrorAction SilentlyContinue).Count
    if ($python -and $python.Source -like '*\Microsoft\WindowsApps\*' -and -not $storePython) {
        $info.Python = 'Store placeholder only (opens the Microsoft Store), not installed'
    }
    elseif ($python) {
        $version = (& $run $python.Source '--version') -replace '^Python\s+'
        $info.Python = "$version  $([IO.Path]::GetFullPath($python.Source))"
        $pip = & $run $python.Source '-m', 'pip', '--version'
        if ($pip -match '^pip (\S+)') { $info.Pip = $Matches[1] }
    }
    if (Get-Command py -CommandType Application -ErrorAction SilentlyContinue) {
        # py -0p lists " -V:3.13 *  C:\...\python.exe"; * marks the default.
        $list = foreach ($line in @(& py -0p 2>$null)) {
            if ($line -match '-V:(\S+)\s+(\*)?') { $Matches[1] + $(if ($Matches[2]) { ' (default)' }) }
        }
        if ($list) { $info.PyLauncher = $list -join ', ' }
    }
    $tools = [ordered]@{
        uv = 'uv', '--version', '^uv\s+'
        Git = 'git', '--version', '^git version\s+'
        'Node.js' = 'node', '--version', '^v'
        gh = 'gh', '--version', '^gh version\s+'
        winget = 'winget', '--version', '^v'
    }
    foreach ($name in $tools.Keys) {
        $exe, $flag, $prefix = $tools[$name]
        if (-not (Get-Command $exe -CommandType Application -ErrorAction SilentlyContinue)) { continue }
        $text = & $run $exe $flag
        if ($text) { $info[$name] = ($text -replace $prefix) -replace '\s+\(.*$' }
    }
    if (Get-Command dotnet -CommandType Application -ErrorAction SilentlyContinue) {
        $sdks = @(& dotnet --list-sdks 2>$null | ForEach-Object { ("$_" -split ' ')[0] } | Where-Object { $_ })
        $info['.NET SDK'] = if ($sdks) { $sdks -join ', ' } else { 'none (runtime only)' }
    }
    $info
}
function sysinfo {                                     # hostnamectl; fastfetch
    # A summary of this machine: Windows version and build, uptime, a pending
    # restart, hardware, disks, addresses, and this shell. Reads the registry
    # and a few CIM classes; runs no programs, and needs no elevation.
    # -Tools adds Python and tool versions by running each program once.
    param([switch]$Tools)
    # -Property keeps it fast: all of Win32_Processor takes about a second,
    # these three fields about 30 ms.
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -Property Caption, InstallDate, LastBootUpTime, FreePhysicalMemory
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -Property Domain, PartOfDomain, Manufacturer, Model, TotalPhysicalMemory
    $cpu = @(Get-CimInstance -ClassName Win32_Processor -Property Name, NumberOfCores, NumberOfLogicalProcessors)
    $nt = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $elevated = ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $up = (Get-Date) - $os.LastBootUpTime
    $restart = @(Get-ProfileRestartReason)
    $disks = foreach ($disk in Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=3' -Property DeviceID, Size, FreeSpace) {
        if ($disk.Size) { '{0} {1:N1} of {2:N1} GB free' -f $disk.DeviceID, ($disk.FreeSpace / 1GB), ($disk.Size / 1GB) }
    }
    $addresses = foreach ($adapter in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ($adapter.OperationalStatus -ne 'Up' -or $adapter.NetworkInterfaceType -in 'Loopback', 'Tunnel') { continue }
        foreach ($address in $adapter.GetIPProperties().UnicastAddresses) {
            if ($address.Address.AddressFamily -eq 'InterNetwork') { "$($adapter.Name) $($address.Address)/$($address.PrefixLength)" }
        }
    }
    # The Terminal version is in its install folder's name.
    $terminal = if ($env:WT_SESSION) {
        $wt = Get-Process -Name WindowsTerminal -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($wt.Path -match '_(\d+(?:\.\d+){2,3})_') { $Matches[1] } else { 'yes' }
    }
    else { 'not running in Windows Terminal' }
    $pythonEnv = if ($env:VIRTUAL_ENV) { "venv $env:VIRTUAL_ENV" } elseif ($env:CONDA_DEFAULT_ENV) { "conda $env:CONDA_DEFAULT_ENV" } else { 'none active' }
    $info = [ordered]@{
        Computer        = $env:COMPUTERNAME
        Domain          = "$($cs.Domain) ($(if ($cs.PartOfDomain) { 'domain' } else { 'workgroup' }))"
        User            = "$($identity.Name)$(if ($elevated) { ', elevated' })"
        OS              = $os.Caption -replace '^Microsoft\s+'
        Version         = $nt.DisplayVersion
        Build           = "$($nt.CurrentBuild).$($nt.UBR)"
        Installed       = $os.InstallDate.ToString('yyyy-MM-dd')
        Booted          = $os.LastBootUpTime.ToString('yyyy-MM-dd HH:mm')
        Uptime          = '{0} days, {1:hh\:mm}' -f $up.Days, $up
        RestartPending  = if ($restart) { "yes: $($restart -join ', ')" } else { 'no' }
        Model           = "$($cs.Manufacturer) $($cs.Model)".Trim()
        CPU             = "$(($cpu[0].Name -replace '\s+', ' ').Trim()) ($(($cpu | Measure-Object NumberOfCores -Sum).Sum) cores, $(($cpu | Measure-Object NumberOfLogicalProcessors -Sum).Sum) threads)"
        Memory          = '{0:N1} GB, {1:N1} GB free' -f ($cs.TotalPhysicalMemory / 1GB), ($os.FreePhysicalMemory * 1KB / 1GB)
        Disks           = $disks -join '; '
        Network         = $addresses -join '; '
        PowerShell      = "$($PSVersionTable.PSVersion)"
        Terminal        = $terminal
        Profile         = $global:ProfileVersion
        ExecutionPolicy = "$(Get-ExecutionPolicy)"
        PythonEnv       = $pythonEnv
    }
    if ($Tools) { $more = Get-ProfileToolInfo; foreach ($key in $more.Keys) { $info[$key] = $more[$key] } }
    else { $info.Tools = 'sysinfo -Tools adds Python, Git, Node.js, .NET, gh, winget' }
    [pscustomobject]$info
}
function pgrep {                                       # pgrep NAME  (substring match)
    param([Parameter(Mandatory)][string]$Name)
    Get-Process -Name "*$Name*" -ErrorAction SilentlyContinue
}
function pkill {                                       # pkill NAME  (asks first)
    # Exact process name (wildcards allowed). Asks before each process because
    # ConfirmImpact is High; -Confirm:$false skips the question, -WhatIf previews.
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param([Parameter(Mandatory)][string]$Name)
    foreach ($p in Get-Process -Name $Name -ErrorAction SilentlyContinue) {
        if ($PSCmdlet.ShouldProcess("$($p.ProcessName) (PID $($p.Id))", 'Stop-Process')) {
            Stop-Process -Id $p.Id -Force
        }
    }
}
function env { Get-ChildItem -Path Env: | Sort-Object Name }   # env
function path {                                        # echo $PATH | tr : '\n'
    # Each PATH folder in order. Scope says where it comes from: Machine or
    # User (the saved settings), or Session (added since this tab started, by
    # the profile, a script or an installer). Exists is False for a missing
    # folder; Duplicate marks a repeat of an earlier entry. -Machine and -User
    # list that saved setting instead.
    param([switch]$Machine, [switch]$User)
    $key = { [Environment]::ExpandEnvironmentVariables($args[0]).Trim().TrimEnd('\').ToLowerInvariant() }
    $saved = @{}
    foreach ($scope in 'Machine', 'User') {
        $saved[$scope] = [Collections.Generic.HashSet[string]]::new()
        foreach ($entry in "$([Environment]::GetEnvironmentVariable('Path', $scope))" -split ';' | Where-Object { $_ }) {
            [void]$saved[$scope].Add((& $key $entry))
        }
    }
    $list = if ($Machine) { [Environment]::GetEnvironmentVariable('Path', 'Machine') }
    elseif ($User) { [Environment]::GetEnvironmentVariable('Path', 'User') }
    else { $env:PATH }
    $seen = [Collections.Generic.HashSet[string]]::new()
    foreach ($entry in "$list" -split ';' | Where-Object { $_ }) {
        $k = & $key $entry
        $scope = if ($Machine) { 'Machine' } elseif ($User) { 'User' }
        elseif ($saved.Machine.Contains($k)) { 'Machine' } elseif ($saved.User.Contains($k)) { 'User' } else { 'Session' }
        [pscustomobject]@{
            Exists    = (Test-Path -LiteralPath ([Environment]::ExpandEnvironmentVariables($entry)) -ErrorAction SilentlyContinue)
            Scope     = $scope
            Duplicate = -not $seen.Add($k)
            Path      = $entry
        }
    }
}
function export {                                      # export NAME=value ...
    # Validate the whole batch before changing the process environment.
    foreach ($pair in $args) {
        if ("$pair".IndexOf('=') -lt 1) { throw 'export expects NAME=value for every argument.' }
    }
    foreach ($pair in $args) {
        $name, $value = "$pair" -split '=', 2
        Set-Item -LiteralPath "Env:$name" -Value $value
    }
}
function Get-ProfileModuleRoot {
    # The folders PowerShell 7 and Windows PowerShell 5.1 load modules from,
    # labeled, in search order, then any other PSModulePath entries. 5.1 only
    # searches its own three; 7 searches its three plus the 5.1 all-users and
    # Windows folders.
    $docs = [Environment]::GetFolderPath('MyDocuments')
    $known = [ordered]@{
        (Join-Path $docs 'PowerShell\Modules')                                = 'User, 7'
        (Join-Path $env:ProgramFiles 'PowerShell\Modules')                    = 'All users, 7'
        (Join-Path $PSHOME 'Modules')                                         = 'Built in, 7'
        (Join-Path $docs 'WindowsPowerShell\Modules')                         = 'User, 5.1'
        (Join-Path $env:ProgramFiles 'WindowsPowerShell\Modules')             = 'All users, 5.1'
        (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\Modules') = 'Windows'
    }
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $all = @($known.Keys) + @($env:PSModulePath -split ';' | Where-Object { $_ })
    foreach ($path in $all) {
        $full = $path.TrimEnd('\')
        if (-not $seen.Add($full)) { continue }
        [pscustomobject]@{ Path = $full; Where = if ($known.Contains($path)) { $known[$path] } else { 'Other' } }
    }
}
function psmodules {                                   # pip list, for PowerShell modules
    # Installed PowerShell modules for PowerShell 7 and Windows PowerShell 5.1:
    # the newest version in each folder, how many versions it has there, where
    # it is, which PowerShell loads it, and the repository it came from.
    # NAME takes wildcards (psmodules az*); -All lists every version.
    # Modules that come with Windows or PowerShell 7 (about a hundred) are left
    # out unless -BuiltIn.
    param([Parameter(Position = 0)][string[]]$Name = '*', [switch]$All, [switch]$BuiltIn)
    $roots = @(Get-ProfileModuleRoot | Where-Object {
            [IO.Directory]::Exists($_.Path) -and ($BuiltIn -or $_.Where -notin 'Windows', 'Built in, 7') })
    # Get-Module -ListAvailable reads PSModulePath, so point it at every folder
    # for this one call. -SkipEditionCheck lists Windows modules not marked for 7.
    $saved = $env:PSModulePath
    try {
        $env:PSModulePath = $roots.Path -join ';'
        $found = @(Get-Module -ListAvailable -SkipEditionCheck -Name $Name -ErrorAction SilentlyContinue)
    }
    finally { $env:PSModulePath = $saved }
    # Which repository installed each version, where PSResourceGet knows it.
    $sources = @{}
    if (Get-Command Get-InstalledPSResource -ErrorAction SilentlyContinue) {
        foreach ($resource in Get-InstalledPSResource -Name $Name -ErrorAction SilentlyContinue) {
            $sources["$($resource.Name)|$($resource.Version)"] = $resource.Repository
        }
    }
    $rows = foreach ($module in $found) {
        $root = $roots | Where-Object { $module.ModuleBase.StartsWith($_.Path + '\', 'OrdinalIgnoreCase') } |
            Sort-Object { $_.Path.Length } -Descending | Select-Object -First 1
        $where = if ($root) { $root.Where } else { 'Other' }
        # 7 checks CompatiblePSEditions only in the Windows folder: modules
        # there not marked Core load through Windows PowerShell compatibility.
        $runsIn = switch ($where) {
            'User, 5.1' { '5.1' }
            'All users, 5.1' { '5.1, 7' }
            'Windows' { if ($module.CompatiblePSEditions -contains 'Core') { '5.1, 7' } else { '5.1, 7 (compat)' } }
            default { '7' }
        }
        [pscustomobject]@{
            Name = $module.Name; Version = $module.Version; Versions = 1; Where = $where; RunsIn = $runsIn
            Source = $sources["$($module.Name)|$($module.Version)"]; Path = $module.ModuleBase
        }
    }
    $order = @{}; $i = 0; foreach ($root in $roots) { if (-not $order.Contains($root.Where)) { $order[$root.Where] = $i++ } }
    $rows = @($rows | Sort-Object -Unique -Property Name, Where, Version, Path)
    if (-not $All) {
        $rows = foreach ($group in $rows | Group-Object Name, Where) {
            $newest = $group.Group | Sort-Object Version -Descending | Select-Object -First 1
            $newest.Versions = @($group.Group.Version | Select-Object -Unique).Count
            $newest
        }
    }
    $view = [Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet',
        [string[]]('Name', 'Version', 'Versions', 'Where', 'RunsIn', 'Source'))
    $rows | Sort-Object Name, { $order[$_.Where] }, @{ e = 'Version'; Descending = $true } | ForEach-Object {
        $_.PSObject.Members.Add([Management.Automation.PSMemberSet]::new('PSStandardMembers', [Management.Automation.PSMemberInfo[]]@($view)))
        $_
    }
}
function admin {                                       # elevated Windows Terminal here
    $here = $PWD.ProviderPath
    if ($here.EndsWith('\')) { $here += '.' }          # "C:\" would escape the quote
    if (Get-Command wt.exe -ErrorAction SilentlyContinue) {
        Start-Process -FilePath wt.exe -ArgumentList "-d `"$here`"" -Verb RunAs
    }
    else {
        Start-Process -FilePath (Get-Process -Id $PID).Path -Verb RunAs
    }
}
function color {                                       # color [NAME|RRGGBB|reset]  (this tab, this session)
    param([ArgumentCompletions('red', 'orange', 'green', 'blue', 'purple', 'teal', 'gray', 'quake', 'matrix', 'amber', 'c64', 'reset')][string]$Name)
    $colors = [ordered]@{
        red = 'B00020'; orange = 'B26A00'; green = '2E7D32'; blue = '1565C0'
        purple = '6A1B9A'; teal = '00796B'; gray = '5A5D63'
        quake = '6B4423'; matrix = '0F5C2E'; amber = '8A5A00'; c64 = '6C5EB5'
    }
    # Full looks: foreground, background, cursor, selection, then the 16 text
    # colors in ANSI order (black, red, green, yellow, blue, purple, cyan, white).
    $looks = [ordered]@{
        quake  = 'D4B483 18120E F2C14E 4A321F 120D0A 9E2A2B 5C7A47 C88A36 4A6B82 7A4968 567D7E C2A887 ' +
            '59483B D64045 8AB060 F2C14E 739EB8 A86B90 7FB3B5 F0DEC4'
        matrix = '4AF07A 050F08 7CFFA0 14532D 07140B E0524A 2FBF5B C9D24A 2E9E8F 7FB069 3FD0A0 A8E6B8 ' +
            '4F8560 FF6B61 5CFF8F E8F06A 4FC7B5 A6D98A 6FF0C4 D8FFE2'
        amber  = 'FFB000 1A0F00 FFD060 5A3A00 140B00 E5533D A3A83A E69A00 B98A4A D07A4A C9A45C E8C27A ' +
            '8F6A34 FF7259 C9CF55 FFC83D DDB070 F09A68 EBCB86 FFE9BF'
        c64    = 'A79BEB 352879 B5ABF5 1E1650 1E1650 F09484 94E089 CBD67C A299F0 D49ADF 7FD3DB D0D0D0 ' +
            '8F88C4 F8B0A2 B8F5AC E8F28A B5ABF5 DDA8E6 9AE6EC FFFFFF'
    }
    $choices = "$($colors.Keys -join ', '), reset, or a hex color such as 1565C0 or '#1565C0'"
    if (-not $Name) { "Tab colors: $choices. These also recolor this pane: $($looks.Keys -join ', ')."; return }
    $hex = if ($colors.Contains($Name)) { $colors[$Name] } else { $Name -replace '^#' }
    if ($Name -ne 'reset' -and $hex -notmatch '\A[0-9a-f]{6}\z') { throw "Unknown color '$Name'. Use $choices." }
    # Only Windows Terminal sets WT_SESSION, and programs started in it inherit it.
    # No version check: a Terminal that doesn't know a code ignores it.
    if (-not $env:WT_SESSION) { throw 'color works only in Windows Terminal.' }
    # 264 is Windows Terminal's own color table entry for the tab. OSC 4 sets an
    # entry, and OSC 104 restores the value from the Terminal profile.
    # Entries 0-15 are the text palette. OSC 10, 11, 12 and 17 set the foreground,
    # background, cursor and selection; 110, 111, 112 and 117 restore them.
    $codes = if ($Name -eq 'reset') { "104;264;$(0..15 -join ';')", '110', '111', '112', '117' }
    else {
        "4;264;$hex"
        if ($looks.Contains($Name)) {
            $foreground, $background, $cursor, $selection, $palette = -split $looks[$Name]
            '4;' + ((0..15 | ForEach-Object { "$_;$($palette[$_])" }) -join ';')
            "10;$foreground", "11;$background", "12;$cursor", "17;$selection"
        }
    }
    Write-Host (-join (ConvertTo-ProfileOsc $codes)) -NoNewline
    # Remembered so tabglow can put this color back. Setting the tab color
    # replaces a highlight, and the next prompt leaves the choice alone.
    $global:ProfileTabColor = if ($Name -eq 'reset') { $null } else { $hex }
    $global:ProfileTabGlowActive = $false
    $global:ProfileTabAlertPending = 'suppress'
}
function title {                                       # title [TEXT|reset]  (this tab, this session)
    # $args keeps unquoted text as typed, such as 001122 or web01 - patching.
    # PowerShell reads the line first, so ; & # ( ) and quotes never reach $args
    # unquoted: "title a;b" names the tab "a" and runs b as a command.
    $text = "$args" -replace '\p{Cc}+', ' '
    $asked = $false
    if (-not $text.Trim()) {
        # Ask only when the command was typed at the prompt with a keyboard.
        # A script that calls title (CommandOrigin Internal) or piped input
        # gets the name and usage instead, and never waits.
        if ($MyInvocation.CommandOrigin -ne 'Runspace' -or [Console]::IsInputRedirected) {
            "Tab title: $($Host.UI.RawUI.WindowTitle)"
            'To change it: title TEXT. To restore the first title: title reset'
            return
        }
        Write-Host "Tab title: $($Host.UI.RawUI.WindowTitle)"
        # Read-Host returns the line exactly as typed. Enter keeps the title,
        # and Ctrl+C stops here.
        $text = "$(Read-Host 'New title (Enter keeps it)')" -replace '\p{Cc}+', ' '
        if (-not $text.Trim()) { return }
        $asked = $true
    }
    # Saved once, before the first change, so a profile reload keeps it.
    if ($null -eq $global:ProfileFirstTitle) { $global:ProfileFirstTitle = $Host.UI.RawUI.WindowTitle }
    # "reset" typed at the question is a title like any other.
    $Host.UI.RawUI.WindowTitle = if ($text -eq 'reset' -and -not $asked) { $global:ProfileFirstTitle } else { $text }
}
function ConvertTo-ProfileOsc {
    # Windows Terminal codes as OSC sequences: ESC ] CODE ESC \. Each six-digit
    # hex color becomes rgb:RR/GG/BB, keeping its letter case.
    param([string[]]$Code)
    foreach ($item in $Code) {
        "$([char]27)]$($item -replace '\b([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})\b', 'rgb:$1/$2/$3')$([char]27)\"
    }
}

# --- Tab glow ------------------------------------------------------------------
# tabglow highlights this tab in amber (cyan if the tab is already that amber)
# until the prompt after the next command. The same highlight can mark a long
# or failed command, or sshcopyid waiting for an answer; all of that is off
# until set in profile.d\90-local.ps1. Every load puts these defaults back
# before the snippets run.
$global:ProfileTabAlertSeconds = 0          # highlight after commands this long, in seconds
$global:ProfileTabAlertOnFailure = $false   # only when the command failed ($? false)
$global:ProfileTabAlertOnInput = $false     # while sshcopyid asks for a config name
$global:ProfileTabAlertBell = $false        # also send BEL; Terminal's bell settings apply
# State lives for the session and survives a reload.
if (-not (Test-Path -LiteralPath Variable:global:ProfileTabColor)) { $global:ProfileTabColor = $null }   # set by color
if (-not (Test-Path -LiteralPath Variable:global:ProfileTabGlowActive)) { $global:ProfileTabGlowActive = $false }
if (-not (Test-Path -LiteralPath Variable:global:ProfileTabAlertLastEvaluatedHistoryId)) { $global:ProfileTabAlertLastEvaluatedHistoryId = $null }
# keep or suppress: a tabglow or color since the last prompt, which the next prompt honors once.
if (-not (Test-Path -LiteralPath Variable:global:ProfileTabAlertPending)) { $global:ProfileTabAlertPending = 'none' }
function Test-ProfileTabAlertHost {
    # Windows Terminal, but not VS Code's terminal, which inherits WT_SESSION
    # when VS Code was started from a Terminal tab.
    [bool]$env:WT_SESSION -and $env:TERM_PROGRAM -ne 'vscode'
}
function Get-ProfileTabAlertConfig {
    # The settings, each falling back to its default when unusable: the
    # threshold must be a positive finite number (not text such as '15'),
    # the switches true or false.
    $seconds = $global:ProfileTabAlertSeconds
    $numeric = [byte], [sbyte], [int16], [uint16], [int], [uint32], [long], [uint64], [single], [double], [decimal]
    $limit = if ($null -ne $seconds -and $seconds.GetType() -in $numeric) { [double]$seconds } else { 0 }
    if (-not ([double]::IsFinite($limit) -and $limit -gt 0)) { $limit = 0 }
    [pscustomobject]@{
        Seconds   = $limit
        OnFailure = $global:ProfileTabAlertOnFailure -is [bool] -and $global:ProfileTabAlertOnFailure
        OnInput   = $global:ProfileTabAlertOnInput -is [bool] -and $global:ProfileTabAlertOnInput
        Bell      = $global:ProfileTabAlertBell -is [bool] -and $global:ProfileTabAlertBell
    }
}
function Get-ProfileTabColorCode {
    # The code for the highlight, or the one that puts back the color chosen
    # with color, or else the Terminal profile's own (OSC 104).
    param([switch]$Alert)
    if ($Alert) { if ("$global:ProfileTabColor" -eq 'FFB000') { '4;264;00D7FF' } else { '4;264;FFB000' } }
    elseif ($global:ProfileTabColor) { "4;264;$global:ProfileTabColor" }
    else { '104;264' }
}
function tabglow {                                     # tabglow [off]  (highlight this tab until the next command ends)
    param([ArgumentCompletions('off')][string]$State)
    if ($args.Count -or ($PSBoundParameters.ContainsKey('State') -and $State -ne 'off')) {
        throw "Unknown argument '$((@($State) + $args) -join ' ')'. Use tabglow to highlight this tab, or tabglow off."
    }
    # Elsewhere, silently nothing, and no state changes.
    if (-not (Test-ProfileTabAlertHost)) { return }
    if ($State) {
        if ($global:ProfileTabGlowActive) { Write-Host (ConvertTo-ProfileOsc (Get-ProfileTabColorCode)) -NoNewline }
        $global:ProfileTabGlowActive = $false
        $global:ProfileTabAlertPending = 'suppress'
        return
    }
    $text = ConvertTo-ProfileOsc (Get-ProfileTabColorCode -Alert)
    if ((Get-ProfileTabAlertConfig).Bell) { $text += [char]7 }
    Write-Host $text -NoNewline
    $global:ProfileTabGlowActive = $true
    $global:ProfileTabAlertPending = 'keep'
}
function Update-ProfileTabAlert {
    # Called by prompt with $? and the last history entry. Returns the codes
    # for the front of the prompt string: clear an old highlight, then
    # highlight for a command that just finished, if it qualifies.
    param([bool]$Succeeded, $Last)
    if ($NestedPromptLevel -or -not (Test-ProfileTabAlertHost)) { return '' }
    # Each finished entry counts once, even if it can't alert. Ids keep
    # growing after Clear-History, so a smaller one is uncertain and is skipped.
    $fresh = $false
    $seen = $global:ProfileTabAlertLastEvaluatedHistoryId
    if ($Last -and $Last.ExecutionStatus -ne 'Running' -and $Last.Id -ne $seen) {
        $global:ProfileTabAlertLastEvaluatedHistoryId = $Last.Id
        $fresh = ($null -eq $seen -or $Last.Id -gt $seen) -and $Last.ExecutionStatus -ne 'Stopped' -and
            $Last.EndExecutionTime -ge $Last.StartExecutionTime
    }
    # A tabglow or color since the last prompt decides this one.
    $pending = $global:ProfileTabAlertPending
    $global:ProfileTabAlertPending = 'none'
    if ($pending -eq 'keep' -or $pending -eq 'suppress') { return '' }
    $config = Get-ProfileTabAlertConfig
    if ($fresh -and $config.Seconds -and ($Last.EndExecutionTime - $Last.StartExecutionTime).TotalSeconds -ge $config.Seconds -and
        (-not $Succeeded -or -not $config.OnFailure)) {
        # Already highlighted: this replaces it, so the tab stays lit.
        $global:ProfileTabGlowActive = $true
        $text = ConvertTo-ProfileOsc (Get-ProfileTabColorCode -Alert)
        if ($config.Bell) { $text += [char]7 }
        return $text
    }
    if (-not $global:ProfileTabGlowActive) { return '' }
    $global:ProfileTabGlowActive = $false
    ConvertTo-ProfileOsc (Get-ProfileTabColorCode)
}
function Start-ProfileTabInputAlert {
    # While sshcopyid waits for an answer: highlight the tab unless it already
    # is, and ring once. Changes no state. Returns whether to restore it.
    $config = Get-ProfileTabAlertConfig
    if (-not $config.OnInput -or -not (Test-ProfileTabAlertHost)) { return $false }
    $text = if ($global:ProfileTabGlowActive) { '' } else { ConvertTo-ProfileOsc (Get-ProfileTabColorCode -Alert) }
    if ($config.Bell) { $text += [char]7 }
    if ($text) { Write-Host $text -NoNewline }
    -not $global:ProfileTabGlowActive
}
function Stop-ProfileTabInputAlert {
    param([bool]$Restore)
    if ($Restore) { Write-Host (ConvertTo-ProfileOsc (Get-ProfileTabColorCode)) -NoNewline }
}
function psdefault {                                   # psdefault [5|7]  (what "powershell" starts)
    param([ValidateSet('5', '7')][string]$Version)
    $ErrorActionPreference = 'Stop'                    # save the choice before applying it
    $file = Join-Path $env:LOCALAPPDATA 'PowerShellProfile\powershell-7'
    if ($Version -eq '7') {
        if (-not (Get-Command -Name pwsh -CommandType Application -ErrorAction SilentlyContinue)) { throw 'pwsh is not on PATH.' }
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $file))
        [IO.File]::WriteAllText($file, '')
        Set-Alias -Name powershell -Value pwsh -Scope Global
    }
    elseif ($Version -eq '5') {
        if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) }
        Remove-Alias -Name powershell -Scope Global -Force -ErrorAction SilentlyContinue
    }
    # Report what typing it would do now, including an alias from a snippet.
    $alias = Get-Alias -Name powershell -ErrorAction SilentlyContinue
    if (-not $alias) { 'powershell starts Windows PowerShell 5.1. To change it: psdefault 7' }
    elseif ($alias.Definition -eq 'pwsh') { 'powershell starts PowerShell 7 (powershell.exe is still 5.1). To change it: psdefault 5' }
    else { "powershell is an alias for $($alias.Definition), set outside psdefault." }
}
# The file exists when "psdefault 7" was chosen on this machine. It stays out of
# Documents, which OneDrive can copy to other machines.
if ([IO.File]::Exists("$env:LOCALAPPDATA\PowerShellProfile\powershell-7")) {
    Set-Alias -Name powershell -Value pwsh -Scope Global
}
function Enable-ProfileCommandNotFound {
    # Loads the module on another thread: it takes about 0.2 seconds, and what it
    # registers works in the whole process. The variable keeps it alive and stops
    # a second load when the profile is loaded again. It's never disposed, on
    # purpose: the module's handlers stay registered for the whole session. If
    # the import fails, the idle runspace only holds the error, which installdeps
    # reads with EndInvoke.
    if ($global:ProfileCommandNotFound -or -not (Test-ProfileModule Microsoft.WinGet.CommandNotFound)) { return }
    # PowerToys adds its own import to $PROFILE, and a second one shows an error.
    if ([IO.File]::Exists("$PROFILE") -and [IO.File]::ReadAllText("$PROFILE").Contains('Microsoft.WinGet.CommandNotFound')) { return }
    $shell = [powershell]::Create()
    [void]$shell.AddScript('Import-Module -Name Microsoft.WinGet.CommandNotFound -ErrorAction Stop')
    $global:ProfileCommandNotFound = [pscustomobject]@{ Shell = $shell; Run = $shell.BeginInvoke() }
}
Enable-ProfileCommandNotFound
function Install-ProfileCommandNotFound {
    # AuthenticodeCheck refuses this module where its catalog's certificate isn't
    # trusted. Instead, check every code file, then copy exactly those files.
    param([string]$Destination = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PowerShell\Modules'))
    $ErrorActionPreference = 'Stop'
    $temp = Join-Path ([IO.Path]::GetTempPath()) "profile-$([guid]::NewGuid().ToString('n'))"
    [void][IO.Directory]::CreateDirectory($temp)
    try {
        Save-PSResource -Name Microsoft.WinGet.CommandNotFound -Repository PSGallery -Path $temp -TrustRepository -IncludeXml
        $code = @(Get-ChildItem -LiteralPath $temp -Recurse -File -Force |
            Where-Object Extension -in '.dll', '.exe', '.winmd', '.ps1', '.psm1', '.psd1', '.ps1xml', '.cdxml')
        if (-not $code) { throw 'The download has no code files.' }
        foreach ($file in $code) {
            $signature = Get-AuthenticodeSignature -LiteralPath $file.FullName
            $signer = "$($signature.SignerCertificate.Subject)"
            $known = $signer -match '^CN="?Microsoft (Corporation|3rd Party Application Component)"?,' -or
                ($file.Name -eq 'Newtonsoft.Json.dll' -and $signer -match '^CN="?Json\.NET \(\.NET Foundation\)"?,')
            if ("$($signature.Status)" -ne 'Valid' -or -not $known) {
                throw "Nothing was installed. $($file.Name) has an unexpected signature: $($signature.Status) $signer"
            }
        }
        # Name\Version folders. The module itself goes last, after what it needs.
        foreach ($source in Get-ChildItem -LiteralPath $temp -Directory | Sort-Object { $_.Name -eq 'Microsoft.WinGet.CommandNotFound' } | Get-ChildItem -Directory) {
            $target = Join-Path $Destination "$($source.Parent.Name)\$($source.Name)"
            if ([IO.Directory]::Exists($target)) { continue }
            $copied = $false
            try {
                [void][IO.Directory]::CreateDirectory((Split-Path -Parent $target))
                Copy-Item -LiteralPath $source.FullName -Destination $target -Recurse
                $copied = $true
            }
            finally {
                if (-not $copied -and [IO.Directory]::Exists($target)) { [IO.Directory]::Delete($target, $true) }
            }
        }
    }
    finally { [IO.Directory]::Delete($temp, $true) }
}
function installdeps {                                 # installdeps [CommandNotFound]  (optional modules)
    [CmdletBinding(SupportsShouldProcess)]
    param([ValidateSet('CompletionPredictor', 'CommandNotFound')][string]$Name = 'CompletionPredictor')
    $module = if ($Name -eq 'CommandNotFound') { 'Microsoft.WinGet.CommandNotFound' } else { $Name }
    $found = Get-Module -ListAvailable -Name $module | Select-Object -First 1
    if ($found) { return "$module $($found.Version) is already installed." }
    if ($Name -eq 'CommandNotFound' -and -not (Get-Command -Name winget -CommandType Application -ErrorAction SilentlyContinue)) { throw 'winget is not on PATH.' }
    if (-not $PSCmdlet.ShouldProcess("$module from the PowerShell Gallery", 'Install for the current user')) { return }
    $ConfirmPreference = 'None'                        # -Confirm asks once, not for each step
    if ($Name -eq 'CommandNotFound') { Install-ProfileCommandNotFound }
    else {
        # AuthenticodeCheck refuses files without a valid, trusted signature.
        Install-PSResource -Name $module -Repository PSGallery -Scope CurrentUser -TrustRepository -AuthenticodeCheck -ErrorAction Stop
    }
    try {
        if ($Name -eq 'CommandNotFound') {
            Enable-ProfileCommandNotFound
            [void]$ProfileCommandNotFound.Shell.EndInvoke($ProfileCommandNotFound.Run)
            return "Installed $module. Missing commands now get a winget suggestion."
        }
        Enable-ProfilePredictor
        "Installed $module. Parameter and path suggestions are on."
    }
    catch { "Installed $module, but it could not start here: $($_.Exception.Message) Open a new tab." }
}

# --- 2.7 Network and history ------------------------------------------------
function ports {                                       # ss -tlnp
    $names = @{}
    Get-Process | ForEach-Object { $names[$_.Id] = $_.ProcessName }
    Get-NetTCPConnection -State Listen | Sort-Object LocalPort, LocalAddress |
        Select-Object LocalAddress, LocalPort, OwningProcess,
            @{ n = 'Process'; e = { $names[[int]$_.OwningProcess] } }
}
function ipa {                                         # ip -br addr
    Get-NetIPAddress | Where-Object AddressState -eq 'Preferred' |
        Sort-Object InterfaceAlias, AddressFamily |
        Select-Object InterfaceAlias, AddressFamily,
            @{ n = 'Address'; e = { "$($_.IPAddress)/$($_.PrefixLength)" } }
}
function tn {                                          # nc -zv HOST [PORT]
    # HOST may be a Host alias from ~/.ssh/config (Tab completes them): its
    # HostName and Port are used. PORT defaults to that Port, else 22.
    # "ssh -G" gives what ssh itself would use, including Host * and Match
    # blocks. Without ssh, the profile's own reader is used.
    param([Parameter(Mandatory)][string]$ComputerName, [int]$Port)
    $ssh = if (Get-Command -Name ssh -CommandType Application -ErrorAction Ignore) {
        Get-ProfileSshSetting $ComputerName (Join-Path $HOME '.ssh\config')
    }
    if ($ssh -and $ssh.hostname) {
        $ComputerName = $ssh.hostname
        if (-not $Port) { $Port = if ($ssh.port) { [int]$ssh.port } else { 22 } }
    }
    else {
        $entry = Get-SshConfigHost | Where-Object Host -eq $ComputerName | Select-Object -First 1
        if ($entry -and $entry.HostName) { $ComputerName = $entry.HostName }
        if (-not $Port) { $Port = if ($entry -and $entry.Port) { [int]$entry.Port } else { 22 } }
    }
    Test-NetConnection -ComputerName $ComputerName -Port $Port
}
function flushdns {                                    # needs admin
    Clear-DnsClientCache -ErrorAction Stop
    'DNS client cache cleared.'
}
function hist {                                        # history | grep TEXT  (all sessions)
    # Searches PSReadLine's saved history file, not just this session's
    # Get-History. Plain text match; the last 30 hits, oldest first; hist
    # lines themselves are left out.
    # ConsoleHost_history.txt includes commands from earlier sessions.
    $file = (Get-PSReadLineOption).HistorySavePath
    if (-not (Test-Path -LiteralPath $file)) { return }
    $text = $args -join ' '
    if ($text) {
        Select-String -LiteralPath $file -SimpleMatch -Pattern $text |
            ForEach-Object Line | Where-Object { $_ -notmatch '^\s*hist\b' } |
            Select-Object -Last 30
    }
    else { Get-Content -LiteralPath $file -Tail 30 }
}

function sshkeys {                                     # ssh-keygen -l for ~/.ssh/*.pub
    # Fingerprints are computed here, as ssh-keygen -l shows them (SHA256).
    param([string]$Path = (Join-Path $HOME '.ssh'))
    foreach ($file in Get-ChildItem -LiteralPath $Path -Filter '*.pub' -File -ErrorAction SilentlyContinue | Sort-Object Name) {
        $line = [IO.File]::ReadAllLines($file.FullName) | Where-Object { $_ -match '\S' -and $_ -notmatch '^\s*#' } | Select-Object -First 1
        $blob = $null
        if ("$line" -match '^\s*(\S+)\s+([A-Za-z0-9+/]+={0,2})(?:\s+(.*?))?\s*$') {
            $kind, $data, $comment = $Matches[1], $Matches[2], $Matches[3]
            try { $blob = [Convert]::FromBase64String($data) } catch { $blob = $null }
        }
        if (-not $blob) { Write-Warning "$($file.Name) is not an SSH public key."; continue }
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $hash = $sha.ComputeHash($blob) } finally { $sha.Dispose() }
        $type = switch -Regex ($kind) {
            '^ssh-ed25519$' { 'ED25519'; break }
            '^sk-ssh-ed25519' { 'ED25519-SK'; break }
            '^ecdsa-' { 'ECDSA'; break }
            '^sk-ecdsa-' { 'ECDSA-SK'; break }
            '^ssh-rsa$' { 'RSA'; break }
            '^ssh-dss$' { 'DSA'; break }
            default { $kind }
        }
        $private = $file.FullName.Substring(0, $file.FullName.Length - 4)
        $key = [pscustomobject]@{
            Name = $file.Name; Type = $type; Comment = $comment
            Fingerprint = 'SHA256:' + [Convert]::ToBase64String($hash).TrimEnd('=')
            Path = $file.FullName; PrivateKey = if ([IO.File]::Exists($private)) { $private }; Line = $line.Trim()
        }
        # A table of these four; Path, PrivateKey and Line stay available.
        $view = [Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', [string[]]('Name', 'Type', 'Comment', 'Fingerprint'))
        $key.PSObject.Members.Add([Management.Automation.PSMemberSet]::new('PSStandardMembers', [Management.Automation.PSMemberInfo[]]@($view)))
        $key
    }
}
function Invoke-ProfileSsh {
    # Runs ssh.exe and returns its output and exit code. sshcopyid's only way
    # to reach ssh, so tests can replace it. -Quiet hides ssh's messages.
    param([string[]]$Arguments, [string[]]$InputLines, [switch]$Quiet)
    $output = if ($InputLines -and $Quiet) { $InputLines | & ssh @Arguments 2>$null }
    elseif ($InputLines) { $InputLines | & ssh @Arguments }
    elseif ($Quiet) { & ssh @Arguments 2>$null }
    else { & ssh @Arguments }
    [pscustomobject]@{ Output = @($output); ExitCode = $LASTEXITCODE }
}
function Get-ProfileSshSetting {
    # The user, hostname, port and identity files ssh would use for Target,
    # from "ssh -G", which reads the config without connecting. -T: without
    # it, ssh -G waits forever when there is no console (Windows OpenSSH 9.5).
    # A missing config is read as none.
    param([string]$Target, [string]$ConfigPath, [int]$Port)
    $config = if ([IO.File]::Exists($ConfigPath)) { $ConfigPath } else { 'none' }
    $arguments = @('-T', '-G', '-F', $config) + $(if ($Port) { '-p', "$Port" }) + $Target
    $result = Invoke-ProfileSsh -Arguments $arguments -Quiet
    if ($result.ExitCode) { return }
    $settings = @{ identityfile = @() }
    foreach ($line in $result.Output) {
        $name, $value = "$line" -split ' ', 2
        if ($name -eq 'identityfile') {
            # ~/.ssh/x and C:/x/y, as ssh prints them, compared as full paths.
            $path = $value.Trim('"')
            if ($path -match '^~[\\/]') { $path = Join-Path $HOME $path.Substring(2) }
            $settings.identityfile += [IO.Path]::GetFullPath($path.Replace('/', '\'))
        }
        elseif ($name) { $settings[$name] = $value }
    }
    $settings
}
function Add-ProfileSshConfigHost {
    # After sshcopyid: offer a Host entry for Target in the SSH config.
    # Existing entries are reported, never changed. Nothing is written if the
    # new entry wouldn't connect the same way, for example because an earlier
    # "Host *" sets User: ssh uses the first value it finds.
    param(
        [string]$Target, [int]$Port, [string]$IdentityFile, [string]$Name,
        [string]$ConfigPath = (Join-Path $HOME '.ssh\config'))
    $user, $hostName = if ($Target -match '^(.*)@([^@]+)$') { $Matches[1], $Matches[2] } else { $null, $Target }
    $IdentityFile = [IO.Path]::GetFullPath($IdentityFile)
    $sshDir = Join-Path $HOME '.ssh\'
    $keyText = if ($IdentityFile.StartsWith($sshDir, 'OrdinalIgnoreCase')) { '~/.ssh/' + $IdentityFile.Substring($sshDir.Length).Replace('\', '/') }
    else { $IdentityFile.Replace('\', '/') }
    if ($keyText -match '\s') { $keyText = '"' + $keyText + '"' }
    $wanted = Get-ProfileSshSetting $Target $ConfigPath $Port
    if (-not $wanted) { "Could not read how ssh connects to $Target, so $ConfigPath was not changed."; return }

    # The name typed, or another name for the same server, user and port.
    $hosts = @(Get-SshConfigHost -Path $ConfigPath)
    $sameServer = @()
    foreach ($entry in $hosts) {
        if ($entry.Host -ne $hostName -and $entry.HostName -ne $hostName -and $entry.HostName -ne $wanted.hostname) { continue }
        $settings = Get-ProfileSshSetting $entry.Host $ConfigPath
        if (-not $settings -or $settings.hostname -ne $wanted.hostname -or $settings.port -ne $wanted.port) { continue }
        if ($entry.Host -ne $hostName -and $settings.user -ne $wanted.user) { $sameServer += $entry; continue }
        "$Target is already in $ConfigPath as '$($entry.Host)'."
        if ($settings.identityfile -notcontains $IdentityFile) {
            "To use this key with it, add this line under 'Host $($entry.Host)':"
            "    IdentityFile $keyText"
        }
        return
    }

    # Suggest the first part of a DNS name, not an IP address.
    $label = if ($hostName -match '^[\d.]+$' -or $hostName.Contains(':')) { $null } else { $hostName.Split('.')[0] }
    if ($label -and $sameServer) { $label = "$label-$($wanted.user)" }
    if ($label -and $hosts.Host -contains $label) {
        $label = if ($hosts.Host -notcontains "$label-$($wanted.user)") { "$label-$($wanted.user)" }
    }
    $asked = -not $Name
    # The tab glows while the question waits, if $ProfileTabAlertOnInput is set.
    $glow = $asked -and (Start-ProfileTabInputAlert)
    try {
        while ($true) {
            if ($asked) {
                $prompt = if ($label) { "Name for $ConfigPath [$label] (- skips)" } else { "Name for $ConfigPath (Enter skips)" }
                $Name = "$(Read-Host $prompt)".Trim()
                if (-not $Name -and $label) { $Name = $label }
                if (-not $Name -or $Name -eq '-') { return }
            }
            $problem = if ($Name -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') { "'$Name' can't be a name: use letters, digits, dots, dashes or underscores." }
            elseif ($hosts.Host -contains $Name) {
                "'$Name' is already used for $(($hosts | Where-Object Host -eq $Name | Select-Object -First 1).HostName). Choose another name."
            }
            if (-not $problem) { break }
            $problem
            if (-not $asked) { return }
        }
    }
    finally { Stop-ProfileTabInputAlert $glow }

    $text = if ([IO.File]::Exists($ConfigPath)) { [IO.File]::ReadAllText($ConfigPath) } else { '' }
    $newline = if ($text -match '\r\n' -or -not $text) { "`r`n" } else { "`n" }
    $lines = @("Host $Name", "    HostName $($wanted.hostname)", "    User $($wanted.user)")
    if ($wanted.port -ne '22') { $lines += "    Port $($wanted.port)" }
    $lines += "    IdentityFile $keyText"
    $separator = if (-not $text) { '' } elseif ($text.EndsWith("`n")) { $newline } else { $newline + $newline }
    $block = $separator + ($lines -join $newline) + $newline

    # Check the result in a copy first.
    $trial = Join-Path ([IO.Path]::GetTempPath()) "sshcopyid-$([guid]::NewGuid().ToString('n')).conf"
    try {
        [IO.File]::WriteAllText($trial, $text + $block, [Text.UTF8Encoding]::new($false))
        $result = Get-ProfileSshSetting $Name $trial
    }
    finally { [IO.File]::Delete($trial) }
    $differences = @(
        foreach ($field in 'hostname', 'user', 'port') {
            if ($result.$field -ne $wanted.$field) { "$field would be $($result.$field), not $($wanted.$field)" }
        }
        if ($result.identityfile -notcontains $IdentityFile) { 'the key would not be used' }
    )
    if (-not $result -or $differences) {
        "Not added to ${ConfigPath}: an earlier entry, such as 'Host *', takes precedence ($($differences -join '; '))."
        "To add it yourself, put these lines above that entry:"
        $lines | ForEach-Object { "    $_" }
        return
    }

    $backup = $null
    if ([IO.File]::Exists($ConfigPath)) {
        $backup = "$ConfigPath.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
        [IO.File]::Copy($ConfigPath, $backup)
    }
    else { [void][IO.Directory]::CreateDirectory((Split-Path -Parent $ConfigPath)) }
    # Appended as UTF-8 without a BOM, as OpenSSH on Linux expects. (Windows
    # OpenSSH 9.5 reads either.)
    [IO.File]::AppendAllText($ConfigPath, $block, [Text.UTF8Encoding]::new($false))
    "Added to $ConfigPath$(if ($backup) { " (backup: $(Split-Path -Leaf $backup))" }):"
    $lines | ForEach-Object { "    $_" }
    "Checked: ssh $Name connects as $($wanted.user)@$($wanted.hostname) with this key."
}
function sshcopyid {                                   # ssh-copy-id [-i KEY] [-p PORT] [user@]host ...
    # Copies a public key to Linux or other Unix hosts, checks that a login
    # with the key works, then offers a Host entry for ~/.ssh/config.
    [CmdletBinding()]
    param(
        [Parameter(Position = 0, ValueFromRemainingArguments)][string[]]$Target,
        [Alias('i')][string]$Key,
        [Alias('p')][int]$Port,
        [string]$Name,
        [switch]$NoConfig)
    if (-not $Target) { 'Usage: sshcopyid [-Key NAME] [-Port N] [-NoConfig] [user@]HOST ...  (h ssh for help)'; return }
    foreach ($item in $Target) {
        # A leading dash would reach ssh as an option.
        if ($item -notmatch '^(?:[^@\s]+@)?[^@\s-][^@\s]*$') { throw "'$item' is not a host. Use HOST or user@HOST." }
    }
    if ($Name -and $Target.Count -gt 1) { throw '-Name works with one host only.' }
    $sshDir = Join-Path $HOME '.ssh'
    if ($Key) {
        $path = @($Key, (Join-Path $sshDir $Key)) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
        if ($path -and $path -notlike '*.pub' -and (Test-Path -LiteralPath "$path.pub")) { $path = "$path.pub" }
        if (-not $path -and (Test-Path -LiteralPath (Join-Path $sshDir "$Key.pub"))) { $path = Join-Path $sshDir "$Key.pub" }
        if (-not $path) { throw "No key '$Key'. sshkeys lists your keys." }
        $path = (Resolve-Path -LiteralPath $path).ProviderPath
        $chosen = sshkeys -Path (Split-Path -Parent $path) | Where-Object Path -eq $path
        if (-not $chosen) { throw "$path is not an SSH public key." }
    }
    else {
        $keys = @(sshkeys)
        if (-not $keys) { throw "No SSH keys in $sshDir. Create one with: ssh-keygen -t ed25519" }
        Write-Host "SSH keys in ${sshDir}:"
        for ($i = 0; $i -lt $keys.Count; $i++) {
            Write-Host ('  {0}) {1,-24} {2,-8} {3,-20} {4}' -f ($i + 1), $keys[$i].Name, $keys[$i].Type, $keys[$i].Comment, $keys[$i].Fingerprint)
        }
        while ($true) {
            $answer = "$(Read-Host "Key to copy (1-$($keys.Count), Enter cancels)")".Trim()
            if (-not $answer) { return }
            if ($answer -match '^\d+$' -and [int]$answer -ge 1 -and [int]$answer -le $keys.Count) { break }
        }
        $chosen = $keys[[int]$answer - 1]
    }
    # Without the private key file, ssh signs with the matching key in ssh-agent.
    $identity = if ($chosen.PrivateKey) { $chosen.PrivateKey } else { $chosen.Path }
    # Runs in the server's sh. Single quotes only: Windows PowerShell 5.1 drops
    # double quotes inside arguments to programs. The key arrives on stdin
    # with a Windows line ending, which tr removes. Adds the key once, keeps a
    # final newline, fixes SELinux labels where restorecon exists, and exits 0
    # only if the key is in the file.
    $remote = 'umask 077; mkdir -p ~/.ssh; f=~/.ssh/authorized_keys; touch $f; t=$(mktemp); ' +
        'tr -d ''\r'' | sed ''/^$/d'' > $t; [ -s $f ] && [ $(tail -c1 $f | wc -l) -eq 0 ] && echo >> $f; ' +
        'if grep -qxFf $t $f; then echo sshcopyid:present; else cat $t >> $f; echo sshcopyid:added; fi; ' +
        'if command -v restorecon >/dev/null 2>&1; then restorecon -F ~/.ssh $f; fi; grep -qxFf $t $f; s=$?; rm -f $t; exit $s'
    # @() keeps an empty list: "if" alone would give $null, and $null + a
    # string joins the strings.
    $portArguments = @(if ($Port) { '-p', "$Port" })
    foreach ($item in $Target) {
        $copy = Invoke-ProfileSsh -Arguments ($portArguments + $item + $remote) -InputLines $chosen.Line
        $state = @($copy.Output) -match '^sshcopyid:(added|present)$' | Select-Object -First 1
        if ($copy.ExitCode -eq 255) { "${item}: ssh could not connect or log in, so the key was not copied."; continue }
        if ($copy.ExitCode -or -not $state) {
            "${item}: the key was not copied (exit $($copy.ExitCode)). The server must run sh; Windows servers are not supported."
            continue
        }
        $check = Invoke-ProfileSsh -Quiet -Arguments ($portArguments + @(
                '-o', 'BatchMode=yes', '-o', 'PasswordAuthentication=no', '-o', 'KbdInteractiveAuthentication=no',
                '-o', 'IdentitiesOnly=yes', '-i', $identity, $item, 'echo sshcopyid:ok'))
        $done = if ($state -eq 'sshcopyid:added') { 'key added' } else { 'key was already there' }
        if (@($check.Output) -notcontains 'sshcopyid:ok') {
            "${item}: $done, but a login with it failed. If the key has a passphrase, run ssh-add, then try: ssh -i `"$identity`" $item"
            continue
        }
        "${item}: $done. Checked: key login works."
        if (-not $NoConfig) { Add-ProfileSshConfigHost -Target $item -Port $Port -IdentityFile $identity -Name $Name }
    }
}
Set-Alias -Name ssh-copy-id -Value sshcopyid
function Get-ProfileSshFileProblem {
    # Why Windows OpenSSH would refuse this config file ("Bad owner or
    # permissions"): the owner must be the user, SYSTEM or Administrators, and
    # no one else may write to it. Others may read it. Checked against OpenSSH
    # 9.5 on Windows 11: write or append access for Users or Everyone is
    # refused; read, delete and change-permissions access are not.
    param([string]$Path)
    $acl = Get-Acl -LiteralPath $Path
    $me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $trusted = $me, 'S-1-5-18', 'S-1-5-32-544'
    $nameOf = {
        param($sid)
        try { $sid.Translate([Security.Principal.NTAccount]).Value } catch { $sid.Value }
    }
    $owner = $acl.GetOwner([Security.Principal.SecurityIdentifier])
    if ($trusted -notcontains $owner.Value) { "it is owned by $(& $nameOf $owner)" }
    # Write data, append data, generic write, generic all.
    $writeRights = 0x2 -bor 0x4 -bor 0x40000000 -bor 0x10000000
    $writers = foreach ($rule in $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
        if ($rule.AccessControlType -eq 'Allow' -and $trusted -notcontains $rule.IdentityReference.Value -and
            ([int64]$rule.FileSystemRights -band $writeRights)) { & $nameOf $rule.IdentityReference }
    }
    foreach ($name in $writers | Select-Object -Unique) { "$name can change it" }
}
function Repair-ProfileSshFile {
    # Leaves access to the user, SYSTEM and Administrators only, with full
    # control and no inherited entries, and makes the user the owner if the
    # owner isn't one of those. The user owns the file, so no elevation.
    param([string]$Path)
    $acl = Get-Acl -LiteralPath $Path
    $me = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.GetAccessRules($true, $false, [Security.Principal.SecurityIdentifier]))) {
        $acl.PurgeAccessRules($rule.IdentityReference)
    }
    foreach ($sid in $me.Value, 'S-1-5-18', 'S-1-5-32-544') {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
                [Security.Principal.SecurityIdentifier]$sid, 'FullControl', 'Allow'))
    }
    if (@($me.Value, 'S-1-5-18', 'S-1-5-32-544') -notcontains $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value) {
        $acl.SetOwner($me)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
}
function Test-ProfileSshConfigSyntax {
    # ssh's own complaints about the config, such as "line 3: Bad
    # configuration option: bogus", or nothing. ssh -G reads it without
    # connecting. Its output goes to files: through pipes, with no console,
    # ssh -G waits forever after an error (Windows OpenSSH 9.5).
    param([string]$Path)
    $ssh = Get-Command ssh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $ssh) { return }
    $base = Join-Path ([IO.Path]::GetTempPath()) "sshconfig-$([guid]::NewGuid().ToString('n'))"
    [IO.File]::WriteAllText("$base.in", '')
    try {
        $process = Start-Process -FilePath $ssh.Source -NoNewWindow -PassThru `
            -ArgumentList '-T', '-G', '-F', "`"$Path`"", 'sshconfig-check' `
            -RedirectStandardInput "$base.in" -RedirectStandardOutput "$base.out" -RedirectStandardError "$base.err"
        $null = $process.Handle   # keeps the exit code readable after exit
        if (-not $process.WaitForExit(10000)) { $process.Kill(); 'ssh did not finish reading it'; return }
        if ($process.ExitCode) {
            $lines = @(Get-Content -LiteralPath "$base.err" | Where-Object { $_ -match '\S' })
            $located = @($lines | Where-Object { $_ -match '(line \d+: .*)$' } | ForEach-Object { $Matches[1] })
            if ($located) { $located } else { $lines }
        }
    }
    finally { Remove-Item -LiteralPath "$base.in", "$base.out", "$base.err" -ErrorAction SilentlyContinue }
}
function sshconfig {                                   # $EDITOR ~/.ssh/config
    # Opens the SSH config in $env:EDITOR or Notepad, creating it if missing,
    # after reporting what would make ssh refuse it: an owner or permissions
    # Windows OpenSSH won't accept, or a line ssh can't read. -Check only
    # checks; -Fix repairs the permissions and doesn't open the editor.
    # An editor that waits (EDITOR='code --wait') gets the file checked again
    # once it returns, if it was saved. Notepad returns at once, so run
    # sshconfig -Check after saving there.
    [CmdletBinding()]
    param([switch]$Check, [switch]$Fix, [string]$Path = (Join-Path $HOME '.ssh\config'))
    if (-not [IO.File]::Exists($Path)) {
        if ($Check -or $Fix) { "No $Path yet. sshconfig alone creates it."; return }
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Path))
        [IO.File]::WriteAllText($Path, '')
        "Created $Path (empty)."
    }
    else {
        $problems = @(Get-ProfileSshFileProblem $Path)
        if ($problems -and $Fix) {
            Repair-ProfileSshFile $Path
            $left = @(Get-ProfileSshFileProblem $Path)
            if ($left) { foreach ($problem in $left) { "Could not fix ${Path}: $problem." } }
            else { "Fixed ${Path}: only you, SYSTEM and Administrators can change it now." }
        }
        elseif ($problems) {
            foreach ($problem in $problems) { "ssh will refuse ${Path}: $problem." }
            'To fix: sshconfig -Fix'
        }
        elseif ($Fix) { "Nothing to fix: the owner and permissions of $Path are fine." }
        $syntax = @(Test-ProfileSshConfigSyntax $Path)
        foreach ($line in $syntax) { "ssh can't read ${Path}: $line" }
        if ($Check -and -not $problems -and -not $syntax) { "$Path is fine: ssh can read it, and only you, SYSTEM and Administrators can change it." }
    }
    if ($Check -or $Fix) { return }
    $saved = [IO.File]::GetLastWriteTimeUtc($Path)
    Invoke-ProfileEditor $Path
    if ([IO.File]::Exists($Path) -and [IO.File]::GetLastWriteTimeUtc($Path) -ne $saved) {
        $after = @(Get-ProfileSshFileProblem $Path | ForEach-Object { "ssh will refuse ${Path}: $_." }) +
        @(Test-ProfileSshConfigSyntax $Path | ForEach-Object { "ssh can't read ${Path}: $_" })
        if ($after) { $after } else { "Checked after saving: ssh can read $Path." }
    }
}
function puttysessions {                               # PuTTY saved sessions, as ssh config
    # PuTTY's saved sessions: host, port, user, protocol and key file. The
    # installed PuTTY and the standalone putty.exe both keep them in the
    # registry, under HKCU\Software\SimonTatham\PuTTY\Sessions, with names
    # URL-encoded ("My Server" is My%20Server). A host typed as user@host is
    # saved that way, with UserName empty. Portable builds that keep sessions
    # in files aren't read. -Config prints a matching Host entry for each SSH
    # session, to add to ~/.ssh/config yourself; nothing is written.
    param(
        [Parameter(Position = 0)][string]$Name = '*', [switch]$Config,
        [string]$RegistryPath = 'HKCU:\Software\SimonTatham\PuTTY\Sessions',
        [string]$ConfigPath = (Join-Path $HOME '.ssh\config'))
    $sessions = foreach ($key in Get-ChildItem -LiteralPath $RegistryPath -ErrorAction SilentlyContinue) {
        $sessionName = [Uri]::UnescapeDataString($key.PSChildName)
        if ($sessionName -eq 'Default Settings' -or $sessionName -notlike $Name) { continue }
        $hostName = "$($key.GetValue('HostName'))"
        $user = "$($key.GetValue('UserName'))"
        if ($hostName -match '^(.*)@([^@]+)$') { if (-not $user) { $user = $Matches[1] }; $hostName = $Matches[2] }
        $session = [pscustomobject]@{
            Name = $sessionName; Host = $hostName; Port = $key.GetValue('PortNumber'); User = $user
            Protocol = "$($key.GetValue('Protocol'))"; KeyFile = "$($key.GetValue('PublicKeyFile'))"
        }
        $view = [Management.Automation.PSPropertySet]::new('DefaultDisplayPropertySet', [string[]]('Name', 'Host', 'Port', 'User', 'Protocol', 'KeyFile'))
        $session.PSObject.Members.Add([Management.Automation.PSMemberSet]::new('PSStandardMembers', [Management.Automation.PSMemberInfo[]]@($view)))
        $session
    }
    if (-not $sessions) {
        if (-not (Test-Path -LiteralPath $RegistryPath)) { "No PuTTY sessions saved for this user ($RegistryPath)." }
        return
    }
    if (-not $Config) { return $sessions | Sort-Object Name }

    $known = @(Get-SshConfigHost -Path $ConfigPath)
    "# From PuTTY's saved sessions. Not written anywhere: add what you want to"
    "# $ConfigPath yourself (sshconfig opens it)."
    foreach ($session in $sessions | Sort-Object Name) {
        ''
        if ($session.Protocol -ne 'ssh') { "# '$($session.Name)' uses $($session.Protocol), not SSH: skipped."; continue }
        if (-not $session.Host) { "# '$($session.Name)' has no host name: skipped."; continue }
        # A Host name ssh and Tab completion handle: spaces become dashes.
        $alias = ($session.Name -replace '\s+', '-') -replace '[^A-Za-z0-9._-]', ''
        if ($alias -notmatch '^[A-Za-z0-9]') { $alias = "putty-$alias" }
        $port = if ($session.Port) { [int]$session.Port } else { 22 }
        $same = $known | Where-Object {
            ($_.HostName -eq $session.Host -or (-not $_.HostName -and $_.Host -eq $session.Host)) -and
            ([int]$(if ($_.Port) { $_.Port } else { 22 })) -eq $port -and (-not $session.User -or $_.User -eq $session.User)
        } | Select-Object -First 1
        if ($same) { "# '$($session.Name)' is already in the config as 'Host $($same.Host)'."; continue }
        if ($known.Host -contains $alias) { "# '$($session.Name)': 'Host $alias' is already used for another server; pick another name." }
        "# PuTTY session '$($session.Name)'"
        "Host $alias"
        "    HostName $($session.Host)"
        if ($session.User) { "    User $($session.User)" }
        if ($port -ne 22) { "    Port $port" }
        if ($session.KeyFile) {
            # The converted key's suggested name has no spaces, so the line
            # needs no quotes; any other path with spaces is quoted.
            $keyName = [IO.Path]::GetFileNameWithoutExtension($session.KeyFile) -replace '\s+', '-'
            if ($session.KeyFile -like '*.ppk') {
                "    IdentityFile ~/.ssh/$keyName"
                # Windows puttygen.exe has no command-line conversion (it
                # shows "PuTTYgen command line error"), so the steps are its menus.
                "# $($session.KeyFile) is a PuTTY key, which OpenSSH can't read. Convert it first:"
                "#   PuTTYgen: File > Load private key, then Conversions > Export OpenSSH key,"
                "#   saved as $(Join-Path $HOME ".ssh\$keyName")"
            }
            else {
                $keyPath = $session.KeyFile.Replace('\', '/')
                if ($keyPath -match '\s') { $keyPath = '"' + $keyPath + '"' }
                "    IdentityFile $keyPath"
            }
        }
    }
}

# --- 2.8 Git ----------------------------------------------------------------
# Each passes extra arguments through: gd --staged, glog -50, gpu -u origin x.
function gs { git status -sb @args }
function ga { git add @args }
function gd { git diff @args }
function gb { git branch @args }
function gsw { git switch @args }
function glog { git log --oneline --graph --decorate -20 @args }
function gpl { git pull @args }
function gpu { git push @args }

# --- 2.9 Tab completion -----------------------------------------------------
. (Join-Path $PSScriptRoot 'profile-completion.ps1')

# --- 2.10 Default parameter values -----------------------------------------
# Like default flags baked into an alias, but for every call of the cmdlet.
$PSDefaultParameterValues['Export-Csv:NoTypeInformation'] = $true

# --- 2.11 Prompt (PS1) -----------------------------------------------------
# (venv) user@host ~\path (branch) 12s 1 job [1] >   with "#" when elevated
# and red text after a failure. Ideas borrowed from Starship's python,
# directory, git_branch, cmd_duration, jobs, and status modules, without
# starting a process on each prompt.
# Show only the last N folders of a long path (Starship's truncation_length);
# 0 shows the whole path. Set it in profile.d\90-local.ps1, for example 3.
$global:ProfilePromptPathDepth = 0
# The prompt's look: classic, framework (two lines, like a bash or zsh prompt),
# minimal or off (PowerShell's own). promptstyle shows each one.
$global:ProfilePromptStyle = 'classic'
# The prompt shows the virtual environment, so a venv's Activate.ps1 must
# not add its own "(venv) " in front as well.
$env:VIRTUAL_ENV_DISABLE_PROMPT = '1'
# Elevation can't change during a session, so check it once rather than on
# every prompt. The tests set it to check both the > and the # prompt.
$global:ProfileIsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
# This is the profile's own prompt. A prompt engine set up in a later file,
# such as Microsoft.PowerShell_profile.ps1, would replace the whole function.
function Get-PromptGitBranch {                         # git branch --show-current, no git process
    # Reads .git\HEAD from this folder or the nearest parent. A .git file
    # (worktree or submodule) points to the real folder with "gitdir:".
    # A detached HEAD shows as its first 7 hex digits.
    param([string]$Path = $PWD.ProviderPath)
    if ($PWD.Provider.Name -ne 'FileSystem' -and -not $PSBoundParameters.ContainsKey('Path')) { return }
    try {
        $dir = $Path
        $gitDir = $null
        while ($dir) {
            $dotGit = [IO.Path]::Combine($dir, '.git')
            if ([IO.Directory]::Exists($dotGit)) { $gitDir = $dotGit; break }
            if ([IO.File]::Exists($dotGit)) {
                if ([IO.File]::ReadAllText($dotGit) -match '(?m)^gitdir:\s*(.+?)\s*$') {
                    $gitDir = $Matches[1]
                    if (-not [IO.Path]::IsPathRooted($gitDir)) { $gitDir = [IO.Path]::Combine($dir, $gitDir) }
                }
                break
            }
            $dir = [IO.Path]::GetDirectoryName($dir)
        }
        if (-not $gitDir) { return }
        $headFile = [IO.Path]::Combine($gitDir, 'HEAD')
        if (-not [IO.File]::Exists($headFile)) { return }
        $head = [IO.File]::ReadAllText($headFile).Trim()
        if ($head -match '^ref:\s*refs/heads/(.+)$') {
            if ($Matches[1] -ne '.invalid') { return $Matches[1] }
            # Git's reftable format keeps HEAD elsewhere and leaves this
            # stand-in, so ask git, only in such a repository. No git, no
            # branch. Running git must not change $LASTEXITCODE for the user.
            $git = Get-Command -Name git -CommandType Application -ErrorAction Ignore | Select-Object -First 1
            if (-not $git) { return }
            $saved = $global:LASTEXITCODE
            try {
                $name = @(& $git -C $Path branch --show-current 2>$null)[0]
                if (-not $name) { $name = @(& $git -C $Path rev-parse --short=7 HEAD 2>$null)[0] }
            }
            finally { $global:LASTEXITCODE = $saved }
            if ($name) { "$name".Trim() }
        }
        elseif ($head -match '^[0-9a-f]{7}') { $Matches[0] }
    }
    catch { return }                                   # an unreadable folder must not break the prompt
}
function Write-ProfilePrompt {                         # draws one prompt style, returns the end of its line
    # Part holds what the prompt shows: Ok, Admin, User, Computer, Path, Venv,
    # Branch, Took, Jobs, Code, Location and Nested. The prompt passes the real
    # values and promptstyle made-up ones, so its samples can't drift. Each
    # later part starts with its own space. An unknown style draws classic.
    param([string]$Style, [hashtable]$Part)
    $failed = -not $Part.Ok
    switch ($Style) {
        'framework' {
            # Two lines, in the layout and 256 colors of a bash and zsh prompt:
            # blue frame, green path, yellow host, cyan user, and red frame
            # and user when elevated, as bash shows root.
            $e = [char]27
            $blue = "$e[38;5;39m"; $green = "$e[38;5;10m"; $yellow = "$e[38;5;220m"; $red = "$e[38;5;9m"; $reset = "$e[0m"
            $frame = if ($Part.Admin) { $red } else { $blue }
            $userColor = if ($Part.Admin) { $red } else { "$e[38;5;51m" }
            $line = $frame + [char]0x250C + ([string][char]0x2500 * 2) + ' '
            if ($Part.Path) { $line += "$green$($Part.Path) " }
            $line += "$yellow@ $($Part.Computer) $userColor($($Part.User))"
            if ($Part.Venv) { $line += " $blue($green$($Part.Venv)$blue)" }
            if ($Part.Branch) { $line += " ${blue}on $yellow$([char]0x2387) $($Part.Branch)" }
            if ($Part.Took) { $line += " $yellow$($Part.Took)" }
            if ($Part.Jobs) { $line += " $blue{0} job{1}" -f $Part.Jobs, $(if ($Part.Jobs -gt 1) { 's' }) }
            Write-Host ($line + $reset) -NoNewline
            # A failure shows in the arrow, as zsh's [rc]: the exit code of a
            # failed program, or ! for a failed command without one.
            $status = if (-not $failed) { '' } elseif ($Part.Code) { "$red[$($Part.Code)]$frame" } else { "$red[!]$frame" }
            return "`n" + $frame + [char]0x2514 + [char]0x2500 + $status + '>' + $reset + ' '
        }
        'minimal' {
            # Path, branch and a failed program's code; the path turns red
            # after a failure.
            $sep = ''
            if ($Part.Path) {
                Write-Host $Part.Path -NoNewline -ForegroundColor $(if ($failed) { 'Red' } else { 'Cyan' })
                $sep = ' '
            }
            if ($Part.Branch) { Write-Host "$sep($($Part.Branch))" -NoNewline -ForegroundColor Magenta; $sep = ' ' }
            if ($failed -and $Part.Code) { Write-Host "$sep[$($Part.Code)]" -NoNewline -ForegroundColor Red; $sep = ' ' }
            return $sep + $(if ($Part.Admin) { '# ' } else { '> ' })
        }
        'off' {
            # PowerShell's own prompt, with a > for each nested prompt.
            return 'PS {0}{1} ' -f $Part.Location, ('>' * ($Part.Nested + 1))
        }
        default {
            if ($Part.Venv) { Write-Host "($($Part.Venv)) " -NoNewline -ForegroundColor DarkGray }
            Write-Host ("{0}@{1}" -f $Part.User, $Part.Computer) -NoNewline -ForegroundColor $(if ($failed) { 'Red' } else { 'Green' })
            if ($Part.Path) { Write-Host " $($Part.Path)" -NoNewline -ForegroundColor Cyan }
            if ($Part.Branch) { Write-Host " ($($Part.Branch))" -NoNewline -ForegroundColor Magenta }
            if ($Part.Took) { Write-Host " $($Part.Took)" -NoNewline -ForegroundColor Yellow }
            if ($Part.Jobs) {
                Write-Host (' {0} job{1}' -f $Part.Jobs, $(if ($Part.Jobs -gt 1) { 's' })) -NoNewline -ForegroundColor Blue
            }
            # A failed native program's exit code. As in Starship, a failed cmdlet
            # after a failed program also shows the program's code: PowerShell keeps
            # $LASTEXITCODE until the next program runs.
            if ($failed -and $Part.Code) { Write-Host " [$($Part.Code)]" -NoNewline -ForegroundColor Red }
            # Fonts with programming ligatures, such as JetBrains Mono, draw pairs
            # like ~> and ## as one symbol, so the ending would look like part of the
            # path. The space keeps it apart. A color change doesn't, in Windows
            # Terminal.
            return ' ' + $(if ($Part.Admin) { '# ' } else { '> ' })
        }
    }
}
function prompt {
    $ok = $?                                           # first line: any command overwrites $?
    $code = $global:LASTEXITCODE
    $isAdmin = $global:ProfileIsAdmin
    $style = "$global:ProfilePromptStyle"
    if ($style -notin 'framework', 'minimal', 'off') { $style = 'classic' }
    $path = $PWD.ProviderPath
    $homePath = $HOME.TrimEnd('\')
    if ($path -eq $HOME) {
        $path = '~'
    }
    elseif ($path.StartsWith($homePath + '\', [StringComparison]::OrdinalIgnoreCase)) {
        $path = '~' + $path.Substring($homePath.Length)
    }
    $depth = $global:ProfilePromptPathDepth -as [int]
    if ($depth -gt 0) {
        # Keep the last $depth folders after the root (~, C:, or \\server\share).
        $root = if ($path.StartsWith('\\')) { ($path -split '\\', 5)[0..3] -join '\' } else { ($path -split '\\')[0] }
        $parts = @($path.Substring($root.Length).Trim('\') -split '\\' | Where-Object { $_ })
        if ($parts.Count -gt $depth) { $path = '...\' + ($parts[-$depth..-1] -join '\') }
    }
    # The Python virtual environment, where Activate.ps1 would have put it.
    $venv = ''
    if ($env:VIRTUAL_ENV) {
        $venv = if ($env:VIRTUAL_ENV_PROMPT) { $env:VIRTUAL_ENV_PROMPT.Trim().Trim('(', ')') } else { Split-Path -Leaf $env:VIRTUAL_ENV }
    }
    # How long the last command took, shown from 2 seconds up.
    $last = Get-History -Count 1
    $text = ''
    if ($last) {
        $took = $last.EndExecutionTime - $last.StartExecutionTime
        if ($took.TotalSeconds -ge 2) {
            $text = if ($took.TotalHours -ge 1) { '{0}h{1}m' -f [int][Math]::Floor($took.TotalHours), $took.Minutes }
                    elseif ($took.TotalMinutes -ge 1) { '{0}m{1}s' -f $took.Minutes, $took.Seconds }
                    else { '{0}s' -f $took.Seconds }
        }
    }
    # Env: and Function: have no path. Jobs: Start-Job, Start-ThreadJob, or "&".
    $tail = Write-ProfilePrompt -Style $style -Part @{
        Ok = $ok; Admin = $isAdmin; User = $env:USERNAME; Computer = $env:COMPUTERNAME; Path = $path
        Venv = $venv; Branch = Get-PromptGitBranch; Took = $text; Jobs = @(Get-Job -State Running).Count; Code = $code
        Location = "$($executionContext.SessionState.Path.CurrentLocation)"; Nested = $NestedPromptLevel
    }
    # The tab highlight: cleared or set here, in the returned string, never
    # in nested prompts. A failure must not break the prompt.
    $alert = try { Update-ProfileTabAlert $ok $last } catch { '' }
    # Windows Terminal: report the folder (OSC 9;9) so Duplicate Tab and new
    # panes open here. Part of the returned string, as Terminal's docs show.
    $cwd = if ($env:WT_SESSION -and $PWD.Provider.Name -eq 'FileSystem') { "$([char]27)]9;9;`"$($PWD.ProviderPath)`"$([char]27)\" } else { '' }
    # PSReadLine redraws the ending in red while a command is unfinished or
    # has a syntax error. Untold, it draws "> " even over "# ". The two-line
    # style also needs it to keep the line above when it redraws the prompt.
    $end = if ($isAdmin -and $style -in 'classic', 'minimal') { '# ' } else { '> ' }
    Set-PSReadLineOption -PromptText $end -ExtraPromptLineCount ([int]($style -eq 'framework'))
    $alert + $cwd + $tail
}
function promptstyle {                                 # promptstyle [NAME]  (the prompt's look)
    param([ValidateSet('classic', 'framework', 'minimal', 'off')][string]$Name)
    if ($Name) {
        $global:ProfilePromptStyle = $Name
        "Prompt style $Name from the next prompt. To keep it, add `$ProfilePromptStyle = '$Name' to profile.d\90-local.ps1."
        return
    }
    $current = "$global:ProfilePromptStyle"
    if ($current -notin 'framework', 'minimal', 'off') { $current = 'classic' }
    $sample = @{ Ok = $true; Admin = $false; User = 'user'; Computer = 'HOST'; Path = '~\src\app'; Venv = ''
        Branch = 'main'; Took = '12s'; Jobs = 0; Code = 0; Location = 'C:\src\app'; Nested = 0 }
    foreach ($style in 'classic', 'framework', 'minimal', 'off') {
        Write-Host ($style + $(if ($style -eq $current) { ' (current)' }))
        Write-Host '  ' -NoNewline
        $tail = Write-ProfilePrompt -Style $style -Part $sample
        Write-Host $tail.Replace("`n", "`n  ")
    }
    Write-Host 'Choose one with: promptstyle NAME'
}

# --- Interactive help ------------------------------------------------------
$global:ProfileHelpWidth = 0
function Show-ProfileHelp {
    [CmdletBinding(PositionalBinding = $false)]
    param(
        [Parameter(Position = 0)]
        [string]$Query,
        [switch]$Plain
    )

    # Parse only on demand. Quote fields containing a pipe. Names are the
    # actual commands, independent of usage syntax and illustrative examples.
    $helpData = @'
Topic|Section|Kind|Names|Usage|Description
menu|Topics|Link|file|filehelp|Files and search: ll, mkcd, grep, ff, du
menu|Topics|Link|sys|syshelp|System: sysinfo, df, uptime, pgrep, psmodules
menu|Topics|Link|net|nethelp|Network and history: ports, ipa, tn, hist
menu|Topics|Link|ssh|sshhelp|SSH: sshcopyid, sshkeys, sshconfig, PuTTY
menu|Topics|Link|git|githelp|Git shortcuts: gs, ga, gd, gsw, glog
menu|Topics|Link|term|termhelp|Keys, Tab completion, prompt, tab color and title
menu|Profile|Command|Edit-Profile|Edit-Profile|Open the profile in your editor
menu|Profile|Note||profile.d\90-local.ps1|Your settings; updates keep this file
menu|Profile|Command|Update-ProfileCompletion|Update-ProfileCompletion|Cache Tab completion for gh, uv, kubectl, ...
menu|Profile|Command|installdeps|installdeps [NAME]|Add suggestions, or CommandNotFound winget hints
menu|Profile|Variable||$ProfileVersion|Installed revision
menu|Profile|Variable||$ProfileLoadMs|How long the profile took to load
menu|Profile|Variable||$ProfileSource|The file that was loaded
menu|Profile|Variable||$ProfileCdList|List files automatically after changing folders
menu|Profile|Variable||$ProfilePromptPathDepth|Number of path components shown in the prompt
menu|Profile|Variable||$ProfilePromptStyle|Prompt style: classic, framework, minimal, off
menu|Profile|Variable||$ProfileCompletionTools|Tools whose Tab completion is cached
menu|Profile|Variable||$ProfileHelpWidth|Help width in columns; 0 uses the window width
menu|Usage|Usage||h|Show this menu (also aliashelp)
menu|Usage|Usage||h TOPIC|Open a topic
menu|Usage|Usage||h WORD|Search all topics and profile settings
menu|Usage|Usage||h -Plain|Omit colors, including when saving to a file
menu|Examples|Example||h git|Open Git shortcuts
menu|Examples|Example||h grep|Find entries containing grep
menu|Examples|Example||h color|List tab colors and full looks, such as quake
menu|Examples|Example||h title|Name a tab, and combine the name with a color
menu|Examples|Example||h '$Profile'|Find profile variables
menu|Examples|Example||"h | grep git"|Filter this menu
menu|Examples|Example||"nethelp | grep ssh"|Filter network help for SSH
file|Folders|Command|ll|ll|List everything, including hidden files
file|Folders|Command|cd|cd DIR|Change folder and list it at the prompt
file|Folders|Command|..|..|Go up one folder and list it
file|Folders|Command|...|...|Go up two folders and list the result
file|Folders|Command|mkcd,mcd|mkcd / mcd DIR|Create a folder and enter it
file|Folders|Command|open|"open [PATH|URL]"|Open a path or URL, defaulting to this folder
file|Files|Command|touch|touch FILE...|Create files or update modification times
file|Files|Command|rm|rm [-r] [-f] PATH...|Remove files or folders, -r recurses
file|Files|Note||Nonempty folders|Plain rm asks before removing their contents
file|Files|Command|head|head [-n N] FILE|First N lines of a file or pipeline (10)
file|Files|Command|tail|tail [-n N] [-f] FILE|Last N lines (10), -f follows a file
file|Files|Command|wc|wc FILE...|Count lines, words and characters
file|Files|Command|np|np FILE|Edit in Notepad
file|Files|Command|lt|lt|List by modification time, newest first
file|Files|Command|du|du [DIR]|List sizes in MB, largest first
file|Search|Command|grep|grep PATTERN FILE...|Regex search in files or piped text
file|Search|Note||grep -r / -s / -v|Recurse / match case / invert the match
file|Search|Note||Letter case|grep ignores case unless you add -s
file|Search|Command|ff|ff NAME [DIR]|Find files recursively by part of a name
file|Search|Command|which|which NAME|Show how PowerShell resolves a command
file|Examples|Example||grep -r TODO .|Search this tree for TODO
file|Examples|Example||"Get-Service | grep sql"|Filter formatted service listings
file|Examples|Example||tail -f app.log|Follow a growing log
sys|System|Command|df|df|Show free and used space on volumes
sys|System|Command|sysinfo|"sysinfo [-Tools]"|Windows build, uptime, restart, hardware, shell
sys|System|Note||sysinfo -Tools|Also Python, Git, Node.js, .NET, gh and winget
sys|System|Note||(sysinfo).Build|One value, for scripts
sys|System|Command|uptime|uptime|Show boot time and time since boot
sys|System|Command|admin|admin|Request an elevated terminal here
sys|System|Command|psdefault|"psdefault [5|7]"|Show or choose which version powershell starts
sys|Processes|Command|pgrep|pgrep NAME|List processes by part of a name
sys|Processes|Command|pkill|pkill NAME|Stop by name or wildcard, asking each time
sys|Environment|Command|env|env|List environment variables by name
sys|Environment|Command|path|"path [-Machine|-User]"|PATH entries: Machine, User or Session; missing
sys|Environment|Command|export|export NAME=value|Set a variable in this process environment
sys|Modules|Command|psmodules|"psmodules [NAME] [-All]"|Installed modules for PowerShell 7 and 5.1
sys|Modules|Note||psmodules az*|Only names starting with az
sys|Modules|Note||psmodules -All|Every version, not just the newest
sys|Modules|Note||psmodules -BuiltIn|Also the modules Windows and PowerShell include
sys|Modules|Note||RunsIn|7, 5.1, or both; (compat) loads via 5.1
net|Network|Command|ports|ports|List listening TCP ports and owning processes
net|Network|Command|ipa|ipa|List preferred IP addresses and prefixes
net|Network|Command|tn|tn HOST [PORT]|Test TCP using SSH config or default port 22
net|Network|Command|flushdns|flushdns|Clear the DNS cache as administrator
net|Network|Command|Get-SshConfigHost|Get-SshConfigHost|Read SSH host aliases and connection details
net|History|Command|hist|hist [TEXT]|Last 30 saved lines or hits across sessions
net|History|Builtin|history|history|Show session history (-Count 5 for last five)
net|History|Builtin|r|r N|Run session history entry N again
net|Examples|Example||tn 10.0.0.5 443|Test TCP port 443
net|Examples|Example||hist ssh|Find saved commands containing ssh
ssh|Keys|Command|sshcopyid,ssh-copy-id|"sshcopyid [user@]HOST ..."|Copy your key to Linux hosts and check a login
ssh|Keys|Note||sshcopyid admin@web01|Asks which key, then ssh asks for the password
ssh|Keys|Note||sshcopyid -Key id_ed25519|Copy that key without asking
ssh|Keys|Note||sshcopyid -Port 2222 HOST|Connect on another port
ssh|Keys|Note||ssh-copy-id|The same command, by its Linux name
ssh|Keys|Note||Linux and Unix servers|Needs sh on the server; not for Windows servers
ssh|Keys|Command|sshkeys|sshkeys|List your keys: type, comment, fingerprint
ssh|SSH config|Command|sshconfig|"sshconfig [-Check|-Fix]"|Edit ~/.ssh/config after checking it
ssh|SSH config|Note||sshconfig -Check|Permissions and syntax only; run after saving
ssh|SSH config|Note||sshconfig -Fix|Only you, SYSTEM and Administrators can change it
ssh|SSH config|Note||Name for ~/.ssh/config|After a working login, add a Host entry
ssh|SSH config|Note||ssh web01|Then connects with that user and key
ssh|SSH config|Note||Existing entries|Reported with the line to add; never changed
ssh|SSH config|Note||config.bak-DATE|Backup made before each change
ssh|SSH config|Note||sshcopyid -NoConfig HOST|Copy the key only; leave the config alone
ssh|PuTTY|Command|puttysessions|"puttysessions [-Config]"|PuTTY saved sessions: host, port, user, key
ssh|PuTTY|Note||puttysessions -Config|Host entries to add to ~/.ssh/config yourself
ssh|PuTTY|Note||.ppk keys|Convert with puttygen before OpenSSH can use them
ssh|Tab completion|Completion||ssh, scp, sftp|SSH config aliases without spaces
ssh|Tab completion|Completion||sshcopyid HOST, -Key|Hosts from SSH config, and key names
git|Status|Command|gs|gs|git status -sb
git|Status|Command|gd|gd|git diff
git|Status|Command|glog|glog|Last 20 commits as a decorated one-line graph
git|Changes and branches|Command|ga|ga|git add
git|Changes and branches|Command|gb|gb|git branch
git|Changes and branches|Command|gsw|gsw|git switch
git|Changes and branches|Command|gpl|gpl|git pull
git|Changes and branches|Command|gpu|gpu|git push
git|Changes and branches|Note||gl, gp, gc|PowerShell aliases, not Git shortcuts
git|Examples|Example||gsw -c feature/x|Create and switch to a branch
git|Examples|Example||gd --staged|Show staged changes
term|Keys|Key||Prefix then Up / Down|Recall lines starting with that prefix
term|Keys|Key||Ctrl+R / Ctrl+S|Search history backward / forward
term|Keys|Key||Tab|Complete prefix; repeat Tab for choices
term|Keys|Key||Ctrl+Spacebar|Open the selectable completion menu
term|Keys|Key||Right / End|Accept a history suggestion
term|Keys|Key||Ctrl+A / Ctrl+E|Move to start / end of line
term|Keys|Key||Ctrl+K / Ctrl+U|Delete to end / start of line
term|Keys|Key||Ctrl+W / Alt+D|Delete previous / next word
term|Keys|Key||Alt+B / Alt+F|Move back / forward one word
term|Keys|Key||Ctrl+Y|Paste the last deleted text
term|Keys|Key||Ctrl+L|Clear the screen
term|Keys|Key||Ctrl+D|Exit on an empty line
term|Keys|Key||Ctrl+Alt+?|List key bindings
term|Tab completion|Completion||tn, Test-NetConnection|SSH aliases for -ComputerName
term|Tab completion|Completion||Enter-PSSession|SSH aliases for -HostName
term|Tab completion|Completion||New-PSSession|SSH aliases for -HostName
term|Tab completion|Completion||Invoke-Command|SSH aliases for -HostName
term|Tab completion|Completion||git switch, gsw|Local and remote branches, no remote prefix
term|Tab completion|Completion||gpu, gpl, gb, gd, glog|Git completions depend on the subcommand
term|Tab completion|Completion||pkill, pgrep|Running process names
term|Tab completion|Completion||wsl|Installed WSL distributions
term|Tab completion|Completion||pip, pip3|Python package manager completions
term|Tab completion|Completion||winget, dotnet|Use the installed tool for suggestions
term|Tab completion|Completion||gh, kubectl, helm, docker|Requires an installed tool and cached script
term|Tab completion|Completion||starship, uv, rustup|Requires an installed tool and cached script
term|Tab completion|Note||Update-ProfileCompletion|Refresh configured tools, then reopen the shell
term|Prompt|Command|promptstyle|promptstyle [NAME]|Show the prompt styles, or use one now
term|Prompt|Note||promptstyle classic|The default, with the parts listed below
term|Prompt|Note||promptstyle framework|Two lines, like a bash or zsh prompt
term|Prompt|Note||promptstyle minimal|Path, branch and failure only
term|Prompt|Note||promptstyle off|PowerShell's own prompt, PS C:\path>
term|Prompt|Note||$ProfilePromptStyle|Keep a style: set it in 90-local.ps1
term|Prompt|Prompt||Red user@HOST|Previous command failed
term|Prompt|Prompt||(.venv)|Active Python virtual environment
term|Prompt|Prompt||(main)|Current Git branch
term|Prompt|Prompt||12s|Duration for commands taking at least 2 seconds
term|Prompt|Prompt||1 job|Running background job count
term|Prompt|Prompt||[1]|Exit code after a failure
term|Prompt|Prompt||#|Elevated session
term|Windows Terminal tab|Command|color|"color [NAME|reset]"|Color this tab or pane, or list the choices
term|Windows Terminal tab|Note||red, orange, green, blue|Color only the tab
term|Windows Terminal tab|Note||purple, teal, gray|Color only the tab
term|Windows Terminal tab|Note||quake, matrix, amber, c64|Color the tab and the whole pane
term|Windows Terminal tab|Note||color 1565C0|Use an exact hex color for the tab
term|Windows Terminal tab|Note||color reset|Restore the Terminal profile's colors
term|Windows Terminal tab|Command|tabglow|"tabglow [off]"|Highlight this tab until the next command ends
term|Windows Terminal tab|Note||tabglow off|Clear the highlight now
term|Windows Terminal tab|Note||$ProfileTabAlertSeconds|Highlight after commands this long; 0 is off
term|Windows Terminal tab|Note||$ProfileTabAlertOnFailure|Only after failed commands
term|Windows Terminal tab|Note||$ProfileTabAlertOnInput|While sshcopyid asks for a config name
term|Windows Terminal tab|Note||$ProfileTabAlertBell|Also ring the bell
term|Windows Terminal tab|Command|title|"title [TEXT|reset]"|Name this tab; alone, it asks for the name
term|Windows Terminal tab|Note||title|Ask for a name; any characters work
term|Windows Terminal tab|Note||title web01 patching|Spaces work without quotes
term|Windows Terminal tab|Note||title 'R&D; phase 2'|Inline, quote text with ; & # ( ) $ or quotes
term|Windows Terminal tab|Note||title web01; color red|; ends the title and starts the next command
term|Windows Terminal tab|Note||title reset; color reset|Restore the first title and the colors
term|Windows Terminal tab|Note||Rename Tab, Ctrl+Shift+R|Terminal's renamer; its name overrides title
term|Windows Terminal tab|Note||Write-Progress|Progress bars also show on the tab and taskbar
'@
    $rows = $helpData | ConvertFrom-Csv -Delimiter '|'
    $topics = @{}
    foreach ($link in $rows) {
        if ($link.Kind -eq 'Link') {
            $topics[$link.Usage] = $link.Names
            $topics[$link.Names] = $link.Names
        }
    }
    $invoked = $MyInvocation.InvocationName
    if ($topics.ContainsKey($invoked)) {
        if ($PSBoundParameters.ContainsKey('Query')) { throw "$invoked accepts -Plain only. Use h WORD to search." }
        $Query = $invoked
    }
    $topic = if (!$Query) { 'menu' } else { $topics[$Query] }

    $resolveHelpWidth = {
        param($Setting, $ReadWidth)
        $columns = 0
        if ("$Setting" -match '^[0-9]+$' -and [int]::TryParse("$Setting", [ref]$columns) -and $columns -gt 0) {
            return [Math]::Max(20, $columns)
        }
        try {
            $value = & $ReadWidth
            if ("$value" -match '^[0-9]+$' -and [int]::TryParse("$value", [ref]$columns) -and $columns -gt 0) {
                return [Math]::Max(20, $columns)
            }
        }
        catch { return 60 }
        return 60
    }
    $width = [Math]::Min(80, (& $resolveHelpWidth $ProfileHelpWidth { $Host.UI.RawUI.WindowSize.Width }))
    $wrap = {
        param([string]$Text, [string]$Indent = '')
        $room = $width - $Indent.Length
        while ($Text.Length -gt $room) {
            $cut = $Text.LastIndexOf(' ', $room)
            if ($cut -le 0) { $cut = $room }
            $Indent + $Text.Substring(0, $cut)
            $Text = $Text.Substring($cut).TrimStart()
        }
        $Indent + $Text
    }

    # Retain declaration order, moving exact names and their groups first.
    $groups = [ordered]@{}
    foreach ($row in $rows) {
        $exact = $false
        if ($topic) {
            if ($row.Topic -ne $topic) { continue }
        }
        else {
            if ($row.Topic -eq 'menu' -and $row.Section -ne 'Profile') { continue }
            $found = $false
            foreach ($field in $row.Names, $row.Usage, $row.Description) {
                if ($field.Contains($Query, [StringComparison]::OrdinalIgnoreCase)) { $found = $true; break }
            }
            if (!$found) { continue }
            $exact = $Query -in ($row.Names -split ',')
        }
        $heading = if ($topic -or $row.Topic -eq 'menu') { $row.Section } else { "$($row.Topic)help / $($row.Section)" }
        if (!$groups.Contains($heading)) { $groups[$heading] = @{ Exact = @(); Other = @() } }
        if ($exact) { $groups[$heading].Exact += $row }
        else { $groups[$heading].Other += $row }
    }
    if (!$groups.psbase.Count) {
        $safe = $Query -creplace '[\x00-\x1f\x7f-\x9f]', { '\u{0:X4}' -f [int][char]$_.Value }
        & $wrap "No help for `"$safe`". Type h for the topics."
        return
    }

    $accent = $reset = ''
    if (!$Plain -and $MyInvocation.PipelinePosition -eq $MyInvocation.PipelineLength -and
        $Host.UI.SupportsVirtualTerminal -and $PSStyle.OutputRendering -ne 'PlainText') {
        $accent = $PSStyle.Foreground.Cyan
        $reset = $PSStyle.Reset
    }
    $wide = $width -eq 80
    $bar = [char]0x2502
    $rule = [string][char]0x2500
    if ($topic -eq 'menu') {
        $title = 'POWERSHELL PROFILE HELP'
        if ($wide) {
            $accent + [char]0x2554 + ([string][char]0x2550 * 78) + [char]0x2557 + $reset
            $accent + [char]0x2551 + $title.PadLeft(50).PadRight(78) + [char]0x2551 + $reset
            $accent + [char]0x255A + ([string][char]0x2550 * 78) + [char]0x255D + $reset
        }
        else { & $wrap $title }
        ''
    }
    $first = $true
    foreach ($promoted in $true, $false) {
        foreach ($heading in $groups.psbase.Keys) {
            $group = $groups[$heading]
            if ([bool]$group.Exact.Count -ne $promoted) { continue }
            if (!$first) { '' }
            $first = $false
            if ($wide) {
                $accent + [char]0x250C + $rule + " $heading " + ($rule * (75 - $heading.Length)) + [char]0x2510 + $reset
            }
            else { foreach ($line in (& $wrap $heading)) { $accent + $line + $reset } }
            foreach ($row in ($group.Exact + $group.Other)) {
                if ($wide) { "$bar {0,-26} {1,-49} $bar" -f $row.Usage, $row.Description }
                elseif ($row.Usage.Length + 2 + $row.Description.Length -le $width) {
                    "$($row.Usage)  $($row.Description)"
                }
                else {
                    & $wrap $row.Usage
                    & $wrap $row.Description '  '
                }
            }
            if ($wide) { $accent + [char]0x2514 + ($rule * 78) + [char]0x2518 + $reset }
        }
    }
}
Set-Alias -Name h -Value Show-ProfileHelp
Set-Alias -Name aliashelp -Value Show-ProfileHelp
Set-Alias -Name filehelp -Value Show-ProfileHelp
Set-Alias -Name syshelp -Value Show-ProfileHelp
Set-Alias -Name nethelp -Value Show-ProfileHelp
Set-Alias -Name sshhelp -Value Show-ProfileHelp
Set-Alias -Name githelp -Value Show-ProfileHelp
Set-Alias -Name termhelp -Value Show-ProfileHelp

# --- 2.12 profile.d snippets (like ~/.bashrc.d/*.sh) ---------------------------
# Every *.ps1 beside this file in profile.d\ is dot-sourced in name order.
# Put machine-specific or private settings there (for example 90-local.ps1)
# and keep them out of version control; see profile.d\90-local.ps1.example.
# The Extension check matters: on Windows, -Filter *.ps1 also matches
# *.ps1xml and similar longer extensions.
$__profileDir = Join-Path $PSScriptRoot 'profile.d'
if (Test-Path -LiteralPath $__profileDir) {
    foreach ($__profileSnippet in Get-ChildItem -LiteralPath $__profileDir -File -Filter *.ps1 | Where-Object Extension -eq '.ps1' | Sort-Object Name) {
        try { . $__profileSnippet.FullName }
        catch {
            if (Get-Variable -Name ProfileFailFast -ValueOnly -ErrorAction SilentlyContinue) {
                # The cleanup below won't run. A load that failed has no load time.
                $global:ProfileLoadMs = $null
                Remove-Variable -Name __profile* -ErrorAction SilentlyContinue
                throw
            }
            # Continue, because a caller's $WarningPreference = 'Stop' would end the load here.
            Write-Warning ("Could not load profile.d/{0}: {1}" -f $__profileSnippet.Name, $_.Exception.Message) -WarningAction Continue
        }
    }
}

# Local snippets may add completion tools. Load only cache entries for tools
# configured in this session, after those snippets have run.
$__profileCache = Get-ProfileCompletionCache
if (Test-Path -LiteralPath $__profileCache) {
    foreach ($__profileSnippet in Get-ChildItem -LiteralPath $__profileCache -File -Filter *.ps1 | Where-Object Extension -eq '.ps1') {
        $__profileTool = [IO.Path]::GetFileNameWithoutExtension($__profileSnippet.Name)
        if ($ProfileCompletionTools.Contains($__profileTool)) {
            Register-ProfileCachedCompletion -Path $__profileSnippet.FullName
        }
    }
}

# --- Cleanup ----------------------------------------------------------------
# Keep the load time for "Startup time" checks; drop the helpers.
$global:ProfileLoadMs = $__profileTimer.ElapsedMilliseconds
Remove-Variable -Name __profileTimer, __profileBin, __profilePsrl, __profilePsrlOptions, __profileDir, __profileSnippet, __profileTool, __profileHostCompleter, __profileCache -ErrorAction SilentlyContinue
