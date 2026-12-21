// Mochi — a tiny desktop cat that wanders your Mac.
// Build: see build.sh

import Cocoa
import AVFoundation
import QuartzCore

// MARK: - Math helpers

typealias P = CGPoint
extension CGPoint {
    static func + (a: P, b: P) -> P { P(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: P, b: P) -> P { P(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: P, k: CGFloat) -> P { P(x: a.x * k, y: a.y * k) }
    var len: CGFloat { hypot(x, y) }
}
func pt(_ x: CGFloat, _ y: CGFloat) -> P { P(x: x, y: y) }
func rnd(_ a: Double, _ b: Double) -> Double { Double.random(in: a...b) }
func rndf(_ a: CGFloat, _ b: CGFloat) -> CGFloat { CGFloat.random(in: a...b) }
func lerp(_ a: P, _ b: P, _ t: CGFloat) -> P { a + (b - a) * t }
func smooth(_ x: Double) -> Double { let t = max(0, min(1, x)); return t * t * (3 - 2 * t) }
func hex(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
            blue: CGFloat(v & 0xff) / 255, alpha: a)
}
func rect(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> CGRect {
    CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)
}
func roundedFont(_ size: CGFloat, _ w: NSFont.Weight = .semibold) -> NSFont {
    let f = NSFont.systemFont(ofSize: size, weight: w)
    if let d = f.fontDescriptor.withDesign(.rounded), let r = NSFont(descriptor: d, size: size) { return r }
    return f
}

// MARK: - Coats, eyes & accessories (Persian)

struct Coat {
    let name: String
    let base, shade, deep, outline, ear, nose, feature: NSColor
}

let coats: [Coat] = [
    Coat(name: "Snow white", base: hex(0xFFFFFF), shade: hex(0xE4DDED), deep: hex(0xCBC1D9), outline: hex(0xA59AB6),
         ear: hex(0xF7BFCB), nose: hex(0xF29BB0), feature: hex(0x574A63)),
    Coat(name: "Cream", base: hex(0xFFF6E8), shade: hex(0xF0D7B6), deep: hex(0xDDBD93), outline: hex(0xB0906C),
         ear: hex(0xF6BDB6), nose: hex(0xE89A9A), feature: hex(0x5E4634)),
    Coat(name: "Silver chinchilla", base: hex(0xF6F7F9), shade: hex(0xC9CED6), deep: hex(0xA4ABB6), outline: hex(0x808894),
         ear: hex(0xF2B8C3), nose: hex(0xE596AA), feature: hex(0x3F4550)),
    Coat(name: "Blue-grey", base: hex(0xCDD3DC), shade: hex(0x9BA4B3), deep: hex(0x7E8798), outline: hex(0x5B6272),
         ear: hex(0xE8AFBC), nose: hex(0xC08896), feature: hex(0x2E333D)),
    Coat(name: "Black smoke", base: hex(0x5A5463), shade: hex(0x312C38), deep: hex(0x25212B), outline: hex(0x16141A),
         ear: hex(0xB88591), nose: hex(0x8A6270), feature: hex(0xD2C9DD)),
]

struct EyeStyle { let name: String; let left: (NSColor, NSColor); let right: (NSColor, NSColor) }
let blueEye = (hex(0xA8DBFF), hex(0x2C68B0))
let copperEye = (hex(0xFFD27A), hex(0xC2581A))
let greenEye = (hex(0xC4EBA0), hex(0x3B8650))
let eyeStyles: [EyeStyle] = [
    EyeStyle(name: "Sapphire blue", left: blueEye, right: blueEye),
    EyeStyle(name: "Copper", left: copperEye, right: copperEye),
    EyeStyle(name: "Emerald", left: greenEye, right: greenEye),
    EyeStyle(name: "Odd-eyed (blue + copper)", left: blueEye, right: copperEye),
]
let accessoryNames = ["Pink bow", "Bell collar", "Flower", "None"]

// MARK: - Cat art (procedural, drawn in a 100 x 90 unit box, feet at y≈6, facing right)

enum PoseKind { case stand, sit, loaf, held, crouch, leap, eat, groom }
enum EyeKind { case open, closed, happy, sleep, wide }
enum MouthKind { case w, open, big, tongue, nom }

struct RenderState {
    var pose = PoseKind.sit
    var eyes = EyeKind.open
    var mouth = MouthKind.w
    var walking = false
    var walkPhase: CGFloat = 0
    var tailPhase: CGFloat = 0
    var time: CGFloat = 0
    var facingRight = true
    var look = CGPoint.zero
    var breath: CGFloat = 0
    var blush: CGFloat = 0.45
    var headTilt: CGFloat = 0
    var sleeping = false
    var shadow = true
}

/// deterministic 0..1 noise
func jit(_ i: Int, _ seed: CGFloat) -> CGFloat {
    let v = sin(CGFloat(i) * 12.9898 + seed * 78.233) * 43758.5453
    return v - floor(v)
}

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

struct CatArt {
    let c: CGContext
    let f: Coat
    let eyeStyle: EyeStyle
    let acc: Int
    let s: RenderState

    static func draw(_ c: CGContext, size S: CGFloat, state: RenderState, coat: Coat, eyes: EyeStyle, accessory: Int) {
        c.saveGState()
        c.scaleBy(x: S / 100, y: S / 100)
        var st = state
        var es = eyes
        if !st.facingRight && st.pose != .held {
            c.translateBy(x: 100, y: 0)
            c.scaleBy(x: -1, y: 1)
            st.look.x = -st.look.x
            es = EyeStyle(name: es.name, left: es.right, right: es.left)
        }
        CatArt(c: c, f: coat, eyeStyle: es, acc: accessory, s: st).render()
        c.restoreGState()
    }

    // MARK: primitives
    func grad(_ colors: [NSColor], _ locs: [CGFloat]) -> CGGradient {
        CGGradient(colorsSpace: sRGB, colors: colors.map { $0.cgColor } as CFArray, locations: locs)!
    }

    /// Fluffy ellipse: a core ellipse plus scalloped tufts around the edge. `g` grows everything (for outlines).
    func fluff(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat, bump: CGFloat, n: Int, seed: CGFloat, _ g: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.addEllipse(in: rect(cx, cy, rx + g, ry + g))
        for i in 0..<n {
            let a = CGFloat(i) / CGFloat(n) * 2 * .pi + jit(i, seed) * 0.22
            let r = bump * (0.78 + 0.42 * jit(i + 31, seed)) + g
            p.addEllipse(in: rect(cx + cos(a) * (rx - bump * 0.35), cy + sin(a) * (ry - bump * 0.35), r, r))
        }
        return p
    }

