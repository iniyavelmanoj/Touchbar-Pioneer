// DeckBar — 2000s car-stereo LCD for the Touch Bar.
// Amber dot-matrix text, ice-blue spectrum analyzer, glossy glass overlay.
// Shows Music/Spotify now playing + CPU and network activity.
import Cocoa
import Darwin

// Width of the LCD in points (Touch Bar is ~1085; the system control strip covers the right side).
var BAR_W: CGFloat = {
    if let i = CommandLine.arguments.firstIndex(of: "--width"), i + 1 < CommandLine.arguments.count, let v = Double(CommandLine.arguments[i + 1]) { return CGFloat(v) }
    return 985
}()

// Left margin (points) to keep the bezel clear of the screen edge clip.
var LEFT_PAD: CGFloat = {
    if let i = CommandLine.arguments.firstIndex(of: "--pad"), i + 1 < CommandLine.arguments.count, let v = Double(CommandLine.arguments[i + 1]) { return CGFloat(v) }
    return 50
}()

var RIGHT_PAD: CGFloat = {
    if let i = CommandLine.arguments.firstIndex(of: "--rpad"), i + 1 < CommandLine.arguments.count, let v = Double(CommandLine.arguments[i + 1]) { return CGFloat(v) }
    return 20
}()

// MARK: - System stats
final class Stats {
    var cpu: Double = 0
    var down: Double = 0, up: Double = 0   // bytes/sec
    private var lastTicks: [UInt32] = []
    private var lastNet: (UInt64, UInt64) = (0, 0)
    private var lastT = Date()

    func sample() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        if kr == KERN_SUCCESS {
            let t = [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3]
            if lastTicks.count == 4 {
                let d = zip(t, lastTicks).map { Double($0 &- $1) }
                let total = d.reduce(0, +)
                if total > 0 { cpu = (d[0] + d[1] + d[3]) / total * 100 }
            }
            lastTicks = t
        }
        var ib: UInt64 = 0, ob: UInt64 = 0
        var ifa: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifa) == 0 {
            var p = ifa
            while let a = p {
                if a.pointee.ifa_addr.pointee.sa_family == UInt8(AF_LINK), let d = a.pointee.ifa_data {
                    let name = String(cString: a.pointee.ifa_name)
                    if name.hasPrefix("en") {
                        let nd = d.assumingMemoryBound(to: if_data.self).pointee
                        ib += UInt64(nd.ifi_ibytes); ob += UInt64(nd.ifi_obytes)
                    }
                }
                p = a.pointee.ifa_next
            }
            freeifaddrs(ifa)
        }
        let now = Date(), dt = now.timeIntervalSince(lastT)
        if lastNet.0 > 0, dt > 0 {
            down = Double(ib &- lastNet.0) / dt; up = Double(ob &- lastNet.1) / dt
        }
        lastNet = (ib, ob); lastT = now
    }
}

func rate(_ b: Double) -> String {
    if b >= 1_048_576 { return String(format: "%.1fM", b / 1_048_576) }
    return String(format: "%.0fK", b / 1024)
}

