// 角度を動かす遊び（ウェブ版 hypercube.html の「回転アニメ」「角度のプリセット」「角度の往復（A〜D）」と同じ決まり）
//   回転アニメ：X-W・Y-W・Z-W に入れた角度まで 1.2 秒で（空欄は今のまま。どの面も短いほうへ回る）
//   角度のプリセット：今の 6 つの角度に名前を付けて保存（このアプリに覚える）。押すとその角度へなめらかに
//   往復：停留点（A・B・C・D…）を、往復（A→B→C→D→C→B→A…）か ぐるっと（A→B→C→D→A…）でめぐる。最初に今の角度から A へ 0.8 秒で寄せる。
//     動き方：ばね（前の区間の終わりの位置と速さを続ける減衰振動）・ターン・単振動・ゆりかご・バウンド。片道 1 回だけ（A→B と B→A が交互）も
import Foundation
import simd
import MetalKit
import AVFoundation
import VideoToolbox
#if os(macOS)
import AppKit
#endif

/// 保存した角度（度）
struct AnglePreset: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var deg: [Double]                         // X-W・Y-W・Z-W・X-Y・X-Z・Y-Z
    var lock: Bool? = nil                     // 消せないようにする（前に保存したものには無いので省略できる形）
    var locked: Bool { lock ?? false }
    static let key = "origami.anglePresets"
    static func load() -> [AnglePreset] {
        guard let d = UserDefaults.standard.data(forKey: key), let a = try? JSONDecoder().decode([AnglePreset].self, from: d) else { return [] }
        return a
    }
    static func save(_ a: [AnglePreset]) { guard !SaveGuard.off else { return }; if let d = try? JSONEncoder().encode(a) { UserDefaults.standard.set(d, forKey: key) } }
}

/// 保存した角度の往復（停留点・1 区間の秒数・往復かぐるっとか・動き方）
struct PingPongPreset: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var stops: [[Double]]                     // 停留点（度。それぞれ X-W・Y-W・Z-W・X-Y・X-Z・Y-Z）
    var sec: Double
    var cycle: Bool
    var ease: String
    var spring: Double, turn: Double, sine: Double
    var lock: Bool? = nil
    var locked: Bool { lock ?? false }
    static let key = "origami.ppPresets"
    static func load() -> [PingPongPreset] {
        guard let d = UserDefaults.standard.data(forKey: key), let a = try? JSONDecoder().decode([PingPongPreset].self, from: d) else { return [] }
        return a
    }
    static func save(_ a: [PingPongPreset]) { guard !SaveGuard.off else { return }; if let d = try? JSONEncoder().encode(a) { UserDefaults.standard.set(d, forKey: key) } }
    var summary: String { String(format: "%d 点・%.1f 秒・", stops.count, sec) + (cycle ? "ぐるっと" : "往復") + "・" + (OrigamiState.ppEases.first { $0.0 == ease }?.1 ?? ease) }
}

/// 往復の途中のようす
struct PingPong {
    var from: [Double], A: [Double], pts: [[Double]], seq: [Int]
    var legSec: Double, t = 0.0, intro: Double, pj0: Double, pj1: Double, off0: Double, once: Bool
    var sp: (k: Int, x0: Double, v0: Double, zeta: Double)? = nil
}

extension OrigamiState {
    static let ppNames = ["A", "B", "C", "D", "E", "F", "G", "H"]
    static let ppEases: [(String, String)] = [("spring", "ばね"), ("turn", "ターン"), ("sine", "単振動"), ("cradle", "ゆりかご"), ("bounce", "バウンド")]
    var angles6: [Double] { [ax, ay, zw, xy, xz, yz] }
    var angles6Deg: [Double] { angles6.map { Self.wrapPi($0) * 180 / .pi } }
    /// 行き先の角度：なめらかに回っている途中なら、その行き先（途中の角度から次を決めると、前の回転が途中で止まって中途半端な角度が残る）
    var targetAngles6: [Double] { tween?.to ?? angles6 }
    var targetAngles6Deg: [Double] { targetAngles6.map { Self.wrapPi($0) * 180 / .pi } }
    func setAngles6(_ a: [Double]) { ax = a[0]; ay = a[1]; zw = a[2]; xy = a[3]; xz = a[4]; yz = a[5]; updateMats() }
    static func degText(_ d: [Double]) -> String { String(format: "%.0f・%.0f・%.0f｜%.0f・%.0f・%.0f", d[0], d[1], d[2], d[3], d[4], d[5]) }

    // ---- 回転アニメ ----
    func playRotAnim() {
        func target(_ s: String, _ cur: Double) -> Double {
            guard let n = Double(s.trimmingCharacters(in: .whitespaces)) else { return cur }   // 空欄・数でない時は今のまま
            return cur + Self.wrapPi(n * .pi / 180 - cur)
        }
        stopSpins(); stopPP(); cycling = false; presetPar = nil
        // 空欄の面は、回っている途中ならその行き先のまま（途中の角度で止めない）
        let g = targetAngles6
        let to = [target(animXW, g[0]), target(animYW, g[1]), target(animZW, g[2]), g[3], g[4], g[5]]
        tween = (angles6, to, 0, 1.2, projBlend, 0)                       // 手で決めた回転は遠近へ（ウェブ版と同じ）
    }
    /// 保存した角度（度）へなめらかに（投影：平行投影の時は W の角度が付いていれば平行）
    func animToAngles(_ deg: [Double]) {
        stopSpins(); stopPP(); cycling = false; presetPar = nil; xyManualOff = 0
        let to = deg.map { $0 * .pi / 180 }
        let turned = to[0..<3].contains { abs(Self.wrapPi($0)) > 0.02 }
        tween = (angles6, to, 0, 1.2, projBlend, !perspMode ? 1 : 0)
    }

    // ---- 角度のプリセット ----
    func savePreset() {
        let name = presetName.trimmingCharacters(in: .whitespaces)
        presets.append(AnglePreset(name: name.isEmpty ? "角度 \(presets.count + 1)" : name, deg: angles6Deg)); presetName = ""
        AnglePreset.save(presets)
    }
    func deletePreset(_ p: AnglePreset) { if p.locked { return }; presets.removeAll { $0.id == p.id }; AnglePreset.save(presets) }
    // ---- 角度のプリセットの編集（名前・6 つの角度・今の角度で上書き・ロック・並べかえ）----
    func savePresets() { AnglePreset.save(presets) }
    func overwritePreset(_ i: Int) { guard presets.indices.contains(i) else { return }; presets[i].deg = angles6Deg; savePresets() }
    func toggleLockPreset(_ i: Int) { guard presets.indices.contains(i) else { return }; presets[i].lock = !presets[i].locked; savePresets() }
    func movePreset(_ i: Int, _ d: Int) { let j = i + d; guard presets.indices.contains(i), presets.indices.contains(j) else { return }; presets.swapAt(i, j); savePresets() }

    // ---- 往復のプリセット（ウェブ版の「往復を保存」）：今の停留点・秒数・往復／ぐるっと・動き方に名前を付けて保存。押すとそれで往復を始める ----
    func currentPP(_ name: String) -> PingPongPreset {
        PingPongPreset(name: name, stops: ppStops, sec: ppSec, cycle: ppCycle, ease: ppEase, spring: ppSpring, turn: ppTurn, sine: ppSine)
    }
    func savePPPreset() {
        let name = ppPresetName.trimmingCharacters(in: .whitespaces)
        ppPresets.append(currentPP(name.isEmpty ? "往復 \(ppPresets.count + 1)" : name)); ppPresetName = ""
        PingPongPreset.save(ppPresets)
    }
    func savePPPresets() { PingPongPreset.save(ppPresets) }
    /// プリセットを今の往復に入れる（start なら往復を始める）
    func loadPPPreset(_ p: PingPongPreset, start: Bool) {
        guard p.stops.count >= 2 else { return }
        ppStops = p.stops; ppSec = p.sec; ppCycle = p.cycle; ppEase = p.ease; ppSpring = p.spring; ppTurn = p.turn; ppSine = p.sine
        if start { startPP(ppStops, once: false) }
    }
    func overwritePPPreset(_ i: Int) {
        guard ppPresets.indices.contains(i) else { return }
        var p = currentPP(ppPresets[i].name); p.id = ppPresets[i].id; p.lock = ppPresets[i].lock; ppPresets[i] = p; savePPPresets()
    }
    func deletePPPreset(_ p: PingPongPreset) { if p.locked { return }; ppPresets.removeAll { $0.id == p.id }; savePPPresets() }
    func toggleLockPP(_ i: Int) { guard ppPresets.indices.contains(i) else { return }; ppPresets[i].lock = !ppPresets[i].locked; savePPPresets() }
    func movePP(_ i: Int, _ d: Int) { let j = i + d; guard ppPresets.indices.contains(i), ppPresets.indices.contains(j) else { return }; ppPresets.swapAt(i, j); savePPPresets() }

