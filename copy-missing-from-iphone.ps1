# Copies files from the iPhone (via Windows' device view) into a PC folder.
# - Files already on the PC (same name, same month folder) are skipped. This is fast.
# - Files that need a fresh copy are re-copied: the file that was being copied when
#   a run was stopped or interrupted (_copy-in-progress.txt), and files the check
#   (verify-iphone-backup.ps1) found with the wrong size (_needs-recopy.txt).
#   The old version is moved into "_replaced-old-copies" first, never deleted.
#
#   -DryRun         only report what would be copied, copy nothing
#   -VideosOnly     only consider .MOV/.MP4/.M4V files
#   -SkipAAE        skip .AAE files (iPhone edit instructions; Windows can't use them)
#   -SkipLiveClips  skip Live Photo motion clips (a .MOV with the same name as a photo)
param(
  [string]$Dest,
  [switch]$DryRun,
  [switch]$VideosOnly,
  [switch]$SkipAAE,
  [switch]$SkipLiveClips
)
# Folder to copy into: -Dest if given; otherwise the PC backup folder chosen in the app
# (saved in iphone-backup-settings.json next to this script); otherwise "iPhone Photos" in your Pictures folder.
# The skip choices also come from the app's settings unless given on the command line.
$saved = $null
$cfg = Join-Path $PSScriptRoot 'iphone-backup-settings.json'
if (Test-Path -LiteralPath $cfg) { try { $saved = Get-Content -LiteralPath $cfg -Raw | ConvertFrom-Json } catch {} }
if (-not $Dest -and $saved) { $Dest = $saved.PcFolder }
if (-not $Dest) { $Dest = Join-Path ([Environment]::GetFolderPath('MyPictures')) 'iPhone Photos' }
if (-not $PSBoundParameters.ContainsKey('SkipAAE') -and $saved -and $saved.SkipAAE) { $SkipAAE = [switch]$true }
if (-not $PSBoundParameters.ContainsKey('SkipLiveClips') -and $saved -and $saved.SkipLiveClips) { $SkipLiveClips = [switch]$true }
"PC backup folder: $Dest"
if ($SkipAAE -or $SkipLiveClips) { "Skipping: " + (@($(if ($SkipAAE) { '.AAE edit files' }), $(if ($SkipLiveClips) { 'Live Photo motion clips' })) -ne $null -join ', ') }

# Files left out on purpose (Step 2 leaves out the same ones).
function Test-Skipped([string]$name, $namesInFolder) {
  $ext = [IO.Path]::GetExtension($name).ToUpper()
  if ($SkipAAE -and $ext -eq '.AAE') { return $true }
  if ($SkipLiveClips -and $ext -eq '.MOV') {
    # A Live Photo is a photo plus a short .MOV with the same name (IMG_1234.HEIC + IMG_1234.MOV).
    $base = [IO.Path]::GetFileNameWithoutExtension($name).ToUpper()
    foreach ($photoExt in '.HEIC', '.JPG', '.JPEG') { if ($namesInFolder.ContainsKey($base + $photoExt)) { return $true } }
  }
  return $false
}

$videoExt = '.MOV', '.MP4', '.M4V'
$runStart = Get-Date
if (-not $DryRun -and -not (Test-Path -LiteralPath $Dest)) { New-Item -ItemType Directory -Path $Dest | Out-Null }
$log = Join-Path $Dest ("_copy-log-{0:yyyyMMdd-HHmmss}.txt" -f $runStart)
function Write-Log($msg) { $line = "{0:HH:mm:ss} {1}" -f (Get-Date), $msg; $line; if (-not $DryRun) { Add-Content -LiteralPath $log -Value $line -Encoding utf8 } }

# Files to re-copy (relative paths like "202509_a\IMG_1234.MOV")
$inProgressFile = Join-Path $Dest '_copy-in-progress.txt'
$needsRecopyFile = Join-Path $Dest '_needs-recopy.txt'
$recopy = @{}
foreach ($mf in $inProgressFile, $needsRecopyFile) {
  if (Test-Path -LiteralPath $mf) { Get-Content -LiteralPath $mf | Where-Object { $_.Trim() } | ForEach-Object { $recopy[$_.Trim().ToUpper()] = $true } }
}
if ($recopy.Count) { Write-Log ("{0} file(s) flagged for a fresh copy (interrupted last time, or wrong size in the check)" -f $recopy.Count) }

