// 自分の道（カスタムルート）：選んだ点（8 つの極か、入れた座標）を順に歩く。道はいくつでも作れて、名前をつけて保存（UserDefaults）。
//   1 点：今いる所からそこへまっすぐ（大円で）行って止まる。2 点：①へ行ってから ①⇄② を往復。3 点以上：①へ行ってから ①→②→…→最後→① と巡回。上限 16 点。
//   点と点の間は大円（S³ のまっすぐ）。点でのターンは、ほかの決まった道と同じ（スムーズ＝双曲線／直角）。引き返す時（150° より大きいターン）は、点で止まって向きを回す。
//   つなぎ方「おまかせ」（初め）：点ごとに、短い弧と、まっすぐ回る長い弧（2π − 距離）を比べ、「長さ ＋ 0.3 × 曲がる角²」の小さい方へ。
//     ちょうど反対側（天 → 地など、どの向きでも π）は、来た向きのまままっすぐ。2 点は引き返さずに、2 点を通る大円をぐるっと回る（ループ）。
//   つなぎ方「最短」：いつも短い弧（2 点は往復で引き返す）。反対側へは、軸と軸のまん中の向き（ウェブ版と同じ、ほかの極を踏まない）。
//   スムーズの時、150° より大きい引き返しは、点を過ぎてから電球の形にぐるっと回って、点を通って戻る（止まって向きを回さない）。直角の時は点で止まって回す
//   つなぎ方「素通り」：全部の点をちょうど通る滑らかな曲線（球面の上のエルミート曲線。各点の向きは、来る向きと出る向きの平均）を、止まらずにぐるぐる回る。
//     曲がりは道の全体にならして、きつい角も手前から少しずつ曲がって点を通る。2 点は 2 点を通る大円（ループ）。今いる所からの入りも、今の向きから滑らかに
//   S² の仲間は、この道では動かない
//   座標の入れ方はウェブ版の「座標へ向かう」と同じ：最後に入れた数ほど優先（そのまま）、前に入れた数は残りの幅に合わせて調整、まだ入れていない軸は残りを等しく分け合う
import SwiftUI
import simd
import QuartzCore

// ---- 道の点と道（保存する形）----
struct RoutePoint: Codable, Equatable, Identifiable {
    var id = UUID()
    var p: [Double]                    // x・y・z・w（長さ 1）
    var name: String
}
struct CustomRoute: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var pts: [RoutePoint]
    var flow: Bool? = nil              // true：つなぎ方の設定によらず、いつも素通り（セットの道）
    var breaks: [Int]? = nil           // セットの道：組み合わせた道の切れ目（その道の最後の点の番号）。ここを過ぎたらチャイムを鳴らして線をリセット
}

