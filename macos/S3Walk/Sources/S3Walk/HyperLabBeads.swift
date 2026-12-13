// ホップ・ビーズ：4D 断面のすき間の柄（ビーズは 殻の切り口の輪に丸をならべたもの。下の drawCutBeads）。S³ をすき間なくうめる ホップの輪（たがいに 1 回ずつからみあった大円）を たくさん描いておき、刃の超平面で切る。
//   輪は線なので、切り口では点になる（1 本の輪は 刃をちょうど 2 か所で貫く）。切り口の上に ビーズ（光る点）が 2 つずつ、宇宙モードの星のように散らばる。
//   色は輪ごとの虹（ホップの底の球 S² の上の場所：経度で色合い、緯度で明るさ）。同じ色の 2 つのビーズは 同じ輪の仲間。
//   4D の光：見ている側の 4D の向きから光を当て、昼の側のビーズは明るく、夜の側はほんのり（点だけでも球に見える）
import SwiftUI
import MetalKit

extension HyperLabRenderer {
    typealias HopfFiber = (A: SIMD4<Double>, B: SIMD4<Double>, col: SIMD3<Float>)
    static var hopfCache: [Int: [HopfFiber]] = [:]
    /// ホップの輪 count 本：底の球 S² の上に ほぼ等しい間隔（フィボナッチのらせん）で点をとり、その点の輪 p(t) ＝ A cos t ＋ B sin t（単位の大円）
    static func hopfFibers(_ count: Int) -> [HopfFiber] {
        if let c = hopfCache[count] { return c }
        var out: [HopfFiber] = []; out.reserveCapacity(count)
        let ga = Double.pi * (3 - 5.0.squareRoot())
        for i in 0..<count {
            let z = 1 - 2 * (Double(i) + 0.5) / Double(count), th = acos(z), ph = (Double(i) * ga).truncatingRemainder(dividingBy: 2 * .pi)
            let ce = cos(th / 2), se = sin(th / 2)
            // (cos η · e^{i(φ＋t)}, sin η · e^{it})（η ＝ θ/2）。φ ごと・η ごとに別の輪で、どの 2 本も 1 回ずつからみあう
            let A = SIMD4<Double>(ce * cos(ph), ce * sin(ph), se, 0), B = SIMD4<Double>(-ce * sin(ph), ce * cos(ph), 0, se)
            out.append((A, B, hsl(ph / (2 * .pi), 0.85, 0.38 + 0.32 * (1 - z) / 2)))
        }
        hopfCache[count] = out
        return out
    }
    /// 半径 rr の S³ の上のホップの輪が、刃の超平面（a4・p ＝ c）を貫く点（物体の 4D の点）と 輪の色。
    ///   輪 rr(A cos t ＋ B sin t) で a4・p ＝ rr(α cos t ＋ β sin t) ＝ c → t ＝ atan2(β, α) ± acos(c ／ (rr·√(α²＋β²)))
    static func hopfHits(_ m: simd_double4x4, ax: Int, c: Double, rr: Double, count: Int) -> [(p: SIMD4<Double>, col: SIMD3<Float>)] {
        let a4 = SIMD4<Double>(m.columns.0[ax], m.columns.1[ax], m.columns.2[ax], m.columns.3[ax])
        var out: [(p: SIMD4<Double>, col: SIMD3<Float>)] = []; out.reserveCapacity(count * 2)
        for f in hopfFibers(count) {
            let al = simd_dot(a4, f.A) * rr, be = simd_dot(a4, f.B) * rr, rh = (al * al + be * be).squareRoot()
            guard rh > abs(c) + 1e-9 else { continue }                     // 輪が刃にとどかない（切り口のそとを通る）
            let t0 = atan2(be, al), dt = acos(max(-1, min(1, c / rh)))
            for t in [t0 - dt, t0 + dt] { out.append(((f.A * cos(t) + f.B * sin(t)) * rr, f.col)) }
        }
        return out
    }
    // ---- ⇧ で引きはがす：断面の形のまま切り口だけへ ----
    static func m4of3(_ a: simd_double3x3) -> simd_double4x4 { simd_double4x4(columns: (SIMD4(a[0], 0), SIMD4(a[1], 0), SIMD4(a[2], 0), SIMD4(0, 0, 0, 1))) }
    static func isIdent3(_ a: simd_double3x3) -> Bool { (0..<3).allSatisfy { c in (0..<3).allSatisfy { abs(a[c][$0] - (c == $0 ? 1 : 0)) < 1e-9 } } }
    /// ばっさりの面の形 A（切り口の 3D の座標 q → 画面。A の列は ±ρ の差）から、向き Q をのぞいたゆがみ W（Q·W·q·SCALE ＝ A·q／2ρ）。
    ///   w′ の向き（面の厚み）は 4D の目の向きでほとんどつぶれる：右手の向きにそろえ、厚みは投影どおり（真ん中で切ると線。逆行列のためにごくわずかだけ残す）
    static func faceWarp(_ Q: simd_double3x3, _ A: simd_double3x3, ax: Int, scale: Double) -> simd_double3x3 {
        var W = Q.transpose * A * (1 / scale)
        if ax < 3 {
            let i = (ax + 1) % 3, j = (ax + 2) % 3, cr = simd_cross(W[i], W[j]), lc = simd_length(cr)
            if lc > 1e-12 {
                let dir = cr / lc, g = (simd_length(W[i]) * simd_length(W[j])).squareRoot(), along = simd_dot(W[ax], dir)
                W[ax] = W[ax] - dir * along + dir * max(abs(along), 1e-4 * g)
            }
        }
        return W
    }
    /// ゆがんだ切り口だけの球の網：単位球の網（drawSliceBall と同じ）で、法線だけ (WᵀW)⁻¹ n にしておく（model ＝ Q·W·k で写すと 本当の法線 W⁻ᵀ n の向きに）
    func warpMesh(_ W: simd_double3x3) -> MTLBuffer? {
        let key = (0..<3).flatMap { c in (0..<3).map { W[c][$0] } }
        if let w = warpMeshC, w.key == key { return w.buf }
        let G = (W.transpose * W).inverse
        var v: [HLVert] = []; let na = 96, nb = 192; v.reserveCapacity(na * nb * 6)
        func pt(_ i: Int, _ j: Int) -> HLVert {
            let th = Double(i) / Double(na) * .pi, ph = Double(j) / Double(nb) * 2 * .pi
            let p = SIMD3<Double>(sin(th) * cos(ph), cos(th), sin(th) * sin(ph)), n = simd_normalize(G * p)
            return HLVert(p: SIMD4(SIMD3<Float>(p), 1), n: SIMD4(SIMD3<Float>(n), 0), c: SIMD4(1, 1, 1, 1))
        }
        for i in 0..<na { for j in 0..<nb { v += [pt(i, j), pt(i + 1, j), pt(i + 1, j + 1), pt(i, j), pt(i + 1, j + 1), pt(i, j + 1)] } }
        guard let buf = v.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) else { return nil }
        warpMeshC = (key, buf); return buf
    }
    /// 4D の外積：a・b・c のどれにも直交する向き（4 行 4 列の行列式を 1 行めで展開した 余因子）
    static func cross4(_ a: SIMD4<Double>, _ b: SIMD4<Double>, _ c: SIMD4<Double>) -> SIMD4<Double> {
        func d3(_ a0: Double, _ a1: Double, _ a2: Double, _ b0: Double, _ b1: Double, _ b2: Double, _ c0: Double, _ c1: Double, _ c2: Double) -> Double {
            a0 * (b1 * c2 - b2 * c1) - a1 * (b0 * c2 - b2 * c0) + a2 * (b0 * c1 - b1 * c0)
        }
        return SIMD4<Double>(d3(a.y, a.z, a.w, b.y, b.z, b.w, c.y, c.z, c.w), -d3(a.x, a.z, a.w, b.x, b.z, b.w, c.x, c.z, c.w),
                             d3(a.x, a.y, a.w, b.x, b.y, b.w, c.x, c.y, c.w), -d3(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z))
    }
    /// 切り口の 2 次元球面（超球面 ∩ 刃。刃の法線 n4）の上の点 p で、面にそう 2 本の 4D の向き（t：線の向き・q：面の中でそれに直交）。
    ///   t4 が 0（線のない粒）の時は 適当な向きから
    static func cutTangents(_ p: SIMD4<Double>, _ t4: SIMD4<Double>, _ n4: SIMD4<Double>) -> (SIMD4<Double>, SIMD4<Double>)? {
        let pl = simd_length(p); guard pl > 1e-9 else { return nil }
        let pn = p / pl
        var n = n4 - pn * simd_dot(n4, pn); let nl = simd_length(n); guard nl > 1e-9 else { return nil }; n /= nl
        func ortho(_ v: SIMD4<Double>) -> SIMD4<Double> { v - pn * simd_dot(v, pn) - n * simd_dot(v, n) }
        var t = ortho(t4)
        if simd_length(t) < 1e-9 { for k in 0..<4 { var v = SIMD4<Double>(); v[k] = 1; t = ortho(v); if simd_length(t) > 0.3 { break } } }
        let tl = simd_length(t); guard tl > 1e-9 else { return nil }; t /= tl
        let q = cross4(n, pn, t), ql = simd_length(q); guard ql > 1e-9 else { return nil }
        return (t, q / ql)
    }
    /// 2D ビーズの向き：切り口の面にそう 2 本を 画面の 3D に写したもの（eT 線の向き・eN 面の中のもう 1 本。長い方を 1 にそろえる）。
    ///   面が横向きに写る所では eN が短くなり、粒は 横から見た紙のように うすくなる。long：線の上の粒（線の向きに細長く）
    typealias FlatFrame = (eT: SIMD3<Double>, eN: SIMD3<Double>, long: Bool)
    static func flatFrame(_ p: SIMD4<Double>, _ t4: SIMD4<Double>, _ n4: SIMD4<Double>, place: (SIMD4<Double>) -> SIMD3<Double>) -> FlatFrame? {
        guard let (t, q) = cutTangents(p, t4, n4) else { return nil }
        let eps = 1e-3 * simd_length(p), P0 = place(p)
        let A = (place(p + t * eps) - P0) / eps, B = (place(p + q * eps) - P0) / eps
        let s = max(simd_length(A), simd_length(B))
        guard s > 1e-9 else { return nil }
        return (A / s, B / s, simd_length(t4) > 1e-12)
    }
    /// ビーズの丸の半径（世界の長さ）。殻の切り口の輪に、直径の 1.35 倍ずつの間をあけて ならべる
    static let beadR = 0.012
    /// ビーズを描く。place：物体の 4D の点 → 画面の 3D（切り口だけの球・ばっさりの面・引きはがす途中）。
    ///   center：切り口だけの球の中心（奥の半分のビーズは うすく。ばっさりは nil）。fade：詰めた中の超球面のうすさ。heat：内核の演出の強さ
    /// 刃が緯度の殻（w ＝ 一定）とどれだけ平行か：1 ぴったり平行（切り口の球の上で 殻の番号がどこも同じ）… 0 ふつうに交わる（殻をいくつもまたぐ）。
    ///   切り口の球（刃 a4·p ＝ c と 半径 rr の超球面）の上で w は a4w·c ± ρ·√(1 − a4w²)。その幅を 殻の番号で数えて、0.3 枚ぶんまでは 1、2.5 枚ぶんで 0
    static func parallelK(a4w: Double, c: Double, rr: Double, n: Int) -> Double {
        let rho = max(0, rr * rr - c * c).squareRoot(), hw = rho * max(0, 1 - a4w * a4w).squareRoot(), wc = a4w * c
        let lo = acos(max(-1, min(1, (wc + hw) / rr))), hi = acos(max(-1, min(1, (wc - hw) / rr)))
        return 1 - smooth(0.3, 2.5, (hi - lo) / ((Double.pi / 2 - MIN_THETA) / Double(max(1, n - 1))))
    }
    func drawCutBeads(_ e: MTLRenderCommandEncoder, _ u0: HLUni, _ m: simd_double4x4, rr: Double, count: Int, center: SIMD3<Double>?, fade: Float = 1, heat: Double = 0, place: (SIMD4<Double>) -> SIMD3<Double>) {
        let ax = max(0, min(3, st.cut4Axis)), c = st.cutPos * Self.R
        var hits: [(P: SIMD3<Double>, p: SIMD4<Double>, col: SIMD3<Float>, k: Float, a: Float)] = []
        var tans: [SIMD4<Double>] = []                                   // 2D ビーズ：粒ごとの輪の向き（物体の 4D。色の場の粒は 0）
        var dirs: [SIMD3<Double>] = []                                   // 細長いビーズ：粒ごとの輪の向き（画面の 3D。色の場の粒は 0 ＝ 丸いまま）   // a：濃さ（色の場のビーズは 平行から離れるほどうすく）
        if st.sliceGapNow == 9 {
            // ビーズ：殻の切り口の輪（宇宙・リボンと同じ所。経度・円錐・正 120 胞体の線も）に、くっきりした丸を 糸に通したように同じ間かくでならべる
            // 詰めた中の殻（半径 rr）は 外の殻を sc 倍に縮めたもの：刃を 1／sc 倍の所に置いて外の殻を切った線を、sc 倍に
            let sc = rr / Self.R, cE = c / sc
            guard abs(cE) < Self.R - 1e-6 else { return }
            let step = Self.beadR * (st.beadLongNow ? 4.3 : 2.7)         // 細長いビーズは 粒が長いぶん 間を広く
            for cv in neonCurves(m, cIn: abs(sc - 1) < 1e-9 ? nil : cE) where cv.p.count > 1 {
                let P4 = cv.p.map { $0 * sc }, Q = P4.map(place); var s = step * 0.5
                for i in 1..<Q.count {
                    let a = Q[i - 1], b = Q[i], L = simd_length(b - a)
                    let dd: SIMD4<Double> = P4[i] - P4[i - 1], d3: SIMD3<Double> = L > 1e-12 ? (b - a) / L : .zero
                    while s < L { let f = s / L; hits.append((a + (b - a) * f, P4[i - 1] + (P4[i] - P4[i - 1]) * f, cv.col, 1, 1)); tans.append(dd); dirs.append(d3); s += step }
                    s -= L
                }
            }
            // 色の場：刃が殻と平行に近い時（a4 ≈ ±w）は 切り口の輪がほとんどない（ぴったり平行なら 1 本もない）。
            //   そこで切り口の球を ビーズでまるごと包む。1 粒ずつ、その点の w で 上下の殻の色をまぜ、殻に近いほど明るく（すき間のまん中ではうっすら）。
            //   刃が傾くと 球の上で w が変わるので、明るい所が輪のまわりの帯になり、濃さ（parallelK）が下がって 輪だけへ なめらかに変わる
            let a4 = SIMD4<Double>(m.columns.0[ax], m.columns.1[ax], m.columns.2[ax], m.columns.3[ax]), cm = st.coordModel
            let rho = max(0, Self.R * Self.R - cE * cE).squareRoot()      // 外の殻の大きさで考えて、最後に sc 倍
            let nL = max(2, st.layers), pk = Self.parallelK(a4w: a4.w, c: cE, rr: Self.R, n: nL)
            if pk > 0.02 && (cm == 0 || cm == 2 || cm == 4) && rho > 1e-3 {
                let p0 = a4 * cE, angT = (Double.pi / 2 - Self.MIN_THETA) / Double(nL - 1)
                let lcN = (0..<nL).map { Self.layerColor($0, nL, false) }, lcS = (0..<nL).map { Self.layerColor($0, nL, $0 < nL - 1) }
                var bs: [SIMD4<Double>] = []                           // 刃の中の 3 本の向き（a4 に直交）
                for k in 0..<4 where bs.count < 3 {
                    var v = SIMD4<Double>(0, 0, 0, 0); v[k] = 1; v -= a4 * simd_dot(v, a4)
                    for b in bs { v -= b * simd_dot(v, b) }
                    if simd_length(v) > 1e-6 { bs.append(simd_normalize(v)) }
                }
                if bs.count == 3 {
                    let sp = step * 1.5, area = 4 * Double.pi * pow(rho * sc * Self.SCALE, 2), nP = max(60, min(6000, Int(area / (sp * sp))))
                    let ga = Double.pi * (3 - 5.0.squareRoot())
                    for i in 0..<nP {                                  // フィボナッチのらせんで 球面にほぼ同じ間かく
                        let z = 1 - 2 * (Double(i) + 0.5) / Double(nP), r = (1 - z * z).squareRoot(), ph = Double(i) * ga
                        let po = p0 + (bs[0] * (r * cos(ph)) + bs[1] * (r * sin(ph)) + bs[2] * z) * rho
                        let th = acos(max(-1, min(1, po.w / Self.R))), south = th > Double.pi / 2
                        if (st.hemi == 1 && south) || (st.hemi == 2 && !south) { continue }
                        let t = ((south ? Double.pi - th : th) - Self.MIN_THETA) / angT, tt = max(t, 0)   // 殻の番号（小数。シェーダーの sliceShade と同じ）
                        let i0 = max(0, min(nL - 1, Int(tt.rounded(.down)))), i1 = min(i0 + 1, nL - 1)
                        let lc = south ? lcS : lcN
                        let col = simd_mix(lc[i0], lc[i1], SIMD3(repeating: Float(Self.smooth(0, 1, tt - Double(i0)))))
                        let d = abs(t - Double(max(0, min(nL - 1, Int(t.rounded())))))
                        let p = po * sc
                        hits.append((place(p), p, col, Float(0.3 + 0.7 * max(0, 1 - 2 * d)), Float(pk))); tans.append(.zero); dirs.append(.zero)
                    }
                }
            }
        } else {                                                         // ホップ：輪が刃を貫く点（虹）
            for h in Self.hopfHits(m, ax: ax, c: c, rr: rr, count: count) { hits.append((place(h.p), h.p, h.col, 1, 1)) }
        }
        // 2D ビーズ：粒を 切り口の面にそって寝かせた 厚みのない平たい粒に（横から見ると うすい）
        let n4 = SIMD4<Double>(m.columns.0[ax], m.columns.1[ax], m.columns.2[ax], m.columns.3[ax])
        let flats: [FlatFrame?]? = st.beadFlatNow && tans.count == hits.count ? hits.indices.map { Self.flatFrame(hits[$0].p, tans[$0], n4, place: place) } : nil
        // 通常（宇宙モードでない）：ビーズもホップも つやのある玉。宇宙：ビーズは またたく星（芯・光のにじみ・十字の光）、ホップは ぼんやり光る星（今まで通り）
        drawBeadHits(e, u0, m, hits: hits, rr: rr, count: count, center: center, fade: fade, heat: heat, crisp: st.sliceGapNow == 9 || !st.spaceNow, star: st.sliceGapNow == 9 && st.spaceNow, dirs: st.beadLongNow && dirs.count == hits.count ? dirs : nil, flats: flats)
    }
    /// ビーズ・ホップの点を描く（点の集まりを受け取って）。crisp：くっきりした光る玉（ビーズ）／ぼんやり光る星（ホップ）
    typealias BeadHit = (P: SIMD3<Double>, p: SIMD4<Double>, col: SIMD3<Float>, k: Float, a: Float)
    /// 平たい粒のふちの輪の 1 こま（内がわ 0.74・外がわ 1 倍の 2 枚の三角）
    static func flatRing(_ P: SIMD3<Double>, _ a: SIMD3<Double>, _ b: SIMD3<Double>, _ r: Double, _ c: SIMD4<Float>) -> [HLVert] {
        func v(_ x: SIMD3<Double>) -> HLVert { HLVert(p: SIMD4(SIMD3<Float>(x), 1), n: .zero, c: c) }
        let ai = P + a * (r * 0.74), bi = P + b * (r * 0.74), ao = P + a * r, bo = P + b * r
        return [v(ai), v(ao), v(bo), v(ai), v(bo), v(bi)]
    }
    func drawBeadHits(_ e: MTLRenderCommandEncoder, _ u0: HLUni, _ m: simd_double4x4, hits: [BeadHit], rr: Double, count: Int, center: SIMD3<Double>?, fade: Float, heat: Double, crisp crispIn: Bool, star: Bool = false, dirs: [SIMD3<Double>]? = nil, flats: [FlatFrame?]? = nil) {
        guard !hits.isEmpty else { return }
        let tNow: Double = ProcessInfo.processInfo.systemUptime
        let (eye, Rv, Uv, _) = camBasis()
        let L4 = simd_normalize(SIMD4<Double>(0.45, 0.6, 0.35, 0.55))  // 4D の光の向き（見る向きの 4D で：右上・手前・w の＋の側から）
        let crisp = crispIn                                   // ビーズ：光る玉（ふちなし。リボンと同じ光・にじみ・光沢・遠近）。ホップ：ぼんやり光る星
        let sz = (count > 5000 ? 0.020 : count > 1000 ? 0.016 : 0.012) * Self.SCALE, K = crisp ? 10 : 6   // 光のぼんやりの半径（芯はその 4 割）
        let rim = (0..<K).map { k -> SIMD3<Double> in let a = Double(k) / Double(K) * 2 * .pi; return Rv * cos(a) + Uv * sin(a) }
        let hot = SIMD3<Float>(1, 0.55, 0.16)
        var tri: [HLVert] = []; tri.reserveCapacity(hits.count * K * 6)
        var add: [HLVert] = []                                          // ビーズのつやの点（足し合わせで光らせる）
        // ビーズの遠近：カメラからいちばん近いビーズ 1 … いちばん遠いビーズ 0。手前ほど大きく明るく、奥ほど小さく暗く
        var dmin = Double.infinity, dmax = 0.0
        if crisp { for h in hits { let d = simd_length(h.P - eye); dmin = min(dmin, d); dmax = max(dmax, d) } }
        let csK = (0..<K).map { cos(Double($0) / Double(K) * 2 * .pi) }, snK = (0..<K).map { sin(Double($0) / Double(K) * 2 * .pi) }
        // 2D ビーズ（flats）：粒は 切り口の面にそって寝た 平たい まるい粒（eT・eN は 面の中の 2 本を画面の 3D に写したもの）。向きが決まらない粒（nil）は 画面に向いた丸
        // 細長いビーズ（dirs）：粒の形の楕円（eT 長い向き・eN 短い向き・ea／eb 倍）。輪の向きを画面に写して、その向きに 1.6 倍・横は 0.8 倍。
        //   輪を正面から見て 向きが画面に写らない所は 丸いまま（なめらかに）。どちらもなしは 今までの丸い粒
        let isFlat = flats != nil
        let ellOf: (Int) -> (SIMD3<Double>, SIMD3<Double>, Double, Double) = { hi in
            if let fs = flats { if hi < fs.count, let f = fs[hi] { return (f.eT, f.eN, 1, 1) }; return (Rv, Uv, 1, 1) }
            guard let ds = dirs, hi < ds.count else { return (Rv, Uv, 1, 1) }
            let d = ds[hi], tx = simd_dot(d, Rv), ty = simd_dot(d, Uv), tl = (tx * tx + ty * ty).squareRoot()
            guard tl > 0.15 else { return (Rv, Uv, 1, 1) }
            let g = Self.smooth(0.15, 0.5, tl)
            return ((Rv * tx + Uv * ty) / tl, (Uv * tx - Rv * ty) / tl, 1 + 0.6 * g, 1 - 0.2 * g)
        }
        for (hi, h) in hits.enumerated() {
            let (eT, eN, ea, eb) = ellOf(hi)
            func rim2(_ j: Int) -> SIMD3<Double> { eT * (csK[j] * ea) + eN * (snK[j] * eb) }   // 丸い粒では rim[j] と同じ
            let P = h.P, v = m * h.p
            var k = Float(0.45 + 0.55 * max(0, simd_dot(v / rr, L4))) * fade * h.k
            if let ctr = center, simd_dot(P - ctr, eye - P) < 0 { k *= Float(0.5 + 0.5 * sliceInNow) }  // 球の奥の半分（中から見る時は 全部が空なので暗くしない）
            let col = simd_mix(h.col, hot, SIMD3(repeating: Float(min(1, heat * 1.2))))
            let g0 = SIMD4<Float>(col * k * (crisp ? 1.5 : 1.1), 1), g1 = SIMD4<Float>(0, 0, 0, 1)
            let w0 = SIMD4<Float>(simd_mix(col, SIMD3(repeating: 1), SIMD3(repeating: crisp ? 0.3 : 0.6)) * k, 1)
            func v3(_ p: SIMD3<Double>, _ cl: SIMD4<Float>) -> HLVert { HLVert(p: SIMD4(SIMD3<Float>(p), 1), n: .zero, c: cl) }
            if crisp {                                                    // 明るさは 4D の光と奥の半分だけで（殻の色がそのまま見える）
                let near = dmax - dmin > 1e-9 ? Float((dmax - simd_length(P - eye)) / (dmax - dmin)) : 0.5
                // 2D ビーズ：面を正面から見る粒は明るく、横向きの粒は少し暗く（紙が光を受ける向き）
                var facing: Float = 1
                if isFlat { let nn = simd_cross(eT, eN), nl = simd_length(nn), te = eye - P, tl = simd_length(te); facing = nl > 1e-9 && tl > 1e-9 ? Float(abs(simd_dot(nn, te)) / (nl * tl)) : 0 }
                let rad = Self.beadR * (0.7 + 0.6 * Double(near)), lum = min(1.3, 0.55 + 0.8 * k) * (0.75 + 0.25 * near) * (isFlat ? 0.6 + 0.4 * facing : 1)
                // 光るビーズ（リボンのふちと同じ光）：まん中は色に白をまぜた明るい光、きわは色そのまま。陰で暗くはしない
                // ばっさりの面の上（center なし）は 少しすけて 殻の網目になじむ
                let al = fade * (center == nil ? 0.62 : 1) * h.a
                if star {
                    // 宇宙のビーズ：光る丸い玉。左上が明るく きわは色の玉（丸みが見える）・小さな つやの点・まわりの小さな光のにじみ（足し合わせ）。
                    // 十字の光はなし（トゲに見えるので）。粒ごとに少しずつずれて、にじみと つやが またたく
                    let hs: Double = abs(sin(P.x * 127.1 + P.y * 311.7 + P.z * 74.7) * 43758.5453).truncatingRemainder(dividingBy: 1)
                    let tw = Float(0.72 + 0.28 * sin(tNow * (1.6 + 1.2 * hs) + hs * 6.283))
                    let rb = rad * 0.95
                    let hiS = isFlat ? P : P + (Uv - Rv) * (rb * 0.3)
                    let sTop = SIMD4<Float>(simd_min(simd_mix(col, SIMD3(repeating: 1), SIMD3(repeating: 0.6)) * lum * 1.45, SIMD3(repeating: 1)), al)
                    let sRim = SIMD4<Float>(simd_min(col * lum * 1.0, SIMD3(repeating: 1)), al)
                    for j in 0..<K { tri += [v3(hiS, sTop), v3(P + rim2(j) * rb, sRim), v3(P + rim2((j + 1) % K) * rb, sRim)] }
                    let gz = SIMD4<Float>(0, 0, 0, 1), gw = SIMD4<Float>(col * (0.68 * lum * al * tw), 1)
                    for j in 0..<K { add += [v3(P, gw), v3(P + rim2(j) * (rad * 2.5), gz), v3(P + rim2((j + 1) % K) * (rad * 2.5), gz)] }
                    if isFlat { for j in 0..<K { tri += Self.flatRing(P, rim2(j), rim2((j + 1) % K), rb, sTop) }; continue }   // 平たい粒：つやの点のかわりに 光るふち
                    let spS = SIMD4<Float>(SIMD3(repeating: 0.9 * al * (0.6 + 0.4 * tw) * min(1, k * 1.4)), 1)
                    let spQ = P + (Uv - Rv) * (rb * 0.42)
                    for j in 0..<K { add += [v3(spQ, spS), v3(spQ + rim2(j) * (rb * 0.28), gz), v3(spQ + rim2((j + 1) % K) * (rb * 0.28), gz)] }
                    continue
                }
                let hiP = isFlat ? P : P + (Uv - Rv) * (rad * 0.2)
                let cTop = SIMD4<Float>(simd_min(simd_mix(col, SIMD3(repeating: 1), SIMD3(repeating: 0.45)) * lum * 1.15, SIMD3(repeating: 1)), al)
                let cRim = SIMD4<Float>(simd_min(col * lum * 0.95, SIMD3(repeating: 1)), al)
                for j in 0..<K { tri += [v3(hiP, cTop), v3(P + rim2(j) * rad, cRim), v3(P + rim2((j + 1) % K) * rad, cRim)] }
                // まわりの光のにじみ（足し合わせ。リボンの光る線と同じ仲間に）
                let gw = SIMD4<Float>(col * (0.32 * lum * al), 1), gz = SIMD4<Float>(0, 0, 0, 1)
                for j in 0..<K { add += [v3(P, gw), v3(P + rim2(j) * (rad * 2.3), gz), v3(P + rim2((j + 1) % K) * (rad * 2.3), gz)] }
                if isFlat {                                               // 平たい粒：玉のつやはなし。かわりに 少し明るいふちの輪（コインのように）
                    let ring = SIMD4<Float>(simd_min(simd_mix(col, SIMD3(repeating: 1), SIMD3(repeating: 0.55)) * lum * 1.2, SIMD3(repeating: 1)), al)
                    for j in 0..<K { tri += Self.flatRing(P, rim2(j), rim2((j + 1) % K), rad, ring) }
                    continue
                }
                // 光沢：左上に小さくはっきりした照り返し（またたきはなし。止まった玉のつや）
                let sp = SIMD4<Float>(SIMD3(repeating: 0.8 * al * (0.5 + 0.5 * near) * min(1, k * 1.4)), 1), z0 = SIMD4<Float>(0, 0, 0, 1)
                let spP = P + (Uv - Rv) * (rad * 0.4)
                for j in 0..<K { add += [v3(spP, sp), v3(spP + rim2(j) * (rad * 0.26), z0), v3(spP + rim2((j + 1) % K) * (rad * 0.26), z0)] }
                continue
            }
            for j in 0..<K {                                              // まわりのぼんやりした光と、白っぽい芯
                let a = rim[j], b = rim[(j + 1) % K]
                tri += [v3(P, g0), v3(P + a * sz, g1), v3(P + b * sz, g1)]
                tri += [v3(P, w0), v3(P + a * (sz * 0.38), g1), v3(P + b * (sz * 0.38), g1)]
            }
        }
        guard let buf = tri.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) else { return }
        var u = u0; u.model = matrix_identity_float4x4; u.g.z = 0; u.cut = .zero
        e.setRenderPipelineState(crisp ? alphaPipe : tunAddPipe); e.setDepthStencilState(depthRead)   // ホップは星と同じ足し合わせ、ビーズは重ねるだけ（込んだ所も白く飛ばない）
        e.setVertexBuffer(buf, offset: 0, index: 0)
        e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: tri.count)
        if !add.isEmpty, let ab = add.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) {
            e.setRenderPipelineState(tunAddPipe); e.setVertexBuffer(ab, offset: 0, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: add.count)
        }
    }
}
