// 超球の窓の描く係（左の 3D の球・右の超球・地図）
import SwiftUI
import MetalKit
import CoreVideo
#if os(macOS)
import MetalFX
#endif

/// 左右どちらかの画面を描く
final class HyperLabRenderer: NSObject, MTKViewDelegate {
    enum Side { case left, right }
    let side: Side, st: HyperLabState
    /// 全体像（ダイブ中に 3D の球の場所へ出す、ダイブしていない超球）：ダイブは見ない
    var overview = false
    var diveWipe = false                                              // ダイブ画面の窓：本体がダイブしていない間も、ダイブの絵を描く（音・記録はしない）
    var wipePos = SIMD4<Double>(repeating: 0)                         // ダイブ画面の窓の細かさの自動：前のコマの歩いている場所
    var wipeMoveT = 0.0                                               // 場所が最後に動いた時刻（0.5 秒止まったら細かく戻す）
    var mapOdd = false                                                // 地図の 1 コマおき：1 つおきの番
    var mapDrawT = 0.0                                                // 地図を最後に描いた時刻
    var mapSize = CGSize.zero                                         // その時の大きさ（大きさが変わったら毎コマ）
    /// 地図がおだやかか：見せ場（赤玉・紫玉の交差で大きくなる・透ける・くさびや切り口が開く）・手で回している間・ダイブや窓の切りかえの間は false
    var mapCalm: Bool {
        if st.splitP > 0 || st.ovDragging || st.naviDragging || st.paneBusy || st.diveT != (st.diveOn ? 1 : 0) { return false }
        let t = CACurrentMediaTime()
        if t - st.ovDragT < 1 || t - st.naviDragT < 1 { return false }
        if ovMotion { return ovWedgeT < 0 && ovCutK < 0.01 && ovBall < 0.02 }
        return naviBall < 0.02
    }
    var wipeFirst = false                                             // ダイブ画面の窓を、三人称の設定によらず一人称で描く
    var wipeMain = false                                              // 「両方」のダイブ画面：3D の球がなくなるので、代わりに受け持つ
    var ovMotion = false                                              // 全体像のうち、Y-W 地図（球層を横から見る）。ふつうの全体像は自分地図
    // 動画の書き出し（記録 → 書き出し）で、記録した時刻・拍・細かさで描き直すための差しかえ。nil ならふだんどおり
    var clockOverride: Double? = nil, domOverride: Double? = nil, renderKOverride: Double? = nil
    var nowT: Double { clockOverride ?? CACurrentMediaTime() }

    var rK: Double { renderKOverride ?? HyperLabState.renderK * Self.capK(overview) }
    /// 地図は小さい窓なので、中の大きさを大きな画面の 2 倍（画素は 4 倍）に（小さくしすぎると引きのばしても細かさが戻らない）
    static func capK(_ ov: Bool) -> Double { ov ? min(1, m1Cap * 2) : m1Cap }
    /// M1 モード：中で描く大きさを 2K（窓の横 2048 画素）までに。画面には拡大して出す（塗る量がいちばん重いので）。線の太さは rK で合わせる
    static var m1Cap = 1.0
    /// M1 モードの自動：1 コマの GPU（M1 のつもりの時は M1 の見積もり）が 28 ms をこえたら 1 段粗く、22 ms より軽ければ 1 段細かく（30 fps に 2 割の余裕。ファンのない M1 Air 向け）。
    ///   いちばん粗くて 2K（窓の横 2048 画素）、いちばん細かくて画面そのまま。始めは 2K から
    static var m1Auto = 0.0
    /// 今 30 ぴったりで出しているか（スイッチ、またはねらいに届かない時の自動）
    static var lockNow = false
    /// M1 モード：小さく描いた絵を MetalFX（Apple のゲーム向けの引きのばし）で画面の大きさへ。画面そのものはいつもの細かさ。S3_FX0：使わない（くらべる用）
    static var fxOff = ProcessInfo.processInfo.environment["S3_FX0"] != nil
    /// 右の窓のマルチサンプルの数（2026-12-17 に 4 → 2。4K で 2〜3 割軽く、変わるのはふちのギザギザ消しだけ。S3_MSAA=4 で前の 4 倍）
    static var msN = Int(ProcessInfo.processInfo.environment["S3_MSAA"] ?? "") ?? 2
    static var fxNow: Bool { m1ModeNow && !fxOff && m1Cap < 0.999 }
    var fxMS: MTLTexture?, fxDep: MTLTexture?, fxIn: MTLTexture?, fxMir: MTLTexture?, fxOut: MTLTexture?, fxScaler: AnyObject?, fxKey = ""
    /// いま画面に出ている、右の超球の画面（記録はこの画面から取る）
    static weak var liveMain: HyperLabRenderer?
    static var liveRightW = 1390.0
    /// 誘導灯の光とドミノの拍（彗星の音のうなり 6 つで 1 回。音が鳴っていない時は 4 秒ごと）
    static func domClock(_ now: Double) -> Double {
        let b = HyperSound.shared.beatClock()
        return now - b.stamp < 0.4 && b.rate > 0.05 ? (b.cyc + b.rate * (now - b.stamp)) / 6 : now / 4.0
    }
    /// 4D の地上（右）：ダイブ中も地上の目のまま描く（ダイブのカメラ・景色の重ね・鏡は使わない）。切った時は、ダイブしていなければ全体の眺めへなめらかに戻す
    var groundHold: Bool { side == .right && !overview && (st.groundOn || (groundK > 0 && st.diveT == 0)) }
    var dvT: Double { overview || groundHold ? 0 : diveWipe ? 1 : st.diveT }
    var dvFade: Double { overview || diveWipe || groundHold ? 0 : st.diveFade }
    var dvThird: Double { overview || wipeFirst || groundHold ? 0 : st.thirdK }
    /// 今いる所の印（全体像は別に選べる。−1 ならふつうと同じ）
    var cur: Int { overview && st.ovCursor >= 0 ? st.ovCursor : st.cursor }
    /// ヘビーモードで描くか（小さい地図は普通のまま）
    static var rigidKappa: Float = 40                                 // なめらかの剛体の濃さ（弦の長さ × 進んだ長さ にかける。大きいほど 浅い所で止まる）
    static var fogOff = false                                         // 確かめ用：なめらかの もやの玉を使わず、殻で描く（前の見え方と比べる）
    static var leftSS = 2                                             // 左の超球を何倍の大きさに描いて縮めるか（測るだけ S3_HLB_SS で変える）
    static var benchSkip = ""                                         // 測るだけ（--hyperbench の S3_SKIP）：faces・wires を描かずに重さを比べる
    var heavyHere: Bool { st.heavy && !overview && !diveWipe && side == .right }
    let device: MTLDevice, queue: MTLCommandQueue
    var opaquePipe: MTLRenderPipelineState!, alphaPipe: MTLRenderPipelineState!
    var facePipe: MTLRenderPipelineState!, faceSeePipe: MTLRenderPipelineState!, sliceSeePipe: MTLRenderPipelineState!, slicePipe: MTLRenderPipelineState!, sliceMesh: MTLBuffer?, sliceMeshCount = 0   // 4D の切り口の球（単位球の網）
    var depthWrite: MTLDepthStencilState!, depthRead: MTLDepthStencilState!, depthAlways: MTLDepthStencilState!
    var tris: [HLVert] = [], glass: [HLVert] = [], lines: [HLVert] = []
    var triBuf: MTLBuffer?, glassBuf: MTLBuffer?, lineBuf: MTLBuffer?
    var rColW: MTLBuffer?                                              // 網目だけ別の色（正 120 胞体：面と線で組の数がちがう）。ふだんは nil で、面と同じ色
    var rotGlow: [HLVert] = [], rotGlowBuf: MTLBuffer?                    // その太いにじみ（光る線の 2 重）
    var rotLines: [HLVert] = [], rotLineBuf: MTLBuffer?                  // 左の球と一緒に回る線（正十二面体・円錐の線。光るにじみつき）
    /// 右：層ごとの範囲（殻の面・その層の線）。ウェブ版（three.js）と同じく、層の順に「面 → 線」と描く
    var ranges: [(g: Range<Int>, l: Range<Int>, c: SIMD4<Double>, e: SIMD4<Double>)] = []   // c：殻の中心、e：殻の上の 1 点（どちらも S³ の半径を 1 とした 4D の点）
    /// 右：元の 4D の点・層の色・つなぎ方（三角形と線の番号）。層数・半球が変わった時だけ作る
    var rBase: MTLBuffer?, rCol: MTLBuffer?, rIdx: MTLBuffer?, rMesh = 48, rSub = 4, rBaseW: MTLBuffer?, rIdxW: MTLBuffer?, rMeshW = 48, rLineK = 1
    var rPipe: MTLRenderPipelineState!, dsPipe: MTLRenderPipelineState!, mirPipe: MTLRenderPipelineState!, mirTex: MTLTexture?
    var polyArmSeen = 0
    weak var paneView: MTKView?                                       // 画面（ナイフの点の座標を、画面の大きさで写す）
    var tun = TunnelCam(), tunAddPipe: MTLRenderPipelineState!            // トンネルのカメラ・足し合わせの描き方
    var knifeSizeOverride: CGSize? = nil                              // 確かめの絵：画面の代わりの大きさ（画素）
    var knifeMVP = matrix_identity_float4x4, knifeWasDown = false, knifeStartLon: Double? = nil, knifePrevLon = 0.0, knifeSpan = 0.0   // ナイフ：今のコマの写し方・押していたか・押した経度・前の経度・切った幅（回り込みも足す）
    var wirePipe: MTLRenderPipelineState!, wirePipeAdd: MTLRenderPipelineState!, segPipe: MTLRenderPipelineState!
    var wirePipeC: MTLRenderPipelineState!
    var wirePipeAddC: MTLRenderPipelineState!
    var hcachePipe: MTLComputePipelineState?
    var flowPipe: MTLComputePipelineState?, flowStarPipe: MTLComputePipelineState?   // 風景花火
    static var panoLineOld = false, panoLineK = 1.0, flowNearW: Float = 0.12                  // 検査で見くらべる：写真の線の太さを前のままに・体のそばをすかす広さ（ラジアン）
    var flowPool: [Int: MTLBuffer] = [:], flowDone: [Int: MTLBuffer] = [:], flowT: Double? = nil
    /// 網目の点の答えを入れる入れ物（1 回の描く中で uniform がちがう時は別の入れ物。3 つまで、それより多い時は前の描き方）。
    ///   前は描くたびに 3 組を順に使い、殻ごとに全部の点を計算していて、オートカメラでメモリが 4.7 GB になり、かえって重くなった
    var wcPool: [MTLBuffer] = []
    var wcUsed: [(key: [UInt8], buf: MTLBuffer, done: [Range<Int>])] = []
    var wcVR: [String: Range<Int>] = [:]                              // 殻（線の番号の範囲）ごとの点の番号の範囲（網目を作り直すと作り直す）
    var wcVRBuf: ObjectIdentifier?
    var preCB: MTLCommandBuffer?
    var preCE: MTLComputeCommandEncoder?
    var encCB: MTLCommandBuffer?
    var preMs = 0.0
    static var wireExp = Float(ProcessInfo.processInfo.environment["S3_WEXP"] ?? "") ?? 0   // 測るだけ：網目の線の実験（hrwvC の k.w）
    static var wireStrip = ProcessInfo.processInfo.environment["S3_WSTRIP0"] == nil   // 網目の線を 4 つの点の帯で描く（測るだけ S3_WSTRIP0 で前の 6 つの点に）
    static var wireHalfOff = ProcessInfo.processInfo.environment["S3_WHALF0"] != nil   // 半分だけ描く時に、捨てる側の線を先に捨てるのをやめる（くらべる用）
    static var wireSmall = ProcessInfo.processInfo.environment["S3_WSMALL0"] == nil   // 線の荷物を小さく（測るだけ S3_WSMALL0 で前の大きさに）
    static var wireCacheOff = ProcessInfo.processInfo.environment["S3_WCOFF"] != nil   // 確かめ用：前の描き方（点ごとの計算を線ごとに）
    var ringPipe: MTLRenderPipelineState!, ringMesh: MTLBuffer?, ringMeshCount = 0, rings: [HLRing] = []
    var leftRings: [(rho: Double, h: Double, col: SIMD3<Float>)] = []
    var neonCacheC: [[Double]: [(p: [SIMD4<Double>], col: SIMD3<Float>, closed: Bool)]] = [:]   // 詰めた中の殻のビーズ用（刃の位置ごと）
    var warpMeshC: (key: [Double], buf: MTLBuffer)? = nil             // ゆがんだ切り口だけの球の網（法線をゆがみに合わせたもの）
    var faceThNow = 1.0   // ばっさりの切り口の面（レンズ）の厚み ÷ 大きさ（外の面で決めて、詰めた中の殻の面も同じに）
    var faceMorphNow: (sm: Double, tq: simd_quatd, ff: Double, off: SIMD3<Double>)? = nil   // ばっさりの面を引きはがす動き（外の面で決めて、詰めた中の殻の面も同じに）
    var craterCacheMany: [[Double]: [(P: [SIMD3<Double>], Q: [SIMD4<Double>], col: SIMD3<Float>, closed: Bool)]] = [:]   // えぐりまくる：残した穴ごとの切り口の輪
    var craterCache: (key: [Double], curves: [(P: [SIMD3<Double>], Q: [SIMD4<Double>], col: SIMD3<Float>, closed: Bool)])?   // クレーターの切り口の輪（殻ごと。絵の 3D と物体の 4D）
    var neonCache: (key: [Double], curves: [(p: [SIMD4<Double>], col: SIMD3<Float>, closed: Bool)])?   // ネオンの線（物体の 4D の点）。切り方と面が変わらなければ使い回す
    var rPipeF: MTLRenderPipelineState!                                 // M1 モード：網目の線を殻の面の中で描く
    var fusedNow = false                                               // 今の殻は線を面の中で描いた（線の帯は描かない）
    static var fuseOff = ProcessInfo.processInfo.environment["S3_FUSE0"] != nil
    static let fuseWhy = ProcessInfo.processInfo.environment["S3_FUSE_WHY"] != nil || HLProf.inApp
    static func fuseNote(_ k: String) { HLProf.lock.lock(); fuseLog[(HLProf.inApp ? HLProf.pane + "｜" : "") + k, default: 0] += 1; HLProf.lock.unlock() }
    static var fuseLog = [String: Int]()
    var rPipeAdd: MTLRenderPipelineState!, starPipe: MTLRenderPipelineState!, bgPipe: MTLRenderPipelineState!, bgMakePipe: MTLRenderPipelineState!, gskyPipe: MTLRenderPipelineState!
    var bgTex: MTLTexture?                                    // 宇宙の背景の絵（大きさが変わった時だけ作る。毎コマ星雲を計算すると重い）
    var bgTex2: MTLTexture?
    /// 天の川：S³ の大きな球面（法線 milkyN に垂直な S²）のまわりに、細かい星と、ぼんやりした光の雲。寄ると見える
    static let milkyN = simd_normalize(SIMD4<Float>(0.35, 0.55, -0.25, 0.72))
    lazy var milkyBufs: (dust: MTLBuffer?, haze: MTLBuffer?, nd: Int, nh: Int) = {
        var seed: UInt64 = 0x2545F4914F6CDD1D
        func rnd() -> Float { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return Float(seed % 1_000_000) / 1_000_000 }
        func gauss() -> Float { let u = max(1e-6, rnd()), v = rnd(); return (-2 * log(u)).squareRoot() * cos(2 * .pi * v) }
        let n = Self.milkyN
        func make(_ count: Int, _ thick: Float, _ bright: ClosedRange<Float>) -> [StarGPU] {
            var out: [StarGPU] = []; out.reserveCapacity(count)
            while out.count < count {
                var p = SIMD4<Float>(gauss(), gauss(), gauss(), gauss()); p = simd_normalize(p)
                let d = simd_dot(p, n); p -= n * d; p = simd_normalize(p)                 // 帯の上へ
                p = simd_normalize(p + n * gauss() * thick)                               // 帯の厚み
                // 濃いところと薄いところ（ちぎれた雲のように）
                let cl = 0.5 + 0.5 * sin(p.x * 7.1 + p.y * 3.3) * sin(p.z * 5.7 - p.w * 4.1 + 1.3)
                if rnd() > 0.25 + 0.75 * cl { continue }
                let warm = rnd()
                let c = simd_mix(SIMD3<Float>(0.72, 0.82, 1.0), SIMD3<Float>(1.0, 0.88, 0.72), SIMD3(repeating: warm))
                out.append(StarGPU(p: p, c: SIMD4(c, bright.lowerBound + (bright.upperBound - bright.lowerBound) * rnd() * rnd())))
            }
            return out
        }
        let dust = make(30000, 0.06, 0.15...1.4)
        // 天の川の淡い光：さんぽの景色と同じ、大きな円（y・z の円。北極・南極・天極・地極を通る）のまわり（Renderer.makeStars の天の川の星と同じ広がり 0.11）
        var haze: [StarGPU] = []
        while haze.count < 6000 {
            let s = Double(rnd()) * 2 * .pi, g1 = Double(gauss()) * 0.13, g2 = Double(gauss()) * 0.13
            let p = simd_normalize(SIMD4<Float>(Float(g1), Float(cos(s)), Float(sin(s)), Float(g2)))
            let cl = 0.55 + 0.45 * sin(Float(s) * 5 + 1.3) * sin(Float(s) * 3.1 - 0.4)   // 濃いところと薄いところ
            if rnd() > cl { continue }
            let warm = rnd()
            haze.append(StarGPU(p: p, c: SIMD4(simd_mix(SIMD3<Float>(0.62, 0.74, 1.0), SIMD3<Float>(0.95, 0.88, 1.0), SIMD3(repeating: warm)), 0.08 + 0.2 * rnd())))
        }
        func buf(_ a: [StarGPU]) -> MTLBuffer? { a.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) } }
        return (buf(dust), buf(haze), dust.count, haze.count)
    }()
    /// 寄った時の天の川の淡い光（右の画面・ダイブで寄るほど。さんぽの景色と同じ y・z の円のまわり）。dust の帯は使っていない（さんぽと位置が合わない）
    ///   haze：ぼんやりした光の雲だけを、いちばん奥の背景として（網目より先に・奥行きを見ずに。網目の影が雲に浮き出ないように）。ほかは細かい星
    func drawMilkyWay(_ e: MTLRenderCommandEncoder, _ u: HLUni, _ h: HLRight, _ z: Float, haze: Bool) {
        guard z > 0.02 else { return }
        let mb = milkyBufs
        var uu = u, hh = h; uu.cut = .zero
        var tz = SIMD4<Float>(Float(nowT.truncatingRemainder(dividingBy: 1000)), 0.3 * z, z, 0)   // またたきは控えめ。z：遠近
        e.setRenderPipelineState(starPipe); e.setDepthStencilState(haze ? depthAlways : depthRead)
        e.setVertexBytes(&uu, length: MemoryLayout<HLUni>.stride, index: 1); e.setVertexBytes(&hh, length: MemoryLayout<HLRight>.stride, index: 2)
        e.setVertexBytes(&tz, length: 16, index: 4); e.setFragmentBytes(&tz, length: 16, index: 4)
        if haze, let b = mb.haze {                                        // 天の川の淡い光（大きく・とても淡く。遠くの光なので遠近で消さない）
            var k = SIMD4<Float>(0.75, 0, 1, 0.19 * z)   // 帯に集まっているので少し強めに（強すぎるとまぶしい・画面が白い雲で覆われる）
            var tz2 = tz; tz2.y = 0; tz2.z = 0; tz2.w = 0; e.setVertexBytes(&tz2, length: 16, index: 4); e.setFragmentBytes(&tz2, length: 16, index: 4)
            e.setVertexBuffer(b, offset: 0, index: 0); e.setVertexBytes(&k, length: 16, index: 3)
            e.hlDraw(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: mb.nh)
            e.setVertexBytes(&tz, length: 16, index: 4); e.setFragmentBytes(&tz, length: 16, index: 4)
        }
        if !haze, let b = mb.dust {                                       // 細かい星（またたく）
            var k = SIMD4<Float>(0.026, 0, 1, 1.0 * z)   // 星くず：景色と同じように星があると分かるくらい、ごく淡く小さく
            e.setVertexBuffer(b, offset: 0, index: 0); e.setVertexBytes(&k, length: 16, index: 3)
            e.hlDraw(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: mb.nd)
        }
    }
    lazy var starBuf: MTLBuffer? = { let s = Renderer.starList; return device.makeBuffer(bytes: s, length: MemoryLayout<StarGPU>.stride * s.count) }()
    var rigidPipe: MTLRenderPipelineState!                              // なめらかの「剛体」（詰めた時。solidf）
    var fogPipe: MTLRenderPipelineState!                                // なめらかの「もやの玉」（1 枚の板の上で、画素ごとに視線の色を集める。fogf）
    var cometOverPipe: MTLRenderPipelineState!                          // 光の玉を、足し合わせでなく上にのせる（明るいもやの上でも白く飛ばず、色が出る）
    var cometPipe: MTLRenderPipelineState!
    var cardPipe: MTLRenderPipelineState!, cardPend: FireShot? = nil     // 花火の「光のはがき」
    var panoFullPipe: MTLRenderPipelineState!
    var panoPipe: MTLRenderPipelineState!, panoCam: HyperLabRenderer?, panoShot: FireShot?, panoK = 0   // 360° の光のはがき：撮る係・撮っている途中の写真・次の面
    var wideK = 0.0, fishT = -1.0, wideDegNow = 240.0, wideFish = SIMD4<Float>(0, 0, 0, 1)   // 超広角（魚眼）：入り具合・前のコマの時刻・今の画角・このコマの写し方
    /// 札をその場で描く間（超広角では、あとから画面に貼る札の写し方が合わない）
    var wideNow: Bool { side == .right && !overview && panoFace == nil && dvT > 0.8 && (st.wideOn || wideK > 1e-4) }
    var panoFace: Int? = nil                                          // 撮る係だけ：今撮っている面（0〜5）。カメラを打ち上げた所に置いて、その面の向き・視野 90° にする
    var lbPipe: MTLRenderPipelineState!, labelTex: [String: MTLTexture] = [:]
    var lbPipe1: MTLRenderPipelineState!                              // 札をあとから画面へ（なめらかさ 1 倍・奥行きなし）
    /// 極・目印の札を、仕上げ（M1 モードの引きのばし・ダイブの鏡）のあとに、画面の本当の細かさで描く。labelDefer の間、札はここへためる
    /// 走る間は画質を自動で（dynRes）：今下げているか・下げた時刻・前のコマの時刻・コマの間（ならした値）・遅い間の長さ・交差の印の時刻
    var dynOn = false, dynT0 = 0.0, dynLast = 0.0, dynDt = 1.0 / 60, dynSlow = 0.0, dynSplitT = -1e9
    /// 交差の間か・この交差で下げているか・この交差のいちばん遅い fps・ふだんの時に戻した時刻・ふだんの時に戻すまで待つ秒
    var dynInCross = false, dynCrossLow = false, dynCrossMin = 999.0, dynBackAt = -1e9, dynBackWait = 3.0
    /// 窓の並びごとに覚える：交差で下げる要るか・下げて余裕だった交差の数・何回余裕なら 100% を試すか（試して落ちたら 2 倍に）
    static var dynNeed: [Int: (need: Bool, ok: Int, tryAt: Int)] = [:]
    static var dynAny = false                                         // 表示用：どこかの大きな窓が今下げている
    static let dynL = 0.75                                            // 下げた時に描く大きさ（縦横。塗る画素は約 56%）
    /// 画面の外の網目を描かない（ダイブ）：殻ごとに 8×8 の区画に分けて、区画の見本の点（9 点、R 単位の 4D）と、面・線の並びを区画ごとの続き（始まり・数・区画）に分けたもの。
    ///   毎コマ、画面に入る区画の続きだけを元の順番のまま詰め直して描く（重なる順番・色・線は元と同じ。画面の外を描かないだけ）
    struct CullLayer { var pts: [SIMD4<Double>]; var face: [SIMD3<Int32>]; var wire: [SIMD3<Int32>] }
    var cullL: [Int: CullLayer] = [:]                                 // 殻の面の始まり（ranges の g.lowerBound）→ 区画
    var cullMap: [Int: (f: Int, fn: Int, w: Int, wn: Int)] = [:]      // このコマ：殻ごとの詰め直した面・線の場所と数
    var cullBufs: [(f: MTLBuffer, w: MTLBuffer)] = [], cullSlot = 0, cullNow = false
    /// 窓の並びが変わって大きな窓の真ん中が動いた時（地図を隠したフルサイズ ⇄ 右寄り）：見えていた位置から、新しい真ん中へすーっと動かす。
    ///   layShift：画面の上でずらす量（NDC。0 で真ん中）。ばね（ゆっくり動き出して、ゆっくり止まる）。窓の真ん中の位置は、窓を作り直しても続くように static
    static var layShift = 0.0, layV = 0.0, layMid: Double? = nil, layW = 1.0, layT = 0.0
    /// ヌルヌル作戦：大きな窓が最後に描いた時刻・地図を描かせているか・今描かせている最中か・合図の番号・地図を交互に休ませるか
    static var mainT = -9.0, mainLive = false, driving = false, driveTick = 0, mapStagger = false
    /// 地図がダイブにゆずる：この時刻まで地図を 1 コマおきに・ゆずる長さ（すぐまた遅くなったら倍に）・最後にゆずり終えた時刻
    static var yieldUntil = 0.0, yieldHold = 3.0, yieldEnd = -9.0
    /// 記録：大きな窓の draw が 1 秒に呼ばれた回数・その窓のねらいの速さ・描かずに戻った回数
    static var mainCalls = 0, mainPref = 0, mainSkips = 0, mainEven = 0
    /// 大きな窓（ダイブ）の、画面とそろう速さのねらい（0：そろえていない）。地図はこれより速く描かない
    static var mainEvenNow = 0
    static let mapRs = NSHashTable<HyperLabRenderer>.weakObjects()   // 描かせる地図
    static var jitLine = ""                                           // 記録：窓ごとのコマの間かくのゆれ（前の 1 秒）
    weak var mapView: MTKView?
    var mapSeenT = -9.0, drivenT = -9.0, driveIdx = 0
    var stgDt = 1.0 / 60, stgSlow = 0.0, stgOnT = 0.0, stgWait = 4.0, stgOffT = -9.0
    /// 大きな窓が描き終わった直後：同じ合図で地図を描かせる（地図のねらいの速さは守る）。間に合っていない時は、地図を 1 つおきに（2 枚なら交互に）休ませる
    func mainAfter(_ view: MTKView) {
        let now = CACurrentMediaTime(), dt = min(0.25, max(0, now - Self.mainT))
        Self.mainT = now; Self.mainLive = st.diveFirst && !lowFPS
        guard Self.mainLive else { Self.mapStagger = false; return }
        let aim = Double(max(30, view.preferredFramesPerSecond))
        stgDt += (dt - stgDt) * 0.1
        stgSlow = stgDt > 1.12 / aim ? stgSlow + dt : 0
        if !Self.mapStagger {
            if stgSlow > 0.4 { stgWait = now - stgOffT < 2 ? min(40, stgWait * 2) : 4; Self.mapStagger = true; stgOnT = now }
        } else if now - stgOnT > stgWait { Self.mapStagger = false; stgOffT = now; stgSlow = 0 }   // ときどき休みをやめて試す（すぐ遅くなったら、次に試すまでを 2 倍に）
        Self.driveTick &+= 1
        var i = 0
        for r in Self.mapRs.allObjects {
            guard r !== self, let v = r.mapView, v.window != nil, !v.isHidden, now - r.mapSeenT < 0.5 else { continue }
            r.driveIdx = i; i += 1
            if now - r.drivenT < 0.85 / Double(max(1, v.preferredFramesPerSecond)) { continue }
            r.drivenT = now
            Self.driving = true; v.draw(); Self.driving = false
        }
    }
    /// 窓の大きさが変わった時刻・その後 1 秒のいちばん長いコマ（記録用）
    static var laySizeT = -9.0, layGap = 0.0
    func layTrack(_ view: MTKView) {
        guard view.window != nil else { return }
        let fr = view.convert(view.bounds, to: nil), mid = Double(fr.midX), w = Double(max(1, fr.width))
        let now = CACurrentMediaTime(), gap = now - Self.layT, dt = min(0.034, max(0, gap)); Self.layT = now   // 重いコマが来ても、動きは 1 コマ分だけ進める（飛ばない）
        if now - Self.laySizeT < 1 { Self.layGap = max(Self.layGap, gap) }
        if abs(w - Self.layW) > 0.5 { Self.laySizeT = now }
        if let m0 = Self.layMid, abs(mid - m0) > 0.01 {
            // 今見えている真ん中（窓の座標）を、新しい窓の中でもそのままの所に。小さな動き（窓をつまんで広げる間）は ついていく
            let pts = Self.layShift * Self.layW / 2 + (abs(mid - m0) > 12 ? m0 - mid : 0)
            Self.layShift = max(-1.6, min(1.6, pts / (w / 2))); Self.layV *= Self.layW / w
        }
        Self.layMid = mid; Self.layW = w
        let om = 5.0                                                   // ばねの強さ（約 1 秒で着く）
        Self.layV += (-om * om * Self.layShift - 2 * om * Self.layV) * dt; Self.layShift += Self.layV * dt
        if abs(Self.layShift) < 2e-4 && abs(Self.layV) < 2e-3 { Self.layShift = 0; Self.layV = 0 }
    }
    var layClip: simd_float4x4 { mainPane && Self.layShift != 0 ? coverClip(-Self.layShift) : matrix_identity_float4x4 }
    /// ミニ地図：自分地図を隠した時に、大きな窓の右下へ重ねる小さな自分地図（mini は、その係の renderer。網目は M1 モードの地図と同じあらさ）
    var mini = false, miniR: HyperLabRenderer?, miniR2: HyperLabRenderer?, miniGlass: InsetGlass?, miniShift = 0.0, miniA = 0.0, miniT = 0.0
    func drawMini(_ cb: MTLCommandBuffer, _ dst: MTLTexture) {
        // ダイブ中だけ。出すのはいちばん最後（ダイブに入り切って、真ん中へすーっと動き終わってから、すーっと出す）、しまうのはいちばん最初（出る合図ですぐ消す）
        let now = HLClock.now(), dtm = min(0.05, max(0, now - miniT)); miniT = now
        let want = mainPane && st.miniMap && st.hideNavi && st.walk && st.diveOn && dvT > 0.999 && abs(Self.layShift) < 0.02 && abs(Self.layV) < 0.05
        miniA = want ? min(1, miniA + dtm / 0.35) : 0
        guard miniA > 0 else { if dvT <= 0 { miniR = nil; miniR2 = nil }; return }
        if miniR == nil, let m = HyperLabRenderer(side: .right, state: st, view: nil) { m.overview = true; m.mini = true; miniR = m }
        // 2 つ目（下の地図）：「ミニ地図を 2 つ」で、下の地図の窓も隠している時だけ（同じ地図を 2 回描かない）
        let two = st.miniTwo && st.hideOv
        if two && miniR2 == nil, let m = HyperLabRenderer(side: .right, state: st, view: nil) { m.overview = true; m.ovMotion = true; m.mini = true; miniR2 = m }
        if miniGlass == nil { miniGlass = InsetGlass(device) }
        let W = dst.width, H = dst.height, s = Int(Double(min(W, H)) * 0.3), mg = max(8, W / 70), gap = max(6, s / 16)
        let rs = max(64, Int(Double(s) * 0.7))                       // 解像度は低め（7 割で描いて広げる）
        // 右のパネル（メニュー）を透かして重ねて開いている時は、パネルの左へよける（すーっと動かす）
        let vw = Double(HyperLabState.rightViewSize.width), cover = vw > 1 ? min(0.8, Double(st.seeTrailW) / vw) : 0
        miniShift += (cover - miniShift) * 0.2; if abs(cover - miniShift) < 1e-4 { miniShift = cover }
        let ppt = Double(W) / max(1, Double(HyperLabState.rightViewSize.width))   // 画面の 1 点の画素
        let x = st.miniTL ? mg : max(mg, W - s - mg - Int(miniShift * Double(W))), y = st.miniTL ? Int(118 * st.uiScale * ppt) : H - s - mg   // 左上は、走行中の座標の表示の下から
        let a = miniA * miniA * (3 - 2 * miniA)
        if let m = miniR { miniOne(cb, dst, m, x, y, s, rs, a, ppt) }                 // 自分地図（いつもの場所）
        if two, let m2 = miniR2 {                                                       // 下の地図：縦に並べる（左上なら下、右下なら上）
            let y2 = st.miniTL ? min(H - s - mg, y + s + gap) : max(mg, y - s - gap)
            miniOne(cb, dst, m2, x, y2, s, rs, a, ppt)
        }
    }
    /// ミニ地図を 1 つ：小さく描いて、枠なしのシースルーで重ね、札を読める大きさで重ねる
    func miniOne(_ cb: MTLCommandBuffer, _ dst: MTLTexture, _ m: HyperLabRenderer, _ x: Int, _ y: Int, _ s: Int, _ rs: Int, _ a: Double, _ ppt: Double) {
        let W = dst.width, H = dst.height
        m.renderKOverride = 1
        m.miniTags = []
        guard let img = m.renderInsetTexture(cb, rs, rs) else { return }
        // 枠なしのシースルー：球（いちばん外の球層）の中だけを映し、まわりはうっすら。球が絵のどこに映るかは、球の中心と、見かけの半径（asin(R ÷ きょり)）から
        let c = m.lastMVP * SIMD4<Float>(0, 0, 0, 1), dw = max(1e-3, Double(c.w)), Rw = Self.R * Self.SCALE
        let ang = asin(min(0.999, Rw / max(Rw * 1.001, dw))), rN = tan(ang) / tan(m.lastFov * .pi / 360)
        let circ = SIMD4<Float>(Float(0.5 + 0.5 * Double(c.x) / dw), Float(0.5 - 0.5 * Double(c.y) / dw), Float(0.5 * rN), 0.22)
        miniGlass?.draw(cb, img, into: dst, x: x, y: y, w: s, h: s, base: 0.12, alpha: Float(0.92 * a), circle: circ)
        // 札（極の名前・軸の x y z w）：小さな絵の中で縮めるとつぶれるので、大きな窓の上に読める大きさで（極 13・軸 16 ポイントほど）。
        //   軸の札は球の外へ押し出す（球の外、絵の外に出てもよい。大きな窓からは出さない）
        guard !m.miniTags.isEmpty, let g = miniGlass else { return }
        let S = Double(s), cx = Double(x) + Double(circ.x) * S, cy = Double(y) + Double(circ.y) * S, rr = Double(circ.z) * S
        var it: [(MTLTexture, Int, Int, Int, Int)] = []
        for t in m.miniTags {
            let q = m.lastMVP * SIMD4<Float>(SIMD3<Float>(t.c), 1); guard q.w > 1e-4 else { continue }
            var px = Double(x) + (0.5 + 0.5 * Double(q.x / q.w)) * S, py = Double(y) + (0.5 - 0.5 * Double(q.y / q.w)) * S
            if t.axis {
                let dx = px - cx, dy = py - cy, d = max(1e-6, (dx * dx + dy * dy).squareRoot()), want = max(d, rr * 1.1 + 9 * ppt * st.uiScale)
                px = cx + dx / d * want; py = cy + dy / d * want
            }
            guard let tex = m.labelTexture(t.s, t.col, math: t.axis, serif: t.en) else { continue }
            let h = (t.axis ? 16.0 : 13.0) * ppt * st.uiScale, w = h * Double(tex.width) / Double(max(1, tex.height))
            let lx = max(2, min(Double(W) - w - 2, px - w / 2)), ly = max(2, min(Double(H) - h - 2, py - h / 2))
            it.append((tex, Int(lx), Int(ly), Int(w), Int(h)))
        }
        g.labels(cb, dst, it, a: Float(a))
    }
    static let cullOff = ProcessInfo.processInfo.environment["S3_NOCULL"] != nil
    static let cullLog = ProcessInfo.processInfo.environment["S3_CULL_LOG"] != nil
    static var cullStat = (vis: 0, all: 0, fi: 0, fa: 0)
    static let cullLog1 = ProcessInfo.processInfo.environment["S3_CULL_LOG"] == "2"   // 1 回ごとに出す（確かめの絵）
    /// このコマの画面に入る区画を調べて、面・線の並びを詰め直す（GPU がまだ読んでいるかもしれないので 8 つを順に使う）
    func cullPrep(_ u: HLUni, _ shR: Double) -> Bool {
        guard !cullL.isEmpty, let ri = rIdx, let riw = rIdxW else { return false }
        if cullBufs.count < 8 || cullBufs[0].f.length < ri.length || cullBufs[0].w.length < riw.length {
            cullBufs = []
            for _ in 0..<8 {
                guard let f = device.makeBuffer(length: ri.length, options: .storageModeShared), let w = device.makeBuffer(length: riw.length, options: .storageModeShared) else { cullBufs = []; return false }
                cullBufs.append((f, w))
            }
        }
        cullSlot = (cullSlot + 1) % cullBufs.count
        let fb = cullBufs[cullSlot].f.contents().assumingMemoryBound(to: UInt32.self), wb = cullBufs[cullSlot].w.contents().assumingMemoryBound(to: UInt32.self)
        let fs = ri.contents().assumingMemoryBound(to: UInt32.self), ws = riw.contents().assumingMemoryBound(to: UInt32.self)
        var fo = 0, wo = 0, nVis = 0, nAll = 0
        let m: Float = 1.25                                           // 画面のふちの余白（太い線・照り返し・区画のふくらみの分）
        let k = shR / Self.R, mvp = u.mvp, fish = u.fish.x > 0, eye3 = SIMD3<Float>(u.eye.x, u.eye.y, u.eye.z)
        cullMap = [:]
        var vis = [Bool](repeating: false, count: 64)
        var P = [SIMD3<Float>](repeating: .zero, count: 9)
        for (key, cl) in cullL {
            for t in 0..<64 {
                var back = 0, near = Float.infinity, lo = SIMD2<Float>(repeating: 9), hi = SIMD2<Float>(repeating: -9)
                for s in 0..<9 {
                    P[s] = SIMD3<Float>(walkPlace(cl.pts[t * 9 + s] * k).0)
                    if fish {                                            // 超広角：見る向きからの角度で（区画のふくらみの分も入れて）
                        let v: SIMD4<Float> = u.vw * SIMD4<Float>(P[s], 1), th = atan2(simd_length(SIMD2<Float>(v.x, v.y)), -v.z)
                        near = min(near, simd_distance(P[s], eye3)); lo.x = min(lo.x, th); continue
                    }
                    let q = mvp * SIMD4<Float>(P[s], 1)
                    near = min(near, q.w)
                    if q.w <= 1e-3 { back += 1; continue }
                    let n = SIMD2<Float>(q.x, q.y) / q.w; lo = simd_min(lo, n); hi = simd_max(hi, n)
                }
                // 区画の大きさより近い（ふくらみで画面に入るかもしれない）・カメラの後ろにまたがる時は、描く
                let ext = max(simd_distance(P[0], P[8]), simd_distance(P[2], P[6]))
                if fish { vis[t] = near < ext || lo.x < u.fishL.x + 0.6 * ext / max(near, 1e-3); if vis[t] { nVis += 1 }; nAll += 1; continue }
                vis[t] = back < 9 && (back > 0 || near < ext || (lo.x < m && hi.x > -m && lo.y < m && hi.y > -m))
                if vis[t] { nVis += 1 }; nAll += 1
            }
            let f0 = fo
            for r in cl.face where vis[Int(r.z)] { memcpy(fb + fo, fs + Int(r.x), Int(r.y) * 4); fo += Int(r.y) }
            let w0 = wo
            for r in cl.wire where vis[Int(r.z)] { memcpy(wb + wo, ws + Int(r.x), Int(r.y) * 4); wo += Int(r.y) }
            cullMap[key] = (f0, fo - f0, w0, wo - w0)
        }
        if Self.cullLog {
            Self.cullStat.vis += nVis; Self.cullStat.all += nAll; Self.cullStat.fi += fo; Self.cullStat.fa += ri.length / 4
            if Self.cullStat.all >= (Self.cullLog1 ? 1 : 64 * 21 * 60) { let c = Self.cullStat; print(String(format: "画面の外を描かない：区画 %.0f%%・面の点 %.0f%% を描く", 100 * Double(c.vis) / Double(c.all), 100 * Double(c.fi) / Double(max(1, c.fa)))); Self.cullStat = (0, 0, 0, 0) }
        }
        return true
    }
    /// MetalFX で引きのばすか（M1 モード、または走る間の自動で下げている時）
    var fxHere: Bool { Self.fxNow || (dynOn && mainPane && !Self.fxOff) }
    /// 走る間は画質を自動で：走っている（彗星の速さ 0.08 より上）間だけ。余裕がある時はいつも 100%（スマートに切りかえる）。
    ///   通過する前（極に近づいている間）は画質優先：下げない。
    ///   交差（突っ込む瞬間＝極から 23° 〜 通過して遠ざかる間〜その 4 秒あと）はレート優先：窓の並び（地図の数・球層）ごとに、要るかを覚えておく。
    ///     はじめは 地図 2 枚なら下げる、1 枚以下なら 100% のまま。100% で fps が ねらいの 9 割を 0.2 秒切ったら、すぐ下げて「要る」と覚える。
    ///     下げた交差で fps がずっと ねらいの 95% 以上なら、3 回ごとに 1 回 100% を試す（試して落ちたら、次に試すまでの回数を 2 倍に。最大 24 回）。
    ///   ふだん：fps が ねらいの 9 割を 0.5 秒切ったら下げて、3 秒で戻してみる（戻してすぐ落ちたら、待つ時間を 2 倍に。最大 30 秒）
    func dynStep() {
        let now = CACurrentMediaTime()
        // アナ・カタの極までの角度と、遠ざかっているか（地図を隠していても分かるように、ここで測る）
        if let w = (wsrc)?(), simd_length(w.pos) > 0.5 {
            let p = simd_normalize(w.pos), ap = abs(p), ak = (0..<4).max { ap[$0] < ap[$1] } ?? 3, wd = ak == 3 ? acos(min(1, ap[ak])) : 9.0
            if abs(wd - st.wBallD) > 1e-5 { st.wBallOut = wd > st.wBallD }; st.wBallD = wd
        }
        guard mainPane, st.dynRes, !st.m1Mode, st.walk, st.cometSpd > 0.08 else { dynOn = false; dynSlow = 0; dynInCross = false; dynLast = now; return }
        let dt = min(0.25, max(0, now - dynLast)); dynLast = now
        dynDt += (dt - dynDt) * 0.15
        let aim = Double(max(30, moveFPS)), fpsNow = 1 / max(1e-3, dynDt)
        dynSlow = fpsNow < aim * 0.9 ? dynSlow + dt : 0
        let maps = (st.hideNavi ? 0 : 1) + (st.hideOv ? 0 : 1), key = maps * 1000 + st.layers
        var nd = Self.dynNeed[key] ?? (need: maps >= 2, ok: 0, tryAt: 3)
        let wd = st.wBallD, approach = wd < 0.75 && !st.wBallOut && wd >= 0.4
        if wd < 0.4 || (st.wBallOut && wd < 0.75) { dynSplitT = now }
        let inCross = now - dynSplitT < 4
        if inCross && !dynInCross { dynInCross = true; dynCrossMin = 999; dynCrossLow = nd.need }
        if !inCross && dynInCross {
            dynInCross = false
            if dynCrossLow && dynCrossMin >= aim * 0.95 && nd.need { nd.ok += 1; if nd.ok >= nd.tryAt { nd.need = false; nd.ok = 0 } }
            Self.dynNeed[key] = nd
        }
        if inCross {
            dynCrossMin = min(dynCrossMin, fpsNow)
            if !dynCrossLow && dynSlow > 0.2 { dynCrossLow = true; if !nd.need { nd.need = true; nd.ok = 0; nd.tryAt = min(24, nd.tryAt * 2) }; Self.dynNeed[key] = nd }
            if dynCrossLow { if !dynOn { dynOn = true; dynT0 = now } } else { dynOn = false }
            return
        }
        if approach { dynOn = false; dynSlow = 0; return }
        if dynOn {
            if now - dynT0 > dynBackWait { dynOn = false; dynBackAt = now; dynSlow = 0 }
        } else if dynSlow > 0.5 {
            dynBackWait = now - dynBackAt < 2 ? min(30, dynBackWait * 2) : 3
            dynOn = true; dynT0 = now
        }
    }
    /// ダイブ画面の札のフェードイン：入り切った時刻（−1 はまだ）
    var labelInT = -1.0
    var labelDefer = false, labelLater: [(tex: MTLTexture, q: [HLLabelVert], u: HLUni, lift: Bool)] = []   // lift：星の真上へ、画面の上で持ち上げる
    /// 左：2 倍の大きさで描くための絵（変わった時だけ作る）
    var ssTex: (ms: MTLTexture, dep: MTLTexture, hi: MTLTexture)?
    var builtKey = "", lastT = CACurrentMediaTime(), fpsN = 0, fpsT = CACurrentMediaTime()
    var fpsSkip = 0.0
    var fpsLast = CACurrentMediaTime()
    /// 届かない時は 30 でそろえる（可変の画面で、34 fps を切った時。余裕が戻ったら上げてみる）
    var isMapPane: Bool { overview || mapOnly }
    /// 画面に本当に出た時刻（受け持ちの窓だけ。1 秒ごとに数えて捨てる）
    static var paneAim: [String: Int] = [:]
    /// 地図優先（ノーマルモード）：地図が 40 fps に届かない間は、本編（大きな窓）の上限をこの値まで下げて、GPU を地図にゆずる（30 より下げない）。999 はしばらない
    static var mainCap = 999
    /// 本編の窓の名前：ダイブ中は「右・ダイブ（鏡）」、それ以外は「右の超球」
    func diveNowName() -> String { st.diveT > 0 ? "右・ダイブ（鏡）" : "右の超球" }                          // 窓ごとの、今ねらっている速さ（右下の「今/最大」の最大）
    static var presT: [String: [Double]] = [:]                       // 窓ごとの、画面に本当に出た時刻（1 秒ごとに数えて捨てる）
    static let presLock = NSLock()
    /// 30 でそろえる（可変の画面）：1 コマをこの時間より短く出さない（0 ならふつう）
    var presMin = 0.0
    /// 可変の画面で本物の 60：描く合図は画面の刻みごと（144 Hz なら 6.94 ms）にもらい、16.7 ms の予定（gateDue）にいちばん近い刻みでだけ描く
    var vrrGate = false, gateDue = 0.0
    func presentTracked(_ cb: MTLCommandBuffer, _ dr: MTLDrawable) {
        #if targetEnvironment(simulator)
        cb.present(dr)                                                // シミュレータには「出た時刻」と「最小の間」がない
        #else
        let pn = paneName
        dr.addPresentedHandler { d in
            guard d.presentedTime > 0 else { return }
            Self.presLock.lock(); Self.presT[pn, default: []].append(d.presentedTime); Self.presLock.unlock()
        }
        if presMin > 0 { cb.present(dr, afterMinimumDuration: presMin) } else { cb.present(dr) }
        #endif
    }
    let m1b = M1Burn()                                                // M1 のつもりのおもり（この画面のぶん）
    /// コマ数を動きに合わせる：見た目に関わる値の組（前のコマと同じなら「止まっている」）・止まっている時間・画面のいちばん速いコマ数
    var lastSig: [Double] = [], stillT = 0.0, lowFPS = false, maxFPS = 60, moveFPS = 60
    /// 画面とそろう速さ（ダイブ）：使うか・今の段・遅い回数・最後に段を変えた時刻・最後に上げた時刻・次に上げてよいまでの待ち
    var evenOn = false, evenAim = 0, evenSlow = 0, evenT = 0.0, evenUpT = -9.0, evenWait = 4.0
    /// そろう速さの段（速い順）：可変は 60・48・40・36・30、固定は画面の速さを割り切れる 30〜72
    static func evenRates(hz: Int, vrr: Bool, top: Int = 60) -> [Int] {
        // 上限はふつう 60（地図ありの 3 画面）。フルサイズ（地図なし）の時だけ 72 まで（144 Hz の 72）。
        //   固定の画面は「画面 n 回に 1 コマ」の段（144 Hz：72・48・36、120 Hz：60・40・30、95 Hz：47・31）。95 Hz は割り切れないので、画面の速さ ÷ n の切り捨て
        //   可変の画面も同じ段：描く合図は可変の画面でも画面のいちばん速い刻み（144 Hz なら 6.94 ms）で来るので、60 は 13.9 ms と 20.8 ms がまざってガタつく
        //   （記録：可変で 30 をねらうと、いつも 34.7 ms ＝刻み 5 つ。2026-12-20）。刻みで割り切れる段なら、固定の画面と同じようにそろう
        var r = (1...8).map { hz / $0 }.filter { $0 >= 30 && $0 <= top }
        // 可変の画面は、刻みで割り切れなくても 60 を（描く合図は刻みごとにもらい、16.7 ms の予定にいちばん近い刻みで描いて、出す間の下限で 60 ぴったりに。vrrGate）
        if vrr && hz > 60 && hz % 60 != 0 && top >= 60 { r.append(60); r.sort(by: >) }
        return r.isEmpty ? [min(top, hz)] : r
    }
    var pN = 0, pT = 0.0, slowS = 0, fastS = 0          // 実際のコマ数を数える（1 秒ごと）・遅い／速い秒が続いた数
    /// 上げ下げのゆれ止め：最後に下げた時刻・最後に上げた時刻・次に上げてよいまでの待ち（上げてすぐ遅くなったら倍に、最大 60 秒）
    var downT = 0.0, upT = 0.0, upWait = 3.0
    var vrr = false, vrrLo = 48                      // 窓のある画面が可変（Adaptive Sync）か・可変の下限のコマ数
    /// 画面の速さ hz を割り切れる「そろう速さ」で、今の cur から 1 段下げた速さ（下げられなければ nil）。
    ///   最初の半分（60Hz → 30）までは下げてよい。それより下は 40 以上の時だけ（144Hz：72 → 48、120Hz：60 → 40、95Hz：95 → 47）
    /// 画面のコマ数のねらい：可変の画面（Adaptive Sync）なら want そのまま（可変の下限 lo の少し下までなら lo に寄せる。ずっと下は画面が同じ絵を 2 回出して合わせる）。
    ///   固定の画面なら、画面の速さを割り切れる want 以上のいちばん遅い速さ（144Hz で 60 → 72）
    static func aimFPS(hz: Int, vrr: Bool, lo: Int, want: Int) -> Int {
        let h = max(60, hz)
        if vrr { return min(h, Double(want) >= Double(lo) * 0.75 ? max(want, lo) : want) }
        return h / max(1, h / want)
    }
    #if os(macOS)
    /// 画面のいちばん速いコマ数・可変（Adaptive Sync）か・可変の下限のコマ数
    static func screenSync(_ sc: NSScreen?) -> (hz: Int, vrr: Bool, lo: Int) {
        guard let sc else { return (60, false, 60) }
        let a = sc.minimumRefreshInterval, b = sc.maximumRefreshInterval
        let v = a > 0 && b > a * 1.3
        return (sc.maximumFramesPerSecond, v, v ? Int((1 / b).rounded()) : sc.maximumFramesPerSecond)
    }
    #endif
    static func evenDown(hz: Int, cur: Int) -> Int? {
        let lv = hz / max(1, cur), next = hz / (lv + 1)
        return (lv == 1 || next >= 29) ? next : nil
    }
    /// 描く画素の数を画質に合わせる（画面の細かさ × renderK）。画面には拡大して出す
    static func fit(_ view: MTKView, extra: Double = 1, m1: Bool = false, ov: Bool = false) {
        #if os(macOS)
        let bs = view.window?.backingScaleFactor ?? 2
        if m1 { let ww = (view.window?.frame.width ?? 0) * bs, lo = ww > 1536 ? 1536 / ww : 1; m1Cap = m1ModeNow ? max(lo, min(1, m1Auto)) : 1 }
        #else
        let bs = view.window?.screen.scale ?? UIScreen.main.scale
        #endif
        let k = HyperLabState.renderK * extra * (m1 && !fxNow ? capK(ov) : 1)   // MetalFX の時は、画面はそのまま（中だけ小さく描く）
        let want = CGSize(width: max(8, (view.bounds.width * bs * k).rounded()), height: max(8, (view.bounds.height * bs * k).rounded()))
        if view.autoResizeDrawable { view.autoResizeDrawable = false }
        if view.drawableSize != want { view.drawableSize = want }
    }
    static let idleFPS = 10, idleAfter = 0.6
    static let R = 1.35, SCALE = 1.55, MIN_THETA = 0.08
    var ghostDir: SIMD3<Double>? = nil                                 // 光のゴースト：板の前の向き（カタ極・アナ極の真上では前のコマの向き）
    static let nearFade: Float = 0.1                                  // ダイブの三人称：カメラからこの距離（自分の所までの半径に対して）より近い殻を溶かす。一人称は自分が殻の中にいるので溶かさない

    /// シェーダー・パイプライン・輪の型の使い回し（装置ごと。書き出しは別のスレッドで窓を作るので鍵をかける）
    static var labelN = 0, labelMs = 0.0                              // 確かめ用：このコマで作った文字の絵の数と時間（切りかえの記録に書く）
    static let gpuLock = NSLock()
    /// 文字の絵を全部の窓で使い回す（装置ごと）。新しい窓（ダイブの出入り）が、軸・極・目印の札を作り直さないように
    static let labelLock = NSLock()
    static var labelShared: [String: MTLTexture] = [:]
    static var cpCache: [String: MTLComputePipelineState] = [:]
    static var libCache: [UInt64: MTLLibrary] = [:], pipeCache: [String: MTLRenderPipelineState] = [:], ringMeshCache: [UInt64: (MTLBuffer, Int)] = [:]
    /// この描き手のマルチサンプルの数（ふつう msN。地図は M1 モードでない時 4：細い線が多いので、前の見え方のまま）
    let msHere: Int
    /// 地図：M1 モードを切りかえてマルチサンプルの数が変わる時に、描き手を作り直してもらう
    var wantRemake: (() -> Void)?
    /// 地図の窓に使うマルチサンプルの数
    static func mapMS(_ st: HyperLabState) -> Int { st.m1Mode ? msN : 4 }
    /// M1 モードの描き方をこの窓で使うか（M1 モード、または「地図だけ M1」の地図）
    var m1Here: Bool { st.m1Mode || (overview && st.mapM1) }
    init?(side: Side, state: HyperLabState, view: MTKView?, ms: Int? = nil) {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { return nil }   // 列は窓ごと（1 列にすると GPU が窓の仕事を重ねて進められず、地図 7 → 18 ms・ダイブ 30 fps に落ちた。2026-12-20）
        self.side = side; st = state; device = d; queue = q
        let want = ms ?? Self.msN                                     // 使えない数（シミュレータの 2 など）は、使える数へ（4、だめなら 1）
        msHere = d.supportsTextureSampleCount(want) ? want : (want > 1 && d.supportsTextureSampleCount(4) ? 4 : 1)
        super.init()
        if let view {
            paneView = view
            // 取っておいた窓に描き手を作り直す時は、同じ値をもう一度入れない（画面の下地を作り直させない）
            if view.device !== d { view.device = d }
            if view.colorPixelFormat != .bgra8Unorm { view.colorPixelFormat = .bgra8Unorm }
            // 左は自分で 2 倍の大きさに描いて縮めるので、画面そのものは 1 点・奥行きなし。右は画面に 4 倍のなめらかさ（マルチサンプル）で
            let dsf: MTLPixelFormat = side == .left ? .invalid : .depth32Float, sc = side == .left ? 1 : msHere
            if view.depthStencilPixelFormat != dsf { view.depthStencilPixelFormat = dsf }
            if view.sampleCount != sc { view.sampleCount = sc }
            view.clearColor = MTLClearColor(red: 3 / 255, green: 7 / 255, blue: 18 / 255, alpha: 1)
            // 画面のいちばん速いコマ数で（144 Hz の画面なら 144。120 にすると 144 の半分の 72 になってしまう。ウェブ版と同じぬるぬる）
            #if os(macOS)
            maxFPS = NSScreen.screens.map { $0.maximumFramesPerSecond }.max() ?? 60
            #else
            maxFPS = UIScreen.main.maximumFramesPerSecond
            #endif
            view.preferredFramesPerSecond = maxFPS; moveFPS = maxFPS
        }
        // シェーダーの組み立て・パイプラインは 1 度だけ作って、新しい窓（ダイブの出入りで作り直す窓など）でも使い回す。
        //   毎回ソースから組み立てていて、窓を入れかえる瞬間に 0.3〜0.7 秒止まっていた
        Self.gpuLock.lock(); defer { Self.gpuLock.unlock() }
        let dk = d.registryID
        let lib: MTLLibrary
        if let l = Self.libCache[dk] { lib = l } else { lib = try! d.makeLibrary(source: hlShader, options: nil); Self.libCache[dk] = lib }
        func cached(_ key: String, _ make: () -> MTLRenderPipelineState) -> MTLRenderPipelineState {
            let k = "\(dk) \(msHere) " + key
            if let p = Self.pipeCache[k] { return p }
            let p = make(); Self.pipeCache[k] = p; return p
        }
        func pipe(_ blend: Bool, _ vf: String = "hlv", _ ff: String = "hlf", add: Bool = false) -> MTLRenderPipelineState {   // add：足し合わせ
            cached("pipe \(blend) \(vf) \(ff) \(add)") { pipeMake(blend, vf, ff, add: add) }
        }
        func pipeMake(_ blend: Bool, _ vf: String, _ ff: String, add: Bool) -> MTLRenderPipelineState {
            let p = MTLRenderPipelineDescriptor()
            p.vertexFunction = lib.makeFunction(name: vf); p.fragmentFunction = lib.makeFunction(name: ff)
            p.colorAttachments[0].pixelFormat = .bgra8Unorm; p.depthAttachmentPixelFormat = .depth32Float; p.rasterSampleCount = msHere
            if blend {
                let c = p.colorAttachments[0]!; c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .sourceAlpha; c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                if add { c.destinationRGBBlendFactor = .one; c.destinationAlphaBlendFactor = .one }   // 足し合わせ（光る線・星）
            }
            return try! d.makeRenderPipelineState(descriptor: p)
        }
        slicePipe = pipe(false, "hlv", "slf")                           // 4D の切り口の球
        facePipe = pipe(false, "sfv", "sff"); faceSeePipe = pipe(true, "sfv", "sff")   // 4D ばっさりの切り口の面
        sliceSeePipe = pipe(true, "hlv", "slf")                         // 4D の切り口の球（宇宙モード：すける）
        opaquePipe = pipe(false); alphaPipe = pipe(true); rPipe = pipe(true, "hrv"); rPipeF = cached("fusePM") {
            let p = MTLRenderPipelineDescriptor()                        // 線を面の中で：色に濃さを掛けて返すので、src は 1 倍
            p.vertexFunction = lib.makeFunction(name: "hrvF"); p.fragmentFunction = lib.makeFunction(name: "hlfF")
            p.colorAttachments[0].pixelFormat = .bgra8Unorm; p.depthAttachmentPixelFormat = .depth32Float; p.rasterSampleCount = msHere
            let c = p.colorAttachments[0]!; c.isBlendingEnabled = true
            c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha
            c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try! d.makeRenderPipelineState(descriptor: p)
        }; ringPipe = pipe(false, "ringv")
        tunAddPipe = pipe(true, add: true)                              // トンネル：光る線・星・炉（足し合わせ）
        wirePipe = pipe(true, "hrwv", "wlf"); wirePipeAdd = pipe(true, "hrwv", "wlf", add: true); segPipe = pipe(true, "segwv", "wlf")
        wirePipeC = Self.wireSmall ? pipe(true, "hrwvS", "wlfC") : pipe(true, "hrwvC", "wlf"); wirePipeAddC = Self.wireSmall ? pipe(true, "hrwvS", "wlfC", add: true) : pipe(true, "hrwvC", "wlf", add: true)
        do {
            let k = "\(dk) hcache"
            if let p = Self.cpCache[k] { hcachePipe = p }
            else if let f = lib.makeFunction(name: "hcache"), let p = try? d.makeComputePipelineState(function: f) { hcachePipe = p; Self.cpCache[k] = p }
        }
        for nm in ["flowk", "flowsk"] {
            let k = "\(dk) \(nm)"
            if Self.cpCache[k] == nil, let f = lib.makeFunction(name: nm), let p = try? d.makeComputePipelineState(function: f) { Self.cpCache[k] = p }
            if nm == "flowk" { flowPipe = Self.cpCache[k] } else { flowStarPipe = Self.cpCache[k] }
        }
        // 輪の型（周 160 × 管の周り 16 の三角形。cos u, sin u, cos v, sin v）
        if let m = Self.ringMeshCache[dk] { ringMesh = m.0; ringMeshCount = m.1 } else {
            var mesh: [SIMD4<Float>] = []; let sa = 160, sb = 16
            func rq(_ a: Int, _ b: Int) -> SIMD4<Float> { let uu = Float(a) / Float(sa) * 2 * .pi, vv = Float(b) / Float(sb) * 2 * .pi; return SIMD4(cos(uu), sin(uu), cos(vv), sin(vv)) }
            for a in 0..<sa { for b in 0..<sb { mesh += [rq(a, b), rq(a + 1, b), rq(a + 1, b + 1), rq(a, b), rq(a + 1, b + 1), rq(a, b + 1)] } }
            ringMeshCount = mesh.count
            ringMesh = mesh.withUnsafeBytes { d.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
            if let b = ringMesh { Self.ringMeshCache[dk] = (b, ringMeshCount) }
        }
        cardPipe = pipe(true, "cardv", "cardf")
        panoPipe = pipe(true, "cardv", "panof")
        panoFullPipe = pipe(true, "cardv", "panofull")
        rPipeAdd = pipe(true, "hrv", add: true); cometPipe = pipe(true, "cmv", "cmf", add: true); cometOverPipe = pipe(true, "cmv", "cmf"); fogPipe = pipe(true, "hlv", "fogf"); rigidPipe = pipe(true, "hlv", "solidf"); starPipe = pipe(true, "stv", "stf", add: true); bgPipe = pipe(false, "dsv", "cpf"); gskyPipe = pipe(true, "dsv", "gskyf")
        skyStarPipe = cached("skyStar") {
            let p = MTLRenderPipelineDescriptor(); p.vertexFunction = lib.makeFunction(name: "hlSkyStarV"); p.fragmentFunction = lib.makeFunction(name: "hlSkyStarF")
            p.colorAttachments[0].pixelFormat = .bgra8Unorm; p.depthAttachmentPixelFormat = .depth32Float; p.rasterSampleCount = msHere
            let c = p.colorAttachments[0]!; c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .one
            c.sourceAlphaBlendFactor = .zero; c.destinationAlphaBlendFactor = .one
            return try! d.makeRenderPipelineState(descriptor: p)
        }
        skyHazePipe = cached("skyBand") {
            let p = MTLRenderPipelineDescriptor(); p.vertexFunction = lib.makeFunction(name: "skyBandV"); p.fragmentFunction = lib.makeFunction(name: "skyBandF")
            p.colorAttachments[0].pixelFormat = .bgra8Unorm; p.depthAttachmentPixelFormat = .depth32Float; p.rasterSampleCount = msHere
            let c = p.colorAttachments[0]!; c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .one
            c.sourceAlphaBlendFactor = .zero; c.destinationAlphaBlendFactor = .one
            return try! d.makeRenderPipelineState(descriptor: p)
        }
        bgMakePipe = cached("bgMake") {
            let bp = MTLRenderPipelineDescriptor(); bp.vertexFunction = lib.makeFunction(name: "bgv"); bp.fragmentFunction = lib.makeFunction(name: "bgf")
            bp.colorAttachments[0].pixelFormat = .bgra8Unorm; return try! d.makeRenderPipelineState(descriptor: bp)
        }
        dsPipe = cached("ds") {
            let dp = MTLRenderPipelineDescriptor(); dp.vertexFunction = lib.makeFunction(name: "dsv"); dp.fragmentFunction = lib.makeFunction(name: "dsf")
            dp.colorAttachments[0].pixelFormat = .bgra8Unorm; return try! d.makeRenderPipelineState(descriptor: dp)
        }
        mirPipe = cached("mir") {
            let dp = MTLRenderPipelineDescriptor(); dp.vertexFunction = lib.makeFunction(name: "dsv"); dp.fragmentFunction = lib.makeFunction(name: "mirf")
            dp.colorAttachments[0].pixelFormat = .bgra8Unorm; return try! d.makeRenderPipelineState(descriptor: dp)
        }
        lbPipe = cached("lb") {
            let lp = MTLRenderPipelineDescriptor(); lp.vertexFunction = lib.makeFunction(name: "lbv"); lp.fragmentFunction = lib.makeFunction(name: "lbf")
            lp.colorAttachments[0].pixelFormat = .bgra8Unorm; lp.depthAttachmentPixelFormat = .depth32Float; lp.rasterSampleCount = msHere
            let lc = lp.colorAttachments[0]!; lc.isBlendingEnabled = true; lc.sourceRGBBlendFactor = .one; lc.destinationRGBBlendFactor = .oneMinusSourceAlpha
            lc.sourceAlphaBlendFactor = .one; lc.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try! d.makeRenderPipelineState(descriptor: lp)
        }
        lbPipe1 = cached("lb1") {
            let lp = MTLRenderPipelineDescriptor(); lp.vertexFunction = lib.makeFunction(name: "lbv"); lp.fragmentFunction = lib.makeFunction(name: "lbfA")
            lp.colorAttachments[0].pixelFormat = .bgra8Unorm
            let lc = lp.colorAttachments[0]!; lc.isBlendingEnabled = true; lc.sourceRGBBlendFactor = .one; lc.destinationRGBBlendFactor = .oneMinusSourceAlpha
            lc.sourceAlphaBlendFactor = .one; lc.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try! d.makeRenderPipelineState(descriptor: lp)
        }
        let w = MTLDepthStencilDescriptor(); w.depthCompareFunction = .less; w.isDepthWriteEnabled = true; depthWrite = d.makeDepthStencilState(descriptor: w)
        let r = MTLDepthStencilDescriptor(); r.depthCompareFunction = .less; r.isDepthWriteEnabled = false; depthRead = d.makeDepthStencilState(descriptor: r)
        let a = MTLDepthStencilDescriptor(); a.depthCompareFunction = .always; a.isDepthWriteEnabled = false; depthAlways = d.makeDepthStencilState(descriptor: a)
    }

    // ---- 色（ウェブ版の layerColor：中心が赤、北は赤→水色、南は紫→青）----
    static func hsl(_ h: Double, _ s: Double, _ l: Double) -> SIMD3<Float> {
        func f(_ n: Double) -> Double { let k = (n + h * 12).truncatingRemainder(dividingBy: 12), a = s * min(l, 1 - l); return l - a * max(-1, min(k - 3, 9 - k, 1)) }
        return SIMD3(Float(f(0)), Float(f(8)), Float(f(4)))
    }
    /// 北の殻の色相：中心の赤から水色へ。黄（t ＝ 1/3）より内側だけ進み方をゆるめて、赤・橙の幅を広げる。黄より外は変えない
    static func northHue(_ t: Double) -> Double { t >= 1.0 / 3 ? t * 0.5 : pow(t * 3, 1.4) / 6 }
    static func layerColor(_ i: Int, _ n: Int, _ south: Bool) -> SIMD3<Float> {
        let t = Double(i) / Double(max(1, n - 1))
        return south ? hsl(0.80 - t * 0.30, 0.95, 0.52) : hsl(northHue(t), 0.95, 0.52)
    }
    /// S³ の点 p（長さ 1）のところの球殻の色（球層の色の決まり方 m：0 レインボー・1 4 方向レインボー・2 軸の色）。
    ///   レインボーは、その軸の座標 c から緯度 θ＝acos|c| を出して層の色（北は赤→水色、南は紫→青）。4 方向・軸の色は、
    ///   いちばん近い軸ほど強く（座標の 4 乗の重み）混ぜる
    static func shellTint(_ p: SIMD4<Double>, _ m: Int) -> SIMD3<Float> {
        func rain(_ c: Double) -> SIMD3<Float> {
            let th = acos(min(1, abs(c))), t = max(0, min(1, (th - MIN_THETA) / (Double.pi / 2 - MIN_THETA)))
            return c < 0 ? hsl(0.80 - t * 0.30, 0.95, 0.52) : hsl(northHue(t), 0.95, 0.52)
        }
        if m != 1 && m != 2 { return rain(p.w) }
        let cs = [p.x, p.y, p.z, p.w]
        var sum = SIMD3<Float>(), wsum = 0.0
        for k in 0..<4 {
            let w = pow(cs[k], 4), col: SIMD3<Float>
            if m == 1 { col = rain(cs[k]) }
            else { let f = Float(1 - abs(cs[k])); col = simd_mix(axisCol[k] * (0.55 + 0.45 * f), SIMD3(repeating: 1), SIMD3(repeating: 0.18 * f)) }
            sum += col * Float(w); wsum += w
        }
        return wsum > 1e-12 ? sum / Float(wsum) : rain(p.w)
    }
    /// 層：北・南それぞれ n 枚（緯度 θ のリング＝半径 R sin θ・高さ ±R cos θ）。南の赤道は北と重なるので 1 枚だけ
    ///   pick：選んだ球層だけ（「えらんだ球層だけ」の時）。色の表に使う所は全部のまま（番号がずれないように）
    func layerList(_ nIn: Int? = nil, pick: Bool = false) -> [(r: Double, w: Double, col: SIMD3<Float>)] {
        let n = max(2, nIn ?? st.layers), R = Self.R
        var out: [(Double, Double, SIMD3<Float>)] = []
        for south in [false, true] {
            if (st.hemi == 1 && south) || (st.hemi == 2 && !south) { continue }
            for i in 0..<n {
                if south && i == n - 1 && st.hemi == 0 { continue }
                if pick && !st.shellShown(i, south, n) { continue }
                let th = Self.MIN_THETA + Double(i) / Double(n - 1) * (Double.pi / 2 - Self.MIN_THETA)
                out.append((R * sin(th), (south ? -1 : 1) * R * cos(th), Self.layerColor(i, n, south)))
            }
        }
        return out
    }

    /// 球層の組：レインボーは w の 1 組。4 方向・軸の色は x・y・z・w の 4 組（左は z を落とした x・y・z(w) の 3 組）。
    ///   k は囲む軸（0 x・1 y・2 z・3 w）。軸の色：その軸の色で、赤道に近い層ほど明るく
    func shellFams(left: Bool, pick: Bool = false) -> [(k: Int, list: [(r: Double, w: Double, col: SIMD3<Float>)])] {
        let m = st.shellModeNow, L = layerList(pick: pick)
        guard (m == 1 || m == 2) && st.coordModel != 6 else { return [(3, L)] }   // なめらか：w の 1 組だけ（4 組を重ねると、ずれた殻の輪郭が見える）
        return (left ? [3, 0, 1] : [3, 0, 1, 2]).map { k in
            (k, m == 1 ? L : L.map { e in
                let f = Float(1 - abs(e.w) / Self.R), c = Self.axisCol[k]
                return (e.r, e.w, simd_mix(c * (0.55 + 0.45 * f), SIMD3(repeating: 1), SIMD3(repeating: 0.18 * f)))
            })
        }
    }

    // ---- 左：リングの球（3D）----
    /// three.js の Euler（順序 YXZ）：ベクトルには面内（z）→ 前後（x）→ 左右（y）の順で効く
    /// 4 軸（斜め）の斜めの軸の向き（左の 3D で。短めに、ほかの 3 本と重ならない向きへ）
    static let obliqueDir = simd_normalize(SIMD3<Double>(0.6, 0.5, -0.6)) * 0.7
    /// 4 軸の斜めの軸（長さはつまみ oblLen）
    func oblDir() -> SIMD3<Double> { simd_normalize(SIMD3<Double>(0.6, 0.5, -0.6)) * max(0.05, st.oblLen) }
    /// 4 軸の「見えない向き」（写すと長さ 0 になる 4D の向き。回したあとの座標で）：斜めの軸の向き − ほかの軸に写る分
    func kernel4() -> SIMD4<Double> {
        let O = oblDir(), ob = st.obl4
        var n = SIMD4<Double>(0, 0, 0, 0); n[ob] = 1
        for i in 0..<4 where i != ob { let slot = i == 0 ? 0 : i == 1 ? 1 : i == 3 ? 2 : (ob == 0 ? 0 : ob == 1 ? 1 : 2); n[i] -= O[slot] }
        return simd_normalize(n)
    }
    /// 4 軸の遠近：見えない向きの深さ d（−1〜1、＋が手前）での大きさの倍率
    func persp4K(_ d: Double) -> Double { st.persp4 < 0.01 ? 1 : { let D = 1.5 + (1 - st.persp4) * 8; return D / (D - d) }() }
    /// 両方（新）の z のヒントの向き：右の超球の z（手前）に合わせ、z(w) の矢印と重ならないよう 20° ほど上・右へ
    static let zHintDir = simd_normalize(SIMD3<Double>(0.25, 0.25, 1)) * 0.7
    /// 4 軸（斜め）：4D の点（体の座標）を、右と同じ 4D 回転のあと、斜めの平行な影で左の 3D へ写す。
    ///   斜めにする軸（obl4）は obliqueDir へ、ほかは左の x・y・z(w) の所へ（x→x、y→y、w→z(w)。空いた所には z が入る）
    func left4(_ v: SIMD4<Double>) -> SIMD3<Double> {
        let m = st.rot4(v), ob = st.obl4
        var p = SIMD3<Double>(0, 0, 0)
        for i in 0..<4 {
            if i == ob { p += oblDir() * m[i]; continue }
            let slot = i == 0 ? 0 : i == 1 ? 1 : i == 3 ? 2 : (ob == 0 ? 0 : ob == 1 ? 1 : 2)
            p[slot] += m[i]
        }
        if st.proj4 == 1 {                                               // まっすぐ：同じ「見えない向き」を直角に写す（行どうしを直角にそろえる：(I + OOᵀ)^(−1/2)）。
            //   斜めの向き O の成分だけを 1／√(1 + |O|²) 倍に縮める。S³ の写しはいつも正円の球に、4 本の軸は全部見えたまま
            let O = oblDir(), o2 = simd_length_squared(O), on = O / o2.squareRoot()
            p += on * (simd_dot(on, p) * (1 / (1 + o2).squareRoot() - 1))
        }
        return p
    }
    /// 投影（回転）：輪の束の傾き（z の目の間）。左の z と z(w) の矢印も同じだけ傾ける（体の z・w の向き）。目 0 で 0
    var zwArrowT = 0.0
    /// 投影（回転）：z(w) の矢印の傾き（輪の束の軸と同じ。90° をこえて回すと、戻ったあとは下向き）
    var zwWArrowT = 0.0
    var shiftWas = false, eyeWasOn = false, zwAtPress = 0.0             // 両方（新）の ⇧ の切りかえ（押した時の様子）
    /// 軸入れかえ：今の組の 3 本の向き（回したあとの x・y・z の空間で）。左の x の所・y の所・見えない軸。組の間は (1,1,1) のまわりに回して、なめらかに
    func axFrame() -> (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>) {
        let q = simd_quatd(angle: 2 * .pi / 3 * st.axViewNow(), axis: simd_normalize(SIMD3<Double>(1, 1, 1)))
        return (q.act(SIMD3<Double>(1, 0, 0)), q.act(SIMD3<Double>(0, 1, 0)), q.act(SIMD3<Double>(0, 0, 1)))
    }
    /// 軸入れかえ：回したあとの 4D の点を、左の 3D（x の所・y の所・w）へ（見えない軸の向きは切り口なので 0）
    func axToL(_ v: SIMD4<Double>) -> SIMD3<Double> { let (fa, fb, _) = axFrame(), p = SIMD3<Double>(v.x, v.y, v.z); return SIMD3(simd_dot(fa, p), simd_dot(fb, p), v.w) }
    func leftRot() -> simd_double3x3 {
        if st.p3 || st.lzw == 5 || st.lzw == 7 { return matrix_identity_double3x3 }   // 4 軸（斜め）・軸入れかえ：回転は 4D で。3D の傾きはかけない
        func rx(_ a: Double) -> simd_double3x3 { simd_double3x3(rows: [[1, 0, 0], [0, cos(a), -sin(a)], [0, sin(a), cos(a)]]) }
        func ry(_ a: Double) -> simd_double3x3 { simd_double3x3(rows: [[cos(a), 0, sin(a)], [0, 1, 0], [-sin(a), 0, cos(a)]]) }
        func rz(_ a: Double) -> simd_double3x3 { simd_double3x3(rows: [[cos(a), -sin(a), 0], [sin(a), cos(a), 0], [0, 0, 1]]) }
        let base = ry(st.roll) * rx(st.pitch) * rz(st.yaw)
        return base * st.rot2L                                             // 2 重回転の 2 つめ・3 つめの組の W-Y・W-X の分（物体の座標で。ふだんは単位行列）
    }
    /// 両方（新）：z を出す所を決める。右の超球の z（見る向き viewYaw・viewPitch の画面で）に、左の画面でいちばん近い x・y の ± を選ぶ
    /// 右の超球の z′ の軸が、右の画面でどっちを向いているか（右の見る向き viewYaw・viewPitch から。単位の 2D の向き）
    func rightZScreen() -> SIMD2<Double> {
        let yaw = st.viewYaw, pit = st.viewPitch
        let f = SIMD3<Double>(sin(yaw) * cos(pit), sin(pit), cos(yaw) * cos(pit))
        let Rr = SIMD3<Double>(cos(yaw), 0, -sin(yaw)), Ur = simd_cross(f, Rr)
        let t = SIMD2<Double>(Rr.z, Ur.z)
        return simd_length(t) > 1e-6 ? simd_normalize(t) : SIMD2<Double>(-0.7, -0.7)
    }
    /// 右の超球の z′ の軸の向きそのもの（右のカメラから見た 右・上・手前 の成分）。左のカメラは正面なので、そのまま左の世界の向きになる
    func rightZ3D() -> SIMD3<Double> { rightAxis3D(2) }
    /// 4D 変身（lzw 5）：変身の度合い k（⇧ の間 1）での写し方。4D の見る向きを Z-W の面で k·90° 回し（縦の所が w → z）、
    ///   3D の向きを、右の超球のカメラの向きへ k だけ回す（slerp）。k ＝ 1 で右とまったく同じ見え方（x・y・z、w は遠近）
    func d5Cam() -> simd_quatd {
        let yaw = st.d5Yaw, pit = st.d5Pitch
        let f = SIMD3<Double>(sin(yaw) * cos(pit), sin(pit), cos(yaw) * cos(pit))
        let Rr = SIMD3<Double>(cos(yaw), 0, -sin(yaw)), Ur = simd_cross(f, Rr)
        return simd_quatd(simd_double3x3(rows: [Rr, Ur, f]))
    }
    func d5(_ m: SIMD4<Double>) -> SIMD3<Double> {
        let k = st.zwEyeNow(), a = k * .pi / 2
        let p = SIMD3<Double>(m.x, m.y, cos(a) * m.w + sin(a) * m.z)
        return st.d5CamQ().act(p)                                         // 見る角度：一度変身したら右と同じ角度のまま
    }
    /// 4D 変身：落とす向きの深さ（k ＝ 1 で w）による遠近の倍率（k ＝ 0 では 1）
    func d5F(_ m: SIMD4<Double>) -> Double {
        let k = st.zwEyeNow(), a = k * .pi / 2, t = sin(a) * m.w - cos(a) * m.z
        return 1 + k * (st.camW / max(0.6, st.camW - t * Self.R) - 1)
    }
    /// 右の超球の軸 i（0 x′・1 y′・2 z′）の向きそのもの（右のカメラから見た 右・上・手前 の成分＝左の世界の向き）
    ///   cam を渡すと、その角度（投影（新）のおぼえた角度など）で
    func rightAxis3D(_ i: Int, _ cam: (Double, Double)? = nil) -> SIMD3<Double> {
        let (yaw, pit) = cam ?? (st.viewYaw, st.viewPitch)
        let f = SIMD3<Double>(sin(yaw) * cos(pit), sin(pit), cos(yaw) * cos(pit))
        let Rr = SIMD3<Double>(cos(yaw), 0, -sin(yaw)), Ur = simd_cross(f, Rr)
        return SIMD3<Double>(Rr[i], Ur[i], f[i])
    }
    /// 左の球のカメラ（行：右・上・目の向き＝原点から目へ）。正面なら単位行列
    func leftCamM() -> simd_double3x3 {
        let yaw = st.lViewYaw, pit = st.lViewPitch
        let f = SIMD3<Double>(sin(yaw) * cos(pit), sin(pit), cos(yaw) * cos(pit))
        let Rr = SIMD3<Double>(cos(yaw), 0, -sin(yaw)), Ur = simd_cross(f, Rr)
        return simd_double3x3(rows: [Rr, Ur, f])
    }
    /// 輪郭（lzw 8）の「正円の向きから見る」：層の影（パンケーキ）はどれも同じ向きの、よこ r・r で厚みだけうすい回転楕円体。
    ///   その厚みの向き（3D）＝ 捨てる向きを層の 3 次元へ写した g の像。そこから見ると、全部の輪が同時に正円になる。左のカメラをそこへなめらかに向ける
    var roundT = -1.0
    func roundViewStep() {
        let now = HLClock.now(), dt = roundT < 0 ? 1.0 / 60 : min(0.1, now - roundT); roundT = now
        guard st.roundFollow else { return }                               // ふつうのドラッグで回した後は追いかけない（かたまりの回転は、正円の向きから見ると打ち消されて見えなくなるので）
        func xyz(_ v: SIMD4<Double>) -> SIMD3<Double> { SIMD3(v.x, v.y, v.z) }
        let (_, _, hh) = f3()
        let Ux = st.rot4(SIMD4<Double>(1, 0, 0, 0)), Uy = st.rot4(SIMD4<Double>(0, 1, 0, 0)), Uz = st.rot4(SIMD4<Double>(0, 0, 1, 0))
        let g = SIMD3<Double>(simd_dot(hh, xyz(Ux)), simd_dot(hh, xyz(Uy)), simd_dot(hh, xyz(Uz)))
        guard simd_length(g) > 1e-3 else { return }                      // 影がまんまるの球（どこから見ても正円）：今の向きのまま
        //   厚みの向き＝そのままの大きさで写る 2 本（g に直角な p・q の像）の両方に直角な向き（0° で平たい時もこわれない）
        let gn = simd_normalize(g)
        var p = simd_cross(gn, SIMD3<Double>(1, 0, 0)); if simd_length(p) < 1e-6 { p = simd_cross(gn, SIMD3<Double>(0, 1, 0)) }
        p = simd_normalize(p); let q = simd_cross(gn, p)
        func img(_ u: SIMD3<Double>) -> SIMD3<Double> { toL3(Ux * u.x + Uy * u.y + Uz * u.z) }
        var n = simd_cross(img(p), img(q)); guard simd_length(n) > 1e-6 else { return }
        n = simd_normalize(n); if simd_dot(n, leftEye()) < 0 { n = -n }   // 今の目に近い側から
        let ty = atan2(n.x, n.z), tp = max(-1.5, min(1.5, asin(max(-1, min(1, n.y)))))
        let dy = (n.x * n.x + n.z * n.z).squareRoot() < 0.08 ? 0 : HyperLabState.norm(ty - st.lViewYaw), dp = tp - st.lViewPitch   // 真上・真下の近くでは横の角度はとばさない
        guard abs(dy) > 1e-5 || abs(dp) > 1e-5 else { return }
        let a = 1 - exp(-dt * 7)
        st.lViewYaw = HyperLabState.norm(st.lViewYaw + dy * a); st.lViewPitch += dp * a
        st.version &+= 1
    }
    /// 左の目の向き（原点から目へ。正面なら (0, 0, 1)）
    func leftEye() -> SIMD3<Double> { let yaw = st.lViewYaw, pit = st.lViewPitch; return SIMD3<Double>(sin(yaw) * cos(pit), sin(pit), cos(yaw) * cos(pit)) }
    /// カメラから見た向き（右・上・手前）を、左の世界の向きへ（左のカメラが回っている分を戻す）
    func camToLeft(_ v: SIMD3<Double>) -> SIMD3<Double> { leftCamM().transpose * v }
    /// 投影（新）の見方：（左の x の所・y の所・捨てる向き）（回したあとの x・y・z の空間で）
    func f3() -> (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>) { let q = st.h3Q(); return (q.act(SIMD3<Double>(1, 0, 0)), q.act(SIMD3<Double>(0, 1, 0)), q.act(SIMD3<Double>(0, 0, 1))) }
    /// 投影（新）：回したあとの 4D の点を左の 3D へ（捨てる向きの成分は落とす＝影）
    /// 輪郭（lzw 8）：全部の輪を合わせた外側の形を、画面の上で半径 R の正円にもどす 3D の変形（画面に平行な向きだけ。奥行きの向きはそのまま）。
    ///   ずらす演出がないと外側はいつも正円（4D の球の影は球）なので、ゆがみはずらした分。外側の幅を 36 の向きで測ってだ円に当てはめ、
    ///   その長い向き・短い向きを R にそろえる。中の輪は同じ変形で少しゆがむ（だ円のまま）。倍率は 0.5〜2 倍まで
    var outK = matrix_identity_double3x3
    /// 円錐の経線（投影（新）・輪郭）の lines の範囲：輪郭の外側を円にもどす時、輪と同じ変形をかける
    var coneLineStart = 0, coneLineEnd = 0
    /// 正 120 胞体（投影（新）・輪郭）のガラスの範囲と、回る線（rotLines・rotGlow）：輪郭の外側を円にもどす時、輪と同じ変形をかける
    var p3GlassStart = 0, p3GlassEnd = 0
    var smGrid: [SIMD3<Double>] = []                                 // その玉の点（投影（新）・輪郭の時だけ）：輪郭の外側を円にもどす時に、輪のかわりに大きさを測る
    var smGlassEnd = 0                                               // なめらかの左の玉（半透明）：glass の先頭からここまで。奥の面 → 中の線 → 手前の面 の順に描く
    static var smBallA: Float = 0.58                                 // その玉の濃さ（1 ＝ 透けない）
    func fitOutline() {
        outK = matrix_identity_double3x3
        guard st.lzw == 8 && st.outlineRound, !rings.isEmpty || !smGrid.isEmpty else { return }
        let v = simd_normalize(leftEye())
        var b1 = simd_cross(v, SIMD3<Double>(0, 1, 0)); if simd_length(b1) < 1e-6 { b1 = simd_cross(v, SIMD3<Double>(1, 0, 0)) }
        b1 = simd_normalize(b1); let b2 = simd_cross(v, b1)
        let N = 36
        var h = [Double](repeating: -1e9, count: N)                        // 向き φ ごとのいちばん外（支え関数）
        let dirs = (0..<N).map { k -> SIMD2<Double> in let f = Double(k) / Double(N) * 2 * .pi; return SIMD2(cos(f), sin(f)) }
        for rg in rings where rg.a.w == -100 {
            let c = SIMD3<Double>(Double(rg.b.x), Double(rg.b.y), Double(rg.b.z))
            let e1 = SIMD3<Double>(Double(rg.a.x), Double(rg.a.y), Double(rg.a.z)), e2 = SIMD3<Double>(Double(rg.d.x), Double(rg.d.y), Double(rg.d.z))
            let c2 = SIMD2(simd_dot(c, b1), simd_dot(c, b2)), p1 = SIMD2(simd_dot(e1, b1), simd_dot(e1, b2)), p2 = SIMD2(simd_dot(e2, b1), simd_dot(e2, b2))
            for k in 0..<N { let u = dirs[k], a = simd_dot(p1, u), b = simd_dot(p2, u); h[k] = max(h[k], simd_dot(c2, u) + (a * a + b * b).squareRoot()) }   // だ円の支え関数
        }
        for P in smGrid { let c2 = SIMD2<Double>(simd_dot(P, b1), simd_dot(P, b2)); for k in 0..<N { h[k] = max(h[k], simd_dot(c2, dirs[k])) } }   // なめらかの玉：輪のかわりに 玉の点で
        // 幅 w(φ) ＝（h(φ) ＋ h(φ＋π)）／2 を、だ円 √(uᵀGu) に当てはめる（w² ＝ G11 cos² ＋ 2 G12 cos sin ＋ G22 sin²）
        var A = simd_double3x3(), y = SIMD3<Double>()
        for k in 0..<N / 2 {
            let w = (h[k] + h[k + N / 2]) / 2, u = dirs[k], row = SIMD3(u.x * u.x, 2 * u.x * u.y, u.y * u.y)
            A += simd_double3x3(columns: (row * row.x, row * row.y, row * row.z)); y += row * (w * w)
        }
        guard abs(A.determinant) > 1e-12 else { return }
        let g = A.inverse * y, ga = g.x, gb = g.y, gc = g.z
        let tr = ga + gc, df = ((ga - gc) * (ga - gc) + 4 * gb * gb).squareRoot()
        let l1 = (tr + df) / 2, l2 = (tr - df) / 2
        guard l2 > 1e-9 else { return }
        var u1 = abs(gb) > 1e-12 ? SIMD2<Double>(gb, l1 - ga) : (ga >= gc ? SIMD2<Double>(1, 0) : SIMD2<Double>(0, 1)); u1 = simd_normalize(u1)
        let d1 = b1 * u1.x + b2 * u1.y, d2 = simd_cross(v, d1)
        let R = Self.R, k1 = max(0.5, min(2, R / l1.squareRoot())), k2 = max(0.5, min(2, R / l2.squareRoot()))
        guard abs(k1 - 1) > 1e-3 || abs(k2 - 1) > 1e-3 else { return }
        func outer(_ d: SIMD3<Double>) -> simd_double3x3 { simd_double3x3(columns: (d * d.x, d * d.y, d * d.z)) }
        outK = matrix_identity_double3x3 + outer(d1) * (k1 - 1) + outer(d2) * (k2 - 1)
        let K = outK
        func f(_ x: SIMD4<Float>) -> SIMD4<Float> { let q = K * SIMD3<Double>(Double(x.x), Double(x.y), Double(x.z)); return SIMD4(SIMD3<Float>(q), x.w) }
        for i in rings.indices where rings[i].a.w == -100 { rings[i].a = f(rings[i].a); rings[i].b = f(rings[i].b); rings[i].d = f(rings[i].d) }
        for i in coneLineStart..<max(coneLineStart, coneLineEnd) { lines[i].p = f(lines[i].p) }
        if p3GlassEnd > p3GlassStart {                                   // 正 120 胞体：面・辺・にじみも同じ変形（面の向きは K⁻¹ で。K は対称）
            let Ki = K.inverse
            for i in p3GlassStart..<p3GlassEnd {
                glass[i].p = f(glass[i].p)
                let nn: SIMD3<Double> = Ki * SIMD3<Double>(Double(glass[i].n.x), Double(glass[i].n.y), Double(glass[i].n.z))
                if simd_length(nn) > 1e-9 { glass[i].n = SIMD4(SIMD3<Float>(simd_normalize(nn)), 0) }
            }
            for i in rotLines.indices { rotLines[i].p = f(rotLines[i].p) }
            for i in rotGlow.indices { rotGlow[i].p = f(rotGlow[i].p) }
        }
        if smGlassEnd > 0 {                                              // なめらかの玉も同じ変形（面の向きは K⁻¹ で）
            let Ki = K.inverse
            for i in 0..<smGlassEnd {
                glass[i].p = f(glass[i].p)
                let nn: SIMD3<Double> = Ki * SIMD3<Double>(Double(glass[i].n.x), Double(glass[i].n.y), Double(glass[i].n.z))
                if simd_length(nn) > 1e-9 { glass[i].n = SIMD4(SIMD3<Float>(simd_normalize(nn)), 0) }
            }
        }
    }
    func toL3(_ m: SIMD4<Double>) -> SIMD3<Double> { let (a, b, _) = f3(), p = SIMD3<Double>(m.x, m.y, m.z); return SIMD3(simd_dot(a, p), simd_dot(b, p), m.w) }
    /// 投影（新）の演出のずれの向き：捨てた軸が右の超球で向いている向き（捨てる向き h の成分で混ぜる）
    ///   右の角度は ⇧ を押した瞬間におぼえたもの（右を回しても左は動かない）
    ///   z を捨てている時（ふだん）：⇧ でおぼえた向きを、球といっしょに回す（面内・前後・左右で回しても、表と裏が同じ見え方になる）
    /// 投影（新）の捨てた軸のずらし（演出）の大きさ。アナロジーを捨てるモードでは 0 へ（捨てた z は右の超球で w の所＝向きを持たないので、ずらす向きがない）
    func hintShift() -> Double { 0.35 * (1 - st.zwSwapK()) }
    func hint3Dir() -> SIMD3<Double> {
        if st.hide3 == 2 && st.h3Prog() >= 1 && !st.hintFixed { return st.p3Disp() * st.p3BaseNow() }   // ずらす向きを止める時は下（⇧ でおぼえた右の角度のまま）
        let (_, _, h) = f3(), c = st.p3Cam(); return camToLeft(rightAxis3D(0, c) * h.x + rightAxis3D(1, c) * h.y + rightAxis3D(2, c) * h.z)
    }
    /// 投影（新）の z の向き：右の超球の z が向いている向きそのもの（いつも右についていく）
    func proj3ZWorld() -> SIMD3<Double> { rightZ3D() }
    /// 両方（新）：z を出す向き u（傾ける前の x・y の面の中）を、左の画面で右の超球の z とできるだけ同じ向きになるように（1° ずつ探す）
    /// 両方（新）の z の向き：k ＝ 0 では水平（uh）、k ＝ 1 では右の z の向きそのもの（zwDir）。vv は uh に直角な水平の向き
    func sinkFrame6(_ k: Double) -> (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>) {
        let d = st.zwDir; var h = SIMD3<Double>(d.x, d.y, 0)
        h = simd_length(h) > 1e-4 ? simd_normalize(h) : SIMD3<Double>(0, -1, 0)
        let u = simd_normalize(lerpV(h, d, k)), v = SIMD3<Double>(-h.y, h.x, 0)
        return (u, h, v)
    }
    /// 両方（新）：z を出す向き（傾ける前の左の 3D）。右の超球の z の向きから、w（縦）に直角な成分だけを使う（z と w が重なって線につぶれないように）。
    ///   右の z が w とほとんど重なる時は、右の z の画面の上での向きを、それも決まらない時は下向きを使う
    func pickZDir() {
        let Lt = leftRot().transpose, ew = SIMD3<Double>(0, 0, 1)
        var d = Lt * rightZ3D(); d -= ew * simd_dot(d, ew)
        if simd_length(d) < 0.15 {
            let t = rightZScreen(); var s2 = Lt * SIMD3<Double>(t.x, t.y, 0); s2 -= ew * simd_dot(s2, ew)
            d = simd_length(s2) > 1e-3 ? s2 : SIMD3<Double>(0, -1, 0)
        }
        st.zwDir = simd_normalize(d)
    }
    func pickZSlot() {
        let yaw = st.viewYaw, pit = st.viewPitch
        let f = SIMD3<Double>(sin(yaw) * cos(pit), sin(pit), cos(yaw) * cos(pit))
        let Rr = SIMD3<Double>(cos(yaw), 0, -sin(yaw)), Ur = simd_cross(f, Rr)
        var tgt = SIMD2<Double>(Rr.z, Ur.z); guard simd_length(tgt) > 1e-6 else { return }
        tgt = simd_normalize(tgt)
        let lr = leftRot(); var best = -9.0
        for (a, e) in [(1, SIMD3<Double>(0, 1, 0)), (2, SIMD3<Double>(1, 0, 0))] {
            for sg in [1.0, -1.0] {
                let v = lr * (e * sg), p = SIMD2<Double>(v.x, v.y), l = simd_length(p)
                guard l > 1e-3 else { continue }
                let sc = simd_dot(p / l, tgt) * min(1, l / 0.4)
                if sc > best { best = sc; st.zwAxis = a; st.zwSign = sg }
            }
        }
    }
    /// 両方（新）：Z-W だけ回した 4D の点
    func zwOnly(_ v: SIMD4<Double>) -> SIMD4<Double> { st.rot4(v, SIMD4<Double>(st.zw, 0, 0, 0)) }
    /// 両方（新）：Z-W だけ回した 4D の点を、傾ける前の左の 3D へ。x・y・w はそのまま、z は斜めの短い向き（⇧ の間だけ 0 からのびる）で足し、
    ///   4 軸の「まっすぐ」と同じく直角にそろえる（(I + OOᵀ)^(−1/2)。輪郭はいつもまんまる）。傾き（前後・左右・面内）は、このあと GPU で
    func p6(_ b: SIMD4<Double>) -> SIMD3<Double> {
        let k = st.zwEyeNow(); var p = SIMD3<Double>(b.x, b.y, b.w)
        guard k > 1e-4 else { return p }
        let O = simd_normalize(SIMD3<Double>(-0.75, -0.55, 0.3)) * (0.7 * k), o2 = simd_length_squared(O), on = O / o2.squareRoot()   // 右の超球の z と同じく手前・左下へ
        p += O * b.z
        p += on * (simd_dot(on, p) * (1 / (1 + o2).squareRoot() - 1))
        return p
    }
    /// 両方（新）の z の矢印の向き（画面に固定。右の超球の z と同じく手前・左下）
    static let zDirWorld = simd_normalize(SIMD3<Double>(-0.5, -0.4, 0.75)) * 0.75
    /// 両方（新）の右の見方の写し方：右の超球と同じ 4D 回転（4 つの角度全部）のあと w′ を落とす（3D の x・y・z。遠近は呼ぶ側で）
    func rightDir(_ v: SIMD4<Double>) -> SIMD3<Double> { let m = st.rot4(v); return SIMD3(m.x, m.y, m.z) }
    /// 左の形（傾きは描く時に GPU で回すので、形は Z-W・層数・半球が変わった時だけ作る）
    func buildLeftForBench() { buildLeft() }
    func buildLeft() { buildLeft0(); fitOutline() }                    // 輪郭：外側を円にもどす（輪を作ったあとで）
    func buildLeft0() {
        tris = []; glass = []; lines = []; ranges = []; leftRings = []; rings = []; rotLines = []; rotGlow = []; coneLineStart = 0; coneLineEnd = 0; p3GlassStart = 0; p3GlassEnd = 0; smGlassEnd = 0; smGrid = []
        let M = matrix_identity_double3x3, R = Self.R, cs = cos(st.zw)
        let n = max(2, st.layers), tube = n > 31 ? 0.008 : 0.02
        let sn = sin(st.zw), lzw = st.lzw
        let cm = st.coordModel
        if cm == 6 {                                                     // なめらか（境目なし）：輪のかわりに、4 軸の色まぜでぬった球を 1 つ。左の球は z′ ＝ 0 の切り口なので、物体の点は（X・Y・Z sin・Z cos）
            let LA = 48, LO = 96
            func sp(_ i: Int, _ j: Int) -> SIMD3<Double> { let t = Double(i) / Double(LA) * .pi, f = Double(j) / Double(LO) * 2 * .pi; return SIMD3(sin(t) * cos(f), sin(t) * sin(f), cos(t)) }
            // 投影（新）・輪郭（p3）：左の球は 回したあとの超球の影（左の傾きはかけず、回転は 4D で）。歩いた跡・極は p3Place で置かれる：
            //   球殻 w ごとの影（だ円体。中心 w·Tw、広がり ρ·Mm·u）に、捨てた軸の深さ hid ＝ w·κ の遠近 sP と 演出のずれ（dirW·hid·ずれ）をかけたもの。
            //   玉は その全部の殻の影を合わせた外がわの形にする（向き n ごとに いちばん外の殻をさがす＝支え関数）。色は そこに来る物体の点で。
            //   回していない時（κ ＝ 0）は 半径 R の球そのもの。こうしないと z を回した時、玉は R のまま・跡だけ外へはみ出した
            let p3s = st.p3
            let Ew: SIMD4<Double> = st.rot4(SIMD4<Double>(0, 0, 0, 1)), hh3: SIMD3<Double> = f3().2
            let kap: Double = simd_dot(hh3, SIMD3<Double>(Ew.x, Ew.y, Ew.z)), Tw: SIMD3<Double> = toL3(Ew)
            let Mm = simd_double3x3(columns: (toL3(st.rot4(SIMD4<Double>(1, 0, 0, 0))), toL3(st.rot4(SIMD4<Double>(0, 1, 0, 0))), toL3(st.rot4(SIMD4<Double>(0, 0, 1, 0)))))
            let Mt = Mm.transpose
            let dirW: SIMD3<Double> = p3s ? hint3Dir() : SIMD3<Double>(), sh: Double = p3s ? hintShift() * kap : 0
            let pk: Double = st.lPerspK(), sw: Double = 1 - 2 * st.zwSwapK(), cw: Double = st.camW
            func sPf(_ w: Double) -> Double { pk > 0 ? 1 + (cw / max(0.6, cw - w * kap * sw) - 1) * pk : 1 }
            func env(_ nrm: SIMD3<Double>) -> (SIMD3<Double>, SIMD4<Double>) {
                let g: SIMD3<Double> = Mt * nrm, gl: Double = simd_length(g), tn: Double = simd_dot(Tw, nrm), dn: Double = simd_dot(dirW, nrm) * sh
                func val(_ th: Double) -> Double { let w = R * sin(th); return sPf(w) * (w * tn + R * cos(th) * gl) + w * dn }
                let NS = 24
                var bi = 0, bv = -Double.infinity
                for i in 0...NS { let v = val(-Double.pi / 2 + Double.pi * Double(i) / Double(NS)); if v > bv { bv = v; bi = i } }
                var lo: Double = -Double.pi / 2 + Double.pi * Double(max(0, bi - 1)) / Double(NS), hi: Double = -Double.pi / 2 + Double.pi * Double(min(NS, bi + 1)) / Double(NS)
                let gr = 0.6180339887498949
                var x1 = hi - gr * (hi - lo), x2 = lo + gr * (hi - lo)
                var f1 = val(x1), f2 = val(x2)
                for _ in 0..<14 {                                        // 黄金分割で いちばん外の殻（角度 th：w ＝ R sin th）へ
                    if f1 < f2 { lo = x1; x1 = x2; f1 = f2; x2 = lo + gr * (hi - lo); f2 = val(x2) }
                    else { hi = x2; x2 = x1; f2 = f1; x1 = hi - gr * (hi - lo); f1 = val(x1) }
                }
                let th = (lo + hi) / 2, w = R * sin(th), rho = R * cos(th)
                let uh: SIMD3<Double> = gl > 1e-9 ? g / gl : SIMD3<Double>()
                let e0: SIMD3<Double> = Tw * w + Mm * uh * rho
                let pos: SIMD3<Double> = e0 * sPf(w) + dirW * (w * sh)
                return (pos, SIMD4<Double>(uh.x * cos(th), uh.y * cos(th), uh.z * cos(th), sin(th)))
            }
            var grid: [HLVert] = []; grid.reserveCapacity((LA + 1) * (LO + 1))
            for i in 0...LA { for j in 0...LO {
                let q = sp(i, j)
                if p3s {
                    let (pos, bd) = env(q)
                    smGrid.append(pos)
                    grid.append(HLVert(p: SIMD4(SIMD3<Float>(pos), 1), n: SIMD4(SIMD3<Float>(q), 0), c: SIMD4(Self.smoothCol(bd) * 0.8, Self.smBallA)))
                } else {
                    grid.append(HLVert(p: SIMD4(SIMD3<Float>(M * q * R), 1), n: SIMD4(SIMD3<Float>(M * q), 0), c: SIMD4(Self.smoothCol(SIMD4<Double>(q.x, q.y, q.z * sn, q.z * cs)) * 0.8, Self.smBallA)))
                }
            } }
            func gv(_ i: Int, _ j: Int) -> HLVert { grid[i * (LO + 1) + j] }
            for i in 0..<LA { for j in 0..<LO { glass.append(gv(i, j)); glass.append(gv(i + 1, j)); glass.append(gv(i + 1, j + 1)); glass.append(gv(i, j)); glass.append(gv(i + 1, j + 1)); glass.append(gv(i, j + 1)) } }
            smGlassEnd = glass.count                                     // 少し透ける玉（中の軸・奥の面が見える）
            if !st.axes { addLine(M * SIMD3(0, 0, -R * 1.25), M * SIMD3(0, 0, R * 1.25), SIMD4(0.38, 0.65, 0.98, 0.55)) }
            return
        }
        /// 投影（新）・輪郭の輪：S³ の中の 2 次元の球面（中心 C4、半径 r、回したあとの 3 本の向き U1・U2・U3 で張る）を、
        ///   捨てる軸の向きから写した影。輪は影の輪郭（捨てる向きに直角な大円）。緯度の殻も経度の面も同じ作り（経度の面は中心が原点なのでずれない）
        ///   ずれ（演出）：捨てる向きの成分を、右の超球でその軸が向いている向きへ 0.35 倍。手前ほど明るく。真ん中の大円は動かない
        func p3Ring(_ C4: SIMD4<Double>, _ U1: SIMD4<Double>, _ U2: SIMD4<Double>, _ U3: SIMD4<Double>, _ r: Double, _ Rk: Double, _ col: SIMD3<Float>) {
            let (_, _, hh) = f3()
            func xyz(_ v: SIMD4<Double>) -> SIMD3<Double> { SIMD3(v.x, v.y, v.z) }
            func Uu(_ u: SIMD3<Double>) -> SIMD4<Double> { U1 * u.x + U2 * u.y + U3 * u.z }
            var g = SIMD3<Double>(simd_dot(hh, xyz(U1)), simd_dot(hh, xyz(U2)), simd_dot(hh, xyz(U3)))
            g = simd_length(g) < 1e-6 ? SIMD3<Double>(0, 0, 1) : simd_normalize(g)
            var p = simd_cross(g, SIMD3<Double>(1, 0, 0)); if simd_length(p) < 1e-6 { p = simd_cross(g, SIMD3<Double>(0, 1, 0)) }
            p = simd_normalize(p); let q = simd_cross(g, p)
            let hid = simd_dot(hh, xyz(C4)), dirW = hint3Dir()
            let sP = leftPerspS(hid)                                    // 潰した時の遠近（玉ねぎ）：捨てた軸の向きの深さ hid で、殻の影ごと大きく・小さく
            let cen = toL3(C4) * sP + dirW * (hid * hintShift())
            var E1 = toL3(Uu(p)) * r, E2 = toL3(Uu(q)) * r
            if lzw == 8 {                                               // 輪郭：影（パンケーキ＝だ円体 cen ＋ A·u）を正面から見た外側の線。0° でだ円、90° で正円
                let A = simd_double3x3(columns: (toL3(U1) * r, toL3(U2) * r, toL3(U3) * r))
                let Ar = A + matrix_identity_double3x3 * (r * 1e-4)
                let qv = simd_normalize(Ar.inverse * leftEye())          // 左の目から見た輪郭
                var s1 = SIMD3<Double>(1, 0, 0) - qv * qv.x; if simd_length(s1) < 1e-6 { s1 = SIMD3<Double>(0, 1, 0) - qv * qv.y }
                s1 = simd_normalize(s1); let s2 = simd_cross(qv, s1)
                E1 = A * s1; E2 = A * s2
            }
            E1 *= sP; E2 *= sP
            let litD: Double = simd_dot(dirW, leftEye()) * hid / max(Rk, 1e-9); let lit = Float(0.72 + 0.28 * max(-1, min(1, litD)))   // 手前ほど明るく
            rings.append(HLRing(a: SIMD4(SIMD3<Float>(E1), -100), c: SIMD4(col * lit, 1), b: SIMD4(SIMD3<Float>(cen), 0), d: SIMD4(SIMD3<Float>(E2), Float(tube))))
        }
        func merRings() {                                               // 経度（β）：右の経度面と同じ数だけ、z の両極を通る大きな輪を扇のように（地球儀の経線）
            let K = n, fl = shellFams(left: true)                         // 右の経度面と同じ数（＝層数）。4 方向・軸の色は x・y の両極を通る輪も（殻の輪と同じ 3 組）
            if st.p3 {
                // 投影（新）・輪郭：右の経度面（a・z・w で張る大きな球面。4 方向・軸の色は軸 k と w を入れかえた組も）を、緯度の殻と同じく 4D で回して影の輪郭に。
                //   回していない時は今までの経線の輪と同じ（z を捨てると、a の向きの縦の大円）
                for (fk, list) in fl {
                    let pal = list.map { $0.col }
                    func sw(_ v0: SIMD4<Double>) -> SIMD4<Double> { var v = v0; if fk != 3 { let t = v[fk]; v[fk] = v[3]; v[3] = t }; return v }
                    for k in 0..<K {
                        let ph0 = Double(k) / Double(K) * .pi, a = SIMD4<Double>(cos(ph0), sin(ph0), 0, 0)
                        let U1 = st.rot4(sw(a)), U2 = st.rot4(sw(SIMD4<Double>(0, 0, 1, 0))), U3 = st.rot4(sw(SIMD4<Double>(0, 0, 0, 1)))
                        p3Ring(SIMD4<Double>(0, 0, 0, 0), U1, U2, U3, R, R, pal[k * max(0, pal.count - 1) / max(1, K - 1)])
                    }
                }
                return
            }
            for (fk, list) in fl {
                let pal = list.map { $0.col }, ax = Double(fk == 3 ? 0 : fk == 0 ? 1 : 2)   // シェーダー：a.w ＝ 3 ＋ 4 × 軸（0 z・1 x・2 y）＋ 回す角
                for k in 0..<K { rings.append(HLRing(a: SIMD4(Float(R), 0, Float(tube), Float(3 + 4 * ax + Double(k) / Double(K) * .pi)), c: SIMD4(pal[k * max(0, pal.count - 1) / max(1, K - 1)], 1))) }
            }
        }
        if lzw == 5 {                                                    // 4D 変身：ふだんは 3D の球（x・y・w）、⇧ の間は右の超球と同じ見え方へ変身。輪は球殻の輪郭（2.5 次元）
            for (r, w, col) in shellFams(left: true, pick: true)[0].list {
                let Cm: SIMD4<Double> = st.rot4(SIMD4<Double>(0, 0, 0, w / R)), fz: Double = self.d5F(Cm)
                let cBase: SIMD3<Double> = self.d5(Cm), sC: Double = R * fz, sR: Double = r * fz
                let C: SIMD3<Double> = cBase * sC
                func col4(_ i: Int) -> SIMD3<Double> { var e = SIMD4<Double>(0, 0, 0, 0); e[i] = 1; let v: SIMD3<Double> = self.d5(st.rot4(e)); return v * sR }
                let Am = simd_double3x3(columns: (col4(0), col4(1), col4(2)))
                let Ar = Am + matrix_identity_double3x3 * (r * 1e-4)          // つぶれきった時のため
                let qv = simd_normalize(Ar.inverse * self.leftEye())   // 左の目から見た輪郭：u が A⁻¹·v に直角な所
                var p1 = SIMD3<Double>(1, 0, 0) - qv * qv.x; if simd_length(p1) < 1e-6 { p1 = SIMD3<Double>(0, 1, 0) - qv * qv.y }
                p1 = simd_normalize(p1); let p2 = simd_cross(qv, p1)
                let E1 = Am * p1, E2 = Am * p2
                let lit = Float(min(1.25, max(0.5, pow(fz, 1.5))))             // 4D で手前ほど明るく（変身中）
                rings.append(HLRing(a: SIMD4(SIMD3<Float>(E1), -100), c: SIMD4(col * lit, 1), b: SIMD4(SIMD3<Float>(C), 0), d: SIMD4(SIMD3<Float>(E2), Float(tube))))
            }
            return
        }
        if cm == 5 {                                                     // 正 120 胞体のなかま：球面の正十二面体（五角形 12 枚）。色は高さ z（＝w の代わり）で殻と同じ虹
            let wl = shellFams(left: true)[0].list
            func colAt(_ z: Double) -> SIMD3<Float> { wl.min { abs($0.w - z * R) < abs($1.w - z * R) }?.col ?? SIMD3(1, 1, 1) }
            // 投影（新）・輪郭：正十二面体を S³ の w ＝ 0 の大きな球面に乗せて、4D で回してから写す（輪・跡と同じ p3Place）。ふだんは 3D の球のまま
            let p3 = st.p3
            func P(_ q: SIMD3<Double>) -> SIMD3<Double> { p3 ? p3Place(SIMD4<Double>(q.x, q.y, q.z, 0)) * R : M * (q * R) }
            func Nrm(_ q: SIMD3<Double>) -> SIMD3<Double> {
                if !p3 { return M * q }
                let v = P(q); return simd_length(v) < 1e-9 ? SIMD3<Double>(0, 0, 1) : simd_normalize(v)
            }
            if p3 {                                                      // その大きな球面の影のふち（輪郭の時は、これで外側を円にもどす）
                let ex = SIMD4<Double>(1, 0, 0, 0), ey = SIMD4<Double>(0, 1, 0, 0), ez = SIMD4<Double>(0, 0, 1, 0)
                p3Ring(.zero, st.rot4(ex), st.rot4(ey), st.rot4(ez), R, R, SIMD3<Float>(0.45, 0.5, 0.6))
                p3GlassStart = glass.count
            }
            for pg in Self.pentagons(dodecaArcs()) {                   // 面：うっすら色のついたガラス（球の上にそって 5 つの三角を細かく）
                let C = simd_normalize(pg.reduce(SIMD3<Double>(repeating: 0), +)), col = SIMD4(colAt(C.z), 0.16)
                for k in 0..<5 {
                    let A = pg[k], B = pg[(k + 1) % 5], N = 4
                    func pt(_ i: Int, _ j: Int) -> SIMD3<Double> { simd_normalize(C * (1 - Double(i + j) / Double(N)) + A * (Double(i) / Double(N)) + B * (Double(j) / Double(N))) }
                    for i in 0..<N { for j in 0..<(N - i) {
                        var tri = [pt(i, j), pt(i + 1, j), pt(i, j + 1)]
                        if i + j + 1 < N { tri += [pt(i + 1, j), pt(i + 1, j + 1), pt(i, j + 1)] }
                        for q in tri { glass.append(HLVert(p: SIMD4(SIMD3<Float>(P(q)), 1), n: SIMD4(SIMD3<Float>(Nrm(q)), 0), c: col)) }
                    } }
                }
            }
            if p3 { p3GlassEnd = glass.count }
            for (a, b) in dodecaArcs() {
                var prev = a
                for s in 1...12 {
                    let fs: Double = Double(s), qa: SIMD3<Double> = a * (1 - fs / 12), qb: SIMD3<Double> = b * fs / 12
                    let q = simd_normalize(qa + qb), c = colAt((prev.z + q.z) / 2)
                    let pa: SIMD3<Double> = P(prev), pb: SIMD3<Double> = P(q)
                    addRotLine(pa, pb, SIMD4(simd_mix(c, SIMD3(repeating: 1), SIMD3(repeating: 0.35)), 1))
                    rotGlow.append(HLVert(p: SIMD4(SIMD3<Float>(pa), 1), n: .zero, c: SIMD4(c, 0.28))); rotGlow.append(HLVert(p: SIMD4(SIMD3<Float>(pb), 1), n: .zero, c: SIMD4(c, 0.28)))
                    prev = q
                }
            }
            let eq = (0...96).map { k -> SIMD3<Double> in let a = Double(k) / 96 * 2 * .pi; return SIMD3(cos(a), sin(a), 0) }
            if p3 { coneLineStart = lines.count }                       // 赤道の線も、輪郭の時は輪と同じ変形を（円錐の線と同じ範囲の仕組み）
            for k in 0..<96 { addLine(P(eq[k]), P(eq[k + 1]), SIMD4(0.58, 0.64, 0.72, 0.18)) }
            if p3 { coneLineEnd = lines.count }
            if !st.axes && !p3 { addLine(M * SIMD3(0, 0, -R * 1.25), M * SIMD3(0, 0, R * 1.25), SIMD4(0.38, 0.65, 0.98, 0.55)) }
            return
        }
        if cm == 1 || cm == 3 {                                          // 経度だけ・円錐だけ
            if cm == 1 { merRings() }
            if cm == 3 {                                                 // 円錐：w を消して xyz に映した形（とんがり帽子）。ふちの輪と、中心からふちへの線で。色は右の円錐と同じ
                func hsl(_ h: Double, _ s: Double, _ l: Double) -> SIMD3<Float> {
                    let c = (1 - abs(2 * l - 1)) * s, hp = (h - floor(h)) * 6, x = c * (1 - abs(hp.truncatingRemainder(dividingBy: 2) - 1)), m = l - c / 2
                    let (r, g, b): (Double, Double, Double) = hp < 1 ? (c, x, 0) : hp < 2 ? (x, c, 0) : hp < 3 ? (0, c, x) : hp < 4 ? (0, x, c) : hp < 5 ? (x, 0, c) : (c, 0, x)
                    return SIMD3<Float>(Float(r + m), Float(g + m), Float(b + m))
                }
                if st.p3 {
                    // 投影（新）・輪郭：円錐の面は「アナからカタへの経線の半分」を 1 周ならべた面。ふちの円（w ＝ 0 の球面の上の小さな円）と、
                    //   経線の半分 8 本を、歩いた跡と同じ写し方（p3Place）で点ごとに写す。θ ＝ 90° の 1 枚は z ＝ 0 の大きな球面なので経度と同じ輪（p3Ring）
                    let ew = SIMD4<Double>(0, 0, 0, 1)
                    coneLineStart = lines.count
                    for j in 0..<n {
                        let tc = Double(j + 1) * .pi / Double(n + 1), s0 = sin(tc), c0 = cos(tc), col = hsl(0.12 + 0.6 * Double(j) / Double(n), 0.7, 0.62)
                        if abs(c0) < 1e-9 {
                            p3Ring(SIMD4<Double>(0, 0, 0, 0), st.rot4(SIMD4<Double>(1, 0, 0, 0)), st.rot4(SIMD4<Double>(0, 1, 0, 0)), st.rot4(ew), R, R, col)
                            continue
                        }
                        // ふちの円：w ＝ 0 なのでずれがなく、写し方は線形 → 影はだ円（中心と 2 本の半径の向き）。輪郭の外側を円にもどす時もいっしょに
                        let cen = p3Place(SIMD4<Double>(0, 0, c0, 0)) * R, E1 = p3Place(SIMD4<Double>(s0, 0, 0, 0)) * R, E2 = p3Place(SIMD4<Double>(0, s0, 0, 0)) * R
                        rings.append(HLRing(a: SIMD4(SIMD3<Float>(E1), -100), c: SIMD4(col, 1), b: SIMD4(SIMD3<Float>(cen), 0), d: SIMD4(SIMD3<Float>(E2), Float(tube))))
                        for q in 0..<8 {                                   // 経線の半分：アナ → ふちの円 → カタ
                            let f = Double(q) / 8 * 2 * .pi, dir = SIMD4<Double>(s0 * cos(f), s0 * sin(f), c0, 0)
                            var prev = p3Place(ew) * R
                            for i in 1...48 {
                                let ch = Double(i) / 48 * .pi, cur = p3Place(cosSin(ew, dir, ch)) * R
                                addLine(prev, cur, SIMD4(col, 0.55)); prev = cur
                            }
                        }
                    }
                    coneLineEnd = lines.count
                } else {
                for j in 0..<n {
                    let tc = Double(j + 1) * .pi / Double(n + 1), rho = R * sin(tc), h = R * cos(tc), col = hsl(0.12 + 0.6 * Double(j) / Double(n), 0.7, 0.62)
                    rings.append(HLRing(a: SIMD4(Float(rho), Float(h), Float(tube), 0), c: SIMD4(col, 1)))
                    for q in 0..<8 { let f = Double(q) / 8 * 2 * .pi; addRotLine(SIMD3(0, 0, 0), M * SIMD3(rho * cos(f), rho * sin(f), h), SIMD4(col, 0.5)) }
                }
                }
            }
            let eq = (0...96).map { k -> SIMD3<Double> in let a = Double(k) / 96 * 2 * .pi; return SIMD3(R * cos(a), R * sin(a), 0) }
            for k in 0..<96 { addLine(M * eq[k], M * eq[k + 1], SIMD4(0.58, 0.64, 0.72, 0.18)) }
            if !st.axes { addLine(M * SIMD3(0, 0, -R * 1.25), M * SIMD3(0, 0, R * 1.25), SIMD4(0.38, 0.65, 0.98, 0.55)) }
            return
        }
        for (k, list) in shellFams(left: true, pick: true) where k != 3 {          // x・y の軸のまわりの輪（Z-W は w の組だけに効かせる）
            for (r, w, col) in list { rings.append(HLRing(a: SIMD4(Float(r), Float(w), Float(tube), k == 0 ? 1 : 2), c: SIMD4(col, 1))) }
        }
        let wList = shellFams(left: true, pick: true)[0].list
        if lzw == 4 || lzw == 6 {                                        // 矢印の傾き：輪の束と同じ向き（目に合わせて 0 へ）
            let k = st.zwEyeNow(), th = atan2(sn, cs)
            zwArrowT = (lzw == 6 ? (st.zwAxis == 2 ? -st.zwSign : st.zwSign) * th : st.zwAxis == 2 ? -th : th) * k   // 両方（新）は z を出す向きの ± で回る向きも変わる
            if lzw == 4 {                                                // z(w) の矢印：輪の束の軸と同じ傾き。90° をこえて回した時は、戻ると下向き（w の＋の層が下にあるので）
                let tw = st.zwBack != 0 ? atan2(k * sn, cs) : atan2(cos((1 - k) * .pi / 2) * sn, cs)   // つぶす：z の分だけ縮む（−k·sin, cos）。断面：輪と同じ式
                zwWArrowT = st.zwAxis == 2 ? -tw : tw
            } else { zwWArrowT = zwArrowT }
        } else { zwArrowT = 0; zwWArrowT = 0 }
        for (r, w, col) in wList {
            // 影（投影。ウェブ版の leftZW 'shadow'・'both'）：層（半径 r の球面）を z の向きから写した影＝平たい回転楕円体
            //   （中心の高さ w·cos、横の半径 r、厚み r·|sin|）。網目で薄く。影だけの時（1）は輪も消えず、影の赤道（高さ w·cos・半径 r）に
            if (lzw == 1 || lzw == 2) && abs(sn) > 1e-3 {
                let a: Float = lzw == 2 ? 0.32 : 0.55, c4 = SIMD4(col * 1.25, a), th = abs(sn) * r   // 左は 2 倍に描いて縮めるので、細い線はウェブ版（0.16・0.28）の倍くらいの濃さで
                func ep(_ i: Int, _ j: Int) -> SIMD3<Double> {
                    let t = Double(i) / 14 * .pi, f = Double(j) / 32 * 2 * .pi
                    return SIMD3(r * sin(t) * cos(f), r * sin(t) * sin(f), w * cs + th * cos(t))
                }
                for i in 1..<14 { for j in 0..<32 { addLine(ep(i, j), ep(i, j + 1), c4) } }   // 緯線
                for j in 0..<32 { for i in 0..<14 { addLine(ep(i, j), ep(i + 1, j), c4) } }   // 経線
            }
            if lzw == 7 {                                               // 軸入れかえ：球殻（体の w＝一定の球面）を 4D で回し、今の組の切る面（見えない軸＝0）で切った円
                let (_, _, fh) = axFrame()
                func xyz(_ v: SIMD4<Double>) -> SIMD3<Double> { SIMD3(v.x, v.y, v.z) }
                let C4 = st.rot4(SIMD4<Double>(0, 0, 0, w))
                let Ux = st.rot4(SIMD4<Double>(1, 0, 0, 0)), Uy = st.rot4(SIMD4<Double>(0, 1, 0, 0)), Uz = st.rot4(SIMD4<Double>(0, 0, 1, 0))
                func Uu(_ u: SIMD3<Double>) -> SIMD4<Double> { Ux * u.x + Uy * u.y + Uz * u.z }
                let g = SIMD3<Double>(simd_dot(fh, xyz(Ux)), simd_dot(fh, xyz(Uy)), simd_dot(fh, xyz(Uz))), gl = simd_length(g), ch = simd_dot(fh, xyz(C4))
                var t = 0.0, gh = SIMD3<Double>(0, 0, 1)
                if gl < 1e-6 { guard abs(ch) < 1e-6 else { continue } }    // 球殻が切る面と平行：重なる時だけ（大円を 1 本）
                else { gh = g / gl; t = -ch / (r * gl); guard abs(t) <= 1 else { continue } }
                var p = simd_cross(gh, SIMD3<Double>(1, 0, 0)); if simd_length(p) < 1e-6 { p = simd_cross(gh, SIMD3<Double>(0, 1, 0)) }
                p = simd_normalize(p); let q = simd_cross(gh, p), sr = r * (max(0, 1 - t * t)).squareRoot()
                let cen = axToL(C4 + Uu(gh) * (r * t)), E1 = axToL(Uu(p)) * sr, E2 = axToL(Uu(q)) * sr
                rings.append(HLRing(a: SIMD4(SIMD3<Float>(E1), -100), c: SIMD4(col, 1), b: SIMD4(SIMD3<Float>(cen), 0), d: SIMD4(SIMD3<Float>(E2), Float(tube))))
                continue
            }
            if lzw == 3 || lzw == 8 {                                   // 投影（新）・輪郭：球殻（中心 (0,0,0,w)、x・y・z で張る半径 r の球面）を 4D で回して影の輪郭に（p3Ring）
                let C4 = st.rot4(SIMD4<Double>(0, 0, 0, w))
                let Ux = st.rot4(SIMD4<Double>(1, 0, 0, 0)), Uy = st.rot4(SIMD4<Double>(0, 1, 0, 0)), Uz = st.rot4(SIMD4<Double>(0, 0, 1, 0))
                p3Ring(C4, Ux, Uy, Uz, r, (r * r + w * w).squareRoot(), col)
                continue
            }
            if lzw == 6 {                                               // 両方（新）：主役は内側へ入りこむ輪（影の赤道・太い光沢）、脇役は表面の輪（断面・細いわく）。同じ層どうしを細い線でつなぐ
                let Rk = (r * r + w * w).squareRoot(), hs = w * cs, sink = max(0, 1 - (r * r + hs * hs).squareRoot() / max(Rk, 1e-9))   // 内側への入りこみ（0 表面）
                let br = st.zwSink == 1 ? 1.0 : 1 - 0.6 * min(1, sink / 0.4)                    // 暗く：入りこんだ深さで
                //   ⇧ を押している間（目 k）は Z-W の世界線：y の所に z が入った x・z・w の世界。Z-W 回転は輪の束がかたまりのまま x 軸のまわりに傾き、
                //   中心は大円（0, −w·sinθ, w·cosθ）をえがく。離すと k ＝ 0 のつぶれた形（影の赤道：高さ w·cosθ、大きさ r）へ。左の球の傾きはそのまま
                let k = st.zwEyeNow(), th = atan2(sn, cs)
                //   z は x・y の面の中の向き u（角度 zwU。⇧ を押した時、右の超球の z と画面で同じ向き）に出す。束は u⊥ のまわりにかたまりのまま回り、
                //   中心は u に −w·sinθ、縦に w·cosθ（大円）。k ＝ 0 では影の赤道（水平な輪）
                let (uu, uh, vv) = sinkFrame6(k), ew = SIMD3<Double>(0, 0, 1)   // uu：z の向き（k ＝ 1 で右の z そのもの）、uh：その水平の向き、vv：uh⊥
                let tt = th * k
                let cMain = uu * (-w * sn * k) + ew * (w * cs)
                let e1 = vv * r, e2 = (uu * cos(tt) + ew * sin(tt)) * r
                let brk = Float(br + (1 - br) * k)
                rings.append(HLRing(a: SIMD4(SIMD3<Float>(e1), -100), c: SIMD4(col * brk, 1), b: SIMD4(SIMD3<Float>(cMain), st.zwSink == 0 ? 0 : Float(Rk)), d: SIMD4(SIMD3<Float>(e2), Float(tube))))   // 主役：球殻の赤道（束ごと傾く）
                // 脇役：断面の輪（z′＝0 の切り口。表面に乗る。切り口から外れると消える）
                guard k < 0.5 else { continue }                          // ふくらんでいる間は、わく・つなぐ線は出さない
                guard abs(cs) > 1e-3 || abs(w) < 1e-9 else { continue }
                let hc = abs(w) < 1e-9 ? 0 : w / cs
                guard abs(hc) <= Rk + 1e-6 else { continue }
                let rc = (max(0, Rk * Rk - hc * hc)).squareRoot()
                leftRings.append((rc, hc, col))
                rings.append(HLRing(a: SIMD4(Float(rc), Float(hc), Float(tube * 0.4), 0), c: SIMD4(col * 0.6, 1)))
                if abs(hc - hs) > 1e-4 || abs(rc - r) > 1e-4 {          // つなぐ線：表面の輪から内側の輪へ（4 本）
                    for k in 0..<4 { let f = Double(k) * .pi / 2 + .pi / 4; let dd = SIMD3<Double>(cos(f), sin(f), 0); addLine(SIMD3(rc * cos(f), rc * sin(f), hc), cMain + e1 * simd_dot(dd, vv) + e2 * simd_dot(dd, uh), SIMD4(col, 0.55)) }
                }
                continue
            }
            if lzw == 4 {                                               // 投影（回転）：輪は元の大きさ・高さのまま、束ごと Z-W の角だけ傾ける（中心は y に −w·sin、z(w) に w·cos ＝ 右の球殻の中心と同じ数）
                //   切る面：x と w′ を含み、y と z′ の間で回る 3 次元の面（目 1 で y＝0、目 0 で z′＝0）。殻 w＝一定 との交わりは円で、
                //   その面の上では、中心が原点から h（法線 n の向き）、半径 √(R² − h²)。n ＝（y の所：−cosα·sinθ、z(w)：cosθ）
                if st.zwBack == 2 {                                     // 試作「超球の輪郭」：つぶす戻りを本物の正射影に。層（半径 r の球面）の影＝だ円体の、見えている外側の線
                    //   目 k の写し方：残る軸 → eK、z を出す所 es → k·z ＋ √(1−k²)·（入れかえた軸）、縦 → w（直交する 4D の正射影なので、全体の影はいつも半径 R の球）
                    //   層 w′＝c の点：（a, b, z′）、|・| ＝ r。z ＝ cosθ·z′ − sinθ·c、w ＝ sinθ·z′ ＋ cosθ·c
                    let k = st.zwEyeNow(), kap = (max(0, 1 - k * k)).squareRoot(), byX = st.zwAxis == 2, ps = st.zwPsi
                    let es = byX ? SIMD3<Double>(1, 0, 0) : SIMD3<Double>(-sin(ps), cos(ps), 0)
                    let eK = byX ? SIMD3<Double>(0, 1, 0) : SIMD3<Double>(cos(ps), sin(ps), 0), ev = SIMD3<Double>(0, 0, 1)
                    let ca = eK, cb = es * kap, cz = es * (k * cs) + ev * sn                 // 列：a・b・z′ の行き先
                    let cen = es * (-k * w * sn) + ev * (w * cs)
                    let v = simd_normalize(leftRot().transpose * leftEye())                    // 左の目の向き（球の体の向きで）
                    //   輪郭：u·m ＝ 0（m ＝ L⁻¹v）。逆行列の代わりに余因子（平たい時もこわれない）
                    var m = SIMD3<Double>(simd_dot(simd_cross(cb, cz), v), simd_dot(simd_cross(cz, ca), v), simd_dot(simd_cross(ca, cb), v))
                    if simd_length(m) < 1e-9 {                                                 // 平たい影を真横から：平たい向き（いちばん短い列）
                        let ls = [simd_length(ca), simd_length(cb), simd_length(cz)], i = ls.firstIndex(of: ls.min()!)!
                        m = i == 0 ? SIMD3(1, 0, 0) : i == 1 ? SIMD3(0, 1, 0) : SIMD3(0, 0, 1)
                    }
                    m = simd_normalize(m)
                    var p1 = simd_cross(m, SIMD3<Double>(1, 0, 0)); if simd_length(p1) < 1e-6 { p1 = simd_cross(m, SIMD3<Double>(0, 1, 0)) }
                    p1 = simd_normalize(p1); let p2 = simd_cross(m, p1)
                    let L = simd_double3x3(columns: (ca, cb, cz))
                    let E1 = L * p1 * r, E2 = L * p2 * r
                    rings.append(HLRing(a: SIMD4(SIMD3<Float>(E1), -100), c: SIMD4(col, 1), b: SIMD4(SIMD3<Float>(cen), 0), d: SIMD4(SIMD3<Float>(E2), Float(tube))))
                    continue
                }
                if st.zwBack == 1 {                                     // つぶす戻り：目 1（束ごと傾いた輪）から目 0（影の赤道：水平な輪、高さ w·cosθ）へ。
                    //   高さ w·cosθ はそのまま、借りた向きのずれ −w·sinθ と傾き θ だけを目に合わせて 0 へ（輪は本当の大きさ r のまま）
                    let k = st.zwEyeNow(), byX = st.zwAxis == 2
                    let tk = atan2(k * sn, cs)                  // 軸の向き（−k·sinθ, cosθ）：z の分だけ縮む。90° をこえた時は下向きのまま戻る（中心の線と同じ向き）
                    var t = byX ? -tk : tk; t -= 2 * .pi * floor(t / (2 * .pi))
                    let off = -w * sn * k, ps = st.zwPsi
                    let ctr = byX ? SIMD4<Float>(Float(off), 0, Float(w * cs), 0) : SIMD4<Float>(Float(-off * sin(ps)), Float(off * cos(ps)), Float(w * cs), 0)   // y の所のずれを、z を出す向きへ回す
                    rings.append(HLRing(a: SIMD4(Float(r), 0, Float(tube), Float((byX ? -11 : -1) - t)), c: SIMD4(col, 1), b: ctr, d: SIMD4(byX ? 0 : Float(ps), 0, 0, 0)))
                    continue
                }
                let al = (1 - st.zwEyeNow()) * .pi / 2, nu = -cos(al) * sn, nw = cs, nl = (nu * nu + nw * nw).squareRoot(), Rk = (r * r + w * w).squareRoot()
                guard nl > 1e-6 else { continue }
                let hh = w / nl; guard abs(hh) <= Rk + 1e-9 else { continue }
                //   y を置きかえる時は x 軸のまわりに（中心の y ＝ h·nu／|n|）、x を置きかえる時は y 軸のまわりに（中心の x ＝ h·nu／|n|）傾ける
                let byX = st.zwAxis == 2
                var t = byX ? atan2(nu, nw) : atan2(-nu, nw); t -= 2 * .pi * floor(t / (2 * .pi))
                rings.append(HLRing(a: SIMD4(Float((max(0, Rk * Rk - hh * hh)).squareRoot()), Float(hh), Float(tube), Float((byX ? -11 : -1) - t)), c: SIMD4(col, 1), d: SIMD4(byX ? 0 : Float(st.zwPsi), 0, 0, 0)))   // d.x：傾けたあと z(w) のまわりに回す角（z を出す向きへ）
                continue
            }
            // 輪：断面（0・2）は z′＝0 で切った円。高さ w の層は h ＝ w／cos(Z-W) の所の円（半径 √(R² − h²)）。超球からはみ出すと消える。影（1）は影の赤道
            var rho = r, h = w, lit: Float = 1
            if lzw == 1 { h = w * cs }                                  // 影：影の赤道（右の球殻の奥行き w′ の高さ）
            else if abs(st.zw) > 1e-6 {
                guard abs(cs) > 1e-3 || abs(w) < 1e-9 else { continue }
                h = abs(w) < 1e-9 ? 0 : w / cs
                guard abs(h) <= R + 1e-6 else { continue }
                rho = (max(0, R * R - h * h)).squareRoot()
            }
            leftRings.append((rho, h, col))
            rings.append(HLRing(a: SIMD4(Float(rho), Float(h), Float(tube), 0), c: SIMD4(col * lit, 1)))   // 細い管（トーラス）は GPU で組み立てる
        }
        // 球の輪郭（うすい円）と、z 軸（4 次元目の w と対応する軸）
        let eq = (0...96).map { k -> SIMD3<Double> in let a = Double(k) / 96 * 2 * .pi; return SIMD3(R * cos(a), R * sin(a), 0) }
        for k in 0..<96 { addLine(M * eq[k], M * eq[k + 1], SIMD4(0.58, 0.64, 0.72, 0.18)) }
        if !st.axes { addLine(M * SIMD3(0, 0, -R * 1.25), M * SIMD3(0, 0, R * 1.25), SIMD4(0.38, 0.65, 0.98, 0.55)) }   // 座標軸を出す時は、毎コマ drawAxes で
        if lzw == 4 && abs(sn) > 1e-3 {                                  // 投影（回転）：傾いた輪の束の軸（体の w の向き）を点線で
            let al = (1 - st.zwEyeNow()) * .pi / 2, nu = -cos(al) * sn, nl = max(1e-9, (nu * nu + cs * cs).squareRoot())
            var d = st.zwAxis == 2 ? SIMD3<Double>(nu / nl, 0, cs / nl) : SIMD3<Double>(0, nu / nl, cs / nl)
            if st.zwBack != 0 {                                          // つぶす戻り：軸の傾きも目に合わせて（目 0 で縦）
                let t = atan2(st.zwEyeNow() * sn, cs)                  // 輪と同じ：z の分だけ縮む向き
                d = st.zwAxis == 2 ? SIMD3<Double>(-sin(t), 0, cos(t)) : SIMD3<Double>(0, -sin(t), cos(t))
            }
            if st.zwAxis != 2 { let ps = st.zwPsi; d = SIMD3<Double>(-d.y * sin(ps), d.y * cos(ps), d.z) }   // z を出す向きへ（輪と同じだけ z(w) のまわりに）
            let K = 24
            for k in stride(from: 0, to: K, by: 2) { let a = -1.25 + 2.5 * Double(k) / Double(K), b = -1.25 + 2.5 * Double(k + 1) / Double(K); addLine(d * (a * R), d * (b * R), SIMD4(0.78, 0.6, 1.0, 0.85)) }
        }
        if cm == 2 || cm == 4 { merRings() }                             // 両方・全部：緯度の輪に経線の輪を重ねる（地球儀の格子）
    }
    /// うすいガラスの球（半径 R）：超球の影の輪郭。どの向きから見ても正円
    func addGlassBall(_ R: Double) {
        let LA = 20, LO = 40, gc = SIMD4<Float>(0.55, 0.75, 1.0, 0.07)
        func sp(_ i: Int, _ j: Int) -> SIMD3<Double> { let t = Double(i) / Double(LA) * .pi, f = Double(j) / Double(LO) * 2 * .pi; return SIMD3(sin(t) * cos(f), sin(t) * sin(f), cos(t)) }
        for i in 0..<LA { for j in 0..<LO {
            for q in [sp(i, j), sp(i + 1, j), sp(i + 1, j + 1), sp(i, j), sp(i + 1, j + 1), sp(i, j + 1)] { glass.append(HLVert(p: SIMD4(SIMD3<Float>(q * R), 1), n: SIMD4(SIMD3<Float>(q), 0), c: gc)) }
        } }
    }
    func addRotLine(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD4<Float>) {   // 左の球と一緒に回る線
        rotLines.append(HLVert(p: SIMD4(SIMD3<Float>(a), 1), n: .zero, c: c)); rotLines.append(HLVert(p: SIMD4(SIMD3<Float>(b), 1), n: .zero, c: c))
    }
    func addLine(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD4<Float>) {
        lines.append(HLVert(p: SIMD4(SIMD3<Float>(a), 1), n: .zero, c: c)); lines.append(HLVert(p: SIMD4(SIMD3<Float>(b), 1), n: .zero, c: c))
    }

    // ---- 右：球殻の超球（4D → 3D）----
    /// 4D の回転（ウェブ版の mkSteps と同じ順）：Z-W → X-Y（面内）→ Y-W（前後）→ X-W（左右、向きは逆）
    /// 地図の構図（全体像だけの向き）：ダイブの間、w 軸を縦にして球層を水平に見せる（玉の重なりは上の地図の役目）
    var ovFxNow = -1, ovOnionK = 0.0, ovPolyK = 0.0, ovSpinK = 0.0, ovFxSeed: Float = 0   // W 消失地図の演出：今の切り方・玉ねぎ・ポリゴン・回る断面の効き
    var ovM: simd_double4x4? = nil, ovBase: simd_double4x4? = nil, ovLast = -9.0, ovCutK = 0.0, ovCutLast = -99.0, ovPeekT = -1.0
    var ovLogT = -9.0
    var ovZoomK = 1.0, ovShufT = 0.0, ovWedgeT = -1.0, ovWedgeK = 0.0, ovWedgeLast = -99.0, ovPitch = 0.0, ovPitchV = 0.0, ovViewYaw = 0.0, ovYawV = 0.0, ovBall = 0.0
    var ovSpin = 0.0, ovSpinRate = 0.0, ovBornT = -1.0, ovFlipT = -1.0   // W 消失地図のおまかせ：ゆっくり回る角度・今の速さ・地図が定まった時刻・最後に反転した時刻
    /// 上の地図（車のナビ）：自分がいつも真ん中で、背景が動く。自分のいる所を 4 次元の手前（w）へ、進む向きを画面の上（y）へ、右を右（x）へ写す。
    ///   ダイブの間だけ。曲がる時に背景がぱっと回らないよう、向きは少しならす
    var naviM: simd_double4x4? = nil, naviR = SIMD4<Double>(0, 0, 0, 0), naviF = SIMD4<Double>(0, 0, 0, 0), naviU = SIMD4<Double>(0, 0, 0, 0), naviLast = -9.0, naviBall = 0.0, naviHole = 0.0, splitVel = 0.0
    var naviFlash = 0.0                                              // 自分地図：アナ・カタとすれちがう瞬間の線の光（0〜1）
    func xf(_ v0: SIMD4<Double>) -> SIMD4<Double> {
        if let m = naviM ?? ovM { return m * v0 }
        var v = v0
        let g = SIMD4(st.zw, st.yaw, st.pitch, st.roll)
        for (i, j, a) in [(2, 3, g[0]), (0, 1, g[1]), (1, 3, g[2]), (0, 3, -g[3])] where a != 0 {
            let c = cos(a), s = sin(a), t = v[i] * c - v[j] * s
            v[j] = v[i] * s + v[j] * c; v[i] = t
        }
        return st.zwOutApply(st.extraR * v)                             // 4D 変身で積み重ねた回転。アナロジーを捨てるモードの Z-W は最後に
    }
    func buildRight() {
        tris = []; glass = []; lines = []; ranges = []; rColW = nil
        if st.lonOn { buildRightLon(); return }                         // 経度面（β）は別に作る（緯度の殻の作り方は通らない）
        let smooth = st.coordModel == 6                                  // なめらか：殻を増やして 1 枚ずつ薄く（layersNow）
        let fams = smooth ? [(k: 3, list: layerList(st.layersNow))] : shellFams(left: false, pick: true)
        // 極のまわりの玉：まだ殻の組がない軸（レインボーなら x・y・z）の極のまわりに、アナ星の殻と同じ作りの小さな殻を 1 枚ずつ（極から少しの角度の点の集まり。
        //   本物の S³ の殻なので、4D の遠近・ダイブ・地図・切り口も殻と同じにかかる）。色はバッチ（極の札）と同じ
        var famsAll = fams
        if st.poleBalls && !smooth {
            let have = Set(fams.map { $0.k }), th = Self.MIN_THETA * max(0.2, st.poleBallK), R = Self.R
            for k in 0..<3 where !have.contains(k) {
                let ip = 2 + 2 * k
                famsAll.append((k: k, list: [(r: R * sin(th), w: R * cos(th), col: poleColor(ip)), (r: R * sin(th), w: -R * cos(th), col: poleColor(ip + 1))]))
            }
        }
        // 1 枚も選んでいない時：入れ物（点の表）だけ 1 枚ぶん作って、描く範囲は空にする
        let hideAll = famsAll.allSatisfy { $0.list.isEmpty }
        if hideAll { famsAll = [(k: 3, list: [(r: Self.R, w: 0, col: SIMD3<Float>(0, 0, 0))])] }
        let n = smooth ? st.layersNow : max(2, st.layers), MESH0 = n > 61 ? 12 : n > 31 ? 16 : 24
        // 網目の線はウェブ版と同じ本数（MESH0）。面と線の曲がりは 2 倍に細かく（輪郭がカクカク・ギザギザしないよう）。4 方向・軸の色は殻が 4 倍なので 2 倍まで
        //   M1 モードの地図：曲がりの細かさを半分に（網目の線の本数はそのまま。線の点と面の数が減る）
        let SUB0 = (fams.count > 1 ? 2 : 4) * (heavyHere ? 2 : 1)
        let SUB = overview && (m1Here || mini) ? max(1, SUB0 / 2) : SUB0, M = MESH0 * SUB, M1 = M + 1, per = M1 * M1   // 光を頂点で計算するので、網目は 4 倍に細かく（照り返しがなめらか）
        rMesh = M; rSub = SUB
        let L = famsAll.flatMap { $0.list }, layerK = famsAll.flatMap { f in f.list.map { _ in f.k } }
        // 元の 4D の点（網目の並びは three.js の SphereGeometry と同じ：極が上下＝y、地球儀のように緯線が横に並ぶ。ウェブ版と同じ見た目）
        // 設定（@Published）は 頂点の輪の外で 1 度だけ読む：頂点ごとに読むと 1 回 約 1 µs かかり、50 万頂点で 0.5 秒
        //   （新しい窓の最初の 1 コマ＝ダイブの出入りで固まっていた）。sin・cos も輪の外で表にする（同じ式・同じ順のかけ算なので、値は 1 ビットも変わらない）
        let poleZ = st.gridPoleZ
        func points(_ M: Int) -> [SIMD4<Float>] {
            var base = [SIMD4<Float>](); base.reserveCapacity(L.count * (M + 1) * (M + 1))
            let cph: [Double] = (0...M).map { cos(Double($0) / Double(M) * 2 * .pi) }
            let sph: [Double] = (0...M).map { sin(Double($0) / Double(M) * 2 * .pi) }
            for (k, list) in famsAll { for (r, w, _) in list { for i in 0...M {
                let th = Double(i) / Double(M) * .pi, sT = sin(th), cT = cos(th)
                let fy = Float(r * cT), fw = Float(w)
                for j in 0...M {
                    var v = SIMD4<Float>(Float(-r * sT * cph[j]), fy, Float(r * sT * sph[j]), fw)
                    if poleZ { v = SIMD4<Float>(v.x, -v.z, v.y, v.w) }           // 極を z に：網目の y を z へ（切り口の網目のシェーダーも同じ入れかえ）
                    if k != 3 { let s = v[k]; v[k] = v[3]; v[3] = s }            // 軸 k ＝ 一定の殻（w と入れかえる）
                    base.append(v)
                }
            } } }
            return base
        }
        let base = points(M)
        // 網目の線は面の 2 倍に細かく（ダイブで寄ると線の折れ目が見える。面はなめらかなので細かくしない）。地図は小さく、ヘビーは面ごと細かいので、そのまま
        //   M1 モード：大きな画面も線の曲がりは面と同じ細かさ（線の本数・並び・色はそのまま。面はそのままなので光の照り返しは変わらない）
        // 地図の線をあらく（ノーマルモードの地図だけ）：線の曲がりのつなぎを半分に。線の本数・並び・色、面のこまかさはそのまま
        let mh = overview && !m1Here && st.mapWireHalf && M % 2 == 0 && SUB % 2 == 0
        let WK = overview || heavyHere || m1Here || (st.wireHalfNow && side == .right) ? 1 : 2, WM = mh ? M / 2 : M * WK, W1 = WM + 1, WS = mh ? SUB / 2 : SUB * WK
        let baseW = WM == M ? base : points(WM)
        rMeshW = WM
        // ダイブの線を半分：線の本数も 1 本おきに（緯線・経線・斜めの升を 2 倍の大きさで。織物の見た目はそのまま、目が縦横 2 倍）
        let LS = WS * ((st.wireHalfNow || st.m1Mode) && side == .right && (WM / WS) % 2 == 0 && (overview || !st.wireLOD) ? 2 : 1); rLineK = LS / WS   // 地図も同じ（そろえる）。M1 モードはいつも半分。遠くだけ半分の時のダイブは全部の本数（描く時に遠くを間引く）
        // つなぎ方：層ごとに「三角形」→「線（緯線・経線・升目の斜め）」。three.js の網目は三角形の辺を全部描くので、升目ごとに (i, j) → (i+1, j+1) の斜めが入る（織物のような見た目）
        // ポリゴンカットは網目を全部作って、シェーダーが殻の経度で画素ごとに切る（物体に固定と同じ。真ん中は押した時の手前の経度）
        var idx = [UInt32](), idxW = [UInt32]()
        var cullTmp: [Int: CullLayer] = [:]
        let nMain = fams.reduce(0) { $0 + $1.list.count }                 // ここから先は極のまわりの玉
        for li in 0..<L.count {
            let o = UInt32(li * per), g0 = idx.count
            // 極のまわりの玉は小さいので、面も線の曲がりも 1 つおきの点だけでつなぐ（点・三角が 1/4。網目の線の本数と並びはそのまま）。
            //   点の並び（per）は殻と同じなので、シェーダーの升の数え方・光の向き（となりの点）はそのまま使える
            let ball = li >= nMain, fs = ball && M % 2 == 0 ? 2 : 1, ws = ball && WM % 2 == 0 && LS % 2 == 0 ? 2 : 1
            for i in stride(from: 0, to: M, by: fs) { for j in stride(from: 0, to: M, by: fs) {
                let k = UInt32(i * M1 + j) + o, d = UInt32(M1 * fs), f = UInt32(fs)
                idx += [k, k + d, k + d + f, k, k + d + f, k + f]
            } }
            let oW = UInt32(li * W1 * W1), l0 = idxW.count, wsU = UInt32(ws)
            for i in stride(from: 0, through: WM, by: LS) { for j in stride(from: 0, to: WM, by: ws) { let k = UInt32(i * W1 + j) + oW; idxW += [k, k + wsU] } }
            for j in stride(from: 0, to: WM, by: LS) { for i in stride(from: 0, to: WM, by: ws) { let k = UInt32(i * W1 + j) + oW; idxW += [k, k + UInt32(W1) * wsU] } }
            for i in stride(from: 0, to: WM, by: LS) { for j in stride(from: 0, to: WM, by: LS) { for s in stride(from: 0, to: LS, by: ws) {
                let k = UInt32((i + s) * W1 + j + s) + oW; idxW += [k, k + (UInt32(W1) + 1) * wsU]
            } } }
            var ax = SIMD4<Double>(repeating: 0), ex = SIMD4<Double>(repeating: 0); ax[layerK[li]] = 1; ex[layerK[li] == 0 ? 1 : 0] = 1
            ranges.append((g0..<idx.count, l0..<idxW.count, ax * (L[li].w / Self.R), ax * (L[li].w / Self.R) + ex * (L[li].r / Self.R)))
            // 画面の外の網目を描かない（ダイブ）の用意：区画 8×8 の見本の点（角・辺のまん中・まん中）と、面・線の続き
            do {
                let cr = L[li].r, cw = L[li].w, kk = layerK[li]
                var pts = [SIMD4<Double>](); pts.reserveCapacity(64 * 9)
                for bi in 0..<8 { for bj in 0..<8 { for a in 0...2 { for b in 0...2 {
                    let th = (Double(bi) + Double(a) / 2) / 8 * .pi, ph = (Double(bj) + Double(b) / 2) / 8 * 2 * .pi
                    var v = SIMD4<Double>(-cr * sin(th) * cos(ph), cr * cos(th), cr * sin(th) * sin(ph), cw)
                    if poleZ { v = SIMD4<Double>(v.x, -v.z, v.y, v.w) }
                    if kk != 3 { let t = v[kk]; v[kk] = v[3]; v[3] = t }
                    pts.append(v)
                } } } }
                var fr = [SIMD3<Int32>]()
                if fs == 1 {
                    for i in 0..<M { let ti = i * 8 / M; for bj in 0..<8 { let j0 = bj * M / 8, j1 = (bj + 1) * M / 8; if j1 > j0 { fr.append(SIMD3<Int32>(Int32(g0 + (i * M + j0) * 6), Int32((j1 - j0) * 6), Int32(ti * 8 + bj))) } } }
                } else {                                                    // 玉（1 つおき）：あらい升の並びで区画ごとにまとめる
                    let Mc = M / fs
                    for ic in 0..<Mc { let ti = ic * fs * 8 / M; for jc in 0..<Mc {
                        let t = Int32(ti * 8 + jc * fs * 8 / M), st0 = Int32(g0 + (ic * Mc + jc) * 6)
                        if let last = fr.last, last.z == t, last.x + last.y == st0 { fr[fr.count - 1].y += 6 } else { fr.append(SIMD3<Int32>(st0, 6, t)) }
                    } }
                }
                var wrn = [SIMD3<Int32>](), p = l0
                while p + 1 < idxW.count {
                    let loc = Int(idxW[p] - oW), t = min(7, (loc / W1) * 8 / WM) * 8 + min(7, (loc % W1) * 8 / WM)
                    if let last = wrn.last, Int(last.z) == t, Int(last.x + last.y) == p { wrn[wrn.count - 1].y += 2 } else { wrn.append(SIMD3<Int32>(Int32(p), 2, Int32(t))) }
                    p += 2
                }
                cullTmp[g0] = CullLayer(pts: pts, face: fr, wire: wrn)
            }
        }
        // 4 組重なるので 1 枚ずつ薄く（白っぽく埋まらないように）。えらんだ球層だけの時は、少ないほど ふつうの濃さへ戻す（淡くて見えなくならないように）
        let few: Float = st.pickNow && !smooth ? max(0, 1 - Float(fams[0].list.count) / Float(max(1, st.pickCount))) : 0
        let thin0: Float = fams.count > 1 ? (st.shellModeNow == 1 ? 0.45 : 0.6) : 1, thin: Float = thin0 + (1 - thin0) * few
        // 4 方向レインボー：極に近い殻（赤・紫など）ほど濃く、赤道に近い殻ほど薄く。描く順も、極に近い殻をあとに（上に重ねる）。
        //   真ん中の緑・水色に埋もれず、極の色が前に浮き出る（殻の形と場所はそのまま）
        func poleK(_ w: Double) -> Double { smoothstep(0.1, 0.9, abs(w) / Self.R) }
        let four = fams.count > 1 && st.shellModeNow == 1
        // 赤の殻（アナ星の入っている殻とその外）だけ濃く：外の橙・黄の殻が重なっても、赤が赤く見えるように
        func fourK(_ w: Double) -> Float { let k = Float(0.2 + 1.7 * poleK(w)); return k + (max(1, k) - k) * few }
        let cols = L.map { SIMD4<Float>($0.col, four ? thin * fourK($0.w) : thin * (fams.count != 1 || smooth ? 1 : $0.w / Self.R > 0.97 ? 2.4 : $0.w / Self.R > 0.9 ? 1.5 : 1)) }
        if four { ranges = ranges.indices.sorted { poleK(L[$0].w) < poleK(L[$1].w) }.map { ranges[$0] } }
        rBase = base.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        rCol = cols.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: max(16, $0.count), options: .storageModeShared) }
        cullL = [:]; rIdx = idx.isEmpty ? nil : idx.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        rBaseW = WM == M ? rBase : baseW.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        rIdxW = idxW.isEmpty ? nil : idxW.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        cullL = cullTmp
        if hideAll { ranges = []; cullL = [:] }
    }
    /// 座標の面（β。ウェブ版の 3D モデルと同じ）：緯度（w 一定の殻）・経度（アナ極・カタ極を通る大きな球面。a・z・w の張る球面を φ ＝ 0〜180° に並べる。
    ///   1 枚が反対向きの経度面 2 枚ぶん）・円錐（xyz での極角 θ が一定の面。アナ・カタを通る）を、選んだ組み合わせで。
    ///   格子は殻と同じ形なので、殻と同じシェーダーで描ける。枚数が多い時は網目を粗く（全部で 3 倍になるので）
    func buildRightLon() {
        let n = max(2, st.layers), cm = st.coordModel, R = Self.R
        let fams = shellFams(left: false), wl = (fams.first { $0.k == 3 } ?? fams[0]).list
        if cm == 5 { build120(wl.map { ($0.w, $0.col) }); return }
        typealias Surf = (f: (Double, Double) -> SIMD4<Double>, col: SIMD4<Float>, c: SIMD4<Double>, e: SIMD4<Double>)
        var surfs: [Surf] = []
        func hsl(_ h: Double, _ s: Double, _ l: Double) -> SIMD3<Float> {
            let c = (1 - abs(2 * l - 1)) * s, hp = (h - floor(h)) * 6, x = c * (1 - abs(hp.truncatingRemainder(dividingBy: 2) - 1)), m = l - c / 2
            let (r, g, b): (Double, Double, Double) = hp < 1 ? (c, x, 0) : hp < 2 ? (x, c, 0) : hp < 3 ? (0, c, x) : hp < 4 ? (0, x, c) : hp < 5 ? (x, 0, c) : (c, 0, x)
            return SIMD3<Float>(Float(r + m), Float(g + m), Float(b + m))
        }
        if cm == 2 || cm == 4 {                                          // 緯度：今の殻と同じ形・色
            let wp = (shellFams(left: false, pick: true).first { $0.k == 3 }?.list) ?? wl
            for (r, w, col) in wp {
                let a: Float = w / R > 0.97 ? 2.4 : w / R > 0.9 ? 1.5 : 1
                surfs.append(({ th, ph in SIMD4(-r * sin(th) * cos(ph), r * cos(th), r * sin(th) * sin(ph), w) }, SIMD4(col, a),
                              SIMD4(0, 0, 0, w / R), SIMD4(r / R, 0, 0, w / R)))
            }
        }
        if cm == 1 || cm == 2 || cm == 4 {                               // 経度：大きな球面を層数ぶん（縦の線はアナからカタへの経線）
            // 4 方向レインボー・軸の色：x・y・z・w のそれぞれを極にした経度面を 4 組（殻の 4 方向と同じく、軸 k と w を入れかえる）
            let lonFams = fams.count > 1 ? fams : [(k: 3, list: wl)], thinL: Float = fams.count > 1 ? (st.shellModeNow == 1 ? 0.45 : 0.6) : 1
            for (fk, fl) in lonFams {
                let pal = fl.map { $0.col }
                func sw(_ v0: SIMD4<Double>) -> SIMD4<Double> { var v = v0; if fk != 3 { let t = v[fk]; v[fk] = v[3]; v[3] = t }; return v }
                for k in 0..<n {
                    let ph0 = Double(k) / Double(n) * .pi, a = SIMD4<Double>(cos(ph0), sin(ph0), 0, 0)
                    surfs.append(({ th, ps in
                        let side: SIMD4<Double> = a * cos(ps) + SIMD4<Double>(0, 0, 1, 0) * sin(ps)
                        let up: SIMD4<Double> = SIMD4<Double>(0, 0, 0, 1) * cos(th)
                        return sw((up + side * sin(th)) * R)
                    }, SIMD4(pal[k * max(0, pal.count - 1) / max(1, n - 1)], thinL), SIMD4<Double>(repeating: 0), sw(a)))
                }
            }
        }
        if cm == 3 || cm == 4 {                                          // 円錐：xyz での極角 θ 一定（θ ＝ 90° は z ＝ 0 の大きな球面。ほかはアナ・カタを通るとがった面）
            for j in 0..<n {
                let tc = Double(j + 1) * .pi / Double(n + 1), st0 = sin(tc), ct0 = cos(tc)
                surfs.append(({ ch, ph in
                    let dir: SIMD4<Double> = SIMD4<Double>(st0 * cos(ph), st0 * sin(ph), ct0, 0)
                    return (dir * sin(ch) + SIMD4<Double>(0, 0, 0, 1) * cos(ch)) * R
                }, SIMD4(hsl(0.12 + 0.6 * Double(j) / Double(n), 0.7, 0.62), 1), SIMD4<Double>(repeating: 0), SIMD4(st0, 0, ct0, 0)))
            }
        }
        let T = surfs.count, SUB = 4 * (heavyHere ? 2 : 1), M = (T > 31 ? 12 : T > 15 ? 16 : 24) * SUB, M1 = M + 1, per = M1 * M1   // 枚数が多い時は網目を粗く（緯度の殻と同じ考え）
        rMesh = M; rSub = SUB
        func points(_ M: Int) -> [SIMD4<Float>] {
            var out = [SIMD4<Float>](); out.reserveCapacity(T * (M + 1) * (M + 1))
            for sf in surfs { for i in 0...M { let th = Double(i) / Double(M) * .pi; for j in 0...M { out.append(SIMD4<Float>(sf.f(th, Double(j) / Double(M) * 2 * .pi))) } } }
            return out
        }
        let base = points(M)
        //   M1 モード：大きな画面も線の曲がりは面と同じ細かさ（線の本数・並び・色はそのまま。面はそのままなので光の照り返しは変わらない）
        // 地図の線をあらく（ノーマルモードの地図だけ）：線の曲がりのつなぎを半分に。線の本数・並び・色、面のこまかさはそのまま
        let mh = overview && !m1Here && st.mapWireHalf && M % 2 == 0 && SUB % 2 == 0
        let WK = overview || heavyHere || m1Here || (st.wireHalfNow && side == .right) ? 1 : 2, WM = mh ? M / 2 : M * WK, W1 = WM + 1, WS = mh ? SUB / 2 : SUB * WK
        let baseW = WM == M ? base : points(WM)
        rMeshW = WM
        // ダイブの線を半分：線の本数も 1 本おきに（緯線・経線・斜めの升を 2 倍の大きさで。織物の見た目はそのまま、目が縦横 2 倍）
        let LS = WS * ((st.wireHalfNow || st.m1Mode) && side == .right && (WM / WS) % 2 == 0 && (overview || !st.wireLOD) ? 2 : 1); rLineK = LS / WS   // 地図も同じ（そろえる）。M1 モードはいつも半分。遠くだけ半分の時のダイブは全部の本数（描く時に遠くを間引く）
        var idx = [UInt32](), idxW = [UInt32]()
        for k in 0..<T {
            let o = UInt32(k * per), g0 = idx.count
            for i in 0..<M { for j in 0..<M {
                let q = UInt32(i * M1 + j) + o, d = UInt32(M1)
                idx += [q, q + d, q + d + 1, q, q + d + 1, q + 1]
            } }
            let oW = UInt32(k * W1 * W1), l0 = idxW.count
            for i in stride(from: 0, through: WM, by: LS) { for j in 0..<WM { let q = UInt32(i * W1 + j) + oW; idxW += [q, q + 1] } }
            for j in stride(from: 0, to: WM, by: LS) { for i in 0..<WM { let q = UInt32(i * W1 + j) + oW; idxW += [q, q + UInt32(W1)] } }
            ranges.append((g0..<idx.count, l0..<idxW.count, surfs[k].c, surfs[k].e))
        }
        let cols = surfs.map { $0.col }
        rBase = base.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        rCol = cols.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: max(16, $0.count), options: .storageModeShared) }
        cullL = [:]; rIdx = idx.isEmpty ? nil : idx.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        rBaseW = WM == M ? rBase : baseW.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        rIdxW = idxW.isEmpty ? nil : idxW.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
    }
    /// 正 120 胞体：1200 本の辺を S³ の上の大円の弧として（8 つに区切って）。網目と同じシェーダーで描くので、4D 回転・遠近・ダイブもそのまま。
    ///   線の組は 1 本の小さな線分ごとに 4 点（a・b・a・b）：網目のシェーダーは 4 点ごとに 1 つの色を読むので、線分ごとに色をつけられる。色は w の高さで殻と同じ虹
    func build120(_ pal: [(w: Double, col: SIMD3<Float>)]) {
        let R = Self.R, S = 8
        func colAt(_ w: Double) -> SIMD3<Float> { pal.min { abs($0.w - w * R) < abs($1.w - w * R) }?.col ?? SIMD3(1, 1, 1) }
        // 輪ごとの色：10 部屋の輪 12 本に、色相を 12 等分して 1 色ずつ
        let cells = Self.cells120, byRing = st.c120Ring && !cells.ring.contains(-1)
        func ringCol(_ r: Int) -> SIMD3<Float> { Self.hsl(Double((r * 5) % 12) / 12, 0.85, 0.58) }
        var pts = [SIMD4<Float>](), idxW = [UInt32](), cols = [SIMD4<Float>]()
        func seg(_ p: SIMD4<Double>, _ q: SIMD4<Double>, _ c: SIMD4<Float>) {
            let o = UInt32(pts.count), pa = SIMD4<Float>(p * R), pb = SIMD4<Float>(q * R)
            pts += [pa, pb, pa, pb]; idxW += [o, o + 1]; cols.append(c)
        }
        for (a, b) in Cell120.shared.edges {
            // 輪ごとの時、辺は 3 つの部屋の輪の色を混ぜた、暗めのやわらかい色（輪の色と輪の芯を目立たせる）
            var lc = SIMD3<Float>(1, 1, 1)
            if byRing {
                let m = simd_normalize(a + b)
                let near = cells.centers.indices.sorted { simd_dot(cells.centers[$0], m) > simd_dot(cells.centers[$1], m) }.prefix(3)
                let avg = near.map { ringCol(cells.ring[$0]) }.reduce(SIMD3<Float>(repeating: 0), +) / 3
                lc = avg * 0.4 + SIMD3<Float>(repeating: 0.14)
            }
            var prev = a
            for s in 1...S {
                let t = Double(s) / Double(S), q = simd_normalize(lerpV(a, b, t))
                seg(prev, q, SIMD4(byRing ? lc : colAt((prev.w + q.w) / 2), 1))
                prev = q
            }
        }
        // 輪の芯：同じ輪の 10 部屋の中心を通る大円（12 本はたがいに絡み合う。ホップ束）
        if byRing {
            for r in 0..<12 {
                let ids = cells.centers.indices.filter { cells.ring[$0] == r }
                guard ids.count == 10 else { continue }
                let p0 = cells.centers[ids[0]], c = ringCol(r)
                guard let p1 = ids.dropFirst().map({ cells.centers[$0] }).max(by: { simd_dot($0, p0) < simd_dot($1, p0) }) else { continue }
                let u = simd_normalize(p1 - p0 * simd_dot(p1, p0)), N = 120
                var prev = p0
                for k in 1...N {
                    let th = 2 * Double.pi * Double(k) / Double(N), q = p0 * cos(th) + u * sin(th)
                    seg(prev, q, SIMD4(c * 1.6, 1)); prev = q
                }
            }
        }
        // 面：五角形 720 枚を、まん中・辺のまん中・角で 5 つの四角に分け、それぞれ 4 × 4 の升で S³ にそって張る（ハイブリッド・半透明で、うっすら色のついた部屋）
        let FM = 4, F1 = FM + 1, fper = F1 * F1
        var fpts = [SIMD4<Float>](), fidx = [UInt32](), fcols = [SIMD4<Float>]()
        // 輪ごとの時は、面を両側の部屋の分 2 枚にして、それぞれ自分の部屋の中心へ少し縮め、その部屋の輪の色で塗る
        //   （となりの輪の部屋と色が混ざらず、同じ色の正十二面体が 10 個つながった輪に見える）
        var faces: [(pg: [SIMD4<Double>], col: SIMD3<Float>)] = []
        for (fi, pg) in Self.pentagons120.enumerated() {
            if byRing, fi < cells.faceCells.count {
                let (c0, c1) = cells.faceCells[fi]
                for ci in [c0, c1] {
                    let cc = cells.centers[ci], e = 0.07
                    faces.append((pg.map { simd_normalize($0 * (1 - e) + cc * e) }, ringCol(cells.ring[ci])))
                }
            } else {
                faces.append((pg, colAt(simd_normalize(pg.reduce(SIMD4<Double>(repeating: 0), +)).w)))
            }
        }
        for (pg, col) in faces {
            let C = simd_normalize(pg.reduce(SIMD4<Double>(repeating: 0), +))
            for k in 0..<5 {
                let V = pg[k], Ea = simd_normalize(pg[(k + 4) % 5] + V), Eb = simd_normalize(V + pg[(k + 1) % 5])
                let o = UInt32(fpts.count)
                for i in 0...FM { for j in 0...FM {
                    let s = Double(i) / Double(FM), t = Double(j) / Double(FM)
                    let a: SIMD4<Double> = C * ((1 - s) * (1 - t)) + Ea * (s * (1 - t))
                    let b: SIMD4<Double> = V * (s * t) + Eb * ((1 - s) * t)
                    fpts.append(SIMD4<Float>(simd_normalize(a + b) * R))
                } }
                for i in 0..<FM { for j in 0..<FM { let q = o + UInt32(i * F1 + j), d = UInt32(F1); fidx += [q, q + d, q + d + 1, q, q + d + 1, q + 1] } }
                fcols.append(SIMD4(col, byRing ? 0.3 : 0.35))
                _ = fper
            }
        }
        rMesh = FM; rMeshW = 1; rSub = 1
        ranges = [(0..<fidx.count, 0..<idxW.count, SIMD4<Double>(repeating: 0), SIMD4<Double>(1, 0, 0, 0))]
        rBase = fpts.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        rCol = fcols.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: max(16, $0.count), options: .storageModeShared) }
        cullL = [:]; rIdx = fidx.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        rBaseW = pts.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
        rColW = cols.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: max(16, $0.count), options: .storageModeShared) }
        rIdxW = idxW.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
    }
    /// 辺のつながりから五角形を探す（となり合う 5 つの頂点が輪になり、同じ平面にあるもの）。正 120 胞体なら 720 枚、正十二面体なら 12 枚
    static func pentagons<V: SIMD>(_ edges: [(V, V)]) -> [[V]] where V.Scalar == Double {
        var vs: [V] = [], keys: [String: Int] = [:], adj: [[Int]] = []
        func id(_ v: V) -> Int {
            let k = v.indices.map { String(Int((v[$0] * 1e5).rounded())) }.joined(separator: ",")
            if let i = keys[k] { return i }
            keys[k] = vs.count; vs.append(v); adj.append([]); return vs.count - 1
        }
        for (a, b) in edges { let i = id(a), j = id(b); if !adj[i].contains(j) { adj[i].append(j); adj[j].append(i) } }
        func dist(_ a: V, _ b: V) -> Double { var s = 0.0; for k in a.indices { let d = a[k] - b[k]; s += d * d }; return s.squareRoot() }
        var out: [[V]] = []
        for a in vs.indices { for b in adj[a] where b > a { for c in adj[b] where c > a && c != a { for d in adj[c] where d > a && d != b { for e in adj[d] where e > a && e != c && e != b && adj[e].contains(a) && b < e {
            let p = [vs[a], vs[b], vs[c], vs[d], vs[e]]
            // 正五角形だけ（対角線がみな同じ長さ）：別の輪（部屋をまたぐ 5 本）を除く
            let dg = [dist(p[0], p[2]), dist(p[1], p[3]), dist(p[2], p[4]), dist(p[3], p[0]), dist(p[4], p[1])]
            if (dg.max()! - dg.min()!) < 1e-6 { out.append(p) }
        } } } } }
        return out
    }
    static let pentagons120: [[SIMD4<Double>]] = pentagons(Cell120.shared.edges)
    /// 正 120 胞体の部屋：中心 120 個と、面ごとの両側の部屋、部屋ごとの輪（10 部屋ずつ 12 本。ホップ束）。
    ///   面の真ん中から、面に垂直な向きへ両側に 18°（となりの部屋の中心どうしは 36°）進んだ所が、2 つの部屋の中心。
    ///   輪：部屋の中心を四元数と見て、となりの部屋へ移す左かけ算 q（36° 回す）をくり返すと、10 回でもとに戻る
    static let cells120: (centers: [SIMD4<Double>], faceCells: [(Int, Int)], ring: [Int]) = {
        func cross4(_ a: SIMD4<Double>, _ b: SIMD4<Double>, _ c: SIMD4<Double>) -> SIMD4<Double> {
            func det3(_ r0: SIMD3<Double>, _ r1: SIMD3<Double>, _ r2: SIMD3<Double>) -> Double { simd_dot(r0, simd_cross(r1, r2)) }
            let x = det3(SIMD3(a.y, a.z, a.w), SIMD3(b.y, b.z, b.w), SIMD3(c.y, c.z, c.w)), y = -det3(SIMD3(a.x, a.z, a.w), SIMD3(b.x, b.z, b.w), SIMD3(c.x, c.z, c.w))
            let z = det3(SIMD3(a.x, a.y, a.w), SIMD3(b.x, b.y, b.w), SIMD3(c.x, c.y, c.w)), w = -det3(SIMD3(a.x, a.y, a.z), SIMD3(b.x, b.y, b.z), SIMD3(c.x, c.y, c.z))
            return SIMD4(x, y, z, w)
        }
        var centers: [SIMD4<Double>] = [], faceCells: [(Int, Int)] = []
        func cid(_ p: SIMD4<Double>) -> Int {
            if let i = centers.firstIndex(where: { simd_dot($0, p) > 1 - 1e-7 }) { return i }
            centers.append(p); return centers.count - 1
        }
        let be = Double.pi / 10
        for pg in pentagons120 {
            let c = simd_normalize(pg.reduce(SIMD4<Double>(repeating: 0), +)), n = simd_normalize(cross4(pg[0], pg[1], pg[2]))
            faceCells.append((cid(simd_normalize(c * cos(be) + n * sin(be))), cid(simd_normalize(c * cos(be) - n * sin(be)))))
        }
        func qmul(_ a: SIMD4<Double>, _ b: SIMD4<Double>) -> SIMD4<Double> {      // (x, y, z, w) ＝ (i, j, k, 実部)
            SIMD4(a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y, a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
                  a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w, a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z)
        }
        var ring = [Int](repeating: -1, count: centers.count)
        if centers.count == 120, let c1 = centers.dropFirst().first(where: { abs(acos(max(-1, min(1, simd_dot($0, centers[0])))) - Double.pi / 5) < 1e-4 }) {
            let q = qmul(c1, SIMD4(-centers[0].x, -centers[0].y, -centers[0].z, centers[0].w))
            var r = 0
            for s in centers.indices where ring[s] < 0 {
                var x = centers[s], k = 0
                repeat { guard let i = centers.firstIndex(where: { simd_dot($0, x) > 1 - 1e-6 }) else { k = 99; break }; ring[i] = r; x = qmul(q, x); k += 1 } while simd_dot(x, centers[s]) < 1 - 1e-6 && k < 20
                r += 1
            }
        }
        return (centers, faceCells, ring)
    }()
    /// 球面の正十二面体（左の球。正 120 胞体の 1 次元下の仲間：五角形 12 枚で S² を埋める）：頂点 20・辺 30 を、球の上の大円の弧で
    func dodecaArcs() -> [(SIMD3<Double>, SIMD3<Double>)] {
        let p = Cell120.PHI, a = 1 / p
        var V: [SIMD3<Double>] = []
        for x in [-1.0, 1] { for y in [-1.0, 1] { for z in [-1.0, 1] { V.append([x, y, z]) } } }
        for s in [-1.0, 1] { for t in [-1.0, 1] { V.append([0, s * p, t * a]); V.append([s * p, t * a, 0]); V.append([s * a, 0, t * p]) } }
        var E: [(SIMD3<Double>, SIMD3<Double>)] = []
        for i in 0..<V.count { for j in (i + 1)..<V.count where abs(simd_distance(V[i], V[j]) - 2 / p) < 1e-6 { E.append((simd_normalize(V[i]), simd_normalize(V[j]))) } }
        return E
    }
    func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = max(0, min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t) }

    // ---- 描く ----
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    // 確かめ用（環境変数 S3_HL_LOG）：1 秒ごとに、描く間隔の最大・描く処理の時間（CPU）の平均と最大
    static let logOn = ProcessInfo.processInfo.environment["S3_HL_LOG"] != nil
    var lgN = 0, lgCPU = 0.0, lgMaxCPU = 0.0, lgMaxGap = 0.0, lgT = 0.0, lgLong = 0
    /// 音：彗星（今いる所）の S³ の上の速さ（ラジアン／秒）をならして、シューの大きさ・高さへ。当たった瞬間にチリン
    var sndWobT = 0.0                                         // 前に低音をゆらした時刻
    var sndIceT = 0.0                                          // 前にシュパッを鳴らした時刻
    var sndPass = PolePass(), sndLayer: Int? = nil, sndSwing = 0.0, sndPos: SIMD4<Double>?, sndSpeed = 0.0, sndFwd: SIMD4<Double>?, sndTurn = 0.0, sndPulseT = ProcessInfo.processInfo.systemUptime
    /// オートカメラ：ゆっくり周りを漂う（40 秒・27 秒の波）＋曲がる時は外側へ回り込む（曲がる道すじと尾が見えるように）。ズーム中だけ
    var acFwd: SIMD4<Double>?, acTurn = 0.0, acTurnU = 0.0, acVert = 0.0
    /// ショーカメラ C（広角）の揺れ止め：きつい曲がりが続く道（バレルロール・宙返り）の時だけ、自動で効く（0〜1）。
    ///   steadyKap：進んだ道のりでならした曲がりの強さ（1 ÷ 半径。大円は 0）、steadyRate：向きが変わる速さ（ラジアン／秒）、steadyL：ならした向きの 1 段目
    var steadyK = 0.0, steadyKap = 0.0, steadyRate = 0.0, steadyPos: SIMD4<Double>?, steadyL: SIMD4<Double>?, lagPos: SIMD4<Double>?
    static var steadyOff = false                                        // 確かめ用：揺れ止めなしとくらべる
    /// 彗星の速さ（S³ の上で 1 秒に進む角度をならして、0〜1 に）
    var csPos: SIMD4<Double>?
    /// 空気とコースター：毎コマ、彗星の今の速さと曲がり方を風にして解き、音とカメラへ渡す
    let air = AirSim()
    var meterT = 0.0
    /// ショーカメラ：カーブが近い（予定の道で 0.7 以内に、1 歩 0.02 で 0.7° より大きく曲がる所がある）か曲がっている間は、真後ろの低い所から
    ///   （ターンを後ろから見せる。曲がり終えて 1 秒は続ける）。まっすぐな所は 4.5 秒ごとに：斜め右上（傾ける）→ 右の真横 → 真上の近く → 斜め左上（傾ける）→ 左の真横 → 高く引いた全体 → 低い斜め後ろ → 後ろ。
    ///   返り値は、オートカメラの左右・見下ろしの目標（三人称の基本の角度からのずれ）と、距離の倍率
    var showIdx = 0, showT = 0.0, showHold = 0.0, showDistT = 1.0, showRollT = 0.0, showFrameT = SIMD2<Double>(0, 0)
    /// ショーカメラ C（広角ダイナミック）：今の動き・その経過・次までの長さ・ぐるっと回る角度・回る向き
    var wideIdx = -1, wideT = 0.0, wideLen = 8.0, wideOrbit = 0.0, wideSg = 1.0
    /// ショーカメラ C：交差の中か・最近使った動き・回る速さ・距離と見下ろしのゆらぎ
    var widePoleIn = false, wideHist: [Int] = [], wideSpd = 0.08, wideJd = 1.0, wideJp = 1.0
    // 演出 AI の覚え：先回りしている構図・そのカーブの種類・抜けてから戻るまで・最近使った構図
    var sdV = 0.0, sfV = SIMD2<Double>(0, 0)                       // 視点のばねの速さ（距離・彗星の置き場所）
    var camQ = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1), camW = SIMD3<Double>(0, 0, 0)   // 四元数のカメラ：今の向きと、回る速さ（角速度）
    var aiShot: (Double, Double, Double, Double, Double, Double)? = nil, aiKey = -99, aiHold = 0.0, aiHist: [Int] = []
    var sndRush = 0.0, sndAim = 0.0                           // 直線の伸び・極へ向かう度合い
    var sndZ = 0.0
    /// アニメーションなしの切りかえ：切りかえる前のコマを取っておいて、薄くしながら重ねる（右の画面のリゾルブ）
    var snapTex: MTLTexture?
    var cutSnapDir = 0                                                // 断面のフェード：1 ダイブの入りで切った絵を覚えた（動き出したら重ねて消す）・−1 戻りで切っていない絵を覚えた（戻りきったら重ねて消す＝断面がスッと出る）
    /// 毎コマの受け持ち（状態を進める・画質の自動・保存など）：ふだんは左の画面。3D の球を隠している時は右の画面
    var wasIdle = false, offShown = false
    var ownerRole: Bool { !ovMotion && (diveWipe ? wipeMain && st.show3D : side == .left || overview || !st.show3D) }
    var mainPane: Bool { side == .right && !overview && !diveWipe && !mapOnly }
    /// さんぽの窓の地図：描くだけ（受け持ち・音・保存・書き出し・窓の切りかえには関わらない。自分の写しの状態だけ進める）
    var mapOnly = false
    var bornT = CACurrentMediaTime()                                    // 生まれた時刻（取っておいた窓を見せ直した時は、その時刻にする）
    /// 受け持ちは 1 つだけ（画面の切りかえで 2 つが重なっている間に両方が進めると、回転やズームが倍の速さになる）。
    ///   受け持ちの窓が描かれなくなった時は、大きな画面が代わりに進める（誰も進めないと、変形も黒い間も終わらない）。受け持ちの窓が戻ったら返す
    var owner: Bool {
        if mapOnly { return false }
        let me = Self.tickBy == ObjectIdentifier(self), age = CACurrentMediaTime() - Self.tickT
        if ownerRole { return me || age > 0.1 || Self.tickSpare }
        return mainPane && (me || age > 0.2)
    }
    static var tickBy: ObjectIdentifier? = nil, tickT = 0.0, tickSpare = false
    static let proxyK = 0.25                                  // プロキシの画面の細かさ
    /// 地図の窓を地図の見え方で描くか：ダイブの間ずっと。消えていく間（切りかえの 0.7 秒）も保つ（ふつうの超球の絵に戻ると、どの窓も同じ絵になる）
    var ovLive: Bool {
        let on = st.diveOn || st.diveT > 0 || st.paneDive
        if on { ovOnT = nowT }
        return on || (clockOverride == nil && nowT - ovOnT < 1)
    }
    var ovOnT = -9.0
    static var keepK: Double? = nil                           // プロキシの前の細かさ
    var ownerForTest: Bool { ownerRole }   // 全体像を 3D の球の場所に出している時は、全体像が受け持つ
    func draw(in view: MTKView) {
        if overview, let w = wantRemake, Self.mapMS(st) != msHere { wantRemake = nil; w(); return }   // 地図：M1 モードの切りかえでマルチサンプルの数が変わった
        if vrrGate {                                                     // 可変の画面で本物の 60：予定より半刻み以上早い合図は描かない
            let now = CACurrentMediaTime(), half = 0.5 / Double(max(60, maxFPS)), per = 1.0 / 60
            if now < gateDue - half { return }
            gateDue = now - gateDue > per ? now + per : gateDue + per
        }
        if mainPane { layTrack(view); Self.mainCalls += 1; Self.mainPref = view.preferredFramesPerSecond; Self.mainEven = evenOn ? evenAim : 0 }
        // ヌルヌル作戦：地図は自分の合図では描かない（大きな窓が描き終わった直後に描かせる）
        if overview && !mini && !mapOnly && !Self.driving && Self.mainLive && CACurrentMediaTime() - Self.mainT < 0.25 { mapView = view; mapSeenT = CACurrentMediaTime(); Self.mapRs.add(self); return }
        let t0 = CACurrentMediaTime()
        drawBody(in: view)
        if mainPane { mainAfter(view) }
        if HyperLabState.swapLogOn {
            let kind = mapOnly ? "地図窓" : overview ? (ovMotion ? "下の地図" : "自分地図") : diveWipe ? (wipeFirst ? "1人称" : "ダイブ画面") : side == .left ? "左の球" : "右の超球"
            HyperLabState.swapNote("描く" + kind, since: t0)
            if mainPane { HyperLabState.drawEndT = CACurrentMediaTime() }
            if Self.labelN > 0 { HyperLabState.swapNotes.append(String(format: "文字の絵 %d 個 %.0f", Self.labelN, Self.labelMs)); Self.labelN = 0; Self.labelMs = 0 }
        }
    }
    static var fireTagT = -9.0
    static var lodPlain = false                                         // 検査で見くらべる：遠くの線を半分にした時の、明るさのおぎないなし（前の描き方）
    func drawBody(in view: MTKView) {
        let t0 = CACurrentMediaTime()
        // 一時停止：自動の動きは進めず、絵が変わる時（ダイブ・手で回した・大きさ・パネルよけ）だけ描く。ほかは前の絵のまま
        let paused = HyperLabState.pauseNow && !VideoExport.shared.rendering
        if paused {
            if !mapOnly {                                                // 花火：止めたあとに打ち上げた分は飛ばす。札はいつもの係が休んでいるので、ここで書きかえる
                st.tickFirePaused()
                st.tickRide()
                if t0 - Self.fireTagT >= 0.1 { Self.fireTagT = t0; st.pushFireTag() }
            }
            let sg = [Double(st.version), st.diveT, Double(view.drawableSize.width), Double(view.drawableSize.height), st.paneDive ? 1 : 0, st.paneCover, st.diveOn ? 1 : 0, st.rightCover, coverK]
            let busy = st.diveT != (st.diveOn ? 1 : 0) || st.paneBusy || (wideNow && abs(wideK - (st.wideOn ? 1 : 0)) > 1e-4) || abs(coverK - (mainPane ? max(0, min(0.6, st.rightCover)) : 0)) > 1e-4
            if sg == pauseSig && !busy { lastT = t0; return }
            pauseSig = sg
        }
        defer { if !mainPane && bornT > st.paneSwapT { st.paneDrawn = true } }   // 入れかえたあとの新しい窓が、最初の絵を描いた
        if owner && !(VideoExport.shared.rendering && !VideoExport.shared.liveRun && mainPane) { Self.tickBy = ObjectIdentifier(self); Self.tickT = t0; Self.tickSpare = !ownerRole }
        if owner { HyperLabState.walkRendererGet?()?.driveIfIdle() }       // さんぽの画面が描かれていない時は、ここから歩く計算を進める
        // S² のダイブ・S³ の住人の地図を重ねている間は、下の地図を描かない。
        //   ただし受け持ちの窓（音・自動の回転・オートカメラを進める）なら、計算だけ進めてから描かずに戻る（でないとチャイムが鳴らない）
        let skipDraw = (ovMotion && st.s2Map) || (overview && !ovMotion && st.s3Flat)
        if skipDraw && !owner { lastT = t0; return }
        defer {
            if Self.logOn {
                let c = (CACurrentMediaTime() - t0) * 1000; lgN += 1; lgCPU += c; lgMaxCPU = max(lgMaxCPU, c)
                if t0 - lgT >= 1 { print(String(format: "%@ n %d  CPU 平均 %.2f 最大 %.2f ms  間隔の最大 %.1f ms（12 ms 超 %d 回）  目標 %d", side == .left ? "左" : "右", lgN, lgCPU / Double(max(1, lgN)), lgMaxCPU, lgMaxGap, lgLong, view.preferredFramesPerSecond)); fflush(stdout); lgN = 0; lgLong = 0; lgCPU = 0; lgMaxCPU = 0; lgMaxGap = 0; lgT = t0 }
            }
        }
        if Self.logOn { let g = (t0 - lastT) * 1000; lgMaxGap = max(lgMaxGap, g); if g > 12 { lgLong += 1 } }
        let now = CACurrentMediaTime(), dt = min(0.05, now - lastT); lastT = now
        if mainPane { updateDiveLook() }                                  // S² のダイブの連動：ダイブ画面のカメラの見る向き（S³ の上の向き）
        if VideoExport.shared.rendering && !VideoExport.shared.liveRun && side == .right && !overview { return }   // 動画を書き出している間は、右の画面を止めて（GPU を書き出しに回す）
        #if os(macOS)
        if owner && HyperLabState.walkModeNow {                          // 1 つの窓の「さんぽ」：さんぽの景色と地図はこの窓で描くので、止めない
            if HyperLabState.walkShut { HyperLabState.walkShut = false }
            if HyperLabState.hyperIdle { HyperLabState.hyperIdle = false }
        } else if owner && st.shutAuto {                                 // 前の窓だけ描く：どちらの窓が前（キー）かで、瞬時に切りかえ
            let hk = HyperLabWindow.window?.isKeyWindow ?? false, wk = HyperLabWindow.walkWindow?.isKeyWindow ?? false
            if HyperLabState.walkShut != hk { HyperLabState.walkShut = hk }
            let idle = wk && !hk; if HyperLabState.hyperIdle != idle { HyperLabState.hyperIdle = idle }
        }
        #endif
        if mainPane || (VideoExport.shared.rendering && owner) { st.tickDive(dt) }   // 変形はいつも描いている大きな画面で進める（書き出しで大きな画面が止まる間は、受け持ちの窓で）
        if mapOnly && !paused { st.tick(dt); st.pullLayers(); st.tickCut(dt) }   // 地図の写し：自分の状態だけ
        if owner && !paused { st.tick(dt); st.tickWalkIdle(now); st.tickSway(dt); st.pullLayers(); st.tickCut(dt); if st.stillFor <= 0.4 { st.tickFollow(dt) }; updateLive(now); tickSound(dt); tickAutoCam(dt); tickCometSpeed(dt); tickAir(dt) }   // 自動の回転・さんぽの層数を読むのは受け持ちの画面（ふだん左。右は同じ状態を描く）
        pace(view, dt)
        if skipDraw { return }
        let proxy = VideoExport.shared.proxyNow, frozen = (proxy || HyperLabState.paneFreezeNow) && (side == .left || overview || diveWipe)   // プロキシ・左が黒い間：小さい画面は止める（プロキシは大きな画面も粗く）
        if proxy { if Self.keepK == nil { Self.keepK = HyperLabState.renderK }; HyperLabState.renderK = Self.proxyK }
        else if let k = Self.keepK { HyperLabState.renderK = k; Self.keepK = nil }   // 走り終わったら、すぐ元の細かさへ
        // 左下のダイブ画面の細かさの自動：歩いている間だけ、持ち主が決めた細かさ（sceneK）で。0.5 秒止まったら元の細かさへ
        var wipeAutoK = 1.0
        if diveWipe {
            if let src = wsrc { let wp = src().pos; if simd_length_squared(wp - wipePos) > 1e-14 { wipePos = wp; wipeMoveT = now } }
            if now - wipeMoveT <= 0.5 { HyperLabState.sceneDrawT = now; wipeAutoK = HyperLabState.sceneK }
        }
        let wipeK = diveWipe ? max(0.5, (st.wipeLow ? 0.71 : 1) * wipeAutoK) : 1   // 左下のダイブ画面の低負荷：画素は半分（線の太さはそのまま）
        if diveWipe { renderKOverride = HyperLabState.renderK * wipeK * Self.capK(overview) }
        if !frozen { Self.fit(view, extra: wipeK, m1: true, ov: overview) }
        if owner {
            // M1 のつもり：3 秒ごとに素の重さを測る間を始める。その間のコマは fps に数えない
            if HyperLabState.m1On && now - HyperLabState.m1CleanFrom >= HyperLabState.m1Period { HyperLabState.m1CleanFrom = now; HyperLabState.m1Window = min(2, max(0.12, (now - fpsLast) * 5)) }
            if HyperLabState.m1On && now - HyperLabState.m1CleanFrom < HyperLabState.m1Window { fpsSkip += now - fpsLast } else { fpsN += 1 }
            fpsLast = now
            if now - fpsT >= 1 {
                st.saveIfChanged()
                let f = Int((Double(fpsN) / max(0.2, now - fpsT - fpsSkip)).rounded()), aim = lowFPS ? Self.idleFPS : moveFPS, vtag = vrr ? "・可変" : ""
                fpsN = 0; fpsT = now; fpsSkip = 0
                Self.m1ModeNow = st.m1Mode; Self.flushPaneLog(fps: f)
                let m1 = HyperLabState.m1On, m1G = M1Burn.total() * Double(HyperLabState.m1K), mem = Self.footprintGB()
                Self.presLock.lock(); let pall = Self.presT; Self.presT = [:]; Self.presLock.unlock()
                // 記録：窓ごとのコマの間かく（画面に出た時刻の差）の平均・ゆれ（標準偏差）・つっかえ（ふつうの 1.5 倍より長い間）
                Self.jitLine = pall.sorted { $0.key < $1.key }.compactMap { (pn, pt) -> String? in
                    guard pt.count >= 4 else { return nil }
                    let d = (1..<pt.count).map { pt[$0] - pt[$0 - 1] }, mean = d.reduce(0, +) / Double(d.count)
                    let sd = sqrt(d.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(d.count)), med = d.sorted()[d.count / 2]
                    return String(format: "%@ %.1f ms ±%.1f・つっかえ %d", pn, mean * 1000, sd * 1000, d.filter { $0 > med * 1.5 }.count)
                }.joined(separator: "｜") + (Self.mapStagger ? "【地図を交互に】" : "")
                    + String(format: "｜大きな窓：呼ばれた %d 回・ねらい %d・動き %d%@", Self.mainCalls, Self.mainPref, Self.mainEven, CACurrentMediaTime() < Self.yieldUntil ? "【地図がゆずる】" : "")
                Self.mainCalls = 0
                // 画面に出た速さ：大きな窓（右・ダイブ・左の球）と地図を分けて、それぞれいちばん遅い窓（止まって 1 秒 10 コマに落とした窓は、ほかに窓があれば数えない）
                var real = "", big = (n: "", fps: 1e9, gap: 0.0), mp = (n: "", fps: 1e9, gap: 0.0)
                for (pn, pt) in pall where pt.count >= 2 {
                    var gm = 0.0; for i in 1..<pt.count { gm = max(gm, pt[i] - pt[i - 1]) }
                    let pf = Double(pt.count - 1) / max(0.001, pt.last! - pt.first!)
                    let isMap = pn.contains("地図")
                    if isMap { if pf < mp.fps && (pf >= 20 || mp.fps >= 1e8) { mp = (pn, pf, gm) } }
                    else if pf < big.fps && (pf >= 20 || big.fps >= 1e8) { big = (pn, pf, gm) }
                }
                if big.fps < 1e8 { real += String(format: "\n画面に出た：%@ %.0f fps（いちばん長い間 %.0f ms）", big.n, big.fps, big.gap * 1000) }
                if mp.fps < 1e8 { real += String(format: big.fps < 1e8 ? "｜地図 %.0f fps" : "\n画面に出た：地図 %.0f fps", mp.fps) }
                // 右下の 2 行：本編（ダイブ中はダイブ、それ以外は 4D 球）と地図の「今/最大」。今は直前 1 秒の平均（画面に出た枚数）、最大は その窓のねらい
                Self.presLock.lock(); let aims = Self.paneAim; Self.presLock.unlock()
                func rate(_ names: [String]) -> (now: Double, aim: Int, gap: Double)? {
                    var best: (now: Double, aim: Int, gap: Double)?
                    for pn in names { guard let pt = pall[pn], pt.count >= 2 else { continue }
                        var gm = 0.0; for i in 1..<pt.count { gm = max(gm, pt[i] - pt[i - 1]) }
                        let pf = Double(pt.count - 1) / max(0.001, pt.last! - pt.first!), a = aims[pn] ?? aim
                        if best == nil || pf < best!.now { best = (pf, a, gm) } }
                    return best
                }
                let mainR = rate([diveNowName()]), mapR = rate(["自分地図", "下の地図", "地図の写し"])
                var perTxt = ""
                if let m = mainR { perTxt = String(format: "本編 %.0f/%d", m.now, m.aim) }
                if let m = mapR { perTxt += (perTxt.isEmpty ? "" : "・") + String(format: "地図 %.0f/%d", m.now, m.aim) }
                let gapMs = (mainR?.gap ?? mapR?.gap ?? 0) * 1000
                // 地図優先（ノーマルモード・少しだけ）：地図が 30（ねらいが低ければ その値）に届かず、本編が 40 より速い時は、本編の上限を 1 秒ごとに 4 ずつ下げる（40 まで）。
                //   地図に余裕が戻ったら 5 ずつ戻す
                if !st.m1Mode, let mp = mapR {
                    let want = Double(min(30, mp.aim)), mn = mainR?.now ?? 0
                    if mp.now < want - 2 && mn > 41 { Self.mainCap = max(40, min(Self.mainCap, Int(mn.rounded())) - 4) }
                    else if mp.now >= want + 4 && Self.mainCap < 999 { Self.mainCap += 5; if Self.mainCap >= maxFPS { Self.mainCap = 999 } }
                } else { Self.mainCap = 999 }
                if st.m1Mode {                                                // M1 モード：中の大きさを 30 fps に合わせて自動で
                    let g = m1 ? m1G : st.gpuL + st.gpuR
                    let lk = Self.lockNow, gAll = m1 ? g : max(g, Self.gpuBusy / Double(max(1, f)))
                    let gHi = lk ? 28.5 : 28, gLo = lk ? 21.0 : 22   // 30 ぴったりの時は、35〜40 fps ぶんの力で描く（窓ぜんぶで 1 コマ 28.5 ms まで）
                    if gAll > gHi || (f > 0 && f < 29 && !lowFPS && aim >= 29) { Self.m1Auto = Self.m1Cap * 0.9 } else if gAll > 0 && gAll < gLo && Self.m1Cap < 1 { Self.m1Auto = min(1, Self.m1Cap / 0.9) }
                } else { Self.m1Auto = 0 }
                let ownN = paneName                                           // 1 行めの fps は、この窓（持ち主）の数
                let dynTag = Self.dynAny ? "・走る間 75%" : ""                   // 走る間の自動で、大きな窓を下げている間
                DispatchQueue.main.async { [st] in
                    st.stats.text = m1 ? String(format: "M1 のつもり %d fps・画質 %.0f%%\nGPU %.1f ms（×4）・メモリ %.1f GB", f, HyperLabState.renderK * Self.m1Cap * 100, m1G, mem) + real
                        : perTxt.isEmpty ? String(format: "%@ %d fps（ねらい %d%@）・画質 %.0f%%%@\nGPU %.1f＋%.1f ms", ownN, f, aim, vtag, HyperLabState.renderK * 100, dynTag, st.gpuL, st.gpuR) + real
                        : String(format: "%@ fps%@\nGPU %.1f＋%.1f ms・最長 %.0f ms・画質 %.0f%%%@", perTxt, vtag.isEmpty ? "" : "（可変）", st.gpuL, st.gpuR, gapMs, HyperLabState.renderK * 100, dynTag) + real
                }
            }
        }
        if frozen { return }
        // 前の窓だけ描く（自動）で、さんぽの窓が前の時：この窓の画面はオフ（真っ暗を 1 回だけ出して、あとは描かない）
        // 1 つの窓の「さんぽ」の間も同じ（超球の画面はさんぽの景色の下に隠れている。計算・音はいつもの速さのまま）
        if (HyperLabState.hyperIdle || HyperLabState.walkModeNow) && !mapOnly {
            if !offShown, let dr = view.currentDrawable, let cb = queue.makeCommandBuffer() {
                let rp = MTLRenderPassDescriptor()
                rp.colorAttachments[0].texture = dr.texture; rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .store
                rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
                cb.makeRenderCommandEncoder(descriptor: rp)?.endEncoding(); cb.present(dr); cb.commit(); offShown = true
            }
            return
        }
        offShown = false
        // 地図（自分地図・下の地図）：重い時、おだやかな間は 1 コマおきに描く（小さい窓なので気づきにくい。見せ場は毎コマ）
        if overview && !mapOnly {
            let sameSize = view.drawableSize == mapSize
            if sameSize { mapOdd.toggle() } else { mapOdd = false }
            if HyperLabState.mapSkipNow(on: st.mapHalf, heavy: now < HyperLabState.mapHalfUntil, calm: mapCalm, odd: mapOdd, since: now - mapDrawT) { return }
            // 見せ場の優先（ノーマルモード）：赤玉・紫玉の交差（上の地図が大きくなる間）は、下の地図を 1 コマおきにして、ダイブ画面と自分地図を毎コマに
            if st.mapYield && now < Self.yieldUntil && !mini && mapOdd != ovMotion && now - mapDrawT < 0.1 { return }   // ダイブにゆずる（自分地図と下の地図はかわりばんこ）
            if Self.driving && Self.mapStagger { if (Self.driveTick + driveIdx) % 2 == 1 { return } }   // ヌルヌル作戦：間に合わない間は、地図を交互に休ませる（動きの計算は済ませてから）
            else if ovMotion && !st.m1Mode && st.hlPrio && st.splitP > 0 && mapOdd && now - mapDrawT < 0.1 { return }
            mapDrawT = now; mapSize = view.drawableSize
        }
        if side == .left {
            guard let dr = view.currentDrawable, let cb = queue.makeCommandBuffer() else { return }
            renderLeft(cb, into: dr.texture); timeGPU(cb); presentTracked(cb, dr); cb.commit(); m1Ballast(); return
        }
        guard let rpd = view.currentRenderPassDescriptor, let dr = view.currentDrawable, let cb = queue.makeCommandBuffer() else { return }
        dynStep(); if mainPane { Self.dynAny = dynOn }
        if st.dynRes && mainPane && !dynOn && !Self.fxNow && CACurrentMediaTime() - Self.laySizeT > 1.2 { fxPrep(dr.texture.width, dr.texture.height) }   // 走る間の自動：引きのばしの用意を先に（下げる瞬間に作るとガクッとなる）。窓の大きさが変わった直後は作らない（重い）
        labelLater.removeAll(); labelDefer = (fxHere || dvT > 0) && !wideNow
        defer { labelDefer = false }
        if fxHere && fxDraw(cb, rpd, dr.texture) {
        } else if dvT > 0 {
            // ダイブの間：マルチサンプルの絵を別の絵（mirTex）にまとめてから、鏡を広げて画面へ
            let W = dr.texture.width, H = dr.texture.height
            if mirTex == nil || mirTex!.width != W || mirTex!.height != H {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false)
                d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private; mirTex = device.makeTexture(descriptor: d)
            }
            guard let mt = mirTex else { return }
            rpd.colorAttachments[0].resolveTexture = mt
            guard let e = cb.makeRenderCommandEncoder(descriptor: rpd) else { return }
            encodeWith(cb, e, view.drawableSize); e.endEncoding()
            cardGrab(cb, mt)
            mirrorPass(cb, mt, dr.texture)
        } else {
            mirTex = nil
            guard let e = cb.makeRenderCommandEncoder(descriptor: rpd) else { return }
            encodeWith(cb, e, view.drawableSize); e.endEncoding()
        }
        drawLabelsLater(cb, dr.texture, fade: true)
        drawMini(cb, dr.texture)
        resolvePass(cb, view, dr.texture)
        if mainPane && st.paneBusy && HyperLabState.swapLogOn {   // 確かめ用：シースルーを描いたか（描けない時はその理由）を、寄りの記録へ
            var why = st.paneSeeA <= 0 ? "濃さ0" : Self.seeView == nil ? "窓なし" : (Self.seeView?.bounds.width ?? 0) <= 1 ? "幅0" : "描く"
            #if os(macOS)
            if let ev = Self.seeView { why += (ev.isHiddenOrHasHiddenAncestor ? "・隠れ" : "") + (ev.window == nil ? "・窓の外" : "") + String(format: "・不透明%.2f", ev.alphaValue) }
            if let ev = Self.seeView, let sv = ev.superview, let i = sv.subviews.firstIndex(of: ev) { why += "・上から\(sv.subviews.count - i)/\(sv.subviews.count)" }
            if let ev = Self.seeView {                                  // 外側の入れ物まで たどった本当の濃さ（SwiftUI は入れ物の層を透かす）
                var a: Float = 1, n: NSView? = ev
                while let x = n { a *= Float(x.alphaValue) * (x.layer?.opacity ?? 1); if x.isHidden { a = 0 }; n = x.superview }
                why += String(format: "・見え%.2f", a) + (st.paneSee ? "・合図on" : "・合図off")
                let id = ObjectIdentifier(ev); if Self.seeLastID != id { Self.seeLastID = id; why += "・新しい透け窓" }
            }
            #endif
            HyperLabState.swapNote("透け" + why, since: CACurrentMediaTime(), over: -1)
        }
        if mainPane && st.paneSeeA > 0, let ev = Self.seeView, ev.bounds.width > 1 {
            let bw = ev.bounds.width, bh = ev.bounds.height, want = CGSize(width: (bw * 0.7).rounded(), height: (bh * 0.7).rounded())   // 暗いので粗くてよい（右の窓の 2 割ほどの画素）
            if ev.autoResizeDrawable { ev.autoResizeDrawable = false }
            if ev.drawableSize != want { ev.drawableSize = want }
            if let ed = (ev.layer as? CAMetalLayer)?.nextDrawable(), seeRender(cb, ed.texture, Int(want.width), Int(want.height), rw: Double(view.bounds.width), rh: Double(view.bounds.height), lw: Double(bw), gap: Self.seeGap, b: st.paneSeeB) { cb.present(ed) }
        }
        if mainPane { panoStep(cb) }                                     // 360° の光のはがき：打ち上げの後の 6 コマで、まわりを 1 面ずつ撮る
        timeGPU(cb); presentTracked(cb, dr); cb.commit(); m1Ballast()
        if !overview && !diveWipe && side == .right && !mapOnly { Self.liveMain = self; Self.liveRightW = Double(view.bounds.width) }   // 右の画面の幅（点）：書き出しの文字を画面と同じ割合にする
        if (VideoExport.shared.recording || VideoExport.shared.keepLast || VideoExport.shared.armed) && !overview && !diveWipe && !mapOnly, let f = recordFrame() { VideoExport.shared.capture(f) }   // 記録している間・直前 1 分を覚える間：この画面の動きを 1 コマずつ覚える（描き直すのは止めたあと）
    }
    // ---- 動画の書き出し：16:9（1920×1080）で画面の裏でもう一度描く。ダイブ中は左上に小さく全体像の地図 ----
    var exMS: MTLTexture?, exDep: MTLTexture?, exOut: MTLTexture?, exCache: CVMetalTextureCache?, exOverview: HyperLabRenderer?, exOverview2: HyperLabRenderer?, exGlass: InsetGlass?
    // シースルー：右の窓の絵の左の続きを、右の窓と同じカメラ・同じ写し方で描く（右の窓の描き方は変えない）
    var seeAsp: Float? = nil, seeClip = matrix_identity_float4x4, seeMS: MTLTexture?, seeDep: MTLTexture?, seeOut: MTLTexture?, seeDst: MTLTexture?
    static weak var seeView: MTKView?
    static var seeLastID: ObjectIdentifier? = nil                       // 確かめ用：シースルーの窓が作り直されたか
    static let seeGap = 5.0                                            // 窓の仕切りの太さ（点）
    /// 書き出し：ダイブ画面を描く入れ物（レイアウトの右の大きな所）
    var exPaneTex: MTLTexture?
    /// 書き出し：「両方」の時のダイブ画面を w×h に描いた絵
    var exWipe: HyperLabRenderer?, exWipe1: HyperLabRenderer?
    /// 書き出し：左の 3D の球を w×h に描いた絵（左の窓と同じ描き方）
    var exBall: HyperLabRenderer?
    /// 書き出し：さんぽの景色を、記録したさんぽのカメラで w×h に描いた絵（さんぽの窓と同じ描き方。カメラは描く間だけ借りて戻す）
    var exWalkTex: MTLTexture?
    var liveT = 0.0, angT = 0.0
    /// 角度の読みを 0.5 秒ごとに（変わった時だけ。表示を変えるたびに窓の並べ直しが走るので、少なめに）
    var coordT = 0.0, coordP: SIMD4<Double>?, coordSpd = 0.0
    var livePass = PassCaption()
    func updateLive(_ now: Double) {
        // 走行中の座標（1 秒に 10 回）：S³ の上の x・y・z・w、アナ極からの角度、いちばん近い極、速さ（1 秒に進む角度）
        if now - coordT >= 0.1 {
            var cs = ""
            if st.coordOn && st.walk, let w = (wsrc)?() {
                let p = w.pos, en = st.poleEN, dtc = now - coordT
                if let p0 = coordP, dtc > 0 && dtc < 1 { let v = acos(max(-1, min(1, simd_dot(p, p0)))) / dtc; coordSpd += (v - coordSpd) * 0.35 }
                coordP = p
                let ana = acos(max(-1, min(1, p.w))) * 180 / .pi
                var bk = 0, bd = 9.0
                for (k, m) in FIXED.enumerated() { let d = acos(max(-1, min(1, simd_dot(p, m.c)))); if d < bd { bd = d; bk = k } }
                let pn = en ? MapRenderer.poleNameToEN(MapRenderer.poleName(FIXED[bk])) : MapRenderer.poleName(FIXED[bk])
                func f(_ v: Double) -> String { String(format: "%@%.3f", v < 0 ? "−" : "+", abs(v)) }
                cs = "S³  x \(f(p.x))  y \(f(p.y))  z \(f(p.z))  w \(f(p.w))" + (st.worldR < 0.9995 ? (en ? "   " : "   いる世界 ") + MapRenderer.worldTag(st.worldR) : "") + "\n"
                   + (en ? String(format: "from Ana %6.1f°   near %@ %5.1f°   v %.2f rad/s", ana, pn, bd * 180 / .pi, coordSpd)
                         : String(format: "アナ極から %6.1f°   近い極 %@ %5.1f°   速さ %.2f rad/s", ana, pn, bd * 180 / .pi, coordSpd))
            } else { coordP = nil }
            coordT = now
            if cs != st.live.coords { st.live.coords = cs }
            st.pushFireTag()                                               // 花火の札
            // 色の配合の札（なめらか）：自分のいる所を 0.005 きざみで（変わった時だけ書きかえる）
            if st.coordModel == 6 && st.mixOn && st.walk, let w = (wsrc)?() {
                let q = SIMD4<Double>((w.pos.x * 200).rounded() / 200, (w.pos.y * 200).rounded() / 200, (w.pos.z * 200).rounded() / 200, (w.pos.w * 200).rounded() / 200)
                if q != st.live.mix { st.live.mix = q }
                if !st.live.mixShow { st.live.mixShow = true }
            } else if st.live.mixShow { st.live.mixShow = false }
            if st.walk, st.passOn, let w = (wsrc)?() {
                let pc = livePass.update(w.pos, now, r: st.worldR)
                if pc.text != st.live.pass { st.live.pass = pc.text; st.live.passCol = pc.col }
                if abs(pc.a - st.live.passA) > 0.01 { st.live.passA = pc.a }
            } else if st.live.passA != 0 { st.live.passA = 0 }
            var noteTo = 0.0
            if st.noteOn, st.walk, st.diveT > 0.3, let w = (wsrc)?(), acos(min(1, abs(w.pos.w))) < 0.75 { noteTo = 1 }
            let na = st.live.noteA + (noteTo - st.live.noteA) * 0.35
            if abs(na - st.live.noteA) > 0.01 || (noteTo == 0 && st.live.noteA > 0) { st.live.noteA = na < 0.01 ? 0 : na }
        }
        // 左下の向きの札：つまみの帯が出ている間は毎コマ、ふだんは半秒ごと
        //   6 つ：W-X・W-Y・W-Z・X-Y と、3D のカメラの Y-Z（縦）・X-Z（横）
        let angNow: [Double] = [st.wxDeg, st.wyDeg, st.wzDeg, st.yaw * 180 / .pi, HyperLabState.norm(st.viewPitch) * 180 / .pi, HyperLabState.norm(st.viewYaw) * 180 / .pi]
        if st.live.angOpen && angNow != st.live.ang { st.live.ang = angNow }   // 左下のつまみの帯が出ている間は毎コマ
        else if st.live.angPanel > 0 && now - angT >= 0.1 && angNow != st.live.ang { angT = now; st.live.ang = angNow }   // 設定の「4D の向き」は 1 秒に 10 回（毎コマだとパネル全体の並べ直しが毎コマ走ってカクつく）   // 左下のつまみの帯・設定の「4D の向き」が出ている間は毎コマ
        var contM = 0
        for k in 0..<6 where st.contOn[k] { contM |= 1 << k }
        if contM != st.live.contMask { st.live.contMask = contM }
        let contV: [Double] = [st.contVX, st.contVY, st.contVZ, st.contVXY, st.contVYZ, st.contVXZ]
        if contV != st.live.contV { st.live.contV = contV }
        guard now - liveT >= 0.5 else { return }
        liveT = now
        let s = String(format: "左右（W-X）%+.0f°　前後（W-Y）%+.0f°　W-Z %+.0f°　面内（X-Y）%+.0f°", st.wxDeg, st.wyDeg, st.wzDeg, st.yaw * 180 / .pi)
        if s != st.live.angles { st.live.angles = s }
        let angR: [Double] = angNow.map { $0.rounded() }, liveR: [Double] = st.live.ang.map { $0.rounded() }
        if angR != liveR { st.live.ang = angNow }                          // 札の数字（1° きざみ）が変わった時だけ
        // 周回：目印が 2 つ以上ある時は目印で、なければ 8 つの極で数える（英語モードは Lap n）
        var lp = ""
        if let w = (wsrc)?(), (st.marksOn && w.marks.count >= 2) || (w.marks.count < 2 && st.polesMode > 0) || w.lap > 1 {
            lp = st.poleEN ? "Lap \(w.lap)" : "\(w.lap) 周目"
        }
        if lp != st.live.lap { st.live.lap = lp }
    }
    /// コマ数を動きに合わせる（iPhone の ProMotion のように）：見た目に関わる値が 0.6 秒変わらなければ 1 秒 10 コマに落とし、
    ///   どれかが変わったら（ドラッグ・自動の回転・スライダー・さんぽで歩く…）すぐ画面のいちばん速いコマ数に戻す
    func pace(_ view: MTKView, _ dt: Double) {
        let s = st
        #if os(macOS)
        // 窓のある画面のいちばん速いコマ数に合わせる（外の 144 Hz の画面から MacBook の 120 Hz の画面へ移った時など）。
        //   全部の画面のいちばん速い値（144）のままだと、120 Hz の画面で 144 を目指して届かず「遅い」と判断し、
        //   画質を下げ、コマ数も 144 の半分の 72（120 Hz を割り切れない）にして、カクカクになる
        let ssy = Self.screenSync(view.window?.screen), hz = ssy.hz
        if view.window?.screen != nil, hz > 0, hz != maxFPS || ssy.vrr != vrr {
            vrr = ssy.vrr; vrrLo = ssy.lo
            maxFPS = hz; moveFPS = hz; pN = 0; pT = 0; slowS = 0; fastS = 0; upWait = 3
            if owner && s.quality == 0 { HyperLabState.renderK = 1 }
            if !lowFPS { view.preferredFramesPerSecond = hz }
        }
        #endif
        #if os(macOS)
        let shiftNow = NSEvent.modifierFlags.contains(.shift) && !HyperLabState.cursorOnRight   // 右の超球の上では ⇧ は右の操作（アナロジー球の z の矢印などは出さない）
        if s.lzw == 6 {
            if side == .left && !overview {                              // 両方（新）：⇧ で Z-W の世界線へ。回したら離してもそのまま、ポンと押す（回さない）と元の世界へ
                if shiftNow && !shiftWas { eyeWasOn = s.zwEyeOn; zwAtPress = s.zw; if !s.zwEyeOn { pickZDir(); s.zwEyeOn = true } }
                if !shiftNow && shiftWas && eyeWasOn && abs(s.zw - zwAtPress) < 1e-6 { s.zwEyeOn = false }
                shiftWas = shiftNow
            }   // 両方（新）：⇧ を押している間だけ Z-W の世界線（y の所に z）。離すとつぶれた形へ
        } else if s.lzw == 7 {                                           // 軸入れかえ：⇧ を押すたびに、見える軸の組を 1 つ進める
            if side == .left && !overview { if shiftNow && !shiftWas { s.axViewStep() }; shiftWas = shiftNow }
        } else if s.p3 || s.lzw == 5 {                             // 投影（新）：⇧ の間だけ z の矢印（演出）。4D 変身：⇧ の間だけ 4D の見え方
            // アナロジーを捨てるモード：縦がもう z なので、⇧ で z の矢印は出さない（⇧ ドラッグで Z-W を回すのはそのまま）
            let eyeWant = shiftNow && !(s.p3 && s.wSwapNow())
            if side == .left && !overview && s.zwEyeOn != eyeWant { if shiftNow && s.lzw == 5 { s.d5Yaw = s.viewYaw; s.d5Pitch = s.viewPitch }; if shiftNow && s.p3 { s.p3Capture() }; s.zwEyeOn = eyeWant; if shiftNow && s.lzw == 5 { s.d5CamOn = true } }   // ⇧ を押した瞬間の右の角度をおぼえる
        } else if s.zwEyeOn && !shiftNow { s.zwEyeOn = false }             // ⇧ を離した：元の目（x・y・w）へ戻り始める
        #endif
        if side == .left && !overview { HyperLabState.leftViewSize = view.bounds.size }   // クリックで軸を化けさせる時の、画面の大きさ
        if mainPane { HyperLabState.rightViewSize = view.bounds.size; HyperLabState.faceHit = nil }   // 大きな右の窓だけ（左下のダイブ画面・地図の写しは 書かない：書くと つかめる場所が毎コマ消える）   // 切り口の面の場所は、ばっさりで描いた時だけ入る   // 右の札を押して w と入れかえる時の、画面の大きさ
        #if os(macOS)
        #endif
        s.alignStep()
        if side == .left && !overview && s.lzw == 8 && s.roundView && s.alignT0 < 0 { roundViewStep() }
        var sig: [Double] = [s.lViewYaw + s.lViewPitch * 3, s.p3 ? s.h3Prog() + Double(s.hoverAxis) * 7 + Double(s.hide3) * 3 + s.p3Cam().0 * 17 + s.p3Cam().1 * 19 : 0, s.p3 || s.lzw == 4 || s.lzw == 5 || s.lzw == 6 ? s.zwEyeNow() : 0, s.lzw == 5 ? s.d5CamK() : 0, s.extraR[0][0] + s.extraR[1][2] * 3 + s.extraR[2][3] * 5 + s.extraR[3][0] * 7 + s.extraR[0][1] * 11 + s.extraR[1][3] * 13, s.rot2L[0][0] + s.rot2L[0][1] * 3 + s.rot2L[0][2] * 5 + s.rot2L[1][2] * 7, s.lzw == 7 ? s.axViewNow() : 0, s.pitch, s.roll, s.yaw, s.zw, s.viewYaw, s.viewPitch, s.viewDist, s.sliceInK, s.leftDist, s.camW, s.gloss, s.glare ? 1 : 0,
                             Double(s.layers), Double(s.mode), Double(s.hemi), Double(s.lzw), s.cutOn ? 1 : 0, Double(s.cutRef), Double(s.cutSpine), s.cutAngDeg, s.cutWDeg, s.pullNow, s.cutSplit ? 1 : 0, Double(s.cut4Keep), Double(s.sliceGap), s.sliceThick, s.cutPhi, Double(s.cutKind), Double(s.planeDir), Double(s.planeAx), s.planeN.x + s.planeN.y * 3 + s.planeN.z * 7, s.cutPos, s.cutSweep ? 1 : 0, Double(s.cut4Axis), s.wireW, s.wireWMap, s.wireT, s.wireAuto ? 1 : 0, s.followOn ? 1 : 0, s.followSlack, s.followDrift, s.diveT,
                             s.axes ? 1 : 0, s.axPlus ? 1 : 0, s.axThin ? 1 : 0, s.walk ? 1 : 0, s.marksOn ? 1 : 0, Double(s.cursor), Double(s.ovCursor), s.starDepth, s.autoYaw, s.autoPitch, s.diveYawOff, s.divePitchOff, s.thirdK, s.chaseDistS, s.chasePitchS, s.chaseYawS, Double(s.depth4), s.depth4K, s.depth4On ? 1 : 0, s.symGlow ? 1 : 0, s.trailW, Double(s.trailCol), s.clearAhead ? 1 : 0, s.poleEN ? 1 : 0, s.diveThird ? 1 : 0, s.chaseDist, s.chasePitch, s.chaseYaw, Double(s.shellModeNow), Double(s.polesMode), Double(s.spaceMode), s.starsPct, s.spaceNow ? 1 : 0, s.diveSpace ? 1 : 0, s.diveSpaceMap ? 1 : 0, s.auto ? 1 : 0,
                             Double(view.drawableSize.width), Double(view.drawableSize.height),
                             s.worldR, s.drillK, s.rOnly ? s.rOnlyR : -1, s.knifeLon ?? -9, s.knifeOn ? 1 : 0, s.chaosOn ? 1 : 0, s.outlineRound ? 1 : 0, s.hintFixed ? 1 : 0, s.zwSwapK(), Double(s.hoverAxis), Double(s.rightHover), Double(s.axSel.reduce(0) { $0 * 5 + $1 + 1 }) + Double(s.axGrabK) * 0.01, s.swapFlash() ? 1 : 0]   // R の世界・ドリル・この R だけ・ナイフ・内核の演出
        if (s.walk || s.marksOn), let src = wsrc {
            let w = src(); let nHit: Int = w.hit.filter { $0 }.count
            let sigW: [Double] = [Double(w.trail.count), w.pos.x, w.pos.y, w.pos.z, w.pos.w, Double(w.marks.count), Double(nHit), Double(w.poles.count)]; sig += sigW
        }
        sig.append(s.groundOn ? 1 : 0); sig += [groundK, s.groundYaw, s.groundPitch]   // 地上へ入る・出る間と首振りも描き直す
        if s.groundOn, let src = wsrc { let w = src(); sig += [w.vL.x, w.vL.y, w.vL.z, w.vL.w, w.vU.x, w.vU.y, w.vU.z, w.vU.w] }   // 4D の地上：その場で向きを変えた時も描き直す
        if owner { HyperLabState.planWanted = s.walk && s.planOn; HyperLabState.railWanted = s.walk && s.railOn }
        if s.raceOn { sig.append(s.raceT) }                             // 芯の近道レースの間は描き続ける
        if s.fireOn { sig.append(CACurrentMediaTime()) }                  // 花火の間も描き続ける（止まっている時も彗星は飛ぶ）
        if s.drillOn || s.drillK > 0 || s.runOn || s.tunnelNow || (s.chaosOn && (s.worldR < 0.9995 || s.expandOn || s.fillOn || s.rOnly)) { sig.append(CACurrentMediaTime()) }   // ドリル・内核の演出（ゆらぐ・脈打つ）の間は描き続ける
        if flashing || s.paneBusy || s.diveT != (s.diveOn ? 1 : 0) || (side == .right && (diveWipe || s.lightWrap || s.diveT > 0.05)) || (side == .left && s.lightGhost && s.walk) || (s.walk && [1, 3, 4].contains(s.cursor)) || (HyperLabState.planWanted && HyperLabState.planActive) { sig.append(CACurrentMediaTime()) }   // 光の彗星を出している間も（すじが流れる）   // 光っている間・寄っている間（星がまたたく）は、止まっていても描き続ける                 // 当たった瞬間の光の間は、止まっていても描き続ける
        if s.unwarpT < 1 { sig.append(CACurrentMediaTime()) }   // ⇧ クリックで丸い球へもどる間も 描き続ける
        if flatK > 0.001 && flatK < 0.969 { sig.append(CACurrentMediaTime()) }   // 切り口が平らになる間も 描き続ける
        // ほんの少しの違い（計算の誤差）は「同じ」とみなす
        let moved = sig.count != lastSig.count || zip(sig, lastSig).contains { abs($0 - $1) > 1e-7 }
        // 動いている時のコマ数：ふだんは画面のいちばん速いコマ数。実際のコマ数が 2 秒続けて目標の 8 割に届かなければ（GPU があふれて
        //   コマを待つ間、ドラッグなどの操作も遅れてひっかかる）1 段下げ（画面の最高の 1/2・1/3…）、5 秒続けて余裕があれば 1 段上げてみる
        if owner { HyperLabState.boostWalk = s.diveFade > 0 }   // さんぽの窓を速くするのは、景色を右の大きな画面に重ねている間だけ（ふだんは 72 で十分。重ねる前に速くすると、ほかが詰まる）
        // コマ数の自動調整は、画面の半分（144Hz なら 72）より下げない。半端な速さ（80〜100）は 144Hz の画面でコマの間隔がそろわずカクついて見えるので、
        //   届かない時は、まず画質を下げ、それでも届かなければ画面の半分（一定の間隔）にする
        if owner { HyperLabState.walkBigShown = s.diveFade > 0.99 }
        if s.quality != 0 { HyperLabState.renderK = [1.0, 1.0, 0.75, 0.6][s.quality] }
        if owner && !s.wipeAuto && HyperLabState.sceneK != 1 { HyperLabState.sceneK = 1 }   // 景色の細かさの自動を切ったら、すぐ元の細かさへ
        // さんぽの静かモード（ファンを回さない）の時は、超球の窓も静かに：コマ数だけ、画面の速さを割り切れる 45 以上のいちばん遅い速さへ（144Hz → 48）。
        //   描く画素は減らさない（減らして引き伸ばすと、細い線と小さな星がにじんで、透けたように色が薄く見える）
        let quiet = s.hyperQ == 1 || (s.hyperQ == 0 && (HyperLabState.walkRendererGet?()?.set.quiet ?? false))
        if owner { HyperLabState.quietNow = quiet }
        let kMax = 1.0
        // 遅い時は、まず画質（描く画素の数）を下げ、それでも遅ければコマ数を下げる（ダイブ・追う間はコマ数は下げない）。余裕が戻ったら逆の順に上げる。
        //   画質を決めるのは左の画面だけ（同じ窓の両方が同じ値を使う）
        // 超球だけ（さんぽの窓は止める）の時は静かに：動かす時も画面の速さを割り切れる 60 以上のいちばん遅い速さまで（144Hz → 72、120Hz → 60）。ファンを回さない
        //   上限はいつも 60 くらい（画面の速さを割り切れる 60 以上のいちばん遅い速さ：120Hz → 60、144Hz → 72）。それ以上は見た目がほとんど変わらず、熱くなるだけ
        // 固定の画面：画面の速さの約数（hz ÷ 1・2・3…、30 以上）の中で自動に上げ下げ。上は画面の速さいっぱいまで（144Hz：144・72・48・36、95Hz：95・47・31、60Hz：60・30）。
        //   可変の画面：ねらい 60 のリアルタイム
        // フル／ハーフ（rateHalf）：画面の速さいっぱい（144Hz → 144）か、その半分（144Hz → 72、60Hz → 30）。可変の画面も同じ上限でリアルタイム
        let rateTop = max(30, s.rateHalf ? maxFPS / 2 : maxFPS)
        var top = vrr ? Self.aimFPS(hz: maxFPS, vrr: vrr, lo: vrrLo, want: rateTop) : rateTop
        if s.walk && [1, 3, 4].contains(s.cursor) && s.cometSpd < 0.03 && s.diveT == 0 { top = min(top, Self.aimFPS(hz: maxFPS, vrr: vrr, lo: vrrLo, want: 60)) }   // 彗星が止まっている時は 60 まで（なめらかなまま、少し静かに）
        if quiet { top = min(top, Self.aimFPS(hz: maxFPS, vrr: vrr, lo: vrrLo, want: 45)) }
        if !s.m1Mode && !isMapPane && Self.mainCap < top { top = max(40, Self.mainCap) }   // 地図優先：本編は地図に GPU をゆずる
        let lock30 = s.m1Mode && s.lock30
        // ノーマルモード・固定の画面：いつも画面の速さいっぱいをねらって、間に合わなければそのまま次の入れかえで出す（約数の段に下げない。間は少しゆれる）。
        //   M1 モードは今まで通り約数でそろえる。「足りない」を決めるのは 60 まで（144Hz で 144 に届かないだけで、ほかを下げないように）
        let fullRate = !s.m1Mode && !vrr
        let judge = fullRate ? min(moveFPS, Self.aimFPS(hz: maxFPS, vrr: false, lo: vrrLo, want: 60)) : moveFPS
        // 可変の画面は しばらずリアルタイム（描けたらすぐ出す）。30 ぴったりは「30 でそろえる」スイッチの時だけ（大きな窓だけ。地図はしばらない）。
        //   固定の画面は、画面の速さを割り切れる速さでそろえる（60Hz：60 → 30）
        // 画面とそろう速さ（ふつうのモードのダイブ・144 Hz や可変の画面）：大きな窓だけ、届く段でそろえる
        let evenWas = evenOn
        evenOn = !s.m1Mode && s.diveEven && mainPane && s.diveT > 0.5 && (vrr || maxFPS > 75) && !HyperLabState.hyperIdle
        let evTop = s.hideNavi && s.hideOv ? 72 : 60                       // フルサイズ（地図なし）だけ 72 まで
        if evenOn && !evenWas { evenAim = Self.evenRates(hz: maxFPS, vrr: vrr, top: evTop).first ?? 60; evenSlow = 0; evenT = CACurrentMediaTime() }
        if evenOn, let f = Self.evenRates(hz: maxFPS, vrr: vrr, top: evTop).first, evenAim > f { evenAim = f }   // 地図を出したら、すぐ上限まで下げる
        let stepNow = lock30 && !isMapPane ? 30 : (evenOn ? evenAim : 0)
        if stepNow > 0 { top = vrr ? stepNow : min(top, Self.aimFPS(hz: maxFPS, vrr: vrr, lo: vrrLo, want: stepNow)) }
        // 144 Hz・可変の画面のダイブ：地図はダイブ画面のねらいより速く描かない（地図が 80 コマ近く回って、ダイブ画面が 1 秒に 20 回しか呼ばれなかった。2026-12-20）。
        //   60 Hz の画面で、画面が地図を 60 でおさえていたのと同じ形に
        if mainPane { Self.mainEvenNow = evenOn ? evenAim : 0 }
        if isMapPane && !s.m1Mode && Self.mainEvenNow > 0 { top = min(top, vrr ? Self.mainEvenNow : Self.aimFPS(hz: maxFPS, vrr: false, lo: vrrLo, want: Self.mainEvenNow)) }
        // 可変の画面で本物の 60（ダイブ画面のねらいが 60 の時。地図もそろえる）：合図は刻みごと、描くのは 16.7 ms おき、出す間の下限 16.7 ms
        vrrGate = vrr && maxFPS > 60 && maxFPS % 60 != 0 && !lowFPS && !HyperLabState.hyperIdle && !VideoExport.shared.rendering
            && (mainPane ? (evenOn && evenAim == 60) : (isMapPane && !s.m1Mode && Self.mainEvenNow == 60))
        Self.lockNow = lock30
        presMin = stepNow > 0 && vrr && !lowFPS && !HyperLabState.hyperIdle ? 1 / Double(stepNow) - 0.0005 : 0   // 可変の画面は、出す間の下限でぴったりに   // 可変の画面は、出す間の下限で 33.3 ms ぴったりに   // 可変の画面は、出す間の下限で 33.3 ms にそろえる（固定の画面は画面の切りかわりでそろう）
        if vrrGate { presMin = 1.0 / 60 - 0.0005 }
        if HyperLabState.hyperIdle { top = Self.aimFPS(hz: maxFPS, vrr: vrr, lo: vrrLo, want: 15) }   // 前の窓だけ描く：さんぽの窓が前の間は画面オフ（計算だけゆっくり続ける）
        if wasIdle && !HyperLabState.hyperIdle { moveFPS = top; if !lowFPS { view.preferredFramesPerSecond = vrrGate ? maxFPS : moveFPS } }   // 超球の窓が前に戻ったら、すぐ元のなめらかさに
        wasIdle = HyperLabState.hyperIdle
        if moveFPS > top { moveFPS = top; if !lowFPS { view.preferredFramesPerSecond = vrrGate ? maxFPS : moveFPS } }
        if (vrr || fullRate) && moveFPS != top { moveFPS = top; if !lowFPS { view.preferredFramesPerSecond = vrrGate ? maxFPS : moveFPS } }
        if !lowFPS && !HyperLabState.hyperIdle && view.preferredFramesPerSecond != (vrrGate ? maxFPS : moveFPS) && vrr { view.preferredFramesPerSecond = vrrGate ? maxFPS : moveFPS }   // 本物の 60 の入り切り   // 可変の画面：段は使わず、いつもねらいの速さ（届かない分は画面が合わせる）
        if owner { HyperLabState.paneEvenFPS = moveFPS }
        let aimHere = lowFPS ? Self.idleFPS : moveFPS, pnHere = paneName
        if Self.paneAim[pnHere] != aimHere { Self.presLock.lock(); Self.paneAim[pnHere] = aimHere; Self.presLock.unlock() }                // 景色の窓も同じそろう速さで
        if !lowFPS {
            pN += 1; pT += dt
            // 0.5 秒ごとに数える（ダイブは 3 秒ほどなので、画質はすぐ下げる。上げるのはゆっくり＝ 2.5 秒続けて余裕がある時）
            if pT >= 0.5 {
                let got = Double(pN) / pT; pN = 0; pT = 0
                if owner && got < Double(judge) * 0.9 { HyperLabState.mapHalfUntil = CACurrentMediaTime() + 30 }   // 届かない間は、地図を 1 コマおきに
                // 画面とそろう速さ：届かない（0.5 秒 × 2 回）なら 1 段下げ、余裕が続けば 1 段上げてみる（上げてすぐ遅くなったら、次に上げるまでを倍に）
                if evenOn {
                    let n0 = CACurrentMediaTime(), rates = Self.evenRates(hz: maxFPS, vrr: vrr, top: st.hideNavi && st.hideOv ? 72 : 60)
                    evenSlow = got < Double(evenAim) * 0.93 ? evenSlow + 1 : 0
                    if evenSlow >= 2, let dn = rates.first(where: { $0 < evenAim }) {
                        if n0 - evenUpT < 3 { evenWait = min(40, evenWait * 2) } else if n0 - evenT > 30 { evenWait = 4 }
                        evenAim = dn; evenSlow = 0; evenT = n0
                    } else if got >= Double(evenAim) * 0.97 && n0 - evenT > evenWait, let up = rates.last(where: { $0 > evenAim }) {
                        evenAim = up; evenT = n0; evenUpT = n0
                    }
                }
                // 地図がダイブにゆずる：ダイブ画面（大きな窓）がねらいに届かない間は、地図を交互に 1 コマおきに
                if mainPane && st.mapYield && st.diveT > 0.5 && got < Double(judge) * 0.9 {
                    let n0 = CACurrentMediaTime()
                    if n0 >= Self.yieldUntil { Self.yieldHold = n0 - Self.yieldEnd < 2 ? min(30, Self.yieldHold * 2) : 3 }
                    Self.yieldUntil = max(Self.yieldUntil, n0 + Self.yieldHold); Self.yieldEnd = Self.yieldUntil
                }
                if got < Double(judge) * (vrr ? 0.82 : 0.92) { slowS += 1; fastS = 0 } else if got > Double(judge) * 0.94 { fastS += 1; slowS = 0 } else { slowS = 0; fastS = 0 }
                let lv = maxFPS / max(1, moveFPS), auto = s.quality == 0 && owner
                let autoFill = owner && s.fillAuto && (s.fillOn || s.expandOn)   // 内側の球層の自動（VBR）
                // さんぽの景色の画面（ワイプ・ダイブで重ねる景色）の細かさの自動：景色が動きながら描かれている間だけ
                let nowS = CACurrentMediaTime()
                let sceneOn = owner && s.wipeAuto && nowS - HyperLabState.sceneDrawT < 0.6
                if slowS >= 2 {
                    slowS = 0
                    if nowS - upT < 5 { upWait = min(60, upWait * 2) } else if nowS - downT > 30 { upWait = 3 }   // 上げてすぐ遅くなった：次に上げるのを倍待つ
                    downT = nowS
                    // 足りない時は、内側の球層の自動なら、まず内側の球層を 1 枚減らす（コマ数・画質は守る）。
                    //   次にコマ数を落として画質を守る（粗密・道を全部などで重い時も、絵はきれいなまま）。
                    //   コマ数がもう半分（60Hz なら 30）まで落ちていたら、自動の時だけ画質を 75% まで（それより下げると細い線がぼやけて混ざり、色がくすんで見える）
                    //   景色の画面が出ている時は、コマ数・超球の画質より先に、景色の細かさを下げる（動いている景色は、少し粗くても気づきにくい）
                    if autoFill && s.fillLayers > 1 { s.fillLayers -= 1 }
                    else if sceneOn && HyperLabState.sceneK > 0.501 {
                        let ns = HyperLabState.sceneKStep(HyperLabState.sceneK, cap: 1, slow: true)
                        HyperLabState.sceneK = ns.k; HyperLabState.sceneCap = ns.cap; HyperLabState.sceneCapT = nowS
                    }
                    else if !vrr && !fullRate, let dn = Self.evenDown(hz: maxFPS, cur: moveFPS) { moveFPS = dn; view.preferredFramesPerSecond = vrrGate ? maxFPS : moveFPS }
                    else if auto && !s.heavy && HyperLabState.renderK > 0.76 { HyperLabState.renderK = max(0.75, HyperLabState.renderK - 0.125) }
                } else if fastS >= 2 && (s.diveT == 0 || s.diveT == 1) && nowS - downT > upWait {     // 余裕が 1 秒続いたら戻す（画質を先に、次にコマ数）
                    fastS = 0
                    if auto && HyperLabState.renderK < kMax - 0.001 { HyperLabState.renderK = min(kMax, HyperLabState.renderK + 0.125); upT = nowS }
                    else if lv > 1 && maxFPS / (lv - 1) <= top { moveFPS = maxFPS / (lv - 1); view.preferredFramesPerSecond = vrrGate ? maxFPS : moveFPS; upT = nowS }
                    // 景色の細かさは、超球の画質とコマ数が戻ってから少しずつ（下げた時の値の少し下まで。30 秒たったら、また 1 まで試す）
                    else if sceneOn && HyperLabState.sceneK < min(1, nowS - HyperLabState.sceneCapT > 30 ? 1 : HyperLabState.sceneCap) - 0.001 {
                        HyperLabState.sceneK = HyperLabState.sceneKStep(HyperLabState.sceneK, cap: nowS - HyperLabState.sceneCapT > 30 ? 1 : HyperLabState.sceneCap, slow: false).k
                    }
                    // コマ数・画質がいっぱいに戻ってから、GPU に 4 割の余裕があれば内側の球層を 1 枚増やす（上限は R ＝ 1 の層の数）
                    else if autoFill && s.fillLayers < max(2, s.layers) && (s.gpuL + s.gpuR) * (HyperLabState.m1On ? Double(HyperLabState.m1K) : 1) < 1000 / Double(top) * 0.6 { s.fillLayers += 1 }
                }
            }
        } else { pN = 0; pT = 0; slowS = 0; fastS = 0 }
        if moved || !s.adaptive || s.shotOn {                          // 視点切りかえは止まっている間もコマ数を落とさない（次の切りかえが遅れないように）
            lastSig = sig; stillT = 0
            if lowFPS { lowFPS = false; view.preferredFramesPerSecond = vrrGate ? maxFPS : moveFPS }
        } else {
            stillT += dt
            if !lowFPS && stillT > Self.idleAfter { lowFPS = true; view.preferredFramesPerSecond = Self.idleFPS }
        }
    }
    /// 左の輪：縦横 2 倍の大きさに 4 倍のマルチサンプルで描いて（1 画素に 16 点）、4 点を混ぜて縮める。細い管のふちと照り返しの筋がギザギザしない。
    ///   マルチサンプルの絵と奥行きは、GPU の中の小さな記憶（タイル）だけで済ませる（memoryless。大きな記憶を使わない）
    func renderLeft(_ cb: MTLCommandBuffer, into target: MTLTexture) {
        let W = target.width * Self.leftSS, H = target.height * Self.leftSS
        if ssTex == nil || ssTex!.hi.width != W || ssTex!.hi.height != H {
            var memless = true
            #if os(macOS)
            memless = device.supportsFamily(.apple7) || device.supportsFamily(.apple6)
            #endif
            func tex(_ f: MTLPixelFormat, ms: Bool) -> MTLTexture? {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: W, height: H, mipmapped: false)
                if ms { d.textureType = .type2DMultisample; d.sampleCount = msHere; d.usage = [.renderTarget]; d.storageMode = memless ? .memoryless : .private }
                else { d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private }
                return device.makeTexture(descriptor: d)
            }
            guard let ms = tex(.bgra8Unorm, ms: true), let dep = tex(.depth32Float, ms: true), let hi = tex(.bgra8Unorm, ms: false) else { return }
            ssTex = (ms, dep, hi)
        }
        guard let s = ssTex else { return }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = s.ms; rp.colorAttachments[0].resolveTexture = s.hi
        rp.colorAttachments[0].loadAction = .clear; rp.colorAttachments[0].storeAction = .multisampleResolve
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 3 / 255, green: 7 / 255, blue: 18 / 255, alpha: 1)
        rp.depthAttachment.texture = s.dep; rp.depthAttachment.loadAction = .clear; rp.depthAttachment.storeAction = .dontCare; rp.depthAttachment.clearDepth = 1
        guard let e = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        encodeWith(cb, e, CGSize(width: W, height: H)); e.endEncoding()
        let fp = MTLRenderPassDescriptor()
        fp.colorAttachments[0].texture = target; fp.colorAttachments[0].loadAction = .dontCare; fp.colorAttachments[0].storeAction = .store
        guard let f = cb.makeRenderCommandEncoder(descriptor: fp) else { return }
        f.setRenderPipelineState(dsPipe); f.setFragmentTexture(s.hi, index: 0); f.hlDraw(type: .triangle, vertexStart: 0, vertexCount: 3); f.endEncoding()
    }
    /// 形を（変わっていれば）作り直して、描く命令を積む
    func encode(_ e: MTLRenderCommandEncoder, _ sz: CGSize) {
        // アナロジーを捨てるモード：右の超球（ダイブの画面・書き出しも）を描く間だけ、回転を全部かけたあとに Z-W を足す（歩く人・札も一緒に）。
        //   地図は自分の向きで描くのでそのまま。保存する角度は変えない
        let zwOutKeep = st.zwOut
        st.zwOut = side == .right && !overview ? st.zwRightAdd() : 0
        p3Serial &+= 1; p3Live = true
        defer { st.zwOut = zwOutKeep; p3Live = false }
        // ポリゴンカットを押した：今の手前の経度を決めて、網目を作り直す。決めるのは大きな超球の係だけ
        //   （ダイブ画面・地図の係も超球を描くが、カメラの向きがちがう。全員が決めると、最後の係のカメラで大きな超球が切られる）
        if side == .right && !overview && !diveWipe && st.polyArm != polyArmSeen {
            polyArmSeen = st.polyArm
            // ウェブ版と同じ：今こちら（カメラ）の向きを超球の座標へ戻して、殻の経度（y 軸のまわり。SphereGeometry：x ＝ −cosφ、z ＝ sinφ）で手前の経度を決める。
            //   切るのは殻ごとの経度なので、4D で回しても、どの殻も同じすいかの 1 切れのまま（上から見ると扇形に開く）。真上・真下から見ている時は前の経度のまま
            //   4D の向きは今の角度から（effM はこのあと diveSetup で決まるので、ここではまだ前のコマのまま）
            let Bv = camBasis().3, o = SIMD4(SIMD3(Bv.x, Bv.y, Bv.z), 0)
            let m = simd_double4x4(columns: (xf(SIMD4(1, 0, 0, 0)), xf(SIMD4(0, 1, 0, 0)), xf(SIMD4(0, 0, 1, 0)), xf(SIMD4(0, 0, 0, 1)))), ob = m.transpose * o
            if let a = st.spineAngle(ob) { st.cutPhi = a }                // 芯の面のまわりの角度（ふだんの芯 W-Y なら殻の経度）
            st.planeN = simd_normalize(Bv)                                // 平面のポリゴンカット：手前を向いた平面（そのあとは超球の座標に固定）
        }
        let key0 = side == .left ? (st.lzw == 6 ? String(format: "zd%.4f,%.4f,%.4f,", st.zwDir.x, st.zwDir.y, st.zwDir.z) : "") + (st.p3 || st.lzw == 5 ? String(format: "lc%.4f,%.4f,", st.lViewYaw, st.lViewPitch) : "") + (st.p3 ? String(format: "p3%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,", st.p3Cam().0, st.p3Cam().1, st.pitch, st.roll, st.yaw, st.h3Q().vector.x, st.h3Q().vector.y, st.h3Q().vector.z, st.h3Q().vector.w) : "") + (st.p3 && st.extraR != matrix_identity_double4x4 ? String(format: "eR%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,", st.extraR[0][1], st.extraR[0][2], st.extraR[0][3], st.extraR[1][2], st.extraR[1][3], st.extraR[2][3]) : "") + (st.lzw == 6 ? "zs\(st.zwSign)," : "") + (st.lzw == 7 ? String(format: "ax%.4f,%.5f,%.5f,%.5f,", st.axViewNow(), st.pitch, st.roll, st.yaw) : "") + (st.lzw == 4 && st.zwBack == 2 ? String(format: "sil%.4f,%.4f,%.5f,%.5f,%.5f,", st.lViewYaw, st.lViewPitch, st.pitch, st.roll, st.yaw) : "") + (st.lzw == 4 || st.lzw == 6 ? String(format: "eye%.4f,%d,%.4f,", st.zwEyeNow(), st.zwAxis, st.zwPsi) + (st.lzw == 6 && st.zwEyeNow() > 0 ? "\(st.pitch),\(st.roll),\(st.yaw),\(st.camW),\(st.zwFace)," : "") : st.lzw == 5 ? String(format: "4d%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.5f,%.5f,%.5f,%.5f,", st.pitch, st.roll, st.yaw, st.zwEyeNow(), st.d5Yaw, st.d5Pitch, st.camW, st.d5CamK(), st.extraR[0][0] + st.extraR[1][2], st.extraR[2][3] + st.extraR[0][1], st.extraR[3][0] + st.extraR[1][3], st.extraR[2][0] + st.extraR[3][2]) : "") + "\(st.zw),\(st.layers),\(st.hemi),\(st.lzw),\(st.axes),\(st.shellModeNow)" + (st.lonOn ? ",lon\(st.coordModel)" : st.coordModel == 6 ? ",sm" : "") : "\(heavyHere),\(st.c120Ring),\(st.layers),\(st.hemi),\(st.shellModeNow)" + (st.lonOn ? ",lon\(st.coordModel)" : st.coordModel == 6 ? ",sm" : "")
        let key = (side == .right && st.poleBalls ? String(format: "pb%.3f,", st.poleBallK) : "") + (st.gridPoleZ ? "pz," : "") + (side == .right && m1Here ? "m1," : "") + (side == .right && (st.wireHalfNow || st.m1Mode) ? (st.wireLOD ? "dwl," : "dw,") : "") + (side == .right && overview && st.mapWireHalf ? "mh," : "") + (side == .left && st.p3 ? String(format: "lp%.4f,", st.lPerspK()) : "") + (side == .left && st.lzw == 8 && st.outlineRound ? "oR," : "") + (side == .left && st.p3 && st.hintFixed ? "hF," : "") + key0   // 輪郭の外側を円に：切りかえたら作り直す
        let keyP: String = st.pickNow ? st.pickKey + key : key
        if builtKey != keyP {
            builtKey = keyP
            let tBuild = CACurrentMediaTime()
            defer { HyperLabState.swapNote("形づくり", since: tBuild, over: 0.004) }
            if side == .left { buildLeft() } else { buildRight() }
            func buf(_ a: [HLVert]) -> MTLBuffer? { a.isEmpty ? nil : a.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) } }
            triBuf = buf(tris); glassBuf = buf(glass); lineBuf = buf(lines); rotLineBuf = buf(rotLines); rotGlowBuf = buf(rotGlow)
        }
        lastSz = sz
        let asp = seeAsp ?? Float(sz.width / max(1, sz.height))          // シースルーは右の窓と同じ写し方で、その隣を描く
        var u = HLUni()
        // ダイブ（右）：超球の向き・4D のカメラ・視野を、景色と同じへ。左右を鏡に（景色の右・上・前と、画面の右・上・奥をそろえるため。超球の外の姿はほぼ左右対称）
        diveSetup()
        if side == .right && dvFade > 0.995 { return }              // 景色に入りきった：上に重ねた景色で隠れるので、超球は描かない（軽く）
        if drawTunnel(e, sz, asp) { return }                         // トンネル（超球ラン・トンネルで見るドリル）：自分を通る 4D の断面だけを描く
        if side == .right && dvT > 0 {
            let (_, e2) = Self.diveEase(dvT), cv = coverNow(), f0 = Self.fitFov(Self.rightFov, asp * Float(1 - cv)), fv1 = f0 + (Float(diveFov) - f0) * Float(e2)   // 終わりは景色と同じ視野
            let fov = panoFace != nil ? 90 : fv1 + (Self.fitFov(80, asp * Float(1 - cv)) - fv1) * Float(mapLikeK * mapLikeK * (3 - 2 * mapLikeK) * e2)   // ショーカメラ D（ズーム）は広角（80°）
            u.mvp = layClip * seeClip * coverClip(cv * (1 - e2)) * Self.persp(fov, asp) * view3()             // 鏡は描いたあとで（mirf。なめらかに広げる）
            lastFov = Double(fov); lastAsp = Double(asp)
            var jt = matrix_identity_float4x4
            if HLClock.jitterPx != .zero { jt.columns.3 = SIMD4<Float>(HLClock.jitterPx.x * 2 / Float(max(1, lastSz.width)), -HLClock.jitterPx.y * 2 / Float(max(1, lastSz.height)), 0, 1) }
            wideStep(&u, asp, Float(fov), jt * layClip * seeClip)
        } else { let cv = coverNow(), fv0 = Self.fitFov(side == .right ? Self.rightFov : 45, asp * Float(1 - cv)), fv = fv0 + (max(fv0, Self.sliceInFov) - fv0) * Float(sliceInNow); u.mvp = layClip * seeClip * coverClip(cv) * Self.persp(fv, asp) * view3(); lastFov = Double(fv); lastAsp = Double(asp) }
        flowT = side == .right && panoFace == nil ? st.flowAngle : nil         // 風景花火（ダイブでも、外から見る時も）
        if let t = flowT {
            u.fishL.z = 1
            if dvT > 0, let w = esrc?().pos { u.me = SIMD4<Float>(simd_normalize(w)); u.fishL.z = 1 + Float(Self.sm01(abs(sin(t)) / 0.2) * Self.diveEase(dvT).1) }
            u.fishL.w = Self.flowNearW
        }
        if HLClock.jitterPx != .zero {                                   // 書き出しで重ねる 1 枚：画面の上で 1 画素より小さくずらす
            var T = matrix_identity_float4x4
            T.columns.3 = SIMD4<Float>(HLClock.jitterPx.x * 2 / Float(max(1, lastSz.width)), -HLClock.jitterPx.y * 2 / Float(max(1, lastSz.height)), 0, 1)
            u.mvp = T * u.mvp
        }
        if mini { lastMVP = u.mvp }
        if side == .left { let m = leftRot(); u.model = simd_float4x4(SIMD4<Float>(SIMD3<Float>(m.columns.0), 0), SIMD4<Float>(SIMD3<Float>(m.columns.1), 0), SIMD4<Float>(SIMD3<Float>(m.columns.2), 0), SIMD4(0, 0, 0, 1)) }
        // 照り返しライト（visual-fx の shineRig と同じ置き方）：主光は カメラから見て左 30°・上 33°、逆光は 右うしろ 168°・上 23°。カメラについて回る
        let (eye, R, Up, B) = camBasis()
        let (lR, lU, lB) = panoFace == nil ? (R, Up, B) : { let f = FireShot.face(5); return (f.r, f.u, f.b) }()   // 360° の写真：光はどの面も同じ向きから（つなぎ目で明るさがとばない）
        func dir(_ az: Double, _ el: Double) -> SIMD4<Float> {
            let a = az * .pi / 180, l = el * .pi / 180
            return SIMD4(SIMD3<Float>(simd_normalize(lR * (sin(a) * cos(l)) + lU * sin(l) + lB * (cos(a) * cos(l)))), 0)
        }
        if panoFace != nil { u.fishL.y = 1 }
        u.eye = SIMD4(SIMD3<Float>(eye), 1); u.key = dir(-30, 33); u.rim = dir(168, 23)
        u.camR = SIMD4(SIMD3<Float>(R), 0); u.camU = SIMD4(SIMD3<Float>(Up), Float(HLClock.now().truncatingRemainder(dividingBy: 1000)))   // camU.w：時間（秒。宇宙の布リボンの照り返しの またたき）
        if side == .right && !overview && !diveWipe && dvT == 0 { knifeMVP = u.mvp; knifeStep(u.mvp, knifeSizeOverride ?? paneView?.bounds.size ?? .zero) }   // ナイフ：切り欠きを動かす（このあとの切り方に入る）
        u.g = SIMD4(Float(max(0, st.gloss)), st.glare && st.gloss > 0 ? 1 : 0, 1, 0)
        if side == .right && (st.glareAuto || (!overview && dvT == 0)) { let k = tickGlint(eye, R, Up, { let k = dir(-30, 33); return SIMD3<Double>(Double(k.x), Double(k.y), Double(k.z)) }()); u.g.x *= k; u.g.y *= k; u.eye.w = k }   // 固定の光はそのまま k 倍（eye.w）
        if side == .right && dvT > 0 { let k = Float(1 - Self.diveEase(dvT).1); u.g.x *= k; u.g.y *= k }   // ダイブ：近づくほど照り返し・グレアを消す（景色には無いので）
        if side == .right && (st.shellModeNow == 1 || st.shellModeNow == 2) { u.g.x *= 0.18; u.g.y *= 0.18 }   // 4 方向レインボー・軸の色：殻が 4 倍重なるので、照り返しの白いぼやけを弱く
        e.setCullMode(.none)
        planeCut(&u)
        // 宇宙モード：さんぽと同じ（さんぽで宇宙の背景を入れている時）か、入
        let wk = (wsrc)?()
        // 追いかけ輪切り：刃の位置を 彗星の場所へ（大きな右の窓だけが決める）。少しだけ遅れて なめらかに追う
        if mainPane && st.cutFollow && st.cutOn && st.cutKind == 2, let w = wk {
            let v: SIMD4<Double> = effM * (w.pos * walkK), tgt: Double = max(-1, min(1, v[max(0, min(3, st.cut4Axis))]))
            let t = nowT, first = followT == 0, dt = max(0, min(0.1, t - followT)); followT = t
            let k: Double = first || dt <= 0 || abs(tgt - st.cutPos) > 0.5 ? 1 : 1 - exp(-dt * 18)   // 大きく飛んだ時（走り直し）は すぐ合わせる
            if abs(tgt - st.cutPos) > 1e-9 { st.cutPos += (tgt - st.cutPos) * k; st.version &+= 1 }
        }
        let spaceBase: Bool = st.spaceMode == 1 || (st.spaceMode == 0 && (wk?.space ?? false))
        // ダイブは必ず宇宙：この窓がダイブの絵（寄った右の画面・左下のダイブ画面）か、ダイブ中の地図（自分地図・下の地図）なら、設定が切でも宇宙モードで。
        //   描き終わったら 元の値へ戻す（ほかの窓・パネルは 宇宙の設定そのままを見る）
        st.spaceNow = spaceBase || (st.diveSpace && ((overview && st.diveSpaceMap) || (side == .right && dvT > 0)))
        defer { st.spaceNow = spaceBase }
        if st.spaceNow, panoFace == nil, let bg = spaceBackground(sz) {   // 360° の写真には、画面に固定の背景を入れない（面ごとに同じ絵がくり返すので）
            e.setRenderPipelineState(bgPipe); e.setDepthStencilState(depthAlways); e.setFragmentTexture(bg, index: 0)
            e.hlDraw(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        drawSanpoSky(e, late: false)                                      // さんぽと同じ星の空（実験）：殻より奥に
        if groundNow && groundK > 0.001, let w = wk, simd_length(w.vL) > 0.5 {   // 4D の地上：空（地平線ぎわの薄明かり）と地面の空気
            var hy = groundHorizon(w, u.mvp), gk = SIMD4<Float>(Float(groundK), st.spaceNow ? 1 : 0, 0, 0)
            e.setRenderPipelineState(gskyPipe); e.setDepthStencilState(depthAlways)
            e.setFragmentBytes(&gk, length: MemoryLayout<SIMD4<Float>>.stride, index: 0); e.setFragmentBytes(&hy, length: MemoryLayout<Float>.stride * 64, index: 1)
            e.hlDraw(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        if side == .left, !rings.isEmpty, let mb = ringMesh {
            var ul = u; ul.g.z = 1; ul.g.w = 1
            e.setRenderPipelineState(ringPipe); e.setDepthStencilState(depthWrite)
            e.setVertexBuffer(mb, offset: 0, index: 0); e.setVertexBytes(&ul, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&ul, length: MemoryLayout<HLUni>.stride, index: 1)
            rings.withUnsafeBytes { b in
                if b.count <= 4096 { e.setVertexBytes(b.baseAddress!, length: b.count, index: 2) }
                else if let buf = device.makeBuffer(bytes: b.baseAddress!, length: b.count, options: .storageModeShared) { e.setVertexBuffer(buf, offset: 0, index: 2) }
            }
            e.hlDraw(type: .triangle, vertexStart: 0, vertexCount: ringMeshCount, instanceCount: rings.count)
        }
        if let b = triBuf {
            e.setRenderPipelineState(opaquePipe); e.setDepthStencilState(depthWrite); u.g.z = 1; u.g.w = 1
            e.setVertexBuffer(b, offset: 0, index: 0); e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
            e.hlDraw(type: .triangle, vertexStart: 0, vertexCount: tris.count)
        }
        if side == .right {
            // 右：層の順に「殻の面（奥行きは書かない）→ その層の線（奥行きを書く）」。ウェブ版（three.js の透明な物の描く順）と同じ。
            //   線が奥行きを書くので、あとの層の面に線が埋もれない。4D の回転・遠近は GPU で（回す行列だけ渡す）
            guard let rb0 = rBase, let rc = rCol, let ri = rIdx, let rbw0 = rBaseW, let riw = rIdxW else { return }
            let rb = flowed(rb0, 0, mesh: rMesh), rbw = rbw0 === rb0 ? rb : flowed(rbw0, 1, mesh: rMeshW)   // 風景花火：点の表ごと飛ばす
            let n = st.layersNow, dens = Float(min(1, 12 / Double(n)))
            let md = st.coordModel == 6 ? 2 : st.mode                     // なめらか（境目なし）：網目の線は出さない（半透明と同じ）
            let solidA: Float = md == 1 ? 0 : (md == 2 ? min(0.85, 0.22 * 1.5 * dens) : 0.22 * dens)
            let wireA: Float = md == 2 ? 0 : min(0.95, 0.22 * (md == 1 ? 3.5 : 2.8) * dens)
            // 遠くだけ線を半分（ダイブ画面・右の超球。M1 モードも）：1 本おきの線を、自分からのきょり 0.3R〜0.6R でうすくして、その先は描かない（線の帯は頂点で、M1 の面の中の線は画素で）
            let R3l = Float(Self.R * Self.SCALE), lodOn = st.wireLOD && (st.wireHalfNow || st.m1Mode) && !overview && side == .right && rLineK == 1
            // w：自分地図で、アナ・カタとすれちがう瞬間の線の光（0〜1。アナ・カタのまわりの線だけ、少し明るく・少し太く）
            var lodV = SIMD4<Float>(lodOn ? (Self.lodPlain ? 2 : 1) : 0, 0.3 * R3l, 0.6 * R3l, overview && !ovMotion ? Float(naviFlash) : 0)
            let m = effM
            do {                                                         // 切り口をまっすぐ：ばっさりで x′・y′・z′ を切る時だけ（w′ は もともと本物の丸い切り口）
                let on = side == .right && !overview && dvT == 0 && st.cutOn && st.cutKind == 2 && st.cut4Keep == 1 && st.cutFlat && st.cut4Axis < 3
                let now = HLClock.now(), dt = flatTime > 0 ? min(0.1, now - flatTime) : 0.1; flatTime = now
                if on { flatAx = st.cut4Axis; flatC = st.cutPos * Self.R }
                // 0.97：ほんの少しだけふくらみを残す（切り口の球は平らにすると 手前の半分と奥の半分が同じ平面に重なって ちらちらする。3% のふくらみで 4D の目に近い半分が前に）
                let tgt = on ? 0.97 : 0.0
                flatK += (tgt - flatK) * min(1, dt * 7); if abs(flatK - tgt) < 0.002 { flatK = tgt }
                if Self.instantAnim { flatK = tgt }
            }
            var hg = HLRight(), hl = HLRight()
            hg.m4 = simd_float4x4(SIMD4<Float>(m.columns.0), SIMD4<Float>(m.columns.1), SIMD4<Float>(m.columns.2), SIMD4<Float>(m.columns.3)); hl.m4 = hg.m4
            let sp = st.spaceNow
            let demoK = Float(overview ? 1 : st.demoGlass), demoL = 1 + 1.1 * (1 - demoK)   // デモで透かす分、色は明るくして、暗く沈まないように
            hg.q = SIMD4(demoL, solidA * (sp ? (st.coordModel == 5 ? 0.55 : st.coordModel == 6 ? 0.6 : 0.22) : 1) * demoK, Float(effCamW), Float(Self.SCALE)); hl.q = SIMD4(1.4 * demoL, wireA * (sp ? Float(HyperLabState.spaceWire) : 1) * Float(1 - st.wireT) * demoK, Float(effCamW), Float(Self.SCALE))
            hg.d.x = Float(effClamp); hl.d.x = Float(effClamp)
            hl.d.y = Float(HyperLabState.wireBackGray); hl.d.z = Float(HyperLabState.wireBackDark)   // 宇宙：殻と網目は控えめに（中の星が見えるよう）
            hg.r = SIMD4(Float(Self.R), Float(rMesh), 0, 0); hl.r = SIMD4(Float(Self.R), Float(rMeshW), 0, 0)
            hzK = 0
            if groundNow, let w = wsrc?() { hzPos = w.pos }
            if side == .right && !overview && dvT > 0 && (Self.hzForce || (HyperLabState.walkRendererGet?()?.set.horizon ?? false)), let w = esrc?() {
                hzK = Self.diveEase(dvT).1; hzPos = w.pos
            }
            hg.bc = SIMD4(Float(hzK), groundNow ? Float(groundK) : 0, Float(Self.groundH), 0); hg.hp = SIMD4<Float>(hzPos); hg.gf = SIMD4<Float>(gF); hg.tr = SIMD4<Float>(effTr)
            hl.bc = hg.bc; hl.hp = hg.hp; hl.gf = hg.gf; hl.tr = hg.tr
            hg.fl = SIMD4(Float(flatK), Float(flatAx), Float(flatC), 0); hl.fl = hg.fl
            if groundNow { let k = Float(1 - groundK); hg.e.x *= k; hg.e.y *= k; hl.e.x *= k; hl.e.y *= k }   // 4D の地上：4D の奥行きのかすみ・ぼかしは使わない（奥行きの向きがちがう）
            // 自分のいる所の近くの殻・網目を濃く（さんぽの跡を出している時。4 方向・4 軸は強め、ほかは控えめ）
            if st.walk, let w = esrc?() {
                let k: Float = (st.shellModeNow == 1 || st.shellModeNow == 2) ? 1 : 0.6
                hg.s = SIMD4<Float>(w.pos); hg.t.x = k; hl.s = hg.s; hl.t.x = k
                // ヘッドライト（ダイブの景色の時だけ）：彗星から遠い殻・網目ほど暗く（遠くは闇に溶ける）
                let hd = Float(Self.diveEase(dvT).1); hg.t.y = hd; hl.t.y = hd
                // 矢印の明かり：予定の道の 0.06・0.12・0.18・0.24 先（ダイブの時だけ）
                if HyperLabState.arrowLight && st.planOn && hd > 0.3 && w.plan.count >= 2 {   // 矢印の明かり（いまは切ってある：殻の色が白く飛ぶので）
                    var acc = 0.0, out: [SIMD4<Float>] = [], want = [0.06, 0.12, 0.18, 0.24], wi = 0
                    for i in 1..<w.plan.count where wi < want.count {
                        acc += simd_length(w.plan[i] - w.plan[i - 1])
                        if acc >= want[wi] { out.append(SIMD4<Float>(w.plan[i])); wi += 1 }
                    }
                    while out.count < 4 { out.append(.zero) }
                    for h in [0, 1] { var r = h == 0 ? hg : hl; r.a0 = out[0]; r.a1 = out[1]; r.a2 = out[2]; r.a3 = out[3]; r.t.w = hd; if h == 0 { hg = r } else { hl = r } }
                }
                let hf = w.head ?? w.vL, fwd = hf - w.pos * simd_dot(hf, w.pos)
                if simd_length(fwd) > 1e-9 { hg.f = SIMD4<Float>(simd_normalize(fwd)); hl.f = hg.f }
            }
            // 4 方向レインボー：網目の線は、極に近い殻でも前より濃くしない（濃くすると、奥のかすみで暗くした線が黒い線になって上に重なる）。r.z：網目の濃さの上限
            //   宇宙の時は、網目と殻をもう少し透明に（中の星屑が見えるように）
            if st.shellModeNow == 1 && shellFams(left: false).count > 1 { hl.r.z = sp ? 0.28 : 0.45; if sp { hg.q.y *= 0.7 } }   // 軸の色（4 軸）は色が組ごとに違うので、足し合わせると白く混ざる。網目は前のまま
            //   ダイブで寄るほど、網目と殻をさらに透明に（中の星屑の景色を主役に）
            if st.coordModel == 5 { hl.r.z = sp ? 0.5 : 0.7 }                // 正 120 胞体：4 方向レインボーと同じ光の線（重なるほど明るく、暗い色も光らせる）
            // なめらか：殻の色を 4 軸の色まぜの式で。sm.w：殻のふち（横から見ている所）を透かす（殻ごとの丸い輪郭が消えて、もやの玉のようにつながる）
            if st.coordModel == 6 { hg.sm = SIMD4(1, 0.55, 0.82, 1); hl.sm = hg.sm }
            if hl.r.z > 0 { hg.r.z = 1 }                                     // 殻のふちを少し濃く（hrv）
            else if st.shellModeNow == 0 && st.coordModel != 6 { hg.t.z = 1 }                       // ふつうのレインボー：斜めから見た殻を濃く（hrv）
            if hl.r.z > 0 && dvT > 0 { let dz = Float(Self.diveEase(dvT).1); hl.r.z *= 1 - 0.35 * dz; hg.q.y *= 1 - 0.15 * dz }
            // 4D の遠近：ダイブで寄るほど弱める（寄った所は景色と同じに）
            let dk = st.depth4On ? Float(st.depth4K * (1 - Self.diveEase(dvT).1)) : 0
            hg.e = SIMD4(st.depth4 == 1 || st.depth4 == 3 ? dk : 0, st.depth4 >= 2 ? dk : 0, 0, Float(max(naviBall, ovBall))); hl.e = hg.e
            hg.d.w = 3; hl.d.w = 3
            if naviHole > 0.001 { hg.n = SIMD4(SIMD3<Float>(simd_normalize(eye)), Float(naviHole)); hl.n = hg.n }
            hg.ey.w = Float(rSub); hl.ey.w = Float(rSub * rMeshW / rMesh * rLineK)   // 線で囲まれた升の大きさ（細かい網目の何個ぶんか）
            if overview {                                                     // 地図の殻の立体感：光は画面の上・少し左・少し手前から
                let (_, Rv, Uv, Bv) = camBasis(); let l0: SIMD3<Double> = Uv * 0.85 - Rv * 0.35, l: SIMD3<Double> = simd_normalize(l0 + Bv * 0.4)
                hg.v = SIMD4(1, Float(l.x), Float(l.y), Float(l.z)); hl.v = hg.v
                hg.fd.w = Float(simd_length(eye)); hl.fd.w = hg.fd.w
                hg.fd.y = ovMotion && st.ovView == 3 ? 1 : Float(naviBall)    // 面だけなので、線の定数には入れない
                // なめらか：地図でも ちがいは色だけ。赤玉・紫玉（w の極）のまわりを透かす仕組み・上からの明かりの陰は使わない（極の所が暗く抜けて見えた）
                if st.coordModel == 6 { hg.fd.y = 0; hg.v.x = 0; hg.e.w = 0; hl.e.w = 0 }
                hg.ey.x = Float(Bv.x); hg.ey.y = Float(Bv.y); hg.ey.z = Float(Bv.z); hl.ey.x = hg.ey.x; hl.ey.y = hg.ey.y; hl.ey.z = hg.ey.z
            } else if dvT > 0 && st.wireAuto {                                // ダイブ画面：網目は近くだけ残して、遠くは色に任せる
                let R3 = Float(Self.R * Self.SCALE), dz = Float(Self.diveEase(dvT).1)
                hg.ey.x = Float(eye.x); hg.ey.y = Float(eye.y); hg.ey.z = Float(eye.z); hl.ey.x = hg.ey.x; hl.ey.y = hg.ey.y; hl.ey.z = hg.ey.z
                hg.fd = SIMD4(0.75 * dz, 0.5 * R3, 1.6 * R3, 1); hl.fd = hg.fd
            }
            if st.coordModel == 5 { hl.fd.x = 0; hl.n.w = 0; hl.r.z = 0.9; if dvT > 0 || overview { hl.q.y = min(0.95, hl.q.y * 2.2) } }
            if rLineK == 2 { hl.q.y = min(0.95, hl.q.y * 1.35) }               // 線を半分：線が減って暗くならないよう、1 本ずつを少し濃く                 // 正 120 胞体：辺を細かく区切った短い線なので、ダイブ・地図の「遠くを消す・短い線を薄く・自分のまわりの穴」はかけない（全部消えてしまう）
            if !overview && side == .right && dvT > 0 && st.coordModel != 6 && st.diveShellK > 1 {   // ダイブの球殻の明るさ：色を明るく、面もほんの少し濃く
                let k = 1 + Float(st.diveShellK - 1) * Float(Self.diveEase(dvT).1)
                hg.q.x *= k; hl.q.x *= k; hg.q.y = min(0.95, hg.q.y * (1 + 0.4 * (k - 1)))
            }
            if st.coordModel == 5 && !overview && dvT > 0 && st.walk {         // ダイブ中の部屋の色：自分のまわりの部屋の壁ほど濃く（S³ の上で 0.15〜0.6）、遠くの部屋は淡く
                let dz = Float(Self.diveEase(dvT).1), k = Float(st.roomTint)
                hg.t.x = 2.5 * k * dz + hg.t.x * (1 - dz); hg.q.y *= 1 - 0.55 * dz
            }
            // 天の川の淡い光は出さない（暗いのが魅力）。天の川は星の密度で見せる（drawStars）
            var ug = u; ug.g.z = st.coordModel == 6 ? 0 : HyperLabState.shellPixelLight ? 1 : 2; ug.g.w = 0   // 殻の光：ふだんは頂点ごと（2）。比べる時は画素ごと（1）
            if heavyHere { ug.hv = SIMD4(1, hg.t.z, hg.r.z, 0) }
            if st.coordModel == 6 { ug.g.x *= 0.18; ug.g.y *= 0.18 }       // なめらか：殻ごとのてかりが点々と並ばないように（切り口の球のてかりはそのまま）
            if ovMotion && st.ovView == 3 { ug.g.x = 0; ug.g.y = 0; ug.eye.w = 0 }   // W 消失地図：照り返しを足さず、殻のそのままの色で
            // 線を半分の時のダイブ画面：線が減った分、殻を少し立体的に（映り込み＝ふちほど強い光沢を 1.8 倍、てかりを 1.35 倍。光は点ごとの計算なので重さはほぼ同じ）
            if !overview && dvT > 0 && (st.wireHalfNow || st.m1Mode) && side == .right { let k = Float(Self.diveEase(dvT).1); ug.g.x *= 1 + 0.8 * k; ug.eye.w *= 1 + 0.35 * k }
            if !overview && dvT > 0 { ug.hv.w = 0.6 * Float(Self.diveEase(dvT).1); let nr: Double = Self.R * Self.SCALE * effCamW / max(effClamp, effCamW - Self.R); ug.sd.z = Self.nearFade * Float(min(1, Self.diveEase(dvT).1 * 2.5) * nr * dvThird) }
            var ul = u; ul.g.z = 0; ul.sd.z = ug.sd.z
            if st.cutOn && st.cutKind == 0 && dvT == 0 {             // ダイブ中（ダイブ画面も）は切らない。ポリゴンカットは物体に固定と同じ殻の経度で、真ん中を押した時の手前の経度（cutPhi）に
                let poly = st.cutRef == 2
                let c = st.cutRef == 3 ? SIMD4<Float>(6, Float(st.cutAngDeg * .pi / 180), Float(st.cutWDeg * .pi / 360), Float(st.cut3Axis))   // 3D のくさび：絵の軸のまわり（どの殻も同じ所を切る）
                    : SIMD4<Float>(Float(poly ? 2 : st.cutRef + 1), Float(poly ? st.cutPhi : st.cutAngDeg * .pi / 180), Float(st.cutWDeg * .pi / 360), Float(st.cutSpine))   // w：芯の面（シェーダーの cutPQ）
                ug.cut = c; ul.cut = c
                if st.wedgeInner && (st.cutRef == 0 || st.cutRef == 3) { let n = SIMD4<Float>(1, Float(ballRadius3D()), 0, 0); ug.cutN = n; ul.cutN = n }   // えぐるふう（試し）：シェーダーの wedgeInnerTone
            }
            let bassari = st.cutOn && st.cutKind == 2 && st.cut4Keep == 1 && dvT == 0 && !overview   // 4D ばっさり：超平面 v[軸] ＝ c の向こう側の殻を消す
            if bassari { let c = SIMD4<Float>(5, Float(st.cut4Axis), 1, Float(st.cutPos * Self.R)); ug.cut = c; ul.cut = c }
            if st.moonNow && dvT == 0 && !overview {                      // 三日月切り：太陽の向き s（回した後の 4D）と、残し方の印（1 影の太陽・2 見える側だけ）
                let ph = st.moonPhase * .pi / 180, mb = moonBasis(), sd: SIMD4<Double> = mb.E * cos(ph) + mb.A * sin(ph)
                let s = SIMD4<Float>(sd)
                let fl = (st.moonShadow ? 1 : 0) + (st.moonSee && side == .right ? 2 : 0) + (st.moonLight ? 4 : 0) + (st.moonLight && st.moonGray ? 8 : 0) + (st.moonCarve && !st.moonCarve4D && st.moonEdge == 4 ? 16 : 0) + (st.moonCarve && !st.moonCarve4D && st.moonInner && (moonCarveCuts() || (st.carveMany && !st.carveList.isEmpty)) ? 32 : 0)
                let lw: Double = (max(0, min(1, st.moonHard)) * 100).rounded() + max(0, min(1, st.moonTone)) * 0.99
                let c = SIMD4<Float>(8, Float(fl), st.moonCarve ? 2 : st.moon3D ? 1 : 0, Float(lw)); ug.cut = c; ul.cut = c; ug.cutN = s; ul.cutN = s
                if st.moonCarve { let cy = Float(fl) + Float(min(0.99, max(0, st.moonCore) * ballRadius3D() / 8)); ug.cut.y = cy; ul.cut.y = cy }   // 芯を残す：cut.y の小数部 ×8 ＝ 芯の半径
                if st.moonCarve && st.moonCarve4D { let cb = moonCarveBall4(), z = Float(3 + min(3.99, cb.r / Self.R) / 4); ug.cut.z = z; ul.cut.z = z; let n = SIMD4<Float>(cb.c); ug.cutN = n; ul.cutN = n }   // 4D の球でえぐる：cut.z ＝ 3＋半径／(4R)
                else if st.moonCarve {
                    let sh = craterShape(), n = SIMD4<Float>(Float(sh.c.x), Float(sh.c.y), Float(sh.c.z), Float(sh.r)); ug.cutN = n; ul.cutN = n
                    let ir: Double = 1 / max(sh.r, 1e-9)
                    let ex: SIMD3<Double> = sh.ax.0 * (sh.k.x.squareRoot() * ir), ey: SIMD3<Double> = sh.ax.1 * (sh.k.y.squareRoot() * ir), ez: SIMD3<Double> = sh.ax.2 * (sh.k.z.squareRoot() * ir)
                    ug.ellX = SIMD4<Float>(SIMD3<Float>(ex), 1); ug.ellY = SIMD4<Float>(SIMD3<Float>(ey), 0); ug.ellZ = SIMD4<Float>(SIMD3<Float>(ez), 0)
                    ul.ellX = ug.ellX; ul.ellY = ug.ellY; ul.ellZ = ug.ellZ
                    if st.carveMany && !st.carveList.isEmpty { let mcut = moonCarveCuts(); fillCarve(&ug, mainCuts: mcut); fillCarve(&ul, mainCuts: mcut) }
                    let rbz = Float(ballRadius3D()); ug.mcN.z = rbz; ul.mcN.z = rbz   // 反転の時の「玉の中」の半径（シェーダーの穴から殻の内側）   // えぐりまくる：残した穴
                }   // 球でえぐる：えぐる球   // cut.z：1 3D の太陽（見える側は 3D のカメラの向き）
            }
            if overview && st.naviCarve, let w = wsrc?(), let cc = Self.naviCarveBall(me: walkPlace(w.pos).0, eye: camBasis().0, r: min(1, st.naviCarveR) * ballRadius3D()) {
                // 自分地図のえぐり：球のいちばん奥が 自分（地図の真ん中）にちょうど接するように、目の側へ置いた球で 手前をえぐる（球でえぐると同じシェーダー）
                let rr: Double = min(1, st.naviCarveR) * ballRadius3D(), fl: Int = (st.naviCarveEdge == 1 ? 16 : 0) + (st.naviCarveBowl ? 32 : 0) + (st.naviCarveCyl ? 64 : 0)
                let c = SIMD4<Float>(8, Float(fl), 2, 0); ug.cut = c; ul.cut = c
                let n = SIMD4<Float>(Float(cc.x), Float(cc.y), Float(cc.z), Float(rr)); ug.cutN = n; ul.cutN = n
                ug.ellX = .zero; ul.ellX = .zero; ug.mcN = .zero; ul.mcN = .zero
            }
            let shift = pullShift()                                      // 分ける：くさびの 1 切れ・ばっさりの反対の半分をずらす量
            if mainPane && !(st.cutOn && st.cutKind == 2 && st.cut4Keep == 0) { HyperLabState.sliceAxisHit = [:]; HyperLabState.sliceCenterHit = nil }   // 切り口だけでない時は、切り口の軸の名前は押せない
            if st.cutOn && st.cutKind == 2 && st.cut4Keep == 0 && dvT == 0 {   // 4D で切る：超平面 w′ ＝ 一定の切り口だけ（殻・軸・跡は出さない）
                drawSlice4(e, u, m)
                var hs = hg; hs.r.z = Float(st.cutPos * Self.R); hs.r.w = Float(st.cut4Axis + (st.sliceFlip < 0 ? 4 : 0))
                hs.r.y = (st.sliceGapNow == 3 || st.sliceGapNow == 5) && st.cut4Solid ? Float(st.sliceThick * Self.R) : 0   // 宇宙のまま：切り口の厚さのぶんの星
                drawStars(e, u, hs, slice: true)
                do {                                                     // 彗星・跡・予定の道が 刃のそばにいれば、切り口の球の上に
                    let ax = max(0, min(3, st.cut4Axis)), fl = st.sliceFlip, sq = st.sliceQ, wq3 = st.sliceWarp, ballOn = st.cut4Solid
                    drawSliceWalk(e, u, m) { p in
                        let v: SIMD4<Double> = m * p; var q = SIMD3<Double>(v.x, v.y, v.z); if ax < 3 { q[ax] = v.w * fl }
                        return (ballOn ? sq.act(wq3 * q) : q) * Self.SCALE
                    }
                }
                drawSliceAxes(e, u, m)                                   // もとの軸の向き（＋ だけ、細い線）
                if mainPane { HyperLabState.rightAxisHit = [:] }   // 切り口だけ：ふつうの軸の札は描かないので、押せる場所も空に（前の画面の札の場所が残って、押すと w と入れかわっていた）
                return
            }
            if st.wedgeOnlyNow && dvT == 0 && side == .right && !overview {   // くさびの切り口だけ：半球のドーム 2 枚と軸だけ（殻・星・跡は出さない）
                drawWedgeFaces(e, u)
                if !groundNow { drawAxes4(e, u); drawAxisLabels(e, u) }
                return
            }
            // なめらかを丸ごと見る時：殻の代わりに「もやの玉」を 1 枚の板で描く（軸・星・極より先に。もやは奥行きを書かない）。
            //   ダイブ中も同じ式で（4D の目が寄ると玉が大きくなって、3D のカメラが中に入る。視線の先の色＝自分のいる所の色＋進む先の色が集まる）。
            //   ダイブで寄るほど うすく（景色の星・跡・極を主役に。殻も同じ）。板は目のすぐ前に画面いっぱい（玉の外の画素は fogf が捨てる）。
            //   切る・地上・詰める・内側の世界の時は、今まで通り殻で（ダイブ中は もともと切らないので、もやの玉）。
            //   地図（自分地図・W 消失地図）も同じ もやの玉で（地図は 4D の向きがちがうだけで、写し方は同じ）
            //   地図は 切る・詰めるを入れていても もやの玉のまま（殻にもどすと、自分が w ＝ 0 の極のそばにいる時に、真横から見る殻のふちが透けて 黒い帯に見えた）
            //   切る：4D ばっさり・平面で切る・くさび は もやのまま切る（fogf）。分ける・切り口の面を引きはがしている間は、今まで通り殻で
            let fogPlane = !overview && dvT == 0 && st.cutOn && st.cutKind == 1 && u.cut.x > 2.5 && u.cut.x < 3.5
            let fogBass = bassari && st.faceMode == 0 && st.faceDrag == .zero
            let fogWedge = !overview && dvT == 0 && st.cutOn && st.cutKind == 0      // くさび（画面に固定・物体に固定・ポリゴンカット・3D）
            let fogCutOK = (fogPlane || fogBass || fogWedge) && shift == nil && st.faceMorph == 0
            let fogCut = !overview && ((st.cutOn && dvT == 0 && !fogCutOK) || (st.fillOn && dvT == 0) || st.faceMorph != 0)
            let fogNow = st.coordModel == 6 && !fogCut && !groundNow && st.worldR > 0.9995
                && simd_length(effTr) < 1e-9 && effCamW - Self.R > effClamp + 1e-6 && !Self.benchSkip.contains("faces") && !Self.fogOff
            // 剛体（なめらかで詰めた時）：層の殻をやめて、中までぎっしりの 1 つのかたまり（solidf。透けない）。切る（ばっさり・平面・くさび）もそのまま。
            //   分ける・切り口の面を引きはがしている間は 今まで通り殻で。ダイブへ入る時は、表面の もやの玉の上で すっと消える（ダイブ・地図は 表面の S³ の もや）
            let rigidK: Float = dvT == 0 ? 1 : Float(1 - smoothstep(0, 0.3, dvT))
            let rigidNow = st.coordModel == 6 && !overview && st.fillOn && rigidK > 0.001 && (!st.cutOn || dvT > 0 || fogCutOK) && st.faceMorph == 0 && !groundNow && st.worldR > 0.9995
                && simd_length(effTr) < 1e-9 && effCamW - Self.R > effClamp + 1e-6 && !Self.benchSkip.contains("faces") && !Self.fogOff
            let rigidFull = rigidNow && dvT == 0
            if bassari && st.cutFaceNone && mainPane { HyperLabState.faceHit = nil }   // 輪切りの切り口の面なし：つかむ面もない
            if rigidFull && bassari && !st.cutFaceNone { drawCutFace4(e, u, m, .zero, dry: true) }     // 面をつかむ仕組みのために描いておく（このあと剛体が上からおおう）
            // ぬった切り口の面（ばっさり・宇宙でない時）：面 → もや → 軸 の順に（面は向こうを隠す。もやは 面の手前の分だけ重ねる）
            let fogLate = fogNow && fogBass && st.cutOn && st.sliceGapNow == 0 && !st.cutFaceNone
            if fogLate { drawCutFace4(e, u, m, .zero) }
            if fogNow {
                let (fEye, Rv, Uv, fBack) = camBasis(), hs = 8.0, fCtr = fEye - fBack
                let quad: [(Double, Double)] = [(-1, -1), (1, -1), (1, 1), (-1, -1), (1, 1), (-1, 1)]
                let vs: [HLVert] = wideFish.x > 0 ? wideShell(fEye) : quad.map { (x, y) in let p = fCtr + Rv * (x * hs) + Uv * (y * hs); return HLVert(p: SIMD4<Float>(Float(p.x), Float(p.y), Float(p.z), 1), n: SIMD4<Float>(0, 0, 1, 0), c: SIMD4<Float>(1, 1, 1, 1)) }
                var uf = u; uf.model = matrix_identity_float4x4; uf.cut = .zero
                if !overview { if fogBass || fogWedge { uf.cut = ug.cut } else if fogPlane { uf.cut = u.cut } }   // 地図は切らない
                var hf = hg; hf.q.y = (sp ? 0.6 : 1) * demoK * (1 - 0.25 * Float(Self.diveEase(dvT).1))
                let faceA: Float = sp ? 0.3 : 0.85
                hf.sm.x = fogPlane || fogWedge ? faceA * demoK : 0; hf.sm.w = fogLate ? 1 : 0   // 平面・くさびの切り口の面の濃さ・ぬった切り口の面で止める
                e.setRenderPipelineState(fogPipe); e.setDepthStencilState(depthAlways)
                vs.withUnsafeBytes { b in if let buf = device.makeBuffer(bytes: b.baseAddress!, length: b.count, options: .storageModeShared) { e.setVertexBuffer(buf, offset: 0, index: 0) } }
                e.setVertexBytes(&uf, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&uf, length: MemoryLayout<HLUni>.stride, index: 1)
                e.setFragmentBytes(&hf, length: MemoryLayout<HLRight>.stride, index: 2)
                e.hlDraw(type: .triangle, vertexStart: 0, vertexCount: vs.count)
            }
            if rigidNow {
                let (fEye, Rv, Uv, fBack) = camBasis(), hs = 8.0, fCtr = fEye - fBack
                let quad: [(Double, Double)] = [(-1, -1), (1, -1), (1, 1), (-1, -1), (1, 1), (-1, 1)]
                let vs: [HLVert] = wideFish.x > 0 ? wideShell(fEye) : quad.map { (x, y) in let p = fCtr + Rv * (x * hs) + Uv * (y * hs); return HLVert(p: SIMD4<Float>(Float(p.x), Float(p.y), Float(p.z), 1), n: SIMD4<Float>(0, 0, 1, 0), c: SIMD4<Float>(1, 1, 1, 1)) }
                var uf = u; uf.model = matrix_identity_float4x4; uf.cut = .zero
                if dvT == 0 { if fogBass || fogWedge { uf.cut = ug.cut } else if fogPlane { uf.cut = u.cut } }
                var hf = hg; hf.q.y = demoK * rigidK; hf.sm = SIMD4(0, 0.55, 0.82, 0); hf.t = SIMD4(Self.rigidKappa, 0, 0, 0)
                e.setRenderPipelineState(rigidPipe); e.setDepthStencilState(depthAlways)
                vs.withUnsafeBytes { b in if let buf = device.makeBuffer(bytes: b.baseAddress!, length: b.count, options: .storageModeShared) { e.setVertexBuffer(buf, offset: 0, index: 0) } }
                e.setVertexBytes(&uf, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&uf, length: MemoryLayout<HLUni>.stride, index: 1)
                e.setFragmentBytes(&hf, length: MemoryLayout<HLRight>.stride, index: 2)
                e.hlDraw(type: .triangle, vertexStart: 0, vertexCount: vs.count)
            }
            if (dvT == 0 || st.axesDive) && !groundNow && st.faceMorph < 0.5 { drawAxes4(e, u) }   // 4D の地上では軸（超球の中心を通る）は出さない。切り口だけへ変わる途中で消す
            if bassari && st.sliceGapNow == 0 && !fogLate && !rigidFull && !st.cutFaceNone {                 // ばっさりの切り口の面（黒いつやつや）：殻より先に、奥行きを書いて（殻は奥行きを書かないので、面の奥の殻はかくれる）
                drawCutFace4(e, u, m, .zero); if let t = shift { drawCutFace4(e, u, m, t) }
            }
            // 地図のカーソルのまわり：殻と網目だけを薄くして、カーソルを目立たせる（星は消さない）。上の地図は、ポリゴンごと抜く穴（holeIn）
            if overview, naviM == nil, st.walk, let w = (wsrc)?() {
                let q = u.mvp * SIMD4(SIMD3<Float>(wPlace(w.pos).0), 1)
                if q.w > 1e-4 {
                    let W = Float(sz.width), H = Float(sz.height)
                    u.halo = SIMD4((q.x / q.w * 0.5 + 0.5) * W, (0.5 - q.y / q.w * 0.5) * H, 0.13 * min(W, H), 0.9)
                }
            }
            // 赤星・紫星までの視線を開ける：遠くの星が殻に埋もれないように。星がカメラのすぐ近くの時は開けない（星そのものが大きい）
            if !overview && dvT > 0 && st.wireAuto {
                let W = Float(sz.width), H = Float(sz.height), dz = Float(Self.diveEase(dvT).1)
                for k in 0..<2 {
                    let P = wPlace(flowP(FIXED[k].c)).0, q = Self.clipOf(u, SIMD3<Float>(P)), d = simd_length(P - eye)
                    guard q.w > 1e-4 else { continue }
                    let far = Float(smoothstep(0.12, 0.5, d / (Self.R * Self.SCALE)))
                    let s = SIMD4((q.x / q.w * 0.5 + 0.5) * W, (0.5 - q.y / q.w * 0.5) * H, 0.17 * min(W, H), 0.85 * dz * far)
                    let dk = Float(d - 0.5 * Self.R * Self.SCALE)                     // 星のまわりの色の殻は残す（星より少し手前までの殻だけ薄くする）
                    if k == 0 { ug.sa = s; ul.sa = s; ug.sd.x = dk; ul.sd.x = dk } else { ug.sb = s; ul.sb = s; ug.sd.y = dk; ul.sd.y = dk }
                }
            }
            var wk = SIMD4<Float>(Float(sz.width), Float(sz.height), Float((overview && st.wireWMap > 0 ? st.wireWMap : st.wireW) * rK * 0.5 * (st.coordModel == 5 ? 1.6 : 1)), Self.wireHalfOff ? 9 : Self.wireExp)   // 線の太さ（画面の点 × 細かさ）。地図は別に変えられる
            e.setRenderPipelineState(rPipe); e.setVertexBuffer(rb, offset: 0, index: 0); e.setVertexBuffer(rc, offset: 0, index: 3)
            // 4 方向レインボー・軸の色：面を全部先に描いてから、線をまとめて描く（線が奥行きを書くので、層ごとに交互に描くと、あとの面が線の所だけ抜けて黒い筋になる）
            let multiFam = (st.shellModeNow == 1 || st.shellModeNow == 2) && shellFams(left: false).count > 1   // 4 方向レインボー・軸の色（4 軸）
            // W 消失地図の玉ねぎ：外の殻から順に透明にして、波が内へ行って戻る（真ん中の殻は残す）
            hg.ms = SIMD4(1, Float(0.72 * ovPolyK), ovFxSeed, 0); hl.ms = SIMD4(1, 0, 0, 0)
            let bodyK = Float(overview ? 1 : 1 - st.faceMorph)               // 切り口を引きはなして切り口だけへ変わる間：殻は消えていく
            func shellK(_ r: (g: Range<Int>, l: Range<Int>, c: SIMD4<Double>, e: SIMD4<Double>)) -> Float {
                guard overview, ovOnionK > 0.002 else { return bodyK }
                let rn = simd_length(walkPlace(r.e).0 - walkPlace(r.c).0) / (Self.R * Self.SCALE), f = 0.6 + 0.35 * cos(nowT * 0.8)
                return Float(1 - ovOnionK * 0.96 * smoothstep(f - 0.1, f + 0.1, rn))
            }
            func drawFaces(_ r: (g: Range<Int>, l: Range<Int>, c: SIMD4<Double>, e: SIMD4<Double>)) {
                if solidA > 0 && !fogNow && !rigidFull && !r.g.isEmpty && !Self.benchSkip.contains("faces") {
                    hg.ms.x = shellK(r)
                    e.setDepthStencilState(depthRead)
                    e.setVertexBytes(&ug, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&ug, length: MemoryLayout<HLUni>.stride, index: 1)
                    e.setVertexBytes(&hg, length: MemoryLayout<HLRight>.stride, index: 2)
                    // M1 モード：線を面の中で描けるなら（ふつうの重ね方・網目の点と面の点が同じ・遠くを消す／穴／光の線でない時）、面と一緒に
                    fusedNow = false
                    if Self.fuseWhy && m1Here {
                        var w = [String]()
                        if rMeshW != rMesh { w.append("網目\(rMeshW)≠面\(rMesh)") }
                        if multiFam { w.append("4方向") }
                        if hl.n.w > 0 { w.append("穴") }
                        if !(wireA > 0 && !r.l.isEmpty && hl.q.y > 0) { w.append("線なし") }
                        if !w.isEmpty { Self.fuseNote(w.joined(separator: "・")) }
                    }
                    if m1Here && !Self.fuseOff && rMeshW == rMesh && !multiFam && hl.n.w <= 0
                        && wireA > 0 && !r.l.isEmpty && hl.q.y > 0 {
                        hl.ms.x = shellK(r)
                        if let wc = wireCache(hl, ul, rbw, rColW ?? rc, riw, r.l) {
                            var fk = SIMD4<Float>(Float(rSub * rLineK), wk.z, hl.ms.x, sp || hl.r.z > 0 ? 2 : 1)   // w 2：光の線（足し合わせ）
                            var fk2 = SIMD4<Float>(wk.x, wk.y, hl.fd.x > 0 && hl.fd.w > 0.5 ? 1 : 0, hl.ey.w)   // 画面の大きさ・線の自動整理・升の大きさ
                            e.setRenderPipelineState(rPipeF)
                            e.setVertexBuffer(wc, offset: 0, index: 6); e.setVertexBytes(&fk, length: 16, index: 7); e.setFragmentBytes(&fk, length: 16, index: 7); e.setFragmentBytes(&fk2, length: 16, index: 8); e.setFragmentBytes(&lodV, length: 16, index: 9)
                            if let c = cullNow ? cullMap[r.g.lowerBound] : nil { if c.fn > 0 { e.hlDrawIdx(type: .triangle, indexCount: c.fn, indexType: .uint32, indexBuffer: cullBufs[cullSlot].f, indexBufferOffset: c.f * 4) } } else { e.hlDrawIdx(type: .triangle, indexCount: r.g.count, indexType: .uint32, indexBuffer: ri, indexBufferOffset: r.g.lowerBound * 4) }
                            e.setRenderPipelineState(rPipe)
                            fusedNow = true
                            if Self.fuseWhy { Self.fuseNote("OK") }
                            return
                        }
                        if Self.fuseWhy { Self.fuseNote("点の答えを取っておけない") }
                    }
                    if let c = cullNow ? cullMap[r.g.lowerBound] : nil { if c.fn > 0 { e.hlDrawIdx(type: .triangle, indexCount: c.fn, indexType: .uint32, indexBuffer: cullBufs[cullSlot].f, indexBufferOffset: c.f * 4) } } else { e.hlDrawIdx(type: .triangle, indexCount: r.g.count, indexType: .uint32, indexBuffer: ri, indexBufferOffset: r.g.lowerBound * 4) }
                }
            }
            func drawWires(_ r: (g: Range<Int>, l: Range<Int>, c: SIMD4<Double>, e: SIMD4<Double>)) {
                if fusedNow { fusedNow = false; return }                     // 線は面の中で描いた
                if wireA > 0 && !r.l.isEmpty && hl.q.y > 0 && !Self.benchSkip.contains("wires") {
                    hl.ms.x = shellK(r)
                    // 網目は太さのある帯で（1 画素の線は細すぎて色が薄く見える）。宇宙の時は足し合わせて光らせる（さんぽの景色の線のように）
                    // 4 方向レインボー・宇宙でダイブ中：線は奥行きを書かない（書くと、あとから描く星屑が線の所だけ隠れて、暗い筋になる）。
                    //   外から見る時は書く（書かないと、奥の線まで全部重なって白く飛ぶ）
                    //   奥行きを書かないのは 4 方向レインボーだけ（網目の濃さに上限があるので、奥まで見えても白く飛ばない）
                    e.setDepthStencilState(!multiFam || (hl.r.z > 0 && sp && dvT > 0) ? depthRead : depthWrite)
                    let wc = wireCache(hl, ul, rbw, rColW ?? rc, riw, r.l)          // たぬおエンジン：網目の点の答えを 1 回だけ計算して取っておく
                    e.setRenderPipelineState(sp || hl.r.z > 0 ? (wc != nil ? wirePipeAddC : wirePipeAdd) : (wc != nil ? wirePipeC : wirePipe))   // 4 方向レインボーも光の線（暗い紫が黒い線に沈まない）
                    e.setVertexBytes(&ul, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&ul, length: MemoryLayout<HLUni>.stride, index: 1)
                    e.setVertexBytes(&hl, length: MemoryLayout<HLRight>.stride, index: 2)
                    e.setVertexBytes(&lodV, length: 16, index: 9)
                    let cwm = cullNow ? cullMap[r.g.lowerBound] : nil, wn = (cwm?.wn ?? r.l.count) / 2   // 画面の外の網目を描かない（ダイブ）
                    e.setVertexBuffer(rbw, offset: 0, index: 0); if let c = cwm { e.setVertexBuffer(cullBufs[cullSlot].w, offset: c.w * 4, index: 4) } else { e.setVertexBuffer(riw, offset: r.l.lowerBound * 4, index: 4) }; e.setVertexBytes(&wk, length: 16, index: 5)
                    if let wc { e.setVertexBuffer(wc, offset: 0, index: 3) } else if let cw = rColW { e.setVertexBuffer(cw, offset: 0, index: 3) }
                    if wn == 0 {} else if wc != nil && Self.wireStrip { e.hlDraw(type: .triangleStrip, vertexStart: 100, vertexCount: 4, instanceCount: wn) }   // 線 1 本を 4 つの点の帯で（6 つの点の三角形 2 枚と同じ形）
                    else { e.hlDraw(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: wn) }
                    e.setRenderPipelineState(rPipe); e.setVertexBuffer(rb, offset: 0, index: 0)
                    if rColW != nil || wc != nil { e.setVertexBuffer(rc, offset: 0, index: 3) }
                }
            }
            // 超球（試作）：同じ超球面を半径を変えて外から内へ重ねる（内側の殻は線なしで、層を 3 枚に 1 枚に間引いて軽く）
            // R の世界にいる時：その S³ をふつうに、外の超球はうっすら（ダイブ・地図は今いる S³ だけ）。この R だけ表示は、つまみの R の S³ だけ
            let wr = walkK, inWorld = wr < 0.9995
            let one: Float = 1, faint: Float = 0.35
            var fillShells: [(r: Double, k: Float)] = [(1, one)]                // 詰める・拡張のステージ
            if !overview && st.drillK > 0.001 {                             // ドリル：ステージの殻をうっすら（掘り進む間に通りすぎる）、今いる S³ はふつうに
                fillShells = HyperLabState.stageR.filter { abs($0 - wr) > 0.04 }.map { ($0, Float(0.3 * st.drillK)) } + [(wr, one)]
            }
            else if overview || dvT > 0 { fillShells = [(wr, one)] }
            else if st.rOnly { fillShells = [(st.rOnlyR, one)] }
            else if st.expandOn { fillShells = st.expandShells() }
            else if st.fillOn { fillShells = st.fillShells() }
            else if inWorld { fillShells = [(1, faint), (wr, one)] }
            let fillG = hg.q.y * (fillShells.count > 1 ? 0.6 : 1), fillL = hl.q.y
            // 内側の超球は球層を間引く（重いので）：R ＝ 1 の層の数のうち fillLayers 層ぶんを、北から南へ均等に選ぶ
            let thinF = min(1, Double(st.fillLayers) / Double(max(2, st.layers)))
            let thinRanges: [(g: Range<Int>, l: Range<Int>, c: SIMD4<Double>, e: SIMD4<Double>)] = {
                let m = ranges.count, t = max(1, min(m, Int((Double(m) * thinF).rounded())))
                guard t < m else { return ranges }
                return (0..<t).map { (i: Int) -> (g: Range<Int>, l: Range<Int>, c: SIMD4<Double>, e: SIMD4<Double>) in let x: Double = Double(i) * Double(m - 1) / Double(t - 1); return ranges[t == 1 ? 0 : Int(x.rounded())] }
            }()
            for sh in fillShells {
            // 内側の殻は重いので層を間引いて線なし。1 枚だけ描く時（ほかのステージを消す）は、外の殻と同じに全部の層と線で
            let full = sh.r > 0.999 || fillShells.count == 1 || (inWorld && !st.fillOn && abs(sh.r - wr) < 1e-9), shellRanges = full ? ranges : thinRanges
            // 内核の演出：殻の本当の半径（今いる世界の殻は、ダイブで広げていても今の R）が小さいほど強く
            let rTrue = abs(sh.r - wr) < 1e-9 ? st.worldR : sh.r, ck = side == .right && !overview && st.chaosOn ? pow(max(0, 1 - rTrue), 0.8) : 0
            cullNow = side == .right && !overview && dvT > 0 && !Self.cullOff && ck == 0 && st.faceMorph == 0 && fillShells.count == 1 && flowT == nil && cullPrep(ug, sh.r)   // 画面の外の網目を描かない（ダイブ）
            hg.cz = SIMD4(Float(ck), Float(nowT.truncatingRemainder(dividingBy: 1000)), Float(0.4 + 2.2 * ck), Float(0.035 * ck)); hl.cz = hg.cz
            hg.ms.w = Float(1 - sh.r); hl.ms.w = hg.ms.w; let thinBoost: Float = full ? 1 : Float(1 + 0.9 * (1 - thinF)); hg.q.y = fillG * sh.k * thinBoost; hl.q.y = full ? fillL * min(1, sh.k * 1.5) : 0
            if multiFam { for r in shellRanges { drawFaces(r) }; for r in shellRanges { drawWires(r) } }
            else {
                // 半透明なので、重ねる順番がそのまま奥行きになる：カメラから面までがいちばん遠い殻から順に、面と線を重ねる（線は奥行きを書かない。書くと、あとの面が線の形に抜けて黒い線になる）
                func gap(_ r: (g: Range<Int>, l: Range<Int>, c: SIMD4<Double>, e: SIMD4<Double>)) -> Double {
                    if flowT != nil && !st.lonOn {                       // 風景花火：殻は丸いままではないので、26 の向きの点を飛ばして、目にいちばん近い所で比べる
                        let rr = simd_length(r.e - r.c); var best = Double.infinity
                        for i in -1...1 { for j in -1...1 { for k in -1...1 where i != 0 || j != 0 || k != 0 {
                            let u = simd_normalize(SIMD3<Double>(Double(i), Double(j), Double(k))), q: SIMD4<Double> = r.c + SIMD4<Double>(u.x, u.y, u.z, 0) * rr
                            best = min(best, simd_length(eye - walkPlace(flowP(q)).0))
                        } } }
                        return best
                    }
                    let c = walkPlace(r.c).0, rho = simd_length(walkPlace(r.e).0 - c)
                    guard !st.lonOn && dvT == 0 && !overview else { return abs(simd_length(eye - c) - rho) }
                    // 緯度の殻（w 一定）は 4D で回すと、ふだんは玉ねぎ（入れ子の球）、アナ極の行った軸をこちらへ向けるとおせんべい（手前から奥へ並ぶ）になる。
                    //   中心と半径だけの球として測ると、おせんべいの時に順番をまちがえて、手前の赤い殻の上に奥の緑の殻が重なった（W-Y・W-Z の軸を真正面に。
                    //   W-X は半径を測る点が 4D の奥へ回るので、たまたま合っていた）。殻の上の 26 の向きの点を本当に写して、目にいちばん近い所までの距離で比べる
                    //   （玉ねぎの時は、どの殻も同じ向きの点がいちばん近いので、前と同じ順番）
                    let rr = simd_length(r.e - r.c)
                    var best = Double.infinity
                    for i in -1...1 { for j in -1...1 { for k in -1...1 where i != 0 || j != 0 || k != 0 {
                        let u = simd_normalize(SIMD3<Double>(Double(i), Double(j), Double(k)))
                        best = min(best, simd_length(eye - walkPlace(r.c + SIMD4(u.x, u.y, u.z, 0) * rr).0))
                    } } }
                    return best
                }
                // W 消失地図で手前を切った時は、お椀の内側を見ることになるので、外の殻（いちばん奥）から順に重ねる
                let bowl = (overview && st.ovView == 3 && max(ovCutK, ovWedgeK) > 0.3) || (!overview && cutFacesViewer()) || (overview && st.naviCarve)   // 大きな超球の断面カットで手前を切った時も同じ。自分地図のえぐりも
                let inner = shellRanges.map({ ($0, gap($0)) }).sorted(by: { $0.1 > $1.1 }).map({ $0.0 })   // 内から外へ（手前の半分の奥行きの順）
                if bowl && !overview {                                   // 自分地図のえぐりは 半分ずつに分けない（2 回描くと自分地図が 2 倍重い）
                    // 切り口がこちらを向いている時、殻を丸ごと並べると、外の殻の切っていない手前の部分が内の殻の下に埋まる（切っていない所なのに中が透けて見える）。
                    //   殻を奥の半分と手前の半分に分けて、奥は外から内へ、手前は内から外へ重ねる（本当の奥行きの順）
                    func half(_ r: (g: Range<Int>, l: Range<Int>, c: SIMD4<Double>, e: SIMD4<Double>), _ mode: Float) {
                        let c = walkPlace(r.c * Double(1 - hg.ms.w)).0
                        ug.hb = SIMD4(SIMD3<Float>(c), mode); ul.hb = ug.hb; drawFaces(r); drawWires(r)
                    }
                    for r in inner.reversed() { half(r, 1) }
                    for r in inner { half(r, 2) }
                    ug.hb = .zero; ul.hb = .zero
                } else {
                    // 自分地図のえぐりは、ふだんの地図と同じ 内から外への順（外から内へにすると、えぐっていない所まで色の重なりが変わって のっぺり見える）
                    let outFirst = bowl && !(overview && st.naviCarve)
                    for r in outFirst ? inner.reversed() : inner { drawFaces(r); drawWires(r) }
                }
            }
            }
            cullNow = false
            hg.ms.w = 0; hl.ms.w = 0; hg.q.y = fillG; hl.q.y = fillL; hg.cz = .zero; hl.cz = .zero
            // 分ける：くさびの 1 切れ（くさびの中）・ばっさりの反対の半分だけを、画面の上で外へずらしてもう一度描く。
            //   切るかどうかは元の場所で決める（ずらすのは画面に写す時だけ）ので、本体の切り口と分けた方の切り口はぴったり合う
            if let t = shift {
                let T = simd_float4x4(columns: (SIMD4<Float>(1, 0, 0, 0), SIMD4<Float>(0, 1, 0, 0), SIMD4<Float>(0, 0, 1, 0), SIMD4<Float>(t, 1)))
                let sg = ug, sl = ul
                ug.mvp = sg.mvp * T; ul.mvp = sl.mvp * T; ug.cut.z = -abs(sg.cut.z); ul.cut.z = -abs(sl.cut.z)
                let order = ranges.sorted { simd_length(eye - walkPlace($0.c).0) > simd_length(eye - walkPlace($1.c).0) }
                if multiFam { for r in order { drawFaces(r) }; for r in order { drawWires(r) } } else { for r in order { drawFaces(r); drawWires(r) } }
                ug = sg; ul = sl
            }
            if st.wedgeFaceNow && dvT == 0 && side == .right && !overview && !rigidFull { drawWedgeFaces(e, u) }   // くさびの本体にも、切り口の 2 枚の面（切り口だけと同じ見た目）
            drawMoonRing(e, u); drawMoonCarve(e, u); drawMeteor(e, u); drawGreatCircle(e, u)
            if bassari && (1...9).contains(st.sliceGapNow) && !rigidFull && !st.cutFaceNone {               // ばっさりの切り口の面（ガラス・帯だけ・宇宙のまま・ステンドグラス・宇宙ステンド・ネオン）：殻のあとに重ねる
                // 超球を詰めた時：中の超球面の切り口の面も（引きはがす時もいっしょに）
                drawCutFace4(e, u, m, .zero); if let t = shift { drawCutFace4(e, u, m, t) }
                for sh in fillCutShells(st.cutPos * Self.R) { drawCutFace4(e, u, m, .zero, inner: sh); if let t = shift { drawCutFace4(e, u, m, t, inner: sh) } }   // 外の面で引きはがす動きを決めてから   // 宇宙のまま・ネオンは面を塗らず、殻の切れ目の輪（ふち）と網目の線が貫く粒だけ。引きはがしても輪がいっしょに動く
            }
            u.halo = .zero
            if rigidFull { } else if bassari {                           // 剛体：中の星は見えない。4D ばっさり：星も刃で切る（分けた半分の星は、ずらして向こう側だけ）
                var us = u; us.cut = ug.cut; drawStars(e, us, hg)
                if let t = shift { us.mvp = u.mvp * simd_float4x4(columns: (SIMD4<Float>(1, 0, 0, 0), SIMD4<Float>(0, 1, 0, 0), SIMD4<Float>(0, 0, 1, 0), SIMD4<Float>(t, 1))); us.cut.z = -1; drawStars(e, us, hg) }
            } else if st.moonNow && dvT == 0 && !overview { var us = u; us.cut = ug.cut; us.cutN = ug.cutN; us.ellX = ug.ellX; us.ellY = ug.ellY; us.ellZ = ug.ellZ; drawStars(e, us, hg) }   // 三日月切り：星も照らされた所だけ
            else { drawStars(e, u, hg) }
            drawSanpoSky(e, late: true)                                       // 星を正確な位置に（実験）：殻のあとから、通った殻の数だけ暗くして足す
            // 寄った時の星は、さんぽと同じ本物の星だけ（drawStars。天の川は、さんぽと同じ y・z の大きな円のまわりの星）
            drawLightWrap(e, u)
            drawKnife(e, u)
            drawDrill(e, u)
            drawRace(e, u)
            drawDonut(e, u)
            drawFire(e, u)
            if panoFace == nil { drawSelfGlow(e, u) }
            drawWideRings(e, u)
            if dvT == 0 && !overview && st.rot2On && st.rot2Rings && !st.demoOn { drawRot2Rings(e, u) }
            if dvT == 0 && !overview && st.expandOn { drawExpand(e, u) }
            // 軸の名前は極より先に：軸がこちらを向くと札が真ん中に来て、同じ所にいる極（W-Z 90° のアナ極など）を隠していた
            if (dvT == 0 || st.axesDive) && !groundNow && st.faceMorph < 0.5 { drawAxisLabels(e, u) }   // 4D の地上では軸の名前も出さない
            drawWalk(e, u); drawMarks(e, u)                               // ダイブの間も、跡をたどって背中へ寄る（玉は画面の上で大きくなりすぎないよう縮める）
            if st.spaceNow && st.shellModeNow == 1 && panoFace == nil && wideFish.x <= 0 { drawFlare(e, u) }   // 4 方向レインボー・宇宙：天の川の中心のレンズフレア
            return
        }
        if let b = glassBuf {
            e.setRenderPipelineState(alphaPipe); e.setDepthStencilState(depthRead); u.g.z = 1; u.g.w = 0
            e.setVertexBuffer(b, offset: 0, index: 0); e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
            if smGlassEnd > 0 {                                          // なめらかの玉：まず奥の面だけ（g.w ＝ −1）
                var ub = u; ub.g.w = -1
                e.setVertexBytes(&ub, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&ub, length: MemoryLayout<HLUni>.stride, index: 1)
                e.hlDraw(type: .triangle, vertexStart: 0, vertexCount: smGlassEnd)
                e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
            }
            if glass.count > smGlassEnd { e.hlDraw(type: .triangle, vertexStart: smGlassEnd, vertexCount: glass.count - smGlassEnd) }
        }
        if let b = lineBuf {
            // 線は太さのある帯で（左は 2 倍の大きさに描くので、太さも 2 倍）
            let wSide: Double = side == .left ? 2 : 1, wPx = Float(st.wireW * wSide * rK * 0.5)
            var k = SIMD4<Float>(Float(sz.width), Float(sz.height), wPx, 0)   // 画質を下げても、画面の上の太さは同じ
            e.setRenderPipelineState(segPipe); e.setDepthStencilState(depthRead); u.g.z = 0
            e.setVertexBuffer(b, offset: 0, index: 0); e.setVertexBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<HLUni>.stride, index: 1)
            e.setVertexBytes(&k, length: 16, index: 5)
            e.hlDraw(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: lines.count / 2)
        }
        if let b = rotGlowBuf, side == .left {                          // 光る線のにじみ（太く・淡く）
            var ur = u; ur.g.z = 0                                     // 回す行列（u.model）は線のシェーダーがかける（ここで mvp にもかけると 2 回ぶん回る）
            var k = SIMD4<Float>(Float(sz.width), Float(sz.height), Float(st.wireW * 2 * rK * 0.5 * 5), 0)
            e.setRenderPipelineState(segPipe); e.setDepthStencilState(depthRead)
            e.setVertexBuffer(b, offset: 0, index: 0); e.setVertexBytes(&ur, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&ur, length: MemoryLayout<HLUni>.stride, index: 1)
            e.setVertexBytes(&k, length: 16, index: 5)
            e.hlDraw(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: rotGlow.count / 2)
        }
        if let b = rotLineBuf, side == .left {                          // 左の球と一緒に回る線（正十二面体・円錐の線）：回す行列は 1 回だけ（シェーダーで）
            var ur = u; ur.g.z = 0                                     // 回す行列（u.model）は線のシェーダーがかける（ここで mvp にもかけると 2 回ぶん回る）
            var k = SIMD4<Float>(Float(sz.width), Float(sz.height), Float(st.wireW * 2 * rK * 0.5 * (rotGlow.isEmpty ? 1 : 2)), 0)
            e.setRenderPipelineState(segPipe); e.setDepthStencilState(depthRead)
            e.setVertexBuffer(b, offset: 0, index: 0); e.setVertexBytes(&ur, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&ur, length: MemoryLayout<HLUni>.stride, index: 1)
            e.setVertexBytes(&k, length: 16, index: 5)
            e.hlDraw(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: rotLines.count / 2)
        }
        drawAxes3(e, u)
        if st.cutOn && st.cutKind == 2 { drawSlicePlane2(e, u) }
        if smGlassEnd > 0, let b = glassBuf {                           // なめらかの玉：手前の面（g.w ＝ −2）を 中の軸・線のあとに重ねる（軸が玉の中に見える）
            var uf = u; uf.g.z = 1; uf.g.w = -2
            e.setRenderPipelineState(alphaPipe); e.setDepthStencilState(depthRead)
            e.setVertexBuffer(b, offset: 0, index: 0); e.setVertexBytes(&uf, length: MemoryLayout<HLUni>.stride, index: 1); e.setFragmentBytes(&uf, length: MemoryLayout<HLUni>.stride, index: 1)
            e.hlDraw(type: .triangle, vertexStart: 0, vertexCount: smGlassEnd)
        }
        var hL = HLRight(); hL.r = SIMD4(Float(Self.R), 0, 0, 0); drawStars(e, u, hL)
        drawLightGhost(e, u)                                            // 光のゴースト（光の輪と思い込みの板）
        drawAxisLabels(e, u); drawWalk(e, u); drawMarks(e, u)        // 軸の名前は極より先に（同じ所に重なった時、極を隠さない）
    }
    // ---- 座標の矢印（さんぽの地図と同じ色：x 赤・y 緑・z 青・w 紫）----
    static let AXL = 1.35 * 1.32                                      // 矢印の長さ（球の半径の 1.32 倍）
    /// なめらか（境目なしの球面）の色：S³ の点 p（長さ 1）で、4 軸の色を座標の 2 乗の重みでまぜる。＋の側はあざやか、−の側はくすませて少し暗く（シェーダーの smoothCol と同じ）
    static func smoothCol(_ p: SIMD4<Double>, dull: Float = 0.55, dark: Float = 0.82) -> SIMD3<Float> {
        var o = SIMD3<Float>()
        for i in 0..<4 {
            o += axisSignCol(i, neg: p[i] < 0, dull: dull, dark: dark) * Float(p[i] * p[i])
        }
        let Lo = simd_dot(o, SIMD3<Float>(0.299, 0.587, 0.114))            // まぜると白っぽくなるので、色みを少し強める
        return simd_max(SIMD3<Float>(), simd_mix(SIMD3<Float>(repeating: Lo), o, SIMD3<Float>(repeating: 1.4)))
    }
    /// 軸の色（＋ はあざやか、− はくすませて少し暗く）：なめらかの色まぜと、色の配合の札で同じ式
    static func axisSignCol(_ i: Int, neg: Bool, dull: Float = 0.55, dark: Float = 0.82) -> SIMD3<Float> {
        let c = axisCol[i]
        guard neg else { return c }
        let L = simd_dot(c, SIMD3<Float>(0.299, 0.587, 0.114))
        return simd_mix(c, SIMD3<Float>(repeating: L), SIMD3<Float>(repeating: dull)) * dark
    }
    static let axisCol: [SIMD3<Float>] = [SIMD3(1.0, 0.365, 0.424), SIMD3(0.239, 0.863, 0.518), SIMD3(0.337, 0.659, 1.0), SIMD3(0.690, 0.486, 1.0)]
    static let axisName = ["x", "y", "z", "w"]
    /// ダイブの間（右）は画面を左右の鏡にしているので、札の文字は逆に並べて裏返らないように
    var mirrorX: Double { side == .right && diveMirror > 0.3 ? -1 : 1 }
    /// ダイブの鏡の広がり（0：鏡なし〜0.5：画面の端まで鏡。少し先まで行って、ふちのぼかしも画面の外へ）。
    ///   自分が画面の真ん中にそろった後（向きのそろえは 0.5 まで）、寄っていく途中の 0.52〜0.78 で広げる（真ん中がずれていると、物が 2 つに分かれて見える）
    var diveMirror: Double { side == .right && dvT > 0 ? -0.1 + 0.75 * smoothstep(0.52, 0.78, dvT) : -0.1 }
    /// 歩いた跡・目印の点を画面の 3 次元へ（右：超球の上を 4D の回転・遠近で、左：影 (x, y, w) を球の上へ）。face：見えている側なら 1、奥の側は 0
    /// 歩いた物（彗星・跡・目印・光の回り込み）の写し方：今いる R の世界の S³ の上（左の球はいつも外の球の上）。
    ///   ダイブで寄る間は R ＝ 1 の大きさへなめらかに広げる（寄り切ると今までのダイブと同じ。4D のカメラが小さい S³ の中へ入ると、外の星・極の印がカメラの後ろへ回って画面をおおうので）。地図はいつも R ＝ 1 の大きさ
    ///   ドリルの間は本当の半径のまま（中心へ落ちていくのが見える）
    var walkK: Double {
        guard side == .right, !overview, st.worldR < 0.9995 || st.drillK > 0 else { return 1 }
        let normal = st.worldR + (1 - st.worldR) * (dvT > 0 ? Self.diveEase(dvT).1 : 0)
        return normal + (st.worldR - normal) * st.drillK
    }
    func wPlace(_ p: SIMD4<Double>) -> (SIMD3<Double>, Double) { walkPlace(p * walkK) }
    /// 検査だけ：花火・彗星の頭を前の描き方（画面の上でいつも同じ大きさ）で
    static var seeOld = false
    /// 花火の玉の大きさの上限（seeK の cap）：「正確」では上限なし
    var fireCap: Double { st.fireReal ? 1e9 : 5 }
    /// 花火の 大きさの倍率・頭の光・尾の光。14 個が集まる所（打ち上げ・真裏）が真っ白にならないようにする（dK：ダイブ 1・地図や外から見る絵 0）。真裏の尾は明るいまま
    ///   正確（real）：大きさは変えず、光だけを弱く（打ち上げでは頭と尾を同じだけ弱くして、玉が尾に負けないように）
    ///   見やすく：地図では玉を 0.45 倍まで小さく。ダイブでは大きさはそのままで、頭の光を弱く
    static func fireLook(_ t: Double, _ real: Bool, _ dK: Double) -> (Double, Float, Float) {
        let away: Double = abs(sin(t)), far: Bool = cos(t) < 0, dim: Double = (far ? 0.5 : 0.7) * (1 - sm01(away / 0.5))
        if real { let head = Float(1 - dim); return (1, head, far ? 1 : head) }
        let g0: Double = 0.45 + 0.55 * sm01(away / 0.75)
        return (g0 + (1 - g0) * dK, Float(1 - dim * dK), far ? 1 : Float(1 - 0.35 * dim * dK))
    }
    /// ダイブで、S³ の点 p（画面の 3D では c）にある小さな物の、画面の上の大きさ。90° 先（三人称で前を見た時）を 1 とした倍率で、球殻と同じ 4D の遠近。
    ///   cap：すぐそばは本当は 30〜60 倍になって画面が真っ白になるので、ここへなめらかに頭打ち（遠い・近いの順番は変わらない）
    func seeK(_ p: SIMD4<Double>, _ c: SIMD3<Double>, _ eye: SIMD3<Double>, cap: Double = 5) -> Double {
        let v = effM * (p * Self.R) + effTr, s = effCamW / max(effClamp, effCamW - v.w)
        let q: Double = 2.57 * s / max(1e-6, simd_length(eye - c))
        return q / (1 + (q / cap) * (q / cap)).squareRoot()
    }
    /// 投影（新）・輪郭：S³ の点（長さ 1）を左の球へ（半径 1 の大きさ。輪郭の外側を円にもどす outK はかけない）。
    ///   歩いた跡・極・円錐の線で同じ写し方：4D で回して捨てる軸の向きから影を落とし、その点の球殻（w の高さ）のずれ（演出）を足す
    /// 潰した時の遠近（玉ねぎ）の倍率：捨てた軸（ふだん z）の向きの深さ hid（左の球の大きさ R の単位）で camW／(camW − hid)。
    ///   左の影は捨てた軸の向きから見ているので、その目に近い側（＋）の殻ほど大きく。z を 4D の目と同じ遠近で見る
    ///   アナロジーを捨てるモード：右は最後に Z-W −90° を足すので、右の 4D の目の深さは w′ ＝ −z（捨てた z の反対）。入れかえの進みで向きを反対へ
    func leftPerspS(_ hid: Double) -> Double {
        let k = st.lPerspK(); guard k > 0 else { return 1 }
        let d = hid * (1 - 2 * st.zwSwapK())
        return 1 + (st.camW / max(0.6, st.camW - d) - 1) * k
    }
    /// ダイブ画面のカメラが見ている向きを、S³ の上の向き（今いる所に接する 4D の向き）に直して覚える（S² のダイブの連動用）。
    ///   今いる所のまわりの写し方（wPlace）を 3 本の接する向きで調べて（ヤコビ行列）、カメラの前の向きをそれで割り戻す
    func updateDiveLook() {
        guard dvT > 0.5, st.s2Map || st.s3Flat, let w = (esrc)?() else { HyperLabState.diveLook4 = nil; HyperLabState.diveFrame4 = nil; return }
        let p = w.pos
        func tang(_ v: SIMD4<Double>) -> SIMD4<Double>? { let t = v - p * simd_dot(v, p), l = simd_length(t); return l > 1e-9 ? t / l : nil }
        guard let e1 = tang(w.fwd), let e2r = tang(w.vR) else { HyperLabState.diveLook4 = nil; return }
        var e2 = e2r - e1 * simd_dot(e2r, e1); e2 = simd_normalize(e2)
        var e3 = w.vU - p * simd_dot(w.vU, p) - e1 * simd_dot(w.vU, e1) - e2 * simd_dot(w.vU, e2)
        guard simd_length(e3) > 1e-9 else { HyperLabState.diveLook4 = nil; return }
        e3 = simd_normalize(e3)
        let eps = 1e-3, p0 = wPlace(p).0
        func col(_ e: SIMD4<Double>) -> SIMD3<Double> { (wPlace(simd_normalize(p + e * eps)).0 - p0) / eps }
        let J = simd_double3x3(columns: (col(e1), col(e2), col(e3)))
        guard abs(J.determinant) > 1e-12 else { HyperLabState.diveLook4 = nil; return }
        let (_, rv, uv, b) = camBasis(), Ji = J.inverse
        func lift(_ v3: SIMD3<Double>) -> SIMD4<Double> { let a = Ji * v3; return e1 * a.x + e2 * a.y + e3 * a.z }
        let t = lift(-b)
        HyperLabState.diveLook4 = simd_length(t) > 1e-9 ? simd_normalize(t) : nil
        // 前・右・上を、今いる所に接する直交する 3 本へ（前を先に、右・上の順に整える）
        if let f4 = HyperLabState.diveLook4 {
            var r4 = lift(rv * mirrorX); r4 -= f4 * simd_dot(r4, f4)   // ダイブの画面は左右の鏡：画面の右（3D では −右）を S³ の右に
            var u4 = lift(uv); u4 -= f4 * simd_dot(u4, f4)
            if simd_length(r4) > 1e-9 { r4 = simd_normalize(r4); u4 -= r4 * simd_dot(u4, r4)
                HyperLabState.diveFrame4 = simd_length(u4) > 1e-9 ? (f4, r4, simd_normalize(u4)) : nil
            } else { HyperLabState.diveFrame4 = nil }
        } else { HyperLabState.diveFrame4 = nil }
    }
    /// 投影（新）の点の写し方のうち、コマの間は変わらない物（4D の回転の行列・左の見方・パンケーキの厚みの向き・ずらし・遠近）。
    ///   跡・予定の線の点ごとに求め直すと、@Published を 1 点で何十回も読んで重かった（ダイブの出入りで一瞬止まる）。描いている間（encode）だけ覚えて使う
    struct P3Frame {
        var M: simd_double4x4, a: SIMD3<Double>, b: SIMD3<Double>, hh: SIMD3<Double>, g: SIMD3<Double>
        var lzw3: Bool, hint: SIMD3<Double>, pk: Double, camW: Double, sw: Double
    }
    func p3Frame() -> P3Frame {
        if p3Live, let f = p3F, p3Key.0 == p3Serial, p3Key.1 == st.zwOut { return f }
        let (a, b, hh) = f3()
        let M = simd_double4x4(columns: (st.rot4(SIMD4<Double>(1, 0, 0, 0)), st.rot4(SIMD4<Double>(0, 1, 0, 0)), st.rot4(SIMD4<Double>(0, 0, 1, 0)), st.rot4(SIMD4<Double>(0, 0, 0, 1))))
        let lzw3 = st.lzw == 3
        var g = SIMD3<Double>(0, 0, 1)
        if lzw3 {
            let ux: SIMD3<Double> = SIMD3(M.columns.0.x, M.columns.0.y, M.columns.0.z)
            let uy: SIMD3<Double> = SIMD3(M.columns.1.x, M.columns.1.y, M.columns.1.z)
            let uz: SIMD3<Double> = SIMD3(M.columns.2.x, M.columns.2.y, M.columns.2.z)
            let g0 = SIMD3<Double>(simd_dot(hh, ux), simd_dot(hh, uy), simd_dot(hh, uz))
            g = simd_length(g0) < 1e-6 ? SIMD3<Double>(0, 0, 1) : simd_normalize(g0)
        }
        let f = P3Frame(M: M, a: a, b: b, hh: hh, g: g, lzw3: lzw3, hint: hint3Dir() * hintShift(), pk: st.lPerspK(), camW: st.camW, sw: 1 - 2 * st.zwSwapK())
        if p3Live { p3F = f; p3Key = (p3Serial, st.zwOut) }
        return f
    }
    func p3Place(_ p: SIMD4<Double>) -> SIMD3<Double> {
        let f = p3Frame()
        let c: SIMD4<Double> = f.M.columns.3 * p.w
        var v: SIMD4<Double> = f.M * p
        if f.lzw3 {                                                  // 投影（新）：輪は層の影（パンケーキ）の縁の大円なので、点も同じ平らなメントスへ（厚みの向き g の成分を落とす）
            let u0 = SIMD3<Double>(p.x, p.y, p.z), u: SIMD3<Double> = u0 - f.g * simd_dot(u0, f.g)
            let vx: SIMD4<Double> = f.M.columns.0 * u.x, vy: SIMD4<Double> = f.M.columns.1 * u.y, vz: SIMD4<Double> = f.M.columns.2 * u.z
            v = c + vx + vy + vz
        }
        let hid = simd_dot(f.hh, SIMD3<Double>(c.x, c.y, c.z))
        let v3 = SIMD3<Double>(v.x, v.y, v.z)
        let l3 = SIMD3<Double>(simd_dot(f.a, v3), simd_dot(f.b, v3), v.w)
        var s = 1.0
        if f.pk > 0 { let d = hid * Self.R * f.sw; s = 1 + (f.camW / max(0.6, f.camW - d) - 1) * f.pk }   // leftPerspS と同じ
        let hv: SIMD3<Double> = f.hint * hid
        return l3 * s + hv
    }
    /// 前の写し方（確かめで くらべる用）
    func p3PlaceSlow(_ p: SIMD4<Double>) -> SIMD3<Double> {
        let (_, _, hh) = f3(), c = st.rot4(SIMD4<Double>(0, 0, 0, p.w))
        var v = st.rot4(p)
        if st.lzw == 3 {                                             // 投影（新）：輪は層の影（パンケーキ）の縁の大円なので、点も同じ平らなメントスへ。
            //   傾いてパンケーキに厚みが出た時、厚みの向き g の成分を落とす（落とさないと、極や跡が輪の束の外へはみ出す）。回していない時は今までと同じ
            func xyz(_ q: SIMD4<Double>) -> SIMD3<Double> { SIMD3(q.x, q.y, q.z) }
            let Ux = st.rot4(SIMD4<Double>(1, 0, 0, 0)), Uy = st.rot4(SIMD4<Double>(0, 1, 0, 0)), Uz = st.rot4(SIMD4<Double>(0, 0, 1, 0))
            var g = SIMD3<Double>(simd_dot(hh, xyz(Ux)), simd_dot(hh, xyz(Uy)), simd_dot(hh, xyz(Uz)))
            g = simd_length(g) < 1e-6 ? SIMD3<Double>(0, 0, 1) : simd_normalize(g)
            let u0 = SIMD3<Double>(p.x, p.y, p.z), u = u0 - g * simd_dot(u0, g)
            v = c + Ux * u.x + Uy * u.y + Uz * u.z
        }
        let hid = simd_dot(hh, SIMD3(c.x, c.y, c.z))
        let pl = toL3(v) * leftPerspS(hid * Self.R) + hint3Dir() * (hid * hintShift())
        return pl
    }
    /// 自分地図のえぐる球の中心：いちばん奥が自分（me）にちょうど接するように、目の側へ半径ぶん出した所
    static func naviCarveBall(me: SIMD3<Double>, eye: SIMD3<Double>, r: Double) -> SIMD3<Double>? {
        let d: SIMD3<Double> = eye - me
        guard simd_length(d) > 1e-9, r > 0 else { return nil }
        return me + simd_normalize(d) * r
    }
    func walkPlace(_ p: SIMD4<Double>) -> (SIMD3<Double>, Double) {
        let R = Self.R, camW = side == .right ? effCamW : st.camW
        if side == .right {                                                // 右はカメラの向きを使わない（camBasis は重いので、左の時だけ求める）
            let v = effM * (p * R) + effTr, s = camW / max(effClamp, camW - v.w) * Self.SCALE
            var P = SIMD3(v.x, v.y, v.z) * s
            if flatK > 0 { P[flatAx] -= flatK * flatC * (s - Self.SCALE) }   // 切り口をまっすぐ：刃の向きにだけ、w の遠近で広がった分を戻す（殻は丸いまま横にすべる。シェーダーの hproj と同じ）
            let fc = smoothstep(-0.1, 0.05, (v.w - R * R / camW) / R); return (P, groundNow ? fc + (1 - fc) * groundK : fc)
        }
        if st.p3 {                                                       // 投影（新）・輪郭：輪と同じく 4D で回して、捨てる軸の向きから影を落とし、その球殻のずれ（演出）を足す（p3Place）
            let pl = p3Place(p)
            return ((st.lzw == 8 ? outK * pl : pl) * R, 1)
        }
        let eye = camBasis().0
        var q = SIMD3(p.x, p.y, p.w)
        if st.lzw == 4 {                                                 // 投影（回転）：輪と同じ写し方。Z-W で回した z・w を、目 k で（残る軸・z を出す所・縦）へ写す
            //   z を出す所は k·z ＋ √(1−k²)·（入れかえた軸）
            let cs = cos(st.zw), sn = sin(st.zw), zd = cs * p.z - sn * p.w, wd = sn * p.z + cs * p.w
            let k = st.zwEyeNow(), kap = (max(0, 1 - k * k)).squareRoot(), ps = st.zwPsi
            if st.zwAxis == 2 { q = SIMD3(k * zd + kap * p.x, p.y, wd) }
            else { let a = p.x, b = k * zd + kap * p.y; q = SIMD3(a * cos(ps) - b * sin(ps), a * sin(ps) + b * cos(ps), wd) }
            //   表面へは押し出さない（本当の影の場所：アナ極は赤い輪の真ん中、点は自分の層の輪の中に）
            let w = leftRot() * (q * R), n = simd_length(w)
            return (w, n < 1e-6 ? 1 : smoothstep(-0.15, 0.1, simd_dot(w / n, simd_normalize(eye - w)) * min(1, n / (R * 0.5))))
        }
        let l = simd_length(q); q = l < 1e-9 ? SIMD3(0, 0, 1) : q / l
        let w = st.lzw == 5 ? left4(p) * (R * 1.012) : leftRot() * (q * R * 1.012)   // 4 軸（斜め）：目印も同じ 4D 回転と斜めの影で
        return (w, smoothstep(-0.15, 0.1, simd_dot(simd_normalize(w), simd_normalize(eye - w))))
    }
    /// 強い照り返しのよけ：殻が平たくなる向きでは、何枚もの殻の照り返しが同じ所へ重なって白いかたまりになる。少ない点で殻の照り返しを足して、
    ///   画面の粗い升目でいちばん強い所を測り、強いと判断した間だけ反射を切る（さっと切って、弱くなったら戻す自動）。測るのは 1 秒に 10 回
    var glintT = -9.0, glintLast = -9.0, glintNow = 0.0, glintK: Float = 1, glintCut = false, glintFlashT = -99.0, glintNext = 0.0
    static var glintLo = 5.5, glintHi = 7.5
    static var glintLog = false
    var camLogT = -9.0, railI = 0, railN = 0, railTrailN = 0, railG = -1
    /// 輪切りの切り口の球の上の彗星（drawSliceWalk）：前のコマの 刃からの距離と場所・彗星が刃を通りぬけた所の光の輪（場所と時刻）
    var followT = 0.0
    var sliceWalkS: Double? = nil, sliceWalkPos: SIMD4<Double>? = nil, slicePings: [(p: SIMD4<Double>, t: Double)] = []
    /// 周の区切りの線：railEnd ＝ 先の線の終わり（−1 は道の終わりまで）、railTail ＝ まだ道の終わりの側を走っている（その先に、道のはじめから railEnd までが続く）、
    ///   railT0 ＝ 区切りの時刻（新しい線が伸びていく・前の周の線が消えていく）、railGhost ＝ 前の周の線
    var railEnd = -1, railTail = false, railT0 = -99.0, railGhost: [SIMD4<Double>] = [], railPrev: [SIMD4<Double>] = []
    static let glintL1 = simd_normalize(SIMD3<Double>(5, 12, 8))
    /// 当たった瞬間（極・目印が「通った」になった時刻）：ピカッと光らせる。前のコマの「通った」を覚えて比べる（初めのコマは光らせない）
    /// 光っている間（1 秒）は描き続ける（当たった瞬間の記録は Journey.hitPulse）
    var flashing: Bool { let now = HLClock.now(); return Journey.hitPulse.contains { now - $0.t < 1.0 && $0.t <= now } }
    // ---- ダイブ ----
    var effM = matrix_identity_double4x4, effCamW = 3.8, effClamp = 0.6, diveFov = 70.0
    /// ショーカメラ D（超広角・自分地図と同じ）の効き（0〜1）と、向きをならす時刻
    var mapLikeK = 0.0, mapLikeT = -1.0, mapLikeOn = false
    var lastSz = CGSize(width: 1, height: 1)                          // 今描いている絵の大きさ（画素）
    var skyHazePipe: MTLRenderPipelineState!, skyStarPipe: MTLRenderPipelineState!                           // さんぽと同じ空の天の川の淡い光
    /// さんぽと同じ星（実験）：さんぽの星の shader を、超球の絵の形式（深さ・マルチサンプル）で。足し合わせ
    lazy var sanpoStarPipe: MTLRenderPipelineState? = {
        guard let r = HyperLabState.walkRendererGet?() else { return nil }
        let (vf, ff) = r.starFunctions(); guard let vf, let ff else { return nil }
        let p = MTLRenderPipelineDescriptor(); p.vertexFunction = vf; p.fragmentFunction = ff
        p.colorAttachments[0].pixelFormat = .bgra8Unorm; p.depthAttachmentPixelFormat = .depth32Float; p.rasterSampleCount = msHere
        let c = p.colorAttachments[0]!; c.isBlendingEnabled = true; c.rgbBlendOperation = .add; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .one
        c.alphaBlendOperation = .add; c.sourceAlphaBlendFactor = .zero; c.destinationAlphaBlendFactor = .one
        return try? device.makeRenderPipelineState(descriptor: p)
    }()
    /// ショーカメラ D で引いた時、彗星・矢印の大きさを 3D のまま保つ倍率（ふだん 1。引いた分だけ小さく ＝ 画面では遠くの物として小さく見える）
    var sizeK = 1.0
    /// ショーカメラ D：球（S³ をいちばん外まで写した玉）が画面にぎりぎり入るカメラの距離
    func zoomFitDist(_ fovDeg: Double) -> Double {
        let cw = camWBase(), R = Self.R
        var rb = 0.0
        for i in 0...96 { let w = -1 + 2 * Double(i) / 96; rb = max(rb, R * Self.SCALE * (1 - w * w).squareRoot() * cw / max(0.6, cw - w * R)) }
        return rb / sin(fovDeg * .pi / 360) * 1.03
    }
    var p3Live = false, p3Serial = 0, p3Key = (-1, 0.0), p3F: P3Frame? = nil   // 投影（新）の点の写し方の、コマごとの覚え（p3Frame）
    var flatK = 0.0, flatAx = 0, flatC = 0.0, flatTime = 0.0          // 切り口をまっすぐ（ばっさり）：強さ（ふわっと 0→1）・刃の軸（x′ y′ z′）・刃の位置
    /// 地平球（さんぽの設定）：ダイブの間、自分から 90° より先を隠す強さ（寄るほど強く）と、そのコマの自分のいる所
    var hzK = 0.0, hzPos = SIMD4<Double>(0, 0, 0, 1)
    /// 4D の地上へ入る割合（0：全体の眺め → 1：地上の目）。入る・出る時に約 1 秒でなめらかに
    var groundK = 0.0, groundKT = -1.0
    static var instantAnim = false   // 確かめの絵：ふわっと変わる所を すぐに終わらせる（切り口をまっすぐ）
    static var hzForce = false                                         // 確かめの絵用：さんぽの窓がなくても地平球にする
    /// 4D の地上：このコマで使っているか・4D の目の高さ（半径の倍。三人称のダイブと同じ）・目の場所へ動かす分・見る向き
    var groundNow = false, effTr = SIMD4<Double>(0, 0, 0, 0), gF = SIMD4<Double>(0, 0, 0, 0)
    static let groundH = 1.15, groundCam = 1.6
    /// 4D の地上の地平線が画面のどの高さに見えるか（画面の横 64 等分ごと、uv の y・0 が上）。地平線の 2 次元の球面を細かく点に取って写し、各列でいちばん上の点
    func groundHorizon(_ w: HyperLabState.Walk, _ mvp: simd_float4x4) -> [Float] {
        let s = w.pos, H = Self.groundH, ch = 1 / H, sh = (1 - ch * ch).squareRoot()
        var top = [Float](repeating: .nan, count: 64)
        for i in 0..<48 { let th = Double.pi * (Double(i) + 0.5) / 48
            for j in 0..<96 { let ph = 2 * Double.pi * Double(j) / 96
                let side: SIMD4<Double> = w.vR * cos(ph) + w.vU * sin(ph)
                let t: SIMD4<Double> = w.vL * cos(th) + side * sin(th)
                let q: SIMD4<Double> = s * ch + t * sh
                let e: SIMD4<Double> = q - s * H
                guard simd_dot(e, gF) / max(1e-9, simd_length(e)) > 0.3 else { continue }
                let P = walkPlace(q).0, c = mvp * SIMD4<Float>(Float(P.x), Float(P.y), Float(P.z), 1)
                guard c.w > 1e-4 else { continue }
                let ux = (c.x / c.w + 1) / 2, uy = (1 - c.y / c.w) / 2
                guard ux >= -0.02, ux <= 1.02 else { continue }
                let b = min(63, max(0, Int((ux * 63).rounded())))
                if top[b].isNaN || uy < top[b] { top[b] = uy }
            }
        }
        let have = top.indices.filter { !top[$0].isNaN }
        if have.isEmpty { return [Float](repeating: simd_dot(gF, s) < 0 ? -1 : 2, count: 64) }   // 地平線が画面の外：下を見ていれば全部地面、上なら全部空
        for i in top.indices where top[i].isNaN { let n = have.min { abs($0 - i) < abs($1 - i) }!; top[i] = top[n] }
        for _ in 0..<2 {                                                  // 列ごとの段差をならす（地平線の光に縦の筋が出ないよう）
            let t0 = top
            for i in top.indices {
                let a: Float = t0[max(0, i - 1)], b: Float = t0[i], c: Float = t0[min(63, i + 1)]
                top[i] = (a + b + b + c) * 0.25
            }
        }
        return top
    }
    func hzVis(_ p: SIMD4<Double>) -> Double {
        guard hzK > 0 || groundNow else { return 1 }
        let l = simd_length(p); guard l > 1e-9 else { return 1 }
        let q = p / l, c = simd_dot(q, hzPos); var a = 1.0
        if hzK > 0 { a *= 1 - hzK * (1 - smoothstep(0.0, 0.2, c)) }
        if groundNow {                                                    // 4D の地上：地平線の先と、目の前の 70° より外は描かない（シェーダーの hzA と同じ）
            let H = Self.groundH, e = q - hzPos * H, fr = simd_dot(e, gF) / max(1e-5, simd_length(e))
            a *= 1 - groundK * (1 - smoothstep(1 / H - 0.003, 1 / H + 0.003, c) * smoothstep(0.25, 0.4, fr))
        }
        return a
    }
    /// おくれて追うカメラの向き（S³ の自分のいる所の接空間）と、彗星が画面の中で先へ出た分（3D）・カメラの傾き（バンク）
    var lagR: SIMD4<Double>?, lagU = SIMD4<Double>(), lagL = SIMD4<Double>(), lagT = 0.0
    var leadOff = SIMD3<Double>(), bank = 0.0, lagMix = 0.0
    /// 彗星の頭のゆがみ（3D。曲がる向き・強さ）：すぐ追う向き warpL からのずれを、ばね（少し揺れる）でならす
    var warpL: SIMD4<Double>?, headWarp = SIMD3<Double>(), headWarpV = SIMD3<Double>()
    /// オートカメラの見せ場：前の方に目印・極・道の点・カーブが近づくと、カメラが少しそちらを向き、彗星は画面の空いた所（反対側、
    ///   左右・上下どこでも）へずれて、行き先が見える。通り過ぎるとゆっくり元の構図へ。focusDir：行き先の向き（3D）、focusW：強さ 0〜1
    var focusDir = SIMD3<Double>(), focusW = 0.0, focusT = 0.0
    /// ハイライトは一瞬：同じ行き先へは 1.6 秒だけ向き、通り過ぎて離れるまでは、もう向かない（focusKey：今の行き先、focusAge：向いている時間）
    var focusKey = "", focusAge = 0.0, focusUsed: Set<String> = []
    /// 球面さんぽで歩いた跡と今いる所（お遊び）。
    ///   右：S³ はこの超球そのもの。歩いた点 (x, y, z, w) を R 倍して、殻と同じ 4D の回転・遠近で写す（超球の面の上を這う光の線）。
    ///   左：2 次元とのアナロジー。4 つ目の z を落とした影 (x, y, w) を球の上へ（左の高さ z は右の w。輪と同じ対応）。
    ///   線はカメラに向いた帯（にじみの太い帯＋芯）、古い所ほど青く淡く、新しい所ほど白く明るい。超球（球）の奥の側は薄く。今いる所は青緑の玉
    /// 光の回り込み（超球の大きな画面。アナ極・カタ極の近くで）：自分から全方向へ出た大円は、超球を回って自分の反対側の 1 点に集まる。
    ///   その線を光らせて、反対側から出た光の粒が回り込んで自分へ届くところを見せる。反対側が極のそばに来るので、極の色が視界いっぱいに追い上げて見える
    static let wrapDirs: [SIMD3<Double>] = (0..<18).map { i in
        let z = 1 - 2 * (Double(i) + 0.5) / 18, a = Double(i) * 2.399963, r = (1 - z * z).squareRoot()
        return SIMD3(r * cos(a), r * sin(a), z)
    }
    /// ときどき彗星が画面の手前へ迫る強さ（0〜1）。たまにだけ（3 つのゆっくりした波が重なって強まる時。メリハリが大事）。
    ///   迫る間は、予定の道の矢印の間も詰めて見せる（望遠のように、奥行きが詰まって見える）
    var surgeK: Double {
        guard side == .right, st.autoCam, dvThird > 0.3 else { return 0 }
        let mix = st.noSink ? (st.camHeld ? 0 : 1) : st.surgeMix          // 書き出しは記録のまま。ふだんはオートの入り切り（ドラッグ・フリー）でなめらかに
        guard mix > 1e-3 else { return 0 }
        let t = nowT, zw = max(0, sin(t * 0.21) * sin(t * 0.53 + 0.7) * sin(t * 0.083 + 2.1))
        return smoothstep(0.3, 0.7, zw) * mix
    }
    // 目印の色の候補：金・暖かい白・水色・青白・桃色・若葉
    static let beadPalette: [SIMD4<Float>] = [SIMD4(1.0, 0.78, 0.35, 1), SIMD4(1.0, 0.93, 0.8, 1), SIMD4(0.5, 0.9, 1.0, 1), SIMD4(0.75, 0.85, 1.0, 1), SIMD4(1.0, 0.68, 0.9, 1), SIMD4(0.65, 1.0, 0.7, 1)]
    static let beadAxisTint: Float = 0.3                                // 軸の色をどれだけ混ぜるか（ほんのり）
    static let beadStretch = Double(ProcessInfo.processInfo.environment["S3_BEAD"] ?? "") ?? 2.2   // 光のビーズの、まっすぐな所で進む向きに伸びる長さ（1 で球。確かめの絵でくらべる。曲がる所はまるくなる）
    var planWAcc = 0.0, planWLast: Double? = nil               // 粗密：歩いたぶんの重みつきの道のり（矢印の並びのもと）と、前のコマの歩いた道のり
    var curveSpin: [Int: Double] = [:]                       // 立体の矢印ごとの、カーブで自分から回った角
    var spinSm: [Int: (r: Double, v: Double)] = [:]          // 立体の矢印ごとの、ドミノのスピンの回り（ばね。風に吹かれるように）
    var planRoll: (r: Double, v: Double)? = nil                 // 立体の矢印の鎖全体の回し（ばね）
    var planFrame: SIMD4<Double>? = nil                         // 立体の矢印の、道の始まりでの横の向き（平行移動で運ぶもと）
    var arrowRoll: [Int: (r: Double, v: Double)] = [:]          // 予定の道の矢印ごとの、水平の軸の傾き（ばねでゆっくり追う）
    var arrowSm: [Int: (dev: Double, bank: Double, dv: Double, bv: Double)] = [:], arrowSmT = 0.0   // 予定の道の矢印ごとの、向きのずれと傾き（とその速さ。スピードメーターの針のように、ばねで動く）
    var marchGap = 0.0                                         // 寄った時の予定の道の矢印の間隔（S³ の道のり。ゆっくり合わせる）
    var railLast = 0                                           // 通った矢印の番号（線路の音）
    static var railGap = 0.0                                           // 今の矢印の間隔（決まった道から作る書き出しの音で使う）
    /// ミニ地図の係：最後に描いた時のカメラの行列（球が絵のどこに映るかを出す）
    var lastMVP = matrix_identity_float4x4
    /// ミニ地図の係：小さな絵の中には描かずに取っておく札（文字・色・3D の場所・セリフ体か・軸の札か）。大きな窓の上に読める大きさで重ねる
    var miniTags: [(s: String, col: SIMD3<Float>, c: SIMD3<Double>, en: Bool, axis: Bool)] = []
    var lastFov = 37.0, lastAsp = 1.0                          // 今の絵の縦の視野（度）と横÷縦（レンズフレアを画面の上に置くため）
    /// 確かめの絵用：歩いた跡の代わり（無ければアプリのもの）
    var walkOverride: (() -> HyperLabState.Walk)?
    /// 歩いた跡などの読み口（確かめの絵では walkOverride、ふだんは 1 コマに 1 度・なめらかにした st.walkFrame）
    var wsrc: (() -> HyperLabState.Walk)? {
        if let o = walkOverride { return o }
        guard HyperLabState.walkSource != nil else { return nil }
        return { [st] in st.walkFrame() ?? HyperLabState.Walk(trail: [], pos: SIMD4(0, 0, 0, 1)) }
    }
    /// ダイブの目の持ち主：ふだんは彗星（自分）、花火に乗っている時は、その花火の場所と向き（道は空に）。外から見る窓・地図は、いつも彗星
    var esrc: (() -> HyperLabState.Walk)? {
        guard let src = wsrc else { return nil }
        guard riding else { return src }
        return { [st] in
            var w = src(); guard let m = st.rideEye(w) else { return w }
            w.pos = m.columns.0; w.vL = m.columns.1; w.vU = m.columns.2; w.vR = m.columns.3; w.fwd = w.vL; w.head = w.vL; w.plan = []
            return w
        }
    }
    var riding: Bool { side == .right && !overview && dvT > 0 && panoFace == nil && (st.rideTo != nil || st.rideFrom != nil || (st.rideReplay?.count ?? 0) >= 16) }
    /// 中から見る（断面プラネタリウム）の入り具合：切り口だけの立体の球の時だけ。0 外 … 1 真ん中（ゆっくり始まって ゆっくり止まる）
    var sliceInNow: Double {
        guard side == .right && !overview && !mapOnly && dvT == 0 && st.sliceSolidNow else { return 0 }
        let k = max(0, min(1, st.sliceInK)); return k * k * (3 - 2 * k)
    }
    static let sliceInFov: Float = 96                                  // 中から見る時の縦の視野（度）
    /// カメラの位置と、右・上・うしろ（画面の奥と逆）の向き
    /// 絵の真ん中（手前）に見えている超球面の点と、そこで画面の上へ進む向き。真ん中に写る 4D の線（消えた軸）が 超球面をつきぬける 2 点のうち、目に近い方
    func centerPoint() -> (p: SIMD4<Double>, f: SIMD4<Double>)? {
        let Mt: simd_double4x4 = effM.transpose, R: Double = Self.R
        let a: SIMD4<Double> = simd_normalize(Mt * SIMD4<Double>(0, 0, 0, 1))
        let q: SIMD4<Double> = Mt * (-effTr) / R                       // 真ん中に写る線の上の 1 点（ふだんは原点）
        let qa: Double = simd_dot(q, a), disc: Double = qa * qa - simd_dot(q, q) + 1
        guard disc >= 0 else { return nil }
        let p: SIMD4<Double> = simd_normalize(q + a * (-qa + disc.squareRoot()))
        let up3: SIMD3<Double> = camBasis().2
        var f: SIMD4<Double> = Mt * SIMD4<Double>(up3.x, up3.y, up3.z, 0)
        f -= p * simd_dot(f, p)
        guard simd_length(f) > 1e-6 else { return nil }
        return (p, simd_normalize(f))
    }
    func camBasis() -> (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>, SIMD3<Double>) {
        if let k = panoFace { let f = FireShot.face(k); return (walkPlace(st.fireP).0, f.r, f.u, f.b) }   // 360° の光のはがきを撮る係
        let ovFixed = ovMotion || naviM != nil                           // 2 枚の地図は、右の超球の 3D の向きを使わない（地図ごとの「手で回した分」だけ）
        var yaw = side == .left ? st.lViewYaw : ovMotion ? ovViewYaw + ovSpin + st.ovDragYaw : ovFixed ? st.naviDragYaw : st.viewYaw, pit = side == .left ? st.lViewPitch : ovMotion ? max(-1.45, min(1.45, ovPitch + st.ovDragPitch)) : ovFixed ? st.naviDragPitch : st.viewPitch, dist = side == .left ? st.leftDist : st.viewDist
        if ovMotion { dist *= ovZoomK }
        if side == .right && !ovFixed { let sk = meteorShake(); yaw += sk.0; pit += sk.1 }   // 隕石がぶつかった時のゆれ
        if side == .right && dvT > 0 {                              // ダイブ：見る向きは正面へ、3D のカメラは自分のいる所（原点）へ
            let (e1, e2) = Self.diveEase(dvT)
            // 一人称：見る向きは正面、背中へ寄る（近いほどゆっくり）。三人称：斜め後ろの少し上で止まって、自分（彗星）を追う
            // 三人称の斜め：鏡が広がるのに合わせて、真後ろを通って反対側へ回り込む（鏡と合わせて、見かけはずっと同じ側の斜め後ろ）
            let mw = smoothstep(0.52, 0.78, dvT), th = dvThird
            // 花火から彗星を見る時（wk）：花火のほぼ真後ろの少し上で構えて、オートカメラの回り込み・寄り引きは使わない（前に見える彗星が画面から出ない）
            let wk = riding ? st.rideWatchK : 0, wf = 1 - wk, cy = max(-6, min(6, st.chaseYawS)), cp = max(-10, min(10, st.chasePitchS))
            let ty = th * (st.chaseYawS + (cy - st.chaseYawS) * wk) * (1 - 2 * mw) * .pi / 180, tp = th * (st.chasePitchS + (cp - st.chasePitchS) * wk) * .pi / 180, td = 0.02 + (st.chaseDistS - 0.02) * th
            yaw += (ty - yaw) * e1; pit += (tp - pit) * e1; dist = td + (dist - td) * pow(1 - e2, 1.6)
            // オートカメラ（三人称の時だけ）とズーム中に回した分（自分のまわりを回る。離すと所定の角度へゆっくり戻る）
            yaw += (st.autoYaw * dvThird) * e1 * wf; pit += st.autoPitch * dvThird * e1 * wf
            // ときどき彗星が画面の手前へ迫る（カメラとの距離がぐっと縮まり、またゆっくり離れる。ゆっくりした 2 つの波が重なって強まる時だけ）
            dist *= 1 - 0.42 * surgeK * dvThird * e1 * wf
            dist *= 1 + (st.showDist - 1) * dvThird * e1 * wf                   // ショーカメラの寄り・引き
            yaw += st.diveYawOff * e1; pit = abs(st.viewPitch) > 1.5 ? pit + st.divePitchOff * e1 : max(-1.45, min(1.45, pit + st.divePitchOff * e1))
            sizeK = 1
            if mapLikeK > 0 {                                          // ショーカメラ D（ズーム）：自分地図と同じ向きのカメラへ（鏡の分、左右の回しは逆）。手で回した分も足す（離すと元へ）
                let k = mapLikeK * mapLikeK * (3 - 2 * mapLikeK) * e2, d0 = dist
                // 引き：左はしは自分の真上へ寄る（ふだんの追いかけの近さ）、右はしは球が画面にぎりぎり入る所。間は掛け算でなめらかに
                let cv = coverNow(), fv = Double(Self.fitFov(80, Float(lastAsp * (1 - cv)))), dNear = max(0.12, 0.6 * d0), dFar = max(dNear, zoomFitDist(fv))
                let dz = dNear * pow(dFar / dNear, max(0, min(1, st.showDT)))
                yaw += (-st.naviDragYaw + st.autoYaw + st.diveYawOff - yaw) * k; pit += (max(-1.45, min(1.45, st.naviDragPitch + st.autoPitch + st.divePitchOff)) - pit) * k; dist += (dz - dist) * k   // ドラッグ（diveYawOff）は離すと戻る
                sizeK = min(1, d0 / max(1e-6, dist))                   // 彗星・矢印は 3D の大きさのまま（引いた分だけ画面では小さく）
            }
        }
        let inK = sliceInNow; if inK > 0 { dist += (0.002 - dist) * inK }   // 中から見る：カメラを球の真ん中へ（見る向きはそのまま。向こうの壁が空になる）
        var eye = SIMD3(sin(yaw) * cos(pit), sin(pit), cos(yaw) * cos(pit)) * dist
        let f = simd_normalize(-eye), up = SIMD3<Double>(0, cos(pit) < 0 ? -1 : 1, 0)   // 頭の上をこえている間（Y-Z の つまみ・連続回転）は「上」を逆に：こえる所で絵が飛ばない
        var r = simd_normalize(simd_cross(f, up)), uu = simd_cross(r, f)
        let ez = side == .right && dvT > 0 ? Self.diveEase(dvT).0 * (1 - mapLikeK) * (riding ? 1 - st.rideWatchK : 1) : 0     // カメラのずらしや傾きは、ズームといっしょに 0 から始まり 0 で終わる（超球へ戻った瞬間に絵が飛ばない）
        if side == .right && dvT > 0 && focusW > 0 {
            // 見せ場：行き先が画面の真ん中寄りに来るよう、カメラを行き先の側へずらす（彗星は反対側の空いた所へ。左右・上下どこでも）。
            //   行き先がちょうど彗星の真後ろに重なる時は、彗星を下へずらす
            var dd = r * simd_dot(focusDir, r) + uu * simd_dot(focusDir, uu) * (st.camShow ? 0.35 : 1)   // ショーカメラは上下へはあまりずらさない（彗星が画面の下へ寄りすぎない）
            let dl = simd_length(dd)
            if dl > 0.25 { dd = dd / dl } else { let e: Double = (0.25 - dl) * 4; dd = simd_normalize(dd + uu * e) }   // 型を書いて分ける（1 つの式だと型の推論が重い）
            eye += dd * (0.42 * dist * focusW * ez)
        }
        if side == .right && dvT > 0 && dvThird > 0.3 && leadOff != SIMD3() {
            // 疾走の揺れ：速いほど、まっすぐでも細かく震える。きつく曲がる時は、ときどき（ゆっくりした波で強まる時だけ）強く揺れる（スピード感）
            let t = CACurrentMediaTime()
            let turnK = smoothstep(0.06, 0.3, simd_length(leadOff)), spdK = 0.4 + 0.6 * st.cometSpd
            let burst = smoothstep(0.15, 0.6, (0.5 + 0.5 * sin(t * 0.9)) * (0.5 + 0.5 * sin(t * 0.37 + 1.3)) * 2)
            let calm = 1 - steadyK                                           // 揺れ止めが効いている間は、震えも止める
            let a = 0.03 * st.shakeK * calm * dist * (turnK * spdK * (0.25 + 0.75 * burst) + 0.4 * st.cometSpd * st.cometSpd) * dvThird * ez
            if a > 1e-6 {
                let jx = 0.6 * sin(t * 31) + 0.4 * sin(t * 47 + 1), jy = 0.6 * sin(t * 37 + 2) + 0.4 * sin(t * 53)
                eye += (r * jx + uu * jy) * a
            }
            eye += uu * (0.05 * st.shakeK * calm * dist * st.airLift * st.cometSpd * dvThird * ez)   // 空気の渦の揺れ（音の息づかいと同じ揚力）
        }
        if side == .right && dvT > 0 && st.showFrame != .zero {
            // ショーカメラの構図：彗星を画面の左上・右上などへ（カメラの見る所を反対へずらす）
            eye -= (r * st.showFrame.x + uu * st.showFrame.y) * (dist * dvThird * ez)
        }
        if side == .right && dvT > 0 && st.showRoll != 0 {
            // ショーカメラの斜め構え：カメラを少し傾ける
            let a = st.showRoll * dvThird * ez, cb = cos(a), sb = sin(a)
            let r2 = r * cb - uu * sb, u2 = uu * cb + r * sb
            r = r2; uu = u2
        }
        if side == .right && dvT > 0 && (bank != 0 || leadOff != SIMD3()) {
            // オートカメラ：彗星が曲がる側へ先に流れる（カメラの見る所を反対へずらす）＋あとから曲がる側へ傾く
            let d = leadOff, sh = (r * simd_dot(d, r) + uu * simd_dot(d, uu) * (st.camShow ? 0.5 : 1)) * (0.55 * dist * ez)
            eye -= sh
            let cb = cos(bank * ez), sb = sin(bank * ez)
            let r2 = r * cb - uu * sb, u2 = uu * cb + r * sb
            r = r2; uu = u2
        }
        return (eye, r, uu, -f)
    }
    func view3() -> simd_float4x4 {
        let (eye, r, uu, b) = camBasis(), f = -b
        let m = simd_double4x4(rows: [SIMD4(r, -simd_dot(r, eye)), SIMD4(uu, -simd_dot(uu, eye)), SIMD4(-f, simd_dot(f, eye)), SIMD4(0, 0, 0, 1)])
        return simd_float4x4(SIMD4<Float>(m.columns.0), SIMD4<Float>(m.columns.1), SIMD4<Float>(m.columns.2), SIMD4<Float>(m.columns.3))
    }
    /// 画面の形に合わせた縦の視野：横長の時は縦 fov のまま、縦長の時は横が fov になるよう広げる（幅と高さの狭い方に球が収まる。
    ///   仕切りで画面を広げると、球も自動で大きくなる）
    /// 右の超球の基本の視野：ふだんの距離（7.5）で、超球の輪郭（半径 ≈ 2.24）が画面の狭い方の 93% ほど（仕切りで広げると、ぎりぎりまで大きく）
    static let rightFov: Float = 37
    /// 右のパネルよけ：右の大きな画面だけ、パネルにかくれる横の割合（なめらかに追う）。シースルーの裏描き・地図・ダイブ画面はしない
    private var coverK = 0.0, coverT = -9.0
    private var pauseSig: [Double] = []
    func coverNow() -> Double {
        if seeAsp != nil { return mainPane ? coverK : 0 }               // シースルー：右の窓と同じずらし（このコマの値）のまま。なめらかに追う値は動かさない
        let want = mainPane ? max(0, min(0.6, st.rightCover)) : 0
        let now = HLClock.now(), dt = min(0.1, max(0, now - coverT)); coverT = now
        coverK += (want - coverK) * (1 - exp(-dt * 10)); if abs(want - coverK) < 1e-4 { coverK = want }
        return coverK
    }
    /// 画面の中心を、かくれる割合 c のぶん左へ（クリップ座標で x − c）
    func coverClip(_ c: Double) -> simd_float4x4 {
        simd_float4x4(rows: [SIMD4(1, 0, 0, Float(-c)), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1)])
    }
    static func fitFov(_ fovDeg: Float, _ asp: Float) -> Float {
        guard asp < 1 else { return fovDeg }
        return 2 * atan(tan(fovDeg * .pi / 360) / max(0.05, asp)) * 180 / .pi
    }
    static func persp(_ fovDeg: Float, _ asp: Float) -> simd_float4x4 {
        let n: Float = 0.1, f: Float = 100, ys = 1 / tan(fovDeg * .pi / 360), xs = ys / asp
        return simd_float4x4(rows: [[xs, 0, 0, 0], [0, ys, 0, 0], [0, 0, f / (n - f), f * n / (n - f)], [0, 0, -1, 0]])
    }
}


/// 絵の動き（切りかえのふわっ・ピカッ・またたき・大円の見せ方など）の時計。
///   ふだんは本物の時計。動画を書き出す間だけ、書き出しの時計（1/60 秒ずつ、重ねるコマは さらに細かく）に差しかえる。
///   書き出しはリアルタイムよりゆっくり描くので、本物の時計のままだと、その所だけ速く進んで、ちらつき・とびになっていた
enum HLClock {
    static var override: Double? = nil
    static func now() -> Double { override ?? CACurrentMediaTime() }
    /// 書き出しで 1 コマを重ねる時の、画面の上のずらし（画素）。同じ瞬間を少しずつずらして描いて平均する（線のギザギザ・チラチラだけ消えて、ブレない）
    static var jitterPx = SIMD2<Float>(0, 0)
    /// j 枚目のずらし（N 枚で 1 画素の中にちらばる。Halton 列）
    static func jitter(_ j: Int, _ n: Int) -> SIMD2<Float> {
        guard n > 1 else { return .zero }
        func h(_ i: Int, _ b: Int) -> Float { var f: Float = 1, r: Float = 0, k = i; while k > 0 { f /= Float(b); r += f * Float(k % b); k /= b }; return r }
        return SIMD2(h(j + 1, 2) - 0.5, h(j + 1, 3) - 0.5)
    }
}
