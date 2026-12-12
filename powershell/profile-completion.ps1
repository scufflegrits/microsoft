<#
.SYNOPSIS
    Adds Tab completion to interactive PowerShell 7 and Windows PowerShell 5.1 sessions.

.DESCRIPTION
    The shared profile.ps1 dot-sources this file from the same directory.
    At startup it registers the completers below and scans the cache directory
    for generated scripts. The first Tab for a cached tool loads that tool's
    script. Later Tabs use the completer it registered.

    Run Update-ProfileCompletion after installing or upgrading a tool in
    $ProfileCompletionTools, then open a new shell to use the refreshed cache.
    Get-ProfileCompletionCache shows where the generated scripts live.
    To add your own tool, put its generator command in profile.d\90-local.ps1
    using the example in section 4. A refresh replaces the generated files.
#>

# --- 1. SSH host names from the user's OpenSSH configuration ----------------
function Get-SshConfigHost {
    # Hosts from an OpenSSH client config, following Include lines, as
    # objects: Host, HostName, Port, User. Patterns (*, ?, !) are skipped.
    # For each host the first value seen wins, as in ssh itself.
    param([string]$Path = (Join-Path $HOME '.ssh\config'), [int]$Depth = 0)
    if ($Depth -gt 5 -or -not (Test-Path -LiteralPath $Path)) { return }
    $sshDir = Join-Path $HOME '.ssh'
    # Expand includes in place so a repeated Host sees fields in file order.
    function Read-ConfigLines {
        param([string]$File, [int]$Level)
        foreach ($line in Get-Content -LiteralPath $File) {
            if ($line -notmatch '^\s*Include(?:\s*=\s*|\s+)(.+?)\s*$') {
                $line
                continue
            }
            if ($Level -ge 5) { continue }
            # Separate unquoted words while keeping spaces and backslashes in quoted paths.
            $patterns = [regex]::Matches($Matches[1], '(?:"[^"]*"|''[^'']*''|[^\s"'']+)+')
            foreach ($token in $patterns) {
                if ($token.Value.StartsWith('#')) { break }
                $pattern = $token.Value -replace '"([^"]*)"|''([^'']*)''', '$1$2'
                if (-not $pattern) { continue }
                if ($pattern.StartsWith('~')) { $pattern = $HOME + $pattern.Substring(1) }
                elseif (-not [IO.Path]::IsPathRooted($pattern)) { $pattern = Join-Path $sshDir $pattern }
                foreach ($part in Get-ChildItem -Path $pattern -File -ErrorAction SilentlyContinue | Sort-Object Name) {
                    Read-ConfigLines $part.FullName ($Level + 1)
                }
            }
        }
    }

    $hostsByName = [ordered]@{}
    $block = @()
    foreach ($line in Read-ConfigLines $Path $Depth) {
        if ($line -notmatch '^\s*(\w+)(?:\s*=\s*|\s+)(.+?)\s*$') { continue }
        $key = $Matches[1]
        $value = $Matches[2]
        switch ($key) {
            'Host' {
                $block = @(foreach ($h in $value -split '\s+') {
                        $h = $h.Trim('"')
                        if ($h.StartsWith('#')) { break }
                        if ($h -and $h -notmatch '[*?!]') {
                            if (-not $hostsByName.Contains($h)) {
                                $hostsByName[$h] = [pscustomobject]@{ Host = $h; HostName = $null; Port = $null; User = $null }
                            }
                            $hostsByName[$h]
                        }
                    })
            }
            'Match' { $block = @() }
            { $_ -in 'HostName', 'Port', 'User' } {
                foreach ($b in $block) { if (-not $b.$key) { $b.$key = $value } }
            }
        }
    }
    $hostsByName.Values
}

function Get-ProfileCompletionLine {
    # The command's text up to the cursor. When the cursor is after a space
    # (empty word), it lies past the end of the command's extent, so a
    # space is added instead of cutting the text.
    param($CommandAst, [int]$CursorPosition)
    $text = $CommandAst.Extent.Text
    $length = $CursorPosition - $CommandAst.Extent.StartOffset
    if ($length -le $text.Length) { $text.Substring(0, [Math]::Max(0, $length)) } else { $text + ' ' }
}

