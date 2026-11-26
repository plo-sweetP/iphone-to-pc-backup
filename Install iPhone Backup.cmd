@echo off
rem Double-click this file to put an "iPhone Backup" shortcut on your Desktop
rem for the app in this same folder. It doesn't download or change anything else.
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0install.ps1"
