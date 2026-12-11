// UnturnedServerPilot 图形界面 (.NET Framework 4.8, WinForms, 零依赖)
// 编译: 双击项目根目录 build.bat (用系统自带 csc.exe)
// 设计: 深色主题 + 状态色(绿运行/灰停止/黄忙碌) + 进度条 + 日志区;
// 所有实际逻辑仍由 pilot.ps1 执行, GUI 只做按钮与状态展示, 避免两套逻辑漂移。
// 兼容旧编译器: 使用 C# 5 语法(无字符串插值/空条件运算符)。
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

namespace UnturnedServerPilot
{
    internal static class Program
    {
        [DllImport("user32.dll")]
        private static extern bool SetProcessDPIAware();

        [STAThread]
        private static void Main()
        {
            // DPI 感知:125%-150% 缩放下不被系统位图拉伸发糊(旧系统无此 API 时忽略)
            try { SetProcessDPIAware(); } catch { }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm());
        }
    }

    internal sealed class MainForm : Form
    {
        private readonly string rootDir;
        private readonly Label statusLabel;
        private readonly Label instanceLabel;
        private readonly ProgressBar progress;
        private readonly TextBox logBox;
        private readonly System.Windows.Forms.Timer statusTimer;
        private bool busy;
        private Process currentProc;
        private readonly object procLock = new object();

        private static readonly Color Bg = Color.FromArgb(30, 32, 38);
        private static readonly Color Card = Color.FromArgb(42, 45, 54);
        private static readonly Color TextMain = Color.FromArgb(235, 238, 245);
        private static readonly Color Accent = Color.FromArgb(64, 160, 255);
        private static readonly Color Green = Color.FromArgb(80, 200, 120);
        private static readonly Color Gray = Color.FromArgb(150, 155, 165);
        private static readonly Color Yellow = Color.FromArgb(240, 190, 80);

        public MainForm()
        {
            SuspendLayout();
            rootDir = AppDomain.CurrentDomain.BaseDirectory;
            Text = "UnturnedServerPilot v2.2.1 - 现代开服指挥台";
            Width = 860;
            Height = 620;
            MinimumSize = new Size(720, 520);
            BackColor = Bg;
            ForeColor = TextMain;
            Font = new Font("Microsoft YaHei UI", 10F);
            StartPosition = FormStartPosition.CenterScreen;
            AutoScaleDimensions = new SizeF(96F, 96F);
            AutoScaleMode = AutoScaleMode.Dpi;

            Label title = new Label();
            title.Text = "UnturnedServerPilot";
            title.Font = new Font("Microsoft YaHei UI", 20F, FontStyle.Bold);
            title.ForeColor = TextMain;
            title.SetBounds(24, 16, 500, 36);
            Controls.Add(title);

            Label subtitle = new Label();
            subtitle.Text = "轻量启动壳:打开 Web 指挥台,或用下方紧急启停 · 朋友联机零端口转发";
            subtitle.ForeColor = Gray;
            subtitle.SetBounds(26, 54, 640, 22);
            Controls.Add(subtitle);

            instanceLabel = new Label();
            instanceLabel.Text = "当前实例: 读取中...";
            instanceLabel.Font = new Font("Microsoft YaHei UI", 11F, FontStyle.Bold);
            instanceLabel.ForeColor = Accent;
            instanceLabel.SetBounds(26, 82, 640, 24);
            Controls.Add(instanceLabel);

            statusLabel = new Label();
            statusLabel.Text = "● 状态检测中...";
            statusLabel.Font = new Font("Microsoft YaHei UI", 12F, FontStyle.Bold);
            statusLabel.ForeColor = Gray;
            statusLabel.SetBounds(26, 108, 480, 26);
            Controls.Add(statusLabel);

            Button copyCodeButton = new Button();
            copyCodeButton.Text = "复制 Server Code";
            copyCodeButton.SetBounds(530, 104, 190, 34);
            copyCodeButton.FlatStyle = FlatStyle.Flat;
            copyCodeButton.FlatAppearance.BorderSize = 0;
            copyCodeButton.BackColor = Card;
            copyCodeButton.ForeColor = TextMain;
            copyCodeButton.Font = new Font("Microsoft YaHei UI", 11F);
            copyCodeButton.Cursor = Cursors.Hand;
            copyCodeButton.Click += delegate { RunPilot("CopyJoinInfo", "复制 Server Code"); };
            Controls.Add(copyCodeButton);

            progress = new ProgressBar();
            progress.Style = ProgressBarStyle.Marquee;
            progress.MarqueeAnimationSpeed = 0;
            progress.SetBounds(26, 144, 790, 14);
            progress.Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right;
            Controls.Add(progress);

            int x = 26;
            int y = 172;
            AddButton("一键开服", x, y, true, delegate { RunPilot("OneClick", "一键开服"); });
            AddButton("启动服务器", x + 170, y, false, delegate { RunPilot("Start", "启动服务器"); });
            AddButton("安全停止", x + 340, y, false, delegate { RunPilot("Stop", "安全停止"); });
            AddButton("环境预检", x + 510, y, false, delegate { RunPilot("Precheck", "环境预检"); });
            y += 58;
            AddButton("管理面板(全部功能)", x, y, false, delegate { OpenBat("管理面板.bat"); });
            AddButton("打开工具目录", x + 260, y, false, delegate { OpenFolder(rootDir); });
            AddButton("备份目录", x + 440, y, false, delegate { OpenFolder(Path.Combine(rootDir, "backups")); });
            AddButton("日志目录", x + 610, y, false, delegate { OpenFolder(Path.Combine(rootDir, "logs")); });
            y += 58;
            AddButton("打开 Web 指挥台", x, y, true, delegate { LaunchWebUI(); });
            AddButton("复制 Server Code", x + 260, y, false, delegate { RunPilot("CopyJoinInfo", "复制 Server Code"); });

            Label hint = new Label();
            hint.Text = "提示: Web 指挥台仅监听本机 127.0.0.1 并带一次性 Token;安全停止需去服务器窗口输入 save 再 shutdown。";
            hint.ForeColor = Gray;
            hint.SetBounds(26, y + 56, 790, 22);
            hint.Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right;
            Controls.Add(hint);

            logBox = new TextBox();
            logBox.Multiline = true;
            logBox.ReadOnly = true;
            logBox.ScrollBars = ScrollBars.Vertical;
            logBox.BackColor = Card;
            logBox.ForeColor = TextMain;
            logBox.BorderStyle = BorderStyle.None;
            logBox.Font = new Font("Consolas", 9.5F);
            logBox.SetBounds(26, y + 86, 790, 128);
            logBox.Anchor = AnchorStyles.Top | AnchorStyles.Bottom | AnchorStyles.Left | AnchorStyles.Right;
            Controls.Add(logBox);
            AppendLog("就绪。点「一键开服」开始:预检 -> 下载 SteamCMD -> 下载服务器 -> 启动。");
            AppendLog("下载走 Steam 官方 CDN(有国内节点),失败自动重试;详细中文报错见弹窗与 logs 文件夹。");

            FormClosing += delegate(object sender, FormClosingEventArgs e)
            {
                // 有任务在跑时先确认:只终止工具的 PowerShell 进程,绝不连带杀游戏服务器
                if (HasRunningPilotProc())
                {
                    DialogResult r = MessageBox.Show(
                        "有任务正在运行(下载/启动等)。关闭窗口只会终止工具的 PowerShell 任务,不会关闭游戏服务器(已启动的服务器会继续运行);正在下载的 SteamCMD 等子进程可能残留。\n\n确定关闭吗?",
                        "UnturnedServerPilot", MessageBoxButtons.YesNo, MessageBoxIcon.Warning);
                    if (r != DialogResult.Yes) { e.Cancel = true; return; }
                }
                statusTimer.Stop();
                statusTimer.Dispose();
                StopCurrentPilotProcOnly();
            };
            ResumeLayout(false);
            PerformLayout();
            statusTimer = new System.Windows.Forms.Timer();
            statusTimer.Interval = 3000;
            statusTimer.Tick += delegate { RefreshStatus(); };
            statusTimer.Start();
            RefreshStatus();
        }

        private void AddButton(string text, int x, int y, bool primary, EventHandler handler)
        {
            Button button = new Button();
            button.Text = text;
            button.SetBounds(x, y, primary ? 160 : 160, 46);
            if (text.Length > 8) button.Width = 250;
            button.FlatStyle = FlatStyle.Flat;
            button.FlatAppearance.BorderSize = 0;
            button.BackColor = primary ? Accent : Card;
            button.ForeColor = primary ? Color.White : TextMain;
            button.Font = new Font("Microsoft YaHei UI", 11F, primary ? FontStyle.Bold : FontStyle.Regular);
            button.Cursor = Cursors.Hand;
            button.Click += handler;
            Controls.Add(button);
        }

        private string GetU3dsDir()
        {
            // 读 pilot.json 的 u3dsPath(导入外部 U3DS 时状态灯才准);为空/不存在则用工具目录下 U3DS
            try
            {
                string cfgPath = Path.Combine(rootDir, "pilot.json");
                if (File.Exists(cfgPath))
                {
                    string text = File.ReadAllText(cfgPath);
                    Match m = Regex.Match(text, "\"u3dsPath\"\\s*:\\s*\"((?:\\\\.|[^\"\\\\])*)\"");
                    if (m.Success)
                    {
                        string p = m.Groups[1].Value.Replace("\\\\", "\\").Replace("\\\"", "\"");
                        if (p.Length > 0 && Directory.Exists(p)) return p;
                    }
                }
            }
            catch { }
            return Path.Combine(rootDir, "U3DS");
        }

        private bool IsServerRunning()
        {
            try
            {
                string u3dsPrefix = GetU3dsDir().TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
                bool found = false;
                Process[] procs = Process.GetProcessesByName("Unturned");
                foreach (Process p in procs)
                {
                    try
                    {
                        string path = p.MainModule.FileName;
                        if (path != null && path.StartsWith(u3dsPrefix, StringComparison.OrdinalIgnoreCase)) found = true;
                    }
                    catch { }
                    finally { p.Dispose(); }
                }
                return found;
            }
            catch { }
            return false;
        }

        private string GetSelectedInstanceText()
        {
            try
            {
                string cfgPath = Path.Combine(rootDir, "pilot.json");
                if (!File.Exists(cfgPath)) return "当前实例: 未配置(先一键开服生成)";
                string text = File.ReadAllText(cfgPath);
                Match cur = Regex.Match(text, "\"currentInstance\"\\s*:\\s*\"((?:\\\\.|[^\"\\\\])*)\"");
                if (!cur.Success) return "当前实例: 未知";
                string id = cur.Groups[1].Value.Replace("\\\\", "\\").Replace("\\\"", "\"");
                string pattern = "\"id\"\\s*:\\s*\"" + Regex.Escape(id) + "\"[\\s\\S]*?\"port\"\\s*:\\s*(\\d+)";
                Match pm = Regex.Match(text, pattern);
                if (pm.Success) return "当前实例: " + id + "  ·  端口 " + pm.Groups[1].Value + "/" + (int.Parse(pm.Groups[1].Value) + 1);
                return "当前实例: " + id;
            }
            catch { return "当前实例: 读取失败"; }
        }

        private void RefreshStatus()
        {
            instanceLabel.Text = GetSelectedInstanceText();
            if (busy)
            {
                statusLabel.Text = "● 忙碌中(下载/启动,请看下方日志)...";
                statusLabel.ForeColor = Yellow;
                return;
            }
            if (IsServerRunning())
            {
                statusLabel.Text = "● 服务器运行中";
                statusLabel.ForeColor = Green;
            }
            else
            {
                statusLabel.Text = "● 服务器已停止";
                statusLabel.ForeColor = Gray;
            }
        }

        private void AppendLog(string line)
        {
            if (IsDisposed) return;
            if (InvokeRequired)
            {
                try { BeginInvoke(new Action<string>(AppendLog), line); } catch { }
                return;
            }
            // 日志上限:超过约 6 万字符截掉前半,防长时间运行内存膨胀
            if (logBox.TextLength > 60000)
            {
                logBox.Text = logBox.Text.Substring(logBox.TextLength - 30000);
                logBox.SelectionStart = logBox.TextLength;
            }
            logBox.AppendText("[" + DateTime.Now.ToString("HH:mm:ss") + "] " + line + Environment.NewLine);
        }

        private void SetBusy(bool value)
        {
            busy = value;
            if (IsDisposed) return;
            if (InvokeRequired)
            {
                try { BeginInvoke(new Action<bool>(SetBusy), value); } catch { }
                return;
            }
            progress.MarqueeAnimationSpeed = value ? 30 : 0;
            RefreshStatus();
        }

        private void RunPilot(string action, string displayName)
        {
            if (busy)
            {
                MessageBox.Show("已有任务在运行,请等它完成。", "UnturnedServerPilot",
                    MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
            string script = Path.Combine(rootDir, "pilot.ps1");
            if (!File.Exists(script))
            {
                MessageBox.Show("找不到 pilot.ps1,请确认 exe 与 pilot.ps1 在同一目录。\n日志/排查见 docs/错误码对照表.md",
                    "启动失败", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return;
            }
            SetBusy(true);
            AppendLog("开始: " + displayName);
            Thread thread = new Thread(delegate()
            {
                try
                {
                    ProcessStartInfo psi = new ProcessStartInfo();
                    psi.FileName = "powershell.exe";
                    psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + script + "\" -Action " + action + " -NonInteractive";
                    psi.WorkingDirectory = rootDir;
                    psi.UseShellExecute = false;
                    psi.CreateNoWindow = true;
                    psi.RedirectStandardOutput = true;
                    psi.RedirectStandardError = true;
                    psi.StandardOutputEncoding = System.Text.Encoding.UTF8;
                    psi.StandardErrorEncoding = System.Text.Encoding.UTF8;
                    Process proc = Process.Start(psi);
                    lock (procLock) { currentProc = proc; }
                    try
                    {
                        Thread errThread = new Thread(delegate()
                        {
                            string errLine;
                            while ((errLine = proc.StandardError.ReadLine()) != null) AppendLog(errLine);
                        });
                        errThread.IsBackground = true;
                        errThread.Start();
                        string line;
                        while ((line = proc.StandardOutput.ReadLine()) != null) AppendLog(line);
                        proc.WaitForExit();
                        errThread.Join(1000);
                        AppendLog(displayName + " 结束,退出码 " + proc.ExitCode);
                        if (proc.ExitCode != 0)
                        {
                            BeginInvoke(new Action(delegate()
                            {
                                MessageBox.Show(displayName + " 失败。\n请看下方日志的中文提示(哪一步失败/可能原因/怎么解决),日志在 logs 文件夹。\n错误码对照: docs/错误码对照表.md",
                                    "操作失败", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                            }));
                        }
                    }
                    finally
                    {
                        lock (procLock) { if (currentProc == proc) currentProc = null; }
                        proc.Dispose();
                    }
                }
                catch (Exception ex)
                {
                    AppendLog("失败: " + ex.Message);
                    BeginInvoke(new Action(delegate()
                    {
                        MessageBox.Show("启动 PowerShell 失败: " + ex.Message +
                            "\n可能原因: 系统禁用 PowerShell 或文件损坏。\n怎么解决: Win10/11 自带 PowerShell 5.1;确认 pilot.ps1 完整;日志在 logs 文件夹。",
                            "操作失败", MessageBoxButtons.OK, MessageBoxIcon.Error);
                    }));
                }
                finally
                {
                    SetBusy(false);
                }
            });
            thread.IsBackground = true;
            thread.Start();
        }

        private bool HasRunningPilotProc()
        {
            Process proc;
            lock (procLock) { proc = currentProc; }
            try { return proc != null && !proc.HasExited; }
            catch { return false; }
        }

        private void StopCurrentPilotProcOnly()
        {
            Process proc;
            lock (procLock) { proc = currentProc; }
            if (proc == null) return;
            try
            {
                // 只杀工具自己的 PowerShell 进程,绝不用 taskkill /T 连带杀游戏服务器
                if (!proc.HasExited)
                {
                    proc.Kill();
                    proc.WaitForExit(5000);
                }
            }
            catch { }
        }


        private void LaunchWebUI()
        {
            string script = Path.Combine(rootDir, "pilot.ps1");
            if (!File.Exists(script) || !File.Exists(Path.Combine(rootDir, "web\\index.html")))
            {
                MessageBox.Show("找不到 pilot.ps1 或 web\\index.html,请确认文件完整。", "启动失败",
                    MessageBoxButtons.OK, MessageBoxIcon.Error);
                return;
            }
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = "powershell.exe";
                psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + script + "\" -Action WebUI";
                psi.WorkingDirectory = rootDir;
                psi.UseShellExecute = true;
                using (Process started = Process.Start(psi)) { }
                AppendLog("Web 指挥台已启动,浏览器会自动打开(仅本机,带一次性 Token)。关闭那个 PowerShell 窗口即停止 Web 控制台,不影响游戏服务器。");
            }
            catch (Exception ex)
            {
                MessageBox.Show("启动 Web 指挥台失败: " + ex.Message, "启动失败",
                    MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        }

        private void OpenBat(string name)
        {
            try
            {
                string path = Path.Combine(rootDir, name);
                if (!File.Exists(path))
                {
                    MessageBox.Show("找不到 " + name + ",请确认文件完整。", "打开失败",
                        MessageBoxButtons.OK, MessageBoxIcon.Error);
                    return;
                }
                using (Process started = Process.Start(new ProcessStartInfo(path) { WorkingDirectory = rootDir, UseShellExecute = true })) { }
            }
            catch (Exception ex)
            {
                MessageBox.Show("打开失败: " + ex.Message, "打开失败", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        }

        private void OpenFolder(string path)
        {
            try
            {
                if (!Directory.Exists(path)) Directory.CreateDirectory(path);
                using (Process started = Process.Start("explorer.exe", "\"" + path + "\"")) { }
            }
            catch (Exception ex)
            {
                MessageBox.Show("打开目录失败: " + ex.Message, "打开失败", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        }
    }
}
