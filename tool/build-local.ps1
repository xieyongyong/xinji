[CmdletBinding()]
param(
    [switch]$SkipTests,
    [ValidatePattern('^[a-z0-9-]+$')]
    [string]$Variant = 'privacy-rollback'
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$workspace = Split-Path -Parent $repo
$flutter = Join-Path $workspace 'flutter-sdk/bin/flutter.bat'
$sdk = Join-Path $workspace 'android-sdk'
$jdkRoot = Join-Path $workspace 'jdk17'
$jdk = Get-ChildItem -LiteralPath $jdkRoot -Directory -ErrorAction SilentlyContinue |
    Where-Object { Test-Path (Join-Path $_.FullName 'bin/java.exe') } |
    Sort-Object Name -Descending | Select-Object -First 1

if (!(Test-Path -LiteralPath $flutter) -or !(Test-Path -LiteralPath $sdk) -or !$jdk) {
    throw '本地工具未就绪：需要工作区下的 flutter-sdk、android-sdk 和 jdk17。参阅 docs/privacy-native-cover.md。'
}
if (!(Test-Path (Join-Path $repo 'android/key.properties')) -and !$env:XINJI_KEYSTORE_PATH) {
    throw '缺少原有发布签名，不能生成可覆盖升级的 Release 包。'
}

# All environment changes are process-local; do not alter the user's global Java/proxy settings.
$env:JAVA_HOME = $jdk.FullName
$env:ANDROID_HOME = $sdk
$env:ANDROID_SDK_ROOT = $sdk
$env:ANDROID_USER_HOME = Join-Path $workspace 'android-home'
$env:GRADLE_USER_HOME = Join-Path $workspace 'gradle-cache'
$env:PUB_CACHE = Join-Path $workspace 'pub-cache'
$env:CI = 'true'
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
if (!$env:FLUTTER_STORAGE_BASE_URL) {
    $env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
}

function Assert-CommandSucceeded([string]$Step) {
    if ($LASTEXITCODE -ne 0) { throw "$Step 失败，退出码 $LASTEXITCODE" }
}

Push-Location $repo
try {
    if (!(Test-Path 'android/gradlew.bat')) {
        # The upstream repository keeps part of the Android scaffold out of git.
        # Generate with the same Flutter version and copy missing files only.
        $scaffold = Join-Path $repo '.dart_tool/local-android-scaffold'
        & $flutter create --no-pub --platforms=android --org com.xinji --project-name payslip $scaffold
        Assert-CommandSucceeded '生成 Android 工程骨架'
        $source = Join-Path $scaffold 'android'
        foreach ($file in Get-ChildItem -LiteralPath $source -Recurse -File) {
            if ($file.Name -eq 'local.properties') { continue }
            $relative = $file.FullName.Substring($source.Length + 1)
            $destination = Join-Path (Join-Path $repo 'android') $relative
            if (!(Test-Path -LiteralPath $destination)) {
                New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
                Copy-Item -LiteralPath $file.FullName -Destination $destination
            }
        }
    }
    if (!(Test-Path 'android/local.properties')) {
        $flutterSdk = (Split-Path -Parent (Split-Path -Parent $flutter)).Replace('\', '/')
        $sdkPath = $sdk.Replace('\', '/')
        @("flutter.sdk=$flutterSdk", "sdk.dir=$sdkPath") |
            Set-Content -LiteralPath 'android/local.properties' -Encoding ascii
    }
    if (!(Test-Path '.dart_tool/package_config.json')) {
        & $flutter pub get
        Assert-CommandSucceeded '获取 Flutter 依赖'
    }
    if (!$SkipTests) {
        & $flutter test --no-pub
        Assert-CommandSucceeded 'Flutter 回归测试'
    }
    & $flutter build apk --release --no-pub --target-platform android-arm64
    Assert-CommandSucceeded 'Release 打包'
    $versionLine = (Select-String -LiteralPath 'pubspec.yaml' -Pattern '^version:\s*(.+)$').Matches[0].Groups[1].Value.Trim()
    $version = ($versionLine -split '\+')[0]
    $out = Join-Path $repo 'dist'
    New-Item -ItemType Directory -Path $out -Force | Out-Null
    $apk = Join-Path $out "xinji-$version-$Variant-arm64.apk"
    Copy-Item -LiteralPath 'build/app/outputs/flutter-apk/app-release.apk' -Destination $apk
    $hash = (Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $(Split-Path -Leaf $apk)" | Set-Content -LiteralPath "$apk.sha256" -Encoding ascii
    Write-Output "APK: $apk"
    Write-Output "SHA256: $hash"
} finally { Pop-Location }
