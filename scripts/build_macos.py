"""Assemble the local M0 app with the existing, dependency-free scanner."""

import plistlib
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "apps/macos"
APP = ROOT / "dist/Mappo.app"


def build():
    options = ["swift", "build", "--package-path", str(PROJECT), "-c", "release"]
    subprocess.run(options, check=True)
    products = Path(subprocess.check_output(options + ["--show-bin-path"], text=True).strip())
    binary = APP / "Contents/MacOS"
    resources = APP / "Contents/Resources"
    for directory in (binary, resources):
        directory.mkdir(parents=True, exist_ok=True)
    shutil.copy2(products / "Mappo", binary / "Mappo")
    shutil.copy2(PROJECT / "discover.py", resources / "discover.py")
    subprocess.run([sys.executable, "-B", ROOT / "scripts/build_release.py",
                    resources / "mappo.pyz"], check=True)
    with tempfile.TemporaryDirectory() as temp:
        icons = Path(temp) / "Mappo.iconset"
        icons.mkdir()
        for size in (16, 32, 128, 256, 512):
            for scale, suffix in ((1, ""), (2, "@2x")):
                pixels = str(size * scale)
                output = icons / f"icon_{size}x{size}{suffix}.png"
                subprocess.run(["sips", "-s", "format", "png", "-z", pixels, pixels,
                                ROOT / "apps/web/icons/mappo.svg", "--out", output],
                               check=True, stdout=subprocess.DEVNULL)
        subprocess.run(["iconutil", "-c", "icns", icons, "-o", resources / "Mappo.icns"],
                       check=True)
    info = dict(CFBundleExecutable="Mappo", CFBundleIdentifier="app.mappo.local",
                CFBundleName="Mappo", CFBundlePackageType="APPL", CFBundleVersion="1",
                CFBundleShortVersionString="0.1.0", CFBundleIconFile="Mappo",
                LSMinimumSystemVersion="14.0", CFBundleDevelopmentRegion="zh_CN",
                NSHighResolutionCapable=True)
    (APP / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
    subprocess.run(["codesign", "--force", "--sign", "-", APP], check=True)
    subprocess.run(["codesign", "--verify", "--strict", APP], check=True)
    print(APP)


if __name__ == "__main__":
    build()
