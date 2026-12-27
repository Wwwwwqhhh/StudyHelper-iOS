#Requires -Version 7.0
# Compatibility entry point for the persistent version of the application.
param(
  [string]$Serial = 'emulator-5554',
  [string]$ScreenshotDirectory = (Join-Path $env:TEMP 'StudyHelper-persistence-smoke')
)

$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'persistence-smoke.ps1') -Platform Android -Serial $Serial `
  -ScreenshotDirectory $ScreenshotDirectory
