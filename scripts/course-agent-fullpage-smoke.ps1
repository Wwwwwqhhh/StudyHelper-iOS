#Requires -Version 7.0
param(
  [ValidateSet('Android','Harmony')][string]$Platform,
  [Parameter(Mandatory=$true)][string]$Serial,
  [string]$DeviceToolPath='',
  [switch]$UseModel,
  [string]$ScreenshotDirectory=(Join-Path $env:TEMP 'StudyHelper-course-agent-fullpage-20261027')
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'course-import-smoke.ps1') -Platform $Platform -Serial $Serial `
  -DeviceToolPath $DeviceToolPath -ScreenshotDirectory $ScreenshotDirectory -FunctionsOnly

# Reuse the explicitly selected existing device. No emulator creation, data clearing or saving.
Ensure-FixturePort
Cold-Start
Tap-Ui '课表'
function Schedule-Marker {
  return ((Read-Ui | Where-Object { $_.Id.EndsWith('course-current-week') -or $_.Text -match '^开学 \d{4}-\d{2}-\d{2}' } |
    ForEach-Object { $_.Text }) -join '|')
}
$before=Schedule-Marker
function Open-Fixture([string]$File) {
  Tap-Ui 'schedule-import-course'
  Assert-Ui '新版正方'
  Assert-Ui '强智网页版'
  Assert-Ui '其他教务系统（AI 通用识别）'
  Tap-Ui 'course-system-other'
  Set-InputId 'course-url' ('http://127.0.0.1:18765/'+$File)
  Tap-Ui 'course-go'
  Start-Sleep -Seconds 2
  Wait-Enabled 'course-read'
  Assert-Ui '点选课表区域' $false
  Tap-Ui 'course-read'
}
foreach($file in @('generic-portal-table.html','generic-detail-table.html','generic-nested-table.html')) {
  Open-Fixture $file
  Wait-Ui '已自动定位课表'
  Assert-Ui '已扫描当前整页'
  Assert-Ui '自动定位的课表表格'
  $nativeText=@(Read-Ui | Where-Object { $_.Type -in @('Text','android.widget.TextView') })
  if(@($nativeText | Where-Object { $_.Text.Contains('成绩表干扰课程') }).Count -ne 0){throw 'Unrelated grades entered the native snapshot.'}
  $script:checks++
  $regionButtons=@(Read-Ui | Where-Object { $_.Id -match 'course-region-|course-select-region' })
  if($regionButtons.Count -ne 0){throw 'Manual region controls are still present.'}
  $script:checks++
  Assert-Enabled 'course-agent-recognize' $false
  Tap-Ui 'course-confirm-coverage'
  Assert-Enabled 'course-agent-recognize' $true
  Save-Screen ($file.Replace('.html','')+'-automatic-scope')
  if($UseModel -and $file -eq 'generic-portal-table.html') {
    Tap-Ui 'course-agent-recognize'
    $modelFinished=$false
    for($attempt=0; $attempt -lt 100; $attempt++) {
      $nodes=@(Read-Ui | Where-Object { $_.Type -in @('Text','android.widget.TextView') })
      if(@($nodes | Where-Object { $_.Text.Contains('条上课安排') }).Count -gt 0) {
        Assert-Ui 'AI 通用识别'
        Assert-Ui '5 条上课安排'
        Assert-Enabled 'course-save' $false
        Save-Screen 'fullpage-real-model-preview'
        Write-Output "REAL MODEL PREVIEW PASSED [$Platform] generic-portal-table.html; not saved."
        Tap-Ui '返回网页'
        $modelFinished=$true
        break
      }
      $failure=$nodes | Where-Object { $_.Text -match '当前模型未启用工具|请先在学伴连接设置|请求失败|无法作为本地课表|模型未提交|需要你核对网页|页面已发生变化|达到本次读取|连接失败|网络|工具.*失败|HTTP.*[45]\d\d' } | Select-Object -Last 1
      if($failure) {
        Write-Output "REAL MODEL UNAVAILABLE [$Platform]: $($failure.Text)"
        Save-Screen 'fullpage-real-model-unavailable'
        Tap-Ui 'course-scope-back'
        $modelFinished=$true
        break
      }
      Start-Sleep -Milliseconds 700
    }
    if(!$modelFinished){throw 'Real model did not finish within the native test window.'}
  } else { Tap-Ui 'course-scope-back' }
  Tap-Ui 'course-import-close'
  if((Schedule-Marker) -ne $before){throw 'Existing schedule marker changed after cancellation.'}
  $script:checks++
}
Open-Fixture 'generic-partial.html'
Wait-Ui '部分课程'
Assert-Ui '已自动定位课表' $false
Save-Screen 'fullpage-partial-rejected'
Tap-Ui 'course-import-close'

Open-Fixture 'qiangzhi.html'
Wait-Ui '条上课安排'
Assert-Ui '本机读取，未上传 AI'
Assert-Enabled 'course-save' $false
Save-Screen 'fullpage-existing-rule-preview'
Tap-Ui '返回网页'
Tap-Ui 'course-import-close'
if((Schedule-Marker) -ne $before){throw 'Existing schedule marker changed.'}
$script:checks++
Cold-Start
Tap-Ui '课表'
if((Schedule-Marker) -ne $before){throw 'Existing schedule marker changed after cold start.'}
$script:checks++
Write-Output "Full-page native smoke passed [$Platform]: $script:checks checks. Schedule was not saved; UseModel=$UseModel."
