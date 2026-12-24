<#
    Pester tests for Install-Profile.ps1. Every run installs into a scratch
    Documents folder under TestDrive (-DocumentsPath), never the real one.
#>

BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Installer = Join-Path $Root 'Install-Profile.ps1'
    $script:Source = Join-Path $Root 'profile.ps1'
    $script:Exe = (Get-Process -Id $PID).Path
    $script:Version = (Select-String -LiteralPath $Source -Pattern "^\`$global:ProfileVersion\s*=\s*'([^']+)'").Matches[0].Groups[1].Value

    function New-Docs {
        $docs = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $docs | Out-Null
        $docs
    }
    function Install {
        param([string]$Docs, [hashtable]$Extra = @{})
        & $Installer -DocumentsPath $Docs -SkipCompletionCache @Extra 3>$null 6>$null
    }

    # Generate byte-distinct pairs, including a NUL and no final newline.
    function Set-Pair($Dir, $Value) {
        [void][IO.Directory]::CreateDirectory($Dir)
        foreach ($name in 'profile.ps1','profile-completion.ps1') {
            [IO.File]::WriteAllText("$Dir\$name", "# $Value`0$name")
        }
    }
    function Get-State($Dir) {
        @(Get-ChildItem -LiteralPath $Dir -Force -Recurse | Sort-Object FullName | ForEach-Object {
            $digest = if (-not $_.PSIsContainer) { (Get-FileHash -LiteralPath $_.FullName).Hash }
            "$($_.FullName) $($_.Attributes) $digest"
        }) -join ';'
    }
    function Assert-Pair($Dir, $Value) {
        foreach ($name in 'profile.ps1','profile-completion.ps1') {
            if ($Value) { [IO.File]::ReadAllText("$Dir\$name") | Should -BeExactly "# $Value`0$name" }
            else { "$Dir\$name" | Should -Not -Exist }
        }
    }
    function Invoke-Setup($Options = @{}, $Code = 0) {
        if (-not ($Options.Undo -or $Options.Uninstall)) {
            $Options.Source = $pkg
            $Options.SkipCompletionCache = $true
        }
        $global:LASTEXITCODE = 0
        $output = & $Installer -DocumentsPath $docs @Options 3>&1 6>&1
        $LASTEXITCODE | Should -Be $Code -Because "$output"
        $output
    }
    function Assert-Stopped($Options) {
        $before = Get-State $docs
        $message = Invoke-Setup $Options 1
        (Get-State $docs) | Should -BeExactly $before
        "$message" | Should -Not -Match 'delete the folder'
        "$message"
    }
    function Add-Update($Value) {
        Set-Pair $package $Value
        $null = Invoke-Setup
        Assert-Pair $live $Value
    }
    function Get-Folder($Number) {
        $dirs = @(Get-ChildItem -LiteralPath $historyDir -Directory | Where-Object Name -Match ("^0*" + $Number + "_"))
        $dirs.Count | Should -Be 1
        $dirs[0].FullName
    }
    # Assemble interrupted states independently of installer internals.
    function New-Stage($Number = 1, $State = 'mixed') {
        $folder = Join-Path $historyDir ('{0:D4}_20261212-101010' -f $Number)
        Set-Pair "$folder\incoming" 'B'
        $entries = foreach ($item in 'profile','completion script') {
            $leaf = if ($item -eq 'profile') { 'profile.ps1' } else { 'profile-completion.ps1' }
            $prior = ''
            if (Test-Path "$live\$leaf") {
                Copy-Item "$live\$leaf" $folder
                $prior = (Get-FileHash "$folder\$leaf").Hash
            }
            $hash = (Get-FileHash "$folder\incoming\$leaf").Hash
            @{ Item = $item; PreviousHash = $prior; InstalledHash = $hash }
        }
        @{Folder = Split-Path $folder -Leaf; Files = $entries} | ConvertTo-Json | Set-Content "$folder\staging.json"
        if ($State -ne 'preparing') { [IO.File]::WriteAllText("$folder\ready",'') }
        if ($State -eq 'mixed') { Copy-Item "$folder\incoming\profile-completion.ps1" $live -Force }
        if ($State -eq 'complete') { Set-Pair $live B }
        $folder
    }
}

