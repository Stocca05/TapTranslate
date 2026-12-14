import Cocoa
import AVFoundation
import Translation
import NaturalLanguage
import ServiceManagement
import ApplicationServices

// MARK: - Rilevamento tap a 4 dita (MultitouchSupport, API privata)

typealias MTDeviceRef = UnsafeMutableRawPointer
typealias MTCallback = @convention(c) (MTDeviceRef?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Void

private var mtActive = false
private var mtStart = 0.0
private var mtMax: Int32 = 0
private var mtMove: Float = 0
private var mtLastN: Int32 = 0
private var mtRef: (Float, Float) = (0, 0)
var onFourFingerTap: (() -> Void)?

private let mtCallback: MTCallback = { _, data, n, ts, _ in
    if n > 0, let data = data {
        var sx: Float = 0, sy: Float = 0
        for i in 0..<Int(n) {
            let base = data + i * 96   // sizeof(MTTouch)
            sx += base.load(fromByteOffset: 32, as: Float.self)
            sy += base.load(fromByteOffset: 36, as: Float.self)
        }
        sx /= Float(n); sy /= Float(n)
        if !mtActive {
            mtActive = true; mtStart = ts; mtMax = 0; mtMove = 0; mtLastN = n; mtRef = (sx, sy)
        }
        if n != mtLastN { mtLastN = n; mtRef = (sx, sy) }
        else { mtMove = max(mtMove, hypot(sx - mtRef.0, sy - mtRef.1)) }
        mtMax = max(mtMax, n)
    } else if n == 0 && mtActive {
        mtActive = false
        if mtMax == 4 && (ts - mtStart) < 0.4 && mtMove < 0.06 {
            DispatchQueue.main.async { onFourFingerTap?() }
        }
    }
}

func startMultitouch() {
    guard let h = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW),
          let s1 = dlsym(h, "MTDeviceCreateList"),
          let s2 = dlsym(h, "MTRegisterContactFrameCallback"),
          let s3 = dlsym(h, "MTDeviceStart") else { return }
    let createList = unsafeBitCast(s1, to: (@convention(c) () -> Unmanaged<CFArray>).self)
    let register = unsafeBitCast(s2, to: (@convention(c) (MTDeviceRef, MTCallback) -> Void).self)
    let start = unsafeBitCast(s3, to: (@convention(c) (MTDeviceRef, Int32) -> Void).self)
    let list = createList().takeRetainedValue()
    for i in 0..<CFArrayGetCount(list) {
        let d = unsafeBitCast(CFArrayGetValueAtIndex(list, i), to: MTDeviceRef.self)
        register(d, mtCallback); start(d, 0)
    }
}

func dlog(_ m: String) {
    let f = NSHomeDirectory() + "/Library/Logs/TapTranslate.log"
    let line = "\(Date()) \(m)\n"
    if let h = FileHandle(forWritingAtPath: f) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile() }
    else { try? line.write(toFile: f, atomically: true, encoding: .utf8) }
}

// MARK: - Preferenze

let languageCodes = ["en", "it", "fr", "de", "es", "pt", "nl", "pl", "ru", "uk", "tr", "ar", "ja", "ko", "zh-Hans", "zh-Hant"]

func languageName(_ code: String) -> String {
    let it = Locale(identifier: "it")
    return (it.localizedString(forIdentifier: code) ?? code).capitalized
}

enum Prefs {
    static var source: String {
        get { UserDefaults.standard.string(forKey: "source") ?? "auto" }
        set { UserDefaults.standard.set(newValue, forKey: "source") }
    }
    static var target: String {
        get { UserDefaults.standard.string(forKey: "target") ?? "it" }
        set { UserDefaults.standard.set(newValue, forKey: "target") }
    }
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "enabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "enabled") }
    }
}

// MARK: - Lettura della selezione

struct Selection { let text: String; let rect: CGRect? }   // rect in coordinate schermo (origine in alto a sinistra)

func accessibilitySelection() -> Selection? {
    let sys = AXUIElementCreateSystemWide()
    var fv: CFTypeRef?
    guard AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute as CFString, &fv) == .success,
          let fv = fv else { return nil }
    let el = fv as! AXUIElement
    var tv: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, kAXSelectedTextAttribute as CFString, &tv) == .success,
          let s = tv as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    var rect: CGRect?
    var rv: CFTypeRef?
    if AXUIElementCopyAttributeValue(el, kAXSelectedTextRangeAttribute as CFString, &rv) == .success, let rv = rv {
        var b: CFTypeRef?
        if AXUIElementCopyParameterizedAttributeValue(el, kAXBoundsForRangeParameterizedAttribute as CFString, rv, &b) == .success,
           let b = b {
            var r = CGRect.zero
            if AXValueGetValue(b as! AXValue, .cgRect, &r), r.width > 1, r.height > 1 { rect = r }
        }
    }
    return Selection(text: s, rect: rect)
}

