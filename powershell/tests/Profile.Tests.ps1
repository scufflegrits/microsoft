[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingCmdletAliases', '',
    Justification = 'uptime, df, ... are the profile functions under test, not aliases')]
param()
<#
    Pester tests for profile.ps1. Run with Invoke-Tests.ps1 in PowerShell 7.6+.
    Nothing here changes the real profile, history, or completion cache:
    history goes to TestDrive, the cache to $env:PROFILE_COMPLETION_CACHE.
#>

BeforeDiscovery {
    $script:FunctionNames = @(
        'Show-ProfileHelp', 'll', '..', '...', 'mkcd', 'touch', 'Edit-Profile',
        'grep', 'ff', 'lt', 'head', 'tail', 'wc', 'du', 'open',
        'df', 'uptime', 'pgrep', 'pkill', 'env', 'path', 'export', 'admin', 'color', 'tabglow', 'title', 'psdefault', 'installdeps', 'Enable-ProfilePredictor',
        'Test-ProfileModule', 'Enable-ProfileCommandNotFound', 'Install-ProfileCommandNotFound',
        'ports', 'ipa', 'tn', 'flushdns', 'hist', 'sshkeys', 'sshcopyid', 'Invoke-ProfileSsh', 'Get-ProfileSshSetting', 'Add-ProfileSshConfigHost',
        'puttysessions', 'psmodules', 'Get-ProfileModuleRoot', 'sysinfo', 'Get-ProfileRestartReason', 'Get-ProfileToolInfo',
        'sshconfig', 'Get-ProfileSshFileProblem', 'Repair-ProfileSshFile', 'Test-ProfileSshConfigSyntax', 'Invoke-ProfileEditor',
        'gs', 'ga', 'gd', 'gb', 'gsw', 'glog', 'gpl', 'gpu',
        'Get-PromptGitBranch', 'Write-ProfilePrompt', 'promptstyle', 'Enter-Location', 'Show-ProfileLocation',
        'ConvertTo-ProfileOsc', 'Test-ProfileTabAlertHost', 'Get-ProfileTabAlertConfig', 'Get-ProfileTabColorCode',
        'Update-ProfileTabAlert', 'Start-ProfileTabInputAlert', 'Stop-ProfileTabInputAlert',
        'Get-SshConfigHost', 'Get-WslDistribution', 'Update-ProfileCompletion',
        'Get-ProfileCompletionCache', 'Register-ProfileCachedCompletion')
    # Found, not listed, so a new script can't be missed.
    $sourceRoot = Split-Path -Parent $PSScriptRoot
    $script:StaticFiles = @(
        Get-ChildItem -LiteralPath $sourceRoot -File -Filter *.ps1
        Get-ChildItem -LiteralPath (Join-Path $sourceRoot 'profile.d') -File -Filter *.example
        Get-ChildItem -LiteralPath $PSScriptRoot -File -Recurse | Where-Object Extension -in '.ps1', '.psd1'
    ) | ForEach-Object { [IO.Path]::GetRelativePath($sourceRoot, $_.FullName) }
}

BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:ProfilePath = Join-Path $Root 'profile.ps1'
    $script:Exe = (Get-Process -Id $PID).Path
    $script:IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('Administrators')

    function Invoke-Child {
        # Runs a script in a fresh -NoProfile process of this edition and
        # returns its output lines (EncodedCommand avoids quoting problems).
        # A child that stops early fails the test, whatever it printed first.
        # "exit 0" keeps a final non-terminating error from counting as that.
        param([string]$Script)
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("$Script`nexit 0"))
        $lines = @(& $Exe -NoProfile -NonInteractive -EncodedCommand $encoded 2>&1 | ForEach-Object { "$_" })
        if ($LASTEXITCODE) { throw "Child process exited with code ${LASTEXITCODE}: $($lines -join ' | ')" }
        $lines
    }
    function Get-Completion {
        param([string]$Line)
        # TrimEnd: cobra-based tools (gh, kubectl) add a space after each word.
        @((TabExpansion2 -inputScript $Line -cursorColumn $Line.Length).CompletionMatches | ForEach-Object { $_.CompletionText.TrimEnd() })
    }

    # Invoke-Tests.ps1 isolates an interactive session in a child process. For
    # a direct Invoke-Pester, put back at least the settings that point into
    # TestDrive, which is deleted afterwards.
    $script:CallerCache = $env:PROFILE_COMPLETION_CACHE
    $env:PROFILE_COMPLETION_CACHE = Join-Path $TestDrive 'cache'
    Import-Module PSReadLine
    $script:CallerHistoryFile = (Get-PSReadLineOption).HistorySavePath
    $script:HistoryFile = Join-Path $TestDrive 'history.txt'
    Set-PSReadLineOption -HistorySavePath $HistoryFile
    # Modules that "installdeps" put on this PC must not load into the tests.
    $script:CallerModulePath = $env:PSModulePath
    $env:PSModulePath = @($env:PSModulePath -split ';' | Where-Object {
            $_ -and -not (Test-Path -LiteralPath "$_\CompletionPredictor") -and
            -not (Test-Path -LiteralPath "$_\Microsoft.WinGet.CommandNotFound") }) -join ';'
    . $ProfilePath
}

AfterAll {
    $env:PROFILE_COMPLETION_CACHE = $CallerCache   # $null removes it
    Set-PSReadLineOption -HistorySavePath $CallerHistoryFile
    $env:PSModulePath = $CallerModulePath
}

Describe 'Child process helper' {
    It 'fails when the child prints the expected text and then <Name>' -ForEach @(
        @{ Name = 'exits 1'; End = 'exit 1' }
        @{ Name = 'throws'; End = "throw 'late failure'" }
    ) {
        { Invoke-Child "'sentinel'; $End" } | Should -Throw '*exited with code 1*sentinel*'
    }
}

Describe 'Static checks' {
    # Include standalone tools without executing them or scanning local snippets.
    It 'finds scripts in every source folder' -ForEach @{ Found = $StaticFiles } {
        foreach ($name in 'profile.ps1', 'profile-completion.ps1', 'Install-Profile.ps1', 'profile.d\90-local.ps1.example',
            'tests\Invoke-Tests.ps1', 'tests\Stress-Installer.ps1', 'tests\PSScriptAnalyzerSettings.psd1') {
            $Found | Should -Contain $name
        }
    }
    It '<_> parses without errors' -ForEach $StaticFiles {
        $file = Join-Path $Root $_
        $errors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$null, [ref]$errors)
        foreach ($parseError in $errors) {
            throw "${file}:$($parseError.Extent.StartLineNumber):$($parseError.Extent.StartColumnNumber) $($parseError.Message)"
        }
    }
    It 'ProfileVersion matches the guide front matter and the changelog' {
        $guide = Get-Content (Join-Path $Root 'powershell-profile-guide.md') -TotalCount 5
        ($guide | Where-Object { $_ -match '^Version: ' }) | Should -Be "Version: $ProfileVersion"
        $top = Select-String -Path (Join-Path $Root 'powershell-profile-guide-CHANGELOG.md') -Pattern '^## (r\d+\.\d+\.\d+)' | Select-Object -First 1
        $top.Matches[0].Groups[1].Value | Should -Be $ProfileVersion
    }
    It 'D1 lists every $Profile setting in the guide''s profile.d settings table' {
        # Every $global:Profile* the scripts assign is a setting for profile.d,
        # unless it only reports something or is internal.
        $notSettings = 'ProfileSource', 'ProfileVersion', 'ProfileIsAdmin', 'ProfileLoadMs',
            'ProfileCompletionScripts', 'ProfileCompletionStandIn', 'ProfileCommandNotFound',
            # State that color and the tab highlight keep between prompts.
            'ProfileTabColor', 'ProfileTabGlowActive', 'ProfileTabAlertPending', 'ProfileTabAlertLastEvaluatedHistoryId'
        $names = foreach ($file in 'profile.ps1', 'profile-completion.ps1') {
            [regex]::Matches((Get-Content -Raw (Join-Path $Root $file)), '(?m)^\s*\$global:(Profile\w+)\s*=') | ForEach-Object { $_.Groups[1].Value }
        }
        $settings = @($names | Sort-Object -Unique | Where-Object { $_ -notin $notSettings }) + 'ProfileFailFast'
        $settings | Should -Contain 'ProfilePromptStyle'
        $guide = Get-Content -Raw (Join-Path $Root 'powershell-profile-guide.md')
        $section = [regex]::Match($guide, '(?s)\n## 13\. profile\.d snippets\n(.*?)\n## 14\.').Groups[1].Value
        foreach ($name in $settings) { $section | Should -Match ('(?m)^\| `\$' + $name + '\b') -Because "$name is a setting" }
        $section | Should -Match 'never (changes|touches|replaces)'
    }
    It 'D2 the README explains profile.d\90-local.ps1: why, where, how and a link to the settings' {
        $readme = Get-Content -Raw (Join-Path $Root 'README.md')
        $section = [regex]::Match($readme, '(?s)\n## Your settings[^\n]*\n(.*?)\n## ').Groups[1].Value
        $section | Should -Not -BeNullOrEmpty
        $section | Should -Match 'Copy-Item'
        $section | Should -Match ([regex]::Escape("`$ProfilePromptStyle = 'framework'"))
        $section | Should -Match 'update'
        $section | Should -Match ([regex]::Escape('powershell-profile-guide.md#13-profiled-snippets'))
    }
}

