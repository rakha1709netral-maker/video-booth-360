param([Parameter(ValueFromRemainingArguments = $true)][string[]]$FlutterArguments)
$ErrorActionPreference = 'Stop'
$flutterSdk = if ($env:FLUTTER_SDK) { $env:FLUTTER_SDK } else { 'C:\dev\flutter' }
$androidSdk = if ($env:ANDROID_SDK_ROOT) { $env:ANDROID_SDK_ROOT } else { 'C:\dev\android-sdk' }
$flutterExecutable = Join-Path $flutterSdk 'bin\flutter.bat'
if (!(Test-Path -LiteralPath $flutterExecutable)) { throw "Flutter tidak ditemukan: $flutterExecutable. Set FLUTTER_SDK." }
$env:ANDROID_HOME = $androidSdk
$env:ANDROID_SDK_ROOT = $androidSdk
Push-Location (Split-Path $PSScriptRoot -Parent)
try {
    & $flutterExecutable @FlutterArguments
    exit $LASTEXITCODE
} finally { Pop-Location }
