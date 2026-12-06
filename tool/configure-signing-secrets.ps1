param(
    [string]$Repository = 'xieyongyong/xinji'
)

$ErrorActionPreference = 'Stop'
if ($Repository -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') {
    throw 'Repository must have the form owner/repo.'
}
$ghCommand = Get-Command gh -ErrorAction SilentlyContinue
if (-not $ghCommand) {
    throw 'Install GitHub CLI and run gh auth login first, then rerun this script.'
}
$repositoryRoot = Split-Path -Parent $PSScriptRoot
$propertiesPath = Join-Path $repositoryRoot 'android\key.properties'
$properties = @{}
foreach ($line in Get-Content -LiteralPath $propertiesPath) {
    if ($line -match '^\s*([^#!\s][^=:]*?)\s*[=:]\s*(.*)$') {
        $properties[$Matches[1].Trim()] = $Matches[2].Trim()
    }
}
foreach ($key in 'storeFile', 'storePassword', 'keyAlias', 'keyPassword') {
    if ([string]::IsNullOrWhiteSpace($properties[$key])) {
        throw "Missing signing property: $key"
    }
}
$storePath = $properties['storeFile']
if (-not [IO.Path]::IsPathRooted($storePath)) {
    $storePath = Join-Path (Join-Path $repositoryRoot 'android\app') $storePath
}
$storeBytes = [IO.File]::ReadAllBytes([IO.Path]::GetFullPath($storePath))
$secrets = [ordered]@{
    KEYSTORE_B64 = [Convert]::ToBase64String($storeBytes)
    KEYSTORE_PASSWORD = $properties['storePassword']
    KEY_ALIAS = $properties['keyAlias']
    KEY_PASSWORD = $properties['keyPassword']
}
foreach ($entry in $secrets.GetEnumerator()) {
    $start = New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName = $ghCommand.Source
    $start.Arguments = "secret set $($entry.Key) --repo $Repository"
    $start.UseShellExecute = $false
    $start.RedirectStandardInput = $true
    $start.CreateNoWindow = $true
    $start.StandardInputEncoding = New-Object System.Text.UTF8Encoding($false)
    $process = [Diagnostics.Process]::Start($start)
    # 凭据只走标准输入，不出现在命令参数、日志或临时明文文件中。
    $process.StandardInput.Write($entry.Value)
    $process.StandardInput.Close()
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) {
        throw "Could not configure $($entry.Key). Check gh authentication and repository permissions."
    }
    $process.Dispose()
    Write-Host "Configured $($entry.Key)"
}
Write-Host 'Signing secrets configured. Keep the original local keystore backed up securely.'
