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
$settings = @{ PcFolder = (Join-Path ([Environment]::GetFolderPath('MyPictures')) 'iPhone Photos'); ExtFolder = ''
               SkipAAE = $true; SkipLiveClips = $false }   # skip iPhone edit files by default; keep Live Photo clips
if (Test-Path -LiteralPath $settingsFile) {
  try {
    $j = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json
    if ($j.PcFolder)  { $settings.PcFolder  = $j.PcFolder }
    if ($j.ExtFolder) { $settings.ExtFolder = $j.ExtFolder }
    if ($null -ne $j.SkipAAE)       { $settings.SkipAAE       = [bool]$j.SkipAAE }
    if ($null -ne $j.SkipLiveClips) { $settings.SkipLiveClips = [bool]$j.SkipLiveClips }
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
$form.ClientSize = New-Object System.Drawing.Size((P 1330), (P 610))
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
$cardActions = Add-Card 430 148 'ACTIONS'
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
$cbSkipAAE = Add-Ctl $cardActions 'CheckBox' 16 112 330 24
$cbSkipAAE.Text = 'Skip .AAE edit files (Windows can''t use them)'
$cbSkipAAE.ForeColor = $UI.Text; $cbSkipAAE.Checked = $settings.SkipAAE
$cbSkipLive = Add-Ctl $cardActions 'CheckBox' 360 112 386 24
$cbSkipLive.Text = 'Skip Live Photo motion clips (saves space)'
$cbSkipLive.ForeColor = $UI.Text; $cbSkipLive.Checked = $settings.SkipLiveClips
$tips.SetToolTip($cbSkipAAE, ".AAE files are tiny notes about edits made in the iPhone's Photos app.`nOnly Apple's Photos app can use them; your photos are copied either way.`nStep 2 leaves out the same files, so it can still say PASS.")
$tips.SetToolTip($cbSkipLive, "A Live Photo is a photo plus a 2-3 second video with the same name`n(IMG_1234.HEIC + IMG_1234.MOV). Tick this to copy only the photo.`nRegular videos are always copied. Step 2 leaves out the same clips.")
foreach ($cb in $cbSkipAAE, $cbSkipLive) { $cb.Add_CheckedChanged({ Save-Settings }) }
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
  try {
    @{ PcFolder = $tbPc.Text.Trim(); ExtFolder = $tbExt.Text.Trim(); SkipAAE = $cbSkipAAE.Checked; SkipLiveClips = $cbSkipLive.Checked } |
      ConvertTo-Json | Set-Content -LiteralPath $settingsFile -Encoding UTF8
  } catch {}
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
  foreach ($c in $btnCopy, $btnVerify, $btnExt, $btnAll, $btnPcBrowse, $btnExtBrowse, $tbPc, $tbExt, $cbPreview, $cbSkipAAE, $cbSkipLive) { $c.Enabled = -not $busy }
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

function Get-StepArgs([string]$key, [string]$pc, [string]$ext, [bool]$preview) {
  # Steps 1 and 2 get the same skip choices, so Step 2 doesn't report skipped files as missing.
  $skip = $(if ($cbSkipAAE.Checked) { ' -SkipAAE' } else { ' -SkipAAE:$false' }) + $(if ($cbSkipLive.Checked) { ' -SkipLiveClips' } else { ' -SkipLiveClips:$false' })
  switch ($key) {
    'copy'   { $a = "-Dest $(Q $pc)" + $skip; if ($preview) { $a += ' -DryRun' } }
    'verify' { $a = "-Dest $(Q $pc)" + $skip }
    'ext'    { $a = "-Source $(Q $pc) -Dest $(Q $ext)"; if ($preview) { $a += ' -CheckOnly' } }
  }
  $a
}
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
  $a = Get-StepArgs $key $pc $ext $preview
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
