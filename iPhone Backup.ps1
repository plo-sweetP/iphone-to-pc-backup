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
               SkipAAE = $true; SkipLiveClips = $false     # skip iPhone edit files by default; keep Live Photo clips
               AutoUpdateCheck = $true; LastUpdateCheck = '' }
if (Test-Path -LiteralPath $settingsFile) {
  try {
    $j = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json
    if ($j.PcFolder)  { $settings.PcFolder  = $j.PcFolder }
    if ($j.ExtFolder) { $settings.ExtFolder = $j.ExtFolder }
    if ($null -ne $j.SkipAAE)         { $settings.SkipAAE         = [bool]$j.SkipAAE }
    if ($null -ne $j.SkipLiveClips)   { $settings.SkipLiveClips   = [bool]$j.SkipLiveClips }
    if ($null -ne $j.AutoUpdateCheck) { $settings.AutoUpdateCheck = [bool]$j.AutoUpdateCheck }
    if ($j.LastUpdateCheck)           { $settings.LastUpdateCheck = [string]$j.LastUpdateCheck }
  } catch {}
}

# Version: the installer writes version.ini next to the app. Copies from the ZIP or git have none.
$RepoName = 'plo-sweetP/iphone-to-pc-backup'
$AppVersion = $null
$verFile = Join-Path $here 'version.ini'
if (Test-Path -LiteralPath $verFile) {
  $m = Select-String -LiteralPath $verFile -Pattern '^\s*version\s*=\s*(\S+)' | Select-Object -First 1
  if ($m) { $AppVersion = $m.Matches[0].Groups[1].Value }
}
$IsGitCopy = Test-Path -LiteralPath (Join-Path $here '.git')
$script:lastUpdateCheck = $settings.LastUpdateCheck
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
$form.Text = if ($AppVersion) { "iPhone Backup $AppVersion" } else { 'iPhone Backup (folder copy)' }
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

$lblTitle = Add-Ctl $left 'Label' 18 12 480 36
$lblTitle.Text = 'iPhone Backup'; $lblTitle.Font = New-UiFont 18 'Bold'; $lblTitle.ForeColor = $UI.Text
$lblSub = Add-Ctl $left 'Label' 21 50 620 20
$lblSub.Text = 'iPhone  ' + [char]0x2192 + '  this PC (Steps 1-2)  ' + [char]0x2192 + '  external drive (Step 3).  Copies photos and videos; never deletes anything.'
$lblSub.ForeColor = $UI.Muted; $lblSub.Font = New-UiFont 9
$btnGuide = Add-Ctl $left 'Button' 660 18 120 32
$btnGuide.Text = 'Open guide'; Set-ButtonStyle $btnGuide $UI.Text $UI.Card $UI.Line 9.5
$tips.SetToolTip($btnGuide, 'Open the README guide in your browser.')
$btnUpdate = Add-Ctl $left 'Button' 506 18 146 32
$btnUpdate.Text = 'Check for updates'; Set-ButtonStyle $btnUpdate $UI.Text $UI.Card $UI.Line 9.5
$tips.SetToolTip($btnUpdate, $(if ($AppVersion) { "You have version $AppVersion. Click to check GitHub for a newer one." } else { 'This copy runs from a folder (not installed). Click to see how to get the latest version.' }))
$cbAutoUpdate = Add-Ctl $left 'CheckBox' 664 54 120 22
$cbAutoUpdate.Text = 'Check daily'; $cbAutoUpdate.Font = New-UiFont 8.5; $cbAutoUpdate.ForeColor = $UI.Muted
$cbAutoUpdate.Checked = $settings.AutoUpdateCheck; $cbAutoUpdate.Visible = [bool]$AppVersion
$tips.SetToolTip($cbAutoUpdate, 'Quietly check GitHub for a newer version once a day when the app opens.')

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
    @{ PcFolder = $tbPc.Text.Trim(); ExtFolder = $tbExt.Text.Trim(); SkipAAE = $cbSkipAAE.Checked; SkipLiveClips = $cbSkipLive.Checked
       AutoUpdateCheck = $cbAutoUpdate.Checked; LastUpdateCheck = [string]$script:lastUpdateCheck } |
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
UBXBUgAA
'@
function Restore-Guide([string]$path) {
  $bytes = [Convert]::FromBase64String(($guideBackup -replace '\s', ''))
  $gz = New-Object IO.Compression.GZipStream((New-Object IO.MemoryStream(,$bytes)), [IO.Compression.CompressionMode]::Decompress)
  $out = New-Object IO.MemoryStream; $gz.CopyTo($out); $gz.Dispose()
  [IO.File]::WriteAllBytes($path, $out.ToArray())
}
# ---------- updates ----------
# Installed copies compare version.ini with the latest GitHub release and can install it.
# Folder copies linked to GitHub can update with git; other folder copies link to the download.
function Ask-User([string]$text, [string]$buttons = 'YesNo', [string]$icon = 'Question') {
  [string][System.Windows.Forms.MessageBox]::Show($text, 'iPhone Backup', $buttons, $icon)
}
function Get-VersionObj([string]$s) { try { [version]($s.Trim().TrimStart('v', 'V')) } catch { $null } }
function Reset-UpdateButton {
  $script:newRelease = $null; $btnUpdate.Enabled = $true
  $btnUpdate.Text = 'Check for updates'; Set-ButtonStyle $btnUpdate $UI.Text $UI.Card $UI.Line 9.5
}
function Restart-App {
  Start-Process powershell.exe -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "{0}"' -f (Join-Path $here 'iPhone Backup.ps1'))
  $form.Close()
}
$script:updateJob = $null; $script:updateManual = $false; $script:newRelease = $null
$updateTimer = New-Object System.Windows.Forms.Timer; $updateTimer.Interval = 500

