// 球面さんぽのアイコン（フラットデザイン。次元おりがみのアイコンと同じ下地・色の仲間）：球殻（玉ねぎ）を太い形で。
//   使い方：swift tools/make_icon.swift 出力フォルダ [案の番号]
//   出力：AppIcon-mac-1024.png（Mac：角の丸い四角＋まわりは透明）・AppIcon-ios-1024.png（iPad：四角いっぱい）
import AppKit
import simd

let args = CommandLine.arguments
let outDir = args.count > 1 ? args[1] : "."
let variant = args.count > 2 ? Int(args[2]) ?? 62 : 62                      // 決めたのは 62（手毬：アナ極のまわりに虹の輪を糸で。2026-12-12 ユーザーが選んだ。前は 52・44・42）

func hex(_ h: UInt32, _ a: Double = 1) -> CGColor { CGColor(srgbRed: Double((h >> 16) & 255) / 255, green: Double((h >> 8) & 255) / 255, blue: Double(h & 255) / 255, alpha: a) }
// 外から内へ：紫・水色・緑・黄・赤（次元おりがみの胞の色＋黄）
let shells: [UInt32] = [0x9333ea, 0x38bdf8, 0x10b981, 0xfacc15, 0xf43f5e]
let shellsDark: [UInt32] = [0x6b21a8, 0x0284c7, 0x047857, 0xca8a04, 0xbe123c]

func disc(_ c: CGContext, _ x: Double, _ y: Double, _ r: Double, _ col: CGColor) {
    c.setFillColor(col); c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
}
/// 白い道と彗星（左下から右上へ弧を描いて、頭は丸）
func comet(_ c: CGContext, _ S: Double, _ cx: Double, _ cy: Double, _ R: Double, from a0: Double, to a1: Double, rr: Double) {
    let n = 60
    var pts: [CGPoint] = []
    for i in 0...n { let t = a0 + (a1 - a0) * Double(i) / Double(n); pts.append(CGPoint(x: cx + rr * R * cos(t), y: cy + rr * R * 0.42 * sin(t))) }
    // 尾：先へ行くほど太く
    for i in 0..<n {
        let w = S * (0.004 + 0.022 * pow(Double(i) / Double(n), 1.6))
        c.setStrokeColor(hex(0xffffff, 0.25 + 0.75 * Double(i) / Double(n))); c.setLineWidth(w); c.setLineCap(.round)
        c.move(to: pts[i]); c.addLine(to: pts[i + 1]); c.strokePath()
    }
    let h = pts[n]; disc(c, h.x, h.y, S * 0.034, hex(0xffffff))
}

