<#
打包 Release: 生成 UnturnedServerPilot-v<版本>.zip + SHA256
用法: powershell -ExecutionPolicy Bypass -File tools\打包Release.ps1 [-Version 1.0.1]
只打包工具文件,绝不打包 steamcmd/U3DS/备份/日志等游戏本体与本地数据。
#>
param([string]$Version = '1.0.1')
$ErrorActionPreference = 'Stop'
try {
    $root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
    $outDir = Join-Path $root 'release'
    if (-not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }
    $zipName = "UnturnedServerPilot-v$Version.zip"
    $zipPath = Join-Path $outDir $zipName
    $staging = Join-Path $outDir 'staging'
    if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force }
    New-Item -ItemType Directory -Path $staging -Force | Out-Null
    # 不打包工作区现配置 pilot.json(可能含本地实例信息),改用下方模板生成(S3)
    $include = @('一键开服.bat', '管理面板.bat', 'build.bat', 'pilot.ps1',
        'README.md', 'LICENSE', 'CHANGELOG.md', '.gitignore', 'src', 'docs', 'tools', '.github')
    foreach ($item in $include) {
        $srcPath = Join-Path $root $item
        if (Test-Path -LiteralPath $srcPath) { Copy-Item -LiteralPath $srcPath -Destination $staging -Recurse -Force }
        else { Write-Warning "缺少文件,已跳过: $item" }
    }
    $template = [ordered]@{
        version = $Version; u3dsPath = ''; currentInstance = 'MyServer'
        downloadSource = 'Official'; allowMirrors = $false; mirrors = @()
        backupKeep = 5; autoRestartOnCrash = $false
        instances = @([ordered]@{ id = 'MyServer'; port = 27015; internet = $false; difficultyNote = 'Normal' })
    }
    ($template | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath (Join-Path $staging 'pilot.json') -Encoding UTF8
    if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
    Compress-Archive -Path (Join-Path $staging '*') -DestinationPath $zipPath
    Remove-Item -LiteralPath $staging -Recurse -Force
    $hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash
    "$hash  $zipName" | Set-Content -LiteralPath ($zipPath + '.sha256.txt') -Encoding ASCII
    Write-Host "[成功] $zipPath" -ForegroundColor Green
    Write-Host "SHA256: $hash"
} catch {
    Write-Host "[失败] 打包失败: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host '怎么解决: 确认在项目目录内运行、磁盘可写、文件未被占用后重试。' -ForegroundColor Yellow
    exit 1
}