    // ---- 往復 ----
    func ppSetStop(_ i: Int) { ppStops[i] = angles6Deg }
    func ppAddStop() { if ppStops.count < Self.ppNames.count { ppStops.append(angles6Deg) } }
    func ppRemoveStop(_ i: Int) { if ppStops.count > 2 { ppStops.remove(at: i) } }
    func ppReverse() { ppStops.reverse() }
    /// A〜D に超立方体の 4 つの見方（胞から・面から・辺から・頂点から）を入れる
    func ppFillViews() { ppStops = Self.views.map { [$0.a * 180 / .pi, $0.b * 180 / .pi, $0.c * 180 / .pi, 0, 0, 0] } }
    func ppToggle() { if pp != nil && !(pp!.once) { stopPP() } else { startPP(ppStops, once: false) } }
    /// 片道を 1 回だけ（押すたびに A→B と B→A が交互）
    func ppOnce() {
        guard ppStops.count >= 2 else { return }
        startPP(ppOnceFwd ? [ppStops[0], ppStops[1]] : [ppStops[1], ppStops[0]], once: true); ppOnceFwd.toggle()
    }
    func startPP(_ stops: [[Double]], once: Bool) {
        spinFold()                                                          // 形の回り（4D 仮想カメラ）は、往復の前にスライダーへ書き直す
        spinX = false; spinY = false; spinZW = false; cycling = false; tween = nil; playing = false; loop = false   // 3D の回し続けるはそのまま（見る向きを回す）
        let pts = stops.map { $0.map { $0 * .pi / 180 } }, cur = angles6, a = pts[0], n = pts.count
        let turned = pts.contains { q in q[0..<3].contains { abs(Self.wrapPi($0)) > 0.02 } }
        let atStart = zip(a, cur).allSatisfy { abs(Self.wrapPi($0 - $1)) < 0.003 } && abs(xyManualOff) < 0.003
        var seq = Array(0..<n)
        if !(ppCycle && n > 2) { for i in stride(from: n - 2, through: 1, by: -1) { seq.append(i) } }   // 往復：端で折り返す（2 つなら A→B→A）
        pp = PingPong(from: cur, A: zip(a, cur).map { $1 + Self.wrapPi($0 - $1) }, pts: pts, seq: seq, legSec: max(0.1, ppSec),
                      intro: atStart ? 0 : 0.8, pj0: projBlend, pj1: !perspMode ? 1 : 0, off0: xyManualOff, once: once)
        ppRunning = true
    }
    func stopPP() {
        guard let P = pp else { return }
        pp = nil; ppRunning = false
        presetPar = P.pj1; presetHold = SIMD3(ax, ay, zw)                // 投影は、W を動かすまでそのまま
        // 往復の間に回した見る向き（view3）を X-Y・X-Z・Y-Z に入れて、見た目を変えずに元にもどす
        if view3 != matrix_identity_double4x4 {
            let prev = [xy, xz, yz], r = Self.decompose(view3 * Self.R(1, 2, yz) * Self.R(0, 2, xz) * Self.R(0, 1, xy), prev)
            xy = r[0]; xz = r[1]; yz = r[2]; xyManualOff = Self.wrapPi(xyManualOff + Self.wrapPi(xy - prev[0]))
            view3 = matrix_identity_double4x4; updateMats()
        }
    }
    /// 区間の進み u（0→1）を位置（0→1）へ。ばねは別（前の区間から続ける）
    func ppEaseF(_ u: Double) -> Double {
        switch ppEase {
        case "turn":
            let k = 1 - pow(10, -(0.5 + 2.5 * ppTurn))
            return 0.5 - asin(k * cos(.pi * u)) / (2 * asin(k))
        case "cradle": return u - sin(2 * .pi * u) / (2 * .pi)
        case "bounce":
            let n1 = 7.5625, d1 = 2.75
            if u < 1 / d1 { return n1 * u * u }
            if u < 2 / d1 { let v = u - 1.5 / d1; return n1 * v * v + 0.75 }
            if u < 2.5 / d1 { let v = u - 2.25 / d1; return n1 * v * v + 0.9375 }
            let v = u - 2.625 / d1; return n1 * v * v + 0.984375
        default:                                                          // 単振動（緩やかさで、端で加速も 0 の形と混ぜる）
            let a = (1 - cos(.pi * u)) / 2, b = u - sin(2 * .pi * u) / (2 * .pi)
            return a + (b - a) * (1 - ppSine)
        }
    }
    /// 目標 T へ向かう減衰ばねの、時間 tau 後の位置と速さ
    static func springLeg(_ x0: Double, _ v0: Double, _ T: Double, _ tau: Double, _ zeta: Double, _ omega: Double) -> (Double, Double) {
        let wd = omega * sqrt(1 - zeta * zeta), a = zeta * omega, e0 = x0 - T, B = (v0 + a * e0) / wd
        let ex = exp(-a * tau), c = cos(wd * tau), sn = sin(wd * tau)
        return (T + ex * (e0 * c + B * sn), ex * (-a * (e0 * c + B * sn) + (-e0 * wd * sn + B * wd * c)))
    }
    func tickPP(_ dt: Double) {
        guard var P = pp else { return }
        // 4D の回し続ける・周回が入ったら往復を止める（3D の回し続けるは、往復の上から見る向きを回すので止めない）
        if spinX || spinY || spinZW || cycling { stopPP(); return }
        P.t += dt
        if P.t < P.intro {                                                // 今の角度から A へ
            let f = Self.smoother(P.t / P.intro)
            setAngles6(zip(P.from, P.A).map { $0 + ($1 - $0) * f })
            projBlend = P.pj0 + (P.pj1 - P.pj0) * f; xyManualOff = P.off0 * (1 - f)
            pp = P; return
        }
        projBlend = P.pj1; xyManualOff = 0
        let u = (P.t - P.intro) / P.legSec, L = P.seq.count
        func leg(_ k: Int) -> ([Double], [Double]) { (P.pts[P.seq[((k % L) + L) % L]], P.pts[P.seq[(((k + 1) % L) + L) % L]]) }
        func place(_ k: Int, _ f: Double) { let (p0, p1) = leg(k); setAngles6(zip(p0, p1).map { Self.wrapPi($0 + Self.wrapPi($1 - $0) * f) }) }
        func endAt(_ k: Int) { setAngles6(leg(k).1.map { Self.wrapPi($0) }) }
        if ppEase == "spring" {                                           // ばね：区間が短いほど減衰を弱めて、よく弾む
            let zeta = max(0.12, (0.85 - 0.55 * ppSpring) * min(1, sqrt(P.legSec / 3))), omega = 4 / (0.85 * P.legSec * zeta)
            if P.once {
                let (f, v) = Self.springLeg(0, 0, 1, max(0, u) * P.legSec, zeta, omega)
                if u >= 1 && ((abs(f - 1) < 0.002 && abs(v) < 0.02) || u >= 1.6) { endAt(0); pp = P; stopPP(); return }
                place(0, f); pp = P; return
            }
            let k = max(0, Int(floor(u)))
            if P.sp == nil || P.sp!.k > k || P.sp!.zeta != zeta { P.sp = (0, 0, 0, zeta) }
            while P.sp!.k < k {                                           // 前の区間の終わり（行き過ぎと速さ）を次へ。折り返す区間は向きを反対に
                let r = Self.springLeg(P.sp!.x0, P.sp!.v0, 1, P.legSec, zeta, omega), kk = P.sp!.k + 1
                let turn = P.seq[((kk + 1) % L + L) % L] == P.seq[((kk - 1) % L + L) % L]
                P.sp = (kk, turn ? 1 - r.0 : r.0 - 1, turn ? -r.1 : r.1, zeta)
            }
            let (f, _) = Self.springLeg(P.sp!.x0, P.sp!.v0, 1, (u - Double(k)) * P.legSec, zeta, omega)
            place(k, f); pp = P; return
        }
        if P.once && u >= 1 { endAt(0); pp = P; stopPP(); return }
        let k = Int(floor(u))
        place(k, ppEaseF(u - Double(k))); pp = P
    }
}

// 録画：画面で起きていること（展開・回転・積分など）を、動画にする（下のバーの「● 録画」）。記録 → 描き直し（球面さんぽと同じ考え）。
//   録画中：アプリはふつうの速さで動く（1 秒は 1 秒）。毎コマ、状態（OrigamiState の値ほぼ全部と玉）の変わった所と、マウスの場所だけを記録する（軽い）。
//   止めたら：録り始めの状態にもどして、記録を 1 コマずつ当てはめながら、裏で高い解像度で描き直して 60 コマの動画にする（バーに %）。終わったら、止めた時の状態にもどす。
//   形だけ（絵の窓だけ）の時は、動きのない前後（と途中の長い止まり）を切る（自動の編集）。
//   描き直せないもの：水（4D の水の流れは GPU の中、3D の水も）は記録していないので、今の形のまま写る。
//   動画は「ムービー／次元おりがみ」に .mov（HEVC）で。終わると Finder で見せる

/// 記録する 1 つの値（名前・読む・書く・同じか）。OrigamiState.recPropList・BallSim.recPropList で一覧にする
protocol RecProp { var name: String { get }; var eq: Bool { get }; func get(_ o: AnyObject) -> Any; func set(_ o: AnyObject, _ v: Any); func same(_ a: Any, _ b: Any) -> Bool
    /// 記録のコマとコマの間（u：0〜1）の値。混ぜられない値は nil（前のコマのまま）
    func mix(_ a: Any, _ b: Any, _ u: Double) -> Any? }
