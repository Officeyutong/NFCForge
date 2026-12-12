#!/usr/bin/env python3
"""Verify one scheme's built .deb package and collect release artifacts into dist/."""

from pathlib import Path
import argparse
import hashlib
import json
import plistlib
import shutil
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SCHEMES = {
    "rootful": ("iphoneos-arm", ""),
    "rootless": ("iphoneos-arm64", "var/jb"),
    "roothide": ("iphoneos-arm64e", ""),
}


def macho_slices(path: Path):
    data = path.read_bytes()
    if data[:4] == b"\xca\xfe\xba\xbe":
        count = struct.unpack_from(">I", data, 4)[0]
        return [struct.unpack_from(">II", data, 8 + i * 20) for i in range(count)]
    assert data[:4] == b"\xcf\xfa\xed\xfe", f"Expected a 64-bit Mach-O binary: {path}"
    return [struct.unpack_from("<II", data, 4)]


def verify_arm64e_cfstring_auth(path: Path):
    buf = path.read_bytes()
    assert buf[:4] == b"\xca\xfe\xba\xbe", "Expected fat Mach-O for tweak"
    nfat = struct.unpack_from(">I", buf, 4)[0]
    checked = 0
    for i in range(nfat):
        ct, cst, off, sz, _ = struct.unpack_from(">IIIII", buf, 8 + i * 20)
        if ct == 0x0100000C and (cst & 0xFFFFFF) == 2:
            _, _, _, _, ncmds, _, _, _ = struct.unpack_from("<IIIIIIII", buf, off)
            pos = off + 32
            for _ in range(ncmds):
                cmd, cmdsz = struct.unpack_from("<II", buf, pos)
                if cmd == 0x19:
                    seg = buf[pos + 8 : pos + 24].split(b"\x00", 1)[0].decode("ascii", "ignore")
                    nsects = struct.unpack_from("<I", buf, pos + 64)[0]
                    so = pos + 72
                    for _ in range(nsects):
                        sect = buf[so : so + 16].split(b"\x00", 1)[0].decode("ascii", "ignore")
                        _, ssz, foff = struct.unpack_from("<QQI", buf, so + 32)
                        if seg == "__DATA_CONST" and sect == "__cfstring":
                            for rel in range(0, ssz, 32):
                                val = struct.unpack_from("<Q", buf, off + foff + rel)[0]
                                auth = (val >> 63) & 1
                                bind = (val >> 62) & 1
                                key = (val >> 49) & 3
                                div = (val >> 32) & 0xFFFF
                                assert auth == 1 and bind == 1 and key == 2 and div == 0x6AE1, (
                                    f"Invalid arm64e __cfstring bind at +0x{rel:x}: 0x{val:016x}"
                                )
                                checked += 1
                        so += 80
                pos += cmdsz
    assert checked > 0, "Expected at least one arm64e __cfstring entry"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scheme", choices=SCHEMES, default="roothide")
    args = parser.parse_args()
    arch, prefix = SCHEMES[args.scheme]
    version = (ROOT / "VERSION").read_text().strip()
    build = (ROOT / "BUILD_NUMBER").read_text().strip()
    package = ROOT / "packages" / f"com.nfcforge.suite_{version}_{arch}.deb"
    assert package.is_file(), f"Expected package missing: {package.name}"

    for field, value in [
        ("Version", version),
        ("Architecture", arch),
        ("Package", "com.nfcforge.suite"),
    ]:
        actual = subprocess.check_output(["dpkg-deb", "-f", str(package), field], text=True).strip()
        assert actual == value, f"Field {field}: expected {value!r}, got {actual!r}"

    with tempfile.TemporaryDirectory(prefix="deb-check-") as folder_str:
        folder = Path(folder_str)
        subprocess.run(["dpkg-deb", "-x", str(package), str(folder)], check=True)
        subprocess.run(["dpkg-deb", "-e", str(package), str(folder / "DEBIAN")], check=True)

        app = folder / prefix / "Applications/NFCForge.app"
        assert list(folder.rglob("NFCForge.app")) == [app], f"Unexpected app install prefix: {list(folder.rglob('NFCForge.app'))}"
        assert (app / "NFCForge").is_file(), "App executable missing"
        assert (0x0100000C, 0) in macho_slices(app / "NFCForge"), "App arm64 slice missing"

        cli = folder / prefix / "usr/bin/nfcforge"
        assert cli.is_file(), f"CLI binary missing at {cli}"
        assert (0x0100000C, 0) in macho_slices(cli), "CLI arm64 slice missing"

        tweak = folder / prefix / "Library/MobileSubstrate/DynamicLibraries/NFCForgeNFCD.dylib"
        tweak_plist = tweak.with_suffix(".plist")
        assert tweak.is_file() and tweak_plist.is_file(), "NFCForgeNFCD tweak or filter plist missing"
        flt = plistlib.loads(tweak_plist.read_bytes())
        assert "nfcd" in flt["Filter"].get("Executables", []), "Filter plist missing nfcd executable"

        tweak_slices = macho_slices(tweak)
        assert (0x0100000C, 0) in tweak_slices, "Tweak arm64 slice missing"
        assert (0x0100000C, 0x80000002) in tweak_slices, f"Tweak versioned arm64e PAC slice missing: {tweak_slices}"
        verify_arm64e_cfstring_auth(tweak)

        substrate = {
            "rootful": b"/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
            "rootless": b"@rpath/CydiaSubstrate.framework/CydiaSubstrate",
            "roothide": b"@loader_path/.jbroot/usr/lib/libsubstrate.dylib",
        }[args.scheme]
        assert substrate in tweak.read_bytes(), f"Incorrect substrate install name for {args.scheme}"

        postinst = (folder / "DEBIAN/postinst").read_text()
        app_path = "/" + (prefix + "/" if prefix else "") + "Applications/NFCForge.app"
        assert "uicache -p " + app_path in postinst and "@INSTALL_PREFIX@" not in postinst, f"Bad postinst: {postinst}"

        info = plistlib.loads((app / "Info.plist").read_bytes())
        assert info["CFBundleShortVersionString"] == version, f"Info.plist version mismatch: {info}"
        assert info["CFBundleVersion"] == build, f"Info.plist build mismatch: {info}"

    dist = ROOT / "dist"
    dist.mkdir(exist_ok=True)
    name = f"NFCForge_{version}_{args.scheme}.deb"
    shutil.copy2(package, dist / name)

    commit_proc = subprocess.run(
        ["git", "-C", str(ROOT), "rev-parse", "HEAD"], capture_output=True, text=True
    )
    commit = commit_proc.stdout.strip() if commit_proc.returncode == 0 else "uncommitted"
    (dist / f"build-info_{args.scheme}.json").write_text(
        json.dumps(
            {
                "version": version,
                "build": build,
                "commit": commit,
                "scheme": args.scheme,
                "architecture": arch,
                "dependencies": json.loads((ROOT / "ci/dependencies.json").read_text()),
            },
            indent=2,
        )
        + "\n"
    )
    (dist / f"SHA256SUMS_{args.scheme}.txt").write_text(
        hashlib.sha256((dist / name).read_bytes()).hexdigest() + "  " + name + "\n"
    )
    print(f"Verified layout, versions, Mach-O ABI and collected {name}")


if __name__ == "__main__":
    main()
