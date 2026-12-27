#Requires -Version 7.0
param([ValidateSet('Android','Harmony')][string]$Platform,[Parameter(Mandatory=$true)][string]$Serial,
  [string]$DeviceToolPath='', [string]$ScreenshotDirectory=(Join-Path $env:TEMP 'StudyHelper-course-times-20261027'))
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'course-import-smoke.ps1') -Platform $Platform -Serial $Serial `
  -DeviceToolPath $DeviceToolPath -ScreenshotDirectory $ScreenshotDirectory -FunctionsOnly
function Scroll-TimeControl([string]$Id) {
  for($attempt=0;$attempt -lt 16;$attempt++) {
    $nodes=@(Read-Ui)
    $scroll=$nodes | Where-Object { $_.Type -in @('Scroll','android.widget.ScrollView') } | Select-Object -Last 1
    $b=[regex]::Matches($scroll.Bounds,'-?\d+');$top=[int]$b[1].Value;$bottom=[int]$b[3].Value
    $node=$nodes | Where-Object { $_.Id -eq $Id -or $_.Id.EndsWith('/'+$Id) } | Select-Object -Last 1
    if($node){$n=[regex]::Matches($node.Bounds,'-?\d+');if([int]$n[1].Value -ge $top+10 -and [int]$n[3].Value -lt $bottom-30){return}}
    $visibleSections=@($nodes | Where-Object { $_.Id -match 'course-time-start-\d+$' } | Where-Object { $v=[regex]::Matches($_.Bounds,'-?\d+');[int]$v[1].Value -ge $top -and [int]$v[3].Value -le $bottom } | ForEach-Object { [int]([regex]::Match($_.Id,'\d+$').Value) })
    $targetSection=if($Id -match '(start|end)-(\d+)$'){[int]$Matches[2]}elseif($Id -in @('course-time-add','course-time-remove')){31}else{0}
    $up=($node -and [int]$n[3].Value -gt 0 -and [int]$n[1].Value -lt $top) -or ($visibleSections.Count -gt 0 -and $targetSection -lt ($visibleSections | Measure-Object -Minimum).Minimum)
    # Drag the row's left padding: Android text inputs can consume a drag through their center.
    $x=[int]$b[0].Value+30
    $from=if($up){$top+70}else{$bottom-70}
    $to=if($up){[int]($top+($bottom-$top)*0.45)}else{[int]($top+($bottom-$top)*0.55)}
    if($Platform -eq 'Android'){Device @('shell','input','swipe',"$x","$from","$x","$to",'400') | Out-Null}
    else{Device @('shell','uitest','uiInput','swipe',"$x","$from","$x","$to",'600') | Out-Null}
  }
  throw "Time control is not visible: $Id"
}
function Assert-Field([string]$Id,[string]$Value) {
  Scroll-TimeControl $Id
  $node=Read-Ui | Where-Object { $_.Id -eq $Id -or $_.Id.EndsWith('/'+$Id) } | Select-Object -Last 1
  if(!$node -or $node.Text -ne $Value){throw "Unexpected time value: $Id"}
  $script:checks++;Write-Output "PASS $script:checks [$Platform] $Id=$Value"
}
function Wait-TimeClosed {
  for($attempt=0;$attempt -lt 12;$attempt++){
    if(@(Read-Ui | Where-Object { $_.Id -eq 'course-time-save' -or $_.Id.EndsWith('/course-time-save') }).Count -eq 0){$script:checks++;return}
    Start-Sleep -Milliseconds 300
  }
  throw 'Time editor did not close after save.'
}
Cold-Start
Tap-Ui 'app-settings'
Tap-Ui 'settings-course-times'
Assert-Field 'course-time-name' '默认'
Assert-Field 'course-time-start-1' '08:05'
Assert-Field 'course-time-end-1' '08:50'
Assert-Field 'course-time-start-6' '13:30'
Assert-Field 'course-time-start-8' '15:15'
Assert-Field 'course-time-end-17' '23:30'
Scroll-TimeControl 'course-time-end-1'
Assert-Enabled 'course-time-end-1' $false
Save-Screen 'default-time-editor'
Scroll-TimeControl 'course-time-start-1'
Set-InputId 'course-time-start-1' '08:00'
Assert-Field 'course-time-end-1' '08:45'
Tap-Ui 'course-time-save'
Wait-TimeClosed
Cold-Start
Tap-Ui 'app-settings'
Tap-Ui 'settings-course-times'
Assert-Field 'course-time-start-1' '08:00'
Assert-Field 'course-time-end-1' '08:45'
Save-Screen 'saved-times-after-cold-start'
Scroll-TimeControl 'course-time-start-1'
Set-InputId 'course-time-start-1' '24:00'
Tap-Ui 'course-time-save'
Wait-Ui '00:00—23:59'
Save-Screen 'invalid-time-blocked'
Tap-Ui 'course-time-cancel'
Tap-Ui 'settings-course-times'
Assert-Field 'course-time-start-1' '08:00'
Scroll-TimeControl 'course-time-start-1'
Set-InputId 'course-time-start-1' '08:05'
Assert-Field 'course-time-end-1' '08:50'
Tap-Ui 'course-time-save'
Wait-TimeClosed
Tap-Ui 'settings-course-times'
Tap-Ui 'course-time-fixed'
Assert-Enabled 'course-time-end-1' $true
Scroll-TimeControl 'course-time-end-1'
Set-InputId 'course-time-end-1' '08:49'
Tap-Ui 'course-time-save'
Wait-TimeClosed
Cold-Start
Tap-Ui 'app-settings'
Tap-Ui 'settings-course-times'
Assert-Field 'course-time-end-1' '08:49'
Assert-Enabled 'course-time-end-1' $true
Tap-Ui 'course-time-fixed'
Assert-Field 'course-time-end-1' '08:50'
Scroll-TimeControl 'course-time-add'
Tap-Ui 'course-time-add'
Wait-Ui '无法继续顺延'
Tap-Ui 'course-time-remove'
Tap-Ui 'course-time-add'
Assert-Field 'course-time-end-17' '23:30'
Save-Screen 'same-day-extension'
Tap-Ui 'course-time-save'
Wait-TimeClosed
Tap-Ui 'settings-course-times'
Scroll-TimeControl 'course-time-start-1'
Set-InputId 'course-time-start-1' '08:10'
Tap-Ui 'course-time-cancel'
Tap-Ui 'settings-course-times'
Assert-Field 'course-time-start-1' '08:05'
Tap-Ui 'course-time-cancel'
Write-Output "Course-time native checks passed [$Platform]: $script:checks; defaults restored and existing courses preserved."
