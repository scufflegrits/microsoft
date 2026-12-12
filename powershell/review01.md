# Project Improvements

This is already a thoughtfully engineered profile project: the installer is idempotent and transactional, supports `-WhatIf` and rollback, and has substantial Pester coverage.

## Implementation status

| # | Finding | Status |
|---|---|---|
| 1 | CI workflow | Closed. The parent repository already runs both editions and uploads JUnit reports. The guide link is correct. |
| 2 | Edited examples | Implemented. Existing examples are preserved. Verified in both editions. |
| 3 | Private snippet failures | Open. Recommended. |
| 4 | Test dependencies | Open. Recommended for runs that require linting. |
| 5 | Release checks | Open. Existing Pester checks run in CI. Local documentation link validation remains. |
| 6 | Existing-profile adoption | Open. Manual integration instructions recommended first. |
| 7 | Private settings | Closed. The parent repository already ignores private settings and the private directory. |
| 8 | Uninstall recovery | Implemented. Receipts record installed hashes and backups. Uninstall preserves edited files and recovers missing targets. Verified in both editions. |
| 9 | Unblocking current files | Open. Recommended. |
| 10 | Completion-cache preview | Implemented. Preview reports planned writes and stale removals without running generators or changing the cache. Verified in both editions. |
| 11 | Generated completions | Open. Restrict loading while retaining support for custom tools. |
| 12 | Native Tab completion | Implemented. Native completers preserve the preceding exit status and Git requests repository data only for arguments that use it. All 145 Pester tests passed in each Windows edition with zero analyzer findings. |
| 13 | Cross-platform harness | Open. LF is enforced. A shell syntax check in CI remains. |
| 14 | Release and licensing policies | Deferred pending maintainer decisions on licensing and distribution. |
| 15 | Script guide | Open. Clarify the source of its external examples. |
| 16 | Pester caller state | Open. Recommended. |
| 17 | AllSigned completion | Open. Correct documentation and cover the first-use failure. |

Windows verification for #2, #8, and #10: all 144 tests passed in PowerShell 7.7.1 and Windows PowerShell 5.1.26100.10248. PSScriptAnalyzer reported zero findings in each edition.

## Priorities

1. **Restore or add the CI workflow.**

   The repository has no tracked `.github/workflows` file, while the README and guide state that every change runs on GitHub-hosted Windows runners. Add the documented `powershell-tests.yml`, run both PowerShell 7 and Windows PowerShell 5.1, pin Pester and PSScriptAnalyzer, and upload JUnit reports. Correct the guide’s workflow link to `.github/workflows/powershell-tests.yml`; its current `../.github/...` target points outside this repository.

2. **Protect user-edited example files.**

   Each install overwrites a changed `profile.d\*.example` with no backup or prompt. Although the active `90-local.ps1` is safe, a user may annotate the template before copying it. Prefer copying only when the destination is absent, or add an explicit `-UpdateExamples` or `-ForceExamples` switch and back up changed templates.

3. **Isolate failures in private `profile.d` snippets.**

   A `throw`, parse error, or missing private dependency in one local snippet can abort the rest of the interactive profile setup. Dot-source each snippet within `try` / `catch`, emit a concise warning naming the failed file, and continue loading remaining snippets. Optionally provide a `ProfileFailFast` opt-in for users who prefer strict behavior.

4. **Add a first-class dependency bootstrap or check command.**

   The test runner correctly requires Pester but only warns and skips linting when PSScriptAnalyzer is absent. A `tests/Install-TestDependencies.ps1` script or `-RequireAnalyzer` switch would make clean-machine validation predictable.

5. **Enforce existing release checks in CI and add the missing release checks.**

   `Profile.Tests.ps1` already verifies profile-guide-changelog version consistency and ASCII/parse constraints for the shipped PowerShell files. Restore CI so those checks are required and visible on every change, then add Markdown-link validation and policy/release-link checks rather than duplicating the existing Pester assertions.

6. **Offer a safer existing-profile adoption path.**

   The default installer replaces an existing all-hosts profile and relies on dated backups. Add an alternative mode that writes a small managed loader into an existing profile, or displays the exact manual snippet, so users with a substantial pre-existing profile can integrate without replacement.

## Additional Findings

