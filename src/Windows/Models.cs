sealed record Look(int Brightness = 25, int Temp = 4500, int Tint = 0, int Mode = 0, int Hue = 210, int Sat = 100,
    int Fx = 12, int Speed = 2, int Sparks = 4, int Low = 0, int First = 0, int Last = 360, int Warm = 2700, int Cool = 6500,
    int Palette = 0, bool ColorLoop = false, string? Native = null)
{
    public static readonly string[] Names = ["Lightning","Paparazzi","Faulty bulb","Explosion","Welding",
        "White flash","Color flash","White pulse","Color pulse","Police car","Candlelight","Hue loop",
        "White loop","Intensity loop","TV screen","Fireworks","Party"];
    public string Description => Mode switch { 3 => Native ?? "Nanoleaf Scenes", 1 => $"{Hue}° · {Sat}%", 2 => Names[Fx - 1], _ => $"{Temp} K" };
    public int[] Fields()
    {
        int b = Brightness, t = Temp / 100, g = Tint + 50, s = Speed, k = Sparks, p = Palette, m = Math.Min(Low, b);
        int h = Hue & 255, j = Hue >> 8, a = Math.Min(First, Last), z = Math.Max(First, Last);
        int[] values = Fx switch
        {
            1 => [b, t, s],
            2 or 3 or 6 or 8 => [b, t, g, s],
            4 => [b, t, g, s, k],
            5 or 15 => [m, b, t, g, s],
            7 or 9 => [b, h, j, Sat, s],
            10 or 17 => [b, p, s],
            11 => [m, b, t, g, s, k],
            12 => [b, a & 255, a >> 8, z & 255, z >> 8, s],
            13 => [b, Math.Min(Warm, Cool) / 100, Math.Max(Warm, Cool) / 100, s],
            14 when ColorLoop => [1, m, b, h, j, 0, s],
            14 => [0, m, b, 0, 0, t, s],
            16 => [b, p, s, k],
            _ => throw new ArgumentException()
        };
        return [Fx, .. values];
    }
    public byte[] Packet(ulong address) => Mode switch
    {
        1 => Commands.Packet(address, 0x86, Hue & 255, Hue >> 8, Sat, Brightness),
        2 => Commands.Packet(address, 0x8b, Fields()),
        _ => Commands.Packet(address, 0x87, Brightness, Temp / 100, Tint + 50, 4)
    };
}
sealed record Preset(string Name, Look Value, Dictionary<ulong, Look>? Scene = null, HashSet<ulong>? Devices = null, Dictionary<ulong, bool>? Power = null);
sealed record Section(string Name, List<Preset> Items, bool Collapsed = false);
sealed record Light(ulong Address, string Name)
{
    public Look Steady { get; set; } = new();
    public string? Kind { get; set; }
    public string? Host { get; set; }
    public string? Identity { get; set; }
    public int Node { get; set; }
    public bool Mesh => Address == 0 || Kind == "amaran";
    public bool Lan => Kind is "Govee" or "Nanoleaf";
    public bool Supports(Look v) => v.Mode switch { 0 => true, 1 => !Mesh, 2 => !Mesh && !Lan && !Legacy, 3 => Kind == "Nanoleaf", _ => false };
    public bool Legacy { get; set; }
}
sealed class Library
{
    public bool DevicesFirst { get; set; }
    public bool HideDevices { get; set; }
    public bool HideScenes { get; set; }
    public bool HidePresets { get; set; }
    public ulong Focus { get; set; }
    public List<Preset> Scenes { get; set; } = [];
    public void Upgrade()
    {
        foreach (var section in Sections)
        {
            Scenes.AddRange(section.Items.Where(p => p.Scene != null));
            section.Items.RemoveAll(p => p.Scene != null);
            for (int i = 0; i < section.Items.Count; i++)
            {
                var p = section.Items[i];
                if (p.Devices == null) section.Items[i] = p with { Devices = Lights.Where(l => l.Supports(p.Value)).Select(l => l.Address).ToHashSet() };
            }
        }
        if (Sections.Count == 1 && Sections[0].Name == "Presets") Sections[0] = Sections[0] with { Name = "" };
        if (!Sections.Any(s => s.Name == "")) Sections.Insert(0, new("", []));
    }
    public List<Light> Lights { get; set; } = [new(0, "Verge Max")];
    public List<Section> Sections { get; set; } = [new("Presets", [new("Warm", new(10, 3000)), new("Neutral", new(35, 4300)), new("Daylight", new(65, 5600))])];
}
