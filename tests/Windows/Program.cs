using System.Text.Json;
var packets = new List<string>();
void Add(byte[] bytes) => packets.Add(Convert.ToHexString(bytes));
foreach(ulong address in new ulong[]{0,0x010203040506}){
    Add(Commands.Packet(address,0x81,1));
    Add(Commands.Packet(address,0x81,2));
    Add(new Look().Packet(address));
    Add(new Look(Mode:1,Hue:300).Packet(address));
    if(address!=0)for(int fx=1;fx<=17;fx++)Add(new Look(Mode:2,Fx:fx).Packet(address));
}
if(!packets.SequenceEqual(File.ReadAllLines(args[0])))throw new Exception("Windows and Swift commands differ");
var lib=new Library();
lib.Sections[0].Items.Add(new("Scene",new(),new(){[42]=new(Mode:2)}));
var copy=JsonSerializer.Deserialize<Library>(JsonSerializer.Serialize(lib))!;
if(copy.Sections[0].Items.Last().Scene![42].Mode!=2)throw new Exception("Scene lost");
Console.WriteLine($"Matched {packets.Count} Swift packets and verified scene persistence");
