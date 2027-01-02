"""Exercise the release workflow with dummy data in a temporary directory only."""
import contextlib
from datetime import datetime
import importlib.util
import io
from html import unescape
from pathlib import Path
from urllib.parse import quote
import posixpath
import re
import struct
import tempfile
from types import SimpleNamespace
import unittest
import zipfile

project=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location("public_source",project/"BuildTools/public_source.py")
release=importlib.util.module_from_spec(spec)
spec.loader.exec_module(release)
image_spec = importlib.util.spec_from_file_location("disk_image", project/"BuildTools/disk_image.py")
image = importlib.util.module_from_spec(image_spec)
image_spec.loader.exec_module(image)

history_spec = importlib.util.spec_from_file_location("download_history", project/"BuildTools/download_history.py")
downloads = importlib.util.module_from_spec(history_spec)
history_spec.loader.exec_module(downloads)


class DownloadHistoryTests(unittest.TestCase):
    def test_dmg_only_across_public_releases(self):
        def asset(number, name, count, state="uploaded"):
            return dict(id=number, name=name, download_count=count, state=state)

        def published(*assets):
            return dict(draft=False, published_at="2026-12-01T01:00:00Z", assets=assets)

        old = published(asset(1, "Guard-1.dmg", 2), asset(2, "Guard-1.dmg.sha256", 6))
        new = published(asset(3, "Guard-2.DMG", 3), asset(4, "Source.zip", 10),
                        asset(5, "incomplete.dmg", 10, "starter"))
        draft = dict(published(asset(6, "Draft.dmg", 17)), draft=True)
        self.assertEqual(downloads.count_downloads([old, new, draft, old]), 5)
        with self.assertRaises(ValueError):
            downloads.count_downloads([draft])

    def test_one_observation_per_utc_date_and_no_backfill(self):
        log = "2026-12-30T17:36Z 0\n2026-12-31T01:27Z 2\n"
        replaced = downloads.refresh(log, "2026-12-31T03:34Z", 2)
        self.assertEqual(replaced, log.replace("01:27", "03:34"))
        later = downloads.refresh(replaced, "2027-01-02T13:00Z", 3)
        self.assertEqual(later, replaced + "2027-01-02T13:00Z 3\n")
        with self.assertRaises(ValueError):
            downloads.refresh(later, "2027-01-02T10:00Z", 3)
        with self.assertRaises(ValueError):
            downloads.refresh(later, "2027-01-03T00:00Z", 1)

    def test_committed_samples(self):
        rows = (project / "BuildTools/dmg-downloads.txt").read_text(encoding="ascii").splitlines()
        self.assertGreaterEqual(len(rows), 2)
        prior, total = datetime.min.date(), 0
        for row in rows:
            stamp, number = row.split()
            day = datetime.strptime(stamp, "%Y-%m-%dT%H:%MZ").date()
            self.assertGreater(day, prior)
            self.assertGreaterEqual(int(number), total)
            prior, total = day, int(number)


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)/"repo"
        self.out = self.root/release.OUTPUT
        self.src = self.root/"Sources/Panel.swift"
        self.stage = Path(tmp.name)/"snapshot"
        release.run("prepare",project_copy(project,tmp.name),self.root)

    def invoke(self,action):
        with contextlib.redirect_stdout(io.StringIO()):
            release.run(action,self.root,self.stage)

    def test_exact_mirror(self):
        self.invoke("pack")
        initial = self.out.read_bytes()
        self.invoke("verify")
        self.src.write_bytes(self.src.read_bytes()+b"\n// Fixture feature\n")
        with self.assertRaises(release.Rejected):
            self.invoke("verify")
        self.invoke("prepare")
        self.invoke("finish")
        self.invoke("verify")
        self.assertNotEqual(initial,self.out.read_bytes())
        with zipfile.ZipFile(self.out) as z:
            for name,content in release.snapshot(self.root).items():
                self.assertEqual(content,z.read(release.PREFIX+name))
            self.assertTrue(all(not v.extra and v.date_time[0]==1980 for v in z.infolist()))

    def test_private_data_stays_out(self):
        for name in [".git/config",".env",".build/private.log","personal.key","mailbox.sqlite","notes.md","active.jsonl"]:
            path = self.root/name
            path.parent.mkdir(parents=True,exist_ok=True)
            path.write_text("LOCAL_ONLY_TEST_TEXT")
        self.invoke("pack")
        with zipfile.ZipFile(self.out) as z:
            for name in z.namelist():
                self.assertNotEqual(z.read(name),b"LOCAL_ONLY_TEST_TEXT")
        self.assertTrue(self.out.is_file())

    def test_sensitive_text(self):
        original=self.src.read_bytes()
        for text in ["/"+"Users/"+"sample/notes", "someone"+"@"+"example.invalid",
                     "gh"+"p_"+"x"*36, "sk"+"-"+"z"*40, "api_"+"key="+"A"*15,
                     "-----"+"BEGIN "+"PRIVATE KEY-----", "https:"+"//id:"+"value"+"@domain.invalid"]:
            self.src.write_bytes(original)
            self.invoke("pack")
            self.src.write_bytes(original+b"\n// "+text.encode())
            with self.assertRaises(release.Rejected) as result:
                self.invoke("pack")
            self.assertNotIn(text,str(result.exception))
            self.assertFalse(self.out.exists())

    def test_out_of_scope_source(self):
        original = self.src.read_bytes()
        for change in (b'\nlet url = "https://example.invalid/"', b"\nimport UnreviewedModule\n"):
            self.src.write_bytes(original + change)
            with self.assertRaises(release.Rejected):
                self.invoke("pack")
            self.assertFalse(self.out.exists())

    def test_unreviewed_code(self):
        new=self.root/"Sources/NewFeature.swift"
        new.write_text("// Example")
        with self.assertRaises(release.Rejected):
            self.invoke("pack")
        with (self.root/release.MANIFEST).open("a") as f:
            f.write(new.relative_to(self.root).as_posix()+"\n")
        self.invoke("pack")
        with zipfile.ZipFile(self.out) as z:
            self.assertEqual(z.read("LongTaskGuard/Sources/NewFeature.swift"),new.read_bytes())

    def test_screenshot_review(self):
        pic=next((self.root/"Docs").glob("*.png"))
        pic.write_bytes(pic.read_bytes()+b"UnreviewedImage")
        with self.assertRaises(release.Rejected):
            self.invoke("pack")

    def test_repository_documents(self):
        # Check exact release, badge and chart URLs offline in both languages.
        files = release.snapshot(self.root)
        version = release.plistlib.loads(files["BuildTools/Info.plist"])["CFBundleShortVersionString"]
        dmg, sidecar = image.targets(self.root, version)
        # The project name changed. Existing v2.2.1 assets retain their original filenames.
        project = "CodexStayAwake"
        repo = f"yyh-steve/{project}"
        base = f"https://github.com/{repo}/releases/download/v{version}/"
        installer, checksum = base + dmg.name, base + sidecar.name
        history = f"https://www.star-history.com/?repos={repo.replace('/', '%2F')}&type=date&legend=top-left"
        chart = f"https://api.star-history.com/chart?repos={repo}&type=date"
        light, dark = chart + "&legend=top-left", chart + "&theme=dark&legend=top-left"
        release_page = f"https://github.com/{repo}/releases/tag/v{version}"

        def download_badge(name):
            label = "DMG 累计下载" if name == "README.md" else "DMG downloads"
            return (f"https://img.shields.io/github/downloads/{repo}/{dmg.name}"
                    f"?displayAssetName=false&label={quote(label)}&labelColor=153E3A&color=00846B&style=flat"
                    "&logo=github&logoColor=white")

        external = {installer, checksum, history, light, dark, release_page,
                    download_badge("README.md"), download_badge("README.en.md")}
        used = set()
        for name in sorted(release.DOC_FILES):
            text = files[name].decode()
            refs = re.findall(r'!?\[[^\]]+\]\(([^)]+)\)', text)
            refs += re.findall(r"""(?:src|srcset|href)\s*=\s*["']([^"']+)["']""", text, re.I)
            refs = [unescape(ref) for ref in refs]
            readme = name in {"README.md", "README.en.md"}
            if readme:
                self.assertCountEqual([ref for ref in refs if ref in external],
                                      [installer, installer, checksum, release_page,
                                       download_badge(name), history, light, dark], name)
                picture = re.findall(r'<a href="([^"]+)">\s*<picture>(.*?)</picture>\s*</a>', text, re.S)
                self.assertEqual(len(picture), 1, name)
                link, markup = picture[0]
                self.assertEqual(unescape(link), history, name)
                self.assertIn(f'<source media="(prefers-color-scheme: dark)" srcset="{dark}"', unescape(markup))
                self.assertIn(f'<img src="{light}"', unescape(markup))
                self.assertRegex(markup, rf'alt="[^"]*{project}[^"]*"')
                self.assertIn(f"**{project}", text)
                self.assertIn("`LongTaskGuard`", text)
            for ref in refs:
                if readme and ref in external:
                    continue
                path, _, anchor = ref.partition("#")
                where = posixpath.normpath(posixpath.join(posixpath.dirname(name), path)) if path else name
                self.assertIn(where, files, (name, ref))
                used.add(where)
                if anchor:
                    headings = re.findall(r"^#{1,6} (.+)$", files[where].decode(), re.M)
                    ids = {re.sub(r"[^\w -]", "", h.lower()).replace(" ", "-") for h in headings}
                    self.assertIn(anchor, ids, (name, ref))
        for path in files:
            if path.endswith(".png"):
                self.assertIn(path, used, path)
        for name, lang in (("README.md", "zh"), ("README.en.md", "en")):
            page = files[name].decode()
            self.assertIn('bash ./build.sh --install &&\n  open ~/Applications/长任务守护.app', page)
            self.assertIn("](LICENSE)", page)
            button = f"Docs/download-{lang}.png"
            self.assertIn(f'<a href="{installer}"><img src="{button}"', page)
            self.assertIn(f'<a href="{checksum}">SHA-256</a>', page)
            badge = download_badge(name)
            header = unescape(page.split("</p>", 1)[0])
            heading = "DMG 下载趋势" if lang == "zh" else "DMG download history"
            anchor = "#" + heading.lower().replace(" ", "-")
            self.assertIn(f'<a href="{anchor}"><img src="{badge}" width="248" align="middle"', header)
            self.assertNotIn("<br>", header[header.index(button):header.index(badge)])
            self.assertIn(f'<a href="{release_page}">v{version}</a> ·', header)
            graph = f"Docs/dmg-history-{lang}.png"
            self.assertLess(page.index("api.star-history.com"), page.index(f"## {heading}"))
            self.assertLess(page.index(f"## {heading}"), page.index(graph))
            self.assertIn(f'<a href="BuildTools/dmg-downloads.txt"><img src="{graph}"', page)
            self.assertEqual(files[graph][:8], b"\x89PNG\r\n\x1a\n")
            self.assertEqual(struct.unpack(">II", files[graph][16:24]), (1440,540))
            self.assertLess(len(files[graph]), 500_000)
            self.assertLess(header.index(button), header.index(badge))
            self.assertIn(f"]({installer})", page)
            self.assertLess(page.index(button), page.index("## "))
            self.assertEqual(struct.unpack(">II", files[button][16:24]), (536, 112))
            self.assertLess(len(files[button]), 100_000)
            self.assertEqual([unescape(src) for src in re.findall(r'<img\s+[^>]*src="(https?://[^"]+)"', page)],
                             [badge, light], name)
            cover = f"Docs/showcase-{lang}.png"
            self.assertIn(cover, page)
            self.assertEqual(files[cover][:8], b"\x89PNG\r\n\x1a\n")
            self.assertEqual(struct.unpack(">II", files[cover][16:24]), (1280,640))
            self.assertLess(len(files[cover]), 1_000_000)

    def test_mit_license_in_source_release(self):
        self.invoke("pack")
        with zipfile.ZipFile(self.out) as archive:
            license_text = archive.read(release.PREFIX + "LICENSE").decode()
        self.assertEqual(license_text, (self.root / "LICENSE").read_text())
        self.assertTrue(license_text.startswith("MIT License"))
        self.assertIn("Copyright (c)", license_text)
        self.assertIn("LongTaskGuard contributors", license_text)
        self.assertIn("The above copyright notice and this permission notice", license_text)
        self.assertIn('THE SOFTWARE IS PROVIDED "AS IS"', license_text)
        # Dropping both the file and its manifest entry must not produce a release.
        (self.root / "LICENSE").unlink()
        manifest = self.root / release.MANIFEST
        manifest.write_text(manifest.read_text().replace("LICENSE\n", ""))
        with self.assertRaises(release.Rejected):
            self.invoke("pack")
        self.assertFalse(self.out.exists())

    def test_image_output_and_stale_checksum(self):
        self.invoke("pack")
        metadata = release.plistlib.loads((self.root/"BuildTools/Info.plist").read_bytes())
        version = metadata["CFBundleShortVersionString"]
        dmg, sidecar = image.targets(self.root, version)
        self.assertEqual(dmg.parent, self.out.parent)
        self.assertEqual(dmg.name, f"LongTaskGuard-{version}-universal.dmg")
        self.assertEqual(sidecar.name, dmg.name+".sha256")
        dmg.write_bytes(b"changed")
        sidecar.write_bytes(b"stale")
        with contextlib.redirect_stdout(io.StringIO()), self.assertRaisesRegex(image.source.Rejected, "校验值"):
            image.run(self.root)
        for value in ("../2.0", "1/2", "1.0/../x", "", "3.4 beta"):
            with self.assertRaises(image.source.Rejected):
                image.targets(self.root, value)
        sidecar.unlink()
        sidecar.symlink_to(self.src)
        with self.assertRaises(image.source.Rejected):
            image.targets(self.root, version)

    def test_image_install_modes_are_scoped(self):
        payload = self.stage/"payload"
        executable = payload/image.APP/"Contents/MacOS/LongTaskGuard"
        executable.parent.mkdir(parents=True)
        executable.write_bytes(b"fixture")
        resource = payload/".background.tiff"
        resource.write_bytes(b"demo")
        private = self.stage/"personal"
        private.mkdir(mode=0o700)
        (payload/"Applications").symlink_to(private)
        payload.chmod(0o700)
        executable.chmod(0o700)
        resource.chmod(0o600)
        with self.assertRaises(image.source.Rejected):
            image.install_modes(payload)
        image.install_modes(payload, prepare=True)
        image.install_modes(payload)
        self.assertEqual(executable.stat().st_mode & 0o777, 0o755)
        self.assertEqual(resource.stat().st_mode & 0o777, 0o644)
        self.assertEqual(private.stat().st_mode & 0o777, 0o700)
        executable.chmod(0o700)
        with self.assertRaises(image.source.Rejected):
            image.install_modes(payload)

    def test_installer_layout_is_volume_relative(self):
        volume = SimpleNamespace(st_birthtime=1700000000, st_ino=2)
        background = SimpleNamespace(st_birthtime=1700000001, st_ino=43)
        raw = image.layout(volume, background)
        self.assertEqual(raw[4:8], b"Bud1")
        self.assertIn(b"/Volumes/LongTaskGuard", raw)
        self.assertIn(image.BACKGROUND.encode(), raw)
        self.assertIn(image.APP.encode("utf-16be"), raw)
        self.assertIn("Applications".encode("utf-16be"), raw)
        self.assertNotIn(str(self.root).encode(), raw)
        self.assertEqual(raw, image.layout(volume, background))

    def test_repository_metadata_is_scoped(self):
        unapproved = self.root/".github/workflows/unreviewed.yml"
        unapproved.parent.mkdir()
        unapproved.write_text("fixture")
        with self.assertRaises(release.Rejected):
            self.invoke("pack")
        with (self.root/release.MANIFEST).open("a") as f:
            f.write(".github/workflows/unreviewed.yml\n")
        with self.assertRaises(release.Rejected):
            self.invoke("pack")

    def test_private_template_text(self):
        with (self.root/".github/ISSUE_TEMPLATE/bug_report.md").open("a") as f:
            f.write("someone" + "@" + "example.invalid\n")
        with self.assertRaises(release.Rejected):
            self.invoke("pack")

    def test_symlink(self):
        self.src.unlink()
        self.src.symlink_to(self.root/"README.md")
        with self.assertRaises(release.Rejected):
            self.invoke("pack")

    def test_change_while_compiling(self):
        self.invoke("prepare")
        self.src.write_bytes(self.src.read_bytes()+b"\n// later edit\n")
        with self.assertRaises(release.Rejected):
            self.invoke("finish")
        self.assertFalse(self.out.exists())

    def test_wrong_id(self):
        plist=self.root/"BuildTools/Info.plist"
        plist.write_text(plist.read_text().replace("local.LongTaskGuard","private.example.app"))
        with self.assertRaises(release.Rejected):
            self.invoke("pack")

    def test_modified_output(self):
        self.invoke("pack")
        self.out.write_bytes(self.out.read_bytes()+b"added")
        with self.assertRaises(release.Rejected):
            self.invoke("verify")


def project_copy(root,folder):
    # Copy only reviewed paths. Don't touch any existing user build artifact.
    clone=Path(folder)/"input"
    for name,content in release.snapshot(root).items():
        f=clone/name
        f.parent.mkdir(parents=True,exist_ok=True)
        f.write_bytes(content)
    return clone


if __name__=="__main__":
    unittest.main()
