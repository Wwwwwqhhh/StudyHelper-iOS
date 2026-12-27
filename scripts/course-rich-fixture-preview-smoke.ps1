#Requires -Version 7.0
param([ValidateSet('Android','Harmony')][string]$Platform,[Parameter(Mandatory=$true)][string]$Serial,
  [string]$DeviceToolPath='', [ValidateSet('generic-table.html','generic-list.html','generic-detail-table.html')][string]$Fixture='generic-table.html',
  [switch]$PreviewOnly,
  [string]$ScreenshotDirectory=(Join-Path $env:TEMP 'StudyHelper-rich-fixture-20261027'))
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'course-import-smoke.ps1') -Platform $Platform -Serial $Serial `
  -DeviceToolPath $DeviceToolPath -ScreenshotDirectory $ScreenshotDirectory -FunctionsOnly
if(!$PreviewOnly) {
Ensure-FixturePort
Cold-Start
Tap-Ui '课表'
Tap-Ui 'schedule-import-course'
Tap-Ui 'course-system-other'
Set-InputId 'course-url' ('http://127.0.0.1:18765/'+$Fixture)
Tap-Ui 'course-go'
Wait-Ui '明文 HTTP'
Dismiss-ImportNotice
Start-Sleep -Seconds 2
Wait-Enabled 'course-read'
Tap-Ui 'course-read'
Wait-Ui '已自动定位课表'
Save-Screen 'rich-automatic-regions'
Tap-Ui 'course-confirm-coverage'
Tap-Ui 'course-agent-recognize'
$preview=$false
for($attempt=0;$attempt -lt 100;$attempt++) {
  $nodes=@(Read-Ui | Where-Object { $_.Type -in @('Text','android.widget.TextView') })
  if(@($nodes | Where-Object { $_.Text.Contains('条上课安排') }).Count -gt 0){$preview=$true;break}
  $failure=$nodes | Where-Object { $_.Text -match '当前模型未启用|请先在.*设置.*配置支持工具|请求失败|无法作为本地课表|模型未提交|需要你核对网页|页面已发生变化|达到本次读取|连接失败|HTTP.*[45]\d\d' } | Select-Object -Last 1
  if($failure){throw ('Rich fixture failed: '+$failure.Text)}
  Start-Sleep -Milliseconds 700
}
if(!$preview){throw 'Rich fixture recognition timed out.'}
}
Assert-Ui '5 条上课安排'
if(@(Read-Ui | Where-Object { $_.Id -eq 'course-notice-close' -or $_.Id.EndsWith('/course-notice-close') }).Count -eq 0){Tap-Ui 'course-preview-notices'}
Assert-Ui 'AI 通用识别'
Dismiss-ImportNotice
Assert-Enabled 'course-save' $false
$texts=[System.Collections.Generic.HashSet[string]]::new()
if($PreviewOnly) {
  for($reset=0;$reset -lt 3;$reset++) {
    $scroll=Read-Ui | Where-Object { $_.Type -in @('Scroll','android.widget.ScrollView') } | Select-Object -Last 1
    $b=[regex]::Matches($scroll.Bounds,'-?\d+');$x=[int]$b[0].Value+30;$top=[int]$b[1].Value;$bottom=[int]$b[3].Value
    if($Platform -eq 'Android'){Device @('shell','input','swipe',"$x","$($top+60)","$x","$($bottom-60)",'450') | Out-Null}
    else{Device @('shell','uitest','uiInput','swipe',"$x","$($top+60)","$x","$($bottom-60)",'600') | Out-Null}
  }
}
for($scrollAttempt=0;$scrollAttempt -lt 7;$scrollAttempt++) {
  $nodes=@(Read-Ui)
  foreach($node in $nodes){if($node.Type -in @('Text','android.widget.TextView')){
    $text=$node.Text -replace '\s','';[void]$texts.Add($text);[void]$texts.Add(($text -replace '^【调】',''))
  }}
  Save-Screen ('rich-ai-preview-'+$scrollAttempt)
  if($texts.Contains('计算机网络') -and $texts.Contains('数据库系统') -and $texts.Contains('软件工程') -and $texts.Contains('工程实践') -and
    $texts.Contains('周日·第10—11节·1-5周,7-10周')){break}
  $scroll=$nodes | Where-Object { $_.Type -in @('Scroll','android.widget.ScrollView') } | Select-Object -Last 1
  $b=[regex]::Matches($scroll.Bounds,'-?\d+');$x=[int](([int]$b[0].Value+[int]$b[2].Value)/2);$top=[int]$b[1].Value;$bottom=[int]$b[3].Value
  if($Platform -eq 'Android'){Device @('shell','input','swipe',"$x","$($bottom-60)","$x","$($top+60)",'450') | Out-Null}
  else{Device @('shell','uitest','uiInput','swipe',"$x","$($bottom-60)","$x","$($top+60)",'600') | Out-Null}
}
foreach($expected in @('计算机网络','数据库系统','软件工程','工程实践',
  '周三·第6—7节·1-5周,8-17周','周一·第1—2节·1-17周(单)','周五·第3—4节·2-16周(双)',
  '周日·第8—8节·1-5周,7-10周','周日·第10—11节·1-5周,7-10周',
  '下沙第3教研楼415·黄彬彬','下沙第2教研楼208·陈静','下沙第6教研楼302·李明','下沙实验中心105·周宁')) {
  if(!$texts.Contains($expected)){throw "Unexpected native preview field: $expected"}
  $script:checks++
}
Tap-Ui '返回网页'
Tap-Ui 'course-import-close'
Write-Output "Rich fixture REAL MODEL preview passed [$Platform]: $script:checks checks; 4 courses / 5 arrangements; nothing saved."
