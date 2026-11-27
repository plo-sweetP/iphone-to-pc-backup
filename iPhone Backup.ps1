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
# Defaults for a first run: "iPhone Photos" in your Pictures folder, and no external drive folder yet.
$settings = @{ PcFolder = (Join-Path ([Environment]::GetFolderPath('MyPictures')) 'iPhone Photos'); ExtFolder = '' }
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
  ConStrip = Col '#151B26'; BarGreen = Col '#4ADE80'; BarBlue = Col '#7AA2FF'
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
$btnRefresh = Add-Ctl $cardStatus 'Button' 660 5 86 26
$btnRefresh.Text = 'Refresh'; Set-ButtonStyle $btnRefresh $UI.Text $UI.Card $UI.Line 9
# Shown only when Apple's iPhone software is missing (Windows needs it to see an iPhone).
$btnGetApple = Add-Ctl $cardStatus 'Button' 560 33 186 26
$btnGetApple.Text = 'Get Apple Devices (free)'; Set-ButtonStyle $btnGetApple $UI.Amber $UI.AmberSoft $UI.Amber 9
$btnGetApple.Visible = $false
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
# Progress strip pinned under the console: current folder + overall progress.
$strip = New-Object System.Windows.Forms.Panel
$strip.Dock = 'Bottom'; $strip.Height = (P 84); $strip.BackColor = $UI.ConStrip; $strip.Visible = $false
$strip.Padding = New-Object System.Windows.Forms.Padding((P 12), (P 10), (P 12), (P 10))
function New-StripRow {
  $row = New-Object System.Windows.Forms.Panel; $row.Dock = 'Top'; $row.Height = (P 22); $row.BackColor = $UI.ConStrip
  $l = New-Object System.Windows.Forms.Label; $l.Dock = 'Fill'; $l.TextAlign = 'MiddleLeft'; $l.AutoEllipsis = $true
  $l.ForeColor = $UI.CodeText; $l.Font = New-UiFont 9 'Regular' 'Consolas'
  $rt = New-Object System.Windows.Forms.Label; $rt.Dock = 'Right'; $rt.AutoSize = $true; $rt.TextAlign = 'MiddleRight'
  $rt.ForeColor = $UI.ConHeadText; $rt.Font = New-UiFont 9 'Regular' 'Consolas'; $rt.Padding = New-Object System.Windows.Forms.Padding(0, (P 3), 0, 0)
  $row.Controls.Add($l); $row.Controls.Add($rt)
  [pscustomobject]@{ Row = $row; Left = $l; Right = $rt }
}
function New-StripBar($color) {
  $b = New-Object System.Windows.Forms.Panel; $b.Dock = 'Top'; $b.Height = (P 8)
  $b.Tag = @{ V = 0.0; Fill = $color; Track = $UI.ConLine }
  $b.Add_Paint({ param($sender, $ev)
    $d = $sender.Tag
    $tb = New-Object System.Drawing.SolidBrush($d.Track); $ev.Graphics.FillRectangle($tb, 0, 0, $sender.Width, $sender.Height); $tb.Dispose()
    $w = [int]($sender.Width * [math]::Max(0.0, [math]::Min(1.0, [double]$d.V)))
    if ($w -gt 0) { $fb = New-Object System.Drawing.SolidBrush($d.Fill); $ev.Graphics.FillRectangle($fb, 0, 0, $w, $sender.Height); $fb.Dispose() } })
  $b
}
function Set-StripBar($b, [double]$v) { $b.Tag.V = $v; $b.Invalidate() }
$row1 = New-StripRow; $bar1 = New-StripBar $UI.BarGreen
$row2 = New-StripRow; $bar2 = New-StripBar $UI.BarBlue
$stripGap = New-Object System.Windows.Forms.Panel; $stripGap.Dock = 'Top'; $stripGap.Height = (P 6); $stripGap.BackColor = $UI.ConStrip
# Docked controls stack in reverse order of adding: bottom row first, top row last.
foreach ($c in $bar2, $row2.Row, $stripGap, $bar1, $row1.Row) { $strip.Controls.Add($c) }
$row2.Left.Text = 'Overall'

$conWrap.Controls.Add($conBody); $conWrap.Controls.Add($strip); $conWrap.Controls.Add($conHead); $conWrap.Controls.Add($bannerGap); $conWrap.Controls.Add($banner)

