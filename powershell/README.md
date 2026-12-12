# PowerShell

PowerShell references for Windows 11 sysadmins: a scripting-concepts guide,
and a profile (the Windows `.bashrc`/`.profile`) with its guide and quick
reference.

## Files

| File | What it is |
| -- | -- |
| [`powershell-profile-guide.md`](powershell-profile-guide.md) | How PowerShell profiles work compared with bash startup files: which file loads when, execution policy, one profile for 5.1 and 7, PSReadLine, aliases vs. functions, startup time, troubleshooting |
| [`powershell-profile-cheat-sheet.md`](powershell-profile-cheat-sheet.md) | One-page quick reference: install, every command the profile adds, keys, and everyday tasks |
| [`profile.ps1`](profile.ps1) | The annotated profile itself: the master copy to install as `$PROFILE.CurrentUserAllHosts` |
| [`profile-completion.ps1`](profile-completion.ps1) | Interactive Tab completers and completion-cache commands, loaded by the profile |
| [`Install-Profile.ps1`](Install-Profile.ps1) | Installs, updates (`-WhatIf` to preview), or removes (`-Uninstall`) the profile and the 5.1 loader, with backups; builds the completion cache |
| [`profile.d/90-local.ps1.example`](profile.d/90-local.ps1.example) | Starting point for machine-only settings; copy to `90-local.ps1` |
| [`tests/`](tests/) | Pester tests for the profile and the installer, PSScriptAnalyzer settings, and `run-on-vm.sh` to run both editions over SSH; the same suite runs on GitHub's Windows runners for every change ([guide §16](powershell-profile-guide.md#16-test-the-profile)) |
| [`powershell-profile-guide-CHANGELOG.md`](powershell-profile-guide-CHANGELOG.md) | Changes and test evidence for the guide and `profile.ps1` |
| [`powershell-profile-cheat-sheet-CHANGELOG.md`](powershell-profile-cheat-sheet-CHANGELOG.md) | Changes to the cheat sheet |
| [`Powershell-Script-Guide.md`](Powershell-Script-Guide.md) | Scripting concepts: comment-based help, native-command arguments, Robocopy, console output, progress bars. Its examples come from a backup script that isn't in this repository |