// アナ星（赤 → 橙 → 黄の殻）とカタ星（紫 → 藍 → 水色の殻）。地図のアナ極・カタ極のまわりの小さな殻と同じ色の進み
let anaRings: [UInt32] = [0xffd21a, 0xff7a1a, 0xff2b2b], kataRings: [UInt32] = [0x38bdf8, 0x6366f1, 0xa855f7]
/// 光る線（太いにじみ＋細い芯）で楕円をなぞる
func glowEllipse(_ c: CGContext, _ r: CGRect, _ col: UInt32, _ w: Double) {
    c.setBlendMode(.screen)
    c.setStrokeColor(hex(col, 0.22)); c.setLineWidth(w * 3.2); c.strokeEllipse(in: r)
    c.setStrokeColor(hex(col, 0.45)); c.setLineWidth(w * 1.8); c.strokeEllipse(in: r)
    c.setBlendMode(.normal)
    c.setStrokeColor(hex(col)); c.setLineWidth(w); c.strokeEllipse(in: r)
}
/// 殻のリングをまとった星：外から内へ、殻ごとに輪と赤道の楕円（球に見えるように）、まん中に 4 本の光の星
func ringedStar(_ c: CGContext, _ S: Double, _ x: Double, _ y: Double, _ R: Double, _ rings: [UInt32], tilt: Double, star: UInt32) {
    let w = S * 0.011
    for (i, col) in rings.enumerated() {
        let r = R * (1 - Double(i) * 0.27)
        glowEllipse(c, CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), col, w)
        c.saveGState(); c.translateBy(x: x, y: y); c.rotate(by: tilt)
        glowEllipse(c, CGRect(x: -r, y: -r * 0.32, width: 2 * r, height: r * 0.64), col, w * 0.75)
        c.restoreGState()
    }
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let g = CGGradient(colorsSpace: cs, colors: [hex(0xffffff), hex(star, 0.9), hex(star, 0.0)] as CFArray, locations: [0, 0.25, 1])!
    c.setBlendMode(.screen); c.drawRadialGradient(g, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: R * 0.55, options: []); c.setBlendMode(.normal)
    let sr = R * 0.5, sw = R * 0.07
    c.setFillColor(hex(0xffffff)); c.beginPath()
    for i in 0..<8 { let t = Double(i) * .pi / 4 + .pi / 2, rr = i % 2 == 0 ? sr : sw; let pt = CGPoint(x: x + rr * cos(t), y: y + rr * sin(t)); if i == 0 { c.move(to: pt) } else { c.addLine(to: pt) } }
    c.closePath(); c.fillPath()
}
func hsl(_ h: Double, _ s: Double, _ l: Double, _ k: Double = 1) -> CGColor {
    let c = (1 - abs(2 * l - 1)) * s, hp = (h.truncatingRemainder(dividingBy: 360)) / 60, x = c * (1 - abs(hp.truncatingRemainder(dividingBy: 2) - 1)), m = l - c / 2
    let (r, g, b): (Double, Double, Double) = hp < 1 ? (c, x, 0) : hp < 2 ? (x, c, 0) : hp < 3 ? (0, c, x) : hp < 4 ? (0, x, c) : hp < 5 ? (x, 0, c) : (c, 0, x)
    return CGColor(srgbRed: (r + m) * k, green: (g + m) * k, blue: (b + m) * k, alpha: 1)
}
/// 写真の 4D の球をそのまま単純に：アナ極（左上・手前）からカタ極（右下・奥）へ、緯線の輪を太い管で。色は赤 → 黄 → 緑 → 水色 → 青 → 紫。
///   輪を小さな区切りに分けて、奥から手前の順に描く（重なりが正しく見える）。管は色の太い線＋明るい芯
func ringSphere(_ c: CGContext, _ S: Double, _ cx: Double, _ cy: Double, _ R: Double, n: Int, w: Double, persp: Bool = false) {
    let a = simd_normalize(SIMD3<Double>(-0.58, 0.48, 0.66))
    let u = simd_normalize(simd_cross(a, SIMD3(0, 0, 1))), v = simd_cross(a, u)
    struct Seg { var p0: SIMD3<Double>; var p1: SIMD3<Double>; var t: Double; var al: Double }   // al：アナ（＋1）〜カタ（−1）
    var segs: [Seg] = []
    let m = 96
    for i in 0..<n {
        let th = Double.pi * (Double(i) + 0.75) / (Double(n) + 0.5), t = Double(i) / Double(n - 1)
        let cen = a * cos(th) * R, r = sin(th) * R
        for j in 0..<m {
            let t0 = 2 * Double.pi * (Double(j) - 0.15) / Double(m), t1 = 2 * Double.pi * (Double(j) + 1.15) / Double(m)   // 少し重ねて、つなぎ目をなくす
            segs.append(Seg(p0: cen + (u * cos(t0) + v * sin(t0)) * r, p1: cen + (u * cos(t1) + v * sin(t1)) * r, t: t, al: cos(th)))
        }
    }
    segs.sort { $0.p0.z + $0.p1.z < $1.p0.z + $1.p1.z }
    c.setLineCap(.butt)                                                     // 丸い端だと、芯がつなぎ目ごとに切れて点々に見える
    for sg in segs {
        let z = (sg.p0.z + sg.p1.z) / (2 * R), k = 0.5 + 0.5 * (z + 1) / 2       // 奥ほど暗く
        let hue = pow(sg.t, 0.9) * 285
        let q0 = CGPoint(x: cx + sg.p0.x, y: cy + sg.p0.y), q1 = CGPoint(x: cx + sg.p1.x, y: cy + sg.p1.y)
        // 遠近（persp）：アナの側の輪ほど太く、カタの側は少しだけ細く。同じ輪でも手前の所を少し太く
        let wk = persp ? (sg.al > 0 ? 1 + 0.32 * sg.al : 1 + 0.16 * sg.al) * (1 + 0.08 * z) : 1, ws = w * wk
        c.setStrokeColor(hsl(hue, 1, 0.5, k)); c.setLineWidth(ws); c.move(to: q0); c.addLine(to: q1); c.strokePath()
        c.setStrokeColor(hsl(hue, 1, 0.78, k)); c.setLineWidth(ws * 0.32); c.move(to: q0); c.addLine(to: q1); c.strokePath()
    }
    // アナ極（手前で光る）とカタ極（奥で紫に光る）
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ana = CGPoint(x: cx + a.x * R, y: cy + a.y * R), kata = CGPoint(x: cx - a.x * R * 0.85, y: cy - a.y * R * 0.85)
    let gk = CGGradient(colorsSpace: cs, colors: [hex(0xf0abfc), hex(0xa855f7, 0.7), hex(0xa855f7, 0)] as CFArray, locations: [0, 0.3, 1])!
    c.setBlendMode(.screen); c.drawRadialGradient(gk, startCenter: kata, startRadius: 0, endCenter: kata, endRadius: R * 0.16, options: [])
    let ga = CGGradient(colorsSpace: cs, colors: [hex(0xffffff), hex(0xfff1c2, 0.9), hex(0xff6a3d, 0.35), hex(0xff6a3d, 0)] as CFArray, locations: [0, 0.18, 0.5, 1])!
    c.drawRadialGradient(ga, startCenter: ana, startRadius: 0, endCenter: ana, endRadius: R * 0.42, options: []); c.setBlendMode(.normal)
    disc(c, ana.x, ana.y, R * 0.05, hex(0xffffff))
}
/// 宇宙の下地（今のアイコンと同じ紺のにじみ＋星の点）
func spaceBG(_ c: CGContext, _ S: Double) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let g = CGGradient(colorsSpace: cs, colors: [CGColor(srgbRed: 0.20, green: 0.10, blue: 0.42, alpha: 1), CGColor(srgbRed: 0.03, green: 0.03, blue: 0.12, alpha: 1)] as CFArray, locations: [0, 1])!
    c.drawRadialGradient(g, startCenter: CGPoint(x: S / 2, y: S * 0.58), startRadius: 0, endCenter: CGPoint(x: S / 2, y: S * 0.58), endRadius: S * 0.72, options: [.drawsAfterEndLocation])
    var seed: UInt64 = 11
    func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) }
    for _ in 0..<110 { let b = rnd(); disc(c, rnd() * S, rnd() * S, S * (b > 0.93 ? 0.0035 : 0.0018), hex(0xffffff, 0.25 + 0.55 * b * b)) }
}
/// 光の彗星（2 次のベジェ。a から h へ、頭が光る）
func lightComet(_ c: CGContext, _ S: Double, _ a: CGPoint, _ cp: CGPoint, _ h: CGPoint) {
    func bez(_ t: Double) -> CGPoint { let u = 1 - t; return CGPoint(x: u * u * a.x + 2 * u * t * cp.x + t * t * h.x, y: u * u * a.y + 2 * u * t * cp.y + t * t * h.y) }
    let n = 100
    for pass in 0..<2 {
        for i in 0..<n {
            let t0 = Double(i) / Double(n), t1 = Double(i + 1) / Double(n), k = pow(t1, 1.7)
            c.setStrokeColor(pass == 0 ? CGColor(srgbRed: 0.45, green: 0.85, blue: 1, alpha: 0.08 + 0.3 * k) : hex(0xffffff, 0.12 + 0.88 * k))
            c.setLineWidth(pass == 0 ? S * (0.008 + 0.05 * k) : S * (0.003 + 0.018 * k)); c.setLineCap(.round)
            c.move(to: bez(t0)); c.addLine(to: bez(t1)); c.strokePath()
        }
    }
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let g = CGGradient(colorsSpace: cs, colors: [hex(0xffffff), CGColor(srgbRed: 0.75, green: 0.95, blue: 1, alpha: 0.85), CGColor(srgbRed: 0.35, green: 0.7, blue: 1, alpha: 0)] as CFArray, locations: [0, 0.25, 1])!
    c.setBlendMode(.screen); c.drawRadialGradient(g, startCenter: h, startRadius: 0, endCenter: h, endRadius: S * 0.09, options: []); c.setBlendMode(.normal)
    disc(c, h.x, h.y, S * 0.019, hex(0xffffff))
}