func clipboardSelection() async -> Selection? {
    let pb = NSPasteboard.general
    let saved: [[(NSPasteboard.PasteboardType, Data)]] = (pb.pasteboardItems ?? []).map { item in
        item.types.compactMap { t in item.data(forType: t).map { (t, $0) } }
    }
    let before = pb.changeCount
    let src = CGEventSource(stateID: .combinedSessionState)
    let down = CGEvent(keyboardEventSource: src, virtualKey: 8, keyDown: true)
    let up = CGEvent(keyboardEventSource: src, virtualKey: 8, keyDown: false)
    down?.flags = .maskCommand; up?.flags = .maskCommand
    down?.post(tap: .cghidEventTap); up?.post(tap: .cghidEventTap)
    for _ in 0..<15 {
        try? await Task.sleep(nanoseconds: 20_000_000)
        if pb.changeCount != before { break }
    }
    guard pb.changeCount != before, let s = pb.string(forType: .string),
          !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    pb.clearContents()
    for itemTypes in saved {
        let item = NSPasteboardItem()
        for (t, d) in itemTypes { item.setData(d, forType: t) }
        pb.writeObjects([item])
    }
    let m = NSEvent.mouseLocation
    let H = NSScreen.screens[0].frame.height
    return Selection(text: s, rect: CGRect(x: m.x, y: H - m.y, width: 1, height: 1))
}

// MARK: - Popup

@MainActor final class Popup {
    private var panel: NSPanel?
    private var monitors: [Any] = []
    private var timer: Timer?
    private let speech = AVSpeechSynthesizer()
    private var currentText = ""
    private var currentLang = "en"
    private weak var copyButton: NSButton?

    func close(animated: Bool = true) {
        monitors.forEach { NSEvent.removeMonitor($0) }; monitors = []
        timer?.invalidate(); timer = nil
        speech.stopSpeaking(at: .immediate)
        guard let p = panel else { return }
        panel = nil
        if animated {
            NSAnimationContext.runAnimationGroup({ c in
                c.duration = 0.12
                p.animator().alphaValue = 0
            }, completionHandler: { p.orderOut(nil) })
        } else { p.orderOut(nil) }
    }