extension RecProp { func mix(_ a: Any, _ b: Any, _ u: Double) -> Any? { nil } }
/// 混ぜられる値（数・ベクトル・行列・その並び）。大きく跳んだ所（角度の一周の折り返し・はね返りなど）は混ぜない
protocol RecMix { static func recMix(_ a: Self, _ b: Self, _ u: Double) -> Self? }
extension Double: RecMix { static func recMix(_ a: Double, _ b: Double, _ u: Double) -> Double? { a.isFinite && b.isFinite && abs(b - a) <= 3 ? a + (b - a) * u : nil } }
extension Float: RecMix { static func recMix(_ a: Float, _ b: Float, _ u: Double) -> Float? { a.isFinite && b.isFinite && abs(b - a) <= 3 ? a + (b - a) * Float(u) : nil } }
extension SIMD2: RecMix where Scalar == Double { static func recMix(_ a: Self, _ b: Self, _ u: Double) -> Self? { simd_reduce_max(simd_abs(b - a)) <= 3 ? a + (b - a) * u : nil } }
extension SIMD3: RecMix where Scalar == Double { static func recMix(_ a: Self, _ b: Self, _ u: Double) -> Self? { simd_reduce_max(simd_abs(b - a)) <= 3 ? a + (b - a) * u : nil } }
extension SIMD4: RecMix where Scalar == Double { static func recMix(_ a: Self, _ b: Self, _ u: Double) -> Self? { simd_reduce_max(simd_abs(b - a)) <= 3 ? a + (b - a) * u : nil } }
extension simd_double4x4: RecMix { static func recMix(_ a: Self, _ b: Self, _ u: Double) -> Self? { a + (b - a) * u } }
extension Array: RecMix where Element: RecMix {
    static func recMix(_ a: Self, _ b: Self, _ u: Double) -> Self? {
        guard a.count == b.count else { return nil }
        var r = a; for i in a.indices { guard let m = Element.recMix(a[i], b[i], u) else { return nil }; r[i] = m }; return r
    }
}
struct RecPropL<R: AnyObject, V: Equatable & RecMix>: RecProp {
    let name: String, k: ReferenceWritableKeyPath<R, V>
    var eq: Bool { true }
    func get(_ o: AnyObject) -> Any { (o as! R)[keyPath: k] }
    func set(_ o: AnyObject, _ v: Any) { let r = o as! R, x = v as! V; if r[keyPath: k] != x { r[keyPath: k] = x } }
    func same(_ a: Any, _ b: Any) -> Bool { (a as! V) == (b as! V) }
    func mix(_ a: Any, _ b: Any, _ u: Double) -> Any? { V.recMix(a as! V, b as! V, u) }
}
struct RecPropE<R: AnyObject, V: Equatable>: RecProp {
    let name: String, k: ReferenceWritableKeyPath<R, V>
    var eq: Bool { true }
    func get(_ o: AnyObject) -> Any { (o as! R)[keyPath: k] }
    func set(_ o: AnyObject, _ v: Any) { let r = o as! R, x = v as! V; if r[keyPath: k] != x { r[keyPath: k] = x } }
    func same(_ a: Any, _ b: Any) -> Bool { (a as! V) == (b as! V) }
}
struct RecPropD<R: AnyObject>: RecProp {
    let name: String, k: ReferenceWritableKeyPath<R, Double>
    var eq: Bool { true }
    static func eqD(_ a: Double, _ b: Double) -> Bool { a == b || (a.isNaN && b.isNaN) }
    func get(_ o: AnyObject) -> Any { (o as! R)[keyPath: k] }
    func set(_ o: AnyObject, _ v: Any) { let r = o as! R, x = v as! Double; if !Self.eqD(r[keyPath: k], x) { r[keyPath: k] = x } }
    func same(_ a: Any, _ b: Any) -> Bool { Self.eqD(a as! Double, b as! Double) }
    func mix(_ a: Any, _ b: Any, _ u: Double) -> Any? { Double.recMix(a as! Double, b as! Double, u) }
}
/// 比べられない値（組・動きの途中の印など）：毎コマ記録して、毎コマ書く
struct RecPropA<R: AnyObject, V>: RecProp {
    let name: String, k: ReferenceWritableKeyPath<R, V>
    var eq: Bool { false }
    func get(_ o: AnyObject) -> Any { (o as! R)[keyPath: k] }
    func set(_ o: AnyObject, _ v: Any) { (o as! R)[keyPath: k] = v as! V }
    func same(_ a: Any, _ b: Any) -> Bool { false }
}
func recProp<R: AnyObject, V: Equatable>(_ n: String, _ k: ReferenceWritableKeyPath<R, V>) -> RecProp { RecPropE(name: n, k: k) }
func recProp<R: AnyObject>(_ n: String, _ k: ReferenceWritableKeyPath<R, Double>) -> RecProp { RecPropD(name: n, k: k) }
func recProp<R: AnyObject, V: Equatable & RecMix>(_ n: String, _ k: ReferenceWritableKeyPath<R, V>) -> RecProp { RecPropL(name: n, k: k) }
func recProp<R: AnyObject, V>(_ n: String, _ k: ReferenceWritableKeyPath<R, V>) -> RecProp { RecPropA(name: n, k: k) }

/// マウス：表の窓の中の割合（下が 0）・どの絵の窓の上か（n×10＋role、なければ −1）とその中の割合・押しているか
struct RecMouse { var p: CGPoint; var pane: Int; var q: CGPoint; var down: Bool }
/// 記録の 1 コマ：録り始めからの時刻・変わった値（番号と値）・動いたか（見た目の値が変わったか）・マウス
struct RecFrame { var t: Double; var ch: [(Int, Any)]; var move: Bool; var mouse: RecMouse? }

/// 裏で描く絵の窓（形だけの時）：自分の描く道具と、自分のカメラ（寄り・真ん中）
final class RecOffPane {
    let r: OrigamiRenderer, rect: CGRect
    var dist: Double? = nil, center: SIMD2<Double>? = nil
    var tex: MTLTexture? = nil
    init(r: OrigamiRenderer, rect: CGRect) { self.r = r; self.rect = rect }
}

final class OrigamiRecorder: ObservableObject {
    static let shared = OrigamiRecorder()
    static let fps = 60
    private static func pref<T>(_ k: String, _ d: T) -> T { UserDefaults.standard.object(forKey: "origami.rec." + k) as? T ?? d }
    private static func save(_ k: String, _ v: Any) { guard !SaveGuard.off else { return }; UserDefaults.standard.set(v, forKey: "origami.rec." + k) }
    @Published var with3D: Bool = pref("with3D", true) { didSet { Self.save("with3D", with3D) } }      // 左の窓（3D のたとえ）も入れる
    @Published var maxSec: Double = pref("maxSec", 60.0) { didSet { Self.save("maxSec", maxSec) } }   // 最長（秒）。ここで自動で止める
    @Published var scale: Double = pref("scale", 1.0) { didSet { Self.save("scale", scale) } }         // 大きさ：画面の画素の何倍か（1 ＝ 画面と同じ細かさ）
    @Published var mode: Int = pref("mode", 0) { didSet { Self.save("mode", mode) } }   // 0 形だけ（窓の並びのまま）・1 UI ごと（全画面の大きさの裏の窓で）
    @Published var wide: Bool = pref("wide", false) { didSet { Self.save("wide", wide) } }   // UI ごとの時：16:9 にする（切：画面の縦横のまま）
    @Published var trim: Int = pref("trim", 2) { didSet { Self.save("trim", trim) } }   // 形だけの時、動きのない所を切る：0 切らない・1 前後だけ・2 前後と途中の長い止まり
    @Published var quick: Bool = pref("quick", true) { didSet { Self.save("quick", quick) } }   // 形だけの書き出し方：入＝録りながらその場で（すぐ・軽い）・切＝あとで描き直す（なめらか 60）   // 形だけの時、動きのない所を切る：0 切らない・1 前後だけ・2 前後と途中の長い止まり
    @Published private(set) var recording = false
    @Published private(set) var rendering = false
    @Published private(set) var shownSec = 0                                    // バーに出す秒（1 秒ごとにだけ変える＝バーを毎コマ描き直さない）
    @Published private(set) var pct = 0                                         // 書き出しの進み（%）
    @Published var message = ""
    private var writing = false

    // ---- 記録 ----
    private weak var st: OrigamiState?
    private var slots: [(o: AnyObject, p: RecProp)] = []
    private var prev: [Any] = [], base: [Any] = [], endSnap: [Any] = []
    private var recs: [RecFrame] = []
    private var t0 = 0.0, renderT0 = 0.0
    private var camStart: (d: [Double], c: [SIMD2<Double>]) = ([], [])
    private var defs: [(n: Int, role: Int, rect: CGRect)] = []                 // 形だけ：録り始めの絵の窓の並び
    /// 動きに数えない値（いつも少しずつ変わる時計など。動いているかは見た目の値で決める）
    static let stillNames: Set<String> = ["flashT", "markFlashT"]          // 光の波・目印の光の時計（光り終わっても数え続ける）
    var recSeconds: Double { recs.last?.t ?? 0 }

    // ---- 書き出し ----
    private var plan: [(j: Int, u: Double)] = []                              // 動画の 1 コマごとの、記録のコマ番号と次のコマへの割合（間をなめらかに）
    private var planAt = 0, applied = -1, warm = 0, pending = false, cutSec = 0.0
    private var work: [Any] = []
    private var offPanes: [RecOffPane] = []
    private var writer: AVAssetWriter? = nil, vIn: AVAssetWriterInput? = nil, adaptor: AVAssetWriterInputPixelBufferAdaptor? = nil
    private var cache: CVMetalTextureCache? = nil
    private var url: URL? = nil
    private(set) var outW = 0, outH = 0, k = 2.0
    private var union = CGRect.zero                                            // 録り始めの窓の場所（窓の座標）。動画の枠はこれに合わせる
    private var queue: MTLCommandQueue? = nil
    private var frames = 0
    private let wq = DispatchQueue(label: "origami.rec.write")
    private let sem = DispatchSemaphore(value: 3)
    #if os(macOS)
    var hostPanes: [WeakPane] = []                                              // UI ごと：裏の窓の絵の窓（貼る板）
    var hostWin: NSWindow? = nil, hostView: NSView? = nil, liveWin: NSWindow? = nil
    var hostSize = CGSize.zero, hostFlip = ProcessInfo.processInfo.environment["ORIGAMI_RECNOFLIP"] == nil   // layer.render は上下さかさに写るので返す
    var clicks: [(t: Double, p: CGPoint)] = [], wasDown = false
    var hostEvent: MTLEvent? = nil, hostEvN: UInt64 = 0
    var probeBuf: [UInt8] = [], probePrev: [UInt8] = [], uiB: [UInt8] = [], uiW: [UInt8] = []
    var uiTex: MTLTexture? = nil, compPipeState: MTLRenderPipelineState? = nil
    var uiStat: (Double, Double, Int, Int) = (0, 0, 0, 0)
    #else
    func closeHost() {}
    #endif

    /// 録る窓：この状態の窓で、出ていて大きさのあるもの（左の窓を入れない時は、いちばん左の窓＝vix 0 を除く）
    private func panes(_ st: OrigamiState, _ views: [MTKView]) -> [(MTKView, OrigamiRenderer, CGRect)] {
        var a: [(MTKView, OrigamiRenderer, CGRect)] = []
        for v in views {
            guard let r = v.delegate as? OrigamiRenderer, r.st === st, v.window != nil, !v.isHidden, v.bounds.width > 4, v.bounds.height > 4 else { continue }
            a.append((v, r, v.convert(v.bounds, to: nil)))
        }
        if !with3D && a.count > 1 { a.removeAll { $0.1.vix == 0 } }
        return a
    }

