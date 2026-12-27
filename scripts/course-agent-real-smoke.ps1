#Requires -Version 7.0
param(
  [ValidateSet('Android','Harmony')][string]$Platform,
  [Parameter(Mandatory=$true)][string]$Serial,
  [string]$DeviceToolPath='',
  [ValidateSet('generic-table.html','generic-list.html')][string]$Fixture='generic-table.html',
  [string]$ScreenshotDirectory=(Join-Path $env:TEMP 'StudyHelper-course-agent-real-20261027')
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'course-import-smoke.ps1') -Platform $Platform -Serial $Serial `
  -DeviceToolPath $DeviceToolPath -ScreenshotDirectory $ScreenshotDirectory -FunctionsOnly
if($Serial -notin @('emulator-5560','127.0.0.1:5555')){throw 'Only named anonymous test targets are authorized for this script.'}
Ensure-FixturePort
Cold-Start
Tap-Ui '学伴'
Tap-Ui 'new-conversation'
Tap-Ui '帮我导入课表'
Wait-Ui '去导入课表'
Save-Screen 'chat-import-card'
Tap-Ui 'course-agent-open'
Assert-Ui '其他教务系统（AI 通用识别）'
Tap-Ui 'course-system-other'
Set-InputId 'course-url' ('http://127.0.0.1:18765/'+$Fixture)
Tap-Ui 'course-go'
Start-Sleep -Seconds 2
Wait-Enabled 'course-read'
Tap-Ui 'course-read'
Wait-Ui '已自动定位课表'
Tap-Ui 'course-confirm-coverage'
Save-Screen 'scope-consent'
Tap-Ui 'course-agent-recognize'
Wait-Ui '条上课安排'
Assert-Ui 'AI 通用识别'
Assert-Enabled 'course-save' $false
Set-InputId 'course-start-date' '2026-09-09'
if(@(Read-Ui | Where-Object {$_.Id -eq 'course-confirm-replace' -or $_.Id.EndsWith('/course-confirm-replace')}).Count -gt 0){Tap-Ui 'course-confirm-replace'}
Assert-Enabled 'course-save' $true
Save-Screen 'ai-preview'
Tap-Ui 'course-save'
Wait-Ui '开学 2026-09-09'
Go-Week 1
Tap-Ui 'course-day-2'
Assert-Ui $(if($Fixture -eq 'generic-table.html'){'计算机网络'}else{'计算机网络'})
Tap-Ui '学伴'
Assert-Ui '课表已保存到本机'
Save-Screen 'chat-saved-receipt'
Cold-Start
Tap-Ui '课表'
Assert-Ui '开学 2026-09-09'
Go-Week 1
Tap-Ui 'course-day-2'
Assert-Ui $(if($Fixture -eq 'generic-table.html'){'计算机网络'}else{'计算机网络'})
Save-Screen 'ai-saved-cold-start'
Write-Output "REAL model tool/import/storage smoke passed [$Platform] fixture=$Fixture checks=$script:checks"
