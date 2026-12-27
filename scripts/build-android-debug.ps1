
param(
  [string]$AcePath = "$env:LOCALAPPDATA\ArkUI-X\Sdk\26.0.0\arkui-x\toolchains\bin\ace.cmd",
  [ValidateSet('arm', 'arm64', 'x86_64')]
  [string]$TargetPlatform = 'x86_64'
)

$ErrorActionPreference = 'Stop'
$taskProjectRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if (!(Test-Path -LiteralPath (Join-Path $taskProjectRoot '.arkui-x/arkui-x-config.json5')) -or
    !(Test-Path -LiteralPath (Join-Path $taskProjectRoot 'entry/src/main/module.json5'))) {
  throw 'StudyHelper project root was not found.'
}
if (!(Test-Path -LiteralPath $AcePath)) { throw 'ACE was not found; supply -AcePath.' }

Push-Location -LiteralPath $taskProjectRoot
try {


  if (!$env:ANDROID_HOME -and !$env:ANDROID_SDK_ROOT) {
    $taskDefaultAndroidSdk = Join-Path $env:LOCALAPPDATA 'Android/Sdk'
    if (Test-Path -LiteralPath (Join-Path $taskDefaultAndroidSdk 'platform-tools')) { $env:ANDROID_HOME = $taskDefaultAndroidSdk }
  }
  if (!$env:JAVA_HOME) {
    $taskLocalProperties = Join-Path $taskProjectRoot 'local.properties'
    if (Test-Path -LiteralPath $taskLocalProperties) {
      $taskNodeSetting = Get-Content -LiteralPath $taskLocalProperties | Where-Object { $_ -match '^nodejs\.dir=' } | Select-Object -First 1
      if ($taskNodeSetting) {
        $taskNodeDirectory = $taskNodeSetting.Substring('nodejs.dir='.Length).Replace('\\','\').Replace('\:',':')
        $taskDevEcoHome = Split-Path -Parent (Split-Path -Parent $taskNodeDirectory)
        $taskJavaHome = Join-Path $taskDevEcoHome 'jbr'
        if (Test-Path -LiteralPath (Join-Path $taskJavaHome 'bin/java.exe')) { $env:JAVA_HOME = $taskJavaHome }
      }
    }
  }
  $taskAbi = @{arm='armeabi-v7a';arm64='arm64-v8a';x86_64='x86_64'}[$TargetPlatform]
  Push-Location -LiteralPath (Join-Path $taskProjectRoot '.arkui-x/android')
  try {
    & '.\gradlew.bat' ':app:assembleDebug' "-ParkuiXAcePath=$AcePath" "-ParkuiXTargetAbis=$taskAbi" '--console=plain'
    if ($LASTEXITCODE -ne 0) { throw 'APK build failed. See the first Gradle/ACE error above.' }
  } finally { Pop-Location }

  # 验证安装包本身，防止编译成功但手机端出现 undefined 原生组件。
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $taskApkPath = Join-Path $taskProjectRoot '.arkui-x/android/app/build/outputs/apk/debug/app-debug.apk'
  $taskArchive = [System.IO.Compression.ZipFile]::OpenRead($taskApkPath)
  try {
    $taskNames = @($taskArchive.Entries | ForEach-Object { $_.FullName })
    foreach ($taskAsset in @(
      'assets/arkui-x/entry/module.json',
      'assets/arkui-x/entry/ets/modules.abc',
      'assets/arkui-x/entry/resources.index',
      'assets/arkui-x/systemres/resources.index'
    )) {
      $taskEntry = $taskArchive.GetEntry($taskAsset)
      if ($null -eq $taskEntry -or $taskEntry.Length -eq 0) {
        throw "APK is missing $taskAsset; it would launch as a blank shell."
      }
    }
    $taskAbis = @($taskNames | Where-Object { $_ -match '^lib/[^/]+/libarkui_android\.so$' } |
      ForEach-Object { $_.Split('/')[1] } | Select-Object -Unique)
    # 从最终 APK 推导实际架构，逐个检查依赖，不能仅凭构建参数推断库已经打包。
    if ($taskAbis.Count -eq 0) { throw 'APK has no ArkUI runtime.' }
    foreach ($taskAbi in $taskAbis) {
      foreach ($taskLibrary in @('libnet_http.so', 'libdata_preferences.so', 'libfile_fs.so', 'libfile_hash.so',
        'libdata_relationalstore.so', 'libweb_webview.so', 'libonnxruntime.so', 'libsherpa-onnx-jni.so')) {
        if ($taskNames -notcontains "lib/$taskAbi/$taskLibrary") {
          throw "APK is missing $taskAbi/$taskLibrary."
        }
      }
    }
    if ($taskNames | Where-Object { $_ -match '\.onnx$' }) {
      throw 'APK unexpectedly contains model weights; the Paraformer model must be downloaded by the user.'
    }
    Write-Host ('Verified APK native components: ' + ($taskAbis -join ', '))
    if ($TargetPlatform -eq 'x86_64' -and $taskAbis -notcontains 'x86_64') {
      throw 'The x86_64 target did not produce an x86_64 ArkUI runtime. Check Gradle abiFilters.'
    }
  } finally {
    $taskArchive.Dispose()
  }
} finally {
  Pop-Location
}
