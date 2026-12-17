#if os(macOS)
import Foundation
import QuartzCore
import simd
/// 超球の窓の重さをはかる（--hlbench）：あなたの設定のまま（読むだけ。覚えない）、右の大きな絵と自分地図を描く時間
enum HLBench {
    static func run() {
        let st = HyperLabState(); st.noSave = true
        let W = Int(ProcessInfo.processInfo.environment["S3_HLB_W"] ?? "") ?? 2400, H = W * 1090 / 2048
        func time(_ name: String, overview: Bool, motion: Bool = false, dive: Bool = false, _ setup: (HyperLabState) -> Void) {
            setup(st)
            guard let r = HyperLabRenderer(side: .right, state: st, view: nil) else { print("✗ 描けない"); return }
            if overview || dive {
                let p = simd_normalize(SIMD4<Double>(0.05, 1, 0.04, 0.06))
                func clean(_ v: SIMD4<Double>, _ o: [SIMD4<Double>]) -> SIMD4<Double> { var t = v; for q in o { t -= q * simd_dot(t, q) }; return simd_normalize(t) }
                let f = clean(SIMD4(0, 0, 0, 1), [p]), rr = clean(SIMD4(1, 0, 0, 0), [p, f]), uu = clean(SIMD4(0, 0, 1, 0), [p, f, rr])
                r.walkOverride = { .init(trail: [], pos: p, fwd: f, vR: rr, vU: uu, vL: f) }
                st.diveT = 1; st.diveOn = true; st.diveManual = true
                if overview { r.overview = true; r.ovMotion = motion; r.domOverride = 1 }
            }
            let b = r.bench(W, H, frames: 40)
            print(String(format: "%@　%d×%d　GPU %.1f ms・CPU %.1f ms", name, W, H, b.gpu, b.cpu))
        }
        HyperLabRenderer.benchSkip = ProcessInfo.processInfo.environment["S3_SKIP"] ?? ""
        if let ss = Int(ProcessInfo.processInfo.environment["S3_HLB_SS"] ?? "") { HyperLabRenderer.leftSS = max(1, ss) }
        if ProcessInfo.processInfo.environment["S3_HLB_M1"] != nil { st.m1Mode = true }
        if ProcessInfo.processInfo.environment["S3_HLB_CUT"] != nil { st.cutOn = true; st.cutKind = 0; st.cutRef = 0; st.cutAngDeg = 0 }   // 断面カット（殻を半分ずつ 2 回）
        if ProcessInfo.processInfo.environment["S3_HLB_PROF"] != nil { prof(st, W, H); return }
        if ProcessInfo.processInfo.environment["S3_HLB_DIVE"] != nil {
            time("ダイブの画面", overview: false, dive: true) { _ in }
            time("ダイブの画面・球層 7 枚", overview: false, dive: true) { $0.layers = 7 }
            return
        }
        time("右の超球（あなたの設定）", overview: false) { _ in }
        time("自分地図", overview: true) { _ in }
        time("下の地図（Y-W）", overview: true, motion: true) { _ in }
        time("自分地図・えぐる", overview: true) { $0.naviCarve = true; $0.naviCarveR = 1 }
    }
    /// たぬおエンジン①：描く命令の場所ごとに「そこだけ描かない」で測って、GPU の時間がどれだけ減るか（重い順）。左・右・自分地図・ダイブ
    static func prof(_ st: HyperLabState, _ W: Int, _ H: Int) {
        let n = Int(ProcessInfo.processInfo.environment["S3_HLB_N"] ?? "") ?? 20
        let only = ProcessInfo.processInfo.environment["S3_HLB_PROF"] ?? ""
        func scene(_ name: String, _ side: HyperLabRenderer.Side, overview: Bool = false, motion: Bool = false, dive: Bool = false) {
            if !only.isEmpty && only != "1" && !name.contains(only) { return }
            st.diveT = 0; st.diveOn = false; st.diveManual = false
            guard let r = HyperLabRenderer(side: side, state: st, view: nil) else { print("✗ 描けない"); return }
            if overview || dive {
                let p = simd_normalize(SIMD4<Double>(0.05, 1, 0.04, 0.06))
                func clean(_ v: SIMD4<Double>, _ o: [SIMD4<Double>]) -> SIMD4<Double> { var t = v; for q in o { t -= q * simd_dot(t, q) }; return simd_normalize(t) }
                let f = clean(SIMD4(0, 0, 0, 1), [p]), rr = clean(SIMD4(1, 0, 0, 0), [p, f]), uu = clean(SIMD4(0, 0, 1, 0), [p, f, rr])
                r.walkOverride = { .init(trail: [], pos: p, fwd: f, vR: rr, vU: uu, vL: f) }
                st.diveT = 1; st.diveOn = true; st.diveManual = true
                if overview { r.overview = true; r.ovMotion = motion; r.domOverride = 1 }
            }
            let w = side == .left ? W * 2 / 5 : W, h = side == .left ? H * 2 / 5 : H
            _ = r.bench(w, h, frames: 5)
            HLProf.on = true; HLProf.skipKey = ""
            HLProf.lock.lock(); HLProf.seen = [:]; HLProf.lock.unlock()
            _ = r.bench(w, h, frames: 1)
            HLProf.lock.lock(); let sites = HLProf.seen.map { ($0.key, $0.value / 6) }; HLProf.lock.unlock()
            let base = r.bench(w, h, frames: n).gpu
            var rows: [(String, Int, Double)] = []
            for (k, v) in sites { HLProf.skipKey = k; rows.append((k, v, base - r.bench(w, h, frames: n).gpu)) }
            HLProf.skipKey = ""
            let base2 = r.bench(w, h, frames: n).gpu
            HLProf.on = false
            let tv = sites.reduce(0) { $0 + $1.1 }
            print(String(format: "■ %@　%d×%d　GPU %.2f ms（終わりにもう一度 %.2f）・描く命令 %d か所・頂点 %d", name, w, h, base, base2, sites.count, tv))
            if HyperLabRenderer.fuseWhy { print("    線を面の中で：", HyperLabRenderer.fuseLog.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: "、")); HyperLabRenderer.fuseLog = [:] }
            for (k, v, d) in rows.sorted(by: { $0.2 > $1.2 }).prefix(25) {
                print(String(format: "  %6.2f ms  %5.1f%%  頂点 %8d  %@", d, d / max(0.001, base) * 100, v, k))
            }
        }
        scene("左の超球", .left)
        scene("右の超球", .right)
        scene("自分地図", .right, overview: true)
        scene("下の地図", .right, overview: true, motion: true)
        scene("ダイブの画面", .right, dive: true)
    }
}
#endif
