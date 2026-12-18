// PetirBar — animasi interaktif untuk Touch Bar: Petir, Api, Air, Galaksi, Musik.
// main.swift = app & menu, efek.swift = gerakan, shader.swift = gambar (GPU), mesin.swift = renderer, audio, baterai.
import AppKit
import Metal
import QuartzCore
import ServiceManagement

// MARK: - View Touch Bar

final class LightningView: NSView {
    var scene: Scene { didSet { syncAudio() } }
    let battery = Battery()
    var analyzer: AudioAnalyzer?
    private var timer: Timer?
    private var last = CACurrentMediaTime()
    private var keyCount = LightningView.keysPressed()
    private var fakeKeys = 0
    private let metal = CAMetalLayer()

    static var typingOn: Bool { UserDefaults.standard.object(forKey: "ketikan") as? Bool ?? true }
    static var batteryOn: Bool { UserDefaults.standard.object(forKey: "baterai") as? Bool ?? true }
    static var catOn: Bool { UserDefaults.standard.object(forKey: "kucing") as? Bool ?? true }
    private let cat = Cat()
    private var idleCheck: Float = 0, fakeIdle: Float = 0
    var showCat = LightningView.catOn
    var typing = LightningView.typingOn, showBattery = LightningView.batteryOn

    override init(frame: NSRect) {
        scene = EffectKind.saved.make(size: frame.size)
        super.init(frame: frame)
        metal.device = Renderer.shared.device
        metal.pixelFormat = .bgra8Unorm
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.framebufferOnly = true
        metal.isOpaque = true
        metal.maximumDrawableCount = 2
        metal.contentsScale = 2
        wantsLayer = true
        allowedTouchTypes = [.direct]
    }
    required init?(coder: NSCoder) { fatalError() }
    override func makeBackingLayer() -> CALayer { metal }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 30) }

    // Hanya JUMLAH ketukan dari sistem; huruf yang diketik tidak pernah dibaca
    static func keysPressed() -> UInt32 { CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        (NSApp.delegate as? AppDelegate)?.lightningAttached(window != nil)
        running = window != nil
    }

    // false = berhenti total: tanpa timer, tanpa gambar, tanpa audio
    var running = false {
        didSet {
            guard running != oldValue else { return }
            timer?.invalidate(); timer = nil
            if running {
                last = CACurrentMediaTime(); keyCount = LightningView.keysPressed()
                let tm = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
                tm.tolerance = 0.004
                RunLoop.main.add(tm, forMode: .common)
                timer = tm
            }
            syncAudio()
        }
    }
    private func syncAudio() {
        if running, let m = scene as? MusikScene {
            if analyzer == nil { analyzer = AudioAnalyzer(); analyzer?.start() }
            m.analyzer = analyzer
        } else { analyzer?.stop(); analyzer = nil; (scene as? MusikScene)?.analyzer = nil }
    }

    private func tick() {
        let size = bounds.size
        guard size.width > 60, size.height > 10 else { return }
        let now = CACurrentMediaTime(), dt = Float(min(now - last, 0.1)); last = now
        let px = CGSize(width: size.width * 2, height: size.height * 2)
        if metal.drawableSize != px { metal.drawableSize = px }
        scene.w = Float(size.width); scene.h = Float(size.height)

        var keys = fakeKeys; fakeKeys = 0
        if typing { let c = LightningView.keysPressed(); keys += Int(min(c &- keyCount, 10)); keyCount = c }

        let ease = 1 - exp(-dt * 2), low = max(0, min(1, (0.20 - battery.level) / 0.15))
        let dim = showBattery && !battery.charging ? 1 - low * (0.5 + 0.08 * sin(scene.time * 1.5)) : 1
        scene.level = battery.level
        scene.charge += ((showBattery && battery.charging ? 1 : 0) - scene.charge) * ease
        scene.dim += (dim - scene.dim) * ease

        if showCat {
            idleCheck -= dt; fakeIdle -= dt
            if idleCheck <= 0 {                              // lama tidak menyentuh Mac → kucing tidur
                idleCheck = 1
                cat.idle = Float(CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!))
            }
            if fakeIdle > 0 { cat.idle = 60 }
            cat.tired = showBattery && !battery.charging && battery.level < 0.2
            cat.lively = showBattery && battery.charging
        }
        scene.cat = showCat ? cat : nil
        scene.update(dt, keys: keys)
        autoreleasepool {
            guard let d = metal.nextDrawable() else { return }
            Renderer.shared.draw(scene, to: d.texture, present: d)
        }
    }

    // MARK: Sentuhan
    func press(_ id: NSObjectProtocol?, _ p: CGPoint) {
        let f = Finger(id: id, x: Float(p.x), y: Float(p.y))
        scene.fingers.append(f); scene.fingerDown(f)
    }
    func release(_ id: NSObjectProtocol) { for i in scene.fingers.indices where scene.fingers[i].id?.isEqual(id) == true { scene.fingers[i].down = false } }
    override func touchesBegan(with event: NSEvent) { for t in event.touches(matching: .began, in: self) { press(t.identity, t.location(in: self)) } }
    override func touchesMoved(with event: NSEvent) { for t in event.touches(matching: .moved, in: self) { move(t.identity, t.location(in: self)) } }
    override func touchesEnded(with event: NSEvent) { for t in event.touches(matching: .ended, in: self) { release(t.identity) } }
    override func touchesCancelled(with event: NSEvent) { for i in scene.fingers.indices { scene.fingers[i].down = false } }
    func move(_ id: NSObjectProtocol, _ p: CGPoint) {
        for i in scene.fingers.indices where scene.fingers[i].down && scene.fingers[i].id?.isEqual(id) == true {
            let dx = Float(p.x) - scene.fingers[i].x
            scene.fingers[i].vx = scene.fingers[i].vx * 0.6 + dx * 30 * 0.4
            scene.fingers[i].x = Float(p.x); scene.fingers[i].y = Float(p.y)
        }
    }

    // Untuk tes dari Terminal: "ketik" atau "sentuh"
    func simulate(_ what: String) {
        if what == "ketik" { fakeKeys += 3 }
        if what == "tidur" { fakeIdle = 9; idleCheck = 0 }
        if what == "sentuh" || what == "elus" {
            let pet = what == "elus"
            let id = NSNumber(value: Int.random(in: 0...Int.max)); var x = pet ? CGFloat(cat.x) : bounds.width * 0.3, n = 0
            press(id, CGPoint(x: x, y: 15))
            Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] t in
                n += 1; if n > 30, !pet { x += 3 }
                self?.move(id, CGPoint(x: x, y: 15))
                if n > 90 { self?.release(id); t.invalidate() }
            }
        }
    }
}

