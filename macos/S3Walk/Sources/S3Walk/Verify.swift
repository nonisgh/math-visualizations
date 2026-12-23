// 正しさの確かめ（`S3Walk --verify`）と計測（`S3Walk --bench`）
//   計算：moveAlong で歩いても体の枠が正規直交のまま・大円を 2π 歩くと元に戻る
//   画面：アプリと同じ配置・同じシェーダーで画面の外に描き、画素から
//     ① 目印の見かけの大きさ α が sin α = sin r / |sin d| になること（近い道と遠回りの像の両方）
//     ② 遠回りの像が 180° 回ること（玉の右上の赤い点が左下に来る。鏡なら左上か右下）
//     ③ 北極（アナ極）では、反対側の南極の玉が空全体をおおうこと
import Foundation
import Metal
import MetalFX
import MetalKit
import MetalFX
import QuartzCore
import simd
import SwiftUI
import ImageIO
import UniformTypeIdentifiers

enum Verify {
    static var ok = true
    static func check(_ cond: Bool, _ msg: String) { print((cond ? "  ✓ " : "  ✗ ") + msg); if !cond { ok = false } }

    static func run() -> Bool {
        print("== 計算（moveAlong）==")
        cpuChecks()
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev) else { print("Metal が使えない"); return false }
        // 好きな所から出発（大円の「ここから出発」）：見る向きがちょうど進む向きになり、4 秒走っても 同じ大円の上にいるか
        do {
            let set0 = r.set, demo0 = r.demo
            defer { r.stopWalking(); r.cam = Camera(); r.journey = Journey(); r.set = set0; r.demo = demo0 }
            r.demo = nil; r.set = .plain; r.cam = Camera(); r.journey = Journey()
            let a = nrm(V4(0.3, -0.5, 0.7, -0.2)), b0 = V4(-0.4, 0.2, 0.5, 0.6), b = nrm(b0 - a * dot4(b0, a))
            r.takeOff(p: a, f: b)
            let L = r.cam.lookFrame().L
            for _ in 0..<240 { r.step(1.0 / 60) }
            let p = r.cam.w.p, off = simd_length(p - a * dot4(p, a) - b * dot4(p, b))
            check(dot4(L, b) > 0.999 && off < 0.01 && r.journey.dist > 0.05, String(format: "好きな所から出発：見る向き・進む向き %.4f、4 秒後に大円からのずれ %.4f（道のり %.2f）", dot4(L, b), off, r.journey.dist))
            r.planCache = (-1, []); let plan = r.plannedPath()
            let pOff = plan.map { simd_length($0 - a * dot4($0, a) - b * dot4($0, b)) }.max() ?? 9
            let ahead = plan.count > 5 ? dot4(nrm(plan[5] - plan[0]), r.cam.lookFrame().L) : 0
            let railOff = r.railCache.pts.map { simd_length($0 - a * dot4($0, a) - b * dot4($0, b)) }.max() ?? 9
            check(plan.count > 100 && pOff < 1e-9 && ahead > 0.99 && r.railCache.pts.count > 200 && railOff < 1e-9, String(format: "大円から出発：予定の道 %d 点（大円からのずれ %.1e・進む向きへ %.3f）・赤い線 %d 点（ずれ %.1e）", plan.count, pOff, ahead, r.railCache.pts.count, railOff))
        }
        do {   // 小円：大きさ 0.5・曲がる向き 30° で出発すると、4 秒走っても 円の上（中心から ρ）・超球面の上、予定の道と赤い線も 円の上
            let set0 = r.set, demo0 = r.demo
            defer { r.stopWalking(); r.gcRide = nil; r.cam = Camera(); r.journey = Journey(); r.set = set0; r.demo = demo0 }
            r.demo = nil; r.set = .plain; r.cam = Camera(); r.journey = Journey()
            let a = nrm(V4(0.3, -0.5, 0.7, -0.2)), b0 = V4(-0.4, 0.2, 0.5, 0.6), b = nrm(b0 - a * dot4(b0, a))
            r.takeOff(p: a, f: b, size: 0.5, turn: 30)
            for _ in 0..<240 { r.step(1.0 / 60) }
            if let g = r.gcRide {
                let p = r.cam.w.p, loc = g.locate(p), L = r.cam.lookFrame().L
                r.planCache = (-1, []); let plan = r.plannedPath()
                let pOff = plan.map { g.locate($0).off }.max() ?? 9, rOff = r.railCache.pts.map { g.locate($0).off }.max() ?? 9
                let onS3 = abs(simd_length(p) - 1), tang = abs(dot4(L, g.tangent(loc.t)))
                check(loc.off < 1e-9 && onS3 < 1e-9 && tang > 0.9999 && r.journey.dist > 0.05 && plan.count > 50 && pOff < 1e-9 && rOff < 1e-9 && abs(g.rho - 0.5) < 1e-12,
                      String(format: "小円：4 秒後に円からのずれ %.1e・超球面から %.1e・向き %.5f（道のり %.2f）、予定の道 %d 点（ずれ %.1e）・赤い線（ずれ %.1e）", loc.off, onS3, tang, r.journey.dist, plan.count, pOff, rOff))
            } else { check(false, "小円：走っている間に 円がなくなった") }
        }
        do {   // 座標の欄：簡易入力（4 → 0.4・45 → 0.45）、2 乗の和が R²、ランダムも R² ちょうど、進む向きは点に垂直で 赤道の点の方へ
            var c = CoordInput(); c.fix()
            let p4 = CoordInput.parse("4"), p45 = CoordInput.parse("45")
            c.set(0, p4 ?? 0); c.set(1, p45 ?? 0)
            let s1 = c.v.map { $0 * $0 }.reduce(0, +)
            var c2 = CoordInput(); c2.fix(); c2.setR(0.5); c2.setRandom()
            let s2 = c2.v.map { $0 * $0 }.reduce(0, +)
            let p = c.point, f = CoordInput.headTo(p, az: 30, el: 20), dp = zip(p, f).map { $0 * $1 }.reduce(0, +)
            let d = RouteStore.dirPoint(az: 30, el: 20), toward = zip(f, d).map { $0 * $1 }.reduce(0, +)
            check(p4 == 0.4 && p45 == 0.45 && abs(s1 - 1) < 1e-12 && abs(s2 - 0.25) < 1e-12 && abs(dp) < 1e-12 && toward > 0, String(format: "座標から出発：4 → %.2f・45 → %.2f、2 乗の和 %.6f・R 0.5 のランダム %.6f、向き⊥点 %.1e", p4 ?? -1, p45 ?? -1, s1, s2, dp))
        }
        do {   // 真ん中から出発：W-Y 90° の時、絵の真ん中（手前）の点は 南極 (0, −1, 0, 0)。その点は 3D の真ん中に写る
            let st = HyperLabState(); st.zw = 0; st.yaw = 0; st.roll = 0; st.wyDeg = 90
            if let hr = HyperLabRenderer(side: .right, state: st, view: nil) {
                hr.diveSetup()
                if let c = hr.centerPoint() {
                    let P = hr.walkPlace(c.p).0
                    check(simd_distance(c.p, SIMD4(0, -1, 0, 0)) < 1e-9 && simd_length(P) < 1e-9 && abs(simd_dot(c.p, c.f)) < 1e-12, String(format: "真ん中から出発：W-Y 90° の真ん中の点 (%.3f, %.3f, %.3f, %.3f)・3D の真ん中からのずれ %.1e", c.p.x, c.p.y, c.p.z, c.p.w, simd_length(P)))
                } else { check(false, "真ん中から出発：真ん中の点が求まらない") }
            }
        }
        print("== 画面（\(dev.name)、Metal のシェーダーで描いた画素から）==")
        gpuChecks(r)
        print("== 歩く・知らせ・足あと・保存（画面なしで、アプリと同じ step を 1/60 秒ずつ）==")
        journeyChecks(r)
        print("== 左下のダイブ画面 ==")
        wipeChecks(nil)
        lightChecks(nil)
        wmapChecks(nil)
        do {
            var s = Settings(); s.uniL = 2
            let r0 = s.moveR; s.uniSpeed = true; let r1 = s.moveR; s.uniL = 1; let r2 = s.moveR; s.uniL = 1.24; let r3 = s.moveR
            var t = Settings(); t.shellN = 11; t.uniL = 2; let e0 = t.shellNEff; t.shellUni = true; let e1 = t.shellNEff; t.uniL = 1; let e2 = t.shellNEff; t.uniL = 3; let e3 = t.shellNEff
            check(e0 == 11 && e1 == 61 && e2 == 11 && e3 == 61, "殻を宇宙に合わせる：×100 で 11 × 100 ÷ 17 ≒ 63 → 61 で頭打ち、×10 はそのまま（\(e0)・\(e1)・\(e2)・\(e3)）")
            check(r0 == 100 && abs(r1 - Settings.uniSpeedR) < 1e-9 && r2 == 10 && abs(r3 - Settings.uniSpeedR) < 1e-9, "速さを宇宙に合わせる：×100 でも進む角度は ×17 の時のまま、×10 はそのまま（\(String(format: "%.1f・%.1f・%.1f・%.1f", r0, r1, r2, r3))）")
        }
        print("== パネルのドック（並べかえ・たたみ・保存）==")
        dockChecks()
        print("== スライダー（数字の入力・矢印キー）==")
        do {   // マイナス側の切り口：ばっさりから切り口だけへ移ると、w′ はマイナス側へ（見えていたとおり）。切り口だけの間は変えない
            let st = HyperLabState(); st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = -0.3; st.faceFlip = -1
            st.noteSliceEntry(); st.cut4Keep = 0; st.noteSliceEntry(); let f0 = st.sliceFlip
            st.cutPos = 0.4; st.noteSliceEntry(); let f1 = st.sliceFlip
            check(f0 == -1 && f1 == -1, "レンズの見えている側（マイナス）で切り口だけへ：w′ の向き −1、行ったり来たりしても変えない（\(f0)・\(f1)）")
        }
        do {   // 切り口の面が ほぼ真横（細い帯）でも つかめる。広い面は 今まで通り 内側だけ
            let st = HyperLabState(), sv = (HyperLabState.faceHit, HyperLabState.rightViewSize)
            HyperLabState.rightViewSize = CGSize(width: 1000, height: 800)
            HyperLabState.faceHit = [CGPoint(x: 0.495, y: 0.2), CGPoint(x: 0.505, y: 0.2), CGPoint(x: 0.505, y: 0.8), CGPoint(x: 0.495, y: 0.8)]   // 幅 10 画素の帯
            let thinIn = st.faceHitAt(CGPoint(x: 500, y: 400)), thinNear = st.faceHitAt(CGPoint(x: 525, y: 400)), thinFar = st.faceHitAt(CGPoint(x: 560, y: 400))
            HyperLabState.faceHit = [CGPoint(x: 0.3, y: 0.2), CGPoint(x: 0.7, y: 0.2), CGPoint(x: 0.7, y: 0.8), CGPoint(x: 0.3, y: 0.8)]           // 広い面
            let wideIn = st.faceHitAt(CGPoint(x: 500, y: 400)), wideOut = st.faceHitAt(CGPoint(x: 710, y: 400))
            (HyperLabState.faceHit, HyperLabState.rightViewSize) = sv
            check(thinIn && thinNear && !thinFar && wideIn && !wideOut, "切り口の面のつかみ：細い帯は そばでも つかめる（中 \(thinIn)・25 画素 \(thinNear)・60 画素 \(thinFar)）、広い面は 内側だけ（中 \(wideIn)・外 10 画素 \(wideOut)）")
        }
        do {   // ⇧ で引きはがす：断面の形のまま切り口だけへ（ゆがみを引きつぐ）。⇧ クリックで丸へ。ばっさりへ戻るとゆがみはおしまい
            let st = HyperLabState(); st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0.3
            let W = simd_double3x3(columns: (SIMD3(0.1, 0, 0), SIMD3(0, 1, 0), SIMD3(0.2, 0, 0.9)))
            st.noteSliceEntry(); st.faceW = W; st.faceGrab = true; st.faceDrag = CGSize(width: 120, height: 0); st.faceRelease(keep: true)
            let keep = st.faceKeep, mid = st.faceWarpNow == W
            for _ in 0..<20 { st.tickCut(0.1) }
            let got = st.cut4Keep == 0 && st.sliceWarp == W && !st.faceKeep
            st.unwarpSlice(); for _ in 0..<6 { st.tickCut(0.1) }
            var round = st.sliceWarp == matrix_identity_double3x3
            st.unwarpSlice(); for _ in 0..<6 { st.tickCut(0.1) }
            round = round && (0..<3).allSatisfy { c in (0..<3).allSatisfy { abs(st.sliceWarp[c][$0] - W[c][$0]) < 1e-9 } }   // もう一度で また断面の形に
            st.unwarpSlice(); for _ in 0..<6 { st.tickCut(0.1) }
            round = round && st.sliceWarp == matrix_identity_double3x3
            st.sliceWarp = W; st.sliceBack(); let back0 = st.faceWarpNow == W
            for _ in 0..<20 { st.tickCut(0.1) }
            let back = st.cut4Keep == 1 && st.sliceWarp == matrix_identity_double3x3
            check(keep && mid && got && round && back0 && back, "⇧ で引きはがす：断面の形のまま切り口だけへ（\(keep)・\(mid)・\(got)）、⇧ クリックのたびに 丸い球 ↔ 断面の形（\(round)）、ばっさりへ戻るとゆがみはおしまい（\(back0)・\(back)）")
        }
        do {   // ⇧ なしで引きはがしても 断面の形を覚えて、⇧ クリックで つぶす ↔ 丸
            let st = HyperLabState(); st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0.3
            let W = simd_double3x3(columns: (SIMD3(0.1, 0, 0), SIMD3(0, 1, 0), SIMD3(0.2, 0, 0.9)))
            st.noteSliceEntry(); st.faceW = W; st.faceGrab = true; st.faceDrag = CGSize(width: 120, height: 0); st.faceRelease(keep: false)
            for _ in 0..<20 { st.tickCut(0.1) }
            let round0 = st.cut4Keep == 0 && st.sliceWarp == matrix_identity_double3x3
            st.unwarpSlice(); for _ in 0..<6 { st.tickCut(0.1) }
            let sq = (0..<3).allSatisfy { c in (0..<3).allSatisfy { abs(st.sliceWarp[c][$0] - W[c][$0]) < 1e-9 } } && st.warpK == 0   // リボンもばっさりと同じ細さへ
            check(round0 && sq, "⇧ なしで引きはがす：丸い球（\(round0)）、⇧ クリックで 断面の形へつぶせる（\(sq)）")
        }
        do {   // 切り口の自動：はじ（±1）まで行って消え、また戻ってくる。キーでも ±1 まで
            let st = HyperLabState(); st.noSink = true; st.cutOn = true; st.cutKind = 2; st.cutPos = 0; st.setSweep(true)
            var hi = 0.0, lo = 0.0, atEdge = 0, jump = 0.0, prev = 0.0
            for _ in 0..<1800 { st.tickCut(1.0 / 60); hi = max(hi, st.cutPos); lo = min(lo, st.cutPos); if abs(st.cutPos) >= 1 { atEdge += 1 }; jump = max(jump, abs(st.cutPos - prev)); prev = st.cutPos }
            st.setSweep(false); st.cutPos = 0.97; st.stepCut(0.05); let k1 = st.cutPos; st.stepCut(-2.5); let k2 = st.cutPos
            check(hi == 1 && lo == -1 && atEdge > 40 && atEdge < 400 && jump < 0.02 && k1 == 1 && k2 == -1,
                  String(format: "切り口の自動：＋%.2f と %.2f まで行く（はじで止まっているのは 30 秒のうち %.1f 秒・1 コマでいちばん大きく動いても %.3f）。キーでも ±1 まで（%.2f・%.2f）", hi, lo, Double(atEdge) / 60, jump, k1, k2))
        }
        do {   // 自分地図を手で少し回す：回せる角度に上限、押している間・離してすぐは戻らない、そのあと ゆっくり 0 へ
            let st = HyperLabState()
            st.naviDragBy(-50, 25); let y0 = st.naviDragYaw, p0 = st.naviDragPitch
            st.naviDragBy(-100000, 100000); let capY = st.naviDragYaw, capP = st.naviDragPitch
            st.naviDragYaw = 0.4; st.naviDragPitch = 0.2
            st.naviDragStep(0.1, 100); let held = st.naviDragYaw
            st.naviDragging = false; st.naviDragT = 100
            st.naviDragStep(0.1, 100.3); let wait = st.naviDragYaw
            var t = 100.6; for _ in 0..<20 { st.naviDragStep(0.1, t); t += 0.1 }; let y2 = st.naviDragYaw
            for _ in 0..<100 { st.naviDragStep(0.1, t); t += 0.1 }
            check(abs(y0 - 0.4) < 1e-9 && abs(p0 - 0.2) < 1e-9 && capY == 1.4 && capP == 1.2 && held == 0.4 && wait == 0.4 && y2 > 0.02 && y2 < 0.06 && st.naviDragYaw == 0 && st.naviDragPitch == 0,
                  String(format: "自分地図を手で回す：上限 %.1f・%.1f、離して 0.3 秒は %.2f のまま、2 秒で %.3f、12 秒で %.0f（元へ戻る）", capY, capP, wait, y2, st.naviDragYaw))
        }
        do {   // 極のまわりの玉：レインボーの時、±x・±y・±z の極のまわりに小さな殻 6 枚（中心は極の向き、アナ星の殻と同じ角度×大きさ）。4 方向・切ると無し
            let st = HyperLabState(); st.layers = 7; st.layersLink = false; st.shellMode = 0; st.hemi = 0; st.coordModel = 0; st.poleBalls = true; st.poleBallK = 1; st.bump()
            if let r = HyperLabRenderer(side: .right, state: st, view: nil) {
                r.buildRight(); let n1 = r.ranges.count, ex = r.ranges.suffix(6).map { $0.c }
                let gF = r.ranges[0].g.count, gB = r.ranges[n1 - 1].g.count, lF = r.ranges[0].l.count, lB = r.ranges[n1 - 1].l.count   // 玉は 1 つおきの点：三角 1/4・線の切れ 1/2
                let want: [SIMD4<Double>] = [[1, 0, 0, 0], [-1, 0, 0, 0], [0, 1, 0, 0], [0, -1, 0, 0], [0, 0, 1, 0], [0, 0, -1, 0]]
                let cw = cos(HyperLabRenderer.MIN_THETA), okC = zip(ex, want).allSatisfy { simd_length($0 - $1 * cw) < 1e-9 }
                st.poleBalls = false; r.buildRight(); let n0 = r.ranges.count
                st.poleBalls = true; st.shellMode = 1; r.buildRight(); let n4 = r.ranges.count
                check(n1 == 13 + 6 && n0 == 13 && n4 == 4 * 13 && okC && gB * 4 == gF && lB * 2 == lF, "極のまわりの玉：レインボーは殻 13 枚＋極の玉 6 枚（中心は ±x・±y・±z の極）、切ると 13 枚、4 方向は玉を足さない（\(n1)・\(n0)・\(n4) 枚）。玉は三角 \(gB / 3)／\(gF / 3)・線 \(lB / 2)／\(lF / 2) 本（軽く）")
            }
        }
        do {   // なめらか ⇄ 緯度：殻の形を作り直す（なめらかの 3 倍の殻が、緯度に戻しても残っていた）
            let st = HyperLabState(); st.layers = 7; st.layersLink = false; st.shellMode = 0; st.hemi = 0; st.coordModel = 6; st.bump()
            if let r = HyperLabRenderer(side: .right, state: st, view: nil) {
                _ = r.image(160, 135); let a = r.ranges.count, n6 = st.layersNow
                st.coordModel = 0; st.bump(); _ = r.image(160, 135); let b = r.ranges.count, n0 = st.layersNow
                st.coordModel = 6; st.bump(); _ = r.image(160, 135); let c = r.ranges.count
                check(n6 > n0 && a == 2 * n6 - 1 && b == 2 * n0 - 1 + (st.poleBalls ? 6 : 0) && c == a, "なめらか ⇄ 緯度：殻の数が そのつど作り直される（なめらか \(a) 枚 → 緯度 \(b) 枚 → なめらか \(c) 枚）")
            }
        }
        do {   // 色の配合の札（なめらか）：割合は合計 100、− の軸はくすんで暗い、場所の色は札と殻で同じ式
            let a = HLLive.percents([0.5, 0.3, 0.2, 0]), b = HLLive.percents([1.0 / 3, 1.0 / 3, 1.0 / 3, 0]), c = HLLive.percents([0.2575, 0.2475, 0.2475, 0.2475])
            let pos = HyperLabRenderer.axisSignCol(0, neg: false), neg = HyperLabRenderer.axisSignCol(0, neg: true)
            func sat(_ v: SIMD3<Float>) -> Float { v.max() - v.min() }
            check(a == [50, 30, 20, 0] && b.reduce(0, +) == 100 && c.reduce(0, +) == 100 && sat(neg) < sat(pos) * 0.6 && neg.max() < pos.max(),
                  "色の配合の札：割合 \(a)・\(b)・\(c)（どれも合計 100）、− の軸は ＋ よりくすんで暗い")
        }
        do {   // 色の場の濃さ：刃が緯度の殻とぴったり平行で 1、傾けるほど なめらかに下がって、ふつうに交わる時は 0
            let R = HyperLabRenderer.R, c = 0.1 * R
            let ks = stride(from: 0.0, through: 90.0, by: 1.0).map { HyperLabRenderer.parallelK(a4w: cos($0 * Double.pi / 180), c: c, rr: R, n: 7) }
            let mono = zip(ks, ks.dropFirst()).allSatisfy { $0 >= $1 - 1e-12 }, step = zip(ks, ks.dropFirst()).map { $0 - $1 }.max() ?? 1
            check(ks[0] == 1 && ks[90] == 0 && mono && step < 0.15 && ks[5] > 0.5 && ks[30] < 0.05,
                  String(format: "色の場の濃さ：平行で %.2f・5° で %.2f・10° で %.2f・20° で %.2f・90° で %.2f（1° でいちばん大きく変わっても %.3f。ぱっと消えない）", ks[0], ks[5], ks[10], ks[20], ks[90], step))
        }
        do {   // 書き出し：切り口の見え方をまるごと記録して当てはめる（書き出しを始めた時の設定がちがっても、記録のとおりに）
            let a = HyperLabState(); a.cutOn = true; a.cutKind = 2; a.cut4Keep = 1; a.cut4Axis = 1; a.sliceGap = 7; a.cutPos = 0.3
            a.faceDragTo(CGSize(width: 90, height: 30)); a.faceRelease(); for _ in 0..<5 { a.tickCut(0.1) }
            let mid = a.cutLook
            func near(_ x: [Double], _ y: [Double]) -> Bool { x.count == y.count && zip(x, y).allSatisfy { abs($0 - $1) < 1e-9 } }
            let b = HyperLabState(); b.cutReplay = true; b.setCutLook(mid, mid, 0)
            let same = near(b.cutLook, mid) && b.bassariNow && b.faceMode == 1 && b.faceMorph > 0.1 && b.faceMorph < 0.9
            for _ in 0..<20 { b.tickCut(0.1) }
            let still = near(b.cutLook, mid)                               // 再生中は自分で進めない
            for _ in 0..<20 { a.tickCut(0.1) }
            b.setCutLook(mid, a.cutLook, 0.5)                              // 次のコマで切り口だけに変わっている：間を作らずに前のコマのまま
            check(mid.count == HyperLabState.cutLookN && same && still && a.cut4Keep == 0 && b.cut4Keep == 1 && near(b.cutLook, mid),
                  String(format: "書き出しの切り口：見え方をまるごと記録して当てはめる（引きはがしの途中 %.2f・再生中は自分で進めない・切りかわる所は間を作らない）", mid[15]))
        }
        do {   // 切る向きを変えても、変わらない軸（もう 1 本と w′）の画面の向きはそのまま
            let st = HyperLabState(); st.cutOn = true; st.cutKind = 2; st.cut4Keep = 0; st.cut4Axis = 0
            let q0 = simd_quatd(angle: 0.7, axis: simd_normalize(SIMD3<Double>(1, 2, 0.5))); st.sliceQ = q0
            st.setCutAxis(1)
            let wOld = q0.act(SIMD3(1, 0, 0)), wNew = st.sliceQ.act(SIMD3(0, 1, 0)), zOld = q0.act(SIMD3(0, 0, 1)), zNew = st.sliceQ.act(SIMD3(0, 0, 1))
            let q1 = st.sliceQ; st.setCutAxis(3)
            check(simd_length(wOld - wNew) < 1e-9 && simd_length(zOld - zNew) < 1e-9 && simd_length(q1.vector - st.sliceQ.vector) < 1e-12,
                  "切り口だけで x′ → y′：w′ と z′ の向きはそのまま（w′ と入れかえる時は回さない）")
        }
        check(HLSlider.parse("15", 3, 41) == 15 && HLSlider.parse("９", 0, 1.5) == 1.5 && HLSlider.parse("−30°", -180, 180) == -30 && HLSlider.parse("abc", 0, 1) == nil,
              "数字の入力：15 → 15、全角の ９（範囲 0〜1.5）→ 1.5、−30° → −30、文字だけ → 変えない")
        check(HLSlider.nudged(11, 1, "%.0f", 3, 41) == 12 && abs(HLSlider.nudged(0.82, -1, "%.2f", 0, 1.5) - 0.81) < 1e-9
              && abs(HLSlider.nudged(0.9, 10, "%.1f", 0.6, 4) - 1.9) < 1e-9 && HLSlider.nudged(175, 10, "%+.0f°", -180, 180) == 180,
              "矢印キー：層数 11 → 12、光沢 0.82 → 0.81、線の太さ 0.9 →（Shift）1.9、傾き 175° →（Shift）180°（端で止まる）")
        print("== 周回（目印を全部通ったら 1 周）==")
        do {
            var j = Journey(); j.marks = [nrm(SIMD4(1, 0, 0, 0.2)), nrm(SIMD4(0, 1, 0, 0.2))]
            var said: [String] = []
            func go(_ p: SIMD4<Double>) { j.walked(nrm(p), 0.01, footOn: false) { said.append($0) } }
            // m のすぐ横を通り過ぎる（遠く → 近づく → いちばん近い → 離れる → 遠く）
            func pass(_ m: SIMD4<Double>) { let q = nrm(m), s = nrm(SIMD4(0, 0, 1, 0) - q * simd_dot(SIMD4(0, 0, 1, 0), q)); for t in [-0.5, -0.08, -0.03, 0.0, 0.03, 0.08, 0.5] { go(q * cos(t) + s * sin(t)) } }
            go(SIMD4(0, 0, 0, 1)); pass(SIMD4(1, 0, 0, 0.2)); go(SIMD4(0, 0, 0, 1)); pass(SIMD4(0, 1, 0, 0.2))   // 目印 1 → 2：1 周
            let lap2 = j.lap == 2 && j.marksHit.isEmpty, tr2 = j.trail.count   // 1 周した直後の跡の点の数
            go(SIMD4(0, 0, 0, 1)); pass(SIMD4(1, 0, 0, 0.2))                                                     // 次の周の 1 つ目
            check(lap2 && j.marksHit.count == 1 && said.contains { $0.contains("2 周目へ") } && tr2 <= 3,
                  "目印 2 つを全部通ると 2 周目に（チェックと跡をリセット）。次の周も数える（\(j.lap) 周目・通った \(j.marksHit.count)・1 周した直後の跡 \(tr2) 点）")
        }
        do {                                                             // 目印がない時は、8 つの極を全部通ったら 1 周
            var j = Journey(); var said: [String] = []
            func go(_ p: SIMD4<Double>) { j.walked(nrm(p), 0.01, footOn: false) { said.append($0) } }
            let mid = SIMD4<Double>(0.5, 0.5, 0.5, 0.5)
            func pass(_ q: SIMD4<Double>) { let s = nrm(mid - q * simd_dot(mid, q)); for t in [-0.5, -0.06, 0.0, 0.06, 0.5] { go(q * cos(t) + s * sin(t)) } }
            go(mid); for m in FIXED { pass(m.c); go(mid) }
            check(j.lap == 2 && j.polesHit.isEmpty && said.contains { $0.contains("8 つの極を全部通った") },
                  "目印がない時は 8 つの極を全部通ると 2 周目に（極のチェックをリセット。\(j.lap) 周目・残り \(j.polesHit.count)）")
        }
        do {                                                             // そばに入っただけでは数えず、いちばん近い所を過ぎて数える
            var j = Journey(); let m = nrm(SIMD4<Double>(1, 0, 0, 0.2)); j.marks = [m, nrm(SIMD4<Double>(0, 1, 0, 0.2))]
            let s = nrm(SIMD4<Double>(0, 0, 1, 0)); var said: [String] = []
            func go(_ t: Double) { j.walked(m * cos(t) + s * sin(t), 0.01, footOn: false) { said.append($0) } }
            go(-0.5); go(-0.1); go(-0.05); let early = j.marksHit.count; go(0.0); go(0.05); let after = j.marksHit.count
            check(early == 0 && after == 1, "チェックは、そばに入っただけでは付かず（\(early)）、目印のすぐ横を通り過ぎた所で付く（\(after)）")
        }
        print("== 4D 球アナロジーの音（画面なしで作って大きさを測る）==")
        do {
            let s = HyperSound.shared
            let still = s.renderTest(seconds: 1, speed: 0, zoom: 0), slow = s.renderTest(seconds: 1, speed: 0.3, zoom: 0)
            let fast = s.renderTest(seconds: 1, speed: 1, zoom: 0), dive = s.renderTest(seconds: 1, speed: 1, zoom: 1)
            let bell = s.renderTest(seconds: 1, speed: 0, zoom: 1, chimeAt: 0.2), bellFar = s.renderTest(seconds: 1, speed: 0, zoom: 0, chimeAt: 0.2)
            let turn = s.renderTest(seconds: 1, speed: 1, zoom: 1, turn: 1)
            let wind = s.renderTest(seconds: 1, speed: 0.75, zoom: 1)
            check(bell.peak > wind.rms * 1.2, String(format: "音：チャイムの山が走る音の大きさより上にある（チャイム %.2f・走る音 %.2f）", bell.peak, wind.rms))
            let farFull = s.renderTest(seconds: 1, speed: 0.7, zoom: 1), farSoft = s.renderTest(seconds: 1, speed: 0.7, zoom: 1, fade: 0.2), farOld = s.renderTest(seconds: 1, speed: 0.7, zoom: 0)
            check(farSoft.rms > farOld.rms * 1.5 && farSoft.rms < farFull.rms * 0.6, "ダイブの外の走る音は、ダイブより小さく、今までの外の音より聞こえる（ダイブ \(String(format: "%.3f", farFull.rms))・外 \(String(format: "%.3f", farSoft.rms))・今まで \(String(format: "%.3f", farOld.rms))）")
            s.tune(height: 0, place: 0, bass: 2.5); let boost = s.renderTest(seconds: 1, speed: 1, zoom: 1); s.tune(height: 0, place: 0, bass: 1)
            check(boost.rms > dive.rms * 1.02 && boost.peak <= 1, "音：低音を強くすると大きくなり、割れない（\(dive.rms) → \(boost.rms)）")
            s.tune(height: 0, place: 0, bass: 1, phones: true); let hp = s.renderTest(seconds: 1, speed: 1, zoom: 1), hp7 = s.renderTest(seconds: 1, speed: 0.7, zoom: 1)
            s.tune(height: 0, place: 0, bass: 1, rough: 0, phones: true); let hp0 = s.renderTest(seconds: 1, speed: 0.7, zoom: 1); s.tune(height: 0, place: 0, bass: 1)
            check(abs(hp7.rms - hp0.rms) > 0.001 && hp.peak <= 0.99, "音：ヘッドホン用はガラララが鳴り、割れない（なし \(hp0.rms) → あり \(hp7.rms)、最高速の山 \(hp.peak)）")
            s.tune(height: 0, place: 0, bass: 1, rush: 1); let rs = s.renderTest(seconds: 1, speed: 1, zoom: 1); s.tune(height: 0, place: 0, bass: 1)
            var ru = 0.0; for _ in 0..<420 { ru = HyperSound.rushStep(ru, swing: 0.02, speed: 1, dt: 1.0 / 60) }
            let ruUp = ru; for _ in 0..<90 { ru = HyperSound.rushStep(ru, swing: 0.5, speed: 1, dt: 1.0 / 60) }
            let aimOK = HyperSound.poleAim(SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1)) > 0.99 && HyperSound.poleAim(SIMD4(0, 0, 1, 0), SIMD4(1, 0, 0, 0)) < 0.01
            check(aimOK && rs.rms > dive.rms && rs.peak <= 0.99 && ruUp > 0.85 && ru < 0.05, "音：直線で伸びて、曲がると戻る（\(dive.rms) → \(rs.rms)、山 \(rs.peak)、7 秒で \(String(format: "%.2f", ruUp))、カーブ 1.5 秒で \(String(format: "%.2f", ru))）")
            do {   // w の札：直前の z との回転を続ける（z で 90°、w で 180°・270°・0°、z で元へ）
                let stW = HyperLabState(); let z0: Double = stW.wzDeg
                stW.lzw = 0                                                    // z の札が押せる見せ方
                func toZ() -> Double { stW.swapTw.last(where: { $0.axis == 2 })?.to ?? stW.wzDeg }
                stW.pressRightAxis(2); let a1: Double = toZ()
                stW.pressRightW(); let a2: Double = toZ()
                stW.pressRightW(); let a3: Double = toZ()
                stW.pressRightW(); let a4: Double = toZ()
                stW.pressRightAxis(2, back: true); let a5: Double = toZ()
                let ok: Bool = abs(a1 - 90) < 1e-6 && abs(abs(a2) - 180) < 1e-6 && abs(a3 + 90) < 1e-6 && abs(a4) < 1e-6 && abs(a5 + 90) < 1e-6 && z0 == 0
                check(ok, String(format: "w の札：z のあとは Z-W を ＋90° ずつ続ける（%.0f → %.0f → %.0f → %.0f、⇧ z で %.0f）", a1, a2, a3, a4, a5))
            }
            do {   // 走っている大円を見せる：前に走った円（gcRide）が残っていても、自分の道（大円のプリセット）の間は 今の弧の大円を使う（アナで重なっても取りちがえない）
                if let rr = Renderer(device: MTLCreateSystemDefaultDevice()!) {
                    let keepGet = HyperLabState.walkRendererGet
                    HyperLabState.walkRendererGet = { rr }
                    let ana = SIMD4<Double>(0, 0, 0, 1)
                    rr.gcRide = RingS3(c: SIMD4<Double>(0, 0, 0, 0), e1: ana, e2: SIMD4<Double>(1, 0, 0, 0), rho: 1)   // 前に走った W-X
                    rr.pathMode = .custom; rr.cr.P = ana; rr.cr.b = SIMD4<Double>(0, 1, 0, 0); rr.cr.len = .pi / 2; rr.cam.w.p = ana   // 今は W-Y の弧の始め（アナ）
                    let stR = HyperLabState(), g1 = stR.gcRideRing()
                    rr.pathMode = .none; let g2 = stR.gcRideRing()             // 決まった道をやめて円で走っている時は、前の円
                    HyperLabState.walkRendererGet = keepGet
                    let okR: Bool = (g1.map { abs($0.e2.y) > 0.999 } ?? false) && (g2.map { abs($0.e2.x) > 0.999 } ?? false)
                    check(okR, "走っている大円を見せる：自分の道の間は今の弧（W-Y）、円で走っている時は その円（W-X）。アナで重なっても取りちがえない")
                }
            }
            do {   // 菊：8 極めぐりを 1 周ごとに 120°／n 回す。どの区間も 90°・糸はいつもアナとカタを通る・120° 回すと 3 本が入れかわって閉じる
                var okK = true, minK = 180.0, cnt: [Int] = []
                for n in 3...5 {
                    let pk = RouteStore.kikuPoints(n).map { SIMD4<Double>($0.1[0], $0.1[1], $0.1[2], $0.1[3]) }
                    cnt.append(pk.count)
                    for i in pk.indices { let a = pk[i], b = pk[(i + 1) % pk.count]; if abs(simd_dot(a, b)) > 1e-9 || abs(simd_length(a) - 1) > 1e-9 { okK = false } }
                    let ds: [SIMD4<Double>] = stride(from: 1, to: pk.count, by: 2).map { pk[$0] }.filter { abs($0.w) < 1e-9 }
                    for i in ds.indices { for j in ds.indices where j > i { let c = abs(simd_dot(ds[i], ds[j])); if c < 0.9999 { minK = min(minK, acos(c) * 180 / .pi) } } }
                    if pk.count != 12 * n || pk.count > RouteStore.maxPts { okK = false }
                }
                let q = simd_quatd(angle: 2 * .pi / 3, axis: simd_normalize(SIMD3<Double>(1, 1, 1))), ex: SIMD3<Double> = q.act(SIMD3<Double>(1, 0, 0))
                let closes: Bool = simd_distance(ex, SIMD3<Double>(0, 1, 0)) < 1e-9 || simd_distance(ex, SIMD3<Double>(0, 0, 1)) < 1e-9
                check(okK && closes && minK > 5, String(format: "菊：3・4・5 周で %d・%d・%d 点、どの区間も 90°、120° で閉じる（いちばん近い糸 %.1f°）", cnt[0], cnt[1], cnt[2], minK))
            }
            do {   // てまり：アナとカタを通る大円 10 本。向きはむらなく（正十二面体の軸：どの 2 本も 41.8° 以上はなれる）、どの区間も 90°
                let ds = RouteStore.temariDirs().map { SIMD3<Double>($0[0], $0[1], $0[2]) }
                var minAng = 180.0
                for i in ds.indices { for j in ds.indices where j > i { minAng = min(minAng, acos(min(1, abs(simd_dot(ds[i], ds[j])))) * 180 / .pi) } }
                let P: [SIMD4<Double>] = ds.flatMap { d in [SIMD4<Double>(0, 0, 0, 1), SIMD4<Double>(d, 0), SIMD4<Double>(0, 0, 0, -1), SIMD4<Double>(-d, 0)] }   // addTemari と同じ並び（RouteStore は保存に書くので作らない）
                var arcOK = true
                for i in P.indices { let a = P[i], b = P[(i + 1) % P.count]; if abs(simd_dot(a, b)) > 1e-9 || abs(simd_length(a) - 1) > 1e-9 { arcOK = false } }
                check(ds.count == 10 && minAng > 41.5 && P.count == 40 && P.count <= RouteStore.maxPts && arcOK, String(format: "てまり：糸 %d 本（いちばん近い 2 本で %.1f°）・%d 点・どの区間も 90°", ds.count, minAng, P.count))
            }
            do {   // 同じ軸のボタンをもう一度：同じ大円を 別の角度（w′ がちがう向き）から。上にする軸は上を向いたまま
                let stV = HyperLabState(); stV.gcUp = 3
                let a = simd_normalize(SIMD4<Double>(0.3, -0.5, 0.7, -0.2)), b0 = SIMD4<Double>(-0.4, 0.2, 0.5, 0.6), b = simd_normalize(b0 - a * simd_dot(b0, a))
                var ts: [[Double]] = [], ups: [Double] = [], onW: [Double] = []
                for v in 0..<4 {
                    stV.gcVar = v; let t = stV.gcPlaneTarget(a, b); ts.append(t)
                    let g = SIMD4<Double>(t[0], t[1], t[2], t[3]), n = SIMD3<Double>(sin(t[4]) * cos(t[5]), sin(t[5]), cos(t[4]) * cos(t[5]))
                    ups.append(stV.gcUpScore(g, n)); onW.append(max(abs(stV.rot4(a, g).w), abs(stV.rot4(b, g).w)))
                }
                func differ(_ p: [Double], _ q: [Double]) -> Bool { zip(p, q).contains { abs(remainder($0 - $1, 2 * .pi)) > 1e-3 } }
                let okV: Bool = differ(ts[0], ts[1]) && differ(ts[1], ts[2]) && ups.allSatisfy { $0 > 0.5 } && onW.allSatisfy { $0 < 1e-6 }
                check(okV, String(format: "同じ軸をもう一度：別の角度の 4 通り（上を向く %.2f・%.2f・%.2f・%.2f、円は w′＝0 のまま）", ups[0], ups[1], ups[2], ups[3]))
            }
            do {   // 大円に見せる「ふだん」：XY の大円なら x が右・y か w が上・z が手前
                let stH = HyperLabState(); stH.gcUp = 4
                let tg = stH.gcPlaneTarget(SIMD4<Double>(1, 0, 0, 0), SIMD4<Double>(0, 1, 0, 0)), gH = SIMD4<Double>(tg[0], tg[1], tg[2], tg[3])
                let nH = SIMD3<Double>(sin(tg[4]) * cos(tg[5]), sin(tg[5]), cos(tg[4]) * cos(tg[5]))
                var upH: SIMD3<Double> = SIMD3<Double>(0, 1, 0) - nH * nH.y; upH = simd_normalize(upH)
                let rtH: SIMD3<Double> = simd_cross(upH, nH)
                let ex4: SIMD4<Double> = stH.rot4(SIMD4<Double>(1, 0, 0, 0), gH), ey4: SIMD4<Double> = stH.rot4(SIMD4<Double>(0, 1, 0, 0), gH), ew4: SIMD4<Double> = stH.rot4(SIMD4<Double>(0, 0, 0, 1), gH)
                let xr: Double = simd_dot(SIMD3<Double>(ex4.x, ex4.y, ex4.z), rtH)
                let yu: Double = max(simd_dot(SIMD3<Double>(ey4.x, ey4.y, ey4.z), upH), simd_dot(SIMD3<Double>(ew4.x, ew4.y, ew4.z), upH))
                check(xr > 0.9 && yu > 0.9, String(format: "大円に見せる「ふだん」：XY の大円で x が右（%.2f）・y か w が上（%.2f）", xr, yu))
            }
            do {   // 空気：ナビエ・ストークスの渦とコースター
                let ar = AirSim(); var ls: [Float] = []
                for i in 0..<600 { ar.tick(speed: 0.6, cross: 0); if i >= 240 { ls.append(ar.lift) } }
                let me = ls.reduce(0, +) / Float(ls.count); var zc = 0
                for i in 1..<ls.count where (ls[i - 1] - me) * (ls[i] - me) < 0 { zc += 1 }
                let al = AirSim(); var lp: Float = 0, ln: Float = 0
                for _ in 0..<420 { al.tick(speed: 0.6, cross: 0.6); lp += al.lift }; for _ in 0..<420 { al.tick(speed: 0.6, cross: -0.6); ln += al.lift }
                var hiM = 0.0, loM = 0.0, peak = 0.0, sum = 0.0, n = 0.0
                if let cr = Renderer(device: MTLCreateSystemDefaultDevice()!) {
                    cr.resetNorth(); cr.walking = true; cr.autoSpeed = 1; cr.coastOn = true
                    for _ in 0..<300 { cr.cam.w.p = SIMD4(0, 0, 0, 1); cr.step(1.0 / 60) }; hiM = cr.coastM
                    for _ in 0..<300 { cr.cam.w.p = SIMD4(0, 0, 0, -1); cr.step(1.0 / 60) }; loM = cr.coastM
                    cr.coastOn = false; cr.meriK = 1; cr.topK = 1.6; cr.resetNorth(); cr.walking = true; cr.autoSpeed = 1; for _ in 0..<60 { cr.step(1.0 / 60) }
                    for i in 0..<21600 { cr.step(1.0 / 60); peak = max(peak, cr.coastM); if i > 7200 { sum += cr.coastM; n += 1 } }   // まっすぐ 6 分
                }
                // 本当の時間で進める：36 コマでも 30 コマでも、1 秒に進む回数は同じ
                let a30 = AirSim(), a36 = AirSim(); var l30: [Float] = [], l36: [Float] = []
                for _ in 0..<(30 * 8) { a30.tick(speed: 0.6, cross: 0, dt: 1.0 / 30) }; l30.append(a30.lift)
                for _ in 0..<(36 * 8) { a36.tick(speed: 0.6, cross: 0, dt: 1.0 / 36) }; l36.append(a36.lift)
                check(abs(l30[0] - l36[0]) < 1e-3, "空気：本当の時間で進む（30 コマと 36 コマで 8 秒後の揚力が同じ \(l30[0]) ・ \(l36[0])）")
                check(zc >= 6 && lp > 0 && ln < 0 && hiM < 0.6 && loM > 1.1 && peak < 1.6 && abs(sum / max(1, n) - 1) < 0.12, "空気：カルマン渦で揚力がゆれ（\(zc / 2) 往復）、横風の向きで力が変わる。コースターはアナ極で ×\(String(format: "%.2f", hiM))・カタ極で ×\(String(format: "%.2f", loM))。直線の最高は ×\(String(format: "%.2f", peak))で上がり続けず、平均 ×\(String(format: "%.2f", sum / max(1, n)))")
            }
            do {   // らくらく書き出し：周の道のりを測る
                let ex = VideoExport.shared, kp = ex.genPath, set0 = Settings()
                ex.genPath = PathMode.tour.rawValue
                let l1 = MTLCreateSystemDefaultDevice().map { ex.lapDistance($0, set0).0 ?? 0 } ?? 0
                ex.genPath = kp
                let mg = EasyExport.merged([[0.1, 0.3], [0.5, 0.7]], 0.25, 0.55), mg2 = EasyExport.merged([[0.1, 0.3]], 0.6, 1)
                check(mg == [[0.1, 0.7]] && mg2 == [[0.1, 0.3], [0.6, 1]], "らくらく書き出し：ダイブの区間は重なるとまとまり、離れていれば別の区間のまま")
                let rm = EasyExport.removed([[0, 1]], 0.3, 0.5), rm2 = EasyExport.removed(rm, 0.7, 0.8), rm3 = EasyExport.removed([[0.35, 0.45], [0.6, 0.8]], 0.3, 0.5)
                let fl = EasyExport.flipped([[0.1, 0.3], [0.6, 1]], at: 0.2), fl2 = EasyExport.flipped([[0.1, 0.3], [0.6, 1]], at: 0.4), fl3 = EasyExport.flipped([], at: 0.4)
                check(rm == [[0, 0.3], [0.5, 1]] && rm2 == [[0, 0.3], [0.5, 0.7], [0.8, 1]] && rm3 == [[0.6, 0.8]], "らくらく書き出し：ダイブなしを塗ると、ダイブの区間が分かれて何か所でも入る")
                check(fl == [[0.6, 1]] && fl2 == [[0.1, 1]] && fl3 == [[0, 1]], "らくらく書き出し：バーを押すと、その区間の色が反対になる")
                check(l1 > 3, "らくらく書き出し：1 周の道のりを測れる（\(String(format: "%.2f", l1))）。小数の周はこの道のりで止める")
            }
            do {   // R の世界を滑らかに降りる
                let sg = HyperLabState(); sg.noSink = true; sg.worldR = 0.6; sg.glideDir = -1
                var last = 0.6, maxStep = 0.0, up = true, t = 0.0
                while t < 30 { sg.tickGlide(1.0 / 60); maxStep = max(maxStep, last - sg.worldR); if sg.worldR > last + 1e-12 { up = false }; last = sg.worldR; t += 1.0 / 60 }
                let landed = sg.worldR == 0.05 && sg.glideDir == 0
                sg.glideDir = 1; for _ in 0..<120 { sg.tickGlide(1.0 / 60) }; sg.glideDir = 0; for _ in 0..<300 { sg.tickGlide(1.0 / 60) }
                let stopped = sg.worldR > 0.05 && sg.worldR < 0.2 && sg.glideV == 0
                check(landed && up && maxStep <= HyperLabState.glideMax / 60 * 1.01 && stopped, "R の世界：▼ でなめらかに降りて R 0.05 に着地し（1 コマの最大 \(String(format: "%.4f", maxStep))）、▲ で上り、■ ですっと止まる（R \(String(format: "%.3f", sg.worldR))・着地 \(landed)・止まった \(stopped)）")
            }
            do { let p120 = HyperLabRenderer.pentagons120.count, p12 = HyperLabRenderer.pentagons(Array(zip([SIMD3<Double>](), [SIMD3<Double>]()))).count
                 check(p120 == 720 && p12 == 0, "正 120 胞体の面：辺のつながりから五角形を \(p120) 枚（720 枚のはず）")
                 let c = HyperLabRenderer.cells120, sizes = (0..<12).map { r in c.ring.filter { $0 == r }.count }
                 let within = c.faceCells.filter { c.ring[$0.0] == c.ring[$0.1] }.count
                 let perCell = c.faceCells.reduce(into: [Int](repeating: 0, count: c.centers.count)) { $0[$1.0] += 1; $0[$1.1] += 1 }
                 check(c.centers.count == 120 && sizes.allSatisfy { $0 == 10 } && !c.ring.contains(-1) && within == 120 && perCell.allSatisfy { $0 == 12 },
                       "正 120 胞体の部屋：中心 \(c.centers.count) 個（120）、どの部屋も面 12 枚、10 部屋の輪が 12 本 \(sizes)、輪の中で隣り合う面 \(within) 枚（120）") }
            check(VideoExport.stopLimit(0) == 1200 && VideoExport.stopLimit(3) == 180, "止めるタイマー：3 分で 180 秒、なしなら 20 分で止める")
            do {   // 道の保存と呼び出し
                var ok = false
                if let cr = Renderer(device: MTLCreateSystemDefaultDevice()!) {
                    cr.startTourFlow(show: true)
                    let rt = cr.savableRoute, one = rt.map { RouteStore.merged([], name: "朝の道", $0) }, two = one.flatMap { o in rt.map { RouteStore.merged(o.routes, name: "朝の道", $0) } }
                    let three = two.flatMap { o in rt.map { RouteStore.merged(o.routes, name: "夜の道", $0) } }
                    let data = (try? JSONEncoder().encode(three?.routes ?? [])) ?? Data(), back = (try? JSONDecoder().decode([CustomRoute].self, from: data)) ?? []
                    if let s = one?.saved { cr.stopWalking(); cr.pickRoute(s); cr.walkFromHere() }
                    ok = rt?.flow == true && two?.routes.count == 1 && two?.saved.id == one?.saved.id && back.count == 2 && back[0].flow == true && cr.pathMode == .custom && cr.cr.title == "朝の道"
                }
                check(ok, "道の保存：今の道を名前で保存（同じ名前は入れかえ、別の名前は足す）。保存の形で戻せて、呼び出して歩ける")
            }
            do {   // えらんだ球層だけ：番号と w の対応・何枚でも・なし・4 方向・層数を変えた時・保存の往復・送り
                let st = HyperLabState(); st.noSave = true; st.layers = 11; st.layersLink = false; st.shellMode = 0; st.hemi = 0; st.coordModel = 0; st.poleBalls = false
                var ok = false, note = ""
                if let r = HyperLabRenderer(side: .right, state: st, view: nil) {
                    st.pickSet = [1, 11, 21, 4]; st.pickOn = false; st.bump(); _ = r.image(160, 135); let all = r.ranges.count
                    st.pickOn = true; st.bump(); _ = r.image(160, 135); let four = r.ranges.count
                    let ws: [Double] = r.layerList(pick: true).map { $0.w / HyperLabRenderer.R }
                    let order: Bool = ws.count == 4 && ws[0] > 0.99 && ws[1] > 0.7 && abs(ws[2]) < 1e-9 && ws[3] < -0.99
                    st.pickSet = []; st.bump(); _ = r.image(160, 135); let none = r.ranges.count
                    st.pickSet = [2, 11]; st.shellMode = 1; st.bump(); _ = r.image(160, 135); let dir4 = r.ranges.count; st.shellMode = 0
                    st.coordModel = 6; st.bump(); _ = r.image(160, 135); let smooth = r.ranges.count, sm0 = 2 * st.layersNow - 1; st.coordModel = 0
                    st.pickSet = [1, 11, 21]; st.layers = 7; let re = st.pickSet; st.layers = 11
                    st.pickSet = [1, 21]; st.pickShift(1); let sh = st.pickSet; st.pickShift(-1); let bk = st.pickSet
                    let b = HyperLabState(); b.noSave = true; b.apply(st.snapshot)
                    let okA: Bool = all == 21 && four == 4 && order && none == 0 && dir4 == 8 && smooth == sm0
                    let okB: Bool = re == [1, 7, 13] && sh == [1, 2] && bk == [1, 21] && b.pickOn && b.pickSet == [1, 21]
                    ok = okA && okB
                    note = "全部 \(all)・4 枚 \(four)・なし \(none)・4 方向 \(dir4)・なめらか \(smooth)・層数 7 で \(re.sorted())・送り \(sh.sorted())"
                }
                check(ok, "えらんだ球層だけ：" + note)
            }
            do {   // 技の道 6 本：アナ極から出てカタ極も通る・止まらず 1 周して閉じる・急な角がない・式どおりの形・名前の点を全部通る・周回が進む
                func a4(_ a: [Double]) -> V4 { V4(a[0], a[1], a[2], a[3]) }
                func ang(_ a: V4, _ b: V4) -> Double { acos(max(-1, min(1, dot4(a, b)))) }
                for (k, wd) in RouteStore.wild.enumerated() {
                    let pts = RouteStore.wildPoints(k), named = pts.filter { $0.name != Renderer.detourName }.map { a4($0.p) }
                    var ok = pts.count <= RouteStore.maxPts && pts.allSatisfy { abs(simd_length(a4($0.p)) - 1) < 1e-9 }
                    guard let cr = Renderer(device: MTLCreateSystemDefaultDevice()!) else { continue }
                    let rt = CustomRoute(name: wd.0, pts: pts, flow: true)
                    cr.set = .plain; cr.resetOnRoute(rt); cr.startCustom(rt)
                    let len: Double = cr.cr.flow?.len ?? 0, ds = 0.005
                    var L: [V4] = [], minR = 9.0, off = 0.0, seen = Set<Int>()
                    for _ in 0..<Int(len / ds) + 200 where cr.pathMode == .custom { cr.crStep(ds); L.append(cr.cam.w.p) }
                    for i in stride(from: 8, to: L.count - 8, by: 4) {                 // 曲がりの半径（0.04 はなれた 3 点から）
                        let a: V4 = L[i - 8], b: V4 = L[i], c: V4 = L[i + 8]
                        let d1: V4 = b - a, d2: V4 = c - b
                        let turn: Double = acos(max(-1, min(1, simd_dot(simd_normalize(d1), simd_normalize(d2)))))
                        minR = min(minR, 0.04 / max(1e-6, turn))
                    }
                    for (j, q) in named.enumerated() where L.contains(where: { ang($0, q) < 0.02 }) { seen.insert(j) }
                    do {                                                               // 式の曲線からのずれ
                        let C = (0..<6000).compactMap { RouteStore.wildCurve(k, Double($0) / 6000) }.map(a4)
                        for i in stride(from: 0, to: L.count, by: 20) { off = max(off, acos(min(1, C.map { dot4($0, L[i]) }.max() ?? 0))) }
                    }
                    let laps = cr.journey.lap
                    let nearA: Double = L.map { ang($0, V4(0, 0, 0, 1)) }.min() ?? 9, nearK: Double = L.map { ang($0, V4(0, 0, 0, -1)) }.min() ?? 9
                    ok = ok && pts.first?.name == "アナ極" && nearA < 0.01 && nearK < 0.01
                    ok = ok && cr.pathMode == .custom && L.allSatisfy { ($0.x + $0.y + $0.z + $0.w).isFinite } && seen.count == named.count && minR > 0.15 && off < 0.05 && laps >= 2
                    check(ok, String(format: "技の道「%@」：%d 点・1 周 %.1f（大円の %.1f 倍）・いちばん急な曲がりの半径 %.2f・式とのずれ %.1f°・名前の点 %d/%d・%d 周目・アナまで %.2f°・カタまで %.2f°", wd.0, pts.count, len, len / (2 * .pi), minR, off * 180 / .pi, seen.count, named.count, laps, nearA * 180 / .pi, nearK * 180 / .pi))
                }
            }
            do {   // 道のなめらかさ：歩いた跡から曲がりの半径と、曲がり方の急な変化（0.04 進む間の変わり方）を測り、点をつないだ前の作りとくらべる
                func swing(_ pts: [RoutePoint], _ curve: Bool, from: Int = 0) -> (lo: Double, hi: Double, jump: Double, near: Double) {
                    guard let cr = Renderer(device: MTLCreateSystemDefaultDevice()!) else { return (0, 9, 9, 9) }
                    Renderer.flowByCurve = curve; defer { Renderer.flowByCurve = true }
                    let rt = CustomRoute(name: "確かめ", pts: Array(pts[from...] + pts[..<from]), flow: true)
                    cr.set = .plain; cr.resetOnRoute(rt); cr.startCustom(rt)
                    var L: [V4] = [], ks: [Double] = [], near = 0.0
                    for _ in 0..<Int((cr.cr.flow?.len ?? 0) / 0.005) { cr.crStep(0.005); L.append(cr.cam.w.p) }
                    for i in stride(from: 8, to: L.count - 8, by: 2) {
                        let d1: V4 = simd_normalize(L[i] - L[i - 8]), d2: V4 = simd_normalize(L[i + 8] - L[i])
                        let turn: Double = acos(max(-1, min(1, simd_dot(d1, d2)))); ks.append(turn / 0.04)
                    }
                    guard ks.count > 9 else { return (0, 9, 9, 9) }
                    var jump = 0.0; for i in 4..<ks.count { jump = max(jump, abs(ks[i] - ks[i - 4])) }
                    for q in pts { let v = V4(q.p[0], q.p[1], q.p[2], q.p[3]); near = max(near, acos(max(-1, min(1, L.map { simd_dot($0, v) }.max() ?? 0)))) }
                    return (1 / (ks.max() ?? 9), 1 / max(1e-6, ks.min() ?? 9), jump, near)
                }
                var list: [(String, [RoutePoint], Bool)] = RouteStore.wild.enumerated().map { ($0.element.0, RouteStore.wildPoints($0.offset), $0.offset == 1 || $0.offset == 4) }
                list.append(("極めぐり", Renderer.tourPoints(show: false), true)); list.append(("極めぐりショー", Renderer.tourPoints(show: true), false))
                for (nm, pts, same) in list {
                    let a = swing(pts, false), b = swing(pts, true), c = swing(pts, true, from: 5)
                    let ok: Bool = b.lo >= a.lo - 0.01 && b.jump <= a.jump + 0.01 && b.near < 0.01 && (!same || b.hi / b.lo < 1.03) && abs(c.lo - b.lo) < 0.02
                    check(ok, String(format: "道のなめらかさ「%@」：曲がりの半径 前 %.2f〜%.2f → 今 %.2f〜%.2f・曲がり方の急な変化 %.2f → %.2f・点からのずれ %.2f°・途中から歩いても %.2f〜%.2f", nm, a.lo, a.hi, b.lo, b.hi, a.jump, b.jump, b.near * 180 / .pi, c.lo, c.hi))
                }
            }
            do {   // 広角ショーカメラの揺れ止め：カメラが 1 秒に何度回るか（自分のいる所の進みを引いた、まわりの景色の回り）を、揺れ止めなしとくらべる
                func sway(_ pts: [RoutePoint], _ off: Bool, _ mode: Int = 2) -> (mean: Double, top: Double, k: Double, kmin: Double, jump: Double)? {
                    guard let cr = Renderer(device: MTLCreateSystemDefaultDevice()!) else { return nil }
                    let st = HyperLabState(); st.noSave = true; st.autoCam = true; st.camShow = true; st.showMode = mode; st.diveThird = true; st.diveT = 1; st.diveManual = true
                    guard let r = HyperLabRenderer(side: .right, state: st, view: nil) else { return nil }
                    HyperLabRenderer.steadyOff = off; defer { HyperLabRenderer.steadyOff = false }
                    let rt = CustomRoute(name: "確かめ", pts: pts, flow: true)
                    cr.set = .plain; cr.resetOnRoute(rt); cr.startCustom(rt)
                    r.walkOverride = { let F = cr.cam.lookFrame(); let p = cr.cam.w.p; var u: V4 = cr.cam.w.u; u -= F.L * dot4(u, F.L); u = simd_normalize(u); var x: V4 = cr.cam.w.r; x -= F.L * dot4(x, F.L); x -= u * dot4(x, u); x = simd_normalize(x)
                        return .init(trail: [p], pos: p, head: F.L, space: false, fwd: F.L, vR: x, vU: u, vL: F.L, fov: 70) }
                    var old: [V4]? = nil, sp: [Double] = [], ks: [Double] = [], jump = 0.0
                    let v = 0.35, dt = 1.0 / 60
                    for i in 0..<(90 * 60) {
                        cr.crStep(v * dt); r.autoCamForTest(dt)
                        guard let w = r.walkOverride?() else { continue }
                        let F = r.lagFrame(w, 1, step: dt), q = simd_double3x3(r.camQ), p = w.pos
                        func ax(_ c: SIMD3<Double>) -> V4 { let a: V4 = F.0 * c.x + F.1 * c.y; return a - F.2 * c.z }
                        let now: [V4] = [ax(q.columns.0), ax(q.columns.1), ax(q.columns.2)]
                        if let o = old, i > 15 * 60 {
                            var tr = 0.0
                            for j in 0..<3 { let t: V4 = simd_normalize(o[j] - p * dot4(o[j], p)); tr += max(-1, min(1, dot4(t, now[j]))) }
                            let a: Double = acos(max(-1, min(1, (tr - 1) / 2))) * 180 / .pi / dt
                            sp.append(a); ks.append(r.steadyK); if let l = sp.dropLast().last { jump = max(jump, abs(a - l)) }
                        }
                        old = now
                    }
                    let s = sp.sorted(); guard s.count > 100 else { return nil }
                    return (s.reduce(0, +) / Double(s.count), s[s.count * 95 / 100], ks.max() ?? 0, ks.min() ?? 0, jump)
                }
                for (nm, pts, want) in [("バレルロール", RouteStore.wildPoints(1), 1), ("宙返り", RouteStore.wildPoints(0), 1), ("三つ葉結び", RouteStore.wildPoints(2), 0), ("五つ葉結び", RouteStore.wildPoints(4), 0), ("極めぐり", Renderer.tourPoints(show: false), 0)] {
                    guard let a = sway(pts, true), let b = sway(pts, false) else { check(false, "揺れ止め"); continue }
                    let ok: Bool = want == 1 ? b.k > 0.9 && b.mean < a.mean * 0.7 : want == 0 ? b.k < 0.01 : true
                    check(ok && b.jump < 60, String(format: "広角の揺れ止め「%@」：景色の回り 平均 %.0f → %.0f°/秒・速い時 %.0f → %.0f°/秒・効き %.2f〜%.2f・となりのコマとの差 %.1f → %.1f", nm, a.mean, b.mean, a.top, b.top, b.kmin, b.k, a.jump, b.jump))
                }
                if let tr = Renderer(device: MTLCreateSystemDefaultDevice()!) {      // 極めぐりショーは外す（急な動きが持ち味）
                    let keep = HyperLabState.walkRendererGet; tr.set = .plain; tr.startTourFlow(show: true)
                    HyperLabState.walkRendererGet = { tr }; let b = sway(Renderer.tourPoints(show: true), false); HyperLabState.walkRendererGet = keep
                    check((b?.k ?? 1) == 0, "広角の揺れ止め：極めぐりショーでは効かない（元の動きのまま）")
                }
                if let b = sway(RouteStore.wildPoints(1), false, 1) { check(b.k == 0, "広角の揺れ止め：ほかのショーカメラ（B）では効かない") }
            }
            do {   // ドーナツ窓：立体射影した面が、本当に回転体のドーナツの上にあるか（輪からの距離がどこも同じ）・道が今の太さの面に乗るか・太さが 0°→90°→0°
                var worst = 0.0, lo = 9.0, hi = 0.0
                for a in [0.15, 0.5, .pi / 4, 1.1, 1.4] { for k in 0..<2 {
                    let sn: Double = k == 0 ? sin(a) : cos(a), R: Double = 1 / (1 + sn), rr: Double = sn / (1 + sn)
                    for i in 0..<24 { for j in 0..<24 {
                        let P = HLDonutView.place(k, Double(i) * .pi / 12 + 0.01, Double(j) * .pi / 12 + 0.01, a), h: Double = (P.x * P.x + P.y * P.y).squareRoot() - R
                        worst = max(worst, abs((h * h + P.z * P.z).squareRoot() - rr))
                    } }
                } }
                for i in 0..<400 { if let v = RouteStore.wildCurve(5, Double(i) / 400) { let d = HyperLabState.donutFat(SIMD4(v[0], v[1], v[2], v[3])) * 180 / .pi; lo = min(lo, d); hi = max(hi, d) } }
                check(worst < 1e-9 && lo < 0.5 && hi > 89, String(format: "ドーナツ窓：写した面は回転体のドーナツそのもの（ずれ %.1e）・道の太さ %.1f°〜%.1f°", worst, lo, hi))
            }
            do {   // さんぽの歩く・停止・最初から
                var ok = false, gap = 9.0
                if let cr = Renderer(device: MTLCreateSystemDefaultDevice()!) {
                    cr.startTourFlow(show: true); for _ in 0..<600 { cr.step(1.0 / 60) }
                    cr.stopWalking(); let stopped = cr.pathMode == .none, here = cr.cam.w.p, lap0 = cr.journey.lap
                    cr.walkFromHere(); cr.step(1.0 / 60); gap = acos(max(-1, min(1, dot4(here, cr.cam.w.p))))
                    let walked = cr.pathMode == .custom && cr.lastRoute?.pts.first?.p == Renderer.tourPoints(show: true).first?.p
                    for _ in 0..<120 { cr.step(1.0 / 60) }
                    cr.restartRoute(); let atStart = cr.cam.w.p.w > 0.999 && cr.pathMode == .custom && cr.journey.lap == 1
                    ok = stopped && walked && gap < 0.05 && atStart && lap0 >= 1
                }
                check(ok, "さんぽ：停止で止まり、歩くでその場から道を作り直し（飛び \(String(format: "%.3f", gap))）、最初からで ① に戻る")
            }
            do {   // 極のドップラー：アナ極へ近づくと高く前から、離れると低く後ろから。カタ星は前後が反対
                let ed = sin(0.3), ec = cos(0.3), R = SIMD4<Double>(1, 0, 0, 0), U = SIMD4<Double>(0, 1, 0, 0)
                let pA = SIMD4<Double>(0, 0, ed, ec), hIn = SIMD4<Double>(0, 0, -ec, ed)
                let inA = HyperSound.flyPass(pA, head: hIn, right: R, up: U, feel: 1), outA = HyperSound.flyPass(pA, head: -hIn, right: R, up: U, feel: 1)
                let pK = SIMD4<Double>(0, 0, ed, -ec), hK = SIMD4<Double>(0, 0, -ec, -ed), inK = HyperSound.flyPass(pK, head: hK, right: R, up: U, feel: 1)
                let far = HyperSound.flyPass(SIMD4(0.70710678, 0, 0, 0.70710678), head: SIMD4(-0.7, 0, 0.7, 0), right: R, up: U, feel: 1)
                let quiet = s.renderTest(seconds: 1, speed: 0.5, zoom: 1), loud = s.renderTest(seconds: 1, speed: 0.5, zoom: 1, fly: 1.5)
                check(inA.hz > outA.hz * 1.5 && inA.at.z < 0 && outA.at.z > 0 && inK.at.z > 0 && inK.amp > 0.5 && far.amp < 0.01 && loud.rms > quiet.rms && loud.peak <= 1.2, "星の音：アナ極へ近づくと高く前から（\(Int(inA.hz)) Hz）、離れると低く後ろから（\(Int(outA.hz)) Hz）、カタ星は近づく時に後ろから、遠いと鳴らず、割れない（山 \(loud.peak)）")
            }
            let spR = s.renderTest(seconds: 1, speed: 1, zoom: 1, at: SIMD3(1.5, 0, 0)), spL = s.renderTest(seconds: 1, speed: 1, zoom: 1, at: SIMD3(-1.5, 0, 0))
            check(spR.rmsR > spR.rms * 1.1 && spL.rms > spL.rmsR * 1.1 && spR.peak < 1,   // 低い音が多いので、左右の差は 1 割ほど（低い音ほど耳の差が小さい。高いパチパチを消したので前より小さい）
                  String(format: "空間オーディオ：右から鳴らすと右の耳 %.3f > 左 %.3f、左から鳴らすと左 %.3f > 右 %.3f（割れない）", spR.rmsR, spR.rms, spL.rms, spL.rmsR))
            if let dir = ProcessInfo.processInfo.environment["S3_SNDWAV"] {     // 聞いて確かめる用：風切り音を wav に
                for (n, sp, z, tr) in [("1_遅い", 0.4, 0.0, 0.0), ("2_速い", 1.0, 0.0, 0.0), ("3_ズーム", 1.0, 1.0, 0.0), ("4_ズーム右へ曲がる", 1.0, 1.0, 1.0), ("5_ズーム中くらい", 0.6, 1.0, 0.0)] {
                    _ = s.renderTest(seconds: 4, speed: sp, zoom: z, turn: tr, wav: dir + "/風切り_\(n).caf")
                }
            }
            let icy = s.renderTest(seconds: 0.5, speed: 0, zoom: 1, iceAt: 0.05), icyNo = s.renderTest(seconds: 0.5, speed: 0, zoom: 1)
            check(icy.rms > 0.005 && icy.rms > icyNo.rms * 10 && icy.peak < 0.95, String(format: "シュパッ：止まっていても聞こえる（%.4f、鳴らさないと %.5f）、割れない（いちばん大きい値 %.2f）", icy.rms, icyNo.rms, icy.peak))
            if let dir = ProcessInfo.processInfo.environment["S3_SNDWAV"] { _ = s.renderTest(seconds: 2, speed: 0.8, zoom: 1, turn: 0.6, iceAt: 0.5, wav: dir + "/シュパッ.caf") }
            check(still.rms < 1e-4 && slow.rms > still.rms && fast.rms > slow.rms && dive.rms > fast.rms * 1.5 && dive.peak < 0.99 && turn.rms > dive.rms && turn.rms < dive.rms * 2.6 && turn.peak < 0.99 && bell.rms > 0.01 && fast.rms < dive.rms * 0.08 && bellFar.rms > bell.rms * 0.8,
                  String(format: "風切り音：止まると無音（%.4f）、遅い %.4f < 外から全速 %.4f（かすか）< ズームで寄る %.3f < 曲がる %.3f（いちばん大きい値 %.2f、割れない）。チリン 寄って %.3f・外からも %.3f（いつも聞こえる）",
                         still.rms, slow.rms, fast.rms, dive.rms, turn.rms, max(dive.peak, turn.peak), bell.rms, bellFar.rms))
        }
        do {                                                             // ズーム中に回した分は、離すとゆーっくり戻る
            let st = HyperLabState(); st.diveYawOff = 1.0; st.tickDive(0)
            var at: [Double] = []
            for i in 1...480 { st.tickDive(1.0 / 60); if i == 30 || i == 120 || i == 240 || i == 480 { at.append(st.diveYawOff) } }
            check(at[0] > 0.85 && at[1] > 0.2 && at[1] < 0.75 && at[2] < 0.25 && abs(at[3]) < 0.03 && at.allSatisfy { $0 > -0.02 },
                  String(format: "ズーム中に回した 1.0 は、離すと 0.5 秒で %.2f（静かに動き出す）・2 秒で %.2f・4 秒で %.2f・8 秒で %.3f（行き過ぎない）", at[0], at[1], at[2], at[3]))
        }
        do {                                                             // 線を半分は 3 つの窓の時だけ：フルサイズ・3 つの窓・戻る・ダイブの組み合わせ
            func n(_ dive: Bool, hideNavi: Bool = false, hideOv: Bool = false, ov: Bool = true, show3D: Bool = true, walkView: Bool = true, map2: Bool = true, sm: Bool = false) -> Int {
                HyperLabState.paneCount(superMap3D: sm, walkOK: true, walkView: walkView, show3D: show3D, lowView: 0, dive: dive, map2: map2, hideOv: hideOv, hideNavi: hideNavi, diveOverview: ov)
            }
            check(n(false) == 3 && n(true) == 3, "3 つの窓：ダイブしていない時も、ダイブ中（地図 2 枚）も 3 つ（線は半分）")
            check(n(true, hideNavi: true, hideOv: true) == 1, "フルサイズ（地図を 2 枚とも隠したダイブ）は 1 つ（線は全部）")
            check(n(false, hideNavi: true, hideOv: true) == 3, "フルサイズのダイブから戻ると 3 つ（線は半分に戻る）")
            check(n(true, hideNavi: true) == 2 && n(true, hideOv: true) == 2, "地図を 1 枚だけ隠したダイブは 2 つ（線は全部）")
            check(n(true, hideNavi: true, hideOv: true, ov: false) == 2, "全体像を出さない設定のフルサイズは、3D の球と 2 つ（線は全部）")
            check(n(false, show3D: false) == 2 && n(false, show3D: false, walkView: false) == 1, "3D の球を切ると 2 つ、景色も切ると超球だけの 1 つ")
            check(n(true, map2: false) == 3 && n(true, show3D: false, map2: false) == 2, "地図 2 枚を切ったダイブは、景色のまま（3D の球ありで 3 つ）")
            check(n(false, show3D: false, walkView: false, sm: true) == 3, "スーパーマップ 3D はいつも 3 つ")
            let st = HyperLabState(); st.diveWireHalf = true; st.wireHalf3 = true; st.superMap3D = true
            st.paneDive = false; let a0 = st.wireHalfNow
            st.paneDive = true; let a = st.wireHalfNow; st.superMap3D = false; st.show3D = false; st.walkView = false
            let b = st.wireHalfNow; st.wireHalf3 = false; let c = st.wireHalfNow; st.paneDive = false
            check(!a0 && a && !b && c && st.wireHalfNow, "線を半分：3 つの窓のダイブだけ を入れると、3 つの窓のダイブ中だけ半分（ダイブしていない時・超球だけは全部）。切ると いつも半分")
        }
        do {                                                             // z(w) の札（アナロジーを捨てるモード）：右の超球だけ Z-W −90°（アナ極が z の＋ へ）。左の形はそのまま。戻すと元どおり
            let st = HyperLabState(); st.lzw = 8
            if let r = HyperLabRenderer(side: .left, state: st, view: nil), let rr = HyperLabRenderer(side: .right, state: st, view: nil) {
                func spread() -> Double { r.buildLeftForBench(); return r.rings.map { Double(simd_length(SIMD3<Float>($0.b.x, $0.b.y, $0.b.z))) }.max() ?? 0 }
                func ana() -> SIMD4<Double> { st.zwOut = st.zwRightAdd(); defer { st.zwOut = 0 }; return rr.xf(SIMD4(0, 0, 0, 1)) }
                let s0 = spread(), n0 = r.rings.count
                st.toggleWHide(); let mid = st.zwSwapK(); st.wHideT0 -= 1
                let k1 = st.zwSwapK(), a1 = ana(), s1 = spread(), zwKept = st.zw, named = st.wSwapNow()
                st.lzw = 1; let k1b = st.zwSwapK(); st.lzw = 6; let k6 = st.zwSwapK(); st.lzw = 8
                // 左を ＋90° か −90° に潰してから、どの向きにぐりぐり回しても、右のアナ極は真ん中（w ＝ ±1）のまま。rot4 と xf も同じ
                var drift = 0.0
                for zq in [Double.pi / 2, -Double.pi / 2] { for (y, p, r) in [(0.0, 0.0, 0.0), (0.7, -0.4, 1.1), (-1.3, 0.9, -0.5), (2.2, 1.4, 0.3)] {
                    st.zw = zq; st.yaw = y; st.pitch = p; st.roll = r
                    let a = ana(); st.zwOut = st.zwRightAdd(); let b = st.rot4(SIMD4(0, 0, 0, 1)); st.zwOut = 0
                    drift = max(drift, hypot(hypot(a.x, a.y), a.z), simd_distance(a, b), abs(abs(a.w) - 1))
                } }
                st.zw = 0; st.yaw = 0; st.pitch = 0; st.roll = 0
                // 入れかえ中も右の 4D の遠近はいつもどおり（目の距離 camW のまま）。左もそのまま
                rr.diveSetup(); let cwOn = rr.effCamW; let cwLeft = r.camWBase()
                st.toggleWHide(); st.wHideT0 -= 1; let back = st.zwSwapK(), a0 = ana()
                rr.diveSetup(); let cwOff = rr.effCamW
                check(n0 > 3 && mid < 0.01 && abs(k1 - 1) < 1e-9 && simd_distance(a1, SIMD4(0, 0, 1, 0)) < 1e-9 && abs(s1 - s0) < 1e-12 && zwKept == 0 && named && abs(k1b - 1) < 1e-9 && k6 == 0 && back == 0 && simd_distance(a0, SIMD4(0, 0, 0, 1)) < 1e-9 && drift < 1e-9 && abs(cwOn - st.camW) < 1e-9 && abs(cwOff - st.camW) < 1e-9 && abs(cwLeft - st.camW) < 1e-9,
                      String(format: "z(w) の札（アナロジーを捨てる）：右だけ Z-W −90°（押した瞬間 %.3f → 0.6 秒で 1）・アナ極が (%.0f, %.0f, %.0f, %.0f)＝z の＋ へ・左の輪 %d 本の形はそのまま（ずれ %.1e）・保存する Z-W は %.1f のまま・影でも・両方（新）はしない・潰してどう回してもアナ極は真ん中（ずれ %.1e）・右の遠近はいつもどおり（目の距離 %.1f のまま、戻しても %.1f）・戻すと元どおり", mid, a1.x, a1.y, a1.z, a1.w, n0, abs(s1 - s0), zwKept, drift, cwOn, cwOff))
            }
        }
        do {                                                             // 停止・一時停止：一時停止は歩く計算を進めない。停止はアナ極へ戻って跡を消し、景色をすぐ隠す（一人称を出していても）
            if let wr = Renderer(device: MTLCreateSystemDefaultDevice()!) {
                let keepGet = HyperLabState.walkRendererGet; HyperLabState.walkRendererGet = { wr }
                let st = HyperLabState(); st.hideIdleWalk = true
                wr.cam.w.p = simd_normalize(SIMD4<Double>(0.4, -0.3, 0.5, 0.7)); wr.journey.trail = [wr.cam.w.p, simd_normalize(SIMD4<Double>(0.3, -0.3, 0.5, 0.75))]; wr.walking = true; wr.railCache = ("x", [wr.cam.w.p, wr.cam.w.p])
                st.setPaused(true); let p0 = wr.cam.w.p; wr.driveIfIdle(); let frozen = simd_distance(wr.cam.w.p, p0) < 1e-12
                st.stopAll(wr)
                let home = simd_distance(wr.cam.w.p, Camera().w.p) < 1e-9, clean = wr.journey.trail.isEmpty && wr.railCache.pts.isEmpty, hid = st.walkHidden, unp = !HyperLabState.pauseNow && !st.paused && !wr.walking
                st.tickWalkIdle(CACurrentMediaTime()); let keepHid = st.walkHidden
                st.lowFirst = true; let firstHid = st.walkHidden
                wr.cam.w.p = simd_normalize(SIMD4<Double>(0.1, 0, 0, 1)); st.tickWalkIdle(CACurrentMediaTime()); let shown = !st.walkHidden
                st.stopHide = false; st.walkIdleNow = true; let idleFirst = st.walkHidden
                HyperLabState.walkRendererGet = keepGet; HyperLabState.pauseNow = false
                check(frozen && home && clean && hid && unp && keepHid && firstHid && shown && idleFirst,
                      "停止・一時停止：一時停止の間は歩く計算が進まない・停止でアナ極へ戻り跡と予定の道を消して景色をすぐ隠す（一人称を出していても）・歩き出すと戻る・止まって待つと一人称でも隠す")
            }
        }
        do {                                                             // 花火と一時停止：飛んでいる花火はその角度で止まり、続きからとばずに進む。止めたあとの打ち上げは飛んで、札も出る
            let keepC = HLClock.override, keepP = HyperLabState.pauseNow, keepW = HyperLabState.walkSource
            HyperLabState.walkSource = nil; HyperLabState.pauseNow = false
            let st = HyperLabState(); st.noSave = true; st.noSink = true; st.firePeriod = 24
            func deg() -> Double { st.fireNow.t * 180 / Double.pi }
            st.fireSync = false                                          // はじめは「自分と同じ速さ」。ここでは時計で進める
            HLClock.override = 1000; st.fireOn = true
            HLClock.override = 1004; let a0 = deg()                      // 4 秒 ＝ 60°
            st.setPaused(true); HLClock.override = 1009; st.tickFirePaused(); st.pushFireTag(); let a1 = deg(), tag1 = st.live.fire.count == 3 && st.live.fire[1].contains("60.0")
            st.setPaused(false); let a2 = deg(); HLClock.override = 1011; let a3 = deg()      // あと 2 秒 ＝ 90°
            st.setPaused(true); st.fireStart(); HLClock.override = 1014; st.tickFirePaused(); st.pushFireTag(); let a4 = deg(), tag4 = st.live.fire.count == 3 && st.live.fire[1].contains("45.0")   // 止めたまま打ち上げて 3 秒 ＝ 45°
            st.setPaused(false); let a5 = deg()
            // 自分と同じ速さ：止まっている間（一時停止の間も）は時計で、走っている間は歩いた角度で進む。切りかえても角度はとばない
            var ph = 0.0, clk = 2000.0
            HyperLabState.walkSource = { .init(trail: [], pos: SIMD4(sin(ph), 0, 0, cos(ph)), space: true, fwd: SIMD4(cos(ph), 0, 0, -sin(ph)), vU: SIMD4(0, 1, 0, 0)) }
            func run(_ n: Int, _ w: Double, _ f: () -> Void) { for _ in 0..<n { clk += 0.05; HLClock.override = clk; ph += w; f() } }
            HLClock.override = clk; let c0 = deg(); st.fireSync = true; let jump = abs(deg() - c0)
            st.fireStart(); st.tickFire(); run(60, 0) { st.tickFire() }; let b0 = deg()        // 止まって 3 秒 ＝ 45°
            run(40, 0.01) { st.tickFire() }; let b1 = deg()                                    // 走って 0.4 rad ＝ 22.9°
            st.setPaused(true); run(20, 0) { st.tickFirePaused() }; let b2 = deg()             // 飛んでいる花火は、一時停止で止まる
            st.fireStart(); st.tickFirePaused(); run(60, 0) { st.tickFirePaused() }; let b3 = deg()   // 止めたまま打ち上げて 3 秒 ＝ 45°
            st.setPaused(false); let c1 = deg(); st.fireSync = false; let jump2 = abs(deg() - c1)
            // アナ・カタから：離れていても極ちょうどから、前・上・右はそろった直角の向き。打ち直しも同じ極から
            st.setPaused(false); st.fireSync = false; ph = 0.7
            func frameOK() -> Bool { let q = [st.fireP, st.fireF, st.fireU, st.fireR]; for i in 0..<4 { for j in 0..<4 where abs(simd_dot(q[i], q[j]) - (i == j ? 1 : 0)) > 1e-9 { return false } }; return true }
            st.fireFrom(1); let pA = simd_distance(st.fireP, SIMD4(0, 0, 0, 1)) < 1e-12 && frameOK()
            clk += 24.5; HLClock.override = clk; st.tickFire(); let pA2 = simd_distance(st.fireP, SIMD4(0, 0, 0, 1)) < 1e-12 && abs(deg() - 7.5) < 1e-6
            st.fireFrom(-1); let pK = simd_distance(st.fireP, SIMD4(0, 0, 0, -1)) < 1e-12 && frameOK()
            st.fireFrom(0); let pH = simd_distance(st.fireP, SIMD4(sin(ph), 0, 0, cos(ph))) < 1e-12
            // 通ったら自動で発射：アナだけ → アナの所で 1 回。カタでは打たない。両方 → 両方で
            func passes(_ mask: Int) -> [Double] {
                var hit: [Double] = []; st.fireOn = false; st.fireAuto = mask; st.fireSync = true; ph = -1; st.fireAutoW = cos(ph); st.fireAutoUp = nil
                var last = -1.0
                run(520, 0.01) { st.tickFire(); if st.fireOn { let a = atan2(st.fireP.x, st.fireP.w) * 180 / Double.pi; if hit.isEmpty || abs(a - last) > 1 { hit.append(a); last = a } } }
                st.fireAuto = 0; st.fireOn = false; st.fireSync = false; return hit
            }
            let h1 = passes(1), h2 = passes(2), h3 = passes(3)
            let auto = h1.count == 1 && abs(h1[0]) < 1.5 && h2.count == 1 && abs(abs(h2[0]) - 180) < 1.5 && h3.count == 2 && abs(h3[0]) < 1.5 && abs(abs(h3[1]) - 180) < 1.5
            // 止まっていても自分と同じ速さ：下の帯の歩く速さで 2 秒
            var still = false, stillV = SIMD2<Double>(0, 0)
            if let wr = Renderer(device: MTLCreateSystemDefaultDevice()!) {
                let keepG = HyperLabState.walkRendererGet; HyperLabState.walkRendererGet = { wr }
                wr.set.spd = 1; wr.set.cruise = 0.57                                      // 2 秒で 1 周（360°）を超えない速さ
                clk += 1; HLClock.override = clk                                          // 直前まで歩いていたので、止まったと見なす 0.2 秒を先にすませる
                st.fireOn = true; st.fireSync = true; st.fireStart(); st.tickFire(); run(40, 0) { st.tickFire() }
                stillV = SIMD2(st.fireNow.t / 2, wr.cruiseRate); still = abs(st.fireNow.t - 2 * wr.cruiseRate) < 1e-6 && wr.cruiseRate > 0.01
                HyperLabState.walkRendererGet = keepG
            }
            check(pA && pA2 && pK && pH, "花火：アナ極・カタ極ちょうどから打てて、打ち直しも同じ極から・ここからは今いる所")
            check(auto, "花火：通ったら自動で発射（アナだけ \(h1.map { Int($0.rounded()) })・カタだけ \(h2.map { Int($0.rounded()) })・両方 \(h3.map { Int($0.rounded()) })°）")
            check(still, "花火：自分と同じ速さで止まっている間は、歩く速さで歩いた時と同じ速さで進む（1 秒に \(String(format: "%.3f・%.3f", stillV.x, stillV.y)) rad）")
            do {                                                         // 花火に乗る：後ろの花火。目がとばない・まっすぐ直角・彗星と会ったら戻る
                var a = 0.0, ck = 5000.0, v = 0.0
                HLClock.override = ck
                HyperLabState.walkSource = { .init(trail: [], pos: SIMD4(sin(a), 0, 0, cos(a)), space: true, fwd: SIMD4(cos(a), 0, 0, -sin(a)), vR: SIMD4(0, 0, 1, 0), vU: SIMD4(0, 1, 0, 0), vL: SIMD4(cos(a), 0, 0, -sin(a))) }
                /// 走る速さ sp（1 コマの角度）で n コマ：目のとび・直角のずれ・彗星との角度の最大・戻った時の花火の角度
                func ride(_ sp: Double, back: Bool, half: Bool, k: Int, n: Int) -> (jump: Double, orth: Double, far: Double, end: Double, note: String, on: Int) {
                    let s = HyperLabState(); s.noSave = true; s.noSink = true; s.firePeriod = 24; s.fireHalf = half; s.fireRideBack = back
                    a = 0.3; v = sp; s.fireOn = true; s.fireSync = sp > 0; s.fireStart(); s.fireRide = k
                    var last: simd_double4x4? = nil, jump = 0.0, orth = 0.0, far = 0.0, end = -1.0, note = ""
                    for _ in 0..<n {
                        let t0 = s.fireNow.t; ck += 0.05; HLClock.override = ck; a += v; s.tickFire(); s.tickRide()
                        let w = HyperLabState.walkSource!(), me = simd_double4x4(columns: (w.pos, w.vL, w.vU, w.vR)), m = s.rideEye(w) ?? me
                        if let l = last { for c in 0..<4 { jump = max(jump, simd_distance(l[c], m[c])) } }; last = m
                        for i in 0..<4 { for j in 0..<4 { orth = max(orth, abs(simd_dot(m[i], m[j]) - (i == j ? 1 : 0))) } }
                        far = max(far, acos(max(-1, min(1, simd_dot(m[0], w.pos)))))
                        if end < 0 && s.fireRide < 0 { end = t0 * 180 / Double.pi; note = s.rideNote }
                    }
                    return (jump, orth, far * 180 / Double.pi, end, note, s.fireRide)
                }
                let r1 = ride(0.015, back: true, half: false, k: 1, n: 300), r2 = ride(0, back: true, half: false, k: 1, n: 560), r3 = ride(0, back: false, half: false, k: 1, n: 700)
                let r4 = ride(0.015, back: false, half: true, k: 1, n: 500), r5 = ride(0, back: true, half: true, k: 2, n: 300)
                let all = [r1, r2, r3, r4, r5], smooth = all.allSatisfy { $0.jump < 0.35 && $0.orth < 1e-6 }
                check(smooth, "花火に乗る：目がとばない・向きはいつも直角（1 コマ 0.05 秒の動き \(all.map { String(format: "%.2f", $0.jump) }.joined(separator: "・"))、直角のずれ \(String(format: "%.0e", all.map { $0.orth }.max()!))）")
                check(abs(r1.end - 180) < 5 && r1.far > 178 && r1.note.contains("合流") && r1.on == -1, String(format: "花火に乗る：同じ速さで走ると、後ろの花火は 90° で反対側（いちばん遠い時 %.0f°）、%.0f° で彗星と会って戻る", r1.far, r1.end))
                check(r2.end > 355 && r2.far > 178 && r2.note.contains("合流") && r5.end > 175 && r5.note.contains("終わって"), String(format: "花火に乗る：止まっていれば %.0f° で会って戻る・180° で終わる時は %.0f° で戻る", r2.end, r5.end))
                // 彗星を見るカメラ：オートカメラが大きく回り込んでいても、彗星がいつも画面の中（まん中からの角度）。k 番の花火、sp ＝ 1 コマに歩く角度
                func watch(_ k: Int, _ sp: Double, _ n: Int) -> (off: Double, at: Double, jump: Double, lost: Double) {
                    let s = HyperLabState(); s.noSave = true; s.noSink = true; s.firePeriod = 24; s.fireRideBack = false; s.diveOn = true; s.diveT = 1; s.diveManual = true; s.thirdK = 1
                    guard let rr = HyperLabRenderer(side: .right, state: s, view: nil) else { return (999, 0, 999, 999) }
                    var out = 0.0, lost = 0.0                                                       // 画面から外れていた、いちばん長い時間（秒。すれちがいの瞬間も入れる）
                    s.autoYaw = 2.4; s.autoPitch = 0.6; s.showDist = 2.2; s.showRoll = 0.5; s.showFrame = SIMD2(0.25, 0.2)
                    a = 0.3; v = sp; s.fireOn = true; s.fireSync = sp > 0; s.fireStart(); s.fireRide = k
                    var off = 0.0, at = 0.0, jump = 0.0, last: simd_double4x4? = nil
                    rr.walkOverride = { HyperLabState.walkSource!() }
                    for i in 0..<n {
                        ck += 1.0 / 60; HLClock.override = ck; rr.clockOverride = ck; a += v; s.tickFire(); s.tickRide(); rr.diveSetup()
                        let w = HyperLabState.walkSource!(), (eye, _, _, b) = rr.camBasis(), c = rr.wPlace(w.pos).0 - eye
                        if let m = s.rideEye(w) { if let l = last { for c in 0..<4 { jump = max(jump, simd_distance(l[c], m[c])) } }; last = m }
                        let sep = acos(max(-1, min(1, simd_dot(s.rideTo!.pos, w.pos))))
                        let o = acos(max(-1, min(1, simd_dot(simd_normalize(c), -b)))) * 180 / Double.pi
                        if i > 100 { out = o > 26 ? out + 1.0 / 60 : 0; lost = max(lost, out) }
                        guard i > 100, sep > 0.35 else { continue }                       // 乗り移る間と、すれちがう瞬間（目の前）は別
                        if o > off { off = o; at = s.fireNow.t * 180 / Double.pi }
                    }
                    return (off, at, jump, lost)
                }
                let ws = [watch(1, 0.005, 700), watch(4, 0.005, 700), watch(2, 0.005, 700), watch(1, 0, 1500), watch(4, 0, 1500), watch(1, 0.02, 400)]
                check(ws.dropLast().allSatisfy { $0.off < 26 } && ws.allSatisfy { $0.jump < 0.4 && $0.lost < 0.8 }, "花火から彗星を見る：いつも画面の中・正面からすれちがっても 0.8 秒以内に見つけ直す（まん中からのずれ 後ろ・上・右・止まって後ろ・止まって上・速く走って後ろ ＝ \(ws.map { String(format: "%.0f°（t %.0f°、動き %.2f、外れ %.2f 秒）", $0.off, $0.at, $0.jump, $0.lost) }.joined(separator: "・"))）")
                // 花火の大きさ：彗星は止まって、前へ飛ぶ花火を三人称で見る。球殻と同じ遠近（小さな球を写した時の半径 ÷ カメラからの距離）と比べる
                do {
                    let s = HyperLabState(); s.noSave = true; s.noSink = true; s.diveOn = true; s.diveT = 1; s.diveManual = true; s.thirdK = 1; a = 0; v = 0
                    if let rr = HyperLabRenderer(side: .right, state: s, view: nil) {
                        rr.walkOverride = { HyperLabState.walkSource!() }; ck += 1; HLClock.override = ck; rr.clockOverride = ck; rr.diveSetup()
                        let w = HyperLabState.walkSource!(), eye = rr.camBasis().0
                        func see(_ deg: Double, _ cap: Double) -> (Double, Double) {
                            let t = deg * Double.pi / 180, p: SIMD4<Double> = w.pos * cos(t) + w.fwd * sin(t), c = rr.wPlace(p).0, h = 1e-4
                            let q: SIMD4<Double> = p * cos(h) + w.vU * sin(h)
                            return (rr.seeK(p, c, eye, cap: cap), simd_distance(rr.wPlace(q).0, c) / h / simd_distance(eye, c))
                        }
                        let ds: [Double] = [0, 10, 30, 90, 150, 180], raw = ds.map { see($0, 1e9) }, cut = ds.map { see($0, 5).0 }
                        let k0 = raw[3].0 / raw[3].1, same = raw.allSatisfy { abs($0.0 / $0.1 / k0 - 1) < 0.01 }
                        let capOn = rr.fireCap; s.fireReal = false; let capOff = rr.fireCap; s.fireReal = true
                        let lt = [0.0, 0.3, 90, 179.9].map { (d: Double) -> (Float, Float) in let q = HyperLabRenderer.fireLook(d * Double.pi / 180, true, 0); return (q.1, q.2) }
                        // 見やすく：前の版（658）の数字と同じ
                        let e0 = HyperLabRenderer.fireLook(0, false, 1), e1 = HyperLabRenderer.fireLook(0, false, 0), e2 = HyperLabRenderer.fireLook(Double.pi / 2, false, 0), e3 = HyperLabRenderer.fireLook(Double.pi, false, 1)
                        let easy: Bool = e0.0 == 1 && abs(e0.1 - 0.3) < 1e-6 && abs(e0.2 - 0.755) < 1e-6 && abs(e1.0 - 0.45) < 1e-9 && e1.1 == 1 && e1.2 == 1 && e2.0 == 1 && e3.0 == 1 && abs(e3.1 - 0.5) < 1e-6 && e3.2 == 1
                        check(easy, "花火の玉の「見やすく」：前の版と同じ（打ち上げで、ダイブは頭の光 0.3・尾 0.755、地図は大きさ 0.45 倍）")
                        check(capOn > 1e8 && capOff == 5 && s.fireSync && raw[0].0 > 30 && raw[0].0 > raw[1].0 && lt[2].0 == 1 && lt[0].0 < 0.5 && lt[0].0 == lt[0].1 && lt[3].1 == 1, "花火の玉：はじめは「正確」（上限なし。0° は 90° の \(String(format: "%.0f", raw[0].0)) 倍）と「自分と同じ速さ」。集まる所は大きさでなく光だけ弱く（0°・90°・180° の頭 \(lt[0].0)・\(lt[2].0)・\(lt[3].0)）")
                        check(same && cut[0] > cut[1] && cut[1] > cut[5] && cut[5] > cut[4] && cut[4] > cut[3] && cut[0] > 1.8 * cut[5], "花火の大きさ：球殻と同じ遠近。打ち出しがいちばん大きく、90° がいちばん小さい（0・10・30・90・150・180° で、本当 \(raw.map { String(format: "%.1f", $0.0) }.joined(separator: "・"))、画面 \(cut.map { String(format: "%.1f", $0) }.joined(separator: "・"))）")
                    }
                }
                check(r3.on == 1 && r4.on == 1, "花火に乗る：「会ったら彗星に戻る」を切ると乗り続ける")
                /// はじめの設定のまま、途中で k0 → k1 に乗りかえて 3 周：彗星に戻らず、いつも選んだ花火の所にいる（ずれは乗り移りの 1.4 秒のあと）
                func stay(_ k0: Int, _ k1: Int, _ sp: Double, _ sync: Bool, _ auto: Int) -> (on: Int, laps: Int, off: Double) {
                    let s = HyperLabState(); s.noSave = true; s.noSink = true; s.firePeriod = 24; s.fireAuto = auto
                    a = -0.8; v = sp; s.fireOn = true; s.fireSync = sync; s.fireStart(); s.fireRide = k0
                    var gen = s.fireGen, laps = 0, calm = 0, off = 0.0
                    for i in 0..<1500 {
                        ck += 0.05; HLClock.override = ck; a += v; s.tickFire(); s.tickRide()
                        if i == 200 { s.fireRide = k1; calm = 0 }
                        if s.fireGen != gen { gen = s.fireGen; laps += 1; calm = 0 }
                        calm += 1
                        let w = HyperLabState.walkSource!(), q = (s.rideEye(w) ?? simd_double4x4(columns: (w.pos, w.vL, w.vU, w.vR))).columns.0
                        if i > 200 && calm > 32 { off = max(off, simd_distance(q, s.rideSeat(k1).pos)) }
                    }
                    return (s.fireRide, laps, off)
                }
                let st5 = [stay(1, 4, 0, true, 0), stay(1, 2, 0, false, 0), stay(4, 1, 0.015, true, 0), stay(0, 5, 0.02, false, 1), stay(-1, 1, 0.015, true, 1)], want = [4, 2, 1, 5, 1]
                check(zip(st5, want).allSatisfy { $0.0.on == $0.1 && $0.0.laps >= 2 && $0.0.off < 0.05 }, "花火に乗る：乗りかえても、一周しても、選んだ花火に乗り続ける（打ち直し \(st5.map { String($0.laps) }.joined(separator: "・")) 回、席のずれ \(st5.map { String(format: "%.3f", $0.off) }.joined(separator: "・"))）")
            }
            HLClock.override = keepC; HyperLabState.pauseNow = keepP; HyperLabState.walkSource = keepW
            let ok2 = abs(b0 - 45) < 0.1 && abs(b1 - b0 - 0.4 * 180 / Double.pi) < 0.1 && abs(b2 - b1) < 1e-9 && abs(b3 - 45) < 0.1 && jump < 1e-6 && jump2 < 1e-6
            check(ok2, String(format: "花火の t は打ち上げからの経過時間：自分と同じ速さでも、止まっている間は進む・走っている間は歩いた角度・一時停止で止まる・切りかえでとばない（%.1f・%.1f・%.1f・%.1f°）", b0, b1, b2, b3))
            let ok = zip([a0, a1, a2, a3, a4, a5], [60.0, 60, 60, 90, 45, 45]).allSatisfy { abs($0 - $1) < 1e-6 }
            check(ok && tag1 && tag4, String(format: "花火と一時停止：止めた角度のまま・続きからとばない・止めたまま打ち上げると飛ぶ・札も出る（%.0f・%.0f・%.0f・%.0f・%.0f・%.0f°）", a0, a1, a2, a3, a4, a5))
        }
        do {                                                             // 1 つの窓の「超球｜さんぽ」：さんぽにすると右のパネルはさんぽのタブ、キーは歩く操作へ。戻すと前のタブ・前の止め方
            let keepView = HyperLabState.walkModeView, keepShut = HyperLabState.walkShut
            let st = HyperLabState(); st.sideTab = 3; st.shutWalk = true
            HyperLabState.walkModeView = nil; st.setWalkMode(true); let noView = !st.walkMode && !HyperLabState.walkModeNow
            HyperLabState.walkModeView = { AnyView(EmptyView()) }
            st.setWalkMode(true); let on = st.walkMode && HyperLabState.walkModeNow && st.sideTab == 8
            HyperLabState.hyperIdle = true; HyperLabState.walkShut = false
            st.setWalkMode(false); let off = !st.walkMode && !HyperLabState.walkModeNow && st.sideTab == 3 && HyperLabState.walkShut && !HyperLabState.hyperIdle
            st.sideTab = 1; st.setWalkMode(true); st.sideTab = 5; st.setWalkMode(false); let kept = st.sideTab == 5   // さんぽの間に選んだタブはそのまま
            HyperLabState.walkModeView = keepView; HyperLabState.walkShut = keepShut; HyperLabState.walkModeNow = false; HyperLabState.hyperIdle = false
            check(noView && on && off && kept, "1 つの窓の超球｜さんぽ：さんぽにすると右のパネルはさんぽのタブ・戻すと前のタブと「さんぽの窓は止める」に戻る（さんぽの間に選んだタブはそのまま）・さんぽの画面がない時（iPad）は切りかえない")
        }
        do {                                                             // くさびの芯の面：ふだん（W-Y）は前と同じ殻の経度、6 つとも角度の向き spineDir と角度 spineAngle が往復し、芯の 2 本には角度がない
            let st = HyperLabState(); var same = true, round = true, spine = true
            for i in 0..<40 {
                let v = SIMD4<Double>(sin(Double(i) * 1.7), cos(Double(i) * 0.9), sin(Double(i) * 2.3 + 1), cos(Double(i) * 1.1 + 0.4))
                st.cutSpine = 1; if let a = st.spineAngle(v) { same = same && abs(remainder(a - atan2(v.z, -v.x), 2 * .pi)) < 1e-9 }
                for k in 0..<6 {
                    st.cutSpine = k; let ph = Double(i) * 0.37 - 3
                    round = round && abs(remainder((st.spineAngle(st.spineDir(ph)) ?? 99) - ph, 2 * .pi)) < 1e-9
                    let (p, q) = HyperLabState.spinePQ(k), axes = (0..<4).filter { $0 != p && $0 != q }
                    spine = spine && axes.count == 2 && axes.allSatisfy { a in var e = SIMD4<Double>(); e[a] = 1; return st.spineAngle(e) == nil }
                    spine = spine && HyperLabState.spineNames[k].filter({ $0 != "-" }).map { "XYZW".firstIndex(of: $0)!.utf16Offset(in: "XYZW") }.sorted() == axes   // 名前の 2 本が芯
                }
            }
            check(same && round && spine, "くさびの芯の面：芯 W-Y は前と同じ殻の経度（atan2(z, −x)）・6 つとも角度の向きと角度が往復・名前の 2 本（芯）の上は角度なし")
        }
        do {   // くさびの切り口のドーム：どの点も超球面の上・切り口の面の中（法線 dp に直交、d の側）・w の高さは θ だけで決まる・t ＝ ±1 はふち（d に直交）
            let st = HyperLabState(); var ok = true, whole = true
            func test(_ d: SIMD4<Double>, _ dp: SIMD4<Double>) {
                let dm = HyperLabRenderer.wedgeDome(d: d, dp: dp)
                ok = ok && abs(simd_length(dm.a) - 1) < 1e-9 && abs(simd_length(dm.b1) - 1) < 1e-9 && abs(simd_length(dm.b2) - 1) < 1e-9
                ok = ok && abs(simd_dot(dm.a, dm.b1)) < 1e-9 && abs(simd_dot(dm.a, dm.b2)) < 1e-9 && abs(simd_dot(dm.b1, dm.b2)) < 1e-9
                let rg = HyperLabRenderer.wedgeRange(dm)                   // ドームがある θ の範囲（その外の行は 切り口の外）
                ok = ok && rg.hi - rg.lo > 1e-6
                for j in 0..<24 {
                    let th: Double = rg.lo + (rg.hi - rg.lo) * (Double(j) + 0.5) / 24, t: Double = Double((j * 7) % 24) / 23 * 2 - 1
                    let x = HyperLabRenderer.wedgePoint(dm, th, t), L: Double = HyperLabRenderer.wedgeL(dm, th)
                    ok = ok && abs(simd_length(x) - 1) < 1e-9 && simd_dot(x, d) > -1e-9 && abs(simd_dot(x, dp)) < 1e-9 && abs(x.w - cos(th) * dm.wk) < 1e-9
                    if L > 1e-6 && L < .pi - 1e-6 { ok = ok && abs(simd_dot(HyperLabRenderer.wedgePoint(dm, th, 1), d)) < 1e-9 && abs(simd_dot(HyperLabRenderer.wedgePoint(dm, th, -1), d)) < 1e-9 }
                }
            }
            for k in 0..<6 {
                st.cutSpine = k
                let (p, q) = HyperLabState.spinePQ(k)
                for i in 0..<12 {
                    let ph: Double = Double(i) * 0.61 - 2
                    var dp = SIMD4<Double>(); dp[p] = sin(ph); dp[q] = cos(ph)        // 角度の面の中で d に垂直な向き
                    test(st.spineDir(ph), dp)
                }
                whole = whole && simd_length(st.spineDir(0.3 + .pi / 2) + st.spineDir(0.3 - .pi / 2)) < 1e-9   // 開き 180°：2 枚は反対向き（合わせて 1 つの球面）
            }
            for i in 0..<30 {                                              // 3D のくさび：回した後の絵の軸のまわり（d・dp は どんな向きにもなる）
                let f = Double(i)
                var d = simd_normalize(SIMD4<Double>(sin(f * 1.7), cos(f * 0.9), sin(f * 2.3 + 1), cos(f * 1.1 + 0.4)))
                var dp = SIMD4<Double>(cos(f * 0.7 + 2), sin(f * 1.3), cos(f * 2.1), sin(f * 0.5 + 1)); dp = simd_normalize(dp - d * simd_dot(dp, d))
                if i == 0 { d = SIMD4<Double>(1, 0, 0, 0); dp = SIMD4<Double>(0, 0, 0, 1) }      // 切り口がまるごと w ＝ 0
                test(d, dp)
            }
            check(ok && whole, "くさびの切り口のドーム：6 つの芯と 3D のくさびの向きで、点は超球面の上・切り口の面の中・w の高さは θ だけで決まる・ふちは芯の面の上。開き 180° で 2 枚は反対向き（1 つの球面）")
        }
        do {   // くさびの切り口の線：円を d の側だけに切り分ける（どの点も d の側・超球面の上・切れ目は境目の上。全部 d の側ならそのまま 1 本、全部 反対なら 0 本）
            let R = HyperLabRenderer.R; var ok = true
            for i in 0..<10 {
                let a: Double = Double(i) * 0.63 + 0.2
                let ring: [SIMD4<Double>] = (0...120).map { (j: Int) -> SIMD4<Double> in
                    let f: Double = Double(j) / 120 * 2 * .pi; return SIMD4<Double>(cos(f) * cos(a), sin(f), cos(f) * sin(a), 0) * R }
                let d = SIMD4<Double>(1, 0, 0, 0), pieces = HyperLabRenderer.wedgeClip(ring, d: d, rr: R)
                ok = ok && !pieces.isEmpty && pieces.count <= 2
                var len: Double = 0
                for pc in pieces {
                    for p in pc { ok = ok && simd_dot(p, d) > -1e-9 && abs(simd_length(p) - R) < 1e-9 }
                    for k in 1..<pc.count { len += simd_length(pc[k] - pc[k - 1]) }
                }
                if abs(cos(a)) > 0.05 { ok = ok && abs(len - .pi * R) < 0.01 * R }      // 大円の ちょうど半分が残る
                ok = ok && HyperLabRenderer.wedgeClip(ring, d: SIMD4<Double>(0, 0, 0, 1), rr: R).count == 1 && HyperLabRenderer.wedgeClip(ring.map { $0 - SIMD4<Double>(0, 0, 0, 0.1) }, d: SIMD4<Double>(0, 0, 0, 1), rr: R).isEmpty
            }
            check(ok, "くさびの切り口の線：円を切り口の側だけに切り分ける（残りは半円・点は切り口の側・全部が内なら 1 本、全部が外なら 0 本）")
        }
        do {                                                             // 3D球アナロジー：切ると z を消した形（wHide）、初期位置もその形。右の z の札は反対へ入れかえて、もう一度で戻す
            let st = HyperLabState(); st.lzw = 0
            st.setAnalogy(false); let off = st.wHide && !st.analogyOn
            st.reset(); let resetOff = st.wHide && st.wHideK() == 1
            st.pressRightAxis(2); let zShow = st.wHide && st.swapAxis == 2          // z の札は 全体の Z-W だけ：表示の形（wHide）はトグルのまま
            st.pressRightAxis(2, back: true); let zBack = st.wHide && st.swapAxis == 2
            st.pressRightAxis(2); st.pressRightAxis(0); let xFromZ = st.wHide && st.swapAxis == 0
            st.setAnalogy(true); st.reset(); let on = !st.wHide && st.analogyOn && st.wHideK() == 0
            check(off && resetOff && zShow && zBack && xFromZ && on, "3D球アナロジー：切ると z を消した形・初期位置もその形・z の札で一時的にアナロジーへ、もう一度で戻す・入れると元の形")
        }
        do {                                                             // そろう速さ：画面の速さを割り切れる速さだけへ下げる
            let ev144 = HyperLabRenderer.evenDown(hz: 144, cur: 72) == 48 && HyperLabRenderer.evenDown(hz: 144, cur: 48) == 36 && HyperLabRenderer.evenDown(hz: 144, cur: 36) == nil
            let ev60 = HyperLabRenderer.evenDown(hz: 60, cur: 60) == 30 && HyperLabRenderer.evenDown(hz: 60, cur: 30) == nil
            let ev120 = HyperLabRenderer.evenDown(hz: 120, cur: 60) == 40 && HyperLabRenderer.evenDown(hz: 120, cur: 40) == 30 && HyperLabRenderer.evenDown(hz: 120, cur: 30) == nil
            let ev95 = HyperLabRenderer.evenDown(hz: 95, cur: 95) == 47 && HyperLabRenderer.evenDown(hz: 95, cur: 47) == 31 && HyperLabRenderer.evenDown(hz: 95, cur: 31) == nil
            let vr60 = HyperLabRenderer.aimFPS(hz: 144, vrr: true, lo: 48, want: 60) == 60 && HyperLabRenderer.aimFPS(hz: 144, vrr: false, lo: 144, want: 60) == 72
            let vrQ = HyperLabRenderer.aimFPS(hz: 144, vrr: true, lo: 48, want: 45) == 48 && HyperLabRenderer.aimFPS(hz: 144, vrr: true, lo: 48, want: 20) == 20
            let fx = HyperLabRenderer.aimFPS(hz: 60, vrr: false, lo: 60, want: 60) == 60 && HyperLabRenderer.aimFPS(hz: 95, vrr: false, lo: 95, want: 45) == 47
            let lk = HyperLabRenderer.aimFPS(hz: 144, vrr: true, lo: 48, want: 30) == 30 && HyperLabRenderer.aimFPS(hz: 60, vrr: false, lo: 60, want: 30) == 30 && HyperLabRenderer.aimFPS(hz: 95, vrr: false, lo: 95, want: 30) == 31
            check(lk, "30 でそろえる：可変の画面は 30、固定の 60Hz は 30、95Hz は 31")
            let msSt = HyperLabState(); msSt.noSave = true
            let msA = HyperLabRenderer.mapMS(msSt); msSt.m1Mode = true; let msB = HyperLabRenderer.mapMS(msSt)
            let msR = HyperLabRenderer(side: .right, state: msSt, view: nil, ms: 4)
            check(msA == 4 && msB == HyperLabRenderer.msN && msR?.msHere == 4 && (msR?.bench(320, 200, frames: 2).gpu ?? -1) >= 0, "地図のマルチサンプル：M1 モードでない時 4（前の見え方）、M1 モードの時 \(HyperLabRenderer.msN)。4 で作った描き手も描ける")
            check(vr60 && vrQ && fx, "可変の画面：ねらいは 60（静かは下限の 48）、固定の画面は割り切れる速さ（144Hz で 72、95Hz で 47）")
            check(ev144 && ev60 && ev120 && ev95, "そろう速さ：144Hz は 72 → 48 → 36、60Hz は 60 → 30、120Hz は 60 → 40 → 30、95Hz は 95 → 47 → 31 まで（30 前後でそろえる）")
        }
        do {                                                             // 音を別々に：チリンの節を写した時刻が全体の音の時刻とそろい、チリンだけが写る（空間オーディオ・消音で鳴らす）
            let sndSt = HyperSound(); sndSt.spatial = true; sndSt.muted = true; sndSt.start()
            if sndSt.running {
                let lkSt = NSLock(); var totSt: [(Int64, Int)] = [], chiSt: [(Int64, Int)] = [], pkSt: Float = 0
                sndSt.tap { b, t in lkSt.lock(); totSt.append((t.sampleTime, Int(b.frameLength))); lkSt.unlock() }
                sndSt.tapChime { b, t in
                    var p: Float = 0
                    if let d = b.floatChannelData { for i in 0..<Int(b.frameLength) { p = max(p, abs(d[0][i])) } }
                    lkSt.lock(); chiSt.append((t.sampleTime, Int(b.frameLength))); pkSt = max(pkSt, p); lkSt.unlock()
                }
                sndSt.update(speed: 0, zoom: 1, volume: 1)
                RunLoop.main.run(until: Date().addingTimeInterval(0.4)); sndSt.chime(pole: 2)
                RunLoop.main.run(until: Date().addingTimeInterval(1.2))
                sndSt.untap(); sndSt.stop()
                lkSt.lock(); let tt = totSt, cc = chiSt, pk = pkSt; lkSt.unlock()
                let lo = cc.map { $0.0 }.min() ?? 0, hi = cc.map { $0.0 + Int64($0.1) }.max() ?? 0
                let inside = tt.filter { $0.0 >= lo && $0.0 + Int64($0.1) <= hi }.count
                print("音を別々に：全体 \(tt.count) 個（\(tt.first?.0 ?? -1)〜）・チリン \(cc.count) 個（\(lo)〜\(hi)）・時刻が重なる \(inside) 個・チリンの山 \(pk)")
                check(tt.count > 5 && cc.count > 5 && inside >= tt.count * 7 / 10 && pk > 0.01, "音を別々に：チリンの節の時刻が全体の音とそろう（空間オーディオ）・チリンだけが写る")
            } else { print("音を別々に：音の出口がないので飛ばす") }
        }
        do {                                                             // たぬおエンジン：網目の点の答えを取っておく描き方（ふだん）と、前の描き方（点ごとに線ごと計算）の絵が同じ
            func wcShot(_ off: Bool, dive: Bool, ov: Bool) -> [UInt8] {
                HyperLabRenderer.wireCacheOff = off
                let st = HyperLabState()
                guard let r = HyperLabRenderer(side: .right, state: st, view: nil) else { return [] }
                if dive || ov {
                    let p = simd_normalize(SIMD4<Double>(0.05, 1, 0.04, 0.06)), f = simd_normalize(SIMD4<Double>(0, -0.06, 0, 1))
                    r.walkOverride = { .init(trail: [], pos: p, fwd: f, vR: SIMD4(1, 0, 0, 0), vU: SIMD4(0, 0, 1, 0), vL: f) }
                    st.diveT = 1; st.diveOn = true; st.diveManual = true
                    if ov { r.overview = true; r.domOverride = 1 }
                }
                r.clockOverride = 100; st.bump()
                guard let img = r.image(640, 400) else { return [] }
                var b = [UInt8](repeating: 0, count: 640 * 400 * 4)
                let ctx = CGContext(data: &b, width: 640, height: 400, bitsPerComponent: 8, bytesPerRow: 640 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
                ctx?.draw(img, in: CGRect(x: 0, y: 0, width: 640, height: 400)); return b
            }
            var wcOK = true, wcMsg = ""
            for (nm, dv, ov) in [("右の超球", false, false), ("ダイブ", true, false), ("自分地図", false, true)] {
                let a = wcShot(true, dive: dv, ov: ov), b = wcShot(false, dive: dv, ov: ov)
                HyperLabRenderer.wireCacheOff = false
                guard a.count == b.count, !a.isEmpty else { wcOK = false; continue }
                var sum = 0.0, mx = 0, big = 0, lit = 0
                for i in 0..<a.count where i % 4 != 3 { let d = abs(Int(a[i]) - Int(b[i])); sum += Double(d); mx = max(mx, d); if d > 3 { big += 1 }; if a[i] > 30 { lit += 1 } }
                let mean = sum / Double(a.count * 3 / 4)
                wcMsg += String(format: "%@ 平均 %.4f・最大 %d・4 以上ちがう %d 画素ぶん（明るい所 %d）　", nm, mean, mx, big, lit)
                if mean > 0.05 || big > a.count / 2000 || lit < 1000 { wcOK = false }
            }
            print("網目の点の答えを取っておく：" + wcMsg)
            check(wcOK, "たぬおエンジン：網目の点の答えを取っておく描き方は、前の描き方と同じ絵（右の超球・ダイブ・自分地図）")
        }
        do {                                                             // 音の速さ：コマごとの進みがガタガタ（0・2 倍がまざる）でも、窓で計るとなめらか
            HyperLabRenderer.sndWin = []
            var vs: [Double] = []
            for i in 0..<60 { let d = [0.0, 0.02, 0.01, 0.01][i % 4]; vs.append(HyperLabRenderer.windowSpeed(d, 0.05)) }
            let tail = Array(vs.suffix(40)), mean = tail.reduce(0, +) / Double(tail.count)
            let dev = tail.map { abs($0 - mean) }.max() ?? 1
            HyperLabRenderer.sndWin = []
            var v60 = 0.0; for _ in 0..<30 { v60 = HyperLabRenderer.windowSpeed(0.005, 1.0 / 60) }
            HyperLabRenderer.sndWin = []
            print(String(format: "音の速さ：20 fps のガタガタな進み 平均 %.3f・ゆれ最大 %.3f／60 fps のなめらかな進み %.3f", mean, dev, v60))
            check(abs(mean - 0.2) < 0.01 && dev < 0.04 && abs(v60 - 0.3) < 1e-6, "音の速さ：コマごとの進みがガタガタ（ゆれ 100%）でも、窓で計るとなめらか（20 fps でゆれ 20% 以下・60 fps はそのまま）")
        }
        do {                                                             // たぬおエンジン：断面カットで手前を切った時（殻を半分ずつ 2 回描く）、捨てる側の線を先に捨てても同じ絵
            func hcShot(_ off: Bool) -> [UInt8] {
                HyperLabRenderer.wireHalfOff = off
                let st = HyperLabState(); st.cutOn = true; st.cutKind = 0; st.cutRef = 0; st.cutAngDeg = 0
                guard let r = HyperLabRenderer(side: .right, state: st, view: nil) else { return [] }
                r.clockOverride = 100; st.bump()
                guard let img = r.image(640, 400) else { return [] }
                var b = [UInt8](repeating: 0, count: 640 * 400 * 4)
                let ctx = CGContext(data: &b, width: 640, height: 400, bitsPerComponent: 8, bytesPerRow: 640 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
                ctx?.draw(img, in: CGRect(x: 0, y: 0, width: 640, height: 400)); return b
            }
            let a = hcShot(true), b = hcShot(false), a2 = hcShot(true); HyperLabRenderer.wireHalfOff = false
            var s2 = 0.0, b2 = 0
            if a.count == a2.count { for i in 0..<a.count where i % 4 != 3 { let d = abs(Int(a[i]) - Int(a2[i])); s2 += Double(d); if d > 3 { b2 += 1 } } }
            print(String(format: "断面の半分の線：直しなし同士 平均 %.4f・4 以上ちがう %d 画素ぶん", s2 / Double(max(1, a.count * 3 / 4)), b2))
            var sum = 0.0, mx = 0, big = 0, lit = 0
            if a.count == b.count { for i in 0..<a.count where i % 4 != 3 { let d = abs(Int(a[i]) - Int(b[i])); sum += Double(d); mx = max(mx, d); if d > 3 { big += 1 }; if a[i] > 30 { lit += 1 } } }
            let mean = sum / Double(max(1, a.count * 3 / 4))
            print(String(format: "断面の半分の線：平均 %.4f・最大 %d・4 以上ちがう %d 画素ぶん（明るい所 %d）", mean, mx, big, lit))
            check(!a.isEmpty && a.count == b.count && mean < 0.05 && big <= a.count / 2000 && lit > 1000, "たぬおエンジン：断面カットで殻を半分ずつ描く時、捨てる側の線を先に捨てても同じ絵")
        }
        do {                                                             // M1 モード：MetalFX の引きのばしがこの Mac で動く（小さい絵 → 2 倍の大きさ。明るさがほぼ同じ）
            var ok = false, msg = "作れない"
            if let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() {
                let sd = MTLFXSpatialScalerDescriptor(); sd.inputWidth = 64; sd.inputHeight = 40; sd.outputWidth = 128; sd.outputHeight = 80
                sd.colorTextureFormat = .bgra8Unorm; sd.outputTextureFormat = .bgra8Unorm; sd.colorProcessingMode = .perceptual
                if let sc = sd.makeSpatialScaler(device: dev) {
                    let di = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 64, height: 40, mipmapped: false); di.usage = sc.colorTextureUsage.union(.shaderRead); di.storageMode = .shared
                    let dO = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 128, height: 80, mipmapped: false); dO.usage = sc.outputTextureUsage.union(.shaderRead); dO.storageMode = .private
                    let dR = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 128, height: 80, mipmapped: false); dR.storageMode = .shared
                    if let ti = dev.makeTexture(descriptor: di), let to = dev.makeTexture(descriptor: dO), let tr = dev.makeTexture(descriptor: dR), let cb = q.makeCommandBuffer() {
                        var px = [UInt8](repeating: 0, count: 64 * 40 * 4)
                        for y in 0..<40 { for x in 0..<64 { let i = (y * 64 + x) * 4; px[i] = UInt8(x * 4); px[i + 1] = UInt8(y * 6); px[i + 2] = (x / 8 + y / 8) % 2 == 0 ? 200 : 40; px[i + 3] = 255 } }
                        ti.replace(region: MTLRegionMake2D(0, 0, 64, 40), mipmapLevel: 0, withBytes: px, bytesPerRow: 64 * 4)
                        sc.colorTexture = ti; sc.outputTexture = to; sc.inputContentWidth = 64; sc.inputContentHeight = 40; sc.encode(commandBuffer: cb)
                        if let b = cb.makeBlitCommandEncoder() { b.copy(from: to, to: tr); b.endEncoding() }
                        cb.commit(); cb.waitUntilCompleted()
                        var ob = [UInt8](repeating: 0, count: 128 * 80 * 4)
                        tr.getBytes(&ob, bytesPerRow: 128 * 4, from: MTLRegionMake2D(0, 0, 128, 80), mipmapLevel: 0)
                        let mi = px.enumerated().filter { $0.offset % 4 != 3 }.reduce(0.0) { $0 + Double($1.element) } / Double(64 * 40 * 3)
                        let mo = ob.enumerated().filter { $0.offset % 4 != 3 }.reduce(0.0) { $0 + Double($1.element) } / Double(128 * 80 * 3)
                        msg = String(format: "明るさ %.1f → %.1f", mi, mo); ok = abs(mi - mo) < 6
                    }
                }
            }
            print("MetalFX：" + msg)
            check(ok, "M1 モード：MetalFX の引きのばしが動く（小さい絵を 2 倍に。明るさはほぼ同じ）")
        }
        do {                                                             // M1 モード：地図の網目の曲がりを半分に。絵はほぼ同じ（ちがいを数で出す）・大きな超球は変わらない
            func m1Shot(_ m1: Bool, ov: Bool, motion: Bool = false) -> ([UInt8], Int) {
                let st = HyperLabState(); st.m1Mode = m1
                guard let r = HyperLabRenderer(side: .right, state: st, view: nil) else { return ([], 0) }
                let p = simd_normalize(SIMD4<Double>(0.05, 1, 0.04, 0.06)), f = simd_normalize(SIMD4<Double>(0, -0.06, 0, 1))
                r.walkOverride = { .init(trail: [], pos: p, fwd: f, vR: SIMD4(1, 0, 0, 0), vU: SIMD4(0, 0, 1, 0), vL: f) }
                st.diveT = 1; st.diveOn = true; st.diveManual = true
                if ov { r.overview = true; r.ovMotion = motion; r.domOverride = 1 }
                r.clockOverride = 100; st.bump()
                guard let img = r.image(640, 400) else { return ([], 0) }
                var b = [UInt8](repeating: 0, count: 640 * 400 * 4)
                let ctx = CGContext(data: &b, width: 640, height: 400, bitsPerComponent: 8, bytesPerRow: 640 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
                ctx?.draw(img, in: CGRect(x: 0, y: 0, width: 640, height: 400))
                if let dir = ProcessInfo.processInfo.environment["S3_SHOT_DIR"], let im = ctx?.makeImage(),
                   let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: dir + "/m1_\(ov ? (motion ? "下の地図" : "自分地図") : "ダイブ")_\(m1 ? (HyperLabRenderer.fuseOff ? "M1線は帯" : "M1") : "ふだん").png") as CFURL, "public.png" as CFString, 1, nil) {
                    CGImageDestinationAddImage(d, im, nil); CGImageDestinationFinalize(d)
                }
                return (b, ((r.rIdxW?.length ?? 0) + (r.rIdx?.length ?? 0)) / 4)
            }
            var m1OK = true, m1Msg = ""
            for (nm, ov, mo) in [("自分地図", true, false), ("下の地図", true, true), ("ダイブ", false, false)] {
                let (a, na) = m1Shot(false, ov: ov, motion: mo), (b, nb) = m1Shot(true, ov: ov, motion: mo)
                guard a.count == b.count, !a.isEmpty else { m1OK = false; continue }
                var sum = 0.0, big = 0, lit = 0
                for i in 0..<a.count where i % 4 != 3 { let d = abs(Int(a[i]) - Int(b[i])); sum += Double(d); if d > 24 { big += 1 }; if b[i] > 30 { lit += 1 } }
                let mean = sum / Double(a.count * 3 / 4)
                HyperLabRenderer.fuseOff = true; let (c, _) = m1Shot(true, ov: ov, motion: mo); HyperLabRenderer.fuseOff = false
                var fs = 0.0, fb = 0
                if c.count == b.count { for i in 0..<b.count where i % 4 != 3 { let d = abs(Int(b[i]) - Int(c[i])); fs += Double(d); if d > 24 { fb += 1 } } }
                let fm = fs / Double(max(1, b.count * 3 / 4))
                m1Msg += String(format: "%@ 平均 %.2f・24 以上ちがう %d 画素ぶん・形の数 %d → %d（線を面の中で：帯とのちがい 平均 %.2f・24 以上 %d）　", nm, mean, big, na, nb, fm, fb)
                if fm > 6 { m1OK = false }                                  // 線を面の中で：殻の裏の線が表の面の下になるぶん、少しすっきり（M1 モードだけ）
                if lit < 1000 { m1OK = false }
                if ov && !(nb * 10 < na * 7 && mean < 10) { m1OK = false }   // 地図：形の数が 7 割より少なく、絵は少しすっきり（M1 モードは線の本数も半分。2026-12-20）
                if !ov && !(nb * 10 < na * 9 && mean < 9) { m1OK = false }  // 大きな超球（ダイブ）：線の曲がりと本数を半分（面はそのまま）
            }
            print("M1 モード：" + m1Msg)
            check(m1OK, "M1 モード：地図の網目の曲がりを半分に・線の本数とダイブの線の曲がりを半分に（形の数が減り、絵は少しすっきり）")
        }
        do {                                                             // M1 のつもり：おもりの GPU の時間が回数に比例して増え、回数の合わせ方が 3 倍に寄っていく
            if let m1d = MTLCreateSystemDefaultDevice(), let m1q = m1d.makeCommandQueue() {
                let m1bb = M1Burn()
                func m1run(_ n: UInt32) -> Double {
                    guard let cb = m1q.makeCommandBuffer(), HyperLabRenderer.m1Dispatch(cb, m1d, m1bb, n) else { return -1 }
                    cb.commit(); cb.waitUntilCompleted(); return (cb.gpuEndTime - cb.gpuStartTime) * 1000
                }
                _ = m1run(1000)
                let m1a = m1run(20_000), m1c = m1run(80_000), m1a2 = m1run(20_000)
                let m1busy = abs(m1a2 - m1a) > 0.1 * max(m1a, 0.01) || m1c < m1a * 3.2 || m1c > m1a * 4.8               // ほかのアプリ（球面さんぽ本体など）が GPU を使っている：時間がゆれるので寄り方は見ない
                m1bb.setRaw(5)
                var m1it: UInt32 = 4000, m1ms = 0.0
                for _ in 0..<12 { m1ms = m1run(m1it); m1bb.adjust(used: m1it, ms: m1ms); m1it = m1bb.plan().0 }
                print(String(format: "M1 のつもり：おもり 2 万回 %.2f ms（もう一度 %.2f）・8 万回 %.2f ms・素 5 ms に合わせた %.1f ms（%d 回）・メモリ %.2f GB%@", m1a, m1a2, m1c, m1ms, Int(m1it), HyperLabRenderer.footprintGB(), m1busy ? "・GPU が混んでいるので寄り方は見ない" : ""))
                check(m1a > 0 && (m1busy || (m1c > m1a * 2.5 && abs(m1ms - 15) < 3)) && HyperLabRenderer.footprintGB() > 0.01, "M1 のつもり：おもりの時間が回数に比例し、素の 3 倍（5 ms → 15 ms）に寄る・メモリが読める")
            }
        }
        do {                                                             // 光のゴーストの大きさ：すぐそばは本当の大きさ、前とうしろの見かけは同じ、うしろはカタ極へ近づくほどふくらむ
            let e = HyperLabRenderer.ghostStar
            let near = HyperLabRenderer.ghostSize(1e-4, e), aF = HyperLabRenderer.ghostSize(1.0, e), aB = HyperLabRenderer.ghostSize(2 * .pi - 1.0, e)
            let backEq = HyperLabRenderer.ghostSize(2 * .pi - .pi / 2, e).size, backNear = HyperLabRenderer.ghostSize(2 * .pi - 0.4, e).size
            check(abs(near.size - tan(e)) < 1e-6 && abs(aF.alpha - aB.alpha) < 1e-12 && aB.size > aF.size && backNear > backEq * 2,
                  "光のゴーストの大きさ：すぐそばは本当の大きさ・前とうしろの見かけの大きさは同じ・うしろのゴーストはカタ極へ近づくほどふくらむ")
        }
        do {                                                             // 光のゴースト：カタ極からの光の輪は、近い道（θ ＝ χ）と遠回り（θ ＝ 2π − χ）の 2 回、自分を通る
            let ghKn = simd_normalize(SIMD3<Double>(0.2, -0.9, 0.3)), ghWn = simd_normalize(SIMD3<Double>(0.7, 0.4, -0.2))
            let ghChi = acos(simd_dot(ghWn, ghKn))
            var ghT = ghKn - ghWn * simd_dot(ghKn, ghWn); ghT = simd_normalize(ghT)
            var ghE1 = simd_cross(ghKn, SIMD3<Double>(1, 0, 0)); ghE1 = simd_normalize(ghE1); let ghE2 = simd_cross(ghKn, ghE1)
            func ghMin(_ th: Double) -> Double { (0..<3600).map { simd_distance(HyperLabRenderer.ghostRingPt(ghKn, ghE1, ghE2, th, Double($0) / 3600 * 2 * .pi), ghWn) }.min()! }
            let ghPath = simd_distance(HyperLabRenderer.ghostPathPt(ghWn, ghT, ghChi), ghKn) + simd_distance(HyperLabRenderer.ghostPathPt(ghWn, ghT, ghChi - 2 * .pi), ghKn)
            let ghD = HyperLabRenderer.ghostDists(ghChi)
            check(ghMin(ghChi) < 2e-3 && ghMin(2 * .pi - ghChi) < 2e-3 && ghMin(ghChi + 0.3) > 0.1 && ghPath < 1e-9 && abs(ghD.front + ghD.back - 2 * .pi) < 1e-12 && ghD.front < ghD.back + 1e-12,
                  "光のゴースト：光の輪は近い道と遠回りの 2 回だけ自分を通り、2 本の光の道はどちらもカタ極へ、ゴーストの道のりは足して 1 周")
        }
        do {                                                             // 自分地図のえぐる球：いちばん奥が自分に接して、中心は目の側
            let me = SIMD3<Double>(0.1, -0.2, 0.3), eye = SIMD3<Double>(0.5, 0.4, 3), r = 0.7
            var ok = false
            if let c = HyperLabRenderer.naviCarveBall(me: me, eye: eye, r: r) { ok = abs(simd_length(c - me) - r) < 1e-12 && simd_dot(c - me, eye - me) > 0 && simd_length(simd_cross(c - me, eye - me)) < 1e-9 }
            check(ok && HyperLabRenderer.naviCarveBall(me: me, eye: me, r: r) == nil, "自分地図のえぐる球：奥の端がちょうど自分に接して、目の側にある")
            // 景色の細かさの自動：遅いと 0.8 倍ずつ 0.5 まで、上限は下げる前の少し下。余裕があると上限まで戻り、上限 1 なら 1 まで
            var sk = (k: 1.0, cap: 1.0); var downs: [Double] = []
            for _ in 0..<5 { sk = HyperLabState.sceneKStep(sk.k, cap: sk.cap, slow: true); downs.append(sk.k) }
            let downOK = abs(downs[0] - 0.8) < 1e-9 && abs(downs[1] - 0.64) < 1e-9 && downs[3] == 0.5 && downs[4] == 0.5 && sk.cap == 0.5
            var su = HyperLabState.sceneKStep(1, cap: 1, slow: true)
            for _ in 0..<6 { su = HyperLabState.sceneKStep(su.k, cap: su.cap, slow: false) }
            var sf = (k: 0.5, cap: 1.0)
            for _ in 0..<9 { sf = HyperLabState.sceneKStep(sf.k, cap: sf.cap, slow: false) }
            check(downOK && abs(su.k - 0.95) < 1e-9 && sf.k == 1, "景色の細かさの自動：遅いと 0.8 倍ずつ 0.5 まで・戻りは下げた時の少し下まで・30 秒後は 1 まで")
            // 地図の 1 コマおき：重くて・おだやかで・1 つおきの番の時だけ飛ばす。見せ場・軽い時・切っている時・0.1 秒あいた時は描く
            let mh = HyperLabState.mapSkipNow
            let skipOK = mh(true, true, true, true, 0.03) && !mh(true, true, true, false, 0.03) && !mh(true, true, false, true, 0.03)
            let drawOK = !mh(true, false, true, true, 0.03) && !mh(false, true, true, true, 0.03) && !mh(true, true, true, true, 0.2)
            let stM = HyperLabState()
            var calm0 = false, busy1 = false, busy2 = false
            if let rm = HyperLabRenderer(side: .right, state: stM, view: nil) {
                rm.overview = true
                calm0 = rm.mapCalm; stM.splitP = 0.5; busy1 = !rm.mapCalm; stM.splitP = 0
                stM.naviDragging = true; busy2 = !rm.mapCalm; stM.naviDragging = false; stM.naviDragT = 0
            }
            check(skipOK && drawOK && calm0 && busy1 && busy2, "地図の 1 コマおき：重くておだやかな時だけ 1 つおきに飛ばす・交差の見せ場と手で回す間は毎コマ")
            let st = HyperLabState(); st.gcAuto = true
            let pl = (a: SIMD4<Double>(1, 0, 0, 0), b: SIMD4<Double>(0, 0, 0, 1))
            st.gcAutoLast = pl; st.gcShow = false
            check(st.gcAutoLast != nil && !st.gcShow, "大円の自動：同じ大円は覚えておく（道をオフにしても出し直さない）")
        }
        do {                                                             // 大円を道に：点がどれも長さ 1 で 大円の面の上、最後は ① に戻る（保存はしない）
            let st = HyperLabState(); st.gcAz = 40; st.gcEl = 25; st.gcOff = 30; st.gcPlane = nil; st.gcStartDeg = 60
            let rt = st.gcRoute(), pl = st.gcAnaPlane()
            var on = rt.pts.count == 5 && rt.flow == true
            for q in rt.pts { let p = SIMD4<Double>(q.p[0], q.p[1], q.p[2], q.p[3]); let pr: SIMD4<Double> = pl.a * simd_dot(p, pl.a) + pl.b * simd_dot(p, pl.b); if abs(simd_length(p) - 1) > 1e-9 || simd_length(p - pr) > 1e-9 { on = false } }
            if let f = rt.pts.first, let l = rt.pts.last, f.p != l.p { on = false }
            check(on, "大円を道に：4 点＋① に戻る 1 点、どれも大円の上（長さ 1）、素通り")
        }
        do {                                                             // 右の札で w と入れかえる：x・y は全体の W-X・W-Y を ＋90°（もう一度で戻す）、z は右だけ
            let st = HyperLabState(); st.lzw = 0; st.wxDeg = 30
            func run(_ s: Double) { let t1 = CACurrentMediaTime() + s; while CACurrentMediaTime() < t1 { st.swapStep(); usleep(5000) }; st.swapStep() }
            st.pressRightAxis(0); run(0.7); let xOn = abs(st.wxDeg - 120) < 1e-6 && st.swapAxis == 0
            st.pressRightAxis(0); run(0.7); let x2 = abs(st.wxDeg + 150) < 1e-6
            st.pressRightAxis(0, back: true); st.pressRightAxis(0, back: true); run(0.7); let xBack = abs(st.wxDeg - 30) < 1e-6 && st.swapAxis == 0 && x2
            let tilt0 = (st.pitch, st.roll)
            let zw0 = st.wzDeg
            st.pressRightAxis(2); run(0.7); let zOn = !st.wHide && abs(st.wzDeg - remainder(zw0 + 90, 360)) < 1e-6 && abs(st.wxDeg - 30) < 1e-6 && st.swapAxis == 2 && abs(st.pitch - tilt0.0) < 1e-9 && abs(st.roll - tilt0.1) < 1e-9   // （x を 30° へ戻し直すので 1e-16 ほどの丸めは許す）z は全体の Z-W を ＋90°（表示の形・ほかの傾きはそのまま）
            st.pressRightAxis(1); run(0.7); let zToY = !st.wHide && abs(st.wzDeg - zw0) < 1e-6 && abs(st.wyDeg - 90) < 1e-6 && st.swapAxis == 1      // 入れかえ中にほかの札：前を戻してから
            st.pressRightAxis(1, back: true); run(0.7); let yBack = abs(st.wyDeg) < 1e-6 && st.swapAxis == 1
            st.lzw = 5; st.pressRightAxis(2); let zNo = !st.wHide && st.swapAxis == 1 && abs(st.wzDeg - zw0) < 1e-6      // z の入れかえのない見せ方では押せない
            check(xOn && xBack && zOn && zToY && yBack && zNo, "右の札で w と入れかえ：x を押すたびに W-X ＋90°（30 → 120 → −150）・⇧ で −90° ずつ元の 30°・z は右だけ（左の傾きはそのまま）・入れかえ中に y を押すと z を戻して W-Y ＋90°・押せない見せ方では z は何もしない")
        }
        do {                                                             // 数字の欄：記号・単位は欄の外、「-0」は「0」
            let a = HLSlider.split("%+.0f°/秒"), b = HLSlider.split("×%.1f"), c = HLSlider.split("%.0f%%"), d = HLSlider.split("%.2f 秒")
            let parts = a == ("", "%+.0f", "°/秒") && b == ("×", "%.1f", "") && c == ("", "%.0f", "%") && d == ("", "%.2f", "秒")
            let nums = HLSlider.number("%+.0f°", -0.0) == "0" && HLSlider.number("%+.0f°", -0.3) == "0" && HLSlider.number("%+.0f°", -12) == "-12" && HLSlider.number("%+.0f°", 12) == "12"
            check(parts && nums, "数字の欄：° や % ・× は欄の外に分け、-0 は 0 と出す")
        }
        do {                                                             // 見せる角度は w が主役：W-X・W-Y・W-Z を ＋90° にすると、アナ（+w）が x・y・z の＋へ
            let st = HyperLabState(), ana = SIMD4<Double>(0, 0, 0, 1)
            func to(_ set: (HyperLabState) -> Void) -> SIMD4<Double> { st.roll = 0; st.pitch = 0; st.zw = 0; st.yaw = 0; set(st); return st.rot4(ana, SIMD4(st.zw, st.yaw, st.pitch, st.roll)) }
            let x = to { $0.wxDeg = 90 }, y = to { $0.wyDeg = 90 }, z = to { $0.wzDeg = 90 }
            let ok = simd_distance(x, [1, 0, 0, 0]) < 1e-9 && simd_distance(y, [0, 1, 0, 0]) < 1e-9 && simd_distance(z, [0, 0, 1, 0]) < 1e-9
            st.wyDeg = 30; let back = abs(st.wyDeg - 30) < 1e-9 && abs(st.pitch + .pi / 6) < 1e-12
            check(ok && back, "見せる角度（W-X・W-Y・W-Z）：＋90° でアナが x・y・z の＋へ倒れる（中の roll・pitch・zw は前のまま）")
        }
        do {                                                             // 下の帯のカメラ：押すとフリー ⇄ オート／定点
            let st = HyperLabState(); st.diveThird = true; st.autoCam = true; st.freeCam = false
            let auto0 = st.camMode == 1
            st.setCamMode(0); let free = st.camMode == 0 && st.freeCam && st.freeArm && st.autoCam
            st.setCamMode(2); let fixed = st.camMode == 2 && !st.freeCam && !st.autoCam
            st.setCamMode(1); let auto1 = st.camMode == 1 && !st.freeCam && st.autoCam
            st.setCamMode(2); st.setCamMode(0); let back = st.freeCam && !st.autoCam && (st.autoCam ? 1 : 2) == 2   // 定点からフリーへ：押し直すと定点に戻る
            check(auto0 && free && fixed && auto1 && back, "下の帯のカメラ（押すとフリー ⇄ オート／定点）：フリー（パネルのフリーカメラと同じ入れ方）・オート・定点（オートもフリーも切る）を切りかえる")
        }
        do {   // 殻の網目の点：設定（@Published）と sin・cos を頂点の輪の外へ出しても、前の式（頂点ごとに sin・cos）と 1 ビットも変わらない（極 y・極 z）。
            //   頂点ごとに設定を読むと 50 万頂点で 0.5 秒かかり、新しい窓の最初の 1 コマ（ダイブの出入り）で固まっていた。作る時間も見る
            let stPt = HyperLabState(); stPt.poleBalls = false
            if let rPt = HyperLabRenderer(side: .right, state: stPt, view: nil) {
                var samePt = true, nPt = 0, msPt = 1e9
                for pz in [false, true] {
                    stPt.gridPoleZ = pz
                    let tb = CACurrentMediaTime(); rPt.buildRight(); msPt = min(msPt, (CACurrentMediaTime() - tb) * 1000)
                    let famsPt = stPt.coordModel == 6 ? [(k: 3, list: rPt.layerList(stPt.layersNow))] : rPt.shellFams(left: false), MP = rPt.rMesh
                    var ref: [SIMD4<Float>] = []
                    for (k, list) in famsPt { for (r, w, _) in list { for i in 0...MP { let th = Double(i) / Double(MP) * .pi; for j in 0...MP {
                        let ph = Double(j) / Double(MP) * 2 * .pi
                        var v = SIMD4<Float>(Float(-r * sin(th) * cos(ph)), Float(r * cos(th)), Float(r * sin(th) * sin(ph)), Float(w))
                        if pz { v = SIMD4<Float>(v.x, -v.z, v.y, v.w) }
                        if k != 3 { let sw = v[k]; v[k] = v[3]; v[3] = sw }
                        ref.append(v)
                    } } } }
                    guard let bufPt = rPt.rBase, bufPt.length == ref.count * MemoryLayout<SIMD4<Float>>.stride else { samePt = false; continue }
                    let pp = bufPt.contents().bindMemory(to: SIMD4<Float>.self, capacity: ref.count)
                    for i in ref.indices where pp[i] != ref[i] { samePt = false; break }
                    nPt += ref.count
                }
                stPt.gridPoleZ = false
                check(samePt && nPt > 10000 && msPt < 150, String(format: "殻の網目の点：前の式と 1 ビットも変わらない（%d 点・極 y と極 z）・形づくり %.0f ms", nPt, msPt))
            }
        }
        do {   // 文字の絵：新しい窓は、ほかの窓が作った札の絵を借りる（同じ絵）
            let stL = HyperLabState()
            if let la = HyperLabRenderer(side: .right, state: stL, view: nil), let lb = HyperLabRenderer(side: .left, state: stL, view: nil) {
                let ta = la.labelTexture("確かめ ⑯", SIMD3<Float>(1, 0.5, 0.2)), tb = lb.labelTexture("確かめ ⑯", SIMD3<Float>(1, 0.5, 0.2))
                check(ta != nil && ta === tb, "文字の絵を全部の窓で使い回す（新しい窓は作り直さない）")
            }
        }
        do {   // 窓を作り直しても（ダイブの出入り）、シェーダーとパイプラインは使い回す（毎回ソースから組み立てて、入れかえの瞬間に 0.3〜0.7 秒止まっていた）
            let stG = HyperLabState()
            let t0 = CACurrentMediaTime()
            let ra = HyperLabRenderer(side: .right, state: stG, view: nil)
            let t1 = CACurrentMediaTime()
            let rb = HyperLabRenderer(side: .left, state: stG, view: nil)
            let t2 = CACurrentMediaTime()
            let same = ra != nil && rb != nil && ra!.opaquePipe === rb!.opaquePipe && ra!.cometPipe === rb!.cometPipe && ra!.ringMesh === rb!.ringMesh
            check(same && (t2 - t1) < 0.08, String(format: "窓を作り直しても シェーダーを使い回す（同じパイプライン・作るのに %.0f ms と %.0f ms）", (t1 - t0) * 1000, (t2 - t1) * 1000))
        }
        do {   // 投影（新）の点の写し方を 1 コマ 1 回の覚えにしても、点ごとに求め直す前の写し方と同じ所（傾き・遠近・ずらし・4D 変身の回転つき）。コマが変わると覚え直す
            let stP = HyperLabState(); stP.hide3 = 2
            if let rp = HyperLabRenderer(side: .left, state: stP, view: nil) {
                var err = 0.0, n = 0
                for (lz, persp) in [(3, false), (3, true), (8, true), (8, false)] {
                    stP.lzw = lz; stP.lPersp = persp; stP.zw = 0.7; stP.yaw = -0.4; stP.pitch = 0.3; stP.roll = 0.2
                    let ca = cos(0.5), sa = sin(0.5)                                  // 4D 変身の回転（X-W 面で 0.5）
                    stP.extraR = simd_double4x4(columns: (SIMD4<Double>(ca, 0, 0, sa), SIMD4<Double>(0, 1, 0, 0), SIMD4<Double>(0, 0, 1, 0), SIMD4<Double>(-sa, 0, 0, ca)))
                    rp.p3Serial &+= 1; rp.p3Live = true
                    for i in 0..<60 {
                        let t = Double(i)
                        let p = simd_normalize(SIMD4<Double>(sin(t * 1.3 + 0.1), cos(t * 0.7 + 0.4), sin(t * 2.1 + 1.0), cos(t * 1.7 + 0.2)))
                        err = max(err, simd_distance(rp.p3Place(p), rp.p3PlaceSlow(p))); n += 1
                    }
                    rp.p3Live = false
                }
                stP.extraR = matrix_identity_double4x4
                check(err < 1e-9, String(format: "投影（新）の点の写し方を 1 コマ 1 回に：前の写し方と同じ所（%d 点・ずれ %.1e）", n, err))
            }
        }
        do {                                                             // 潰した時の遠近（玉ねぎ）：潰すと、捨てた z の向きの深さで殻ごと camW／(camW − 深さ) 倍。潰していない時・アナロジーを捨てるモードでは変わらない
            let st = HyperLabState(); st.lzw = 3; st.hide3 = 2
            if let r = HyperLabRenderer(side: .left, state: st, view: nil) {
                let th = 50.0 * .pi / 180
                let pts: [SIMD4<Double>] = [SIMD4(sin(th), 0, 0, cos(th)), SIMD4(sin(th), 0, 0, -cos(th)), SIMD4(0, sin(th), 0, cos(th)), SIMD4(0, -sin(th), 0, -cos(th))]
                func place(_ on: Bool) -> [SIMD3<Double>] { st.lPersp = on; return pts.map { r.p3Place($0) } }
                func radii(_ on: Bool) -> [Double] { st.lPersp = on; r.buildLeftForBench(); return r.rings.map { Double(simd_length(SIMD3<Float>($0.a.x, $0.a.y, $0.a.z))) } }
                st.zw = 0; let flat0 = zip(place(false), place(true)).map { simd_distance($0, $1) }.max() ?? 9
                st.zw = .pi / 2                                          // ⇧ で潰した所（Z-W ＋90°）
                let off = place(false), on = place(true)
                var err = 0.0, ss: [Double] = []
                for (i, p) in pts.enumerated() {
                    let c = st.rot4(SIMD4<Double>(0, 0, 0, p.w)), hh: SIMD3<Double> = r.f3().2
                    let hid: Double = simd_dot(hh, SIMD3<Double>(c.x, c.y, c.z)), shK: Double = hid * r.hintShift()
                    let sh: SIMD3<Double> = r.hint3Dir() * shK, s: Double = st.camW / max(0.6, st.camW - hid * HyperLabRenderer.R)
                    err = max(err, simd_distance(on[i] - sh, (off[i] - sh) * s)); ss.append(s)
                }
                let r0 = radii(false), r1 = radii(true)
                let ratios = zip(r1, r0).filter { $0.1 > 1e-6 }.map { $0.0 / $0.1 }
                // アナロジーを捨てるモード：捨てた z が右の 4D の目の向き（w′ ＝ −z）なので、左（輪郭）の点が右の超球の写し方とまったく同じ（大きさ R）
                st.lzw = 8; st.yaw = 0.4; st.pitch = -0.3; st.lPersp = true
                st.toggleWHide(); st.wHideT0 -= 1
                var lr = 0.0
                for p in [SIMD4<Double>(0.3, 0.5, 0.2, 0.787), SIMD4<Double>(-0.6, 0.1, 0.5, -0.62), SIMD4<Double>(0.2, -0.7, -0.4, 0.557)].map({ simd_normalize($0) }) {
                    let L = r.p3Place(p) * HyperLabRenderer.R
                    st.zwOut = st.zwRightAdd(); let v = st.rot4(p); st.zwOut = 0
                    let s = st.camW / max(0.6, st.camW - v.w * HyperLabRenderer.R)
                    lr = max(lr, simd_distance(L, SIMD3<Double>(v.x, v.y, v.z) * (s * HyperLabRenderer.R)))
                }
                st.toggleWHide(); st.wHideT0 -= 1; st.yaw = 0; st.pitch = 0; st.lzw = 3
                check(flat0 < 1e-12 && err < 1e-9 && max(ss[0], ss[1]) > 1.05 && min(ss[0], ss[1]) < 0.95 && abs(ss[0] * ss[1] - 1) > 0 && abs(ss[0] - ss[2]) < 1e-9 && r0.count == r1.count && (ratios.max() ?? 0) > 1.1 && (ratios.min() ?? 9) < 0.9 && lr < 1e-9,
                      String(format: "潰した時の遠近（玉ねぎ）：潰していない時は変わらない（ずれ %.1e）・Z-W 90° に潰すとアナ側の殻 %.2f 倍・カタ側 %.2f 倍（式とのずれ %.1e）・左の輪 %d 本も %.2f〜%.2f 倍・アナロジーを捨てるモードでは左が右の超球と同じ写し方（ずれ %.1e）", flat0, ss[0], ss[1], err, r1.count, ratios.min() ?? 0, ratios.max() ?? 0, lr))
            }
        }
        do {                                                             // オートカメラのダイナミック：きついカーブで真上近くへ展開し、まっすぐに戻るとゆっくり戻る
            let st = HyperLabState(); st.autoCam = true; st.diveThird = true; st.diveT = 1; st.diveManual = true
            if let r = HyperLabRenderer(side: .right, state: st, view: nil) {
            var c = Camera(); c.az = 0; var turn = true
            r.walkOverride = {
                let F = c.viewFrame()
                return .init(trail: [c.w.p], pos: c.w.p, head: c.lookFrame().L, space: false, fwd: c.w.f, vR: F.R, vU: F.U, vL: F.L, fov: 70)
            }
            func run(_ sec: Double) { for _ in 0..<Int(sec * 60) { if turn { c.az += 90.0 / 60 }; c.walk([0, 0, 1], 0.01); r.autoCamForTest(1.0 / 60) } }
            run(0.2); let p0 = st.autoPitch
            run(2.0); let p1 = st.autoPitch, d1 = st.autoDyn
            turn = false; run(4.0); let p2 = st.autoPitch
            check(d1 > 0.8 && p1 > p0 + 0.6 && p2 < p1 * 0.5,
                  String(format: "オートカメラ：きついカーブ（1 秒に 90°）で見下ろしが %.2f → %.2f rad（ダイナミック %.2f）、まっすぐに戻ると 4 秒で %.2f へ", p0, p1, d1, p2))
            }
            if let r = HyperLabRenderer(side: .right, state: st, view: nil) {    // スター・ウォーズの追いかけ：曲がると彗星が先に流れ、カメラの傾きはあとから
                var c = Camera(); c.az = 0; var turn = false
                r.walkOverride = { let F = c.viewFrame(); return .init(trail: [c.w.p], pos: c.w.p, head: c.lookFrame().L, space: false, fwd: c.w.f, vR: F.R, vU: F.U, vL: F.L, fov: 70) }
                var o = (SIMD3<Double>(), 0.0, 0.0)
                func run(_ sec: Double) { for _ in 0..<Int(sec * 60) { if turn { c.az += 90.0 / 60 }; c.walk([0, 0, 1], 0.01); o = r.chaseForTest(1.0 / 60) } }
                run(1); let s0 = simd_length(o.0), h0 = o.2
                turn = true; run(0.3); let l1 = simd_length(o.0), b1 = abs(o.1), h1 = o.2
                run(2.0); let l2 = simd_length(o.0), b2 = abs(o.1)
                turn = false; run(2.5); let l3 = simd_length(o.0), b3 = abs(o.1), h3 = o.2
                let okA: Bool = s0 < 1e-6 && l1 > 0.12 && b1 < b2 * 0.45 && b2 > 0.25
                let okB: Bool = l3 < 0.02 && b3 < b2 * 0.2 && h0 < 1e-6 && h1 > 0.5 && h3 < 0.02
                check(okA && okB,
                      String(format: "追いかけ：まっすぐは真ん中（%.3f）。曲がると 0.3 秒で彗星が先へ %.2f 流れ（傾きはまだ %.2f rad）、2 秒で傾き %.2f rad、まっすぐに戻ると %.3f・%.3f へ。頭のゆがみ まっすぐ %.3f → 曲がって %.2f → 戻って %.3f", s0, l1, b1, b2, l3, b3, h0, h1, h3))
            }
        }
        do {                                                             // カメラと連動：ダイブ画面のカメラの前を S³ の上へ直した向きは、さんぽで見ている向きと同じ
            for third in [false, true] { for az in [0.0, 40.0] {
                let sd = HyperLabState(); sd.diveT = 1; sd.diveManual = true; sd.diveThird = third; sd.s2Map = true
                guard let r = HyperLabRenderer(side: .right, state: sd, view: nil) else { continue }
                var c = Camera(); c.az = az; c.walk([0, 0, 1], 0.3)
                r.walkOverride = { let F = c.viewFrame(); return .init(trail: [c.w.p], pos: c.w.p, head: c.lookFrame().L, space: false, fwd: c.w.f, vR: F.R, vU: F.U, vL: F.L, fov: 70) }
                r.diveSetup(); r.updateDiveLook()
                let F = c.viewFrame()
                let lk = HyperLabState.diveLook4 ?? SIMD4<Double>(), dL = simd_dot(lk, F.L), dF = simd_dot(lk, c.w.f)
                var dR = 0.0; if let fr = HyperLabState.diveFrame4 { dR = simd_dot(fr.r, F.R) }
                check(dL > 0.8 && dR > 0.8, String(format: "カメラと連動（%@・横 %.0f°）：カメラの前と見ている向き %.2f、進む向きと %.2f、右と右 %.2f", third ? "三人称" : "一人称", az, dL, dF, dR))
            } }
            HyperLabState.diveLook4 = nil; HyperLabState.diveFrame4 = nil
        }
        print("== 地図の写し方（ウェブ版の mapS3 と）==")
        turnChecks(r); mapChecks(r)
        print("== ウェブ版との比べ（refs/ の画素）==")
        webcmp(r)
        print(ok ? "\nすべて合格" : "\n合わないものがある")
        return ok
    }

    // ---- 計算 ----
    static func randomWalker(_ g: inout SystemRandomNumberGenerator) -> Walker {
        func rv() -> V4 { V4(Double.random(in: -1...1, using: &g), Double.random(in: -1...1, using: &g), Double.random(in: -1...1, using: &g), Double.random(in: -1...1, using: &g)) }
        var w = Walker(p: nrm(rv()), r: rv(), u: rv(), f: rv()); orthoFrame(&w); return w
    }
    static func frameErr(_ w: Walker) -> Double {
        let vs = [w.p, w.r, w.u, w.f]; var e = 0.0
        for i in 0..<4 { for j in 0..<4 { e = max(e, abs(dot4(vs[i], vs[j]) - (i == j ? 1 : 0))) } }
        return e
    }
    static func cpuChecks() {
        var g = SystemRandomNumberGenerator()
        // 1. でたらめに 10 万歩（向きもでたらめ）歩いても、体の枠は正規直交のまま
        var cam = Camera(); cam.w = randomWalker(&g); var worst = 0.0
        for _ in 0..<100_000 {
            cam.az = Double.random(in: -180...180, using: &g); cam.el = Double.random(in: -89...89, using: &g)
            cam.walk([0, 0, 1], Double.random(in: 0...0.05, using: &g)); worst = max(worst, frameErr(cam.w))
        }
        check(worst < 1e-12, String(format: "10 万歩でたらめに歩いた後も、体の枠は正規直交（ずれ最大 %.1e）", worst))
        // 2. 大円を 2π 歩くと、点も体の枠も元に戻る（S³ の大円に沿った平行移動は 1 周で元どおり）
        var back = 0.0, along = 0.0
        for _ in 0..<50 {
            let w0 = randomWalker(&g); var w = w0
            let a = Double.random(in: 0...1, using: &g), b = Double.random(in: 0...1, using: &g), c = Double.random(in: 0...1, using: &g)
            let d0: V4 = w0.r * (a - 0.5) + w0.u * (b - 0.5) + w0.f * (c - 0.5); let d = nrm(d0)
            let n = 1000
            for k in 1...n {
                moveAlong(&w, w.f * dot4(d, w0.f) + w.r * dot4(d, w0.r) + w.u * dot4(d, w0.u), 2 * Double.pi / Double(n))
                // 途中の点は、大円の式 cos s·p₀ + sin s·d と同じ
                if k == 333 { along = max(along, simd_length(w.p - geo(w0.p, d, 2 * Double.pi * 333 / Double(n)))) }
            }
            back = max(back, simd_length(w.p - w0.p), simd_length(w.r - w0.r), simd_length(w.u - w0.u), simd_length(w.f - w0.f))
        }
        check(along < 1e-9, String(format: "1000 歩に分けて歩いた点は、大円の式どおり（ずれ最大 %.1e）", along))
        check(back < 1e-9, String(format: "大円を 2π 歩くと、点も右・上・前も元に戻る（ずれ最大 %.1e）", back))
    }

    // ---- ターンの道：ウェブ版の fillStep・fqStep を node で動かした点（refs/turn_*.json、refs/turn_ref.js で作る。4000 コマ・ds 0.005・40 コマおき）と比べる ----
    static func turnChecks(_ r: Renderer) {
        // 丸い大円のプリセット 6 本（w を使わない X-Y・X-Z・Y-Z も）：どこから歩き出しても、4 つの極を全部通って、輪の上を回り続ける（止まり・素通り）
        //   一覧から選んで「この道を歩く」は、今いる所から歩き出す（アナ極に戻らない）。8 つの極と、ななめの点から試す
        do {
            var bad: [String] = []
            let starts: [V4] = RouteStore.poles.map { V4($0.1[0], $0.1[1], $0.1[2], $0.1[3]) } + [nrm(V4(0.3, -0.8, -0.5, 0.2)), nrm(V4(0, -0.801, -0.56, 0.21)), nrm(V4(0.5, 0.5, 0.5, 0.5))]
            for flow in [false, true] {
                for (name, ids) in RouteStore.circles {
                    let rt = CustomRoute(name: "大円 " + name, pts: ids.map { RoutePoint(p: RouteStore.poles[$0].1, name: RouteStore.poles[$0].0) })
                    let P = ids.map { V4(RouteStore.poles[$0].1[0], RouteStore.poles[$0].1[1], RouteStore.poles[$0].1[2], RouteStore.poles[$0].1[3]) }
                    for (si, st0) in starts.enumerated() {
                        r.set = .plain; r.set.routeFlow = flow; r.resetNorth(); r.journey = Journey()
                        r.cam.w.p = st0; r.cam.w.r = V4(.nan, .nan, .nan, .nan); repairFrame(&r.cam.w)
                        r.startCustom(rt)
                        var steps = 0, moved = 0.0, last = r.cam.w.p, seen = Set<Int>(), off = 0.0, nanAt = -1
                        while steps < 1500 && r.pathMode == .custom {
                            r.crStep(0.02); steps += 1
                            let q = r.cam.w.p
                            if !(q.x + q.y + q.z + q.w).isFinite || !(r.cam.w.f.x + r.cam.w.f.y + r.cam.w.f.z + r.cam.w.f.w).isFinite { nanAt = steps; break }
                            moved += acos(max(-1, min(1, dot4(last, q)))); last = q
                            for (k, pk) in P.enumerated() where dot4(pk, q) > cos(0.03) { seen.insert(k) }
                            if seen.count == 4 { off = max(off, abs(dot4(q, P[0]) * dot4(q, P[0]) + dot4(q, P[1]) * dot4(q, P[1]) - 1)) }
                        }
                        let ok = nanAt < 0 && r.pathMode == .custom && moved > 2 * Double.pi && seen.count == 4 && off < 0.02
                        if !ok {
                            bad.append(name + (flow ? "（素通り）" : "（止まり）") + "・出発 \(si)")
                            print(String(format: "  大円 %@ %@ 出発 %d：道 %@・%d 歩・進んだ %.2f・通った点 %d・輪からのずれ %.3f・NaN %d", name, flow ? "素通り" : "止まり", si, r.pathMode == .custom ? "続く" : "終わり", steps, moved, seen.count, off, nanAt))
                        }
                        r.pathMode = .none
                    }
                }
            }
            // プリセットのボタンと同じ始め方（輪の ① に立って ② を向く）：はじめから輪の上だけを回る（アナ極から歩いて行く跡がない）
            for flow in [false, true] {
                for (name, ids) in RouteStore.circles {
                    let rt = CustomRoute(name: "大円 " + name, pts: ids.map { RoutePoint(p: RouteStore.poles[$0].1, name: RouteStore.poles[$0].0) })
                    let P = ids.map { V4(RouteStore.poles[$0].1[0], RouteStore.poles[$0].1[1], RouteStore.poles[$0].1[2], RouteStore.poles[$0].1[3]) }
                    r.set = .plain; r.set.routeFlow = flow; r.resetOnRoute(rt)
                    let at0 = dot4(r.cam.w.p, P[0]), fw = dot4(r.cam.w.f, P[1])
                    r.startCustom(rt)
                    var off = 0.0, moved = 0.0, last = r.cam.w.p, seen = Set<Int>(), steps = 0
                    while steps < 1000 && r.pathMode == .custom {
                        r.crStep(0.02); steps += 1; let q = r.cam.w.p
                        moved += acos(max(-1, min(1, dot4(last, q)))); last = q
                        off = max(off, abs(dot4(q, P[0]) * dot4(q, P[0]) + dot4(q, P[1]) * dot4(q, P[1]) - 1))
                        for (k, pk) in P.enumerated() where dot4(pk, q) > cos(0.03) { seen.insert(k) }
                    }
                    if !(at0 > 1 - 1e-9 && fw > 1 - 1e-9 && off < 1e-3 && seen.count == 4 && moved > 2 * Double.pi) {
                        bad.append(name + (flow ? "（素通り）" : "（止まり）") + "・輪の上から")
                        print(String(format: "  大円 %@ %@ 輪の上から：①に %.3f・②向き %.3f・輪からのずれ %.4f・通った点 %d・進んだ %.2f", name, flow ? "素通り" : "止まり", at0, fw, off, seen.count, moved))
                    }
                    r.pathMode = .none
                }
            }
            // あなたの設定・今いる所で（読むだけ。保存はしない）：くらべるために結果を書き出す
            if ProcessInfo.processInfo.environment["S3_USER_CIRCLES"] != nil, let d = UserDefaults(suiteName: "io.github.nonisgh.s3walk")?.dictionary(forKey: Store.key) {
                var us = Settings(); us.load((d["set"] as? [String: Any]) ?? [:])
                func v4(_ k: String) -> V4? { (d[k] as? [Double]).flatMap { $0.count == 4 ? V4($0[0], $0[1], $0[2], $0[3]) : nil } }
                print("  あなたの設定：素通り \(us.routeFlow)・おまかせ \(us.routeSmart)・出発の速さ \(us.routeStart)")
                for (name, ids) in RouteStore.circles {
                    let rt = CustomRoute(name: "大円 " + name, pts: ids.map { RoutePoint(p: RouteStore.poles[$0].1, name: RouteStore.poles[$0].0) })
                    for fromHere in [true, false] {
                        r.set = us; r.resetNorth(); r.journey = Journey()
                        if fromHere, let p = v4("p"), let rr = v4("r"), let u = v4("u"), let f = v4("f") { r.cam.w = Walker(p: p, r: rr, u: u, f: f); orthoFrame(&r.cam.w); r.cam.az = d["az"] as? Double ?? 0; r.cam.el = d["el"] as? Double ?? 0 }
                        r.startCustom(rt)
                        var steps = 0, moved = 0.0, last = r.cam.w.p
                        while steps < 1500 && r.pathMode == .custom { r.crStep(0.02); steps += 1; let q = r.cam.w.p; if !(q.x + q.y + q.z + q.w).isFinite { break }; moved += acos(max(-1, min(1, dot4(last, q)))); last = q }
                        print(String(format: "  あなたの設定 %@ %@：道 %@・%d 歩・進んだ %.2f・最後 (%.2f, %.2f, %.2f, %.2f)", name, fromHere ? "今いる所から" : "アナ極から", r.pathMode == .custom ? "続く" : "終わり", steps, moved, last.x, last.y, last.z, last.w))
                        r.pathMode = .none
                    }
                }
            }
            r.set = .plain; r.resetNorth(); r.journey = Journey()
            check(bad.isEmpty, "丸い大円のプリセット 6 本：極やななめの点 11 か所から歩き出しても、4 つの極を全部通って輪の上を回る（止まり・素通り）" + (bad.isEmpty ? "" : "。だめ \(bad.count) 件：" + bad.prefix(12).joined(separator: "・")))
        }
        // 体の右と同じ向きへ進む道（y の − の地極へ）・正反対の点が続く道：体の向きが壊れない（地図・景色・保存がみんな止まる）
        do {
            func idx(_ n: String) -> Int { RouteStore.poles.firstIndex { $0.0 == n } ?? 0 }
            let rt = CustomRoute(name: "確かめ", pts: ["アナ極", "カタ極", "地極"].map { n in RoutePoint(p: RouteStore.poles[idx(n)].1, name: n) })
            var bad = -1, cnt = 0
            func ok(_ v: V4) -> Bool { (v.x + v.y + v.z + v.w).isFinite }
            for flow in [true, false] {
                r.set = .plain; r.set.routeFlow = flow; r.resetNorth(); r.journey = Journey(); r.startCustom(rt)
                for i in 0..<30000 where r.pathMode == .custom {
                    r.crStep(0.02); cnt += 1
                    let w = r.cam.w
                    if !(ok(w.p) && ok(w.f) && ok(w.r) && ok(w.u)) { bad = i; break }
                }
                if bad >= 0 { break }
                r.pathMode = .none
            }
            r.pathMode = .none; r.set = .plain; r.resetNorth(); r.journey = Journey()
            check(bad < 0, "体の右と同じ向きへ進む道・正反対の点が続く道でも、体の向きが壊れない（\(cnt) 歩。壊れた所 \(bad)）")
            // 壊れた向きが保存されていても、読み直した時に作り直す（景色に線も星も出なくなる）
            var fixedOK = true
            for p in [V4(0, 0, 0.987, -0.159), V4(0, 0, 0, 1), V4(0.5, 0.5, 0.5, 0.5), V4(0, 1, 0, 0)] {
                var d = Store.snapshot(r), nan = [Double](repeating: .nan, count: 4)
                d["p"] = Store.arr(nrm(p)); d["r"] = nan; d["u"] = nan; d["f"] = nan; nan = []
                Store.applyPosition(r, d)
                let w = r.cam.w, off = [dot4(w.p, w.f), dot4(w.p, w.r), dot4(w.p, w.u), dot4(w.f, w.r), dot4(w.f, w.u), dot4(w.r, w.u)].map(abs).max() ?? 1
                if !(ok(w.f) && ok(w.r) && ok(w.u)) || off > 1e-9 || simd_double4x4(rows: [w.r, w.u, w.f, w.p]).determinant < 0 { fixedOK = false }
            }
            r.resetNorth()
            check(fixedOK, "壊れた体の向きが保存されていても、読み直す時に今いる所から作り直す")
        }
        do {   // 線に見せる「まん中で重なる」：アナを通る円（W-X・仰角 45°・ななめ）で、アナとカタが線のまん中にピタッと重なる（4D の目がアナの真正面）
            let sg = HyperLabState(); sg.gcUp = 3; sg.gcVar = 0
            var worst = 0.0
            let c45 = cos(Double.pi / 4), s45 = sin(Double.pi / 4)
            let dirs: [SIMD4<Double>] = [SIMD4<Double>(1, 0, 0, 0), SIMD4<Double>(c45, 0, s45, 0), simd_normalize(SIMD4<Double>(0.3, -0.5, 0.7, 0))]
            for d in dirs {
                let ring = RingS3(c: SIMD4<Double>(0, 0, 0, 0), e1: SIMD4<Double>(0, 0, 0, 1), e2: d, rho: 1)
                let t = sg.gcLineTarget(ring), gg = SIMD4<Double>(t[0], t[1], t[2], t[3])
                for p in [SIMD4<Double>(0, 0, 0, 1), SIMD4<Double>(0, 0, 0, -1)] {
                    let v = sg.rot4(p, gg); worst = max(worst, simd_length(SIMD3<Double>(v.x, v.y, v.z)))
                }
            }
            sg.gcUp = 0                                                     // 正面方向 x：W-X の円なら x の極と反対の極がまん中で重なる
            let tx = sg.gcLineTarget(RingS3(c: SIMD4<Double>(0, 0, 0, 0), e1: SIMD4<Double>(0, 0, 0, 1), e2: SIMD4<Double>(1, 0, 0, 0), rho: 1)), gx = SIMD4<Double>(tx[0], tx[1], tx[2], tx[3])
            for p in [SIMD4<Double>(1, 0, 0, 0), SIMD4<Double>(-1, 0, 0, 0)] { let v = sg.rot4(p, gx); worst = max(worst, simd_length(SIMD3<Double>(v.x, v.y, v.z))) }
            check(worst < 1e-6, String(format: "線に見せる：正面方向 w・x で、その極と反対の極が線のまん中で重なる（4 つの円・ずれ %.1e）", worst))
        }
        do {   // z の 4D 矢印で回す：Z-W の角度を足すのと同じ（積み重ねた回転は変えない）。逆向きの面は逆に
            let stA = HyperLabState(); stA.zw = 0.3; stA.yaw = 0.4; stA.pitch = -0.2; stA.roll = 0.1
            let pA = SIMD4<Double>(0.3, -0.5, 0.6, 0.55)
            let wantA = stA.rot4(pA, SIMD4<Double>(0.42, 0.4, -0.2, 0.1))
            stA.axGrabPlane = (2, 3); stA.axGrabDrag(10, 0)
            let okA = abs(stA.zw - 0.42) < 1e-12 && stA.extraR == matrix_identity_double4x4 && simd_distance(stA.angleM() * pA, wantA) < 1e-12
            stA.axGrabPlane = (3, 2); stA.axGrabDrag(10, 0)
            check(okA && abs(stA.zw - 0.3) < 1e-12, "z の 4D 矢印で回す：Z-W の角度を足す（札と同じ。左の 3D 球も縦に潰れる）・逆向きの面は逆に")
        }
        do {   // 窓を消さずに取っておく：隠れて作られた窓は描き手なし・止まっている。見せると 1 回だけ作る。隠すと止めて放す
            if let dev = MTLCreateSystemDefaultDevice() {
                let mv = MTKView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), device: dev)
                final class Dummy: NSObject, MTKViewDelegate { func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}; func draw(in view: MTKView) {} }
                let c = HLPaneCtl(); var made = 0
                c.v = mv; c.make = { made += 1; return Dummy() }
                mv.isPaused = true; mv.isHidden = true
                c.set(false, linger: 0); let hiddenOK = c.r == nil && mv.isPaused && made == 0
                c.set(true, linger: 0); c.set(true, linger: 0.75); let shownOK = made == 1 && c.r != nil && !mv.isPaused && !mv.isHidden && mv.delegate != nil
                c.set(false, linger: 0); let parkOK = c.r == nil && mv.isPaused && mv.isHidden && mv.delegate == nil
                c.set(true, linger: 0); c.set(false, linger: 5); c.set(true, linger: 0); let keepOK = made == 2 && c.r != nil && !mv.isPaused
                check(hiddenOK && shownOK && parkOK && keepOK, "窓を消さずに取っておく：隠れて作ると描き手なし・見せると 1 回作る・隠すと止めて放す・すぐ見せ直すと同じ描き手（作った回数 \(made)）")
                // 描き手を取っておく窓（超球の窓）：隠すと止めるだけ、見せ直すと作り直さずに起こす
                let mv2 = MTKView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), device: dev)
                let c2 = HLPaneCtl(); var made2 = 0, woke2 = 0
                c2.v = mv2; c2.keepR = true; c2.make = { made2 += 1; return Dummy() }; c2.wake = { _ in woke2 += 1 }
                mv2.isPaused = true; mv2.isHidden = true
                c2.set(true, linger: 0); c2.set(false, linger: 0); let keep2 = c2.r != nil && mv2.isPaused && mv2.isHidden && mv2.delegate != nil
                c2.set(true, linger: 0); let wake2 = made2 == 1 && woke2 == 1 && !mv2.isPaused && !mv2.isHidden
                check(keep2 && wake2, "窓を消さずに取っておく：超球の窓は隠しても描き手を取っておき、見せ直すと作り直さずに起こす（作った \(made2) 回・起こした \(woke2) 回）")
                // 描き手を作り直しても、画面の下地（なめらかさ・奥行き）は同じまま
                let st2 = HyperLabState(); let v2 = MTKView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), device: dev)
                let r1 = HyperLabRenderer(side: .right, state: st2, view: v2); let s1 = v2.sampleCount, d1 = v2.depthStencilPixelFormat
                let r2 = HyperLabRenderer(side: .right, state: st2, view: v2)
                check(r1 != nil && r2 != nil && v2.sampleCount == s1 && s1 == HyperLabRenderer.msN && v2.depthStencilPixelFormat == d1, "窓を消さずに取っておく：同じ窓に描き手を作り直しても、なめらかさ（マルチサンプル \(HyperLabRenderer.msN)）・奥行きのまま")
            }
        }
        do {   // ダイブの出入りの知らせ：切りかえの途中はパネル全体（st）には知らせず、窓の並び（paneVis）だけ。終わりに 1 回だけパネルにも
            let sv = HyperLabState(); var nSt = 0, nVis = 0
            let c1 = sv.objectWillChange.sink { _ in nSt += 1 }, c2 = sv.paneVis.objectWillChange.sink { _ in nVis += 1 }
            sv.diveOn = true; nSt = 0
            var steps = 0
            while (sv.paneBusy || sv.diveT != 1) && steps < 2000 { sv.tickDive(1.0 / 60); steps += 1 }
            let stIn = nSt, visIn = nVis
            c1.cancel(); c2.cancel()
            check(stIn == 1 && visIn >= 3 && sv.paneDive, "ダイブの出入りの知らせ：パネル全体へは終わりに 1 回だけ（\(stIn) 回）・窓の並びへ \(visIn) 回")
        }
        // 切りかえの順番：左をすばやく黒くする → 右の画面が変わる → 左の中身を入れかえて出す。ぱっと切りかえる時も左は黒を通る
        do {
            let s0 = HyperLabState(), dt = 1.0 / 60; s0.diveOn = true
            func order() -> Bool {
                let z0 = s0.diveT, p0 = s0.paneDive
                func run(_ n: Int) { for _ in 0..<n { s0.tickDive(dt) } }
                let now = s0.paneBlack                                     // 押した瞬間から黒
                run(5)
                let first = now && s0.paneCover > 0 && s0.diveT == z0
                run(10)
                let black = s0.paneCover == 1, wait = s0.paneDive == p0
                run(30)
                let zoom = s0.diveT != z0, dark = s0.paneCover == 1 && s0.paneDive == p0
                var n = 0
                while s0.diveT != (s0.diveOn ? 1 : 0) && n < 400 { run(1); n += 1 }
                run(3)
                let swapped = s0.paneDive != p0 && s0.paneCover == 1
                run(40)
                return first && black && wait && zoom && dark && swapped && s0.paneCover == 0 && !s0.paneBusy
            }
            let inOK = order()
            s0.diveOn = false
            let outOK = order()
            func cut(_ on: Bool) -> Bool {                                 // ぱっと切りかえる：右はすぐ変わり、左は黒を通って入れかわる
                let c = HyperLabState(); c.diveOn = !on; c.diveT = on ? 0 : 1; c.paneDive = !on
                c.diveOn = on; c.diveT = on ? 1 : 0
                let now = c.paneBlack
                for _ in 0..<5 { c.tickDive(dt) }
                let early = c.paneCover > 0 && c.paneCover < 1 && c.paneDive != on
                var k = 0, black = false
                while c.paneDive != on && k < 60 { c.tickDive(dt); black = c.paneCover == 1; k += 1 }
                for _ in 0..<40 { c.tickDive(dt) }
                return now && early && black && c.paneDive == on && c.paneCover == 0 && !c.paneBusy
            }
            let m = HyperLabState(); m.diveManual = true; m.diveOn = true; m.diveT = 0.6; m.tickDive(dt)   // スライダーを手で動かす間は、黒くしない
            check(inOK && outOK && cut(true) && cut(false) && m.paneDive && m.paneCover == 0, "切りかえの順番：左をすばやく黒くする → 右の画面が変わる → 左の中身を入れかえて出す。入る時も出る時も同じ。ぱっと切りかえる時も左は黒を通る。スライダーを手で動かす時は、すぐ変わる")
            let sz = HyperLabState(); sz.diveManual = true; sz.thirdK = 1; sz.showFrame = SIMD2(0.3, 0.2); sz.showRoll = 0.3
            if let r = HyperLabRenderer(side: .right, state: sz, view: nil) {  // ズームの始まりと終わりで、カメラのずらしと傾きが飛ばない
                sz.diveT = 0; let a = r.camBasis(); sz.diveT = 0.002; let b = r.camBasis()
                check(simd_distance(a.0, b.0) < 0.01 && simd_distance(a.1, b.1) < 0.01, String(format: "ズームの端でカメラが飛ばない：ショーカメラの構図があっても %.4f", simd_distance(a.0, b.0)))
            }
            do {   // 渦の歌：流体の渦で音色が変わり、速いほど大きく、割れない
                let ar = AirSim(); var r0: [Float] = [], r1: [Float] = []
                for i in 0..<420 { ar.tick(speed: 0.7, cross: 0); if i == 360 { r0 = ar.ring() }; if i == 419 { r1 = ar.ring() } }
                let moved: Float = zip(r0, r1).map { (a: Float, b: Float) -> Float in abs(a - b) }.reduce(0, +) / 64
                let snd = HyperSound.shared; snd.setScan(r1); snd.tune(height: 0, place: 0, bass: 1, song: 1, wind: 0)
                let a = snd.renderTest(seconds: 1, speed: 0.4, zoom: 1), b = snd.renderTest(seconds: 1, speed: 0.8, zoom: 1, wav: ProcessInfo.processInfo.environment["S3_SONG_WAV"])
                snd.tune(height: 0, place: 0, bass: 1, rush: 1, song: 1, wind: 0.5); let c = snd.renderTest(seconds: 1, speed: 0.8, zoom: 1); snd.tune(height: 0, place: 0, bass: 1)
                check(moved > 0.05 && b.rms > a.rms * 1.2 && b.rms > 0.1 && c.peak <= 1, String(format: "渦の歌：渦で波形が動き（%.2f）、速いほど大きい（%.3f → %.3f）、風と直線を足しても山 %.2f で割れない", moved, a.rms, b.rms, c.peak))
            }
            do {   // 線路の音：かすかに鳴る
                let snd = HyperSound.shared; snd.tune(height: 0, place: 0, bass: 1, rail: 1); snd.railTick()
                let r = snd.renderTest(seconds: 0.3, speed: 0, zoom: 1); snd.tune(height: 0, place: 0, bass: 1)
                check(r.peak > 0.02 && r.peak < 0.2, String(format: "線路の音：矢印を通るとかすかに鳴る（山 %.3f）", r.peak))
            }
            do {   // シースルー：左の絵の右端が、右の窓の左端のすぐ隣、反転する時は右の窓の右端のすぐ隣
                let c0 = HyperLabRenderer.seeClipX(rw: 800, lw: 600, gap: 6, flip: false), c1 = HyperLabRenderer.seeClipX(rw: 800, lw: 600, gap: 6, flip: true)
                let e = 1 + 2 * 6.0 / 800, w = 2 * 600.0 / 800
                check(abs(c0.a * -e + c0.b - 1) < 1e-9 && abs(c0.a * (-e - w) + c0.b + 1) < 1e-9 && abs(c1.a * e + c1.b + 1) < 1e-9 && abs(c1.a * (e + w) + c1.b - 1) < 1e-9, "シースルー：左の絵は仕切りをはさんで右の窓の隣につながる（反転の時も）")
                let sq = HyperLabState(); sq.seeThrough = true; sq.diveOn = true
                var seen = false, swappedDark = false
                for _ in 0..<500 { sq.tickDive(1.0 / 60); seen = seen || sq.paneSee; if sq.paneDive && sq.paneCover == 1 { swappedDark = true } }
                check(seen && swappedDark && sq.paneDive && !sq.paneSee && sq.paneSeeA == 0 && !sq.paneBusy, "シースルー：変形の間だけ透かして、終わったら地図へ入れかえる")
            }
            do {   // 向きから作る道：方位・仰角の決まりと、アナの体の向きがそろう
                func near(_ a: [Double], _ b: [Double]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) < 1e-9 } }
                var c = Camera(); c.az = 30; c.el = 0
                let l = c.lookFrame().L, d30 = RouteStore.dirPoint(az: 30, el: 0)
                check(near(RouteStore.dirPoint(az: 0, el: 0), [1, 0, 0, 0]) && near(RouteStore.dirPoint(az: 90, el: 0), [0, 1, 0, 0]) && near(RouteStore.dirPoint(az: 45, el: -90), [0, 0, -1, 0]) && near(d30, [l[0], l[1], l[2], l[3]]), "向きから作る道：方位 0 が東、90 が北、仰角 −90 が地。アナの体の向きと同じ決まり")
            }
            do {   // 丸い大円のプリセット：どれも直交する 2 本の軸の面で、反対の点を通る 1 周
                var ok = RouteStore.circles.count == 6
                for c in RouteStore.circles {
                    let p = c.1.map { RouteStore.poles[$0].1 }
                    func dot(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).map { $0 * $1 }.reduce(0, +) }
                    ok = ok && dot(p[0], p[1]) == 0 && dot(p[0], p[2]) == -1 && dot(p[1], p[3]) == -1 && dot(p[2], p[3]) == 0
                }
                check(ok, "丸い大円のプリセット：6 本とも直交する軸の面を 1 周する")
                let fs = RouteStore.fullSet.map { RouteStore.poles[$0].1 }
                var legs = true
                for k in 0..<fs.count {
                    let a = fs[k], b = fs[(k + 1) % fs.count]
                    var d = 0.0
                    for j in 0..<4 { d += a[j] * b[j] }
                    if d != 0 { legs = false }
                }
                check(fs.count == 27 && fs.count <= RouteStore.maxPts && legs, "大円フルセット：6 本を 27 点で 1 周ずつ、どの区間も 90°")
            }
            do {   // 超球デモ：真正面で始まり、赤玉を表へ出して、真正面へ戻る
                let p0 = HyperLabState.demoPose(0), p1 = HyperLabState.demoPose(24), p2 = HyperLabState.demoPose(HyperLabState.demoLen - 2), k = HyperLabState.demoKeys
                var inc = true; for i in 1..<k.count where k[i][0] <= k[i - 1][0] { inc = false }
                check(inc && p0[0] == 0 && p0[1] == 0 && abs(p1[0] + 90) < 1e-9 && p2[0] == 0 && p2[1] == 0 && HyperLabState.demoLen > 55 && HyperLabState.demoLen < 80, "超球デモ：真正面から赤玉を表へ出して、真正面へ戻る（約 1 分強）")
            }
            do {   // ホップのビーズ：輪が刃を貫く点は、超球面の上で刃の超平面の上。輪はどれも大円で、2 本ずつ 1 回からみあう（どの 2 本も交わらない）
                let mr = simd_double4x4(simd_quatd(angle: 0.7, axis: simd_normalize(SIMD3<Double>(1, 2, 0.5))))
                var onS = true, onH = true, n = 0
                for (ax, c) in [(0, 0.3), (3, -0.5), (1, 0.0)] {
                    let a4 = SIMD4<Double>(mr.columns.0[ax], mr.columns.1[ax], mr.columns.2[ax], mr.columns.3[ax])
                    for h in HyperLabRenderer.hopfHits(mr, ax: ax, c: c, rr: 1.3, count: 400) { n += 1; if abs(simd_length(h.p) - 1.3) > 1e-9 { onS = false }; if abs(simd_dot(a4, h.p) - c) > 1e-9 { onH = false } }
                }
                let F = HyperLabRenderer.hopfFibers(50)
                let unit = F.allSatisfy { abs(simd_length($0.A) - 1) < 1e-12 && abs(simd_length($0.B) - 1) < 1e-12 && abs(simd_dot($0.A, $0.B)) < 1e-12 }
                var apart = true                                          // 2 本の輪の いちばん近い所も はなれている（交わらない）
                for i in 0..<10 { for j in (i + 1)..<10 { var dmin = 9.0; for s in 0..<90 { for t in 0..<90 {
                    let a = Double(s) / 90 * 2 * .pi, b = Double(t) / 90 * 2 * .pi
                    let pa: SIMD4<Double> = F[i].A * cos(a) + F[i].B * sin(a), pb: SIMD4<Double> = F[j].A * cos(b) + F[j].B * sin(b)
                    dmin = min(dmin, simd_length(pa - pb))
                } }; if dmin < 0.02 { apart = false } } }
                check(onS && onH && n > 1000 && unit && apart, "ホップのビーズ：輪が刃を貫く点は超球面の上で刃の上（\(n) 個）、輪は大円で、どの 2 本も交わらない")
            }
            do {   // 超球（試作）：殻の広がり 2π²r³ を足すと超球の体積 π²/2。殻は 10 枚、最後の 0.1 まで
                var sum = 0.0; let n = 20000
                for i in 0..<n { let r = (Double(i) + 0.5) / Double(n); sum += 2 * .pi * .pi * r * r * r / Double(n) }
                var w = 0.0
                for i in 0..<n { let t = -1 + 2 * (Double(i) + 0.5) / Double(n); w += 4.0 / 3 * .pi * pow(1 - t * t, 1.5) * 2 / Double(n) }
                let s = HyperLabState(); s.fillA = 0; let c = s.fillShells(); s.fillA = 1
                check(abs(sum - HyperLabState.fillVolume(0)) < 1e-6 && abs(w - HyperLabState.fillVolume(0)) < 1e-5 && abs(HyperLabState.fillVolume(0.5) / HyperLabState.fillVolume(0) - 0.9375) < 1e-12 && c.count == 20 && s.fillShells().count == 1, String(format: "超球の積分：超球面の積み重ねも輪切りも π²/2（%.5f・%.5f）", sum, w))
            }
            do {   // 超立方体の 8 部屋：まっすぐ 4 部屋で元の所へ。辺のまわりは 3 部屋で、向きが 90° ずれる。部屋の中心は 8 つの極
                var c = TWFrame.start; let c0 = c, n = TWFrame.move(&c, c.f, 8)
                func near(_ a: SIMD4<Double>, _ b: SIMD4<Double>) -> Bool { simd_length(a - b) < 1e-9 }
                let ring = n == 4 && near(c.p, c0.p) && near(c.f, c0.f) && near(c.u, c0.u) && near(c.r, c0.r)
                var e = TWFrame(p: [0.5, 0.5, 0, 1], r: [0, -1, 0, 0], u: [0, 0, 1, 0], f: [1, 0, 0, 0], a: 3, s: 1)
                var seen = [e.room], cross = 0
                for d in [SIMD4<Double>(1, 0, 0, 0), [0, 1, 0, 0], [0, 0, 0, 1]] { cross += TWFrame.move(&e, d, 1); seen.append(e.room) }
                let edge = cross == 3 && near(e.p, [0.5, 0.5, 0, 1]) && near(e.f, [0, 1, 0, 0]) && near(e.u, [0, 0, 1, 0]) && Set(seen).count == 3
                let poles = (0..<4).allSatisfy { a in [1.0, -1.0].allSatisfy { s in FIXED[TWFrame(p: .zero, r: .zero, u: .zero, f: .zero, a: a, s: s).room].c[a] == s } }
                var w = TWFrame.start, sane = true
                for i in 0..<400 { let t = Double(i); w.turn(0.7 + sin(t), 0.4 * cos(t * 0.7)); _ = TWFrame.move(&w, w.f, 0.37); let q = [w.r, w.u, w.f]; for x in q { sane = sane && abs(simd_length(x) - 1) < 1e-9 && abs(x[w.a]) < 1e-9 }; sane = sane && abs(simd_dot(w.r, w.f)) < 1e-9 && abs(w.p[w.a] - w.s) < 1e-12 && max(abs(w.p.x), abs(w.p.y), abs(w.p.z), abs(w.p.w)) <= 1 + 1e-12 }
                check(ring && edge && poles && sane, "超立方体の 8 部屋：まっすぐ 4 部屋で元の所・辺のまわりは 3 部屋で向きが 90° ずれる・部屋の中心は 8 つの極")
            }
            do {   // 設定の保存の表：キーは重ならず、覚えた値を読み直すと同じになる（保存と読み込みが同じ表から作られている）
                let names = HyperLabState.savedKeys.map { k -> String in switch k { case .d(let n, _), .i(let n, _), .b(let n, _): return n } }
                let a = HyperLabState(); a.layers = 23; a.camW = 4.4; a.poleEN = true; a.rot2XY = -12; a.shotCurve = false; a.uiScale = 1.25; a.spinMode = 5; a.order = [2, 0, 1]; a.pickOn = true; a.pickSet = [3, 23, 40]
                let b = HyperLabState(); b.apply(a.snapshot)
                let sa = a.snapshot, sb = b.snapshot, same = sa.keys.sorted() == sb.keys.sorted() && sa.keys.allSatisfy { "\(sa[$0]!)" == "\(sb[$0]!)" }
                check(Set(names).count == names.count && sa.count == names.count + 2 && same && b.layers == 23 && b.order == [2, 0, 1] && b.pickSet == [3, 23, 40], "設定の保存：\(names.count + 2) 個のキーが重ならず、覚えた値を読み直すと同じ")
            }
            do {   // 超球面拡張：ステージの半径・ブラックホールは自分のステージの S³ の上、出口は 1 つ下の S³ の上・詰めると拡張はどちらか一方
                let R = HyperLabState.stageR, B = HyperLabState.blackHoles
                let onShell = B.indices.allSatisfy { k in abs(simd_length(B[k] * R[k]) - R[k]) < 1e-12 && (k + 1 >= R.count || abs(simd_length(B[k] * R[k + 1]) - R[k + 1]) < 1e-12) }
                let s = HyperLabState(); s.toggleFill(); s.expandOn = true; s.stageView = 2
                let sh = s.expandShells(), one = !s.fillOn
                s.stageOnly = true; let solo = s.expandShells(); s.stageOnly = false
                s.toggleFill(); let other = s.fillOn && !s.expandOn
                let sf = HyperLabState(); sf.toggleFill(); sf.fillA = 0; let n10 = sf.fillShells().count; sf.fillCount = 20; let n20 = sf.fillShells().map { $0.r }
                check(n10 == 20 && n20.count == 20 && abs(n20[1] - 0.95) < 1e-12 && abs(n20[19] - 0.05) < 1e-12, "詰める数：ふつう 20 枚、20 枚にすると 1, 0.95, … 0.05 の等しい間隔")
                check(R == [1, 0.8, 0.6, 0.4, 0.2] && B.count == R.count && onShell && one && other && sh.map { $0.r } == R && sh[2].k == 1 && sh[0].k < 1 && solo.count == 1 && solo[0].r == 0.6 && solo[0].k == 1, "超球面拡張：5 つのステージ・入口は自分のステージ、出口は 1 つ下のステージの上・詰めるとどちらか一方・ほかのステージを消すと光らせるステージだけ")
            }
            do {   // ナイフ：画面の点から殻の経度を読む（4D で回していても）・引いて広げる・付いてくる・殻の外は読まない
                let st = HyperLabState(); st.pitch = 0.3; st.roll = -0.4; st.viewYaw = 0.5; st.viewPitch = 0.3
                if let r = HyperLabRenderer(side: .right, state: st, view: nil), r.image(400, 300) != nil, let ks = r.knifeShell() {
                    let sz = CGSize(width: 400, height: 300), m = r.knifeMVP, eye = r.camBasis().0, ctr = r.walkPlace(ks.c).0
                    func scr(_ th: Double, _ ph: Double) -> (pt: CGPoint, front: Bool) {   // front：はっきり手前を向いている所（ふちの近くは除く）
                        let p = r.walkPlace(HyperLabRenderer.knifePoint(ks.c, ks.r, th, ph)).0, q = m * SIMD4(SIMD3<Float>(p), 1)
                        return (CGPoint(x: (Double(q.x / q.w) * 0.5 + 0.5) * 400, y: (0.5 - Double(q.y / q.w) * 0.5) * 300), simd_dot(simd_normalize(p - ctr), simd_normalize(eye - p)) > 0.35)
                    }
                    func dang(_ a: Double, _ b: Double) -> Double { var d = a - b; d -= 2 * .pi * floor((d + .pi) / (2 * .pi)); return abs(d) }
                    var errs: [Double] = []
                    for k in 0..<24 { let ph = Double(k) / 24 * 2 * .pi, s = scr(1.3, ph); if s.front, let l = r.knifePick(s.pt, m, sz) { errs.append(dang(l, ph)) } }
                    var a = 0.0
                    for j in 0..<72 { let x = Double(j) / 72 * 2 * .pi; if scr(1.4, x).front && scr(1.4, x + 0.35).front && scr(1.4, x + 0.7).front { a = x; break } }
                    func drag(_ to: Double) { st.knifeStart = scr(1.4, a).pt; st.knifePtr = st.knifeStart; st.knifeDown = true; r.knifeStep(m, sz)
                        for t in 1...10 { st.knifePtr = scr(1.4, a + (to - a) * Double(t) / 10).pt; r.knifeStep(m, sz) }; st.knifeDown = false; r.knifeStep(m, sz) }
                    st.knifeOn = true; drag(a + 0.7)
                    let openOK = st.cutOn && st.cutRef == 2 && dang(st.cutPhi, a + 0.35) < 0.02 && abs(st.cutWDeg - 0.7 * 180 / .pi) < 1.5, w0 = st.cutWDeg
                    st.knifeMove = true; drag(a + 0.7)
                    let moveOK = dang(st.cutPhi, a + 0.7) < 0.02 && st.cutWDeg == w0
                    let outside = r.knifePick(CGPoint(x: 2, y: 2), m, sz) == nil
                    check(errs.count >= 5 && (errs.max() ?? 1) < 0.02 && openOK && moveOK && outside,
                          String(format: "ナイフ：画面の点から殻の経度を読む（%d 点・ずれ最大 %.2f°）・引いて広げる（真ん中 %.1f°・幅 %.1f°）・付いてくる・殻の外は読まない", errs.count, (errs.max() ?? 0) * 180 / .pi, st.cutPhi * 180 / .pi, w0))
                } else { check(false, "ナイフ：確かめの絵が描けない") }
            }
            do {   // R の世界：さんぽの宇宙の大きさに R をかける（速さ・目印の見かけは 1/R）。宇宙の大きさの設定とは別。0.05 より小さくしない・さんぽへ知らせる
                var s = Settings(); s.stageR = 0.2; s.uniL = 1
                let st = HyperLabState(), old = HyperLabState.worldRSink; var got = -1.0
                HyperLabState.worldRSink = { got = $0 }; st.worldR = 0; let low = st.worldR; st.worldR = 0.4; HyperLabState.worldRSink = old
                var pc = PassCaption(); let cap = pc.update(SIMD4(0, 0, 1, 0), 1, r: 0.2).text
                let tags = [MapRenderer.worldTag(1), MapRenderer.worldTag(0.2), MapRenderer.worldTag(0.45), MapRenderer.worldTag(0.453)]
                check(tags == ["", "R0.2", "R0.45", "R0.453"] && cap.contains("R0.2 通過"), "R の世界の札：R ＝ 1 は付けない・R0.2・R0.45・R0.453（1000 分の 1 まで）、通過の知らせ「\(cap)」")
                do {   // 書き出しの記録：詰める数・内側の球層・内核の演出・R の世界・ドリルを、1 コマごとに覚える
                    let sr = HyperLabState(); sr.noSink = true; sr.fillOn = true; sr.fillCount = 20; sr.fillAuto = false; sr.fillLayers = 7; sr.chaosOn = true; sr.worldR = 0.4
                    if let r = HyperLabRenderer(side: .right, state: sr, view: nil) {
                        r.walkOverride = { HyperLabState.Walk(trail: [], pos: SIMD4(0, 0, 0, 1)) }
                        let f = r.recordFrame()?.f ?? []
                        check(f.count == 41 && f[34] == 20 && f[35] == 7 && f[36] == 1 && abs(f[37] - 0.4) < 1e-12, "書き出しの記録：詰める数 20・内側の球層 7・内核の演出・R の世界 0.4 を 1 コマごとに覚える（\(f.count) 個）")
                    } else { check(false, "書き出しの記録：確かめの状態が作れない") }
                }
                do {   // ドリル：R0 → 0.05 → R0、知らせは 掘り始め・中心を抜ける・着いた の順に 1 回ずつ
                    let sd = HyperLabState(), oldD = HyperLabState.drillSink, oldW = HyperLabState.worldRSink
                    var ev: [Int] = [], minR = 9.0, n = 0
                    HyperLabState.drillSink = { ev.append($0) }; HyperLabState.worldRSink = { minR = min(minR, $0); n += 1 }
                    sd.worldR = 0.6; sd.startDrill()
                    for _ in 0..<Int((HyperLabState.drillLen + 1.5) * 60) { sd.tickDrill(1.0 / 60) }
                    HyperLabState.drillSink = oldD; HyperLabState.worldRSink = oldW
                    check(ev == [0, 1, 2] && minR == 0.05 && sd.worldR == 0.6 && !sd.drillOn && sd.drillK == 0 && n > 100,
                          String(format: "ドリル：R 0.6 → いちばん小さく %.2f → 0.6 に戻る・知らせ %@・R が %d 回なめらかに変わる", minR, ev.map(String.init).joined(separator: "→"), n))
                }
                check(abs(s.uniR - 2) < 1e-9 && abs(s.uniBase - 10) < 1e-9 && abs(s.moveR - 2) < 1e-9 && low == 0.05 && got == 0.4,
                      String(format: "R の世界：宇宙 ×10 で R ＝ 0.2 なら半径 %.2f（進む角度 1/R）・R ＝ 0 は %.2f で止める・さんぽへ %.2f を知らせる", s.uniR, low, got))
            }
            check(FIXED.map(MapRenderer.poleAxis) == ["+w", "−w", "+x", "−x", "+y", "−y", "+z", "−z"], "極の札の軸：アナ極 +w・カタ極 −w・東極 +x・西極 −x・北極 +y・南極 −y・天極 +z・地極 −z")
            do {   // 2 重回転：X-Y と Z-W を同時に回す。傾きはそのままで、超球そのものが回る
                func spun(_ a: Double, _ b: Double, _ sec: Double) -> HyperLabState { let s = HyperLabState(); s.pitch = 0.6; s.roll = 0.3; s.rot2On = true; s.rot2XY = a; s.rot2ZW = b; for _ in 0..<Int(sec * 100) { s.tick(0.01) }; return s }
                let c = spun(30, 30, 1), ang = 30.0 * .pi / 180
                let moved = abs(c.yaw - ang) < 1e-9 && abs(c.zw - ang) < 1e-9 && c.pitch == 0.6 && c.roll == 0.3
                let pts: [SIMD4<Double>] = [[1, 0, 0, 0], [0, 0, 1, 0], [0.6, 0, 0.8, 0], [0.5, 0.5, 0.5, 0.5], [0.1, -0.7, 0.7, 0.1]].map { simd_normalize($0) }
                func arc(_ s: HyperLabState, _ p: SIMD4<Double>) -> Double {   // 傾きのない時の、回った前と後の角
                    let z = SIMD4<Double>(s.zw, s.yaw, 0, 0); return acos(max(-1, min(1, simd_dot(p, s.rot4(p, z)))))
                }
                let same = pts.allSatisfy { abs(arc(c, $0) - ang) < 1e-9 }                 // クリフォード回転：全部の点が同じ角
                let g = spun(30, 60, 1), noneFixed = pts.allSatisfy { arc(g, $0) > ang - 1e-9 }   // 動かない点がない（動く角は遅い方以上）
                let f = spun(30, 0, 1), fixed = arc(f, [0, 0, 1, 0]) < 1e-9 && abs(arc(f, [1, 0, 0, 0]) - ang) < 1e-9   // 片方が 0 なら、その面の円は動かない
                var rings = true                                                        // 2 つの円は形が動かず、円の上をすべるだけ
                for t in stride(from: 0.0, to: 6.28, by: 0.7) {
                    let q = HyperLabState(); q.pitch = 0.6; q.roll = 0.3
                    let a0 = c.rot4(SIMD4(cos(t), sin(t), 0, 0)), a1 = q.rot4(SIMD4(cos(t + ang), sin(t + ang), 0, 0))
                    let b0 = c.rot4(SIMD4(0, 0, cos(t), sin(t))), b1 = q.rot4(SIMD4(0, 0, cos(t + ang), sin(t + ang)))
                    rings = rings && simd_length(a0 - a1) < 1e-9 && simd_length(b0 - b1) < 1e-9
                }
                let x = HyperLabState(); x.rot2On = true; x.auto = true; let one = !x.rot2On; x.rot2On = true; let two = !x.auto; x.followOn = true; let three = !x.rot2On
                let o = HyperLabState(); o.pitch = 0.4; o.roll = -0.2; o.yaw = 0.7; o.rot2ZW = 0; o.rot2ZWOnly = true
                for _ in 0..<100 { o.tick(0.01) }
                let zwOnly = o.rot2On && abs(o.zw - ang) < 1e-9 && abs(o.yaw - 0.7) < 1e-9 && o.pitch == 0.4 && o.roll == -0.2
                o.rot2ZWOnly = false; let off = !o.rot2On; o.rot2Both = true; let back = o.rot2On && !o.rot2ZWOnly && o.rot2XY == 30
                let sw = HyperLabState(); sw.yaw = 0.3; sw.zw = 0.2; sw.pitch = 0.5; sw.rot2XY = 30; sw.rot2ZW = 60; sw.rot2Amp = 60; sw.rot2Swing = true; sw.rot2On = true
                var smooth = true, py = sw.yaw, pz = sw.zw
                for _ in 0..<300 { sw.tick(0.01); smooth = smooth && abs(sw.yaw - py) < 0.02 && abs(sw.zw - pz) < 0.02; py = sw.yaw; pz = sw.zw }   // 3 秒：飛ばずに動く
                let peak = abs(sw.yaw - (0.3 + .pi / 3)) < 1e-6 && abs(sw.zw - 0.2) < 1e-6 && sw.pitch == 0.5       // 面内は 1/4 往復で端、Z-W は半往復で真ん中
                for _ in 0..<900 { sw.tick(0.01) }
                let home = abs(sw.yaw - 0.3) < 1e-6 && abs(sw.zw - 0.2) < 1e-6                                   // 12 秒で 1 往復して元へ
                let hz = HyperLabState(); hz.rot2Swing = true; hz.rot2ZWOnly = true; hz.yaw = 0.7; for _ in 0..<50 { hz.tick(0.01) }
                let hand = abs(hz.yaw - 0.7) < 1e-12 && abs(hz.zw) > 0.05                                          // Z-W だけ：面内は手のまま
                check(smooth && peak && home && hand, "ゆらす（単振動）：飛ばずに動く・1/4 往復で端・1 往復で元へ・止めた面は手で動かせる")
                do {   // 2 重回転の面の組み合わせ 3 通り：2 つめ・3 つめは 物体の座標での回転（4 つの角度は そのまま）
                    var okP = true, okK = true, okS = true, okL = true
                    for pair in 1...2 {
                        let c = HyperLabState(); c.pitch = 0.6; c.roll = 0.3; c.yaw = 0.2; c.zw = -0.4; c.rot2Pair = pair; c.rot2XY = 30; c.rot2ZW = -50; c.rot2On = true
                        for _ in 0..<200 { c.tick(0.01) }
                        let base = HyperLabState(); base.pitch = 0.6; base.roll = 0.3; base.yaw = 0.2; base.zw = -0.4
                        let pa: (Int, Int) = HyperLabState.rot2PlaneA[pair], pb: (Int, Int) = HyperLabState.rot2PlaneB[pair]
                        let g: simd_double4x4 = HyperLabState.planeRot(pa.0, pa.1, 60.0 * .pi / 180) * HyperLabState.planeRot(pb.0, pb.1, -100.0 * .pi / 180)
                        for k in 0..<4 {
                            var e = SIMD4<Double>(0, 0, 0, 0); e[k] = 1
                            okP = okP && simd_length(c.rot4(e) - base.rot4(g * e)) < 1e-9
                        }
                        okK = okK && c.pitch == 0.6 && c.roll == 0.3 && c.yaw == 0.2 && c.zw == -0.4 && abs(c.extraR.determinant - 1) < 1e-9
                        // 左の 3D の球：W-Y（2 つめ）・W-X（3 つめ）の分だけ回る（2 秒で −100°）。z のまざる面は入らない。初期位置で元へ
                        let wantL: simd_double3x3 = pair == 1 ? HyperLabState.lRotWY(-100.0 * .pi / 180) : HyperLabState.lRotWX(-100.0 * .pi / 180)
                        var dL = 0.0
                        for i in 0..<3 { dL = max(dL, simd_length(c.rot2L[i] - wantL[i])) }
                        // 左の球の回転の向きが 4D と同じか：x・y・w の点を 4D の W 面の回転で回して z を落とした物と、左の回転をかけた物が同じ
                        let p4 = SIMD4<Double>(0.3, -0.5, 0, 0.7), gB: simd_double4x4 = HyperLabState.planeRot(pb.0, pb.1, -100.0 * .pi / 180)
                        let q4: SIMD4<Double> = gB * p4, q3: SIMD3<Double> = c.rot2L * SIMD3<Double>(p4.x, p4.y, p4.w)
                        c.reset()
                        okL = okL && dL < 1e-9 && simd_length(q3 - SIMD3<Double>(q4.x, q4.y, q4.w)) < 1e-9 && c.rot2L == matrix_identity_double3x3
                        let sw = HyperLabState(); sw.pitch = 0.5; sw.roll = -0.2; sw.rot2Pair = pair; sw.rot2XY = 30; sw.rot2ZW = 60; sw.rot2Amp = 60; sw.rot2Swing = true; sw.rot2On = true
                        for _ in 0..<300 { sw.tick(0.01) }
                        let hv = SIMD4<Double>(0.5, 0.5, 0.5, 0.5)                    // どの面にも乗っている点（3 秒で 1 つめの面は端の 60°、2 つめは真ん中）
                        let away: Bool = simd_length(sw.rot4(hv) - sw.rot4(hv, SIMD4<Double>(sw.zw, sw.yaw, sw.pitch, sw.roll))) > 0.3
                        for _ in 0..<900 { sw.tick(0.01) }
                        var home = true
                        for k in 0..<4 { var e = SIMD4<Double>(0, 0, 0, 0); e[k] = 1; home = home && simd_length(sw.rot4(e) - sw.rot4(e, SIMD4<Double>(sw.zw, sw.yaw, sw.pitch, sw.roll))) < 1e-6 }
                        okS = okS && away && home
                    }
                    let t = HyperLabState(); t.rot2PairSet(2, true); let t1: Bool = t.rot2On && t.rot2Pair == 2 && t.rot2PairGet(2) && !t.rot2PairGet(0)
                    t.rot2PairSet(0, false); let t2: Bool = t.rot2On
                    t.rot2PairSet(1, true); let t3: Bool = t.rot2Pair == 1 && t.rot2On
                    t.rot2PairSet(1, false); let t4: Bool = !t.rot2On
                    let z0 = HyperLabState(); z0.rot2Pair = 0; z0.rot2XY = 30; z0.rot2ZW = -50; z0.rot2On = true
                    for _ in 0..<100 { z0.tick(0.01) }
                    okL = okL && z0.rot2L == matrix_identity_double3x3                  // はじめの組（X-Y と W-Z）は 今まで通り角度で（左へ渡す分は無し）
                    let sw2 = HyperLabState(); sw2.rot2XY = 30; sw2.rot2ZW = -60          // 表示は 30 と 60（1 : 2）
                    sw2.rot2SwapSpeeds(); let s1: Bool = sw2.rot2XY == 60 && sw2.rot2ZW == -30
                    sw2.rot2SwapSpeeds(); let s2: Bool = sw2.rot2XY == 30 && sw2.rot2ZW == -60
                    check(s1 && s2, "2 重回転の速さの入れかえ：1 : 2（30 と 60）が 2 : 1（60 と 30）になり、もう一度で元へ")
                    check(okL, "2 重回転の左の 3D の球：X-Z と W-Y は W-Y の分、Y-Z と W-X は W-X の分だけ 左の球も回る（4D の回転と同じ向き）・はじめの組は今まで通り・初期位置で元へ")
                    check(okP && okK && okS && t1 && t2 && t3 && t4, "2 重回転の面の組み合わせ：X-Z と W-Y・Y-Z と W-X も、2 つの面を それぞれの速さで回した形になる（2 秒で 60° と −100°）・4 つの角度は そのまま・ゆらすは 12 秒で元へ・スイッチは 1 つだけ入る")
                }
                do {   // 連続回転：入れた面だけ、面ごとの速さで進む
                    let c = HyperLabState(); c.yaw = 0.7; c.contVX = 20; c.contVY = 13; c.contVZ = -8; c.contW = true
                    let x0: Double = c.wxDeg, y0: Double = c.wyDeg, z0: Double = c.wzDeg
                    for _ in 0..<100 { c.tick(0.01) }
                    let moved: Bool = abs(c.wxDeg - x0 - 20) < 1e-6 && abs(c.wyDeg - y0 - 13) < 1e-6 && abs(c.wzDeg - z0 + 8) < 1e-6 && c.yaw == 0.7
                    c.contSet(1, false)
                    let y1: Double = c.wyDeg
                    for _ in 0..<100 { c.tick(0.01) }
                    let one: Bool = abs(c.wyDeg - y1) < 1e-12 && abs(c.wxDeg - x0 - 40) < 1e-6
                    c.auto = true; let k1: Bool = !c.contAny
                    c.contSet(3, true); let k2: Bool = !c.auto && c.contOn == [false, false, false, true, false, false]
                    let w0: Double = c.yaw; for _ in 0..<100 { c.tick(0.01) }
                    let xy: Bool = abs(c.yaw - w0 - c.contVXY * .pi / 180) < 1e-9
                    c.rot2On = true; let k3: Bool = !c.contAny
                    c.contW = true; let k4: Bool = !c.rot2On
                    c.followOn = true; let k5: Bool = !c.contAny
                    let v = HyperLabState(); v.auto = true; v.contSet(5, true); let v0: Double = v.viewYaw
                    for _ in 0..<100 { v.tick(0.01) }
                    let k6: Bool = v.auto && abs(v.viewYaw - v0 - v.contVXZ * .pi / 180) < 1e-9          // X-Z は 3D のカメラ：4D 回転と取り合わない
                    let y = HyperLabState(); y.viewPitch = 1.4; y.contSet(4, true)
                    for _ in 0..<100 { y.tick(0.01) }
                    let k7: Bool = abs(y.viewPitch - 1.4 - y.contVYZ * .pi / 180) < 1e-9 && y.viewPitch > 1.5   // Y-Z：頭の上（±86°）をこえて進む
                    let ca: simd_double3x3 = HyperLabState.camAxes(0.7, .pi / 2 - 1e-4), cb: simd_double3x3 = HyperLabState.camAxes(0.7, .pi / 2 + 1e-4)
                    var gap = 0.0
                    for i in 0..<3 { gap = max(gap, simd_length(ca[i] - cb[i])) }
                    y.contSet(4, false)
                    let dragFree: Bool = abs(y.pitchDragged(0.3) - HyperLabState.norm(y.viewPitch + 0.3)) < 1e-12   // こえている間のドラッグは止めない
                    y.viewPitch = 1.4
                    let k8: Bool = gap < 1e-3 && dragFree && y.pitchDragged(0.3) == 1.5                            // こえる所で向きが飛ばない・ふだんのドラッグは ±1.5 で止まる
                    let t = HyperLabState(); t.auto = false; t.spin3D = false; t.rot2On = false; t.followKind = 0; t.contOn = HyperLabState.contNone
                    t.rotToggle(); let t1: Bool = t.auto && t.rotAny                                  // はじめては 4D 回転
                    t.rotToggle(); let t2: Bool = !t.rotAny
                    t.contSet(1, true); t.spin3D = true; t.rotToggle(); let t3: Bool = !t.rotAny       // 止める時に おぼえる
                    t.rotToggle(); let t4: Bool = t.contOn[1] && !t.contOn[0] && t.spin3D && !t.auto && !t.rot2On
                    check(t1 && t2 && t3 && t4, "回転ボタン：押すと入・切（はじめては 4D 回転）・切った時の組み合わせ（連続回転の面と 3D 回転）を おぼえて、次に押すと同じ物で回す")
                    check(moved && one && xy && k1 && k2 && k3 && k4 && k5 && k6 && k7 && k8, "連続回転：W-X・W-Y・W-Z が 面ごとの速さで進む（1 秒で 20°・13°・−8°、面内はそのまま）・切った面は止まる・X-Y も回せる・4D 回転、2 重回転、自分を追う（xyzw）とは ゆずり合う・X-Z は 3D のカメラを回して 4D 回転と いっしょに使える・Y-Z は頭の上をこえて進み、こえる所で向きが飛ばない（手のドラッグは ±86° のまま）")
                }
                check(zwOnly && off && back, "Z-W 回転だけ：Z-W だけが進み、前後・左右・面内はそのまま・2 重回転へ戻せる")
                check(moved && same && noneFixed && fixed && rings && one && two && three, "2 重回転：傾きはそのまま・同じ速さなら全部の点が同じ角・動かない点なし・片方 0 で円が止まる・2 つの円は形が動かない")
            }
            do {   // 視点切りかえ：左下の地図と同じ向き。Y 消失は w が上、X 消失は w が右、Z 消失は w が手前。回している角度は触らない
                let b = HyperLabState()
                func wAxis(_ n: String) -> SIMD4<Double> { let s = HyperLabState.shotList.first { $0.name == n }!; return b.rot4(SIMD4(0, 0, 0, 1), SIMD4(s.zw * .pi / 180, 0, s.pitch * .pi / 180, s.roll * .pi / 180)) }
                let want: [(String, SIMD4<Double>)] = [("W 消失", [0, 0, 0, 1]), ("W 消失・反転", [0, 0, 0, -1]), ("Y 消失", [0, 1, 0, 0]), ("Y 消失・反転", [0, -1, 0, 0]), ("X 消失", [1, 0, 0, 0]), ("X 消失・反転", [-1, 0, 0, 0]), ("Z 消失", [0, 0, 1, 0]), ("Z 消失・反転", [0, 0, -1, 0])]
                let axes = want.allSatisfy { simd_length(wAxis($0.0) - $0.1) < 1e-9 }
                let s = HyperLabState(); s.shotCurve = false; s.shotEvery = 0.5; s.shotEase = 0; s.shotCam = false; s.viewYaw = 0.2; s.viewPitch = 0.1; s.followOn = true; s.shotOn = true
                var seen: Set<String> = [], last = "", exact = !s.followOn, fam = true
                for _ in 0..<2000 {
                    s.tick(0.05)
                    if s.shotName != last {
                        if let e = HyperLabState.shotList.first(where: { $0.name == s.shotName }) {
                            for (a, b) in [(s.pitch, e.pitch), (s.roll, e.roll), (s.zw, e.zw)] { exact = exact && abs(HyperLabState.norm(a - b * .pi / 180)) < 1e-9 }
                        } else { exact = false }
                        fam = fam && s.shotName.first != last.first; last = s.shotName; seen.insert(last)
                    }
                }
                let camKept = abs(s.viewYaw - 0.2) < 1e-9 && abs(s.viewPitch - 0.1) < 1e-9
                let r = HyperLabState(); r.rot2On = true; r.rot2XY = 30; r.rot2ZW = 30; r.shotCurve = false; r.shotEvery = 0.4; r.shotEase = 0.1; r.shotOn = true
                var noZ = true; for _ in 0..<300 { r.tick(0.01); noZ = noZ && !r.shotName.hasPrefix("Z") }
                let turning = abs(r.yaw - .pi / 2) < 1e-9 && abs(r.zw - .pi / 2) < 1e-9
                // カーブ：飛ばずに流れて、間隔ごとに見え方をちょうど通る。3D 回転を入れている間は 3D のカメラに触らない
                let cv = HyperLabState(); cv.shotCurve = true; cv.shotCurveEvery = 1; cv.shotCam = true; cv.shotOn = true
                var flow = true, through = true, prev = [cv.pitch, cv.roll, cv.zw, cv.viewYaw], lastN = "", hits = 0
                for _ in 0..<1000 {
                    let before = cv.shotName; cv.tick(0.01)
                    let now = [cv.pitch, cv.roll, cv.zw, cv.viewYaw]
                    for k in 0..<4 { flow = flow && abs(HyperLabState.norm(now[k] - prev[k])) < 0.08 }; prev = now
                    if before != cv.shotName && !before.isEmpty, let e = HyperLabState.shotList.first(where: { "→ " + $0.name == before }) {   // 前の行き先をちょうど通った
                        hits += 1
                        for (a, b) in [(cv.pitch, e.pitch), (cv.roll, e.roll), (cv.zw, e.zw)] { through = through && abs(HyperLabState.norm(a - b * .pi / 180)) < 0.05 }
                    }
                    lastN = cv.shotName
                }
                let sp = HyperLabState(); sp.shotCurve = true; sp.spin3D = true; sp.shotOn = true; sp.viewYaw = 0
                for _ in 0..<100 { sp.tick(0.01) }
                let spinKept = abs(sp.viewYaw - 0.3) < 1e-9 && !lastN.isEmpty
                check(flow && through && hits >= 8 && spinKept, "視点切りかえ（カーブ）：飛ばずに流れる・間隔ごとに見え方を通る・3D 回転はそのまま")
                check(axes && exact && fam && seen.count >= 8 && camKept && noZ && turning, "視点切りかえ：地図と同じ向き・同じ軸は続かない・回している X-Y と Z-W はそのまま進む（Z-W 回転中は Z 消失なし）")
            }
            let g1 = HyperLabRenderer.arrowGap(ecd: 1, showK: 1, m0: 1), g2 = HyperLabRenderer.arrowGap(ecd: 3.4, showK: 3.4, m0: 1)
            check(abs(g1 - g2) < 1e-9, "矢印の間隔：ショーカメラが引いても広がらない")
            var z = 0.0, z35 = 0.0
            for i in 0..<42 { z = HyperLabRenderer.soundFollow(z, to: 1, dt); if i == 20 { z35 = z } }
            check(z35 > 0.5 && z35 < 0.9 && z > 0.95 && z < 1, String(format: "音のリゾルブ：ぱっと切りかえても 0.35 秒で %.2f、0.7 秒で %.2f と徐々に変わる", z35, z))
        }
        // 動画の時間のならし：走っている間に 0.2 秒止まっても、動画では止まらない
        do {
            func d(_ t: Double) -> Double { t < 5 ? t : t < 5.2 ? 5 : t - 0.2 }
            func s(_ t: Double) -> Double { d(VideoExport.smoothTime(t, t0: 0, t1: 10, d)) }
            var low = 9.0, raw = 9.0
            for i in 0..<120 { let t = 4.4 + Double(i) / 60; low = min(low, (s(t + 1.0 / 60) - s(t)) * 60); raw = min(raw, (d(t + 1.0 / 60) - d(t)) * 60) }
            check(raw < 0.01 && low > 0.45 && abs(VideoExport.smoothTime(2, t0: 0, t1: 10, d) - 2) < 1e-3, String(format: "動画の時間のならし：0.2 秒止まった所でも、いちばん遅くて %.2f 倍で進む。ふつうの所の時刻は変わらない", low))
        }
        // 地図の窓：ダイブの入り口（ズームがまだ小さい）から地図の見え方。ふつうの超球の絵にならない
        do {
            let s0 = HyperLabState()
            if let ov = HyperLabRenderer(side: .right, state: s0, view: nil) {
                ov.overview = true; ov.clockOverride = 100
                s0.diveOn = true; s0.diveT = 0
                let enter = ov.ovLive
                s0.diveOn = false; s0.diveT = 0.05
                let leave = ov.ovLive
                s0.diveT = 0; ov.clockOverride = 200
                check(enter && leave && !ov.ovLive, "地図の窓：ダイブに入った瞬間から出るまで地図の見え方（全部の窓が同じ絵にならない）")
            }
        }
        // 先に描く道：反対側の 2 点の道は、走り直すたびに大円が変わる。線はいつも今の道に重なり、素通りの入りが終わると入りの切れ端が消える
        do {
            let rt = CustomRoute(name: "確かめ", pts: [0, 1].map { RoutePoint(p: RouteStore.poles[$0].1, name: RouteStore.poles[$0].0) })
            func off(_ rail: [V4]) -> Double {
                var worst = 0.0
                r.planCache = (-1, []); for q in r.plannedPath(ahead: 2.0) { worst = max(worst, rail.map { simd_distance($0, q) }.min() ?? 9) }
                return worst
            }
            r.set = .plain; r.resetNorth(); r.startCustom(rt, flow: true)
            let g0 = r.railGen, r1 = r.railPath()
            r.cam.w.f = V4(0, 1, 0, 0); r.cam.w.r = V4(1, 0, 0, 0); r.cam.w.u = V4(0, 0, 1, 0); r.cam.az = 0; r.cam.el = 0
            r.cam.w.p = nrm(V4(0.6, 0, 0, 0.8)); orthoFrame(&r.cam.w)
            r.startCustom(rt, flow: true)
            let g1 = r.railGen, r2 = r.railPath(), o2 = off(r2), entering = r.cr.flowIn != nil
            var n = 0
            while r.cr.flowIn != nil && n < 2000 { r.crStep(0.02); n += 1 }
            r.crStep(0.02)
            let r3 = r.railPath(), o3 = off(r3)
            let stub = r3.map { acos(max(-1, min(1, dot4($0, r2[0])))) }.min() ?? 0
            let g2 = r.railGen
            _ = r.railPath(); let g3 = r.railGen
            check(r1.count > 100 && g0 + 1 <= g1 && o2 < 0.03 && entering && o3 < 0.03 && stub > 0.2 && g2 > g1 && g3 == g2,
                  String(format: "先に描く道：走り直すと作り直して今の道に重なる（ずれ %.4f）。入りが終わると切れ端が消え（%.2f 離れる）今の道のまま（ずれ %.4f）、毎コマは作らない", o2, stub, o3))
            r.pathMode = .none
        }
        // 予定の道：先の道を作っても、今の状態は変わらない（言葉も出ない）。そのあと実際に歩いた道は、予定の道に重なる
        do {
            let rt = CustomRoute(name: "確かめ", pts: [0, 2, 6].map { RoutePoint(p: RouteStore.poles[$0].1, name: RouteStore.poles[$0].0) })
            for (label, start) in [("自分の道（3 点の巡回）", { r.set = .plain; r.resetNorth(); r.startCustom(rt) }), ("螺旋", { r.set = .plain; r.startPath(.spiral) }), ("極めぐり", { r.set = .plain; r.startPath(.tour) })] as [(String, () -> Void)] {
                start()
                func adv(_ h: Double) { if r.pathMode == .custom { r.crStep(h) } else if r.pathMode.isTurn { r.turnStep(h) } else { r.pathStep(h) } }
                for _ in 0..<40 { adv(0.02) }
                let saySaved = r.say; var said = 0; r.say = { _ in said += 1 }
                let p0 = r.cam.w.p, n0 = r.journey.trail.count, m0 = r.pathMode
                r.planCache = (-1, []); let plan = r.plannedPath(ahead: 2.0)
                let same = simd_distance(r.cam.w.p, p0) < 1e-12 && r.journey.trail.count == n0 && r.pathMode == m0 && said == 0
                var worst = 0.0
                for _ in 0..<90 { adv(0.02); let q = r.cam.w.p; worst = max(worst, plan.map { simd_distance($0, q) }.min() ?? 9) }
                r.say = saySaved
                check(same && plan.count > 50 && worst < 0.03,
                      String(format: "予定の道・%@：作っても今の所・跡・道は変わらず言葉も出ない、点 %d 個、そのあと 1.8 歩いた所は予定の道から最大 %.4f", label, plan.count, worst))
            }
            r.pathMode = .none
        }
        // ランダムな点の道：点は長さ 1 で S³ に一様（平均はほぼ 0、各成分の 2 乗の平均はほぼ 1/4）。8 点の巡回で、全部の点のそばを通る
        do {
            let qs = (0..<20000).map { _ in RouteStore.randomPoint() }
            let unit = qs.allSatisfy { abs($0.map { $0 * $0 }.reduce(0, +) - 1) < 1e-9 }
            var mean = [Double](repeating: 0, count: 4), sq = [Double](repeating: 0, count: 4)
            for q in qs { for a in 0..<4 { mean[a] += q[a]; sq[a] += q[a] * q[a] } }
            for a in 0..<4 { mean[a] /= Double(qs.count); sq[a] /= Double(qs.count) }
            let pts = (0..<8).map { _ in RouteStore.randomPoint() }
            let rt = CustomRoute(name: "確かめ", pts: pts.enumerated().map { RoutePoint(p: $1, name: "ランダム \(RouteStore.nums[$0])") })
            r.set = .plain; r.set.routeFlow = true; r.resetNorth(); r.startCustom(rt)   // 素通り：全部の点をちょうど通る（目印のチェックが付く）
            var best = [Double](repeating: 9, count: pts.count)
            let pv = pts.map { V4($0[0], $0[1], $0[2], $0[3]) }
            for _ in 0..<12000 where r.pathMode == .custom {
                r.crStep(0.01)
                for k in pv.indices { let c = max(-1.0, min(1.0, dot4(r.cam.w.p, pv[k]))); best[k] = min(best[k], acos(c)) }
            }
            r.pathMode = .none
            let mMax = mean.map { abs($0) }.max() ?? 9, sMin = sq.min() ?? 0, sMax = sq.max() ?? 9, far = best.max() ?? 9
            let okR = unit && mMax < 0.02 && abs(sMin - 0.25) < 0.01 && abs(sMax - 0.25) < 0.01 && far < 0.02
            // 道の点のチェックポイント：素通りで歩くと、全部の点にチェックが付いて（光とチリンの記録 hitPulse も）、全部通ると 1 周。道をやめるとおしまい
            do {
                r.set = .plain; r.set.routeFlow = true; r.resetNorth(); r.journey = Journey(); Journey.hitPulse = []
                r.startCustom(rt)
                let n0 = r.journey.routePts.count
                var maxHit = 0, pulses = 0, said: [String] = []
                let sv = r.say; r.say = { said.append($0) }
                for _ in 0..<12000 where r.pathMode == .custom && r.journey.lap < 2 {
                    r.crStep(0.01); maxHit = max(maxHit, r.journey.routeHit.count)
                    pulses = max(pulses, Journey.hitPulse.filter { $0.pole == -1 }.count)
                }
                let lapped = r.journey.lap >= 2
                r.pathMode = .none
                let cleared = r.journey.routePts.isEmpty
                r.say = sv
                let okC = n0 == pts.count && lapped && maxHit == pts.count - 1 && pulses >= 1 && cleared && said.contains { $0.contains("周目へ") }
                check(okC, "道の点のチェックポイント：\(n0) 点。素通りで歩くと 1 つずつチェックが付き（光の記録あり）、全部通って 2 周目へ。道をやめるとチェックポイントもおしまい")
            }
            // 出発の速さ：決まった道・自分の道を歩き始めると、その速さから。設定を書き出して読み戻しても同じ
            do {
                r.set = .plain; r.set.routeStart = 3.5; r.resetNorth(); r.startPath(.spiral); let s1 = r.pathSpeed
                r.startCustom(rt); let s2 = r.pathSpeed; r.pathMode = .none
                var st2 = Settings(); st2.load(["routeStart": 3.5]); let s3 = st2.routeStart
                r.set = .plain
                check(abs(s1 - 3.5) < 1e-9 && abs(s2 - 3.5) < 1e-9 && abs(s3 - 3.5) < 1e-9, String(format: "出発の速さ ×3.5：螺旋も自分の道も ×%.1f・×%.1f から歩き出す。設定から読み戻して ×%.1f", s1, s2, s3))
            }
            // 極めぐり「極を踏む」：8 つの極を全部ちょうど通る（いちばん近い所 0.01 以内）、止まらずにループ（2 周目も同じ）
            do {
                r.set = .plain; r.set.tourFlow = true; r.journey = Journey(); r.startPath(.tour)
                let tf = r.tourActive && r.pathMode == .custom
                var best = [Double](repeating: 9, count: 8)
                for _ in 0..<1800 where r.pathMode == .custom {
                    r.crStep(0.01)
                    for k in 0..<8 { let q = RouteStore.poles[k].1; best[k] = min(best[k], acos(max(-1, min(1, dot4(r.cam.w.p, V4(q[0], q[1], q[2], q[3])))))) }
                }
                let still = r.pathMode == .custom, far2 = best.max() ?? 9, laps = r.journey.lap, ph = r.journey.polesHit.count
                r.pathMode = .none; r.set = .plain
                check(tf && still && far2 < 0.01 && laps >= 2, String(format: "極めぐり・極を踏む：8 つの極を全部通る（いちばん遠い極まで %.4f）、チェックが付いて %d 周目（今の周の極 %d）、止まらずに巡回", far2, laps, ph))
            }
            // 極めぐり「ショー」：寄り道しながら 8 つの極を全部ちょうど通り、極のチェックで周回する（寄り道の点はチェックポイントにしない）
            do {
                r.set = .plain; r.set.tourShow = true; r.journey = Journey(); r.startPath(.tour)
                let n0 = r.cr.pts.count, rp = r.journey.routePts.count
                var best = [Double](repeating: 9, count: 8), maxTurn = 0.0, prevD: V4? = nil, prevP = r.cam.w.p
                for _ in 0..<3200 where r.pathMode == .custom {
                    r.crStep(0.01); let p = r.cam.w.p
                    for k in 0..<8 { let q = RouteStore.poles[k].1; best[k] = min(best[k], acos(max(-1, min(1, dot4(p, V4(q[0], q[1], q[2], q[3])))))) }
                    let d = p - prevP; if simd_length(d) > 1e-9 { let dn = simd_normalize(d); if let pd = prevD { maxTurn = max(maxTurn, acos(max(-1, min(1, dot4(pd, dn))))) }; prevD = dn }; prevP = p
                }
                let far3 = best.max() ?? 9, laps = r.journey.lap
                r.pathMode = .none; r.set = .plain
                check(n0 == 16 && rp == 0 && far3 < 0.01 && laps >= 2, String(format: "極めぐり・ショー：16 点（極 8 ＋ 寄り道 8、寄り道はチェックポイントにしない）、8 つの極を全部通る（いちばん遠い極まで %.4f）、%d 周目へ。1 歩（0.01）の向きの変わり 最大 %.1f°", far3, laps, maxTurn * 180 / .pi))
            }
            check(okR, String(format: "ランダムな点：長さ 1・一様（平均 最大 %.3f、2 乗の平均 %.3f〜%.3f）、8 点を素通りで巡回すると全部の点を通る（いちばん遠い点まで %.3f）", mMax, sMin, sMax, far))
        }
        // 飛び回る道：その場で点を選んで終わりなく歩く。同じ乱数なら同じ道（予定の道と本当の道がそろう）・なめらか（折れない）・遠くまで行く・目印は 6 つまで
        do {
            r.set = .plain; r.journey = Journey(); r.resetNorth(); r.startRoam(seed: 12345)
            let s0 = (r.cam, r.journey, r.cr)
            var ps: [V4] = [r.cam.w.p]
            for _ in 0..<3000 where r.pathMode == .custom { r.crStep(0.01); ps.append(r.cam.w.p) }
            let A = r.cam.w.p, still = r.pathMode == .custom && r.cr.roam, nMarks = r.journey.routePts.count
            (r.cam, r.journey, r.cr) = s0
            for _ in 0..<3000 where r.pathMode == .custom { r.crStep(0.01) }
            let same = simd_distance(A, r.cam.w.p)
            var maxStep = 0.0, maxBend = 0.0, far = 0.0, maxNorm = 0.0
            for k in 1..<ps.count {
                maxStep = max(maxStep, acos(max(-1, min(1, dot4(ps[k - 1], ps[k])))))
                far = max(far, acos(max(-1, min(1, dot4(ps[0], ps[k])))))
                maxNorm = max(maxNorm, abs(simd_length(ps[k]) - 1))
                if k >= 2 { let d1 = ps[k - 1] - ps[k - 2], d2 = ps[k] - ps[k - 1]; if simd_length(d1) > 1e-9 && simd_length(d2) > 1e-9 { maxBend = max(maxBend, acos(max(-1, min(1, dot4(simd_normalize(d1), simd_normalize(d2)))))) } }
            }
            r.pathMode = .none; r.cr = CRWalk(); r.set = .plain; r.journey = Journey()
            check(still && same < 1e-9 && maxStep < 0.0125 && maxBend < 0.15 && far > 1.5 && maxNorm < 1e-6 && nMarks <= 6 && nMarks >= 2,
                  String(format: "飛び回る道：30 歩いても続く・同じ乱数で同じ道（ずれ %.1e）・1 歩 %.4f まで・折れ %.3f まで・最も遠く %.2f・目印 %d", same, maxStep, maxBend, far, nMarks))
        }
        // 自分の道：1 点は行って止まる、2 点は往復、3 点以上は巡回（どの点のそばも通る・ほかの極には寄らない）
        do {
            func route(_ ks: [Int]) -> CustomRoute { CustomRoute(name: "確かめ", pts: ks.map { RoutePoint(p: RouteStore.poles[$0].1, name: RouteStore.poles[$0].0) }) }
            func near(_ p: V4, _ k: Int) -> Bool { let q = RouteStore.poles[k].1; return acos(max(-1, min(1, dot4(p, V4(q[0], q[1], q[2], q[3]))))) < 0.12 }
            r.set = .plain; r.set.routeSmart = false; r.resetNorth(); r.startCustom(route([2]))                         // 東極へ
            var steps = 0; while r.pathMode == .custom && steps < 2000 { r.crStep(0.01); steps += 1 }
            check(r.pathMode == .none && near(r.cam.w.p, 2), "自分の道・1 点：アナ極から東極へ行って止まる（\(steps) 歩、π/2 ＝ 157 歩ほど）")
            for (ks, label) in [([2, 4], "2 点（東極 ⇄ 北極の往復）"), ([0, 2, 6], "3 点（アナ極 → 東極 → 天極 → アナ極）"), ([2, 3, 6, 1], "4 点（東極 → 西極（反対側）→ 天極 → カタ極）")] {
                r.set = .plain; r.set.routeSmart = false; r.resetNorth(); r.startCustom(route(ks))
                var visits: [Int] = [], strayOK = true, maxStep = 0.0, prev = r.cam.w.p
                for _ in 0..<6000 {
                    r.crStep(0.01); let p = r.cam.w.p
                    maxStep = max(maxStep, acos(max(-1, min(1, dot4(p, prev))))); prev = p
                    if let k = ks.first(where: { near(p, $0) }), visits.last != k { visits.append(k) }
                    if (0..<8).contains(where: { !ks.contains($0) && $0 != 0 && near(p, $0) }) { strayOK = false }
                }
                r.pathMode = .none
                // 決まった順に巡っているか（はじめのアナ極は出発点なので数えない）
                let seq = visits.filter { ks.contains($0) }, n = ks.count
                let ordered = seq.count >= n * 2 && zip(seq, seq.dropFirst()).allSatisfy { a, b in ks.firstIndex(of: b) == (ks.firstIndex(of: a)! + 1) % n }
                check(ordered && strayOK && maxStep < 0.05, "自分の道・\(label)：決まった順に何周も、ほかの極には寄らない、とびなし（通った順 \(seq.prefix(8).map { RouteStore.poles[$0].0 }.joined(separator: "→"))…）")
            }
            // おまかせ：天 ⇄ 地はまっすぐ 1 本の大円を回り続ける・東 ⇄ 北は引き返さずにループ（西・南も通る）・引き返す所も止まらずに電球の形で回る
            do {
                r.set = .plain; r.set.routeSmart = true; r.resetNorth(); r.startCustom(route([6, 7]))
                var plane: (V4, V4)? = nil, off = 0.0, seen: [Int] = []
                for _ in 0..<4000 {
                    r.crStep(0.01); let p = r.cam.w.p
                    if let k = [6, 7].first(where: { near(p, $0) }), seen.last != k { seen.append(k) }
                    if plane == nil && seen.count >= 2 { plane = (p, r.cam.w.f) }   // 天に着いて地へ向かい始めた後
                    if let (a, b) = plane { let q = a * dot4(p, a) + b * dot4(p, b); off = max(off, simd_length(p - q)) }
                }
                r.pathMode = .none
                check(seen.count >= 5 && off < 1e-3, "自分の道・おまかせ・天極 ⇄ 地極：まっすぐ 1 本の大円をぐるっと回り続ける（大円からのずれ \(String(format: "%.1e", off))、通った順 \(seen.prefix(6).map { RouteStore.poles[$0].0 }.joined(separator: "→"))…）")
            }
            do {
                r.set = .plain; r.set.routeSmart = true; r.resetNorth(); r.startCustom(route([2, 4]))
                var seen: [Int] = [], still = 0, prev = r.cam.w.p
                for _ in 0..<5000 {
                    r.crStep(0.01); let p = r.cam.w.p
                    if dot4(p, prev) > cos(1e-7) { still += 1 }; prev = p
                    if let k = [2, 3, 4, 5].first(where: { near(p, $0) }), seen.last != k { seen.append(k) }
                }
                r.pathMode = .none
                let loop = seen.drop(while: { $0 != 2 }).prefix(8).elementsEqual([2, 4, 3, 5, 2, 4, 3, 5])
                check(loop && still == 0, "自分の道・おまかせ・東極 ⇄ 北極：引き返さずに、東→北→西→南とループ（止まる歩 \(still)、通った順 \(seen.prefix(8).map { RouteStore.poles[$0].0 }.joined(separator: "→"))…）")
            }
            do {
                let back = nrm(V4(1, 0.3, 0, 0))
                r.set = .plain; r.set.routeSmart = true; r.set.turnSharp = false; r.resetNorth()
                r.startCustom(CustomRoute(name: "確かめ", pts: [RoutePoint(p: [1, 0, 0, 0], name: "東極"), RoutePoint(p: [0, 1, 0, 0], name: "北極"), RoutePoint(p: [back.x, back.y, back.z, back.w], name: "東の近く")]))
                var still = 0, prev = r.cam.w.p, prevF = r.cam.w.f, maxTurn = 0.0, nearBack = 0, nearN = 0, prevNearN = false
                for i in 0..<5000 {
                    r.crStep(0.01); let p = r.cam.w.p, f = r.cam.w.f
                    if dot4(p, prev) > cos(1e-7) { still += 1 }
                    let ft = nrm(prevF - p * dot4(prevF, p)); if i > 0 { maxTurn = max(maxTurn, acos(max(-1, min(1, dot4(ft, f))))) }
                    prev = p; prevF = f
                    if acos(max(-1, min(1, dot4(p, back)))) < 0.01 { nearBack += 1 }
                    let n = near(p, 4); if n && !prevNearN { nearN += 1 }; prevNearN = n
                }
                r.pathMode = .none
                check(still == 0 && maxTurn < 0.12 && nearBack > 0 && nearN >= 2, String(format: "自分の道・おまかせ・スムーズ：北極で引き返す所を、止まらずにぐるっと電球の形で回る（止まる歩 %d、1 歩の向きの変わり 最大 %.3f）", still, maxTurn))
            }
            // セットの道：道の切れ目と最後の場所で周が進み、チャイムが鳴って、跡が消える
            do {
                var rt = route([0, 2, 6, 1, 3, 5]); rt.name = "確かめのセット"; rt.flow = true; rt.breaks = [2, 5]
                r.set = .plain; r.resetNorth(); r.startCustom(rt)
                let keep = Journey.hitPulse; Journey.hitPulse = []
                let lap0 = r.journey.lap
                for _ in 0..<4000 where r.journey.lap < lap0 + 2 { r.crStep(0.01); r.journey.trail.append(r.cam.w.p) }   // 跡は消えた所の 1 点と、ここで足す 1 点
                let bells = Journey.hitPulse.filter { $0.pole == -1 }.count, tn = r.journey.trail.count
                Journey.hitPulse = keep; r.pathMode = .none
                check(r.journey.lap == lap0 + 2 && bells == 2 && tn == 2, "セットの道：切れ目で周が進み、チャイムが鳴って跡が消える（周 \(r.journey.lap - lap0)・チャイム \(bells)・跡 \(tn)）")
            }
            // パネルで光らせる「今向かっている点」：続けて同じ点（③＝②）があっても、道の番号どおり ②→④→①→… と変わる（① のアナ極から出る）
            do {
                var rt = route([0, 2, 2, 6]); rt.name = "確かめ"
                r.set = .plain; r.set.routeSmart = true; r.resetNorth(); r.startCustom(rt)
                var seq: [Int] = []
                for _ in 0..<3000 { r.crStep(0.01); let h = r.cr.src[r.cr.heading]; if seq.last != h { seq.append(h) } }
                r.pathMode = .none
                check(r.cr.routeID == rt.id && Array(seq.prefix(7)) == [1, 3, 0, 1, 3, 0, 1], "自分の道：パネルで光らせる「今向かっている点」が、道の番号どおりに変わる（① のアナ極から出るので ② から、\(seq.prefix(7).map { RouteStore.nums[$0] }.joined(separator: "→"))…、続けて同じ ③ は飛ばす）")
            }
            // 素通り：全部の点をちょうど通り、止まらず、曲がりは滑らか（きつい角も手前からならす）。天 ⇄ 地は 1 本の大円
            let flowCases: [(String, [[Double]])] = [("3 点（アナ・東・天、どこも 90°）", [RouteStore.poles[0].1, RouteStore.poles[2].1, RouteStore.poles[6].1]),
                                 ("3 点（東・北・東の近く、北で引き返す）", [[1, 0, 0, 0], [0, 1, 0, 0], [1 / 1.044, 0.3 / 1.044, 0, 0]]),
                                 ("5 点（アナ・東・天・(½,½,½,½)・西）", [RouteStore.poles[0].1, RouteStore.poles[2].1, RouteStore.poles[6].1, [0.5, 0.5, 0.5, 0.5], RouteStore.poles[3].1])]
            for (label, pts) in flowCases {
                r.set = .plain; r.set.routeFlow = true; r.resetNorth(); r.cam.az = 40
                r.startCustom(CustomRoute(name: "確かめ", pts: pts.enumerated().map { RoutePoint(p: $0.element, name: "点\($0.offset + 1)") }))
                let V = pts.map { nrm(V4($0[0], $0[1], $0[2], $0[3])) }
                var best = Array(repeating: 9.0, count: V.count), still = 0, prev = r.cam.w.p, prevF = r.cam.w.f, maxTurn = 0.0, order: [Int] = []
                for i in 0..<4000 {
                    r.crStep(0.01); let p = r.cam.w.p, f = r.cam.w.f
                    if dot4(p, prev) > cos(1e-7) { still += 1 }
                    if i > 0 { let ft = nrm(prevF - p * dot4(prevF, p)); maxTurn = max(maxTurn, acos(max(-1, min(1, dot4(ft, f))))) }
                    prev = p; prevF = f
                    for (k, v) in V.enumerated() { let d = acos(max(-1, min(1, dot4(p, v)))); best[k] = min(best[k], d); if d < 0.01, order.last != k { order.append(k) } }
                }
                r.pathMode = .none
                let n = V.count, cyc = order.count >= n * 2 && zip(order, order.dropFirst()).allSatisfy { ($0 + 1) % n == $1 }
                // とがり（1 歩で大きく向きが変わる所）がないこと。引き返す点のある道は、短い間で 180° 回るので少しきつめまで
                check(still == 0 && best.allSatisfy { $0 < 0.006 } && cyc && maxTurn < (label.contains("引き返す") ? 0.3 : 0.08),
                      String(format: "自分の道・素通り・%@：全部の点を通る（いちばん近い所 最大 %.4f）・順に巡回・止まらない・1 歩（0.01）の向きの変わり 最大 %.3f（%.1f°）", label, best.max()!, maxTurn, maxTurn / d2r))
            }
            do {
                r.set = .plain; r.set.routeFlow = true; r.resetNorth(); r.startCustom(route([6, 7]))
                var off = 0.0, plane: (V4, V4)? = nil, seen: [Int] = [], onLoop = 0
                for _ in 0..<3000 {
                    r.crStep(0.01); let p = r.cam.w.p
                    if let k = [6, 7].first(where: { near(p, $0) }), seen.last != k { seen.append(k) }
                    if r.cr.flowIn == nil { onLoop += 1 }
                    if plane == nil && onLoop == 10 { plane = (p, r.cam.w.f) }       // 入りの曲線から大円に乗って少し進んでから、大円の面を決める
                    if let (a, b) = plane { off = max(off, simd_length(p - (a * dot4(p, a) + b * dot4(p, b)))) }
                }
                r.pathMode = .none
                check(seen.count >= 4 && off < 1e-3, "自分の道・素通り・天極 ⇄ 地極：1 本の大円をぐるっと（ずれ \(String(format: "%.1e", off))）")
            }
            // 同期（Supabase）：書き出した状態を当て直すと元どおり・ほかの種類の端末の画面の構成は分けて残す・今いる所も戻る
            do {
                r.set = .plain; r.resetNorth(); r.cam.walk([0, 0, 1], 0.7); r.cam.az = 33
                let core0 = NativeSync.json(NativeSync.commonCore(r)), pos0 = NativeSync.position(r)
                var d = NativeSync.commonCore(r); d["pos"] = pos0
                r.set.fov = 61; r.set.space.toggle(); r.set.shellN = 5; r.resetNorth()            // 変えてから
                NativeSync.applyCommon(r, d, true)                                                 // 当て直す
                let back = NativeSync.json(NativeSync.commonCore(r)) == core0
                let posBack = simd_length(r.cam.w.p - V4((pos0["p"] as! [Double])[0], (pos0["p"] as! [Double])[1], (pos0["p"] as! [Double])[2], (pos0["p"] as! [Double])[3])) < 1e-9
                let (own, fo) = NativeSync.split(["set": [:], "ui_mac": ["a": 1], "ui_ios": ["b": 2], "pos": [:]] as [String: Any])
                let other = NativeSync.platform == "mac" ? "ui_ios" : "ui_mac"
                let splitOK = own.keys.sorted() == ["set", "ui_" + NativeSync.platform].sorted() && fo.keys.sorted() == [other]
                let noScale = (NativeSync.commonCore(r)["set"] as? [String: Any])?["scale"] == nil
                check(back && posBack && splitOK && noScale, "同期：書き出した状態を当て直すと元どおり（設定・道・キー）・今いる所も戻る・ほかの種類の端末の画面の構成は分けて残す・描く細かさはそろえない")
            }
            // 座標の入れ方（ウェブ版と同じ）
            var c = CoordInput(); c.fix(); c.set(3, 0.5)
            let share = c.v[0...2].allSatisfy { abs($0 - 0.5) < 1e-9 }
            c.set(0, 0.8); c.set(1, 0.8)                                                    // 0.8 と 0.8 は入りきらない：新しい y はそのまま、前の x が残りの幅に縮む
            let pri = abs(c.v[1] - 0.8) < 1e-9 && abs(c.v[0] - 0.6) < 1e-9 && abs(c.v.map { $0 * $0 }.reduce(0, +) - 1) < 1e-9
            let parsed = ["1", "5", "34", "-5", "０．３", "0.25", "2", "35", "-999", "-1", "１２３４"].map { CoordInput.parse($0) ?? .nan }
            let literal = ["2", "35", "-999", "0.5"].map { CoordInput.parse($0, simple: false) ?? .nan }
            check(share && pri && parsed == [1, 0.5, 0.34, -0.5, 0.3, 0.25, 0.2, 0.35, -0.999, -1, 0.1234] && literal == [2, 35, -999, 0.5] && CustomRoutePanel.num(-0.999) == "-0.999" && CustomRoutePanel.num(0.5) == "0.5",
                  "座標の入れ方：w ＝ 0.5 なら残りを 0.5 ずつ分け合う・最後に入れた数を優先・簡易入力（n 桁 → 1/10ⁿ）2 → 0.2、35 → 0.35、-999 → −0.999、1・−1 はそのまま、全角も（\(parsed)）・簡易入力オフは書いたとおり（\(literal)）・欄の表示 −0.999")
        }
        // 超立方体・二十四胞体の辺めぐり：となりどうし（60°）だけを進み、全部の辺を 1 回ずつ通って、最初の頂点へ戻る
        for (name, V, T, E) in [("超立方体", TurnGeo.cubeVerts, TurnGeo.cubeTour, 32), ("二十四胞体", TurnGeo.cell24Verts, TurnGeo.cell24Tour, 96)] {
            var edges = Set<String>(), adjOK = true
            for i in 0..<T.count {
                let a = T[i], b = T[(i + 1) % T.count], d = zip(a, b).map(*).reduce(0, +)
                if abs(d - 0.5) > 1e-9 { adjOK = false }
                let ia = V.firstIndex(of: a)!, ib = V.firstIndex(of: b)!; edges.insert("\(min(ia, ib))-\(max(ia, ib))")
            }
            check(adjOK && T.count == E && edges.count == E && V.count == (E == 32 ? 16 : 24), "\(name)の辺めぐり：\(V.count) 頂点・\(T.count) 本の辺を、となりどうし（60°）だけで、どれも 1 回ずつ（ちがう辺 \(edges.count) 本）")
            // 歩いて 1 周したら、全部の頂点のそば（0.15 以内）を通る
            r.set = .plain; r.startPath(E == 32 ? .cube : .cell24)
            var near = Array(repeating: false, count: V.count)
            for _ in 0..<Int(Double(E) * Double.pi / 3 / 0.01 * 1.05) {
                r.turnStep(0.01); let p = r.cam.w.p
                for (k, v) in V.enumerated() where !near[k] { let d: Double = dot4(p, V4(v[0], v[1], v[2], v[3])); if acos(max(-1, min(1, d))) < 0.15 { near[k] = true } }
            }
            r.pathMode = .none
            check(near.allSatisfy { $0 }, "\(name)の辺めぐりを 1 周歩くと、全部の頂点のそば（0.15 以内）を通る（\(near.filter { $0 }.count)／\(V.count)）")
        }
        for (mode, st) in [("tour", "smooth"), ("tour", "sharp"), ("half", "smooth"), ("half", "sharp")] {
            guard let d = try? Data(contentsOf: refsDir().appendingPathComponent("turn_\(mode)_\(st).json")), let web = try? JSONSerialization.jsonObject(with: d) as? [[Double]] else { print("  ？ turn_\(mode)_\(st).json が無い"); continue }
            r.set = .plain; r.set.turnSharp = st == "sharp"; r.startPath(mode == "half" ? .half : .tour)
            var worst = 0.0, k = 0
            for i in 1...4000 {
                r.turnStep(0.005)
                if i % 40 == 0, k < web.count {
                    let p = r.cam.w.p, q = r.journey.w2.p, f = r.cam.w.f, m = [p.x, p.y, p.z, p.w, q.x, q.y, q.z, f.x, f.y, f.z, f.w]
                    worst = max(worst, zip(m, web[k]).map { abs($0 - $1) }.max()!); k += 1
                }
            }
            r.pathMode = .none
            check(k == web.count && worst < 1e-9, String(format: "%@（%@）：ウェブ版と同じ道（20 進む間、S³・S² の点と体の前のずれ最大 %.1e）", mode == "half" ? "半周 180° のターン" : "極めぐり", st == "sharp" ? "直角" : "スムーズ", worst))
        }
        r.set = .plain; r.resetNorth()
        // 網目の傾き・自転：ウェブ版の gridM（傾き 40°・向き 30°・自転 0.5）と同じ行列
        do {
            r.set.gridTilt = 40; r.set.gridAz = 30; r.gridSpinAng = 0.5
            let web: [[Double]] = [[0.3424877429258024, -0.7568488703636205, 0.5566703992264194], [0.7513283181113952, 0.5763781576467558, 0.32139380484326957], [-0.564099197260102, 0.3081687959820773, 0.766044443118978]]
            let M = r.gridM(), dev = (0..<3).flatMap { (i: Int) -> [Double] in (0..<3).map { (j: Int) -> Double in abs(M[i][j] - web[i][j]) } }.max()!
            r.set = .plain; r.gridSpinAng = 0
            check(dev < 1e-12, String(format: "網目の傾き・自転：ウェブ版の gridM と同じ（ずれ %.1e）", dev))
        }
        // 地図の軸の長さを % で決める：x 50% → X-W 60°、w 30% → 3 つの傾きを同じ割合で
        let m = MapRenderer(world: r)
        r.set.mapXW = 0; r.set.mapYW = 0; r.set.mapZW = 0
        let okX = m.setAxisLength(0, 0.5), lx = m.axisLengths()[0], ax = r.set.mapXW
        r.set.mapYW = 20; r.set.mapZW = -10
        let okW = m.setAxisLength(3, 0.3), lw = m.axisLengths()[3]
        r.set.mapXW = 90; r.set.mapYW = 90; r.set.mapZW = 90
        let sw1 = m.swapTilt(), t1 = [r.set.mapXW, r.set.mapYW, r.set.mapZW], sw2 = m.swapTilt(), t2 = [r.set.mapXW, r.set.mapYW, r.set.mapZW]
        check(sw1 && sw2 && t1 == [0, 90, 0] && t2 == [90, 90, 90], "地図の傾きの ⇄：もう一つの組（初めは 0°・90°・0°）と入れかえ、もう一度で戻る")
        r.set.mapFollow = true; let noF = !m.setAxisLength(0, 0.5); r.set = .plain
        check(okX && abs(lx - 0.5) < 2e-4 && abs(ax - 60) < 0.02 && okW && abs(lw - 0.3) < 2e-3 && noF,
              String(format: "地図の軸の長さを %% で：x 50%% → X-W %.2f°（長さ %.2f%%）、w 30%% → %.2f%%、自分中心では決めない", ax, lx * 100, lw * 100))
    }

    // ---- 地図：ウェブ版の mapS3 で写した点（refs/web_map.txt、3 つの写し方 × 8 点、x y z と奥行き w'）と比べる ----
    static func mapChecks(_ r: Renderer) {
        guard let txt = try? String(contentsOf: refsDir().appendingPathComponent("web_map.txt"), encoding: .utf8) else { print("  ？ web_map.txt が無い"); return }
        let web = txt.split(separator: "\n").map { $0.split(separator: " ").map { Double($0)! } }
        let pts: [V4] = [[0, 0, 0, 1], [0, 0, 0, -1], [1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0.5, 0.5, 0.5, 0.5], [0.1, -0.7, 0.3, 0.6403124], [-0.48, 0.6, -0.64, 0]].map { nrm($0) }
        let cases: [(Double, Double, Double, Double)] = [(0, 90, 0, 2.5), (20, 70, -35, 2.5), (-120, 15, 60, 4)]
        let m = MapRenderer(world: r); var worst = 0.0, k = 0
        for (xw, yw, zw, D) in cases {
            r.set = .plain; r.set.mapXW = xw; r.set.mapYW = yw; r.set.mapZW = zw; r.set.mapD = D
            let R = m.rot4()
            for p in pts {
                let (a, d) = m.map(p, R)!; let w = web[k]; k += 1
                worst = max(worst, abs(Double(a.x) - w[0]), abs(Double(a.y) - w[1]), abs(Double(a.z) - w[2]), abs(d - w[3]))
            }
        }
        check(worst < 1e-5, String(format: "地図の写し方（4 次元の回転 3 通り × 8 点）がウェブ版と同じ（ずれ最大 %.1e）", worst))
        let c = Cell120.shared
        let onS3 = c.edges.allSatisfy { abs(simd_length($0.0) - 1) < 1e-9 && abs(simd_length($0.1) - 1) < 1e-9 }
        let elen = c.edges.map { acos(max(-1, min(1, dot4($0.0, $0.1)))) }
        var vs = Set<String>(); for (A, B) in c.edges { for P in [A, B] { vs.insert((0..<4).map { String(Int((P[$0] * 1e4).rounded())) }.joined(separator: ",")) } }
        let want = 2 * asin(1 / (Cell120.PHI * Cell120.PHI * 2.0.squareRoot()) / 2)   // 半径 1 の正 120 胞体の辺の弦 1/(φ²√2)
        check(c.cells == 120 && c.edges.count == 1200 && vs.count == 600 && onS3 && (elen.max()! - elen.min()!) < 1e-9 && abs(elen[0] - want) < 1e-9,
              String(format: "120 胞体：部屋 %d 個・辺 %d 本・頂点 %d 個、辺の長さはどれも %.6f（正 120 胞体の辺 %.6f）", c.cells, c.edges.count, vs.count, elen[0], want))
        r.set = .plain
    }

    // ---- パネルのドック ----
    static func dockChecks() {
        let saved = UserDefaults.standard.dictionary(forKey: DockState.key)
        defer { if let saved { UserDefaults.standard.set(saved, forKey: DockState.key) } else { UserDefaults.standard.removeObject(forKey: DockState.key) } }
        let d = DockState(); d.reset()
        d.move(.screen, before: .walk)                       // 「画面」をいちばん上へ
        d.move(.walk, before: nil)                           // 「歩く」をいちばん下へ
        d.move(.marks, before: .marks)                       // 自分の前へは動かない
        d.toggle(.shell); d.toggle(.view); d.toggle(.view)
        let ok1 = d.order.first == .screen && d.order.last == .walk && d.order.count == PanelID.allCases.count && Set(d.order) == Set(PanelID.allCases)
        let d2 = DockState()                                  // 保存したものを読み直す
        check(ok1 && d2.order == d.order && d2.collapsed == [.shell], "パネルの並べかえ・たたみ・保存（\(d2.order.map(\.title).joined(separator: "→"))、たたんだ：\(d2.collapsed.map(\.title).joined()))")
        // 浮かせる・タブでまとめる・ドックへ戻す
        d.floatPanel(.shell, frame: CGRect(x: 100, y: 200, width: 330, height: 440))
        let gid = d.floating[0].id
        d.addTab(.view, to: gid)                              // 「見え方」を同じ窓のタブに
        d.addTab(.lines, to: gid, before: .view)              // 「線の見え方と光」を「見え方」の前に
        d.floatPanel(.map)                                    // 「地図」は別の窓
        let ok2 = d.floating.count == 2 && d.floating[0].tabs == [.shell, .lines, .view] && d.floating[0].selected == .lines && !d.docked.contains(.shell) && !d.docked.contains(.map)
        d.addTab(.map, to: gid)                               // 別の窓のパネルをこの窓へ：元の窓は空になって消える
        let ok3 = d.floating.count == 1 && d.floating[0].tabs.count == 4
        let d3 = DockState()                                  // 浮いた窓と場所も保存される
        let ok4 = d3.floating == d.floating && d3.frames[gid] == CGRect(x: 100, y: 200, width: 330, height: 440)
        d.dockPanel(.view, before: .walk)                     // 1 枚だけドックへ戻す
        let ok5 = d.floating[0].tabs == [.shell, .lines, .map] && d.docked.firstIndex(of: .view)! < d.docked.firstIndex(of: .walk)!
        d.dockGroup(gid)                                      // 窓ごとドックへ
        let ok6 = d.floating.isEmpty && d.docked.count == PanelID.allCases.count
        check(ok2 && ok3 && ok4 && ok5 && ok6, "パネルを浮かせる・タブでまとめる・別の窓から移す（空の窓は消える）・保存・ドックへ戻す（\(ok2) \(ok3) \(ok4) \(ok5) \(ok6)）")
    }

    // ---- 歩く・知らせ・足あと・保存 ----
    static func journeyChecks(_ r: Renderer) {
        r.set = .plain; r.cam = Camera(); r.journey = Journey(); r.walking = true
        var msgs: [String] = []; r.say = { msgs.append($0) }
        let dt = 1.0 / 60
        while r.journey.dist < 2 * Double.pi + 0.3 { r.step(dt) }
        let back = acos(max(-1, min(1, r.cam.w.p.w)))
        check(abs(back - (r.journey.dist - 2 * Double.pi)) < 1e-6, String(format: "2π ＋ %.3f 歩くと、アナ極から %.3f の所（1 周して戻る）", r.journey.dist - 2 * Double.pi, back))
        check(abs(r.journey.w2.p.z - r.cam.w.p.w) < 1e-9 && abs(simd_length(r.journey.w2.p) - 1) < 1e-12,
              String(format: "S² の仲間：まっすぐ歩くと、S² の北極からの距離と S³ のアナ極からの距離が同じ（z ＝ %.6f、w ＝ %.6f）", r.journey.w2.p.z, r.cam.w.p.w))
        let kinds = msgs.map { $0.contains("赤道") ? "赤道" : $0.contains("カタ極") ? "カタ極" : $0.contains("アナ極") ? "アナ極" : "?" }
        check(kinds == ["赤道", "カタ極", "赤道", "アナ極"], "1 周歩くと、赤道 → カタ極 → 赤道 → アナ極 の順に知らせが出る（\(msgs.joined(separator: "／"))）")
        let n1 = r.journey.foot.count
        r.walking = true; while r.journey.dist < 30 { r.step(dt) }; r.walking = false   // 30 まで歩くと 50 個ぶん。古いものから消えて 40 個
        check(n1 == Int((2 * Double.pi + 0.3) / Journey.footEvery) && r.journey.foot.count == Journey.footMax, "足あと：1 周で \(n1) 個、30 歩くと最大の \(r.journey.foot.count) 個（古いものから消える）")
        let gaps = zip(r.journey.foot, r.journey.foot.dropFirst()).map { acos(max(-1, min(1, dot4($0, $1)))) }
        check(gaps.allSatisfy { abs($0 - Journey.footEvery) < 0.02 }, String(format: "足あとの間は %.1f（%.3f〜%.3f）", Journey.footEvery, gaps.min() ?? 0, gaps.max() ?? 0))
        // 目印を置いて、目印の数が 64 をこえない
        for _ in 0..<30 { r.addMark() }
        check(r.markers().count <= 64, "目印の玉は 64 個まで（極 8・目印 30・足あと 40・自分 → \(r.markers().count) 個）")
        // 縦横無尽：向きが変わりながら、体の枠は正規直交のまま
        r.roaming = true; for _ in 0..<3000 { r.step(dt) }; r.roaming = false
        check(frameErr(r.cam.w) < 1e-12 && abs(r.cam.el) <= 80, String(format: "縦横無尽で 50 秒歩いても、体の枠は正規直交（ずれ %.1e）・仰角は ±80° の中（%.1f°）", frameErr(r.cam.w), r.cam.el))
        // 保存して読み直すと、同じ場所・向き・目印・設定
        r.set.shellSolid = true; r.set.fog = 0.31; r.set.shellN = 7
        let snap = Store.snapshot(r)
        UserDefaults.standard.set(snap, forKey: "s3walk.verify.tmp")
        let r2 = Renderer(device: r.device)!
        if let d = UserDefaults.standard.dictionary(forKey: "s3walk.verify.tmp") { UserDefaults.standard.set(d, forKey: Store.key + ".verify") }
        let saved = UserDefaults.standard.dictionary(forKey: Store.key)
        UserDefaults.standard.set(snap, forKey: Store.key); Store.restore(r2)
        if let saved { UserDefaults.standard.set(saved, forKey: Store.key) } else { UserDefaults.standard.removeObject(forKey: Store.key) }
        UserDefaults.standard.removeObject(forKey: "s3walk.verify.tmp"); UserDefaults.standard.removeObject(forKey: Store.key + ".verify")
        let same = simd_length(r2.cam.w.p - r.cam.w.p) < 1e-12 && simd_length(r2.cam.w.f - r.cam.w.f) < 1e-9 && r2.cam.az == r.cam.az && r2.cam.el == r.cam.el
            && r2.journey.marks.count == r.journey.marks.count && r2.set.shellSolid && r2.set.fog == 0.31 && r2.set.shellN == 7
        check(same, "保存して読み直すと、同じ場所・向き・目印（\(r2.journey.marks.count) 個）・設定")
        // 決まった道：螺旋は道の式の上を進み（S² の仲間は S² の螺旋の上）、回る輪は 1 周（2π）でアナ極に戻る
        r.set = .plain; r.startPath(.spiral); var dev = 0.0
        for _ in 0..<2000 { r.step(dt); let (q, q2) = PathWalk.spiralPoint(r.path.th, r.path.lap, r.set); dev = max(dev, simd_length(q - r.cam.w.p), simd_length(q2 - r.journey.w2.p), frameErr(r.cam.w)) }
        check(dev < 1e-9 && r.pathMode == .spiral, String(format: "螺旋：2000 コマ歩いても道の式の上（ずれ %.1e）・体の枠は正規直交", dev))
        r.set = .plain; r.startPath(.ring); let d0 = r.journey.dist
        while r.path.T < 2 * Double.pi + 0.002 { r.step(dt) }
        let backR = acos(max(-1, min(1, r.cam.w.p.w)))
        check(backR < 0.01 && abs((r.journey.dist - d0) - 2 * Double.pi) < 0.02, String(format: "回る輪：大円を 1 周（道のり %.4f ≈ 2π）するとアナ極のそば（%.4f）に戻る", r.journey.dist - d0, backR))
        r.pathMode = .none
        // 上下も 360° 回す（宙返り）：仰角 85° から 10° 上げると 95°（止まらない）。進む向きは真上を越えて、なめらかに後ろ向きへ
        do {
            var c = Camera(); c.el = 85; let L0 = c.lookFrame().L
            c.el += 10; c.clampAngles(free: true); let L1 = c.lookFrame().L
            var c2 = Camera(); c2.el = 95; c2.clampAngles(free: false)
            c.el = 350; c.clampAngles(free: true)
            check(abs(Camera().el) < 1e-9 && abs(acos(max(-1, min(1, dot4(L0, L1)))) - 10 * d2r) < 1e-9 && c2.el == 89 && abs(c.el + 10) < 1e-9,
                  "上下も 360° 回す：85° → 95°（向きは 10° なめらかに）、350° は −10°。オフの時はウェブ版と同じく 89° で止まる")
        }
        // 宙返りしても左右（と反転）は画面どおり：右スティックの上で 200° 上へ回してから右へ倒すと、景色は画面の右へ回る。反転オンなら左へ
        do {
            func turnRight(_ inv: Bool) -> Double {
                r.set = .plain; r.set.gamepad = true; r.set.padGame = false; r.set.free360 = true; r.set.padInvX = inv; r.cam = Camera(); r.journey = Journey()
                for _ in 0..<400 { r.game.fake = (.zero, [0, 1], false, false, false); r.step(1.0 / 120) }   // 上へ 60°／秒 × 3.3 秒 ≈ 200°
                let F = r.cam.lookFrame()
                for _ in 0..<30 { r.game.fake = (.zero, [1, 0], false, false, false); r.step(1.0 / 120) }
                r.game.fake = (.zero, .zero, false, false, false); r.set.gamepad = false; r.step(1.0 / 120); r.game.fake = nil
                return dot4(r.cam.lookFrame().L, F.R)
            }
            let a = turnRight(false), b = turnRight(true)
            check(a > 0.05 && b < -0.05, String(format: "宙返り（上へ約 200°）のあと右へ倒すと右へ回る（%.2f）、左右反転なら左へ（%.2f）", a, b))
            r.set = .plain; r.cam = Camera(); r.journey = Journey()
        }
        // ショートカットキー：初めは今までのキー、変えるとほかの操作からは外れる、初めに戻せる。説明も今のキーで
        do {
            let km = Keymap(persist: false)
            let d0 = km.action(for: "l") == .shell && km.action(for: "+") == .rangeUp && km.action(for: "\r") == .headGo && km.action(for: "w") == nil
            let lost = km.assign("l", to: .space)
            let moved = km.action(for: "l") == .space && lost == .shell && km.label(.shell).isEmpty && km.action(for: "n") == nil && km.helpText().contains("L 背景")
            km.reset()
            let back = km.isDefault && km.action(for: "n") == .space && km.hint(.rangeUp) == "（= / +）"
            let dup = Set(KeyAction.allCases.flatMap(\.defaults)).count == KeyAction.allCases.flatMap(\.defaults).count && !KeyAction.allCases.flatMap(\.defaults).contains(where: Keymap.fixed.contains)
            check(d0 && moved && back && dup, "ショートカットキー：初めは今までのキー（重なりなし）、L を背景にすると球層から外れる、初めに戻せる")
        }
        // 自走（歩き続ける）：左スティックを前へ倒し続けると速く、離すとそのまま、手前でブレーキ、止まっても倒していると軌跡を巻き戻す
        do {
            r.set = .plain; r.set.gamepad = true; r.cam = Camera(); r.journey = Journey(); r.walking = true
            func run(_ n: Int, _ z: Double) { for _ in 0..<n { r.game.fake = ([0, 0, z], .zero, false, false, false); r.step(1.0 / 120) } }
            run(120, 0); let d1 = r.journey.dist
            run(60, 1); let fwd = r.autoSpeed                                  // 左スティックの前：ゆっくりアクセル（0.5 秒で 1.5 倍より小さい）
            r.game.fakeHeld = ["A"]; run(240, 0); r.game.fakeHeld = nil; run(30, 0); let fast = r.autoSpeed   // 離して A が抜けきるまで（0.2 秒）待つ   // A（アクセル）を押して速く
            run(120, 0); let cruise = r.autoSpeed, nTr = r.journey.trail.count, far = r.journey.dist
            run(450, -1); let back = r.journey.dist, nTr2 = r.journey.trail.count, rew = r.rewinding
            run(10, 0)
            r.walking = false; r.game.fake = (.zero, .zero, false, false, false); r.set.gamepad = false; r.step(1.0 / 120); r.game.fake = nil
            check(d1 > 0 && fwd > 1.3 && fwd < 2.2 && fast > 2 && abs(cruise - fast) < 1e-9 && rew && back < far - 0.3 && nTr2 < nTr && !r.rewinding,
                  String(format: "自走：左スティックの前で加速、A で ×%.1f（離してもそのまま）、手前でブレーキ→巻き戻し（道のり %.2f → %.2f、軌跡 %d → %d 点）", fast, far, back, nTr, nTr2))
            r.set = .plain; r.cam = Camera(); r.journey = Journey()
        }
        // 決まった道の速さ：A を 1 秒押すと 2 倍、スティックを手前へ 2 秒で 1/2（極めぐりの道のままで）
        do {
            r.set = .plain; r.set.gamepad = true; r.startPath(.tour); r.game.fake = (.zero, .zero, false, false, false)
            func run(_ n: Int, _ y: Double) { r.game.fakeHeld = y > 0 ? ["A"] : []; r.game.fake = ([0, 0, y < 0 ? y : 0], .zero, false, false, false); for _ in 0..<n { r.step(1.0 / 120) } }
            run(60, 0); let d0 = r.journey.dist; run(120, 1); let up = r.pathSpeed; run(240, -1); let dn = r.pathSpeed
            run(60, 0); let d1 = r.journey.dist, still = r.pathMode == .tour
            r.game.fake = nil; r.game.fakeHeld = nil; r.pathMode = .none; r.set.gamepad = false
            check(abs(up - 2) < 0.02 && abs(dn - 0.5) < 0.01 && still && d1 > d0, String(format: "決まった道の速さ：A を 1 秒で ×%.2f、スティックを手前へ 2 秒で ×%.2f（極めぐりのまま）", up, dn))
            r.set = .plain; r.cam = Camera(); r.journey = Journey()
        }
        // 自動走行中のコントローラー：左スティックは歩かずに速さ（前 1 秒で 2 倍）、右スティックは見回し（道はそのまま）、X は効かない、B で中止（知らせが出る）
        do {
            r.set = .plain; r.set.gamepad = true; r.cam = Camera(); r.journey = Journey(); r.startPath(.tour)
            var said = ""; let say0 = r.say; r.say = { said = $0 }
            r.game.fake = (SIMD3(0, 0, 1), .zero, false, false, false); r.game.fakeDpad = 0
            for _ in 0..<120 { r.step(1.0 / 120) }
            let sp = r.pathSpeed, still = r.pathMode == .tour
            r.game.fake = (SIMD3(0.8, 0, 0), SIMD2(1, 0), false, false, false); for _ in 0..<30 { r.step(1.0 / 120) }
            let hy = r.cam.hy, still2 = r.pathMode == .tour
            let xUsed = r.padDuringAuto("X"), roam = r.roaming
            _ = r.padDuringAuto("L3"); r.game.fake = (.zero, .zero, false, false, false); for _ in 0..<150 { r.step(1.0 / 120) }
            let back = abs(r.cam.hy)
            let bUsed = r.padDuringAuto("B"), stopped = r.pathMode == .none, msg = said
            let after = r.padDuringAuto("B")
            r.game.fake = nil; r.game.fakeDpad = nil; r.say = say0; r.set.gamepad = false
            check(abs(sp - 2) < 0.03 && still && hy > 10 && still2 && xUsed && !roam && back < 0.05 && bUsed && stopped && msg.contains("中止") && !after,
                  String(format: "自動走行中：左スティックの前で ×%.2f（極めぐりのまま）、右スティックで見回し %.0f°（道のまま）、X は効かない、L3 で前へ戻す、B で中止「%@」", sp, hy, msg))
            r.set = .plain; r.cam = Camera(); r.journey = Journey(); r.walking = false
        }
        // 目印ごとの模型：選んだ模型で置ける・ランダムは前の目印と違う種類・1 つずつ消すと並びがそろったまま・保存して戻すと同じ・地図の小さな絵ができる
        do {
            r.set = .plain; r.cam = Camera(); r.journey = Journey()
            r.set.markModel = 5; r.addMark(); r.set.markModel = 7; r.cam.walk([0, 0, 1], 0.3); r.addMark()
            r.set.markModel = -1; var diff = true
            for _ in 0..<20 { r.cam.walk([0, 0, 1], 0.05); r.addMark(); let n = r.journey.markKinds.count; if r.journey.markKinds[n - 1] == r.journey.markKinds[n - 2] { diff = false } }
            let k0 = Array(r.journey.markKinds.prefix(2))
            r.removeMark(0, routes: false); let aligned = r.journey.marks.count == r.journey.markKinds.count && r.journey.marks2.count == r.journey.marks.count && r.journey.markKinds[0] == 7
            let snap = Store.snapshot(r), kinds = r.journey.markKinds; r.journey = Journey(); Store.applyPosition(r, snap)
            r.setMarkKind(0, 2)
            let thumb = r.modelThumb(3, size: 48)
            check(k0 == [5, 7] && diff && aligned && Array(r.journey.markKinds.dropFirst()) == Array(kinds.dropFirst()) && r.markKind(0) == 2 && thumb?.width == 48,
                  "目印ごとの模型：たぬき・たこを選んで置けた、ランダムはとなりと別の種類、1 つ消しても並びがそろう、保存して戻せる、あとから変えられる、地図の小さな絵ができる")
            r.set = .plain; r.cam = Camera(); r.journey = Journey()
        }
        // 次元おりがみ（ネイティブ版）の分解：中心の胞は動かず、ほかは離れる・くっつけると 0 に戻る・数えるは 1 個ずつ（まだの胞はうっすら）
        do {
            let o = OrigamiState(); o.reset(); o.progress = 1
            func cv(_ n: Int) -> [[SIMD3<Double>]] { OrigamiState.cells(n).map { c in [o.place(o.fold(c, [Double](repeating: 1, count: n).enumerated().map { $0.offset == OrigamiState.fixed(c, n).0 ? OrigamiState.fixed(c, n).1 : $0.element }, n), n).0] } }
            o.startXp(1); for _ in 0..<200 { o.tick(1.0 / 60) }
            let off4 = o.explodeOffsets(cv(4), 4), off3 = o.explodeOffsets(cv(3), 3)
            let apart = o.explodeRaw == 1 && off4[0] == .zero && off3[0] == .zero && off4.dropFirst().allSatisfy { simd_length($0) > 1.5 } && off3.dropFirst().allSatisfy { simd_length($0) > 1.5 }
            o.startXp(0); var flashed = false; for _ in 0..<200 { o.tick(1.0 / 60); if o.cellFocus(3, 8).edge > 1.5 { flashed = true } }
            let back = o.explodeRaw == 0 && o.explodeOffsets(cv(4), 4).allSatisfy { $0 == .zero }
            o.startCount(); for _ in 0..<150 { o.tick(1.0 / 60) }
            let dim = o.countIdx >= 0 && o.cellFocus(7, 8).face < 0.2 && o.cellFocus(o.countIdx, 8).face > 1.5
            o.progress = 0; o.endCount(); o.explodeRaw = 1
            let net = o.explodeOffsets(cv(4), 4), netOK = net[0] == .zero && net.dropFirst().allSatisfy { simd_length($0) > 0.3 }
            check(apart && flashed && back && dim && netOK, "次元おりがみ・分解：中心の胞は動かず、ほかの胞は離れる（組み上がり・展開図）、くっつく瞬間に辺が光り 0 に戻る、数える時は今の胞が濃く・まだの胞はうっすら")
        }
        // 記録した自走の速さ：十字の上で ×2 にして止め、また歩き始めると ×2 から。ターボで歩き始めて、ターボをやめると ×2 に。自走の左右は横歩きしない
        do {
            r.set = .plain; r.set.gamepad = true; r.cam = Camera(); r.journey = Journey(); r.set.cruise = 1
            r.walking = true; r.game.fake = (.zero, .zero, false, false, false); r.game.fakeDpad = 0; r.step(1.0 / 120)
            r.game.fakeHeld = ["A"]; for _ in 0..<120 { r.step(1.0 / 120) }; r.game.fakeHeld = []
            let rec = r.set.cruise
            r.walking = false; r.step(1.0 / 120); r.walking = true; r.step(1.0 / 120); let again = r.autoSpeed
            r.walking = false; r.step(1.0 / 120); r.turbo(); r.step(1.0 / 120); r.turbo(); let afterTurbo = r.autoSpeed
            let p0 = r.cam.w.p; r.game.fake = (SIMD3(1, 0, 0), .zero, false, false, false); for _ in 0..<60 { r.step(1.0 / 120) }
            r.game.fake = (.zero, .zero, false, false, false); r.cam.w.p = p0
            r.game.fake = nil; r.game.fakeDpad = nil; r.game.fakeHeld = nil; r.walking = false; r.set.gamepad = false; r.step(1.0 / 120)
            check(abs(rec - 1.71) < 0.05 && abs(again - rec) < 1e-9 && abs(afterTurbo - rec) < 1e-9, String(format: "記録した自走の速さ：×%.2f を覚えて、止めて歩き始めても ×%.2f、ターボのあとも ×%.2f", rec, again, afterTurbo))
            r.set = .plain; r.cam = Camera(); r.journey = Journey(); r.set.cruise = 1
        }
        // 自動（Y）の間は、アクセルを離しても減速しない。B で遅くしても自動のまま、その速さを保つ
        do {
            r.set = .plain; r.set.gamepad = true; r.set.autoMax = 4; r.cam = Camera(); r.journey = Journey(); r.walking = false; r.step(1.0 / 120)
            r.game.fake = (.zero, .zero, false, false, false); r.game.fakeHeld = []; _ = r.padWalk("Y"); r.step(1.0 / 120)
            r.game.fakeHeld = ["A"]; for _ in 0..<120 { r.step(1.0 / 120) }; let a1 = r.autoSpeed
            r.game.fakeHeld = []; for _ in 0..<30 { r.step(1.0 / 120) }; let a1b = r.autoSpeed; for _ in 0..<360 { r.step(1.0 / 120) }; let a2 = r.autoSpeed
            r.game.fakeHeld = ["B"]; for _ in 0..<48 { r.step(1.0 / 120) }; r.game.fakeHeld = []; for _ in 0..<30 { r.step(1.0 / 120) }; let b1 = r.autoSpeed
            for _ in 0..<360 { r.step(1.0 / 120) }; let b2 = r.autoSpeed, still = r.walking && r.autoCruise, rec = r.set.cruise
            r.game.fakeHeld = nil; r.game.fake = nil; r.walking = false; r.set.gamepad = false; r.step(1.0 / 120)
            check(a1 > 1.5 && abs(a2 - a1b) < 1e-9 && b1 < a1b * 0.9 && abs(b2 - b1) < 1e-9 && still && abs(rec - b1) < 0.01,
                  String(format: "自動の間：A で ×%.2f、離して 3 秒も ×%.2f（減速しない）。B で ×%.2f にしても自動のまま、3 秒後も ×%.2f", a1, a2, b1, b2))
            r.set = .plain; r.cam = Camera(); r.journey = Journey(); r.set.cruise = 1
        }
        // A・B はスティックのように：押した瞬間の速さの変わり方はほぼ 0 から、だんだん強く（一瞬カクつかない）。離した時も急に抜けない
        do {
            r.set = .plain; r.set.gamepad = true; r.set.autoMax = 4; r.cam = Camera(); r.journey = Journey(); r.walking = false; r.step(1.0 / 120)
            r.game.fake = (.zero, .zero, false, false, false); r.game.fakeHeld = []; _ = r.padWalk("Y"); r.step(1.0 / 120)
            func rate(_ held: Set<String>) -> Double { r.game.fakeHeld = held; let s = r.autoSpeed; r.step(1.0 / 120); return (r.autoSpeed - s) * 120 }
            let a0 = rate(["A"]); for _ in 0..<60 { _ = rate(["A"]) }; let aFull = rate(["A"]); let aOff = rate([])
            for _ in 0..<60 { _ = rate([]) }
            let b0 = rate(["B"]); for _ in 0..<90 { _ = rate(["B"]) }; let bFull = rate(["B"]); let bOff = rate([])
            r.game.fakeHeld = nil; r.game.fake = nil; r.walking = false; r.set.gamepad = false; r.step(1.0 / 120)
            check(a0 < aFull * 0.05 && aOff > aFull * 0.9 && b0 > bFull * 0.05 && bOff < bFull * 0.9,
                  String(format: "A・B はなめらかに効く：A の加速 押した瞬間 %.3f → いっぱい %.2f/秒（離した瞬間 %.2f）、B の減速 押した瞬間 %.3f → いっぱい %.2f/秒（離した瞬間 %.2f）", a0, aFull, aOff, b0, bFull, bOff))
            r.set = .plain; r.cam = Camera(); r.journey = Journey(); r.set.cruise = 1
        }
        // チェックポイント：置いた所に立っている間は数えず、前に置いた目印を通ると 1、ぐるっと 1 周して最初の目印に戻ると全部通ったので 1 周（チェックは 0 に戻って 2 周目）
        do {
            r.set = .plain; r.cam = Camera(); r.journey = Journey(); r.walking = false; r.step(1.0 / 60)
            var said: [String] = []; let keep = r.say; r.say = { said.append($0) }
            r.addMark()
            var c2 = r.cam; c2.walk([0, 0, 1], 1.0); r.journey.marks.append(c2.w.p); r.journey.marks2.append(r.journey.w2.p); r.journey.markKinds.append(0)
            r.walking = true
            while r.journey.dist < 0.5 { r.step(1.0 / 60) }; let h0 = r.journey.marksHit.count
            while r.journey.dist < 1.3 { r.step(1.0 / 60) }; let h1 = r.journey.marksHit.count
            while r.journey.dist < 2 * .pi + 0.3 { r.step(1.0 / 60) }; let h2 = r.journey.marksHit.count, lap = r.journey.lap
            r.walking = false; r.step(1.0 / 60); r.say = keep
            let msg = said.filter { $0.hasPrefix("チェック") && $0.contains("目印") }, poles = r.journey.polesHit, poleMsg = said.filter { $0.contains("（極 ") }
            r.clearMarks(); let cleared = r.journey.marksHit.isEmpty && r.journey.lap == 1
            check(h0 == 0 && h1 == 1 && h2 == 0 && lap == 2 && msg.count == 2 && msg.last!.contains("2 周目へ") && cleared && poles == [0] && poleMsg.isEmpty,   // 周が変わると通った極もリセット（2 周目もチャイムが鳴る）。残るのは今通ったアナ極だけ
                  "チェックポイント：置いた所では数えず（\(h0)）、前の目印を通って \(h1)、1 周して最初の目印で全部通って \(lap) 周目へ（チェックは \(h2) に戻る。\(msg.last ?? "")）。目印を消すと記録と周回も消える。極も 1 周で \(poles.count) つ（\(poles.map { MapRenderer.poleName(FIXED[$0]) }.joined(separator: "・"))）")
            r.set = .plain; r.cam = Camera(); r.journey = Journey()
        }
        // 4D 球アナロジーの球層の数をさんぽと連動：さんぽで変えるとこちらへ、こちらで変えるとさんぽへ（3〜21 に収める）
        do {
            let keep = HyperLabState.walkShells
            var walkN = 11
            HyperLabState.walkShells = (get: { walkN }, set: { walkN = $0 })
            let st = HyperLabState(); st.layers = 5; st.layersLink = true
            st.pullLayers(); let a = st.layers
            walkN = 15; st.pullLayers(); let b = st.layers
            st.setLayers(7); let c = walkN
            st.setLayers(70); let d = (st.layers, walkN)
            st.layersLink = false; st.setLayers(30); let e = (st.layers, walkN)
            HyperLabState.walkShells = keep
            check(a == 11 && b == 15 && c == 7 && d == (61, 61) && e == (30, 61),
                  "球層の数の連動：さんぽ 11 → こちら \(a)、さんぽ 15 → \(b)、こちらで 7 → さんぽ \(c)、70 → どちらも \(d.0)（3〜61）。切ると別々（こちら \(e.0)・さんぽ \(e.1)）")
        }
        // 4D 球アナロジーの「自分を追う」：遊び 0° は真ん中へ（進む向きも上へ）、遊び 90° は遊びの中では動かさず、外（奥）へ行くと 90° まで連れ戻す
        do {
            let keep = HyperLabState.walkSource
            let back = nrm(SIMD4<Double>(0.3, -0.5, 0.4, -0.7)), fw = nrm(SIMD4<Double>(0.6, 0.2, -0.7, 0.1) - back * dot4(SIMD4<Double>(0.6, 0.2, -0.7, 0.1), back))
            HyperLabState.walkSource = { .init(trail: [], pos: back, fwd: fw) }
            let st = HyperLabState(); st.followOn = true; st.followSlack = 0; st.followHeading = true
            for _ in 0..<600 { st.tickFollow(1.0 / 60) }
            let c0 = st.rot4(back).w, up = st.rot4(fw).y
            let st2 = HyperLabState(); st2.followOn = true; st2.followSlack = 90; st2.followDrift = 0
            let near = nrm(SIMD4<Double>(0.6, 0, 0, 0.8)); HyperLabState.walkSource = { .init(trail: [], pos: near) }
            for _ in 0..<60 { st2.tickFollow(1.0 / 60) }; let still = st2.pitch == 0 && st2.roll == 0 && st2.zw == 0
            HyperLabState.walkSource = { .init(trail: [], pos: back) }
            for _ in 0..<600 { st2.tickFollow(1.0 / 60) }; let th = acos(max(-1, min(1, st2.rot4(back).w))) * 180 / .pi
            // ゆるく回す：遊びの中でも少しずつ回る（1 秒で数度ほど。止まらないが、ゆっくり）
            let st3 = HyperLabState(); st3.followOn = true; st3.followSlack = 90; st3.followDrift = 0.3
            HyperLabState.walkSource = { .init(trail: [], pos: near) }
            let th0 = acos(st3.rot4(near).w); for _ in 0..<60 { st3.tickFollow(1.0 / 60) }; let drift = (th0 - acos(st3.rot4(near).w)) * 180 / .pi
            HyperLabState.walkSource = keep
            // 進む向きを上へ向けるのは面内（X-Y）の回転だけなので、画面の奥行きの成分を除いた分まで（いちばん上を向いた時の値と比べる）
            let fv = st.rot4(fw), best = (fv.x * fv.x + fv.y * fv.y).squareRoot()
            // 自分を追う（xyz のみ）：4D の角度は動かず、カメラが自分の向きへ回る。遊びの中は動かない。3D 回転は休む。xyzw とは同時に入らない
            do {
                let me = nrm(SIMD4<Double>(0.5, 0.3, -0.6, 0.2)), dir = simd_normalize(SIMD3(me.x, me.y, me.z))
                HyperLabState.walkSource = { var wk = HyperLabState.Walk(trail: [], pos: me); wk.fwd = .zero; return wk }   // 進む向きなし（ななめ横は下の確かめで）
                let s = HyperLabState(); s.followXYZ = true; s.followSlack = 0; s.followDrift = 0; s.spin3D = true; s.pitch = 0; s.roll = 0; s.yaw = 0; s.zw = 0
                for _ in 0..<600 { s.tick(1.0 / 60); s.tickFollow(1.0 / 60) }
                let eye = SIMD3(sin(s.viewYaw) * cos(s.viewPitch), sin(s.viewPitch), cos(s.viewYaw) * cos(s.viewPitch)), hit = simd_dot(eye, dir)
                let s2 = HyperLabState(); s2.followXYZ = true; s2.followSlack = 170; s2.followDrift = 0
                for _ in 0..<60 { s2.tickFollow(1.0 / 60) }
                let s3 = HyperLabState(); s3.followOn = true; s3.followXYZ = true; let only = !s3.followOn && s3.followXYZ; s3.followOn = true; let back = s3.followOn && !s3.followXYZ
                check(hit > 0.995 && s.pitch == 0 && s.roll == 0 && s.zw == 0 && s2.viewYaw == 0 && s2.viewPitch == 0 && only && back, "自分を追う（xyz のみ）：カメラが自分の向きへ回り（\(String(format: "%.3f", hit))）、4D の角度は動かず、遊びの中は止まり、xyzw とは同時に入らない")
                // 全体像（ゆったり）：回る速さが上限（8°/秒）をこえない・それでも最後は自分の向きへ着く・裏にいる時は 4 倍（32°/秒）まで
                func calmRun(_ n: Int) -> (Double, Double) {
                    let c = HyperLabState(); c.followXYZ = true; c.followCalm = true; c.followCalmMax = 8; c.followSlack = 0; c.followDrift = 0; c.pitch = 0; c.roll = 0; c.yaw = 0; c.zw = 0
                    var top = 0.0, py: Double = c.viewYaw, pp: Double = c.viewPitch
                    for _ in 0..<n {
                        c.tickFollow(1.0 / 60)
                        let dy: Double = HyperLabState.norm(c.viewYaw - py), dp: Double = c.viewPitch - pp
                        top = max(top, (dy * dy + dp * dp).squareRoot() * 60 * 180 / .pi); py = c.viewYaw; pp = c.viewPitch
                    }
                    guard let wk = HyperLabState.walkSource?() else { return (top, -1) }
                    let dd = simd_normalize(SIMD3(wk.pos.x, wk.pos.y, wk.pos.z)), ee = SIMD3(sin(c.viewYaw) * cos(c.viewPitch), sin(c.viewPitch), cos(c.viewYaw) * cos(c.viewPitch))
                    return (top, simd_dot(ee, dd))
                }
                let backTop: Double = calmRun(120).0                                   // 裏（自分との角度 約 136°）から：4 倍まで
                let me2 = nrm(SIMD4<Double>(0.6, 0.2, 0.5, 0.2))
                HyperLabState.walkSource = { var wk = HyperLabState.Walk(trail: [], pos: me2); wk.fwd = .zero; return wk }   // 手前（約 52°）
                let (frontTop, frontHit): (Double, Double) = calmRun(1500)
                check(frontTop <= 8.001 && frontTop > 4 && frontHit > 0.99 && backTop <= 32.001 && backTop > 8.5, "自分を追う・全体像（ゆったり）：回る速さは上限まで（手前 \(String(format: "%.1f", frontTop))°/秒 ≦ 8）・最後は自分の向きへ着く（\(String(format: "%.3f", frontHit))）・裏にいる時は 4 倍まで（\(String(format: "%.1f", backTop))°/秒 ≦ 32）")
                HyperLabState.walkSource = keep
            }
            // 自分を追う（xyz のみ）：アナ・カタへの直進（右の画面で真ん中から外へまっすぐ）は、真正面からでなく、進む線から 60° はなれたななめ横から見る（跡がつぶれない）
            do {
                let s = HyperLabState(); s.followXYZ = true; s.pitch = 0; s.roll = 0; s.yaw = 0; s.zw = 0
                s.viewYaw = .pi / 2 + 0.05; s.viewPitch = 0.02                 // 進む線（x）のほぼ真正面から始める
                var t0 = 0.3, ang = 0.0, vis = 1.0
                for _ in 0..<600 {
                    let p = SIMD4<Double>(sin(t0), 0, 0, cos(t0)), f = SIMD4<Double>(cos(t0), 0, 0, -sin(t0))   // アナ極から x の向きへの大円
                    var wk = HyperLabState.Walk(trail: [], pos: p); wk.fwd = f
                    s.tickFollow(1.0 / 60, walk: wk); t0 += 0.002
                    let eye = SIMD3(sin(s.viewYaw) * cos(s.viewPitch), sin(s.viewPitch), cos(s.viewYaw) * cos(s.viewPitch))
                    ang = acos(min(1, abs(eye.x))) * 180 / .pi; vis = eye.x
                }
                let lift = asin(max(-1, min(1, sin(s.viewPitch)))) * 180 / .pi
                check(ang > 50 && ang < 75 && vis > 0 && lift > 10 && lift < 30, String(format: "自分を追う（xyz のみ）：アナ・カタへの直進を真正面から見ていても、10 秒で進む線から %.0f° のななめ横・%.0f° 上から見下ろす所へ回る（自分の見える側のまま）", ang, lift))
            }
            // 往復はぐるっと：アナ・カタを通る大円をぐるぐる回る（右の画面では真ん中を通る直線の往復）と、カメラは一方向にゆっくり回る（左右に振られない）
            do {
                let s = HyperLabState(); s.followXYZ = true; s.pitch = 0; s.roll = 0; s.yaw = 0; s.zw = 0; s.viewYaw = 0.4; s.viewPitch = 0.1
                var t0 = 0.0, py = s.viewYaw, turn = 0.0, ds: [Double] = []
                for i in 0..<3600 {                                       // 60 秒（約 3.4 往復）
                    let p = SIMD4<Double>(sin(t0), 0, 0, cos(t0)), f = SIMD4<Double>(cos(t0), 0, 0, -sin(t0))
                    var wk = HyperLabState.Walk(trail: [], pos: p); wk.fwd = f
                    s.tickFollow(1.0 / 60, walk: wk); t0 += 0.006
                    let d = HyperLabState.norm(s.viewYaw - py); py = s.viewYaw
                    if i >= 3000 { turn += d; ds.append(d) }
                }
                let back = ds.filter { $0 * turn < 0 }.count, deg = abs(turn) * 180 / .pi, mono = back * 20 < ds.count
                check(s.folLine > 0.99 && deg > 45 && deg < 75 && mono, String(format: "自分を追う：往復はぐるっと（直線の往復でカメラが一方向へ 10 秒で %.0f° 回る・往復の度合い %.2f・逆向き %d コマ）", deg, s.folLine, back))
            }
            check(c0 > 0.995 && up > best - 0.03 && still && abs(th - 90) < 3 && drift > 0.3 && drift < 15,
                  String(format: "自分を追う：遊び 0° で真ん中へ（正面 %.3f・進む向きの上 %.2f／できる限り %.2f）、遊び 90° は中では動かさず、奥からは %.1f° まで戻す。ゆるく回すと遊びの中でも 1 秒で %.1f° 寄る", c0, up, best, th, drift))
        }
        // 手で走る時（A・B）も、左スティックはいつも進む：前でアクセル、横は横へ（向きは変えない）。自動の時も前で加速
        do {
            r.set = .plain; r.set.gamepad = true; r.cam = Camera(); r.journey = Journey(); r.walking = false; r.step(1.0 / 120)
            r.game.fake = (.zero, .zero, false, false, false); r.game.fakeHeld = []; _ = r.padWalk("A"); r.game.fakeHeld = ["A"]
            for _ in 0..<120 { r.step(1.0 / 120) }; r.game.fakeHeld = []; for _ in 0..<30 { r.step(1.0 / 120) }
            let az0 = r.cam.az, el0 = r.cam.el, s0 = r.autoSpeed
            r.game.fake = (SIMD3(1, 0, 1), .zero, false, false, false); for _ in 0..<60 { r.step(1.0 / 120) }
            let turned = r.cam.az - az0, up = r.cam.el - el0, s1 = r.autoSpeed, manual = r.walking && !r.autoCruise
            r.game.fake = (.zero, .zero, false, false, false); _ = r.padWalk("Y"); r.step(1.0 / 120)
            let az1 = r.cam.az; r.game.fake = (SIMD3(0, 0, 1), .zero, false, false, false); let s2 = r.autoSpeed; for _ in 0..<60 { r.step(1.0 / 120) }
            let autoAcc = r.autoSpeed > s2 + 0.05 && abs(r.cam.az - az1) < 1e-9
            r.game.fakeHeld = nil; r.game.fake = nil; r.walking = false; r.set.gamepad = false; r.step(1.0 / 120)
            check(manual && abs(turned) < 1e-9 && abs(up) < 1e-9 && s1 > s0 && autoAcc,
                  String(format: "手で走る時も左スティックはいつも進む：向きは変えない（右へ %.0f°・上へ %.0f°）、前でアクセル ×%.2f → ×%.2f、自動の時も前で加速", turned, up, s0, s1))
            r.set = .plain; r.cam = Camera(); r.journey = Journey(); r.set.cruise = 1
        }
        // 手で走る（A）時の最高速は、自動（Y）の半分
        do {
            r.set = .plain; r.set.gamepad = true; r.set.autoMax = 4; r.cam = Camera(); r.journey = Journey(); r.walking = false; r.step(1.0 / 120)
            r.game.fake = (.zero, .zero, false, false, false); _ = r.padWalk("A"); r.game.fakeHeld = ["A"]; for _ in 0..<2400 { r.step(1.0 / 120) }; let man = r.autoSpeed
            r.game.fakeHeld = []; _ = r.padWalk("Y"); r.game.fakeHeld = ["A"]; for _ in 0..<2400 { r.step(1.0 / 120) }; let auto = r.autoSpeed
            r.game.fakeHeld = nil; r.game.fake = nil; r.walking = false; r.set.gamepad = false; r.step(1.0 / 120)
            check(abs(man - 2) < 1e-9 && abs(auto - 4) < 1e-9, String(format: "最高速：手で走る時 ×%.1f、自動の時 ×%.1f（最高 4）", man, auto))
            r.set = .plain; r.cam = Camera(); r.journey = Journey()
        }
        // 左右のスティックの入れかえ（画面のゲームパッド）：左を倒すと向き、右を倒すと歩く。押し込みも入れかわる
        do {
            let g = GameInput(); var got: [String] = []; g.onButton = { got.append($0) }
            g.swapSticks = true; g.vLeft = SIMD2(0, 1); g.vRight = SIMD2(0, -1)
            let a = g.read(); g.vPress("L3", true); g.vPress("L3", false); g.vPress("R3", true); g.vClear()
            g.swapSticks = false; g.vLeft = SIMD2(0, 1); let b = g.read(); g.vClear()
            check(a.look.y == 1 && a.move.z == -1 && got == ["R3", "L3"] && b.move.z == 1 && b.look.y == 0, "左右のスティックの入れかえ：左で向き・右で歩く、L3 は見回しモード（R3 の働き）・R3 は前を見る（L3 の働き）。切ると元どおり")
        }
        // ドリルの極の表記：北極（+y）から掘ると、中心を抜けるまでは北極、抜けたら南極。もう一度掘ると、抜けたら北極へ戻る
        do {
            let oldD = HyperLabState.drillSink, oldW = HyperLabState.worldRSink, say0 = r.say
            r.set = .plain; r.cam = Camera(); r.journey = Journey(); r.walking = false
            r.cam.w = Walker(p: [0, 1, 0, 0], r: [1, 0, 0, 0], u: [0, 0, 1, 0], f: [0, 0, 0, 1])   // 北極（+y）に立つ
            HyperLabState.drillSink = { r.drillEvent($0) }; HyperLabState.worldRSink = { r.set.stageR = $0 }
            var msgs: [String] = []; r.say = { msgs.append($0) }
            func near(_ p: V4) -> String { MapRenderer.poleName(FIXED.min(by: { dot4(p, $0.c) > dot4(p, $1.c) })!) }
            let sd = HyperLabState(); var log: [String] = [], pc = PassCaption(), t = 0.0
            func run(_ sec: Double) {
                for i in 0..<Int(sec * 60) {
                    sd.tickDrill(1.0 / 60); r.step(1.0 / 60); t += 1.0 / 60
                    let c = pc.update(r.cam.w.p, t, r: sd.worldR)
                    if i % 30 == 0 { log.append(String(format: "%.1f秒 y%+.2f R%.2f 近い極 %@ 通過 %@", t, r.cam.w.p.y, sd.worldR, near(r.cam.w.p), c.a > 0.01 ? c.text : "なし")) }
                }
            }
            let before = near(r.cam.w.p); sd.startDrill(); run(1); let early = near(r.cam.w.p); run(HyperLabState.drillLen); let after1 = near(r.cam.w.p)
            sd.startDrill(); run(1); let early2 = near(r.cam.w.p); run(HyperLabState.drillLen); let after2 = near(r.cam.w.p)
            print(log.joined(separator: "\n")); print("知らせ：" + msgs.joined(separator: " / "))
            HyperLabState.drillSink = oldD; HyperLabState.worldRSink = oldW; r.say = say0; r.set = .plain; r.cam = Camera(); r.journey = Journey()
            check(before == "北極" && early == "北極" && after1 == "南極" && early2 == "南極" && after2 == "北極",
                  "ドリルの極：北極から掘ると、掘り始めは\(early)・抜けると\(after1)・もう一度掘ると始めは\(early2)・抜けると\(after2)")
        }
        // ドリルの決まった道：D の字めぐり（ドリルでカタへ → 地表を半周歩いてアナへ → またドリル）・往復ドリル（カタで止まって、またアナへ）
        do {
            let oldD = HyperLabState.drillSink, oldW = HyperLabState.worldRSink, oldT = HyperLabState.tourWalkSink, say0 = r.say
            r.set = .plain; r.cam = Camera(); r.journey = Journey(); r.walking = false; r.say = { _ in }
            let sd = HyperLabState()
            HyperLabState.drillSink = { r.drillEvent($0) }; HyperLabState.worldRSink = { r.set.stageR = $0 }; HyperLabState.tourWalkSink = { r.tourWalk($0) }
            r.onTourArrived = { sd.tourArrived() }
            func run(_ sec: Double) { for _ in 0..<Int(sec * 60) { sd.tickDrill(1.0 / 60); r.step(1.0 / 60) } }
            sd.drillTour = 2
            run(HyperLabState.drillLen + 0.05); let atKata = r.cam.w.p.w < -0.99, walk1 = r.walking   // 着いてすぐ（もう歩き出している）
            var t = 0.0; while r.walking && t < 30 { run(0.1); t += 0.1 }; let atAna = r.cam.w.p.w > 0.99, walkT = t
            run(HyperLabState.tourPause + 0.2); let again = sd.drillOn
            sd.drillTour = 0; run(HyperLabState.drillLen + 1)
            r.cam = Camera(); r.journey = Journey(); sd.drillTour = 1
            run(HyperLabState.drillLen + 0.3); let k1 = r.cam.w.p.w < -0.999, still = !sd.drillOn && !r.walking
            run(HyperLabState.tourPause + HyperLabState.drillLen + 0.3); let back = r.cam.w.p.w > 0.999
            sd.drillTour = 0; run(HyperLabState.drillLen + 1)
            HyperLabState.drillSink = oldD; HyperLabState.worldRSink = oldW; HyperLabState.tourWalkSink = oldT; r.onTourArrived = nil; r.say = say0
            r.set = .plain; r.cam = Camera(); r.journey = Journey(); r.walking = false
            check(atKata && walk1 && atAna && again && k1 && still && back,
                  String(format: "ドリルの道：D の字めぐりはドリルでカタへ・そのまま半周歩いて（%.1f 秒）アナへ・止まってまたドリル。往復ドリルはカタで止まり、またアナへ", walkT))
        }
        // 超球ラン（B トンネル）：表面すれすれ → 殻と殻のすき間を 4 つ → 中心を抜けて → 反対側へ脱出。さんぽの体もいっしょに動く
        do {
            let oldD = HyperLabState.drillSink, oldW = HyperLabState.worldRSink, oldP = HyperLabState.runPoseSink, oldS = HyperLabState.walkSource, say0 = r.say
            r.set = .plain; r.cam = Camera(); r.journey = Journey(); r.walking = false; r.say = { _ in }
            HyperLabState.drillSink = { r.drillEvent($0) }; HyperLabState.worldRSink = { r.set.stageR = $0 }; HyperLabState.runPoseSink = { r.runPose($0, $1) }
            HyperLabState.walkSource = { HyperLabState.Walk(trail: [], pos: r.cam.w.p, fwd: r.cam.w.f, vR: r.cam.w.r, vU: r.cam.w.u, vL: r.cam.w.f) }
            let sd = HyperLabState()
            sd.runOn = true
            let len = sd.hrun.length, holes = sd.hrun.holes.count, n = Int(len * 60)
            var minR = 9.0, follow = true, gapsOK = true, hold = r.drillHold, maxStep = 0.0, prevX: SIMD4<Double>? = nil
            let stage = HyperLabState.stageR
            for i in 0..<(n - 2) {
                sd.tickRun(1.0 / 60); sd.tickDrill(1.0 / 60); r.step(1.0 / 60)
                let s = sd.hrun.at(sd.runT), x = s.p * s.rho
                minR = min(minR, s.rho)
                if simd_length(r.cam.w.p - s.p) > 1e-6 { follow = false }
                if let px = prevX { maxStep = max(maxStep, simd_length(x - px)) }; prevX = x
                // 殻を通る所はいつも穴の中（穴の真ん中から殻にそって 0.13 より近い）
                for rs in stage where abs(s.rho - rs) < 0.004 && !(rs >= HyperRun.top - 1e-9 && s.rho >= rs - 1e-9) {   // 地表（R1）の上を飛ぶ間は通っていない。内へ入った時だけ調べる
                    if !sd.tunHoles.contains(where: { abs($0.r - rs) < 1e-6 && simd_length($0.dir * rs - x) < 0.13 && $0.open > 0.5 }) { gapsOK = false; print(String(format: "  穴の外で殻を通った：%.2f 秒 R %.3f", Double(i) / 60, rs)) }
                }
            }
            let end = sd.hrun.at(sd.runT), flips = sd.runFlips
            let mir = r.mirrored
            // ダイブ画面で見る（トンネルでない）：自分でダイブして、殻がうっすら出て、金色の線は中心のそばを切れずに通る
            let tp = sd.runPathPoints(), tGap = zip(tp, tp.dropFirst()).map { simd_length($1 - $0) }.max() ?? 9
            let tMin = tp.map { simd_length($0) }.min() ?? 9, dove = sd.diveOn && !sd.tunnelNow && sd.drillK > 0.99 && sd.runLine
            print(String(format: "  ダイブ画面のラン：線の点 %d・点の間のいちばん大きい所 %.3f・中心にいちばん近い所 %.3f", tp.count, tGap, tMin))
            sd.runOn = false; let released = !r.drillHold
            HyperLabState.drillSink = oldD; HyperLabState.worldRSink = oldW; HyperLabState.runPoseSink = oldP; HyperLabState.walkSource = oldS; r.say = say0
            r.set = .plain; r.cam = Camera(); r.journey = Journey(); r.walking = false
            print(String(format: "  ラン 1 回り %.1f 秒・穴 %d・いちばん深い R %.4f・1 コマの最大の動き %.4f・最後の R %.3f", len, holes, minR, maxStep, end.rho))
            check(hold && follow && gapsOK && holes == 2 * stage.count && minR < 0.01 && flips == 1 && !mir && released && end.rho > HyperRun.top - 0.01 && maxStep < 0.03 && dove && tp.count > 50 && tGap < 0.08,
                  String(format: "超球ラン：表面すれすれ → 殻のすき間 4 つ → 中心を抜けて脱出（1 回り %.1f 秒、穴 %d 個、殻は穴の中だけ通る）。さんぽの体もいっしょに動き、止めると歩ける。ダイブ画面で、通った道を金色の線で見られる", len, holes))
        }
        // 超球ランの曲がり方：まっすぐは a・b の面の中、左右は a・b・c の 3D の中だけ（面からは出る）、4D は 3D からも出る。どれも穴は 10 個
        do {
            let base = TunnelBase(a: SIMD4(0, 0, 0, 1), b: SIMD4(1, 0, 0, 0), c: SIMD4(0, 1, 0, 0))
            var ok = true, note: [String] = []
            for mode in 0...2 {
                let h = HyperRun(); h.setTurn(mode, base); h.build(p0: base.a, l0: base.b)
                var offAB = 0.0, off3 = 0.0
                for sm in h.samples {
                    let x = sm.p, ab = x - base.a * simd_dot(x, base.a) - base.b * simd_dot(x, base.b)
                    offAB = max(offAB, simd_length(ab)); off3 = max(off3, simd_length(ab - base.c * simd_dot(x, base.c)))
                }
                note.append(String(format: "%d：面から %.3f・3D から %.3f・穴 %d", mode, offAB, off3, h.holes.count))
                let holesOK = h.holes.count == 2 * HyperLabState.stageR.count
                switch mode {
                case 0: ok = ok && holesOK && offAB < 1e-6
                case 1: ok = ok && holesOK && offAB > 0.2 && off3 < 1e-6
                default: ok = ok && holesOK && off3 > 0.1
                }
            }
            print("  ランの曲がり方 " + note.joined(separator: "　"))
            check(ok, "超球ランの曲がり方：まっすぐは 1 つの面の中、左右に曲がるはトンネルの 3D の中だけで立体のうずまき、4D にも曲がるは 3D の外へも出る（どれも穴は 10 個）")
        }
        // 鏡の世界：体を回さずに抜けると鏡写し（もう一度で元へ）。ふつうのドリル（宙返り）は鏡写しにならない
        do {
            r.set = .plain; r.cam = Camera(); r.journey = Journey(); let say0 = r.say; r.say = { _ in }
            let m0 = r.mirrored; r.drillEvent(1); let m1 = r.mirrored; r.drillEvent(3); let m2 = r.mirrored, atS = abs(r.cam.w.p.w - 1) < 1e-9
            r.drillEvent(3); let m3 = r.mirrored; r.say = say0; r.cam = Camera()
            check(!m0 && !m1 && m2 && !m3 && atS, "鏡の世界：ふつうのドリルは鏡写しにならず、鏡の世界のドリルで鏡写しに、もう一度抜けると元の向きに")
        }
        // 泳ぐ：ZL（L2）・Page Down で内へ、ZR（R2）・Page Up で外へ。R は 0.05〜1 の間をなめらかに、超球の窓へも知らせる
        do {
            let old = HyperLabState.worldRFromWalk; var sent = -1.0; HyperLabState.worldRFromWalk = { sent = $0 }
            r.set = .plain; r.set.gamepad = true; r.cam = Camera(); r.journey = Journey(); r.walking = false
            r.game.fake = (.zero, .zero, false, false, false); r.game.fakeSwim = -1
            for _ in 0..<120 { r.step(1.0 / 120) }; let in1 = r.set.stageK
            for _ in 0..<600 { r.step(1.0 / 120) }; let floorR = r.set.stageK
            r.game.fakeSwim = 0.5; for _ in 0..<120 { r.step(1.0 / 120) }; let out1 = r.set.stageK
            r.game.fakeSwim = 0; r.keys = [116]; for _ in 0..<600 { r.step(1.0 / 120) }; let top = r.set.stageK; r.keys = []
            let sentOK = abs(sent - top) < 1e-12
            r.game.fakeSwim = nil; r.game.fake = nil; r.set.gamepad = false; HyperLabState.worldRFromWalk = old; r.set = .plain
            check(abs(in1 - (1 - Renderer.swimSpeed)) < 1e-6 && floorR == 0.05 && abs(out1 - (0.05 + 0.5 * Renderer.swimSpeed)) < 1e-6 && top == 1 && sentOK,
                  String(format: "泳ぐ：ZL いっぱいで 1 秒に R %.2f → %.2f、0.05 で止まる、ZR を半分で 1 秒 %.3f、Page Up で 1 まで戻り、超球の窓へも知らせる", 1.0, in1, out1))
        }
        // 同期：静かモード・コントローラーで歩くは種類の端末ごと（共通には入れない）、今いる所は上げない、地図の向きは行って戻る
        do {
            let c = NativeSync.commonCore(r)["set"] as? [String: Any] ?? [:], k = NativeSync.kindSettings(r)
            let ms = [MapRenderer(world: r, slot: 0), MapRenderer(world: r, slot: 1)]
            ms[0].yaw = 1.1; ms[0].pitch = 0.3; ms[0].dist = 7; ms[0].target = [0.1, 0.2, 0.3]
            let v = NativeSync.mapViews(ms); ms[0].home(); NativeSync.applyMapViews(ms, v)
            check(c["quiet"] == nil && c["gamepad"] == nil && c["scale"] == nil && k["quiet"] != nil && k["gamepad"] != nil && k["scale"] == nil
                  && abs(ms[0].yaw - 1.1) < 1e-12 && abs(ms[0].dist - 7) < 1e-12 && ms[0].target == [0.1, 0.2, 0.3] && NativeSync.uiKey == "ui_mac",
                  "同期：静かモード・コントローラーで歩くは Mac どうしだけ、描く細かさはそろえない、地図の向きは書き出して戻せる")
        }
        // 歩き続ける時のボタン：A を 1 秒で約 2.2 倍、ターボ・ターボ切（元の速さへ）、B を押し続けるとブレーキで止まる
        do {
            r.set = .plain; r.set.gamepad = true; r.cam = Camera(); r.journey = Journey(); r.walking = true; r.game.fake = (.zero, .zero, false, false, false)
            let sr = r.set.shellRange
            r.game.fakeHeld = []; r.step(1.0 / 120); r.game.fakeHeld = ["A"]; for _ in 0..<120 { r.step(1.0 / 120) }; let up = r.autoSpeed
            r.game.fakeHeld = []; r.turboOn(); r.step(1.0 / 120); let tb = r.autoSpeed; r.turboOff(); r.step(1.0 / 120); let back = r.autoSpeed
            let s0 = r.autoSpeed; r.game.fakeHeld = ["B"]; for _ in 0..<12 { r.step(1.0 / 120) }; let soft = (s0 - r.autoSpeed) / s0   // 押し始め 0.1 秒はやわらかく
            for _ in 0..<600 { r.step(1.0 / 120) }; let stopped = !r.walking
            r.game.fakeHeld = []; _ = r.padWalk("Y"); r.step(1.0 / 120); let yAuto = r.walking && r.autoCruise
            _ = r.padWalk("X"); r.step(1.0 / 120); let xT = r.autoSpeed; _ = r.padWalk("X"); r.step(1.0 / 120)
            _ = r.padWalk("Y"); r.step(1.0 / 120); let ySoft = r.walking; for _ in 0..<480 { r.step(1.0 / 120) }; let ystop = !r.walking && !r.roaming
            // 車のように：A で走り出すとゆっくりから、離すと急に止まらずに減速して、やがて止まる
            _ = r.padWalk("A"); r.game.fakeHeld = ["A"]; for _ in 0..<120 { r.step(1.0 / 120) }; let carUp = r.autoSpeed
            r.game.fakeHeld = []; for _ in 0..<120 { r.step(1.0 / 120) }; let coast = r.autoSpeed; for _ in 0..<1800 { r.step(1.0 / 120) }; let coastStop = !r.walking
            r.game.fakeHeld = nil; r.game.fake = nil; r.walking = false; r.set.gamepad = false; r.step(1.0 / 120)
            check(abs(up - 1.71) < 0.05 && abs(tb - r.set.autoMax) < 1e-9 && abs(back - up) < 0.01 && stopped && soft < 0.12 && yAuto && abs(xT - r.set.autoMax) < 1e-9 && ySoft && ystop
                  && carUp > 0.45 && coast < carUp && coast > carUp * 0.8 && coastStop && r.set.shellRange == sr,
                  String(format: "歩き続ける時のボタン：A を 1 秒で ×%.2f、ターボ ×%.0f・ターボ切で ×%.2f、B は押し始めやわらか（0.1 秒で %.1f%%）・押し続けると止まる、Y で自動の開始・なめらかに停止、X でターボ。A で走り出すと ×%.2f、離して 1 秒で ×%.2f（急に止まらない）", up, tb, back, soft * 100, carUp, coast))
            r.set = .plain; r.cam = Camera(); r.journey = Journey()
        }
        // ターボ：止まっていたら最高速で歩き始め、もう一度で元の速さに。決まった道では道の速さを最高速に
        do {
            r.set = .plain; r.cam = Camera(); r.journey = Journey(); r.walking = false
            r.turbo(); r.step(1.0 / 120); let a1 = r.autoSpeed, w1 = r.walking
            r.turbo(); r.step(1.0 / 120); let a2 = r.autoSpeed
            r.walking = false; r.step(1.0 / 120); r.startPath(.tour); r.turbo(); let p1 = r.pathSpeed; r.turbo(); let p2 = r.pathSpeed; r.pathMode = .none
            check(w1 && abs(a1 - r.set.autoMax) < 1e-9 && abs(a2 - 1) < 1e-9 && abs(p1 - r.set.autoMax) < 1e-9 && abs(p2 - 1) < 1e-9,
                  String(format: "ターボ：歩き始めて ×%.0f → もう一度で ×%.0f、決まった道 ×%.0f → ×%.0f", a1, a2, p1, p2))
            // 押している間だけ：Z を押している間は最高速、離すと元の速さ
            r.set = .plain; r.set.turboHold = true; r.cam = Camera(); r.journey = Journey(); r.walking = true; r.step(1.0 / 120)
            r.keys.insert(6); r.turboPress(key: 6); r.step(1.0 / 120); r.step(1.0 / 120); let h1 = r.autoSpeed
            r.keys.remove(6); r.step(1.0 / 120); let h2 = r.autoSpeed; r.walking = false
            check(abs(h1 - r.set.autoMax) < 1e-9 && abs(h2 - 1) < 1e-9, String(format: "ターボ（押している間だけ）：押している間 ×%.0f、離すと ×%.0f", h1, h2))
            r.set = .plain; r.cam = Camera(); r.journey = Journey()
        }
        // 残す軌跡：1.5π にすると、それより古い跡は消える
        do {
            r.set = .plain; r.set.trailKeep = 1.5; r.cam = Camera(); r.journey = Journey(); r.walking = true
            for _ in 0..<1200 { r.step(1.0 / 60) }
            r.walking = false; r.step(1.0 / 60)
            let n = r.journey.trail.count, lim = Int(1.5 * Double.pi / 0.02)
            check(n <= lim && n >= lim - 2 && r.journey.trail2.count == n && r.journey.dist > 1.5 * Double.pi, "残す軌跡 1.5π：跡の点 \(n)（上限 \(lim)）、S² の仲間も同じ数")
            r.set = .plain; r.cam = Camera(); r.journey = Journey()
        }
        // 設定の検索：「もや」「fps」「目印 線」で項目が見つかり、押すとそのパネルへ
        do {
            let ss = SettingSearch.shared, keep = ss.query
            ss.query = "もや"; let h1 = ss.hits(); ss.query = "fps"; let h2 = ss.hits(); ss.query = "目印 線"; let h3 = ss.hits(); ss.query = "ターボ"; let h4 = ss.hits(); ss.query = "ｆｐｓ"; let h5 = ss.hits(); ss.query = keep
            check(h1.contains { $0.panel == .view && $0.text.contains("もや") } && h2.contains { $0.panel == .screen } && h3.contains { $0.panel == .shell && $0.text == "目印の線" } && h4.contains { $0.panel == .keys } && !h5.isEmpty,
                  "設定の検索：もや \(h1.count) 件・fps \(h2.count) 件・「目印 線」\(h3.count) 件・ターボ \(h4.count) 件（索引 \(searchIndex.count) 項目）")
        }
        // 自走の最高・最低：前へ倒し続けても最高速まで、手前へ倒し続けても最低速まで（最低速が 0 より大きいと巻き戻さない）
        do {
            r.set = .plain; r.set.gamepad = true; r.set.autoMax = 3; r.set.autoMin = 0.5; r.cam = Camera(); r.journey = Journey(); r.walking = true
            func run(_ n: Int, _ z: Double) { for _ in 0..<n { r.game.fake = ([0, 0, z], .zero, false, false, false); r.step(1.0 / 120) } }
            run(10, 0); r.game.fakeHeld = ["A"]; run(1200, 0); r.game.fakeHeld = nil; let hi = r.autoSpeed
            run(1200, -1); let lo = r.autoSpeed, rew = r.rewinding
            r.walking = false; r.game.fake = (.zero, .zero, false, false, false); r.set.gamepad = false; r.step(1.0 / 120); r.game.fake = nil
            check(abs(hi - 3) < 1e-9 && abs(lo - 0.5) < 1e-9 && !rew, String(format: "自走の最高・最低：A を押し続けて ×%.1f（最高 3）、手前で ×%.1f（最低 0.5、巻き戻さない）", hi, lo))
            r.set = .plain; r.cam = Camera(); r.journey = Journey()
        }
        // 宇宙の大きさ R：同じ速さで歩くと、進む角度は 1/R（1 秒で 0.9／R）。目印の見かけも 1/R
        do {
            r.set = .plain; r.cam = Camera(); r.journey = Journey(); r.set.uniL = 2; r.walking = true
            for _ in 0..<120 { r.step(1.0 / 120) }
            r.walking = false
            let ang = r.journey.dist, mk = r.markers().first.map { Double($0.col.w) } ?? 0
            check(abs(ang - 0.9 * r.set.spd / 100) < 1e-6 && abs(mk - FIXED[0].r / 100) < 1e-6,
                  String(format: "宇宙の大きさ R ＝ 100：1 秒で進む角度 %.4f（＝ 0.9×速さ／R、道のりは %.2f＝R が 1 の時と同じ）、アナ極の玉の角度 %.4f（＝ 0.13／R）", ang, ang * 100, mk))
            r.set = .plain
        }
        // 中の景色の極の札（ウェブ版の poleLabels）：アナ極から方位 30° を見ると、東極（+x、左前 30°）が 1.57 の所に。北極（+y、右前 60°）は横の視野の外
        do {
            r.set = .plain; r.cam = Camera(); r.journey = Journey()
            let ls = r.poleLabels(aspect: 1.6), names = ls.map(\.name)
            let east = ls.first { $0.name.hasPrefix("東極") }, north = ls.first { $0.name.hasPrefix("北極") }
            let wide = r.poleLabels(aspect: 2.6).first { $0.name.hasPrefix("北極") }
            check(names == ["東極 1.57"] && (east?.x ?? 0) < -0.2 && north == nil && (wide?.x ?? 0) > 0.9,
                  "中の景色の極の札：\(names.joined(separator: "・"))（左前に）。横に広い画面なら北極が右のはしに")
            r.set.shAxis = true
            check(r.poleCol(2) == AXIS_RGB[0] && r.poleCol(0) == AXIS_RGB[3], "軸色の球層の時、極の点もその軸の色（東極＝x の赤・アナ極＝w の紫）")
            r.set = .plain
        }
        // 地図の軸の長さ：自分中心では √(1 − p_i²)（歩くと変わる）、ふつう（yw 90°）では x・z・w 100%・y 0%（ウェブ版と同じ値）
        do {
            r.set = .plain; r.cam = Camera(); r.journey = Journey(); r.set.mapFollow = true
            let m = MapRenderer(world: r), a0 = m.axisLengths()
            r.cam.walk([0, 0, 1], 1.0); let a1 = m.axisLengths(), p = r.cam.w.p
            let want = (0..<4).map { i in (1 - p[i] * p[i]).squareRoot() }
            r.set.mapFollow = false; let an = m.axisLengths()
            let pct = { (a: [Double]) in a.map { String(Int(($0 * 100).rounded())) + "%" }.joined(separator: " ") }
            check(zip(a1, want).allSatisfy { abs($0 - $1) < 1e-9 } && a0 != a1 && abs(an[0] - 1) < 1e-9 && an[1] < 1e-9 && abs(an[3] - 1) < 1e-9,
                  "地図の軸の長さ：自分中心でアナ極 \(pct(a0)) → 1 歩いて \(pct(a1))（√(1 − p²) どおり、ウェブ版も 68% 91% 100% 84%）、ふつう \(pct(an))")
        }
        // 見回しと進む向きは別（ウェブ版と同じ）：ZL＋右スティックは見回し（方位はそのまま）、左スティックは進む向きへ（見回していても）、
        //   右スティックだけなら進む向き、ZL を押して離すだけで前を見る、ZL＋Y で見ている向きを進む向きに（景色はそのまま）、Y・右スティックの押し込みで前を見る（進む向きは変えない）
        do {
            r.set = .plain; r.set.gamepad = true; r.set.padGame = true; r.cam = Camera(); r.journey = Journey()
            func run(_ n: Int, _ mv: SIMD3<Double>, _ lk: SIMD2<Double>, lookOnly: Bool = false) { for _ in 0..<n { r.game.fake = (mv, lk, false, false, lookOnly); r.step(1.0 / 120) } }
            func moved() -> V4 { let p1 = r.cam.w.p; r.game.fake = ([0, 0, 1], .zero, false, false, false); r.step(1.0 / 120); return nrm(r.cam.w.p - p1 - r.cam.w.p * dot4(r.cam.w.p - p1, r.cam.w.p)) }
            run(60, .zero, [1, 0.5], lookOnly: true)
            let az0 = r.cam.az, hy0 = r.cam.hy, hp0 = r.cam.hp
            run(60, [0, 0, 1], .zero)
            let alongHead = dot4(moved(), r.cam.lookFrame().L), hyW = r.cam.hy
            run(60, .zero, .zero); run(30, .zero, [1, 0])
            let az1 = r.cam.az, hy1 = r.cam.hy
            var n = 0
            // ZL を押して離すだけ：前を見る（方位はそのまま）
            let azT = r.cam.az, hyT = r.cam.hy
            run(6, .zero, .zero, lookOnly: true); run(1, .zero, .zero); n = 0
            while r.leveling && n < 600 { r.step(1.0 / 120); n += 1 }
            let tapFront = hyT > 10 && r.cam.az == azT && r.cam.hy == 0 && r.cam.hp == 0
            r.cam.hy = hyT
            // Y だけ：前を見る（進む向き・景色の前はそのまま、見回しが 0 へ）
            let azY = r.cam.az, hyY = r.cam.hy; r.game.fake = (.zero, .zero, false, false, false); r.step(1.0 / 120); r.padY(); n = 0
            while r.leveling && n < 600 { r.step(1.0 / 120); n += 1 }
            let yFront = hyY > 10 && r.cam.az == azY && r.cam.hy == 0 && r.cam.hp == 0
            r.cam.hy = hy1; r.cam.hp = 0
            // ZL を押しながら Y：この向きへ進む
            let look = r.cam.viewFrame().L; r.game.fake = (.zero, .zero, false, false, true); r.step(1.0 / 120); r.padY(); r.game.fake = (.zero, .zero, false, false, false); n = 0
            while r.headGoing && n < 600 { r.step(1.0 / 120); n += 1 }
            let goOK = r.cam.hy == 0 && r.cam.hp == 0 && simd_length(r.cam.lookFrame().L - look) < 1e-6
            r.cam.hy = 25; r.cam.hp = 12; r.cam.el = -20; r.levelView(); n = 0
            while r.leveling && n < 600 { r.step(1.0 / 120); n += 1 }
            let front = r.cam.hy == 0 && r.cam.hp == 0 && r.cam.el == -20
            r.levelView(); n = 0
            while r.leveling && n < 600 { r.step(1.0 / 120); n += 1 }
            let level = r.cam.el == 0
            check(az0 == 30 && hy0 > 10 && hp0 > 5 && alongHead > 0.999 && abs(hyW - hy0) < 1e-9 && az1 > 50 && abs(hy1 - hy0) < 1e-9 && goOK && front && level && yFront && tapFront,
                  String(format: "コントローラー：ZL＋右スティックで見回し（方位 %.0f° のまま、横 %.0f°）、歩くのは進む向きへ、右スティックだけで方位 %.0f°、ZL を押して離す・Y で前を見る（方位そのまま）、ZL＋Y で見ている向きへ（%d コマ、景色そのまま）、押し込みで前を見る→もう一度で水平", az0, hy0, az1, n))
            r.game.fake = (.zero, .zero, false, false, false); r.set.gamepad = false; r.step(1.0 / 120); r.game.fake = nil
        }
        // 「ゲームのような操作」がオフでも、ZL＋右スティックは見回し、右スティックだけなら進む向き
        do {
            r.set = .plain; r.set.gamepad = true; r.set.padGame = false; r.cam = Camera(); r.journey = Journey()
            for _ in 0..<60 { r.game.fake = (.zero, [1, 0], false, false, true); r.step(1.0 / 120) }
            let az0 = r.cam.az, hy0 = r.cam.hy
            for _ in 0..<60 { r.game.fake = (.zero, [1, 0], false, false, false); r.step(1.0 / 120) }
            check(az0 == 30 && hy0 > 20 && r.cam.az > 60 && r.cam.hy == hy0,
                  String(format: "ゲームのような操作がオフでも：ZL＋右スティックで見回し（横 %.0f°、方位 %.0f° のまま）、右スティックだけで方位 %.0f°", hy0, az0, r.cam.az))
            r.game.fake = (.zero, .zero, false, false, false); r.set.gamepad = false; r.step(1.0 / 120); r.game.fake = nil
        }
        // 歩き続けている時（B）に ZL＋右スティックで見回しても、マウスと同じく進む向きは変わらない
        do {
            r.set = .plain; r.set.gamepad = true; r.set.padGame = true; r.cam = Camera(); r.journey = Journey(); r.walking = true
            for _ in 0..<120 { r.game.fake = (.zero, [1, 0], false, false, true); r.step(1.0 / 120) }
            let p1 = r.cam.w.p; r.step(1.0 / 120); let dv = nrm(r.cam.w.p - p1 - r.cam.w.p * dot4(r.cam.w.p - p1, r.cam.w.p))
            check(r.cam.az == 30 && r.cam.hy > 30 && dot4(dv, r.cam.lookFrame().L) > 0.999,
                  String(format: "歩き続けている時に ZL＋右スティックで見回しても（横 %.0f°）、進む向きは方位 %.0f° のまま", r.cam.hy, r.cam.az))
            r.walking = false; r.game.fake = (.zero, .zero, false, false, false); r.set.gamepad = false; r.step(1.0 / 120); r.game.fake = nil
        }
        // コントローラー：左スティックを手前に倒すと後ろへ。倒しきったままだと加速。押し込む（L3）と軌跡を消す
        func padRun(_ mv: SIMD3<Double>, _ sec: Double, push: Bool = false) -> Double {
            r.cam = Camera(); r.journey = Journey(); var last = r.cam.w.p, v = 0.0
            for i in 0..<Int(sec * 120) {
                r.game.fake = (mv, .zero, false, push && i == 20, false)
                last = r.cam.w.p; r.step(1.0 / 120); v = acos(max(-1, min(1, dot4(last, r.cam.w.p)))) * 120
            }
            return v
        }
        r.set = .plain; r.set.gamepad = true; r.set.padGame = true
        let L0 = Camera().lookFrame().L
        _ = padRun([0, 0, -0.6], 1)
        let backDot = dot4(r.cam.w.p, L0), base = 0.9 * r.set.spd
        let vHalf = padRun([0, 0, 0.6], 3), vFull = padRun([0, 0, 1], 3), vBack = padRun([0, 0, -1], 3), nTrail = r.journey.trail.count
        check(backDot < -0.1 && abs(vHalf / base - 0.6) < 0.02 && abs(vFull / base - 2.5) < 0.05 && abs(vBack / base - 2.5) < 0.05 && nTrail > 10,
              String(format: "コントローラー：手前に倒すと後ろへ（前との内積 %.2f）。速さ 6 割倒し ×%.2f・倒しきり ×%.2f・後ろへ倒しきり ×%.2f（軌跡 %d 点。L3 は前を見るに引っ越したので、軌跡は消さない）", backDot, vHalf / base, vFull / base, vBack / base, nTrail))
        // 歩き続けている時に手前へ倒す（少し横に傾いていても）：ブレーキのあと、横へ流れず後ろへ（軌跡の巻き戻し）
        r.cam = Camera(); r.journey = Journey(); r.walking = true
        for i in 0..<210 { r.game.fake = (i < 120 ? .zero : [0.04, 0, -1], .zero, false, false, false); r.step(1.0 / 120) }   // 0.4 秒ほどでブレーキが効いて止まり、そのあと巻き戻し
        let p1 = r.cam.w.p, F1 = r.cam.lookFrame()
        for _ in 0..<12 { r.step(1.0 / 120) }
        let dv = r.cam.w.p - p1, side = abs(dot4(dv, F1.R)) / max(1e-12, simd_length(dv))
        check(dot4(dv, F1.L) < 0 && side < 0.1, String(format: "歩き続けている時に手前へ倒すと後ろへ（進んだ向きの横の割合 %.3f）", side))
        r.walking = false
        r.set.gamepad = false; r.step(1.0 / 120); r.game.fake = nil
        r.say = nil; r.set = .plain; r.cam = Camera(); r.journey = Journey()
    }

    // ---- 画面 ----
    struct Img {
        let w: Int, h: Int, px: [Float]
        func at(_ x: Int, _ y: Int) -> SIMD3<Float> { let i = (y * w + x) * 4; return SIMD3(px[i], px[i + 1], px[i + 2]) }
    }
    static let W = 2001, H = 2001
    static func shot(_ r: Renderer) -> Img { Img(w: W, h: H, px: r.renderOffscreen(width: W, height: H)) }
    static func diffMask(_ a: Img, _ b: Img) -> [Bool] {
        var m = [Bool](repeating: false, count: a.w * a.h)
        for i in 0..<(a.w * a.h) { let k = i * 4; m[i] = abs(a.px[k] - b.px[k]) + abs(a.px[k + 1] - b.px[k + 1]) + abs(a.px[k + 2] - b.px[k + 2]) > 1e-5 }
        return m
    }
    /// 画素（x：左から、y：上から）の中心が向く角度（画面の真ん中から、横・縦）
    static func ang(_ i: Int, _ n: Int, _ tanF: Double) -> Double { atan(((Double(i) + 0.5) / Double(n) * 2 - 1) * tanF) }
    /// 真ん中の行・列で、真ん中からつながっておおわれている所のふちの角度（4 方向の平均）
    static func radius(_ m: [Bool], _ tanF: Double) -> (Double, Double) {
        let cx = W / 2, cy = H / 2
        guard m[cy * W + cx] else { return (-1, 0) }
        var x1 = cx; while x1 + 1 < W && m[cy * W + x1 + 1] { x1 += 1 }
        var x0 = cx; while x0 > 0 && m[cy * W + x0 - 1] { x0 -= 1 }
        var y1 = cy; while y1 + 1 < H && m[(y1 + 1) * W + cx] { y1 += 1 }
        var y0 = cy; while y0 > 0 && m[(y0 - 1) * W + cx] { y0 -= 1 }
        func edge(_ a: Int, _ b: Int, _ n: Int) -> Double { abs((ang(a, n, tanF) + ang(b, n, tanF)) / 2) }
        let rs = [edge(x1, x1 + 1, W), edge(x0, x0 - 1, W), edge(y1, y1 + 1, H), edge(y0, y0 - 1, H)]
        let mean = rs.reduce(0, +) / 4
        return (mean, rs.map { abs($0 - mean) }.max()!)
    }
    /// おおわれた所の重心（画面の真ん中から、右・上が＋。単位は画素）
    static func centroid(_ m: [Bool]) -> (Double, Double, Int) {
        var sx = 0.0, sy = 0.0, n = 0
        for y in 0..<H { for x in 0..<W where m[y * W + x] { sx += Double(x - W / 2); sy += Double(H / 2 - y); n += 1 } }
        return n > 0 ? (sx / Double(n), sy / Double(n), n) : (0, 0, 0)
    }

    static func gpuChecks(_ r: Renderer) {
        r.set = .plain
        r.set.shell = false; r.set.eq = false            // 玉のふちを画素で測るため、殻と膜は消す（もや・透けはそのまま）
        r.set.hidePair = true                            // 反対側の相棒（−x など）を隠す：遠回りの像が、相棒の玉に隠れないように
        let tanF = tan(r.set.fov * d2r / 2), pix = 2 * tanF / Double(W)
        let target = FIXED[2]                            // 東 +x（半径 0.09）
        print(String(format: "  配置：アナ極から方位 30° へ s 歩き、東 +x の玉（半径 %.2f）の方を向く。視野 %.0f°、%d×%d 画素（真ん中で 1 画素 ≈ %.5f rad）", target.r, r.set.fov, W, H, pix))
        print("     s     距離 d   向き       α（式）   α（画素）  ずれ     赤い点の重心（右, 上）   上の玉 / 右の玉の重心")
        for s in [0.3, 0.7, 1.0] {
            var cam = Camera(); cam.walk([0, 0, 1], s)       // 方位 30° のまま、大円に沿って s 歩く（Swift の moveAlong）
            let P = cam.w.p, c = target.c
            let d = acos(dot4(P, c)), w = nrm(c - P * dot4(P, c))
            for ghost in [false, true] {
                var cm = cam; cm.face(ghost ? -w : w)        // 遠回りの像は、後ろ（−w）に見える
                r.cam = cm
                let alphaF = asin(min(1, sin(target.r) / abs(sin(d))))
                // ① 大きさ：玉ありと玉なしの差
                r.set.extra = []; r.set.orient = false; r.set.hideLabels = []
                let A = shot(r); r.set.hideLabels = [target.label]; let B = shot(r); r.set.hideLabels = []
                let mT = diffMask(A, B)
                let (alphaM, spread) = radius(mT, tanF)
                // ② 向き：赤い点ありと赤い点なしの差
                r.set.orient = true; let C = shot(r); r.set.orient = false
                let (rx, ry, rn) = centroid(zip(diffMask(C, A), mT).map { $0 && $1 })   // 東 +x の玉の中の赤い点だけ（ほかの玉の点は数えない）
                // ③ 立体の配置：玉の上（U）と右（R）に小さい玉を置き、像の中でどこに来るか（向きの印の貼り方によらない確かめ）
                let F0 = { var t = cam; t.face(w); return t.viewFrame() }()
                let eps = alphaF * 2.4
                let up = Marker(c: geo(P, nrm(w * cos(eps) + F0.U * sin(eps)), d), col: [1, 1, 1], r: 0.03, label: "上")
                let rt = Marker(c: geo(P, nrm(w * cos(eps) + F0.R * sin(eps)), d), col: [1, 1, 1], r: 0.03, label: "右")
                r.set.extra = [up, rt]
                let D = shot(r)
                r.set.hideLabels = ["上"]; let E1 = shot(r); r.set.hideLabels = ["右"]; let E2 = shot(r); r.set.hideLabels = []; r.set.extra = []
                let (ux, uy, _) = centroid(diffMask(D, E1)), (qx, qy, _) = centroid(diffMask(D, E2))
                let err = abs(alphaM - alphaF)
                print(String(format: "  %5.2f   %5.3f   %@  %8.5f  %8.5f  %.1e   (%+6.1f, %+6.1f) %5d 画素   上(%+5.0f,%+5.0f) 右(%+5.0f,%+5.0f)",
                             s, ghost ? 2 * Double.pi - d : d, ghost ? "遠回り" : "近い道", alphaF, alphaM, err, rx, ry, rn, ux, uy, qx, qy))
                check(alphaM > 0 && err < 1.0 * pix, String(format: "見かけの大きさ sin α = sin r／|sin d|（ずれ %.5f rad ＜ 1 画素、ふちの 4 方向のちらばり %.5f）", err, spread))
                if ghost {
                    check(rn > 0 && rx < 0 && ry < 0, "遠回りの像の赤い点は左下（右上の点が 180° 回った所。鏡なら左上か右下）")
                    check(uy < 0 && abs(ux) < 2 && qx > 0 && abs(qy) < 2, "立体の配置：上の玉は下に、右の玉は右のまま（＝裏側から見た形を 180° 回した像）")
                } else {
                    check(rn > 0 && rx > 0 && ry > 0, "近い道の像の赤い点は右上（正立）")
                    check(uy > 0 && abs(ux) < 2 && qx > 0 && abs(qy) < 2, "立体の配置：上の玉は上に、右の玉は右に")
                }
            }
        }
        // ③ 北極では空全体が南極の玉（距離 π、|sin π| = 0 で見かけの大きさは無限）
        r.set = .plain; r.set.shell = false; r.set.eq = false
        r.cam = Camera()
        let A = shot(r); r.set.hideLabels = ["S"]; let B = shot(r)
        let m = diffMask(A, B); let cover = Double(m.filter { $0 }.count) / Double(m.count)
        check(cover > 0.999, String(format: "北極（アナ極）に立つと、南極の玉が空全体をおおう（画面の %.2f%%）", cover * 100))
    }

    // ---- 描き方を速くした時に、絵が変わっていないかを比べる（`--ref save 保存先` で保存、`--ref check 保存先` で比べる）----
    static func refScenes() -> [(String, (inout Settings, inout Camera) -> Void)] { [
        ("球層の海", { _, c in c.walk([0, 0, 1], 0.4) }),
        ("球層・立体・壮大", { s, c in s.shellSolid = true; s.grand = true; c.az = -50; c.el = 25; c.walk([0, 0, 1], 1.3) }),
        ("殻の見える距離 1・見回し", { s, c in s.shellRange = 1; c.hy = 70; c.hp = -20; c.walk([0, 0, 1], 2.2) }),
        ("南極の近く", { s, c in s.shellRange = 6; c.el = -40; c.walk([0, 0, 1], 2.9) }),
    ] }
    static func ref(_ mode: String, _ path: String) {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev) else { return }
        let w = 960, h = 600; var all: [Float] = []
        for (_, f) in refScenes() { r.set = .plain; r.cam = Camera(); f(&r.set, &r.cam); all += r.renderOffscreen(width: w, height: h) }
        if mode == "save" { all.withUnsafeBytes { try! Data($0).write(to: URL(fileURLWithPath: path)) }; print("保存：\(path)"); return }
        let old = try! Data(contentsOf: URL(fileURLWithPath: path)).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        let n = w * h * 4
        for (k, (name, _)) in refScenes().enumerated() {
            var mx: Float = 0, sum: Float = 0, big = 0
            for i in (k * n)..<((k + 1) * n) { let d = abs(all[i] - old[i]); mx = max(mx, d); sum += d; if d > 1.0 / 255 { big += 1 } }
            print(String(format: "  %@：色のちがい 最大 %.2e・平均 %.2e（0〜1 の色で）、1/255 をこえる値 %d 個（%d 画素の中）", name, mx, sum / Float(n), big, w * h))
        }
    }

    /// ウェブ版の画素との比べ：refs/ に、ウェブ版（s3walk.html、内蔵ブラウザ）で同じ場面を 429×537 で描いた画素（32 画素おき、8 ビット）を置いてある。
    ///   軽い線だけの場面は、ウェブ版が「同じ道のりの層（赤道の膜と赤道の軽い線）」の片方を丸めしだいで落とすので（web_lite.txt）、
    ///   ウェブ版の式を Python で一から計算した色（py_lite.txt、両方重ねる）と比べる
    ///   ファイル名 → 場面（アナ極から方位 az・仰角 el へ s 歩く。自分の玉だけ、極の目印は点なので無し）
    static let webScenes: [(String, String, (inout Settings, inout Camera) -> Void)] = [
        ("web_shell.txt", "球層（方位 30° へ 0.4）", { _, c in c.walk([0, 0, 1], 0.4) }),
        ("web_fish.txt", "魚眼レンズ・視野 220°（球層、方位 30° へ 0.4）", { s, c in s.lens = 1; s.fov = 220; c.walk([0, 0, 1], 0.4) }),
        ("web_pano.txt", "360° レンズ（球層、方位 30° へ 0.4）", { s, c in s.lens = 2; c.walk([0, 0, 1], 0.4) }),
        ("web_circ.txt", "経線・赤道の輪＋赤道の膜（球層なし、方位 30°・仰角 10° へ 0.7）", { s, c in s.shell = false; s.eq = true; s.circ = true; c.el = 10; c.walk([0, 0, 1], 0.7) }),
        ("web_room.txt", "120 胞体の部屋の辺（球層なし、方位 45°・仰角 −15° へ 0.5）", { s, c in s.shell = false; s.eq = false; s.room = true; s.roomLines = false; c.az = 45; c.el = -15; c.walk([0, 0, 1], 0.5) }),
        ("web_crisp_shell.txt", "くっきり（線 1.8 画素）・球層（方位 30° へ 0.4）", { s, c in s.lineCrisp = true; s.lineW = 1.8; c.walk([0, 0, 1], 0.4) }),
        ("web_crisp_lite.txt", "くっきり（線 1.8 画素）・軽い線と赤道の膜（方位 30°・仰角 10° へ 1.0）", { s, c in s.lineCrisp = true; s.lineW = 1.8; s.shell = false; s.lite = true; s.webTies = true; c.el = 10; c.walk([0, 0, 1], 1.0) }),
        ("web_shell_lite.txt", "球層＋軽い線（方位 30° へ 0.4。同じ道のりの層の落とし方もウェブ版に合わせて）", { s, c in s.lite = true; s.webTies = true; c.walk([0, 0, 1], 0.4) }),
        ("py_lite.txt", "軽い線だけ（方位 30°・仰角 20° へ 1.2。refs/lite_ref.py で一から計算した色と）", { s, c in s.shell = false; s.lite = true; c.el = 20; c.walk([0, 0, 1], 1.2) }),
    ]
    /// 合わない時の手がかり探し（`--webprobe`）：軽い線だけの場面を、条件を変えて比べる
    static func webprobe(_ r: Renderer) {
        let web = try! String(contentsOf: refsDir().appendingPathComponent("web_lite.txt"), encoding: .utf8).split(separator: ",").map { Int($0.trimmingCharacters(in: .whitespacesAndNewlines))! }
        let vars: [(String, (inout Settings, inout Camera) -> Void)] = [
            ("そのまま", { s, c in s.shell = false; s.lite = true; c.el = 20; c.walk([0, 0, 1], 1.2) }),
            ("水平に歩いてから仰角", { s, c in s.shell = false; s.lite = true; c.walk([0, 0, 1], 1.2); c.el = 20 }),
            ("遠近なし", { s, c in s.shell = false; s.lite = true; s.depth = 0; c.el = 20; c.walk([0, 0, 1], 1.2) }),
            ("膜なし", { s, c in s.shell = false; s.lite = true; s.eq = false; c.el = 20; c.walk([0, 0, 1], 1.2) }),
            ("仰角 0", { s, c in s.shell = false; s.lite = true; c.walk([0, 0, 1], 1.2) }),
        ]
        for (name, f) in vars {
            r.set = .plain; r.set.poles = false; r.cam = Camera(); f(&r.set, &r.cam)
            let w = 429, h = 537, px = r.renderOffscreen(width: w, height: h)
            var k = 0, over = 0
            for y in stride(from: 10, to: h, by: 32) { for x in stride(from: 10, to: w, by: 32) { for c in 0..<3 { if abs(Int((px[(y * w + x) * 4 + c] * 255).rounded()) - web[k]) > 3 { over += 1 }; k += 1 } } }
            print("  \(name)：3 をこえる値 \(over) 個")
        }
    }
    static func refsDir() -> URL {
        // 実行ファイルの場所から、パッケージのフォルダ（refs/ がある所）を探す
        var u = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for _ in 0..<6 { if FileManager.default.fileExists(atPath: u.appendingPathComponent("refs").path) { return u.appendingPathComponent("refs") }; u.deleteLastPathComponent() }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("refs")
    }
    /// 戻り値：すべての場面で、ちがいが 3 をこえる値が無いか
    @discardableResult static func webcmp(_ r: Renderer) -> Bool {
        var allOK = true
        for (file, name, f) in webScenes {
            guard let txt = try? String(contentsOf: refsDir().appendingPathComponent(file), encoding: .utf8) else { print("  ？ \(file) が無い"); continue }
            let web = txt.split(separator: ",").map { Int($0.trimmingCharacters(in: .whitespacesAndNewlines))! }
            let w = 429, h = 537
            r.set = .plain; r.set.poles = false; r.cam = Camera(); f(&r.set, &r.cam)
            let px = r.renderOffscreen(width: w, height: h)
            var k = 0, mx = 0, sum = 0, n = 0, over = 0
            for y in stride(from: 10, to: h, by: 32) { for x in stride(from: 10, to: w, by: 32) {
                var line = ""
                for c in 0..<3 { let v = Int((max(0, min(1, px[(y * w + x) * 4 + c])) * 255).rounded()); let d = abs(v - web[k]); mx = max(mx, d); sum += d; n += 1; if d > 3 { over += 1; line = "(\(x),\(y))" }; k += 1 }
                if !line.isEmpty && CommandLine.arguments.contains("--detail") { let i = (y * w + x) * 4; print("     ちがう画素 \(line)：ネイティブ \(Int(px[i] * 255)),\(Int(px[i + 1] * 255)),\(Int(px[i + 2] * 255))　ウェブ \(web[k - 3]),\(web[k - 2]),\(web[k - 1])") }
            } }
            let ok = mx <= 4; if !ok { allOK = false }   // 4 までは丸めのちがい（float の計算順）
            check(ok, String(format: "%@：%@（%d 画素 × RGB、ちがい 最大 %d・平均 %.2f、0〜255）", file.hasPrefix("py") ? "一から計算した色と同じ" : "ウェブ版と同じ色", name, n / 3, mx, Double(sum) / Double(n)))
        }
        return allOK
    }

    /// 絵のモードの確かめ（`--picstats`）：アナ極から東 +x へ 0.5 歩いて +x（🐰）を見る。玉のまわり（半径 60）の四つの角の平均の色・赤い点
    static func picStats() {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev) else { return }
        r.set = .plain; r.set.shell = false; r.set.lite = true; r.set.foot = false; r.set.mk = 1
        r.cam = Camera(); r.cam.az = 0; r.cam.walk([0, 0, 1], 0.5)
        let w = 429, h = 537, px = r.renderOffscreen(width: w, height: h)
        var q = [[Double]](repeating: [0, 0, 0, 0], count: 4); var rx = 0.0, ry = 0.0, rn = 0
        for y in 0..<h { for x in 0..<w {
            let i = (y * w + x) * 4, R = Double(px[i]) * 255, G = Double(px[i + 1]) * 255, B = Double(px[i + 2]) * 255
            let dx = x - 214, dy = y - 268
            if dx * dx + dy * dy < 3600 { let k = (dx >= 0 ? 1 : 0) + (dy >= 0 ? 2 : 0); q[k][0] += R; q[k][1] += G; q[k][2] += B; q[k][3] += 1 }
            if R - max(G, B) > 60 && dx * dx + dy * dy < 8100 { rx += Double(dx); ry += Double(dy); rn += 1 }
        } }
        print("四つの角：", q.map { String(format: "(%.1f, %.1f, %.1f)", $0[0] / $0[3], $0[1] / $0[3], $0[2] / $0[3]) }.joined(separator: " "))
        print(rn > 0 ? String(format: "赤い点：(%.1f, %.1f) %d 画素", rx / Double(rn), ry / Double(rn), rn) : "赤い点：なし")
    }

    /// 地図の 1 コマの時間（CPU で線を作る＋GPU）（`--mapbench`）
    /// 地図の重さ：前の描き方（画面の大きさ・4 倍マルチサンプル）と、今の描き方（縦横 2 倍に描いて縮める）の GPU の時間を比べる
    /// 超球の試作の重さ：左（2 倍に描いて縮める）・右を、窓の半分くらいの大きさ（1600×2000 画素）で
    static func hyperBench() {
        // 大きさを変えて測る時：S3_BENCH="幅,高さ"（画素）
        let bsz = (ProcessInfo.processInfo.environment["S3_BENCH"] ?? "").split(separator: ",").compactMap { Int($0) }
        let bw = bsz.count == 2 ? bsz[0] : 1600, bh = bsz.count == 2 ? bsz[1] : 2000
        // ダイブの重さを見せ方（緯度・経度・全部…）で比べる時：S3_DIVEBENCH=1（ヘビーも：S3_DIVEBENCH=heavy）
        if let db = ProcessInfo.processInfo.environment["S3_DIVEBENCH"] {
            HyperLabRenderer.benchSkip = ProcessInfo.processInfo.environment["S3_SKIP"] ?? ""
            for (name, cm, dt, third) in [("緯度", 0, 0.65, false), ("経度", 1, 0.65, false), ("両方", 2, 0.65, false), ("全部", 4, 0.65, false),
                                          ("緯度・三人称", 0, 1.0, true), ("全部・三人称", 4, 1.0, true), ("緯度・寄り切る", 0, 1.0, false), ("全部・寄り切る", 4, 1.0, false)] as [(String, Int, Double, Bool)] {
                let st = HyperLabState(); st.coordModel = cm; st.spaceMode = 1; st.heavy = db == "heavy"
                guard let r = HyperLabRenderer(side: .right, state: st, view: nil) else { continue }
                var c = Camera(); c.az = 50; var tr: [SIMD4<Double>] = []
                for _ in 0..<120 { let L = c.lookFrame().L; c.w.p = nrm(c.w.p + L * 0.01); orthoFrame(&c.w); tr.append(c.w.p) }
                let F = c.viewFrame()
                r.walkOverride = { .init(trail: tr, pos: c.w.p, head: c.lookFrame().L, space: true, fwd: c.w.f, vR: F.R, vU: F.U, vL: F.L, fov: 70) }
                if third { st.diveThird = true; st.diveT = 1; st.diveManual = true; st.tickDive(0) } else { st.diveT = dt }
                st.bump()
                let (g, cp) = r.bench(bw, bh)
                print(String(format: "ダイブ %@：GPU %.2f ms・CPU %.2f ms / コマ", name, g, cp))
            }
            return
        }
        for (name, setup) in [("ふつう", { (s: HyperLabState) in }), ("光沢 0・座標軸なし・跡なし", { (s: HyperLabState) in s.gloss = 0; s.axes = false; s.walk = false; s.marksOn = false }), ("宇宙", { (s: HyperLabState) in s.spaceMode = 1 }), ("詰める・内側 4 層", { (s: HyperLabState) in s.fillOn = true; s.fillA = 0; s.fillLayers = 4 }), ("詰める・内側 11 層", { (s: HyperLabState) in s.fillOn = true; s.fillA = 0; s.fillLayers = 11 })] as [(String, (HyperLabState) -> Void)] {
            for side in [HyperLabRenderer.Side.left, .right] {
                let st = HyperLabState(); setup(st)
                guard let r = HyperLabRenderer(side: side, state: st, view: nil) else { continue }
                let (g, c) = r.bench(bw, bh)
                print(String(format: "%@・%@：GPU %.2f ms・CPU %.2f ms / コマ", name, side == .left ? "左" : "右", g, c))
            }
        }
        // 今いる所の印の重さ（歩いた跡つき。三人称のダイブで寄り切った所＝彗星が画面の上でいちばん大きい所も）
        for (name, cur, third) in [("印：さんぽ", 0, false), ("印：光の彗星", 1, false), ("印：線の彗星", 2, false), ("印：光の彗星・三人称", 1, true), ("印：線の彗星・三人称", 2, true)] {
            let st = HyperLabState(); st.cursor = cur
            guard let r = HyperLabRenderer(side: .right, state: st, view: nil) else { continue }
            var c = Camera(); c.az = 50; var tr: [SIMD4<Double>] = []
            for _ in 0..<120 { let L = c.lookFrame().L; c.w.p = nrm(c.w.p + L * 0.01); orthoFrame(&c.w); tr.append(c.w.p) }
            let F = c.viewFrame()
            r.walkOverride = { .init(trail: tr, pos: c.w.p, head: c.lookFrame().L, space: false, fwd: c.w.f, vR: F.R, vU: F.U, vL: F.L, fov: 70) }
            if third { st.diveThird = true; st.diveT = 1; st.diveManual = true; st.tickDive(0) }
            st.bump()
            let (g, cp) = r.bench(bw, bh)
            print(String(format: "%@・右：GPU %.2f ms・CPU %.2f ms / コマ", name, g, cp))
        }
        let st = HyperLabState(); if let r = HyperLabRenderer(side: .left, state: st, view: nil) {
            let t0 = CACurrentMediaTime(); for k in 0..<10 { st.zw = Double(k) * 0.05; r.buildLeftForBench() }
            print(String(format: "左の輪を作り直す（Z-W を変えた時）：%.1f ms / 回", (CACurrentMediaTime() - t0) * 100))
        }
    }
    /// 地図の色：前の描き方（画面の大きさ・4 倍マルチサンプル）と今（縦横 2 倍に描いて縮める）で同じ絵を描き、色の鮮やかさを比べる
    static func mapColorCompare(_ dir: String) {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev), let q = dev.makeCommandQueue() else { return }
        r.set = Settings(); r.cam = Camera(); r.journey = Journey(); r.walking = true; while r.journey.dist < 3 { r.step(1.0 / 60) }; r.walking = false
        let W = 1000, H = 1100, fmt = MTLPixelFormat.rgba16Float
        func tex(_ ms: Bool, _ f: MTLPixelFormat = fmt) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: W, height: H, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = ms ? .private : .shared
            if ms { d.textureType = .type2DMultisample; d.sampleCount = 4 }
            return dev.makeTexture(descriptor: d)!
        }
        func read(_ t: MTLTexture) -> [Float] {
            var h = [Float16](repeating: 0, count: W * H * 4)
            t.getBytes(&h, bytesPerRow: W * 8, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
            return h.map { Float($0) }
        }
        func stat(_ px: [Float]) -> String {
            var n = 0, sat = 0.0, lum = 0.0, rn = 0, rsat = 0.0, rpk = 0.0
            for i in stride(from: 0, to: px.count, by: 4) {
                let rr = Double(px[i]), g = Double(px[i + 1]), b = Double(px[i + 2]), mx = max(rr, g, b), mn = min(rr, g, b)
                if mx > 0.25 { n += 1; sat += (mx - mn) / mx; lum += mx }
                if rr > 0.25 && rr > g * 1.6 && rr > b * 1.6 { rn += 1; rsat += (mx - mn) / mx; rpk += rr }
            }
            return String(format: "明るい画素 %d 鮮やかさ %.3f 明るさ %.3f ／ 赤い画素 %d 鮮やかさ %.3f 明るさ %.3f", n, sat / Double(max(1, n)), lum / Double(max(1, n)), rn, rsat / Double(max(1, rn)), rpk / Double(max(1, rn)))
        }
        for slot in [0, 1] {
            let m = MapRenderer(world: r, slot: slot); m.backingScale = 2
            let out = tex(false), ms = tex(true), dep = tex(true, .depth32Float)
            var cb = q.makeCommandBuffer()!
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = ms; rp.colorAttachments[0].resolveTexture = out; rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .multisampleResolve
            rp.colorAttachments[0].clearColor = MTLClearColor(red: 0x03 / 255.0, green: 0x07 / 255.0, blue: 0x12 / 255.0, alpha: 1)
            rp.depthAttachment.texture = dep; rp.depthAttachment.loadAction = .clear; rp.depthAttachment.storeAction = .dontCare; rp.depthAttachment.clearDepth = 1
            _ = m.encode(cb, rp, fmt, 4, Double(W), Double(H)); cb.commit(); cb.waitUntilCompleted()
            let a = read(out)
            let out2 = tex(false); cb = q.makeCommandBuffer()!; m.superSample = 2; _ = m.encodeSS(cb, into: out2, fmt: fmt); cb.commit(); cb.waitUntilCompleted()
            let b = read(out2)
            print("地図 \(slot + 1) 前（そのまま＋4 倍）：" + stat(a)); print("地図 \(slot + 1) 今（2 倍に描いて縮める）：" + stat(b))
        }
    }
    static func mapSSBench() {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev), let q = dev.makeCommandQueue() else { return }
        r.set = Settings(); r.cam = Camera(); r.journey = Journey(); r.walking = true; while r.journey.dist < 20 { r.step(1.0 / 60) }; r.walking = false
        let W = 1000, H = 1300, fmt = MTLPixelFormat.rgba16Float                        // Mac の地図の窓くらい（画素）・EDR の形式
        func tex(_ f: MTLPixelFormat, _ ms: Bool) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: W, height: H, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
            if ms { d.textureType = .type2DMultisample; d.sampleCount = 4 }
            return dev.makeTexture(descriptor: d)!
        }
        let out = tex(fmt, false), msC = tex(fmt, true), msD = tex(.depth32Float, true)
        for slot in [0, 1] {
            let m = MapRenderer(world: r, slot: slot); m.backingScale = 2
            func run(_ ss: Bool) -> Double {
                var g = 0.0
                for i in 0..<40 {
                    r.cam.walk([0, 0, 1], 0.01)
                    let cb = q.makeCommandBuffer()!
                    if ss { m.superSample = 2; _ = m.encodeSS(cb, into: out, fmt: fmt) }
                    else {
                        let rp = MTLRenderPassDescriptor()
                        rp.colorAttachments[0].texture = msC; rp.colorAttachments[0].resolveTexture = out; rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .multisampleResolve
                        rp.depthAttachment.texture = msD; rp.depthAttachment.loadAction = .clear; rp.depthAttachment.storeAction = .dontCare; rp.depthAttachment.clearDepth = 1
                        _ = m.encode(cb, rp, fmt, 4, Double(W), Double(H))
                    }
                    cb.commit(); cb.waitUntilCompleted()
                    if i >= 10 { g += (cb.gpuEndTime - cb.gpuStartTime) * 1000 }
                }
                return g / 30
            }
            let a = run(false), b = run(true)
            print(String(format: "地図 %d：前（画面の大きさ・4 倍マルチサンプル）GPU %.2f ms/コマ、今（2 倍に描いて縮める）GPU %.2f ms/コマ（%.1f 倍）", slot + 1, a, b, b / max(0.001, a)))
        }
    }
    static func mapBench() {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev) else { return }
        r.set = Settings(); r.cam = Camera(); r.journey = Journey(); r.walking = true; while r.journey.dist < 20 { r.step(1.0 / 60) }; r.walking = false
        for r4 in [false, true] {
        r.set.rainbow4 = r4; r.set.mapFollow = false; r.set.map2Follow = true
        print(r4 ? "4 方向レインボー" : "レインボー")
        for (name, slot) in [("地図 1（ふつう・全体）", 0), ("地図 2（自分中心・全体）", 1)] {
            let m = MapRenderer(world: r, slot: slot); m.backingScale = 2
            _ = m.renderOffscreen(width: 1600, height: 1300)
            var cpu = 0.0, gpu = 0.0
            for _ in 0..<30 { r.cam.walk([0, 0, 1], 0.01); _ = m.renderOffscreen(width: 1600, height: 1300); cpu += m.lastCPU; gpu += m.lastGPU }
            print(String(format: "%@：CPU %.2f ms・GPU %.2f ms/コマ（1600×1300）", name, cpu / 30, gpu / 30))
        }
        }
    }

    /// 静かモードの見積もり（`--quietbench`）：あなたの設定のまま、景色の 1 コマの GPU の時間と、1 秒あたりの GPU の使用の割合（時間 × fps）
    static func quietBench() {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev) else { return }
        var us = Settings()
        if let d = UserDefaults(suiteName: "io.github.nonisgh.s3walk")?.dictionary(forKey: Store.key)?["set"] as? [String: Any] { us.load(d) }
        let (W, H) = (2800, 2000)                                 // 地図とパネルを並べた時の景色（Retina の画素）
        print("GPU：\(dev.name)　景色 \(W)×\(H)・あなたの設定")
        for (name, fps, sc, f) in [("今（60 fps・細かさ 0.9）", 60.0, 0.9, { (_: inout Settings) in }),
                                   ("60 fps・細かさ 0.5", 60.0, 0.5, { (_: inout Settings) in }),
                                   ("30 fps・細かさ 0.5", 30.0, 0.5, { (_: inout Settings) in }),
                                   ("30 fps・細かさ 0.4", 30.0, 0.4, { (_: inout Settings) in }),
                                   ("30 fps・細かさ 0.5・殻 12 まで", 30.0, 0.5, { (s: inout Settings) in s.shCap = min(s.shCap, 12) }),
                                   ("24 fps・細かさ 0.45", 24.0, 0.45, { (_: inout Settings) in }),
                                   ("4 方向レインボー・今（60 fps・0.9）", 60.0, 0.9, { (s: inout Settings) in s.shAxis = false; s.rainbow4 = true }),
                                   ("4 方向レインボー・静か（30 fps・0.4）", 30.0, 0.4, { (s: inout Settings) in s.shAxis = false; s.rainbow4 = true }),
                                   ("4 方向レインボー・静か・重ねる殻 12", 30.0, 0.4, { (s: inout Settings) in s.shAxis = false; s.rainbow4 = true; s.shCap = 12 }),
                                   ("4 方向レインボー・静か（30 fps・0.3）", 30.0, 0.3, { (s: inout Settings) in s.shAxis = false; s.rainbow4 = true }),
                                   ("4 方向レインボー・静かモードの自動（画質 0.4 × 0.78）", 30.0, 0.312, { (s: inout Settings) in s.shAxis = false; s.rainbow4 = true })] as [(String, Double, Double, (inout Settings) -> Void)] {
            r.set = us; f(&r.set); r.set.autoQ = false; r.cam = Camera(); r.cam.walk([0, 0, 1], 0.4)
            r.sceneScale = r.set.cine ? sc : 1
            let w = r.set.cine ? W : Int(Double(W) * sc), h = r.set.cine ? H : Int(Double(H) * sc)
            let ms = r.benchmark(width: w, height: h, frames: 60)
            print(String(format: "  %@：%.2f ms/コマ → GPU %.0f%%（%.0f fps）", name, ms, ms * fps / 10, fps))
        }
        // 1440p まで：画面全体（仕上げ・星を含む）を高さ 1440 相当に縮め、景色の画素の数は同じに（4K の画面 4096×2254 の景色 2800×2000 なら 0.64 倍）
        for q in [0.4, 0.5] {
            let k = 1440.0 / 2254.0, w = Int(Double(W) * k), h = Int(Double(H) * k)
            r.set = us; r.set.autoQ = false; r.cam = Camera(); r.cam.walk([0, 0, 1], 0.4)
            r.sceneScale = r.set.cine ? min(1, q / k) : 1
            let ms = r.benchmark(width: r.set.cine ? w : Int(Double(w) * q / k), height: r.set.cine ? h : Int(Double(h) * q / k), frames: 60)
            print(String(format: "  1440p まで・30 fps・画質 %.1f（景色の画素は同じ）：%.2f ms/コマ → GPU %.0f%%", q, ms, ms * 3))
        }
        r.sceneScale = 1
        r.set = us; r.cam = Camera(); r.journey = Journey(); r.walking = true; while r.journey.dist < 8 { r.step(1.0 / 60) }; r.walking = false
        for r4 in [false, true] {
            r.set.shAxis = false; r.set.rainbow4 = r4
            let m = MapRenderer(world: r, slot: 0); m.backingScale = 2
            _ = m.renderOffscreen(width: 1000, height: 1300)
            var gpu = 0.0, cpu = 0.0
            for _ in 0..<20 { r.cam.walk([0, 0, 1], 0.01); _ = m.renderOffscreen(width: 1000, height: 1300); gpu += m.lastGPU; cpu += m.lastCPU }
            print(String(format: "  地図 1 枚（1000×1300）%@：GPU %.2f ms・CPU %.2f ms/コマ → 60 fps で GPU %.0f%%・CPU %.0f%%、20 fps で GPU %.0f%%・CPU %.0f%%", r4 ? "・4 方向レインボー" : "・レインボー", gpu / 20, cpu / 20, gpu / 20 * 6, cpu / 20 * 6, gpu / 20 * 2, cpu / 20 * 2))
        }
    }

    /// 地図の明るさ（`--mapstats`）：ウェブ版と同じ 600×500・元の向き・殻と赤道の膜だけで、平均の色・明るい画素の数・明るさの中央値
    static func mapStats() {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev) else { return }
        for glow in [0.0, 0.4] {
            r.set = Settings(); r.set.glow = glow; r.set.mapTrail = false; r.set.foot = false; r.set.mapAxes = false; r.set.poles = false; r.set.selfBall = false
            r.cam = Camera(); r.journey = Journey()
            let m = MapRenderer(world: r, slot: 0); m.backingScale = 1; m.home()
            let (px, _) = m.renderOffscreen(width: 600, height: 500)
            var sum = [0.0, 0, 0], mx = 0; var lit: [Double] = []
            for i in 0..<(600 * 500) { for c in 0..<3 { sum[c] += Double(px[i * 4 + c]); mx = max(mx, Int(px[i * 4 + c])) }
                let l = 0.3 * Double(px[i * 4]) + 0.59 * Double(px[i * 4 + 1]) + 0.11 * Double(px[i * 4 + 2]); if l > 40 { lit.append(l) } }
            lit.sort()
            print(String(format: "にじみ %.1f：平均 (%.2f, %.2f, %.2f)・最大 %d・明るい画素 %d・中央値 %.1f・90%% %.1f", glow, sum[0] / 3e5, sum[1] / 3e5, sum[2] / 3e5, mx, lit.count, lit[lit.count / 2], lit[Int(Double(lit.count) * 0.9)]))
        }
    }

    /// アプリのアイコン（`--icon 保存先.png`、1024×1024）：アプリ自身の S³ の地図（軸色の殻を重ねたもの・光る軌跡）を、宇宙の背景の角丸の板に
    /// アイコンの案（--iconpop 出力 線の太さ 殻の数 明るさ）：今のアイコン（地図の球）を、線を太く・明るくして、光の彗星を足す。設定は読まず・書かない
    static func iconPop(_ path: String, thick: Double, shells: Int, bright: Double) {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev) else { return }
        let m = MapRenderer(world: r); m.backingScale = thick
        r.set = .plain; r.set.shellN = shells; r.set.mapAxes = false; r.set.poles = false; r.set.trailLight = false; r.set.selfBall = false; r.set.mapBright = bright
        r.startPath(.spiral); for _ in 0..<520 { r.step(1.0 / 60) }; r.pathMode = .none
        r.journey.trail = []; r.journey.foot = []
        m.home()
        let S = 1024, mapS = 1200
        let (px0, _) = m.renderOffscreen(width: mapS, height: mapS)
        var px = px0
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let mapCtx = CGContext(data: &px, width: mapS, height: mapS, bitsPerComponent: 8, bytesPerRow: mapS * 4, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        guard let mapImg = mapCtx.makeImage(), let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: S * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        // Mac の決まりの大きさ（1024 の中の 824 の角丸。次元おりがみと同じ）
        let inset = CGFloat(S) * 100 / 1024, rect = CGRect(x: inset, y: inset, width: CGFloat(S) - 2 * inset, height: CGFloat(S) - 2 * inset)
        let shape = CGPath(roundedRect: rect, cornerWidth: CGFloat(S) * 185 / 1024, cornerHeight: CGFloat(S) * 185 / 1024, transform: nil)
        ctx.addPath(shape); ctx.clip()
        let grad = CGGradient(colorsSpace: cs, colors: [CGColor(srgbRed: 0.20, green: 0.10, blue: 0.42, alpha: 1), CGColor(srgbRed: 0.03, green: 0.03, blue: 0.12, alpha: 1)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(grad, startCenter: CGPoint(x: rect.midX, y: rect.midY + rect.height * 0.12), startRadius: 0, endCenter: CGPoint(x: rect.midX, y: rect.midY), endRadius: rect.width * 0.75, options: [.drawsAfterEndLocation])
        var x: UInt64 = 0x9E3779B97F4A7C15
        func rnd() -> CGFloat { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return CGFloat(x % 100_000) / 100_000 }
        for _ in 0..<160 { let p = CGPoint(x: rect.minX + rnd() * rect.width, y: rect.minY + rnd() * rect.height), b = rnd(), rr = b > 0.95 ? 3.5 : b > 0.8 ? 2.2 : 1.3
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.25 + 0.6 * b * b)); ctx.fillEllipse(in: CGRect(x: p.x - rr, y: p.y - rr, width: 2 * rr, height: 2 * rr)) }
        ctx.setBlendMode(.screen)
        let ms = rect.width * 1.12
        for _ in 0..<3 { ctx.draw(mapImg, in: CGRect(x: rect.midX - ms / 2, y: rect.midY - ms / 2, width: ms, height: ms)) }   // 重ねて明るく（ポップに）
        // 光の彗星：左上から弧を描いて球の前を横切り、右下の手前で頭が光る
        let a = CGPoint(x: rect.minX + rect.width * 0.12, y: rect.minY + rect.height * 0.70), cP = CGPoint(x: rect.midX - rect.width * 0.05, y: rect.minY + rect.height * 0.40), h = CGPoint(x: rect.minX + rect.width * 0.74, y: rect.minY + rect.height * 0.36)
        func bez(_ t: CGFloat) -> CGPoint { let u = 1 - t; return CGPoint(x: u * u * a.x + 2 * u * t * cP.x + t * t * h.x, y: u * u * a.y + 2 * u * t * cP.y + t * t * h.y) }
        let n = 120, W = CGFloat(S)
        for pass in 0..<2 {                                               // 1 回目：色のにじみ（太く水色）、2 回目：白い芯
            for i in 0..<n {
                let t0 = CGFloat(i) / CGFloat(n), t1 = CGFloat(i + 1) / CGFloat(n), k = pow(t1, 1.7)
                let w = pass == 0 ? W * (0.008 + 0.06 * k) : W * (0.003 + 0.022 * k)
                ctx.setStrokeColor(pass == 0 ? CGColor(srgbRed: 0.45, green: 0.85, blue: 1, alpha: 0.10 + 0.35 * k) : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.15 + 0.85 * k))
                ctx.setLineWidth(w); ctx.setLineCap(.round); ctx.move(to: bez(t0)); ctx.addLine(to: bez(t1)); ctx.strokePath()
            }
        }
        let glow = CGGradient(colorsSpace: cs, colors: [CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), CGColor(srgbRed: 0.75, green: 0.95, blue: 1, alpha: 0.9), CGColor(srgbRed: 0.35, green: 0.7, blue: 1, alpha: 0.35), CGColor(srgbRed: 0.3, green: 0.5, blue: 1, alpha: 0)] as CFArray, locations: [0, 0.18, 0.45, 1])!
        ctx.drawRadialGradient(glow, startCenter: h, startRadius: 0, endCenter: h, endRadius: W * 0.13, options: [])
        ctx.setBlendMode(.normal)
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); ctx.fillEllipse(in: CGRect(x: h.x - W * 0.022, y: h.y - W * 0.022, width: W * 0.044, height: W * 0.044))
        guard let img = ctx.makeImage(), let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
        print("アイコン：\(path)")
    }
    static func icon(_ path: String) {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev) else { return }
        let m = MapRenderer(world: r); m.backingScale = 1
        r.set = .plain; r.set.shellN = 6; r.set.mapAxes = false; r.set.poles = false; r.set.trailLight = true; r.set.selfBall = true
        r.startPath(.spiral); for _ in 0..<520 { r.step(1.0 / 60) }; r.pathMode = .none
        m.home()
        let S = 1024, mapS = 1200
        let (px0, _) = m.renderOffscreen(width: mapS, height: mapS)
        var px = px0
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let mapCtx = CGContext(data: &px, width: mapS, height: mapS, bitsPerComponent: 8, bytesPerRow: mapS * 4, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        guard let mapImg = mapCtx.makeImage(), let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: S * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        let inset = CGFloat(S) * 0.09, rect = CGRect(x: inset, y: inset, width: CGFloat(S) - 2 * inset, height: CGFloat(S) - 2 * inset)
        let shape = CGPath(roundedRect: rect, cornerWidth: rect.width * 0.225, cornerHeight: rect.width * 0.225, transform: nil)
        ctx.addPath(shape); ctx.clip()
        let grad = CGGradient(colorsSpace: cs, colors: [CGColor(srgbRed: 0.12, green: 0.08, blue: 0.30, alpha: 1), CGColor(srgbRed: 0.01, green: 0.02, blue: 0.07, alpha: 1)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(grad, startCenter: CGPoint(x: rect.midX, y: rect.midY + rect.height * 0.12), startRadius: 0, endCenter: CGPoint(x: rect.midX, y: rect.midY), endRadius: rect.width * 0.75, options: [.drawsAfterEndLocation])
        var x: UInt64 = 0x9E3779B97F4A7C15
        func rnd() -> CGFloat { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return CGFloat(x % 100_000) / 100_000 }
        for _ in 0..<260 { let p = CGPoint(x: rect.minX + rnd() * rect.width, y: rect.minY + rnd() * rect.height), b = rnd(), rr = b > 0.95 ? 3.0 : b > 0.8 ? 1.8 : 1.1
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.25 + 0.6 * b * b)); ctx.fillEllipse(in: CGRect(x: p.x - rr, y: p.y - rr, width: 2 * rr, height: 2 * rr)) }
        ctx.setBlendMode(.screen)                                          // 地図の暗い背景は、宇宙の板に溶けこませる
        let ms = rect.width * 1.12
        ctx.draw(mapImg, in: CGRect(x: rect.midX - ms / 2, y: rect.midY - ms / 2, width: ms, height: ms))
        ctx.draw(mapImg, in: CGRect(x: rect.midX - ms / 2, y: rect.midY - ms / 2, width: ms, height: ms))
        ctx.setBlendMode(.normal)
        ctx.resetClip(); ctx.addPath(shape); ctx.setStrokeColor(CGColor(srgbRed: 0.65, green: 0.55, blue: 0.98, alpha: 0.55)); ctx.setLineWidth(6); ctx.strokePath()
        guard let img = ctx.makeImage(), let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
        print("アイコン：\(path)")
    }
    /// ターンの道の点を JSON で（`--turndump half|tour smooth|sharp コマ数 ds 何コマおき`）。ウェブ版の同じ道と比べる用（S³ の点・S² の点・体の前）
    static func turnDump(_ mode: String, _ sharp: Bool, _ n: Int, _ ds: Double, _ every: Int) {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev) else { return }
        r.set = .plain; r.set.turnSharp = sharp; r.startPath(mode == "half" ? .half : .tour)
        var out: [[Double]] = []
        for i in 1...n {
            r.turnStep(ds)
            if i % every == 0 { let p = r.cam.w.p, q = r.journey.w2.p, f = r.cam.w.f; out.append([p.x, p.y, p.z, p.w, q.x, q.y, q.z, f.x, f.y, f.z, f.w]) }
        }
        print("[" + out.map { "[" + $0.map { String($0) }.joined(separator: ",") + "]" }.joined(separator: ",") + "]")
    }
    /// 地図を PNG に（`--mappng 保存先のフォルダ`）。名前の札は点で印
    /// 確かめ：あなたの設定と今いる所で、地図だけを PNG に（色の見比べ用）。name：ファイル名
    static func mapUserPNG(_ path: String) {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev) else { return }
        let m = MapRenderer(world: r); m.backingScale = 2
        if let d = UserDefaults.standard.dictionary(forKey: Store.key) {
            var us = Settings(); us.load((d["set"] as? [String: Any]) ?? [:]); r.set = us
            if ProcessInfo.processInfo.environment["S3_SPACE"] != nil { r.set.space = true }   // 確かめ用：宇宙の背景の時の地図
            func v4(_ k: String) -> V4? { (d[k] as? [Double]).flatMap { $0.count == 4 ? V4($0[0], $0[1], $0[2], $0[3]) : nil } }
            if let p = v4("p"), let rr = v4("r"), let u = v4("u"), let f = v4("f") { r.cam.w = Walker(p: p, r: rr, u: u, f: f); orthoFrame(&r.cam.w) }
        }
        if let a = UserDefaults.standard.array(forKey: NativeSync.mapViewsKey) { NativeSync.applyMapViews([m], a) } else { m.home() }
        let w = 900, h = 900
        var (px, _) = m.renderOffscreen(width: w, height: h)
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let dd = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dd, ctx.makeImage()!, nil); CGImageDestinationFinalize(dd)
        print(path, "space", r.set.space, "shAxis", r.set.shAxis, "uniL", r.set.uniL, "mapBright", r.set.mapBright, "range", r.set.mapRange)
    }
    /// 超球（Metal 版の試作）の絵：光沢なし・あり、左（リングの球）と右（球殻の超球）
    static func hyperPNG(_ dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        HyperLabRenderer.instantAnim = true
        let scenes: [(String, Double, Bool, Int)] = [   // 型を書いておく（書かないと型の推論だけで約 100 秒かかる）
           ("技・0", 1.0, true, 0), ("技・0地図", 1.0, true, 0), ("技・0ダイブ", 1.0, true, 0), ("技・1", 1.0, true, 0), ("技・1地図", 1.0, true, 0), ("技・1ダイブ", 1.0, true, 0), ("技・2", 1.0, true, 0), ("技・2地図", 1.0, true, 0), ("技・2ダイブ", 1.0, true, 0), ("技・3", 1.0, true, 0), ("技・4", 1.0, true, 0), ("技・5", 1.0, true, 0), ("技・4地図", 1.0, true, 0), ("技・5地図", 1.0, true, 0), ("技・4ダイブ", 1.0, true, 0), ("技・5ダイブ", 1.0, true, 0), ("網・25", 1.0, true, 0), ("網・45", 1.0, true, 0), ("網・75", 1.0, true, 0), ("網・25ダイブ", 1.0, true, 0), ("網・45ダイブ", 1.0, true, 0), ("網・75ダイブ", 1.0, true, 0), ("網・25地図", 1.0, true, 0), ("網・45地図", 1.0, true, 0),
           ("選ぶ球層・全部", 1.0, true, 0), ("選ぶ球層・赤道", 1.0, true, 0), ("選ぶ球層・3枚", 1.0, true, 0), ("選ぶ球層・なし", 1.0, true, 0), ("選ぶ球層・3枚ダイブ", 1.0, true, 0), ("選ぶ球層・3枚地図", 1.0, true, 0), ("選ぶ球層・なしダイブ", 1.0, true, 0), ("選ぶ球層・3枚4方向", 1.0, true, 0), ("選ぶ球層・3枚輪切り", 1.0, true, 0), ("技・3地図", 1.0, true, 0), ("技・3ダイブ", 1.0, true, 0),
           ("花火・大旧地図・004", 1.0, true, 0), ("花火・大旧地図・090", 1.0, true, 0), ("花火・大旧地図・180", 1.0, true, 0), ("花火・大地図・004", 1.0, true, 0), ("花火・大地図・030", 1.0, true, 0), ("花火・大地図・090", 1.0, true, 0), ("花火・大地図・170", 1.0, true, 0), ("花火・大地図・180", 1.0, true, 0),
           ("花火・大見中・004", 1.0, true, 0), ("花火・大見中・015", 1.0, true, 0), ("花火・大見中・090", 1.0, true, 0), ("花火・大見中・180", 1.0, true, 0), ("花火・大見地図・004", 1.0, true, 0), ("花火・大見地図・180", 1.0, true, 0), ("花火・大中・001", 1.0, true, 0), ("花火・大中・015", 1.0, true, 0), ("花火・大中・060", 1.0, true, 0), ("花火・大中・135", 1.0, true, 0), ("花火・大旧中・004", 1.0, true, 0), ("花火・大旧中・010", 1.0, true, 0), ("花火・大旧中・030", 1.0, true, 0), ("花火・大旧中・090", 1.0, true, 0), ("花火・大旧中・170", 1.0, true, 0), ("花火・大旧中・180", 1.0, true, 0), ("花火・大中・004", 1.0, true, 0), ("花火・大中・010", 1.0, true, 0), ("花火・大中・030", 1.0, true, 0), ("花火・大中・090", 1.0, true, 0), ("花火・大中・170", 1.0, true, 0), ("花火・大中・180", 1.0, true, 0),
           ("花火・乗る見B・020", 1.0, true, 0), ("花火・乗る見B・060", 1.0, true, 0), ("花火・乗る見B・120", 1.0, true, 0), ("花火・乗る見B・165", 1.0, true, 0), ("花火・乗る見U・030", 1.0, true, 0), ("花火・乗る見U・090", 1.0, true, 0), ("花火・乗る見U・150", 1.0, true, 0), ("花火・乗る見R・120", 1.0, true, 0),
           ("花火・乗るB・008", 1.0, true, 0), ("花火・乗るB・030", 1.0, true, 0), ("花火・乗るB・090", 1.0, true, 0), ("花火・乗るB・150", 1.0, true, 0), ("花火・乗るB・174", 1.0, true, 0), ("花火・乗るB一・150", 1.0, true, 0), ("花火・乗るB止・330", 1.0, true, 0), ("花火・乗るR・060", 1.0, true, 0), ("花火・乗るU・060", 1.0, true, 0),
           ("花火・020", 1.0, true, 0), ("花火・色泡・015", 1.0, true, 0), ("花火・色泡・030", 1.0, true, 0), ("花火・色泡・045", 1.0, true, 0), ("花火・色泡・090", 1.0, true, 0), ("花火・色泡・135", 1.0, true, 0), ("花火・色泡・150", 1.0, true, 0), ("花火・色泡・165", 1.0, true, 0), ("花火・色泡・172", 1.0, true, 0), ("花火・色泡消・030", 1.0, true, 0), ("花火・色泡消・090", 1.0, true, 0), ("花火・色泡消・165", 1.0, true, 0), ("花火・色泡中・030", 1.0, true, 0), ("花火・色泡中・090", 1.0, true, 0), ("花火・色泡中・165", 1.0, true, 0), ("花火・色泡中一・020", 1.0, true, 0), ("花火・色泡中一・090", 1.0, true, 0), ("花火・色泡中一・160", 1.0, true, 0), ("花火・色泡中消・165", 1.0, true, 0), ("花火・色・050", 1.0, true, 0), ("花火・色・130", 1.0, true, 0), ("花火・色・230", 1.0, true, 0), ("花火・色中・060", 1.0, true, 0), ("花火・色広240中一・150", 1.0, true, 0), ("花火・色広240中一・210", 1.0, true, 0), ("花火・色中一・150", 1.0, true, 0), ("花火・色中一・210", 1.0, true, 0), ("花火・はがき円玉中・008", 1.0, true, 0), ("花火・はがき円玉中・020", 1.0, true, 0), ("花火・はがき円玉中着・172", 1.0, true, 0), ("花火・はがき円玉中一着・172", 1.0, true, 0), ("花火・はがき円玉中着・160", 1.0, true, 0), ("花火・はがき円玉中一・008", 1.0, true, 0), ("花火・風景・030", 1.0, true, 0), ("花火・風景・060", 1.0, true, 0), ("花火・風景・090", 1.0, true, 0), ("花火・風景・135", 1.0, true, 0), ("花火・風景・180", 1.0, true, 0), ("花火・風景・270", 1.0, true, 0), ("花火・風景中一・030", 1.0, true, 0), ("花火・風景中一・060", 1.0, true, 0), ("花火・風景中一・090", 1.0, true, 0), ("花火・風景中一・135", 1.0, true, 0), ("花火・風景中一・180", 1.0, true, 0), ("花火・風景中一・270", 1.0, true, 0), ("花火・風景広360中一・030", 1.0, true, 0), ("花火・風景広360中一・060", 1.0, true, 0), ("花火・風景広360中一・090", 1.0, true, 0), ("花火・風景広360中一・135", 1.0, true, 0), ("花火・風景広360中一・180", 1.0, true, 0), ("花火・風景広360中一・270", 1.0, true, 0), ("花火・風景アナから・060", 1.0, true, 0), ("花火・風景アナから・120", 1.0, true, 0), ("花火・風景アナから・150", 1.0, true, 0), ("花火・風景アナから中一・150", 1.0, true, 0), ("花火・風景中一くらべ・180", 1.0, true, 0), ("花火・明るさ中一・020", 1.0, true, 0), ("花火・明るさ殻中一・020", 1.0, true, 0), ("花火・風景中一・210", 1.0, true, 0), ("花火・風景中一・330", 1.0, true, 0), ("花火・風景広360中一・210", 1.0, true, 0), ("花火・風景広360中一・330", 1.0, true, 0), ("花火・風景中・070", 1.0, true, 0), ("花火・風景中・250", 1.0, true, 0), ("花火・はがき円広360中一・000", 1.0, true, 0), ("花火・はがき円全広360中一・020", 1.0, true, 0), ("花火・はがき円全広360中一・200", 1.0, true, 0), ("花火・はがき円全広360中一斜・120", 1.0, true, 0), ("花火・はがき円全広360中一斜・200", 1.0, true, 0), ("花火・はがき円全広360中一歩・060", 1.0, true, 0), ("花火・はがき円全中一・020", 1.0, true, 0), ("花火・はがき円全中・020", 1.0, true, 0), ("花火・はがき円広360中一・120", 1.0, true, 0), ("花火・はがき円広360中一・300", 1.0, true, 0), ("花火・はがき円広240中一歩・060", 1.0, true, 0), ("花火・はがき円広240中一歩・150", 1.0, true, 0), ("花火・はがき円広180中一・090", 1.0, true, 0), ("花火・はがき円広360中・090", 1.0, true, 0), ("花火・はがき円広360中・030", 1.0, true, 0), ("花火・はがき円広240前中・000", 1.0, true, 0), ("花火・はがき円中一斜・120", 1.0, true, 0), ("花火・はがき円中一斜・300", 1.0, true, 0), ("花火・はがき円・045", 1.0, true, 0), ("花火・はがき円・090", 1.0, true, 0), ("花火・はがき円・150", 1.0, true, 0), ("花火・はがき円・240", 1.0, true, 0), ("花火・はがき円中一・030", 1.0, true, 0), ("花火・はがき円中一・120", 1.0, true, 0), ("花火・はがき円中一・300", 1.0, true, 0), ("花火・はがき円中一裏・300", 1.0, true, 0), ("花火・はがき円中一歩・060", 1.0, true, 0), ("花火・はがき円中一歩・120", 1.0, true, 0), ("花火・はがき円中一歩・240", 1.0, true, 0), ("花火・はがき円中・090", 1.0, true, 0), ("花火・はがき・060", 1.0, true, 0), ("花火・はがき・090", 1.0, true, 0), ("花火・はがき・150", 1.0, true, 0), ("花火・はがき・240", 1.0, true, 0), ("花火・はがき中・000", 1.0, true, 0), ("花火・はがき中・045", 1.0, true, 0), ("花火・はがき後・300", 1.0, true, 0), ("花火・はがき中一・030", 1.0, true, 0), ("花火・はがき中一・120", 1.0, true, 0), ("花火・060", 1.0, true, 0), ("花火・120", 1.0, true, 0), ("花火・240", 1.0, true, 0), ("花火・アナから・300", 1.0, true, 0), ("花火・経線・060", 1.0, true, 0), ("花火・アナから・070", 1.0, true, 0), ("花火・地図・060", 1.0, true, 0), ("花火・寄り・030", 1.0, true, 0),
           ("くさび本体・見た目0", 1.0, true, 0), ("くさび本体・見た目1", 1.0, true, 0), ("くさび本体・見た目9", 1.0, true, 0), ("くさび本体・見た目10", 1.0, true, 0), ("くさび本体・見た目12", 1.0, true, 0), ("くさび本体・見た目11", 1.0, true, 0), ("くさび本体・見た目11・網目の上", 1.0, true, 0), ("くさび本体・見た目3・網目の上", 1.0, true, 0), ("くさび本体・画面・見た目11", 1.0, true, 0), ("くさび本体・画面・見た目1", 1.0, true, 0), ("くさび本体・画面・見た目9・回した", 1.0, true, 0), ("くさび本体・画面・切り口だけ・見た目11・回した", 1.0, true, 0), ("くさび本体・なし", 1.0, true, 0), ("くさび本体・画面・なし", 1.0, true, 0), ("くさび本体・画面・なし・えぐるふう", 1.0, true, 0), ("くさび本体・画面・なし・光る矢印", 1.0, true, 0), ("三日月・140", 1.0, true, 0), ("三日月・90", 1.0, true, 0), ("三日月・30", 1.0, true, 0), ("三日月・140・影", 1.0, true, 0), ("三日月・140・見える側なし", 1.0, true, 0), ("三日月・140・y", 1.0, true, 0), ("三日月・120・黒", 1.0, true, 0), ("三日月・120・画面手前・黒", 1.0, true, 0), ("三日月・120・3D・画面右・黒", 1.0, true, 0), ("三日月・120・3D・画面右・光", 1.0, true, 0), ("三日月・120・えぐる・画面右", 1.0, true, 0), ("三日月・60・えぐる・画面奥", 1.0, true, 0), ("三日月・60・えぐる・画面奥・断面表", 1.0, true, 0), ("大円・45・45", 1.0, true, 0), ("大円・200・-30", 1.0, true, 0), ("大円・90・0", 1.0, true, 0), ("大円・0・90", 1.0, true, 0), ("大円・どこから・1", 1.0, true, 0), ("三日月・90・えぐる・クレーター・線・隕石0.2", 1.0, true, 0), ("三日月・90・えぐる・クレーター・線・だ円3,1,1", 1.0, true, 0), ("三日月・90・えぐる・クレーター・線・だ円0.4,1,1", 1.0, true, 0), ("三日月・90・えぐる・クレーター・線・だ円1,0.3,1.5・隕石4", 1.0, true, 0), ("三日月・90・えぐる・クレーター・スペース・だ円1,0.3,1.5・隕石4", 1.0, true, 0), ("三日月・90・えぐる・クレーター・線・だ円1,1,1・隕石4", 1.0, true, 0), ("三日月・90・えぐる・クレーター・線・隕石0.45", 1.0, true, 0), ("三日月・90・えぐる・クレーター・線・隕石0.65", 1.0, true, 0), ("三日月・90・えぐる・クレーター・線・隕石0.82", 1.0, true, 0), ("三日月・90・えぐる・クレーター・線・隕石1.2", 1.0, true, 0), ("三日月・90・えぐる・クレーター・線・隕石1.7", 1.0, true, 0), ("三日月・90・えぐる・クレーター・線・隕石4", 1.0, true, 0), ("大円・どこから・2", 1.0, true, 0), ("大円・どこから・3", 1.0, true, 0), ("大円・アナを通る・-75・30", 1.0, true, 0), ("大円・線・小円", 1.0, true, 0), ("大円・線・大円", 1.0, true, 0), ("大円・離す・30・20・40・90", 1.0, true, 0), ("大円・離す・-120・0・90・0", 1.0, true, 0), ("三日月・120・えぐる・画面右・線・クレーター", 1.0, true, 0), ("三日月・120・えぐる・画面右・ネオン・クレーター", 1.0, true, 0), ("三日月・120・えぐる・画面右・ビーズ・クレーター", 1.0, true, 0), ("三日月・120・えぐる・画面右・リボン・クレーター", 1.0, true, 0), ("三日月・120・えぐる・画面右・ネオン・XW45・クレーター", 1.0, true, 0), ("三日月・90・えぐる・画面手前・線・クレーター", 1.0, true, 0), ("三日月・120・えぐる・画面右・スペース・クレーター", 1.0, true, 0), ("三日月・90・えぐる・画面手前・クレーター", 1.0, true, 0), ("三日月・90・えぐる・画面手前・内側なし・クレーター", 1.0, true, 0), ("三日月・120・えぐる・画面右・クレーター", 1.0, true, 0), ("三日月・120・えぐる・画面右・内側なし・クレーター", 1.0, true, 0), ("三日月・60・えぐる・画面奥・断面裏", 1.0, true, 0), ("三日月・60・えぐる・画面奥・断面両方", 1.0, true, 0), ("三日月・120・えぐる・画面右・断面表", 1.0, true, 0), ("三日月・120・えぐる・画面右・断面両方・ガラス", 1.0, true, 0), ("三日月・60・えぐる・画面奥・芯", 1.0, true, 0), ("三日月・120・えぐる・画面右・芯", 1.0, true, 0), ("三日月・90・えぐる・画面手前・芯", 1.0, true, 0), ("三日月・120・えぐる4D・w′・画面右・芯", 1.0, true, 0), ("三日月・120・えぐる4D・横・画面右", 1.0, true, 0), ("三日月・120・えぐる4D・画面右", 1.0, true, 0), ("三日月・60・えぐる4D・w′・画面右", 1.0, true, 0), ("三日月・120・えぐる4D・w′・画面右", 1.0, true, 0), ("三日月・120・えぐる4D・画面右・光・月色", 1.0, true, 0), ("三日月・150・えぐる・画面右", 1.0, true, 0), ("三日月・90・えぐる・画面手前", 1.0, true, 0), ("三日月・120・えぐる・画面右・影", 1.0, true, 0), ("三日月・120・えぐる・画面右・光・月色", 1.0, true, 0), ("三日月・270・えぐる・光", 1.0, true, 0), ("三日月・270・えぐる・光・暗トーン・やわらか", 1.0, true, 0), ("三日月・90・えぐる・光", 1.0, true, 0), ("三日月・90・えぐる・まくる", 1.0, true, 0), ("三日月・270・えぐる・まくる", 1.0, true, 0), ("三日月・270・えぐる・まくる・うら", 1.0, true, 0), ("三日月・90・えぐる・まくる・クレーター・ビーズ", 1.0, true, 0), ("三日月・90・えぐる・まくる・クレーター・リボン", 1.0, true, 0), ("三日月・90・えぐる・まくる・クレーター・スペース", 1.0, true, 0), ("三日月・90・えぐる・まくる・反転", 1.0, true, 0), ("三日月・90・えぐる・まくる・反転・うら", 1.0, true, 0), ("三日月・120・えぐる・画面上・ガラス", 1.0, true, 0), ("三日月・120・3D・画面右・光・月色", 1.0, true, 0), ("三日月・120・3D・画面右・光・暗トーン・月色", 1.0, true, 0), ("三日月・120・3D・画面右・光・やわらか・月色", 1.0, true, 0), ("三日月・120・画面右・光・月色", 1.0, true, 0), ("三日月・120・画面右・光・暗トーン・月色", 1.0, true, 0), ("三日月・150・3D・画面右・黒", 1.0, true, 0), ("三日月・120・3D・画面上・ガラス", 1.0, true, 0), ("三日月・120・3D・見える側なし・画面右・黒", 1.0, true, 0), ("三日月・120・画面右・黒", 1.0, true, 0), ("三日月・120・画面奥・黒", 1.0, true, 0), ("三日月・120・画面上・黒", 1.0, true, 0), ("三日月・120・ガラス", 1.0, true, 0), ("三日月・120・リボン", 1.0, true, 0), ("三日月・120・宇宙", 1.0, true, 0), ("三日月・120・影・帯", 1.0, true, 0), ("三日月・120・見える側なし・黒", 1.0, true, 0), ("切り口の彗星・乗る", 1.0, true, 0), ("切り口の彗星・乗る・黒", 1.0, true, 0), ("切り口の彗星・乗る・大彗星", 1.0, true, 0), ("切り口の彗星・刺さる・追いかけ", 1.0, true, 0), ("切り口の彗星・刺さる・追いかけ・大彗星", 1.0, true, 0), ("切り口の彗星・引きはがし・大彗星", 1.0, true, 0), ("切り口の彗星・刺さる", 1.0, true, 0), ("切り口の彗星・引きはがし", 1.0, true, 0), ("切り口の彗星・はなれた", 1.0, true, 0), ("輪切り面・黒", 1.0, true, 0), ("輪切り面・なし", 1.0, true, 0), ("輪切り面・黒・ななめ", 1.0, true, 0), ("輪切り面・黒・ななめ・ポリゴン印", 1.0, true, 0),
           ("4軸・ふだん・極z", 1.0, true, 1), ("4軸・ふだん・極y", 1.0, true, 1), ("ポリゴン・傾き", 1.0, true, 0), ("拡張A", 1.0, true, 0), ("拡張C", 1.0, true, 0), ("拡張C・ほかを消す", 1.0, true, 0), ("ポリゴン・正面", 1.0, true, 0), ("ポリゴン・上から", 1.0, true, 0), ("ポリゴン・4D回転", 1.0, true, 0), ("ナイフ", 1.0, true, 0), ("R0.6の世界・歩いた跡", 1.0, true, 0), ("このRだけ0.4", 1.0, true, 0), ("ダイブ0.50・R0.4", 1.0, true, 0), ("ダイブ1.00・R0.4・三人称", 1.0, true, 0), ("ダイブ0.45・くるくる", 1.0, true, 0), ("ダイブ1.00・くるくる・三人称", 1.0, true, 0), ("ドリル途中・歩いた跡", 1.0, true, 0), ("ダイブ0.45・ドリル途中", 1.0, true, 0), ("内核・R0.3の世界・歩いた跡", 1.0, true, 0), ("内核・ドリル途中・歩いた跡", 1.0, true, 0), ("北極からドリル", 1.0, true, 0), ("北極からドリル・ダイブ0.45", 1.0, true, 0), ("トンネル・すれすれ", 1.0, true, 0), ("トンネル・すき間", 1.0, true, 0), ("トンネル・すき間の奥", 1.0, true, 0), ("トンネル・炉", 1.0, true, 0), ("トンネル・脱出", 1.0, true, 0), ("トンネル・脱出のあと", 1.0, true, 0), ("トンネル・ドリル", 1.0, true, 0), ("ランをダイブで・すき間", 1.0, true, 0), ("ランをダイブで・すき間の奥", 1.0, true, 0), ("ランをダイブで・炉", 1.0, true, 0), ("ランをダイブで・脱出", 1.0, true, 0), ("詰める・内側4層", 1.0, true, 0), ("詰める・内側11層", 1.0, true, 0), ("詰める20枚・自動", 1.0, true, 0), ("視点X", 1.0, true, 0), ("WZ90極・正面・歩いた跡", 1.0, true, 0), ("芯WX・ポリゴン・上から", 1.0, true, 0), ("芯WY・ポリゴン・上から", 1.0, true, 0), ("芯XY・物体・斜め", 1.0, true, 0), ("WX90極・正面・歩いた跡", 1.0, true, 0), ("WY90極・正面・歩いた跡", 1.0, true, 0), ("WZ90極・横・歩いた跡", 1.0, true, 0), ("WZ90極・横・宇宙・歩いた跡", 1.0, true, 0), ("WZ90極・斜め・歩いた跡", 1.0, true, 0), ("視点Z", 1.0, true, 0), ("2重回転A", 1.0, true, 0), ("2重回転B", 1.0, true, 0), ("光沢なし", 0.0, false, 0), ("光沢", 1.0, false, 0), ("光沢とグレア", 1.0, true, 0), ("光沢とグレア・半透明", 1.0, true, 2),
                                           ("ばっさり・たまねぎ・リボン", 1.0, true, 0), ("ばっさり・リボン・通常", 1.0, true, 0), ("ばっさり・リボン・横", 1.0, true, 0), ("ばっさり・リボン・横・通常", 1.0, true, 0), ("ばっさり・リボン・引きはがす途中・通常", 1.0, true, 0), ("ばっさり・たまねぎ・宇宙の線", 1.0, true, 0), ("ばっさり・たまねぎ・帯だけ", 1.0, true, 0), ("ばっさり・たまねぎ・ガラス", 1.0, true, 0), ("ばっさり・たまねぎ・リボン・裏から", 1.0, true, 0), ("たて回し・こえる前", 1.0, true, 0), ("たて回し・こえた後", 1.0, true, 0), ("2重回転・XZとWY", 1.0, true, 0), ("2重回転・XZとWY・投影新", 1.0, true, 0), ("2重回転・XZとWY・投影新・止め", 1.0, true, 0), ("2重回転・YZとWX", 1.0, true, 0), ("くさび切り口・開いた本", 1.0, true, 0), ("くさび切り口・4D回した", 1.0, true, 0), ("くさび切り口・180・4D回した", 1.0, true, 0), ("くさび切り口・なめらか・4D回した", 1.0, true, 0), ("くさび切り口・芯XY", 1.0, true, 0), ("くさび切り口・見た目0・4D回した", 1.0, true, 0), ("くさび切り口・見た目2・4D回した", 1.0, true, 0), ("くさび切り口・見た目3・4D回した", 1.0, true, 0), ("くさび切り口・見た目7・4D回した", 1.0, true, 0), ("くさび切り口・見た目9・4D回した", 1.0, true, 0), ("くさび切り口・見た目10・4D回した", 1.0, true, 0), ("くさび切り口・見た目11・4D回した", 1.0, true, 0), ("くさび切り口・見た目10・横から", 1.0, true, 0), ("くさび切り口・見た目12・4D回した", 1.0, true, 0), ("くさび切り口・見た目12・横から", 1.0, true, 0), ("くさび切り口・見た目12・裏から", 1.0, true, 0), ("くさび切り口・見た目11・裏から", 1.0, true, 0), ("くさび切り口・見た目7・裏から", 1.0, true, 0), ("くさび切り口・見た目11・開いた本", 1.0, true, 0), ("くさび切り口・3D・見た目12・4D回した", 1.0, true, 0), ("くさび切り口・見た目11・横から", 1.0, true, 0), ("くさび切り口・見た目7・開いた本", 1.0, true, 0), ("くさび切り口・見た目3・120・4D回した", 1.0, true, 0), ("くさび切り口・3D", 1.0, true, 0), ("くさび切り口・3D・4D回した", 1.0, true, 0), ("くさび切り口・3D・見た目9・4D回した", 1.0, true, 0), ("くさび切り口・3D・見た目3・120・4D回した", 1.0, true, 0), ("くさび切り口・3D・なめらか・4D回した", 1.0, true, 0), ("経度面・ハイブリッド", 1.0, true, 0), ("経度面・ワイヤー", 1.0, true, 1), ("経度面・半透明", 1.0, true, 2), ("経度面・4D回転", 1.0, true, 0), ("経度面・両方", 1.0, true, 0), ("経度面・120胞体", 1.0, true, 0), ("ダイブ0.50・120胞体", 1.0, true, 0), ("なめらか・自分地図・北極・ななめ見", 1.0, true, 0), ("なめらか・輪郭", 1.0, true, 0), ("なめらか・輪郭・回した", 1.0, true, 0), ("なめらか・輪郭・前後", 1.0, true, 0), ("なめらか・輪郭・z回転・歩いた跡", 1.0, true, 0), ("なめらか・輪郭・z回転・丸めない・歩いた跡", 1.0, true, 0), ("くらべ・輪郭・z回転・歩いた跡", 1.0, true, 0), ("くらべ・自分地図・緯度", 1.0, true, 0), ("くらべ・自分地図・緯度・ななめ見", 1.0, true, 0), ("くらべ・自分地図・緯度・えぐる", 1.0, true, 0), ("くらべ・自分地図・緯度・ななめ見・えぐる", 1.0, true, 0), ("くらべ・自分地図・緯度・ななめ見・えぐる・小", 1.0, true, 0), ("くらべ・自分地図・緯度・ななめ見・えぐる・小・ふちなし", 1.0, true, 0), ("くらべ・自分地図・緯度・ななめ見・えぐる・ふちなし", 1.0, true, 0), ("くらべ・自分地図・緯度・ななめ見・えぐる・小・ふちなし・円柱", 1.0, true, 0), ("くらべ・自分地図・緯度・ななめ見・えぐる・小・円柱", 1.0, true, 0), ("くらべ・自分地図・緯度・えぐる・小・ふちなし・円柱", 1.0, true, 0), ("くらべ・自分地図・緯度・ななめ見・えぐる・円柱", 1.0, true, 0), ("くらべ・自分地図・経度・ななめ見", 1.0, true, 0), ("くらべ・自分地図・4方向・ななめ見", 1.0, true, 0), ("くらべ・自分地図・120胞体・ななめ見", 1.0, true, 0), ("くらべ・自分地図・ワイヤー・ななめ見", 1.0, true, 1), ("なめらか・剛体・殻で", 1.0, true, 0), ("なめらか・剛体", 1.0, true, 0), ("なめらか・剛体・宇宙", 1.0, true, 0), ("なめらか・剛体・回した", 1.0, true, 0), ("なめらか・剛体・ばっさり", 1.0, true, 0), ("なめらか・剛体・ばっさり・ななめから", 1.0, true, 0), ("なめらか・剛体・ばっさり・w で", 1.0, true, 0), ("なめらか・剛体・平面で切る", 1.0, true, 0), ("なめらか・剛体・平面で切る・手前", 1.0, true, 0), ("なめらか・剛体・くさび", 1.0, true, 0), ("なめらか・剛体・くさび・物体", 1.0, true, 0), ("なめらか・剛体・くさび・広い", 1.0, true, 0), ("ダイブ0.10・なめらか・剛体", 1.0, true, 0), ("ダイブ0.50・なめらか・剛体", 1.0, true, 0), ("なめらか・くさび・殻で", 1.0, true, 0), ("なめらか・くさび", 1.0, true, 0), ("なめらか・くさび・宇宙", 1.0, true, 0), ("なめらか・くさび・物体", 1.0, true, 0), ("なめらか・くさび・物体・回した", 1.0, true, 0), ("なめらか・くさび・3D", 1.0, true, 0), ("なめらか・くさび・広い", 1.0, true, 0), ("なめらか・平面で切る", 1.0, true, 0), ("なめらか・平面で切る・手前", 1.0, true, 0), ("なめらか・平面で切る・宇宙", 1.0, true, 0), ("なめらか・ばっさり・w で", 1.0, true, 0), ("なめらか・ばっさり・ななめから", 1.0, true, 0), ("なめらか・ばっさり・ななめから・宇宙", 1.0, true, 0), ("なめらか・ばっさり・殻で", 1.0, true, 0), ("なめらか・自分地図・北極・殻で", 1.0, true, 0), ("なめらか・自分地図・北極・ばっさり中", 1.0, true, 0), ("なめらか・自分地図・東極・くさび中", 1.0, true, 0), ("なめらか・自分地図・北極", 1.0, true, 0), ("ダイブ0.25・なめらか", 1.0, true, 0), ("ダイブ0.50・なめらか", 1.0, true, 0), ("ダイブ1.00・なめらか", 1.0, true, 0), ("ダイブ1.00・なめらか・三人称", 1.0, true, 0), ("ダイブ1.00・120胞体・三人称", 1.0, true, 0), ("経度面・120胞体・ワイヤー", 1.0, true, 1), ("経度面・120胞体・半透明", 1.0, true, 2), ("経度面・120胞体・宇宙", 1.0, true, 0), ("経度面・120胞体・高さの色", 1.0, true, 0), ("経度面・120胞体・輪・ワイヤー", 1.0, true, 1), ("経度面・4方向", 1.0, true, 0), ("経度面・軸の色", 1.0, true, 0), ("経度面・円錐", 1.0, true, 0), ("経度面・全部", 1.0, true, 0), ("正面・光沢なし", 0.0, false, 0), ("正面・光沢とグレア", 1.0, true, 0), ("光沢とグレア・歩いた跡", 1.0, true, 0), ("彗星・歩いた跡", 1.0, true, 0), ("巨大彗星・歩いた跡", 1.0, true, 0), ("大彗星・歩いた跡", 1.0, true, 0), ("予定の道・歩いた跡", 1.0, true, 0), ("線の彗星・歩いた跡", 1.0, true, 0), ("極・前の丸・歩いた跡", 1.0, true, 0), ("跡・白い光・歩いた跡", 1.0, true, 0), ("極・英語・歩いた跡", 1.0, true, 0), ("同じ道・前方を消す", 1.0, true, 0), ("極・通った札・歩いた跡", 1.0, true, 0), ("光る瞬間", 1.0, true, 0), ("光る瞬間・軸の色", 1.0, true, 0), ("同じ道・消さない", 1.0, true, 0), ("跡・軸の色・宇宙・歩いた跡", 1.0, true, 0), ("極・光・宇宙・歩いた跡", 1.0, true, 0), ("4D遠近・かすみ", 1.0, true, 0), ("4D遠近・ぼかし・ワイヤー", 0.0, false, 1), ("4D遠近・両方", 1.0, true, 0), ("4D遠近・両方・宇宙", 1.0, true, 0), ("彗星・宇宙・歩いた跡", 1.0, true, 0), ("さんぽ印・歩いた跡", 1.0, true, 0), ("ZW影", 1.0, true, 0), ("ZW両方", 1.0, true, 0), ("ZW奥行き", 1.0, true, 0), ("ZW奥行き90", 1.0, true, 0), ("ZW奥行き150", 1.0, true, 0), ("投影新・yを捨てる", 1.0, true, 0), ("投影新・zを捨てる", 1.0, true, 0), ("輪郭・40", 1.0, true, 0), ("輪郭・90", 1.0, true, 0), ("輪郭・0・斜め", 1.0, true, 0), ("輪郭・0・斜め・のばさない", 1.0, true, 0), ("軸入れかえ・xy", 1.0, true, 0), ("軸入れかえ・yz", 1.0, true, 0), ("軸入れかえ・ZW残り", 1.0, true, 0), ("軸入れかえ・途中", 1.0, true, 0), ("ZW奥行き・回す間", 1.0, true, 0), ("ZW回転", 1.0, true, 0), ("ZW回転90", 1.0, true, 0), ("ZW回転・途中", 1.0, true, 0), ("ZW回転・戻り", 1.0, true, 0), ("4軸", 1.0, true, 0), ("4軸・0度", 1.0, true, 0), ("4軸・w斜め", 1.0, true, 0), ("沈む輪", 1.0, true, 0), ("沈む輪・回す間", 1.0, true, 0), ("沈む輪・つぶれた", 1.0, true, 0), ("沈む輪・回す間・初期", 1.0, true, 0), ("4軸・ふだん", 1.0, true, 0), ("4D変身・ふだん", 1.0, true, 0), ("4D変身・変身中", 1.0, true, 0), ("4D変身・戻った", 1.0, true, 0), ("4軸・遠近なし", 1.0, true, 0), ("4軸・短い", 1.0, true, 0), ("沈む輪・パンケーキ", 1.0, true, 0), ("沈む輪・遠近", 1.0, true, 0), ("沈む輪90", 1.0, true, 0), ("4軸・まっすぐ", 1.0, true, 0), ("4軸・まっすぐ0度", 1.0, true, 0), ("ZW回転・つぶす途中", 1.0, true, 0), ("ZW回転・つぶれた", 1.0, true, 0), ("ZW回転・x化け", 1.0, true, 0), ("ZW回転150・右z・回す間", 1.0, true, 0), ("ZW回転150・右z・つぶす途中", 1.0, true, 0), ("ZW回転150・右z・つぶれた", 1.0, true, 0), ("超球輪郭150・つぶす途中", 1.0, true, 0), ("超球輪郭150・つぶれた", 1.0, true, 0), ("超球輪郭60・つぶれた", 1.0, true, 0), ("超球輪郭60・斜め", 1.0, true, 0), ("超球輪郭90・つぶれた", 1.0, true, 0), ("投影新・回した・歩いた跡", 1.0, true, 0), ("投影新・yを捨てる・歩いた跡", 1.0, true, 0), ("投影新・傾けた・歩いた跡", 1.0, true, 0), ("輪郭40・歩いた跡", 1.0, true, 0), ("輪郭こま・0・歩いた跡", 1.0, true, 0), ("輪郭こま・XW・歩いた跡", 1.0, true, 0), ("輪郭こま・XW・回る・歩いた跡", 1.0, true, 0), ("経度輪郭・0", 1.0, true, 0), ("経度輪郭・XW", 1.0, true, 0), ("経度投影・YW", 1.0, true, 0), ("両方輪郭・XW", 1.0, true, 0), ("円錐輪郭・0", 1.0, true, 0), ("円錐輪郭・XW", 1.0, true, 0), ("円錐投影・YW", 1.0, true, 0), ("120胞体・傾けた", 1.0, true, 0), ("120胞体輪郭・0", 1.0, true, 0), ("120胞体輪郭・XW", 1.0, true, 0), ("120胞体投影・YW", 1.0, true, 0), ("120胞体輪郭・ZW", 1.0, true, 0), ("正円・輪郭40", 1.0, true, 0), ("正円・輪郭0", 1.0, true, 0), ("正円・輪郭傾けた", 1.0, true, 0), ("投影新・回さない・歩いた跡", 1.0, true, 0), ("超球輪郭60・歩いた跡", 1.0, true, 0), ("ZW回転60・つぶす・歩いた跡", 1.0, true, 0), ("ZW回転60・回す間・歩いた跡", 1.0, true, 0), ("ZW回転・y化け", 1.0, true, 0), ("断面カット・画面", 1.0, true, 0), ("断面カット・物体", 1.0, true, 0), ("ポリゴンカット", 1.0, true, 0), ("断面カット・3D・y90", 1.0, true, 0), ("断面カット・3D・y90・回した", 1.0, true, 0), ("断面カット・物体・y90", 1.0, true, 0), ("引き出す・物体", 1.0, true, 0), ("引き出す・ポリゴン", 1.0, true, 0), ("ばっさり・x", 1.0, true, 0), ("ばっさり・引きはなす", 1.0, true, 0), ("ばっさり・軸の名前で戻る途中", 1.0, true, 0), ("ばっさり・yマイナス", 1.0, true, 0), ("ばっさり・yプラス", 1.0, true, 0), ("ばっさり・yマイナス・回した", 1.0, true, 0), ("宇宙ステンド", 1.0, true, 0), ("宇宙ステンド・厚み", 1.0, true, 0), ("宇宙ステンド・経度", 1.0, true, 0), ("宇宙ステンド・120胞体", 1.0, true, 0), ("宇宙ステンド・ばっさり", 1.0, true, 0), ("宇宙ステンド・平行", 1.0, true, 0), ("切り口だけ・真ん中の軸", 1.0, true, 0), ("切り口だけ・真ん中の軸・傾けた", 1.0, true, 0), ("ばっさり・xで切り直す途中", 1.0, true, 0), ("ばっさり・切り口だけへ", 1.0, true, 0), ("ばっさり・w・回した", 1.0, true, 0), ("ばっさり・分ける", 1.0, true, 0), ("ばっさり・帯だけ", 1.0, true, 0), ("ばっさり・殻のまま・宇宙", 1.0, true, 0), ("ばっさり・ネオン・宇宙", 1.0, true, 0), ("ばっさり・ネオン・切り口だけへ", 1.0, true, 0), ("4D切断・ネオン", 1.0, true, 0), ("4D切断・ネオン・平行", 1.0, true, 0), ("4D切断・ネオン・平行のすき間", 1.0, true, 0), ("4D切断・ネオン・正面A", 1.0, true, 0), ("4D切断・ネオン・正面B", 1.0, true, 0), ("ばっさり・ネオン・W正面", 1.0, true, 0), ("ばっさり・ネオン・W正面・引きはがす途中", 1.0, true, 0), ("ばっさり・ネオン・W正面・ほぼ球", 1.0, true, 0), ("4D切断・ネオン・経度", 1.0, true, 0), ("4D切断・ネオン・円錐", 1.0, true, 0), ("4D切断・ネオン・全部", 1.0, true, 0), ("4D切断・ネオン・120胞体", 1.0, true, 0), ("ばっさり・ネオン・経度", 1.0, true, 0), ("4D切断・リボン", 1.0, true, 0), ("4D切断・ホップ", 1.0, true, 0), ("4D切断・ビーズ", 1.0, true, 0), ("4D切断・ビーズ・通常", 1.0, true, 0), ("4D切断・細長ビーズ", 1.0, true, 0), ("4D切断・細長ビーズ・通常", 1.0, true, 0), ("ばっさり・細長ビーズ", 1.0, true, 0), ("4D切断・2Dビーズ", 1.0, true, 0), ("ばっさり・2Dビーズ", 1.0, true, 0), ("ばっさり・細長ビーズ・通常", 1.0, true, 0), ("4D切断・ホップ・通常", 1.0, true, 0), ("4D切断・リボン・通常", 1.0, true, 0), ("4D切断・リボン・布", 1.0, true, 0), ("4D切断・リボン・光", 1.0, true, 0), ("4D切断・リボン・光・通常", 1.0, true, 0), ("ばっさり・リボン・光", 1.0, true, 0), ("ばっさり・リボン・光・通常", 1.0, true, 0), ("ばっさり・リボン・布", 1.0, true, 0), ("ばっさり・リボン・引きはがす途中・布", 1.0, true, 0), ("4D切断・ネオン・通常", 1.0, true, 0), ("4D切断・黒", 1.0, true, 0), ("4D切断・黒・通常", 1.0, true, 0), ("4D切断・ガラス", 1.0, true, 0), ("4D切断・ガラス・通常", 1.0, true, 0), ("宇宙ステンド・通常", 1.0, true, 0), ("ばっさり・ビーズ・正面・通常", 1.0, true, 0), ("4D切断・ビーズ・詰めた", 1.0, true, 0), ("4D切断・ビーズ・正面", 1.0, true, 0), ("形のまま・宇宙", 1.0, true, 0), ("形のまま・ビーズ", 1.0, true, 0), ("形のまま・経度", 1.0, true, 0), ("形のまま・円錐", 1.0, true, 0), ("形のまま・全部", 1.0, true, 0), ("形のまま・120胞体", 1.0, true, 0), ("形のまま・詰めた内核", 1.0, true, 0), ("形のまま・ネオン", 1.0, true, 0), ("形のまま・リボン", 1.0, true, 0), ("ばっさり・ビーズ・詰めた", 1.0, true, 0), ("ばっさり・ビーズ・正面", 1.0, true, 0), ("はじで消える・切り口だけ・リボン・95", 1.0, true, 0), ("中から見る・リボン", 1.0, true, 0), ("B4Lab・同じ体積", 1.0, true, 0), ("B4Lab・同じ体積・切る", 1.0, true, 0), ("B4Lab・等しい間隔・切る", 1.0, true, 0), ("B4Lab・レース", 1.0, true, 0), ("B4Lab・レース・詰めた", 1.0, true, 0), ("B4Lab・レース・宇宙", 1.0, true, 0), ("なめらか・丸ごと", 1.0, true, 0), ("なめらか・丸ごと・宇宙", 1.0, true, 0), ("なめらか・切り口", 1.0, true, 0), ("なめらか・切り口・宇宙", 1.0, true, 0), ("なめらか・ばっさり", 1.0, true, 0), ("なめらか・ばっさり・宇宙", 1.0, true, 0), ("なめらか・回した切り口", 1.0, true, 0), ("なめらか・自分", 1.0, true, 0), ("なめらか・自分・奥", 1.0, true, 0), ("なめらか・自分・宇宙", 1.0, true, 0), ("なめらか・極星", 1.0, true, 0), ("なめらか・極星・回した", 1.0, true, 0), ("なめらか・極星・宇宙", 1.0, true, 0), ("なめらか・W消失地図", 1.0, true, 0), ("なめらか・W消失地図・宇宙", 1.0, true, 0), ("中から見る・宇宙", 1.0, true, 0), ("中から見る・ビーズ", 1.0, true, 0), ("中から見る・ガラス", 1.0, true, 0), ("中から見る・黒", 1.0, true, 0), ("中から見る・ステンド", 1.0, true, 0), ("中から見る・リボン・はじ", 1.0, true, 0), ("中から見る・リボン・詰めた", 1.0, true, 0), ("中から見る・リボン・途中", 1.0, true, 0), ("はじで消える・切り口だけ・リボン・99", 1.0, true, 0), ("はじで消える・切り口だけ・宇宙・95", 1.0, true, 0), ("はじで消える・切り口だけ・宇宙・99", 1.0, true, 0), ("はじで消える・切り口だけ・ビーズ・95", 1.0, true, 0), ("はじで消える・切り口だけ・ビーズ・99", 1.0, true, 0), ("はじで消える・ばっさり・リボン・95", 1.0, true, 0), ("はじで消える・ばっさり・リボン・99", 1.0, true, 0), ("はじで消える・ばっさり・宇宙・95", 1.0, true, 0), ("はじで消える・ばっさり・宇宙・99", 1.0, true, 0), ("はじで消える・ばっさり・ビーズ・95", 1.0, true, 0), ("はじで消える・ばっさり・ビーズ・99", 1.0, true, 0), ("原点またぎ・リボン・＋15", 1.0, true, 0), ("原点またぎ・リボン・＋3", 1.0, true, 0), ("原点またぎ・リボン・＋1", 1.0, true, 0), ("原点またぎ・リボン・−1", 1.0, true, 0), ("原点またぎ・リボン・−3", 1.0, true, 0), ("原点またぎ・リボン・−15", 1.0, true, 0), ("原点またぎ・宇宙・＋15", 1.0, true, 0), ("原点またぎ・宇宙・＋3", 1.0, true, 0), ("原点またぎ・宇宙・＋1", 1.0, true, 0), ("原点またぎ・宇宙・−1", 1.0, true, 0), ("原点またぎ・宇宙・−3", 1.0, true, 0), ("原点またぎ・宇宙・−15", 1.0, true, 0), ("はがす表裏・宇宙・x", 1.0, true, 0), ("はがす表裏・宇宙・y", 1.0, true, 0), ("はがす表裏・宇宙・z", 1.0, true, 0), ("はがす表裏・宇宙・w", 1.0, true, 0), ("はがす表裏・リボン・x", 1.0, true, 0), ("はがす表裏・リボン・y", 1.0, true, 0), ("はがす表裏・リボン・z", 1.0, true, 0), ("はがす表裏・リボン・w", 1.0, true, 0), ("はがす表裏・リボン・z・面のまま", 1.0, true, 0), ("はがす表裏・リボン・z・裏から", 1.0, true, 0), ("はがす表裏・宇宙・y・裏から", 1.0, true, 0), ("色の場・リボン・平行", 1.0, true, 0), ("色の場・リボン・傾き3", 1.0, true, 0), ("色の場・リボン・傾き8", 1.0, true, 0), ("色の場・リボン・傾き15", 1.0, true, 0), ("色の場・宇宙・平行", 1.0, true, 0), ("色の場・宇宙・傾き8", 1.0, true, 0), ("色の場・ネオン・傾き8", 1.0, true, 0), ("色の場・ビーズ・傾き3", 1.0, true, 0), ("色の場・ビーズ・傾き8", 1.0, true, 0), ("色の場・ビーズ・傾き15", 1.0, true, 0), ("色の場・ばっさり・リボン・Z回転", 1.0, true, 0), ("色の場・ばっさり・リボン・Z回転・裏", 1.0, true, 0), ("色の場・ばっさり・宇宙・Z回転・裏", 1.0, true, 0), ("色の場・ばっさり・リボン・Z回転80・裏", 1.0, true, 0), ("色の場・ばっさり・ビーズ・Z回転85・裏", 1.0, true, 0), ("色の場・ばっさり・宇宙・Z回転", 1.0, true, 0), ("色の場・ばっさり・ネオン・Z回転", 1.0, true, 0), ("色の場・ばっさり・ビーズ・Z回転85", 1.0, true, 0), ("色の場・リボン・詰めた・傾き3", 1.0, true, 0), ("ばっさり・ビーズ", 1.0, true, 0), ("4D切断・ホップ・詰めた", 1.0, true, 0), ("ばっさり・ホップ", 1.0, true, 0), ("ばっさり・ホップ・引きはがす途中", 1.0, true, 0), ("4D切断・詰めた・宇宙", 1.0, true, 0), ("4D切断・詰めた・リボン・内核", 1.0, true, 0), ("ばっさり・詰めた・宇宙", 1.0, true, 0), ("ばっさり・詰めた・内核", 1.0, true, 0), ("ばっさり・詰めた・引きはがす途中", 1.0, true, 0), ("4D切断・リボン・正面", 1.0, true, 0), ("4D切断・リボン・120胞体", 1.0, true, 0), ("ばっさり・リボン", 1.0, true, 0), ("ばっさり・リボン・引きはがす途中", 1.0, true, 0), ("ばっさり・リボン・円錐", 1.0, true, 0), ("ばっさり・リボン・120胞体", 1.0, true, 0), ("ばっさり・ネオン・まっすぐ・横A", 1.0, true, 0), ("ばっさり・ネオン・まっすぐ・横B", 1.0, true, 0), ("ばっさり・ネオン・まっすぐなし・横A", 1.0, true, 0), ("ばっさり・ネオン・まっすぐなし・横B", 1.0, true, 0), ("ばっさり・ネオン・まっすぐ・斜め", 1.0, true, 0), ("ばっさり・まっすぐ・黒", 1.0, true, 0), ("ばっさり・ネオン・120胞体", 1.0, true, 0), ("ばっさり・ネオン", 1.0, true, 0), ("ばっさり・殻のまま", 1.0, true, 0), ("座標軸・プラスのみ", 1.0, true, 0), ("座標軸・立体", 1.0, true, 0), ("宇宙", 1.0, true, 0), ("宇宙・正面", 1.0, true, 0), ("宇宙・半透明・星の遠近", 1.0, true, 2), ("平面・手前", 1.0, true, 0), ("平面・x", 1.0, true, 0), ("平面・ポリゴン", 1.0, true, 0), ("4D切断", 1.0, true, 0), ("4D切断・宇宙", 1.0, true, 0), ("4D切断x・正面", 1.0, true, 0), ("4D切断x", 1.0, true, 0), ("4D切断・立体・回した", 1.0, true, 0), ("4D切断・線", 1.0, true, 0), ("4D切断・立体・宇宙", 1.0, true, 0), ("4D切断・立体・帯だけ", 1.0, true, 0), ("4D切断・ステンド・宇宙", 1.0, true, 0), ("4D切断・宇宙のまま", 1.0, true, 0), ("4D切断・宇宙のまま・通常", 1.0, true, 0), ("4D切断・宇宙のまま・厚み", 1.0, true, 0), ("4D切断・宇宙のまま・平行", 1.0, true, 0), ("4D切断・宇宙のまま・平行のすき間", 1.0, true, 0), ("4D切断・ステンド", 1.0, true, 0), ("4D切断・経度", 1.0, true, 0), ("4D切断・円錐", 1.0, true, 0), ("4D切断・全部", 1.0, true, 0), ("4D切断・120胞体", 1.0, true, 0), ("4D切断・120胞体・輪", 1.0, true, 0), ("4D切断・120胞体・ステンド", 1.0, true, 0), ("4D切断・経度・宇宙のまま", 1.0, true, 0), ("4D切断・120胞体・宇宙のまま", 1.0, true, 0), ("ばっさり・120胞体", 1.0, true, 0), ("ばっさり・経度・ステンド", 1.0, true, 0), ("ばっさり・ステンド・宇宙", 1.0, true, 0), ("ワイヤー", 0.0, false, 1), ("ワイヤー・宇宙", 1.0, true, 1), ("ハイブリッド・宇宙", 1.0, true, 0), ("ダイブ0.2", 1.0, true, 0), ("ダイブ0.45", 1.0, true, 0), ("ダイブ0.60", 1.0, true, 0), ("ダイブ0.70", 1.0, true, 0), ("ダイブ0.75", 1.0, true, 0), ("ダイブ0.50・三人称", 1.0, true, 0), ("ダイブ0.65・三人称", 1.0, true, 0), ("ダイブ0.80・三人称", 1.0, true, 0), ("ダイブ0.65", 1.0, true, 0), ("ダイブ0.8", 1.0, true, 0), ("ダイブ0.9", 1.0, true, 0), ("ダイブ0.65・軸なし", 1.0, true, 0), ("ダイブ1.00・三人称", 1.0, true, 0), ("ダイブ1.00・地平球・三人称", 1.0, true, 0), ("4D地上・歩いた跡", 1.0, true, 0), ("4D地上・宇宙・歩いた跡", 1.0, true, 0), ("4D地上・正面・歩いた跡", 1.0, true, 0), ("4D地上・ダイブ・歩いた跡", 1.0, true, 0), ("4D地上・首振り・歩いた跡", 1.0, true, 0), ("4D地上・入る途中・歩いた跡", 1.0, true, 0), ("ダイブ0.80・地平球・三人称", 1.0, true, 0), ("ダイブ0.65・地平球", 1.0, true, 0), ("ダイブ1.00・予定の道・三人称", 1.0, true, 0), ("ダイブ1.00・予定の道・急カーブ・三人称", 1.0, true, 0), ("ダイブ0.00・予定の道・急カーブ", 1.0, true, 0), ("ダイブ0.00・予定の道", 1.0, true, 0), ("ダイブ1.00・巨大彗星・三人称", 1.0, true, 0), ("ダイブ1.00・右へカーブ・三人称", 1.0, true, 0), ("ダイブ1.00・上へカーブ・三人称", 1.0, true, 0), ("ダイブ1.00・南へ・三人称", 1.0, true, 0), ("ダイブ0.80・南へ・三人称", 1.0, true, 0), ("ダイブ0.60・三人称", 1.0, true, 0), ("球層・4方向", 1.0, true, 0), ("ダイブ0.60・4方向", 1.0, true, 0), ("ダイブ1.00・4方向・三人称", 1.0, true, 0), ("ダイブ1.00・南へ・4方向・三人称", 1.0, true, 0), ("ダイブ0.60・軸の色", 1.0, true, 0), ("球層・軸の色・宇宙", 1.0, true, 0), ("ダイブ0.60・4方向・深海", 1.0, true, 0), ("球層・4方向・深海", 1.0, true, 0), ("球層・4方向・宇宙", 1.0, true, 0), ("球層・4方向・宇宙・天の川の中心", 1.0, true, 0), ("球層・軸の色", 1.0, true, 0), ("球層・軸の色・ワイヤー", 0.0, false, 1)]
        for (name, gloss, glare, mode) in scenes {
            if let o = ProcessInfo.processInfo.environment["S3_PNG_ONLY"], !name.contains(o) { continue }   // 名前にこの文字を含む場面だけ
            for side in [HyperLabRenderer.Side.left, .right] {
                let st = HyperLabState(); st.pitch = 0.55; st.roll = -0.35; st.gloss = gloss; st.glare = glare; st.mode = mode
                if name.contains("極z") { st.gridPoleZ = true }                 // 球殻の網目の極を z に
                var smoothSelf: SIMD4<Double>? = nil
                if (name.hasPrefix("トンネル") || name.hasPrefix("ランをダイブで")) && side == .left { continue }
                HyperLabRenderer.hzForce = name.contains("地平球")        // 地平球（さんぽの設定）を、さんぽの窓なしで
                st.viewYaw = 0.5; st.viewPitch = 0.3
                if name.hasPrefix("4D地上") { st.groundOn = true; st.viewYaw = name.contains("正面") ? 0 : 0.35; st.viewPitch = name.contains("正面") ? 0 : 0.15; if name.contains("宇宙") { st.spaceMode = 1 }; if name.contains("ダイブ") { st.diveOn = true; st.diveT = 1; st.diveThird = true; st.diveManual = true }; if name.contains("首振り") { st.groundYaw = 0.6; st.groundPitch = -0.3 } }
                if name.hasPrefix("正面") { st.pitch = 0.0203; st.roll = -0.0962; st.viewYaw = 0; st.viewPitch = 0; st.leftDist = 5.56; st.viewDist = 7.5 }   // ウェブ版の今の画面と同じ向き・大きさ
                let sfxs = ["・通常", "・布", "・光"]; var key = name, sfxOn: Set<String> = []
                while let sx = sfxs.first(where: { key.hasSuffix($0) }) { key = String(key.dropLast(sx.count)); sfxOn.insert(sx) }   // 「・通常」宇宙モードなし・「・光」スペースリボン・「・布」（今はリボンのまま）
                switch key {   // 「・通常」：同じ場面を 宇宙モードなしで（下で）
                case "4D切断・黒", "4D切断・ガラス":   // 黒・ガラスの宇宙の姿（夜空の色・奥の星が透ける）
                    st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.25; st.pitch = 0.5; st.roll = 0.35; st.spaceMode = 1; st.sliceGap = name.contains("黒") ? 0 : 1; st.sliceQ = simd_quatd(angle: 0.6, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                case "ポリゴン・傾き": st.cutOn = true; st.cutRef = 2; st.polyArm = 1; st.cutWDeg = 104; st.pitch = -1.757; st.roll = -2.647; st.viewYaw = 0.87; st.viewPitch = 1.277
                case _ where name.hasPrefix("ばっさり・たまねぎ"):            // W 消失（入れ子の球）を x′ で ばっさり：切り口から 中の殻の入れ子が見える（宇宙モードでない時）
                    st.pitch = 0; st.roll = 0; st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0.1
                    st.sliceGap = name.contains("リボン") ? 7 : name.contains("宇宙の線") ? 3 : name.contains("ガラス") ? 1 : 2
                    st.viewYaw = name.hasSuffix("裏から") ? -2.4 : 0.5; st.viewPitch = 0.3
                case _ where name.hasPrefix("たて回し・"):                     // Y-Z で頭の上をこえた所：こえた後の絵は、同じ目の位置の ふつうの絵を 180° 回した物
                    st.pitch = 0.4; st.roll = 0.3
                    if name.contains("後") { st.viewYaw = 0.5; st.viewPitch = 2.4 } else { st.viewYaw = 0.5 + .pi; st.viewPitch = .pi - 2.4 }
                case _ where name.hasPrefix("2重回転・"):                       // 2 重回転の 2 つめ・3 つめの組を 1.5 秒回した所（2 つの円も）
                    st.pitch = 0.4; st.roll = 0.3; st.viewYaw = 0.5; st.viewPitch = 0.35
                    if name.contains("投影新") { st.lzw = 3 }                         // 投影（新）の左の球も いっしょに回るか（止め：回さない時の絵と くらべる）
                    st.rot2Pair = name.contains("YZ") ? 2 : 1; st.rot2XY = 30; st.rot2ZW = -45; st.rot2On = !name.contains("止め")
                    for _ in 0..<150 { st.tick(0.01) }
                case _ where name.hasPrefix("くさび本体"):                    // くさびの本体を切った時の切り口の面（物体に固定・開き 90°）。なし：前の見え方
                    st.cutOn = true; st.cutKind = 0; st.cutRef = 1; st.wedgeOnly = false; st.cutWDeg = 90; st.cutAngDeg = 35
                    st.pitch = 0; st.roll = 0; st.viewYaw = 0.5; st.viewPitch = 0.35
                    for k in [0, 1, 3, 9, 10, 11, 12] where name.contains("見た目\(k)") { st.wedgeLook = k }
                    st.wedgeFaceNone = name.contains("なし"); st.wedgeInner = name.contains("えぐるふう")
                    if name.contains("光る矢印") { st.axSel = [0, 3] }
                    if name.contains("網目の上") { st.cutAngDeg = 0; st.viewYaw = -2.7 }      // 切り口の面が 網目の経線の面とぴったり重なる（位置 0°・開き 90° ＝ ±45°）：帯が白く太く光らないか
                    if name.contains("画面") { st.cutRef = 0; st.cutAngDeg = 50; st.cutWDeg = 80 }   // 画面に固定でも 切り口の面（見る人から見て 右手前を切る）
                    if name.contains("回した") { st.roll = 0.9; st.zw = 0.6; st.viewYaw = 1.1 }
                    if name.contains("切り口だけ") { st.wedgeOnly = true }
                case _ where name.hasPrefix("大円"):                            // 大円に見せる：アナから方位・仰角の大円が 外の球面いっぱいの円に見えるか
                    let pr = name.split(separator: "・")
                    if name.contains("どこから") || name.contains("アナを通る") {
                        // どこからでも：適当な所から 適当な向きへの大円（アナを通らない）。アナを通る方は、面から 方位・仰角が戻るかも見る
                        let k = Double(pr.last ?? "1") ?? 1
                        st.roll = 0.4 * k; st.zw = -0.3 * k; st.viewYaw = 0.7 * k; st.viewPitch = 0.2
                        var p: (a: SIMD4<Double>, b: SIMD4<Double>)
                        if name.contains("アナを通る") {
                            st.gcAz = 10; st.gcEl = 0
                            let az = (Double(pr[2]) ?? 0) * .pi / 180, el = (Double(pr[3]) ?? 0) * .pi / 180
                            let d = SIMD4<Double>(cos(el) * cos(az), cos(el) * sin(az), sin(el), 0), q = SIMD4<Double>(0, 0, 0, 1)
                            p = (q * cos(0.7) + d * sin(0.7), d * cos(0.7) - q * sin(0.7))   // アナより先の所から（同じ大円）
                        } else {
                            let a = simd_normalize(SIMD4<Double>(0.3 * k, -0.5, 0.7 / k, -0.2 * k)), b0 = SIMD4<Double>(-0.4, 0.2 * k, 0.5, 0.6 / k)
                            p = (a, simd_normalize(b0 - a * simd_dot(b0, a)))
                        }
                        st.gcFromPlane(p, instant: true)
                        let g = st.gcLast ?? [], gv = SIMD4<Double>(g[0], g[1], g[2], g[3])
                        print(String(format: "  %@：w′ のずれ %.1e・%.1e　方位 %.1f 仰角 %.1f　カメラ %.0f° %.0f°", name, st.rot4(p.a, gv).w, st.rot4(p.b, gv).w, st.gcAz, st.gcEl, g[4] * 180 / .pi, g[5] * 180 / .pi))
                    } else if name.contains("線・") {
                        // 線に見せる：円の 4D の点を写すと 1 本の線に並ぶか（大円は 真ん中を通る、小円は ずれる）
                        let a = simd_normalize(SIMD4<Double>(0.3, -0.5, 0.7, -0.2)), b0 = SIMD4<Double>(-0.4, 0.2, 0.5, 0.6), b = simd_normalize(b0 - a * simd_dot(b0, a))
                        let n0 = SIMD4<Double>(0.6, 0.3, -0.2, 0.5), nn = simd_normalize(n0 - a * simd_dot(n0, a) - b * simd_dot(n0, b))
                        let rho: Double = name.hasSuffix("小円") ? 0.6 : 1, hh: Double = (1 - rho * rho).squareRoot()
                        let ring = RingS3(c: (a * hh + nn * rho) * hh, e1: a * rho - nn * hh, e2: b, rho: rho)
                        st.gcPlane = (a, b); if rho < 0.999 { st.gcSmall = ring }
                        st.roll = 0.4; st.zw = -0.3; st.viewYaw = 0.7; st.viewPitch = 0.2
                        let to = st.gcLineTarget(ring); st.gcLast = to; st.gcSet(to); st.gcShow = true
                        let gL = SIMD4<Double>(to[0], to[1], to[2], to[3]), cw: Double = st.camW / HyperLabRenderer.R
                        let pts: [SIMD3<Double>] = (0..<60).map { i in let v = st.rot4(ring.point(Double(i) / 60 * 2 * .pi), gL); let s = cw / (cw - v.w); return SIMD3(v.x, v.y, v.z) * s }
                        var far: (Double, Int) = (0, 0); for (i, q) in pts.enumerated() where simd_distance(q, pts[0]) > far.0 { far = (simd_distance(q, pts[0]), i) }
                        let dl = simd_normalize(pts[far.1] - pts[0])
                        let dev = pts.map { simd_length(($0 - pts[0]) - dl * simd_dot($0 - pts[0], dl)) }.max() ?? 9
                        let toCenter = simd_length(pts[0] - dl * simd_dot(pts[0], dl))
                        let nv = SIMD3<Double>(sin(to[4]) * cos(to[5]), sin(to[5]), cos(to[4]) * cos(to[5])), wUp: Double = st.gcUpScore(gL, nv)
                        print(String(format: "  %@：線からのずれ 最大 %.1e・線の長さ %.3f・線と真ん中の距離 %.3f・w の上向き %.2f", name, dev, far.0, toCenter, wUp))
                    } else if name.contains("離す") {
                        // アナを通らない大円を 4 つの数字で：面の高さ（いちばん高い所の w ＝ cos 離す）と、面から 4 つの数字が戻るか
                        let n4 = pr.dropFirst(2).map { Double($0) ?? 0 }
                        st.gcAz = n4[0]; st.gcEl = n4[1]; st.gcOff = n4[2]; st.gcOffDir = n4[3]; st.gcPlane = nil; st.gcGo(instant: true)
                        let p = st.gcAnaPlane(), top = (p.a.w * p.a.w + p.b.w * p.b.w).squareRoot()
                        let g = HyperLabState.gcParams(p, keepDir: 0)
                        let back = abs(remainder(g.az - n4[0], 360)) + abs(g.el - n4[1]) + abs(g.off - n4[2]) + (n4[2] > 0.1 && n4[2] < 89.9 ? abs(remainder(g.offDir - n4[3], 360)) : 0)
                        let gv = SIMD4<Double>(st.gcLast![0], st.gcLast![1], st.gcLast![2], st.gcLast![3])
                        print(String(format: "  %@：いちばん高い w %.4f（cos %.4f）・4 つの数字の戻り %.1e・w′ のずれ %.1e", name, top, cos(n4[2] * .pi / 180), back, abs(st.rot4(p.a, gv).w) + abs(st.rot4(p.b, gv).w)))
                    } else { st.gcAz = Double(pr[1]) ?? 45; st.gcEl = Double(pr[2]) ?? 45; st.gcGo(instant: true) }
                case _ where name.hasPrefix("三日月"):                          // 三日月切り：満ち欠けの角度・影の太陽・見える側
                    st.cutOn = true; st.cutKind = 3; st.moonPhase = Double(name.split(separator: "・")[1]) ?? 140
                    st.moonShadow = name.contains("影"); st.moonSee = !name.contains("見える側なし"); st.moonAxis = name.hasSuffix("・y") ? 1 : 0
                    st.wedgeFaceNone = true; st.moonRef = 1; st.moon3D = name.contains("3D")
                    st.moonCarve = name.contains("えぐる"); st.moonCarveR = 1; st.moonCarveGlow = true; st.moonCarve4D = name.contains("えぐる4D")
                    st.moonCarveW = name.contains("w′") ? 90 : name.contains("横") ? 0 : 45
                    st.moonCore = name.contains("芯") ? 0.55 : 0
                    st.moonEdge = !name.contains("クレーター") ? 0 : name.contains("・線") ? 1 : name.contains("ネオン") ? 2 : name.contains("ビーズ") ? 3 : name.contains("スペース") ? 5 : name.contains("リボン") ? 4 : 0
                    st.moonInner = !name.contains("内側なし")
                    if name.contains("クレーター") { st.moonCarveGlow = false }
                    if name.contains("XW45") { st.roll = .pi / 4 }
                    if name.contains("まくる") && name.contains("反転") { st.moonShadow = true }
                    if name.contains("まくる") {                              // えぐりまくる：残した穴 4 つ（3D の絵の中の球）
                        st.carveMany = true; st.moonCarveGlow = false
                        st.carveList = [SIMD3<Double>(1, 1, 1), SIMD3<Double>(-1, 0.6, 0.8), SIMD3<Double>(0.2, -1, 0.9), SIMD3<Double>(-0.7, -0.5, -0.2)].map { (d: SIMD3<Double>) -> [SIMD4<Float>] in
                            let c: SIMD3<Double> = simd_normalize(d) * 2.4, r: Float = 1.0
                            return [SIMD4<Float>(Float(c.x), Float(c.y), Float(c.z), r), SIMD4<Float>(1 / r, 0, 0, 1), SIMD4<Float>(0, 1 / r, 0, 0), SIMD4<Float>(0, 0, 1 / r, 0)]
                        }
                        if name.contains("うら") {                            // 今の穴は奥、残した穴は手前（正面から古い穴をのぞく）
                            let eye: SIMD3<Double> = SIMD3<Double>(sin(st.viewYaw) * cos(st.viewPitch), sin(st.viewPitch), cos(st.viewYaw) * cos(st.viewPitch))
                            let c: SIMD3<Double> = eye * 2.3, r: Float = 1.6
                            st.carveList = [[SIMD4<Float>(Float(c.x), Float(c.y), Float(c.z), r), SIMD4<Float>(1 / r, 0, 0, 1), SIMD4<Float>(0, 1 / r, 0, 0), SIMD4<Float>(0, 0, 1 / r, 0)]]
                            st.moonPhase = 0                                    // 今の穴は外で触れるだけ（どこもえぐらない。向きは奥でなくてもよい）
                        }
                    } else { st.carveMany = false; st.carveList = [] }
                    st.moonEllA = 1; st.moonEllB = 1; st.moonEllC = 1
                    if let r = name.range(of: "だ円") {                       // だ円体でえぐる：「だ円a,b,c」
                        let rest = name[r.upperBound...], v = (rest.split(separator: "・").first ?? "").split(separator: ",").compactMap { Double($0) }
                        if v.count == 3 { st.moonEllA = v[0]; st.moonEllB = v[1]; st.moonEllC = v[2] }
                    }
                    if let r = name.range(of: "隕石") {                       // 隕石：落としてからの秒（飛ぶ 0〜0.75・ドカン 0.8〜・広がる〜2.15・できた）
                        let age = Double(name[r.upperBound...]) ?? 3
                        let ey = SIMD3<Double>(sin(st.viewYaw) * cos(st.viewPitch), sin(st.viewPitch), cos(st.viewYaw) * cos(st.viewPitch))
                        st.meteorDir = simd_normalize(ey + SIMD3(0.35, 0.3, 0) - ey * 0.2); st.meteorAgeFix = age; st.meteorSeed = 12345
                    }
                    st.moonSect = name.contains("断面表") ? 1 : name.contains("断面裏") ? 2 : name.contains("断面両方") ? 3 : 0; st.moonSectGap = !name.hasSuffix("ガラス")
                    st.moonLight = name.contains("光"); st.moonGray = name.contains("月色"); st.moonTone = name.contains("暗トーン") ? 0.5 : 0; st.moonHard = name.contains("やわらか") ? 0 : 1
                    for p in HyperLabState.moonPresets where name.contains("画面" + p.0) { st.moonRef = 0; st.moonAz = p.1; st.moonEl = p.2 }
                    for (k, v) in [("黒", 0), ("ガラス", 1), ("帯", 2), ("宇宙", 3), ("リボン", 7)] where name.hasSuffix(k) { st.wedgeFaceNone = false; st.wedgeLook = v }
                case _ where name.hasPrefix("切り口の彗星"):                  // 輪切り（z′ ＝ 0）の切り口の球の上の 彗星・跡・予定の道（下で 歩いた跡を入れる）
                    st.cutOn = true; st.cutKind = 2; st.cut4Keep = 0; st.cut4Solid = true; st.cut4Axis = 2; st.cutPos = name.contains("はなれた") ? 0.2 : 0; st.sliceGap = name.contains("黒") ? 0 : 11
                    st.pitch = 0; st.roll = 0; st.spaceMode = 1; st.walk = true; st.planOn = true; st.railOn = true; st.trailCol = 2
                    if name.contains("引きはがし") { st.cut4Keep = 1; st.faceMorph = 0.7 }
                    if name.contains("大彗星") { st.cursor = 4 }
                    if name.contains("追いかけ") { st.cutFollow = true; st.cutPos = 0.5 }   // 離れた所から始めても、刃が彗星へ合う
                case _ where name.hasPrefix("輪切り面"):                      // 輪切り（z′ の刃で半分を残す）：黒い切り口の面と、なし
                    st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 2; st.cutPos = 0.2; st.sliceGap = 0
                    st.cutFaceNone = name.contains("なし")
                    if name.contains("ななめ") { st.cutPos = 0.1; st.viewYaw = 0.7; st.viewPitch = 0.35 }   // 前の「平面・ポリゴン」と同じ向き・位置
                    if name.contains("ポリゴン印") { st.cutRef = 2; st.polyArm = 1 }                        // 前のポリゴンカットの印が残っている時
                case _ where name.hasPrefix("くさび切り口"):                  // くさびの切り口だけ：半球のドーム 2 枚（物体に固定・開き 90°）
                    st.cutOn = true; st.cutKind = 0; st.cutRef = 1; st.wedgeOnly = true; st.cutWDeg = name.contains("180") ? 180 : 90; st.cutAngDeg = 35
                    if name.contains("3D") { st.cutRef = 3 }                    // 3D のくさび：絵の軸のまわり（切り口はいつも平らな板）
                    st.pitch = 0; st.roll = 0; st.viewYaw = 0.5; st.viewPitch = 0.35
                    if name.contains("4D回した") { st.roll = 0.9; st.zw = 0.6 }      // W-X・Z-W で回す：板に見えていた面が半球にふくらむ
                    if name.contains("なめらか") { st.coordModel = 6 }
                    if name.contains("芯XY") { st.cutSpine = 3 }
                    for k in [0, 2, 3, 7, 9, 10, 11, 12] where name.contains("見た目\(k)") { st.wedgeLook = k }
                    if name.contains("120") { st.coordModel = 5 }
                    if name.contains("横から") { st.viewYaw = 1.35; st.viewPitch = 0.12 }
                    if name.contains("裏から") { st.viewYaw = 0.5 + .pi }                   // 切り口の面を 裏（1 切れの外側）から：線が少し暗いか   // 切り口の面を ほぼ横から（2D の粒・帯が うすく見えるか）
                case "経度面・ハイブリッド", "経度面・ワイヤー", "経度面・半透明": st.coordModel = 1
                case "経度面・両方": st.coordModel = 2
                case "経度面・120胞体": st.coordModel = 5
                case "ダイブ0.50・120胞体", "ダイブ1.00・120胞体・三人称": st.coordModel = 5
                case "ダイブ0.10・なめらか・剛体", "ダイブ0.50・なめらか・剛体": st.coordModel = 6; st.polesMode = 1; st.fillOn = true; st.fillA = 0
                case "ダイブ0.25・なめらか", "ダイブ0.50・なめらか", "ダイブ1.00・なめらか", "ダイブ1.00・なめらか・三人称": st.coordModel = 6; st.polesMode = 1
                case "経度面・120胞体・ワイヤー": st.coordModel = 5
                case "経度面・120胞体・半透明": st.coordModel = 5
                case "経度面・120胞体・宇宙": st.coordModel = 5; st.spaceMode = 1
                case "経度面・120胞体・高さの色": st.coordModel = 5; st.c120Ring = false
                case "経度面・120胞体・輪・ワイヤー": st.coordModel = 5
                case "経度面・4方向": st.coordModel = 1; st.shellMode = 1
                case "経度面・軸の色": st.coordModel = 1; st.shellMode = 2
                case "経度面・円錐": st.coordModel = 3
                case "経度面・全部": st.coordModel = 4
                case "経度面・4D回転": st.coordModel = 1; st.zw = 0.9; st.yaw = 0.5
                case "拡張A": st.expandOn = true; st.stageView = 0
                case "拡張C": st.expandOn = true; st.stageView = 2
                case "拡張C・ほかを消す": st.expandOn = true; st.stageView = 2; st.stageOnly = true
                case "ポリゴン・上から":                                    // すいかの 4 分の 1 切り：上から見下ろして押すと、y のまわりの 90° だけ欠けて、ほかの皮ははがれない
                    st.cutOn = true; st.cutRef = 2; st.polyArm = 1; st.cutWDeg = 90; st.pitch = 0; st.roll = 0; st.viewYaw = 0.4; st.viewPitch = 1.3
                case "ポリゴン・正面":                                      // 2026-11-03 のユーザーの画面：W 消失の正面から斜めに見て、ポリゴンカット 100°
                    st.cutOn = true; st.cutRef = 2; st.polyArm = 1; st.cutWDeg = 100; st.pitch = 0; st.roll = 0; st.viewYaw = -1.341656; st.viewPitch = 0.30925
                case "R0.6の世界・歩いた跡": st.worldR = 0.6                      // R の世界：彗星・跡・目印は R ＝ 0.6 の S³ の上、外の超球はうっすら
                case "このRだけ0.4": st.rOnly = true; st.rOnlyR = 0.4
                case "ダイブ0.50・R0.4", "ダイブ1.00・R0.4・三人称": st.worldR = 0.4
                case "ダイブ0.45・くるくる", "ダイブ1.00・くるくる・三人称": st.diveSpin = 1           // くるくる：途中は 4 次元を回っている途中、寄り切るとふつうと同じ
                case "詰める・内側4層": st.fillOn = true; st.fillA = 0; st.fillLayers = 4      // 超球を詰める：10 枚の超球面を全部（内側の球層の数を変えて）
                case "詰める・内側11層": st.fillOn = true; st.fillA = 0; st.fillLayers = 11
                case "詰める20枚・自動": st.fillOn = true; st.fillA = 0; st.fillCount = 20       // 詰める数を 20 枚に（内側の球層はふつうの 4）
                case "北極からドリル", "北極からドリル・ダイブ0.45":             // 北極（+y）から掘って 3 割（R0.6）：彗星は北極の真下、札が北極と南極のどちらの近くに見えるか
                    st.poleEN = true; st.polesMode = 2; st.drillOn = true; st.drillR0 = 1; st.drillU = 0.33; st.drillS = 0.4; st.drillK = 1; st.worldR = 0.6
                    if name.hasSuffix("ダイブ0.45") { st.diveT = 0.45; st.spaceMode = 1 }
                case "内核・R0.3の世界・歩いた跡": st.chaosOn = true; st.worldR = 0.3        // 内核の演出：R ＝ 0.3 の殻は焼けた鉄の色・ゆらぐ網目
                case "内核・ドリル途中・歩いた跡": st.chaosOn = true; st.drillOn = true; st.drillR0 = 0.8; st.drillU = 0.4; st.drillS = 0.704; st.drillK = 1; st.worldR = 0.8 * (1 - 0.704)
                case "ドリル途中・歩いた跡", "ダイブ0.45・ドリル途中":             // ドリル：R 0.8 から中心へ 7 割ほど掘った所（金色の穴の線・ステージの殻がうっすら）
                    st.drillOn = true; st.drillR0 = 0.8; st.drillU = 0.4; st.drillS = 0.704; st.drillK = 1; st.worldR = 0.8 * (1 - 0.704)             // R の世界でダイブ：その S³ の自分の所へ寄る
                case "ポリゴン・4D回転":                                    // 2026-11-04 のユーザーの画面：4D で大きく回したあと（前後 −180°）。殻ごとの経度で切るので、どの殻も同じ 1 切れ
                    st.cutOn = true; st.cutRef = 2; st.polyArm = 1; st.cutWDeg = 90; st.pitch = -.pi; st.roll = 2.81; st.viewYaw = 0.5; st.viewPitch = 0.3
                case "芯WX・ポリゴン・上から", "芯WY・ポリゴン・上から", "芯XY・物体・斜め":   // くさびの芯：真上から見て、芯 W-X なら手前（上から見た手前）を x 軸のまわりで切れる・芯 W-Y は前と同じで真上からは切れない
                    st.cutOn = true; st.cutKind = 0; st.pitch = 0; st.roll = 0; st.zw = 0; st.spaceMode = 2
                    if name.contains("XY") { st.cutRef = 1; st.cutSpine = 3; st.cutAngDeg = 180; st.cutWDeg = 120; st.viewYaw = 0.6; st.viewPitch = 0.4 }
                    else { st.cutRef = 2; st.polyArm = 1; st.cutWDeg = 90; st.cutSpine = name.contains("WX") ? 0 : 1; st.viewYaw = 0.3; st.viewPitch = 1.3 }
                case "WX90極・正面・歩いた跡", "WY90極・正面・歩いた跡":   // W-X・W-Y ＋90° で、アナ極の行った軸を真正面から（W-Z の正面と同じ見え方になるはず）
                    st.pitch = 0; st.roll = 0; st.zw = 0; st.polesMode = 2; st.axes = true; st.spaceMode = 2
                    if name.hasPrefix("WX") { st.wxDeg = 90; st.viewYaw = .pi / 2; st.viewPitch = 0 } else { st.wyDeg = 90; st.viewYaw = 0; st.viewPitch = 1.45 }
                case "WZ90極・正面・歩いた跡", "WZ90極・横・歩いた跡", "WZ90極・横・宇宙・歩いた跡", "WZ90極・斜め・歩いた跡":   // W-Z ＋90°：アナ極が z の＋（天極のいた所）へ出てくる（宇宙モードの入・切で見え方が同じか）
                    st.zw = -.pi / 2; st.pitch = 0; st.roll = 0; st.polesMode = 2; st.axes = true
                    st.viewYaw = name.contains("横") ? 1.35 : name.contains("斜め") ? 0.7 : 0; st.viewPitch = name.contains("斜め") ? 0.35 : 0
                    st.spaceMode = name.contains("宇宙") ? 1 : 2
                case "視点X": st.roll = .pi / 2; st.pitch = 0; st.viewYaw = 0; st.viewPitch = 0; st.axes = true
                case "視点Z": st.zw = -.pi / 2; st.pitch = 0; st.roll = 0; st.viewYaw = 0; st.viewPitch = 0; st.axes = true
                case "2重回転A": st.rot2On = true; st.polesMode = 2; st.yaw = 0.3; st.zw = 0.3
                case "2重回転B": st.rot2On = true; st.polesMode = 2; st.yaw = 1.0; st.zw = 1.0
                case "ZW影": st.zw = 0.7; st.lzw = 1
                case "ZW両方": st.zw = 0.7; st.lzw = 2
                case "ZW奥行き": st.zw = 0.7; st.lzw = 3
                case "ZW奥行き90": st.zw = .pi / 2; st.lzw = 3
                case "ZW奥行き150": st.zw = 2.6; st.lzw = 3
                case "投影新・yを捨てる": st.zw = 0.7; st.pitch = 0.7; st.lzw = 3; st.axes = true; st.hide3 = 1
                case "輪郭・40": st.zw = 0.7; st.pitch = 0.5; st.lzw = 8; st.axes = true
                case "輪郭・0・斜め", "輪郭・0・斜め・のばさない": st.zw = 0.0; st.pitch = 1.1; st.roll = 0.4; st.lzw = 8; st.axes = true; st.outlineRound = !name.hasSuffix("のばさない")   // いちばんつぶれる 0° を斜めから
                case "輪郭・90": st.zw = -1.59; st.pitch = -0.37; st.roll = 1.05; st.lzw = 8; st.axes = true
                case "投影新・zを捨てる": st.zw = 0.7; st.pitch = 0.7; st.lzw = 3; st.axes = true
                case "軸入れかえ・xy": st.lzw = 7; st.axes = true; st.pitch = 0.5; st.roll = -0.4; st.zw = 0
                case "軸入れかえ・yz": st.lzw = 7; st.axes = true; st.axView = 1; st.axViewFrom = 1; st.pitch = 0.5; st.roll = -0.4; st.zw = 0
                case "軸入れかえ・ZW残り": st.lzw = 7; st.axes = true; st.zw = 0.9; st.pitch = 0; st.roll = 0
                case "軸入れかえ・途中": st.lzw = 7; st.axes = true; st.axView = 1; st.axViewFrom = 0.5; st.zw = 0.9
                case "ZW奥行き・回す間": st.zw = 0.7; st.lzw = 3; st.axes = true; st.zwEyeOn = true; st.zwEyeFrom = 1
                case "ZW回転": st.zw = 0.7; st.lzw = 4; st.zwEyeOn = true; st.zwEyeFrom = 1                 // ⇧ を押している間（z を見る目）
                case "ZW回転90": st.zw = .pi / 2; st.lzw = 4; st.zwEyeOn = true; st.zwEyeFrom = 1
                case "ZW回転・途中": st.zwBack = 0; st.zw = 0.7; st.lzw = 4; st.zwEyeOn = true; st.zwEyeFrom = 0.5        // ⇧ を離して戻る途中くらい（目 0.5）
                case "ZW回転・x化け": st.zw = -0.7; st.lzw = 4; st.axes = true; st.zwMorph = 2; st.zwEyeFrom = 1           // x を z に化けさせた（y 軸のまわりに傾く）
                case "ZW回転・y化け": st.zw = 0.7; st.lzw = 4; st.axes = true; st.zwMorph = 1; st.zwEyeFrom = 1
                case "ZW回転・つぶす途中": st.zw = 0.7; st.lzw = 4; st.zwBack = 1; st.zwEyeOn = true; st.zwEyeFrom = 0.5
                case "ZW回転・つぶれた": st.zw = 0.7; st.lzw = 4; st.zwBack = 1
                case "ZW回転150・右z・回す間": st.zw = 2.6; st.lzw = 4; st.axes = true; st.zwCapturePhi(); st.zwEyeOn = true; st.zwEyeFrom = 1   // 右の z に合わせた向きで、90° をこえて回している間
                case "ZW回転150・右z・つぶす途中": st.zw = 2.6; st.lzw = 4; st.axes = true; st.zwBack = 1; st.zwCapturePhi(); st.zwEyeOn = true; st.zwEyeFrom = 0.5
                case "超球輪郭150・つぶす途中": st.zw = 2.6; st.lzw = 4; st.axes = true; st.zwBack = 2; st.zwCapturePhi(); st.zwEyeOn = true; st.zwEyeFrom = 0.5
                case "超球輪郭150・つぶれた": st.zw = 2.6; st.lzw = 4; st.axes = true; st.zwBack = 2; st.zwCapturePhi()
                case "超球輪郭60・つぶれた": st.zw = 1.05; st.lzw = 4; st.zwBack = 2
                case "超球輪郭60・斜め": st.zw = 1.05; st.lzw = 4; st.zwBack = 2; st.lViewYaw = 0.6; st.lViewPitch = 0.4
                case "超球輪郭90・つぶれた": st.zw = 1.5708; st.lzw = 4; st.zwBack = 2
                case "投影新・回した・歩いた跡": st.zw = 0.9; st.lzw = 3; st.polesMode = 2
                case "投影新・yを捨てる・歩いた跡": st.zw = 0.7; st.pitch = 0.7; st.lzw = 3; st.axes = true; st.hide3 = 1; st.polesMode = 2
                case "投影新・傾けた・歩いた跡": st.zw = 0.9; st.pitch = 0.6; st.roll = 0.4; st.lzw = 3; st.axes = true; st.polesMode = 2
                case "正円・輪郭40": st.zw = 0.7; st.pitch = 0.5; st.lzw = 8; st.axes = true; st.polesMode = 2
                case "正円・輪郭0": st.lzw = 8; st.axes = true
                case "正円・輪郭傾けた": st.zw = 0.9; st.pitch = 0.6; st.roll = 0.4; st.lzw = 8; st.axes = true
                case "輪郭こま・0・歩いた跡", "輪郭こま・XW・歩いた跡", "輪郭こま・XW・回る・歩いた跡":   // Z-W 90° のあと X-W：止める時はアナ・カタが動かない
                    st.zw = .pi / 2; st.lzw = 8; st.axes = true; st.polesMode = 2; st.hintFixed = !name.contains("回る")
                    st.p3BaseSet = false; _ = st.p3BaseNow()                // ずらす向きは回す前（X-W 0）でおぼえる
                    if name.contains("XW") { st.roll = 1.0 }
                case "経度輪郭・0", "経度輪郭・XW", "経度投影・YW", "両方輪郭・XW":   // 左の球の経度面：緯度の殻と同じく 4D で回して影の輪郭に
                    st.coordModel = name.hasPrefix("両方") ? 2 : 1; st.lzw = name.contains("投影") ? 3 : 8; st.axes = true; st.polesMode = 2
                    if !name.hasSuffix("・0") { st.zw = .pi / 2 }
                    st.p3BaseSet = false; _ = st.p3BaseNow()
                    if name.contains("XW") { st.roll = 1.0 }
                    if name.contains("YW") { st.pitch = 1.0 }
                case "120胞体・傾けた": st.coordModel = 5; st.roll = 0.7; st.pitch = 0.5   // 3D で傾けても、線（辺）がガラスの面のふちに乗ったまま
                case "120胞体輪郭・0", "120胞体輪郭・XW", "120胞体投影・YW", "120胞体輪郭・ZW":   // 左の球の正 120 胞体：w ＝ 0 の大きな球面に乗せて 4D で回す
                    st.coordModel = 5; st.lzw = name.contains("投影") ? 3 : 8; st.axes = true; st.polesMode = 2
                    if !name.hasSuffix("・0") { st.zw = .pi / 2 }
                    st.p3BaseSet = false; _ = st.p3BaseNow()
                    if name.contains("XW") { st.roll = 1.0 }
                    if name.contains("YW") { st.pitch = 1.0 }
                case "円錐輪郭・0", "円錐輪郭・XW", "円錐投影・YW":   // 左の球の円錐：ふちの円＋経線の半分を、歩いた跡と同じ写し方で
                    st.coordModel = 3; st.lzw = name.contains("投影") ? 3 : 8; st.axes = true; st.polesMode = 2
                    if !name.hasSuffix("・0") { st.zw = .pi / 2 }
                    st.p3BaseSet = false; _ = st.p3BaseNow()
                    if name.contains("XW") { st.roll = 1.0 }
                    if name.contains("YW") { st.pitch = 1.0 }
                case "輪郭40・歩いた跡": st.zw = 0.7; st.pitch = 0.5; st.lzw = 8; st.axes = true; st.polesMode = 2
                case "投影新・回さない・歩いた跡": st.lzw = 3; st.polesMode = 2
                case "超球輪郭60・歩いた跡": st.zw = 1.05; st.lzw = 4; st.zwBack = 2; st.polesMode = 2
                case "ZW回転60・つぶす・歩いた跡": st.zw = 1.05; st.lzw = 4; st.zwBack = 1; st.polesMode = 2
                case "ZW回転60・回す間・歩いた跡": st.zw = 1.05; st.lzw = 4; st.zwBack = 2; st.polesMode = 2; st.zwEyeOn = true; st.zwEyeFrom = 1
                case "ZW回転150・右z・つぶれた": st.zw = 2.6; st.lzw = 4; st.axes = true; st.zwBack = 1; st.zwCapturePhi()            // つぶれたあと：z(w) の矢印は下向き（w の＋の層が下）
                case "沈む輪": st.zw = 0.9; st.lzw = 6
                case "沈む輪・回す間": st.zw = 0.9; st.lzw = 6; st.axes = true; st.zwEyeOn = true; st.zwEyeFrom = 1
                case "沈む輪・つぶれた": st.zw = 0.9; st.lzw = 6; st.axes = true
                case "沈む輪・回す間・初期": st.zw = 0.9; st.lzw = 6; st.axes = true; st.zwEyeOn = true; st.zwEyeFrom = 1; st.pitch = 0; st.roll = 0; st.viewYaw = 0.5; st.viewPitch = 0.3
                case "沈む輪・パンケーキ": st.zw = 0.9; st.lzw = 6; st.zwSub = 2
                case "沈む輪・遠近": st.zw = 0.9; st.lzw = 6; st.zwSink = 1
                case "沈む輪90": st.zw = .pi / 2; st.lzw = 6; st.zwSink = 2
                case "4軸": st.zw = 0.7; st.lzw = 5; st.axes = true; st.proj4 = 0; st.obl4 = 2
                case "4軸・まっすぐ": st.zw = 0.7; st.lzw = 5; st.axes = true; st.obl4 = 2
                case "4軸・ふだん": st.zw = 0.7; st.lzw = 5; st.axes = true
                case "4D変身・ふだん": st.zw = 0.7; st.lzw = 5; st.axes = true
                case "4D変身・戻った": st.zw = .pi / 2; st.lzw = 5; st.axes = true; st.d5Yaw = st.viewYaw; st.d5Pitch = st.viewPitch; st.d5CamOn = true; st.d5CamFrom = 1
                case "4D変身・変身中": st.zw = 0.7; st.lzw = 5; st.axes = true; st.zwEyeOn = true; st.zwEyeFrom = 1; st.d5Yaw = st.viewYaw; st.d5Pitch = st.viewPitch; st.d5CamOn = true; st.d5CamFrom = 1
                case "4軸・遠近なし": st.zw = 0.7; st.lzw = 5; st.axes = true; st.persp4 = 0
                case "4軸・短い": st.zw = 0.7; st.lzw = 5; st.axes = true; st.oblLen = 0.3
                case "4軸・まっすぐ0度": st.zw = 0; st.lzw = 5; st.axes = true; st.obl4 = 2
                case "4軸・0度": st.zw = 0; st.lzw = 5; st.axes = true; st.proj4 = 0; st.obl4 = 2
                case "4軸・w斜め": st.zw = 0.7; st.lzw = 5; st.axes = true; st.obl4 = 3; st.proj4 = 0
                case "ZW回転・戻り": st.zwBack = 0; st.zw = 0.7; st.lzw = 4                                              // ⇧ を離したあと（元の目）
                case "断面カット・画面": st.cutOn = true; st.cutRef = 0; st.cutAngDeg = 0; st.cutWDeg = 120
                case "断面カット・物体": st.cutOn = true; st.cutRef = 1; st.cutAngDeg = 90; st.cutWDeg = 120
                case "断面カット・3D・y90", "断面カット・3D・y90・回した", "断面カット・物体・y90":
                    st.cutOn = true; st.cutKind = 0; st.cutRef = name.contains("3D") ? 3 : 1; st.cutSpine = 1; st.cutAngDeg = 45; st.cutWDeg = 90
                    if name.hasSuffix("回した") { st.pitch = 0.6; st.roll = 0.4 }
                case "ポリゴンカット": st.cutOn = true; st.cutRef = 2; st.polyArm = 1; st.cutWDeg = 200
                case "引き出す・物体": st.cutOn = true; st.cutRef = 1; st.cutAngDeg = 300; st.cutWDeg = 90; st.cutSplit = true; st.cutPull = 0.6; st.pullNow = 0.6
                case "引き出す・ポリゴン": st.cutOn = true; st.cutRef = 2; st.polyArm = 1; st.cutWDeg = 90; st.cutSplit = true; st.cutPull = 0.7; st.pullNow = 0.7; st.viewYaw = 0.5; st.viewPitch = 0.35
                case "ばっさり・軸の名前で戻る途中":
                    st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 3; st.cutPos = 0.1; st.pitch = 0.6; st.roll = 0.4; st.viewYaw = 0.5; st.viewPitch = 0.3
                    HyperLabState.rightViewSize = CGSize(width: 900, height: 760)
                    st.faceMode = 3; st.faceMorph = 0.55; st.faceBackQ = simd_quatd(angle: 1.2, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                case "切り口だけ・真ん中の軸", "切り口だけ・真ん中の軸・傾けた":   // 切り口に垂直な軸（w）は真ん中につぶれて、名前だけ
                    st.cutOn = true; st.cutKind = 2; st.cut4Axis = 3; st.cutPos = 0.1; st.viewYaw = 0.5; st.viewPitch = 0.3
                    if name.hasSuffix("傾けた") { st.pitch = 0.5; st.roll = 0.35 } else { st.pitch = 0; st.roll = 0 }
                    st.sliceQ = simd_quatd(angle: 0.6, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                    HyperLabState.rightViewSize = CGSize(width: 900, height: 760)
                case "ばっさり・yマイナス", "ばっさり・yプラス", "ばっさり・yマイナス・回した":   // レンズで w が＋の半分の見えている側（faceFlip）
                    st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 1; st.cutPos = name.contains("マイナス") ? -0.48 : 0.48; st.viewYaw = 0.5; st.viewPitch = 0.3
                    if name.hasSuffix("回した") { st.pitch = 0.6; st.roll = 0.4 } else { st.pitch = 0; st.roll = 0 }
                    HyperLabState.rightViewSize = CGSize(width: 900, height: 760)
                case "ばっさり・xで切り直す途中":   // 切り口だけ（w′ で切った）で x を押した：x′ で切ったばっさりへ回しながら
                    st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0.1; st.pitch = 0.6; st.roll = 0.4; st.viewYaw = 0.5; st.viewPitch = 0.3
                    HyperLabState.rightViewSize = CGSize(width: 900, height: 760)
                    st.faceMode = 3; st.faceMorph = 0.55; st.faceBackQ = simd_quatd(angle: 1.2, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                case "ばっさり・引きはなす", "ばっさり・切り口だけへ":
                    st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 3; st.cutPos = 0.1; st.pitch = 0.6; st.roll = 0.4; st.viewYaw = 0.5; st.viewPitch = 0.3
                    HyperLabState.rightViewSize = CGSize(width: 900, height: 760)
                    if name.hasSuffix("引きはなす") { st.faceDrag = CGSize(width: 230, height: -110) } else { st.faceDrag = CGSize(width: 110, height: -50); st.faceMorph = 0.5 }
                case "ばっさり・x": st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0.1; st.viewYaw = 0.5; st.viewPitch = 0.3; HyperLabState.rightViewSize = CGSize(width: 900, height: 760)
                case "ばっさり・w・回した": st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 3; st.cutPos = 0.0; st.pitch = 0.6; st.roll = 0.4; st.viewYaw = 0.5; st.viewPitch = 0.3
                case "ばっさり・分ける": st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0.1; st.cutSplit = true; st.cutPull = 0.8; st.pullNow = 0.8; st.viewYaw = 0.5; st.viewPitch = 0.3
                case "ばっさり・ネオン・宇宙", "ばっさり・ネオン": st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0.1; st.sliceGap = 6; st.spaceMode = name.hasSuffix("宇宙") ? 1 : 0; st.viewYaw = 0.5; st.viewPitch = 0.3
                case "ばっさり・ネオン・切り口だけへ":
                    st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 3; st.cutPos = 0.1; st.pitch = 0.6; st.roll = 0.4; st.viewYaw = 0.5; st.viewPitch = 0.3; st.sliceGap = 6; st.spaceMode = 1
                    HyperLabState.rightViewSize = CGSize(width: 900, height: 760)
                    st.faceDrag = CGSize(width: 110, height: -50); st.faceMorph = 0.5
                case "ばっさり・ネオン・W正面", "ばっさり・ネオン・W正面・引きはがす途中", "ばっさり・ネオン・W正面・ほぼ球":
                    st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0.1; st.pitch = 0; st.roll = 0; st.zw = 0; st.yaw = 0; st.viewYaw = 0.5; st.viewPitch = 0.3; st.sliceGap = 6; st.spaceMode = 1
                    HyperLabState.rightViewSize = CGSize(width: 900, height: 760)
                    if name.hasSuffix("途中") { st.faceDrag = CGSize(width: 110, height: -50); st.faceMorph = 0.3 }
                    if name.hasSuffix("ほぼ球") { st.faceDrag = CGSize(width: 110, height: -50); st.faceMorph = 0.8 }
                case "4D切断・ネオン・正面A", "4D切断・ネオン・正面B":
                    st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.1; st.pitch = 0; st.roll = 0; st.zw = 0; st.yaw = 0; st.spaceMode = 1; st.sliceGap = 6
                    st.sliceQ = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1); st.viewPitch = 0.05; st.viewYaw = name.hasSuffix("A") ? .pi / 2 : 0
                case "4D切断・ネオン", "4D切断・ネオン・経度", "4D切断・ネオン・円錐", "4D切断・ネオン・全部", "4D切断・ネオン・120胞体":
                    st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.25; st.pitch = 0.5; st.roll = 0.35; st.spaceMode = 1; st.sliceGap = 6; st.sliceQ = simd_quatd(angle: 0.6, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                    if name.hasSuffix("経度") { st.coordModel = 1 }
                    if name.hasSuffix("円錐") { st.coordModel = 3 }
                    if name.hasSuffix("全部") { st.coordModel = 4 }
                    if name.hasSuffix("120胞体") { st.coordModel = 5 }
                case "ばっさり・ネオン・まっすぐ・横A", "ばっさり・ネオン・まっすぐ・横B", "ばっさり・ネオン・まっすぐなし・横A", "ばっさり・ネオン・まっすぐなし・横B", "ばっさり・ネオン・まっすぐ・斜め", "ばっさり・まっすぐ・黒":
                    st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0.5; st.sliceGap = name.hasSuffix("黒") ? 0 : 6; st.spaceMode = 1
                    st.pitch = 0.5; st.roll = 0.35; st.viewPitch = 0.05
                    st.viewYaw = name.hasSuffix("A") ? .pi / 2 : name.hasSuffix("B") ? 0 : 0.6
                    st.cutFlat = !name.contains("まっすぐなし")
                case "4D切断・詰めた・宇宙", "4D切断・詰めた・リボン・内核", "ばっさり・詰めた・宇宙", "ばっさり・詰めた・内核", "ばっさり・詰めた・引きはがす途中":   // 超球を詰めた時の切り口：中までつまった球体
                    st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.25; st.pitch = 0.5; st.roll = 0.35; st.spaceMode = 1; st.sliceGap = name.contains("リボン") ? 7 : 3
                    st.sliceQ = simd_quatd(angle: 0.6, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                    st.fillOn = true; st.fillA = 0; st.chaosOn = name.hasSuffix("内核")
                    if name.hasPrefix("ばっさり") { st.cut4Keep = 1; st.cutPos = 0.3; st.viewYaw = 0.5; st.viewPitch = 0.3 }
                    if name.hasSuffix("引きはがす途中") { st.faceDrag = CGSize(width: 110, height: -50); st.faceMorph = 0.4 }
                case "4D切断・ホップ", "4D切断・ホップ・詰めた", "ばっさり・ホップ", "ばっさり・ホップ・引きはがす途中", "4D切断・ビーズ", "4D切断・ビーズ・詰めた", "ばっさり・ビーズ", "ばっさり・ビーズ・詰めた", "4D切断・細長ビーズ", "ばっさり・細長ビーズ", "4D切断・2Dビーズ", "ばっさり・2Dビーズ":   // ホップ・縦糸のビーズ
                    st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.25; st.pitch = 0.5; st.roll = 0.35; st.spaceMode = 1; st.sliceGap = name.contains("ホップ") ? 8 : name.contains("細長") ? 10 : name.contains("2D") ? 12 : 9
                    st.sliceQ = simd_quatd(angle: 0.6, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                    if name.hasSuffix("詰めた") { st.fillOn = true; st.fillA = 0; st.chaosOn = true }
                    if name.hasPrefix("ばっさり") { st.cut4Keep = 1; st.cutPos = 0.3; st.viewYaw = 0.5; st.viewPitch = 0.3 }
                    if name.hasSuffix("引きはがす途中") { st.faceDrag = CGSize(width: 110, height: -50); st.faceMorph = 0.4 }
                case "4D切断・リボン", "4D切断・リボン・120胞体":
                    st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.25; st.pitch = 0.5; st.roll = 0.35; st.spaceMode = 1; st.sliceGap = 7; st.sliceQ = simd_quatd(angle: 0.6, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                    if name.hasSuffix("120胞体") { st.coordModel = 5 }
                case "形のまま・宇宙", "形のまま・ビーズ", "形のまま・経度", "形のまま・円錐", "形のまま・全部", "形のまま・120胞体", "形のまま・詰めた内核", "形のまま・ネオン", "形のまま・リボン":   // ⇧ で引きはがした時：断面の形のまま（w′ の向きがつぶれ、少しかたむいた）切り口だけ。軸もいっしょにゆがむ
                    st.cutOn = true; st.cutKind = 2; st.cut4Keep = 0; st.cut4Axis = 0; st.cutPos = 0.25; st.pitch = 0.5; st.roll = 0.35; st.spaceMode = 1
                    st.sliceGap = name.contains("ビーズ") ? 9 : name.contains("ネオン") ? 6 : name.contains("リボン") ? 7 : 3
                    st.sliceQ = simd_quatd(angle: 0.6, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                    st.sliceWarp = simd_double3x3(columns: (SIMD3(0.22, 0, 0), SIMD3(0.1, 1, 0), SIMD3(0.15, 0.05, 0.95)))
                    if name.hasSuffix("経度") { st.coordModel = 1 }
                    if name.hasSuffix("円錐") { st.coordModel = 3 }
                    if name.hasSuffix("全部") { st.coordModel = 4 }
                    if name.hasSuffix("120胞体") { st.coordModel = 5 }
                    if name.hasSuffix("詰めた内核") { st.fillOn = true; st.fillA = 0; st.chaosOn = true }
                case "4D切断・ビーズ・正面", "ばっさり・ビーズ・正面":   // 刃が殻と平行：切り口の球をビーズで包む
                    st.cutOn = true; st.cutKind = 2; st.cut4Axis = 3; st.cutPos = 0.1; st.pitch = 0; st.roll = 0; st.zw = 0; st.yaw = 0; st.spaceMode = 1; st.sliceGap = 9
                    st.sliceQ = simd_quatd(angle: 0.5, axis: SIMD3<Double>(1, 0, 0)); st.viewPitch = 0.05; st.viewYaw = 0
                    if name.hasPrefix("ばっさり") { st.cut4Keep = 1; st.viewYaw = 0.5; st.viewPitch = 0.3 }
                case _ where name.hasPrefix("色の場・"):   // 刃が緯度の殻と平行に近い時：切り口を殻の色の光で包む。傾けると 輪のまわりの帯へ、輪だけへ なめらかに
                    st.cutOn = true; st.cutKind = 2; st.cut4Axis = 3; st.cutPos = 0.1; st.pitch = 0; st.roll = 0; st.zw = 0; st.yaw = 0; st.spaceMode = 1
                    st.sliceGap = name.contains("リボン") ? 7 : name.contains("ネオン") ? 6 : name.contains("ビーズ") ? 9 : 3
                    st.sliceQ = simd_quatd(angle: 0.5, axis: SIMD3<Double>(1, 0, 0)); st.viewPitch = 0.05; st.viewYaw = 0
                    for d in [3.0, 8.0, 15.0] where name.hasSuffix("傾き\(Int(d))") { st.zw = d * Double.pi / 180 }
                    if name.contains("詰めた") { st.fillOn = true; st.fillA = 0 }
                    if name.contains("ばっさり") {                       // Z-W を 90°（85°）回して z から切りこむ：z′ ＝ ∓w で 刃が殻と平行
                        st.cut4Keep = 1; st.cut4Axis = 2; st.zw = (name.contains("85") ? 85 : name.contains("80") ? 80 : 90) * Double.pi / 180; st.viewYaw = name.hasSuffix("裏") ? 0.5 + Double.pi : 0.5; st.viewPitch = 0.3
                    }
                case _ where name.hasPrefix("はがす表裏・"):   // 引きはがして ほぼ球になった面：どの軸で切っても 手前の半分が明るい（切り口だけの球と同じ表・裏）
                    st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cutPos = 0.3; st.spaceMode = 1; st.viewYaw = 0.5; st.viewPitch = 0.3
                    st.sliceGap = name.contains("リボン") ? 7 : 3
                    st.cut4Axis = name.contains("・x") ? 0 : name.contains("・y") ? 1 : name.contains("・z") ? 2 : 3
                    if name.hasSuffix("裏から") { st.viewYaw = 0.5 + Double.pi }
                    if !name.hasSuffix("面のまま") { st.faceDrag = CGSize(width: 110, height: -50); st.faceMorph = 0.9 }
                case _ where name.hasPrefix("くらべ・自分地図・"):   // 自分地図を手で少し回す：なめらか以外の表示でも（緯度・経度・4 方向・正 120 胞体・ワイヤー）
                    smoothSelf = simd_normalize(SIMD4<Double>(0.05, 1, 0.04, 0.06))
                    st.diveT = 1; st.diveOn = true; st.diveManual = true; st.polesMode = 1
                    if name.contains("経度") { st.coordModel = 1 }
                    if name.contains("4方向") { st.shellMode = 1 }
                    if name.contains("えぐる") { st.naviCarve = true; st.naviCarveR = name.contains("・小") ? 0.4 : 1 }   // 自分地図のえぐり
                    if name.contains("えぐる") && name.contains("ふちなし") { st.naviCarveEdge = 0; st.naviCarveBowl = false }
                    if name.contains("えぐる") { st.naviCarveCyl = name.contains("円柱") }
                    if name.contains("120胞体") { st.coordModel = 5 }
                    if name.contains("ななめ見") { st.naviDragYaw = 0.7; st.naviDragPitch = 0.35; st.naviDragging = true }
                case "くらべ・輪郭・z回転・歩いた跡": st.lzw = 8; st.zw = 0.9; st.lPersp = true   // 輪の時（なめらかの玉と 外がわの形・跡の場所をくらべる）
                case _ where name.hasPrefix("なめらか・"):   // なめらか（境目なしの球面）：線も帯もなく、4 軸の色まぜだけ。切ると色がなめらかに変わる球
                    st.coordModel = 6; if name.contains("宇宙") { st.spaceMode = 1 }
                    if name.contains("切り口") || name.contains("ばっさり") { st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.25; st.cut4Keep = name.contains("ばっさり") ? 1 : 0; st.sliceSpin = false }
                    if name.contains("回した") { st.zw = 0.9; st.yaw = 0.5 }
                    if name.contains("輪郭") { st.lzw = 8 }                     // 左の球が 投影（新）・輪郭：回すと 左の玉の色も動く
                    if name.contains("前後") { st.pitch = 0.6; st.roll = 0.4 }
                    if name.contains("z回転") { st.zw = 0.9; st.lPersp = true }   // z を回して 遠近（玉ねぎ）も入れる：玉が 跡の広がる所までふくらむ（はみ出さない）
                    if name.contains("丸めない") { st.outlineRound = false }
                    if name.contains("w で") { st.cut4Axis = 3 }
                    if name.contains("剛体") { st.fillOn = true; st.fillA = 0 }   // 剛体：詰めた時は 層ではなく 1 つのかたまり
                    if name.contains("くさび") && !name.contains("自分地図") {   // くさび（断面カット）：画面に固定／物体に固定／3D。広い：開き 240°
                        st.cutOn = true; st.cutKind = 0; st.cutWDeg = name.contains("広い") ? 240 : 110; st.cutAngDeg = 35; st.viewYaw = 0.5; st.viewPitch = 0.35
                        st.cutRef = name.contains("物体") ? 1 : name.contains("3D") ? 3 : 0
                    }
                    if name.contains("ななめから") { st.viewYaw = 0.7; st.viewPitch = 0.3 }
                    if name.contains("平面") {                                    // 平面で切る：物体の x の向き（ななめから見る）／画面の手前
                        st.cutOn = true; st.cutKind = 1; st.cutPos = 0.2
                        if name.contains("手前") { st.cutRef = 0; st.planeDir = 0 } else { st.cutRef = 1; st.planeAx = 0; st.viewYaw = 0.7; st.viewPitch = 0.3 }
                    }
                    if name.contains("W消失地図") { smoothSelf = simd_normalize(SIMD4<Double>(0.78, 0, 0, 0.62)); st.ovView = 3; st.ovShow = true; st.diveT = 1; st.diveOn = true; st.diveManual = true; st.polesMode = 1 }
                    if name.contains("極星") { smoothSelf = simd_normalize(SIMD4<Double>(0.3, 0.2, 0.5, 0.78)); st.polesMode = 1 }
                    if name.contains("自分") { smoothSelf = simd_normalize(SIMD4<Double>(0.55, 0.45, 0.35, name.contains("奥") ? -0.6 : 0.6)) }
                    if name.contains("自分地図") {                               // 自分地図：w ＝ 0 の極（北極 y＋・東極 x＋）のそば。切るを入れたままでも もやの玉
                        smoothSelf = simd_normalize(name.contains("東極") ? SIMD4<Double>(1, 0.05, 0.04, 0.06) : SIMD4<Double>(0.05, 1, 0.04, 0.06))
                        st.diveT = 1; st.diveOn = true; st.diveManual = true; st.polesMode = 1
                        if name.contains("くさび") { st.cutOn = true; st.cutKind = 0 }
                        if name.contains("ななめ見") { st.naviDragYaw = 0.7; st.naviDragPitch = 0.35; st.naviDragging = true }   // 手で少し回した所（押している間は戻らない）
                    }
                case _ where name.hasPrefix("B4Lab・"):   // B⁴Lab：同じ体積ずつの殻（外がわに集まる）・芯の近道レース（表面 πR と 芯 2R）
                    if name.contains("同じ体積") || name.contains("等しい間隔") || name.contains("詰めた") { st.fillOn = true; st.fillA = 0; st.fillEqual = name.contains("同じ体積") }
                    if name.contains("切る") { st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0; st.sliceGap = 7; st.spaceMode = 1 }
                    if name.contains("宇宙") { st.spaceMode = 1 }
                    if name.contains("レース") { st.raceOn = true; st.raceP = simd_normalize(SIMD4<Double>(0.5, 0.3, 0.2, 0.75)); st.raceQ = simd_normalize(SIMD4<Double>(0.3, -0.5, 0.75, -0.2)); st.raceT = 4.6 }
                case _ where name.hasPrefix("中から見る・"):   // 断面プラネタリウム：切り口だけの球の真ん中から 内がわを見る（空いっぱいに輪。極は w′ の向き）
                    st.cutOn = true; st.cutKind = 2; st.cut4Keep = 0; st.cut4Axis = 0; st.spaceMode = 1; st.viewYaw = 0.5; st.viewPitch = 0.3; st.sliceSpin = false
                    st.sliceGap = name.contains("宇宙") ? 3 : name.contains("ビーズ") ? 9 : name.contains("ガラス") ? 1 : name.contains("黒") ? 0 : name.contains("ステンド") ? 4 : 7
                    st.cutPos = name.contains("はじ") ? 0.8 : 0.2; st.sliceInside = true; st.sliceInK = name.contains("途中") ? 0.55 : 1
                    if name.contains("詰めた") { st.fillOn = true; st.fillA = 0 }
                case _ where name.hasPrefix("はじで消える・"):   // 刃をはじ（±1）へ：切り口の球が小さくなって消える手前（小さな球が 殻の色の光で見える）
                    st.cutOn = true; st.cutKind = 2; st.cut4Keep = name.contains("ばっさり") ? 1 : 0; st.cut4Axis = 0; st.spaceMode = 1; st.viewYaw = 0.5; st.viewPitch = 0.3
                    st.sliceGap = name.contains("リボン") ? 7 : name.contains("ビーズ") ? 9 : 3
                    st.cutPos = name.hasSuffix("99") ? 0.99 : 0.95
                case _ where name.hasPrefix("原点またぎ・"):   // ばっさりの刃が原点をまたぐ：レンズの 2 枚の表裏が入れかわっても、明るさがぱっと変わらない（＋1 と −1 がほぼ同じ絵）
                    st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.spaceMode = 1; st.viewYaw = 0.5; st.viewPitch = 0.3
                    st.sliceGap = name.contains("リボン") ? 7 : 3
                    for (k, v) in [("＋15", 0.15), ("＋3", 0.03), ("＋1", 0.01), ("−1", -0.01), ("−3", -0.03), ("−15", -0.15)] where name.hasSuffix(k) { st.cutPos = v }
                case "4D切断・リボン・正面":
                    st.cutOn = true; st.cutKind = 2; st.cut4Axis = 3; st.cutPos = 0.1; st.pitch = 0; st.roll = 0; st.zw = 0; st.yaw = 0; st.spaceMode = 1; st.sliceGap = 7
                    st.sliceQ = simd_quatd(angle: 0.5, axis: SIMD3<Double>(1, 0, 0)); st.viewPitch = 0.05; st.viewYaw = 0
                case "ばっさり・リボン", "ばっさり・リボン・引きはがす途中", "ばっさり・リボン・円錐", "ばっさり・リボン・120胞体", "ばっさり・リボン・横":
                    if name.hasSuffix("120胞体") { st.coordModel = 5 }
                    st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0.3; st.sliceGap = 7; st.spaceMode = 1; st.viewYaw = 0.5; st.viewPitch = 0.3
                    if name.contains("引きはがす途中") { st.faceDrag = CGSize(width: 110, height: -50); st.faceMorph = 0.4 }   // 「・通常」が後ろに付いても
                    if name.hasSuffix("円錐") { st.coordModel = 3 }
                    if name.contains("リボン・横") { st.viewYaw = .pi / 2 - 0.35; st.viewPitch = 0.12 }   // 切り口の面を ほぼ正面から
                case "ばっさり・ネオン・経度", "ばっさり・ネオン・120胞体":
                    st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0.1; st.sliceGap = 6; st.spaceMode = 1; st.viewYaw = 0.5; st.viewPitch = 0.3
                    st.coordModel = name.hasSuffix("経度") ? 1 : 5
                case "ばっさり・殻のまま・宇宙": st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0.1; st.sliceGap = 3; st.spaceMode = 1; st.viewYaw = 0.5; st.viewPitch = 0.3
                case "ばっさり・殻のまま": st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0.1; st.sliceGap = 3; st.viewYaw = 0.5; st.viewPitch = 0.3
                case "ばっさり・帯だけ": st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0.1; st.sliceGap = 2; st.viewYaw = 0.5; st.viewPitch = 0.3
                case "彗星・歩いた跡": st.cursor = 1
                case "巨大彗星・歩いた跡": st.cursor = 3
                case "大彗星・歩いた跡": st.cursor = 4
                case "予定の道・歩いた跡": st.cursor = 1
                case "線の彗星・歩いた跡": st.cursor = 2
                case "極・前の丸・歩いた跡": st.symGlow = false; st.polesMode = 2
                case "跡・白い光・歩いた跡": st.trailCol = 1
                case "極・通った札・歩いた跡": st.polesMode = 2
                case "極・英語・歩いた跡": st.poleEN = true; st.polesMode = 2
                case "跡・軸の色・宇宙・歩いた跡": st.trailCol = 2; st.spaceMode = 1
                case "極・光・宇宙・歩いた跡": st.polesMode = 2; st.spaceMode = 1
                case "4D遠近・かすみ": st.depth4On = true; st.depth4 = 1
                case "4D遠近・ぼかし・ワイヤー": st.depth4On = true; st.depth4 = 2
                case "4D遠近・両方": st.depth4On = true; st.depth4 = 3
                case "4D遠近・両方・宇宙": st.depth4On = true; st.depth4 = 3; st.spaceMode = 1
                case "彗星・宇宙・歩いた跡": st.cursor = 1; st.spaceMode = 1
                case "球層・4方向": st.shellMode = 1
                case "球層・4方向・深海": st.shellMode = 1; st.spaceMode = 2
                case "球層・4方向・宇宙": st.shellMode = 1; st.spaceMode = 1
                case "球層・4方向・宇宙・天の川の中心": st.shellMode = 1; st.spaceMode = 1; st.viewYaw = 0.9; st.viewPitch = -0.4
                case "球層・軸の色", "球層・軸の色・ワイヤー": st.shellMode = 2
                case "球層・軸の色・宇宙": st.shellMode = 2; st.spaceMode = 1
                case "さんぽ印・歩いた跡": st.cursor = 0
                case "座標軸・プラスのみ": st.axPlus = true
                case "座標軸・立体": st.axThin = false
                case "宇宙": st.spaceMode = 1
                case "ワイヤー・宇宙", "ハイブリッド・宇宙": st.spaceMode = 1
                case "平面・手前": st.cutOn = true; st.cutKind = 1; st.cutRef = 0; st.planeDir = 0; st.cutPos = 0
                case "平面・x": st.cutOn = true; st.cutKind = 1; st.cutRef = 1; st.planeAx = 0; st.cutPos = -0.2
                case "平面・ポリゴン": st.cutOn = true; st.cutKind = 1; st.cutRef = 2; st.polyArm = 1; st.cutPos = 0.1; st.viewYaw = 0.7; st.viewPitch = 0.35
                case "4D切断": st.cutOn = true; st.cutKind = 2; st.cutPos = 0.3
                case "4D切断x・正面": st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.2; st.pitch = 0; st.roll = 0; st.viewYaw = 0.35; st.viewPitch = 0.25
                case "4D切断x": st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.2
                case "4D切断・立体・回した": st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.25; st.pitch = 0.5; st.roll = 0.35; st.sliceQ = simd_quatd(angle: 0.6, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                case "4D切断・宇宙のまま": st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.25; st.pitch = 0.5; st.roll = 0.35; st.spaceMode = 1; st.sliceGap = 3; st.sliceQ = simd_quatd(angle: 0.6, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                case "4D切断・宇宙のまま・厚み": st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.25; st.pitch = 0.5; st.roll = 0.35; st.spaceMode = 1; st.sliceGap = 7; st.sliceQ = simd_quatd(angle: 0.6, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                case "4D切断・宇宙のまま・平行", "4D切断・宇宙のまま・平行のすき間", "4D切断・ネオン・平行", "4D切断・ネオン・平行のすき間":   // w′ で回さずに切る：刃が殻と平行。殻にぴったり（殻がまるごと）・殻と殻のすき間（星だけ）
                    let n = max(2, st.layers), dth = (Double.pi / 2 - HyperLabRenderer.MIN_THETA) / Double(n - 1)
                    st.cutOn = true; st.cutKind = 2; st.cut4Axis = 3; st.zw = 0; st.pitch = 0; st.roll = 0; st.spaceMode = 1; st.sliceGap = name.contains("ネオン") ? 6 : 3
                    st.cutPos = cos(HyperLabRenderer.MIN_THETA + dth * (name.hasSuffix("すき間") ? 3.5 : 3))
                case "4D切断・ステンド・宇宙": st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.25; st.pitch = 0.5; st.roll = 0.35; st.spaceMode = 1; st.sliceGap = 4; st.sliceQ = simd_quatd(angle: 0.6, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                case "4D切断・経度", "4D切断・円錐", "4D切断・全部", "4D切断・120胞体", "4D切断・120胞体・輪", "4D切断・120胞体・ステンド", "4D切断・経度・宇宙のまま", "4D切断・120胞体・宇宙のまま", "ばっさり・120胞体", "ばっさり・経度・ステンド":
                    st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.25; st.pitch = 0.5; st.roll = 0.35; st.sliceGap = 1
                    st.sliceQ = simd_quatd(angle: 0.6, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                    st.coordModel = name.contains("経度") ? 1 : name.contains("円錐") ? 3 : name.contains("全部") ? 4 : 5
                    if name.hasSuffix("・輪") { st.c120Ring = true }
                    if name.contains("ステンド") { st.sliceGap = 4 }
                    if name.hasSuffix("宇宙のまま") { st.sliceGap = 3; st.spaceMode = 1 }
                    if name.hasPrefix("ばっさり") { st.cut4Keep = 1; st.cut4Axis = 3; st.cutPos = 0.1; st.viewYaw = 0.5; st.viewPitch = 0.3 }
                case "宇宙ステンド", "宇宙ステンド・厚み", "宇宙ステンド・経度", "宇宙ステンド・120胞体", "宇宙ステンド・ばっさり", "宇宙ステンド・平行":
                    st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.25; st.pitch = 0.5; st.roll = 0.35; st.spaceMode = 1; st.sliceGap = 5
                    st.sliceQ = simd_quatd(angle: 0.6, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                    if name.hasSuffix("経度") { st.coordModel = 1 }
                    if name.hasSuffix("120胞体") { st.coordModel = 5 }
                    if name.hasSuffix("ばっさり") { st.cut4Keep = 1; st.cut4Axis = 3; st.cutPos = 0.1; st.viewYaw = 0.5; st.viewPitch = 0.3 }
                    if name.hasSuffix("平行") { st.cut4Axis = 3; st.pitch = 0; st.roll = 0; st.cutPos = 0.3 }   // 刃が殻と平行
                case "4D切断・ステンド": st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.25; st.pitch = 0.5; st.roll = 0.35; st.sliceGap = 4; st.sliceQ = simd_quatd(angle: 0.6, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                case "ばっさり・ステンド・宇宙": st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0.1; st.sliceGap = 4; st.spaceMode = 1; st.viewYaw = 0.5; st.viewPitch = 0.3
                case "4D切断・立体・宇宙": st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.25; st.pitch = 0.5; st.roll = 0.35; st.spaceMode = 1; st.sliceGap = 1; st.sliceQ = simd_quatd(angle: 0.6, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                case "4D切断・立体・帯だけ": st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.25; st.pitch = 0.5; st.roll = 0.35; st.sliceGap = 2; st.sliceQ = simd_quatd(angle: 0.6, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
                case "4D切断・線": st.cutOn = true; st.cutKind = 2; st.cut4Axis = 0; st.cutPos = 0.2; st.cut4Solid = false
                case "4D切断・宇宙": st.cutOn = true; st.cutKind = 2; st.cutPos = 0.1; st.spaceMode = 1
                case "宇宙・半透明・星の遠近": st.spaceMode = 1; st.starDepth = 0.8
                case "宇宙・正面": st.spaceMode = 1; st.pitch = 0.0203; st.roll = -0.0962; st.viewYaw = 0; st.viewPitch = 0
                default: break
                }
                if sfxOn.contains("・通常") { st.spaceMode = 2 }
                if sfxOn.contains("・光") && st.sliceGap == 7 { st.sliceGap = 11 }
                if let js = ProcessInfo.processInfo.environment["S3_PNG_SET"], let d = (try? JSONSerialization.jsonObject(with: Data(js.utf8))) as? [String: Any] { st.apply(d); st.noSave = true }   // 確かめ用：場面の設定に上書き（例 {"spaceMode":1,"layers":11}）
                if ProcessInfo.processInfo.environment["S3_PNG_USER"] != nil, let d = UserDefaults(suiteName: "io.github.nonisgh.s3walk")?.dictionary(forKey: HyperLabState.saveKey) { st.apply(d); st.noSave = true; if let v = ProcessInfo.processInfo.environment["S3_PNG_WLOOK"], let k = Int(v) { if k < 0 { st.wedgeFaceNone = true } else { st.wedgeLook = k } } }   // 確かめ用：アプリに保存してある超球の設定のまま（読むだけ）      // スペースリボン（光るリボン）                    // 断面の通常の姿（宇宙モードなし）
                st.p3Yaw = st.viewYaw; st.p3Pitch = st.viewPitch   // 投影（新）・輪郭：おぼえた角度＝右の角度
                st.bump()
                let (iw, ih) = name.hasPrefix("正面") ? (1024, 1536) : (900, 760)   // 正面はウェブ版の右の枠（1024×1536）と同じ形
                guard let r = HyperLabRenderer(side: side, state: st, view: nil) else { continue }
                if let p = smoothSelf { r.walkOverride = { .init(trail: [], pos: p) } }   // なめらか・自分：自分のいる所だけ（跡なし）
                if name.hasPrefix("切り口の彗星") {
                    // 乗る：W-X の大きな円（どこも z ＝ 0。切り口の球の大円をぐるぐる）。刺さる：Z-W の円（切り口を 2 点で貫く）。彗星は 刃の所
                    let ride = !name.contains("刺さる")
                    func pt(_ a: Double) -> SIMD4<Double> { ride ? SIMD4<Double>(sin(a), 0, 0, cos(a)) : simd_normalize(SIMD4<Double>(0.3, 0.2, sin(a), cos(a))) }
                    let a0 = ride ? 2.2 : Double.pi
                    let tr: [SIMD4<Double>] = (0...200).map { pt(a0 - 2.0 + 2.0 * Double($0) / 200) }
                    let pl: [SIMD4<Double>] = (1...200).map { pt(a0 + 2.5 * Double($0) / 200) }
                    let rail: [SIMD4<Double>] = (0...400).map { pt(2 * Double.pi * Double($0) / 400) }
                    let f = simd_normalize(pt(a0 + 1e-3) - pt(a0))
                    r.walkOverride = { .init(trail: tr, pos: pt(a0), fwd: f, vL: f, plan: pl, dist: 1.0, rail: rail) }
                }
                HyperLabRenderer.fogOff = name.contains("殻で")
                if name.contains("自分地図") && side == .right, let p = smoothSelf {   // 超球の窓の地図（自分地図）として描く：w の向きへ進んでいる所
                    func clean(_ v: SIMD4<Double>, _ o: [SIMD4<Double>]) -> SIMD4<Double> { var t = v; for q in o { t -= q * simd_dot(t, q) }; return simd_normalize(t) }
                    let f = clean(SIMD4(0, 0, 0, 1), [p]), rr = clean(name.contains("東極") ? SIMD4(0, 1, 0, 0) : SIMD4(1, 0, 0, 0), [p, f]), uu = clean(SIMD4(0, 0, 1, 0), [p, f, rr])
                    r.walkOverride = { .init(trail: [], pos: p, fwd: f, vR: rr, vU: uu, vL: f) }
                    r.overview = true; r.ovMotion = false; r.domOverride = 1
                    for k in 0..<45 { r.clockOverride = 1000 + Double(k) * 0.1; _ = r.image(160, 135) }
                }
                if name.contains("W消失地図") && side == .right {             // 超球の窓の地図（W 消失地図）として描く：見え方が定まるまで 45 コマ進める
                    r.overview = true; r.ovMotion = true; r.domOverride = 1
                    for k in 0..<45 { r.clockOverride = 1000 + Double(k) * 0.1; _ = r.image(160, 135) }
                }
                if name.hasPrefix("ダイブ") {                                    // 少し歩いた所から、景色の向きでダイブ（宇宙モード）
                    var c = Camera(); c.az = 50; var tr: [SIMD4<Double>] = []
                    if name.contains("南へ") { c.az = 0; c.el = 0; c.w = Walker(p: SIMD4(0, 0, 0, 1), r: SIMD4(1, 0, 0, 0), u: SIMD4(0, 0, 1, 0), f: SIMD4(0, -1, 0, 0)) }   // アナ極から南極（−y）へ向かう＝天の川の中を見る
                    for _ in 0..<120 { let L = c.lookFrame().L; c.w.p = nrm(c.w.p + L * 0.01); orthoFrame(&c.w); tr.append(c.w.p) }   // 見ている向きへ 1.2 歩いた跡
                    let F = c.viewFrame()
                    // 予定の道：まっすぐ 0.4 進んでから、右へ大きくカーブ（工事の看板のような光が走る所）
                    var plan: [SIMD4<Double>] = []
                    if name.contains("予定の道") { let turnStep = name.contains("急カーブ") ? 5.0 : 1.6; var c2 = c; for k in 0..<130 { if k > 20 && k < 80 { c2.az += turnStep }; let L = c2.lookFrame().L; c2.w.p = nrm(c2.w.p + L * 0.02); orthoFrame(&c2.w); plan.append(c2.w.p) } }
                    r.walkOverride = { .init(trail: tr, pos: c.w.p, head: c.lookFrame().L, space: true, fwd: c.w.f, vR: F.R, vU: F.U, vL: F.L, fov: 70, plan: plan) }
                    st.diveT = Double(name.dropFirst(3).prefix(4)) ?? 0; st.spaceMode = 1; if name.hasSuffix("軸なし") { st.axesDive = false }; if name.contains("巨大彗星") { st.cursor = 3 }; if name.contains("4方向") { st.shellMode = 1 }; if name.contains("軸の色") { st.shellMode = 2 }; if name.hasSuffix("深海") { st.spaceMode = 2 }; if name.hasSuffix("三人称") { st.diveThird = true }; if let c = ProcessInfo.processInfo.environment["S3_CHASE"]?.split(separator: ",").compactMap({ Double($0) }), c.count == 3 { st.chaseDist = c[0]; st.chasePitch = c[1]; st.chaseYaw = c[2] }
                    if let js = ProcessInfo.processInfo.environment["S3_PNG_SET"], let d = (try? JSONSerialization.jsonObject(with: Data(js.utf8))) as? [String: Any] { st.apply(d) }   // 確かめ用の指定は ダイブの準備より強い
                }
                if name.hasPrefix("同じ道") {                                     // 大きな円を 1 周半：今いる所の前に、前の周の跡が重なる
                    var tr: [SIMD4<Double>] = []
                    for k in 0...900 { let a = Double(k) / 900 * 3 * .pi; tr.append(nrm(SIMD4(sin(a) * 0.8, 0.3, cos(a) * 0.5, sin(a + 0.4) * 0.3))) }
                    let p = tr.last!, f = nrm(tr[tr.count - 1] - tr[tr.count - 2])
                    r.walkOverride = { .init(trail: tr, pos: p, fwd: f) }
                    st.clearAhead = !name.hasSuffix("消さない")
                }
                if name.hasSuffix("歩いた跡") {                                    // 螺旋の道（極めぐりの螺旋のように）を 9 歩
                    var tr: [SIMD4<Double>] = []
                    for k in 0...900 { let s = Double(k) / 100, a = s * 0.9, b = s * 0.23; tr.append(nrm(SIMD4(cos(a) * sin(b + 0.2), sin(a) * sin(b + 0.2), sin(s * 0.5) * 0.35, cos(b + 0.2)))) }
                    let mk = [tr[150], tr[420], tr[700], nrm(SIMD4<Double>(0.3, -0.6, 0.5, 0.55))]   // 目印 4 つ（はじめの 3 つは通った）
                    // 予定の道：同じ螺旋のこれから先（4 歩ぶん）
                    let plan: [SIMD4<Double>] = name.hasPrefix("予定の道") ? (900...1300).map { k in let s = Double(k) / 100, a = s * 0.9, b = s * 0.23; return nrm(SIMD4(cos(a) * sin(b + 0.2), sin(a) * sin(b + 0.2), sin(s * 0.5) * 0.35, cos(b + 0.2))) } : []
                    r.walkOverride = { .init(trail: tr, pos: tr.last!, marks: mk, hit: [true, true, true, false], poles: [0, 2], plan: plan) }   // 極はアナ極と東極を通った
                }
                if name.hasPrefix("4D地上"), var w0 = r.walkOverride?() {      // 4D の地上：見る向きの組（進む向き・上・右）を跡の終わりから作る
                    let p = w0.pos, n = w0.trail.count
                    var f = w0.trail[n - 1] - w0.trail[n - 2]; f -= p * simd_dot(f, p); f = simd_normalize(f)
                    var u = SIMD4<Double>(0, 0, 1, 0); u -= p * simd_dot(u, p) + f * simd_dot(u, f); u = simd_normalize(u)
                    var best = SIMD4<Double>(), bl = -1.0
                    let axes4: [SIMD4<Double>] = [SIMD4<Double>(1, 0, 0, 0), SIMD4<Double>(0, 1, 0, 0), SIMD4<Double>(0, 0, 1, 0), SIMD4<Double>(0, 0, 0, 1)]
                    for e in axes4 { let dp: Double = simd_dot(e, p), df: Double = simd_dot(e, f), du: Double = simd_dot(e, u); let x: SIMD4<Double> = e - p * dp - f * df - u * du; if simd_length(x) > bl { bl = simd_length(x); best = x } }
                    w0.vR = simd_normalize(best); w0.vU = u; w0.vL = f; w0.fwd = f; w0.head = f
                    let w1 = w0; r.walkOverride = { w1 }
                    r.groundK = name.contains("入る途中") ? 0.5 : 1; r.groundKT = r.nowT   // 地上へ入りきった所（途中は半分）
                }
                if name.hasPrefix("正円・") { st.roundView = true; for _ in 0..<400 { r.roundT = -1; r.roundViewStep() } }   // 正円の向きへ向けきったところ
                st.tickDive(0)                                                   // なめらかに追う値（三人称の割合など）を、今の設定に合わせる
                if name.hasPrefix("北極からドリル") {                              // 北極に立って、x の向きを見ている
                    r.walkOverride = { HyperLabState.Walk(trail: [], pos: SIMD4(0, 1, 0, 0), head: SIMD4(1, 0, 0, 0), space: true, fwd: SIMD4(1, 0, 0, 0), vR: SIMD4(0, 0, 1, 0), vU: SIMD4(0, 0, 0, 1), vL: SIMD4(1, 0, 0, 0), fov: 70) }
                }
                if name == "ナイフ" && side == .right {                           // ナイフ：左から右へドラッグして切り開いたあと、刃を指したまま
                    let W = Double(iw), H = Double(ih), p0 = CGPoint(x: W * 0.42, y: H * 0.56), p1 = CGPoint(x: W * 0.6, y: H * 0.5)
                    r.knifeSizeOverride = CGSize(width: W, height: H); st.knifeOn = true
                    st.knifeStart = p0; st.knifePtr = p0; st.knifeDown = true; _ = r.image(iw, ih)
                    for t in 1...6 { let k = Double(t) / 6; st.knifePtr = CGPoint(x: p0.x + (p1.x - p0.x) * k, y: p0.y + (p1.y - p0.y) * k); _ = r.image(iw, ih) }
                    st.knifeDown = false; st.knifePtr = nil; st.knifeHover = p1
                }
                if name.contains("予定の道") && name.hasSuffix("三人称") { st.autoCam = true; _ = r.focusForTest(3) }   // オートカメラの見せ場（前のカーブへ向く）
                if name.contains("へカーブ") {                                    // 追いかけ：まっすぐ 1 秒のあと、0.4 秒きつく曲がった所（彗星が先へ流れ、カメラはまだ傾ききらない）
                    var c = Camera(); c.az = 50; var tr: [SIMD4<Double>] = [], turn = false
                    let up = name.contains("上へ")
                    r.walkOverride = { let F = c.viewFrame(); return .init(trail: tr, pos: c.w.p, head: c.lookFrame().L, space: true, fwd: c.w.f, vR: F.R, vU: F.U, vL: F.L, fov: 70) }
                    st.autoCam = true
                    for i in 0..<84 {
                        turn = i >= 60
                        if turn { if up { c.el += 90.0 / 60 } else { c.az += 90.0 / 60 } }
                        let L = c.lookFrame().L; c.w.p = nrm(c.w.p + L * 0.01); orthoFrame(&c.w); tr.append(c.w.p)
                        _ = r.chaseForTest(1.0 / 60)
                    }
                }
                if name.hasPrefix("光る瞬間") {                                   // 1 枚目は「まだ」、2 枚目で「通った」に変わる（当たった瞬間の光）
                    var tr: [SIMD4<Double>] = []
                    for k in 0...600 { let s = Double(k) / 100, a = s * 0.9, b = s * 0.23; tr.append(nrm(SIMD4(cos(a) * sin(b + 0.2), sin(a) * sin(b + 0.2), sin(s * 0.5) * 0.35, cos(b + 0.2)))) }
                    let mk = [tr[150], tr[420]]
                    r.walkOverride = { .init(trail: tr, pos: tr.last!, marks: mk, hit: [true, true], poles: [0, 2]) }
                    st.polesMode = 2; if name.hasSuffix("軸の色") { st.shellMode = 2 }; st.bump()
                    let now = ProcessInfo.processInfo.systemUptime                  // 目印 2 と東極に、たった今当たった
                    Journey.hitPulse = [(mk[1], now - 0.08, -1), (FIXED[2].c, now - 0.08, 2)]
                }
                var tunRestore: (() -> Void)? = nil
                if name.hasPrefix("トンネル") || name.hasPrefix("ランをダイブで") {   // 超球ラン：アナ極から x の向きへ出発して、その場面の時刻まで進める（カメラが追いつくよう、最後の 2 秒は描きながら）
                    let w0 = HyperLabState.Walk(trail: [], pos: SIMD4(0, 0, 0, 1), space: true, fwd: SIMD4(1, 0, 0, 0), vR: SIMD4(0, 0, 1, 0), vU: SIMD4(0, 1, 0, 0), vL: SIMD4(1, 0, 0, 0), fov: 70)
                    let oW = HyperLabState.walkSource, oD = HyperLabState.drillSink, oP = HyperLabState.runPoseSink, oR = HyperLabState.worldRSink
                    let dv = name.hasPrefix("ランをダイブで"); var wcur = w0           // ダイブ画面で見るラン：体もランといっしょに動かす
                    HyperLabState.walkSource = { wcur }; HyperLabState.drillSink = { _ in }; HyperLabState.worldRSink = { _ in }
                    HyperLabState.runPoseSink = dv ? { p, f in wcur.pos = p; wcur.fwd = f; wcur.vL = f } : { _, _ in }
                    if dv { r.walkOverride = { wcur }; st.diveOn = true; st.diveT = 0.45; st.diveManual = true; st.spaceMode = 1 }
                    tunRestore = { HyperLabState.walkSource = oW; HyperLabState.drillSink = oD; HyperLabState.runPoseSink = oP; HyperLabState.worldRSink = oR }
                    let ph = HyperRun.phases, tCore = ph.dropLast().map { $0.1 }.reduce(0, +), tGap = ph.prefix(3).map { $0.1 }.reduce(0, +)
                    let drill = name == "トンネル・ドリル", key = dv ? "トンネル" + name.dropFirst(7) : name
                    let tEnd: Double = ["トンネル・すれすれ": 2.5, "トンネル・すき間": tGap + 1.5, "トンネル・すき間の奥": tCore - 3.2, "トンネル・炉": tCore - 0.12, "トンネル・脱出": tCore + 0.7, "トンネル・脱出のあと": tCore + 2.2, "トンネル・ドリル": 2.4][key] ?? 1
                    st.chaosOn = true
                    st.tunnelView = !dv
                    if drill { st.startDrill() } else { st.runOn = true }
                    var t = 0.0
                    while t < tEnd {
                        st.tickRun(1.0 / 60); st.tickDrill(1.0 / 60); t += 1.0 / 60
                        if t > tEnd - 2 { r.clockOverride = 500 + t; _ = r.image(160, 135) }
                    }
                    r.clockOverride = 500 + t
                    print(String(format: "  %@：%.2f 秒 R %.3f 穴 %d（開いた %d）", name, t, st.worldR, st.tunHoles.count, st.tunHoles.filter { $0.open > 0.5 }.count))
                }
                if name.hasPrefix("花火") {                                      // 花火：名前の終わりの数字（度）まで進んだ所
                    st.noSink = true; st.spaceMode = 1; st.fireOn = true; st.fireSync = true; st.fireLines = name.contains("経線") ? 1 : 0
                    let an = name.contains("アナから")
                    st.fireP = an ? SIMD4(0, 0, 0, 1) : simd_normalize(SIMD4<Double>(0.55, 0, 0.3, 0.75))
                    func cl(_ v: SIMD4<Double>, _ o: [SIMD4<Double>]) -> SIMD4<Double> { var x = v; for q in o { x -= q * simd_dot(x, q) }; return simd_normalize(x) }
                    st.fireF = cl(SIMD4(0, 0, 1, 0), [st.fireP]); st.fireU = cl(SIMD4(0, 1, 0, 0), [st.fireP, st.fireF]); st.fireR = cl(SIMD4(1, 0, 0, 0), [st.fireP, st.fireF, st.fireU])
                    st.fireAng = (Double(name.suffix(3)) ?? 60) * .pi / 180
                    let fp = st.fireP, ff = st.fireF, fu = st.fireU, fr = st.fireR
                    r.walkOverride = { .init(trail: [], pos: fp, space: true, fwd: ff, vR: fr, vU: fu, vL: ff) }
                    if name.contains("寄り") { st.diveT = 0.6 }
                    st.fireLum = !name.contains("消")
                    if name.contains("・色") {                                     // 色と輪（前後・右左・上下の＋と−）。中：ダイブの中・一：一人称・広：超広角
                        if name.contains("中") { st.diveOn = true; st.diveT = 1; if name.contains("一") { st.diveThird = false; st.thirdK = 0 } }
                        if let i = name.firstIndex(of: "広"), let d = Double(name[name.index(after: i)...].prefix(3)) { st.wideOn = true; st.wideDeg = d }
                    }
                    if name.contains("風景") {                                    // 風景花火
                        st.fireFlow = true; let t0 = (Double(name.suffix(3)) ?? 60) * .pi / 180
                        st.fireP = fp; st.fireF = ff; st.fireU = fu; st.fireR = fr; st.fireAng = t0; st.fireCard = false
                        if name.contains("中") { st.diveOn = true; st.diveT = 1; if name.contains("一") { st.diveThird = false; st.thirdK = 0 } }
                        if let i = name.firstIndex(of: "広"), let d = Double(name[name.index(after: i)...].prefix(3)) { st.wideOn = true; st.wideDeg = d }
                        if name.contains("くらべ") && side == .right {               // 答え合わせ：180° の風景 ＝ まっすぐ走って真裏に着いた時の風景
                            func px() -> [UInt8] { guard let i = r.image(iw, ih), let d = i.dataProvider?.data as Data? else { return [] }; return [UInt8](d) }
                            func diff(_ a: [UInt8], _ b: [UInt8]) -> String { guard a.count == b.count, !a.isEmpty else { return "✗大きさ" }; var s = 0, big = 0; for i in 0..<a.count { let d = abs(Int(a[i]) - Int(b[i])); s += d; if d > 24 { big += 1 } }; return String(format: "平均の差 %.2f/255・大きくちがう所 %.2f%%", Double(s) / Double(a.count), Double(big) * 100 / Double(a.count)) }
                            st.fireMute = true; st.fireCard = false; let A = px()
                            st.fireFlow = false; st.fireAng = 0; let O = px()
                            r.walkOverride = { .init(trail: [], pos: -fp, space: true, fwd: -ff, vR: -fr, vU: -fu, vL: -ff) }; let B = px()
                            print("  答え合わせ（風景花火 180° と、真裏まで走った風景）：\(diff(A, B))　もとの風景とは：\(diff(A, O))")
                            r.walkOverride = { .init(trail: [], pos: fp, space: true, fwd: ff, vR: fr, vU: fu, vL: ff) }
                            st.fireFlow = true; st.fireAng = t0
                            var out: [String] = []
                            for (nm, f, a) in [("飛ばさない", false, 0.0), ("0°", true, 0.001), ("60°", true, 60.0), ("150°", true, 150.0), ("270°", true, 270.0)] {
                                st.fireFlow = f; st.fireAng = a * .pi / 180
                                for _ in 0..<3 { _ = r.image(2560, 1440) }
                                let ms = (0..<8).map { _ -> Double in let c = CACurrentMediaTime(); _ = r.image(2560, 1440); return (CACurrentMediaTime() - c) * 1000 }.sorted()
                                out.append(String(format: "%@ %.1f", nm, ms[4]))
                            }
                            print("  重さ（1 枚 ms、読み出しこみ）：" + out.joined(separator: "・"))
                            st.fireFlow = true; st.fireAng = t0
                        }
                    }
                    if name.contains("明るさ") && side == .right {               // 明るさくらべ：花火なしのダイブを 100 として、写真と風景花火の明るさ
                        st.diveOn = true; st.diveT = 1; st.diveThird = false; st.thirdK = 0
                        st.fireP = fp; st.fireF = ff; st.fireU = fu; st.fireR = fr; st.fireMute = true; st.fireCard = false; st.fireFlow = false; st.fireAng = 0
                        r.walkOverride = { .init(trail: [], pos: fp, space: true, fwd: ff, vR: fr, vU: fu, vL: ff) }
                        func lum(_ file: String? = nil) -> [Double] {
                            guard let i = r.image(iw, ih), let d = i.dataProvider?.data as Data? else { return [0, 0, 0] }
                            if let file, let c = CGImageDestinationCreateWithURL(URL(fileURLWithPath: dir + "/明るさ_" + file + ".png") as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(c, i, nil); CGImageDestinationFinalize(c) }
                            var s = [0.0, 0.0, 0.0]; let px = [UInt8](d); var n = 0.0
                            for k in stride(from: 0, to: px.count - 3, by: 4) { for c in 0..<3 { s[c] += Double(px[k + c]) }; n += 1 }
                            return s.map { $0 / n }
                        }
                        func show(_ nm: String, _ v: [Double]) { print(String(format: "  明るさ %@：%.1f / %.1f / %.1f", nm, v[0], v[1], v[2])) }
                        func frame() { st.fireP = fp; st.fireF = ff; st.fireU = fu; st.fireR = fr }        // はがきを入れると打ち上げ直しになるので、場所を戻す
                        if name.contains("殻") {                                   // ダイブの球殻の明るさ・遠くだけ線を半分
                            st.fireCard = false; st.fireOn = false; st.wireHalf3 = false; st.diveWireHalf = true
                            for (sz, a) in [("アナ寄り", 0.0), ("カタ寄り", 2.3)] {
                                let q = fp * cos(a) + ff * sin(a), g = ff * cos(a) - fp * sin(a)
                                r.walkOverride = { .init(trail: [], pos: q, space: true, fwd: g, vR: fr, vU: fu, vL: g) }
                                for (nm, lod, half, k) in [("線ぜんぶ", false, false, 1.0), ("前の遠く半分", true, true, 1.0), ("遠く半分", true, true, 1.0), ("遠く半分", true, true, 1.25), ("遠く半分", true, true, 1.5)] {
                                    HyperLabRenderer.lodPlain = nm.hasPrefix("前"); st.wireLOD = lod; st.diveWireHalf = half; st.diveShellK = k; st.version &+= 1
                                    show("\(sz)・\(nm)・\(k)", lum("殻_\(sz)_\(nm)_\(k)"))
                                }
                            }
                            HyperLabRenderer.lodPlain = false; continue
                        }
                        for k in [1.0, 2.0] {
                            r.renderKOverride = k; st.fireCard = false; frame()
                            show("線\(Int(k)) 花火なし", lum("線\(Int(k))なし"))
                            for (nm, old, lk) in [("前", true, 1.0), ("0.5", false, 0.5), ("0.7", false, 0.7), ("1", false, 1.0)] {
                                HyperLabRenderer.panoLineOld = old; HyperLabRenderer.panoLineK = lk
                                st.fireCard = true; st.fireCard360 = true; st.fireFull = true; frame(); st.fireShotNeed = true; st.fireAng = 0
                                if let cb = r.queue.makeCommandBuffer() { r.panoStep(cb, all: true); cb.commit(); cb.waitUntilCompleted() }
                                st.fireAng = 1; show("線\(Int(k)) 写真 57°・太さ \(nm)", lum("線\(Int(k))写真\(nm)"))
                            }
                        }
                        HyperLabRenderer.panoLineOld = false; HyperLabRenderer.panoLineK = 1; frame()
                        r.renderKOverride = 1; st.fireCard = false; st.fireFlow = true; frame()
                        for w in [Float(0.12)] {
                            HyperLabRenderer.flowNearW = w
                            for a in [210, 270, 330] { st.fireAng = Double(a) * .pi / 180; show("風景花火 \(a)°・すかす広さ \(w)", lum("風景\(a)_\(w)")) }
                        }
                        st.fireAng = 20 * .pi / 180
                    }
                    if name.contains("はがき") && side == .right {                // 光のはがき：まずダイブの画面で撮ってから、その角度へ
                        let a1 = st.fireAng; st.fireCard = true
                        if name.contains("一") { st.diveThird = false; st.thirdK = 0 }     // 一人称：打ち上げた所から見ると、はがきは 180° まで動かないはず
                        st.fireP = fp; st.fireF = ff; st.fireU = fu; st.fireR = fr; st.fireShotNeed = true; st.fireAng = 0; st.diveOn = true; st.diveT = 1
                        st.fireCard360 = name.contains("円"); st.fireFull = name.contains("全"); st.fireShotNeed = true
                        if st.fireCard360, let cb = r.queue.makeCommandBuffer() {     // 360°：6 面を一度に撮って、かかった時間も
                            st.fireShotNeed = true
                            let c0 = CACurrentMediaTime(); r.panoStep(cb, all: true); let c1 = CACurrentMediaTime(); cb.commit(); cb.waitUntilCompleted()
                            print(String(format: "  6 面：GPU %.1f ms・CPU %.1f ms", (cb.gpuEndTime - cb.gpuStartTime) * 1000, (c1 - c0) * 1000))
                            if name.hasSuffix("斜・300") {                                  // 本番と同じ撮り方：1 コマに 1 面ずつ、撮り終わってから貼る
                                st.fireShot = nil; st.fireShotNeed = true; var ms: [String] = []
                                for _ in 0..<6 { if let q = r.queue.makeCommandBuffer() { r.panoStep(q); q.commit(); q.waitUntilCompleted(); ms.append(String(format: "%.1f", (q.gpuEndTime - q.gpuStartTime) * 1000)) } }
                                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                                print("  1 コマ 1 面：GPU \(ms.joined(separator: "・")) ms・写真 \(st.fireShot?.cube == nil ? "✗ない" : "あり")")
                            }
                        } else { _ = r.image(iw, ih) }
                        st.fireAng = a1
                        if let i = name.firstIndex(of: "広"), let d = Double(name[name.index(after: i)...].prefix(3)) { st.wideOn = true; st.wideDeg = d }   // 超広角
                        print("  \(name)：写真 \(st.fireShot?.tex?.width ?? 0)×\(st.fireShot?.tex?.height ?? 0)")
                        if name.contains("裏") { r.walkOverride = { .init(trail: [], pos: fp, space: true, fwd: -ff, vR: -fr, vU: fu, vL: -ff) } }
                        if name.contains("着") { r.walkOverride = { .init(trail: [], pos: -fp, space: true, fwd: -ff, vR: fr, vU: fu, vL: -ff) } }   // 前へまっすぐ 180° 走って、真裏に着いた所
                        if name.contains("斜") { let a: SIMD4<Double> = ff * 0.62 + fr * 0.62, f3 = simd_normalize(a + fu * 0.5), r3 = simd_normalize(fr - ff), u3 = simd_normalize(fu - f3 * simd_dot(fu, f3)); r.walkOverride = { .init(trail: [], pos: fp, space: true, fwd: f3, vR: r3, vU: u3, vL: f3) } }   // 立方体の角（つなぎ目 3 本）の方を見る
                        if name.contains("歩") { let q = 0.45, p2 = fp * cos(q) + ff * sin(q), f2 = ff * cos(q) - fp * sin(q); r.walkOverride = { .init(trail: [], pos: p2, space: true, fwd: f2, vR: fr, vU: fu, vL: f2) } }   // 前へ約 26° 歩いた所
                        if name.contains("後") { r.walkOverride = { .init(trail: [], pos: fp, space: true, fwd: -ff, vR: -fr, vU: fu, vL: -ff) } }
                        if !name.contains("中") && !name.contains("後") { st.diveOn = false; st.diveT = 0 }
                    }
                    HyperLabRenderer.seeOld = name.contains("旧"); st.fireReal = !name.contains("大見")
                    if name.contains("花火・大") {                                // 花火の大きさ：打ち上げた所に止まって、三人称のダイブで見る
                        if side == .left { continue }
                        st.fireP = fp; st.fireF = ff; st.fireU = fu; st.fireR = fr; st.fireAng = (Double(name.suffix(3)) ?? 60) * .pi / 180; st.fireCard = false; st.fireFlow = false
                        st.diveOn = true; st.diveT = 1; st.cursor = 1; st.walk = true
                        r.walkOverride = { .init(trail: [], pos: fp, space: true, fwd: ff, vR: fr, vU: fu, vL: ff) }
                    }
                    if name.contains("乗る") {                                    // 花火に乗る：彗星は同じ速さで前へ走っている（止：止まっている）。B 後ろ・R 右・U 上、一：一人称
                        if side == .left { continue }
                        let t0 = (Double(name.suffix(3)) ?? 60) * .pi / 180, a = name.contains("止") ? 0 : t0, q = fp * cos(a) + ff * sin(a), g = ff * cos(a) - fp * sin(a)
                        st.fireP = fp; st.fireF = ff; st.fireU = fu; st.fireR = fr; st.fireAng = t0; st.fireCard = false; st.fireFlow = false
                        st.diveOn = true; st.diveT = 1; st.cursor = 1; st.walk = true; if name.contains("一") { st.diveThird = false; st.thirdK = 0 }
                        r.walkOverride = { .init(trail: (0..<200).map { let b = a * Double($0) / 200; return fp * cos(b) + ff * sin(b) }, pos: q, space: true, fwd: g, vR: fr, vU: fu, vL: g) }
                        st.rideQuiet = true; st.fireRide = name.contains("R") ? 2 : name.contains("U") ? 4 : 1; st.rideQuiet = false
                        st.rideTo = st.rideSeat(st.fireRide); st.rideT0 = -99
                        if name.contains("見") { st.rideWatchK = 1; if let v = st.rideTo!.toward(q).v { st.rideTo!.look = HyperLabState.turnTo(st.rideTo!.look, v, 9) } }
                    }
                    if name.contains("地図") { if side == .left { continue }; r.overview = true; r.ovMotion = true; r.domOverride = 1; for k in 0..<45 { r.clockOverride = 1000 + Double(k) * 0.1; _ = r.image(160, 135) } }
                }
                if side == .right && name == "花火・はがき円全広360中一・200" {       // 重さ：ふつう・超広角・視界いっぱいを、2560 × 1440 で 12 回ずつ（真ん中の値）
                    let w0 = st.wideOn, f0 = st.fireFull, c0 = st.fireCard; var out: [String] = []
                    for (nm, w, c, f) in [("ふつう", false, false, false), ("超広角 360°", true, false, false), ("ふつう＋360°", false, true, false), ("ふつう＋視界いっぱい", false, true, true), ("超広角＋視界いっぱい", true, true, true)] {
                        st.wideOn = w; st.fireCard = c; st.fireFull = f; r.fishT = -1
                        for _ in 0..<3 { _ = r.image(2560, 1440) }
                        let ms = (0..<12).map { _ -> Double in let a = CACurrentMediaTime(); _ = r.image(2560, 1440); return (CACurrentMediaTime() - a) * 1000 }.sorted()
                        out.append(String(format: "%@ %.1f", nm, ms[6]))
                    }
                    print("  重さ（1 枚 ms、読み出しこみ）：" + out.joined(separator: "・")); st.wideOn = w0; st.fireFull = f0; st.fireCard = c0; r.fishT = -1
                }
                if name.hasPrefix("選ぶ球層") {                                    // 選んだ球層だけ
                    st.pickOn = !name.contains("全部"); let n = max(2, st.layers)
                    st.pickSet = name.contains("なし") ? [] : name.contains("赤道") ? [n] : [2, n, 2 * n - 4]
                    if name.contains("4方向") { st.shellMode = 1 }
                    if name.contains("輪切り") { st.cutOn = true; st.cutKind = 2; st.cut4Keep = 1; st.cut4Axis = 0; st.cutPos = 0.1; st.cutFaceNone = false }
                    if name.contains("ダイブ") || name.contains("地図") { st.cursor = 1; st.walk = true; let q = simd_normalize(SIMD4<Double>(0.5, 0.1, 0.2, 0.75)); let f0 = simd_normalize(SIMD4<Double>(-0.7, 0, 0, 0.6) - q * simd_dot(SIMD4<Double>(-0.7, 0, 0, 0.6), q))
                        r.walkOverride = { .init(trail: [], pos: q, space: true, fwd: f0, vR: SIMD4<Double>(0, 1, 0, 0), vU: SIMD4<Double>(0, 0, 1, 0), vL: f0) } }
                    if name.contains("ダイブ") { if side == .left { continue }; st.diveOn = true; st.diveT = 1 }
                    if name.contains("地図") { if side == .left { continue }; r.overview = true; r.ovMotion = true; r.domOverride = 1; for j in 0..<45 { r.clockOverride = 1000 + Double(j) * 0.1; _ = r.image(160, 135) } }
                    st.bump()
                }
                st.donutForce = name.hasPrefix("網・")
                if st.donutForce {                                             // ドーナツの網：太さが 25°・45°・75° になる所
                    if side == .left { continue }
                    let a0 = (Double(name.dropFirst(2).prefix(2)) ?? 45) * .pi / 180
                    func a4(_ t: Double) -> SIMD4<Double> { let v = RouteStore.wildCurve(5, t) ?? [0, 0, 0, 1]; return SIMD4(v[0], v[1], v[2], v[3]) }
                    let t = stride(from: 0.1, to: 0.53, by: 0.001).first { HyperLabState.donutFat(a4($0)) >= a0 } ?? 0.3, q = a4(t)
                    var f: SIMD4<Double> = a4(t + 1e-4) - q; f = simd_normalize(f - q * simd_dot(f, q))
                    var ax: [SIMD4<Double>] = []
                    for e in [SIMD4<Double>(0, 1, 0, 0), SIMD4<Double>(0, 0, 1, 0), SIMD4<Double>(1, 0, 0, 0), SIMD4<Double>(0, 0, 0, 1)] where ax.count < 2 {
                        var v = e; for o in [q, f] + ax { v -= o * simd_dot(v, o) }
                        if simd_length(v) > 0.3 { ax.append(simd_normalize(v)) }
                    }
                    let tr = (0...400).map { a4(t - 0.12 * Double(400 - $0) / 400) }, u1 = ax[0], r1 = ax[1]
                    r.walkOverride = { .init(trail: tr, pos: q, space: true, fwd: f, vR: r1, vU: u1, vL: f) }
                    st.cursor = 1; st.walk = true
                    if name.contains("ダイブ") { st.diveOn = true; st.diveT = 1 }
                    if name.contains("地図") { r.overview = true; r.ovMotion = true; r.domOverride = 1; for j in 0..<45 { r.clockOverride = 1000 + Double(j) * 0.1; _ = r.image(160, 135) } }
                    st.bump()
                }
                if name.hasPrefix("技・") {                                       // 技の道：1 周歩いた跡（ダイブは 4 割の所から前を見る）
                    if side == .left { continue }
                    let k = Int(name.dropFirst(2).prefix(1)) ?? 0, dive = name.contains("ダイブ")
                    if let w = Renderer(device: MTLCreateSystemDefaultDevice()!) {
                        let rt = CustomRoute(name: "確かめ", pts: RouteStore.wildPoints(k), flow: true)
                        w.set = .plain; w.resetOnRoute(rt); w.startCustom(rt)
                        let len: Double = (w.cr.flow?.len ?? 1) * (dive ? 0.4 : 1)
                        var tr: [SIMD4<Double>] = [w.cam.w.p], d = 0.0
                        while d < len { w.crStep(0.02); d += 0.02; tr.append(w.cam.w.p) }
                        let F = w.cam.lookFrame(), q = w.cam.w.p, vr: SIMD4<Double> = w.cam.w.r, vu: SIMD4<Double> = w.cam.w.u
                        let lf: SIMD4<Double> = F.L
                        let u1: SIMD4<Double> = simd_normalize(vu - lf * simd_dot(vu, lf)), r0: SIMD4<Double> = vr - lf * simd_dot(vr, lf)
                        let r1: SIMD4<Double> = simd_normalize(r0 - u1 * simd_dot(r0, u1))
                        r.walkOverride = { .init(trail: tr, pos: q, space: true, fwd: lf, vR: r1, vU: u1, vL: lf) }
                    }
                    st.cursor = 1; st.walk = true
                    if dive { st.diveOn = true; st.diveT = 1 }
                    if name.contains("地図") { r.overview = true; r.ovMotion = true; r.domOverride = 1; for j in 0..<45 { r.clockOverride = 1000 + Double(j) * 0.1; _ = r.image(160, 135) } }
                }
                guard let img = r.image(iw, ih) else { continue }
                let url = URL(fileURLWithPath: dir).appendingPathComponent("超球_\(name)_\(side == .left ? "左" : "右").png")
                let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
                CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d); print(url.path)
                if side == .right && name.hasPrefix("ばっさり・y") { print("  \(name)：w が＋の半分の側 \(st.faceFlip)") }
                if side == .right && name == "ばっさり・x", let h = HyperLabState.faceHit {   // 切り口の面の輪郭：中は つかめる・外は つかめない
                    HyperLabState.rightViewSize = CGSize(width: 1000, height: 1000)
                    let cx = h.map { $0.x }.reduce(0, +) / CGFloat(h.count), cy = h.map { $0.y }.reduce(0, +) / CGFloat(h.count)
                    let mx = h.map { $0.x }.max()!, mn = h.map { $0.x }.min()!
                    print(String(format: "  面の輪郭 %d 点 x %.3f〜%.3f 中心 %@ 右の外 %@", h.count, mn, mx,
                                 st.faceHitAt(CGPoint(x: cx * 1000, y: cy * 1000)) ? "つかめる" : "✗つかめない",
                                 st.faceHitAt(CGPoint(x: (mx + 0.02) * 1000, y: cy * 1000)) ? "✗つかめる" : "つかめない"))
                }
                tunRestore?()
            }
        }
    }
    static func mapPNG(_ dir: String) {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev) else { return }
        let m = MapRenderer(world: r); m.backingScale = 1
        let scenes: [(String, (Renderer) -> Void)] = [
            ("地図・球層（既定、方位 30° へ 2 歩いた跡）", { r in r.set = .plain; r.cam = Camera(); r.journey = Journey(); r.walking = true; while r.journey.dist < 2 { r.step(1.0 / 60) }; r.walking = false }),
            ("地図・赤道の網目と軽い線（球層なし）", { r in r.set = .plain; r.set.shell = false; r.set.lite = true; r.cam = Camera(); r.journey = Journey(); r.walking = true; while r.journey.dist < 4 { r.step(1.0 / 60) }; r.walking = false }),
            ("地図・軸色の球層（x・y・z・w を重ねる）", { r in r.set = .plain; r.set.shAxis = true; r.cam = Camera(); r.journey = Journey(); r.walking = true; while r.journey.dist < 1 { r.step(1.0 / 60) }; r.walking = false }),
            ("地図・今いる所（宇宙の大きさ ×1）", { r in r.set = .plain; r.set.mapRange = 1; r.cam = Camera(); r.cam.walk([0, 0, 1], 1); r.journey = Journey() }),
            ("地図・今いる所（宇宙の大きさ ×30：照らす範囲が小さい）", { r in r.set = .plain; r.set.mapRange = 1; r.set.uniL = log10(30); r.cam = Camera(); r.cam.walk([0, 0, 1], 1); r.journey = Journey() }),
            ("地図・写る所（宇宙の大きさ ×30）", { r in r.set = .plain; r.set.mapRange = 2; r.set.uniL = log10(30); r.cam = Camera(); r.cam.walk([0, 0, 1], 1); r.journey = Journey() }),
            ("地図・宇宙の大きさ ×10（少し広がる・細い線）", { r in r.set = .plain; r.set.uniL = 1; r.set.mapExpand = 0.1; r.cam = Camera(); r.cam.walk([0, 0, 1], 1); r.journey = Journey() }),
            ("地図・宇宙の大きさ ×1000（1.3 倍に広がる・いちばん細い線）", { r in r.set = .plain; r.set.uniL = 3; r.set.mapExpand = 0.1; r.cam = Camera(); r.cam.walk([0, 0, 1], 1); r.journey = Journey() }),
            ("地図・光の線の軌跡（螺旋で 6 歩）", { r in r.set = .plain; r.set.trailLight = true; r.startPath(.spiral); for _ in 0..<700 { r.step(1.0 / 60) }; r.pathMode = .none }),
            ("地図・深海（もやの明るさ 0.3：殻を暗く）", { r in r.set = .plain; r.set.hazeK = 0.3; r.cam = Camera(); r.journey = Journey(); r.walking = true; while r.journey.dist < 2 { r.step(1.0 / 60) }; r.walking = false }),
            ("地図・深海・自分中心（もやの明るさ 0.3、層 10・宇宙 ×6.5）", { r in r.set = .plain; r.set.hazeK = 0.3; r.set.mapFollow = true; r.set.shellN = 10; r.set.uniL = 0.81; r.cam = Camera(); r.journey = Journey(); r.walking = true; while r.journey.dist < 0.4 { r.step(1.0 / 60) }; r.walking = false }),
            ("地図・深海・軸色（もやの明るさ 0.3）", { r in r.set = .plain; r.set.hazeK = 0.3; r.set.shAxis = true; r.cam = Camera(); r.journey = Journey(); r.walking = true; while r.journey.dist < 1 { r.step(1.0 / 60) }; r.walking = false }),
            ("地図・あなたの設定と今いる所", { r in
                if let d = UserDefaults(suiteName: "io.github.nonisgh.s3walk")?.dictionary(forKey: Store.key) {
                    var us = Settings(); us.load((d["set"] as? [String: Any]) ?? [:]); r.set = us
                    func v4(_ k: String) -> V4? { (d[k] as? [Double]).flatMap { $0.count == 4 ? V4($0[0], $0[1], $0[2], $0[3]) : nil } }
                    if let p = v4("p"), let rr = v4("r"), let u = v4("u"), let f = v4("f") { r.cam.w = Walker(p: p, r: rr, u: u, f: f); orthoFrame(&r.cam.w) }
                    r.cam.az = d["az"] as? Double ?? 0; r.cam.el = d["el"] as? Double ?? 0
                    print("  p", r.cam.w.p, "uniL", r.set.uniL, "follow", r.set.mapFollow, "shAxis", r.set.shAxis, "shellN", r.set.shellN, "mapD", r.set.mapD, "expand", r.set.mapExpand, "trail", r.journey.trail.count)
                }
            }),
            ("地図・デモ：怪獣の背中（アナ極から 1.0 進んだ所）", { r in r.set = .plain; r.backDemo(0, "怪獣"); r.walking = false; r.cam.walk([0, 0, 1], 0.65) }),
            ("地図・デモ：怪獣の背中（2.6 進んだ所）", { r in r.set = .plain; r.backDemo(0, "怪獣"); r.walking = false; r.cam.walk([0, 0, 1], 2.25) }),
            ("地図・ロケットと見ている向きの矢印", { r in r.set = .plain; r.set.shell = false; r.cam = Camera(); r.journey = Journey(); r.cam.walk([0, 0, 1], 0.6); r.cam.hy = 50; r.cam.hp = 20 }),
            ("地図・光の跡を何周も（螺旋で 12 歩、残す 2π）", { r in r.set = .plain; r.set.shell = false; r.set.trailLight = true; r.set.trailKeep = 2; r.startPath(.spiral); for _ in 0..<5000 { r.step(1.0 / 60) }; r.pathMode = .none }),
            ("地図・光の跡を何周も（螺旋で 12 歩、全部）", { r in r.set = .plain; r.set.shell = false; r.set.trailLight = true; r.startPath(.spiral); for _ in 0..<5000 { r.step(1.0 / 60) }; r.pathMode = .none }),
            ("地図・超立方体の辺めぐり（32 本を全部）", { r in r.set = .plain; r.set.shell = false; r.set.trailLight = false; r.set.trailKeep = 0; r.startPath(.cube); for _ in 0..<1900 { r.turnStep(0.02) }; r.pathMode = .none }),
            ("地図・超立方体の辺めぐり・直角・傾き 0（正面の箱の中の箱）", { r in r.set = .plain; r.set.shell = false; r.set.trailLight = false; r.set.trailKeep = 0; r.set.turnSharp = true; r.set.mapXW = 0; r.set.mapYW = 0; r.set.mapZW = 0; r.startPath(.cube); for _ in 0..<2600 { r.turnStep(0.02) }; r.pathMode = .none }),
            ("地図・自分の道（アナ・東・天・(½,½,½,½)・西 を巡回、直角）", { r in r.set = .plain; r.set.shell = false; r.set.trailLight = false; r.set.trailKeep = 0; r.set.turnSharp = true; r.journey = Journey(); r.resetNorth()
                let P = RouteStore.poles; r.startCustom(CustomRoute(name: "確かめ", pts: [RoutePoint(p: P[0].1, name: P[0].0), RoutePoint(p: P[2].1, name: P[2].0), RoutePoint(p: P[6].1, name: P[6].0), RoutePoint(p: [0.5, 0.5, 0.5, 0.5], name: "(½,½,½,½)"), RoutePoint(p: P[3].1, name: P[3].0)]))
                for _ in 0..<1500 { r.crStep(0.01) }; r.pathMode = .none }),
            ("地図・自分の道・おまかせ（東・北・東の近く：北でぐるっと電球の U ターン）", { r in r.set = .plain; r.set.shell = false; r.set.trailLight = false; r.set.trailKeep = 0; r.set.turnSharp = false; r.set.routeSmart = true; r.journey = Journey(); r.resetNorth()
                let b = nrm(V4(1, 0.3, 0, 0)); r.startCustom(CustomRoute(name: "確かめ", pts: [RoutePoint(p: [1, 0, 0, 0], name: "東極"), RoutePoint(p: [0, 1, 0, 0], name: "北極"), RoutePoint(p: [b.x, b.y, b.z, b.w], name: "東の近く")]))
                for _ in 0..<700 { r.crStep(0.01) }; r.pathMode = .none }),
            ("地図・自分の道・素通り（アナ・東・天・(½,½,½,½)・西 を、止まらずに滑らかに）", { r in r.set = .plain; r.set.shell = false; r.set.trailLight = false; r.set.trailKeep = 0; r.set.routeFlow = true; r.journey = Journey(); r.resetNorth()
                let P = RouteStore.poles; r.startCustom(CustomRoute(name: "確かめ", pts: [RoutePoint(p: P[0].1, name: P[0].0), RoutePoint(p: P[2].1, name: P[2].0), RoutePoint(p: P[6].1, name: P[6].0), RoutePoint(p: [0.5, 0.5, 0.5, 0.5], name: "(½,½,½,½)"), RoutePoint(p: P[3].1, name: P[3].0)]))
                for _ in 0..<1200 { r.crStep(0.01) }; r.pathMode = .none }),
            ("地図・二十四胞体の辺めぐり（96 本を全部）", { r in r.set = .plain; r.set.shell = false; r.set.trailLight = true; r.set.trailKeep = 0; r.startPath(.cell24); for _ in 0..<5600 { r.turnStep(0.02) }; r.pathMode = .none }),
            ("地図・光の跡を近くで横から（カーブが丸い管に見えるか）", { r in r.set = .plain; r.set.shell = false; r.set.trailLight = true; r.startPath(.spiral); for _ in 0..<2500 { r.step(1.0 / 60) }; r.pathMode = .none }),
            ("地図・宇宙（星と光る細い線）", { r in r.set = .plain; r.set.space = true; r.set.nebula = true; r.cam = Camera(); r.journey = Journey(); r.walking = true; while r.journey.dist < 2 { r.step(1.0 / 60) }; r.walking = false }),
            ("地図・宇宙・今いる所（サーチライト）", { r in r.set = .plain; r.set.space = true; r.set.nebula = true; r.set.mapRange = 1; r.cam = Camera(); r.cam.walk([0, 0, 1], 1); r.journey = Journey() }),
            ("地図・宇宙・今いる所（宇宙の大きさ ×6.5）", { r in r.set = .plain; r.set.space = true; r.set.nebula = true; r.set.mapRange = 1; r.set.uniL = log10(6.5); r.cam = Camera(); r.cam.walk([0, 0, 1], 1); r.journey = Journey() }),
            ("地図・宇宙・写る所", { r in r.set = .plain; r.set.space = true; r.set.nebula = true; r.set.mapRange = 2; r.cam = Camera(); r.cam.walk([0, 0, 1], 1); r.journey = Journey() }),
            ("地図・宇宙・4 方向レインボー", { r in r.set = .plain; r.set.space = true; r.set.nebula = true; r.set.rainbow4 = true; r.cam = Camera(); r.journey = Journey(); r.walking = true; while r.journey.dist < 2 { r.step(1.0 / 60) }; r.walking = false }),
            ("地図・宇宙・軸色の球層", { r in r.set = .plain; r.set.space = true; r.set.nebula = true; r.set.shAxis = true; r.cam = Camera(); r.journey = Journey(); r.walking = true; while r.journey.dist < 2 { r.step(1.0 / 60) }; r.walking = false }),
            ("地図・宇宙・今いる所・4 方向", { r in r.set = .plain; r.set.space = true; r.set.nebula = true; r.set.mapRange = 1; r.set.rainbow4 = true; r.cam = Camera(); r.cam.walk([0, 0, 1], 1); r.journey = Journey() }),
            ("地図・4 方向レインボー", { r in r.set = .plain; r.set.rainbow4 = true; r.cam = Camera(); r.journey = Journey(); r.walking = true; while r.journey.dist < 1 { r.step(1.0 / 60) }; r.walking = false }),
            ("地図・自分を真ん中に", { r in r.set = .plain; r.set.mapFollow = true; r.cam = Camera(); r.journey = Journey(); r.walking = true; while r.journey.dist < 1 { r.step(1.0 / 60) }; r.walking = false }),
        ]
        let w = 1200, h = 900
        let m2 = MapRenderer(world: r, slot: 2); m2.backingScale = 1
        let all = scenes + [("S² の仲間（螺旋で 8 歩いた跡・目印 2 つ）", { (r: Renderer) in r.set = .plain; r.startPath(.spiral); for i in 0..<900 { r.step(1.0 / 60); if i == 300 || i == 600 { r.addMark() } }; r.pathMode = .none })]
        for (k, (name, f)) in all.enumerated() {
            r.demo = nil; f(r); m.home(); m2.home()
            if name.contains("近くで横から") { m.dist = 4.2; m.pitch = 0.02 }
            let m = k == all.count - 1 ? m2 : m
            var (px, labels) = m.renderOffscreen(width: w, height: h)
            for (p, _, ok) in labels where ok { let x = Int(p.x), y = Int(p.y); for dy in -2...2 { for dx in -2...2 { let xx = x + dx, yy = y + dy; if xx >= 0 && xx < w && yy >= 0 && yy < h { let i = (yy * w + xx) * 4; px[i] = 255; px[i + 1] = 255; px[i + 2] = 255 } } } }
            let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            let url = URL(fileURLWithPath: dir).appendingPathComponent("map\(k).png")
            let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(d, ctx.makeImage()!, nil); CGImageDestinationFinalize(d)
            print("\(url.path)（\(name)、名前の札 \(labels.filter { $0.2 }.map { $0.1.text }.joined(separator: " "))）")
        }
        // 超球の描き方の地図（さんぽの窓の地図。設定の mapHyper）：2 歩いた跡・4 方向レインボー（さんぽと同じ）・宇宙
        let keepGet = HyperLabState.walkRendererGet
        HyperLabState.walkRendererGet = { r }
        for (k, name) in ["超球の描き方", "超球の描き方・4方向", "超球の描き方・宇宙"].enumerated() {
            r.demo = nil; r.set = .plain; r.set.rainbow4 = k == 1; r.cam = Camera(); r.journey = Journey(); r.walking = true
            while r.journey.dist < 2 { r.step(1.0 / 60) }
            let st = HyperLabState(); st.setupAsMap(); if k == 2 { st.spaceMode = 1 }
            guard let hr = HyperLabRenderer(side: .right, state: st, view: nil) else { continue }
            hr.mapOnly = true; hr.walkOverride = { r.hyperWalk() }
            guard let img = hr.image(w, h) else { continue }
            let url = URL(fileURLWithPath: dir).appendingPathComponent("maph\(k).png")
            let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
            print("\(url.path)（\(name)、受け持ち \(hr.owner ? "あり（ヘン）" : "なし")、保存しない \(st.noSave)）")
        }
        HyperLabState.walkRendererGet = keepGet
    }

    /// 東極から距離 d、(w ＋ y)／√2 の向きにずれた所で、東極の方を向いて立つ（上は z）
    static func nearEast(_ d: Double) -> Walker { Renderer.nearEast(d) }
    /// 地図に出す模型の小さな絵を、PNG に書き出す（見て確かめる用）
    static func thumbs(_ dir: String) {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev) else { return }
        for k in 0..<9 {
            guard let img = r.modelThumb(k, size: 192) else { continue }
            let url = URL(fileURLWithPath: dir).appendingPathComponent("thumb\(k).png")
            let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
        }
    }
    /// 星雲のかたまり k の方を向く
    static func aimNeb(_ c: inout Camera, _ k: Int) {
        let b = Renderer.nebBlobs[2 * k], X = V4(Double(b.x), Double(b.y), Double(b.z), Double(b.w))
        c.face(nrm(X - c.w.p * dot4(X, c.w.p)))
    }
    /// 星雲のかたまり k から距離 d の所まで歩いて、そちらを向く
    static func nearNeb(_ c: inout Camera, _ k: Int, _ d: Double) {
        aimNeb(&c, k)
        let b = Renderer.nebBlobs[2 * k], X = V4(Double(b.x), Double(b.y), Double(b.z), Double(b.w))
        let dist = acos(max(-1, min(1, dot4(X, c.w.p))))
        if dist > d { c.walk([0, 0, 1], dist - d) }
        aimNeb(&c, k)
    }
    /// 確かめの場面を PNG に（`--png 保存先のフォルダ`）
    static func png(_ dir: String) {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev) else { return }
        let w = 1600, h = 1000
        let extra: [(String, (inout Settings, inout Camera) -> Void)] = [
            ("軽い線だけ（ウェブ版の既定の見え方）", { s, c in s.shell = false; s.lite = true; c.el = 10; c.walk([0, 0, 1], 1.0) }),
            ("4 方向レインボー（極に近い殻ほど濃く）", { s, c in s.rainbow4 = true; c.el = 10; c.az = 35; c.walk([0, 0, 1], 0.8) }),
            ("模型・怪獣（東極を 0.5 手前から）", { s, c in s.mk = 4; s.modelKind = 0; s.shell = false; c.face(V4(1, 0, 0, 0)); c.walk([0, 0, 1], 1.07) }),
            ("模型・竜（東極を 0.5 手前から）", { s, c in s.mk = 4; s.modelKind = 1; s.shell = false; c.face(V4(1, 0, 0, 0)); c.walk([0, 0, 1], 1.07) }),
            ("模型・うんこ（東極を 0.5 手前から）", { s, c in s.mk = 4; s.modelKind = 2; s.shell = false; c.face(V4(1, 0, 0, 0)); c.walk([0, 0, 1], 1.07) }),
            ("模型・怪獣を斜め前から（東極から 0.5、w と y の間）", { s, c in s.mk = 4; s.modelKind = 0; s.shell = false; s.hidePair = true; c.w = nearEast(0.5); c.az = 0 }),
            ("模型・怪獣の遠回りの像（同じ所で後ろを向く＝向こう側の面が、180° 回って見える）", { s, c in s.mk = 4; s.modelKind = 0; s.shell = false; s.hidePair = true; s.maxD = 6.4; s.fog = 0.08; c.w = nearEast(0.5); c.az = 180 }),
            ("模型・いぬを斜め前から", { s, c in s.mk = 4; s.modelKind = 4; s.shell = false; s.hidePair = true; c.w = nearEast(0.5); c.az = 0 }),
            ("模型・ねこを斜め前から", { s, c in s.mk = 4; s.modelKind = 5; s.shell = false; s.hidePair = true; c.w = nearEast(0.5); c.az = 0 }),
            ("模型・たぬきを斜め前から", { s, c in s.mk = 4; s.modelKind = 6; s.shell = false; s.hidePair = true; c.w = nearEast(0.5); c.az = 0 }),
            ("模型・きつねを斜め前から", { s, c in s.mk = 4; s.modelKind = 7; s.shell = false; s.hidePair = true; c.w = nearEast(0.5); c.az = 0 }),
            ("模型・たこを斜め前から", { s, c in s.mk = 4; s.modelKind = 8; s.shell = false; s.hidePair = true; c.w = nearEast(0.5); c.az = 0 }),
            ("模型・いかを斜め前から", { s, c in s.mk = 4; s.modelKind = 9; s.shell = false; s.hidePair = true; c.w = nearEast(0.5); c.az = 0 }),
            ("模型・惑星の上のたこ（極の惑星と模型をいっしょに）", { s, c in s = Settings(); s.mk = 4; s.modelKind = 8; s.space = true; s.shell = false; c.face(V4(1, 0, 0, 0)); c.walk([0, 0, 1], 1.0) }),
            ("体験：ついてくる仲間の後ろ姿（前を見る）", { s, c in s.modelKind = 8; c.az = 25; c.el = 10; c.walk([0, 0, 1], 0.7) }),
            ("体験：ついてくる仲間の顔（振り返る）", { s, c in s.modelKind = 8; c.az = 25; c.el = 10; c.walk([0, 0, 1], 0.7) }),
            ("体験：上下反転の像（前を見る）", { s, c in s.modelKind = 9; c.az = 25; c.el = 10; c.walk([0, 0, 1], 0.7) }),
            ("体験：上下反転の像（振り返る＝ふつうの向き）", { s, c in s.modelKind = 9; c.az = 25; c.el = 10; c.walk([0, 0, 1], 0.7) }),
            ("デモ：怪獣の背中が迫ってくる・0・0.8", { s, c in s = Settings(); c.az = 20 }),
            ("デモ：怪獣の背中が迫ってくる・0・1.8", { s, c in s = Settings(); c.az = 20 }),
            ("デモ：怪獣の背中が迫ってくる・0・2.7", { s, c in s = Settings(); c.az = 20 }),
            ("デモ：怪獣の背中が迫ってくる・0・1.8・振り返る", { s, c in s = Settings(); c.az = 20 }),
            ("デモ：たこの背中が迫ってくる・7・0.8", { s, c in s = Settings(); c.az = 20 }),
            ("デモ：たこの背中が迫ってくる・7・1.8", { s, c in s = Settings(); c.az = 20 }),
            ("デモ：たこの背中が迫ってくる・7・2.7", { s, c in s = Settings(); c.az = 20 }),
            ("デモ：たこの背中が迫ってくる・7・1.8・振り返る", { s, c in s = Settings(); c.az = 20 }),
            ("デモ：怪獣の背中が迫ってくる・0・2.7・宇宙 ×13", { s, c in s = Settings(); s.uniL = 1.12; c.az = 20 }),
            ("体験：ついてくる仲間の後ろ姿（前を見る）・宇宙 ×13", { s, c in s.modelKind = 8; s.uniL = 1.12; c.az = 25; c.el = 10; c.walk([0, 0, 1], 0.7) }),
            ("星：真ん中の星にたこを置く・置いた所", { s, c in s = Settings(); s.mk = 4; s.modelKind = 8; s.shell = false; s.eq = false; c.az = 60; c.el = 10 }),
            ("星：真ん中の星にたこを置く・後ろへ下がって反対側の近く", { s, c in s = Settings(); s.mk = 4; s.modelKind = 8; s.shell = false; s.eq = false; c.az = 60; c.el = 10 }),
            ("模型・竜を斜め前から", { s, c in s.mk = 4; s.modelKind = 1; s.shell = false; s.hidePair = true; c.w = nearEast(0.5); c.az = 0 }),
            ("模型・いろいろ（球層の海・映画の光、東極を 0.5 手前から）", { s, c in s = Settings(); s.mk = 4; s.modelKind = 3; c.face(V4(1, 0, 0, 0)); c.walk([0, 0, 1], 1.07) }),
            ("4 方向レインボー", { s, c in s.rainbow4 = true; c.walk([0, 0, 1], 0.5) }),
            ("4 方向レインボー・立体・宇宙", { s, c in s = Settings(); s.rainbow4 = true; s.space = true; c.walk([0, 0, 1], 0.5) }),
            ("軸色の球層（x・y・z・w）", { s, c in s.shAxis = true; c.walk([0, 0, 1], 0.5) }),
            ("軸色の球層（w だけ）", { s, c in s.shAxis = true; s.shAxX = false; s.shAxY = false; s.shAxZ = false; c.walk([0, 0, 1], 0.5) }),
            ("軸色の球層・立体（x・y・z・w）", { s, c in s.shAxis = true; s.shellSolid = true; c.walk([0, 0, 1], 0.5) }),
            ("宇宙の大きさ ×10：深海・球層", { s, c in s = Settings(); s.uniL = 1; c.walk([0, 0, 1], 0.05) }),
            ("宇宙の大きさ ×100：深海・殻を宇宙に合わせる（61 殻）", { s, c in s = Settings(); s.uniL = 2; s.shellUni = true; c.walk([0, 0, 1], 0.05) }),
            ("宇宙の大きさ ×100：宇宙・球層・星雲", { s, c in s = Settings(); s.space = true; s.uniL = 2; aimNeb(&c, 0) }),
            ("宇宙の大きさ ×100：深海・目印の線", { s, c in s = Settings(); s.uniL = 2; c.walk([0, 0, 1], 0.3) }),
            ("宇宙の大きさ ×100：宇宙・目印の線", { s, c in s = Settings(); s.space = true; s.uniL = 2; s.nebula = false; c.walk([0, 0, 1], 0.3) }),
            ("宇宙の大きさ ×1000：宇宙・星雲", { s, c in s = Settings(); s.space = true; s.uniL = 3; s.shell = false; aimNeb(&c, 0) }),
            ("あなたの設定・軸色（今いる所から）", { s, c in
                if let d = UserDefaults(suiteName: "io.github.nonisgh.s3walk")?.dictionary(forKey: Store.key) {
                    var us = Settings(); us.load((d["set"] as? [String: Any]) ?? [:]); s = us; s.shAxis = true
                    func v4(_ k: String) -> V4? { (d[k] as? [Double]).flatMap { $0.count == 4 ? V4($0[0], $0[1], $0[2], $0[3]) : nil } }
                    if let p = v4("p"), let r = v4("r"), let u = v4("u"), let f = v4("f") { c.w = Walker(p: p, r: r, u: u, f: f); orthoFrame(&c.w) }
                    c.az = d["az"] as? Double ?? 30; c.el = d["el"] as? Double ?? 0
                }
            }),
            ("あなたの設定・網目を 90° 倒す（今いる所から）", { s, c in
                if let d = UserDefaults(suiteName: "io.github.nonisgh.s3walk")?.dictionary(forKey: Store.key) {
                    var us = Settings(); us.load((d["set"] as? [String: Any]) ?? [:]); s = us; s.gridTilt = 90
                    func v4(_ k: String) -> V4? { (d[k] as? [Double]).flatMap { $0.count == 4 ? V4($0[0], $0[1], $0[2], $0[3]) : nil } }
                    if let p = v4("p"), let r = v4("r"), let u = v4("u"), let f = v4("f") { c.w = Walker(p: p, r: r, u: u, f: f); orthoFrame(&c.w) }
                    c.az = d["az"] as? Double ?? 30; c.el = d["el"] as? Double ?? 0
                }
            }),
            ("あなたの設定（網目そのまま、比べる）", { s, c in
                if let d = UserDefaults(suiteName: "io.github.nonisgh.s3walk")?.dictionary(forKey: Store.key) {
                    var us = Settings(); us.load((d["set"] as? [String: Any]) ?? [:]); s = us
                    func v4(_ k: String) -> V4? { (d[k] as? [Double]).flatMap { $0.count == 4 ? V4($0[0], $0[1], $0[2], $0[3]) : nil } }
                    if let p = v4("p"), let r = v4("r"), let u = v4("u"), let f = v4("f") { c.w = Walker(p: p, r: r, u: u, f: f); orthoFrame(&c.w) }
                    c.az = d["az"] as? Double ?? 30; c.el = d["el"] as? Double ?? 0
                }
            }),
            ("比べ4：4 方向・殻 24", { s, c in
                if let d = UserDefaults(suiteName: "io.github.nonisgh.s3walk")?.dictionary(forKey: Store.key) {
                    var us = Settings(); us.load((d["set"] as? [String: Any]) ?? [:]); s = us; s.shAxis = false; s.rainbow4 = true; s.shCap = 24; s.cine = false
                    func v4(_ k: String) -> V4? { (d[k] as? [Double]).flatMap { $0.count == 4 ? V4($0[0], $0[1], $0[2], $0[3]) : nil } }
                    if let p = v4("p"), let r = v4("r"), let u = v4("u"), let f = v4("f") { c.w = Walker(p: p, r: r, u: u, f: f); orthoFrame(&c.w) }
                    c.az = d["az"] as? Double ?? 30; c.el = d["el"] as? Double ?? 0
                }
            }),
            ("比べ4：4 方向・殻 16", { s, c in
                if let d = UserDefaults(suiteName: "io.github.nonisgh.s3walk")?.dictionary(forKey: Store.key) {
                    var us = Settings(); us.load((d["set"] as? [String: Any]) ?? [:]); s = us; s.shAxis = false; s.rainbow4 = true; s.shCap = 16; s.cine = false
                    func v4(_ k: String) -> V4? { (d[k] as? [Double]).flatMap { $0.count == 4 ? V4($0[0], $0[1], $0[2], $0[3]) : nil } }
                    if let p = v4("p"), let r = v4("r"), let u = v4("u"), let f = v4("f") { c.w = Walker(p: p, r: r, u: u, f: f); orthoFrame(&c.w) }
                    c.az = d["az"] as? Double ?? 30; c.el = d["el"] as? Double ?? 0
                }
            }),
            ("比べ4：4 方向・殻 12", { s, c in
                if let d = UserDefaults(suiteName: "io.github.nonisgh.s3walk")?.dictionary(forKey: Store.key) {
                    var us = Settings(); us.load((d["set"] as? [String: Any]) ?? [:]); s = us; s.shAxis = false; s.rainbow4 = true; s.shCap = 12; s.cine = false
                    func v4(_ k: String) -> V4? { (d[k] as? [Double]).flatMap { $0.count == 4 ? V4($0[0], $0[1], $0[2], $0[3]) : nil } }
                    if let p = v4("p"), let r = v4("r"), let u = v4("u"), let f = v4("f") { c.w = Walker(p: p, r: r, u: u, f: f); orthoFrame(&c.w) }
                    c.az = d["az"] as? Double ?? 30; c.el = d["el"] as? Double ?? 0
                }
            }),
            ("網目の鮮やかさ 0（前）・宇宙・球層（立体）", { s, c in s = Settings(); s.space = true; s.shellSolid = true; s.solidWire = 0.46; s.lineViv = 0; c.az = 20; c.el = 8; c.walk([0, 0, 1], 0.25) }),
            ("網目の鮮やかさ 0（前）・深海・球層", { s, c in s = Settings(); s.lineViv = 0; c.az = 20; c.el = 8; c.walk([0, 0, 1], 0.25) }),
            ("網目の鮮やかさ 0.6（新しい既定）・宇宙・球層（立体）", { s, c in s = Settings(); s.space = true; s.shellSolid = true; s.solidWire = 0.46; s.lineViv = 0.6; c.az = 20; c.el = 8; c.walk([0, 0, 1], 0.25) }),
            ("網目の鮮やかさ 0.6（新しい既定）・深海・球層", { s, c in s = Settings(); s.lineViv = 0.6; c.az = 20; c.el = 8; c.walk([0, 0, 1], 0.25) }),
            ("極の惑星：東極を見る（宇宙・映画の光）", { s, c in s = Settings(); s.space = true; s.shell = false; c.face(V4(1, 0, 0, 0)); c.walk([0, 0, 1], 1.1) }),
            ("極の惑星：軸色・球層（東極へ向かう）", { s, c in s = Settings(); s.shAxis = true; c.face(V4(1, 0, 0, 0)); c.walk([0, 0, 1], 1.2) }),
            ("極の惑星：すぐそば（近いほど透ける）", { s, c in s = Settings(); s.space = true; s.shell = false; c.face(V4(1, 0, 0, 0)); c.walk([0, 0, 1], 1.57 - 0.3) }),
            ("極の惑星：画面のふち（ふちほど透ける）", { s, c in s = Settings(); s.space = true; s.shell = false; c.face(V4(1, 0, 0, 0)); c.walk([0, 0, 1], 1.0); c.az += 38 }),
            ("極の惑星：宇宙の大きさ ×100（東極のそば）", { s, c in s = Settings(); s.space = true; s.uniL = 2; c.face(V4(1, 0, 0, 0)); c.walk([0, 0, 1], 1.25) }),
            ("映画の光：宇宙・星雲を見る", { s, c in s = Settings(); s.space = true; s.shell = false; s.eq = false; s.poles = false; s.hidePair = true; aimNeb(&c, 0) }),
            ("映画の光：星雲のそば（距離 0.35）", { s, c in s = Settings(); s.space = true; s.shell = false; s.eq = false; s.poles = false; s.hidePair = true; nearNeb(&c, 1, 0.35) }),
            ("映画の光：球層＋星雲", { s, c in s = Settings(); s.space = true; s.shellRange = 1.5; s.poles = false; s.hidePair = true; aimNeb(&c, 2) }),
            ("映画の光なし（比べる）：宇宙・星雲を見る", { s, c in s = Settings(); s.space = true; s.cine = false; s.shell = false; s.eq = false; s.poles = false; s.hidePair = true; aimNeb(&c, 0) }),
            ("映画の光：球層の海（深海）", { s, c in s = Settings(); c.walk([0, 0, 1], 0.9) }),
            ("映画の光なし（比べる）：球層の海（深海）", { s, c in s = Settings(); s.cine = false; c.walk([0, 0, 1], 0.9) }),
            ("宇宙：球層＋星・天の川", { s, c in s.space = true; c.walk([0, 0, 1], 0.9) }),
            ("宇宙：星だけ（天の川の方を向く）", { s, c in s.space = true; s.shell = false; s.eq = false; s.poles = false; s.hidePair = true; c.az = 90; c.el = 10 }),
            ("宇宙：星だけ（天の川を横から）", { s, c in s.space = true; s.shell = false; s.eq = false; s.poles = false; s.hidePair = true; c.az = 0; c.el = 0; c.walk([0, 0, 1], 0.6) }),
            ("宇宙：軽い線＋星", { s, c in s.space = true; s.shell = false; s.lite = true; c.el = 10; c.walk([0, 0, 1], 1.0) }),
            ("球層＋軽い線・赤い点・相棒を隠して後ろ向き", { s, c in s.lite = true; s.orient = true; s.hidePair = true; c.walk([0, 0, 1], 0.9); c.az += 180 }),
            ("光る線（にじみ 0.5）・球層の海", { s, c in s.glow = 0.5; c.walk([0, 0, 1], 0.4) }),
            ("光る線（にじみ 0.8）・球層＋軽い線", { s, c in s.glow = 0.8; s.lite = true; c.el = 10; c.walk([0, 0, 1], 1.0) }),
            ("立体の殻・網目の明るさ 0.7（新しい既定）", { s, c in s.shellSolid = true; s.solidWire = 0.7; s.glow = 0.4; c.walk([0, 0, 1], 0.4) }),
            ("立体の殻・網目の明るさ 0.35（前）", { s, c in s.shellSolid = true; s.glow = 0.4; c.walk([0, 0, 1], 0.4) }),
            ("くっきり（線 1.8 画素）・球層の海", { s, c in s.lineCrisp = true; s.lineW = 1.8; c.walk([0, 0, 1], 0.4) }),
            ("くっきり（線 1.8 画素）・球層・壮大", { s, c in s.lineCrisp = true; s.lineW = 1.8; s.grand = true; s.shellSolid = true; c.az = -50; c.el = 25; c.walk([0, 0, 1], 1.3) }),
            ("くっきり（線 1.8 画素）・軽い線と赤道の膜（球層なし）", { s, c in s.lineCrisp = true; s.lineW = 1.8; s.shell = false; s.lite = true; c.el = 10; c.walk([0, 0, 1], 1.0) }),
            ("くっきり・にじみ 0.4（新しい既定）・球層の海", { s, c in s.lineCrisp = true; s.lineW = 1.8; s.glow = 0.4; c.walk([0, 0, 1], 0.4) }),
        ]
        let only = ProcessInfo.processInfo.environment["S3_PNG_ONLY"]   // 名前にこの文字を含む場面だけ
        for (k, (name, f)) in (refScenes() + extra).enumerated() {
            if let only, !name.contains(only) { continue }
            r.demo = nil; r.set = .plain; r.cam = Camera(); r.journey = Journey(); f(&r.set, &r.cam)
            if name.hasPrefix("星：") {
                r.markAtStar()
                if name.contains("後ろへ"), let q = r.journey.marks.last { let d = acos(max(-1, min(1, dot4(q, r.cam.w.p)))); r.cam.walk([0, 0, -1], Double.pi - d - 0.35) }
                print("  星の目印", r.journey.marks.count, r.journey.marks.last.map { acos(max(-1, min(1, dot4($0, r.cam.w.p)))) } ?? -1)
            }
            if name.hasPrefix("デモ：") {
                let parts = name.components(separatedBy: "・"), k = Int(parts[1])!, d = Double(parts[2])!
                r.backDemo(k, "模型"); r.walking = false
                r.cam.walk([0, 0, 1], d - 0.35)
                if name.contains("振り返る") { r.cam.hy = 180 }
            }
            if name.hasPrefix("体験：") {
                r.experience(name.contains("仲間") ? "self" : "flip")
                if name.contains("振り返る") { r.cam.hy = 180 }
            }
            if k == 4 { var c = Camera(); for _ in 0..<5 { c.walk([0, 0, 1], 0.6); r.journey.foot.append(c.w.p) } }   // 足あとも少し
            let px = r.renderOffscreen(width: w, height: h)
            var b = [UInt8](repeating: 255, count: w * h * 4)
            for i in 0..<(w * h) { for c in 0..<3 { b[i * 4 + c] = UInt8(max(0, min(255, px[i * 4 + c] * 255 + 0.5))) } }
            let ctx = CGContext(data: &b, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            let url = URL(fileURLWithPath: dir).appendingPathComponent("scene\(k).png")
            let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(d, ctx.makeImage()!, nil); CGImageDestinationFinalize(d)
            print("\(url.path)（\(name)）")
        }
    }

    /// あなたの設定・今いる所から、今の進む向きへまっすぐ歩きながら、何枚か描く（走り続けた時の見え方を確かめる）
    /// 確かめ：広い宇宙（×R）で、模型の目印から少し離れて前（反対側を回ってきた光の像）と後ろ（そのままの姿）を見る。もやを入れた時・入れない時
    static func bigFlip(_ dir: String) {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev) else { return }
        let w = 640, h = 400
        for (uniL, fog, d, grow) in [(0.0, 0.0, 0.6, false), (2.0, 0.0, 0.006, false), (2.0, 0.22, 0.006, false), (2.0, 0.0, Double.pi - 0.02, false), (3.0, 0.0, 0.0006, false),
                                     (2.0, 0.22, 1.2, false), (2.0, 0.22, 1.2, true), (2.0, 0.22, 2.6, true)] {
            var s = Settings(); s.mk = 4; s.uniL = uniL; s.fog = fog; s.fade = fog > 0 ? 0.25 : 0; s.maxD = grow ? 5.9 : 2 * Double.pi; s.shell = false; s.eq = false; s.poles = false; s.selfBall = false; s.foot = false; s.markGrow = grow
            r.set = s; r.cam = Camera(); r.journey = Journey(); r.journey.marks = [r.cam.w.p]; r.journey.markKinds = [7]; r.journey.marks2 = [r.journey.w2.p]
            r.cam.walk([0, 0, 1], d)
            for (name, az) in [("前", 0.0), ("後ろ", 180.0)] {
                r.cam.az = az
                let px = r.renderOffscreen(width: w, height: h)
                var b = [UInt8](repeating: 255, count: w * h * 4)
                for i in 0..<(w * h) { for c in 0..<3 { b[i * 4 + c] = UInt8(max(0, min(255, px[i * 4 + c] * 255 + 0.5))) } }
                let ctx = CGContext(data: &b, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
                let url = URL(fileURLWithPath: dir).appendingPathComponent(String(format: "big_L%.0f_fog%.2f_d%.4f%@_%@.png", uniL, fog, d, grow ? "_grow" : "", name))
                let dd = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
                CGImageDestinationAddImage(dd, ctx.makeImage()!, nil); CGImageDestinationFinalize(dd)
                print(url.lastPathComponent)
            }
        }
    }
    static func walkPNG(_ dir: String) {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev) else { print("✗ 描く準備ができない"); return }
        let d = UserDefaults(suiteName: "io.github.nonisgh.s3walk")?.dictionary(forKey: Store.key) ?? [:]   // 保存がない時は、ふつうの設定で
        var us = Settings(); us.load((d["set"] as? [String: Any]) ?? [:])
        if ProcessInfo.processInfo.environment["S3_R4"] != nil { us.rainbow4 = true; us.shAxis = false; us.shell = true }   // 4 方向レインボーで見る
        if let rm = ProcessInfo.processInfo.environment["S3_ROOM"] { us.room = true; us.roomLines = rm != "tube"; if rm == "only" { us.shell = false } }   // 120 胞体の部屋の辺で見る（tube：前の管・only：球層なし）
        if ProcessInfo.processInfo.environment["S3_WORLD"] != nil { us.world = true; us.worldHit = true }   // 地面と物体の世界で見る
        r.set = us
        func v4(_ k: String) -> V4? { (d[k] as? [Double]).flatMap { $0.count == 4 ? V4($0[0], $0[1], $0[2], $0[3]) : nil } }
        if let p = v4("p"), let rr = v4("r"), let u = v4("u"), let f = v4("f") { r.cam.w = Walker(p: p, r: rr, u: u, f: f); orthoFrame(&r.cam.w) }
        r.cam.az = d["az"] as? Double ?? 30; r.cam.el = d["el"] as? Double ?? 0
        let w = 800, h = 500, step = 0.35
        for k in 0..<9 {
            let px = r.renderOffscreen(width: w, height: h)
            var b = [UInt8](repeating: 255, count: w * h * 4)
            for i in 0..<(w * h) { for c in 0..<3 { b[i * 4 + c] = UInt8(max(0, min(255, px[i * 4 + c] * 255 + 0.5))) } }
            let ctx = CGContext(data: &b, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            let url = URL(fileURLWithPath: dir).appendingPathComponent("walk\(k).png")
            let dd = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(dd, ctx.makeImage()!, nil); CGImageDestinationFinalize(dd)
            let p = r.cam.w.p
            print(String(format: "%@　歩いた %.2f　アナ極から %.2f　p = (%.2f, %.2f, %.2f, %.2f)", url.path, Double(k) * step, acos(max(-1, min(1, p.w))), p.x, p.y, p.z, p.w))
            r.cam.walk([0, 0, 1], step)
            for _ in 0..<(us.world ? 90 : 1) { r.worldCollide() }      // 地面と物体の世界：地面の下へ行かない・穴を落ちきる（1 回 1/60 秒）
        }
    }

    /// 確かめ：疾走の音を、ガラララ（荒さ）の入り切り・空間オーディオの入り切りで音のファイルにする（低音・荒さは保存の設定）
    static func rattleWav(_ dir: String) {
        let v = UserDefaults(suiteName: "io.github.nonisgh.s3walk")?.dictionary(forKey: "s3walk.hyperlab.v1") ?? [:]
        let bass = v["soundBass"] as? Double ?? 1, rough = v["soundRough"] as? Double ?? 1
        let s = HyperSound()
        for (name, r) in [("on", rough), ("off", 0.0)] {
            s.tune(height: 0, place: 0, bass: bass, rough: r)
            _ = s.renderTest(seconds: 6, speed: 1, zoom: 1, wav: dir + "/stereo_\(name).caf")
            _ = s.renderTest(seconds: 6, speed: 1, zoom: 1, wav: dir + "/spatial_\(name).caf", at: SIMD3(0, 0, -1.5))
        }
        s.tune(height: 0, place: 0, bass: bass, rough: rough, rush: 1.25)
        _ = s.renderTest(seconds: 6, speed: 1, zoom: 1, wav: dir + "/stereo_rush.caf")
        s.tune(height: 0, place: 0, bass: bass, rough: rough)
        _ = s.renderTest(seconds: 6, speed: 1, zoom: 1, turn: 0.8, wav: dir + "/stereo_curve.caf")
        s.tune(height: 0, place: 0, bass: bass, rough: rough, phones: true)
        _ = s.renderTest(seconds: 6, speed: 1, zoom: 1, wav: dir + "/stereo_ph.caf")
        _ = s.renderTest(seconds: 6, speed: 1, zoom: 1, wav: dir + "/spatial_ph.caf", at: SIMD3(0, 0, -1.5))
        s.tune(height: 0, place: 0, bass: bass, rough: 0, phones: true)
        _ = s.renderTest(seconds: 6, speed: 1, zoom: 1, wav: dir + "/stereo_phoff.caf")
        print("低音 \(bass)・荒さ \(rough)")
    }
    /// W 消失地図の切り方：5 通りとも絵が変わる。dir があれば絵を残す
    static func wmapChecks(_ dir: String?) {
        // fx 0 おまかせ：手前をいつも切って中を見せ、later 秒待つと、ほかの地図と同じ見せ場のくさびが 90° 開く
        func shot(_ fx: Int, later: Double = 0) -> [UInt8] {
            let st = HyperLabState(); st.walk = true; st.cursor = 0; st.ovView = 3; st.ovFx = fx; st.ovShow = true; st.diveT = 1; st.diveOn = true; st.diveManual = true
            guard let r = HyperLabRenderer(side: .right, state: st, view: nil) else { return [] }
            r.overview = true; r.ovMotion = true
            let a = 0.9, p = SIMD4(sin(a), 0, 0, cos(a)), f = SIMD4(cos(a), 0, 0, -sin(a))
            r.walkOverride = { .init(trail: [], pos: p, head: f, space: false, fwd: f, vR: SIMD4(0, 1, 0, 0), vU: SIMD4(0, 0, 1, 0), vL: f, fov: 70) }
            r.domOverride = 1; st.bump()
            var img: CGImage? = nil
            for k in 0..<45 { r.clockOverride = 1000 + later + Double(k) * 0.1; if k == 0 && later > 0 { r.clockOverride = 1000; _ = r.image(420, 420); r.clockOverride = 1000 + later }; img = r.image(420, 420) }
            guard let img else { return [] }
            if let dir, let dd = CGImageDestinationCreateWithURL(URL(fileURLWithPath: dir).appendingPathComponent("wmap\(fx)_\(Int(later)).png") as CFURL, UTType.png.identifier as CFString, 1, nil) { CGImageDestinationAddImage(dd, img, nil); CGImageDestinationFinalize(dd) }
            var b = [UInt8](repeating: 0, count: 420 * 420 * 4)
            let ctx = CGContext(data: &b, width: 420, height: 420, bitsPerComponent: 8, bytesPerRow: 420 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            ctx?.draw(img, in: CGRect(x: 0, y: 0, width: 420, height: 420)); return b
        }
        func diff(_ a: [UInt8], _ b: [UInt8]) -> Double { a.count == b.count && !a.isEmpty ? zip(a, b).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(a.count) : 0 }
        let half = shot(1), ds = [2, 3, 4, 5].map { diff(half, shot($0)) }
        check(ds.allSatisfy { $0 > 0.3 }, "W 消失地図の手で選ぶ切り方は 5 通りとも絵が変わる（半分とのちがい \(ds.map { String(format: "%.1f", $0) }.joined(separator: "・"))）")
        let auto0 = shot(0), auto1 = shot(0, later: 46), spin = shot(0, later: 12), cut = diff(auto0, half), open = diff(auto0, auto1), turn = diff(auto0, spin)
        check(cut < 0.3 && open > 0.3, "W 消失地図のおまかせは、はじめから手前を切って中を見せ、上り下りの見せ場でくさびが開く（半分と \(String(format: "%.1f", cut))・開く \(String(format: "%.1f", open))）")
        check(turn > 0.3, "W 消失地図のおまかせは、定まって 6 秒たつとゆっくり回る（ちがい \(String(format: "%.1f", turn))）")
    }
    /// 光の回り込み：アナ極の近くでだけ出る。切っていれば何も変わらない。dir があれば絵を残す
    static func lightChecks(_ dir: String?) {
        func shot(_ name: String, _ on: Bool, _ a: Double) -> [UInt8] {
            let st = HyperLabState(); st.walk = true; st.cursor = 0; st.lightWrap = on; st.pitch = 0.5; st.roll = -0.4; st.viewYaw = 0.4; st.viewPitch = 0.3
            guard let r = HyperLabRenderer(side: .right, state: st, view: nil) else { return [] }
            let p = SIMD4(sin(a), 0, 0, cos(a)), f = SIMD4(cos(a), 0, 0, -sin(a))
            r.walkOverride = { .init(trail: [], pos: p, head: f, space: false, fwd: f, vR: SIMD4(0, 1, 0, 0), vU: SIMD4(0, 0, 1, 0), vL: f, fov: 70) }
            r.clockOverride = 100; r.domOverride = 1; st.bump()
            guard let img = r.image(800, 600) else { return [] }
            if let dir, let dd = CGImageDestinationCreateWithURL(URL(fileURLWithPath: dir).appendingPathComponent(name + ".png") as CFURL, UTType.png.identifier as CFString, 1, nil) { CGImageDestinationAddImage(dd, img, nil); CGImageDestinationFinalize(dd) }
            var b = [UInt8](repeating: 0, count: 800 * 600 * 4)
            let ctx = CGContext(data: &b, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 800 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            ctx?.draw(img, in: CGRect(x: 0, y: 0, width: 800, height: 600)); return b
        }
        func diff(_ a: [UInt8], _ b: [UInt8]) -> Double { a.count == b.count && !a.isEmpty ? zip(a, b).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(a.count) : 999 }
        let nearOn = shot("light_on", true, 0.3), nearOff = shot("light_off", false, 0.3), farOn = shot("light_far_on", true, 1.57), farOff = shot("light_far_off", false, 1.57)
        let dn = diff(nearOn, nearOff), df = diff(farOn, farOff)
        check(dn > 1 && df < 0.01, "光の回り込みは、極の近くでだけ出る（極の近く \(String(format: "%.2f", dn))・赤道 \(String(format: "%.3f", df))）")
    }
    /// 左下のダイブ画面：本体がダイブしていない間も、本体のダイブと同じ絵を描く。dir があれば絵を残す
    static func wipeChecks(_ dir: String?) {
        func shot(_ name: String, dive: Bool, wipe: Bool, first: Bool = false) -> [UInt8] {
            let st = HyperLabState(); st.cursor = 1; st.diveThird = !(first && dive); st.diveBlend = false; st.autoCam = false; st.lowView = wipe ? 1 : 0; st.diveManual = true
            guard let r = HyperLabRenderer(side: .right, state: st, view: nil) else { return [] }
            var c = Camera(); c.az = 50; var tr: [SIMD4<Double>] = []
            for _ in 0..<120 { let L = c.lookFrame().L; c.w.p = nrm(c.w.p + L * 0.01); orthoFrame(&c.w); tr.append(c.w.p) }
            let F = c.viewFrame()
            r.walkOverride = { .init(trail: tr, pos: c.w.p, head: c.lookFrame().L, space: false, fwd: c.w.f, vR: F.R, vU: F.U, vL: F.L, fov: 70) }
            st.diveT = dive ? 1 : 0; st.tickDive(0); r.diveWipe = wipe; r.wipeFirst = first && wipe; st.bump()
            guard let img = r.image(480, 300) else { return [] }
            if let dir, let dd = CGImageDestinationCreateWithURL(URL(fileURLWithPath: dir).appendingPathComponent(name + ".png") as CFURL, UTType.png.identifier as CFString, 1, nil) { CGImageDestinationAddImage(dd, img, nil); CGImageDestinationFinalize(dd) }
            var b = [UInt8](repeating: 0, count: 480 * 300 * 4)
            let ctx = CGContext(data: &b, width: 480, height: 300, bitsPerComponent: 8, bytesPerRow: 480 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            ctx?.draw(img, in: CGRect(x: 0, y: 0, width: 480, height: 300)); return b
        }
        let main = shot("wipe_main", dive: true, wipe: false), wipe = shot("wipe_wipe", dive: false, wipe: true), plain = shot("wipe_plain", dive: false, wipe: false)
        func diff(_ a: [UInt8], _ b: [UInt8]) -> Double { a.count == b.count && !a.isEmpty ? zip(a, b).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(a.count) : 999 }
        let same = diff(main, wipe), other = diff(plain, wipe)
        let main1 = shot("wipe_main1", dive: true, wipe: false, first: true), wipe1 = shot("wipe_first", dive: false, wipe: true, first: true)
        check(diff(main1, wipe1) < 2 && diff(wipe, wipe1) > 3, "一人称のダイブ画面の窓は、三人称の設定によらず本体の一人称と同じ絵になる（ちがい \(String(format: "%.2f", diff(main1, wipe1)))）")
        check(same < 2 && other > same * 3, "左下のダイブ画面は、本体のダイブと同じ絵になる（ちがい \(String(format: "%.2f", same))。ダイブしていない絵とのちがい \(String(format: "%.2f", other))）")
        var nowOK = true
        for v in [1, 2] {
            let st = HyperLabState(); st.lowView = v
            func on() -> Bool { v == 1 ? st.lowDiveNow : st.lowBothNow }
            let idleOK = on() && st.diveLive == 1
            st.diveOn = true
            let diveOK = !on() && st.diveLive == 0
            st.diveOn = false; st.walkView = false
            if !(idleOK && diveOK && !on()) { nowOK = false }
        }
        check(nowOK, "ダイブ画面（1 枚・両方）は、ダイブしていない時だけ出す（ダイブ中は地図かさんぽの景色）")
        // 受け持ち（歩く計算・音）はいつも 1 つの画面だけ。両方の時は 3D の球が消えるので、ダイブ画面が代わる
        var ownOK = true
        let st = HyperLabState(); st.lowView = 2
        if let main = HyperLabRenderer(side: .right, state: st, view: nil), let wipe = HyperLabRenderer(side: .right, state: st, view: nil), let low = HyperLabRenderer(side: .right, state: st, view: nil) {
            wipe.diveWipe = true; wipe.wipeMain = true; low.diveWipe = true
            st.show3D = true; if main.ownerForTest || !wipe.ownerForTest || low.ownerForTest { ownOK = false }
            st.show3D = false; if !main.ownerForTest || wipe.ownerForTest || low.ownerForTest { ownOK = false }
        } else { ownOK = false }
        check(ownOK, "両方の時も、歩く計算と音を受け持つ画面は 1 つだけ")
    }
    /// 確かめ：保存の設定で「アナ極→カタ極→地極」の道を歩き、z が大きく w が負の所（天極を過ぎた所）で絵を残す。立体の殻の入と切で比べる
    static func routePNG(_ dir: String) {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev), let d = UserDefaults(suiteName: "io.github.nonisgh.s3walk")?.dictionary(forKey: Store.key) else { return }
        var us = Settings(); us.load((d["set"] as? [String: Any]) ?? [:])
        func idx(_ n: String) -> Int { RouteStore.poles.firstIndex { $0.0 == n } ?? 0 }
        let rt = CustomRoute(name: "確かめ", pts: ["アナ極", "カタ極", "地極"].map { n in RoutePoint(p: RouteStore.poles[idx(n)].1, name: n) })
        r.set = us; r.resetNorth(); r.journey = Journey(); r.startCustom(rt)
        var sizeW = 800, sizeH = 500
        func save(_ name: String) {
            let w = sizeW, h = sizeH, px = r.renderOffscreen(width: w, height: h)
            var b = [UInt8](repeating: 255, count: w * h * 4), sum = 0.0
            for i in 0..<(w * h) { for c in 0..<3 { b[i * 4 + c] = UInt8(max(0, min(255, px[i * 4 + c] * 255 + 0.5))); sum += Double(b[i * 4 + c]) } }
            let ctx = CGContext(data: &b, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            let url = URL(fileURLWithPath: dir).appendingPathComponent(name + ".png")
            let dd = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(dd, ctx.makeImage()!, nil); CGImageDestinationFinalize(dd)
            print(name, String(format: "明るさ %.1f", sum / Double(w * h * 3)))
        }
        func fr(_ v: V4) -> String { String(format: "(%.3f, %.3f, %.3f, %.3f)", v.x, v.y, v.z, v.w) }
        var n = 0, shots = 0
        for i in 0..<200000 where r.pathMode == .custom {
            r.crStep(0.004)
            let w = r.cam.w
            if i % 2500 == 0 { print(i, "p", fr(w.p), "f", fr(w.f), "u", fr(w.u)) }
            if shots == 0 && w.p.z > 0.98 && w.p.w < -0.15 {
                print("着いた", i, "p", fr(w.p), "f", fr(w.f), "r", fr(w.r), "u", fr(w.u))
                let on = r.set.shellSolid
                save("route_as"); r.set.shellSolid = !on; save("route_flip"); r.set.shellSolid = on
                r.set.polePlanet = false; save("route_noplanet"); r.set.polePlanet = us.polePlanet
                r.set.shell = false; save("route_noshell"); r.set.shell = us.shell
                let nan = V4(repeating: .nan)
                r.cam.w.r = nan; r.cam.w.u = nan; save("route_nan_ru")
                r.cam.w.f = nan; save("route_nan_all")
                var x = r.cam.w; orthoFrame(&x); repairFrame(&x); r.cam.w = x
                print("直した枠", "f", fr(x.f), "r", fr(x.r), "u", fr(x.u)); save("route_repaired")
                // S3_SETS="k=v,k=v;k=v"：設定を変えて同じ場所で描く（sc は描く細かさ、big は実際の画面の大きさ）
                for (i, c) in (ProcessInfo.processInfo.environment["S3_SETS"] ?? "").split(separator: ";").enumerated() {
                    var dd: [String: Any] = [:], big = false; let sc0 = r.sceneScale
                    for kv in c.split(separator: ",") {
                        let t = kv.split(separator: "=").map(String.init); guard t.count == 2 else { continue }
                        if t[0] == "sc" { r.sceneScale = Double(t[1]) ?? 1 } else if t[0] == "big" { big = true }
                        else if t[1] == "true" || t[1] == "false" { dd[t[0]] = t[1] == "true" } else { dd[t[0]] = Double(t[1]) ?? 0 }
                    }
                    var s = us; s.load(dd); r.set = s
                    if big { sizeW = 1802; sizeH = 1874 } else { sizeW = 800; sizeH = 500 }
                    save("combo\(i)_" + c.replacingOccurrences(of: "=", with: "").replacingOccurrences(of: ",", with: "_"))
                    r.sceneScale = sc0
                }
                shots = 1; n = i; break
            }
        }
        print("歩いた", n, "shellSolid", us.shellSolid, "polePlanet", us.polePlanet)
    }

    // ---- 計測：画面の外に描いて GPU の時間 ----
    static func bench(only4K: Bool = false) {
        guard let dev = MTLCreateSystemDefaultDevice(), let r = Renderer(device: dev) else { return }
        print("GPU：\(dev.name)　1 コマの GPU の時間（ミリ秒）")
        let sizes = only4K ? [(3840, 2160), (4096, 2304)] : [(1280, 800), (1920, 1080), (2560, 1600), (3456, 2234), (4096, 2304)]
        let sizes2 = ProcessInfo.processInfo.environment["S3_BENCH_NAT"] != nil ? [(1728, 1117), (3456, 2234)] : ProcessInfo.processInfo.environment["S3_BENCH_AX"] != nil || ProcessInfo.processInfo.environment["S3_BENCH_USER"] != nil ? [(1728, 1117)] : sizes
        var cases: [(String, (inout Settings) -> Void)] = [
            ("球層（殻の見える距離 3、球層の海）", { _ in }),
            ("球層（殻の見える距離 1、ウェブ版の既定）", { $0.shellRange = 1 }),
            ("球層・立体", { $0.shellSolid = true }),
            ("球層なし（玉・赤道の膜・もや）", { $0.shell = false }),
        ]
        if only4K { cases.append(("経線・赤道の輪（管）", { $0.shell = false; $0.circ = true })); cases.append(("120 胞体の部屋の辺（管）", { $0.shell = false; $0.room = true; $0.roomLines = false })); cases.append(("120 胞体の部屋の辺（光る線）", { $0.shell = false; $0.room = true })); cases.insert(("球層 6 枚", { $0.shellN = 6 }), at: 1); cases.insert(("球層・網目なし", { $0.shellBare = true }), at: 1); cases.insert(("球層・軽い線あり", { $0.lite = true }), at: 1); cases.append(("軽い線だけ（ウェブ版の既定の見え方）", { $0.shell = false; $0.lite = true })); cases.append(("宇宙：球層＋星・天の川", { $0.space = true })); cases.append(("宇宙：星だけ", { $0.space = true; $0.shell = false })); cases.append(("宇宙＋星雲＋映画の光（星雲を見る）", { $0.space = true; $0.shell = false; $0.nebula = true; $0.cine = true; $0.glow = 0.4 })); cases.append(("宇宙＋球層＋星雲＋映画の光", { $0.space = true; $0.nebula = true; $0.cine = true; $0.glow = 0.4 })); cases.append(("深海＋映画の光", { $0.cine = true; $0.glow = 0.4 })) }
        if ProcessInfo.processInfo.environment["S3_BENCH_USER"] != nil,    // アプリに保存してある設定のままで、レインボーと軸色
           let d = UserDefaults(suiteName: "io.github.nonisgh.s3walk")?.dictionary(forKey: Store.key)?["set"] as? [String: Any] ?? UserDefaults(suiteName: "io.github.nonisgh.s3walk")?.dictionary(forKey: Store.key) {
            var us = Settings(); us.load(d); us.autoQ = false
            cases = [("あなたの設定・レインボー", { $0 = us; $0.shAxis = false; $0.rainbow4 = false }), ("あなたの設定・4 方向レインボー", { $0 = us; $0.shAxis = false; $0.rainbow4 = true }), ("4 方向・重ねる殻 12", { $0 = us; $0.shAxis = false; $0.rainbow4 = true; $0.shCap = 12 }), ("4 方向・目印の線なし", { $0 = us; $0.shAxis = false; $0.rainbow4 = true; $0.wireFloor = 0 }), ("4 方向・殻の見える距離 4", { $0 = us; $0.shAxis = false; $0.rainbow4 = true; $0.shellRange = 4 }), ("あなたの設定・軸色", { $0 = us; $0.shAxis = true }), ("あなたの設定・軸色 w だけ", { $0 = us; $0.shAxis = true; $0.shAxX = false; $0.shAxY = false; $0.shAxZ = false }), ("あなたの設定・軸色 x と w", { $0 = us; $0.shAxis = true; $0.shAxY = false; $0.shAxZ = false }), ("あなたの設定・軸色・立体でない", { $0 = us; $0.shAxis = true; $0.shellSolid = false })]
        }
        if ProcessInfo.processInfo.environment["S3_BENCH_AX"] != nil {     // 軸色の球層だけ
            cases = [("ふつうに起動（レインボー）", { $0 = Settings() }), ("軸色（x・y・z・w）", { $0 = Settings(); $0.shAxis = true }),
                     ("軸色（x・y・z・w）・殻の見える距離 11", { $0 = Settings(); $0.shAxis = true; $0.shellRange = 11 }), ("宇宙・軸色（x・y・z・w）", { $0 = Settings(); $0.shAxis = true; $0.space = true; $0.nebula = false })]
        }
        if ProcessInfo.processInfo.environment["S3_BENCH_NAT"] != nil {    // ふつうに起動した時（アプリの既定の設定）と、前の見え方
            cases = [("前の見え方（映画の光・惑星なし）", { _ in }),
                     ("ふつうに起動（深海・球層・映画の光・惑星・光る線）", { $0 = Settings() }),
                     ("宇宙（星・天の川・星雲・球層）", { $0 = Settings(); $0.space = true }),
                     ("宇宙・球層なし（星・星雲）", { $0 = Settings(); $0.space = true; $0.shell = false }),
                     ("軸色の球層（ふつうに起動＋軸の色）", { $0 = Settings(); $0.shAxis = true })]
        }
        if ProcessInfo.processInfo.environment["S3_BENCH_CINE"] != nil {   // 映画の光・星雲だけ測る
            cases = [("球層（殻の見える距離 3、球層の海）", { _ in }), ("宇宙：星だけ", { $0.space = true; $0.shell = false }),
                     ("宇宙＋星雲（映画の光なし）", { $0.space = true; $0.shell = false; $0.nebula = true }),
                     ("宇宙＋星雲＋映画の光", { $0.space = true; $0.shell = false; $0.nebula = true; $0.cine = true }),
                     ("宇宙＋球層＋星雲＋映画の光", { $0.space = true; $0.nebula = true; $0.cine = true }),
                     ("深海＋映画の光（にじみなし）", { $0.cine = true })]
        }
        print("場面".padding(toLength: 22, withPad: "　", startingAt: 0) + sizes2.map { "\($0.0)×\($0.1)" }.joined(separator: "  "))
        for (name, f) in cases {
            var line = name.padding(toLength: 22, withPad: "　", startingAt: 0)
            for (w, h) in sizes2 {
                // 3 回測って、いちばん速い値（ほかの仕事や GPU の速さの切りかえでぶれるので）
                let ms = (0..<3).map { _ -> Double in r.set = .plain; f(&r.set); r.cam = Camera(); r.cam.walk([0, 0, 1], 0.4); if r.set.nebula { aimNeb(&r.cam, 0) }; return r.benchmark(width: w, height: h) }.min()!
                line += String(format: "%9.2f  ", ms)
            }
            print(line)
        }
    }
}
