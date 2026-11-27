# Copies new files from the PC backup to the external drive, then checks that
# every file on the PC is on the external drive with the exact same size.
# Never deletes or overwrites anything on the external drive.
#
#   -CheckOnly   skip the copy, only run the check
param(
  [string]$Source,
  [string]$Dest,
  [switch]$CheckOnly
)
# Folders: -Source / -Dest if given; otherwise the folders chosen in the app
# (saved in iphone-backup-settings.json next to this script).
$cfg = Join-Path $PSScriptRoot 'iphone-backup-settings.json'
$saved = $null
if (Test-Path -LiteralPath $cfg) { try { $saved = Get-Content -LiteralPath $cfg -Raw | ConvertFrom-Json } catch {} }
if (-not $Source -and $saved) { $Source = $saved.PcFolder }
if (-not $Source) { $Source = Join-Path ([Environment]::GetFolderPath('MyPictures')) 'iPhone Photos' }
if (-not $Dest -and $saved) { $Dest = $saved.ExtFolder }
if (-not $Dest) { throw 'No external drive folder chosen. Pick one in the app (THEN TO), or add -Dest "X:\your folder" to the command.' }
"PC backup folder:      $Source"
"External drive folder: $Dest"
""

$skip = '\\_replaced-old-copies\\|\\_copy-log-|\\_copy-in-progress\.txt$|\\_needs-recopy\.txt$'
$drive = Split-Path $Dest -Qualifier
if (-not (Test-Path "$drive\")) { throw "Drive $drive not found. Plug in the external drive (it should show up as $drive)." }
if (-not (Test-Path $Source))   { throw "PC backup folder not found: $Source" }
if (-not (Test-Path $Dest))     { New-Item -ItemType Directory -Path $Dest | Out-Null }

$ipbProgress = $env:IPB_PROGRESS -eq '1'   # the iPhone Backup app is running this and wants progress messages
if (-not $CheckOnly) {
  "Copying new files from the PC backup to $Dest ..."
  # /XO /XN /XC = only copy files that don't exist on the drive yet (never overwrite)
  $robo = @($Source, $Dest, '/E', '/XO', '/XN', '/XC', '/R:3', '/W:5', '/NP', '/NDL', '/NJH',
            '/XD', '_replaced-old-copies', '/XF', '_copy-log-*', '_copy-in-progress.txt', '_needs-recopy.txt')
  if (-not $ipbProgress) {
    robocopy @robo /NFL
  } else {
    # Work out what will be copied, then follow robocopy's file list to drive the app's progress bar.
    $srcRoot = $Source.TrimEnd('\')
    $todo = @(Get-ChildItem $Source -Recurse -File | Where-Object { $_.FullName -notmatch $skip -and
              -not (Test-Path -LiteralPath (Join-Path $Dest $_.FullName.Substring($srcRoot.Length))) })
    $ot = $todo.Count; $obt = [int64]0; $byFolder = @{}; $order = New-Object System.Collections.ArrayList
    foreach ($t in $todo) {
      $k = $t.Directory.FullName.ToUpper()
      if (-not $byFolder.ContainsKey($k)) { $byFolder[$k] = @{ n = 0; b = [int64]0 }; [void]$order.Add($k) }
      $byFolder[$k].n++; $byFolder[$k].b += $t.Length; $obt += $t.Length
    }
    "To copy: {0} files, {1:N2} GB in {2} folder(s)" -f $ot, ($obt/1GB), $order.Count
    $od = 0; $obd = [int64]0; $cur = $null; $fd = 0; $fbd = [int64]0; $pend = $null
    function Send-ExtProgress {
      $info = $byFolder[$pend.Dir.ToUpper()]
      '##IPB ' + (ConvertTo-Json -Compress @{ stage = 'ext'; folder = (Split-Path $pend.Dir -Leaf); fi = $order.IndexOf($pend.Dir.ToUpper()) + 1
        fn = $order.Count; fd = $fd; ft = $(if ($info) { $info.n } else { 0 }); fbd = $fbd; fbt = $(if ($info) { $info.b } else { 0 })
        od = $od; ot = $ot; obd = $obd; obt = $obt })
    }
    function Complete-Pending { if ($pend) { $script:fd++; $script:fbd += $pend.Size; $script:od++; $script:obd += $pend.Size } }
    robocopy @robo /BYTES /FP | ForEach-Object -Process {
      if ($_ -match 'New File\s+(\d+)\s+(.+?)\s*$') {
        Complete-Pending                                     # the previous file is done once robocopy moves on
        $dir = Split-Path $matches[2] -Parent
        if ($dir -ne $cur) { $cur = $dir; $fd = 0; $fbd = [int64]0 }
        $pend = @{ Dir = $dir; Size = [int64]$matches[1] }
        Send-ExtProgress
      } elseif ($_.Trim()) { $_ }
    } -End { if ($pend) { Complete-Pending; Send-ExtProgress } }
  }
  if ($LASTEXITCODE -ge 8) { "WARNING: robocopy reported failed files (exit code $LASTEXITCODE). The check below will list them." }
  ""
}

"Checking every file ..."
$S = Get-ChildItem $Source -Recurse -File | Where-Object { $_.FullName -notmatch $skip }
$ok = 0; $missing = @(); $diff = @()
foreach ($f in $S) {
  $e = Join-Path $Dest $f.FullName.Substring($Source.Length)
  if (-not (Test-Path -LiteralPath $e)) { $missing += $e; continue }
  if ((Get-Item -LiteralPath $e).Length -ne $f.Length) { $diff += $e; continue }
  $ok++
}

# Large videos from the backup: a copy that stopped early can leave zeros at the end.
# Only files that came from the PC backup are checked; anything else on the drive is left alone.
$cut = @(); $inUse = @()
$S | Where-Object { $_.Extension -match '^\.(mov|mp4|m4v)$' -and $_.Length -gt 50MB } | ForEach-Object {
  $e = Join-Path $Dest $_.FullName.Substring($Source.Length)
  if (-not (Test-Path -LiteralPath $e)) { return }
  try {
    $fs = [IO.File]::Open($e, 'Open', 'Read', 'ReadWrite')
    try {
      $n = [int][math]::Min([int64]1MB, [int64]$fs.Length); $b = New-Object byte[] $n
      [void]$fs.Seek(-$n, 'End'); [void]$fs.Read($b, 0, $n)
      if (-not ($b | Where-Object { $_ -ne 0 } | Select-Object -First 1)) { $cut += $e }
    } finally { $fs.Close() }
  } catch { $inUse += $e }
}

$E = @(Get-ChildItem $Dest -Recurse -File | Where-Object { $_.FullName -notmatch $skip })
$extra = $E.Count - $ok - $diff.Count
"PC backup:      {0} files, {1:N1} GB" -f $S.Count, (($S | Measure-Object Length -Sum).Sum/1GB)
"External drive: {0} files, {1:N1} GB" -f $E.Count, (($E | Measure-Object Length -Sum).Sum/1GB)
""
"Same size on both:  $ok"
"Missing on drive:   $($missing.Count)"
"Different size:     $($diff.Count)"
"Cut-off videos:     $($cut.Count)"
if ($inUse) { "Couldn't check:     $($inUse.Count) (in use by another program)" }
if ($extra -gt 0) { "Extra files on the drive that aren't in the PC backup: $extra (left alone)" }
if ($missing) { ""; "MISSING:";        $missing | Select-Object -First 30 | ForEach-Object { "  $_" } }
if ($diff)    { ""; "DIFFERENT SIZE:"; $diff    | Select-Object -First 30 | ForEach-Object { "  $_" } }
if ($cut)     { ""; "CUT OFF:";        $cut     | ForEach-Object { "  $_" } }
if ($inUse)   { ""; "IN USE:";         $inUse   | ForEach-Object { "  $_" } }
""
if (-not $missing -and -not $diff -and -not $cut -and -not $inUse) { "RESULT: PASS - the external drive has everything from the PC backup." }
else { "RESULT: NOT YET - run this script again. If it keeps failing, check the drive." }
