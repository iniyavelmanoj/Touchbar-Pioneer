import Cocoa

// MARK: - Palette
let amber    = NSColor(calibratedRed: 0.62, green: 0.96, blue: 1.00, alpha: 1)   // LCD pixel (cyan-white)
let amberDim = NSColor(calibratedRed: 0.03, green: 0.20, blue: 0.26, alpha: 1)   // unlit pixel
let ice      = NSColor(calibratedRed: 0.30, green: 0.80, blue: 1.00, alpha: 1)
let iceDim   = NSColor(calibratedRed: 0.05, green: 0.16, blue: 0.22, alpha: 1)
let hot      = NSColor(calibratedRed: 1.00, green: 1.00, blue: 1.00, alpha: 1)
let orangeKey = NSColor(calibratedRed: 1.00, green: 0.55, blue: 0.10, alpha: 1)

// MARK: - Dot-matrix text (any font -> 1-bit bitmap -> dots)
struct Bitmap { var w: Int; var px: [UInt8] }   // 9 rows
let rows = 9
var bmCache: [String: Bitmap] = [:]

let glyphSrc: [Character: String] = [
 "A":"01110 10001 10001 11111 10001 10001 10001","B":"11110 10001 10001 11110 10001 10001 11110",
 "C":"01110 10001 10000 10000 10000 10001 01110","D":"11110 10001 10001 10001 10001 10001 11110",
 "E":"11111 10000 10000 11110 10000 10000 11111","F":"11111 10000 10000 11110 10000 10000 10000",
 "G":"01110 10001 10000 10111 10001 10001 01111","H":"10001 10001 10001 11111 10001 10001 10001",
 "I":"01110 00100 00100 00100 00100 00100 01110","J":"00111 00010 00010 00010 00010 10010 01100",
 "K":"10001 10010 10100 11000 10100 10010 10001","L":"10000 10000 10000 10000 10000 10000 11111",
 "M":"10001 11011 10101 10101 10001 10001 10001","N":"10001 11001 10101 10011 10001 10001 10001",
 "O":"01110 10001 10001 10001 10001 10001 01110","P":"11110 10001 10001 11110 10000 10000 10000",
 "Q":"01110 10001 10001 10001 10101 10010 01101","R":"11110 10001 10001 11110 10100 10010 10001",
 "S":"01111 10000 10000 01110 00001 00001 11110","T":"11111 00100 00100 00100 00100 00100 00100",
 "U":"10001 10001 10001 10001 10001 10001 01110","V":"10001 10001 10001 10001 10001 01010 00100",
 "W":"10001 10001 10001 10101 10101 11011 10001","X":"10001 10001 01010 00100 01010 10001 10001",
 "Y":"10001 10001 01010 00100 00100 00100 00100","Z":"11111 00001 00010 00100 01000 10000 11111",
 "0":"01110 10001 10011 10101 11001 10001 01110","1":"00100 01100 00100 00100 00100 00100 01110",
 "2":"01110 10001 00001 00010 00100 01000 11111","3":"11110 00001 00001 01110 00001 00001 11110",
 "4":"00010 00110 01010 10010 11111 00010 00010","5":"11111 10000 11110 00001 00001 10001 01110",
 "6":"00110 01000 10000 11110 10001 10001 01110","7":"11111 00001 00010 00100 01000 01000 01000",
 "8":"01110 10001 10001 01110 10001 10001 01110","9":"01110 10001 10001 01111 00001 00010 01100",
 ":":"00000 00100 00100 00000 00100 00100 00000","-":"00000 00000 00000 11111 00000 00000 00000",
 ".":"00000 00000 00000 00000 00000 01100 01100","%":"11001 11010 00010 00100 01000 01011 10011",
 "/":"00001 00010 00010 00100 01000 01000 10000","(":"00010 00100 01000 01000 01000 00100 00010",
 ")":"01000 00100 00010 00010 00010 00100 01000",",":"00000 00000 00000 00000 01100 00100 01000",
 "'":"00100 00100 01000 00000 00000 00000 00000","!":"00100 00100 00100 00100 00100 00000 00100",
 "?":"01110 10001 00001 00010 00100 00000 00100","+":"00000 00100 00100 11111 00100 00100 00000",
 "&":"01100 10010 10100 01000 10101 10010 01101","~":"00110 00101 00101 00100 11100 11100 00000",
 "*":"00000 10101 01110 11111 01110 10101 00000","_":"00000 00000 00000 00000 00000 00000 11111",
 " ":"00000 00000 00000 00000 00000 00000 00000",
 ">":"01000 00100 00010 00001 00010 00100 01000","<":"00010 00100 01000 10000 01000 00100 00010",
]
let glyphs: [Character: [[UInt8]]] = glyphSrc.mapValues { $0.split(separator: " ").map { $0.map { $0 == "1" ? 1 : 0 } } }

