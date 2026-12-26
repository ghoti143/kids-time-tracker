# Kids Time Tracker

A small macOS menu-bar style background app (no Dock icon) that tracks and limits daily computer time for kids on a shared account. Admin settings are protected by a PIN.

## Requirements

- macOS 12 (Monterey) or newer (Intel and Apple Silicon; the build is a universal binary)
- To build: Xcode Command Line Tools (`xcode-select --install`). Full Xcode is not needed.

## Easiest install: the .pkg installer (any Mac, Intel or Apple Silicon)

1. Log in as the **kids' shared account**.
2. Download `KidsTimeTracker-<version>.pkg` from the [GitHub Releases](https://github.com/ghoti143/kids-time-tracker/releases) page.
3. Double-click it. It isn't signed by Apple, so macOS will refuse the first time:
   open **System Settings > Privacy & Security** (macOS 12: **System Preferences > Security & Privacy > General**), click **Open Anyway** next to the
   Kids Time Tracker message, then confirm.
4. Follow the installer and enter an administrator name and password when asked.
   The app goes in `/Applications` and is set to start at login **for the user logged in right now**.
5. Click **Grown-ups** on the picker screen to create the PIN and add the kids.

To build the installer yourself: `./make-pkg.sh` produces `dist/KidsTimeTracker-<version>.pkg`.

## Build

```
./build.sh
```

Produces `build/Kids Time Tracker.app` and `dist/KidsTimeTracker.zip` (app + install/uninstall/reset scripts + this README).

## Install on this Mac

Log in as the kids' shared account, then from the repo root:

```
./install.sh
```

This copies the app to `/Applications` (or `~/Applications` if that is not writable), registers a LaunchAgent so it starts at every login, and starts it now. Re-running upgrades in place: it rebuilds if the code is newer than the last build, stops the old copy, and keeps your PIN, kids and limits (with a copy in `config.backup.json`).

## Install on the other Mac

1. Copy `dist/KidsTimeTracker.zip` to the other Mac (AirDrop, USB, etc.).
2. Log in as the kids' shared account, unzip, open Terminal in the unzipped folder and run `./install.sh`.

The app is ad-hoc signed, not notarized. `install.sh` removes the quarantine flag; if macOS still complains, right-click the app > Open once.

## First run

Create a PIN, then add the kids (names and daily limits).

## Daily usage

Usage resets at midnight. The timer pauses while the screen is locked or the Mac is asleep.

## Forgot PIN

Run `./reset.sh` (or delete `config.json` manually). This keeps usage data, restarts the app, and on next launch asks for a new PIN; the kids need to be re-added.

## Uninstall

```
./uninstall.sh
```

It asks whether to also delete the saved data.

## Data location

`~/Library/Application Support/KidsTimeTracker/{config.json,usage.json}`

## Limitations

This is a deterrent, not a security boundary. A determined kid in the same account can delete the config or unload the LaunchAgent via Terminal. For stronger control use separate standard (non-admin) accounts or macOS Screen Time.
