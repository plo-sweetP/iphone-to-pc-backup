<#
  iPhone Backup - a small window for the three backup scripts in this folder:
    copy-missing-from-iphone.ps1, verify-iphone-backup.ps1, copy-backup-to-external-drive.ps1
  Open it with an "iPhone Backup" Desktop shortcut (see README.md), or from PowerShell in this folder:
    powershell -ExecutionPolicy Bypass -STA -File ".\iPhone Backup.ps1"
  Folder choices are saved in iphone-backup-settings.json next to this file (not uploaded to GitHub).
#>

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -Namespace IPB -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int ExtractIconEx(string f, int i, IntPtr[] large, IntPtr[] small, int n);
'@
if (-not $env:IPB_NO_SHOW) { [void][IPB.Win]::ShowWindow([IPB.Win]::GetConsoleWindow(), 0) }   # hide the console window
[void][IPB.Win]::SetProcessDPIAware()
[System.Windows.Forms.Application]::EnableVisualStyles()

# ---------- settings ----------
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$settingsFile = Join-Path $here 'iphone-backup-settings.json'
# Defaults for a first run: "iPhone Photos" next to this app, and no external drive folder yet.
$settings = @{ PcFolder = (Join-Path $here 'iPhone Photos'); ExtFolder = '' }
if (Test-Path -LiteralPath $settingsFile) {
  try {
    $j = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json
    if ($j.PcFolder)  { $settings.PcFolder  = $j.PcFolder }
    if ($j.ExtFolder) { $settings.ExtFolder = $j.ExtFolder }
  } catch {}
}
$scripts = @{ copy = 'copy-missing-from-iphone.ps1'; verify = 'verify-iphone-backup.ps1'; ext = 'copy-backup-to-external-drive.ps1' }
$titles  = @{ copy = 'Step 1: Copy from iPhone'; verify = 'Step 2: Check backup'; ext = 'Step 3: Update external drive' }

# ---------- look ----------
function Col([string]$h) { [System.Drawing.ColorTranslator]::FromHtml($h) }
$UI = @{
  Bg = Col '#F3F5F8'; Card = Col '#FFFFFF'; Line = Col '#E1E5EC'; Text = Col '#1D2330'; Muted = Col '#5D6677'
  Green = Col '#15803D'; GreenSoft = Col '#E6F6EC'; Amber = Col '#B45309'; AmberSoft = Col '#FDF3E2'
  Red = Col '#B91C1C'; RedSoft = Col '#FDEAEA'; Blue = Col '#2563EB'; BlueSoft = Col '#E8EFFF'
  Violet = Col '#6D28D9'; VioletSoft = Col '#F1EBFF'; Gray = Col '#94A3B8'; GraySoft = Col '#EEF1F5'
  CodeBg = Col '#0E131B'; CodeText = Col '#D9E2EF'; ConHead = Col '#1A2130'; ConHeadText = Col '#A9B6C8'; ConLine = Col '#2E3849'
}
$g = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero); $S = $g.DpiX / 96.0; $g.Dispose()
function P([double]$v) { [int][math]::Round($v * $S) }
function New-UiFont([single]$size, [string]$style = 'Regular', [string]$family = 'Segoe UI') {
  New-Object System.Drawing.Font($family, $size, [System.Drawing.FontStyle]$style)
}
function Add-Ctl($parent, [string]$type, $x, $y, $w, $h) {
  $c = New-Object "System.Windows.Forms.$type"
  $c.Location = New-Object System.Drawing.Point((P $x), (P $y))
  $c.Size = New-Object System.Drawing.Size((P $w), (P $h))
  $parent.Controls.Add($c)
  $c
}
function Set-ButtonStyle($b, $fg, $bg, $border, [single]$size = 10) {
  $b.FlatStyle = 'Flat'; $b.BackColor = $bg; $b.ForeColor = $fg; $b.Cursor = 'Hand'
  $b.FlatAppearance.BorderColor = $border; $b.FlatAppearance.BorderSize = 1
  $b.Font = New-UiFont $size 'Bold'
}
function Add-Card($y, $h, [string]$title) {
  $p = Add-Ctl $left 'Panel' 20 $y 760 $h
  $p.BackColor = $UI.Card
  $p.Tag = $UI.Line
  $p.Add_Paint({ param($sender, $ev)
    $pen = New-Object System.Drawing.Pen([System.Drawing.Color]$sender.Tag)
    $ev.Graphics.DrawRectangle($pen, 0, 0, $sender.Width - 1, $sender.Height - 1); $pen.Dispose() })
  $t = Add-Ctl $p 'Label' 14 9 400 18
  $t.Text = $title; $t.Font = New-UiFont 8.5 'Bold'; $t.ForeColor = $UI.Muted
  $p
}

