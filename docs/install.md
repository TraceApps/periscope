# Install

Periscope's releases are on its
[releases page](https://github.com/thebigjoe1/periscope/releases). Each
release has the same set of files:

| File | For |
| --- | --- |
| `Periscope-<version>.apk` | Android phones, tablets and foldables (Android 8 or later) |
| `Periscope-x86_64.AppImage` | Linux on most PCs |
| `Periscope-aarch64.AppImage` | Linux on ARM (Raspberry Pi 4 and 5, ARM laptops) |
| `Periscope-Setup-x64.exe` | Windows 10 and 11: an installer with a Start menu entry |
| `Periscope-windows-x64.zip` | Windows 10 and 11: a portable folder, no installer |

## Android

1. Download the APK on the phone and open it.
2. Allow installing from your browser or file manager when Android asks.
3. Open Periscope.

## Linux

The AppImage runs on its own, with nothing else to install:

```bash
chmod +x Periscope-x86_64.AppImage
./Periscope-x86_64.AppImage
```

Keep the AppImage where you'd like it to live (for example `~/Applications`):
Periscope updates it in place.

## Windows

Run `Periscope-Setup-x64.exe`. It installs for your account only, so it
doesn't ask for administrator rights, and adds Periscope to the Start menu.
Prefer no installer? Unzip `Periscope-windows-x64.zip` anywhere and run
`periscope.exe` from the `Periscope` folder.

Either way, Periscope [updates itself](updates.md).
