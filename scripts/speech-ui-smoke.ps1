#Requires -Version 7.0
param([ValidateSet('Android','Harmony')][string]$Platform,
  [Parameter(Mandatory=$true)][string]$Serial, [string]$DeviceToolPath='',
  [switch]$TestDirectRecording,
  [string]$ScreenshotDirectory=(Join-Path $env:TEMP 'StudyHelper-speech-ui'))
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'persistence-smoke.ps1') -Platform $Platform -Serial $Serial `
  -DeviceToolPath $DeviceToolPath -ScreenshotDirectory $ScreenshotDirectory -FunctionsOnly
function Node-Id([string]$Id) {
  Read-Ui | Where-Object { $_.Id -eq $Id -or $_.Id.EndsWith('/'+$Id) } | Select-Object -Last 1
}
function Check([bool]$Condition,[string]$Message) {
  if (!$Condition) { throw $Message }
  $script:checks++; Write-Output "PASS $script:checks [$Platform] $Message"
}
Cold-Start
Tap-Ui '学伴'
for($attempt=0;$attempt -lt 10;$attempt++) {
  if ((Node-Id 'chat-speech-input').Enabled -eq 'true') { break }
  Start-Sleep -Milliseconds 500
}
Check ((Node-Id 'chat-speech-input').Enabled -eq 'true') 'microphone becomes enabled after startup'
Check ($null -ne (Node-Id 'chat-composer')) 'chat actions are grouped in the composer'
Tap-Ui '历史会话'
Check ($null -ne (Node-Id 'chat-history-close')) 'conversation history opens in its drawer'
Save-Screen 'history'
Tap-Ui 'chat-history-close'
Save-Screen 'chat'
Tap-Ui 'app-settings'
Tap-Ui 'settings-speech'
for($attempt=0;$attempt -lt 10;$attempt++) {
  if ((Node-Id 'speech-mode-system').Enabled -eq 'true') { break }
  Start-Sleep -Milliseconds 500
}
Check ((Node-Id 'speech-mode-system').Enabled -eq 'true') 'system default mode is available in settings'
Check ((Node-Id 'speech-mode-cloud').Enabled -eq 'true') 'cloud default mode is available in settings'
Check ($null -ne (Node-Id 'speech-hotwords-input')) 'local hotwords are available in settings'
Save-Screen 'settings'
Tap-Ui 'speech-settings-close'
Assert-Ui '编辑上课时间'
Tap-Ui 'settings-close'
if ($TestDirectRecording) {
  Tap-Ui 'chat-speech-input'
  $nodes=@(Read-Ui)
  $status=$nodes | Where-Object { $_.Id.EndsWith('chat-speech-status') -or $_.Id.EndsWith('chat-speech-notice') } | Select-Object -Last 1
  $permission=@($nodes | Where-Object {
    $_.Id -match 'permission_allow|permission_deny' -or $_.Text -match '使用应用时允许|仅在使用时允许|While using the app'
  }).Count -gt 0
  Check (($status -and $status.Text.Length -gt 0) -or $permission) 'one microphone tap starts permission or recording flow'
  if ($status) { Write-Output "Recording status immediately after one tap: $($status.Text)" }
  if (!$permission) {
    Check (($nodes | Where-Object { $_.Id.EndsWith('chat-draft') }).Count -gt 0) 'voice status remains in the chat composer'
    Check ($null -eq ($nodes | Where-Object { $_.Id.EndsWith('speech-close') })) 'no separate recording panel opens'
    Save-Screen 'inline-recording'
    if ($nodes | Where-Object { $_.Id.EndsWith('chat-speech-cancel') }) { Tap-Ui 'chat-speech-cancel' }
  }
}
Write-Output "Speech UI passed [$Platform]: $script:checks checks."
