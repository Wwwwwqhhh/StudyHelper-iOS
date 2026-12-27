#Requires -Version 7.0
param(
  [ValidateSet('Android', 'Harmony')][string]$Platform,
  [Parameter(Mandatory=$true)][string]$Serial,
  [string]$DeviceToolPath = '',
  [string]$ScreenshotDirectory = (Join-Path $env:TEMP 'StudyHelper-course-agent-20261027')
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'course-import-smoke.ps1') -Platform $Platform -Serial $Serial `
  -DeviceToolPath $DeviceToolPath -ScreenshotDirectory $ScreenshotDirectory -FunctionsOnly

Ensure-FixturePort
Cold-Start
Tap-Ui '课表'
if (@(Read-Ui | Where-Object { $_.Text.Contains('清空已导入课表') }).Count -gt 0) {
  throw 'This smoke test requires an empty anonymous emulator. Existing schedule was preserved.'
}
Tap-Ui 'schedule-import-course'
Assert-Ui '新版正方'
Assert-Ui '强智网页版'
Assert-Ui '其他教务系统（AI 通用识别）'
Tap-Ui 'course-system-other'
Set-InputId 'course-url' 'http://127.0.0.1:18765/generic-table.html'
Tap-Ui 'course-go'
Start-Sleep -Seconds 2
Tap-Ui 'course-read'
Wait-Ui '已自动定位课表'
Assert-Ui '已扫描当前整页'
Save-Screen 'generic-scope'
# Returning without cloud consent neither invokes a model nor saves a schedule.
Tap-Ui 'course-scope-back'
Tap-Ui 'course-import-close'
Tap-Ui 'schedule-import-course'
Tap-Ui 'course-system-other'
Set-InputId 'course-url' 'http://127.0.0.1:18765/generic-partial.html'
Tap-Ui 'course-go'
Start-Sleep -Seconds 2
Tap-Ui 'course-read'
Wait-Ui '部分课程'
Save-Screen 'generic-partial-rejected'
Tap-Ui 'course-import-close'

# The third option performs one local detector pass and reuses a supported parser without cloud.
Tap-Ui 'schedule-import-course'
Tap-Ui 'course-system-other'
Set-InputId 'course-url' 'http://127.0.0.1:18765/qiangzhi.html'
Tap-Ui 'course-go'
Start-Sleep -Seconds 2
Tap-Ui 'course-read'
Wait-Ui '条上课安排'
Assert-Ui '本机读取，未上传 AI'
Assert-Enabled 'course-save' $false
Set-InputId 'course-start-date' '2026-09-09'
Assert-Enabled 'course-save' $true
Save-Screen 'detected-rule-preview'
Tap-Ui 'course-save'
Wait-Ui '开学 2026-09-09'
Cold-Start
Tap-Ui '课表'
Assert-Ui '开学 2026-09-09'
Save-Screen 'saved-cold-start'
Write-Output "Agent native smoke passed: $script:checks checks [$Platform]. No model was invoked; saved only this test's anonymous rule fixture."
