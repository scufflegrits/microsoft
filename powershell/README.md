# PowerShell

PowerShell references for Windows 11 sysadmins: a scripting-concepts guide,
and a profile (the Windows `.bashrc`/`.profile`) with its guide and quick
reference.

After installation, type `h` at an interactive PowerShell prompt to see
the [profile shortcuts](powershell-profile-cheat-sheet.md#help). Try
`h git` for Git commands or `h grep` to search the help. Use `history`
for this session's commands.

## Files

| File | What it is |
| -- | -- |
| [`powershell-profile-guide.md`](powershell-profile-guide.md) | How PowerShell profiles work compared with bash startup files: which file loads when, execution policy, installing the profile, PSReadLine, aliases vs. functions, startup time, troubleshooting |
| [`powershell-profile-cheat-sheet.md`](powershell-profile-cheat-sheet.md) | One-page quick reference: install, every command the profile adds, keys, and everyday tasks |
| [`profile.ps1`](profile.ps1) | The annotated profile itself: the master copy to install as `$PROFILE.CurrentUserAllHosts` |
| [`profile-completion.ps1`](profile-completion.ps1) | Interactive Tab completers and completion-cache commands, loaded by the profile |
| [`Install-Profile.ps1`](Install-Profile.ps1) | Installs or updates both scripts and builds the completion cache. Preview with `-WhatIf`, reverse one update with `-Undo` or restore the original files with `-Uninstall` |
| [`profile.d/90-local.ps1.example`](profile.d/90-local.ps1.example) | Starting point for machine-only settings; copy to `90-local.ps1` |
| [`tests/`](tests/) | Tests for the profile, installer and test runner |
| [`experimental/tabglow-hook/`](experimental/tabglow-hook/) | Prototype, not part of the profile: colors a Windows Terminal tab when Claude Code or Devin CLI finishes in it |
| [`powershell-profile-guide-CHANGELOG.md`](powershell-profile-guide-CHANGELOG.md) | Changes and test evidence for the guide and `profile.ps1` |
| [`powershell-profile-cheat-sheet-CHANGELOG.md`](powershell-profile-cheat-sheet-CHANGELOG.md) | Changes to the cheat sheet |

Install: `.\Install-Profile.ps1` from this folder (see the
[cheat sheet](powershell-profile-cheat-sheet.md#install)). What it does, and
how to do it by hand, is in
[§5 of the guide](powershell-profile-guide.md#5-install-the-profile).

## Your settings: profile.d\90-local.ps1

To change how the profile works on your machine, put your settings in
`profile.d\90-local.ps1`, not in `profile.ps1`. The installer replaces
`profile.ps1` every time you update, but it never touches your own
`profile.d` files, so your settings stay. The file is also yours alone: it
isn't in git and isn't shared.

Create it once from the example the installer copies, then open it:

```powershell
$dir = Join-Path (Split-Path $PROFILE.CurrentUserAllHosts) 'profile.d'
Copy-Item "$dir\90-local.ps1.example" "$dir\90-local.ps1"
notepad "$dir\90-local.ps1"
```

Remove the `#` in front of the lines you want, save, and open a new tab. For
example, this line keeps the two-line prompt (`promptstyle` shows the
choices):

```powershell
$ProfilePromptStyle = 'framework'
```

It can also hold a proxy, work modules, your own functions and aliases, and a
start folder. The [guide's profile.d section](powershell-profile-guide.md#13-profiled-snippets)
lists every setting with its default.

Maintainers can use the [review and release checklist](powershell-profile-guide.md#review-and-release-records)
to record what changed, which revision passed and what remains unverified.

## Architecture

`Install-Profile.ps1` installs the profile for PowerShell 7.6 or later.
An interactive session loads it with your own `profile.d`
settings and the Tab completers.

```mermaid
---
# Explicit class colors at the bottom supplement the theme; changing only
# the theme will not recolor those classes. Light default: export on white.
config:
  # The only built-in theme meant to be customized.
  theme: base
  # Stabilize the selector/shape contract; Mermaid 12 defaults to neo.
  look: classic
  # ELK is the default; also check a dagre copy, which Mermaid 11 hosts
  # without ELK draw instead. No curve is set: ELK ignores it.
  layout: elk
  # Hex colors are quoted: an unquoted # starts a YAML comment.
  # Set every variable the diagram relies on: hosts such as VS Code pass their
  # own theme colors, and front matter overrides only the keys it names.
  themeVariables:
    darkMode: false
    background: "#ffffff"
    primaryColor: "#eff6ff"
    primaryTextColor: "#0f172a"
    primaryBorderColor: "#2563eb"
    secondaryColor: "#f1f5f9"
    tertiaryColor: "#f8fafc"
    mainBkg: "#eff6ff"
    nodeBorder: "#2563eb"
    textColor: "#0f172a"
    titleColor: "#0f172a"
    lineColor: "#64748b"
    edgeLabelBackground: "#ffffff"
    clusterBkg: "#f8fafc"
    clusterBorder: "#64748b"
    noteBkgColor: "#fefce8"
    noteTextColor: "#0f172a"
    noteBorderColor: "#a16207"
  flowchart:
    nodeSpacing: 35
    rankSpacing: 55
    # The default, 200, breaks file names at their hyphens.
    wrappingWidth: 300
---
%% What Install-Profile.ps1 puts on a machine, and what an interactive session
%% loads. Sources: Install-Profile.ps1, profile.ps1 sections 2.9 and 2.12, and
%% profile-completion.ps1. Update this diagram when they change.
flowchart TB
  %% 0. White card behind everything, so the diagram reads on a dark page.
  subgraph SG_CARD[" "]
    direction TB

    %% 1. What you run and what it reads.
    REPO_FILES_01["Checkout of this folder<br/>profile, completion script, example"]
    REPO_INSTALL_01["Install-Profile.ps1"]

    %% 2. Installed files. Untitled group: edges enter it from above, and would
    %% run through a title (MMD-LAYOUT-09). The legend names it.
    subgraph SG_DOCUMENTS[" "]
      direction TB
      DOC_RECEIPT_01[("profile-backups<br/>Numbered copies")]
      DOC_EXAMPLE_01["90-local.ps1.example"]
      DOC_SNIPPET_01["Your profile.d\*.ps1"]
      DOC_COMPLETION_01["profile-completion.ps1"]
      DOC_PROFILE_01["PowerShell\profile.ps1<br/>PowerShell 7.6+"]
    end

    %% 3. Completion cache, outside Documents (%LOCALAPPDATA% by default).
    CACHE_UPDATE_01["Update-ProfileCompletion"]
    CACHE_SCRIPT_01[("Cached completion<br/>scripts")]

    SESSION_TAB_01["Interactive session"]

    %% 4. Install.
    REPO_FILES_01 edge_repo_files_install@--> REPO_INSTALL_01
    REPO_INSTALL_01 edge_install_receipt@-->|"records"| DOC_RECEIPT_01
    REPO_INSTALL_01 edge_install_example@-->|"copies if missing"| DOC_EXAMPLE_01
    REPO_INSTALL_01 edge_install_completion@-->|"installs"| DOC_COMPLETION_01
    REPO_INSTALL_01 edge_install_profile@-->|"installs<br/>or updates"| DOC_PROFILE_01
    REPO_INSTALL_01 edge_install_cache@-->|"runs"| CACHE_UPDATE_01
    CACHE_UPDATE_01 edge_cache_update_script@-->|"saves each installed<br/>tool's script"| CACHE_SCRIPT_01

    %% 5. A manual step: the installer never creates or edits a snippet.
    DOC_EXAMPLE_01 edge_example_snippet_manual@-.->|"you copy and edit"| DOC_SNIPPET_01

    %% 6. Startup: arrows point from the file to what loads it.
    DOC_COMPLETION_01 edge_completion_profile@-->|"Tab completers"| DOC_PROFILE_01
    DOC_SNIPPET_01 edge_snippet_profile@-->|"your settings"| DOC_PROFILE_01
    DOC_PROFILE_01 edge_profile_session@-->|"PowerShell 7"| SESSION_TAB_01
    CACHE_SCRIPT_01 edge_cache_session@-->|"on a tool's<br/>first Tab"| SESSION_TAB_01
  end

  %% 7. Node roles: pale fill, dark text, mid-tone border (template colors).
  classDef nodeScript fill:#eff6ff,stroke:#2563eb,color:#1e3a8a,stroke-width:2px
  classDef nodeStorage fill:#f5f3ff,stroke:#7c3aed,color:#4c1d95,stroke-width:2px
  classDef nodeSession fill:#ecfeff,stroke:#0e7490,color:#164e63,stroke-width:2px

  %% Edge meaning: the manual step is dotted, so it reads without color.
  classDef edgeFlow stroke:#64748b,stroke-width:2px
  classDef edgeManual stroke:#0e7490,stroke-width:2px
  classDef groupCard fill:#ffffff,stroke:none
  classDef groupDocuments fill:#f8fafc,stroke:#64748b,stroke-width:1px

  %% 8. Assignments: keep these synchronized when renaming elements.
  class REPO_FILES_01,REPO_INSTALL_01,CACHE_UPDATE_01 nodeScript
  class DOC_EXAMPLE_01,DOC_SNIPPET_01,DOC_COMPLETION_01,DOC_PROFILE_01 nodeScript
  class DOC_RECEIPT_01,CACHE_SCRIPT_01 nodeStorage
  class SESSION_TAB_01 nodeSession
  class SG_CARD groupCard
  class SG_DOCUMENTS groupDocuments

  class edge_repo_files_install,edge_install_receipt,edge_install_example edgeFlow
  class edge_install_completion,edge_install_profile edgeFlow
  class edge_install_cache,edge_cache_update_script,edge_cache_session edgeFlow
  class edge_completion_profile,edge_snippet_profile,edge_profile_session edgeFlow
  class edge_example_snippet_manual edgeManual
```

**Legend:** blue boxes are scripts, purple cylinders are saved data, and the
cyan box is your session. The gray area is your Documents folder. Solid arrows
are automatic; the dotted arrow is the one step you do by hand. Below the
installer, arrows point from a file to whatever loads it.

## Files installed on Windows

A default install places the following files and folders under the current user's Documents
folder. Run `[Environment]::GetFolderPath('MyDocuments')` in PowerShell to
find that folder, including when OneDrive redirects it.

| Path relative to Documents | Purpose |
| -- | -- |
| `PowerShell\profile-backups\` | Numbered backup folders and install records. Undo and uninstall keep them. |
| `PowerShell\profile.ps1` | Profile for PowerShell 7.6 or later. |
| `PowerShell\profile-completion.ps1` | Tab completion and cache-management commands for interactive sessions. |
| `PowerShell\profile.d\90-local.ps1.example` | Inactive template. Copy it to `90-local.ps1` in the same folder to enable machine-specific settings. |

The installer also builds `%LOCALAPPDATA%\PowerShellProfile\completions\<tool>.ps1`
for each supported tool whose completion script builds successfully. Set
`PROFILE_COMPLETION_CACHE` to choose another cache directory, or pass
`-SkipCompletionCache` to skip generation. At startup, only cached tools listed
in `$ProfileCompletionTools` are registered, after local `profile.d` snippets
load. Refresh checks for a recognizable registration command and keeps the
previous script if generation or validation fails. Treat generated scripts
and the cache directory as trusted code. See
[guide §10](powershell-profile-guide.md#10-tab-completion) for custom tools and
cache behavior. An update saves both existing scripts in `profile-backups`.
An unchanged installation creates no new folder. See the
[recovery instructions](powershell-profile-guide.md#undo-one-update).

## Working on this project

How to run the tests, and what runs on GitHub for each change, is in
[guide §16](powershell-profile-guide.md#16-test-the-profile).

## Credits

`profile.ps1` is written for this repository, and every function in it was
tested on Windows 11 with PowerShell 7.7 (see the changelog). The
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
