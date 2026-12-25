import json
import os
from pathlib import Path
from playwright.sync_api import sync_playwright, expect

ROOT = Path(__file__).resolve().parents[1]
EXTENSION = ROOT / "extension"
BROWSER = os.environ.get("PLAYWRIGHT_CHROMIUM_EXECUTABLE")
results = []
(ROOT / "build/qa").mkdir(parents=True, exist_ok=True)

HTML = """<!doctype html><html><head><meta charset="UTF-8"><title>YouTube PiP test</title>
<style>body{margin:24px;background:#111;color:white;font:16px system-ui}
#movie_player{width:640px}video{width:640px;height:360px;background:#222}
.ytp-right-controls{height:44px;background:#333}.ytp-button{background:transparent;border:0}
</style></head><body><h1>YouTube 桌面置顶 · 测试播放器</h1>
<div id="movie_player"><video loop muted playsinline></video><div class="ytp-right-controls"></div></div>
<button id="external">Another application</button></body></html>"""

CREATE_VIDEO = """async () => {
  const canvas = document.createElement('canvas'); canvas.width = 640; canvas.height = 360;
  const ctx = canvas.getContext('2d'); let tick = 0;
  const paint = () => { ctx.fillStyle = '#153927'; ctx.fillRect(0,0,640,360);
    ctx.fillStyle = '#fff'; ctx.font = '32px sans-serif'; ctx.fillText('YouTube Float Test', 80,160);
    ctx.font = '22px sans-serif'; ctx.fillText('Frame ' + tick++, 80,210); };
  paint(); const timer = setInterval(paint, 40);
  const stream = canvas.captureStream(25); const chunks = [];
  const recorder = new MediaRecorder(stream, {mimeType:'video/webm;codecs=vp8'});
  const done = new Promise(resolve => recorder.onstop = resolve);
  recorder.ondataavailable = event => chunks.push(event.data);
  recorder.start(); await new Promise(resolve => setTimeout(resolve, 700)); recorder.stop(); await done;
  clearInterval(timer); stream.getTracks().forEach(track => track.stop());
  const video = document.querySelector('video'); video.src = URL.createObjectURL(new Blob(chunks,{type:'video/webm'}));
  await video.play(); return {width:video.videoWidth, ready:video.readyState};
}"""

def passed(name, detail=""):
    results.append({"test": name, "result": "PASS", "detail": detail})
    print(f"PASS {name} {detail}", flush=True)

with sync_playwright() as playwright:
    context = playwright.chromium.launch_persistent_context(
        str(ROOT / "build/qa/chromium-profile"), executable_path=BROWSER,
        headless=True, viewport={"width": 1100, "height": 800},
        args=[f"--disable-extensions-except={EXTENSION}", f"--load-extension={EXTENSION}",
              "--autoplay-policy=no-user-gesture-required"],
    )
    try:
        worker = context.service_workers[0] if context.service_workers else context.wait_for_event("serviceworker")
        extension_id = worker.url.split('/')[2]
        passed("Manifest V3 loads", extension_id)
        context.route("https://www.youtube.com/**", lambda route: route.fulfill(body=HTML, content_type="text/html"))
        page = context.new_page()
        page.goto("https://www.youtube.com/watch?v=w5WWmwsCWBs")
        page.wait_for_load_state("networkidle")
        button = page.locator("#youtube-float-button")
        expect(button).to_have_count(1)
        passed("Player button injected")

        button.click()
        expect(page.locator("#youtube-float-message")).to_contain_text("还未加载")
        passed("Unloaded video gives actionable error")

        info = page.evaluate(CREATE_VIDEO)
        assert info['width'] == 640 and info['ready'] >= 2, info
        button.click()
        page.wait_for_function("!!document.pictureInPictureElement")
        expect(button).to_have_text("返回")
        tab_id = worker.evaluate("async () => (await chrome.tabs.query({active:true})).at(-1).id")
        assert worker.evaluate("id => chrome.action.getBadgeText({tabId:id})", tab_id) == "ON"
        passed("Real native PiP opens and badge synchronizes")
        assert page.evaluate("document.pictureInPictureElement === document.querySelector('video')")
        assert not page.evaluate("document.querySelector('video').paused")
        passed("Original media remains the playing source")
        page.screenshot(path=str(ROOT / "build/qa/player-active.png"))

        button.click()
        page.wait_for_function("!document.pictureInPictureElement")
        expect(button).to_have_text("置顶")
        passed("Second click exits PiP")

        page.evaluate("document.querySelector('video').setAttribute('disablepictureinpicture','true')")
        button.click()
        page.wait_for_function("!!document.pictureInPictureElement")
        assert not page.evaluate("document.querySelector('video').hasAttribute('disablepictureinpicture')")
        page.evaluate("document.exitPictureInPicture()")
        expect(button).to_have_text("置顶")
        assert page.evaluate("document.querySelector('video').getAttribute('disablepictureinpicture')") == "true"
        passed("Page disabled attribute bypassed and restored after exit")
        passed("Native close synchronizes page controls")

        cdp = context.new_cdp_session(page)
        worlds = []
        cdp.on("Runtime.executionContextCreated", lambda event: worlds.append(event['context']))
        cdp.send("Runtime.enable")
        world_id = next(world['id'] for world in worlds if extension_id in world.get('name','') or extension_id in world.get('origin',''))
        for _ in range(2):
            cdp.send("Runtime.evaluate", {"expression": (EXTENSION / 'pip.js').read_text(), "contextId":world_id})
        expect(button).to_have_count(1)
        passed("Repeated injection creates no duplicate controls")

        page.evaluate("""() => {
          document.querySelector('.ytp-right-controls').replaceWith(Object.assign(document.createElement('div'),{className:'ytp-right-controls'}));
          document.dispatchEvent(new Event('yt-navigate-finish'));
        }""")
        expect(button).to_have_count(1)
        button.click()
        page.wait_for_function("!!document.pictureInPictureElement")
        passed("SPA player controls replacement remains usable")
        page.evaluate("document.exitPictureInPicture()")

        native = page.locator("#youtube-float-native-button")
        expect(native).to_have_count(1)
        page.evaluate("""() => {
            document.addEventListener('click', event => {
                const link = event.target.closest('a');
                if (link?.href.startsWith('youtubefloat:')) {
                    event.preventDefault();
                    if (link.href.includes('?url=')) window.__nativeLink = link.href;
                }
            }, {capture:true});
        }""")
        time = page.evaluate("Math.floor(document.querySelector('video').currentTime)")
        native.click()
        from urllib.parse import urlparse, parse_qs
        link = page.evaluate('window.__nativeLink')
        handoff = urlparse(link)
        assert handoff.scheme == 'youtubefloat' and handoff.netloc == 'open'
        video_url = parse_qs(handoff.query)['url'][0]
        params = parse_qs(urlparse(video_url).query)
        assert params['v'][0] == 'w5WWmwsCWBs' and abs(int(params['t'][0][:-1]) - time) <= 1
        assert page.evaluate("document.querySelector('video').paused")
        passed("Native handoff carries video and time, pausing original playback")

        page.evaluate("document.querySelector('video').style.display='none'")
        button.click()
        expect(page.locator("#youtube-float-message")).to_contain_text("没有找到")
        passed("Hidden video is not accidentally selected")
    finally:
        context.close()
        (ROOT / "build/qa/results.json").write_text(json.dumps(results, ensure_ascii=False, indent=2))

print(f"All {len(results)} checks passed.")