$__profileHostCompleter = {
    # Works both as a native completer (3 arguments) and a parameter
    # completer (5 arguments): the word being completed is found either way.
    if ($args.Count -ge 5) { $word = "$($args[2])"; $command = "$($args[0])" }
    else { $word = "$($args[0])"; $command = $args[1].GetCommandName() }
    if ($word -like '-*') { return }
    if ($args.Count -lt 5) {
        # After an ssh option that takes a value (-i key, -p port...), leave
        # completion to PowerShell. -J (jump host) does want host names.
        $line = Get-ProfileCompletionLine $args[1] $args[2]
        $before = $line.Substring(0, $line.Length - $word.Length).TrimEnd()
        if (($before -split '\s+')[-1] -cmatch '^-[BbcDEeFIiLlmOoPpQRSWw]$') { return }
    }
    $user = ''
    if ($word -match '^(.*@)(.*)$') { $user = $Matches[1]; $word = $Matches[2] }
    if ($word -match '[:\\/]') { return }
    $suffix = if ($command -eq 'scp') { ':' } else { '' }
    Get-SshConfigHost | ForEach-Object Host | Sort-Object -Unique | Where-Object { $_ -like "$word*" } |
        ForEach-Object { [System.Management.Automation.CompletionResult]::new("$user$_$suffix", $_, 'ParameterValue', $_) }
}
Register-ArgumentCompleter -Native -CommandName ssh, scp, sftp -ScriptBlock $__profileHostCompleter
Register-ArgumentCompleter -CommandName tn, Test-NetConnection -ParameterName ComputerName -ScriptBlock $__profileHostCompleter
Register-ArgumentCompleter -CommandName Enter-PSSession, New-PSSession, Invoke-Command -ParameterName HostName -ScriptBlock $__profileHostCompleter

# --- 2. Git, process names, WSL distributions, and pip ----------------------
function Invoke-ProfileCompletionCommand {
    # Tab completion must preserve the native exit status read by the prompt.
    param([string]$Name)
    $exe = Get-Command -Name $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $exe) { return }
    $previous = Get-Variable -Name LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue
    $savedCode = if ($previous) { $previous.Value }
    try { & $exe.Source @args 2>$null }
    finally {
        if ($previous) { $global:LASTEXITCODE = $savedCode }
        else { Remove-Variable -Name LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue }
    }
}

Register-ArgumentCompleter -Native -CommandName git, gsw, gpu, gpl, gb, gd, glog -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    $word = "$wordToComplete"
    if ($word -like '-*') { return }
    $map = @{ gsw = 'switch'; gpu = 'push'; gpl = 'pull'; gb = 'branch'; gd = 'diff'; glog = 'log' }
    $text = Get-ProfileCompletionLine $commandAst $cursorPosition
    $words = @($text -split '\s+' | Where-Object { $_ })
    if ($word) { $words = @($words | Select-Object -SkipLast 1) }
    $rest = @($words | Select-Object -Skip 1 | Where-Object { $_ -notlike '-*' })
    $name = $commandAst.GetCommandName()
    if ($name -eq 'git') {
        if ($rest.Count -eq 0) {
            # First argument: subcommands plus your own git aliases.
            $subs = @('add', 'bisect', 'blame', 'branch', 'checkout', 'cherry-pick', 'clean', 'clone',
                'commit', 'config', 'diff', 'fetch', 'grep', 'init', 'log', 'merge', 'mv', 'pull',
                'push', 'rebase', 'reflog', 'remote', 'reset', 'restore', 'revert', 'rm', 'show',
                'stash', 'status', 'switch', 'tag', 'worktree')
            $subs += Invoke-ProfileCompletionCommand git config --get-regexp '^alias\.' | ForEach-Object { ($_ -split '\s', 2)[0].Substring(6) }
            $candidates = $subs
        }
        else { $sub = $rest[0]; $rest = @($rest | Select-Object -Skip 1) }
    }
    else { $sub = $map[$name] }
    if ($sub -in 'push', 'pull', 'fetch') {
        if ($rest.Count -eq 0) { $candidates = Invoke-ProfileCompletionCommand git remote }
        else { $candidates = Invoke-ProfileCompletionCommand git for-each-ref '--format=%(refname:short)' refs/heads/ }
    }
    elseif ($sub -in 'switch', 'checkout', 'merge', 'rebase', 'branch', 'diff', 'log', 'show', 'reset', 'cherry-pick', 'range-diff') {
        $remotes = @(Invoke-ProfileCompletionCommand git remote)
        $refs = Invoke-ProfileCompletionCommand git for-each-ref '--format=%(refname:short)' refs/heads/ refs/remotes/ |
            Where-Object { $_ -notmatch '/HEAD$' -and $remotes -notcontains $_ }
        if ($sub -eq 'switch') {
            # git switch accepts the branch name without the remote prefix.
            $refs = $refs | ForEach-Object {
                $ref = $_
                foreach ($remote in $remotes) {
                    if ($ref.StartsWith("$remote/")) { $ref = $ref.Substring($remote.Length + 1); break }
                }
                $ref
            }
        }
        $candidates = $refs
    }
    $candidates | Sort-Object -Unique | Where-Object { $_ -like "$word*" } |
        ForEach-Object { [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_) }
}