// MARK: - The LCD view
final class LCDView: NSView {
    let stats = Stats(), np = NowPlaying()
    var bars = [Double](repeating: 0, count: 22)
    var peaks = [Double](repeating: 0, count: 22)
    var phase = 0.0
    var scroll = 0
    var tick = 0
    var onQuit: (() -> Void)?
    var preview = false

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: BAR_W, height: 30) }

    func start() {
        stats.sample(); np.poll()
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in self?.step() }
    }

    func step() {
        tick += 1
        if tick % 20 == 0 { stats.sample() }
        if tick % 40 == 0 { np.poll() }
        if tick % 3 == 0 { scroll += 1 }
        phase += 0.25
        let energy = np.playing ? 1.0 : 0.0
        let beat = pow(max(0, sin(phase * 0.9)), 6)     // fake kick
        for i in 0..<bars.count {
            let f = Double(i) / Double(bars.count)
            let target = energy * (0.18 + 0.5 * abs(sin(phase * (0.7 + f * 2.3) + Double(i) * 1.7)) * (1 - f * 0.45) + 0.35 * beat * (1 - f))
                       + (1 - energy) * 0.04 * (stats.cpu / 100)
            bars[i] = target > bars[i] ? target : bars[i] * 0.82
            peaks[i] = max(bars[i], peaks[i] - 0.012)
        }
        needsDisplay = true
    }

    // Tap the right-hand ✕ to quit.
    override func mouseDown(with e: NSEvent) {
        if convert(e.locationInWindow, from: nil).x > bounds.width - RIGHT_PAD - 30 { onQuit?() }
    }

    override func draw(_ dirty: NSRect) {
        let ctx = NSGraphicsContext.current!.cgContext
        let pad = LEFT_PAD
        let W = bounds.width - pad - RIGHT_PAD, H = bounds.height
        let y0: CGFloat = 1.5
        let knob: CGFloat = 26
        ctx.saveGState()
        ctx.translateBy(x: pad, y: 0)

        // bezel body
        let body = NSBezierPath(roundedRect: CGRect(x: 0.5, y: 0.5, width: W - 1, height: H - 1), xRadius: 6, yRadius: 6)
        NSColor(calibratedRed: 0.03, green: 0.03, blue: 0.045, alpha: 1).setFill(); body.fill()
        ctx.saveGState(); body.addClip()

        // LCD window: black-teal glass
        let lcd = CGRect(x: knob + 2, y: 1.5, width: W - 2 * knob - 4, height: H - 3)
        let lcdPath = NSBezierPath(roundedRect: lcd, xRadius: 3, yRadius: 3)
        NSColor(calibratedRed: 0.0, green: 0.035, blue: 0.055, alpha: 1).setFill(); lcdPath.fill()

        // glowing blue volume-knob rings at both ends
        for (kx, dir) in [(CGFloat(0), CGFloat(1)), (W, CGFloat(-1))] {
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                NSColor(calibratedRed: 0.10, green: 0.45, blue: 1.0, alpha: 0.95).cgColor,
                NSColor(calibratedRed: 0.03, green: 0.12, blue: 0.45, alpha: 0.6).cgColor,
                NSColor(calibratedRed: 0, green: 0, blue: 0.05, alpha: 0).cgColor] as CFArray, locations: [0, 0.5, 1])!
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: kx, y: H / 2), startRadius: 4, endCenter: CGPoint(x: kx, y: H / 2), endRadius: knob + 6, options: [])
            // chrome edge
            ctx.setFillColor(NSColor(white: 0.75, alpha: 0.9).cgColor)
            ctx.fill(CGRect(x: kx + dir * (knob - 3) - (dir < 0 ? 0 : 0), y: 3, width: 1.2, height: H - 6))
        }

        ctx.saveGState(); ctx.clip(to: lcd)

        // --- tag + time ---
        var x: CGFloat = lcd.minX + 8
        let state = np.playing ? "PLAY" : (np.paused ? "PAUSE" : "STOP")
        let tag = np.source == "SPOTIFY" ? "SP" : "CD"
        drawGhost(cols: cols(2), at: CGPoint(x: x, y: y0), ctx: ctx)
        drawDots(bitmap(tag), at: CGPoint(x: x, y: y0), color: hot, ctx: ctx)
        x += CGFloat(cols(2)) * cell + 12
        let pos = Int(np.position)
        let tm = String(format: "%02d:%02d", pos / 60, pos % 60)
        drawGhost(cols: cols(5), at: CGPoint(x: x, y: y0), ctx: ctx)
        drawDots(bitmap(np.playing || np.paused ? tm : "--:--"), at: CGPoint(x: x, y: y0), color: amber, ctx: ctx)
        x += CGFloat(cols(5)) * cell + 14

        // --- spectrum (right side, like the stacked-line EQ on the real unit) + rotating CPU/NET readout ---
        let segs = 10, bw: CGFloat = 5, gap: CGFloat = 1.6, sh: CGFloat = 1.5, sg: CGFloat = 1.35
        let nb = 14
        let specW = CGFloat(nb) * (bw + gap)
        let infoCols = cols(5)
        let rightEdge = lcd.maxX - 8
        let infoX = rightEdge - CGFloat(infoCols) * cell
        let specX = infoX - 12 - specW

        // --- marquee title fills the middle ---
        let fx = x
        let fieldCols = max(10, Int((specX - 14 - fx) / cell))
        drawGhost(cols: fieldCols, at: CGPoint(x: fx, y: y0), ctx: ctx)
        let text: String
        if !np.error.isEmpty { text = np.error }
        else if np.title.isEmpty { text = "NO DISC ~ PLAY SOMETHING IN MUSIC OR SPOTIFY" }
        else { text = "\(state) ~ \(np.title) - \(np.artist)" }
        let bm = bitmap(text + "   ***   ")
        if bm.w <= fieldCols { drawDots(bm, at: CGPoint(x: fx, y: y0), color: amber, ctx: ctx) }
        else {
            let off = scroll % bm.w
            drawDots(bm, from: off, maxCols: fieldCols, at: CGPoint(x: fx, y: y0), color: amber, ctx: ctx)
            if bm.w - off < fieldCols {
                drawDots(bm, from: 0, maxCols: fieldCols - (bm.w - off), at: CGPoint(x: fx + CGFloat(bm.w - off) * cell, y: y0), color: amber, ctx: ctx)
            }
        }

        for i in 0..<nb {
            let bi = i * bars.count / nb
            let bx = specX + CGFloat(i) * (bw + gap)
            for s in 0..<segs {
                let lit = Double(s + 1) / Double(segs) <= bars[bi] + 0.001
                let isPeak = s == min(segs - 1, Int(peaks[bi] * Double(segs))) && peaks[bi] > 0.05
                let sy = H - 3 - CGFloat(s + 1) * (sh + sg)
                let c: NSColor = (lit || isPeak) ? (isPeak ? hot : ice) : iceDim
                if lit || isPeak { ctx.setFillColor(c.withAlphaComponent(0.25).cgColor); ctx.fill(CGRect(x: bx - 0.5, y: sy - 0.5, width: bw + 1, height: sh + 1)) }
                ctx.setFillColor(c.cgColor); ctx.fill(CGRect(x: bx, y: sy, width: bw, height: sh))
            }
        }

        // rotating activity readout: CPU -> DOWN -> UP
        let page = (tick / 80) % 3
        let info: String
        switch page {
        case 0: info = String(format: "C%3.0f%%", min(99, stats.cpu))
        case 1: info = ("D" + rate(stats.down)).padding(toLength: 5, withPad: " ", startingAt: 0)
        default: info = ("U" + rate(stats.up)).padding(toLength: 5, withPad: " ", startingAt: 0)
        }
        drawGhost(cols: infoCols, at: CGPoint(x: infoX, y: y0), ctx: ctx)
        drawDots(bitmap(info), at: CGPoint(x: infoX, y: y0), color: (page == 0 && stats.cpu > 80) ? orangeKey : amber, ctx: ctx)

        // progress line along the bottom of the LCD
        if np.dur > 0 {
            let frac = CGFloat(min(1, np.position / np.dur))
            ctx.setFillColor(amberDim.cgColor); ctx.fill(CGRect(x: lcd.minX, y: H - 3, width: lcd.width, height: 1))
            ctx.setFillColor(amber.cgColor); ctx.fill(CGRect(x: lcd.minX, y: H - 3, width: lcd.width * frac, height: 1))
        }
        ctx.restoreGState()

        // quit hint on the right knob
        drawDots(bitmap("X"), at: CGPoint(x: W - 20, y: y0), color: NSColor(white: 1, alpha: 0.55), ctx: ctx)

        // --- glass overlay: gloss, scanlines, vignette ---
        ctx.saveGState(); ctx.clip(to: lcd)
        let gloss = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                               colors: [NSColor(white: 1, alpha: 0.14).cgColor, NSColor(white: 1, alpha: 0.0).cgColor] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(gloss, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: H * 0.5), options: [])
        ctx.setFillColor(NSColor(white: 0, alpha: 0.15).cgColor)
        var ly: CGFloat = 1; while ly < H { ctx.fill(CGRect(x: lcd.minX, y: ly, width: lcd.width, height: 0.5)); ly += 2 }
        ctx.restoreGState()
        ctx.restoreGState()

        // LCD inset frame + outer bezel
        NSColor(calibratedRed: 0.25, green: 0.30, blue: 0.36, alpha: 1).setStroke(); lcdPath.lineWidth = 1; lcdPath.stroke()
        NSColor(calibratedRed: 0.45, green: 0.46, blue: 0.50, alpha: 1).setStroke()
        body.lineWidth = 1; body.stroke()
        ctx.restoreGState()
    }
}

