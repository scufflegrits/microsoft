<#
.SYNOPSIS
    Annotated PowerShell profile: the Windows equivalent of ~/.profile + ~/.bashrc.

.DESCRIPTION
    Master copy for powershell-profile-guide.md. Deploy it as the
    CurrentUserAllHosts profile, so it loads in every host (console,
    Windows Terminal, VS Code) for the current user:

        PowerShell 7    Documents\PowerShell\profile.ps1
        PowerShell 5.1  Documents\WindowsPowerShell\profile.ps1  (small
                        loader that dot-sources the PowerShell 7 file; see
                        the guide, section "One profile for 5.1 and 7")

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

    Works in Windows PowerShell 5.1 and PowerShell 7. Keep this file pure
    ASCII: 5.1 reads a script without a byte order mark as the system ANSI
    code page, so non-ASCII characters can be garbled.

.NOTES
    Version and history: see powershell-profile-guide-CHANGELOG.md.
    Quick reference: powershell-profile-cheat-sheet.md. Credits: README.md.
#>

# The profile is dot-sourced into the global scope, exactly like
# "source ~/.bashrc": every variable created here stays in the session.
# Helper variables below use a $__profile prefix and are removed at the end.
$__profileTimer = [System.Diagnostics.Stopwatch]::StartNew()

# The file actually running. In 5.1 this is the PowerShell 7 file reached
# through the loader, not $PROFILE.CurrentUserAllHosts. Kept for Edit-Profile.
$global:ProfileSource = $PSCommandPath

# This file's revision, the same as the guide's front matter. Install-Profile.ps1
# compares it with the repository copy.
$global:ProfileVersion = 'r1.4.0'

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
# loaded PSReadLine means "interactive". Checked on PowerShell 7.7 and 5.1.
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
}
Set-PSReadLineOption @__profilePsrlOptions
# PSReadLine 2.0.0 (shipped with 5.1) copies PowerShell's own
# $MaximumHistoryCount (default 4096) over its option at the first prompt,
# so set both.
$MaximumHistoryCount = 10000

# History-based prediction (grey inline suggestion) needs PSReadLine 2.1+;
# 5.1's 2.0.0 has no such parameter. It also throws when the console has no
# virtual terminal support, so failure is ignored.
if ($__profilePsrl -ge [version]'2.1.0') {
    try { Set-PSReadLineOption -PredictionSource History }
    catch { Write-Verbose "History prediction not available: $_" }
}

# Up/Down search history for lines that start with what is already typed,
# like "history-search-backward" in ~/.inputrc.
Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward
Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward
# Tab cycles through a menu of completions instead of completing in place.
Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete

# A line typed with a leading space stays out of the history FILE, like
# bash's HISTCONTROL=ignorespace: a quick way to keep a one-off secret off
# disk. PSReadLine 2.2+ keeps it for Up-arrow in this session (MemoryOnly)
# and still applies its built-in filter for lines that look like secrets.
# 2.0.0 (5.1) only understands true/false, so there it is dropped entirely.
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