    /// Fill a fluffy shape: soft outline, vertical shading gradient and a gentle sheen.
    func soft(_ make: (CGFloat) -> CGPath, tone: CGFloat = 0, sheen: Bool = true) {
        c.addPath(make(1.35)); c.setFillColor(f.outline.cgColor); c.fillPath()
        let p = make(0)
        let bb = p.boundingBoxOfPath
        let top = tone > 0 ? (f.base.blended(withFraction: tone, of: f.shade) ?? f.base) : f.base
        let bot = tone > 0 ? (f.shade.blended(withFraction: tone, of: f.deep) ?? f.shade) : f.shade
        c.saveGState(); c.addPath(p); c.clip()
        c.drawLinearGradient(grad([top, top, bot], [0, 0.45, 1]), start: pt(0, bb.maxY), end: pt(0, bb.minY),
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        if sheen {
            let hc = pt(bb.minX + bb.width * 0.4, bb.maxY - bb.height * 0.22)
            c.drawRadialGradient(grad([NSColor.white.withAlphaComponent(0.45), NSColor.white.withAlphaComponent(0)], [0, 1]),
                                 startCenter: hc, startRadius: 0, endCenter: hc, endRadius: max(bb.width, bb.height) * 0.38, options: [])
        }
        c.restoreGState()
    }

    /// Little fur strokes (p, direction angle)
    func tufts(_ list: [(CGFloat, CGFloat, CGFloat)], alpha: CGFloat = 0.55) {
        c.setLineCap(.round); c.setLineWidth(0.9)
        c.setStrokeColor(f.deep.withAlphaComponent(alpha).cgColor)
        for (x, y, a) in list {
            let d = pt(cos(a), sin(a)), n = pt(-sin(a), cos(a))
            let p0 = pt(x, y)
            c.move(to: p0); c.addQuadCurve(to: p0 + d * 4, control: p0 + d * 2 + n * 1.3)
        }
        c.strokePath()
    }

    func groundShadow(_ cx: CGFloat, _ rx: CGFloat) {
        guard s.shadow else { return }
        c.saveGState()
        c.translateBy(x: cx, y: 5); c.scaleBy(x: 1, y: 0.14)
        c.drawRadialGradient(grad([NSColor.black.withAlphaComponent(0.26), NSColor.black.withAlphaComponent(0)], [0, 1]),
                             startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: rx, options: [])
        c.restoreGState()
    }

    func leg(_ hip: P, _ foot: P, _ w: CGFloat = 8, far: Bool) {
        let p = CGMutablePath(); p.move(to: hip); p.addLine(to: foot)
        c.setLineCap(.round)
        c.addPath(p); c.setStrokeColor(f.outline.cgColor); c.setLineWidth(w + 2.7); c.strokePath()
        let col = far ? (f.shade.blended(withFraction: 0.25, of: f.deep) ?? f.shade) : (f.base.blended(withFraction: 0.35, of: f.shade) ?? f.base)
        c.addPath(p); c.setStrokeColor(col.cgColor); c.setLineWidth(w); c.strokePath()
        paw(foot, w, far: far)
    }

    func paw(_ at: P, _ w: CGFloat, far: Bool) {
        soft({ g in CGPath(ellipseIn: rect(at.x + 0.8, at.y + 0.3, w * 0.66 + g, w * 0.46 + g), transform: nil) },
             tone: far ? 0.5 : 0, sheen: false)
        c.setStrokeColor(f.deep.withAlphaComponent(0.7).cgColor); c.setLineWidth(0.7); c.setLineCap(.round)
        for dx in [CGFloat(1.6), 3.6] {
            c.move(to: pt(at.x + dx, at.y - 1.6)); c.addLine(to: pt(at.x + dx, at.y - 0.2))
        }
        c.strokePath()
    }

    /// Big fluffy Persian plume tail along a cubic curve.
    func plume(_ p0: P, _ c1: P, _ c2: P, _ p3: P, _ thick: CGFloat, far: Bool = false) {
        func bez(_ t: CGFloat) -> P {
            let u = 1 - t
            return p0 * (u * u * u) + c1 * (3 * u * u * t) + c2 * (3 * u * t * t) + p3 * (t * t * t)
        }
        soft({ g in
            let path = CGMutablePath()
            let n = 16
            for i in 0...n {
                let t = CGFloat(i) / CGFloat(n)
                let q = bez(t)
                let q2 = bez(min(1, t + 0.02)), q1 = bez(max(0, t - 0.02))
                var d = q2 - q1; let l = max(0.001, d.len); d = d * (1 / l)
                let nrm = pt(-d.y, d.x)
                let r = thick * (0.45 + 0.55 * sin(.pi * min(1, t * 0.86 + 0.04)))
                path.addEllipse(in: rect(q.x, q.y, r * 0.8 + g, r * 0.8 + g))
                let side: CGFloat = i % 2 == 0 ? 1 : -1
                let fr = r * (0.5 + 0.2 * jit(i, 9)) + g
                path.addEllipse(in: rect(q.x + nrm.x * r * 0.42 * side, q.y + nrm.y * r * 0.42 * side, fr, fr))
            }
            return path
        }, tone: far ? 0.3 : 0.05)
    }

    func render() {
        switch s.pose {
        case .stand: stand(low: 0, leap: false, eat: false)
        case .crouch: stand(low: 1, leap: false, eat: false)
        case .leap: stand(low: 0, leap: true, eat: false)
        case .eat: stand(low: 0, leap: false, eat: true)
        case .sit: sit(groom: false)
        case .groom: sit(groom: true)
        case .loaf: loaf()
        case .held: held()
        }
    }

    // MARK: poses
    func stand(low: CGFloat, leap: Bool, eat: Bool) {
        let t = s.time
        let bob: CGFloat = s.walking ? abs(sin(s.walkPhase)) * 1.1 : 0
        let wig: CGFloat = low > 0.5 ? sin(t * 22) * 1.4 : 0
        let by = 28 - low * 6 + bob
        let bx: CGFloat = 46 + wig
        let hipY = by - 5
        if !leap { groundShadow(48, 34) }
        let sway = sin(s.tailPhase) * 5
        if leap {
            plume(pt(bx - 20, by + 3), pt(bx - 30, by + 5), pt(bx - 37, by + 8), pt(bx - 42, by + 10 + sway * 0.3), 7.5)
        } else if low > 0.5 {
            plume(pt(bx - 20, by + 2), pt(bx - 30, by), pt(bx - 37, by + 1), pt(bx - 42, by + 4 + sway), 7)
        } else {
            plume(pt(bx - 20, by + 4), pt(bx - 33, by + 8), pt(bx - 36 + sway * 0.5, by + 22), pt(bx - 27 + sway, by + 31), 7.5)
        }
        let legs: [(CGFloat, CGFloat, Bool)] = [(33, .pi, true), (58, 0, true), (38, 0, false), (63, .pi, false)]
        for (x, ph, isFar) in legs {
            let hip = pt(x + wig * 0.3, hipY)
            var foot: P
            if leap {
                foot = x < 50 ? pt(x - 9, hipY - 11) : pt(x + 9, hipY - 11)
            } else if s.walking {
                let a = s.walkPhase + ph
                foot = pt(x + sin(a) * 4, 7 + max(0, cos(a)) * 2.5)
            } else {
                foot = pt(x, 7)
            }
            leg(hip, foot, 8, far: isFar)
        }
        soft { g in fluff(bx, by, 25, 13, bump: 3.8, n: 20, seed: 1, g) }
        tufts([(bx - 8, by - 6, -1.9), (bx + 2, by - 8, -1.6), (bx + 11, by - 6, -1.3), (bx - 18, by - 9, -2.0)])
        soft { g in fluff(bx + 19, by + 1, 8, 9, bump: 3, n: 10, seed: 7, g) }
        var hc = pt(bx + 27, by + 13 - low * 3 + bob * 0.4)
        var tilt = s.headTilt
        if eat { hc = pt(bx + 30, by - 1); tilt = -0.22 }
        head(hc, dx: 4, tilt: tilt)
    }

    func sit(groom: Bool) {
        let br = s.breath
        let t = s.time
        groundShadow(46, 28)
        soft { g in fluff(42, 28, 17 + br * 2, 20 + br * 1.5, bump: 3.8, n: 20, seed: 2, g) }
        soft { g in fluff(32, 15, 12, 9.5, bump: 3, n: 11, seed: 4, g) }
        tufts([(27, 12, -2.2), (34, 9, -1.8), (26, 30, -2.4)])
        let flick = sin(s.tailPhase) * 2.5
        plume(pt(30, 12), pt(20, 2), pt(46, 1), pt(66, 8 + flick), 6.5)
        leg(pt(48, 19), pt(48, 8), 7.5, far: true)
        if !groom { leg(pt(55, 19), pt(55, 8), 7.5, far: false) }
        soft { g in fluff(52, 31, 9 + br, 12 + br, bump: 2.8, n: 12, seed: 6, g) }
        tufts([(50, 22, -1.7), (55, 23, -1.4)])
        head(pt(51, 53 + br * 1.5), dx: 4, tilt: groom ? -0.12 : s.headTilt)
        if groom {
            let up = sin(t * 7) * 1.5
            leg(pt(54, 26), pt(58, 40 + up), 7.5, far: false)
            c.setFillColor(f.ear.cgColor); c.fillEllipse(in: rect(59.4, 40.4 + up, 1.4, 1.1))
        }
    }

    func loaf() {
        let br: CGFloat = s.sleeping ? sin(s.time * 1.5) * 0.8 : 0
        groundShadow(46, 36)
        soft { g in fluff(44, 18, 29, 12.5 + br, bump: 3.8, n: 22, seed: 8, g) }
        tufts([(30, 10, -1.9), (40, 8, -1.6), (50, 9, -1.4), (26, 22, -2.6)])
        let flick: CGFloat = s.sleeping ? 0 : sin(s.tailPhase) * 2.5
        plume(pt(18, 13), pt(9, 3), pt(36, 1), pt(56, 7 + flick), 6.5)
        if s.sleeping {
            head(pt(67, 22), dx: 4, tilt: -0.14)
        } else {
            head(pt(69, 26), dx: 4, tilt: s.headTilt)
        }
    }

    func held() {
        let t = s.time
        let kick = sin(t * 14)
        let sw = sin(t * 5) * 6
        plume(pt(50, 22), pt(47, 13), pt(50 + sw * 0.5, 7), pt(50 + sw, 2), 6)
        leg(pt(44, 24), pt(42 + kick * 2, 10), 8, far: true)
        leg(pt(56, 24), pt(58 - kick * 2, 10), 8, far: false)
        soft { g in fluff(50, 33, 14, 17, bump: 3.5, n: 16, seed: 9, g) }
        soft { g in fluff(50, 38, 8, 9, bump: 2.6, n: 10, seed: 6, g) }
        leg(pt(43, 42), pt(38, 31 + kick), 7.5, far: false)
        leg(pt(57, 42), pt(62, 31 - kick), 7.5, far: false)
        head(pt(50, 60), dx: 0, tilt: sin(t * 3) * 0.06)
    }

    // MARK: head
    func head(_ center: P, dx: CGFloat, tilt: CGFloat) {
        c.saveGState()
        c.translateBy(x: center.x, y: center.y)
        c.rotate(by: tilt)
        let ex = dx * 0.3

        // small, rounded, wide-set ears
        for side in [-1.0, 1.0] as [CGFloat] {
            soft({ g in
                let p = CGMutablePath()
                p.move(to: pt(ex + side * (19.5 + g), 4))
                p.addQuadCurve(to: pt(ex + side * 16.5, 20 + g), control: pt(ex + side * (21 + g), 15))
                p.addQuadCurve(to: pt(ex + side * (7 - g), 13), control: pt(ex + side * 11.5, 18.5 + g))
                p.closeSubpath(); return p
            }, sheen: false)
            let i = CGMutablePath()
            i.move(to: pt(ex + side * 17.6, 7))
            i.addQuadCurve(to: pt(ex + side * 16.2, 16.8), control: pt(ex + side * 18.6, 13.5))
            i.addQuadCurve(to: pt(ex + side * 10, 12.5), control: pt(ex + side * 12.2, 15.6))
            i.closeSubpath()
            c.addPath(i); c.setFillColor(f.ear.cgColor); c.fillPath()
            c.setStrokeColor(f.base.withAlphaComponent(0.95).cgColor); c.setLineWidth(0.8); c.setLineCap(.round)
            c.move(to: pt(ex + side * 13.5, 10)); c.addQuadCurve(to: pt(ex + side * 15.4, 15.5), control: pt(ex + side * 13.6, 13.5))
            c.move(to: pt(ex + side * 15.6, 9.5)); c.addQuadCurve(to: pt(ex + side * 16.6, 14), control: pt(ex + side * 16.2, 12))
            c.strokePath()
        }

        // the big fluffy face ruff
        soft { g in fluff(0, -1, 19.5, 16.5, bump: 4, n: 18, seed: 3, g) }
        // lighter inner face for depth
        c.saveGState()
        let fc = pt(dx * 0.6, -0.5)
        c.drawRadialGradient(grad([f.base.withAlphaComponent(0.9), f.base.withAlphaComponent(0)], [0.55, 1]),
                             startCenter: fc, startRadius: 0, endCenter: fc, endRadius: 15, options: [])
        c.restoreGState()
        tufts([(-15, -10, -2.3), (-8, -15, -1.9), (8 + dx * 0.5, -15, -1.3), (15 + dx * 0.3, -10, -0.8)], alpha: 0.45)

        // blush
        c.setFillColor(hex(0xFF8FA8, s.blush * 0.85).cgColor)
        c.fillEllipse(in: rect(dx - 11, -3.6, 3.4, 2))
        c.fillEllipse(in: rect(dx + 11, -3.6, 3.4, 2))

        eye(dx - 7.2, 2.2, eyeStyle.left, outer: -1)
        eye(dx + 7.2, 2.2, eyeStyle.right, outer: 1)

        // muzzle puffs
        for side in [-1.0, 1.0] as [CGFloat] {
            let mp = rect(dx + side * 2.7, -6.2, 3.3, 2.5)
            c.setFillColor(f.base.cgColor); c.fillEllipse(in: mp)
            c.setFillColor(f.deep.withAlphaComponent(0.6).cgColor)
            for (ox, oy) in [(1.4, 0.5), (2.4, -0.4), (1.2, -0.9)] as [(CGFloat, CGFloat)] {
                c.fillEllipse(in: rect(dx + side * (2.7 + ox * 0.6), -6.2 + oy, 0.32, 0.32))
            }
        }

        // mouth
        var m = s.mouth
        if m == .nom { m = sin(s.time * 11) > 0 ? .open : .w }
        c.setLineCap(.round); c.setStrokeColor(f.feature.cgColor); c.setLineWidth(0.95)
        switch m {
        case .w, .nom, .tongue:
            if m == .tongue { c.setFillColor(hex(0xF46F8A).cgColor); c.fillEllipse(in: rect(dx + 0.3, -8.4, 1.3, 1.6)) }
            c.move(to: pt(dx, -4.4)); c.addLine(to: pt(dx, -5.6))
            c.move(to: pt(dx, -5.6)); c.addQuadCurve(to: pt(dx - 2.4, -6.4), control: pt(dx - 0.5, -7.2))
            c.move(to: pt(dx, -5.6)); c.addQuadCurve(to: pt(dx + 2.4, -6.4), control: pt(dx + 0.5, -7.2))
            c.strokePath()
        case .open, .big:
            let big = m == .big
            c.setFillColor(hex(0x8E3B4A).cgColor); c.fillEllipse(in: rect(dx, big ? -8.6 : -7.6, big ? 2.8 : 1.9, big ? 3.6 : 2.3))
            c.setFillColor(hex(0xF46F8A).cgColor); c.fillEllipse(in: rect(dx, big ? -10.6 : -9, big ? 1.9 : 1.2, big ? 1.4 : 0.9))
        }

        // nose (high & small — very Persian)
        let n = CGMutablePath()
        n.move(to: pt(dx - 2.1, -2.3))
        n.addQuadCurve(to: pt(dx + 2.1, -2.3), control: pt(dx, -1.5))
        n.addQuadCurve(to: pt(dx, -4.5), control: pt(dx + 1.4, -3.9))
        n.addQuadCurve(to: pt(dx - 2.1, -2.3), control: pt(dx - 1.4, -3.9))
        c.addPath(n); c.setFillColor(f.nose.cgColor); c.fillPath()
        c.setFillColor(NSColor.white.withAlphaComponent(0.7).cgColor); c.fillEllipse(in: rect(dx - 0.6, -2.6, 0.6, 0.35))

        // long silky whiskers
        c.setStrokeColor(f.outline.withAlphaComponent(0.55).cgColor); c.setLineWidth(0.55)
        for side in [-1.0, 1.0] as [CGFloat] {
            for (endY, bend) in [(-2.0, 1.4), (-5.0, 0.6), (-8.0, -0.4)] as [(CGFloat, CGFloat)] {
                let a = pt(dx + side * 5.5, -5.6)
                let b = pt(dx + side * 23, endY)
                c.move(to: a); c.addQuadCurve(to: b, control: pt(dx + side * 14, -5.6 + bend + (endY + 5) * 0.3))
            }
        }
        c.strokePath()

        accessory(dx: dx, ex: ex)
        c.restoreGState()
    }

    func eye(_ x: CGFloat, _ y: CGFloat, _ col: (NSColor, NSColor), outer: CGFloat) {
        c.setLineCap(.round)
        c.setStrokeColor(f.feature.cgColor)
        switch s.eyes {
        case .open, .wide:
            let wide = s.eyes == .wide
            let r: CGFloat = wide ? 5.0 : 4.5
            c.setFillColor(f.feature.cgColor); c.fillEllipse(in: rect(x, y, r + 0.75, r + 0.8))
            c.saveGState()
            c.addEllipse(in: rect(x, y, r, r)); c.clip()
            let gc = pt(x, y - r * 0.45)
            c.drawRadialGradient(grad([col.0, col.0, col.1], [0, 0.3, 1]), startCenter: gc, startRadius: 0,
                                 endCenter: pt(x, y), endRadius: r * 1.25, options: [.drawsAfterEndLocation])
            // iris ring + lid shadow
            c.setStrokeColor(col.1.withAlphaComponent(0.8).cgColor); c.setLineWidth(0.8)
            c.strokeEllipse(in: rect(x, y, r - 0.4, r - 0.4))
            c.setFillColor(NSColor.black.withAlphaComponent(0.22).cgColor)
            c.fillEllipse(in: rect(x, y + r * 1.05, r * 1.3, r * 0.55))
            let px = x + s.look.x * 1.1, py = y + s.look.y * 0.8
            c.setFillColor(hex(0x1A1420).cgColor)
            c.fillEllipse(in: rect(px, py, r * (wide ? 0.62 : 0.5), r * (wide ? 0.66 : 0.62)))
            c.restoreGState()
            c.setFillColor(NSColor.white.cgColor)
            c.fillEllipse(in: rect(px + r * 0.33, py + r * 0.36, r * 0.3, r * 0.3))
            c.fillEllipse(in: rect(px - r * 0.36, py - r * 0.38, r * 0.14, r * 0.14))
            if wide { c.fillEllipse(in: rect(px - r * 0.3, py + r * 0.42, r * 0.12, r * 0.12)) }
            // lash flick
            c.setStrokeColor(f.feature.cgColor); c.setLineWidth(1.1)
            c.move(to: pt(x + outer * (r + 0.3), y + r * 0.45)); c.addLine(to: pt(x + outer * (r + 1.9), y + r * 0.85))
            c.strokePath()
        case .closed:
            c.setLineWidth(1.4)
            c.move(to: pt(x - 4.2, y)); c.addQuadCurve(to: pt(x + 4.2, y), control: pt(x, y - 2.6))
            c.move(to: pt(x + outer * 4.2, y)); c.addLine(to: pt(x + outer * 5.6, y + 0.9))
            c.strokePath()
        case .happy:
            c.setLineWidth(1.5)
            c.move(to: pt(x - 3.8, y - 1.3)); c.addQuadCurve(to: pt(x + 3.8, y - 1.3), control: pt(x, y + 4.2))
            c.strokePath()
        case .sleep:
            c.setLineWidth(1.4)
            c.move(to: pt(x - 4, y + 0.4)); c.addQuadCurve(to: pt(x + 4, y + 0.4), control: pt(x, y - 3))
            c.strokePath()
            c.setLineWidth(0.8)
            for k in [-2.0, 0.0, 2.0] as [CGFloat] {
                let bx = x + k, byy = y - 1.25 + abs(k) * 0.3
                c.move(to: pt(bx, byy)); c.addLine(to: pt(bx + k * 0.25, byy - 1.3))
            }
            c.strokePath()
        }
    }

    func accessory(dx: CGFloat, ex: CGFloat) {
        switch acc {
        case 0: // pink bow by the right ear
            let b = pt(ex + 10.5, 14.5)
            let pink = hex(0xFF8DB3), dark = hex(0xD94A7A)
            c.setLineJoin(.round)
            for side in [-1.0, 1.0] as [CGFloat] {
                let lp = CGMutablePath()
                lp.move(to: b)
                lp.addCurve(to: b, control1: b + pt(side * 7.5, 5.5), control2: b + pt(side * 7.5, -4.5))
                c.addPath(lp); c.setFillColor(pink.cgColor); c.fillPath()
                c.addPath(lp); c.setStrokeColor(dark.cgColor); c.setLineWidth(0.9); c.strokePath()
                let tail = CGMutablePath()
                tail.move(to: b); tail.addLine(to: b + pt(side * 2.8, -5.5)); tail.addLine(to: b + pt(side * 1.2, -5)); tail.closeSubpath()
                c.addPath(tail); c.setFillColor(pink.cgColor); c.fillPath()
                c.addPath(tail); c.setStrokeColor(dark.cgColor); c.strokePath()
                c.setStrokeColor(NSColor.white.withAlphaComponent(0.7).cgColor); c.setLineWidth(0.7)
                c.move(to: b + pt(side * 2.5, 2)); c.addQuadCurve(to: b + pt(side * 5, 1.6), control: b + pt(side * 4, 2.8)); c.strokePath()
            }
            c.setFillColor(dark.cgColor); c.fillEllipse(in: rect(b.x, b.y, 1.7, 1.7))
            c.setFillColor(pink.cgColor); c.fillEllipse(in: rect(b.x, b.y + 0.2, 1.1, 1.1))
        case 1: // bell collar
            let band = CGMutablePath()
            band.move(to: pt(-13, -14.5)); band.addQuadCurve(to: pt(13, -14.5), control: pt(0, -20))
            c.setLineCap(.round)
            c.addPath(band); c.setStrokeColor(hex(0xB8325E).cgColor); c.setLineWidth(3.8); c.strokePath()
            c.addPath(band); c.setStrokeColor(hex(0xF0628E).cgColor); c.setLineWidth(2.4); c.strokePath()
            let bc = pt(dx * 0.4, -18.6)
            c.saveGState()
            c.addEllipse(in: rect(bc.x, bc.y, 2.7, 2.7)); c.clip()
            c.drawRadialGradient(grad([hex(0xFFF1B0), hex(0xF5C64A), hex(0xC99312)], [0, 0.45, 1]),
                                 startCenter: bc + pt(-0.9, 0.9), startRadius: 0, endCenter: bc, endRadius: 3, options: [])
            c.restoreGState()
            c.setStrokeColor(hex(0x9A6E0C).cgColor); c.setLineWidth(0.7)
            c.strokeEllipse(in: rect(bc.x, bc.y, 2.7, 2.7))
            c.move(to: bc + pt(0, -0.6)); c.addLine(to: bc + pt(0, -2.4)); c.strokePath()
            c.setFillColor(hex(0x7A560A).cgColor); c.fillEllipse(in: rect(bc.x, bc.y - 0.4, 0.6, 0.6))
        case 2: // little flower
            let fcen = pt(ex + 11.5, 13.5)
            for k in 0..<5 {
                let a = CGFloat(k) / 5 * 2 * .pi + 0.3
                let pc = fcen + pt(cos(a) * 2.4, sin(a) * 2.4)
                c.setFillColor(hex(0xFFB8D0).cgColor); c.fillEllipse(in: rect(pc.x, pc.y, 2, 2))
                c.setStrokeColor(hex(0xE07AA0).cgColor); c.setLineWidth(0.5); c.strokeEllipse(in: rect(pc.x, pc.y, 2, 2))
            }
            c.setFillColor(hex(0xFFD45C).cgColor); c.fillEllipse(in: rect(fcen.x, fcen.y, 1.5, 1.5))
        default: break
        }
    }
}


// MARK: - Sounds (synthesized, no files)

final class SoundBox {
    private let engine = AVAudioEngine()
    private let sfx = AVAudioPlayerNode()
    private let purrNode = AVAudioPlayerNode()
    private let fmt = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var meows: [AVAudioPCMBuffer] = []
    private var trillBuf: AVAudioPCMBuffer?
    private var purrBuf: AVAudioPCMBuffer?
    private var ready = false
    private var lastUse = 0.0
    private(set) var purring = false
    var enabled = true { didSet { if !enabled { purr(false) } } }

