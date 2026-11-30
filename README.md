# iphone-to-pc-backup
helper tool to get iphone photos and videos onto your PC

A small Windows app (plus three PowerShell scripts) that copies **every photo and video** from an iPhone to a PC over USB, **checks that each file arrived intact**, and keeps a **second copy on an external drive**. It only ever copies. Nothing is deleted from the phone or the PC.

### [⬇ Download iPhoneBackupSetup.exe](https://github.com/plo-sweetP/iphone-to-pc-backup/releases/latest/download/iPhoneBackupSetup.exe)

Double-click it to install (no admin password needed). [All releases](https://github.com/plo-sweetP/iphone-to-pc-backup/releases)

![The iPhone Backup app](docs/screenshot.png)

```
iPhone  --Step 1-->  PC backup folder  --Step 3-->  External drive folder
                     (Step 2 checks it)
```

## Why

Dragging the iPhone's DCIM folders in File Explorer is unreliable: the phone often shows Windows an incomplete list, big videos stall, and copies can stop partway, leaving empty files or files under the wrong names. This tool copies file by file, retries what gets stuck, and then compares every file against the phone by exact size, so you know when it's safe to free up space on the phone.

## Features

- **One window:** status lights for the iPhone, the PC folder and the external drive; buttons for each step or **Run all 3**; a live output console.
- **Progress bars:** the folder being copied (files and GB) and the whole step, with an estimate of the time left.
- **Skips what's already copied**, so repeat runs only copy new photos.
- **Fixes bad copies automatically:** interrupted copies, and files the check finds with the wrong size, are copied again fresh. The old version is moved to `_replaced-old-copies`, never deleted.
- **Checks every file** by name and exact size, and checks that large videos weren't cut off.
- **Second copy:** copies the PC backup to an external drive (with `robocopy`) and checks it too.
- **Preview only** mode shows what would be copied without copying anything.
- **Skip .AAE edit files** (on by default) and **Skip Live Photo motion clips** (off by default). Step 2 leaves out the same files.
- **Keeps going:** if Step 1 is interrupted (a Windows error, the phone disconnecting, or a stall with no progress), it waits, checks the iPhone is back, and retries by itself, up to 10 times, picking up where it left off.
- **Updates itself:** **Check for updates** (and an optional daily check) finds new releases on GitHub; one click downloads, verifies, installs and reopens, keeping your settings. Copies linked to GitHub with git update with `git pull`.

## Screenshots

**All done:** after **Run all 3**, every file is copied, checked against the phone, and backed up to the external drive.

![All three steps finished with PASS](docs/done.png)

**Keeps going after an interruption:** if Step 1 stalls or hits a Windows error, it counts down and retries by itself, picking up where it left off.

![Automatic retry countdown after a stall](docs/keep-going.png)

**Updates itself:** when a new version is on GitHub, the button turns green; one click installs it and reopens the app.

![Update to 1.4.0 button](docs/update.png)

**Reminds you about Apple Devices:** Windows needs Apple's free app to see an iPhone, so the app points you to it if it's missing.

![Get Apple Devices (free) button in the status box](docs/apple-devices.png)

## About the files

- **.HEIC** are your photos (Apple's compact format, about half the size of a JPG). If Windows won't open them, install Microsoft's free [HEIF Image Extensions](https://apps.microsoft.com/detail/9PMMSR1CGPWG).
- **.JPG / .PNG** are photos too; names like `ABCD1234.JPG` are pictures saved from other apps. **.MOV / .MP4** are videos.
- **.AAE** files are tiny notes about edits made in the iPhone's Photos app. Only Apple's Photos app can use them, so they're skipped by default.
- **Live Photos** are a photo plus a 2-3 second `.MOV` with the same name; tick **Skip Live Photo motion clips** to keep just the photo.
- **Videos won't play?** Many iPhone videos are HEVC (H.265). Install Microsoft's [HEVC Video Extensions](https://apps.microsoft.com/detail/9NMZLZ57R3T7) (US$0.99) or use the free [VLC media player](https://www.videolan.org/vlc/).

## Requirements

- Windows 10 or 11 with Windows PowerShell 5.1 (built in)
- Apple's free **Apple Devices** app from the Microsoft Store (it provides the iPhone driver). The installer checks for it and opens the Store page if it's missing; the app reminds you too.
- On the iPhone: Settings › Apps › Photos › Transfer to Mac or PC › **Keep Originals**

## Getting started

1. Download **[iPhoneBackupSetup.exe](https://github.com/plo-sweetP/iphone-to-pc-backup/releases/latest/download/iPhoneBackupSetup.exe)** and double-click it.
   - If Windows shows **"Windows protected your PC"**, click **More info › Run anyway**. The installer isn't code-signed yet, so new downloads get this warning.
2. Follow the setup. If Apple Devices isn't installed, it shows a page with an **Open Microsoft Store** button; click **Get** there.
3. Open **iPhone Backup** from the Desktop or Start menu.
4. Plug in the iPhone, unlock it, tap **Trust** if asked.
5. In the app, choose the **TO** folder (PC backup, `Pictures\iPhone Photos` by default) and, optionally, the **THEN TO** folder (external drive), then click **Run all 3**.

It installs to `AppData\Local\Programs\iPhone Backup` and can be removed from **Settings › Apps**. Installing a newer version keeps your saved folders.

<details>
<summary>Prefer the ZIP? (no installer)</summary>

1. **Code › Download ZIP**, then right-click the ZIP › **Extract All…** to a folder you'll keep. (Don't run it from inside the ZIP.)
2. GitHub ZIPs often extract as a folder inside a folder; keep opening folders until you see **Install iPhone Backup**.
3. Double-click **Install iPhone Backup** to put a Desktop shortcut for that folder, or **Start iPhone Backup** to just open the app. If you move the folder later, run **Install iPhone Backup** again.
</details>

The full guide, with troubleshooting and how to delete photos from the phone safely, is in [`README - iPhone backup.html`](README%20-%20iPhone%20backup.html). The app's **Open guide** button opens it, and restores it from a built-in copy if it's ever deleted.

## Running the scripts by hand

From PowerShell in the tool's folder:

| Step | Command | What it does |
|---|---|---|
| 1 | `powershell -ExecutionPolicy Bypass -File ".\copy-missing-from-iphone.ps1"` | Copy new photos and videos from the iPhone (`-DryRun` to preview, `-VideosOnly`, `-Dest "folder"`) |
| 2 | `powershell -ExecutionPolicy Bypass -File ".\verify-iphone-backup.ps1"` | Check every file on the phone is on the PC, same size. Ends with `RESULT: PASS` |
| 3 | `powershell -ExecutionPolicy Bypass -File ".\copy-backup-to-external-drive.ps1"` | Copy new files to the external drive and check them (`-CheckOnly`, `-Dest "X:\folder"`) |

The scripts use the folders chosen in the app (saved in `iphone-backup-settings.json`). Without that file, Steps 1-2 use `Pictures\iPhone Photos`, and Step 3 needs `-Dest`.

## Files

| File | Purpose |
|---|---|
| `Install iPhone Backup.cmd` | Double-click: creates the Desktop shortcut (runs `install.ps1`) |
| `Start iPhone Backup.cmd` | Double-click: opens the app without a shortcut |
| `iPhone Backup.ps1` | The app (Windows Forms) |
| `copy-missing-from-iphone.ps1` | Step 1: copy from the iPhone |
| `verify-iphone-backup.ps1` | Step 2: check the PC backup against the phone |
| `copy-backup-to-external-drive.ps1` | Step 3: copy to and check the external drive |
| `README - iPhone backup.html` | Full guide with copy buttons for every command |
| `installer/iPhoneBackup.iss` | Inno Setup script for `iPhoneBackupSetup.exe` |
| `.github/workflows/release.yml` | Builds the installer and publishes a Release when a `v*` tag is pushed |

Your own settings (`iphone-backup-settings.json`) and any notes or photos in this folder are ignored by git (see `.gitignore`).

## Before deleting photos from the phone

Run Step 1 and Step 2 right before, make sure Step 2 says **PASS**, keep a second copy (Step 3), and delete **on the phone** (Photos › Select › trash) rather than in File Explorer, so **Recently Deleted** keeps everything for 30 days as an undo.
