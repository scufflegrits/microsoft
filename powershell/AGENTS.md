# Working on the PowerShell profile

These instructions apply to `powershell/` and its subdirectories. Paths below
are relative to this directory unless a command specifies the repository root.

## Start with the change

- Read [the project overview](README.md), inspect the working tree and trace
  callers, tests and user-facing examples before changing behavior. Preserve
  unrelated work. For a review-only request, report findings without editing.
- For each finding give the file and line, evidence, impact and a proposed
  check. Separate observed failures from risks and style suggestions.
- Reproduce a confirmed defect with a focused regression test first. Record
  the initial outcome, then make the smallest change that fixes the cause.
  Keep style cleanup separate from behavior changes.
- Keep machine names, private paths, credentials, personal snippets, reports
  and screenshots out of tracked files. Use disposable fixtures and generic
  hostnames in examples.

## Preserve the shell

- Target PowerShell 7.6 or later on Windows. Windows 11 is the primary test
  environment. Keep `profile.ps1` ASCII and preserve the Windows PowerShell
  5.1 refusal checks (T24/T25). Use character codes for Unicode borders.
- The profile is dot-sourced. Keep Part 1 fast, silent and safe for repeated
  loads. Preserve the PSReadLine check before Part 2. Verify both a clean
  non-interactive child and an interactive session when changing startup.
- Limit strict mode and error preferences to scopes that need them. Avoid
  changing the caller's defaults or leaking temporary variables and helpers.
  Keep normal pipeline output separate from diagnostics and host display.
- Use full command names in scripts. The short Linux-style profile commands
  and aliases are deliberate. Check name resolution before adding one.
  Keep `history` for session history, `r N` for replay and `hist` for saved
  history. Interactive `h` opens help unless a snippet overrides it.
