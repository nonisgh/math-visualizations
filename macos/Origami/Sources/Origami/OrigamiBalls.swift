// 玉を詰める（積分ではないお遊び）：小さな 4 次元の玉（超球）を、上（+W）から 1 つずつ落として、超立方体の箱に詰めていく物理シミュレーション。
//   重力は箱の −w（+W→−W、積分と同じ）。玉どうし・壁とぶつかって、はずんで、底から積もる。玉は壁に 1 点でしか接しないので、角やへりにはすきまが残る。
//   詰まり具合 ＝ 玉の体積の合計 ÷ 箱の体積（4D の玉の体積は π²r⁴／2、箱は (2H)⁴）。立方体を積んだ時の 100% とくらべる。
//   左の立方体の窓は 1 つ下の仲間：同じ大きさの 3 次元の玉を、同じように立方体に落とす（3D の玉の体積は 4πr³／3）。
//   「角に 16 個＋真ん中」：半径 H／2 の玉を 16 の角に置くと、真ん中のすきまに入る玉の半径も ちょうど H／2（4 次元だけ：√4 − 1 ＝ 1）
import Foundation
import simd

/// n 次元（3 か 4）の玉の物理：位置・速さ、重力はどの向きでも（gvec。はじめは最後の軸の −）、壁は ±H
final class BallSim {
    let dim: Int
    var p: [SIMD4<Double>] = [], v: [SIMD4<Double>] = [], hue: [Double] = [], rad: [Double] = []   // rad：玉ごとの半径
    var r = 0.18, H = OrigamiState.half, rest = 0.35
    // はね返り（ビリヤード、2026-12-06）：はね返りは 1（へらない）・空気の抵抗なし。壁（胞）に当たった点を hits に残す
    var billiard = false
    var diffuse = false                                               // 乱反射（壁打ち）：壁で でたらめな向きへ
    var hits: [BallHit] = [], roll: [Double] = [], time = 0.0
    var pole: [SIMD4<Double>] = []                                    // 球層レインボーの極：進む向きへ なめらかに回る（はね返ると柄が変わる）
    static let hitMax = 1500
    var hitCap = BallSim.hitMax                                       // 残す点の数（壁の点だけの時は多く）
    var bumps: [BallBump] = [], bumpCount = 0                         // 玉どうしがぶつかった所（はね返り）と回数
    static let bumpMax = 400
    var gvec = SIMD4<Double>(0, 0, 0, -6)                             // 重力（箱の向き。3 次元の時は x・y・z だけ）
    var g: Double { get { simd_length(gvec) } set { let l = simd_length(gvec); gvec = l > 1e-9 ? gvec * (newValue / l) : SIMD4(0, 0, 0, -newValue) } }
    /// 上（重力の逆）：口のある向き。重力が 0 の時は最後の軸の ＋
    var upAxis: (Int, Double) {
        let l = simd_length(gvec); if l < 1e-6 { return (dim - 1, 1) }
        var best = dim - 1, bv = 0.0
        for a in 0..<dim where abs(gvec[a]) > bv { bv = abs(gvec[a]); best = a }
        return (best, gvec[best] < 0 ? 1 : -1)
    }
    init(dim: Int) { self.dim = dim }
    func clear() { p = []; v = []; hue = []; rad = []; hits = []; roll = []; pole = []; bumps = []; bumpCount = 0; cheatRoute = []; cheatK = 0; cheatN = 0; cheatHit = 0; cheatDone = false }
    // チート反射（2026-12-08、ユーザー「角から順番に埋まっていくチート反射モード」）：本当のはね返りではなく、決めた順の的へ まっすぐ飛んでいく。
    //   的は壁の上の格子の点（箱の真ん中からの割合、どれかの軸が ±1）。角（全部の軸が ±1）→ へり → 面 → 胞の真ん中、と外から順に。
    //   同じ壁の上の的が続くと壁にそって すべってしまうので、なるべく壁を共有しない的を（いちばん近いものを）選び、どうしても無い時は中で向きを変える（ずる）
    var cheatRoute: [(f: SIMD4<Double>, hit: Bool)] = [], cheatK = 0, cheatN = 0, cheatHit = 0, cheatDone = false
    var cheatSpeed = 2.2
    func cheatBuild(levels n: Int) {
        let L = (0..<n).map { -1 + 2 * Double($0) / Double(n - 1) }
        var pts: [SIMD4<Double>] = []
        func rec(_ a: Int, _ q: SIMD4<Double>) {
            if a == dim { if (0..<dim).contains(where: { abs(q[$0]) > 0.999 }) { pts.append(q) }; return }
            for x in L { var q2 = q; q2[a] = x; rec(a + 1, q2) }
        }
        rec(0, SIMD4(0, 0, 0, 0))
        // 並べる順：|座標| を大きい順に並べた列を、大きいほうから（(1,1,1,1) 角 → (1,1,1,½) へり → … → (1,0,0,0) 胞の真ん中）
        func key(_ q: SIMD4<Double>) -> [Double] { (0..<dim).map { (abs(q[$0]) * 1000).rounded() / 1000 }.sorted(by: >) }
        var groups: [[Double]: [SIMD4<Double>]] = [:]
        for q in pts { groups[key(q), default: []].append(q) }
        let keys = groups.keys.sorted { a, b in for (x, y) in zip(a, b) where x != y { return x > y }; return false }
        func walls(_ q: SIMD4<Double>) -> Set<Int> { Set((0..<dim).compactMap { abs(q[$0]) > 0.999 ? $0 * 2 + (q[$0] > 0 ? 1 : 0) : nil }) }
        var route: [(f: SIMD4<Double>, hit: Bool)] = [], cur: SIMD4<Double>? = nil
        for k in keys {
            var rest = groups[k] ?? []
            while !rest.isEmpty {
                var best = -1, bd = Double.infinity, via = false               // いちばん近い的へ（となりの壁へ短く跳んで、順に埋まっていくように）
                if let c = cur {
                    let cw = walls(c)
                    for (j, q) in rest.enumerated() where cw.isDisjoint(with: walls(q)) { let d = simd_length(q - c); if d < bd { bd = d; best = j } }
                    if best < 0 { via = true; for (j, q) in rest.enumerated() { let d = simd_length(q - c); if d < bd { bd = d; best = j } } }
                } else { best = 0 }
                let q = rest.remove(at: best)
                if via, let c = cur { route.append(((c + q) * 0.25, false)) }      // 中で向きを変える（ずる）
                route.append((q, true)); cur = q
            }
        }
        route.append((SIMD4(0, 0, 0, 0), false))                                // 埋め終わったら真ん中で休む
        cheatRoute = route; cheatK = 0; cheatN = pts.count; cheatHit = 0; cheatDone = false
    }
    /// チート反射の 1 小ステップ（0 番の玉だけ）。動かしたら true
    func cheatStep(_ i: Int, _ dt: Double) -> Bool {
        guard i == 0, !cheatRoute.isEmpty, i < rad.count else { return false }
        let lim = H - rad[i], sp = max(0.1, cheatSpeed)
        var left = sp * dt
        while left > 0 && cheatK < cheatRoute.count {
            let st = cheatRoute[cheatK], tg = st.f * lim, d = tg - p[i], l = simd_length(d)
            if l > left { p[i] += d / l * left; v[i] = d / l * sp; left = 0; break }
            p[i] = tg; left -= l
            if st.hit {
                for a in 0..<dim where abs(st.f[a]) > 0.999 {
                    let sg: Double = st.f[a] > 0 ? 1 : -1
                    var c = p[i]; c[a] = sg * H
                    hits.append(BallHit(p: c, ax: a, sg: sg, ball: i, t: time, cen: p[i]))
                }
                if hits.count > hitCap { hits.removeFirst(hits.count - hitCap) }
                cheatHit += 1
            }
            cheatK += 1
        }
        if cheatK >= cheatRoute.count { cheatRoute = []; cheatDone = true; v[i] = .zero }
        roll[i] += simd_length(v[i]) * dt / max(rad[i], 1e-6)
        if simd_length(v[i]) > 1e-6 {
            var tg = simd_normalize(v[i]); if simd_dot(tg, pole[i]) < 0 { tg = -tg }
            pole[i] = simd_normalize(pole[i] + (tg - pole[i]) * min(1, 5 * dt) + SIMD4(0, 0, 0, 1e-9)) }
        return true
    }
    /// 口（+ の端）で、玉が入るすきまを探す（何か所か試して、ほかの玉と重ならない所。無ければ nil）
    func findSpawn(_ seed: Int) -> SIMD4<Double>? {
        for t in 0..<40 {
            func rnd(_ k: Int) -> Double { let x = sin(Double(seed * 131 + t * 17 + k) * 12.9898) * 43758.5453; return x - floor(x) }
            var q = SIMD4<Double>(0, 0, 0, 0)
            let (ua, us) = upAxis
            for a in 0..<dim { q[a] = (rnd(a) * 2 - 1) * (H - r) }
            q[ua] = us * (H - r)                                               // 上（重力の逆）の口から
            if p.indices.allSatisfy({ simd_length(p[$0] - q) >= (rad[$0] + r) * 0.98 }) { return q }
        }
        return nil
    }
    /// 上から 1 つ落とす（口の すきまに）。入らなければ false
    @discardableResult func drop(_ seed: Int) -> Bool {
        guard let q = findSpawn(seed) else { return false }
        // 入れる時に、口から中へそっと押し出す（無重力でも口にとどまらず、次の玉が入れるように）
        var v0 = SIMD4<Double>(0, 0, 0, 0); let (ua, us) = upAxis; v0[ua] = -us * 1.2
        p.append(q); v.append(v0); hue.append((Double(seed) * 0.13).truncatingRemainder(dividingBy: 1)); rad.append(r)
        return true
    }
    /// 1 コマ分すすめる（小ステップに分けて）
    func step(_ dt0: Double) {
        let nSub = billiard ? 10 : 6, dt = min(0.05, dt0) / Double(nSub)
        let rs = billiard ? 1.0 : rest
        if roll.count != p.count { roll = Array(repeating: 0, count: p.count) }
        if pole.count != p.count { pole = v.map { simd_length($0) > 1e-9 ? simd_normalize($0) : SIMD4(0, 0, 0, 1) } }
        for _ in 0..<nSub {
            time += dt
            for i in p.indices {
                if billiard && cheatStep(i, dt) { continue }                   // チート反射の玉
                v[i] += gvec * dt
                if !billiard { v[i] *= exp(-0.25 * dt) }
                p[i] += v[i] * dt
                roll[i] += simd_length(v[i]) * dt / max(rad[i], 1e-6)       // 転がって見えるように、進んだ分だけ回す
                if simd_length(v[i]) > 1e-6 {
                    // 極は向きでなく軸：+v と −v は同じ帯の軸なので、近いほうへ寄せる（壁打ちで向きが反対になるたびに、極が途中の x などを通って柄がくずれないように）
                    var tg = simd_normalize(v[i]); if simd_dot(tg, pole[i]) < 0 { tg = -tg }
                    pole[i] = simd_normalize(pole[i] + (tg - pole[i]) * min(1, 5 * dt) + SIMD4(0, 0, 0, 1e-9)) }
                let lim = H - rad[i]
                for a in 0..<dim {
                    for sg in [-1.0, 1.0] where p[i][a] * sg > lim {
                        p[i][a] = sg * lim
                        if v[i][a] * sg > 0 {
                            // はね返り：壁に当たった点（玉は胞に 1 点でふれる＝真ん中から壁へまっすぐ下ろした所）。弱い当たり（転がっているだけ）は数えない
                            if billiard && abs(v[i][a]) > 0.15 {
                                var c = p[i]; c[a] = sg * H
                                hits.append(BallHit(p: c, ax: a, sg: sg, ball: i, t: time, cen: p[i]))
                                if hits.count > hitCap { hits.removeFirst(hits.count - hitCap) }
                            }
                            v[i][a] = -v[i][a] * rs
                            if billiard && diffuse {
                                // 乱反射：中へ向かう向き n に、でたらめな単位ベクトルを足した向き（ななめすれすれには なりにくい）。速さはそのまま
                                var n = SIMD4<Double>(0, 0, 0, 0); n[a] = -sg
                                var u = SIMD4<Double>(0, 0, 0, 0)
                                repeat { for b in 0..<dim { u[b] = Double.random(in: -1...1) } } while simd_length(u) > 1 || simd_length(u) < 0.05
                                let d = simd_normalize(n + simd_normalize(u) * 0.95)
                                v[i] = d * simd_length(v[i])
                            }
                        }
                    }
                }
            }
            // 玉どうし：重なりを半分ずつ押しもどし、ぶつかる向きの速さを はね返す
            let n = p.count
            if n > 1 {
                for i in 0..<(n - 1) { for j in (i + 1)..<n {
                    let d = p[j] - p[i], l2 = simd_length_squared(d), rr = rad[i] + rad[j]
                    if l2 >= rr * rr || l2 < 1e-12 { continue }
                    let l = l2.squareRoot(), nv = d / l, ov = rr - l
                    p[i] -= nv * (ov * 0.5); p[j] += nv * (ov * 0.5)
                    let vn = simd_dot(v[j] - v[i], nv)
                    if vn < 0 {
                        let jI = -(1 + rs) * vn * 0.5; v[i] -= nv * jI; v[j] += nv * jI
                        // はね返り：本当にぶつかった所（ふれあう 1 点）を残す。4D では画面で重なって見えても w がずれていればぶつからない
                        if billiard && vn < -0.15 {
                            bumps.append(BallBump(p: p[i] + nv * rad[i], a: i, b: j, t: time)); bumpCount += 1
                            if bumps.count > Self.bumpMax { bumps.removeFirst(bumps.count - Self.bumpMax) }
                        }
                    }
                } }
            }
        }
    }
    /// まだ入るか：いちばん上の玉が口（+ の端）から玉 2 つ分より下で、詰まり具合が その次元のふつうの詰まり方（ばらばらに詰めた時：3D 約 64%・4D 約 46%）より少し手前
    /// いっぱい：詰まり具合がその次元の限界の手前、または玉が落ち着いていて、口に玉が入るすきまがもう無い
    func isFull(_ seed: Int) -> Bool {
        if fill >= (dim == 4 ? 0.42 : 0.58) { return true }
        let calm = v.allSatisfy { simd_length($0) < 0.2 }
        return calm && !p.isEmpty && findSpawn(seed) == nil
    }
    /// 詰まり具合（玉の体積の合計 ÷ 箱の体積）
    var fill: Double {
        let vb = pow(2 * H, Double(dim))
        return rad.reduce(0.0) { $0 + (dim == 4 ? Double.pi * Double.pi / 2 * pow($1, 4) : 4 * Double.pi / 3 * pow($1, 3)) } / vb
    }
    /// 角に 2^dim 個 ＋ 真ん中（半径 H／2）
    func cornersAndCenter() {
        clear(); r = H / 2
        for b in 0..<(1 << dim) {
            var q = SIMD4<Double>(0, 0, 0, 0)
            for a in 0..<dim { q[a] = (b >> a) & 1 == 1 ? H / 2 : -H / 2 }
            p.append(q); v.append(.zero); hue.append(0.55); rad.append(r)
        }
        // 真ん中：4 次元ならちょうど半径 H／2（角の玉と同じ）、3 次元なら (√3 − 1)·H／2 ≈ 0.37H しか入らない
        p.append(.zero); v.append(.zero); hue.append(0.08); rad.append(centerR)
    }
    /// はね返り：箱の中の空いている所に玉を 1 つ置いて、でたらめな向きに打ち出す（速さ speed）
    @discardableResult func launch(_ seed: Int, speed: Double) -> Bool {
        func rnd(_ k: Int) -> Double { let x = sin(Double(seed * 977 + k * 31) * 12.9898) * 43758.5453; return x - floor(x) }
        let lim = H - r
        guard lim > 1e-6 else { return false }
        var q = SIMD4<Double>(0, 0, 0, 0), found = false
        for t in 0..<60 {
            q = .zero
            for a in 0..<dim { q[a] = (rnd(t * 8 + a) * 2 - 1) * lim * 0.9 }
            if p.indices.allSatisfy({ simd_length(p[$0] - q) >= (rad[$0] + r) * 1.02 }) { found = true; break }
        }
        guard found else { return false }
        var d = SIMD4<Double>(0, 0, 0, 0)
        for a in 0..<dim { d[a] = rnd(100 + a) * 2 - 1 }
        let l = simd_length(d); d = l > 1e-6 ? d / l : SIMD4(1, 0, 0, 0)
        p.append(q); v.append(d * speed); hue.append((Double(seed) * 0.618034).truncatingRemainder(dividingBy: 1)); rad.append(r); roll.append(0)
        if pole.count == p.count - 1 { pole.append(d) }
        return true
    }
    /// 決めた所から、決めた速さで打つ（壁打ち）
    func put(_ q: SIMD4<Double>, _ vel: SIMD4<Double>, hue h: Double) {
        p.append(q); v.append(vel); hue.append(h); rad.append(r); roll.append(0)
        if pole.count == p.count - 1 { let l = simd_length(vel); pole.append(l > 1e-9 ? vel / l : SIMD4(0, 0, 0, 1)) }
    }
    /// 真ん中に入る玉の半径（角の玉が半径 H／2 の時）
    var centerR: Double { (Double(dim).squareRoot() - 1) * H / 2 }
}

