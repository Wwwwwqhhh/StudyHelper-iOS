#Requires -Version 7.0
param(
  [ValidateSet('Android', 'Harmony')]
  [string]$Platform = 'Android',
  [string]$Serial = '',
  [string]$DeviceToolPath = '',
  [switch]$FunctionsOnly,
  [switch]$DemoFlowOnly,
  [string]$ScreenshotDirectory = (Join-Path $env:TEMP 'StudyHelper-persistence-smoke')
)

$ErrorActionPreference = 'Stop'
if (!$Serial) { $Serial = if ($Platform -eq 'Android') { 'emulator-5554' } else { '127.0.0.1:5557' } }
if ($Platform -eq 'Android' -and !$Serial.StartsWith('emulator-')) { throw 'Only Android emulators are allowed.' }
if ($Platform -eq 'Harmony' -and !$Serial.StartsWith('127.0.0.1:')) { throw 'Only local Harmony emulators are allowed.' }
if (!$DeviceToolPath) {
  $DeviceToolPath = if ($Platform -eq 'Android') {
    Join-Path $env:LOCALAPPDATA 'Android/Sdk/platform-tools/adb.exe'
  } elseif ($env:DEVECO_SDK_HOME) {
    Join-Path $env:DEVECO_SDK_HOME 'default/openharmony/toolchains/hdc.exe'
  } else { throw 'Supply -DeviceToolPath for hdc, or set DEVECO_SDK_HOME.' }
}
if (!(Test-Path -LiteralPath $DeviceToolPath)) { throw 'Device tool was not found.' }
New-Item -ItemType Directory -Path $ScreenshotDirectory -Force | Out-Null
$script:checks = 0
$testTitle = 'Persist' + (Get-Date -Format 'MMddHHmmss')
$editedTitle = $testTitle + 'Edit'
$snapshot = Join-Path $ScreenshotDirectory ($Platform + '-layout.json')

function Device([string[]]$Arguments) {
  $targetArgs = if ($Platform -eq 'Android') { @('-s', $Serial) } else { @('-t', $Serial) }
  $output = & $DeviceToolPath @targetArgs @Arguments 2>&1
  if ($LASTEXITCODE -ne 0) { throw "Device command failed: $($Arguments[0])" }
  return $output
}

function Flatten-Harmony($Node) {
  if ($Node.attributes) {
    $a = $Node.attributes
    [pscustomobject]@{ Text=[string]$a.text; Description=[string]$a.description; Hint=[string]$a.hint;
      Type=[string]$a.type; Bounds=[string]$a.bounds; Id=[string]$a.id; Enabled=[string]$a.enabled; Checked=[string]$a.checked }
  }
  foreach ($child in $Node.children) { Flatten-Harmony $child }
}

function Read-Ui {
  if ($Platform -eq 'Android') {
    for ($attempt = 0; $attempt -lt 4; $attempt++) {
      try {
        Device @('shell', 'uiautomator', 'dump', '/sdcard/studyhelper-persistence.xml') | Out-Null
        break
      } catch {
        if ($attempt -eq 3) { throw }
        Start-Sleep -Milliseconds 600
      }
    }
    $xml = [xml]((Device @('shell', 'cat', '/sdcard/studyhelper-persistence.xml')) -join "`n")
    foreach ($node in $xml.SelectNodes('//node')) {
      [pscustomobject]@{ Text=$node.text; Description=$node.GetAttribute('content-desc');
        Hint=$node.GetAttribute('hint'); Type=$node.class; Bounds=$node.bounds; Id=$node.GetAttribute('resource-id'); Enabled=$node.enabled; Checked=$node.GetAttribute('checked') }
    }
  } else {
    Device @('shell', 'uitest', 'dumpLayout', '-p', '/data/local/tmp/studyhelper-persistence.json') | Out-Null
    Device @('file', 'recv', '/data/local/tmp/studyhelper-persistence.json', $snapshot) | Out-Null
    Flatten-Harmony (Get-Content -LiteralPath $snapshot -Raw | ConvertFrom-Json)
  }
}

function Tap-Node($Node) {
  $coordinates = [regex]::Matches($Node.Bounds, '-?\d+')
  if ($coordinates.Count -ne 4) { throw 'Invalid UI bounds.' }
  $x = [int](([int]$coordinates[0].Value + [int]$coordinates[2].Value) / 2)
  $y = [int](([int]$coordinates[1].Value + [int]$coordinates[3].Value) / 2)
  if ($Platform -eq 'Android') { Device @('shell', 'input', 'tap', "$x", "$y") | Out-Null }
  else { Device @('shell', 'uitest', 'uiInput', 'click', "$x", "$y") | Out-Null }
  Start-Sleep -Milliseconds 1000
}

