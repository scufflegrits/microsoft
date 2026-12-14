---
Title: Changelog — VS Code settings reference
Updated: 2026-12-13
Companion: vscode-json-settings
---

# Changelog — VS Code settings reference

Changes to `vscode-json-settings.md` and the annotated `settings.json` beside
it, newest first. Each entry says what changed, why, and how it was checked.
Sources are collected in [References](#references).

## r1.2.0 — 2026-12-13

Checked on a Mac: macOS 27.2.1 (build 26B7131), with Visual Studio Code
**1.150.0** (commit `c1c08d4b`). The guide's reference build stays 1.140.0.
The annotated `settings.json` is now symlinked into the Mac's VS Code user
folder, so its values were seen working, not only parsed. Commits:
`36ecddf`, `9b4ec26`, `8ee4786`, and this one.

### Fixed

- **Theme names** (§18, Appendix A, `settings.json`).
  `workbench.preferredDarkColorTheme` and `preferredLightColorTheme` used
  `Default Dark Modern` and `Default Light Modern`. 1.150.0 marks those as
  invalid: the themes are now `Dark Modern` and `Light Modern`. Left unset,
  1.150.0 falls back to its new defaults, `Dark 2026` and `Light 2026`. [R4]
- **`chat.disableAIFeatures` restored** (`settings.json`). `36ecddf` removed it
  unnoticed, with the commented `extensions.autoUpdateDelay` tip, leaving its
  comment on `extensions.autoCheckUpdates`. The change was on disk before
  that commit and was probably made by VS Code during the upgrade to 1.150.0;
  the cause was not confirmed. `9b4ec26` put all four lines back.

### Added

- **Quieter rulers and clearer tabs on Dark Modern** (§18, `settings.json`).
  Theme-scoped `workbench.colorCustomizations`: rulers `#333333`; tab borders,
  inactive tab and tab bar colours; the active tab's top line set explicitly;
  amber (`#E2C08D`) lines on unsaved tabs in place of the default blue. Light
  Modern gets a ruler colour only.
- **Modern UI note** (§18). 1.150.0 enables `workbench.experimental.modernUI`
  by default. Its connected editor tabs draw the active tab's top line only
  from user colour customizations and ignore the theme's
  `tab.activeBorderTop`, so the setting has to be set. [R4]
- **macOS** (intro, §8, §14, Appendix C, `settings.json`): zsh as the default
  terminal profile (`terminal.integrated.defaultProfile.osx`); new subsection
  "Option as Meta on macOS" (`terminal.integrated.macOptionIsMeta`); the
  symlink command and folder; macOS file locations. The guide still covers
  Linux and Windows in full and macOS only where it differs.
- **Markdown links that stay correct** (§18, `settings.json`):
  `markdown.validate.enabled`, `markdown.updateLinksOnFileMove.enabled`,
  `markdown.editor.pasteUrlAsFormattedLink.enabled`.
- **Smaller additions**: `editor.stickyScroll.maxLineCount` 8 (§7);
  `workbench.editor.revealIfOpen` and
  `workbench.editor.pinnedTabsOnSeparateRow` (§18).
- **§14**: a symlinked settings file receives whatever VS Code writes to it;
  read `git diff` before committing. **§19**: checks for the Option key, tab
  colours, Markdown validation, and an unexpected diff after an upgrade.

### Verified

- **Setting keys.** Every key added in this release appears in the 1.150.0
  workbench code or in the bundled Markdown extension's `package.json`, with
  the defaults the guide quotes (`macOptionIsMeta` false, `revealIfOpen`
  false, `pinnedTabsOnSeparateRow` false, `markdown.validate.enabled` false,
  sticky scroll 5 lines). `chat.disableAIFeatures` and
  `extensions.autoUpdateDelay` still exist. [R4]
- **Theme rename.** 1.150.0's own migration maps `Default Dark Modern` →
  `Dark Modern`, `Default Light Modern` → `Light Modern`, `Default Dark+` →
  `Dark+`, `Default Light+` → `Light+`. [R4]
- **On screen**, with the symlinked file: rulers dimmed; tabs easier to tell
  apart; the active tab's blue line appears only once `tab.activeBorderTop`
  is set; unsaved tabs show amber.
- **Option as Meta.** In the integrated terminal, `cat -v` then Option+B
  printed `^[b`; `bindkey` showed zsh's Emacs bindings (`backward-word`,
  `forward-word`, `kill-word`, `backward-kill-word`, `insert-last-word`).
- **JSON.** The annotated `settings.json` parses as JSONC (145 top-level keys).