/// はね返った所：壁（胞）の上の点・どの軸の壁か（±）・どの玉か・時刻
struct BallBump { var p: SIMD4<Double>; var a: Int; var b: Int; var t: Double }   // 玉どうしがぶつかった所
struct BallHit { var p: SIMD4<Double>; var ax: Int; var sg: Double; var ball: Int; var t: Double; var cen: SIMD4<Double> }   // cen：はね返った時の玉の真ん中（道の線の折れ目）

/// 1 つ下の次元の玉（2026-12-09、ユーザー「3 次元の球で作ってみて。アナロジーは 2 次元の円盤（コイン）」）：
///   4D の箱に 3 次元の玉（4 本目の向き＝法線 n の向きに厚み 0 のペラペラ）、左の 3D の箱に 2 次元の円板。
///   真ん中 c・速さ v・法線 n・法線の回る速さ t（n に垂直）。玉の中での回転（自転）は形が変わらないので持たない。
///   壁に当たるのは、その壁の向き d をペラペラの面に写した向き u の端（c ＋ R u）。面が壁と平行（寝ている）なら全体で接する（腕 0）。
///   ぶつかると、真ん中の速さと、倒れる回転（n と u の面の回転）に分けて はね返す（力積）。厚み 0 なので立っていられず、倒れて床に寝る
struct Coin {
    var c = SIMD4<Double>(0, 0, 0, 0), v = SIMD4<Double>(0, 0, 0, 0), n = SIMD4<Double>(0, 0, 0, 1), t = SIMD4<Double>(0, 0, 0, 0)
    var R = 0.45, hue = 0.12
    var touch: [Double] = Array(repeating: 0, count: 8)              // 壁ごとの「今さわっている」強さ（光る点。0〜1）
    var wall = -1                                                     // 寝ている壁（軸 × 2 ＋（＋なら 1））。寝ていなければ −1
    var layer = 0                                                     // 重なりの段（0 が いちばん下）
}
/// たくさん入れる（2026-12-10、ユーザー「3 次元の玉もどんどん入れてみたい」）：
///   寝た玉どうし（同じ壁・同じ段）は、その壁の 3 次元（3D の窓は 2 次元）の中で ふつうの玉のように ぶつかって広がる（その中に重力は無い）。
///   重なった所に寝た玉は 1 つ上の段になり、下の段とは ぶつからずに すべる（厚み 0 なので、何段 重ねても高さは 0。4 次元の箱は いつまでも うまらない）。
///   下の段から はずれたら、ぶつからない いちばん下の段へ もどる。宙を飛んでいる玉どうしは ぶつからない（かんたんな版）
final class CoinSim {
    let dim: Int
    var coins: [Coin] = []
    var H = OrigamiState.half, time = 0.0
    static let maxCoins = 80
    init(dim: Int) { self.dim = dim }
    var on: Bool { !coins.isEmpty }
    // 確かめ用：1 つ目の玉
    var c: SIMD4<Double> { coins.first?.c ?? .zero }
    var n: SIMD4<Double> { coins.first?.n ?? .zero }
    var v: SIMD4<Double> { coins.first?.v ?? .zero }
    var t: SIMD4<Double> { coins.first?.t ?? .zero }
    /// 倒れる回転の重さ（m R² に対する割合）：3 次元の玉は 1/5、円板（直径のまわり）は 1/4
    var icoef: Double { dim == 4 ? 0.2 : 0.25 }
    func clear() { coins = [] }
    /// ペラペラの面の中の、たがいに垂直な向き（dim − 1 本）
    func inPlane(_ n: SIMD4<Double>) -> [SIMD4<Double>] {
        var out: [SIMD4<Double>] = []
        for a in 0..<dim {
            var e = SIMD4<Double>(0, 0, 0, 0); e[a] = 1
            e -= n * simd_dot(e, n)
            for b in out { e -= b * simd_dot(e, b) }
            let l = simd_length(e)
            if l > 0.2 { out.append(e / l) }
            if out.count == dim - 1 { break }
        }
        return out
    }
    /// 上（重力の逆）のほうから、ななめに傾けて、くるくる回しながら落とす（横の場所は でたらめ）
    @discardableResult func drop(_ seed: Int, g: SIMD4<Double>, size: Double) -> Bool {
        guard coins.count < Self.maxCoins else { return false }
        func rnd(_ k: Int) -> Double { let x = sin(Double(seed * 613 + k * 47) * 12.9898) * 43758.5453; return x - floor(x) }
        var cn = Coin()
        cn.R = size * H
        let gl = simd_length(g)
        var up = SIMD4<Double>(0, 0, 0, 0); up[dim - 1] = 1
        if gl > 1e-6 { up = -g / gl }
        var nn = SIMD4<Double>(0, 0, 0, 0)
        for a in 0..<dim { nn[a] = rnd(a) * 2 - 1 }
        nn += up * 0.25                                               // 少しだけ寝かせぎみ（でも立ちぎみ）
        cn.n = simd_normalize(nn)
        var tt = SIMD4<Double>(0, 0, 0, 0)
        for a in 0..<dim { tt[a] = rnd(a + 10) * 2 - 1 }
        tt -= cn.n * simd_dot(tt, cn.n)
        cn.t = simd_length(tt) > 1e-6 ? simd_normalize(tt) * (1.2 + 1.5 * rnd(20)) : .zero
        // 真ん中：上のほう＋横は でたらめ。どの壁にもはみ出さない所まで真ん中へ寄せる
        var side = SIMD4<Double>(0, 0, 0, 0)
        for a in 0..<dim { side[a] = (rnd(a + 40) * 2 - 1) * H * 0.6 }
        side -= up * simd_dot(side, up)
        var cc = up * (H * 0.9) + side
        for _ in 0..<60 {
            var ok = true
            for a in 0..<dim { let pl = (1 - cn.n[a] * cn.n[a]).squareRoot(); if abs(cc[a]) + cn.R * pl > H * 0.97 { ok = false } }
            if ok { break }
            cc *= 0.94
        }
        cn.c = cc; cn.hue = rnd(30)
        coins.append(cn)
        return true
    }
    /// 寝ているか：壁 a・向き sg に法線がそろって、その壁にくっついている
    func lyingWall(_ k: Coin) -> Int {
        for a in 0..<dim where abs(k.n[a]) > 0.995 {
            let sg: Double = k.c[a] > 0 ? 1 : -1
            if abs(sg * k.c[a] - H) < 0.004 * H { return a * 2 + (sg > 0 ? 1 : 0) }
        }
        return -1
    }
    /// 同じ壁に寝た 2 つの玉の、壁の中での真ん中のずれ（壁の軸を除く）
    func flatGap(_ i: Int, _ j: Int, _ w: Int) -> SIMD4<Double> { var d = coins[j].c - coins[i].c; d[w / 2] = 0; return d }
    func step(_ dt0: Double, g: SIMD4<Double>) {
        guard on else { return }
        let nSub = 8, dt = min(0.05, dt0) / Double(nSub)
        var touchNow = [[Double]](repeating: Array(repeating: 0, count: 8), count: coins.count)
        for _ in 0..<nSub {
            time += dt
            for i in coins.indices { stepOne(&coins[i], dt, g: g, touch: &touchNow[i]) }
            flatCollide()
        }
        for i in coins.indices { for w in 0..<8 { coins[i].touch[w] = touchNow[i][w] > 0 ? 1 : max(0, coins[i].touch[w] - dt0 * 3) } }
        updateLayers()
    }
    /// 1 つの玉：重力・回転・壁
    func stepOne(_ k: inout Coin, _ dt: Double, g: SIMD4<Double>, touch: inout [Double]) {
        let mu = 0.45, R = k.R
        k.v += g * dt
        k.c += k.v * dt
        // 法線を回す（球面の上を t の向きへ、大円にそって）
        let w = simd_length(k.t)
        if w > 1e-9 {
            let th = w * dt, th1 = k.t / w
            let n2 = k.n * cos(th) + th1 * sin(th)
            k.t = (th1 * cos(th) - k.n * sin(th)) * w
            k.n = n2
        }
        k.n = simd_normalize(k.n); k.t -= k.n * simd_dot(k.t, k.n)
        k.v *= exp(-0.05 * dt); k.t *= exp(-0.15 * dt)                 // 空気の抵抗（ほんの少し）
        for a in 0..<dim {
            for s in [-1.0, 1.0] {
                var d = SIMD4<Double>(0, 0, 0, 0); d[a] = s
                let pr = d - k.n * simd_dot(d, k.n), pl = simd_length(pr)
                let r = pl > 1e-6 ? pr / pl * R : SIMD4<Double>(0, 0, 0, 0)    // 当たる所（真ん中から）。寝ている時は 0
                let pen = s * k.c[a] + R * pl - H
                guard pen > -1e-9 else { continue }
                touch[a * 2 + (s > 0 ? 1 : 0)] = 1
                let N = -d                                              // 壁から中へ
                k.c += N * max(0, pen)
                let IR2 = icoef * R * R
                let vc = k.v - k.n * simd_dot(k.t, r), vN = simd_dot(N, vc)
                if vN < 0 {
                    let nN = simd_dot(N, k.n), K = 1 + nN * nN * simd_length_squared(r) / IR2
                    let e = vN < -0.6 ? 0.3 : 0.0                       // ゆっくり当たった時は はね返らない（床でカタカタし続けないように）
                    let J = -(1 + e) * vN / K
                    k.v += N * J; k.t -= r * (J * nN / IR2)
                    // まさつ：当たった所の すべる速さを へらす（倒れながら すべっていかないように）
                    let vc2 = k.v - k.n * simd_dot(k.t, r), vt = vc2 - N * simd_dot(N, vc2), vtl = simd_length(vt)
                    if vtl > 1e-6 {
                        let T = vt / vtl, nT = simd_dot(T, k.n), KT = 1 + nT * nT * simd_length_squared(r) / IR2
                        let jt = min(vtl / KT, mu * J)
                        k.v -= T * jt; k.t += r * (jt * nT / IR2)
                    }
                }
                k.t *= exp(-2.5 * dt)                                   // 床の上ではゆれが おさまっていく
                k.t -= k.n * simd_dot(k.t, k.n)
            }
        }
    }
    /// 同じ壁・同じ段に寝た玉どうし：壁の中で ふつうの玉のように押し合って はね返る（はね返り 0.6）
    func flatCollide() {
        let m = coins.count
        guard m > 1 else { return }
        for i in 0..<(m - 1) {
            let wi = coins[i].wall
            guard wi >= 0 else { continue }
            for j in (i + 1)..<m where coins[j].wall == wi && coins[j].layer == coins[i].layer {
                let d = flatGap(i, j, wi), l = simd_length(d), rr = coins[i].R + coins[j].R
                guard l < rr, l > 1e-9 else { continue }
                let u = d / l, push = (rr - l) * 0.5
                coins[i].c -= u * push; coins[j].c += u * push
                let vr = simd_dot(coins[j].v - coins[i].v, u)
                if vr < 0 { let J = -(1 + 0.6) * vr * 0.5; coins[i].v -= u * J; coins[j].v += u * J }
            }
        }
    }
    /// 寝た玉の段：寝た瞬間に、重なる玉があれば その上の段へ。下の段から はずれたら、ぶつからない いちばん下の段へ
    func updateLayers() {
        for i in coins.indices {
            let w = lyingWall(coins[i])
            if w < 0 { coins[i].wall = -1; coins[i].layer = 0; continue }
            func overlaps(_ L: Int) -> Bool {
                coins.indices.contains { j in j != i && coins[j].wall == w && coins[j].layer == L && simd_length(flatGap(i, j, w)) < coins[i].R + coins[j].R - 1e-4 }
            }
            if coins[i].wall != w {                                       // いま寝た：重なっている段のいちばん上の 1 つ上へ
                coins[i].wall = w
                var L = 0
                while overlaps(L) { L += 1 }
                coins[i].layer = L
            } else if coins[i].layer > 0 {
                // 下へ もどれるか：その段で だれとも重ならない いちばん下の段
                for L in 0..<coins[i].layer where !overlaps(L) { coins[i].layer = L; break }
            }
        }
    }
}