    init() {
        engine.attach(sfx); engine.attach(purrNode)
        engine.connect(sfx, to: engine.mainMixerNode, format: fmt)
        engine.connect(purrNode, to: engine.mainMixerNode, format: fmt)
        engine.mainMixerNode.outputVolume = 0.75
        meows = [makeMeow(0.42, 520, 820, 430), makeMeow(0.30, 640, 920, 700), makeMeow(0.5, 470, 760, 380)]
        trillBuf = makeTrill()
        purrBuf = makePurr()
        engine.prepare()
        ready = true
    }

    private func buf(_ n: Int) -> AVAudioPCMBuffer {
        let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n))!
        b.frameLength = AVAudioFrameCount(n)
        return b
    }
    private func makeMeow(_ dur: Double, _ f0: Double, _ f1: Double, _ f2: Double) -> AVAudioPCMBuffer {
        let sr = 44100.0, n = Int(dur * sr), b = buf(n), d = b.floatChannelData![0]
        var ph = 0.0
        for i in 0..<n {
            let t = Double(i) / sr, u = t / dur
            let f = u < 0.3 ? f0 + (f1 - f0) * (u / 0.3) : f1 + (f2 - f1) * ((u - 0.3) / 0.7)
            ph += 2 * .pi * f * (1 + 0.012 * sin(2 * .pi * 5.5 * t)) / sr
            let br = sin(.pi * min(1, u * 1.1))
            var s = sin(ph) + 0.55 * br * sin(2 * ph) + 0.3 * br * sin(3 * ph) + 0.12 * br * sin(4 * ph)
            let a = min(1, t / 0.04), r = min(1, (dur - t) / (dur * 0.35))
            s *= a * r * r * 0.12
            d[i] = Float(s)
        }
        return b
    }
    private func makeTrill() -> AVAudioPCMBuffer {
        let dur = 0.28, sr = 44100.0, n = Int(dur * sr), b = buf(n), d = b.floatChannelData![0]
        var ph = 0.0
        for i in 0..<n {
            let t = Double(i) / sr, u = t / dur
            ph += 2 * .pi * (420 + 240 * u) / sr
            var s = sin(ph) + 0.4 * sin(2 * ph) + 0.15 * sin(3 * ph)
            s *= (0.55 + 0.45 * sin(2 * .pi * 28 * t))
            s *= min(1, t / 0.03) * min(1, (dur - t) / 0.1) * 0.13
            d[i] = Float(s)
        }
        return b
    }
    private func makePurr() -> AVAudioPCMBuffer {
        // 2 s seamless loop: low-passed noise pulsed at 25 Hz, with a slow breathing swell
        let dur = 2.0, sr = 44100.0, n = Int(dur * sr), b = buf(n), d = b.floatChannelData![0]
        var y = 0.0, y2 = 0.0
        let a = 1 - exp(-2 * .pi * 380 / sr)
        for i in 0..<n {
            let t = Double(i) / sr
            y += a * (Double.random(in: -1...1) - y)
            y2 += a * (y - y2)
            let pulse = pow(sin(.pi * 25 * t), 2)
            let breath = 0.55 + 0.45 * sin(.pi * t)
            d[i] = Float(y2 * 3.2 * pulse * breath)
        }
        return b
    }

