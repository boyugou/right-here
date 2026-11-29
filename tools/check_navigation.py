# /// script
# requires-python = ">=3.10"
# dependencies = ["playwright>=1.50,<2"]
# ///
"""Check the actual keyboard path to a docs section and the installer links with an isolated Chrome profile."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *_):
        pass


ROOT = Path(__file__).resolve().parents[1]
DOWNLOAD = "https://github.com/boyugou/right-here/releases/latest/download/Right-Here.dmg"
HIT_TEST = """element => {
    const rect = element.getBoundingClientRect();
    return element.contains(document.elementFromPoint(rect.x + rect.width / 2, rect.y + rect.height / 2));
}"""


def check(browser, base, width, height, language):
    page = browser.new_page(viewport={"width": width, "height": height}, reduced_motion="reduce")
    try:
        page.goto(f"{base}/index.html?lang={language}")
        expect(page.locator("html")).to_have_attribute("lang", language)
        expect(page.locator(".actions .primary").first).to_have_attribute("href", DOWNLOAD)
        page.goto(f"{base}/docs.html?lang={language}")
        expect(page.locator("html")).to_have_attribute("lang", language)
        expect(page.locator("#install ol a").first).to_have_attribute("href", DOWNLOAD)
        page.keyboard.press("Tab")
        skip = page.locator(".skip")
        expect(skip).to_be_focused()
        assert skip.evaluate(HIT_TEST), f"{width}px: focused skip link covered"
        page.keyboard.press("Enter")
        expect(page).to_have_url(f"{base}/docs.html?lang={language}#main")
        link = page.locator('.toc a[href="#config"]')
        link.focus()
        page.keyboard.press("Enter")
        expect(page).to_have_url(f"{base}/docs.html?lang={language}#config")
        assert page.locator("#config h2").evaluate(HIT_TEST), f"{width}px: target heading covered"
        print(f"{width} × {height}, {language}: install and keyboard navigation OK")
    finally:
        page.close()


if __name__ == "__main__":
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Handler, directory=ROOT)) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser = pw.chromium.launch(channel="chrome")
                for viewport in [(390, 844, "zh-Hans"), (768, 800, "de"), (1024, 480, "ar"), (1440, 900, "en")]:
                    check(browser, f"http://127.0.0.1:{server.server_port}", *viewport)
                browser.close()
        finally:
            server.shutdown()