Register-ArgumentCompleter -CommandName pkill, pgrep -ParameterName Name -ScriptBlock {
    param($commandName, $parameterName, $wordToComplete)
    Get-Process | ForEach-Object ProcessName | Sort-Object -Unique | Where-Object { $_ -like "$wordToComplete*" } |
        ForEach-Object { [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_) }
}

function Get-WslDistribution {
    # Distribution names from the registry, so no wsl.exe process (which
    # prints UTF-16) and nothing is started when WSL is not installed.
    param([string]$RegistryPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss')
    Get-ChildItem -Path $RegistryPath -ErrorAction SilentlyContinue |
        ForEach-Object { $_.GetValue('DistributionName') } | Where-Object { $_ }
}
Register-ArgumentCompleter -Native -CommandName wsl -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    # Distribution names after -d / --distribution / --terminate / --unregister ...
    $line = Get-ProfileCompletionLine $commandAst $cursorPosition
    $text = $line.Substring(0, $line.Length - "$wordToComplete".Length).TrimEnd()
    if (($text -split '\s+')[-1] -notin '-d', '--distribution', '-t', '--terminate', '--unregister', '--export', '-s', '--set-default') { return }
    Get-WslDistribution | Where-Object { $_ -like "$wordToComplete*" } |
        ForEach-Object { [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_) }
}

Register-ArgumentCompleter -Native -CommandName pip, pip3 -ScriptBlock {
    # pip's own protocol (what "pip completion" uses for bash): it reads the
    # line from COMP_WORDS/COMP_CWORD and prints candidates.
    param($wordToComplete, $commandAst, $cursorPosition)
    $text = Get-ProfileCompletionLine $commandAst $cursorPosition
    $words = @($text -split '\s+' | Where-Object { $_ })
    $cword = if ("$wordToComplete") { $words.Count - 1 } else { $words.Count }
    # These variables belong to the process and can already have caller values.
    $savedWords = $env:COMP_WORDS
    $savedIndex = $env:COMP_CWORD
    $savedMode = $env:PIP_AUTO_COMPLETE
    try {
        $env:COMP_WORDS = $text
        $env:COMP_CWORD = $cword
        $env:PIP_AUTO_COMPLETE = '1'
        $out = Invoke-ProfileCompletionCommand $commandAst.GetCommandName()
    }
    finally {
        $env:COMP_WORDS = $savedWords
        $env:COMP_CWORD = $savedIndex
        $env:PIP_AUTO_COMPLETE = $savedMode
    }
    "$out" -split '\s+' | Where-Object { $_ -and $_ -like "$wordToComplete*" } |
        ForEach-Object { [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_) }
}

# --- 3. Native completion commands for winget and dotnet --------------------
Register-ArgumentCompleter -Native -CommandName winget -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    # Console encodings are shared with the rest of the session.
    $savedInput = [Console]::InputEncoding
    $savedOutput = [Console]::OutputEncoding
    try {
        [Console]::InputEncoding = [Console]::OutputEncoding = $OutputEncoding = [System.Text.UTF8Encoding]::new()
        $word = "$wordToComplete".Replace('"', '""')
        $ast = $commandAst.ToString().Replace('"', '""')
        Invoke-ProfileCompletionCommand winget complete --word="$word" --commandline "$ast" --position $cursorPosition |
            ForEach-Object { [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_) }
    }
    finally {
        [Console]::InputEncoding = $savedInput
        [Console]::OutputEncoding = $savedOutput
    }
}
Register-ArgumentCompleter -Native -CommandName dotnet -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    Invoke-ProfileCompletionCommand dotnet complete --position $cursorPosition "$commandAst" |
        ForEach-Object { [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_) }
}

