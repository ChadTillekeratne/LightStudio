"""Build the x64 Windows installer on macOS or Windows."""
from pathlib import Path
import hashlib, os, shutil, subprocess, urllib.request, zipfile

os.chdir(Path(__file__).resolve().parent)
subprocess.run(["dotnet", "run", "--project", "../../tests/Windows", "--", "../../tests/Windows/packets.txt"], check=True)
out = Path("bin/release-win")
if out.exists():
    shutil.rmtree(out)
subprocess.run(["dotnet", "publish", "LightStudio.csproj", "-c", "Release", "-o", str(out)], check=True)
archive = Path("bin/node.zip")
release = "node-v22.24.0-win-x64"
if not archive.exists():
    urllib.request.urlretrieve(f"https://nodejs.org/dist/v22.24.0/{release}.zip", archive)
if hashlib.sha256(archive.read_bytes()).hexdigest() != "4263b6f719b291ceec663d4416100e745429f3981e76eb97d362409e635e3366":
    archive.unlink()
    raise SystemExit("Node archive checksum failed")
mesh = out / "Mesh"
mesh.mkdir(exist_ok=True)
for name in ["crypto.mts","effects.mts","packets.mts","telink.mts","LICENSE"]:
    shutil.copy(Path("../Mesh/vendor") / name, mesh)
shutil.copy("link.mjs", mesh)
for name in ["transfer.mjs","discovery.mjs"]:
    shutil.copy(Path("../Mesh")/name,mesh)
for name in ["link.mjs","pairing.mjs"]:
    src=Path("../Mesh")/name
    (mesh/("controller.mjs" if name=="link.mjs" else name)).write_text(src.read_text().replace("./vendor/","./"))

shutil.copy("README.txt", out)
with zipfile.ZipFile(archive) as z:
    (out / "node.exe").write_bytes(z.read(release + "/node.exe"))
    (mesh / "Node-LICENSE").write_bytes(z.read(release + "/LICENSE"))
subprocess.run(["node","test-import.mjs"], check=True)
subprocess.run(["makensis","-V2","installer.nsi"], check=True)
with zipfile.ZipFile("bin/LightStudio-Windows-x64.zip","w",zipfile.ZIP_DEFLATED) as z:
    for path in [out/"LightStudio.exe",out/"node.exe",out/"README.txt",*mesh.iterdir()]:
        z.write(path,path.relative_to(out))
