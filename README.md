# Summit

A Home Screen "stack" tweak in the spirit of Apex / Zenith / Pinnacle, for iOS 15–16 jailbroken
with **roothide** (written for an iPhone 14 Pro Max on iOS 16.5).

Each app icon can hold up to eight child apps, placed all around it. A small bar above an icon shows
that it has a stack.

| Action | Result |
| --- | --- |
| Long swipe up on an icon that has a stack | Children fan out around it; the Home Screen blurs and fades |
| Short swipe up on an icon | Left to other tweaks that use it, such as AppData |
| Tap a child / the parent | Launches that app |
| Tap anywhere else, or go Home | Closes the stack |
| Long-press icon → **Create Stack** / **Edit Stack** | Opens the stack editor |
| Long swipe up on an icon in jiggle mode | Opens the stack editor |
| In the editor: tap **+** | Pick an app (searchable list) |
| In the editor: tap an app | Removes it from the stack |

Settings → **Summit**: enable/disable, stack indicator, long swipe distance, blur, staggered animation,
app names, notification badges, haptics, fade amount, fade duration, icon move duration, spring damping,
spring initial velocity, reset all stacks, respring.

## Files

- `Tweak.x` – SpringBoard hooks (swipe gesture, stack indicator, long-press quick action)
- `SMTLongSwipeRecognizer.m` – tells a long swipe up from a short one
- `SMTStackOverlay.m` – the fan-out overlay and editor
- `SMTAppPicker.m` – app chooser
- `SMTSpringBoard.m` – icons, names, badges and launching, through SpringBoard's private classes
- `SMTStore.m` – settings and stacks (`com.adarsh.summit` preferences domain)
- `summitprefs/` – Settings pane

## Building on GitHub (no local setup)

Every push runs `.github/workflows/build.yml` on GitHub-hosted Macs; the `.deb` is attached to the run
under **Artifacts**. It must be built with Xcode's clang: the Linux iOS toolchain (clang 11) only emits
the old arm64e ABI, which iOS 14+ refuses to load into SpringBoard on A12+ devices.

## Building on Windows (via WSL)

> Note: with the default Linux toolchain (clang 11) the arm64e slice gets the old ABI and will not
> load on an iPhone XS or newer running iOS 14+. Prefer the GitHub (macOS) build.

roothide packages need the **roothide fork of Theos**, which runs on Linux/macOS. On Windows use WSL:

1. In PowerShell (admin): `wsl --install -d Ubuntu`, reboot, open Ubuntu.
2. Install roothide Theos:
   ```bash
   bash -c "$(curl -fsSL https://raw.githubusercontent.com/roothide/theos/master/bin/install-theos)"
   ```
   This installs Theos to `~/theos`, the iOS toolchain and SDKs. Make sure `THEOS` is exported
   (`echo 'export THEOS=~/theos' >> ~/.bashrc`).
3. Copy this folder into WSL (e.g. `cp -r /mnt/c/path/to/Summit ~/Summit`) and build:
   ```bash
   cd ~/Summit && make clean package FINALPACKAGE=1
   ```
4. The `.deb` (architecture `iphoneos-arm64e`) lands in `packages/`.

## Installing

- Copy the `.deb` to the phone (AirDrop / Files) and open it with Sileo or Zebra from the
  roothide Bootstrap, **or**
- over SSH: `make do THEOS_DEVICE_IP=<phone-ip>` (needs OpenSSH installed from the Bootstrap).

SpringBoard tweak injection is on by default in roothide Bootstrap; respring after installing.

## Notes

- `TARGET` is pinned to the iOS 16.5 SDK from theos/sdks; newer Xcode SDKs lack the private frameworks the Settings pane links against.
- The private APIs used are listed in `Headers.h`. Calls that may not exist on another iOS version are
  checked with `respondsToSelector:` first and have a fallback.
- Change `com.adarsh.summit` everywhere if you want a different package ID.
