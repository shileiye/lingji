using System.Net;
using System.Net.Sockets;
using System.Text;

namespace Lingji.Windows;

/// <summary>
/// Tiny static HTTP server bound to 127.0.0.1. It serves the bundled Flutter Web build
/// to WebView2 from a secure localhost origin, which is required for microphone capture,
/// WebAssembly, AudioWorklet and Cache Storage.
/// </summary>
public sealed class LocalServer : IDisposable
{
    private readonly string _root;
    private readonly TcpListener _listener;
    private CancellationTokenSource? _cts;

    public string Root => _root;
    public string BaseUrl { get; }

    public LocalServer(string root, int port = 0)
    {
        _root = Path.GetFullPath(root);
        _listener = new TcpListener(IPAddress.Loopback, port);
        _listener.Start();
        var actualPort = ((IPEndPoint)_listener.LocalEndpoint).Port;
        BaseUrl = $"http://127.0.0.1:{actualPort}/";
    }

    public void Start()
    {
        _cts = new CancellationTokenSource();
        _ = Task.Run(() => AcceptLoopAsync(_cts.Token));
    }

    private async Task AcceptLoopAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested)
        {
            try
            {
                var client = await _listener.AcceptTcpClientAsync(ct).ConfigureAwait(false);
                _ = Task.Run(() => HandleClientAsync(client, ct), ct);
            }
            catch (OperationCanceledException)
            {
                break;
            }
            catch (ObjectDisposedException)
            {
                break;
            }
            catch (SocketException)
            {
                if (ct.IsCancellationRequested) break;
            }
        }
    }

    private async Task HandleClientAsync(TcpClient client, CancellationToken ct)
    {
        using (client)
        {
            try
            {
                client.ReceiveTimeout = 15000;
                client.SendTimeout = 60000;
                using var stream = client.GetStream();
                using var reader = new StreamReader(stream, Encoding.ASCII, false, 8192, leaveOpen: true);

                var requestLine = await reader.ReadLineAsync(ct).ConfigureAwait(false);
                if (string.IsNullOrWhiteSpace(requestLine)) return;
                var parts = requestLine.Split(' ', StringSplitOptions.RemoveEmptyEntries);
                if (parts.Length < 2) return;
                var method = parts[0].ToUpperInvariant();
                var target = parts[1];

                while (true)
                {
                    var line = await reader.ReadLineAsync(ct).ConfigureAwait(false);
                    if (string.IsNullOrEmpty(line)) break;
                }

                if (method != "GET" && method != "HEAD")
                {
                    await WriteTextAsync(stream, 405, "Method Not Allowed", "Method Not Allowed", method, ct).ConfigureAwait(false);
                    return;
                }

                var path = target;
                var query = path.IndexOf('?');
                if (query >= 0) path = path[..query];
                try
                {
                    path = Uri.UnescapeDataString(path);
                }
                catch
                {
                    // keep raw path
                }
                if (path == "/" || path.Length == 0) path = "/index.html";

                var relative = path.TrimStart('/').Replace('/', Path.DirectorySeparatorChar);
                var full = Path.GetFullPath(Path.Combine(_root, relative));
                var rootWithSep = _root.EndsWith(Path.DirectorySeparatorChar) ? _root : _root + Path.DirectorySeparatorChar;
                if (!full.StartsWith(rootWithSep, StringComparison.OrdinalIgnoreCase))
                {
                    await WriteTextAsync(stream, 403, "Forbidden", "Forbidden", method, ct).ConfigureAwait(false);
                    return;
                }

                if (!File.Exists(full))
                {
                    await WriteTextAsync(stream, 404, "Not Found", "Not Found", method, ct).ConfigureAwait(false);
                    return;
                }

                await using var fs = new FileStream(full, FileMode.Open, FileAccess.Read, FileShare.Read, 65536, useAsync: true);
                var header = $"HTTP/1.1 200 OK\r\nContent-Type: {MimeOf(full)}\r\nContent-Length: {fs.Length}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n";
                var headerBytes = Encoding.ASCII.GetBytes(header);
                await stream.WriteAsync(headerBytes, ct).ConfigureAwait(false);
                if (method != "HEAD")
                {
                    await fs.CopyToAsync(stream, 65536, ct).ConfigureAwait(false);
                }
                await stream.FlushAsync(ct).ConfigureAwait(false);
            }
            catch
            {
                // Broken pipe / aborted requests are normal when a WebView navigates or closes.
            }
        }
    }

    private static async Task WriteTextAsync(NetworkStream stream, int code, string reason, string body, string method, CancellationToken ct)
    {
        var bytes = Encoding.UTF8.GetBytes(body);
        var header = $"HTTP/1.1 {code} {reason}\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: {bytes.Length}\r\nConnection: close\r\n\r\n";
        await stream.WriteAsync(Encoding.ASCII.GetBytes(header), ct).ConfigureAwait(false);
        if (method != "HEAD") await stream.WriteAsync(bytes, ct).ConfigureAwait(false);
        await stream.FlushAsync(ct).ConfigureAwait(false);
    }

    private static string MimeOf(string path)
    {
        var p = path.ToLowerInvariant();
        if (p.EndsWith(".html") || p.EndsWith(".htm")) return "text/html; charset=utf-8";
        if (p.EndsWith(".js") || p.EndsWith(".mjs")) return "application/javascript; charset=utf-8";
        if (p.EndsWith(".json") || p.EndsWith(".map")) return "application/json; charset=utf-8";
        if (p.EndsWith(".wasm")) return "application/wasm";
        if (p.EndsWith(".css")) return "text/css; charset=utf-8";
        if (p.EndsWith(".ttf")) return "font/ttf";
        if (p.EndsWith(".otf")) return "font/otf";
        if (p.EndsWith(".woff2")) return "font/woff2";
        if (p.EndsWith(".svg")) return "image/svg+xml";
        if (p.EndsWith(".png")) return "image/png";
        if (p.EndsWith(".ico")) return "image/x-icon";
        if (p.EndsWith(".gz")) return "application/gzip";
        if (p.EndsWith(".txt")) return "text/plain; charset=utf-8";
        return "application/octet-stream";
    }

    public void Dispose()
    {
        try
        {
            _cts?.Cancel();
            _listener.Stop();
        }
        catch
        {
            // ignore shutdown errors
        }
        _cts?.Dispose();
    }
}