### Not verified

- The release that renamed the themes. Release notes found mention new
  default themes in 1.113 but not this rename.
- Any of this on Linux or Windows, or on a build older than 1.150.0. The
  Windows 11 test VM had 1.146.0 at r1.1.2.
- Markdown link validation, link updates on move, URL paste, `revealIfOpen`,
  and pinned tabs on a separate row were not exercised on screen.

## r1.1.2 — 2026-11-22

Verified on a Windows 11 test VM: Windows 11 24H2 (build 26100.9974), with
Visual Studio Code **1.146.0** (commit `69047191`) installed machine-wide
through WinGet (`Microsoft.VisualStudioCode`). The guide's reference build
stays 1.140.0; 1.146.0 was the current release when checked.

### Changed

- Front matter: `Reference build` records that the settings keys and extension
  IDs were re-checked on 1.146.0; version r1.1.2. No content corrections were
  needed.

### Verified unchanged

- **Setting keys.** Every setting key in the guide's JSON examples and in the
  annotated `settings.json` (about 150 keys) was checked against VS Code
  1.146.0:
  - Most appear verbatim in VS Code's workbench code, or in the
    `contributes.configuration` of a bundled or installed extension. [R1]
  - The nine `editor.*` keys that don't appear verbatim (for example
    `editor.cursorSurroundingLines`, `editor.linkedEditing`,
    `editor.smoothScrolling`) are registered under their bare option names,
    and VS Code adds the `editor.` prefix at runtime. [R1]
  - The other unmatched strings are not settings (file names, domains, git's
    `safe.directory`).
- **Extension IDs.** All 24 extension IDs the guide names install from the
  Marketplace with `code --install-extension`: the 21 in §13 plus
  `emilast.logfilehighlighter`, `johnpapa.vscode-peacock`, and
  `mhutchie.git-graph`. [R2]
- **Policies (§12).** The policy names `UpdateMode`, `TelemetryLevel`,
  `EnableFeedback`, `AllowedExtensions`, `ExtensionsAutoUpdate`,
  `ExtensionsAutoUpdateDelay`, `ChatAgentMode`, and `ChatMCP` exist in 1.146.0.
  No policy covers `chat.disableAIFeatures`. The ADMX/ADML templates ship in a
  `policies` folder of the installation. [R3]
- **JSON.** The annotated `settings.json` parses as JSONC.

### Not verified

- Visual and interactive behavior: font rendering, ligatures, the window title
  and color tips, Remote - SSH connections to a host.
- Linux-only paths (`/etc/vscode/policy.json`, `~/.config/Code/User`): the test
  machine was Windows.

## r1.1.1 — 2026-11-22

Committed with the annotated `settings.json` (`efd95c8`). It replaced r1.0.2;
an intermediate r1.1.0 was never committed. Later the same day the guide was
moved to `microsoft/vscode/` and the revision suffix was dropped from the
filename (`51b0f07`, `9299222`).

## r1.0.2 — 2026-10-05

Added §18, Power-user settings (`c73d70e`).

## r1.0.1 — 2026-10-05

Multi-agent review fixes (`a74af85`), the TOC expanded to linked subsections
(`09b7892`), and a clarification that JetBrains Mono ligatures live in `calt`
(`46356a8`).

## r1.0.0 — 2026-10-05

First version (`f47c261`).

## References

- **[R1] VS Code 1.146.0 sources.** String search of
  `resources\app\out\**\*.js` (including `workbench.desktop.main.js`) and of
  every bundled extension's `package.json` under
  `C:\Program Files\Microsoft VS Code\`, and of each installed extension's
  `package.json` under `%USERPROFILE%\.vscode\extensions\`. Settings reference:
  <https://code.visualstudio.com/docs/reference/default-settings>
- **[R2] Extension install.**
  `"C:\Program Files\Microsoft VS Code\bin\code.cmd" --install-extension <id>`
  for each ID, on the VM. Marketplace: <https://marketplace.visualstudio.com/vscode>
- **[R3] Policy names.** The `policy:{name:"…"}` registrations in
  `workbench.desktop.main.js` (59 names in 1.146.0), and the `policies` folder
  in the installation. <https://code.visualstudio.com/docs/setup/enterprise>
- **[R4] VS Code 1.150.0 sources (macOS).** String search of
  `/Applications/Visual Studio Code.app/Contents/Resources/app/out/vs/workbench/workbench.desktop.main.js`
  and `workbench.desktop.main.css`, and of the bundled extensions'
  `package.json` files. Theme files: `extensions/theme-defaults/themes/`.