Describe 'Install-Profile.ps1' {
    It 'T24/T25 refuses <File> before running its body in Windows PowerShell' -ForEach @(
        @{ File = 'Install-Profile.ps1' }
        @{ File = 'profile.ps1' }
    ) {
        $legacy = Get-Command powershell.exe -CommandType Application -ErrorAction SilentlyContinue
        if (-not $legacy) { Set-ItResult -Skipped -Because 'Windows PowerShell absent'; return }
        $docs = New-Docs
        $arguments = if ($File -eq 'Install-Profile.ps1') { @('-DocumentsPath', $docs) }
        $result = & $legacy.Source -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $Root $File) @arguments 2>&1
        $LASTEXITCODE | Should -Be 1
        "$result" | Should -Match '7\.6'
        "$result" | Should -Not -Match 'ParserError|Unexpected token'
        @(Get-ChildItem $docs -Force).Count | Should -Be 0
    }

    It 'changes nothing with -WhatIf' {
        $docs = New-Docs
        $null = Install $docs @{ WhatIf = $true }
        @(Get-ChildItem -LiteralPath $docs -Recurse).Count | Should -Be 0
    }

    It 'previews the completion cache step without creating the cache' {
        $docs = New-Docs
        $savedCache = $env:PROFILE_COMPLETION_CACHE
        $env:PROFILE_COMPLETION_CACHE = Join-Path $TestDrive 'preview-cache'
        try {
            $steps = & $Installer -DocumentsPath $docs -WhatIf 3>$null 6>$null
            ($steps | Where-Object Item -eq 'completion cache').Action | Should -Be 'would update'
            $env:PROFILE_COMPLETION_CACHE | Should -Not -Exist
            @(Get-ChildItem -LiteralPath $docs -Recurse).Count | Should -Be 0
        }
        finally { $env:PROFILE_COMPLETION_CACHE = $savedCache }
    }

    It 'installs the profile and the examples' {
        $docs = New-Docs
        $steps = Install $docs
        $target = Join-Path $docs 'PowerShell\profile.ps1'
        (Get-FileHash $target).Hash | Should -Be (Get-FileHash $Source).Hash
        ($steps | Where-Object Item -eq 'profile').Action | Should -Be "installed $Version"
        (Get-FileHash (Join-Path $docs 'PowerShell\profile-completion.ps1')).Hash | Should -Be (Get-FileHash (Join-Path $Root 'profile-completion.ps1')).Hash
        Join-Path $docs 'PowerShell\profile.d\90-local.ps1.example' | Should -Exist
    }

    It 'keeps edited examples when the installer runs again' {
        $docs = New-Docs
        $null = Install $docs
        $example = Join-Path $docs 'PowerShell/profile.d/90-local.ps1.example'
        Add-Content -LiteralPath $example -Value '# my notes'
        $hash = (Get-FileHash -LiteralPath $example).Hash
        $null = Install $docs
        (Get-FileHash -LiteralPath $example).Hash | Should -Be $hash
    }

    It 'restores a working installation after a completion-only update' {
        $docs = New-Docs
        $package = New-Docs
        $profileCopy = Join-Path $package 'profile.ps1'
        $completionCopy = Join-Path $package 'profile-completion.ps1'
        Copy-Item $Source $profileCopy
        Copy-Item (Join-Path $Root 'profile-completion.ps1') $completionCopy
        $null = Install $docs @{ Source = $profileCopy }
        $previousHash = (Get-FileHash $completionCopy).Hash
        Add-Content $completionCopy '# updated completion'
        $null = Install $docs @{ Source = $profileCopy }
        $installed = Join-Path $docs 'PowerShell\profile-completion.ps1'
        (Get-FileHash $installed).Hash | Should -Be (Get-FileHash $completionCopy).Hash
        $null = & $Installer -DocumentsPath $docs -Undo
        (Get-FileHash $installed).Hash | Should -Be $previousHash
        $installedProfile = Join-Path $docs 'PowerShell\profile.ps1'
        $out = & $Exe -NoProfile -NonInteractive -Command "Import-Module PSReadLine; . '$installedProfile'; (Get-Command Update-ProfileCompletion).Name"
        $out | Should -Be 'Update-ProfileCompletion'
    }

    It 'removes the Mark of the Web from the installed copy' {
        $docs = New-Docs
        $marked = Join-Path $TestDrive 'marked-profile.ps1'
        Copy-Item (Join-Path $Root 'profile-completion.ps1') $TestDrive
        Copy-Item $Source $marked
        Set-Content -LiteralPath $marked -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3"
        $null = Install $docs @{ Source = $marked }
        (Get-Item (Join-Path $docs 'PowerShell\profile.ps1') -Stream *).Stream | Should -Not -Contain 'Zone.Identifier'
    }

    It 'T4 unblocks identical installed scripts only on a real run and creates no backups' {
        $docs = New-Docs
        $null = Install $docs
        $paths = @{
            'profile' = Join-Path $docs 'PowerShell/profile.ps1'
            'completion script' = Join-Path $docs 'PowerShell/profile-completion.ps1'
        }
        $hashes = @{}
        foreach ($path in $paths.Values) {
            $hashes[$path] = (Get-FileHash -LiteralPath $path).Hash
            Set-Content -LiteralPath $path -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3"
        }
        foreach ($preview in $true, $false) {
            $steps = Install $docs @{ WhatIf = $preview }
            foreach ($item in $paths.Keys) {
                $path = $paths[$item]
                $action = ($steps | Where-Object Item -eq $item).Action
                if ($preview) { $action | Should -Match 'would unblock$' }
                else { $action | Should -Match 'unblocked$' }
                ('Zone.Identifier' -in (Get-Item -LiteralPath $path -Stream *).Stream) | Should -Be $preview
                (Get-FileHash -LiteralPath $path).Hash | Should -Be $hashes[$path]
            }
            @(Get-ChildItem -LiteralPath $docs -Recurse -Filter 'install.json').Count | Should -Be 1
        }
    }

    It 'keeps working completions after generator failures and reports the failed tool' {
        $docs = New-Docs
        $bin = New-Docs
        $cache = New-Docs
        $null = Install $docs
        $profilePath = Join-Path $docs 'PowerShell\profile.ps1'
        $local = Join-Path $docs 'PowerShell\profile.d\90-fixture.ps1'
        Set-Content $local '$global:ProfileCompletionTools = [ordered]@{ pfcfixture = @(); pfcabsent = @() }'
        $generator = Join-Path $bin 'pfcfixture.cmd'
        $snippet = Join-Path $bin 'fixture.txt'
        Set-Content $generator '@type "%~dp0fixture.txt"'
        Set-Content $snippet "Register-ArgumentCompleter -Native -CommandName pfcfixture -ScriptBlock { 'working' }"
        $oldPath = $env:PATH
        $oldCache = $env:PROFILE_COMPLETION_CACHE
        $env:PATH = "$bin;$oldPath"
        $env:PROFILE_COMPLETION_CACHE = $cache
        try {
            $file = Join-Path $cache 'pfcfixture.ps1'
            foreach ($attempt in 1..2) {
                $steps = & $Installer -DocumentsPath $docs 3>$null 6>$null
                ($steps | Where-Object Item -eq 'completion cache').Action | Should -Be 'cached: pfcfixture'
            }
            $hash = (Get-FileHash $file).Hash
            foreach ($failure in 'syntax', 'exit') {
                if ($failure -eq 'syntax') { Set-Content $snippet 'Register-ArgumentCompleter {' }
                else { Set-Content $generator '@exit /b 1' }
                $steps = & $Installer -DocumentsPath $docs 3>$null 6>$null
                ($steps | Where-Object Item -eq 'completion cache').Action | Should -Be 'cached: none; failed: pfcfixture'
                (Get-FileHash $file).Hash | Should -Be $hash
            }
            $out = & $Exe -NoProfile -NonInteractive -Command "Import-Module PSReadLine; . '$profilePath'; (TabExpansion2 'pfcfixture w' 12).CompletionMatches.CompletionText"
            $out | Should -Contain 'working'
            Remove-Item $generator
            $null = & $Installer -DocumentsPath $docs 3>$null 6>$null
            $file | Should -Not -Exist

            Set-Content $local "throw 'fixture initialization failed'"
            { & $Installer -DocumentsPath $docs 3>$null 6>$null } | Should -Throw '*Completion cache process failed*fixture initialization failed*'
        }
        finally {
            $env:PATH = $oldPath
            $env:PROFILE_COMPLETION_CACHE = $oldCache
        }
    }

    It 'builds the completion cache unless told not to' {
        if (-not (Get-Command pwsh -CommandType Application -ErrorAction SilentlyContinue)) { Set-ItResult -Skipped -Because 'pwsh not found' }
        $docs = New-Docs
        $env:PROFILE_COMPLETION_CACHE = Join-Path $TestDrive 'install-cache'
        try {
            $steps = & $Installer -DocumentsPath $docs 3>$null 6>$null
            $cache = ($steps | Where-Object Item -eq 'completion cache').Action
            $cache | Should -Match '^cached: '
            if (Get-Command starship -CommandType Application -ErrorAction SilentlyContinue) {
                $cache | Should -Match 'starship'
                Join-Path $env:PROFILE_COMPLETION_CACHE 'starship.ps1' | Should -Exist
            }
        }
        finally { Remove-Item Env:PROFILE_COMPLETION_CACHE }
    }
}

