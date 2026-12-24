"""Publish the offline Windows UI test in an isolated source tree."""
from pathlib import Path
import shutil
import subprocess
import tempfile

here = Path(__file__).resolve().parent
src = here.parents[1] / "src/Windows"
with tempfile.TemporaryDirectory() as work:
    temp = Path(work)
    for path in [*src.glob("*.cs"),src/"LightStudio.csproj",here/"Verify.cs"]:
        shutil.copy(path,temp)
    main = temp/"Program.cs"
    original = main.read_text()
    home = 'Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LightStudio")'
    if original.count(home) != 1:
        raise RuntimeError("Cannot isolate test library")
    main.write_text(original.replace(home,'Directory.CreateTempSubdirectory("LightStudio-check-").FullName')
                    .replace("static void Main(string[] args)","static void TrayMain(string[] args)"))
    subprocess.run(["dotnet","publish","-c","Release","-o",str(here.parents[1]/".build/windows-check")],cwd=temp,check=True)