    private func run() -> Bool {
        guard ready else { return false }
        if !engine.isRunning { do { try engine.start() } catch { return false } }
        lastUse = CACurrentMediaTime()
        return true
    }
    func meow() {
        guard enabled, run(), let b = meows.randomElement() else { return }
        sfx.scheduleBuffer(b, at: nil, options: .interrupts, completionHandler: nil); sfx.play()
    }
    func trill() {
        guard enabled, run(), let b = trillBuf else { return }
        sfx.scheduleBuffer(b, at: nil, options: .interrupts, completionHandler: nil); sfx.play()
    }
    func purr(_ on: Bool) {
        if on {
            guard enabled, !purring, run(), let b = purrBuf else { return }
            purrNode.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil)
            purrNode.play(); purring = true
        } else if purring {
            purrNode.stop(); purring = false; lastUse = CACurrentMediaTime()
        }
    }
    func idle() {
        if ready && engine.isRunning && !purring && CACurrentMediaTime() - lastUse > 5 {
            sfx.stop(); engine.pause()
        }
    }
}

// MARK: - Settings

enum Settings {
    static let d = UserDefaults.standard
    static let sizes: [(String, CGFloat)] = [("Tiny", 42), ("Small", 56), ("Medium", 76)]
    static func register() {
        d.register(defaults: ["coat": 0, "eyes": 0, "accessory": 0, "size": 1, "sound": true, "playful": true, "reminders": true, "firstRun": true])
    }
    static var coat: Int { get { max(0, min(coats.count - 1, d.integer(forKey: "coat"))) } set { d.set(newValue, forKey: "coat") } }
    static var eyes: Int { get { max(0, min(eyeStyles.count - 1, d.integer(forKey: "eyes"))) } set { d.set(newValue, forKey: "eyes") } }
    static var accessory: Int { get { max(0, min(accessoryNames.count - 1, d.integer(forKey: "accessory"))) } set { d.set(newValue, forKey: "accessory") } }
    static var size: Int { get { max(0, min(sizes.count - 1, d.integer(forKey: "size"))) } set { d.set(newValue, forKey: "size") } }
    static var sound: Bool { get { d.bool(forKey: "sound") } set { d.set(newValue, forKey: "sound") } }
    static var playful: Bool { get { d.bool(forKey: "playful") } set { d.set(newValue, forKey: "playful") } }
    static var reminders: Bool { get { d.bool(forKey: "reminders") } set { d.set(newValue, forKey: "reminders") } }
    static var firstRun: Bool { get { d.bool(forKey: "firstRun") } set { d.set(newValue, forKey: "firstRun") } }
    static var today: String { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date()) }
    static var petsToday: Int {
        get { d.string(forKey: "petsDay") == today ? d.integer(forKey: "pets") : 0 }
        set { d.set(today, forKey: "petsDay"); d.set(newValue, forKey: "pets") }
    }
}

// MARK: - Windows & views

final class PetPanel: NSPanel {
    init(_ r: NSRect) {
        super.init(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        acceptsMouseMovedEvents = true
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class CatView: NSView {
    weak var pet: Pet?
    private var downAt = P.zero
    private var dragging = false
    private var lastMove: P?
    private var area: NSTrackingArea?

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(a); area = a
    }
    override func mouseEntered(with e: NSEvent) { lastMove = NSEvent.mouseLocation }
    override func mouseExited(with e: NSEvent) { lastMove = nil }
    override func mouseMoved(with e: NSEvent) {
        let m = NSEvent.mouseLocation
        if let l = lastMove { pet?.petMove((m - l).len) }
        lastMove = m
    }
    override func mouseDown(with e: NSEvent) {
        downAt = NSEvent.mouseLocation; dragging = false
        pet?.grabStart(downAt)
    }
    override func mouseDragged(with e: NSEvent) {
        let m = NSEvent.mouseLocation
        if !dragging && (m - downAt).len > 3 { dragging = true; pet?.beginHold() }
        if dragging { pet?.holdMove(m) }
    }
    override func mouseUp(with e: NSEvent) {
        if dragging { dragging = false; pet?.drop() } else { pet?.clicked(e.clickCount) }
    }
    override func rightMouseDown(with e: NSEvent) {
        guard let pet = pet else { return }
        let m = NSMenu(); pet.populate(m)
        NSMenu.popUpContextMenu(m, with: e, for: self)
    }
    override var wantsUpdateLayer: Bool { true }
    /// Rasterize the cat straight into a small bitmap and hand it to the layer (much cheaper than display lists).
    private var cache: [String: CGImage] = [:]
    private var lastKey = ""

    /// Snap animation values to small steps so frames repeat and can be cached.
    private func quantize(_ s: inout RenderState) -> String? {
        func q(_ v: CGFloat, _ step: CGFloat) -> CGFloat { (v / step).rounded() * step }
        let tau = 2 * CGFloat.pi
        s.walkPhase = q(s.walkPhase.truncatingRemainder(dividingBy: tau), tau / 12)
        s.tailPhase = q(s.tailPhase.truncatingRemainder(dividingBy: tau), tau / 24)
        s.look = pt(q(s.look.x, 0.25), q(s.look.y, 0.25))
        s.breath = q(s.breath, 0.04)
        s.headTilt = q(s.headTilt, 0.02)
        var timeKey: CGFloat = 0
        if s.sleeping {
            let period = tau / 1.5
            s.time = q(s.time.truncatingRemainder(dividingBy: period), period / 20); timeKey = s.time
        } else if [.held, .crouch, .groom].contains(s.pose) || s.mouth == .nom {
            return nil  // fast, short-lived animations: draw fresh
        }
        return "\(Settings.coat)|\(Settings.eyes)|\(Settings.accessory)|\(Int(bounds.width))|\(s.pose)|\(s.eyes)|\(s.mouth)|\(s.walking)|\(s.walkPhase)|\(s.tailPhase)|\(s.facingRight)|\(s.look.x),\(s.look.y)|\(s.breath)|\(s.blush)|\(s.headTilt)|\(s.sleeping)|\(s.shadow)|\(timeKey)"
    }

    func render() {
        guard let pet = pet else { return }
        if !wantsLayer { wantsLayer = true; layerContentsRedrawPolicy = .never }
        var st = pet.renderState()
        let key = quantize(&st)
        if let key = key {
            if key == lastKey { return }
            lastKey = key
            if let img = cache[key] { show(img); return }
        } else { lastKey = "" }
        guard let img = rasterize(st) else { return }
        if let key = key {
            if cache.count > 600 { cache.removeAll(keepingCapacity: true) }
            cache[key] = img
        }
        show(img)
    }

    private func show(_ img: CGImage) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        layer?.contents = img
        layer?.contentsGravity = .resize
        CATransaction.commit()
    }

    private func rasterize(_ st: RenderState) -> CGImage? {
        let scale = window?.backingScaleFactor ?? 2
        let w = Int(bounds.width * scale), h = Int(bounds.height * scale)
        guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.scaleBy(x: scale, y: scale)
        CatArt.draw(c, size: bounds.width, state: st, coat: coats[Settings.coat], eyes: eyeStyles[Settings.eyes], accessory: Settings.accessory)
        return c.makeImage()
    }
}

final class FXView: NSView {
    weak var pet: Pet?
    override var isOpaque: Bool { false }
    override func draw(_ r: NSRect) {
        guard let pet = pet, let c = NSGraphicsContext.current?.cgContext, let w = window else { return }
        pet.drawFX(c, origin: w.frame.origin, size: bounds.size)
    }
}

// MARK: - FX data

struct Particle {
    enum K { case heart, z, dust, sparkle }
    var k: K
    var p: P
    var v: P
    var life: Double
    var maxLife: Double
    var size: CGFloat
    var seed: CGFloat = rndf(0, 6.28)
}
struct Bubble { var text: String; var t0: Double; var until: Double }
struct Bowl { var p: P; var food: CGFloat = 1; var alpha: CGFloat = 0; var leaving = false; var distracted = 0.0 }
struct Yarn { var p: P; var v: P; var r: CGFloat; var rot: CGFloat = 0; var until: Double; var alpha: CGFloat = 0
              var cool: Double = 0; var trail: [P] = [] }

enum Act { case idle, walk, sit, loaf, sleep, groom, yawn, held, plopped, petted, content, crouch, pounce, hop, eat, curious, boop }
enum Goal { case wander, bowl, yarn, laser, cursor, zoom(Int) }

func heartPath(_ cx: CGFloat, _ cy: CGFloat, _ s: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.move(to: pt(cx, cy - 0.45 * s))
    p.addCurve(to: pt(cx - 0.5 * s, cy + 0.15 * s), control1: pt(cx - 0.15 * s, cy - 0.22 * s), control2: pt(cx - 0.5 * s, cy - 0.08 * s))
    p.addArc(center: pt(cx - 0.25 * s, cy + 0.15 * s), radius: 0.25 * s, startAngle: .pi, endAngle: 0, clockwise: true)
    p.addArc(center: pt(cx + 0.25 * s, cy + 0.15 * s), radius: 0.25 * s, startAngle: .pi, endAngle: 0, clockwise: true)
    p.addCurve(to: pt(cx, cy - 0.45 * s), control1: pt(cx + 0.5 * s, cy - 0.08 * s), control2: pt(cx + 0.15 * s, cy - 0.22 * s))
    p.closeSubpath()
    return p
}

// MARK: - The cat

final class Pet: NSObject, NSMenuDelegate {
    var catWin: PetPanel!
    var catView: CatView!
    var fxWin: PetPanel!
    var fxView: FXView!
    var statusItem: NSStatusItem!
    let sound = SoundBox()
    var timer: Timer?
    var lastTick = CACurrentMediaTime()

    var S: CGFloat { Settings.sizes[Settings.size].1 }
    var k: CGFloat { S / 56 }

    // cat state
    var pos = P.zero
    var facingRight = true
    var act: Act = .sit
    var actT = 0.0, actDur = 4.0
    var target = P.zero
    var speed: CGFloat = 40
    var goal: Goal = .wander
    var walkPhase: CGFloat = 0, tailPhase: CGFloat = 0
    var time = 0.0
    var blinkUntil = 0.0, nextBlink = 2.0
    var mouthUntil = 0.0
    var jumpY: CGFloat = 0, jumpFrom = P.zero, jumpTo = P.zero, jumpH: CGFloat = 0
    var hopReturn: Act = .sit, hopReturnDur = 3.0
    var pendingPounce: P?
    var awakeFor = 0.0
    var grabOffset = P.zero
    var petAccum: CGFloat = 0, lastPetT = -10.0, petStart = 0.0, petting = false, heartT = 0.0, praised = false
    var zT = 0.0
    var nextCuriosity = 5.0, lastPounce = -100.0
    var mouse = P.zero, mouseSpeed: CGFloat = 0
    var stayPut = false
    var clickTimes: [Double] = []