// ── 球殻の案（50〜）：S³ を「入れ子の球殻（S²）」で。内（アナ・赤）→ 外（紫）
func hslA(_ h: Double, _ s: Double, _ l: Double, _ a: Double) -> CGColor { hsl(h, s, l).copy(alpha: a)! }
/// 色相 h のガラスの球殻：ふちほど濃い（フレネル）＋光るふち＋赤道（y が極なので横の楕円、奥は薄く）＋照り
func glassShell(_ c: CGContext, _ S: Double, _ x: Double, _ y: Double, _ r: Double, _ h: Double, w: Double, eq: Bool = true, fill: Double = 1) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    c.saveGState(); c.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)); c.clip()
    let g = CGGradient(colorsSpace: cs, colors: [hslA(h, 1, 0.55, 0.05 * fill), hslA(h, 1, 0.55, 0.16 * fill), hslA(h, 1, 0.6, 0.55 * fill)] as CFArray, locations: [0, 0.72, 1])!
    c.drawRadialGradient(g, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
    c.restoreGState()
    let rr = CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)
    c.setBlendMode(.screen)
    c.setStrokeColor(hslA(h, 1, 0.55, 0.25)); c.setLineWidth(w * 3.0); c.strokeEllipse(in: rr)
    c.setStrokeColor(hslA(h, 1, 0.6, 0.5)); c.setLineWidth(w * 1.7); c.strokeEllipse(in: rr)
    c.setBlendMode(.normal)
    c.setStrokeColor(hsl(h, 1, 0.62)); c.setLineWidth(w); c.strokeEllipse(in: rr)
    c.setStrokeColor(hsl(h, 1, 0.85)); c.setLineWidth(w * 0.3); c.strokeEllipse(in: rr)
    if eq {   // 赤道：奥の半分は細く薄く、手前の半分は光る
        let eh = r * 0.3
        c.setLineCap(.butt)
        c.setStrokeColor(hslA(h, 1, 0.6, 0.35)); c.setLineWidth(w * 0.45)
        c.addArc(center: .zero, radius: 0, startAngle: 0, endAngle: 0, clockwise: false); c.beginPath()
        c.saveGState(); c.translateBy(x: x, y: y); c.scaleBy(x: 1, y: eh / r)
        c.addArc(center: .zero, radius: r, startAngle: 0, endAngle: .pi, clockwise: false); c.restoreGState(); c.strokePath()
        c.saveGState(); c.translateBy(x: x, y: y); c.scaleBy(x: 1, y: eh / r)
        c.addArc(center: .zero, radius: r, startAngle: .pi, endAngle: 2 * .pi, clockwise: false); c.restoreGState()
        c.setStrokeColor(hsl(h, 1, 0.65)); c.setLineWidth(w * 0.8); c.strokePath()
    }
    // 照り（左上）
    let hp = CGPoint(x: x - r * 0.42, y: y + r * 0.5)
    let gh = CGGradient(colorsSpace: cs, colors: [hex(0xffffff, 0.55), hex(0xffffff, 0)] as CFArray, locations: [0, 1])!
    c.setBlendMode(.screen); c.drawRadialGradient(gh, startCenter: hp, startRadius: 0, endCenter: hp, endRadius: r * 0.22, options: []); c.setBlendMode(.normal)
}
/// アナ極の光る星（白い芯＋赤のにじみ＋4 本の光）
func anaStar(_ c: CGContext, _ x: Double, _ y: Double, _ R: Double, hue: Double = 8) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let g = CGGradient(colorsSpace: cs, colors: [hex(0xffffff), hslA(hue + 30, 1, 0.8, 0.9), hslA(hue, 1, 0.55, 0.45), hslA(hue, 1, 0.5, 0)] as CFArray, locations: [0, 0.15, 0.45, 1])!
    c.setBlendMode(.screen); c.drawRadialGradient(g, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: R, options: []); c.setBlendMode(.normal)
    let sr = R * 0.62, sw = R * 0.06
    c.setFillColor(hex(0xffffff, 0.95)); c.beginPath()
    for i in 0..<8 { let t = Double(i) * .pi / 4 + .pi / 2, rr = i % 2 == 0 ? sr : sw; let pt = CGPoint(x: x + rr * cos(t), y: y + rr * sin(t)); if i == 0 { c.move(to: pt) } else { c.addLine(to: pt) } }
    c.closePath(); c.fillPath()
}
/// 「S³」の字（太い丸ゴシック、光る）
func s3Text(_ c: CGContext, _ S: Double, _ x: Double, _ y: Double, size: Double, col: UInt32 = 0xffffff) {
    func line(_ t: String, _ sz: Double) -> CTLine {
        let f = NSFont.systemFont(ofSize: sz, weight: .heavy)
        let fd = f.fontDescriptor.withDesign(.rounded) ?? f.fontDescriptor
        let ff = NSFont(descriptor: fd, size: sz) ?? f
        return CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.font: ff, .foregroundColor: NSColor(cgColor: hex(col))!]))
    }
    let a = line("S", size), b = line("3", size * 0.55)
    let wa = CTLineGetTypographicBounds(a, nil, nil, nil)
    for pass in 0..<2 {
        c.saveGState()
        if pass == 0 { c.setShadow(offset: .zero, blur: size * 0.25, color: CGColor(srgbRed: 0.6, green: 0.8, blue: 1, alpha: 0.95)) }
        c.textPosition = CGPoint(x: x, y: y); CTLineDraw(a, c)
        c.textPosition = CGPoint(x: x + wa + size * 0.02, y: y + size * 0.42); CTLineDraw(b, c)
        c.restoreGState()
    }
}

