@echo off
rem Starts Itemdex Sync: its window, and its icon by the clock. What it does is all in ItemdexSync.ps1.
if not exist "%~dp0ItemdexSync.ps1" (
  echo Take the files out of the zip first: right-click the zip, Extract All, then open Itemdex Sync there.
  pause
  exit /b 1
)
start "" /min powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0ItemdexSync.ps1"