/// 道の一覧と、選んでいる道（UserDefaults に保存）
final class RouteStore: ObservableObject {
    static let shared = RouteStore()
    static let key = "s3walk.routes.v1"
    static let maxPts = 64
    static let nums = Array("①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯").map(String.init)
    /// 8 つの極（ボタンの並び：アナ・カタ・東・西・北・南・天・地）
    static let poles: [(String, [Double])] = [("アナ極", [0, 0, 0, 1]), ("カタ極", [0, 0, 0, -1]), ("東極", [1, 0, 0, 0]), ("西極", [-1, 0, 0, 0]),
                                               ("北極", [0, 1, 0, 0]), ("南極", [0, -1, 0, 0]), ("天極", [0, 0, 1, 0]), ("地極", [0, 0, -1, 0])]
    @Published var routes: [CustomRoute] = [] { didSet { save() } }
    @Published var sel: UUID? = nil { didSet { save() } }
    private var loading = false
    init() {
        loading = true
        if let d = UserDefaults.standard.data(forKey: RouteStore.key), let v = try? JSONDecoder().decode(Saved.self, from: d) { routes = v.routes; sel = v.sel }
        if routes.isEmpty {                                           // はじめの道：アナ極・東極・天極の三角（どの角も 90°）
            let p = RouteStore.poles
            routes = [CustomRoute(name: "道 1", pts: [RoutePoint(p: p[0].1, name: p[0].0), RoutePoint(p: p[2].1, name: p[2].0), RoutePoint(p: p[6].1, name: p[6].0)])]
        }
        if sel == nil || !routes.contains(where: { $0.id == sel }) { sel = routes.first?.id }
        loading = false
    }
    private struct Saved: Codable { var routes: [CustomRoute]; var sel: UUID? }
    func save() { guard !loading, let d = try? JSONEncoder().encode(Saved(routes: routes, sel: sel)) else { return }; UserDefaults.standard.set(d, forKey: RouteStore.key) }
    var index: Int? { routes.firstIndex { $0.id == sel } }
    /// 同期：道の一覧と選んでいる道を書き出す・当てる
    func export() -> Any {
        guard let d = try? JSONEncoder().encode(Saved(routes: routes, sel: sel)), let o = try? JSONSerialization.jsonObject(with: d) else { return [String: Any]() }
        return o
    }
    func load(_ o: Any) {
        guard let d = try? JSONSerialization.data(withJSONObject: o), let v = try? JSONDecoder().decode(Saved.self, from: d), !v.routes.isEmpty else { return }
        if v.routes != routes { routes = v.routes }
        if v.sel != sel { sel = v.sel ?? routes.first?.id }
    }
    func add() {
        var k = routes.count + 1; while routes.contains(where: { $0.name == "道 \(k)" }) { k += 1 }
        let r = CustomRoute(name: "道 \(k)", pts: []); routes.append(r); sel = r.id
    }
    func remove() {
        guard let i = index else { return }
        routes.remove(at: i)
        if routes.isEmpty { routes = [CustomRoute(name: "道 1", pts: [])] }
        sel = routes[min(i, routes.count - 1)].id
    }
    /// 目印から足した点（名前が「目印」で始まり、場所が同じ）を、全部の道から外す。返り値は外した数
    func removeMarkPoints(_ marks: [V4]) -> Int {
        guard !marks.isEmpty else { return 0 }
        var n = 0, rs = routes
        for i in rs.indices {
            let before = rs[i].pts.count
            rs[i].pts.removeAll { q in q.name.hasPrefix("目印") && q.p.count == 4 && marks.contains { m in abs(m.x - q.p[0]) + abs(m.y - q.p[1]) + abs(m.z - q.p[2]) + abs(m.w - q.p[3]) < 1e-9 } }
            n += before - rs[i].pts.count
        }
        if n > 0 { routes = rs }
        return n
    }
    /// S³ の上に一様にばらまいた点（4 つの正規分布の数を長さ 1 に）
    static func randomPoint() -> [Double] {
        func gauss() -> Double { let u = max(1e-12, Double.random(in: 0..<1)), v = Double.random(in: 0..<1); return (-2 * log(u)).squareRoot() * cos(2 * .pi * v) }
        var q = [gauss(), gauss(), gauss(), gauss()]
        let l = (q.map { $0 * $0 }.reduce(0, +)).squareRoot()
        if l < 1e-9 { return [0, 0, 0, 1] }
        q = q.map { $0 / l }; return q
    }
    /// 名前をつけて保存した一覧：同じ名前があれば中身を入れかえ、なければ足す（新しい id を返す）
    static func merged(_ routes: [CustomRoute], name: String, _ rt: CustomRoute) -> (routes: [CustomRoute], saved: CustomRoute) {
        var out = routes, r = rt; r.name = name
        if let i = out.firstIndex(where: { $0.name == name }) { r.id = out[i].id; out[i] = r } else { r.id = UUID(); out.append(r) }
        return (out, r)
    }
    /// 今の道を名前をつけて保存して、選ぶ
    @discardableResult func saveAs(_ name: String, _ rt: CustomRoute) -> CustomRoute {
        let m = RouteStore.merged(routes, name: name, rt); routes = m.routes; sel = m.saved.id
        return m.saved
    }
    /// セット：いくつかの道を順につないだ 1 本の道を作って選ぶ（同じ名前のセットは作り直す）。止まらないように、いつも素通りで歩く
    @discardableResult func addSet(_ name: String, _ pts: [RoutePoint], breaks: [Int]) -> CustomRoute {
        var rt = CustomRoute(name: name, pts: pts, flow: true, breaks: breaks)
        if let i = routes.firstIndex(where: { $0.name == name }) { rt.id = routes[i].id; routes[i] = rt } else { routes.append(rt) }
        sel = rt.id
        return rt
    }
    /// 丸い大円のプリセット：座標軸 2 本の面の大円は 6 本。4 点は poles の番号（その面の地図で、まん丸に見える）
    static let circles: [(String, [Int])] = [("W-X", [0, 2, 1, 3]), ("W-Y", [0, 4, 1, 5]), ("W-Z", [0, 6, 1, 7]), ("X-Y", [2, 4, 3, 5]), ("X-Z", [2, 6, 3, 7]), ("Y-Z", [4, 6, 5, 7])]
    @discardableResult func addCircle(_ k: Int) -> CustomRoute {
        let c = Self.circles[k], name = "大円 " + c.0
        var rt = CustomRoute(name: name, pts: c.1.map { RoutePoint(p: Self.poles[$0].1, name: Self.poles[$0].0) })
        if let i = routes.firstIndex(where: { $0.name == name }) { rt.id = routes[i].id; routes[i] = rt } else { routes.append(rt) }
        sel = rt.id
        return rt
    }
    /// 大円フルセット：6 本の大円を順に 1 周ずつ。各 4 点に、1 周を閉じて次へ渡る 3 点を足して 27 点。どの区間も 90°
    static let fullSet = [0, 2, 1, 3,  0, 4, 1, 5,  0, 6, 1, 7,  0,  2, 4, 3, 5,  2, 6, 3, 7,  2,  4, 6, 5, 7,  4]
    @discardableResult func addFullSet() -> CustomRoute {
        let name = "大円フルセット"
        var rt = CustomRoute(name: name, pts: Self.fullSet.map { RoutePoint(p: Self.poles[$0].1, name: Self.poles[$0].0) })
        if let i = routes.firstIndex(where: { $0.name == name }) { rt.id = routes[i].id; routes[i] = rt } else { routes.append(rt) }
        sel = rt.id
        return rt
    }
    /// てまり：アナ極とカタ極を通る大円を 10 本（アナでの向きは 正十二面体の 10 本の軸。向きの球を むらなく おおう）。
    ///   てまりの糸のように 1 本ずつ巻く：アナ → 向き → カタ → 反対の向き → アナ → 次の向き …。次の向きは 今の進む向きにいちばん近いもの（曲がりが小さい）
    static func temariDirs() -> [[Double]] {
        let g: Double = (1 + 5.0.squareRoot()) / 2, ig: Double = 1 / g
        var v: [SIMD3<Double>] = []
        for a in [-1.0, 1] { for b in [-1.0, 1] { for c in [-1.0, 1] { v.append(SIMD3<Double>(a, b, c)) } } }
        for a in [-1.0, 1] { for b in [-1.0, 1] {
            v.append(SIMD3<Double>(0, a * ig, b * g)); v.append(SIMD3<Double>(a * ig, b * g, 0)); v.append(SIMD3<Double>(a * g, 0, b * ig))
        } }
        var axes: [SIMD3<Double>] = []
        for p in v.map({ simd_normalize($0) }) where !axes.contains(where: { abs(simd_dot($0, p)) > 0.999 }) { axes.append(p) }
        var order: [SIMD3<Double>] = [], left = axes, cur = simd_normalize(SIMD3<Double>(1, 0.2, 0.1))
        while !left.isEmpty {
            var bi = 0, bs = 1.0, bv = -2.0
            for (i, a) in left.enumerated() { for s in [1.0, -1.0] where simd_dot(a * s, cur) > bv { bv = simd_dot(a * s, cur); bi = i; bs = s } }
            let d: SIMD3<Double> = left[bi] * bs; order.append(d); cur = d; left.remove(at: bi)
        }
        func r(_ x: Double) -> Double { abs(x) < 1e-12 ? 0 : x }
        return order.map { [r($0.x), r($0.y), r($0.z), 0] }
    }
    @discardableResult func addTemari() -> CustomRoute {
        let name = "てまり"
        var pts: [RoutePoint] = []
        for (i, d) in Self.temariDirs().enumerated() {
            let o: [Double] = d.map { $0 == 0 ? 0 : -$0 }, nm: String = RouteStore.nums[i]
            pts += [RoutePoint(p: [0, 0, 0, 1], name: "アナ極"), RoutePoint(p: d, name: "糸 " + nm), RoutePoint(p: [0, 0, 0, -1], name: "カタ極"), RoutePoint(p: o, name: "糸 " + nm + "′")]
        }
        var rt = CustomRoute(name: name, pts: pts)
        if let i = routes.firstIndex(where: { $0.name == name }) { rt.id = routes[i].id; routes[i] = rt } else { routes.append(rt) }
        sel = rt.id
        return rt
    }
    /// 菊：8 極めぐり（アナ → 東 → カタ → 西 → アナ → 北 → カタ → 南 → アナ → 天 → カタ → 地）を 1 周するごとに、
    ///   アナのまわりを ななめの軸（東・北・天のまん中）で 120°／周の数 ずつ回す。糸はいつもアナとカタを通り、120° で 3 本が入れかわって元の形に閉じる
    static func kikuPoints(_ laps: Int) -> [(String, [Double])] {
        let n = max(1, min(5, laps)), ax: SIMD3<Double> = simd_normalize(SIMD3<Double>(1, 1, 1))
        var out: [(String, [Double])] = []
        func r(_ x: Double) -> Double { abs(x) < 1e-12 ? 0 : x }
        for k in 0..<n {
            let q = simd_quatd(angle: Double(k) * (2 * .pi / 3) / Double(n), axis: ax)
            for (i, e) in [SIMD3<Double>(1, 0, 0), SIMD3<Double>(0, 1, 0), SIMD3<Double>(0, 0, 1)].enumerated() {
                let d: SIMD3<Double> = q.act(e), nm: String = ["東", "北", "天"][i] + (k == 0 ? "極" : " \(RouteStore.nums[k])")
                let om: String = ["西", "南", "地"][i] + (k == 0 ? "極" : " \(RouteStore.nums[k])")
                out += [("アナ極", [0, 0, 0, 1]), (nm, [r(d.x), r(d.y), r(d.z), 0]), ("カタ極", [0, 0, 0, -1]), (om, [r(-d.x), r(-d.y), r(-d.z), 0])]
            }
        }
        return out
    }
    @discardableResult func addKiku(_ laps: Int) -> CustomRoute {
        let name = "菊 \(laps)"
        var rt = CustomRoute(name: name, pts: Self.kikuPoints(laps).map { RoutePoint(p: $0.1, name: $0.0) })
        if let i = routes.firstIndex(where: { $0.name == name }) { rt.id = routes[i].id; routes[i] = rt } else { routes.append(rt) }
        sel = rt.id
        return rt
    }
    /// 技の道：曲芸のように飛ぶ 6 本（ひねる・結ぶ・裏返す）。どれも なめらかな 1 本の閉じた曲線で、アナ極から出て、カタ極も通る。名前と説明
    static let wild: [(String, String)] = [
        ("宙返り", "8 つの極を順に踏みながら、極と極のまん中で 1 回ずつ くるっと宙返り（1 周で 8 回。8 回とも同じ形で、回る向きは毎回ちがう軸へ）"),
        ("バレルロール", "アナ極を出て、大円に 20° はなれて巻きつきながら 7 回ひねって 1 周。ちょうど半周でカタ極を通る"),
        ("三つ葉結び", "ひもの両はしをつないだ「三つ葉結び」の形を飛ぶ（2 周で葉が 3 枚）。どう動かしても、ほどいて ただの輪にはできない。アナ極とカタ極を通る"),
        ("四つ葉結び", "3 周で葉が 4 枚の結び目。三つ葉より長く、ゆるやか。アナ極とカタ極を通る"),
        ("五つ葉結び", "3 周で葉が 5 枚の結び目。曲がり方がずっと同じまま、アナ極と、ちょうど半分でカタ極を通る"),
        ("ドーナツの裏返し", "アナ・東・カタの大円のそばから、ドーナツの上を回りながら太らせていく。いちばん太ると、いつのまにか Y-Z の大円に巻きつく細いドーナツになっている（S³ だけの裏返し）")]
    /// ドーナツの上の点：a ＝ 太さ（0 で W-X の大円、90° で Y-Z の大円）、p ＝ W-X の回り、q ＝ Y-Z の回り
    static func torusPoint(_ a: Double, _ p: Double, _ q: Double) -> [Double] {
        let c: Double = cos(a), s: Double = sin(a)
        return [c * sin(p), s * cos(q), s * sin(q), c * cos(p)]
    }
    /// アナ極とカタ極を通る結び目：太さ 45° のドーナツの上を W-X に p 周・Y-Z に q 周する曲線（曲がり方がどこも同じ）を、
    ///   ① 曲線の上でいちばん離れた 2 点が ちょうど反対側どうしになるよう、角度を変えない S³ の変形（円は円のまま）で少し引きのばし、
    ///   ② その 2 点がアナ極とカタ極に来るように 4D で回す。p も q も奇数なら、半周でちょうど反対側に着くので ① はいらない
    struct Knot {
        let p: Double, q: Double
        let kata: Double                                                 // カタ極を通る所（0〜2π）
        private let k: Double, m: V4, E: [V4]
        init(_ p: Double, _ q: Double) {
            self.p = p; self.q = q
            var best = 9.0, d = Double.pi
            for i in 1...60000 { let x: Double = Double(i) / 60000 * 2 * .pi, v: Double = cos(p * x) + cos(q * x); if v < best - 1e-12 { best = v; d = x } }
            kata = d
            let A: V4 = Knot.raw(p, q, 0), Bp: V4 = Knot.raw(p, q, d), S: V4 = A + Bp
            if simd_length(S) < 1e-6 { k = 1; m = A }
            else { k = 1 / tan(acos(max(-1, min(1, simd_dot(A, Bp)))) / 4); m = simd_normalize(S) }
            let k0 = k, m0 = m
            func bo(_ T: Double) -> V4 { Knot.boost(Knot.raw(p, q, T), k0, m0) }
            let w: V4 = simd_normalize(bo(0)), h = 1e-5
            var t: V4 = bo(h) - bo(-h); t = simd_normalize(t - w * simd_dot(t, w))
            var es: [V4] = [w, t]
            for ax in [V4(0, 0, 1, 0), V4(0, 1, 0, 0), V4(1, 0, 0, 0), V4(0, 0, 0, 1)] where es.count < 4 {
                var v: V4 = ax; for e in es { v -= e * simd_dot(v, e) }
                if simd_length(v) > 0.22 { es.append(simd_normalize(v)) }
            }
            E = es
        }
        private static func raw(_ p: Double, _ q: Double, _ T: Double) -> V4 { let a = RouteStore.torusPoint(.pi / 4, p * T, q * T); return V4(a[0], a[1], a[2], a[3]) }
        private static func boost(_ P: V4, _ k: Double, _ m: V4) -> V4 {
            if k == 1 { return P }
            let c: Double = simd_dot(P, m), u: V4 = P - m * c, D: Double = (1 + c) + k * k * (1 - c)
            return u * (2 * k / D) + m * (((1 + c) - k * k * (1 - c)) / D)
        }
        /// T：0〜2π。0 でアナ極（東へ向かって出る）、kata でカタ極
        func at(_ T: Double) -> [Double] {
            let P: V4 = Knot.boost(Knot.raw(p, q, T), k, m)
            return [simd_dot(P, E[1]), simd_dot(P, E[3]), simd_dot(P, E[2]), simd_dot(P, E[0])]
        }
    }
    static let knots: [Knot] = [Knot(2, 3), Knot(3, 4), Knot(3, 5)]       // 三つ葉・四つ葉・五つ葉（wild の 2〜4）
    /// 宙返り：4D の回転 G（アナ → 東 → 北 → 天 → カタ → 西 → 南 → 地 → アナ と、極を 1 つずつ送る回転を、なめらかに続けたもの）に乗りながら、小さな輪を 1 回まわる。
    ///   回転 1 つぶんごとに同じ形が くり返すので、8 回の宙返りは ぜんぶ合同。輪のてっぺんでは送りをゆるめて、ループがつぶれないようにする
    ///   （輪の大きさ rho・傾き phi・送りの強弱 A・輪の速さの強弱 Bk は、いちばん急な所がいちばんゆるくなる値）
    enum Loop {
        static let rho = 0.45, phi = -0.42, A = 0.912, Bk = -0.9
        /// 極を s 個ぶん送る回転を q に（並びは w・x・y・z）
        static func turn(_ s: Double, _ q: [Double]) -> [Double] {
            func f(_ t: Double) -> Double { (cos(.pi * t / 4) + cos(3 * .pi * t / 4)) / 2 }
            return (0..<4).map { j in
                var v = 0.0
                for l in 0..<4 { let g: Double = f(s - Double(j) + Double(l)); v += g * q[l] }
                return v
            }
        }
        /// 極での、進む向き・輪の中心・中心から極と反対の向き
        static let frame: (t: [Double], c: [Double], m: [Double]) = {
            let e: [Double] = [1, 0, 0, 0], r5: Double = 10.0.squareRoot()
            let t: [Double] = [0, 2 / r5, -2.0.squareRoot() / r5, 2 / r5]
            let n1: [Double] = [0, 0.6.squareRoot(), 2 / 30.0.squareRoot(), -2 * 2.0.squareRoot() / 30.0.squareRoot()]
            let n2: [Double] = [0, 0, (2.0 / 3).squareRoot(), (1.0 / 3).squareRoot()]
            let n: [Double] = (0..<4).map { cos(phi) * n1[$0] + sin(phi) * n2[$0] }
            let c: [Double] = (0..<4).map { cos(rho) * e[$0] + sin(rho) * n[$0] }
            let m: [Double] = (0..<4).map { (cos(rho) * c[$0] - e[$0]) / sin(rho) }
            return (t, c, m)
        }()
        /// u：極の番号（0 アナ・1 東・2 北・3 天・4 カタ …）。整数で極、まん中で宙返りのてっぺん
        static func at(_ u: Double) -> [Double] {
            let w: Double = 2 * .pi * (u - u.rounded(.down)), wob: Double = sin(w) / (2 * .pi)
            let s: Double = u + A * wob, a: Double = w + 2 * .pi * Bk * wob
            let F = frame, cr: Double = cos(rho), sr: Double = sin(rho), ca: Double = cos(a), sa: Double = sin(a)
            var q: [Double] = []
            for i in 0..<4 { let r: Double = F.t[i] * sa - F.m[i] * ca; q.append(cr * F.c[i] + sr * r) }
            let v = turn(s, q)
            return [v[1], v[2], v[3], v[0]]
        }
    }
    /// 技の道の式（t は 1 周で 0 → 1、0 でアナ極）
    static func wildCurve(_ k: Int, _ t: Double) -> [Double]? {
        let T: Double = 2 * .pi * t
        switch k {
        case 0: return Loop.at(8 * t)
        case wild.count: let v = Loop.turn(8 * t, [1, 0, 0, 0]); return [v[1], v[2], v[3], v[0]]   // 極めぐり：8 つの極を順に踏む、曲がり方がどこも同じ曲線
        case 1:                                                          // 大円から 20° はなれた所が アナ極に来るように、W-Y の面で 20° 回す
            let a = 0.35, v = torusPoint(a, T, 7 * T), c: Double = cos(a), s: Double = sin(a)
            return [v[0], v[1] * c - v[3] * s, v[2], v[1] * s + v[3] * c]
        case 2, 3, 4: return knots[k - 2].at(T)
        case 5:                                                          // 太さは アナ極（t ＝ 0）とカタ極（t ＝ 1/16）でちょうど 0、反対側で 90° を少しこえる
            let h: Double = .pi / 16, a: Double = .pi / 4 * (1 - cos(T - h) / cos(h))
            return torusPoint(a, 8 * T, 11 * T)
        default: return nil
        }
    }
    /// カタ極を通る所（1 周を 1 として）
    static func wildKata(_ k: Int) -> Double { k == 1 ? 0.5 : k == 5 ? 1.0 / 16 : knots[k - 2].kata / (2 * .pi) }
    /// 技の道の点の t：アナ → カタ、カタ → アナ をそれぞれ等分（カタ極がちょうど点になるように）
    static func wildTs(_ k: Int) -> [Double] {
        if k == 0 { return (0..<64).map { Double($0) / 64 } }
        if k == wild.count { return (0..<8).map { Double($0) / 8 } }
        let n = [0, 56, 48, 60, 64, 64][k], kt: Double = wildKata(k)
        let nk = max(1, Int((Double(n) * kt).rounded()))
        return (0..<n).map { i in
            if i == nk { return kt }
            return i < nk ? kt * Double(i) / Double(nk) : kt + (1 - kt) * Double(i - nk) / Double(n - nk)
        }
    }
    /// 技の道の点（最大 64 点）。名前のある点だけチェックポイント（チャイムが鳴る）。間の点は「寄り道」
    static func wildPoints(_ k: Int) -> [RoutePoint] {
        var pts: [RoutePoint] = []
        if k == 0 {                                                      // 極（8 つごと）と、宙返りのてっぺん（極と極のまん中）に名前
            let order = [0, 2, 4, 6, 1, 3, 5, 7]
            for (i, t) in wildTs(0).enumerated() {
                let po = poles[order[i / 8]]
                if i % 8 == 0 { pts.append(RoutePoint(p: po.1, name: po.0)); continue }
                pts.append(RoutePoint(p: wildCurve(0, t) ?? po.1, name: i % 8 == 4 ? "宙返り " + nums[i / 8] : Renderer.detourName))
            }
            return pts
        }
        if k == wild.count { return Renderer.tourPoints(show: false) }   // 極めぐり（極を踏む）
        let ts = wildTs(k), n = ts.count, parts = [1, 7, 3, 4, 5, 8][k], word = ["", "ひねり ", "葉 ", "葉 ", "葉 ", "ドーナツ "][k]
        let nk = ts.firstIndex(of: wildKata(k)) ?? 0                     // カタ極の点の番号
        let marks = Set((1..<parts).map { Int((Double(n) * Double($0) / Double(parts)).rounded()) })
        var c = 0
        for i in 0..<n {
            guard let p = wildCurve(k, ts[i]) else { continue }
            var name = Renderer.detourName
            if i == 0 { name = "アナ極" } else if i == nk { name = "カタ極" }
            else if marks.contains(i) { name = word + nums[c]; c += 1 }
            pts.append(RoutePoint(p: i == 0 ? poles[0].1 : i == nk ? poles[1].1 : p, name: name))
        }
        return pts
    }
    /// 道の点が、式のある道（技の 6 本と極めぐり）とぴったり同じなら、その番号と各点の t。途中の点から始まる並び（「歩く」で今いる所から）でもよい。
    ///   点を足したり消したりした道は nil（ふつうの素通りで結ぶ）
    static func wildMatch(_ P: [V4]) -> (k: Int, ts: [Double])? {
        func a4(_ a: [Double]) -> V4 { V4(a[0], a[1], a[2], a[3]) }
        for k in 0...wild.count {
            let W: [V4] = wildPoints(k).map { a4($0.p) }, n = W.count
            guard n == P.count, let o = W.firstIndex(where: { simd_length($0 - P[0]) < 1e-6 }) else { continue }
            var same = true
            for i in 0..<n { let d: V4 = W[(i + o) % n] - P[i]; if simd_length(d) > 1e-6 { same = false; break } }
            guard same else { continue }
            let ts: [Double] = wildTs(k), tail: [Double] = ts[..<o].map { $0 + 1.0 }
            return (k, Array(ts[o...]) + tail)
        }
        return nil
    }
    @discardableResult func addWild(_ k: Int) -> CustomRoute {
        let name = Self.wild[k].0
        var rt = CustomRoute(name: name, pts: Self.wildPoints(k), flow: true)
        if let i = routes.firstIndex(where: { $0.name == name }) { rt.id = routes[i].id; routes[i] = rt } else { routes.append(rt) }
        sel = rt.id
        return rt
    }
    /// アナからの向き：方位 0 ＝東（+x）、90 ＝北（+y）、仰角 90 ＝天（+z）、−90 ＝地（−z）。アナ極の体の向きと同じ決まり（度）
    static func dirPoint(az: Double, el: Double) -> [Double] {
        let a = az * .pi / 180, e = el * .pi / 180
        func r(_ v: Double) -> Double { abs(v) < 1e-9 ? 0 : v }
        return [r(cos(e) * cos(a)), r(cos(e) * sin(a)), r(sin(e)), 0]
    }
    /// アナ → その向きの点 → カタ → 反対の点 の大円の新しい道を作って選ぶ（同じ名前の道は作り直す）。4 点とも 1 つの大円の上
    @discardableResult func addDirection(az: Double, el: Double) -> CustomRoute {
        let d = Self.dirPoint(az: az, el: el), o = d.map { $0 == 0 ? 0 : -$0 }
        func label(_ p: [Double]) -> String {
            Self.poles.first { $0.1 == p }?.0 ?? String(format: "(%.2f, %.2f, %.2f, 0)", p[0], p[1], p[2])
        }
        let pts = [RoutePoint(p: [0, 0, 0, 1], name: "アナ極"), RoutePoint(p: d, name: label(d)), RoutePoint(p: [0, 0, 0, -1], name: "カタ極"), RoutePoint(p: o, name: label(o))]
        let name = abs(el) >= 90 ? String(format: "向き 仰角 %.0f°", el) : String(format: "向き 方位 %.0f°・仰角 %.0f°", az, el)
        var rt = CustomRoute(name: name, pts: pts)
        if let i = routes.firstIndex(where: { $0.name == name }) { rt.id = routes[i].id; routes[i] = rt } else { routes.append(rt) }
        sel = rt.id
        return rt
    }
    /// ランダムな点 n 個の新しい道を作って選ぶ
    @discardableResult func addRandom(_ n: Int) -> CustomRoute {
        let n = max(1, min(RouteStore.maxPts, n))
        var k = 1; while routes.contains(where: { $0.name == "ランダム \(k)" }) { k += 1 }
        let r = CustomRoute(name: "ランダム \(k)", pts: (0..<n).map { j in RoutePoint(p: RouteStore.randomPoint(), name: "ランダム \(RouteStore.nums[j])") })
        routes.append(r); sel = r.id
        return r
    }
    func append(_ p: [Double], _ name: String) {
        guard let i = index, routes[i].pts.count < RouteStore.maxPts else { return }
        routes[i].pts.append(RoutePoint(p: p, name: name))
    }
}