# --- 4. Generated completion scripts loaded on first Tab --------------------
# Example entry for profile.d\90-local.ps1:
#    $ProfileCompletionTools['mytool'] = @('completion', 'powershell')
$global:ProfileCompletionTools = [ordered]@{
    gh       = @('completion', '-s', 'powershell')
    kubectl  = @('completion', 'powershell')
    helm     = @('completion', 'powershell')
    docker   = @('completion', 'powershell')
    starship = @('completions', 'powershell')
    uv       = @('generate-shell-completion', 'powershell')
    rustup   = @('completions', 'powershell')
}
function Get-ProfileCompletionCache {
    # $env:PROFILE_COMPLETION_CACHE overrides the folder (used by the tests).
    if ($env:PROFILE_COMPLETION_CACHE) { return $env:PROFILE_COMPLETION_CACHE }
    Join-Path $env:LOCALAPPDATA 'PowerShellProfile\completions'
}
function Update-ProfileCompletion {
    # Re-run after installing or upgrading one of $ProfileCompletionTools.
    [CmdletBinding(SupportsShouldProcess)]
    param()
    $dir = Get-ProfileCompletionCache
    $saved = [Console]::OutputEncoding
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new()
    try {
        foreach ($tool in $ProfileCompletionTools.Keys) {
            $file = Join-Path $dir "$tool.ps1"
            $exe = Get-Command -Name $tool -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            $status = 'not installed'
            if ($exe -and -not $PSCmdlet.ShouldProcess($file, "Cache the $tool completion script")) {
                $status = if ($WhatIfPreference) { 'would cache' } else { 'skipped' }
            }
            elseif ($exe) {
                $toolArgs = $ProfileCompletionTools[$tool]
                $status = 'failed'
                $tempFile = $null
                try {
                    $text = & $exe.Source @toolArgs 2>$null | Out-String
                    if ($LASTEXITCODE -eq 0 -and $text -match 'Register-ArgumentCompleter') {
                        # Helpers must outlive the stand-in that loads this script.
                        $text = $text -replace '(?m)^(function|filter)\s+(?!global:)', '$1 global:'
                        $parseErrors = $null
                        $ast = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$parseErrors)
                        $register = $ast.Find({
                            param($node)
                            $node -is [System.Management.Automation.Language.CommandAst] -and
                                $node.GetCommandName() -eq 'Register-ArgumentCompleter'
                        }, $true)
                        if (-not $parseErrors -and $register) {
                            [IO.Directory]::CreateDirectory($dir) | Out-Null
                            $tempFile = Join-Path $dir ([IO.Path]::GetRandomFileName())
                            # UTF-8 BOM for 5.1. Publish only the complete file.
                            [IO.File]::WriteAllText($tempFile, $text, [Text.UTF8Encoding]::new($true))
                            if ([IO.File]::Exists($file)) {
                                [IO.File]::Replace($tempFile, $file, [System.Management.Automation.Language.NullString]::Value)
                            }
                            else { [IO.File]::Move($tempFile, $file) }
                            $status = 'cached'
                        }
                    }
                }
                catch { Write-Verbose ("{0}: {1}" -f $tool, $_.Exception.Message) }
                finally {
                    if ($tempFile) { [IO.File]::Delete($tempFile) }
                }
            }
            if ($status -eq 'not installed' -and (Test-Path -LiteralPath $file)) {
                if ($PSCmdlet.ShouldProcess($file, 'Remove stale cache')) {
                    Remove-Item -LiteralPath $file
                }
                elseif ($WhatIfPreference) { $status = 'would remove stale cache' }
            }
            [pscustomobject]@{ Tool = $tool; Status = $status; File = $file }
        }
    }
    finally { [Console]::OutputEncoding = $saved }
}
$global:ProfileCompletionScripts = @{}   # tool -> cached script not loaded yet
$global:ProfileCompletionStandIn = {
    # Stand-in for a tool whose cached script is not loaded yet. On the first
    # Tab it loads the script into its own module (so the script's variables
    # outlive this call), which registers the tool's real completer in place
    # of this one, then asks PowerShell to complete the same line again. The
    # file is dot-sourced, so execution policy still applies: under AllSigned
    # the unsigned cache file is refused and completion falls back to files.
    param($wordToComplete, $commandAst, $cursorPosition)
    $tool = $commandAst.GetCommandName()
    $path = $ProfileCompletionScripts[$tool]
    if (-not $path) { return }               # loaded or failed already: stop
    $ProfileCompletionScripts.Remove($tool)
    try { $null = New-Module -Name "ProfileCompletion.$tool" -ScriptBlock { param($p) . $p } -ArgumentList $path -ErrorAction Stop }
    catch { return }                         # refused (AllSigned) or broken: no completion, no noise
    $line = $commandAst.Extent.Text
    (TabExpansion2 -inputScript $line -cursorColumn ($cursorPosition - $commandAst.Extent.StartOffset)).CompletionMatches
}
function Register-ProfileCachedCompletion {
    param([Parameter(Mandatory)][string]$Path)
    $tool = [System.IO.Path]::GetFileNameWithoutExtension($Path)
    $ProfileCompletionScripts[$tool] = $Path
    Register-ArgumentCompleter -Native -CommandName $tool -ScriptBlock $ProfileCompletionStandIn
}
# Register a stand-in for each cached script found at startup.
$__profileCache = Get-ProfileCompletionCache
if (Test-Path -LiteralPath $__profileCache) {
    foreach ($__profileSnippet in Get-ChildItem -LiteralPath $__profileCache -Filter *.ps1 | Where-Object Extension -eq '.ps1') {
        Register-ProfileCachedCompletion -Path $__profileSnippet.FullName
    }
}