    // modes & fx
    var bowl: Bowl?
    var yarn: Yarn?
    var laserUntil = 0.0, laserWasOn = false
    var breatheStart: Double?
    var particles: [Particle] = []
    var bubble: Bubble?
    var nextReminder = 0.0
    var hiddenUntil: Date?
    var fxWasDrawn = false

    var laserOn: Bool { time < laserUntil }
    var busyMode: Bool { bowl != nil || yarn != nil || laserOn || breatheStart != nil }

    // MARK: setup
    func start() {
        let scr = NSScreen.main ?? NSScreen.screens[0]
        let v = scr.visibleFrame
        pos = pt(v.maxX - 220, v.minY + 4)
        mouse = NSEvent.mouseLocation
        nextReminder = rnd(45, 70) * 60
        sound.enabled = Settings.sound

        fxWin = PetPanel(scr.frame)
        fxWin.ignoresMouseEvents = true
        fxWin.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
        fxView = FXView(frame: NSRect(origin: .zero, size: scr.frame.size))
        fxView.pet = self
        fxView.autoresizingMask = [.width, .height]
        fxWin.contentView = fxView
        fxWin.orderFrontRegardless()

        catWin = PetPanel(NSRect(x: 0, y: 0, width: S, height: S * 0.9))
        catView = CatView(frame: NSRect(x: 0, y: 0, width: S, height: S * 0.9))
        catView.pet = self
        catView.autoresizingMask = [.width, .height]
        catWin.contentView = catView
        layout()
        catWin.orderFrontRegardless()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = statusItem.button {
            let img = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "Mochi")
            img?.isTemplate = true
            b.image = img
        }
        let menu = NSMenu(); menu.delegate = self
        statusItem.menu = menu

        go(.sit, 4)
        if Settings.firstRun {
            Settings.firstRun = false
            say("hi! I'm Mochi ♡  right-click me", 6)
        } else {
            say(["hi again ♡", "mrrp!", "*stretches*"].randomElement()!, 3)
        }
        sound.trill()

        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: helpers
    func screenFor(_ p: P) -> NSScreen {
        NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(p) } ?? NSScreen.main ?? NSScreen.screens[0]
    }
    func bounds() -> CGRect {
        let v = screenFor(pos).visibleFrame
        return CGRect(x: v.minX + S * 0.5, y: v.minY + 2, width: max(10, v.width - S), height: max(10, v.height - S * 0.95))
    }
    func clamp(_ p: P) -> P {
        let b = bounds()
        return pt(min(max(p.x, b.minX), b.maxX), min(max(p.y, b.minY), b.maxY))
    }
    func go(_ a: Act, _ dur: Double) { act = a; actT = 0; actDur = dur; jumpY = 0 }
    func walk(to p: P, speed sp: CGFloat, goal g: Goal) {
        target = clamp(p); speed = sp; goal = g
        if act != .walk { go(.walk, 9999) }
    }
    func face(_ p: P) { if abs(p.x - pos.x) > 2 { facingRight = p.x > pos.x } }
    func say(_ text: String, _ dur: Double = 2.4) { bubble = Bubble(text: text, t0: time, until: time + dur) }
    var headPoint: P { pos + pt((facingRight ? 0.22 : -0.22) * S, S * 0.5) }

    func spawnHearts(_ n: Int) {
        for _ in 0..<n {
            particles.append(Particle(k: .heart, p: headPoint + pt(rndf(-0.2, 0.2) * S, S * 0.2),
                                      v: pt(rndf(-12, 12), rndf(28, 42)), life: 1.7, maxLife: 1.7, size: S * rndf(0.14, 0.2)))
        }
    }
    func spawnDust() {
        for i in 0..<6 {
            let dir: CGFloat = i % 2 == 0 ? 1 : -1
            particles.append(Particle(k: .dust, p: pos + pt(dir * rndf(0.1, 0.3) * S, 2),
                                      v: pt(dir * rndf(18, 40), rndf(4, 14)), life: 0.6, maxLife: 0.6, size: S * rndf(0.05, 0.09)))
        }
    }
    func spawnSparkles(_ n: Int) {
        for _ in 0..<n {
            particles.append(Particle(k: .sparkle, p: pos + pt(rndf(-0.5, 0.5) * S, rndf(0.1, 0.9) * S),
                                      v: pt(rndf(-8, 8), rndf(8, 22)), life: 1.2, maxLife: 1.2, size: S * rndf(0.07, 0.12)))
        }
    }

