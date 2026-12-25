import AppKit
import WebKit

final class FloatPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class HoverContent: NSView {
    var hoverChanged: ((Bool) -> Void)?
    private var tracking: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        tracking = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(tracking!)
    }
    override func mouseEntered(with event: NSEvent) { hoverChanged?(true) }
    override func mouseExited(with event: NSEvent) { hoverChanged?(false) }
}

final class WindowOverlay: NSView {
    var toolbar: NSView!
    var controlsVisible = false { didSet { needsDisplay = true } }
    private var edges = Set<NSRectEdge>()
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point) else { return nil }
        edges = []
        if point.x < 6 { edges.insert(.minX) }
        if point.x > bounds.width - 6 { edges.insert(.maxX) }
        if point.y < 6 { edges.insert(.minY) }
        if point.y > bounds.height - 6 { edges.insert(.maxY) }
        if !edges.isEmpty { return self }
        if controlsVisible, let hit = super.hitTest(point), hit is NSControl { return hit }
        if point.y > bounds.height - 36 { return self }
        return nil
    }
    override func draw(_ dirtyRect: NSRect) {
        guard controlsVisible else { return }
        NSColor.white.withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: NSRect(x: bounds.midX - 12, y: bounds.height - 16, width: 24, height: 3), xRadius: 1.5, yRadius: 1.5).fill()
        NSColor.white.withAlphaComponent(0.55).setStroke()
        for offset in [7.0, 11.0] {
            let line = NSBezierPath()
            line.move(to: NSPoint(x: bounds.width - offset, y: 5))
            line.line(to: NSPoint(x: bounds.width - 5, y: offset))
            line.lineWidth = 1.5
            line.stroke()
        }
    }
    override func resetCursorRects() {
        addCursorRect(NSRect(x: 0, y: 6, width: 6, height: max(0, bounds.height - 12)), cursor: .resizeLeftRight)
        addCursorRect(NSRect(x: bounds.width - 6, y: 6, width: 6, height: max(0, bounds.height - 12)), cursor: .resizeLeftRight)
        addCursorRect(NSRect(x: 6, y: 0, width: max(0, bounds.width - 12), height: 6), cursor: .resizeUpDown)
        addCursorRect(NSRect(x: 6, y: bounds.height - 6, width: max(0, bounds.width - 12), height: 6), cursor: .resizeUpDown)
    }
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let resizeEdges = edges
        if resizeEdges.isEmpty { window.performDrag(with: event); return }
        let origin = window.convertPoint(toScreen: event.locationInWindow)
        let initial = window.frame
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { break }
            let current = window.convertPoint(toScreen: next.locationInWindow)
            var frame = initial
            if resizeEdges.contains(.maxX) { frame.size.width = max(window.minSize.width, initial.width + current.x - origin.x) }
            if resizeEdges.contains(.minX) {
                frame.size.width = max(window.minSize.width, initial.width - current.x + origin.x)
                frame.origin.x = initial.maxX - frame.width
            }
            if resizeEdges.contains(.maxY) { frame.size.height = max(window.minSize.height, initial.height + current.y - origin.y) }
            if resizeEdges.contains(.minY) {
                frame.size.height = max(window.minSize.height, initial.height - current.y + origin.y)
                frame.origin.y = initial.maxY - frame.height
            }
            window.setFrame(frame, display: true)
        }
    }
}

func configureFloatingWindow(_ panel: NSPanel) {
    panel.level = .floating
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .canJoinAllApplications]
    panel.isReleasedWhenClosed = false
    panel.standardWindowButton(.zoomButton)?.isHidden = true
}

func youtubeURL(_ text: String) -> URL? {
    guard let input = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
          input.scheme == "https", let host = input.host?.lowercased(),
          ["www.youtube.com", "youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be"].contains(host) else { return nil }
    let id: String?
    if host == "youtu.be" { id = input.path.split(separator: "/").first.map(String.init) }
    else if input.path.hasPrefix("/shorts/") { id = input.path.split(separator: "/").dropFirst().first.map(String.init) }
    else if input.path == "/watch" { id = input.queryItems?.first(where: { $0.name == "v" })?.value }
    else { return nil }
    guard let videoID = id, videoID.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil else { return nil }
    var result = URLComponents(string: "https://www.youtube.com/watch")!
    result.queryItems = [URLQueryItem(name: "v", value: videoID)]
    for item in input.queryItems ?? [] where ["t", "start", "list", "index"].contains(item.name) {
        result.queryItems?.append(item)
    }
    return result.url
}

