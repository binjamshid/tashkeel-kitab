"""Synthetic review, draft and adjudication exercise in an offline browser."""
from argparse import ArgumentParser
from pathlib import Path

from playwright.sync_api import sync_playwright

from quality_data import audit, decode, require
from quality_review import canonical, finalize, prepare, reconcile

PAGE = Path(__file__).resolve().parents[1] / "docs/qa/offline/review.html"


def upload(page, name, payload):
    page.locator("#"+name).set_input_files(dict(name=name+".json", mimeType="application/json",
                                                buffer=canonical(payload).encode()))


def save(page, name):
    with page.expect_download() as download:
        page.locator("#"+name).click()
    return decode(download.value.path().read_text(encoding="utf-8"))


def exercise(engine):
    browser = engine.launch(headless=True)
    try:
        ctx = browser.new_context(offline=True, accept_downloads=True, viewport={"width": 390, "height": 844})
        errors = []
        ctx.on("request", lambda req: errors.append("network") if req.url.startswith(("https:", "http:")) else None)
        page = ctx.new_page()
        page.on("pageerror", lambda _: errors.append("script"))
        page.on("dialog", lambda dialog: dialog.accept())
        page.set_default_timeout(8000)
        page.goto(PAGE.as_uri())
        page.locator("#try").click()
        page.locator('[data-mark="َ"]').click()
        require(page.locator("#r0-form").input_value() == "قَرأت" and page.locator("#export").is_disabled(),
                "practice mode or vowel picker")
        source = dict(id="artificial", text="A ✦ 😀 بِهِ، بِهِ", split="blind", register="msa",
                      doc="one", work="sample", author="fixture", edition="one", family="one", license="control")
        records = {source["id"]: source}
        packet, _ = prepare(records)
        reviews = []
        for user in ("one", "two"):
            page.reload()
            if user == "two":
                page.set_viewport_size({"width": 1024, "height": 900})
                page.locator("#lang").click()
            upload(page, "packet", packet)
            require(page.locator("#passage mark").inner_text() == "بِهِ", "offset lost across emoji")
            require(page.evaluate("document.documentElement.scrollWidth <= innerWidth"), "overflow")
            page.locator("#reviewer").fill(user)
            for i in (1, 2):
                page.locator("#entryFocus").fill("construction")
                for key, value in dict(oov=str(i == 2 and user == "two").lower(), mandatory="true",
                                       unresolved="false", suffix="1").items():
                    page.locator("#"+key).select_option(value)
                page.locator("#r0-carrier").select_option("0")
                page.locator("#r0-status").select_option("none")
                for k, v in dict(role="prep", state="none", sign="none", head="root", governor="implicit",
                                 cause="fixed", rationale="rule", segmentation="1").items():
                    page.locator("#r0-"+k).fill(v)
                if i == 1:
                    page.locator("#r0-form").fill("بِهُ")
                    page.locator("#commit").click()
                    require(bool(page.locator("#status").inner_text()), "incompatible vowel was accepted")
                    page.locator("#r0-form").fill("بِهِ")
                page.locator("#commit").click()
                if i == 1:
                    page.locator("#entryFocus").fill("unfinished")
                    draft = save(page,"draft")
                    page.reload()
                    upload(page,"packet",packet)
                    upload(page,"resume",draft)
                    page.wait_for_function("document.querySelector('#entryFocus')?.value === 'unfinished'")
                    require(page.locator("#export").is_disabled(), "partial draft exported")
            page.locator("#r0-role").fill("")
            require(page.locator("#export").is_disabled(), "editing did not revoke confirmation")
            page.locator("#r0-role").fill("prep")
            page.locator("#commit").click()
            reviews.append(save(page,"export"))
        disputed, _ = reconcile(records, *reviews)
        require(list(disputed["differences"]) == ["s1.w2"], "mismatched disagreement")
        page.reload()
        upload(page,"packet",disputed)
        page.locator("#choices button").first.click()
        page.locator("#reviewer").fill("resolution")
        page.locator("#commit").click()
        corpus, gold, result = finalize(records,*reviews,save(page,"export"))
        require(len(gold) == 2 and result["disagreements"] == 1 and "sparse:msa" in audit(corpus)["failures"],
                "invalid reconciliation or incomplete set accepted")
        require(not errors, "browser errors or network activity")
        print(f"{engine.name} {browser.version}, two offline reviews, one resolution, no network requests")
    finally:
        browser.close()


if __name__ == "__main__":
    cli = ArgumentParser(description=__doc__)
    cli.add_argument("--engine", action="append", choices=["chromium", "firefox", "webkit"], required=True)
    args = cli.parse_args()
    with sync_playwright() as tools:
        for name in args.engine:
            exercise(getattr(tools,name))
