// Offline WinForms smoke tests. Build with UpgradeDialog.cs and /main:UpgradeDialogTests.
// No Capture, network, installed files or real restart callback are used.
using System;
using System.Diagnostics;
using System.Drawing;
using System.Threading;
using System.Windows.Forms;
using Window = UpgradeDialog.Window;
using Step = UpgradeDialog.Step;

internal static class UpgradeDialogTests
{
    const string Backup = @"D:\模拟备份\OrCAD Quick Tools\20261230";
    static readonly Rectangle Area = new Rectangle(20, 32, 1200, 800);
    static int checks;
    static string snapshotDir;

    static void Check(bool ok, string what)
    {
        if (!ok) throw new Exception("FAILED " + what);
        checks++;
    }

    static void Wait(Func<bool> condition, string what)
    {
        Stopwatch watch = Stopwatch.StartNew();
        while (!condition() && watch.ElapsedMilliseconds < 6000) {
            Application.DoEvents();
            Thread.Sleep(10);
        }
        Check(condition(), what);
    }

    static void Snapshot(Window window, string name)
    {
        if (snapshotDir == null) return;
        using (var image = new Bitmap(window.Width, window.Height)) {
            window.DrawToBitmap(image, new Rectangle(Point.Empty, image.Size));
            image.Save(System.IO.Path.Combine(snapshotDir, name + ".png"), System.Drawing.Imaging.ImageFormat.Png);
        }
    }

    sealed class Simulation
    {
        internal int probes, writes, restarts;
        internal string checkedTargets, writtenTargets;
        internal bool closed, failProbe, failWrite, failRestart;
        internal ManualResetEvent gate;
        internal Window Open(params string[] problems)
        {
            string[] labels = { "Capture 16.6  ·  v0.32.0（当前）", "Capture 17.4  ·  v0.31.0" };
            Array.Resize(ref labels, problems.Length);
            var window = new Window("0.32.0", "0.33.0", "2026.12.30", labels, problems, Area,
                delegate(int[] ids) {
                    checkedTargets = string.Join(",", ids);
                    probes++;
                    if (failProbe) throw new Exception("无法检查退出状态");
                    return closed;
                },
                delegate(int[] ids) {
                    if (gate != null && !gate.WaitOne(3000)) throw new TimeoutException();
                    writtenTargets = string.Join(",", ids);
                    writes++;
                    if (failWrite) throw new Exception("模拟写入失败，已还原原文件。");
                    return Backup;
                },
                delegate {
                    restarts++;
                    if (failRestart) throw new Exception("无法打开程序");
                });
            window.Opacity = 0;
            window.ShowInTaskbar = false;
            window.Show();
            Application.DoEvents();
            return window;
        }
    }

    static void Selection()
    {
        var sim = new Simulation();
        using (Window w = sim.Open("", null)) {
            Check(w.State == Step.Choose && w.Choices[0].Checked && !w.Choices[1].Checked, "default current only");
            Check(w.Notice.Visible && w.Notice.Text.Contains("手动") && w.Notice.Text.Contains("关闭") && !w.Progress.Visible, "choose notice visible");
            Check(Math.Abs(w.Left + w.Width / 2 - (Area.Left + Area.Width / 2)) <= 1 &&
                  Math.Abs(w.Top + w.Height / 2 - (Area.Top + Area.Height / 2)) <= 1, "work area center");
            Snapshot(w, "choose");
            w.Choices[0].Checked = false;
            Check(!w.Confirm.Enabled && w.Dismiss.Enabled, "empty selection");
            w.Confirm.PerformClick();
            Check(w.State == Step.Choose, "empty blocked");
            w.Dismiss.PerformClick();
            Check(w.IsDisposed, "dismiss before confirmation");
        }
        using (Window w = sim.Open("无写入权限", "缺少文件")) {
            Check(!w.Choices[0].Enabled && !w.Choices[1].Enabled && !w.Confirm.Enabled, "all blocked");
            Check(w.Heading.Text.Contains("没有可升级") && w.Confirm.BackColor.R > 200, "blocked status visible");
            Check(!w.Notice.Visible && !w.Progress.Visible, "blocked hides notice and progress");
            Snapshot(w, "blocked");
            w.Dismiss.PerformClick();
            Check(w.IsDisposed && sim.probes + sim.writes + sim.restarts == 0, "blocked cancel safe");
        }
    }

    static void CancelWhileWaiting()
    {
        var sim = new Simulation();
        using (Window w = sim.Open("", "无写入权限")) {
            w.Confirm.PerformClick();
            Check(w.State == Step.Waiting && !w.Choices[0].Enabled && !w.Confirm.Visible, "choices frozen");
            Check(w.Heading.Text.Contains("手动关闭") && w.Notice.Visible && w.Progress.Visible, "waiting prompt and progress");
            Wait(delegate { return sim.probes > 0; }, "wait probe");
            Snapshot(w, "waiting");
            Check(sim.checkedTargets == "0" && w.Dismiss.Enabled, "wait selected only");
            w.Dismiss.PerformClick();
            sim.closed = true;
            Application.DoEvents();
            Check(w.IsDisposed && sim.writes == 0 && sim.restarts == 0, "cancel during wait");
        }
    }