function Start-UpdateCheck([bool]$manual) {
  if ($script:updateJob) { return }
  $script:updateManual = $manual
  if (-not $AppVersion) { if ($manual) { Update-FolderCopy }; return }
  if ($manual) { $btnUpdate.Text = 'Checking...'; $btnUpdate.Enabled = $false }
  # Ask GitHub in the background so the window never freezes.
  $script:updateJob = Start-Job -ArgumentList $RepoName -ScriptBlock {
    param($repo)
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $r = Invoke-RestMethod "https://api.github.com/repos/$repo/releases/latest" -Headers @{ 'User-Agent' = 'iPhone-Backup-app' } -TimeoutSec 20
    $a = $r.assets | Where-Object { $_.name -eq 'iPhoneBackupSetup.exe' } | Select-Object -First 1
    [pscustomobject]@{ Tag = [string]$r.tag_name; Page = [string]$r.html_url; Url = [string]$a.browser_download_url; Size = [int64]$a.size; Digest = [string]$a.digest }
  }
  $updateTimer.Start()
}
$updateTimer.Add_Tick({
  $j = $script:updateJob
  if (-not $j -or $j.State -in 'Running', 'NotStarted') { return }
  $updateTimer.Stop()
  $result = $null; $err = $null
  try { $result = Receive-Job $j -ErrorAction Stop | Select-Object -Last 1 } catch { $err = $_.Exception.Message }
  Remove-Job $j -Force -ErrorAction SilentlyContinue; $script:updateJob = $null
  Complete-UpdateCheck $result $err
})
function Complete-UpdateCheck($r, $err) {
  $btnUpdate.Enabled = $true
  $busy = [bool]$script:proc   # never cover a running step's banner
  if ($err -or -not $r -or -not $r.Tag) {
    Reset-UpdateButton
    if ($script:updateManual -and -not $busy) { Show-Banner 'warn' "Couldn't check for updates. Check the internet connection and try again." }
    return
  }
  $script:lastUpdateCheck = (Get-Date).ToString('o'); Save-Settings
  $latest = Get-VersionObj $r.Tag; $mine = Get-VersionObj $AppVersion
  if ($latest -and $mine -and $latest -gt $mine -and $r.Url) {
    $script:newRelease = $r
    $btnUpdate.Text = "Update to $latest"; Set-ButtonStyle $btnUpdate ([System.Drawing.Color]::White) $UI.Green $UI.Green 9.5
    $tips.SetToolTip($btnUpdate, "Version $latest is available (you have $mine). Click to install it; your settings are kept.")
    if (-not $busy) { Show-Banner 'info' "Version $latest is available (you have $mine). Click 'Update to $latest' at the top to install it." }
  } else {
    Reset-UpdateButton
    if ($script:updateManual -and -not $busy) { Show-Banner 'ok' "You have the latest version ($mine)." }
  }
}

