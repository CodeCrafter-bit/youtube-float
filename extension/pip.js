(() => {
  "use strict";
  if (globalThis.__youtubeFloat) return;

  const BUTTON_ID = "youtube-float-button";
  let button;
  let nativeButton;
  let toast;
  let toastTimer;
  let pending = false;
  let framePending = false;
  const trackedVideos = new WeakSet();

  function notifyState() {
    const active = Boolean(document.pictureInPictureElement);
    if (button) {
      const label = active ? "返回" : "置顶";
      if (button.textContent !== label) button.textContent = label;
      const title = active ? "退出桌面置顶，返回网页" : "在桌面置顶播放（画中画）";
      if (button.title !== title) button.title = title;
      button.setAttribute("aria-label", title);
      button.setAttribute("aria-pressed", String(active));
    }
    try {
      chrome.runtime.sendMessage({ type: "youtube-float-state", active }).catch(() => {});
    } catch { /* The tab may outlive an extension reload. */ }
  }

  function showMessage(text) {
    if (!toast) {
      toast = document.createElement("div");
      toast.id = "youtube-float-message";
      toast.setAttribute("role", "status");
      toast.setAttribute("aria-live", "polite");
      Object.assign(toast.style, {
        position: "fixed", bottom: "28px", left: "24px", zIndex: "2147483647",
        maxWidth: "min(420px, calc(100vw - 72px))", padding: "14px 18px",
        borderRadius: "12px", background: "#202124", color: "#fff",
        font: "14px/1.6 system-ui, sans-serif", boxShadow: "0 4px 24px #0005",
        pointerEvents: "none"
      });
      (document.body || document.documentElement).append(toast);
    }
    toast.textContent = text;
    toast.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => { toast.hidden = true; }, 5500);
  }

  function selectVideo() {
    const visible = [...document.querySelectorAll("video")].map((video) => {
      const rect = video.getBoundingClientRect();
      const width = Math.max(0, Math.min(rect.right, innerWidth) - Math.max(rect.left, 0));
      const height = Math.max(0, Math.min(rect.bottom, innerHeight) - Math.max(rect.top, 0));
      const style = getComputedStyle(video);
      const area = style.display !== "none" && style.visibility !== "hidden" ? width * height : 0;
      return { video, area, main: Boolean(video.closest("#movie_player")) };
    }).filter(({ area }) => area > 0);
    visible.sort((a, b) => Number(b.main) - Number(a.main) || b.area - a.area);
    return visible[0]?.video;
  }

  function fail(error) {
    showMessage(error);
    return { active: Boolean(document.pictureInPictureElement), error };
  }

  function nativePlayerLink() {
    const url = new URL(location.href);
    const video = selectVideo();
    if ((!url.searchParams.get("v") && !url.pathname.startsWith("/shorts/")) || !video) return null;
    url.searchParams.delete("start");
    const time = Number.isFinite(video.currentTime) ? Math.max(0, Math.floor(video.currentTime)) : 0;
    url.searchParams.set("t", `${time}s`);
    return { video, href: `youtubefloat://open?url=${encodeURIComponent(url.href)}` };
  }

  function openNative() {
    const link = nativePlayerLink();
    if (!link || link.video.closest(".ad-showing")) {
      return fail("请先打开视频，等广告结束后再点击全屏置顶。");
    }
    const launch = document.createElement("a");
    launch.href = link.href;
    launch.hidden = true;
    launch.addEventListener("click", (event) => event.stopPropagation());
    document.documentElement.append(launch);
    launch.click();
    launch.remove();
    link.video.pause();
    if (document.pictureInPictureElement) void document.exitPictureInPicture().catch(() => {});
    showMessage("请在 Chrome 提示中确认打开 YouTubeFloat。若没有提示，请先打开 YouTubeFloat 软件，再重试。");
    return { nativeRequested: true };
  }

  async function toggle() {
    if (pending) return { active: Boolean(document.pictureInPictureElement) };
    pending = true;
    try {
      if (document.pictureInPictureElement) {
        await document.exitPictureInPicture();
        if (toast) toast.hidden = true;
        clearTimeout(toastTimer);
        return { active: false };
      }
      if (!document.pictureInPictureEnabled) {
        return fail("当前浏览器未开启画中画。请使用支持画中画的 Chrome，并检查浏览器设置。");
      }
      const video = selectVideo();
      if (!video) return fail("没有找到可见的视频。请先打开 YouTube 视频并点击播放。");
      if (video.readyState < 2 || !video.videoWidth) {
        return fail("视频还未加载好，请开始播放后再点击置顶。");
      }
      if (typeof video.requestPictureInPicture !== "function") {
        return fail("当前浏览器不支持视频画中画，请使用新版 Chrome。");
      }
      const disabled = video.hasAttribute("disablepictureinpicture");
      const previousValue = video.getAttribute("disablepictureinpicture");
      const restoreAttribute = () => {
        video.removeEventListener("leavepictureinpicture", restoreAttribute);
        if (disabled && !video.hasAttribute("disablepictureinpicture")) {
          video.setAttribute("disablepictureinpicture", previousValue ?? "");
        }
      };
      if (disabled) {
        // Restoring this attribute while PiP is active immediately closes PiP.
        video.addEventListener("leavepictureinpicture", restoreAttribute, { once: true });
        video.removeAttribute("disablepictureinpicture");
      }
      try {
        // Call immediately inside the click/extension gesture, before awaiting anything.
        await video.requestPictureInPicture();
      } catch (error) {
        restoreAttribute();
        throw error;
      }
      if (toast) toast.hidden = true;
      clearTimeout(toastTimer);
      return { active: true };
    } catch (error) {
      const messages = {
        NotAllowedError: "画中画需要一次点击授权，请再次点击播放器里的置顶按钮。",
        InvalidStateError: "视频暂时不能置顶，请开始播放或等广告结束后重试。",
        SecurityError: "当前页面限制了画中画，请在 YouTube 视频页面中重试。",
        NotSupportedError: "该视频暂不支持画中画，请换一个视频重试。"
      };
      return fail(messages[error.name] || "置顶未成功，请刷新页面、播放视频后重试。");
    } finally {
      pending = false;
      notifyState();
    }
  }

  function syncPlayer() {
    framePending = false;
    for (const video of document.querySelectorAll("video")) {
      if (trackedVideos.has(video)) continue;
      trackedVideos.add(video);
      video.addEventListener("enterpictureinpicture", notifyState);
      video.addEventListener("leavepictureinpicture", notifyState);
    }
    const controls = document.querySelector("#movie_player .ytp-right-controls");
    if (!controls) return;
    if (controls.querySelector(`#${BUTTON_ID}`)) return;
    button?.remove();
    nativeButton?.remove();
    button = document.createElement("button");
    button.id = BUTTON_ID;
    button.type = "button";
    button.className = "ytp-button";
    Object.assign(button.style, {
      width: "52px", height: "100%", color: "#fff", font: "600 13px system-ui, sans-serif",
      verticalAlign: "top", cursor: "pointer", padding: "0 6px"
    });
    button.addEventListener("click", (event) => {
      event.stopPropagation();
      void toggle();
    });
    controls.prepend(button);
    nativeButton = document.createElement("a");
    nativeButton.id = "youtube-float-native-button";
    nativeButton.className = "ytp-button";
    nativeButton.textContent = "全屏置顶";
    nativeButton.title = "在 YouTubeFloat 软件中打开当前视频，支持 macOS 全屏空间置顶";
    nativeButton.setAttribute("aria-label", nativeButton.title);
    nativeButton.href = "youtubefloat://open";
    Object.assign(nativeButton.style, {
      display: "inline-flex", alignItems: "center", justifyContent: "center", width: "76px", height: "100%",
      color: "#fff", font: "600 13px system-ui, sans-serif", verticalAlign: "top", textDecoration: "none"
    });
    nativeButton.addEventListener("click", (event) => {
      event.preventDefault();
      event.stopPropagation();
      openNative();
    });
    controls.insertBefore(nativeButton, button.nextSibling);
    notifyState();
  }

  function scheduleSync() {
    if (framePending) return;
    framePending = true;
    requestAnimationFrame(syncPlayer);
  }

  globalThis.__youtubeFloat = Object.freeze({ toggle, openNative });
  new MutationObserver(scheduleSync).observe(document.documentElement, { childList: true, subtree: true });
  document.addEventListener("yt-navigate-finish", scheduleSync);
  syncPlayer();
})();
