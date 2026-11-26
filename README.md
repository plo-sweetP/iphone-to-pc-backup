# iphone-to-pc-backup
helper tool to get iphone photos and videos onto your PC

A small Windows app (plus three PowerShell scripts) that copies **every photo and video** from an iPhone to a PC over USB, **checks that each file arrived intact**, and keeps a **second copy on an external drive**. It only ever copies. Nothing is deleted from the phone or the PC.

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

## Requirements

- Windows 10 or 11 with Windows PowerShell 5.1 (built in)
- The **Apple Devices** app from the Microsoft Store (installs the iPhone driver)
- On the iPhone: Settings › Apps › Photos › Transfer to Mac or PC › **Keep Originals**

## Getting started

1. Download this repository (**Code › Download ZIP**).
2. Right-click the ZIP › **Extract All…** to a folder you'll keep, e.g. `Documents`. (Don't run it from inside the ZIP.)
3. Open the extracted folder. GitHub ZIPs often extract as a folder inside a folder (`iphone-to-pc-backup-main\iphone-to-pc-backup-main`); keep opening folders until you see **Install iPhone Backup**.
4. Double-click **Install iPhone Backup**. It puts an **iPhone Backup** shortcut on your Desktop for the app in that folder, and offers to open it. If Windows shows a security warning, choose **Run** (or **More info › Run anyway**).
5. Plug in the iPhone, unlock it, tap **Trust** if asked.
6. In the app, choose the **TO** folder (PC backup) and, optionally, the **THEN TO** folder (external drive), then click **Run all 3**.

No shortcut wanted? Double-click **Start iPhone Backup** in the same folder to open the app. If you move the folder later, run **Install iPhone Backup** again.

The full guide, with troubleshooting and how to delete photos from the phone safely, is in [`README - iPhone backup.html`](README%20-%20iPhone%20backup.html). The app's **Open guide** button opens it, and restores it from a built-in copy if it's ever deleted.

## Running the scripts by hand

From PowerShell in the tool's folder:

| Step | Command | What it does |
|---|---|---|
| 1 | `powershell -ExecutionPolicy Bypass -File ".\copy-missing-from-iphone.ps1"` | Copy new photos and videos from the iPhone (`-DryRun` to preview, `-VideosOnly`, `-Dest "folder"`) |
| 2 | `powershell -ExecutionPolicy Bypass -File ".\verify-iphone-backup.ps1"` | Check every file on the phone is on the PC, same size. Ends with `RESULT: PASS` |
| 3 | `powershell -ExecutionPolicy Bypass -File ".\copy-backup-to-external-drive.ps1"` | Copy new files to the external drive and check them (`-CheckOnly`, `-Dest "X:\folder"`) |

The scripts use the folders chosen in the app (saved in `iphone-backup-settings.json`). Without that file, Steps 1-2 use an `iPhone Photos` folder next to the scripts, and Step 3 needs `-Dest`.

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

Your own settings (`iphone-backup-settings.json`) and any notes or photos in this folder are ignored by git (see `.gitignore`).

## Before deleting photos from the phone

Run Step 1 and Step 2 right before, make sure Step 2 says **PASS**, keep a second copy (Step 3), and delete **on the phone** (Photos › Select › trash) rather than in File Explorer, so **Recently Deleted** keeps everything for 30 days as an undo.
