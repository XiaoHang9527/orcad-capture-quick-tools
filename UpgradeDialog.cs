// Standalone, post-verification upgrade UI. Never own this window by Capture:
// the user must be able to exit Capture while the updater stays open.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;

internal static class UpgradeDialog
{
    internal static void Run(string currentVersion, string newVersion, string date,
        string[] labels, string[] problems, Rectangle area, Func<int[], bool> isClosed,
        Func<int[], string> install, Action restart, Action ready)
    {
        Run(currentVersion, newVersion, date, labels, problems, area, isClosed, install, restart, ready, null, null);
    }

    internal static void Run(string currentVersion, string newVersion, string date,
        string[] labels, string[] problems, Rectangle area, Func<int[], bool> isClosed,
        Func<int[], string> install, Action restart, Action ready,
        Func<int[], string[]> describeRunning,
        Func<int[], Action<int, string>, string> installWithProgress)
    {
        Application.EnableVisualStyles();
        using (var window = new Window(currentVersion, newVersion, date, labels, problems,
                                       area, isClosed, install, restart, describeRunning, installWithProgress))
        {
            window.Shown += delegate { window.BringForward(); ready(); };
            Application.Run(window);
        }
    }

    internal enum Step { Choose, Waiting, Writing, Done, Failed }

    internal sealed class Window : Form
    {
        [DllImport("user32.dll")] static extern uint GetDpiForWindow(IntPtr handle);

        static readonly Color Blue = Color.FromArgb(21, 93, 162);
        static readonly Color Ink = Color.FromArgb(25, 49, 77);
        static readonly Color Gray = Color.FromArgb(75, 95, 114);
        static readonly Color Green = Color.FromArgb(0, 116, 83);
        static readonly Color Red = Color.FromArgb(168, 50, 35);
        static readonly Color NoticeBg = Color.FromArgb(255, 246, 229);
        static readonly Color NoticeInk = Color.FromArgb(138, 75, 8);
        readonly Panel body = new Panel { AutoScroll = true };
        readonly Panel footer = new Panel { BackColor = Color.FromArgb(241, 245, 250) };
        readonly Label signature = Caption(Green, "数字签名已验证");
        readonly Label release = Caption(Gray, "");
        readonly Label hint = Caption(Gray, "");
        readonly Label[] warnings;
        readonly Timer poll = new Timer { Interval = 1000 };
        readonly BackgroundWorker worker = new BackgroundWorker();
        readonly Func<int[], bool> isClosed;
        readonly Func<int[], string[]> describeRunning;
        readonly Func<int[], Action<int, string>, string> installWithProgress;
        readonly Action restart;
        readonly Font normalFont, titleFont;
        readonly float scale;
        int[] selected;
        int waitSeconds;

        internal Step State { get; private set; }
        internal readonly Label Heading = Caption(Ink, "");
        internal readonly Label Notice = new Label {
            BackColor = NoticeBg, ForeColor = NoticeInk, UseMnemonic = false,
            Padding = new Padding(10, 8, 10, 8), TextAlign = ContentAlignment.MiddleLeft,
            Visible = false };
        internal readonly ProgressBar Progress = new ProgressBar {
            Style = ProgressBarStyle.Marquee, MarqueeAnimationSpeed = 28, Visible = false };
        internal readonly CheckBox[] Choices;
        internal readonly CheckBox Restart = new CheckBox {
            Text = "完成后重新打开当前版本的 Capture", Checked = true, Visible = false };
        internal readonly TextBox Details = new TextBox {
            ReadOnly = true, Multiline = true, WordWrap = true, ScrollBars = ScrollBars.Vertical,
            BorderStyle = BorderStyle.None, BackColor = Color.White, ForeColor = Ink,
            Visible = false, TabStop = true };
        internal readonly Button Confirm = new Button { Text = "确认升级" };
        internal readonly Button Dismiss = new Button { Text = "取消" };

        static Label Caption(Color color, string text)
        {
            return new Label { ForeColor = color, Text = text, UseMnemonic = false,
                               TextAlign = ContentAlignment.MiddleLeft };
        }

        static string VersionText(string value) { return "v" + value.TrimStart('v', 'V'); }

        internal Window(string currentVersion, string newVersion, string date, string[] labels,
            string[] problems, Rectangle area, Func<int[], bool> isClosed,
            Func<int[], string> install, Action restart)
            : this(currentVersion, newVersion, date, labels, problems, area, isClosed, install, restart, null, null)
        {
        }