// MARK: - Private API Touch Bar (DFRFoundation)

enum DFR {
    static let handle = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_NOW)

    static func setControlStripPresence(_ id: NSTouchBarItem.Identifier, _ on: Bool) {
        typealias F = @convention(c) (CFString, Bool) -> Void
        guard let s = dlsym(handle, "DFRElementSetControlStripPresenceForIdentifier") else { return }
        unsafeBitCast(s, to: F.self)(id.rawValue as CFString, on)
    }
    static func showsCloseBox(_ on: Bool) {
        typealias F = @convention(c) (Bool) -> Void
        guard let s = dlsym(handle, "DFRSystemModalShowsCloseBoxWhenFrontMost") else { return }
        unsafeBitCast(s, to: F.self)(on)
    }

    static func classImp(_ cls: AnyClass, _ sel: String) -> (Selector, IMP)? {
        let s = NSSelectorFromString(sel)
        guard let m = class_getClassMethod(cls, s) else { return nil }
        return (s, method_getImplementation(m))
    }

    static func present(_ bar: NSTouchBar, tray: NSTouchBarItem.Identifier) {
        if let (s, imp) = classImp(NSTouchBar.self, "presentSystemModalTouchBar:placement:systemTrayItemIdentifier:") {
            typealias F = @convention(c) (AnyClass, Selector, NSTouchBar, Int64, NSString) -> Void
            unsafeBitCast(imp, to: F.self)(NSTouchBar.self, s, bar, 0, tray.rawValue as NSString)
        } else if let (s, imp) = classImp(NSTouchBar.self, "presentSystemModalTouchBar:systemTrayItemIdentifier:") {
            typealias F = @convention(c) (AnyClass, Selector, NSTouchBar, NSString) -> Void
            unsafeBitCast(imp, to: F.self)(NSTouchBar.self, s, bar, tray.rawValue as NSString)
        }
    }
    static func minimize(_ bar: NSTouchBar) {
        guard let (s, imp) = classImp(NSTouchBar.self, "minimizeSystemModalTouchBar:") else { return }
        typealias F = @convention(c) (AnyClass, Selector, NSTouchBar) -> Void
        unsafeBitCast(imp, to: F.self)(NSTouchBar.self, s, bar)
    }
    static func dismiss(_ bar: NSTouchBar) {
        guard let (s, imp) = classImp(NSTouchBar.self, "dismissSystemModalTouchBar:") else { return }
        typealias F = @convention(c) (AnyClass, Selector, NSTouchBar) -> Void
        unsafeBitCast(imp, to: F.self)(NSTouchBar.self, s, bar)
    }
    static func addTrayItem(_ item: NSTouchBarItem) {
        guard let (s, imp) = classImp(NSTouchBarItem.self, "addSystemTrayItem:") else { return }
        typealias F = @convention(c) (AnyClass, Selector, NSTouchBarItem) -> Void
        unsafeBitCast(imp, to: F.self)(NSTouchBarItem.self, s, item)
    }
}

