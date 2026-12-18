#Requires -Version 7.6
<#
.SYNOPSIS
    Runs the profile tests (Pester 6.3.0+) and PSScriptAnalyzer in the current
    edition. Exit code: number of failed tests, blocks, and test files plus
    analyzer findings, capped at 255 (ssh passes only 8 bits, so 256 would
    read as 0). A missing result or an otherwise successful run that discovers
    zero tests counts as one failure. Discovered tests may all be skipped.
.PARAMETER RequireAnalyzer
    Counts a missing PSScriptAnalyzer as one failure. Without it, a missing
    analyzer gives a warning and lint is skipped. CI and run-on-vm.sh use it.
.PARAMETER ReportPath
    Optional. Writes Pester's results as JUnit XML to this file, relative to
    the current directory. Creates the parent folder and replaces an existing
    file. Analyzer findings are not in the report: they appear only in the
    console. If the report cannot be written, Pester returns no result and
    the run fails.
.EXAMPLE
    pwsh -NoProfile -File .\tests\Invoke-Tests.ps1
.EXAMPLE
    pwsh -NoProfile -File .\tests\Invoke-Tests.ps1 -ReportPath '.\reports\pwsh.xml'
.NOTES
    Run from an interactive session, it starts a fresh -NoProfile process of
    the same edition: the tests load the profile and change PSReadLine's
    history path, options, and keys, which could not all be put back.

    Needs Pester 6.3.0 or later and (for linting) PSScriptAnalyzer, installed
    for PowerShell 7, for example (elevated):
      [IO.Directory]::CreateDirectory('C:\Program Files\PowerShell\Modules') | Out-Null
      Save-PSResource -Name Pester -Version 6.3.0 -Path 'C:\Program Files\PowerShell\Modules' -TrustRepository
#>
param(
    [ValidateSet('None', 'Normal', 'Detailed', 'Diagnostic')]
    [string]$Output = 'Normal',
    [switch]$SkipAnalyzer,
    [switch]$RequireAnalyzer,
    [string]$ReportPath
)
if ($SkipAnalyzer -and $RequireAnalyzer) {
    Write-Host 'Use -SkipAnalyzer or -RequireAnalyzer, not both.'
    exit 1
}
# PSReadLine is loaded only in interactive sessions, as profile.ps1 relies on.
if (Get-Module -Name PSReadLine) {
    $childArgs = @('-NoProfile', '-File', $PSCommandPath, '-Output', $Output)
    if ($SkipAnalyzer) { $childArgs += '-SkipAnalyzer' }
    if ($RequireAnalyzer) { $childArgs += '-RequireAnalyzer' }
    if ($ReportPath) { $childArgs += '-ReportPath', $ReportPath }
    & (Get-Process -Id $PID).Path @childArgs
    exit $LASTEXITCODE
}
# No script-wide $ErrorActionPreference = 'Stop': the completers under test
# must run with the console default of Continue.
$root = Split-Path -Parent $PSScriptRoot

Import-Module Pester -MinimumVersion 6.3.0 -ErrorAction Stop
$config = New-PesterConfiguration
$config.Run.Path = $PSScriptRoot
$config.Run.PassThru = $true
$config.Output.Verbosity = $Output
if ($ReportPath) {
    # Resolve now: Pester 5 resolves a relative path only when it writes the
    # report, after the tests may have changed the current location.
    try {
        $ReportPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ReportPath)
        [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $ReportPath))
        # A failed run must not leave an earlier report behind.
        if (Test-Path -LiteralPath $ReportPath -PathType Leaf) { Remove-Item -LiteralPath $ReportPath -ErrorAction Stop }
    }
    catch {
        Write-Host ("Report path '{0}' is not usable: {1}" -f $ReportPath, $_.Exception.GetBaseException().Message)
        exit 1
    }
    $config.TestResult.Enabled = $true
    $config.TestResult.OutputFormat = 'JUnitXml'
    # Pester resolves the parent as a wildcard pattern but writes the leaf
    # literally. Keep the unescaped path for our own checks and messages.
    $folder = [WildcardPattern]::Escape([IO.Path]::GetDirectoryName($ReportPath))
    $config.TestResult.OutputPath = [IO.Path]::Combine($folder, [IO.Path]::GetFileName($ReportPath))
}
# Pester restores its starting location with Set-Location -Path. Brackets
# in the caller's path can select a different folder or produce an error.
$move = [WildcardPattern]::ContainsWildcardCharacters($PWD.Path)
if ($move) { Push-Location -LiteralPath $PSScriptRoot -ErrorAction Stop }
try { $result = Invoke-Pester -Configuration $config }
finally { if ($move) { Pop-Location } }
if ($null -eq $result) {
    # Pester reports some failures, such as an unwritable report, by
    # writing an error and returning nothing rather than throwing.
    Write-Host 'Pester returned no result: the test run or the report failed (see the error above).'
    $failures = 1
}
else {
    $failures = $result.FailedCount + $result.FailedBlocksCount + $result.FailedContainersCount
    if ($failures -eq 0 -and $result.TotalCount -eq 0) {
        Write-Host "No tests were discovered in $PSScriptRoot."
        $failures = 1
    }
}
if ($ReportPath -and (Test-Path -LiteralPath $ReportPath -PathType Leaf)) { Write-Host "Test report: $ReportPath" }

if (-not $SkipAnalyzer) {
    if (Get-Module -ListAvailable -Name PSScriptAnalyzer) {
        # Found, not listed, so a new script can't be missed. Scripts in
        # profile.d are private local snippets, so that folder is left out.
        $files = @(
            Get-ChildItem -LiteralPath $root -File -Filter *.ps1
            Get-ChildItem -LiteralPath $PSScriptRoot -File -Recurse -Filter *.ps1
        ) | Where-Object Extension -eq '.ps1' | ForEach-Object FullName
        $findings = @($files | ForEach-Object {
                Invoke-ScriptAnalyzer -Path $_ -Settings (Join-Path $PSScriptRoot 'PSScriptAnalyzerSettings.psd1')
            })
        Write-Host ("Analyzed {0} files: {1}" -f $files.Count, (($files | ForEach-Object { [IO.Path]::GetRelativePath($root, $_) }) -join ', '))
        $findings | Format-Table -AutoSize Severity, RuleName, ScriptName, Line, Message | Out-String -Width 220 | Write-Host
        Write-Host ("PSScriptAnalyzer: {0} finding(s)" -f $findings.Count)
        $failures += $findings.Count
    }
    elseif ($RequireAnalyzer) {
        Write-Host 'PSScriptAnalyzer is not installed, and -RequireAnalyzer needs it.'
        $failures++
    }
    else { Write-Warning 'PSScriptAnalyzer is not installed: lint skipped.' }
}

Write-Host ("PowerShell {0}: {1} failure(s)" -f $PSVersionTable.PSVersion, $failures)
exit [Math]::Min($failures, 255)
