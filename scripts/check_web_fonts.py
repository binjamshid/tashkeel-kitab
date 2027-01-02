"""Compare an enhanced local font to the marked original in offline browser engines."""
import argparse
from base64 import b64encode
from hashlib import sha256
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from check_font_port import prediction_examples

CHECK = """async ({original, candidate, examples, automatic}) => {
    for (const [name, data] of [['Original', original], ['Enhanced', candidate]]) {
        const bytes = Uint8Array.from(atob(data), c => c.charCodeAt(0))
        const face = new FontFace(name, bytes)
        await face.load()
        if (face.status !== 'loaded') throw new Error('Font failed to load')
        document.fonts.add(face)
    }
    await document.fonts.ready
    const canvas = document.createElement('canvas')
    canvas.width = 1600
    canvas.height = 160
    const ctx = canvas.getContext('2d', {willReadFrequently: true})
    const sample = document.createElement('span')
    sample.lang = 'ar'
    sample.dir = 'rtl'
    sample.style.fontFamily = 'Enhanced'
    sample.style.fontKerning = 'normal'
    sample.style.textRendering = 'optimizeLegibility'
    document.body.appendChild(sample)
    function render(font, text) {
        ctx.clearRect(0, 0, canvas.width, canvas.height)
        ctx.font = '44px ' + font
        ctx.textAlign = 'right'
        ctx.direction = 'rtl'
        // An automatic canvas setting can shape a single word at a time.
        if (!automatic) {
            ctx.fontKerning = 'normal'
            ctx.textRendering = 'optimizeLegibility'
        }
        const width = ctx.measureText(text).width
        if (!(width > 0 && width < canvas.width - 60)) throw new Error('Missing or clipped text')
        ctx.fillText(text, canvas.width-30, 100)
        const pixels = ctx.getImageData(0, 0, canvas.width, canvas.height).data
        if (!pixels.some(v=>v)) throw new Error('Blank rendering')
        return new Uint32Array(pixels.buffer)
    }
    function same(a,b) {
        for(let i=0;i<a.length;i++) if(a[i]!==b[i]) return false
        return true
    }
    let failures = [], unchanged = 0, controls = 0
    for(const [i, [bare, marked]] of examples.entries()) {
        const rendered = render('Enhanced',bare)
        const target = render('Original',marked)
        if(!same(rendered, target)) failures.push(i+1)
        if(!same(render('Original',bare),target)) controls++
        sample.textContent = bare
        const range = document.createRange()
        range.selectNodeContents(sample)
        const selection = document.getSelection()
        selection.removeAllRanges()
        selection.addRange(range)
        if(selection.toString()===bare) unchanged++
    }
    return {tested:examples.length, failures, unchanged, controls}
}"""


DOM = """async ([name, examples]) => {
    document.body.style.cssText = 'margin:0; background:white; color:black;'
    document.body.replaceChildren()
    for (const text of examples) {
        const node = document.createElement('div')
        node.lang = 'ar'
        node.dir = 'rtl'
        node.style.cssText = 'font:44px/140px '+name+';font-kerning:normal;text-rendering:optimizeLegibility;'
            +'box-sizing:border-box;width:1600px;appearance:none;resize:none;border:0;display:block;'
            +'margin:0;padding:0 30px;height:140px;white-space:pre-line;overflow:hidden;'
        node.textContent = text
        document.body.appendChild(node)
        if ((node.value ?? node.textContent) !== text) throw Error('Changed source text')
        if(node.scrollWidth > node.clientWidth || node.scrollHeight > node.clientHeight)
            throw Error('Text leaves its test row')
    }
    await document.fonts.ready
}"""


EDITOR = DOM.replace("createElement('div')", "createElement('textarea')")


