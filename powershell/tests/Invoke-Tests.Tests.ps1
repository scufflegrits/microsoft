# Exercise the runner as a CLI. Never put this file in a child package:
# Invoke-Tests.ps1 discovers every test below its own directory.
BeforeAll {
    $runner = Join-Path $PSScriptRoot 'Invoke-Tests.ps1'
    $settings = Join-Path $PSScriptRoot 'PSScriptAnalyzerSettings.psd1'
    $pass = "Describe 'sample' { It 'works' { 1 | Should -Be 1 } }"
    $fail = "Describe 'sample' { It 'fails' { 1 | Should -Be 2 } }"

    function Invoke-RunnerFixture {
        param(
            [string]$Body = $pass,
            [string[]]$Options = @('-SkipAnalyzer'),
            [string]$Report,
            [string]$ProfileText = '# inert',
            [string]$Driver,
            [hashtable]$Extra = @{},   # relative path -> content, analyzed as data only
            [scriptblock]$Prepare
        )
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        $tests = Join-Path $root 'tests'
        $work = Join-Path $root 'caller [one]'
        $null = [IO.Directory]::CreateDirectory($tests)
        $null = [IO.Directory]::CreateDirectory($work)
        Copy-Item -LiteralPath $runner, $settings -Destination $tests -ErrorAction Stop
        Set-Content -LiteralPath (Join-Path $root 'Install-Profile.ps1') -Value '# inert'
        Set-Content -LiteralPath (Join-Path $root 'profile-completion.ps1') -Value '# inert'
        Set-Content -LiteralPath (Join-Path $root 'profile.ps1') -Value $ProfileText
        Set-Content -LiteralPath (Join-Path $tests 'Sample.Tests.ps1') -Value $Body

        $entry = Join-Path $tests 'Invoke-Tests.ps1'
        if ($Driver) {
            $entry = Join-Path $root 'Driver.ps1'
            Set-Content -LiteralPath $entry -Value $Driver
        }
        $destination = $null
        if ($Report) {
            $destination = Join-Path $work $Report
            $Options += @('-ReportPath', $Report)
        }
        if ($Prepare) { & $Prepare $destination }

        $files = @(Get-ChildItem -LiteralPath $tests -Recurse -Force -File)
        if ($files.Count -ne 3 -or ($files.Name | Where-Object {
            $_ -notin 'Invoke-Tests.ps1', 'PSScriptAnalyzerSettings.psd1', 'Sample.Tests.ps1'
        })) { throw "Unexpected runner fixture contents in $tests" }
        foreach ($name in $Extra.Keys) {
            $path = Join-Path $root $name
            $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $path))
            Set-Content -LiteralPath $path -Value $Extra[$name]
        }

        $start = [Diagnostics.ProcessStartInfo]::new((Get-Process -Id $PID).Path)
        $start.WorkingDirectory = $work
        $start.UseShellExecute = $false
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        if ($Report) { $start.Environment['RUNNER_REPORT'] = $destination }
        $start.Environment['RUNNER_FIXTURE'] = $root
        $start.Environment['NO_COLOR'] = '1'
        foreach ($item in (@('-NoProfile', '-NonInteractive', '-File', $entry) + $Options)) {
            $start.ArgumentList.Add($item)
        }
        $process = [Diagnostics.Process]::Start($start)
        try {
            # Drain both pipes concurrently, including the large R2 failure log.
            $stdout = $process.StandardOutput.ReadToEndAsync()
            $stderr = $process.StandardError.ReadToEndAsync()
            if (!$process.WaitForExit(90000)) {
                $process.Kill($true)
                throw "Runner fixture timed out in $root"
            }
            [pscustomobject]@{
                Code = $process.ExitCode
                Out = $stdout.GetAwaiter().GetResult()
                Err = $stderr.GetAwaiter().GetResult()
                Path = $destination
                Root = $root
            }
        }
        finally { $process.Dispose() }
    }

    function Get-FixtureReport($Result) {
        [xml]$xml = Get-Content -LiteralPath $Result.Path -Raw -ErrorAction Stop
        $xml.testsuites
    }
}

