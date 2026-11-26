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

# The window runs without a console, so show any startup error in a popup instead of closing silently.
trap {
  [void][System.Windows.Forms.MessageBox]::Show(
    ("iPhone Backup couldn't start:`n`n{0}`n`n(line {1} of {2})" -f $_.Exception.Message, $_.InvocationInfo.ScriptLineNumber, (Split-Path -Leaf $PSCommandPath)),
    'iPhone Backup', 'OK', 'Error')
  break
}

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
$form.ClientSize = New-Object System.Drawing.Size((P 1330), (P 584))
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

# --- output side (right): result banner on top, console below ---
$conWrap = New-Object System.Windows.Forms.Panel
$conWrap.Dock = 'Fill'; $conWrap.BackColor = $UI.Bg
$conWrap.Padding = New-Object System.Windows.Forms.Padding((P 8), (P 16), (P 18), (P 18))
$split.Panel2.Controls.Add($conWrap)
$conBody = New-Object System.Windows.Forms.Panel
$conBody.Dock = 'Fill'; $conBody.BackColor = $UI.CodeBg
$conBody.Padding = New-Object System.Windows.Forms.Padding((P 12), (P 10), (P 2), (P 8))
$conHead = New-Object System.Windows.Forms.Panel
$conHead.Dock = 'Top'; $conHead.Height = (P 40); $conHead.BackColor = $UI.ConHead
$banner = New-Object System.Windows.Forms.Label
$banner.Dock = 'Top'; $banner.Height = (P 58)
$banner.Font = New-UiFont 10.5 'Bold'; $banner.TextAlign = 'MiddleLeft'
$banner.Padding = New-Object System.Windows.Forms.Padding((P 14), 0, (P 10), 0)
$banner.AutoEllipsis = $false   # long messages wrap onto a second line
$bannerGap = New-Object System.Windows.Forms.Panel
$bannerGap.Dock = 'Top'; $bannerGap.Height = (P 10); $bannerGap.BackColor = $UI.Bg
# Docked controls stack in reverse order of adding: add the Fill first, then Tops from the bottom up.
$conWrap.Controls.Add($conBody); $conWrap.Controls.Add($conHead); $conWrap.Controls.Add($bannerGap); $conWrap.Controls.Add($banner)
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
