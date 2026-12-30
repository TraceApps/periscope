# Install

Periscope's releases are on its
[releases page](https://github.com/TraceApps/periscope/releases). Each
release has the same set of files:

| File | For |
| --- | --- |
| `Periscope-<version>.apk` | Android phones, tablets and foldables (Android 8 or later) |
| `Periscope-x86_64.AppImage` | Linux on most PCs |
| `Periscope-aarch64.AppImage` | Linux on ARM (Raspberry Pi 4 and 5, ARM laptops) |
| `Periscope-Setup-x64.exe` | Windows 10 and 11: an installer with a Start menu entry |
| `Periscope-windows-x64.zip` | Windows 10 and 11: a portable folder, no installer |
| `periscope-agent-linux-x86_64`, `periscope-agent-linux-aarch64` | [Periscope Agent](agent.md) on its own, for a Linux computer without the app (Debian 12 or later) |
| `periscope-agent-windows-x64.exe` | [Periscope Agent](agent.md) on its own, for a Windows 10 or 11 computer |
| `SHA256SUMS.txt` | Every file's checksum (see [Checking a download](#checking-a-download)) |

Your Periscope Server hands out the agent for Linux and Windows itself
(**Add > Add Computer**), so the agent files here are only for installing it by
hand.

## Android

1. Download the APK on the phone and open it.
2. Allow installing from your browser or file manager when Android asks.
3. Open Periscope.

## Linux

The AppImage runs on its own, with nothing else to install, on any Linux with
glibc 2.39 or later: Ubuntu 24.04, Debian 13, Fedora 40, Raspberry Pi OS
based on Debian 13, and newer. On older systems (Debian 12, Ubuntu 22.04) it
doesn't start; the browser is the way in there (see [In a Browser](browser.md)).

```bash
chmod +x Periscope-x86_64.AppImage
./Periscope-x86_64.AppImage
```

Keep the AppImage where you'd like it to live (for example `~/Applications`):
Periscope updates it in place.

## Windows

Run `Periscope-Setup-x64.exe`. It installs for your account only (in
`%LOCALAPPDATA%\Programs\Periscope`), so it doesn't ask for administrator
rights, and adds Periscope to the Start menu.
Prefer no installer? Unzip `Periscope-windows-x64.zip` anywhere and run
`periscope.exe` from the `Periscope` folder.

Either way, Periscope [updates itself](updates.md).

Periscope's Windows files aren't code-signed yet, so Windows doesn't know
them the first time:
your browser may say the file **isn't commonly downloaded** (in Edge, open
the download's **...** menu, then **Keep** and **Keep anyway**), and
Windows may show **Windows protected your PC** when it opens (**More
info**, then **Run anyway**). See
[Windows and antivirus warnings](troubleshooting.md#windows-and-antivirus-warnings).

## Code signing policy

Periscope has applied for free code signing for its Windows files, provided
by [SignPath.io](https://about.signpath.io/), with a certificate by
[SignPath Foundation](https://signpath.org/). They aren't signed until it's
accepted. The [Code Signing Policy](code-signing.md) says what will be signed
and who approves it.

## Checking a download

Each release lists every file's SHA-256 checksum in
`SHA256SUMS.txt`, beside the files. Before running one, you can check it's
exactly the file that was released:

```bash
# Linux: in the folder with the downloads and SHA256SUMS.txt
sha256sum --ignore-missing -c SHA256SUMS.txt
```

```powershell
# Windows: compare what this prints with the file's line in SHA256SUMS.txt
Get-FileHash .\Periscope-Setup-x64.exe
```

For an APK, check it on a computer before copying it to the phone.
