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
        "$result" | Should -Match '7\.4'
        "$result" | Should -Not -Match 'ParserError|Unexpected token'
        @(Get-ChildItem $docs -Force).Count | Should -Be 0
    }

    It 'changes nothing with -WhatIf' {
        $docs = New-Docs
        $null = Install $docs @{ WhatIf = $true }
        @(Get-ChildItem -LiteralPath $docs -Recurse).Count | Should -Be 0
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

    It 'recovers missing targets from their recorded backups' {
        $docs = New-Docs
        $paths = 'PowerShell/profile.ps1', 'PowerShell/profile-completion.ps1'
        foreach ($relative in $paths) {
            $path = Join-Path $docs $relative
            New-Item -ItemType Directory -Path (Split-Path $path) -Force | Out-Null
            Set-Content -LiteralPath $path -Value "# prior $relative"
        }
        $null = Install $docs
        foreach ($relative in $paths) { Remove-Item -LiteralPath (Join-Path $docs $relative) }
        $null = & $Installer -DocumentsPath $docs -Uninstall -WhatIf
        foreach ($relative in $paths) { Join-Path $docs $relative | Should -Not -Exist }
        $null = & $Installer -DocumentsPath $docs -Uninstall
        foreach ($relative in $paths) {
            Get-Content -LiteralPath (Join-Path $docs $relative) | Should -Be "# prior $relative"
        }
    }

    It 'preserves an edited <Relative> and the rest of the installation' -TestCases @(
        @{ Relative = 'PowerShell/profile.ps1' }
        @{ Relative = 'PowerShell/profile-completion.ps1' }
    ) {
        param($Relative)
        $docs = New-Docs
        $null = Install $docs
        $edited = Join-Path $docs $Relative
        Add-Content -LiteralPath $edited -Value '# local edit'
        $hash = (Get-FileHash -LiteralPath $edited).Hash
        $global:LASTEXITCODE = 0
        $null = & $Installer -DocumentsPath $docs -Uninstall 3>$null
        $LASTEXITCODE | Should -Be 1
        (Get-FileHash -LiteralPath $edited).Hash | Should -Be $hash
        foreach ($file in 'PowerShell/profile.ps1', 'PowerShell/profile-completion.ps1') {
            Join-Path $docs $file | Should -Exist
        }
        Remove-Item -LiteralPath $edited
        $null = & $Installer -DocumentsPath $docs -Uninstall
        Join-Path $docs 'PowerShell/profile.ps1' | Should -Not -Exist
    }

    It 'previews what -Uninstall would do to each file' {
        $docs = New-Docs
        $target = Join-Path $docs 'PowerShell\profile.ps1'
        New-Item -ItemType Directory -Path (Split-Path $target) | Out-Null
        Set-Content -LiteralPath $target -Value '# prior'
        $null = Install $docs
        $before = Get-ChildItem -LiteralPath $docs -Recurse -File | ForEach-Object { (Get-FileHash -LiteralPath $_.FullName).Hash }
        $steps = & $Installer -DocumentsPath $docs -Uninstall -WhatIf
        ($steps | Where-Object Item -eq 'profile').Action | Should -Match '^would restore profile\.ps1\.\d{8}-\d{6}\.profile-backup$'
        ($steps | Where-Object Item -eq 'completion script').Action | Should -Be 'would remove'
        $after = Get-ChildItem -LiteralPath $docs -Recurse -File | ForEach-Object { (Get-FileHash -LiteralPath $_.FullName).Hash }
        $after | Should -Be $before
    }

    It 'names the files that stay when no install record is left' {
        $docs = New-Docs
        $null = Install $docs
        Remove-Item -Path (Join-Path $docs 'PowerShell\profile-install-*.json')
        $target = Join-Path $docs 'PowerShell\profile.ps1'
        $steps = & $Installer -DocumentsPath $docs -Uninstall -WarningVariable warned 3>$null
        ($steps | Where-Object Item -eq 'profile').Action | Should -Be 'left alone (no install record)'
        "$warned" | Should -Match ([regex]::Escape($target))
        $target | Should -Exist

        $warned = $null
        $steps = & $Installer -DocumentsPath (New-Docs) -Uninstall -WarningVariable warned 3>$null
        ($steps | Where-Object Item -eq 'profile').Action | Should -Be 'not installed'
        $warned | Should -BeNullOrEmpty
    }

    It 'undoes a new update, then an older one whose receipt names .bak files' {
        $docs = New-Docs
        $dir = Join-Path $docs 'PowerShell'
        $target = Join-Path $dir 'profile.ps1'
        New-Item -ItemType Directory -Path $dir | Out-Null
        Set-Content -LiteralPath $target -Value '# first'
        $null = Install $docs
        # Turn this installation into one made by r1.4.0.
        $receipt = Join-Path $dir 'profile-install-0000000001.json'
        $json = Get-Content -LiteralPath $receipt -Raw
        $json | Should -Match '\.profile-backup"'
        Set-Content -LiteralPath $receipt -Value $json.Replace('.profile-backup"', '.bak"')
        $old = @(Get-ChildItem -LiteralPath $dir -Filter '*.profile-backup')
        $old.Count | Should -Be 1
        $old | Rename-Item -NewName { $_.Name -replace '\.profile-backup$', '.bak' }
        $unrelated = Join-Path $dir 'profile.ps1.mine.bak'
        Set-Content -LiteralPath $unrelated -Value '# mine'

        Set-Content -LiteralPath $target -Value '# second'
        $null = Install $docs
        @(Get-ChildItem -LiteralPath $dir -Filter 'profile.ps1.*.profile-backup').Count | Should -Be 1

        $null = & $Installer -DocumentsPath $docs -Uninstall
        Get-Content -LiteralPath $target | Should -Be '# second'
        # The older receipt expects the profile it installed.
        Copy-Item -LiteralPath $Source -Destination $target -Force
        $null = & $Installer -DocumentsPath $docs -Uninstall
        Get-Content -LiteralPath $target | Should -Be '# first'
        Get-Content -LiteralPath $unrelated | Should -Be '# mine'
    }

    It 'without a receipt, restores the newest backup whichever ending it has' -ForEach @(
        @{ Older = '.bak'; Newer = '.profile-backup' }
        @{ Older = '.profile-backup'; Newer = '.bak' }
    ) {
        $docs = New-Docs
        $dir = Join-Path $docs 'PowerShell'
        New-Item -ItemType Directory -Path $dir | Out-Null
        Set-Content (Join-Path $dir "profile.ps1.20260101-090000$Older") '# older'
        Set-Content (Join-Path $dir "profile.ps1.20260102-090000$Newer") '# newer'
        Set-Content (Join-Path $dir 'profile.ps1.zzz.bak') '# unrelated'
        $null = & $Installer -DocumentsPath $docs -Uninstall
        Get-Content (Join-Path $dir 'profile.ps1') | Should -Be '# newer'
    }

    It 'recovers a missing legacy target and preserves a surviving unowned file' {
        $docs = New-Docs
        $dir = Join-Path $docs 'PowerShell'
        New-Item -ItemType Directory -Path $dir | Out-Null
        Set-Content (Join-Path $dir 'profile.ps1.20260101-090000.bak') '# prior'
        Set-Content (Join-Path $dir 'profile-completion.ps1') '# private'
        $null = & $Installer -DocumentsPath $docs -Uninstall
        Get-Content (Join-Path $dir 'profile.ps1') | Should -Be '# prior'
        Get-Content (Join-Path $dir 'profile-completion.ps1') | Should -Be '# private'
    }

    It 'is idempotent: a second run reports up to date and makes no backups' {
        $docs = New-Docs
        $null = Install $docs
        $steps = Install $docs
        ($steps | Where-Object Item -eq 'profile').Action | Should -Be "up to date ($Version)"
        @(Get-ChildItem -LiteralPath $docs -Recurse -Filter *.profile-backup).Count | Should -Be 0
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
        $null = & $Installer -DocumentsPath $docs -Uninstall
        (Get-FileHash $installed).Hash | Should -Be $previousHash
        $installedProfile = Join-Path $docs 'PowerShell\profile.ps1'
        $out = & $Exe -NoProfile -NonInteractive -Command "Import-Module PSReadLine; . '$installedProfile'; (Get-Command Update-ProfileCompletion).Name"
        $out | Should -Be 'Update-ProfileCompletion'
    }

    It 'restores the original installation after a failed update, a retry, and one -Uninstall' {
        # Packages A and B differ only by a comment in each script.
        $packages = @{}
        foreach ($name in 'A', 'B') {
            $dir = New-Docs
            Copy-Item $Source (Join-Path $dir 'profile.ps1')
            Copy-Item (Join-Path $Root 'profile-completion.ps1') (Join-Path $dir 'profile-completion.ps1')
            Add-Content (Join-Path $dir 'profile.ps1') "# package $name"
            Add-Content (Join-Path $dir 'profile-completion.ps1') "# package $name"
            $packages[$name] = $dir
        }
        $docs = New-Docs
        $files = [ordered]@{
            profile    = Join-Path $docs 'PowerShell\profile.ps1'
            completion = Join-Path $docs 'PowerShell\profile-completion.ps1'
        }
        $known = @{}
        foreach ($name in 'A', 'B') {
            $known[(Get-FileHash (Join-Path $packages[$name] 'profile.ps1')).Hash] = "profile $name"
            $known[(Get-FileHash (Join-Path $packages[$name] 'profile-completion.ps1')).Hash] = "completion $name"
        }
        function Get-Label {
            param([string]$Hash)
            if (-not $Hash) { 'absent' } elseif ($known.ContainsKey($Hash)) { $known[$Hash] } else { "unknown $Hash" }
        }
        function Get-InstalledHash {
            $h = [ordered]@{}
            foreach ($key in $files.Keys) { $h[$key] = if (Test-Path -LiteralPath $files[$key]) { (Get-FileHash -LiteralPath $files[$key]).Hash } }
            $h
        }
        function Show-Checkpoint {
            param([string]$Label)
            Write-Host "--- checkpoint: $Label"
            foreach ($path in @($files.Values) + @(Get-ChildItem -Path (Join-Path $docs '*\*.profile-backup') | Sort-Object FullName | ForEach-Object FullName)) {
                if (-not (Test-Path -LiteralPath $path)) { Write-Host "    (absent) $($path.Substring($docs.Length + 1))"; continue }
                $hash = (Get-FileHash -LiteralPath $path).Hash
                Write-Host ("    {0} {1,-12} {2}" -f $hash.Substring(0, 12), (Get-Label $hash), $path.Substring($docs.Length + 1))
            }
        }

        # 1-2. Install A.
        $null = Install $docs @{ Source = (Join-Path $packages.A 'profile.ps1') }
        $original = Get-InstalledHash
        Get-Label $original.profile | Should -Be 'profile A'
        Get-Label $original.completion | Should -Be 'completion A'
        Show-Checkpoint 'A installed'

        # 3. Update to B; only the copy of B's profile onto the installed profile fails.
        # Mock bodies and filters do not see this test's variables or the test
        # file's script scope, so the fault settings live in a global variable.
        # The mock records the installed hashes at the moment of the fault.
        try {
            $profileB = Join-Path $packages.B 'profile.ps1'
            $global:InstallProfileFault = @{ Armed = $true; Source = $profileB; Target = $files.profile; Watch = $files; Seen = $null }
            Mock Copy-Item {
                $global:InstallProfileFault.Seen = @{}
                foreach ($key in $global:InstallProfileFault.Watch.Keys) { $global:InstallProfileFault.Seen[$key] = (Get-FileHash -LiteralPath $global:InstallProfileFault.Watch[$key]).Hash }
                throw 'injected profile copy failure'
            } -ParameterFilter { $global:InstallProfileFault.Armed -and "$LiteralPath" -eq $global:InstallProfileFault.Source -and "$Destination" -eq $global:InstallProfileFault.Target }
            # Pester 6 rejects calls that no filter matches; send the rest to the real cmdlet.
            Mock Copy-Item { Microsoft.PowerShell.Management\Copy-Item @PesterBoundParameters }
            { Install $docs @{ Source = $profileB } } | Should -Throw '*injected profile copy failure*'
            $global:InstallProfileFault.Seen | Should -Not -BeNullOrEmpty
            Get-Label $global:InstallProfileFault.Seen.completion | Should -Be 'completion B'
            Get-Label $global:InstallProfileFault.Seen.profile | Should -Be 'profile A'
            Show-Checkpoint 'after the failed update'
            # The installer puts A back and keeps no backups of the half-updated set.
            $afterFailure = Get-InstalledHash
            foreach ($key in $files.Keys) {
                "$key = $(Get-Label $afterFailure[$key])" | Should -Be "$key = $(Get-Label $original[$key])"
            }
            @(Get-ChildItem -Path (Join-Path $docs '*\*.profile-backup')).Count | Should -Be 0

            # 4. Retry B against the same Documents folder, keeping every backup.
            $global:InstallProfileFault.Armed = $false
            $null = Install $docs @{ Source = $profileB }
            $retried = Get-InstalledHash
            Get-Label $retried.profile | Should -Be 'profile B'
            Get-Label $retried.completion | Should -Be 'completion B'
            $out = & $Exe -NoProfile -NonInteractive -Command "Import-Module PSReadLine; . '$($files.profile)'; (Get-Command Update-ProfileCompletion).Name"
            $out | Should -Be 'Update-ProfileCompletion'
            Show-Checkpoint 'after the retry'

            # 5. One -Uninstall returns the complete A installation.
            $null = & $Installer -DocumentsPath $docs -Uninstall
            Show-Checkpoint 'after -Uninstall'
            $restored = Get-InstalledHash
            foreach ($key in $files.Keys) {
                "$key = $(Get-Label $restored[$key])" | Should -Be "$key = $(Get-Label $original[$key])"
            }
            $out = & $Exe -NoProfile -NonInteractive -Command "Import-Module PSReadLine; . '$($files.profile)'; (Get-Command Update-ProfileCompletion).Name"
            $out | Should -Be 'Update-ProfileCompletion'
        }
        finally { Remove-Variable -Name InstallProfileFault -Scope Global -ErrorAction SilentlyContinue }
    }

    It 'backs up a different profile before replacing it, and -Uninstall restores it' {
        $docs = New-Docs
        $target = Join-Path $docs 'PowerShell\profile.ps1'
        New-Item -ItemType Directory -Path (Split-Path $target) | Out-Null
        Set-Content -LiteralPath $target -Value '# my old profile'
        $steps = Install $docs
        ($steps | Where-Object Item -eq 'profile').Action | Should -Be "updated unversioned -> $Version"
        @(Get-ChildItem (Split-Path $target) -Filter 'profile.ps1.*.profile-backup').Count | Should -Be 1

        $steps = & $Installer -DocumentsPath $docs -Uninstall
        ($steps | Where-Object Item -eq 'profile').Action | Should -Match '^restored profile\.ps1\.\d{8}-\d{6}\.profile-backup$'
        Get-Content -LiteralPath $target | Should -Be '# my old profile'
        Join-Path $docs 'PowerShell\profile-completion.ps1' | Should -Not -Exist
        Join-Path $docs 'PowerShell\profile.d' | Should -Exist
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

    It 'unblocks identical installed scripts only on a real run and creates no backups' {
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
            @(Get-ChildItem -LiteralPath $docs -Recurse -Filter '*.profile-backup').Count | Should -Be 0
            @(Get-ChildItem -LiteralPath $docs -Recurse -Filter 'profile-install-*.json').Count | Should -Be 1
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
