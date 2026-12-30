"""Create or verify the offline source archive. Never reads credentials or sends data."""
import argparse
import hashlib
import io
import os
from pathlib import Path
import plistlib
import re
import socket
import stat
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = "BuildTools/public-files.txt"
OUTPUT = ".build/public/LongTaskGuard-source.zip"
PREFIX = "LongTaskGuard/"
# Only static, reviewed repository documentation is allowed here. In particular,
# do not expand this to a wildcard for every file in .github.
DOC_FILES = frozenset({
    "README.md", "README.en.md", "CONTRIBUTING.md", "SECURITY.md", "Docs/Guide.md",
    ".github/ISSUE_TEMPLATE/bug_report.md", ".github/ISSUE_TEMPLATE/feature_request.md",
    ".github/pull_request_template.md",
})
PATTERNS = {
    "个人路径": r"(?i)(?:/(?:users|home)/[^/\s]+/|/var[/]folders/|file:[/]{3}(?!/)|[a-z]:\\users\\[^\\\s]+\\)",
    "邮箱": r"(?i)(?<![\w.+-])[\w.+-]+@[\w.-]+\.[a-z]{2,}\b",
    "私钥": r"-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----",
    "访问凭据": r"(?<![\w])(?:sk-(?:proj-|svcacct-)?[\w-]{20,}|gh[porsu]_[A-Za-z0-9]{30,}|github_pat_[\w]{30,}|glpat-[\w-]{15,}|xox[a-z]-[\w-]{20,}|(?:AKIA|ASIA)[A-Z0-9]{16}|AIza[\w-]{30,})",
    "令牌或带密码的地址": r"(?i)\beyJ[\w-]{10,}\.[\w-]{8,}\.[\w-]{5,}|://[^/\s@]+:[^/\s@]+@|\bbearer\s+[a-z0-9+/=_\-.]{10,}",
    "明文密钥": r"""(?i)\b(?:api[_-]?key|access[_-]?token|refresh[_-]?token|client[_-]?secret|password|passwd|secret|authorization|cookie)["']?\s*[=:]\s*["']?[a-z0-9_./+=-]{8,}""",
    "会话标识": r"(?i)\b[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\b",
    "隐藏控制字符": r"[\x00\u202A-\u202E\u2066-\u2069\u200B\uFEFF]",
}
# Check local identifiers at runtime. Do not embed their values in the source or error messages.
for number, word in enumerate((Path.home().name, socket.gethostname())):
    if len(word) >= 4 and word.lower() not in {"localhost", "runner", "root", "user", "admin", "test"}:
        PATTERNS["本机标识" + str(number)] = r"(?i)(?<![A-Za-z0-9])" + re.escape(word) + r"(?![A-Za-z0-9])"
RULES = {name: re.compile(expr) for name,expr in PATTERNS.items()}


class Rejected(ValueError):
    pass


def scan(name, text):
    for kind, pattern in RULES.items():
        match = pattern.search(text)
        if match:
            line = text.count("\n", 0, match.start()) + 1
            raise Rejected(f"{name} 第 {line} 行疑似含有{kind}，请在本地复核。")


def checked_file(root, relative):
    p = root
    for component in Path(relative).parts:
        p = p / component
        if p.is_symlink():
            raise Rejected("公开清单及其父目录不能是符号链接。")
    if not p.is_file() or p.stat().st_size > 8 * 1024 * 1024:
        raise Rejected("公开清单中的文件缺失、不是普通文件或超过 8 MiB。")
    return p.read_bytes()


def manifest(raw):
    text = raw.decode("utf-8")
    scan(MANIFEST, text)
    files = {}
    for line in text.splitlines():
        if not line or line.startswith("#"):
            continue
        name, _, digest = line.partition("  ")
        if name in files or (name not in DOC_FILES and not re.fullmatch(
                r"(?:\.gitignore|LICENSE(?:\.md)?|[a-z0-9_-]+\.sh|"
                r"(?:Sources|Tests|BuildTools)/[\w-]+\.(?:swift|py|plist|txt)|Docs/[\w-]+\.png)",name)):
            raise Rejected("公开清单含有重复或未允许的文件类型及路径。")
        if name.endswith(".png"):
            if not re.fullmatch("[a-f0-9]{64}",digest):
                raise Rejected("示例图片必须记录已核对的 SHA-256。")
        elif digest:
            raise Rejected("公开清单格式有误。")
        files[name] = digest
    required = DOC_FILES | {MANIFEST, "LICENSE", "BuildTools/public_source.py", "BuildTools/Info.plist",
                            "build.sh", ".gitignore", "test.sh", "preview.sh",
                            "BuildTools/disk_image.py", "BuildTools/DiskBackground.swift",
                            "BuildTools/finder_layout.py"}
    if not required <= files.keys():
        raise Rejected("公开清单缺少构建文件或说明。")
    return files


# The app only observes system connectivity. Flag unexpected endpoints and
# modules during release review, including additions to existing Swift files.
APP_MODULES = {"AppKit", "Combine", "Darwin", "Foundation", "IOKit", "Network", "SQLite3", "SwiftUI"}