# ---------- window ----------
$form = New-Object System.Windows.Forms.Form
$form.Text = 'iPhone Backup'
$form.ClientSize = New-Object System.Drawing.Size((P 1330), (P 630))
$form.StartPosition = 'CenterScreen'
$form.BackColor = $UI.Bg; $form.Font = New-UiFont 9.5

# Split pane: controls on the left, output console on the right (drag the divider or resize the window).
$split = New-Object System.Windows.Forms.SplitContainer
$split.Dock = 'Fill'; $split.Orientation = 'Vertical'; $split.FixedPanel = 'Panel1'
$split.SplitterWidth = (P 6); $split.BackColor = $UI.Line
$split.Panel1.BackColor = $UI.Bg; $split.Panel2.BackColor = $UI.Bg
$form.Controls.Add($split)
try { $split.SplitterDistance = (P 796); $split.Panel1MinSize = (P 796); $split.Panel2MinSize = (P 320) } catch {}
$left = $split.Panel1
$form.MinimumSize = New-Object System.Drawing.Size(($form.Width - (P 1330) + (P 1130)), $form.Height)
try {
  $big = New-Object IntPtr[] 1
  [void][IPB.Win]::ExtractIconEx("$env:SystemRoot\System32\imageres.dll", 42, $big, $null, 1)
  if ($big[0] -ne [IntPtr]::Zero) { $form.Icon = [System.Drawing.Icon]::FromHandle($big[0]) }
} catch {}
$tips = New-Object System.Windows.Forms.ToolTip
$tips.AutoPopDelay = 15000

$lblTitle = Add-Ctl $left 'Label' 18 12 500 36
$lblTitle.Text = 'iPhone Backup'; $lblTitle.Font = New-UiFont 18 'Bold'; $lblTitle.ForeColor = $UI.Text
$lblSub = Add-Ctl $left 'Label' 21 50 620 20
$lblSub.Text = 'iPhone  ' + [char]0x2192 + '  this PC (Steps 1-2)  ' + [char]0x2192 + '  external drive (Step 3).  Copies photos and videos; never deletes anything.'
$lblSub.ForeColor = $UI.Muted; $lblSub.Font = New-UiFont 9
$btnGuide = Add-Ctl $left 'Button' 660 18 120 32
$btnGuide.Text = 'Open guide'; Set-ButtonStyle $btnGuide $UI.Text $UI.Card $UI.Line 9.5
$tips.SetToolTip($btnGuide, 'Open the README guide in your browser.')

# --- status ---
$cardStatus = Add-Card 84 112 'STATUS'
function Add-StatusRow($y) {
  $dot = Add-Ctl $cardStatus 'Label' 14 ($y - 4) 22 26
  $dot.Text = [string][char]0x25CF; $dot.Font = New-UiFont 14; $dot.ForeColor = $UI.Gray
  $lbl = Add-Ctl $cardStatus 'Label' 38 $y 600 21
  $lbl.AutoEllipsis = $true; $lbl.ForeColor = $UI.Text; $lbl.Text = 'Checking...'
  [pscustomobject]@{ Dot = $dot; Text = $lbl }
}
$rowPhone = Add-StatusRow 34
$rowPc    = Add-StatusRow 59
$rowExt   = Add-StatusRow 84
$btnRefresh = Add-Ctl $cardStatus 'Button' 660 8 86 28
$btnRefresh.Text = 'Refresh'; Set-ButtonStyle $btnRefresh $UI.Text $UI.Card $UI.Line 9
function Set-Status($row, [string]$state, [string]$text) {
  $row.Dot.ForeColor = switch ($state) { 'ok' { $UI.Green } 'warn' { $UI.Amber } 'bad' { $UI.Red } default { $UI.Gray } }
  $row.Text.Text = $text
}