Describe 'Part 1 / Part 2 split' {
    It 'preserves preferences and cleans up after two loads with PSReadLine <_>' -ForEach @($false,$true) {
        $setup = if ($_) { 'Import-Module PSReadLine' }
        $out = Invoke-Child @"
$setup
`$before = "`$ErrorActionPreference/`$VerbosePreference/`$WarningPreference"
. '$ProfilePath'
. '$ProfilePath'
`$before -eq "`$ErrorActionPreference/`$VerbosePreference/`$WarningPreference"
[bool](Get-Variable __profileHostCompleter -ErrorAction SilentlyContinue)
if (Get-Module PSReadLine) {
    function Get-SshConfigHost { [pscustomobject]@{ Host = 'fixturehost' } }
    (TabExpansion2 'ssh fix' 7).CompletionMatches.CompletionText -contains 'fixturehost'
} else { [bool](Get-Command Get-SshConfigHost -ErrorAction SilentlyContinue) }
"@
        $out | Should -Be @('True', 'False', "$_")
    }
    It 'runs only Part 1 in a non-interactive session' {
        $out = Invoke-Child @"
`$env:EDITOR = `$null
. '$ProfilePath'
[bool](Get-Command ll -ErrorAction SilentlyContinue)
[bool]`$env:EDITOR
`$ProfileVersion
@(Get-Variable __profile* -ErrorAction SilentlyContinue).Count
"@
        $out | Should -Be @('False', 'True', $ProfileVersion, '0')
    }
    It 'can be loaded from the top of an existing profile, whose own settings then win' {
        $own = Join-Path $TestDrive 'own-profile.ps1'
        Set-Content -LiteralPath $own -Value @(
            ". '$ProfilePath'"
            "function ll { 'my ll' }"
            "function prompt { 'my prompt' }"
            'Set-Alias cd Set-Location -Option AllScope -Force')
        $out = Invoke-Child @"
Import-Module PSReadLine
. '$own'
ll
prompt
(Get-Alias cd).Definition
(Get-Command grep).CommandType
[bool](Get-Command Update-ProfileCompletion -ErrorAction SilentlyContinue)
`$ProfileSource
"@
        $out | Should -Be @('my ll', 'my prompt', 'Set-Location', 'Function', 'True', $ProfilePath)
    }
    It 'records the load time and leaks no helper variables' {
        $ProfileLoadMs | Should -BeGreaterThan 0
        $ProfileLoadMs | Should -BeLessThan 3000
        @(Get-Variable __profile* -ErrorAction SilentlyContinue).Count | Should -Be 0
        $ProfileSource | Should -Be $ProfilePath
    }
}

Describe 'Progress on the tab' {
    It 'is <On> when WT_SESSION is "<Session>"' -ForEach @(
        @{ Session = 'test'; On = 'True' }
        @{ Session = ''; On = 'False' }
    ) {
        Invoke-Child @"
`$env:WT_SESSION = '$Session'
Import-Module PSReadLine
. '$ProfilePath'
`$PSStyle.Progress.UseOSCIndicator
"@ | Should -Be $On
    }
}

Describe 'Private profile snippets' {
    It 'rethrows the first snippet error without warning or continuing when ProfileFailFast is set' {
        $dir = Join-Path $TestDrive 'fail-fast'
        $snippets = New-Item -ItemType Directory -Path (Join-Path $dir 'profile.d') -Force
        Copy-Item -LiteralPath $ProfilePath, (Join-Path $Root 'profile-completion.ps1') -Destination $dir
        Set-Content (Join-Path $snippets.FullName '10-broken.ps1') "throw 'fixture failure'"
        Set-Content (Join-Path $snippets.FullName '20-last.ps1') '$laterSnippetRan = $true'
        $copy = (Join-Path $dir 'profile.ps1').Replace("'", "''")
        $out = Invoke-Child @"
Import-Module PSReadLine
`$ProfileFailFast = `$true
`$laterSnippetRan = `$false
`$ProfileLoadMs = 12345
try { . '$copy' 3>&1 } catch { `$_.Exception.Message }
`$laterSnippetRan
@(Get-Variable __profile* -ErrorAction SilentlyContinue).Count
`$null -eq `$ProfileLoadMs
"@
        $out | Should -Be @('fixture failure', 'False', '0', 'True')
    }

    It 'continues after a broken snippet when the caller stops on warnings' {
        $dir = Join-Path $TestDrive 'warning-stop'
        $snippets = New-Item -ItemType Directory -Path (Join-Path $dir 'profile.d') -Force
        Copy-Item -LiteralPath $ProfilePath, (Join-Path $Root 'profile-completion.ps1') -Destination $dir
        Set-Content (Join-Path $snippets.FullName '10-broken.ps1') "throw 'fixture failure'"
        Set-Content (Join-Path $snippets.FullName '20-last.ps1') '$laterSnippetRan = $true'
        $copy = (Join-Path $dir 'profile.ps1').Replace("'", "''")
        $out = Invoke-Child @"
Import-Module PSReadLine
`$WarningPreference = 'Stop'
try { . '$copy' 3>&1 | ForEach-Object { "`$_" } } catch { "escaped: `$_" }
`$laterSnippetRan
"`$WarningPreference"
@(Get-Variable __profile* -ErrorAction SilentlyContinue).Count
"@
        $out | Should -Be @('Could not load profile.d/10-broken.ps1: fixture failure', 'True', 'Stop', '0')
    }

    It 'ignores folders named like snippets or cached scripts' {
        $dir = Join-Path $TestDrive 'script-folders'
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $dir 'profile.d\10-folder.ps1'), (Join-Path $dir 'cache\gh.ps1')
        Copy-Item -LiteralPath $ProfilePath, (Join-Path $Root 'profile-completion.ps1') -Destination $dir
        Set-Content (Join-Path $dir 'profile.d\20-last.ps1') '$laterSnippetRan = $true'
        Set-Content (Join-Path $dir 'cache\uv.ps1') '# cached'
        $copy = (Join-Path $dir 'profile.ps1').Replace("'", "''")
        $out = Invoke-Child @"
`$env:PROFILE_COMPLETION_CACHE = '$($dir.Replace("'", "''"))\cache'
Import-Module PSReadLine
. '$copy' 3>&1 | ForEach-Object { "`$_" }
`$laterSnippetRan
`$ProfileCompletionScripts.Keys -join ','
"@
        $out | Should -Be @('True', 'uv')
    }

    It 'continues startup after a snippet with <Failure>' -ForEach @(
        @{ Failure = 'a terminating error'; Body = "throw 'fixture failure'" }
        @{ Failure = 'a syntax error'; Body = 'if (' }
    ) {
        $dir = Join-Path $TestDrive $Failure
        $snippets = New-Item -ItemType Directory -Path (Join-Path $dir 'profile.d') -Force
        Copy-Item -LiteralPath $ProfilePath, (Join-Path $Root 'profile-completion.ps1') -Destination $dir
        Set-Content (Join-Path $snippets.FullName '10-first.ps1') '$snippetValue = "first"'
        Set-Content (Join-Path $snippets.FullName '20-broken.ps1') $Body
        Set-Content (Join-Path $snippets.FullName '30-last.ps1') @(
            '$snippetValue += "-last"'
            'function Get-FixtureValue { $snippetValue }'
        )
        $copy = (Join-Path $dir 'profile.ps1').Replace("'", "''")
        $out = Invoke-Child @"
Import-Module PSReadLine
`$records = . '$copy' 3>&1
@(@(`$records) | Where-Object { `$_ -is [System.Management.Automation.WarningRecord] -and `$_.Message -like 'Could not load profile.d/20-broken.ps1:*' }).Count
Get-FixtureValue
`$ProfileLoadMs -gt 0
@(Get-Variable __profile* -ErrorAction SilentlyContinue).Count
"@
        $out | Should -Be @('1', 'first-last', 'True', '0')
    }
}

Describe 'PSReadLine and history' {
    It 'sets Emacs mode, history size, and key handlers' {
        $o = Get-PSReadLineOption
        "$($o.EditMode)" | Should -Be 'Emacs'
        $o.MaximumHistoryCount | Should -Be 10000
        $MaximumHistoryCount | Should -Be 10000
        $bound = Get-PSReadLineKeyHandler -Bound
        ($bound | Where-Object Key -eq 'UpArrow').Function | Should -Be 'HistorySearchBackward'
        ($bound | Where-Object Key -eq 'Tab').Function | Should -Be 'Complete'
        ($bound | Where-Object Key -eq 'Ctrl+Spacebar').Function | Should -Be 'MenuComplete'
    }
    It 'requests history predictions in ListView' {
        if ((Get-Module PSReadLine).Version -lt [version]'2.1.0') {
            Set-ItResult -Skipped -Because 'history prediction needs PSReadLine 2.1 or later'
            return
        }
        $script:HistoryPredictionOptions = $null
        Mock Set-PSReadLineOption {
            if ($PredictionSource -eq 'History') {
                $script:HistoryPredictionOptions = [pscustomobject]@{
                    Source = $PredictionSource
                    ViewStyle = $PredictionViewStyle
                }
            }
        }
        . $ProfilePath
        $script:HistoryPredictionOptions.Source | Should -Be 'History'
        $script:HistoryPredictionOptions.ViewStyle | Should -Be 'ListView'
    }
    It 'adds CompletionPredictor at startup only when it is installed (<Present>)' -ForEach @{ Present = $true }, @{ Present = $false } {
        $modules = Join-Path $TestDrive "predictor-$Present"
        $null = New-Item -ItemType Directory -Path $(if ($Present) { "$modules\CompletionPredictor" } else { $modules })
        $script:Sources = @()
        Mock Set-PSReadLineOption { if ($PesterBoundParameters.ContainsKey('PredictionSource')) { $script:Sources += "$PredictionSource" } }
        Mock Import-Module { } -ParameterFilter { "$Name" -eq 'CompletionPredictor' }
        $saved = $env:PSModulePath
        $env:PSModulePath = $modules
        try { . $ProfilePath } finally { $env:PSModulePath = $saved }
        $Sources | Should -Be $(if ($Present) { 'History', 'HistoryAndPlugin' } else { 'History' })
        Should -Invoke Import-Module -Times ([int]$Present) -Exactly -ParameterFilter { "$Name" -eq 'CompletionPredictor' }
    }
    It 'keeps lines that start with a space out of the history file' {
        $handler = (Get-PSReadLineOption).AddToHistoryHandler
        $space = $handler.Invoke(' echo secret')[0]
        $plain = $handler.Invoke('Get-Date')[0]
        if ((Get-Module PSReadLine).Version -ge [version]'2.2.0') {
            "$space" | Should -Be 'MemoryOnly'
            "$plain" | Should -Be 'MemoryAndFile'
            "$($handler.Invoke('$password = 123')[0])" | Should -Be 'MemoryOnly'
        }
        else {
            $space | Should -BeFalse
            $plain | Should -BeTrue
        }
    }
    It 'hist searches the saved history and leaves out hist lines' {
        Set-Content -LiteralPath $HistoryFile -Value @('git status', 'echo zzmark one', 'hist zzmark', 'echo zzmark two', 'Get-Date')
        hist zzmark | Should -Be @('echo zzmark one', 'echo zzmark two')
        @(hist).Count | Should -Be 5
    }
}

Describe 'Prompt path' {
    It 'abbreviates home and its children and preserves a sibling with the same prefix' {
        $homeDir = Join-Path $TestDrive 'sam'
        $child = Join-Path $homeDir 'work'
        $sibling = Join-Path $TestDrive 'samuel'
        $null = New-Item -ItemType Directory -Path $child, $sibling -Force
        $out = Invoke-Child @"
Import-Module PSReadLine
. '$ProfilePath'
Remove-Item Env:VIRTUAL_ENV, Env:WT_SESSION -ErrorAction SilentlyContinue
Set-Variable -Name HOME -Value '$homeDir' -Force
foreach (`$dir in '$homeDir', '$child', '$sibling') {
    Set-Location -LiteralPath `$dir
    [string](@(prompt 6>&1)[1])
}
"@
        $out | Should -Be @(' ~', ' ~\work', " $sibling")
    }
}

Describe 'Prompt segments' {
    BeforeAll {
        $script:Repo = Join-Path $TestDrive 'promptrepo'
        New-Item -ItemType Directory -Path "$Repo\.git", "$Repo\src\deep" -Force | Out-Null
        Set-Content -LiteralPath "$Repo\.git\HEAD" -Value 'ref: refs/heads/feature/prompt'
    }
    It 'records whether the session is elevated in $ProfileIsAdmin' {
        $ProfileIsAdmin | Should -Be $IsAdmin
    }
    It 'Get-PromptGitBranch reads the branch from the nearest .git folder' {
        Get-PromptGitBranch -Path $Repo | Should -Be 'feature/prompt'
        Get-PromptGitBranch -Path "$Repo\src\deep" | Should -Be 'feature/prompt'
    }
    It 'Get-PromptGitBranch shows a detached HEAD as 7 hex digits' {
        $dir = Join-Path $TestDrive 'detached'
        New-Item -ItemType Directory -Path "$dir\.git" -Force | Out-Null
        Set-Content -LiteralPath "$dir\.git\HEAD" -Value '0123456789abcdef0123456789abcdef01234567'
        Get-PromptGitBranch -Path $dir | Should -Be '0123456'
    }
    It 'Get-PromptGitBranch follows a .git file with an absolute or relative gitdir' {
        $main = Join-Path $TestDrive 'wtmain'
        New-Item -ItemType Directory -Path "$main\.git\worktrees\wt" -Force | Out-Null
        Set-Content -LiteralPath "$main\.git\worktrees\wt\HEAD" -Value 'ref: refs/heads/wt-branch'
        $wt = Join-Path $TestDrive 'wt'
        New-Item -ItemType Directory -Path "$wt\sub" -Force | Out-Null
        Set-Content -LiteralPath "$wt\.git" -Value "gitdir: $main\.git\worktrees\wt"
        Get-PromptGitBranch -Path "$wt\sub" | Should -Be 'wt-branch'
        Set-Content -LiteralPath "$wt\.git" -Value 'gitdir: ../wtmain/.git/worktrees/wt'
        Get-PromptGitBranch -Path $wt | Should -Be 'wt-branch'
    }
    It 'G1 Get-PromptGitBranch asks git in a reftable repository, whose HEAD file says .invalid' {
        # Git's reftable format keeps HEAD in its own files; .git\HEAD only
        # holds a stand-in. The fake git prints the branch, or nothing when it
        # isn't on PATH.
        $dir = Join-Path $TestDrive 'reftable'
        New-Item -ItemType Directory -Path "$dir\.git", "$dir\sub" -Force | Out-Null
        Set-Content -LiteralPath "$dir\.git\HEAD" -Value 'ref: refs/heads/.invalid'
        $bin = Join-Path $TestDrive 'fakegit'
        New-Item -ItemType Directory -Path $bin -Force | Out-Null
        Set-Content -LiteralPath "$bin\git.cmd" -Value '@if "%3"=="branch" (echo trunk) else (echo 0123456)'
        $empty = Join-Path $TestDrive 'nogit'
        New-Item -ItemType Directory -Path $empty -Force | Out-Null
        $out = Invoke-Child @"
Import-Module PSReadLine
. '$ProfilePath'
`$env:PATH = '$bin'
`$global:LASTEXITCODE = 5
"[`$(Get-PromptGitBranch -Path '$dir\sub')]"
"exit code `$LASTEXITCODE"
`$env:PATH = '$empty'
"[`$(Get-PromptGitBranch -Path '$dir')]"
"@
        # Running git leaves the user's last exit code alone.
        $out | Should -Be @('[trunk]', 'exit code 5', '[]')
    }
    It 'G2 Get-PromptGitBranch matches git in a real reftable repository' {
        $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $git) { Set-ItResult -Skipped -Because 'git is not installed'; return }
        $dir = Join-Path $TestDrive 'realreftable'
        & $git init -q --ref-format=reftable -b promptbranch $dir 2>$null
        if ($LASTEXITCODE -or -not (Test-Path "$dir\.git\reftable")) { Set-ItResult -Skipped -Because 'this git has no reftable format'; return }
        Get-PromptGitBranch -Path $dir | Should -Be 'promptbranch'
    }
    It 'Get-PromptGitBranch returns nothing outside a repository and off the file system' {
        $plain = Join-Path $TestDrive 'plain'
        New-Item -ItemType Directory -Path $plain -Force | Out-Null
        # Only meaningful when no folder above TestDrive is itself a repository.
        $dir = $plain
        $inRepo = $false
        while ($dir) { if (Test-Path -LiteralPath (Join-Path $dir '.git')) { $inRepo = $true }; $dir = Split-Path -Parent $dir }
        if (-not $inRepo) { Get-PromptGitBranch -Path $plain | Should -BeNullOrEmpty }
        $broken = Join-Path $TestDrive 'broken'
        New-Item -ItemType Directory -Path $broken -Force | Out-Null
        Set-Content -LiteralPath "$broken\.git" -Value 'gitdir: missing-folder'
        Get-PromptGitBranch -Path $broken | Should -BeNullOrEmpty
        Push-Location Env:
        try { Get-PromptGitBranch | Should -BeNullOrEmpty }
        finally { Pop-Location }
    }
    It 'shows the branch, the last command duration from 2 s, and a failed program exit code (elevated: <_>)' -ForEach $false, $true {
        $admin = $_
        $out = Invoke-Child @"
Import-Module PSReadLine
. '$ProfilePath'
Remove-Item Env:VIRTUAL_ENV, Env:WT_SESSION -ErrorAction SilentlyContinue
`$ProfileIsAdmin = `$$admin
Set-Location -LiteralPath '$Repo'
function Show { (@(prompt 6>&1) | ForEach-Object { "`$_" }) -join '' }
function Add-Took([double]`$Seconds) {
    `$start = [datetime]'2026-01-01T00:00:00'
    Add-History -InputObject ([pscustomobject]@{ CommandLine = 'x'; ExecutionStatus = 'Completed'; StartExecutionTime = `$start; EndExecutionTime = `$start.AddSeconds(`$Seconds) })
}
Show
Add-Took 1.9; Show
Add-Took 12.4; Show
Add-Took 65; Show
Add-Took 3720; Show
cmd /c exit 3
Show
Get-Item -LiteralPath '$Repo\missing' -ErrorAction SilentlyContinue
Show
cmd /c exit 0
Get-Item -LiteralPath '$Repo\missing' -ErrorAction SilentlyContinue
Show
"@
        $shown = if ($Repo.StartsWith($HOME.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { '~' + $Repo.Substring($HOME.TrimEnd('\').Length) } else { $Repo }
        $start = '{0}@{1} {2} (feature/prompt)' -f $env:USERNAME, $env:COMPUTERNAME, $shown
        $end = if ($admin) { ' # ' } else { ' > ' }
        $out | Should -Be @(
            "$start$end"
            "$start$end"
            "$start 12s$end"
            "$start 1m5s$end"
            "$start 1h2m$end"
            "$start 1h2m [3]$end"
            "$start 1h2m [3]$end"
            "$start 1h2m$end"
        )
    }
    It 'shows the virtual environment first and stops Activate.ps1 adding its own' {
        $out = Invoke-Child @"
Import-Module PSReadLine
. '$ProfilePath'
`$env:VIRTUAL_ENV_DISABLE_PROMPT
Set-Location -LiteralPath '$TestDrive'
function First { [string](@(prompt 6>&1)[0]) }
`$env:VIRTUAL_ENV = 'C:\work\proj\.venv'
Remove-Item Env:VIRTUAL_ENV_PROMPT -ErrorAction SilentlyContinue
First
`$env:VIRTUAL_ENV_PROMPT = '(proj) '
First
`$env:VIRTUAL_ENV_PROMPT = 'proj'
First
Remove-Item Env:VIRTUAL_ENV
First
"@
        $out | Should -Be @('1', '(.venv) ', '(proj) ', '(proj) ', "$env:USERNAME@$env:COMPUTERNAME")
    }
    It 'counts running background jobs' {
        $out = Invoke-Child @"
Import-Module PSReadLine
. '$ProfilePath'
Remove-Item Env:VIRTUAL_ENV, Env:WT_SESSION -ErrorAction SilentlyContinue
`$ProfileIsAdmin = `$false
Set-Location -LiteralPath '$TestDrive'
function Show { (@(prompt 6>&1) | ForEach-Object { "`$_" }) -join '' }
Show
`$jobs = @(1..2 | ForEach-Object { Start-Job { Start-Sleep -Seconds 60 } })
`$deadline = (Get-Date).AddSeconds(30)
while (@(Get-Job -State Running).Count -lt 2 -and (Get-Date) -lt `$deadline) { Start-Sleep -Milliseconds 100 }
if (@(Get-Job -State Running).Count -lt 2) { throw "Jobs not running after 30 seconds: `$(@(Get-Job).State -join ', ')" }
Show
Stop-Job -Job `$jobs[0]
Show
`$jobs | Stop-Job -PassThru | Remove-Job
Show
"@
        $shown = if ($TestDrive.StartsWith($HOME.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { '~' + $TestDrive.Substring($HOME.TrimEnd('\').Length) } else { "$TestDrive" }
        $start = '{0}@{1} {2}' -f $env:USERNAME, $env:COMPUTERNAME, $shown
        $end = ' > '
        $out | Should -Be @("$start$end", "$start 2 jobs$end", "$start 1 job$end", "$start$end")
    }
    It 'reports the folder to Windows Terminal only inside it and only on the file system' {
        $out = Invoke-Child @"
Import-Module PSReadLine
. '$ProfilePath'
Remove-Item Env:VIRTUAL_ENV, Env:WT_SESSION -ErrorAction SilentlyContinue
`$ProfileIsAdmin = `$false
function Last { ([string](@(prompt 6>&1)[-1])).Replace([string][char]27, '<ESC>') }
Set-Location -LiteralPath '$TestDrive'
Last
`$env:WT_SESSION = '00000000-0000-0000-0000-000000000000'
Last
Set-Location Env:
Last
"@
        $end = ' > '
        $out | Should -Be @($end, "<ESC>]9;9;`"$TestDrive`"<ESC>\$end", $end)
    }
    It 'P1 P2 separates the ending with one space everywhere (elevated: <_>)' -ForEach $false, $true {
        $admin = $_
        $homeDir = Join-Path $TestDrive "spacehome$admin"
        New-Item -ItemType Directory -Path "$homeDir\C#", "$homeDir\c++", "$homeDir\plain\deep" -Force | Out-Null
        $out = Invoke-Child @"
Import-Module PSReadLine
. '$ProfilePath'
Remove-Item Env:VIRTUAL_ENV, Env:WT_SESSION -ErrorAction SilentlyContinue
Set-Variable -Name HOME -Value '$homeDir' -Force
`$ProfileIsAdmin = `$$admin
function Show { (@(prompt 6>&1) | ForEach-Object { "`$_" }) -join '' }
foreach (`$dir in '$homeDir', '$homeDir\C#', '$homeDir\c++', '$homeDir\plain', 'C:\', 'HKLM:\SOFTWARE\Classes\*') { Set-Location -LiteralPath `$dir; Show }
`$ProfilePromptPathDepth = 1
Set-Location -LiteralPath '$homeDir\plain\deep'
Show
`$env:VIRTUAL_ENV = 'C:\work\.venv'
Show
"@
        $start = '{0}@{1}' -f $env:USERNAME, $env:COMPUTERNAME
        $end = if ($admin) { ' # ' } else { ' > ' }
        $out | Should -Be @(
            "$start ~$end"
            "$start ~\C#$end"
            "$start ~\c++$end"
            "$start ~\plain$end"
            "$start C:\$end"
            "$start HKEY_LOCAL_MACHINE\SOFTWARE\Classes\*$end"
            "$start ...\deep$end"
            "(.venv) $start ...\deep$end"
        )
    }
    It 'P5 adds no double space where the location has no path, such as Env: (elevated: <_>)' -ForEach $false, $true {
        $admin = $_
        $out = Invoke-Child @"
Import-Module PSReadLine
. '$ProfilePath'
Remove-Item Env:VIRTUAL_ENV, Env:WT_SESSION -ErrorAction SilentlyContinue
`$ProfileIsAdmin = `$$admin
function Show { (@(prompt 6>&1) | ForEach-Object { "`$_" }) -join '' }
Set-Location Env:
Show
`$start = [datetime]'2026-01-01T00:00:00'
Add-History -InputObject ([pscustomobject]@{ CommandLine = 'x'; ExecutionStatus = 'Completed'; StartExecutionTime = `$start; EndExecutionTime = `$start.AddSeconds(12) })
Show
"@
        $start = '{0}@{1}' -f $env:USERNAME, $env:COMPUTERNAME
        $end = if ($admin) { ' # ' } else { ' > ' }
        $out | Should -Be @("$start$end", "$start 12s$end")
    }
    It 'P6 tells PSReadLine the ending, which it redraws while a command is unfinished or wrong' {
        $out = Invoke-Child @"
Import-Module PSReadLine
. '$ProfilePath'
function Text { '[' + ((Get-PSReadLineOption).PromptText -join '|') + ']' }
Text
foreach (`$admin in `$true, `$false) { `$ProfileIsAdmin = `$admin; `$null = prompt 6>&1; Text }
"@
        # Before the first prompt it stays unset, so a replacement prompt is unaffected.
        $out | Should -Be @('[]', '[# ]', '[> ]')
    }
    It 'P3 continues a command with "> ", and a snippet can change it' {
        $dir = Join-Path $TestDrive 'continuation'
        New-Item -ItemType Directory -Path (Join-Path $dir 'profile.d') -Force | Out-Null
        Copy-Item -LiteralPath $ProfilePath, (Join-Path $Root 'profile-completion.ps1') -Destination $dir
        $body = "Import-Module PSReadLine; . '$dir\profile.ps1'; `"[`$((Get-PSReadLineOption).ContinuationPrompt)]`""
        Invoke-Child $body | Should -Be '[> ]'
        Set-Content (Join-Path $dir 'profile.d\10-mine.ps1') "Set-PSReadLineOption -ContinuationPrompt '.. '"
        Invoke-Child $body | Should -Be '[.. ]'
    }
    It 'keeps only the last folders when $ProfilePromptPathDepth is set' {
        $homeDir = Join-Path $TestDrive 'depthhome'
        $deep = Join-Path $homeDir 'a\b\c\d'
        New-Item -ItemType Directory -Path $deep -Force | Out-Null
        $out = Invoke-Child @"
Import-Module PSReadLine
. '$ProfilePath'
Remove-Item Env:VIRTUAL_ENV, Env:WT_SESSION -ErrorAction SilentlyContinue
Set-Variable -Name HOME -Value '$homeDir' -Force
function PathPart { [string](@(prompt 6>&1)[1]) }
`$ProfilePromptPathDepth
Set-Location -LiteralPath '$deep'
PathPart
`$ProfilePromptPathDepth = 2
PathPart
Set-Location -LiteralPath '$homeDir\a\b'
PathPart
Set-Location -LiteralPath '$homeDir\a'
PathPart
Set-Location -LiteralPath '$deep'
`$ProfilePromptPathDepth = 3
PathPart
Set-Location -LiteralPath ((Split-Path -Qualifier '$deep') + '\')
PathPart
"@
        $drive = (Split-Path -Qualifier $deep) + '\'
        $out | Should -Be @('0', ' ~\a\b\c\d', ' ...\c\d', ' ~\a\b', ' ~\a', ' ...\b\c\d', " $drive")
    }
}

Describe 'Prompt styles' {
    BeforeAll {
        # Box characters and the branch sign, as the profile writes them.
        $script:Tl = [string][char]0x250C   # top-left corner
        $script:Hz = [string][char]0x2500   # horizontal line
        $script:Bl = [string][char]0x2514   # bottom-left corner
        $script:Br = [string][char]0x2387   # branch sign
        $script:Esc = [string][char]27
        function Show-Style {
            # Draws one style from made-up parts; colors removed, line break as <NL>.
            param([string]$Style, [hashtable]$Part)
            $base = @{ Ok = $true; Admin = $false; User = 'sam'; Computer = 'WIN11'; Path = '~\src\app'
                Venv = ''; Branch = ''; Took = ''; Jobs = 0; Code = 0; Location = 'C:\src\app'; Nested = 0 }
            foreach ($key in $Part.Keys) { $base[$key] = $Part[$key] }
            $text = (@(Write-ProfilePrompt -Style $Style -Part $base 6>&1) | ForEach-Object { "$_" }) -join ''
            ($text -replace "$Esc\[[0-9;]*m", '').Replace("`n", '<NL>')
        }
        function Show-StyleRaw {
            param([string]$Style, [hashtable]$Part)
            $base = @{ Ok = $true; Admin = $false; User = 'sam'; Computer = 'WIN11'; Path = '~\src\app'
                Venv = ''; Branch = ''; Took = ''; Jobs = 0; Code = 0; Location = 'C:\src\app'; Nested = 0 }
            foreach ($key in $Part.Keys) { $base[$key] = $Part[$key] }
            ((@(Write-ProfilePrompt -Style $Style -Part $base 6>&1) | ForEach-Object { "$_" }) -join '').Replace($Esc, '<ESC>')
        }
    }
    It 'S1 defaults to classic, and classic draws the same prompt as before' {
        $ProfilePromptStyle | Should -Be 'classic'
        Show-Style classic @{} | Should -Be 'sam@WIN11 ~\src\app > '
        Show-Style classic @{ Venv = '.venv'; Branch = 'main'; Took = '12s'; Jobs = 2; Ok = $false; Code = 3 } |
            Should -Be '(.venv) sam@WIN11 ~\src\app (main) 12s 2 jobs [3] > '
        Show-Style classic @{ Admin = $true; Path = '' } | Should -Be 'sam@WIN11 # '
    }
    It 'S2 framework draws the two-line bash and zsh prompt, each part only when it applies' {
        $top = "$Tl$Hz$Hz ~\src\app @ WIN11 (sam)"
        $bottom = "<NL>$Bl$Hz> "
        Show-Style framework @{} | Should -Be "$top$bottom"
        Show-Style framework @{ Branch = 'main' } | Should -Be "$top on $Br main$bottom"
        Show-Style framework @{ Venv = '.venv'; Branch = 'main' } | Should -Be "$top (.venv) on $Br main$bottom"
        Show-Style framework @{ Took = '1m5s'; Jobs = 1 } | Should -Be "$top 1m5s 1 job$bottom"
        Show-Style framework @{ Path = '' } | Should -Be "$Tl$Hz$Hz @ WIN11 (sam)$bottom"
    }
    It 'S3 framework shows a failure in the arrow: the exit code, or ! without one' {
        $top = "$Tl$Hz$Hz ~\src\app @ WIN11 (sam)"
        Show-Style framework @{ Ok = $false; Code = 3 } | Should -Be "$top<NL>$Bl$Hz[3]> "
        Show-Style framework @{ Ok = $false; Code = 0 } | Should -Be "$top<NL>$Bl$Hz[!]> "
        Show-Style framework @{ Ok = $true; Code = 3 } | Should -Be "$top<NL>$Bl$Hz> "
    }
    It 'S4 framework uses the bash colors, and a red frame and user when elevated' {
        $raw = Show-StyleRaw framework @{ Branch = 'main'; Venv = '.venv' }
        $raw | Should -Match ('^' + [regex]::Escape("<ESC>[38;5;39m$Tl$Hz$Hz <ESC>[38;5;10m~\src\app <ESC>[38;5;220m@ WIN11 <ESC>[38;5;51m(sam)"))
        $raw | Should -Match ([regex]::Escape(" <ESC>[38;5;39m(<ESC>[38;5;10m.venv<ESC>[38;5;39m)"))
        $raw | Should -Match ([regex]::Escape(" <ESC>[38;5;39mon <ESC>[38;5;220m$Br main"))
        $raw | Should -Match ([regex]::Escape("`n<ESC>[38;5;39m$Bl$Hz><ESC>[0m ") + '$')
        $admin = Show-StyleRaw framework @{ Admin = $true }
        $admin | Should -Match ('^' + [regex]::Escape("<ESC>[38;5;9m$Tl$Hz$Hz "))
        $admin | Should -Match ([regex]::Escape('<ESC>[38;5;9m(sam)'))
        $admin | Should -Match ([regex]::Escape("`n<ESC>[38;5;9m$Bl$Hz>"))
    }
    It 'S5 minimal shows the path, branch and failure only' {
        Show-Style minimal @{ Venv = '.venv'; Branch = 'main'; Took = '12s'; Jobs = 1 } | Should -Be '~\src\app (main) > '
        Show-Style minimal @{ Ok = $false; Code = 3 } | Should -Be '~\src\app [3] > '
        Show-Style minimal @{ Admin = $true } | Should -Be '~\src\app # '
        Show-Style minimal @{ Path = '' } | Should -Be '> '
        # The path turns red after a failure, as user@HOST does in classic.
        $part = @{ Ok = $true; Admin = $false; User = 'sam'; Computer = 'WIN11'; Path = '~\src\app'
            Venv = ''; Branch = ''; Took = ''; Jobs = 0; Code = 0; Location = 'C:\src\app'; Nested = 0 }
        foreach ($ok in $true, $false) {
            $part.Ok = $ok
            $first = @(Write-ProfilePrompt -Style minimal -Part $part 6>&1)[0]
            "$($first.MessageData)" | Should -Be '~\src\app'
            $first.MessageData.ForegroundColor | Should -Be $(if ($ok) { 'Cyan' } else { 'Red' })
        }
    }
    It 'S6 off draws PowerShell''s own prompt, with a > per nested level' {
        Show-Style off @{} | Should -Be 'PS C:\src\app> '
        Show-Style off @{ Nested = 1; Location = 'HKLM:\SOFTWARE' } | Should -Be 'PS HKLM:\SOFTWARE>> '
        Show-Style off @{ Admin = $true; Ok = $false; Code = 3; Branch = 'main' } | Should -Be 'PS C:\src\app> '
    }
    It 'S7 an unknown style draws classic' {
        Show-Style fancy @{} | Should -Be (Show-Style classic @{})
        Show-Style '' @{} | Should -Be (Show-Style classic @{})
    }
    It 'S8 the prompt keeps the folder report first and sets PSReadLine for each style' {
        $repo = Join-Path $TestDrive 'stylerepo'
        New-Item -ItemType Directory -Path "$repo\.git" -Force | Out-Null
        Set-Content -LiteralPath "$repo\.git\HEAD" -Value 'ref: refs/heads/main'
        $out = Invoke-Child @"
Import-Module PSReadLine
. '$ProfilePath'
Remove-Item Env:VIRTUAL_ENV, Env:VIRTUAL_ENV_PROMPT -ErrorAction SilentlyContinue
`$env:WT_SESSION = '00000000-0000-0000-0000-000000000000'
Set-Location -LiteralPath '$repo'
function Last { ([string](@(prompt 6>&1)[-1])).Replace([string][char]27, '<ESC>').Replace("``n", '<NL>') -replace '<ESC>\[[0-9;]*m', '' }
function Opt { `$o = Get-PSReadLineOption; '[' + (`$o.PromptText -join '|') + '] ' + `$o.ExtraPromptLineCount }
foreach (`$admin in `$false, `$true) {
    `$ProfileIsAdmin = `$admin
    foreach (`$style in 'classic', 'framework', 'minimal', 'off') { `$ProfilePromptStyle = `$style; Last; Opt }
}
"@
        $osc = "<ESC>]9;9;`"$repo`"<ESC>\"
        $out | Should -Be @(
            "$osc > ", '[> ] 0'
            "$osc<NL>$Bl$Hz> ", '[> ] 1'
            "$osc > ", '[> ] 0'
            "${osc}PS $repo> ", '[> ] 0'
            "$osc # ", '[# ] 0'
            "$osc<NL>$Bl$Hz> ", '[> ] 1'
            "$osc # ", '[# ] 0'
            "${osc}PS $repo> ", '[> ] 0'
        )
    }
    It 'S9 the prompt passes the real parts to the style' {
        $repo = Join-Path $TestDrive 'stylerepo2'
        New-Item -ItemType Directory -Path "$repo\.git" -Force | Out-Null
        Set-Content -LiteralPath "$repo\.git\HEAD" -Value 'ref: refs/heads/feature/x'
        $out = Invoke-Child @"
Import-Module PSReadLine
. '$ProfilePath'
Remove-Item Env:VIRTUAL_ENV, Env:VIRTUAL_ENV_PROMPT, Env:WT_SESSION -ErrorAction SilentlyContinue
`$ProfileIsAdmin = `$false
`$ProfilePromptStyle = 'framework'
Set-Location -LiteralPath '$repo'
function Show { ((@(prompt 6>&1) | ForEach-Object { "`$_" }) -join '').Replace("``n", '<NL>') -replace "`$([char]27)\[[0-9;]*m", '' }
`$start = [datetime]'2026-01-01T00:00:00'
Add-History -InputObject ([pscustomobject]@{ CommandLine = 'x'; ExecutionStatus = 'Completed'; StartExecutionTime = `$start; EndExecutionTime = `$start.AddSeconds(12) })
`$env:VIRTUAL_ENV = 'C:\work\.venv'
Show
cmd /c exit 3
Show
cmd /c exit 0
Get-Item -LiteralPath '$repo\missing' -ErrorAction SilentlyContinue
Show
"@
        $shown = if ($repo.StartsWith($HOME.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { '~' + $repo.Substring($HOME.TrimEnd('\').Length) } else { $repo }
        $top = "$Tl$Hz$Hz $shown @ $env:COMPUTERNAME ($env:USERNAME) (.venv) on $Br feature/x 12s"
        $out | Should -Be @("$top<NL>$Bl$Hz> ", "$top<NL>$Bl$Hz[3]> ", "$top<NL>$Bl$Hz[!]> ")
    }
    It 'S10 promptstyle NAME switches the session and says how to keep it' {
        $saved = $ProfilePromptStyle
        try {
            $said = promptstyle framework
            $ProfilePromptStyle | Should -Be 'framework'
            "$said" | Should -Match ([regex]::Escape("`$ProfilePromptStyle = 'framework'"))
            "$said" | Should -Match '90-local\.ps1'
            { promptstyle fancy } | Should -Throw -ErrorId 'ParameterArgumentValidationError,promptstyle'
            $ProfilePromptStyle | Should -Be 'framework'
        }
        finally { $global:ProfilePromptStyle = $saved }
    }
    It 'S11 promptstyle alone draws each style and marks the current one' {
        $saved = $ProfilePromptStyle
        try {
            $global:ProfilePromptStyle = 'minimal'
            # Put back the line breaks Write-Host adds after each record without -NoNewline.
            $text = (@(promptstyle 6>&1) | ForEach-Object {
                    "$_" + $(if ($_.MessageData -is [Management.Automation.HostInformationMessage] -and -not $_.MessageData.NoNewLine) { "`n" })
                }) -join '' -replace "$Esc\[[0-9;]*m", ''
            foreach ($name in 'classic', 'framework', 'minimal', 'off') { $text | Should -Match "(?m)^$name\b" }
            $text | Should -Match '(?m)^minimal \(current\)'
            $text | Should -Not -Match '(?m)^classic \(current\)'
            $text | Should -Match ([regex]::Escape("$Tl$Hz$Hz ~\src\app @ HOST (user) on $Br main"))
            $text | Should -Match ([regex]::Escape('user@HOST ~\src\app (main)'))
            $text | Should -Match ([regex]::Escape('PS C:\src\app> '))
        }
        finally { $global:ProfilePromptStyle = $saved }
    }
    It 'S12 completes the style names' {
        @(Get-Completion 'promptstyle ') | Sort-Object | Should -Be @('classic', 'framework', 'minimal', 'off')
        Get-Completion 'promptstyle fr' | Should -Be 'framework'
    }
}

Describe 'Tab glow' {
    BeforeAll {
        # A child session in Windows Terminal with no folder report (Env: has
        # no path), so prompt returns only alert codes and the ending. Codes
        # are shown as {CODE}, BEL as <BEL>.
        $script:GlowSetup = @'
Import-Module PSReadLine
. 'PROFILE'
$env:WT_SESSION = 'test'
Remove-Item Env:TERM_PROGRAM, Env:VIRTUAL_ENV -ErrorAction SilentlyContinue
$ProfileIsAdmin = $false
$WarningPreference = 'Stop'
Set-Location Env:
function Esc([string]$Text) { $Text.Replace("`e]", '{').Replace("`e\", '}').Replace("`a", '<BEL>') }
function P { Esc ([string](@(prompt 6>$null)[-1])) }
function G { Esc ((@(tabglow @args 6>&1) | ForEach-Object { "$_" }) -join '') }
function C { Esc ((@(color @args 6>&1) | ForEach-Object { "$_" }) -join '') }
function Took([double]$Seconds, [string]$Status = 'Completed') {
    $start = [datetime]'2026-01-01T00:00:00'
    Add-History -InputObject ([pscustomobject]@{ CommandLine = 'x'; ExecutionStatus = $Status; StartExecutionTime = $start; EndExecutionTime = $start.AddSeconds($Seconds) })
}
function State {
    $latest = (Get-History -Count 1).Id
    '{0}|{1}|{2}|{3}' -f $ProfileTabColor, $ProfileTabGlowActive, ($null -ne $latest -and $ProfileTabAlertLastEvaluatedHistoryId -eq $latest), $ProfileTabAlertPending
}
'@.Replace('PROFILE', $ProfilePath)
        function Invoke-Glow([string]$Body) { Invoke-Child ($GlowSetup + "`n" + $Body) }
        $script:A = '{4;264;rgb:FF/B0/00}'
        $script:Cy = '{4;264;rgb:00/D7/FF}'
        $script:R = '{104;264}'
        $script:Rb = '{4;264;rgb:15/65/C0}'
        $script:E = ' > '
    }
    It 'formats OSC codes as ESC ] ... ST, keeping hex case' {
        $esc = [char]27
        ConvertTo-ProfileOsc '4;264;FFb000', '104;264' | Should -BeExactly @("$esc]4;264;rgb:FF/b0/00$esc\", "$esc]104;264$esc\")
    }
    It 'is off by default and starts with empty state' {
        Invoke-Glow @'
"$ProfileTabAlertSeconds/$ProfileTabAlertOnFailure/$ProfileTabAlertOnInput/$ProfileTabAlertBell"
State
Took 100; P
cmd /c exit 1
P
State
'@ | Should -Be @('0/False/False/False', '|False|False|none', $E, $E, '|False|True|none')
    }
    It 'alerts from the threshold up, clears at the next prompt and never reactivates an entry' {
        Invoke-Glow @'
$ProfileTabAlertSeconds = 15
Took 14.999; P
Took 15; P
P
Took 20; P
Took 20; P
P
$ProfileTabAlertSeconds = 0.5
Took 0.5; P
P
'@ | Should -Be @($E, "$A$E", "$R$E", "$A$E", "$A$E", "$R$E", "$A$E", "$R$E")
    }
    It 'ignores the threshold <_> without warnings' -ForEach @(
        '0', '-1', "'15'", "'abc'", '$null', '$true', '[double]::NaN', '[double]::PositiveInfinity',
        '[double]::NegativeInfinity', '@(15)', '$null; Remove-Variable ProfileTabAlertSeconds -Scope Global'
    ) {
        Invoke-Glow "`$ProfileTabAlertSeconds = $_`nTook 100; P`nState" | Should -Be @($E, '|False|True|none')
    }
    It 'accepts the threshold <_>' -ForEach '15', '0.5', '[decimal]2', '[long]3', '[float]1.5', '[byte]4' {
        Invoke-Glow "`$ProfileTabAlertSeconds = $_`nTook 100; P`nP" | Should -Be @("$A$E", "$R$E")
    }
    It 'falls back to the default for the switch value <_>' -ForEach "'true'", '1', '$null', "'False'", '@($true)' {
        Invoke-Glow @"
`$ProfileTabAlertSeconds = 15
`$ProfileTabAlertOnFailure = $_
`$ProfileTabAlertBell = $_
Took 20; P
"@ | Should -Be "$A$E"
    }
    It 'limits alerts to failures, judged by $? and never by an old exit code' {
        Invoke-Glow @'
$ProfileTabAlertSeconds = 15
$ProfileTabAlertOnFailure = $true
Took 20; P
Took 20; Get-Item -LiteralPath Env:\NoSuchGlowVariable -ErrorAction SilentlyContinue; P
Took 10; Get-Item -LiteralPath Env:\NoSuchGlowVariable -ErrorAction SilentlyContinue; P
cmd /c exit 3
Took 20; P
Took 20; cmd /c exit 1; P
'@ | Should -Be @($E, "$A$E", "$R$E", $E, "$A$E")
    }
    It 'adds BEL to alert events only' {
        Invoke-Glow @'
$ProfileTabAlertBell = $true
Took 100; P
$ProfileTabAlertSeconds = 15
Took 100; P
P
G
G
G off
G off
'@ | Should -Be @($E, "$A<BEL>$E", "$R$E", "$A<BEL>", "$A<BEL>", $R, '')
    }
    It 'evaluates each finished history entry once and skips stopped ones' {
        Invoke-Glow @'
$ProfileTabAlertSeconds = 15
P
State
Took 20 Stopped; P
State
Took 20 Running; P
Took 20 Failed; P
P
P
$ProfileTabAlertSeconds = 0
Took 20; P
$ProfileTabAlertSeconds = 15
P
Clear-History; P
Took 20; P
'@ | Should -Be @($E, '|False|False|none', $E, '|False|True|none', $E, "$A$E", "$R$E", $E, $E, $E, $E, "$A$E")
    }
    It 'tabglow shows the alert until the prompt after the next command, and off suppresses one prompt' {
        Invoke-Glow @'
G
State
@(tabglow 6>$null).Count
P
State
P
G off
State
$ProfileTabAlertSeconds = 15
Took 20; P
State
Took 20; P
G off
G
Took 20; P
P
G; G off
Took 20; P
G off; G
Took 20; P
P
'@ | Should -Be @($A, '|True|False|keep', '0', $E, '|True|False|none', "$R$E", '', '|False|False|suppress',
            $E, '|False|True|none', "$A$E", $R, $A, $E, "$R$E", $A, $R, $E, '', $A, $E, "$R$E")
    }
    It 'tabglow rejects other arguments before writing or changing anything' {
        Invoke-Glow @'
G
foreach ($a in @('on'), @('off', 'extra'), @(''), @('-x'), @(1)) {
    $out = try { tabglow @a 6>&1; 'no error' } catch { "error: $($_.Exception.Message -like '*tabglow*')" }
    "$out"
}
State
G OFF
'@ | Should -Be @($A, 'error: True', 'error: True', 'error: True', 'error: True', 'error: True', '|True|False|keep', $R)
    }
    It 'a 20-second command ending with <Op> decides the next prompts' -ForEach @(
        # Discovery runs before BeforeAll, so the data spells out the codes.
        @{ Op = 'tabglow'; Bells = 1; Next = @(' > ', '{104;264} > '); Restore = '{104;264}' }
        @{ Op = 'tabglow off'; Bells = 0; Next = @(' > ', ' > '); Restore = '{104;264}' }
        @{ Op = 'color blue'; Bells = 0; Next = @(' > ', ' > '); Restore = '{4;264;rgb:15/65/C0}' }
        @{ Op = 'color reset'; Bells = 0; Next = @(' > ', ' > '); Restore = '{104;264}' }
    ) {
        Invoke-Glow @"
`$ProfileTabAlertSeconds = 15
`$ProfileTabAlertBell = `$true
Took 20; ([regex]::Matches((Esc "`$($Op 6>&1)"), '<BEL>')).Count
P; P
Took 20; P; P
"@ | Should -Be @("$Bells", $Next[0], $Next[1], "$A<BEL>$E", "$($Restore)$E")
    }
    It 'saves the color choice, uses cyan only for an exact amber tab and restores the saved color' {
        Invoke-Glow @'
C FFB000
$ProfileTabColor
G
P; P
$null = C '#ffb000'; G; color | Out-Null; P; P
C FFB001 | Out-Null; G
C amber | Out-Null; $ProfileTabColor; G; P; P
C blue; G; $null = C reset; State; P
G; try { color mauve } catch { 'rejected' }; State
'@ | Should -Be @('{4;264;rgb:FF/B0/00}', 'FFB000', $Cy, $E, '{4;264;rgb:FF/B0/00} > ',
            $Cy, $E, '{4;264;rgb:ff/b0/00} > ', $A, '8A5A00', $A, $E, '{4;264;rgb:8A/5A/00} > ',
            $Rb, $A, '|False|False|suppress', $E, $A, 'rejected', '|True|False|keep')
    }
    It 'puts the alert before the folder report and leaves the visible prompt alone' {
        Invoke-Glow @"
Set-Location -LiteralPath '$TestDrive'
function Shown { `$all = @(prompt 6>&1); `$script:Returned = [string]`$all[-1]; (`$all | Select-Object -SkipLast 1 | ForEach-Object { "`$_" }) -join '' }
Took 20
`$before = Shown
`$ProfileTabAlertSeconds = 15
Took 20
`$after = Shown
Esc `$Returned
`$after -eq `$before
"@ | Should -Be @("$A{9;9;`"$TestDrive`"}$E", 'True')
    }
    It 'does nothing for alerts while <Name>, then resumes' -ForEach @(
        @{ Name = 'in VS Code'; Exclude = "`$env:TERM_PROGRAM = 'vscode'" }
        @{ Name = 'outside Windows Terminal'; Exclude = "`$env:WT_SESSION = ''" }
    ) {
        Invoke-Glow @"
`$ProfileTabAlertSeconds = 15
`$ProfileTabAlertBell = `$true
Took 20; P
$Exclude
G
G off
State
Took 20; P
P
State
`$env:WT_SESSION = 'test'; Remove-Item Env:TERM_PROGRAM -ErrorAction SilentlyContinue
P
P
"@ | Should -Be @("$A<BEL>$E", '', '', '|True|True|none', $E, $E, '|True|False|none', "$A<BEL>$E", "$R$E")
    }
    It 'color still updates the state in VS Code' {
        Invoke-Glow @'
$ProfileTabAlertSeconds = 15
G
$env:TERM_PROGRAM = 'vscode'
C blue
State
Remove-Item Env:TERM_PROGRAM
P
Took 20; P
P
'@ | Should -Be @($A, $Rb, '1565C0|False|False|suppress', $E, "$A$E", "$Rb$E")
    }
    It 'leaves the state alone in a nested prompt' {
        Invoke-Glow @'
$ProfileTabAlertSeconds = 15
G
Took 20
& { $NestedPromptLevel = 1; P }
State
P
'@ | Should -Be @($A, $E, '|True|False|keep', $E)
    }
    It 'reload restores setting defaults, reapplies snippets, keeps state and writes nothing' {
        $dir = Join-Path $TestDrive "glowreload$([guid]::NewGuid().ToString('n'))"
        New-Item -ItemType Directory -Path "$dir\profile.d" -Force | Out-Null
        Copy-Item -LiteralPath $ProfilePath, (Join-Path $Root 'profile-completion.ps1') -Destination $dir
        Set-Content -LiteralPath "$dir\profile.d\90-local.ps1" -Value '$ProfileTabAlertSeconds = 15'
        Invoke-Glow @"
`$loaded = @(. '$dir\profile.ps1' *>&1 6>&1) -join ''
`$loaded.Contains([string][char]27)
`$ProfileTabAlertSeconds
`$ProfileTabAlertBell = `$true; `$ProfileTabAlertOnFailure = `$true
G
`$loaded = @(. '$dir\profile.ps1' *>&1 6>&1) -join ''
`$loaded.Contains([string][char]27)
`$ProfileIsAdmin = `$false
"`$ProfileTabAlertSeconds/`$ProfileTabAlertBell/`$ProfileTabAlertOnFailure"
State
P
P
Set-Content -LiteralPath '$dir\profile.d\95-glow.ps1' -Value 'tabglow'
Esc (@(. '$dir\profile.ps1' 6>&1) -join '')
"@ | Should -Be @('False', '15', "$A<BEL>", 'False', '15/False/False', '|True|False|keep', $E, "$R$E", $A)
    }
    It 'leaves glow to the Markdown renderer' {
        $bin = Join-Path $TestDrive 'glowbin'
        New-Item -ItemType Directory -Path $bin -Force | Out-Null
        Set-Content -LiteralPath "$bin\glow.exe" -Value ''
        Invoke-Child @"
Import-Module PSReadLine
. '$ProfilePath'
`$env:PATH = '$bin;' + `$env:PATH
(Get-Command glow).CommandType
(Get-Command tabglow).CommandType
"@ | Should -Be @('Application', 'Function')
    }
    Context 'SSH config name question' {
        BeforeAll {
            function Esc([string]$Text) { $Text.Replace("`e]", '{').Replace("`e\", '}').Replace("`a", '<BEL>') }
        }
        BeforeEach {
            $saved = @{}
            foreach ($variable in 'ProfileTabColor', 'ProfileTabGlowActive', 'ProfileTabAlertPending', 'ProfileTabAlertLastEvaluatedHistoryId',
                'ProfileTabAlertSeconds', 'ProfileTabAlertOnFailure', 'ProfileTabAlertOnInput', 'ProfileTabAlertBell') {
                $saved[$variable] = Get-Variable -Name $variable -Scope Global -ValueOnly
            }
            $savedEnv = $env:WT_SESSION, $env:TERM_PROGRAM
            $env:WT_SESSION = 'test'
            $env:TERM_PROGRAM = $null
            $global:ProfileTabColor = $null
            $global:ProfileTabGlowActive = $false
            $global:ProfileTabAlertPending = 'none'
            $global:ProfileTabAlertOnInput = $true
            $global:ProfileTabAlertBell = $false
            $script:Config = Join-Path $TestDrive "$([guid]::NewGuid().ToString('n'))\config"
            $script:GlowKey = Join-Path $TestDrive 'glowkey'
            $script:Events = [Collections.Generic.List[string]]::new()
            $script:Answers = [Collections.Generic.Queue[string]]::new()
            Mock Get-ProfileSshSetting { @{ hostname = '10.0.0.5'; user = 'ops'; port = '22'; identityfile = @([IO.Path]::GetFullPath($GlowKey)) } }
            Mock Write-Host { $Events.Add((Esc "$Object")) }
            Mock Read-Host {
                $Events.Add('read')
                $answer = $Answers.Dequeue()
                if ($answer -eq '^C') { throw 'interrupted' }
                $answer
            }
        }
        AfterEach {
            foreach ($variable in $saved.Keys) { Set-Variable -Name $variable -Scope Global -Value $saved[$variable] }
            $env:WT_SESSION, $env:TERM_PROGRAM = $savedEnv
        }
        It 'shows the alert from the first question until <Name>' -ForEach @(
            @{ Name = 'a name is accepted'; Replies = @('lab5'); Reads = 1; Written = $true }
            @{ Name = 'retries end in a name'; Replies = @('web01', 'bad name', 'lab5'); Reads = 3; Written = $true }
            @{ Name = 'the question is skipped'; Replies = @('-'); Reads = 1; Written = $false }
        ) {
            [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Config))
            [IO.File]::WriteAllText($Config, "Host web01`n    HostName web01.lab.example`n")
            foreach ($answer in $Replies) { $Answers.Enqueue($answer) }
            $null = Add-ProfileSshConfigHost -Target ops@10.0.0.5 -IdentityFile $GlowKey -ConfigPath $Config
            $Events | Should -Be (@('{4;264;rgb:FF/B0/00}') + @('read') * $Reads + '{104;264}')
            ([IO.File]::ReadAllText($Config) -match 'Host lab5') | Should -Be $Written
        }
        It 'restores the display when the question is interrupted' {
            $Answers.Enqueue('^C')
            { Add-ProfileSshConfigHost -Target ops@10.0.0.5 -IdentityFile $GlowKey -ConfigPath $Config } | Should -Throw 'interrupted'
            $Events | Should -Be @('{4;264;rgb:FF/B0/00}', 'read', '{104;264}')
            [IO.File]::Exists($Config) | Should -BeFalse
        }
        It 'restores a saved color and rings once with BEL' {
            $global:ProfileTabColor = '1565C0'
            $global:ProfileTabAlertBell = $true
            'bad name', '-' | ForEach-Object { $Answers.Enqueue($_) }
            $null = Add-ProfileSshConfigHost -Target ops@10.0.0.5 -IdentityFile $GlowKey -ConfigPath $Config
            $Events | Should -Be @('{4;264;rgb:FF/B0/00}<BEL>', 'read', 'read', '{4;264;rgb:15/65/C0}')
        }
        It 'keeps an existing <Color> highlight and writes only BEL (<Bell>)' -ForEach @(
            @{ Color = 'amber'; Saved = $null; Bell = $false }
            @{ Color = 'amber'; Saved = $null; Bell = $true }
            @{ Color = 'cyan'; Saved = 'FFB000'; Bell = $false }
            @{ Color = 'cyan'; Saved = 'FFB000'; Bell = $true }
        ) {
            $global:ProfileTabColor = $Saved
            $global:ProfileTabGlowActive = $true
            $global:ProfileTabAlertPending = 'keep'
            $global:ProfileTabAlertBell = $Bell
            'bad name', 'lab5' | ForEach-Object { $Answers.Enqueue($_) }
            $null = Add-ProfileSshConfigHost -Target ops@10.0.0.5 -IdentityFile $GlowKey -ConfigPath $Config
            $Events | Should -Be (@(if ($Bell) { '<BEL>' }) + 'read', 'read')
            "$global:ProfileTabColor|$global:ProfileTabGlowActive|$global:ProfileTabAlertPending" | Should -Be "$Saved|True|keep"
        }
        It 'keeps the pending decision <_> and the inactive state' -ForEach 'suppress', 'none' {
            $global:ProfileTabAlertPending = $_
            $Answers.Enqueue('-')
            $null = Add-ProfileSshConfigHost -Target ops@10.0.0.5 -IdentityFile $GlowKey -ConfigPath $Config
            "$global:ProfileTabColor|$global:ProfileTabGlowActive|$global:ProfileTabAlertPending" | Should -Be "|False|$_"
        }
        It 'writes nothing when <Name>' -ForEach @(
            @{ Name = 'input alerts are off'; Setup = { $global:ProfileTabAlertOnInput = $false } }
            @{ Name = 'the setting is not a Boolean'; Setup = { $global:ProfileTabAlertOnInput = 'true' } }
            @{ Name = 'in VS Code'; Setup = { $env:TERM_PROGRAM = 'vscode' } }
            @{ Name = 'outside Windows Terminal'; Setup = { $env:WT_SESSION = $null } }
        ) {
            & $Setup
            $global:ProfileTabAlertBell = $true
            $Answers.Enqueue('lab5')
            $null = Add-ProfileSshConfigHost -Target ops@10.0.0.5 -IdentityFile $GlowKey -ConfigPath $Config
            $Events | Should -Be 'read'
        }
        It 'writes nothing when -Name means no question' {
            $null = Add-ProfileSshConfigHost -Target ops@10.0.0.5 -IdentityFile $GlowKey -ConfigPath $Config -Name lab5
            $Events | Should -BeNullOrEmpty
        }
    }
}

Describe 'Names' {
    It '<_> resolves to the profile function' -ForEach $FunctionNames {
        (Get-Command -Name $_).CommandType | Should -Be 'Function'
    }
    It 'no profile function shares a name with a built-in alias' {
        $aliases = Invoke-Child 'Get-Alias | ForEach-Object Name'
        $FunctionNames | Where-Object { $aliases -contains $_ } | Should -BeNullOrEmpty
    }
    It 'leaves gl as Get-Location and makes curl the real curl.exe' {
        (Get-Command gl).Definition | Should -Be 'Get-Location'
        Invoke-Child "Import-Module PSReadLine; . '$ProfilePath'; (Get-Command curl).CommandType" |
            Select-Object -Last 1 | Should -Be 'Application'
        (Get-Command which).Definition | Should -Be 'Get-Command'
    }
}

Describe 'Files and search' {
    BeforeAll {
        $script:Dir = Join-Path $TestDrive 'files'
        New-Item -ItemType Directory -Path $Dir, "$Dir\sub", "$Dir\big" | Out-Null
        1..25 | ForEach-Object { "line $_ alpha" } | Set-Content "$Dir\a.log"
        @('Error one', 'ok', 'ERROR two') | Set-Content "$Dir\b.log"
        'deep TODO here' | Set-Content "$Dir\sub\c.txt"
        [IO.File]::WriteAllBytes("$Dir\big\blob.bin", (New-Object byte[] (2MB)))
        (Get-Item "$Dir\a.log").LastWriteTime = (Get-Date).AddDays(-2)
        (Get-Item "$Dir\b.log").LastWriteTime = (Get-Date).AddDays(-1)
        Push-Location $Dir
    }
    AfterAll { Pop-Location }

    It 'grep matches files, case-insensitively by default' {
        (grep error *.log).Line | Should -Be @('Error one', 'ERROR two')
    }
    It 'grep -s is case-sensitive and -v inverts' {
        (grep -s ERROR b.log).Line | Should -Be 'ERROR two'
        (grep -v error b.log).Line | Should -Be 'ok'
    }
    It 'grep -r searches subfolders' {
        (grep -r TODO).Line | Should -Be 'deep TODO here'
    }
    It 'delivers matching log lines before the producer finishes' {
        $seen = [System.Collections.Generic.List[string]]::new()
        & {
            'starting'
            'ERROR one'
            if ($seen.Count -ne 1) { throw 'First match was buffered' }
            'ERROR two'
        } | grep ERROR | ForEach-Object { $seen.Add($_.Line) }
        $seen.ToArray() | Should -Be @('ERROR one', 'ERROR two')
    }
    It 'grep matches the displayed lines of piped objects' {
        $lines = (Get-ChildItem | grep 'log$').Line
        $lines.Count | Should -Be 2
        $lines[0] | Should -Match 'a\.log$'
    }
    It 'ff finds files by part of the name' {
        ff c.tx | Should -Be (Join-Path $Dir 'sub\c.txt')
    }
    It 'lt lists newest first' {
        (lt *.log).Name | Should -Be @('b.log', 'a.log')
    }
    It 'head and tail read files and pipelines' {
        head -n 2 a.log | Should -Be @('line 1 alpha', 'line 2 alpha')
        @(head a.log).Count | Should -Be 10
        tail -n 1 a.log | Should -Be 'line 25 alpha'
        1..100 | head -n 3 | Should -Be @(1, 2, 3)
        1..100 | tail -n 2 | Should -Be @(99, 100)
    }
    It 'tail -f follows with Get-Content -Wait' {
        Mock Get-Content { 'followed' } -ParameterFilter { $Wait }
        tail -f a.log | Should -Be 'followed'
        Should -Invoke Get-Content -Times 1 -Exactly -ParameterFilter { $Wait -and $Tail -eq 10 }
    }
    It 'wc counts lines, words, and characters' {
        $r = wc a.log b.log
        $r[0].Lines | Should -Be 25
        $r[0].Words | Should -Be 75
        $r[1].Lines | Should -Be 3
        (Get-Content a.log | wc).Lines | Should -Be 25
    }
    It 'du sorts folders by size' {
        $r = du
        $r[0].Name | Should -Be 'big'
        $r[0].SizeMB | Should -Be 2
    }
    It 'du orders small files by bytes when their displayed sizes tie' {
        $folder = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'small files')
        [IO.File]::WriteAllBytes((Join-Path $folder.FullName 'a-small'), (New-Object byte[] 2048))
        [IO.File]::WriteAllBytes((Join-Path $folder.FullName 'z-larger'), (New-Object byte[] 40960))
        $rows = du $folder.FullName
        $rows.Name | Should -Be @('z-larger', 'a-small')
        $rows.SizeMB | Should -Be @(0, 0)
    }
    It 'open sends paths to Invoke-Item and URLs to Start-Process' {
        Mock Invoke-Item { }
        Mock Start-Process { }
        open .
        open 'report[1].txt'
        open 'https://example.com'
        Should -Invoke Invoke-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq '.' }
        Should -Invoke Invoke-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq 'report[1].txt' }
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'https://example.com' }
    }
    It 'open sends the URI <_> to its registered handler' -ForEach 'mailto:user@example.test', 'ms-settings:display' {
        $uri = $_
        Mock Invoke-Item { }
        Mock Start-Process { }
        open $uri
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq $uri }
        Should -Invoke Invoke-Item -Times 0 -Exactly
    }
    It 'open treats <_> as a path' -ForEach 'C:\foo', 'D:bar', 'HKLM:\SOFTWARE', 'Env:PATH', 'FileSystem::C:\foo' {
        $path = $_
        Mock Invoke-Item { }
        Mock Start-Process { }
        open $path
        Should -Invoke Invoke-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq $path }
        Should -Invoke Start-Process -Times 0 -Exactly
    }
    It 'touch creates and updates a literal bracketed name beside a wildcard match' {
        $folder = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'touch-literal')
        $sibling = Join-Path $folder.FullName 'name1.txt'
        $literal = Join-Path $folder.FullName 'name[1].txt'
        $old = [datetime]'2020-01-01'
        Set-Content -LiteralPath $sibling -Value 'sibling'
        [IO.File]::SetLastWriteTime($sibling, $old)
        touch $literal
        [IO.File]::Exists($literal) | Should -BeTrue
        [IO.File]::SetLastWriteTime($literal, $old)
        touch $literal
        [IO.File]::GetLastWriteTime($literal) | Should -BeGreaterThan $old
        [IO.File]::GetLastWriteTime($sibling) | Should -Be $old
        @(Get-ChildItem -LiteralPath $folder.FullName).Count | Should -Be 2
    }
    It 'mkcd enters a literal bracketed name even when a wildcard sibling exists' {
        $null = New-Item -ItemType Directory -Path 'build1'
        try {
            mkcd 'build[1]'
            (Get-Location).Path | Should -Be (Join-Path $Dir 'build[1]')
        }
        finally { Set-Location -LiteralPath $Dir }
    }
    It 'mkcd stops before changing location when directory creation fails' {
        Mock Set-Location {}
        { mkcd 'MissingProfileTestDrive:\subdir' } | Should -Throw
        Should -Invoke Set-Location -Times 0 -Exactly
        (Get-Location).Path | Should -Be $Dir
    }
    It 'mcd is mkcd and cd is Enter-Location' {
        (Get-Alias mcd).Definition | Should -Be 'mkcd'
        (Get-Alias cd).Definition | Should -Be 'Enter-Location'
    }
    It 'cd, .., and ... list the folder only when typed at the prompt, and only when they succeed' {
        # A top-level command in -EncodedCommand has CommandOrigin Runspace,
        # as a typed command does; inside Pester every call is Internal.
        $null = New-Item -ItemType Directory -Path 'cdtest\sub\deep\er', 'cdtest\b[1]' -Force
        $null = New-Item -ItemType File -Path 'cdtest\sub\cd-marker.txt', 'cdtest\b[1]\lit-marker.txt' -Force
        $out = Invoke-Child @"
Import-Module PSReadLine
. '$ProfilePath'
Set-Location -LiteralPath '$Dir\cdtest'
cd sub
'== script block'
& { cd ..; cd sub }
(Get-Location).Path
'== missing'
cd ..
cd missing-folder -ErrorAction SilentlyContinue
(Get-Location).Path
'== literal and pipeline'
cd -LiteralPath 'b[1]'
cd ..
Get-Item sub | cd
(Get-Location).Path
'== passthru'
# Piping a folder to Set-Location leaves a provider-qualified location; so does cd.
Set-Location -LiteralPath '$Dir\cdtest\sub'
cd .. -PassThru | ForEach-Object { 'passthru ' + `$_.Path }
'== up two'
Set-Location -LiteralPath '$Dir\cdtest\sub\deep\er'
...
'== up one'
..
'== quiet in a script block'
Set-Location -LiteralPath '$Dir\cdtest\sub\deep\er'
& { ..; ... }
(Get-Location).Path
'== off'
`$ProfileCdList = `$false
cd sub
..
'== end'
"@
        $text = $out -join "`n"
        $part = { param($from, $to) ($text -split [regex]::Escape($from))[1] -split [regex]::Escape($to) | Select-Object -First 1 }
        ($text -split '== script block')[0] | Should -Match 'cd-marker\.txt'
        $block = & $part '== script block' '== missing'
        $block | Should -Not -Match 'marker'
        $block | Should -Match ([regex]::Escape("$Dir\cdtest\sub"))
        $missing = & $part '== missing' '== literal and pipeline'
        $missing | Should -Not -Match 'cd-marker'
        $missing | Should -Match ([regex]::Escape("$Dir\cdtest") + '\s*$')
        $literal = & $part '== literal and pipeline' '== passthru'
        $literal | Should -Match 'lit-marker\.txt'
        $literal | Should -Match 'cd-marker\.txt'
        $literal | Should -Match ([regex]::Escape("$Dir\cdtest\sub"))
        & $part '== passthru' '== up two' | Should -Match ([regex]::Escape("passthru $Dir\cdtest"))
        & $part '== up two' '== up one' | Should -Match 'deep'
        & $part '== up one' '== quiet in a script block' | Should -Match 'b\[1\]'
        $quiet = & $part '== quiet in a script block' '== off'
        $quiet | Should -Not -Match 'Directory:'
        $quiet | Should -Match ([regex]::Escape("$Dir\cdtest") + '\s*$')
        & $part '== off' '== end' | Should -Not -Match 'Directory:'
    }
    It 'rm takes -r, -f, -rf, and -fr, and without them is plain Remove-Item' {
        $out = Invoke-Child @"
Import-Module PSReadLine
. '$ProfilePath'
Set-Location -LiteralPath '$Dir'
function New-RmTree([string]`$name) {
    New-Item -ItemType Directory -Path "`$name\deep" -Force | Out-Null
    `$file = New-Item -ItemType File -Path "`$name\deep\locked.txt" -Force
    `$file.Attributes = 'ReadOnly, Hidden'
}
"type `$((Get-Command rm).CommandType) del=`$((Get-Command del).Definition)"
New-RmTree rf1; rm -rf rf1; "rf `$(Test-Path rf1)"
New-RmTree rf2; rm -fr rf2; "fr `$(Test-Path rf2)"
New-RmTree rf3; rm -Rf rf3; "Rf `$(Test-Path rf3)"
New-RmTree rf4; rm -r -f rf4; "r-f `$(Test-Path rf4)"
New-RmTree rf5; rm -r -fo rf5; "r-fo `$(Test-Path rf5)"
New-RmTree rf6; rm -Recurse -Force rf6; "Recurse-Force `$(Test-Path rf6)"
New-RmTree rf7; rm -rf rf7 -WhatIf 6>`$null; "whatif `$(Test-Path rf7)"
New-RmTree rf8; rm -r rf8 -ErrorAction SilentlyContinue; "r-without-f `$(Test-Path rf8\deep\locked.txt)"
New-Item -ItemType File -Path 'plain.txt', 'q[1].tmp', 'q2.tmp' -Force | Out-Null
rm plain.txt; "plain `$(Test-Path plain.txt)"
Get-ChildItem -Filter *.tmp | rm; "pipeline `$(@(Get-ChildItem -Filter *.tmp).Count)"
New-Item -ItemType Directory -Path 'full\sub' -Force | Out-Null
try { rm full -ErrorAction Stop } catch { 'full-error' }
"full `$(Test-Path full)"
try { rm missing-rm-target -rf -ErrorAction Stop } catch { 'missing-error' }
Remove-Item rf7, rf8, full -Recurse -Force -ErrorAction SilentlyContinue
"@
        $out | Should -Contain 'type Function del=Remove-Item'
        foreach ($form in 'rf', 'fr', 'Rf', 'r-f', 'r-fo', 'Recurse-Force') { $out | Should -Contain "$form False" }
        $out | Should -Contain 'whatif True'
        # -r without -f can't delete a hidden, read-only file.
        $out | Should -Contain 'r-without-f True'
        $out | Should -Contain 'plain False'
        $out | Should -Contain 'pipeline 0'
        # Plain rm on a non-empty folder asks first; -NonInteractive can't ask, so it fails and keeps it.
        $out | Should -Contain 'full-error'
        $out | Should -Contain 'full True'
        $out | Should -Contain 'missing-error'
    }
    Context 'rm with several names' {
        BeforeEach {
            $rmDir = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path "$rmDir\d1\sub", "$rmDir\d2\sub"
            foreach ($name in 'a', 'b', 'c', 'x y', '-dash', 'keep.txt', 'q1', 'q[1]') { Set-Content -LiteralPath "$rmDir\$name" -Value 1 }
            Push-Location -LiteralPath $rmDir
        }
        AfterEach { Pop-Location }
        It '<Command> deletes <Gone>' -ForEach @(
            @{ Command = 'rm a b'; Gone = 'a', 'b' }
            @{ Command = 'rm a, b'; Gone = 'a', 'b' }
            @{ Command = 'rm a, b c'; Gone = 'a', 'b', 'c' }
            @{ Command = 'rm a b, c'; Gone = 'a', 'b', 'c' }
            @{ Command = 'rm -rf d1 d2'; Gone = 'd1', 'd2' }
            @{ Command = 'rm d1 d2 -rf'; Gone = 'd1', 'd2' }
            @{ Command = 'rm -r d1 -f d2 a'; Gone = 'a', 'd1', 'd2' }
            @{ Command = 'rm a "x y"'; Gone = 'a', 'x y' }
            @{ Command = 'rm (Get-Item a) (Get-Item b)'; Gone = 'a', 'b' }
            @{ Command = 'rm a .\-dash'; Gone = '-dash', 'a' }
            @{ Command = 'rm a b -WhatIf'; Gone = @() }
            @{ Command = 'rm a missing b -ErrorAction SilentlyContinue'; Gone = 'a', 'b' }
            @{ Command = "'a', 'b' | rm"; Gone = 'a', 'b' }
            @{ Command = 'rm -LiteralPath a, b'; Gone = 'a', 'b' }
            @{ Command = 'rm * -Exclude *.txt, d?, ?dash, q*'; Gone = 'a', 'b', 'c', 'x y' }
            @{ Command = 'rm a -Confirm:$false'; Gone = 'a' }
            # As in bash, brackets in a name are a wildcard: q[1] matches q1.
            # -LiteralPath takes the name as it is.
            @{ Command = "rm 'q[1]'"; Gone = 'q1' }
            @{ Command = "rm -LiteralPath 'q[1]'"; Gone = 'q[1]' }
        ) {
            $before = (Get-ChildItem).Name
            & ([scriptblock]::Create($Command)) 6>$null
            @($before | Where-Object { $_ -notin (Get-ChildItem).Name } | Sort-Object) | Should -Be @($Gone | Sort-Object)
        }
        It '<Command> is refused and deletes nothing' -ForEach @(
            @{ Command = 'rm a -Exlude *.txt'; Message = '*Unknown option -Exlude*' }
            @{ Command = 'rm -Exlude *.txt a'; Message = '*Unknown option -Exlude*' }
            @{ Command = 'rm -rf d1 -Depth 2'; Message = '*Unknown option -Depth*' }
            @{ Command = "rm a $([char]0x2013)Exlude *.txt"; Message = '*Unknown option *Exlude*' }
            @{ Command = 'rm a -Exlude:*.txt'; Message = '*Unknown option -Exlude*' }
            @{ Command = 'rm * -Exclude a b'; Message = '*separate the names with commas*' }
            @{ Command = 'rm -LiteralPath a b'; Message = '*' }
        ) {
            $before = (Get-ChildItem).Name
            { & ([scriptblock]::Create($Command)) } | Should -Throw $Message
            (Get-ChildItem).Name | Should -Be $before
        }
    }
    It 'rm with piped names and typed names reports the piped ones and deletes <Gone>' -ForEach @(
        @{ Gone = @() }
    ) {
        $dir = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $dir
        foreach ($name in 'a', 'b') { Set-Content -LiteralPath "$dir\$name" -Value 1 }
        Push-Location -LiteralPath $dir
        try {
            $errors = @('a' | rm b 2>&1)
            "$($errors[0])" | Should -Match 'cannot be bound'
            @('a', 'b' | Where-Object { -not (Test-Path -LiteralPath $_) }) | Should -Be $Gone
        }
        finally { Pop-Location }
    }
    It 'rm passes -Confirm on to Remove-Item' {
        Mock Remove-Item {}
        rm a -Confirm
        Should -Invoke Remove-Item -Times 1 -Exactly -ParameterFilter { $Confirm -eq $true -and $Path -eq 'a' }
        rm a -Confirm:$false
        Should -Invoke Remove-Item -Times 1 -Exactly -ParameterFilter { -not $Confirm -and $Path -eq 'a' }
    }
    It 'mkcd, touch, .., and ll work together' {
        mkcd new\deeper
        (Get-Location).Path | Should -Be (Join-Path $Dir 'new\deeper')
        touch x.txt, y.txt
        (ll).Name | Should -Be @('x.txt', 'y.txt')
        ...
        (Get-Location).Path | Should -Be $Dir
    }
}

Describe 'System' {
    It 'df shows drive C:' {
        (df | Out-String) | Should -Match 'C:'
    }
    It 'uptime reports days and boot time' {
        uptime | Should -Match '^\d\d:\d\d:\d\d  up \d+ days, \d\d:\d\d  \(booted \d{4}-\d\d-\d\d \d\d:\d\d\)$'
    }
    It 'export rejects <_> before changing any variable' -ForEach @('PFT_EXISTING', '=unnamed') {
        $saved = $env:PFT_EXISTING
        try {
            $env:PFT_EXISTING = 'original'
            $invalid = $_
            { export PFT_EXISTING=changed $invalid } | Should -Throw '*NAME=value*'
            $env:PFT_EXISTING | Should -Be 'original'
        }
        finally { $env:PFT_EXISTING = $saved }
    }
    It 'env, path, and export' {
        (env).Count | Should -Be (Get-ChildItem Env:).Count
        (path)[0].PSObject.Properties.Name | Should -Be @('Exists', 'Scope', 'Duplicate', 'Path')
        export PFT_A=one PFT_B="two words" PFT_C=x=y
        $env:PFT_A | Should -Be 'one'
        $env:PFT_B | Should -Be 'two words'
        $env:PFT_C | Should -Be 'x=y'
        Remove-Item Env:PFT_A, Env:PFT_B, Env:PFT_C
    }
    It 'path marks where each entry comes from, and repeats' {
        $savedPath = $env:PATH
        $machine = @([Environment]::GetEnvironmentVariable('Path', 'Machine') -split ';' | Where-Object { $_ })
        try {
            $env:PATH = (@($machine[0], 'C:\PftSessionOnly', ($machine[0].ToUpperInvariant().TrimEnd('\') + '\')) -join ';')
            $rows = @(path)
            $rows.Scope | Should -Be @('Machine', 'Session', 'Machine')
            $rows.Duplicate | Should -Be @($false, $false, $true)
            $rows[1].Exists | Should -BeFalse
            $env:PATH = '%SystemRoot%\System32'
            (path).Exists | Should -BeTrue
        }
        finally { $env:PATH = $savedPath }
        $saved = @(path -Machine)
        $saved.Count | Should -Be $machine.Count
        $saved.Scope | Select-Object -Unique | Should -Be 'Machine'
        @(path -User | Where-Object Scope -ne 'User') | Should -BeNullOrEmpty
    }
    It 'path suppresses access errors and reports inaccessible entries' {
        $savedPath = $env:PATH
        try {
            $env:PATH = 'PFT_DENIED_PATH'
            $script:PathTestErrorAction = $null
            Mock Test-Path {
                if ($LiteralPath -eq 'PFT_DENIED_PATH') {
                    $script:PathTestErrorAction = $PesterBoundParameters.ErrorAction
                    return $false
                }
                Microsoft.PowerShell.Management\Test-Path @PesterBoundParameters
            }
            $result = @(path 2>&1)
            $result | Should -HaveCount 1
            $result[0].Exists | Should -BeFalse
            $result[0].Path | Should -Be 'PFT_DENIED_PATH'
            $script:PathTestErrorAction | Should -Be 'SilentlyContinue'
        }
        finally { $env:PATH = $savedPath }
    }
    Context 'sysinfo' {
        It 'summarizes the machine without running any program' {
            Mock Get-ProfileToolInfo { }
            $sw = [Diagnostics.Stopwatch]::StartNew()
            $info = sysinfo
            $sw.Elapsed.TotalSeconds | Should -BeLessThan 5
            $info.PSObject.Properties.Name | Should -Be @('Computer', 'Domain', 'User', 'OS', 'Version', 'Build', 'Installed',
                'Booted', 'Uptime', 'RestartPending', 'Model', 'CPU', 'Memory', 'Disks', 'Network', 'PowerShell', 'Terminal',
                'Profile', 'ExecutionPolicy', 'PythonEnv', 'Tools')
            $nt = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
            $info.Build | Should -Be "$($nt.CurrentBuild).$($nt.UBR)"
            $info.OS | Should -Match '^Windows'
            $info.Uptime | Should -Match '^\d+ days, \d\d:\d\d$'
            $info.Memory | Should -Match '^[\d.,]+ GB, [\d.,]+ GB free$'
            $info.Disks | Should -Match 'C: [\d.,]+ of [\d.,]+ GB free'
            $info.PowerShell | Should -Be "$($PSVersionTable.PSVersion)"
            $info.Tools | Should -Be 'sysinfo -Tools adds Python, Git, Node.js, .NET, gh, winget'
            Should -Invoke Get-ProfileToolInfo -Times 0 -Exactly
        }
        It 'reports why a restart is pending, and the active Python environment' {
            Mock Get-ProfileRestartReason { 'Windows Update'; 'computer rename to NEWNAME' }
            $saved = $env:VIRTUAL_ENV
            try {
                $env:VIRTUAL_ENV = 'C:\work\.venv'
                $info = sysinfo
                $info.RestartPending | Should -Be 'yes: Windows Update, computer rename to NEWNAME'
                $info.PythonEnv | Should -Be 'venv C:\work\.venv'
            }
            finally { $env:VIRTUAL_ENV = $saved }
        }
        It '-Tools adds tool versions in place of the hint' {
            Mock Get-ProfileToolInfo { [ordered]@{ Python = '3.13.1  C:\Python\python.exe'; Git = '2.50.0.windows.1' } }
            $info = sysinfo -Tools
            $info.PSObject.Properties.Name[-3..-1] | Should -Be @('PythonEnv', 'Python', 'Git')
            $info.Git | Should -Be '2.50.0.windows.1'
        }
        It 'Get-ProfileRestartReason reads Windows Update, servicing and a pending rename' {
            Mock Test-Path { $LiteralPath -like '*RebootRequired' -or $Path -like '*RebootRequired' }
            Mock Get-ItemProperty { [pscustomobject]@{ ComputerName = if ("$Path" -like '*ActiveComputerName') { 'OLD' } else { 'NEW' } } }
            @(Get-ProfileRestartReason) | Should -Be @('Windows Update', 'computer rename to NEW')
        }
        It 'Get-ProfileToolInfo reports Git as git --version does' {
            if (-not (Get-Command git -CommandType Application -ErrorAction SilentlyContinue)) { Set-ItResult -Skipped -Because 'git is not installed' }
            (Get-ProfileToolInfo).Git | Should -Be ((git --version) -replace '^git version\s+')
        }
        It 'Get-ProfileToolInfo does not run the Microsoft Store python placeholder' {
            Mock Get-Command { }
            Mock Get-Command -ParameterFilter { $Name -eq 'python' } {
                [pscustomobject]@{ Source = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\python.exe' }
            }
            Mock Get-ChildItem { }
            $info = Get-ProfileToolInfo
            $info.Keys | Should -Be @('Python')
            $info.Python | Should -Be 'Store placeholder only (opens the Microsoft Store), not installed'
        }
    }
    Context 'pgrep and pkill' {
        BeforeAll {
            # A unique name, so another run's process can't match.
            $script:ProcName = 'pftest' + [guid]::NewGuid().ToString('n').Substring(0, 8)
            $script:ProcExe = Join-Path $TestDrive "$ProcName.exe"
            Copy-Item "$env:SystemRoot\System32\PING.EXE" $ProcExe
            $script:Proc = Start-Process -FilePath $ProcExe -ArgumentList '-n 120 127.0.0.1' -WindowStyle Hidden -PassThru
            $deadline = [datetime]::Now.AddSeconds(20)
            while (-not (Get-Process -Name $ProcName -ErrorAction SilentlyContinue) -and [datetime]::Now -lt $deadline) { Start-Sleep -Milliseconds 50 }
            if (-not (Get-Process -Name $ProcName -ErrorAction SilentlyContinue)) {
                throw "$ProcName (process $($Proc.Id)) was not found within 20 seconds. Exited: $($Proc.HasExited)"
            }
        }
        AfterAll { Stop-Process -Id $Proc.Id -ErrorAction SilentlyContinue }
        It 'pgrep finds it by part of the name' {
            @((pgrep $ProcName.Substring(1)).Id) | Should -Be @($Proc.Id)
        }
        It 'pkill and pgrep complete process names' {
            Get-Completion 'pkill pftest' | Should -Contain $ProcName
        }
        It 'pkill -WhatIf leaves it running; -Confirm:$false stops it' {
            pkill $ProcName -WhatIf
            Get-Process -Id $Proc.Id -ErrorAction SilentlyContinue | Should -Not -BeNullOrEmpty
            pkill $ProcName -Confirm:$false
            $Proc.WaitForExit(10000) | Should -BeTrue
            Get-Process -Id $Proc.Id -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        }
    }
    It 'admin starts an elevated Terminal in the current folder' {
        Mock Start-Process { }
        Mock Get-Command { [pscustomobject]@{ Name = 'wt.exe' } } -ParameterFilter { $Name -eq 'wt.exe' }
        Push-Location C:\
        try { admin } finally { Pop-Location }
        Push-Location $TestDrive
        try { admin } finally { Pop-Location }
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter {
            $FilePath -eq 'wt.exe' -and $Verb -eq 'RunAs' -and $ArgumentList -eq '-d "C:\."' }
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter {
            $ArgumentList -eq ('-d "{0}"' -f (Get-Item $TestDrive).FullName.TrimEnd('\')) }
    }
    Context 'installdeps' {
        BeforeEach {
            $script:Installed = $null
            Mock Get-Module { $Installed } -ParameterFilter { $ListAvailable -and $Name -eq 'CompletionPredictor' }
            Mock Install-PSResource { }
            Mock Enable-ProfilePredictor { }
        }
        It 'installs the signed module for this user and turns it on' {
            installdeps | Should -Match '^Installed CompletionPredictor\. '
            Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter {
                "$Name" -eq 'CompletionPredictor' -and "$Repository" -eq 'PSGallery' -and "$Scope" -eq 'CurrentUser' -and $AuthenticodeCheck }
            Should -Invoke Enable-ProfilePredictor -Times 1 -Exactly
        }
        It 'does nothing when the module is already there, or with -WhatIf' {
            installdeps -WhatIf | Should -BeNullOrEmpty
            $script:Installed = [pscustomobject]@{ Version = '0.1.1' }
            installdeps | Should -Be 'CompletionPredictor 0.1.1 is already installed.'
            Should -Invoke Install-PSResource -Times 0 -Exactly
            Should -Invoke Enable-ProfilePredictor -Times 0 -Exactly
        }
        It 'stops when the installation fails' {
            Mock Install-PSResource { throw 'bad signature' }
            { installdeps } | Should -Throw 'bad signature'
            Should -Invoke Enable-ProfilePredictor -Times 0 -Exactly
        }
        It 'says so when the module cannot start here' {
            Mock Enable-ProfilePredictor { throw 'no terminal.' }
            installdeps | Should -Be 'Installed CompletionPredictor, but it could not start here: no terminal. Open a new tab.'
        }
    }
    Context 'installdeps CommandNotFound' {
        BeforeAll {
            $Module = 'Microsoft.WinGet.CommandNotFound'
            function Set-Download([string[]]$File) {
                $script:Download = $File
                Mock Save-PSResource {
                    $script:Temp = "$Path"
                    foreach ($name in $Download) {
                        $item = Join-Path "$Path" $name
                        $null = New-Item -ItemType Directory -Path (Split-Path $item) -Force
                        Set-Content -LiteralPath $item -Value $name
                    }
                }
            }
        }
        BeforeEach {
            $dest = Join-Path $TestDrive "[mods] $([guid]::NewGuid().ToString('n'))"
            $script:FakeSigner = @{ 'Newtonsoft.Json.dll' = 'CN=Json.NET (.NET Foundation), O=x' }
            $script:FakeStatus = @{}
            Mock Get-AuthenticodeSignature {
                $leaf = Split-Path "$LiteralPath" -Leaf
                [pscustomobject]@{
                    Status            = $FakeStatus[$leaf] ?? 'Valid'
                    SignerCertificate = [pscustomobject]@{ Subject = $FakeSigner[$leaf] ?? 'CN=Microsoft Corporation, O=x' }
                }
            }
            Set-Download "$Module\1.0\a.psd1", "$Module\1.0\manifest.cat", 'Microsoft.WinGet.Client\2.0\lib\Newtonsoft.Json.dll'
        }
        It 'copies the checked files and removes the download' {
            Install-ProfileCommandNotFound -Destination $dest
            foreach ($name in $Download) { Get-Content -LiteralPath (Join-Path $dest $name) | Should -Be $name }
            $Temp | Should -Not -Exist
            # A second run leaves a version that is already there alone.
            Set-Content -LiteralPath "$dest\$Module\1.0\a.psd1" -Value 'mine'
            Install-ProfileCommandNotFound -Destination $dest
            Get-Content -LiteralPath "$dest\$Module\1.0\a.psd1" | Should -Be 'mine'
        }
        It 'installs nothing when a code file has <Why>' -ForEach @(
            @{ Why = 'a bad signature'; File = 'a.psd1'; S = 'HashMismatch'; By = 'CN=Microsoft Corporation, O=x' }
            @{ Why = 'another signer'; File = 'a.psd1'; S = 'Valid'; By = 'CN=Microsoft Corporation Fan Club, O=x' }
            @{ Why = 'the Json.NET signer under another name'; File = 'a.psd1'; S = 'Valid'; By = 'CN=Json.NET (.NET Foundation), O=x' }
            @{ Why = 'no signature'; File = 'Newtonsoft.Json.dll'; S = 'NotSigned'; By = '' }
        ) {
            $FakeStatus[$File] = $S; $FakeSigner[$File] = $By
            { Install-ProfileCommandNotFound -Destination $dest } | Should -Throw "Nothing was installed. $File has an unexpected signature: $S*"
            Test-Path -LiteralPath $dest | Should -BeFalse
            $Temp | Should -Not -Exist
        }
        It 'refuses a download without code files' {
            Set-Download "$Module\1.0\readme.txt"
            { Install-ProfileCommandNotFound -Destination $dest } | Should -Throw 'The download has no code files.'
            Test-Path -LiteralPath $dest | Should -BeFalse
        }
        It 'removes a partial copy so that a retry works' {
            Mock Copy-Item { $null = New-Item -ItemType Directory -Path "$Destination"; throw 'disk full' }
            { Install-ProfileCommandNotFound -Destination $dest } | Should -Throw 'disk full'
            Get-ChildItem -LiteralPath $dest -Recurse -File | Should -BeNullOrEmpty
            Test-Path -LiteralPath "$dest\Microsoft.WinGet.Client\2.0" | Should -BeFalse
        }
        It 'previews, installs only when needed, and needs winget' {
            $script:Installed = $null
            Mock Get-Module { $Installed } -ParameterFilter { $ListAvailable -and "$Name" -eq 'Microsoft.WinGet.CommandNotFound' }
            Mock Get-Command { 'winget' } -ParameterFilter { "$Name" -eq 'winget' }
            Mock Install-ProfileCommandNotFound { }
            Mock Enable-ProfileCommandNotFound { throw 'no thread.' }
            installdeps CommandNotFound -WhatIf | Should -BeNullOrEmpty
            Should -Invoke Install-ProfileCommandNotFound -Times 0 -Exactly
            installdeps CommandNotFound | Should -Be "Installed $Module, but it could not start here: no thread. Open a new tab."
            Should -Invoke Install-ProfileCommandNotFound -Times 1 -Exactly
            $script:Installed = [pscustomobject]@{ Version = '1.0' }
            installdeps CommandNotFound | Should -Be "$Module 1.0 is already installed."
            $script:Installed = $null
            Mock Get-Command { } -ParameterFilter { "$Name" -eq 'winget' }
            { installdeps CommandNotFound } | Should -Throw 'winget is not on PATH.'
            Should -Invoke Install-ProfileCommandNotFound -Times 1 -Exactly
        }
        It 'loads at startup on another thread, once, and only when needed (installed: <Present>, in $PROFILE: <InProfile>)' -ForEach @(
            @{ Present = $true; InProfile = $false }
            @{ Present = $false; InProfile = $false }
            @{ Present = $true; InProfile = $true }
        ) {
            $mods = Join-Path $TestDrive "cnf-$Present-$InProfile"
            $hostProfile = "$mods-host.ps1"
            Set-Content -LiteralPath $hostProfile -Value $(if ($InProfile) { "Import-Module -Name $Module" } else { '# mine' })
            $null = New-Item -ItemType Directory -Path "$mods\$(if ($Present) { $Module } else { 'Other' })"
            if ($Present) { Set-Content -LiteralPath "$mods\$Module\$Module.psm1" -Value '[AppDomain]::CurrentDomain.SetData("cnf", "$([AppDomain]::CurrentDomain.GetData("cnf"))[$([runspace]::DefaultRunspace.Id)]")' }
            $out = Invoke-Child @"
Import-Module PSReadLine
`$env:PSModulePath = '$($mods.Replace("'", "''"));' + `$PSHOME + '\Modules'
`$PROFILE = '$($hostProfile.Replace("'", "''"))'
. '$ProfilePath'
. '$ProfilePath'
if (`$ProfileCommandNotFound) { `$null = `$ProfileCommandNotFound.Shell.EndInvoke(`$ProfileCommandNotFound.Run) }
`$loads = [string][AppDomain]::CurrentDomain.GetData('cnf')
'loads={0} here={1} module={2}' -f [regex]::Matches(`$loads, '\[').Count, `$loads.Contains("[`$([runspace]::DefaultRunspace.Id)]"), [bool](Get-Module $Module)
"@
            "$out" | Should -Match "loads=$([int]($Present -and -not $InProfile)) here=False module=False"
        }
    }
    Context 'color' {
        BeforeEach {
            $savedSession = $env:WT_SESSION
            $env:WT_SESSION = 'test'
            $esc = [char]27
        }
        AfterEach { $env:WT_SESSION = $savedSession }
        It 'sends <Code> for <Name>' -ForEach @(
            @{ Name = 'blue'; Code = '4;264;rgb:15/65/C0' }
            @{ Name = 'RED'; Code = '4;264;rgb:B0/00/20' }
            @{ Name = '#1565c0'; Code = '4;264;rgb:15/65/c0' }
            @{ Name = '001122'; Code = '4;264;rgb:00/11/22' }
        ) {
            color $Name 6>&1 | Should -BeExactly "$esc]$Code$esc\"
            color $Name 6>$null | Should -BeNullOrEmpty
        }
        It 'recolors the pane for quake, and reset restores every color it set' {
            $sent = "$(color quake 6>&1)" -split [regex]::Escape("$esc\")
            $sent | Should -BeExactly @(
                "$esc]4;264;rgb:6B/44/23"
                "$esc]4;0;rgb:12/0D/0A;1;rgb:9E/2A/2B;2;rgb:5C/7A/47;3;rgb:C8/8A/36;4;rgb:4A/6B/82;5;rgb:7A/49/68;6;rgb:56/7D/7E;7;rgb:C2/A8/87;" +
                '8;rgb:59/48/3B;9;rgb:D6/40/45;10;rgb:8A/B0/60;11;rgb:F2/C1/4E;12;rgb:73/9E/B8;13;rgb:A8/6B/90;14;rgb:7F/B3/B5;15;rgb:F0/DE/C4'
                "$esc]10;rgb:D4/B4/83"
                "$esc]11;rgb:18/12/0E"
                "$esc]12;rgb:F2/C1/4E"
                "$esc]17;rgb:4A/32/1F"
                '')
            "$(color reset 6>&1)" -split [regex]::Escape("$esc\") | Should -BeExactly @(
                "$esc]104;264;0;1;2;3;4;5;6;7;8;9;10;11;12;13;14;15"
                "$esc]110", "$esc]111", "$esc]112", "$esc]117", '')
        }
        It 'sets the tab and all 20 pane colors for <_>' -ForEach 'quake', 'matrix', 'amber', 'c64' {
            $sent = "$(color $_ 6>&1)"
            $rgb = 'rgb:[0-9A-F]{2}/[0-9A-F]{2}/[0-9A-F]{2}'
            $end = "$esc\\"
            $palette = (0..15 | ForEach-Object { "$_;$rgb" }) -join ';'
            $sent | Should -MatchExactly "^$esc\]4;264;$rgb$end$esc\]4;$palette$end$esc\]10;$rgb$end$esc\]11;$rgb$end$esc\]12;$rgb$end$esc\]17;$rgb$end$"
            color | Should -Match "recolor this pane: .*\b$_\b"
        }
        It 'keeps the zeros of an unquoted hex color' {
            color 001122 6>&1 | Should -BeExactly "$esc]4;264;rgb:00/11/22$esc\"
        }
        It 'rejects <_> without sending anything' -ForEach 'mauve', '#12345', '1234567', '#', "1565C0`n" {
            Mock Write-Host { }
            { color $_ } | Should -Throw 'Unknown color*red, orange*'
            Should -Invoke Write-Host -Times 0 -Exactly
        }
        It 'lists colors anywhere but sets them only in Windows Terminal' {
            $env:WT_SESSION = $null
            color | Should -Match '^Tab colors: red, orange, .*reset'
            { color blue } | Should -Throw 'color works only in Windows Terminal.'
            { color reset } | Should -Throw 'color works only in Windows Terminal.'
        }
        It 'completes color names, and each one works' {
            $names = Get-Completion 'color '
            $names | Should -Be @('red', 'orange', 'green', 'blue', 'purple', 'teal', 'gray', 'quake', 'matrix', 'amber', 'c64', 'reset')
            foreach ($name in $names) { color $name 6>&1 | Should -Match '264' }
            Get-Completion 'color bl' | Should -Be 'blue'
        }
    }
    Context 'title' {
        # A hidden console of its own, so the test never renames the caller's window.
        # Read-Host is replaced by a function that prints each question and answers
        # from -Answers in order ('^C' stops like Ctrl+C); with none left it fails.
        BeforeAll {
            function Invoke-Title([string]$Body, [string[]]$Answers = @(), [switch]$Typed, [switch]$RedirectInput) {
                $id = [guid]::NewGuid().ToString('n')
                $out = Join-Path $TestDrive "$id.txt"
                $answerFile = Join-Path $TestDrive "$id.json"
                ConvertTo-Json -InputObject @($Answers) | Set-Content -LiteralPath $answerFile
                $setup = Join-Path $TestDrive "$id-setup.ps1"
                Set-Content -LiteralPath $setup -Value @"
Import-Module PSReadLine
. '$($ProfilePath.Replace("'", "''"))'
function now { `$Host.UI.RawUI.WindowTitle }
`$Host.UI.RawUI.WindowTitle = 'first'
`$global:TitleAnswers = [Collections.Queue]::new([string[]]@(Get-Content -Raw -LiteralPath '$answerFile' | ConvertFrom-Json))
function global:Read-Host([string]`$Prompt) {
    Write-Host "asked: `$Prompt"
    if (-not `$TitleAnswers.Count) { throw 'Asked with no answer left.' }
    `$answer = `$TitleAnswers.Dequeue()
    if (`$answer -eq '^C') { throw [Management.Automation.PipelineStoppedException]::new() }
    `$answer
}
"@
                # -File runs Body inside a script (CommandOrigin Internal).
                # -EncodedCommand runs it as if typed at the prompt (Runspace).
                $arguments = if ($Typed) {
                    # A trap, not try, so each line stays a top-level command.
                    $lines = foreach ($line in $Body -split "\r?\n") { if ($line) { "$line *>&1 | Out-File -Append -LiteralPath '$out'" } }
                    $command = ". '$setup'`ntrap { 'stopped' | Out-File -Append -LiteralPath '$out'; continue }`n" + ($lines -join "`n")
                    "-NoLogo -NoProfile -ExecutionPolicy Bypass -EncodedCommand $([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command)))"
                }
                else {
                    $script = Join-Path $TestDrive "$id.ps1"
                    Set-Content -LiteralPath $script -Value ". '$setup'`n& { $Body } *>&1 | Out-File -Append -LiteralPath '$out'"
                    "-NoLogo -NoProfile -ExecutionPolicy Bypass -File `"$script`""
                }
                $start = @{ FilePath = (Get-Process -Id $PID).Path; ArgumentList = $arguments; PassThru = $true }
                if ($RedirectInput) {
                    $empty = Join-Path $TestDrive "$id-in.txt"
                    Set-Content -LiteralPath $empty -Value ''
                    $start.RedirectStandardInput = $empty
                    $start.NoNewWindow = $true
                }
                else { $start.WindowStyle = 'Hidden' }
                $child = Start-Process @start
                if (-not $child.WaitForExit(60000)) { $child.Kill(); throw 'The title session did not finish.' }
                @(Get-Content -LiteralPath $out)
            }
        }
        It 'keeps the text as typed, and reset restores the first title' {
            Invoke-Title @'
title web01 patching; now
title 001122 - phase 1.50 -x; now
title 'R&D; phase 2'; now
title "a$([char]27)]0;b$([char]7)c"; now
title RESET; now
'@ | Should -BeExactly 'web01 patching', '001122 - phase 1.50 -x', 'R&D; phase 2', 'a ]0;b c', 'first'
        }
        It 'shows the title without changing it' {
            Invoke-Title "title; title ''; now; title web01; title" | Should -BeExactly @(
                'Tab title: first', 'To change it: title TEXT. To restore the first title: title reset'
                'Tab title: first', 'To change it: title TEXT. To restore the first title: title reset'
                'first'
                'Tab title: web01', 'To change it: title TEXT. To restore the first title: title reset')
        }
        It 'keeps the first title when the profile is loaded again' {
            Invoke-Title "title one; . '$($ProfilePath.Replace("'", "''"))'; title two; title reset; now" | Should -BeExactly 'first'
        }
        It 'asks for the name when typed alone, and takes any characters' {
            $asked = 'asked: New title (Enter keeps it)'
            $answers = 'al;kjdf;lajfdl;ajsdf;', 'TESTING !@#$%^&*()', '"quoted" $x `n #c', 'reset', '', '^C'
            Invoke-Title -Typed -Answers $answers ("title`nnow`n" * 6) | Should -BeExactly @(
                foreach ($pair in ('first', 'al;kjdf;lajfdl;ajsdf;'), ('al;kjdf;lajfdl;ajsdf;', 'TESTING !@#$%^&*()'),
                    ('TESTING !@#$%^&*()', '"quoted" $x `n #c'), ('"quoted" $x `n #c', 'reset'), ('reset', 'reset')) {
                    "Tab title: $($pair[0])", $asked, $pair[1]
                }
                'Tab title: reset', $asked, 'stopped', 'reset')
        }
        It 'never asks when a script calls it or input is piped' {
            Invoke-Title 'title; now' | Should -BeExactly @(
                'Tab title: first', 'To change it: title TEXT. To restore the first title: title reset', 'first')
            Invoke-Title -Typed -RedirectInput "title`nnow" | Should -BeExactly @(
                'Tab title: first', 'To change it: title TEXT. To restore the first title: title reset', 'first')
        }
        It 'combines with color in one line' {
            $out = Invoke-Title "`$env:WT_SESSION = 'test'; title web01; color red; now" | Out-String
            $out | Should -Match '4;264;rgb:B0/00/20'
            $out | Should -Match 'web01'
        }
    }
    Context 'psdefault' {
        BeforeEach {
            $data = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
            # Each call is a new session that shares the saved choice.
            function Invoke-Session([string]$Body, [switch]$NonInteractive) {
                $import = if (-not $NonInteractive) { 'Import-Module PSReadLine' }
                Invoke-Child @"
`$env:LOCALAPPDATA = '$($data.Replace("'", "''"))'
$import
. '$ProfilePath'
$Body
"@
            }
            $major = "-NoProfile -Command '`$PSVersionTable.PSVersion.Major'"
        }
        It 'shows 5.1 by default without saving anything' {
            Invoke-Session 'psdefault' | Should -Match '^powershell starts Windows PowerShell 5\.1\.'
            $data | Should -Not -Exist
        }
        It 'switches to 7 and back, now and in new sessions' {
            $out = Invoke-Session "psdefault 7; powershell $major; powershell.exe $major; . '$ProfilePath'; psdefault"
            $out.Count | Should -Be 4
            $out[0, 3] | Should -Match '^powershell starts PowerShell 7 '
            $out[1, 2] | Should -Be @('7', '5')
            $out = Invoke-Session "powershell $major; psdefault 5; powershell $major"
            $out[0, 2] | Should -Be @('7', '5')
            $out[1] | Should -Match '^powershell starts Windows PowerShell 5\.1\.'
            Invoke-Session "psdefault; psdefault 5" | Should -Match '^powershell starts Windows PowerShell 5\.1\.'
        }
        It 'leaves non-interactive sessions alone' {
            $null = Invoke-Session 'psdefault 7'
            Invoke-Session -NonInteractive '[bool](Get-Alias powershell -ErrorAction SilentlyContinue)' | Should -Be 'False'
        }
        It 'rejects other versions, and changes nothing if the choice cannot be saved' {
            Set-Content -LiteralPath $data -Value 'a file where the folder should be'
            $out = Invoke-Session "try { psdefault 6 } catch { 'rejected' }; try { psdefault 7 } catch { 'failed' }; psdefault"
            $out[0, 1] | Should -Be @('rejected', 'failed')
            $out[2] | Should -Match '^powershell starts Windows PowerShell 5\.1\.'
        }
        It 'reports an alias from a snippet' {
            Invoke-Session 'Set-Alias powershell Get-Date -Scope Global; psdefault' | Should -Match 'alias for Get-Date'
        }
    }
    It 'Edit-Profile passes editor options and a spaced profile path as separate arguments' {
        $fixture = Join-Path $TestDrive 'fixture editor.ps1'
        Set-Content -LiteralPath $fixture -Value '$args'
        $saved = $env:EDITOR
        $ProfileSource = Join-Path $TestDrive 'profile with spaces.ps1'
        try {
            $env:EDITOR = '"{0}" --wait --label "two words"' -f $fixture
            @(Edit-Profile) | Should -Be @('--wait', '--label', 'two words', $ProfileSource)
            $env:EDITOR = $fixture
            @(Edit-Profile) | Should -Be @($ProfileSource)
        }
        finally { $env:EDITOR = $saved }
    }
    It 'Edit-Profile opens the file that is running' {
        Mock notepad { }
        $saved = $env:EDITOR
        $env:EDITOR = 'notepad'
        try { Edit-Profile } finally { $env:EDITOR = $saved }
        Should -Invoke notepad -Times 1 -Exactly -ParameterFilter { "$args" -eq $ProfilePath }
    }
}

Describe 'Network' {
    BeforeAll {
        $script:Listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $Listener.Start()
        $script:ListenPort = $Listener.LocalEndpoint.Port
    }
    AfterAll { $Listener.Stop() }

    It 'ports lists a listening port with its process' {
        $row = ports | Where-Object { $_.LocalPort -eq $ListenPort }
        $row.Process | Should -Be (Get-Process -Id $PID).ProcessName
    }
    It 'ipa shows the loopback address with its prefix' {
        # ForEach-Object: on an array, .Address would be Array.Address().
        ipa | ForEach-Object Address | Should -Contain '127.0.0.1/8'
    }
    It 'tn connects to a listening port' {
        (tn 127.0.0.1 $ListenPort).TcpTestSucceeded | Should -BeTrue
    }
    It 'reads ssh config values without quotes and comments, so tn can use them' {
        $file = Join-Path $TestDrive 'ssh-values'
        Set-Content -LiteralPath $file -Value @(
            'Host web # front', '  HostName 127.0.0.1 # bastion', "  Port $ListenPort # bastion", '  User "bob smith" # me'
            'Host quoted', '  HostName="h.example"', '  Port "2200"', '  User # none', '  User eve'
            'Host a#b', '  HostName c#d.example')
        $found = @(Get-SshConfigHost -Path $file)
        $found.Host | Should -Be @('web', 'quoted', 'a#b')
        $found.HostName | Should -Be @('127.0.0.1', 'h.example', 'c#d.example')
        $found.Port | Should -Be @("$ListenPort", '2200', $null)
        $found.User | Should -Be @('bob smith', 'eve', $null)
        Mock Get-SshConfigHost { $found }
        Mock Get-ProfileSshSetting {}   # no ssh: tn reads the config itself
        (tn web).TcpTestSucceeded | Should -BeTrue
    }
    It 'tn resolves an ssh config alias to its HostName and Port without ssh' {
        Mock Get-SshConfigHost { [pscustomobject]@{ Host = 'loop'; HostName = '127.0.0.1'; Port = "$ListenPort"; User = $null } }
        Mock Get-ProfileSshSetting {}
        $r = tn loop
        $r.TcpTestSucceeded | Should -BeTrue
        $r.RemotePort | Should -Be $ListenPort
    }
    It 'N1 tn uses the host name and port ssh -G reports, and an explicit port wins' {
        Mock Get-ProfileSshSetting { @{ hostname = '127.0.0.1'; port = "$ListenPort"; user = 'x'; identityfile = @() } }
        Mock Get-SshConfigHost { throw 'the parser must not be needed' }
        $r = tn anyalias
        $r.TcpTestSucceeded | Should -BeTrue
        $r.RemotePort | Should -Be $ListenPort
        Should -Invoke Get-ProfileSshSetting -Times 1 -Exactly -ParameterFilter { $Target -eq 'anyalias' -and $ConfigPath -eq (Join-Path $HOME '.ssh\config') }
        Mock Test-NetConnection {}
        tn anyalias 9
        Should -Invoke Test-NetConnection -Times 1 -Exactly -ParameterFilter { $ComputerName -eq '127.0.0.1' -and $Port -eq 9 }
    }
    It 'N2 ssh -G applies Host * and Match defaults that the config reader skips' {
        if (-not (Get-Command ssh -CommandType Application -ErrorAction SilentlyContinue)) { Set-ItResult -Skipped -Because 'ssh is not installed'; return }
        $file = Join-Path $TestDrive 'ssh-defaults'
        Set-Content -LiteralPath $file -Value @('Host loop', '  HostName 127.0.0.1', 'Match host 127.0.0.1', '  User matched', 'Host *', "  Port $ListenPort")
        (Get-SshConfigHost -Path $file).Port | Should -BeNullOrEmpty
        $settings = Get-ProfileSshSetting loop $file
        $settings.hostname | Should -Be '127.0.0.1'
        $settings.port | Should -Be "$ListenPort"
        $settings.user | Should -Be 'matched'
    }
    It 'flushdns propagates a cache error without emitting success' {
        Mock Clear-DnsClientCache { Write-Error 'cache clear failed' }
        $messages = [System.Collections.Generic.List[string]]::new()
        { flushdns | ForEach-Object { $messages.Add($_) } } | Should -Throw '*cache clear failed*'
        $messages.Count | Should -Be 0
    }
    It 'flushdns clears the DNS cache (admin only)' {
        if (-not $IsAdmin) { Set-ItResult -Skipped -Because 'Clear-DnsClientCache needs an elevated session' }
        flushdns | Should -Be 'DNS client cache cleared.'
    }
}

Describe 'Git shortcuts and completion' {
    BeforeAll {
        $script:Repo = Join-Path $TestDrive 'repo'
        $remote = Join-Path $TestDrive 'remote.git'
        git init -q --bare -b main $remote 2>&1 | Out-Null
        git init -q -b main $Repo 2>&1 | Out-Null
        Push-Location $Repo
        git config user.name t
        git config user.email t@example.com
        git config alias.co checkout
        'x' | Set-Content f.txt
        git add f.txt
        git commit -qm first 2>&1 | Out-Null
        git remote add origin $remote
        git push -q origin main 2>&1 | Out-Null
        git push -q origin main:remote-only 2>&1 | Out-Null
        git fetch -q origin 2>&1 | Out-Null
        git branch feature 2>&1 | Out-Null
    }
    AfterAll { Pop-Location }

    It 'gs, glog, gb, gd pass arguments to git' {
        gs | Select-Object -First 1 | Should -Match '^## main'
        glog | Should -Match 'first'
        gb | Should -Contain '  feature'
        'y' | Add-Content f.txt
        (gd --stat) -join ' ' | Should -Match 'f\.txt'
        git checkout -q -- f.txt
    }
    It 'completes git subcommands and your git aliases' {
        Get-Completion 'git sw' | Should -Be 'switch'
        Get-Completion 'git c' | Should -Contain 'co'
    }
    It 'completes branches for switch, with remote ones shortened' {
        $c = Get-Completion 'git switch '
        $c | Should -Contain 'feature'
        $c | Should -Contain 'remote-only'
        $c | Should -Not -Contain 'origin/remote-only'
        Get-Completion 'gsw fea' | Should -Be 'feature'
    }
    It 'completes full remote branch names for checkout and log' {
        Get-Completion 'git checkout origin/rem' | Should -Be 'origin/remote-only'
        Get-Completion 'glog fe' | Should -Be 'feature'
    }
    It 'completes remotes, then branches, for push' {
        Get-Completion 'gpu ' | Should -Be 'origin'
        Get-Completion 'git push origin fe' | Should -Be 'feature'
    }
}

Describe 'SSH host completion' {
    BeforeAll {
        $script:Config = Join-Path $TestDrive 'ssh_config'
        $included = Join-Path $TestDrive 'conf.d'
        New-Item -ItemType Directory $included | Out-Null
        @(
            "Include $included\*.conf"
            'Host "web1" web2 "bad alias"'
            '    HostName 10.0.0.11'
            '    Port 2222'
            'Host *.example.com !bad'
            '    User admin'
            'Host=db1'
            '  HostName = db1.internal'
            'Match host foo'
            '    Port 1'
        ) | Set-Content $Config
        @('Host jump', '    HostName bastion.example.com') | Set-Content (Join-Path $included 'a.conf')
    }

    It 'reads hosts, Include files, and per-host values; skips patterns' {
        $h = Get-SshConfigHost -Path $Config
        $h.Host | Should -Be @('jump', 'web1', 'web2', 'db1')
        ($h | Where-Object Host -eq 'web2').HostName | Should -Be '10.0.0.11'
        ($h | Where-Object Host -eq 'web2').Port | Should -Be '2222'
        ($h | Where-Object Host -eq 'db1').HostName | Should -Be 'db1.internal'
        ($h | Where-Object Host -eq 'db1').Port | Should -BeNullOrEmpty
        ($h | Where-Object Host -eq 'jump').HostName | Should -Be 'bastion.example.com'
    }
    It 'merges repeated aliases in quoted includes and uses the first values for tn' {
        $dir = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'SSH Configs')
        $extra = Join-Path $TestDrive 'extra config'
        $main = Join-Path $TestDrive 'include-test'
        @('Host db', 'HostName first.example') | Set-Content (Join-Path $dir.FullName 'a.conf')
        @('Host DB', 'HostName ignored.example', 'Port 2222') | Set-Content (Join-Path $dir.FullName 'b.conf')
        @('Host db', 'Port 3333', 'User ops') | Set-Content $extra
        ('Include "{0}\*.conf" "{1}"' -f $dir.FullName, $extra), 'Host db', 'User ignored' | Set-Content $main

        $records = @(Get-SshConfigHost -Path $main)
        $records.Count | Should -Be 1
        $records[0].Host | Should -BeExactly 'db'
        $records[0].User | Should -Be 'ops'
        Mock Get-SshConfigHost { $records }
        Mock Get-ProfileSshSetting {}
        Mock Test-NetConnection {}
        tn db
        Should -Invoke Test-NetConnection -Times 1 -Exactly -ParameterFilter { $ComputerName -eq 'first.example' -and $Port -eq 2222 }
    }
    Context 'completers' {
        BeforeAll {
            $script:Hosts = Get-SshConfigHost -Path $Config
            Mock Get-SshConfigHost { $Hosts }
        }
        It 'ssh completes host names and keeps user@' {
            Get-Completion 'sftp we' | Should -Be @('web1', 'web2')
            Get-Completion 'ssh we' | Should -Be @('web1', 'web2')
            Get-Completion 'ssh admin@db' | Should -Be 'admin@db1'
        }
        It 'scp adds a colon; -J completes; -i does not' {
            Get-Completion 'scp file.txt ju' | Should -Be 'jump:'
            Get-Completion 'ssh -J ju' | Should -Be 'jump'
            Get-Completion 'ssh -i ju' | Should -Not -Contain 'jump'
        }
        It 'tn, Test-NetConnection, and Enter-PSSession -HostName complete hosts' {
            Get-Completion 'tn db' | Should -Be 'db1'
            Get-Completion 'sshcopyid we' | Should -Be @('web1', 'web2')
            Get-Completion 'ssh-copy-id admin@db' | Should -Be 'admin@db1'
            Get-Completion 'Test-NetConnection -ComputerName ju' | Should -Be 'jump'
            if ((Get-Command Enter-PSSession).Parameters.ContainsKey('HostName')) {
                Get-Completion 'Enter-PSSession -HostName web' | Should -Be @('web1', 'web2')
            }
        }
    }
}

Describe 'SSH keys' {
    BeforeAll {
        $script:HaveSsh = [bool](Get-Command ssh, ssh-keygen -CommandType Application -ErrorAction SilentlyContinue | Select-Object -Skip 1)
        $script:KeyDir = Join-Path $TestDrive 'keys'
        [void][IO.Directory]::CreateDirectory($KeyDir)
        if ($HaveSsh) {
            # PowerShell 7.3+ passes '' as an empty argument: no passphrase.
            ssh-keygen -q -t ed25519 -N '' -C 'first key' -f (Join-Path $KeyDir 'id_ed25519') | Out-Null
            ssh-keygen -q -t ecdsa -N '' -C 'second' -f (Join-Path $KeyDir 'work') | Out-Null
            Copy-Item -LiteralPath (Join-Path $KeyDir 'id_ed25519.pub') -Destination (Join-Path $KeyDir 'agentonly.pub')
        }
        Set-Content -LiteralPath (Join-Path $KeyDir 'broken.pub') -Value 'not a key'
        $script:TestKeys = @(sshkeys -Path $KeyDir 3>$null)
        function Get-KeyText([string]$Path) {
            $text = $Path.Replace('\', '/')
            if ($text -match '\s') { '"' + $text + '"' } else { $text }
        }
    }
    BeforeEach { if (-not $HaveSsh) { Set-ItResult -Skipped -Because 'ssh and ssh-keygen are not installed' } }

    It 'sshkeys lists each public key with the fingerprint ssh-keygen shows' {
        $TestKeys.Name | Should -Be @('agentonly.pub', 'id_ed25519.pub', 'work.pub')
        $TestKeys.Type | Should -Be @('ED25519', 'ED25519', 'ECDSA')
        $TestKeys.Comment | Should -Be @('first key', 'first key', 'second')
        foreach ($key in $TestKeys) {
            $key.Fingerprint | Should -BeExactly ((ssh-keygen -lf $key.Path) -split ' ')[1]
        }
        $TestKeys[0].PrivateKey | Should -BeNullOrEmpty
        $TestKeys[1].PrivateKey | Should -Be (Join-Path $KeyDir 'id_ed25519')
        $TestKeys[0].PSStandardMembers.DefaultDisplayPropertySet.ReferencedPropertyNames | Should -Be @('Name', 'Type', 'Comment', 'Fingerprint')
        $warnings = sshkeys -Path $KeyDir 3>&1 | Where-Object { $_ -is [Management.Automation.WarningRecord] }
        "$warnings" | Should -Match 'broken\.pub is not an SSH public key'
    }

    Context 'sshcopyid' {
        BeforeEach {
            $script:Calls = [Collections.Generic.List[object]]::new()
            $script:Answers = [Collections.Generic.Queue[string]]::new()
            Mock sshkeys { $TestKeys }
            Mock Write-Host { }
            Mock Read-Host { if ($Answers.Count) { $Answers.Dequeue() } else { '' } }
            Mock Add-ProfileSshConfigHost { 'config step' }
            # web01 accepts the key; h255 refuses the login; win has no sh;
            # nokey takes the key but then refuses it.
            Mock Invoke-ProfileSsh {
                $Calls.Add([pscustomobject]@{ Arguments = $Arguments; InputLines = $InputLines })
                $server = $Arguments | Where-Object { $_ -match '^(\w+@)?(web01|h255|win|nokey|known)$' } | Select-Object -First 1
                $checking = $Arguments -contains 'echo sshcopyid:ok'
                $output = @(); $code = 0
                if ($server -match 'h255') { $code = 255 }
                elseif ($server -match 'win') { $output = @("'umask' is not recognized"); $code = 1 }
                elseif ($checking) { if ($server -match 'nokey') { $code = 255 } else { $output = @('sshcopyid:ok') } }
                elseif ($server -match 'known') { $output = @('sshcopyid:present') }
                else { $output = @('sshcopyid:added') }
                [pscustomobject]@{ Output = $output; ExitCode = $code }
            }
        }
        It 'asks which key, copies it, checks a key login, then offers the config entry' {
            $Answers.Enqueue('2')
            sshcopyid admin@web01 | Should -Be @('admin@web01: key added. Checked: key login works.', 'config step')
            $Calls.Count | Should -Be 2
            $Calls[0].InputLines | Should -Be $TestKeys[1].Line
            $Calls[0].Arguments[0] | Should -Be 'admin@web01'
            # Windows PowerShell 5.1 would drop double quotes from the command.
            $Calls[0].Arguments[1] | Should -Not -Match '"'
            $Calls[0].Arguments[1] | Should -Match 'restorecon'
            $Calls[1].Arguments | Should -Contain 'BatchMode=yes'
            $Calls[1].Arguments | Should -Contain 'PasswordAuthentication=no'
            $Calls[1].Arguments[[array]::IndexOf($Calls[1].Arguments, '-i') + 1] | Should -Be $TestKeys[1].PrivateKey
            Should -Invoke Add-ProfileSshConfigHost -Times 1 -Exactly -ParameterFilter {
                $Target -eq 'admin@web01' -and $IdentityFile -eq $TestKeys[1].PrivateKey -and -not $Port
            }
        }
        It 'asks again after an answer that is not a key number, and Enter cancels' {
            'x', '9', '3' | ForEach-Object { $Answers.Enqueue($_) }
            $null = sshcopyid web01
            $Calls[0].InputLines | Should -Be $TestKeys[2].Line
            Should -Invoke Read-Host -Times 3 -Exactly
            $Calls.Clear()
            sshcopyid web01 | Should -BeNullOrEmpty
            $Calls.Count | Should -Be 0
        }
        It 'uses ssh-agent through the public key when the private key file is missing' {
            $Answers.Enqueue('1')
            sshcopyid known -NoConfig | Should -Be 'known: key was already there. Checked: key login works.'
            $Calls[1].Arguments[[array]::IndexOf($Calls[1].Arguments, '-i') + 1] | Should -Be $TestKeys[0].Path
            Should -Invoke Add-ProfileSshConfigHost -Times 0 -Exactly
        }
        It 'takes -Key as a private key path and -Port for every ssh call' {
            $out = sshcopyid -Key (Join-Path $KeyDir 'work') -Port 2222 web01
            $out[0] | Should -Be 'web01: key added. Checked: key login works.'
            Should -Invoke Read-Host -Times 0 -Exactly
            $Calls[0].InputLines | Should -Be $TestKeys[2].Line
            foreach ($call in $Calls) { $call.Arguments[0, 1] | Should -Be @('-p', '2222') }
            Should -Invoke Add-ProfileSshConfigHost -Times 1 -Exactly -ParameterFilter { $Port -eq 2222 }
        }
        It 'reports each host that fails, and offers no config entry for it' {
            $out = sshcopyid -Key (Join-Path $KeyDir 'id_ed25519.pub') h255 win nokey
            $out[0] | Should -Be 'h255: ssh could not connect or log in, so the key was not copied.'
            $out[1] | Should -Match '^win: the key was not copied \(exit 1\)\. The server must run sh; Windows servers are not supported\.$'
            $out[2] | Should -Match '^nokey: key added, but a login with it failed\. If the key has a passphrase, run ssh-add'
            Should -Invoke Add-ProfileSshConfigHost -Times 0 -Exactly
            ($Calls | Where-Object { $_.Arguments -contains 'echo sshcopyid:ok' }).Count | Should -Be 1
        }
        It 'refuses <_> without connecting' -ForEach '-oProxyCommand=calc', 'a b', 'user@', '@host', 'a@b@c' {
            $bad = $_
            { sshcopyid -Key (Join-Path $KeyDir 'work') $bad } | Should -Throw '*is not a host*'
            $Calls.Count | Should -Be 0
        }
        It 'explains usage, missing keys and an unknown -Key' {
            sshcopyid | Should -Match '^Usage: sshcopyid'
            { sshcopyid -Name a web01 known } | Should -Throw '-Name works with one host only.'
            { sshcopyid -Key (Join-Path $KeyDir 'nothing') web01 } | Should -Throw "No key*"
            Mock sshkeys { }
            { sshcopyid web01 } | Should -Throw 'No SSH keys in *ssh-keygen -t ed25519'
            $Calls.Count | Should -Be 0
        }
        It 'ssh-copy-id is the same command' {
            (Get-Alias ssh-copy-id).Definition | Should -Be 'sshcopyid'
        }
    }

    Context 'Host entry for the SSH config' {
        BeforeAll {
            function Set-Config([string]$Text) {
                [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Config))
                [IO.File]::WriteAllText($Config, $Text)
            }
            function Get-Backup { @(Get-ChildItem -LiteralPath (Split-Path -Parent $Config) -Filter 'config.bak-*' -ErrorAction SilentlyContinue) }
        }
        BeforeEach {
            $script:Config = Join-Path $TestDrive "$([guid]::NewGuid().ToString('n'))\config"
            $script:Key = Join-Path $KeyDir 'id_ed25519'
            $script:KeyText = Get-KeyText $Key
            $script:Answers = [Collections.Generic.Queue[string]]::new()
            Mock Read-Host { if ($Answers.Count) { $Answers.Dequeue() } else { '' } }
        }
        It 'creates the config with the named entry, without a BOM, and checks it' {
            $Answers.Enqueue('lab9')
            $out = Add-ProfileSshConfigHost -Target sysadmin@10.31.31.109 -IdentityFile $Key -ConfigPath $Config
            [IO.File]::ReadAllText($Config) | Should -BeExactly ("Host lab9`r`n    HostName 10.31.31.109`r`n    User sysadmin`r`n    IdentityFile $KeyText`r`n")
            [IO.File]::ReadAllBytes($Config)[0] | Should -Be ([byte][char]'H')
            $out[-1] | Should -Be 'Checked: ssh lab9 connects as sysadmin@10.31.31.109 with this key.'
            Should -Invoke Read-Host -Times 1 -Exactly -ParameterFilter { $Prompt -like '*(Enter skips)' }
            Get-Backup | Should -BeNullOrEmpty
        }
        It 'suggests the short DNS name, keeps LF endings and the port, and backs up first' {
            $old = "Host other`n    HostName other.example"
            Set-Config $old
            $out = Add-ProfileSshConfigHost -Target admin@web01.lab.example -Port 2222 -IdentityFile $Key -ConfigPath $Config
            [IO.File]::ReadAllText($Config) | Should -BeExactly ($old + "`n`nHost web01`n    HostName web01.lab.example`n    User admin`n    Port 2222`n    IdentityFile $KeyText`n")
            Should -Invoke Read-Host -Times 1 -Exactly -ParameterFilter { $Prompt -like '*`[web01`] (- skips)' }
            $backup = Get-Backup
            $backup.Count | Should -Be 1
            [IO.File]::ReadAllText($backup[0].FullName) | Should -BeExactly $old
            $out[0] | Should -Match "\(backup: config\.bak-\d{8}-\d{6}\):$"
        }
        It 'reports a name that is already in the config, with the line to add' {
            $old = "Host web01`r`n    HostName web01.lab.example`r`n    User admin`r`n    IdentityFile ~/.ssh/other`r`n"
            Set-Config $old
            Add-ProfileSshConfigHost -Target web01 -IdentityFile $Key -ConfigPath $Config | Should -Be @(
                "web01 is already in $Config as 'web01'."
                "To use this key with it, add this line under 'Host web01':"
                "    IdentityFile $KeyText")
            [IO.File]::ReadAllText($Config) | Should -BeExactly $old
            Should -Invoke Read-Host -Times 0 -Exactly
            Get-Backup | Should -BeNullOrEmpty
        }
        It 'finds the same server and user under another name' {
            $old = "Host web01`n    HostName web01.lab.example`n    User admin`n    IdentityFile $KeyText`n"
            Set-Config $old
            Add-ProfileSshConfigHost -Target admin@Web01.Lab.Example -IdentityFile $Key -ConfigPath $Config |
                Should -Be "admin@Web01.Lab.Example is already in $Config as 'web01'."
            [IO.File]::ReadAllText($Config) | Should -BeExactly $old
        }
        It 'suggests name-user for the same server with another user' {
            Set-Config "Host web01`n    HostName web01.lab.example`n    User admin`n"
            $null = Add-ProfileSshConfigHost -Target root@web01.lab.example -IdentityFile $Key -ConfigPath $Config
            [IO.File]::ReadAllText($Config) | Should -Match "`nHost web01-root`n    HostName web01.lab.example`n    User root`n"
        }
        It 'asks again for a taken or unusable name, and - skips' {
            $old = "Host web01`n    HostName web01.lab.example`n"
            Set-Config $old
            'web01', 'bad name', '-' | ForEach-Object { $Answers.Enqueue($_) }
            Add-ProfileSshConfigHost -Target ops@10.0.0.5 -IdentityFile $Key -ConfigPath $Config | Should -Be @(
                "'web01' is already used for web01.lab.example. Choose another name."
                "'bad name' can't be a name: use letters, digits, dots, dashes or underscores.")
            [IO.File]::ReadAllText($Config) | Should -BeExactly $old
            Get-Backup | Should -BeNullOrEmpty
        }
        It 'does not add an entry that an earlier Host * would override' {
            $old = "Host *`n    User root`n"
            Set-Config $old
            $Answers.Enqueue('lab')
            $out = Add-ProfileSshConfigHost -Target sysadmin@10.0.0.5 -IdentityFile $Key -ConfigPath $Config
            $out[0] | Should -Match "^Not added to .*: an earlier entry, such as 'Host \*', takes precedence \(user would be root, not sysadmin\)\.$"
            $out[2..5] | Should -Be @('    Host lab', '        HostName 10.0.0.5', '        User sysadmin', "        IdentityFile $KeyText")
            [IO.File]::ReadAllText($Config) | Should -BeExactly $old
            Get-Backup | Should -BeNullOrEmpty
        }
        It 'uses -Name without asking, and reports a taken -Name' {
            Set-Config "Host web01`n    HostName web01.lab.example`n"
            Add-ProfileSshConfigHost -Target ops@10.0.0.5 -IdentityFile $Key -ConfigPath $Config -Name web01 |
                Should -Be "'web01' is already used for web01.lab.example. Choose another name."
            $null = Add-ProfileSshConfigHost -Target ops@10.0.0.5 -IdentityFile $Key -ConfigPath $Config -Name lab5
            [IO.File]::ReadAllText($Config) | Should -Match "`nHost lab5`n    HostName 10.0.0.5`n    User ops`n"
            Should -Invoke Read-Host -Times 0 -Exactly
        }
        It 'Get-SshConfigHost keeps every IdentityFile of a host' {
            Set-Config "Host a`n    IdentityFile ~/.ssh/one`n    IdentityFile `"C:/Two Dir/k`"`nHost *`n    IdentityFile ~/.ssh/all`n"
            (Get-SshConfigHost -Path $Config).IdentityFile | Should -Be @('~/.ssh/one', 'C:/Two Dir/k')
        }
    }
}

Describe 'psmodules' {
    BeforeAll {
        $script:ModRoot = Join-Path $TestDrive 'modules'
        function New-TestModule([string]$Root, [string]$Name, [string]$Version, [string[]]$Editions) {
            $dir = Join-Path $ModRoot "$Root\$Name\$Version"
            [void][IO.Directory]::CreateDirectory($dir)
            $manifest = @{ Path = "$dir\$Name.psd1"; ModuleVersion = $Version }
            if ($Editions) { $manifest.CompatiblePSEditions = $Editions }
            New-ModuleManifest @manifest
        }
        New-TestModule user7 PftAlpha 1.0
        New-TestModule user7 PftAlpha 2.0
        New-TestModule user7 PftBeta 1.0
        New-TestModule all51 PftAlpha 0.5
        New-TestModule all51 PftGamma 1.0
        New-TestModule windows PftWinCore 1.0 Core, Desktop
        New-TestModule windows PftWinDesk 1.0 Desktop
        New-TestModule builtin7 PftBuiltin 7.0
    }
    Context 'listing' {
        BeforeEach {
            Mock Get-ProfileModuleRoot {
                [pscustomobject]@{ Path = "$ModRoot\user7"; Where = 'User, 7' }
                [pscustomobject]@{ Path = "$ModRoot\builtin7"; Where = 'Built in, 7' }
                [pscustomobject]@{ Path = "$ModRoot\all51"; Where = 'All users, 5.1' }
                [pscustomobject]@{ Path = "$ModRoot\windows"; Where = 'Windows' }
            }
            Mock Get-InstalledPSResource { [pscustomobject]@{ Name = 'PftAlpha'; Version = [version]'2.0'; Repository = 'PSGallery' } }
        }
        It 'lists the newest version in each folder, without built-in folders' {
            $saved = $env:PSModulePath
            $rows = @(psmodules Pft*)
            $env:PSModulePath | Should -Be $saved
            $rows | ForEach-Object { "$($_.Name) $($_.Version) $($_.Versions) $($_.Where) $($_.RunsIn) $($_.Source)".Trim() } | Should -Be @(
                'PftAlpha 2.0 2 User, 7 7 PSGallery'
                'PftAlpha 0.5 1 All users, 5.1 5.1, 7'
                'PftBeta 1.0 1 User, 7 7'
                'PftGamma 1.0 1 All users, 5.1 5.1, 7')
            $rows[0].PSStandardMembers.DefaultDisplayPropertySet.ReferencedPropertyNames | Should -Be @('Name', 'Version', 'Versions', 'Where', 'RunsIn', 'Source')
            $rows[0].Path | Should -Be "$ModRoot\user7\PftAlpha\2.0"
        }
        It '-BuiltIn adds Windows and PowerShell modules, with which PowerShell loads them' {
            $rows = @(psmodules PftW*, PftB* -BuiltIn)
            $rows | ForEach-Object { "$($_.Name) $($_.Where) $($_.RunsIn)" } | Should -Be @(
                'PftBeta User, 7 7'
                'PftBuiltin Built in, 7 7'
                'PftWinCore Windows 5.1, 7'
                'PftWinDesk Windows 5.1, 7 (compat)')
        }
        It '-All lists every version, and NAME filters' {
            @(psmodules PftAlpha -All | ForEach-Object { "$($_.Version) $($_.Where)" }) | Should -Be @('2.0 User, 7', '1.0 User, 7', '0.5 All users, 5.1')
            @(psmodules PftG*).Name | Should -Be 'PftGamma'
            @(psmodules NoSuchPftModule) | Should -BeNullOrEmpty
        }
    }
    It 'Get-ProfileModuleRoot labels the six module folders and adds other PSModulePath entries once' {
        $saved = $env:PSModulePath
        try {
            $env:PSModulePath = "$saved;C:\PftExtra;C:\PftExtra\"
            $roots = @(Get-ProfileModuleRoot)
            $roots.Where[0..5] | Should -Be @('User, 7', 'All users, 7', 'Built in, 7', 'User, 5.1', 'All users, 5.1', 'Windows')
            @($roots | Where-Object Path -eq 'C:\PftExtra').Where | Should -Be 'Other'
            ($roots.Path | Select-Object -Unique).Count | Should -Be $roots.Count
        }
        finally { $env:PSModulePath = $saved }
    }
}

Describe 'puttysessions' {
    BeforeAll {
        $script:Reg = 'HKCU:\Software\PowerShellProfileTests\PuTTY\Sessions'
        function New-Session([string]$Encoded, [hashtable]$Values) {
            $key = New-Item -Path "$Reg\$Encoded" -Force
            foreach ($name in $Values.Keys) {
                $type = if ($Values[$name] -is [int]) { 'DWord' } else { 'String' }
                $null = New-ItemProperty -LiteralPath $key.PSPath -Name $name -Value $Values[$name] -PropertyType $type
            }
        }
        Remove-Item 'HKCU:\Software\PowerShellProfileTests\PuTTY' -Recurse -Force -ErrorAction SilentlyContinue
        # As PuTTY 0.85 saved them on the Windows lab host: a user typed into
        # the host box stays in HostName, with UserName empty.
        New-Session 'My%20MSI%20Server' @{ HostName = 'sysadmin@10.31.31.109'; PortNumber = 22; Protocol = 'ssh'; UserName = ''; PublicKeyFile = '' }
        New-Session 'exe-session' @{ HostName = '10.31.31.110'; PortNumber = 2222; Protocol = 'ssh'; UserName = 'ops'; PublicKeyFile = 'C:\keys\work key.ppk' }
        New-Session 'plain%20key' @{ HostName = 'db1.lab'; PortNumber = 22; Protocol = 'ssh'; UserName = ''; PublicKeyFile = 'C:\My Keys\db1' }
        New-Session 'switch' @{ HostName = '10.0.0.9'; PortNumber = 23; Protocol = 'telnet' }
        New-Session 'Default%20Settings' @{ HostName = ''; PortNumber = 22; Protocol = 'ssh' }
    }
    AfterAll { Remove-Item 'HKCU:\Software\PowerShellProfileTests\PuTTY' -Recurse -Force -ErrorAction SilentlyContinue }
    BeforeEach { $script:Config = Join-Path $TestDrive "$([guid]::NewGuid().ToString('n')).config" }
    It 'lists sessions with decoded names and the user split from the host' {
        $rows = @(puttysessions -RegistryPath $Reg)
        $rows | ForEach-Object { "$($_.Name)|$($_.Host)|$($_.Port)|$($_.User)|$($_.Protocol)|$($_.KeyFile)" } | Should -Be @(
            'exe-session|10.31.31.110|2222|ops|ssh|C:\keys\work key.ppk'
            'My MSI Server|10.31.31.109|22|sysadmin|ssh|'
            'plain key|db1.lab|22||ssh|C:\My Keys\db1'
            'switch|10.0.0.9|23||telnet|')
        $rows[0].PSStandardMembers.DefaultDisplayPropertySet.ReferencedPropertyNames | Should -Be @('Name', 'Host', 'Port', 'User', 'Protocol', 'KeyFile')
        @(puttysessions my* -RegistryPath $Reg).Name | Should -Be 'My MSI Server'
    }
    It '-Config prints Host entries, a .ppk conversion note, and writes nothing' {
        $out = @(puttysessions -Config -RegistryPath $Reg -ConfigPath $Config)
        $text = $out -join "`n"
        $text | Should -Match "(?m)^Host exe-session`n    HostName 10\.31\.31\.110`n    User ops`n    Port 2222`n    IdentityFile ~/\.ssh/work-key$"
        $text | Should -Match "(?m)^#   PuTTYgen: File > Load private key, then Conversions > Export OpenSSH key,$"
        $text | Should -Match "(?m)^Host My-MSI-Server`n    HostName 10\.31\.31\.109`n    User sysadmin$"
        $text | Should -Match '(?m)^    IdentityFile "C:/My Keys/db1"$'
        $text | Should -Match "(?m)^# 'switch' uses telnet, not SSH: skipped\.$"
        $text | Should -Not -Match 'Default'
        Test-Path -LiteralPath $Config | Should -BeFalse
    }
    It '-Config reports a session already in the config, and a Host name in use' {
        Set-Content -LiteralPath $Config -Value "Host rhel9`n    HostName 10.31.31.109`n    User sysadmin`nHost exe-session`n    HostName other.lab"
        $before = Get-Content -LiteralPath $Config -Raw
        $text = @(puttysessions -Config -RegistryPath $Reg -ConfigPath $Config) -join "`n"
        $text | Should -Match "(?m)^# 'My MSI Server' is already in the config as 'Host rhel9'\.$"
        $text | Should -Match "(?m)^# 'exe-session': 'Host exe-session' is already used for another server; pick another name\.$"
        Get-Content -LiteralPath $Config -Raw | Should -Be $before
    }
    It 'says when PuTTY has saved nothing' {
        puttysessions -RegistryPath 'HKCU:\Software\PowerShellProfileTests\NoPuTTY' | Should -Match '^No PuTTY sessions saved for this user'
    }
}

Describe 'SSH config file' {
    BeforeAll {
        $script:HaveSsh = [bool](Get-Command ssh -CommandType Application -ErrorAction SilentlyContinue)
        function Add-Access([string]$Path, [string]$Sid, [string]$Rights) {
            $acl = Get-Acl -LiteralPath $Path
            $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
                    [Security.Principal.SecurityIdentifier]$Sid, $Rights, 'Allow'))
            Set-Acl -LiteralPath $Path -AclObject $acl
        }
    }
    BeforeEach {
        $script:Config = Join-Path $TestDrive "$([guid]::NewGuid().ToString('n'))\config"
        Mock Invoke-ProfileEditor { "editor: $Path" }
    }
    It 'creates a missing config, empty, then opens it' {
        sshconfig -Path $Config | Should -Be @("Created $Config (empty).", "editor: $Config")
        [IO.File]::ReadAllBytes($Config).Count | Should -Be 0
    }
    It '-Check and -Fix create nothing and open nothing' {
        sshconfig -Path $Config -Check | Should -Be "No $Config yet. sshconfig alone creates it."
        sshconfig -Path $Config -Fix | Should -Be "No $Config yet. sshconfig alone creates it."
        Test-Path -LiteralPath $Config | Should -BeFalse
        Should -Invoke Invoke-ProfileEditor -Times 0 -Exactly
    }
    It 'says a good config is fine' {
        if (-not $HaveSsh) { Set-ItResult -Skipped -Because 'ssh is not installed' }
        $null = sshconfig -Path $Config
        Set-Content -LiteralPath $Config -Value "Host web1`n    HostName 10.0.0.5"
        sshconfig -Path $Config -Check | Should -Be "$Config is fine: ssh can read it, and only you, SYSTEM and Administrators can change it."
        Should -Invoke Invoke-ProfileEditor -Times 1 -Exactly
    }
    It 'reports a line ssh cannot read, then still opens the editor' {
        if (-not $HaveSsh) { Set-ItResult -Skipped -Because 'ssh is not installed' }
        $null = sshconfig -Path $Config
        Set-Content -LiteralPath $Config -Value "Host web1`n    HostName 10.0.0.5`n    Bogus yes"
        $sw = [Diagnostics.Stopwatch]::StartNew()
        sshconfig -Path $Config | Should -Be @("ssh can't read ${Config}: line 3: Bad configuration option: bogus", "editor: $Config")
        $sw.Elapsed.TotalSeconds | Should -BeLessThan 9
    }
    It 'checks again after an editor that waits saves the file' {
        if (-not $HaveSsh) { Set-ItResult -Skipped -Because 'ssh is not installed' }
        $null = sshconfig -Path $Config
        Mock Invoke-ProfileEditor { [IO.File]::WriteAllText($Path, "Host a`n    Bogus yes`n"); [IO.File]::SetLastWriteTimeUtc($Path, [datetime]::UtcNow.AddMinutes(1)) }
        sshconfig -Path $Config | Should -Be "ssh can't read ${Config}: line 2: Bad configuration option: bogus"
        Mock Invoke-ProfileEditor { [IO.File]::WriteAllText($Path, "Host a`n    HostName b`n"); [IO.File]::SetLastWriteTimeUtc($Path, [datetime]::UtcNow.AddMinutes(2)) }
        # The old error is reported before opening; the saved file is fine.
        sshconfig -Path $Config | Should -Be @("ssh can't read ${Config}: line 2: Bad configuration option: bogus", "Checked after saving: ssh can read $Config.")
    }
    It 'reports and fixes others who can change it, but not readers' {
        $null = sshconfig -Path $Config
        Add-Access $Config 'S-1-1-0' 'Read'
        @(Get-ProfileSshFileProblem $Config) | Should -BeNullOrEmpty
        Add-Access $Config 'S-1-5-32-545' 'Modify'
        Add-Access $Config 'S-1-1-0' 'AppendData'
        $users = ([Security.Principal.SecurityIdentifier]'S-1-5-32-545').Translate([Security.Principal.NTAccount]).Value
        $everyone = ([Security.Principal.SecurityIdentifier]'S-1-1-0').Translate([Security.Principal.NTAccount]).Value
        $out = @(sshconfig -Path $Config -Check)
        $out | Should -Contain "ssh will refuse ${Config}: $users can change it."
        $out | Should -Contain "ssh will refuse ${Config}: $everyone can change it."
        $out | Should -Contain 'To fix: sshconfig -Fix'
        @(sshconfig -Path $Config -Fix)[0] | Should -Be "Fixed ${Config}: only you, SYSTEM and Administrators can change it now."
        $acl = Get-Acl -LiteralPath $Config
        $acl.AreAccessRulesProtected | Should -BeTrue
        $me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        @($acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]) | ForEach-Object { $_.IdentityReference.Value } | Sort-Object) |
            Should -Be @(@($me, 'S-1-5-18', 'S-1-5-32-544') | Sort-Object)
        @(Get-ProfileSshFileProblem $Config) | Should -BeNullOrEmpty
        sshconfig -Path $Config -Fix | Select-Object -First 1 | Should -Be "Nothing to fix: the owner and permissions of $Config are fine."
        Should -Invoke Invoke-ProfileEditor -Times 1 -Exactly
    }
}

Describe 'Other completers' {
    It 'Get-WslDistribution reads names from the registry' {
        $key = 'HKCU:\Software\PowerShellProfileTests\Lxss'
        New-Item -Path "$key\{11111111-1111-1111-1111-111111111111}" -Force | Out-Null
        New-ItemProperty -Path "$key\{11111111-1111-1111-1111-111111111111}" -Name DistributionName -Value 'TestDistro' | Out-Null
        try { Get-WslDistribution -RegistryPath $key | Should -Be 'TestDistro' }
        finally { Remove-Item 'HKCU:\Software\PowerShellProfileTests' -Recurse -Force }
    }
    It 'wsl -d completes installed distributions' {
        $first = Get-WslDistribution | Select-Object -First 1
        if (-not $first) { Set-ItResult -Skipped -Because 'no WSL distribution is registered' }
        Get-Completion ('wsl -d ' + $first.Substring(0, 2)) | Should -Contain $first
        Get-Completion ('wsl --list ' + $first.Substring(0, 2)) | Should -Not -Contain $first
    }
    It 'limits Git queries to those needed for the current argument' {
        $bin = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'git-queries')
        $calls = Join-Path $bin.FullName 'calls.txt'
        Set-Content (Join-Path $bin.FullName 'git.cmd') @("@echo %1>>""$calls""", '@echo origin')
        $previousPath = $env:PATH
        try {
            $env:PATH = "$($bin.FullName);$previousPath"
            $null = Get-Completion 'git status '
            $calls | Should -Not -Exist
            $null = Get-Completion 'git push '
            Get-Content $calls | Should -Be 'remote'
            $null = Get-Completion 'git push origin '
            Get-Content $calls | Should -Be @('remote', 'for-each-ref')
        }
        finally { $env:PATH = $previousPath }
    }
    It 'preserves native exit status, pip environment and console encodings after completers exit with <_>' -ForEach @(0, 1) {
        $bin = New-Item -ItemType Directory -Path (Join-Path $TestDrive "native-$_")
        $marker = Join-Path $bin.FullName 'calls.txt'
        foreach ($tool in 'pip', 'pip3', 'winget', 'dotnet', 'git') {
            Set-Content (Join-Path $bin.FullName "$tool.cmd") @("@echo $tool>>""$marker""", '@echo install', "@exit /b $_")
        }
        $savedPath = $env:PATH
        $savedWords = $env:COMP_WORDS
        $savedIndex = $env:COMP_CWORD
        $savedMode = $env:PIP_AUTO_COMPLETE
        $savedInput = [Console]::InputEncoding
        $savedOutput = [Console]::OutputEncoding
        try {
            $env:PATH = "$($bin.FullName);$savedPath"
            $env:COMP_WORDS = 'previous words'
            $env:COMP_CWORD = $null
            $env:PIP_AUTO_COMPLETE = 'previous mode'
            [Console]::InputEncoding = [Text.Encoding]::GetEncoding(437)
            [Console]::OutputEncoding = [Text.Encoding]::GetEncoding(850)
            & $env:ComSpec /d /c 'exit 37'
            foreach ($line in 'pip ins', 'pip3 ins', 'winget ins', 'dotnet ins', 'git push ') {
                $null = Get-Completion $line
                $global:LASTEXITCODE | Should -Be 37
            }
            Get-Content $marker | Should -Be @('pip', 'pip3', 'winget', 'dotnet', 'git')
            $env:COMP_WORDS | Should -Be 'previous words'
            (Test-Path Env:COMP_CWORD) | Should -BeFalse
            $env:PIP_AUTO_COMPLETE | Should -Be 'previous mode'
            [Console]::InputEncoding.CodePage | Should -Be 437
            [Console]::OutputEncoding.CodePage | Should -Be 850
        }
        finally {
            $env:PATH = $savedPath
            $env:COMP_WORDS = $savedWords
            $env:COMP_CWORD = $savedIndex
            $env:PIP_AUTO_COMPLETE = $savedMode
            [Console]::InputEncoding = $savedInput
            [Console]::OutputEncoding = $savedOutput
        }
    }
    It 'winget completes its own subcommands' {
        if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Set-ItResult -Skipped -Because 'winget not installed' }
        Get-Completion 'winget ins' | Should -Contain 'install'
    }
    It 'pip completes its own subcommands' {
        if (-not (Get-Command pip -CommandType Application -ErrorAction SilentlyContinue)) { Set-ItResult -Skipped -Because 'pip not installed' }
        Get-Completion 'pip ins' | Should -Contain 'install'
    }
}

Describe 'Completion regression checks' {
    BeforeAll {
        $script:oldCache = $env:PROFILE_COMPLETION_CACHE
        $env:PROFILE_COMPLETION_CACHE = Join-Path $TestDrive 'generated'
        $script:generator = Join-Path $TestDrive 'generate.ps1'
        $script:sourceFile = Join-Path $TestDrive 'input.txt'
        'Get-Content -LiteralPath $args[0]', 'exit ([int]$args[1])' | Set-Content $generator
        function Invoke-FixtureRefresh($Source, $Code = 0) {
            $ProfileCompletionTools = [ordered]@{ pwsh = @('-NoProfile', '-File', $generator, $sourceFile, "$Code") }
            Set-Content -LiteralPath $sourceFile -Value $Source
            Update-ProfileCompletion
        }
    }
    AfterAll { $env:PROFILE_COMPLETION_CACHE = $oldCache }

    It 'changes only script-scope declaration names' {
        $source = @'
$x = "
function literal
"
$y = @"
filter literal
"@
$z = @'
function literal
ENDQUOTE
<#
function comment {}
#>
function script:LocalHelper {}
function global:Already {}
if ($true) {
    FuNcTiOn FixtureOuter { function Inner { 'done' }; Inner }
}
try { filter FixtureFilter { $_ } } finally {}
$nested = { function Nested {} }
Register-ArgumentCompleter -Native -CommandName fixturehelper -ScriptBlock { FixtureOuter | FixtureFilter }
'@ -replace 'ENDQUOTE', ("'" + '@')
        $result = Invoke-FixtureRefresh $source
        $result.Status | Should -Be cached
        $expected = $source.Replace('FuNcTiOn FixtureOuter','FuNcTiOn global:FixtureOuter').Replace('filter FixtureFilter','filter global:FixtureFilter')
        (Get-Content -Raw $result.File).TrimEnd() | Should -BeExactly ($expected -replace '\r?\n', [Environment]::NewLine)
        $cache = Join-Path $TestDrive 'fixturehelper.ps1'
        Copy-Item -LiteralPath $result.File -Destination $cache
        Register-ProfileCachedCompletion $cache
        foreach ($press in 1,2) { (TabExpansion2 'fixturehelper d' 15).CompletionMatches.CompletionText | Should -Contain done }
    }

    It 'recognizes static registration and protects the last good file' {
        foreach ($command in @(
            'Register-ArgumentCompleter'
            'Microsoft.PowerShell.Core\Register-ArgumentCompleter'
            '& "Register-ArgumentCompleter"'
            'function Wrapper { Register-ArgumentCompleter }; Wrapper'
            '$cmd = "Register-ArgumentCompleter"; & $cmd'
        )) {
            $result = Invoke-FixtureRefresh $command
            $result.Status | Should -Be cached -Because $command
            $result.Tool | Should -Be pwsh
        }
        $hash = (Get-FileHash $result.File).Hash
        foreach ($bad in @('# Register-ArgumentCompleter', '"Register-ArgumentCompleter"', 'Get-Date',
            '$cmd="Register-ArgumentCompleter"; $cmd="other"; & $cmd', '& $unknown', 'Register-ArgumentCompleter {', 'Register-ArgumentCompleter')) {
            $result = Invoke-FixtureRefresh $bad ([int]($bad -eq 'Register-ArgumentCompleter'))
            $result.Status | Should -Be failed
            (Get-FileHash $result.File).Hash | Should -Be $hash
            @(Get-ChildItem $env:PROFILE_COMPLETION_CACHE).Count | Should -Be 1
        }
    }

    It 'matches preloaded completion for whitespace, offsets and mid-line edits' {
        $cache = Join-Path $TestDrive 'fixturecursor.ps1'
        @'
$global:loads++
Register-ArgumentCompleter -Native -CommandName fixturecursor -ScriptBlock {
    param($word, $commandAst, $cursor)
    $global:seen = "$word|$($commandAst.Extent.Text)|$($commandAst.Extent.StartOffset)|$cursor"
    "answer$cursor"
}
'@ | Set-Content $cache
        $probe = Join-Path $TestDrive 'probe.ps1'
        @'
param($Library, $Cache, $Mode)
. $Library
foreach ($inputLine in 'fixturecursor |','  fixturecursor a|','1; fixturecursor a|','1 | fixturecursor a|',
    '$(fixturecursor a|)',"1`nfixturecursor a|",'fixturecursor "a"|','fixturecursor a|bc more') {
    $pos = $inputLine.LastIndexOf('|')
    $line = $inputLine.Remove($pos, 1)
    $global:loads = 0
    if ($Mode -eq 'lazy') { Register-ProfileCachedCompletion $Cache } else { . $Cache }
    foreach ($press in 1,2) {
        $global:seen = ''
        $result = TabExpansion2 $line $pos
        $matchesText = $result.CompletionMatches.CompletionText -join ','
        $index = $result.ReplacementIndex
        $length = $result.ReplacementLength
        $edit = $line.Remove($index, $length).Insert($index, $matchesText)
        if ($matchesText -ne "answer$pos" -or $global:loads -ne 1) { throw "Bad completion for $inputLine" }
        "$global:seen|$matchesText|$index|$length|$edit".Replace("`n", ' ')
    }
}
'@ | Set-Content $probe
        $library = Join-Path $Root 'profile-completion.ps1'
        $direct = & $Exe -NoProfile -File $probe $library $cache direct
        $LASTEXITCODE | Should -Be 0
        $lazy = & $Exe -NoProfile -File $probe $library $cache lazy
        $LASTEXITCODE | Should -Be 0
        $lazy | Should -BeExactly $direct
    }

    It 'attempts a broken cache once and leaves other registrations active' {
        $global:fixtureAttempts = 0
        try {
            foreach ($body in 'throw "broken"', '# no registration') {
                $file = Join-Path $TestDrive 'fixturebroken.ps1'
                '$global:fixtureAttempts++', $body | Set-Content $file
                Register-ProfileCachedCompletion $file
                Register-ArgumentCompleter -Native -CommandName fixtureother -ScriptBlock { 'other' }
                foreach ($press in 1,2) {
                    $null = TabExpansion2 'fixturebroken a' 15
                    (TabExpansion2 'fixtureother o' 14).CompletionMatches.CompletionText | Should -Contain other
                }
            }
            $global:fixtureAttempts | Should -Be 2
            'Register-ArgumentCompleter -Native -CommandName fixturebroken -ScriptBlock { "again" }' | Set-Content $file
            $repair = Join-Path $TestDrive 'retry.ps1'
            @'
param($Library, $File)
. $Library
Register-ProfileCachedCompletion $File
(TabExpansion2 'fixturebroken a' 15).CompletionMatches.CompletionText
'@ | Set-Content $repair
            & $Exe -NoProfile -File $repair (Join-Path $Root 'profile-completion.ps1') $file | Should -Be again
        }
        finally { Remove-Variable fixtureAttempts -Scope Global }
    }

    It 'skips unsupported aliases whole and preserves quoted single names' {
        $configFile = Join-Path $TestDrive 'aliases'
        @('Host="my host" "plain" other !excluded *.test # comment',
          'Host good "unfinished alias', 'Host valid') | Set-Content $configFile
        (Get-SshConfigHost $configFile).Host | Should -Be @('plain','other','good','valid')
    }

    It 'prefers literal brackets but still expands intentional patterns' {
        $folder = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'SSH [lab]'))
        $decoy = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'SSH l'))
        Set-Content -LiteralPath (Join-Path $folder.FullName '[ab].txt') -Value 'Host literal'
        Set-Content -LiteralPath (Join-Path $folder.FullName 'a.txt') -Value 'Host wrong'
        Set-Content -LiteralPath (Join-Path $folder.FullName 'a.conf') -Value 'Host right'
        Set-Content -LiteralPath (Join-Path $decoy.FullName 'a.conf') -Value 'Host wrong'
        Set-Content -LiteralPath (Join-Path $TestDrive 'a.ini') -Value 'Host glob'
        $configFile = Join-Path $TestDrive 'brackets'
        ('Include "{0}/[ab].txt" "{0}/*.conf" "{1}/[ab].ini"' -f $folder.FullName, $TestDrive) | Set-Content $configFile
        (Get-SshConfigHost $configFile).Host | Should -Be @('literal','right','glob')
    }

    It 'reads UTF-8 through level five and stops cycles and Match inheritance' {
        foreach ($level in 0..6) {
            $encoding = if ($level % 2) { 'utf8BOM' } else { 'utf8NoBOM' }
            $next = Join-Path $TestDrive "level$($level + 1)"
            @("Host h$level", "User caf$([char]233)$level", 'Match all', 'Port 1', "Include `"$next`"") |
                Set-Content (Join-Path $TestDrive "level$level") -Encoding $encoding
        }
        $first = Join-Path $TestDrive 'level0'
        $records = Get-SshConfigHost $first
        $records.Host | Should -Be @('h0','h1','h2','h3','h4','h5')
        $records.User | Should -Be @(0..5 | ForEach-Object { "caf$([char]233)$_" })
        $records[0].Port | Should -BeNullOrEmpty
        "Include `"$first`"" | Set-Content (Join-Path $TestDrive 'level3')
        (Get-SshConfigHost $first).Host | Should -Be @('h0','h1','h2')
    }

    It 'keeps native stderr out of candidates and restores absent and zero exit codes' {
        $saved = Get-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue
        try {
            Remove-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue
            Invoke-ProfileCompletionCommand fixturemissingexe | Should -BeNullOrEmpty
            Invoke-ProfileCompletionCommand pwsh -NoProfile -Command 'exit 0' | Should -BeNullOrEmpty
            Invoke-ProfileCompletionCommand pwsh -NoProfile -Command '[Console]::Error.WriteLine("error"); exit 2' | Should -BeNullOrEmpty
            Get-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
            $global:LASTEXITCODE = 0
            Invoke-ProfileCompletionCommand pwsh -NoProfile -Command '"ok"; [Console]::Error.WriteLine("error"); exit 2' | Should -Be ok
            $diagnostic = & {
                $VerbosePreference = 'Continue'
                Invoke-ProfileCompletionCommand pwsh -NoProfile -Command 'exit 2' 4>&1
            }
            $diagnostic | Should -Match 'pwsh exited with code 2'
            $global:LASTEXITCODE | Should -Be 0
        }
        finally {
            if ($saved) { $global:LASTEXITCODE = $saved.Value }
            else { Remove-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue }
        }
    }
}

Describe 'Cached completion scripts' {
    It 'registers configured built-in and custom caches after local snippets, leaving other files inactive' {
        $dir = Join-Path $TestDrive 'configured-cache'
        $cache = New-Item -ItemType Directory -Path (Join-Path $dir 'cache') -Force
        $snippets = New-Item -ItemType Directory -Path (Join-Path $dir 'profile.d') -Force
        Copy-Item -LiteralPath $ProfilePath, (Join-Path $Root 'profile-completion.ps1') -Destination $dir
        Set-Content -LiteralPath (Join-Path $snippets.FullName '90-local.ps1') -Value "`$ProfileCompletionTools['fixturecustom'] = @()"
        foreach ($tool in 'fixturecustom', 'fixtureremoved') {
            Set-Content -LiteralPath (Join-Path $dir "$tool.cmd") -Value '@exit /b 0'
        }
        Set-Content -LiteralPath (Join-Path $cache.FullName 'gh.ps1') -Value '# built-in cache'
        Set-Content -LiteralPath (Join-Path $cache.FullName 'fixturecustom.ps1') -Value 'Register-ArgumentCompleter -Native -CommandName fixturecustom -ScriptBlock { "fixture-result" }'
        $marker = Join-Path $dir 'removed-ran'
        Set-Content -LiteralPath (Join-Path $cache.FullName 'fixtureremoved.ps1') -Value "Set-Content -LiteralPath '$($marker.Replace("'", "''"))' -Value ran"
        $profileCopy = (Join-Path $dir 'profile.ps1').Replace("'", "''")
        $cachePath = $cache.FullName.Replace("'", "''")
        $binPath = $dir.Replace("'", "''")
        $out = Invoke-Child @"
`$env:PROFILE_COMPLETION_CACHE = '$cachePath'
`$env:PATH = '$binPath;' + `$env:PATH
Import-Module PSReadLine
. '$profileCopy'
@(`$ProfileCompletionScripts.Keys | Sort-Object) -join ','
@((TabExpansion2 'fixturecustom f' 15).CompletionMatches | ForEach-Object CompletionText) -join ','
`$null = TabExpansion2 'fixtureremoved f' 16
[bool](Test-Path -LiteralPath '$($marker.Replace("'", "''"))')
"@
        $out | Should -Be @('fixturecustom,gh', 'fixture-result', 'False')
    }
    BeforeAll {
        $script:Results = Update-ProfileCompletion
        $script:Cached = @($Results | Where-Object Status -eq 'cached' | ForEach-Object Tool)
    }
    It 'caches every installed tool and reports the rest' {
        foreach ($r in $Results) {
            $installed = [bool](Get-Command $r.Tool -CommandType Application -ErrorAction SilentlyContinue)
            if ($installed) { $r.Status | Should -Be 'cached' } else { $r.Status | Should -Be 'not installed' }
        }
        foreach ($tool in $Cached) { Join-Path $env:PROFILE_COMPLETION_CACHE "$tool.ps1" | Should -Exist }
    }
    It 'the stand-in completer loads <Tool> on first Tab and completes "<Line>"' -ForEach @(
        @{ Tool = 'gh'; Line = 'gh rep'; Expect = 'repo' }
        @{ Tool = 'kubectl'; Line = 'kubectl ge'; Expect = 'get' }
        @{ Tool = 'helm'; Line = 'helm ins'; Expect = 'install' }
        # Ambiguous Docker prefixes return display descriptions alongside the names.
        @{ Tool = 'docker'; Line = 'docker vers'; Expect = 'version' }
        @{ Tool = 'rustup'; Line = 'rustup too'; Expect = 'toolchain' }
        @{ Tool = 'starship'; Line = 'starship comp'; Expect = 'completions' }
        @{ Tool = 'uv'; Line = 'uv sel'; Expect = 'self' }
    ) {
        if ($Cached -notcontains $Tool) { Set-ItResult -Skipped -Because "$Tool not installed" }
        $file = Join-Path $env:PROFILE_COMPLETION_CACHE "$Tool.ps1"
        [string[]]$versionArgs = switch ($Tool) {
            'kubectl' { 'version', '--client' }
            'helm' { 'version', '--short' }
            default { '--version' }
        }
        $version = & (Get-Command $Tool -CommandType Application | Select-Object -First 1).Source @versionArgs 2>$null | Select-Object -First 1
        $form = if (Select-String -LiteralPath $file -Pattern '^\s*Register-ArgumentCompleter\b' -Quiet) { 'direct' } else { 'other' }
        Write-Information "$Tool cached ($form registration), $version" -InformationAction Continue
        Register-ProfileCachedCompletion -Path $file
        Get-Completion $Line | Should -Contain $Expect
        Get-Completion $Line | Should -Contain $Expect   # second Tab: the real completer
    }
    It 'tries an unsigned cached script once under AllSigned, then falls back silently' {
        $dir = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'allsigned') -Force
        $marker = Join-Path $dir.FullName 'cache-ran'
        Set-Content -LiteralPath (Join-Path $dir.FullName 'fixturesigned.ps1') -Value @(
            "Set-Content -LiteralPath '$marker' -Value ran"
            'Register-ArgumentCompleter -Native -CommandName fixturesigned -ScriptBlock { "fixture-result" }')
        # The policy is set after the (unsigned) profile has loaded, for this child process only.
        $child = @"
`$env:PROFILE_COMPLETION_CACHE = '$($dir.FullName)'
Import-Module PSReadLine
. '$ProfilePath'
Register-ProfileCachedCompletion -Path '$($dir.FullName)\fixturesigned.ps1'
Set-ExecutionPolicy -Scope Process -ExecutionPolicy POLICY -Force -ErrorAction SilentlyContinue
'policy ' + (Get-ExecutionPolicy)
'before ' + `$ProfileCompletionScripts.ContainsKey('fixturesigned')
'first ' + (@((TabExpansion2 'fixturesigned f' 15).CompletionMatches | ForEach-Object CompletionText) -contains 'fixture-result')
'after ' + `$ProfileCompletionScripts.ContainsKey('fixturesigned')
'second ' + (@((TabExpansion2 'fixturesigned f' 15).CompletionMatches | ForEach-Object CompletionText) -contains 'fixture-result')
"@
        # Control: the same script loads when the policy allows it.
        Invoke-Child $child.Replace('POLICY', 'Bypass') |
            Should -Be @('policy Bypass', 'before True', 'first True', 'after False', 'second True')
        $marker | Should -Exist
        Remove-Item -LiteralPath $marker
        Invoke-Child $child.Replace('POLICY', 'AllSigned') |
            Should -Be @('policy AllSigned', 'before True', 'first False', 'after False', 'second False')
        $marker | Should -Not -Exist
    }
    It 'previews cache writes and stale removals without running the generator or changing files' {
        $previousCache = $env:PROFILE_COMPLETION_CACHE
        $env:PROFILE_COMPLETION_CACHE = Join-Path $TestDrive 'cache-whatif'
        $marker = Join-Path $TestDrive 'generator-ran'
        $exe = (Get-Process -Id $PID).ProcessName
        $previousTools = $global:ProfileCompletionTools
        $global:ProfileCompletionTools = [ordered]@{
            $exe = @('-NoProfile', '-Command', "Set-Content -LiteralPath '$($marker.Replace("'", "''"))' -Value ran")
            pfcabsentfixture = @()
        }
        try {
            $results = Update-ProfileCompletion -WhatIf
            ($results | Where-Object Tool -eq $exe).Status | Should -Be 'would cache'
            ($results | Where-Object Tool -eq 'pfcabsentfixture').Status | Should -Be 'not installed'
            $env:PROFILE_COMPLETION_CACHE | Should -Not -Exist

            New-Item -ItemType Directory -Path $env:PROFILE_COMPLETION_CACHE | Out-Null
            $stale = Join-Path $env:PROFILE_COMPLETION_CACHE 'pfcabsentfixture.ps1'
            $current = Join-Path $env:PROFILE_COMPLETION_CACHE "$exe.ps1"
            Set-Content -LiteralPath $stale -Value '# stale'
            Set-Content -LiteralPath $current -Value '# current'
            $results = Update-ProfileCompletion -WhatIf
            ($results | Where-Object Tool -eq 'pfcabsentfixture').Status | Should -Be 'would remove stale cache'
            ($results | Where-Object Tool -eq $exe).Status | Should -Be 'would cache'
            Get-Content -LiteralPath $stale | Should -Be '# stale'
            Get-Content -LiteralPath $current | Should -Be '# current'
            $marker | Should -Not -Exist
            $global:ProfileCompletionTools = [ordered]@{ pfcabsentfixture = @() }
            (Update-ProfileCompletion).Status | Should -Be 'not installed'
            $stale | Should -Not -Exist
            Get-Content -LiteralPath $current | Should -Be '# current'
        }
        finally {
            $global:ProfileCompletionTools = $previousTools
            $env:PROFILE_COMPLETION_CACHE = $previousCache
        }
    }
}

Describe 'Built-in profile help' -Tag ProfileHelp {
    BeforeAll {
        $topics = 'file','sys','net','ssh','git','term'
        $helpAliases = @('h','aliashelp') + @($topics | ForEach-Object { "${_}help" })
        # PowerShell reports '&' as InvocationName for indirect calls.
        $calls = @{file={FileHelp -Plain}; sys={SysHelp -Plain}; net={NetHelp -Plain}; ssh={SshHelp -Plain}; git={GitHelp -Plain}; term={TermHelp -Plain}}
        $ProfileHelpWidth = 80
        $source = Get-Content -Raw -LiteralPath $ProfilePath
        $trees = foreach ($file in 'profile.ps1','profile-completion.ps1') {
            [Management.Automation.Language.Parser]::ParseFile((Join-Path $Root $file), [ref]$null, [ref]$null)
        }
        $functionAst = $trees[0].Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Show-ProfileHelp'}, $true)
        function Get-HelpAssignment($Name) {
            $functionAst.Body.Find({param($n)
                $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq ('$' + $Name)
            }, $true).Right
        }
        $rows = if ($functionAst) {
            (Get-HelpAssignment helpData).Expression.Value | ConvertFrom-Csv -Delimiter '|'
        }
        $commands = @($rows | Where-Object Kind -eq Command | ForEach-Object { $_.Names -split ',' })
        function Test-HelpReady {
            (Get-Alias h).Definition | Should -Be Show-ProfileHelp
        }
        function Get-HelpFixture {
            $dir = New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString()))
            Copy-Item -LiteralPath $ProfilePath, (Join-Path $Root 'profile-completion.ps1') -Destination $dir
            $dir.FullName
        }
    }
    It 'H1 covers the public inventory of both scripts' {
        $internal = 'prompt','Get-PromptGitBranch','Write-ProfilePrompt','Show-ProfileLocation','Enter-Location',
            'Get-ProfileCompletionLine','Invoke-ProfileCompletionCommand','Get-WslDistribution',
            'Get-ProfileCompletionCache','Register-ProfileCachedCompletion',
            'Enable-ProfilePredictor', 'Test-ProfileModule', 'Enable-ProfileCommandNotFound', 'Install-ProfileCommandNotFound',
            'Invoke-ProfileSsh', 'Get-ProfileSshSetting', 'Add-ProfileSshConfigHost',
            'Get-ProfileSshFileProblem', 'Repair-ProfileSshFile', 'Test-ProfileSshConfigSyntax', 'Invoke-ProfileEditor',
            'Get-ProfileModuleRoot', 'Get-ProfileRestartReason', 'Get-ProfileToolInfo',
            'ConvertTo-ProfileOsc', 'Test-ProfileTabAlertHost', 'Get-ProfileTabAlertConfig', 'Get-ProfileTabColorCode',
            'Update-ProfileTabAlert', 'Start-ProfileTabInputAlert', 'Stop-ProfileTabInputAlert',
            'powershell'   # an alias only after "psdefault 7"
        $inventory = foreach ($tree in $trees) {
            foreach ($node in $tree.FindAll({param($n)
                $n -is [Management.Automation.Language.FunctionDefinitionAst] -or
                    ($n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Set-Alias')
            }, $true)) {
                $parent = $node.Parent
                while ($parent -and $parent -isnot [Management.Automation.Language.FunctionDefinitionAst]) { $parent = $parent.Parent }
                if ($parent) { continue }
                if ($node -is [Management.Automation.Language.FunctionDefinitionAst]) { $node.Name }
                else {
                    $parts = $node.CommandElements.Extent.Text
                    $index = [array]::IndexOf($parts, '-Name')
                    if ($index -lt 0) { $index = 0 }
                    $parts[$index + 1]
                }
            }
        }
        foreach ($name in $inventory) {
            if ($name -notin ($internal + $helpAliases + 'Show-ProfileHelp')) { $commands | Should -Contain $name }
        }
        $commands | Should -Contain mkcd
        $commands | Should -Contain mcd
    }
    It 'H2 resolves every command by type and every alias by target' {
        $commands.Count | Should -BeGreaterThan 0
        $targets = @{np='notepad.exe'; which='Get-Command'; mcd='mkcd'; 'ssh-copy-id'='sshcopyid'; cd='Enter-Location'; history='Get-History'; r='Invoke-History'}
        $builtins = @($rows | Where-Object Kind -eq Builtin | ForEach-Object Names)
        $builtins | Should -Contain history
        $builtins | Should -Contain r
        foreach ($name in ($commands + $builtins)) {
            $cmd = Get-Command -Name $name -ErrorAction Stop
            if ($targets.ContainsKey($name)) {
                $cmd.CommandType | Should -Be Alias
                $cmd.Definition | Should -Be $targets[$name]
            }
            else {
                $cmd.CommandType | Should -Be Function
                $cmd.ScriptBlock.File | Should -BeIn @($ProfilePath, (Join-Path $Root 'profile-completion.ps1'))
            }
        }
    }
    It 'H3 routes menu and topic names' {
        Test-HelpReady
        $menu = h -Plain
        $menu[1] | Should -Match 'POWERSHELL PROFILE HELP'
        aliashelp -Plain | Should -Be $menu
        Show-ProfileHelp -Plain | Should -Be $menu
        h '' -Plain | Should -Be $menu
        foreach ($topic in $topics) {
            $name = $topic + 'help'
            $screen = & $calls[$topic]
            $screen[0] | Should -Not -Be $menu[0]
            h $topic -Plain | Should -Be $screen
            h $name -Plain | Should -Be $screen
        }
    }
    It 'H4 promotes exact groups and keeps each matching row once' {
        Test-HelpReady
        $hits = (h grep -Plain) -join "\n"
        $hits | Should -Match 'Search.*grep PATTERN.*Examples.*grep -r TODO'
        h 'git switch' -Plain | Out-String | Should -Match 'git switch'
        h nosuchthing -Plain | Should -Be 'No help for "nosuchthing". Type h for the topics.'
        $dir = Get-HelpFixture
        $fixture = @'
file|First|Example||before|needle
file|Later|Example||middle|needle
file|Later|Command|needle|needle|needle
file|Later|Example||after|needle
'@
        $file = Join-Path $dir profile.ps1
        $source.Replace('Topic|Section|Kind|Names|Usage|Description', "Topic|Section|Kind|Names|Usage|Description`n$fixture") | Set-Content $file
        $out = Invoke-Child "Import-Module PSReadLine; . '$file'; `$ProfileHelpWidth=80; h needle -Plain"
        ($out -join ' ') | Should -Match 'Later.*needle.*needle.*middle.*after.*First.*before'
        @($out -match 'Later|First').Count | Should -Be 2
        @($out -match 'needle').Count | Should -Be 4
    }
    It 'H5 fits every label and description into intact 80-column boxes' {
        Test-HelpReady
        foreach ($row in $rows) {
            if ($row.Usage.Length -gt 26 -or $row.Description.Length -gt 49) { throw "Overflow in $($row.Usage)" }
        }
        foreach ($query in (@('') + $topics + @('grep','..','$Profile','ssh'))) {
            $screen = h $query -Plain
            foreach ($line in $screen) { if ($line -and $line.Length -ne 80) { throw "Bad width: $line" } }
            $section = if ($query) { $query } else { 'menu' }
            foreach ($row in $rows | Where-Object Topic -eq $section) {
                if (-not ($screen -join ' ').Contains($row.Usage.PadRight(27) + $row.Description)) {
                    throw "Missing row $($row.Usage)"
                }
            }
        }
    }
    It 'H6 sends plain strings downstream and filters actual rows' {
        Test-HelpReady
        foreach ($query in '','net','grep') {
            h $query | ForEach-Object { if ($_ -isnot [string] -or $_.Contains([char]27)) { throw 'Invalid pipeline text' } }
        }
        (h | grep git).Line | Out-String | Should -Match 'githelp\s+Git shortcuts'
        (nethelp | grep ssh).Line | Out-String | Should -Match 'Get-SshConfigHost\s+'
        (h | grep ProfileHelpWidth).Line | Out-String | Should -Match '\$ProfileHelpWidth\s+Help width'
        h | grep nosuchthing | Should -BeNullOrEmpty
        h | Set-Content "$TestDrive/help.txt"
        Get-Content "$TestDrive/help.txt" | Should -Be (h -Plain)
    }
    It 'H7 wraps every screen without losing or reordering words' {
        Test-HelpReady
        $ProfileHelpWidth = 60
        foreach ($topic in (@('menu') + $topics)) {
            $screen = if ($topic -eq 'menu') { h -Plain } else { h $topic -Plain }
            $text = ($screen -join ' ') -replace '\s+', ' '
            $text | Should -Not -Match '[\u2500-\u257f]'
            $start = 0
            foreach ($row in $rows | Where-Object Topic -eq $topic) {
                $start = $text.IndexOf("$($row.Usage) $($row.Description)", $start)
                if ($start -lt 0) { throw "Missing or misplaced $($row.Usage)" }
                $start++
            }
        }
    }
    It 'H8 preserves ASCII, history and a snippet override across reloads' {
        $source | Should -Not -Match '[^\x00-\x7f]'
        Test-HelpReady
        (Get-Alias history).Definition | Should -Be Get-History
        (Get-Alias r).Definition | Should -Be Invoke-History
        $dir = Get-HelpFixture
        $null = New-Item -ItemType Directory "$dir/profile.d"
        Set-Content "$dir/profile.d/90-local.ps1" 'Set-Alias h Get-History; $ProfileHelpWidth = 81'
        Invoke-Child @"
Import-Module PSReadLine
foreach (`$i in 1,2) {
    . '$dir/profile.ps1'
    (Get-Alias h).Definition
    `$ProfileHelpWidth
    [bool]((aliashelp -Plain) -match 'POWERSHELL PROFILE HELP')
}
"@ | Should -Be @('Get-History','81','True','Get-History','81','True')
    }
    It 'H9 leaves help absent without PSReadLine' {
        Invoke-Child @"
. '$ProfilePath'
(Get-Alias h).Definition
Get-Command aliashelp,filehelp,syshelp,nethelp,sshhelp,githelp,termhelp,Show-ProfileHelp -ErrorAction SilentlyContinue
Get-Variable ProfileHelpWidth -ErrorAction SilentlyContinue
"@ | Should -Be 'Get-History'
    }
    It 'H10 maps every help alias regardless of case' {
        Test-HelpReady
        (Get-Command Show-ProfileHelp).CommandType | Should -Be Function
        foreach ($name in $helpAliases) {
            (Get-Alias $name).Definition | Should -Be Show-ProfileHelp
        }
        AliasHelp -Plain | Should -Be (H -Plain)
        h GitHelp -Plain | Should -Be (GiThElP -Plain)
        h GIT -Plain | Should -Be (githelp -Plain)
    }
    It 'H11 matches punctuation literally and prioritizes the parent command' {
        Test-HelpReady
        (h .. -Plain)[1] | Should -Match '\s\.\.\s'
        foreach ($q in '$Profile','..','[','[1]','*') {
            $screen = h $q -Plain
            $expected = @($rows | Where-Object {
                ($_.Topic -ne 'menu' -or $_.Section -eq 'Profile') -and
                    ("$($_.Names) $($_.Usage) $($_.Description)").Contains($q)
            })
            if (!$expected) { $screen | Should -Be "No help for `"$q`". Type h for the topics." }
            else {
                @($screen -match '^\u2502').Count | Should -Be $expected.Count
                foreach ($row in $expected) { ($screen -join ' ').Contains($row.Usage.PadRight(27) + $row.Description) | Should -BeTrue }
            }
        }
    }
    It 'H12 preserves plain output in captures and escapes controls' {
        Test-HelpReady
        foreach ($call in {h -Plain},{githelp -Plain},{h grep -Plain}) {
            $lines = & $call
            ($lines -join '') | Should -Not -Match '\x1b'
            & $call > "$TestDrive/plain.txt"
            Get-Content "$TestDrive/plain.txt" | Should -Be $lines
            & $call | ForEach-Object { $_ } | Should -Be $lines
        }
        $message = h "none`e[31m`r`n" -Plain
        $message | Should -Not -Match '[\x00-\x1f\x7f-\x9f]'
        $message | Should -Match '\\u001B.*\\u000D\\u000A'
    }
    It 'H13 clamps widths, bypasses the reader and falls back safely' {
        Test-HelpReady
        $resolve = (Get-HelpAssignment resolveHelpWidth).Expression.ScriptBlock.GetScriptBlock()
        $counter = @{Calls=0}
        $reader = { $counter.Calls++; 51 }
        foreach ($w in 1,19,20,21,40,60,79,80,81,120) {
            $ProfileHelpWidth = $w
            $limit = [Math]::Max(20,[Math]::Min(80,$w))
            & $resolve $w $reader | Should -Be ([Math]::Max(20,$w))
            $lines = h -Plain
            ($lines[0] -match '^\u2554') | Should -Be ($w -ge 80)
            $long = h ('z' * 200) -Plain
            ($long -join '' -replace ' ','') | Should -Be ('Nohelpfor"' + ('z'*200) + '".Typehforthetopics.')
            foreach ($line in ($lines + $long)) { if ($line.Length -gt $limit) { throw "Overflow at $w" } }
        }
        $counter.Calls | Should -Be 0
        foreach ($bad in 0,-1,20.5,'wide',2147483648) { & $resolve $bad $reader | Should -Be 51 }
        foreach ($w in 1,19,20,79,80,120) { & $resolve 0 { $w } | Should -Be ([Math]::Max(20,$w)) }
        foreach ($bad in $null,0,-1,'wide') { & $resolve 0 { $bad } | Should -Be 60 }
        & $resolve 0 { throw 'no console' } | Should -Be 60
    }
    It 'H14 binds a single query only on menu entry points' {
        Test-HelpReady
        foreach ($call in {h -Count 5},{h -r},{h -o},{h git switch},{githelp grep},{githelp ''},{githelp -Query ''},{githelp -Query grep}) {
            $call | Should -Throw
        }
        h 5 -Plain | Should -Be (h '5' -Plain)
        h '-r' -Plain | Should -Be (h -Query '-r' -Plain)
        h -Plain git | Should -Be (githelp -Plain)
        h -p | Should -Be (h -Plain)
    }
    It 'H15 searches maintenance, settings, keys, prompt and all completion families' {
        Test-HelpReady
        foreach ($q in 'Edit-Profile','Update-ProfileCompletion','$ProfileVersion','$ProfileLoadMs','$ProfileSource',
            '$ProfileCdList','$ProfilePromptPathDepth','$ProfilePromptStyle','promptstyle','$ProfileCompletionTools','$ProfileHelpWidth','Ctrl+R','user@HOST') {
            ((h $q -Plain) -join ' ').Contains($q) | Should -BeTrue
            ((h $q -Plain) -join ' ') | Should -Not -Match 'No help for'
        }
        foreach ($q in ('ssh scp sftp tn Test-NetConnection Enter-PSSession New-PSSession Invoke-Command git gsw gpu gpl gb gd glog pkill pgrep wsl pip pip3 winget dotnet gh kubectl helm docker starship uv rustup' -split ' ')) {
            $screen = if ($q -eq 'git') { termhelp -Plain } else { h $q -Plain }
            ($screen -join ' ') | Should -Match ('Tab completion.*?\b' + $q + '\b')
        }
    }
    It 'shows color on the main page and every color name in termhelp and h color' {
        Test-HelpReady
        (h -Plain) -join ' ' | Should -Match '\bh color\b'
        foreach ($name in Get-Completion 'color ') { (termhelp -Plain) -join ' ' | Should -Match "\b$name\b" }
        $screen = (h color -Plain) -join ' '
        foreach ($name in Get-Completion 'color ') { $screen | Should -Match "\b$name\b" }
        foreach ($look in 'quake', 'matrix', 'amber', 'c64') { (h $look -Plain) -join ' ' | Should -Match "\b$look\b.*whole pane" }
    }
    It 'shows title on the main page, and how to combine it with color' {
        Test-HelpReady
        (h -Plain) -join ' ' | Should -Match '\bh title\b'
        foreach ($screen in (termhelp -Plain), (h title -Plain)) {
            $screen -join ' ' | Should -Match 'title web01; color red'
            $screen -join ' ' | Should -Match 'title reset; color reset'
            $screen -join ' ' | Should -Match 'Ask for a name; any characters work'
            $screen -join ' ' | Should -Match 'Rename Tab, Ctrl\+Shift\+R'
        }
    }
    It 'shows tabglow and its settings in termhelp and search' {
        Test-HelpReady
        $screen = (termhelp -Plain) -join ' '
        $screen | Should -Match 'tabglow \[off\]'
        foreach ($q in 'tabglow', '$ProfileTabAlertSeconds', '$ProfileTabAlertOnFailure', '$ProfileTabAlertOnInput', '$ProfileTabAlertBell') {
            ((h $q -Plain) -join ' ').Contains($q) | Should -BeTrue
        }
    }
    It 'shows promptstyle, each style and how to keep one in termhelp and h promptstyle' {
        Test-HelpReady
        foreach ($screen in ((termhelp -Plain) -join ' '), ((h promptstyle -Plain) -join ' ')) {
            $screen | Should -Match 'promptstyle \[NAME\]'
            foreach ($name in 'classic', 'framework', 'minimal', 'off') { $screen | Should -Match "promptstyle $name\b" }
            $screen | Should -Match ([regex]::Escape('$ProfilePromptStyle') + '\s+Keep a style')
        }
    }
    It 'describes the branches that git switch completes' {
        Test-HelpReady
        ((termhelp -Plain) -join ' ') | Should -Match 'git switch, gsw\s+Local and remote branches, no remote prefix'
    }
    It 'H16 reloads silently without leaking helpers or state' {
        Test-HelpReady
        Invoke-Child @"
Import-Module PSReadLine
. '$ProfilePath'
`$first = h -Plain
`$names = @(Get-ChildItem Function:,Variable:,Alias: | ForEach-Object Name)
. '$ProfilePath'
`$again = h -Plain
(`$first -join '') -ceq (`$again -join '')
Get-ChildItem Function:,Variable:,Alias: | Where-Object { `$_.Name -notin (`$names + 'names' + 'again') } | ForEach-Object Name
(Get-Alias h).Definition
"@ | Should -Be @('True','Show-ProfileHelp')
    }
}