extension OrigamiState {
    /// 玉を詰める：1 コマ分（どんどん入れる時は間をあけて 1 つずつ）
    /// 玉の重力：向き（0 画面の奥・1 画面の下・2 箱の −w）と強さ。目標の向きへ なめらかに回す（1 秒に 2.5 ラジアン）
    func ballsGravity(_ dt: Double) {
        func turn(_ cur: SIMD4<Double>, _ tgt: SIMD4<Double>) -> SIMD4<Double> {
            let cl = simd_length(cur), tl = simd_length(tgt); if cl < 1e-9 || tl < 1e-9 { return tgt / max(tl, 1e-9) }
            let a = cur / cl, b = tgt / tl, cs = max(-1, min(1, simd_dot(a, b))), ang = acos(cs), st = 2.5 * dt
            if ang <= st { return b }
            var pp = b - a * cs
            if simd_length(pp) < 1e-6 { for e in [SIMD4<Double>(1, 0, 0, 0), SIMD4<Double>(0, 1, 0, 0), SIMD4<Double>(0, 0, 1, 0)] { let q = e - a * simd_dot(e, a); if simd_length(q) > 0.3 { pp = q; break } } }
            pp /= simd_length(pp)
            return a * cos(st) + pp * sin(st)
        }
        // 4D：箱の −w、または景色の −w（奥）・−y（下）を箱の向きへ
        let t4 = ballGravMode == 2 ? SIMD4<Double>(0, 0, 0, -1) : simd_transpose(m4) * (ballGravMode == 0 ? SIMD4<Double>(0, 0, 0, -1) : SIMD4<Double>(0, -1, 0, 0))
        // 3D（左）：箱の −z、または景色の −z（奥）・−y（下）を、左の写し方の逆で箱の向きへ
        var t3 = SIMD4<Double>(0, 0, -1, 0)
        if ballGravMode != 2 {
            let o = place3([0, 0, 0]).0, cols = (0..<3).map { a -> SIMD3<Double> in var e = [0.0, 0, 0]; e[a] = 0.1; return (place3(e).0 - o) / 0.1 }
            let J = simd_double3x3(cols[0], cols[1], cols[2]), want: SIMD3<Double> = ballGravMode == 0 ? SIMD3(0, 0, -1) : SIMD3(0, -1, 0)
            if abs(J.determinant) > 1e-9 { let d = J.inverse * want; t3 = SIMD4(d.x, d.y, d.z, 0) }
        }
        let g4 = turn(balls4.gvec, t4), g3 = turn(balls3.gvec, t3)
        balls4.gvec = g4 * ballG; balls3.gvec = SIMD4(g3.x, g3.y, g3.z, 0) * ballG
    }
    func ballsTick(_ dt: Double) {
        // 遊び方を切りかえたら、箱を空に
        if ballPlay != ballPlayLast { ballPlayLast = ballPlay; ballsClear() }
        if ballPlay == 1 {                                                  // はね返り（ビリヤード）
            balls4.billiard = true; balls3.billiard = true
            balls4.diffuse = bilWall && bilDiffuse; balls3.diffuse = balls4.diffuse
            if bilGrav && !bilWall { ballsGravity(dt) } else { balls4.gvec = .zero; balls3.gvec = .zero }
            let r = bilR * Self.half
            balls4.r = r; balls3.r = r
            for sim in [balls4, balls3] { for i in sim.rad.indices { sim.rad[i] = r } }   // つまみで大きさを変えたら、入っている玉も
            for sim in [balls4, balls3] { sim.cheatSpeed = bilSpeed }
            let cap = bilWall && (bilWallDots || bilCourse == 6) ? 6000 : BallSim.hitMax          // 録画（記録）は点が増えるたびに配列ごと残すので、多すぎないように
            for sim in [balls4, balls3] { sim.hitCap = cap; if sim.hits.count > cap { sim.hits.removeFirst(sim.hits.count - cap) } }
            balls4.step(dt); balls3.step(dt)
            ballsRev &+= 1
            return
        }
        balls4.billiard = false; balls3.billiard = false
        ballsGravity(dt)
        balls4.r = ballR * Self.half; balls3.r = balls4.r
        if ballsAuto {
            ballsDropT += dt
            // まだ入る箱にだけ入れる。口の近くに玉がいる間は待つ。両方いっぱいになったら終わり
            if ballsDropT >= 0.25 {
                ballsDropT = 0
                // 口に すきまが 1 秒（4 回）続けて見つからなければ、もう入らない＝終わり（玉が小さくゆれ続けていても止まる）
                let room = balls4.findSpawn(ballsSeed + 1) != nil || balls3.findSpawn(ballsSeed + 1) != nil
                ballsNoRoom = room ? 0 : ballsNoRoom + 1
                if (balls4.isFull(ballsSeed) && balls3.isFull(ballsSeed)) || ballsNoRoom >= 4 { ballsAuto = false; ballsNoRoom = 0 } else if room { ballsDropOne() }
            }
        }
        balls4.step(dt); balls3.step(dt)
        if coinAuto {                                                    // どんどん落とす：0.5 秒ごとに 1 つ（いっぱいになったら止まる）
            coinDropT += dt
            if coinDropT >= 0.5 { coinDropT = 0; if coin4.coins.count >= CoinSim.maxCoins { coinAuto = false } else { coinDrop() } }
        }
        coin4.step(dt, g: balls4.gvec); coin3.step(dt, g: balls3.gvec)
        ballsRev &+= 1
    }
    /// 1 つ入れる：右（4D）と左（3D）それぞれ、まだ入る時だけ（同じ大きさの玉なら 4 次元の箱のほうがずっとたくさん入るので、別々に）
    func ballsDropOne() { coin4.clear(); coin3.clear(); coinAuto = false; ballsSeed += 1; if !balls4.isFull(ballsSeed) { balls4.drop(ballsSeed) }; if !balls3.isFull(ballsSeed) { balls3.drop(ballsSeed) } }
    func ballsClear() { balls4.clear(); balls3.clear(); ballsAuto = false; coin4.clear(); coin3.clear(); coinAuto = false }
    /// 1 つ下の次元の玉を落とす（入っている玉は空に）
    func coinDrop() {
        if !balls4.p.isEmpty || !balls3.p.isEmpty { balls4.clear(); balls3.clear() }
        ballsAuto = false; ballsSeed += 1
        coin4.drop(ballsSeed, g: balls4.gvec, size: coinR); coin3.drop(ballsSeed, g: balls3.gvec, size: coinR)
    }
    /// はね返り：玉を 1 つ打ち出す（4D と左の 3D に同じように。8 個まで）
    func bilLaunch() {
        ballsSeed += 1
        balls4.r = bilR * Self.half; balls3.r = balls4.r
        if balls4.p.count < 8 { balls4.launch(ballsSeed, speed: bilSpeed) }
        if balls3.p.count < 8 { balls3.launch(ballsSeed, speed: bilSpeed) }
        ballsRev &+= 1
    }
    func bilClearMarks() { for s in [balls4, balls3] { s.hits = []; s.bumps = []; s.bumpCount = 0 }; ballsRev &+= 1 }
    /// 壁打ち：箱を空にして、玉を 1 つ。壁の軸の真ん中・かたむける向きの端の近くから、入射角 θ で打つ（1 往復で壁と壁の距離 × tanθ ずつずれる）。
    ///   左の 3 次元の箱では、w の壁は z の壁に（いちばん上の次元どうし）
    func bilWallStart() {
        ballsClear(); bilCourse = -1
        let r = bilR * Self.half, th = bilAngle * Double.pi / 180
        for sim in [balls4, balls3] {
            sim.r = r
            let ax = min(bilWallAx, sim.dim - 1)
            var tl = bilTiltAx
            if tl == ax || tl >= sim.dim { tl = (0..<sim.dim).first { $0 != ax } ?? 0 }
            let lim = sim.H - r
            var q = SIMD4<Double>(0, 0, 0, 0); q[tl] = -lim * 0.92
            var d = SIMD4<Double>(0, 0, 0, 0); d[ax] = cos(th); d[tl] = sin(th)
            if let u0 = bilRandDir {                                        // 乱数：壁の中の向き（3D の窓は、その窓にある軸だけにして長さ 1 に）
                var u = u0; u[ax] = 0; for a in sim.dim..<4 { u[a] = 0 }
                if simd_length(u) > 1e-6 {
                    u = simd_normalize(u); d = u * sin(th); d[ax] = cos(th)
                    q = SIMD4(0, 0, 0, 0); for a in 0..<sim.dim where a != ax { q[a] = bilRandQ[a] * lim * 0.9 }
                }
            }
            sim.put(q, d * bilSpeed, hue: 0.12)
        }
        ballsRev &+= 1
    }
    /// 壁打ちを乱数で：入射角と、壁の中のかたむく向き（残りの軸ぜんぶ）と、出発の所を決めて打つ。向きの比がそろわない（有理数にならない）ので、
    ///   ジグザグが壁の中をまんべんなく動いて、向かいの胞の届く所（ふちから玉の半径より内側）ぜんぶに、だんだん点が付いていく
    func bilWallRandom() {
        let ax = min(bilWallAx, 3)
        var u = SIMD4<Double>(0, 0, 0, 0)
        repeat {
            for a in 0..<4 where a != ax {                                  // 正規分布で向きをそろえずに（球面の上で一様）
                let g1 = Double.random(in: 1e-9...1), g2 = Double.random(in: 0...1)
                u[a] = (-2 * log(g1)).squareRoot() * cos(2 * Double.pi * g2)
            }
        } while simd_length(u) < 0.2
        u = simd_normalize(u)
        bilRandDir = u
        for a in 0..<4 { bilRandQ[a] = a == ax ? 0 : Double.random(in: -1...1) }
        bilAngle = (Double.random(in: 4...40) * 10).rounded() / 10
        let nm = ["x", "y", "z", "w"]
        let dir = (0..<4).filter { $0 != ax }.map { nm[$0] + String(format: " %+.3f", u[$0]) }.joined(separator: "・")
        let st0 = (0..<4).filter { $0 != ax }.map { nm[$0] + String(format: " %+.2f", bilRandQ[$0]) }.joined(separator: "・")
        bilRandInfo = String(format: "入射角 %.1f°\n壁の中の向き：", bilAngle) + dir + "\n出発（壁の中の割合）：" + st0
        bilWallStart()
    }
    /// 壁打ち：今の玉を残したまま、乱数の玉を 1 つ足す（同じ向かい合う胞のあいだ。入射角・壁の中の向き・出発の所は新しい乱数。玉どうしもぶつかる）
    func bilWallAdd() {
        let ax = min(bilWallAx, 3), r = bilR * Self.half
        guard balls4.p.count < 8 else { return }
        if balls4.p.isEmpty { bilWallRandom(); return }
        var u = SIMD4<Double>(0, 0, 0, 0)
        repeat {
            for a in 0..<4 where a != ax { let g1 = Double.random(in: 1e-9...1), g2 = Double.random(in: 0...1); u[a] = (-2 * log(g1)).squareRoot() * cos(2 * Double.pi * g2) }
        } while simd_length(u) < 0.2
        u = simd_normalize(u)
        let deg = (Double.random(in: 4...40) * 10).rounded() / 10, th = deg * Double.pi / 180
        let hue = (0.12 + Double(balls4.p.count) * 0.618).truncatingRemainder(dividingBy: 1)
        var qfUsed = SIMD4<Double>(0, 0, 0, 0)
        for sim in [balls4, balls3] {
            let sa = min(ax, sim.dim - 1), lim = sim.H - r
            var uu = u; uu[sa] = 0; for a in sim.dim..<4 { uu[a] = 0 }
            if simd_length(uu) < 1e-6 { uu = .zero; uu[(0..<sim.dim).first { $0 != sa } ?? 0] = 1 }
            uu = simd_normalize(uu)
            var d = uu * sin(th); d[sa] = cos(th)
            for t in 0..<60 {                                               // ほかの玉と重ならない所から
                var qf = SIMD4<Double>(0, 0, 0, 0), q = qf
                for a in 0..<sim.dim { qf[a] = Double.random(in: -1...1); q[a] = qf[a] * lim * 0.9 }
                if sim.p.indices.allSatisfy({ simd_length(sim.p[$0] - q) > sim.rad[$0] + r + 1e-3 }) || t == 59 {
                    if sim === balls4 { qfUsed = qf }
                    sim.put(q, d * bilSpeed, hue: hue); break
                }
            }
        }
        let nm = ["x", "y", "z", "w"]
        let dir = (0..<4).filter { $0 != ax }.map { nm[$0] + String(format: " %+.3f", u[$0]) }.joined(separator: "・")
        let st0 = (0..<4).map { nm[$0] + String(format: " %+.2f", qfUsed[$0]) }.joined(separator: "・")
        bilRandInfo += String(format: "\n玉 %d：入射角 %.1f°・向き ", balls4.p.count, deg) + dir + "・出発 " + st0
        ballsRev &+= 1
    }
    /// びっくりコース（2026-12-08、ユーザー「壁打ちでも 3 次元に写したら、そんな動きする？！ という軌跡になる反射コース」）。
    ///   どれも z ＝ 0 の上で打つので、左の立方体の窓には (x, y, w) を (x, y, z) にした同じ動き（本当の形）を出す
    static let bilCourseNames = ["📏 1 本の線", "📄 1 枚の板", "👻 すりぬける", "🪆 重なってはね返る", "📐 角から角へ", "📐 角から打つ", "🃏 チート：角から埋める"]
    static let bilCourseNotes = [
        "玉は x と w の 2 つの向きに大きくジグザグ（左の立方体では w を y にして見せています）。でも右では、1 本のまっすぐな線の上を行ったり来たり。向きが変わる所も、壁ではない線の途中。速さも勝手に変わって見えます。x‐w の面に w を見る目がのっているので、面がつぶれて線になります（Y‐W・Z‐W の回転は 0 にしました）",
        "玉は x・y・w の 3 つの向きに飛び回ります（左の立方体は、ふつうの 3D の壁打ち）。でも右では、ぜんぶ 1 枚の平らな板（z ＝ 0）の上。はね返る点も板の上にだけ付きます（Z‐W の回転は 0 にしました）",
        "2 つの玉が x の向きに向かい合って進み、右では重なって すりぬけます。ぶつからないのは、片方は +W の近く、もう片方は −W の近くで、4 次元でははなれているから（左では z の上と下）。外の玉は大きい箱、中の玉は小さい箱で はね返るように見えますが、いつも同じ時に壁に着きます",
        "同じ所の +W 側と −W 側から、w の向きに打ち合います。右では 2 つの玉が同じ線の上を寄ってきて、大きい玉の中に小さい玉が入ったように重なった所で はね返ります（金の点が、ぶつかった所）。左では z の向きの、ふつうの正面衝突",
        "超立方体の角（−X・−Y・−Z・−W のすみ）から、向かいの角（＋X・＋Y・＋Z・＋W）へ、対角線の向きに打ちます。角では 4 つの壁にいっぺんに当たるので、4 つの点が同時に付き、来た道をそのまま戻って、角と角を行ったり来たり。右では、中の立方体の角と外の立方体の反対の角を結ぶ線。対角線の長さは辺の √4 ＝ 2 倍（左の立方体は √3 ≈ 1.73 倍なので、左の玉のほうが少し早く戻ります）",
        "同じ角から、そろわない向きに打ちます。一度角を出ると、もう角の近くには なかなか戻ってきません（角に来るには、x・y・z・w の全部で同時に はしっこにいないといけないから）。点がどこに付いていくか、角のまわりが空いたままなのを見てください",
        "ずるの はね返り：玉は本当の反射ではなく、決めた順の的へ まっすぐ飛びます。的は壁の上の格子（1 本の向きに 5 つ）。まず超立方体の 16 の角（4 つの壁に同時に当たる）、次にへり、面、最後に胞の真ん中と、角から順に埋めていきます。同じ壁の上の的が続く時だけ、中で向きを変えます（そこが ずる）。埋め終わると真ん中で休みます。速さを上げると早く埋まります",
    ]
    func bilCourseStart(_ k: Int) {
        ballsClear()
        bilWall = true; bilWallDots = false; bilRandDir = nil; bilRandInfo = ""; bilDiffuse = false; bilCourse = k
        let r = bilR * Self.half, lim = Self.half - r, sp = bilSpeed
        var list: [(q: SIMD4<Double>, d: SIMD4<Double>, h: Double)] = []      // 出発の所（壁までの割合）・向き・色
        switch k {
        case 0:                                                             // x‐w の面の上で、37° の大きなジグザグ（y ＝ z ＝ 0）
            ay = 0; zw = 0; updateMats()
            let th = 37.0 * Double.pi / 180
            list = [(SIMD4(-0.6, 0, 0, 0.3), SIMD4(sin(th), 0, 0, cos(th)), 0.12)]
        case 1:                                                             // x・y・w の 3 つの向き（z ＝ 0）。比がそろわない向き
            zw = 0; updateMats()
            list = [(SIMD4(-0.3, 0.5, 0, -0.2), simd_normalize(SIMD4(0.55, 0.42, 0, 0.72)), 0.12)]
        case 2:                                                             // +W の近くと −W の近くで、x の向きに向かい合う
            list = [(SIMD4(-0.9, 0.35, 0, 0.98), SIMD4(1, 0, 0, 0), 0.12), (SIMD4(0.9, 0.35, 0, -0.98), SIMD4(-1, 0, 0, 0), 0.62)]
        case 3:                                                             // 同じ x・y で、w の向きに正面から
            list = [(SIMD4(0.5, 0.35, 0, 0.9), SIMD4(0, 0, 0, -1), 0.12), (SIMD4(0.5, 0.35, 0, -0.9), SIMD4(0, 0, 0, 1), 0.62)]
        case 4:                                                             // 角から向かいの角へ（対角線）
            list = [(SIMD4(-1, -1, -1, -1), SIMD4(0.5, 0.5, 0.5, 0.5), 0.12)]
        case 6: break                                                       // チート反射（下で的の道を作る）
        default:                                                            // 角から、そろわない向きに
            list = [(SIMD4(-1, -1, -1, -1), simd_normalize(SIMD4(0.83, 0.61, 0.47, 0.71)), 0.12)]
        }
        balls4.r = r; balls3.r = r
        for c in list {
            balls4.put(c.q * lim, c.d * sp, hue: c.h)
            // 左の窓：w を z に（z は落とす。角からのコースは z も使うので、向きは長さ 1 にし直す）。
            //   ただし「1 本の線」は Y‐W を 0 にして左の立方体を真横から見るので、x‐z の面が線につぶれないように w を y に
            var q3 = SIMD4(c.q.x, c.q.y, c.q.w, 0), d3 = SIMD4(c.d.x, c.d.y, c.d.w, 0)
            if k == 0 { q3 = SIMD4(c.q.x, c.q.w, 0, 0); d3 = SIMD4(c.d.x, c.d.w, 0, 0) }
            if simd_length(d3) > 1e-9 { d3 = simd_normalize(d3) }
            balls3.put(q3 * lim, d3 * sp, hue: c.h)
        }
        if k == 6 { for sim in [balls4, balls3] { sim.put(SIMD4(0, 0, 0, 0), SIMD4(0, 0, 0, 0), hue: 0.12); sim.cheatSpeed = sp; sim.cheatBuild(levels: 5) } }
        ballsRev &+= 1
    }
    /// バウンドライト（2026-12-10、ユーザー「4 次元の空間マップ」→「バウンドライトという名前に。当たった時だけ光らせて」）：
    ///   玉が胞（壁）に当たった瞬間、その胞がパッと光って 0.45 秒で消える。（はじめは近さで かすみを濃くしていたが、当たった時だけに）
    ///   ボール跳ね返りの時だけ（3D の窓は立方体の 6 つの面で同じように）。返すのは（かすみ、光）で、かすみは いつも 0
    func bilMapLook(_ cell: Cell, _ n: Int) -> (Double, Double) {
        guard bilMap, intOn, intMethod == 2, ballPlay == 1, n == 3 || n == 4 else { return (0, 0) }
        let sim = n == 4 ? balls4 : balls3
        guard !sim.p.isEmpty else { return (0, 0) }
        let (a, sg) = Self.fixed(cell, n)
        var flash = 0.0
        for h in sim.hits.reversed() {
            let age = sim.time - h.t
            if age > 0.45 { break }
            if h.ax == a && h.sg * sg > 0 { flash = max(flash, 1 - age / 0.45) }
        }
        return (0, flash * bilMapK)
    }
    /// 確かめ用（--ogpng）：3 次元の玉を 1 つ落として寝かせ、X-W を回したあとの動きと重力を書き出す
    func coinTest(mode: Int, rotate: Bool) {
        func log(_ tag: String) {
            let k = coin4.coins.first ?? Coin(), H = Self.half
            let c = (0..<4).map { String(format: "%+.2f", k.c[$0] / H) }.joined(separator: " ")
            let nn = (0..<4).map { String(format: "%+.2f", k.n[$0]) }.joined(separator: " ")
            let g = (0..<4).map { String(format: "%+.1f", balls4.gvec[$0]) }.joined(separator: " ")
            print(tag + "：c " + c + "・n " + nn + String(format: "・|v| %.3f・|t| %.3f・寝た壁 %d・重力 ", simd_length(k.v), simd_length(k.t), k.wall) + g)
        }
        progress = 1; spaceMode = 2; xz = 0.35; yz = -0.3; ax = 0.5; ay = 0.3; zw = 0; updateMats()
        intOn = true; intMethod = 2; ballPlay = 0; ballGravMode = mode; coinR = 0.45
        for _ in 0..<60 { ballsTick(1.0 / 60) }
        ballsClear(); coinDrop()
        for _ in 0..<240 { ballsTick(1.0 / 60) }
        log("寝た")
        guard rotate else { return }
        ax = 1.5; updateMats()
        for i in 0..<4 { for _ in 0..<60 { ballsTick(1.0 / 60) }; log("回した後 \(i + 1) 秒") }
    }
    func ballsCorners() { ballsAuto = false; coin4.clear(); coin3.clear(); balls4.cornersAndCenter(); balls3.cornersAndCenter(); ballR = 0.5 }
}

