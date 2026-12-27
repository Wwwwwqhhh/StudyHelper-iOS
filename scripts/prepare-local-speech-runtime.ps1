
param([ValidateSet('All','Android','Harmony')][string]$Platform = 'All')
$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$cacheRoot = Join-Path $repoRoot '.local/sherpa-downloads'
$runtimeRoot = Join-Path $repoRoot '.local/sherpa-runtime'
New-Item -ItemType Directory -Path $cacheRoot,$runtimeRoot -Force | Out-Null
$version = 'v1.12.17'

$assets = @(
  @{platform='Android';name="sherpa-onnx-$version-android.tar.bz2";hash='c951ef48d7e35e3099d7c0907f0570091617a48563889f2bebac67e400a936e0'},
  @{platform='Android';name="sherpa-onnx-$version.jar";hash='9f5c07962ed186ece657c01bffc38fb7215fe65e39f47155bf36147d4957aa5c'},
  @{platform='Harmony';abi='arm64-v8a';name="sherpa-onnx-$version-ohos-arm64-v8a.tar.bz2";hash='b75d62f6082f267dfa7dcb4db58e7f51a69f9f8b57f8c77e35e012d38f3c0318'},
  @{platform='Harmony';abi='x86_64';name="sherpa-onnx-$version-ohos-x86_64.tar.bz2";hash='1a921460fa7153ffe992dbdb86325c7270e0ba194eb9babb505d4c200f74b332'}
)
foreach ($asset in $assets) {
  if ($Platform -ne 'All' -and $Platform -ne $asset.platform) { continue }
  $archive = Join-Path $cacheRoot $asset.name
  $valid = (Test-Path -LiteralPath $archive) -and ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant() -eq $asset.hash)

  if (!$valid) {
    & curl.exe --http1.1 --fail --location --retry 2 --connect-timeout 15 --max-time 300 --output $archive "https://github.com/k2-fsa/sherpa-onnx/releases/download/$version/$($asset.name)"
    if ($LASTEXITCODE -ne 0) { throw "Runtime download failed: $($asset.name)" }
  }
  if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant() -ne $asset.hash) { throw "Runtime checksum mismatch: $($asset.name)" }
  if ($asset.platform -eq 'Android') {
    $libs = Join-Path $repoRoot '.arkui-x/android/app/libs'
    New-Item -ItemType Directory -Path $libs -Force | Out-Null
    if ($asset.name.EndsWith('.jar')) { Copy-Item -LiteralPath $archive -Destination $libs -Force }
    else {
      & tar -xf $archive -C $runtimeRoot
      if ($LASTEXITCODE -ne 0) { throw 'Android runtime extraction failed' }
      foreach ($abi in @('arm64-v8a','armeabi-v7a','x86_64')) {
        $destination = Join-Path $libs $abi
        New-Item -ItemType Directory -Path $destination -Force | Out-Null
        foreach ($library in @('libonnxruntime.so','libsherpa-onnx-jni.so')) {
          Copy-Item -LiteralPath (Join-Path $runtimeRoot "jniLibs/$abi/$library") -Destination $destination -Force
        }
      }
    }
  } else {
    & tar -xf $archive -C $runtimeRoot
    if ($LASTEXITCODE -ne 0) { throw 'Harmony runtime extraction failed' }
    $source = Join-Path $runtimeRoot "sherpa-onnx-$version-ohos-$($asset.abi)"
    $destination = Join-Path $runtimeRoot "ohos/$($asset.abi)"
    New-Item -ItemType Directory -Path $destination -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $source 'include'),(Join-Path $source 'lib') -Destination $destination -Recurse -Force
    $libs = Join-Path $repoRoot "entry/libs/$($asset.abi)"
    New-Item -ItemType Directory -Path $libs -Force | Out-Null
    Copy-Item -Path (Join-Path $source 'lib/*.so*') -Destination $libs -Force
  }
  Write-Host "Prepared $($asset.name)"
}
Write-Host 'Speech runtime ready. Model weights remain outside the application package and are downloaded by the user.'
