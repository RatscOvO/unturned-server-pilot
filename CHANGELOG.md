# 更新日志

## v2.2.1 - 2026-12-11
- 热修 Web 轮询阻塞：/api/metrics 防火墙规则 60 秒缓存、进程走 Get-Process 轻量查询（不再每 2 秒 CIM）、端口检测改 .NET 监听表、磁盘改 DriveInfo，目标 <100ms 秒返。
- /api/network 首屏只返缓存/待测速列表与注册表代理，不再同步测速/扫端口；点「重新测速」才 POST /api/network/bench 真测速并缓存。
- 前端 api() 增加 8 秒 AbortController 超时提示，不再无限转圈。
- 排查全部 .bat：rem/:: 注释纯英文 ASCII、CRLF 换行，杜绝中文注释被 cmd 截断报错。

## v2.2.0 - 2026-12-10
- 托管启动模式（默认）：ProcessStartInfo 直启 Unturned.exe 重定向 stdin/out/err，异步环形缓冲日志，Web 指令 say/save/day/night/kick/ban/shutdown 真生效；保留 ServerHelper.bat 兼容开关。
- 在线玩家按最后启动标记截断解析连接/断开与上线时长，不再误判历史日志。
- Web 多实例新建/预设模板（PvE/模组/硬核 PvP）/克隆避端口（清敏感信息）；定时公告与 5/1 分钟倒计时安全重启。
- UI 液态玻璃 mesh/双层高光/弹簧动效、Toast+确认模态、Ctrl+K、三主题、悬浮任务胶囊，零 CDN。

# Changelog

## v2.2.0 - 2026-12-10

大版本：现代开服指挥台。

- 新增本地 Web 控制台（`web/index.html` + `pilot.ps1 -Action WebUI`，管理面板菜单 21）：PowerShell 原生 HttpListener 仅监听 127.0.0.1 随机端口，每次启动生成高熵随机 Token，写 API 强制 Token + POST；亮色毛玻璃双栏 Bento，CSS/JS/SVG 全部本地内联，零 CDN/零外部依赖。
- 六个页面：总览与实时控制台（实例切换、启停/重启后台执行、日志流高亮、复制好友入服卡片）、可视化配置中心（Commands.dat + Config.json/Config.txt 现有键，保存校验并自动备份，密码/GSLT 不回显）、Workshop 模组管理（URL/ID 提取去重、备注、合集码导入导出、写入 WorkshopDownloadConfig.json）、玩家与权限（日志解析在线玩家、Adminlist/Whitelist/Blacklist 名单文件编辑并备份）、性能监控与联机诊断（2 秒采样 SVG 折线、端口/防火墙/SteamCMD/服务器文件红绿灯）、备份与计划任务（列表/备份/回档校验、定时备份、崩溃拉起开关）。
- 诚实边界：服务器由 ServerHelper.bat 独立窗口启动，工具拿不到其标准输入；控制台指令（say/save/day/night/自定义指令）与踢出/封禁一律明确报错并给出要输入的指令文本，绝不假装已发送。安全关服仍需到服务器窗口输入 save 再 shutdown。
- `UnturnedServerPilot.exe` 改为轻量启动壳：新增「打开 Web 指挥台」按钮，保留状态灯、实例/端口、复制 Server Code 与紧急启停；关窗不连带杀游戏服务器。
- CI/打包：打包脚本同步打入 `web/index.html`；CI 在打包后校验 ZIP 内含 `web/index.html` 与 CI 编译的 `UnturnedServerPilot.exe`，缺失即失败，避免再发缺 exe 的包。本地打包无 exe 时仍放图形界面说明.txt。

已知边界：仍未在真实 Windows 机器实机验证全流程（静态验证 + CI 解析/编译，见 README）。

## v1.0.3 - 2026-12-10

细节与体验版：

- 图形界面高 DPI：构造控件前 SuspendLayout，显式 AutoScaleDimensions 96F + AutoScaleMode.Dpi，构造后 ResumeLayout/PerformLayout，125%–150% 缩放下按比例放大不裁切。
- 图形界面顶部显示当前选中实例名与端口（读 pilot.json，每 3 秒刷新）；状态栏旁新增「复制 Server Code」按钮，调用 pilot.ps1 -Action CopyJoinInfo -NonInteractive（新增该 Action；解析不到 Code 时明确报错不复制占位文本）。
- 管理面板主菜单按核心开服 / 实例与配置 / 模组与插件 / 备份与诊断分组对齐排版（编号不变）。
- 高级配置兼容现代 U3DS：菜单 20 优先打开实例根目录 Config.json，不存在时回退旧版 Config.txt，文案同步。
- CI：保留 windows-latest 的 PowerShell 5.1 解析与 csc 编译；push main / 打 v* tag / 手动 workflow_dispatch 时编译 UnturnedServerPilot.exe、打包带 EXE 的干净 ZIP 并上传 artifact（本地打包无 EXE 时仍放图形界面说明.txt）。

