#Requires -Version 7.0
param(
  [ValidateSet('Android', 'Harmony')][string]$Platform = 'Android',
  [string]$Serial = '',
  [string]$DeviceToolPath = '',
  [string]$ScreenshotDirectory = (Join-Path $env:TEMP 'StudyHelper-course-clear-20261020'),
  [switch]$CancelOnly
)

$ErrorActionPreference = 'Stop'
$taskCancelOnly = [bool]$CancelOnly
. (Join-Path $PSScriptRoot 'course-import-smoke.ps1') -Platform $Platform -Serial $Serial `
  -DeviceToolPath $DeviceToolPath -ScreenshotDirectory $ScreenshotDirectory -FunctionsOnly

Cold-Start
Tap-Ui '课表'
if (!$taskCancelOnly) {
  # Refuse to replace a saved schedule, even if it appears to be a fixture.
  # A destructive check may only clear the anonymous import created below.
  Assert-Ui '尚未导入课表'
  Assert-Enabled 'schedule-clear-course' $false
  Tap-Ui 'schedule-import-course'
  Tap-Ui 'course-system-zhengfang'
  Set-InputId 'course-url' 'http://127.0.0.1:18765/zhengfang.html'
  Tap-Ui 'course-go'
  Wait-Ui '正方匿名课表'
  Tap-Ui 'course-read'
  Wait-Ui '3 条上课安排'
  Set-InputId 'course-start-date' '2026-09-09'
  Assert-Enabled 'course-save' $true
  Tap-Ui 'course-save'
  Wait-Ui '2026.09.09'
}

Assert-Enabled 'schedule-clear-course' $true
Tap-Ui 'schedule-clear-course'
Assert-Ui '清空已导入课表？'
Assert-Ui '确认清空'
Assert-Ui '作业、历史会话和模型配置不受影响'
Save-Screen 'confirmation'
Tap-Ui 'cancel-deletion'
Assert-Enabled 'schedule-clear-course' $true

if ($taskCancelOnly) {
  Cold-Start
  Tap-Ui '课表'
  Assert-Enabled 'schedule-clear-course' $true
  Write-Output "CANCEL CLEAR COMPLETED: $script:checks checks [$Platform]; no clear confirmed."
  return
}

Tap-Ui 'schedule-clear-course'
Tap-Ui 'confirm-deletion'
Wait-Ui '尚未导入课表'
Assert-Enabled 'schedule-clear-course' $false
Assert-Ui '从教务网站导入课表'
Save-Screen 'schedule-after-clear'
Cold-Start
Tap-Ui '课表'
Assert-Ui '从教务网站导入课表'
Assert-Ui '尚未导入课表'
Assert-Enabled 'schedule-clear-course' $false
Save-Screen 'restored-empty'
Write-Output "CLEAR COMPLETED: $script:checks checks [$Platform]; only this test's anonymous schedule removed."