# --- where your photos go: iPhone -> PC backup folder -> external drive folder ---
$cardFolders = Add-Card 208 210 'WHERE YOUR PHOTOS GO'
function Add-Tag($y, [string]$text, $fg, $bg) {
  $t = Add-Ctl $cardFolders 'Label' 14 $y 62 26
  $t.Text = $text; $t.TextAlign = 'MiddleCenter'; $t.Font = New-UiFont 8.5 'Bold'; $t.ForeColor = $fg; $t.BackColor = $bg
}
function Add-Hint($y, [string]$text) {
  $h = Add-Ctl $cardFolders 'Label' 22 $y 720 20
  $h.Text = $text; $h.ForeColor = $UI.Muted; $h.Font = New-UiFont 9
}
# FROM: the iPhone (not a folder - found automatically)
Add-Tag 32 'FROM' $UI.Text $UI.GraySoft
$lblFromName = Add-Ctl $cardFolders 'Label' 84 35 60 22
$lblFromName.Text = 'iPhone'; $lblFromName.Font = New-UiFont 10 'Bold'; $lblFromName.ForeColor = $UI.Text
$lblFromNote = Add-Ctl $cardFolders 'Label' 142 36 600 20
$lblFromNote.Text = "found automatically when it's plugged in and unlocked (nothing to choose)"
$lblFromNote.ForeColor = $UI.Muted; $lblFromNote.Font = New-UiFont 9
# TO: PC backup folder
Add-Hint 62 ([string][char]0x2193 + '   Step 1 copies the photos and videos into your PC backup folder (on this computer):')
Add-Tag 86 'TO' $UI.Green $UI.GreenSoft
$tbPc = Add-Ctl $cardFolders 'TextBox' 84 86 510 26
$tbPc.Text = $settings.PcFolder; $tbPc.Font = New-UiFont 10
$btnPcBrowse = Add-Ctl $cardFolders 'Button' 602 84 76 30; $btnPcBrowse.Text = 'Browse...'
$btnPcOpen   = Add-Ctl $cardFolders 'Button' 684 84 62 30; $btnPcOpen.Text = 'Open'
# THEN TO: external drive folder
Add-Hint 122 ([string][char]0x2193 + '   Step 3 copies the PC backup folder to your external drive (a second copy):')
Add-Tag 146 'THEN TO' $UI.Blue $UI.BlueSoft
$tbExt = Add-Ctl $cardFolders 'TextBox' 84 146 510 26
$tbExt.Text = $settings.ExtFolder; $tbExt.Font = New-UiFont 10
$btnExtBrowse = Add-Ctl $cardFolders 'Button' 602 144 76 30; $btnExtBrowse.Text = 'Browse...'
$btnExtOpen   = Add-Ctl $cardFolders 'Button' 684 144 62 30; $btnExtOpen.Text = 'Open'
$lblOnlyPc = Add-Ctl $cardFolders 'Label' 14 182 730 20
$lblOnlyPc.Text = "Only copying from the iPhone to this PC? You just need the TO folder. The external drive is only used by Step 3."
$lblOnlyPc.ForeColor = $UI.Muted; $lblOnlyPc.Font = New-UiFont 8.5 'Italic'
foreach ($b in $btnPcBrowse, $btnPcOpen, $btnExtBrowse, $btnExtOpen) { Set-ButtonStyle $b $UI.Text $UI.Card $UI.Line 9 }

# --- actions ---
$cardActions = Add-Card 430 122 'ACTIONS'
$btnCopy   = Add-Ctl $cardActions 'Button' 14 34 178 42;  $btnCopy.Text   = '1  Copy from iPhone'
$btnVerify = Add-Ctl $cardActions 'Button' 200 34 150 42; $btnVerify.Text = '2  Check backup'
$btnExt    = Add-Ctl $cardActions 'Button' 358 34 196 42; $btnExt.Text    = '3  Update external drive'
$btnAll    = Add-Ctl $cardActions 'Button' 562 34 108 42; $btnAll.Text    = 'Run all 3'
$btnStop   = Add-Ctl $cardActions 'Button' 678 34 68 42;  $btnStop.Text   = 'Stop'
Set-ButtonStyle $btnCopy   $UI.Green  $UI.GreenSoft  $UI.Green
Set-ButtonStyle $btnVerify $UI.Violet $UI.VioletSoft $UI.Violet
Set-ButtonStyle $btnExt    $UI.Blue   $UI.BlueSoft   $UI.Blue
Set-ButtonStyle $btnAll    ([System.Drawing.Color]::White) $UI.Text $UI.Text
Set-ButtonStyle $btnStop   $UI.Red    $UI.Card       $UI.Red
$cbPreview = Add-Ctl $cardActions 'CheckBox' 16 86 700 24
$cbPreview.Text = "Preview only: show what would be copied, but don't copy anything"
$cbPreview.ForeColor = $UI.Text
$tips.SetToolTip($btnCopy,   "Copies photos and videos from the iPhone into the PC backup folder.`nSkips files that are already there. Never deletes anything.")
$tips.SetToolTip($btnVerify, "Checks that every file on the iPhone is in the PC backup folder`nwith the exact same size. Read-only.")
$tips.SetToolTip($btnExt,    "Copies new files from the PC backup folder to the external drive folder,`nthen checks every file. Never deletes anything on the drive.")
$tips.SetToolTip($btnAll,    "Runs Steps 1, 2 and 3 in order. Stops early if a step has a problem.")
$tips.SetToolTip($btnStop,   "Stops the running step. Anything half-copied is fixed automatically next time.")