def check_application(name, text):
    modules = set(re.findall(r"(?m)(?:^|;)[ \t]*(?:@\w+[ \t]+)*import[ \t]+([A-Za-z_][A-Za-z0-9_]*)", text))
    if modules - APP_MODULES or re.search(r"(?i)\b(?:https?|wss?|ftp)://", text):
        raise Rejected(f"{name} 引入了未审核的框架或外部地址，请复核本地运行范围。")


def validate(name, raw, digest):
    if digest:
        if hashlib.sha256(raw).hexdigest() != digest:
            raise Rejected("示例图片已变化，请先核对来源、内容和元数据，再更新清单。")
    else:
        text = raw.decode("utf-8")
        scan(name, text)
        if name.endswith(".swift"):
            check_application(name, text)
    if name == "BuildTools/Info.plist":
        if plistlib.loads(raw).get("CFBundleIdentifier") != "local.LongTaskGuard":
            raise Rejected("公开应用标识已变化，请把个人标识放入本机配置。")


def snapshot(root):
    files = manifest(checked_file(root,MANIFEST))
    # Never silently omit newly compiled functionality or tests.
    for folder in ("Sources", "Tests", "BuildTools", "Docs", ".github"):
        directory = root / folder
        if directory.is_symlink() or not directory.is_dir():
            raise Rejected("源码目录缺失或为符号链接。")
        for item in directory.rglob("*"):
            if item.is_symlink():
                raise Rejected(f"{folder} 含有符号链接，请先核对。")
            check = (folder == ".github" and item.name != ".DS_Store") or item.suffix.lower() in {".swift",".py",".sh",".png",".plist",".md"}
            if check and not item.is_dir() and item.relative_to(root).as_posix() not in files:
                raise Rejected(f"{folder} 有未审阅的新文件，请核对后登记到 {MANIFEST}。")
    for extra in ("LICENSE","LICENSE.md"):
        if (root/extra).exists() and extra not in files:
            raise Rejected("许可证未纳入公开清单。")
    data = {}
    for name,digest in sorted(files.items()):
        raw = checked_file(root,name)
        validate(name,raw,digest)
        data[name] = raw
    if manifest(data[MANIFEST]) != files:
        raise Rejected("检查中清单已变化，请重新运行。")
    return data


def source_zip(data):
    output = io.BytesIO()
    with zipfile.ZipFile(output,"w") as z:
        for name,raw in sorted(data.items()):
            info = zipfile.ZipInfo(PREFIX + name, (1980,1,1,0,0,0))
            info.create_system = 3
            info.external_attr = (stat.S_IFREG | (0o755 if name.endswith(".sh") else 0o644)) << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(info,raw)
    return output.getvalue()


def atomic_write(path,raw):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        tmp = Path(f.name)
        f.write(raw)
    try:
        os.replace(tmp,path)
    finally:
        tmp.unlink(missing_ok=True)


def run(action,root=ROOT,stage=None):
    target = root / OUTPUT
    checksum = target.with_suffix(".zip.sha256")
    if any(p.is_symlink() for p in (root/".build",target.parent,target,checksum)):
        raise Rejected("发布目录或输出为符号链接，已停止。")
    if action in ("prepare","pack"):
        # An unsuccessful new build must not leave an old archive labelled as current.
        for p in (target,checksum):
            p.unlink(missing_ok=True)
    data = snapshot(root)
    if action == "prepare":
        stage.mkdir(mode=0o700)
        for name,raw in data.items():
            p = stage / name
            p.parent.mkdir(parents=True,exist_ok=True)
            p.write_bytes(raw)
        return
    if action == "finish" and snapshot(stage) != data:
        raise Rejected("构建过程中源码发生变化，请重新构建。")
    archive = source_zip(data)
    digest = hashlib.sha256(archive).hexdigest()
    line = f"{digest}  {target.name}\n".encode()
    if action in ("pack","finish"):
        target.parent.mkdir(parents=True,exist_ok=True,mode=0o700)
        atomic_write(checksum,line)
        atomic_write(target,archive)
    if (not target.is_file() or not checksum.is_file() or target.read_bytes()!=archive
            or checksum.read_bytes()!=line):
        raise Rejected("公开包缺失、落后于源码或校验失败，请重新生成。")
    info = plistlib.loads(data["BuildTools/Info.plist"])
    print("已核对本地公开源码包", info["CFBundleShortVersionString"], "build", info["CFBundleVersion"],
          len(data), "个文件", digest[:12], OUTPUT)


def main():
    parser=argparse.ArgumentParser(description="检查本地源码包，无网络请求。")
    parser.add_argument("action",choices=["prepare","finish","pack","verify"])
    parser.add_argument("stage",type=Path,nargs="?")
    options=parser.parse_args()
    if (options.action in ("prepare","finish")) != (options.stage is not None):
        parser.error("prepare 和 finish 需要临时目录")
    try:
        run(options.action,stage=options.stage)
    except Rejected as e:
        raise SystemExit(f"公开包检查未通过。{e}")
    except (OSError,UnicodeError,plistlib.InvalidFileException):
        raise SystemExit("读取或写入失败，请在本机核对文件格式和权限。")


if __name__ == "__main__":
    main()
