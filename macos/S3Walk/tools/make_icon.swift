// 球面さんぽのアイコン（フラットデザイン。次元おりがみのアイコンと同じ下地・色の仲間）：球殻（玉ねぎ）を太い形で。
//   使い方：swift tools/make_icon.swift 出力フォルダ [案の番号]
//   出力：AppIcon-mac-1024.png（Mac：角の丸い四角＋まわりは透明）・AppIcon-ios-1024.png（iPad：四角いっぱい）
import AppKit
import simd

let args = CommandLine.arguments
let outDir = args.count > 1 ? args[1] : "."
let variant = args.count > 2 ? Int(args[2]) ?? 44 : 44                      // 決めたのは 44（輪 9 本・アナは太くカタは少し細い遠近。2026-12-07 ユーザーが選んだ。前は 42）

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
