# GitHub 发布建议清单（不自动推送，手动照此设置）

- 仓库名：`unturned-server-pilot`
- 描述（Description）：双击一键下载+启动 Unturned 服务器｜中文 Windows 玩家友好｜朋友联机零端口转发｜SteamCMD 自动部署
- Topics：`unturned`, `dedicated-server`, `steamcmd`, `windows`, `powershell`, `game-server`, `one-click`, `u3ds`, `rocket`
- 首页：README 已就绪；发布前补 2–3 张截图到 `docs/images/` 并替换 README 截图占位段。
- Release：用 `tools/打包Release.ps1` 生成 `UnturnedServerPilot-v1.0.1.zip` + SHA256，上传到 Release，Release 说明粘贴 CHANGELOG 对应版本并诚实标注未实机验证边界。
- 不要提交：`steamcmd/`、`U3DS/`、`backups/`、`logs/`、`pilot.json`（本地配置）、`release/`、游戏本体任何文件（.gitignore 已覆盖；打包脚本用模板生成 pilot.json）。
- Issue 模板已含诊断报告提示；置顶 Issue 可放 FAQ 与实机验证征集。
- 许可证：MIT 已就绪。
