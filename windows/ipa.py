"""Static package sanity checks. Never extract or execute an IPA."""
import pathlib
import plistlib
import re
import sys
import zipfile

def check(path):
    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        if len(set(names)) != len(names) or len(names) > 20000:
            raise ValueError("Doppelte Einträge oder zu viele Dateien.")
        for item in z.infolist():
            name=item.filename
            if (name.startswith("/") or "\\" in name or ".." in name.split("/") or
                    ":" in name or item.flag_bits & 1 or (item.external_attr >> 16) & 0o170000 == 0o120000):
                raise ValueError("Unzulässige ZIP-Struktur.")
        roots=[n for n in names if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist",n)]
        if len(roots)!=1:
            raise ValueError("Genau eine App erwartet.")
        def read(name):
            if z.getinfo(name).file_size > 1_000_000:
                raise ValueError("Info.plist zu groß.")
            value=plistlib.loads(z.read(name))
            if not isinstance(value,dict):
                raise ValueError("Info.plist ungültig.")
            return value
        info=read(roots[0])
        base=roots[0][:-len("Info.plist")]
        main=info.get("CFBundleIdentifier","")
        executable=info.get("CFBundleExecutable","")
        if not re.fullmatch(r"[\w.-]+",executable) or not main or base+executable not in names:
            raise ValueError("App-Kennung oder Programm fehlt.")
        if 2 not in info.get("UIDeviceFamily",[]):
            raise ValueError("iPad-Gerätefamilie fehlt.")
        tests=[n for n in names if n.startswith(base+"PlugIns/") and n.endswith(".xctest/Info.plist")]
        if tests:
            if len(tests)!=1 or read(tests[0]).get("CFBundleIdentifier")!=main+".tests":
                raise ValueError("XCTest-Kennung passt nicht zum Runner.")
            return "Runner-Struktur mit .tests vorhanden"
        if main!="local.touchlab.ipad" or executable!="TouchLab":
            raise ValueError("Kein unsignierter TouchLab-Client.")
        return "TouchLab-Struktur für iPad vorhanden"

if __name__=="__main__":
    print(check(pathlib.Path(sys.argv[1]))+". Weder Signatur noch Laufzeit geprüft.")