extension OrigamiRenderer {
    /// はね返り（ビリヤード）：レインボーボール（七色の帯）かカラーボールが、進んだ分だけ転がりながら はね返る。
    ///   壁（胞）に当たった所に、色の点を残す（古いものほどうすく、当たったばかりは大きく光る）
    func billiardGeometry(_ sim: BallSim, _ P: (SIMD4<Double>) -> SIMD3<Double>, _ rods: inout [TLRod]) -> [IntTriBatch] {
        let k = st.intVis, rainbow = st.bilColor != 1
        var sph: [IntSphere] = [], marks: [TLBall] = []
        func hueRGB(_ h: Double) -> SIMD3<Float> { OrigamiState.hsl(h, 0.85, 0.6) }
        let dotsOnly = st.bilWall && st.bilWallDots, wallAx = min(st.bilWallAx, sim.dim - 1)   // 壁の点だけ：打ち合う 2 つの壁の点のほか（横の壁・玉どうし）は出さない。玉と道の線はそのまま
        for i in sim.p.indices {
            let q = sim.p[i], r = sim.rad[i], spin = i < sim.roll.count ? sim.roll[i] : 0
            var s: IntSphere? = nil
            if n == 4 { s = ball4Shadow(q, r, alpha: 0.95 * k) }
            else { let C = P(q), E = (0..<3).map { a -> SIMD3<Double> in var e = q; e[a] += r; return P(e) }; s = Self.ellipsoid(C, E, spin: 0, alpha: 0.95 * k) }
            if var s = s {
                s.m.x = Float(spin.truncatingRemainder(dividingBy: 2 * Double.pi))
                s.m.z = rainbow ? 0 : Float(1 + sim.hue[i])
                if rainbow && n == 4 && i < sim.pole.count {                         // レインボー：4D の玉は球殻（w の向きに進むと一色）、3D の窓は ふつうのレインボー。極を今の 4D の向きで見て（GPU の向き：x, −z, y）
                    let pv = n == 4 ? st.m4 * sim.pole[i] : sim.pole[i]
                    let p3 = SIMD3<Double>(pv.x, pv.y, pv.z), pw = n == 4 ? pv.w : 0
                    s.m.z = -1; s.m.w = Float(pw); s.ax.w = Float(p3.x); s.ay.w = Float(-p3.z); s.az.w = Float(p3.y)
                }
                sph.append(s)
            }
        }
        // はね返った点の色：壁の軸の色・壁の胞の色（パレットの ±X〜±W。正面から見ても、奥の壁か手前の壁か分かる）・その玉の色
        let hs = sim.hits, nh = hs.count, now = sim.time
        let slots = n == 4 ? OrigamiState.palSlots4 : OrigamiState.palSlots3, cc = st.cellColors(n)
        func cellRGB(_ ax: Int, _ sg: Double) -> SIMD3<Float> {
            let key = (sg > 0 ? "p" : "n") + ["x", "y", "z", "w"][min(ax, 3)]
            guard let i = slots.firstIndex(of: key), i < cc.count else { return st.axisColor(ax, n) }
            return OrigamiState.rgb(cc[i])
        }
        for (j, h) in hs.enumerated() where st.bilMarks && (!dotsOnly || h.ax == wallAx) {
            let age = Double(nh - 1 - j) / Double(max(1, sim.hitCap - 1)), fresh = max(0, 1 - (now - h.t) / 0.5)
            let base: SIMD3<Float> = st.bilMarkCol == 0 ? st.axisColor(h.ax, n) : st.bilMarkCol == 1 ? cellRGB(h.ax, h.sg) : hueRGB(h.ball < sim.hue.count ? sim.hue[h.ball] : 0)
            let a = Float((0.95 - 0.6 * age) * k)
            let col = simd_min(SIMD3<Float>(repeating: 1), base * (1 + Float(fresh)) + SIMD3<Float>(repeating: Float(0.5 * fresh)))
            marks.append(TLBall(p: SIMD4(gpuB(P(h.p)), Float(0.026 + 0.05 * fresh)), col: SIMD4(col * a, 2)))
        }
        // 玉どうしがぶつかった所：白っぽい金の点。ぶつかった瞬間は大きくピカッと（古いほどうすく）
        let nb = sim.bumps.count
        for (j, b) in sim.bumps.enumerated() where st.bilMarks && !dotsOnly {
            let age = Double(nb - 1 - j) / Double(max(1, BallSim.bumpMax - 1)), fresh = max(0, 1 - (now - b.t) / 0.7)
            let a = Float((0.95 - 0.55 * age) * k)
            let col = simd_min(SIMD3<Float>(repeating: 1), SIMD3<Float>(1.0, 0.92, 0.65) * (1 + Float(fresh)))
            marks.append(TLBall(p: SIMD4(gpuB(P(b.p)), Float(0.034 + 0.11 * fresh)), col: SIMD4(col * a, 2)))
        }
        // 道の線（壁打ちと ふつうで別々のボタン）：はね返った所の玉の真ん中をつなぐ折れ線＋今の所まで。4D のまっすぐな道を細かく分けて写す（見取り図などで曲がっても合うように）。古いほどうすく
        if st.bilWall ? st.bilWallTrail : st.bilTrail {
            for i in sim.p.indices {
                var pts = hs.filter { $0.ball == i }.suffix(120).map { $0.cen }
                pts.append(sim.p[i])
                guard pts.count >= 2 else { continue }
                let col: SIMD3<Float> = st.bilColor == 1 ? hueRGB(sim.hue[i]) : SIMD3(1.0, 0.86, 0.45)
                for s in 0..<(pts.count - 1) {
                    let fade = Float(0.25 + 0.75 * Double(s + 1) / Double(pts.count - 1))
                    let a = pts[s], b = pts[s + 1], nSeg = 6
                    var prev = P(a)
                    for t in 1...nSeg {
                        let q = a + (b - a) * (Double(t) / Double(nSeg)), cur = P(q)
                        rods.append(TLRod(a: SIMD4(gpuB(prev), 0), b: SIMD4(gpuB(cur), 0), col: SIMD4(col, Float(1.2 * k) * fade)))
                        prev = cur
                    }
                }
            }
        }
        intSpheres = sph
        intMarks = marks
        return mapHazeBatches(sim, P)
    }
    /// バウンドライトの膜：当たった胞（3D の窓は面）を、その胞の色の光る膜（足し合わせ）で上から包む（bilMapLook）。
    ///   超立方体のガラスの色にうもれないように、胞の色の上に別に重ねる。かすみの膜（いまは使わない）も残してある
    func mapHazeBatches(_ sim: BallSim, _ P: (SIMD4<Double>) -> SIMD3<Double>) -> [IntTriBatch] {
        guard st.bilMap, n == 3 || n == 4 else { return [] }
        let k = st.intVis, H = sim.H, dim = n
        let slots = n == 4 ? OrigamiState.palSlots4 : OrigamiState.palSlots3, cc = st.cellColors(n)
        var haze: [IntVert] = [], glow: [IntVert] = []
        for cell in OrigamiState.cells(n) {
            let (mh, mf) = st.bilMapLook(cell, n)
            guard mh + mf > 0.004 else { continue }
            let (a, sg) = OrigamiState.fixed(cell, n)
            let key = (sg > 0 ? "p" : "n") + ["x", "y", "z", "w"][min(a, 3)]
            let base: SIMD3<Float> = { if let i = slots.firstIndex(of: key), i < cc.count { return OrigamiState.rgb(cc[i]) }; return st.axisColor(a, n) }()
            let col = simd_min(OrigamiRenderer.vivid(base) * 1.15, SIMD3<Float>(repeating: 1))
            let fr = (0..<dim).filter { $0 != a }
            // 胞の頂点（自由な軸ごとに ±H）を写す
            func V(_ bits: Int) -> SIMD3<Double> {
                var q = SIMD4<Double>(0, 0, 0, 0); q[a] = sg * H
                for (j, f) in fr.enumerated() { q[f] = (bits >> j) & 1 == 1 ? H : -H }
                return P(q)
            }
            // 面（自由な軸が 3 本なら 6 枚、2 本なら 1 枚）
            var quads: [[Int]] = []
            if fr.count == 3 { for f in 0..<3 { for sv in 0..<2 { let o = (0..<3).filter { $0 != f }; let b0 = sv << f; quads.append([b0, b0 | 1 << o[0], b0 | 1 << o[0] | 1 << o[1], b0 | 1 << o[1]]) } } }
            else { quads.append([0, 1, 3, 2]) }
            let aH = Float(min(0.6, (fr.count == 3 ? 0.16 : 0.34) * mh) * k), aG = Float(min(1, (fr.count == 3 ? 0.22 : 0.4) * mf) * k)
            for q in quads {
                let p = q.map { V($0) }
                for t in [(0, 1, 2), (0, 2, 3)] {
                    for v in [p[t.0], p[t.1], p[t.2]] {
                        let g = gpuB(v)
                        if aH > 0.002 { haze.append(IntVert(p: SIMD4(g, 1), c: SIMD4(col * aH, aH))) }
                        if aG > 0.002 { glow.append(IntVert(p: SIMD4(g, 1), c: SIMD4(col * aG, aG))) }
                    }
                }
            }
        }
        var out: [IntTriBatch] = []
        if !haze.isEmpty { out.append(IntTriBatch(add: false, verts: haze)) }
        if !glow.isEmpty { out.append(IntTriBatch(add: true, verts: glow)) }
        return out
    }
}