    static void WriteBoth()
    {
        using (var gate = new ManualResetEvent(false)) {
            var sim = new Simulation { closed = true, gate = gate };
            using (Window w = sim.Open("", "")) {
                w.Choices[1].Checked = true;
                w.Confirm.PerformClick();
                Wait(delegate { return w.State == Step.Writing; }, "writing");
                Check(!w.Notice.Visible && w.Progress.Visible, "writing progress visible");
                w.Close();
                Check(!w.IsDisposed && !w.Dismiss.Enabled && !w.Confirm.Visible, "closing blocked while writing");
                gate.Set();
                Wait(delegate { return w.State == Step.Done; }, "write both complete");
                Check(!w.Notice.Visible && !w.Progress.Visible, "done hides notice and progress");
                Check(sim.checkedTargets == "0,1" && sim.writtenTargets == "0,1" &&
                      sim.writes == 1 && sim.probes == 1, "scope and exactly once");
                Check(w.Restart.Visible && w.Restart.Checked && sim.restarts == 0, "pending user restart");
                Check(w.Details.ReadOnly && w.Details.Text == Backup, "copyable backup directory");
                Snapshot(w, "success");
                w.Confirm.PerformClick();
                Check(w.IsDisposed && sim.restarts == 1, "confirmed restart");
            }
        }
    }

    static void NoRestart()
    {
        var sim = new Simulation { closed = true };
        using (Window w = sim.Open("无写入权限", "")) {
            Check(!w.Choices[0].Checked && !w.Choices[1].Checked && !w.Confirm.Enabled, "no implicit fallback");
            w.Choices[1].Checked = true;
            w.Confirm.PerformClick();
            Wait(delegate { return w.State == Step.Done; }, "other target complete");
            Check(!w.Restart.Visible && sim.checkedTargets == "1" && sim.writtenTargets == "1", "other target only");
            w.Confirm.PerformClick();
            Check(w.IsDisposed && sim.restarts == 0, "other target never restarts current");
        }
        foreach (bool close in new[] { true, false }) {
            using (Window w = sim.Open("")) {
                w.Confirm.PerformClick();
                Wait(delegate { return w.State == Step.Done; }, "single target complete");
                if (close) w.Close();
                else { w.Restart.Checked = false; w.Confirm.PerformClick(); }
                Check(w.IsDisposed && sim.restarts == 0, close ? "no restart on X" : "restart unchecked");
            }
        }
    }

    static void Errors()
    {
        var sim = new Simulation { closed = true, failProbe = true };
        using (Window w = sim.Open("")) {
            w.Confirm.PerformClick();
            Wait(delegate { return w.State == Step.Failed; }, "probe failure");
            Check(w.Details.Text.Contains("退出状态") && sim.writes == 0, "probe failure blocks write");
        }
        sim.failProbe = false;
        sim.failWrite = true;
        using (Window w = sim.Open("")) {
            w.Confirm.PerformClick();
            Wait(delegate { return w.State == Step.Failed; }, "write failure");
            Check(w.Details.Text.Contains("已还原") && !w.Confirm.Visible && !w.Restart.Visible && !w.Notice.Visible && !w.Progress.Visible, "restore message retained");
            Snapshot(w, "failure");
            w.Dismiss.PerformClick();
            Check(w.IsDisposed && sim.restarts == 0, "write failure closes safely");
        }
        sim.failWrite = false;
        sim.failRestart = true;
        using (Window w = sim.Open("")) {
            w.Confirm.PerformClick();
            Wait(delegate { return w.State == Step.Done; }, "before restart error");
            w.Confirm.PerformClick();
            Check(w.State == Step.Failed && w.Heading.Text.Contains("升级成功") && w.Details.Text.Contains(Backup) &&
                  w.Details.Text.Contains("无法打开") && !w.Confirm.Visible, "restart distinct from upgrade failure");
        }
    }

    static void DetailedWaitAndProgress()
    {
        bool closed = false;
        int seenPct = 0;
        using (var gate = new ManualResetEvent(false)) {
            string[] labels = { "Capture 16.6  ·  v0.44.0（当前）" };
            string[] problems = { "" };
            using (var w = new Window("0.44.0", "0.44.1", "2026.12.31", labels, problems, Area,
                delegate { return closed; },
                null,
                delegate {},
                delegate { return closed ? new string[0] : new[] { "Capture 16.6", "OrCADWheelZoom.exe (Capture 16.6)" }; },
                delegate(int[] ids, Action<int, string> report) {
                    report(25, "正在备份原有插件文件…");
                    if (!gate.WaitOne(3000)) throw new TimeoutException();
                    report(95, "正在进行完整性回读校验…");
                    return Backup;
                })) {
                w.Opacity = 0;
                w.ShowInTaskbar = false;
                w.Show();
                Application.DoEvents();
                w.Confirm.PerformClick();
                Wait(delegate {
                    foreach (Control c in w.Controls[0].Controls) {
                        var l = c as Label;
                        if (l != null && l.Text.Contains("Capture 16.6") && l.Text.Contains("仍在运行")) return true;
                    }
                    return false;
                }, "specific blocking process name shown");
                closed = true;
                Wait(delegate {
                    if (w.State == Step.Writing && w.Progress.Style == ProgressBarStyle.Continuous && w.Progress.Value >= 25) {
                        seenPct = w.Progress.Value;
                        return true;
                    }
                    return false;
                }, "continuous stage progress shown");
                Check(seenPct == 25, "reported stage percentage");
                gate.Set();
                Wait(delegate { return w.State == Step.Done; }, "staged install finished");
                Check(!w.Progress.Visible, "progress hidden after completion");
            }
        }
    }

    [STAThread] static int Main(string[] args)
    {
        if (args.Length == 1) snapshotDir = args[0];
        Application.EnableVisualStyles();
        try {
            Selection();
            CancelWhileWaiting();
            WriteBoth();
            NoRestart();
            Errors();
            DetailedWaitAndProgress();
            Console.WriteLine("UpgradeDialogTests PASS " + checks);
            return 0;
        } catch (Exception ex) {
            Console.Error.WriteLine(ex);
            return 1;
        }
    }
}
