"""Verify Windows payloads on macOS and create a VM-ready CD image."""
from pathlib import Path
import hashlib, shutil, subprocess, tempfile, zipfile

base = Path(__file__).resolve().parent / "bin"
payload = base / "release-win"
setup = base / "LightStudio-Setup-x64.exe"
out = base / "LightStudio-Windows.iso"
def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)
    stage = root / "disc"
    stage.mkdir()
    shutil.copy(setup, stage / "Setup.exe")
    (stage / "Install and validate.cmd").write_text(r'''@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -NonInteractive -Command "$ErrorActionPreference='Stop'; try { if((Get-FileHash .\Setup.exe).Hash -ne 'SETUP_HASH'){throw 'Installer integrity check failed'}; if(Get-Process LightStudio -ErrorAction SilentlyContinue){throw 'Quit LightStudio before updating'}; $p=Start-Process .\Setup.exe -ArgumentList '/S' -PassThru -Wait; if($p.ExitCode -ne 0){throw 'Setup failed'}; $dir=Join-Path $env:LOCALAPPDATA 'Programs\LightStudio'; $app=Join-Path $dir 'LightStudio.exe'; Get-Content .\Payload.txt | ForEach-Object { $hash,$name=$_ -split ' ',2; if((Get-FileHash (Join-Path $dir $name)).Hash -ne $hash){throw ('File mismatch '+$name)} }; if(!(Test-Path (Join-Path ([Environment]::GetFolderPath('Programs')) 'LightStudio.lnk'))){throw 'Start menu shortcut missing'}; $proc=Start-Process $app -PassThru; Start-Sleep 8; $proc.Refresh(); if($proc.HasExited -or !$proc.Responding -or !$proc.WaitForInputIdle(5000)){throw 'Window did not open'}; if(!(Get-CimInstance Win32_Process -Filter ('ParentProcessId='+$proc.Id) | Where-Object Name -eq 'node.exe')){throw 'Mesh helper missing'}; Write-Host 'PASS - installed payload, shortcut, responsive process and mesh helper' -ForegroundColor Green; Get-PnpDevice -Class Bluetooth -PresentOnly -ErrorAction SilentlyContinue | Select-Object FriendlyName,Status; exit 0 } catch { Write-Host $_.Exception.Message -ForegroundColor Red; exit 1 }"
set result=%errorlevel%
pause
exit /b %result%
'''.replace("SETUP_HASH",digest(setup)),encoding="ascii",newline="\r\n")
    subprocess.run(["7zz","x","-o"+str(root/"nsis"),str(setup)],check=True,stdout=subprocess.DEVNULL)
    with zipfile.ZipFile(base/"LightStudio-Windows-x64.zip") as z:
        z.extractall(root/"portable")
    lines=[]
    for path in sorted(payload.rglob("*")):
        if not path.is_file() or path.suffix == ".pdb": continue
        name=path.relative_to(payload)
        for kind in ["nsis","portable"]:
            if digest(root/kind/name)!=digest(path):
                raise RuntimeError(f"{name} differs in {kind}")
        lines.append(digest(path)+" "+str(name).replace("/","\\"))
    (stage/"Payload.txt").write_text("\r\n".join(lines)+"\r\n",encoding="ascii")
    print("Verified",len(lines),"files in installer and ZIP")
    subprocess.run(["hdiutil","makehybrid","-o",str(root/"LightStudio.iso"),str(stage),"-iso","-joliet","-default-volume-name","LightStudio"],check=True)
    shutil.copy(root/"LightStudio.iso",out)
    print(out)
