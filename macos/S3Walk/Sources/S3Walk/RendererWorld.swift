// 地面と物体のある世界（テスト）：S³ の中に「平らな地面」（大球面＝S³ の中の平面）を置き、その上に玉・塔・木を並べる。
//   さんぽの景色で、動くとどう見えるかを見るための試し（設定の「地面と物体のある世界」）。
//   地面は今いる所の足もと（体の下、目の高さ eye）に置く。S³ ではまっすぐな光の道（大円）がどれも地面と交わるので、
//   上を見ても遠くの地面が見える（地面より上の空間は、内側が地面の球の中にいるのと同じ）。
//   地面は S³ をちょうど半分ずつに分ける。下の半分は「裏の世界」（夕暮れの砂漠・紫の湖・赤い岩と、裏に立つ物体）。
//   地面の穴（光る輪）の上に来ると落ちて、くるっと上下が入れかわって裏の世界に立つ（もう一度穴から落ちると表へ）
import simd

struct S3World {
    var N: V4                                  // 地面の上向き（地面は N に直角な点の集まり）
    var S: V4                                  // 太陽の向き（裏の世界の太陽は、地面で鏡に映した向き。シェーダーで）
    var E: [V4]                                // 地面の上の座標の枠（E[0] が出発の真下）
    var balls: [(c: V4, r: Double)] = []       // 物体：玉の中心と半径（塔・木も玉を積んで作る）
    var cols: [SIMD3<Float>] = []
    var holes: [(c: V4, r: Double)] = []       // 地面の穴：地面の上の中心と半径（角度）
    var side = 1                               // 今いる側：1 表・−1 裏
    var drop: (a0: Double, a1: Double, t: Double)? = nil   // 穴を落ちている途中（高さの角度 a0 → a1、0〜1）
    var lock = false                           // 落ちたあと、穴から出るまでは、もう一度落ちない
    static let eye = 0.04                      // 目の高さ（角度）
    static let maxBalls = 110                  // シェーダーへ送る大きさの上限（4 KB）に収まる数
    /// シェーダーへ：玉ごとに 中心・（色、半径）、続けて穴ごとに 中心・（半径、0、0、0）
    var gpu: [SIMD4<Float>] {
        var o: [SIMD4<Float>] = []
        for (i, b) in balls.enumerated() { o.append(SIMD4<Float>(b.c)); o.append(SIMD4<Float>(cols[i].x, cols[i].y, cols[i].z, Float(b.r))) }
        for h in holes { o.append(SIMD4<Float>(h.c)); o.append(SIMD4<Float>(Float(h.r), 0, 0, 0)) }
        return o
    }
}

