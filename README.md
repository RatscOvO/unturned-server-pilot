# UnturnedServerPilot

**双击一个文件，一键下载 + 启动你的 Unturned 服务器——朋友联机零端口转发，国内网络也能下。**

面向中文 Windows 玩家的 Unturned 专用服务器（U3DS）开服工具：零依赖（Windows 10/11 自带 PowerShell 5.1），不用装 Python/Node，不用背 SteamCMD 命令，不用手动改一堆配置文件。所有失败都有中文提示：哪一步失败、可能原因、怎么解决、日志在哪。

## 三步上手

1. 下载 Release ZIP，解压到任意目录（建议纯英文路径如 `D:\UnturnedServerPilot`；中文/空格路径也能用，工具只警告不拒绝）。
2. 双击 **`一键开服.bat`**：自动预检 → 下载 SteamCMD → 从 Steam 官方 CDN 下载服务器文件 → 生成默认配置 → 启动。
3. 把服务器控制台显示的 **Server Code** 发给朋友，朋友在游戏里用 Connect 输入即可加入（LAN + Server Code，零端口转发）。

改服务器名/地图/密码/模组：双击 **`管理面板.bat`**，或打开 **Web 指挥台**（管理面板菜单 21，或 `powershell -File pilot.ps1 -Action WebUI`，或 exe 里点「打开 Web 指挥台」）。
想要图形界面：Release ZIP 里带预编译的 `UnturnedServerPilot.exe`，双击即可（需与 `pilot.ps1` 同目录），顶部显示当前实例与端口，开服后点「复制 Server Code」即可发给朋友；从源码仓库下载的可用 `build.bat` 用系统自带 csc.exe 编译。打 tag / 手动触发 CI 时，GitHub Actions（windows-latest）会用 csc.exe 编译 EXE 并随干净 ZIP 一起上传 artifact。

## 功能一览

| 类别 | 功能 |
|---|---|
| 一键部署 | 环境预检（磁盘/内存/端口/路径/网络）、SteamCMD 下载（重试+断点续传+校验）、服务器下载/更新/修复验证、默认配置生成 |
| 国内下载 | Steam 官方 CDN 本身有国内节点，**默认只用官方源**；镜像默认关闭、须在面板显式开启（opt-in）才参与测速择优，且解压后必须验 `steamcmd.exe` 的 Valve Authenticode 签名，签名无效拒绝运行；失败自动重试，换源不跨源续传；校园网/代理有手动下载兜底（手动 zip 同样验签名） |
| 多实例 | 创建/切换/克隆/删除（双重确认），端口自动分配（27015/27017…每实例两个连续 UDP） |
| 配置向导 | 服务器名、地图（PEI/Washington/Yukon/Russia/Germany+自定义）、人数、密码、PvE/PvP、视角、Cheats、Owner、端口、难度 Mode、Internet/GSLT；写前备份、只改托管字段、原子写入 |
| 启停 | 启动（就绪轮询 `Loading level: 100%`）、按实例 PID 文件识别进程、安全停止（save+shutdown 明确引导、只停当前实例、超时强杀需确认）、重启、崩溃自动拉起（指数退避、10 分钟内最多 5 次、单例锁、手动停服不拉起）、定时备份（计划任务） |
| 模组插件 | Workshop 粘贴链接/ID 添加删除；Rocket（随服 LDM 版）一键启用/停用；插件 DLL 列表/启用禁用；OpenMod 手动指引 |
| 备份迁移 | 带时间戳备份、保留份数（下限 1）、回档先解临时目录校验条目穿越再整体替换、回档/更新前自动备份失败则中止、导入已有 U3DS、导出实例迁移（生成前警告含密码/GSLT） |
| 诊断 | 日志查看、常见报错自动诊断（端口/模组/配置/GSLT）、脱敏诊断报告导出（Server Code/token/password/IP/Steam64ID/用户路径）、性能监控（CPU/内存/运行时长） |
| 联机 | 加入信息一键复制（Server Code 日志解析，GUI「复制 Server Code」按钮 / `-Action CopyJoinInfo`）、端口检测、UPnP/端口转发引导、防火墙规则添加（单独提权） |
| 报错体验 | 全中文报错 + 错误码（USP001–USP999，见 `docs/错误码对照表.md`），窗口不闪退 |
| Web 指挥台（v2.2.1） | 本地亮色毛玻璃双栏面板（HttpListener 仅 127.0.0.1 随机端口 + 一次性 Token，零 CDN/零依赖）：总览实时日志、可视化配置、Workshop 合集码、玩家权限、性能 SVG 曲线与联机诊断、备份计划。托管模式（默认）直启 Unturned.exe 接管 stdin/out，say/save/day/night/kick/ban/shutdown 真生效；兼容模式保留 ServerHelper.bat，宿主不在时明确报错不假装发送。含多实例模板/克隆、定时公告与倒计时安全重启、Ctrl+K/三主题/Toast 液态玻璃 UI |
| 兼容性 | Win10/Win11、中文/空格路径、非管理员可运行、旧硬件只提示不硬拦、.NET/PowerShell 依赖检测 |

