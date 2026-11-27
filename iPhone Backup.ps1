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
               AutoUpdateCheck = $true; LastUpdateCheck = ''; KeepGoing = $true }
if (Test-Path -LiteralPath $settingsFile) {
  try {
    $j = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json
    if ($j.PcFolder)  { $settings.PcFolder  = $j.PcFolder }
    if ($j.ExtFolder) { $settings.ExtFolder = $j.ExtFolder }
    if ($null -ne $j.SkipAAE)         { $settings.SkipAAE         = [bool]$j.SkipAAE }
    if ($null -ne $j.SkipLiveClips)   { $settings.SkipLiveClips   = [bool]$j.SkipLiveClips }
    if ($null -ne $j.AutoUpdateCheck) { $settings.AutoUpdateCheck = [bool]$j.AutoUpdateCheck }
    if ($null -ne $j.KeepGoing)       { $settings.KeepGoing       = [bool]$j.KeepGoing }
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
$form.ClientSize = New-Object System.Drawing.Size((P 1330), (P 636))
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
$cardActions = Add-Card 430 174 'ACTIONS'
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
$cbKeepGoing = Add-Ctl $cardActions 'CheckBox' 16 138 720 24
$cbKeepGoing.Text = 'Keep going if interrupted (Step 1 retries by itself after a Windows error or a stall)'
$cbKeepGoing.ForeColor = $UI.Text; $cbKeepGoing.Checked = $settings.KeepGoing
$tips.SetToolTip($cbKeepGoing, "If Step 1 stops before finishing (a Windows error, the phone disconnecting, or no progress for a long time),`nthe app waits 30 seconds, makes sure the iPhone is there, and starts Step 1 again.`nIt picks up where it left off. Up to 10 tries per run; Stop cancels.")
foreach ($cb in $cbSkipAAE, $cbSkipLive, $cbKeepGoing) { $cb.Add_CheckedChanged({ Save-Settings }) }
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
  if ($script:run) {
    $script:run.Cur = if ($p.cur) { '{0} ({1})' -f $p.cur, (Format-Bytes $p.curb) } else { '' }
    $script:run.CurBytes = if ($p.cur) { [double]$p.curb } else { [double]0 }
  }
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
    @{ PcFolder = $tbPc.Text.Trim(); ExtFolder = $tbExt.Text.Trim(); SkipAAE = $cbSkipAAE.Checked; SkipLiveClips = $cbSkipLive.Checked; KeepGoing = $cbKeepGoing.Checked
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
  foreach ($c in $btnCopy, $btnVerify, $btnExt, $btnAll, $btnPcBrowse, $btnExtBrowse, $tbPc, $tbExt, $cbPreview, $cbSkipAAE, $cbSkipLive, $cbKeepGoing) { $c.Enabled = -not $busy }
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

# "Keep going if interrupted": Step 1 is retried by itself after an unexpected stop.
$script:retry = @{ Count = 0; Max = 10 }
$script:retryDelaySec = 30          # wait before retrying
$script:stallMinutes = 10           # no output for this long (more for a big video) = stalled
$script:retryWait = $null
$retryTimer = New-Object System.Windows.Forms.Timer; $retryTimer.Interval = 1000
function Test-PhoneReady {
  # The phone is there and its storage is showing (it isn't locked or untrusted).
  try {
    $ph = @($shell.Namespace(17).Items()) | Where-Object { $_.Name -match 'iPhone' } | Select-Object -First 1
    if (-not $ph) { return $false }
    return [bool]($ph.GetFolder.Items() | Select-Object -First 1)
  } catch { return $false }
}
function Update-RetryBanner {
  $w = $script:retryWait; if (-not $w) { return }
  if ($w.WaitingPhone) {
    Show-Banner 'warn' ("Step 1 stopped ({0}). Waiting for the iPhone: unlock it or plug it back in, and it continues by itself. Stop cancels." -f $w.Reason)
  } else {
    $left = [math]::Max(0, [int][math]::Ceiling(($w.Until - (Get-Date)).TotalSeconds))
    Show-Banner 'warn' ("Step 1 stopped unexpectedly ({0}). Trying again in {1} s (attempt {2} of {3}). Stop cancels." -f $w.Reason, $left, $script:retry.Count, $script:retry.Max)
  }
}
function Start-RetryWait([string]$reason) {
  $script:retryWait = @{ Until = (Get-Date).AddSeconds($script:retryDelaySec); Reason = $reason; WaitingPhone = $false }
  Update-RetryBanner; $retryTimer.Start()
}
$retryTimer.Add_Tick({
  $w = $script:retryWait
  if (-not $w) { $retryTimer.Stop(); return }
  if ((Get-Date) -lt $w.Until) { Update-RetryBanner; return }
  if (-not (Test-PhoneReady)) {
    if (-not $w.WaitingPhone) { Add-Log (">>> Waiting for the iPhone to be available again...`r`n") }
    $w.WaitingPhone = $true; $w.Until = (Get-Date).AddSeconds(5); Update-RetryBanner; return
  }
  $retryTimer.Stop(); $script:retryWait = $null
  Add-Log (">>> Retrying Step 1 now (attempt {0} of {1}). It picks up where it left off.`r`n" -f $script:retry.Count, $script:retry.Max)
  Start-Step 'copy' $true
})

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
function Start-Step([string]$key, [bool]$isRetry = $false) {
  if ($key -eq 'copy' -and -not $isRetry) { $script:retry.Count = 0 }   # a fresh Step 1 gets a fresh set of retries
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
                   Dec = [System.Text.Encoding]::UTF8.GetDecoder(); Preview = $preview; Partial = ''; P0 = $null
                   LastActivity = (Get-Date); Stalled = $false; CurBytes = [double]0 }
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
  $r.LastActivity = Get-Date   # for the stall watchdog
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

  # Keep going: if Step 1 stopped before finishing, wait and retry by itself.
  if ($key -eq 'copy' -and -not $r.Preview -and -not $script:stopped -and $cbKeepGoing.Checked) {
    $why = $null
    if ($r.Stalled) { $why = 'no progress for a long time' }
    elseif ($txt -match 'ERROR: (.+)') { $why = ($matches[1].Trim() -replace '^Exception calling "[^"]+" with "\d+" argument\(s\): ', '' -replace '^"|"$', '') }
    elseif ($txt -notmatch 'Copied:\s*\d+\s+Failed:\s*\d+') { $why = 'it ended before finishing' }
    elseif ($txt -match 'Copied:\s*\d+\s+Failed:\s*([1-9]\d*)') { $why = "$($matches[1]) file(s) failed" }
    if ($why -and $script:retry.Count -lt $script:retry.Max) {
      $script:retry.Count++
      Add-Log ("`r`n>>> Step 1 stopped unexpectedly at {0:HH:mm:ss}: {1}`r`n>>> Retrying in {2} s (attempt {3} of {4}).`r`n" -f (Get-Date), $why, $script:retryDelaySec, $script:retry.Count, $script:retry.Max)
      $script:proc = $null; $script:run = $null
      Start-RetryWait $why   # stays busy; the queue (Run all 3) is kept
      return
    }
    if ($why) { Add-Log ("`r`n>>> Gave up after {0} automatic retries.`r`n" -f $script:retry.Max) }
  }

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
          if ($state -eq 'ok' -and $script:retry.Count -gt 0) { $msg += " (It kept going after $($script:retry.Count) interruption(s); see the log.)" }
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
  # Stall watchdog: Step 1 is alive but silent for too long (e.g. stuck on a hidden Windows prompt).
  $r = $script:run
  if ($r -and $r.Key -eq 'copy' -and -not $r.Preview -and -not $r.Stalled -and $cbKeepGoing.Checked -and $script:proc -and -not $script:proc.HasExited) {
    $limit = $script:stallMinutes * 60
    if ($r.CurBytes -gt 0) { $limit = [math]::Max($limit, $r.CurBytes / 2MB + 300) }   # extra time while a big video copies (at least 2 MB/s)
    $quiet = ((Get-Date) - $r.LastActivity).TotalSeconds
    if ($quiet -gt $limit) {
      $r.Stalled = $true
      Add-Log ("`r`n>>> No progress for {0:N0} minutes; ending the stuck copy so it can be retried.`r`n" -f ($quiet / 60))
      Start-Process -FilePath taskkill.exe -ArgumentList "/PID $($script:proc.Id) /T /F" -WindowStyle Hidden -Wait
    }
  }
  if ($script:proc -and $script:proc.HasExited) {
    $pollTimer.Stop()
    Start-Sleep -Milliseconds 200; Read-NewLog
    Complete-Step
  }
})
function Stop-Running {
  if ($script:retryWait) {
    # Stop pressed while waiting to retry: cancel the retry.
    $retryTimer.Stop(); $script:retryWait = $null; $script:queue = @(); $script:runAll = $false
    Add-Log "`r`n>>> Automatic retry cancelled.`r`n"
    Show-Banner 'warn' 'Stopped. Click Step 1 when you want to continue; it picks up where it left off.'
    Set-Busy $false; Update-Status
    return
  }
  if ($script:proc -and -not $script:proc.HasExited) {
    $script:stopped = $true; $script:queue = @()
    Start-Process -FilePath taskkill.exe -ArgumentList "/PID $($script:proc.Id) /T /F" -WindowStyle Hidden -Wait
  }
}

# ---------- built-in copy of the HTML guide ----------
# Used by "Open guide" if "README - iPhone backup.html" is missing from this folder.
# (Compressed copy of the guide as of 2026-11-27.)
$guideBackup = @'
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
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
