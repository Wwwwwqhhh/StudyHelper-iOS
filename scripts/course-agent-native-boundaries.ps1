#Requires -Version 7.0
param(
  [ValidateSet('Android','Harmony')][string]$Platform,
  [Parameter(Mandatory=$true)][string]$Serial,
  [string]$DeviceToolPath='',
  [string]$ScreenshotDirectory=(Join-Path $env:TEMP 'StudyHelper-course-agent-boundaries-20261027')
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'course-import-smoke.ps1') -Platform $Platform -Serial $Serial `
  -DeviceToolPath $DeviceToolPath -ScreenshotDirectory $ScreenshotDirectory -FunctionsOnly
if($Serial -notin @('emulator-5560','127.0.0.1:5555')){throw 'Use only the named anonymous test targets.'}
Ensure-FixturePort
Cold-Start
Tap-Ui '课表'
Go-Week 1
Tap-Ui 'course-day-2'
$subject=if($Platform -eq 'Android'){'线性代数'}else{'操作系统'}
Assert-Ui $subject

Tap-Ui 'schedule-import-course'
Tap-Ui 'course-system-other'
Set-InputId 'course-url' 'http://127.0.0.1:18765/generic-partial.html'
Tap-Ui 'course-go'
Start-Sleep -Seconds 2
Wait-Enabled 'course-read'
Tap-Ui 'course-read'
Wait-Ui '部分课程'
Save-Screen 'partial-rejected-old-schedule-preserved'
Tap-Ui 'course-import-close'
Assert-Ui $subject

Tap-Ui 'schedule-import-course'
Tap-Ui 'course-system-other'
Set-InputId 'course-url' 'http://127.0.0.1:18765/qiangzhi.html'
Tap-Ui 'course-go'
Start-Sleep -Seconds 2
Wait-Enabled 'course-read'
Tap-Ui 'course-read'
Wait-Ui '条上课安排'
Assert-Ui '本机读取，未上传 AI'
Assert-Enabled 'course-save' $false
Save-Screen 'one-local-rule-detection'
Tap-Ui '返回网页'
Tap-Ui 'course-import-close'
Assert-Ui $subject
Write-Output "Native boundary checks passed [$Platform]: $script:checks; no model invoked and no schedule changed."
