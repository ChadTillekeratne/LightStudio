using System.Text.Json;
using Microsoft.Win32;

sealed partial class PanelApp : Form
{
    public static readonly string Home = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LightStudio");
    static readonly string FileName = Path.Combine(Home, "library.json");
    const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    readonly Color tile = Color.FromArgb(48, 50, 56);
    readonly NotifyIcon tray = new();
    readonly Radio radio;

    readonly Library library;
    readonly HashSet<ulong> selected = new(), online = new(), lit = new(), found = new();
    readonly Dictionary<ulong, Tube> tubes = new();
    readonly Dictionary<ulong, string> messages = new();
    readonly Dictionary<ulong, Label> statusRows = new();
    readonly Dictionary<ulong, Look> current = new();
    readonly Panel body = new() { AutoScroll = true };
    readonly Label state = new() { ForeColor = Color.Silver, AutoEllipsis = true };
    Button? powerOn, powerOff;
    readonly System.Windows.Forms.Timer throttle = new() { Interval = 100 };
    readonly Color accent = Color.FromArgb(32, 111, 190);
    Discovery? discovery;
    Look look = new();
    Preset? active;
    bool editing, managing;
    long ignore;
    int y;
    string scanText = "";
    IEnumerable<Light> Targets => library.Lights.Where(l => selected.Contains(l.Address));
    bool WhiteOnly => Targets.First().Mesh;
    [STAThread]
    static void Main(string[] args)
    {
        using var single = new Mutex(true, @"Local\LightStudioTray", out var first);
        if (!first) return;
        using var compatible = new Mutex(true, @"Local\AmaranMiniTray", out var available);
        if (!available)
        {
            MessageBox.Show("Quit Amaran Mini before opening LightStudio. Both use the same pairing.");
            return;
        }
        ApplicationConfiguration.Initialize();
        Directory.CreateDirectory(Home);
        using var panel = new PanelApp();
        panel.Show();
        panel.Reconnect();
        if (args.Contains("--tray")) panel.Hide();
        Application.Run(panel.Context);
    }
    readonly ApplicationContext Context = new();
    PanelApp()
    {
        Text = "LightStudio"; ShowInTaskbar = false; TopMost = true;
        StartPosition = FormStartPosition.Manual; FormBorderStyle = FormBorderStyle.None;
        Font = new Font("Segoe UI", 10); BackColor = Color.FromArgb(28, 29, 33); ForeColor = Color.White;

        ClientSize = new Size(402, Math.Min(740, Screen.FromPoint(Cursor.Position).WorkingArea.Height - 20));
        library = File.Exists(FileName) ? JsonSerializer.Deserialize<Library>(File.ReadAllText(FileName))! : new();
        library.Upgrade();
        var focus = library.Lights.FirstOrDefault(l => l.Address == library.Focus) ?? library.Lights.First();
        selected.Add(focus.Address);
        look = focus.Steady;
        radio = new Radio(this, MeshStatus, MeshEvent);
        throttle.Tick += (_, _) => { throttle.Stop(); Apply(); };
        var sun = new Label { Text = "☀", Font = new Font("Segoe UI Symbol", 23), ForeColor = Color.Gold };
        sun.SetBounds(12, 6, 46, 48); Controls.Add(sun);
        var title = new Label { Text = "LightStudio", Font = new Font("Segoe UI Semibold", 14) };
        title.SetBounds(60, 6, 175, 28); Controls.Add(title);
        state.SetBounds(61, 35, 240, 24); state.Font = new Font("Segoe UI", 9); Controls.Add(state);
        body.SetBounds(0, 64, 402, Height - 119); Controls.Add(body);
        int foot = Height - 46;
        ButtonAt("Reconnect", 14, foot, 112, Reconnect, this);
        ButtonAt("Quit", 134, foot, 104, () => Context.ExitThread(), this);
        ButtonAt("Hide", 246, foot, 138, Hide, this);
        Render();
        tray.Icon = Sun(); tray.Text = "LightStudio";
        tray.MouseClick += (_, e) => { if (e.Button == MouseButtons.Left) Pop(); };
        var menu = tray.ContextMenuStrip = new ContextMenuStrip();
        menu.Items.Add("Open LightStudio", null, (_, _) => Pop());
        menu.Items.Add("Reconnect", null, (_, _) => Reconnect());
        var startup = new ToolStripMenuItem("Start at sign-in") { CheckOnClick = true };
        using (var key = Registry.CurrentUser.OpenSubKey(RunKey))
            startup.Checked = key?.GetValue("LightStudio") != null;
        startup.Click += (_, _) =>
        {
            using var key = Registry.CurrentUser.CreateSubKey(RunKey);
            if (startup.Checked) key.SetValue("LightStudio", "\"" + Application.ExecutablePath + "\" --tray");
            else key.DeleteValue("LightStudio", false);
        };
        menu.Items.Add(startup);
        menu.Items.Add("Quit", null, (_, _) => Context.ExitThread());
        tray.Visible = true;
        FormClosing += (_, e) => { if (e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); } };
        KeyPreview = true; KeyDown += (_, e) => { if (e.KeyCode == Keys.Escape) Hide(); };

