"""Check local Pages assets, internal links and versioned download instructions."""
from html.parser import HTMLParser
from pathlib import Path
import plistlib
from urllib.parse import urlsplit

root = Path(__file__).resolve().parents[1]
site = root / "docs"
version = plistlib.loads((root / "Support/Info.plist").read_bytes())["CFBundleShortVersionString"]
release = "https://github.com/BackPackerDz/Tracker/releases"
download = f"{release}/download/v{version}/"
dmg = f"{download}Tracker-{version}-macOS-arm64.dmg"


class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.ids = set()
        self.links = []
        self.text = []

    def handle_starttag(self, tag, attrs):
        fields = dict(attrs)
        if tag == "html":
            assert fields.get("lang") == "en"
        if tag == "img":
            assert "alt" in fields
        if "id" in fields:
            assert fields["id"] not in self.ids, fields["id"]
            self.ids.add(fields["id"])
        for key in ("href", "src"):
            if key in fields:
                self.links.append(fields[key])

    def handle_data(self, data):
        self.text.append(data)


page = Page()
page.feed((site / "index.html").read_text())
for link in page.links:
    url = urlsplit(link)
    if url.scheme:
        assert url.scheme == "https", link
    elif url.fragment:
        assert url.fragment in page.ids, link
    else:
        assert not url.path.startswith("/") and (site / url.path).is_file(), link
assert page.links.count(dmg) == 2
assert f"{release}/tag/v{version}" in page.links
assert download + "SHA256SUMS.txt" in page.links
readme = (root / "README.md").read_text()
command = next(chunk for chunk in page.text if "git clone --depth" in chunk)
assert f"--branch v{version} " in command and command in readme
assert dmg in readme
assert download + "SHA256SUMS.txt" in readme
assert f"{release}/tag/v{version}" in readme
print(f"Checked {len(page.links)} links and assets for Tracker {version}.")
