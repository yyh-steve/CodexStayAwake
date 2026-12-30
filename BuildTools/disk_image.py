"""Build a read-only, drag-to-install image from the just-compiled public app."""
import contextlib
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import stat
import subprocess
import sys
import tempfile

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
import public_source as source
from finder_layout import APP, BACKGROUND, VOLUME, layout

HDI = "/usr/bin/hdiutil"
VOLUME_ICON = ".VolumeIcon.icns"
SOURCE_SUM = ".source.sha256"
EXPECTED = {
    "Contents/Info.plist", "Contents/MacOS/LongTaskGuard", "Contents/Resources/LICENSE",
    "Contents/Resources/TaskGuard.icns", "Contents/_CodeSignature/CodeResources",
}


def require(condition, message):
    if not condition:
        raise source.Rejected(message)


def command(*args):
    return subprocess.check_output([str(a) for a in args])


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def targets(root, version):
    require(re.fullmatch(r"[0-9]+(?:\.[0-9]+){1,3}", version), "应用版本号无效。")
    directory = (root / source.OUTPUT).parent
    dmg = directory / f"LongTaskGuard-{version}-universal.dmg"
    checksum = dmg.with_suffix(".dmg.sha256")
    for path in (root/".build", directory, dmg, checksum):
        require(not path.is_symlink(), "DMG 输出路径不能是符号链接。")
    return dmg, checksum


@contextlib.contextmanager
def mounted(image, writable=False):
    # A separate mount point outside the temporary build tree. Do not remove a
    # mounted tree on an error, force-eject user volumes or ask Finder to open.
    parent = Path(tempfile.mkdtemp(prefix="LTG-mount-"))
    mount = parent / VOLUME
    try:
        options = [] if writable else ["-readonly"]
        command(HDI, "attach", "-quiet", "-nobrowse", "-noautoopen",
                "-mountpoint", mount, *options, image)
        require(os.path.ismount(mount), "无法确认挂载位置。")
        yield mount
    finally:
        if os.path.ismount(mount):
            command(HDI, "detach", "-quiet", mount)
        if mount.exists():
            mount.rmdir()
        parent.rmdir()


def contents(app, data):
    require(app.name == APP and app.is_dir() and not app.is_symlink(), "应用目录不正确。")
    files = {}
    for path in app.rglob("*"):
        name = path.relative_to(app).as_posix()
        require(not path.is_symlink(), "应用包中存在意外的符号链接。")
        if path.is_dir():
            require(any(f.startswith(name+"/") for f in EXPECTED), "应用包中存在意外目录。")
        else:
            require(path.is_file() and name in EXPECTED, "应用包含未审核文件。")
            files[name] = digest(path)
    require(files.keys() == EXPECTED, "应用资源不完整。")
    require((app/"Contents/Info.plist").read_bytes() == data["BuildTools/Info.plist"],
            "应用信息与公开源码不一致。")
    require((app/"Contents/Resources/LICENSE").read_bytes() == data["LICENSE"], "应用许可声明错误。")
    exe = app/"Contents/MacOS/LongTaskGuard"
    arches = set(command("/usr/bin/xcrun", "lipo", "-archs", exe).decode().split())
    require(arches == {"arm64", "x86_64"} and os.access(exe, os.X_OK), "缺少可运行的通用架构。")
    command("/usr/bin/codesign", "--verify", "--all-architectures", "--strict", "--deep", app)
    return files


def install_modes(root, *, prepare=False):
    """Set or verify only the staged install tree. Do not follow the Applications link."""
    executable = root/APP/"Contents/MacOS/LongTaskGuard"
    for path in [root, *root.rglob("*")]:
        if path == root/"Applications":
            continue
        require(not path.is_symlink(), "镜像中存在意外的符号链接。")
        wanted = 0o755 if path.is_dir() or path == executable else 0o644
        if prepare:
            path.chmod(wanted)
        require(stat.S_IMODE(path.stat().st_mode) == wanted, "镜像安装权限不正确。")


def assemble(work, app, digest_line):
    payload = work/"payload"
    payload.mkdir()
    # Copy precisely the reviewed app. Avoid user metadata and resource forks.
    shutil.copytree(app, payload/APP, copy_function=shutil.copy)
    (payload/"Applications").symlink_to("/Applications")
    shutil.copyfile(app/"Contents/Resources/TaskGuard.icns", payload/VOLUME_ICON)
    (payload/SOURCE_SUM).write_bytes(digest_line)
    (payload/".fseventsd").mkdir()
    (payload/".fseventsd/no_log").touch()
    command("/usr/bin/xcrun", "swift", "-swift-version", "5", TOOLS/"DiskBackground.swift",
            payload/BACKGROUND)
    # A private build account may run with umask 077. Keep the workspace private
    # while letting every account read the app copied to /Applications.
    install_modes(payload, prepare=True)
    writable = work/"writable.dmg"
    command(HDI, "create", "-quiet", "-nospotlight", "-format", "UDRW", "-fs", "HFS+",
            "-volname", VOLUME, "-size", "32m", "-srcfolder", payload, writable)
    with mounted(writable, writable=True) as mount:
        (mount/".DS_Store").write_bytes(layout(mount.stat(), (mount/BACKGROUND).stat()))
        (mount/".DS_Store").chmod(0o644)
        command("/usr/bin/xcrun", "SetFile", "-a", "C", mount)
    output = work/"install.dmg"
    command(HDI, "convert", writable, "-quiet", "-format", "UDZO",
            "-imagekey", "zlib-level=9", "-o", output)
    return output