function Tap-Ui([string]$Label) {
  $nodes = @(Read-Ui)
  $node = $nodes | Where-Object {
    $_.Text -eq $Label -or $_.Id -eq $Label -or $_.Id.EndsWith('/' + $Label) -or
      $_.Description -eq $Label -or $_.Description.StartsWith($Label + '，')
  } | Select-Object -Last 1
  if (!$node) { throw "UI control was not found: $Label" }
  Tap-Node $node
}

function Scroll-ToUi([string]$Label) {
  for ($attempt = 0; $attempt -lt 20; $attempt += 1) {
    $nodes = @(Read-Ui)
    $scroll = $nodes | Where-Object { $_.Type -eq 'Scroll' -or $_.Type -eq 'android.widget.ScrollView' } |
      Select-Object -First 1
    if (!$scroll) { throw 'Scrollable task list was not found.' }
    $bounds = [regex]::Matches($scroll.Bounds, '-?\d+')
    $x = [int](([int]$bounds[0].Value + [int]$bounds[2].Value) / 2)
    $top = [int]$bounds[1].Value
    $height = [int]$bounds[3].Value - $top
    $matching = @($nodes | Where-Object {
      if ($_.Text -ne $Label -and !$_.Id.EndsWith($Label)) { return $false }
      $targetBounds = [regex]::Matches($_.Bounds, '-?\d+')
      return [int]$targetBounds[1].Value -ge $top + 30 -and
        [int]$targetBounds[3].Value -lt $top + $height - 160
    })
    if ($matching.Count -gt 0) { return }
    $fromY = [int]($top + $height * 0.8)
    $toY = [int]($top + $height * 0.3)
    if ($Platform -eq 'Android') { Device @('shell', 'input', 'swipe', "$x", "$fromY", "$x", "$toY", '400') | Out-Null }
    else { Device @('shell', 'uitest', 'uiInput', 'swipe', "$x", "$fromY", "$x", "$toY", '600') | Out-Null }
    Start-Sleep -Milliseconds 500
  }
  throw "Could not scroll to: $Label"
}

function Assert-Ui([string]$Text, [bool]$Present = $true) {
  $nodes = @(Read-Ui)
  $found = @($nodes | Where-Object { $_.Text.Contains($Text) -or $_.Description.Contains($Text) }).Count -gt 0
  if ($found -ne $Present) { throw "Unexpected UI state: $Text (expected presence: $Present)" }
  $script:checks += 1
  Write-Output "PASS $script:checks [$Platform] $Text"
}

function Find-ControlId([string]$Prefix, [string]$Label) {
  $nodes = @(Read-Ui)
  $titles = @($nodes | Where-Object { $_.Text -eq $Label })
  $accessible = $nodes | Where-Object { $_.Id.Contains($Prefix) -and $_.Description.EndsWith('：' + $Label) } |
    Select-Object -First 1
  if ($accessible) { return ($accessible.Id -split '/')[-1] }
  $control = $nodes | Where-Object {
    if (!$_.Id.Contains($Prefix)) { return $false }
    if ($_.Description.EndsWith('：' + $Label)) { return $true }
    $bounds = [regex]::Matches($_.Bounds, '-?\d+')
    foreach ($title in $titles) {
      $titleBounds = [regex]::Matches($title.Bounds, '-?\d+')
      if ($Prefix -eq 'task-edit-') {
        $distance = [math]::Abs(([int]$bounds[1].Value + [int]$bounds[3].Value) / 2 -
          ([int]$titleBounds[1].Value + [int]$titleBounds[3].Value) / 2)
        if ($distance -lt 200) { return $true }
      } elseif ([int]$bounds[1].Value -le [int]$titleBounds[1].Value -and
          [int]$bounds[3].Value -ge [int]$titleBounds[3].Value) { return $true }
    }
    return $false
  } | Select-Object -First 1
  if (!$control) { throw "Control ID not found: $Prefix" }
  return ($control.Id -split '/')[-1]
}

