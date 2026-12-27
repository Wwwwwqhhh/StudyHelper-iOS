param(
  [string]$Serial = 'emulator-5554',
  [ValidateRange(1, 10)]
  [int]$Cycles = 3,
  [string]$AdbPath = (Join-Path $env:LOCALAPPDATA 'Android/Sdk/platform-tools/adb.exe'),
  [string]$ScreenshotDirectory = (Join-Path $env:TEMP 'StudyHelper-startup-smoke')
)

$ErrorActionPreference = 'Stop'
if (!$Serial.StartsWith('emulator-')) {
  throw 'This test only targets a specified Android emulator, not a physical device.'
}
if (!(Test-Path -LiteralPath $AdbPath)) {
  throw 'ADB was not found; supply -AdbPath.'
}
if ((& $AdbPath -s $Serial get-state) -ne 'device') {
  throw "Emulator is not ready: $Serial"
}
New-Item -ItemType Directory -Path $ScreenshotDirectory -Force | Out-Null

for ($taskCycle = 1; $taskCycle -le $Cycles; $taskCycle++) {
  # Kill only this app process. Keep its private configuration and credentials.
  & $AdbPath -s $Serial shell am force-stop com.hdukk.studyhelper
  if ($LASTEXITCODE -ne 0) { throw 'Failed to stop StudyHelper.' }
  & $AdbPath -s $Serial shell am start -W `
    -n com.hdukk.studyhelper/.EntryEntryAbilityActivity
  if ($LASTEXITCODE -ne 0) { throw 'Failed to start StudyHelper.' }

  $taskDeadline = [DateTime]::UtcNow.AddSeconds(30)
  $taskPageReady = $false
  while ([DateTime]::UtcNow -lt $taskDeadline) {
    & $AdbPath -s $Serial shell uiautomator dump /sdcard/studyhelper-startup.xml |
      Out-Null
    if ($LASTEXITCODE -eq 0) {
      $taskUiText = (& $AdbPath -s $Serial shell cat /sdcard/studyhelper-startup.xml) -join "`n"
      if ($LASTEXITCODE -eq 0 -and $taskUiText.Contains('app-settings') -and
          $taskUiText.Contains('com.hdukk.studyhelper')) {
        $taskPageReady = $true
        break
      }
    }
    Start-Sleep -Seconds 1
  }

  & $AdbPath -s $Serial shell screencap -p /sdcard/studyhelper-startup.png
  if ($LASTEXITCODE -ne 0) { throw 'Failed to capture the screen.' }
  & $AdbPath -s $Serial pull /sdcard/studyhelper-startup.png `
    (Join-Path $ScreenshotDirectory "cold-start-$taskCycle.png")
  if ($LASTEXITCODE -ne 0) { throw 'Failed to retrieve the screenshot.' }
  if (!$taskPageReady) {
    throw "StudyHelper page was missing after cold start $taskCycle; inspect the screenshot and logcat."
  }
  Write-Output "PASS process cold start $taskCycle/$Cycles"
}

Write-Output "Screenshots: $ScreenshotDirectory"
Write-Output 'Inspect the screenshots as well: UI nodes alone do not prove that pixels rendered.'
