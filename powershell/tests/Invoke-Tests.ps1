<#
.SYNOPSIS
    Runs the profile tests (Pester 5+) and PSScriptAnalyzer in the current
    edition. Exit code: number of failed tests plus analyzer findings.
.EXAMPLE
    pwsh -NoProfile -File .\tests\Invoke-Tests.ps1
    powershell -NoProfile -File .\tests\Invoke-Tests.ps1
.NOTES
    Needs Pester 5 or later and (for linting) PSScriptAnalyzer, installed
    where both editions can see them, for example (elevated):
      Save-PSResource Pester, PSScriptAnalyzer -Path 'C:\Program Files\WindowsPowerShell\Modules' -TrustRepository
#>
param(
    [ValidateSet('None', 'Normal', 'Detailed', 'Diagnostic')]
    [string]$Output = 'Normal',
    [switch]$SkipAnalyzer
)
# No script-wide $ErrorActionPreference = 'Stop': the completers under test
# must run with the console's default, Continue (gh's completion script fails
# in 5.1 under Stop; see the guide's Tab completion section).
$root = Split-Path -Parent $PSScriptRoot

Import-Module Pester -MinimumVersion 5.0 -ErrorAction Stop
$config = New-PesterConfiguration
$config.Run.Path = $PSScriptRoot
$config.Run.PassThru = $true
$config.Output.Verbosity = $Output
$result = Invoke-Pester -Configuration $config
$failures = $result.FailedCount + $result.FailedBlocksCount + $result.FailedContainersCount

if (-not $SkipAnalyzer) {
    if (Get-Module -ListAvailable -Name PSScriptAnalyzer) {
        $files = @('profile.ps1', 'profile-completion.ps1', 'Install-Profile.ps1') | ForEach-Object { Join-Path $root $_ }
        $files += Get-ChildItem -LiteralPath $PSScriptRoot -Filter *.ps1 | ForEach-Object FullName
        $findings = @($files | ForEach-Object {
                Invoke-ScriptAnalyzer -Path $_ -Settings (Join-Path $PSScriptRoot 'PSScriptAnalyzerSettings.psd1')
            })
        $findings | Format-Table -AutoSize Severity, RuleName, ScriptName, Line, Message | Out-String -Width 220 | Write-Host
        Write-Host ("PSScriptAnalyzer: {0} finding(s)" -f $findings.Count)
        $failures += $findings.Count
    }
    else { Write-Warning 'PSScriptAnalyzer is not installed: lint skipped.' }
}

Write-Host ("PowerShell {0}: {1} failure(s)" -f $PSVersionTable.PSVersion, $failures)
exit $failures