    /// 録り始める：今の状態をまるごと覚えて、あとは毎コマ変わった所だけ
    func start(_ st: OrigamiState, _ views: [MTKView]) {
        guard !recording, !rendering, !writing else { return }
        let ps = panes(st, views)
        guard let first = ps.first else { message = "録る窓が見つかりませんでした"; return }
        #if os(macOS)
        liveWin = first.0.window
        #endif
        if mode == 0 {
            union = ps.dropFirst().reduce(first.2) { $0.union($1.2) }
            #if os(macOS)
            let back = Double(first.0.window?.backingScaleFactor ?? 2)
            #else
            let back = Double(first.0.contentScaleFactor)
            #endif
            k = back * scale
            if quick { k = Double(first.0.drawableSize.width) / max(1, Double(first.0.bounds.width)) }   // すぐ（録りながら）：画面に描いた絵をそのまま使うので、画面の細かさ（自動の細かさもそのまま）
            let lim = 7680.0                                                     // 動画の 1 辺の上限
            k = min(k, lim / Double(union.width), lim / Double(union.height))
            outW = Int(Double(union.width) * k) / 2 * 2; outH = Int(Double(union.height) * k) / 2 * 2
            guard outW >= 16, outH >= 16 else { message = "窓が小さすぎます"; return }
            defs = ps.map { ($0.1.n, $0.1.role, $0.2) }
        }
        self.st = st
        slots = OrigamiState.recPropList().map { (st as AnyObject, $0) } + BallSim.recPropList().map { (st.balls4 as AnyObject, $0) } + BallSim.recPropList().map { (st.balls3 as AnyObject, $0) }
        base = slots.map { $0.p.get($0.o) }; prev = base; recs = []; recs.reserveCapacity(Int(maxSec) * 62)
        camStart = (st.dist, st.center)
        quickOn = false
        if mode == 0 && quick {                                              // その場で：今すぐ書き出しを始める
            guard openWriter(first.1.device) else { return }
            quickOn = true; frames = 0; eTrim = trim
            liveViews = ps.map { WeakMTK(v: $0.0) }; liveNext = 0; liveMove = false; liveCarry = 0
            for (v, _, _) in ps { v.framebufferOnly = false }                // 描いた絵を動画の板へ写せるように
            wq.async { self.eT = 0; self.eHold = nil; self.eHeld = 0; self.eRun = 0; self.eLead = true; self.eCut = 0 }
        }
        t0 = st.lastTickT > 0 ? st.lastTickT : CACurrentMediaTime(); shownSec = 0; message = ""; recording = true; writing = quickOn
        memNote("録り始め")
        if PerfTest.on { print("録画の確かめ：記録する値 \(slots.count) 個（比べられない値 \(slots.filter { !$0.p.eq }.count) 個：\(slots.filter { !$0.p.eq }.map { $0.p.name }.joined(separator: " "))）") }
    }

    /// 記録の 1 コマ（時計が動かして窓を描いたあと）：変わった値とマウスだけ
    private var recCost = 0.0, recCh = 0
    func record(_ st: OrigamiState, _ views: [MTKView]) {
        guard recording else { return }
        let c0 = CACurrentMediaTime()
        var ch: [(Int, Any)] = [], mv = false
        for i in slots.indices {
            let s = slots[i], v = s.p.get(s.o)
            if !s.p.same(prev[i], v) {
                ch.append((i, v)); prev[i] = v
                if s.p.eq && !Self.stillNames.contains(s.p.name) { mv = true }
            }
        }
        var m: RecMouse? = nil
        #if os(macOS)
        if mode == 1 { m = mouseNow(st) }
        #endif
        let t = max(recs.last.map { $0.t + 1e-4 } ?? 0, (st.lastTickT > 0 ? st.lastTickT : c0) - t0)   // 時計が動かした時刻（このコマが画面に出る時刻）で：間を混ぜる割合がそろう
        if quickOn {                                                         // その場で：今のコマを描いて足す（記録は時刻と動きだけ）
            let dt = t - (recs.last?.t ?? (t - 1.0 / Double(Self.fps)))
            recs.append(RecFrame(t: t, ch: [], move: mv, mouse: nil))
            endLive(dt: dt, move: mv)
        } else {
            recs.append(RecFrame(t: t, ch: ch, move: mv, mouse: m))
        }
        if Int(t) != shownSec { shownSec = Int(t) }
        recCost += CACurrentMediaTime() - c0; recCh += ch.count
        if PerfTest.on && recs.count % 60 == 0 {
            var cnt: [String: Int] = [:]
            for f in recs.suffix(60) { for (i, _) in f.ch where slots[i].p.eq { cnt[slots[i].p.name, default: 0] += 1 } }
            print(String(format: "録画の確かめ：記録 %d コマ・1 コマ %.3f ミリ秒・変わった値 1 コマ %.1f 個・動き %@・よく変わる %@", recs.count, recCost / 60 * 1000, Double(recCh) / 60,
                         recs.suffix(60).contains { $0.move } ? "あり" : "なし", cnt.filter { $0.value >= 50 }.keys.sorted().joined(separator: " ")))
            recCost = 0; recCh = 0
        }
        if t >= maxSec { stop(save: true, note: String(format: "最長の %.0f 秒になったので止めました。", maxSec)) }
    }

