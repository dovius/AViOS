"""Check the actual archive as read by independent tools, without installing it."""
import io
import plistlib
import re
import struct
import tarfile
import tempfile
from pathlib import Path
from subprocess import check_output as run

deb = Path("dist/AViOS_3.1-1_iphoneos-arm64.deb")
assert run(["ar", "-t", deb]).splitlines() == [b"debian-binary", b"control.tar.gz", b"data.tar.gz"]
assert run(["ar", "-p", deb, "debian-binary"]) == b"2.0\n"
base = Path("var/jb/Applications/LiveViewUSB.app")
with tempfile.TemporaryDirectory() as tmp:
    app = Path(tmp) / base
    for part in ("control", "data"):
        raw = run(["ar", "-p", deb, f"{part}.tar.gz"])
        with tarfile.open(fileobj=io.BytesIO(raw), mode="r:gz") as archive:
            names = set()
            for item in archive:
                path = Path(item.name)
                assert path not in names and not path.is_absolute() and ".." not in path.parts
                names.add(path)
                assert item.uid == item.gid == 0 and (item.isdir() or item.isreg())
                executable = item.isdir() or path.name in ("postinst", "prerm", "LiveViewUSB")
                assert item.mode == (0o755 if executable else 0o644), path
                if part == "control":
                    assert item.isfile() and archive.extractfile(item).read() == (Path("package") / path).read_bytes()
                else:
                    assert path == base or base in path.parents
                    if item.isfile():
                        dst = Path(tmp) / path
                        dst.parent.mkdir(parents=True, exist_ok=True)
                        dst.write_bytes(archive.extractfile(item).read())
                        dst.chmod(item.mode)
            if part == "control":
                assert names == set(map(Path, ("control", "postinst", "prerm")))
    fields = (Path("package") / "control").read_text().splitlines()
    info = plistlib.loads((app / "Info.plist").read_bytes())
    assert "Architecture: iphoneos-arm64" in fields and "Version: 3.1-1" in fields and "Name: AViOS" in fields
    assert "Package: " + info["CFBundleIdentifier"] in fields and info["MinimumOSVersion"] == "15.0"
    assert info["CFBundleShortVersionString"] == "3.1" and info["CFBundleVersion"] == "6"
    assert info["CFBundleIdentifier"] == "lt.gytukas.liveviewusb" and info["CFBundleDisplayName"] == "AViOS"
    icons = info["CFBundleIcons"]
    assert set(icons["CFBundleAlternateIcons"]) == {"Tiger", "Leopard"}
    for icon in [icons["CFBundlePrimaryIcon"], *icons["CFBundleAlternateIcons"].values()]:
        for scale in (2, 3):
            name = f'{icon["CFBundleIconFiles"][0]}@{scale}x.png'
            png = (app / name).read_bytes()
            assert png == (Path("app") / name).read_bytes()
            assert struct.unpack_from(">IIBB", png, 16) == (60 * scale, 60 * scale, 8, 2), name
    assert info["CFBundleDevelopmentRegion"] == "en"
    assert info["NSMicrophoneUsageDescription"] and info["NSPhotoLibraryAddUsageDescription"]
    assert info["UIFileSharingEnabled"] and info["LSSupportsOpeningDocumentsInPlace"]
    for script, action, flag in (("postinst", "configure", "-p"), ("prerm", "remove", "-u")):
        body = (Path("package") / script).read_text()
        assert body.startswith("#!/var/jb/bin/sh\n")
        assert f'if [ "$1" = {action} ]; then\n    /var/jb/usr/bin/uicache {flag} /{base}\nfi' in body
        run(["/bin/sh", "-n", Path("package") / script])
    exe = app / info["CFBundleExecutable"]
    binary = exe.read_bytes()
    for label in ("AViOS 3.1", "Geek Mode", "geekPosition", "panOverlay:", "capture_loss", "LVOverlay",
                  "Clips storage unavailable.", "USB QUIET", "NO INPUT", "recordWide:delayMS:",
                  "finishTake:", "toggleMeters", "record_start", "record_stop", "headphoneUID", "setAlternateIconName:completionHandler:"):
        assert label.encode() in binary or label.encode("utf-16le") in binary, label
    assert run(["lipo", "-archs", exe]).strip() == b"arm64"
    assert re.search(rb"\biOS\s+15\.0\s+15\.6\b", run(["dyld_info", "-platform", exe]))
    run(["dyld_info", "-validate_only", exe])
    for library in run(["otool", "-L", exe]).splitlines()[1:]:
        assert library.strip().startswith((b"/System/Library/Frameworks/", b"/usr/lib/"))
    run(["codesign", "--verify", "--strict", app])
    signed = plistlib.loads(run(["codesign", "-d", "--entitlements", "-", "--xml", exe]))
    assert signed == plistlib.loads(Path("app/USB.entitlements").read_bytes())
    assert signed["application-identifier"] == signed["com.apple.private.security.container-required"] == info["CFBundleIdentifier"]
    assert signed["platform-application"] and "AppleUSBHostInterfaceUserClient" in signed["com.apple.security.exception.iokit-user-client-class"]
    assert not signed.get("com.apple.private.security.no-sandbox")
    assert not signed.get("com.apple.private.security.no-container")
print("OK   Debian rootless, scripts, bundle, iOS arm64, system libraries, signature and USB entitlements")
