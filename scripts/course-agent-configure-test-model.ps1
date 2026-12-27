#Requires -Version 7.0
param(
  [ValidateSet('Android','Harmony')][string]$Platform,
  [Parameter(Mandatory=$true)][string]$Serial,
  [string]$DeviceToolPath = '',
  [switch]$FunctionsOnly,
  [string]$CredentialFile = (Join-Path $PSScriptRoot '../.local/course-agent-credential.json')
)
$ErrorActionPreference='Stop'
$taskConfigureFunctionsOnly=[bool]$FunctionsOnly
. (Join-Path $PSScriptRoot 'course-import-smoke.ps1') -Platform $Platform -Serial $Serial `
  -DeviceToolPath $DeviceToolPath -FunctionsOnly
if ($Serial -notin @('emulator-5560','127.0.0.1:5555')) { throw 'Use only the explicitly created anonymous test targets.' }
$connection=Get-Content -LiteralPath $CredentialFile -Raw | ConvertFrom-Json
$model=(Get-Content (Join-Path $PSScriptRoot '../.local/course-agent-test-model.json') -Raw | ConvertFrom-Json).model

function Set-TestField([string]$Id,[string]$Value) {
  $node=Read-Ui | Where-Object { $_.Id -eq $Id -or $_.Id.EndsWith('/'+$Id) } | Select-Object -First 1
  if (!$node) { throw "Test field missing: $Id" }
  if($Platform -eq 'Android') {
    for($attempt=0;$attempt -lt 3;$attempt++) {
    $node=Read-Ui | Where-Object { $_.Id -eq $Id -or $_.Id.EndsWith('/'+$Id) } | Select-Object -First 1
    Tap-Node $node
    # ArkUI-X does not consistently handle Ctrl+A in a prefilled Android field.
    Device @('shell','input','keyevent','123') | Out-Null
    Device (@('shell','input','keyevent') + (@('67') * 512)) | Out-Null
    Start-Sleep -Milliseconds 1000
    # Native key delivery can lag behind a batch; type at the same rate as the existing smoke helper.
    foreach($character in $Value.ToCharArray()) {
      Device @('shell','input','text',$character.ToString()) | Out-Null
      Start-Sleep -Milliseconds 400
    }
    Device @('shell','input','keyevent','4') | Out-Null
    Start-Sleep -Milliseconds 800
    if($Id -eq 'ai-api-key'){return} # Validate the secret through authentication, never through an accessibility dump.
    $filled=Read-Ui | Where-Object { $_.Id -eq $Id -or $_.Id.EndsWith('/'+$Id) } | Select-Object -First 1
    if($filled.Text -eq $Value){return}
    }
    throw "Test input did not match at field $Id; value was not logged."
  } else {
    Tap-Node $node
    $ime=Read-Ui | Where-Object Id -eq 'Paf.Permission.button_cancel' | Select-Object -First 1
    if($ime){Tap-Node $ime}
    Device @('shell','uitest','uiInput','keyEvent','2072','2017') | Out-Null
    Device @('shell','uitest','uiInput','text',$Value) | Out-Null
    Device @('shell','uitest','uiInput','keyEvent','2054') | Out-Null
  }
}
function Scroll-TestSettings([string]$Id) {
  for($attempt=0;$attempt -lt 6;$attempt++) {
    $nodes=@(Read-Ui)
    $scroll=$nodes | Where-Object { $_.Type -eq 'Scroll' -or $_.Type -eq 'android.widget.ScrollView' } | Select-Object -Last 1
    if(!$scroll){throw 'Settings scroll view missing'}
    $b=[regex]::Matches($scroll.Bounds,'-?\d+')
    $top=[int]$b[1].Value;$bottom=[int]$b[3].Value
    $field=$nodes | Where-Object { $_.Id -eq $Id -or $_.Id.EndsWith('/'+$Id) } | Select-Object -First 1
    if($field){$f=[regex]::Matches($field.Bounds,'-?\d+');if([int]$f[1].Value -ge $top -and [int]$f[3].Value -lt $bottom-100){return}}
    $x=[int](([int]$b[0].Value+[int]$b[2].Value)/2)
    $from=[int]($bottom-100);$to=[int]($top+100)
    if($Platform -eq 'Android'){Device @('shell','input','swipe',"$x","$from","$x","$to",'500') | Out-Null}
    else{Device @('shell','uitest','uiInput','swipe',"$x","$from","$x","$to",'600') | Out-Null}
  }
  throw 'Could not expose model selection field'
}
if($taskConfigureFunctionsOnly){return}
Cold-Start
Tap-Ui '学伴'
Tap-Ui 'app-settings'
Tap-Ui 'settings-ai-connection'
Set-TestField 'ai-api-url' $connection.baseUrl
Set-TestField 'ai-api-key' $connection.apiKey
Tap-Ui '获取模型列表'
Wait-Ui '请选择支持文本对话的模型'
Scroll-TestSettings 'ai-model-filter'
Set-TestField 'ai-model-filter' $model
Tap-Ui '点击选择模型'
Tap-Ui $model
Tap-Ui 'settings-ai-tools'
$toggle=Read-Ui | Where-Object { $_.Id -eq 'ai-tools-enabled' -or $_.Id.EndsWith('/ai-tools-enabled') } | Select-Object -Last 1
if ($toggle.Checked -eq 'false') { Tap-Node $toggle }
elseif ($toggle.Checked -ne 'true') { throw 'Tool toggle state unavailable' }
$permission=Read-Ui | Where-Object { $_.Id -eq 'ai-tool-open_course_import' -or $_.Id.EndsWith('/ai-tool-open_course_import') } | Select-Object -Last 1
if ($permission.Checked -eq 'false') { Tap-Node $permission }
elseif ($permission.Checked -ne 'true') { throw 'Import permission state unavailable' }
Tap-Ui 'ai-tools-close'
Tap-Ui 'settings-close'
Write-Output "Configured anonymous model test target [$Platform] with tool calling. Credential was not logged."
$connection=$null
