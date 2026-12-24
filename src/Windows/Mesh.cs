using System.Text.Json;
sealed partial class PanelApp
{
    readonly Dictionary<ulong, string> unpaired = new();
    string meshNote = "";
    string? exportPath;
    void MeshStatus(string text)
    {
        foreach (var l in library.Lights.Where(l => l.Mesh)) Status(l.Address, text);
    }
    Light MeshDevice(int node, string name)
    {
        var l = library.Lights.FirstOrDefault(l => l.Mesh && l.Node == node);
        if (l != null) return l;
        l = library.Lights.FirstOrDefault(l => l.Mesh && l.Node == 0);
        if (l == null)
        {
            l = new Light(NewId(), name) { Kind = "amaran" }; library.Lights.Add(l);
        }
        l.Node = node; Save(); return l;
    }
    void MeshEvent(JsonElement m)
    {
        if (m.TryGetProperty("devices", out var devices))
        {
            int primary = m.GetProperty("primary").GetInt32();
            var list = devices.EnumerateArray().OrderByDescending(e => e.GetProperty("id").GetInt32() == primary);
            foreach (var d in list) MeshDevice(d.GetProperty("id").GetInt32(), d.GetProperty("name").GetString() ?? "amaran");
            Render(true); return;
        }
        if (m.TryGetProperty("on", out var on))
        {
            int id = m.GetProperty("id").GetInt32();
            var l = MeshDevice(id, "amaran " + id);
            bool first = online.Add(l.Address); messages[l.Address] = "Bluetooth connected";
            if (Environment.TickCount64 >= ignore)
            {
                if (on.GetBoolean()) lit.Add(l.Address); else lit.Remove(l.Address);
                int temp = m.GetProperty("temp").TryGetInt32Safe(l.Steady.Temp);
                l.Steady = new Look((int)Math.Round(m.GetProperty("brightness").GetDouble()), Math.Clamp(temp, 2700, 6500));
                current[l.Address] = l.Steady;
                if (first && selected.Contains(l.Address) && !managing && active == null) { look = l.Steady; Render(true); }
            }
            UpdateState(); return;
        }
        if (m.TryGetProperty("archive", out var archive) && exportPath != null)
        {
            try { File.WriteAllBytes(exportPath, archive.GetBytesFromBase64()); meshNote = "Pairing exported. Use this file on one computer."; }
            catch { meshNote = "Could not write pairing file."; }
            exportPath = null;
        }
        if (m.TryGetProperty("imported", out _)) { meshNote = "Pairing imported"; radio.Retry(); }
        if (m.TryGetProperty("pairDone", out _)) { meshNote = "Paired. Waiting for configuration."; unpaired.Clear(); }
        foreach (var key in new[] { "pairError", "setupStatus", "failure" }) if (m.TryGetProperty(key, out var t)) meshNote = t.ToString();
        if (managing) Render(true);
    }
    void MeshControls()
    {
        ButtonAt("Scan amaran", 14, y, 118, () => { radio.Send(new { discover = true }); radio.Retry(); });
        ButtonAt("Export pairing", 136, y, 118, () => Transfer(true));
        ButtonAt("Import .lspair", 258, y, 118, () => Transfer(false)); y += 39;
        if (meshNote != "") { LabelAt(meshNote, 14, y, 362).Height = 48; y += 49; }
        foreach (var (id, name) in unpaired)
        {
            ButtonAt("Pair · " + name, 14, y, 362, () =>
            {
                if (MessageBox.Show(this, "Only pair your own unpaired amaran light. This shares network keys without a verification code. An unsuccessful pairing may require a Bluetooth reset. Continue?", "Pair " + name, MessageBoxButtons.YesNo) != DialogResult.Yes) return;
                meshNote = "Pairing " + name; radio.Pair(id, name); Render(true);
            }); y += 39;
        }
    }
    void Transfer(bool export)
    {
        using FileDialog file = export ? new SaveFileDialog { FileName = "LightStudio.lspair" } : new OpenFileDialog();
        file.Filter = "Encrypted LightStudio pairing|*.lspair";
        if (file.ShowDialog(this) != DialogResult.OK) return;
        using var dialog = new Form { Text = "Pairing password · 12 characters minimum", ClientSize = new Size(380, 105), StartPosition = FormStartPosition.CenterParent };
        var pw = new TextBox { UseSystemPasswordChar = true }; pw.SetBounds(14, 13, 350, 30); dialog.Controls.Add(pw);
        var ok = new Button { Text = export ? "Export" : "Import", DialogResult = DialogResult.OK, Enabled = false }; ok.SetBounds(245, 55, 119, 32);
        pw.TextChanged += (_, _) => ok.Enabled = pw.Text.Length >= 12;
        dialog.Controls.Add(ok); dialog.AcceptButton = ok;
        if (dialog.ShowDialog(this) != DialogResult.OK) return;
        try
        {
            if (!export && new FileInfo(file.FileName).Length > 1048576) throw new IOException();
            var archive = export ? null : Convert.ToBase64String(File.ReadAllBytes(file.FileName));
            exportPath = export ? file.FileName : null;
            radio.Send(new { transfer = export ? "export" : "import", transferID = Guid.NewGuid(), password = pw.Text, archive });
        }
        catch { MessageBox.Show(this, "Could not read pairing file."); }
    }
}
static class MeshFields
{
    public static int TryGetInt32Safe(this JsonElement value, int fallback) => value.ValueKind == JsonValueKind.Number && value.TryGetInt32(out int n) ? n : fallback;
}
