#Requires -Version 7.0
param([ValidateSet('Android','Harmony')][string]$Platform,[Parameter(Mandatory=$true)][string]$Serial,
  [switch]$ImportOnly,
  [string]$DeviceToolPath='', [string]$ScreenshotDirectory=(Join-Path $env:TEMP 'StudyHelper-settings-20261028'))
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'course-import-smoke.ps1') -Platform $Platform -Serial $Serial `
  -DeviceToolPath $DeviceToolPath -ScreenshotDirectory $ScreenshotDirectory -FunctionsOnly
function Back-Ui {
  if($Platform -eq 'Android'){Device @('shell','input','keyevent','4') | Out-Null}
  else{Device @('shell','uitest','uiInput','keyEvent','Back') | Out-Null}
}
function Assert-ExactAbsent([string]$Text) {
  if(@(Read-Ui | Where-Object {$_.Text -eq $Text}).Count -gt 0){throw "Unexpected old label: $Text"}
  $script:checks++; Write-Output "PASS $script:checks [$Platform] removed label: $Text"
}
function Assert-IdAbsent([string]$Id) {
  if(@(Read-Ui | Where-Object {$_.Id -eq $Id -or $_.Id.EndsWith('/'+$Id)}).Count -gt 0){throw "Unexpected control: $Id"}
  $script:checks++; Write-Output "PASS $script:checks [$Platform] absent control: $Id"
}
function Assert-IdPresent([string]$Id) {
  if(@(Read-Ui | Where-Object {$_.Id -eq $Id -or $_.Id.EndsWith('/'+$Id)}).Count -eq 0){throw "Missing control: $Id"}
  $script:checks++; Write-Output "PASS $script:checks [$Platform] present control: $Id"
}
function Close-Notice {
  Tap-Ui 'course-notice-close'
  Assert-IdAbsent 'course-notice-close'
}
function Wait-Address([string]$Path) {
  # Android WebView can retain old accessibility text after history navigation.
  # The native address is updated by onPageEnd, so assert the completed URL and
  # the enabled native Read action rather than relying on the cached HTML tree.
  for($attempt=0;$attempt -lt 15;$attempt++) {
    $field=Read-Ui | Where-Object {$_.Id -eq 'course-url' -or $_.Id.EndsWith('/course-url')} | Select-Object -Last 1
    if($field -and $field.Text.EndsWith($Path)){
      Wait-Enabled 'course-read'
      $script:checks++;Write-Output "PASS $script:checks [$Platform] completed address: $Path"
      return
    }
    Start-Sleep -Milliseconds 500
  }
  throw "Browser did not complete address: $Path"
}
function Open-Fixture([string]$Name) {
  Set-InputId 'course-url' ('http://127.0.0.1:18765/'+$Name)
  Tap-Ui 'course-go'
  Wait-Ui '明文 HTTP'
  Close-Notice
  Wait-Enabled 'course-read'
}

# Navigation and preview only: never clears, replaces courses, or changes a model.
Ensure-FixturePort
Cold-Start
if(!$ImportOnly) {
Assert-ExactAbsent '未导入'
Assert-ExactAbsent '云端问答'
Save-Screen 'home'
Tap-Ui 'app-settings'
Assert-IdPresent 'settings-course-times'
Assert-IdPresent 'settings-ai-connection'
Assert-IdAbsent 'settings-clear-course'
Save-Screen 'settings'
Tap-Ui 'settings-course-times'
Assert-Ui '编辑上课时间'
Tap-Ui 'course-time-cancel'
Assert-IdPresent 'settings-ai-connection'
Tap-Ui 'settings-course-times'
Tap-Ui 'course-time-save'
Assert-IdPresent 'settings-ai-connection'
Tap-Ui 'settings-course-times'
Back-Ui
Assert-IdPresent 'settings-ai-connection'
Tap-Ui 'settings-ai-connection'
# Do not log connection field contents or dump private configuration into the report.
Assert-IdPresent 'ai-api-url'
Tap-Ui 'ai-connection-close'
Assert-IdPresent 'settings-course-times'
Tap-Ui 'settings-close'
Tap-Ui '课表'
Assert-IdAbsent 'schedule-edit-times'
Assert-IdPresent 'schedule-clear-course'
$clear=Read-Ui | Where-Object {$_.Id -eq 'schedule-clear-course' -or $_.Id.EndsWith('/schedule-clear-course')} | Select-Object -Last 1
if($clear.Enabled -eq 'true') {
  Tap-Ui 'schedule-clear-course'
  Assert-Ui '确认清空'
  Tap-Ui 'cancel-deletion'
  Assert-Enabled 'schedule-clear-course' $true
} else { Assert-Enabled 'schedule-clear-course' $false }
Save-Screen 'schedule'
Tap-Ui '学伴'
Assert-ExactAbsent '连接设置'
Tap-Ui 'app-settings'
Assert-IdPresent 'settings-course-times'
Back-Ui
Assert-IdPresent 'chat-composer'
}
Tap-Ui '课表'
Tap-Ui 'schedule-import-course'
Assert-Enabled 'course-browser-back' $false
Assert-Enabled 'course-browser-refresh' $false
Set-InputId 'course-url' 'ftp://school.test'
Tap-Ui 'course-go'
Wait-Ui '请输入有效的 http/https'
Save-Screen 'invalid-url-dialog'
Back-Ui
Assert-IdAbsent 'course-notice-close'
Assert-Ui '带回你的课表'
Tap-Ui 'course-go'
Wait-Ui '请输入有效的 http/https'
Close-Notice
Tap-Ui 'course-system-other'
Open-Fixture 'portal.html'
Wait-Address '/portal.html'
Assert-Enabled 'course-browser-back' $true
Assert-Enabled 'course-browser-refresh' $true
Save-Screen 'browser-toolbar'
Tap-Ui '打开正方课表'
Wait-Address '/jwglxt/zhengfang-api.html'
Tap-Ui 'course-browser-back'
Wait-Address '/portal.html'
Tap-Ui 'course-browser-refresh'
Wait-Address '/portal.html'
Tap-Ui '打开正方课表'
Wait-Address '/jwglxt/zhengfang-api.html'
Wait-Enabled 'course-read'
Tap-Ui 'course-read'
Wait-Ui '3 条上课安排'
Wait-Ui '本次已自动匹配现有教务规则'
Save-Screen 'preview-dialog'
Close-Notice
Assert-Enabled 'course-save' $false
Assert-Ui '3 条上课安排'
Assert-Ui '本次已自动匹配现有教务规则' $false
Tap-Ui 'course-preview-notices'
Wait-Ui '本次已自动匹配现有教务规则'
Tap-Ui 'course-notice-confirm'
Assert-IdAbsent 'course-notice-close'
Tap-Ui 'course-start-date'
Tap-Ui 'course-date-cancel'
Assert-Enabled 'course-save' $false
Set-InputId 'course-start-date' '2026-09-09'
Assert-Ui '第 2 周始于'
Save-Screen 'clean-preview'
Tap-Ui '返回网页'
Open-Fixture 'generic-partial.html'
Tap-Ui 'course-read'
Wait-Ui '页面仅展示部分课程或单周'
Save-Screen 'partial-dialog'
Close-Notice
Assert-IdAbsent 'course-save'
Assert-Ui '读取课表'
Set-InputId 'course-url' 'http://127.0.0.1:18766/'
Tap-Ui 'course-go'
Wait-Ui '网页加载失败'
Save-Screen 'network-error-dialog'
Close-Notice
Assert-Ui '网页加载失败' $false
Tap-Ui 'course-import-close'
Assert-IdPresent 'schedule-import-course'
Write-Output "Settings and import UI passed [$Platform]: $script:checks checks; original courses, times and model preserved."
