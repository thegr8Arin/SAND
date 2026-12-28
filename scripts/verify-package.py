"""Check the package and optionally the installed app without touching user data."""
import argparse
import hashlib
import html
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
SPARKLE = ROOT / ".build/artifacts/sparkle/Sparkle"
FRAMEWORK = Path("Frameworks/Sparkle.framework")


def verify(condition, detail):
    if not condition:
        raise SystemExit(f"Verification failed — {detail}")


def inventory(app):
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    expected = plistlib.loads((ROOT / "scripts/Info.plist").read_bytes())
    for name in ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion"):
        verify(info[name] == expected[name], name)
    verify(info == expected, "bundle settings or update key")
    source = next(SPARKLE.glob("Sparkle.xcframework/macos-*/Sparkle.framework"))
    framework = app / "Contents" / FRAMEWORK
    links = {str(FRAMEWORK / p.relative_to(source)): os.readlink(p)
             for p in source.rglob("*") if p.is_symlink()}
    actual = {str(p.relative_to(app / "Contents")): os.readlink(p)
              for p in app.rglob("*") if p.is_symlink()}
    verify(actual == links, "unexpected or missing framework links")
    for p in source.rglob("*"):
        if p.is_file() and not p.is_symlink():
            verify((framework / p.relative_to(source)).read_bytes() == p.read_bytes(), p.name)
    verify({p.relative_to(source) for p in source.rglob("*")} ==
           {p.relative_to(framework) for p in framework.rglob("*")}, "Sparkle inventory")
    paths = subprocess.check_output(["otool", "-l", app / "Contents/MacOS/SAND"], text=True)
    verify("path @executable_path/../Frameworks " in paths, "framework search path")
    return {
        str(file.relative_to(app / "Contents")): hashlib.sha256(file.read_bytes()).hexdigest()
        for file in (app / "Contents").rglob("*") if file.is_file() and framework not in file.parents
    }