已知边界：仍未在真实 Windows 机器实机验证全流程（静态验证 + CI 解析/编译，见 README）。

## v1.0.2 - 2026-12-10

外部审查修复版：

- 日志路径：服务器日志改读 `U3DS\Logs\Server_<实例ID>.log`（就绪等待、Server Code 解析、查看日志、日志诊断、诊断报告全部修正）。
- 下载校验：Unturned.exe 只要求 >100KB（本体是 Unity 启动壳），另校验 UnityPlayer.dll >10MB 与 Unturned_Data 目录；SteamCMD 退出码非 0 不再单独判失败，以文件完整性为准。
- 配置保留：PvE、Cheats 等无值开关行读入为标记，改其他配置不再被静默删除。
- GSLT 与难度：GSLT 改写 Commands.dat 的 `GSLT` 命令（旧 `Login_Token` 行自动迁移）；难度写入 `Mode Easy|Normal|Hard`。
- 定时备份：计划任务名含实例并传 `-InstanceId`，引号转义兼容含空格路径；命令行指定实例不再改写 pilot.json 的当前实例。
- 图形界面：状态灯读 pilot.json 的 u3dsPath（导入外部 U3DS 也准）；关窗口只终止工具 PowerShell、不连带杀游戏服务器（有任务时先确认）；DPI 感知。
- 打包与 CI：玩家 Release ZIP 只含入口 bat、pilot.ps1、预编译 exe（或图形界面说明）、用户文档、LICENSE、模板配置；新增 GitHub Actions（windows-latest）做 PowerShell 5.1 解析、csc 编译与干净打包。

已知边界：仍未在真实 Windows 机器实机验证全流程（静态验证 + CI 解析/编译，见 README）。

## v1.0.1 - 2026-12-10

审查修复版（安全与可靠性）：

- 配置与路径：`pilot.json` 加载逐项校验实例 id/端口/类型，不合法拒绝；实例目录中央断言；路径包含判断补尾部反斜杠并实际用于删除/备份/回档/克隆；空实例自动建默认、补缺字段、删最后实例自动建默认、端口以 Commands.dat 校准、向导写失败回滚内存。
- 下载：默认只用官方源，镜像须显式 opt-in（`allowMirrors` 默认关）；解压后验 `steamcmd.exe` Valve Authenticode 签名再运行（手动 zip 同样验），坏 zip 隔离改名重下；curl 强制 https/重定向 https；换源丢弃残片不跨源续传；镜像 URL 严格校验；SteamCMD 成功以 Unturned.exe 存在+大小判定，下载/更新带超时。
- 脱敏与密钥：诊断报告脱敏 Server Code、任意位置 token/password、所有盘符 Users 路径、IP、Steam64ID；密码/GSLT 掩码输入；Commands.dat.bak 保留上限清理；克隆/导出生成前警告含密码/GSLT；.gitignore 启用 pilot.json 与 release/，打包用模板配置。
- 退出码与非交互：入口失败 `exit 1` 并传播 Action 结果（bat/GUI/计划任务可感知）；新增 `-NonInteractive`，GUI 调用传之，确认走默认/报错不卡死；GUI 关闭终止子进程树、日志上限、Process Dispose。
- 进程与监控：按实例 PID 文件（PID+路径+启动时间）/命令行匹配识别，只停当前实例；崩溃拉起指数退避+10 分钟 5 次上限+单例锁+手动停服标记不拉起；启动就绪轮询 `Loading level: 100%`；安全停服预期文案明确。
- 备份/模组：备份文件名精确匹配、保留下限 1、回档临时目录校验条目穿越后整体替换、自动备份失败中止；Workshop ID 限 19 位并 TryParse；Internet 启动前查 Login_Token；TLS 1.2 强制、计划任务时间校验、防火墙查退出码并限定 program。

已知边界：仍未在真实 Windows 机器实机验证全流程（静态验证通过，见 README）。

## v1.0.0 - 2026-12-10

首个版本。

- 一键开服：预检 → SteamCMD 下载（重试/断点续传/源测速切换）→ 服务器下载（AppID 1110390）→ 默认配置 → 启动 → 显示加入方式。
- 管理面板：多实例、配置向导、Workshop 模组、Rocket/插件、备份回档、更新修复、日志诊断、加入信息、防火墙、定时备份、崩溃拉起、性能监控、FAQ。
- 国内下载优化：Steam 官方 CDN（国内节点）+ 短测速择优 + 可配置镜像 + 手动下载兜底。
- 全中文报错与错误码对照表；窗口不闪退。
- C# WinForms 图形界面源码（深色主题）+ build.bat 一键编译。
- GitHub 就绪：README、Issue 模板、打包脚本（ZIP + SHA256）。

已知边界：尚未在真实 Windows 机器实机验证全流程；难度不写入 Commands.dat（待实机确认官方写法）。
