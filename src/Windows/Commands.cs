static class Commands
{
    public static byte[] Packet(ulong address, int tag, params int[] fields)
    {
        int outer = tag switch { 0x81 => 0x8d, 0x86 => 0x8f, 0x87 => 0x90, 0x8b => 0x91, _ => throw new ArgumentException() };
        if (address == 0) { outer = tag; if (tag == 0x87) fields = [.. fields[..3], 0, 0]; }
        var data = new List<byte> { 0x78, (byte)outer, (byte)((address == 0 ? 0 : 7) + fields.Length) };
        if (address != 0) for (int i = 40; i >= 0; i -= 8) data.Add((byte)(address >> i));
        if (address != 0) data.Add((byte)tag);
        foreach (int field in fields) data.Add(checked((byte)field));
        data.Add((byte)data.Sum(x => (int)x));
        return data.ToArray();
    }
}
