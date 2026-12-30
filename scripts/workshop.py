"""Shared, UI-independent font inspection, instance selection and publication."""
import math
import os
import stat
import struct
from hashlib import sha256
from io import BytesIO
from pathlib import Path

from build_font import ARABIC_LETTERS, DIACRITICS
from fontTools.ttLib import TTFont, TTLibError
from fontTools.ttLib.woff2 import WOFF2DirectoryEntry
from fontTools.varLib.instancer import instantiateVariableFont, setRibbiBits

MAX_FILE = 64 << 20
MAX_EXPANDED = 128 << 20
MAX_FACES = 32
MAX_TABLES = 256
REQUIRED = {ord(c) for c in ARABIC_LETTERS + " "} | set(map(ord, DIACRITICS))
MARKER = "Tashkeel Kitab / port 1"
SFNT = {b"OTTO": "OTF", b"\0\1\0\0": "TTF", b"true": "TTF"}


class WorkshopError(ValueError):
    def __init__(self, code, detail=""):
        self.code = code
        self.detail = detail
        super().__init__(f"{code} {detail}".strip())


def local_bytes(path, limit=MAX_FILE):
    path = Path(path)
    info = path.lstat()
    # SF_DATALESS on macOS, OFFLINE / RECALL_ON_OPEN / RECALL_ON_DATA_ACCESS on Windows.
    if (not stat.S_ISREG(info.st_mode) or getattr(info, "st_flags", 0) & 0x40000000
            or getattr(info, "st_file_attributes", 0) & 0x441000 or path.name.endswith(".icloud")):
        raise WorkshopError("local")
    if info.st_size > limit:
        raise WorkshopError("large")
    flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0) | getattr(os, "O_BINARY", 0)
    with os.fdopen(os.open(path, flags), "rb") as handle:
        if not os.path.samestat(info, os.fstat(handle.fileno())):
            raise WorkshopError("changed")
        data = handle.read(limit + 1)
    if len(data) != info.st_size:
        raise WorkshopError("changed")
    return data


def require(ok, code="invalid"):
    if not ok:
        raise WorkshopError(code)


def preflight(data):
    """Bound directories, spans and both transformed and original sizes before decompression."""
    def unpack(fmt, pos):
        require(0 <= pos and pos + struct.calcsize(">" + fmt) <= len(data))
        return struct.unpack_from(">" + fmt, data, pos)

    def check_ranges(records, minimum):
        end = minimum
        for start, size in sorted(records):
            if size:
                require(start >= end and start + size <= len(data))
                end = start + size

    require(len(data) <= MAX_FILE, "large")
    magic = data[:4]
    if magic in (b"wOFF", b"wOF2"):
        flavor, length, count, reserved, total = unpack("4sIHHI", 4)
        require(flavor in SFNT and length == len(data) and reserved == 0)
        require(0 < count <= MAX_TABLES and 0 < total <= MAX_EXPANDED, "large")
        web2 = magic == b"wOF2"
        header = 48 if web2 else 44
        meta, size, expanded, private, private_size = unpack("5I", header - 20)
        require(expanded <= 1 << 20, "large")
        ranges = [(meta, size), (private, private_size)]
        seen = set()
        original = transformed = 0
        stream = BytesIO(data)
        stream.seek(header)
        for i in range(count):
            if web2:
                entry = WOFF2DirectoryEntry()
                try:
                    entry.fromFile(stream)
                except (TTLibError, IndexError, struct.error, AssertionError) as exc:
                    raise WorkshopError("invalid") from exc
                tag, raw = entry.tag, entry.origLength
                transformed += entry.length
            else:
                tag, offset, compressed, raw, _ = unpack("4s4I", header + 20 * i)
                require(compressed <= raw)
                ranges.append((offset, compressed))
            require(tag not in seen)
            seen.add(tag)
            original += raw
        require(max(original, transformed) <= MAX_EXPANDED, "large")
        if web2:
            ranges.append((stream.tell(), unpack("I", 20)[0]))
        check_ranges(ranges, stream.tell() if web2 else header + 20 * count)
        return ("WOFF2" if web2 else "WOFF"), 1

    offsets = [0]
    if magic == b"ttcf":
        version, faces = unpack("II", 4)
        require(version in (65536, 131072))
        require(0 < faces <= MAX_FACES, "large")
        offsets = unpack(f"{faces}I", 12)
        require(min(offsets) >= 12 + 4 * faces)
    expanded = 0
    for offset in offsets:
        signature, count = unpack("4sH", offset)
        require(signature in SFNT and 0 < count <= MAX_TABLES)
        seen, ranges = set(), []
        end = offset + 12 + count * 16
        for i in range(count):
            tag, _, start, size = unpack("4sIII", offset + 12 + i * 16)
            require(tag not in seen and (start >= end or start + size <= offset))
            seen.add(tag)
            ranges.append((start, size))
            expanded += size
        check_ranges(ranges, 12)
    require(expanded <= MAX_EXPANDED, "large")
    return ("collection" if magic == b"ttcf" else SFNT[magic]), len(offsets)


def open_face(data, index=0):
    _, count = preflight(data)
    require(0 <= index < count, "face")
    font = TTFont(BytesIO(data), fontNumber=index, recalcBBoxes=False, recalcTimestamp=False)
    require("maxp" in font and 0 < font["maxp"].numGlyphs <= 65535)
    if "glyf" in font:
        # Check actual component graphs. The maxp declarations alone are untrusted.
        glyf = font["glyf"]
        depths = {}

        def depth(name, trail):
            require(name not in trail and len(trail) <= 32, "recursion")
            if name not in depths:
                glyph = glyf[name]
                refs = glyph.components if glyph.isComposite() else ()
                require(len(refs) <= 1024, "recursion")
                depths[name] = 1 + max((depth(c.glyphName, trail | {name}) for c in refs), default=0)
                require(depths[name] <= 33, "recursion")
            return depths[name]
        for name in font.getGlyphOrder():
            depth(name, set())
    return font