// ── 手毬（Temari）の案（60〜）：糸を巻いた玉に、アプリの球（アナ極・虹色の殻・大円）の模様を糸でかがる
typealias V3 = SIMD3<Double>
let tmLight = simd_normalize(V3(-0.5, 0.62, 0.6))
/// 手毬の土台：紺の玉（左上が明るい）＋地巻きの細い糸（ランダムな大円）＋ふちのうすい光
func temariBase(_ c: CGContext, _ S: Double, _ cx: Double, _ cy: Double, _ R: Double, hue: Double = 232, seed sd: UInt64 = 5) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    c.saveGState(); c.addEllipse(in: CGRect(x: cx - R, y: cy - R, width: 2 * R, height: 2 * R)); c.clip()
    let g = CGGradient(colorsSpace: cs, colors: [hsl(hue, 0.55, 0.36), hsl(hue, 0.6, 0.2), hsl(hue, 0.7, 0.07)] as CFArray, locations: [0, 0.5, 1])!
    c.drawRadialGradient(g, startCenter: CGPoint(x: cx - R * 0.35, y: cy + R * 0.4), startRadius: 0, endCenter: CGPoint(x: cx, y: cy), endRadius: R, options: [])
    var seed = sd
    func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) }
    c.setLineWidth(max(0.6, R * 0.004)); c.setLineCap(.butt)
    for _ in 0..<160 {
        let n = simd_normalize(V3(rnd() - 0.5, rnd() - 0.5, rnd() - 0.5))
        c.setStrokeColor(hsl(hue, 0.5, 0.45 + 0.2 * rnd()).copy(alpha: 0.16)!)
        strandOnBall(c, cx, cy, R, width: 0, color: nil) { t in greatCircle(n, t) }
    }
    c.restoreGState()
    c.setBlendMode(.screen); c.setStrokeColor(hsl(hue, 0.9, 0.7).copy(alpha: 0.35)!); c.setLineWidth(R * 0.02); c.strokeEllipse(in: CGRect(x: cx - R, y: cy - R, width: 2 * R, height: 2 * R)); c.setBlendMode(.normal)
}
func perpBasis(_ n: V3) -> (V3, V3) {
    let a = abs(n.y) < 0.9 ? V3(0, 1, 0) : V3(1, 0, 0)
    let e1 = simd_normalize(simd_cross(n, a)); return (e1, simd_cross(n, e1))
}
func greatCircle(_ n: V3, _ t: Double, off: Double = 0) -> V3 {
    let (e1, e2) = perpBasis(n); return (e1 * cos(t) + e2 * sin(t)) * cos(off) + n * sin(off)
}
/// 玉の上の 1 本の糸（手前の半分だけ）。color が nil ならその時の線の色・太さのまま（地巻き用）
func strandOnBall(_ c: CGContext, _ cx: Double, _ cy: Double, _ R: Double, width: Double, color: ((Double) -> CGColor)?, n: Int = 220, _ f: (Double) -> V3) {
    var prev = f(0)
    for i in 1...n {
        let p = f(2 * Double.pi * Double(i) / Double(n))
        if p.z > 0 && prev.z > 0 {
            let q0 = CGPoint(x: cx + R * prev.x, y: cy + R * prev.y), q1 = CGPoint(x: cx + R * p.x, y: cy + R * p.y)
            if let col = color {
                let m = (p + prev) * 0.5, k = (0.42 + 0.58 * max(0, simd_dot(m, tmLight))) * (0.55 + 0.45 * min(1, m.z * 2.2))
                c.setStrokeColor(col(k)); c.setLineWidth(width)
            }
            c.move(to: q0); c.addLine(to: q1); c.strokePath()
        }
        prev = p
    }
}
/// 糸の帯：大円（法線 n）にそって、幅 W（ラジアン）に strands 本の糸。cols は糸ごとの (色相, 彩度, 明るさ)
func threadBand(_ c: CGContext, _ cx: Double, _ cy: Double, _ R: Double, normal nn: V3, W: Double, cols: [(Double, Double, Double)], rot: Double = 0) {
    let m = cols.count, ws = R * W / Double(m) * 1.08
    c.setLineCap(.butt)
    for (j, col) in cols.enumerated() {
        let off = W * ((Double(j) + 0.5) / Double(m) - 0.5)
        strandOnBall(c, cx, cy, R, width: ws, color: { k in hsl(col.0, col.1, col.2, k) }) { t in greatCircle(nn, t + rot, off: off) }
        strandOnBall(c, cx, cy, R, width: ws * 0.3, color: { k in hsl(col.0, col.1 * 0.6, min(0.95, col.2 + 0.3), k) }) { t in greatCircle(nn, t + rot, off: off) }
    }
}
/// 極 P のまわりの輪（緯線）の帯：極からの角 th、幅 W
func ringBand(_ c: CGContext, _ cx: Double, _ cy: Double, _ R: Double, pole P: V3, th: Double, W: Double, cols: [(Double, Double, Double)]) {
    let m = cols.count, ws = R * W / Double(m) * 1.08
    let (e1, e2) = perpBasis(P)
    c.setLineCap(.butt)
    for (j, col) in cols.enumerated() {
        let a = th + W * ((Double(j) + 0.5) / Double(m) - 0.5)
        let f: (Double) -> V3 = { t in P * cos(a) + (e1 * cos(t) + e2 * sin(t)) * sin(a) }
        strandOnBall(c, cx, cy, R, width: ws, color: { k in hsl(col.0, col.1, col.2, k) }, f)
        strandOnBall(c, cx, cy, R, width: ws * 0.3, color: { k in hsl(col.0, col.1 * 0.6, min(0.95, col.2 + 0.3), k) }, f)
    }
}
/// 菊かがり：極 P を通る k 本の帯（経線）。色相は虹で回る
func kikuBands(_ c: CGContext, _ cx: Double, _ cy: Double, _ R: Double, pole P: V3, k: Int, W: Double, strands: Int, hue0: Double = 0, hueSpan: Double = 330) {
    let (u, v) = perpBasis(P)
    for i in 0..<k {
        let ph = Double.pi * Double(i) / Double(k), d = u * cos(ph) + v * sin(ph)
        let nn = simd_normalize(simd_cross(P, d)), h = hue0 + hueSpan * Double(i) / Double(k)
        let cols = (0..<strands).map { j -> (Double, Double, Double) in (h, 0.95, j == 0 || j == strands - 1 ? 0.72 : 0.5) }
        threadBand(c, cx, cy, R, normal: nn, W: W, cols: cols)
    }
}
/// 小さな房（ふさ）と吊りひも
func tassel(_ c: CGContext, _ S: Double, _ x: Double, _ yTop: Double, len: Double, hue: Double) {
    let n = 22, wTop = len * 0.12, wBot = len * 0.32
    c.setLineCap(.round)
    for i in 0..<n {
        let f = Double(i) / Double(n - 1) - 0.5
        c.setStrokeColor(hsl(hue, 0.9, 0.42 + 0.18 * abs(sin(Double(i) * 1.7)))); c.setLineWidth(len * 0.035)
        c.move(to: CGPoint(x: x + wTop * f, y: yTop - len * 0.18)); c.addLine(to: CGPoint(x: x + wBot * f, y: yTop - len)); c.strokePath()
    }
    c.setFillColor(hsl(45, 0.9, 0.55)); c.fill(CGRect(x: x - wTop * 0.75, y: yTop - len * 0.24, width: wTop * 1.5, height: len * 0.1))
    c.setFillColor(hsl(hue, 0.85, 0.45)); c.fillEllipse(in: CGRect(x: x - len * 0.09, y: yTop - len * 0.17, width: len * 0.18, height: len * 0.18))
}

