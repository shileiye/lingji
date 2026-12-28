using System.Diagnostics;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace Lingji.Windows;

public sealed class MainForm : Form
{
    private static readonly Color Pine = Color.FromArgb(0x1F, 0x2E, 0x29);
    private readonly WebView2 _webView;
    private LocalServer? _server;

    public MainForm()
    {
        Text = "聆记 · 把会议听成文字";
        Width = 1400;
        Height = 900;
        MinimumSize = new Size(960, 640);
        StartPosition = FormStartPosition.CenterScreen;
        BackColor = Pine;
        AutoScaleMode = AutoScaleMode.Dpi;

        _webView = new WebView2
        {
            Dock = DockStyle.Fill,
            DefaultBackgroundColor = Pine,
        };
        Controls.Add(_webView);

        Load += async (_, _) => await InitializeWebViewAsync();
        FormClosed += (_, _) =>
        {
            _server?.Dispose();
            _server = null;
        };
    }

    private async Task InitializeWebViewAsync()
    {
        var wwwroot = Path.Combine(AppContext.BaseDirectory, "wwwroot");
        if (!File.Exists(Path.Combine(wwwroot, "index.html")))
        {
            MessageBox.Show(
                "找不到内置的网页资源（wwwroot/index.html）。\n请重新下载完整的 Windows 发行包。",
                "聆记",
                MessageBoxButtons.OK,
                MessageBoxIcon.Error);
            Close();
            return;
        }

        try
        {
            _server = new LocalServer(wwwroot);
            _server.Start();

            var userData = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Lingji",
                "WebView2");
            Directory.CreateDirectory(userData);

            var environment = await CoreWebView2Environment.CreateAsync(null, userData);
            await _webView.EnsureCoreWebView2Async(environment);

            var core = _webView.CoreWebView2;
            core.Settings.AreDevToolsEnabled = false;
            core.Settings.AreDefaultContextMenusEnabled = true;
            core.Settings.IsStatusBarEnabled = false;
            core.Settings.AreBrowserAcceleratorKeysEnabled = true;
            core.Settings.IsZoomControlEnabled = true;

            // Local-only microphone access for meeting recording; everything else is denied.
            core.PermissionRequested += (_, e) =>
            {
                e.State = e.PermissionKind == CoreWebView2PermissionKind.Microphone
                    ? CoreWebView2PermissionState.Allow
                    : CoreWebView2PermissionState.Deny;
            };

            core.NewWindowRequested += (_, e) =>
            {
                e.Handled = true;
                try
                {
                    Process.Start(new ProcessStartInfo(e.Uri) { UseShellExecute = true });
                }
                catch
                {
                    // ignore external launch failures
                }
            };

            core.NavigationCompleted += (_, e) =>
            {
                if (!e.IsSuccess)
                {
                    MessageBox.Show(
                        $"页面加载失败（{e.WebErrorStatus}）。\n请重新打开聆记，或重新下载发行包。",
                        "聆记",
                        MessageBoxButtons.OK,
                        MessageBoxIcon.Warning);
                }
            };

            core.Navigate(_server.BaseUrl);
        }
        catch (WebView2RuntimeNotFoundException)
        {
            MessageBox.Show(
                "未检测到 Microsoft Edge WebView2 运行时。\n请安装 WebView2 Runtime 后重新打开聆记：\nhttps://developer.microsoft.com/microsoft-edge/webview2/",
                "聆记",
                MessageBoxButtons.OK,
                MessageBoxIcon.Information);
            Close();
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                "启动失败：" + ex.Message,
                "聆记",
                MessageBoxButtons.OK,
                MessageBoxIcon.Error);
            Close();
        }
    }
}