        Position();
    }
    static Icon Sun()
    {
        using var bitmap = new Bitmap(32, 32);
        using var g = Graphics.FromImage(bitmap);
        g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
        g.TranslateTransform(16, 16);
        g.FillEllipse(Brushes.Gold, -8, -8, 16, 16);
        using var pen = new Pen(Color.Gold, 3);
        for (int i = 0; i < 8; i++) { g.DrawLine(pen, 0, 11, 0, 15); g.RotateTransform(45); }
        return Icon.FromHandle(bitmap.GetHicon());
    }
    void Position()
    {
        var area = Screen.FromPoint(Cursor.Position).WorkingArea;
        Location = new Point(area.Right - Width - 10, area.Bottom - Height - 10);
    }
    void Pop() { Position(); Show(); Activate(); }
    void Save()
    {
        if (selected.Count == 1) library.Focus = selected.First();
        File.WriteAllText(FileName + ".tmp", JsonSerializer.Serialize(library));
        File.Move(FileName + ".tmp", FileName, true);
    }
    void Reconnect()
    {
        radio.Retry();
        foreach (var l in library.Lights.Where(l => !l.Mesh && !l.Lan)) Connect(l.Address);
        StartLan();
    }
    void Connect(ulong id)
    {
        if (tubes.Remove(id, out var old)) old.Dispose();
        var tube = tubes[id] = new Tube(this, t => Status(id, t), () =>
        {
            online.Add(id); messages[id] = "Bluetooth connected"; UpdateState();
        });
        _ = tube.Connect(id);
    }
    void Status(ulong id, string text)
    {
        online.Remove(id); messages[id] = text; UpdateState();
    }
    void UpdateState()
    {
        foreach (var l in library.Lights) if (deviceTiles.TryGetValue(l.Address, out var b)) b.Text = l.Name + "\n" + (online.Contains(l.Address) ? "Connected" : "Offline");
        foreach (var row in statusRows) row.Value.Text = messages.GetValueOrDefault(row.Key, "Connecting");
        var ids = selected.Where(online.Contains).ToArray();
        state.Text = selected.Count == 1 ? messages.GetValueOrDefault(selected.First(), "Starting Bluetooth") :
            $"{ids.Length} of {selected.Count} connected";

        bool on = ids.Length > 0 && ids.All(lit.Contains);
        if (powerOn != null && powerOff != null)
        {
            powerOn.Enabled = powerOff.Enabled = ids.Length > 0;
            powerOn.BackColor = on ? accent : tile;
            powerOff.BackColor = !on && ids.Length > 0 ? accent : tile;
        }
    }
    void Power(ulong id, bool on)
    {
        if (!online.Contains(id)) return;
        if (on) lit.Add(id); else lit.Remove(id);
        var device = library.Lights.First(l => l.Address == id);
        if (device.Lan) QueueLan(device, null, on);
        else if (device.Mesh) { ignore = Environment.TickCount64 + 900; radio.Send(new { id = device.Node, on }); }
        else tubes[id].Send(Commands.Packet(library.Lights.First(l => l.Address == id).Legacy ? 0 : id, 0x81, on ? 1 : 2));
    }
    void Send(Light light, Look value, bool wake)
    {
        ulong id = light.Address;
        if (!online.Contains(id) || !light.Supports(value)) return;
        if (light.Lan)
        {
            if (wake) lit.Add(id);
            QueueLan(light, value, wake ? true : null);
        }
        else if (light.Mesh)
        {
            if (wake) Power(id, true);
            ignore = Environment.TickCount64 + 900;
            value = value with { Temp = Math.Clamp(value.Temp, 2700, 6500), Tint = 0 };
            radio.Send(new { id = light.Node, brightness = value.Brightness, temp = value.Temp });
        }
        else { if (wake) Power(id, true); tubes[id].Send(value.Packet(light.Legacy ? 0 : id)); }
        current[id] = value;
        if (value.Mode < 2) light.Steady = value;
    }
    void Apply(bool wake = false)
    {
        throttle.Stop();
        foreach (var l in Targets) Send(l, look, wake);
        Save(); UpdateState();
    }
    void Select(ulong id)
    {
        throttle.Stop(); selected.Clear(); selected.Add(id); editing = false; Save();
        var first = Targets.First();
        look = current.GetValueOrDefault(first.Address, first.Steady);
        active = null; Render();
    }
    Button ButtonAt(string text, int x, int top, int width, Action click, Control? parent = null, int height = 33, bool chosen = false)
    {
        var b = new Button
        {
            Text = text,
            FlatStyle = FlatStyle.Flat,
            BackColor = chosen ? accent : tile,
            Cursor = Cursors.Hand,
            UseMnemonic = false,
            AutoEllipsis = true
        };
        b.FlatAppearance.BorderSize = 0; b.SetBounds(x, top, width, height);
        b.Click += (_, _) => click(); (parent ?? body).Controls.Add(b); return b;
    }
    Label LabelAt(string text, int x, int top, int w)
    {
        var label = new Label { Text = text, AutoEllipsis = true, UseMnemonic = false, TextAlign = ContentAlignment.MiddleLeft };
        label.SetBounds(x, top, w, 25); body.Controls.Add(label); return label;
    }
    void Render(bool preserve = false)
    {
        int scroll = preserve ? -body.AutoScrollPosition.Y : 0;
        body.SuspendLayout(); body.AutoScrollPosition = Point.Empty;
        while (body.Controls.Count > 0) body.Controls[0].Dispose();
        deviceTiles.Clear(); statusRows.Clear(); update = null;
        y = 2; UpdateState();
        if (managing) ManageView();
        else
        {
            powerOn = powerOff = null;
            if (library.DevicesFirst) { Devices(); SceneList(); }
            else { SceneList(); Devices(); }
        }
        body.ResumeLayout(true); body.AutoScrollPosition = new Point(0, scroll);
    }
    void Changed()
    {
        if (look.Mode != 2 && !throttle.Enabled) throttle.Start();
        if (update != null) update.Enabled = CanUpdate();
    }
    Button? update;
    TrackBar Slider(string name, int value, int min, int max, string unit, Action<int> change, int x = 14, int width = 362)
    {
        var caption = LabelAt("", x, y, width);
        var slider = new TrackBar { Minimum = min, Maximum = max, Value = Math.Clamp(value, min, max), AutoSize = false, TickStyle = TickStyle.None };
        slider.SetBounds(x - 5, y + 25, width + 10, 31);
        void Caption() => caption.Text = $"{name}    {slider.Value}{unit}";
        Caption(); slider.ValueChanged += (_, _) => Caption();
        slider.Scroll += (_, _) => { change(slider.Value); Changed(); };
        body.Controls.Add(slider); y += 57; return slider;
    }
    void Choose(string[] choices, int index, Action<int> change)
    {
        var box = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, FlatStyle = FlatStyle.Flat, BackColor = tile, ForeColor = Color.White };
        box.Items.AddRange(choices); box.SelectedIndex = index;
        box.SetBounds(14, y, 362, 32); body.Controls.Add(box);
        box.SelectionChangeCommitted += (_, _) => { change(box.SelectedIndex); Render(true); }; y += 38;
    }
    void Settings()
    {
        bool fx = look.Mode == 2;
        if (fx)
        {
            Choose(Look.Names, look.Fx - 1, i => look = look with { Fx = i + 1, Palette = 0 });
            LabelAt("Some effects flash rapidly.", 14, y, 362).ForeColor = Color.Gold; y += 28;
        }
        Slider("Brightness", look.Brightness, 0, 100, "%", v => look = look with { Brightness = v });
        int f = look.Fx;
        if (fx)
        {
            Slider("Speed", look.Speed, 1, 10, "", v => look = look with { Speed = v });
            if (f is 5 or 11 or 14 or 15) Slider("Minimum", look.Low, 0, 100, "%", v => look = look with { Low = v });
            if (f == 14) Choose(["White", "Color"], look.ColorLoop ? 1 : 0, i => look = look with { ColorLoop = i == 1 });
            if (f is 4 or 11 or 16) Slider("Sparks", look.Sparks, 1, 10, "", v => look = look with { Sparks = v });
            if (f is 10 or 16 or 17) Choose(f == 10 ? ["Red", "Blue", "Red + blue", "White + blue", "Red + blue + white"] :
                ["Single color", "Multicolor", "Mixed"], look.Palette, i => look = look with { Palette = i });
            if (f == 12)
            {
                Slider("First hue", look.First, 0, 360, "°", v => look = look with { First = v });
                Slider("Last hue", look.Last, 0, 360, "°", v => look = look with { Last = v });
            }
            if (f == 13)
            {
                Slider("Warm", look.Warm / 100, 25, 100, "00 K", v => look = look with { Warm = v * 100 });
                Slider("Cool", look.Cool / 100, 25, 100, "00 K", v => look = look with { Cool = v * 100 });
            }
        }
        if (look.Mode == 1 || fx && (f is 7 or 9 || f == 14 && look.ColorLoop))
        {
            int top = y; y += 12;
            var hue = Slider("Hue", look.Hue, 0, 360, "°", v => look = look with { Hue = v }, 170, 205);
            var sat = Slider("Saturation", look.Sat, 0, 100, "%", v => look = look with { Sat = v }, 170, 205);
            var wheel = new Wheel(142, look.Hue, look.Sat, (h, s) =>
            {
                hue.Value = h; sat.Value = s; look = look with { Hue = h, Sat = s }; Changed();
            })
            { Left = 14, Top = top };
            void Sync() { wheel.Hue = hue.Value; wheel.Sat = sat.Value; wheel.Invalidate(); }
            hue.Scroll += (_, _) => Sync(); sat.Scroll += (_, _) => Sync();
            body.Controls.Add(wheel); y = top + 150;
        }
        if (look.Mode == 0 || fx && (f is <= 6 or 8 or 11 or 15 || f == 14 && !look.ColorLoop))
        {
            bool mesh = !fx && WhiteOnly;
            var device = Targets.First();
            var limits = device.Kind == "Nanoleaf" ? ranges.GetValueOrDefault(device.Address, (1200, 6500)) :
                device.Kind == "Govee" ? (2000, 9000) : mesh ? (2700, 6500) : (2500, 10000);
            if (mesh || device.Lan) look = look with { Temp = Math.Clamp(look.Temp, limits.Item1, limits.Item2), Tint = 0 };
            Slider("Temperature", look.Temp / 100, limits.Item1 / 100, limits.Item2 / 100, "00 K", v => look = look with { Temp = v * 100 });
            if (!mesh && !Targets.First().Lan && (!fx || f is not (1 or 14))) Slider("Green / magenta", look.Tint, -50, 50, "", v => look = look with { Tint = v });
        }
        if (fx)
        {
            bool supported = Targets.Any(l => l.Address != 0 && !l.Legacy);
            if (!supported) { LabelAt("Effects require Extended mode in Manage.", 14, y, 362); y += 30; }
            ButtonAt("Start / update effect", 14, y, 230, () => Apply(true), chosen: true).Enabled = supported;
            ButtonAt("Stop", 252, y, 124, () =>
            {
                foreach (var l in Targets.Where(l => l.Address != 0 && current.GetValueOrDefault(l.Address)?.Mode == 2)) Send(l, l.Steady, false);
                look = Targets.First(l => l.Address != 0).Steady; active = null; Render();
            });
        }
        else ButtonAt("Apply settings", 14, y, 362, () => Apply());
        y += 49;
    }
    void Drag<T>(Control control, T item, Action<T> drop) where T : class
    {
        Point start = default;
        control.AllowDrop = true;
        control.MouseDown += (_, e) => start = e.Location;
        control.MouseMove += (_, e) =>
        {
            if (item != null && e.Button == MouseButtons.Left && (Math.Abs(e.X - start.X) > 6 || Math.Abs(e.Y - start.Y) > 6))
                control.DoDragDrop(item, DragDropEffects.Move);
        };
        control.DragEnter += (_, e) => { if (e.Data?.GetDataPresent(typeof(T)) == true) e.Effect = DragDropEffects.Move; };
        control.DragDrop += (_, e) => { if (e.Data?.GetData(typeof(T)) is T source) drop(source); };
    }
    void MoveLight(Light source, Light target)
    {
        int i = library.Lights.IndexOf(target);
        library.Lights.Remove(source); library.Lights.Insert(i, source); Save(); Render(true);
    }
    void MovePreset(Preset source, Section target, int index)
    {
        foreach (var section in library.Sections) section.Items.RemoveAll(p => ReferenceEquals(p, source));
        target.Items.Insert(Math.Min(index, target.Items.Count), source); Save(); Render(true);
    }
    void Inline(Control label, Action<string> commit, string? original = null)
    {
        var field = new TextBox { Text = original ?? label.Text, Bounds = label.Bounds, BackColor = tile, ForeColor = Color.White };
        bool done = false;
        void Finish(bool save)
        {
            if (done) return;
            done = true;
            if (save && !string.IsNullOrWhiteSpace(field.Text)) { commit(field.Text.Trim()); Save(); }
            BeginInvoke(new Action(() => Render(true)));
        }
        field.KeyDown += (_, e) =>
        {
            if (e.KeyCode is Keys.Enter or Keys.Escape) { e.SuppressKeyPress = true; Finish(e.KeyCode == Keys.Enter); }
        };
        field.LostFocus += (_, _) => Finish(true);
        body.Controls.Add(field); field.BringToFront(); field.Focus(); field.SelectAll();
    }
    void Manage(bool open)
    {
        throttle.Stop(); managing = open; editing = false; active = null;
        StopDiscovery(); discovery?.Dispose(); discovery = null;
        if (open)
        {
            ScanNetwork();
            found.Clear(); unpaired.Clear();
            try
            {
                discovery = new Discovery(this, id =>
            {
                if (library.Lights.Any(l => l.Address == id) || !found.Add(id)) return;
                if (body.Controls.OfType<TextBox>().Any()) return;
                Render(true);
            }, text => { scanText = text; Render(true); }, (id, name) => { if (unpaired.TryAdd(id, name)) Render(true); });
                discovery.Start();
            }
            catch { scanText = "Bluetooth adapter unavailable"; }
        }
        SelectAfterManage();
    }
    void SelectAfterManage()
    {
        if (selected.Count == 0) selected.Add(library.Lights[0].Address);
        Save();
        var first = Targets.First(); look = current.GetValueOrDefault(first.Address, first.Steady); Render();
    }
    readonly HashSet<string> openGroups = ["My lights"];
    bool Group(string name)
    {
        bool expanded = openGroups.Contains(name);
        var b = ButtonAt((expanded ? "⌄  " : "›  ") + name, 14, y, 362, () =>
        {
            if (!openGroups.Add(name)) openGroups.Remove(name);
            Render(true);
        });
        b.TextAlign = ContentAlignment.MiddleLeft;
        y += 39;
        return expanded;
    }
    void OpenSettings(string page)
    {
        try { System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo("ms-settings:" + page) { UseShellExecute = true }); }
        catch { MessageBox.Show(this, "Open Windows Settings to check access."); }
    }
    void ManageView()
    {
        LabelAt("Manage lights", 14, y, 226).Font = new Font("Segoe UI Semibold", 13);
        ButtonAt("Done", 280, y, 96, () => Manage(false), chosen: true); y += 43;
        if (Group("My lights"))
        {
            LabelAt("Drag to reorder · Click a name to rename", 14, y, 360); y += 32;
            foreach (var l in library.Lights)
            {
                var id = l.Address;
                var name = ButtonAt(l.Name, 14, y, 186, () => { }, height: 36);
                name.Click += (_, _) => Inline(name, n => library.Lights[library.Lights.IndexOf(l)] = l with { Name = n });
                Drag(name, l, item => MoveLight(item, l));
                if (id == 0) ButtonAt("Import pairing", 206, y, 170, () =>
                {
                    if (library.Lights.Any(item => item.Mesh && item.Node != 0)) { MessageBox.Show(this, "Verge Max is already connected."); return; }
                    using var file = new OpenFileDialog { Filter = "amaran database|amaran.db" };
                    if (file.ShowDialog(this) == DialogResult.OK) radio.Start(file.FileName);
                });
                else if (l.Mesh) LabelAt("amaran · " + l.Node, 206, y, 170);
                else if (l.Lan) ButtonAt("Forget", 206, y, 170, () => Forget(l));
                else
                {
                    ButtonAt(l.Legacy ? "Legacy" : "Extended", 206, y, 100, () => { l.Legacy = !l.Legacy; Save(); Render(true); });
                    ButtonAt("−", 312, y, 64, () =>
                    {
                        if (tubes.Remove(id, out var tube)) tube.Dispose();
                        library.Lights.Remove(l); selected.Remove(id); online.Remove(id); lit.Remove(id);
                        current.Remove(id); found.Remove(id); Save(); SelectAfterManage();
                    });
                }
                y += 37;
                statusRows[id] = LabelAt(messages.GetValueOrDefault(id, "Connecting"), 14, y, 362); statusRows[id].ForeColor = Color.Silver; y += 35;
            }
        }
        if (Group("amaran")) MeshControls();
        if (Group("Govee")) ManageNetwork("Govee");
        if (Group("Nanoleaf")) ManageNetwork("Nanoleaf");
        if (Group("Scenes"))
        {
            ButtonAt("+ New scene", 14, y, 362, () => SceneEditor(null)); y += 40;
            foreach (var scene in library.Scenes)
            {
                ButtonAt(scene.Name, 14, y, 283, () => RunScene(scene));
                ButtonAt("Edit", 303, y, 73, () => SceneEditor(scene)); y += 39;
            }
        }
        if (Group("Access"))
        {
            ButtonAt("Bluetooth settings", 14, y, 174, () => OpenSettings("bluetooth"));
            ButtonAt("Network settings", 196, y, 180, () => OpenSettings("network-status")); y += 42;
            ButtonAt("Start at sign-in settings", 14, y, 362, () => OpenSettings("startupapps")); y += 42;
        }
        if (!Group("NEEWER")) return;
        LabelAt(scanText, 14, y, 360); y += 35;
        foreach (var id in found)
        {
            string name = "TL60 · " + id.ToString("X12")[8..];
            ButtonAt("+ Add " + name, 14, y, 362, () =>
            {
                library.Lights.Add(new(id, name)); found.Remove(id); Save(); Connect(id);
                selected.Clear(); selected.Add(id); Manage(false);
            });
            y += 42;
        }
    }
    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            StopLan(); throttle.Dispose(); discovery?.Dispose();
            foreach (var tube in tubes.Values) tube.Dispose();
            tray.Dispose(); radio.Dispose();
        }
        base.Dispose(disposing);
    }
}
