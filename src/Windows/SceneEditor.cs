sealed partial class PanelApp
{
    void SceneEditor(Preset? existing)
    {
        throttle.Stop();
        using var dialog = new Form
        {
            Text = existing == null ? "New LightStudio Scene" : "Edit LightStudio Scene",
            ClientSize = new Size(635, 526),
            StartPosition = FormStartPosition.CenterParent,
            BackColor = BackColor,
            ForeColor = ForeColor,
            Font = Font,
            MinimizeBox = false,
            MaximizeBox = false,
            FormBorderStyle = FormBorderStyle.FixedDialog
        };
        var title = new TextBox { Text = existing?.Name ?? "New scene" };
        title.SetBounds(15, 15, 600, 32); dialog.Controls.Add(title);
        var list = new CheckedListBox { CheckOnClick = false, BackColor = tile, ForeColor = ForeColor, DisplayMember = "Name", IntegralHeight = false };
        list.SetBounds(15, 60, 205, 340); dialog.Controls.Add(list);
        var draft = new Dictionary<ulong, Look>();
        var powers = new Dictionary<ulong, bool>();
        foreach (var l in library.Lights)
        {
            list.Items.Add(l, existing?.Scene?.ContainsKey(l.Address) ?? selected.Contains(l.Address));
            draft[l.Address] = existing?.Scene?.GetValueOrDefault(l.Address) ?? current.GetValueOrDefault(l.Address, l.Steady);
            powers[l.Address] = existing?.Power?.GetValueOrDefault(l.Address, true) ?? true;
        }
        var pane = new Panel { AutoScroll = true }; pane.SetBounds(230, 60, 395, 390); dialog.Controls.Add(pane);
        void Draw()
        {
            if (list.SelectedItem is not Light l) return;
            while (pane.Controls.Count > 0) pane.Controls[0].Dispose();
            pane.AutoScrollPosition = Point.Empty;
            ulong id = l.Address;
            Look Get() => draft[id];
            int top = 0;
            void Choice(string label, string[] names, int index, Action<int> set)
            {
                var text = new Label { Text = label }; text.SetBounds(6, top + 3, 118, 26); pane.Controls.Add(text);
                var box = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList };
                box.Items.AddRange(names); box.SelectedIndex = index;
                box.SetBounds(128, top, 232, 28); pane.Controls.Add(box); top += 38;
                box.SelectionChangeCommitted += (_, _) => { set(box.SelectedIndex); dialog.BeginInvoke(new Action(Draw)); };
            }
            void Number(string label, int value, int min, int max, Action<int> set)
            {
                var text = new Label { Text = label }; text.SetBounds(6, top + 3, 175, 26); pane.Controls.Add(text);
                var box = new NumericUpDown { Minimum = min, Maximum = max, Value = Math.Clamp(value, min, max), Increment = max > 1000 ? 100 : 1 };
                box.SetBounds(188, top, 155, 28); pane.Controls.Add(box); top += 36;
                box.ValueChanged += (_, _) => set((int)box.Value);
            }
            Choice("Power", ["Off", "On"], powers[id] ? 1 : 0, i => powers[id] = i == 1);
            if (!powers[id]) return;
            var modes = Enumerable.Range(0, 4).Where(i => l.Supports(new Look(Mode: i))).ToArray();
            string[] labels = ["White", "RGB color", "Effects", "Nanoleaf Scenes"];
            Choice("Mode", modes.Select(i => labels[i]).ToArray(), Array.IndexOf(modes, Get().Mode), i => draft[id] = Get() with { Mode = modes[i] });
            Number("Brightness %", Get().Brightness, 0, 100, n => draft[id] = Get() with { Brightness = n });
            if (Get().Mode == 3)
            {
                var names = Catalog(l).Keys.ToArray();
                Choice("Scene", names, Array.IndexOf(names, Get().Native), i => draft[id] = Get() with { Native = names[i] });
                if (names.Length == 0) { var hint = new Label { Text = "Reconnect the light to load scenes." }; hint.SetBounds(5, top, 350, 30); pane.Controls.Add(hint); }
                return;
            }
            if (Get().Mode == 2)
            {
                Choice("Effect", Look.Names, Get().Fx - 1, i => draft[id] = Get() with { Fx = i + 1, Palette = 0 });
                Number("Speed", Get().Speed, 1, 10, n => draft[id] = Get() with { Speed = n });
                int fx = Get().Fx;
                if (fx is 5 or 11 or 14 or 15) Number("Minimum", Get().Low, 0, 100, n => draft[id] = Get() with { Low = n });
                if (fx is 4 or 11 or 16) Number("Sparks", Get().Sparks, 1, 10, n => draft[id] = Get() with { Sparks = n });
                if (fx is 10 or 16 or 17) Choice("Palette", fx == 10 ? ["Red", "Blue", "Red + blue", "White + blue", "Red + blue + white"] : ["Single", "Multiple", "Mixed"], Get().Palette, i => draft[id] = Get() with { Palette = i });
                if (fx == 14) Choice("Loop", ["White", "Color"], Get().ColorLoop ? 1 : 0, i => draft[id] = Get() with { ColorLoop = i == 1 });
                if (fx == 12)
                {
                    Number("Start hue", Get().First, 0, 360, n => draft[id] = Get() with { First = n });
                    Number("End hue", Get().Last, 0, 360, n => draft[id] = Get() with { Last = n }); return;
                }
                if (fx == 13)
                {
                    Number("Warm K", Get().Warm, 2500, 10000, n => draft[id] = Get() with { Warm = n });
                    Number("Cool K", Get().Cool, 2500, 10000, n => draft[id] = Get() with { Cool = n }); return;
                }
                if (fx is 10 or 16 or 17) return;
            }
            if (Get().Mode == 1 || Get().Mode == 2 && (Get().Fx is 7 or 9 || Get().Fx == 14 && Get().ColorLoop))
            {
                Number("Hue", Get().Hue, 0, 360, n => draft[id] = Get() with { Hue = n });
                Number("Saturation %", Get().Sat, 0, 100, n => draft[id] = Get() with { Sat = n });
                var wheel = new Wheel(142, Get().Hue, Get().Sat, (h, s) => draft[id] = Get() with { Hue = h, Sat = s }) { Left = 80, Top = top };
                wheel.MouseUp += (_, _) => dialog.BeginInvoke(new Action(Draw)); pane.Controls.Add(wheel);
            }
            else
            {
                Number("Temperature K", Get().Temp, l.Mesh ? 2700 : l.Lan ? 2000 : 2500, l.Mesh ? 6500 : l.Lan ? 9000 : 10000, n => draft[id] = Get() with { Temp = n });
                if (!l.Mesh && !l.Lan) Number("Green / magenta", Get().Tint, -50, 50, n => draft[id] = Get() with { Tint = n });
            }
        }
        list.SelectedIndexChanged += (_, _) => Draw();
        list.SelectedIndex = list.CheckedIndices.Count > 0 ? list.CheckedIndices[0] : 0;
        ButtonAt("Copy to checked lights", 15, 410, 205, () =>
        {
            if (list.SelectedItem is not Light from) return;
            var v = draft[from.Address];
            foreach (Light to in list.CheckedItems)
            {
                if (powers[from.Address] && !Compatible(to, v)) continue;
                powers[to.Address] = powers[from.Address];
                if (powers[to.Address]) draft[to.Address] = v;
            }
        }, dialog);
        void Commit(bool run)
        {
            if (title.Text.Trim() == "" || list.CheckedItems.Count == 0) { MessageBox.Show(dialog, "Enter a name and check at least one light."); return; }
            var scene = new Dictionary<ulong, Look>(); var on = new Dictionary<ulong, bool>();
            foreach (Light l in list.CheckedItems)
            {
                var v = draft[l.Address];
                if (powers[l.Address] && (!l.Supports(v) || v.Mode == 3 && string.IsNullOrEmpty(v.Native))) { MessageBox.Show(dialog, "Choose a supported setting for " + l.Name); return; }
                scene[l.Address] = v; on[l.Address] = powers[l.Address];
            }
            var item = new Preset(title.Text.Trim(), new(), scene, Power: on);
            if (existing == null) library.Scenes.Insert(0, item); else library.Scenes[library.Scenes.IndexOf(existing)] = item;
            dialog.Close(); if (run) RunScene(item); else RefreshPanel();
        }
        if (existing != null) ButtonAt("Delete", 15, 471, 95, () =>
        {
            if (MessageBox.Show(dialog, "Delete this scene?", "LightStudio", MessageBoxButtons.YesNo) != DialogResult.Yes) return;
            library.Scenes.Remove(existing); dialog.Close(); RefreshPanel();
        }, dialog);
        ButtonAt("Cancel", 230, 471, 98, dialog.Close, dialog);
        ButtonAt("Save", 338, 471, 102, () => Commit(false), dialog);
        ButtonAt("Save && apply", 450, 471, 165, () => Commit(true), dialog, chosen: true);
        dialog.ShowDialog(this);
    }
}