Install: `.\Install-Profile.ps1` from this folder (see the
[cheat sheet](powershell-profile-cheat-sheet.md#install)). What it does, and
how to do it by hand, is in
[§5 of the guide](powershell-profile-guide.md#5-install-the-profile).

## Architecture

The installer deploys a shared profile for PowerShell 7 and Windows PowerShell 5.1. Interactive sessions load local configuration and register completion scripts for configured tools.

```mermaid
---
config:
  theme: base
  look: classic
  layout: elk
  themeVariables:
    darkMode: false
    background: "#ffffff"
    primaryColor: "#eff6ff"
    primaryTextColor: "#0f172a"
    primaryBorderColor: "#2563eb"
    lineColor: "#64748b"
    edgeLabelBackground: "#ffffff"
    clusterBkg: "#f8fafc"
    clusterBorder: "#64748b"
---
flowchart TB
  %% White card keeps the diagram readable on dark pages.
  subgraph SG_CARD[" "]
    direction TB
  subgraph SG_REPOSITORY["Repository"]
    direction TB
    REPO_INSTALL["Install-Profile.ps1"]
    REPO_SOURCE["Profile, completion script,<br/>and example template"]
    REPO_TESTS["Pester tests and<br/>PSScriptAnalyzer"]
    REPO_RUNNERS["GitHub Actions and<br/>remote VM harness"]
  end

  subgraph SG_DOCUMENTS["User Documents"]
    direction TB
    USER_LOADER["Windows PowerShell 5.1 loader"]
    USER_PROFILE["Shared profile.ps1"]
    USER_COMPLETION["profile-completion.ps1"]
    USER_EXAMPLE["profile.d example"]
    USER_SNIPPETS["profile.d local snippets"]
    USER_STATE["Install receipts<br/>and dated backups"]
  end

  subgraph SG_COMPLETION["Completion cache"]
    direction TB
    NATIVE_TOOLS["Installed tools"]
    CACHED_SCRIPTS["Generated completion scripts"]
  end

  SESSION["Interactive PowerShell session"]

  %% Installation and recovery
  REPO_SOURCE -->|"source files"| REPO_INSTALL
  REPO_INSTALL -->|"installs"| USER_PROFILE
  REPO_INSTALL -->|"installs"| USER_COMPLETION
  REPO_INSTALL -->|"copies if missing"| USER_EXAMPLE
  REPO_INSTALL -->|"writes"| USER_LOADER
  REPO_INSTALL -->|"records"| USER_STATE
  USER_EXAMPLE -.->|"user copies and edits"| USER_SNIPPETS

  %% Startup and completion
  USER_LOADER -->|"loads in 5.1"| USER_PROFILE
  USER_PROFILE -->|"interactive sessions"| USER_COMPLETION
  USER_PROFILE -->|"dot-sources in name order"| USER_SNIPPETS
  USER_SNIPPETS -->|"configures tools"| USER_COMPLETION
  USER_COMPLETION -->|"registers completers"| SESSION
  USER_COMPLETION -->|"generates cache"| NATIVE_TOOLS
  NATIVE_TOOLS -->|"emits PowerShell"| CACHED_SCRIPTS
  SESSION -->|"first Tab loads configured script"| CACHED_SCRIPTS

  %% Validation
  REPO_RUNNERS -->|"runs in both editions"| REPO_TESTS
  REPO_TESTS -->|"checks"| REPO_SOURCE
  REPO_TESTS -->|"checks"| REPO_INSTALL

  end

  classDef card fill:#ffffff,stroke:none
  classDef code fill:#eff6ff,stroke:#2563eb,color:#1e3a8a,stroke-width:2px
  classDef data fill:#f5f3ff,stroke:#7c3aed,color:#4c1d95,stroke-width:2px
  classDef actor fill:#ecfeff,stroke:#0e7490,color:#164e63,stroke-width:2px
  classDef group fill:#f8fafc,stroke:#64748b,stroke-width:1px
  class REPO_INSTALL,REPO_SOURCE,REPO_TESTS,REPO_RUNNERS,USER_LOADER,USER_PROFILE,USER_COMPLETION,USER_EXAMPLE,USER_SNIPPETS code
  class USER_STATE,CACHED_SCRIPTS data
  class NATIVE_TOOLS,SESSION actor
  class SG_CARD card
  class SG_REPOSITORY,SG_DOCUMENTS,SG_COMPLETION group
```

## Files installed on Windows

A default install places four files under the current user's Documents
folder. Run `[Environment]::GetFolderPath('MyDocuments')` in PowerShell to
find that folder, including when OneDrive redirects it.

| Path relative to Documents | Purpose |
| -- | -- |
| `PowerShell\profile.ps1` | Shared profile for PowerShell 7 and Windows PowerShell 5.1. |
| `PowerShell\profile-completion.ps1` | Tab completion and cache-management commands for interactive sessions. |
| `PowerShell\profile.d\90-local.ps1.example` | Inactive template. Copy it to `90-local.ps1` in the same folder to enable machine-specific settings. |
| `WindowsPowerShell\profile.ps1` | Loads the shared profile in 5.1. Use `-SkipLoader` to skip this step. |

The installer also builds `%LOCALAPPDATA%\PowerShellProfile\completions\<tool>.ps1`
for each supported tool whose completion script builds successfully. Set
`PROFILE_COMPLETION_CACHE` to choose another cache directory, or pass
`-SkipCompletionCache` to skip generation. At startup, only cached tools listed
in `$ProfileCompletionTools` are registered, after local `profile.d` snippets
load. Treat generated scripts and the cache directory as trusted code. See
[guide §10](powershell-profile-guide.md#10-tab-completion) for custom tools and
cache behavior. Dated `.bak` files appear beside existing scripts when the
installer backs them up.

## Credits

`profile.ps1` is written for this repository, and every function in it was
tested on Windows 11 with PowerShell 7.7 and 5.1 (see the changelog). The
*ideas* for which commands to include came from these community profiles and
references. No code was copied from them; names were changed where the
original collided with a built-in PowerShell alias.

| Idea in `profile.ps1` | Borrowed from |
| -- | -- |
| `grep`, `df`, `pkill`, `pgrep`, `touch`, `uptime`, `export`, `which`, and `open` as profile functions (its README's "Unix like commands" and "out of the box" lists); a minimal bash-style prompt with `~` for home; the overall "Windows for a long-time \*nix user" approach. Its `sudo` function is not used here (see below) | [mikemaccana/powershell-profile](https://github.com/mikemaccana/powershell-profile) |
| `head`, `tail`, `du`, `ll`, `which`, `export`, `pgrep`, `pkill`, `grep`, `df`, `uptime`, `touch` (its README's "Supported Linux Commands" list). Its one-line `iwr \| iex` installer is not recommended (see below) | [CrazyWolf13/unix-pwsh](https://github.com/CrazyWolf13/unix-pwsh) |
| `grep` wrapping `Select-String`; `df` wrapping `Get-Volume`; keeping "Linux-like commands" as their own group | [Helpful functions for your PowerShell profile](https://thesmashy.medium.com/helpful-functions-for-your-powershell-profile-9fece679f4d6) (Medium) |
| `grep` and `touch` mapped to PowerShell commands | [UnixLike module](https://www.powershellgallery.com/packages/UnixLike/0.2.0/Content/UnixLike.psm1) (PowerShell Gallery) |
| `Select-String` as PowerShell's grep | [Select-String and Grep](https://devblogs.microsoft.com/powershell/select-string-and-grep/) (PowerShell Team blog) |
| Git shortcuts as functions that pass `@args` through (`gs` = `git status -sb`, `glog` = `git log --oneline --graph`) | [jamesallman/powershell-gitaliases](https://awesome.ecosyste.ms/projects/github.com%2Fjamesallman%2Fpowershell-gitaliases), [wazeerc/git-aliases](https://awesome.ecosyste.ms/projects/github.com%2Fwazeerc%2Fgit-aliases), [PSGitAlias](https://www.powershellgallery.com/packages/PSGitAlias/0.0.3/Content/Aliases.ps1), [PowerShell aliases reference](https://www.mintlify.com/heyitsiveen/windows-11/powershell/aliases) |
| `winget` and `dotnet` completers | Microsoft's documented snippets: [winget tab completion](https://learn.microsoft.com/windows/package-manager/winget/tab-completion), [dotnet tab completion](https://learn.microsoft.com/dotnet/core/tools/enable-tab-autocomplete) (the winget adaptation also restores the console encodings after completion) |
| Cached completion scripts for `gh`, `kubectl`, `helm`, `docker`, `starship`, `uv`, `rustup` | Each tool's own `completion powershell` command, documented by the tool; the cache, load-on-first-Tab stand-in, and the `global:` rewrite are our own |
| `pip` completion through `PIP_AUTO_COMPLETE` / `COMP_WORDS` / `COMP_CWORD` | The protocol pip's own `pip completion` scripts use ([pip docs](https://pip.pypa.io/en/stable/user_guide/#command-completion)); its PowerShell script overrides the obsolete `TabExpansion`, so we call the protocol directly |
| ssh host completion from `~/.ssh/config` | A common idea in bash-completion and PowerShell profiles; our parser follows [ssh_config(5)](https://man.openbsd.org/ssh_config) (`Include`, `Host=`, first value wins) |
| Prompt engine kept separate from the profile | [Starship](https://github.com/starship/starship/blob/master/docs/config/README.md): its PowerShell init only defines `prompt` and sets `STARSHIP_SHELL` ([init script](https://docs.rs/crate/starship/1.25.1/source/src/init/starship.ps1)); it adds no aliases |

Our own choices, not taken from those sources:

- **`gl`, `gp`, and `gc` are not used.** Several of the git-alias sources use
  them, but they are built-in ReadOnly aliases, so a function with those names
  never runs ([guide §9](powershell-profile-guide.md#choosing-names-that-dont-clash)).
  `glog`, `gpl`, and `gpu` replace them.
- **No `sudo` function.** Windows 11 24H2 ships `sudo.exe`.
- **`pkill` asks before stopping anything**, and `df` is display-only.
- **Completion scripts are cached, not generated per tab.** The usual advice
  (`gh completion -s powershell | Out-String | Invoke-Expression` in the
  profile) runs the tool every time a tab opens ([guide §10](powershell-profile-guide.md#10-tab-completion)).
- **Not recommended:** the one-line installers some of these projects offer
  (`irm <url> | iex`). They run unreviewed code, and they also miss the
  Mark-of-the-Web check described in
  [guide §4](powershell-profile-guide.md#4-execution-policy-and-blocked-profiles).
  Copy individual functions instead.

The links were collected, and the two GitHub READMEs above read, on
2026-12-10. Community profiles change, so a
linked page may no longer contain the idea credited to it.