@inline(__always) private func gpuB(_ v: SIMD3<Double>) -> SIMD3<Float> { SIMD3<Float>(Float(v.x), Float(-v.z), Float(v.y)) }

extension OrigamiRenderer {
    /// 4 次元の玉（真ん中 c、半径 r）を、今の写し方で 3D に写した「本当の影」：目（景色の w ＝ D の点）からの中心投影なので、影はだ円体。
    ///   目から玉に引いた接する円すいと、景色の w ＝ 0 の面との交わり：X ＝ (x, y, z) について (a·d)² ≥ (|a|² − r²)|d|²、a ＝ c' − 目、d ＝ (X, −D)。
    ///   まとめると (X − X₀)ᵀM(X − X₀) ≤ ρ（M ＝ (|a|² − r²)I − a₃a₃ᵀ）。a₃ の向きの半径は √(ρ／(a_w² − r²))、垂直な 2 本は √(ρ／(|a|² − r²))。
    ///   平行投影の時は、そのまま半径 r の球
    func ball4Shadow(_ c4: SIMD4<Double>, _ r: Double, alpha: Double) -> IntSphere? {
        if st.wsSC > 0 { return ball4Mapped(c4, r, alpha: alpha) }       // 奥を出している（見取り図のずれがある）時は、箱と同じ写し方で形も
        let cv = st.m4 * c4, D = st.camW, pb = st.projBlend
        if pb > 0.5 {
            let C = SIMD3(cv.x, cv.y, cv.z) + st.wsShiftBox(c4)
            return Self.ellipsoid(C, [C + SIMD3(r, 0, 0), C + SIMD3(0, r, 0), C + SIMD3(0, 0, r)], spin: 0, alpha: alpha)
        }
        let a = SIMD4<Double>(cv.x, cv.y, cv.z, cv.w - D), a3 = SIMD3(a.x, a.y, a.z), aw = a.w
        let cc = simd_length_squared(a) - r * r, den = aw * aw - r * r
        guard den > 1e-6, cc > 1e-6 else { return nil }
        let b = a3 * (aw * D), X0 = -b / den
        let rho = (aw * aw - cc) * D * D + simd_length_squared(b) / den
        guard rho > 0 else { return nil }
        let l3 = simd_length(a3)
        let u1 = l3 > 1e-9 ? a3 / l3 : SIMD3<Double>(1, 0, 0)
        let hlp: SIMD3<Double> = abs(u1.x) < 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0), u2 = simd_normalize(simd_cross(u1, hlp)), u3 = simd_cross(u1, u2)
        let L1 = (rho / den).squareRoot(), L2 = (rho / cc).squareRoot()
        let X0s = X0 + st.wsShiftBox(c4)                                  // 見取り図のずれ
        return Self.ellipsoid(X0s, [X0s + u1 * L1, X0s + u2 * L2, X0s + u3 * L2], spin: 0, alpha: alpha)
    }
    /// 奥を出している時の 4 次元の玉（2026-12-08、ユーザー「3D の玉はゆがむのに 4D はゆがまない」）：
    ///   箱の壁と同じ写し方（place）で、玉の真ん中と x・y・z・w の 4 方向の端を写し、玉のまわりはまっすぐな写しとみなす。
    ///   4 本の写った向き j から形の行列 S ＝ Σ j jᵀ を作り、その平方根（対称）を 3 本の軸にする
    ///   → w を出した向きにだけ √(1 ＋ 出した長さ²) 倍のびて、ほかの向きは玉の大きさのまま（左の 3D の玉と同じ考え）
    func ball4Mapped(_ c4: SIMD4<Double>, _ r: Double, alpha: Double) -> IntSphere? {
        func X(_ q: SIMD4<Double>) -> SIMD3<Double> { st.place([q.x, q.y, q.z, q.w], 4).0 }
        let C = X(c4)
        var S = simd_double3x3(0)
        for a in 0..<4 {
            var e = SIMD4<Double>(0, 0, 0, 0); e[a] = r
            let j = (X(c4 + e) - X(c4 - e)) * 0.5
            S += simd_double3x3(columns: (j * j.x, j * j.y, j * j.z))
        }
        // 対称な平方根（Denman–Beavers のくり返し）。S がほぼつぶれている時のために、少しだけ足しておく
        let tr = S[0][0] + S[1][1] + S[2][2]
        guard tr > 1e-12 else { return nil }
        S += simd_double3x3(diagonal: SIMD3(repeating: tr * 1e-6))
        var Y = S, Z = matrix_identity_double3x3
        for _ in 0..<14 {
            let Yi = Y.inverse, Zi = Z.inverse
            Y = (Y + Zi) * 0.5; Z = (Z + Yi) * 0.5
        }
        guard Y.columns.0.x.isFinite, Y.columns.1.y.isFinite, Y.columns.2.z.isFinite else { return nil }
        return Self.ellipsoid(C, [C + Y.columns.0, C + Y.columns.1, C + Y.columns.2], spin: 0, alpha: alpha)
    }
    /// 玉を描く。4D のミニ超球は、w の輪切り（3D の玉）を何枚か重ねて半透明で（積分の超球と同じ見せ方）：
    ///   輪切りは w の高さごとに大きさと写る所が変わるので、ゆがんだ立方体（横の胞）にめりこんで見え、壁には 1 点でしか触れていないのがわかる。
    ///   接点（底・壁・玉どうし）は光る点で。左の 3D の玉は、ふつうの玉と接点
    func ballsGeometry(_ rods: inout [TLRod]) -> [IntTriBatch] {
        guard st.intVis > 0.01, st.intMethod == 2, n <= 4 else { return [] }
        let sim = n == 4 ? st.balls4 : st.balls3, k = st.intVis, H = sim.H
        var sph: [IntSphere] = [], marks: [TLBall] = []
        let pulse = 0.75 + 0.25 * sin(Date().timeIntervalSinceReferenceDate * 4)
        func P(_ q: SIMD4<Double>) -> SIMD3<Double> { n == 4 ? st.place([q.x, q.y, q.z, q.w], 4).0 : st.place([q.x, q.y, q.z], 3).0 }
        if st.ballPlay == 1 { return billiardGeometry(sim, P, &rods) }
        for i in sim.p.indices {
            let q = sim.p[i], r = sim.rad[i], hue = Float(1 + sim.hue[i])
            if n == 4 {
                // 本当の影（遠近で写しただ円体）をうすいガラスで：w の手前ほど大きく写るので、輪切りより外にふくらみ、となりのゆがんだ立方体にめりこんで見える
                if var s = ball4Shadow(q, r, alpha: 0.42 * k) { s.m.z = hue; sph.append(s) }
                // 中に w の輪切り：t ＝ −0.6r・0・0.6r の 3 枚（半径 √(r² − t²)）
                for f in [-0.6, 0.0, 0.6] {
                    let t = f * r, R = (r * r - t * t).squareRoot()
                    var c4 = q; c4.w += t
                    let C = P(c4), E = (0..<3).map { a -> SIMD3<Double> in var e = c4; e[a] += R; return P(e) }
                    if var s = exactBallAxes(c4, R, axes: [0, 1, 2], approxC: C, approxE: E, spin: 0, alpha: 0.32 * k) { s.m.z = hue; sph.append(s) }
                }
            } else {
                let C = P(q), E = (0..<3).map { a -> SIMD3<Double> in var e = q; e[a] += r; return P(e) }
                var s = Self.ellipsoid(C, E, spin: 0, alpha: 0.92 * k); s.m.z = hue; sph.append(s)
            }
            // 壁・底との接点：その向きで箱の端まで届いている所（1 点だけ）
            for a in 0..<sim.dim {
                for sg in [-1.0, 1.0] where abs(q[a] + sg * r - sg * H) < 0.012 * H {
                    var c = q; c[a] = sg * H
                    marks.append(TLBall(p: SIMD4(gpuB(P(c)), Float(0.045 * pulse)), col: SIMD4(SIMD3<Float>(1.0, 0.84, 0.3) * Float(k), 2)))
                }
            }
        }
        // 1 つ下の次元の玉：面の中の向き（4D は 3 本、3D は 2 本）の端を写して、だ円体に（真横からだと円板・寝ると まんまる）。
        //   3D の円板は、法線の向きにほんの少しだけ厚み（だ円体の手伝いが 4% は残す）。さわっている壁には光る点
        let cs = n == 4 ? st.coin4 : st.coin3
        for cn0 in cs.coins {
            // 重なった段は、描く時だけ ほんの少し内側へずらす（同じ面に重なった円板が ちらついて割れて見えないように。計算の場所は そのまま）
            var cn = cn0
            if cn.wall >= 0 { let a = cn.wall / 2, sg: Double = cn.wall % 2 == 1 ? 1 : -1; cn.c[a] -= sg * Double(cn.layer + 1) * 0.0025 * H }
            let C = P(cn.c), B = cs.inPlane(cn.n)
            var E = B.map { b -> SIMD3<Double> in C + (P(cn.c + b * cn.R) - P(cn.c - b * cn.R)) * 0.5 }
            if E.count == 2 { E.append(C + (P(cn.c + cn.n * cn.R * 0.02) - P(cn.c - cn.n * cn.R * 0.02)) * 0.5) }
            if E.count == 3 { var s = Self.ellipsoid(C, E, spin: 0, alpha: 0.85 * k); s.m.z = Float(1 + cn.hue); sph.append(s) }
            for a in 0..<cs.dim {
                for sg in [-1.0, 1.0] {
                    let tk = cn.touch[a * 2 + (sg > 0 ? 1 : 0)]
                    guard tk > 0.01, cn.wall < 0 || cs.coins.count <= 3 else { continue }   // 寝た玉が たくさんの時は、寝た玉の点を出さない（光る点だらけにならないように）
                    var d = SIMD4<Double>(0, 0, 0, 0); d[a] = sg
                    let pr = d - cn.n * simd_dot(d, cn.n), pl = simd_length(pr)
                    var q = cn.c + (pl > 1e-6 ? pr / pl * cn.R : .zero); q[a] = sg * H
                    marks.append(TLBall(p: SIMD4(gpuB(P(q)), Float(0.05 * pulse * tk)), col: SIMD4(SIMD3<Float>(1.0, 0.84, 0.3) * Float(k * tk), 2)))
                }
            }
        }
        // 玉どうしの接点（白く小さく）
        let np = sim.p.count
        if np > 1 { for i in 0..<(np - 1) { for j in (i + 1)..<np {
            let d = sim.p[j] - sim.p[i], l = simd_length(d), rr = sim.rad[i] + sim.rad[j]
            if l < 1e-9 || l > rr + 0.012 * H { continue }
            let c = sim.p[i] + d * (sim.rad[i] / l)
            marks.append(TLBall(p: SIMD4(gpuB(P(c)), Float(0.03 * pulse)), col: SIMD4(SIMD3<Float>(0.9, 0.95, 1) * Float(k), 2)))
        } } }
        intSpheres = sph
        intMarks = marks
        return []
    }
}

// 録画（記録 → 描き直し）で毎コマ写す玉の値
extension BallSim {
    static func recPropList() -> [RecProp] {
        var a: [RecProp] = []
        a.append(recProp("p", \BallSim.p))
        a.append(recProp("v", \BallSim.v))
        a.append(recProp("hue", \BallSim.hue))
        a.append(recProp("rad", \BallSim.rad))
        a.append(recProp("r", \BallSim.r))
        a.append(recProp("H", \BallSim.H))
        a.append(recProp("rest", \BallSim.rest))
        a.append(recProp("billiard", \BallSim.billiard))
        a.append(recProp("hits", \BallSim.hits))
        a.append(recProp("roll", \BallSim.roll))
        a.append(recProp("time", \BallSim.time))
        a.append(recProp("pole", \BallSim.pole))
        a.append(recProp("bumps", \BallSim.bumps))
        a.append(recProp("bumpCount", \BallSim.bumpCount))
        a.append(recProp("gvec", \BallSim.gvec))
        return a
    }
}