/// 座標の入力（ウェブ版の gtFix・gtSet・gtParse と同じ考え）。軸の番号は 0 x・1 y・2 z・3 w
struct CoordInput {
    var v: [Double] = [0.5, 0.5, 0.5, 0.5]
    var e: [Double?] = [nil, nil, nil, nil]   // 入れた数（そのまま覚えておく。幅が広がれば戻る）
    var ord: [Int] = []                        // 入れた順（古い → 新しい、3 つまで）
    var sg: [Double] = [1, 1, 1, 1]           // まだ入れていない軸の符号
    var lim: [Double] = [1, 1, 1, 1], rank: [Int] = [0, 0, 0, 0], free: [Int] = [0, 1, 2, 3], rr = 1.0
    var R = 1.0                                // 半径（R の世界。x² ＋ y² ＋ z² ＋ w² ＝ R²）
    /// 新しい順に残りの半径に丸め、まだ入れていない軸は残りを等しく分け合う
    mutating func fix() {
        var rem = R * R; rank = [0, 0, 0, 0]
        for (k, a) in ord.reversed().enumerated() {
            let r = max(0, rem).squareRoot(); lim[a] = r; rank[a] = k + 1
            v[a] = max(-r, min(r, e[a] ?? v[a])); rem -= v[a] * v[a]
        }
        free = (0..<4).filter { !ord.contains($0) }; rr = max(0, rem).squareRoot()
        for a in free { lim[a] = rr; v[a] = (sg[a] < 0 ? -1 : 1) * rr / Double(free.count).squareRoot() }
    }
    /// 軸 a に val を入れる（いちばん優先に。4 つ目なら、いちばん前に入れた軸が外れて自動の側へ）
    mutating func set(_ a: Int, _ val: Double) {
        ord.removeAll { $0 == a }; ord.append(a); v[a] = val; e[a] = val; sg[a] = val < 0 ? -1 : 1
        if ord.count > 3 { let old = ord.removeFirst(); sg[old] = v[old] < 0 ? -1 : 1; e[old] = nil }
        fix()
    }
    mutating func reset() { let r0 = R; self = CoordInput(); R = r0; v = v.map { $0 * r0 }; fix() }
    /// 半径を変える（入れた数は 同じ割合のまま）
    mutating func setR(_ r: Double) {
        guard abs(r - R) > 1e-9, r > 0 else { return }
        let k = r / R; R = r; v = v.map { $0 * k }; e = e.map { $0.map { $0 * k } }; fix()
    }
    /// 単位の点 p（長さ 1）を、半径 R の座標で入れる（x → y → z の順。w は自動で、符号は p のまま）
    mutating func setUnit(_ p: [Double]) { reset(); sg[3] = p[3] < 0 ? -1 : 1; set(0, p[0] * R); set(1, p[1] * R); set(2, p[2] * R) }
    /// ランダムな点（超球面の上に むらなく。小数 2 桁に丸めて、w は自動で合わせる）
    mutating func setRandom() {
        let q = RouteStore.randomPoint()
        reset(); sg[3] = q[3] < 0 ? -1 : 1
        for a in 0..<3 { set(a, (q[a] * R * 100).rounded() / 100) }
    }
    /// 今いる所（x → y → z の順に入れて、w は自動）
    mutating func setHere(_ p: V4) { reset(); sg[3] = p.w < 0 ? -1 : 1; set(0, p.x); set(1, p.y); set(2, p.z) }
    /// 1 → 1、5 → 0.5、34 → 0.34、-5 → −0.5（小数点なしは桁の数だけ 10 で割る。小数点があればそのまま）。全角も読む
    ///   simple ＝ false（簡易入力オフ）：書いたとおりの数（1 より大きい数は 1 に丸める）
    static func parse(_ str: String, simple: Bool = true) -> Double? {
        var t = str.trimmingCharacters(in: .whitespaces).applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? str
        t = t.replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "ー", with: "-").replacingOccurrences(of: "。", with: ".").replacingOccurrences(of: "＋", with: "+")
        if t.contains(".") || !simple { return Double(t) }
        let neg = t.hasPrefix("-"), digits = t.trimmingCharacters(in: CharacterSet(charactersIn: "+-"))
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber), let n = Double(digits) else { return nil }
        let v = digits == "1" ? 1 : n / pow(10, Double(digits.count))
        return neg ? -v : v
    }
    var point: [Double] { let l = (v.map { $0 * $0 }.reduce(0, +)).squareRoot(); return l > 1e-9 ? v.map { $0 / l } : [0, 0, 0, 1] }
    /// 点 p（長さ 1）から 方位・仰角の赤道の点 d（アナからの向きと同じ決まり）へ向かう大円の、p での進む向き。p が ±d の時は アナ（または x）の方へ
    static func headTo(_ p: [Double], az: Double, el: Double) -> [Double] {
        let d = RouteStore.dirPoint(az: az, el: el)
        for t in [d, [0, 0, 0, 1], [1, 0, 0, 0], [0, 1, 0, 0]] {
            let k = zip(p, t).map { $0 * $1 }.reduce(0, +)
            let f = (0..<4).map { t[$0] - p[$0] * k }, l = (f.map { $0 * $0 }.reduce(0, +)).squareRoot()
            if l > 1e-4 { return f.map { $0 / l } }
        }
        return [1, 0, 0, 0]
    }
}