def inspect(image, data, digest_line, expected=None):
    info = plistlib.loads(command(HDI, "imageinfo", "-plist", image))
    require(info.get("Format") == "UDZO" and info["Properties"].get("Checksummed"),
            "需要带校验信息的只读压缩磁盘映像。")
    command(HDI, "verify", "-quiet", image)
    with mounted(image) as mount:
        require(os.statvfs(mount).f_flag & os.ST_RDONLY, "镜像未以只读方式挂载。")
        required = {APP, "Applications", ".DS_Store", VOLUME_ICON, BACKGROUND, SOURCE_SUM}
        names = {p.name for p in mount.iterdir()}
        require(required <= names <= required | {".fseventsd", ".metadata_never_index"},
                "磁盘映像存在未审核项目或缺少安装资源。")
        require(all(not (mount/n).is_symlink() for n in names-{"Applications"}),
                "镜像中存在意外的符号链接。")
        if ".fseventsd" in names:
            events = mount/".fseventsd"
            require(events.is_dir() and all(p.name == "no_log" and not p.is_symlink()
                    and p.is_file() and p.stat().st_size == 0 for p in events.iterdir()),
                    "磁盘映像中出现意外的文件系统记录。")
        if ".metadata_never_index" in names:
            marker = mount/".metadata_never_index"
            require(marker.is_file() and marker.stat().st_size == 0, "意外的索引文件。")
        link = mount/"Applications"
        require(link.is_symlink() and os.readlink(link) == "/Applications", "应用程序快捷方式错误。")
        require((mount/SOURCE_SUM).read_bytes() == digest_line, "DMG 与当前源码包不同步。")
        require((mount/VOLUME_ICON).read_bytes() == (mount/APP/"Contents/Resources/TaskGuard.icns").read_bytes(),
                "卷图标与应用不匹配。")
        finder = (mount/".DS_Store").read_bytes()
        require(finder[:8] == b"\0\0\0\1Bud1" and len(finder) == 8196
                and (mount/BACKGROUND).stat().st_size > 0, "安装窗口资源不完整。")
        if expected is not None:
            require(finder == layout(mount.stat(), (mount/BACKGROUND).stat()), "安装窗口布局不一致。")
        install_modes(mount)
        files = contents(mount/APP, data)
        require(expected is None or expected == files, "镜像内应用与本次编译的应用不同。")


def run(root, app=None):
    source.run("verify", root)
    data = source.snapshot(root)
    version = plistlib.loads(data["BuildTools/Info.plist"])["CFBundleShortVersionString"]
    image, checksum = targets(root, version)
    archive = root/source.OUTPUT
    line = f"{hashlib.sha256(source.source_zip(data)).hexdigest()}  {archive.name}\n".encode()
    if app is not None:
        require(source.snapshot(TOOLS.parent) == data, "编译快照与当前源码不同步。")
        original = contents(app, data)
        with tempfile.TemporaryDirectory(prefix="LTG-image-") as tmp:
            built = assemble(Path(tmp), app, line)
            inspect(built, data, line, original)
            require(data == source.snapshot(root), "打包期间源码已变化，请重新构建。")
            source.run("verify", root)
            source.atomic_write(image, built.read_bytes())
            source.atomic_write(checksum, f"{digest(image)}  {image.name}\n".encode())
    else:
        require(image.is_file() and checksum.is_file(), "请先运行 bash ./build.sh --dmg。")
        require(checksum.read_bytes() == f"{digest(image)}  {image.name}\n".encode(), "DMG 校验值不匹配。")
        inspect(image, data, line)
    print("已验证通用 DMG、应用签名和源码版本", image.relative_to(root), digest(image)[:12])


if __name__ == "__main__":
    try:
        if len(sys.argv) == 2 and sys.argv[1] == "verify":
            run(Path.cwd())
        elif len(sys.argv) == 3 and sys.argv[1] == "create":
            run(Path.cwd(), Path(sys.argv[2]))
        else:
            raise SystemExit("请用 bash ./build.sh --dmg 或 --verify-dmg。")
    except (source.Rejected, OSError, subprocess.CalledProcessError) as exc:
        raise SystemExit(f"DMG 检查未通过。{exc}")
