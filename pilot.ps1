<#
UnturnedServerPilot v2.2.1 - Unturned 专用服务器一键开服工具
PowerShell 5.1 (Windows 10/11 自带), 零依赖.
用法: 双击 一键开服.bat / 管理面板.bat; 或 powershell -File pilot.ps1 -Action Menu
说明: 本工具不分发游戏本体; 服务器文件由 SteamCMD 从 Steam 官方 CDN 下载 (AppID 1110390).
#>
param(
    [string]$Action = 'Menu',
    [string]$InstanceId = '',
    [switch]$NonInteractive
)
$ErrorActionPreference = 'Stop'
$script:NonInteractive = [bool]$NonInteractive
$script:Version = '2.2.1'
# 强制 TLS 1.2(旧系统默认可能协商低版本被 CDN 拒绝)
try { [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12 } catch { }
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
$script:Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:ConfigPath = Join-Path $script:Root 'pilot.json'
$script:LogDir = Join-Path $script:Root 'logs'
$script:LogFile = Join-Path $script:LogDir ('pilot-' + (Get-Date -Format 'yyyyMMdd') + '.log')
$script:AppId = '1110390'
$script:SteamCmdOfficialUrl = 'https://steamcdn-a.akamaihd.net/client/installer/steamcmd.zip'

# ---------------- 错误码对照 (详见 docs/错误码对照表.md) ----------------
$script:ErrorMap = @{
    'USP001' = '环境预检失败|磁盘空间不足或路径不可写|清理磁盘(建议预留10GB以上),或把工具移到可写目录后重试'
    'USP002' = '网络连通性失败|校园网/代理/防火墙拦截,或 Steam CDN 暂时不可达|检查网络;换网络或开代理后重试;也可手动下载 steamcmd.zip 放到 steamcmd 目录旁再运行'
    'USP003' = 'SteamCMD 下载失败|网络中断或源不可用(默认只用官方源)|工具会自动重试;仍失败请按提示手动下载官方 zip 放入指定目录'
    'USP004' = 'SteamCMD 解压/签名校验失败|zip 损坏,或 steamcmd.exe 不是 Valve 有效签名(可能被篡改)|坏 zip 已隔离改名,工具会重新从官方源下载;切勿运行签名无效的 steamcmd.exe'
    'USP005' = '服务器文件下载/更新失败|SteamCMD 中断、磁盘不足或网络问题|确认磁盘空间后重试;菜单里可用"修复验证(validate)";查看 steamcmd 输出'
    'USP006' = '端口被占用|已有服务器或其他程序占用该 UDP 端口|换一个端口(工具可自动分配),或关闭占用程序'
    'USP007' = '配置写入失败|文件被占用、只读或服务器正在运行|先安全停服,关闭占用文件的程序后重试;原配置已自动备份'
    'USP008' = '输入不合法|ServerID/Workshop ID/Steam64ID 格式不对|按提示格式重新输入(见使用说明)'
    'USP009' = '服务器启动失败|服务器文件不完整或配置错误|先用菜单"更新/修复服务器",再看日志诊断'
    'USP010' = '安全停服超时|服务器控制台未响应 shutdown|到服务器窗口手动输入 save 再 shutdown;确认无玩家后再考虑强制结束'
    'USP011' = '备份/回档失败|磁盘不足或文件被占用|停服后重试,清理旧备份释放空间'
    'USP012' = 'Rocket/插件操作失败|Extras/Rocket.Unturned 不存在或文件被占用|先更新服务器文件确认 Extras 存在;停服后重试'
    'USP013' = '需要管理员权限|防火墙等操作需要提权|在弹出的 UAC 窗口点"是";普通开服不需要管理员'
    'USP014' = '路径安全检查未通过|目标不在工具目录内,已拒绝以防误删|只操作工具目录内的实例/备份'
    'USP015' = '未找到服务器进程/日志|服务器未运行或尚未首次启动|先启动一次服务器生成日志;确认实例选择正确'
    'USP999' = '未知错误|见下方原始信息|导出诊断报告后到 GitHub 提 Issue(报告已自动脱敏)'
}

function Write-PilotLog {
    param([string]$Message)
    try {
        if (-not (Test-Path -LiteralPath $script:LogDir)) { New-Item -ItemType Directory -Path $script:LogDir -Force | Out-Null }
        $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
        Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8
    } catch { }
}
function Write-Title { param([string]$Text) Write-Host ''; Write-Host ('=' * 60) -ForegroundColor Cyan; Write-Host "  $Text" -ForegroundColor Cyan; Write-Host ('=' * 60) -ForegroundColor Cyan }
function Write-Ok { param([string]$Text) Write-Host "[成功] $Text" -ForegroundColor Green; Write-PilotLog "OK: $Text" }
function Write-Info { param([string]$Text) Write-Host "[信息] $Text" -ForegroundColor Gray; Write-PilotLog "INFO: $Text" }
function Write-Warn2 { param([string]$Text) Write-Host "[注意] $Text" -ForegroundColor Yellow; Write-PilotLog "WARN: $Text" }
function Show-PilotError {
    param([string]$Code, [string]$Detail = '')
    if (-not $script:ErrorMap.ContainsKey($Code)) { $Code = 'USP999' }
    $parts = $script:ErrorMap[$Code] -split '\|'
    Write-Host ''
    Write-Host ("[失败 {0}] {1}" -f $Code, $parts[0]) -ForegroundColor Red
    Write-Host ("  可能原因: {0}" -f $parts[1]) -ForegroundColor Yellow
    Write-Host ("  怎么解决: {0}" -f $parts[2]) -ForegroundColor Green
    if ($Detail) { Write-Host ("  原始信息: {0}" -f $Detail) -ForegroundColor DarkGray }
    Write-Host ("  日志位置: {0}" -f $script:LogFile) -ForegroundColor Gray
    Write-Host '  仍解决不了: 管理面板 -> 诊断报告导出,带上报告去 GitHub 提 Issue。' -ForegroundColor Gray
    Write-PilotLog "ERROR $Code $($parts[0]) $Detail"
}
function Read-PilotInput {
    # 所有普通输入统一走这里:非交互模式有默认值用默认值,无默认值报错返回,绝不卡死等待
    param([string]$Prompt, [string]$Default)
    if ($script:NonInteractive) {
        if ($PSBoundParameters.ContainsKey('Default')) {
            Write-PilotLog "NonInteractive input '$Prompt' -> default"
            return $Default
        }
        throw "非交互模式(-NonInteractive)需要人工输入[$Prompt],已中止,不会卡住等待。请改用管理面板操作,或去掉 -NonInteractive。"
    }
    return (Read-Host $Prompt)
}
function Read-YesNo {
    param([string]$Prompt, [bool]$DefaultYes = $false)
    if ($script:NonInteractive) {
        Write-PilotLog "NonInteractive confirm '$Prompt' -> default $DefaultYes"
        Write-Info "非交互模式:[$Prompt] 按默认处理($DefaultYes)"
        return $DefaultYes
    }
    $suffix = if ($DefaultYes) { '[Y/n]' } else { '[y/N]' }
    $answer = Read-Host "$Prompt $suffix"
    if ([string]::IsNullOrWhiteSpace($answer)) { return $DefaultYes }
    return ($answer -match '^(y|yes)$')
}
function Read-SecretText {
    # 密码/GSLT 掩码输入(-AsSecureString),不回显、不写日志
    param([string]$Prompt)
    if ($script:NonInteractive) { throw "非交互模式不能输入密码/GSLT[$Prompt],已中止。请在管理面板里交互设置。" }
    $secure = Read-Host $Prompt -AsSecureString
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { return [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}
function Pause-Return {
    if ($script:NonInteractive) { return }
    Read-Host '按回车返回' | Out-Null
}

# ---------------- 配置 pilot.json ----------------
function Get-DefaultConfig {
    return [ordered]@{
        version = '2.2.1'
        u3dsPath = ''            # 空 = 工具目录下 U3DS; 导入已有服务器时填其路径
        currentInstance = 'MyServer'
        downloadSource = 'Official'  # 默认只用官方源;Auto/Manual 仅在 allowMirrors=true(显式 opt-in)时生效
        allowMirrors = $false        # 镜像开关,默认关;开启后仍需验 steamcmd.exe 的 Valve 签名
        mirrors = @()                # 合法公开文件的可配置镜像列表(默认空); 例: https://ghproxy.example/ 前缀类镜像自行添加
        backupKeep = 5
        autoRestartOnCrash = $false
        proxyMode = 'Auto'  # Auto/Direct/Proxy
        steamCmdPrefix = ''  # 自定义 SteamCMD 加速前缀(https,opt-in 镜像时拼在官方 URL 前)
        gitHubPrefix = ''    # 自定义 GitHub 加速前缀(https)
        launchMode = 'Managed'  # Managed=托管直启 Unturned.exe 接管 stdin/out(Web 指令真生效);Compat=ServerHelper.bat 独立窗口兜底
        schedule = [ordered]@{ announceEnabled = $false; announceMinutes = 30; announceText = '服务器运行中,祝游戏愉快'; restartEnabled = $false; restartTime = '05:00' }
        instances = @(
            [ordered]@{ id = 'MyServer'; port = 27015; internet = $false; difficultyNote = 'Normal' }
        )
    }
}
function Test-MirrorUrl {
    # 镜像 URL 严格校验:[Uri] 解析 + https + 拒绝空白/引号/控制字符/用户信息
    param([string]$Url)
    if ([string]::IsNullOrWhiteSpace($Url)) { return $false }
    if ($Url -match '[\s"''`<>\\]') { return $false }
    foreach ($ch in $Url.ToCharArray()) { if ([int]$ch -lt 32 -or [int]$ch -eq 127) { return $false } }
    $uri = $null
    if (-not [System.Uri]::TryCreate($Url, [System.UriKind]::Absolute, [ref]$uri)) { return $false }
    if ($uri.Scheme -ne 'https') { return $false }
    if ([string]::IsNullOrWhiteSpace($uri.Host)) { return $false }
    if ($uri.UserInfo) { return $false }
    return $true
}
function Assert-ConfigValid {
    # pilot.json 逐项校验:类型/实例 id/端口不合法直接拒绝加载并提示修正(S1)
    param($Cfg)
    $problems = @()
    foreach ($key in @('version', 'u3dsPath', 'currentInstance', 'downloadSource', 'launchMode', 'proxyMode', 'steamCmdPrefix', 'gitHubPrefix')) {
        if ($Cfg.$key -isnot [string]) { $problems += "$key 必须是字符串" }
    }
    if (@('Official', 'Auto', 'Manual') -notcontains $Cfg.downloadSource) { $problems += "downloadSource 只能是 Official/Auto/Manual" }
    if (@('Managed', 'Compat') -notcontains $Cfg.launchMode) { $problems += "launchMode 只能是 Managed/Compat" }
    if (@('Auto', 'Direct', 'Proxy') -notcontains $Cfg.proxyMode) { $problems += "proxyMode 只能是 Auto/Direct/Proxy" }
    foreach ($pk in @('steamCmdPrefix','gitHubPrefix')) { if ($Cfg.$pk -and -not (Test-MirrorUrl ([string]$Cfg.$pk))) { $problems += "$pk 必须是合法 https 前缀或留空" } }
    if ($null -eq $Cfg.schedule -or $Cfg.schedule -isnot [pscustomobject]) { $problems += 'schedule 必须是对象' }
    foreach ($key in @('allowMirrors', 'autoRestartOnCrash')) {
        if ($Cfg.$key -isnot [bool]) { $problems += "$key 必须是布尔值(true/false)" }
    }
    if (-not ($Cfg.backupKeep -is [int] -or $Cfg.backupKeep -is [long])) { $problems += 'backupKeep 必须是整数' }
    if ($Cfg.mirrors -is [string] -or $null -eq $Cfg.mirrors) { $problems += 'mirrors 必须是字符串数组' }
    else {
        foreach ($m in @($Cfg.mirrors)) {
            if ($m -isnot [string] -or -not (Test-MirrorUrl $m)) { $problems += "mirrors 含不合法 URL(须 https 且无空白/引号/控制字符): $m" }
        }
    }
    $seenIds = @{}; $seenPorts = @{}
    $idx = 0
    foreach ($inst in @($Cfg.instances)) {
        $idx++
        if ($null -eq $inst -or $inst -isnot [pscustomobject]) { $problems += "instances[$idx] 必须是对象"; continue }
        if ($inst.id -isnot [string] -or $inst.id -notmatch '^[A-Za-z0-9_-]+$' -or $inst.id.Length -gt 32) {
            $problems += "instances[$idx].id 不合法(只允许字母/数字/-/_ ,1-32 位): $($inst.id)"
        } elseif ($seenIds.ContainsKey($inst.id)) { $problems += "实例 id 重复: $($inst.id)" }
        else { $seenIds[$inst.id] = $true }
        if (-not ($inst.port -is [int] -or $inst.port -is [long]) -or [int]$inst.port -lt 1024 -or [int]$inst.port -gt 65534) {
            $problems += "instances[$idx].port 不合法(1024-65534 整数): $($inst.port)"
        } else {
            foreach ($pp in @([int]$inst.port, ([int]$inst.port + 1))) {
                if ($seenPorts.ContainsKey($pp)) { $problems += "端口冲突: $pp 被多个实例占用" }
                $seenPorts[$pp] = $true
            }
        }
        if ($inst.internet -isnot [bool]) { $problems += "instances[$idx].internet 必须是布尔值" }
        if ($inst.difficultyNote -isnot [string]) { $problems += "instances[$idx].difficultyNote 必须是字符串" }
    }
    if ($problems.Count -gt 0) {
        $detail = ($problems -join '; ')
        Show-PilotError 'USP008' "pilot.json 校验失败,已拒绝加载(不会用坏配置继续): $detail。请修正 pilot.json 后重试,或删除它让工具重建默认配置。"
        throw "pilot.json 校验失败: $detail"
    }
}
function Normalize-Config {
    # 配置规范化(H4):补缺字段、空实例建默认、currentInstance 校正、镜像未 opt-in 强制官方
    # 返回是否有改动(需要回写)
    param($Cfg)
    $changed = $false
    $defaults = Get-DefaultConfig
    foreach ($key in $defaults.Keys) {
        if ($Cfg.PSObject.Properties.Name -notcontains $key) {
            $val = $defaults[$key]
            if ($key -eq 'instances') { $val = @() }
            $Cfg | Add-Member -NotePropertyName $key -NotePropertyValue $val -Force
            $changed = $true
        }
    }
    if ($Cfg.instances -is [string]) {
        Show-PilotError 'USP008' 'pilot.json 的 instances 必须是数组,已拒绝加载'
        throw 'pilot.json instances 类型错误'
    }
    $instList = @($Cfg.instances | Where-Object { $null -ne $_ })
    if ($instList.Count -eq 0) {
        Write-Warn2 'pilot.json 没有实例,自动创建默认实例 MyServer'
        $instList = @([pscustomobject]@{ id = 'MyServer'; port = 27015; internet = $false; difficultyNote = 'Normal' })
        $changed = $true
    }
    foreach ($inst in $instList) {
        if ($null -ne $inst -and $inst -is [pscustomobject]) {
            if ($inst.PSObject.Properties.Name -notcontains 'port') { $inst | Add-Member -NotePropertyName port -NotePropertyValue 27015 -Force; $changed = $true }
            if ($inst.PSObject.Properties.Name -notcontains 'internet') { $inst | Add-Member -NotePropertyName internet -NotePropertyValue $false -Force; $changed = $true }
            if ($inst.PSObject.Properties.Name -notcontains 'difficultyNote') { $inst | Add-Member -NotePropertyName difficultyNote -NotePropertyValue 'Normal' -Force; $changed = $true }
        }
    }
    $Cfg.instances = $instList
    $ids = @($instList | ForEach-Object { $_.id })
    if ($Cfg.currentInstance -is [string] -and $ids -notcontains $Cfg.currentInstance) {
        if ($Cfg.currentInstance) { Write-Warn2 "currentInstance [$($Cfg.currentInstance)] 不存在,已校正为 $($ids[0])" }
        $Cfg.currentInstance = $ids[0]; $changed = $true
    }
    if (($Cfg.backupKeep -is [int] -or $Cfg.backupKeep -is [long])) {
        if ([int]$Cfg.backupKeep -lt 1) { $Cfg.backupKeep = 1; $changed = $true; Write-Warn2 'backupKeep 下限为 1,已校正' }
        if ([int]$Cfg.backupKeep -gt 100) { $Cfg.backupKeep = 100; $changed = $true }
    }
    # 镜像未显式 opt-in 时一律只用官方源(S2;含旧版 Auto 配置迁移)
    if ($Cfg.allowMirrors -eq $false -and $Cfg.downloadSource -is [string] -and $Cfg.downloadSource -ne 'Official') {
        Write-Warn2 '镜像未开启(allowMirrors=false),下载源已强制为 Official 官方源'
        $Cfg.downloadSource = 'Official'; $changed = $true
    }
    if ($Cfg.schedule -is [pscustomobject]) {
        $schedDefaults = @{ announceEnabled = $false; announceMinutes = 30; announceText = '服务器运行中,祝游戏愉快'; restartEnabled = $false; restartTime = '05:00' }
        foreach ($sk in $schedDefaults.Keys) {
            if ($Cfg.schedule.PSObject.Properties.Name -notcontains $sk) { $Cfg.schedule | Add-Member -NotePropertyName $sk -NotePropertyValue $schedDefaults[$sk] -Force; $changed = $true }
        }
    }
    if ($Cfg.version -is [string] -and $Cfg.version -ne $script:Version) { $Cfg.version = $script:Version; $changed = $true }
    return $changed
}
function Sync-InstancePortsFromCommands {
    # 端口以 Commands.dat 为准校准 pilot.json(H4),返回是否有改动
    param($Cfg)
    $changed = $false
    foreach ($inst in @($Cfg.instances)) {
        try {
            $cmdPath = Get-CommandsPath $Cfg $inst.id
            if (Test-Path -LiteralPath $cmdPath) {
                $cmds = Read-Commands $cmdPath
                if ($cmds.Map['Port'] -match '^\d+$') {
                    $p = [int]$cmds.Map['Port']
                    if ($p -ge 1024 -and $p -le 65534 -and $p -ne [int]$inst.port) {
                        Write-Warn2 "实例 $($inst.id) 端口以 Commands.dat 为准校准: $($inst.port) -> $p"
                        $inst.port = $p; $changed = $true
                    }
                }
            }
        } catch { Write-Warn2 "校准实例 $($inst.id) 端口失败(不影响继续): $($_.Exception.Message)" }
    }
    return $changed
}
function Load-Config {
    $cfg = $null
    if (Test-Path -LiteralPath $script:ConfigPath) {
        try {
            $cfg = Get-Content -LiteralPath $script:ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        } catch {
            Show-PilotError 'USP007' "pilot.json 解析失败,已备份损坏文件并重建默认配置: $($_.Exception.Message)"
            Copy-Item -LiteralPath $script:ConfigPath -Destination ($script:ConfigPath + '.broken-' + (Get-Date -Format 'yyyyMMddHHmmss')) -Force
            $cfg = $null
        }
    }
    if ($null -eq $cfg) {
        $def = Get-DefaultConfig
        $cfg = ($def | ConvertTo-Json -Depth 6 | ConvertFrom-Json)
        Save-Config $cfg
        return $cfg
    }
    if ($cfg -isnot [pscustomobject]) {
        Show-PilotError 'USP008' 'pilot.json 根节点必须是对象,已拒绝加载'
        throw 'pilot.json 根节点类型错误'
    }
    $changed = Normalize-Config $cfg
    Assert-ConfigValid $cfg
    if (Sync-InstancePortsFromCommands $cfg) { $changed = $true }
    if ($changed) { Save-Config $cfg }
    return $cfg
}
function Save-Config {
    param($Cfg)
    $tmp = $script:ConfigPath + '.tmp'
    ($Cfg | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $tmp -Encoding UTF8
    Move-Item -LiteralPath $tmp -Destination $script:ConfigPath -Force
}
function Get-U3dsPath {
    param($Cfg)
    if ($Cfg.u3dsPath -and (Test-Path -LiteralPath $Cfg.u3dsPath)) { return $Cfg.u3dsPath }
    return (Join-Path $script:Root 'U3DS')
}
function Get-SteamCmdDir { return (Join-Path $script:Root 'steamcmd') }
function Get-Instance {
    param($Cfg, [string]$Id)
    foreach ($inst in @($Cfg.instances)) { if ($inst.id -eq $Id) { return $inst } }
    return $null
}
function Get-CurrentInstance {
    param($Cfg)
    $inst = Get-Instance $Cfg $Cfg.currentInstance
    if ($null -eq $inst -and @($Cfg.instances).Count -gt 0) { $inst = @($Cfg.instances)[0]; $Cfg.currentInstance = $inst.id; try { Save-Config $Cfg } catch { } }
    return $inst
}
function Test-ValidServerId { param([string]$Id) return ($Id -match '^[A-Za-z0-9_-]+$' -and $Id.Length -le 32) }
function Test-PathInsideRoot {
    # 路径包含判断:根路径补尾部反斜杠,防 C:\tool-evil 冒充 C:\tool 内(S1)
    param([string]$Path, [string]$Root = $script:Root, [switch]$AllowEqual)
    if ([string]::IsNullOrWhiteSpace($Path) -or [string]::IsNullOrWhiteSpace($Root)) { return $false }
    $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    $rootFull = [System.IO.Path]::GetFullPath($Root).TrimEnd('\')
    if ($full.Equals($rootFull, [System.StringComparison]::OrdinalIgnoreCase)) { return [bool]$AllowEqual }
    return $full.StartsWith($rootFull + '\', [System.StringComparison]::OrdinalIgnoreCase)
}
function Get-InstanceDir {
    # 中央断言:实例 id 不合法或拼出的路径不在 Servers 目录内一律抛错拒绝(S1)
    param($Cfg, [string]$Id)
    if (-not (Test-ValidServerId $Id)) { throw "实例 id 不合法(只允许字母/数字/-/_ ,1-32 位),已拒绝: $Id" }
    $serversDir = Join-Path (Get-U3dsPath $Cfg) 'Servers'
    $dir = Join-Path $serversDir $Id
    if (-not (Test-PathInsideRoot $dir $serversDir)) { throw "实例路径不在 Servers 目录内,已拒绝: $dir" }
    return $dir
}
function Get-RunDir {
    $d = Join-Path $script:Root 'run'
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    return $d
}
function Get-PidFilePath { param([string]$Id) if (-not (Test-ValidServerId $Id)) { throw "实例 id 不合法: $Id" }; return (Join-Path (Get-RunDir) ($Id + '.pid.json')) }
function Get-IntentionalStopPath { param([string]$Id) if (-not (Test-ValidServerId $Id)) { throw "实例 id 不合法: $Id" }; return (Join-Path (Get-RunDir) ($Id + '.intentional-stop')) }
function Test-IsAdmin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Get-ServerProcess {
    # 按实例识别进程(H1):优先 PID 文件(PID+路径+启动时间核对,防 PID 复用),
    # 其次命令行匹配 +LanServer/<id> 或 +InternetServer/<id>;绝不把别的实例当当前实例
    param($Cfg, [string]$Id = '', [switch]$Light)
    if (-not $Id) {
        $cur = Get-CurrentInstance $Cfg
        if ($null -eq $cur) { return $null }
        $Id = $cur.id
    }
    if (-not (Test-ValidServerId $Id)) { return $null }
    $u3ds = Get-U3dsPath $Cfg
    $pidFile = Get-PidFilePath $Id
    if (Test-Path -LiteralPath $pidFile) {
        try {
            $rec = Get-Content -LiteralPath $pidFile -Raw -Encoding UTF8 | ConvertFrom-Json
            $proc = Get-Process -Id ([int]$rec.pid) -ErrorAction Stop
            $pathOk = $false
            try { $pathOk = ($proc.Path -and (Test-PathInsideRoot $proc.Path $u3ds) -and (-not $rec.exePath -or $proc.Path.Equals([string]$rec.exePath, [System.StringComparison]::OrdinalIgnoreCase))) } catch { }
            $timeOk = $true
            if ($rec.startTime) {
                try { $timeOk = ([math]::Abs(($proc.StartTime - [datetime]::Parse([string]$rec.startTime)).TotalSeconds) -le 5) } catch { $timeOk = $false }
            }
            if ($proc.ProcessName -eq 'Unturned' -and $pathOk -and $timeOk) { return $proc }
            Write-PilotLog "Stale pid file for $Id removed"
            Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
        } catch {
            Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
        }
    }
    if ($Light) {
        # Light path for 2s metrics polling: Get-Process only, never CIM.
        # PID-file match above already ran; fall back to any Unturned under U3DS.
        foreach ($p in @(Get-Process -Name 'Unturned' -ErrorAction SilentlyContinue)) {
            try { if ($p.Path -and (Test-PathInsideRoot $p.Path $u3ds)) { return $p } } catch { }
        }
        return $null
    }
    try {
        $pattern = '(?i)(LanServer|InternetServer)/' + [regex]::Escape($Id) + '(\s|"|$)'
        $cimProcs = @(Get-CimInstance Win32_Process -Filter "Name='Unturned.exe'" -ErrorAction Stop)
        foreach ($cp in $cimProcs) {
            if ($cp.ExecutablePath -and (Test-PathInsideRoot $cp.ExecutablePath $u3ds) -and $cp.CommandLine -match $pattern) {
                return (Get-Process -Id ([int]$cp.ProcessId) -ErrorAction Stop)
            }
        }
    } catch { Write-PilotLog "CommandLine process match failed: $($_.Exception.Message)" }
    return $null
}
function Get-AnyServerProcess {
    # 任意实例的服务器进程(仅用于 Rocket 启用/更新等全局操作)
    param($Cfg)
    $u3ds = Get-U3dsPath $Cfg
    $procs = @(Get-Process -Name 'Unturned' -ErrorAction SilentlyContinue | Where-Object {
        try { $_.Path -and (Test-PathInsideRoot $_.Path $u3ds) } catch { $false }
    })
    if ($procs.Count -gt 0) { return $procs[0] }
    return $null
}
function Write-PidFile {
    param([string]$Id, $Proc)
    try {
        $rec = [ordered]@{ instanceId = $Id; pid = $Proc.Id; exePath = $Proc.Path; startTime = $Proc.StartTime.ToString('o') }
        [System.IO.File]::WriteAllText((Get-PidFilePath $Id), ($rec | ConvertTo-Json), (New-Object System.Text.UTF8Encoding($false)))
    } catch { Write-PilotLog "Write pid file failed: $($_.Exception.Message)" }
}
function Test-UdpPortFree {
    param([int]$Port)
    try {
        $used = Get-NetUDPEndpoint -LocalPort $Port -ErrorAction Stop
        return ($null -eq $used)
    } catch {
        $out = & netstat -ano -p UDP 2>$null | Select-String (':' + $Port + '\s')
        return ($null -eq $out)
    }
}
function Get-FreePortPair {
    param($Cfg)
    $usedPorts = @()
    foreach ($inst in @($Cfg.instances)) { $usedPorts += [int]$inst.port; $usedPorts += ([int]$inst.port + 1) }
    $port = 27015
    while ($port -lt 28000) {
        if (($usedPorts -notcontains $port) -and ($usedPorts -notcontains ($port + 1)) -and (Test-UdpPortFree $port) -and (Test-UdpPortFree ($port + 1))) { return $port }
        $port += 2
    }
    return 27015
}

# ---------------- 环境预检 ----------------
function Invoke-Precheck {
    param($Cfg, [switch]$Quiet)
    Write-Title '环境预检'
    $problems = 0
    # PowerShell / 系统
    Write-Info ("PowerShell 版本: {0} (需要 5.1+,Win10/11 自带)" -f $PSVersionTable.PSVersion)
    if ($PSVersionTable.PSVersion.Major -lt 5) { Show-PilotError 'USP001' 'PowerShell 版本过低,请升级系统或安装 Windows Management Framework 5.1'; $problems++ }
    try {
        $os = Get-CimInstance Win32_OperatingSystem
        Write-Info ("系统: {0}; 可用内存约 {1:N1} GB" -f $os.Caption, ($os.FreePhysicalMemory / 1MB))
        if (($os.FreePhysicalMemory / 1MB) -lt 1.5) { Write-Warn2 '可用内存偏低(<1.5GB),旧硬件可以开服但可能卡顿;建议关闭其他程序。不硬拦,可继续。' }
    } catch { Write-Warn2 '无法读取系统信息(不影响开服)' }
    # .NET Framework (图形界面需要 4.8;控制台版不需要)
    try {
        $netKey = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full' -ErrorAction Stop
        if ($netKey.Release -ge 528040) { Write-Ok '.NET Framework 4.8 已安装(图形界面可用)' }
        else { Write-Warn2 '.NET Framework 版本低于 4.8:控制台版可正常用;图形界面需到微软官网装 .NET Framework 4.8' }
    } catch { Write-Warn2 '未检测到 .NET Framework 4.x:控制台版可正常用;图形界面需安装 .NET Framework 4.8' }
    # 磁盘
    try {
        $drive = Get-PSDrive -Name ([System.IO.Path]::GetPathRoot($script:Root).Substring(0, 1))
        $freeGb = $drive.Free / 1GB
        Write-Info ("工具所在盘剩余空间: {0:N1} GB (服务器文件+模组建议预留 10GB+)" -f $freeGb)
        if ($freeGb -lt 5) { Show-PilotError 'USP001' '剩余空间不足 5GB,下载服务器文件很可能失败'; $problems++ }
        elseif ($freeGb -lt 10) { Write-Warn2 '剩余空间不足 10GB,装大模组/多备份时注意清理' }
    } catch { Write-Warn2 '无法检测磁盘空间' }
    # 路径中文/空格:只警告不拒绝
    if ($script:Root -match '[^\x00-\x7F]') {
        Write-Warn2 '工具路径含中文。已全程引号+LiteralPath 处理,一般可继续;若 SteamCMD 报错,请把工具移到纯英文路径如 D:\UnturnedServerPilot 再试。'
    }
    if ($script:Root -match '\s') { Write-Warn2 '工具路径含空格。已做引号处理,可继续;若出问题建议移到无空格路径。' }
    # 可写
    try {
        $probe = Join-Path $script:Root '.write-probe.tmp'
        Set-Content -LiteralPath $probe -Value 'ok' -Encoding ASCII
        Remove-Item -LiteralPath $probe -Force
        Write-Ok '工具目录可写'
    } catch { Show-PilotError 'USP001' '工具目录不可写,请移到桌面/其他盘,不要放 Program Files'; $problems++ }
    # 管理员
    if (Test-IsAdmin) { Write-Info '当前为管理员权限(普通开服其实不需要)' }
    else { Write-Info '当前非管理员:开服没问题;只有加防火墙规则时才需要单独提权' }
    # 端口
    $inst = Get-CurrentInstance $Cfg
    if ($null -ne $inst) {
        foreach ($p in @([int]$inst.port, ([int]$inst.port + 1))) {
            if (Test-UdpPortFree $p) { Write-Ok "UDP 端口 $p 空闲" }
            else { Write-Warn2 "UDP 端口 $p 已被占用(若是本服务器正在运行则正常;否则请在配置向导换端口)" }
        }
    }
    # 网络(短超时,不拖慢流程)
    Write-Info '检测 Steam CDN 连通性(最多等 5 秒)...'
    if (Test-UrlReachable $script:SteamCmdOfficialUrl 5) { Write-Ok 'Steam 官方 CDN 可达(本身有国内节点)' }
    else { Write-Warn2 'Steam CDN 暂时连不上:可能是校园网/代理问题。下载时会自动重试;也可看 docs/使用说明.md 的手动下载兜底。' }
    if ($problems -gt 0 -and -not $Quiet) {
        if (-not (Read-YesNo '预检有问题,仍要继续吗?' $false)) { return $false }
    }
    return $true
}
function Test-UrlReachable {
    param([string]$Url, [int]$TimeoutSec = 5)
    try {
        $req = [System.Net.HttpWebRequest]::Create($Url)
        $req.Method = 'HEAD'; $req.Timeout = $TimeoutSec * 1000; $req.AllowAutoRedirect = $true
        $resp = $req.GetResponse(); $resp.Close()
        return $true
    } catch { return $false }
}
function Measure-UrlSpeed {
    # 短测速: HEAD 响应时间(毫秒),失败返回极大值;不下载大文件,不拖慢一键流程
    param([string]$Url)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $ok = Test-UrlReachable $Url 4
    $sw.Stop()
    if (-not $ok) { return [int]::MaxValue }
    return [int]$sw.ElapsedMilliseconds
}

# ---------------- 下载(SteamCMD / 合法公开文件,镜像择优) ----------------
function Test-SteamCmdSignature {
    # 运行 steamcmd.exe 前必须验 Authenticode 签名:状态 Valid 且签名者为 Valve(S2)
    param([string]$ExePath)
    if (-not (Test-Path -LiteralPath $ExePath)) { return $false }
    try {
        $sig = Get-AuthenticodeSignature -LiteralPath $ExePath
        if ($sig.Status -ne 'Valid') {
            Write-Warn2 "steamcmd.exe 签名状态不是 Valid(实际: $($sig.Status)),拒绝运行"
            return $false
        }
        $subject = ''
        if ($sig.SignerCertificate) { $subject = $sig.SignerCertificate.Subject }
        if ($subject -notmatch 'Valve') {
            Write-Warn2 "steamcmd.exe 签名者不是 Valve(实际: $subject),拒绝运行"
            return $false
        }
        Write-Ok 'steamcmd.exe 签名校验通过(Valve,Valid)'
        return $true
    } catch {
        Write-Warn2 "steamcmd.exe 签名校验异常,拒绝运行: $($_.Exception.Message)"
        return $false
    }
}
function Get-DownloadCandidates {
    param($Cfg, [string]$OfficialUrl)
    # 默认只用官方源;镜像仅在 allowMirrors=true 显式 opt-in 且模式非 Official 时参与(S2)
    $mode = 'Official'
    if ($Cfg.downloadSource) { $mode = [string]$Cfg.downloadSource }
    if ($Cfg.allowMirrors -ne $true -or $mode -eq 'Official') { return @($OfficialUrl) }
    $mirrors = @()
    if ($Cfg.mirrors) {
        foreach ($m in @($Cfg.mirrors)) {
            if (Test-MirrorUrl ([string]$m)) { $mirrors += [string]$m }
            else { Write-Warn2 "镜像 URL 不合法,已跳过(须 https 且无空白/引号/控制字符): $m" }
        }
    }
    $mirrorUrls = @()
    foreach ($m in $mirrors) {
        $candidate = $m.TrimEnd('/') + '/' + $OfficialUrl
        if (Test-MirrorUrl $candidate) { $mirrorUrls += $candidate }
        else { Write-Warn2 "拼接后的镜像 URL 不合法,已跳过: $candidate" }
    }
    if ($mirrorUrls.Count -eq 0) { return @($OfficialUrl) }
    if ($mode -eq 'Manual') { return @($mirrorUrls + $OfficialUrl) }
    # Auto(opt-in 后):官方 + 镜像测速择优,官方有 300ms 优先权
    $candidates = @($OfficialUrl) + $mirrorUrls
    Write-Info '镜像已开启(opt-in),正在测速选择下载源(每源最多 4 秒;解压后仍会验 Valve 签名)...'
    $scored = @()
    foreach ($url in $candidates) {
        $ms = Measure-UrlSpeed $url
        $label = if ($url -eq $OfficialUrl) { '官方源' } else { '镜像源' }
        if ($ms -eq [int]::MaxValue) { Write-Warn2 "$label 不可达,跳过: $url" }
        else { Write-Info ("{0} 响应 {1} ms: {2}" -f $label, $ms, $url) }
        $scored += [pscustomobject]@{ Url = $url; Ms = $ms; Official = ($url -eq $OfficialUrl) }
    }
    $sorted = $scored | Sort-Object @{ Expression = { if ($_.Official) { $_.Ms - 300 } else { $_.Ms } } }
    return @($sorted | ForEach-Object { $_.Url })
}
$script:DownloadCircuit = @{}
$script:DownloadStatus = [ordered]@{ state='idle'; source=''; rateMBps=0; resumed=$false; retries=0; verified=$false; message='' }
function Save-DownloadStatus {
    try {
        $d = Get-RunDir
        [System.IO.File]::WriteAllText((Join-Path $d 'download-status.json'), ($script:DownloadStatus | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
}
function Test-TcpPort {
    param([string]$HostName, [int]$Port, [int]$TimeoutMs = 350)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect($HostName, $Port, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne($TimeoutMs)) { return $false }
        $client.EndConnect($iar); return $true
    } catch { return $false } finally { try { $client.Close() } catch { } }
}
function Get-ProxyInfo {
    param($Cfg)
    $systemProxy = ''; $deadProxy = $false; $local = @()
    try {
        $key = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
        if ($key.ProxyEnable -eq 1 -and $key.ProxyServer) { $systemProxy = [string]$key.ProxyServer }
    } catch { }
    if (-not $systemProxy) {
        foreach ($envName in @('HTTPS_PROXY','https_proxy','HTTP_PROXY','http_proxy')) {
            $v = [Environment]::GetEnvironmentVariable($envName)
            if ($v) { $systemProxy = $v; break }
        }
    }
    foreach ($port in @(7890, 7897, 10808, 10809)) {
        if (Test-TcpPort '127.0.0.1' $port) { $local += $port }
    }
    if ($systemProxy) {
        $hp = $systemProxy -replace '^https?://','' -replace '/.*$',''
        if ($hp -match '^([^:;]+):(\d+)$') {
            if (-not (Test-TcpPort $Matches[1] ([int]$Matches[2]) 500)) { $deadProxy = $true }
        }
    }
    $mode = 'Auto'; if ($Cfg -and $Cfg.proxyMode) { $mode = [string]$Cfg.proxyMode }
    return [ordered]@{ mode=$mode; systemProxy=$systemProxy; deadProxy=$deadProxy; localPorts=$local }
}
function Set-RequestProxy {
    param($Cfg, $Request)
    $info = Get-ProxyInfo $Cfg
    if ($info.mode -eq 'Direct') { $Request.Proxy = $null; return }
    if ($info.mode -eq 'Proxy') {
        $addr = $null
        if ($info.systemProxy -and -not $info.deadProxy) { $addr = $info.systemProxy }
        elseif ($info.localPorts.Count -gt 0) { $addr = 'http://127.0.0.1:' + $info.localPorts[0] }
        if ($addr) {
            if ($addr -notmatch '^https?://') { $addr = 'http://' + $addr }
            $Request.Proxy = New-Object System.Net.WebProxy($addr)
        }
        return
    }
    # Auto:死代理不用,本地活代理优先,否则系统默认
    if ($info.deadProxy) {
        if ($info.localPorts.Count -gt 0) { $Request.Proxy = New-Object System.Net.WebProxy(('http://127.0.0.1:' + $info.localPorts[0])) }
        else { $Request.Proxy = $null }
    } elseif (-not $info.systemProxy -and $info.localPorts.Count -gt 0) {
        $Request.Proxy = New-Object System.Net.WebProxy(('http://127.0.0.1:' + $info.localPorts[0]))
    }
}
function Invoke-ResilientDownload {
    param($Cfg, [string]$OfficialUrl, [string]$OutFile, [string]$DisplayName, [string]$ExpectedSha256 = '')
    $candidates = @(Get-DownloadCandidates $Cfg $OfficialUrl)
    $part = $OutFile + '.part'
    $outDir = Split-Path -Parent $OutFile
    if ($outDir -and -not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }
    try {
        $drive = Get-PSDrive -Name ([System.IO.Path]::GetPathRoot($script:Root).Substring(0,1)) -ErrorAction Stop
        if ($drive.Free -lt 200MB) { Write-Warn2 '磁盘剩余空间不足 200MB,快速失败'; return $false }
    } catch { }
    foreach ($url in $candidates) {
        if (-not (Test-MirrorUrl $url)) { continue }
        $hostName = ([System.Uri]$url).Host
        if ($script:DownloadCircuit.ContainsKey($hostName) -and $script:DownloadCircuit[$hostName] -ge 2) {
            Write-Warn2 "源 $hostName 本会话已熔断(连续失败 2 次),跳过"; continue
        }
        for ($attempt = 1; $attempt -le 3; $attempt++) {
            $resumed = $false; $offset = 0
            if (Test-Path -LiteralPath $part) { $offset = (Get-Item -LiteralPath $part).Length; if ($offset -gt 0) { $resumed = $true } }
            $script:DownloadStatus = [ordered]@{ state='downloading'; source=$url; rateMBps=0; resumed=$resumed; retries=($attempt-1); verified=$false; message=$DisplayName }
            Save-DownloadStatus
            $resp = $null; $inStream = $null; $outStream = $null
            try {
                Write-Host ("[下载中] {0} 源:{1} 第{2}/3次{3}" -f $DisplayName,$url,$attempt,$(if($resumed){" 断点续传 offset=$offset"}else{''})) -ForegroundColor Yellow
                $req = [System.Net.HttpWebRequest]::Create($url)
                $req.Method = 'GET'; $req.Timeout = 30000; $req.ReadWriteTimeout = 30000; $req.AllowAutoRedirect = $true
                Set-RequestProxy $Cfg $req
                if ($offset -gt 0) { $req.AddRange([long]$offset) }
                $resp = $req.GetResponse()
                $status = [int]$resp.StatusCode
                if ($offset -gt 0 -and $status -eq 200) { $offset = 0; $resumed = $false; Write-Warn2 '源不支持 Range,整文件重下' }
                $mode = if ($offset -gt 0) { [System.IO.FileMode]::Append } else { [System.IO.FileMode]::Create }
                $outStream = New-Object System.IO.FileStream($part, $mode, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
                $inStream = $resp.GetResponseStream()
                $buffer = New-Object byte[] 65536
                $sw = [System.Diagnostics.Stopwatch]::StartNew()
                $windowStart = Get-Date; $windowBytes = 0; $total = $offset
                while ($true) {
                    $read = $inStream.Read($buffer, 0, $buffer.Length)
                    if ($read -le 0) { break }
                    $outStream.Write($buffer, 0, $read); $total += $read; $windowBytes += $read
                    $elapsedWin = ((Get-Date) - $windowStart).TotalSeconds
                    if ($elapsedWin -ge 2) {
                        $rate = $windowBytes / $elapsedWin
                        $script:DownloadStatus.rateMBps = [math]::Round($rate / 1MB, 2); Save-DownloadStatus
                        if ($elapsedWin -ge 15 -and $rate -lt 5120) { throw 'WATCHDOG: 连续15秒速率低于5KB/s,校园网假死,切源续传' }
                        if ($elapsedWin -ge 15) { $windowStart = Get-Date; $windowBytes = 0 }
                    }
                }
                $outStream.Flush(); $outStream.Close(); $outStream = $null
                $inStream.Close(); $inStream = $null; $resp.Close(); $resp = $null
                if ($ExpectedSha256) {
                    $hash = (Get-FileHash -LiteralPath $part -Algorithm SHA256).Hash
                    if ($hash -ne $ExpectedSha256.ToUpperInvariant()) {
                        Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue
                        throw 'VERIFY: SHA256 校验失败,已删除 .part 并切源'
                    }
                }
                Move-Item -LiteralPath $part -Destination $OutFile -Force
                $script:DownloadCircuit[$hostName] = 0
                $sizeMb = (Get-Item -LiteralPath $OutFile).Length / 1MB
                $script:DownloadStatus = [ordered]@{ state='done'; source=$url; rateMBps=$(if($sw.Elapsed.TotalSeconds -gt 0){[math]::Round($sizeMb/$sw.Elapsed.TotalSeconds,2)}else{0}); resumed=$resumed; retries=($attempt-1); verified=$true; message="$DisplayName 校验通过" }
                Save-DownloadStatus
                Write-Ok ("{0} 下载完成 {1:N1} MB" -f $DisplayName,$sizeMb)
                return $true
            } catch {
                $msg = $_.Exception.Message; $code = 0
                try { if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode } } catch { }
                Write-Warn2 "下载失败(HTTP $code): $msg"
                $script:DownloadStatus.state = 'retry'; $script:DownloadStatus.message = $msg; Save-DownloadStatus
                if ($code -eq 404 -or $code -eq 403 -or $msg -match '^VERIFY') { break }
                if ($msg -match '^WATCHDOG') { break }
                if ($attempt -lt 3) {
                    $delay = [math]::Pow(2, $attempt) + (Get-Random -Minimum 0 -Maximum 1500) / 1000.0
                    Start-Sleep -Milliseconds ([int]($delay * 1000))
                }
            } finally {
                if ($outStream) { try { $outStream.Close() } catch { } }
                if ($inStream) { try { $inStream.Close() } catch { } }
                if ($resp) { try { $resp.Close() } catch { } }
            }
        }
        if (-not $script:DownloadCircuit.ContainsKey($hostName)) { $script:DownloadCircuit[$hostName] = 0 }
        $script:DownloadCircuit[$hostName] = [int]$script:DownloadCircuit[$hostName] + 1
        Write-Warn2 "源 $hostName 失败计数 $($script:DownloadCircuit[$hostName]),切换下一源(.part 保留续传,校验失败除外)"
    }
    $script:DownloadStatus.state = 'failed'; Save-DownloadStatus
    return $false
}
function Invoke-DownloadWithRetry {
    param($Cfg, [string]$OfficialUrl, [string]$OutFile, [string]$DisplayName, [string]$ExpectedSha256 = '')
    return (Invoke-ResilientDownload $Cfg $OfficialUrl $OutFile $DisplayName $ExpectedSha256)
}
function Install-SteamCmd {
    param($Cfg)
    $dir = Get-SteamCmdDir
    $exe = Join-Path $dir 'steamcmd.exe'
    if (Test-Path -LiteralPath $exe) {
        if (Test-SteamCmdSignature $exe) { Write-Ok 'SteamCMD 已存在且签名有效,跳过下载'; return $true }
        $badExe = $exe + '.bad-' + (Get-Date -Format 'yyyyMMddHHmmss')
        Move-Item -LiteralPath $exe -Destination $badExe -Force
        Write-Warn2 "已有 steamcmd.exe 签名无效,已隔离改名: $badExe,将重新下载"
    }
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $zip = Join-Path $script:Root 'steamcmd.zip'
    for ($round = 1; $round -le 2; $round++) {
        if (-not (Test-Path -LiteralPath $zip)) {
            $ok = Invoke-DownloadWithRetry $Cfg $script:SteamCmdOfficialUrl $zip 'SteamCMD'
            if (-not $ok) {
                Show-PilotError 'USP003' '所有源均下载失败'
                Write-Host '手动兜底: 用浏览器/下载工具打开下面官方地址下载 steamcmd.zip,放到工具目录后重新运行(手动 zip 同样会验 Valve 签名):' -ForegroundColor Yellow
                Write-Host "  $script:SteamCmdOfficialUrl" -ForegroundColor Cyan
                Write-Host "  目标位置: $zip" -ForegroundColor Cyan
                Write-Host '校园网/代理提示: 可尝试开/关代理、换手机热点;Steam CDN 本身有国内节点,一般无需镜像。' -ForegroundColor Gray
                return $false
            }
        } else { Write-Info '检测到工具目录已有 steamcmd.zip,使用它(手动下载兜底,仍验签名)' }
        $staging = Join-Path $script:Root 'steamcmd-extract-tmp'
        try {
            Write-Info '解压 SteamCMD 到临时目录并校验签名...'
            if (Test-Path -LiteralPath $staging) {
                if (-not (Test-PathInsideRoot $staging $script:Root)) { throw "临时目录路径异常: $staging" }
                Remove-Item -LiteralPath $staging -Recurse -Force
            }
            New-Item -ItemType Directory -Path $staging -Force | Out-Null
            Expand-Archive -LiteralPath $zip -DestinationPath $staging -Force
            $stagedExe = Join-Path $staging 'steamcmd.exe'
            if (-not (Test-Path -LiteralPath $stagedExe)) { throw '解压后未找到 steamcmd.exe' }
            if (-not (Test-SteamCmdSignature $stagedExe)) { throw 'steamcmd.exe 签名校验未通过(须为 Valve 有效签名)' }
            Get-ChildItem -LiteralPath $staging -Force | ForEach-Object { Move-Item -LiteralPath $_.FullName -Destination $dir -Force }
            Remove-Item -LiteralPath $staging -Recurse -Force
            Write-Ok 'SteamCMD 就绪(签名已验证)'
            return $true
        } catch {
            Show-PilotError 'USP004' $_.Exception.Message
            if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue }
            if (Test-Path -LiteralPath $zip) {
                $badZip = $zip + '.bad-' + (Get-Date -Format 'yyyyMMddHHmmss')
                Move-Item -LiteralPath $zip -Destination $badZip -Force
                Write-Warn2 "坏 zip 已隔离改名: $badZip"
            }
            if ($round -lt 2) { Write-Info '重新下载 SteamCMD(官方源优先)...' }
        }
    }
    return $false
}

function Test-SteamTransientError {
    param([string]$Text)
    return ($Text -match '0x202|0x402|0x602|Timed out|No Connection|Connection.*timed out|Download.*failed')
}
function Clear-SteamDownloadingCache {
    param($Cfg)
    foreach ($base in @((Get-U3dsPath $Cfg), (Get-SteamCmdDir))) {
        $dl = Join-Path (Join-Path $base 'steamapps') 'downloading'
        if ((Test-Path -LiteralPath $dl) -and (Test-PathInsideRoot $dl $base)) {
            try { Remove-Item -LiteralPath $dl -Recurse -Force; Write-Warn2 "已清理损坏的下载临时缓存: $dl" } catch { }
        }
    }
}
function Invoke-WorkshopDownloadRetry {
    param($Cfg, [string[]]$Ids)
    if (-not (Install-SteamCmd $Cfg)) { return $false }
    $steamcmd = Join-Path (Get-SteamCmdDir) 'steamcmd.exe'
    if (-not (Test-SteamCmdSignature $steamcmd)) { Show-PilotError 'USP004' '签名校验未通过'; return $false }
    $pending = @($Ids | Where-Object { $_ -match '^\d+$' } | Select-Object -Unique)
    for ($round = 1; $round -le 4 -and $pending.Count -gt 0; $round++) {
        $failed = @()
        foreach ($id in $pending) {
            $outFile = Join-Path (Get-RunDir) ("steamcmd-ws-$id.log")
            $args = @('+login','anonymous','+workshop_download_item','304930',$id,'+quit')
            $proc = Start-Process -FilePath $steamcmd -ArgumentList $args -NoNewWindow -PassThru -RedirectStandardOutput $outFile -RedirectStandardError ($outFile + '.err')
            if (-not $proc.WaitForExit(1800000)) { try { $proc.Kill() } catch { }; $proc.WaitForExit() }
            $text = ''
            if (Test-Path -LiteralPath $outFile) { $text = Get-Content -LiteralPath $outFile -Raw -Encoding UTF8 }
            if ($text -match 'Success\. Downloaded item' -or ($proc.ExitCode -eq 0 -and -not (Test-SteamTransientError $text))) {
                Write-Ok "Workshop 模组 $id 下载成功"
            } else { Write-Warn2 "Workshop 模组 $id 本轮失败,仅重试该 ID"; $failed += $id }
        }
        $pending = $failed
        if ($pending.Count -gt 0 -and $round -lt 4) {
            Clear-SteamDownloadingCache $Cfg
            Start-Sleep -Seconds ([int]([math]::Pow(2,$round) + (Get-Random -Minimum 0 -Maximum 1500)/1000.0))
        }
    }
    if ($pending.Count -gt 0) { Show-PilotError 'USP005' ("Workshop 仍失败的模组: " + ($pending -join ',')); return $false }
    return $true
}
function Invoke-SteamCmdUpdate {
    param($Cfg, [switch]$Validate)
    if ($null -ne (Get-AnyServerProcess $Cfg)) { Write-Warn2 '有服务器正在运行,请先安全停服再更新/修复'; return $false }
    if (-not (Install-SteamCmd $Cfg)) { return $false }
    $u3ds = Get-U3dsPath $Cfg
    if (-not (Test-Path -LiteralPath $u3ds)) { New-Item -ItemType Directory -Path $u3ds -Force | Out-Null }
    $steamcmd = Join-Path (Get-SteamCmdDir) 'steamcmd.exe'
    if (-not (Test-SteamCmdSignature $steamcmd)) { Show-PilotError 'USP004' '运行前签名校验未通过,拒绝运行 steamcmd.exe'; return $false }
    Write-Host '[下载中] 正在通过 Steam 官方 CDN 下载/更新 Unturned 服务器文件(AppID 1110390,匿名下载)...' -ForegroundColor Yellow
    Write-Host '首次下载体积较大,可能需要几分钟到几十分钟;SteamCMD 窗口长时间无新输出也可能在下载,请耐心等待,不要关窗口。单次上限 60 分钟,超时自动终止重试。' -ForegroundColor Gray
    Write-Info "安装目录: $u3ds"
    for ($attempt = 1; $attempt -le 4; $attempt++) {
        $steamArgs = @('+force_install_dir', ('"' + $u3ds + '"'), '+login', 'anonymous', '+app_update', $script:AppId)
        if ($Validate) { $steamArgs += 'validate' }
        $steamArgs += '+quit'
        Write-Info ("SteamCMD 第 {0}/4 次尝试..." -f $attempt)
        $steamLog = Join-Path (Get-RunDir) 'steamcmd-update.log'
        $proc = Start-Process -FilePath $steamcmd -ArgumentList $steamArgs -NoNewWindow -PassThru -RedirectStandardOutput $steamLog -RedirectStandardError ($steamLog + '.err')
        $finished = $proc.WaitForExit(3600000)
        if (-not $finished) {
            Write-Warn2 'SteamCMD 超过 60 分钟未结束,终止本次尝试'
            try { $proc.Kill() } catch { }
            $proc.WaitForExit() | Out-Null
        }
        $helper = Join-Path $u3ds 'ServerHelper.bat'
        $gameExe = Join-Path $u3ds 'Unturned.exe'
        $unityDll = Join-Path $u3ds 'UnityPlayer.dll'
        $dataDir = Join-Path $u3ds 'Unturned_Data'
        # Unturned.exe 只是 Unity 启动壳(约 658KB),大头在 UnityPlayer.dll 与 Unturned_Data;
        # 以文件完整性为准。SteamCMD 首次自更新常返回非 0 退出码,不单独判失败。
        $exeSize = 0; $dllSize = 0
        if (Test-Path -LiteralPath $gameExe) { $exeSize = (Get-Item -LiteralPath $gameExe).Length }
        if (Test-Path -LiteralPath $unityDll) { $dllSize = (Get-Item -LiteralPath $unityDll).Length }
        $filesOk = ($exeSize -gt 100KB) -and ($dllSize -gt 10MB) -and (Test-Path -LiteralPath $dataDir -PathType Container)
        if ($finished -and (Test-Path -LiteralPath $helper) -and $filesOk) {
            if ($proc.ExitCode -ne 0) { Write-Info "SteamCMD 退出码 $($proc.ExitCode)(首次自更新常见),但服务器文件校验完整,按成功处理" }
            Write-Ok ("服务器文件下载/更新完成(Unturned.exe {0:N0} KB, UnityPlayer.dll {1:N1} MB)" -f ($exeSize / 1KB), ($dllSize / 1MB))
            return $true
        }
        Write-Warn2 "SteamCMD 退出码 $($proc.ExitCode),ServerHelper.bat 存在: $(Test-Path -LiteralPath $helper),Unturned.exe 大小: $exeSize 字节(须 >100KB),UnityPlayer.dll 大小: $dllSize 字节(须 >10MB),Unturned_Data 存在: $(Test-Path -LiteralPath $dataDir -PathType Container)"
        $steamText = ''
        if (Test-Path -LiteralPath $steamLog) { try { $steamText = Get-Content -LiteralPath $steamLog -Raw -Encoding UTF8 } catch { } }
        if (Test-SteamTransientError $steamText) { Write-Warn2 '检测到 Steam 瞬时错误(0x202/0x402/0x602/Timed out/No Connection),清理 downloading 缓存后退避重试'; Clear-SteamDownloadingCache $Cfg }
        if ($attempt -lt 4) { $delay = [math]::Pow(2,$attempt) + (Get-Random -Minimum 0 -Maximum 1500)/1000.0; Write-Info "稍等 $delay 秒后自动重试..."; Start-Sleep -Milliseconds ([int]($delay*1000)) }
    }
    Show-PilotError 'USP005' 'SteamCMD 多次尝试仍未完成或 Unturned.exe 校验未通过'
    Write-Host '排查: 1) 磁盘空间 2) 换网络/代理开关 3) 路径含中文时移到英文路径 4) 菜单选"修复验证"再试。' -ForegroundColor Yellow
    return $false
}

# ---------------- 实例配置 Commands.dat / Workshop ----------------
$script:ManagedKeys = @('Name', 'Map', 'MaxPlayers', 'Owner', 'Cheats', 'Password', 'PvE', 'Perspective', 'Port', 'Mode', 'GSLT', 'Cycle', 'Whitelisted')
function Get-CommandsPath { param($Cfg, [string]$Id) return (Join-Path (Join-Path (Get-InstanceDir $Cfg $Id) 'Server') 'Commands.dat') }
function Read-Commands {
    param([string]$Path)
    $map = @{}
    $otherLines = @()
    if (Test-Path -LiteralPath $Path) {
        foreach ($line in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
            $trim = $line.Trim()
            if ($trim -eq '') { continue }
            $spaceIdx = $trim.IndexOf(' ')
            if ($spaceIdx -gt 0) {
                $key = $trim.Substring(0, $spaceIdx); $val = $trim.Substring($spaceIdx + 1).Trim()
            } else { $key = $trim; $val = '__FLAG__' }
            # 旧版误把 GSLT 写成 Login_Token(游戏不认),读入时迁移为正确的 GSLT 命令,下次写入自动修正
            if ($key -eq 'Login_Token') { $key = 'GSLT' }
            if ($script:ManagedKeys -contains $key) { $map[$key] = $val }
            else { $otherLines += $line }
        }
    }
    return @{ Map = $map; Other = $otherLines }
}
function Write-Commands {
    param($Cfg, [string]$Id, $Values)
    # 只改托管字段,保留用户手写的其他行;写前备份;原子写入(临时文件+替换)
    $path = Get-CommandsPath $Cfg $Id
    $dir = Split-Path -Parent $path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $existing = Read-Commands $path
    if (Test-Path -LiteralPath $path) {
        Copy-Item -LiteralPath $path -Destination ($path + '.bak-' + (Get-Date -Format 'yyyyMMddHHmmss')) -Force
        # .bak 保留上限:只留最新 5 份,防含密码/GSLT 的旧备份无限堆积(S3)
        $oldBaks = @(Get-ChildItem -LiteralPath $dir -Filter 'Commands.dat.bak-*' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -Skip 5)
        foreach ($bakFile in $oldBaks) {
            if (Test-PathInsideRoot $bakFile.FullName $dir) { Remove-Item -LiteralPath $bakFile.FullName -Force -ErrorAction SilentlyContinue }
        }
    }
    $lines = @()
    foreach ($key in $script:ManagedKeys) {
        $val = $null
        if ($Values.ContainsKey($key)) { $val = $Values[$key] }
        elseif ($existing.Map.ContainsKey($key)) { $val = $existing.Map[$key] }
        if ($val -eq '__REMOVE__') { continue }
        if ($null -eq $val -or $val -eq '') { continue }
        if ($val -eq '__FLAG__') { $lines += $key }
        else { $lines += ("$key $val") }
    }
    foreach ($line in $existing.Other) { $lines += $line }
    $tmp = $path + '.tmp'
    # Commands.dat 用 UTF-8 无 BOM 写入,兼容性最好
    [System.IO.File]::WriteAllLines($tmp, [string[]]$lines, (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $path -Force
    Write-PilotLog "Commands.dat written for instance $Id (values not logged)"
}
function Ensure-InstanceConfig {
    param($Cfg, $Inst)
    $dir = Get-InstanceDir $Cfg $Inst.id
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $cmdPath = Get-CommandsPath $Cfg $Inst.id
    if (-not (Test-Path -LiteralPath $cmdPath)) {
        $values = @{
            Name = 'My Unturned Server'; Map = 'PEI'; MaxPlayers = '24'
            Perspective = 'Both'; Port = [string]$Inst.port
        }
        Write-Commands $Cfg $Inst.id $values
        Write-Ok "已生成默认配置: $cmdPath"
    }
    # 高级配置 Config.json(现代 U3DS)/Config.txt(旧版)由游戏首次启动生成;工具不乱造格式,存在时提供编辑入口
    $workshopPath = Join-Path $dir 'WorkshopDownloadConfig.json'
    if (-not (Test-Path -LiteralPath $workshopPath)) {
        $obj = [ordered]@{ File_IDs = @() }
        [System.IO.File]::WriteAllText($workshopPath, ($obj | ConvertTo-Json), (New-Object System.Text.UTF8Encoding($false)))
    }
}
function Invoke-ConfigWizard {
    param($Cfg)
    $inst = Get-CurrentInstance $Cfg
    if ($null -eq $inst) { Show-PilotError 'USP008' '没有实例,请先创建'; return }
    if ($null -ne (Get-ServerProcess $Cfg)) { Write-Warn2 '服务器正在运行:改配置请先安全停服,否则可能不生效或被覆盖。' }
    Ensure-InstanceConfig $Cfg $inst
    # 写失败回滚内存(H4):先快照,待定值只在保存阶段应用
    $snapshot = @{ port = $inst.port; internet = $inst.internet; difficultyNote = $inst.difficultyNote }
    $pendingPort = $null; $pendingInternet = $null; $pendingDifficulty = $null
    $current = (Read-Commands (Get-CommandsPath $Cfg $inst.id)).Map
    Write-Title ("配置向导 - 实例 {0}(直接回车=保持现值)" -f $inst.id)
    $values = @{}
    $name = Read-PilotInput ("服务器名 [{0}]" -f $current['Name'])
    if ($name) { if ($name.Length -gt 64) { Show-PilotError 'USP008' '服务器名太长(<=64)'; return }; $values['Name'] = $name }
    Write-Host '地图: 1=PEI 2=Washington 3=Yukon 4=Russia 5=Germany 6=自定义(Workshop 地图填地图名)'
    $mapChoice = Read-PilotInput ("选择地图 [{0}]" -f $current['Map'])
    $maps = @{ '1' = 'PEI'; '2' = 'Washington'; '3' = 'Yukon'; '4' = 'Russia'; '5' = 'Germany' }
    if ($maps.ContainsKey($mapChoice)) { $values['Map'] = $maps[$mapChoice] }
    elseif ($mapChoice -eq '6') {
        $custom = Read-PilotInput '自定义地图名(必须与 Workshop 地图模组内的地图名一致)'
        if ($custom -notmatch '^[A-Za-z0-9 _-]{1,64}$') { Show-PilotError 'USP008' '地图名不合法'; return }
        $values['Map'] = $custom
        Write-Warn2 '提醒: Workshop 地图还要在"模组管理"里添加该地图的 File ID,否则开服会找不到地图。'
    } elseif ($mapChoice) { Show-PilotError 'USP008' '地图选项不合法'; return }
    $maxPlayers = Read-PilotInput ("最大人数 1-100 [{0}]" -f $current['MaxPlayers'])
    if ($maxPlayers) {
        if ($maxPlayers -notmatch '^\d+$' -or [int]$maxPlayers -lt 1 -or [int]$maxPlayers -gt 100) { Show-PilotError 'USP008' '人数需为 1-100 整数'; return }
        $values['MaxPlayers'] = $maxPlayers
    }
    $passwordInput = Read-SecretText '服务器密码(掩码输入,回车=不改;输入 none = 清除密码;密码不会写进日志)'
    if ($passwordInput -eq 'none') { $values['Password'] = '' }
    elseif ($passwordInput) { if ($passwordInput -match '\s') { Show-PilotError 'USP008' '密码不能含空格'; return }; $values['Password'] = $passwordInput }
    $pve = Read-PilotInput '模式: 1=PvP(默认) 2=PvE (回车不改)'
    if ($pve -eq '1') { $values['PvE'] = '' }
    elseif ($pve -eq '2') { $values['PvE'] = '__FLAG__' }
    elseif ($pve) { Show-PilotError 'USP008' '模式选项不合法'; return }
    $persp = Read-PilotInput '视角: 1=First第一人称 2=Third第三人称 3=Both都可 4=Vehicle载具 (回车不改)'
    $perspMap = @{ '1' = 'First'; '2' = 'Third'; '3' = 'Both'; '4' = 'Vehicle' }
    if ($perspMap.ContainsKey($persp)) { $values['Perspective'] = $perspMap[$persp] }
    elseif ($persp) { Show-PilotError 'USP008' '视角选项不合法'; return }
    $cheats = Read-PilotInput 'Cheats 作弊命令: 1=开启 2=关闭 (回车不改)'
    if ($cheats -eq '1') { $values['Cheats'] = '__FLAG__' }
    elseif ($cheats -eq '2') { $values['Cheats'] = '' }
    elseif ($cheats) { Show-PilotError 'USP008' 'Cheats 选项不合法'; return }
    $owner = Read-PilotInput ("Owner 管理员 Steam64ID(17位数字,回车不改,none清除) [{0}]" -f $current['Owner'])
    if ($owner -eq 'none') { $values['Owner'] = '' }
    elseif ($owner) {
        if ($owner -notmatch '^\d{17}$') { Show-PilotError 'USP008' 'Steam64ID 必须是 17 位数字'; return }
        $values['Owner'] = $owner
    }
    $portInput = Read-PilotInput ("端口(占用本端口与+1两个UDP,回车不改) [{0}]" -f $inst.port)
    if ($portInput) {
        if ($portInput -notmatch '^\d+$' -or [int]$portInput -lt 1024 -or [int]$portInput -gt 65534) { Show-PilotError 'USP008' '端口需为 1024-65534'; return }
        $values['Port'] = $portInput
        $pendingPort = [int]$portInput
    }
    # 难度: Commands.dat 官方写法为 Mode Easy|Normal|Hard,直接写入托管字段
    $diff = Read-PilotInput '难度: 1=Easy 2=Normal 3=Hard (回车不改)'
    $diffMap = @{ '1' = 'Easy'; '2' = 'Normal'; '3' = 'Hard' }
    if ($diffMap.ContainsKey($diff)) {
        $pendingDifficulty = $diffMap[$diff]
        $values['Mode'] = $diffMap[$diff]
    } elseif ($diff) { Show-PilotError 'USP008' '难度选项不合法'; return }
    $internet = Read-PilotInput '联机方式: 1=LAN+Server Code(朋友联机,零端口转发,默认) 2=Internet 公开列表(需 GSLT) (回车不改)'
    if ($internet -eq '1') { $pendingInternet = $false }
    elseif ($internet -eq '2') {
        $pendingInternet = $true
        Write-Warn2 'Internet 列表需要 GSLT:到 steamcommunity.com/dev/managegameservers 用 AppID 304930 创建令牌。GSLT 是敏感信息,不要发给任何人、不要截图分享。'
        $gslt = Read-SecretText '粘贴 GSLT(掩码输入,回车跳过;工具不会把它写进日志)'
        if ($gslt) {
            if ($gslt -notmatch '^[A-Fa-f0-9]{16,64}$') { Write-Warn2 'GSLT 格式看起来不像十六进制令牌,已放弃写入,请核对后重试' }
            else { $values['GSLT'] = $gslt }
        }
    } elseif ($internet) { Show-PilotError 'USP008' '联机方式选项不合法'; return }
    try {
        if ($null -ne $pendingPort) { $inst.port = $pendingPort }
        if ($null -ne $pendingInternet) { $inst.internet = $pendingInternet }
        if ($null -ne $pendingDifficulty) { $inst | Add-Member -NotePropertyName difficultyNote -NotePropertyValue $pendingDifficulty -Force }
        Save-Config $Cfg
        Write-Commands $Cfg $inst.id $values
        Write-Ok '配置已保存(旧 Commands.dat 已自动备份为 .bak-时间戳,最多保留 5 份)'
        if ($null -ne (Get-ServerProcess $Cfg)) { Write-Warn2 '服务器运行中:重启后新配置才完全生效' }
        return $true
    } catch {
        # 回滚内存中的实例字段并尽量回写,避免内存与磁盘不一致(H4)
        $inst.port = $snapshot.port; $inst.internet = $snapshot.internet
        $inst | Add-Member -NotePropertyName difficultyNote -NotePropertyValue $snapshot.difficultyNote -Force
        try { Save-Config $Cfg } catch { }
        Show-PilotError 'USP007' $_.Exception.Message
        return $false
    }
}

# ---------------- 启动 / 停止 / 重启 ----------------
# ---------------- 托管启动模式 (v2.2.1) ----------------
# 独立宿主进程(ManagedHost)用 ProcessStartInfo 直启 Unturned.exe 并重定向
# StandardInput/Output/Error,异步读输出写环形缓冲日志;Web/CLI 经命令队列文件
# 把指令交给宿主写入 stdin,宿主回 ack。Compat 模式仍走 ServerHelper.bat。
function Get-HostPidPath { param([string]$Id) return (Join-Path (Get-RunDir) ($Id + '.host.json')) }
function Get-CommandQueueDir { param([string]$Id) $d = Join-Path (Get-RunDir) ('commands-' + $Id); if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }; return $d }
function Get-ConsoleLogPath { param([string]$Id) return (Join-Path (Get-RunDir) ($Id + '.console.log')) }
function Test-ManagedHostAlive {
    param([string]$Id)
    $path = Get-HostPidPath $Id
    if (-not (Test-Path -LiteralPath $path)) { return $false }
    try {
        $rec = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
        $proc = Get-Process -Id ([int]$rec.pid) -ErrorAction Stop
        if ($proc.ProcessName -notmatch 'powershell') { return $false }
        if ($rec.startTime -and [math]::Abs(($proc.StartTime - [datetime]::Parse([string]$rec.startTime)).TotalSeconds) -gt 5) { return $false }
        $hb = Join-Path (Get-RunDir) ($Id + '.host.heartbeat')
        if (Test-Path -LiteralPath $hb) { return (((Get-Date) - (Get-Item -LiteralPath $hb).LastWriteTime).TotalSeconds -lt 10) }
        return $true
    } catch { return $false }
}
function Send-ManagedCommand {
    # 经队列把一行指令交给托管宿主写入服务器 stdin,等 ack;宿主不在则抛错(绝不假装)
    param([string]$Id, [string]$Command, [int]$TimeoutSec = 5)
    $cmd = $Command.Trim()
    if (-not $cmd -or $cmd.Length -gt 300 -or $cmd -match '[\r\n]') { throw '指令不合法(单行,<=300字)' }
    if (-not (Test-ManagedHostAlive $Id)) { throw "托管宿主未运行(服务器可能是 Compat 模式启动或未启动),无法代发指令。请以托管模式启动服务器,或切到服务器窗口输入: $cmd" }
    $queue = Get-CommandQueueDir $Id
    $name = [guid]::NewGuid().ToString('N')
    $tmp = Join-Path $queue ($name + '.tmp')
    [System.IO.File]::WriteAllText($tmp, $cmd, (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination (Join-Path $queue ($name + '.cmd')) -Force
    $ack = Join-Path $queue ($name + '.ack')
    for ($i = 0; $i -lt ($TimeoutSec * 10); $i++) {
        if (Test-Path -LiteralPath $ack) {
            $result = (Get-Content -LiteralPath $ack -Raw -Encoding UTF8).Trim()
            Remove-Item -LiteralPath $ack -Force -ErrorAction SilentlyContinue
            if ($result -eq 'ok') { Write-PilotLog "Managed command sent to $Id : $($cmd.Split(' ')[0])"; return $true }
            throw "托管宿主发送失败: $result"
        }
        Start-Sleep -Milliseconds 100
    }
    Remove-Item -LiteralPath (Join-Path $queue ($name + '.cmd')) -Force -ErrorAction SilentlyContinue
    throw '托管宿主 5 秒内未确认指令,已撤回队列文件,请看 logs 与 run 控制台日志'
}
function Invoke-ManagedHost {
    param($Cfg)
    $inst = Get-CurrentInstance $Cfg
    $u3ds = Get-U3dsPath $Cfg
    $exe = Join-Path $u3ds 'Unturned.exe'
    if (-not (Test-Path -LiteralPath $exe)) { Show-PilotError 'USP009' "未找到 $exe,服务器文件还没下载"; return $false }
    $modeArg = if ($inst.internet) { '+InternetServer/' + $inst.id } else { '+LanServer/' + $inst.id }
    $queue = Get-CommandQueueDir $inst.id
    $consoleLog = Get-ConsoleLogPath $inst.id
    $heartbeat = Join-Path (Get-RunDir) ($inst.id + '.host.heartbeat')
    $rec = [ordered]@{ instanceId = $inst.id; pid = $PID; startTime = (Get-Process -Id $PID).StartTime.ToString('o') }
    [System.IO.File]::WriteAllText((Get-HostPidPath $inst.id), ($rec | ConvertTo-Json), (New-Object System.Text.UTF8Encoding($false)))
    if (-not ('PilotManagedHost' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Threading;
public static class PilotManagedHost {
    static readonly object Gate = new object();
    static string LogPath;
    static void Append(string line) {
        lock (Gate) {
            try {
                File.AppendAllText(LogPath, "[" + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "] " + line + "\r\n", new UTF8Encoding(false));
                FileInfo fi = new FileInfo(LogPath);
                if (fi.Length > 2097152) {
                    string[] lines = File.ReadAllLines(LogPath);
                    int keep = Math.Min(2000, lines.Length);
                    string[] tail = new string[keep];
                    Array.Copy(lines, lines.Length - keep, tail, 0, keep);
                    File.WriteAllLines(LogPath, tail, new UTF8Encoding(false));
                }
            } catch { }
        }
    }
    static void Pump(StreamReader reader, string tag) {
        try { string line; while ((line = reader.ReadLine()) != null) Append(tag + line); } catch { }
    }
    public static int Run(string exe, string args, string workDir, string logPath, string queueDir, string heartbeatPath) {
        LogPath = logPath;
        ProcessStartInfo psi = new ProcessStartInfo();
        psi.FileName = exe; psi.Arguments = args; psi.WorkingDirectory = workDir;
        psi.UseShellExecute = false; psi.CreateNoWindow = true;
        psi.RedirectStandardInput = true; psi.RedirectStandardOutput = true; psi.RedirectStandardError = true;
        Process proc = new Process(); proc.StartInfo = psi;
        proc.Start();
        Append("[托管宿主] Unturned.exe 已启动 PID=" + proc.Id + " args=" + args);
        Thread tOut = new Thread(() => Pump(proc.StandardOutput, "")); tOut.IsBackground = true; tOut.Start();
        Thread tErr = new Thread(() => Pump(proc.StandardError, "[stderr] ")); tErr.IsBackground = true; tErr.Start();
        while (!proc.HasExited) {
            try { File.WriteAllText(heartbeatPath, DateTime.Now.ToString("o")); } catch { }
            try {
                foreach (string file in Directory.GetFiles(queueDir, "*.cmd")) {
                    string ack = Path.ChangeExtension(file, ".ack");
                    try {
                        string cmd = File.ReadAllText(file).Trim();
                        if (cmd.Length == 0 || cmd.Length > 300 || cmd.IndexOf('\n') >= 0 || cmd.IndexOf('\r') >= 0) throw new Exception("指令不合法");
                        proc.StandardInput.WriteLine(cmd); proc.StandardInput.Flush();
                        Append("[托管宿主] 已发送指令: " + cmd.Split(' ')[0]);
                        File.WriteAllText(ack, "ok");
                    } catch (Exception ex) { try { File.WriteAllText(ack, "error: " + ex.Message); } catch { } }
                    try { File.Delete(file); } catch { }
                }
            } catch { }
            Thread.Sleep(300);
        }
        proc.WaitForExit();
        Append("[托管宿主] 服务器进程已退出 code=" + proc.ExitCode);
        return proc.ExitCode;
    }
}
'@
    }
    try {
        $code = [PilotManagedHost]::Run($exe, ('-batchmode -nographics ' + $modeArg), $u3ds, $consoleLog, $queue, $heartbeat)
        Write-PilotLog "Managed host for $($inst.id) exited code=$code"
        return $true
    } finally {
        Remove-Item -LiteralPath (Get-HostPidPath $inst.id) -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $heartbeat -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath (Get-PidFilePath $inst.id) -Force -ErrorAction SilentlyContinue
    }
}
function Start-ManagedHostProcess {
    param($Cfg, $Inst)
    $scriptPath = Join-Path $script:Root 'pilot.ps1'
    $logPath = Join-Path $script:LogDir ('managedhost-' + $Inst.id + '.log')
    Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $scriptPath + '"'), '-Action', 'ManagedHost', '-InstanceId', $Inst.id, '-NonInteractive') -WorkingDirectory $script:Root -WindowStyle Hidden -RedirectStandardOutput $logPath -RedirectStandardError ($logPath + '.err') | Out-Null
    Write-Info "托管宿主已拉起(接管服务器 stdin/out,Web 指令可真发),日志: $logPath"
}
function Start-Server {
    param($Cfg, [switch]$FromMonitor)
    $inst = Get-CurrentInstance $Cfg
    if ($null -eq $inst) { Show-PilotError 'USP008' '没有实例,请先创建'; return $false }
    if (Sync-InstancePortsFromCommands $Cfg) { try { Save-Config $Cfg } catch { } }
    $u3ds = Get-U3dsPath $Cfg
    $helper = Join-Path $u3ds 'ServerHelper.bat'
    if (-not (Test-Path -LiteralPath $helper)) {
        Show-PilotError 'USP009' '未找到 ServerHelper.bat,服务器文件还没下载'
        if (Read-YesNo '现在下载服务器文件吗?' $true) {
            if (-not (Invoke-SteamCmdUpdate $Cfg)) { return $false }
        } else { return $false }
    }
    $running = Get-ServerProcess $Cfg $inst.id
    if ($null -ne $running) {
        Write-PidFile $inst.id $running
        if (-not $FromMonitor) { Remove-Item -LiteralPath (Get-IntentionalStopPath $inst.id) -Force -ErrorAction SilentlyContinue }
        Write-Warn2 "实例 $($inst.id) 已在运行(PID $($running.Id)),不要重复启动"
        return $true
    }
    $stopMarker = Get-IntentionalStopPath $inst.id
    if ($FromMonitor -and (Test-Path -LiteralPath $stopMarker)) {
        Write-Info "实例 $($inst.id) 是手动停服(intentional-stop 标记),监控不会拉起"
        return $false
    }
    if (-not $FromMonitor) { Remove-Item -LiteralPath $stopMarker -Force -ErrorAction SilentlyContinue }
    Ensure-InstanceConfig $Cfg $inst
    if ($inst.internet) {
        # Internet 启动前查 Commands.dat 的 GSLT 命令(旧 Login_Token 写法读入时已迁移)
        $cmds = (Read-Commands (Get-CommandsPath $Cfg $inst.id)).Map
        if (-not $cmds['GSLT'] -or $cmds['GSLT'] -notmatch '^[A-Fa-f0-9]{16,64}$') {
            Show-PilotError 'USP008' 'Internet 模式缺少有效的 GSLT,已拒绝启动。请在配置向导选 Internet 并粘贴 GSLT;或改回 LAN+Server Code 朋友联机(不需要 GSLT)。'
            return $false
        }
    }
    foreach ($p in @([int]$inst.port, ([int]$inst.port + 1))) {
        if (-not (Test-UdpPortFree $p)) { Show-PilotError 'USP006' "UDP $p 被占用"; return $false }
    }
    $modeArg = if ($inst.internet) { '+InternetServer/' + $inst.id } else { '+LanServer/' + $inst.id }
    $beforeIds = @(Get-Process -Name 'Unturned' -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    $launchTime = Get-Date
    Write-Host ("[启动中] 实例 {0},模式 {1},端口 {2}/{3} ..." -f $inst.id, $modeArg, $inst.port, ([int]$inst.port + 1)) -ForegroundColor Yellow
    try {
        if ($Cfg.launchMode -eq 'Managed') { Start-ManagedHostProcess $Cfg $inst }
        else { Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $helper + '"'), $modeArg) -WorkingDirectory $u3ds | Out-Null }
    } catch { Show-PilotError 'USP009' $_.Exception.Message; return $false }
    Write-Info '等待服务器进程出现(最多 60 秒)...'
    $proc = $null
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Seconds 2
        $proc = Get-ServerProcess $Cfg $inst.id
        if ($null -eq $proc) {
            $newProcs = @(Get-Process -Name 'Unturned' -ErrorAction SilentlyContinue | Where-Object {
                $beforeIds -notcontains $_.Id -and $_.Path -and (Test-PathInsideRoot $_.Path $u3ds)
            })
            if ($newProcs.Count -gt 0) { $proc = $newProcs[0] }
        }
        if ($null -ne $proc) { break }
    }
    if ($null -eq $proc) {
        Show-PilotError 'USP009' '60 秒内未检测到服务器进程'
        Write-Host '请看服务器窗口的报错,或用菜单"日志诊断"自动分析常见问题。' -ForegroundColor Yellow
        return $false
    }
    Write-PidFile $inst.id $proc
    Write-Ok "服务器进程已启动(PID $($proc.Id)),等待就绪标志 Loading level: 100%(最多 180 秒;首次启动/装模组较慢)..."
    $ready = $false
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Seconds 3
        $alive = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
        if ($null -eq $alive) {
            Remove-Item -LiteralPath (Get-PidFilePath $inst.id) -Force -ErrorAction SilentlyContinue
            Show-PilotError 'USP009' '服务器进程启动后很快退出,疑似配置/模组错误'
            Write-Host '请看服务器窗口报错,或用菜单"日志诊断"。' -ForegroundColor Yellow
            return $false
        }
        $log = Get-LatestLogFile $Cfg
        if ($log) {
            try {
                $logItem = Get-Item -LiteralPath $log
                if ($logItem.LastWriteTime -ge $launchTime.AddSeconds(-5)) {
                    $tail = Get-Content -LiteralPath $log -Tail 200 -Encoding UTF8 -ErrorAction Stop | Out-String
                    if ($tail -match 'Loading level:\s*100%') { $ready = $true; break }
                }
            } catch { }
        }
    }
    if ($ready) { Write-Ok '服务器已就绪(日志出现 Loading level: 100%)' }
    else { Write-Warn2 '进程存活确认,但 180 秒内未在日志看到 Loading level: 100%:可能还在下载模组/加载。先别关窗口,等服务器控制台出现该行再叫朋友加入。' }
    Show-JoinInfo $Cfg
    return $true
}
function Stop-Server {
    param($Cfg)
    $inst = Get-CurrentInstance $Cfg
    if ($null -eq $inst) { Show-PilotError 'USP008' '没有实例'; return $false }
    # 先写 intentional-stop 标记,崩溃监控识别后不会拉起(H2);只停当前实例(H1)
    try { [System.IO.File]::WriteAllText((Get-IntentionalStopPath $inst.id), (Get-Date -Format 'o'), (New-Object System.Text.UTF8Encoding($false))) } catch { }
    $proc = Get-ServerProcess $Cfg $inst.id
    if ($null -eq $proc) {
        Remove-Item -LiteralPath (Get-PidFilePath $inst.id) -Force -ErrorAction SilentlyContinue
        Write-Info "实例 $($inst.id) 未运行(已记录手动停服,监控不会拉起)"
        return $true
    }
    if (Test-ManagedHostAlive $inst.id) {
        try {
            Write-Host '[安全停服] 托管模式:自动发送 save -> shutdown ...' -ForegroundColor Yellow
            [void](Send-ManagedCommand $inst.id 'save')
            Start-Sleep -Seconds 3
            [void](Send-ManagedCommand $inst.id 'shutdown')
            for ($i = 0; $i -lt 45; $i++) {
                Start-Sleep -Seconds 2
                if ($null -eq (Get-ServerProcess $Cfg $inst.id)) {
                    Remove-Item -LiteralPath (Get-PidFilePath $inst.id) -Force -ErrorAction SilentlyContinue
                    Write-Ok "实例 $($inst.id) 已安全停止(托管模式)"
                    return $true
                }
            }
            Show-PilotError 'USP010' '托管 shutdown 后 90 秒服务器仍在运行'
            return $false
        } catch { Write-Warn2 "托管停服指令失败,转手动流程: $($_.Exception.Message)" }
    }
    Write-Host "[安全停服] 工具无法替你在服务器控制台打字,请你手动操作,预期流程如下:" -ForegroundColor Yellow
    Write-Host "  1) 切到 Unturned 服务器控制台窗口(不是本工具窗口);" -ForegroundColor Yellow
    Write-Host "  2) 输入 save 回车,等它保存完成;" -ForegroundColor Yellow
    Write-Host "  3) 输入 shutdown 回车;进程退出后本工具会自动确认并提示成功。" -ForegroundColor Yellow
    Write-Host "  不要直接关服务器窗口,不要强杀,否则可能丢档。等待上限 90 秒。" -ForegroundColor Yellow
    for ($i = 0; $i -lt 45; $i++) {
        Start-Sleep -Seconds 2
        if ($null -eq (Get-ServerProcess $Cfg $inst.id)) {
            Remove-Item -LiteralPath (Get-PidFilePath $inst.id) -Force -ErrorAction SilentlyContinue
            Write-Ok "实例 $($inst.id) 已安全停止"
            return $true
        }
    }
    Show-PilotError 'USP010' '等待 90 秒超时,服务器仍在运行(可能还没输入 save/shutdown)'
    if (Read-YesNo '强制结束当前实例进程吗?(可能丢档,确认已无玩家再选)' $false) {
        $again = Get-ServerProcess $Cfg $inst.id
        if ($null -ne $again -and $again.Id -eq $proc.Id) {
            try {
                Stop-Process -Id $again.Id -Force
                Remove-Item -LiteralPath (Get-PidFilePath $inst.id) -Force -ErrorAction SilentlyContinue
                Write-Warn2 '已强制结束当前实例进程'
                return $true
            } catch { Show-PilotError 'USP010' $_.Exception.Message; return $false }
        }
        Write-Info '进程已变化/已退出,不再强杀'
        return $true
    }
    return $false
}
function Restart-Server {
    param($Cfg)
    if (Stop-Server $Cfg) { return (Start-Server $Cfg) }
    return $false
}
function Show-JoinInfo {
    param($Cfg)
    $inst = Get-CurrentInstance $Cfg
    Write-Title '加入方式'
    if ($inst.internet) {
        Write-Host 'Internet 模式: 朋友在游戏服务器浏览器搜索服务器名加入(需 GSLT 有效+端口转发 UDP 两个端口)。'
    } else {
        Write-Host 'LAN+Server Code 模式(零端口转发): 服务器日志/控制台会显示 Server Code,朋友在游戏里用 Connect 输入该 Code 加入。'
        $code = Find-ServerCode $Cfg
        if ($code) { Write-Host "  解析到的 Server Code: $code" -ForegroundColor Green }
        else { Write-Host '  暂未从日志解析到 Server Code(可能还没加载完):等日志出现 Loading level: 100% 后,在服务器控制台找 Server Code 一行;或用菜单"复制加入信息"重试。' -ForegroundColor Yellow }
    }
    Write-Host ("  本机直连参考: 127.0.0.1:{0}; 局域网朋友用你的局域网IP:{0}" -f $inst.port)
}
function Get-LatestLogFile {
    param($Cfg)
    $inst = Get-CurrentInstance $Cfg
    if ($null -eq $inst) { return $null }
    # U3DS 服务器日志在 <U3DS>\Logs\Server_<实例ID>.log(不在实例目录内)
    $logsDir = Join-Path (Get-U3dsPath $Cfg) 'Logs'
    $current = Join-Path $logsDir ("Server_" + $inst.id + ".log")
    if (Test-Path -LiteralPath $current) { return $current }
    $prev = Join-Path $logsDir ("Server_" + $inst.id + "_Prev.log")
    if (Test-Path -LiteralPath $prev) { return $prev }
    return $null
}
function Find-ServerCode {
    param($Cfg)
    $log = Get-LatestLogFile $Cfg
    if (-not $log) { return $null }
    try {
        $text = Get-Content -LiteralPath $log -Tail 500 -Encoding UTF8 -ErrorAction Stop | Out-String
        $m = [regex]::Match($text, '(?i)server\s*code[:\s]+([A-Za-z0-9-]{4,32})')
        if ($m.Success) { return $m.Groups[1].Value }
    } catch { }
    return $null
}

# ---------------- 多实例 ----------------
function Show-Instances {
    param($Cfg)
    Write-Title '实例列表'
    foreach ($inst in @($Cfg.instances)) {
        $mark = if ($inst.id -eq $Cfg.currentInstance) { '*' } else { ' ' }
        $mode = if ($inst.internet) { 'Internet' } else { 'LAN' }
        Write-Host (" [{0}] {1}  端口 {2}/{3}  {4}" -f $mark, $inst.id, $inst.port, ([int]$inst.port + 1), $mode)
    }
}
function New-Instance {
    param($Cfg)
    $id = Read-PilotInput '新实例 ServerID(仅字母/数字/-/_ ,1-32位)'
    if (-not (Test-ValidServerId $id)) { Show-PilotError 'USP008' 'ServerID 格式不合法'; return }
    if ($null -ne (Get-Instance $Cfg $id)) { Show-PilotError 'USP008' '该实例已存在'; return }
    $port = Get-FreePortPair $Cfg
    $newInst = [pscustomobject]@{ id = $id; port = $port; internet = $false; difficultyNote = 'Normal' }
    $Cfg.instances = @($Cfg.instances) + $newInst
    $Cfg.currentInstance = $id
    Save-Config $Cfg
    Ensure-InstanceConfig $Cfg $newInst
    Write-Ok "实例 $id 已创建,自动分配端口 $port/$($port + 1),并切换为当前实例"
}
function Switch-Instance {
    param($Cfg)
    Show-Instances $Cfg
    $id = Read-PilotInput '输入要切换的 ServerID'
    if ($null -eq (Get-Instance $Cfg $id)) { Show-PilotError 'USP008' '实例不存在'; return }
    $Cfg.currentInstance = $id; Save-Config $Cfg
    Write-Ok "已切换到实例 $id"
}
function Remove-Instance {
    param($Cfg)
    Show-Instances $Cfg
    $id = Read-PilotInput '输入要删除的 ServerID'
    $inst = Get-Instance $Cfg $id
    if ($null -eq $inst) { Show-PilotError 'USP008' '实例不存在'; return }
    if ($null -ne (Get-ServerProcess $Cfg $id)) { Write-Warn2 "实例 $id 正在运行,请先停服再删除"; return }
    $dir = Get-InstanceDir $Cfg $id
    Write-Warn2 "将删除实例目录(存档/配置/模组配置): $dir"
    if (-not (Read-YesNo '确认删除?建议先备份' $false)) { Write-Info '已取消'; return }
    $confirm = Read-PilotInput "再次确认: 输入实例名 $id"
    if ($confirm -ne $id) { Write-Info '输入不一致,已取消'; return }
    try {
        if (Test-Path -LiteralPath $dir) {
            # 安全: 只删 U3DS/Servers 目录内(尾部反斜杠判定)的实例目录(S1)
            $serversDir = Join-Path (Get-U3dsPath $Cfg) 'Servers'
            if (-not (Test-PathInsideRoot $dir $serversDir)) { Show-PilotError 'USP014' $dir; return }
            Remove-Item -LiteralPath $dir -Recurse -Force
        }
        Remove-Item -LiteralPath (Get-PidFilePath $id) -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath (Get-IntentionalStopPath $id) -Force -ErrorAction SilentlyContinue
        $Cfg.instances = @($Cfg.instances | Where-Object { $_.id -ne $id })
        if (@($Cfg.instances).Count -eq 0) {
            # 删掉最后一个实例:自动建默认实例,避免无实例状态(H4)
            $Cfg.instances = @([pscustomobject]@{ id = 'MyServer'; port = 27015; internet = $false; difficultyNote = 'Normal' })
            $Cfg.currentInstance = 'MyServer'
            Write-Warn2 '已删除最后一个实例,自动创建默认实例 MyServer(下次启动生成其配置)'
        } elseif ($Cfg.currentInstance -eq $id) { $Cfg.currentInstance = @($Cfg.instances)[0].id }
        Save-Config $Cfg
        Write-Ok "实例 $id 已删除"
    } catch { Show-PilotError 'USP014' $_.Exception.Message }
}
function Clone-Instance {
    param($Cfg)
    $src = Get-CurrentInstance $Cfg
    $id = Read-PilotInput ("克隆当前实例 {0} 为新 ServerID" -f $src.id)
    if (-not (Test-ValidServerId $id)) { Show-PilotError 'USP008' 'ServerID 格式不合法'; return }
    if ($null -ne (Get-Instance $Cfg $id)) { Show-PilotError 'USP008' '该实例已存在'; return }
    if ($null -ne (Get-ServerProcess $Cfg $src.id)) { Write-Warn2 '源实例运行中,克隆可能复制到不一致存档,建议停服后克隆'; if (-not (Read-YesNo '仍继续?' $false)) { return } }
    Write-Warn2 '克隆会完整复制源实例配置,其中包含服务器密码与 GSLT等敏感信息。克隆后请在配置向导改密码;同一 GSLT 不要两个实例同时上 Internet。'
    if (-not (Read-YesNo '确认克隆(包含密码/GSLT)?' $false)) { Write-Info '已取消克隆'; return }
    try {
        $srcDir = Get-InstanceDir $Cfg $src.id
        $dstDir = Get-InstanceDir $Cfg $id
        $serversDir = Join-Path (Get-U3dsPath $Cfg) 'Servers'
        if (-not (Test-PathInsideRoot $srcDir $serversDir) -or -not (Test-PathInsideRoot $dstDir $serversDir)) { Show-PilotError 'USP014' "$srcDir -> $dstDir"; return }
        if (Test-Path -LiteralPath $srcDir) { Copy-Item -LiteralPath $srcDir -Destination $dstDir -Recurse -Force }
        $port = Get-FreePortPair $Cfg
        $newInst = [pscustomobject]@{ id = $id; port = $port; internet = [bool]$src.internet; difficultyNote = 'Normal' }
        $Cfg.instances = @($Cfg.instances) + $newInst
        Save-Config $Cfg
        Ensure-InstanceConfig $Cfg $newInst
        Write-Commands $Cfg $id @{ Port = [string]$port }
        Write-Ok "已克隆为 $id,新端口 $port/$($port + 1)(注意:克隆含原 GSLT/密码,如需公开请在配置向导修改)"
    } catch { Show-PilotError 'USP011' $_.Exception.Message }
}

# ---------------- Workshop 模组 ----------------
function Get-WorkshopPath { param($Cfg, [string]$Id) return (Join-Path (Get-InstanceDir $Cfg $Id) 'WorkshopDownloadConfig.json') }
function Read-WorkshopIds {
    param($Cfg, [string]$Id)
    $path = Get-WorkshopPath $Cfg $Id
    if (-not (Test-Path -LiteralPath $path)) { return @() }
    try {
        $obj = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
        return @($obj.File_IDs | ForEach-Object { [string]$_ })
    } catch { Show-PilotError 'USP007' "WorkshopDownloadConfig.json 解析失败: $($_.Exception.Message)"; return @() }
}
function Write-WorkshopIds {
    param($Cfg, [string]$Id, $Ids)
    $path = Get-WorkshopPath $Cfg $Id
    $obj = [ordered]@{}
    if (Test-Path -LiteralPath $path) {
        try {
            $old = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($prop in $old.PSObject.Properties) { $obj[$prop.Name] = $prop.Value }
            Copy-Item -LiteralPath $path -Destination ($path + '.bak-' + (Get-Date -Format 'yyyyMMddHHmmss')) -Force
            $wsDir = Split-Path -Parent $path
            $oldWsBaks = @(Get-ChildItem -LiteralPath $wsDir -Filter 'WorkshopDownloadConfig.json.bak-*' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -Skip 5)
            foreach ($bakFile in $oldWsBaks) { if (Test-PathInsideRoot $bakFile.FullName $wsDir) { Remove-Item -LiteralPath $bakFile.FullName -Force -ErrorAction SilentlyContinue } }
        } catch { }
    }
    # File_IDs 必须是数字数组;每个 ID 限 <=19 位并 TryParse 校验(H7)
    $parsedIds = @()
    foreach ($rawId in @($Ids)) {
        $idText = [string]$rawId
        $parsed = [long]0
        if ($idText -notmatch '^\d{1,19}$' -or -not [long]::TryParse($idText, [ref]$parsed)) {
            throw "Workshop ID 不合法(须为 1-19 位数字): $idText"
        }
        $parsedIds += $parsed
    }
    $obj['File_IDs'] = $parsedIds
    $tmp = $path + '.tmp'
    [System.IO.File]::WriteAllText($tmp, ($obj | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $path -Force
}
function Invoke-WorkshopMenu {
    param($Cfg)
    $inst = Get-CurrentInstance $Cfg
    Ensure-InstanceConfig $Cfg $inst
    while ($true) {
        Write-Title ("Workshop 模组 - {0}" -f $inst.id)
        $ids = @(Read-WorkshopIds $Cfg $inst.id)
        if ($ids.Count -eq 0) { Write-Info '暂无模组' }
        else { for ($i = 0; $i -lt $ids.Count; $i++) { Write-Host ("  {0}. {1}" -f ($i + 1), $ids[$i]) } }
        Write-Host ' 1.添加(粘贴创意工坊链接或纯数字ID)  2.删除  3.返回'
        $choice = Read-PilotInput '请选择'
        if ($choice -eq '1') {
            $inputText = Read-PilotInput '粘贴链接或 ID'
            $idValue = $null
            if ($inputText -match '^\d{1,19}$') { $idValue = $inputText }
            elseif ($inputText -match '[?&]id=(\d{1,19})(?!\d)') { $idValue = $Matches[1] }
            else { Show-PilotError 'USP008' '没识别出 Workshop ID(须为 1-19 位数字),请粘贴完整链接或纯数字 ID'; continue }
            $parsedId = [long]0
            if (-not [long]::TryParse($idValue, [ref]$parsedId)) { Show-PilotError 'USP008' 'Workshop ID 超出数字范围'; continue }
            if ($ids -contains $idValue) { Write-Warn2 '该模组已在列表中'; continue }
            Write-WorkshopIds $Cfg $inst.id (@($ids) + $idValue)
            Write-Ok "已添加模组 $idValue,重启服务器后自动下载"
            Write-Warn2 '若这是地图模组:还要在配置向导里把地图名改成该模组的地图名。'
        } elseif ($choice -eq '2') {
            $num = Read-PilotInput '输入要删除的序号'
            if ($num -match '^\d+$' -and [int]$num -ge 1 -and [int]$num -le $ids.Count) {
                $remain = @()
                for ($i = 0; $i -lt $ids.Count; $i++) { if ($i -ne ([int]$num - 1)) { $remain += $ids[$i] } }
                Write-WorkshopIds $Cfg $inst.id $remain
                Write-Ok '已删除(已下载的模组文件不会自动清除,停服后可手动清理 Workshop 目录)'
            } else { Show-PilotError 'USP008' '序号不合法' }
        } elseif ($choice -eq '3') { return }
    }
}

# ---------------- Rocket / 插件 ----------------
function Invoke-PluginMenu {
    param($Cfg)
    $inst = Get-CurrentInstance $Cfg
    $u3ds = Get-U3dsPath $Cfg
    while ($true) {
        Write-Title 'Rocket / 插件'
        $rocketModule = Join-Path (Join-Path $u3ds 'Modules') 'Rocket.Unturned'
        $rocketOn = Test-Path -LiteralPath $rocketModule
        if ($rocketOn) { Write-Host '  Rocket(LDM): 已启用' -ForegroundColor Green } else { Write-Host '  Rocket(LDM): 未启用' -ForegroundColor Gray }
        $pluginDir = Join-Path (Join-Path (Get-InstanceDir $Cfg $inst.id) 'Rocket') 'Plugins'
        $plugins = @()
        if (Test-Path -LiteralPath $pluginDir) { $plugins = @(Get-ChildItem -LiteralPath $pluginDir -File | Where-Object { $_.Name -match '\.dll(\.disabled)?$' }) }
        if ($plugins.Count -eq 0) { Write-Info '暂无插件 DLL' }
        else { for ($i = 0; $i -lt $plugins.Count; $i++) { Write-Host ("  {0}. {1}" -f ($i + 1), $plugins[$i].Name) } }
        Write-Host ' 1.启用 Rocket(复制 Extras/Rocket.Unturned 到 Modules) 2.停用 Rocket 3.打开插件目录(拖放 DLL) 4.启用/禁用某插件 5.OpenMod 说明 6.返回'
        $choice = Read-PilotInput '请选择'
        if ($choice -eq '1') {
            $src = Join-Path (Join-Path $u3ds 'Extras') 'Rocket.Unturned'
            if (-not (Test-Path -LiteralPath $src)) { Show-PilotError 'USP012' "未找到 $src,请先下载/更新服务器文件"; continue }
            if ($null -ne (Get-AnyServerProcess $Cfg)) { Write-Warn2 '有服务器正在运行,请先停服再启用 Rocket'; continue }
            try {
                $modulesDir = Join-Path $u3ds 'Modules'
                if (-not (Test-Path -LiteralPath $modulesDir)) { New-Item -ItemType Directory -Path $modulesDir -Force | Out-Null }
                Copy-Item -LiteralPath $src -Destination $modulesDir -Recurse -Force
                Write-Ok 'Rocket 已启用(随服版本,LDM 方式)。插件 DLL 放到 Servers/<实例>/Rocket/Plugins/,依赖放 Libraries/。'
            } catch { Show-PilotError 'USP012' $_.Exception.Message }
        } elseif ($choice -eq '2') {
            if ($null -ne (Get-AnyServerProcess $Cfg)) { Write-Warn2 '有服务器正在运行,请先停服再停用 Rocket'; continue }
            if (-not $rocketOn) { Write-Info 'Rocket 本来就未启用'; continue }
            if (-not (Read-YesNo '确认移除 Modules/Rocket.Unturned?(插件文件保留)' $false)) { continue }
            if (-not (Test-PathInsideRoot $rocketModule (Join-Path $u3ds 'Modules'))) { Show-PilotError 'USP014' $rocketModule; continue }
            try { Remove-Item -LiteralPath $rocketModule -Recurse -Force; Write-Ok 'Rocket 已停用' }
            catch { Show-PilotError 'USP012' $_.Exception.Message }
        } elseif ($choice -eq '3') {
            if (-not (Test-Path -LiteralPath $pluginDir)) { New-Item -ItemType Directory -Path $pluginDir -Force | Out-Null }
            Start-Process explorer.exe -ArgumentList ('"' + $pluginDir + '"')
            Write-Info "已打开插件目录,把插件 DLL 拖进去后重启服务器: $pluginDir"
            Write-Warn2 '只装可信来源的插件;本工具不会自动下载任意 DLL。'
        } elseif ($choice -eq '4') {
            $num = Read-PilotInput '输入插件序号'
            if ($num -match '^\d+$' -and [int]$num -ge 1 -and [int]$num -le $plugins.Count) {
                $file = $plugins[[int]$num - 1]
                if (-not (Test-PathInsideRoot $file.FullName $pluginDir)) { Show-PilotError 'USP014' $file.FullName; continue }
                try {
                    if ($file.Name -match '\.disabled$') { Rename-Item -LiteralPath $file.FullName -NewName ($file.Name -replace '\.disabled$', ''); Write-Ok '已启用,重启生效' }
                    else { Rename-Item -LiteralPath $file.FullName -NewName ($file.Name + '.disabled'); Write-Ok '已禁用,重启生效' }
                } catch { Show-PilotError 'USP012' $_.Exception.Message }
            } else { Show-PilotError 'USP008' '序号不合法' }
        } elseif ($choice -eq '5') {
            Write-Host 'OpenMod 为第三方框架,本工具不自动下载/安装(避免任意 DLL 风险)。手动安装指引见 docs/OpenMod与插件说明.md;装之前先备份,确认与当前游戏版本兼容。'
        } elseif ($choice -eq '6') { return }
    }
}

# ---------------- 备份 / 回档 / 导入导出 ----------------
function Get-BackupDir { $d = Join-Path $script:Root 'backups'; if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }; return $d }
function Get-InstanceBackups {
    # 备份文件名分隔符边界精确匹配:<id>-yyyyMMdd-HHmmss.zip,防 MyServer 误匹配 MyServer-2 的备份(H3)
    param([string]$Id)
    $pattern = '^' + [regex]::Escape($Id) + '-\d{8}-\d{6}\.zip$'
    return @(Get-ChildItem -LiteralPath (Get-BackupDir) -Filter '*.zip' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match $pattern } | Sort-Object LastWriteTime -Descending)
}
function Invoke-Backup {
    param($Cfg, [string]$Reason = '手动')
    $inst = Get-CurrentInstance $Cfg
    if ($null -eq $inst) { Show-PilotError 'USP011' '没有实例'; return $null }
    $dir = Get-InstanceDir $Cfg $inst.id
    $serversDir = Join-Path (Get-U3dsPath $Cfg) 'Servers'
    if (-not (Test-PathInsideRoot $dir $serversDir)) { Show-PilotError 'USP014' $dir; return $null }
    if (-not (Test-Path -LiteralPath $dir)) { Show-PilotError 'USP011' '实例目录不存在,还没生成过配置/存档'; return $null }
    if ($null -ne (Get-ServerProcess $Cfg $inst.id)) { Write-Warn2 '服务器运行中备份可能不一致,建议先在控制台 save;继续备份...' }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $zip = Join-Path (Get-BackupDir) ("{0}-{1}.zip" -f $inst.id, $stamp)
    if (-not (Test-PathInsideRoot $zip (Get-BackupDir))) { Show-PilotError 'USP014' $zip; return $null }
    try {
        Compress-Archive -Path (Join-Path $dir '*') -DestinationPath $zip -Force
        Write-Ok "备份完成($Reason): $zip"
        $keep = 5; if ($Cfg.backupKeep) { $keep = [int]$Cfg.backupKeep }
        if ($keep -lt 1) { $keep = 1 }
        $old = @(Get-InstanceBackups $inst.id | Select-Object -Skip $keep)
        foreach ($f in $old) {
            if (Test-PathInsideRoot $f.FullName (Get-BackupDir)) {
                Remove-Item -LiteralPath $f.FullName -Force; Write-Info "已清理超额旧备份: $($f.Name)"
            }
        }
        return $zip
    } catch { Show-PilotError 'USP011' $_.Exception.Message; return $null }
}
function Invoke-Restore {
    param($Cfg)
    $inst = Get-CurrentInstance $Cfg
    if ($null -ne (Get-ServerProcess $Cfg $inst.id)) { Write-Warn2 '请先安全停服再回档'; return $false }
    $files = @(Get-InstanceBackups $inst.id)
    if ($files.Count -eq 0) { Show-PilotError 'USP011' '没有该实例的备份'; return $false }
    for ($i = 0; $i -lt $files.Count; $i++) { Write-Host ("  {0}. {1} ({2})" -f ($i + 1), $files[$i].Name, $files[$i].LastWriteTime) }
    $num = Read-PilotInput '选择要回档的备份序号'
    if ($num -notmatch '^\d+$' -or [int]$num -lt 1 -or [int]$num -gt $files.Count) { Show-PilotError 'USP008' '序号不合法'; return $false }
    if (-not (Read-YesNo '回档会覆盖当前存档/配置(工具会先自动备份当前状态),确认?' $false)) { return $false }
    $autoBackup = Invoke-Backup $Cfg '回档前自动备份'
    if (-not $autoBackup) {
        Show-PilotError 'USP011' '回档前自动备份失败,已中止回档(当前存档未动)'
        return $false
    }
    $backupFile = $files[[int]$num - 1].FullName
    if (-not (Test-PathInsideRoot $backupFile (Get-BackupDir))) { Show-PilotError 'USP014' $backupFile; return $false }
    $dir = Get-InstanceDir $Cfg $inst.id
    $serversDir = Join-Path (Get-U3dsPath $Cfg) 'Servers'
    if (-not (Test-PathInsideRoot $dir $serversDir)) { Show-PilotError 'USP014' $dir; return $false }
    $tempDir = Join-Path (Get-BackupDir) ('restore-tmp-' + [guid]::NewGuid().ToString('N'))
    $oldDir = Join-Path $serversDir ('.restore-old-' + [guid]::NewGuid().ToString('N'))
    try {
        # 先解到临时目录并校验每个条目不穿越,再整体替换(H3)
        New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
        try { Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop } catch { }
        $archive = [System.IO.Compression.ZipFile]::OpenRead($backupFile)
        try {
            foreach ($entry in $archive.Entries) {
                $entryName = $entry.FullName
                if ($entryName -match '^[a-zA-Z]:' -or $entryName.StartsWith('/') -or $entryName.StartsWith('\')) {
                    throw "备份条目路径不安全,已拒绝回档: $entryName"
                }
                $destPath = [System.IO.Path]::GetFullPath((Join-Path $tempDir $entryName))
                if (-not (Test-PathInsideRoot $destPath $tempDir -AllowEqual)) {
                    throw "备份条目穿越目标目录,已拒绝回档: $entryName"
                }
            }
        } finally { $archive.Dispose() }
        Expand-Archive -LiteralPath $backupFile -DestinationPath $tempDir -Force
        if (-not (Test-Path -LiteralPath $serversDir)) { New-Item -ItemType Directory -Path $serversDir -Force | Out-Null }
        $hadOld = Test-Path -LiteralPath $dir
        if ($hadOld) { Move-Item -LiteralPath $dir -Destination $oldDir -Force }
        try {
            Move-Item -LiteralPath $tempDir -Destination $dir -Force
        } catch {
            if ($hadOld -and (Test-Path -LiteralPath $oldDir) -and -not (Test-Path -LiteralPath $dir)) {
                Move-Item -LiteralPath $oldDir -Destination $dir -Force
            }
            throw
        }
        if ($hadOld -and (Test-Path -LiteralPath $oldDir)) {
            if (Test-PathInsideRoot $oldDir $serversDir) { Remove-Item -LiteralPath $oldDir -Recurse -Force }
        }
        Write-Ok '回档完成,启动服务器验证存档'
        return $true
    } catch {
        Show-PilotError 'USP011' $_.Exception.Message
        return $false
    } finally {
        if (Test-Path -LiteralPath $tempDir) {
            if (Test-PathInsideRoot $tempDir (Get-BackupDir)) { Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
}
function Invoke-ImportServer {
    param($Cfg)
    $path = Read-PilotInput '输入已有 U3DS 目录路径(里面应有 ServerHelper.bat 和 Servers 文件夹)'
    $path = $path.Trim('"')
    if (-not (Test-Path -LiteralPath (Join-Path $path 'ServerHelper.bat'))) { Show-PilotError 'USP009' '该目录下没有 ServerHelper.bat,不是 U3DS 目录'; return }
    $Cfg.u3dsPath = $path
    $serversDir = Join-Path $path 'Servers'
    $found = @()
    if (Test-Path -LiteralPath $serversDir) {
        foreach ($d in (Get-ChildItem -LiteralPath $serversDir -Directory)) {
            if (Test-ValidServerId $d.Name) { $found += $d.Name }
        }
    }
    foreach ($id in $found) {
        if ($null -eq (Get-Instance $Cfg $id)) {
            $port = 27015
            $cmds = Read-Commands (Join-Path (Join-Path (Join-Path $serversDir $id) 'Server') 'Commands.dat')
            if ($cmds.Map['Port'] -match '^\d+$') {
                $parsedPort = [int]$cmds.Map['Port']
                if ($parsedPort -ge 1024 -and $parsedPort -le 65534) { $port = $parsedPort }
            }
            $Cfg.instances = @($Cfg.instances) + [pscustomobject]@{ id = $id; port = $port; internet = $false; difficultyNote = 'Normal' }
        }
    }
    if ($found.Count -gt 0) { $Cfg.currentInstance = $found[0] }
    Save-Config $Cfg
    Write-Ok "已纳管已有服务器: $path;发现实例: $($found -join ', ')"
}
function Invoke-ExportInstance {
    param($Cfg)
    Write-Warn2 '导出包会包含服务器密码与 GSLT等敏感配置。生成后不要公开分享、不要上传到公开网盘;迁移完成请删除导出包。'
    if (-not (Read-YesNo '确认生成导出包(包含密码/GSLT)?' $false)) { Write-Info '已取消导出'; return $false }
    $zip = Invoke-Backup $Cfg '导出/迁移'
    if ($zip) {
        Write-Host '迁移方法: 在新电脑放好本工具->一键开服下载服务器->停服->把此 zip 解压到 U3DS/Servers/<实例名>/ ->管理面板切换到同名实例。'
        Write-Warn2 '导出包含密码/GSLT 等敏感配置,不要公开分享。'
        return $true
    }
    return $false
}

# ---------------- 日志 / 诊断 / 性能 ----------------
function Show-LogTail {
    param($Cfg)
    $log = Get-LatestLogFile $Cfg
    if (-not $log) { Show-PilotError 'USP015' '未找到日志文件,服务器可能还没启动过'; return }
    Write-Info "日志文件: $log"
    Get-Content -LiteralPath $log -Tail 80 -Encoding UTF8 | ForEach-Object { Write-Host $_ }
}
function Invoke-LogDiagnosis {
    param($Cfg)
    $log = Get-LatestLogFile $Cfg
    if (-not $log) { Show-PilotError 'USP015' '未找到日志文件'; return }
    $text = ''
    try { $text = Get-Content -LiteralPath $log -Tail 1000 -Encoding UTF8 | Out-String } catch { Show-PilotError 'USP015' $_.Exception.Message; return }
    Write-Title '日志自动诊断'
    $found = 0
    $rules = @(
        @{ Pattern = '(?i)Loading level: 100%'; Level = 'OK'; Msg = '服务器已加载完成(就绪标志 Loading level: 100%)。' },
        @{ Pattern = '(?i)(port.*(in use|already|bind)|failed to bind|SocketException)'; Level = 'ERR'; Msg = '疑似端口占用:在配置向导换端口(两个连续 UDP),或关闭占用程序。错误码 USP006。' },
        @{ Pattern = '(?i)(workshop.*(fail|error)|failed to download.*(mod|workshop)|File_IDs)'; Level = 'ERR'; Msg = '疑似 Workshop 模组下载/加载失败:核对模组 ID 是否有效、地图模组是否填了地图名;删掉问题模组后重启验证。' },
        @{ Pattern = '(?i)(Commands\.dat|config.*(error|invalid)|failed to parse)'; Level = 'ERR'; Msg = '疑似配置错误:检查 Commands.dat 格式,或用 .bak 备份恢复;改配置前先停服。错误码 USP007。' },
        @{ Pattern = '(?i)(login token|GSLT|game server login|anonymous.*(not|no).*list)'; Level = 'ERR'; Msg = '疑似 GSLT 问题:Internet 列表需要有效 GSLT;朋友联机可改用 LAN+Server Code,无需 GSLT。不要把 GSLT 发给任何人。' },
        @{ Pattern = '(?i)(map.*not found|failed to load.*level|level.*not found)'; Level = 'ERR'; Msg = '疑似地图不存在:地图名拼写/大小写,或 Workshop 地图模组未添加/未下载完。' },
        @{ Pattern = '(?i)(rocket.*(error|fail)|plugin.*(error|exception))'; Level = 'ERR'; Msg = '疑似 Rocket/插件报错:逐个禁用插件排查;确认插件与当前游戏/Rocket 版本兼容。错误码 USP012。' }
    )
    foreach ($rule in $rules) {
        if ($text -match $rule.Pattern) {
            $found++
            if ($rule.Level -eq 'OK') { Write-Ok $rule.Msg } else { Write-Warn2 $rule.Msg }
        }
    }
    if ($found -eq 0) { Write-Info '未匹配到常见报错关键词。请查看完整日志尾部,或导出诊断报告提 Issue。' }
}
function Protect-SensitiveText {
    # 诊断脱敏(S3):Server Code、任意位置 token/password 键值、所有盘符 Users 路径、IP、Steam64ID
    param([string]$Text)
    if (-not $Text) { return '' }
    $t = $Text
    $t = $t -replace '(?im)^\s*(GSLT|Login_Token|Password)\s+.*$', '$1 ***已脱敏***'
    $t = [regex]::Replace($t, '(?i)("(?:login_token|token|password|passwd|pwd|gslt|secret)"\s*:\s*")[^"]*(")', '$1***已脱敏***$2')
    $t = [regex]::Replace($t, '(?i)\b(login_token|token|password|passwd|pwd|gslt|secret)\b(\s*[:=]\s*|\s+)(\S+)', '$1$2***已脱敏***')
    $t = [regex]::Replace($t, '(?i)(server\s*code\s*[:：]?\s*)[A-Za-z0-9-]{4,32}', '$1***已脱敏***')
    $t = $t -replace '[A-Fa-f0-9]{32,}', '***已脱敏***'
    $t = $t -replace '(?i)[A-Z]:\\Users\\[^\\\s]+', '***:\Users\***'
    if ($env:USERNAME -and $env:USERNAME.Length -ge 3) {
        $t = $t -replace [regex]::Escape($env:USERNAME), '***用户***'
    }
    $t = $t -replace '\b(?:\d{1,3}\.){3}\d{1,3}\b', '***IP***'
    $t = $t -replace '\b7656\d{13}\b', '***Steam64ID***'
    $t = $t -replace '\b\d{17}\b', '***Steam64ID***'
    return $t
}
function Export-DiagnosticReport {
    param($Cfg)
    $dir = Join-Path $script:Root 'diagnostics'
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $report = Join-Path $dir ("诊断报告-$stamp.txt")
    $inst = Get-CurrentInstance $Cfg
    $lines = @()
    $lines += "UnturnedServerPilot 诊断报告 $stamp"
    $lines += "PowerShell: $($PSVersionTable.PSVersion)"
    try { $lines += "系统: $((Get-CimInstance Win32_OperatingSystem).Caption)" } catch { }
    $lines += "工具路径含中文: $($script:Root -match '[^\x00-\x7F]'); 含空格: $($script:Root -match '\s')"
    $lines += "当前实例: $($inst.id); 端口: $($inst.port); Internet模式: $($inst.internet)"
    $lines += "服务器运行中: $($null -ne (Get-ServerProcess $Cfg))"
    $lines += "下载源设置: $($Cfg.downloadSource)"
    $lines += ''
    $lines += '--- Commands.dat(已脱敏) ---'
    $cmdPath = Get-CommandsPath $Cfg $inst.id
    if (Test-Path -LiteralPath $cmdPath) { $lines += Protect-SensitiveText (Get-Content -LiteralPath $cmdPath -Raw -Encoding UTF8) }
    else { $lines += '(不存在)' }
    $lines += ''
    $lines += '--- 工具日志尾部(已脱敏) ---'
    if (Test-Path -LiteralPath $script:LogFile) { $lines += Protect-SensitiveText ((Get-Content -LiteralPath $script:LogFile -Tail 100 -Encoding UTF8) | Out-String) }
    $lines += ''
    $lines += '--- 服务器日志尾部(已脱敏) ---'
    $log = Get-LatestLogFile $Cfg
    if ($log) { $lines += Protect-SensitiveText ((Get-Content -LiteralPath $log -Tail 150 -Encoding UTF8) | Out-String) }
    else { $lines += '(未找到服务器日志)' }
    $text = Protect-SensitiveText ($lines -join "`r`n")
    [System.IO.File]::WriteAllText($report, $text, (New-Object System.Text.UTF8Encoding($true)))
    Write-Ok "诊断报告已导出(已脱敏 GSLT/密码/Server Code/IP/Steam64ID/用户路径): $report"
    Write-Info '提 Issue 时附上此文件即可;发送前建议自己再扫一眼。'
}
function Show-Performance {
    param($Cfg)
    $proc = Get-ServerProcess $Cfg
    if ($null -eq $proc) { Write-Host '服务器状态: 已停止' -ForegroundColor Gray; return }
    $uptime = (Get-Date) - $proc.StartTime
    Write-Host '服务器状态: 运行中' -ForegroundColor Green
    Write-Host ("  PID: {0}; 内存约 {1:N0} MB; 已运行 {2} 小时 {3} 分钟" -f $proc.Id, ($proc.WorkingSet64 / 1MB), [int]$uptime.TotalHours, $uptime.Minutes)
    try {
        $cpu1 = $proc.TotalProcessorTime.TotalMilliseconds
        Start-Sleep -Seconds 1
        $proc.Refresh()
        $cpu2 = $proc.TotalProcessorTime.TotalMilliseconds
        $pct = [math]::Round((($cpu2 - $cpu1) / 1000 / $env:NUMBER_OF_PROCESSORS) * 100, 1)
        Write-Host ("  CPU 约 {0}% (1秒采样估算)" -f $pct)
    } catch { Write-Warn2 'CPU 采样失败(不影响服务器)' }
}

# ---------------- 防火墙 / UPnP / 加入信息 / 定时任务 / 监控 ----------------
function Invoke-FirewallRule {
    param($Cfg)
    $inst = Get-CurrentInstance $Cfg
    $p1 = [int]$inst.port; $p2 = $p1 + 1
    $program = Join-Path (Get-U3dsPath $Cfg) 'Unturned.exe'
    Write-Host "将添加 Windows 防火墙入站规则: UDP $p1,$p2,仅限程序 $program(仅 Internet/端口转发场景需要;LAN+Server Code 一般不需要)。"
    if (-not (Read-YesNo '确认添加?需要管理员权限,会弹 UAC' $false)) { return $false }
    $ruleName = "UnturnedServerPilot UDP $p1-$p2"
    try {
        if (Test-IsAdmin) {
            & netsh advfirewall firewall add rule "name=$ruleName" dir=in action=allow protocol=UDP "localport=$p1,$p2" "program=$program" | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "netsh 退出码 $LASTEXITCODE" }
        } else {
            $programEscaped = $program -replace "'", "''"
            $inner = "& netsh advfirewall firewall add rule 'name=$ruleName' dir=in action=allow protocol=UDP 'localport=$p1,$p2' 'program=$programEscaped'; exit `$LASTEXITCODE"
            $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($inner))
            $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-EncodedCommand', $encoded) -Verb RunAs -Wait -PassThru
            if ($proc.ExitCode -ne 0) { throw "提权进程退出码 $($proc.ExitCode)(netsh 可能失败)" }
        }
        Write-Ok "防火墙规则已添加: UDP $p1,$p2(仅限 Unturned.exe)"
        return $true
    } catch { Show-PilotError 'USP013' $_.Exception.Message; return $false }
}
function Show-UpnpGuide {
    param($Cfg)
    $inst = Get-CurrentInstance $Cfg
    Write-Title '端口转发 / UPnP 引导(工具不会自动改你的路由器)'
    Write-Host "朋友联机优先用 LAN+Server Code,零转发零设置。"
    Write-Host "若要 Internet 公开列表: 1) 路由器里把 UDP $($inst.port) 和 $([int]$inst.port + 1) 转发到本机局域网 IP;"
    Write-Host '2) 或在路由器开启 UPnP 后由游戏尝试自动映射(不同路由器效果不一);'
    Write-Host '3) 校园网/公司网通常无法转发,请改用 Server Code;'
    Write-Host '4) 本机防火墙规则可在菜单里添加(需管理员)。'
    try {
        $ips = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop | Where-Object { $_.IPAddress -notmatch '^127\.' -and $_.IPAddress -notmatch '^169\.254\.' } | Select-Object -ExpandProperty IPAddress
        Write-Host ("本机局域网 IP 参考: {0}" -f ($ips -join ', '))
    } catch { }
}
function Copy-JoinInfo {
    param($Cfg)
    $inst = Get-CurrentInstance $Cfg
    if ($null -eq $inst) { Show-PilotError 'USP008' '没有实例,请先创建'; return $false }
    $cmds = (Read-Commands (Get-CommandsPath $Cfg $inst.id)).Map
    $code = Find-ServerCode $Cfg
    $lines = @()
    $lines += "Unturned 服务器: $($cmds['Name'])"
    if ($inst.internet) { $lines += '加入: 游戏服务器浏览器搜索上面名字' }
    elseif ($code) { $lines += "加入: 游戏 Connect 输入 Server Code: $code" }
    else { $lines += '加入: 等服务器加载完后看控制台 Server Code,用 Connect 输入' }
    if ($cmds['Password']) { $lines += '有密码: 请向服主索取(工具不自动复制密码)' }
    $text = $lines -join "`r`n"
    if (-not $inst.internet -and -not $code) {
        Write-Warn2 '暂未从日志解析到 Server Code(服务器可能未启动或还没加载完),未复制。请等日志出现 Loading level: 100% 后重试。'
        return $false
    }
    try { Set-Clipboard -Value $text; Write-Ok '加入信息已复制到剪贴板(不含密码/GSLT)'; return $true }
    catch { Write-Host $text; Write-Warn2 '剪贴板不可用,加入信息已打印在上方,请手动复制。'; return $false }
}
function Invoke-ScheduleMenu {
    param($Cfg)
    Write-Title '定时备份 / 定时重启(Windows 计划任务)'
    Write-Host '说明: 通过 schtasks 创建计划任务,到点调用本脚本;电脑需开机且已登录。定时重启会先提示安全停服流程,无人值守时请慎用。'
    Write-Host ' 1.每天定时备份  2.删除定时备份  3.崩溃自动拉起开关  4.返回'
    $choice = Read-PilotInput '请选择'
    $inst = Get-CurrentInstance $Cfg
    if ($null -eq $inst) { Show-PilotError 'USP008' '没有实例,请先创建'; return }
    # 任务名含实例,每个实例独立任务,到点明确备份创建任务时的实例
    $taskName = 'UnturnedServerPilot-Backup-' + $inst.id
    if ($choice -eq '1') {
        $time = Read-PilotInput '每天几点备份(HH:mm,如 04:00)'
        if ($time -notmatch '^([01]\d|2[0-3]):[0-5]\d$') { Show-PilotError 'USP008' '时间格式应为 HH:mm(00:00-23:59)'; return }
        $scriptPath = Join-Path $script:Root 'pilot.ps1'
        $tr = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`" -Action Backup -InstanceId `"$($inst.id)`" -NonInteractive"
        # PS 5.1 传原生程序参数时会吞内层引号:先把内层 " 转义为 \",schtasks 解析后存入的才是带引号的完整命令(路径含空格也安全)
        $trArg = $tr.Replace('"', '\"')
        & schtasks /Create /TN $taskName /TR $trArg /SC DAILY /ST $time /F | Out-Null
        if ($LASTEXITCODE -eq 0) { Write-Ok "已创建每天 $time 定时备份(实例 $($inst.id),任务 $taskName)" } else { Show-PilotError 'USP999' "schtasks 退出码 $LASTEXITCODE" }
    } elseif ($choice -eq '2') {
        & schtasks /Delete /TN $taskName /F | Out-Null
        $rc = $LASTEXITCODE
        # 顺手清掉旧版全局任务名(不带实例的那个),不存在也无妨
        & schtasks /Delete /TN 'UnturnedServerPilot-Backup' /F 2>$null | Out-Null
        if ($rc -eq 0) { Write-Ok "已删除实例 $($inst.id) 的定时备份" } else { Write-Warn2 "删除定时备份未成功或任务原本不存在(schtasks 退出码 $rc)" }
    } elseif ($choice -eq '3') {
        $current = [bool]$Cfg.autoRestartOnCrash
        Write-Host "当前崩溃自动拉起: $current"
        if (Read-YesNo '切换开关?' $false) {
            $Cfg.autoRestartOnCrash = -not $current
            Save-Config $Cfg
            Write-Ok "已设置为 $($Cfg.autoRestartOnCrash);开启后启动服务器会附带监控窗口,崩溃自动拉起(指数退避,10 分钟内最多 5 次;手动停服不会拉起;关掉监控窗口即停止)"
        }
    }
}
function Start-CrashMonitor {
    param($Cfg)
    if (-not $Cfg.autoRestartOnCrash) { return }
    $inst = Get-CurrentInstance $Cfg
    if ($null -eq $inst) { return }
    if (Test-Path -LiteralPath (Get-IntentionalStopPath $inst.id)) { Write-Info '手动停服标记存在,不启动崩溃监控'; return }
    $scriptPath = Join-Path $script:Root 'pilot.ps1'
    Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $scriptPath + '"'), '-Action', 'Monitor', '-InstanceId', $inst.id, '-NonInteractive') | Out-Null
    Write-Info '已打开崩溃监控窗口(指数退避拉起,10 分钟内最多 5 次;手动停服不拉起;关闭该窗口停止监控)'
}
function Invoke-MonitorLoop {
    param($Cfg)
    $inst = Get-CurrentInstance $Cfg
    if ($null -eq $inst) { Show-PilotError 'USP008' '没有实例,监控退出'; return $false }
    $monitorId = $inst.id
    # 单例锁:同一实例只允许一个监控(H2)
    $mutex = New-Object System.Threading.Mutex($false, ('Local\UnturnedServerPilot-Monitor-' + $monitorId))
    $acquired = $false
    try { $acquired = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $acquired = $true }
    if (-not $acquired) {
        Write-Warn2 "实例 $monitorId 已有崩溃监控在运行,本窗口退出(单例锁)"
        $mutex.Dispose()
        return $true
    }
    try {
        Write-Title "崩溃监控中: 实例 $monitorId(关闭此窗口停止监控;手动停服不会拉起)"
        $restartTimes = @()
        $aliveSince = $null
        while ($true) {
            Start-Sleep -Seconds 15
            try { $cfgNow = Load-Config } catch { Write-Warn2 "监控读取配置失败,稍后重试: $($_.Exception.Message)"; continue }
            if (-not $cfgNow.autoRestartOnCrash) { Write-Info '自动拉起已关闭,监控退出'; return $true }
            if ($null -eq (Get-Instance $cfgNow $monitorId)) { Write-Warn2 "实例 $monitorId 已不存在,监控退出"; return $true }
            $cfgNow.currentInstance = $monitorId
            if (Test-Path -LiteralPath (Get-IntentionalStopPath $monitorId)) {
                if ($null -eq (Get-ServerProcess $cfgNow $monitorId)) {
                    Write-Info '检测到手动停服标记,监控不拉起并退出'
                    return $true
                }
            }
            if ($null -ne (Get-ServerProcess $cfgNow $monitorId)) {
                if ($null -eq $aliveSince) { $aliveSince = Get-Date }
                if (((Get-Date) - $aliveSince).TotalMinutes -ge 10) { $restartTimes = @() }
                continue
            }
            $aliveSince = $null
            $cutoff = (Get-Date).AddMinutes(-10)
            $restartTimes = @($restartTimes | Where-Object { $_ -gt $cutoff })
            if ($restartTimes.Count -ge 5) {
                Show-PilotError 'USP009' '10 分钟内已自动拉起 5 次仍崩溃,停止拉起。请看服务器日志排查配置/模组问题后手动启动。'
                return $false
            }
            $backoff = [math]::Min(300, 10 * [math]::Pow(2, $restartTimes.Count))
            Write-Warn2 "检测到服务器进程消失,$backoff 秒后自动拉起(指数退避;10 分钟内第 $($restartTimes.Count + 1)/5 次)..."
            Start-Sleep -Seconds $backoff
            if (Test-Path -LiteralPath (Get-IntentionalStopPath $monitorId)) { Write-Info '等待期间收到手动停服标记,不拉起,监控退出'; return $true }
            try { $cfgNow = Load-Config; $cfgNow.currentInstance = $monitorId } catch { continue }
            if ($null -eq (Get-ServerProcess $cfgNow $monitorId)) {
                $restartTimes += (Get-Date)
                Start-Server $cfgNow -FromMonitor | Out-Null
            }
        }
    } finally {
        try { $mutex.ReleaseMutex() } catch { }
        $mutex.Dispose()
    }
}
function Invoke-AdminMenu {
    param($Cfg)
    $inst = Get-CurrentInstance $Cfg
    Write-Title '管理员 / 白名单 / 封禁'
    Write-Host '1. Owner 管理员: 在配置向导填 Steam64ID(写入 Commands.dat 的 Owner)。'
    $permFile = Join-Path (Join-Path (Get-InstanceDir $Cfg $inst.id) 'Rocket') 'Permissions.config.xml'
    if (Test-Path -LiteralPath $permFile) {
        Write-Host "2. Rocket 权限文件已找到: $permFile"
        if (Read-YesNo '用记事本打开编辑?' $false) { Start-Process notepad.exe -ArgumentList ('"' + $permFile + '"') }
    } else {
        Write-Host '2. 未找到 Rocket Permissions.config.xml: 需先启用 Rocket 并启动一次服务器生成;工具不乱造该文件格式。'
    }
    Write-Host '3. 白名单/封禁: 以游戏/Rocket 实际生成的文件与控制台命令为准,见 docs/使用说明.md 对应章节;不要照抄不明来源的格式。'
    Write-Host '4. 常用控制台命令(在服务器窗口输入): save 保存, shutdown 安全停服。'
}
function Show-Faq {
    Write-Title '常见问题排查'
    Write-Host 'Q 朋友搜不到服务器? A 朋友联机用 LAN+Server Code,不用搜列表;Internet 列表需 GSLT+端口转发。'
    Write-Host 'Q 下载很慢/失败? A Steam CDN 有国内节点;换网络、开关代理、校园网换热点;工具会自动重试(默认只用官方源,镜像需显式开启且验签名)。'
    Write-Host 'Q 启动闪退? A 看服务器窗口报错;菜单"日志诊断";先"更新/修复服务器(validate)"。'
    Write-Host 'Q 模组不生效? A 确认 File ID 正确、重启已下载完;地图模组还要改地图名。'
    Write-Host 'Q 改了配置没生效? A 停服后改、重启生效;确认改的是当前实例。'
    Write-Host 'Q 端口占用? A 配置向导换端口(两个连续 UDP)。'
    Write-Host 'Q 存档在哪? A U3DS/Servers/<实例名>/;备份在工具 backups/。'
    Write-Host '更多见 docs/使用说明.md 与 docs/错误码对照表.md。'
}
function Invoke-DownloadSourceMenu {
    param($Cfg)
    Write-Title '下载源设置'
    Write-Host "当前: $($Cfg.downloadSource),镜像开关 allowMirrors=$($Cfg.allowMirrors)(默认关,只用官方源)"
    Write-Host '说明: SteamCMD 与服务器文件走 Steam 官方 CDN(有国内节点)。镜像默认关闭,仅显式开启(opt-in)后才用于 SteamCMD zip 等合法公开文件,且解压后必须验 steamcmd.exe 的 Valve 签名,签名无效拒绝运行。'
    Write-Host ' 1.Auto(测速择优,需开启镜像)  2.Official(只用官方,推荐)  3.Manual(按 mirrors 顺序,需开启镜像)  4.测速官方源  5.返回'
    $choice = Read-PilotInput '请选择'
    if ($choice -eq '1' -or $choice -eq '3') {
        Write-Warn2 '开启镜像意味着 SteamCMD zip 可能来自第三方源。工具会验 Valve 签名兜底,但仍建议只填可信 https 镜像前缀。'
        if (-not (Read-YesNo '确认显式开启镜像(opt-in)?' $false)) { Write-Info '已取消,保持官方源'; return }
        $Cfg.allowMirrors = $true
        $Cfg.downloadSource = if ($choice -eq '1') { 'Auto' } else { 'Manual' }
        Save-Config $Cfg
        Write-Ok "已开启镜像并设为 $($Cfg.downloadSource)(在 pilot.json 的 mirrors 里填 https 镜像前缀)"
    }
    elseif ($choice -eq '2') { $Cfg.downloadSource = 'Official'; $Cfg.allowMirrors = $false; Save-Config $Cfg; Write-Ok '已设为 Official(镜像关闭)' }
    elseif ($choice -eq '4') {
        $ms = Measure-UrlSpeed $script:SteamCmdOfficialUrl
        if ($ms -eq [int]::MaxValue) { Show-PilotError 'USP002' '官方源测速失败' }
        else { Write-Ok "官方源响应约 $ms ms" }
    }
}

# ---------------- 一键开服 / 主菜单 ----------------
function Invoke-OneClick {
    param($Cfg)
    Write-Title 'UnturnedServerPilot 一键开服'
    Write-Host '流程: 预检 -> 下载 SteamCMD -> 下载/更新服务器 -> 生成配置 -> 启动 -> 显示加入方式' -ForegroundColor Gray
    if (-not (Invoke-Precheck $Cfg)) { Write-Warn2 '预检未通过且未确认继续,已停止。按上面提示处理后重新双击一键开服。'; return $false }
    if (-not (Install-SteamCmd $Cfg)) { return $false }
    $helper = Join-Path (Get-U3dsPath $Cfg) 'ServerHelper.bat'
    if (Test-Path -LiteralPath $helper) {
        Write-Ok '服务器文件已存在(更新请用管理面板"更新/修复服务器")'
    } else {
        if (-not (Invoke-SteamCmdUpdate $Cfg)) { return $false }
    }
    $inst = Get-CurrentInstance $Cfg
    Ensure-InstanceConfig $Cfg $inst
    Write-Ok "默认配置就绪: 实例 $($inst.id),地图 PEI,端口 $($inst.port)/$([int]$inst.port + 1),LAN+Server Code 朋友联机"
    if (Start-Server $Cfg) {
        Start-CrashMonitor $Cfg
        Write-Host ''
        Write-Host '开服完成! 把 Server Code 发给朋友即可加入。改名字/地图/密码:双击 管理面板.bat -> 配置向导。' -ForegroundColor Green
        Write-Host '停服: 到服务器窗口输入 save 回车,再 shutdown 回车。' -ForegroundColor Yellow
        return $true
    }
    return $false
}
function Show-StatusLine {
    param($Cfg)
    $inst = Get-CurrentInstance $Cfg
    $proc = Get-ServerProcess $Cfg
    if ($null -ne $proc) { Write-Host ("当前实例: {0} | 状态: 运行中 | 端口 {1}/{2}" -f $inst.id, $inst.port, ([int]$inst.port + 1)) -ForegroundColor Green }
    else { Write-Host ("当前实例: {0} | 状态: 已停止 | 端口 {1}/{2}" -f $inst.id, $inst.port, ([int]$inst.port + 1)) -ForegroundColor Gray }
}
function Invoke-MainMenu {
    param($Cfg)
    if ($script:NonInteractive) {
        Show-PilotError 'USP008' '管理面板菜单需要交互,不能与 -NonInteractive 一起用。请用 -Action OneClick/Start/Stop/Backup/Precheck/CopyJoinInfo。'
        return $false
    }
    while ($true) {
        Write-Title 'UnturnedServerPilot 管理面板'
        Show-StatusLine $Cfg
        Write-Host '  [核心开服]' -ForegroundColor Cyan
        Write-Host '    1. 一键开服(预检+下载+启动)    2. 启动服务器'
        Write-Host '    3. 安全停止服务器              4. 重启服务器'
        Write-Host '    10. 更新 / 修复服务器          17. 环境预检'
        Write-Host '  [实例与配置]' -ForegroundColor Cyan
        Write-Host '    5. 配置向导(名/地图/密码等)    6. 多实例管理'
        Write-Host '    13. 管理员/白名单/封禁         14. 导入已有 / 导出迁移'
        Write-Host '    20. 打开高级配置(Config.json)  18. 下载源设置/测速'
        Write-Host '  [模组与插件]' -ForegroundColor Cyan
        Write-Host '    7. Workshop 模组               8. Rocket / 插件'
        Write-Host '  [备份与诊断]' -ForegroundColor Cyan
        Write-Host '    9. 备份 / 回档                 15. 定时备份 / 崩溃拉起'
        Write-Host '    11. 日志查看与诊断             12. 加入信息 / 端口 / 防火墙'
        Write-Host '    16. 性能监控                   19. 常见问题排查'
        Write-Host '  [Web 指挥台] 21. 打开本地 Web 控制台(浏览器,仅本机)'
        Write-Host '  0. 退出'
        $choice = Read-PilotInput '请选择'
        try {
            switch ($choice) {
                '1' { Invoke-OneClick $Cfg }
                '2' { if (Start-Server $Cfg) { Start-CrashMonitor $Cfg } }
                '3' { Stop-Server $Cfg | Out-Null }
                '4' { if (Restart-Server $Cfg) { Start-CrashMonitor $Cfg } }
                '5' { Invoke-ConfigWizard $Cfg }
                '6' {
                    Write-Host ' 1.列表 2.创建 3.切换 4.克隆当前 5.删除'
                    $sub = Read-PilotInput '请选择'
                    if ($sub -eq '1') { Show-Instances $Cfg }
                    elseif ($sub -eq '2') { New-Instance $Cfg }
                    elseif ($sub -eq '3') { Switch-Instance $Cfg }
                    elseif ($sub -eq '4') { Clone-Instance $Cfg }
                    elseif ($sub -eq '5') { Remove-Instance $Cfg }
                }
                '7' { Invoke-WorkshopMenu $Cfg }
                '8' { Invoke-PluginMenu $Cfg }
                '9' {
                    Write-Host ' 1.立即备份 2.回档'
                    $sub = Read-PilotInput '请选择'
                    if ($sub -eq '1') { Invoke-Backup $Cfg | Out-Null }
                    elseif ($sub -eq '2') { Invoke-Restore $Cfg }
                }
                '10' {
                    if ($null -ne (Get-AnyServerProcess $Cfg)) { Write-Warn2 '更新前请先安全停服'; break }
                    Write-Host ' 1.更新(app_update) 2.修复验证(validate,较慢)'
                    $sub = Read-PilotInput '请选择'
                    if ($sub -eq '1' -or $sub -eq '2') {
                        $curInst = Get-CurrentInstance $Cfg
                        if (Test-Path -LiteralPath (Get-InstanceDir $Cfg $curInst.id)) {
                            $preBackup = Invoke-Backup $Cfg '更新前自动备份'
                            if (-not $preBackup) { Write-Warn2 '更新前自动备份失败,已中止更新'; break }
                        } else { Write-Info '实例目录尚不存在,跳过更新前备份' }
                        if ($sub -eq '1') { Invoke-SteamCmdUpdate $Cfg | Out-Null }
                        else { Invoke-SteamCmdUpdate $Cfg -Validate | Out-Null }
                    }
                    Write-Info '更新出问题回滚: 停服后用菜单 9 回档到更新前备份(存档/配置);服务器文件本身可再 validate 修复。'
                }
                '11' {
                    Write-Host ' 1.日志尾部 2.自动诊断 3.导出诊断报告(脱敏)'
                    $sub = Read-PilotInput '请选择'
                    if ($sub -eq '1') { Show-LogTail $Cfg }
                    elseif ($sub -eq '2') { Invoke-LogDiagnosis $Cfg }
                    elseif ($sub -eq '3') { Export-DiagnosticReport $Cfg }
                }
                '12' {
                    Write-Host ' 1.显示加入方式 2.复制加入信息 3.端口转发/UPnP引导 4.添加防火墙规则(管理员)'
                    $sub = Read-PilotInput '请选择'
                    if ($sub -eq '1') { Show-JoinInfo $Cfg }
                    elseif ($sub -eq '2') { Copy-JoinInfo $Cfg }
                    elseif ($sub -eq '3') { Show-UpnpGuide $Cfg }
                    elseif ($sub -eq '4') { Invoke-FirewallRule $Cfg }
                }
                '13' { Invoke-AdminMenu $Cfg }
                '14' {
                    Write-Host ' 1.导入已有 U3DS 2.导出当前实例(迁移)'
                    $sub = Read-PilotInput '请选择'
                    if ($sub -eq '1') { Invoke-ImportServer $Cfg }
                    elseif ($sub -eq '2') { Invoke-ExportInstance $Cfg }
                }
                '15' { Invoke-ScheduleMenu $Cfg }
                '16' { Show-Performance $Cfg }
                '17' { Invoke-Precheck $Cfg | Out-Null }
                '18' { Invoke-DownloadSourceMenu $Cfg }
                '19' { Show-Faq }
                '20' {
                    $inst = Get-CurrentInstance $Cfg
                    $instDir = Get-InstanceDir $Cfg $inst.id
                    $configJson = Join-Path $instDir 'Config.json'
                    $configTxt = Join-Path $instDir 'Config.txt'
                    $advancedConfig = $null
                    if (Test-Path -LiteralPath $configJson) { $advancedConfig = $configJson }
                    elseif (Test-Path -LiteralPath $configTxt) { $advancedConfig = $configTxt }
                    if ($advancedConfig) { Start-Process notepad.exe -ArgumentList ('"' + $advancedConfig + '"'); Write-Info "已打开 $advancedConfig(现代 U3DS 为 Config.json,旧版为 Config.txt;难度在配置向导里改 Mode;这里改其他高级项,改前停服,改后重启)" }
                    else { Write-Warn2 '高级配置还不存在: Config.json(现代 U3DS)或 Config.txt(旧版)由游戏首次启动在实例根目录生成。先启动一次服务器再来。' }
                }
                '21' { Invoke-WebUI $Cfg }
                '0' { return $true }
                default { Write-Warn2 '请输入菜单数字' }
            }
        } catch {
            Show-PilotError 'USP999' $_.Exception.Message
        }
        if ($choice -ne '0') { Pause-Return }
    }
}


# ---------------- 本地 Web 指挥台 (v2.2.1) ----------------
# HttpListener 仅监听 127.0.0.1 随机端口 + 高熵 Token;写 API 强制 Token+POST。
# 托管模式下指令经队列由宿主写入服务器 stdin 真生效;Compat 模式宿主不在时明确报错,绝不假装已发送。
$script:WebCpuLast = $null
$script:FirewallCache = @{}
$script:NetworkCache = $null
$script:NetworkCacheAt = $null
$script:VpnCache = $null
$script:VpnCacheAt = $null
function Test-UdpPortFreeFast {
    param([int]$Port)
    try {
        $props = [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties()
        foreach ($ep in $props.GetActiveUdpListeners()) { if ($ep.Port -eq $Port) { return $false } }
        return $true
    } catch { return $true }
}
function Get-FirewallStateCached {
    param([int]$Port)
    $key = [string]$Port
    $now = Get-Date
    if ($script:FirewallCache.ContainsKey($key)) {
        $c = $script:FirewallCache[$key]
        if (($now - $c.At).TotalSeconds -lt 60) { return $c }
    }
    $ok = $false; $detail = '未检测到本工具防火墙规则(LAN+Server Code 一般不需要)'
    try {
        $rule = Get-NetFirewallRule -DisplayName "UnturnedServerPilot UDP $Port-$($Port + 1)" -ErrorAction Stop
        if ($rule) { $ok = $true; $detail = '已添加 UDP 入站规则' }
    } catch { }
    $entry = @{ At = $now; Ok = $ok; Detail = $detail }
    $script:FirewallCache[$key] = $entry
    return $entry
}
function Get-ProxyInfoLight {
    # Registry/env only: no TCP port scan, safe for first paint.
    param($Cfg)
    $systemProxy = ''
    try {
        $key = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
        if ($key.ProxyEnable -eq 1 -and $key.ProxyServer) { $systemProxy = [string]$key.ProxyServer }
    } catch { }
    if (-not $systemProxy) {
        foreach ($envName in @('HTTPS_PROXY','https_proxy','HTTP_PROXY','http_proxy')) {
            $v = [Environment]::GetEnvironmentVariable($envName)
            if ($v) { $systemProxy = $v; break }
        }
    }
    $mode = 'Auto'; if ($Cfg -and $Cfg.proxyMode) { $mode = [string]$Cfg.proxyMode }
    $local = @(); $dead = $false
    if ($script:NetworkCache -and $script:NetworkCache.proxy) {
        $local = @($script:NetworkCache.proxy.localPorts); $dead = [bool]$script:NetworkCache.proxy.deadProxy
    }
    return [ordered]@{ mode=$mode; systemProxy=$systemProxy; deadProxy=$dead; localPorts=$local }
}
function New-WebToken {
    $bytes = New-Object byte[] 32
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    return ([System.BitConverter]::ToString($bytes) -replace '-', '').ToLowerInvariant()
}
function Send-WebJson {
    param($Context, [int]$Status, $Obj)
    $json = $Obj | ConvertTo-Json -Depth 8
    $buf = [System.Text.Encoding]::UTF8.GetBytes($json)
    $Context.Response.StatusCode = $Status
    $Context.Response.ContentType = 'application/json; charset=utf-8'
    $Context.Response.ContentLength64 = $buf.Length
    $Context.Response.OutputStream.Write($buf, 0, $buf.Length)
    $Context.Response.OutputStream.Close()
}
function Read-WebBody {
    param($Context)
    if ($Context.Request.ContentLength64 -gt 1048576) { throw '请求体过大(上限 1MB)' }
    $reader = New-Object System.IO.StreamReader($Context.Request.InputStream, [System.Text.Encoding]::UTF8)
    try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
    if ([string]::IsNullOrWhiteSpace($text)) { return [pscustomobject]@{} }
    return ($text | ConvertFrom-Json)
}
function Start-WebBackgroundAction {
    param([string]$ActionName, [string]$InstanceId)
    $scriptPath = Join-Path $script:Root 'pilot.ps1'
    $logPath = Join-Path $script:LogDir ('web-' + $ActionName + '-' + (Get-Date -Format 'yyyyMMddHHmmss') + '.log')
    $args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $scriptPath + '"'), '-Action', $ActionName, '-InstanceId', $InstanceId, '-NonInteractive')
    Start-Process -FilePath 'powershell.exe' -ArgumentList $args -WorkingDirectory $script:Root -WindowStyle Hidden -RedirectStandardOutput $logPath -RedirectStandardError ($logPath + '.err') | Out-Null
    return $logPath
}
function Get-WebState {
    param($Cfg)
    $inst = Get-CurrentInstance $Cfg
    $proc = Get-ServerProcess $Cfg $inst.id
    $instances = @()
    foreach ($i in @($Cfg.instances)) { $instances += [ordered]@{ id = [string]$i.id; port = [int]$i.port; internet = [bool]$i.internet } }
    return [ordered]@{
        ok = $true; version = $script:Version; currentInstance = [string]$inst.id
        instances = $instances; running = ($null -ne $proc)
        pid = $(if ($null -ne $proc) { $proc.Id } else { $null })
        internet = [bool]$inst.internet; serverCode = (Find-ServerCode $Cfg)
        autoRestartOnCrash = [bool]$Cfg.autoRestartOnCrash
        launchMode = [string]$Cfg.launchMode; managedHost = (Test-ManagedHostAlive $inst.id)
        schedule = $Cfg.schedule
    }
}
function Get-GameplayConfigPath {
    param($Cfg, [string]$Id)
    $dir = Get-InstanceDir $Cfg $Id
    $json = Join-Path $dir 'Config.json'
    if (Test-Path -LiteralPath $json) { return $json }
    $txt = Join-Path $dir 'Config.txt'
    if (Test-Path -LiteralPath $txt) { return $txt }
    return $null
}
function Find-JsonSectionValue {
    param($Obj, [string]$Section, [string]$Key)
    if ($null -eq $Obj -or $Obj -isnot [pscustomobject]) { return $null }
    foreach ($prop in $Obj.PSObject.Properties) {
        if ($prop.Name -eq $Section -and $prop.Value -is [pscustomobject]) {
            foreach ($sub in $prop.Value.PSObject.Properties) {
                if ($sub.Name -eq $Key) { return $sub.Value }
            }
        }
        $found = Find-JsonSectionValue $prop.Value $Section $Key
        if ($null -ne $found) { return $found }
    }
    return $null
}
function Set-JsonSectionValue {
    param($Obj, [string]$Section, [string]$Key, $Value)
    if ($null -eq $Obj -or $Obj -isnot [pscustomobject]) { return $false }
    foreach ($prop in $Obj.PSObject.Properties) {
        if ($prop.Name -eq $Section -and $prop.Value -is [pscustomobject]) {
            foreach ($sub in $prop.Value.PSObject.Properties) {
                if ($sub.Name -eq $Key) { $sub.Value = $Value; return $true }
            }
        }
        if (Set-JsonSectionValue $prop.Value $Section $Key $Value) { return $true }
    }
    return $false
}
function Get-GameplayValues {
    param($Cfg, [string]$Id)
    $result = [ordered]@{ loot = $null; zombie = $null; path = $null }
    $path = Get-GameplayConfigPath $Cfg $Id
    if (-not $path) { return $result }
    $result.path = [System.IO.Path]::GetFileName($path)
    try {
        if ($path -match '\.json$') {
            $obj = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
            $result.loot = Find-JsonSectionValue $obj 'Items' 'Spawn_Chance'
            $z = Find-JsonSectionValue $obj 'Zombies' 'Spawn_Chance'
            if ($null -eq $z) { $z = Find-JsonSectionValue $obj 'Zombies' 'Damage_Multiplier' }
            $result.zombie = $z
        } else {
            $section = ''
            foreach ($line in (Get-Content -LiteralPath $path -Encoding UTF8)) {
                $trim = $line.Trim()
                if ($trim -match '^([A-Za-z]+)\s*$') { $section = $Matches[1]; continue }
                if ($section -eq 'Items' -and $trim -match '^Spawn_Chance\s+([0-9.]+)') { $result.loot = [double]$Matches[1] }
                if ($section -eq 'Zombies' -and $trim -match '^(Spawn_Chance|Damage_Multiplier)\s+([0-9.]+)') { $result.zombie = [double]$Matches[2] }
            }
        }
    } catch { Write-PilotLog "Gameplay config read failed: $($_.Exception.Message)" }
    return $result
}
function Save-GameplayValues {
    param($Cfg, [string]$Id, $Loot, $Zombie)
    if ($null -eq $Loot -and $null -eq $Zombie) { return }
    $path = Get-GameplayConfigPath $Cfg $Id
    if (-not $path) { throw '高级配置 Config.json/Config.txt 尚不存在(由游戏首次启动生成),掉落/僵尸参数无法写入,已中止保存' }
    $current = Get-GameplayValues $Cfg $Id
    if ($null -ne $Loot -and $null -eq $current.loot) { throw 'Config 中未找到 Items.Spawn_Chance,拒绝编造键名写入,已中止保存' }
    if ($null -ne $Zombie -and $null -eq $current.zombie) { throw 'Config 中未找到 Zombies 相关键,拒绝编造键名写入,已中止保存' }
    Copy-Item -LiteralPath $path -Destination ($path + '.bak-' + (Get-Date -Format 'yyyyMMddHHmmss')) -Force
    if ($path -match '\.json$') {
        $raw = Get-Content -LiteralPath $path -Raw -Encoding UTF8
        $obj = $raw | ConvertFrom-Json
        if ($null -ne $Loot) { [void](Set-JsonSectionValue $obj 'Items' 'Spawn_Chance' ([double]$Loot)) }
        if ($null -ne $Zombie) {
            if (-not (Set-JsonSectionValue $obj 'Zombies' 'Spawn_Chance' ([double]$Zombie))) {
                [void](Set-JsonSectionValue $obj 'Zombies' 'Damage_Multiplier' ([double]$Zombie))
            }
        }
        $json = $obj | ConvertTo-Json -Depth 12
        [void]($json | ConvertFrom-Json)
        [System.IO.File]::WriteAllText($path, $json, (New-Object System.Text.UTF8Encoding($false)))
    } else {
        $lines = @(Get-Content -LiteralPath $path -Encoding UTF8)
        $section = ''; $out = @()
        foreach ($line in $lines) {
            $trim = $line.Trim()
            if ($trim -match '^([A-Za-z]+)\s*$') { $section = $Matches[1] }
            if ($null -ne $Loot -and $section -eq 'Items' -and $trim -match '^Spawn_Chance\s+') {
                $out += ('    Spawn_Chance ' + ([double]$Loot).ToString([System.Globalization.CultureInfo]::InvariantCulture)); continue
            }
            if ($null -ne $Zombie -and $section -eq 'Zombies' -and $trim -match '^(Spawn_Chance|Damage_Multiplier)\s+') {
                $out += ('    ' + $Matches[1] + ' ' + ([double]$Zombie).ToString([System.Globalization.CultureInfo]::InvariantCulture)); continue
            }
            $out += $line
        }
        [System.IO.File]::WriteAllLines($path, [string[]]$out, (New-Object System.Text.UTF8Encoding($false)))
    }
}
function Get-WorkshopNotesPath { param($Cfg, [string]$Id) return (Join-Path (Get-InstanceDir $Cfg $Id) 'pilot-workshop-notes.json') }
function Read-WorkshopNotes {
    param($Cfg, [string]$Id)
    $path = Get-WorkshopNotesPath $Cfg $Id
    if (-not (Test-Path -LiteralPath $path)) { return @{} }
    try {
        $obj = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
        $map = @{}
        foreach ($prop in $obj.PSObject.Properties) { $map[$prop.Name] = [string]$prop.Value }
        return $map
    } catch { return @{} }
}
function Save-WorkshopNotes {
    param($Cfg, [string]$Id, $Notes)
    $path = Get-WorkshopNotesPath $Cfg $Id
    $dir = Split-Path -Parent $path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [System.IO.File]::WriteAllText($path, ($Notes | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
}
function Get-ListIds {
    param([string]$Path)
    $ids = @()
    if (Test-Path -LiteralPath $Path) {
        foreach ($line in (Get-Content -LiteralPath $Path -Encoding UTF8 -ErrorAction SilentlyContinue)) {
            foreach ($m in [regex]::Matches($line, '7656\d{13}')) { if ($ids -notcontains $m.Value) { $ids += $m.Value } }
        }
    }
    return $ids
}
function Edit-IdListFile {
    param([string]$Path, [string]$SteamId, [bool]$Add)
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $lines = @()
    if (Test-Path -LiteralPath $Path) {
        Copy-Item -LiteralPath $Path -Destination ($Path + '.bak-' + (Get-Date -Format 'yyyyMMddHHmmss')) -Force
        $lines = @(Get-Content -LiteralPath $Path -Encoding UTF8)
    }
    if ($Add) {
        if ((Get-ListIds $Path) -contains $SteamId) { return '已在名单中' }
        $lines += $SteamId
    } else {
        $lines = @($lines | Where-Object { $_ -notmatch [regex]::Escape($SteamId) })
    }
    [System.IO.File]::WriteAllLines($Path, [string[]]$lines, (New-Object System.Text.UTF8Encoding($false)))
    return '已写入名单文件(已备份旧文件),重启服务器或在控制台执行对应命令后生效'
}
function Invoke-WebRestore {
    param($Cfg, [string]$Name)
    $inst = Get-CurrentInstance $Cfg
    if ($Name -notmatch ('^' + [regex]::Escape($inst.id) + '-\d{8}-\d{6}\.zip$')) { throw '备份文件名不合法' }
    if ($null -ne (Get-ServerProcess $Cfg $inst.id)) { throw '请先安全停服再回档' }
    $backupFile = Join-Path (Get-BackupDir) $Name
    if (-not (Test-Path -LiteralPath $backupFile)) { throw '备份文件不存在' }
    $autoBackup = Invoke-Backup $Cfg 'Web回档前自动备份'
    if (-not $autoBackup) { throw '回档前自动备份失败,已中止回档' }
    $dir = Get-InstanceDir $Cfg $inst.id
    $serversDir = Join-Path (Get-U3dsPath $Cfg) 'Servers'
    $tempDir = Join-Path (Get-BackupDir) ('restore-tmp-' + [guid]::NewGuid().ToString('N'))
    $oldDir = Join-Path $serversDir ('.restore-old-' + [guid]::NewGuid().ToString('N'))
    try {
        New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
        try { Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop } catch { }
        $archive = [System.IO.Compression.ZipFile]::OpenRead($backupFile)
        try {
            foreach ($entry in $archive.Entries) {
                $entryName = $entry.FullName
                if ($entryName -match '^[a-zA-Z]:' -or $entryName.StartsWith('/') -or $entryName.StartsWith('\')) { throw "备份条目路径不安全: $entryName" }
                $destPath = [System.IO.Path]::GetFullPath((Join-Path $tempDir $entryName))
                if (-not (Test-PathInsideRoot $destPath $tempDir -AllowEqual)) { throw "备份条目穿越目标目录: $entryName" }
            }
        } finally { $archive.Dispose() }
        Expand-Archive -LiteralPath $backupFile -DestinationPath $tempDir -Force
        if (-not (Test-Path -LiteralPath $serversDir)) { New-Item -ItemType Directory -Path $serversDir -Force | Out-Null }
        $hadOld = Test-Path -LiteralPath $dir
        if ($hadOld) { Move-Item -LiteralPath $dir -Destination $oldDir -Force }
        try { Move-Item -LiteralPath $tempDir -Destination $dir -Force }
        catch {
            if ($hadOld -and (Test-Path -LiteralPath $oldDir) -and -not (Test-Path -LiteralPath $dir)) { Move-Item -LiteralPath $oldDir -Destination $dir -Force }
            throw
        }
        if ($hadOld -and (Test-Path -LiteralPath $oldDir) -and (Test-PathInsideRoot $oldDir $serversDir)) { Remove-Item -LiteralPath $oldDir -Recurse -Force }
        return '回档完成,启动服务器验证存档'
    } finally {
        if ((Test-Path -LiteralPath $tempDir) -and (Test-PathInsideRoot $tempDir (Get-BackupDir))) { Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
function Get-VpnAdapters {
    param([switch]$CachedOnly)
    if ($script:VpnCache -and $script:VpnCacheAt -and ((Get-Date) - $script:VpnCacheAt).TotalSeconds -lt 60) { return $script:VpnCache }
    if ($CachedOnly) { if ($script:VpnCache) { return $script:VpnCache } else { return @() } }
    $result = @()
    try {
        foreach ($a in @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop | Where-Object { $_.IPAddress -notmatch '^127\.' -and $_.IPAddress -notmatch '^169\.254\.' })) {
            $kind = $null
            if ($a.InterfaceAlias -match '(?i)tailscale') { $kind = 'Tailscale' }
            elseif ($a.InterfaceAlias -match '(?i)zerotier') { $kind = 'ZeroTier' }
            elseif ($a.InterfaceAlias -match '(?i)radmin') { $kind = 'Radmin' }
            elseif ($a.IPAddress -match '^100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.') { $kind = 'Tailscale' }
            elseif ($a.IPAddress -match '^26\.') { $kind = 'Radmin' }
            if ($kind) { $result += [ordered]@{ kind=$kind; name=[string]$a.InterfaceAlias; ip=[string]$a.IPAddress } }
        }
    } catch { }
    $script:VpnCache = $result; $script:VpnCacheAt = Get-Date
    return $result
}
function Get-NetworkState {
    param($Cfg, [switch]$Refresh)
    $urls = @($script:SteamCmdOfficialUrl)
    if ($Cfg.steamCmdPrefix) { $urls += ($Cfg.steamCmdPrefix.TrimEnd('/') + '/' + $script:SteamCmdOfficialUrl) }
    foreach ($m in @($Cfg.mirrors)) { $urls += ([string]$m).TrimEnd('/') + '/' + $script:SteamCmdOfficialUrl }
    $urls = @($urls | Select-Object -Unique)
    $dl = $script:DownloadStatus
    $dlFile = Join-Path (Get-RunDir) 'download-status.json'
    if (Test-Path -LiteralPath $dlFile) { try { $dl = Get-Content -LiteralPath $dlFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { } }
    if (-not $Refresh) {
        # First paint: never bench / scan synchronously; serve cache or pending list.
        if ($script:NetworkCache) {
            $cached = $script:NetworkCache
            return [ordered]@{ ok=$true; proxy=(Get-ProxyInfoLight $Cfg); sources=@($cached.sources); download=$dl; vpn=@(Get-VpnAdapters -CachedOnly)
                proxyMode=[string]$Cfg.proxyMode; steamCmdPrefix=[string]$Cfg.steamCmdPrefix; gitHubPrefix=[string]$Cfg.gitHubPrefix; cached=$true }
        }
        $pending = @()
        foreach ($u in $urls) {
            $hostName = ([System.Uri]$u).Host
            $fails = 0; if ($script:DownloadCircuit.ContainsKey($hostName)) { $fails = [int]$script:DownloadCircuit[$hostName] }
            $pending += [ordered]@{ url=$u; host=$hostName; ms=$null; level=$(if ($fails -ge 2) { 'circuit' } else { 'pending' }); failures=$fails }
        }
        return [ordered]@{ ok=$true; proxy=(Get-ProxyInfoLight $Cfg); sources=$pending; download=$dl; vpn=@(Get-VpnAdapters -CachedOnly)
            proxyMode=[string]$Cfg.proxyMode; steamCmdPrefix=[string]$Cfg.steamCmdPrefix; gitHubPrefix=[string]$Cfg.gitHubPrefix; cached=$false; pending=$true }
    }
    $sources = @()
    foreach ($u in $urls) {
        $hostName = ([System.Uri]$u).Host
        $fails = 0; if ($script:DownloadCircuit.ContainsKey($hostName)) { $fails = [int]$script:DownloadCircuit[$hostName] }
        $ms = Measure-UrlSpeed $u
        $level = if ($fails -ge 2) { 'circuit' } elseif ($ms -eq [int]::MaxValue) { 'red' } elseif ($ms -lt 800) { 'green' } else { 'yellow' }
        $sources += [ordered]@{ url=$u; host=$hostName; ms=$(if($ms -eq [int]::MaxValue){$null}else{$ms}); level=$level; failures=$fails }
    }
    $state = [ordered]@{ ok=$true; proxy=(Get-ProxyInfo $Cfg); sources=$sources; download=$dl; vpn=@(Get-VpnAdapters)
        proxyMode=[string]$Cfg.proxyMode; steamCmdPrefix=[string]$Cfg.steamCmdPrefix; gitHubPrefix=[string]$Cfg.gitHubPrefix; cached=$false }
    $script:NetworkCache = $state; $script:NetworkCacheAt = Get-Date
    return $state
}
function Resolve-InstanceFile {
    param($Cfg, [string]$Id, [string]$Rel)
    if ([string]::IsNullOrWhiteSpace($Rel)) { throw '路径为空' }
    if ($Rel -match '^[a-zA-Z]:' -or $Rel.StartsWith('\\')) { throw '只允许实例目录内相对路径' }
    $base = Get-InstanceDir $Cfg $Id
    $full = [System.IO.Path]::GetFullPath((Join-Path $base $Rel))
    if (-not (Test-PathInsideRoot $full $base -AllowEqual)) { throw '路径穿越已拒绝:只能访问当前实例目录内' }
    return $full
}
function Get-FileList {
    param($Cfg, [string]$Id, [string]$Rel)
    $base = Get-InstanceDir $Cfg $Id
    $dir = $base
    if ($Rel) { $dir = Resolve-InstanceFile $Cfg $Id $Rel }
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { throw '目录不存在' }
    $items = @()
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Force | Sort-Object @{Expression={-not $_.PSIsContainer}}, Name)) {
        $relPath = $f.FullName.Substring($base.Length).TrimStart('\')
        $items += [ordered]@{ name=$f.Name; rel=$relPath; dir=[bool]$f.PSIsContainer; size=$(if($f.PSIsContainer){0}else{$f.Length}); editable=(-not $f.PSIsContainer -and $f.Extension -match '^\.(dat|json|txt|xml)$') }
    }
    return [ordered]@{ ok=$true; rel=$(if($Rel){$Rel}else{''}); items=$items }
}
function Get-RocketState {
    param($Cfg, [string]$Id)
    $u3ds = Get-U3dsPath $Cfg
    $extras = Join-Path (Join-Path $u3ds 'Extras') 'Rocket.Unturned'
    $module = Join-Path (Join-Path $u3ds 'Modules') 'Rocket.Unturned'
    $pluginDir = Join-Path (Join-Path (Get-InstanceDir $Cfg $Id) 'Rocket') 'Plugins'
    $plugins = @(); $configs = @()
    if (Test-Path -LiteralPath $pluginDir) {
        foreach ($f in @(Get-ChildItem -LiteralPath $pluginDir -File | Where-Object { $_.Name -match '\.dll(\.disabled)?$' })) {
            $plugins += [ordered]@{ name=$f.Name; enabled=(-not ($f.Name -match '\.disabled$')) }
        }
        foreach ($f in @(Get-ChildItem -LiteralPath $pluginDir -File | Where-Object { $_.Extension -match '^\.(xml|json|txt|dat)$' })) {
            $configs += [ordered]@{ name=$f.Name; rel=('Rocket\Plugins\' + $f.Name) }
        }
    }
    return [ordered]@{ ok=$true; extrasExists=(Test-Path -LiteralPath $extras); enabled=(Test-Path -LiteralPath $module); plugins=$plugins; configs=$configs }
}
function Get-GameplayPresets {
    return @(
        [ordered]@{ id='vanilla'; name='原版平衡'; summary='Normal / PvP / 掉落默认 / 僵尸默认'; mode='Normal'; pve=$false; loot=$null; zombie=$null },
        [ordered]@{ id='casual2x'; name='2倍休闲爽刷'; summary='Easy / PvE / 掉落拉满(现有键) / 僵尸减半'; mode='Easy'; pve=$true; loot=1.0; zombie=0.5 },
        [ordered]@{ id='hardcore'; name='硬核丧尸潮'; summary='Hard / PvP / 掉落降低 / 僵尸拉满'; mode='Hard'; pve=$false; loot=0.3; zombie=2.0 },
        [ordered]@{ id='creative'; name='建筑创造'; summary='Easy / PvE / Cheats 开 / 掉落拉满'; mode='Easy'; pve=$true; cheats=$true; loot=1.0; zombie=0.2 }
    )

}

function Invoke-WebApi {
    param($Context, [string]$Path)
    $cfg = Load-Config
    $inst = Get-CurrentInstance $cfg
    $method = $Context.Request.HttpMethod
    if ($method -eq 'GET' -and $Path -eq '/api/state') { Send-WebJson $Context 200 (Get-WebState $cfg); return }
    if ($method -eq 'GET' -and $Path -eq '/api/logs') {
        $log = Get-LatestLogFile $cfg; $lines = @()
        if ($log) { try { $lines = @(Get-Content -LiteralPath $log -Tail 300 -Encoding UTF8) } catch { } }
        $consoleLog = Get-ConsoleLogPath $inst.id
        if (Test-Path -LiteralPath $consoleLog) { try { $lines = @($lines) + @('[托管控制台]') + @(Get-Content -LiteralPath $consoleLog -Tail 100 -Encoding UTF8) } catch { } }
        Send-WebJson $Context 200 ([ordered]@{ ok = $true; lines = $lines }); return
    }
    if ($method -eq 'GET' -and $Path -eq '/api/joincard') {
        $cmds = (Read-Commands (Get-CommandsPath $cfg $inst.id)).Map
        $code = Find-ServerCode $cfg
        if (-not $inst.internet -and -not $code) { Send-WebJson $Context 409 ([ordered]@{ ok = $false; error = '暂未从日志解析到 Server Code,未生成入服卡片。等日志出现 Loading level: 100% 后重试。' }); return }
        $lines = @("Unturned 服务器: $($cmds['Name'])")
        if ($inst.internet) { $lines += '加入: 游戏服务器浏览器搜索上面名字' } else { $lines += "加入: 游戏 Connect 输入 Server Code: $code" }
        if ($cmds['Password']) { $lines += '有密码: 请向服主索取' }
        $vpn = @(Get-VpnAdapters)
        foreach ($v in $vpn) { $lines += ("虚拟局域网直连({0}): {1}:{2}" -f $v.kind, $v.ip, $inst.port) }
        Send-WebJson $Context 200 ([ordered]@{ ok = $true; text = ($lines -join "`r`n"); vpn = @(Get-VpnAdapters); port = [int]$inst.port; serverCode = $code }); return
    }
    if ($method -eq 'GET' -and $Path -eq '/api/config') {
        Ensure-InstanceConfig $cfg $inst
        $cmds = (Read-Commands (Get-CommandsPath $cfg $inst.id)).Map
        $safe = [ordered]@{}
        foreach ($k in @('Name', 'Map', 'MaxPlayers', 'Owner', 'Perspective', 'Port', 'Mode', 'Cycle')) { $safe[$k] = $cmds[$k] }
        $safe['PvE'] = ($cmds['PvE'] -eq '__FLAG__'); $safe['Cheats'] = ($cmds['Cheats'] -eq '__FLAG__')
        $gameplay = Get-GameplayValues $cfg $inst.id
        $note = '保存前校验并自动备份旧配置;密码/GSLT 不回显,留空不改。'
        if (-not $gameplay.path) { $note += ' 高级配置 Config.json/Config.txt 尚不存在,掉落/僵尸项已禁用,首次启动生成后可用。' }
        Send-WebJson $Context 200 ([ordered]@{ ok = $true; commands = $safe; gameplay = $gameplay; note = $note }); return
    }
    if ($method -eq 'GET' -and $Path -eq '/api/workshop') {
        Ensure-InstanceConfig $cfg $inst
        $ids = @(Read-WorkshopIds $cfg $inst.id); $notes = Read-WorkshopNotes $cfg $inst.id
        $items = @(); foreach ($id in $ids) { $items += [ordered]@{ id = [string]$id; note = [string]$notes[[string]$id] } }
        $codeObj = [ordered]@{ items = $items }
        $code = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes(($codeObj | ConvertTo-Json -Depth 5 -Compress)))
        Send-WebJson $Context 200 ([ordered]@{ ok = $true; items = $items; collectionCode = $code }); return
    }
    if ($method -eq 'GET' -and $Path -eq '/api/players') {
        # 只解析最后一次启动标记之后的连接/断开事件,历史日志/管理员行不算在线
        $online = @{}; $log = Get-LatestLogFile $cfg; $procNow = Get-ServerProcess $cfg $inst.id
        if ($log) {
            try {
                $allLines = @(Get-Content -LiteralPath $log -Tail 20000 -Encoding UTF8)
                $startIdx = -1
                for ($i = 0; $i -lt $allLines.Count; $i++) {
                    if ($allLines[$i] -match '(?i)dedicated server|starting server|loading level:\s*0%|server code[:\s]') { $startIdx = $i }
                }
                $lines = @()
                if ($startIdx -ge 0) { $lines = @($allLines[$startIdx..($allLines.Count - 1)]) }
                elseif ($null -ne $procNow) {
                    foreach ($line in $allLines) {
                        if ($line -match '(\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}:\d{2})') {
                            try { if ([datetime]::Parse($Matches[1]) -ge $procNow.StartTime.AddSeconds(-30)) { $lines += $line } } catch { }
                        }
                    }
                }
                foreach ($line in $lines) {
                    $isDisconnect = ($line -match '(?i)disconnect|disconnected|left the|quit|kicked|banned')
                    $isConnect = ($line -match '(?i)connect|connected|joined|joining')
                    if (-not $isDisconnect -and -not $isConnect) { continue }
                    foreach ($m in [regex]::Matches($line, '7656\d{13}')) {
                        if ($isDisconnect) { $online.Remove($m.Value) }
                        else {
                            $name = ($line -replace '7656\d{13}', '' -replace '[^A-Za-z0-9 _\-\u4e00-\u9fa5]', ' ').Trim()
                            if ($name.Length -gt 40) { $name = $name.Substring(0, 40) }
                            $since = $null
                            if ($line -match '(\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}:\d{2})') { try { $since = [datetime]::Parse($Matches[1]) } catch { } }
                            $online[$m.Value] = @{ name = $name; since = $since }
                        }
                    }
                }
            } catch { }
        }
        $onlineList = @()
        foreach ($k in $online.Keys) {
            $mins = $null
            if ($online[$k].since) { $mins = [math]::Max(0, [math]::Round(((Get-Date) - $online[$k].since).TotalMinutes, 0)) }
            $onlineList += [ordered]@{ id = $k; name = $online[$k].name; onlineMinutes = $mins }
        }
        $serverDir = Join-Path (Get-InstanceDir $cfg $inst.id) 'Server'
        Send-WebJson $Context 200 ([ordered]@{
            ok = $true; online = $onlineList
            admins = @(Get-ListIds (Join-Path $serverDir 'Adminlist.dat'))
            whitelist = @(Get-ListIds (Join-Path $serverDir 'Whitelist.dat'))
            bans = @(Get-ListIds (Join-Path $serverDir 'Blacklist.dat'))
        }); return
    }
    if ($method -eq 'GET' -and $Path -eq '/api/metrics') {
        $proc = Get-ServerProcess $cfg $inst.id -Light
        $cpu = 0; $mem = 0; $uptime = 0
        if ($null -ne $proc) {
            $mem = [math]::Round($proc.WorkingSet64 / 1MB, 0)
            $uptime = [math]::Round(((Get-Date) - $proc.StartTime).TotalMinutes, 0)
            $nowMs = $proc.TotalProcessorTime.TotalMilliseconds; $now = Get-Date
            if ($script:WebCpuLast -and $script:WebCpuLast.Pid -eq $proc.Id) {
                $elapsed = ($now - $script:WebCpuLast.At).TotalMilliseconds
                if ($elapsed -gt 0) { $cpu = [math]::Round((($nowMs - $script:WebCpuLast.Ms) / $elapsed / $env:NUMBER_OF_PROCESSORS) * 100, 1) }
            }
            $script:WebCpuLast = @{ Pid = $proc.Id; Ms = $nowMs; At = $now }
        }
        $diskFree = 0
        try { $di = New-Object System.IO.DriveInfo ([System.IO.Path]::GetPathRoot($script:Root)); $diskFree = [math]::Round($di.AvailableFreeSpace / 1GB, 1) } catch { }
        $diag = @()
        $portFree = $false; if ($null -eq $proc) { $portFree = (Test-UdpPortFreeFast ([int]$inst.port)) -and (Test-UdpPortFreeFast ([int]$inst.port + 1)) }
        $diag += [ordered]@{ name = '端口'; ok = [bool]($portFree -or ($null -ne $proc)); detail = $(if ($null -ne $proc) { "UDP $($inst.port)/$([int]$inst.port + 1) 由运行中服务器占用" } elseif ($portFree) { "UDP $($inst.port)/$([int]$inst.port + 1) 空闲" } else { "UDP $($inst.port)/$([int]$inst.port + 1) 被其他程序占用" }) }
        $fw = Get-FirewallStateCached ([int]$inst.port)
        $fwOk = [bool]$fw.Ok; $fwDetail = [string]$fw.Detail
        $diag += [ordered]@{ name = '防火墙'; ok = $fwOk; detail = $fwDetail }
        $steamExe = Join-Path (Get-SteamCmdDir) 'steamcmd.exe'
        $steamOk = (Test-Path -LiteralPath $steamExe)
        $diag += [ordered]@{ name = 'SteamCMD'; ok = [bool]$steamOk; detail = $(if ($steamOk) { 'steamcmd.exe 已存在(运行时仍验 Valve 签名)' } else { '尚未下载,一键开服会自动下载' }) }
        $u3dsOk = Test-Path -LiteralPath (Join-Path (Get-U3dsPath $cfg) 'ServerHelper.bat')
        $diag += [ordered]@{ name = '服务器文件'; ok = [bool]$u3dsOk; detail = $(if ($u3dsOk) { 'ServerHelper.bat 存在' } else { '未下载,一键开服会自动下载' }) }
        Send-WebJson $Context 200 ([ordered]@{ ok = $true; running = ($null -ne $proc); cpu = $cpu; memMB = $mem; diskFreeGB = $diskFree; uptimeMin = $uptime; diag = $diag }); return
    }
    if ($method -eq 'GET' -and $Path -eq '/api/backups') {
        $items = @()
        foreach ($f in @(Get-InstanceBackups $inst.id)) {
            $items += [ordered]@{ name = $f.Name; time = $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'); sizeMB = [math]::Round($f.Length / 1MB, 2) }
        }
        Send-WebJson $Context 200 ([ordered]@{ ok = $true; items = $items }); return
    }

    if ($method -eq 'GET' -and $Path -eq '/api/network') { Send-WebJson $Context 200 (Get-NetworkState $cfg); return }
    if ($method -eq 'GET' -and $Path -eq '/api/files') {
        $rel = [string]$Context.Request.QueryString['rel']
        Send-WebJson $Context 200 (Get-FileList $cfg $inst.id $rel); return
    }
    if ($method -eq 'GET' -and $Path -eq '/api/file') {
        $rel = [string]$Context.Request.QueryString['rel']
        $full = Resolve-InstanceFile $cfg $inst.id $rel
        if ($full -notmatch '\.(dat|json|txt|xml)$') { throw '只允许编辑 .dat/.json/.txt/.xml' }
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw '文件不存在' }
        if ((Get-Item -LiteralPath $full).Length -gt 1MB) { throw '文件超过 1MB,拒绝在线编辑' }
        Send-WebJson $Context 200 ([ordered]@{ ok=$true; rel=$rel; content=(Get-Content -LiteralPath $full -Raw -Encoding UTF8) }); return
    }
    if ($method -eq 'GET' -and $Path -eq '/api/rocket') { Send-WebJson $Context 200 (Get-RocketState $cfg $inst.id); return }
    if ($method -eq 'GET' -and $Path -eq '/api/presets') { Send-WebJson $Context 200 ([ordered]@{ ok=$true; items=@(Get-GameplayPresets) }); return }
    if ($method -ne 'POST') { Send-WebJson $Context 405 ([ordered]@{ ok = $false; error = '写操作必须用 POST' }); return }
    $body = Read-WebBody $Context
    if ($Path -eq '/api/action') {
        $action = [string]$body.action
        switch ($action) {
            'switch' {
                $target = Get-Instance $cfg ([string]$body.instanceId)
                if ($null -eq $target) { throw '实例不存在' }
                $cfg.currentInstance = $target.id; Save-Config $cfg
                Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "已切换到实例 $($target.id)" }); return
            }
            'oneclick' { $log = Start-WebBackgroundAction 'OneClick' $inst.id; Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "一键开服已在后台启动,日志: $log" }); return }
            'start' { $log = Start-WebBackgroundAction 'Start' $inst.id; Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "启动已在后台执行,日志: $log" }); return }
            'stop' { $log = Start-WebBackgroundAction 'Stop' $inst.id; Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "安全停服等待已启动:请到服务器窗口输入 save 再 shutdown,工具会等待确认。日志: $log" }); return }
            'restart' { $log = Start-WebBackgroundAction 'Restart' $inst.id; Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "重启已在后台执行:停服阶段请到服务器窗口输入 save 再 shutdown。日志: $log" }); return }
            'backup' { $log = Start-WebBackgroundAction 'Backup' $inst.id; Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "备份已在后台执行,稍后刷新列表。日志: $log" }); return }
            'restore' { $msg = Invoke-WebRestore $cfg ([string]$body.name); Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = $msg }); return }
            'command' {
                $cmd = ([string]$body.command).Trim()
                if (-not $cmd -or $cmd.Length -gt 200 -or $cmd -match '[\r\n]') { throw '指令不合法' }
                [void](Send-ManagedCommand $inst.id $cmd)
                Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "指令已发送到服务器控制台: $cmd" }); return
            }
            'schedule' {
                $time = [string]$body.time
                if ($time -notmatch '^([01]\d|2[0-3]):[0-5]\d$') { throw '时间格式应为 HH:mm' }
                $taskName = 'UnturnedServerPilot-Backup-' + $inst.id
                $scriptPath = Join-Path $script:Root 'pilot.ps1'
                $tr = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`" -Action Backup -InstanceId `"$($inst.id)`" -NonInteractive"
                & schtasks /Create /TN $taskName /TR $tr.Replace('"', '\"') /SC DAILY /ST $time /F | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "schtasks 退出码 $LASTEXITCODE" }
                Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "已创建每天 $time 定时备份(实例 $($inst.id))" }); return
            }
            'scheduleDelete' {
                & schtasks /Delete /TN ('UnturnedServerPilot-Backup-' + $inst.id) /F | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "删除定时备份未成功或任务不存在(schtasks 退出码 $LASTEXITCODE)" }
                Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = '已删除定时备份' }); return
            }
            'crashToggle' {
                $cfg.autoRestartOnCrash = [bool]$body.enabled; Save-Config $cfg
                Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "崩溃自动拉起已设置为 $($cfg.autoRestartOnCrash)(下次启动服务器时附带监控)" }); return
            }
            'launchMode' {
                $mode = [string]$body.mode
                if (@('Managed', 'Compat') -notcontains $mode) { throw 'launchMode 只能是 Managed/Compat' }
                $cfg.launchMode = $mode; Save-Config $cfg
                Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "启动模式已设为 $mode(下次启动生效;Managed 托管直启可真发指令,Compat 用 ServerHelper.bat)" }); return
            }
            'announceSave' {
                $mins = [int]$body.minutes
                if ($mins -lt 1 -or $mins -gt 1440) { throw '公告间隔需为 1-1440 分钟' }
                $text = ([string]$body.text).Trim()
                if (-not $text -or $text.Length -gt 120 -or $text -match '[\r\n]') { throw '公告文本不合法(单行<=120字)' }
                $cfg.schedule.announceEnabled = [bool]$body.enabled; $cfg.schedule.announceMinutes = $mins; $cfg.schedule.announceText = $text; Save-Config $cfg
                $taskName = 'UnturnedServerPilot-Announce-' + $inst.id
                if ($body.enabled) {
                    $scriptPath = Join-Path $script:Root 'pilot.ps1'
                    $tr = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`" -Action Announce -InstanceId `"$($inst.id)`" -NonInteractive"
                    & schtasks /Create /TN $taskName /TR $tr.Replace('"', '\"') /SC MINUTE /MO $mins /F | Out-Null
                    if ($LASTEXITCODE -ne 0) { throw "schtasks 退出码 $LASTEXITCODE" }
                } else { & schtasks /Delete /TN $taskName /F 2>$null | Out-Null }
                Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "定时公告已保存(enabled=$($cfg.schedule.announceEnabled),每 $mins 分钟,托管模式下真发 say)" }); return
            }
            'restartSchedule' {
                $time = [string]$body.time
                if ($time -notmatch '^([01]\d|2[0-3]):[0-5]\d$') { throw '时间格式应为 HH:mm' }
                $cfg.schedule.restartEnabled = [bool]$body.enabled; $cfg.schedule.restartTime = $time; Save-Config $cfg
                $taskName = 'UnturnedServerPilot-Restart-' + $inst.id
                if ($body.enabled) {
                    # 任务在重启时刻前 5 分钟触发 CountdownRestart(5/1 分钟 say -> save -> shutdown -> 拉起)
                    $trigger = ([datetime]::ParseExact($time, 'HH:mm', $null)).AddMinutes(-5).ToString('HH:mm')
                    $scriptPath = Join-Path $script:Root 'pilot.ps1'
                    $tr = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`" -Action CountdownRestart -InstanceId `"$($inst.id)`" -NonInteractive"
                    & schtasks /Create /TN $taskName /TR $tr.Replace('"', '\"') /SC DAILY /ST $trigger /F | Out-Null
                    if ($LASTEXITCODE -ne 0) { throw "schtasks 退出码 $LASTEXITCODE" }
                    Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "定时维护重启已设为每天 $time(提前5分钟开始倒计时广播,托管模式生效)" }); return
                } else {
                    & schtasks /Delete /TN $taskName /F 2>$null | Out-Null
                    Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = '定时维护重启已关闭' }); return
                }
            }
            default { throw "未知 action: $action" }
        }
    }
    if ($Path -eq '/api/config') {
        if ([string]$body.name -and ([string]$body.name).Length -gt 64) { throw '服务器名太长(<=64)' }
        if ([string]$body.map -notmatch '^[A-Za-z0-9 _-]{1,64}$') { throw '地图名不合法' }
        if ([int]$body.maxPlayers -lt 1 -or [int]$body.maxPlayers -gt 100) { throw '人数需为 1-100' }
        if (@('Easy', 'Normal', 'Hard') -notcontains [string]$body.mode) { throw '难度不合法' }
        if ([int]$body.port -lt 1024 -or [int]$body.port -gt 65534) { throw '端口需为 1024-65534' }
        if (@('First', 'Third', 'Both', 'Vehicle') -notcontains [string]$body.perspective) { throw '视角不合法' }
        if ([string]$body.password -and [string]$body.password -ne 'none' -and [string]$body.password -match '\s') { throw '密码不能含空格' }
        if ([string]$body.gslt -and [string]$body.gslt -ne 'none' -and [string]$body.gslt -notmatch '^[A-Fa-f0-9]{16,64}$') { throw 'GSLT 格式不像十六进制令牌,已拒绝写入' }
        if ([string]$body.owner -and [string]$body.owner -notmatch '^\d{17}$') { throw 'Owner 必须是 17 位 Steam64ID' }
        if ([int]$body.cycle -lt 60 -or [int]$body.cycle -gt 86400) { throw '昼夜周期需为 60-86400 秒' }
        if ($null -ne $body.loot -and ([double]$body.loot -lt 0 -or [double]$body.loot -gt 1)) { throw '掉落倍率需为 0-1' }
        if ($null -ne $body.zombie -and ([double]$body.zombie -lt 0 -or [double]$body.zombie -gt 10)) { throw '僵尸参数需为 0-10' }
        # 先写高级配置(失败则整体中止),再写 Commands.dat(自带备份)
        Save-GameplayValues $cfg $inst.id $body.loot $body.zombie
        $values = @{
            Name = [string]$body.name; Map = [string]$body.map; MaxPlayers = [string][int]$body.maxPlayers
            Mode = [string]$body.mode; Port = [string][int]$body.port; Perspective = [string]$body.perspective
            PvE = $(if ($body.pve) { '__FLAG__' } else { '' }); Cheats = $(if ($body.cheats) { '__FLAG__' } else { '' })
            Cycle = [string][int]$body.cycle
        }
        if ([string]$body.owner) { $values['Owner'] = [string]$body.owner }
        if ([string]$body.password -eq 'none') { $values['Password'] = '' } elseif ([string]$body.password) { $values['Password'] = [string]$body.password }
        if ([string]$body.gslt -eq 'none') { $values['GSLT'] = '' } elseif ([string]$body.gslt) { $values['GSLT'] = [string]$body.gslt }
        $inst.port = [int]$body.port
        $inst | Add-Member -NotePropertyName difficultyNote -NotePropertyValue ([string]$body.mode) -Force
        Save-Config $cfg
        Write-Commands $cfg $inst.id $values
        Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = '配置已保存(旧配置已自动备份),重启服务器后完全生效' }); return
    }
    if ($Path -eq '/api/workshop') {
        Ensure-InstanceConfig $cfg $inst
        $ids = @(Read-WorkshopIds $cfg $inst.id); $notes = Read-WorkshopNotes $cfg $inst.id
        $op = [string]$body.op
        if ($op -eq 'add') {
            $found = @()
            foreach ($m in [regex]::Matches([string]$body.text, '(?:[?&]id=)?(\d{1,19})(?!\d)')) { $found += $m.Groups[1].Value }
            if ($found.Count -eq 0) { throw '没识别出 Workshop ID' }
            foreach ($id in $found) { if ($ids -notcontains $id) { $ids += $id } }
            Write-WorkshopIds $cfg $inst.id $ids
            Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "已写入 WorkshopDownloadConfig.json,共 $($ids.Count) 个模组,重启后下载" }); return
        }
        if ($op -eq 'remove') {
            $ids = @($ids | Where-Object { $_ -ne [string]$body.id }); $notes.Remove([string]$body.id)
            Write-WorkshopIds $cfg $inst.id $ids; Save-WorkshopNotes $cfg $inst.id $notes
            Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = '已删除模组 ID' }); return
        }
        if ($op -eq 'note') { $notes[[string]$body.id] = [string]$body.note; Save-WorkshopNotes $cfg $inst.id $notes; Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = '备注已保存' }); return }
        if ($op -eq 'import') {
            try { $obj = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String([string]$body.code)) | ConvertFrom-Json }
            catch { throw '合集码解析失败' }
            foreach ($item in @($obj.items)) {
                $id = [string]$item.id
                if ($id -notmatch '^\d{1,19}$') { throw "合集码含不合法 ID: $id" }
                if ($ids -notcontains $id) { $ids += $id }
                if ($item.note) { $notes[$id] = [string]$item.note }
            }
            Write-WorkshopIds $cfg $inst.id $ids; Save-WorkshopNotes $cfg $inst.id $notes
            Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "合集导入完成,共 $($ids.Count) 个模组" }); return
        }
        throw "未知 workshop op: $op"
    }
    if ($Path -eq '/api/players') {
        $steamId = [string]$body.id
        if ($steamId -notmatch '^\d{17}$') { throw 'Steam64ID 必须是 17 位数字' }
        $serverDir = Join-Path (Get-InstanceDir $cfg $inst.id) 'Server'
        $op = [string]$body.op
        if ($op -eq 'admin') { $msg = Edit-IdListFile (Join-Path $serverDir 'Adminlist.dat') $steamId $true; Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "管理员 $msg" }); return }
        if ($op -eq 'unadmin') { $msg = Edit-IdListFile (Join-Path $serverDir 'Adminlist.dat') $steamId $false; Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "取消管理员 $msg" }); return }
        if ($op -eq 'whitelist') {
            $msg = Edit-IdListFile (Join-Path $serverDir 'Whitelist.dat') $steamId $true
            Write-Commands $cfg $inst.id @{ Whitelisted = '__FLAG__' }
            Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "白名单 $msg;已写入 Whitelisted 开关" }); return
        }
        if ($op -eq 'unwhitelist') { $msg = Edit-IdListFile (Join-Path $serverDir 'Whitelist.dat') $steamId $false; Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "移出白名单 $msg" }); return }
        if ($op -eq 'unban') { $msg = Edit-IdListFile (Join-Path $serverDir 'Blacklist.dat') $steamId $false; Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "解封 $msg" }); return }
        if ($op -eq 'kick' -or $op -eq 'ban') {
            $reason = ([string]$body.reason) -replace '[\r\n/]', ' '
            $cmd = if ($op -eq 'kick') { "kick $steamId/$reason" } else { "ban $steamId/$reason" }
            [void](Send-ManagedCommand $inst.id $cmd)
            if ($op -eq 'ban') { [void](Edit-IdListFile (Join-Path $serverDir 'Blacklist.dat') $steamId $true) }
            Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "已发送: $cmd" }); return
        }
        throw "未知 players op: $op"
    }
    if ($Path -eq '/api/instances') {
        $op = [string]$body.op; $newId = [string]$body.id
        if (-not (Test-ValidServerId $newId)) { throw '实例 id 不合法(字母/数字/-/_ ,1-32位)' }
        if ($null -ne (Get-Instance $cfg $newId)) { throw '该实例已存在' }
        $port = Get-FreePortPair $cfg
        if ($op -eq 'clone') {
            $srcId = [string]$body.sourceId; if (-not $srcId) { $srcId = $inst.id }
            $src = Get-Instance $cfg $srcId; if ($null -eq $src) { throw '源实例不存在' }
            if ($null -ne (Get-ServerProcess $cfg $srcId)) { throw '源实例运行中,请停服后克隆以免存档不一致' }
            $srcDir = Get-InstanceDir $cfg $srcId; $dstDir = Get-InstanceDir $cfg $newId
            $serversDir = Join-Path (Get-U3dsPath $cfg) 'Servers'
            if (-not (Test-PathInsideRoot $srcDir $serversDir) -or -not (Test-PathInsideRoot $dstDir $serversDir)) { throw '实例路径安全检查未通过' }
            if (Test-Path -LiteralPath $srcDir) { Copy-Item -LiteralPath $srcDir -Destination $dstDir -Recurse -Force }
            $newInst = [pscustomobject]@{ id = $newId; port = $port; internet = [bool]$src.internet; difficultyNote = [string]$src.difficultyNote }
            $cfg.instances = @($cfg.instances) + $newInst; Save-Config $cfg
            Ensure-InstanceConfig $cfg $newInst
            # 克隆不带敏感信息:清密码/GSLT,端口避冲突
            Write-Commands $cfg $newId @{ Port = [string]$port; Password = ''; GSLT = '' }
            Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "已克隆为 $newId,端口 $port/$($port + 1)(已清除克隆的密码/GSLT)" }); return
        }
        if ($op -eq 'create' -or $op -eq 'template') {
            $tpl = [string]$body.template; if ($op -eq 'create' -and -not $tpl) { $tpl = 'pve' }
            $presets = @{
                pve = @{ Name = 'Friends PvE Server'; Mode = 'Normal'; MaxPlayers = '24'; PvE = '__FLAG__'; Cheats = '' }
                mod = @{ Name = 'Mod Test Server'; Mode = 'Easy'; MaxPlayers = '12'; PvE = '__FLAG__'; Cheats = '__FLAG__' }
                pvp = @{ Name = 'Hardcore PvP Server'; Mode = 'Hard'; MaxPlayers = '48'; PvE = ''; Cheats = '' }
            }
            if (-not $presets.ContainsKey($tpl)) { throw '模板只能是 pve/mod/pvp' }
            $newInst = [pscustomobject]@{ id = $newId; port = $port; internet = $false; difficultyNote = $presets[$tpl].Mode }
            $cfg.instances = @($cfg.instances) + $newInst; Save-Config $cfg
            Ensure-InstanceConfig $cfg $newInst
            $vals = $presets[$tpl].Clone(); $vals['Port'] = [string]$port; $vals['Map'] = 'PEI'; $vals['Perspective'] = 'Both'
            Write-Commands $cfg $newId $vals
            Send-WebJson $Context 200 ([ordered]@{ ok = $true; message = "实例 $newId 已创建(模板 $tpl),端口 $port/$($port + 1)" }); return
        }
        throw "未知 instances op: $op"
    }

    if ($Path -eq '/api/network/bench') {
        Send-WebJson $Context 200 (Get-NetworkState $cfg -Refresh); return
    }
    if ($Path -eq '/api/network') {
        $mode = [string]$body.proxyMode
        if (@('Auto','Direct','Proxy') -notcontains $mode) { throw 'proxyMode 只能 Auto/Direct/Proxy' }
        foreach ($pair in @(@('steamCmdPrefix',[string]$body.steamCmdPrefix),@('gitHubPrefix',[string]$body.gitHubPrefix))) {
            if ($pair[1] -and -not (Test-MirrorUrl $pair[1])) { throw "$($pair[0]) 必须是合法 https 前缀或留空" }
        }
        $cfg.proxyMode = $mode; $cfg.steamCmdPrefix = [string]$body.steamCmdPrefix; $cfg.gitHubPrefix = [string]$body.gitHubPrefix
        if ($cfg.steamCmdPrefix -or $cfg.gitHubPrefix) { $cfg.allowMirrors = $true; if ($cfg.downloadSource -eq 'Official') { $cfg.downloadSource = 'Auto' } }
        Save-Config $cfg
        Send-WebJson $Context 200 ([ordered]@{ ok=$true; message='网络设置已保存到 pilot.json' }); return
    }
    if ($Path -eq '/api/file') {
        $rel = [string]$body.rel; $content = [string]$body.content
        if ($content.Length -gt 1MB) { throw '内容超过 1MB' }
        $full = Resolve-InstanceFile $cfg $inst.id $rel
        if ($full -notmatch '\.(dat|json|txt|xml)$') { throw '只允许编辑 .dat/.json/.txt/.xml' }
        if ($full -match '\.json$') { [void]($content | ConvertFrom-Json) }
        if ($full -match '\.xml$') { [void][xml]$content }
        $dir = Split-Path -Parent $full
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        if (Test-Path -LiteralPath $full) { Copy-Item -LiteralPath $full -Destination ($full + '.bak-' + (Get-Date -Format 'yyyyMMddHHmmss')) -Force }
        [System.IO.File]::WriteAllText($full, $content, (New-Object System.Text.UTF8Encoding($false)))
        Send-WebJson $Context 200 ([ordered]@{ ok=$true; message="已保存 $rel(旧版已备份)" }); return
    }
    if ($Path -eq '/api/rocket') {
        $op = [string]$body.op; $u3ds = Get-U3dsPath $cfg
        if ($null -ne (Get-AnyServerProcess $cfg)) { throw '服务器运行中,请先停服再操作 Rocket/插件' }
        if ($op -eq 'enable') {
            $src = Join-Path (Join-Path $u3ds 'Extras') 'Rocket.Unturned'
            if (-not (Test-Path -LiteralPath $src)) { throw '未找到 U3DS/Extras/Rocket.Unturned,请先更新服务器文件' }
            $modulesDir = Join-Path $u3ds 'Modules'
            if (-not (Test-Path -LiteralPath $modulesDir)) { New-Item -ItemType Directory -Path $modulesDir -Force | Out-Null }
            Copy-Item -LiteralPath $src -Destination $modulesDir -Recurse -Force
            Send-WebJson $Context 200 ([ordered]@{ ok=$true; message='RocketMod 已启用,重启生效' }); return
        }
        if ($op -eq 'togglePlugin') {
            $name = [string]$body.name
            if ($name -match '[\\/]' -or $name -notmatch '\.dll(\.disabled)?$') { throw '插件文件名不合法' }
            $pluginDir = Join-Path (Join-Path (Get-InstanceDir $cfg $inst.id) 'Rocket') 'Plugins'
            $full = Join-Path $pluginDir $name
            if (-not (Test-PathInsideRoot $full $pluginDir)) { throw '路径穿越已拒绝' }
            if (-not (Test-Path -LiteralPath $full)) { throw '插件不存在' }
            $newName = if ($name -match '\.disabled$') { $name -replace '\.disabled$','' } else { $name + '.disabled' }
            Rename-Item -LiteralPath $full -NewName $newName
            Send-WebJson $Context 200 ([ordered]@{ ok=$true; message="插件已切换为 $newName,重启生效" }); return
        }
        throw '未知 Rocket 操作'
    }
    if ($Path -eq '/api/presets') {
        $preset = @(Get-GameplayPresets | Where-Object { $_.id -eq [string]$body.id }) | Select-Object -First 1
        if (-not $preset) { throw '预设不存在' }
        $values = @{}
        if ($preset.mode) { $values['Mode'] = $preset.mode }
        if ($preset.pve) { $values['PvE'] = '__FLAG__' } else { $values['PvE'] = '__REMOVE__' }
        if ($preset.cheats) { $values['Cheats'] = '__FLAG__' } else { $values['Cheats'] = '__REMOVE__' }
        Write-Commands $cfg $inst.id $values
        $note = ''
        try { Save-GameplayValues $cfg $inst.id $preset.loot $preset.zombie } catch { $note = ' 高级掉落/僵尸键未写入:' + $_.Exception.Message }
        Send-WebJson $Context 200 ([ordered]@{ ok=$true; message=("已应用预设「{0}」:{1}。{2}" -f $preset.name,$preset.summary,$note) }); return
    }
    if ($Path -eq '/api/workshop-retry') {
        $log = Start-WebBackgroundAction 'WorkshopRetry' $inst.id
        Send-WebJson $Context 200 ([ordered]@{ ok=$true; message="Workshop 失败模组重试已在后台启动,日志: $log" }); return
    }

    Send-WebJson $Context 404 ([ordered]@{ ok = $false; error = '未知 API 路径' })
}
function Invoke-WebUI {
    param($Cfg)
    $indexPath = Join-Path (Join-Path $script:Root 'web') 'index.html'
    if (-not (Test-Path -LiteralPath $indexPath)) { Show-PilotError 'USP999' "未找到 web\index.html,请确认文件完整"; return $false }
    $token = New-WebToken
    $listener = $null; $port = 0
    for ($attempt = 0; $attempt -lt 10 -and $null -eq $listener; $attempt++) {
        $tcp = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
        try {
            $tcp.Start(); $port = $tcp.LocalEndpoint.Port; $tcp.Stop()
            $candidate = New-Object System.Net.HttpListener
            $candidate.Prefixes.Add("http://127.0.0.1:$port/")
            $candidate.Start(); $listener = $candidate
        } catch { try { $tcp.Stop() } catch { } }
    }
    if ($null -eq $listener) { Show-PilotError 'USP999' '本地 Web 控制台启动失败:无法绑定 127.0.0.1 随机端口'; return $false }
    $url = "http://127.0.0.1:$port/?token=$token"
    Write-Title 'UnturnedServerPilot Web 指挥台'
    Write-Host "已启动(仅本机 127.0.0.1,带一次性 Token): $url" -ForegroundColor Green
    Write-Host '关闭此窗口即停止 Web 控制台(不影响游戏服务器)。不要把带 Token 的链接发给别人。' -ForegroundColor Yellow
    Write-PilotLog "WebUI started on 127.0.0.1:$port"
    try { Start-Process $url | Out-Null } catch { Write-Warn2 '自动打开浏览器失败,请手动复制上面链接到浏览器' }
    try {
        while ($listener.IsListening) {
            $context = $listener.GetContext()
            try {
                $req = $context.Request
                $given = $req.Headers['X-Pilot-Token']
                if (-not $given) { $given = $req.QueryString['token'] }
                if ($given -ne $token) { Send-WebJson $context 401 ([ordered]@{ ok = $false; error = 'Token 不正确或已失效,请从工具重新打开 Web 指挥台' }); continue }
                $path = $req.Url.AbsolutePath
                if ($path -eq '/' -or $path -eq '/index.html') {
                    if ($req.HttpMethod -ne 'GET') { Send-WebJson $context 405 ([ordered]@{ ok = $false; error = '只支持 GET' }); continue }
                    $buf = [System.IO.File]::ReadAllBytes($indexPath)
                    $context.Response.ContentType = 'text/html; charset=utf-8'
                    $context.Response.ContentLength64 = $buf.Length
                    $context.Response.OutputStream.Write($buf, 0, $buf.Length)
                    $context.Response.OutputStream.Close()
                    continue
                }
                if ($path.StartsWith('/api/')) { Invoke-WebApi $context $path; continue }
                Send-WebJson $context 404 ([ordered]@{ ok = $false; error = '未知路径' })
            } catch {
                try { Send-WebJson $context 500 ([ordered]@{ ok = $false; error = $_.Exception.Message }) } catch { }
            }
        }
    } finally {
        try { $listener.Stop() } catch { }
        try { $listener.Close() } catch { }
    }
    return $true
}

