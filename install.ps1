# Creates an "iPhone Backup" shortcut on the Desktop for the app in THIS folder.
# Started by double-clicking "Install iPhone Backup.cmd". Changes nothing else.
Add-Type -AssemblyName System.Windows.Forms
$here  = Split-Path -Parent $MyInvocation.MyCommand.Path
$app   = Join-Path $here 'iPhone Backup.ps1'
$title = 'iPhone Backup setup'
function Show-Message([string]$text, [string]$icon = 'Information', [string]$buttons = 'OK') {
  if ($env:IPB_TEST_ANSWER) { Write-Host "[popup] $($text -replace "`n", ' | ')"; return $env:IPB_TEST_ANSWER }   # automated tests only
  [System.Windows.Forms.MessageBox]::Show($text, $title, $buttons, $icon)
}

# Opened straight from the ZIP? Windows runs it from a temporary folder that gets deleted.
if ($here -like "$env:TEMP*" -or $here -match '\\Temp\d*_[^\\]*\.zip') {
  [void](Show-Message ("It looks like this is running from inside the ZIP file.`n`n" +
    "Right-click the ZIP, choose 'Extract All...', open the extracted folder, " +
    "and double-click 'Install iPhone Backup' again.") 'Warning')
  exit 1
}
if (-not (Test-Path -LiteralPath $app)) {
  [void](Show-Message "Can't find 'iPhone Backup.ps1' next to this installer:`n$here`n`nKeep all the downloaded files together in one folder." 'Error')
  exit 1
}

# Downloaded files are marked "from the internet"; clear that so Windows doesn't block them.
Get-ChildItem -LiteralPath $here -File | Unblock-File -ErrorAction SilentlyContinue

$desktop = if ($env:IPB_TEST_DESKTOP) { $env:IPB_TEST_DESKTOP } else { [Environment]::GetFolderPath('Desktop') }   # test override
$lnkPath = Join-Path $desktop 'iPhone Backup.lnk'
$ws = New-Object -ComObject WScript.Shell

# Don't silently replace a working shortcut that belongs to a different copy of the app.
if (Test-Path -LiteralPath $lnkPath) {
  $oldTarget = [regex]::Match($ws.CreateShortcut($lnkPath).Arguments, '-File "([^"]+)"').Groups[1].Value
  if ($oldTarget -and ($oldTarget -ne $app) -and (Test-Path -LiteralPath $oldTarget)) {
    $answer = Show-Message ("There's already an 'iPhone Backup' shortcut on your Desktop. It opens the copy in:`n" +
      "$(Split-Path $oldTarget)`n`n" +
      "Yes = replace it with this copy`n" +
      "No = keep it, and add a second shortcut for this copy`n" +
      "Cancel = don't change anything") 'Question' 'YesNoCancel'
    if ($answer -eq 'Cancel') { exit 0 }
    if ($answer -eq 'No') { $lnkPath = Join-Path $desktop ('iPhone Backup ({0}).lnk' -f (Split-Path $here -Leaf)) }
  }
}

$s = $ws.CreateShortcut($lnkPath)
$s.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$s.Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$app`""
$s.WorkingDirectory = $here
$s.IconLocation = "$env:SystemRoot\System32\imageres.dll,42"
$s.Description = 'Copy iPhone photos and videos to this PC and an external drive'
$s.Save()

$answer = Show-Message ("Done! '$([IO.Path]::GetFileNameWithoutExtension($lnkPath))' is now on your Desktop.`n`n" +
  "It opens the app from:`n$here`n`n" +
  "Keep this folder where it is. If you move it, just run this installer again.`n`n" +
  "Open the app now?") 'Information' 'YesNo'
if ($answer -eq 'Yes') { Start-Process -FilePath $s.TargetPath -ArgumentList $s.Arguments -WorkingDirectory $here }