    /// 確かめ：このアプリの使っているメモリ（MB）
    static func memMB() -> Double {
        var info = task_vm_info_data_t(), cnt = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(cnt)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &cnt) } }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }
    func memNote(_ s: String) { if PerfTest.on { print(String(format: "録画の確かめ：メモリ %@ %.0f MB・描く道具 %d", s, Self.memMB(), OrigamiRenderer.alive)) } }

    /// 録画も書き出しもしていない時に f（確かめで、書き終わるまで終わらないように）
    static func whenIdle(_ f: @escaping () -> Void) {
        if shared.recording || shared.rendering || shared.writing { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { whenIdle(f) } } else { f() }
    }

    /// 止める：save ＝ 描き直して動画に・false ＝ やめる（記録も書き出し途中の動画も捨てる）
    func stop(save: Bool, note: String = "") {
        if rendering { if !save { cancelRender() }; return }
        guard recording, let st else { return }
        recording = false
        if quickOn { stopQuick(save: save, note: note); return }
        guard save, recs.count >= 2 else { recs = []; message = save ? "短すぎて録れませんでした" : "録画をやめました（動画は作っていません）"; return }
        beginRender(st, note)
    }

    // ---- 描き直し ----
    private var note = ""
    private func beginRender(_ st: OrigamiState, _ note: String) {
        self.note = note
        endSnap = slots.map { $0.p.get($0.o) }
        // 動画の 1 コマ（1/60 秒ごと）に、その時刻までの最後の記録のコマを当てる
        let n = Int(recSeconds * Double(Self.fps)) + 1
        var p: [(j: Int, u: Double)] = [], mo: [Bool] = [], j = 0, last = -1
        for f in 0..<n {
            let tt = Double(f) / Double(Self.fps)
            while j + 1 < recs.count && recs[j + 1].t <= tt + 1e-6 { j += 1 }
            var u = 0.0                                                      // 記録は描けた回数だけ（重いと 1 秒 40 回など）。間の時刻は次のコマへの割合で混ぜる
            if j + 1 < recs.count { let gap = recs[j + 1].t - recs[j].t; if gap > 1e-6 && gap < 0.12 { u = max(0, min(1, (tt - recs[j].t) / gap)) } }
            p.append((j, u)); mo.append(last >= 0 && j > last && recs[(last + 1)...j].contains { $0.move }); last = j
        }
        cutSec = 0
        if mode == 0 && trim > 0, let a = mo.firstIndex(of: true), let b = mo.lastIndex(of: true) {
            var keep = [Bool](repeating: true, count: n)
            let lead = max(0, a - 24), tail = min(n - 1, b + 36)             // 動き出す 0.4 秒前から・止まって 0.6 秒あとまで
            for f in 0..<lead { keep[f] = false }
            if tail + 1 < n { for f in (tail + 1)..<n { keep[f] = false } }
            if trim == 2 {                                                   // 途中の 2 秒より長い止まりは、はじめの 0.3 秒と終わりの 0.3 秒だけ残す
                var f = a
                while f <= b {
                    if mo[f] { f += 1; continue }
                    var g = f; while g + 1 <= b && !mo[g + 1] { g += 1 }
                    if g - f + 1 > 120 { for h in (f + 18)...(g - 18) { keep[h] = false } }
                    f = g + 1
                }
            }
            cutSec = Double(keep.filter { !$0 }.count) / Double(Self.fps)
            p = zip(p, keep).filter { $0.1 }.map { $0.0 }
        }
        plan = p
        // 録り始めの状態へ
        work = base; applied = 0
        for f in 0...0 { for (i, v) in recs[f].ch { work[i] = v } }
        applyWork()
        guard let dev = MTLCreateSystemDefaultDevice() else { message = "描き直しを始められませんでした"; return }
        #if os(macOS)
        if mode == 1 { startHost(st, dev); guard hostView != nil else { return } }
        #endif
        if mode == 0 {
            offPanes = defs.compactMap { d in
                guard let r = OrigamiRenderer(n: d.n, state: st, device: dev) else { return nil }
                r.role = d.role; return RecOffPane(r: r, rect: d.rect)
            }
        }
        guard openWriter(dev) else { closeHost(); offPanes = []; restoreEnd(); return }
        planAt = 0; pending = false; warm = mode == 1 ? 3 : 1; frames = 0; pct = 0
        renderT0 = CACurrentMediaTime(); rendering = true; writing = true
        memNote("描き直し始め")
        message = note + "書き出し中…"
        if PerfTest.on { print(String(format: "録画の確かめ：記録 %d コマ（%.2f 秒）→ 動画 %d コマ・切った %.1f 秒", recs.count, recSeconds, plan.count, cutSec)) }
    }
    /// 記録の work をそのまま状態へ（同じ値は書かない）
    private func applyWork() { for i in slots.indices { slots[i].p.set(slots[i].o, work[i]) }; st?.live.objectWillChange.send() }
    private func advance(to pu: (j: Int, u: Double)) {
        let j = pu.j
        if j > applied { for f in (applied + 1)...j { for (i, v) in recs[f].ch { work[i] = v } }; applied = j }
        for i in slots.indices { slots[i].p.set(slots[i].o, work[i]) }
        if pu.u > 0.001 && j + 1 < recs.count {                              // 次の記録のコマへ少し混ぜる（数・角度・行列・玉の場所）
            for (i, v) in recs[j + 1].ch { if let m = slots[i].p.mix(work[i], v, pu.u) { slots[i].p.set(slots[i].o, m) } }
        }
        st?.live.objectWillChange.send()
    }
    private func restoreEnd() { for i in slots.indices { slots[i].p.set(slots[i].o, endSnap[i]) }; st?.live.objectWillChange.send() }

    /// 書き出しの 1 歩（時計の 1 回ごと。時間は進めない）：前の歩で当てはめた状態を描いて足し、次のコマを当てはめる（UI が書きかわるのを 1 回待つ）
    func renderStep(_ st: OrigamiState) {
        guard rendering else { return }
        if warm > 0 { warm -= 1; if warm == 0, !plan.isEmpty { advance(to: plan[0]); pending = true; shownSec = Int(recs[plan[0].j].t) }; return }
        if pending {
            advance(to: plan[planAt])                                        // 表の窓を描くと、描く時に計算する値が表の窓の分に書きかわる（6 コマごとにガクッ）ので、描く直前にもう一度当てはめる
            let j = plan[planAt].j
            let now = t0 + recs[j].t, dt = 1.0 / Double(Self.fps)
            #if os(macOS)
            if mode == 1 { captureHost(st, now: now, dt: dt, mouse: recs[j].mouse) } else { captureOff(st, now: now, dt: dt) }
            #else
            captureOff(st, now: now, dt: dt)
            #endif
            planAt += 1; pending = false
            let p = plan.isEmpty ? 100 : planAt * 100 / plan.count
            if p != pct { pct = p }
            if PerfTest.on && planAt % 60 == 0 { print(String(format: "録画の確かめ：書き出し %d / %d コマ（%.1f 秒）", planAt, plan.count, CACurrentMediaTime() - renderT0)) }
        }
        if planAt >= plan.count { finishRender(); return }
        advance(to: plan[planAt]); pending = true
        let sec = Int(recs[plan[planAt].j].t)                                 // 裏の窓のバーは、録っていた時の秒を出す
        if sec != shownSec { shownSec = sec }
    }

    private func finishRender() {
        rendering = false
        memNote("描き直し終わり")
        restoreEnd(); closeHost(); offPanes = []
        if PerfTest.on { DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.memNote("捨てて 1 秒あと") } }
        guard let wr = writer else { writing = false; return }
        let u = url, n = frames, vi = vIn, note = note + (cutSec > 0.05 ? String(format: "動きのない所を %.1f 秒 切りました。", cutSec) : "")
        writer = nil; vIn = nil; adaptor = nil; queue = nil; recs = []     // 板の置き場（cache）は捨てない：書き出し中の板があとで返ってくる（先に捨てると落ちる）
        let sm = sem
        DispatchQueue.global(qos: .userInitiated).async {                   // まだ GPU で描いているコマが書き終わるのを待ってから閉じる（書く糸の外で待つ）
            for _ in 0..<3 { sm.wait() }; for _ in 0..<3 { sm.signal() }
            self.wq.async { vi?.markAsFinished(); self.finishWriter(wr, u, Double(n) / Double(Self.fps), note) }
        }
    }
    private func cancelRender() {
        rendering = false
        restoreEnd(); closeHost(); offPanes = []; recs = []
        let wr = writer, u = url, sm = sem
        writer = nil; vIn = nil; adaptor = nil; queue = nil
        message = "書き出しをやめました（動画は作っていません）"
        DispatchQueue.global(qos: .userInitiated).async {
            for _ in 0..<3 { sm.wait() }; for _ in 0..<3 { sm.signal() }
            self.wq.async { wr?.cancelWriting(); if let u { try? FileManager.default.removeItem(at: u) }; DispatchQueue.main.async { self.writing = false } }
        }
    }
    private func finishWriter(_ wr: AVAssetWriter, _ u: URL?, _ sec: Double, _ note: String) {
        wr.finishWriting { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.writing = false
                if wr.status == .completed, let u {
                    self.message = note + String(format: "保存しました（%.1f 秒・%d×%d）：ムービー／次元おりがみ", sec, self.outW, self.outH)
                    #if os(macOS)
                    if !PerfTest.on { NSWorkspace.shared.activateFileViewerSelecting([u]) }
                    #endif
                } else { self.message = "書き出しに失敗しました：\(wr.error?.localizedDescription ?? "")" }
                if PerfTest.on { print("録画の確かめ：" + self.message + "（" + (u?.path ?? "") + "）") }
            }
        }
    }

    // ---- その場で（形だけ）：録りながら描いて足す。止まっている間は足さずに最後の 1 枚だけ持ち、動き出したら残す長さだけ置く（＝録りながら止まりを切る） ----
    private var quickOn = false, eTrim = 0
    private var eT = 0.0, eHold: CVPixelBuffer? = nil, eHeld = 0.0, eRun = 0.0, eLead = true, eCut = 0.0   // 書く糸だけで使う
    /// 画面の窓の、動画の 1 コマ（窓が描くたびに、その窓の絵を写す。全部の窓が GPU で終わったら動画に足す）
    final class LiveFrame {
        let pb: CVPixelBuffer, cvt: CVMetalTexture, dst: MTLTexture, ad: AVAssetWriterInputPixelBufferAdaptor, vi: AVAssetWriterInput
        var n = 0, done = 0, expected = -1, dt = 0.0, mv = false, fed = false
        init(pb: CVPixelBuffer, cvt: CVMetalTexture, dst: MTLTexture, ad: AVAssetWriterInputPixelBufferAdaptor, vi: AVAssetWriterInput) { self.pb = pb; self.cvt = cvt; self.dst = dst; self.ad = ad; self.vi = vi }
    }
    struct WeakMTK { weak var v: MTKView? }
    private var liveNext = 0.0, liveMove = false, liveCarry = 0.0
    private var liveFrame: LiveFrame? = nil, liveViews: [WeakMTK] = []
    /// すぐ（録りながら）の間：窓は止まっていても毎コマ描く・自動の細かさを変えない
    var liveOn: Bool { quickOn && recording }
    /// 時計の 1 回のはじめ（窓を描く前）：動画の板を 1 枚用意
    func beginLive() {
        guard liveOn, liveFrame == nil, let ad = adaptor, let vi = vIn, let pool = ad.pixelBufferPool, let cache else { return }
        // 1 秒 60 コマまで（144Hz などの画面では、間のコマは動画に入れない＝前のコマを長く）
        let tn = (st?.lastTickT ?? 0) > 0 ? st!.lastTickT : CACurrentMediaTime()
        if tn + 0.004 < liveNext { return }
        liveNext = max(liveNext + 1.0 / Double(Self.fps), tn)
        var pbo: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pbo) == kCVReturnSuccess, let pb = pbo else { return }
        var cvo: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, pb, nil, .bgra8Unorm, outW, outH, 0, &cvo)
        guard let cvt = cvo, let dst = CVMetalTextureGetTexture(cvt) else { return }
        sem.wait()                                                           // 先に出したコマが 3 つたまっていたら、1 つ終わるまで待つ
        liveFrame = LiveFrame(pb: pb, cvt: cvt, dst: dst, ad: ad, vi: vi)
    }
    /// 窓が描いた直後（同じ命令の束の中で）：描いた絵を動画の板の、窓の場所へ写す
    func liveBlit(_ cb: MTLCommandBuffer, _ tex: MTLTexture, _ r: OrigamiRenderer, _ view: MTKView) {
        guard let f = liveFrame, view.bounds.width > 1, view.window != nil, liveViews.contains(where: { $0.v === view }) else { return }
        let rect = view.convert(view.bounds, to: nil)
        let kd = Double(tex.width) / Double(view.bounds.width)
        #if os(macOS)
        let y0 = (union.maxY - rect.maxY) * kd
        #else
        let y0 = (rect.minY - union.minY) * kd
        #endif
        let sx = max(0, Int(((rect.minX - union.minX) * kd).rounded())), sy = max(0, Int(y0.rounded()))
        let cw = min(tex.width, outW - sx), ch = min(tex.height, outH - sy)
        guard cw > 0, ch > 0, tex.pixelFormat == f.dst.pixelFormat, let bl = cb.makeBlitCommandEncoder() else { return }
        bl.copy(from: tex, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: cw, height: ch, depth: 1),
                to: f.dst, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: sx, y: sy, z: 0))
        bl.endEncoding()
        f.n += 1
        cb.addCompletedHandler { [wq] _ in wq.async { f.done += 1; self.tryFeed(f) } }
    }
    /// 記録の 1 コマのあと：この回に描いた窓の数がそろったら足す（1 つも描かなかった時は、前のコマを長くする）
    private func endLive(dt: Double, move: Bool) {
        guard let f = liveFrame else { liveMove = liveMove || move; liveCarry += dt; return }   // 入れなかったコマの時間と動きは次のコマへ持ちこす
        liveFrame = nil; frames += 1
        let mv = move || liveMove, d = dt + liveCarry; liveMove = false; liveCarry = 0
        if f.n == 0 { sem.signal(); wq.async { self.extend(d) }; return }
        wq.async { f.expected = f.n; f.dt = d; f.mv = mv; self.tryFeed(f) }
    }
    private func tryFeed(_ f: LiveFrame) {
        guard !f.fed, f.expected >= 0, f.done >= f.expected else { return }
        f.fed = true; _ = f.cvt
        feed(f.ad, f.vi, f.pb, f.dt, f.mv); sem.signal()
    }
    /// 書く糸：コマを足さずに時間だけ進める（今の止まり、または前のコマを長く）
    private func extend(_ dt0: Double) {
        let dt = max(0, min(0.25, dt0))
        if eHold != nil { eHeld += dt } else if eT > 0 { eT += dt }
    }
    /// 書く糸：1 コマを eT に置いて、dur だけ進める
    private func put(_ ad: AVAssetWriterInputPixelBufferAdaptor, _ vi: AVAssetWriterInput, _ pb: CVPixelBuffer, _ dur: Double) {
        guard dur > 1e-4 else { return }
        var waited = 0
        while !vi.isReadyForMoreMediaData && waited < 500 { usleep(2000); waited += 1 }
        if vi.isReadyForMoreMediaData { _ = ad.append(pb, withPresentationTime: CMTime(seconds: eT, preferredTimescale: 60000)) }
        eT += dur
    }
    /// 書く糸：動きのない所の切り方（前：動き出す 0.4 秒前から・途中：2 秒より長い止まりは前後 0.3 秒ずつ・後：止まって 0.6 秒まで）
    private func feed(_ ad: AVAssetWriterInputPixelBufferAdaptor, _ vi: AVAssetWriterInput, _ pb: CVPixelBuffer, _ dt0: Double, _ mv: Bool) {
        let dt = max(1.0 / 240, min(0.25, dt0))
        if eTrim == 0 { put(ad, vi, pb, dt); return }
        if eLead {
            if !mv { eHold = pb; eHeld += dt; return }
            if let h = eHold { let pre = min(eHeld, 0.4); put(ad, vi, h, pre); eCut += eHeld - pre }
            eHold = nil; eHeld = 0; eLead = false; eRun = 0; put(ad, vi, pb, dt); return
        }
        if !mv {
            eRun += dt
            if eRun <= 0.3 { put(ad, vi, pb, dt) } else { eHold = pb; eHeld += dt }
            return
        }
        if let h = eHold { let keep = (eTrim == 2 && eRun > 2.0) ? min(eHeld, 0.3) : eHeld; put(ad, vi, h, keep); eCut += eHeld - keep }
        eHold = nil; eHeld = 0; eRun = 0; put(ad, vi, pb, dt)
    }
    private func stopQuick(save: Bool, note: String) {
        quickOn = false; recs = []
        for w in liveViews { w.v?.framebufferOnly = true }; liveViews = []
        if let f = liveFrame { liveFrame = nil; if f.n == 0 { sem.signal() } else { wq.async { f.expected = f.n; self.tryFeed(f) } } }
        let carry = liveCarry; liveCarry = 0; if carry > 0 { wq.async { self.extend(carry) } }
        guard let wr = writer, let ad = adaptor, let vi = vIn else { writing = false; return }
        let u = url, sm = sem
        writer = nil; vIn = nil; adaptor = nil; queue = nil
        if !save { message = "録画をやめました（動画は作っていません）" }
        else { message = note + "書き出し中…" }
        DispatchQueue.global(qos: .userInitiated).async {                   // GPU で描いているコマが書き終わるのを待ってから
            for _ in 0..<3 { sm.wait() }; for _ in 0..<3 { sm.signal() }
            self.wq.async {
                guard save, self.eT + self.eHeld > 0 else {
                    wr.cancelWriting(); if let u { try? FileManager.default.removeItem(at: u) }
                    DispatchQueue.main.async { self.writing = false; if save { self.message = "コマが 1 枚も録れませんでした" } }; return
                }
                if let h = self.eHold {                                       // 終わりの止まり
                    let keep = self.eTrim == 0 ? self.eHeld : self.eLead ? min(self.eHeld, 1.0) : min(self.eHeld, 0.3)
                    self.put(ad, vi, h, keep); self.eCut += self.eHeld - keep; self.eHold = nil
                }
                let sec = self.eT, cut = self.eCut
                vi.markAsFinished(); wr.endSession(atSourceTime: CMTime(seconds: sec, preferredTimescale: 60000))
                self.finishWriter(wr, u, sec, note + (cut > 0.05 ? String(format: "動きのない所を %.1f 秒 切りました。", cut) : ""))
            }
        }
    }

    /// 動画の書き出しを始める（outW・outH を決めてから）
    private func openWriter(_ dev: MTLDevice) -> Bool {
        #if os(macOS)
        var dir = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0].appendingPathComponent("次元おりがみ", isDirectory: true)
        #else
        var dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("録画", isDirectory: true)
        #endif
        if let d = ProcessInfo.processInfo.environment["ORIGAMI_RECDIR"] { dir = URL(fileURLWithPath: d, isDirectory: true) }   // 確かめ：書き出す所
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd_HH.mm.ss"
        let u = dir.appendingPathComponent("次元おりがみ_\(df.string(from: Date())).mov")
        guard let wr = try? AVAssetWriter(outputURL: u, fileType: .mov) else { message = "動画を作り始められませんでした"; return false }
        let br = min(120_000_000, max(12_000_000, Int(Double(outW * outH * Self.fps) * 0.12)))
        let vs: [String: Any] = [AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: outW, AVVideoHeightKey: outH,
                                 AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: br, AVVideoExpectedSourceFrameRateKey: Self.fps, AVVideoMaxKeyFrameIntervalKey: Self.fps * 2],
                                 AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]]
        let vi = AVAssetWriterInput(mediaType: .video, outputSettings: vs); vi.expectsMediaDataInRealTime = false
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vi, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: outW, kCVPixelBufferHeightKey as String: outH,
            kCVPixelBufferMetalCompatibilityKey as String: true, kCVPixelBufferIOSurfacePropertiesKey as String: [:]])
        guard wr.canAdd(vi) else { message = "動画を作り始められませんでした"; return false }
        wr.add(vi)
        guard wr.startWriting() else { message = "動画を作り始められませんでした：\(wr.error?.localizedDescription ?? "")"; return false }
        wr.startSession(atSourceTime: .zero)
        if cache == nil { var c: CVMetalTextureCache?; CVMetalTextureCacheCreate(nil, nil, dev, nil, &c); cache = c }   // 1 つを使い回す
        writer = wr; vIn = vi; adaptor = ad; url = u; queue = dev.makeCommandQueue()
        return true
    }

    /// 絵の窓を、自分のカメラで描く（表の窓のカメラは、描いたらもとにもどす。縦横の比がちがうので別々に寄せる）
    static func encodeOwnCam(_ r: OrigamiRenderer, _ dist: inout Double?, _ center: inout SIMD2<Double>?, start: (Double, SIMD2<Double>),
                             _ cb: MTLCommandBuffer, _ rpd: MTLRenderPassDescriptor, _ w: Int, _ h: Int, now: Double, dt: Double, k: Double) {
        let s = r.st, i = r.vix
        let ld = s.dist[i], lc = s.center[i], lw = s.paneWpt[i], lh = s.paneHpt[i]
        if dist == nil { dist = start.0; center = start.1 }
        s.dist[i] = dist!; s.center[i] = center!
        let kp = r.pxPerPt; r.pxPerPt = k
        r.encode(cb, rpd, w, h, now: now, dt: dt)
        r.pxPerPt = kp
        dist = s.dist[i]; center = s.center[i]
        s.dist[i] = ld; s.center[i] = lc; s.paneWpt[i] = lw; s.paneHpt[i] = lh
    }
    private func camStart(_ i: Int) -> (Double, SIMD2<Double>) { (i < camStart.d.count ? camStart.d[i] : 9, i < camStart.c.count ? camStart.c[i] : .zero) }

    /// 形だけの 1 コマ：絵の窓を高い解像度で描き直して、窓の並びのまま 1 枚にして足す。
    ///   GPU は 1 つの命令の束で（下地を黒に → 窓ごとに描いて動画の板へ写す）。終わるのは待たずに、動画に足すのは裏の糸で順に（同時に 3 コマまで）
    private func captureOff(_ st: OrigamiState, now: Double, dt: Double) {
        guard let ad = adaptor, let vi = vIn, let pool = ad.pixelBufferPool, let cache, let q = queue else { return }
        var pbo: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pbo) == kCVReturnSuccess, let pb = pbo else { return }
        var cvt: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, pb, nil, .bgra8Unorm, outW, outH, 0, &cvt)
        guard let cvt, let dst = CVMetalTextureGetTexture(cvt), let cb = q.makeCommandBuffer() else { return }
        sem.wait()                                                           // 先に出したコマが 3 つたまっていたら、1 つ終わるまで待つ
        let clr = MTLRenderPassDescriptor(); clr.colorAttachments[0].texture = dst; clr.colorAttachments[0].loadAction = .clear
        clr.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1); clr.colorAttachments[0].storeAction = .store
        cb.makeRenderCommandEncoder(descriptor: clr)?.endEncoding()
        for p in offPanes {
            let rect = p.rect
            // 窓の座標 → 動画の画素（Mac は下が原点）
            #if os(macOS)
            let y0 = (union.maxY - rect.maxY) * k
            #else
            let y0 = (rect.minY - union.minY) * k
            #endif
            let x0 = (rect.minX - union.minX) * k
            let w = max(1, Int((rect.width * k).rounded())), h = max(1, Int((rect.height * k).rounded()))
            if p.tex == nil || p.tex!.width != w || p.tex!.height != h {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
                d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
                p.tex = p.r.device.makeTexture(descriptor: d)
            }
            guard let tex = p.tex else { continue }
            let rpd = MTLRenderPassDescriptor(); rpd.colorAttachments[0].texture = tex; rpd.colorAttachments[0].loadAction = .clear
            rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1); rpd.colorAttachments[0].storeAction = .store
            Self.encodeOwnCam(p.r, &p.dist, &p.center, start: camStart(p.r.vix), cb, rpd, w, h, now: now, dt: dt, k: k)
            let sx = max(0, Int(x0.rounded())), sy = max(0, Int(y0.rounded()))
            let cw = min(w, outW - sx), ch = min(h, outH - sy)
            guard cw > 0, ch > 0, let bl = cb.makeBlitCommandEncoder() else { continue }
            bl.copy(from: tex, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: cw, height: ch, depth: 1),
                    to: dst, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: sx, y: sy, z: 0))
            bl.endEncoding()
        }
        let idx = frames; frames += 1
        let fps = Self.fps, sm = sem
        cb.addCompletedHandler { [wq] _ in
            wq.async {
                _ = cvt                                                      // 書き終わるまで板を持っておく
                var waited = 0
                while !vi.isReadyForMoreMediaData && waited < 500 { usleep(2000); waited += 1 }   // 書く側が追いつくのを待つ
                if vi.isReadyForMoreMediaData { _ = ad.append(pb, withPresentationTime: CMTime(value: CMTimeValue(idx), timescale: CMTimeScale(fps))) }
                sm.signal()
            }
        }
        cb.commit()
    }
}