def variable_info(font):
    if "fvar" not in font:
        return [], []
    fvar = font["fvar"]
    require(0 < len(fvar.axes) <= 32 and len(fvar.instances) <= 1024, "large")
    names = font["name"]
    axes = [dict(tag=str(a.axisTag), name=names.getDebugName(a.axisNameID) or str(a.axisTag),
                 low=a.minValue, default=a.defaultValue, high=a.maxValue) for a in fvar.axes]
    require(len({a["tag"] for a in axes}) == len(axes))
    require(all(a["low"] <= a["default"] <= a["high"] for a in axes))
    instances = [dict(name=names.getDebugName(item.subfamilyNameID) or str(i + 1),
                      axes=dict(item.coordinates)) for i, item in enumerate(fvar.instances)]
    return axes, instances


def select_instance(font, axes=None, instance=None):
    specs, instances = variable_info(font)
    selected = {a["tag"]: a["default"] for a in specs}
    if instance is not None:
        require(0 <= instance < len(instances), "axis")
        selected.update(instances[instance]["axes"])
    require(set(axes or {}) <= selected.keys(), "axis")
    selected.update(axes or {})
    for spec in specs:
        value = selected[spec["tag"]]
        require(math.isfinite(value) and spec["low"] <= value <= spec["high"], "axis")
    if specs:
        # fvar uses 16.16 fixed point. Round UI values to the same precision.
        selected = {tag: round(value * 65536) / 65536 for tag, value in selected.items()}
        style = next((i["name"] for i in instances if i["axes"] == selected), None)
        font.recalcBBoxes = True
        instantiateVariableFont(font, selected, inplace=True, static=True)
        require("fvar" not in font, "axis")
        if not style:
            style = " ".join(f"{k}{v:g}" for k, v in selected.items())
        for name_id in (2, 17, 22):
            font["name"].removeNames(nameID=name_id)
            font["name"].setName(style, name_id, 3, 1, 0x409)
        if "OS/2" in font:
            setRibbiBits(font)
    return selected


def describe_face(font):
    names = font.get("name")
    axes, instances = variable_info(font)
    issues = []
    outlines = [t for t in ("glyf", "CFF ", "CFF2") if t in font]
    if any(t in font for t in ("COLR", "SVG ", "CBDT", "sbix", "EBDT", "bdat")):
        issues.append("color")
    if len(outlines) != 1:
        issues.append("outline")
    if not {"OS/2", "head", "hmtx", "name", "cmap"}.issubset(font.keys()):
        issues.append("tables")
    cmap = (font.getBestCmap() or {}) if "cmap" in font else {}
    missing = sorted(REQUIRED - cmap.keys())
    if missing:
        issues.append("missing")
    elif len({cmap[cp] for cp in REQUIRED}) != len(REQUIRED):
        issues.append("alias")
    if ("GSUB" not in font or not any(
            entry.ScriptTag == "arab" and entry.Script.DefaultLangSys
            for entry in font["GSUB"].table.ScriptList.ScriptRecord)):
        issues.append("joining")
    if ("GPOS" not in font or not any(
            entry.FeatureTag == "mark" and entry.Feature.LookupListIndex
            for entry in font["GPOS"].table.FeatureList.FeatureRecord)):
        issues.append("position")
    if "GDEF" not in font or not font["GDEF"].table.GlyphClassDef:
        issues.append("classes")
    if ((names and any(rec.nameID >= 256 and rec.toUnicode() == MARKER for rec in names.names))
            or any(g.startswith("tashkeel.") for g in font.getGlyphOrder())):
        issues.append("enhanced")
    bits = font["OS/2"].fsType if "OS/2" in font else None
    if bits is None or bits & ~0x10C or (bits & 12) == 12:
        issues.append("restricted")
    if "DSIG" in font and font["DSIG"].usNumSigs:
        issues.append("signed")
    return dict(family=(names.getBestFamilyName() if names else None) or "—",
                style=(names.getBestSubFamilyName() if names else None) or "—",
                outline=outlines[0].strip() if outlines else "—", fsType=bits,
                license=[names.getDebugName(k) for k in (13, 14) if names and names.getDebugName(k)],
                axes=axes, instances=instances, issues=issues,
                missing=[f"U+{cp:04X}" for cp in missing])


def inspect_file(path):
    data = local_bytes(path)
    kind, count = preflight(data)
    faces = []
    for index in range(count):
        try:
            with open_face(data, index) as font:
                faces.append(describe_face(font))
        except Exception as exc:
            faces.append(dict(family="—", style="—", outline="—", fsType=None, axes=[], instances=[],
                              license=[], missing=[], issues=[getattr(exc, "code", "invalid")]))
    return dict(format=kind, sha256=sha256(data).hexdigest(), faces=faces)


def publish(files, destination):
    """Link completed files only, with the manifest last. Never replace an existing inode."""
    linked = []
    try:
        for source in files:
            path = destination / source.name
            with source.open("rb") as handle:
                os.fsync(handle.fileno())
            os.link(source, path)
            linked.append((source, path))
    except BaseException:
        for source, path in reversed(linked):
            try:
                if os.path.samestat(source.stat(), path.lstat()):
                    path.unlink()
            except FileNotFoundError:
                pass
        raise
    return [path for _, path in linked]