# --- result banner (left) ---
$banner = Add-Ctl $left 'Label' 20 564 760 48
$banner.Font = New-UiFont 11 'Bold'; $banner.TextAlign = 'MiddleLeft'
$banner.Padding = New-Object System.Windows.Forms.Padding((P 14), 0, (P 10), 0)
$banner.AutoEllipsis = $true

# --- output console (right) ---
$conWrap = New-Object System.Windows.Forms.Panel
$conWrap.Dock = 'Fill'; $conWrap.BackColor = $UI.Bg
$conWrap.Padding = New-Object System.Windows.Forms.Padding((P 8), (P 16), (P 18), (P 18))
$split.Panel2.Controls.Add($conWrap)
$conBody = New-Object System.Windows.Forms.Panel
$conBody.Dock = 'Fill'; $conBody.BackColor = $UI.CodeBg
$conBody.Padding = New-Object System.Windows.Forms.Padding((P 12), (P 10), (P 2), (P 8))
$conHead = New-Object System.Windows.Forms.Panel
$conHead.Dock = 'Top'; $conHead.Height = (P 40); $conHead.BackColor = $UI.ConHead
$conWrap.Controls.Add($conBody); $conWrap.Controls.Add($conHead)   # add Fill first, then Top
$conTitle = New-Object System.Windows.Forms.Label
$conTitle.Text = '>_  OUTPUT'; $conTitle.AutoSize = $true; $conTitle.ForeColor = $UI.ConHeadText
$conTitle.Font = New-UiFont 9.5 'Bold' 'Consolas'; $conTitle.Location = New-Object System.Drawing.Point((P 12), (P 11))
$conHead.Controls.Add($conTitle)
$conBtns = New-Object System.Windows.Forms.FlowLayoutPanel
$conBtns.Dock = 'Right'; $conBtns.FlowDirection = 'RightToLeft'; $conBtns.WrapContents = $false
$conBtns.Width = (P 160); $conBtns.Padding = New-Object System.Windows.Forms.Padding(0, (P 6), (P 6), 0)
$conHead.Controls.Add($conBtns)
$btnClear = New-Object System.Windows.Forms.Button; $btnClear.Text = 'Clear'
$btnCopyLog = New-Object System.Windows.Forms.Button; $btnCopyLog.Text = 'Copy'
foreach ($b in $btnClear, $btnCopyLog) {
  $b.Size = New-Object System.Drawing.Size((P 64), (P 28)); $b.Margin = New-Object System.Windows.Forms.Padding((P 4), 0, 0, 0)
  Set-ButtonStyle $b $UI.ConHeadText $UI.ConHead $UI.ConLine 8.5
  $conBtns.Controls.Add($b)
}
$tips.SetToolTip($btnCopyLog, 'Copy everything in the output to the clipboard.')
$tips.SetToolTip($btnClear, 'Clear the output.')
$tbLog = New-Object System.Windows.Forms.TextBox
$tbLog.Dock = 'Fill'; $tbLog.Multiline = $true; $tbLog.ReadOnly = $true; $tbLog.ScrollBars = 'Vertical'; $tbLog.WordWrap = $true
$tbLog.BackColor = $UI.CodeBg; $tbLog.ForeColor = $UI.CodeText; $tbLog.BorderStyle = 'None'
$tbLog.Font = New-UiFont 9.5 'Regular' 'Consolas'
$tbLog.Text = "Output from each step appears here.`r`n"
$conBody.Controls.Add($tbLog)