        internal Window(string currentVersion, string newVersion, string date, string[] labels,
            string[] problems, Rectangle area, Func<int[], bool> isClosed,
            Func<int[], string> install, Action restart,
            Func<int[], string[]> describeRunning,
            Func<int[], Action<int, string>, string> installWithProgress)
        {
            if (labels == null || labels.Length < 1 || labels.Length > 2 ||
                problems == null || problems.Length != labels.Length || isClosed == null ||
                (install == null && installWithProgress == null))
                throw new ArgumentException("升级目标或检查信息不完整，无法继续。");
            this.isClosed = isClosed;
            this.describeRunning = describeRunning;
            this.installWithProgress = installWithProgress;
            this.restart = restart;
            Text = "在线升级  ·  OrCAD Quick Tools";
            StartPosition = FormStartPosition.Manual;
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            ShowIcon = false;
            AutoScaleMode = AutoScaleMode.None;
            BackColor = Color.White;
            ForeColor = Ink;
            if (area.Width <= 0 || area.Height <= 0) area = Screen.FromPoint(Cursor.Position).WorkingArea;
            // Create the handle on the launching monitor before querying its DPI.
            Location = new Point(area.Left + (area.Width - Width) / 2, area.Top + (area.Height - Height) / 2);
            uint dpi;
            try { dpi = GetDpiForWindow(Handle); }
            catch (EntryPointNotFoundException) { dpi = 0; }
            if (dpi == 0) using (Graphics g = CreateGraphics()) dpi = (uint)g.DpiX;
            scale = Math.Max(1f, dpi / 96f);
            Font = normalFont = new Font("Microsoft YaHei UI", Px(14), FontStyle.Regular, GraphicsUnit.Pixel);
            Heading.Font = titleFont = new Font(Font.FontFamily, Px(20), FontStyle.Bold, GraphicsUnit.Pixel);
            ClientSize = new Size(Math.Min(Px(512), area.Width - (Width - ClientSize.Width)),
                                  Math.Min(Px(424), area.Height - (Height - ClientSize.Height)));
            Location = new Point(area.Left + (area.Width - Width) / 2, area.Top + (area.Height - Height) / 2);

            footer.Height = Px(66);
            footer.Dock = DockStyle.Bottom;
            body.Dock = DockStyle.Fill;
            Controls.AddRange(new Control[] { body, footer });
            footer.Controls.AddRange(new Control[] { signature, Confirm, Dismiss });
            body.Controls.AddRange(new Control[] { Heading, release, Notice, Progress, hint, Details, Restart });
            release.Text = VersionText(currentVersion) + "  →  " + VersionText(newVersion) + "    ·    " + date;
            Choices = new CheckBox[labels.Length];
            warnings = new Label[labels.Length];
            for (int i = 0; i < labels.Length; i++) {
                bool ready = string.IsNullOrWhiteSpace(problems[i]);
                Choices[i] = new CheckBox { Text = labels[i], UseMnemonic = false, Enabled = ready,
                                            Checked = i == 0 && ready, TabIndex = i };
                Choices[i].CheckedChanged += delegate { Confirm.Enabled = Selected().Length > 0; };
                warnings[i] = Caption(Red, ready ? "" : problems[i]);
                body.Controls.AddRange(new Control[] { Choices[i], warnings[i] });
            }
            Confirm.FlatStyle = Dismiss.FlatStyle = FlatStyle.Flat;
            Confirm.ForeColor = Color.White;
            Confirm.BackColor = Blue;
            Confirm.EnabledChanged += delegate {
                Confirm.BackColor = Confirm.Enabled ? Blue : Color.FromArgb(224, 231, 239);
            };
            Confirm.FlatAppearance.BorderSize = 0;
            Dismiss.BackColor = Color.White;
            Dismiss.FlatAppearance.BorderColor = Color.FromArgb(189, 204, 219);
            Confirm.Click += delegate { Proceed(); };
            Dismiss.Click += delegate { Close(); };
            CancelButton = Dismiss;
            poll.Tick += delegate { CheckExit(); };
            worker.WorkerReportsProgress = true;
            worker.DoWork += delegate(object sender, DoWorkEventArgs e) {
                if (this.installWithProgress != null)
                    e.Result = this.installWithProgress(selected, delegate(int pct, string msg) {
                        worker.ReportProgress(pct, msg);
                    });
                else
                    e.Result = install(selected);
            };
            worker.ProgressChanged += delegate(object sender, ProgressChangedEventArgs e) {
                if (State != Step.Writing || IsDisposed) return;
                int pct = Math.Max(0, Math.Min(100, e.ProgressPercentage));
                Progress.Style = ProgressBarStyle.Continuous;
                Progress.Value = pct;
                string stage = e.UserState as string;
                hint.Text = pct + "%  ·  " + (string.IsNullOrEmpty(stage) ? "正在安装更新…" : stage);
                int nextY = Place(hint, hint.Top, 0, 26);
                if (nextY + Px(14) > body.AutoScrollMinSize.Height) body.AutoScrollMinSize = new Size(0, nextY + Px(14));
            };
            worker.RunWorkerCompleted += Installed;
            if (Array.Exists(Choices, box => box.Enabled))
                Render(Step.Choose, "选择要升级的 Capture 版本",
                       "保留个人设置，替换文件前自动备份。", "",
                       "重要提示：升级不会强制关闭软件。点击“确认升级”后，请手动保存原理图并完全关闭所选的 Cadence / Capture，退出后将自动备份并安装。");
            else
                Render(Step.Choose, "没有可升级的安装", "请核对上方提示。当前安装未改动，无需退出 Capture。", "");
        }