# Windows PowerShell 5.1 aliases curl and wget to Invoke-WebRequest, which
# hides curl.exe (shipped with Windows). PowerShell 7 removed these aliases.
if ($PSVersionTable.PSVersion.Major -lt 6) {
    Remove-Item -Path Alias:curl, Alias:wget -ErrorAction SilentlyContinue
}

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
# path is still an error. The built-in rm alias would win over a function, so
# it is removed first; del, ri, erase, rd, and rmdir stay Remove-Item.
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
        [string[]]$Exclude
    )
    process {
        $splat = @{}
        foreach ($key in $PSBoundParameters.Keys) { $splat[$key] = $PSBoundParameters[$key] }
        if ($splat.ContainsKey('rf')) {
            if ($rf) { $splat['Recurse'] = $true; $splat['Force'] = $true }
            $splat.Remove('rf')
        }
        Remove-Item @splat
    }
}
function Edit-Profile {                                # $EDITOR ~/.bashrc
    $editor = $env:EDITOR
    if ([string]::IsNullOrWhiteSpace($editor)) { $editor = 'notepad' }
    if ([IO.File]::Exists($editor)) {
        # A full executable path alone can contain spaces even without quotes.
        & $editor $ProfileSource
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
    & ($parts[0].Content) @editorArgs $ProfileSource
}
# No "reload" function: dot-sourcing inside a function loads into that
# function's scope, which is discarded. Reload by typing:  . $PROFILE.CurrentUserAllHosts

# Names in 2.5-2.8 were checked against the built-in aliases of 5.1 and 7.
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
    if ($Target -match '^[a-z][a-z0-9+.-]*://') { Start-Process -FilePath $Target }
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
    $env:PATH -split ';' | Where-Object { $_ } | ForEach-Object {
        [pscustomobject]@{ Exists = (Test-Path -LiteralPath $_); Path = $_ }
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
    param([Parameter(Mandatory)][string]$ComputerName, [int]$Port)
    $entry = Get-SshConfigHost | Where-Object Host -eq $ComputerName | Select-Object -First 1
    if ($entry -and $entry.HostName) { $ComputerName = $entry.HostName }
    if (-not $Port) { $Port = if ($entry -and $entry.Port) { [int]$entry.Port } else { 22 } }
    Test-NetConnection -ComputerName $ComputerName -Port $Port
}
function flushdns {                                    # needs admin
    Clear-DnsClientCache -ErrorAction Stop
    'DNS client cache cleared.'
}
function hist {                                        # history | grep TEXT  (all sessions)
    # Searches PSReadLine's saved history file, not just this session's
    # Get-History. Plain text match; the last 30 hits, oldest first; hist
    # lines themselves are left out. 5.1 and 7 share the file
    # (ConsoleHost_history.txt), so both editions' commands are found.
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
# Key: 'Cmdlet:Parameter'. 5.1 defaults differ from 7: Export-Csv writes a
# #TYPE line and Out-File writes UTF-16 unless told otherwise.
$PSDefaultParameterValues['Export-Csv:NoTypeInformation'] = $true
if ($PSVersionTable.PSVersion.Major -lt 6) {
    $PSDefaultParameterValues['Out-File:Encoding'] = 'utf8'
}

# --- 2.11 Prompt (PS1) -----------------------------------------------------
# (venv) user@host ~\path (branch) 12s 1 job [1]>   with "#" when elevated
# and red text after a failure. Ideas borrowed from Starship's python,
# directory, git_branch, cmd_duration, jobs, and status modules, without
# starting a process on each prompt.
# Show only the last N folders of a long path (Starship's truncation_length);
# 0 shows the whole path. Set it in profile.d\90-local.ps1, for example 3.
$global:ProfilePromptPathDepth = 0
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
        if ($head -match '^ref:\s*refs/heads/(.+)$') { $Matches[1] }
        elseif ($head -match '^[0-9a-f]{7}') { $Matches[0] }
    }
    catch { return }                                   # an unreadable folder must not break the prompt
}
function prompt {
    $ok = $?                                           # first line: any command overwrites $?
    $code = $global:LASTEXITCODE
    $isAdmin = $global:ProfileIsAdmin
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
    $color = if ($ok) { 'Green' } else { 'Red' }
    # The Python virtual environment, where Activate.ps1 would have put it.
    if ($env:VIRTUAL_ENV) {
        $venv = if ($env:VIRTUAL_ENV_PROMPT) { $env:VIRTUAL_ENV_PROMPT.Trim().Trim('(', ')') } else { Split-Path -Leaf $env:VIRTUAL_ENV }
        Write-Host "($venv) " -NoNewline -ForegroundColor DarkGray
    }
    Write-Host ("{0}@{1} " -f $env:USERNAME, $env:COMPUTERNAME) -NoNewline -ForegroundColor $color
    Write-Host $path -NoNewline -ForegroundColor Cyan
    $tail = $path                                      # the last text shown, checked before the final > or #
    $branch = Get-PromptGitBranch
    if ($branch) { Write-Host " ($branch)" -NoNewline -ForegroundColor Magenta; $tail = ')' }
    # How long the last command took, shown from 2 seconds up.
    $last = Get-History -Count 1
    if ($last) {
        $took = $last.EndExecutionTime - $last.StartExecutionTime
        if ($took.TotalSeconds -ge 2) {
            $text = if ($took.TotalHours -ge 1) { '{0}h{1}m' -f [int][Math]::Floor($took.TotalHours), $took.Minutes }
                    elseif ($took.TotalMinutes -ge 1) { '{0}m{1}s' -f $took.Minutes, $took.Seconds }
                    else { '{0}s' -f $took.Seconds }
            Write-Host " $text" -NoNewline -ForegroundColor Yellow
            $tail = $text
        }
    }
    # Background jobs still running (Start-Job, Start-ThreadJob, or "&").
    $running = @(Get-Job -State Running).Count
    if ($running) {
        $tail = ' {0} job{1}' -f $running, $(if ($running -gt 1) { 's' })
        Write-Host $tail -NoNewline -ForegroundColor Blue
    }
    # A failed native program's exit code. As in Starship, a failed cmdlet
    # after a failed program also shows the program's code: PowerShell keeps
    # $LASTEXITCODE until the next program runs.
    if (-not $ok -and $code) { Write-Host " [$code]" -NoNewline -ForegroundColor Red; $tail = ']' }
    # Windows Terminal: report the folder (OSC 9;9) so Duplicate Tab and new
    # panes open here. Part of the returned string, as Terminal's docs show.
    $cwd = if ($env:WT_SESSION -and $PWD.Provider.Name -eq 'FileSystem') { "$([char]27)]9;9;`"$($PWD.ProviderPath)`"$([char]27)\" } else { '' }
    # Fonts with programming ligatures, such as JetBrains Mono, draw pairs
    # like ~> -> => as one arrow, so "~>" in the home folder looks like part
    # of the path. Keep a space inside those pairs; other prompts look the
    # same. In Windows Terminal a color change doesn't stop a ligature.
    $end = if ($isAdmin) { '#' } else { '>' }
    $gap = if (($end -eq '>' -and $tail -match '[~=+$:-]$') -or ($end -eq '#' -and $tail -match '\]$')) { ' ' } else { '' }
    $cwd + $gap + $end + ' '
}

# --- 2.12 profile.d snippets (like ~/.bashrc.d/*.sh) ---------------------------
# Every *.ps1 beside this file in profile.d\ is dot-sourced in name order.
# Put machine-specific or private settings there (for example 90-local.ps1)
# and keep them out of version control; see profile.d\90-local.ps1.example.
# The Extension check matters: on Windows, -Filter *.ps1 also matches
# *.ps1xml and similar longer extensions.
# $PSScriptRoot is this file's folder, so 5.1 (through the loader) shares it.
$__profileDir = Join-Path $PSScriptRoot 'profile.d'
if (Test-Path -LiteralPath $__profileDir) {
    foreach ($__profileSnippet in Get-ChildItem -LiteralPath $__profileDir -Filter *.ps1 | Where-Object Extension -eq '.ps1' | Sort-Object Name) {
        try { . $__profileSnippet.FullName }
        catch {
            if (Get-Variable -Name ProfileFailFast -ValueOnly -ErrorAction SilentlyContinue) { throw }
            Write-Warning ("Could not load profile.d/{0}: {1}" -f $__profileSnippet.Name, $_.Exception.Message)
        }
    }
}

# Local snippets may add completion tools. Load only cache entries for tools
# configured in this session, after those snippets have run.
$__profileCache = Get-ProfileCompletionCache
if (Test-Path -LiteralPath $__profileCache) {
    foreach ($__profileSnippet in Get-ChildItem -LiteralPath $__profileCache -Filter *.ps1 | Where-Object Extension -eq '.ps1') {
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
