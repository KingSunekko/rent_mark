param(
    [Parameter(Mandatory = $true)]
    [Uri]$ApiBaseUrl
)

$ErrorActionPreference = 'Stop'
$frontendRoot = Split-Path -Parent $PSScriptRoot
$androidStudioJava = Join-Path $env:ProgramFiles 'Android/Android Studio/jbr'
if (-not $env:JAVA_HOME -and (Test-Path -LiteralPath (Join-Path $androidStudioJava 'bin/java.exe'))) {
    $env:JAVA_HOME = $androidStudioJava
}

if ($ApiBaseUrl.Scheme -ne 'https' -or -not $ApiBaseUrl.Host -or
    $ApiBaseUrl.IsLoopback -or $ApiBaseUrl.UserInfo -or $ApiBaseUrl.Query -or
    $ApiBaseUrl.Fragment -or $ApiBaseUrl.Host -match '(?i)your_|\.example$|\.invalid$') {
    throw 'Pass the real public HTTPS backend URL, without credentials, a query, or a fragment.'
}

if (-not (Test-Path -LiteralPath (Join-Path $frontendRoot 'android/key.properties'))) {
    throw 'Configure android/key.properties using android/key.properties.example and your release keystore first.'
}

$endpoint = $ApiBaseUrl.AbsoluteUri.TrimEnd('/')
$health = Invoke-RestMethod -Uri "$endpoint/api/v1/health" -TimeoutSec 30
if ($health.status -ne 'ok' -or $health.database -ne 'configured') {
    throw 'The backend health check did not report a healthy, configured RentMark service.'
}

Push-Location $frontendRoot
try {
    & flutter build apk --release "--dart-define=API_BASE_URL=$endpoint"
    if ($LASTEXITCODE -ne 0) {
        throw 'Release APK build failed. Review the Flutter/Gradle output above.'
    }

    $apkPath = Join-Path $frontendRoot 'build/app/outputs/flutter-apk/app-release.apk'
    if (-not (Test-Path -LiteralPath $apkPath)) {
        throw 'Flutter finished without producing the expected release APK.'
    }

    $sdkProperty = Get-Content -LiteralPath (Join-Path $frontendRoot 'android/local.properties') |
        Where-Object { $_ -match '^sdk\.dir=' } | Select-Object -First 1
    if (-not $sdkProperty) {
        throw 'Cannot verify the APK: Android SDK location is missing from android/local.properties.'
    }
    $sdkDirectory = $sdkProperty.Substring(8).Replace('\\', '\').Replace('\:', ':')
    $buildTools = Get-ChildItem -LiteralPath (Join-Path $sdkDirectory 'build-tools') -Directory |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'apksigner.bat') } |
        Sort-Object Name -Descending | Select-Object -First 1
    if (-not $buildTools) {
        throw 'Cannot verify the APK: install Android SDK Build-Tools (apksigner and aapt).'
    }

    & (Join-Path $buildTools.FullName 'apksigner.bat') verify --verbose --print-certs $apkPath
    if ($LASTEXITCODE -ne 0) {
        throw 'The APK signature verification failed.'
    }
    $apkMetadata = & (Join-Path $buildTools.FullName 'aapt.exe') dump badging $apkPath
    if ($LASTEXITCODE -ne 0 -or -not ($apkMetadata -match "package: name='dev\.rentmark\.app'")) {
        throw 'The APK package verification failed.'
    }
    if ($apkMetadata -match '^application-debuggable') {
        throw 'The APK is debuggable; it is not ready for release.'
    }
    Get-Item -LiteralPath $apkPath | Select-Object FullName, Length
    Get-FileHash -LiteralPath $apkPath -Algorithm SHA256
}
finally {
    Pop-Location
}