$shell = New-Object -ComObject Shell.Application
$phone = $shell.Namespace(17).Items() | Where-Object { $_.Name -match 'iPhone' } | Select-Object -First 1
if (-not $phone) {
  $hasApple = (Get-AppxPackage -Name 'AppleInc.AppleDevices' -ErrorAction SilentlyContinue) -or (Get-AppxPackage -Name 'AppleInc.iTunes' -ErrorAction SilentlyContinue) -or (Get-Service -Name 'Apple Mobile Device Service' -ErrorAction SilentlyContinue)
  if (-not $hasApple) { throw "iPhone not found. Windows needs Apple's free 'Apple Devices' app to see an iPhone: install it from the Microsoft Store (https://apps.microsoft.com/detail/9NP83LWLPZ9K), then plug in and unlock the phone." }
  throw 'iPhone not found. Plug it in, unlock it, and tap Trust if it asks.'
}
$storage = $phone.GetFolder.Items() | Select-Object -First 1
if (-not $storage) { throw 'iPhone found, but its storage is not showing. Unlock the phone (tap Trust if asked), then try again.' }

# Progress messages for the iPhone Backup app's progress bar (only sent when the app runs this script).
$ipbProgress = $env:IPB_PROGRESS -eq '1'
function Send-Progress([int64]$partial = 0) {
  if (-not $ipbProgress) { return }
  '##IPB ' + (ConvertTo-Json -Compress @{ stage = 'copy'; folder = [string]$sub.Name; fi = $fi; fn = $plan.Count
    fd = $fd; ft = $item.Todo.Count; fbd = $fbd + $partial; fbt = $item.Bytes
    od = $doneFiles; ot = $missing; obd = $doneBytes + $partial; obt = $missingBytes; cur = $curName; curb = $curSize })
}

$missing = 0; $missingBytes = [int64]0; $copied = 0; $failed = 0; $already = 0; $redo = 0; $skippedAAE = 0; $skippedLive = 0
$copiedThisRun = New-Object System.Collections.ArrayList
$stillBad = New-Object System.Collections.ArrayList

# ---- Pass 1: work out what's missing (names only, so it's quick) ----
$plan = New-Object System.Collections.ArrayList
foreach ($sub in ($storage.GetFolder.Items() | Sort-Object Name)) {
  $destDir = Join-Path $Dest $sub.Name
  $have = @{}
  if (Test-Path -LiteralPath $destDir) { Get-ChildItem -LiteralPath $destDir -File | ForEach-Object { $have[$_.Name.ToUpper()] = $true } }

  $todo = @(); $replace = @{}
  $phoneItems = @($sub.GetFolder.Items() | Where-Object { -not $_.IsFolder })
  $namesInFolder = @{}; foreach ($it in $phoneItems) { $namesInFolder[$it.Name.ToUpper()] = $true }
  foreach ($f in $phoneItems) {
    $ext = [IO.Path]::GetExtension($f.Name).ToUpper()
    if ($VideosOnly -and $ext -notin $videoExt) { continue }
    if (Test-Skipped $f.Name $namesInFolder) { if ($ext -eq '.AAE') { $skippedAAE++ } else { $skippedLive++ }; continue }
    $key = $f.Name.ToUpper()
    if ($have.ContainsKey($key)) {
      if (-not $recopy.ContainsKey(("{0}\{1}" -f $sub.Name, $f.Name).ToUpper())) { $already++; continue }
      $replace[$key] = $true
    }
    $todo += $f
  }
  if (-not $todo) { continue }

  $sizes = New-Object System.Collections.ArrayList; $bytes = [int64]0
  foreach ($f in $todo) { $s = $f.ExtendedProperty('System.Size'); $s = if ($s) { [int64]$s } else { [int64]0 }; [void]$sizes.Add($s); $bytes += $s }
  $vids = @($todo | Where-Object { [IO.Path]::GetExtension($_.Name).ToUpper() -in $videoExt }).Count
  $missing += $todo.Count; $missingBytes += $bytes; $redo += $replace.Count
  $note = if ($replace.Count) { ", {0} to re-copy fresh" -f $replace.Count } else { '' }
  Write-Log ("{0,-10} missing {1,5} files ({2} videos), {3:N2} GB{4}" -f $sub.Name, $todo.Count, $vids, ($bytes/1GB), $note)
  [void]$plan.Add(@{ Sub = $sub; Todo = $todo; Sizes = $sizes; Replace = $replace; Bytes = $bytes })
}

