#!/usr/bin/env python3
"""Export the Hugeicons used by the settings window to App/Resources/Icons/*.svg.

Hugeicons Free (MIT) ships each icon as a JS array of SVG elements; this turns the chosen ones into
plain 24×24 SVGs (stroke in black, so AppKit can use them as template images). Pinned version;
rerun after changing ICONS. The output and the license are committed.
"""
import io
import re
import tarfile
import urllib.request
from pathlib import Path

VERSION = "4.4.0"
ICONS = ["Settings01", "AlphabetChinese", "QuoteDown", "Ear", "Books01", "BookOpen01", "Flash"]
ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "App" / "Resources" / "Icons"


def svg(module: str) -> str:
    body = module[module.index("["):module.rindex("];") + 1]
    elements = []
    for tag, attrs in re.findall(r'\["(\w+)", \{([^}]*)\}\]', body):
        rendered = []
        for key, value in re.findall(r'(\w+): "([^"]*)"', attrs):
            if key == "key":
                continue
            key = re.sub(r"([A-Z])", lambda m: "-" + m.group(1).lower(), key)
            rendered.append(f'{key}="{"#000" if value == "currentColor" else value}"')
        elements.append(f"<{tag} {' '.join(rendered)}/>")
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none">'
            + "".join(elements) + "</svg>\n")


def main() -> None:
    url = f"https://registry.npmjs.org/@hugeicons/core-free-icons/-/core-free-icons-{VERSION}.tgz"
    print("fetching", url)
    archive = tarfile.open(fileobj=io.BytesIO(urllib.request.urlopen(url).read()))
    OUT.mkdir(parents=True, exist_ok=True)
    for name in ICONS:
        module = archive.extractfile(f"package/dist/esm/{name}Icon.js").read().decode("utf-8")
        (OUT / f"{name}.svg").write_text(svg(module), encoding="utf-8")
    license_text = archive.extractfile("package/LICENSE.md").read().decode("utf-8")
    (OUT / "LICENSE-hugeicons.md").write_text(license_text, encoding="utf-8")
    print("wrote", len(ICONS), "icons to", OUT)


if __name__ == "__main__":
    main()