    private func makeButton(_ symbol: String, _ tip: String, _ action: Selector) -> NSButton {
        let b = NSButton(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
        b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
        b.isBordered = false; b.bezelStyle = .regularSquare
        b.contentTintColor = .secondaryLabelColor
        b.toolTip = tip; b.target = self; b.action = action
        return b
    }

    @objc private func copyText() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(currentText, forType: .string)
        copyButton?.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)
        copyButton?.contentTintColor = .systemGreen
    }

    @objc private func speakText() {
        if speech.isSpeaking { speech.stopSpeaking(at: .immediate); return }
        let u = AVSpeechUtterance(string: currentText)
        u.voice = AVSpeechSynthesisVoice(language: currentLang)
        speech.speak(u)
    }

    /// `lang`: codice della lingua del testo mostrato (abilita i pulsanti copia/ascolta).
    func show(text: String, caption: String, anchor: CGRect?, lang: String? = nil, loading: Bool = false) {
        let wasVisible = panel != nil
        close(animated: false)
        currentText = text
        if let lang { currentLang = lang }
        let H = NSScreen.screens[0].frame.height
        let a = anchor ?? CGRect(x: NSEvent.mouseLocation.x, y: H - NSEvent.mouseLocation.y, width: 1, height: 1)
        let ar = CGRect(x: a.minX, y: H - a.maxY, width: a.width, height: a.height)

        let pad: CGFloat = 14
        let maxW = min(max(ar.width, 300), 520)

        // etichetta lingua (chip)
        let cap = NSTextField(labelWithString: caption)
        cap.font = .systemFont(ofSize: 10, weight: .semibold)
        cap.textColor = .controlAccentColor
        let csize = cap.fittingSize
        let chip = NSView(frame: NSRect(x: 0, y: 0, width: csize.width + 12, height: csize.height + 4))
        chip.wantsLayer = true
        chip.layer?.cornerRadius = chip.frame.height / 2
        chip.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor
        cap.frame.origin = NSPoint(x: 6, y: 2)
        chip.addSubview(cap)

        // testo
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = loading ? .systemFont(ofSize: 14) : .systemFont(ofSize: 17, weight: .medium)
        label.textColor = loading ? .secondaryLabelColor : .labelColor
        label.isSelectable = false
        label.preferredMaxLayoutWidth = maxW
        let lsize = label.sizeThatFits(NSSize(width: maxW, height: .greatestFiniteMagnitude))

        let buttons: [NSButton] = (loading || lang == nil) ? [] :
            [makeButton("doc.on.doc", "Copia", #selector(copyText)),
             makeButton("speaker.wave.2", "Ascolta", #selector(speakText))]
        copyButton = buttons.first
        let btnW = CGFloat(buttons.count) * 24
        let headerH: CGFloat = max(chip.frame.height, buttons.isEmpty ? 0 : 22)
        let contentW = max(lsize.width, chip.frame.width + btnW + 12)
        let w = ceil(contentW) + pad * 2
        let h = ceil(lsize.height) + headerH + 8 + pad * 2

        let root = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        let fx = NSVisualEffectView(frame: root.bounds)
        fx.material = .popover; fx.state = .active; fx.blendingMode = .behindWindow
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 14; fx.layer?.masksToBounds = true
        fx.layer?.borderWidth = 0.5; fx.layer?.borderColor = NSColor.separatorColor.cgColor
        fx.autoresizingMask = [.width, .height]
        root.addSubview(fx)

        label.frame = NSRect(x: pad, y: pad, width: ceil(contentW), height: ceil(lsize.height))
        fx.addSubview(label)
        let hy = pad + ceil(lsize.height) + 8
        chip.frame.origin = NSPoint(x: pad, y: hy + (headerH - chip.frame.height) / 2)
        fx.addSubview(chip)
        var bx = w - pad - btnW
        for b in buttons { b.frame.origin = NSPoint(x: bx, y: hy + (headerH - 22) / 2); fx.addSubview(b); bx += 24 }

        // posizione: sopra la selezione, altrimenti sotto
        let screen = NSScreen.screens.first { $0.frame.intersects(ar) } ?? NSScreen.main ?? NSScreen.screens[0]
        let vf = screen.visibleFrame
        var x = ar.minX
        var y = ar.maxY + 8
        if y + h > vf.maxY { y = ar.minY - h - 8 }
        x = min(max(x, vf.minX + 6), vf.maxX - w - 6)
        y = min(max(y, vf.minY + 6), vf.maxY - h - 6)
        let final = NSRect(x: x, y: y, width: w, height: h)

        let p = NSPanel(contentRect: final, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        p.level = .popUpMenu; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = root
        panel = p
        if wasVisible {
            p.orderFrontRegardless()
        } else {
            p.alphaValue = 0
            p.setFrame(final.offsetBy(dx: 0, dy: -8), display: false)
            p.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { c in
                c.duration = 0.18
                c.timingFunction = CAMediaTimingFunction(name: .easeOut)
                p.animator().alphaValue = 1
                p.animator().setFrame(final, display: true)
            }
        }

        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .keyDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            Task { @MainActor in self?.close() }
        }) { monitors.append(m) }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
    }
}

func voiceCode(_ l: Locale.Language) -> String {
    let m = Locale.Language(identifier: l.maximalIdentifier)
    return "\(m.languageCode?.identifier ?? "en")-\(m.region?.identifier ?? "US")"
}

// MARK: - Traduzione

@MainActor func translateSelection(_ sel: Selection, popup: Popup) async {
    let text = sel.text.trimmingCharacters(in: .whitespacesAndNewlines)
    let target = Locale.Language(identifier: Prefs.target)
    let source: Locale.Language
    if Prefs.source == "auto" {
        let rec = NLLanguageRecognizer()
        rec.processString(text)
        guard let dom = rec.dominantLanguage else {
            popup.show(text: "Lingua non riconosciuta.", caption: "TRADUZIONE", anchor: sel.rect); return
        }
        source = Locale.Language(identifier: dom.rawValue)
    } else {
        source = Locale.Language(identifier: Prefs.source)
    }
    let srcName = languageName(source.minimalIdentifier), dstName = languageName(Prefs.target)
    if source.languageCode == target.languageCode {
        popup.show(text: "Il testo è già in \(dstName).", caption: "TRADUZIONE", anchor: sel.rect); return
    }
    let status = await LanguageAvailability().status(from: source, to: target)
    switch status {
    case .installed: break
    case .supported:
        popup.show(text: "Manca il pacchetto offline \(srcName) → \(dstName).\nScaricalo da Impostazioni di Sistema → Lingua e zona → Lingue di traduzione (o dal menu dell'app).",
                   caption: "TRADUZIONE", anchor: sel.rect)
        return
    default:
        popup.show(text: "Coppia di lingue non supportata: \(srcName) → \(dstName).", caption: "TRADUZIONE", anchor: sel.rect)
        return
    }
    popup.show(text: "Traduzione in corso…", caption: "\(srcName.uppercased()) → \(dstName.uppercased())", anchor: sel.rect, loading: true)
    do {
        let session = TranslationSession(installedSource: source, target: target)
        let r = try await session.translate(text)
        popup.show(text: r.targetText, caption: "\(srcName.uppercased()) → \(dstName.uppercased())", anchor: sel.rect, lang: voiceCode(target))
    } catch {
        popup.show(text: "Errore di traduzione: \(error.localizedDescription)", caption: "TRADUZIONE", anchor: sel.rect)
    }
}

// MARK: - App barra dei menu

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let popup = Popup()
    var busy = false

    func applicationDidFinishLaunching(_ n: Notification) {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        let menu = NSMenu(); menu.delegate = self
        item.menu = menu
        refreshIcon()
        onFourFingerTap = { [weak self] in self?.handleTap() }
        startMultitouch()
        dlog("avviata, trusted=\(AXIsProcessTrusted())")
    }

    func refreshIcon() {
        let img = NSImage(systemSymbolName: "character.bubble", accessibilityDescription: "TapTranslate")
        img?.isTemplate = true
        item.button?.image = img
        item.button?.appearsDisabled = !Prefs.enabled
    }

    func handleTap() {
        dlog("tap rilevato enabled=\(Prefs.enabled) busy=\(busy) trusted=\(AXIsProcessTrusted())")
        guard Prefs.enabled, !busy else { return }
        if !AXIsProcessTrusted() {
            popup.show(text: "Manca il permesso Accessibilità. Aprilo dal menu dell'app e attiva TapTranslate (se è già attivo, toglilo e rimettilo).", caption: "TAPTRANSLATE", anchor: nil)
            rebuildAndPromptAX(); return
        }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            var sel = accessibilitySelection()
            dlog("AX selezione: \(sel?.text ?? "nil") rect=\(String(describing: sel?.rect))")
            if sel == nil { sel = await clipboardSelection(); dlog("clipboard selezione: \(sel?.text ?? "nil")") }
            guard let s = sel else {
                popup.show(text: "Nessuna selezione trovata.", caption: "TAPTRANSLATE", anchor: nil); return
            }
            await translateSelection(s, popup: popup)
        }
    }

    func rebuildAndPromptAX() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    // Menu
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !AXIsProcessTrusted() {
            let w = NSMenuItem(title: "⚠︎ Concedi l'accesso Accessibilità…", action: #selector(openAX), keyEquivalent: "")
            w.target = self; menu.addItem(w); menu.addItem(.separator())
        }
        let en = NSMenuItem(title: "Attivo", action: #selector(toggleEnabled), keyEquivalent: "")
        en.target = self; en.state = Prefs.enabled ? .on : .off
        menu.addItem(en)
        menu.addItem(.separator())

        let srcMenu = NSMenu()
        let auto = NSMenuItem(title: "Rileva automaticamente", action: #selector(setSource(_:)), keyEquivalent: "")
        auto.target = self; auto.representedObject = "auto"; auto.state = Prefs.source == "auto" ? .on : .off
        srcMenu.addItem(auto); srcMenu.addItem(.separator())
        for c in languageCodes {
            let m = NSMenuItem(title: languageName(c), action: #selector(setSource(_:)), keyEquivalent: "")
            m.target = self; m.representedObject = c; m.state = Prefs.source == c ? .on : .off
            srcMenu.addItem(m)
        }
        let srcItem = NSMenuItem(title: "Da: \(Prefs.source == "auto" ? "automatico" : languageName(Prefs.source))", action: nil, keyEquivalent: "")
        srcItem.submenu = srcMenu; menu.addItem(srcItem)

        let dstMenu = NSMenu()
        for c in languageCodes {
            let m = NSMenuItem(title: languageName(c), action: #selector(setTarget(_:)), keyEquivalent: "")
            m.target = self; m.representedObject = c; m.state = Prefs.target == c ? .on : .off
            dstMenu.addItem(m)
        }
        let dstItem = NSMenuItem(title: "A: \(languageName(Prefs.target))", action: nil, keyEquivalent: "")
        dstItem.submenu = dstMenu; menu.addItem(dstItem)

        menu.addItem(.separator())
        let dl = NSMenuItem(title: "Scarica lingue offline…", action: #selector(openLanguages), keyEquivalent: "")
        dl.target = self; menu.addItem(dl)
        let login = NSMenuItem(title: "Avvia al login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self; login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        let q = NSMenuItem(title: "Esci", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(q)
    }

    @objc func toggleEnabled() { Prefs.enabled.toggle(); refreshIcon(); if !Prefs.enabled { popup.close() } }
    @objc func setSource(_ s: NSMenuItem) { Prefs.source = s.representedObject as! String }
    @objc func setTarget(_ s: NSMenuItem) { Prefs.target = s.representedObject as! String }
    @objc func openAX() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    @objc func openLanguages() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension")!)
    }
    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { NSLog("login item: \(error)") }
    }
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