# ---- Pass 2: copy, folder by folder ----
$doneFiles = 0; $doneBytes = [int64]0; $fi = 0
if ($plan.Count -and -not $DryRun) { Write-Log ("To copy: {0} files, {1:N2} GB in {2} folder(s)" -f $missing, ($missingBytes/1GB), $plan.Count) }
foreach ($item in $(if ($DryRun) { @() } else { $plan })) {
  $fi++; $sub = $item.Sub; $replace = $item.Replace; $fd = 0; $fbd = [int64]0
  $destDir = Join-Path $Dest $sub.Name
  Write-Log ("Copying {0} ({1} files, {2:N2} GB)..." -f $sub.Name, $item.Todo.Count, ($item.Bytes/1GB))
  Send-Progress
  if (-not (Test-Path -LiteralPath $destDir)) { New-Item -ItemType Directory -Path $destDir | Out-Null }
  $target = $shell.Namespace($destDir)
  for ($k = 0; $k -lt $item.Todo.Count; $k++) {
    $f = $item.Todo[$k]
    $out = Join-Path $destDir $f.Name
    $rel = "{0}\{1}" -f $sub.Name, $f.Name
    $expected = $item.Sizes[$k]

    if ($replace.ContainsKey($f.Name.ToUpper()) -and (Test-Path -LiteralPath $out)) {
      # Keep the old version instead of overwriting it.
      $holdDir = Join-Path (Join-Path $Dest '_replaced-old-copies') $sub.Name
      New-Item -ItemType Directory -Force -Path $holdDir | Out-Null
      $holdPath = Join-Path $holdDir $f.Name
      if (Test-Path -LiteralPath $holdPath) { $holdPath = Join-Path $holdDir ("{0}_{1:yyyyMMdd-HHmmss}{2}" -f [IO.Path]::GetFileNameWithoutExtension($f.Name), (Get-Date), [IO.Path]::GetExtension($f.Name)) }
      Move-Item -LiteralPath $out -Destination $holdPath
      Write-Log "  moved old version aside: $rel"
    }

    Set-Content -LiteralPath $inProgressFile -Value $rel -Encoding utf8   # remembered in case this run is stopped
    $curName = $f.Name; $curSize = $expected; Send-Progress            # shows which file is copying (big videos take a while)
    for ($attempt = 1; $attempt -le 3 -and -not (Test-Path -LiteralPath $out); $attempt++) {
      if ($attempt -gt 1) { Write-Log "  retry $attempt for $rel" }
      $target.CopyHere($f, 4 + 16 + 512 + 1024)   # no UI, no prompts, no folder confirms, no error UI
      # CopyHere can return before the file is done, and sometimes silently drops a request.
      # Give up on this attempt if the file hasn't appeared within 2 minutes.
      $last = -1; $same = 0; $waited = 0
      while ($waited -lt 1800) {
        Start-Sleep -Milliseconds 500; $waited += 0.5
        if (Test-Path -LiteralPath $out) {
          $len = (Get-Item -LiteralPath $out).Length
          if ($expected -and $len -eq [int64]$expected) { break }
          if ($ipbProgress -and $waited % 2 -eq 0) { Send-Progress $len }   # keeps the bar moving during big videos
          if ($len -eq $last -and $len -gt 0) { $same++; if ($same -ge 6) { break } } else { $same = 0 }
          $last = $len
        } elseif ($waited -ge 120) { break }
      }
    }
    if (Test-Path -LiteralPath $out) { $copied++; [void]$copiedThisRun.Add(@($out, $expected, $rel)) }
    else { $failed++; Write-Log "  FAILED: $rel" }
    $fd++; $fbd += $expected; $doneFiles++; $doneBytes += $expected; $curName = ''; $curSize = 0
    Send-Progress
    if (($copied + $failed) % 50 -eq 0) { Write-Log "  progress: $copied copied, $failed failed" }
  }
}

if (-not $DryRun -and $copied -gt 0) {
  # Windows may still be writing the last (possibly huge) files. Exiting now would cut them off,
  # so wait until every file copied in this run has reached its full size (max 60 minutes).
  Write-Log "Waiting for Windows to finish writing..."
  $deadline = (Get-Date).AddMinutes(60)
  do {
    $pending = @($copiedThisRun | Where-Object { $_[1] -and (Test-Path -LiteralPath $_[0]) -and (Get-Item -LiteralPath $_[0]).Length -lt [int64]$_[1] })
    if (-not $pending) { break }
    Start-Sleep -Seconds 5
  } while ((Get-Date) -lt $deadline)
  foreach ($p in $pending) { [void]$stillBad.Add($p[2]) }
  if ($pending) { Write-Log ("  WARNING: {0} file(s) still not full size; they'll be re-copied next time." -f $pending.Count) }
}

if (-not $DryRun) {
  # Clear the re-copy lists; keep only files that still didn't come out right.
  Remove-Item -LiteralPath $inProgressFile -ErrorAction SilentlyContinue
  if ($stillBad.Count) { Set-Content -LiteralPath $needsRecopyFile -Value $stillBad -Encoding utf8 }
  else { Remove-Item -LiteralPath $needsRecopyFile -ErrorAction SilentlyContinue }
}

""
Write-Log ("Already on PC (skipped): {0}" -f $already)
if ($SkipAAE) { Write-Log ("Left out by choice:      {0} .AAE edit files" -f $skippedAAE) }
if ($SkipLiveClips) { Write-Log ("Left out by choice:      {0} Live Photo motion clips" -f $skippedLive) }
Write-Log ("Missing from PC:         {0} files, {1:N2} GB" -f $missing, ($missingBytes/1GB))
if ($redo) { Write-Log ("  (includes {0} re-copied fresh)" -f $redo) }
if (-not $DryRun) { Write-Log ("Copied: {0}   Failed: {1}" -f $copied, $failed); "Log: $log" }