function Set-Input([int]$Index, [string]$Text) {
  $inputs = @(Read-Ui | Where-Object { $_.Type -eq 'android.widget.EditText' -or $_.Type -eq 'TextInput' -or $_.Id.EndsWith('chat-draft') })
  if ($inputs.Count -le $Index) { throw 'Input field was not found.' }
  Tap-Node $inputs[$Index]
  if ($Platform -eq 'Android') {
    Device @('shell', 'input', 'keycombination', '113', '29') | Out-Null
    foreach ($character in $Text.ToCharArray()) {
      if ($character -eq ' ') { Device @('shell', 'input', 'keyevent', '62') | Out-Null }
      else { Device @('shell', 'input', 'text', $character.ToString()) | Out-Null }
      Start-Sleep -Milliseconds 160
    }
    Device @('shell', 'input', 'keyevent', '4') | Out-Null
  } else {
    Device @('shell', 'uitest', 'uiInput', 'keyEvent', '2072', '2017') | Out-Null
    Device @('shell', 'uitest', 'uiInput', 'text', $Text) | Out-Null
    Device @('shell', 'uitest', 'uiInput', 'keyEvent', 'Back') | Out-Null
  }
  Start-Sleep -Milliseconds 1200
  $inputs = @(Read-Ui | Where-Object { $_.Type -eq 'android.widget.EditText' -or $_.Type -eq 'TextInput' -or $_.Id.EndsWith('chat-draft') })
  if ($inputs.Count -le $Index -or $inputs[$Index].Text -ne $Text) {
    throw "Input did not match the requested text at index $Index."
  }
}

function Save-Screen([string]$Name) {
  $extension = if ($Platform -eq 'Android') { '.png' } else { '.jpeg' }
  $local = Join-Path $ScreenshotDirectory ($Platform + '-' + $Name + $extension)
  if ($Platform -eq 'Android') {
    for ($attempt = 0; $attempt -lt 3; $attempt++) {
      try {
        Device @('shell', 'screencap', '-p', '/sdcard/studyhelper-persistence.png') | Out-Null
        Device @('pull', '/sdcard/studyhelper-persistence.png', $local) | Out-Null
        break
      } catch {
        if ($attempt -eq 2) { throw }
        Start-Sleep -Milliseconds 500
      }
    }
  } else {
    Device @('shell', 'snapshot_display', '-f', '/data/local/tmp/studyhelper-persistence.jpeg') | Out-Null
    Device @('file', 'recv', '/data/local/tmp/studyhelper-persistence.jpeg', $local) | Out-Null
  }
  if (!(Test-Path -LiteralPath $local) -or (Get-Item -LiteralPath $local).Length -eq 0) {
    throw 'Screenshot was not actually saved.'
  }
}

function Cold-Start {
  if ($Platform -eq 'Android') {
    Device @('shell', 'am', 'force-stop', 'com.hdukk.studyhelper') | Out-Null
    Start-Sleep -Milliseconds 500
    Device @('shell', 'am', 'start', '-W', '-n', 'com.hdukk.studyhelper/.EntryEntryAbilityActivity') | Out-Null
  } else {
    Device @('shell', 'aa', 'force-stop', 'com.hdukk.studyhelper') | Out-Null
    Start-Sleep -Milliseconds 700
    Device @('shell', 'aa', 'start', '-a', 'EntryAbility', '-b', 'com.hdukk.studyhelper') | Out-Null
  }
  $ready = $false
  for ($attempt = 0; $attempt -lt 8; $attempt += 1) {
    Start-Sleep -Milliseconds 800
    if (@(Read-Ui | Where-Object { $_.Text -eq '学伴' -or $_.Description.StartsWith('学伴，') }).Count -gt 0) {
      $ready = $true
      break
    }
    if ($attempt -eq 3 -and $Platform -eq 'Harmony') {
      Device @('shell', 'aa', 'start', '-a', 'EntryAbility', '-b', 'com.hdukk.studyhelper') | Out-Null
    }
  }
  if (!$ready) { throw 'App did not display its navigation after cold start.' }
  Assert-Ui '本地记录读取失败' $false
}

if ($FunctionsOnly) { return }

if ($DemoFlowOnly) {
  Cold-Start
  Tap-Ui '学伴'
  Tap-Ui 'new-conversation'
  Assert-Ui '模拟对话 · 无云端请求'
  Tap-Ui '历史会话'
  $demoSession = Find-ControlId 'session-open-' '新对话'
  Tap-Ui '关闭'
  Tap-Ui '帮我记一项作业'
  Start-Sleep -Milliseconds 1000
  Assert-Ui '它什么时候截止'
  Cold-Start
  Tap-Ui '学伴'
  Assert-Ui '它什么时候截止'
  Tap-Ui '周五 18:00'
  Start-Sleep -Milliseconds 1000
  Assert-Ui '等待确认'
  Cold-Start
  Tap-Ui '学伴'
  Assert-Ui '等待确认'
  Save-Screen 'pending-confirmation'
  Tap-Ui '取消'
  Assert-Ui '已取消，没有添加作业'
  Cold-Start
  Tap-Ui '学伴'
  Assert-Ui '已取消，没有添加作业'
  Assert-Ui '等待确认' $false
  Tap-Ui '帮我记一项作业'
  Start-Sleep -Milliseconds 1000
  Tap-Ui '周五 18:00'
  Start-Sleep -Milliseconds 1000
  Tap-Ui '确认添加'
  Assert-Ui '已将演示作业'
  Cold-Start
  Tap-Ui '学伴'
  Assert-Ui '已将演示作业'
  Assert-Ui '等待确认' $false
  Tap-Ui '作业'
  Scroll-ToUi '数据库实验报告'
  Assert-Ui '数据库实验报告'
  Tap-Ui (Find-ControlId 'task-edit-' '数据库实验报告')
  Tap-Ui '删除这项作业'
  Tap-Ui 'confirm-deletion'
  Tap-Ui '学伴'
  Tap-Ui '历史会话'
  Tap-Ui $demoSession.Replace('session-open-', 'session-delete-')
  Tap-Ui 'confirm-deletion'
  Tap-Ui '关闭'
  Write-Output "DEMO PERSISTENCE COMPLETED: $checks checks passed on $Platform."
  return
}