func draw(_ c: CGContext, _ S: Double, mac: Bool) {
    let bg = hex(0x111827)
    if mac {
        let m = S * 100 / 1024, r = S * 185 / 1024
        let p = CGPath(roundedRect: CGRect(x: m, y: m, width: S - 2 * m, height: S - 2 * m), cornerWidth: r, cornerHeight: r, transform: nil)
        c.addPath(p); c.setFillColor(bg); c.fillPath(); c.addPath(p); c.clip()
    } else { c.setFillColor(bg); c.fill(CGRect(x: 0, y: 0, width: S, height: S)) }
    let cx = S / 2, cy = S / 2, R = S * (mac ? 0.29 : 0.34)
    if variant >= 30 { spaceBG(c, S) }
    switch variant {
    case 40, 41, 42, 43, 44, 45:   // 写真の球を単純化（40：輪 12 本、41：9 本で太く、42：7 本でもっと太く、43：42 にアナは太く・カタは少し細い遠近、
                                   //   44：遠近つきで 9 本（立体感）、45：遠近つきで 11 本）
        let nn = [40: 12, 41: 9, 44: 9, 45: 11][variant] ?? 7, ww = S * ([40: 0.016, 41: 0.022, 44: 0.026, 45: 0.022][variant] ?? 0.03)
        ringSphere(c, S, cx + S * 0.01, cy - S * 0.01, R * 1.12, n: nn, w: ww, persp: variant >= 43)
    case 30:     // アナ星（左下・大）とカタ星（右上）、アナからカタへ彗星
        ringedStar(c, S, cx - R * 0.42, cy - R * 0.38, R * 0.62, anaRings, tilt: 0.35, star: 0xff2b2b)
        ringedStar(c, S, cx + R * 0.52, cy + R * 0.5, R * 0.42, kataRings, tilt: 0.35, star: 0xa855f7)
        lightComet(c, S, CGPoint(x: cx - R * 1.05, y: cy + R * 0.25), CGPoint(x: cx - R * 0.1, y: cy + R * 0.05), CGPoint(x: cx + R * 0.62, y: cy - R * 0.55))
    case 31:     // 大きな球（S³ の地図の輪郭）の中に、アナ星とカタ星
        c.setStrokeColor(hex(0x67e8f9, 0.55)); c.setLineWidth(S * 0.008)
        c.strokeEllipse(in: CGRect(x: cx - R * 1.15, y: cy - R * 1.15, width: R * 2.3, height: R * 2.3))
        c.saveGState(); c.translateBy(x: cx, y: cy); c.rotate(by: 0.35)
        c.setStrokeColor(hex(0x67e8f9, 0.35)); c.strokeEllipse(in: CGRect(x: -R * 1.15, y: -R * 0.38, width: R * 2.3, height: R * 0.76)); c.strokeEllipse(in: CGRect(x: -R * 0.45, y: -R * 1.15, width: R * 0.9, height: R * 2.3))
        c.restoreGState()
        ringedStar(c, S, cx - R * 0.45, cy - R * 0.4, R * 0.52, anaRings, tilt: 0.35, star: 0xff2b2b)
        ringedStar(c, S, cx + R * 0.48, cy + R * 0.45, R * 0.4, kataRings, tilt: 0.35, star: 0xa855f7)
        lightComet(c, S, CGPoint(x: cx - R * 1.0, y: cy + R * 0.55), CGPoint(x: cx - R * 0.2, y: cy + R * 0.2), CGPoint(x: cx + R * 0.75, y: cy - R * 0.45))
    case 32:     // アナ星を主役に大きく、彗星がまわりを回る。カタ星は右上に小さく
        ringedStar(c, S, cx - R * 0.08, cy - R * 0.1, R * 0.88, anaRings, tilt: 0.3, star: 0xff2b2b)
        ringedStar(c, S, cx + R * 0.95, cy + R * 0.95, R * 0.26, kataRings, tilt: 0.3, star: 0xa855f7)
        lightComet(c, S, CGPoint(x: cx - R * 1.2, y: cy + R * 0.15), CGPoint(x: cx - R * 0.2, y: cy - R * 1.0), CGPoint(x: cx + R * 0.95, y: cy - R * 0.45))
    case 50, 53, 54:   // 入れ子のガラスの球殻（真ん中にアナ極）。53 は「S³」の字つき、54 は殻を左上にずらして S³ の字を右下に大きく
        let n = 6
        let (ox, oy, RR) = variant == 54 ? (cx - R * 0.3, cy + R * 0.3, R * 0.85) : (cx, cy, R * 1.12)
        for i in stride(from: n - 1, through: 0, by: -1) {
            let t = Double(i) / Double(n - 1), r = RR * ((variant == 53 ? 0.36 : 0.2) + (variant == 53 ? 0.64 : 0.8) * t)
            glassShell(c, S, ox, oy, r, 8 + 262 * t, w: S * (0.006 + 0.007 * t))
        }
        if variant == 53 { s3Text(c, S, cx - S * 0.088, cy - S * 0.045, size: S * 0.14) } else { anaStar(c, ox, oy, RR * 0.32) }   // 53：真ん中（アナ極の所）に S³ の字
        if variant == 54 { s3Text(c, S, cx + R * 0.28, cy - R * 1.22, size: S * 0.19) }
    case 51:     // 入れ子の球殻の右上 1/4 を切り取って、中の殻を見せる（ポリゴンカット）
        let n = 6, cs = CGColorSpace(name: CGColorSpace.sRGB)!, RR = R * 1.1
        let hs = (0..<n).map { 8 + 262 * Double($0) / Double(n - 1) }
        // 外の殻（立体の陰）。切り口の外だけ
        c.saveGState()
        c.addRect(CGRect(x: 0, y: 0, width: S, height: S)); c.addRect(CGRect(x: cx, y: cy, width: S, height: S)); c.clip(using: .evenOdd)
        c.addEllipse(in: CGRect(x: cx - RR, y: cy - RR, width: 2 * RR, height: 2 * RR)); c.clip()
        let ho = hs[n - 1]
        let gb = CGGradient(colorsSpace: cs, colors: [hsl(ho, 1, 0.78), hsl(ho, 0.9, 0.5), hsl(ho, 0.9, 0.16)] as CFArray, locations: [0, 0.45, 1])!
        c.drawRadialGradient(gb, startCenter: CGPoint(x: cx - RR * 0.4, y: cy + RR * 0.15), startRadius: 0, endCenter: CGPoint(x: cx, y: cy), endRadius: RR, options: [])
        c.setStrokeColor(hslA(ho, 1, 0.85, 0.45)); c.setLineWidth(S * 0.007)
        for k in [-0.66, -0.33, 0.0, 0.33, 0.66] { let yy = cy + RR * k, hw = RR * sqrt(1 - k * k); c.strokeEllipse(in: CGRect(x: cx - hw, y: yy - hw * 0.3, width: 2 * hw, height: hw * 0.6)) }
        c.restoreGState()
        // 切り口：外から内へ、殻ごとの帯（すき間は黒）
        for i in stride(from: n - 1, through: 0, by: -1) {
            let r = RR * (0.18 + 0.82 * Double(i) / Double(n - 1))
            c.setFillColor(hsl(hs[i], 1, 0.55)); c.move(to: CGPoint(x: cx, y: cy)); c.addArc(center: CGPoint(x: cx, y: cy), radius: r, startAngle: 0, endAngle: .pi / 2, clockwise: false); c.closePath(); c.fillPath()
            let rg = r - RR * 0.075
            if rg > 0 { c.setFillColor(hex(0x0b0f24)); c.move(to: CGPoint(x: cx, y: cy)); c.addArc(center: CGPoint(x: cx, y: cy), radius: rg, startAngle: 0, endAngle: .pi / 2, clockwise: false); c.closePath(); c.fillPath() }
        }
        c.setStrokeColor(hex(0xffffff, 0.8)); c.setLineWidth(S * 0.004)
        c.move(to: CGPoint(x: cx + RR, y: cy)); c.addLine(to: CGPoint(x: cx, y: cy)); c.addLine(to: CGPoint(x: cx, y: cy + RR)); c.strokePath()
        anaStar(c, cx, cy, RR * 0.3)
    case 52:     // 今のアイコンの並び（アナ → カタ）のまま、輪のかわりに球殻：点 → 大きくなる → 赤道でいちばん大きい → 小さくなる → 点
        let a = CGPoint(x: cx - R * 0.95, y: cy + R * 0.78), b = CGPoint(x: cx + R * 0.95, y: cy - R * 0.78)
        let n = 7
        var items: [(Double, CGPoint, Double, Double)] = []
        for i in 0..<n {
            let th = Double.pi * (Double(i) + 0.5) / Double(n), u = (1 - cos(th)) / 2
            let p = CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u + R * 0.18 * sin(th))
            items.append((sin(th) * R * 0.66, p, 8 + 262 * Double(i) / Double(n - 1), u))
        }
        for it in items.reversed() { glassShell(c, S, it.1.x, it.1.y, it.0, it.2, w: S * 0.008) }
        anaStar(c, a.x, a.y, R * 0.3)
        anaStar(c, b.x, b.y, R * 0.22, hue: 280)
    case 60, 64, 65:   // 菊の手毬：アナ極（左上・手前）を通る 12 本の虹の帯＋アナの赤道に金の帯。64 は上に吊りひも・下に房。65 は菊に輪（緯線）も足した網目
        let RR = R * (variant == 64 ? 0.9 : 1.12), oy = variant == 64 ? cy + R * 0.22 : cy
        let P = simd_normalize(V3(-0.42, 0.5, 0.76))
        if variant == 64 {
            c.setStrokeColor(hsl(350, 0.8, 0.5)); c.setLineWidth(S * 0.008); c.move(to: CGPoint(x: cx, y: oy + RR)); c.addLine(to: CGPoint(x: cx, y: S)); c.strokePath()
            tassel(c, S, cx, oy - RR * 0.97, len: R * 0.42, hue: 350)
        }
        temariBase(c, S, cx, oy, RR)
        kikuBands(c, cx, oy, RR, pole: P, k: variant == 65 ? 8 : 12, W: 0.085, strands: 4)
        if variant == 65 { for th in [0.55, 1.05] { ringBand(c, cx, oy, RR, pole: P, th: th, W: 0.09, cols: [(0, 0, 0.92), (200, 0.9, 0.6), (0, 0, 0.92)]) } }
        threadBand(c, cx, oy, RR, normal: P, W: 0.15, cols: [(45, 0.9, 0.75), (42, 0.95, 0.55), (0, 0, 0.92), (42, 0.95, 0.55), (45, 0.9, 0.75)])
        anaStar(c, cx + RR * P.x, oy + RR * P.y, RR * 0.3)
    case 61:     // 八つ割りの大円の手毬：直交する 3 本の大円を、軸の色（x 赤・y 緑・z 青）の帯で
        let RR = R * 1.12
        let rx = 0.45, ry = -0.6
        func rot(_ p: V3) -> V3 { let a = V3(p.x, p.y * cos(rx) - p.z * sin(rx), p.y * sin(rx) + p.z * cos(rx)); return V3(a.x * cos(ry) + a.z * sin(ry), a.y, -a.x * sin(ry) + a.z * cos(ry)) }
        temariBase(c, S, cx, cy, RR)
        for (ax, h) in [(V3(1, 0, 0), 350.0), (V3(0, 1, 0), 140.0), (V3(0, 0, 1), 215.0)] {
            threadBand(c, cx, cy, RR, normal: rot(ax), W: 0.2, cols: [(0, 0, 0.92), (h, 0.95, 0.62), (h, 0.95, 0.5), (h, 0.95, 0.42), (h, 0.95, 0.5), (h, 0.95, 0.62), (0, 0, 0.92)])
        }
        for ax in [V3(1, 0, 0), V3(0, 1, 0), V3(0, 0, 1), V3(-1, 0, 0), V3(0, -1, 0), V3(0, 0, -1)] {
            let p = rot(ax); if p.z > 0.15 { anaStar(c, cx + RR * p.x, cy + RR * p.y, RR * 0.17, hue: 45) }
        }
    case 62:     // 入れ子の輪の手毬：アナ極のまわりに虹の輪（殻）を糸で。極は光る星
        let RR = R * 1.12, P = simd_normalize(V3(-0.5, 0.55, 0.67))
        temariBase(c, S, cx, cy, RR)
        let n = 8
        for i in 0..<n {
            let th = Double.pi * (Double(i) + 0.8) / (Double(n) + 0.6), h = 285 * Double(i) / Double(n - 1)
            ringBand(c, cx, cy, RR, pole: P, th: th, W: 0.13, cols: [(0, 0, 0.92), (h, 1, 0.52), (h, 1, 0.45), (h, 1, 0.52), (0, 0, 0.92)])
        }
        anaStar(c, cx + RR * P.x, cy + RR * P.y, RR * 0.32)
    case 63:     // 52 の並び（アナの点 → 大きくなる球殻 → カタの点）を、小さな手毬で
        let a = CGPoint(x: cx - R * 0.95, y: cy + R * 0.78), b = CGPoint(x: cx + R * 0.95, y: cy - R * 0.78)
        let n = 5
        var items: [(Double, CGPoint, Double)] = []
        for i in 0..<n {
            let th = Double.pi * (Double(i) + 0.5) / Double(n), u = (1 - cos(th)) / 2
            items.append((sin(th) * R * 0.6, CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u + R * 0.18 * sin(th)), 8 + 262 * Double(i) / Double(n - 1)))
        }
        for (i, it) in items.enumerated().reversed() {
            temariBase(c, S, it.1.x, it.1.y, it.0, hue: 232, seed: UInt64(3 + i))
            kikuBands(c, it.1.x, it.1.y, it.0, pole: simd_normalize(V3(-0.42, 0.5, 0.76)), k: 6, W: 0.16, strands: 3, hue0: it.2, hueSpan: 0)
            threadBand(c, it.1.x, it.1.y, it.0, normal: simd_normalize(V3(-0.42, 0.5, 0.76)), W: 0.18, cols: [(45, 0.9, 0.75), (0, 0, 0.92), (45, 0.9, 0.75)])
        }
        anaStar(c, a.x, a.y, R * 0.3)
        anaStar(c, b.x, b.y, R * 0.22, hue: 280)
    case 33:     // アナ星とカタ星を左右に同じ大きさで、上を彗星の橋が渡る
        ringedStar(c, S, cx - R * 0.6, cy - R * 0.2, R * 0.55, anaRings, tilt: 0.0, star: 0xff2b2b)
        ringedStar(c, S, cx + R * 0.6, cy - R * 0.2, R * 0.55, kataRings, tilt: 0.0, star: 0xa855f7)
        lightComet(c, S, CGPoint(x: cx - R * 0.9, y: cy + R * 0.55), CGPoint(x: cx, y: cy + R * 1.35), CGPoint(x: cx + R * 0.85, y: cy + R * 0.55))
    case 1, 4:   // 切り口：球の右上 1/4 を切り取って、中の殻を見せる（球面さんぽのポリゴンカット）
        let cyy = variant == 4 ? cy + S * 0.01 : cy
        disc(c, cx, cyy, R, hex(shells[0]))
        // 球の表面の帯（太い緯線）：切り口の外だけ
        c.saveGState()
        c.addRect(CGRect(x: 0, y: 0, width: S, height: S)); c.addRect(CGRect(x: cx, y: cyy, width: S, height: S)); c.clip(using: .evenOdd)
        c.addEllipse(in: CGRect(x: cx - R, y: cyy - R, width: 2 * R, height: 2 * R)); c.clip()
        c.setStrokeColor(hex(shellsDark[0])); c.setLineWidth(S * 0.018)
        for k in [-0.55, 0.0, 0.55] { let yy = cyy + R * k, hw = R * sqrt(1 - k * k); c.strokeEllipse(in: CGRect(x: cx - hw, y: yy - hw * 0.28, width: 2 * hw, height: hw * 0.56)) }
        c.strokeEllipse(in: CGRect(x: cx - R * 0.42, y: cyy - R, width: R * 0.84, height: 2 * R))
        c.restoreGState()
        // 切り口：4 分の 1 の扇を、外から内へ殻の色で
        for (i, col) in shells.enumerated() {
            let r = R * (1 - Double(i) * 0.19)
            c.setFillColor(hex(col)); c.move(to: CGPoint(x: cx, y: cyy)); c.addArc(center: CGPoint(x: cx, y: cyy), radius: r, startAngle: 0, endAngle: .pi / 2, clockwise: false); c.closePath(); c.fillPath()
        }
        if variant == 4 { comet(c, S, cx, cyy, R, from: .pi * 1.0, to: .pi * 1.86, rr: 1.32) }
    case 2:      // 殻の輪（太い同心円）と、横切るさんぽの道
        for (i, col) in shells.enumerated() {
            let r = R * (1 - Double(i) * 0.2)
            disc(c, cx, cy, r, hex(col)); disc(c, cx, cy, r - R * 0.09, hex(0x111827))
        }
        disc(c, cx, cy, R * 0.12, hex(shells[4]))
        comet(c, S, cx, cy, R, from: .pi * 1.0, to: .pi * 1.86, rr: 1.18)
    case 3:      // 太い線の球（色の緯線・経線）と彗星
        c.setLineWidth(S * 0.026); c.setLineCap(.round)
        let ks = [-0.78, -0.4, 0.0, 0.4, 0.78]
        for (i, k) in ks.enumerated() {
            let yy = cy + R * k, hw = R * sqrt(1 - k * k)
            c.setStrokeColor(hex(shells[4 - i])); c.strokeEllipse(in: CGRect(x: cx - hw, y: yy - hw * 0.3, width: 2 * hw, height: hw * 0.6))
        }
        c.setStrokeColor(hex(0x38bdf8)); c.strokeEllipse(in: CGRect(x: cx - R * 0.45, y: cy - R, width: R * 0.9, height: 2 * R))
        c.setStrokeColor(hex(0xe9d5ff)); c.setLineWidth(S * 0.03); c.strokeEllipse(in: CGRect(x: cx - R, y: cy - R, width: 2 * R, height: 2 * R))
        comet(c, S, cx, cy, R, from: .pi * 1.0, to: .pi * 1.86, rr: 1.28)
    case 6, 7:   // 半分に切った球（玉ねぎを横に切って、少し上から見る）。7 は彗星が回る
        let c0 = cy + R * 0.08, eh = 0.36
        // 下の半球（表面）
        c.setFillColor(hex(shells[0])); c.move(to: CGPoint(x: cx - R, y: c0)); c.addArc(center: CGPoint(x: cx, y: c0), radius: R, startAngle: .pi, endAngle: 2 * .pi, clockwise: false); c.closePath(); c.fillPath()
        c.saveGState(); c.addEllipse(in: CGRect(x: cx - R, y: c0 - R, width: 2 * R, height: 2 * R)); c.clip()
        c.setStrokeColor(hex(shellsDark[0])); c.setLineWidth(S * 0.018)
        for k in [0.42, 0.78] {
            let yy = c0 - R * k, hw = R * sqrt(1 - k * k)
            c.addArc(center: .zero, radius: 1, startAngle: 0, endAngle: 0, clockwise: false)   // 空の道を捨てる
            c.beginPath()
            let n = 40; for i in 0...n { let t = .pi + .pi * Double(i) / Double(n); let pt = CGPoint(x: cx + hw * cos(t), y: yy + hw * eh * sin(t)); if i == 0 { c.move(to: pt) } else { c.addLine(to: pt) } }
            c.strokePath()
        }
        c.restoreGState()
        // 切り口：殻の楕円を外から内へ（いちばん外は少し明るい紫）
        let cut: [UInt32] = [0xc084fc, 0x38bdf8, 0x10b981, 0xfacc15, 0xf43f5e]
        for (i, col) in cut.enumerated() {
            let k = 1 - Double(i) * 0.19
            c.setFillColor(hex(col)); c.fillEllipse(in: CGRect(x: cx - R * k, y: c0 - R * eh * k, width: 2 * R * k, height: 2 * R * eh * k))
        }
        if variant == 7 { comet(c, S, cx, c0 - R * 0.1, R, from: .pi * 1.0, to: .pi * 1.86, rr: 1.3) }
    case 8:      // 殻の輪の真ん中にアナ極の星（4 次元の北）と彗星
        for (i, col) in shells.prefix(4).enumerated() {
            let r = R * (1 - Double(i) * 0.22)
            disc(c, cx, cy, r, hex(col)); disc(c, cx, cy, r - R * 0.1, hex(0x111827))
        }
        let sr = R * 0.3, sw = R * 0.07
        c.setFillColor(hex(0xffffff)); c.beginPath()
        for i in 0..<8 { let t = Double(i) * .pi / 4 + .pi / 2, rr = i % 2 == 0 ? sr : sw; let pt = CGPoint(x: cx + rr * cos(t), y: cy + rr * sin(t)); if i == 0 { c.move(to: pt) } else { c.addLine(to: pt) } }
        c.closePath(); c.fillPath()
        comet(c, S, cx, cy, R, from: .pi * 1.0, to: .pi * 1.86, rr: 1.18)
    case 9:      // 透ける殻（重ねた玉を半透明で）と彗星
        for (i, col) in shells.enumerated() {
            let r = R * (1 - Double(i) * 0.19)
            disc(c, cx, cy, r, hex(col, i == 0 ? 0.55 : 0.6))
            c.setStrokeColor(hex(col)); c.setLineWidth(S * 0.012); c.strokeEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
        }
        comet(c, S, cx, cy, R, from: .pi * 1.0, to: .pi * 1.86, rr: 1.2)
    case 10:     // 案 4 を宇宙に（星の点を散らす）
        var g = SystemRandomNumberGenerator(); _ = g
        var seed: UInt64 = 7
        func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) }
        for _ in 0..<70 { disc(c, rnd() * S, rnd() * S, S * (0.002 + 0.004 * rnd()), hex(0xffffff, 0.35 + 0.5 * rnd())) }
        disc(c, cx, cy, R, hex(shells[0]))
        c.saveGState()
        c.addRect(CGRect(x: 0, y: 0, width: S, height: S)); c.addRect(CGRect(x: cx, y: cy, width: S, height: S)); c.clip(using: .evenOdd)
        c.addEllipse(in: CGRect(x: cx - R, y: cy - R, width: 2 * R, height: 2 * R)); c.clip()
        c.setStrokeColor(hex(shellsDark[0])); c.setLineWidth(S * 0.018)
        for k in [-0.55, 0.0, 0.55] { let yy = cy + R * k, hw = R * sqrt(1 - k * k); c.strokeEllipse(in: CGRect(x: cx - hw, y: yy - hw * 0.28, width: 2 * hw, height: hw * 0.56)) }
        c.strokeEllipse(in: CGRect(x: cx - R * 0.42, y: cy - R, width: R * 0.84, height: 2 * R))
        c.restoreGState()
        for (i, col) in shells.enumerated() {
            let r = R * (1 - Double(i) * 0.19)
            c.setFillColor(hex(col)); c.move(to: CGPoint(x: cx, y: cy)); c.addArc(center: CGPoint(x: cx, y: cy), radius: r, startAngle: 0, endAngle: .pi / 2, clockwise: false); c.closePath(); c.fillPath()
        }
        comet(c, S, cx, cy, R, from: .pi * 1.0, to: .pi * 1.86, rr: 1.32)
    default:     // 5：入れ子の玉（左下をそろえて、殻の三日月が重なる）。11・12 は彗星つき
        for (i, col) in shells.enumerated() {
            let r = R * (1 - Double(i) * 0.18), off = (R - r) * 0.55
            disc(c, cx - off, cy - off, r, hex(col))
            disc(c, cx - off - r * 0.32, cy - off + r * 0.36, r * 0.13, hex(0xffffff, 0.28))   // 小さな照り
        }
        if variant == 11 { comet(c, S, cx, cy, R, from: .pi * 1.0, to: .pi * 1.86, rr: 1.25) }
        if variant == 12 {                                                // 右上から左下の芯へ飛びこむ彗星
            let a = CGPoint(x: cx + R * 1.25, y: cy + R * 1.05), h = CGPoint(x: cx + R * 0.38, y: cy + R * 0.3), n = 50
            for i in 0..<n {
                let t0 = Double(i) / Double(n), t1 = Double(i + 1) / Double(n)
                c.setStrokeColor(hex(0xffffff, 0.2 + 0.8 * t1)); c.setLineWidth(S * (0.004 + 0.024 * pow(t1, 1.6))); c.setLineCap(.round)
                c.move(to: CGPoint(x: a.x + (h.x - a.x) * t0, y: a.y + (h.y - a.y) * t0)); c.addLine(to: CGPoint(x: a.x + (h.x - a.x) * t1, y: a.y + (h.y - a.y) * t1)); c.strokePath()
            }
            disc(c, h.x, h.y, S * 0.034, hex(0xffffff))
        }
    }
}

for mac in [true, false] {
    let S = 1024
    guard let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
    draw(ctx, Double(S), mac: mac)
    if let img = ctx.makeImage() {
        let rep = NSBitmapImageRep(cgImage: img)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: outDir + (mac ? "/AppIcon-mac-1024.png" : "/AppIcon-ios-1024.png")))
    }
}