let playerScript = """
(() => {
  if (!location.pathname.startsWith('/watch')) return;
  function apply() {
    if (document.getElementById('youtube-float-native-style')) return;
    const style = document.createElement('style');
    style.id = 'youtube-float-native-style';
    style.textContent = `
      html, body { margin:0!important; background:#000!important; overflow:hidden!important; }
      #movie_player { position:fixed!important; inset:0!important; width:100vw!important; height:100vh!important; z-index:2000!important; }
      #movie_player video.html5-main-video { width:100vw!important; height:100vh!important; left:0!important; top:0!important; object-fit:contain!important; }
      ytd-masthead, #masthead-container, .ytp-fullscreen-button { display:none!important; }
    `;
    (document.head || document.documentElement).append(style);
  }
  apply();
  document.addEventListener('yt-navigate-finish', apply);
})();
"""

final class Player: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    var panel: FloatPanel!
    var web: WKWebView!
    var address: NSTextField!
    var message: NSTextField!
    var editor: NSView!
    var overlay: WindowOverlay!
    var lastURL: URL?
    var pendingURL: URL?
    var menuItem: NSStatusItem!
    var checkTimer: Timer?
    var checks = 0
    var fixtureWindow: NSWindow!
    var fixtureProcess: Process?
    var mediaTestResult: [String: Any] = [:]
    let args = CommandLine.arguments

    func applicationDidFinishLaunching(_ notification: Notification) {
        if args.contains("--fullscreen-fixture") { startFixture(); return }
        NSApp.setActivationPolicy(.accessory)
        buildMenu()
        buildWindow()
        if args.contains("--self-test") { startWindowTest(); return }
        if args.contains("--live-test") || args.contains("--live-fullscreen-test") {
            web.configuration.userContentController.addUserScript(WKUserScript(source: "document.addEventListener('play', e => { if (e.target instanceof HTMLVideoElement) e.target.muted = true; }, true)", injectionTime: .atDocumentStart, forMainFrameOnly: true))
            openVideo(URL(string: "https://www.youtube.com/watch?v=w5WWmwsCWBs&t=20s")!)
            checkTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in self.checkLive() }
        } else if let pendingURL { openVideo(pendingURL) }
        panel.orderFrontRegardless()
    }

    func buildMenu() {
        let main = NSMenu()
        let edit = NSMenu(title: "编辑")
        for (title, action, key) in [("剪切", #selector(NSText.cut(_:)), "x"), ("复制", #selector(NSText.copy(_:)), "c"),
                                     ("粘贴", #selector(NSText.paste(_:)), "v"), ("全选", #selector(NSText.selectAll(_:)), "a")] {
            edit.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        let item = NSMenuItem(title: "编辑", action: nil, keyEquivalent: "")
        item.submenu = edit
        main.addItem(item)
        NSApp.mainMenu = main
        menuItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menuItem.button?.title = "▣"
        menuItem.button?.toolTip = "YouTube 全屏置顶"
        let menu = NSMenu()
        menu.addItem(withTitle: "显示播放器", action: #selector(showPlayer), keyEquivalent: "") .target = self
        menu.addItem(withTitle: "打开视频链接…", action: #selector(editLink), keyEquivalent: "").target = self
        menu.addItem(withTitle: "退出", action: #selector(quit), keyEquivalent: "q").target = self
        menuItem.menu = menu
    }

    func buildWindow() {
        let frame = NSRect(x: 120, y: 120, width: 480, height: 270)
        panel = FloatPanel(contentRect: frame, styleMask: [.borderless, .closable, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "YouTube 全屏置顶"
        panel.delegate = self
        panel.minSize = NSSize(width: 240, height: 135)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.acceptsMouseMovedEvents = true
        configureFloatingWindow(panel)
        let root = HoverContent(frame: NSRect(origin: .zero, size: frame.size))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.black.cgColor
        root.layer?.cornerRadius = 10
        root.layer?.masksToBounds = true
        panel.contentView = root
        address = NSTextField()
        address.placeholderString = "YouTube 视频链接"
        address.font = .systemFont(ofSize: 12)
        address.target = self
        address.action = #selector(loadAddress)
        let load = NSButton(title: "打开", target: self, action: #selector(loadAddress))
        load.bezelStyle = .rounded
        let paste = NSButton(title: "粘贴", target: self, action: #selector(pasteLink))
        paste.bezelStyle = .rounded
        let bar = NSStackView(views: [address, paste, load])
        bar.spacing = 6
        bar.orientation = .horizontal
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.userContentController.addUserScript(WKUserScript(source: playerScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        web = WKWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = self
        web.uiDelegate = self
        message = NSTextField(labelWithString: "粘贴链接，或在 Chrome 中点击「全屏置顶」。")
        message.font = .systemFont(ofSize: 11)
        message.textColor = .secondaryLabelColor
        let title = NSTextField(labelWithString: "打开视频")
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        let form = NSStackView(views: [title, bar, message])
        form.orientation = .vertical
        form.alignment = .leading
        form.spacing = 12
        editor = NSView()
        editor.wantsLayer = true
        editor.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        editor.layer?.cornerRadius = 12
        editor.addSubview(form)
        form.translatesAutoresizingMaskIntoConstraints = false
        overlay = WindowOverlay()
        let close = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "关闭播放器")!, target: self, action: #selector(closePlayer))
        let link = NSButton(image: NSImage(systemSymbolName: "link", accessibilityDescription: "打开视频链接")!, target: self, action: #selector(editLink))
        for button in [close, link] {
            button.isBordered = false
            button.contentTintColor = .white
            button.translatesAutoresizingMaskIntoConstraints = false
            button.widthAnchor.constraint(equalToConstant: 24).isActive = true
            button.heightAnchor.constraint(equalToConstant: 24).isActive = true
        }
        close.toolTip = "关闭播放器"
        link.toolTip = "打开或粘贴视频链接"
        let toolbar = NSStackView(views: [close, link])
        toolbar.spacing = 8
        toolbar.edgeInsets = NSEdgeInsets(top: 4, left: 6, bottom: 4, right: 6)
        toolbar.wantsLayer = true
        toolbar.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        toolbar.layer?.cornerRadius = 9
        toolbar.alphaValue = 0
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        overlay.toolbar = toolbar
        overlay.addSubview(toolbar)
        overlay.toolTip = "拖动顶部移动窗口，拖动边缘调整大小"
        root.hoverChanged = { [weak self] visible in
            self?.overlay.controlsVisible = visible
            self?.overlay.toolbar.alphaValue = visible ? 1 : 0
        }
        for view in [web!, editor!, overlay!] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        let cardWidth = editor.widthAnchor.constraint(equalToConstant: 400)
        cardWidth.priority = .defaultLow
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: root.topAnchor), web.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: root.trailingAnchor), web.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            overlay.topAnchor.constraint(equalTo: root.topAnchor), overlay.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: root.trailingAnchor), overlay.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            toolbar.topAnchor.constraint(equalTo: overlay.topAnchor, constant: 8), toolbar.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: 8),
            editor.centerXAnchor.constraint(equalTo: root.centerXAnchor), editor.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            editor.leadingAnchor.constraint(greaterThanOrEqualTo: root.leadingAnchor, constant: 12),
            editor.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
            cardWidth,
            form.topAnchor.constraint(equalTo: editor.topAnchor, constant: 16), form.bottomAnchor.constraint(equalTo: editor.bottomAnchor, constant: -16),
            form.leadingAnchor.constraint(equalTo: editor.leadingAnchor, constant: 16), form.trailingAnchor.constraint(equalTo: editor.trailingAnchor, constant: -16),
            bar.widthAnchor.constraint(equalTo: form.widthAnchor)
        ])
    }

    @objc func showPlayer() { panel.makeKeyAndOrderFront(nil) }
    @objc func closePlayer() {
        if windowShouldClose(panel) { panel.close() }
    }
    @objc func editLink() {
        editor.isHidden.toggle()
        if !editor.isHidden {
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(address)
        }
    }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func loadAddress() {
        guard let url = youtubeURL(address.stringValue) else {
            message.stringValue = "请输入有效的 https:// YouTube 视频链接。"
            return
        }
        openVideo(url)
    }
    @objc func pasteLink() {
        address.stringValue = NSPasteboard.general.string(forType: .string) ?? ""
        loadAddress()
    }
    func openVideo(_ url: URL) {
        lastURL = url
        address.stringValue = url.absoluteString
        message.stringValue = "正在加载视频…"
        editor.isHidden = true
        web.load(URLRequest(url: url))
        panel.orderFrontRegardless()
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard url.scheme == "youtubefloat", url.host == "open",
                  let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value,
                  let video = youtubeURL(text) else { continue }
            if web == nil { pendingURL = video } else { openVideo(video) }
        }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        message.stringValue = "粘贴链接，或在 Chrome 中点击「全屏置顶」。"
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        message.stringValue = "加载失败，请检查网络后重新打开。"
        editor.isHidden = false
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url, ["https", "about"].contains(url.scheme ?? "") else { decisionHandler(.cancel); return }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, url.scheme == "https" { NSWorkspace.shared.open(url) }
        return nil
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        web.evaluateJavaScript("document.querySelectorAll('video').forEach(v => v.pause())", completionHandler: nil)
        return true
    }

    // Regression test: a separate process creates a native macOS full-screen space.
    func startFixture() {
        NSApp.setActivationPolicy(.regular)
        fixtureWindow = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 900, height: 600), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        fixtureWindow.title = "Full screen verification"
        fixtureWindow.backgroundColor = .systemBlue
        fixtureWindow.collectionBehavior = [.fullScreenPrimary]
        NotificationCenter.default.addObserver(self, selector: #selector(fixtureEntered), name: NSWindow.didEnterFullScreenNotification, object: fixtureWindow)
        fixtureWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.fixtureWindow.toggleFullScreen(nil) }
    }
    @objc func fixtureEntered() {
        try? "\(fixtureWindow.windowNumber)".write(toFile: args.last!, atomically: true, encoding: .utf8)
    }
    func startWindowTest() {
        checkTimer?.invalidate()
        checks = 0
        panel.orderFrontRegardless()
        panel.contentView?.layoutSubtreeIfNeeded()
        let initial = panel.frame
        let point = NSPoint(x: overlay.bounds.width - 3, y: 3)
        let down = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        let drag = NSEvent.mouseEvent(with: .leftMouseDragged, location: NSPoint(x: point.x + 80, y: point.y - 45), modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        let up = NSEvent.mouseEvent(with: .leftMouseUp, location: point, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0)!
        _ = overlay.hitTest(point)
        NSApp.postEvent(up, atStart: true)
        NSApp.postEvent(drag, atStart: true)
        overlay.mouseDown(with: down)
        mediaTestResult["edgeResizeWorks"] = panel.frame.width > initial.width + 40 && panel.frame.height > initial.height + 20
        panel.setFrame(initial, display: true)
        panel.contentView?.layoutSubtreeIfNeeded()
        mediaTestResult["dragRegionAvailable"] = overlay.hitTest(NSPoint(x: overlay.bounds.midX, y: overlay.bounds.height - 20)) === overlay
        fixtureProcess = Process()
        fixtureProcess!.executableURL = Bundle.main.executableURL
        fixtureProcess!.arguments = ["--fullscreen-fixture", args.last!]
        try! fixtureProcess!.run()
        checkTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
            self.checks += 1
            if self.checks > 50 { self.completeTest(["error": "fullscreen timeout"]); return }
            guard self.checks > 8, let text = try? String(contentsOfFile: self.args.last!), let id = Int(text) else { return }
            let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
            let ids = list.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue }
            let own = ids.firstIndex(of: self.panel.windowNumber)
            let other = ids.firstIndex(of: id)
            var result = self.mediaTestResult
            result["panelVisible"] = own != nil
            result["fullscreenVisible"] = other != nil
            result["onActiveSpace"] = self.panel.isOnActiveSpace
            result["aboveFullscreen"] = own != nil && other != nil && own! < other!
            self.panel.contentView?.layoutSubtreeIfNeeded()
            result["videoFillsWindow"] = self.web.frame == self.panel.contentView!.bounds && self.panel.contentRect(forFrameRect: self.panel.frame).size == self.panel.frame.size
            result["noTitleBar"] = !self.panel.styleMask.contains(.titled)
            result["linkEditorHidden"] = self.editor.isHidden
            self.closePlayer()
            result["closeButtonWorks"] = !self.panel.isVisible
            self.completeTest(result)
        }
    }
    func checkLive() {
        checks += 1
        web.evaluateJavaScript("JSON.stringify({title:document.title, width:document.querySelector('video')?.videoWidth || 0, ready:document.querySelector('video')?.readyState || 0, time:document.querySelector('video')?.currentTime || 0, style:!!document.getElementById('youtube-float-native-style')})") { value, error in
            guard let text = value as? String, let data = text.data(using: .utf8), let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            if (result["width"] as? Int ?? 0) > 0 && (result["ready"] as? Int ?? 0) >= 2 {
                if self.args.contains("--live-fullscreen-test") {
                    self.mediaTestResult = result
                    self.startWindowTest()
                } else { self.completeTest(result) }
            }
            else if self.checks >= 40 { self.completeTest(["error": "live playback did not load", "page": result]) }
        }
    }
    func completeTest(_ result: [String: Any]) {
        checkTimer?.invalidate()
        fixtureProcess?.terminate()
        let data = try! JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
        print(String(data: data, encoding: .utf8)!)
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = Player()
app.delegate = delegate
app.run()
