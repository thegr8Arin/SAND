"""Check the package and optionally the installed app without touching user data."""
import argparse
import hashlib
from pathlib import Path
import plistlib
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"


def verify(condition, detail):
    if not condition:
        raise SystemExit(f"Verification failed — {detail}")


def inventory(app):
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    expected = plistlib.loads((ROOT / "scripts/Info.plist").read_bytes())
    for name in ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion"):
        verify(info[name] == expected[name], name)
    for path in app.rglob("*"):
        verify(not path.is_symlink(), f"unexpected symlink {path.name}")
    return {
        str(file.relative_to(app / "Contents")): hashlib.sha256(file.read_bytes()).hexdigest()
        for file in (app / "Contents").rglob("*") if file.is_file()
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--installed", action="store_true")
    args = parser.parse_args()
    subprocess.run(["shasum", "-a", "256", "-c", "SHA256SUMS"], cwd=DIST, check=True)
    with tempfile.TemporaryDirectory(prefix="sand-check-") as work:
        expanded = Path(work) / "expanded"
        subprocess.run(["pkgutil", "--expand-full", DIST / "SAND-local.pkg", expanded], check=True)
        packages = list(expanded.rglob("SAND.app"))
        verify(len(packages) == 1, "expected one app")
        bundle = packages[0]
        files = inventory(bundle)
        expected = {"Info.plist", "MacOS/SAND", "_CodeSignature/CodeResources", "Resources/SAND.icns",
                    "Resources/SAND_SAND.bundle/Contents/Info.plist"}
        prefix = "Resources/SAND_SAND.bundle/Contents/Resources/"
        source = {prefix + name: ROOT / "SAND/Resources" / name
                  for name in ("spritesheet-extended.png", "atlas-manifest.json")}
        for file in (ROOT / "ThirdParty").rglob("*"):
            if file.is_file() and not file.name.startswith("."):
                source["Resources/" + str(file.relative_to(ROOT))] = file
        source["Resources/ThirdParty/SAND-LICENSE"] = ROOT / "LICENSE"
        expected.update(source)
        verify(set(files) == expected, f"unexpected or missing files {set(files) ^ expected}")
        for name, path in source.items():
            verify(files[name] == hashlib.sha256(path.read_bytes()).hexdigest(), name)
        print(f"Verified {len(files)} files including artwork and notices")
        if args.installed:
            verify(inventory(Path("/Applications/SAND.app")) == files, "installed copy differs")
            print("Installed application matches the full package payload")


if __name__ == "__main__":
    main()