- For a public command change, update [built-in help](powershell-profile-guide.md#built-in-profile-help),
  the function inventory, alias targets and H1–H16 in
  [Profile.Tests.ps1](tests/Profile.Tests.ps1). Check literal searches,
  narrow layouts, plain pipeline output and `-Plain` capture.
- Preserve ordered [snippet loading](powershell-profile-guide.md#13-profiled-snippets)
  and local overrides. Keep [cached completion](powershell-profile-guide.md#cached-completion-scripts)
  lazy. Register configured tools after snippets run. Generate completions
  during explicit refresh or installation, outside normal shell startup.
- For startup-sensitive changes, compare baseline and candidate in fresh
  `pwsh -NoProfile` processes with PSReadLine imported before measurement.
  Hold engine, cache, snippets and working directory constant. Alternate
  runs and record sample count, median and p95. Measure both `$ProfileLoadMs`
  and elapsed time around dot-sourcing to include parsing. Time new commands
  separately. See [startup time](powershell-profile-guide.md#14-startup-time).

## Protect the installation

- Read [installation and recovery](powershell-profile-guide.md#5-install-the-profile)
  and [Install-Profile.Tests.ps1](tests/Install-Profile.Tests.ps1). Exercise
  changes under TestDrive with a disposable `-DocumentsPath`. Keep the real
  profile, snippets, history and completion cache outside test fixtures.
- Preserve the managed pair of scripts, existing host profile and user
  settings. Verify idempotent installs, truthful `-WhatIf` previews and
  confirmation behavior. Check both the console report and process exit
  status under `pwsh -File`. An explicit success exit can lose buffered output.
- Keep numbered receipts intact. `-Undo` reverses one active update.
  `-Uninstall` restores the state before the first active installation.
  Check interrupted writes, recovery, retry and refusal of unexpected edits.
- Use literal paths for user files. Test spaces and brackets. Preserve
  protection against links and unknown reparse points (T40/T46). Check
  Cloud Files recovery (T48) and safe failure for inaccessible files.
  Distinguish disposable placeholder tests from live OneDrive verification.
- For locking changes check contention, abandoned locks and independent
  targets (T39/T44/T45). Exercise separate Windows sessions when changing
  lock scope. For preview changes check T35–T38.
- [Stress-Installer.ps1](tests/Stress-Installer.ps1) is a separate Windows
  exercise for installer changes. It terminates test installers and races
  processes in scratch folders. Review its help, use a fresh `-OutputPath`
  and retain the seed and diagnostics. Ordinary Pester runs do not cover it.

## Run the relevant checks

Use the existing runner for the full Windows suite. It isolates interactive
state, runs Pester 6.3.0 or later and applies the project analyzer settings.
From `powershell/` in PowerShell 7.6+ on Windows with PSScriptAnalyzer installed,
use a fresh report path for each run.

```powershell
$report = Join-Path ([IO.Path]::GetTempPath()) ("profile-{0}.xml" -f [guid]::NewGuid())
pwsh -NoProfile -File ./tests/Invoke-Tests.ps1 -RequireAnalyzer -Output Detailed -ReportPath $report
$LASTEXITCODE
```

Alternatively, from `powershell/` in Bash with SSH access to a Windows test
host, replace the example destination with the configured one. The wrapper
copies `tests/` and `profile.d/`, including local files. Check their contents
first or use a clean export. Use a new directory because the wrapper replaces
an earlier report at the same destination.

```bash
report_dir=$(mktemp -d) || exit 1
PROFILE_TEST_VM=user@windows-host PROFILE_TEST_REPORT_DIR="$report_dir" \
  bash tests/run-on-vm.sh Detailed
```

- Record the exit status immediately. Compare JUnit test counts with console
  output and explain skips. Analyzer findings appear only in the console.
  Keep [project settings](tests/PSScriptAnalyzerSettings.psd1) and their
  documented exceptions. Check analyzer coverage when adding sources.
- For documentation changes, check examples and relative links. For diagrams,
  lint and render changed Mermaid blocks and inspect light and dark views.
  Run the following from the **repository root** in Bash. The link checker
  reads Git's tracked file list, so include proposed new files in a scratch
  index or a staged review copy.

```bash
git diff --check
python3 .github/scripts/check-links.py
git ls-files -z '*.sh' | xargs -0 -r -n 1 bash -n
git ls-files -z '*.sh' | xargs -0 -r shellcheck
```

- After an authorized push, use `gh run list --commit "$(git rev-parse HEAD)"`
  and `gh run watch RUN_ID --exit-status` for applicable runs. Check both
  repository checks and Windows profile tests when triggered. Read the log
  for the actual engine version. Record whether 7.6.x was exercised.
- Report what ran, what failed and what remains unverified. See
  [testing](powershell-profile-guide.md#16-test-the-profile) for setup,
  isolation, CI and report details.

## Documentation and releases

Keep the [guide](powershell-profile-guide.md), [cheat sheet](powershell-profile-cheat-sheet.md),
README and relevant changelogs consistent with tested behavior. Distinguish
historical results from current requirements. Development guidance alone
does not require a profile version bump.

Keep release approval separate from implementation. For an approved release,
synchronize versions and examples, rerun checks and verify the release commit
before tagging. Check the remote annotated tag target. When installation is
authorized, verify both installed hashes, receipt, preserved user settings
and a fresh interactive session. Clean up only resources created for the task.

## Optional engineering references

The project works without PowerShellAI. These guides are optional reading
pinned to the reviewed v1.3.0 commit. Follow the local conventions above
where they differ. If the links are unavailable, continue with this file
and the local documentation. Do not add a sibling checkout, submodule,
automatic download or required PowerShellAI CI job.

- [PowerShell best practices](https://github.com/scufflegrits/powershellai/blob/e2993914123e0c68e863e55e7aa7b53e2ae1d788/powershell-best-practices.md)
- [Pester testing](https://github.com/scufflegrits/powershellai/blob/e2993914123e0c68e863e55e7aa7b53e2ae1d788/powershell-pester-testing.md)
- [PSScriptAnalyzer](https://github.com/scufflegrits/powershellai/blob/e2993914123e0c68e863e55e7aa7b53e2ae1d788/powershell-psscriptanalyzer.md)

### Optional local guide check

For an additional review, use a clean export of the revision under review.
The checker scans recursively, including untracked files. Keep private
reports and local snippets outside the export. Check its source list first.
Set `$env:GUIDE_CHECKER` to the absolute path of
`Invoke-PowerShellGuideCheck.ps1` from the reviewed PowerShellAI commit
`e2993914123e0c68e863e55e7aa7b53e2ae1d788` outside that export.

Run this from the export root containing `powershell/` in PowerShell 7.
The fresh process keeps module selection and exit status local to the check.

```powershell
pwsh -NoProfile -NonInteractive -Command {
    $ErrorActionPreference = 'Stop'
    $checker = $env:GUIDE_CHECKER
    if (!$checker -or !(Test-Path -LiteralPath $checker -PathType Leaf)) {
        throw 'Set GUIDE_CHECKER to the reviewed checker script.'
    }
    if (!(Test-Path -LiteralPath ./powershell/profile.ps1 -PathType Leaf)) {
        throw 'Expected the exported powershell directory.'
    }
    Import-Module PSScriptAnalyzer -RequiredVersion 1.25.0
    $LASTEXITCODE = 0
    & $checker -Path ./powershell -Settings ./powershell/tests/PSScriptAnalyzerSettings.psd1 -Severity Error,Warning,Information
    exit $LASTEXITCODE
}
$LASTEXITCODE
```

Confirm the settings path and the completion summary. An empty target can
exit 0 without a scan. Treat a missing checker or missing summary as an
incomplete check. Warnings and errors fail the check. Information includes
possible array appends that need review of types and loop bounds. Always
run the project's tests and required analyzer independently.
