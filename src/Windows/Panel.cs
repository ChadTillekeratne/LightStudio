sealed partial class PanelApp
{
    sealed record Header(string Title);
    void RefreshPanel() { Save(); Render(true); }
    void Heading(string title, bool hidden, Action toggle, string action, Action open)
    {
        var b = ButtonAt((hidden ? "›  " : "⌄  ") + title, 14, y, 237, () => { toggle(); RefreshPanel(); });
        b.TextAlign = ContentAlignment.MiddleLeft;
        Drag(b, new Header(title), from => { if (from.Title != title) { library.DevicesFirst = !library.DevicesFirst; RefreshPanel(); } });
        ButtonAt(action, 258, y, 118, open).ForeColor = Color.LightSkyBlue;
        y += 41;
    }
    void Devices()
    {
        Heading("Devices", library.HideDevices, () => library.HideDevices = !library.HideDevices, "Manage", () => Manage(true));
        if (library.HideDevices) return;
        int i = 0;
        foreach (var l in library.Lights)
        {
            var b = ButtonAt(l.Name + "\n" + (online.Contains(l.Address) ? "Connected" : "Offline"), 14 + i % 3 * 122, y, 116, () => Select(l.Address), height: 53, chosen: selected.Contains(l.Address));
            deviceTiles[l.Address] = b;
            Drag(b, l, item => MoveLight(item, l));
            if (++i % 3 == 0) y += 60;
        }
        if (i % 3 != 0) y += 60;
        void SetPower(bool on) { throttle.Stop(); Power(selected.First(), on); UpdateState(); }
        powerOn = ButtonAt("On", 14, y, 181, () => SetPower(true));
        powerOff = ButtonAt("Off", 195, y, 181, () => SetPower(false)); y += 41; UpdateState();
        var device = Targets.First();
        if (!WhiteOnly)
        {
            var modes = device.Kind == "Govee" ? new[] { "White", "RGB color" } : new[] { "White", "RGB color", device.Lan ? "Scenes" : "Effects" };
            for (int n = 0; n < modes.Length; n++)
            {
                int mode = n == 2 && device.Lan ? 3 : n;
                int width = 366 / modes.Length;
                ButtonAt(modes[n], 14 + n * width, y, width - 4, () =>
                {
                    throttle.Stop(); look = look with { Mode = mode }; Render(true);
                }, chosen: look.Mode == mode);
            }
            y += 41;
        }
        if (look.Mode == 3) NativeScenes(device); else Settings();
        Presets();
    }
    readonly Dictionary<ulong, Button> deviceTiles = new();
    static string SectionName(Section s) => s.Name == "" ? "No Section" : s.Name;
    bool Compatible(Light l, Look v) => l.Supports(v) && (v.Mode != 3 || (v.Native != null && Catalog(l).ContainsKey(v.Native)));
    void AddCurrent(Section s, Look v)
    {
        if (!Compatible(Targets.First(), v)) return;
        var preset = new Preset(v.Description, v, Devices: [selected.First()]);
        s.Items.Insert(0, preset); if (s.Collapsed) library.Sections[library.Sections.IndexOf(s)] = s with { Collapsed = false }; active = preset; RefreshPanel();
    }
    void AddMenu(Control source, Look value)
    {
        if (library.Sections.Count == 1) { AddCurrent(library.Sections[0], value); return; }
        var menu = new ContextMenuStrip();
        foreach (var s in library.Sections) menu.Items.Add(SectionName(s), null, (_, _) => AddCurrent(s, value));
        menu.Show(source, 0, source.Height);
    }
    void Presets()
    {
        ButtonAt((library.HidePresets ? "› " : "⌄ ") + "Device Presets", 14, y, 151, () => { library.HidePresets = !library.HidePresets; RefreshPanel(); });
        if (library.HidePresets) { y += 42; return; }
        ButtonAt(editing ? "Done" : "Edit", 169, y, 65, () => { editing = !editing; Render(true); });
        if (editing) ButtonAt("+ Section", 238, y, 138, () =>
        {
            var section = new Section("New section", []); library.Sections.Insert(1, section); RefreshPanel();
        });
        else
        {
            Button? add = null;
            add = ButtonAt("+ Add current", 238, y, 138, () => AddMenu(add!, look));
            add.Enabled = Compatible(Targets.First(), look);
        }
        y += 42;
        if (!editing && active != null)
        {
            update = ButtonAt("Save preset updates", 14, y, 362, () =>
            {
                if (!CanUpdate()) return;
                foreach (var s in library.Sections)
                {
                    int i = s.Items.FindIndex(p => ReferenceEquals(p, active)); if (i < 0) continue;
                    active = s.Items[i] = active with { Value = look, Name = active.Name == active.Value.Description ? look.Description : active.Name };
                    RefreshPanel(); break;
                }
            });
            update.Enabled = CanUpdate(); y += 40;
        }
        foreach (var s in library.Sections)
        {
            var shown = s.Items.Where(p => p.Devices?.Contains(selected.First()) == true).ToList();
            if (shown.Count == 0 && (!editing || s.Items.Count != 0)) continue;
            if (s.Name != "" || shown.Count == 0)
            {
                var label = LabelAt(s.Name == "" ? "Drop here for no section" : (s.Collapsed ? "›  " : "⌄  ") + s.Name, 14, y, 225);
                Drag<Preset>(label, null!, p => MovePreset(p, s, s.Items.Count));
                if (s.Name != "")
                {
                    label.Cursor = Cursors.Hand;
                    label.Click += (_, _) =>
                    {
                        if (editing) Inline(label, name => library.Sections[library.Sections.IndexOf(s)] = s with { Name = name }, s.Name);
                        else { library.Sections[library.Sections.IndexOf(s)] = s with { Collapsed = !s.Collapsed }; RefreshPanel(); }
                    };
                    if (editing) ButtonAt("Remove", 254, y, 122, () => { library.Sections[0].Items.AddRange(s.Items); library.Sections.Remove(s); RefreshPanel(); });
                    Drag(label, s, source =>
                    {
                        int index = library.Sections.IndexOf(s);
                        library.Sections.Remove(source); library.Sections.Insert(index, source); RefreshPanel();
                    });
                }
                y += 37;
            }
            if (s.Collapsed && !editing) continue;
            int n = 0;
            foreach (var p in shown)
            {
                int x = 14 + n % 3 * 122;
                var b = ButtonAt((editing ? "×  " : "") + p.Name + "\n" + p.Value.Brightness + "%", x, y, 116, () =>
                {
                    if (editing) { s.Items.Remove(p); active = null; RefreshPanel(); return; }
                    throttle.Stop(); active = p; look = p.Value;
                    foreach (var l in library.Lights.Where(l => p.Devices!.Contains(l.Address) && Compatible(l, look))) Send(l, look, true);
                    RefreshPanel();
                }, height: 54, chosen: ReferenceEquals(p, active));
                Swatch(b, p.Value, Targets.First());
                Drag(b, p, source => MovePreset(source, s, s.Items.IndexOf(p)));
                var mapped = library.Lights.Where(l => p.Devices!.Contains(l.Address)).ToArray();
                var targets = ButtonAt(mapped.Length == 1 ? mapped[0].Name : mapped.Length + " lights", x, y + 54, 116, () => { }, height: 25);
                targets.Font = new Font("Segoe UI", 8);
                var menu = new ContextMenuStrip();
                b.ContextMenuStrip = menu;
                targets.Click += (_, _) => menu.Show(targets, 0, targets.Height);
                foreach (var l in library.Lights)
                {
                    bool used = p.Devices!.Contains(l.Address);
                    var check = new ToolStripMenuItem(l.Name) { Checked = used, Enabled = used ? mapped.Length > 1 : Compatible(l, p.Value) };
                    check.Click += (_, _) => { if (used) p.Devices.Remove(l.Address); else p.Devices.Add(l.Address); active = null; RefreshPanel(); };
                    menu.Items.Add(check);
                }
                menu.Items.Add(new ToolStripSeparator());
                menu.Items.Add("Rename", null, (_, _) => Inline(b, name => s.Items[s.Items.IndexOf(p)] = p with { Name = name }, p.Name));
                foreach (var other in library.Sections.Where(o => o != s))
                    menu.Items.Add("Move to " + SectionName(other), null, (_, _) => MovePreset(p, other, other.Items.Count));
                if (++n % 3 == 0) y += 87;
            }
            if (n % 3 != 0) y += 87;
        }
    }
    bool CanUpdate() => active != null && active.Value != look && library.Lights.Where(l => active.Devices!.Contains(l.Address)).All(l => Compatible(l, look));
    Color[] Colors(Light l, Look v)
    {
        if (v.Mode == 3 && v.Native != null && Catalog(l).TryGetValue(v.Native, out var colors) && colors.Length > 0) return colors;
        if (v.Mode == 2 || v.Mode == 3) return [Color.HotPink, Color.Gold, Color.Aqua, Color.MediumPurple];
        return [v.Mode == 1 ? Wheel.Swatch(v.Hue, v.Sat) : v.Temp < 4000 ? Color.Orange : v.Temp < 5500 ? Color.Wheat : Color.LightBlue];
    }
    void Swatch(Button b, Look v, Light l)
    {
        b.Paint += (_, e) => DrawColors(e.Graphics, Colors(l, v), 8, b.Height - 6, b.Width - 16, 4);
    }
    static void DrawColors(Graphics g, Color[] colors, int x, int y, int width, int height)
    {
        for (int i = 0; i < colors.Length; i++)
        {
            using var brush = new SolidBrush(colors[i]);
            g.FillRectangle(brush, x + i * width / colors.Length, y, Math.Max(1, (i + 1) * width / colors.Length - i * width / colors.Length), height);
        }
    }
    void SceneList()
    {
        Heading("Scenes", library.HideScenes, () => library.HideScenes = !library.HideScenes, "+ New", () => SceneEditor(null));
        if (library.HideScenes) return;
        if (library.Scenes.Count == 0) { LabelAt("Create a scene to set several lights at once.", 14, y, 362); y += 32; }
        foreach (var scene in library.Scenes)
        {
            var members = library.Lights.Where(l => scene.Scene!.ContainsKey(l.Address)).ToArray();
            var b = ButtonAt(scene.Name, 14, y, 302, () => RunScene(scene));
            b.TextAlign = ContentAlignment.MiddleLeft;
            int width = Math.Min(22, 144 / Math.Max(1, members.Length));
            b.Padding = new Padding(0, 0, width * members.Length, 0);
            b.Paint += (_, e) =>
            {
                int x = b.Width - width * members.Length - 4;
                foreach (var l in members)
                {
                    DrawColors(e.Graphics, scene.Power?.GetValueOrDefault(l.Address, true) == false ? [Color.DimGray] : Colors(l, scene.Scene![l.Address]), x, 9, Math.Max(1, width - 3), 15);
                    x += width;
                }
            };
            ButtonAt("Edit", 320, y, 56, () => SceneEditor(scene)); y += 40;
        }
    }
    void RunScene(Preset scene)
    {
        throttle.Stop(); active = null;
        foreach (var l in library.Lights)
        {
            if (!scene.Scene!.TryGetValue(l.Address, out var v)) continue;
            if (scene.Power?.GetValueOrDefault(l.Address, true) == false) Power(l.Address, false);
            else if (Compatible(l, v)) Send(l, v, true);
        }
        var focus = Targets.First(); look = current.GetValueOrDefault(focus.Address, focus.Steady); RefreshPanel();
    }
}