        internal void BringForward()
        {
            if (IsDisposed) return;
            bool wasTop = TopMost;
            TopMost = true;
            Activate();
            BringToFront();
            TopMost = wasTop;
        }

        int Px(int n) { return (int)Math.Round(scale * n); }

        int PlaceNotice(int top)
        {
            int width = body.ClientSize.Width - Px(48) - SystemInformation.VerticalScrollBarWidth;
            Notice.Padding = new Padding(Px(10), Px(8), Px(10), Px(8));
            Size text = TextRenderer.MeasureText(Notice.Text, Notice.Font,
                new Size(Math.Max(1, width - Notice.Padding.Horizontal), int.MaxValue),
                TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix | TextFormatFlags.TextBoxControl);
            int height = Math.Max(Px(36), text.Height + Notice.Padding.Vertical + Px(4));
            Notice.SetBounds(Px(24), top, width, height);
            return top + height;
        }

        int Place(Control control, int top, int indent, int minHeight)
        {
            int width = body.ClientSize.Width - Px(48 + indent) - SystemInformation.VerticalScrollBarWidth;
            Size text = TextRenderer.MeasureText(control.Text, control.Font,
                new Size(Math.Max(1, width - (control is CheckBox ? Px(28) : 0)), int.MaxValue),
                TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix | TextFormatFlags.TextBoxControl);
            int height = Math.Max(Px(minHeight), text.Height + Px(6));
            control.SetBounds(Px(24 + indent), top, width, height);
            return top + height;
        }

        void Render(Step step, string title, string description, string detail, string noticeText = "")
        {
            State = step;
            bool choose = step == Step.Choose, done = step == Step.Done;
            bool showTargets = !done && step != Step.Failed;
            bool showProgress = step == Step.Waiting || step == Step.Writing;
            bool showNotice = !string.IsNullOrEmpty(noticeText);
            bool canRestart = done && restart != null && Array.IndexOf(selected, 0) >= 0;
            body.SuspendLayout();
            body.AutoScrollPosition = Point.Empty;
            Heading.Text = title;
            Heading.ForeColor = done ? Green : step == Step.Failed ? Red : step == Step.Waiting ? Blue : Ink;
            hint.Text = description;
            int y = Place(Heading, Px(15), 0, 34);
            y = Place(release, y, 0, 25) + Px(12);
            for (int i = 0; i < Choices.Length; i++) {
                CheckBox box = Choices[i];
                box.Visible = showTargets && (choose || box.Checked);
                box.Enabled = choose && warnings[i].Text.Length == 0;
                warnings[i].Visible = choose && warnings[i].Text.Length != 0;
                if (showTargets && (choose || box.Checked)) y = Place(box, y, 0, 34);
                if (choose && warnings[i].Text.Length != 0) y = Place(warnings[i], y, 20, 24);
            }
            Notice.Visible = showNotice;
            if (showNotice) {
                Notice.Text = noticeText;
                y = PlaceNotice(y + Px(10));
            }
            Progress.Visible = showProgress;
            if (showProgress) {
                Progress.Style = ProgressBarStyle.Marquee;
                int width = body.ClientSize.Width - Px(48) - SystemInformation.VerticalScrollBarWidth;
                Progress.SetBounds(Px(24), y + Px(12), Math.Max(1, width), Px(14));
                y += Px(26);
            }
            y = Place(hint, y + Px(12), 0, 26);
            Details.Visible = detail.Length > 0;
            if (detail.Length > 0) {
                Details.Text = detail;
                Details.SetBounds(Px(24), y + Px(6), hint.Width, Px(84));
                y += Px(90);
            }
            Restart.Visible = canRestart;
            if (canRestart) y = Place(Restart, y + Px(8), 0, 32);
            body.AutoScrollMinSize = new Size(0, y + Px(14));
            body.ResumeLayout(true);

            Confirm.Visible = choose || done;
            Confirm.Enabled = done || (choose && Selected().Length > 0);
            Confirm.Text = done ? "完成" : "确认升级";
            Dismiss.Enabled = step != Step.Writing;
            Dismiss.Visible = !done;
            Dismiss.Text = step == Step.Failed ? "关闭" : "取消";
            int x = ClientSize.Width - Px(24);
            if (choose || done) { Confirm.SetBounds(x - Px(112), Px(14), Px(112), Px(38)); x -= Px(124); }
            if (!done) { Dismiss.SetBounds(x - Px(92), Px(14), Px(92), Px(38)); x -= Px(104); }
            signature.SetBounds(Px(24), 0, Math.Max(0, x - Px(24)), footer.Height);
            if (done) Confirm.Focus();
            else if (!choose) Dismiss.Focus();
        }

