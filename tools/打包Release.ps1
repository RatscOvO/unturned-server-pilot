<#
打包 Release: 生成 UnturnedServerPilot-v<版本>.zip + SHA256
用法: powershell -ExecutionPolicy Bypass -File tools\打包Release.ps1 [-Version 2.2.0]
玩家 ZIP 只含: 入口 bat、pilot.ps1、web/index.html、预编译 exe(存在时)或图形界面说明、用户文档、LICENSE、模板 pilot.json。
绝不打包 .github/src/tools/内部清单,也不打包 steamcmd/U3DS/备份/日志等游戏本体与本地数据。
#>
param([string]$Version = '2.2.0')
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
    $include = @('一键开服.bat', '管理面板.bat', 'pilot.ps1', 'README.md', 'LICENSE', 'CHANGELOG.md')
    foreach ($item in $include) {
        $srcPath = Join-Path $root $item
        if (Test-Path -LiteralPath $srcPath) { Copy-Item -LiteralPath $srcPath -Destination $staging -Force }
        else { throw "缺少必需文件: $item" }
    }
    # 用户文档(只带这三份,不带内部清单)
    $docsOut = Join-Path $staging 'docs'
    New-Item -ItemType Directory -Path $docsOut -Force | Out-Null
    foreach ($doc in @('使用说明.md', '错误码对照表.md', 'OpenMod与插件说明.md')) {
        $docPath = Join-Path (Join-Path $root 'docs') $doc
        if (Test-Path -LiteralPath $docPath) { Copy-Item -LiteralPath $docPath -Destination $docsOut -Force }
        else { throw "缺少用户文档: docs\$doc" }
    }
    # Web 指挥台前端(零依赖单文件)
    $webSrc = Join-Path (Join-Path $root 'web') 'index.html'
    if (-not (Test-Path -LiteralPath $webSrc)) { throw '缺少必需文件: web\index.html' }
    $webOut = Join-Path $staging 'web'
    New-Item -ItemType Directory -Path $webOut -Force | Out-Null
    Copy-Item -LiteralPath $webSrc -Destination $webOut -Force
    # 预编译 exe: CI 或本地 build.bat 编出后放在根目录则打入;没有则放说明文件,不让玩家自己编译
    $exePath = Join-Path $root 'UnturnedServerPilot.exe'
    if (Test-Path -LiteralPath $exePath) {
        Copy-Item -LiteralPath $exePath -Destination $staging -Force
    } else {
        $note = @(
            '图形界面说明',
            '',
            '本 ZIP 未包含预编译的 UnturnedServerPilot.exe(打包时未编译)。',
            '开服与全部管理功能用 一键开服.bat / 管理面板.bat 即可,不受影响。',
            '想要图形界面: 到 GitHub Release 下载带 exe 的正式包;或从源码仓库下载后双击 build.bat 用系统 csc.exe 编译。'
        ) -join "`r`n"
        [System.IO.File]::WriteAllText((Join-Path $staging '图形界面说明.txt'), $note, (New-Object System.Text.UTF8Encoding($true)))
        Write-Warning '未找到 UnturnedServerPilot.exe,已放入图形界面说明.txt 代替'
    }
    # 不打包工作区现配置 pilot.json(可能含本地实例信息),改用模板生成
    $template = [ordered]@{
        version = $Version; u3dsPath = ''; currentInstance = 'MyServer'
        downloadSource = 'Official'; allowMirrors = $false; mirrors = @()
        backupKeep = 5; autoRestartOnCrash = $false; launchMode = 'Managed'; proxyMode = 'Auto'; steamCmdPrefix = ''; gitHubPrefix = ''
        schedule = [ordered]@{ announceEnabled = $false; announceMinutes = 30; announceText = '服务器运行中,祝游戏愉快'; restartEnabled = $false; restartTime = '05:00' }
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