/// 座標の欄（自分の道の「座標を入れる」と同じ考え。超球の窓の大円・さんぽの「座標から出発」で使う）。compact は 1 行に 4 つ
struct CoordEntry: View {
    @Binding var ci: CoordInput
    var compact = false
    @State private var texts = ["", "", "", ""]
    @FocusState private var focus: Int?
    @AppStorage("s3walk.coord.simple") private var simple = true
    func commit(_ a: Int) { if let v = CoordInput.parse(texts[a], simple: simple) { ci.set(a, max(-ci.R, min(ci.R, v))) } }
    func syncTexts() { for a in 0..<4 where focus != a { texts[a] = CustomRoutePanel.num(ci.v[a]) } }
    func field(_ a: Int) -> some View {
        TextField("", text: $texts[a]).textFieldStyle(.roundedBorder).frame(width: 56).focused($focus, equals: a)
            #if os(iOS)
            .keyboardType(.numbersAndPunctuation)
            #endif
            .onSubmit { commit(a); focus = nil; syncTexts() }
            .overlay(alignment: .bottomTrailing) {
                if focus == a, let v = CoordInput.parse(texts[a], simple: simple), String(format: "%g", v) != texts[a].trimmingCharacters(in: .whitespaces) {
                    Text(String(format: "→ %g", max(-ci.R, min(ci.R, v)))).font(.system(size: 10, weight: .bold)).foregroundStyle(CustomRoutePanel.marker)
                        .padding(.horizontal, 4).background(Space.panel.opacity(0.95), in: Capsule()).offset(y: 14).fixedSize().allowsHitTesting(false)
                }
            }
    }
    func label(_ a: Int) -> some View {
        Text(CustomRoutePanel.axisNames[a]).font(.system(size: 13, weight: .bold, design: .serif)).italic().foregroundStyle(CustomRoutePanel.axisColors[a]).frame(width: 12)
    }
    func note(_ a: Int) -> String {
        ci.rank[a] > 0 ? (ci.rank[a] == 1 ? "最新" : RouteStore.nums[ci.rank[a] - 1]) : ci.free.count == 1 ? "自動" : "分け合う"
    }
    var body: some View {
        Group {
            if compact {
                HStack(spacing: 4) {
                    ForEach(0..<4, id: \.self) { a in
                        label(a); field(a).help("簡易入力：4 → 0.4、45 → 0.45、-5 → −0.5（小数点を打てば そのまま）。最後に入れた数がいちばん優先、まだ入れていない軸は 2 乗の和が R² になるよう自動（今：\(note(a))）")
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(0..<4, id: \.self) { a in
                        HStack(spacing: 6) {
                            label(a)
                            Slider(value: Binding(get: { ci.v[a] }, set: { ci.set(a, ($0 * 100).rounded() / 100); syncTexts() }), in: -ci.R...ci.R)
                            field(a)
                            Text(note(a)).font(.system(size: 10)).foregroundStyle(ci.rank[a] > 0 ? Space.sky : Space.slate).frame(width: 44, alignment: .leading)
                        }
                    }
                }
            }
        }
        .onAppear { ci.fix(); syncTexts() }
        .onChange(of: focus) { old, _ in if let a = old { commit(a); syncTexts() } }
        .onChange(of: ci.v) { _, _ in syncTexts() }
    }
}

// ---- 歩く ----
/// 自分の道の進み具合
struct CRWalk {
    var pts: [V4] = [], names: [String] = [], title = ""
    var routeID: UUID? = nil               // 歩いている道（パネルで、今向かっている点を光らせる）
    var lapAt = -1                         // 最後に巡る場所（pts の番号。寄り道は除く）。ここを過ぎたら 1 周
    var lapBreaks: [Int] = []              // セットの道の切れ目（pts の番号）。周と同じように区切って、チャイムを鳴らす
    var src: [Int] = []                    // pts の点が、道の何番目の点か（続けて同じ点を 1 つにまとめた分ずれる）
    /// 今向かっている点（pts の番号）。ターンの途中は、もう次の点へ向かっている
    var heading: Int { run?.nt ?? to }
    var once = false                       // 1 点：着いたら止まる
    var to = 0                             // 今の道の行き先（pts の番号）
    var P = V4(0, 0, 0, 1), b = V4(1, 0, 0, 0), len = 0.0, s = 0.0
    var flowIn: TurnTable? = nil           // 素通り：今いる所から ① への入り
    var flow: TurnTable? = nil             // 素通り：全部の点を通って ① に戻る曲線（ぐるぐる回る）
    var flowMarks: [Double] = []           // 素通り：曲線の上で、② ③ … ① を通る所（道のり）
    var flowS = 0.0, flowPassed = -1
    var run: CRTurn? = nil, plan: CRTurn? = nil   // plan：次の点でのターン（道の終わりの手前で 1 回だけ作る）
    // 飛び回る道：歩きながら、少し先の点をその場で選んで、なめらかな曲線でつないでいく（終わりなし）。
    //   点は決まった乱数（roamSeed）で選ぶので、予定の道（先をこっそり歩いて調べる）と本当に歩く道が同じになる
    var roam = false
    var roamSeed: UInt64 = 0x9E3779B97F4A7C15
    var roamSeg: TurnTable? = nil, roamS = 0.0              // 今の区間（前の点 → 次の点）と、その中の道のり
    var roamP = V4(0, 0, 0, 1), roamT = V4(1, 0, 0, 0)      // 今の区間の始まりの点と向き
    var roamQ = V4(0, 0, 0, 1), roamQT = V4(1, 0, 0, 0)     // 次の点と、そこを通る向き
    var roamR = V4(0, 0, 0, 1)                               // その次の点（次の点を通る向きを決めるのに使う）
    var roamN = 0                                            // 選んだ点の数
}
/// 点でのターン 1 回
struct CRTurn {
    // 初めの値のあるものとないものを 1 行に混ぜると、Xcode のデバッグのビルドで初期化子が作れないので分ける
    var f = 0.0
    var h: TurnTable, Q: V4, E: [Vn], sharp: Bool, L: Double, nb: V4, nlen: Double, nt: Int, th: Double
    var pv: (t: Double, len: Double, A: V4, B: V4, th: Double, F: Walker)? = nil, pvDone = false
    var long = false                       // 次の道は、まっすぐ回る長い弧（ループ）
    var bulb = false                       // 電球の形の U ターン
}

extension TurnGeo {
    /// 電球の形の U ターン（平らな地図の上）：着く向き [1, 0, 0] で点（原点）まで来て、そのまま進みながら −α 曲がり、反対へ θ ＋ 2α 回り、−α 曲がると、
    ///   ちょうど点に戻って、出る向き u（着く向きから θ）で出ていく。α は点に戻るように数値で探す（θ ＝ 180° なら 60°）。半径 rho、入る・出るまっすぐの長さ L
    static func bulb(_ u: Vn, side: Vn, L: Double, rho: Double) -> TurnTable {
        let th = acos(max(-1, min(1, u[0])))
        var n = [0.0, u[1], u[2]]; var nl = (n[1] * n[1] + n[2] * n[2]).squareRoot()
        if nl < 1e-6 { n = [0, side[1], side[2]]; nl = (n[1] * n[1] + n[2] * n[2]).squareRoot(); if nl < 1e-6 { n = [0, 1, 0]; nl = 1 } }
        n = n.map { $0 / nl }
        func arcs(_ al: Double, _ k: Int) -> [(Double, Double)] {        // 原点から、電球の形の点の並び（x：着く向き・y：n の向き）
            var x = 0.0, y = 0.0, h = 0.0, out: [(Double, Double)] = []
            for ang in [-al, th + 2 * al, -al] {
                let m = max(2, Int(Double(k) * abs(ang) / Double.pi)), d = ang / Double(m)
                for _ in 0..<m { h += d / 2; x += rho * abs(d) * cos(h); y += rho * abs(d) * sin(h); h += d / 2; out.append((x, y)) }
            }
            return out
        }
        var best = (Double.pi / 3, Double.infinity)
        for i in 0...400 {                                               // 40°〜100° で、点にいちばん近く戻る α
            let al = (40 + Double(i) * 0.15) * Double.pi / 180, e = arcs(al, 120).last!
            let r = (e.0 * e.0 + e.1 * e.1).squareRoot(); if r < best.1 { best = (al, r) }
        }
        var pts: [Vn] = []
        for i in 0...20 { let x = -L + L * Double(i) / 20; pts.append([x, 0, 0]) }
        for (x, y) in arcs(best.0, 240) { pts.append([x + n[0] * y, n[1] * y, n[2] * y]) }
        for i in 1...20 { let s = L * Double(i) / 20; pts.append(u.map { $0 * s }) }
        return table(pts)
    }
}

private func vn(_ v: V4) -> Vn { [v.x, v.y, v.z, v.w] }
private func v4(_ a: Vn) -> V4 { V4(a[0], a[1], a[2], a[3]) }
private func clamp1(_ x: Double) -> Double { max(-1, min(1, x)) }

extension Renderer {
    /// 自分の道を歩き始める（今いる所から ① へ）
    /// 極めぐり「極を踏む」の名前（歩いている道がこれかどうかを見分ける）
    static let tourFlowTitle = "極めぐり"
    /// 今、極めぐりを歩いているか（ふつうの極めぐり・極を踏む極めぐり）
    var tourActive: Bool { pathMode == .tour || (pathMode == .custom && cr.title == Renderer.tourFlowTitle) }
    /// 極めぐり「極を踏む」：アナ極から、となりの極を順に（アナ → 東 → 北 → 天 → カタ → 西 → 南 → 地）ちょうど通る滑らかな曲線で巡回
    ///   show：ショー（極と極の間に寄り道の点をはさむ。寄り道は、行く 2 つの軸とは別の軸の向きへ、毎回軸を変え、左右も交互に＝くねっと S 字）。
    ///   寄り道の点はチェックポイントにしない（チェックと周回は極で数える）
    func startTourFlow(show: Bool = false) {
        resetNorth()
        startCustom(CustomRoute(name: Renderer.tourFlowTitle, pts: Renderer.tourPoints(show: show)), flow: true, checkpoints: !show)
        say?(show ? "極めぐり（ショー）：極と極の間でくねっと寄り道しながら、8 つの極をぴったり踏んで巡回"
                  : "極めぐり（極を踏む）：8 つの極を、前もって回り込みながらぴったり踏んで、止まらずに巡回")
    }
    /// 極めぐりの点の並び（アナ極から。show は寄り道つき）
    static func tourPoints(show: Bool) -> [RoutePoint] {
        let order = [0, 2, 4, 6, 1, 3, 5, 7]
        var pts: [RoutePoint] = []
        func ax(_ k: Int) -> Int { k / 2 == 0 ? 3 : k / 2 == 1 ? 0 : k / 2 == 2 ? 1 : 2 }   // 極の番号 → 軸（アナ・カタ w、東・西 x、北・南 y、天・地 z）
        for (i, k) in order.enumerated() {
            let q = RouteStore.poles[k].1
            pts.append(RoutePoint(p: q, name: RouteStore.poles[k].0))
            if show {
                let k2 = order[(i + 1) % order.count], q2 = RouteStore.poles[k2].1
                let used = [ax(k), ax(k2)], others = (0..<4).filter { !used.contains($0) }
                let side = others[i % others.count], sgn = i % 2 == 0 ? 1.0 : -1.0, o = 0.5
                let rt2: Double = 2.0.squareRoot(), co: Double = cos(o)
                var m: [Double] = (0..<4).map { (i: Int) -> Double in (q[i] + q2[i]) / rt2 * co }
                m[side] += sgn * sin(o)
                let l = (m.map { $0 * $0 }.reduce(0, +)).squareRoot()
                pts.append(RoutePoint(p: m.map { $0 / l }, name: Renderer.detourName))
            }
        }
        return pts
    }
    static let detourName = "寄り道"
    /// 道の設定に入っている道：最後に歩き始めた自分の道（極めぐりの極を踏む・ショーも）、なければパネルで選んでいる自分の道
    private func routeSetting() -> CustomRoute? {
        if let r = lastRoute { return r }
        guard lastMode == .none, let id = RouteStore.shared.sel else { return nil }
        return RouteStore.shared.routes.first { $0.id == id && !$0.pts.isEmpty }
    }
    /// 道の設定の道（保存の元にする。素通りで歩いていた道は、素通りのまま覚える）
    var savableRoute: CustomRoute? {
        if pathMode == .none, let g = gcRide {                          // 大円・小円で走っている時：その円を道に（進んでいる向きの順に）
            let p: V4 = cam.w.p, loc = g.locate(p)
            if loc.off < 0.02 {
                let dir: Double = dot4(g.tangent(loc.t), cam.lookFrame().L) >= 0 ? 1 : -1
                let name: String = g.isGreat ? String(format: "大円（(%.2f, %.2f, %.2f, %.2f) から）", p.x, p.y, p.z, p.w)
                                             : String(format: "小円 ×%.2f（(%.2f, %.2f, %.2f, %.2f) から）", g.rho, p.x, p.y, p.z, p.w)
                return Renderer.ringRoute(g, from: loc.t, dir: dir, name: name)
            }
        }
        guard var r = lastRoute ?? routeSetting(), !r.pts.isEmpty else { return nil }; if lastFlow { r.flow = true }; return r }
    /// 円（大円・小円）を道にする：大円は 90° おきの 4 点、小円は 22.5° おきの 16 点。最後に ① へ戻る点を足して 1 周（素通りで歩く）
    static func ringRoute(_ g: RingS3, from t0: Double, dir: Double, name: String) -> CustomRoute {
        let n: Int = g.isGreat ? 4 : 16
        var pts: [RoutePoint] = []
        for i in 0...n {
            let t: Double = t0 + dir * Double(i % n) / Double(n) * 2 * .pi
            let p: V4 = nrm(g.point(t))
            pts.append(RoutePoint(p: [p.x, p.y, p.z, p.w], name: RouteStore.nums[i % n]))
        }
        return CustomRoute(name: name, pts: pts, flow: true)
    }
    /// 保存した道を道の設定に入れる（歩き出すのは「歩く」「最初から」で）
    func pickRoute(_ rt: CustomRoute) { lastMode = .custom; lastRoute = rt; lastFlow = false; lastChk = true }
    /// 歩く：道の設定に入っている道を、今いる所から作り直して歩く。3 点以上の道は、いちばん近い点（通り過ぎていたら次の点）を ① にして順番どおりに続ける。
    ///   決まった道（螺旋・回る輪など）はアナ極からの形しかないので、その時だけアナ極から。道がなければ、ただ歩く
    func walkFromHere() {
        roaming = false
        if roamPicked { startRoam(); return }
        if let rt = routeSetting() {
            var r2 = rt, pts = rt.pts.filter { $0.p.count == 4 }
            if pts.count >= 3 {
                let here = cam.w.p, ds = pts.map { dot4(nrm(V4($0.p[0], $0.p[1], $0.p[2], $0.p[3])), here) }
                var k = ds.indices.max { ds[$0] < ds[$1] } ?? 0
                let q = nrm(V4(pts[k].p[0], pts[k].p[1], pts[k].p[2], pts[k].p[3]))
                if dot4(q - here, cam.lookFrame().L) < 0 { k = (k + 1) % pts.count }
                pts = Array(pts[k...] + pts[..<k]); r2.pts = pts
            }
            pathSpeed = max(0.1, set.routeStart)
            let f = lastFlow, c = lastChk
            startCustom(r2, flow: f, checkpoints: c); lastRoute = rt
        } else if lastMode != .none { startPath(lastMode) }
        else { pathMode = .none; walking = true }
    }
    /// 最初から：道の設定に入っている道を、① から走り直す（跡と周回も初めから）
    func restartRoute() {
        if roamPicked { resetNorth(); startRoam(); return }
        if let rt = routeSetting() {
            resetNorth()
            if let q = rt.pts.first(where: { $0.p.count == 4 }) { let p = nrm(V4(q.p[0], q.p[1], q.p[2], q.p[3])); if dot4(p, cam.w.p) < 1 - 1e-9 { cam.w.p = p; orthoFrame(&cam.w); orthoW2() } }
            pathSpeed = max(0.1, set.routeStart)
            let f = lastFlow, c = lastChk
            startCustom(rt, flow: f, checkpoints: c)
        } else if lastMode != .none { startPath(lastMode) }
        else { resetNorth(); walking = true }
    }
    /// 停止：道も自走も止める。道の設定は残るので、「歩く」でその場から続けられる
    func stopWalking() { pathMode = .none; walking = false; roaming = false }
    /// 道の ① に立って、② の方を向く（大円のプリセット：アナ極から歩いて行く分の余計な跡を作らず、輪の上だけを回る）。
    ///   跡・周回はアナ極に戻した時と同じく まっさらに（目印は残す）。体の上は z（天）を残し、なければ y・w・x の順に
    func resetOnRoute(_ route: CustomRoute) {
        resetNorth()
        let pts = route.pts.filter { $0.p.count == 4 }.map { nrm(V4($0.p[0], $0.p[1], $0.p[2], $0.p[3])) }
        guard let A = pts.first else { return }
        guard let B = pts.dropFirst().first(where: { dot4($0, A) < cos(0.002) }) else { return }
        var f = B - A * dot4(B, A)
        if simd_length(f) < 1e-6 {                                     // ② が ① のちょうど反対側：今の前（x）から
            f = V4(1, 0, 0, 0) - A * A.x; if simd_length(f) < 1e-6 { f = V4(0, 1, 0, 0) - A * A.y }
        }
        f = nrm(f)
        func cut(_ v: V4, _ o: [V4]) -> V4 { var t = v; for e in o { t -= e * dot4(t, e) }; return t }
        let cands: [V4] = [V4(0, 0, 1, 0), V4(0, 1, 0, 0), V4(0, 0, 0, 1), V4(1, 0, 0, 0)]
        let u = nrm(cands.map { cut($0, [A, f]) }.first { simd_length($0) > 0.3 } ?? cut(V4(0, 0, 1, 0), [A, f]))
        var r = nrm(cands.map { cut($0, [A, f, u]) }.max { simd_length($0) < simd_length($1) }!)
        if simd_double4x4(rows: [r, u, f, A]).determinant < 0 { r = -r }  // アナ極の体（右 y・上 z・前 x）と同じ向きの組
        cam.w = Walker(p: A, r: r, u: u, f: f); orthoFrame(&cam.w); cam.az = 0; cam.el = 0
    }
    func startCustom(_ route: CustomRoute, flow: Bool = false, checkpoints: Bool = true) {
        lastMode = .custom; lastRoute = route; lastFlow = flow; lastChk = checkpoints
        var pts: [V4] = [], names: [String] = [], src: [Int] = []
        for (k, q) in route.pts.enumerated() where q.p.count == 4 {
            let p = nrm(V4(q.p[0], q.p[1], q.p[2], q.p[3]))
            if let last = pts.last, dot4(last, p) > cos(0.002) { continue }   // 続けて同じ点は 1 つに
            pts.append(p); names.append(q.name); src.append(k)
        }
        if pts.count > 1, dot4(pts[0], pts[pts.count - 1]) > cos(0.002) { pts.removeLast(); names.removeLast(); src.removeLast() }   // 最後が ① と同じなら、巡回で ① に戻る
        guard !pts.isEmpty else { say?("点を 1 つ以上入れてください（極のボタンか、座標を入れて「この点を足す」）"); return }
        pathSpeed = max(0.1, set.routeStart); pathMode = .custom   // 出発の速さ（パネルの「出発の速さ」）
        railCache.key = ""                                             // 同じ道でも、始める所と向きで形が変わる（反対側の 2 点の大円など）
        cr = CRWalk(pts: pts, names: names, title: route.name, once: pts.count == 1)
        cr.routeID = route.id; cr.src = src
        cr.lapAt = pts.count >= 2 ? (names.lastIndex { $0 != Renderer.detourName } ?? pts.count - 1) : -1
        cr.lapBreaks = (route.breaks ?? []).compactMap { src.firstIndex(of: $0) }
        journey.lapByRoute = pts.count >= 2
        // 道の点をチェックポイントに（極・目印と同じ所は、そちらで数えるので除く）。周回は道の点で数える（2 つ以上の時）
        var cp: [V4] = [], cn: [String] = []
        for (k, p) in pts.enumerated() where names[k] != Renderer.detourName && !FIXED.contains(where: { dot4($0.c, p) > cos(0.002) }) && !journey.marks.contains(where: { dot4($0, p) > cos(0.002) }) { cp.append(p); cn.append(names[k]) }
        if !checkpoints { cp = []; cn = [] }
        journey.routePts = cp; journey.routeNames = cn; journey.routeHit = []; journey.enteredRoute = []
        journey.lapPoles = FIXED.indices.filter { k in pts.contains { dot4(FIXED[k].c, $0) > cos(0.002) } }   // 道が通る極（極だけの道も、これを全部通って 1 周）
        if (set.routeFlow || flow || route.flow == true) && pts.count >= 2 { startFlow(); return }
        let dist = acos(clamp1(dot4(cam.w.p, pts[0])))
        if dist < 0.003 {
            if cr.once { pathMode = .none; say?("もう \(names[0]) にいる"); return }
            setLeg(from: pts[0], to: 1, arrival: cam.lookFrame().L)
        } else { setLeg(from: cam.w.p, to: 0, arrival: cam.lookFrame().L) }
        let n = pts.count
        say?("自分の道「\(route.name)」：" + (n == 1 ? "\(names[0]) へ行って止まる" : n == 2 ? (set.routeSmart ? "\(names[0]) と \(names[1]) を通る大円をぐるっと回る（ループ）" : "\(names[0]) と \(names[1]) を往復") : "\(n) 点を ①→…→\(RouteStore.nums[(n - 1) % 16])→① と巡回") + "（" + (set.turnSharp ? "直角" : "スムーズ") + "）")
    }
    // ---- 素通り ----
    /// 点 P での、向き d（P に直交）を P に接する向きにそろえる
    private func tang(_ P: V4, _ d: V4) -> V4 { let t = d - P * dot4(d, P); return simd_length(t) > 1e-9 ? nrm(t) : t }
    /// P から Q へ向かう大円の向き（ちょうど反対側なら nil）
    private func toward(_ P: V4, _ Q: V4) -> V4? { let t = Q - P * dot4(Q, P); return simd_length(t) > 1e-6 ? nrm(t) : nil }
    /// 球面の上の大円の補間（slerp）：a から b へ割合 t
    private func slerp(_ a: V4, _ b: V4, _ t: Double) -> V4 {
        let w = acos(clamp1(dot4(a, b))); if w < 1e-7 { return a }
        if Double.pi - w < 1e-6 { let tg: V4 = tang(a, V4(0.1, 0.2, 0.3, 0.4)); return nrm(lerpV(a, b, t) + tg * 1e-3) }
        return (a * sin((1 - t) * w) + b * sin(t * w)) / sin(w)
    }
    /// 球面の上のなめらかな曲線：P0（向き T0）から P1（向き T1）へ。球面の上のベジェ曲線（制御点を大円で動かし、大円の補間で組み立てる）。点の並び（P0 は入れない）
    ///   向きの大きさ m：ふつうは区間の角 θ。点での向きが区間の向きと大きくずれる時（引き返す点・短い区間）は大きくして、手前から大きく回り込む（急に曲がらない）
    private func hermite(_ P0: V4, _ T0: V4, _ P1: V4, _ T1: V4) -> [Vn] {
        let th = acos(clamp1(dot4(P0, P1)))
        let c0 = toward(P0, P1), c1 = toward(P1, P0).map { -$0 }
        let dev0 = c0.map { acos(clamp1(dot4($0, T0))) } ?? 0, dev1 = c1.map { acos(clamp1(dot4($0, T1))) } ?? 0
        // 制御点の離れ h は区間の 4 割まで（越えると制御点が行き先を通り越して、曲線にとがりができる）
        let m = max(th, 0.05) + 0.45 * (dev0 + dev1), h = min(m / 3, 0.4 * th, 1.2)
        let B0 = P0, B1 = nrm(cosSin(P0, T0, h)), B2 = nrm(cosSin(P1, -T1, h)), B3 = P1
        let k = max(24, Int((th + m) / 0.004))
        return (1...k).map { i in
            let t = Double(i) / Double(k)
            let a = slerp(B0, B1, t), b = slerp(B1, B2, t), c = slerp(B2, B3, t)
            let d = slerp(a, b, t), e = slerp(b, c, t)
            return vn(slerp(d, e, t))
        }
    }
    /// 点の間がだいたい同じで、きつい角もない道（極めぐりのショー・小円など）：曲がり方もとぎれずにつながる曲線（3 次スプライン）で、全部の点を通って閉じる。
    ///   点の間がばらばらの道・急な角のある道は nil（ふくらみすぎないように、これまでの曲線で結ぶ）
    private static func evenSpline(_ P: [V4]) -> (TurnTable, [Double], [V4])? {
        let n = P.count; guard n >= 6 else { return nil }
        func ang(_ a: V4, _ b: V4) -> Double { acos(clamp1(dot4(a, b))) }
        let h: [Double] = (0..<n).map { ang(P[$0], P[($0 + 1) % n]) }
        guard let lo = h.min(), let hi = h.max(), lo > 0.05, hi < 1.7, hi / lo < 1.6 else { return nil }
        for i in 0..<n {
            let a: V4 = P[i] - P[(i + n - 1) % n], b: V4 = P[(i + 1) % n] - P[i]
            if dot4(nrm(a), nrm(b)) < cos(1.75) { return nil }
        }
        var m = [V4](repeating: V4(0, 0, 0, 0), count: n)                 // 各点での速さの向き（隣との釣り合いの式を、くり返して解く）
        for _ in 0..<80 {
            for i in 0..<n {
                let j = (i + n - 1) % n, k = (i + 1) % n, a: Double = 1 / h[j], b: Double = 1 / h[i]
                let d0: V4 = (P[i] - P[j]) * (3 * a * a), d1: V4 = (P[k] - P[i]) * (3 * b * b)
                let rhs: V4 = d0 + d1 - m[j] * a - m[k] * b
                m[i] = rhs / (2 * (a + b))
            }
        }
        var pts: [Vn] = [vn(P[0])], idx: [Int] = []
        for i in 0..<n {
            let k = (i + 1) % n, N = max(24, Int(h[i] / 0.003))
            for q in 1...N {
                let t: Double = Double(q) / Double(N), t2: Double = t * t, t3: Double = t2 * t
                let a: V4 = P[i] * (2 * t3 - 3 * t2 + 1) + P[k] * (3 * t2 - 2 * t3)
                let b: V4 = m[i] * (h[i] * (t3 - 2 * t2 + t)) + m[k] * (h[i] * (t3 - t2))
                pts.append(vn(q == N ? P[k] : nrm(a + b)))
            }
            idx.append(pts.count - 1)
        }
        let tb = TurnGeo.table(pts)
        return (tb, idx.map { tb.cum[$0] }, (0..<n).map { nrm(m[$0] - P[$0] * dot4(m[$0], P[$0])) })
    }
    /// 確かめ用：false にすると、技の道も点をつないだ曲線で歩く（直す前とくらべる）
    static var flowByCurve = true
    /// 素通りの曲線を作って歩き始める：各点の向き＝来る向きと出る向きの平均（ちょうど反対側の点は、もう一方の向きのまま）
    private func startFlow() {
        let P = cr.pts, n = P.count
        var T: [V4] = []
        if n == 2 {                                                    // 2 点：2 点を通る大円（ループ）
            // 向き：② へ向かう大円（② がちょうど反対側なら、今の向きのまままっすぐ）
            let a = tang(P[0], cam.lookFrame().L), t0 = toward(P[0], P[1]) ?? (simd_length(a) > 1e-6 ? a : tang(P[0], V4(1, 0, 0, 0) + V4(0, 1, 0, 0)))
            // 大円 ① → ② → ① を 1 本の表に（② を通るのは距離 d、① に戻るのは 2π）
            let d = acos(clamp1(dot4(P[0], P[1]))), k = Int(2 * Double.pi / 0.006)
            var pts: [Vn] = [vn(P[0])]
            for i in 1...k { let s = 2 * Double.pi * Double(i) / Double(k); pts.append(vn(cosSin(P[0], t0, s))) }
            cr.flow = TurnGeo.table(pts); cr.flowMarks = [d, 2 * Double.pi]
            T = [t0, nrm(P[0] * -sin(d) + t0 * cos(d))]
        } else if Renderer.flowByCurve, let wm = RouteStore.wildMatch(P) {
            // 技の道：点をつながず、式の曲線そのものを細かくたどる（点のつなぎ目で曲がり方がゆれない）
            func c4(_ t: Double) -> V4 { nrm(v4(RouteStore.wildCurve(wm.k, t) ?? [0, 0, 0, 1])) }
            var pts: [Vn] = [vn(P[0])], idx: [Int] = []
            for i in 0..<n {
                let a: Double = wm.ts[i], b: Double = i + 1 < n ? wm.ts[i + 1] : wm.ts[0] + 1
                let m = max(24, Int(acos(clamp1(dot4(P[i], P[(i + 1) % n]))) / 0.003))
                for j in 1...m { pts.append(vn(c4(a + (b - a) * Double(j) / Double(m)))) }
                idx.append(pts.count - 1)
                T.append(tang(P[i], c4(a + 1e-5) - c4(a - 1e-5)))
            }
            let tb = TurnGeo.table(pts)
            cr.flow = tb; cr.flowMarks = idx.map { tb.cum[$0] }
        } else if Renderer.flowByCurve, cr.lapBreaks.isEmpty, let sp = Self.evenSpline(P) {
            cr.flow = sp.0; cr.flowMarks = sp.1; T = sp.2
        } else {
            for i in 0..<n {
                // 点の向き：来る向き b と出る向き o を、となりの区間の長さで重みをつけて平均（短い区間の向きを重く＝短い区間で急に曲がらない。長さで重みのキャットマル・ロム曲線と同じ考え）
                let o = toward(P[i], P[(i + 1) % n]), b = toward(P[i], P[(i + n - 1) % n]).map { -$0 }
                let Lo = acos(clamp1(dot4(P[i], P[(i + 1) % n]))), Li = acos(clamp1(dot4(P[i], P[(i + n - 1) % n])))
                let oo = o ?? b ?? V4(0, 0, 0, 0), bb = b ?? o ?? V4(0, 0, 0, 0)
                let turn = acos(clamp1(dot4(bb, oo)))
                var t = bb * Lo + oo * Li
                // 引き返すほどの角（120° より大きい）：重みなしの平均に、横へ逃げる向きを足して、ぐるっと回り込んで通る
                //   （長さの重みをつけると、向きが行き先の反対を向いて曲線がとがる。来る・出る向きが一直線でもとがる）
                if turn > 2 * Double.pi / 3 {
                    t = bb + oo
                    var side = tang(P[i], V4(0, 0, 1, 0)); side = side - oo * dot4(side, oo)
                    if simd_length(side) < 1e-6 { side = tang(P[i], V4(0, 1, 0, 0)); side = side - oo * dot4(side, oo) }
                    if simd_length(side) < 1e-6 { side = tang(P[i], V4(1, 0, 0, 0)); side = side - oo * dot4(side, oo) }
                    t += nrm(side) * ((turn - 2 * Double.pi / 3) / (Double.pi / 3))
                }
                if simd_length(t) < 1e-9 { t = oo }
                T.append(nrm(tang(P[i], t)))
            }
            var pts: [Vn] = [vn(P[0])], marks: [Double] = []
            for i in 0..<n {
                pts += hermite(P[i], T[i], P[(i + 1) % n], T[(i + 1) % n])
                marks.append(TurnGeo.table(pts).len)
            }
            cr.flow = TurnGeo.table(pts); cr.flowMarks = marks
        }
        // 今いる所から ① へ：今の向きから ① の向きへ滑らかに（もう ① にいれば、すぐ曲線へ）
        let here = cam.w.p
        if acos(clamp1(dot4(here, P[0]))) > 0.003 {
            var t0 = tang(here, cam.lookFrame().L); if simd_length(t0) < 1e-6 { t0 = toward(here, P[0]) ?? tang(here, V4(1, 0, 0, 0)) }
            cr.flowIn = TurnGeo.table([vn(here)] + hermite(here, t0, P[0], T[0]))
        } else { cr.flowIn = nil }
        cr.flowS = 0; cr.flowPassed = -1; cr.to = 0
        let nm = cr.names
        say?("自分の道「\(cr.title)」：素通り（" + (n == 2 ? "\(nm[0]) と \(nm[1]) を通る大円をぐるっと" : "\(n) 点を全部通る滑らかな曲線で、止まらずに巡回") + "）")
    }
    /// 素通りの曲線に沿って ds 進む
    private func flowStep(_ ds: Double) {
        guard let loop = cr.flow, loop.len > 1e-9 else { pathMode = .none; return }
        cr.flowS += ds
        if let fin = cr.flowIn {
            if cr.flowS < fin.len { crGo(nrm(v4(TurnGeo.at(fin, cr.flowS / fin.len)))); cr.to = 0; return }
            cr.flowS -= fin.len; cr.flowIn = nil; passed(0)
        }
        if cr.flowS >= loop.len { cr.flowS -= loop.len }
        crGo(nrm(v4(TurnGeo.at(loop, cr.flowS / loop.len))))
        let n = cr.pts.count, k = cr.flowMarks.firstIndex { $0 > cr.flowS } ?? (n - 1)   // 次に通る点：曲線の k 本目の終わり＝点 k + 1
        let next = (k + 1) % n
        if next != cr.to { passed(cr.to); cr.to = next }
    }
    private func passed(_ i: Int) {
        guard i != cr.flowPassed else { return }
        cr.flowPassed = i
        if i == cr.lapAt || cr.lapBreaks.contains(i) { lapDone() }
        let n = cr.pts.count, j = (i + 1) % n
        say?("\(RouteStore.nums[i % 16]) \(cr.names[i]) を素通り → \(RouteStore.nums[j % 16]) \(cr.names[j])へ")
    }
    /// 最後の場所を過ぎた：次の周へ
    private func lapDone() {
        journey.endLap(cam.w.p)
        if !cr.lapBreaks.isEmpty { Journey.hitPulse.append((cam.w.p, ProcessInfo.processInfo.systemUptime, -1)) }   // セットの道が切りかわる時はチャイム
        say?("\(journey.lap - 1) 周！ \(journey.lap) 周目へ")
    }
    /// A から B への道（向き b と長さ）。ちょうど反対側（距離 π）へは、どの向きでも着くので、ウェブ版と同じく選ぶ：
    ///   軸と軸のまん中の向き（途中で極を踏まない）のうち、その次の点 T2 と直交するもの（反対側で 90° に曲がれる）で、来た向き a にいちばん近いもの
    private func legDir(_ A: V4, _ B: V4, _ a: V4, next T2: V4?) -> (V4, Double) {
        let c = clamp1(dot4(A, B)), t = B - A * c
        if simd_length(t) > 1e-6 { return (nrm(t), acos(c)) }
        let E = [V4(1, 0, 0, 0), V4(0, 1, 0, 0), V4(0, 0, 1, 0), V4(0, 0, 0, 1)]
        let side: [V4] = T2.map { abs(dot4($0, A)) > 0.5 ? [] : [$0] } ?? []
        let axes = E.filter { e in abs(dot4(e, A)) < 0.5 && side.allSatisfy { abs(dot4(e, $0)) < 0.5 } }
        var cands: [V4] = []
        if axes.count >= 2 { for i in 0..<axes.count { for j in (i + 1)..<axes.count { for si in [1.0, -1.0] { for sj in [1.0, -1.0] { cands.append(axes[i] * si + axes[j] * sj) } } } } }
        else { for e in axes { cands += [e, -e] } }
        cands = cands.map { $0 - A * dot4($0, A) }.filter { simd_length($0) > 1e-6 }.map(nrm)
        let aa = a - A * dot4(a, A)
        guard let best = cands.max(by: { dot4($0, aa) < dot4($1, aa) }) else {
            var d = aa; if simd_length(d) < 1e-6 { d = E[0] - A * A.x; if simd_length(d) < 1e-6 { d = E[1] - A * A.y } }
            return (nrm(d), acos(c))
        }
        return (best, acos(c))
    }
    /// 次の道を選ぶ（つなぎ方「最短」は legDir のまま）。おまかせ：短い弧とまっすぐ回る長い弧を、長さ ＋ 0.3 × 曲がる角² で比べる。
    ///   反対側（どの向きでも π）は来た向きのまま。2 点の道は、曲がる角の小さい方（＝引き返さずにループ）。start：最初の道（今いる所から ①）は短い弧
    private func chooseLeg(_ A: V4, _ B: V4, _ a: V4, next T2: V4?, start: Bool) -> (V4, Double, Bool) {
        guard set.routeSmart else { let (b, l) = legDir(A, B, a, next: T2); return (b, l, false) }
        let c = clamp1(dot4(A, B)), t = B - A * c, aa = a - A * dot4(a, A)
        if simd_length(t) <= 1e-6 {                                  // ちょうど反対側：まっすぐ
            if simd_length(aa) > 1e-6 { return (nrm(aa), acos(c), false) }
            let (b, l) = legDir(A, B, a, next: T2); return (b, l, false)
        }
        let ts = nrm(t), d = acos(c)
        if start || simd_length(aa) < 1e-6 { return (ts, d, false) }
        let an = nrm(aa), thS = acos(clamp1(dot4(an, ts))), thL = Double.pi - thS
        let useLong: Bool
        if cr.pts.count == 2 { useLong = thL < thS - 1e-6 }            // 2 点：引き返さずにループ
        else { useLong = 2 * Double.pi - d + 0.3 * thL * thL < d + 0.3 * thS * thS }
        return useLong ? (-ts, 2 * Double.pi - d, true) : (ts, d, false)
    }
    private func setLeg(from A: V4, to k: Int, arrival a: V4) {
        let (b, len, _) = chooseLeg(A, cr.pts[k], a, next: cr.once ? nil : cr.pts[(k + 1) % cr.pts.count], start: true)
        cr.P = A; cr.b = b; cr.len = len; cr.to = k; cr.s = 0.002; cr.run = nil; cr.plan = nil
    }
    /// qp へ進む（体は進む向きにそろえる＝前を向いたまま曲がる）。S² の仲間は動かさない
    private func crGo(_ qp: V4) {
        let p0 = cam.w.p, s3 = acos(clamp1(dot4(qp, p0))), dr = qp - p0 * dot4(qp, p0)
        guard s3 > 1e-9, simd_length(dr) > 1e-12 else { return }
        let d = nrm(dr)
        moveAlong(&cam.w, d, s3)
        lastDir = d; lastDirT = CACurrentMediaTime()
        cam.w.p = qp
        journey.walked(cam.w.p, s3, footOn: set.foot) { [weak self] m in
            if self?.set.haptics == true { Haptic.milestone() }
            self?.say?(m)
        }
        let dd = nrm(p0 * -sin(s3) + d * cos(s3))
        // 向きを今の点と残りの向きに直交させる。もとの向きが進む向きと平行で何も残らない時（体の右の方へ曲がる時など）は、別の軸から作る
        func g(_ v: V4, _ others: [V4]) -> V4 {
            func cut(_ a: V4) -> V4 { var t = a - qp * dot4(a, qp); for o in others { t -= o * dot4(t, o) }; return t }
            let t = cut(v); if simd_length(t) > 1e-6 { return nrm(t) }
            let e: [V4] = [V4(1, 0, 0, 0), V4(0, 1, 0, 0), V4(0, 0, 1, 0), V4(0, 0, 0, 1)]
            return nrm(e.map(cut).max { simd_length($0) < simd_length($1) } ?? v)
        }
        cam.w.f = dd; cam.w.r = g(cam.w.r, [cam.w.f]); cam.w.u = g(cam.w.u, [cam.w.f, cam.w.r])
        cam.az = 0; cam.el = 0
    }
    /// 今の道の終わり（pts[to]）でのターン
    private func crPlan() -> CRTurn {
        let Q = cosSin(cr.P, cr.b, cr.len), a = nrm(cosSin(cr.b, -cr.P, cr.len))
        let nt = (cr.to + 1) % cr.pts.count
        let (nb, nlen, long) = chooseLeg(Q, cr.pts[nt], a, next: cr.pts[(nt + 1) % cr.pts.count], start: false)
        let E = TurnGeo.basis(vn(Q), vn(a)), u = E.map { e in zip(e, vn(nb)).map(*).reduce(0, +) }, f: Vn = [1, 0, 0]
        let th = acos(clamp1(u[0])) / d2r, back = th > 150
        if back && !set.turnSharp {                                    // スムーズの引き返し：電球の形の U ターン
            let L = max(0.002, min(0.3, cr.len * 0.4, nlen * 0.4)), rho = max(0.01, min(0.12, 0.3 * min(cr.len, nlen)))
            let side = E.map { e in zip(e, vn(cam.w.r)).map(*).reduce(0, +) }   // ちょうど引き返す時は、体の右の側へふくらむ
            var tu = CRTurn(h: TurnGeo.bulb(u, side: side, L: L, rho: rho), Q: Q, E: E, sharp: false, L: L, nb: nb, nlen: nlen, nt: nt, th: th)
            tu.long = long; tu.bulb = true; return tu
        }
        let L = max(0.002, min(0.75, cr.len * 0.45, nlen * 0.45, back ? 0.3 : TurnGeo.hypL(f, u)))
        let sharp = set.turnSharp
        var tu = CRTurn(h: TurnGeo.turn(f, u, L, 240, sharp: sharp), Q: Q, E: E, sharp: sharp, L: L, nb: nb, nlen: nlen, nt: nt, th: th)
        tu.long = long; return tu
    }
    /// 自分の道に沿って ds 進む
    func crStep(_ ds: Double) {
        if cr.roam { roamStep(ds); return }
        guard !cr.pts.isEmpty else { pathMode = .none; return }
        if cr.flow != nil { flowStep(ds); return }
        if var tu = cr.run {
            if var pv = tu.pv {                                        // 直角・引き返し：点で止まって向きを回す
                pv.t = min(1, pv.t + ds / pv.len); let e = pv.t * pv.t * (3 - 2 * pv.t)
                func rot(_ v: V4) -> V4 { let c1 = dot4(v, pv.A), c2 = dot4(v, pv.B), co = cos(pv.th * e) - 1, si = sin(pv.th * e); return v + pv.A * (c1 * co - c2 * si) + pv.B * (c1 * si + c2 * co) }
                cam.w.f = rot(pv.F.f); cam.w.r = rot(pv.F.r); cam.w.u = rot(pv.F.u); orthoFrame(&cam.w); cam.az = 0; cam.el = 0
                if pv.t >= 1 { tu.pv = nil; tu.pvDone = true } else { tu.pv = pv }
                cr.run = tu; return
            }
            let f = min(1, tu.f + ds / max(1e-6, tu.h.len))
            if tu.sharp && !tu.pvDone && f >= 0.5 {
                tu.f = 0.5; crGo(v4(TurnGeo.fromFlat(vn(tu.Q), tu.E, TurnGeo.at(tu.h, 0.5))))
                let nxt = v4(TurnGeo.fromFlat(vn(tu.Q), tu.E, TurnGeo.at(tu.h, 0.52))), p = cam.w.p
                let t = nrm(nxt - p * dot4(nxt, p)), A = cam.w.f, B0 = t - A * dot4(t, A), bl = simd_length(B0)
                let B = bl > 1e-6 ? B0 / bl : cam.w.r                // ちょうど引き返す時は、体の上のまわりに回る
                let th = acos(clamp1(dot4(A, t)))
                tu.pv = (0, 0.12 + 0.3 * th / (Double.pi / 2), A, B, th, cam.w)
                cr.run = tu; return
            }
            tu.f = f; crGo(v4(TurnGeo.fromFlat(vn(tu.Q), tu.E, TurnGeo.at(tu.h, f))))
            if f >= 1 { let was = cr.to; cr.P = tu.Q; cr.b = tu.nb; cr.len = tu.nlen; cr.to = tu.nt; cr.s = tu.L; cr.run = nil; cr.plan = nil; if was == cr.lapAt || cr.lapBreaks.contains(was) { lapDone() } } else { cr.run = tu }
            return
        }
        cr.s += ds
        if cr.once {                                                   // 1 点：着いたら止まる
            if cr.s >= cr.len { crGo(cr.pts[0]); pathMode = .none; say?("\(cr.names[0]) に着いた"); return }
            crGo(cosSin(cr.P, cr.b, cr.s)); return
        }
        if cr.s >= cr.len - 0.8 {
            if cr.plan == nil { cr.plan = crPlan() }
            let pl = cr.plan!
            if cr.len - cr.s <= pl.L {                                 // ターンに入る
                cr.s = cr.len - pl.L; crGo(cosSin(cr.P, cr.b, cr.s))
                cr.run = pl
                let n = cr.pts.count, i = cr.to, j = pl.nt
                let how = pl.th < 1 ? "まっすぐ" : pl.bulb ? String(format: "ぐるっと U ターン（%.0f°）", pl.th) : String(format: "%.0f° ターン", pl.th)
                say?(String(format: "%@ %@で %@ → %@ %@へ", RouteStore.nums[i % 16], cr.names[i], how, RouteStore.nums[j % 16], cr.names[j]) + (pl.long ? "（まっすぐ回る長い方・ループ）" : n == 2 ? "（往復）" : ""))
                return
            }
        }
        crGo(cosSin(cr.P, cr.b, cr.s))
    }
}

// ---- 飛び回る道 ----
extension RouteStore {
    /// 道のプリセットの「飛び回る」の印（保存する道の一覧には入れない）
    static let roamID = UUID(uuidString: "0A0A0A0A-0000-4000-8000-0000000000AA")!
}
extension Renderer {
    static let roamTitle = "飛び回る"
    static var roamRoute: CustomRoute { CustomRoute(id: RouteStore.roamID, name: roamTitle, pts: []) }
    /// 道の設定が「飛び回る」か
    var roamPicked: Bool { lastRoute?.id == RouteStore.roamID }
    /// 曲がりの大きさ（1 つの点で向きを変える最大の角度、度）・点に目印を置くか（パネルで変える）
    static var roamTurnDeg: Double { let v = UserDefaults.standard.double(forKey: "s3walk.roam.turn"); return v > 0 ? v : 60 }
    static var roamMarks: Bool { UserDefaults.standard.object(forKey: "s3walk.roam.marks") as? Bool ?? true }
    /// 道のプリセットの選び：今の道の印（飛び回るも）
    func routePickID(_ store: RouteStore) -> UUID? {
        if roamPicked { return RouteStore.roamID }
        let id = lastRoute?.id ?? (lastMode == .none ? store.sel : nil)
        return store.routes.contains { $0.id == id } ? id : nil
    }
    func routePick(_ id: UUID?, _ store: RouteStore) {
        if id == RouteStore.roamID { pickRoute(Renderer.roamRoute); return }
        if let rt = store.routes.first(where: { $0.id == id }) { store.sel = rt.id; pickRoute(rt) }
    }
    /// 飛び回る道を、今いる所から今の向きで歩き始める
    func startRoam(seed: UInt64? = nil) {
        lastMode = .custom; lastRoute = Renderer.roamRoute; lastFlow = false; lastChk = true
        roaming = false
        pathSpeed = max(0.1, set.routeStart); pathMode = .custom
        railCache.key = ""
        cr = CRWalk(); cr.title = Renderer.roamTitle; cr.routeID = RouteStore.roamID; cr.roam = true
        cr.roamSeed = seed ?? UInt64.random(in: 1...UInt64.max)
        journey.lapByRoute = true; journey.routePts = []; journey.routeNames = []; journey.routeHit = []; journey.enteredRoute = []; journey.lapPoles = []
        let here = cam.w.p
        var t0 = tang(here, cam.lookFrame().L); if simd_length(t0) < 1e-6 { t0 = tang(here, V4(1, 0, 0, 0) + V4(0, 1, 0, 0)) }
        cr.roamP = here; cr.roamT = t0
        cr.roamQ = roamPick(here, t0)
        cr.roamR = roamPick(cr.roamQ, roamArrive(cr.roamQ, from: here, else: t0))
        cr.roamQT = roamThrough(cr.roamQ, prev: here, next: cr.roamR)
        roamMark(cr.roamQ); roamMark(cr.roamR)
        cr.roamSeg = TurnGeo.table([vn(here)] + hermite(here, t0, cr.roamQ, cr.roamQT)); cr.roamS = 0
        say?("飛び回る：少し先の点をその場で選んで、なめらかに飛び回る（予定の道で、行く先が見える）")
    }
    /// 決まった乱数（0〜1）
    private func roamRand() -> Double {
        var x = cr.roamSeed; x ^= x << 13; x ^= x >> 7; x ^= x << 17; cr.roamSeed = x
        return Double(x >> 11) / Double(UInt64(1) << 53)
    }
    /// P から、今の向き T を少し曲げた向きへ、少し先の点を選ぶ（曲げる向きは T に直角な向きのどれか。S³ の接空間は 3 次元なので上下左右どこへでも）
    private func roamPick(_ P: V4, _ T: V4) -> V4 {
        let maxT = Renderer.roamTurnDeg * .pi / 180
        var n = V4(0, 0, 0, 0)
        for _ in 0..<8 {
            let g = V4(roamRand() - 0.5, roamRand() - 0.5, roamRand() - 0.5, roamRand() - 0.5)
            var t = g - P * dot4(g, P); t -= T * dot4(t, T)
            if simd_length(t) > 1e-3 { n = nrm(t); break }
        }
        let th = maxT * (0.3 + 0.7 * roamRand()), d = 0.55 + 0.6 * roamRand()
        let D = simd_length(n) > 0 ? nrm(T * cos(th) + n * sin(th)) : T
        cr.roamN += 1
        return nrm(P * cos(d) + D * sin(d))
    }
    /// 点 Q に、点 A から大円で来た時の向き
    private func roamArrive(_ Q: V4, from A: V4, else e: V4) -> V4 { toward(Q, A).map { -$0 } ?? tang(Q, e) }
    /// 点 Q を通る向き：来る向きと出る向きを、となりの区間の長さで重みをつけて平均（素通りと同じ）
    private func roamThrough(_ Q: V4, prev A: V4, next B: V4) -> V4 {
        let b = toward(Q, A).map { -$0 }, o = toward(Q, B)
        let Lo = acos(clamp1(dot4(Q, B))), Li = acos(clamp1(dot4(Q, A)))
        let oo = o ?? b ?? tang(Q, V4(1, 0, 0, 0)), bb = b ?? oo
        var t = bb * Lo + oo * Li; if simd_length(t) < 1e-9 { t = oo }
        return nrm(tang(Q, t))
    }
    /// 選んだ点を目印に（光る。通るとチェック）。古いものから消して、いつも 6 つまで
    private func roamMark(_ q: V4) {
        guard Renderer.roamMarks else { return }
        journey.routePts.append(q); journey.routeNames.append("飛び先")
        while journey.routePts.count > 6 {
            let old = journey.routePts.removeFirst(); journey.routeNames.removeFirst()
            journey.routeHit.removeAll { simd_distance($0, old) < 1e-9 }; journey.enteredRoute.removeAll { simd_distance($0, old) < 1e-9 }
        }
    }
    /// 次の区間へ：今の次の点から、その次の点へ。さらに先の点を 1 つ選ぶ
    private func roamAdvance() {
        let P = cr.roamQ, T = cr.roamQT, Q = cr.roamR
        let R = roamPick(Q, roamArrive(Q, from: P, else: T))
        let QT = roamThrough(Q, prev: P, next: R)
        cr.roamP = P; cr.roamT = T; cr.roamQ = Q; cr.roamQT = QT; cr.roamR = R
        roamMark(R)
        cr.roamSeg = TurnGeo.table([vn(P)] + hermite(P, T, Q, QT))
    }
    private func roamStep(_ ds: Double) {
        guard var sg = cr.roamSeg, sg.len > 1e-9 else { pathMode = .none; return }
        cr.roamS += ds
        var n = 0
        while cr.roamS >= sg.len && n < 4 { cr.roamS -= sg.len; roamAdvance(); sg = cr.roamSeg!; n += 1 }
        crGo(nrm(v4(TurnGeo.at(sg, min(1, cr.roamS / sg.len)))))
    }
}

// ---- パネル（歩くの「決まった道」の下）----
struct CustomRoutePanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store = RouteStore.shared
    @State private var ci: CoordInput = { var c = CoordInput(); c.fix(); return c }()
    @State private var texts = ["", "", "", ""]
    @FocusState private var focus: Int?
    @AppStorage("s3walk.coord.simple") private var simple = true   // 簡易入力：2 → 0.2、35 → 0.35、-999 → −0.999（ウェブ版と同じ）
    @AppStorage("s3walk.random.n") private var randN = 6               // ランダムな道の点の数
    @State private var setList: [String] = ["sel", "show"]             // セットの中身（sel 今の道・show 極めぐりショー・flow 極を踏む・r:ID 自分の道）
    @State private var setPick = "show"
    @AppStorage("s3walk.random.marks") private var randMarks = true    // ランダムな点を目印にも置く（光る・通るとチェック）
    @AppStorage("s3walk.roam.turn") private var roamTurn = 60.0          // 飛び回る道：1 つの点で曲がる最大の角度（度）
    @AppStorage("s3walk.roam.marks") private var roamMarks = true        // 飛び回る道：選んだ点を目印にも
    @AppStorage("s3walk.dir.az") private var dirAz = 0.0               // 向きから作る道：方位
    @AppStorage("s3walk.dir.el") private var dirEl = 0.0               // 向きから作る道：仰角
    @AppStorage("s3walk.circ.size") private var circSize = 1.0         // 座標から出発：小円の大きさ（1 ＝ 大円）
    @AppStorage("s3walk.circ.turn") private var circTurn = 0.0         // 座標から出発：小円の曲がる向き
    @State private var startCI: CoordInput = { var c = CoordInput(); c.v = [0, 0, 0, 1]; c.set(0, 0); c.set(1, 0); c.set(2, 0); return c }()   // 座標から出発（はじめはアナ）
    static let axisNames = ["x", "y", "z", "w"]
    /// 蛍光ペンの黄緑（今向かっている点）
    static let marker = Color(red: 0.84, green: 1.0, blue: 0.18)
    static let axisColors: [Color] = AXIS_RGB.map { Color(red: Double($0.x), green: Double($0.y), blue: Double($0.z)) }
    /// 目印の名前（模型のモードなら模型の名前も）：「目印 3（たぬき）」
    static func markName(_ r: Renderer, _ k: Int) -> String { "目印 \(k + 1)" + (r.set.mk == 4 && r.set.modelMarks ? "（" + Renderer.modelNames[r.markKind(k)] + "）" : "") }

