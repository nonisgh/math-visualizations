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
}
#endif
