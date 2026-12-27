#Requires -Version 7.0
param([ValidateSet('Android','Harmony')][string]$Platform,
  [Parameter(Mandatory=$true)][string]$Serial, [string]$DeviceToolPath='',
  [string]$ScreenshotDirectory=(Join-Path $env:TEMP 'StudyHelper-runtime-functional'))
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'course-import-smoke.ps1') -Platform $Platform -Serial $Serial `
  -DeviceToolPath $DeviceToolPath -ScreenshotDirectory $ScreenshotDirectory -FunctionsOnly
function Node-Id([string]$Id) {
  Read-Ui | Where-Object { $_.Id -eq $Id -or $_.Id.EndsWith('/'+$Id) } | Select-Object -Last 1
}
function Check([bool]$Condition,[string]$Description) {
  if (!$Condition) { throw $Description }
  $script:checks++; Write-Output "PASS $script:checks [$Platform] $Description"
}
function Close-Settings {
  Tap-Ui 'ai-tools-close'
  Tap-Ui 'settings-close'
}
function Tools-On {
  $nodes=@(Read-Ui)
  $node=$nodes | Where-Object { $_.Id -eq 'ai-tools-enabled' -or $_.Id.EndsWith('/ai-tools-enabled') } | Select-Object -Last 1
  if (!$node) { throw 'Tool toggle missing' }
  if ($node.Checked -notin @('true','false')) { throw 'Tool toggle state unavailable' }
  return $node.Checked -eq 'true'
}

Cold-Start
Tap-Ui '课表'
$initialWeek=Node-Id 'course-current-week'
$initialDate=Node-Id 'course-selected-date'
if ($initialWeek -and $initialDate) {
  $next=Node-Id 'course-next-week'
  if ($next.Enabled -eq 'true') { Tap-Ui 'course-next-week' }
  Tap-Ui 'course-day-0'
  Tap-Ui '学伴'
  Tap-Ui '课表'
  Check ((Node-Id 'course-current-week').Text -eq $initialWeek.Text) 'returning to schedule resets current week'
  Check ((Node-Id 'course-selected-date').Text -eq $initialDate.Text) 'returning to schedule resets current date'
}
Tap-Ui 'app-settings'
Tap-Ui 'settings-course-times'
Check ($null -ne (Node-Id 'course-time-save')) 'timetable editor opens'
Tap-Ui 'course-time-cancel'
Tap-Ui 'settings-ai-tools'
$toggle=Node-Id 'ai-tools-enabled'
Check ($null -ne $toggle) 'AI tool permissions and master switch open'
$original=Tools-On
if ($toggle.Enabled -eq 'true') {
  try {
    Tap-Ui 'ai-tools-enabled'
    Check ((Tools-On) -ne $original) 'tool switch saves without pressing model save'
    Close-Settings
    Cold-Start
    Tap-Ui 'app-settings'
    Tap-Ui 'settings-ai-tools'
    Check ((Tools-On) -ne $original) 'tool switch persists after process restart'
  } finally {
    # Restore only the setting changed by this test, keeping credentials/model.
    if ($null -eq (Node-Id 'ai-tools-enabled')) {
      Cold-Start
      Tap-Ui 'app-settings'
      Tap-Ui 'settings-ai-tools'
    }
    if ((Tools-On) -ne $original) { Tap-Ui 'ai-tools-enabled' }
    Check ((Tools-On) -eq $original) 'original course tool setting restored'
  }
} else { Write-Output 'SKIP tool persistence toggle: no active model or control disabled' }
Close-Settings
Tap-Ui '学伴'
Assert-Ui 'chat-draft'
Save-Screen 'chat-history'
Tap-Ui '历史会话'
Assert-Ui '把聊过的，留在这里。'
Tap-Ui '关闭'
Tap-Ui '课表'
Tap-Ui 'schedule-import-course'
Ensure-FixturePort
Tap-Ui 'course-system-zhengfang'
Set-InputId 'course-url' 'http://127.0.0.1:18765/zhengfang.html'
Tap-Ui 'course-go'
Wait-Ui '明文 HTTP'
Tap-Ui 'course-notice-close'
Wait-Enabled 'course-read'
Tap-Ui 'course-read'
Wait-Ui '3 条上课安排'
if (Node-Id 'course-notice-close') { Tap-Ui 'course-notice-close' }
Assert-Enabled 'course-save' $false
Tap-Ui 'course-start-date'
$wheelNodes=@(Read-Ui)
$today=[TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([DateTime]::UtcNow,'China Standard Time')
foreach ($item in @(@('course-date-year',$today.Year),@('course-date-month',$today.Month),@('course-date-day',$today.Day))) {
  $wheel=$wheelNodes | Where-Object { $_.Id -eq $item[0] -or $_.Id.EndsWith('/'+$item[0]) } | Select-Object -Last 1
  Check ((Get-CourseWheelValue $wheelNodes $wheel) -eq $item[1]) ($item[0]+' defaults to the real date')
}
Save-Screen 'date-picker'
Tap-Ui 'course-date-cancel'
Assert-Enabled 'course-save' $false
Tap-Ui 'course-start-date'
Tap-Ui 'course-date-confirm'
if (Node-Id 'course-confirm-replace') { Assert-Enabled 'course-save' $false }
Save-Screen 'import-preview-no-save'
Tap-Ui '返回网页'
Tap-Ui 'course-import-close'
if ($initialDate) {
  Check ((Node-Id 'course-selected-date').Text -eq $initialDate.Text) 'preview cancellation preserves the original schedule'
}
Write-Output "Runtime functional smoke passed [$Platform]: $script:checks checks; no model request, schedule overwrite or task/history deletion."