// MARK: - App

extension NSTouchBarItem.Identifier {
    static let tray      = NSTouchBarItem.Identifier("com.petirbar.tray")
    static let esc       = NSTouchBarItem.Identifier("com.petirbar.esc")
    static let lightning = NSTouchBarItem.Identifier("com.petirbar.lightning")
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSTouchBarDelegate {
    let bar = NSTouchBar()
    static var lightningWidth: CGFloat = {
        let v = UserDefaults.standard.double(forKey: "lebar")
        return v > 0 ? CGFloat(v) : 548
    }()
    weak var lightningView: LightningView?
    var widthConstraint: NSLayoutConstraint?
    var visible = true
    var trayItem: NSTouchBarItem?
    var trayButton: NSButton?
    var effectItems: [NSMenuItem] = []
    var signalSources: [DispatchSourceSignal] = []
    var status: NSStatusItem!
    var toggleItem: NSMenuItem!
    var loginItem: NSMenuItem!

    func applicationDidFinishLaunching(_ n: Notification) {
        bar.delegate = self
        bar.defaultItemIdentifiers = [.esc, .lightning]

        // Tombol petir di Control Strip (sebelah 4 tombol) untuk tampil/sembunyi
        let tray = NSCustomTouchBarItem(identifier: .tray)
        let b = NSButton(image: EffectKind.saved.icon()!, target: self, action: #selector(toggle))
        b.bezelColor = EffectKind.saved.buttonColor
        tray.view = b
        trayButton = b
        trayItem = tray
        DFR.addTrayItem(tray)
        DFR.setControlStripPresence(.tray, true)
        DFR.showsCloseBox(false)

        setupMenuBar()
        show()

        // Kontrol dari Terminal: kill -USR1 = sama seperti ✕, kill -USR2 = sama seperti tap ⚡
        signal(SIGUSR1, SIG_IGN); signal(SIGUSR2, SIG_IGN)
        let s1 = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        s1.setEventHandler { [weak self] in if let self { DFR.minimize(self.bar) } }
        let s2 = DispatchSource.makeSignalSource(signal: SIGUSR2, queue: .main)
        s2.setEventHandler { [weak self] in self?.toggle() }
        s1.resume(); s2.resume(); signalSources = [s1, s2]

        // Dari Terminal: PetirBar --efek api
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.petirbar.efek"), object: nil, queue: .main) { [weak self] n in
            let cmd = n.object as? String ?? ""
            if let k = EffectKind(rawValue: cmd) { self?.setEffect(k) } else { self?.lightningView?.simulate(cmd) }
        }

        let wn = NSWorkspace.shared.notificationCenter
        wn.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.lightningView?.running = false }
        wn.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.lightningView?.running = self?.visible ?? false
        }

