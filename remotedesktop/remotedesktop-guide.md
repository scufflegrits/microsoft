# RDP File Guide

It is a practical reference, not a guarantee that every setting is supported
by every client, gateway, or server. Test changes with a non-production
connection first. Remote Desktop Services (RDS), Remote PC connections, the
Windows inbox Remote Desktop Connection client (`mstsc.exe`), and the
Microsoft Remote Desktop clients do not all implement the same settings.

## Table Of Contents

- [File Format And Safety](#file-format-and-safety)
  - [Security Prompts When Opening RDP Files](#security-prompts-when-opening-rdp-files)
- [Baseline RDP Profile](#baseline-rdp-profile)
- [Additional Connection And Authentication Settings](#additional-connection-and-authentication-settings)
- [Additional Gateway Settings](#additional-gateway-settings)
- [Additional Device Redirection Settings](#additional-device-redirection-settings)
- [Useful Default Values](#useful-default-values)
- [Additional Display Settings](#additional-display-settings)
  - [Use Two Of Three Local Monitors](#use-two-of-three-local-monitors)
- [Performance And Visual Settings](#performance-and-visual-settings)
- [RemoteApp Settings](#remoteapp-settings)
- [Compatibility Matrix](#compatibility-matrix)
  - [Connection And Authentication](#connection-and-authentication)
  - [Gateway, Broker, And Reconnection](#gateway-broker-and-reconnection)
  - [Display, Window, And Input](#display-window-and-input)
  - [Performance And Visual Experience](#performance-and-visual-experience)
  - [Audio And Device Redirection](#audio-and-device-redirection)
  - [RemoteApp](#remoteapp)
- [Command-Line Options](#command-line-options)
- [How To Make A Safe Change](#how-to-make-a-safe-change)
- [Research Sources](#research-sources)
- [Appendix: Troubleshooting Quick Reference](#appendix-troubleshooting-quick-reference)
- [Appendix: Interactive Double-Jump Configuration](#appendix-interactive-double-jump-configuration)
  - [Configure The First Hop](#configure-the-first-hop)
  - [Configure The Second Hop](#configure-the-second-hop)
  - [Double-Jump Redirection Rules](#double-jump-redirection-rules)

## File Format And Safety

Each nonblank setting follows this format:

```text
setting-name:type:value
```

- `i` is an integer; it usually represents a Boolean (`0` or `1`) or an
  enumerated value.
- `s` is a string.
- `b` is binary data. Legacy profiles can use it for certificate hashes or
  other encoded binary values; do not edit such values by hand unless their
  format is known.
- RDP files have no portable comment syntax. Keep explanations in a companion
  Markdown file rather than adding `#`, `;`, or `//` lines to the profile.
- The baseline `RDP-CONNECTION.rdp` profile is UTF-16LE. Windows Remote Desktop
  accepts the normal `.rdp` encodings; preserve the existing encoding when
  editing it with a Windows-aware editor.
- An RDP file can contain host names, user names, and internal network
  addresses. It should never contain passwords, private keys, or tokens.
- Microsoft is consolidating its modern Remote Desktop clients for Windows,
  macOS, and iOS into Windows App. `mstsc.exe` remains built into Windows and
  is the reference client for many traditional `.rdp`-file settings.

### Security Prompts When Opening RDP Files

Starting with the April 2026 Windows security update, Remote Desktop Connection
(`mstsc.exe`) shows a security dialog each time an `.rdp` file is opened, before
any connection is made:

- The dialog shows the remote computer address and a check box for each local
  resource the file requests. Every requested redirection is off until the user
  selects it, even when the profile enables it.
- An unsigned file shows `Unknown remote connection` and an unknown publisher.
  A signed file shows the publisher name. A signature identifies the signer; it
  does not guarantee that the file is safe.
- Files signed by a trusted publisher can behave differently, depending on
  organizational policy.
- Do not open an unexpected `.rdp` file. Check the remote computer address and
  select only the redirections that are needed.

## Baseline RDP Profile

The following lists every setting in `RDP-CONNECTION.rdp`, annotated one
setting at a time. Connection-specific values are redacted here so this guide
can be shared safely; use the `.rdp` file itself for the active values.

| RDP setting | What it does |
| --- | --- |
| `screen mode id:i:2` | Opens the connection full screen (`1` is windowed; `2` is full screen). When `use multimon:i:1` is enabled, the client opens full screen across the selected monitors even if this setting is `1`. |
| `use multimon:i:1` | Enables multi-monitor mode. |
| `desktopwidth:i:1920` | Requests a 1920-pixel-wide session when a fixed session size applies. |
| `desktopheight:i:1080` | Requests a 1080-pixel-high session when a fixed session size applies. |
| `session bpp:i:32` | Uses 32-bit color. |
| `winposstr:s:0,1,-1638,120,-710,1032` | Records the last client window placement for windowed sessions. |
| `compression:i:1` | Enables RDP data compression. |
| `keyboardhook:i:2` | Sends Windows key combinations to the remote session only in full-screen desktop mode. Values are `0` (local), `1` (focused desktop), `2` (full-screen desktop), and `3` (focused RemoteApp; Windows clients). |
| `audiocapturemode:i:0` | Does not redirect the local microphone. |
| `videoplaybackmode:i:1` | Enables optimized video playback behavior. |
| `connection type:i:7` | Uses the LAN performance profile. |
| `networkautodetect:i:1` | Automatically detects network characteristics. |
| `bandwidthautodetect:i:1` | Automatically estimates available bandwidth. |
| `displayconnectionbar:i:1` | Shows the full-screen connection bar. |
| `enableworkspacereconnect:i:0` | Disables reconnecting through an RD Workspace feed. |
| `disable wallpaper:i:0` | Allows the remote wallpaper. |
| `allow font smoothing:i:0` | Does not request remote font smoothing. |
| `allow desktop composition:i:0` | Does not request desktop-composition effects. |
| `disable full window drag:i:1` | Disables full-window redraw while dragging to save bandwidth. |
| `disable menu anims:i:1` | Disables menu animations to save bandwidth. |
| `disable themes:i:0` | Allows remote visual themes. |
| `disable cursor setting:i:0` | Allows normal remote cursor behavior. |
| `bitmapcachepersistenable:i:1` | Persists bitmap cache data locally to improve later rendering. |
| `full address:s:<internal-host>` | Names the target remote computer. |
| `audiomode:i:0` | Plays remote audio on the local computer. |
| `redirectprinters:i:1` | Makes local printers available remotely. |
| `redirectcomports:i:0` | Does not redirect local serial/COM ports. |
| `redirectsmartcards:i:1` | Makes local smart cards available remotely. |
| `redirectwebauthn:i:1` | Redirects WebAuthn requests to supported local authenticators. |
| `redirectclipboard:i:1` | Shares the clipboard between the local and remote computers. |
| `redirectposdevices:i:0` | Does not redirect point-of-service devices. |
| `autoreconnection enabled:i:1` | Attempts to reconnect automatically after an interruption. |
| `authentication level:i:2` | Warns on server-authentication failure and lets the user decide whether to continue. |
| `prompt for credentials:i:0` | Does not unconditionally prompt for remote-computer credentials. |
| `negotiate security layer:i:1` | Negotiates the security layer with the server. |
| `remoteapplicationmode:i:0` | Starts a full desktop rather than a RemoteApp. |
| `alternate shell:s:` | Leaves the alternate shell unspecified, so the normal server shell starts. |
| `shell working directory:s:` | Leaves the alternate-shell working directory unspecified. |
| `gatewayhostname:s:<rd-gateway.example>` | Names the RD Gateway through which the client connects. |
| `gatewayusagemethod:i:1` | Uses the gateway configuration in the profile. |
| `gatewaycredentialssource:i:4` | Selects the profile's gateway-credential handling mode; exact behavior can be constrained by client policy. |
| `gatewayprofileusagemethod:i:1` | Uses gateway settings embedded in this profile. |
| `promptcredentialonce:i:1` | Reuses a single prompt for gateway and remote credentials when permitted. |
| `gatewaybrokeringtype:i:0` | Does not enable gateway connection brokering. |
| `use redirection server name:i:0` | Does not substitute a redirected server name. |
| `rdgiskdcproxy:i:0` | Does not use the gateway as a KDC proxy. |
| `kdcproxyname:s:` | Does not specify a KDC proxy server. |
| `enablerdsaadauth:i:0` | Does not use Microsoft Entra ID RDP authentication. |
| `redirectlocation:i:0` | Does not redirect local device location. |
| `username:s:DOMAIN\<user>` | Prefills the domain-qualified sign-in name. |
| `selectedmonitors:s:4,5` | Uses local monitor IDs `4` and `5`; selected monitors must be contiguous, and the first listed ID (`4`) becomes the primary display in the remote session. |

`RDP-SingleMonitor.rdp` retains these settings and changes
`selectedmonitors:s:4` to use one display.

## Additional Connection And Authentication Settings

| Setting and useful values | Purpose |
| --- | --- |
| `domain:s:DOMAIN` | Supplies the Active Directory domain separately from `username`. |
| `server port:i:3389` | Overrides the target RDP port. |
| `enablecredsspsupport:i:0\|1` | Disables or enables CredSSP when the operating system supports it. The normal secure choice is `1`. |
| `disableconnectionsharing:i:0\|1` | `0` reconnects to an existing disconnected session; `1` starts a new one. |
| `loadbalanceinfo:s:<cookie>` | Supplies a load-balancing cookie, normally generated by an RD Connection Broker. |
| `autoreconnect max retries:i:<count>` | Limits automatic reconnection attempts. |
| `public mode:i:0\|1` | Enables public-mode behavior, which avoids persistent local artifacts such as bitmap cache and credentials. |
| `prompt for credentials on client:i:0\|1` | Controls whether the client prompts before connecting, where supported. |
| `administrative session:i:0\|1` | Requests an administrative session (`/admin` equivalent) when the server permits it. |

## Additional Gateway Settings

| Setting and useful values | Purpose |
| --- | --- |
| `gatewayhostname:s:<host>` | RD Gateway DNS name. |
| `gatewayusagemethod:i:0\|1\|2\|3\|4` | Selects whether and when the client uses the RD Gateway. Values are client/version dependent; use the gateway UI when unsure. |
| `gatewayprofileusagemethod:i:0\|1` | Chooses client-default or profile-supplied gateway settings. |
| `gatewaycredentialssource:i:<mode>` | Chooses the gateway credential source. Organizational policy may override it. |
| `gatewaybrokeringtype:i:<mode>` | Configures gateway brokering where supported. |
| `rdgiskdcproxy:i:0\|1` and `kdcproxyname:s:<host>` | Enable and name a KDC proxy for Kerberos-related scenarios. |

## Additional Device Redirection Settings

Redirection expands the remote session's access to local resources. Enable only
what the workload needs.

On Windows systems with the April 2026 security update or later, a redirection
enabled in an `.rdp` file must also be selected in the dialog shown when the file
is opened. See
[Security Prompts When Opening RDP Files](#security-prompts-when-opening-rdp-files).

| Setting and useful values | Purpose |
| --- | --- |
| `drivestoredirect:s:*` | Redirects all local drives. Use a semicolon-separated, trailing-backslash drive list such as `C:\;E:\;` to limit it. `DynamicDrives` also redirects drives connected after the session starts. |
| `devicestoredirect:s:*` | Redirects Media Transfer Protocol (MTP) and Picture Transfer Protocol (PTP) peripherals, such as phones and digital cameras. The default is `*`; `DynamicDevices` includes compatible devices connected after the session starts. |
| `usbdevicestoredirect:s:*` | Redirects USB devices not already handled by high-level redirection. It can also target a setup-class GUID or USB instance ID. |
| `camerastoredirect:s:*` | Redirects available cameras. Use a semicolon-separated list to constrain cameras, or prefix an interface path with `-` to exclude that camera. |
| `redirected video capture encoding quality:i:0\|1\|2` | Selects high compression, medium compression, or higher visual quality for redirected video capture. |
| `encode redirected video capture:i:0\|1` | Controls video encoding for redirected camera capture. |
| `redirectclipboard:i:0\|1` | Disables or enables clipboard sharing. |
| `redirectprinters:i:0\|1` | Disables or enables local printer redirection. |
| `redirectcomports:i:0\|1` | Disables or enables serial/COM-port redirection. |
| `redirectsmartcards:i:0\|1` | Disables or enables smart-card redirection. |
| `redirectwebauthn:i:0\|1` | Disables or enables local WebAuthn authenticator use. |
| `redirectlocation:i:0\|1` | Uses the remote computer's or local device's location in the remote session. |
| `redirectposdevices:i:0\|1` | Disables or enables point-of-service-device redirection. |
| `audiomode:i:0\|1\|2` | Plays sound locally, remotely, or disables audio, depending on client support. |
| `audiocapturemode:i:0\|1` | Disables or enables microphone redirection. |

## Useful Default Values

Defaults vary by client and by server policy. For the currently documented
Direct Stream settings, these values help identify where a profile overrides
the usual baseline:

| Setting | Documented default | Operational implication |
| --- | --- | --- |
| `redirectclipboard` | `0` | Clipboard sharing is off unless enabled. |
| `redirectprinters` | `0` | Local printers are not redirected unless enabled. |
| `redirectsmartcards` | `1` | Smart-card redirection is on unless disabled. |
| `redirectwebauthn` | `1` | WebAuthn redirection is on unless disabled. |
| `audiocapturemode` | `0` | Microphone redirection is off unless enabled. |
| `redirectlocation` | `0` | The remote session uses the remote computer's location. |
| `networkautodetect` | `1` | Network characteristics are detected automatically. |
| `bandwidthautodetect` | `1` | Available bandwidth is estimated automatically. |

## Additional Display Settings

| Setting and useful values | Purpose |
| --- | --- |
| `desktop size id:i:0` through `4` | Selects a legacy preset: `640x480`, `800x600`, `1024x768`, `1280x1024`, or `1600x1200`. Explicit width and height override it. |
| `desktopwidth:i:200` through `8192` | Sets the fixed remote-session width in pixels. |
| `desktopheight:i:200` through `8192` | Sets the fixed remote-session height in pixels. |
| `dynamic resolution:i:0\|1` | Keeps a fixed resolution or updates session resolution as the client window changes size. |
| `desktopscalefactor:i:100\|125\|150\|175\|200\|250\|300\|400\|500` | Requests session content scaling. Microsoft documents this setting as deprecated. |
| `smart sizing:i:0\|1` | Scales a fixed-size remote desktop to fit the local window; this differs from dynamic resolution. |
| `use multimon:i:0\|1` | Disables or enables multiple displays. |
| `selectedmonitors:s:4,5` | Selects a comma-separated, contiguous set of local monitor IDs. The first ID is the remote session's primary display. Run `mstsc.exe /l` to list IDs. |
| `maximizetocurrentdisplays:i:0\|1` | When multi-monitor mode is enabled, uses initial displays or dynamically uses displays spanned when maximizing. Support is limited to newer Windows clients. |
| `singlemoninwindowedmode:i:0\|1` | Changes a multi-display session to one display when leaving full screen. Support is limited to newer Windows clients. |
| `span monitors:i:0\|1` | Uses a single large desktop spanning monitors. Prefer `use multimon` for normal multi-monitor use. |
| `displayconnectionbar:i:0\|1` | Hides or shows the full-screen connection bar. |

### Use Two Of Three Local Monitors

To use two of three local displays with the Windows Remote Desktop Connection
client, configure a saved `.rdp` file as follows:

1. Open Command Prompt and run:

   ```text
   mstsc.exe /l
   ```

2. Identify the IDs for the two displays to use. IDs are machine-specific and
   can be non-sequential.
3. Confirm the selected displays are physically contiguous in the Windows
   display layout. Remote Desktop requires selected monitors to be adjacent.
4. Set multi-monitor mode and list the chosen monitor IDs:

   ```text
   use multimon:i:1
   selectedmonitors:s:<first-id>,<second-id>
   ```

   For example, to use monitors `4` and `5`:

   ```text
   selectedmonitors:s:4,5
   ```

   The first listed ID becomes the primary display in the remote session.

## Performance And Visual Settings

| Setting and useful values | Purpose |
| --- | --- |
| `connection type:i:1` through `7` | Selects a connection-speed profile; `7` is LAN. Automatic detection is preferable on changing networks. |
| `networkautodetect:i:0\|1` | Disables or enables automatic network detection. |
| `bandwidthautodetect:i:0\|1` | Disables or enables bandwidth estimation. |
| `compression:i:0\|1` | Disables or enables RDP compression. |
| `session bpp:i:8\|15\|16\|24\|32` | Requests color depth. `32` gives the best color quality. |
| `bitmapcachepersistenable:i:0\|1` | Disables or enables persistent local bitmap caching. |
| `disable wallpaper:i:0\|1` | Shows or suppresses remote wallpaper. |
| `allow font smoothing:i:0\|1` | Disables or enables font smoothing. |
| `allow desktop composition:i:0\|1` | Disables or enables desktop-composition effects. |
| `disable full window drag:i:0\|1` | Shows or suppresses full contents while windows are dragged. |
| `disable menu anims:i:0\|1` | Shows or suppresses menu animations. |
| `disable themes:i:0\|1` | Disables or enables themes. |
| `disable cursor setting:i:0\|1` | Controls the client cursor setting. |
| `videoplaybackmode:i:0\|1` | Disables or enables optimized video playback behavior. |

## RemoteApp Settings

These settings apply when `remoteapplicationmode:i:1` is used. They are
primarily for Remote Desktop Services-published applications, not a normal
full-desktop session.

| Setting | Purpose |
| --- | --- |
| `remoteapplicationprogram:s:\|\|ProgramAlias` | Identifies the published RemoteApp. |
| `remoteapplicationname:s:App name` | Provides the display name shown by the client. |
| `remoteapplicationcmdline:s:<arguments>` | Provides optional RemoteApp command-line arguments. |
| `remoteapplicationfile:s:<path>` | Opens a specified file in the RemoteApp. Drive redirection must be enabled for a local source file. |
| `remoteapplicationicon:s:<path-to-ico>` | Uses a custom `.ico` file while launching the RemoteApp. |
| `remoteapplicationmode:i:0\|1` | Chooses a full desktop or RemoteApp mode. |
| `remoteapplicationexpandcmdline:i:0\|1` | Expands command-line environment variables locally (`0`) or remotely (`1`). |
| `remoteapplicationexpandworkingdir:i:0\|1` | Expands working-directory environment variables locally (`0`) or remotely (`1`). |
| `alternate shell:s:<executable>` | Starts an alternate program instead of Explorer; it is also useful for tightly controlled desktop sessions. |
| `shell working directory:s:<path>` | Sets the alternate shell's working directory. |

## Compatibility Matrix

This matrix covers the settings in this guide against the two non-Azure
connection targets documented by Microsoft: a Remote Desktop Services (RDS)
deployment and a direct Remote PC connection. `Yes` means the setting is
applicable to that target; the RDP client and server policy can still disable
or override it. `Client` means the setting is stored or acted on by the RDP
client, so it is not a server-platform capability. `RDS only` identifies
published-resource functionality that does not apply to a direct Remote PC.
`Legacy` means the setting can appear in older RDS gateway configurations but
is not currently documented by Microsoft as a Remote PC capability.

### Connection And Authentication

| Setting | RDS | Remote PC | Notes |
| --- | --- | --- | --- |
| `full address` | Yes | Yes | Connection target. |
| `server port` | Yes | Yes | Target RDP port. |
| `username` | Yes | Yes | Prefilled sign-in name. |
| `domain` | Yes | Yes | Sign-in domain. |
| `authentication level` | Yes | Yes | Client-side server-authentication policy. |
| `negotiate security layer` | Yes | Yes | Security-layer negotiation. |
| `enablecredsspsupport` | Yes | Yes | CredSSP availability also depends on client and server policy. |
| `enablerdsaadauth` | Client | Client | Microsoft Entra authentication behavior, when supported by the client and target. |
| `prompt for credentials` | Client | Client | Client credential-prompt policy. |
| `prompt for credentials on client` | Client | Client | Client credential-prompt policy. |
| `public mode` | Client | Client | Reduces locally persisted client data. |
| `administrative session` | Yes | Yes | Requires server permission; only use for administrative work. |
| `alternate shell` | Yes | Yes | Replaces Explorer with a specified program. |
| `shell working directory` | Yes | Yes | Used with an alternate shell; also supports RDS RemoteApp scenarios. |

### Gateway, Broker, And Reconnection

| Setting | RDS | Remote PC | Notes |
| --- | --- | --- | --- |
| `gatewayhostname` | Yes | Yes | RD Gateway endpoint. |
| `gatewayusagemethod` | Client | Client | Determines whether and how the client uses the gateway. |
| `gatewayprofileusagemethod` | Client | Client | Selects embedded or client gateway settings. |
| `gatewaycredentialssource` | Client | Client | Gateway client credential behavior. |
| `promptcredentialonce` | Client | Client | Gateway/target credential-prompt behavior. |
| `gatewaybrokeringtype` | Yes | Yes | Requires a configured RD Gateway/brokering environment. |
| `rdgiskdcproxy` | Legacy | No | KDC-proxy support is not currently documented for Remote PC connections. |
| `kdcproxyname` | Legacy | No | Can occur in legacy RDS gateway configurations; current Microsoft documentation does not list it for Remote PC connections. |
| `loadbalanceinfo` | Yes | No | Connection Broker load-balancing data. |
| `use redirection server name` | Yes | Yes | Connection-redirection behavior. |
| `disableconnectionsharing` | Yes | No | Controls RDS disconnected-session reuse. |
| `enableworkspacereconnect` | Client | Client | RD Workspace client behavior. |
| `autoreconnection enabled` | Yes | Yes | Client reconnection behavior. |
| `autoreconnect max retries` | Client | Client | Client limit on reconnect attempts. |

### Display, Window, And Input

| Setting | RDS | Remote PC | Notes |
| --- | --- | --- | --- |
| `screen mode id` | Client | Client | Initial windowed or full-screen state. |
| `winposstr` | Client | Client | Stored local window placement. |
| `displayconnectionbar` | Client | Client | Full-screen client UI. |
| `desktop size id` | Yes | Yes | Legacy client display-size preset. |
| `desktopwidth` | Yes | Yes | Requested session width. |
| `desktopheight` | Yes | Yes | Requested session height. |
| `dynamic resolution` | Yes | Yes | Requires a supporting client and host. |
| `smart sizing` | Yes | Yes | Client scales a fixed-size session. |
| `desktopscalefactor` | Yes | Yes | Deprecated; use only where the client supports it. |
| `use multimon` | Yes | Yes | Requires a compatible client and display topology. |
| `selectedmonitors` | Yes | Yes | Requires `use multimon`; support is limited to compatible Windows clients. |
| `span monitors` | Client | Client | Legacy client monitor-spanning mode. |
| `maximizetocurrentdisplays` | Client | Client | Newer Windows-client feature. |
| `singlemoninwindowedmode` | Client | Client | Newer Windows-client feature. |
| `keyboardhook` | Client | Client | Client keyboard-routing behavior. |
| `session bpp` | Client | Client | Requested client color depth. |

### Performance And Visual Experience

| Setting | RDS | Remote PC | Notes |
| --- | --- | --- | --- |
| `connection type` | Client | Client | Client performance profile. |
| `networkautodetect` | Yes | Yes | Client network adaptation. |
| `bandwidthautodetect` | Yes | Yes | Client network adaptation. |
| `compression` | Yes | Yes | RDP compression behavior. |
| `bitmapcachepersistenable` | Client | Client | Local client cache behavior. |
| `videoplaybackmode` | Client | Client | Client video optimization setting. |
| `disable wallpaper` | Client | Client | Client visual setting. |
| `allow font smoothing` | Client | Client | Client request for font smoothing. |
| `allow desktop composition` | Client | Client | Client request for desktop-composition effects. |
| `disable full window drag` | Client | Client | Client visual setting. |
| `disable menu anims` | Client | Client | Client visual setting. |
| `disable themes` | Client | Client | Client visual setting. |
| `disable cursor setting` | Client | Client | Client visual setting. |

### Audio And Device Redirection

| Setting | RDS | Remote PC | Notes |
| --- | --- | --- | --- |
| `audiomode` | Yes | Yes | Remote audio behavior. |
| `audiocapturemode` | Yes | Yes | Requires microphone-redirection support and policy approval. |
| `redirectclipboard` | Yes | Yes | Server policy can block clipboard redirection. |
| `drivestoredirect` | Yes | Yes | Server policy can block drive redirection. |
| `redirectprinters` | Yes | Yes | Server policy can block printer redirection. |
| `redirectcomports` | Yes | Yes | Server policy can block COM-port redirection. |
| `redirectsmartcards` | Yes | Yes | Server policy can block smart-card redirection. |
| `redirectwebauthn` | Yes | Yes | Requires a supporting client, server, and authenticator. |
| `redirectlocation` | Yes | Yes | Requires a supporting client and server. |
| `redirectposdevices` | Yes | Yes | Requires point-of-service redirection support. |
| `devicestoredirect` | Yes | Yes | MTP/PTP peripheral redirection. |
| `usbdevicestoredirect` | Yes | Yes | Requires supported USB redirection and policy approval. |
| `camerastoredirect` | Yes | Yes | Requires camera-redirection support and policy approval. |
| `encode redirected video capture` | Yes | Yes | Camera-redirection encoding behavior. |
| `redirected video capture encoding quality` | Yes | Yes | Camera-redirection quality choice. |

### RemoteApp

| Setting | RDS | Remote PC | Notes |
| --- | --- | --- | --- |
| `remoteapplicationmode` | RDS only | No | Enables a published RemoteApp instead of a desktop. |
| `remoteapplicationprogram` | RDS only | No | Published RemoteApp alias. |
| `remoteapplicationname` | RDS only | No | RemoteApp display name. |
| `remoteapplicationcmdline` | RDS only | No | RemoteApp launch parameter. |
| `remoteapplicationexpandcmdline` | RDS only | No | RemoteApp environment-variable expansion. |
| `remoteapplicationexpandworkingdir` | RDS only | No | RemoteApp working-directory expansion. |
| `remoteapplicationfile` | RDS only | No | File opened by a RemoteApp. |
| `remoteapplicationicon` | RDS only | No | RemoteApp launch icon. |

## Command-Line Options

These `mstsc.exe` options are useful for testing a connection or editing a
profile. Run `mstsc.exe /?` to see the options that the installed version supports.

| Option | Purpose |
| --- | --- |
| `mstsc.exe <file.rdp>` | Connects by using the specified profile. |
| `/edit <file.rdp>` | Opens the specified profile for editing. |
| `/v:<server>[:<port>]` | Specifies the remote computer and optional port. |
| `/g:<gateway>` | Specifies the RD Gateway. It is read only when `/v` is also specified. |
| `/admin` | Connects to a session for administering the server. |
| `/f` | Starts in full-screen mode. |
| `/w:<width>` and `/h:<height>` | Set the window width and height. |
| `/multimon` | Matches the remote session monitor layout to the local layout. |
| `/span` | Spans one desktop across monitors, which must have the same resolution and be aligned horizontally. |
| `/l` | Lists local monitor IDs for use in `selectedmonitors`. |
| `/public` | Runs in public mode, which does not cache passwords or bitmaps. |
| `/prompt` | Prompts for credentials when connecting. |
| `/restrictedAdmin` | Does not send credentials to the remote PC. It implies `/admin`, and other PCs might not authenticate connections made from the remote PC. |
| `/remoteGuard` | Does not send credentials to the remote PC. It supports onward connections from the remote PC by redirecting requests back to the local device. |

For example, to test a host through a gateway without a saved profile:

```text
mstsc.exe /v:<internal-host> /g:<rd-gateway.example>
```

## How To Make A Safe Change

1. Copy the working profile to a differently named `.rdp` file.
2. Change one logically related group of settings.
3. Use `mstsc.exe /l` before editing `selectedmonitors`; monitor IDs are
   machine-specific and may change after hardware or docking changes.
4. Test authentication, gateway access, display behavior, and required device
   redirection.
5. Keep the original profile unchanged until the new profile is verified.

## Research Sources

- [Microsoft Learn: Supported DS properties](https://learn.microsoft.com/en-us/azure/virtual-desktop/rdp-properties) - official syntax, supported values, defaults, and product applicability. This guide uses only the RDS and Remote PC applicability information from that reference.
- [Microsoft Learn: Connect to Remote Desktop Services in Windows Server](https://learn.microsoft.com/en-us/windows-server/remote/remote-desktop-services/connect-remote-desktop-services) - client availability and feature differences.
- [Microsoft Learn: Use the Remote Desktop client to connect to Azure Virtual Desktop](https://learn.microsoft.com/en-us/previous-versions/remote-desktop-client/connect-windows-cloud-services) - Windows client requirements and behavior.
- [Microsoft Learn: Connect to Remote Desktop Services and remote PCs on macOS](https://learn.microsoft.com/en-us/previous-versions/remote-desktop-client/remote-desktop-macos) - macOS client support, including RDP-file import and export.
- [Microsoft Learn: Understanding security warnings when opening Remote Desktop (RDP) files](https://learn.microsoft.com/en-us/windows-server/remote/remote-desktop-services/remotepc/understanding-security-warnings) - security dialog, publisher verification, and redirection risks.
- [Microsoft Learn: mstsc](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/mstsc) - `mstsc.exe` command-line syntax and options.

The Microsoft reference evolves with its products. Check the source documentation
and the target client version before relying on a setting that is not already
present in the working profile.

## Appendix: Troubleshooting Quick Reference

Check server, gateway, and organizational policy alongside the profile: a
correct `.rdp` setting can still be blocked or overridden by those systems.

| Symptom | Check these settings | First checks |
| --- | --- | --- |
| Black screen, wrong display, or session opens on the wrong monitor | `use multimon`, `selectedmonitors`, `screen mode id`, `desktopwidth`, `desktopheight`, `dynamic resolution` | Run `mstsc.exe /l`, verify the selected monitor IDs are contiguous, and confirm the first ID is the intended primary remote display. |
| Cannot connect or connection reaches the wrong host | `full address`, `server port`, `gatewayhostname`, `gatewayusagemethod` | Confirm the target name/address, port, and gateway with the connection owner. |
| Repeated credential prompts or gateway sign-in loop | `username`, `domain`, `prompt for credentials`, `gatewaycredentialssource`, `promptcredentialonce`, `gatewayprofileusagemethod` | Remove stale saved credentials only through the approved credential-management process; then confirm the expected gateway and target identities. |
| Smart card or security key is unavailable | `redirectsmartcards`, `redirectwebauthn`, `enablecredsspsupport` | Confirm the redirection was selected in the security dialog when the `.rdp` file was opened, the device works locally, and gateway/server policy permits the required redirection. |
| Clipboard does not work | `redirectclipboard` | Set it to `1`, reconnect, confirm the clipboard was selected in the security dialog when the `.rdp` file was opened, and check server policy if clipboard sharing remains unavailable. |
| Local drive, printer, camera, microphone, or USB device is unavailable | `drivestoredirect`, `redirectprinters`, `camerastoredirect`, `audiocapturemode`, `usbdevicestoredirect` | Confirm the specific device is selected by the setting, the redirection was selected in the security dialog when the `.rdp` file was opened, and its redirection type is allowed by policy. |
| Remote sound or microphone does not work | `audiomode`, `audiocapturemode` | Verify local audio permissions and reconnect after changing audio redirection. For the microphone, confirm it was selected in the security dialog when the `.rdp` file was opened. |
| Session is slow, blurry, or has poor video quality | `networkautodetect`, `bandwidthautodetect`, `connection type`, `compression`, `session bpp`, `videoplaybackmode` | Prefer automatic detection; temporarily reduce visual effects or color depth to isolate a bandwidth issue. |
| Session does not reconnect after a network interruption | `autoreconnection enabled`, `autoreconnect max retries`, `disableconnectionsharing` | Verify the network is restored and confirm that the RDS session-reconnection policy permits reconnecting. |
| Published application opens as a full desktop, or does not launch | `remoteapplicationmode`, `remoteapplicationprogram`, `remoteapplicationcmdline`, `remoteapplicationfile` | Confirm that the target is an RDS-published RemoteApp and that the published alias and optional arguments are correct. |

## Appendix: Interactive Double-Jump Configuration

An RD Gateway is not an interactive double jump. It tunnels one RDP connection
from the client to the target. An interactive double jump instead has two
separate remote desktop sessions:

```text
Local computer -> Jump host (first RDP session) -> Final target (second RDP session)
```

One `.rdp` file cannot create both sessions automatically. Configure one
profile for the jump host, then open a second RDP profile or Remote Desktop
Connection client from within that jump-host session.

### Configure The First Hop

Create a profile such as `JUMP-HOST.rdp` on the local computer.

| Setting | First-hop value | Purpose |
| --- | --- | --- |
| `full address:s:<jump-host>` | Name or address of the jump host. | The first RDP session terminates on this host. |
| `username:s:DOMAIN\<jump-user>` | The account authorized to sign in to the jump host. | This account can differ from the final-target account. |
| `gatewayhostname:s:<rd-gateway>` | Include only when the jump host requires an RD Gateway. | The gateway protects the first network leg; it is not the jump host. |
| `authentication level:i:1` | Recommended. | Refuses the connection if jump-host server authentication fails. |
| `enablecredsspsupport:i:1` | Recommended. | Uses CredSSP when supported by the client and jump host. |
| `redirectclipboard:i:0` | Recommended default. | Prevents clipboard transfer into the jump host unless it is required. |
| `redirectprinters:i:0` | Recommended default. | Prevents local printer exposure on the jump host unless it is required. |
| `redirectsmartcards:i:0` and `redirectwebauthn:i:0` | Recommended default; enable only if the jump-host sign-in requires them. | Limits authentication-device exposure to the jump host. |
| `audiocapturemode:i:0` and `audiomode:i:2` | Recommended default. | Prevents microphone and audio redirection when they are not required. |
| `use multimon:i:0` | Optional simplification. | Keeps the jump-host session on one display; enable it only when the jump-host workflow needs multiple displays. |

Connect to the first-hop profile and verify that the session is on the jump
host before continuing.

### Configure The Second Hop

From inside the jump-host session, open `mstsc.exe` or a second `.rdp` file
whose target is the final computer.

| Setting | Second-hop value | Purpose |
| --- | --- | --- |
| `full address:s:<final-target>` | Name or address of the final target. | The second RDP session terminates on this host. |
| `username:s:DOMAIN\<target-user>` | The account authorized for the final target. | Use the target's required identity and domain. |
| `gatewayhostname:s:<rd-gateway>` | Include only if the final target requires its own RD Gateway. | Configure this independently from the first hop. |
| `authentication level:i:1` | Recommended. | Refuses the connection if server authentication fails. |
| `enablecredsspsupport:i:1` | Recommended. | Uses CredSSP when supported by the client and host. |
| `redirectclipboard:i:0` | Recommended default. | Keeps data from flowing between jump host and final target unless required. |
| `redirectsmartcards:i:0` and `redirectwebauthn:i:0` | Enable only when required for final-target sign-in. | A local authenticator is not automatically available through both hops. |

Do not put passwords, tokens, or private keys in either profile. Enter
credentials through the approved sign-in flow and follow the organization's
credential-management policy.

### Double-Jump Redirection Rules

- Redirection is configured separately for each session. Enabling a resource
  on the first hop does not guarantee that it is available on the second.
- A local device must be supported and permitted at every relevant hop before
  it can be used in the final session.
- Clipboard, printer, drive, smart-card, WebAuthn, and USB redirection can
  materially increase data-exposure risk. Keep them disabled unless the
  workflow requires them.
- For nested-session keyboard shortcuts, use full-screen mode on both hops with
  `keyboardhook:i:2`. With the inner session active, this normally routes
  Windows key combinations to the innermost session; use `keyboardhook:i:1`
  when in-focus desktop behavior is preferred.
- Use distinct, clearly named first-hop and second-hop profiles to avoid
  connecting to the wrong system.
