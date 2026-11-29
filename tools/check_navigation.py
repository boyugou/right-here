# /// script
# requires-python = ">=3.10"
# dependencies = ["playwright>=1.50,<2"]
# ///
"""Exercise the Finder demo, installer links and docs navigation in Chrome or WebKit."""
import argparse
import json
import sys
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def handle(self):
        try:
            super().handle()
        except (ConnectionResetError, BrokenPipeError):
            # Closing a test page abandons any outstanding asset requests.
            pass


ROOT = Path(__file__).resolve().parents[1]
DOWNLOAD = "https://github.com/boyugou/right-here/releases/latest/download/Right-Here.dmg"
HIT_TEST = """element => {
    const rect = element.getBoundingClientRect();
    return element.contains(document.elementFromPoint(rect.x + rect.width / 2, rect.y + rect.height / 2));
}"""

def check_menu(page, language, width, next_control):
    strings = json.loads((ROOT / "i18n" / f"{language}.json").read_text())
    rtl = page.locator("html").get_attribute("dir") == "rtl"
    enter = "ArrowLeft" if rtl else "ArrowRight"
    leave = "ArrowRight" if rtl else "ArrowLeft"
    menu = page.locator(".try-menu")
    panel = page.locator("#try-panel")
    group = menu.get_by_role("button", name=strings["finder.group.more-agent-options"], exact=True)
    presets = menu.get_by_role("button", name=strings["finder.group.agent-presets"], exact=True)
    review = menu.locator('[data-action="preset.review"]')
    group.focus()
    group.press(enter)
    expect(group).to_have_attribute("aria-expanded", "true")
    page.keyboard.press("End")
    expect(presets).to_be_focused()
    presets.press(enter)
    expect(review).to_be_focused()

    # A third-level row must fit on the menu's side of the result panel, in both directions.
    bounds = menu.bounding_box()
    leaf = review.bounding_box()
    assert bounds and leaf and leaf["x"] >= bounds["x"] - 1 and leaf["x"] + leaf["width"] <= bounds["x"] + bounds["width"] + 1
    if width < 1000:
        assert leaf["height"] >= 44
        parent = presets.bounding_box()
        assert parent and leaf["width"] < parent["width"] - 10, "nested levels need a visible inset"
    review.press(leave)
    expect(presets).to_be_focused()
    expect(presets).to_have_attribute("aria-expanded", "false")
    presets.press(enter)
    group.focus()
    group.press("Escape")
    expect(group).to_be_focused()
    expect(group).to_have_attribute("aria-expanded", "false")
    expect(review).to_be_hidden()

    new_file = menu.get_by_role("button", name=strings["finder.group.new-file"], exact=True)
    group.press(enter)
    new_file.focus()
    new_file.press("Escape")
    expect(group).to_have_attribute("aria-expanded", "false")
    expect(new_file).to_be_focused()
    new_file.press(enter)
    page.keyboard.press("End")
    ppt = menu.locator('[data-action="new-file.pptx"]')
    expect(ppt).to_be_focused()
    ppt.press("ArrowUp")
    sheet = menu.locator('[data-action="new-file.xlsx"]')
    expect(sheet).to_be_focused()
    sheet.press("Enter")
    expect(sheet).to_have_attribute("aria-pressed", "true")
    expect(panel.locator(".try-title")).to_have_text(strings["finder.action.new-file.xlsx"])
    expect(panel.locator(".try-command code")).to_have_text("rh run new-file.xlsx main.swift")
    expect(panel.locator(".try-text")).to_have_text("untitled.xlsx")
    if width < 1000:
        expect(panel).to_be_focused()
        page.keyboard.press("Escape")
        expect(sheet).to_be_focused()
        sheet.press("Enter")
        page.keyboard.press(next_control)
        expect(panel.locator(".try-back")).to_be_focused()
        page.keyboard.press("Enter")
        expect(sheet).to_be_focused()

    other = "zh-Hans" if language == "en" else "en"
    page.locator("#lang").select_option(other)
    translated = json.loads((ROOT / "i18n" / f"{other}.json").read_text())
    expect(panel.locator(".try-title")).to_have_text(translated["finder.action.new-file.xlsx"])
    expect(sheet).to_have_attribute("aria-pressed", "true")


def check(browser, base, width, height, language):
    page = browser.new_page(viewport={"width": width, "height": height}, reduced_motion="reduce")
    # With the Mac's default keyboard navigation, WebKit includes buttons and links on Option-Tab.
    next_control = "Alt+Tab" if browser.browser_type.name == "webkit" and sys.platform == "darwin" else "Tab"
    try:
        page.goto(f"{base}/index.html?lang={language}")
        expect(page.locator("html")).to_have_attribute("lang", language)
        expect(page.locator(".actions .primary").first).to_have_attribute("href", DOWNLOAD)
        check_menu(page, language, width, next_control)
        page.goto(f"{base}/docs.html?lang={language}")
        expect(page.locator("html")).to_have_attribute("lang", language)
        expect(page.locator("#install ol a").first).to_have_attribute("href", DOWNLOAD)
        page.keyboard.press(next_control)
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
        print(f"{width} × {height}, {language}: Finder demo, install and docs navigation OK")
    finally:
        page.close()


def check_forced_colors(browser, base):
    page = browser.new_page(forced_colors="active")
    try:
        page.goto(f"{base}/index.html?lang=ar")
        expect(page.locator("html")).to_have_attribute("dir", "rtl")
        menu = page.locator(".try-menu")
        initial = menu.locator('[aria-pressed="true"]')
        original_action = initial.get_attribute("data-action")
        editor = menu.locator('[data-action="open.editor"]')
        expect(initial).to_have_css("border-inline-start-style", "solid")
        expect(editor).to_have_css("border-inline-start-style", "none")
        editor.click()
        expect(editor).to_have_css("border-inline-start-style", "solid")
        expect(menu.locator(f'[data-action="{original_action}"]')).to_have_css("border-inline-start-style", "none")
        print("Forced colors: the selection marker follows the chosen action")
    finally:
        page.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--browser", choices=("chrome", "webkit"), default="chrome")
    browser_name = parser.parse_args().browser
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Handler, directory=ROOT)) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser = pw.webkit.launch() if browser_name == "webkit" else pw.chromium.launch(channel="chrome")
                base = f"http://127.0.0.1:{server.server_port}"
                for viewport in [(390, 844, "zh-Hans"), (768, 800, "de"), (1024, 480, "ar"), (1440, 900, "en")]:
                    check(browser, base, *viewport)
                if browser_name == "chrome":
                    check_forced_colors(browser, base)
                browser.close()
        finally:
            server.shutdown()
