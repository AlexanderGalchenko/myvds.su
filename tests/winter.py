"""Run with PHP CLI, Chromium and Playwright installed. No network or live orders."""
from pathlib import Path
import subprocess, tempfile, shutil
from playwright.sync_api import sync_playwright

root = Path(__file__).resolve().parents[1]
source = (root / "index.php").read_text()
with tempfile.TemporaryDirectory() as tmp, sync_playwright() as pw:
    path = Path(tmp) / 'page.html'
    browser = pw.chromium.launch(executable_path=shutil.which("chromium"), args=['--no-sandbox'])
    for instant, active in [('2026-12-11 00:01',True), ('2027-01-31 23:59:59',True), ('2027-02-01 00:00',False), ('2027-03-01',False)]:
        php = source.replace("('now', $moscow)", "('%s', $moscow)" % instant)
        html = subprocess.check_output(['php'],input=php,text=True)
        path.write_text(html.replace('"/assets/', '"'+(root/'assets').as_uri()+'/'))
        for width in [320,390,768,900,1440]:
            page = browser.new_page(viewport={'width':width,'height':920}, permissions=['clipboard-read','clipboard-write'])
            page.goto(path.as_uri())
            assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
            assert page.locator('.winter-plan').count() == (9 if active else 0)
            assert page.locator('#vds-plans .price strong').all_text_contents()[:10] == (['175 ₽','450 ₽','750 ₽','1 000 ₽','1 500 ₽','2 000 ₽','2 500 ₽','3 500 ₽','5 000 ₽','20 000 ₽'] if active else ['350 ₽','900 ₽','1 500 ₽','2 000 ₽','3 000 ₽','4 000 ₽','5 000 ₽','7 000 ₽','10 000 ₽','20 000 ₽'])
            if active:
                assert page.locator('.winter-art').evaluate('e=>e.naturalWidth')>0
                page.locator('.winter-copy').click()
                assert page.evaluate('navigator.clipboard.readText()')=='2027'
                if instant.startswith('2026') and width in [390,1440]:
                    page.evaluate('window.scrollTo({top:0,behavior:"instant"})')
                    page.screenshot(path='/tmp/winter-%d.png'%width)
            page.locator('#gpu-tab').click()
            assert not page.locator('.winter-offer').is_visible()
            assert page.locator('#gpu-plans .plan-card:visible').count()==3
            page.locator('#vds-tab').click()
            assert page.locator('.winter-offer').is_visible()==active
            page.close()
    browser.close()
print('WINTER_WEB_TEST_OK')