# This script never clears keys or contacts a model. Use an unconfigured test device.
Cold-Start
Tap-Ui '学伴'
Tap-Ui 'new-conversation'
Assert-Ui '模拟对话 · 无云端请求'
Tap-Ui '今天有什么课？'
Start-Sleep -Milliseconds 900
Assert-Ui '不会用固定示例冒充真实安排'
Save-Screen 'chat'
Tap-Ui '历史会话'
$testSessionControl = Find-ControlId 'session-open-' '今天有什么课？'
Tap-Ui '关闭'
Cold-Start
Tap-Ui '学伴'
Assert-Ui '不会用固定示例冒充真实安排'
Tap-Ui 'new-conversation'
Assert-Ui '不会用固定示例冒充真实安排' $false
Tap-Ui '历史会话'
Assert-Ui '今天有什么课？'
Save-Screen 'history'
Tap-Ui $testSessionControl
Assert-Ui '不会用固定示例冒充真实安排'

Tap-Ui '作业'
Tap-Ui 'add-task'
Set-Input 0 $testTitle
Set-Input 1 'PersistenceCourse'
Set-Input 2 '2026-10-23 18:00'
Tap-Ui '加入学习清单'
Scroll-ToUi $testTitle
Assert-Ui $testTitle
Save-Screen 'tasks'
Cold-Start
Tap-Ui '作业'
Scroll-ToUi $testTitle
Assert-Ui $testTitle

$taskControl = Find-ControlId 'task-edit-' $testTitle
Tap-Ui $taskControl
Set-Input 0 $editedTitle
Tap-Ui '保存修改'
Scroll-ToUi $editedTitle
Assert-Ui $editedTitle
Cold-Start
Tap-Ui '作业'
Scroll-ToUi $editedTitle
Assert-Ui $editedTitle
Save-Screen 'edited'

Tap-Ui $taskControl.Replace('task-edit-', 'task-toggle-')
Cold-Start
Tap-Ui '作业'
Tap-Ui '已完成'
Scroll-ToUi $editedTitle
Assert-Ui $editedTitle
Save-Screen 'completed'
Tap-Ui '全部'
Scroll-ToUi $editedTitle

Tap-Ui $taskControl
Tap-Ui '删除这项作业'
Tap-Ui '取消'
Assert-Ui '保存修改'
Tap-Ui '删除这项作业'
Tap-Ui '删除'
Assert-Ui $editedTitle $false
Cold-Start
Tap-Ui '作业'
Assert-Ui $editedTitle $false

Tap-Ui '学伴'
Tap-Ui '历史会话'
Tap-Ui $testSessionControl.Replace('session-open-', 'session-delete-')
Tap-Ui '取消'
Assert-Ui '把聊过的，留在这里。'
Tap-Ui $testSessionControl.Replace('session-open-', 'session-delete-')
Tap-Ui '删除'
if (@(Read-Ui | Where-Object { $_.Id.EndsWith($testSessionControl) }).Count -ne 0) {
  throw 'Deleted conversation remains in history.'
}
$script:checks += 1
Write-Output "PASS $script:checks [$Platform] confirmed history deletion"
Tap-Ui '关闭'
Cold-Start
Tap-Ui '学伴'
Tap-Ui '历史会话'
if (@(Read-Ui | Where-Object { $_.Id.EndsWith($testSessionControl) }).Count -ne 0) {
  throw 'Deleted conversation returned after restart.'
}
$script:checks += 1
Write-Output "PASS $script:checks [$Platform] history deletion persisted"
Tap-Ui '关闭'
Write-Output "PERSISTENCE SMOKE COMPLETED: $checks checks passed on $Platform. Review screenshots in $ScreenshotDirectory"
