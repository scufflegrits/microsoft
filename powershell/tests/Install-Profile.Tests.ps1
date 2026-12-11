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
    It 'changes nothing with -WhatIf' {
        $docs = New-Docs
        $null = Install $docs @{ WhatIf = $true }
        @(Get-ChildItem -LiteralPath $docs -Recurse).Count | Should -Be 0
    }

    It 'installs the profile, the loader, and the examples' {
        $docs = New-Docs
        $steps = Install $docs
        $target = Join-Path $docs 'PowerShell\profile.ps1'
        (Get-FileHash $target).Hash | Should -Be (Get-FileHash $Source).Hash
        ($steps | Where-Object Item -eq 'profile').Action | Should -Be "installed $Version"
        (Get-FileHash (Join-Path $docs 'PowerShell\profile-completion.ps1')).Hash | Should -Be (Get-FileHash (Join-Path $Root 'profile-completion.ps1')).Hash
        Join-Path $docs 'PowerShell\profile.d\90-local.ps1.example' | Should -Exist
        $loader = Join-Path $docs 'WindowsPowerShell\profile.ps1'
        Get-Content $loader -Raw | Should -Match 'Loader written by Install-Profile.ps1'
        @([IO.File]::ReadAllBytes($loader) | Where-Object { $_ -gt 127 }).Count | Should -Be 0
    }

    It 'is idempotent: a second run reports up to date and makes no backups' {
        $docs = New-Docs
        $null = Install $docs
        $steps = Install $docs
        ($steps | Where-Object Item -eq 'profile').Action | Should -Be "up to date ($Version)"
        ($steps | Where-Object Item -eq '5.1 loader').Action | Should -Be 'up to date'
        @(Get-ChildItem -LiteralPath $docs -Recurse -Filter *.bak).Count | Should -Be 0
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
        $loader = Join-Path $docs 'WindowsPowerShell\profile.ps1'
        $out = & $Exe -NoProfile -NonInteractive -Command "Import-Module PSReadLine; . '$loader'; (Get-Command Update-ProfileCompletion).Name"
        $out | Should -Be 'Update-ProfileCompletion'
    }

    It 'backs up a different profile before replacing it, and -Uninstall restores it' {
        $docs = New-Docs
        $target = Join-Path $docs 'PowerShell\profile.ps1'
        New-Item -ItemType Directory -Path (Split-Path $target) | Out-Null
        Set-Content -LiteralPath $target -Value '# my old profile'
        $steps = Install $docs
        ($steps | Where-Object Item -eq 'profile').Action | Should -Be "updated unversioned -> $Version"
        @(Get-ChildItem (Split-Path $target) -Filter 'profile.ps1.*.bak').Count | Should -Be 1

        $steps = & $Installer -DocumentsPath $docs -Uninstall
        ($steps | Where-Object Item -eq 'profile').Action | Should -Match '^restored profile\.ps1\.\d{8}-\d{6}\.bak$'
        Get-Content -LiteralPath $target | Should -Be '# my old profile'
        Join-Path $docs 'WindowsPowerShell\profile.ps1' | Should -Not -Exist
        Join-Path $docs 'PowerShell\profile-completion.ps1' | Should -Not -Exist
        Join-Path $docs 'PowerShell\profile.d' | Should -Exist
    }

    It 'backs up a loader it did not write, and leaves it alone on -Uninstall if it was not replaced' {
        $docs = New-Docs
        $loader = Join-Path $docs 'WindowsPowerShell\profile.ps1'
        New-Item -ItemType Directory -Path (Split-Path $loader) | Out-Null
        Set-Content -LiteralPath $loader -Value '# my 5.1 profile'
        $null = Install $docs
        @(Get-ChildItem (Split-Path $loader) -Filter 'profile.ps1.*.bak').Count | Should -Be 1
        $null = & $Installer -DocumentsPath $docs -Uninstall
        Get-Content -LiteralPath $loader | Should -Be '# my 5.1 profile'

        $docs2 = New-Docs
        $loader2 = Join-Path $docs2 'WindowsPowerShell\profile.ps1'
        New-Item -ItemType Directory -Path (Split-Path $loader2) | Out-Null
        Set-Content -LiteralPath $loader2 -Value '# not ours'
        $steps = & $Installer -DocumentsPath $docs2 -Uninstall
        ($steps | Where-Object Item -eq '5.1 loader').Action | Should -Be 'left alone (not ours, or absent)'
        Get-Content -LiteralPath $loader2 | Should -Be '# not ours'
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

    It 'skips the loader with -SkipLoader' {
        $docs = New-Docs
        $steps = Install $docs @{ SkipLoader = $true }
        ($steps | Where-Object Item -eq '5.1 loader').Action | Should -Be 'skipped'
        Join-Path $docs 'WindowsPowerShell\profile.ps1' | Should -Not -Exist
    }

    It 'the loader finds the PowerShell 7 profile next to it (Windows PowerShell 5.1)' {
        $docs = New-Docs
        $null = Install $docs
        $loader = Join-Path $docs 'WindowsPowerShell\profile.ps1'
        $ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $out = & $ps51 -NoProfile -NonInteractive -Command ". '$loader'; `$ProfileVersion; `$ProfileSource"
        $out[0] | Should -Be $Version
        $out[1] | Should -Be (Join-Path $docs 'PowerShell\profile.ps1')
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