def dom_failures(page, examples, *, editor=False):
    """Compare identically positioned DOM rows, including shaping across spaces."""
    script = EDITOR if editor else DOM
    failed = []
    for first in range(0, len(examples), 8):
        batch = examples[first:first+8]
        def snapshot(font, column):
            page.evaluate(script, [font, [pair[column] for pair in batch]])
            return page.screenshot(clip=dict(x=0, y=0, width=1600, height=140*len(batch)))
        if snapshot("Enhanced", 0) == snapshot("Original", 1):
            continue
        original = [page.locator("body > *").nth(i).screenshot() for i in range(len(batch))]
        snapshot("Enhanced", 0)
        changed = [first+i+1 for i, reference in enumerate(original)
                   if page.locator("body > *").nth(i).screenshot() != reference]
        if not changed:
            raise ValueError("Page output varied between runs")
        failed.extend(changed)
    return failed


def check(engine, base, candidate, examples, *, automatic=False):
    browser = engine.launch(headless=True)
    try:
        context = browser.new_context(locale="ar-OM", offline=True, service_workers="block",
                                      viewport=dict(width=1600, height=1120), device_scale_factor=1)
        page = context.new_page()
        egress = []
        page.on("request", lambda r: egress.append(r.resource_type) if r.url.startswith(("http:", "https:")) else None)
        page.set_content('<!doctype html><html lang="ar" dir="rtl"><body></body></html>')
        result = page.evaluate(CHECK, dict(original=b64encode(base).decode(), candidate=b64encode(candidate).decode(),
                                           examples=examples, automatic=automatic))
        result["canvas"] = "automatic" if automatic else "normal kerning, optimizeLegibility"
        result["dom_failures"] = dom_failures(page, examples)
        result["editor_failures"] = dom_failures(page, examples, editor=True)
        if egress or result["controls"] != len(examples) or not examples or result["unchanged"] != len(examples):
            raise ValueError("Unexpected network request, text change, empty set or ineffective control")
        return dict(engine=engine.name, version=browser.version, network_requests=len(egress), **result)
    finally:
        browser.close()


def apple(base, candidate, examples, *, automatic=False):
    source = Path(__file__).resolve().parents[1] / "ios/Tools/check_webkit.swift"
    fields = dict(original=b64encode(base).decode(), candidate=b64encode(candidate).decode(),
                  examples=examples, automatic=automatic)
    with TemporaryDirectory() as folder:
        binary = Path(folder) / "check_webkit"
        subprocess.run(["xcrun", "swiftc", "-swift-version", "5", "-parse-as-library", source, "-o", binary],
                       check=True, timeout=120)
        run = subprocess.run([binary], text=True, stdout=subprocess.PIPE, check=True, timeout=135,
                             input=json.dumps(dict(check=CHECK, parameters=fields, dom=DOM, editor=EDITOR)))
    report = json.loads(run.stdout)
    if not examples or any(report[k] != len(examples) for k in ("tested", "controls", "unchanged")):
        raise ValueError("Incomplete native WebKit comparison")
    report["canvas"] = "automatic" if automatic else "normal kerning, optimizeLegibility"
    return report


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("base", type=Path)
    cli.add_argument("candidate", type=Path)
    cli.add_argument("--engine", choices=["chromium", "webkit", "firefox", "apple"], action="append")
    cli.add_argument("--pinned", action="store_true", help="Test the unmodified public reading rules")
    cli.add_argument("--automatic-canvas", action="store_true",
                     help="also investigate a host that leaves canvas text rendering automatic")
    args = cli.parse_args()
    files = args.base.read_bytes(), args.candidate.read_bytes()
    items = prediction_examples(senses=not args.pinned)
    if files[0] == files[1] or len(items) != (19 if args.pinned else 115):
        raise ValueError("Missing font variants or examples")
    results = []
    for name in args.engine or ["chromium", "webkit", "firefox"]:
        for auto in ([False, True] if args.automatic_canvas else [False]):
            if name == "apple":
                results.append(apple(*files, items, automatic=auto))
            else:
                from playwright.sync_api import sync_playwright
                with sync_playwright() as playwright:
                    results.append(check(getattr(playwright, name), *files, items, automatic=auto))
    print(json.dumps(dict(base=sha256(files[0]).hexdigest(), candidate=sha256(files[1]).hexdigest(),
                          suite="pinned" if args.pinned else "senses", results=results), indent=2))
    if any(r["failures"] or r["dom_failures"] or r["editor_failures"] for r in results):
        raise SystemExit("Font rendering mismatch")