func bitmap(_ raw: String) -> Bitmap {
    if let b = bmCache[raw] { return b }
    let s = raw.uppercased().folding(options: .diacriticInsensitive, locale: nil)
    let chars = Array(s)
    let w = max(1, chars.count * 6 - 1)
    var out = [UInt8](repeating: 0, count: w * rows)
    for (i, ch) in chars.enumerated() {
        let g = glyphs[ch] ?? glyphs["?"]!
        for r in 0..<7 { for c in 0..<5 { out[(r + 1) * w + i * 6 + c] = g[r][c] } }
    }
    let b = Bitmap(w: w, px: out)
    if bmCache.count > 300 { bmCache.removeAll() }
    bmCache[raw] = b
    return b
}

func cols(_ chars: Int) -> Int { chars * 6 - 1 }

var cell: CGFloat = 3

/// Draw dots for columns [from, from+maxCols) of bitmap at origin.
func drawDots(_ b: Bitmap, from: Int = 0, maxCols: Int? = nil, at o: CGPoint, color: NSColor, ctx: CGContext) {
    let n = min(maxCols ?? b.w, b.w - from)
    if n <= 0 { return }
    ctx.setFillColor(color.withAlphaComponent(0.20).cgColor)
    for r in 0..<rows { for c in 0..<n where b.px[r * b.w + from + c] != 0 {
        ctx.fillEllipse(in: CGRect(x: o.x + CGFloat(c) * cell - 0.5, y: o.y + CGFloat(r) * cell - 0.5, width: cell + 1, height: cell + 1))
    } }
    ctx.setFillColor(color.cgColor)
    for r in 0..<rows { for c in 0..<n where b.px[r * b.w + from + c] != 0 {
        ctx.fillEllipse(in: CGRect(x: o.x + CGFloat(c) * cell + 0.3, y: o.y + CGFloat(r) * cell + 0.3, width: cell - 0.6, height: cell - 0.6))
    } }
}

/// Ghost "unlit" dots behind a text field, like real LCD segments.
func drawGhost(cols: Int, at o: CGPoint, ctx: CGContext) {
    ctx.setFillColor(amberDim.withAlphaComponent(0.55).cgColor)
    for r in 0..<rows { for c in 0..<cols {
        ctx.fillEllipse(in: CGRect(x: o.x + CGFloat(c) * cell + 0.7, y: o.y + CGFloat(r) * cell + 0.7, width: cell - 1.4, height: cell - 1.4))
    } }
}


// MARK: - Now playing (Music / Spotify via AppleScript)
final class NowPlaying {
    var playing = false, paused = false
    var source = "MUSIC", title = "", artist = "", error = ""
    var pos: Double = 0, dur: Double = 0
    private var polledAt = Date()
    private let q = DispatchQueue(label: "np")

    var position: Double { playing ? min(dur > 0 ? dur : .infinity, pos + Date().timeIntervalSince(polledAt)) : pos }

    func poll() {
        q.async { [self] in
            let running = NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier }
            var scripts: [(String, String, Double)] = []
            if running.contains("com.apple.Music") { scripts.append(("MUSIC", "Music", 1)) }
            if running.contains("com.spotify.client") { scripts.append(("SPOTIFY", "Spotify", 1000)) }
            var found: [String]? = nil; var src = ""; var err = ""
            for (label, app, div) in scripts {
                let s = """
                tell application "\(app)"
                  set pst to player state as string
                  if pst is "playing" or pst is "paused" then
                    return pst & "|" & (name of current track) & "|" & (artist of current track) & "|" & (player position as string) & "|" & ((duration of current track) / \(Int(div)) as string)
                  end if
                end tell
                return "stopped"
                """
                let p = Process(); p.launchPath = "/usr/bin/osascript"; p.arguments = ["-e", s]
                let pipe = Pipe(), epipe = Pipe(); p.standardOutput = pipe; p.standardError = epipe
                try? p.run(); p.waitUntilExit()
                let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let e = String(data: epipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                if e.contains("-1743") || e.contains("not authorized") { err = "ALLOW AUTOMATION FOR \(label) IN PRIVACY SETTINGS" }
                else if !e.isEmpty && out.isEmpty { err = "ERR \(label): " + e.replacingOccurrences(of: "\n", with: " ") }
                let parts = out.components(separatedBy: "|")
                if parts.count == 5 { found = parts; src = label; if parts[0] == "playing" { break } }
            }
            DispatchQueue.main.async {
                if let f = found {
                    self.playing = f[0] == "playing"; self.paused = f[0] == "paused"
                    self.source = src; self.title = f[1]; self.artist = f[2]
                    self.pos = Double(f[3].replacingOccurrences(of: ",", with: ".")) ?? 0
                    self.dur = Double(f[4].replacingOccurrences(of: ",", with: ".")) ?? 0
                    self.polledAt = Date(); self.error = ""
                } else { self.error = err; self.playing = false; self.paused = false; self.title = ""; self.artist = "" }
            }
        }
    }
}

