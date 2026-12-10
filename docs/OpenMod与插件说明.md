# OpenMod 与插件说明

## Rocket（推荐路径）

- 原版 Rocket 已停更；使用随服务器分发的 `Extras/Rocket.Unturned`（LDM 方式）。
- 管理面板「Rocket / 插件」一键启用：复制到 `U3DS/Modules/Rocket.Unturned`；停用即移除该目录（插件文件保留）。
- 插件 DLL 放 `U3DS/Servers/<实例>/Rocket/Plugins/`，依赖库放同级 `Libraries/`；面板可打开目录拖放、列表、启用/禁用（改扩展名 `.disabled`），重启生效。

## OpenMod（手动安装，工具不自动下载）

OpenMod 为第三方框架，版本兼容与下载来源需自行确认；为避免任意 DLL 风险，本工具不自动下载/安装 OpenMod 或任何插件。

手动安装要点（以 OpenMod 官方文档为准）：

1. 先备份实例（管理面板「备份」）。
2. 停服；确认 OpenMod 版本与当前游戏版本兼容。
3. 按其官方说明把模块文件放到指定目录，不要混用不明来源的整合包。
4. 启动后看日志是否加载成功；报错先移除 OpenMod 回到 Rocket/原版验证，再逐项排查。

## 安全提醒

只装可信来源插件；插件 DLL 本质是可执行代码，来历不明的文件不要放进服务器。装新插件前备份，出问题可回档。
