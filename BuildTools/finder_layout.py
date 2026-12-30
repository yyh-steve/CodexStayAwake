"""A single Finder window with two draggable items. No Finder automation."""
import datetime
import plistlib
import struct

VOLUME = "LongTaskGuard"
APP = "长任务守护.app"
BACKGROUND = ".background.tiff"


def _mac_date(stat):
    # The version-2 alias stores both a local date and a high-resolution UTC date.
    birth = int(stat.st_birthtime)
    local_offset = datetime.datetime.fromtimestamp(birth).astimezone().utcoffset()
    utc = birth + 2082844800  # 1904 epoch
    return int(utc + local_offset.total_seconds()), utc << 16


def _background_alias(volume, image):
    """Reference only the HFS+ volume and file, never the host or the backing DMG."""
    created, utc = _mac_date(volume)
    modified, file_utc = _mac_date(image)
    name = BACKGROUND.encode("ascii")
    label = VOLUME.encode("ascii")
    # Finder alias record v2 with no creator, type or host disk alias.
    data = bytearray(struct.pack(">4sHHH28pI2sHI64pII8shhI2s10x",
        b"", 0, 2, 0, label, created, b"H+", 5, 2, name, image.st_ino,
        modified, b"", -1, -1, 0, b""))
    fields = [
        (16, struct.pack(">Q", utc)), (17, struct.pack(">Q", file_utc)),
        (14, struct.pack(">H", len(name)) + BACKGROUND.encode("utf-16be")),
        (15, struct.pack(">H", len(label)) + VOLUME.encode("utf-16be")),
        (18, b"/" + name), (19, b"/Volumes/" + label), (-1, b"")
    ]
    for tag, raw in fields:
        data.extend(struct.pack(">hH", tag, len(raw)))
        data.extend(raw)
        if len(raw) % 2:
            data.append(0)
    struct.pack_into(">H", data, 4, len(data))
    return bytes(data)


def _store(records):
    # A compact Bud1 allocator with one DSDB leaf. All offsets are relative to
    # byte 4. The descriptor occupies 32..63, directory 2048..4095, leaf 4096..8191.
    page = 4096
    store = bytearray(page * 2 + 4)
    struct.pack_into(">I4sIII", store, 0, 1, b"Bud1", 2048, 2048, 2048)
    struct.pack_into(">IIIII", store, 4+32, 2, 0, len(records), 1, page)
    root = bytearray(struct.pack(">IIIII", 3, 0, 2048 | 11, 32 | 5, page | 12))
    root.extend(bytes((256-3)*4))
    root.extend(struct.pack(">IB4sI", 1, 4, b"DSDB", 1))
    for exponent in range(32):
        if 6 <= exponent <= 10 or 13 <= exponent <= 30:
            root.extend(struct.pack(">II", 1, 1 << exponent))
        else:
            root.extend(bytes(4))
    leaf = bytearray(struct.pack(">II", 0, len(records)))
    for filename, key, kind, value in sorted(records, key=lambda r:(r[0].casefold(),r[1])):
        title = filename.encode("utf-16be")
        leaf.extend(struct.pack(">I", len(title)//2) + title + key + kind)
        if kind == b"blob":
            leaf.extend(struct.pack(">I", len(value)))
        leaf.extend(value)
    if len(root) > 2048 or len(leaf) > page:
        raise ValueError("Finder layout exceeds the single-page template")
    store[2052:2052+len(root)] = root
    store[4100:4100+len(leaf)] = leaf
    return bytes(store)


def layout(volume, image):
    window = dict(WindowBounds="{{160, 120}, {660, 416}}", ShowSidebar=False,
                  ShowTabView=False, ShowToolbar=False, ShowPathbar=False,
                  ShowStatusBar=False, ContainerShowSidebar=False, SidebarWidth=0)
    icons = dict(viewOptionsVersion=1, gridOffsetX=0.0, gridOffsetY=0.0,
                 gridSpacing=100.0, arrangeBy="none", iconSize=110.0, textSize=14.0,
                 labelOnBottom=True, showIconPreview=True, showItemInfo=False,
                 scrollPositionX=0.0, scrollPositionY=0.0, backgroundType=2,
                 backgroundImageAlias=_background_alias(volume, image))
    return _store([
        (".", b"bwsp", b"blob", plistlib.dumps(window, fmt=plistlib.FMT_BINARY)),
        (".", b"icvp", b"blob", plistlib.dumps(icons, fmt=plistlib.FMT_BINARY)),
        (".", b"vSrn", b"long", struct.pack(">I", 1)),
        (".", b"icvl", b"type", b"icnv"),
        (APP, b"Iloc", b"blob", struct.pack(">IIII", 166, 225, 0xffffffff, 0xffff0000)),
        ("Applications", b"Iloc", b"blob", struct.pack(">IIII", 494, 225, 0xffffffff, 0xffff0000)),
    ])