    /// 確かめの絵：たたんだ所も全部ひらいて写す
    static var forceOpen = false
    @AppStorage("s3walk.hub.circle") private var openCircle = false     // 大円・小円を作る（ひらいているか）
    @AppStorage("s3walk.hub.make") private var openMake = false         // 自分の道を作る・直す
    @AppStorage("s3walk.hub.set") private var openSet = false           // 道の設定
    @State private var saving = false
    @State private var saveName = ""
    @Environment(\.walkCompact) private var compact

    /// 道のパネル：今の道（名前・歩く・保存・その道の数字や点） → 道をえらぶ（種類ごと） → 大円・小円を作る → 自分の道を作る・直す → 道の設定
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            currentCard
            presetSection
            hubGroup("大円・小円を作る（向き・座標から）", "circle.dashed", $openCircle) { circleMaker }
            hubGroup("自分の道を作る・直す（点・セット・ランダム）", "pencil.and.outline", $openMake) { makeSection }
            hubGroup("道の設定（速さ・曲がり方・つなぎ方・飛び回る）", "gearshape", $openSet) { settingsSection }
        }
        .onAppear { ci.fix(); syncTexts() }
        // ほかの欄へ移った時も、それまで打っていた数を入れる（Return を押さなくても）
        .onChange(of: focus) { old, _ in if let a = old { commit(a); syncTexts() } }
    }

    /// たためるまとまり（見出しを押すと ひらく・たたむ。ひらき具合は覚える）
    func hubGroup<C: View>(_ title: String, _ icon: String, _ open: Binding<Bool>, @ViewBuilder _ content: () -> C) -> some View {
        let on: Bool = open.wrappedValue || CustomRoutePanel.forceOpen
        let c = content()
        return VStack(alignment: .leading, spacing: 6) {
            Button { open.wrappedValue.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: on ? "chevron.down" : "chevron.right").font(.caption2.bold()).frame(width: 10)
                    Image(systemName: icon).font(.caption)
                    Text(title).font(.caption.bold()).lineLimit(2)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(Space.lilac)
            if on { c }
        }
        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.045)))
    }
    func row(_ name: String, _ kp: WritableKeyPath<Settings, Double>, _ lo: Double, _ hi: Double, _ fmt: String = "%.2f") -> some View {
        ScrubRow(name: name, value: model.b(kp), range: lo...hi, fmt: fmt, def: Settings()[keyPath: kp], step: nil)
    }

    // ---- 今の道 ----
    /// 今の道の種類（「道をえらぶ」のボタンを光らせる・今の道の欄に出すものを決める）
    enum Kind: Equatable { case none, roaming, spiral, ring, half, tour, cube, cell24, circle(Int), fullSet, temari, kiku(Int), wild(Int), random, roam, ride, saved }
    func kind(_ r: Renderer) -> Kind {
        if r.roaming { return .roaming }
        if r.pathMode == .none, let g = r.gcRide, g.locate(r.cam.w.p).off < 0.02 { return .ride }
        if r.tourActive { return .tour }
        let m: PathMode = r.pathMode != .none ? r.pathMode : r.lastMode
        switch m {
        case .spiral: return .spiral
        case .ring: return .ring
        case .half: return .half
        case .tour: return .tour
        case .cube: return .cube
        case .cell24: return .cell24
        case .custom:
            if r.roamPicked || (r.pathMode == .custom && r.cr.roam) { return .roam }
            let name: String = r.lastRoute?.name ?? ""
            if name == Renderer.tourFlowTitle { return .tour }
            if let k = RouteStore.circles.firstIndex(where: { "大円 " + $0.0 == name }) { return .circle(k) }
            if name == "大円フルセット" { return .fullSet }
            if name == "てまり" { return .temari }
            if let k = RouteStore.wild.firstIndex(where: { $0.0 == name }) { return .wild(k) }
            if name.hasPrefix("菊 "), let n = Int(name.dropFirst(2)) { return .kiku(n) }
            if name.hasPrefix("ランダム ") { return .random }
            return .saved
        default:
            return r.lastRoute != nil ? .saved : .none
        }
    }
    /// 極めぐりの回り方：0 かすめる（直角の時は角で曲がる）・1 極を踏む・2 ショー
    func tourStyle(_ r: Renderer) -> Int { r.set.tourShow ? 2 : r.set.tourFlow ? 1 : 0 }
    func tourStyleName(_ r: Renderer) -> String { ["", "極を踏む", "ショー"][tourStyle(r)].isEmpty ? (r.set.turnSharp ? "角で曲がる" : "かすめる") : ["", "極を踏む", "ショー"][tourStyle(r)] }
    func startTour(_ r: Renderer, _ s: Int) { r.set.tourFlow = s >= 1; r.set.tourShow = s == 2; r.startPath(.tour) }
    func kindName(_ r: Renderer, _ k: Kind) -> String {
        switch k {
        case .none: return "なし（ふつうに歩く）"
        case .roaming: return "縦横無尽"
        case .spiral: return "螺旋"
        case .ring: return "回る輪"
        case .half: return "半周 180°（アナ ⇄ カタ）"
        case .tour: return "極めぐり（" + tourStyleName(r) + "）"
        case .cube: return "超立方体の辺めぐり"
        case .cell24: return "二十四胞体の辺めぐり"
        case .circle(let i): return "大円 " + RouteStore.circles[i].0
        case .fullSet: return "大円フルセット"
        case .temari: return "てまり（アナとカタを通る大円 10 本）"
        case .kiku(let n): return "菊 \(n)（8 極めぐりを 1 周ごとに \(120 / max(1, n))° 回す）"
        case .wild(let i): return RouteStore.wild[i].0
        case .roam: return "飛び回る"
        case .ride: return (r.gcRide?.isGreat ?? true) ? "大円（まっすぐ走る）" : String(format: "小円 ×%.2f", r.gcRide?.rho ?? 1)
        case .random, .saved: return r.lastRoute?.name ?? (r.pathMode == .custom ? r.cr.title : "自分の道")
        }
    }
    var currentCard: some View {
        let r = model.r, k = kind(r)
        let moving: Bool = r.walking || r.pathMode != .none || r.roaming
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "location.north.circle.fill").foregroundStyle(CustomRoutePanel.marker)
                Text("今の道").font(.caption.bold()).foregroundStyle(Space.slate)
                Text(kindName(r, k)).font(.callout.bold()).foregroundStyle(CustomRoutePanel.marker).lineLimit(2)
                Spacer(minLength: 4)
                Text(moving ? "歩いている" : "止まっている").font(.caption2).foregroundStyle(.secondary).fixedSize()
            }
            HLFlow(spacing: 6, lineSpacing: 5) {
                Button("▶︎ 歩く") { r.walkFromHere(); model.changed() }.help("今の道を、今いる所から歩く（螺旋・回る輪などはアナ極から）。道がなければ、ただ歩く")
                Button("■ 止める") { r.stopWalking(); model.changed() }.help("止まる。今の道は残るので「歩く」でその場から続けられる")
                Button("⏮ 最初から") { r.restartRoute(); model.changed() }.help("今の道を最初の点から走り直す（跡と周回も初めから）")
                saveButton
            }.controlSize(.small).buttonStyle(.bordered)
            currentDetail(r, k)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(CustomRoutePanel.marker.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(CustomRoutePanel.marker.opacity(0.3), lineWidth: 1))
    }
    var saveButton: some View {
        let r = model.r, can: Bool = r.savableRoute != nil
        return Button("💾 この道を保存") { saveName = r.savableRoute?.name ?? ""; saving = true }
            .disabled(!can)
            .help(can ? "今の道に名前をつけて、自分の道として保存する（同じ名前があれば入れかえる）。大円・小円で走っている時は、その円を道にする"
                      : "螺旋・回る輪・極めぐり（かすめる）などは「道をえらぶ」からいつでも選べるので、保存はいらない")
            .popover(isPresented: $saving) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("道の名前").font(.caption)
                    TextField("道の名前", text: $saveName).textFieldStyle(.roundedBorder).frame(width: 240)
                    Button("保存") {
                        let n = saveName.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !n.isEmpty, let rt = r.savableRoute { r.pickRoute(store.saveAs(n, rt)) }
                        saving = false; model.changed()
                    }.disabled(saveName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.padding(12)
            }
    }
    /// 今の道の中身：形の道はその数字、極めぐりは回り方、円で走っている時は場所と向き、点の道は点の一覧
    @ViewBuilder func currentDetail(_ r: Renderer, _ k: Kind) -> some View {
        switch k {
        case .spiral:
            row("巻き数", \.turns, 1, 12, "%.1f")
            row("傾き", \.tilt, 0, 1)
            row("歳差（度／周）", \.prec, 0, 45, "%.0f")
        case .ring:
            optChips("輪の軸", ["x", "y", "z", "w", "全部"], model.b(\.ringAxis))
            row("1 周で回す角", \.ringStep, 2, 45, "%.0f°")
        case .tour:
            optChips("回り方", [r.set.turnSharp ? "角で曲がる ◎" : "かすめる ◌", "踏む ◎", "ショー"],
                     Binding(get: { tourStyle(r) }, set: { v in startTour(r, v) }))
        case .half, .cube, .cell24:
            Text(k == .half ? "アナ極 → カタ極 → アナ極と経線を進み、両方の極でターン（地図の軌跡がだんだん球を埋める）"
                 : "4 次元の正多胞体の頂点（S³ の上の点）を、辺（60° の大円の弧）に沿って一筆書きで、全部の辺を 1 回ずつ")
                .font(.caption).foregroundStyle(Space.slate).fixedSize(horizontal: false, vertical: true)
        case .ride:
            rideInfo(r)
        case .none, .roaming, .roam:
            Text(k == .roam ? "歩きながら少し先の点をその場で選んで、なめらかに飛び回る（曲がりの大きさは 道の設定 で）"
                 : "下の「道をえらぶ」から選ぶか、「大円・小円を作る」で作る")
                .font(.caption).foregroundStyle(Space.slate).fixedSize(horizontal: false, vertical: true)
        case .wild(5):
            if let st = HyperLabRenderer.liveMain?.st {
                Toggle("🍩 ドーナツを見せる", isOn: Binding(get: { st.donutOn }, set: { st.donutOn = $0; st.bump(); model.changed() })).hlToggle()
                    .help("乗っているドーナツを、空間の中の光る網（金 ＝ W-X の輪に沿う糸、水色 ＝ Y-Z の輪に沿う糸）と、左上のドーナツ窓で見せる")
            }
            pointList(r)
        default:
            pointList(r)
        }
    }
    /// 1 つを選ぶ小さなボタンの並び（横いっぱいの選び（セグメント）より軽く）
    func optChips(_ name: String, _ items: [String], _ sel: Binding<Int>) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(name).font(.caption2).foregroundStyle(Space.slate).frame(width: 52, alignment: .leading).padding(.top, 3)
            HLFlow(spacing: 4, lineSpacing: 4) {
                ForEach(items.indices, id: \.self) { i in
                    Button { sel.wrappedValue = i; model.changed() } label: { Text(items[i]).font(.caption) }
                        .buttonStyle(.bordered).controlSize(.small)
                        .tint(sel.wrappedValue == i ? CustomRoutePanel.marker : nil)
                }
            }
        }
    }
    /// 大円・小円で走っている時：今いる所・進む向き・円の大きさ
    @ViewBuilder func rideInfo(_ r: Renderer) -> some View {
        if let g = r.gcRide {
            let p: V4 = r.cam.w.p, t: V4 = g.tangent(g.locate(p).t)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(format: "今いる所　(%.2f, %.2f, %.2f, %.2f)", p.x, p.y, p.z, p.w))
                Text(String(format: "円の向き　(%.2f, %.2f, %.2f, %.2f)", t.x, t.y, t.z, t.w))
                if !g.isGreat { Text(String(format: "小円の大きさ ×%.2f　中心 (%.2f, %.2f, %.2f, %.2f)", g.rho, g.c.x, g.c.y, g.c.z, g.c.w)) }
            }.font(.system(size: 10, design: .monospaced)).foregroundStyle(Space.sky)
            Text("「この道を保存」で、この円を道（大円は 4 点・小円は 16 点で 1 周）にして残せる。保存した道はセットでつなげる")
                .font(.caption).foregroundStyle(Space.slate).fixedSize(horizontal: false, vertical: true)
        }
    }
    /// 点の道：点の一覧（今向かっている点は蛍光ペンの黄緑）。長い道は 8 点まで
    @ViewBuilder func pointList(_ r: Renderer) -> some View {
        if let rt = r.savableRoute {
            TimelineView(.periodic(from: .now, by: r.set.quiet ? 0.5 : 0.2)) { _ in
                let walking: Bool = r.pathMode == .custom && r.cr.routeID == rt.id
                let target: Int = walking && r.cr.heading < r.cr.src.count ? r.cr.src[r.cr.heading] : -1
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(rt.pts.prefix(8).enumerated()), id: \.element.id) { k, q in
                        let on: Bool = k == target
                        HStack(spacing: 6) {
                            Text(k < 16 ? RouteStore.nums[k] : "\(k + 1)").foregroundStyle(on ? CustomRoutePanel.marker : Space.sky)
                            Text(q.name).lineLimit(1).foregroundStyle(on ? CustomRoutePanel.marker : Color.primary)
                            Text(String(format: "(%.2f, %.2f, %.2f, %.2f)", q.p[0], q.p[1], q.p[2], q.p[3])).font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(on ? CustomRoutePanel.marker.opacity(0.85) : Space.slate).lineLimit(1)
                            if on { Text("← 今ここへ").font(.caption2.bold()).foregroundStyle(CustomRoutePanel.marker).fixedSize() }
                        }.font(.caption)
                    }
                    if rt.pts.count > 8 { Text("…ほか \(rt.pts.count - 8) 点（全部は「自分の道を作る・直す」で）").font(.caption2).foregroundStyle(Space.slate) }
                }
            }
        }
    }

    // ---- 道をえらぶ ----
    func chip(_ t: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button { act(); model.changed() } label: { Text(t).font(.caption) }
            .buttonStyle(.bordered).controlSize(.small)
            .tint(on ? CustomRoutePanel.marker : nil)
    }
    func presetRow<C: View>(_ name: String, _ help: String, @ViewBuilder _ content: () -> C) -> some View {
        let c = content()
        return HStack(alignment: .top, spacing: 6) {
            Text(name).font(.caption2.bold()).foregroundStyle(Space.sky).frame(width: compact ? 50 : 62, alignment: .leading).padding(.top, 4)
            HLFlow(spacing: 4, lineSpacing: 4) { c }
        }.help(help)
    }
    var presetSection: some View {
        let r = model.r, k = kind(r), ts = tourStyle(r)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "square.grid.2x2").font(.caption)
                Text("道をえらぶ（押すと歩き出す）").font(.caption.bold())
                Spacer(minLength: 0)
            }.foregroundStyle(Space.lilac)
            Text("◎ 極（点）をちょうど踏む　◌ 極をかすめて曲がる").font(.caption2).foregroundStyle(Space.slate).fixedSize(horizontal: false, vertical: true)
            presetRow("形", "螺旋や輪の形をえがく（極とは関係なし）。数字は「今の道」の欄で") {
                chip("螺旋", k == .spiral) { r.startPath(.spiral) }
                chip("回る輪", k == .ring) { r.startPath(.ring) }
            }
            presetRow("極めぐり", "8 つの極（アナ・カタ・東・西・北・南・天・地）を順にめぐる") {
                chip(r.set.turnSharp ? "角で曲がる ◎" : "かすめる ◌", k == .tour && ts == 0) { startTour(r, 0) }
                chip("踏む ◎", k == .tour && ts == 1) { startTour(r, 1) }
                chip("ショー", k == .tour && ts == 2) { startTour(r, 2) }
                chip("半周 180° ◎", k == .half) { r.startPath(.half) }
            }
            presetRow("技", "曲芸のように飛ぶ道（ひねる・結ぶ・裏返す）。どれも なめらかな 1 本の道で、ずっと回り続ける") {
                ForEach(RouteStore.wild.indices, id: \.self) { i in
                    chip(RouteStore.wild[i].0, k == .wild(i)) { let rt = store.addWild(i); r.resetOnRoute(rt); r.startCustom(rt) }
                        .help(RouteStore.wild[i].1)
                }
            }
            presetRow("大円", "座標軸 2 本の面の大円（4 つの極を踏む ◎）。押すと輪の上の ① から歩く。同じ名前の地図でまん丸") {
                ForEach(RouteStore.circles.indices, id: \.self) { i in
                    chip(RouteStore.circles[i].0, k == .circle(i)) { let rt = store.addCircle(i); r.resetOnRoute(rt); r.startCustom(rt) }
                }
                chip("フルセット", k == .fullSet) { let rt = store.addFullSet(); r.resetNorth(); r.startCustom(rt) }
                chip("てまり", k == .temari) { let rt = store.addTemari(); r.resetNorth(); r.startCustom(rt) }
                    .help("てまりの糸のように：アナ極とカタ極を通る大円を 10 本、1 本ずつ巻く（アナでの向きは 正十二面体の 10 本の軸で、むらなく）")
                ForEach([3, 4, 5], id: \.self) { n in
                    chip("菊 \(n)", k == .kiku(n)) { let rt = store.addKiku(n); r.resetNorth(); r.startCustom(rt) }
                        .help("菊の手毬：8 極めぐり（アナ・東・カタ・西・北・南・天・地）を 1 周するごとに、アナのまわりを ななめの軸で \(120 / n)° 回す。\(n) 周で糸 \(3 * n) 本の模様が閉じる")
                }
            }
            presetRow("辺めぐり", "4 次元の正多胞体の頂点を、辺に沿って全部の辺を 1 回ずつ") {
                chip("超立方体", k == .cube) { r.startPath(.cube) }
                chip("二十四胞体", k == .cell24) { r.startPath(.cell24) }
            }
            presetRow("でたらめ", "ランダムな点の道（数は「自分の道を作る・直す」で）・その場で行き先を選んで飛び回る") {
                chip("ランダムな点 \(randN)", k == .random) { makeRandom(walk: true) }
                chip("飛び回る", k == .roam) { r.startRoam() }
            }
            presetRow("保存した道", "自分で作った道・保存した道（選ぶと今いる所から歩き出す）") { savedPicker }
        }
    }
    var savedPicker: some View {
        let r = model.r
        return Picker("保存した道", selection: Binding<UUID?>(get: { let id = r.lastRoute?.id; return store.routes.contains { $0.id == id } ? id : nil },
                                                    set: { id in if let id = id { r.routePick(id, store); r.walkFromHere(); model.changed() } })) {
            Text("えらぶ…").tag(UUID?.none)
            ForEach(store.routes.filter { !$0.pts.isEmpty }) { Text($0.name + "（\($0.pts.count) 点）").tag(UUID?.some($0.id)) }
        }.pickerStyle(.menu).labelsHidden().frame(maxWidth: 230, alignment: .leading)   // 長い名前の道があっても はみ出さないように（幅は名前でなく ここで決める）
    }

    // ---- 大円・小円を作る（見るの大円と同じ並び：向き → 小円 → 出発する所） ----
    @ViewBuilder var circleMaker: some View {
        let store = self.store
        VStack(alignment: .leading, spacing: 4) {
            Text("向きから道を作る（アナから出る向き）").font(.caption)
            HStack(spacing: 6) { Text(String(format: "方位 %.0f°", dirAz)).font(.caption).frame(width: 74, alignment: .leading); Slider(value: $dirAz, in: -180...180, step: 15) }
                .help("0 が東（+x）、90 が北（+y）、−90 が南（−y）、180 が西（−x）")
            HStack(spacing: 6) { Text(String(format: "仰角 %.0f°", dirEl)).font(.caption).frame(width: 74, alignment: .leading); Slider(value: $dirEl, in: -90...90, step: 15) }
                .help("90 が天（+z）、−90 が地（−z）。±90 の時は方位は関係なくなる")
            let d = RouteStore.dirPoint(az: dirAz, el: dirEl)
            Text(String(format: "赤道で通る点 (%.2f, %.2f, %.2f, 0)", d[0], d[1], d[2])).font(.caption).foregroundStyle(Space.slate)
            WalkLine(spacing: 6) {
                Button("作る") { store.addDirection(az: dirAz, el: dirEl); model.changed() }.help("この向きの新しい道を作る（まだ歩かない）。今の道は変えない")
                Button("作って歩く") {
                    let r = model.r, rt = store.addDirection(az: dirAz, el: dirEl)
                    r.resetNorth(); r.startCustom(rt); model.changed()
                }.help("アナ極へ戻って、この向きの道を歩き出す")
            }.controlSize(.small).buttonStyle(.bordered)
            Text(String(format: "座標から出発（x² ＋ y² ＋ z² ＋ w² ＝ R²、今の R ＝ %g）：この点から、上の方位・仰角の赤道の点へ向かう大円を まっすぐ自動で走る", model.r.set.stageR)).font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            CoordEntry(ci: $startCI)
            HStack(spacing: 6) { Text(circSize > 0.999 ? "小円 大円" : String(format: "小円 ×%.2f", circSize)).font(.caption).frame(width: 74, alignment: .leading); Slider(value: $circSize, in: 0.1...1, step: 0.05) }
                .help("走る円の大きさ（4D の中のまっすぐな半径）。1 ＝ 大円（まっすぐ）。小さいほど急に曲がる")
            HStack(spacing: 6) { Text(String(format: "曲がる %.0f°", circTurn)).font(.caption).frame(width: 74, alignment: .leading); Slider(value: $circTurn, in: 0...360, step: 15) }
                .disabled(circSize > 0.999).help("小円で曲がっていく向き（出発の時の体から見て）：0° 左・90° 上・180° 右・270° 下")
            WalkLine(spacing: 6) {
                Button("🎲 ランダム") { startCI.setR(model.r.set.stageR); startCI.setRandom() }.help("超球面の上の ランダムな点（どこも同じくらいの確からしさで）")
                Button("今いる所") { let p = model.r.cam.w.p; startCI.setR(model.r.set.stageR); startCI.setUnit([p.x, p.y, p.z, p.w]) }
                Button("ここから出発") {
                    startCI.setR(model.r.set.stageR)
                    let p = startCI.point, f = CoordInput.headTo(p, az: dirAz, el: dirEl)
                    model.r.takeOff(p: V4(p[0], p[1], p[2], p[3]), f: V4(f[0], f[1], f[2], f[3]), size: circSize, turn: circTurn); model.changed()
                }.help("この座標へ飛んで、上の方位・仰角の赤道の点へ向かう大円を まっすぐ自動で走る（跡は消す。光の矢印と赤い線も。Y でやめる）")
            }.controlSize(.small).buttonStyle(.bordered)
        }
    }

    // ---- 自分の道を作る・直す ----
    @ViewBuilder var makeSection: some View {
        let r = model.r
        VStack(alignment: .leading, spacing: 6) {
            WalkLine(spacing: 6) {
                Picker("道", selection: Binding(get: { store.sel ?? UUID() }, set: { store.sel = $0 })) {
                    ForEach(store.routes) { Text($0.name + "（\($0.pts.count) 点）").tag($0.id) }
                }.pickerStyle(.menu).labelsHidden().frame(maxWidth: 230, alignment: .leading)
                Button("新しい道") { store.add() }
                Button("この道を消す") { store.remove() }.disabled(store.routes.count <= 1 && (store.routes.first?.pts.isEmpty ?? true))
            }
            if let i = store.index {
                TextField("道の名前", text: Binding(get: { store.routes[i].name }, set: { store.routes[i].name = $0 })).textFieldStyle(.roundedBorder)
                let pts = store.routes[i].pts
                if pts.isEmpty { Text("まだ点がない（下の極のボタン・置いた目印のボタンか、座標を入れて「この点を足す」）").font(.caption).foregroundStyle(Space.slate) }
                // 今向かっている点は、蛍光ペンの黄緑で光らせる（歩いている間、0.2 秒ごとに見直す）
                TimelineView(.periodic(from: .now, by: r.set.quiet ? 0.5 : 0.2)) { _ in
                    let walking = r.pathMode == .custom && r.cr.routeID == store.routes[i].id
                    let target = walking && r.cr.heading < r.cr.src.count ? r.cr.src[r.cr.heading] : -1
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(pts.enumerated()), id: \.element.id) { k, q in
                            let on = k == target
                            HStack(spacing: 6) {
                                Text(k < 16 ? RouteStore.nums[k] : "\(k + 1)").foregroundStyle(on ? CustomRoutePanel.marker : Space.sky)
                                Text(q.name).lineLimit(1).foregroundStyle(on ? CustomRoutePanel.marker : Color.primary).fontWeight(on ? .bold : .regular)
                                Text(String(format: "(%.2f, %.2f, %.2f, %.2f)", q.p[0], q.p[1], q.p[2], q.p[3])).font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(on ? CustomRoutePanel.marker.opacity(0.85) : Space.slate).lineLimit(1)
                                if on { Text("← 今ここへ").font(.caption2.bold()).foregroundStyle(CustomRoutePanel.marker).fixedSize() }
                                Spacer(minLength: 2)
                                Button { store.routes[i].pts.swapAt(k, k - 1) } label: { Image(systemName: "arrow.up") }.disabled(k == 0).help("1 つ前へ")
                                Button { store.routes[i].pts.remove(at: k) } label: { Image(systemName: "xmark") }.help("この点を外す")
                            }
                            .buttonStyle(.borderless).font(.callout)
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 4).fill(on ? CustomRoutePanel.marker.opacity(0.16) : .clear))
                            .shadow(color: on ? CustomRoutePanel.marker.opacity(0.7) : .clear, radius: 4)
                        }
                    }
                }
                Text("\(pts.count) ／ \(RouteStore.maxPts) 点").font(.caption2).foregroundStyle(Space.slate)
                // 極のボタン（押すと最後に足す）
                let full = pts.count >= RouteStore.maxPts
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(0..<2) { row in
                        HStack(spacing: 4) {
                            ForEach(0..<4) { c in
                                let (n, p) = RouteStore.poles[row * 4 + c]
                                Button(n) { store.append(p, n) }.disabled(full)
                            }
                        }
                    }
                }
                .controlSize(.small).buttonStyle(.bordered)                // iPad でもボタンとわかるように枠をつける
                // 置いた目印（押すと最後に足す）。広い宇宙では目印にたどり着きにくいので、道にして往復・巡回できるように
                let marks = r.journey.marks
                if !marks.isEmpty { VStack(alignment: .leading, spacing: 4) {
                    Text("置いた目印").font(.caption).foregroundStyle(Space.slate)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 4)], alignment: .leading, spacing: 4) {
                        ForEach(marks.indices, id: \.self) { k in
                            let c = Journey.markColor(k), name = CustomRoutePanel.markName(r, k)
                            Button { store.append(Store.arr(marks[k]), name) } label: {
                                HStack(spacing: 4) {
                                    Circle().fill(Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))).frame(width: 9, height: 9)
                                    Text(name).lineLimit(1)
                                }
                            }.disabled(full)
                        }
                    }
                    Button("目印を全部、順に足す（目印めぐり）") {
                        for k in marks.indices where (store.index.map { store.routes[$0].pts.count } ?? RouteStore.maxPts) < RouteStore.maxPts {
                            store.append(Store.arr(marks[k]), CustomRoutePanel.markName(r, k))
                        }
                    }.disabled(full).help("置いた目印を番号の順に、この道の最後へ足す（64 点まで）。2 つなら往復、3 つ以上なら巡回")
                }.controlSize(.small).buttonStyle(.bordered) }
                // 座標を入れる（ウェブ版と同じ：最後に入れた数ほど優先）
                Text("座標を入れる（x² ＋ y² ＋ z² ＋ w² ＝ 1。最後に入れた数がいちばん優先、まだ入れていない軸は残りを分け合う）")
                    .font(.caption).foregroundStyle(Space.slate).fixedSize(horizontal: false, vertical: true).walkNote()
                Toggle("簡易入力（小数点なしの n 桁は 1/10ⁿ に：2 → 0.2、35 → 0.35、-999 → −0.999。1 と −1 はそのまま）", isOn: $simple)
                    .font(.caption).help("オフにすると書いたとおりの数（1 より大きい数は 1 に丸める）。小数点を打てば、オンでもそのまま")
                ForEach(0..<4) { a in coordRow(a) }
                WalkLine(spacing: 6) {
                    Button("今いる所") { ci.setHere(r.cam.w.p); syncTexts() }
                    Button("やり直す") { ci.reset(); syncTexts() }
                    Button("この点を足す") {
                        let p = ci.point
                        store.append(p, String(format: "(%.2f, %.2f, %.2f, %.2f)", p[0], p[1], p[2], p[3]))
                    }.disabled(full)
                }
                .controlSize(.small).buttonStyle(.bordered)
                WalkLine(spacing: 6) {
                    Button(r.pathMode == .custom ? "はじめから歩き直す" : "この道を歩く") { r.startCustom(store.routes[i]); model.changed() }.disabled(pts.isEmpty)
                    if r.pathMode == .custom { Button("止める") { r.pathMode = .none; model.changed() } }
                }
            }
            Text("1 点：今いる所からそこへ行って止まる。2 点：おまかせは ①・② を通る大円をぐるっと回る（ループ）、最短は ①⇄② を往復。3 点以上：① へ行ってから ①→②→…→① と巡回（おまかせは、引き返すくらいなら、まっすぐ回る長い方を選ぶことも。天 → 地のような反対側へはまっすぐ）。スムーズでは、引き返す所もぐるっと電球の形に回る。点と点の間は大円（S³ のまっすぐ）、曲がり方は上の「スムーズ・直角」。上限 16 点（超立方体の 16 頂点も入る）。S² の仲間は、この道では動かない")
                .font(.caption).foregroundStyle(Space.slate).fixedSize(horizontal: false, vertical: true).walkNote()
            Text("セット：いくつかの道を順につないで 1 本に").font(.caption.bold()).foregroundStyle(Space.sky).padding(.top, 4)
            // セット：いくつかの道を順に連続で歩く（1 本の道につないで保存する。書き出しの「決まった道から作る」にも出る）
            VStack(alignment: .leading, spacing: 4) {
                WalkLine(spacing: 6) {
                    Text("セット").font(.caption)
                    Picker("足す道", selection: $setPick) {
                        Text("極めぐり（ショー）").tag("show"); Text("極めぐり（極を踏む）").tag("flow")
                        ForEach(store.routes.filter { !$0.pts.isEmpty && $0.flow != true }) { Text($0.name).tag("r:" + $0.id.uuidString) }
                    }.pickerStyle(.menu).labelsHidden().fixedSize()
                    Button("足す") { setList.append(setPick) }
                    Button("空にする") { setList = [] }.disabled(setList.isEmpty)
                }
                Text(setList.isEmpty ? "道を足してください" : setList.map(setName).joined(separator: " → ")).font(.caption).foregroundStyle(Space.slate).fixedSize(horizontal: false, vertical: true)
                WalkLine(spacing: 6) {
                    Button("作る") { makeSet(walk: false) }.disabled(setList.isEmpty).help("順につないだ 1 本の道を作って保存する（まだ歩かない）")
                    Button("作って歩く") { makeSet(walk: true) }.disabled(setList.isEmpty).help("順につないだ 1 本の道を作って、すぐ歩き出す。つなぎ目で止まらないよう、いつも素通りで歩く")
                }
            }
            .controlSize(.small).buttonStyle(.bordered)
            // ランダムな点の道：S³ の上に一様にばらまいた点を n 個。目印にも置くと、光って・通るとチェックが付く
            WalkLine(spacing: 6) {
                Text("ランダムな点").font(.caption)
                Stepper(value: $randN, in: 1...RouteStore.maxPts) { Text("\(randN) 個").font(.caption.monospacedDigit()).frame(width: 34, alignment: .trailing) }.fixedSize()
                Toggle("目印にも置く", isOn: $randMarks).font(.caption).fixedSize()
                    .help("ランダムな点を目印にも置く（光る星になり、通るとチェックが付く。周回も数える）")
                Button("作る") { makeRandom(walk: false) }.help("ランダムな点の新しい道を作る（まだ歩かない）")
                Button("作って歩く") { makeRandom(walk: true) }.help("ランダムな点の新しい道を作って、すぐ歩き出す（1 点は行って止まる、2 点は往復、3 点以上は巡回）")
            }
            .controlSize(.small).buttonStyle(.bordered)
        }
    }

    // ---- 道の設定 ----
    @ViewBuilder var settingsSection: some View {
        let r = model.r
        VStack(alignment: .leading, spacing: 6) {
            row("出発の速さ（×）", \.routeStart, 0.2, 16, "%.1f")
            if r.pathMode != .none {
                Button(String(format: "今の道の速さ ×%.1f を出発の速さに", r.pathSpeed)) { r.set.routeStart = r.pathSpeed; model.changed() }
                    .controlSize(.small).help("歩いている道の今の速さを、次に道を歩き始める時の速さにする")
            }
            optChips("曲がり方", ["スムーズ（かすめる ◌）", "直角（角で曲がる ◎）"], Binding(get: { r.set.turnSharp ? 1 : 0 }, set: { r.set.turnSharp = $0 == 1 }))
                .help("極めぐり・半周・辺めぐり・自分の道（おまかせ・最短）の、点での曲がり方")
            Picker("つなぎ方", selection: Binding(get: { r.set.routeFlow ? 2 : r.set.routeSmart ? 0 : 1 }, set: { v in
                r.set.routeFlow = v == 2; if v != 2 { r.set.routeSmart = v == 0 }; model.changed() })) {
                Text("おまかせ").tag(0); Text("最短").tag(1); Text("素通り").tag(2)
            }.walkSeg()
            Text(r.set.routeFlow ? "素通り：全部の点をちょうど通る滑らかな曲線で、止まらずに巡回（きつい角も手前から少しずつ曲がる。曲がり方の設定は使わない）"
                 : r.set.routeSmart ? "おまかせ：なるべくまっすぐ（引き返すくらいなら、まっすぐ回る長い方）・2 点はループ・天 → 地のような反対側はまっすぐ"
                 : "最短：いつも短い弧（2 点は往復で引き返す）")
                .font(.caption).foregroundStyle(Space.slate).fixedSize(horizontal: false, vertical: true).walkNote()
            Text("飛び回る").font(.caption2).foregroundStyle(Space.slate).padding(.top, 2)
            WalkLine(spacing: 6) {
                Button(model.r.pathMode == .custom && model.r.cr.roam ? "飛び回り直す" : "飛び回る") { model.r.startRoam(); model.changed() }
                    .help("今いる所から、今の向きで飛び回り始める（道の設定も「飛び回る」に。▶ と ⏮ でも）")
                Toggle("点に目印", isOn: $roamMarks).font(.caption).fixedSize()
                    .help("選んだ点を光る目印に（通るとチェック。いつも 6 つまで）。次の点を選ぶ時から効く")
            }.controlSize(.small).buttonStyle(.bordered)
            HStack(spacing: 6) { Text(String(format: "曲がり %.0f°", roamTurn)).font(.caption).frame(width: 74, alignment: .leading); Slider(value: $roamTurn, in: 15...150, step: 5) }
                .help("1 つの点で向きを変える角度の大きさ（その 3〜10 割で、でたらめに）。小さいとゆったり、大きいとくねくね")
            Text("飛び回る：歩きながら、少し先（30〜65°）の点をその場で選び、なめらかな曲線でつないで、終わりなく飛び回る。曲げる向きは上下左右どこへでも（S³ の中を 3 次元に）。予定の道で、行く先が見える").font(.caption).foregroundStyle(Space.slate).fixedSize(horizontal: false, vertical: true).walkNote()
            Text("キーかスティックで歩くと、決まった道はやめる。コントローラーの十字の上・下を押し続けると、道の速さがだんだん速く・遅く")
                .font(.caption).foregroundStyle(Space.slate).fixedSize(horizontal: false, vertical: true).walkNote()
        }
    }

    /// セットの 1 つの名前と点
    private func setRoute(_ k: String) -> CustomRoute? { store.routes.first { k == "sel" ? $0.id == store.sel : "r:" + $0.id.uuidString == k } }
    private func setName(_ k: String) -> String { k == "show" ? "極めぐりショー" : k == "flow" ? "極めぐり" : setRoute(k)?.name ?? "？" }
    /// セットを作る。walk なら、すぐ歩き出す
    func makeSet(walk: Bool) {
        let r = model.r
        var pts: [RoutePoint] = [], ends: [Int] = []
        for k in setList {
            let part = k == "show" ? Renderer.tourPoints(show: true) : k == "flow" ? Renderer.tourPoints(show: false) : setRoute(k)?.pts ?? []
            if let e = part.lastIndex(where: { $0.name != Renderer.detourName }) { ends.append(pts.count + e) }   // 道の切れ目：その道で最後に巡る場所
            pts += part
        }
        guard !pts.isEmpty else { return }
        let rt = store.addSet("セット：" + setList.map(setName).joined(separator: " → "), pts, breaks: ends)
        if walk { r.startCustom(rt) }
        r.say?("「\(rt.name)」を作った" + (walk ? "。歩き出す" : ""))
        model.changed()
    }
    /// ランダムな点の道を作る（目印にも置く時は、その点に目印を置く）。walk なら、すぐ歩き出す
    /// 向きから道を作る：アナから出る向きを決めると、アナ → その点 → カタ → 反対の点 の大円になる
    func makeRandom(walk: Bool) {
        let r = model.r, rt = store.addRandom(randN)
        if randMarks { r.addMarks(rt.pts.map { V4($0.p[0], $0.p[1], $0.p[2], $0.p[3]) }) }
        if walk { r.startCustom(rt) }
        r.say?("ランダムな \(rt.pts.count) 点の道「\(rt.name)」を作った" + (randMarks ? "（目印にも置いた）" : "") + (walk ? "。歩き出す" : ""))
        model.changed()
    }
    /// 欄 a の文字を数にして入れる（簡易入力の時は 35 → 0.35 など。読めない時は元に戻す）
    func commit(_ a: Int) { if let v = CoordInput.parse(texts[a], simple: simple) { ci.set(a, max(-1, min(1, v))) } }
    func syncTexts() { for a in 0..<4 where focus != a { texts[a] = CustomRoutePanel.num(ci.v[a]) } }
    /// 欄に出す数：小数 4 桁まで、余分な 0 は消す（−0.999 が −1.00 に見えないように）
    static func num(_ v: Double) -> String {
        var t = String(format: "%.4f", v)
        while t.hasSuffix("0") { t.removeLast() }; if t.hasSuffix(".") { t += "0" }
        return t == "-0.0" ? "0.0" : t
    }
    func coordRow(_ a: Int) -> some View {
        HStack(spacing: 6) {
            Text(CustomRoutePanel.axisNames[a]).font(.system(size: 13, weight: .bold, design: .serif)).italic().foregroundStyle(CustomRoutePanel.axisColors[a]).frame(width: 14)
            Slider(value: Binding(get: { ci.v[a] }, set: { ci.set(a, ($0 * 100).rounded() / 100); syncTexts() }), in: -1...1)
            TextField("", text: $texts[a]).textFieldStyle(.roundedBorder).frame(width: 52).focused($focus, equals: a)
                #if os(iOS)
                .keyboardType(.numbersAndPunctuation)
                #endif
                .onSubmit { commit(a); focus = nil; syncTexts() }
                // 打っている間：変換した数を横に（簡易入力で 35 → 0.35 など）
                .overlay(alignment: .bottomTrailing) {
                    if focus == a, let v = CoordInput.parse(texts[a], simple: simple), String(format: "%g", v) != texts[a].trimmingCharacters(in: .whitespaces) {
                        Text(String(format: "→ %g", max(-1, min(1, v)))).font(.system(size: 10, weight: .bold)).foregroundStyle(CustomRoutePanel.marker)
                            .padding(.horizontal, 4).background(Space.panel.opacity(0.95), in: Capsule()).offset(y: 14).fixedSize().allowsHitTesting(false)
                    }
                }
            Text(ci.rank[a] > 0 ? RouteStore.nums[ci.rank[a] - 1] + (ci.rank[a] == 1 ? "最新" : "") + String(format: " ±%.2f", ci.lim[a])
                 : ci.free.count == 1 ? String(format: "自動 %@%.2f", ci.v[a] >= 0 ? "+" : "−", ci.rr) : "分け合う")
                .font(.system(size: 10)).foregroundStyle(ci.rank[a] > 0 ? Space.sky : Space.slate).frame(width: 74, alignment: .leading)
        }
    }
}