Describe 'Backup history' {
    BeforeEach {
        $docs = New-Docs
        $live = Join-Path $docs PowerShell
        $historyDir = Join-Path $live profile-backups
        $package = New-Docs
        $pkg = Join-Path $package profile.ps1
        Set-Pair $package B
    }
    It 'T1 T3 records both absences and leaves only published files' {
        $null = Install $docs
        $dir = Get-Folder 1
        Split-Path $dir -Leaf | Should -Match '^0001_\d{8}-\d{6}$'
        (Get-ChildItem $dir -Force).Name | Should -Be 'install.json'
        $rows = Get-Content "$dir\install.json" -Raw | ConvertFrom-Json
        $rows.Count | Should -Be 2
        foreach ($row in $rows) { $row.PreviousHash | Should -BeExactly '' }
        (Get-ChildItem $live -Force).Name | Sort-Object | Should -Be @('profile-backups','profile-completion.ps1','profile.d','profile.ps1')
    }
    It 'T2 T5 T21 retains exact copies and undoes one update at a time' {
        Set-Pair $live A
        foreach ($v in 'B','C','D') { Add-Update $v }
        foreach ($v in 'C','B','A') {
            $null = Invoke-Setup @{Undo=$true}
            Assert-Pair $live $v
        }
        Assert-Pair (Get-Folder 1) A
        @(Get-ChildItem $historyDir -Recurse -Filter undone.json).Count | Should -Be 3
        (Invoke-Setup @{Undo=$true}).Action | Should -Contain 'nothing to undo'
        Add-Update E
        "$(Get-Folder 4)\install.json" | Should -Exist
    }
    It 'T6 T7 T8 T9 T18 uninstalls the entire active history once (prior <_>)' -ForEach 'A','absent' {
        if ($_ -eq 'A') { Set-Pair $live A }
        $prior = if ($_ -eq 'A') { 'A' }
        foreach ($v in 'B','C','D') { Add-Update $v }
        (Invoke-Setup @{Uninstall=$true}).Path | Should -Contain $historyDir
        Assert-Pair $live $prior
        @(Get-ChildItem $historyDir -Filter install.json -Recurse).Count | Should -Be 3
        "$(Get-Folder 3)\uninstalled" | Should -Exist
        Assert-Pair (Get-Folder 2) B
        $before = Get-State $docs
        $null = Invoke-Setup @{Uninstall=$true}
        $null = Invoke-Setup @{Undo=$true}
        Get-State $docs | Should -BeExactly $before
        Set-Pair $live X
        Add-Update E
        $null = Invoke-Setup @{Uninstall=$true}
        "$(Get-Folder 4)\uninstalled" | Should -Exist
        Assert-Pair $live X
    }
    It 'T10 T11 <_> protects edits to either file and recovers deleted files' -ForEach 'Undo','Uninstall' {
        $mode = @{$_=$true}
        Set-Pair $live A
        Add-Update B
        foreach ($leaf in 'profile.ps1','profile-completion.ps1') {
            Set-Content "$live\$leaf" '# edit'
            Assert-Stopped $mode | Should -Match ([regex]::Escape($leaf))
            Set-Pair $live B
        }
        Remove-Item "$live\*.ps1"
        $null = Invoke-Setup $mode
        Assert-Pair $live A
    }
    It 'T50 keeps your own files in profile-backups through install, undo and uninstall' {
        Set-Pair $live A
        Add-Update B
        $notes = Join-Path $historyDir 'my notes'
        New-Item -ItemType Directory -Path $notes | Out-Null
        Set-Content -LiteralPath "$notes\readme.txt" -Value 'mine'
        Set-Content -LiteralPath "$historyDir\list.txt" -Value 'mine too'
        Add-Update C
        $null = Invoke-Setup @{Undo=$true}
        Assert-Pair $live B
        $null = Invoke-Setup @{Uninstall=$true}
        Assert-Pair $live A
        Get-Content -LiteralPath "$notes\readme.txt" | Should -Be 'mine'
        Get-Content -LiteralPath "$historyDir\list.txt" | Should -Be 'mine too'
    }
    It 'T13 previews <_> after a projected reconciliation' -ForEach 'Undo','Uninstall' {
        Set-Pair $live A
        $null = New-Stage
        $before = Get-State $docs
        $steps = Invoke-Setup @{$_=$true; WhatIf=$true}
        ($steps | Where-Object Item -eq 'reconciliation').Action | Should -Match 'finish'
        ($steps | ForEach-Object { $_.Item }) | Should -Contain 'profile'
        ($steps | ForEach-Object { $_.Item }) | Should -Contain 'completion script'
        Get-State $docs | Should -BeExactly $before
    }
    It 'T41 an undo killed just after its receipt was retired is complete, and only that one' {
        Set-Pair $live A
        Add-Update B
        Add-Update C
        # What is on disk at that moment: files restored, receipt renamed.
        Set-Pair $live B
        Move-Item "$(Get-Folder 2)\install.json" "$(Get-Folder 2)\undone.json"
        $steps = Invoke-Setup @{Undo=$true; WhatIf=$true}
        ($steps | Where-Object Item -eq 'profile').Action | Should -Be 'would restore'
        Assert-Pair $live B
        "$(Get-Folder 1)\install.json" | Should -Exist
        $null = Invoke-Setup @{Undo=$true}
        Assert-Pair $live A
        "$(Get-Folder 1)\undone.json" | Should -Exist
    }
    It 'T42 an uninstall killed just after its cutoff was published changes nothing when repeated' {
        Set-Pair $live A
        Add-Update B
        Add-Update C
        Set-Pair $live A
        [IO.File]::WriteAllText("$(Get-Folder 2)\uninstalled", '')
        $before = Get-State $docs
        (Invoke-Setup @{Uninstall=$true}).Action | Should -Contain 'nothing to restore'
        (Invoke-Setup @{Undo=$true}).Action | Should -Contain 'nothing to undo'
        Get-State $docs | Should -BeExactly $before
        @(Get-ChildItem $historyDir -Recurse -Filter install.json).Count | Should -Be 2
    }
    It 'T35 previews <Mode> truthfully when only an unused folder remains (<Files>)' -ForEach @(
        @{ Mode = 'Undo'; Files = 'no profile'; Text = 'nothing to undo' }
        @{ Mode = 'Uninstall'; Files = 'own profile'; Text = 'nothing to restore' }
    ) {
        if ($Files -eq 'own profile') { Set-Pair $live A }
        $folder = New-Stage 1 previous
        $before = Get-State $docs
        $preview = Invoke-Setup @{$Mode=$true; WhatIf=$true}
        Get-State $docs | Should -BeExactly $before
        ($preview | Where-Object Item -eq 'reconciliation').Action | Should -Match '^would discard'
        ($preview | Where-Object Item -eq 'history').Action | Should -Be $Text
        # Apart from the planned discard, the preview matches the real run.
        $real = Invoke-Setup @{$Mode=$true}
        $folder | Should -Not -Exist
        $expected = @($real | ForEach-Object { "$($_.Item)|$($_.Action)|$($_.Path)" })
        $expected.Count | Should -Be $(if ($Files -eq 'own profile') { 3 } else { 1 })
        @($preview | Where-Object Item -ne 'reconciliation' | ForEach-Object { "$($_.Item)|$($_.Action)|$($_.Path)" }) |
            Should -Be $expected
    }
    It 'T36 prints every step when run with -File' {
        # Exiting too early discards the table that the host is still holding.
        function Invoke-File([string[]]$Options, $Code = 0) {
            $output = & $Exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $Installer -DocumentsPath $docs @Options 2>&1 | Out-String -Width 300
            $LASTEXITCODE | Should -Be $Code -Because $output
            $output
        }
        $install = '-Source', $pkg, '-SkipCompletionCache'
        Invoke-File ($install + '-WhatIf') | Should -Match '(?s)completion script\s+would install.*profile\s+would install'
        Invoke-File $install | Should -Match '(?s)completion script\s+installed.*profile\s+installed'
        Invoke-File '-Undo','-WhatIf' | Should -Match '(?s)completion script\s+would remove.*profile\s+would remove.*would undo'
        Invoke-File '-Undo' | Should -Match '(?s)completion script\s+remove.*profile\s+remove'
        Invoke-File '-Undo' | Should -Match 'nothing to undo'
        $null = Invoke-File $install
        Invoke-File '-Uninstall','-WhatIf' | Should -Match '(?s)completion script\s+would remove.*would uninstall'
        Set-Content "$live\profile.ps1" '# edit'
        Invoke-File '-Uninstall' 1 | Should -Match 'Edited file'
        Set-Pair $live B
        Invoke-File '-Uninstall' | Should -Match '(?s)completion script\s+remove.*backups\s+retained'
    }
    It 'T36 preserves the reconciliation step before a -File failure' {
        $null = New-Stage 1 'preparing'
        Remove-Item -LiteralPath $pkg
        $output = & $Exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $Installer -DocumentsPath $docs -Source $pkg -SkipCompletionCache 2>&1 | Out-String -Width 300
        $LASTEXITCODE | Should -Be 1 -Because $output
        $output | Should -Match 'WARNING: .*Missing source'
        $output | Should -Match 'reconciliation\s+discard'
    }
    It 'T37 reports success to a calling script after an earlier command failed' {
        $global:LASTEXITCODE = 7
        $null = & $Installer -DocumentsPath $docs -Undo
        $LASTEXITCODE | Should -Be 0
    }
    Context 'The r1 loader for Windows PowerShell 5.1' {
        BeforeEach {
            # A quote and brackets, because the warning prints a command to copy.
            $docs = Join-Path $docs "it's [one]"
            $loader = Join-Path $docs 'WindowsPowerShell\profile.ps1'
            $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $loader))
            # What profile-r1.4.0 wrote.
            Set-Content -LiteralPath $loader -Encoding ascii -Value @'
# Loader written by Install-Profile.ps1 for Windows PowerShell 5.1.
# Load the shared PowerShell\profile.ps1 relative to this Documents folder,
# including when Documents is redirected. Put machine-specific settings in
# PowerShell\profile.d\90-local.ps1 so both editions pick them up.
$__profileShared = Join-Path (Split-Path -Parent $PSScriptRoot) 'PowerShell\profile.ps1'
if (Test-Path -LiteralPath $__profileShared) { . $__profileShared }
Remove-Variable -Name __profileShared -ErrorAction SilentlyContinue
'@
        }
        It 'T49 warns on previews, installs and reruns, changes nothing there, and prints a working command' {
            $before = Get-State (Split-Path -Parent $loader)
            foreach ($mode in @{WhatIf=$true}, @{}, @{}) {
                $warning = @(Invoke-Setup $mode) -match 'Windows PowerShell 5\.1'
                $warning.Count | Should -Be 1
                Get-State (Split-Path -Parent $loader) | Should -BeExactly $before
            }
            "$warning" -match 'Rename-Item .+profile\.ps1\.old' | Should -BeTrue
            & ([scriptblock]::Create($Matches[0]))
            [IO.File]::Exists($loader) | Should -BeFalse
            [IO.File]::Exists("$loader.old") | Should -BeTrue
            "$(Invoke-Setup)" | Should -Not -Match 'Windows PowerShell 5\.1'
        }
        It 'T49 says nothing during <_>, which may bring r1 back' -ForEach 'Undo', 'Uninstall' {
            $null = Invoke-Setup
            "$(Invoke-Setup @{$_=$true})" | Should -Not -Match 'Windows PowerShell 5\.1'
        }
        It 'T49 ignores <Name>' -ForEach @(
            @{ Name = 'a personal profile'; Text = "# my settings`n# Loader written by Install-Profile.ps1" }
            @{ Name = 'an empty profile'; Text = '' }
        ) {
            [IO.File]::WriteAllText($loader, $Text)
            "$(Invoke-Setup)" | Should -Not -Match 'Windows PowerShell 5\.1'
        }
        It 'T49 installs when that profile cannot be read' {
            $stream = [IO.File]::Open($loader, 'Open', 'Read', 'None')
            try { "$(Invoke-Setup)" | Should -Not -Match 'Windows PowerShell 5\.1' }
            finally { $stream.Dispose() }
            Assert-Pair (Join-Path $docs 'PowerShell') B
        }
    }
    Context 'Links and cloud files' {
        BeforeAll {
            Add-Type -Path (Join-Path $PSScriptRoot 'ReparseFixture.cs')
            $script:CanCreateSymbolicLinks = $false
            $linkTarget = Join-Path $TestDrive 'symbolic-link-target.txt'
            $linkPath = Join-Path $TestDrive 'symbolic-link-probe.txt'
            Set-Content -LiteralPath $linkTarget -Value 'probe'
            try {
                $null = New-Item -ItemType SymbolicLink -Path $linkPath -Target $linkTarget -ErrorAction Stop
                $script:CanCreateSymbolicLinks = $true
            }
            catch { $script:CanCreateSymbolicLinks = $false }
            finally {
                Remove-Item -LiteralPath $linkPath -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $linkTarget -Force -ErrorAction SilentlyContinue
            }
        }
        BeforeEach {
            # One installed update, and an interrupted one with one file written.
            Set-Pair $live A
            Add-Update X
            Set-Pair $package B
            $stage = New-Stage 2
            $place = @{
                'the history folder' = $historyDir
                'a numbered folder' = $stage
                'incoming' = "$stage\incoming"
                'the live profile' = "$live\profile.ps1"
                'a saved copy' = "$stage\profile.ps1"
                'a temporary file' = "$live\profile.ps1.$(Split-Path -Leaf $stage).install.partial"
            }
        }
        It 'T40 refuses a link at <_> and leaves its target alone' -ForEach 'the history folder', 'a numbered folder', 'incoming', 'the live profile', 'a saved copy', 'a temporary file' {
            $path = $place[$_]
            $outside = New-Docs
            if (-not (Test-Path $path)) { Set-Content $path 'sentinel' }
            $kind = if (Test-Path $path -PathType Container) { 'Junction' } else { 'SymbolicLink' }
            if ($kind -eq 'SymbolicLink' -and -not $script:CanCreateSymbolicLinks) {
                Set-ItResult -Skipped -Because 'symbolic link creation is unavailable; junction cases still run'
                return
            }
            Move-Item -LiteralPath $path -Destination "$outside\moved"
            $null = New-Item -ItemType $kind -Path $path -Target "$outside\moved"
            try {
                $before = Get-State $outside
                $inside = Get-ChildItem $docs -Recurse -Force -Name
                foreach ($mode in @{}, @{Undo=$true}, @{Uninstall=$true}) { $null = Invoke-Setup $mode 1 }
                Get-State $outside | Should -BeExactly $before
                Get-ChildItem $docs -Recurse -Force -Name | Should -Be $inside
                (Get-Item -LiteralPath $path -Force).LinkType | Should -Be $kind
            } finally { if ($kind -eq 'Junction') { [IO.Directory]::Delete($path) } else { [IO.File]::Delete($path) } }
        }
        It 'T46 refuses an unknown reparse point at <_> and keeps it' -ForEach 'the history folder', 'a numbered folder', 'incoming', 'the live profile', 'a saved copy', 'a temporary file' {
            $path = $place[$_]
            if (-not (Test-Path $path)) { Set-Content $path 'sentinel' }
            $folder = Test-Path $path -PathType Container
            $before = Get-State $docs
            [ReparseFixture]::SetUnknown($path, $folder)
            try {
                $entry = Get-Item -LiteralPath $path -Force
                $entry.Attributes.HasFlag([IO.FileAttributes]::ReparsePoint) | Should -BeTrue
                $entry.LinkType | Should -BeNullOrEmpty
                foreach ($mode in @{}, @{Undo=$true}, @{Uninstall=$true}) { $null = Invoke-Setup $mode 1 }
            } finally { [ReparseFixture]::ClearUnknown($path, $folder) }
            Get-State $docs | Should -BeExactly $before
        }
        It 'T40 refuses a <State> junction at the PowerShell folder' -ForEach @(
            @{ State = 'working' }
            @{ State = 'dangling' }
        ) {
            $outside = New-Docs
            Move-Item -LiteralPath $live -Destination "$outside\moved"
            $null = New-Item -ItemType Junction -Path $live -Target "$outside\moved"
            if ($State -eq 'dangling') { Rename-Item -LiteralPath "$outside\moved" -NewName 'elsewhere' }
            try {
                $before = Get-State $outside
                foreach ($mode in @{}, @{WhatIf=$true}, @{Undo=$true}, @{Uninstall=$true}) {
                    "$(Invoke-Setup $mode 1)" | Should -Match 'Unexpected link'
                }
                Get-State $outside | Should -BeExactly $before
                (Get-Item -LiteralPath $live -Force).LinkType | Should -Be 'Junction'
            } finally { [IO.Directory]::Delete($live) }
        }
        It 'T40 refuses to install through a junction at profile.d, but still recovers' {
            $outside = New-Docs
            $snippets = Join-Path $live 'profile.d'
            if (Test-Path -LiteralPath $snippets) { Remove-Item -LiteralPath $snippets -Recurse }
            $null = New-Item -ItemType Junction -Path $snippets -Target $outside
            $null = New-Item -ItemType Directory -Path "$package\profile.d"
            Set-Content "$package\profile.d\fixture.ps1.example" '# example'
            try {
                $before = Get-State $live
                foreach ($mode in @{}, @{WhatIf=$true}) {
                    "$(Invoke-Setup $mode 1)" | Should -Match 'Unexpected link'
                }
                Get-State $live | Should -BeExactly $before
                # Recovery never touches profile.d.
                $null = Invoke-Setup @{Uninstall=$true}
                Assert-Pair $live A
                @(Get-ChildItem -LiteralPath $outside -Force).Count | Should -Be 0
                (Get-Item -LiteralPath $snippets -Force).LinkType | Should -Be 'Junction'
            } finally { [IO.Directory]::Delete($snippets) }
        }
        It 'T46 refuses an unknown reparse point at <_>' -ForEach 'the PowerShell folder', 'profile.d' {
            $path = if ($_ -eq 'profile.d') { Join-Path $live 'profile.d' } else { $live }
            $null = [IO.Directory]::CreateDirectory($path)
            $before = Get-State $docs
            [ReparseFixture]::SetUnknown($path, $true)
            try {
                $modes = if ($_ -eq 'profile.d') { , @{} } else { @{}, @{Undo=$true}, @{Uninstall=$true} }
                foreach ($mode in $modes) { "$(Invoke-Setup $mode 1)" | Should -Match 'Unexpected link' }
            } finally { [ReparseFixture]::ClearUnknown($path, $true) }
            Get-State $docs | Should -BeExactly $before
        }
        It 'T48 finishes an interrupted install whose files became cloud files (<_>)' -ForEach 'install', 'Undo', 'Uninstall' {
            try { [ReparseFixture]::RegisterCloudFolder($docs) }
            catch { Set-ItResult -Skipped -Because "cloud files aren't available: $($_.Exception.GetBaseException().Message)"; return }
            try {
                foreach ($entry in @(Get-Item $live) + @(Get-ChildItem $live -Recurse -Force)) { [ReparseFixture]::ConvertToCloudFile($entry.FullName) }
                # A failed conversion throws. Windows 11 showed these files as reparse
                # points; the Windows Server runner hid that. Both must work.
                $mode = if ($_ -eq 'install') { @{} } else { @{$_=$true} }
                $text = Invoke-Setup $mode
                "$text" | Should -Not -Match 'Cleanup|Unexpected'
                Assert-Pair $live $(switch ($_) { install { 'B' } Undo { 'X' } Uninstall { 'A' } })
                "$stage\incoming" | Should -Not -Exist
                $null = Invoke-Setup @{Uninstall=$true}
                Assert-Pair $live A
            } finally { [ReparseFixture]::UnregisterCloudFolder($docs) }
        }
    }
    Context 'Installer lock' {
        BeforeEach {
            # Computed here on purpose, so the name can't change unnoticed.
            # Global\ makes it one lock for SSH, desktop, and other sessions.
            function Get-LockName($Documents) {
                $path = [IO.Path]::GetFullPath("$Documents\PowerShell\profile.ps1").ToUpperInvariant()
                $hash = [Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($path))
                'Global\InstallProfile-' + [BitConverter]::ToString($hash)
            }
            # Always a new process: a mutex can be taken twice by one thread.
            function Invoke-Apart($Documents, [string[]]$Mode) {
                $arguments = @(if ($Mode) { $Mode } else { '-Source', $pkg, '-SkipCompletionCache' })
                $text = & $Exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $Installer -DocumentsPath $Documents @arguments 2>&1 | Out-String -Width 400
                @{ Code = $LASTEXITCODE; Text = $text }
            }
            $name = Get-LockName $docs
        }
        It 'T39 T45 refuses a second installer for this folder only, and works after release' {
            Set-Pair $live A
            $mutex = [Threading.Mutex]::new($true, $name)
            try {
                $before = Get-State $docs
                foreach ($mode in $null, '-Undo', '-Uninstall') {
                    $run = Invoke-Apart $docs $mode
                    $run.Code | Should -Be 1 -Because $run.Text
                    $run.Text | Should -Match 'Another profile installation'
                    $run.Text | Should -Not -Match 'denied'
                }
                Get-State $docs | Should -BeExactly $before
                $other = New-Docs
                (Invoke-Apart $other).Code | Should -Be 0
                Assert-Pair "$other\PowerShell" B
            } finally { $mutex.ReleaseMutex(); $mutex.Dispose() }
            (Invoke-Apart $docs).Code | Should -Be 0
            Assert-Pair $live B
        }
        It 'T39 explains a lock it may not open, and works afterwards' {
            $rule = [Security.AccessControl.MutexAccessRule]::new([Security.Principal.SecurityIdentifier]::new('WD'), 'Synchronize, Modify', 'Deny')
            $security = [Security.AccessControl.MutexSecurity]::new()
            $security.AddAccessRule($rule)
            $created = $false
            $mutex = [Threading.MutexAcl]::Create($false, $name, [ref]$created, $security)
            try {
                $run = Invoke-Apart $docs
                $run.Code | Should -Be 1 -Because $run.Text
                $run.Text | Should -Match 'access was denied'
                $run.Text | Should -Match 'different permissions'
                @(Get-ChildItem $docs -Force).Count | Should -Be 0
            } finally { $mutex.Dispose() }
            (Invoke-Apart $docs).Code | Should -Be 0
        }
        It 'T44 takes over a lock whose owner was killed, and finishes its work' {
            Set-Pair $live A
            $null = New-Stage
            $signal = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
            $body = "`$m = [Threading.Mutex]::new(`$true, '$name'); [IO.File]::WriteAllText('$signal', 'held'); Start-Sleep 60"
            $owner = Start-Process $Exe -PassThru -WindowStyle Hidden -ArgumentList '-NoProfile', '-Command', $body
            $watcher = $null
            try {
                $until = [datetime]::Now.AddSeconds(20)
                while (-not (Test-Path $signal) -and [datetime]::Now -lt $until) { Start-Sleep -Milliseconds 50 }
                $signal | Should -Exist
                # An open handle keeps the abandoned lock in existence.
                $watcher = [Threading.Mutex]::OpenExisting($name)
                (Invoke-Apart $docs).Code | Should -Be 1
                $owner.Kill()
                $owner.WaitForExit()
                $run = Invoke-Apart $docs
                $run.Code | Should -Be 0 -Because $run.Text
                Assert-Pair $live B
                @(Get-ChildItem $historyDir -Recurse -Filter install.json).Count | Should -Be 1
                (Invoke-Apart $docs '-Undo').Code | Should -Be 0
                Assert-Pair $live A
            } finally {
                if (-not $owner.HasExited) { $owner.Kill() }
                if ($watcher) { $watcher.Dispose() }
            }
        }
    }
    It 'T38 previews an unchanged file as already restored with <Mode> (<Prior>)' -ForEach @(
        @{ Mode = 'Undo'; Prior = 'profile before'; Action = 'would restore' }
        @{ Mode = 'Uninstall'; Prior = 'profile before'; Action = 'would restore' }
        @{ Mode = 'Undo'; Prior = 'no profile before'; Action = 'would remove' }
    ) {
        # The completion script already matches, so only the profile changes.
        Copy-Item "$package\profile-completion.ps1" (New-Item -ItemType Directory $live)
        if ($Prior -eq 'profile before') { Set-Content "$live\profile.ps1" '# mine' }
        $null = Invoke-Setup
        $before = Get-State $docs
        $steps = Invoke-Setup @{$Mode=$true; WhatIf=$true}
        ($steps | Where-Object Item -eq 'completion script').Action | Should -Be 'already restored'
        ($steps | Where-Object Item -eq 'profile').Action | Should -Be $Action
        Get-State $docs | Should -BeExactly $before
    }
    It 'T15 sorts numeric prefixes, ignores manual directories and reuses a discarded number' {
        Add-Update A
        Rename-Item (Get-Folder 1) '9999_x'
        $null = New-Item -ItemType Directory "$historyDir\manual-date"
        $null = New-Stage 10000 previous
        Add-Update C
        Assert-Pair (Get-Folder 10000) A
        $null = Invoke-Setup @{Undo=$true}
        Add-Update D
        Assert-Pair (Get-Folder 10001) A
    }
    It 'T16 checks selected receipts and verifies only the backups it needs' {
        Set-Pair $live A
        Add-Update B
        Add-Update C
        $latest = Get-Folder 2
        $receipt = "$latest\install.json"
        $saved = Get-Content $receipt -Raw
        foreach ($bad in '{}','[]',($saved.Replace('profile','completion script')),($saved.Replace('InstalledHash','invalid'))) {
            Set-Content $receipt $bad
            $null = Assert-Stopped @{Undo=$true}
            $null = Assert-Stopped @{Uninstall=$true}
        }
        Set-Content $receipt $saved
        Remove-Item "$latest\profile.ps1"
        $null = Assert-Stopped @{Undo=$true}
        $null = Invoke-Setup @{Uninstall=$true}
        Assert-Pair $live A
    }
    It 'T17 T28 resumes uninstall before cutoff publication' {
        Set-Pair $live A
        Add-Update B
        Add-Update C
        $dir = Get-Folder 2
        Copy-Item "$(Get-Folder 1)\profile.ps1" $live -Force
        Set-Content "$dir\uninstalled.partial" stale
        $null = Invoke-Setup @{Uninstall=$true}
        Assert-Pair $live A
        "$dir\uninstalled" | Should -Exist
        "$dir\uninstalled.partial" | Should -Not -Exist
    }
    It 'T22 T26 T28 settles <_> with a missing checkout' -ForEach 'preparing','previous','complete','mixed' {
        $state = $_
        Set-Pair $live A
        $folder = New-Stage 1 $state
        if ($state -eq 'preparing') {
            Remove-Item "$folder\profile.ps1"
            Set-Content "$folder\ready.partial" stale
        }
        if ($state -eq 'mixed') {
            Set-Content "$folder\install.json.partial" stale
            $temp = "$live\profile.ps1.$(Split-Path $folder -Leaf).install.partial"
            Set-Content $temp stale
            Set-Content "$temp.mine" keep
        }
        Rename-Item $pkg moved.ps1
        $before = Get-State $docs
        $null = Invoke-Setup @{WhatIf=$true} 1
        Get-State $docs | Should -BeExactly $before
        "$(Invoke-Setup @{} 1)" | Should -Match 'no new update'
        if ($state -in 'mixed','complete') {
            Assert-Pair $live B
            Assert-Pair $folder A
            "$folder\install.json" | Should -Exist
            foreach ($name in 'staging.json','ready','incoming','install.json.partial') { "$folder\$name" | Should -Not -Exist }
        } else {
            $folder | Should -Not -Exist
            Assert-Pair $live A
        }
        if ($state -eq 'mixed') {
            $temp | Should -Not -Exist
            "$temp.mine" | Should -Exist
        }
    }
    It 'T22 T26 refuses <_> without touching recovery data' -ForEach 'bad manifest','wrong name','root','incoming','incomplete','unknown','multiple','older','edited' {
        Set-Pair $live A
        $folder = New-Stage
        switch ($_) {
            'bad manifest' { Set-Content "$folder\staging.json" '{}' }
            'wrong name' { Rename-Item $folder 0001_wrong }
            'root' { Set-Content "$folder\profile.ps1" corrupt }
            'incoming' { Remove-Item "$folder\incoming\profile.ps1" }
            'incomplete' { Remove-Item "$folder\ready","$folder\profile-completion.ps1" }
            'unknown' { Set-Content "$folder\incoming\mine" keep }
            'multiple' { $null = New-Stage 2 }
            'older' { $null = New-Item -ItemType Directory "$historyDir\0002_x"; Set-Content "$historyDir\0002_x\undone.json" '[]' }
            'edited' { Set-Content "$live\profile.ps1" user }
        }
        $msg = Assert-Stopped @{}
        if ($_ -eq 'incomplete') { $msg | Should -Match 'incomplete' }
    }
    It 'T23 publishes exact bytes over read-only destinations without disturbing siblings' {
        Set-Pair $live A
        Set-Content "$live\profile.ps1.mine" keep
        Set-Content "$live\profile.ps1" -Stream Zone.Identifier -Value 'ZoneId=3' -Force
        (Get-Item "$live\profile.ps1").IsReadOnly = $true
        Add-Update B
        (Get-Item "$live\profile.ps1" -Stream *).Stream | Should -Not -Contain Zone.Identifier
        Get-Content "$live\profile.ps1.mine" | Should -Be keep
        Assert-Pair (Get-Folder 1) A
        @(Get-ChildItem $live -Filter '*.partial').Count | Should -Be 0
    }
    It 'T26 publishes the staged bytes before installing changed sources' {
        Set-Pair $live A
        $null = New-Stage
        Add-Update C
        Assert-Pair (Get-Folder 1) A
        Assert-Pair (Get-Folder 2) B
    }
    It 'T27 stops projected uninstall on a corrupt first <_>' -ForEach 'receipt','backup' {
        Set-Pair $live X
        Add-Update A
        $folder = New-Stage 2
        Set-Content "$live\profile.ps1.$(Split-Path $folder -Leaf).install.partial" stale
        $file = if ($_ -eq 'receipt') { 'install.json' } else { 'profile.ps1' }
        Set-Content "$(Get-Folder 1)\$file" corrupt
        $null = Assert-Stopped @{Uninstall=$true}
    }
    It 'T28 T29 resumes discard after deleting <_>' -ForEach 'ready','payload','incoming','root','manifest','partial' {
        $stage = $_
        Set-Pair $live A
        $dir = New-Stage 1 previous
        $paths = 'ready','incoming\profile.ps1','incoming\profile-completion.ps1','incoming','profile.ps1','profile-completion.ps1','staging.json'
        $count = @{ready=1;payload=2;incoming=4;root=5;manifest=7;partial=7}[$stage]
        foreach ($path in $paths[0..($count-1)]) { Remove-Item "$dir\$path" }
        if ($stage -eq 'partial') { Set-Content "$dir\staging.json.partial" stale }
        Set-Pair $package A
        $null = Invoke-Setup
        $dir | Should -Not -Exist
        Assert-Pair $live A
    }
    It 'T29 preserves all staged copies when ready cannot be deleted' {
        Set-Pair $live A
        Set-Pair $package A
        $dir = New-Stage 1 previous
        $handle = [IO.File]::Open("$dir\ready",'Open','Read','Read')
        try { $null = Assert-Stopped @{} } finally { $handle.Dispose() }
        $null = Invoke-Setup
        $dir | Should -Not -Exist
    }
    It 'T29 preserves unknown entries in published folders and retries safe cleanup' {
        Add-Update A
        $dir = Get-Folder 1
        Set-Pair "$dir\incoming" A
        Set-Content "$dir\incoming\mine" keep
        "$(Invoke-Setup)" | Should -Match 'mine'
        Get-Content "$dir\incoming\mine" | Should -Be keep
        Remove-Item "$dir\incoming\mine"
        $null = Invoke-Setup
        "$dir\incoming" | Should -Not -Exist
        "$dir\install.json" | Should -Exist
    }
    It 'T30 refuses <_> without unexpected changes or extra prompts' -ForEach 'settle','update','Undo','Uninstall' {
        $choice = $_
        Set-Pair $live A
        $dir = New-Stage
        Set-Pair $package C
        $before = Get-State $docs
        [string[]]$options = if ($choice -in 'Undo','Uninstall') { @("-$choice") } else { @('-Source',$pkg,'-SkipCompletionCache') }
        $responses = if ($choice -eq 'update') { 'y','n' } else { 'n' }
        $null = $responses | & $Exe -NoProfile -ExecutionPolicy Bypass -File $Installer -DocumentsPath $docs @options -Confirm
        $LASTEXITCODE | Should -Be 0
        if ($choice -eq 'update') {
            Assert-Pair $live B
            "$dir\install.json" | Should -Exist
            @(Get-ChildItem $historyDir).Count | Should -Be 1
        } else { Get-State $docs | Should -BeExactly $before }
    }
    It 'T32 rejects duplicate numbers including retired <_>' -ForEach '4_y','0004_y' {
        Add-Update A
        Rename-Item (Get-Folder 1) '0004_x'
        $other = New-Item -ItemType Directory "$historyDir\$_"
        Copy-Item "$historyDir\0004_x\install.json" "$other\undone.json"
        foreach ($options in @{},@{Undo=$true},@{Uninstall=$true}) {
            $msg = Assert-Stopped $options
            $msg | Should -Match '0004_x'
            $msg | Should -Match $other.Name
        }
    }
    It 'T33 finishes undo after <_> restorations and retires only that receipt' -ForEach 1,2 {
        $count = $_
        Set-Pair $live A
        Add-Update B
        Add-Update C
        $dir = Get-Folder 2
        Copy-Item "$dir\profile.ps1" $live -Force
        if ($count -eq 2) { Copy-Item "$dir\profile-completion.ps1" $live -Force }
        $null = Invoke-Setup @{Undo=$true}
        Assert-Pair $live B
        Assert-Pair $dir B
        "$dir\undone.json" | Should -Exist
        $null = Invoke-Setup @{Undo=$true}
        Assert-Pair $live A
    }
    It 'T14 T19 T31 handles a second-write failure with <_>' -ForEach 'rollback','failed rollback','edit','new edit','deleted','restored' {
        $kind = $_
        if ($kind -ne 'new edit') { Set-Pair $live A }
        $global:InstallProfileFault = @{Kind=$kind; First="$live\profile-completion.ps1"; Hit=$false}
        try {
            Mock Copy-Item { Microsoft.PowerShell.Management\Copy-Item @PesterBoundParameters }
            Mock Copy-Item {
                $fault = $global:InstallProfileFault
                $fault.Hit = $true
                switch ($fault.Kind) {
                    'deleted' { [IO.File]::Delete($fault.First) }
                    'restored' { [IO.File]::WriteAllText($fault.First,"# A`0profile-completion.ps1") }
                    { $_ -like '*edit' } { [IO.File]::WriteAllText($fault.First,'user edit') }
                }
                throw 'second write failed'
            } -ParameterFilter { -not $global:InstallProfileFault.Hit -and $Destination -like '*\profile.ps1.*.install.partial' }
            Mock Copy-Item { throw 'rollback failed' } -ParameterFilter {
                $global:InstallProfileFault.Kind -eq 'failed rollback' -and $Destination -like '*.rollback.partial'
            }
            $msg = Invoke-Setup @{} 1
            $global:InstallProfileFault.Hit | Should -BeTrue
            if ($kind -in 'rollback','restored') {
                Assert-Pair $live A
                @(Get-ChildItem $historyDir).Count | Should -Be 0
                Add-Update B
                $null = Invoke-Setup @{Undo=$true}
                Assert-Pair $live A
            } else {
                $dir = Get-Folder 1
                "$msg" | Should -Match ([regex]::Escape($dir))
                "$dir\ready" | Should -Exist
                "$dir\staging.json" | Should -Exist
                Assert-Pair "$dir\incoming" B
                if ($kind -eq 'failed rollback') {
                    $null = Invoke-Setup
                    Assert-Pair $live B
                    "$dir\install.json" | Should -Exist
                } else {
                    if ($kind -like '*edit') { Get-Content "$live\profile-completion.ps1" | Should -Be 'user edit' }
                    else { "$live\profile-completion.ps1" | Should -Not -Exist }
                    $null = Assert-Stopped @{}
                }
            }
        } finally { Remove-Variable InstallProfileFault -Scope Global }
    }
    It 'T34 restores the read-only bit and removes the temporary file on move failure' {
        Set-Pair $live A
        $path = "$live\profile.ps1"
        (Get-Item $path).IsReadOnly = $true
        $handle = [IO.File]::Open($path,'Open','Read','Read')
        try { $null = Invoke-Setup @{} 1 } finally { $handle.Dispose() }
        (Get-Item $path).IsReadOnly | Should -BeTrue
        Assert-Pair $live A
        @(Get-ChildItem $live -Filter '*.partial').Count | Should -Be 0
    }
    It 'T34 reports an attribute restoration failure and still cleans up the temporary file' {
        Set-Pair $live A
        $path = "$live\profile.ps1"
        (Get-Item $path).IsReadOnly = $true
        $handle = [IO.File]::Open($path,'Open','Read','Read')
        try {
            # Simulate losing access when checking the original after the move failed.
            Mock Get-FileHash { Microsoft.PowerShell.Utility\Get-FileHash @PesterBoundParameters }
            Mock Get-FileHash { throw 'lost access' } -ParameterFilter {
                $LiteralPath -like '*\PowerShell\profile.ps1' -and -not (Get-Item -LiteralPath $LiteralPath).IsReadOnly
            }
            "$(Invoke-Setup @{} 1)" | Should -Match 'Could not restore read-only attribute'
            @(Get-ChildItem $live -Filter '*.partial').Count | Should -Be 0
        } finally { $handle.Dispose() }
    }
    It 'finishes an interrupted installation before applying <_> without sources' -ForEach 'Undo','Uninstall' {
        $mode = @{$_=$true}
        Set-Pair $live A
        $dir = New-Stage
        Remove-Item $pkg
        $null = Invoke-Setup $mode
        Assert-Pair $live A
        Assert-Pair $dir A
        "$dir\incoming" | Should -Not -Exist
    }
    It 'requires both sources before creating any directories' {
        Remove-Item "$package\profile-completion.ps1"
        Assert-Stopped @{} | Should -Match 'Missing source'
        $live | Should -Not -Exist
    }
}
