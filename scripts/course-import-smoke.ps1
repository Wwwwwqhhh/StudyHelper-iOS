#Requires -Version 7.0
param(
  [ValidateSet('Android', 'Harmony')][string]$Platform = 'Android',
  [string]$Serial = '',
  [string]$DeviceToolPath = '',
  [string]$ScreenshotDirectory = (Join-Path $env:TEMP 'StudyHelper-course-import-20261020'),
  [switch]$FunctionsOnly
)

$ErrorActionPreference = 'Stop'
$taskOnlyFunctions = [bool]$FunctionsOnly
. (Join-Path $PSScriptRoot 'persistence-smoke.ps1') -Platform $Platform -Serial $Serial `
  -DeviceToolPath $DeviceToolPath -ScreenshotDirectory $ScreenshotDirectory -FunctionsOnly

function Set-InputId([string]$Id, [string]$Text) {
  if ($Id -eq 'course-start-date') { Select-CourseStartDate $Text; return }
  $inputs = @(Read-Ui | Where-Object { $_.Type -eq 'android.widget.EditText' -or $_.Type -eq 'TextInput' })
  for ($index = 0; $index -lt $inputs.Count; $index++) {
    if ($inputs[$index].Id -eq $Id -or $inputs[$index].Id.EndsWith('/' + $Id)) {
      if ($Platform -eq 'Harmony') {
        Tap-Node $inputs[$index]
        # Fresh anonymous emulators may ask to enable the networked IME. Decline it.
        $imeCancel = Read-Ui | Where-Object { $_.Id -eq 'Paf.Permission.button_cancel' } | Select-Object -First 1
        if ($imeCancel) { Tap-Node $imeCancel; Tap-Node $inputs[$index] }
        Device @('shell', 'uitest', 'uiInput', 'keyEvent', '2072', '2017') | Out-Null
        Device @('shell', 'uitest', 'uiInput', 'text', $Text) | Out-Null
        # Submit the single-line input to dismiss the keyboard. Back is an
        # app navigation event on this emulator and can close the screen.
        # The address field now has a browser Go action. Its toolbar button
        # dismisses the IME and navigates explicitly after this helper returns.
        if ($Id -ne 'course-url') { Device @('shell', 'uitest', 'uiInput', 'keyEvent', '2054') | Out-Null }
        $field = Read-Ui | Where-Object { $_.Id -eq $Id } | Select-Object -Last 1
        if (!$field -or $field.Text -ne $Text) { throw "Input did not match: $Id" }
      } else {
        Set-Input $index $Text
      }
      return
    }
  }
  throw "Input was not found: $Id"
}

function Get-CourseWheelValue($Nodes, $Wheel) {
  $match = [regex]::Match($Wheel.Description, '：(\d+)')
  if ($match.Success) { return [int]$match.Groups[1].Value }
  # Harmony's TextPicker exposes its selected value in the center text child.
  $box = [regex]::Matches($Wheel.Bounds, '-?\d+')
  $middleY = ([int]$box[1].Value + [int]$box[3].Value) / 2
  $selected = $Nodes | Where-Object {
    if ($_.Text -notmatch '^\d+[年月日]$') { return $false }
    $b = [regex]::Matches($_.Bounds, '-?\d+')
    return $b.Count -eq 4 -and [int]$b[0].Value -ge [int]$box[0].Value -and
      [int]$b[2].Value -le [int]$box[2].Value + 2 -and
      [Math]::Abs(([int]$b[1].Value + [int]$b[3].Value) / 2 - $middleY) -lt 3
  } | Select-Object -Last 1
  if (!$selected) { throw 'Date wheel did not expose its selected calendar value.' }
  return [int]([regex]::Match($selected.Text, '\d+').Value)
}

function Select-CourseStartDate([string]$Date) {
  $parsed = [DateTime]::ParseExact($Date, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
  Tap-Ui 'course-start-date'
  foreach ($wheel in @(@('course-date-year',$parsed.Year),@('course-date-month',$parsed.Month),@('course-date-day',$parsed.Day))) {
    for ($attempt = 0; $attempt -lt 620; $attempt++) {
      $nodes = @(Read-Ui)
      $node = $nodes | Where-Object { $_.Id -eq $wheel[0] -or $_.Id.EndsWith('/' + $wheel[0]) } | Select-Object -Last 1
      if (!$node) { throw "Date wheel missing: $($wheel[0])" }
      $current = Get-CourseWheelValue $nodes $node
      if ($current -eq [int]$wheel[1]) { break }
      $bounds = [regex]::Matches($node.Bounds, '-?\d+')
      $x = [int](([int]$bounds[0].Value + [int]$bounds[2].Value) / 2)
      $y = [int](([int]$bounds[1].Value + [int]$bounds[3].Value) / 2)
      $step = [int](([int]$bounds[3].Value - [int]$bounds[1].Value) * 44 / 240)
      $end = if ($current -lt [int]$wheel[1]) { $y - $step } else { $y + $step }
      if ($Platform -eq 'Android') { Device @('shell','input','swipe',"$x","$y","$x","$end",'600') | Out-Null }
      else { Device @('shell','uitest','uiInput','swipe',"$x","$y","$x","$end",'600') | Out-Null }
      if ($attempt -eq 619) { throw 'Date wheel did not reach the requested date.' }
    }
  }
  Tap-Ui 'course-date-confirm'
  Assert-Ui ($parsed.ToString('yyyy年MM月dd日'))
}

function Assert-Enabled([string]$Id, [bool]$Expected) {
  $node = Read-Ui | Where-Object { $_.Id -eq $Id -or $_.Id.EndsWith('/' + $Id) } | Select-Object -Last 1
  if (!$node -or ($node.Enabled -eq 'true') -ne $Expected) { throw "Unexpected enabled state: $Id" }
  $script:checks++
  Write-Output "PASS $script:checks [$Platform] $Id enabled=$Expected"
}

function Wait-Enabled([string]$Id) {
  for ($attempt=0; $attempt -lt 20; $attempt++) {
    $node=Read-Ui | Where-Object { $_.Id -eq $Id -or $_.Id.EndsWith('/'+$Id) } | Select-Object -Last 1
    if($node -and $node.Enabled -eq 'true'){return}
    Start-Sleep -Milliseconds 500
  }
  throw "UI control did not become enabled: $Id"
}

function Ensure-FixturePort {
  if($Platform -eq 'Android') {
    Device @('reverse','tcp:18765','tcp:18765') | Out-Null
  } else {
    $ports=(Device @('fport','ls')) -join ' '
    if($ports -notmatch 'tcp:18765'){
      $result=(Device @('rport','tcp:18765','tcp:18765')) -join ' '
      if($result -match '\[Fail\]'){throw 'Fixture reverse port failed. Restart the existing emulator and restore tcp:18765; do not create another device.'}
    }
  }
}

function Wait-Ui([string]$Text) {
  for ($attempt = 0; $attempt -lt 15; $attempt++) {
    if (@(Read-Ui | Where-Object { $_.Text.Contains($Text) -or $_.Description.Contains($Text) }).Count -gt 0) {
      Assert-Ui $Text
      return
    }
    Start-Sleep -Milliseconds 800
  }
  Save-Screen 'failed'
  throw "UI did not become ready: $Text"
}

function Dismiss-ImportNotice {
  $close=Read-Ui | Where-Object { $_.Id -eq 'course-notice-close' -or $_.Id.EndsWith('/course-notice-close') } | Select-Object -Last 1
  if($close){Tap-Node $close}
}

function Go-Week([int]$Week) {
  for ($attempt = 0; $attempt -lt 61; $attempt++) {
    $node = Read-Ui | Where-Object { $_.Id -eq 'course-current-week' -or $_.Id.EndsWith('/course-current-week') } | Select-Object -Last 1
    if (!$node) { throw 'Week selector missing' }
    $current = [int]([regex]::Match($node.Text, '\d+').Value)
    if ($current -eq $Week) { return }
    Tap-Ui $(if ($current -gt $Week) { 'course-prev-week' } else { 'course-next-week' })
  }
  throw 'Could not select teaching week'
}

if ($taskOnlyFunctions) { return }

# Only run against a known empty/anonymous-fixture emulator, never personal courses.
Cold-Start
Tap-Ui '课表'
Save-Screen 'before'
Tap-Ui 'schedule-import-course'
Assert-Ui '读取课表'
Tap-Ui 'course-system-zhengfang'
Set-InputId 'course-url' 'http://127.0.0.1:18765/portal.html'
Tap-Ui 'course-go'
Start-Sleep -Seconds 2
Wait-Ui '匿名样本'
Assert-Ui '读取课表'
Tap-Ui '打开正方课表'
Start-Sleep -Seconds 2
Wait-Ui '正方匿名课表'
Assert-Ui '读取课表'
Save-Screen 'browser'
Tap-Ui 'course-read'
Start-Sleep -Seconds 2
Wait-Ui '3 条上课安排'
Assert-Enabled 'course-save' $false
Tap-Ui 'course-start-date'
Tap-Ui 'course-date-cancel'
Assert-Enabled 'course-save' $false
Set-InputId 'course-start-date' '2026-09-09'
Assert-Ui '第 2 周始于：09/14'
$replace = @(Read-Ui | Where-Object { $_.Id -eq 'course-confirm-replace' }).Count -gt 0
if ($replace) { Tap-Ui 'course-confirm-replace' }
Assert-Enabled 'course-save' $true
Save-Screen 'preview'
Tap-Ui 'course-save'
Assert-Ui '开学 2026-09-09'
Go-Week 1
Tap-Ui 'course-day-0'
Assert-Ui '尚未开学'
Assert-Ui '高等数学' $false
Tap-Ui 'course-day-2'
Assert-Ui '计算机网络'
Assert-Ui '第1节'
Tap-Ui 'course-day-6'
Assert-Ui '大学英语'
Go-Week 2
Assert-Ui '大学英语' $false
Tap-Ui 'course-day-0'
Assert-Ui '高等数学'
Save-Screen 'natural-week'
Cold-Start
Tap-Ui '课表'
Assert-Ui '开学 2026-09-09'
Go-Week 1
Tap-Ui 'course-day-2'
Assert-Ui '计算机网络'

Tap-Ui 'schedule-import-course'
Tap-Ui 'course-system-qiangzhi'
Set-InputId 'course-url' 'http://127.0.0.1:18765/qiangzhi.html'
Tap-Ui 'course-go'
Start-Sleep -Seconds 2
Assert-Ui '读取课表'
Tap-Ui 'course-read'
Start-Sleep -Seconds 2
Wait-Ui '2 条上课安排'
Assert-Enabled 'course-save' $false
Set-InputId 'course-start-date' '2026-09-09'
Assert-Enabled 'course-save' $false
Tap-Ui 'course-confirm-replace'
Assert-Enabled 'course-save' $true
Save-Screen 'qiangzhi-preview'
Tap-Ui 'course-save'
Go-Week 1
Tap-Ui 'course-day-2'
Assert-Ui '计算机网络'
Go-Week 2
Assert-Ui '计算机网络' $false
Go-Week 10
Assert-Ui '计算机网络'
Tap-Ui 'course-day-5'
Assert-Ui '人工智能导论'
Cold-Start
Tap-Ui '课表'
Assert-Ui '开学 2026-09-09'
Go-Week 1
Tap-Ui 'course-day-2'
Assert-Ui '计算机网络'
Save-Screen 'restored'

Tap-Ui 'schedule-import-course'
Set-InputId 'course-url' 'http://127.0.0.1:18765/not-course.html'
Tap-Ui 'course-system-zhengfang'
Tap-Ui 'course-go'
Start-Sleep -Seconds 2
Tap-Ui 'course-read'
Start-Sleep -Seconds 2
Wait-Ui '请进入新版正方个人课表'
Assert-Ui '读取课表'
Tap-Ui 'course-import-close'
Assert-Ui '开学 2026-09-09'
Assert-Ui '计算机网络'
Write-Output "COURSE IMPORT COMPLETED: $script:checks assertions [$Platform]; 3 process cold starts"