function Install-Update {
  $r = $script:newRelease; if (-not $r) { return }
  if ($script:proc) { [void](Ask-User 'A step is running. Wait for it to finish (or click Stop), then update.' 'OK' 'Information'); return }
  $answer = Ask-User ("Update iPhone Backup to version {0} now?`n`nThe update downloads from GitHub, the app closes, the new version installs, and the app opens again. Your folders and settings are kept." -f $r.Tag.TrimStart('v'))
  if ($answer -ne 'Yes') { return }
  # Only accept the installer from this project's GitHub releases.
  if ($r.Url -notmatch ('^https://github\.com/' + [regex]::Escape($RepoName) + '/releases/download/')) { Show-Banner 'bad' 'The update link looks wrong, so it was not downloaded.'; return }
  Show-Banner 'run' ("Downloading version {0}..." -f $r.Tag.TrimStart('v')); $btnUpdate.Enabled = $false
  [System.Windows.Forms.Application]::DoEvents()
  $file = Join-Path $env:TEMP ('iPhoneBackupSetup-{0}.exe' -f $r.Tag)
  try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $ProgressPreference = 'SilentlyContinue'
    Invoke-WebRequest -Uri $r.Url -OutFile $file -UseBasicParsing -TimeoutSec 300
  } catch { Show-Banner 'bad' "The update couldn't be downloaded. Check the internet connection and try again."; Reset-UpdateButton; return }
  # Make sure it's the complete, unchanged file GitHub published.
  $problem = $null
  if ($r.Size -and (Get-Item -LiteralPath $file).Length -ne $r.Size) { $problem = 'The download was incomplete.' }
  elseif ($r.Digest -like 'sha256:*' -and (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $r.Digest.Substring(7).ToUpper()) { $problem = "The download didn't match GitHub's fingerprint." }
  if ($problem) { Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue; Show-Banner 'bad' "$problem Nothing was installed; try again."; Reset-UpdateButton; return }
  Show-Banner 'run' 'Installing the update. The app will open again in a moment...'; [System.Windows.Forms.Application]::DoEvents()
  # The setup log goes to %TEMP%\iPhoneBackup-update.log, handy if an update ever goes wrong.
  Start-Process -FilePath $file -ArgumentList ('/SILENT /SUPPRESSMSGBOXES /NORESTART /UPDATE=1 /LOG="{0}"' -f (Join-Path $env:TEMP 'iPhoneBackup-update.log'))
  $form.Close()
}

function Update-FolderCopy {
  # This copy wasn't installed with the installer (no version.ini).
  if ($IsGitCopy -and (Get-Command git -ErrorAction SilentlyContinue)) {
    if ($script:proc) { [void](Ask-User 'A step is running. Wait for it to finish (or click Stop), then update.' 'OK' 'Information'); return }
    Show-Banner 'run' 'Checking GitHub for changes...'; [System.Windows.Forms.Application]::DoEvents()
    $env:GIT_TERMINAL_PROMPT = '0'
    Push-Location -LiteralPath $here
    try {
      git fetch --quiet origin 2>$null
      $behind = [int](git rev-list --count 'HEAD..@{u}' 2>$null)
      $dirty = @(git status --porcelain --untracked-files=no 2>$null)
    } finally { Pop-Location }
    if ($behind -le 0) { Show-Banner 'ok' 'This folder is up to date with GitHub.'; return }
    if ($dirty.Count) { Show-Banner 'warn' "GitHub has $behind newer change(s), but this folder has its own edits. Update it with git yourself."; return }
    if ((Ask-User "GitHub has $behind newer change(s). Update this folder now? The app will reopen.") -ne 'Yes') { Show-Banner 'idle' 'Update skipped.'; return }
    Push-Location -LiteralPath $here
    try { $out = git pull --ff-only --quiet origin 2>&1; $ok = ($LASTEXITCODE -eq 0) } finally { Pop-Location }
    if ($ok) { Restart-App } else { Show-Banner 'bad' "The update with git didn't work: $out" }
  } else {
    $answer = Ask-User "This copy runs from a folder and wasn't installed, so it can't update itself.`n`nOpen the download page for the latest installer? (Installed copies can update with one click.)"
    if ($answer -eq 'Yes') { Start-Process "https://github.com/$RepoName/releases/latest" }
  }
}

# ---------- wire up ----------
$btnUpdate.Add_Click({ if ($script:newRelease) { Install-Update } else { Start-UpdateCheck $true } })
$cbAutoUpdate.Add_CheckedChanged({ Save-Settings })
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
$form.Add_Shown({
  Set-Busy $false; Update-Status; $statusTimer.Start()
  # Remove installers left over from earlier in-app updates.
  Get-ChildItem -LiteralPath $env:TEMP -Filter 'iPhoneBackupSetup-v*.exe' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
  # Quiet daily check for installed copies.
  if ($AppVersion -and $cbAutoUpdate.Checked) {
    $last = [datetime]::MinValue; [void][datetime]::TryParse([string]$script:lastUpdateCheck, [ref]$last)
    if (((Get-Date) - $last).TotalHours -ge 20) { Start-UpdateCheck $false }
  }
})
$form.Add_FormClosing({ param($s, $e)
  if ($script:proc -and -not $script:proc.HasExited) {
    $answer = [System.Windows.Forms.MessageBox]::Show('A step is still running. Stop it and close?', 'iPhone Backup', 'YesNo', 'Warning')
    if ($answer -ne 'Yes') { $e.Cancel = $true; return }
    Stop-Running
  }
  Save-Settings
})

if (-not $env:IPB_NO_SHOW) { [void]$form.ShowDialog() }