Describe 'Invoke-Tests.ps1' {
    It 'R1 runs a clean test and reports analyzer status' {
        $r = Invoke-RunnerFixture -Options @()
        $r.Code | Should -Be 0 -Because ($r.Out + $r.Err)
        $r.Err | Should -Not -Match 'Set-Location:|Cannot find path'
        $r.Out | Should -Match 'Tests Passed: 1\D'
        if (Get-Module -ListAvailable -Name PSScriptAnalyzer) {
            $r.Out | Should -Match 'PSScriptAnalyzer: 0 finding'
        }
        else { $r.Out | Should -Match 'lint skipped' }
    }

    It 'R2 counts failing assertions and caps the exit code at 255' {
        foreach ($count in 2, 256) {
            $body = "Describe 'count' { It 'failure <_>' -ForEach (1..$count) { throw 'expected' } }"
            $r = Invoke-RunnerFixture -Body $body -Options '-SkipAnalyzer','-Output','None'
            $r.Out | Should -Match ": $count failure"
            $r.Code | Should -Be ([Math]::Min(255, $count))
        }
    }

    It 'R3 fails discovery and setup separately with diagnostic output' {
        foreach ($body in "throw 'broken discovery'", "Describe 'setup' { BeforeAll { throw 'broken setup' }; It 'unused' { 1 } }") {
            $r = Invoke-RunnerFixture -Body $body
            $r.Code | Should -BeGreaterThan 0
            ($r.Out + $r.Err) | Should -Match 'broken (discovery|setup)'
        }
    }

    It 'R4 counts analyzer findings outside JUnit and honors SkipAnalyzer' {
        if (!(Get-Module -ListAvailable -Name PSScriptAnalyzer)) {
            Set-ItResult -Skipped -Because 'PSScriptAnalyzer is not installed'
            return
        }
        # Analyzed as data only. The fixture never loads profile.ps1.
        $bad = "Invoke-Expression 'Get-Date'"
        $r = Invoke-RunnerFixture -ProfileText $bad -Options '-RequireAnalyzer' -Report 'lint.xml'
        $r.Code | Should -Be 1 -Because ($r.Out + $r.Err)
        $r.Out | Should -Match 'PSAvoidUsingInvokeExpression'
        $r.Out | Should -Match 'profile\.ps1'
        (Get-FixtureReport $r).failures | Should -Be 0
        $skip = Invoke-RunnerFixture -ProfileText $bad
        $skip.Code | Should -Be 0
        $skip.Out | Should -Not -Match 'PSAvoidUsingInvokeExpression'
    }

    It 'R13 analyzes new root and nested test scripts, but not local snippets' {
        if (!(Get-Module -ListAvailable -Name PSScriptAnalyzer)) {
            Set-ItResult -Skipped -Because 'PSScriptAnalyzer is not installed'
            return
        }
        $bad = "Invoke-Expression 'Get-Date'"
        $r = Invoke-RunnerFixture -Options '-RequireAnalyzer' -Extra @{
            'New-Root.ps1' = $bad
            'tests/nested/New-Nested.ps1' = $bad
            'profile.d/90-local.ps1' = $bad
        }
        $r.Code | Should -Be 2 -Because ($r.Out + $r.Err)
        $r.Out | Should -Match 'PSAvoidUsingInvokeExpression\s+New-Root\.ps1'
        $r.Out | Should -Match 'PSAvoidUsingInvokeExpression\s+New-Nested\.ps1'
        $r.Out | Should -Match 'Analyzed 7 files: .*New-Root\.ps1.*tests.nested.New-Nested\.ps1'
        $r.Out | Should -Not -Match '90-local'
    }

    It 'R5 handles an unavailable analyzer in required, default and skipped modes' {
        # Restrict module discovery only in the disposable process.
        $driver = @'
$module = Get-Module -ListAvailable Pester | Sort-Object Version -Descending | Select-Object -First 1
$modules = Join-Path $PSScriptRoot 'modules'
$null = [IO.Directory]::CreateDirectory($modules)
Copy-Item -LiteralPath $module.ModuleBase -Destination "$modules/Pester" -Recurse -ErrorAction Stop
$env:PSModulePath = $modules + [IO.Path]::PathSeparator + (Join-Path $PSHOME 'Modules')
Import-Module Pester -MinimumVersion 6.3.0 -ErrorAction Stop
if (Get-Module -ListAvailable PSScriptAnalyzer) { throw 'Analyzer still visible' }
'Analyzer absent'
& "$PSScriptRoot/tests/Invoke-Tests.ps1" @args
exit $LASTEXITCODE
'@
        foreach ($mode in 'required','default','skip') {
            $options = switch ($mode) {
                'required' { '-RequireAnalyzer' }
                'skip' { '-SkipAnalyzer' }
            }
            $r = Invoke-RunnerFixture -Driver $driver -Options @($options | Where-Object { $_ })
            $r.Out | Should -Match 'Analyzer absent' -Because ($r.Err + $r.Out)
            $r.Out | Should -Match 'Tests Passed: 1\D'
            if ($mode -eq 'required') {
                $r.Code | Should -Be 1
                $r.Out | Should -Match 'PSScriptAnalyzer is not installed'
            }
            else {
                $r.Code | Should -Be 0
                if ($mode -eq 'default') { $r.Out | Should -Match 'lint skipped' }
                else { $r.Out | Should -Not -Match 'lint skipped' }
            }
        }
    }

    It 'R6 rejects conflicting switches before running the test file' {
        $r = Invoke-RunnerFixture -Options '-RequireAnalyzer','-SkipAnalyzer' -Body @'
Set-Content -LiteralPath "$env:RUNNER_FIXTURE/ran" -Value yes
'@
        $r.Code | Should -Be 1
        $r.Out | Should -Match 'Use -SkipAnalyzer or -RequireAnalyzer'
        Test-Path -LiteralPath "$($r.Root)/ran" | Should -BeFalse
    }

    It 'R7 creates nested JUnit reports for passing and failing runs' {
        foreach ($body in $pass, $fail) {
            $r = Invoke-RunnerFixture -Body $body -Report 'new/results/pwsh.xml'
            $failed = [int]($body -eq $fail)
            $r.Code | Should -Be $failed -Because ($r.Out + $r.Err)
            $report = Get-FixtureReport $r
            $report.tests | Should -Be 1
            $report.failures | Should -Be $failed
            $name = if ($failed) { 'fails' } else { 'works' }
            $report.testsuite.testcase.name | Should -Match $name
        }
    }

    It 'R8 fails both report setup and a write failure after setup' {
        $early = Invoke-RunnerFixture -Report 'blocked/results.xml' -Prepare {
            param($Path)
            [IO.File]::WriteAllText([IO.Path]::GetDirectoryName($Path), 'block')
        }
        $early.Code | Should -Be 1
        $early.Out | Should -Match 'Report path .* is not usable'
        $late = Invoke-RunnerFixture -Report 'late.xml' -Body @'
Describe 'late' {
    It 'occupies the report path after setup' {
        $null = [IO.Directory]::CreateDirectory($env:RUNNER_REPORT)
    }
}
'@
        $late.Code | Should -BeGreaterThan 0
        Test-Path -LiteralPath $late.Path -PathType Container | Should -BeTrue
        $late.Out | Should -Match 'Pester returned no result'
        $late.Out | Should -Not -Match 'Test report:'
    }

    It 'R9 removes a stale report before a failing fixture starts' {
        $r = Invoke-RunnerFixture -Report 'stale.xml' -Prepare {
            param($Path)
            [IO.File]::WriteAllText($Path, [guid]::NewGuid().ToString())
        } -Body @'
Describe 'stale' {
    It 'checks before failing' {
        if (Test-Path -LiteralPath $env:RUNNER_REPORT) { throw 'old report present' }
        throw 'fresh failure'
    }
}
'@
        $r.Code | Should -Be 1
        $r.Out | Should -Match 'fresh failure'
        (Get-FixtureReport $r).failures | Should -Be 1
    }

    It 'R10 resolves a relative report from the caller before a location change' {
        $r = Invoke-RunnerFixture -Report 'reports/relative.xml' -Body @'
Describe 'relative' {
    It 'moves' { Set-Location -LiteralPath $env:RUNNER_FIXTURE }
}
'@
        $r.Code | Should -Be 0 -Because ($r.Out + $r.Err)
        (Get-FixtureReport $r).tests | Should -Be 1
        Test-Path -LiteralPath "$($r.Root)/reports/relative.xml" | Should -BeFalse
    }

    It 'R11 distinguishes zero discovered tests from passing and skipped tests' {
        (Invoke-RunnerFixture).Code | Should -Be 0
        (Invoke-RunnerFixture -Body "Describe 'skip' { It 'unused' -Skip { 1 } }").Code | Should -Be 0
        $empty = Invoke-RunnerFixture -Body '# no tests here'
        $empty.Code | Should -Be 1 -Because ($empty.Out + $empty.Err)
        $empty.Out | Should -Match 'No tests were discovered'
    }

    It 'R12 forwards arguments and isolates a disposable PSReadLine caller' {
        $driver = @'
Import-Module PSReadLine -ErrorAction Stop
$historyFile = Join-Path $PSScriptRoot 'history.txt'
Set-PSReadLineOption -HistorySavePath $historyFile
$env:RUNNER_PARENT = "$PID"
Set-Alias -Name ParentOnly -Value Get-Date
$previous = $ErrorActionPreference
& "$PSScriptRoot/tests/Invoke-Tests.ps1" @args
$code = $LASTEXITCODE
if ((Get-PSReadLineOption).HistorySavePath -ne $historyFile -or
    $env:RUNNER_PARENT -ne "$PID" -or (Get-Alias ParentOnly).Definition -ne 'Get-Date' -or
    $ErrorActionPreference -ne $previous) { throw 'Caller changed' }
'Caller intact'
exit $code
'@
        $r = Invoke-RunnerFixture -Driver $driver -Options '-SkipAnalyzer','-Output','Detailed' -Report 'child/report.xml' -Body @'
Describe 'isolation' {
    It 'changes only child state' {
        "$PID" | Should -Not -Be $env:RUNNER_PARENT
        Import-Module PSReadLine
        Set-PSReadLineOption -HistorySavePath "$env:RUNNER_FIXTURE/child-history.txt"
        $env:RUNNER_PARENT = 'child'
        Set-Alias -Scope Global -Name ParentOnly -Value Get-Item
        $global:ErrorActionPreference = 'Stop'
        throw 'child failure'
    }
}
'@
        $r.Code | Should -Be 1 -Because ($r.Out + $r.Err)
        $r.Out | Should -Match 'Caller intact'
        $r.Out | Should -Match 'child failure'
        $r.Out | Should -Not -Match 'PSScriptAnalyzer:'
        (Get-FixtureReport $r).failures | Should -Be 1
    }
}
