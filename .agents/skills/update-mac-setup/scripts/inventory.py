"""Compare an install.sh --list stream to a local Mac. Standard library, no network."""

import json
import plistlib
import re
import subprocess
import sys
from pathlib import Path
from xml.parsers.expat import ExpatError

HOME = Path.home()
BREW = Path("/opt/homebrew")
TOKEN = re.compile(r"[a-z0-9][a-z0-9+._-]{0,60}(?:@[0-9.]+)?")
VERSION = re.compile(r"[0-9]{1,6}(?:[.][0-9]{1,6}){0,4}")


def normalized(name):
    return re.sub("[^a-z0-9]", "", name.lower())


def catalog(lines):
    menu = set()
    for line in lines:
        fields = line.rstrip("\n").split("\t")
        if len(fields) not in (5, 6) or fields[2] not in ("formula", "cask", "task", "manual"):
            raise SystemExit("Expected tab-separated output from install.sh --list.")
        # Homebrew's unqualified orca cask is Plotly's unrelated app.
        token = "stablyai/orca/orca" if fields[1] == "orca" else fields[1]
        menu.add((fields[2], token))
        if fields[1] == "grok-build-app":
            menu.update({("cask", "cursor"), ("app", "cursor")})
        if len(fields) == 6 and fields[5].endswith(".app"):
            menu.add(("app", normalized(Path(fields[5]).stem)))
    if not menu:
        raise SystemExit("Empty catalog. Check install.sh --list.")
    return menu


def packages():
    # Read receipts locally. Only include default taps and the public Orca cask.
    for kind, tap, pattern in [
        ("formula", "homebrew/core", "Cellar/*/*/INSTALL_RECEIPT.json"),
        ("cask", "homebrew/cask", "Caskroom/*/.metadata/INSTALL_RECEIPT.json"),
    ]:
        for receipt in BREW.glob(pattern):
            token = receipt.parents[1].name
            if not TOKEN.fullmatch(token):
                continue
            try:
                data = json.loads(receipt.read_bytes())
                if data["installed_on_request"] is not True:
                    continue
                source = data["source"]["tap"]
                if source == tap:
                    yield kind, token
                elif (kind, token, source) == ("cask", "orca", "stablyai/orca"):
                    yield kind, "stablyai/orca/orca"
            except (KeyError, TypeError, OSError, ValueError):
                continue


def applications(menu):
    cache = HOME / "Library/Caches/Homebrew/api/cask_names.txt"
    allowed = {name for kind, name in menu if kind == "app"}
    allowed.update(("xcode", "amphetamine", "rex", "tailscale", "adobelightroom", "adobephotoshop"))
    try:
        allowed.update(normalized(t) for t in cache.read_text().splitlines() if TOKEN.fullmatch(t))
    except (OSError, UnicodeError):
        print("Cask name cache unavailable. Only recognized apps will be shown.")
    for root in (Path("/Applications"), HOME / "Applications"):
        for app in list(root.glob("*.app")) + list(root.glob("Adobe*/*.app")):
            name = re.sub(r"^Adobe Photoshop [0-9]{4}$", "Adobe Photoshop", app.stem)
            if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9 +.-]{0,54}", name):
                continue
            if normalized(name) not in allowed or name == "Safari":
                continue
            try:
                with (app / "Contents/Info.plist").open("rb") as stream:
                    info = plistlib.load(stream)
                version = str(info.get("CFBundleShortVersionString"))
            except (OSError, ValueError, ExpatError, plistlib.InvalidFileException, AttributeError):
                info = {}
                version = ""
            if normalized(name) == "orca" and info.get("CFBundleIdentifier") != "com.stablyai.orca":
                continue
            yield name, version if VERSION.fullmatch(version) else ""


def tools():
    for relative, label in [
        (".local/bin/npx", "user npx launcher"),
        (".local/bin/codex", "Codex CLI"),
        (".local/bin/uv", "uv"),
        (".oh-my-zsh/oh-my-zsh.sh", "Oh My Zsh"),
    ]:
        if (HOME / relative).exists():
            yield label
    for plugin in ("zsh-autosuggestions", "zsh-completions", "zsh-syntax-highlighting"):
        if (HOME / ".oh-my-zsh/custom/plugins" / plugin).is_dir():
            yield plugin + " present"
    for feature in ("omz", "nvm", "prompt", "plugin-git", "plugin-macos", "plugin-z",
                    "plugin-terraform", "plugin-suggest", "plugin-complete", "plugin-highlight"):
        if (HOME / ".config/mac-setup/enabled" / feature).is_file():
            yield "enabled by setup " + feature
    for node in (HOME / ".nvm/versions/node").glob("v*"):
        if VERSION.fullmatch(node.name[1:]):
            yield "nvm Node " + node.name[1:]
    for python in (HOME / ".local/share/uv/python").glob("cpython-*"):
        version = python.name.split("-")[1]
        if not python.is_symlink() and VERSION.fullmatch(version):
            yield "uv Python " + version
    rc = HOME / ".zshrc"
    if rc.is_file():
        with rc.open(errors="ignore") as lines:
            for line in lines:
                if line.lstrip().startswith("#"):
                    continue
                for marker in ("starship init", "pyenv init", "nvm.sh", "oh-my-zsh.sh"):
                    if marker in line:
                        yield "shell reference to " + marker


def preferences():
    for domain, keys in [
        ("NSGlobalDomain", ["AppleInterfaceStyle", "com.apple.swipescrolldirection",
                            "AppleShowAllExtensions", "NSAutomaticPeriodSubstitutionEnabled"]),
        ("com.apple.dock", ["show-recents"]),
        ("com.apple.finder", ["AppleShowAllFiles", "ShowPathbar", "FXPreferredViewStyle",
                              "ShowExternalHardDrivesOnDesktop", "ShowRemovableMediaOnDesktop",
                              "ShowHardDrivesOnDesktop"]),
        ("com.apple.WindowManager", ["EnableTilingByEdgeDrag", "EnableTopTilingByEdgeDrag",
                                     "EnableTilingOptionAccelerator", "EnableTiledWindowMargins"]),
        ("com.apple.screencapture", ["location"]),
    ]:
        for key in keys:
            result = subprocess.run(["/usr/bin/defaults", "read", domain, key],
                                    stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
            value = result.stdout.decode(errors="ignore").strip()
            if result.returncode:
                continue
            if key == "location" and value == str(HOME / "Screenshots"):
                yield "Screenshots directory configured"
            elif key == "FXPreferredViewStyle" and value in {"icnv", "Nlsv", "clmv", "glyv"}:
                yield f"{key} = {value}"
            elif value in {"0", "1", "true", "false", "Dark", "Light"}:
                yield f"{key} = {value}"


def main():
    if sys.platform != "darwin" or sys.stdin.isatty():
        raise SystemExit("On macOS, pipe install.sh --list into this helper.")
    menu = catalog(sys.stdin)
    for kind, token in sorted(set(packages())):
        flag = "listed" if (kind, token) in menu else "review"
        print(flag, kind, token, sep="\t")
    for name, version in sorted(set(applications(menu))):
        flag = "listed" if ("app", normalized(name)) in menu else "review"
        print(flag, "app", name, version, sep="\t")
    for label in sorted(set(tools())):
        print("tool", label, sep="\t")
    for setting in preferences():
        print("setting", setting, sep="\t")


if __name__ == "__main__":
    main()