        int[] Selected()
        {
            var result = new List<int>();
            for (int i = 0; i < Choices.Length; i++)
                if (Choices[i].Enabled && Choices[i].Checked) result.Add(i);
            return result.ToArray();
        }

        void Proceed()
        {
            if (State == Step.Choose) {
                selected = Selected();
                if (selected.Length == 0) return;
                waitSeconds = 0;
                Render(Step.Waiting, "请先手动关闭 Cadence / Capture",
                    "正在检测所选 Cadence / Capture 是否已关闭…（等待期间可随时点“取消”）", "",
                    "请先保存当前设计，并手动关闭上方勾选的 Cadence / Capture 软件。程序不会强制关闭任何窗口，检测到完全退出后将自动开始安装。");
                poll.Start();
            } else if (State == Step.Done) {
                if (Restart.Visible && Restart.Checked) {
                    try { restart(); }
                    catch (Exception ex) {
                        Render(Step.Failed, "升级成功，未能启动 Capture", "请手动打开 Capture。",
                               ex.Message + Environment.NewLine + "备份目录  " + Details.Text);
                        return;
                    }
                }
                Close();
            }
        }

        void CheckExit()
        {
            if (State != Step.Waiting) return;
            try {
                string[] running = describeRunning != null
                    ? describeRunning(selected)
                    : (isClosed(selected) ? new string[0] : new[] { "所选 Cadence / Capture" });
                if (running != null && running.Length > 0) {
                    waitSeconds++;
                    hint.Text = "仍在运行：" + string.Join("、", running) + "。请手动关闭后继续…（已等待 " + waitSeconds + " 秒，可点“取消”）";
                    int nextY = Place(hint, hint.Top, 0, 26);
                    if (nextY + Px(14) > body.AutoScrollMinSize.Height) body.AutoScrollMinSize = new Size(0, nextY + Px(14));
                    return;
                }
                poll.Stop();
                Render(Step.Writing, "正在安装更新…", "已检测到 Cadence / Capture 退出。正在准备备份与替换，请勿关闭窗口…", "");
                worker.RunWorkerAsync();
            } catch (Exception ex) {
                poll.Stop();
                Render(Step.Failed, "无法开始升级", "未替换文件。请检查以下信息后重试。", ex.Message);
            }
        }

        void Installed(object sender, RunWorkerCompletedEventArgs e)
        {
            if (e.Error != null)
                Render(Step.Failed, "升级未完成", "请根据以下信息检查安装状态。", e.Error.Message);
            else
                Render(Step.Done, "升级成功", "个人设置已保留。原文件已备份至", (string)e.Result);
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            base.OnFormClosing(e);
            if (State == Step.Writing) e.Cancel = true;
            if (!e.Cancel) poll.Stop();
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) {
                poll.Dispose();
                worker.Dispose();
                if (normalFont != null) normalFont.Dispose();
                if (titleFont != null) titleFont.Dispose();
            }
            base.Dispose(disposing);
        }
    }
}
