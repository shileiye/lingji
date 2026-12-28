package com.lingji.app;

import android.content.res.AssetManager;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Minimal HTTP/1.1 static server on 127.0.0.1 that serves the Flutter Web build bundled in
 * assets/www. A localhost origin is a secure context, which Android WebView requires for
 * getUserMedia (microphone), WebAssembly, AudioWorklet and Cache Storage.
 */
public final class LocalServer {
    private final AssetManager assets;
    private final String root;
    private final ServerSocket socket;
    private final ExecutorService executor = Executors.newCachedThreadPool();
    private volatile boolean running;
    private Thread acceptThread;

    public LocalServer(AssetManager assets, String root) throws IOException {
        this.assets = assets;
        this.root = root;
        this.socket = new ServerSocket();
        this.socket.setReuseAddress(true);
        this.socket.bind(new InetSocketAddress(InetAddress.getByName("127.0.0.1"), 0));
    }

    public String getBaseUrl() {
        return "http://127.0.0.1:" + socket.getLocalPort() + "/";
    }

    public void start() {
        running = true;
        acceptThread = new Thread(() -> {
            while (running) {
                try {
                    final Socket client = socket.accept();
                    executor.execute(() -> handle(client));
                } catch (IOException e) {
                    if (running) {
                        // Transient accept error: keep serving.
                    }
                }
            }
        }, "lingji-http");
        acceptThread.setDaemon(true);
        acceptThread.start();
    }

    public void stop() {
        running = false;
        try {
            socket.close();
        } catch (IOException ignored) {
        }
        executor.shutdownNow();
    }

    private void handle(Socket client) {
        try (Socket s = client) {
            s.setSoTimeout(15000);
            InputStream in = new BufferedInputStream(s.getInputStream());
            String requestLine = readLine(in);
            if (requestLine == null || requestLine.isEmpty()) return;
            String[] parts = requestLine.split(" ");
            if (parts.length < 2) return;
            String method = parts[0].toUpperCase(Locale.ROOT);
            String target = parts[1];

            // Drain request headers.
            while (true) {
                String line = readLine(in);
                if (line == null || line.isEmpty()) break;
            }

            OutputStream out = s.getOutputStream();
            if (!"GET".equals(method) && !"HEAD".equals(method)) {
                respondText(out, 405, "Method Not Allowed", "Method Not Allowed", method);
                return;
            }

            String path = target;
            int scheme = path.indexOf("://");
            if (scheme >= 0) {
                int slash = path.indexOf('/', scheme + 3);
                path = slash >= 0 ? path.substring(slash) : "/";
            }
            int q = path.indexOf('?');
            if (q >= 0) path = path.substring(0, q);
            try {
                path = URLDecoder.decode(path, "UTF-8");
            } catch (Exception ignored) {
            }
            if (path.isEmpty() || "/".equals(path)) path = "/index.html";
            if (path.contains("..")) {
                respondText(out, 403, "Forbidden", "Forbidden", method);
                return;
            }

            byte[] body;
            try {
                body = readAsset(root + path);
            } catch (IOException e) {
                // AAPT2 transparently decompresses already-gzipped assets and drops the ".gz"
                // suffix (e.g. zh.tzf.gz becomes zh.tzf). Serve the uncompressed file for the
                // original URL; the engine's gunzip() passes non-gzip bytes through unchanged.
                if (path.endsWith(".gz")) {
                    try {
                        body = readAsset(root + path.substring(0, path.length() - 3));
                    } catch (IOException e2) {
                        respondText(out, 404, "Not Found", "Not Found", method);
                        return;
                    }
                } else {
                    respondText(out, 404, "Not Found", "Not Found", method);
                    return;
                }
            }

            String head = "HTTP/1.1 200 OK\r\n"
                    + "Content-Type: " + mimeOf(path) + "\r\n"
                    + "Content-Length: " + body.length + "\r\n"
                    + "Cache-Control: no-store\r\n"
                    + "Connection: close\r\n\r\n";
            out.write(head.getBytes(StandardCharsets.US_ASCII));
            if (!"HEAD".equals(method)) out.write(body);
            out.flush();
        } catch (Exception ignored) {
            // Client disconnects and WebView navigations abort requests routinely.
        }
    }

    private byte[] readAsset(String path) throws IOException {
        try (InputStream is = assets.open(path)) {
            ByteArrayOutputStream bos = new ByteArrayOutputStream(Math.max(8192, is.available()));
            byte[] buf = new byte[65536];
            int n;
            while ((n = is.read(buf)) > 0) {
                bos.write(buf, 0, n);
            }
            return bos.toByteArray();
        }
    }

    private static void respondText(OutputStream out, int code, String reason, String body, String method) throws IOException {
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        String head = "HTTP/1.1 " + code + " " + reason + "\r\n"
                + "Content-Type: text/plain; charset=utf-8\r\n"
                + "Content-Length: " + bytes.length + "\r\n"
                + "Connection: close\r\n\r\n";
        out.write(head.getBytes(StandardCharsets.US_ASCII));
        if (!"HEAD".equals(method)) out.write(bytes);
        out.flush();
    }

    private static String readLine(InputStream in) throws IOException {
        ByteArrayOutputStream b = new ByteArrayOutputStream();
        int c;
        while ((c = in.read()) != -1) {
            if (c == '\n') break;
            if (c != '\r') b.write(c);
            if (b.size() > 16384) break;
        }
        if (c == -1 && b.size() == 0) return null;
        return b.toString("UTF-8");
    }

    private static String mimeOf(String path) {
        String p = path.toLowerCase(Locale.ROOT);
        if (p.endsWith(".html") || p.endsWith(".htm")) return "text/html; charset=utf-8";
        if (p.endsWith(".js") || p.endsWith(".mjs")) return "application/javascript; charset=utf-8";
        if (p.endsWith(".json") || p.endsWith(".map")) return "application/json; charset=utf-8";
        if (p.endsWith(".wasm")) return "application/wasm";
        if (p.endsWith(".css")) return "text/css; charset=utf-8";
        if (p.endsWith(".ttf")) return "font/ttf";
        if (p.endsWith(".otf")) return "font/otf";
        if (p.endsWith(".woff2")) return "font/woff2";
        if (p.endsWith(".svg")) return "image/svg+xml";
        if (p.endsWith(".png")) return "image/png";
        if (p.endsWith(".ico")) return "image/x-icon";
        if (p.endsWith(".gz")) return "application/gzip";
        if (p.endsWith(".txt")) return "text/plain; charset=utf-8";
        return "application/octet-stream";
    }
}