## 重要说明

- **不分发游戏本体**：本仓库/ZIP 不含任何游戏文件。服务器文件由 SteamCMD 以匿名方式从 Steam 官方 CDN 下载（U3DS AppID `1110390`；游戏本体 `304930` 勿混）。镜像默认关闭，显式开启后也仅用于 SteamCMD 等合法公开文件且必须验 Valve 签名；绝不通过镜像分发游戏本体。
- **GSLT**：只有上 Internet 公开列表才需要；朋友联机用 LAN + Server Code 不需要。GSLT 是敏感信息，不要发给任何人；工具不会把它写进日志，诊断报告会自动脱敏。
- **难度与 GSLT**：难度按官方写法写入 `Commands.dat` 的 `Mode Easy|Normal|Hard`；GSLT 写入 `Commands.dat` 的 `GSLT <令牌>` 命令（旧版误写的 `Login_Token` 行会在下次保存配置时自动迁移修正）。
- **Rocket**：原版 Rocket 已停更，本工具使用随服务器分发的 `Extras/Rocket.Unturned`（LDM 方式复制到 `Modules/`），插件放 `Servers/<实例>/Rocket/Plugins/`。工具不会自动下载任意 DLL。
- **配置与退出码**：`pilot.json` 加载时逐项校验实例 id/端口/类型，不合法拒绝加载；脚本失败以退出码 1 结束，bat/GUI/计划任务可感知；`-NonInteractive` 模式确认走默认或报错，绝不卡死等待输入。
- **高级配置**：管理面板菜单 20 优先打开实例根目录的 `Config.json`（现代 U3DS），不存在时回退旧版 `Config.txt`。
- **未实机验证（诚实标注）**：v2.2.1 热修 Web 轮询阻塞（metrics 防火墙 60 秒缓存/轻量进程查询、network 首屏缓存不测速、前端 8 秒超时）；v2.2.1 新增本地 Web 指挥台与 exe 轻量启动壳，并通过静态验证与 GitHub Actions 的 Windows PowerShell 5.1 解析/csc 编译检查（CI 打包校验 ZIP 内含 web/index.html 与 exe）；但**尚未在真实 Windows 机器上完整跑通**下载→开服→朋友加入全流程。欢迎按 `docs/使用说明.md` 实测并带脱敏诊断报告提 Issue。

## 文档

- [使用说明](docs/使用说明.md)
- [错误码对照表](docs/错误码对照表.md)
- [OpenMod 与插件说明](docs/OpenMod与插件说明.md)

## 免责声明

本工具为非官方社区工具，与 Smartly Dressed Games / Steam 无关。使用本工具开服、装模组插件的风险自负；请只安装可信来源的插件，重要存档请定期备份。服务器运营请遵守游戏与 Steam 的相关条款。

## License

MIT，见 [LICENSE](LICENSE)。
