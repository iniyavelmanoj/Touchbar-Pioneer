// DeckControl — a little car-stereo faceplate to run and tune DeckBar.
import Cocoa

let ud = UserDefaults.standard
func intPref(_ k: String, _ d: Int) -> Int { ud.object(forKey: k) == nil ? d : ud.integer(forKey: k) }

let deckbarURL: URL = {
    let inside = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/deckbar")
    if FileManager.default.isExecutableFile(atPath: inside.path) { return inside }
    return Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("deckbar")
}()

func isRunning() -> Bool {
    let p = Process(); p.launchPath = "/usr/bin/pgrep"; p.arguments = ["-x", "deckbar"]
    p.standardOutput = Pipe(); try? p.run(); p.waitUntilExit(); return p.terminationStatus == 0
}
func stopDeck() { let p = Process(); p.launchPath = "/usr/bin/pkill"; p.arguments = ["-x", "deckbar"]; try? p.run(); p.waitUntilExit() }
func startDeck() {
    stopDeck()
    let p = Process(); p.executableURL = deckbarURL
    p.arguments = ["--width", "\(intPref("w", 985))", "--pad", "\(intPref("pad", 50))", "--rpad", "\(intPref("rpad", 20))"]
    p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    try? p.run()
}
func osa(_ s: String) { DispatchQueue.global().async { let p = Process(); p.launchPath = "/usr/bin/osascript"; p.arguments = ["-e", s]; p.standardError = Pipe(); try? p.run(); p.waitUntilExit() } }

enum KeyKind { case oval, preset }
struct Key { var rect: CGRect; var label: String; var sub: String; var kind: KeyKind; var action: () -> Void }

let WIN_W: CGFloat = 940, WIN_H: CGFloat = 252

final class Face: NSView {
    let np = NowPlaying()
    var running = false
    var tick = 0, scroll = 0
    var keys: [Key] = []
    var pressed: Int? = nil
    var volume = 50.0, volFlash = 0
    var dragKnob = false, lastY: CGFloat = 0
    var showWave = true
    var phase = 0.0
    var bars = [Double](repeating: 0, count: 6), peaks = [Double](repeating: 0, count: 6)

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    let lcd = CGRect(x: 280, y: 46, width: 380, height: 124)
    let knobL = CGPoint(x: 86, y: 118), knobR = CGPoint(x: WIN_W - 86, y: 118), knobRad: CGFloat = 70