// MARK: - Touch Bar plumbing
func hideCloseBox() {
    if let h = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_LAZY),
       let f = dlsym(h, "DFRSystemModalShowsCloseBoxWhenFrontMost") {
        unsafeBitCast(f, to: (@convention(c) (Bool) -> Void).self)(false)
    }
}

extension NSTouchBarItem.Identifier { static let deck = NSTouchBarItem.Identifier("deckbar.lcd") }

final class AppDelegate: NSObject, NSApplicationDelegate, NSTouchBarDelegate {
    let lcd = LCDView(frame: NSRect(x: 0, y: 0, width: BAR_W, height: 30))
    var bar: NSTouchBar!

    func applicationDidFinishLaunching(_ n: Notification) {
        lcd.onQuit = { NSApp.terminate(nil) }
        lcd.start()
        bar = NSTouchBar()
        bar.delegate = self
        bar.defaultItemIdentifiers = [.deck]
        // Private API: present over every app. Placement 1 = full bar, no system close box.
        let sel3 = NSSelectorFromString("presentSystemModalTouchBar:placement:systemTrayItemIdentifier:")
        if let m = class_getClassMethod(NSTouchBar.self, sel3) {
            typealias Fn = @convention(c) (AnyObject, Selector, NSTouchBar, Int, NSString?) -> Void
            unsafeBitCast(method_getImplementation(m), to: Fn.self)(NSTouchBar.self, sel3, bar, 1, nil)
        } else {
            _ = NSTouchBar.perform(NSSelectorFromString("presentSystemModalTouchBar:systemTrayItemIdentifier:"), with: bar, with: nil)
        }
        // Hide macOS's own grey close box. Must happen after presenting; reapply since it can reset.
        hideCloseBox()
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in hideCloseBox() }
    }

    func touchBar(_ tb: NSTouchBar, makeItemForIdentifier id: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard id == .deck else { return nil }
        let item = NSCustomTouchBarItem(identifier: id)
        lcd.translatesAutoresizingMaskIntoConstraints = false
        lcd.widthAnchor.constraint(equalToConstant: BAR_W).isActive = true
        lcd.heightAnchor.constraint(equalToConstant: 30).isActive = true
        item.view = lcd
        return item
    }

    func applicationWillTerminate(_ n: Notification) {
        let sel = NSSelectorFromString("dismissSystemModalTouchBar:")
        _ = NSTouchBar.perform(sel, with: bar)
    }
}

// MARK: - Entry
if CommandLine.arguments.contains("--snapshot") {
    // Render a PNG preview of the LCD (no Touch Bar needed).
    let v = LCDView(frame: NSRect(x: 0, y: 0, width: BAR_W, height: 30))
    v.preview = true
    v.np.playing = true; v.np.title = "Heavy Lifting With A Very Long Title"; v.np.artist = "Daft Punk"
    v.np.pos = 83; v.np.dur = 240; v.stats.cpu = 37; v.stats.down = 412_000; v.stats.up = 38_000
    for _ in 0..<40 { v.step() }
    v.np.title = "Heavy Lifting"
    let scale: CGFloat = 2
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(BAR_W * scale), pixelsHigh: Int(30 * scale), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: BAR_W, height: 30)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.black.setFill(); NSRect(x: 0, y: 0, width: BAR_W, height: 30).fill()
    let cg = NSGraphicsContext.current!.cgContext
    cg.translateBy(x: 0, y: 30); cg.scaleBy(x: 1, y: -1)
    v.draw(v.bounds)
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "preview.png"))
    print("wrote preview.png")
} else {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let del = AppDelegate()
    app.delegate = del
    app.run()
}
