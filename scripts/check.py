"""Run the same local checks from a shell or a coding agent."""

import argparse
import os
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
DESKTOP = "apps/desktop"
MANIFEST = f"{DESKTOP}/src-tauri/Cargo.toml"


def check_links():
    """Check relative Markdown links and README screenshots without fetching URLs."""
    files = list(ROOT.glob("*.md"))
    for directory in ("docs", "specs", "skills"):
        files.extend((ROOT / directory).rglob("*.md"))
    missing = []
    for document in sorted(files):
        text = document.read_text(encoding="utf-8")
        links = re.findall(r'\]\(([^)\s]+)\)|<img\s+src="([^"]+)"', text)
        for link, image in links:
            target = urlsplit(link or image)
            if target.scheme or target.netloc or not target.path:
                continue
            path = document.parent / unquote(target.path)
            if not path.exists():
                missing.append(f"{document.relative_to(ROOT)} -> {target.path}")
    if missing:
        raise SystemExit("失效的本地引用\n" + "\n".join(missing))
    print(f"已检查 {len(files)} 份文档的本地引用", flush=True)


def commands(scope):
    python = [sys.executable, "-B"]
    if scope == "docs":
        return
    yield [*python, "-m", "unittest", "-v"]
    if scope in ("core", "all"):
        yield ["node", "--check", "apps/web/app.js"]
        for script in sorted((ROOT / "apps/web/js").glob("*.js")):
            yield ["node", "--check", str(script.relative_to(ROOT))]
        yield [*python, "scripts/build_release.py", "dist/mappo.pyz"]
        yield [*python, "dist/mappo.pyz", "--version"]
    if scope in ("desktop", "all"):
        yield ["npm", "--prefix", DESKTOP, "run", "prepare:desktop"]
        yield ["npm", "--prefix", DESKTOP, "test"]
        yield ["cargo", "fmt", "--manifest-path", MANIFEST, "--", "--check"]
        yield [
            "cargo", "test", "--locked", "--offline", "--release",
            "--manifest-path", MANIFEST, "--features", "tauri/custom-protocol",
        ]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("scope", nargs="?", default="all", choices=("docs", "core", "desktop", "all"))
    parser.add_argument("--plan", action="store_true", help="Show commands without running them")
    args = parser.parse_args()
    if args.plan:
        print("检查 Markdown 本地引用")
    else:
        check_links()
    env = dict(os.environ, npm_config_offline="true", CARGO_NET_OFFLINE="true")
    # GUI-launched agents may have a shorter PATH than the login shell.
    cargo_bin = Path(env.get("CARGO_HOME", Path.home() / ".cargo")) / "bin"
    if args.scope in ("desktop", "all") and cargo_bin.is_dir():
        env["PATH"] = os.pathsep.join([env.get("PATH", os.defpath), str(cargo_bin)])
    for command in commands(args.scope):
        print("+", shlex.join(command), flush=True)
        if args.plan:
            continue
        executable = shutil.which(command[0], path=env.get("PATH"))
        if not executable:
            raise SystemExit(f"PATH 中缺少 {command[0]}，请检查本地开发环境")
        result = subprocess.run([executable, *command[1:]], cwd=ROOT, env=env)
        if result.returncode:
            raise SystemExit(result.returncode)


if __name__ == "__main__":
    main()
