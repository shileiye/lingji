using System;
using System.IO;
using System.Threading;

namespace Lingji.Windows;

internal static class Program
{
    [STAThread]
    private static void Main(string[] args)
    {
        // Headless static-server mode, handy for smoke tests and local debugging:
        //   Lingji.exe --serve 8090
        if (args.Length >= 1 && string.Equals(args[0], "--serve", StringComparison.OrdinalIgnoreCase))
        {
            var root = Path.Combine(AppContext.BaseDirectory, "wwwroot");
            var port = args.Length >= 2 && int.TryParse(args[1], out var parsed) ? parsed : 8090;
            using var server = new LocalServer(root, port);
            server.Start();
            Console.WriteLine($"Serving {root} at {server.BaseUrl}");
            Console.Out.Flush();
            using var wait = new ManualResetEventSlim(false);
            Console.CancelKeyPress += (_, e) =>
            {
                e.Cancel = true;
                wait.Set();
            };
            AppDomain.CurrentDomain.ProcessExit += (_, _) => wait.Set();
            wait.Wait();
            return;
        }

        ApplicationConfiguration.Initialize();
        Application.Run(new MainForm());
    }
}