extension Renderer {
    /// 今いる所の足もとに地面を置いて、穴をあけ、表と裏に物体を並べる（同じ場所・向きなら、いつも同じ並び）
    func buildWorld() {
        let P = nrm(cam.w.p)
        func gs(_ cands: [V4], _ against: [V4]) -> V4 {
            for c in cands { var v = c; for a in against { v -= a * dot4(v, a) }; if simd_length(v) > 0.2 { return nrm(v) } }
            return V4(1, 0, 0, 0)
        }
        let U = gs([cam.w.u, V4(0, 0, 1, 0), V4(0, 1, 0, 0)], [P])
        let h = S3World.eye, N = U * cos(h) + P * sin(h)
        let Q0 = nrm(P - N * dot4(P, N))                               // 真下の点
        let F = gs([cam.w.f, V4(1, 0, 0, 0), V4(0, 1, 0, 0)], [N, Q0])
        let Rr = gs([cam.w.r, V4(1, 0, 0, 0), V4(0, 1, 0, 0), V4(0, 0, 1, 0), V4(0, 0, 0, 1)], [N, Q0, F])
        let s0: V4 = N * 0.8 + F * 0.45 + Rr * 0.3
        var w = S3World(N: N, S: nrm(s0), E: [Q0, F, Rr])
        var seed: UInt64 = 0x51_77_0d_a1
        func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) }
        /// 地面の上の点（出発の真下から距離 d・向き az）
        func at(_ d: Double, _ az: Double) -> V4 { Q0 * cos(d) + (F * cos(az) + Rr * sin(az)) * sin(d) }
        // 穴：1 つは出発の前 0.3（すぐ見つかるように）、ほかは地面のあちこち
        w.holes.append((at(0.3, 0), 0.07))
        for _ in 0..<5 { w.holes.append((at(0.5 + rnd() * 2.5, rnd() * 2 * .pi), 0.05 + rnd() * 0.04)) }
        func nearHole(_ q: V4) -> Bool { w.holes.contains { acos(max(-1, min(1, dot4(q, $0.c)))) < $0.r + 0.05 } }
        /// 玉を地面に乗せる（side 1 表・−1 裏。裏は地面の下にぶら下がるのではなく、裏の世界の地面に立つ）
        func ball(_ q: V4, _ bottom: Double, _ r: Double, _ col: SIMD3<Float>, _ side: Double = 1) {
            guard w.balls.count < S3World.maxBalls else { return }
            let hc = bottom + r; w.balls.append((q * cos(hc) + N * (side * sin(hc)), r)); w.cols.append(col)
        }
        let palette: [SIMD3<Float>] = [[0.95, 0.35, 0.3], [0.98, 0.75, 0.25], [0.35, 0.6, 0.98], [0.75, 0.45, 0.95], [0.3, 0.85, 0.75], [0.98, 0.55, 0.75], [0.9, 0.9, 0.92]]
        func thing(_ q: V4) {
            guard !nearHole(q) else { return }
            let kind = Int(rnd() * 3), col = palette[Int(rnd() * Double(palette.count)) % palette.count]
            switch kind {
            case 0: ball(q, 0, 0.012 + rnd() * 0.03, col)                                   // 玉
            case 1:                                                                          // 塔：玉を 3 つ積む
                let r1 = 0.018 + rnd() * 0.012
                ball(q, 0, r1, col); ball(q, 2 * r1, r1 * 0.75, col * 0.9); ball(q, 3.5 * r1, r1 * 0.55, col * 0.8)
            default:                                                                         // 木：細い幹と、緑の葉の玉
                let tr: SIMD3<Float> = [0.45, 0.3, 0.18]
                ball(q, 0, 0.006, tr); ball(q, 0.012, 0.006, tr); ball(q, 0.024, 0.006, tr)
                ball(q, 0.03, 0.018 + rnd() * 0.01, [0.2 + Float(rnd()) * 0.15, 0.55 + Float(rnd()) * 0.2, 0.2])
            }
        }
        /// 裏の世界の物体：結晶（小さな玉の束）・きのこ（柄と大きなかさ）・ランタン（明るい玉）
        func underThing(_ q: V4) {
            guard !nearHole(q) else { return }
            let kind = Int(rnd() * 3)
            let glow: [SIMD3<Float>] = [[0.4, 0.95, 1.0], [1.0, 0.45, 0.9], [0.75, 0.55, 1.0], [1.0, 0.7, 0.3]]
            let col = glow[Int(rnd() * 4) % 4]
            switch kind {
            case 0:
                let r = 0.008 + rnd() * 0.006
                ball(q, 0, r, col, -1); ball(q, 2 * r, r * 0.8, col, -1); ball(q, 3.6 * r, r * 0.6, col, -1)
            case 1:
                ball(q, 0, 0.007, [0.92, 0.88, 0.8], -1); ball(q, 0.014, 0.007, [0.92, 0.88, 0.8], -1); ball(q, 0.024, 0.02 + rnd() * 0.012, col * 0.85, -1)
            default: ball(q, 0, 0.01 + rnd() * 0.025, col, -1)
            }
        }
        // 目じるしの大きな玉：遠く（1.2）・90° 先・ちょうど地面の反対側（π。反対側のものは、どの向きにも大きく見える）
        ball(at(1.2, 0.4), 0, 0.12, [0.95, 0.3, 0.28])
        ball(at(.pi / 2, 2.2), 0, 0.14, [0.3, 0.55, 0.98])
        ball(at(.pi, 0), 0, 0.18, [1, 0.8, 0.25])
        for _ in 0..<14 { thing(at(0.1 + rnd() * 0.45, rnd() * 2 * .pi)) }                   // 近くに 14 こ（すぐ見えるように）
        for _ in 0..<12 { thing(at(0.6 + rnd() * 2.4, rnd() * 2 * .pi)) }                    // 遠くにもぱらぱら
        // 裏の世界：最初の穴のまわりと、遠くにも。目じるしの大きな水色の玉
        ball(at(1.0, 3.0), 0, 0.13, [0.35, 0.9, 1.0], -1)
        for _ in 0..<16 { underThing(at(0.05 + rnd() * 0.6, rnd() * 2 * .pi)) }
        for _ in 0..<10 { underThing(at(0.7 + rnd() * 2.3, rnd() * 2 * .pi)) }
        world = w
    }
    /// ぶつかる：今いる側の地面をすりぬけない（目の高さを保つ）・玉の中へ入らない。穴の上では落ちて、反対の側へ（体の上下も入れかえる）
    func worldCollide(_ dt: Double = 1.0 / 60) {
        guard set.world, !drillHold, var w = world else { return }
        var p = cam.w.p, moved = false, flip = false
        let h0 = S3World.eye, hg = dot4(p, w.N), foot = nrm(p - w.N * hg), a = asin(max(-1, min(1, hg)))
        let inHole = w.holes.contains { acos(max(-1, min(1, dot4(foot, $0.c)))) < $0.r * 0.8 }
        if !inHole { w.lock = false }
        if var d = w.drop {                                              // 穴を落ちている：1.2 秒で反対の側の目の高さへ
            d.t = min(1, d.t + dt / 1.2)
            let k = d.t * d.t * (3 - 2 * d.t), aa = d.a0 + (d.a1 - d.a0) * k
            p = foot * cos(aa) + w.N * sin(aa); moved = true
            if d.t >= 1 { w.drop = nil; w.side = -w.side; w.lock = true; flip = true; say?(w.side < 0 ? "穴を抜けて、裏の世界へ" : "穴を抜けて、表の世界へ") } else { w.drop = d }
        } else if set.worldHit {
            if inHole && !w.lock && abs(a) < h0 * 2.5 { w.drop = (a, -Double(w.side) * h0, 0) }
            else {
                let s = Double(w.side), hMin = h0 * 0.75
                if s * a < hMin && s * a > -0.3 { p = foot * cos(hMin) + w.N * (s * sin(hMin)); moved = true }
            }
            for b in w.balls {
                let m = b.r + 0.01, cq = max(-1, min(1, dot4(p, b.c)))
                guard acos(cq) < m else { continue }
                var t = p - b.c * cq; let l = simd_length(t); if l < 1e-9 { continue }
                t /= l; p = b.c * cos(m) + t * sin(m); moved = true
            }
        } else { w.side = hg >= 0 ? 1 : -1 }                             // ぶつからない時は、今いる側をそのまま覚える
        if flip { cam.w.u = -cam.w.u; cam.w.r = -cam.w.r }               // 上下を入れかえる（前はそのまま。鏡写しにはならない）
        if moved || flip { cam.w.p = nrm(p); orthoFrame(&cam.w) }
        world = w
    }
}