// ---- UI ごと（全画面）：見えない全画面の大きさの窓に、同じ状態の画面を置いて、UI ごと 1 コマずつ写す ----
#if os(macOS)
import SwiftUI

/// 録画の裏の窓の、絵の窓のかわり：描いた絵を貼る板（UI を丸ごと写す時に、重なり順のまま写る）。カメラ（寄り・真ん中）は表の窓と別に持つ
final class RecPaneView: NSView {
    let n: Int, role: Int
    let r: OrigamiRenderer?
    var dist: Double? = nil, center: SIMD2<Double>? = nil
    var tex: MTLTexture? = nil
    init(n: Int, role: Int, st: OrigamiState) {
        self.n = n; self.role = role
        r = MTLCreateSystemDefaultDevice().flatMap { OrigamiRenderer(n: n, state: st, device: $0) }
        r?.role = role
        super.init(frame: .zero)
        wantsLayer = true; layer?.backgroundColor = NSColor.black.cgColor; layer?.contentsGravity = .resize
        OrigamiRecorder.shared.hostPanes.append(OrigamiRecorder.WeakPane(v: self))
    }
    required init?(coder: NSCoder) { nil }
}

extension OrigamiRecorder {
    struct WeakPane { weak var v: RecPaneView? }

    /// 今のマウス：表の窓の中の割合と、どの絵の窓の上か
    func mouseNow(_ st: OrigamiState) -> RecMouse? {
        guard let lw = liveWin, let lv = lw.contentView, lv.bounds.width > 1, lv.bounds.height > 1 else { return nil }
        let m = lw.mouseLocationOutsideOfEventStream
        guard lv.frame.contains(m) else { return nil }
        var rm = RecMouse(p: CGPoint(x: m.x / lv.bounds.width, y: m.y / lv.bounds.height), pane: -1, q: .zero, down: NSEvent.pressedMouseButtons & 1 != 0)
        for v in st.driver.liveViews {
            guard let r = v.delegate as? OrigamiRenderer, r.st === st, v.window === lw else { continue }
            let rc = v.convert(v.bounds, to: nil)
            if rc.contains(m), rc.width > 1, rc.height > 1 { rm.pane = r.n * 10 + r.role; rm.q = CGPoint(x: (m.x - rc.minX) / rc.width, y: (m.y - rc.minY) / rc.height); break }
        }
        return rm
    }