7. **Prevent accidental commits of private profile settings.**

   `90-local.ps1.example` instructs users to create a private `profile.d\90-local.ps1`, but there is no tracked `.gitignore` rule that excludes it. Add a narrow `/profile.d/90-local.ps1` rule and test it with `git check-ignore`; do not ignore every `profile.d\*.ps1`, which would prevent intentional shared snippets in the future. Decide explicitly whether the currently tracked `private/` directory is meant to remain tracked before adding an ignore rule for it, and establish a generated-test-report location before ignoring one.

8. **Make uninstall non-destructive and able to recover deleted installed files.**

   `Restore-NewestBackup` stops when the current target is absent, leaving a valid backup stranded. It can also remove a profile that the user replaced after a fresh install because profile and completion ownership is not recorded. Find and restore a backup even when the target is gone. Record minimal installation state (written hashes, prior existence, backup paths, and loader ownership) and only remove a no-backup target when it still matches the installer-written version. Test deleted targets, post-install user edits, and the corresponding loader and completion paths.

9. **Unblock files even when their contents are already current.**

   `Install-Profile.ps1` calls `Unblock-File` only after it copies a changed file. A byte-identical installed profile or completion script with a `Zone.Identifier` stream is reported as up to date but remains blocked by `RemoteSigned`. Detect and remove Mark of the Web independently of a content update, respecting `-WhatIf`, and test the hash-equal case.

10. **Make completion-cache `-WhatIf` truly non-mutating.**

    `Update-ProfileCompletion -WhatIf` can create the cache directory before its first `ShouldProcess` call and can report `cached` when no cache file was written. Guard directory creation and stale-cache removal with `ShouldProcess`, use statuses such as `would cache` and `would remove stale cache` for simulation, and assert that a nonexistent cache directory remains absent after `-WhatIf`. This matters because the installer parses the child process’s `cached` statuses as completed work.

11. **Treat generated completion scripts as an explicit code-execution boundary.**

    Completion generators emit PowerShell that is cached and later dot-sourced. Document that installed tool generators and the cache directory must be trusted, including the executable resolved from `PATH` and any `PROFILE_COMPLETION_CACHE` override. Restrict automatic cache loading to configured tool names (or track cache ownership in a manifest), reject unexpected cache files, and provide a command that lists cache paths, hashes, generator paths, and generation times. Document that a cache entry left behind after removing a custom tool remains eligible for loading.

12. **Preserve command status and avoid unnecessary native work during Tab completion.**

    Git, pip, winget, and dotnet completers invoke native programs in the interactive session, which can replace `$LASTEXITCODE` before the prompt renders it. Save and restore the value in `try` / `finally`; test it in both editions. Also query Git remotes and refs only in subcommands that need them, and silently return when optional executables are absent.

13. **Define cross-platform file and harness guarantees.**

    Add `.gitattributes` to enforce LF for `tests/run-on-vm.sh` and a CI check such as `bash -n tests/run-on-vm.sh` (optionally ShellCheck). This protects the documented Linux/WSL test harness from `core.autocrlf` shebang failures.

14. **Establish verified release artifacts and repository policy files.**

    Add `LICENSE`, `SECURITY.md`, and `RELEASING.md`, and link the policies from the README. If GitHub Releases are the intended delivery channel, publish a versioned ZIP with a SHA-256 checksum and document verification before telling ZIP users to unblock scripts. Assess Authenticode signatures or a signed catalog separately based on available certificate and release infrastructure.

15. **Reconcile or remove the orphaned script guide.**

    `Powershell-Script-Guide.md` repeatedly documents absent `CLAUDE.md` and `Backup-Profile.ps1` artifacts. Restore those artifacts, move the guide to the project it documents, or rewrite/remove it so repository documentation describes checked-in files. Extend documentation validation to catch references to absent local project files.

16. **Make the Pester suite restore caller state or isolate it in child processes.**

    `Profile.Tests.ps1` changes `PROFILE_COMPLETION_CACHE` and PSReadLine settings without restoring any pre-existing caller state, and dot-sources the profile into the test host. Capture and restore the environment variable and PSReadLine options in `AfterAll`; prefer `-NoProfile` child processes for profile-load behavior where practical.

17. **Clarify and test the `AllSigned` completion behavior.**

    The guide says the cache is skipped under `AllSigned`, but startup still discovers cache files and registers stand-ins; only the first delayed dot-source of an unsigned generated script is refused. Correct this wording in the guide and cheat sheet, do not recommend regeneration as a remedy, and test the one-attempt-per-session failure behavior.

## Suggested Order

Start with restoring CI and correcting its documentation claims, then prevent example-file overwrite and harden uninstall ownership and recovery behavior.