    // MARK: tick
    func tick() {
        let now = CACurrentMediaTime()
        let dt = min(0.1, now - lastTick)
        lastTick = now
        time += dt
        actT += dt
        sound.idle()

        let m = NSEvent.mouseLocation
        let inst = (m - mouse).len / CGFloat(max(dt, 0.001))
        mouseSpeed = mouseSpeed * 0.7 + inst * 0.3
        mouse = m

        if let h = hiddenUntil {
            if Date() >= h { unhide() } else { return }
        }
        if !NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -40, dy: -40).contains(pos) }) {
            pos = clamp(pt((NSScreen.main ?? NSScreen.screens[0]).visibleFrame.midX, 0))
        }

        if time > nextBlink { blinkUntil = time + 0.14; nextBlink = time + rnd(2.5, 6) }
        let tailSpeed: CGFloat
        switch act {
        case .sleep: tailSpeed = 0.5
        case .walk: tailSpeed = 3.2
        case .crouch: tailSpeed = 9
        case .petted, .content: tailSpeed = 1.1
        default: tailSpeed = laserOn || yarn != nil ? 5 : 1.7
        }
        tailPhase += CGFloat(dt) * tailSpeed
        if act == .sleep { awakeFor = max(0, awakeFor - dt * 8) } else { awakeFor += dt }

        // petting
        petAccum *= CGFloat(exp(-dt * 1.8))
        if petting {
            if time - lastPetT > 1.0 { endPet() }
            heartT -= dt
            if heartT <= 0 { spawnHearts(1); heartT = 0.42 }
            if !praised && time - petStart > 9 { praised = true; say(["best hooman ♡", "don't stop~", "prrrrrrr ♡"].randomElement()!, 2.5) }
        }

        switch act {
        case .walk: stepWalk(dt)
        case .pounce:
            let u = CGFloat(min(1, actT / actDur))
            pos = lerp(jumpFrom, jumpTo, u)
            jumpY = sin(.pi * u) * jumpH
            if u >= 1 { jumpY = 0; landed() }
        case .hop:
            let u = CGFloat(min(1, actT / actDur))
            jumpY = sin(.pi * u) * S * 0.22
            if u >= 1 { go(hopReturn, hopReturnDur) }
        case .held: break
        default:
            if actT >= actDur { actFinished() }
        }

        updateBowl(dt)
        updateYarn(dt)
        updateLaser()
        updateBreathe()
        curiosity()

        if Settings.reminders && time > nextReminder && act != .held {
            nextReminder = time + rnd(45, 75) * 60
            say(["time for a little stretch? 🙆", "sip some water 💧", "unclench your jaw ♡", "drop your shoulders~",
                 "you're doing great ✨", "deep breath with me?", "blink slowly, like me 😌", "proud of you 🐾",
                 "look at something far away 🌿", "you deserve a snack 🍪"].randomElement()!, 7)
            sound.trill()
        }

        if act == .sleep {
            zT -= dt
            if zT <= 0 {
                zT = 1.4
                particles.append(Particle(k: .z, p: headPoint + pt(facingRight ? 0.1 * S : -0.1 * S, 0.2 * S),
                                          v: pt(facingRight ? 10 : -10, 16), life: 2.2, maxLife: 2.2, size: S * 0.2))
            }
        }

        for i in particles.indices {
            particles[i].life -= dt
            particles[i].p = particles[i].p + particles[i].v * CGFloat(dt)
            if particles[i].k == .heart { particles[i].p.x += sin(CGFloat(time) * 4 + particles[i].seed) * 0.4 }
            if particles[i].k == .dust { particles[i].v = particles[i].v * 0.9 }
        }
        particles.removeAll { $0.life <= 0 }
        if let b = bubble, time > b.until { bubble = nil }

        layout()
    }

    func layout() {
        let S = self.S
        let f = NSRect(x: pos.x - S / 2, y: pos.y + jumpY - S * 0.06, width: S, height: S * 0.9)
        if catWin.frame.size != f.size { catWin.setFrame(f, display: false) } else { catWin.setFrameOrigin(f.origin) }
        catView.render()

        let sf = screenFor(pos).frame
        if fxWin.frame != sf { fxWin.setFrame(sf, display: false) }
        let has = !particles.isEmpty || bubble != nil || bowl != nil || yarn != nil || laserOn || breatheStart != nil
        if has || fxWasDrawn { fxView.needsDisplay = true }
        fxWasDrawn = has
    }

    // MARK: movement
    func stepWalk(_ dt: Double) {
        if case .yarn = goal, let y = yarn { target = clamp(yarnPawTarget(y)) }
        if case .laser = goal { target = clamp(laserTarget()) }
        let d = target - pos
        let dist = d.len
        let step = speed * CGFloat(dt)
        if abs(d.x) > 3 { facingRight = d.x > 0 }
        walkPhase += min(26, speed / (S * 0.3) * .pi) * CGFloat(dt)
        if dist <= max(1.5, step) { pos = target; arrived(); return }
        pos = pos + d * (step / dist)
    }

    func arrived() {
        switch goal {
        case .wander: decideNext()
        case .bowl:
            if let b = bowl { face(b.p) }
            go(.eat, 5.5); say("nom nom nom", 2.5)
        case .cursor:
            face(mouse); go(.curious, rnd(5, 8))
            sound.trill(); say(["mrrp?", "hi hooman ♡", "you called?", "pets pls?"].randomElement()!)
        case .zoom(let n):
            if n > 0 { walk(to: randomSpot(min: 120, max: 420), speed: 300 * k, goal: .zoom(n - 1)) }
            else { go(.sit, 5); say("phew…") ; spawnDust() }
        case .yarn, .laser: go(.idle, 0.15)
        }
    }

    func randomSpot(min a: CGFloat, max b: CGFloat) -> P {
        let bb = bounds()
        for _ in 0..<12 {
            let ang = rndf(0, 2 * .pi), dist = rndf(a, b)
            let p = pos + pt(cos(ang) * dist, sin(ang) * dist * 0.7)
            if bb.contains(p) { return p }
        }
        return pt(rndf(bb.minX, bb.maxX), rndf(bb.minY, bb.maxY))
    }

    func wander() { walk(to: randomSpot(min: 80, max: 450), speed: rndf(30, 44) * k, goal: .wander) }

    func decideNext() {
        if breatheStart != nil { go(.sit, 9999); return }
        if let y = yarn, time < y.until { walk(to: yarnPawTarget(y), speed: 150 * k, goal: .yarn); return }
        if laserOn { go(.idle, 0.2); return }
        if stayPut { stayPut = false; wander(); return }
        if awakeFor > 900 && Double.random(in: 0...1) < 0.5 { goToSleep(); return }
        let r = Double.random(in: 0..<100)
        switch r {
        case ..<46: wander()
        case ..<62: go(.sit, rnd(5, 12))
        case ..<72: go(.idle, rnd(2, 5))
        case ..<81: go(.groom, rnd(4, 7))
        case ..<91: go(.loaf, rnd(10, 25))
        case ..<95: go(.yawn, 1.8)
        default: goToSleep()
        }
    }

    func goToSleep() { go(.sleep, rnd(40, 120)); zT = 0.8 }

    func actFinished() {
        switch act {
        case .plopped: go(.sit, rnd(8, 15)); stayPut = true
        case .sleep: go(.yawn, 2.0)
        case .eat:
            bowl?.leaving = true
            spawnHearts(4); go(.groom, 4); say(["yum ♡", "thank u ♡", "*happy loaf noises*"].randomElement()!)
        case .crouch:
            if let p = pendingPounce { pendingPounce = nil; startPounce(to: p) } else { decideNext() }
        case .boop: go(.sit, rnd(3, 6))
        default: decideNext()
        }
    }

    func startPounce(to p: P) {
        jumpFrom = pos; jumpTo = clamp(p)
        let d = (jumpTo - jumpFrom).len
        face(jumpTo)
        jumpH = min(S * 0.8, S * 0.22 + d * 0.12)
        go(.pounce, 0.28 + Double(d) / 900)
        lastPounce = time
    }
    func crouchThenPounce(_ p: P, _ wait: Double) {
        face(p); pendingPounce = p; go(.crouch, wait)
    }
    func landed() {
        spawnDust()
        if laserOn || yarn != nil { go(.idle, 0.15); return }
        go(.sit, rnd(3, 5))
        if Double.random(in: 0...1) < 0.35 { say(["got it!", "hehe", "nailed it"].randomElement()!) }
    }

    // MARK: cursor curiosity
    func curiosity() {
        guard Settings.playful, !busyMode, time > nextCuriosity else { return }
        nextCuriosity = time + 1.0
        var idleish = [Act.idle, .sit, .loaf, .content].contains(act)
        if case .wander = goal, act == .walk { idleish = true }
        guard idleish else { return }
        let d = (mouse - headPoint).len
        if mouseSpeed > 1500 && d < S * 4 && time - lastPounce > 25 && Double.random(in: 0...1) < 0.3 {
            let dir: CGFloat = mouse.x > pos.x ? 1 : -1
            crouchThenPounce(pt(mouse.x - dir * S * 0.7, mouse.y - S * 0.3), 0.9)
            return
        }
        if d < S * 5 && mouseSpeed < 5 && act != .walk && Double.random(in: 0...1) < 0.035 {
            let side: CGFloat = mouse.x > pos.x ? 1 : -1
            walk(to: pt(mouse.x - side * S * 0.7, mouse.y - S * 0.45), speed: 55 * k, goal: .cursor)
            return
        }
        // turn to watch a nearby cursor
        if act != .walk && d < S * 3 && abs(mouse.x - pos.x) > S * 0.5 { face(mouse) }
    }

    // MARK: mouse interactions
    func grabStart(_ m: P) { grabOffset = pos - m }
    func beginHold() {
        if petting { endPet() }
        pendingPounce = nil
        go(.held, 9999)
        say(["!!", "mrow?!", "wheee~", "hey!", "up we go"].randomElement()!, 1.6)
        sound.meow()
    }
    func holdMove(_ m: P) { pos = m + grabOffset }
    func drop() {
        pos = clamp(pos)
        spawnDust()
        go(.plopped, 0.7)
        if Double.random(in: 0...1) < 0.4 { say(["hmph.", "new spot, nice", "ok I'll stay… for now", "*plop*"].randomElement()!) }
    }

    func clicked(_ n: Int) {
        if breatheStart != nil { endBreathe(early: true); return }
        clickTimes.append(time)
        clickTimes.removeAll { time - $0 > 1.6 }
        if clickTimes.count >= 5 { clickTimes.removeAll(); zoomies(); return }
        if act == .sleep { go(.yawn, 1.8); say("mrrw…?"); return }
        if n == 2 {
            // nose boop → slow blink (cat for "I love you")
            go(.boop, 1.6); spawnHearts(2); sound.trill(); say(["*slow blink* ♡", "boop ♡", "mlem"].randomElement()!)
            return
        }
        if n == 1 {
            sound.meow(); mouthUntil = time + 0.45
            say(["meow!", "mrrp?", "nya~", "prrt!", "mew"].randomElement()!, 1.6)
            if [.held, .pounce, .crouch].contains(act) { return }
            hopReturn = (act == .walk || act == .hop) ? .sit : act
            hopReturnDur = rnd(3, 6)
            go(.hop, 0.35)
        }
    }

    func zoomies() {
        say("!!! ZOOMIES !!!", 1.8); sound.meow()
        walk(to: randomSpot(min: 150, max: 420), speed: 300 * k, goal: .zoom(5))
    }

    func petMove(_ d: CGFloat) {
        guard ![.held, .pounce, .hop].contains(act) else { return }
        petAccum += d
        lastPetT = time
        if !petting && petAccum > 110 { startPet() }
    }
    func startPet() {
        petting = true; petStart = time; praised = false; heartT = 0
        sound.purr(true)
        Settings.petsToday += 1
        if act != .sleep { go(.petted, 9999) }
        if Double.random(in: 0...1) < 0.4 { say(["purrr~", "♡", "mrrrr", "more pls", "yesss"].randomElement()!) }
    }
    func endPet() {
        petting = false
        sound.purr(false)
        if act == .petted { go(.content, rnd(5, 9)) }
    }

    // MARK: modes
    @objc func feed() {
        guard bowl == nil else { return }
        if hiddenUntil != nil { unhide() }
        let dir: CGFloat = facingRight ? 1 : -1
        var p = pos + pt(dir * S * 1.6, 0)
        if !bounds().insetBy(dx: S * 0.3, dy: 0).contains(p) { p = pos + pt(-dir * S * 1.6, 0) }
        p = clamp(p)
        bowl = Bowl(p: p)
        let side: CGFloat = p.x > pos.x ? 1 : -1
        if act == .sleep { say("…food?!", 1.6) } else { say("!!", 1.2) }
        sound.meow()
        walk(to: pt(p.x - side * S * 0.32, p.y), speed: 85 * k, goal: .bowl)
    }
    func updateBowl(_ dt: Double) {
        guard var b = bowl else { return }
        if b.leaving {
            b.alpha -= CGFloat(dt) * 1.2
            if b.alpha <= 0 { bowl = nil; return }
        } else {
            b.alpha = min(1, b.alpha + CGFloat(dt) * 3)
            var headingThere = false
            if case .bowl = goal, act == .walk || act == .hop { headingThere = true }
            if act == .eat { b.food = max(0, b.food - CGFloat(dt / 5.5)); b.distracted = 0 }
            else if !headingThere {
                // got distracted (picked up, etc.) — go back for it, or let it fade
                b.distracted += dt
                if b.distracted > 1.5 && act != .held && ![.pounce, .crouch, .plopped].contains(act) {
                    let side: CGFloat = b.p.x > pos.x ? 1 : -1
                    walk(to: pt(b.p.x - side * S * 0.32, b.p.y), speed: 85 * k, goal: .bowl)
                    b.distracted = 0
                }
                if b.distracted > 20 { b.leaving = true }
            }
        }
        bowl = b
    }

    @objc func tossYarn() {
        if hiddenUntil != nil { unhide() }
        let bb = bounds()
        var p = randomSpot(min: S * 2, max: S * 5)
        p = pt(min(max(p.x, bb.minX + 20), bb.maxX - 20), min(max(p.y, bb.minY + 10), bb.maxY - 20))
        let ang = rndf(0, 2 * .pi)
        yarn = Yarn(p: p, v: pt(cos(ang), sin(ang)) * (220 * k), r: S * 0.14, until: time + 25)
        if act == .sleep { say("…!", 1) }
        say(["!!!", "a ball!!", "mine!"].randomElement()!, 1.4); sound.trill()
        walk(to: yarnPawTarget(yarn!), speed: 150 * k, goal: .yarn)
    }
    func yarnPawTarget(_ y: Yarn) -> P {
        let side: CGFloat = y.p.x > pos.x ? 1 : -1
        return pt(y.p.x - side * S * 0.32, y.p.y - y.r)
    }
    func updateYarn(_ dt: Double) {
        guard var y = yarn else { return }
        let fdt = CGFloat(dt)
        let v = screenFor(y.p).visibleFrame
        y.p = y.p + y.v * fdt
        y.v = y.v * CGFloat(exp(-1.3 * dt))
        if y.p.x < v.minX + y.r { y.p.x = v.minX + y.r; y.v.x = abs(y.v.x) * 0.8 }
        if y.p.x > v.maxX - y.r { y.p.x = v.maxX - y.r; y.v.x = -abs(y.v.x) * 0.8 }
        if y.p.y < v.minY + y.r { y.p.y = v.minY + y.r; y.v.y = abs(y.v.y) * 0.8 }
        if y.p.y > v.maxY - S { y.p.y = v.maxY - S; y.v.y = -abs(y.v.y) * 0.8 }
        y.rot -= y.v.x * fdt / max(4, y.r)
        y.cool -= dt
        if Int(time * 30) % 2 == 0 {
            y.trail.insert(y.p, at: 0)
            if y.trail.count > 14 { y.trail.removeLast() }
        }
        if time > y.until {
            y.alpha -= fdt * 1.5
            if y.alpha <= 0 {
                yarn = nil
                if act != .held { go(.content, 10); say("that was fun ♡", 3); spawnHearts(3) }
                return
            }
        } else {
            y.alpha = min(1, y.alpha + fdt * 3)
            if ![.held, .pounce, .hop, .crouch].contains(act) {
                let paw = yarnPawTarget(y)
                let d = (pos - paw).len
                if d < S * 0.22 && y.cool <= 0 {
                    // bat it!
                    let side: CGFloat = y.p.x > pos.x ? 1 : -1
                    facingRight = side > 0
                    let ang = (side > 0 ? 0 : CGFloat.pi) + rndf(-1.1, 1.1)
                    y.v = pt(cos(ang), sin(ang)) * (rndf(260, 480) * k)
                    y.cool = 0.6
                    hopReturn = .idle; hopReturnDur = 0.1
                    go(.hop, 0.3)
                } else if y.v.len < 30 && d > S * 0.7 && d < S * 2.2 && time - lastPounce > 3 && Double.random(in: 0...1) < 0.02 {
                    crouchThenPounce(paw, rnd(0.5, 1.0))
                }
            }
        }
        yarn = y
    }

    @objc func toggleLaser() {
        if hiddenUntil != nil { unhide() }
        if laserOn { laserUntil = 0; return }
        laserUntil = time + 20; laserWasOn = true
        if act == .sleep { go(.idle, 0.3) }
        say("!!! the red dot !!!", 1.6); sound.trill()
    }
    func laserTarget() -> P {
        let side: CGFloat = mouse.x > pos.x ? 1 : -1
        return pt(mouse.x - side * S * 0.3, mouse.y - S * 0.06)
    }
    func updateLaser() {
        if laserOn {
            guard ![.held, .pounce, .hop, .crouch].contains(act) else { return }
            let tgt = clamp(laserTarget())
            let d = (pos - tgt).len
            if d < S * 1.1 && d > S * 0.15 && time - lastPounce > 0.5 {
                crouchThenPounce(tgt, rnd(0.2, 0.7))
            } else if d >= S * 1.1 {
                if act != .walk { walk(to: tgt, speed: 175 * k, goal: .laser) } else { goal = .laser; speed = 175 * k }
            } else if act != .walk {
                face(mouse)
            }
        } else if laserWasOn {
            laserWasOn = false
            if act != .held { go(.sit, 5) }
            say("where'd it go??", 2.5)
        }
    }

    @objc func toggleBreathe() {
        if hiddenUntil != nil { unhide() }
        if breatheStart != nil { endBreathe(early: true); return }
        if petting { endPet() }
        yarn = nil; laserUntil = 0; laserWasOn = false
        breatheStart = time
        go(.sit, 9999)
        say("breathe with me ♡", 3)
    }
    let breathCycle = 14.0, breathCycles = 4.0
    func breathValue() -> (CGFloat, String, Int) {
        guard let s = breatheStart else { return (0, "", 0) }
        let e = time - s
        let ph = e.truncatingRemainder(dividingBy: breathCycle)
        if ph < 4 { return (CGFloat(smooth(ph / 4)), "breathe in…", Int(ceil(4 - ph))) }
        if ph < 8 { return (1, "hold…", Int(ceil(8 - ph))) }
        return (CGFloat(1 - smooth((ph - 8) / 6)), "breathe out…", Int(ceil(14 - ph)))
    }
    func updateBreathe() {
        guard let s = breatheStart else { return }
        if time - s > breathCycle * breathCycles { endBreathe(early: false) }
    }
    func endBreathe(early: Bool) {
        breatheStart = nil
        go(.content, 6)
        say(early ? "ok ♡ anytime" : "feel a little lighter? ♡", 4)
        spawnHearts(early ? 1 : 5); spawnSparkles(early ? 0 : 8)
    }

    @objc func callHere() {
        if hiddenUntil != nil { unhide() }
        let side: CGFloat = mouse.x > pos.x ? 1 : -1
        if act == .sleep { say("mrrw… coming", 1.6) }
        walk(to: pt(mouse.x - side * S * 0.7, mouse.y - S * 0.45), speed: 95 * k, goal: .cursor)
    }
    @objc func toggleNap() {
        if act == .sleep { go(.yawn, 1.8); say("mrrw…?") } else { if petting { endPet() }; goToSleep(); say("goodnight ♡", 2) }
    }
    @objc func hideToggle() {
        if hiddenUntil != nil { unhide(); return }
        hiddenUntil = Date().addingTimeInterval(30 * 60)
        if petting { endPet() }
        catWin.orderOut(nil); fxWin.orderOut(nil)
    }
    func unhide() {
        hiddenUntil = nil
        fxWin.orderFrontRegardless(); catWin.orderFrontRegardless()
        go(.sit, 4); say("I'm back ♡", 2.5); sound.trill()
    }

    // MARK: render state
    func renderState() -> RenderState {
        var r = RenderState()
        r.time = CGFloat(time)
        r.tailPhase = tailPhase
        r.walkPhase = walkPhase
        r.facingRight = facingRight
        switch act {
        case .walk: r.pose = .stand; r.walking = true
        case .idle: r.pose = .stand
        case .loaf, .content: r.pose = .loaf
        case .sleep: r.pose = .loaf; r.sleeping = true
        case .held: r.pose = .held
        case .crouch: r.pose = .crouch
        case .pounce, .hop: r.pose = .leap
        case .eat: r.pose = .eat
        case .groom: r.pose = .groom
        default: r.pose = .sit
        }
        // eyes
        let blinking = time < blinkUntil
        switch act {
        case .sleep: r.eyes = .sleep
        case .petted, .content, .eat, .boop: r.eyes = .happy
        case .plopped, .held: r.eyes = .wide
        case .groom, .yawn: r.eyes = .closed
        case .crouch: r.eyes = .wide
        default: r.eyes = blinking ? .closed : .open
        }
        if petting { r.eyes = act == .sleep ? .sleep : .happy }
        if breatheStart != nil { r.eyes = .sleep }
        // mouth
        if time < mouthUntil { r.mouth = .open }
        else if act == .yawn && actT > 0.3 && actT < 1.5 { r.mouth = .big }
        else if act == .groom { r.mouth = .tongue }
        else if act == .eat { r.mouth = .nom }
        else if act == .held { r.mouth = .open }
        // look at cursor
        let v = mouse - headPoint
        let l = v.len
        if l > 1 { r.look = pt(v.x / l, v.y / l) * min(1, l / (S * 0.8)) }
        if act == .walk { r.look = pt(facingRight ? 0.75 : -0.75, -0.1) }
        r.breath = breathValue().0
        r.blush = petting || act == .boop ? 0.8 : 0.45
        if petting && act != .sleep { r.headTilt = sin(CGFloat(time) * 2) * 0.08 }
        if act == .curious { r.headTilt = 0.14 }
        r.shadow = jumpY < 1
        return r
    }

    // MARK: FX drawing
    func drawFX(_ c: CGContext, origin o: P, size: CGSize) {
        func L(_ p: P) -> P { p - o }
        let S = self.S

        // breathing circle
        if breatheStart != nil {
            let (b, label, count) = breathValue()
            let ctr = L(pos + pt(0, S * 0.42))
            let r = S * (0.75 + 0.95 * b)
            c.setFillColor(hex(0xB9A7F2, 0.10 + 0.08 * b).cgColor)
            c.fillEllipse(in: rect(ctr.x, ctr.y, r, r))
            c.setStrokeColor(hex(0x9C86E8, 0.45).cgColor); c.setLineWidth(2)
            c.strokeEllipse(in: rect(ctr.x, ctr.y, r, r))
            c.setStrokeColor(hex(0x9C86E8, 0.18).cgColor); c.setLineWidth(1)
            c.strokeEllipse(in: rect(ctr.x, ctr.y, S * 1.72, S * 1.72))
            let txt = NSAttributedString(string: "\(label) \(count)", attributes: [
                .font: roundedFont(12), .foregroundColor: hex(0x5B4A9E, 0.9)])
            let ts = txt.size()
            var tp = pt(ctr.x - ts.width / 2, ctr.y + S * 1.72 + 6)
            if tp.y + ts.height > size.height - 4 { tp.y = ctr.y - S * 1.72 - ts.height - 6 }
            txt.draw(at: tp)
        }

        // bowl
        if let b = bowl {
            let p = L(b.p)
            let w = S * 0.27, h = S * 0.14
            c.saveGState(); c.setAlpha(b.alpha)
            if b.food > 0.02 {
                c.setFillColor(hex(0xC9804A).cgColor)
                let mound = h * 0.55 * b.food
                c.fillEllipse(in: rect(p.x, p.y + h, w * 0.8, max(1, mound)))
                c.setFillColor(hex(0xA35F31).cgColor)
                for i in 0..<5 where CGFloat(i) < b.food * 5 {
                    c.fillEllipse(in: rect(p.x - w * 0.5 + CGFloat(i) * w * 0.25, p.y + h + mound * 0.4, S * 0.03, S * 0.025))
                }
            }
            let bowlPath = CGMutablePath()
            bowlPath.move(to: pt(p.x - w, p.y + h))
            bowlPath.addLine(to: pt(p.x + w, p.y + h))
            bowlPath.addQuadCurve(to: pt(p.x + w * 0.65, p.y), control: pt(p.x + w * 0.95, p.y + h * 0.1))
            bowlPath.addLine(to: pt(p.x - w * 0.65, p.y))
            bowlPath.addQuadCurve(to: pt(p.x - w, p.y + h), control: pt(p.x - w * 0.95, p.y + h * 0.1))
            bowlPath.closeSubpath()
            c.addPath(bowlPath); c.setFillColor(hex(0x8EC5E8).cgColor); c.fillPath()
            c.addPath(bowlPath); c.setStrokeColor(hex(0x3F7CA6).cgColor); c.setLineWidth(1.5); c.strokePath()
            // little fish logo
            c.setFillColor(NSColor.white.withAlphaComponent(0.85).cgColor)
            c.fillEllipse(in: rect(p.x, p.y + h * 0.5, w * 0.18, h * 0.18))
            let tail = CGMutablePath()
            tail.move(to: pt(p.x + w * 0.16, p.y + h * 0.5))
            tail.addLine(to: pt(p.x + w * 0.3, p.y + h * 0.68)); tail.addLine(to: pt(p.x + w * 0.3, p.y + h * 0.32)); tail.closeSubpath()
            c.addPath(tail); c.fillPath()
            c.restoreGState()
        }

        // yarn
        if let y = yarn {
            c.saveGState(); c.setAlpha(y.alpha)
            if y.trail.count > 2 {
                let tp = CGMutablePath()
                tp.move(to: L(y.trail[0] - pt(0, y.r * 0.6)))
                for (i, q) in y.trail.enumerated().dropFirst() {
                    let wob = sin(CGFloat(i) * 1.3 + CGFloat(time) * 3) * 2
                    tp.addLine(to: L(q - pt(0, y.r * 0.9)) + pt(0, wob))
                }
                c.addPath(tp); c.setStrokeColor(hex(0xD9537E).cgColor); c.setLineWidth(1.3); c.setLineCap(.round); c.strokePath()
            }
            let p = L(y.p)
            c.setFillColor(NSColor.black.withAlphaComponent(0.12).cgColor)
            c.fillEllipse(in: CGRect(x: p.x - y.r, y: p.y - y.r - 2, width: y.r * 2, height: 4))
            c.setFillColor(hex(0xF27BA0).cgColor); c.fillEllipse(in: rect(p.x, p.y, y.r, y.r))
            c.saveGState()
            c.addEllipse(in: rect(p.x, p.y, y.r, y.r)); c.clip()
            c.translateBy(x: p.x, y: p.y); c.rotate(by: y.rot)
            c.setStrokeColor(hex(0xC94572).cgColor); c.setLineWidth(1.2)
            for i in -2...2 {
                let off = CGFloat(i) * y.r * 0.38
                c.move(to: pt(-y.r, off - y.r * 0.3)); c.addQuadCurve(to: pt(y.r, off + y.r * 0.3), control: pt(0, off + y.r * 0.5))
            }
            c.strokePath()
            c.restoreGState()
            c.addEllipse(in: rect(p.x, p.y, y.r, y.r)); c.setStrokeColor(hex(0xA8325A).cgColor); c.setLineWidth(1.4); c.strokePath()
            c.restoreGState()
        }

        // laser dot
        if laserOn {
            let p = L(mouse)
            let pulse = 1 + sin(CGFloat(time) * 12) * 0.15
            c.setFillColor(hex(0xFF2D2D, 0.22).cgColor); c.fillEllipse(in: rect(p.x, p.y, 10 * pulse, 10 * pulse))
            c.setFillColor(hex(0xFF2D2D, 0.95).cgColor); c.fillEllipse(in: rect(p.x, p.y, 3.6, 3.6))
            c.setFillColor(NSColor.white.withAlphaComponent(0.8).cgColor); c.fillEllipse(in: rect(p.x - 0.8, p.y + 0.8, 1, 1))
        }

        // particles
        for q in particles {
            let a = CGFloat(max(0, min(1, q.life / q.maxLife)))
            let p = L(q.p)
            switch q.k {
            case .heart:
                let s = q.size * (0.7 + 0.3 * min(1, (1 - a) * 4))
                c.addPath(heartPath(p.x, p.y, s)); c.setFillColor(hex(0xFF6B9A, a).cgColor); c.fillPath()
            case .z:
                let s = q.size * (0.7 + (1 - a) * 0.6)
                let t = NSAttributedString(string: "z", attributes: [.font: roundedFont(s, .bold), .foregroundColor: hex(0x7D8BB5, a)])
                t.draw(at: p)
            case .dust:
                c.setFillColor(hex(0xBBB2A8, a * 0.7).cgColor)
                let s = q.size * (1.4 - a * 0.4)
                c.fillEllipse(in: rect(p.x, p.y, s, s))
            case .sparkle:
                c.setFillColor(hex(0xFFD45C, a).cgColor)
                let s = q.size * a
                let sp = CGMutablePath()
                sp.move(to: pt(p.x, p.y + s)); sp.addQuadCurve(to: pt(p.x + s, p.y), control: p)
                sp.addQuadCurve(to: pt(p.x, p.y - s), control: p); sp.addQuadCurve(to: pt(p.x - s, p.y), control: p)
                sp.addQuadCurve(to: pt(p.x, p.y + s), control: p)
                c.addPath(sp); c.fillPath()
            }
        }

        // speech bubble
        if let b = bubble {
            let age = time - b.t0, left = b.until - time
            let a = CGFloat(min(1, min(age / 0.15, left / 0.3)))
            let txt = NSAttributedString(string: b.text, attributes: [.font: roundedFont(11), .foregroundColor: hex(0x4A3F55, a)])
            let ts = txt.size()
            let topY: CGFloat
            switch act {
            case .loaf, .sleep, .content: topY = S * 0.62
            case .walk, .idle, .eat, .crouch: topY = S * 0.68
            default: topY = S * 0.84
            }
            var anchor = L(pos + pt(0, topY + jumpY + 6))
            let w = ts.width + 14, h = ts.height + 7
            anchor.x = min(max(anchor.x, w / 2 + 4), size.width - w / 2 - 4)
            var r = CGRect(x: anchor.x - w / 2, y: anchor.y + 6, width: w, height: h)
            if r.maxY > size.height - 2 { r.origin.y = L(pos).y - h - 8 }
            let pop = CGFloat(min(1, age / 0.15))
            c.saveGState()
            c.translateBy(x: r.midX, y: r.minY); c.scaleBy(x: 0.85 + 0.15 * pop, y: 0.85 + 0.15 * pop); c.translateBy(x: -r.midX, y: -r.minY)
            c.setShadow(offset: CGSize(width: 0, height: -1), blur: 4, color: NSColor.black.withAlphaComponent(0.18 * a).cgColor)
            let bp = CGMutablePath()
            bp.addRoundedRect(in: r, cornerWidth: h / 2, cornerHeight: h / 2)
            let tx = min(max(L(pos).x, r.minX + 10), r.maxX - 10)
            bp.move(to: pt(tx - 4, r.minY + 0.5)); bp.addLine(to: pt(tx, r.minY - 5)); bp.addLine(to: pt(tx + 4, r.minY + 0.5))
            c.addPath(bp); c.setFillColor(NSColor.white.withAlphaComponent(0.96 * a).cgColor); c.fillPath()
            c.setShadow(offset: .zero, blur: 0, color: nil)
            txt.draw(at: pt(r.minX + 7, r.minY + 3.5))
            c.restoreGState()
        }
    }

    // MARK: menu
    func menuNeedsUpdate(_ menu: NSMenu) { menu.removeAllItems(); populate(menu) }

    @discardableResult
    func add(_ m: NSMenu, _ title: String, _ sel: Selector?, tag: Int = 0, on: Bool = false, enabled: Bool = true) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        it.target = self; it.tag = tag; it.state = on ? .on : .off; it.isEnabled = enabled
        m.addItem(it); return it
    }

    func populate(_ m: NSMenu) {
        m.autoenablesItems = false
        let pets = Settings.petsToday
        add(m, "Mochi  ·  ♥ \(pets) pet\(pets == 1 ? "" : "s") today", nil, enabled: false)
        m.addItem(.separator())
        add(m, "Feed a treat 🐟", #selector(feed), enabled: bowl == nil)
        add(m, "Toss the yarn ball 🧶", #selector(tossYarn))
        add(m, laserOn ? "Put the laser away" : "Laser pointer 🔴", #selector(toggleLaser))
        add(m, breatheStart == nil ? "Breathe with Mochi (1 min) 🫧" : "End breathing session", #selector(toggleBreathe))
        add(m, "Come here, kitty", #selector(callHere))
        add(m, act == .sleep ? "Wake up" : "Nap time 💤", #selector(toggleNap))
        m.addItem(.separator())

        for (title, names, sel, cur) in [("Coat", coats.map { $0.name }, #selector(setCoat(_:)), Settings.coat),
                                         ("Eyes", eyeStyles.map { $0.name }, #selector(setEyes(_:)), Settings.eyes),
                                         ("Accessory", accessoryNames, #selector(setAccessory(_:)), Settings.accessory)] {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let sub = NSMenu(); sub.autoenablesItems = false
            for (i, n) in names.enumerated() { add(sub, n, sel, tag: i, on: i == cur) }
            item.submenu = sub; m.addItem(item)
        }

        let sizeItem = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        let sm = NSMenu(); sm.autoenablesItems = false
        for (i, s) in Settings.sizes.enumerated() { add(sm, s.0, #selector(setSize(_:)), tag: i, on: i == Settings.size) }
        sizeItem.submenu = sm; m.addItem(sizeItem)

        add(m, "Sounds (meows & purrs)", #selector(toggleSound), on: Settings.sound)
        add(m, "Plays with my cursor", #selector(togglePlayful), on: Settings.playful)
        add(m, "Gentle self-care reminders", #selector(toggleReminders), on: Settings.reminders)
        m.addItem(.separator())
        add(m, hiddenUntil == nil ? "Hide for 30 minutes" : "Bring Mochi back", #selector(hideToggle))
        add(m, "How to play…", #selector(howTo))
        add(m, "Quit Mochi", #selector(quit))
    }

    @objc func setCoat(_ s: NSMenuItem) { Settings.coat = s.tag; spawnSparkles(6); say("new look ✨") }
    @objc func setEyes(_ s: NSMenuItem) { Settings.eyes = s.tag; spawnSparkles(4); say("*blinks* ✨") }
    @objc func setAccessory(_ s: NSMenuItem) { Settings.accessory = s.tag; spawnSparkles(5); say(s.tag == 3 ? "au naturel" : "do I look cute? ♡") }
    @objc func setSize(_ s: NSMenuItem) { Settings.size = s.tag; yarn?.r = S * 0.14; layout() }
    @objc func toggleSound() { Settings.sound.toggle(); sound.enabled = Settings.sound; if Settings.sound { sound.trill() } }
    @objc func togglePlayful() { Settings.playful.toggle() }
    @objc func toggleReminders() { Settings.reminders.toggle() }
    @objc func quit() { sound.purr(false); NSApp.terminate(nil) }
    @objc func howTo() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "How to play with Mochi 🐾"
        a.informativeText = """
        • Drag Mochi anywhere — they'll stay put for a bit, then wander off again.
        • Wiggle your cursor back and forth over Mochi to pet them → purring + hearts.
        • Click: meow + a little hop.
        • Double-click: nose boop → a slow blink (that's cat for "I love you").
        • Click 5 times quickly: ZOOMIES.
        • Flick your cursor fast near Mochi… they may pounce at it.
        • Rest your cursor near Mochi and they might come over to say hi.
        • Their eyes follow your cursor.

        From the paw in the menu bar (or right-click Mochi):
        treats, a yarn ball, a laser pointer, a 1-minute guided breathing session,
        nap time, fur colors, size, sounds, and "Hide for 30 minutes" for meetings.
        """
        a.runModal()
    }
}

// MARK: - Sprite sheet / icon (debug & build helpers)

func renderSprites(_ path: String) {
    let S: CGFloat = 220
    let H = S * 0.9
    var states: [(String, RenderState)] = []
    func st(_ pose: PoseKind, _ eyes: EyeKind = .open, _ mouth: MouthKind = .w, walking: Bool = false, phase: CGFloat = 0,
            sleeping: Bool = false, right: Bool = true) -> RenderState {
        var r = RenderState(); r.pose = pose; r.eyes = eyes; r.mouth = mouth; r.walking = walking; r.walkPhase = phase
        r.sleeping = sleeping; r.facingRight = right; r.look = pt(0.6, 0.3); r.tailPhase = 0.8; r.time = 0.3
        return r
    }
    states = [("stand", st(.stand)), ("walk", st(.stand, walking: true, phase: 0.8)), ("walk L", st(.stand, walking: true, phase: 2.2, right: false)),
              ("sit", st(.sit)), ("loaf", st(.loaf, .happy)), ("sleep", st(.loaf, .sleep, sleeping: true)),
              ("held", st(.held, .wide, .open)), ("crouch", st(.crouch, .wide)), ("leap", st(.leap)),
              ("eat", st(.eat, .happy, .open)), ("groom", st(.groom, .closed, .tongue)), ("yawn", st(.sit, .closed, .big))]
    let cols = 4
    let rows = Int(ceil(Double(states.count) / Double(cols))) 
    let totalRows = rows * 2
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S) * cols, pixelsHigh: Int(H) * totalRows,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = g
    let c = g.cgContext
    c.setFillColor(hex(0xEEF1F5).cgColor); c.fill(CGRect(x: 0, y: 0, width: S * CGFloat(cols), height: H * CGFloat(totalRows)))
    for (i, (_, s)) in states.enumerated() {
        for (fi, (coat, ey, ac)) in [(coats[0], eyeStyles[0], 0), (coats[0], eyeStyles[3], 1)].enumerated() {
            let col = i % cols, row = i / cols + fi * rows
            c.saveGState()
            c.translateBy(x: CGFloat(col) * S, y: CGFloat(totalRows - 1 - row) * H)
            CatArt.draw(c, size: S, state: s, coat: coat, eyes: ey, accessory: fi == 0 ? ac : (i % 2 == 0 ? 1 : 2))
            c.restoreGState()
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}

func renderIcon(_ path: String) {
    let N = 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: N, pixelsHigh: N, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = g
    let c = g.cgContext
    let bg = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
    c.addPath(bg); c.setFillColor(hex(0xEADFF7).cgColor); c.fillPath()
    var r = RenderState(); r.pose = .loaf; r.eyes = .happy; r.blush = 0.7; r.shadow = true
    c.translateBy(x: 112, y: 230)
    CatArt.draw(c, size: 800, state: r, coat: coats[0], eyes: eyeStyles[0], accessory: 0)
    NSGraphicsContext.restoreGraphicsState()
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}

// MARK: - App entry

final class AppDelegate: NSObject, NSApplicationDelegate {
    let pet = Pet()
    func applicationDidFinishLaunching(_ n: Notification) { pet.start() }
}

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--sprites"), i + 1 < args.count { renderSprites(args[i + 1]); exit(0) }
if let i = args.firstIndex(of: "--icon"), i + 1 < args.count { renderIcon(args[i + 1]); exit(0) }

Settings.register()
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