    /// UI ごと：見えない全画面の窓を作る（大きさは表の窓のある画面）
    func startHost(_ st: OrigamiState, _ dev: MTLDevice) {
        guard let scr = liveWin?.screen ?? NSScreen.main else { message = "画面が見つかりませんでした"; return }
        var size = scr.frame.size
        if wide { size.height = (size.width * 9 / 16).rounded() }
        k = Double(scr.backingScaleFactor)
        outW = Int(Double(size.width) * k) / 2 * 2; outH = Int(Double(size.height) * k) / 2 * 2
        hostPanes = []
        let win = NSWindow(contentRect: NSRect(x: -40000, y: -40000, width: size.width, height: size.height), styleMask: [.borderless], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false; win.alphaValue = 0; win.ignoresMouseEvents = true; win.hasShadow = false
        win.collectionBehavior = [.transient, .ignoresCycle, .stationary]; win.isExcludedFromWindowsMenu = true
        let hv = NSHostingView(rootView: OrigamiView(state: st, recHost: true).frame(width: size.width, height: size.height))
        hv.frame = NSRect(origin: .zero, size: size); hv.wantsLayer = true
        win.contentView = hv
        win.setFrameOrigin(NSPoint(x: -40000, y: -40000))
        win.orderFrontRegardless()
        hv.layoutSubtreeIfNeeded()
        hostWin = win; hostView = hv; hostSize = size; clicks = []; wasDown = false
    }
    func closeHost() {
        guard let w = hostWin else { return }
        w.orderOut(nil); w.contentView = nil; w.close()
        hostWin = nil; hostView = nil; hostPanes = []
        probeBuf = []; probePrev = []; uiB = []; uiW = []; uiTex = nil
    }

    /// UI ごとの 1 コマ：
    ///   ① 絵の窓を GPU で描く（読みもどさない）
    ///   ② パネル・ボタンの絵（絵の窓の所は抜いた絵）は、縮めた絵で変わったかを見て、変わった時だけ 4K で写し直す。
    ///      絵の窓の上の札・ボタンは、窓の下地を黒・白で 2 回写して、その差から すけ具合 を取り出す
    ///   ③ GPU で 絵の窓 → パネルの絵（すけ具合で重ねる）、終わったら作り物のカーソルを描いて足す
    func captureHost(_ st: OrigamiState, now: Double, dt: Double, mouse: RecMouse?) {
        guard let hv = hostView, let ad = adaptor, let vi = vIn, let pool = ad.pixelBufferPool, let cache, let q = queue, let dev = Optional(q.device) else { return }
        let c0 = CACurrentMediaTime()
        hv.layoutSubtreeIfNeeded()
        hostPanes.removeAll { $0.v == nil }
        let ps = hostPanes.compactMap { $0.v }.filter { $0.r != nil && $0.window != nil && !$0.isHiddenOrHasHiddenAncestor && $0.bounds.width > 2 && $0.bounds.height > 2 }
        var pbo: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pbo) == kCVReturnSuccess, let pb = pbo else { return }
        var cvo: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, pb, nil, .bgra8Unorm, outW, outH, 0, &cvo)
        guard let cvt = cvo, let dst = CVMetalTextureGetTexture(cvt), let cb = q.makeCommandBuffer() else { return }
        sem.wait()
        // ① 絵の窓（窓ごとの命令の束。終わったら合わせる束が待つ）
        var paneRects: [(RecPaneView, CGRect, MTLTexture)] = []             // 窓・動画の画素の場所（上が 0）・絵
        if hostEvent == nil { hostEvent = dev.makeEvent() }
        guard let ev = hostEvent else { sem.signal(); return }
        for p in ps {
            guard let r = p.r else { continue }
            let rc = p.convert(p.bounds, to: nil)
            let w = Int((rc.width * k).rounded()), h = Int((rc.height * k).rounded())
            if p.tex == nil || p.tex!.width != w || p.tex!.height != h {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
                d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
                p.tex = r.device.makeTexture(descriptor: d)
            }
            guard let tex = p.tex, let pcb = r.queue.makeCommandBuffer() else { continue }
            let rpd = MTLRenderPassDescriptor(); rpd.colorAttachments[0].texture = tex; rpd.colorAttachments[0].loadAction = .clear
            rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1); rpd.colorAttachments[0].storeAction = .store
            Self.encodeOwnCam(r, &p.dist, &p.center, start: camStart(r.vix), pcb, rpd, w, h, now: now, dt: dt, k: k)
            hostEvN += 1; pcb.encodeSignalEvent(ev, value: hostEvN); pcb.commit()
            cb.encodeWaitForEvent(ev, value: hostEvN)
            let y0 = (hostSize.height - rc.maxY) * k
            paneRects.append((p, CGRect(x: (rc.minX * k).rounded(), y: y0.rounded(), width: CGFloat(w), height: CGFloat(h)), tex))
        }
        let t1 = CACurrentMediaTime()
        // ② パネルの絵：変わった時だけ写し直す
        hv.displayIfNeeded()
        let changed = uiProbe(hv, ps)
        if changed || uiTex == nil { uiRebuild(hv, ps, paneRects.map { $0.1 }, dev) }
        let t2 = CACurrentMediaTime()
        // ③ 合わせる：絵の窓を写して、上にパネルの絵（すけ具合つき）
        if let bl = cb.makeBlitCommandEncoder() {
            for (_, r, tex) in paneRects {
                let sx = max(0, Int(r.minX)), sy = max(0, Int(r.minY)), cw = min(tex.width, outW - sx), ch = min(tex.height, outH - sy)
                guard cw > 0, ch > 0 else { continue }
                bl.copy(from: tex, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: cw, height: ch, depth: 1),
                        to: dst, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: sx, y: sy, z: 0))
            }
            bl.endEncoding()
        }
        if let ut = uiTex, let pipe = compPipe(dev) {
            let rpd = MTLRenderPassDescriptor(); rpd.colorAttachments[0].texture = dst; rpd.colorAttachments[0].loadAction = paneRects.isEmpty ? .clear : .load
            rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1); rpd.colorAttachments[0].storeAction = .store
            if let en = cb.makeRenderCommandEncoder(descriptor: rpd) {
                en.setRenderPipelineState(pipe); en.setFragmentTexture(ut, index: 0)
                en.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4); en.endEncoding()
            }
        }
        // 作り物のカーソル：場所と波紋は今決めて、描くのは GPU が終わってから（書く糸で）
        let cur = cursorNow(mouse, t: Double(frames) / Double(Self.fps))
        let idx = frames; frames += 1
        let fps = Self.fps, sm = sem, w = outW, h = outH, kk = k, hs = hostSize
        let dump = PerfTest.on && idx == 60 ? ProcessInfo.processInfo.environment["ORIGAMI_RECDIR"] : nil
        cb.addCompletedHandler { [wq] _ in
            wq.async {
                _ = cvt
                CVPixelBufferLockBaseAddress(pb, [])
                if let base = CVPixelBufferGetBaseAddress(pb),
                   let ctx = CGContext(data: base, width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                       bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                    ctx.scaleBy(x: CGFloat(kk), y: CGFloat(kk))
                    Self.drawCursor(ctx, cur)
                    if let d = dump, let im = ctx.makeImage(), let ds = CGImageDestinationCreateWithURL(URL(fileURLWithPath: d + "/ui_frame.png") as CFURL, "public.png" as CFString, 1, nil) {   // 確かめ：1 コマを PNG に
                        CGImageDestinationAddImage(ds, im, nil); CGImageDestinationFinalize(ds)
                    }
                }
                CVPixelBufferUnlockBaseAddress(pb, [])
                _ = hs
                var waited = 0
                while !vi.isReadyForMoreMediaData && waited < 500 { usleep(2000); waited += 1 }
                if vi.isReadyForMoreMediaData { _ = ad.append(pb, withPresentationTime: CMTime(value: CMTimeValue(idx), timescale: CMTimeScale(fps))) }
                sm.signal()
            }
        }
        cb.commit()
        if PerfTest.on {
            uiStat.0 += t1 - c0; uiStat.1 += t2 - t1; uiStat.2 += changed ? 1 : 0; uiStat.3 += 1
            if uiStat.3 == 60 { print(String(format: "録画の確かめ（UI ごと）：1 コマ 絵の窓を出す %.1f・パネル %.1f ミリ秒・写し直し %d / 60 コマ", uiStat.0 / 60 * 1000, uiStat.1 / 60 * 1000, uiStat.2)); uiStat = (0, 0, 0, 0) }
        }
    }

    /// 縮めた絵（画面の 1/4 の細かさ）で、パネル・ボタンが前のコマから変わったか（絵の窓の所は黒にして見る）
    private func uiProbe(_ hv: NSView, _ ps: [RecPaneView]) -> Bool {
        let s = 0.5, w = Int(Double(hostSize.width) * s), h = Int(Double(hostSize.height) * s)
        if probeBuf.count != w * h * 4 { probeBuf = [UInt8](repeating: 0, count: w * h * 4); probePrev = [] }
        setPaneBG(ps, .black)
        probeBuf.withUnsafeMutableBytes { b in
            guard let ctx = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.scaleBy(x: CGFloat(s), y: CGFloat(s))
            if hostFlip { ctx.translateBy(x: 0, y: hostSize.height); ctx.scaleBy(x: 1, y: -1) }
            hv.layer?.render(in: ctx)
        }
        let ch = probeBuf != probePrev
        if ch { probePrev = probeBuf }
        return ch
    }
    private func setPaneBG(_ ps: [RecPaneView], _ c: NSColor) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for p in ps { p.layer?.contents = nil; p.layer?.backgroundColor = c.cgColor }
        CATransaction.commit()
    }
    /// パネルの絵を 4K で写し直す：絵の窓の下地を黒で 1 回（色）、白で 1 回（絵の窓の所だけ）写して、すけ具合 = 1 −（白 − 黒）
    private func uiRebuild(_ hv: NSView, _ ps: [RecPaneView], _ rects: [CGRect], _ dev: MTLDevice) {
        let w = outW, h = outH, bpr = w * 4
        if uiB.count != bpr * h { uiB = [UInt8](repeating: 0, count: bpr * h); uiW = [UInt8](repeating: 0, count: bpr * h) }
        func shoot(_ buf: inout [UInt8], _ c: NSColor, clip: Bool) {
            setPaneBG(ps, c)
            buf.withUnsafeMutableBytes { b in
                guard let ctx = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bpr, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
                if clip {                                                     // 絵の窓の所だけ（動画の画素は上が 0、CG は下が 0）
                    ctx.clip(to: rects.map { CGRect(x: $0.minX, y: CGFloat(h) - $0.maxY, width: $0.width, height: $0.height) })
                }
                ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
                ctx.scaleBy(x: CGFloat(k), y: CGFloat(k))
                if hostFlip { ctx.translateBy(x: 0, y: hostSize.height); ctx.scaleBy(x: 1, y: -1) }
                hv.layer?.render(in: ctx)
            }
        }
        shoot(&uiB, .black, clip: false)
        if !rects.isEmpty { shoot(&uiW, .white, clip: true) }
        setPaneBG(ps, .black)
        // 絵の窓の所：色は黒の時の絵（黒の上に重ねた＝すけ具合を掛けた色）、すけ具合 = 1 −（白 − 黒）
        uiB.withUnsafeMutableBufferPointer { B in
            uiW.withUnsafeBufferPointer { W in
                for r in rects {
                    let x0 = max(0, Int(r.minX)), x1 = min(w, Int(r.maxX)), y0 = max(0, Int(r.minY)), y1 = min(h, Int(r.maxY))
                    guard x1 > x0, y1 > y0 else { continue }
                    for y in y0..<y1 {
                        var o = y * bpr + x0 * 4
                        for _ in x0..<x1 {
                            let d = Int(W[o + 1]) - Int(B[o + 1])            // 緑で見る（白と黒の差）
                            B[o + 3] = UInt8(max(0, min(255, 255 - d)))
                            o += 4
                        }
                    }
                }
            }
        }
        if uiTex == nil || uiTex!.width != w || uiTex!.height != h {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
            d.usage = [.shaderRead]; d.storageMode = .shared
            uiTex = dev.makeTexture(descriptor: d)
        }
        uiB.withUnsafeBytes { uiTex?.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: bpr) }
    }
    /// パネルの絵を重ねる道具（すけ具合を掛けた色をそのまま重ねる）
    private func compPipe(_ dev: MTLDevice) -> MTLRenderPipelineState? {
        if let p = compPipeState { return p }
        let src = """
        #include <metal_stdlib>
        using namespace metal;
        struct VO { float4 p [[position]]; float2 uv; };
        vertex VO recCompV(uint vid [[vertex_id]]) {
            float2 q[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
            VO o; o.p = float4(q[vid], 0, 1); o.uv = float2((q[vid].x + 1) * 0.5, 1 - (q[vid].y + 1) * 0.5); return o;
        }
        fragment float4 recCompF(VO i [[stage_in]], texture2d<float> t [[texture(0)]]) {
            constexpr sampler s(filter::nearest); return t.sample(s, i.uv);
        }
        """
        guard let lib = try? dev.makeLibrary(source: src, options: nil) else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = lib.makeFunction(name: "recCompV"); d.fragmentFunction = lib.makeFunction(name: "recCompF")
        let ca = d.colorAttachments[0]!
        ca.pixelFormat = .bgra8Unorm; ca.isBlendingEnabled = true
        ca.sourceRGBBlendFactor = .one; ca.destinationRGBBlendFactor = .oneMinusSourceAlpha
        ca.sourceAlphaBlendFactor = .one; ca.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        compPipeState = try? dev.makeRenderPipelineState(descriptor: d)
        return compPipeState
    }

    /// 作り物のマウスカーソルの場所と波紋（記録した場所を、裏の窓の同じ所へ。絵の窓の上なら、その絵の窓の中の割合で）
    struct CursorNow { var p: CGPoint; var down: Bool; var rings: [(u: CGFloat, p: CGPoint)] }
    private func cursorNow(_ m: RecMouse?, t: Double) -> CursorNow? {
        guard let m else { wasDown = false; return nil }
        var p = CGPoint(x: m.p.x * hostSize.width, y: m.p.y * hostSize.height)
        if m.pane >= 0, let hp = hostPanes.compactMap({ $0.v }).first(where: { $0.n * 10 + $0.role == m.pane && $0.window != nil && !$0.isHiddenOrHasHiddenAncestor }) {
            let hr = hp.convert(hp.bounds, to: nil)
            p = CGPoint(x: hr.minX + m.q.x * hr.width, y: hr.minY + m.q.y * hr.height)
        }
        if m.down && !wasDown { clicks.append((t, p)) }
        wasDown = m.down
        clicks.removeAll { t - $0.t > 0.5 }
        return CursorNow(p: p, down: m.down, rings: clicks.map { (CGFloat((t - $0.t) / 0.5), $0.p) })
    }
    /// カーソルを描く（ctx は 1 ポイント＝1、下が 0）
    static func drawCursor(_ ctx: CGContext, _ c: CursorNow?) {
        guard let c else { return }
        let p = c.p
        for r in c.rings {                                                  // 押した所の波紋
            let rr = 6 + 22 * r.u
            ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.9 * (1 - r.u))); ctx.setLineWidth(2.2)
            ctx.strokeEllipse(in: CGRect(x: r.p.x - rr, y: r.p.y - rr, width: 2 * rr, height: 2 * rr))
        }
        if c.down { ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22)); ctx.fillEllipse(in: CGRect(x: p.x - 11, y: p.y - 11, width: 22, height: 22)) }
        // 矢印（先が p。上が +y）
        let pts: [CGPoint] = [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: -17), CGPoint(x: 4.2, y: -13.2), CGPoint(x: 7.2, y: -20), CGPoint(x: 10, y: -18.8), CGPoint(x: 7.1, y: -12.1), CGPoint(x: 12.2, y: -12.1)]
        let path = CGMutablePath(); path.addLines(between: pts.map { CGPoint(x: p.x + $0.x, y: p.y + $0.y) }); path.closeSubpath()
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1.5), blur: 3, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.5))
        ctx.addPath(path); ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(path); ctx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); ctx.setLineWidth(1.1); ctx.setLineJoin(.round); ctx.strokePath()
    }
}
#endif