    func start() {
        cell = 2.4
        running = isRunning(); np.poll()
        buildKeys()
        Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in self?.step() }
    }
    func step() {
        tick += 1; phase += 0.12
        if tick % 4 == 0 { scroll += 1 }
        if tick % 25 == 0 { np.poll() }
        if tick % 16 == 0 { running = isRunning() }
        if volFlash > 0 { volFlash -= 1 }
        let e = np.playing ? 1.0 : 0.0
        let beat = pow(max(0, sin(phase * 0.9)), 6)
        for i in 0..<bars.count {
            let f = Double(i) / Double(bars.count)
            let t = e * (0.2 + 0.5 * abs(sin(phase * (0.8 + f * 2) + Double(i) * 1.9)) + 0.3 * beat * (1 - f)) + 0.04
            bars[i] = t > bars[i] ? t : bars[i] * 0.84
            peaks[i] = max(bars[i], peaks[i] - 0.015)
        }
        needsDisplay = true
    }

    func restartIfRunning() { if running { startDeck() } }
    func changed(_ k: String, by d: Int, _ lo: Int, _ hi: Int, _ dflt: Int) { ud.set(min(hi, max(lo, intPref(k, dflt) + d)), forKey: k) }
    func transport(_ cmd: String) {
        let app = np.source == "SPOTIFY" ? "Spotify" : "Music"
        osa("tell application \"\(app)\" to \(cmd)"); np.poll()
    }

    func buildKeys() {
        func oval(_ x: CGFloat, _ y: CGFloat, _ l: String, _ sub: String, _ a: @escaping () -> Void) -> Key {
            Key(rect: CGRect(x: x, y: y, width: 46, height: 22), label: l, sub: sub, kind: .oval, action: a)
        }
        func preset(_ i: Int, _ l: String, _ sub: String, _ a: @escaping () -> Void) -> Key {
            Key(rect: CGRect(x: 304 + CGFloat(i) * 58, y: 198, width: 46, height: 26), label: l, sub: sub, kind: .preset, action: a)
        }
        keys = [
            oval(194, 58, "POWER", "PWR") { [self] in if running { stopDeck(); running = false } else { startDeck(); running = true } },
            oval(194, 104, "DISP", "DISP") { [self] in showWave.toggle() },
            oval(WIN_W - 240, 58, "SIZE+", "W+") { [self] in changed("w", by: 10, 600, 1085, 985); restartIfRunning() },
            oval(WIN_W - 240, 104, "SIZE-", "W-") { [self] in changed("w", by: -10, 600, 1085, 985); restartIfRunning() },
            preset(0, "1", "PREV") { [self] in transport("previous track") },
            preset(1, "2", "PLAY") { [self] in transport("playpause") },
            preset(2, "3", "NEXT") { [self] in transport("next track") },
            preset(3, "4", "SHIFT<") { [self] in changed("pad", by: -5, 0, 200, 50); changed("rpad", by: 5, 0, 200, 20); restartIfRunning() },
            preset(4, "5", "SHIFT>") { [self] in changed("pad", by: 5, 0, 200, 50); changed("rpad", by: -5, 0, 200, 20); restartIfRunning() },
            preset(5, "6", "MUTE") { osa("set volume output muted (not (output muted of (get volume settings)))") },
        ]
    }

    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        for (i, k) in keys.enumerated() where k.rect.insetBy(dx: -4, dy: -4).contains(p) { pressed = i; k.action(); needsDisplay = true; return }
        if hypot(p.x - knobR.x, p.y - knobR.y) < knobRad {
            dragKnob = true; lastY = p.y
            let q = Process(); q.launchPath = "/usr/bin/osascript"; q.arguments = ["-e", "output volume of (get volume settings)"]
            let pipe = Pipe(); q.standardOutput = pipe; try? q.run(); q.waitUntilExit()
            volume = Double(String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? volume
        }
    }
    override func mouseDragged(with e: NSEvent) {
        guard dragKnob else { return }
        let y = convert(e.locationInWindow, from: nil).y
        let nv = min(100, max(0, volume + Double(lastY - y) * 0.8))
        if Int(nv) != Int(volume) { osa("set volume output volume \(Int(nv))") }
        volume = nv; lastY = y; volFlash = 20
    }
    override func mouseUp(with e: NSEvent) { pressed = nil; dragKnob = false; needsDisplay = true }

    func text(_ t: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 9, weight: NSFont.Weight = .bold, italic: Bool = false, color: NSColor = NSColor(white: 0.88, alpha: 1), kern: CGFloat = 0.5, center: Bool = false) {
        var f = NSFont.systemFont(ofSize: size, weight: weight)
        if italic { f = NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask) }
        let a = NSAttributedString(string: t, attributes: [.font: f, .foregroundColor: color, .kern: kern])
        a.draw(at: CGPoint(x: center ? x - a.size().width / 2 : x, y: y))
    }

    func knob(_ c: CGPoint, angle: Double?, ctx: CGContext) {
        let R = knobRad
        // blue halo
        let halo = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(calibratedRed: 0.1, green: 0.5, blue: 1, alpha: 0.0).cgColor,
            NSColor(calibratedRed: 0.1, green: 0.5, blue: 1, alpha: 0.75).cgColor,
            NSColor(calibratedRed: 0.0, green: 0.1, blue: 0.6, alpha: 0).cgColor] as CFArray, locations: [0.62, 0.78, 1])!
        ctx.drawRadialGradient(halo, startCenter: c, startRadius: 0, endCenter: c, endRadius: R + 16, options: [])
        // chrome outer ring
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: c.x - R + 6, y: c.y - R + 6, width: 2 * R - 12, height: 2 * R - 12)); ctx.clip()
        let chrome = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(white: 0.95, alpha: 1).cgColor, NSColor(white: 0.30, alpha: 1).cgColor, NSColor(white: 0.75, alpha: 1).cgColor, NSColor(white: 0.2, alpha: 1).cgColor] as CFArray, locations: [0, 0.4, 0.7, 1])!
        ctx.drawLinearGradient(chrome, start: CGPoint(x: c.x - R, y: c.y - R), end: CGPoint(x: c.x + R, y: c.y + R), options: [])
        // knurling
        ctx.setStrokeColor(NSColor(white: 0, alpha: 0.35).cgColor); ctx.setLineWidth(1)
        for i in 0..<60 { let a = Double(i) / 60 * 2 * .pi
            ctx.move(to: CGPoint(x: c.x + cos(a) * (R - 12), y: c.y + sin(a) * (R - 12))); ctx.addLine(to: CGPoint(x: c.x + cos(a) * (R - 6), y: c.y + sin(a) * (R - 6))) }
        ctx.strokePath(); ctx.restoreGState()
        // glowing blue ring
        let ring = NSBezierPath(ovalIn: CGRect(x: c.x - R + 16, y: c.y - R + 16, width: 2 * R - 32, height: 2 * R - 32))
        NSColor(calibratedRed: 0.05, green: 0.12, blue: 0.3, alpha: 1).setFill(); ring.fill()
        ctx.saveGState(); ctx.setShadow(offset: .zero, blur: 8, color: NSColor(calibratedRed: 0.2, green: 0.6, blue: 1, alpha: 1).cgColor)
        NSColor(calibratedRed: 0.35, green: 0.75, blue: 1, alpha: 1).setStroke(); ring.lineWidth = 3; ring.stroke(); ctx.restoreGState()
        // cap
        let cap = NSBezierPath(ovalIn: CGRect(x: c.x - R + 24, y: c.y - R + 24, width: 2 * R - 48, height: 2 * R - 48))
        let capg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [NSColor(white: 0.22, alpha: 1).cgColor, NSColor(white: 0.04, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
        ctx.saveGState(); cap.addClip(); ctx.drawLinearGradient(capg, start: CGPoint(x: c.x, y: c.y - R), end: CGPoint(x: c.x, y: c.y + R), options: []); ctx.restoreGState()
        NSColor(white: 0.5, alpha: 1).setStroke(); cap.lineWidth = 1; cap.stroke()
        if let a = angle {
            ctx.setStrokeColor(NSColor(calibratedRed: 0.6, green: 0.9, blue: 1, alpha: 1).cgColor); ctx.setLineWidth(3); ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: c.x + cos(a) * 14, y: c.y + sin(a) * 14)); ctx.addLine(to: CGPoint(x: c.x + cos(a) * 24, y: c.y + sin(a) * 24)); ctx.strokePath()
        }
    }

    func drawWave(in r: CGRect, ctx: CGContext) {
        let px: CGFloat = 2.6
        let nc = Int(r.width / px), nr = Int(r.height / px)
        let e = np.playing ? 1.0 : 0.3
        let beat = pow(max(0, sin(phase * 0.9)), 6)
        for c in 0..<nc {
            let x = Double(c)
            let wave = sin(x * 0.085 + phase) + 0.55 * sin(x * 0.21 - phase * 1.4) + 0.25 * sin(x * 0.55 + phase * 2.1)
            let top = Int(Double(nr) * 0.58 - e * Double(nr) * (0.17 * wave + 0.1 * beat))
            // second, lower swell like a dolphin silhouette's wake
            let top2 = Int(Double(nr) * 0.80 - e * Double(nr) * 0.07 * sin(x * 0.13 - phase * 0.8))
            for rr in max(0, top)..<nr {
                let edge = rr == top
                let lit = edge || rr % 2 == 0 || (rr + c) % 5 == 0
                if !lit { continue }
                let deep = rr >= top2
                let a: CGFloat = edge ? 0.95 : (deep ? 0.30 : 0.55)
                ctx.setFillColor(ice.withAlphaComponent(a).cgColor)
                ctx.fill(CGRect(x: r.minX + CGFloat(c) * px, y: r.minY + CGFloat(rr) * px, width: px - 0.5, height: px - 0.5))
            }
        }
    }

    override func draw(_ dirty: NSRect) {
        let ctx = NSGraphicsContext.current!.cgContext
        let W = bounds.width, H = bounds.height

        // faceplate
        let plate = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 16, yRadius: 16)
        ctx.saveGState(); plate.addClip()
        let pg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(white: 0.17, alpha: 1).cgColor, NSColor(white: 0.04, alpha: 1).cgColor, NSColor(white: 0.09, alpha: 1).cgColor] as CFArray, locations: [0, 0.45, 1])!
        ctx.drawLinearGradient(pg, start: .zero, end: CGPoint(x: 0, y: H), options: [])
        // brushed lines
        ctx.setFillColor(NSColor(white: 1, alpha: 0.025).cgColor)
        var by: CGFloat = 0; while by < H { ctx.fill(CGRect(x: 0, y: by, width: W, height: 1)); by += 3 }

        // knobs (partly cropped by the plate edge, like the real unit)
        knob(knobL, angle: nil, ctx: ctx)
        knob(knobR, angle: .pi * (0.75 + 1.5 * volume / 100), ctx: ctx)
        ctx.restoreGState()
        NSColor(white: 0.55, alpha: 1).setStroke(); plate.lineWidth = 1.5; plate.stroke()

        // header labels
        text("EEQ", 190, 16, size: 13, weight: .heavy, italic: true, kern: 0.5)
        text("MOSFET 50W", 220, 18, size: 11, weight: .semibold, italic: true, kern: 0.2)
        text("x4", 290, 22, size: 8, weight: .semibold, italic: true)
        text("WMA/MP3", WIN_W - 330, 18, size: 11, weight: .semibold, italic: true, kern: 0.3)
        text("BAR", WIN_W - 240, 18, size: 12, weight: .heavy, italic: true, kern: 0.5)
        text("CONTROL", WIN_W - 212, 22, size: 8, weight: .bold)
        let cap = CGRect(x: W / 2 - 62, y: 11, width: 124, height: 22)
        let cp = NSBezierPath(roundedRect: cap, xRadius: 7, yRadius: 7)
        NSColor(white: 0.03, alpha: 1).setFill(); cp.fill()
        NSColor(white: 0.55, alpha: 1).setStroke(); cp.lineWidth = 1.2; cp.stroke()
        text("DeckBar", cap.midX, cap.minY + 3, size: 15, weight: .semibold, italic: true, color: NSColor(white: 0.93, alpha: 1), kern: 1.4, center: true)

        // LCD window
        let lp = NSBezierPath(roundedRect: lcd, xRadius: 5, yRadius: 5)
        NSColor(calibratedRed: 0, green: 0.03, blue: 0.05, alpha: 1).setFill(); lp.fill()
        ctx.saveGState(); lp.addClip()
        if showWave { drawWave(in: lcd.insetBy(dx: 4, dy: 4), ctx: ctx) }

        // text rows
        let o = lcd.minX + 10
        let rowH = 9 * cell + 4
        let state = np.playing ? "PLAY" : (np.paused ? "PAUSE" : "STOP")
        let pos = Int(np.position)
        let tm = np.playing || np.paused ? String(format: "%02d:%02d", pos / 60, pos % 60) : "--:--"
        let chars = Int((lcd.width - 70) / (6 * cell))
        let fieldCols = chars * 6 - 1
        func line(_ i: Int, _ t: String, _ color: NSColor, scrolling: Bool = false) {
            let pt = CGPoint(x: o, y: lcd.minY + 8 + CGFloat(i) * rowH)
            if !showWave { drawGhost(cols: fieldCols, at: pt, ctx: ctx) }
            else { ctx.setFillColor(NSColor(calibratedRed: 0, green: 0.03, blue: 0.05, alpha: 0.55).cgColor); ctx.fill(CGRect(x: pt.x - 2, y: pt.y - 1, width: CGFloat(min(fieldCols, bitmap(t).w)) * cell + 4, height: 9 * cell + 2)) }
            let bm = bitmap(t)
            if scrolling && bm.w > fieldCols {
                let b2 = bitmap(t + "   ***   "), off = scroll % b2.w
                drawDots(b2, from: off, maxCols: fieldCols, at: pt, color: color, ctx: ctx)
                if b2.w - off < fieldCols { drawDots(b2, from: 0, maxCols: fieldCols - (b2.w - off), at: CGPoint(x: pt.x + CGFloat(b2.w - off) * cell, y: pt.y), color: color, ctx: ctx) }
            } else { drawDots(bm, maxCols: fieldCols, at: pt, color: color, ctx: ctx) }
        }
        if volFlash > 0 { line(0, "VOLUME \(Int(volume))", hot) }
        else { line(0, "\(np.source == "SPOTIFY" ? "SP" : "CD") \(tm) \(state)", hot) }
        line(1, np.title.isEmpty ? (np.error.isEmpty ? "NO DISC" : np.error) : np.title, amber, scrolling: true)
        line(2, np.artist.isEmpty ? " " : np.artist, amber, scrolling: true)

        // stacked-line EQ (right edge of LCD)
        let nb = bars.count, segs = 9
        let ex = lcd.maxX - 8 - CGFloat(nb) * 8
        for i in 0..<nb { for sgi in 0..<segs {
            let lit = Double(sgi + 1) / Double(segs) <= bars[i] + 0.001
            let isPeak = sgi == min(segs - 1, Int(peaks[i] * Double(segs))) && peaks[i] > 0.05
            let sy = lcd.maxY - 10 - CGFloat(sgi) * 4.2
            ctx.setFillColor(((lit || isPeak) ? (isPeak ? NSColor.white : ice) : iceDim).cgColor)
            ctx.fill(CGRect(x: ex + CGFloat(i) * 8, y: sy, width: 6.5, height: 1.8))
        } }
        // status
        text("BAR \(running ? "ON" : "OFF")", lcd.minX + 10, lcd.maxY - 16, size: 8, weight: .bold, color: running ? ice : NSColor(white: 0.45, alpha: 1))
        // glass
        let gloss = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [NSColor(white: 1, alpha: 0.13).cgColor, NSColor(white: 1, alpha: 0).cgColor] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(gloss, start: CGPoint(x: 0, y: lcd.minY), end: CGPoint(x: 0, y: lcd.midY), options: [])
        ctx.setFillColor(NSColor(white: 0, alpha: 0.12).cgColor)
        var ly = lcd.minY; while ly < lcd.maxY { ctx.fill(CGRect(x: lcd.minX, y: ly, width: lcd.width, height: 0.6)); ly += 2.4 }
        ctx.restoreGState()
        NSColor(calibratedRed: 0.28, green: 0.32, blue: 0.38, alpha: 1).setStroke(); lp.lineWidth = 1.6; lp.stroke()

        // model line
        text("DEH-DECK6600", lcd.minX, 176, size: 8, weight: .bold, color: NSColor(white: 0.8, alpha: 1))
        let dac = CGRect(x: lcd.minX + 74, y: 175, width: 24, height: 11)
        NSColor(white: 0.85, alpha: 1).setFill(); NSBezierPath(roundedRect: dac, xRadius: 2, yRadius: 2).fill()
        text("DAC", dac.midX, dac.minY + 0.5, size: 7, weight: .heavy, color: .black, kern: 0.2, center: true)

        // keys
        for (i, k) in keys.enumerated() {
            let down = pressed == i
            switch k.kind {
            case .oval:
                let kp = NSBezierPath(roundedRect: k.rect, xRadius: 11, yRadius: 11)
                let on = (i == 0 && running) || (i == 1 && showWave)
                let base = on ? NSColor(calibratedRed: 0.3, green: 0.8, blue: 1, alpha: 1) : NSColor(calibratedRed: 0.1, green: 0.45, blue: 1, alpha: 1)
                ctx.saveGState(); ctx.setShadow(offset: .zero, blur: down ? 4 : 9, color: base.cgColor)
                base.blended(withFraction: 0.35, of: .black)!.setFill(); kp.fill(); ctx.restoreGState()
                let kg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [base.blended(withFraction: 0.5, of: .white)!.cgColor, base.cgColor, base.blended(withFraction: 0.5, of: .black)!.cgColor] as CFArray, locations: [0, 0.5, 1])!
                ctx.saveGState(); kp.addClip(); ctx.drawLinearGradient(kg, start: CGPoint(x: 0, y: k.rect.minY), end: CGPoint(x: 0, y: k.rect.maxY), options: []); ctx.restoreGState()
                NSColor(white: 0.85, alpha: 0.6).setStroke(); kp.lineWidth = 1; kp.stroke()
                text(k.label, k.rect.midX, k.rect.minY - 12, size: 8.5, weight: .heavy, center: true)
            case .preset:
                text(k.label, k.rect.midX, k.rect.minY - 12, size: 11, weight: .bold, center: true)
                let bar = CGRect(x: k.rect.minX, y: k.rect.maxY - 9, width: k.rect.width, height: 7)
                let bp = NSBezierPath(roundedRect: bar, xRadius: 3.5, yRadius: 3.5)
                let g = NSColor(calibratedRed: 0.35, green: 0.95, blue: 0.35, alpha: 1)
                ctx.saveGState(); ctx.setShadow(offset: .zero, blur: down ? 3 : 8, color: g.cgColor)
                g.blended(withFraction: down ? 0.0 : 0.25, of: .black)!.setFill(); bp.fill(); ctx.restoreGState()
                NSColor(white: 0.1, alpha: 1).setStroke(); bp.lineWidth = 0.6; bp.stroke()
                text(k.sub, k.rect.midX, k.rect.maxY + 1, size: 7, weight: .semibold, color: NSColor(white: 0.55, alpha: 1), kern: 0.4, center: true)
            }
        }
        // oval sublabels
        for k in keys where k.kind == .oval { text(k.sub, k.rect.midX, k.rect.maxY + 3, size: 7, weight: .semibold, color: NSColor(white: 0.55, alpha: 1), center: true) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var win: NSWindow!
    func applicationDidFinishLaunching(_ n: Notification) {
        let face = Face(frame: NSRect(x: 0, y: 0, width: WIN_W, height: WIN_H))
        win = NSWindow(contentRect: face.frame, styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        win.titlebarAppearsTransparent = true; win.titleVisibility = .hidden
        win.isMovableByWindowBackground = true
        win.backgroundColor = .clear; win.isOpaque = false
        win.contentView = face; win.center(); win.makeKeyAndOrderFront(nil)
        face.start()
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

if CommandLine.arguments.contains("--snapshot") {
    let f = Face(frame: NSRect(x: 0, y: 0, width: WIN_W, height: WIN_H))
    f.start(); f.np.playing = true; f.np.title = "Heavy Lifting"; f.np.artist = "Daft Punk"; f.np.pos = 83; f.np.dur = 240; f.running = true
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1880, pixelsHigh: 504, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: WIN_W, height: WIN_H)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let cg = NSGraphicsContext.current!.cgContext; cg.translateBy(x: 0, y: WIN_H); cg.scaleBy(x: 1, y: -1)
    f.draw(f.bounds); NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "control.png")); exit(0)
}
if CommandLine.arguments.contains("--icon") {
    let S: CGFloat = 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let cg = NSGraphicsContext.current!.cgContext
    cg.translateBy(x: 0, y: S); cg.scaleBy(x: 1, y: -1)
    let bg = NSBezierPath(roundedRect: CGRect(x: 40, y: 40, width: S - 80, height: S - 80), xRadius: 200, yRadius: 200)
    let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [NSColor(white: 0.2, alpha: 1).cgColor, NSColor(white: 0.03, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
    cg.saveGState(); bg.addClip(); cg.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: S), options: []); cg.restoreGState()
    NSColor(white: 0.55, alpha: 1).setStroke(); bg.lineWidth = 8; bg.stroke()
    let f = Face(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
    cg.saveGState(); cg.translateBy(x: S / 2, y: S / 2 - 30); cg.scaleBy(x: 5.4, y: 5.4)
    f.knob(CGPoint.zero, angle: .pi * 1.35, ctx: cg)
    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments.last!)); exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let del = AppDelegate(); app.delegate = del
app.run()
