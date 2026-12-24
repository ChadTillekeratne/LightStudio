using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.Advertisement;
using Windows.Devices.Bluetooth.GenericAttributeProfile;
using System.Runtime.InteropServices.WindowsRuntime;

sealed class Discovery(Form owner, Action<ulong> found, Action<string> status, Action<ulong, string> unpaired) : IDisposable
{
    readonly BluetoothLEAdvertisementWatcher scan = new() { ScanningMode = BluetoothLEScanningMode.Active };
    bool closed;
    public void Dispose()
    {
        closed = true;
        if (scan.Status == BluetoothLEAdvertisementWatcherStatus.Started) scan.Stop();
    }
    public void Start()
    {
        status("Looking for TL60 RGB");
        scan.Received += (_, e) =>
        {
            var name = e.Advertisement.LocalName.ToUpperInvariant();
            if (e.Advertisement.ServiceUuids.Contains(Guid.Parse("00001827-0000-1000-8000-00805f9b34fb")) ||
                e.Advertisement.GetSectionsByType(0x16).Any(section => section.Data.ToArray() is [0x27, 0x18, ..]))
            {
                var addr = e.BluetoothAddress;
                Post(() => unpaired(addr, string.IsNullOrEmpty(name) ? "Mesh " + addr.ToString("X12")[8..] : name));
            }
            if (!name.Contains("TL60") && !name.Contains("20210036") && !name.Contains("20230064")) return;
            var address = e.BluetoothAddress;
            Post(() => { found(address); });
        };
        scan.Stopped += (_, _) => Post(() => { status("Check Bluetooth and reconnect"); });
        try { scan.Start(); } catch { status("Bluetooth unavailable"); }
    }
    void Post(Action action)
    {
        try { owner.BeginInvoke(new Action(() => { if (!closed) action(); })); }
        catch (InvalidOperationException) { }
    }
}

sealed class Tube(Form owner, Action<string> status, Action ready) : IDisposable
{
    BluetoothLEDevice? device;
    GattDeviceService? service;
    GattCharacteristic? writer;
    readonly Queue<byte[]> pending = new();
    bool busy, closed;

    void Post(Action action)
    {
        try { owner.BeginInvoke(new Action(() => { if (!closed) action(); })); }
        catch (InvalidOperationException) { }
    }
    public async Task Connect(ulong address)
    {

        status("Connecting to TL60");
        try
        {
            var d = await BluetoothLEDevice.FromBluetoothAddressAsync(address);
            if (closed) { d?.Dispose(); return; }
            device = d ?? throw new IOException();
            var list = await d.GetGattServicesForUuidAsync(new Guid("69400001-B5A3-F393-E0A9-E50E24DCCA99"), BluetoothCacheMode.Uncached);
            if (closed) { foreach (var svc in list.Services) svc.Dispose(); return; }
            service = list.Services.First();
            var chars = await service.GetCharacteristicsForUuidAsync(new Guid("69400002-B5A3-F393-E0A9-E50E24DCCA99"));
            if (closed) return;
            writer = chars.Characteristics.First();
            d.ConnectionStatusChanged += (sender, _) => Post(() =>
            {
                if (sender.ConnectionStatus == BluetoothConnectionStatus.Disconnected) Fail();
            });
            ready();
        }
        catch { Fail(); }
    }
    void Fail()
    {
        if (closed) return;
        Dispose();
        status("TL60 lost · Reconnect");
    }
    public async void Send(byte[] packet)
    {
        if (writer == null) return;
        pending.Enqueue(packet);
        if (busy) return;
        busy = true;
        try
        {
            var mode = writer.CharacteristicProperties.HasFlag(GattCharacteristicProperties.WriteWithoutResponse)
                ? GattWriteOption.WriteWithoutResponse : GattWriteOption.WriteWithResponse;
            while (!closed && pending.TryDequeue(out var data))
            {
                if (await writer.WriteValueAsync(data.AsBuffer(), mode) != GattCommunicationStatus.Success)
                    throw new IOException();
                await Task.Delay(80);
            }
        }
        catch { Fail(); }
        finally { busy = false; }
    }
    public void Dispose()
    {
        if (closed) return;
        closed = true;

        writer = null;
        service?.Dispose();
        device?.Dispose();
    }
}
