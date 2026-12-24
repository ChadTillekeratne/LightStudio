using System.Diagnostics;
using System.Text.Json;
using System.Runtime.InteropServices.WindowsRuntime;
using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.Advertisement;
using Windows.Devices.Bluetooth.GenericAttributeProfile;

sealed class Radio(Form owner, Action<string> status, Action<JsonElement> reading) : IDisposable
{
    static Guid Id(string n) => Guid.Parse($"0000{n}-0000-1000-8000-00805f9b34fb");
    static readonly string Cache = Path.Combine(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Amaran Mini"), "device.txt");
    readonly System.Windows.Forms.Timer timer = new() { Interval = 2000 };
    BluetoothLEAdvertisementWatcher? watcher;
    BluetoothLEDevice? device;
    GattDeviceService? service;
    GattCharacteristic? writer, reader;
    Process? helper;
    int session, attempts;
    long last;
    bool scanning, live, writing, ready;
    readonly Queue<byte[]> queue = new();
    readonly List<byte> frame = new();
    int mtu = 20;
    string? joining;
    public void Pair(ulong address, string name)
    {
        CloseLink(); joining = name; last = Environment.TickCount64; _ = Connect(address, session);
    }
    void EndPair()
    {
        joining = null; Send(new { cancelPair = true }); CloseLink(); last = Environment.TickCount64 - 10500;
    }


    void Ui(Action action)
    {
        if (owner.IsHandleCreated && !owner.IsDisposed)
        {
            try { owner.BeginInvoke(action); } catch (InvalidOperationException) { }
        }
    }
    public void Start(string? file = null)
    {
        CloseLink();
        StopHelper();
        ready = false;
        var config = new ProcessStartInfo(Path.Combine(AppContext.BaseDirectory, "node.exe"))
        {
            CreateNoWindow = true,
            UseShellExecute = false,
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            WorkingDirectory = AppContext.BaseDirectory
        };
        config.ArgumentList.Add("--experimental-strip-types");
        config.ArgumentList.Add(Path.Combine(AppContext.BaseDirectory, "Mesh", "link.mjs"));
        if (file != null) config.ArgumentList.Add(file);
        var p = helper = new Process { StartInfo = config };
        p.OutputDataReceived += (sender, e) => Ui(() =>
        {
            if (helper != p) return;
            if (e.Data == null)
            {
                CloseLink(); ready = false;
                status("Import pairing or retry");
                return;
            }
            var m = JsonSerializer.Deserialize<JsonElement>(e.Data);
            if (m.TryGetProperty("devices", out var devices))
            {
                reading(m);
                if (!ready && devices.GetArrayLength() > 0) { ready = true; Retry(); }
                return;
            }
            if (m.TryGetProperty("pairWrite", out var bytes)) { if (joining != null && writer != null) Enqueue(bytes.GetBytesFromBase64()); return; }
            if (m.TryGetProperty("pairDone", out _) || m.TryGetProperty("pairError", out _))
            {
                EndPair(); reading(m); return;
            }
            if (m.TryGetProperty("transferID", out _) || m.TryGetProperty("setupStatus", out _)) { reading(m); return; }
            if (m.TryGetProperty("setup", out _)) { status("Import your amaran.db to begin"); return; }
            if (m.TryGetProperty("ready", out _)) { ready = true; Retry(); return; }
            if (m.TryGetProperty("match", out var id) && scanning && ulong.TryParse(id.GetString(), out var addr))
            {
                _ = Connect(addr, session); return;
            }
            if (writer == null) return;
            if (m.TryGetProperty("write", out var w)) Enqueue(w.GetBytesFromBase64());
            if (m.TryGetProperty("status", out var t) && !live) status(t.GetString()!);
            if (m.TryGetProperty("on", out var on))
            {
                if (!live && device != null) File.WriteAllText(Cache, device.BluetoothAddress.ToString());
                live = true; attempts = 0; last = Environment.TickCount64;
                reading(m);
            }
        });
        p.Start(); p.BeginOutputReadLine();
        timer.Tick -= Tick; timer.Tick += Tick; timer.Start();
    }
    public void Send(object message)
    {
        try { if (helper is { HasExited: false }) helper.StandardInput.WriteLine(JsonSerializer.Serialize(message)); }
        catch (IOException) { }
    }
    void Tick(object? sender, EventArgs e)
    {
        if (joining != null)
        {
            if (Environment.TickCount64 - last > 60000) { EndPair(); status("Pairing timed out"); }
            return;
        }
        if (!ready) return;
        if (Environment.TickCount64 - last > 12000) Search();
        else if (writer != null) Send(new { poll = true });
    }
    public void Retry()
    {
        if (joining != null) return;
        attempts = 0;
        if (!ready) Start(); else Search();
    }
    void Search()
    {
        CloseLink();
        last = Environment.TickCount64;
        attempts++;
        if (attempts % 2 == 1 && File.Exists(Cache) && ulong.TryParse(File.ReadAllText(Cache), out var address))
        {
            _ = Connect(address, session); return;
        }
        status(attempts == 1 ? "Looking for Verge Max" : "No signal · Retrying automatically");
        try
        {
            var scan = watcher = new BluetoothLEAdvertisementWatcher { ScanningMode = BluetoothLEScanningMode.Active };
            scanning = true;
            scan.Received += (s, a) =>
            {
                foreach (var section in a.Advertisement.GetSectionsByType(0x16))
                {
                    var b = section.Data.ToArray();
                    if (b.Length < 3 || b[0] != 0x28 || b[1] != 0x18) continue;
                    var id = a.BluetoothAddress.ToString();
                    Ui(() => { if (watcher == s && scanning) Send(new { id, ad = Convert.ToBase64String(b[2..]) }); });
                }
            };
            scan.Stopped += (s, a) => Ui(() => { if (watcher == s && scanning) status("Check Bluetooth · Retrying"); });
            scan.Start();
        }
        catch { status("Bluetooth unavailable · Retrying"); }
    }
    async Task Connect(ulong address, int token)
    {
        scanning = false; watcher?.Stop(); watcher = null;
        status("Connecting to Verge Max");
        last = Environment.TickCount64;
        try
        {
            var d = await BluetoothLEDevice.FromBluetoothAddressAsync(address);
            if (token != session) { d?.Dispose(); return; }
            device = d ?? throw new IOException();
            var list = await d.GetGattServicesForUuidAsync(Id(joining == null ? "1828" : "1827"), BluetoothCacheMode.Uncached);
            if (token != session) { foreach (var svc in list.Services) svc.Dispose(); return; }
            service = list.Services.First();
            var chars = await service.GetCharacteristicsAsync(BluetoothCacheMode.Uncached);
            if (token != session) return;
            writer = chars.Characteristics.First(c => c.Uuid == Id(joining == null ? "2add" : "2adb"));
            reader = chars.Characteristics.First(c => c.Uuid == Id(joining == null ? "2ade" : "2adc"));
            mtu = Math.Max(20, service.Session.MaxPduSize - 3);
            reader.ValueChanged += (s, a) =>
            {
                var data = a.CharacteristicValue.ToArray();
                Ui(() => { if (token == session) Receive(data); });
            };
            var result = await reader.WriteClientCharacteristicConfigurationDescriptorAsync(GattClientCharacteristicConfigurationDescriptorValue.Notify);
            if (token != session) return;
            if (result != GattCommunicationStatus.Success) throw new IOException();
            if (joining != null) Send(new { beginPair = joining }); else if (!live) status("Waiting for mesh beacon");
        }
        catch { if (token == session) Fail(); }
    }
    void Fail()
    {
        if (joining != null) { EndPair(); status("Pairing failed"); return; }
        CloseLink(); status("Connection lost · Retrying");
        last = Environment.TickCount64 - 9500;
    }
    void Receive(byte[] data)
    {
        if (data.Length == 0) return;
        int sar = data[0] >> 6;
        if (sar < 2) { frame.Clear(); frame.Add((byte)(data[0] & 63)); }
        if (frame.Count == 0 || frame.Count + data.Length > 512) { frame.Clear(); return; }
        frame.AddRange(data[1..]);
        if (sar == 0 || sar == 3) { if (joining != null) { if (frame[0] == 3) Send(new { pairRx = Convert.ToBase64String(frame.Skip(1).ToArray()) }); } else Send(new { rx = Convert.ToBase64String(frame.ToArray()) }); frame.Clear(); }
    }
    void Enqueue(byte[] data)
    {
        for (int i = 1; i < data.Length; i += mtu - 1)
        {
            int n = Math.Min(mtu - 1, data.Length - i);
            int sar = i == 1 ? (i + n == data.Length ? 0 : 1) : (i + n == data.Length ? 3 : 2);
            var packet = new byte[n + 1]; packet[0] = (byte)(data[0] | (sar << 6));
            Array.Copy(data, i, packet, 1, n); queue.Enqueue(packet);
        }
        if (!writing) _ = Drain(session);
    }
    async Task Drain(int token)
    {
        writing = true;
        try
        {
            while (token == session && queue.TryDequeue(out var bytes))
            {
                var result = await writer!.WriteValueAsync(bytes.AsBuffer(), GattWriteOption.WriteWithoutResponse);
                if (result != GattCommunicationStatus.Success) throw new IOException();
            }
        }
        catch { if (token == session) Fail(); }
        finally { if (token == session) writing = false; }
    }
    void CloseLink()
    {
        session++; live = scanning = writing = false;
        watcher?.Stop(); watcher = null;
        reader = writer = null; service?.Dispose(); service = null; device?.Dispose(); device = null;
        frame.Clear(); queue.Clear(); Send(new { reset = true });
    }
    void StopHelper()
    {
        var process = helper;
        helper = null;
        if (process == null) return;
        try { process.StandardInput.Close(); } catch (IOException) { }
        process.Dispose();
    }
    public void Dispose()
    {
        timer.Dispose(); CloseLink(); StopHelper();
    }
}
