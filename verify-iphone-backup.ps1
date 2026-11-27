# Checks that every file on the iPhone exists in the PC backup folder with the exact same size,
# and that large videos on the PC don't end in a block of zeros (a sign of a cut-off copy).
# Doesn't change any photos. If it finds bad copies, it lists them in _needs-recopy.txt
# so the next run of copy-missing-from-iphone.ps1 copies them again fresh.
param([string]$Dest)
# Folder to check: -Dest if given; otherwise the PC backup folder chosen in the app
# (saved in iphone-backup-settings.json next to this script); otherwise "iPhone Photos" in your Pictures folder.
if (-not $Dest) {
  $cfg = Join-Path $PSScriptRoot 'iphone-backup-settings.json'
  if (Test-Path -LiteralPath $cfg) { try { $Dest = (Get-Content -LiteralPath $cfg -Raw | ConvertFrom-Json).PcFolder } catch {} }
  if (-not $Dest) { $Dest = Join-Path ([Environment]::GetFolderPath('MyPictures')) 'iPhone Photos' }
}
"PC backup folder: $Dest"
if (-not (Test-Path -LiteralPath $Dest)) { throw "PC backup folder not found: $Dest. Run Step 1 first, or choose the folder in the app." }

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
function Send-Progress {
  if (-not $ipbProgress) { return }
  '##IPB ' + (ConvertTo-Json -Compress @{ stage = 'check'; folder = [string]$sub.Name; fi = $fi; fn = $subs.Count
    fd = $fd; ft = $files.Count; od = $phoneFiles; ot = $totalFiles })
}

# List every folder's files first, so the total is known up front.
$subs = @($storage.GetFolder.Items() | Sort-Object Name)
$folderFiles = @{}; $totalFiles = 0
foreach ($sub in $subs) { $list = @($sub.GetFolder.Items() | Where-Object { -not $_.IsFolder }); $folderFiles[$sub.Name] = $list; $totalFiles += $list.Count }

$phoneFiles = 0; $phoneBytes = [int64]0; $ok = 0; $fi = 0
$missing = @(); $sizeDiff = @(); $noSize = 0; $recopyList = @()
foreach ($sub in $subs) {
  $fi++; $fd = 0; $files = $folderFiles[$sub.Name]
  Send-Progress
  foreach ($f in $files) {
    $phoneFiles++; $fd++
    if ($fd % 25 -eq 0 -or $fd -eq $files.Count) { Send-Progress }
    $s = $f.ExtendedProperty('System.Size'); if ($s) { $phoneBytes += [int64]$s } else { $noSize++ }
    $pc = Join-Path (Join-Path $Dest $sub.Name) $f.Name
    if (-not (Test-Path -LiteralPath $pc)) { $missing += "$($sub.Name)\$($f.Name)"; continue }
    $len = (Get-Item -LiteralPath $pc).Length
    if ($s -and $len -ne [int64]$s) { $sizeDiff += "{0}\{1}  phone={2:N0}  pc={3:N0}" -f $sub.Name, $f.Name, [int64]$s, $len; $recopyList += "$($sub.Name)\$($f.Name)"; continue }
    $ok++
  }
}

# Cut-off check: a copy that stopped early but was pre-sized leaves zeros at the end.
$truncated = @(); $inUse = @()
$big = Get-ChildItem $Dest -Recurse -File | Where-Object { $_.FullName -notmatch '\\_replaced-old-copies\\' -and $_.Extension -match '^\.(mov|mp4|m4v)$' -and $_.Length -gt 50MB }
foreach ($v in $big) {
  try {
    $fs = [IO.File]::Open($v.FullName, 'Open', 'Read', 'ReadWrite')
    try {
      $n = [int][math]::Min([int64]1MB, [int64]$fs.Length); $buf = New-Object byte[] $n
      [void]$fs.Seek(-$n, 'End'); [void]$fs.Read($buf, 0, $n)
      if (-not ($buf | Where-Object { $_ -ne 0 } | Select-Object -First 1)) { $truncated += $v.FullName }
    } finally { $fs.Close() }
  } catch { $inUse += $v.FullName }
}
if ($inUse) { "Note: couldn't check $($inUse.Count) video(s) that are in use by another program." }

$pcAll = Get-ChildItem $Dest -Recurse -File | Where-Object { $_.Name -notlike '_copy-log-*' }
"PHONE:  {0} files, {1:N1} GB" -f $phoneFiles, ($phoneBytes/1GB)
"PC:     {0} files, {1:N1} GB  (in {2})" -f $pcAll.Count, (($pcAll | Measure-Object Length -Sum).Sum/1GB), $Dest
""
"Phone files on PC with identical size: $ok"
"Missing from PC:                       $($missing.Count)"
"On PC but different size:              $($sizeDiff.Count)"
"Phone didn't report a size (name only): $noSize"
"Large videos checked for cut-off ends: $($big.Count), cut off: $($truncated.Count)"
if ($missing)   { ""; "MISSING:";   $missing   | Select-Object -First 50 | ForEach-Object { "  $_" } }
if ($sizeDiff)  { ""; "SIZE DIFF:"; $sizeDiff  | Select-Object -First 50 | ForEach-Object { "  $_" } }
if ($truncated) { ""; "CUT OFF:";   $truncated | ForEach-Object { "  $_" } }
# Remember bad copies so the next Step 1 copies them again fresh.
$root = $Dest.TrimEnd('\') + '\'
$recopyList += $truncated | ForEach-Object { $_.Substring($root.Length) }
$needsRecopyFile = Join-Path $Dest '_needs-recopy.txt'
if ($recopyList) {
  Set-Content -LiteralPath $needsRecopyFile -Value ($recopyList | Sort-Object -Unique) -Encoding utf8
  ""; "{0} file(s) will be copied again fresh the next time you run Step 1." -f @($recopyList | Sort-Object -Unique).Count
}
""
if (-not $missing -and -not $sizeDiff -and -not $truncated) { "RESULT: PASS - every file on the phone is on the PC, same size." } else { "RESULT: NOT YET - run Step 1 again, then this check." }