$dot = ' ' + [char]0x00B7 + ' '
function Format-Bytes([double]$b) { if ($b -ge 1GB) { '{0:N1} GB' -f ($b / 1GB) } else { '{0:N0} MB' -f ($b / 1MB) } }
# "7.4 / 44.7 GB" when both are GB; otherwise each with its own unit ("212 MB / 1.2 GB")
function Format-BytePair([double]$done, [double]$total) {
  if ($done -ge 1GB -and $total -ge 1GB) { '{0:N1} / {1:N1} GB' -f ($done / 1GB), ($total / 1GB) }
  else { (Format-Bytes $done) + ' / ' + (Format-Bytes $total) }
}
function Format-TimeLeft([double]$sec) {
  if ($sec -lt 60) { '<1 min left' }
  elseif ($sec -lt 3600) { '~{0} min left' -f [math]::Ceiling($sec / 60) }
  else { '~{0} h {1} min left' -f [math]::Floor($sec / 3600), [math]::Round(($sec % 3600) / 60) }
}
function Reset-Strip([string]$title) {
  $strip.Visible = $true
  $row1.Left.Text = "${title}: getting ready..."; $row1.Right.Text = ''; $row2.Right.Text = ''
  Set-StripBar $bar1 0; Set-StripBar $bar2 0
}
function Update-Progress($p) {
  if (-not $strip.Visible) { $strip.Visible = $true }
  $verb = switch ($p.stage) { 'check' { 'Checking' } 'ext' { 'To drive:' } default { 'Copying' } }
  if ($script:run) { $script:run.Cur = if ($p.cur) { '{0} ({1})' -f $p.cur, (Format-Bytes $p.curb) } else { '' } }
  $row1.Left.Text = '{0} {1}  ({2} of {3})' -f $verb, $p.folder, $p.fi, $p.fn
  $tips.SetToolTip($row1.Left, ('{0} folder {1} ({2} of {3} folders)' -f $verb, $p.folder, $p.fi, $p.fn))
  if ($p.fbt -gt 0) {
    $row1.Right.Text = ('{0:N0} / {1:N0} files' -f $p.fd, $p.ft) + ' (' + (Format-BytePair $p.fbd $p.fbt) + ')'
    Set-StripBar $bar1 ($p.fbd / $p.fbt)
  } else {
    $row1.Right.Text = '{0:N0} / {1:N0} files' -f $p.fd, $p.ft
    Set-StripBar $bar1 $(if ($p.ft -gt 0) { $p.fd / $p.ft } else { 0 })
  }
  $frac = if ($p.obt -gt 0) { $p.obd / $p.obt } elseif ($p.ot -gt 0) { $p.od / $p.ot } else { 0 }
  $countText = '{0:N0} / {1:N0} files' -f $p.od, $p.ot
  if ($p.stage -eq 'check') { $countText += ' checked' }
  if ($p.obt -gt 0) { $countText += ' (' + (Format-BytePair $p.obd $p.obt) + ')' }   # data done / total, like the folder line
  $parts = @($countText, ('{0}%' -f [math]::Floor($frac * 100)))
  # Time left, from the copy speed since the first progress message of this step.
  $r = $script:run; $done = if ($p.obt -gt 0) { [double]$p.obd } else { [double]$p.od }; $total = if ($p.obt -gt 0) { [double]$p.obt } else { [double]$p.ot }
  if ($r) {
    if (-not $r.P0) { $r.P0 = @{ T = Get-Date; D = $done } }
    else {
      $el = ((Get-Date) - $r.P0.T).TotalSeconds; $dd = $done - $r.P0.D
      # Wait a minute before estimating: early files (a mix of small photos and big videos) give a poor guess.
      if ($el -gt 60 -and $dd -gt 0 -and $done -lt $total) { $parts += Format-TimeLeft (($total - $done) / ($dd / $el)) }
    }
  }
  $row2.Right.Text = $parts -join $dot
  # Show the "Overall" label only when there's room for it next to the numbers.
  $row2.Left.Text = 'Overall'
  if ($row2.Left.PreferredWidth + $row2.Right.PreferredWidth + (P 8) -gt $row2.Row.ClientSize.Width) { $row2.Left.Text = '' }
  Set-StripBar $bar2 $frac
}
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
# Apple's "Apple Devices" app (or iTunes) provides the driver Windows needs to see an iPhone.
$appleStoreLink = 'ms-windows-store://pdp/?ProductId=9NP83LWLPZ9K'
$appleWebLink   = 'https://apps.microsoft.com/detail/9NP83LWLPZ9K'
function Test-AppleSoftware {
  try {
    if (Get-AppxPackage -Name 'AppleInc.AppleDevices' -ErrorAction SilentlyContinue) { return $true }
    if (Get-AppxPackage -Name 'AppleInc.iTunes' -ErrorAction SilentlyContinue) { return $true }
    if (Get-Service -Name 'Apple Mobile Device Service' -ErrorAction SilentlyContinue) { return $true }   # desktop iTunes
    return $false
  } catch { return $true }   # if the check itself fails, don't nag
}
$script:appleOk = $null
function Update-Status {
  $name = $null
  try { $it = @($shell.Namespace(17).Items()) | Where-Object { $_.Name -match 'iPhone' } | Select-Object -First 1; if ($it) { $name = $it.Name } } catch {}
  if ($null -eq $script:appleOk) { $script:appleOk = Test-AppleSoftware }   # checked once; Refresh checks again
  $needApple = (-not $name) -and (-not $script:appleOk)
  $btnGetApple.Visible = $needApple
  $rowPhone.Text.Width = if ($needApple) { (P 516) } else { (P 600) }
  if ($name)          { Set-Status $rowPhone 'ok' "iPhone: connected ($name). Keep it unlocked while copying." }
  elseif ($needApple) { Set-Status $rowPhone 'warn' "iPhone: not found. Windows needs Apple's free Apple Devices app to see it." }
  else                { Set-Status $rowPhone 'bad' 'iPhone: not found. Plug it in, unlock it, and tap Trust if it asks.' }
  $tips.SetToolTip($rowPhone.Text, $rowPhone.Text.Text)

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
  $psi.EnvironmentVariables['IPB_PROGRESS'] = '1'   # ask the script for progress-bar messages

  $script:stopped = $false
  $script:run = @{ Key = $key; Log = $log; Pos = [int64]0; Start = (Get-Date); All = (New-Object System.Text.StringBuilder)
                   Dec = [System.Text.Encoding]::UTF8.GetDecoder(); Preview = $preview; Partial = ''; P0 = $null }
  Reset-Strip $titles[$key]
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
  # Handle whole lines only (keep a half-written last line for next time).
  $lines = ($r.Partial + $t) -split "`n"
  $r.Partial = $lines[-1]
  if ($lines.Count -gt 1) { Add-OutputLines $lines[0..($lines.Count - 2)] }
}
function Add-OutputLines($lines) {
  # Progress messages (##IPB {...}) drive the progress strip; everything else goes to the console.
  $r = $script:run; $sb = New-Object System.Text.StringBuilder
  foreach ($ln in $lines) {
    $ln = $ln.TrimEnd("`r")
    if ($ln.StartsWith('##IPB ')) { try { Update-Progress ($ln.Substring(6) | ConvertFrom-Json) } catch {}; continue }
    [void]$sb.Append($ln).Append("`r`n")
  }
  if ($sb.Length) { $s = $sb.ToString(); [void]$r.All.Append($s); Add-Log $s }
}

function Complete-Step {
  if ($script:run.Partial) { Add-OutputLines @($script:run.Partial); $script:run.Partial = '' }
  if (-not $script:run.P0) { $strip.Visible = $false }   # no progress was reported (e.g. a preview)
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
    $text = '{0}: running...   {1:hh\:mm\:ss}' -f $titles[$script:run.Key], $el
    if ($script:run.Cur) { $text += "`nNow copying " + $script:run.Cur }   # a big video can take a few minutes
    Show-Banner 'run' $text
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
$btnRefresh.Add_Click({ $script:appleOk = $null; Update-Status })
$btnGetApple.Add_Click({
  try { Start-Process $appleStoreLink } catch { Start-Process $appleWebLink }   # Store app, or the web page if the Store isn't available
  [void][System.Windows.Forms.MessageBox]::Show(
    "The Microsoft Store will open on Apple's free 'Apple Devices' app. Click Get to install it.`n`nWhen it's done, plug in the iPhone, unlock it, and click Refresh.",
    'Get Apple Devices', 'OK', 'Information')
})
$tips.SetToolTip($btnGetApple, "Opens Apple's free 'Apple Devices' app in the Microsoft Store. Windows needs it to see an iPhone.")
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
