param([string]$Out, [int]$Seconds = 900)
# Captures OutputDebugString messages (what DebugView shows) into a text file.
Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Text;
using System.Threading;
using System.Diagnostics;
using System.IO.MemoryMappedFiles;
public static class DbWin {
    public static void Run(string path, int seconds) {
        bool created;
        using (var ready = new EventWaitHandle(false, EventResetMode.AutoReset, "DBWIN_BUFFER_READY", out created))
        using (var data  = new EventWaitHandle(false, EventResetMode.AutoReset, "DBWIN_DATA_READY", out created))
        using (var mmf = MemoryMappedFile.CreateOrOpen("DBWIN_BUFFER", 4096))
        using (var view = mmf.CreateViewAccessor(0, 4096))
        using (var w = new StreamWriter(path, true, new UTF8Encoding(false))) {
            w.AutoFlush = true;
            w.WriteLine("== listening " + DateTime.Now);
            var end = DateTime.Now.AddSeconds(seconds);
            var buf = new byte[4092];
            while (DateTime.Now < end) {
                ready.Set();
                if (!data.WaitOne(1000)) continue;
                int pid = view.ReadInt32(0);
                view.ReadArray(4, buf, 0, buf.Length);
                int n = Array.IndexOf(buf, (byte)0); if (n < 0) n = buf.Length;
                string name = "?";
                try { name = Process.GetProcessById(pid).ProcessName; } catch {}
                if (name.StartsWith("SAO", StringComparison.OrdinalIgnoreCase) || name.StartsWith("NERv", StringComparison.OrdinalIgnoreCase))
                    w.WriteLine(DateTime.Now.ToString("HH:mm:ss.fff") + " [" + name + ":" + pid + "] " + Encoding.UTF8.GetString(buf, 0, n).TrimEnd());
            }
        }
    }
}
"@
[DbWin]::Run($Out, $Seconds)
