"""One bounded child per job. Only JSON, bitmap previews and staged output cross the boundary."""
import base64
import json
import re
import sys
import unicodedata
from hashlib import sha256
from io import BytesIO
from pathlib import Path
from zipfile import ZipFile

from build_font import ARABIC_LETTERS, DIACRITICS
from case_grammar import SOURCE_SHA
from port_font import ROOT, port_font, resource
from workshop import (WorkshopError, inspect_file, local_bytes, open_face, publish, require,
                      select_instance)

# Keep punctuation, existing mark sequences, bidi controls and non-Arabic runs byte-for-byte.
ARABIC_RUN = re.compile(f"[{ARABIC_LETTERS}{''.join(sorted(DIACRITICS))} ]+")


def unicode_text(text):
    import uharfbuzz as hb
    from eval_font import shape_to_diacritized
    from fontTools.ttLib import TTFont

    require(len(text) <= 16000, "text")
    data = resource("dist/TashkeelKitab.ttf", SOURCE_SHA)
    font = hb.Font(hb.Face(data))
    with TTFont(BytesIO(data)) as tt:
        order = tt.getGlyphOrder()

    def convert(match):
        original = match.group()
        plain = "".join(ch for ch in original if ch not in DIACRITICS)
        if not plain.strip():
            return original
        predicted = shape_to_diacritized(font, order, plain)
        marks = []
        for char in predicted:
            if char in DIACRITICS and marks:
                marks[-1] += char
            else:
                marks.append("")
        require(len(marks) == len(plain), "integrity")
        out, index = [], 0
        for i, ch in enumerate(original):
            out.append(ch)
            if ch not in DIACRITICS:
                next_pos = match.start() + i + 1
                if next_pos == len(text) or not unicodedata.category(text[next_pos]).startswith("M"):
                    out.append(marks[index])
                index += 1
        return "".join(out)
    return ARABIC_RUN.sub(convert, text)


def selected(request):
    data = local_bytes(request["path"])
    require(sha256(data).hexdigest() == request["sha256"], "changed")
    with open_face(data, request["face"]) as font:
        select_instance(font, request["axes"])
        font.flavor = None
        font.flavorData = None
        stream = BytesIO()
        font.save(stream)
        return stream.getvalue(), font["name"].getBestSubFamilyName()


def preview(request):
    # Resolve a private, process-only face. No system installation or persistence.
    from PySide6.QtCore import QBuffer, QIODevice, Qt
    from PySide6.QtGui import QFontDatabase, QFontMetrics, QGuiApplication, QImage, QPainter

    app = QGuiApplication(["workshop", "-platform", "offscreen"])
    data, style = selected(request)
    index = QFontDatabase.addApplicationFontFromData(data)
    require(index >= 0, "preview")
    family = QFontDatabase.applicationFontFamilies(index)[0]
    style = style or QFontDatabase.styles(family)[0]
    font = QFontDatabase.font(family, style, 30)
    image = QImage(1100, 104, QImage.Format.Format_ARGB32_Premultiplied)
    encoded = []
    text = request["text"]
    for line in (text, request["reviewed"] or "السَّلَامُ عَلَيْكُمْ", unicode_text(text), "السَّلَامُ 123 · ABC"):
        font.setPixelSize(48)
        width = QFontMetrics(font).horizontalAdvance(line[:70])
        if width > image.width() - 32:
            font.setPixelSize(max(12, 48 * (image.width() - 32) // width))
        image.fill(Qt.GlobalColor.white)
        painter = QPainter(image)
        try:
            painter.setFont(font)
            painter.drawText(image.rect(), Qt.AlignmentFlag.AlignCenter, line[:70])
        finally:
            painter.end()
        buffer = QBuffer()
        buffer.open(QIODevice.OpenModeFlag.WriteOnly)
        require(image.save(buffer, "PNG"), "preview")
        encoded.append(base64.b64encode(bytes(buffer.data())).decode("ascii"))
    app.quit()
    return encoded


def package(request):
    stage = Path(request["stage"])
    formats = request["formats"]
    require(request["modify"] and ("web" not in formats or request["embed"]), "rights")
    optional = ROOT / "desktop/model.json"
    checksum = ROOT / "desktop/model.sha256"
    has_model = optional.exists() or checksum.exists()
    if has_model:
        require(optional.is_file() and checksum.is_file(), "integrity")
    outputs = port_font(request["path"], request["family"], stage, optional if has_model else None,
                        face=request["face"], axes=request["axes"], formats=formats,
                        source_sha=request["sha256"],
                        model_sha=checksum.read_text(encoding="ascii").strip() if has_model else None)
    archive = stage / "verified.zip"
    with ZipFile(archive, "x") as bundle:
        for path in outputs:
            bundle.write(path, path.name)
        bundle.write(ROOT / "LICENSE", "Tashkeel-LICENSE.txt")
        bundle.write(ROOT / "desktop/INSTALL.txt", "INSTALL.txt")
    with ZipFile(archive) as bundle:
        require(bundle.testzip() is None, "integrity")
        manifest = json.loads(bundle.read(outputs[-1].name))
        for name, digest in manifest["outputs"].items():
            require(sha256(bundle.read(name)).hexdigest() == digest, "integrity")
    return dict(name=outputs[-1].stem, checks=manifest["checks"])


def save_package(stage, name):
    require(re.fullmatch("[A-Za-z0-9-]{1,63}", name), "family")
    source = stage / "verified.zip"
    require(source.is_file() and not source.is_symlink(), "invalid")
    for index in range(1000):
        suffix = f"-{index}" if index else ""
        candidate = stage / f"{name}{suffix}.zip"
        source.rename(candidate)
        try:
            return publish([candidate], stage.parent)[0]
        except FileExistsError:
            source = candidate
    raise WorkshopError("storage")


def poll_job(receiver, process, *, expired):
    """An interrupted pipe gives no evidence about the validity of a font."""
    try:
        if not receiver.poll():
            if process.is_alive():
                return {"error": "timeout"} if expired else None
            # A final reply can arrive between polling and observing exit.
            if not receiver.poll():
                return {"error": "interrupted"}
        reply = json.loads(receiver.recv_bytes(8 << 20))
    except (EOFError, OSError, ValueError, RecursionError):
        return {"error": "interrupted"}
    if isinstance(reply, dict):
        if set(reply) == {"error"} and isinstance(reply["error"], str) and reply["error"]:
            return reply
        if set(reply) == {"result"} and isinstance(reply["result"], (dict, list, str)):
            return reply
    return {"error": "interrupted"}


def run_job(pipe, request):
    try:
        if sys.platform != "win32":
            import resource as limits
            limits.setrlimit(limits.RLIMIT_CPU, (290, 295))
            limits.setrlimit(limits.RLIMIT_FSIZE, (512 << 20, 512 << 20))
            if sys.platform.startswith("linux"):
                limits.setrlimit(limits.RLIMIT_AS, (4 << 30, 4 << 30))
        action = request["action"]
        if action == "inspect":
            value = inspect_file(request["path"])
        elif action == "text":
            value = unicode_text(request["text"])
        elif action == "preview":
            value = preview(request)
        elif action == "export":
            value = package(request)
        else:
            raise WorkshopError("invalid")
        response = {"result": value}
    except WorkshopError as exc:
        response = {"error": exc.code}
    except OSError:
        response = {"error": "storage" if request["action"] == "export" else "local"}
    except Exception:
        response = {"error": {"preview": "preview", "export": "verify"}.get(request["action"], "invalid")}
    try:
        pipe.send_bytes(json.dumps(response, ensure_ascii=False).encode())
    finally:
        pipe.close()