# ---------------- 入口(顶层统一中文报错,失败 exit 1,bat/GUI/计划任务可感知,S4) ----------------
$script:ExitCode = 0
try {
    if (-not (Test-Path -LiteralPath $script:LogDir)) { New-Item -ItemType Directory -Path $script:LogDir -Force | Out-Null }
    $cfg = Load-Config
    if ($InstanceId) {
        if (-not (Test-ValidServerId $InstanceId)) {
            Show-PilotError 'USP008' "InstanceId 不合法(只允许字母/数字/-/_): $InstanceId"
            $script:ExitCode = 1
        } elseif ($null -eq (Get-Instance $cfg $InstanceId)) {
            Show-PilotError 'USP008' "实例不存在: $InstanceId"
            $script:ExitCode = 1
        } else {
            # 只在本次进程内切换实例(定时备份/监控),不改写 pilot.json 的 currentInstance
            $cfg.currentInstance = $InstanceId
        }
    }
    if ($script:ExitCode -eq 0) {
        $actionResult = $null
        switch ($Action) {
            'OneClick' { $actionResult = Invoke-OneClick $cfg }
            'Menu' { $actionResult = Invoke-MainMenu $cfg }
            'Start' { $actionResult = Start-Server $cfg; if ($actionResult) { Start-CrashMonitor $cfg } }
            'Stop' { $actionResult = Stop-Server $cfg }
            'Restart' { $actionResult = Restart-Server $cfg; if ($actionResult) { Start-CrashMonitor $cfg } }
            'Backup' { $actionResult = Invoke-Backup $cfg '计划任务/命令行' }
            'Monitor' { $actionResult = Invoke-MonitorLoop $cfg }
            'Precheck' { $actionResult = Invoke-Precheck $cfg }
            'CopyJoinInfo' { $actionResult = Copy-JoinInfo $cfg }
            'WebUI' { $actionResult = Invoke-WebUI $cfg }
            'ManagedHost' { $actionResult = Invoke-ManagedHost $cfg }
            'WorkshopRetry' { $cur = Get-CurrentInstance $cfg; $actionResult = Invoke-WorkshopDownloadRetry $cfg @(Read-WorkshopIds $cfg $cur.id) }
            'Announce' {
                $cur = Get-CurrentInstance $cfg
                if ($cfg.schedule.announceEnabled) { [void](Send-ManagedCommand $cur.id ('say ' + $cfg.schedule.announceText)); $actionResult = $true }
                else { $actionResult = $true }
            }
            'CountdownRestart' {
                $cur = Get-CurrentInstance $cfg
                if (-not $cfg.schedule.restartEnabled) { $actionResult = $true }
                else {
                    [void](Send-ManagedCommand $cur.id 'say 服务器将在 5 分钟后维护重启,请尽快找安全位置')
                    Start-Sleep -Seconds 240
                    [void](Send-ManagedCommand $cur.id 'say 服务器将在 1 分钟后维护重启')
                    Start-Sleep -Seconds 60
                    $actionResult = Restart-Server $cfg
                    if ($actionResult) { Start-CrashMonitor $cfg }
                }
            }
            default {
                Show-PilotError 'USP008' "未知 Action: $Action(可用 OneClick/Menu/Start/Stop/Backup/Monitor/Precheck/CopyJoinInfo/WebUI/ManagedHost/Announce/CountdownRestart)"
                $actionResult = $false
            }
        }
        if (-not $actionResult) { $script:ExitCode = 1 }
    }
} catch {
    Show-PilotError 'USP999' $_.Exception.Message
    if (-not $script:NonInteractive) { Write-Host '窗口不会自动关闭,请看完上面的解决办法;日志在 logs 文件夹。' -ForegroundColor Yellow }
    $script:ExitCode = 1
}
exit $script:ExitCode
