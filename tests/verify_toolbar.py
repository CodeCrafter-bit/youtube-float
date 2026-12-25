import json, shutil, os
from pathlib import Path
from urllib.parse import urlparse, parse_qs
from playwright.sync_api import sync_playwright

root = Path(__file__).resolve().parents[1]
extension = root/'build/toolbar/test-extension'
extension.parent.mkdir(parents=True, exist_ok=True)
shutil.copytree(root/'extension', extension, dirs_exist_ok=True)
manifest = json.loads((extension/'manifest.json').read_text())
# Direct callback invocation does not grant activeTab like a physical toolbar click.
# Test-only host access lets us verify the real callback and executeScript path.
manifest['host_permissions'] = ['https://www.youtube.com/*']
(extension/'manifest.json').write_text(json.dumps(manifest))
browser_path = os.environ.get('PLAYWRIGHT_CHROMIUM_EXECUTABLE')
with sync_playwright() as p:
    ctx = p.chromium.launch_persistent_context(str(root/'build/toolbar/profile'), executable_path=browser_path,
        headless=True, args=[f'--disable-extensions-except={extension}', f'--load-extension={extension}', '--autoplay-policy=no-user-gesture-required'])
    try:
        ctx.route('https://www.youtube.com/**', lambda route: route.fulfill(content_type='text/html', body='<div id="movie_player"><video style="width:640px;height:360px" muted></video><div class="ytp-right-controls" style="height:44px"></div></div>'))
        worker = ctx.service_workers[0] if ctx.service_workers else ctx.wait_for_event('serviceworker')
        page = ctx.new_page()
        page.goto('https://www.youtube.com/watch?v=w5WWmwsCWBs')
        page.wait_for_load_state('networkidle')
        page.evaluate('''async () => {
            const canvas=document.createElement('canvas'); canvas.width=640; canvas.height=360;
            const context=canvas.getContext('2d'); context.fillRect(0,0,640,360);
            const video=document.querySelector('video'); video.srcObject=canvas.captureStream(30); await video.play();
            document.addEventListener('click', event => {
                const link=event.target.closest('a');
                if(link?.href.startsWith('youtubefloat:')) {event.preventDefault(); window.nativeLink=link.href;}
            }, {capture:true});
        }''')
        tab = worker.evaluate("async () => (await chrome.tabs.query({active:true})).at(-1)")
        worker.evaluate('tab => handleToolbar(tab)', tab)
        link = page.evaluate('window.nativeLink')
        parsed = urlparse(link)
        assert parsed.scheme == 'youtubefloat' and parsed.netloc == 'open', link
        youtube = parse_qs(parsed.query)['url'][0]
        assert parse_qs(urlparse(youtube).query)['v'][0] == 'w5WWmwsCWBs'
        assert page.evaluate("document.querySelector('video').paused")
        assert not page.evaluate('!!document.pictureInPictureElement')
        assert worker.evaluate('id => chrome.action.getBadgeText({tabId:id})',tab['id']) == 'APP'
        print('PASS Toolbar callback opens the native handoff, pauses source, skips browser PiP, and shows APP badge')
    finally:
        ctx.close()
