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
if (-not $Source) { $Source = Join-Path $PSScriptRoot 'iPhone Photos' }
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

if (-not $CheckOnly) {
  "Copying new files from the PC backup to $Dest ..."
  # /XO /XN /XC = only copy files that don't exist on the drive yet (never overwrite)
  robocopy $Source $Dest /E /XO /XN /XC /R:3 /W:5 /NP /NDL /NFL /NJH /XD "_replaced-old-copies" /XF "_copy-log-*" "_copy-in-progress.txt" "_needs-recopy.txt"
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
