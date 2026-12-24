using System.Net;
using System.Net.Sockets;
using System.Text.Json;
using System.Text.Json.Nodes;
using Windows.Devices.Enumeration;
using Windows.Security.Cryptography;
using Windows.Security.Cryptography.DataProtection;
using System.Text;

sealed partial class PanelApp
{
    readonly Dictionary<ulong, Dictionary<string, Color[]>> catalogs = new();
    readonly Dictionary<ulong, (int low, int high)> ranges = new();
    Dictionary<string, Color[]> Catalog(Light l) => catalogs.GetValueOrDefault(l.Address) ?? new();
    readonly HttpClient http = new(new HttpClientHandler { AllowAutoRedirect = false, UseProxy = false }) { Timeout = TimeSpan.FromSeconds(5) };
    readonly Dictionary<ulong, Task> requests = new();
    readonly Dictionary<string, Light> nearby = new();
    readonly System.Windows.Forms.Timer polling = new() { Interval = 12000 };
    UdpClient? udp;
    readonly Dictionary<ulong, DateTime> seen = new();
    string lanNote = "Enable LAN control on Govee. Hold Nanoleaf power until its LEDs flash before pairing.";
    static bool Local(string? text)
    {
        if (!IPAddress.TryParse(text, out var ip) || ip.AddressFamily != AddressFamily.InterNetwork) return false;
        var b = ip.GetAddressBytes();
        return b[0] == 10 || b[0] == 192 && b[1] == 168 || b[0] == 172 && b[1] >= 16 && b[1] < 32;
    }
    static ulong NewId() => (ulong)Random.Shared.NextInt64() | 1UL << 63;
    static string KeyFile(Light l) => Path.Combine(Home, l.Address + ".key");
    async Task<string> Token(Light l)
    {
        var bytes = await File.ReadAllBytesAsync(KeyFile(l));
        var buffer = await new DataProtectionProvider().UnprotectAsync(CryptographicBuffer.CreateFromByteArray(bytes));
        return CryptographicBuffer.ConvertBinaryToString(BinaryStringEncoding.Utf8, buffer);
    }
    async Task<JsonNode> Api(Light l, string path, object? payload = null, bool pair = false)
    {
        if (!Local(l.Host)) throw new IOException();
        var url = "http://" + l.Host + ":16021/api/v1/" + (pair ? "new" : Uri.EscapeDataString(await Token(l)) + path);
        using var req = new HttpRequestMessage(pair ? HttpMethod.Post : payload == null ? HttpMethod.Get : HttpMethod.Put, url);
        if (payload != null) req.Content = new StringContent(JsonSerializer.Serialize(payload), Encoding.UTF8, "application/json");
        using var response = await http.SendAsync(req);
        response.EnsureSuccessStatusCode();
        string text = await response.Content.ReadAsStringAsync();
        if (path == "/effects/select") return JsonValue.Create(text.Trim().Trim('"'))!;
        return string.IsNullOrWhiteSpace(text) ? new JsonObject() : JsonNode.Parse(text) ?? new JsonObject();
    }
    async Task PairLeaf(Light l)
    {
        try
        {
            var reply = await Api(l, "", pair: true);
            string token = reply["auth_token"]!.GetValue<string>();
            if (token.Length is < 1 or > 256 || token.Any(c => !char.IsAsciiLetterOrDigit(c) && c != '-' && c != '_')) throw new IOException();
            var data = await new DataProtectionProvider("LOCAL=user").ProtectAsync(CryptographicBuffer.ConvertStringToBinary(token, BinaryStringEncoding.Utf8));
            CryptographicBuffer.CopyToByteArray(data, out var bytes);
            await File.WriteAllBytesAsync(KeyFile(l), bytes);
            if (!library.Lights.Contains(l)) library.Lights.Add(l);
            nearby.Remove(l.Host!); Save(); QueueLan(l, null, null, true); Render(true);
        }
        catch { lanNote = "Pairing failed. Check LAN access, hold power, then retry."; if (managing) Render(true); }
    }
    async Task LoadCatalog(Light l, JsonNode info)
    {
        var result = new Dictionary<string, Color[]>();
        if (info["effects"]?["effectsList"] is JsonArray list)
            foreach (var n in list) if (n != null) result[n.ToString()] = [];
        try
        {
            var response = await Api(l, "/effects", new { write = new { command = "requestAll" } });
            foreach (var anim in response["animations"]!.AsArray())
            {
                if (anim?["animName"] is not JsonNode name) continue;
                var colors = new List<Color>();
                if (anim["hexPalette"] is JsonArray palette) foreach (var entry in palette)
                    {
                        var hex = entry?.ToString().TrimStart('#');
                        if (hex?.Length == 6 && int.TryParse(hex, System.Globalization.NumberStyles.HexNumber, null, out int rgb))
                            colors.Add(Color.FromArgb(rgb >> 16, (rgb >> 8) & 255, rgb & 255));
                    }
                result[name.ToString()] = colors.ToArray();
            }
        }
        catch { if (result.Count == 0 && catalogs.ContainsKey(l.Address)) return; }
        catalogs[l.Address] = result;
    }
    void QueueLan(Light l, Look? value, bool? on, bool refresh = false)
    {
        var previous = requests.GetValueOrDefault(l.Address) ?? Task.CompletedTask;
        requests[l.Address] = Run();
        async Task Run()
        {
            try
            {
                await previous;
                if (IsDisposed || !library.Lights.Contains(l)) return;
                if (l.Kind == "Govee")
                {
                    if (on.HasValue) Govee(l.Host!, "turn", new { value = on.Value ? 1 : 0 });
                    if (value != null)
                    {
                        var c = value.Mode == 1 ? Wheel.Swatch(value.Hue, value.Sat) : Color.Black;
                        Govee(l.Host!, "colorwc", new { color = new { r = c.R, g = c.G, b = c.B }, colorTemInKelvin = value.Mode == 1 ? 0 : Math.Clamp(value.Temp, 2000, 9000) });
                        Govee(l.Host!, "brightness", new { value = Math.Max(1, value.Brightness) });
                    }
                    else if (!on.HasValue) Govee(l.Host!, "devStatus", new { });
                    return;
                }
                if (on.HasValue) await Api(l, "/state", new { on = new { value = on.Value } });
                if (value != null)
                {
                    if (value.Mode == 3)
                    {
                        if (value.Native != null && on == true)
                        {
                            await Task.Delay(250); await Api(l, "/effects", new { select = value.Native }); await Task.Delay(200);
                        }
                        await Api(l, "/state", new { brightness = new { value = Math.Max(1, value.Brightness) } });
                    }
                    else
                    {
                        var range = ranges.GetValueOrDefault(l.Address, (1200, 6500));
                        var fields = new Dictionary<string, object> { { "brightness", new { value = Math.Max(1, value.Brightness) } } };
                        if (value.Mode == 1)
                        {
                            fields["hue"] = new { value = value.Hue % 360 }; fields["sat"] = new { value = value.Sat };
                        }
                        else fields["ct"] = new { value = Math.Clamp(value.Temp, range.Item1, range.Item2) };
                        await Api(l, "/state", fields);
                    }
                }
                if (value != null || on.HasValue) return;
                var info = await Api(l, "/");
                var s = info["state"]!;
                int ReadField(string field, int fallback) => s[field]?["value"]?.GetValue<int>() ?? fallback;
                ranges[l.Address] = (s["ct"]?["min"]?.GetValue<int>() ?? 1200, s["ct"]?["max"]?.GetValue<int>() ?? 6500);
                bool reload = refresh || !catalogs.ContainsKey(l.Address);
                if (reload) await LoadCatalog(l, info);
                var mode = s["colorMode"]?.ToString();
                string? native = info["effects"]?["select"]?.ToString();
                if (mode == "effect" && native == null) try { native = (await Api(l, "/effects/select")).ToString(); } catch { }
                var v = new Look(ReadField("brightness", 25), ReadField("ct", 4500), Mode: mode == "effect" ? 3 : mode == "hs" ? 1 : 0, Hue: ReadField("hue", 0), Sat: ReadField("sat", 100), Native: native);
                LanState(l, v, s["on"]!["value"]!.GetValue<bool>(), reload);
            }
            catch { if (!IsDisposed) Status(l.Address, "Check LAN access or pair again"); }
        }
    }
    void LanState(Light l, Look v, bool on, bool refresh = false)
    {
        if (IsDisposed || !library.Lights.Contains(l)) return;
        bool first = online.Add(l.Address); seen[l.Address] = DateTime.UtcNow;
        if (on) lit.Add(l.Address); else lit.Remove(l.Address);
        current[l.Address] = v; messages[l.Address] = "Connected · " + l.Kind;
        if (!managing && selected.Contains(l.Address) && (first || refresh))
        {
            if (first && active == null) look = v; Render(true);
        }
        UpdateState();
    }
    void Govee(string host, string cmd, object data)
    {
        var bytes = JsonSerializer.SerializeToUtf8Bytes(new { msg = new { cmd, data } });
        udp?.Send(bytes, bytes.Length, host, cmd == "scan" ? 4001 : 4003);
    }
    async Task Listen(UdpClient socket)
    {
        while (udp == socket)
        {
            try
            {
                var packet = await socket.ReceiveAsync();
                var host = packet.RemoteEndPoint.Address.ToString();
                if (!Local(host) || packet.Buffer.Length > 16384) continue;
                var msg = JsonNode.Parse(packet.Buffer)!["msg"]!;
                var d = msg["data"]!;
                if (msg["cmd"]?.ToString() == "scan")
                {
                    string id = d["device"]!.ToString(), sku = d["sku"]!.ToString();
                    if (id.Length is < 4 or > 64 || !sku.StartsWith("H") || d["ip"] != null && d["ip"]!.ToString() != host) continue;
                    var known = library.Lights.FirstOrDefault(l => l.Kind == "Govee" && l.Identity == id);
                    if (known != null) { if (known.Host != host) { known.Host = host; Save(); } Govee(host, "devStatus", new { }); }
                    else if (managing && nearby.TryAdd(host, new Light(NewId(), "Govee " + sku) { Kind = "Govee", Host = host, Identity = id })) Render(true);
                }
                else if (msg["cmd"]?.ToString() == "devStatus")
                {
                    var l = library.Lights.FirstOrDefault(l => l.Host == host && l.Kind == "Govee");
                    if (l == null) continue;
                    int temp = d["colorTemInKelvin"]?.GetValue<int>() ?? 0;
                    var c = d["color"]; var rgb = c == null ? Color.White : Color.FromArgb((int)c["r"]!, (int)c["g"]!, (int)c["b"]!);
                    int max = Math.Max(rgb.R, Math.Max(rgb.G, rgb.B)), min = Math.Min(rgb.R, Math.Min(rgb.G, rgb.B));
                    LanState(l, new Look(Math.Clamp((int)d["brightness"]!, 0, 100), temp > 0 ? temp : 4500, Mode: temp > 0 ? 0 : 1, Hue: (int)rgb.GetHue(), Sat: max == 0 ? 0 : 100 - 100 * min / max), (int)d["onOff"]! == 1);
                }
            }
            catch (ObjectDisposedException) { return; }
            catch (SocketException) { await Task.Delay(500); }
            catch (Exception) { continue; }
        }
    }
    void StartLan()
    {
        if (udp == null && (managing || library.Lights.Any(l => l.Kind == "Govee")))
        {
            try { udp = new UdpClient(4002); _ = Listen(udp); Govee("239.255.255.250", "scan", new { account_topic = "reserve" }); }
            catch { lanNote = "Govee unavailable. Check UDP port 4002."; }
        }
        foreach (var l in library.Lights.Where(l => l.Lan)) QueueLan(l, null, null, true);
        if (polling.Enabled) return;
        polling.Tick += (_, _) =>
        {
            foreach (var l in library.Lights.Where(l => l.Lan))
            {
                if (l.Kind == "Govee" && DateTime.UtcNow - seen.GetValueOrDefault(l.Address) > TimeSpan.FromSeconds(30)) Status(l.Address, "Waiting for Govee");
                if (requests.GetValueOrDefault(l.Address)?.IsCompleted != false) QueueLan(l, null, null);
            }
        }; polling.Start();
    }
    DeviceWatcher? leafWatcher;
    void StopDiscovery()
    {
        var watcher = leafWatcher;
        leafWatcher = null;
        if (watcher?.Status is DeviceWatcherStatus.Started or DeviceWatcherStatus.EnumerationCompleted) watcher.Stop();
    }
    void StopLan() { StopDiscovery(); polling.Dispose(); udp?.Dispose(); udp = null; http.Dispose(); }
    void ScanNetwork()
    {
        StopDiscovery(); nearby.Clear(); StartLan(); radio.Send(new { discover = true });
        try { Govee("239.255.255.250", "scan", new { account_topic = "reserve" }); }
        catch { lanNote = "Govee scan unavailable. Check UDP 4002."; }
        try
        {
            const string filter = "System.Devices.AepService.ProtocolId:={4526e8c1-8aac-4153-9b16-55e86ada0e54} AND System.Devices.Dnssd.ServiceName:=\"_nanoleafapi._tcp\" AND System.Devices.Dnssd.Domain:=\"local\"";
            var watcher = leafWatcher = DeviceInformation.CreateWatcher(filter, new[] { "System.Devices.IpAddress", "System.Devices.Dnssd.PortNumber" }, DeviceInformationKind.AssociationEndpointService);
            watcher.Added += (sender, record) =>
            {
                if (record.Properties.GetValueOrDefault("System.Devices.IpAddress") is not string[] addresses) return;
                var host = addresses.FirstOrDefault(Local);
                if (host == null || record.Properties.GetValueOrDefault("System.Devices.Dnssd.PortNumber")?.ToString() != "16021") return;
                string name = record.Name;
                try
                {
                    BeginInvoke(new Action(() =>
                    {
                        if (sender != leafWatcher || !managing || library.Lights.Any(l => l.Host == host)) return;
                        if (nearby.TryAdd(host, new Light(NewId(), name) { Kind = "Nanoleaf", Host = host })) Render(true);
                    }));
                }
                catch (InvalidOperationException) { }
            };
            watcher.Updated += (_, _) => { };
            watcher.Removed += (_, _) => { };
            watcher.Start();
        }
        catch { lanNote = "Enter the Nanoleaf local IP if discovery is unavailable."; }
    }
    void NativeScenes(Light l)
    {
        Slider("Brightness", look.Brightness, 0, 100, "%", v => look = look with { Brightness = v });
        LabelAt("Nanoleaf Scenes · May flash", 14, y, 240);
        ButtonAt("Refresh", 264, y, 112, () => QueueLan(l, null, null, true)); y += 40;
        int n = 0;
        foreach (string name in Catalog(l).Keys.Order())
        {
            var v = look with { Native = name };
            var b = ButtonAt(name, 14 + n % 2 * 183, y, 178, () => { throttle.Stop(); look = v with { Brightness = look.Brightness }; Send(l, look, true); RefreshPanel(); }, height: 46, chosen: name == look.Native);
            Swatch(b, v, l);
            var menu = b.ContextMenuStrip = new ContextMenuStrip();
            menu.Items.Add("Save as Device Preset", null, (_, _) => AddMenu(b, v with { Brightness = look.Brightness }));
            if (++n % 2 == 0) y += 52;
        }
        if (n % 2 != 0) y += 52;
    }
    void Forget(Light l)
    {
        if (MessageBox.Show(this, "Forget " + l.Name + "?", "LightStudio", MessageBoxButtons.YesNo) != DialogResult.Yes) return;
        if (l.Kind == "Nanoleaf")
        {
            try { File.Delete(KeyFile(l)); } catch { MessageBox.Show(this, "Could not remove the local pairing."); return; }
        }
        library.Lights.Remove(l); selected.Remove(l.Address); online.Remove(l.Address); SelectAfterManage(); Save();
    }
    void ManageNetwork(string brand)
    {
        ButtonAt("Scan LAN", 14, y, 115, ScanNetwork);
        if (brand == "Nanoleaf") ButtonAt("+ Nanoleaf IP", 138, y, 155, () =>
        {
            var host = Microsoft.VisualBasic.Interaction.InputBox("Local IPv4 address", "Pair Nanoleaf").Trim();
            if (Local(host)) _ = PairLeaf(library.Lights.FirstOrDefault(l => l.Host == host && l.Kind == "Nanoleaf") ?? new Light(NewId(), "Nanoleaf") { Kind = "Nanoleaf", Host = host });
        }); y += 39;
        var msg = LabelAt(lanNote, 14, y, 362); msg.Height = 50; y += 55;
        foreach (var l in nearby.Values.Where(l => l.Kind == brand))
        {
            ButtonAt((l.Kind == "Govee" ? "+ Add " : "Pair ") + l.Name + " · " + l.Host, 14, y, 362, () =>
            {
                if (l.Kind == "Nanoleaf") _ = PairLeaf(l);
                else { library.Lights.Add(l); nearby.Remove(l.Host!); Save(); QueueLan(l, null, null); Render(true); }
            }); y += 39;
        }
    }
}