function Show-Banner([string]$state, [string]$text) {
  switch ($state) {
    'ok'   { $banner.BackColor = $UI.GreenSoft;  $banner.ForeColor = $UI.Green }
    'warn' { $banner.BackColor = $UI.AmberSoft;  $banner.ForeColor = $UI.Amber }
    'bad'  { $banner.BackColor = $UI.RedSoft;    $banner.ForeColor = $UI.Red }
    'run'  { $banner.BackColor = $UI.BlueSoft;   $banner.ForeColor = $UI.Blue }
    'info' { $banner.BackColor = $UI.VioletSoft; $banner.ForeColor = $UI.Violet }
    default { $banner.BackColor = $UI.GraySoft;  $banner.ForeColor = $UI.Muted }
  }
  $banner.Text = $text
  $tips.SetToolTip($banner, $text)
}
Show-Banner 'idle' 'Ready. Plug in and unlock the iPhone, then click Step 1 (or Run all 3).'

# ---------- helpers ----------
$shell = New-Object -ComObject Shell.Application
function Save-Settings {
  try { @{ PcFolder = $tbPc.Text.Trim(); ExtFolder = $tbExt.Text.Trim() } | ConvertTo-Json | Set-Content -LiteralPath $settingsFile -Encoding UTF8 } catch {}
}
function Format-Size([double]$b) { if ($b -ge 1TB) { '{0:N1} TB' -f ($b / 1TB) } else { '{0:N0} GB' -f ($b / 1GB) } }
function Get-Root([string]$path) { try { [IO.Path]::GetPathRoot($path) } catch { $null } }
function Get-FreeSpace([string]$path) {
  try {
    $root = Get-Root $path
    if (-not $root -or -not (Test-Path -LiteralPath $root)) { return $null }
    ([IO.DriveInfo]::new($root)).AvailableFreeSpace
  } catch { $null }
}
function Update-Status {
  $name = $null
  try { $it = @($shell.Namespace(17).Items()) | Where-Object { $_.Name -match 'iPhone' } | Select-Object -First 1; if ($it) { $name = $it.Name } } catch {}
  if ($name) { Set-Status $rowPhone 'ok' "iPhone: connected ($name). Keep it unlocked while copying." }
  else       { Set-Status $rowPhone 'bad' 'iPhone: not found. Plug it in, unlock it, and tap Trust if it asks.' }

  foreach ($pair in @(@($rowPc, $tbPc.Text.Trim(), 'PC backup folder'), @($rowExt, $tbExt.Text.Trim(), 'External drive'))) {
    $row = $pair[0]; $path = $pair[1]; $what = $pair[2]
    if (-not $path) { Set-Status $row 'bad' "${what}: no folder chosen. Click Browse..."; continue }
    $free = Get-FreeSpace $path
    $root = Get-Root $path
    if ($null -eq $free)                  { Set-Status $row 'bad'  "${what}: drive $root is not connected." }
    elseif (Test-Path -LiteralPath $path) { Set-Status $row 'ok'   ("{0}: ready  ({1}, {2} free)" -f $what, $root, (Format-Size $free)) }
    else                                  { Set-Status $row 'warn' ("{0}: drive {1} connected; the folder will be created  ({2} free)" -f $what, $root, (Format-Size $free)) }
  }
}
function Add-Log([string]$s) { $tbLog.AppendText($s) }
function Set-Busy([bool]$busy) {
  foreach ($c in $btnCopy, $btnVerify, $btnExt, $btnAll, $btnPcBrowse, $btnExtBrowse, $tbPc, $tbExt, $cbPreview) { $c.Enabled = -not $busy }
  $btnStop.Enabled = $busy
}
function Q([string]$s) { "'" + ($s -replace "'", "''") + "'" }
function Open-Folder([string]$path) {
  if ($path -and (Test-Path -LiteralPath $path)) { Start-Process explorer.exe -ArgumentList ('"{0}"' -f $path.TrimEnd('\')) }
  else { [void][System.Windows.Forms.MessageBox]::Show("This folder doesn't exist yet:`n$path", 'iPhone Backup', 'OK', 'Information') }
}
function Select-Folder($tb, [string]$desc) {
  $d = New-Object System.Windows.Forms.FolderBrowserDialog
  $d.Description = $desc; $d.ShowNewFolderButton = $true
  if ($tb.Text -and (Test-Path -LiteralPath $tb.Text)) { $d.SelectedPath = $tb.Text }
  if ($d.ShowDialog($form) -eq 'OK') { $tb.Text = $d.SelectedPath; Save-Settings; Update-Status }
}

# ---------- running a step ----------
$script:proc = $null; $script:run = $null; $script:queue = @(); $script:stopped = $false; $script:runAll = $false; $script:allOk = $true
$pollTimer = New-Object System.Windows.Forms.Timer; $pollTimer.Interval = 500

function Start-Step([string]$key) {
  $pc = $tbPc.Text.Trim(); $ext = $tbExt.Text.Trim()
  $scriptPath = Join-Path $here $scripts[$key]
  $problem = $null
  if (-not (Test-Path -LiteralPath $scriptPath)) { $problem = "Can't find $($scripts[$key]) next to this app." }
  elseif (-not $pc) { $problem = 'Choose a PC backup folder first.' }
  elseif ($null -eq (Get-FreeSpace $pc)) { $problem = "The PC backup folder's drive ($(Get-Root $pc)) isn't connected." }
  elseif ($key -eq 'ext' -and -not $ext) { $problem = 'Choose an external drive folder first.' }
  elseif ($key -eq 'ext' -and $null -eq (Get-FreeSpace $ext)) { $problem = "The external drive ($(Get-Root $ext)) isn't plugged in." }
  elseif ($key -eq 'ext' -and -not (Test-Path -LiteralPath $pc)) { $problem = "The PC backup folder doesn't exist yet. Run Step 1 first." }
  elseif ($key -eq 'ext' -and $pc.TrimEnd('\') -ieq $ext.TrimEnd('\')) { $problem = 'The PC backup folder and the external drive folder are the same. Pick a different one.' }
  if ($problem) {
    Show-Banner 'bad' $problem; Add-Log "`r`n>>> $problem`r`n"
    $script:queue = @(); $script:runAll = $false; Set-Busy $false; return
  }

  $preview = $cbPreview.Checked
  switch ($key) {
    'copy'   { $a = "-Dest $(Q $pc)"; if ($preview) { $a += ' -DryRun' } }
    'verify' { $a = "-Dest $(Q $pc)" }
    'ext'    { $a = "-Source $(Q $pc) -Dest $(Q $ext)"; if ($preview) { $a += ' -CheckOnly' } }
  }
  $log = Join-Path $env:TEMP ('iphone-backup-{0}-{1:yyyyMMdd-HHmmss}.log' -f $key, (Get-Date))
  $L = Q $log
  $cmd = "try { & $(Q $scriptPath) $a *>&1 | ForEach-Object { Add-Content -LiteralPath $L -Value ([string]`$_) -Encoding UTF8 } } " +
         "catch { Add-Content -LiteralPath $L -Value ('ERROR: ' + `$_.Exception.Message) -Encoding UTF8 }"
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = 'powershell.exe'
  $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -STA -EncodedCommand ' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
  $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true

  $script:stopped = $false
  $script:run = @{ Key = $key; Log = $log; Pos = [int64]0; Start = (Get-Date); All = (New-Object System.Text.StringBuilder)
                   Dec = [System.Text.Encoding]::UTF8.GetDecoder(); Preview = $preview }
  Set-Busy $true
  Add-Log ("`r`n{0}`r`nPS> {1}{2}   [{3:HH:mm:ss}]`r`n" -f ([string][char]0x2500 * 48), $titles[$key], $(if ($preview) { ' (preview)' } else { '' }), (Get-Date))
  Show-Banner 'run' "$($titles[$key]): running..."
  $script:proc = [System.Diagnostics.Process]::Start($psi)
  $pollTimer.Start()
}

function Read-NewLog {
  $r = $script:run
  if (-not $r -or -not (Test-Path -LiteralPath $r.Log)) { return }
  $n = 0
  try {
    $fs = [IO.File]::Open($r.Log, 'Open', 'Read', 'ReadWrite, Delete')
    try {
      if ($fs.Length -le $r.Pos) { return }
      [void]$fs.Seek($r.Pos, 'Begin')
      $buf = New-Object byte[] ([int]($fs.Length - $r.Pos))
      $n = $fs.Read($buf, 0, $buf.Length)
      $r.Pos += $n
    } finally { $fs.Close() }
  } catch { return }
  if ($n -le 0) { return }
  $chars = New-Object char[] ($r.Dec.GetCharCount($buf, 0, $n))
  [void]$r.Dec.GetChars($buf, 0, $n, $chars, 0)
  $t = (-join $chars).Replace([string][char]0xFEFF, '')
  [void]$r.All.Append($t)
  Add-Log ([regex]::Replace($t, "(?<!`r)`n", "`r`n"))
}

function Complete-Step {
  $r = $script:run; $key = $r.Key; $txt = $r.All.ToString(); $title = $titles[$key]
  $state = 'bad'; $msg = "${title}: something went wrong. See the log below."
  if ($script:stopped) { $state = 'warn'; $msg = "${title}: stopped. Anything half-copied gets fixed next time you run it." }
  elseif ($txt -match 'ERROR: (.+)') { $msg = "${title}: " + ($matches[1].Trim() -replace '^Exception calling "[^"]+" with "\d+" argument\(s\): ', '' -replace '^"|"$', '') }
  else {
    switch ($key) {
      'copy' {
        if ($r.Preview -and $txt -match 'Missing from PC:\s+(\d+) files, ([\d.,]+) GB') {
          $state = 'info'; $msg = "Preview: $($matches[1]) files ($($matches[2]) GB) would be copied from the iPhone. Nothing was copied."
        } elseif ($txt -match 'Copied:\s*(\d+)\s+Failed:\s*(\d+)') {
          $c = [int]$matches[1]; $f = [int]$matches[2]
          if ($f -gt 0)     { $state = 'warn'; $msg = "Copied $c files, but $f failed. Run Step 1 again to retry them." }
          elseif ($c -eq 0) { $state = 'ok';   $msg = 'Nothing new on the iPhone; the PC backup is up to date. (Expected new photos? Replug the phone and try again.)' }
          else              { $state = 'ok';   $msg = "Copied $c new files from the iPhone, 0 failed. Next: Step 2 to check." }
        }
      }
      'verify' {
        if ($txt -match 'RESULT: PASS')        { $state = 'ok';   $msg = 'PASS: every file on the iPhone is in the PC backup, same size.' }
        elseif ($txt -match 'RESULT: NOT YET') { $state = 'warn'; $msg = 'NOT YET: some files are missing or different. Run Step 1 again, then Step 2.' }
      }
      'ext' {
        if ($txt -match 'RESULT: PASS')        { $state = 'ok';   $msg = 'PASS: the external drive has everything from the PC backup.' }
        elseif ($txt -match 'RESULT: NOT YET') { $state = 'warn'; $msg = 'NOT YET: run Step 3 again. If it keeps failing, check the drive.' }
      }
    }
  }
  Add-Log ("`r`n>>> {0}`r`n" -f $msg)
  $script:proc = $null; $script:run = $null
  $good = $state -in 'ok', 'info'
  if (-not $good) { $script:allOk = $false }

  if ($script:queue.Count -gt 0 -and -not $script:stopped -and ($good -or ($r.Preview -and $state -ne 'bad'))) {
    Show-Banner $state $msg
    $next = $script:queue[0]; $script:queue = @($script:queue | Select-Object -Skip 1)
    Start-Step $next; return
  }
  if ($script:runAll -and $script:queue.Count -eq 0 -and $script:allOk -and -not $r.Preview) {
    $state = 'ok'; $msg = 'All 3 steps done: iPhone copied, backup checked (PASS), external drive up to date (PASS).'
  } elseif ($script:queue.Count -gt 0) {
    Add-Log "Run all 3 stopped here. Fix the problem above, then try again.`r`n"
  }
  Show-Banner $state $msg
  $script:queue = @(); $script:runAll = $false
  Set-Busy $false
  Update-Status
}

$pollTimer.Add_Tick({
  Read-NewLog
  if ($script:run) {
    $el = (Get-Date) - $script:run.Start
    Show-Banner 'run' ('{0}: running...   {1:hh\:mm\:ss}' -f $titles[$script:run.Key], $el)
  }
  if ($script:proc -and $script:proc.HasExited) {
    $pollTimer.Stop()
    Start-Sleep -Milliseconds 200; Read-NewLog
    Complete-Step
  }
})
function Stop-Running {
  if ($script:proc -and -not $script:proc.HasExited) {
    $script:stopped = $true; $script:queue = @()
    Start-Process -FilePath taskkill.exe -ArgumentList "/PID $($script:proc.Id) /T /F" -WindowStyle Hidden -Wait
  }
}

# ---------- built-in copy of the HTML guide ----------
# Used by "Open guide" if "README - iPhone backup.html" is missing from this folder.
# (Compressed copy of the guide as of 2026-11-26.)
$guideBackup = @'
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
'@
function Restore-Guide([string]$path) {
  $bytes = [Convert]::FromBase64String(($guideBackup -replace '\s', ''))
  $gz = New-Object IO.Compression.GZipStream((New-Object IO.MemoryStream(,$bytes)), [IO.Compression.CompressionMode]::Decompress)
  $out = New-Object IO.MemoryStream; $gz.CopyTo($out); $gz.Dispose()
  [IO.File]::WriteAllBytes($path, $out.ToArray())
}
# ---------- wire up ----------
$btnCopy.Add_Click({   $script:runAll = $false; $script:allOk = $true; Start-Step 'copy' })
$btnVerify.Add_Click({ $script:runAll = $false; $script:allOk = $true; Start-Step 'verify' })
$btnExt.Add_Click({    $script:runAll = $false; $script:allOk = $true; Start-Step 'ext' })
$btnAll.Add_Click({    $script:runAll = $true;  $script:allOk = $true; $script:queue = @('verify', 'ext'); Start-Step 'copy' })
$btnStop.Add_Click({ Stop-Running })
$btnRefresh.Add_Click({ Update-Status })
$btnClear.Add_Click({ $tbLog.Clear() })
$btnCopyLog.Add_Click({
  if ($tbLog.Text) { [System.Windows.Forms.Clipboard]::SetText($tbLog.Text); $btnCopyLog.Text = 'Copied' }
  $t2 = New-Object System.Windows.Forms.Timer; $t2.Interval = 1500
  $t2.Add_Tick({ param($sender) $btnCopyLog.Text = 'Copy'; $sender.Stop(); $sender.Dispose() }); $t2.Start()
})
$btnPcBrowse.Add_Click({  Select-Folder $tbPc  'Choose the PC backup folder (where iPhone photos and videos are copied to).' })
$btnExtBrowse.Add_Click({ Select-Folder $tbExt 'Choose the folder on the external drive (where the second copy goes).' })
$btnPcOpen.Add_Click({  Open-Folder $tbPc.Text.Trim() })
$btnExtOpen.Add_Click({ Open-Folder $tbExt.Text.Trim() })
foreach ($tb in $tbPc, $tbExt) { $tb.Add_Leave({ Save-Settings; Update-Status }) }
$btnGuide.Add_Click({
  $guide = Join-Path $here 'README - iPhone backup.html'
  if (-not (Test-Path -LiteralPath $guide)) {
    try {
      Restore-Guide $guide
      [void][System.Windows.Forms.MessageBox]::Show(
        "The guide was missing from:`n$here`n`nIt has been put back from the copy built into this app, and will open now.",
        'Guide restored', 'OK', 'Information')
    } catch {
      $guide = Join-Path $env:TEMP 'README - iPhone backup.html'
      Restore-Guide $guide
      [void][System.Windows.Forms.MessageBox]::Show(
        "The guide was missing, and it couldn't be put back in:`n$here`n`nA copy will open from a temporary folder instead.",
        'Guide restored', 'OK', 'Warning')
    }
  }
  Start-Process -FilePath $guide
})
$statusTimer = New-Object System.Windows.Forms.Timer; $statusTimer.Interval = 8000
$statusTimer.Add_Tick({ Update-Status })
$form.Add_Shown({ Set-Busy $false; Update-Status; $statusTimer.Start() })
$form.Add_FormClosing({ param($s, $e)
  if ($script:proc -and -not $script:proc.HasExited) {
    $answer = [System.Windows.Forms.MessageBox]::Show('A step is still running. Stop it and close?', 'iPhone Backup', 'YesNo', 'Warning')
    if ($answer -ne 'Yes') { $e.Cancel = $true; return }
    Stop-Running
  }
  Save-Settings
})

if (-not $env:IPB_NO_SHOW) { [void]$form.ShowDialog() }
