using System.Text.Json;
sealed partial class PanelApp{
 [STAThread] static int Main(){
    string path=Path.Combine(Path.GetTempPath(),"LightStudio-WinForms-check.txt");
    try{
        ApplicationConfiguration.Initialize();
        using(var app=new PanelApp()){
            app.Test();
        }
        File.WriteAllText(path,"Passed: 3-column layout, power halves, device selection, RGB, 17 effects, Nanoleaf palette and preset, scene power, Manage, reorder, save/reload");
        return 0;
    }catch(Exception e){File.WriteAllText(path,e.ToString());return 1;}
    finally{Directory.Delete(Home,true);}
 }
 void Test(){
    void Check(bool condition,string label){if(!condition)throw new Exception(label);}
    library.Lights.Add(new(1,"TL60"));library.Lights.Add(new(2,"Nanoleaf"){Kind="Nanoleaf"}); library.Lights.Add(new(3,"Govee"){Kind="Govee"});
    catalogs[2]=new(){["Aurora"]=[Color.Red,Color.Green]};
    Select(1);
    Check(deviceTiles[0].Top==deviceTiles[2].Top&&deviceTiles[3].Top>deviceTiles[2].Top,"grid");
    Check(powerOn!.Width==powerOff!.Width&&powerOn.Right==powerOff.Left,"power");
    Check(Targets.Single().Address==1,"single selection");
    look=new Look(Mode:1);Render();
    Check(body.Controls.OfType<Wheel>().Count()==1,"RGB");
    for(int i=1;i<=17;i++){look=new Look(Mode:2,Fx:i);Render();}
    Select(2);look=new Look(Mode:3,Native:"Aurora");Render();
    AddCurrent(library.Sections[0],look);
    Check(active!.Value.Native=="Aurora","add native");
    var preset=active;
    Select(3);editing=true;Render();
    Check(!body.Controls.OfType<Button>().Any(b=>b.Text.Contains("Aurora")),"scope");
    MoveLight(library.Lights[3],library.Lights[0]);
    Check(library.Lights[0].Address==3,"order");
    var scene=new Preset("Night",new(),new(){[1]=new Look(Mode:1),[2]=preset.Value},Power:new(){[1]=false,[2]=true});
    library.Scenes.Add(scene); RunScene(scene);
    managing=true;
    foreach(var group in new[]{"NEEWER","amaran","Nanoleaf","Govee","Scenes","Access"})openGroups.Add(group);
    Render();
    var saved=JsonSerializer.Deserialize<Library>(File.ReadAllText(FileName))!;
    Check(saved.Focus==3&&saved.Scenes.Single().Power![1]==false&&saved.Sections[0].Items[0].Value.Native=="Aurora","save");
 }
}