        // Saat pindah app, Touch Bar app lain bisa menimpa; tampilkan lagi kalau masih ON
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.visible else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.show() }
        }
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier id: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        switch id {
        case .esc:
            let item = NSCustomTouchBarItem(identifier: id)
            let b = NSButton(title: "esc", target: self, action: #selector(sendEsc))
            b.bezelColor = NSColor(white: 0.22, alpha: 1)
            b.widthAnchor.constraint(equalToConstant: 64).isActive = true
            item.view = b
            return item
        case .lightning:
            let item = NSCustomTouchBarItem(identifier: id)
            let v = LightningView(frame: NSRect(x: 0, y: 0, width: 600, height: 30))
            v.translatesAutoresizingMaskIntoConstraints = false
            let wc = v.widthAnchor.constraint(equalToConstant: AppDelegate.lightningWidth)
            wc.isActive = true
            lightningView = v; widthConstraint = wc
            v.heightAnchor.constraint(equalToConstant: 30).isActive = true
            item.view = v
            return item
        default: return nil
        }
    }

    @objc func sendEsc() {
        if !AXIsProcessTrusted() {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
            return
        }
        let src = CGEventSource(stateID: .hidSystemState)
        CGEvent(keyboardEventSource: src, virtualKey: 53, keyDown: true)?.post(tap: .cghidEventTap)
        CGEvent(keyboardEventSource: src, virtualKey: 53, keyDown: false)?.post(tap: .cghidEventTap)
    }

    func show() {
        visible = true
        DFR.showsCloseBox(false)
        DFR.present(bar, tray: .tray)
        DFR.showsCloseBox(false)
        DFR.setControlStripPresence(.tray, true)
        toggleItem?.title = "Sembunyikan Animasi"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { DFR.showsCloseBox(false) }
        // Pengaman: kalau belum tampil, coba sekali lagi
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in
            if visible, lightningView?.window == nil { DFR.present(bar, tray: .tray) }
        }
    }
    func hide() { visible = false; DFR.minimize(bar); toggleItem?.title = "Tampilkan Animasi" }
    @objc func toggle() { visible ? hide() : show() }

    // Dipanggil saat view petir masuk/keluar Touch Bar, termasuk saat tombol ✕ ditekan
    func lightningAttached(_ on: Bool) {
        visible = on
        toggleItem?.title = on ? "Sembunyikan Animasi" : "Tampilkan Animasi"
        if !on {
            lightningView?.scene.particles = []; lightningView?.scene.streaks = []; lightningView?.scene.fingers = []
            // Lepas bar PetirBar sepenuhnya supaya Touch Bar app (saran kata, dll) kembali normal
            // (ditunda: jangan dipanggil di tengah proses minimize sistem)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
                guard !visible else { return }
                DFR.dismiss(bar)
                if let t = trayItem { DFR.addTrayItem(t) }
                DFR.setControlStripPresence(.tray, true)
            }
        }
    }

    func setupMenuBar() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = EffectKind.saved.icon()
        let m = NSMenu()
        m.addItem(.sectionHeader(title: "Pilih Efek"))
        for kind in EffectKind.allCases {
            let i = m.addItem(withTitle: kind.title, action: #selector(pickEffect(_:)), keyEquivalent: "")
            i.image = kind.icon()
            i.representedObject = kind.rawValue
            i.state = kind == EffectKind.saved ? .on : .off
            effectItems.append(i)
        }
        m.addItem(.separator())
        for (title, key, on) in [("Kucing", "kucing", LightningView.catOn), ("Reaktif ke Ketikan", "ketikan", LightningView.typingOn), ("Indikator Baterai", "baterai", LightningView.batteryOn)] {
            let i = m.addItem(withTitle: title, action: #selector(toggleOption(_:)), keyEquivalent: "")
            i.representedObject = key; i.state = on ? .on : .off
        }
        m.addItem(.separator())
        toggleItem = m.addItem(withTitle: "Sembunyikan Animasi", action: #selector(toggle), keyEquivalent: "")
        loginItem = m.addItem(withTitle: "Jalan Otomatis Saat Login", action: #selector(toggleLogin), keyEquivalent: "")
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        m.addItem(.separator())
        m.addItem(withTitle: "Keluar PetirBar", action: #selector(quit), keyEquivalent: "q")
        for i in m.items { i.target = self }
        status.menu = m
    }

    @objc func toggleOption(_ i: NSMenuItem) {
        guard let key = i.representedObject as? String else { return }
        i.state = i.state == .on ? .off : .on
        UserDefaults.standard.set(i.state == .on, forKey: key)
        lightningView?.typing = LightningView.typingOn
        lightningView?.showBattery = LightningView.batteryOn
        lightningView?.showCat = LightningView.catOn
    }

    @objc func pickEffect(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let k = EffectKind(rawValue: raw) { setEffect(k) }
    }

    // Ganti efek langsung, simpan pilihannya, dan tampilkan kalau sedang disembunyikan
    func setEffect(_ kind: EffectKind) {
        EffectKind.saved = kind
        if let v = lightningView { v.scene = kind.make(size: v.bounds.size) }
        for i in effectItems { i.state = (i.representedObject as? String) == kind.rawValue ? .on : .off }
        status.button?.image = kind.icon()
        trayButton?.image = kind.icon()
        trayButton?.bezelColor = kind.buttonColor
        if !visible { show() }
    }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { NSLog("PetirBar login item: \(error)") }
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc func quit() {
        DFR.setControlStripPresence(.tray, false)
        DFR.minimize(bar)
        NSApp.terminate(nil)
    }
}

// MARK: - Render preview ke PNG: --render file.png <efek> [cas|lemah]
func renderPreview(to path: String, kind: EffectKind, mode: String?) {
    let W = 1096, H = 60, frames = 7, gap = 8
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
    let tex = Renderer.shared.device.makeTexture(descriptor: d)!
    let tall = frames * (H + gap)
    var px = [UInt32](repeating: 0xFF60_6060, count: W * tall)
    let s = kind.make(size: CGSize(width: W / 2, height: H / 2))
    if mode == "cas" { s.charge = 1; s.level = 0.6 }
    if mode == "lemah" { s.dim = 0.5; s.level = 0.06 }
    let an = AudioAnalyzer(); (s as? MusikScene)?.analyzer = an
    var ph: Float = 0
    func run(_ n: Int, keys: Int = 0) {
        for i in 0..<n {
            if kind == .musik {     // lagu tiruan: kick + akor + desis
                let a = (0..<1600).map { _ -> Float in
                    ph += 1 / 48000
                    let k = exp(-(ph * 2).truncatingRemainder(dividingBy: 1) * 7)
                    return 0.5 * k * sin(ph * 6.283 * 62) + 0.1 * sin(ph * 6.283 * 440) + 0.07 * sin(ph * 6.283 * 1320) + 0.05 * sin(ph * 6.283 * 3100) + 0.02 * k * rf(-1, 1)
                }
                an.feed(a, count: a.count, stride: 1)
            }
            s.update(1 / 30, keys: i % 4 == 0 ? keys : 0)
        }
    }
    run(40)
    for f in 0..<frames {                       // 0-1 tenang, 2-3 mengetik, 4-5 disentuh, 6 dilepas
        if f == 4 { let t = Finger(id: nil, x: 200, y: 15); s.fingers.append(t); s.fingerDown(t) }
        if f == 6 { for i in s.fingers.indices { s.fingers[i].down = false } }
        run(f == 4 ? 6 : 14, keys: f == 2 || f == 3 ? 1 : 0)
        Renderer.shared.draw(s, to: tex, wait: true)
        px.withUnsafeMutableBytes {
            tex.getBytes($0.baseAddress! + f * (H + gap) * W * 4, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
        }
    }
    let img = CGImage(width: W, height: tall, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                      provider: CGDataProvider(data: px.withUnsafeBytes { Data($0) } as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    try! NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

// Lembar contoh semua pose kucing: --render-kucing file.png
func renderCatSheet(to path: String) {
    let shots: [(EffectKind, Cat.State, Int)] = [
        (.api, .sit, 40), (.petir, .walk, 30), (.petir, .run, 22), (.api, .crouch, 10), (.petir, .leap, 8), (.petir, .play, 25),
        (.petir, .type, 40), (.api, .type, 60), (.api, .pet, 50), (.petir, .scared, 12), (.api, .sleep, 90), (.petir, .yawn, 24),
        (.petir, .groom, 30), (.air, .sit, 60), (.air, .pet, 60), (.galaksi, .stand, 60), (.galaksi, .play, 34), (.musik, .sit, 60)]
    let cw = 240, ch = 60, z = 3, cols = 2, rows = (shots.count + 1) / 2, W = 1096
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: ch, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
    let tex = Renderer.shared.device.makeTexture(descriptor: d)!
    let w = cols * cw * z + 12, h = rows * (ch * z + 12)
    var out = [UInt32](repeating: 0xFF60_6060, count: w * h), cell = [UInt32](repeating: 0, count: cw * ch)
    for (n, s) in shots.enumerated() {
        let scene = s.0.make(size: CGSize(width: 548, height: 30)), cat = Cat()
        scene.cat = cat; scene.catScripted = true; cat.force(.sit)
        for _ in 0..<50 { scene.update(1 / 30, keys: 0) }
        cat.force(s.1)
        for i in 0..<s.2 {
            if s.0 == .musik { scene.beat = i % 15 < 4 ? 0.5 : 0.1 }
            scene.update(1 / 30, keys: s.1 == .type && i % (s.0 == .api ? 1 : 5) == 0 ? 1 : 0)
        }
        Renderer.shared.draw(scene, to: tex, wait: true)
        let x0 = max(0, min(W - cw, Int(cat.x * 2) - cw / 2))
        cell.withUnsafeMutableBytes { tex.getBytes($0.baseAddress!, bytesPerRow: cw * 4, from: MTLRegionMake2D(x0, 0, cw, ch), mipmapLevel: 0) }
        let ox = (n % cols) * (cw * z + 12), oy = (n / cols) * (ch * z + 12)
        for y in 0..<ch * z { for x in 0..<cw * z { out[(oy + y) * w + ox + x] = cell[(y / z) * cw + x / z] } }
    }
    let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                      provider: CGDataProvider(data: out.withUnsafeBytes { Data($0) } as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    try! NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--render-kucing"), i + 1 < args.count { renderCatSheet(to: args[i + 1]); exit(0) }
if let i = args.firstIndex(of: "--render"), i + 2 < args.count {
    renderPreview(to: args[i + 1], kind: EffectKind(rawValue: args[i + 2])!, mode: i + 3 < args.count ? args[i + 3] : nil)
    exit(0)
}
if args.contains("--info") {
    let b = Battery()
    print("ketukan terhitung: \(LightningView.keysPressed()), baterai: \(Int(b.level * 100))%, dicas: \(b.charging)")
    exit(0)
}
if let i = args.firstIndex(of: "--efek"), i + 1 < args.count {
    DistributedNotificationCenter.default().postNotificationName(
        Notification.Name("com.petirbar.efek"), object: args[i + 1], userInfo: nil, deliverImmediately: true)
    exit(0)
}

// Atur jalan otomatis dari Terminal: --login-on / --login-status
if args.contains("--login-on") || args.contains("--login-status") {
    if args.contains("--login-on") {
        do { try SMAppService.mainApp.register() } catch { print("gagal: \(error)") }
    }
    let names = [0: "belum terdaftar", 1: "aktif", 2: "perlu persetujuan di System Settings", 3: "tidak ditemukan"]
    print("login item: \(names[SMAppService.mainApp.status.rawValue] ?? "?")")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
