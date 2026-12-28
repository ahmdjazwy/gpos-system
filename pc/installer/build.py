# -*- coding: utf-8 -*-
"""بناء G-POS-Pro.exe ثم (إن وُجد Inno Setup) ملف التثبيت G-POS-Pro-Setup.exe."""
import shutil
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import installer_config as ic  # noqa: E402

SEP = ";" if sys.platform.startswith("win") else ":"


def pyinstaller_cmd() -> list:
    cmd = [sys.executable, "-m", "PyInstaller", "--noconfirm", "--windowed",
           "--name", ic.EXE_NAME]
    icon = ic.ROOT / "assets" / "logo" / "gpos_icon.ico"
    if icon.exists():
        cmd += ["--icon", str(icon)]
    for d in ic.DATA_DIRS:
        cmd += ["--add-data", f"{d}{SEP}{d}"]
    for m in ic.HIDDEN_IMPORTS:
        cmd += ["--hidden-import", m]
    for m in ic.COLLECT_ALL:
        cmd += ["--collect-all", m]
    return cmd + ["main.py"]


def iss_text() -> str:
    return f"""[Setup]
AppName={ic.APP_NAME}
AppVersion={ic.APP_VERSION}
AppPublisher={ic.PUBLISHER}
DefaultDirName={{localappdata}}\\{ic.EXE_NAME}
DefaultGroupName={ic.APP_NAME}
PrivilegesRequired=lowest
OutputBaseFilename={ic.OUTPUT_NAME}
OutputDir=..\\installer_output
Compression=lzma
SolidCompression=yes
SetupIconFile=..\\assets\\logo\\gpos_icon.ico
UninstallDisplayIcon={{app}}\\{ic.EXE_NAME}.exe

[Files]
Source: "..\\dist\\{ic.EXE_NAME}\\*"; DestDir: "{{app}}"; Flags: recursesubdirs ignoreversion
; ملاحظة: قاعدة البيانات والنسخ الاحتياطية تنشأ بجانب البرنامج ولا يلمسها المثبّت عند التحديث

[Icons]
Name: "{{group}}\\{ic.APP_NAME}"; Filename: "{{app}}\\{ic.EXE_NAME}.exe"
Name: "{{autodesktop}}\\{ic.APP_NAME}"; Filename: "{{app}}\\{ic.EXE_NAME}.exe"

[Run]
Filename: "{{app}}\\{ic.EXE_NAME}.exe"; Description: "تشغيل {ic.APP_NAME}"; Flags: nowait postinstall skipifsilent
"""


def build() -> None:
    subprocess.check_call(pyinstaller_cmd(), cwd=str(ic.ROOT))
    iss = ic.ROOT / "installer" / "gpos.iss"
    iss.write_text(iss_text(), encoding="utf-8-sig")
    iscc = shutil.which("iscc") or next(
        (p for p in (r"C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
                     r"C:\Program Files\Inno Setup 6\ISCC.exe") if Path(p).exists()), None)
    if iscc:
        subprocess.check_call([iscc, str(iss)])
        print("Installer ready: installer_output\\" + ic.OUTPUT_NAME + ".exe")
    else:
        print("Inno Setup not found: skipped the installer step.")
        print("Install it from https://jrsoftware.org/isdl.php then run build.bat again,")
        print("or just copy dist\\" + ic.EXE_NAME + " to the target PC.")


if __name__ == "__main__":
    build()