def verify_installer(expanded):
    info = plistlib.loads((ROOT / "scripts/Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    minimum = info["LSMinimumSystemVersion"]
    app_id = info["CFBundleIdentifier"]
    dist = ET.parse(expanded / "Distribution")
    verify(dist.findtext("title") == "SAND", "installer title")
    verify(dist.find("options[@hostArchitectures='arm64'][@require-scripts='false']") is not None,
           "installer architecture and script policy")
    verify(dist.find(f"./volume-check/allowed-os-versions/os-version[@min='{minimum}']") is not None,
           "minimum macOS version")
    verify(dist.find(f"./pkg-ref/must-close/app[@id='{app_id}']") is not None, "running app check")
    verify(dist.findtext(f"./pkg-ref[@id='{app_id}.installer'][@version='{version}']") == "#payload.pkg",
           "package reference")
    component = expanded / "payload.pkg"
    metadata = ET.parse(component / "PackageInfo").getroot()
    verify(metadata.get("install-location") == "/Applications" and metadata.get("version") == version,
           "install location or version")
    verify(not (component / "Scripts").exists() and dist.find("script") is None,
           "unexpected installer scripts")
    resources = expanded / "Resources"
    for tag, name in (("welcome", "Welcome.rtf"), ("conclusion", "Finish.rtf")):
        verify(dist.find(f"{tag}[@file='{name}']") is not None, tag)
        template = (ROOT / "scripts/Installer" / name).read_text()
        expected = template.replace("@VERSION@", version).replace("@MIN_OS@", minimum)
        verify((resources / name).read_text() == expected, name)
    for tag in ("background", "background-darkAqua"):
        verify(dist.find(f"{tag}[@file='Sidebar.tiff']") is not None, tag)
    image = subprocess.check_output(
        ["sips", "-g", "pixelWidth", "-g", "pixelHeight", resources / "Sidebar.tiff"], text=True)
    verify("pixelWidth: 344" in image and "pixelHeight: 404" in image, "installer artwork")
    print(f"Verified SAND {version} installer, welcome and finish pages, and sidebar artwork")


def sign_release(folder, archive, notes, info):
    account = info["CFBundleIdentifier"]
    version = info["CFBundleShortVersionString"]
    keys = SPARKLE / "bin/generate_keys"
    signer = SPARKLE / "bin/sign_update"
    public_key = subprocess.check_output([keys, "--account", account, "-p"], text=True).strip()
    verify(public_key == info["SUPublicEDKey"], "wrong update signing key in Keychain")
    sign = [signer, "--account", account]
    signature = subprocess.check_output(sign + ["-p", archive], text=True).strip()
    subprocess.run(sign + ["--verify", archive, signature], check=True)
    namespace = "http://www.andymatuschak.org/xml-namespaces/sparkle"
    ET.register_namespace("sparkle", namespace)
    sparkle = "{" + namespace + "}"
    rss = ET.Element("rss", version="2.0")
    channel = ET.SubElement(rss, "channel")
    ET.SubElement(channel, "title").text = "SAND for macOS"
    ET.SubElement(channel, sparkle + "bundleIdentifier").text = account
    item = ET.SubElement(channel, "item")
    ET.SubElement(item, "title").text = "SAND " + version
    ET.SubElement(item, sparkle + "version").text = info["CFBundleVersion"]
    ET.SubElement(item, sparkle + "shortVersionString").text = version
    ET.SubElement(item, sparkle + "minimumSystemVersion").text = info["LSMinimumSystemVersion"]
    ET.SubElement(item, "description").text = (
        "<p>" + html.escape(notes) + "</p><p>Install Update will close and reopen SAND.</p>")
    prefix = info["SUFeedURL"].removesuffix("/latest/download/appcast.xml")
    verify(prefix.endswith("/releases"), "expected GitHub release feed")
    ET.SubElement(item, "enclosure", {
        "url": f"{prefix}/download/v{version}/{archive.name}", "type": "application/octet-stream",
        "length": str(archive.stat().st_size), sparkle + "edSignature": signature})
    path = folder / "appcast.xml"
    ET.indent(rss)
    ET.ElementTree(rss).write(path, encoding="utf-8", xml_declaration=True)
    subprocess.run(sign + [path], check=True)
    subprocess.run(sign + ["--verify", path], check=True)
    return path


def stage_release(bundle, files, notes):
    info = plistlib.loads((bundle / "Contents/Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    target = DIST / f"v{version}"
    verify(not target.exists(), f"{target} already exists")
    with tempfile.TemporaryDirectory(dir=DIST) as work, tempfile.TemporaryDirectory() as check:
        folder = Path(work) / "release"
        folder.mkdir()
        base = f"SAND-{version}-macOS-arm64"
        package, archive = folder / (base + ".pkg"), folder / (base + ".zip")
        shutil.copyfile(DIST / "SAND-local.pkg", package)
        subprocess.run(["ditto", "-c", "-k", "--norsrc", "--noextattr", "--keepParent",
                        bundle, archive], check=True)
        extracted = Path(check) / "unpacked"
        subprocess.run(["ditto", "-x", "-k", archive, extracted], check=True)
        verify(inventory(extracted / "SAND.app") == files, "zip differs from installer")
        feed = sign_release(folder, archive, notes, info)
        checksums = "".join(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}\n"
                            for p in (package, archive, feed))
        (folder / "SHA256SUMS").write_text(checksums)
        folder.rename(target)
    print(f"Verified and staged both downloads in {target.relative_to(ROOT)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--installed", action="store_true")
    parser.add_argument("--release", metavar="NOTES",
                        help="Sign the app zip and feed with a short release description and stage the downloads")
    args = parser.parse_args()
    subprocess.run(["shasum", "-a", "256", "-c", "SHA256SUMS"], cwd=DIST, check=True)
    with tempfile.TemporaryDirectory(prefix="sand-check-") as work:
        expanded = Path(work) / "expanded"
        subprocess.run(["pkgutil", "--expand-full", DIST / "SAND-local.pkg", expanded], check=True)
        verify_installer(expanded)
        packages = list(expanded.rglob("SAND.app"))
        verify(len(packages) == 1, "expected one app")
        bundle = packages[0]
        verify(bundle == expanded / "payload.pkg/Payload/SAND.app", "unexpected app location")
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
        print(f"Verified Sparkle and {len(files)} app files including artwork and notices")
        if args.installed:
            verify(inventory(Path("/Applications/SAND.app")) == files, "installed copy differs")
            print("Installed application matches the full package payload")
        if args.release:
            stage_release(bundle, files, args.release)


if __name__ == "__main__":
    main()
