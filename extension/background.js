const DEFAULT_TITLE = "YouTube 桌面置顶 · 点击打开全屏置顶播放器";
const YOUTUBE_HOSTS = new Set(["www.youtube.com", "m.youtube.com", "music.youtube.com"]);

async function setState(tabId, active, error = "", nativeRequested = false) {
  await Promise.all([
    chrome.action.setBadgeText({ tabId, text: error ? "!" : nativeRequested ? "APP" : active ? "ON" : "" }),
    chrome.action.setBadgeBackgroundColor({ tabId, color: error ? "#b42318" : "#087f5b" }),
    chrome.action.setTitle({ tabId, title: error || (nativeRequested ? "已请求打开 YouTubeFloat · 请确认 Chrome 的打开提示" : DEFAULT_TITLE) })
  ]);
}

async function handleToolbar(tab) {
  if (typeof tab.id !== "number") return;
  try {
    const url = new URL(tab.url || "");
    if (url.protocol !== "https:" || !YOUTUBE_HOSTS.has(url.hostname)) {
      await setState(tab.id, false, "请先打开 YouTube 视频页面，再点击置顶图标。");
      return;
    }
    // File injection is idempotent, including on tabs opened before installation.
    await chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ["pip.js"] });
    const platform = await chrome.runtime.getPlatformInfo();
    const [{ result }] = await chrome.scripting.executeScript({
      target: { tabId: tab.id },
      func: (native) => {
        if (!native) return globalThis.__youtubeFloat.toggle();
        if (!globalThis.__youtubeFloat.openNative) return { error: "插件已更新，请刷新当前 YouTube 页面后重试。" };
        return globalThis.__youtubeFloat.openNative();
      },
      args: [platform.os === "mac"]
    });
    await setState(tab.id, Boolean(result?.active), result?.error || "", Boolean(result?.nativeRequested));
  } catch {
    await setState(tab.id, false, "无法操作此页面。请刷新 YouTube，播放视频后再试。");
  }
}
chrome.action.onClicked.addListener(handleToolbar);

chrome.runtime.onMessage.addListener((message, sender) => {
  if (message?.type === "youtube-float-state" && typeof sender.tab?.id === "number") {
    void setState(sender.tab.id, Boolean(message.active)).catch(() => {});
  }
});
