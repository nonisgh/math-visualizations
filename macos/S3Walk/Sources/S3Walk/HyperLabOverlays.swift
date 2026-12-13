// 超球の窓の上に重ねるもの：座標軸・2 重回転の円・名前の札・鏡・照り返しの加減・目印と極・切り口・星・光の回り込み・フレア
import SwiftUI
import MetalKit
import CoreVideo

extension HyperLabRenderer {
    /// a から b への矢印（細い管＋円すいの頭。マイナスの側は細く）。光の当たり方は輪と同じ（つや）
    static func arrow(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ col: SIMD3<Float>, r: Double = 0.016, plus: Bool = false) -> [HLVert] {
        let d = b - a, L = simd_length(d); guard L > 1e-6 else { return [] }
        let f = d / L, up0 = abs(f.y) > 0.9 ? SIMD3<Double>(1, 0, 0) : SIMD3<Double>(0, 1, 0)
        let ex = simd_normalize(simd_cross(up0, f)), ey = simd_cross(f, ex)
        let head = min(0.16, L * 0.2), mid = (a + b) / 2, neck = b - f * head, seg = 14
        var out: [HLVert] = []
        func v(_ p: SIMD3<Double>, _ n: SIMD3<Double>, _ c: SIMD3<Float>) -> HLVert { HLVert(p: SIMD4(SIMD3<Float>(p), 1), n: SIMD4(SIMD3<Float>(n), 0), c: SIMD4(c, 1)) }
        for k in 0..<seg {
            let t0 = Double(k) / Double(seg) * 2 * .pi, t1 = Double(k + 1) / Double(seg) * 2 * .pi
            let n0 = ex * cos(t0) + ey * sin(t0), n1 = ex * cos(t1) + ey * sin(t1)
            // 管：マイナス側（a → 真ん中）は細く暗め、プラス側（真ん中 → 頭）は太く
            for (p, q, rr, c) in plus ? [(a, neck, r, col)] : [(a, mid, r * 0.55, col * 0.6), (mid, neck, r, col)] {
                out += [v(p + n0 * rr, n0, c), v(q + n0 * rr, n0, c), v(q + n1 * rr, n1, c), v(p + n0 * rr, n0, c), v(q + n1 * rr, n1, c), v(p + n1 * rr, n1, c)]
            }
            // 頭（円すい）と、その底
            let hr = r * 3.2, s0 = simd_normalize(n0 * head + f * hr), s1 = simd_normalize(n1 * head + f * hr)
            out += [v(neck + n0 * hr, s0, col), v(b, simd_normalize(s0 + s1), col), v(neck + n1 * hr, s1, col)]
            out += [v(neck, -f, col * 0.7), v(neck + n1 * hr, -f, col * 0.7), v(neck + n0 * hr, -f, col * 0.7)]
        }
        return out
    }
    /// 細い線の矢印：カメラに向いた細い帯と、平たい三角の矢じり（光は当てない。マイナス側は淡く）
    /// perspW：ダイブで寄る時。太さを目からの距離に比べて変える（距離 perspW の所で w。画面の上ではどこもだいたい同じ細さ。寄っても太い帯にならない）
    static func flatArrow(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ col: SIMD3<Float>, eye: SIMD3<Double>, w: Double, plus: Bool, perspW: Double? = nil) -> [HLVert] {
        let d = b - a, L = simd_length(d); guard L > 1e-6 else { return [] }
        let f = d / L, head = min(0.13, L * 0.18), neck = b - f * head, mid = (a + b) / 2
        if let D0 = perspW {
            func v(_ p: SIMD3<Double>, _ c: SIMD4<Float>) -> HLVert { HLVert(p: SIMD4(SIMD3<Float>(p), 1), n: .zero, c: c) }
            func side(_ p: SIMD3<Double>) -> SIMD3<Double> {
                var s = simd_cross(f, eye - p); let l = simd_length(s); s = l < 1e-9 ? .zero : s / l
                return s * w * max(0.002, simd_length(eye - p) / D0)
            }
            func strip(_ p: SIMD3<Double>, _ q: SIMD3<Double>, _ c: SIMD4<Float>) -> [HLVert] {
                var o: [HLVert] = []; let n = 64
                for i in 0..<n {
                    let p0 = p + (q - p) * (Double(i) / Double(n)), p1 = p + (q - p) * (Double(i + 1) / Double(n)), s0 = side(p0), s1 = side(p1)
                    o += [v(p0 - s0, c), v(p1 - s1, c), v(p1 + s1, c), v(p0 - s0, c), v(p1 + s1, c), v(p0 + s0, c)]
                }
                return o
            }
            let on = SIMD4(col, 1), dim = SIMD4(col * 0.75, 0.55)
            var out = plus ? strip(a, neck, on) : strip(a, mid, dim) + strip(mid, neck, on)
            let sn = side(neck) * 4.5
            out += [v(neck - sn, on), v(b, on), v(neck + sn, on)]
            return out
        }
        var sd = simd_cross(f, eye - mid); let sl = simd_length(sd); sd = sl < 1e-9 ? SIMD3(0, 0, 0) : sd / sl
        func v(_ p: SIMD3<Double>, _ c: SIMD4<Float>) -> HLVert { HLVert(p: SIMD4(SIMD3<Float>(p), 1), n: .zero, c: c) }
        func band(_ p: SIMD3<Double>, _ q: SIMD3<Double>, _ c: SIMD4<Float>) -> [HLVert] {
            [v(p - sd * w, c), v(q - sd * w, c), v(q + sd * w, c), v(p - sd * w, c), v(q + sd * w, c), v(p + sd * w, c)]
        }
        let on = SIMD4(col, 1), dim = SIMD4(col * 0.75, 0.55)
        var out = plus ? band(a, neck, on) : band(a, mid, dim) + band(mid, neck, on)
        out += [v(neck - sd * w * 4.5, on), v(b, on), v(neck + sd * w * 4.5, on)]
        return out
    }
    /// 左：x・y・z の 3 本（球と一緒に傾く）。z は右の w に当たるので紫
    /// 投影（回転）の z を見る目で、z に置きかえている左の軸（0 x・1 y）。目が半分より元の時は −1
    /// 投影（回転）の左の矢印の向き（k：0 x・1 y・2 z(w)）。z の目で、z に化けた軸と z(w) を、輪の束と同じだけ傾ける
    func leftAxisDir(_ k: Int) -> SIMD3<Double> {
        var d = SIMD3<Double>(0, 0, 0); d[k] = 1
        if st.lzw == 8 && side == .left { return outK * d }               // 輪郭：外側を円にのばした分、軸も一緒に（極が軸の先からずれないよう）
        let t = k == 2 ? zwWArrowT : zwArrowT                            // z(w) は輪の束の軸と同じ傾き（90° をこえた時に、戻って反対を向かないように）
        guard (st.lzw == 4 || st.lzw == 6) && abs(t) > 1e-6 else { return d }
        let c = cos(t), s = sin(t)
        if st.zwAxis == 2 { return SIMD3(c * d.x + s * d.z, d.y, -s * d.x + c * d.z) }   // y 軸のまわり（x の所の z と z(w)）
        if st.zwPhiOn {                                                  // 右に合わせた向きに z を出す時：x・y は Z-W で動かないのでそのまま、z(w) だけ傾ける（z は zHintTip で）
            guard k == 2 else { return d }
            let ps = st.zwPsi; return SIMD3(s * sin(ps), -s * cos(ps), c)
        }
        return SIMD3(d.x, c * d.y - s * d.z, s * d.y + c * d.z)                          // x 軸のまわり（y の所の z と z(w)）
    }
    /// 両方（新）の斜めの z の矢印の先（⇧ で回している間だけ、目に合わせてのびる。左の球と一緒に回る）。出さない時は nil
    func zHintTip() -> SIMD3<Double>? {
        if side == .left && st.zwPhiOn {                                 // 投影（回転）：⇧ で回している間、右の z に合わせた向きの z の矢印（輪の束と同じだけ傾く）
            let k = st.zwEyeNow(); guard k > 0.02 else { return nil }
            let t = zwArrowT, ps = st.zwPsi, v = SIMD3<Double>(-cos(t) * sin(ps), cos(t) * cos(ps), sin(t))   // y の所の z を傾けて、z(w) のまわりに回した向き
            return leftRot() * v * (Self.AXL * k)
        }
        guard side == .left && st.p3 else { return nil }           // 投影（新）：⇧ を押している間だけ、輪がずれる等角の斜めの向きに z の矢印（演出）
        let k = st.zwEyeNow(); guard k > 0.02 else { return nil }
        return simd_normalize(hint3Dir()) * (Self.AXL * 0.8 * k)   // 捨てた軸が、右の超球で向いている向き（⇧ を押した瞬間におぼえた角度で）
    }
    /// 両方（新）を ⇧ で回している間：3 本目の軸は右の超球と同じく z（ずれる向き）。w は輪の大きさ（遠近）で
    func thirdIsZ() -> Bool { false }
    /// 両方（新）：体の軸 b（0 x・1 y・2 z・3 w）の左の矢印の向き。左の見方（x・y・z(w)＝w、z はなし）から、右の見方（右の超球と同じ 4D 回転で w′ を落とす）へ目に合わせて
    func sinkAxisDir(_ b: Int) -> SIMD3<Double> {                      // 体の軸を Z-W で回し、輪と同じ写し方（p6）で、左の傾きをかける
        var e4 = SIMD4<Double>(0, 0, 0, 0); e4[b] = 1
        return leftRot() * p6(zwOnly(e4))
    }
    /// 両方（新）で右の見方へ動いている間（目が 0 でない）
    func sinkRightView() -> Bool { false }                              // いまは使わない（両方（新）は Z-W の世界線：投影（回転）と同じ矢印）
    /// 軸入れかえ：今の組で見えている体の軸（0 x・1 y・2 z・3 w）
    func axVisible() -> [Int] { [[0, 1, 3], [1, 2, 3], [2, 0, 3]][st.axViewIdx()] }
    /// 両方（新）の矢印の向き（体の軸 b：0 x・1 y・2 z・3 w）。z の世界線（目 k）では、z は u の向き、x・y は u⊥ に写る分、束は u⊥ のまわりに θ·k 回る
    func sinkDir6(_ b: Int) -> SIMD3<Double> {
        let k = st.zwEyeNow(), t = st.zw * k, L = leftRot()
        let (uu, _, vv) = sinkFrame6(k), ew = SIMD3<Double>(0, 0, 1)
        switch b {
        case 0: let ex = SIMD3<Double>(1, 0, 0); return L * (ex * (1 - k) + vv * (simd_dot(ex, vv) * k))
        case 1: let ey = SIMD3<Double>(0, 1, 0); return L * (ey * (1 - k) + vv * (simd_dot(ey, vv) * k))
        case 2: return L * (uu * cos(t) + ew * sin(t))
        default: return L * (ew * cos(t) - uu * sin(t))
        }
    }
    func morphedAxis() -> Int { (st.lzw == 4 || st.lzw == 6) && !st.zwPhiOn && st.zwEyeNow() > 0.5 ? (st.zwAxis == 2 ? 0 : 1) : -1 }
    func drawAxes3(_ e: MTLRenderCommandEncoder, _ u0: HLUni) {
        guard st.axes else { return }
        let lr = leftRot(), (eye, _, _, _) = camBasis()
        var tri: [HLVert] = []
        if sinkRightView() {                                             // 両方（新）の右の見方：x・y・z・w の 4 本（右の超球と同じ向きへ）
            for k in 0..<4 {
                if k == 2 && st.zwEyeNow() < 0.05 { continue }            // z は ⇧ を押している間だけ
                let b = sinkAxisDir(k) * Self.AXL; guard simd_length(b) > 1e-3 else { continue }
                let a = st.axPlus ? SIMD3<Double>(0, 0, 0) : -b
                tri += st.axThin ? Self.flatArrow(a, b, Self.axisCol[k], eye: eye, w: 0.006, plus: st.axPlus) : Self.arrow(a, b, Self.axisCol[k], plus: st.axPlus)
            }
            drawAxisTris(e, u0, tri, depthTest: true); return
        }
        if side == .left && st.p3 {                                // 投影（新）：体の軸を 4D で回して捨てる向きから写した向き（捨てた軸は短くなる）。⇧ の間は捨てた軸の矢印も
            for k in 0..<4 where k != st.hide3 {                           // つぶれを移した軸は消す
                var e4 = SIMD4<Double>(0, 0, 0, 0); e4[k] = 1
                let b = toL3(st.rot4(e4)) * Self.AXL; guard simd_length(b) > Self.AXL * 0.08 else { continue }
                let a = st.axPlus ? SIMD3<Double>(0, 0, 0) : -b
                let ck = k == 3 && st.wSwapNow() ? 2 : k                     // アナロジーを捨てるモード：縦の矢印は z の色
                tri += st.axThin ? Self.flatArrow(a, b, Self.axisCol[ck], eye: eye, w: 0.006, plus: st.axPlus) : Self.arrow(a, b, Self.axisCol[ck], plus: st.axPlus)
            }
            if let zb = zHintTip() {
                let za = st.axPlus ? SIMD3<Double>(0, 0, 0) : -zb
                tri += st.axThin ? Self.flatArrow(za, zb, Self.axisCol[st.hide3], eye: eye, w: 0.006, plus: st.axPlus) : Self.arrow(za, zb, Self.axisCol[st.hide3], plus: st.axPlus)
            }
            drawAxisTris(e, u0, tri, depthTest: true); return
        }
        if side == .left && st.lzw == 6 {                                // 両方（新）：x・y・w（⇧ の間は z も）。z の世界線では束と一緒に回る
            for k in 0..<4 {
                if k == 2 && st.zwEyeNow() < 0.05 { continue }
                let b = sinkDir6(k) * Self.AXL; guard simd_length(b) > 1e-3 else { continue }
                let a = st.axPlus ? SIMD3<Double>(0, 0, 0) : -b
                tri += st.axThin ? Self.flatArrow(a, b, Self.axisCol[k], eye: eye, w: 0.006, plus: st.axPlus) : Self.arrow(a, b, Self.axisCol[k], plus: st.axPlus)
            }
            drawAxisTris(e, u0, tri, depthTest: true); return
        }
        if side == .left && st.lzw == 7 {                                // 軸入れかえ：今の組の 3 本（体の軸を回して切り口へ写した向き）
            for k in axVisible() {
                var e4 = SIMD4<Double>(0, 0, 0, 0); e4[k] = 1
                let b = axToL(st.rot4(e4)) * Self.AXL; guard simd_length(b) > 1e-3 else { continue }
                let a = st.axPlus ? SIMD3<Double>(0, 0, 0) : -b
                tri += st.axThin ? Self.flatArrow(a, b, Self.axisCol[k], eye: eye, w: 0.006, plus: st.axPlus) : Self.arrow(a, b, Self.axisCol[k], plus: st.axPlus)
            }
            drawAxisTris(e, u0, tri, depthTest: true); return
        }
        if st.lzw == 5 {                                                 // 4 軸（斜め）：x・y・z・w の 4 本（4D で回して斜めに写した体の軸）
            for k in 0..<4 {
                var e4 = SIMD4<Double>(0, 0, 0, 0); e4[k] = 1
                let b = d5(st.rot4(e4)) * Self.AXL, a = st.axPlus ? SIMD3<Double>(0, 0, 0) : -b
                guard simd_length(b) > Self.AXL * 0.06 else { continue }
                tri += st.axThin ? Self.flatArrow(a, b, Self.axisCol[k], eye: eye, w: 0.006, plus: st.axPlus) : Self.arrow(a, b, Self.axisCol[k], plus: st.axPlus)
            }
            drawAxisTris(e, u0, tri, depthTest: true); return
        }
        for k in 0..<3 {
            let d = leftAxisDir(k) * (Self.AXL * (st.lzw == 6 && k == morphedAxis() ? st.zwSign : 1))   // 両方（新）の z は y の反対向き（下）
            let a = st.axPlus ? SIMD3<Double>(0, 0, 0) : lr * -d, b = lr * d, c = Self.axisCol[k == 2 ? (thirdIsZ() || st.wSwapNow() ? 2 : 3) : (k == morphedAxis() ? 2 : k)]   // z に化けた軸は右の z の色
            tri += st.axThin ? Self.flatArrow(a, b, c, eye: eye, w: 0.006, plus: st.axPlus) : Self.arrow(a, b, c, plus: st.axPlus)
        }
        if let zb = zHintTip() {                                         // 両方（新）：⇧ で回している間だけ、斜めの z の矢印（輪がずれる向き）
            let za = st.axPlus ? SIMD3<Double>(0, 0, 0) : -zb
            tri += st.axThin ? Self.flatArrow(za, zb, Self.axisCol[2], eye: eye, w: 0.006, plus: st.axPlus) : Self.arrow(za, zb, Self.axisCol[2], plus: st.axPlus)
        }
        drawAxisTris(e, u0, tri, depthTest: true)
    }
    func drawAxisTris(_ e: MTLRenderCommandEncoder, _ u0: HLUni, _ tri: [HLVert], depthTest: Bool, flat: Bool = false) {
        guard !tri.isEmpty else { return }
        var u = u0; u.model = matrix_identity_float4x4; u.cut = .zero
        if st.axThin || flat { u.g.z = 0; e.setRenderPipelineState(alphaPipe) } else { u.g.z = 1; u.g.w = 1; e.setRenderPipelineState(opaquePipe) }
        e.setDepthStencilState(depthWrite)
        tri.withUnsafeBytes { b in if let buf = device.makeBuffer(bytes: b.baseAddress!, length: b.count, options: .storageModeShared) { e.setVertexBuffer(buf, offset: 0, index: 0) } }
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: tri.count)
    }
    /// 右：x・y・z・w の 4 本の軸を、殻と同じ 4D の回転・遠近で写す（4D の直線は遠近で写しても直線）
    func axis4(_ k: Int, _ s: Double) -> SIMD3<Double> {
        var e4 = SIMD4<Double>(0, 0, 0, 0); e4[k] = s * Self.AXL
        let cw = camWBase(), v = xf(e4), sc = cw / max(0.6, cw - v.w) * Self.SCALE
        return SIMD3(v.x, v.y, v.z) * sc
    }
    func drawAxes4(_ e: MTLRenderCommandEncoder, _ u0: HLUni) {
        guard st.axes else { return }
        let (eye, _, _, _) = camBasis()
        var tri: [HLVert] = []
        for k in 0..<4 {
            let a = axis4(k, st.axPlus ? 0 : -1), b = axis4(k, 1)
            let zoom = side == .right && dvT > 0                     // ダイブ：寄っても細い線のまま（立体の矢印も、この間は線に）
            tri += st.axThin || zoom ? Self.flatArrow(a, b, Self.axisCol[k], eye: eye, w: zoom ? 0.012 : 0.007, plus: st.axPlus, perspW: zoom ? st.viewDist : nil) : Self.arrow(a, b, Self.axisCol[k], plus: st.axPlus)
        }
        drawAxisTris(e, u0, tri, depthTest: true)
    }
    /// 2 重回転の 2 つの円：X-Y の円（東・北・西・南）と Z-W の円（アナ・天・カタ・地）。超球と一緒に回すので、円の形は動かず、点線が円に沿って流れる
    func drawRot2Rings(_ e: MTLRenderCommandEncoder, _ u0: HLUni) {
        let eye = camBasis().0, n = 180, dash = 6
        var tri: [HLVert] = []
        func ring(_ col: SIMD3<Float>, _ at: (Double) -> SIMD4<Double>) {
            let pts = (0...n).map { walkPlace(at(Double($0) / Double(n) * 2 * .pi)) }
            for i in 0..<n where (i / dash) % 2 == 0 {
                let (a, fa) = pts[i], (b, fb) = pts[i + 1]
                var s = simd_cross(b - a, eye - a); let l = simd_length(s)
                guard l > 1e-9 else { continue }
                s *= 0.014 / l
                func v(_ p: SIMD3<Double>, _ f: Double) -> HLVert { HLVert(p: SIMD4(SIMD3<Float>(p), 1), n: .zero, c: SIMD4(col, Float(0.4 + 0.6 * f))) }
                tri += [v(a - s, fa), v(b - s, fb), v(b + s, fb), v(a - s, fa), v(b + s, fb), v(a + s, fa)]
            }
        }
        let pa: (Int, Int) = HyperLabState.rot2PlaneA[st.rot2PairNow], pb: (Int, Int) = HyperLabState.rot2PlaneB[st.rot2PairNow]   // 回っている 2 つの面（組み合わせ 3 通り）
        ring(SIMD3(1.0, 0.72, 0.2)) { (t: Double) -> SIMD4<Double> in var v = SIMD4<Double>(0, 0, 0, 0); v[pa.0] = cos(t); v[pa.1] = sin(t); return v }
        ring(SIMD3(1.0, 0.35, 0.9)) { (t: Double) -> SIMD4<Double> in var v = SIMD4<Double>(0, 0, 0, 0); v[pb.0] = cos(t); v[pb.1] = sin(t); return v }
        drawAxisTris(e, u0, tri, depthTest: false, flat: true)
    }
    /// 軸の名前の文字の絵（数式の斜体。暗いふちどりつき。1 度だけ作る）
    func labelTexture(_ s: String, _ col: SIMD3<Float>, math: Bool = true, serif: Bool = false) -> MTLTexture? {
        let key = "\(s)|\(col)|\(math)|\(serif)"
        if let t = labelTex[key] { return t }
        let size: CGFloat = 96
        let name = ["KaTeX_Math-Italic", "STIXTwoText-Italic", "Georgia-Italic"].first { (CTFontCopyPostScriptName(CTFontCreateWithName($0 as CFString, 12, nil)) as String) == $0 } ?? "Georgia-Italic"
        // 軸の名前は数式の斜体、目印の番号と ✓ はふつうの太字（数式の書体だと ✓ が √ のように見える）
        let font = serif ? CTFontCreateWithName("Baskerville-SemiBold" as CFString, size * 0.95, nil)   // 英語モードの極の名前（セリフ体）
            : math ? CTFontCreateWithName(name as CFString, size, nil) : (CTFontCreateUIFontForLanguage(.emphasizedSystem, size * 0.9, nil) ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size * 0.9, nil))
        func line(_ stroke: Bool) -> CTLine {
            var a: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font]
            let c = CGColor(srgbRed: CGFloat(col.x), green: CGFloat(col.y), blue: CGFloat(col.z), alpha: 1), dark = CGColor(srgbRed: 3 / 255, green: 7 / 255, blue: 18 / 255, alpha: 0.92)
            a[NSAttributedString.Key(kCTForegroundColorAttributeName as String)] = stroke ? dark : c
            if stroke { a[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = 22.0; a[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = dark }
            let m = NSMutableAttributedString(string: s, attributes: a)
            // 通った極・目印の ✓ だけ蛍光の黄緑（名前はその色のまま）
            if !stroke && s.hasPrefix("✓") { m.addAttribute(NSAttributedString.Key(kCTForegroundColorAttributeName as String), value: CGColor(srgbRed: 0.64, green: 1.0, blue: 0.24, alpha: 1), range: NSRange(location: 0, length: 1)) }
            return CTLineCreateWithAttributedString(m)
        }
        let fill = line(false), bounds = CTLineGetBoundsWithOptions(fill, .useGlyphPathBounds)
        let check = s.hasPrefix("✓"), pad: CGFloat = check ? 40 : 18, W = Int(ceil(bounds.width + pad * 2)), H = Int(ceil(size * (check ? 1.55 : 1.3)))
        var px = [UInt8](repeating: 0, count: W * H * 4)
        guard let ctx = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        if check {
            // 通った極・目印：蛍光の黄緑の長丸で囲む（中はうすく光らせる）
            let r = CGRect(x: 8, y: 8, width: CGFloat(W) - 16, height: CGFloat(H) - 16), path = CGPath(roundedRect: r, cornerWidth: r.height / 2, cornerHeight: r.height / 2, transform: nil)
            ctx.addPath(path); ctx.setFillColor(CGColor(srgbRed: 0.64, green: 1.0, blue: 0.24, alpha: 0.10)); ctx.fillPath()
            ctx.addPath(path); ctx.setStrokeColor(CGColor(srgbRed: 0.02, green: 0.04, blue: 0.08, alpha: 0.7)); ctx.setLineWidth(12); ctx.strokePath()
            ctx.addPath(path); ctx.setStrokeColor(CGColor(srgbRed: 0.64, green: 1.0, blue: 0.24, alpha: 1)); ctx.setLineWidth(6); ctx.strokePath()
        }
        ctx.textPosition = CGPoint(x: pad - bounds.minX, y: (CGFloat(H) - bounds.height) / 2 - bounds.minY)
        CTLineDraw(line(true), ctx)
        ctx.textPosition = CGPoint(x: pad - bounds.minX, y: (CGFloat(H) - bounds.height) / 2 - bounds.minY)
        CTLineDraw(fill, ctx)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: W, height: H, mipmapped: false); d.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: d) else { return nil }
        tex.replace(region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, withBytes: px, bytesPerRow: W * 4)   // 記憶の 1 行目が絵の上（そのまま送る）
        labelTex[key] = tex
        return tex
    }
    /// 描いた絵 src を、鏡を広げながら dst へ
    func mirrorPass(_ cb: MTLCommandBuffer, _ src: MTLTexture, _ dst: MTLTexture) {
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = dst; rp.colorAttachments[0].loadAction = .dontCare; rp.colorAttachments[0].storeAction = .store
        guard let f = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        // y：周辺減光とコントラスト（ダイブで寄るほど。黒をより黒く・端を暗く）、z：横÷縦
        var k = SIMD4<Float>(Float(diveMirror), Float(Self.diveEase(dvT).1), Float(src.width) / Float(max(1, src.height)), 1)
        f.setRenderPipelineState(mirPipe); f.setFragmentTexture(src, index: 0); f.setFragmentBytes(&k, length: 16, index: 0)
        f.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); f.endEncoding()
    }
    /// 札を 1 枚：c を真ん中に、いつも画面に向く板で（大きさは画面の上でだいたい同じに。k で倍率）
    func drawLabel(_ e: MTLRenderCommandEncoder, _ s: String, _ col: SIMD3<Float>, _ c: SIMD3<Double>, k: Double = 1, math: Bool = true, serif: Bool = false) {
        guard let tex = labelTexture(s, col, math: math, serif: serif) else { return }
        let (eye, Rv, Uv, _) = camBasis()
        let dist = simd_length(eye - c), hgt = 0.075 * dist / 5.5 * 2.6 * k, wid = hgt * Double(tex.width) / Double(tex.height)
        let rx = Rv * (wid / 2 * mirrorX), uy = Uv * (hgt / 2)
        func lv(_ p: SIMD3<Double>, _ uv: SIMD2<Float>) -> HLLabelVert { HLLabelVert(p: SIMD4(SIMD3<Float>(p), 1), uv: SIMD4(uv.x, uv.y, 0, 0)) }
        var q = [lv(c - rx - uy, [0, 1]), lv(c + rx - uy, [1, 1]), lv(c + rx + uy, [1, 0]), lv(c - rx - uy, [0, 1]), lv(c + rx + uy, [1, 0]), lv(c - rx + uy, [0, 0])]
        e.setVertexBytes(&q, length: MemoryLayout<HLLabelVert>.stride * 6, index: 0); e.setFragmentTexture(tex, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
    }
    func tickGlint(_ eye: SIMD3<Double>, _ Rv: SIMD3<Double>, _ Uv: SIMD3<Double>, _ key: SIMD3<Double>) -> Float {
        let now = nowT, dt = max(0, min(0.1, now - glintLast)); glintLast = now
        if abs(now - glintT) >= 0.1 { glintT = now; glintNow = glintMeasure(eye, Rv, Uv, key) }
        // 反射カット：強いと判断したら、まず 1 秒あまりテカーッと見せてから、さっと切る。その向きにいる間も 7〜12 秒に 1 回テカーッと光らせる。
        //   十分弱くなったと判断したら戻す。切る値と戻す値を離して、行き来してちらつかないように
        if glintNow >= Self.glintHi {
            if !glintCut { glintCut = true; glintFlashT = now - 0.2; glintNext = now + Double.random(in: 7...12) }   // 入った時は、もう光っているので、光り始めから
        } else if glintNow < Self.glintLo { glintCut = false }
        if glintCut && now >= glintNext { glintFlashT = now; glintNext = now + Double.random(in: 7...12) }
        let fa = now - glintFlashT                                        // テカーッ：0.2 秒で明るく、0.7 秒そのまま、0.4 秒で消える
        let flash = fa < 0 ? 0 : Float(smoothstep(0, 0.2, fa) * (1 - smoothstep(0.9, 1.3, fa)))
        let target: Float = glintCut ? max(0.02, flash) : 1               // ふだんは、殻が何十枚も重なって足されるので、ぐっと下げる（ほんのり残す）
        glintK += (target - glintK) * Float(1 - exp(-dt * (glintCut ? 14 : 2.2)))
        return glintK
    }
    func glintMeasure(_ eye: SIMD3<Double>, _ Rv: SIMD3<Double>, _ Uv: SIMD3<Double>, _ key: SIMD3<Double>) -> Double {
        let N = 6, shells = 7, rad = Self.R * Self.SCALE * 1.15
        var grid = [Double](repeating: 0, count: N * N)
        func pt(_ th: Double, _ ph: Double, _ la: Double) -> SIMD4<Double> {
            let st0 = sin(th), sp = sin(ph)
            return SIMD4(st0 * sp * cos(la), st0 * sp * sin(la), st0 * cos(ph), cos(th))
        }
        for t in 0..<shells {
            let th = 0.35 + (Double.pi - 0.7) * Double(t) / Double(shells - 1)
            for i in 1..<9 { let ph = Double.pi * Double(i) / 9
                for j in 0..<16 {
                    let la = 2 * Double.pi * Double(j) / 16, e = 0.02
                    let P = walkPlace(pt(th, ph, la)).0, A = walkPlace(pt(th, ph + e, la)).0, B = walkPlace(pt(th, ph, la + e)).0
                    var n = simd_cross(A - P, B - P); let nl = simd_length(n); if nl < 1e-12 { continue }; n /= nl
                    let v = simd_normalize(eye - P); if simd_dot(n, v) < 0 { n = -n }
                    func spec(_ l: SIMD3<Double>) -> Double { pow(max(0, simd_dot(n, simd_normalize(v + l))), 60) * max(0, simd_dot(n, l)) }
                    let sp = (spec(key) * 0.35 + spec(Self.glintL1)) * sin(ph)    // カメラについて回る光と、固定の光（シェーダーの L1）。極の近くは点が密なので、面積に合わせて減らす
                    let fx = (simd_dot(P, Rv) / rad * 0.5 + 0.5) * Double(N), fy = (simd_dot(P, Uv) / rad * 0.5 + 0.5) * Double(N)
                    if !fx.isFinite || !fy.isFinite || abs(fx) > 1e6 || abs(fy) > 1e6 { continue }   // 遠近で画面のはるか外へ飛んだ点は数えない
                    let gx = Int(fx), gy = Int(fy)
                    if gx >= 0 && gx < N && gy >= 0 && gy < N { grid[gy * N + gx] += sp }
                }
            }
        }
        let m = (grid.max() ?? 0) * Double(max(1, st.layers)) / Double(shells)
        if Self.glintLog && overview { print(String(format: "反射 %.1f 秒 %.2f 効き %.2f", nowT, m, glintK)) }
        return m
    }
    /// 極の色：軸の色の球層の時は、その極が乗る軸の色（アナ・カタ＝w 紫、東西＝x 赤、北南＝y 緑、天地＝z 青）。ほかは地図と同じ色
    func poleColor(_ k: Int) -> SIMD3<Float> {
        if st.coordModel == 6 { return Self.axisSignCol([3, 3, 0, 0, 1, 1, 2, 2][k], neg: k % 2 == 1) }   // なめらか：極星は軸の色（＋ はあざやか、− はくすんだ色。まわりのもやと同じ色）
        guard st.shellModeNow == 2 else { return MapRenderer.poleDotCol(k) }
        return Self.axisCol[[3, 3, 0, 0, 1, 1, 2, 2][k]]
    }
    /// 球面さんぽの目印（チェックポイント）：まだ通っていない目印は目印の色の輪、通った目印は塗りつぶしの丸と ✓。番号は地図と同じ（置いた順）
    func drawMarks(_ e: MTLRenderCommandEncoder, _ u0: HLUni) {
        guard st.marksOn || st.polesMode > 0, let src = wsrc else { return }
        let wk = src()
        let smooth = st.coordModel == 6                                  // なめらか：8 つの極星をいつも出す（向きの手がかりは色と極星だけ。「出さない」の時は出さない）
        let poles = (0..<FIXED.count).filter { st.polesMode == 2 || (st.polesMode == 1 && (smooth || wk.poles.contains($0))) }
        guard (st.marksOn && !wk.marks.isEmpty) || !poles.isEmpty else { return }
        let (eye, _, Uv, _) = camBasis()
        var tri: [HLVert] = []
        func disc(_ c: SIMD3<Double>, _ r00: Double, _ r10: Double, _ col: SIMD4<Float>) {
            let sc = max(0.004, min(1, simd_length(eye - c) / 7.5)), r0 = r00 * sc, r1 = r10 * sc   // カメラに近いと縮める（ダイブ）
            let fw = eye - c, up0 = abs(simd_normalize(fw).y) > 0.9 ? SIMD3<Double>(1, 0, 0) : SIMD3<Double>(0, 1, 0)
            let ax = simd_normalize(simd_cross(up0, fw)), ay = simd_normalize(simd_cross(fw, ax))
            for k in 0..<28 {
                let a0 = Double(k) / 28 * 2 * .pi, a1 = Double(k + 1) / 28 * 2 * .pi
                let d0: SIMD3<Double> = ax * cos(a0) + ay * sin(a0), d1: SIMD3<Double> = ax * cos(a1) + ay * sin(a1)
                let ps: [SIMD3<Double>] = [c + d0 * r0, c + d0 * r1, c + d1 * r1, c + d0 * r0, c + d1 * r1, c + d1 * r0]
                for q in ps { tri.append(HLVert(p: SIMD4(SIMD3<Float>(q), 1), n: .zero, c: col)) }
            }
        }
        var tags: [(String, SIMD3<Float>, SIMD3<Double>, Bool, Bool)] = []   // 名前・色・場所・英語（セリフ体）・極
        // 光で描く時：画面に向く板 1 枚に、cmf が色の光・十字のきらめき（通った）／光の輪（まだ）を描く
        var ctri: [HLCometVert] = []
        let now = ProcessInfo.processInfo.systemUptime
        /// 当たった瞬間の光の強さ（1 → 0、約 0.9 秒）。極は番号、目印は場所で探す（周回でチェックが消えても光る）
        func flashOf(pole k: Int) -> Float {
            guard let h = Journey.hitPulse.last(where: { $0.pole == k }) else { return 0 }
            let f = max(0, 1 - (now - h.t) / 0.9); return Float(f * f)
        }
        func flashOf(mark m: SIMD4<Double>) -> Float {
            guard let h = Journey.hitPulse.last(where: { $0.pole < 0 && simd_distance($0.p, m) < 1e-9 }) else { return 0 }
            let f = max(0, 1 - (now - h.t) / 0.9); return Float(f * f)
        }
        /// ピカッ：大きな板に、弾ける光と広がる輪
        func flash(_ c: SIMD3<Double>, _ col: SIMD3<Float>, _ fl: Float, _ big: Double) {
            guard fl > 0.001 else { return }
            let sc = max(0.004, min(1, simd_length(eye - c) / 7.5)), hs = big * sc * 2.6
            let fw = eye - c, up0 = abs(simd_normalize(fw).y) > 0.9 ? SIMD3<Double>(1, 0, 0) : SIMD3<Double>(0, 1, 0)
            let ax = simd_normalize(simd_cross(up0, fw)), ay = simd_normalize(simd_cross(fw, ax))
            func v(_ x: Double, _ y: Double) -> HLCometVert {
                HLCometVert.at(c + ax * (x * hs) + ay * (y * hs), x, y, 6, fl, SIMD4<Float>(col, 1))
            }
            ctri += [v(-1, -1), v(1, -1), v(1, 1), v(-1, -1), v(1, 1), v(-1, 1)]
        }
        func glow(_ c: SIMD3<Double>, _ col: SIMD3<Float>, _ hit: Bool, _ vis: Float, _ big: Double) {
            let sc = max(0.004, min(1, simd_length(eye - c) / 7.5)), hs = big * sc
            let fw = eye - c, up0 = abs(simd_normalize(fw).y) > 0.9 ? SIMD3<Double>(1, 0, 0) : SIMD3<Double>(0, 1, 0)
            let ax = simd_normalize(simd_cross(up0, fw)), ay = simd_normalize(simd_cross(fw, ax))
            func v(_ x: Double, _ y: Double) -> HLCometVert {
                HLCometVert.at(c + ax * (x * hs) + ay * (y * hs), x, y, hit ? 4 : 5, vis, SIMD4<Float>(col, 1))
            }
            ctri += [v(-1, -1), v(1, -1), v(1, 1), v(-1, -1), v(1, 1), v(-1, 1)]
        }
        // 8 つの極（さんぽの地図と同じ色・名前）：通った極は塗りつぶしと ✓、まだの極（いつも出す時）は輪
        let wt = MapRenderer.worldTag(st.worldR), rTag = wt.isEmpty ? "" : " " + wt   // R の世界の極：その S³ の上に描き、札に R0.2 などを添える（アナ極 +w R0.2）
        // 奥の極から描く（手前の極の玉・札がいちばん上に）。同じ所に重なった札は、いちばん手前の極のだけを出す
        let poleD = Dictionary(uniqueKeysWithValues: poles.map { ($0, simd_length(eye - wPlace(FIXED[$0].c).0)) })
        var poleTags: [(tag: (String, SIMD3<Float>, SIMD3<Double>, Bool, Bool), c: SIMD3<Double>, d: Double)] = []
        for k in poles.sorted(by: { poleD[$0]! > poleD[$1]! }) {
            // 4D の裏側（w′ が地平より小さい：赤道の極はふだんここ）でも 0.7 は残す（0.5 だと明るい殻の上で埋もれた）
            let (c, f) = wPlace(FIXED[k].c), col = poleColor(k), vis = Float((0.7 + 0.3 * f) * hzVis(FIXED[k].c)), hit = wk.poles.contains(k)
            let fl = flashOf(pole: k)
            // 光る星は足し算なので、明るい殻（黄緑・黄）の上では色が白く飛んで埋もれる：下に暗い丸を敷いて浮かせる
            if smooth && !overview { disc(c, 0, 0.15, SIMD4(col, 0.3 * vis)); disc(c, 0, 0.07, SIMD4(col, 0.75 * vis)) }   // なめらか：暗い丸は敷かず（もやに穴があいて見える）、極の色の丸を敷く
            else if !overview && !(ovMotion && st.ovView == 3 && k < 2) { disc(c, 0, 0.12, SIMD4(0.02, 0.03, 0.08, 0.6 * vis)) }
            flash(c, col, fl, 0.3)                                         // 当たった瞬間：ピカッ
            if ovMotion && st.ovView == 3 && k < 2 {                       // W 消失地図の真ん中：光は足さず、紫の点の上に赤の点を、そのままの場所に（2 つは同じ点に重なる）
                if k == 0 { disc(c, 0, 0.07, SIMD4(poleColor(1), 1)); disc(c, 0, 0.04, SIMD4(poleColor(0), 1)) }
                let pn = (st.poleEN ? MapRenderer.poleNameEN(FIXED[k]) : MapRenderer.poleName(FIXED[k])) + " " + MapRenderer.poleAxis(FIXED[k]) + rTag
                tags.append((hit ? "✓" + pn : pn, col, c + Uv * (k == 0 ? 0.2 : -0.2), st.poleEN, true))
                continue
            }
            if overview && k < 2 { disc(c, 0, 0.1, SIMD4(col, 0.45 * vis)); disc(c, 0, 0.055, SIMD4(col, vis)) }   // 地図の赤玉・紫玉：玉のまわりの殻（だいだい・黄色）に色が負けないよう、光の下に玉の色の丸を敷く
            if !overview && k < 2 { disc(c, 0, 0.16, SIMD4(col, 0.25 * vis)); disc(c, 0, 0.08, SIMD4(col, 0.6 * vis)) }   // ダイブ画面の赤星・紫星：光のにじみで、遠くでも見える
            if st.symGlow { glow(c, col, hit || smooth, vis, 0.3 * Double(1 + 0.8 * fl)) }   // 光る星（極の色がほんのり。光っている間は少し大きく）
            else if hit { disc(c, 0, 0.11, SIMD4(col, 0.25 * vis)); disc(c, 0, 0.06, SIMD4(col, vis)); disc(c, 0.06, 0.072, SIMD4(1, 1, 1, 0.9 * vis)) }
            else { disc(c, 0, 0.06, SIMD4(col, 0.14 * vis)); disc(c, 0.045, 0.062, SIMD4(col, 0.9 * vis)) }
            let pn = (st.poleEN ? MapRenderer.poleNameEN(FIXED[k]) : MapRenderer.poleName(FIXED[k])) + " " + MapRenderer.poleAxis(FIXED[k]) + rTag
            if hzVis(FIXED[k].c) > 0.5 { poleTags.append(((hit ? "✓" + pn : pn, col, c + Uv * 0.15, st.poleEN, true), c, poleD[k]!)) }   // 名前は極の色、✓ だけ蛍光（labelTexture）。地平球の先は札も出さない
        }
        // 軸がこちらを向くと、その軸の上の極（W-Z 90° ならアナ・カタ・天・地）が画面の同じ所に重なり、札が読めなくなる：より手前の極と目から見て同じ向き（約 2°）の札は出さない
        for (i, p) in poleTags.enumerated() {
            let dir = simd_normalize(p.c - eye)
            let hidden = poleTags.indices.contains { j in j != i && poleTags[j].d < p.d - 1e-6 && simd_dot(simd_normalize(poleTags[j].c - eye), dir) > cos(0.035) }
            if !hidden { tags.append(p.tag) }
        }
        for (i, m) in wk.marks.enumerated() where st.marksOn {
            let (c, f) = wPlace(m), col = Journey.markColor(i), vis = Float((0.5 + 0.5 * f) * hzVis(m))
            let hit = i < wk.hit.count && wk.hit[i]
            let fl = flashOf(mark: m)
            flash(c, SIMD3(1, 1, 1), fl, 0.27)                                // 目印は白く光る
            if st.symGlow { glow(c, col, hit, vis, 0.27 * Double(1 + 0.8 * fl)) }
            else if hit {
                disc(c, 0, 0.12, SIMD4(col, 0.28 * vis))                       // にじみ
                disc(c, 0, 0.068, SIMD4(col, vis))                             // 塗りつぶし
                disc(c, 0.068, 0.082, SIMD4(1, 1, 1, 0.9 * vis))               // 白いふち
            } else {
                disc(c, 0, 0.07, SIMD4(col, 0.16 * vis))                       // うすい中
                disc(c, 0.055, 0.075, SIMD4(col, 0.95 * vis))                  // 輪
            }
            if hzVis(m) > 0.5 { tags.append((hit ? "✓\(i + 1)" : "\(i + 1)", col, c + Uv * 0.15, false, false)) }   // 番号は目印の色、✓ だけ蛍光
        }
        var u = u0; u.model = matrix_identity_float4x4; u.g.z = 0; u.cut = .zero
        if !tri.isEmpty {
            e.setRenderPipelineState(alphaPipe); e.setDepthStencilState(depthAlways)
            tri.withUnsafeBytes { b in if let buf = device.makeBuffer(bytes: b.baseAddress!, length: b.count, options: .storageModeShared) { e.setVertexBuffer(buf, offset: 0, index: 0) } }
            e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: tri.count)
        }
        if !ctri.isEmpty {                                              // 光の極・目印（足し合わせ）
            e.setRenderPipelineState(cometPipe); e.setDepthStencilState(depthAlways)
            ctri.withUnsafeBytes { b in if let buf = device.makeBuffer(bytes: b.baseAddress!, length: b.count, options: .storageModeShared) { e.setVertexBuffer(buf, offset: 0, index: 0) } }
            var tm = SIMD4<Float>(Float(nowT.truncatingRemainder(dividingBy: 1000)), 0, 0, 0)
            e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&tm, length: 16, index: 2)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: ctri.count)
        }
        e.setRenderPipelineState(lbPipe); e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
        let lk = side == .right && dvT > 0 ? 0.5 : 0.7                // 寄っている間も名前を（小さく）。目印の番号はこの大きさ
        for (s, col, c, en, pole) in tags { drawLabel(e, s, col, c, k: pole ? lk * 0.78 : lk, math: false, serif: en) }   // 極の名前は小さく（英語はセリフ体）
    }
    /// 軸の名前の札：矢印の先の少し外に、いつも画面に向く板で。左の z は右の w に当たるので「z(w)」（紫）
    func drawAxisLabels(_ e: MTLRenderCommandEncoder, _ u0: HLUni) {
        guard st.axes else { return }
        let (eye, Rv, Uv, _) = camBasis(), lr = leftRot()
        var items: [(String, SIMD3<Float>, SIMD3<Double>)] = []
        var itemAxis: [Int] = []                                         // 投影（新）：札ごとの軸（クリック用）
        var glowIdx = Set<Int>()                                         // 光らせる札（マウスを乗せた札）
        var zwItem = -1                                                  // 投影（新）以外：縦の札（z(w)／z）の番号（右の札とつながる。入れかえると光る）
        var rightItem: [Int: Int] = [:]                                  // 右の札の番号 → 軸（押して w と入れかえる）
        let pairV = st.rightHover == 2 || st.rightHover == 3 || st.swapFlash()   // 左の縦の札を光らせる：右の z・w を指している・入れかえた直後
        if sinkRightView() {                                             // 両方（新）の右の見方：4 本の札（w は目が半分までは z(w)、z は半分から）
            let kk = st.zwEyeNow()
            for k in 0..<4 {
                if k == 2 && kk < 0.3 { continue }
                let b = sinkAxisDir(k); guard simd_length(b) > 0.05 else { continue }
                rightItem[items.count] = k
                items.append((k == 3 && kk < 0.3 ? "z(w)" : Self.axisName[k], Self.axisCol[k], b * Self.AXL + simd_normalize(b) * 0.2))
            }
        } else if side == .left && st.p3 {                        // 投影（新）の札（クリックで、その軸へつぶれを移す。指している札は【 】で）
            let swZ = st.wSwapNow()                                       // アナロジーを捨てるモード：縦の z(w) は z と呼ぶ
            for k in 0..<4 where k != st.hide3 {                           // つぶれを移した軸の札は消す
                var e4 = SIMD4<Double>(0, 0, 0, 0); e4[k] = 1
                let b = toL3(st.rot4(e4)); guard simd_length(b) > 0.1 else { continue }
                let nm = k == 3 ? (st.hide3 == 2 ? (swZ ? "z" : "z(w)") : "w") : Self.axisName[k]
                if k == st.hoverAxis || k == st.rightHover || (k == 3 && st.hide3 == 2 && pairV) { glowIdx.insert(items.count) }   // 指している札・右で指している軸の札・入れかえた縦の札は光らせる
                items.append((nm, Self.axisCol[k == 3 && swZ ? 2 : k], b * Self.AXL + simd_normalize(b) * 0.2)); itemAxis.append(k)
            }
            if let zb = zHintTip(), st.zwEyeNow() > 0.4 { items.append((Self.axisName[st.hide3], Self.axisCol[st.hide3], zb + simd_normalize(zb) * 0.2)); itemAxis.append(-1) }
        } else if side == .left && st.lzw == 6 {                        // 両方（新）の札
            let kk = st.zwEyeNow()
            for k in 0..<4 {
                if k == 2 && kk < 0.3 { continue }
                let b = sinkDir6(k); guard simd_length(b) > 0.08 else { continue }
                items.append((k == 3 && kk < 0.3 ? "z(w)" : Self.axisName[k], Self.axisCol[k], b * Self.AXL + simd_normalize(b) * 0.2))
            }
        } else if side == .left && st.lzw == 7 {                        // 軸入れかえ：今の組の 3 本の札
            for k in axVisible() {
                var e4 = SIMD4<Double>(0, 0, 0, 0); e4[k] = 1
                let b = axToL(st.rot4(e4)); guard simd_length(b) > 0.05 else { continue }
                items.append((Self.axisName[k], Self.axisCol[k], b * Self.AXL + simd_normalize(b) * 0.2))
            }
        } else if side == .left && st.lzw == 5 {                        // 4 軸（斜め）：4 本の札（クリックで、その軸を斜めに）
            for k in 0..<4 {                                             // 体の軸の今の向きで組み直す（回したあとの縦の軸は z になる、など）
                var e4 = SIMD4<Double>(0, 0, 0, 0); e4[k] = 1; let b = d5(st.rot4(e4)); guard simd_length(b) > 0.1 else { continue }
                items.append((Self.axisName[k], Self.axisCol[k], b * Self.AXL + simd_normalize(b) * 0.2))
            }
        } else if side == .left {
            let zk = morphedAxis()                                       // 投影（回転）の z を見る目：この軸の所に z を出している（−1 なし）
            let swZ = st.wSwapNow()                                      // アナロジーを捨てるモード：縦は右の z と同じ軸
            if let zb = zHintTip(), st.zwEyeNow() > 0.4 { items.append(("z", Self.axisCol[2], zb + simd_normalize(zb) * 0.2)) }   // 斜めの z の札
            for k in 0..<3 {
                let d = leftAxisDir(k) * ((Self.AXL + 0.2) * (st.lzw == 6 && k == zk ? st.zwSign : 1)), vz = thirdIsZ() || swZ
                if k == 2 { zwItem = items.count } else if k == st.rightHover && k != zk { glowIdx.insert(items.count) }   // 右で x・y を指している：左の同じ札も光らせる
                items.append((k == 2 ? (vz ? "z" : "z(w)") : (k == zk ? "z" : Self.axisName[k]), Self.axisCol[k == 2 ? (vz ? 2 : 3) : (k == zk ? 2 : k)], lr * d))
            }
        }
        else { for k in 0..<4 { let tip = axis4(k, 1), dir = simd_normalize(tip + SIMD3(1e-9, 0, 0)); if side == .right { rightItem[items.count] = k }; items.append((Self.axisName[k], Self.axisCol[k], tip + dir * 0.2)) } }
        if zwItem >= 0 && pairV && side == .left && !overview { glowIdx.insert(zwItem) }   // 右の z・w を指している・入れかえた直後：縦の札を光らせる
        if side == .right && !overview { for (ii, k) in rightItem where k == st.rightHover { glowIdx.insert(ii) } }   // 右で指している札

        var u = u0; u.model = matrix_identity_float4x4
        e.setRenderPipelineState(lbPipe); e.setDepthStencilState(depthAlways)
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
        if side == .left && !overview { HyperLabState.leftAxisHit = [:] }
        if side == .right && !overview { HyperLabState.rightAxisHit = [:] }
        for (ii, (s, col0, c0)) in items.enumerated() {
            let glow = glowIdx.contains(ii), col = glow ? simd_mix(col0, SIMD3<Float>(1, 1, 1), SIMD3<Float>(repeating: 0.55)) : col0   // 光らせる札は白っぽく明るく
            guard let tex = labelTexture(s, col) else { continue }
            var c = c0
            let dist = simd_length(eye - c), hgt = 0.075 * dist / 5.5 * 2.6 * (overview ? 0.72 : 1) * (glow ? 1.45 : 1), wid = hgt * Double(tex.width) / Double(tex.height)   // 画面の上でだいたい同じ大きさに（地図は小さめ）
            let rx = Rv * (wid / 2 * mirrorX), uy = Uv * (hgt / 2)
            // 文字が画面の外へ切れないよう、内側へ寄せる（地図の左上の見出しにも重ねない）
            if overview || dvT <= 0 {
                func ndc(_ p: SIMD3<Double>) -> SIMD2<Double>? { let q = u0.mvp * SIMD4<Float>(SIMD3<Float>(p), 1); return q.w > 1e-4 ? SIMD2(Double(q.x / q.w), Double(q.y / q.w)) : nil }
                if let n0 = ndc(c), let nr = ndc(c + rx), let nu = ndc(c + uy) {
                    let sx = nr.x - n0.x, sy = nu.y - n0.y, mx = 1 - abs(sx) * 1.2, my = 1 - abs(sy) * 1.2
                    let nx = max(-mx, min(mx, n0.x)); var ny = max(-my, min(my, n0.y))
                    if overview && nx < -0.66 && ny > 0.7 { ny = 0.7 }
                    if abs(sx) > 1e-9 { c += rx * ((nx - n0.x) / sx) }
                    if abs(sy) > 1e-9 { c += uy * ((ny - n0.y) / sy) }
                }
            }
            if side == .right && !overview && dvT <= 0, let k = rightItem[ii] {   // 右の札の画面の位置（押して w と入れかえる。ダイブ中は押せない）
                let q = u0.mvp * SIMD4<Float>(SIMD3<Float>(c), 1)
                if q.w > 1e-4 { HyperLabState.rightAxisHit[k] = CGPoint(x: Double(q.x / q.w + 1) / 2, y: Double(1 - q.y / q.w) / 2) }
            }
            let hitKey = st.p3 ? (ii < itemAxis.count ? itemAxis[ii] : -1) : ii == zwItem ? 2 : ii
            if side == .left && !overview && hitKey >= 0 && (ii < 2 || ii == zwItem || st.lzw == 5 || st.p3) {   // 札の画面の位置（クリックで軸を化けさせる・斜めにする・つぶれを移す）
                let q = u0.mvp * SIMD4<Float>(SIMD3<Float>(c), 1)
                if q.w > 1e-4 { HyperLabState.leftAxisHit[hitKey] = CGPoint(x: Double(q.x / q.w + 1) / 2, y: Double(1 - q.y / q.w) / 2) }
            }
            func lv(_ p: SIMD3<Double>, _ uv: SIMD2<Float>) -> HLLabelVert { HLLabelVert(p: SIMD4(SIMD3<Float>(p), 1), uv: SIMD4(uv.x, uv.y, 0, 0)) }
            var q = [lv(c - rx - uy, [0, 1]), lv(c + rx - uy, [1, 1]), lv(c + rx + uy, [1, 0]), lv(c - rx - uy, [0, 1]), lv(c + rx + uy, [1, 0]), lv(c - rx + uy, [0, 0])]
            e.setVertexBytes(&q, length: MemoryLayout<HLLabelVert>.stride * 6, index: 0); e.setFragmentTexture(tex, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        }
    }
    /// 平面で切る：平面の向きと位置を定数へ（左右とも。くさびは右だけ、別に）。画面に固定は手前・右・上、物体に固定は x・y・z（左は球と一緒に傾く）
    func planeCut(_ u: inout HLUni) {
        if overview && ovWedgeK > 0.005 && ovWedgeK >= ovCutK {           // 見せ場：地球の断面図のように、YZ の面ともう 1 枚の面で、カメラの側を 90° 開く
            let cb0 = camBasis(), (c, t) = st.ovView == 3 ? (cb0.3, cb0.1) : ovWedgeAxes(), h = Double.pi / 4 * ovWedgeK     // 閉じた所から、c を中心に開いていく（W はカメラの正面を開く）
            let n1: SIMD3<Double> = c * sin(h) - t * cos(h), n2: SIMD3<Double> = c * sin(h) + t * cos(h)
            u.cut = SIMD4(4, Float(n2.x), Float(n2.y), Float(n2.z)); u.cutN = SIMD4(SIMD3<Float>(n1), 0)
            return
        }
        if overview && ovCutK > 0.001 {                                   // 地図の断面のカット：手前の半分を、カメラに向いた平面で切る
            let rad = Self.R * Self.SCALE * 1.15, cb0 = camBasis(), a = nowT * 0.45, sw = 0.75 * ovSpinK         // 回る断面：切る面がカメラの正面のまわりをゆっくり回る
            let cn: SIMD3<Double> = cb0.3 * cos(sw) + (cb0.1 * cos(a) + cb0.2 * sin(a)) * sin(sw)
            u.cut = SIMD4(3, 0, 0, 0); u.cutN = SIMD4(SIMD3<Float>(simd_normalize(cn)), Float((1 - ovCutK) * rad))
            return
        }
        guard st.cutOn && st.cutKind == 1 && dvT == 0 else { return }   // ダイブ中（ダイブ画面も）は切らない
        let (_, Rv, Uv, Bv) = camBasis()
        var n: SIMD3<Double>
        switch st.cutRef {
        case 0: n = [Bv, Rv, Uv][max(0, min(2, st.planeDir))]                 // 画面に固定：手前・右・上
        case 1, 3: var a = SIMD3<Double>(0, 0, 0); a[max(0, min(2, st.planeAx))] = 1; n = side == .left ? leftRot() * a : a   // 物体に固定：x・y・z（3D は平面では物体に固定と同じ）
        default: n = side == .left ? leftRot() * st.planeN : st.planeN    // ポリゴンカット：押した時の手前（そのあとは超球に固定）
        }
        let rad = side == .left ? Self.R * 1.05 : Self.R * Self.SCALE * 1.08
        u.cut = SIMD4(3, 0, 0, 0); u.cutN = SIMD4(SIMD3<Float>(simd_normalize(n)), Float(st.cutPos * rad))
    }
    /// 線を、カメラに向いた細い帯に（光は当てない）
    static func ribbon(_ pts: [SIMD3<Double>], _ col: SIMD4<Float>, w: Double, eye: SIMD3<Double>) -> [HLVert] {
        guard pts.count >= 2 else { return [] }
        var out: [HLVert] = []; out.reserveCapacity(pts.count * 6)
        func v(_ p: SIMD3<Double>) -> HLVert { HLVert(p: SIMD4(SIMD3<Float>(p), 1), n: .zero, c: col) }
        var prev: (SIMD3<Double>, SIMD3<Double>)?
        for i in 0..<pts.count {
            let a = pts[max(0, i - 1)], b = pts[min(pts.count - 1, i + 1)], p = pts[i]
            var sd = simd_cross(b - a, eye - p); let l = simd_length(sd); sd = l < 1e-12 ? .zero : sd / l * w
            if let (pl, pr) = prev { out += [v(pl), v(pr), v(p + sd), v(pl), v(p + sd), v(p - sd)] }
            prev = (p - sd, p + sd)
        }
        return out
    }
    /// くさびの切り口の 1 枚（半球のドーム）の座標：切り口の面は「原点を通る超平面（法線 dp）の、d の側の半分」（d・dp は直交、長さ 1。物体の 4D）。
    ///   超平面の中の単位球面を、極の軸 a ＝ w の向きを超平面へ落とした向き で測る：p(θ, λ) ＝ cosθ·a ＋ sinθ·(cosλ·b1 ＋ sinλ·b2)。
    ///   こうすると w ＝ wk·cosθ で、w の高さが θ だけで決まる（殻の帯が θ の行になる）。d は a と b1 の面の中（d ＝ al·a ＋ be·b1）なので、
    ///   d の側（p·d ≧ 0）は どの θ でも λ が −L(θ)〜L(θ) の左右対称の幅になる
    typealias WedgeDome = (a: SIMD4<Double>, b1: SIMD4<Double>, b2: SIMD4<Double>, al: Double, be: Double, wk: Double)
    static func wedgeDome(d: SIMD4<Double>, dp: SIMD4<Double>) -> WedgeDome {
        func pick(_ used: [SIMD4<Double>]) -> SIMD4<Double> {            // used のどれとも直交する向きを 1 本
            var best = SIMD4<Double>(), bl: Double = 0
            for k in 0..<4 {
                var v = SIMD4<Double>(); v[k] = 1
                for b in used { v -= b * simd_dot(v, b) }
                let l: Double = simd_length(v); if l > bl { bl = l; best = v / l }
            }
            return best
        }
        var a: SIMD4<Double> = SIMD4<Double>(0, 0, 0, 1) - dp * dp.w
        let wk: Double = simd_length(a)
        if wk > 1e-6 { a /= wk } else { a = d }                          // 超平面がまるごと w ＝ 0：軸はどれでも
        let al: Double = simd_dot(a, d)
        var b1: SIMD4<Double> = d - a * al
        let be: Double = simd_length(b1)
        if be > 1e-9 { b1 /= be } else { b1 = pick([dp, a]) }
        return (a, b1, pick([dp, a, b1]), al, be, wk > 1e-6 ? wk : 0)
    }
    /// θ の行での λ の半分の幅 L：p·d ＝ al·cosθ ＋ be·sinθ·cosλ ≧ 0 の所
    static func wedgeL(_ dm: WedgeDome, _ th: Double) -> Double {
        let num: Double = -dm.al * cos(th), den: Double = dm.be * sin(th)
        if den < 1e-12 { return num <= 1e-12 ? .pi : 0 }
        return acos(max(-1, min(1, num / den)))
    }
    /// ドームがある θ の範囲：d は a から θd ＝ atan2(be, al) の所なので、d の側は θd ± 90° の中（その外の行は 切り口の外）
    static func wedgeRange(_ dm: WedgeDome) -> (lo: Double, hi: Double) {
        let td: Double = atan2(dm.be, dm.al)
        return (max(0, td - .pi / 2), min(.pi, td + .pi / 2))
    }
    /// ドームの点：θ（極の軸 a からの角度 0〜π）と t（−1〜1。その行の λ の幅の中の位置。±1 がふち）
    static func wedgePoint(_ dm: WedgeDome, _ th: Double, _ t: Double) -> SIMD4<Double> {
        let la: Double = wedgeL(dm, th) * t
        let ring: SIMD4<Double> = dm.b1 * cos(la) + dm.b2 * sin(la)
        return dm.a * cos(th) + ring * sin(th)
    }
    /// くさびの 2 枚の切り口の向き（物体の 4D。d：面が広がる向き、dp：面の法線）と、ふちの大円の 2 本の軸。
    ///   物体に固定・ポリゴンカット：芯の面のまわりの角度。3D：絵の x・y・z 軸のまわり（芯は その軸と 見る人の w′。回した後の向きを物体へ戻す）
    func wedgeFaces() -> (faces: [(d: SIMD4<Double>, dp: SIMD4<Double>)], rim: (SIMD4<Double>, SIMD4<Double>)) {
        let half: Double = st.cutWDeg * .pi / 360
        func e4(_ i: Int) -> SIMD4<Double> { var v = SIMD4<Double>(); v[i] = 1; return v }
        if st.cutRef == 0 {
            // 画面に固定：見る人から見た向き（0° ＝ 手前・90° ＝ 右）で、画面の上向きの軸のまわりに切る（シェーダーの u.cut.x ＝ 1 と同じ）。
            //   切り口は 絵の中の平らな板 2 枚（3D のくさびと同じく、4D では 原点を通る超平面の半分）。カメラを回すと 板は画面について回り、もようが流れる
            let mi = effM.inverse, a0: Double = st.cutAngDeg * .pi / 180
            let cb = camBasis(), Rv: SIMD3<Double> = cb.1, Uv: SIMD3<Double> = cb.2, Bv: SIMD3<Double> = simd_cross(Rv, Uv)
            func obj(_ v: SIMD3<Double>) -> SIMD4<Double> { simd_normalize(mi * SIMD4<Double>(v.x, v.y, v.z, 0)) }
            func dir(_ a: Double) -> SIMD3<Double> { Bv * cos(a) + Rv * sin(a) }
            let fs = [-1.0, 1.0].map { (sg: Double) -> (d: SIMD4<Double>, dp: SIMD4<Double>) in
                let ang: Double = a0 + sg * half
                return (obj(dir(ang)), obj(dir(ang + .pi / 2)))
            }
            return (fs, (obj(Uv), simd_normalize(mi * e4(3))))
        }
        if st.cutRef == 3 {
            let mi = effM.inverse, k = st.cut3Axis, a0: Double = st.cutAngDeg * .pi / 180
            func obj(_ v: SIMD3<Double>) -> SIMD4<Double> { simd_normalize(mi * SIMD4<Double>(v.x, v.y, v.z, 0)) }
            let fs = [-1.0, 1.0].map { (sg: Double) -> (d: SIMD4<Double>, dp: SIMD4<Double>) in
                let ang: Double = a0 + sg * half
                return (obj(HyperLabState.cut3Dir(ang, k)), obj(HyperLabState.cut3Dir(ang + .pi / 2, k)))
            }
            return (fs, (simd_normalize(mi * e4(k)), simd_normalize(mi * e4(3))))
        }
        let phi0: Double = st.cutRef == 2 ? st.cutPhi : st.cutAngDeg * .pi / 180
        let (pp, qq) = HyperLabState.spinePQ(st.cutSpine)
        let ax: [Int] = (0..<4).filter { $0 != pp && $0 != qq }
        let fs = [-1.0, 1.0].map { (sg: Double) -> (d: SIMD4<Double>, dp: SIMD4<Double>) in
            let ang: Double = phi0 + sg * half
            var dp = SIMD4<Double>(); dp[pp] = sin(ang); dp[qq] = cos(ang)   // 角度の面の中で d に垂直
            return (st.spineDir(ang), dp)
        }
        return (fs, (e4(ax[0]), e4(ax[1])))
    }
    /// ドームの上の帯の並び（θ の区間）。kind：0 すき間・1 殻の帯（col）・2 なめらか（点ごとの色）
    func wedgeStrips(_ dm: WedgeDome) -> [(t0: Double, t1: Double, kind: Int, col: SIMD3<Float>)] {
        let R = Self.R, rg = Self.wedgeRange(dm), tMin: Double = rg.lo, tMax: Double = rg.hi, step: Double = 3 * .pi / 180
        var out: [(t0: Double, t1: Double, kind: Int, col: SIMD3<Float>)] = []
        func add(_ a0: Double, _ b0: Double, _ kind: Int, _ col: SIMD3<Float>) {
            let a: Double = max(tMin, a0), b: Double = min(tMax, b0)      // 切り口の外の行は作らない（外の行は 1 点につぶれて、ふたのような面になってしまう）
            guard b - a > 1e-6 else { return }
            let n = max(1, Int(((b - a) / step).rounded(.up)))
            for i in 0..<n { out.append((a + (b - a) * Double(i) / Double(n), a + (b - a) * Double(i + 1) / Double(n), kind, col)) }
        }
        let zero = SIMD3<Float>(0, 0, 0)
        if st.coordModel == 6 { add(tMin, tMax, 2, zero); return out }
        let list = layerList()
        let ths: [Double] = list.map { acos(min(1, abs($0.w) / R)) }
        let uniq: [Double] = Array(Set(ths.map { ($0 * 1e6).rounded() / 1e6 })).sorted()
        let del: Double = 0.24 * (uniq.count > 1 ? uniq[1] - uniq[0] : 0.2)
        var bands: [(Double, Double, SIMD3<Float>)] = []
        for (i, sh) in list.enumerated() {
            let big: Double = sh.w < 0 ? .pi - ths[i] : ths[i]              // w の極からの角度（w ＝ R cosΘ）
            let c0: Double = cos(max(0, big - del)), c1: Double = cos(min(.pi, big + del))   // 帯の w の上と下（R の単位）
            let col: SIMD3<Float> = simd_min(sh.col * 1.25, SIMD3<Float>(repeating: 1))
            if dm.wk < 1e-6 { if c0 >= 0 && c1 <= 0 { bands.append((tMin, tMax, col)) }; continue }   // このドームは全部 w ＝ 0：赤道の殻の帯だけ
            let hi: Double = min(1, c0 / dm.wk), lo: Double = max(-1, c1 / dm.wk)   // ドームの上では w ＝ wk·cosθ
            if hi > lo { bands.append((acos(hi), acos(lo), col)) }
        }
        bands.sort { $0.0 < $1.0 }
        var cur: Double = tMin
        for bd in bands {
            if bd.0 > cur { add(cur, min(bd.0, tMax), 0, zero) }
            let s0: Double = max(cur, bd.0), s1: Double = min(tMax, bd.1)
            if s1 > s0 { add(s0, s1, 1, bd.2); cur = s1 }
        }
        add(cur, tMax, 0, zero)
        return out
    }
    /// くさびの切り口だけ（右。物体に固定・ポリゴンカット・3D）：超球面 S³ をくさびで切った 2 枚の切り口。どちらも半球のドームで、芯の面の大円をふちに共有する。
    ///   超球と同じ 4D の回転・遠近で写す（取り出した まんまの形）。芯に w′ が入る時（3D のくさびはいつも）、w′ を真横から見るので 平らな板 2 枚（開いた本）、
    ///   物体に固定は 4D で回すとふくらむ。殻の所は殻の色の帯、あいだは うすいガラス。なめらかは 4 軸の色まぜ
    func drawWedgeFaces(_ e: MTLRenderCommandEncoder, _ u0: HLUni) {
        let R = Self.R, (eye, _, _, _) = camBasis()
        let wf = wedgeFaces()
        var solid: [HLVert] = [], glass: [HLVert] = []
        // 4D の手前（w′ が大きい）ほど、ほんの少しカメラへ寄せる：平らに重なった時に、手前の面が上に来る（ちらつかない）
        func place(_ p: SIMD4<Double>) -> SIMD3<Double> {
            let v: SIMD4<Double> = effM * (p * R) + effTr
            let s: Double = effCamW / max(effClamp, effCamW - v.w) * Self.SCALE
            let P: SIMD3<Double> = SIMD3<Double>(v.x, v.y, v.z) * s
            let te: SIMD3<Double> = eye - P, l: Double = simd_length(te)
            return l > 1e-9 ? P + te * (0.004 * Self.SCALE * v.w / l) : P
        }
        func shade(_ n: SIMD3<Double>, _ P: SIMD3<Double>) -> Float {
            let ln: Double = simd_length(n), te: SIMD3<Double> = eye - P, le: Double = simd_length(te)
            guard ln > 1e-12, le > 1e-9 else { return 0.85 }
            return Float(0.5 + 0.5 * abs(simd_dot(n, te)) / (ln * le))
        }
        let look = st.wedgeLookNow
        if look == 7 || look == 11 { drawWedgeRibbonFaces(e, u0, cloth: look == 7); return }   // リボン・スペースリボン：輪切りの切り口の面と同じシェーダーで
        if [3, 9, 10, 12].contains(look) { drawWedgeLines(e, u0, look: look); return }
        let gapCol = look == 0 ? SIMD3<Float>(0.035, 0.04, 0.055) : SIMD3<Float>(0.10, 0.13, 0.20)
        let nb = 48
        for f in wf.faces {
            let dm = Self.wedgeDome(d: f.d, dp: f.dp)
            for sp in wedgeStrips(dm) {
                if sp.kind == 0 && look == 2 { continue }                 // 帯だけ：すき間は描かない
                if Self.wedgeL(dm, sp.t0) < 1e-9 && Self.wedgeL(dm, sp.t1) < 1e-9 { continue }   // この行は切り口の外
                var q0: [SIMD4<Double>] = [], q1: [SIMD4<Double>] = [], r0: [SIMD3<Double>] = [], r1: [SIMD3<Double>] = []
                for j in 0...nb {
                    let t: Double = Double(j) / Double(nb) * 2 - 1
                    let a4 = Self.wedgePoint(dm, sp.t0, t), b4 = Self.wedgePoint(dm, sp.t1, t)
                    q0.append(a4); q1.append(b4); r0.append(place(a4)); r1.append(place(b4))
                }
                func vert(_ P: SIMD3<Double>, _ p4: SIMD4<Double>, _ k: Float) -> HLVert {
                    let base: SIMD3<Float> = sp.kind == 0 ? gapCol : sp.kind == 2 ? Self.smoothCol(p4) : sp.col
                    return HLVert(p: SIMD4<Float>(SIMD3<Float>(P), 1), n: .zero, c: SIMD4<Float>(base * k, sp.kind == 0 && look != 0 ? 0.3 : 1))
                }
                var v0: [HLVert] = [], v1: [HLVert] = []
                for j in 0...nb {
                    let ja = max(0, j - 1), jb = min(nb, j + 1), up: SIMD3<Double> = r1[j] - r0[j]
                    v0.append(vert(r0[j], q0[j], shade(simd_cross(up, r0[jb] - r0[ja] + r1[jb] - r1[ja]), r0[j])))
                    v1.append(vert(r1[j], q1[j], shade(simd_cross(up, r0[jb] - r0[ja] + r1[jb] - r1[ja]), r1[j])))
                }
                var tri: [HLVert] = []; tri.reserveCapacity(nb * 6)
                for j in 0..<nb { tri += [v0[j], v1[j], v1[j + 1], v0[j], v1[j + 1], v0[j + 1]] }
                if sp.kind == 0 && look != 0 { glass += tri } else { solid += tri }
            }
        }
        // ふち：芯の面の大円（2 枚のドームが つながる所）
        let rim: [SIMD3<Double>] = (0...144).map { (j: Int) -> SIMD3<Double> in
            let f: Double = Double(j) / 144 * 2 * .pi; return place(wf.rim.0 * cos(f) + wf.rim.1 * sin(f))
        }
        if look != 2 { solid += Self.ribbon(rim, SIMD4<Float>(0.95, 0.97, 1.0, 0.9), w: 0.011, eye: eye) }
        var u = u0; u.model = matrix_identity_float4x4; u.g.z = 0; u.cut = .zero; u.hb = .zero
        for (tri, write) in [(solid, true), (glass, false)] where !tri.isEmpty {
            e.setRenderPipelineState(alphaPipe); e.setDepthStencilState(write ? depthWrite : depthRead)
            tri.withUnsafeBytes { bb in if let buf = device.makeBuffer(bytes: bb.baseAddress!, length: bb.count, options: .storageModeShared) { e.setVertexBuffer(buf, offset: 0, index: 0) } }
            e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: tri.count)
        }
    }
    /// 線（半径 rr の超球面の上の点の列）を、d の側（p·d ≧ 0）だけに切り分ける。またぐ所は 境目の点を足す
    static func wedgeClip(_ pts: [SIMD4<Double>], d: SIMD4<Double>, rr: Double) -> [[SIMD4<Double>]] {
        var out: [[SIMD4<Double>]] = [], cur: [SIMD4<Double>] = []
        for i in 0..<pts.count {
            let s1: Double = simd_dot(pts[i], d)
            if i > 0 {
                let s0: Double = simd_dot(pts[i - 1], d)
                if (s0 < 0) != (s1 < 0) {
                    let t: Double = s0 / (s0 - s1)
                    var x: SIMD4<Double> = pts[i - 1] + (pts[i] - pts[i - 1]) * t
                    x -= d * simd_dot(x, d)
                    let l: Double = simd_length(x); if l > 1e-12 { x *= rr / l }
                    cur.append(x)
                    if s1 < 0 { if cur.count > 1 { out.append(cur) }; cur = [] }
                }
            }
            if s1 >= 0 { cur.append(pts[i]) }
        }
        if cur.count > 1 { out.append(cur) }
        return out
    }
    /// くさびの切り口の 1 枚の上の線：切り口の面は「原点を通る超平面（法線 dp）の、d の側の半分」なので、
    ///   4D の切り口と同じ線（殻・経度の面・円錐・正 120 胞体の壁 ∩ 超平面）を作って、d の側だけ残す
    func wedgeCurves(d: SIMD4<Double>, dp: SIMD4<Double>) -> [(p: [SIMD4<Double>], col: SIMD3<Float>)] {
        let ax = max(0, min(3, st.cut4Axis))
        var basis: [SIMD4<Double>] = [dp]                                // dp を ax 番めの行にした 直交の行列（刃 ＝ dp·p ＝ 0）
        for k in 0..<4 where basis.count < 4 {
            var v = SIMD4<Double>(); v[k] = 1
            for b in basis { v -= b * simd_dot(v, b) }
            if simd_length(v) > 1e-6 { basis.append(simd_normalize(v)) }
        }
        guard basis.count == 4 else { return [] }
        var rows: [SIMD4<Double>] = [], rest = 1
        for r in 0..<4 { if r == ax { rows.append(dp) } else { rows.append(basis[rest]); rest += 1 } }
        let m = simd_double4x4(rows: rows)
        var out: [(p: [SIMD4<Double>], col: SIMD3<Float>)] = []
        for cv in neonCurves(m, cIn: 0) { for piece in Self.wedgeClip(cv.p, d: d, rr: Self.R) { out.append((piece, cv.col)) } }
        return out
    }
    /// くさびの切り口だけ・線の見た目（宇宙 3・リボン 7・ビーズ 9）：面は描かず、殻などが切り口で終わる切れ目の線を描く
    func drawWedgeLines(_ e: MTLRenderCommandEncoder, _ u0: HLUni, look: Int) {
        let R = Self.R, (eye, _, _, _) = camBasis()
        func place(_ pR: SIMD4<Double>) -> SIMD3<Double> {
            let v: SIMD4<Double> = effM * pR + effTr
            let s: Double = effCamW / max(effClamp, effCamW - v.w) * Self.SCALE
            return SIMD3<Double>(v.x, v.y, v.z) * s
        }
        func bright(_ c: SIMD3<Float>, _ white: Float, _ k: Float) -> SIMD3<Float> { simd_min(simd_mix(c, SIMD3<Float>(repeating: 1), SIMD3<Float>(repeating: white)) * k, SIMD3<Float>(repeating: 1)) }
        var solid: [HLVert] = [], glass: [HLVert] = [], glow: [HLVert] = [], hits: [BeadHit] = []
        var tans: [SIMD4<Double>] = [], nrms: [SIMD4<Double>] = []         // 2D ビーズ：粒ごとの線の向きと 刃の法線（物体の 4D）
        var dirs: [SIMD3<Double>] = []                                   // 細長いビーズ：粒ごとの線の向き（画面の 3D）
        let wf = wedgeFaces()
        for f in wf.faces {
            let d = f.d, dp = f.dp
            for cv in wedgeCurves(d: d, dp: dp) {
                let Q: [SIMD3<Double>] = cv.p.map(place)
                switch look {
                case 9, 10, 12:                                          // ビーズ：線の上に 同じ間かくで。細長いビーズ（10）は 粒が長いぶん 間を広く。2D ビーズ（12）
                    let step: Double = Self.beadR * (look == 10 ? 4.3 : 2.7); var s: Double = step * 0.5
                    for i in 1..<Q.count {
                        let a = Q[i - 1], b = Q[i], L: Double = simd_length(b - a), t4: SIMD4<Double> = cv.p[i] - cv.p[i - 1]
                        while s < L { let f: Double = s / L; hits.append((a + (b - a) * f, cv.p[i - 1] + (cv.p[i] - cv.p[i - 1]) * f, cv.col, 1, 1)); tans.append(t4); nrms.append(dp); dirs.append(L > 1e-12 ? (b - a) / L : .zero); s += step }
                        s -= L
                    }
                case 7:                                                  // リボン：切れ目のまわりの殻のうすい帯（刃の厚みの向き dp へ ±）。両はしの光るふち・まん中の光る芯
                    let del: Double = Self.wedgeRibbonHalf * R
                    func off(_ p: SIMD4<Double>, _ k: Double) -> SIMD3<Double> { let x: SIMD4<Double> = p + dp * (k * del); return place(x * (R / simd_length(x))) }
                    let A: [SIMD3<Double>] = cv.p.map { off($0, 1) }, B: [SIMD3<Double>] = cv.p.map { off($0, -1) }
                    let fill = SIMD4<Float>(cv.col * 0.75, 0.42)
                    func fv(_ P: SIMD3<Double>) -> HLVert { HLVert(p: SIMD4<Float>(SIMD3<Float>(P), 1), n: .zero, c: fill) }
                    for i in 1..<Q.count { glass += [fv(A[i - 1]), fv(B[i - 1]), fv(B[i]), fv(A[i - 1]), fv(B[i]), fv(A[i])] }
                    let edge = SIMD4<Float>(bright(cv.col, 0.35, 1.2), 1)
                    solid += Self.ribbon(A, edge, w: 0.0055, eye: eye); solid += Self.ribbon(B, edge, w: 0.0055, eye: eye)
                    solid += Self.ribbon(Q, SIMD4<Float>(bright(cv.col, 0.55, 1.3), 1), w: 0.0045, eye: eye)
                    glow += Self.ribbon(Q, SIMD4<Float>(cv.col * 0.22, 1), w: 0.03, eye: eye)
                case 11:                                                 // スペースリボン：切り口の面の中の帯（線をはさんで 面にそって ±）。横から見ると うすい。
                    //   両はしの光るふち・うすい塗り・まん中の光のにじみ（4D の輪切りのスペースリボンと同じ考え）
                    let del: Double = Self.wedgeRibbonHalf * R
                    var A: [SIMD3<Double>] = [], B: [SIMD3<Double>] = []
                    for i in 0..<cv.p.count {
                        let p: SIMD4<Double> = cv.p[i], t4: SIMD4<Double> = cv.p[min(i + 1, cv.p.count - 1)] - cv.p[max(i - 1, 0)]
                        if let (_, q) = Self.cutTangents(p, t4, dp) {
                            A.append(place(simd_normalize(p + q * del) * R)); B.append(place(simd_normalize(p - q * del) * R))
                        } else { A.append(Q[i]); B.append(Q[i]) }
                    }
                    let fill = SIMD4<Float>(cv.col * 0.7, 0.32)
                    func fv(_ P: SIMD3<Double>) -> HLVert { HLVert(p: SIMD4<Float>(SIMD3<Float>(P), 1), n: .zero, c: fill) }
                    for i in 1..<Q.count { glass += [fv(A[i - 1]), fv(B[i - 1]), fv(B[i]), fv(A[i - 1]), fv(B[i]), fv(A[i])] }
                    let edge = SIMD4<Float>(bright(cv.col, 0.4, 1.3), 1)
                    solid += Self.ribbon(A, edge, w: 0.0045, eye: eye); solid += Self.ribbon(B, edge, w: 0.0045, eye: eye)
                    glow += Self.ribbon(A, SIMD4<Float>(cv.col * 0.2, 1), w: 0.018, eye: eye); glow += Self.ribbon(B, SIMD4<Float>(cv.col * 0.2, 1), w: 0.018, eye: eye)
                default:                                                 // 宇宙：細く光る線と、まわりのにじみ
                    solid += Self.ribbon(Q, SIMD4<Float>(bright(cv.col, 0.35, 1.25), 1), w: 0.0065, eye: eye)
                    glow += Self.ribbon(Q, SIMD4<Float>(cv.col * 0.3, 1), w: 0.026, eye: eye)
                }
            }
        }
        // ふち：芯の面の大円（2 枚の切り口がつながる所）をうっすら
        let rim: [SIMD3<Double>] = (0...144).map { (j: Int) -> SIMD3<Double> in
            let f: Double = Double(j) / 144 * 2 * .pi; return place((wf.rim.0 * cos(f) + wf.rim.1 * sin(f)) * R)
        }
        solid += Self.ribbon(rim, SIMD4<Float>(0.9, 0.94, 1.0, look == 9 || look == 10 || look == 12 ? 0.35 : 0.6), w: 0.005, eye: eye)
        var u = u0; u.model = matrix_identity_float4x4; u.g.z = 0; u.cut = .zero; u.hb = .zero
        func draw(_ tri: [HLVert], _ pipe: MTLRenderPipelineState, _ ds: MTLDepthStencilState) {
            guard !tri.isEmpty, let buf = tri.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) else { return }
            e.setRenderPipelineState(pipe); e.setDepthStencilState(ds); e.setVertexBuffer(buf, offset: 0, index: 0)
            e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: tri.count)
        }
        draw(solid, alphaPipe, depthWrite); draw(glass, alphaPipe, depthRead); draw(glow, tunAddPipe, depthRead)
        if look == 9 || look == 10 || look == 12 {
            // 裏から見た線（粒）は少し暗く：切り口の面の 1 点ずつ、表（1 切れの側）を向いた法線と 目の向きでくらべる
            let mid = wedgeMid(), eps = 1e-3 * R
            for i in hits.indices {
                guard let fr = Self.flatFrame(hits[i].p, tans[i], nrms[i], place: place) else { continue }
                let nf = Self.wedgeFront(nrms[i], mid), Fv = place(hits[i].p + nf * eps) - hits[i].P
                var n3 = simd_cross(fr.eT, fr.eN); if simd_dot(n3, Fv) < 0 { n3 = -n3 }
                if simd_dot(n3, eye - hits[i].P) < 0 { hits[i].k *= Self.wedgeBackK }
            }
            let flats: [FlatFrame?]? = look == 12 ? hits.indices.map { Self.flatFrame(hits[$0].p, tans[$0], nrms[$0], place: place) } : nil
            drawBeadHits(e, u0, effM, hits: hits, rr: R, count: 8000, center: .zero, fade: 1, heat: 0, crisp: true, dirs: look == 10 ? dirs : nil, flats: flats)
        }
    }
    /// リボンの帯の半分の幅（R に対する割合）
    static let wedgeRibbonHalf = 0.03
    /// くし切りの 1 切れの真ん中の向き（物体の 4D）。切り口の面の表（1 切れの側を向いた側）を決める
    func wedgeMid() -> SIMD4<Double> {
        if st.cutRef == 0 {                                               // 画面に固定：0° ＝ 手前・90° ＝ 右
            let cb = camBasis(), a: Double = st.cutAngDeg * .pi / 180, v: SIMD3<Double> = simd_cross(cb.1, cb.2) * cos(a) + cb.1 * sin(a)
            return simd_normalize(effM.inverse * SIMD4<Double>(v.x, v.y, v.z, 0))
        }
        if st.cutRef == 3 { let v = HyperLabState.cut3Dir(st.cutAngDeg * .pi / 180, st.cut3Axis); return simd_normalize(effM.inverse * SIMD4<Double>(v.x, v.y, v.z, 0)) }
        return st.spineDir(st.cutRef == 2 ? st.cutPhi : st.cutAngDeg * .pi / 180)
    }
    /// 切り口の面の表の向き（刃の法線 dp を 1 切れの側へ）
    static func wedgeFront(_ dp: SIMD4<Double>, _ mid: SIMD4<Double>) -> SIMD4<Double> { simd_dot(dp, mid) >= 0 ? dp : -dp }
    /// 裏から見た切り口の線の明るさ（表 1）
    static let wedgeBackK: Float = 0.5
    /// くし切りの切り口のリボン・スペースリボン：輪切りの切り口の面（drawCutFace4）と同じシェーダーで、2 枚の半球の面（超球面 ∩ 刃の d の側）に描く。
    ///   面の表は 1 切れの側（切り口をのぞきこむ側）。裏から見ると 輪切りと同じに少し暗く（法線を 1 点ずつ 刃の表の向きにそろえる。平らに写る時の 2 枚重ねも同じ表に）
    func drawWedgeRibbonFaces(_ e: MTLRenderCommandEncoder, _ u0: HLUni, cloth: Bool) {
        let R = Self.R, wf = wedgeFaces(), n = max(2, st.layers), mid = wedgeMid(), eye = camBasis().0
        let na = 32, nb = 128
        for f in wf.faces {
            let e1 = simd_normalize(wf.rim.0), e2 = simd_normalize(wf.rim.1)
            var d = f.d - e1 * simd_dot(f.d, e1) - e2 * simd_dot(f.d, e2); guard simd_length(d) > 1e-9 else { continue }; d = simd_normalize(d)
            let nf = Self.wedgeFront(f.dp, mid), eps = 1e-3 * R
            var P = [SIMD3<Double>](repeating: .zero, count: (na + 1) * (nb + 1)), F = P, Q = P, W = [Double](repeating: 0, count: P.count)
            for i in 0...na { for j in 0...nb {
                let th: Double = Double(i) / Double(na) * .pi / 2, ph: Double = Double(j) / Double(nb) * 2 * .pi
                let ring: SIMD4<Double> = e1 * cos(ph) + e2 * sin(ph)
                let u4: SIMD4<Double> = d * cos(th) + ring * sin(th)
                let p: SIMD4<Double> = u4 * R, k: Int = i * (nb + 1) + j
                P[k] = walkPlace(p / R).0; F[k] = walkPlace((p + nf * eps) / R).0 - P[k]; Q[k] = SIMD3(p.x, p.y, p.z); W[k] = p.w
            } }
            func vert(_ i: Int, _ j: Int) -> HLVert {
                let k = i * (nb + 1) + j
                let a = P[min(na, i + 1) * (nb + 1) + j] - P[max(0, i - 1) * (nb + 1) + j], b = P[i * (nb + 1) + (j + 1) % (nb + 1)] - P[i * (nb + 1) + (j + nb - 1) % (nb + 1)]
                var nn = simd_cross(a, b); if simd_length(nn) < 1e-12 { nn = F[k] }
                if simd_dot(nn, F[k]) < 0 { nn = -nn }                      // 表（1 切れの側）へそろえる
                return HLVert(p: SIMD4(SIMD3<Float>(P[k]), 1), n: SIMD4(SIMD3<Float>(simd_normalize(nn)), Float(W[k])), c: SIMD4(SIMD3<Float>(Q[k]), 1))
            }
            var tri: [HLVert] = []; tri.reserveCapacity(na * nb * 6)
            for i in 0..<na { for j in 0..<nb { tri += [vert(i, j), vert(i + 1, j), vert(i + 1, j + 1), vert(i, j), vert(i + 1, j + 1), vert(i, j + 1)] } }
            guard let buf = tri.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) else { continue }
            var cols: [SIMD4<Float>] = []
            for south in [false, true] { for i in 0..<n { cols.append(SIMD4(Self.layerColor(i, n, south), 1)) } }
            var sl = HLSlice()
            sl.a = SIMD4(Float(R), 0, 0, Float(n))
            sl.f.w = Float(Self.parallelK(a4w: f.dp.w, c: 0, rr: R, n: n))
            sl.g.x = 1                                                   // 表と裏の明るさの差（裏から見ると暗く）
            sl.b = SIMD4(Float(Self.MIN_THETA), Float((Double.pi / 2 - Self.MIN_THETA) / Double(n - 1)), 0, Float(st.hemi))
            // 輪切りのばっさりの面と同じ帯：リボン（布）は 0.75 × 0.6、スペースリボンは ribbonThin の割合（切り口の厚さ 2 ％ に）
            let thinN: Float = cloth ? 0.75 * Self.ribNormalW : Self.ribbonThin
            sl.b.z = Float(0.02 * R) * thinN; sl.f.z = 0.35
            sl.g.y = cloth ? 1 + (st.spaceNow ? Self.ribClearSpace : 0) : 0
            sl.g.z = st.spaceNow && cloth ? Float(Self.ribGlint) : 0
            sl.g.w = Self.ribFlatTest ? 1 : Float(0.25 * (1 - Self.ribHump))
            var u = u0; u.model = matrix_identity_float4x4; u.g.z = 1; u.g.w = 1; u.cut = .zero; u.hb = .zero
            e.setRenderPipelineState(faceSeePipe); e.setDepthStencilState(depthRead)
            e.setVertexBuffer(buf, offset: 0, index: 0)
            e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
            sliceModel(&sl, &cols, e)
            sl.m.y = Float(Self.neonHalfWidth(st.spaceNow))
            for pass in [0, 1] {
                sl.k = SIMD4(5, Float(pass), Float(Self.meshM0(n)), 0)
                e.setFragmentBytes(&sl, length: MemoryLayout<HLSlice>.stride, index: 2)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: tri.count)
            }
        }
        // ふち：芯の面の大円（2 枚の切り口がつながる所）をうっすら
        let rim: [SIMD3<Double>] = (0...144).map { (j: Int) -> SIMD3<Double> in
            let f: Double = Double(j) / 144 * 2 * .pi; return walkPlace(simd_normalize(wf.rim.0) * cos(f) + simd_normalize(wf.rim.1) * sin(f)).0
        }
        var u = u0; u.model = matrix_identity_float4x4; u.g.z = 0; u.cut = .zero; u.hb = .zero
        let tri = Self.ribbon(rim, SIMD4<Float>(0.9, 0.94, 1.0, 0.6), w: 0.005, eye: eye)
        if let buf = tri.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) {
            e.setRenderPipelineState(alphaPipe); e.setDepthStencilState(depthWrite); e.setVertexBuffer(buf, offset: 0, index: 0)
            e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: tri.count)
        }
    }
    /// 4D で切る（右）：見る人に固定の超平面 w′ ＝ c（c ＝ cutPos × R）と超球の切り口。切り口は半径 √(R² − c²) の球（2 次元球面）で、
    ///   各層の殻（w ＝ 一定の球）はその中の円になる（左の「輪 ∩ 平面 ＝ 2 点」のアナロジー）。切り口の 3D をそのまま（遠近なし、ウェブ版と同じ）
    func drawSlice4(_ e: MTLRenderCommandEncoder, _ u0: HLUni, _ m: simd_double4x4) {
        if st.cut4Solid { drawSliceBall(e, u0, m); return }
        let R = Self.R, c = st.cutPos * R, (eye, Rv, Uv, _) = camBasis(), ax = st.cut4Axis
        // 超平面 v[ax] ＝ c（v ＝ 回した後の 4D の点）。殻の点 p ＝ (u, w) では v[ax] ＝ a·u ＋ b·w
        let a = SIMD3(m.columns.0[ax], m.columns.1[ax], m.columns.2[ax]), b = m.columns.3[ax], la = simd_length(a)
        // 切り口の 3D：残りの 3 つの軸。切った軸の所に w を置く（x′ で切ると w は横、y′ は縦、z′ は手前＝左の「z(w)」と同じ）
        let fl = st.sliceFlip
        func disp(_ p: SIMD4<Double>) -> SIMD3<Double> { let v = m * p; var q = SIMD3(v.x, v.y, v.z); if ax < 3 { q[ax] = v.w * fl }; return q * Self.SCALE }
        var tri: [HLVert] = []
        for (r, w, col) in layerList() {
            let cc = SIMD4(simd_min(col * 1.3, SIMD3(repeating: 1)), 1)
            if la < 1e-6 {                                             // 超平面が殻と平行（回していない時）：w ＝ c の殻がまるごと切り口
                guard abs(b * w - c) < 0.03 else { continue }
                for k in 1..<6 { let th = Double(k) / 6 * .pi
                    tri += Self.ribbon((0...72).map { j in let f = Double(j) / 72 * 2 * .pi; return disp(SIMD4(-r * sin(th) * cos(f), r * cos(th), r * sin(th) * sin(f), w)) }, cc, w: 0.006, eye: eye) }
                for k in 0..<6 { let f = Double(k) / 6 * .pi
                    tri += Self.ribbon((0...72).map { j in let th = Double(j) / 72 * 2 * .pi; return disp(SIMD4(-r * sin(th) * cos(f), r * cos(th), r * sin(th) * sin(f), w)) }, cc, w: 0.006, eye: eye) }
                continue
            }
            let ah = a / la, d = (c - b * w) / la
            guard abs(d) < r else { continue }                         // この殻は超平面と交わらない
            let rho = (r * r - d * d).squareRoot(), u0 = ah * d
            let e1 = simd_normalize(simd_cross(ah, abs(ah.y) < 0.9 ? SIMD3<Double>(0, 1, 0) : SIMD3<Double>(1, 0, 0))), e2 = simd_cross(ah, e1)
            let pts = (0...120).map { (j: Int) -> SIMD3<Double> in let f: Double = Double(j) / 120 * 2 * .pi; let q: SIMD3<Double> = u0 + cosSin(e1, e2, f) * rho; return disp(SIMD4<Double>(q, w)) }
            tri += Self.ribbon(pts, cc, w: 0.009, eye: eye)
        }
        // 切り口の球のふち（見る向きから見た輪郭）
        let rs = (max(0, R * R - c * c)).squareRoot() * Self.SCALE
        tri += Self.ribbon((0...120).map { j in let f = Double(j) / 120 * 2 * .pi; return (Rv * cos(f) + Uv * sin(f)) * rs }, SIMD4(0.85, 0.9, 1.0, 0.4), w: 0.006, eye: eye)
        guard !tri.isEmpty else { return }
        var u = u0; u.model = matrix_identity_float4x4; u.g.z = 0; u.cut = .zero
        e.setRenderPipelineState(alphaPipe); e.setDepthStencilState(depthWrite)
        tri.withUnsafeBytes { bb in if let buf = device.makeBuffer(bytes: bb.baseAddress!, length: bb.count, options: .storageModeShared) { e.setVertexBuffer(buf, offset: 0, index: 0) } }
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: tri.count)
    }
    /// 4D で切る（左）：アナロジー。見る人に固定の平面（右の切る向きに当たる軸 ＝ c）の円盤と、輪（円）がそれを貫く点（2 点ずつ）。
    ///   右の「殻（球）∩ 超平面 ＝ 円」に当たるのが、左の「輪（円）∩ 平面 ＝ 2 点」
    /// 4D の切り口の本当の球：超平面 v[ax] ＝ c で切った超球面は、半径 √(R² − c²) の球面。それを中身のつまった立体の球で描き、
    ///   表面の 1 点ずつ、どの殻（w の緯度）の上かで塗り分ける（シェーダーの slf）。球の向きは sliceQ（つまんで 3D にぐるぐる回せる）
    /// ステンドグラスの鉛の枠：殻の網目（経度・緯度）の続き。経度の数・緯度の数
    static let stainedGrid = (16, 8)
    /// 殻の網目の線の本数（buildRight の MESH0 と同じ）：緯線・経線がこの本数、升目ごとに斜めの線
    static func meshM0(_ n: Int) -> Int { n > 61 ? 12 : n > 31 ? 16 : 24 }
    func drawSliceBall(_ e: MTLRenderCommandEncoder, _ u0: HLUni, _ m: simd_double4x4) {
        let R = Self.R, c = st.cutPos * R, (eyeNow, Rv, Uv, _) = camBasis(), inK = sliceInNow
        if !overview {                                                   // 画面の向きでためた回しを、今のカメラの向きで球へ
            let cm = simd_double3x3(columns: (Rv, Uv, simd_cross(Rv, Uv))), cq = simd_quatd(cm)
            st.sliceQ = simd_normalize(cq * st.slicePend * cq.inverse * st.sliceQ); st.slicePend = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
        }
        if sliceMesh == nil {                                            // 単位球（緯度 96 × 経度 192）
            var v: [HLVert] = []; let na = 96, nb = 192; v.reserveCapacity(na * nb * 6)
            func pt(_ i: Int, _ j: Int) -> HLVert {
                let th = Float(i) / Float(na) * .pi, ph = Float(j) / Float(nb) * 2 * .pi
                let p = SIMD3<Float>(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
                return HLVert(p: SIMD4(p, 1), n: SIMD4(p, 0), c: SIMD4(1, 1, 1, 1))
            }
            for i in 0..<na { for j in 0..<nb { v += [pt(i, j), pt(i + 1, j), pt(i + 1, j + 1), pt(i, j), pt(i + 1, j + 1), pt(i, j + 1)] } }
            sliceMeshCount = v.count
            sliceMesh = v.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        }
        let rho = max(0, R * R - c * c).squareRoot()
        guard rho > 1e-3, let mesh = sliceMesh else { return }
        if st.sliceGapNow == 8 || st.sliceGapNow == 9 {                                            // ホップのビーズ：面は描かず、輪が刃を貫く所に光る点（詰めた時は 中の超球面のぶんも少なめに）
            let ax = max(0, min(3, st.cut4Axis)), fl = st.sliceFlip, sq = st.sliceQ, wq3 = st.sliceWarp
            let place: (SIMD4<Double>) -> SIMD3<Double> = { p in
                let v = m * p; var q = SIMD3(v.x, v.y, v.z); if ax < 3 { q[ax] = v.w * fl }
                return sq.act(wq3 * q) * Self.SCALE
            }
            drawCutBeads(e, u0, m, rr: R, count: st.sliceGapNow == 9 ? 8000 : 3000, center: .zero, place: place)
            for sh in fillCutShells(c) { drawCutBeads(e, u0, m, rr: sh.r, count: st.sliceGapNow == 9 ? 1200 : 500, center: .zero, fade: sh.k, heat: st.chaosOn ? pow(max(0, 1 - sh.r / R), 0.8) : 0, place: place) }
            return
        }
        let n = max(2, st.layers)
        var cols: [SIMD4<Float>] = []
        for south in [false, true] { for i in 0..<n { cols.append(SIMD4(Self.layerColor(i, n, south), 1)) } }
        var sl = HLSlice()
        func f4(_ d: simd_double4x4) -> simd_float4x4 { simd_float4x4(columns: (SIMD4<Float>(d.columns.0), SIMD4<Float>(d.columns.1), SIMD4<Float>(d.columns.2), SIMD4<Float>(d.columns.3))) }
        sl.inv = f4(m.inverse)
        let wq3 = st.sliceWarp, warped = !Self.isIdent3(wq3)              // ⇧ で引きはがした：球を断面の形のままゆがめる（向き sliceQ の前に）
        sl.loc = warped ? f4(Self.m4of3(wq3.inverse) * simd_double4x4(st.sliceQ.inverse)) : f4(simd_double4x4(st.sliceQ.inverse))
        func mdl(_ s: Float) -> simd_float4x4 { warped ? f4(simd_double4x4(st.sliceQ) * Self.m4of3(wq3)) * simd_float4x4(diagonal: SIMD4(s, s, s, 1)) : simd_float4x4(diagonal: SIMD4(s, s, s, 1)) }
        sl.a = SIMD4(Float(R), Float(c), Float(st.cut4Axis), Float(n))
        let a4w = m.columns.3[max(0, min(3, st.cut4Axis))]              // 刃の向きの w（物体の座標で）
        sl.f.w = Float(Self.parallelK(a4w: a4w, c: c, rr: R, n: n))     // 色の場：刃が殻と平行に近いほど 球を殻の色の光で包む
        if warped && st.cut4Axis >= 0 && st.cut4Axis < 3 {              // 断面の形のまま（⇧）：ぺらぺらの間は 表と裏の明るさの差を付けない（ばっさりの面と同じ決め方）
            let i = (st.cut4Axis + 1) % 3, j = (st.cut4Axis + 2) % 3, cr = simd_cross(wq3[i], wq3[j]), lc = simd_length(cr), gm = (simd_length(wq3[i]) * simd_length(wq3[j])).squareRoot()
            sl.g.x = Float(Self.smooth(0, 0.08, lc > 1e-12 && gm > 1e-12 ? min(1, abs(simd_dot(cr, wq3[st.cut4Axis])) / (lc * gm)) : 0))
        }
        if inK > 0 { sl.g.x *= Float(1 - inK) }                           // 中から見る：見えるのは全部 球の内がわ（裏）なので、裏も表と同じ明るさに
        sl.b = SIMD4(Float(Self.MIN_THETA), Float((Double.pi / 2 - Self.MIN_THETA) / Double(n - 1)), 0.28, Float(st.hemi))
        if st.sliceGapNow == 3 || st.sliceGapNow == 5 || st.sliceGapNow == 7 { sl.b.z = Float(st.sliceThick * R) }
        sl.g.y = st.ribCloth ? 1 : st.spaceNow || st.sliceGapNow == 7 ? 0 : st.sliceGapNow == 3 ? 2 : st.sliceGapNow == 6 || st.sliceGapNow == 7 ? 1 : 0   // 通常の姿（宇宙モードでない）：リボンは 布の帯、ネオンは 色ガラスの管（1）、線は 光らない色の線（2）
        sl.g.z = st.spaceNow && (st.sliceGapNow == 0 || st.sliceGapNow == 1) ? 1 : st.spaceNow && st.ribCloth ? Float(Self.ribGlint) : 0   // 宇宙の姿：黒は夜空の色（ふちに青い光）、ガラスは奥の星がよく透ける
        if st.sliceGapNow == 7 { let wk = Float(st.warpK), t0 = st.ribCloth ? 0.75 * Self.ribNormalW : Self.ribbonThin; sl.b.z *= t0 + (1 - t0) * wk; sl.f.z = 0.35 + 0.65 * wk }   // 球（wk 1）は前の太さ。断面の形のまま（wk 0）は ばっさりと同じ細さ   // リボン：断面の形のままの間は ばっさりと同じ細さ・うすさ。⇧ クリックで丸くなるほど広がる   // 宇宙・宇宙ステンド（0）・リボン（2 ％）：切り口の厚さ（4D の長さ）
        var u = u0; let k = Float(rho * Self.SCALE + (st.sliceGapNow == 6 ? Self.neonHalfWidth(st.spaceNow) : 0))   // ネオン：映り込みの膜は 輪（管）の外側をなでる大きさに（輪郭のきわは シェーダーで透明に）
        u.model = mdl(k); u.g.z = 1; u.g.w = 1; u.cut = .zero
        let neonRib = st.sliceGapNow == 6   // ネオン：輪は宙に浮く管（あとで）、球の面は膜と映り込みだけ
        let gap = neonRib ? 5 : st.sliceGapNow == 6 ? 7 : st.sliceGapNow == 5 ? 6 : st.sliceGapNow == 4 ? 4 : st.sliceGapNow == 3 || st.sliceGapNow == 7 ? 5 : max(0, min(2, st.sliceGapNow)), see = gap > 0   // すき間：黒（ふさがった球）・ガラス・なし（帯だけ）・ステンドグラス・宇宙のまま・宇宙ステンド・ネオン。すける時は奥の面のしまも見える
        let kz = Float(gap >= 5 ? Self.meshM0(n) : Self.stainedGrid.0), kw = Float(neonRib ? 1 : gap >= 5 ? 0 : Self.stainedGrid.1)
        if neonRib { sl.b.z = st.spaceNow ? Float(Self.neonFilmSpace) : 1 }   // ネオン：映り込み・シャボン玉のふちの光の強さ（リングはなし）。宇宙はうすく（管がくっきり）
        if neonRib {                                                     // ネオンの輪：ばっさりの時と同じけばけばしい光る輪が、切り口だけの球の中に浮かぶ（アナロジー球のように。粒より先に）
            let ax = max(0, min(3, st.cut4Axis)), fl = st.sliceFlip, sq = st.sliceQ, wq3 = st.sliceWarp
            let place: (SIMD4<Double>) -> SIMD3<Double> = { p in
                let v = m * p; var q = SIMD3(v.x, v.y, v.z); if ax < 3 { q[ax] = v.w * fl }
                return sq.act(wq3 * q) * Self.SCALE
            }
            drawNeonRings(e, u0, m, tube: 1, center: .zero, shade: 1, place: place)
        }
        e.setRenderPipelineState(see ? sliceSeePipe : slicePipe); e.setDepthStencilState(see ? depthRead : depthWrite)
        e.setVertexBuffer(warped ? (warpMesh(wq3) ?? mesh) : mesh, offset: 0, index: 0)
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
        sliceModel(&sl, &cols, e)                                        // 座標の面（経度・円錐・正 120 胞体）の切り口も
        sl.m.w = Float(st.sliceFlip)                                     // w′ の向き（マイナス側で切った時は −1）
        sl.m.y = Float(Self.neonHalfWidth(st.spaceNow))                 // ネオンの管の太さ（ばっさりと同じ）
        if neonRib { sl.m.y = 1 }                                        // ネオン（粒だけの面）：m.y ＝ 粒を消す割合（球はつぶつぶなし）
        // 超球を詰めた時（R 以下の世界）：切り口は中までつまった球体。中の超球面（半径 r）の切り口も、半径 √(r² − c²) の入れ子の球で。
        //   奥の半分は外の球から内へ、手前の半分は内から外へ重ねる（すけるので、重ねる順番がそのまま奥行き）
        let inner = see ? fillCutShells(c) : []
        let camIn = simd_length(eyeNow) < rho * Self.SCALE                // カメラが球の中：ふさがった球（黒）は内がわの面を描く
        for pass in see ? [0, 1] : [camIn ? 0 : 1] {
            sl.k = SIMD4(Float(gap), Float(pass), kz, kw)
            let order: [(r: Double, k: Float)?] = pass == 0 ? [nil] + inner.map { Optional($0) } : inner.reversed().map { Optional($0) } + [nil]
            for sh in order {
                var u2 = u, s2 = sl
                if let sh = sh {
                    let kr = Float((sh.r * sh.r - c * c).squareRoot() * Self.SCALE)
                    u2.model = mdl(kr)
                    s2.a.x = Float(sh.r); s2.b.z = sl.b.z * Float(sh.r / R)     // リボンの板の厚さは 殻の大きさに合わせる
                    s2.f.w = Float(Self.parallelK(a4w: a4w, c: c, rr: sh.r, n: n))
                    if neonRib { s2.k.x = 7; s2.k.w = 0; s2.b.z = 0; s2.m.y = Float(Self.neonHalfWidth(st.spaceNow)) }   // ネオン：中の殻の輪は 面の上の光る管で
                    fillCutLook(&s2, sh)
                }
                e.setVertexBytes(&u2, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u2, length: MemoryLayout<HLUni>.stride, index: 1)
                e.setFragmentBytes(&s2, length: MemoryLayout<HLSlice>.stride, index: 2)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: sliceMeshCount)
            }
        }
    }
    /// 超球を詰めた時の、中の超球面（外の R ＝ 1 の殻をのぞく。半径は物体の長さ）。刃 c より大きいものだけ（小さい殻は刃にかからない）。濃さは詰めていく途中のうすさ
    func fillCutShells(_ c: Double) -> [(r: Double, k: Float)] {
        guard side == .right && !overview && dvT == 0 && st.fillOn else { return [] }
        return st.fillShells().filter { $0.r < 0.999 }.map { (r: $0.r * Self.R, k: $0.k) }.filter { $0.r > abs(c) + 1e-3 }
    }
    /// 中の超球面の切り口の見た目：内核の演出（殻と同じ、半径が小さいほど強い）と うすさ
    func fillCutLook(_ s: inout HLSlice, _ sh: (r: Double, k: Float)) {
        let ck = st.chaosOn ? pow(max(0, 1 - sh.r / Self.R), 0.8) : 0
        s.e = SIMD4(sh.k, Float(ck), Float(nowT.truncatingRemainder(dividingBy: 1000)), Float(0.4 + 2.2 * ck))
        s.f = SIMD4(Float(Self.R), Float(0.035 * ck), s.f.z, s.f.w)   // f.z（リボンの塗りの濃さ）・f.w（色の場の濃さ）はそのまま
    }
    /// 切り口だけ：もとの x・y・z・w の軸が、切り口の球の中でどちらを向いているか（球の中心から ＋ の向きだけ、細い線と名前）。
    ///   軸の向き m·e を切り口の超平面へ写した向き（切った軸の成分を落とす）。長さは超平面へ写した割合で、切り口に垂直な軸は出ない。
    ///   球にかくれた所も薄く見せる（くるくる回しても、球の奥の軸がわかる）
    func drawSliceAxes(_ e: MTLRenderCommandEncoder, _ u0: HLUni, _ m: simd_double4x4) {
        guard st.axes else { return }
        let R = Self.R, c = st.cutPos * R, rho = max(0, R * R - c * c).squareRoot(), ax = max(0, min(3, st.cut4Axis))
        guard rho > 1e-3 else { return }
        let (eye, Rv, Uv, _) = camBasis(), rot = st.cut4Solid ? st.sliceQ : simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
        let ball = rho * Self.SCALE, L = ball * 1.15 + 0.05
        var tri: [HLVert] = [], tips: [(Int, SIMD3<Double>)] = [], flat: [Int] = []
        for k in 0..<4 {
            var e4 = SIMD4<Double>(0, 0, 0, 0); e4[k] = 1
            let v = m * e4; var q = SIMD3(v.x, v.y, v.z); if ax < 3 { q[ax] = v.w * st.sliceFlip }   // 切り口の 3D（切った軸の所に w′。マイナス側で切った時は −w′ の向き）
            q = st.sliceWarp * q                                          // ⇧ で引きはがした形のまま：軸も球といっしょにゆがむ（つぶれた向きの軸は短く）
            let f = simd_length(q); guard f > 0.06 else { flat.append(k); continue }   // 切り口に垂直な軸は、真ん中につぶれる
            let tip = rot.act(q) * L
            tri += Self.flatArrow(tip * (0.62 * sliceInNow), tip, Self.axisCol[k], eye: eye, w: 0.0028, plus: true)   // 中から見る時は、カメラ（真ん中）から出る線を描かず、空の極を指す先の方だけ
            tips.append((k, tip))
        }
        var u = u0; u.model = matrix_identity_float4x4; u.cut = .zero; u.g.z = 0
        e.setRenderPipelineState(alphaPipe)
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
        if !tri.isEmpty {
            let buf = tri.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
            let dim = tri.map { var t = $0; t.c.w *= 0.3; return t }
            let bufDim = dim.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
            e.setDepthStencilState(depthAlways); e.setVertexBuffer(bufDim, offset: 0, index: 0)   // 球にかくれた所も薄く
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: dim.count)
            e.setDepthStencilState(depthRead); e.setVertexBuffer(buf, offset: 0, index: 0)        // 見えている所ははっきり
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: tri.count)
        }
        e.setRenderPipelineState(lbPipe); e.setDepthStencilState(depthAlways)
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
        if side == .right && !overview { HyperLabState.sliceAxisHit = [:]; HyperLabState.sliceCenterHit = nil }
        // 名前：のびた軸は先に。つぶれた軸は真ん中に（いくつもある時は縦にならべる）。つぶれた軸がなくても、真ん中に小さな点（押すとばっさりへ戻る）
        var marks: [(k: Int, name: String, col: SIMD3<Float>, at: SIMD3<Double>, center: Bool)] = tips.map { ($0.0, Self.axisName[$0.0], Self.axisCol[$0.0], $0.1, false) }
        let cn = flat.isEmpty ? [(-1, "•", SIMD3<Float>(0.92, 0.92, 0.95))] : flat.map { ($0, Self.axisName[$0], Self.axisCol[$0]) }
        let cdist = simd_length(eye), chgt = 0.075 * cdist / 5.5 * 2.6 * 0.8
        for (i, c) in cn.enumerated() { marks.append((c.0, c.1, c.2, Uv * (chgt * 1.05 * (Double(cn.count - 1) / 2 - Double(i))), true)) }
        for mk in marks {
            let k = mk.k, tip = mk.at
            guard let tex = labelTexture(mk.name, mk.col) else { continue }
            let cpos0 = mk.center ? tip : tip + simd_normalize(tip) * 0.16
            let dist = simd_length(eye - cpos0), hgt = 0.075 * dist / 5.5 * 2.6 * 0.8, wid = hgt * Double(tex.width) / Double(tex.height)
            let rx = Rv * (wid / 2 * mirrorX), uy = Uv * (hgt / 2)
            var cpos = cpos0                                             // 名前が画面の外へ切れないよう、内側へ寄せる
            func ndc(_ p: SIMD3<Double>) -> SIMD2<Double>? { let q = u0.mvp * SIMD4<Float>(SIMD3<Float>(p), 1); return q.w > 1e-4 ? SIMD2(Double(q.x / q.w), Double(q.y / q.w)) : nil }
            if let n0 = ndc(cpos), let nr = ndc(cpos + rx), let nu = ndc(cpos + uy) {
                let sx = nr.x - n0.x, sy = nu.y - n0.y, mx = 1 - abs(sx) * 1.2, my = 1 - abs(sy) * 1.2
                if abs(sx) > 1e-9 { cpos += rx * ((max(-mx, min(mx, n0.x)) - n0.x) / sx) }
                if abs(sy) > 1e-9 { cpos += uy * ((max(-my, min(my, n0.y)) - n0.y) / sy) }
            }
            if side == .right && !overview, let nc = ndc(mk.center ? .zero : cpos) {
                let pt = CGPoint(x: (nc.x + 1) / 2, y: (1 - nc.y) / 2)
                if mk.center { HyperLabState.sliceCenterHit = pt } else { HyperLabState.sliceAxisHit[k] = pt }   // 軸の名前：その軸で切る。真ん中：元のばっさりへ戻る
            }
            func lv(_ p: SIMD3<Double>, _ uv: SIMD2<Float>) -> HLLabelVert { HLLabelVert(p: SIMD4(SIMD3<Float>(p), 1), uv: SIMD4(uv.x, uv.y, 0, 0)) }
            var qv = [lv(cpos - rx - uy, [0, 1]), lv(cpos + rx - uy, [1, 1]), lv(cpos + rx + uy, [1, 0]), lv(cpos - rx - uy, [0, 1]), lv(cpos + rx + uy, [1, 0]), lv(cpos - rx + uy, [0, 0])]
            e.setVertexBytes(&qv, length: MemoryLayout<HLLabelVert>.stride * 6, index: 0); e.setFragmentTexture(tex, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        }
    }
    /// 平面の点の凸包（反時計回り・Andrew の方法）
    static func hull2D(_ p0: [CGPoint]) -> [CGPoint] {
        let p = p0.sorted { $0.x < $1.x || ($0.x == $1.x && $0.y < $1.y) }
        guard p.count >= 3 else { return p }
        func cr(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        var lo: [CGPoint] = [], up: [CGPoint] = []
        for q in p { while lo.count >= 2 && cr(lo[lo.count - 2], lo[lo.count - 1], q) <= 0 { lo.removeLast() }; lo.append(q) }
        for q in p.reversed() { while up.count >= 2 && cr(up[up.count - 2], up[up.count - 1], q) <= 0 { up.removeLast() }; up.append(q) }
        return Array(lo.dropLast() + up.dropLast())
    }
    /// 切り口の塗り分けに、座標の面を渡す（緯度だけでなく、経度・両方・円錐・全部・正 120 胞体）：
    ///   sl.m（面の種類・層数・網目の本数）、色（緯度の北 n・南 n のあとに、経度 n・円錐 n。超球の殻の作り方と同じ色）、
    ///   正 120 胞体の部屋の中心 120 と部屋の色 120（buffer 4）。色は buffer 3
    func sliceModel(_ sl: inout HLSlice, _ cols: inout [SIMD4<Float>], _ e: MTLRenderCommandEncoder) {
        let n = max(2, st.layers), cm = st.coordModel, R = Self.R
        let fams = shellFams(left: false), wl = (fams.first { $0.k == 3 } ?? fams[0]).list, pal = wl.map { $0.col }
        for k in 0..<n { cols.append(SIMD4(pal.isEmpty ? SIMD3<Float>(1, 1, 1) : pal[k * max(0, pal.count - 1) / max(1, n - 1)], 1)) }   // 経度（buildRightLon と同じ）
        for j in 0..<n { cols.append(SIMD4(Self.hsl(0.12 + 0.6 * Double(j) / Double(n), 0.7, 0.62), 1)) }                                   // 円錐
        let T = cm == 2 ? wl.count + n : cm == 4 ? wl.count + 2 * n : n   // 面の枚数（網目の本数は buildRightLon と同じ決め方）
        sl.m = SIMD4(Float(cm), Float(n), Float(T > 31 ? 12 : T > 15 ? 16 : 24), 0)
        var cz = [SIMD4<Float>](repeating: .zero, count: 240)
        if cm == 5 {
            let cells = Self.cells120, byRing = st.c120Ring && !cells.ring.contains(-1)
            for (k, c) in cells.centers.prefix(120).enumerated() {
                cz[k] = SIMD4<Float>(c)
                let col = byRing ? Self.hsl(Double((cells.ring[k] * 5) % 12) / 12, 0.85, 0.58)
                    : (wl.min { abs($0.w - c.w * R) < abs($1.w - c.w * R) }?.col ?? SIMD3<Float>(1, 1, 1))
                cz[120 + k] = SIMD4(col, 1)
            }
        }
        cz.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 4) }
        let bytes = cols.count * MemoryLayout<SIMD4<Float>>.stride
        if bytes <= 4000 { cols.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 3) } }
        else if let b = cols.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) { e.setFragmentBuffer(b, offset: 0, index: 3) }
    }
    /// 分ける：ずらす量（右の 3D）。くさびは 1 切れの真ん中の向き、ばっさりは超平面の向こう側の向きを、画面の上に写した向きへ
    ///   （手前や奥へずらすと、手前なら切り口の中をふさぎ、奥なら本体にかくれる。真正面・真後ろの時は右へ）。分けていなければ nil
    func pullShift() -> SIMD3<Float>? {
        guard !overview && dvT == 0 && st.cutOn && st.pullNow > 0.005 else { return nil }
        let (_, Rv, Uv, _) = camBasis()
        var dir: SIMD3<Double>
        if st.cutKind == 0 {
            guard st.cutWDeg > 1 else { return nil }
            if st.cutRef == 0 { let y = st.cutAngDeg * .pi / 180; dir = simd_cross(Rv, Uv) * cos(y) + Rv * sin(y) }   // 画面に固定：0° ＝ 手前
            else if st.cutRef == 3 { dir = HyperLabState.cut3Dir(st.cutAngDeg * .pi / 180, st.cut3Axis) }   // 3D のくさび：絵の軸のまわりの真ん中の向き
            else { let ph = st.cutRef == 2 ? st.cutPhi : st.cutAngDeg * .pi / 180; dir = walkPlace(st.spineDir(ph) * Self.R).0 - walkPlace(SIMD4<Double>(0, 0, 0, 0)).0 }
        } else if st.cutKind == 2 && st.cut4Keep == 1 {
            var e4 = SIMD4<Double>(0, 0, 0, 0); e4[max(0, min(3, st.cut4Axis))] = 1
            dir = walkPlace(effM.inverse * e4).0 - walkPlace(SIMD4<Double>(0, 0, 0, 0)).0
        } else { return nil }
        let Bv = simd_cross(Rv, Uv); var sd = dir - Bv * simd_dot(dir, Bv)
        if simd_length(sd) < 0.25 * max(1e-9, simd_length(dir)) { sd = Rv }
        return SIMD3<Float>(simd_normalize(sd) * (st.pullNow * Self.R * Self.SCALE * 1.3))
    }
    /// 4D ばっさりの切り口の面：超平面 v[軸] ＝ c（v ＝ 回した後の 4D）の上の球面（半径 √(R² − c²)）を、殻と同じ写し方で 3D へ。
    ///   面の上の 1 点ずつ、どの殻の上かで塗り分ける（切り口の球と同じ sliceShade）。shift：分けた半分の面はずらして
    ///   beads：面は描かず、殻の網目の線が刃を貫く所の光る粒だけ（殻のまま）
    func drawCutFace4(_ e: MTLRenderCommandEncoder, _ u0: HLUni, _ m: simd_double4x4, _ shift: SIMD3<Float>, beads: Bool = false, inner: (r: Double, k: Float)? = nil, dry: Bool = false) {
        let R0 = Self.R, R = inner?.r ?? R0, c = st.cutPos * R0, rho = max(0, R * R - c * c).squareRoot(), ax = max(0, min(3, st.cut4Axis))
        guard rho > 1e-3 else { return }
        let oth = [0, 1, 2, 3].filter { $0 != ax }, mi = m.inverse
        let na = inner == nil ? 48 : 32, nb = inner == nil ? 96 : 64   // 中の殻の面は 少しあらく（詰めた 20 枚ぶんでも軽く）
        var P = [SIMD3<Double>](repeating: .zero, count: (na + 1) * (nb + 1)), W = [Double](repeating: 0, count: P.count), Q = P   // Q：物体の 4D の点の x・y・z（ステンドグラスの網目に）
        for i in 0...na { for j in 0...nb {
            let th = Double(i) / Double(na) * .pi, ph = Double(j) / Double(nb) * 2 * .pi
            var v = SIMD4<Double>(0, 0, 0, 0); v[ax] = c
            v[oth[0]] = rho * sin(th) * cos(ph); v[oth[1]] = rho * sin(th) * sin(ph); v[oth[2]] = rho * cos(th)
            let p = mi * v                                               // 物体の 4D の点（殻と同じ、半径 R の大きさ）
            P[i * (nb + 1) + j] = walkPlace(p / R0).0; W[i * (nb + 1) + j] = p.w; Q[i * (nb + 1) + j] = SIMD3(p.x, p.y, p.z)
        } }
        var ctr = walkPlace(mi * SIMD4<Double>(ax == 0 ? c : 0, ax == 1 ? c : 0, ax == 2 ? c : 0, ax == 3 ? c : 0) / R0).0
        var nMorph: (sm: Double, tq: simd_quatd, ff: Double, k: Double)? = nil, nOff = SIMD3<Double>.zero   // ネオンの輪も面と同じに動かす
        if inner == nil && shift == .zero { faceMorphNow = nil; faceThNow = 1 }
        var lensTh = 1.0                                                 // 面の厚み ÷ 大きさ（w で切った時・つかめない面は 1 ＝ ふつうの球）
        let fw = st.faceWarpNow                                          // ⇧ で引きはがす：球ではなく断面の形のまま（中心へ動くだけ）
        var nSign = 1.0                                                  // 面の法線を外向きにそろえる符号（下で決める）
        if inner == nil && shift == .zero && side == .right && !overview && st.bassariNow {   // 引きはなす：つまんだ面を指について動かし、はなすと切り口だけの球の形・場所へ
            func v4(_ q: SIMD3<Double>) -> SIMD4<Double> { var v = SIMD4<Double>(q.x, q.y, q.z, c); if ax < 3 { v.w = q[ax]; v[ax] = c }; return v }
            func place(_ q: SIMD3<Double>) -> SIMD3<Double> { walkPlace(mi * v4(q) / R0).0 }
            var A = simd_double3x3(columns: (place(SIMD3(rho, 0, 0)) - place(SIMD3(-rho, 0, 0)), place(SIMD3(0, rho, 0)) - place(SIMD3(0, -rho, 0)), place(SIMD3(0, 0, rho)) - place(SIMD3(0, 0, -rho))))
            if ax < 3 && st.faceMode == 0 {
                // 画面に写ったレンズで、w が＋の半分が どちらの側にふくらんでいるか（残りの 2 本の右手の向きと同じ側か）。
                //   引きはがす時は w′ をその見えている側へのばす（どこで切っても、どう回しても、レンズがそのまま引きのばされて球に）。
                //   ほとんどぺらぺらで見分けにくい時は前のまま（ちらちら入れかわらない）
                let i = (ax + 1) % 3, j = (ax + 2) % 3, cr = simd_cross(A[i], A[j]), den = simd_length(cr) * simd_length(A[ax])
                if den > 1e-12 { let rel = simd_dot(cr, A[ax]) / den; if abs(rel) > 0.05 { st.faceFlip = rel < 0 ? -1 : 1 } }
            }
            let ff = ax < 3 ? (st.faceMode == 3 ? st.sliceFlip : st.faceFlip) : 1.0   // 切り口だけの球の w′ の向き（戻る時は今の球のまま）
            if ax < 3 { A[ax] = A[ax] * ff }
            if ax < 3 { nSign = ax == 1 ? -ff : ff }
            if ax < 3 {                                                   // レンズの厚み（w′ の直径が 面に垂直にどれだけ写るか）÷ 面の大きさ。原点で切ると 0（ぺらぺら）
                let i = (ax + 1) % 3, j = (ax + 2) % 3, cr = simd_cross(A[i], A[j]), lc = simd_length(cr), gm = (simd_length(A[i]) * simd_length(A[j])).squareRoot()
                lensTh = lc > 1e-12 && gm > 1e-12 ? min(1, abs(simd_dot(cr, A[ax])) / (lc * gm)) : 0
                faceThNow = lensTh
            }
            let Araw = A                                                  // 本当の面の形（w′ の向きがつぶれたまま）
            if ax < 3 {
                // w′ の入った所（面の厚みの向き）は、4D の目の向きなので写すとほとんどつぶれて、向き（符号）があてにならない
                //   （切る位置が 0 をまたぐ・4D で回すと、ふいに裏返っていた）。はっきり写る残りの 2 本から、右手の向きで決める
                let i = (ax + 1) % 3, j = (ax + 2) % 3, a = A[i], b = A[j]
                let cr = simd_cross(a, b), lc = simd_length(cr)
                if lc > 1e-12 { A[ax] = cr / lc * (simd_length(a) * simd_length(b)).squareRoot() }
            } else if A.determinant < 0 { A[2] = -A[2] }                  // 裏返しの写し方の時は、いちばん近い回転に
            if abs(A.determinant) > 1e-12 {                              // 面の向きにいちばん近い回転（極分解）＝ 切り口だけの球の向き
                var Q = A; for _ in 0..<12 { Q = (Q + Q.inverse.transpose) * 0.5 }
                if st.faceMode != 1 { st.faceQ = simd_quatd(Q) }
                if st.faceMode == 0 || st.faceMode == 2 { st.faceW = Self.faceWarp(Q, ax < 3 ? Araw : A, ax: ax, scale: 2 * rho * Self.SCALE) }
            }
            let (_, Rv, Uv, _) = camBasis(), sz = HyperLabState.rightViewSize
            func ndc(_ p: SIMD3<Double>) -> SIMD2<Double>? { let q = u0.mvp * SIMD4<Float>(SIMD3<Float>(p), 1); return q.w > 1e-4 ? SIMD2(Double(q.x / q.w), Double(q.y / q.w)) : nil }
            let sm = st.faceMorph, k = rho * Self.SCALE
            if sm > 0 {
                let tq = st.faceMode == 3 ? simd_slerp(st.faceQ, st.faceBackQ, sm) : st.faceQ   // ばっさりへ戻る時は、切り口の球の向きから断面の向きへ回しながら
                nMorph = (sm, tq, ff, k)
                for i in 0...na { for j in 0...nb {
                    let th = Double(i) / Double(na) * .pi, ph = Double(j) / Double(nb) * 2 * .pi
                    var v = SIMD4<Double>(0, 0, 0, 0); v[ax] = c
                    v[oth[0]] = rho * sin(th) * cos(ph); v[oth[1]] = rho * sin(th) * sin(ph); v[oth[2]] = rho * cos(th)
                    var q = SIMD3(v.x, v.y, v.z); if ax < 3 { q[ax] = v.w * ff }   // ff：w′ の向き
                    let t = tq.act(fw * (q / rho)) * k, idx = i * (nb + 1) + j
                    P[idx] = P[idx] + (t - P[idx]) * sm
                } }
                ctr = ctr * (1 - sm)
            }
            if let n0 = ndc(ctr), let n1 = ndc(ctr + Rv), sz.width > 1 {
                let ppu = simd_length(n1 - n0) * Double(sz.width) / 2     // 世界の長さ 1 が画面で何画素か（面の所で）
                if ppu > 1e-6 {
                    let off = (Rv * Double(st.faceDrag.width) - Uv * Double(st.faceDrag.height)) / ppu
                    if simd_length(off) > 1e-9 { for idx in P.indices { P[idx] += off }; ctr += off; nOff = off }
                    if st.faceMode == 0 {                                 // つかめる所：画面に写った切り口の面の内側（面の点の外側の輪郭）
                        let pts = P.compactMap { ndc($0) }.map { CGPoint(x: ($0.x + 1) / 2, y: (1 - $0.y) / 2) }
                        let hull = Self.hull2D(pts)
                        HyperLabState.faceHit = hull.count >= 3 ? hull : nil
                    }
                }
            }
            faceMorphNow = (nMorph?.sm ?? 0, nMorph?.tq ?? st.faceQ, nMorph?.ff ?? ff, nOff)
        } else if inner != nil && shift == .zero, let fm = faceMorphNow {
            if ax < 3 { nSign = ax == 1 ? -fm.ff : fm.ff; lensTh = faceThNow }
            // 中の殻の切り口の面も、外の面と同じに引きはがす：同じ向きで 切り口だけの球の中の入れ子の球へ、同じだけずらす
            if fm.sm > 0 {
                let k = rho * Self.SCALE
                for i in 0...na { for j in 0...nb {
                    let th = Double(i) / Double(na) * .pi, ph = Double(j) / Double(nb) * 2 * .pi
                    var v = SIMD4<Double>(0, 0, 0, 0); v[ax] = c
                    v[oth[0]] = rho * sin(th) * cos(ph); v[oth[1]] = rho * sin(th) * sin(ph); v[oth[2]] = rho * cos(th)
                    var q = SIMD3(v.x, v.y, v.z); if ax < 3 { q[ax] = v.w * fm.ff }
                    let t = fm.tq.act(fw * (q / rho)) * k, idx = i * (nb + 1) + j
                    P[idx] = P[idx] + (t - P[idx]) * fm.sm
                } }
                ctr = ctr * (1 - fm.sm)
            }
            if simd_length(fm.off) > 1e-9 { for idx in P.indices { P[idx] += fm.off }; ctr += fm.off }
        }
        // 面の法線の向き（表・裏）：網の点のならび（oth の 3 本と w′ の向き ff）が右手か左手かで、外向き・内向きが入れかわる。
        //   内向きだと 手前の半分が「奥」として暗く描かれ、引きはがし終わって切り口だけの球（いつも外向き）へ渡る時に 明るさと表裏がぱっと変わる。
        //   そこで いつも外向きにそろえる。x・y・z で切った時（ぺらぺらのレンズ）は ならびの向き（nSign）で、w で切った時（本物の球）は 中心から外かどうかで
        func rawN(_ i: Int, _ j: Int) -> SIMD3<Double> {
            let a = P[min(na, i + 1) * (nb + 1) + j] - P[max(0, i - 1) * (nb + 1) + j], b = P[i * (nb + 1) + (j + 1) % (nb + 1)] - P[i * (nb + 1) + (j + nb - 1) % (nb + 1)]
            return simd_cross(a, b)
        }
        if ax == 3 {
            var vol = 0.0
            for i in stride(from: 1, to: na, by: 4) { for j in stride(from: 0, to: nb, by: 4) { vol += simd_dot(rawN(i, j), P[i * (nb + 1) + j] - ctr) } }
            nSign = vol < 0 ? -1 : 1
        }
        if Self.noFaceSign { nSign = 1 }
        func vert(_ i: Int, _ j: Int) -> HLVert {
            let k = i * (nb + 1) + j
            var n = rawN(i, j) * nSign; if simd_length(n) < 1e-9 { n = P[k] - ctr }
            return HLVert(p: SIMD4(SIMD3<Float>(P[k]), 1), n: SIMD4(SIMD3<Float>(simd_normalize(n)), Float(W[k])), c: SIMD4(SIMD3<Float>(Q[k]), 1))
        }
        var tri: [HLVert] = []; tri.reserveCapacity(na * nb * 6)
        for i in 0..<na { for j in 0..<nb { tri += [vert(i, j), vert(i + 1, j), vert(i + 1, j + 1), vert(i, j), vert(i + 1, j + 1), vert(i, j + 1)] } }
        let n = max(2, st.layers)
        var cols: [SIMD4<Float>] = []
        for south in [false, true] { for i in 0..<n { cols.append(SIMD4(Self.layerColor(i, n, south), 1)) } }
        var sl = HLSlice()
        sl.a = SIMD4(Float(R), Float(c), Float(ax), Float(n))
        sl.f.w = Float(Self.parallelK(a4w: m.columns.3[ax], c: c, rr: R, n: n))   // 色の場：刃が殻と平行に近いほど 切り口の面を殻の色の光で包む
        // 表と裏の明るさの差：面がぺらぺら（原点のそばで切った平らなレンズ）の間は付けない。厚みが出る・引きはがして球になるほど ふつうへ
        //   （刃が原点をまたぐと 2 枚の表裏が入れかわる。その瞬間は 2 枚が同じ明るさなので、ぱっと変わらない）
        let smFB = shift == .zero ? (inner == nil ? nMorph?.sm ?? 0 : faceMorphNow?.sm ?? 0) : 0
        sl.g.x = Float(Self.smooth(0, 0.08, Self.isIdent3(fw) ? lensTh + (1 - lensTh) * smFB : lensTh))
        sl.b = SIMD4(Float(Self.MIN_THETA), Float((Double.pi / 2 - Self.MIN_THETA) / Double(n - 1)), 0.28, Float(st.hemi))
        if beads || st.sliceGapNow == 3 || st.sliceGapNow == 5 || st.sliceGapNow == 6 || st.sliceGapNow == 7 { sl.b.z = 0 }
        var ribClear: Float = 0                                          // 宇宙の布のリボン：ばっさりの面の上で すける割合
        if !beads && st.sliceGapNow == 7 {                                   // リボン：ばっさりの面は ribbonThin 倍の厚さ（0.84 ％）・帯の塗りもうすく。引きはがして球になる間に 切り口だけと同じ（2 ％・ふつうの塗り）へ広がる（つなぎ目でぱっと変わらない）
            let sm0 = Float(inner == nil ? nMorph?.sm ?? 0 : faceMorphNow?.sm ?? 0)
            let sm = sm0 * Float(st.faceMode == 1 && st.faceKeep ? 0 : st.faceMode == 3 ? st.warpK : 1)   // ⇧ で引きはがす間は細いまま（形のまま）。ゆがんだ切り口だけから戻る時は その時の幅から
            let thin0: Float = st.ribCloth ? 0.75 : Float(Self.ribbonThin)      // 通常（丸みのある帯）：ばっさりの面でも 幅を広めに（盛り上がりが見えるように）
            let thinN = thin0 * (st.ribCloth ? Self.ribNormalW : 1)     // 通常：ばっさりの面の上は細い帯。引きはがして球になるほど 切り口だけの球の前の太さへ（つなぎ目なし）
            sl.b.z = Float(st.sliceThick * R) * (thinN + (1 - thinN) * sm); sl.f.z = 0.35 + 0.65 * sm
            if st.ribCloth && st.spaceNow { ribClear = Self.ribClearSpace * (1 - sm) }   // 引きはがして球になるほど 切り口だけの球と同じ濃さへ（つなぎ目なし）
        }   // （面を斜めに見るので帯が太く見え、殻の網目にかぶさる。ふち・芯・はしごの段はそのまま）／ 粒だけ・宇宙のまま・宇宙ステンド・ネオン（ばっさりの面）：厚さなし
        sl.g.y = st.ribCloth ? 1 + ribClear : st.spaceNow || st.sliceGapNow == 7 ? 0 : st.sliceGapNow == 3 ? 2 : st.sliceGapNow == 6 || st.sliceGapNow == 7 ? 1 : 0   // 通常の姿（宇宙モードでない）：リボンは 布の帯、ネオンは 色ガラスの管（1）、線は 光らない色の線（2）
        sl.g.z = st.spaceNow && (st.sliceGapNow == 0 || st.sliceGapNow == 1) ? 1 : st.spaceNow && st.ribCloth ? Float(Self.ribGlint) : 0   // 宇宙の姿：黒は夜空の色（ふちに青い光）、ガラスは奥の星がよく透ける
        sl.g.w = Self.ribFlatTest ? 1 : Float(0.25 * (1 - Self.ribHump))   // ばっさりの通常リボンの丸みの強さ（くらべる絵だけ：球の見た目のまま）
        var u = u0; u.model = matrix_identity_float4x4; u.g.z = 1; u.g.w = 1; u.cut = .zero
        if shift != .zero { u.mvp = u0.mvp * simd_float4x4(columns: (SIMD4<Float>(1, 0, 0, 0), SIMD4<Float>(0, 1, 0, 0), SIMD4<Float>(0, 0, 1, 0), SIMD4<Float>(shift, 1))) }
        if dry { return }                                                // 面をつかむ仕組みの計算だけ（剛体が上からおおう時。絵は描かない）
        // 引きはがした切り口の球の上にも 彗星・跡・予定の道（引きはがすほど はっきり。面といっしょに動く）
        func walkOnFace() {
            guard inner == nil, shift == .zero, !beads, side == .right, !overview, let mo = nMorph, mo.sm > 0.01 else { return }
            let off = nOff
            drawSliceWalk(e, u0, m, fade: Float(mo.sm)) { p in
                let v: SIMD4<Double> = m * p; var P: SIMD3<Double> = self.walkPlace(p / R0).0
                var q = SIMD3<Double>(v.x, v.y, v.z); if ax < 3 { q[ax] = v.w * mo.ff }
                let t: SIMD3<Double> = mo.tq.act(fw * (q / rho)) * (rho * Self.SCALE); P += (t - P) * mo.sm
                return P + off
            }
        }
        let neonRib = st.sliceGapNow == 6 && inner == nil   // ネオン：輪は宙に浮く管（下で）。中の殻の切り口は 面の上の光る管
        let gap = beads || neonRib ? 5 : st.sliceGapNow == 6 ? 7 : st.sliceGapNow == 5 ? 6 : st.sliceGapNow == 3 || st.sliceGapNow == 7 ? 5 : st.sliceGapNow == 4 ? 4 : max(0, min(2, st.sliceGapNow)), see = gap > 0
        let kz = Float(gap >= 5 ? Self.meshM0(n) : Self.stainedGrid.0), kw = Float(beads || neonRib ? 1 : gap >= 5 ? 0 : Self.stainedGrid.1)   // 宇宙のまま：輪も粒も面の上に描く（引きはがしても輪がいっしょに動く）
        if neonRib { sl.b.z = Float(nMorph?.sm ?? 0) * (st.spaceNow ? Float(Self.neonFilmSpace) : 1) }                    // ネオン：輪の光の映り込み（霞）は 引きはがして球になるほど（切り口のままは膜なし：殻は厚さのない膜なので面はできない）
        if st.sliceGapNow == 8 || st.sliceGapNow == 9 {                                            // ホップのビーズ：面は描かず、輪が刃を貫く所に光る点（引きはがす時も 面といっしょに）
            let mor: (sm: Double, tq: simd_quatd, ff: Double)? = inner == nil ? nMorph.map { ($0.sm, $0.tq, $0.ff) } : (shift == .zero ? faceMorphNow.map { ($0.sm, $0.tq, $0.ff) } : nil)
            let off = inner == nil ? nOff : (shift == .zero ? faceMorphNow?.off ?? .zero : .zero)
            let place: (SIMD4<Double>) -> SIMD3<Double> = { p in
                let v = m * p; var P = self.walkPlace(p / R0).0
                if let mo = mor, mo.sm > 0 {
                    var q = SIMD3(v.x, v.y, v.z); if ax < 3 { q[ax] = v.w * mo.ff }
                    let t = mo.tq.act(fw * (q / rho)) * (rho * Self.SCALE); P += (t - P) * mo.sm
                }
                return P + off
            }
            let heat = inner != nil && st.chaosOn ? pow(max(0, 1 - R / R0), 0.8) : 0
            drawCutBeads(e, u, m, rr: R, count: inner == nil ? (st.sliceGapNow == 9 ? 8000 : 3000) : (st.sliceGapNow == 9 ? 1200 : 500), center: nil, fade: inner?.k ?? 1, heat: heat, place: place)
            walkOnFace()
            return
        }
        guard let buf = tri.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) else { return }
        if neonRib {                                                     // ネオンの輪：殻の切れ目（円）を宙に浮く光る輪で（粒より先に。粒が輪の上で光る）。引きはがすと面と同じに球へ（見た目はそのまま。tube 1 の丸い管の描き方も残してある）
            let place: (SIMD4<Double>) -> SIMD3<Double> = { p in
                let v = m * p; var P = self.walkPlace(p / R).0
                if let mo = nMorph {
                    var q = SIMD3(v.x, v.y, v.z); if ax < 3 { q[ax] = v.w * mo.ff }
                    let t = mo.tq.act(fw * (q / rho)) * mo.k; P += (t - P) * mo.sm
                }
                return P + nOff
            }
            drawNeonRings(e, u, m, tube: nMorph?.sm ?? 0, center: ctr, shade: nMorph?.sm ?? 0, inset: Self.neonHalfWidth(st.spaceNow) * (1 - (nMorph?.sm ?? 0)), place: place)   // 切り口のままは 輪を殻の内側に（殻が輪の外側をなでる）
        }
        e.setRenderPipelineState(see ? faceSeePipe : facePipe); e.setDepthStencilState(see ? depthRead : depthWrite)
        e.setVertexBuffer(buf, offset: 0, index: 0)
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
        sliceModel(&sl, &cols, e)                                        // 座標の面（経度・円錐・正 120 胞体）の切り口も
        sl.m.y = Float(Self.neonHalfWidth(st.spaceNow))                 // ネオンの管の太さ
        if neonRib { sl.m.y = 1 }                                        // ネオン：粒は出さない（切り口のままは輪を殻の内側に入れるので、殻の面の粒は輪からずれて見える）
        if let sh = inner { fillCutLook(&sl, sh) }
        for pass in see ? [0, 1] : [1] {
            sl.k = SIMD4(Float(gap), Float(pass), kz, kw)
            e.setFragmentBytes(&sl, length: MemoryLayout<HLSlice>.stride, index: 2)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: tri.count)
        }
        walkOnFace()
    }
    /// ネオンの管の半分の幅（世界の長さ）。前の「殻のまま」の切れ目のふちと同じ（宇宙モードでは少し太く）
    static let noFaceSign = ProcessInfo.processInfo.environment["S3_NO_FACE_SIGN"] != nil   // 確かめ用：面の法線をそろえる前の描き方（前と後をくらべる）
    /// リボンの帯の太さ：ばっさりの面（と、⇧ で断面の形のまま引きはがした球）は 切り口だけの球の この割合（2 ％ × 0.42 ＝ 0.84 ％。前は 0.3）
    static let ribbonThin: Float = 0.42
    /// 通常（宇宙モードでない）のばっさりの面の上のリボンの幅（ふだんの 0.75 に かける）。切り口だけの球になると 前の太さへ
    static let ribNormalW: Float = 0.6
    /// 宇宙モードの布のリボン：星の光が映る きらっとした照り返しの強さ（g.z でシェーダーへ。0 なし。くらべる絵だけ S3_RIB_GLINT で変えられる）
    static let ribGlint: Double = min(2, max(0, Double(ProcessInfo.processInfo.environment["S3_RIB_GLINT"] ?? "") ?? 1))
    /// 宇宙モードの布のリボン：ばっさりの面の上で すける割合（g.y ＝ 1 ＋ この値で シェーダーへ）
    static let ribClearSpace: Float = min(0.45, max(0, Float(ProcessInfo.processInfo.environment["S3_RIB_CLEAR"] ?? "") ?? 0))   // くらべる絵だけ S3_RIB_CLEAR で変えられる
    /// くらべる絵だけ（S3_RIB_FLAT）：ばっさりの通常リボンを、丸い帯にせず 球のリボンの見た目のまま描く
    static let ribFlatTest: Bool = ProcessInfo.processInfo.environment["S3_RIB_FLAT"] != nil
    /// ばっさりの通常リボンの丸み（立体感）の強さ：1 まん中が盛り上がった管 … 0 平らな帯。断面図らしく ほぼ平ら（0.2）（くらべる絵だけ S3_RIB_HUMP で変えられる）
    static let ribHump: Double = min(1, max(0, Double(ProcessInfo.processInfo.environment["S3_RIB_HUMP"] ?? "") ?? 0.2))
    static let neonFilmSpace: Double = 0.45                              // 宇宙のネオン：球の映り込みの膜の強さ（1 が前の濃さ）
    static func neonHalfWidth(_ space: Bool) -> Double { space ? 0.014 : 0.011 }   // 通常（色ガラスの管）は少し太く（照り返しと胴が見えるように）
    static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = max(0, min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
    /// ネオン：殻（緯度）∩ 刃の超平面 ＝ 円を、宙に浮く光る管（画面を向いたリボン）で。place：物体の 4D の点 → 画面の 3D（ばっさり・引きはがす途中・切り口だけの球）
    /// ネオンの線：切り口（刃の超平面 ∩ 超球面 ＝ 2 次元の球面）と 座標の面 が交わる線を、物体の 4D の点（半径 R）で。
    ///   緯度の殻・経度の面は 本当の円（2 枚の超平面 ∩ 超球面）。円錐は 切り口の球面の上の等高線。正 120 胞体は 壁（となりの部屋の中心から同じ近さ ＝ 原点を通る超平面）の円を、その 2 部屋がいちばん近い所だけ
    func neonCurves(_ m: simd_double4x4, cIn: Double? = nil) -> [(p: [SIMD4<Double>], col: SIMD3<Float>, closed: Bool)] {
        let R = Self.R, c = cIn ?? st.cutPos * R, ax = max(0, min(3, st.cut4Axis)), n = max(2, st.layers), cm = st.coordModel
        let key: [Double] = (0..<4).flatMap { k in (0..<4).map { m[k][$0] } } + [c, Double(ax), Double(n), Double(cm), Double(st.hemi), st.c120Ring ? 1 : 0, Double(st.shellModeNow)]
        if cIn == nil, let ca = neonCache, ca.key == key { return ca.curves }
        if cIn != nil, let cc = neonCacheC[key] { return cc }
        let a4 = SIMD4<Double>(m.columns.0[ax], m.columns.1[ax], m.columns.2[ax], m.columns.3[ax])   // 刃の超平面：a4・p ＝ c
        var out: [(p: [SIMD4<Double>], col: SIMD3<Float>, closed: Bool)] = []
        // 2 枚の超平面（a4・p ＝ c と nb・p ＝ d）と超球面の交わりの円
        func circle(_ nb0: SIMD4<Double>, _ d: Double, _ steps: Int = 120) -> (SIMD4<Double>, SIMD4<Double>, SIMD4<Double>, Double)? {
            let nb = simd_normalize(nb0), g = simd_dot(a4, nb), den = 1 - g * g
            guard den > 1e-6 else { return nil }                         // 2 枚が平行（刃が殻と平行：殻はまるごと切り口か、かからないか）
            let al = (c - g * d) / den, be = (d - g * c) / den, p0 = a4 * al + nb * be
            let r2 = R * R - simd_length_squared(p0)
            guard r2 > 1e-9 else { return nil }
            var basis: [SIMD4<Double>] = [a4, simd_normalize(nb - a4 * g)]
            for k in 0..<4 where basis.count < 4 {
                var e = SIMD4<Double>(0, 0, 0, 0); e[k] = 1
                for b in basis { e -= b * simd_dot(e, b) }
                if simd_length(e) > 1e-6 { basis.append(simd_normalize(e)) }
            }
            guard basis.count == 4 else { return nil }
            return (p0, basis[2], basis[3], r2.squareRoot())
        }
        func ring(_ cc: (SIMD4<Double>, SIMD4<Double>, SIMD4<Double>, Double), _ steps: Int = 120) -> [SIMD4<Double>] {
            (0...steps).map { j in let f = Double(j) / Double(steps) * 2 * .pi; return cc.0 + (cc.1 * cos(f) + cc.2 * sin(f)) * cc.3 }
        }
        if cm == 0 || cm == 2 || cm == 4 {                               // 緯度の殻：w ＝ 一定
            for (_, w, col) in layerList() { if let cc = circle(SIMD4(0, 0, 0, 1), w) { out.append((ring(cc), col, true)) } }
        }
        if cm == 1 || cm == 2 || cm == 4 {                               // 経度の面：x・y の角度が kπ/n（原点を通る超平面 x sinφ − y cosφ ＝ 0）
            let fams = shellFams(left: false), wl = (fams.first { $0.k == 3 } ?? fams[0]).list, pal = wl.map { $0.col }
            for k in 0..<n {
                let ph = Double(k) * .pi / Double(n), col = pal.isEmpty ? SIMD3<Float>(1, 1, 1) : pal[k * max(0, pal.count - 1) / max(1, n - 1)]
                if let cc = circle(SIMD4(sin(ph), -cos(ph), 0, 0), 0) { out.append((ring(cc), col, true)) }
            }
        }
        let rho = (max(0, R * R - c * c)).squareRoot()
        if (cm == 3 || cm == 4) && rho > 1e-3 {                          // 円錐：x・y・z の中で z からの角度が (j＋1)π/(n＋1)。切り口の球面の上の等高線（マス目ごとに線分）
            let mi = m.inverse, oth = [0, 1, 2, 3].filter { $0 != ax }, na = 64, nb = 128, hc = Double.pi / Double(n + 1)
            let ctr = mi * { var v = SIMD4<Double>(0, 0, 0, 0); v[ax] = c; return v }()
            var P = [SIMD4<Double>](repeating: .zero, count: (na + 1) * (nb + 1)), F = [Double](repeating: 0, count: P.count)
            for i in 0...na { for j in 0...nb {
                let th = Double(i) / Double(na) * .pi, ph = Double(j) / Double(nb) * 2 * .pi
                var v = SIMD4<Double>(0, 0, 0, 0); v[ax] = c
                v[oth[0]] = rho * sin(th) * cos(ph); v[oth[1]] = rho * sin(th) * sin(ph); v[oth[2]] = rho * cos(th)
                let p = mi * v, l3 = simd_length(SIMD3(p.x, p.y, p.z))
                P[i * (nb + 1) + j] = p; F[i * (nb + 1) + j] = acos(max(-1, min(1, p.z / max(l3, 1e-9)))) / hc - 1
            } }
            func onS(_ p: SIMD4<Double>) -> SIMD4<Double> { let d = p - ctr, l = simd_length(d); return l > 1e-9 ? ctr + d * (rho / l) : p }
            for lv in 0..<n {
                let col = Self.hsl(0.12 + 0.6 * Double(lv) / Double(n), 0.7, 0.62), L = Double(lv)
                // 等高線がマス目の辺を横切る点（辺の番号で覚える）と、マスの中でつながる 2 点
                var cross: [Int: SIMD4<Double>] = [:], adj: [Int: [Int]] = [:]
                func vid(_ i: Int, _ j: Int) -> Int { i * nb + (j % nb) }      // φ は一周でつながる
                func ekey(_ a: Int, _ b: Int) -> Int { min(a, b) * (na + 1) * nb + max(a, b) }
                for i in 0..<na { for j in 0..<nb {
                    let id = [i * (nb + 1) + j, i * (nb + 1) + j + 1, (i + 1) * (nb + 1) + j + 1, (i + 1) * (nb + 1) + j]
                    let vv = [vid(i, j), vid(i, j + 1), vid(i + 1, j + 1), vid(i + 1, j)]
                    var cr: [Int] = []
                    for e in 0..<4 {
                        let a = id[e], b = id[(e + 1) % 4], fa = F[a] - L, fb = F[b] - L
                        if (fa < 0) != (fb < 0) {
                            let k = ekey(vv[e], vv[(e + 1) % 4])
                            if cross[k] == nil { let t = fa / (fa - fb); cross[k] = onS(P[a] + (P[b] - P[a]) * t) }
                            cr.append(k)
                        }
                    }
                    var pairs: [(Int, Int)] = []
                    if cr.count == 2 { pairs = [(cr[0], cr[1])] } else if cr.count == 4 { pairs = [(cr[0], cr[1]), (cr[2], cr[3])] }
                    for (a, b) in pairs where a != b { adj[a, default: []].append(b); adj[b, default: []].append(a) }
                } }
                // つないで 1 本の線に（端があれば端から、なければ一周の輪）
                var used = Set<Int>()
                func walk(_ s0: Int) -> ([SIMD4<Double>], Bool) {
                    var line = [s0], prev = -1, cur = s0; used.insert(s0)
                    while let nx = adj[cur]?.first(where: { $0 != prev && !used.contains($0) }) { used.insert(nx); line.append(nx); prev = cur; cur = nx }
                    let closed = line.count > 2 && (adj[cur]?.contains(s0) ?? false)
                    var pts = line.compactMap { cross[$0] }; if closed { pts.append(pts[0]) }
                    return (pts, closed)
                }
                for k in adj.keys.sorted() where !used.contains(k) && (adj[k]?.count ?? 0) == 1 { let (pts, cl) = walk(k); if pts.count >= 2 { out.append((pts, col, cl)) } }
                for k in adj.keys.sorted() where !used.contains(k) { let (pts, cl) = walk(k); if pts.count >= 2 { out.append((pts, col, cl)) } }
            }
        }
        if cm == 5 {                                                     // 正 120 胞体の壁：となりの 2 部屋 a・b の中心から同じ近さ（(ca − cb)・p ＝ 0）の円のうち、a・b がいちばん近い所
            let cells = Self.cells120, C = cells.centers.prefix(120).map { $0 }, byRing = st.c120Ring && !cells.ring.contains(-1)
            let fams = shellFams(left: false), wl = (fams.first { $0.k == 3 } ?? fams[0]).list
            var nbr = [[Int]](repeating: [], count: 120)
            for (a, b) in cells.faceCells where a < 120 && b < 120 { nbr[a].append(b); nbr[b].append(a) }
            func cellCol(_ k: Int) -> SIMD3<Float> {
                byRing ? Self.hsl(Double((cells.ring[k] * 5) % 12) / 12, 0.85, 0.58) : (wl.min { abs($0.w - C[k].w * R) < abs($1.w - C[k].w * R) }?.col ?? SIMD3<Float>(1, 1, 1))
            }
            for (a, b) in cells.faceCells where a < 120 && b < 120 {
                guard let cc = circle(C[a] - C[b], 0) else { continue }
                let col = simd_mix(cellCol(a), cellCol(b), SIMD3(repeating: 0.5))
                func pt(_ f: Double) -> SIMD4<Double> { cc.0 + (cc.1 * cos(f) + cc.2 * sin(f)) * cc.3 }
                func ok(_ p: SIMD4<Double>) -> Bool {
                    let da = simd_dot(p, C[a]) - 1e-9
                    for k in nbr[a] where k != b { if simd_dot(p, C[k]) > da { return false } }
                    for k in nbr[b] where k != a { if simd_dot(p, C[k]) > da { return false } }
                    return true
                }
                let ns = 160, dfa = 2 * Double.pi / Double(ns)
                let oks = (0..<ns).map { ok(pt(Double($0) * dfa)) }
                guard oks.contains(true) else { continue }
                func edge(_ fIn: Double, _ fOut: Double) -> Double {     // ok の側と外の側の間を半分ずつ詰めて、壁の端（3 部屋の角）を正しく
                    var x = fIn, y = fOut
                    for _ in 0..<24 { let mid = (x + y) / 2; if ok(pt(mid)) { x = mid } else { y = mid } }
                    return x
                }
                if !oks.contains(false) { out.append(((0...ns).map { pt(Double($0) * dfa) }, col, true)); continue }
                let s0 = oks.firstIndex(of: false)!                        // 外の所から回り始める（一周のつなぎ目で切れない）
                var i = 0
                while i < ns {
                    let k = (s0 + i) % ns
                    if !oks[k] { i += 1; continue }
                    var j = i; while j + 1 < ns && oks[(s0 + j + 1) % ns] { j += 1 }
                    let fA = Double(s0 + i) * dfa, fB = Double(s0 + j) * dfa
                    let fs = edge(fA, fA - dfa), fe = edge(fB, fB + dfa)
                    let m = max(2, Int(((fe - fs) / dfa).rounded(.up)) * 2)
                    out.append(((0...m).map { pt(fs + (fe - fs) * Double($0) / Double(m)) }, col, false))
                    i = j + 1
                }
            }
        }
        if cIn == nil { neonCache = (key, out) } else { if neonCacheC.count > 80 { neonCacheC = [:] }; neonCacheC[key] = out }
        return out
    }
    /// ネオン：切り口の座標の面の線を、宙に浮く光る管（画面を向いたリボン）で。place：物体の 4D の点 → 画面の 3D（ばっさり・引きはがす途中・切り口だけの球）
    func drawNeonRings(_ e: MTLRenderCommandEncoder, _ u0: HLUni, _ m: simd_double4x4, tube: Double, center: SIMD3<Double>, shade: Double, inset: Double = 0, place: (SIMD4<Double>) -> SIMD3<Double>) {
        let (eye, cRv, cUv, _) = camBasis(), hw = Self.neonHalfWidth(st.spaceNow)
        let glassT = !st.spaceNow                                       // 通常の姿（宇宙モードでない）：光らない色ガラスの管（外へのにじみなし。光の来る側のふちに白い照り返し）
        let Lsc: SIMD3<Double> = simd_normalize(cUv - cRv)              // 照り返しの光の向き（画面の左上から）
        var rings: [([SIMD3<Double>], SIMD3<Float>, Bool)] = []
        for cv in neonCurves(m) {
            var pts = cv.p.map(place)
            if inset > 0 && cv.closed {                                // 輪を殻の面より内側へ（輪の真ん中へ 少し縮める。輪は殻の球の上なので、縮めると殻の内側に入る）
                let rc = pts.dropLast().reduce(SIMD3<Double>.zero, +) / Double(max(1, pts.count - 1))
                pts = pts.map { p in let d = p - rc, l = simd_length(d); return l > inset * 2 ? rc + d * ((l - inset) / l) : p }
            }
            rings.append((pts, cv.col, cv.closed))
        }
        // tube 0（ばっさりの切り口のまま）：太さのそろった、殻の色で光る輪（宇宙モードで切った本当の姿に近い。けばけばしいネオン）。
        // tube 1（引きはがした球）：丸い色つき蛍光灯。管の外側のふちは明るく、芯は白っぽく光り、内側のふちはその色の陰。
        //   内側へ その色の光がうすくにじむ（輪が重なると、内へ行くほど色が重なって球の陰影のように見える）。
        //   奥行き：遠い所は少し暗く細く（左のアナロジー球のように）
        var dmin = Double.greatestFiniteMagnitude, dmax = -dmin
        for (pts, _, _) in rings { for p in pts { let dd = simd_length(p - eye); dmin = min(dmin, dd); dmax = max(dmax, dd) } }
        let span = max(dmax - dmin, 1e-6)
        // 管の幅の向きの節（内側が＋）：(切り口のままの位置, 蛍光灯の位置, 蛍光灯の色の種類)
        let nodes: [(Double, Double, Int)] = [(-1, -2.6, 0), (-1, -1, 1), (-0.45, -0.45, 2), (0.45, 0.45, 3), (1, 1, 4), (1, 1, 5), (1, 4.5, 6)]
        let nodesOpen: [(Double, Double, Int)] = [(-1, -2.6, 0), (-1, -1, 1), (-0.45, -0.45, 2), (0.45, 0.45, 2), (1, 1, 1), (1, 2.6, 0)]   // 輪でない線（円錐の等高線・120 胞体の壁）：両側に同じ光
        var tri: [HLVert] = []
        for (pts, col, closed) in rings {
            let n = pts.count, nodes = closed ? nodes : nodesOpen
            var prevSd = SIMD3<Double>.zero
            let rc = pts.dropLast().reduce(SIMD3<Double>.zero, +) / Double(max(1, n - 1))   // 輪の真ん中（内側の向き）
            let c13 = simd_min(col * 1.3, SIMD3(repeating: 1))
            var rows: [[HLVert]] = []; rows.reserveCapacity(n)
            for i in 0..<n {
                let p = pts[i], tg = pts[min(n - 1, i + 1)] - pts[max(0, i - 1)]
                var sd = simd_cross(tg, eye - p); let l = simd_length(sd); sd = l < 1e-12 ? .zero : sd / l
                if closed { if simd_dot(sd, rc - p) < 0 { sd = -sd } }      // ＋を輪の内側へ
                else { if simd_dot(sd, prevSd) < 0 { sd = -sd }; prevSd = sd } // 輪でない線：となりの点と同じ側に（ねじれない）
                let z = (simd_length(p - eye) - dmin) / span           // 0 近い … 1 遠い
                // 球の奥の半分：うっすら暗く細く（正面から見ても、手前の輪がくっきり・奥の輪は沈んで、おわんの内側のように見える）
                let fk = simd_dot(simd_normalize(p - center), simd_normalize(eye - p)), sb = 1 - Self.smooth(-0.45, 0.35, fk)
                let back = Float(1 - shade * 0.55 * sb)
                let lit = Float(1.0 - 0.3 * z * tube) * back, ww = hw, tf = Float(tube)   // 遠近は光の加減だけ（太さはどこも同じ）
                let flat = SIMD4<Float>(c13 * back, 1)
                let sL: Double = simd_dot(-sd, Lsc)                    // ＋：管の外側のふちが光の側
                let hO = Float(Self.smooth(-0.2, 0.6, sL)), hI = Float(Self.smooth(-0.2, 0.6, -sL))
                rows.append(nodes.map { (of, ot0, kind) -> HLVert in
                    let c4: SIMD4<Float>, f4: SIMD4<Float>
                    var ot = ot0
                    if glassT {                                         // 色ガラスの管：外のにじみは ふちのすぐ外で消す。胴は殻の色、ふちは濃く、光の側のふちに白い照り返し
                        let body = simd_min(simd_mix(col, SIMD3(repeating: 1), SIMD3(repeating: 0.12)) * 1.2, SIMD3(repeating: 1)) * lit, wht = simd_min(simd_mix(col, SIMD3(repeating: 1), SIMD3(repeating: 0.9)), SIMD3(repeating: 1)) * lit
                        switch kind {
                        case 0: c4 = SIMD4(col * 0.3 * lit, 0); f4 = SIMD4(flat.x, flat.y, flat.z, 0); ot = -1.2
                        case 1: c4 = SIMD4(col * 0.7 * lit, 0.95); f4 = flat
                        case 2: c4 = SIMD4(simd_mix(body, wht, SIMD3(repeating: hO)), 0.9 + 0.1 * hO); f4 = SIMD4(simd_mix(c13, SIMD3(repeating: 1), SIMD3(repeating: 0.6)) * back, 1)
                        case 3: c4 = SIMD4(simd_mix(body, wht, SIMD3(repeating: hI)), 0.9 + 0.1 * hI); f4 = SIMD4(simd_mix(c13, SIMD3(repeating: 1), SIMD3(repeating: 0.6)) * back, 1)
                        case 4: c4 = SIMD4(col * 0.62 * lit, 1); f4 = flat
                        case 5: c4 = SIMD4(col * 0.3 * lit, 0); f4 = SIMD4(flat.x, flat.y, flat.z, 0)
                        default: c4 = SIMD4(col * 0.3 * lit, 0); f4 = SIMD4(flat.x, flat.y, flat.z, 0); ot = 1.2
                        }
                        let oo = of + (ot - of) * tube
                        return HLVert(p: SIMD4(SIMD3<Float>(p + sd * (ww * oo)), 1), n: .zero, c: simd_mix(f4, c4, SIMD4(repeating: tf)))
                    }
                    var of = of                                         // 宇宙：切り口のままの帯も ふちを なめらかに（外と内へ うすく消える）
                    if kind == 0 { of = of < 0 ? -1.8 : 1.8; ot = ot0 < 0 ? -4.2 : 4.2 }   // 外へのにじみを広く（輪でない線は両はしが この種類）
                    if kind == 6 { of = 1.8; ot = 6.5 }                 // 内へのにじみも広く
                    switch kind {
                    case 0: c4 = SIMD4(c13 * lit, 0); f4 = SIMD4(flat.x, flat.y, flat.z, 0)                             // 外の光のにじみ（すき通る）
                    case 1: c4 = SIMD4(simd_min(col * 1.35, SIMD3(repeating: 1)) * lit, 0.85); f4 = flat              // 管の外側のふち（くっきりの線にしない）
                    case 2: c4 = SIMD4(simd_mix(c13, SIMD3(repeating: 1), SIMD3(repeating: 0.9)) * lit, 1); f4 = SIMD4(simd_mix(c13, SIMD3(repeating: 1), SIMD3(repeating: 0.6)) * back, 1)   // 芯：白く強く光る（切り口のままも）
                    case 3: c4 = SIMD4(simd_mix(c13, SIMD3(repeating: 1), SIMD3(repeating: 0.35)) * lit, 1); f4 = SIMD4(simd_mix(c13, SIMD3(repeating: 1), SIMD3(repeating: 0.6)) * back, 1)   // 管の胴（芯の光が広がる）
                    case 4: c4 = SIMD4(simd_min(col * 1.0, SIMD3(repeating: 1)) * lit, 0.9); f4 = flat                // 内側のふち：暗い陰をやめて その色のまま
                    case 5: c4 = SIMD4(col * 1.0 * lit, 0.55); f4 = flat                                             // 内へのにじみの始まり（強め）。切り口のままは帯の内のふち
                    default: c4 = SIMD4(col * 0.6 * lit, 0); f4 = SIMD4(flat.x, flat.y, flat.z, 0)                    // にじみの終わり
                    }
                    let oo = of + (ot - of) * tube
                    return HLVert(p: SIMD4(SIMD3<Float>(p + sd * (ww * oo)), 1), n: .zero, c: simd_mix(f4, c4, SIMD4(repeating: tf)))
                })
            }
            for i in 0..<(n - 1) { for k in 0..<(nodes.count - 1) where !(closed && k == 4) {
                let a0 = rows[i][k], a1 = rows[i][k + 1], b0 = rows[i + 1][k], b1 = rows[i + 1][k + 1]
                tri += [a0, a1, b1, a0, b1, b0]
            } }
        }
        guard !tri.isEmpty, let buf = tri.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) else { return }
        var u = u0; u.model = matrix_identity_float4x4; u.g.z = 0; u.cut = .zero
        e.setRenderPipelineState(alphaPipe); e.setDepthStencilState(depthRead)   // 宇宙の明るい殻の上でも色が白く飛ばないよう、足し合わせにしない
        e.setVertexBuffer(buf, offset: 0, index: 0)
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: tri.count)
    }
    func drawSlicePlane2(_ e: MTLRenderCommandEncoder, _ u0: HLUni) {
        let R = Self.R, c = st.cutPos * R, lr = leftRot(), (eye, Rv, Uv, _) = camBasis()
        let rs = (max(0, R * R - c * c)).squareRoot()
        var tri: [HLVert] = []
        // 右で切る向きに当たる左の平面：x′ → x ＝ c、y′ → y ＝ c、w′ → z ＝ c（左の z は右の w）。z′ は左の球に当たる軸がないので出さない
        guard st.cut4Axis != 2 else { return }
        var nv = SIMD3<Double>(0, 0, 0); nv[st.cut4Axis == 3 ? 2 : st.cut4Axis] = 1
        let ctr = nv * c, e1 = simd_normalize(simd_cross(nv, abs(nv.y) < 0.9 ? SIMD3<Double>(0, 1, 0) : SIMD3<Double>(1, 0, 0))), e2 = simd_cross(nv, e1)
        // 円盤（うすい面）とふち
        for k in 0..<64 {
            let f0 = Double(k) / 64 * 2 * .pi, f1 = Double(k + 1) / 64 * 2 * .pi
            let q0: SIMD3<Double> = ctr + (e1 * cos(f0) + e2 * sin(f0)) * rs, q1: SIMD3<Double> = ctr + (e1 * cos(f1) + e2 * sin(f1)) * rs
            for q in [ctr, q0, q1] { tri.append(HLVert(p: SIMD4(SIMD3<Float>(q), 1), n: .zero, c: SIMD4(0.75, 0.85, 1.0, 0.10))) }
        }
        tri += Self.ribbon((0...96).map { j in let f = Double(j) / 96 * 2 * .pi; let d: SIMD3<Double> = e1 * cos(f) + e2 * sin(f); return ctr + d * rs }, SIMD4(0.85, 0.9, 1.0, 0.55), w: 0.006, eye: eye)
        // 輪が平面を貫く点：輪 (ρ cos u, ρ sin u, h) を傾けた点の nv の成分が c になる u（2 つ）
        let r2 = lr.transpose * nv
        func dot(_ p: SIMD3<Double>, _ col: SIMD3<Float>) {
            let rings: [(Double, SIMD4<Float>)] = [(0.07, SIMD4<Float>(col, 0.35)), (0.042, SIMD4<Float>(col, 1)), (0.018, SIMD4<Float>(1, 1, 1, 1))]
            func rim(_ f: Double, _ rad: Double) -> SIMD3<Double> { let d: SIMD3<Double> = Rv * cos(f) + Uv * sin(f); return p + d * rad }
            for (rad, cc) in rings {
                for k in 0..<20 {
                    let f0 = Double(k) / 20 * 2 * .pi, f1 = Double(k + 1) / 20 * 2 * .pi
                    for q in [p, rim(f0, rad), rim(f1, rad)] { tri.append(HLVert(p: SIMD4(SIMD3<Float>(q), 1), n: .zero, c: cc)) }
                }
            }
        }
        for (rho, h, col) in leftRings {
            let A = r2.x * rho, B = r2.y * rho, C = c - r2.z * h, M = (A * A + B * B).squareRoot()
            guard M > 1e-9, abs(C) <= M else { continue }
            let base = atan2(B, A), dl = acos(max(-1, min(1, C / M)))
            for uu in [base + dl, base - dl] { dot(lr * SIMD3(rho * cos(uu), rho * sin(uu), h), col) }
        }
        var u = u0; u.model = matrix_identity_float4x4; u.g.z = 0; u.cut = .zero
        e.setRenderPipelineState(alphaPipe); e.setDepthStencilState(depthAlways)
        tri.withUnsafeBytes { bb in if let buf = device.makeBuffer(bytes: bb.baseAddress!, length: bb.count, options: .storageModeShared) { e.setVertexBuffer(buf, offset: 0, index: 0) } }
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: tri.count)
    }
    /// 宇宙の背景の絵：画面の大きさ（左は 2 倍で描くので、その半分）で 1 度だけ作る
    func spaceBackground(_ sz: CGSize) -> MTLTexture? {
        let sc = side == .left ? 2.0 : 1.0, w = max(1, Int(Double(sz.width) / sc)), h = max(1, Int(Double(sz.height) / sc))
        if let t = bgTex, t.width == w, t.height == h { return t }
        if let t = bgTex2, t.width == w, t.height == h { return t }        // 動画を書き出している間は、画面の大きさと 16:9 の 2 つを覚えておく
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
        guard let tex = device.makeTexture(descriptor: d), let cb = queue.makeCommandBuffer() else { return nil }
        let rp = MTLRenderPassDescriptor(); rp.colorAttachments[0].texture = tex; rp.colorAttachments[0].loadAction = .dontCare; rp.colorAttachments[0].storeAction = .store
        guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return nil }
        var k = SIMD4<Float>(Float(Double(w) / Double(h)), 0, 0, 0)
        e.setRenderPipelineState(bgMakePipe); e.setFragmentBytes(&k, length: 16, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
        cb.commit()                                                     // この後で積む絵より先に GPU で描かれる（同じ列）
        bgTex2 = bgTex; bgTex = tex
        return tex
    }
    /// 宇宙モードの星（球面さんぽと同じ 12000 個）。星の数で間引く。右は超球の上、左は影（球の中）
    func drawStars(_ e: MTLRenderCommandEncoder, _ u: HLUni, _ h: HLRight, slice: Bool = false) {
        let z = side == .right && dvT > 0 ? Float(Self.diveEase(dvT).1) : 0   // ダイブで寄った割合
        guard st.spaceNow || z > 0.02, let b = starBuf else { return }
        let all = Renderer.starList.count, step = st.spaceNow ? max(1, Int((100 / max(5, st.starsPct)).rounded())) : 1
        var uu = u, hh = h, k = SIMD4<Float>(side == .right ? 0.02 : 0.015, side == .right ? 0 : 1, Float(step), (side == .right ? 0.9 : 0.42) * (st.spaceNow ? 1 : 0.6 * z))   // 左は球の中に詰まるので小さく淡く
        // またたき・十字の光：寄るほど強く（宇宙モードで外から見ている時も、ほんの少し）
        var tz = SIMD4<Float>(Float(nowT.truncatingRemainder(dividingBy: 1000)), st.spaceNow ? 0.15 : 0, z, Float(st.starDepth) * (1 - z))   // またたきはほんの少し。z：寄った時の遠近、w：引きの遠近
        // 4 方向レインボー：網目がにぎやかなので、星屑を強めに（大きく・明るく・よくまたたく）。網目に負けずに星の海が見えるように
        //   星は遠近つき（近いほど大きくくっきり、遠いほど小さく淡く。hh.e.z）で、空間の奥行きがわかるように
        if (st.shellModeNow == 1 || st.shellModeNow == 2) && !slice { k.w *= 1.8 + 0.8 * z; tz.y = max(tz.y, 0.1) * 2.2; hh.e.z = 1 }   // ダイブで寄るほど、さらに明るく
        else if !slice && z > 0.02 { k.w *= 1 + 1.4 * z; tz.y = max(tz.y, 0.1) * 1.6; hh.e.z = Float(smoothstep(0.2, 0.8, Double(z))) }   // ふつうのレインボーも、ダイブでは星屑を遠近つきの小さな点で多めに（牡丹雪にはしない）
        e.setVertexBytes(&tz, length: 16, index: 4); e.setFragmentBytes(&tz, length: 16, index: 4)
        if uu.cut.x < 4.5 || uu.cut.x > 5.5 { uu.cut = .zero }                            // 星を切るのは 4D ばっさりだけ
        if slice { k.y = 2; k.w = 2.2; k.z = 1 }                       // 4D の切り口：そばの星だけ（間引かず、明るく）
        e.setRenderPipelineState(starPipe); e.setDepthStencilState(depthRead)
        e.setVertexBuffer(b, offset: 0, index: 0); e.setVertexBytes(&uu, length: MemoryLayout<HLUni>.stride, index: 1)
        e.setVertexBytes(&hh, length: MemoryLayout<HLRight>.stride, index: 2); e.setVertexBytes(&k, length: 16, index: 3)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: slice ? all : all / step)
    }
    func drawLightWrap(_ e: MTLRenderCommandEncoder, _ u0: HLUni) {
        guard st.lightWrap, side == .right, !overview, !diveWipe, dvT == 0, st.walk, let src = wsrc else { return }
        let p = src().pos, poleD: Double = acos(min(1, abs(p.w))), kk: Double = 1 - smoothstep(0.55, 1.05, poleD), k = Float(kk)   // 近い方の極までの角度で、だんだん出す
        guard k > 0.01 else { return }
        let (eye, _, _, _) = camBasis(), T = nowT / 2.8
        let far = p.w > 0 ? SIMD3<Float>(0.72, 0.32, 1) : SIMD3<Float>(1, 0.22, 0.16)   // 反対側の極の色（アナ極の近くなら紫、カタ極の近くなら赤）
        var v: [HLCometVert] = []; v.reserveCapacity(18 * 80 * 6)
        func vert(_ a: SIMD3<Double>, _ q: SIMD4<Float>, _ c: SIMD4<Float>) -> HLCometVert { let f = SIMD3<Float>(a); return HLCometVert(p: SIMD4<Float>(f.x, f.y, f.z, 1), q: q, c: c) }
        func put(_ a: [SIMD3<Double>], _ q: [SIMD4<Float>], _ c: SIMD4<Float>) { for i in [0, 1, 2, 0, 2, 3] { v.append(vert(a[i], q[i], c)) } }
        func bead(_ c: SIMD3<Double>, _ r: Double, _ col: SIMD3<Float>, _ a: Float) {
            let fw = eye - c, up0 = abs(simd_normalize(fw).y) > 0.9 ? SIMD3<Double>(1, 0, 0) : SIMD3<Double>(0, 1, 0)
            let ax: SIMD3<Double> = simd_normalize(simd_cross(up0, fw)) * (r * 1.5), ay: SIMD3<Double> = simd_normalize(simd_cross(fw, ax)) * (r * 1.5), s: Float = 1.5
            let c0: SIMD3<Double> = c - ax - ay, c1: SIMD3<Double> = c + ax - ay, c2: SIMD3<Double> = c + ax + ay, c3: SIMD3<Double> = c - ax + ay
            let q0 = SIMD4<Float>(-s, -s, 15, 1), q1 = SIMD4<Float>(s, -s, 15, 1), q2 = SIMD4<Float>(s, s, 15, 1), q3 = SIMD4<Float>(-s, s, 15, 1)
            let cc: SIMD3<Float> = col * a
            put([c0, c1, c2, c3], [q0, q1, q2, q3], SIMD4<Float>(cc.x, cc.y, cc.z, a))
        }
        let M = 72
        for (n, dd) in Self.wrapDirs.enumerated() {
            var d = SIMD4<Double>(dd.x, dd.y, dd.z, 0); d -= p * simd_dot(d, p)
            let dl = simd_length(d); guard dl > 1e-6 else { continue }
            d /= dl
            func at(_ t: Double) -> (SIMD3<Double>, Double) { wPlace(p * cos(t) + d * sin(t)) }
            let phase = [0.0, 0.5].map { (T + $0 + Double(n) * 0.013).truncatingRemainder(dividingBy: 1) }
            let front = phase.map { Double.pi * (1 - $0) }                // 反対側（π）から自分（0）へ
            func light(_ t: Double) -> Float {
                var best = 0.0
                for f0 in front { let x = (t - f0) / 0.32; best = max(best, exp(-x * x)) }
                return Float(best)
            }
            var prev: (SIMD3<Double>, SIMD3<Double>, SIMD4<Float>)?
            for i in 0...M {
                let t = Double.pi * Double(i) / Double(M), (c, face) = at(t), a0 = at(max(0, t - 0.03)).0, b0 = at(min(.pi, t + 0.03)).0
                var sd: SIMD3<Double> = simd_cross(b0 - a0, eye - c)
                let l = simd_length(sd), wid: Double = 0.0065 * max(0.5, min(1, simd_length(eye - c) / 7.5))
                sd = l < 1e-12 ? SIMD3<Double>() : sd / l * wid
                let m = Float(t / .pi), base: SIMD3<Float> = simd_mix(SIMD3<Float>(0.75, 0.9, 1), far, SIMD3<Float>(repeating: m))
                let fk = Float(0.45 + 0.55 * face), st0d: Double = smoothstep(0, 0.1, t), st0 = Float(st0d)
                let lum: Float = (0.2 + 1.3 * light(t)) * k * fk * st0
                let bc: SIMD3<Float> = base * lum
                let col = SIMD4<Float>(bc.x, bc.y, bc.z, lum), lo: SIMD3<Double> = c - sd, hi: SIMD3<Double> = c + sd, kq = SIMD4<Float>(1, 0, 17, 1)
                if let (pl, pr, pc) = prev {
                    v.append(vert(pl, kq, pc)); v.append(vert(pr, kq, pc)); v.append(vert(hi, kq, col))
                    v.append(vert(pl, kq, pc)); v.append(vert(hi, kq, col)); v.append(vert(lo, kq, col))
                }
                prev = (lo, hi, col)
            }
            for t in front where t > 0.04 {
                let (c, face) = at(t), mixK = SIMD3<Float>(repeating: Float(t / .pi) * 0.8), bc: SIMD3<Float> = simd_mix(SIMD3<Float>(1, 1, 1), far, mixK)
                bead(c, 0.032, bc, k * Float(0.5 + 0.5 * face))
            }
        }
        bead(wPlace(-p).0, 0.075, far, k)                              // 自分の反対側の点：全部の線がここに集まる
        guard !v.isEmpty else { return }
        var u = u0
        e.setRenderPipelineState(cometPipe); e.setDepthStencilState(depthAlways)
        v.withUnsafeBytes { b in if let buf = device.makeBuffer(bytes: b.baseAddress!, length: b.count, options: .storageModeShared) { e.setVertexBuffer(buf, offset: 0, index: 0) } }
        var tm = SIMD4<Float>(Float(nowT.truncatingRemainder(dividingBy: 1000)), 0, 0, 0)
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&tm, length: 16, index: 2)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: v.count)
    }
    /// レンズフレア：天の川（さんぽと同じ y・z の大きな円）が画面に入ると、帯の上で画面の真ん中にいちばん近い所を光の元にして、
    ///   そこに光のにじみ、画面の真ん中をはさんだ反対側へ光の輪（色つき）が並び、横に光の筋。真ん中に近いほど強く、端から出ると消える。
    ///   ダイブの景色の時だけ（外から眺める時は出さない）。光の輪は、画面の手前の板（カメラの前）に置いて描く
    func drawFlare(_ e: MTLRenderCommandEncoder, _ u0: HLUni) {
        let dz = side == .right ? Self.diveEase(dvT).1 : 0
        var best = 0.0, nx = 0.0, ny = 0.0
        for i in 0..<96 {
            let th = Double(i) / 96 * 2 * .pi, (q, face) = walkPlace(SIMD4(0, cos(th), sin(th), 0))
            let clip = u0.mvp * SIMD4<Float>(SIMD3<Float>(q), 1)
            guard clip.w > 1e-4 else { continue }
            let x = Double(clip.x / clip.w), y = Double(clip.y / clip.w), edge = max(abs(x), abs(y)), r0 = (x * x + y * y).squareRoot()
            let sc = (1 - smoothstep(0.85, 1.25, edge)) * (0.35 + 0.65 * (1 - smoothstep(0, 1.1, r0))) * (face + (1 - face) * dz)
            if sc > best { best = sc; nx = x; ny = y }
        }
        let vis = best * smoothstep(0.3, 0.9, dz)                         // ダイブの景色の時だけ（外から超球を見ている時は出さない）
        guard vis > 0.01 else { return }
        let (eye, Rv, Uv, Bv) = camBasis(), D = 0.5, ty = tan(lastFov * .pi / 360), tx = ty * lastAsp
        func at(_ x: Double, _ y: Double) -> SIMD3<Double> { eye - Bv * D + Rv * (x * tx * D) + Uv * (y * ty * D) }
        var vs: [HLCometVert] = []
        // (位置：中心から見て source の何倍か、大きさ（画面の縦の割合）、色、強さ、種類 8 光の輪・9 横の筋)
        let parts: [(Double, Double, SIMD3<Float>, Float, Float)] = [
            (1.0, 0.16, SIMD3(1.0, 0.92, 0.8), 0.55, 8), (1.0, 0.9, SIMD3(0.75, 0.85, 1.0), 0.32, 9),
            (0.55, 0.05, SIMD3(0.6, 0.5, 1.0), 0.22, 8), (0.25, 0.09, SIMD3(0.4, 1.0, 0.8), 0.14, 8),
            (-0.2, 0.035, SIMD3(1.0, 0.8, 0.4), 0.25, 8), (-0.45, 0.12, SIMD3(0.5, 0.7, 1.0), 0.12, 8),
            (-0.8, 0.06, SIMD3(1.0, 0.5, 0.8), 0.18, 8), (-1.25, 0.2, SIMD3(0.55, 1.0, 0.7), 0.1, 8)]
        for (t, sz, col, a, kind) in parts {
            let cx = nx * t, cy = ny * t, c = at(cx, cy), h = sz * ty * D, w = kind > 8.5 ? h * 1.0 : h, hh = kind > 8.5 ? h * 0.06 : h
            let al = Float(vis) * a * 0.4                                 // うーっすら
            func v(_ x: Double, _ y: Double) -> HLCometVert { HLCometVert.at(c + Rv * (x * w) + Uv * (y * hh), x, y, kind, al, SIMD4<Float>(col, 1)) }
            vs += [v(-1, -1), v(1, -1), v(1, 1), v(-1, -1), v(1, 1), v(-1, 1)]
        }
        var u = u0; u.model = matrix_identity_float4x4
        e.setRenderPipelineState(cometPipe); e.setDepthStencilState(depthAlways)
        vs.withUnsafeBytes { b in e.setVertexBytes(b.baseAddress!, length: b.count, index: 0) }
        var tm = SIMD4<Float>(Float(nowT.truncatingRemainder(dividingBy: 1000)), 0, 0, 0)
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&tm, length: 16, index: 2)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vs.count)
    }
    /// 視点：左は正面（+z の 5.5 から、北極が手前）。右は正面から、ドラッグで回した向き
    /// 画面（観察者）の向きを超球の元の座標へ戻して、手前を向いている経度（ウェブ版の viewerPhi。SphereGeometry：x ＝ −cosφ·sinθ、z ＝ sinφ·sinθ）
    /// 断面カットが手前を切っているか：手前を切ると、見えるのは残った殻のお椀の内側（奥の半分）なので、殻を外から順に重ねる
    ///   （ふだんの順のままだと、いちばん外の殻の奥の面が最後に全部の上へ重なって、切る前の丸い球に見える）
    func cutFacesViewer() -> Bool {
        guard st.cutOn && dvT == 0 else { return false }              // ダイブ中は切らないので、殻の重ね順もふだんのまま
        switch st.cutKind {
        case 0:
            if st.cutRef == 0 { return cos(st.cutAngDeg * .pi / 180) > 0 }   // 画面に固定：0° ＝ 手前
            if st.cutRef == 3 { return simd_dot(HyperLabState.cut3Dir(st.cutAngDeg * .pi / 180, st.cut3Axis), camBasis().3) > 0 }
            // 物体に固定・ポリゴンカット：切り欠きの真ん中の向き（芯の面のまわりの角度。芯 W-Y なら SphereGeometry の経度：x ＝ −cosφ、z ＝ sinφ）が、今こちらを向いているか
            let ph = st.cutRef == 2 ? st.cutPhi : st.cutAngDeg * .pi / 180, v = xf(st.spineDir(ph))
            return simd_dot(SIMD3(v.x, v.y, v.z), camBasis().3) > 0
        case 1:
            switch st.cutRef {
            case 0: return st.planeDir == 0
            case 1, 3: var a = SIMD3<Double>(0, 0, 0); a[max(0, min(2, st.planeAx))] = 1; return simd_dot(a, camBasis().3) > 0.5
            default: return simd_dot(st.planeN, camBasis().3) > 0.5
            }
        case 2:
            // 4D ばっさり（x′・y′・z′ で切る。残るのは v[軸] ＜ c の側）：切り口の面が すけて見える見た目（黒いつやつや以外）で、切り口がこちらを向いている時は お椀の中を見ることになる。
            //   殻をふだんの順（内から外）で重ねると、外の殻の奥の壁が 中の殻の上にかぶさって、中の入れ子（たまねぎ）が見えなかった（外の殻の色の のっぺりした面に見えた）。
            //   黒いつやつやは 面が奥行きを書いて向こうを隠すので そのまま。宇宙モード（殻が線）も今まで通り
            guard st.cut4Keep == 1, st.cut4Axis < 3, st.sliceGapNow != 0, !st.spaceNow else { return false }
            return camBasis().0[st.cut4Axis] > st.cutPos * Self.R * Self.SCALE
        default: return false
        }
    }
    func viewerPhi() -> Double {
        let m = simd_double4x4(columns: (xf(SIMD4(1, 0, 0, 0)), xf(SIMD4(0, 1, 0, 0)), xf(SIMD4(0, 0, 1, 0)), xf(SIMD4(0, 0, 0, 1))))
        let (eye, _, _, _) = camBasis(), o = m.transpose * SIMD4(eye, 0)
        guard var a = st.spineAngle(o) else { return st.cutPhi }          // 芯の向きから見ている時（芯 W-Y なら真上・真下）は前のまま
        if a < 0 { a += 2 * .pi }
        return a
    }
    /// ナイフで切る殻：w 一定の殻のうち、画面の上でいちばん大きいもの（中心と半径。S³ の半径を 1 とした 4D）
    func knifeShell() -> (c: SIMD4<Double>, r: Double)? {
        let sh = ranges.filter { simd_length(SIMD3($0.c.x, $0.c.y, $0.c.z)) < 1e-9 }
        func size(_ r: (g: Range<Int>, l: Range<Int>, c: SIMD4<Double>, e: SIMD4<Double>)) -> Double { simd_length(walkPlace(r.e).0 - walkPlace(r.c).0) }
        guard let b = sh.max(by: { size($0) < size($1) }) else { return nil }
        let k = st.rOnly ? st.rOnlyR : 1                                  // この R だけ表示の時は、その S³ の上を切る
        return (b.c * k, simd_length(b.e - b.c) * k)
    }
    /// 殻の上の点（SphereGeometry と同じ並び：θ は y から、φ は経度。x ＝ −sinθ cosφ、z ＝ sinθ sinφ）
    static func knifePoint(_ c: SIMD4<Double>, _ r: Double, _ th: Double, _ ph: Double) -> SIMD4<Double> { c + SIMD4(-sin(th) * cos(ph), cos(th), sin(th) * sin(ph), 0) * r }
    /// ナイフの指している経度：画面の点（左上が 0 の点の座標、sz は画面の大きさ）の下にある、いちばん外の殻の手前の点の経度。殻の外なら nil
    ///   殻の点を画面に写して探すので、4D で回していても正しい（物体に固定の経度）
    func knifePick(_ pt: CGPoint, _ mvp: simd_float4x4, _ sz: CGSize) -> Double? {
        let W = Double(sz.width), H = Double(sz.height)
        guard W > 1, H > 1, let ks = knifeShell() else { return nil }
        let c = ks.c, rr = ks.r
        func scr(_ th: Double, _ ph: Double) -> (d: Double, z: Double)? {
            let q = mvp * SIMD4(SIMD3<Float>(walkPlace(Self.knifePoint(c, rr, th, ph)).0), 1)
            guard q.w > 1e-5 else { return nil }
            let sx = (Double(q.x / q.w) * 0.5 + 0.5) * W, sy = (0.5 - Double(q.y / q.w) * 0.5) * H
            return (hypot(sx - Double(pt.x), sy - Double(pt.y)), Double(q.z / q.w))
        }
        // 粗く：点の近くに写る殻の点のうち、いちばん手前（奥行きが小さい）
        let thr = 0.035 * min(W, H)
        var best: (th: Double, ph: Double, z: Double)? = nil
        for i in 1..<48 {
            let th = Double(i) / 48 * .pi
            for j in 0..<96 {
                let ph = Double(j) / 96 * 2 * .pi
                if let s = scr(th, ph), s.d < thr, s.z < (best?.z ?? .infinity) { best = (th, ph, s.z) }
            }
        }
        guard var b = best else { return nil }
        // 細かく：手前の面の上をたどって、画面の点にいちばん近い所へ（近づかなくなるまで歩く。ふちの近くは画面で縮んで見えるので、遠くまで歩くこともある）
        var bd = scr(b.th, b.ph)?.d ?? .infinity
        for step in [0.04, 0.01, 0.0025, 0.0006] {
            for _ in 0..<60 {
                var moved = false
                for di in -1...1 { for dj in -1...1 where di != 0 || dj != 0 {
                    let th = min(.pi - 1e-3, max(1e-3, b.th + Double(di) * step)), ph = b.ph + Double(dj) * step
                    if let s = scr(th, ph), s.d < bd { bd = s.d; b = (th, ph, s.z); moved = true }
                } }
                if !moved { break }
            }
        }
        // 芯の面のまわりの角度へ（芯 W-Y なら φ そのもの）。芯に w が入らない時は、いちばん外の殻（w ＝ 0）の上では角度が決まらないので切らない
        guard st.spineHasW, var a = st.spineAngle(Self.knifePoint(c, rr, b.th, b.ph) - c) else { return nil }
        a = a.truncatingRemainder(dividingBy: 2 * .pi)
        return a < 0 ? a + 2 * .pi : a
    }
    /// ナイフモード：指している経度を読み、押している間は切り欠き（ポリゴンカットの経度・開き具合）をリアルタイムに動かす。大きな超球の係だけ、毎コマ
    ///   引いて広げる：押した経度からドラッグした経度までを切る（回り込んだ分も足していく。最大 1 周）。付いてくる：開き具合の切り欠きの真ん中がナイフ
    func knifeStep(_ mvp: simd_float4x4, _ sz: CGSize) {
        guard st.knifeOn else { knifeWasDown = false; st.knifeLon = nil; return }
        let lon = (st.knifeDown ? st.knifePtr : st.knifeHover).flatMap { knifePick($0, mvp, sz) }
        if lon != nil || !st.knifeDown { st.knifeLon = lon }
        guard st.knifeDown else { knifeWasDown = false; return }
        if !knifeWasDown {
            knifeWasDown = true
            knifeStartLon = knifePick(st.knifeStart, mvp, sz)
            guard let s = knifeStartLon else { return }
            knifePrevLon = s; knifeSpan = 0
            st.cutOn = true; st.cutKind = 0; st.cutRef = 2; st.cutPhi = s
            if st.knifeMove { if st.cutWDeg < 10 { st.cutWDeg = 90 } } else { st.cutWDeg = 0 }
            return
        }
        guard let s = knifeStartLon, let l = lon else { return }
        if st.knifeMove { st.cutPhi = l; return }
        var d = l - knifePrevLon; d -= 2 * .pi * floor((d + .pi) / (2 * .pi))
        knifePrevLon = l; knifeSpan = max(-2 * .pi, min(2 * .pi, knifeSpan + d))
        st.cutPhi = s + knifeSpan / 2; st.cutWDeg = min(360, abs(knifeSpan) * 180 / .pi)
    }
    /// ドリルの穴：掘り始めた点から今いる所まで、超球の中をまっすぐ通る金色の線（中心を抜けると反対側へ続く）
    func drawDrill(_ e: MTLRenderCommandEncoder, _ u0: HLUni) {
        guard side == .right, !overview, st.drillK > 0.01, let w = wsrc?() else { return }
        if st.runLine { drawRunLine(e, u0); return }
        let p0 = st.drillS < 1 ? w.pos : -w.pos, R0 = st.drillR0, s = st.drillS, (eye, _, _, _) = camBasis()
        var v: [HLCometVert] = []
        func vert(_ a: SIMD3<Double>, _ q: SIMD4<Float>, _ c: SIMD4<Float>) -> HLCometVert { let f = SIMD3<Float>(a); return HLCometVert(p: SIMD4<Float>(f.x, f.y, f.z, 1), q: q, c: c) }
        func at(_ t: Double) -> SIMD3<Double> { walkPlace(p0 * (R0 * (1 - t))).0 }
        let M = 64, kq = SIMD4<Float>(1, 0, 17, 1), k = Float(st.drillK)
        var prev: (SIMD3<Double>, SIMD3<Double>, SIMD4<Float>)?
        for i in 0...M {
            let t = s * Double(i) / Double(M), p = at(t), a0 = at(max(0, t - 0.02)), b0 = at(t + 0.02)
            var sd: SIMD3<Double> = simd_cross(b0 - a0, eye - p)
            let l = simd_length(sd), wid: Double = 0.011 * max(0.5, min(1.4, simd_length(eye - p) / 7.5))
            sd = l < 1e-12 ? SIMD3<Double>() : sd / l * wid
            // 足し合わせで白く飛ばないよう、明るさは 0.7 まで
            let lum = k * Float(0.3 + 0.4 * Double(i) / Double(M)), col = SIMD4<Float>(lum, 0.62 * lum, 0.16 * lum, lum), lo = p - sd, hi = p + sd
            if let (pl, pr, pc) = prev {
                v.append(vert(pl, kq, pc)); v.append(vert(pr, kq, pc)); v.append(vert(hi, kq, col))
                v.append(vert(pl, kq, pc)); v.append(vert(hi, kq, col)); v.append(vert(lo, kq, col))
            }
            prev = (lo, hi, col)
        }
        guard !v.isEmpty else { return }
        var u = u0
        e.setRenderPipelineState(cometPipe); e.setDepthStencilState(depthRead)
        v.withUnsafeBytes { b in if let buf = device.makeBuffer(bytes: b.baseAddress!, length: b.count, options: .storageModeShared) { e.setVertexBuffer(buf, offset: 0, index: 0) } }
        var tm = SIMD4<Float>(Float(nowT.truncatingRemainder(dividingBy: 1000)), 0, 0, 0)
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&tm, length: 16, index: 2)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: v.count)
    }
    /// 超球ラン（ダイブ画面）：通った道を金色の線で。古い所ほど薄く、中心を抜けて反対側へ続く
    func drawRunLine(_ e: MTLRenderCommandEncoder, _ u0: HLUni) {
        let pts4 = st.runPathPoints()
        guard pts4.count > 1 else { return }
        let (eye, _, _, _) = camBasis(), pts = pts4.map { walkPlace($0).0 }
        var v: [HLCometVert] = []; v.reserveCapacity(pts.count * 6)
        func vert(_ a: SIMD3<Double>, _ q: SIMD4<Float>, _ c: SIMD4<Float>) -> HLCometVert { let f = SIMD3<Float>(a); return HLCometVert(p: SIMD4<Float>(f.x, f.y, f.z, 1), q: q, c: c) }
        let kq = SIMD4<Float>(1, 0, 17, 1), k = Float(st.drillK), n = pts.count
        var prev: (SIMD3<Double>, SIMD3<Double>, SIMD4<Float>)?
        for i in 0..<n {
            let p = pts[i], a0 = pts[max(0, i - 1)], b0 = pts[min(n - 1, i + 1)]
            var sd: SIMD3<Double> = simd_cross(b0 - a0, eye - p)
            let l = simd_length(sd), wid: Double = 0.011 * max(0.5, min(1.4, simd_length(eye - p) / 7.5))
            sd = l < 1e-12 ? SIMD3<Double>() : sd / l * wid
            let f = Double(i) / Double(n - 1), lum = k * Float(0.7 * f * f)          // 足し合わせで白く飛ばないよう、明るさは 0.7 まで
            let col = SIMD4<Float>(lum, 0.62 * lum, 0.16 * lum, lum), lo = p - sd, hi = p + sd
            if let (pl, pr, pc) = prev {
                v.append(vert(pl, kq, pc)); v.append(vert(pr, kq, pc)); v.append(vert(hi, kq, col))
                v.append(vert(pl, kq, pc)); v.append(vert(hi, kq, col)); v.append(vert(lo, kq, col))
            }
            prev = (lo, hi, col)
        }
        guard !v.isEmpty else { return }
        var u = u0
        e.setRenderPipelineState(cometPipe); e.setDepthStencilState(depthRead)
        v.withUnsafeBytes { b in if let buf = device.makeBuffer(bytes: b.baseAddress!, length: b.count, options: .storageModeShared) { e.setVertexBuffer(buf, offset: 0, index: 0) } }
        var tm = SIMD4<Float>(Float(nowT.truncatingRemainder(dividingBy: 1000)), 0, 0, 0)
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&tm, length: 16, index: 2)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: v.count)
    }
    /// 芯の近道レース（B⁴Lab）：同じ速さの 2 つの光が、出発点 p から真裏の −p まで競走する。
    ///   ピンク：表面（S³）の大円を半周（長さ πR）。金：芯をまっすぐ（長さ 2R）。道の全体は細くうすく、通った所は太く、先頭に光の玉。
    ///   線は色のついた帯で（光の足し合わせだと、明るい殻の上で白く飛んで色が分からない）。2 回描いて、殻にかくれた所もうすく見せる
    /// なめらか：自分のまわりの光。自分のいる所に、その場所の色（殻の色まぜと同じ式＝色の配合の札の玉の色）のやわらかい光の玉を足す。
    ///   もやの玉の中で「あの色の所にいる」が見える。色は あざやかに・明るくして、上にのせる（足し合わせだと 明るいもやの上で白く飛んで、色が消える）。
    ///   その上に、小さな光を少しだけ足し合わせる（光って見えるように）。奥行きは見ない＝もやの奥でも見える
    func drawSelfGlow(_ e: MTLRenderCommandEncoder, _ u0: HLUni) {
        guard side == .right, !overview, dvT == 0, st.coordModel == 6, st.mixOn, st.walk, let w = wsrc?() else { return }
        var u = u0
        let (eye, Rv, Uv, _) = camBasis(), c = walkPlace(w.pos).0
        var col = Self.smoothCol(w.pos)
        let lum = simd_dot(col, SIMD3<Float>(0.299, 0.587, 0.114))
        col = simd_max(SIMD3<Float>(), simd_mix(SIMD3<Float>(repeating: lum), col, SIMD3<Float>(repeating: 1.6)))
        col /= max(col.max(), 1e-3)
        let k = max(0.3, min(1.4, simd_length(eye - c) / 7.5))
        var v: [HLCometVert] = []
        let quad: [(Double, Double)] = [(-1, -1), (1, -1), (1, 1), (-1, -1), (1, 1), (-1, 1)]
        for (size, al) in [(1.3, Float(0.7)), (0.55, Float(0.3))] {
            let hs = size * k
            for (x, y) in quad { v.append(HLCometVert.at(c + Rv * (x * hs) + Uv * (y * hs), x, y, 18, al, SIMD4<Float>(col, 1))) }
        }
        e.setRenderPipelineState(cometOverPipe); e.setDepthStencilState(depthAlways)
        v.withUnsafeBytes { b in if let buf = device.makeBuffer(bytes: b.baseAddress!, length: b.count, options: .storageModeShared) { e.setVertexBuffer(buf, offset: 0, index: 0) } }
        var tm = SIMD4<Float>(0, 0, 0, 0)
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&tm, length: 16, index: 2)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)      // 大きな光：上にのせる
        e.setRenderPipelineState(cometPipe)
        e.drawPrimitives(type: .triangle, vertexStart: 6, vertexCount: 6)      // 小さな光：足し合わせ
    }
    func drawRace(_ e: MTLRenderCommandEncoder, _ u0: HLUni) {
        guard side == .right, !overview, st.raceOn else { return }
        let p = st.raceP, q = st.raceQ, (eye, Rv, Uv, _) = camBasis(), kc = st.raceCoreK, ks = st.raceSurfK
        let gold = SIMD3<Float>(1, 0.78, 0.15), pink = SIMD3<Float>(1, 0.4, 0.75), white = SIMD3<Float>(0.9, 0.95, 1)
        func core(_ t: Double) -> SIMD3<Double> { walkPlace(p * (1 - 2 * t)).0 }
        func surf(_ t: Double) -> SIMD3<Double> { let a = t * Double.pi; return walkPlace(p * cos(a) + q * sin(a)).0 }
        func pts(_ f: (Double) -> SIMD3<Double>, _ upTo: Double, _ M: Int) -> [SIMD3<Double>] { upTo > 1e-4 ? (0...M).map { f(upTo * Double($0) / Double(M)) } : [] }
        let ctr = walkPlace(SIMD4<Double>(0, 0, 0, 0)).0, wk = max(0.5, min(1.4, simd_length(eye - ctr) / 7.5))
        var tri: [HLVert] = []
        tri += Self.ribbon(pts(core, 1, 48), SIMD4<Float>(gold, 0.35), w: 0.007 * wk, eye: eye)       // これから通る道（細くうすく）
        tri += Self.ribbon(pts(surf, 1, 96), SIMD4<Float>(pink, 0.35), w: 0.007 * wk, eye: eye)
        tri += Self.ribbon(pts(core, kc, 48), SIMD4<Float>(gold, 0.8), w: 0.02 * wk, eye: eye)        // 通った道（太く）
        tri += Self.ribbon(pts(surf, ks, 96), SIMD4<Float>(pink, 0.8), w: 0.02 * wk, eye: eye)
        var u = u0
        if !tri.isEmpty {
            var ut = u0; ut.model = matrix_identity_float4x4; ut.cut = .zero; ut.g.z = 0
            e.setRenderPipelineState(alphaPipe)
            tri.withUnsafeBytes { b in if let buf = device.makeBuffer(bytes: b.baseAddress!, length: b.count, options: .storageModeShared) { e.setVertexBuffer(buf, offset: 0, index: 0) } }
            e.setVertexBytes(&ut, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&ut, length: MemoryLayout<HLUni>.stride, index: 1)
            e.setDepthStencilState(depthAlways); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: tri.count)
            e.setDepthStencilState(depthRead); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: tri.count)
        }
        var v: [HLCometVert] = []
        let quad: [(Double, Double)] = [(-1, -1), (1, -1), (1, 1), (-1, -1), (1, 1), (-1, 1)]
        func dot(_ c: SIMD3<Double>, _ size: Double, _ kind: Float, _ al: Float, _ col: SIMD3<Float>) {
            let hs = size * max(0.3, min(1.4, simd_length(eye - c) / 7.5))
            for (x, y) in quad { v.append(HLCometVert.at(c + Rv * (x * hs) + Uv * (y * hs), x, y, kind, al, SIMD4<Float>(col, 1))) }
        }
        let start = core(0), goal = core(1)
        dot(start, 0.3, 5, 0.9, white)                                    // 出発（輪）
        dot(goal, 0.3, kc >= 1 ? 4 : 5, 0.9, kc >= 1 ? gold : white)      // 真裏（芯の光が着いたら星に）
        dot(core(kc), 0.6, 4, 1, gold); dot(surf(ks), 0.6, 4, 1, pink)
        e.setRenderPipelineState(cometPipe); e.setDepthStencilState(depthAlways)
        v.withUnsafeBytes { b in if let buf = device.makeBuffer(bytes: b.baseAddress!, length: b.count, options: .storageModeShared) { e.setVertexBuffer(buf, offset: 0, index: 0) } }
        var tm = SIMD4<Float>(Float(nowT.truncatingRemainder(dividingBy: 1000)), 0, 0, 0)
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&tm, length: 16, index: 2)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: v.count)
        // 道の長さの札：芯の道は真ん中（＝中心）の横、表面の道は真ん中の外がわ
        var side2: SIMD3<Double> = simd_cross(goal - start, eye - ctr)
        let sl = simd_length(side2); side2 = sl > 1e-9 ? side2 / sl : Uv
        let mid = surf(0.5), out = mid - ctr, ol = simd_length(out)
        e.setRenderPipelineState(lbPipe); e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
        drawLabel(e, "2R", gold, ctr + side2 * 0.22, k: 0.7)
        drawLabel(e, "πR", pink, mid + (ol > 1e-6 ? out / ol * 0.22 : Uv * 0.22), k: 0.7)
    }
    /// ナイフの刃：指している経度に、いちばん外の殻の少し外を北極から南極まで光る線。殻の向こう側は薄く
    func drawKnife(_ e: MTLRenderCommandEncoder, _ u0: HLUni) {
        guard st.knifeOn, side == .right, !overview, !diveWipe, dvT == 0, let ph = st.knifeLon, let ks = knifeShell() else { return }
        let c = ks.c, rr = ks.r, (eye, _, _, _) = camBasis(), ctr = walkPlace(c).0
        var v: [HLCometVert] = []; v.reserveCapacity(64 * 6)
        func vert(_ a: SIMD3<Double>, _ q: SIMD4<Float>, _ c: SIMD4<Float>) -> HLCometVert { let f = SIMD3<Float>(a); return HLCometVert(p: SIMD4<Float>(f.x, f.y, f.z, 1), q: q, c: c) }
        //   刃は芯の軸（芯 W-X・W-Y・W-Z の x・y・z）の＋から−まで、芯のまわりの角度 ph の向きを通る半円（芯 W-Y なら北極から南極までの経線）
        var ax = SIMD4<Double>(); ax[min(2, st.cutSpine)] = 1; let dv = st.spineDir(ph)
        func at(_ t: Double) -> SIMD3<Double> { walkPlace(c + (ax * cos(t) + dv * sin(t)) * (rr * 1.012)).0 }
        let M = 64, kq = SIMD4<Float>(1, 0, 17, 1)
        var prev: (SIMD3<Double>, SIMD3<Double>, SIMD4<Float>)?
        for i in 0...M {
            let t = Double.pi * Double(i) / Double(M), p = at(t), a0 = at(max(0, t - 0.03)), b0 = at(min(.pi, t + 0.03))
            var sd: SIMD3<Double> = simd_cross(b0 - a0, eye - p)
            let l = simd_length(sd), wid: Double = 0.009 * max(0.5, min(1.4, simd_length(eye - p) / 7.5))
            sd = l < 1e-12 ? SIMD3<Double>() : sd / l * wid
            let front = simd_dot(p - ctr, eye - p) > 0
            let lum: Float = (front ? 1.5 : 0.3) * (st.knifeDown ? 1.3 : 1)
            let col = SIMD4<Float>(lum, 0.96 * lum, 0.82 * lum, lum), lo = p - sd, hi = p + sd
            if let (pl, pr, pc) = prev {
                v.append(vert(pl, kq, pc)); v.append(vert(pr, kq, pc)); v.append(vert(hi, kq, col))
                v.append(vert(pl, kq, pc)); v.append(vert(hi, kq, col)); v.append(vert(lo, kq, col))
            }
            prev = (lo, hi, col)
        }
        guard !v.isEmpty else { return }
        var u = u0
        e.setRenderPipelineState(cometPipe); e.setDepthStencilState(depthAlways)
        v.withUnsafeBytes { b in if let buf = device.makeBuffer(bytes: b.baseAddress!, length: b.count, options: .storageModeShared) { e.setVertexBuffer(buf, offset: 0, index: 0) } }
        var tm = SIMD4<Float>(Float(nowT.truncatingRemainder(dividingBy: 1000)), 0, 0, 0)
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&tm, length: 16, index: 2)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: v.count)
    }
}
