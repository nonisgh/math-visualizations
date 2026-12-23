// 描く仕組み：Metal のパイプラインと、毎コマのシェーダーへの値（ウェブ版の setRayUniforms・rebuildMarks にあたる）
import Foundation
import Metal
import MetalKit
import QuartzCore
import simd

/// シェーダーの Uni と同じ並び（256 バイト）
struct Uni {
    var P = SIMD4<Float>(), R = SIMD4<Float>(), U = SIMD4<Float>(), F = SIMD4<Float>()
    var L0 = SIMD4<Float>()
    var res = SIMD2<Float>(1, 1); var tanF: Float = 0; var maxD: Float = 0
    var fog: Float = 0, fade: Float = 0, uni: Float = 1, depth: Float = 0
    var shellOp: Float = 0, shellBack: Float = 0, shellRange: Float = 0, shMin: Float = 0
    var shellLum: Float = 0, gridSt: Float = 0; var shellN: Int32 = 11; var shell: Int32 = 1
    var shellSolid: Int32 = 0, shellBare: Int32 = 0, eq: Int32 = 1, nm: Int32 = 0
    var passes: Int32 = 4, orient: Int32 = 0, lite: Int32 = 0, webTies: Int32 = 0
    var glow: Float = 0, edr: Float = 1, band: Float = 0, nebStep: Float = 0.1
    var pic: Int32 = 0, ghostBack: Int32 = 0, lens: Int32 = 0, neb: Int32 = 0
    var fovY: Float = 0, picLine: Float = 0.3, nebK: Float = 1, wireFloor: Float = 0
    var circ: Int32 = 0, room: Int32 = 0, space: Int32 = 0, shAx: Int32 = 0
    var tube: Float = 0.02, pixAng: Float = 0.002, lineW: Float = 0, solidWire: Float = 0.35
    var hazeK: Float = 1, lineViv: Float = 0, shCut: Float = 0, xpad2: Float = 0
    var BR = SIMD4<Float>(), BU = SIMD4<Float>(), BF = SIMD4<Float>()   // 体の向き（進む向きの枠。自分の模型の向き）
    var G0 = SIMD4<Float>(1, 0, 0, 0), G1 = SIMD4<Float>(0, 1, 0, 0), G2 = SIMD4<Float>(0, 0, 1, 0)   // 世界の xyz → 球層の網目の枠（行ごと。ウェブ版の uGridM）
    var DR = SIMD4<Float>(), DU = SIMD4<Float>(), DF = SIMD4<Float>()   // デモの模型の向き（置いた時の体の向き）
    var WN = SIMD4<Float>(), WS = SIMD4<Float>(), WE0 = SIMD4<Float>(), WE1 = SIMD4<Float>(), WE2 = SIMD4<Float>()   // 地面と物体の世界：地面の上向き・太陽・地面の座標の枠
    var world: Int32 = 0, wn: Int32 = 0, wh: Int32 = 0, wpad1: Int32 = 0   // wh：地面の穴の数
}
/// 星の見え方の値（シェーダーの StarU と同じ並び、112 バイト）
struct StarU {
    var P = SIMD4<Float>(), R = SIMD4<Float>(), U = SIMD4<Float>(), F = SIMD4<Float>()
    var res = SIMD2<Float>(1, 1); var tanF: Float = 0; var fovY: Float = 0
    var lens: Int32 = 0; var fog: Float = 0, lum: Float = 1, maxD: Float = 0
    var edr: Float = 1, px: Float = 1, spad0: Float = 0, spad1: Float = 0
}
struct StarGPU { var p: SIMD4<Float>; var c: SIMD4<Float> }
/// 光の仕上げの値（シェーダーの PostU と同じ並び）
struct PostU {
    var src = SIMD2<Float>(1, 1), dst = SIMD2<Float>(1, 1)
    var thr: Float = 0.9, knee: Float = 0.5, inten: Float = 0.6, expo: Float = 1
    var head: Float = 1, grain: Float = 0, vign: Float = 0, time: Float = 0
    var first: Int32 = 0, ppad0: Int32 = 0, ppad1: Int32 = 0, ppad2: Int32 = 0
}
struct MkGPU { var c: SIMD4<Float>; var col: SIMD4<Float>; var info = SIMD4<Float>(-1, 0, 0, 0) }

/// 見え方の設定（ウェブ版の S のうち、球層の型に要るもの。既定はウェブ版の既定＋「球層の海」の場面）
struct Settings {
    var fov = 70.0
    var maxD = 5.9, fog = 0.22, fade = 0.25, depth = 0.5
    var horizon = false         // 地平球：自分から 90°（π/2）より先を隠す（中から見た S³ 全部。さんぽの景色・ダイブ）。本当の S³ では裏まで見えるので、見やすさのための表示
    var maxDEff: Double { horizon ? min(maxD, Double.pi / 2) : maxD }   // 光の距離（地平球の時は π/2 まで）
    var passes = 4
    var shell = true, shellSolid = false, shellBare = false
    var solidWire = 0.6         // 立体の殻の時の網目（ワイヤー）の濃さ。ウェブ版は 0.35
    var shellN = 11, shellOp = 0.22, shellBack = 0.6, shellLum = 0.65, shellRange = 3.0
    var eq = true
    var lite = false            // 軽い線：アナ極を囲む 5 枚の殻（w ＝ 一定）に緯度・経度の線（ウェブ版の既定は ON、球層の型では OFF）
    var grand = false           // 壮大モード：網目 5° ごと・もや 1.6 倍・目印 7 割
    var poles = true            // 8 つの極の目印
    var hidePair = false        // 反対側の相棒（−の側の極）を隠す：遠回りの像が見えるように
    var orient = false          // 玉の右上に赤い点（像の向きの確かめ用）
    var selfBall = true         // 自分の玉（2π 先に自分の背中）
    var extra: [Marker] = []    // 確かめ用などで足す玉
    var hideLabels: Set<String> = []   // 確かめ用：この名前の玉を出さない
    var spd = 0.6
    var foot = true             // 足あと（0.6 進むごと）
    var marksOn = true          // 置いた目印を出す
    var roamK = 1.0             // 縦横無尽の曲がりやすさ
    var fps60 = true            // 60 fps 前後で描く（144Hz の画面では 72。OFF なら画面の速さ）
    var autoQ = true            // fps が足りない時だけ、描く細かさを自動で下げる
    var scale = 1.0             // 描く細かさ（画面の画素に対する割合）
    var webTies = false         // 確かめ用：同じ道のりの層の片方を落とす（ウェブ版と同じ）
    var haptics = true          // トラックパッドの触覚（赤道・極で「コツン」、殻を通るたびに「カチ」）
    var gamepad = true          // ゲームコントローラーで歩く
    var turns = 5.0, tilt = 0.6, prec = 15.0   // 螺旋：巻き数・傾き・歳差（度／周）
    var turnSharp = false       // ターンの道（半周 180°・極めぐり）の曲がり方：false スムーズ（双曲線）・true 直角
    var ringAxis = 2, ringStep = 10.0          // 回る輪：軸（0 x・1 y・2 z・3 w・4 全部）・1 周で回す角（度）
    var padGame = true          // ゲームのような操作（少し倒すとゆっくり・速めに回る・慣性つき）。見回しモード・加速はオン・オフによらない
    var padInvX = false, padInvY = false   // 右スティックの反転（左右・上下）。入れかえた時は、向きを変える方（左）のスティック
    var padSwap = false         // 左右のスティックを入れかえる（右で歩く・左で向き）
    var cruise = 1.0            // 記録した自走の速さ（ふつうの何倍か）。アクセル・十字で合わせた速さを覚え、止めても・ターボのあとでも、この速さから
    var routeStart = 1.0        // 決まった道・自分の道を歩き始める時の速さ（ふつうの何倍か）。歩きながら十字で変えた速さは、次の出発には持ち越さない
    var mk = 0                  // 目印の見せ方：0 玉・1 絵（絵文字）・2 色の点・3 なし（ウェブ版の P キー）・4 模型（3D、Mac 版だけ）
    var modelKind = 3           // 模型の種類（極・自分・ついてくる仲間）：0 怪獣・1 タツノオトシゴの竜・2 うんこ・3 いろいろ（ランダム）・4 いぬ・5 ねこ・6 たぬき・7 きつね・8 たこ・9 いか
    var markGrow = true         // 置いた目印も、極の惑星と同じく宇宙と一緒に大きく（宇宙の大きさで小さくせず、もやにも沈めない）。広い宇宙でも、近づくと大きくなり、反対側を回ってきた像が追い上げてくる
    var markModel = -1          // 次に置く目印の模型（シェーダーの番号 0 怪獣・1 竜・2 うんこ・3 いぬ・4 ねこ・5 たぬき・6 きつね・7 たこ・8 いか、−1 ランダム）。置いた後も目印ごとに変えられる
    var modelSize = 1.0         // 模型の大きさ（玉の何倍か）
    var modelPoles = true, modelMarks = true, modelSelf = true   // 模型にするもの：極（惑星の時は惑星の上に乗る）・置いた目印・自分の玉
    var follower = false, followD = 0.8   // ついてくる仲間：自分の後ろ followD を同じ向きで追いかけてくる模型（模型のモードの時）
    var picLine = 0.3           // 絵・色の点の時の線の濃さ（0 で消す）
    var ghostBack = false       // 遠回りの像を、絵の裏から見た形に（左右を鏡に）
    var lens = 0                // 0 ふつう・1 魚眼・2 360°
    var circ = false            // 管：経線（x・y・z と w の大円）と赤道の輪（ウェブ版の既定は OFF。重い）
    var room = false            // 120 胞体の部屋の辺
    var world = false           // 地面と物体のある世界（テスト）：S³ の中に地面（大球面）と、地面に乗った玉・塔・木を置く
    var worldHit = true         // 　地面と物体にぶつかる（地面より下へ行かない・物体を通りぬけない）
    var roomLines = true        // 部屋の辺を光る線で描く（軽い）。切ると前の管（画素ごとに光の道をたどる。いちばん重い）
    var lineCrisp = false       // 線の見え方：やわらか（標準。殻の上で決まった角度の太さで、近い線ほど太く遠近感が出る）／くっきり（網目の線と玉のふちを画面で lineW 画素）
    var lineW = 1.8             // くっきりの時の網目の線の太さ（画素）
    var glow = 0.4              // 光る線：線のまわりのにじみ（0 でウェブ版と同じ絵）
    var space = false           // 背景：false 深海（青灰色のもや。ウェブ版と同じ）／true 宇宙（暗闇・星・天の川）
    var stars = 1.0             // 宇宙の時の星の明るさ（0 で星なし）
    var band = 1.0              // 宇宙の時の天の川・星雲の明るさ
    var polePlanet = true       // 8 つの極を「惑星」に：極の色の、少し透けてつやのある大きな玉（角度 planetSize、宇宙の大きさでは小さくしない＝広い宇宙ほど本当は大きい）。絵のモードの時は絵のまま
    var planetSize = 0.12       // 極の惑星の大きさ（半径の角度。前は 0.16 で決まっていた）
    var autoAccel = 1.2         // （前の設定。使っていない）
    var autoAccelK = 0.8        // 自走の時、左スティックを前へ倒し続けた時の速くなり方（0.8 で 2 倍になるのに約 1.5 秒。大きいほど速く）
    var autoMax = 8.0           // 自走の最高の速さ（ふつうの何倍か）
    var autoMin = 0.0           // 自走の最低の速さ（ブレーキでここまで落とす。0 なら止まって、まだ倒していると巻き戻し）
    var autoRewind = true       // 自走の時、手前へ倒し続けると止まったあと軌跡を逆にたどる（巻き戻し）
    var mapWidth = 520.0        // 地図の幅（景色との境目のつまみで。覚えておく）
    var mapSplit2 = 0.5, mapSplit3a = 0.34, mapSplit3b = 0.67   // 地図を上下に並べた時の境目（2 枚・3 枚）
    var shCap = 24              // 軸色の時に、手前から重ねる殻の枚数（多いほど奥まで見えるが重い）
    var hazeK = 0.3             // 深海のもやの色の明るさ（1 でウェブ版と同じ青灰色。小さいほど殻の間が暗く、殻の境目が浮かぶ）
    var trailLight = true       // 地図の軌跡を光の線に（ほうき星の尾・流れる光の粒）。false でウェブ版と同じ虹色の線
    var free360 = true          // 上下（仰角・見回し）も 360° 回す（宙返り）。false でウェブ版と同じく ±89° で止める
    var wireFloor = 0.35        // 目印の線の濃さ：宇宙を大きくすると出てくる、殻の色の細い線（CG ソフトの補助線のよう。もやで消さない。0 で出さない＝ウェブ版と同じ）
    var shAxis = false          // 球層の色：false レインボー（w の殻）／true 軸の色（選んだ軸の極を囲む殻を、その軸の色で。ウェブ版の軸色）
    var shAxX = true, shAxY = true, shAxZ = true, shAxW = true   // 軸の色の時に、どの軸の殻を出すか
    var uniL = 0.0              // 宇宙の大きさ：S³ の半径 R ＝ 10^uniL（1〜1000 倍。ウェブ版の uniL）。場所は角度のまま、歩く速さ・目印の見かけは 1/R、距離・もやは R 倍。殻の網目の太さは変わらない
    var stageR = 1.0            // R の世界（超球の窓の「いる世界」。超球の中の半径 R の S³、0.05〜1。保存しない）：宇宙の大きさにかける。自分の大きさはそのままなので、R が小さいほど速く 1 周し、目印・極の惑星は近く大きく見える
    var stageK: Double { max(0.05, min(1, stageR)) }
    var uniBase: Double { pow(10, max(0, min(3, uniL))) }    // 宇宙の大きさの設定だけ（R の世界をかける前）
    var uniR: Double { uniBase * stageK }
    var uniSpeed = false        // 速さを宇宙に合わせる：宇宙を ×17（log₁₀ R ＝ 1.24）より大きくしても、1 周にかかる時間はその時のまま（速さを R に合わせて上げる）。景色の細かさだけ広くなる
    static let uniSpeedR = pow(10.0, 1.24)
    /// 進む角度を決める宇宙の大きさ：速さを宇宙に合わせる時は ×17 で頭打ち（それより大きい宇宙でも、進む角度は ×17 の時と同じ）
    var moveR: Double { uniSpeed ? min(uniR, Settings.uniSpeedR) : uniR }
    var shellUni = false        // 殻を宇宙に合わせる（実験）：宇宙が ×17 より大きい分だけ球層の殻を増やす（層数 × R ÷ 17。最大 61）。殻と殻の間がスカスカにならない
    /// 実際に描く殻の数：殻を宇宙に合わせる時は R に比例して増やす（地図は 21 まで）
    var shellNEff: Int { shellUni ? min(61, Int((Double(shellN) * max(1, uniR / Settings.uniSpeedR)).rounded())) : shellN }
    var nebula = true           // 宇宙の時、S³ に浮かぶ星雲（色のついたガス）
    var nebK = 1.0              // 星雲の濃さ
    var cine = true             // 映画のような光：明るさを切らずに描き（HDR）、あふれる光（ブルーム）を足し、色を締める（トーンマップ）。false でウェブ版と同じ絵
    var bloom = 0.5             // あふれる光の強さ
    var expo = 1.0              // 露出（明るさ）
    var grain = 0.4             // フィルムの粒
    var edrOn = true            // EDR の画面では、線の芯を画面の白より明るく光らせる
    // 地図（S³ → 3 次元）：x-w・y-w・z-w の回転（度）、遠近 D（k ＝ D／(D − w)）、自分を真ん中に、軸、軌跡
    var mapXW = 0.0, mapYW = 90.0, mapZW = 0.0, mapD = 2.5
    var mapFollow = false, mapAxes = true, mapTrail = true
    var quiet = false           // 静かモード（ファンを回さない）：景色は 30 fps・描く細かさ quietScale に決め打ち（自動の細かさは止める）、地図は 20 fps。画質は後回し
    var quietScale = 0.4        // 静かモードの描く細かさ（M1 Max で 30 fps・0.4 なら GPU の使用は 2 割ほど）
    /// 静かモードで実際に使う細かさ：4 方向レインボー・軸色の球層は約 1.65 倍重いので、画素を 1/1.65 に（細かさ × 0.78）して、ふつうのレインボーと同じくらいの静かさに
    var quietScaleEff: Double { quietScale * (shell && (rainbow4 || shAxis) ? 0.78 : 1) }
    var routeFlow = false       // 自分の道のつなぎ方「素通り」：全部の点を通る滑らかな曲線で、止まらず・角なしで巡回（routeSmart より先）
    var tourFlow = false        // 極めぐり「極を踏む」：8 つの極をちょうど通る滑らかな曲線で（前もって回り込んで、極をぴったり踏んで次の極へ。ループ）
    var tourShow = false        // 極めぐり「ショー」（極を踏むの仲間）：極と極の間でわざと寄り道して、くねっと S 字に曲がる（予定の道の矢印のカーブが映える）
    var routeSmart = true       // 自分の道のつなぎ方：true おまかせ（なるべくまっすぐ・2 点はループ・反対側はまっすぐ）／false 最短（往復は引き返す）
    var cursorShape = 1         // 地図の自分の矢印の形：0 三角錐・1 五角錐（底が五角形。底の 1 つの角が体の上）
    var mapCorner = 1           // すみの小さな地図の場所：0 左上・1 右上・2 右下・3 左下
    var mapMini = 0.3           // すみの小さな地図の大きさ（景色の短い辺に対する割合）
    var cursor3D = true         // 地図の自分の矢印（三角錐）：自分中心の時も、ふつうの時と同じ立体の形と大きさで（iPad で見えた形）。false で自分中心の時は平たい三角形
    var mapBright = 1.0         // 地図の殻の線の明るさ（宇宙・深海の暗さに合わせた上に、さらにかける）
    var mapExpand = 0.1         // 宇宙の大きさ 10 倍ごとに、地図をこれだけ広げる（×1000 で 1.3 倍。0 で広げない）
    var gridTilt = 0.0, gridAz = 0.0          // 球層の網目の極（ふだんは z）を、向き gridAz の方へ gridTilt° 倒す（ウェブ版と同じ）
    var gridSpin = false, gridSpinRate = 4.0  // 網目の自転（網目の極のまわりに、1 分に gridSpinRate 回）
    var gridPoleY = true                      // 球層の網目の極を y（北・南）に：4D 球アナロジー（ダイブ）の殻と同じ張り方。切るとウェブ版と同じ z（天・地）
    var lineViv = 0.6           // 景色の殻の網目の線の鮮やかさ（地図の色味に近づける。0 でウェブ版と同じ）
    var idleReuse = true        // 動いていない時は前のコマを使い回す（止まったら 1 回だけ細かく描く）
    var turboHold = false       // ターボの押し方：false 押すたびに切りかえ・true 押している間だけ（Z か十字の右を押し続ける）
    var trailKeep = 0.0         // 残す軌跡の長さ（×π。0 で全部）。古い所から消えていく
    var rainbow4 = false        // 4 方向レインボー：レインボーの球層を x・y・z・w の 4 方向に重ねる（重い。地図の上の ◎4 で切りかえ）
    var mapHyper = false        // 地図を超球の窓と同じ描き方で（光る殻・宇宙・4D の遠近）。オフで前の地図（自分中心・照らす範囲などはこちらだけ）
    var mapPan = false          // 地図の窓の中で地図を動かす（Shift・右ドラッグ）。初めはオフ（回す・近づくだけ）
    var mapRange = 0            // 殻の出し方：0 全体・1 今いる所（自分の殻ははっきり、となりはうっすら）・2 写る所（中の景色に写っている所だけ）
    // 2 枚目の地図（ウェブ版の左上の「地図 2」）：見方・範囲・4 次元の向きは 1 枚目と別。既定は自己中心
    var map2On = true
    var s2On = true             // S² の仲間の窓（ウェブ版の左の窓）
    var mapLeft = false         // 地図を景色の左に並べる（OFF なら右）
    var map2Follow = true, map2Range = 0
    var map2XW = 0.0, map2YW = 90.0, map2ZW = 0.0
    // 地図の傾きの「もう一つの組」（地図の上の ⇄ ボタンで今の傾きと入れかえる。初めは初めの傾き）
    var mapAltXW = 0.0, mapAltYW = 90.0, mapAltZW = 0.0, map2AltXW = 0.0, map2AltYW = 90.0, map2AltZW = 0.0
    // 地図の傾きの表示（W-X・W-Y・W-Z）：＋で w（アナ）が地図の軸の＋の方へ。保存する値（mapXW など）は逆向きのまま
    var mapWX: Double { get { 0 - mapXW } set { mapXW = -newValue } }
    var mapWY: Double { get { 0 - mapYW } set { mapYW = -newValue } }
    var mapWZ: Double { get { 0 - mapZW } set { mapZW = -newValue } }
    var map2WX: Double { get { 0 - map2XW } set { map2XW = -newValue } }
    var map2WY: Double { get { 0 - map2YW } set { map2YW = -newValue } }
    var map2WZ: Double { get { 0 - map2ZW } set { map2ZW = -newValue } }
}

final class Renderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    let queue: MTLCommandQueue
    private var pipes: [MTLPixelFormat: MTLRenderPipelineState] = [:]
    private let library: MTLLibrary

    var cam = Camera()
    var set = Settings()
    var keys = Set<UInt16>()
    var walking = false
    var roaming = false         // 縦横無尽（歩き続けながら、向きがゆっくり変わる）
    var shiftFast = false
    private var padMove = SIMD3<Double>(0, 0, 0), padVel = SIMD3<Double>(0, 0, 0)
    // 左スティックの加速：倒しきったまま少し待つと、だんだん速く（最大 2.5 倍）
    private(set) var padRun = 1.0
    /// 最後に歩いた向きと時刻（地図の黄色の円すいが、歩いている間はこの向きを指す。ウェブ版の W.lastDir）
    var lastDir: V4?, lastDirT = 0.0
    var railCache: (key: String, pts: [V4]) = ("", [])                  // 先に描く道（railPath。道を始めた時だけ作り直す）
    var gcRide: RingS3? = nil                                           // 大円・小円から出発した時の円。予定の道と赤い線を この円で描く。はずれたら消す（小円は この円の上を走らせる）
    var ringAz = 0.0, ringEl = 0.0                                      // 小円を走り始めた時の 方位・仰角（変わったら ハンドルを切ったので 小円をやめる）
    var railGen = 0                                                     // 先に描く道を作り直すたびに進む（同じ点の数でも、別の線だと分かるように）
    var planCache: (frame: Int, pts: [V4]) = (-1, [])   // 決まった道・自分の道の、これから先の道（plannedPath。歩いたコマごとに 1 回だけ作る）
    /// 前を見ている途中（leveling：見回しを 0 へ。levelEl なら仰角も 0 へ）・この向きへ進む途中（headGoing）
    private(set) var leveling = false, levelEl = false, headGoing = false
    /// 前を見る（ウェブ版の「↺ 前を見る」）：見回しを 0 へ、なめらかに（ほとんどは 0.3 秒）。もう前を見ている時は、仰角も 0 へ（水平に）
    func levelView() {
        headGoing = false
        levelEl = pathMode == .none && abs(cam.hy) < 0.5 && abs(cam.hp) < 0.5; leveling = true   // 決まった道の間は見回しだけ戻す
        say?(levelEl ? "水平に戻す（進む方位はそのまま）" : "前を見る（進む向きに目を戻す）")
    }
    /// コントローラーの Y：前を見る（進む向きは変えない。もう一度で水平にも）。見回しモード（R3）の間なら、この向きへ進む
    func padY() { if padLookOnly { zlUsed = true; headGoPad() } else { levelView() } }
    /// 自動走行（決まった道：螺旋・回る輪・ターン・極めぐり・自分の道）の間のコントローラーのボタン。true ならここで済んだ。
    ///   B 中止・Y 完全停止・L3 前を見る（見回しを戻す）・X ターボ・A とスティックの前後 速さ（毎コマ step で読む）。歩く・縦横無尽などのボタンは効かない。
    ///   R3（見回しモード）・十字（ダイブ・ドリル・目印）・＋・−（設定・地図）はふだんと同じ
    func padDuringAuto(_ k: String) -> Bool {
        guard pathMode != .none else { return false }
        switch k {
        case "B": stopAuto()
        case "Y": if padLookOnly { levelView() } else { stopAuto() }   // Y：自動の停止（自動走行をやめる）
        case "L3": levelView()
        case "X": turboPress(pad: true)
        case "A": break                                          // A を押している間、だんだん速く（毎コマ step で）
        case "R3", "up", "down", "left", "right", "menu", "options": return false
        default: say?("自動走行中：右スティック 見回し・L3 前を見る・A とスティックの前後 速さ・X ターボ・B 中止・Y 完全停止")
        }
        return true
    }
    /// コントローラーのボタンのうち、歩くこと（Mac 版と iPad・iPhone 版で同じ）：A アクセル（止まっていれば歩き始める・押している間は速く）、
    ///   B ブレーキ（押している間、遅く。止まると歩くのをやめる）、X ターボの切りかえ、Y 自動で走る。true ならここで済んだ（十字は超球の窓のダイブ・ドリルと目印）
    func padWalk(_ k: String) -> Bool {
        switch k {
        case "A": if !walking { startByA = true; walking = true; roaming = false; pathMode = .none }   // A：止まっていれば、ゆっくりから走り出す
        case "B": if roaming { roaming = false; say?("縦横無尽をやめた（B）") }
        case "X": turboPress(pad: true)                          // X：ターボの切りかえ
        case "Y":                                                // Y：自動で走るの開始・停止（見回しモードの間なら、この向きへ進む）
            if padLookOnly { zlUsed = true; headGoPad() }
            else if walking && autoCruise { autoCruise = false; turboPrev = nil; stopping = true; say?("自動をやめた（なめらかに止まる）") }
            else if walking { autoCruise = true; stopping = false; recordCruiseNow(); say?(String(format: "自動で走る ×%.1f（今の速さを保つ。Y でやめる）", autoSpeed)) }
            else { roaming = false; pathMode = .none; walking = true; say?(String(format: "自動で走る ×%.1f（記録した速さ。Y でやめる）", max(0.1, set.cruise))) }   // 記録した速さで自動で走り出す（歩き始めで）
        default: return false
        }
        return true
    }
    /// ターボを入れる（十字の上）：止まっていれば最高速で歩き始める
    func turboOn() {
        let mx = max(1, set.autoMax)
        if pathMode != .none { if pathSpeed < mx - 1e-6 { turboPrev = pathSpeed; pathSpeed = mx; say?(String(format: "ターボ！ 決まった道を最高速 ×%.0f で", mx)) }; return }
        if !walking { turbo(); return }
        if autoSpeed < mx - 1e-6 { if turboPrev == nil { turboPrev = autoSpeed }; autoSpeed = mx; rewinding = false; say?(String(format: "ターボ！ 最高速 ×%.0f", mx)) }
    }
    /// ターボを切る（十字の下）：ターボの前の速さ（記録した速さ）へ
    func turboOff() {
        guard let p = turboPrev else { say?("ターボは入っていない"); return }
        if pathMode != .none { pathSpeed = p } else { autoSpeed = p }
        turboPrev = nil; turboHolding = false
        say?(String(format: "ターボを切った（×%.1f）", p))
    }
    /// 完全停止（コントローラーの Y）：歩く・縦横無尽・自動走行・ターボを全部止める（記録した速さは残す）
    func fullStop() {
        let was = walking || roaming || pathMode != .none
        walking = false; roaming = false; pathMode = .none; turboPrev = nil; turboHolding = false; rewinding = false; padVel = .zero
        say?(was ? "完全停止（Y）" : "止まっている（Y）")
    }
    /// 動画の書き出しが始まった時：走るのを全部止める（裏で走り続けないように。知らせは出さない）
    private var goodCam: Camera? = nil
    func stopForExport() {
        walking = false; roaming = false; pathMode = .none; turboPrev = nil; turboHolding = false; rewinding = false; padVel = .zero
    }
    /// 自動走行をやめる（コントローラーの B）
    func stopAuto() {
        guard pathMode != .none else { return }
        pathMode = .none; walking = false; roaming = false; turboPrev = nil; turboHolding = false
        say?("自動走行を中止しました（B）")
    }
    /// この向きへ進む（ウェブ版の Enter）：見ている向きを進む向きにする。景色はそのまま、地図の黄色の円すいがなめらかに回って水色に重なる
    func headGoPad() {
        guard abs(cam.hy) > 0.01 || abs(cam.hp) > 0.01 else { return }
        leveling = false; headGoing = true; say?("この向きへ進む（Enter と同じ）")
    }
    private var padHold = 0.0
    /// 泳ぐ速さ（R が 1 秒に変わる量。走っている時は速さに合わせて最大 2 倍）
    static let swimSpeed = 0.22
    /// 自走（歩き続ける）の速さの倍率・巻き戻し中か・巻き戻しの速さ（左スティックの前後で。アクセル・ブレーキ・巻き戻し）
    var lastMode = PathMode.none, lastRoute: CustomRoute? = nil, lastFlow = false, lastChk = true   // 道の設定：最後に歩き始めた道（「歩く」「最初から」がこれを使う）
    var coastOn = false, meriK = 0.0, topK = 1.6                       // ジェットコースター・直線と曲がり角のメリハリ（0 で一定）・直線の上限
    private(set) var coastM = 1.0, coastA = 0.0, kapS = 0.0            // 速さの倍率（全体の平均が 1）・加速・道の曲がり具合
    private var shapeM = 1.0, shapeAvg = 1.0, planT = 9.0, lastF: V4?
    /// 決めた速さで歩いた時に、1 秒に進む角度（ラジアン）
    var cruiseRate: Double { 0.9 * set.spd * set.cruise / set.moveR }
    var autoSpeed = 1.0; private(set) var rewinding = false, rewindSpeed = 0.0
    private var walkingWas = false, padThrottle = 0.0
    /// A・B の踏み込み（0〜1）：スティックを倒すように、押すとだんだん入り、離すとだんだん抜ける（ボタンで一瞬カクつかないように）
    private var aIn = 0.0, bIn = 0.0
    /// 自動で走る（Y・キーの K・ターボで走り出した時）：アクセルを離しても今の速さを保つ。ブレーキでやめる
    private(set) var autoCruise = false
    private var startByA = false, stopping = false
    /// 見回しモード（右スティックで見回しだけ）。パネルの表示用
    private(set) var padLookOnly = false
    /// 見回しモード（R3 で入り切り）：入れている間、右スティックは頭だけ回す（進む向きは変えない）
    var lookToggle = false
    /// 見回しモードの間に、右スティックか Y を使ったか（使わずに切ったら「前を見る」）
    private var zlUsed = false
    var journey = Journey()
    var pathMode: PathMode = .none {   // 決まった道（螺旋・回る輪）
        didSet {
            if pathMode != .custom && !journey.routePts.isEmpty { journey.routePts = []; journey.routeNames = []; journey.routeHit = []; journey.enteredRoute = [] }
            if pathMode != .custom && !journey.lapPoles.isEmpty { journey.lapPoles = [] }
            if pathMode != .custom { journey.lapByRoute = false }
        }   // 自分の道をやめたら、道の点のチェックポイントもおしまい
    }
    var path = PathWalk()
    var turn = TurnWalk()              // ターンの道（半周 180°・極めぐり）
    var cr = CRWalk()                  // 自分の道（選んだ点を行く・往復・巡回。CustomRoute.swift）
    var expSaved: Settings? = nil      // 体験の前の見え方（元に戻す用）
    var demo: (c: V4, R: V4, U: V4, F: V4, kind: Int, name: String)? = nil   // デモ「背中が迫ってくる」の模型（置いた時の体の向きのまま。kind は模型の種類の番号）
    var gridSpinAng = 0.0              // 網目の自転の今の角（ウェブ版の GRID.spin）
    var sceneScale = 1.0              // 景色を描く細かさ（映画のような光の時。画面は画面の細かさのまま）
    private var lastSig: FrameSig? = nil, stillSince = 0.0, refined = false, refining = false
    private var blackSize: CGSize?                                   // 真っ黒を出した大きさ（4D 球アナロジーで「さんぽの窓は止める」の間）
    private(set) var idle = false      // 動いていないので描き直していない
    var pathSpeed = 1.0                // 決まった道の速さの倍率（コントローラーの十字の上下で）
    var padCamMask = 0                 // ダイブのカメラに使っているスティック（1 左・2 右。手で持った時の左右）。そのスティックは歩くのには使わない
    let game = GameInput()
    var onPad: ((String) -> Void)?           // コントローラーのボタン（A・B・X・Y・十字・メニュー）
    private var lastBand = -1
    var edrHead = 1.0           // 画面の明るさの余白（EDR）。1 なら普通の画面
    /// 線の芯の明るさの倍率：EDR の余白の範囲で、光る線の強さに合わせて（最大 3 倍）
    var edrBoost: Double { self.set.edrOn ? 1 + (min(edrHead, 3) - 1) * self.set.glow : 1 }
    var say: ((String) -> Void)?

    // 計測
    private(set) var fps: Double = 0
    private(set) var gpuMs: Double = 0
    private(set) var maxGap: Double = 0         // 0.5 秒の間で、コマとコマのいちばん長い間（ミリ秒）。引っかかりの目安
    private var gapRun = 0.0
    private var fpsN = 0, fpsT0 = CACurrentMediaTime(), gpuSum = 0.0, gpuN = 0
    private var lastT = CACurrentMediaTime()
    private(set) var drawT = CACurrentMediaTime()                          // さんぽの画面が最後に描かれた時（driveIfIdle 用）
    private let gpuLock = NSLock()
    var onStats: ((Renderer) -> Void)?
    private(set) var drawSize = CGSize(width: 1, height: 1)
    var frameCount = 0
    /// 窓が他の窓で完全に隠れている：歩く計算だけして、景色は描かない（4D 球アナロジーの景色の画面は、自分で同じ景色を描く）
    var skipEncode = false

    init?(device: MTLDevice) {
        self.device = device
        guard let q = device.makeCommandQueue() else { return nil }
        queue = q
        var opts = MTLCompileOptions()
        if ProcessInfo.processInfo.environment["S3_PRECISE"] != nil { opts.fastMathEnabled = false }   // 確かめ用：速い近似の数学関数を使わない
        var src = shaderSource
        switch ProcessInfo.processInfo.environment["S3_NEBTEST"] {      // 確かめ用：星雲のどこが重いか
        case "notex": src = src.replacingOccurrences(of: "float4 nn = nz.sample(sm, P * 0.3);", with: "float4 nn = float4(0.6, 0.5, 0.4, 0.0);")
        case "one": src = src.replacingOccurrences(of: "int n = clamp(int(ceil((t1 - t0) / u.nebStep)), 1, 28);", with: "int n = 1;")
        case "noblob": src = src.replacingOccurrences(of: "if (dens < 0.015) return o;", with: "return o;")
        case "stride2": src = src.replacingOccurrences(of: "#define SHSTRIDE 1", with: "#define SHSTRIDE 2")
        default: break
        }
        shaderSrc = src; compileOpts = opts
        opts.preprocessorMacros = ["NEB": NSNumber(value: 0), "AXIS": NSNumber(value: 0)]
        do { library = try device.makeLibrary(source: src, options: opts); libs["00"] = library } catch {
            fputs("シェーダーの組み立てに失敗：\(error)\n", stderr); return nil
        }
        precondition(MemoryLayout<Uni>.stride == 512, "Uni の並びがシェーダーと合わない")   // 地面と物体の世界の値（float4 × 5 ＋ int × 4）で 416 → 512
        super.init()
        game.onButton = { [weak self] k in DispatchQueue.main.async { self?.onPad?(k) } }
    }

    // ---- 景色のシェーダーの種類：星雲（NEB）・軸色の球層（AXIS）を使う時だけ、そのコードの入ったものを組み立てる ----
    private var shaderSrc = "", compileOpts = MTLCompileOptions(), libs: [String: MTLLibrary] = [:], pipesV: [String: MTLRenderPipelineState] = [:]
    var variant: String { (set.space && set.nebula && set.nebK > 0 ? "1" : "0") + ((set.shAxis || set.rainbow4) && set.shell ? "1" : "0") }
    /// ほかの種類（星雲・軸色）を裏で組み立てておく（切りかえた時に止まらないように）
    func prewarm() {
        for v in ["10", "01", "11"] where libs[v] == nil {
            let o = MTLCompileOptions(); o.fastMathEnabled = compileOpts.fastMathEnabled
            o.preprocessorMacros = ["NEB": NSNumber(value: v.first == "1" ? 1 : 0), "AXIS": NSNumber(value: v.last == "1" ? 1 : 0)]
            device.makeLibrary(source: shaderSrc, options: o) { [weak self] l, _ in
                guard let l else { return }
                DispatchQueue.main.async { if self?.libs[v] == nil { self?.libs[v] = l } }
            }
        }
    }
    func lib(_ v: String) -> MTLLibrary {
        if let l = libs[v] { return l }
        let o = MTLCompileOptions(); o.fastMathEnabled = compileOpts.fastMathEnabled
        o.preprocessorMacros = ["NEB": NSNumber(value: v.first == "1" ? 1 : 0), "AXIS": NSNumber(value: v.last == "1" ? 1 : 0)]
        let l = (try? device.makeLibrary(source: shaderSrc, options: o)) ?? library
        libs[v] = l; return l
    }
    func pipeline(_ fmt: MTLPixelFormat) -> MTLRenderPipelineState {
        let v = variant, key = "\(fmt.rawValue)-\(v)"
        if let p = pipesV[key] { return p }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = lib(v).makeFunction(name: "vmain")
        d.fragmentFunction = lib(v).makeFunction(name: "fmain")
        d.colorAttachments[0].pixelFormat = fmt
        let p = try! device.makeRenderPipelineState(descriptor: d)
        pipesV[key] = p; return p
    }

    // ---- シェーダーへの値 ----
    /// 目印の玉の大きさの倍率（絵 1.5・色の点 1.9）
    var markBig: Double { self.set.mk == 1 ? 1.5 : self.set.mk == 2 ? 1.9 : self.set.mk == 4 ? 2.2 * self.set.modelSize : 1.0 }
    /// いちばん内側の殻の、極からの距離（極の目印の玉より外に。ウェブ版の shellMinTheta）
    //   模型の時は玉と同じ（模型を大きくしても殻を外へ押しやらない。前は模型の大きさで殻が外へ寄って、スタートでも網目が変わって見えた）
    var shellMinTheta: Double { max(0.13 * (set.mk == 4 ? 1.0 : markBig) + 0.06, set.polePlanet && set.poles && set.mk != 1 ? set.planetSize + 0.05 : 0) }   // 惑星の時は惑星より外に
    lazy var atlas: MTLTexture? = Atlas.make(device)
    static let roomPlanes: [SIMD4<Float>] = Cell120.shared.planes.map { SIMD4<Float>($0) }
    func markers() -> [MkGPU] {
        var out: [MkGPU] = []
        let big = markBig * (set.grand ? 0.7 : 1.0) / set.uniR    // 絵・色の点の時は玉を大きめに。壮大モードは 7 割。宇宙が大きいほど、本当の大きさは同じなので角度では小さく
        // 模型のモード：極・置いた目印・自分の玉を 3D の模型に（info.z が模型の種類。足あとは玉のまま）
        var nModel = 0
        func put(_ c: V4, _ col: SIMD3<Float>, _ r: Double, _ pic: String? = nil, planet: Bool = false, model: Bool = false, me: Bool = false, own: Int = -1, grow: Bool = false) {
            guard out.count < 64 else { return }
            var kind: Float = -1
            // 模型の番号（シェーダー）：0 怪獣・1 竜・2 うんこ・3 いぬ・4 ねこ・5 たぬき・6 きつね・7 たこ・8 いか。置いた目印は目印ごとの模型（own）
            if model && set.mk == 4 { kind = Float(own >= 0 ? own : globalKind(nModel)); nModel += 1 }
            out.append(MkGPU(c: SIMD4<Float>(c), col: SIMD4<Float>(col.x, col.y, col.z, Float(r)), info: SIMD4(planet || kind >= 0 ? -1 : Float(pic.map { PIC.index($0) } ?? -1), planet ? 1 : grow ? -1 : 0, kind, me ? 1 : 0)))   // info.y：1 惑星・−1 宇宙と一緒に大きい目印
        }
        let none = set.mk == 3
        let planets = set.poles && set.polePlanet && set.mk != 1          // 極の惑星（見せ方が「なし」でも出す。絵の時は絵）
        if set.poles && (!none || planets) {
            for (k, m) in FIXED.enumerated() {
                if set.hideLabels.contains(m.label) { continue }
                if set.hidePair && m.pole && (0..<4).contains(where: { m.c[$0] < -0.5 }) { continue }
                let poleModel = set.mk == 4 && set.modelPoles
                if planets {
                    let pSize = min(1.0, set.planetSize / set.stageK)       // R の世界：惑星の本当の大きさはそのまま、世界が小さいので角度では大きく
                    put(m.c, poleCol(k), pSize, planet: true)
                    // 模型のモード：模型が惑星の上に立つ（模型の上＝z の方へ、惑星の半径＋足までの長さだけずらす。シェーダーの modelFrame と同じ向き）
                    if poleModel {
                        let rm = m.r * big, up0 = abs(m.c.z) < 0.9 ? V4(0, 0, 1, 0) : V4(0, 1, 0, 0), U = nrm(up0 - m.c * dot4(up0, m.c)), a = pSize + 0.72 * rm
                        put(m.c * cos(a) + U * sin(a), m.col, rm, model: true, own: globalKind(k))   // 極 k の模型（地図の絵と同じ種類）
                    }
                } else { put(m.c, m.col, m.r * big, PIC.poles[k], model: poleModel, own: poleModel ? globalKind(k) : -1) }
            }
        }
        // 置いた目印：宇宙と一緒に大きく（markGrow）なら、極の惑星と同じく宇宙の大きさで小さくしない
        let markR = 0.1 * (set.markGrow ? big * set.uniBase : big)   // R の世界では、目印の本当の大きさはそのまま（角度では 1/R に大きく）
        if set.marksOn && !none { for (i, p) in journey.marks.enumerated() { put(p, Journey.markColor(i), markR, PIC.mark(i), model: set.modelMarks, own: markKind(i), grow: set.markGrow) } }
        // 自分の道の点（ランダムな点など）のチェックポイント：さんぽの景色にも光る玉で出す（まだの点は金色、通った点は淡い緑）。目印と同じ所の点は、目印の方で出る
        if set.marksOn && !none { for p in journey.routePts { put(p, journey.isRouteHit(p) ? [0.55, 0.9, 0.6] : [1, 0.85, 0.4], markR * 0.75, grow: set.markGrow) } }
        if set.foot { for p in journey.foot { put(p, [0.8, 0.85, 1], 0.03 * big, PIC.foot) } }
        for m in set.extra where !set.hideLabels.contains(m.label) { put(m.c, m.col, m.r) }
        // ついてくる仲間：自分の後ろ（進む向きの逆）followD の所、同じ向き。info.w ＝ 2 ＋ 距離（シェーダーで体の向きから仲間の向きを作る）
        if set.follower && set.mk == 4 && out.count < 64 {
            let L = cam.lookFrame().L, d = set.followD, kind = Float(set.modelKind == 3 ? variety[15] : globalKind(0))
            out.append(MkGPU(c: SIMD4<Float>(cam.w.p * cos(d) - L * sin(d)), col: SIMD4<Float>(1, 1, 1, Float(0.2 * set.modelSize)), info: SIMD4(-1, 0, kind, Float(2 + d))))   // 宇宙の大きさで小さくしない
        }
        // デモの模型：置いた時の体の向きで立つ（info.w ＝ 9。向きは Uni の DR・DU・DF）
        if let d = demo, set.mk == 4, out.count < 64 {
            out.append(MkGPU(c: SIMD4<Float>(d.c), col: SIMD4<Float>(1, 1, 1, Float(0.22 * set.modelSize)), info: SIMD4(-1, 0, Float(d.kind), 9)))   // 宇宙の大きさで小さくしない
        }
        if set.selfBall { put(cam.w.p, [1, 1, 1], (set.mk == 0 ? 0.09 : set.mk == 4 ? 0.2 * set.modelSize : 0.13) / set.uniR, PIC.selfPic, model: set.modelSelf, me: true, own: set.modelSelf ? globalKind(9) : -1) }
        return out
    }
    /// 模型の名前（シェーダーの番号の順）
    static let modelNames = ["怪獣", "竜", "うんこ", "いぬ", "ねこ", "たぬき", "きつね", "たこ", "いか"]
    /// 「いろいろ」の時の模型の並び（起動するたびにランダム。となりどうしは別の種類）
    var variety: [Int] = Renderer.makeVariety()
    static func makeVariety() -> [Int] {
        var out: [Int] = []
        while out.count < 16 { let k = Int.random(in: 0..<9); if k != out.last { out.append(k) } }
        return out
    }
    /// 極・自分の模型：全体の「模型」（いろいろならランダムの並びの n 番目）
    func globalKind(_ n: Int) -> Int { set.modelKind == 3 ? variety[n % variety.count] : set.modelKind < 3 ? set.modelKind : set.modelKind - 1 }
    /// 置いた目印 i の模型（前の版で置いた目印は、全体の「模型」に従う）
    func markKind(_ i: Int) -> Int { i < journey.markKinds.count && journey.markKinds[i] >= 0 ? journey.markKinds[i] : globalKind(8 + i) }
    func uniforms(width: Int, height: Int) -> Uni {
        let F = cam.viewFrame()
        var u = Uni()
        u.P = SIMD4<Float>(cam.w.p); u.R = SIMD4<Float>(F.R); u.U = SIMD4<Float>(F.U); u.F = SIMD4<Float>(F.L)
        let l0: V4 = F.R * -0.45 + F.U * 0.75 - F.L * 0.5; u.L0 = SIMD4<Float>(nrm(l0))
        let B = cam.lookFrame(); u.BR = SIMD4<Float>(B.R); u.BU = SIMD4<Float>(B.U); u.BF = SIMD4<Float>(B.L)
        if let d = demo { u.DR = SIMD4<Float>(d.R); u.DU = SIMD4<Float>(d.U); u.DF = SIMD4<Float>(d.F) }
        let GM = gridMView()                                       // 網目の枠 → 世界。シェーダーへは逆（転置）＝世界 → 網目の枠を行ごとに
        u.G0 = SIMD4<Float>(Float(GM[0][0]), Float(GM[1][0]), Float(GM[2][0]), 0); u.G1 = SIMD4<Float>(Float(GM[0][1]), Float(GM[1][1]), Float(GM[2][1]), 0); u.G2 = SIMD4<Float>(Float(GM[0][2]), Float(GM[1][2]), Float(GM[2][2]), 0)
        u.res = SIMD2(Float(width), Float(height))
        u.tanF = Float(tan(min(150, set.fov) * d2r / 2)); u.maxD = Float(set.maxDEff); u.xpad2 = set.horizon ? Float(Double.pi / 2) : 0   // xpad2：地平球のふち（そこへ向けて薄く消す）
        // もや・透けは決まった距離でかかる（宇宙の大きさ R 倍）
        u.fog = Float(set.fog * (set.grand ? 1.6 : 1) * set.uniR); u.fade = Float(set.fade * set.uniR); u.uni = Float(set.uniR); u.depth = Float(set.depth)
        u.shellOp = Float(set.shellOp); u.shellBack = Float(set.shellBack); u.shellRange = Float(set.shellRange)
        // 殻を調べる道のりの打ち切り：もやで光が 0.4% より弱くなる所から先は見えないので調べない（重さの大半はここ。殻の見える距離が長いと球を何周もする）。
        //   目印の線（もやで消さない線）がある時は 1 周（2π）まで。見え方は殻の見える距離のまま（薄くなり方も同じ）
        let fogR = set.fog * (set.grand ? 1.6 : 1) * set.uniR, fogCut = fogR > 1e-6 ? 5.5 / fogR : 1e9
        let gK = set.wireFloor * max(0, min(1, log10(max(set.uniR, 1))))
        u.shCut = Float(min(set.shellRange, gK > 0 ? max(fogCut, 2 * Double.pi) : fogCut))
        if Renderer.noCut { u.shCut = Float(set.shellRange) }     // 計測用（打ち切りなしと比べる。S3_NOCUT=1）
        u.shCut = min(u.shCut, u.maxD)                             // 地平球の時は、その先の殻を調べない
        u.shMin = Float(shellMinTheta)                              // いちばん内側の殻（極の玉より外に。ウェブ版の shellMinTheta）
        u.shellLum = Float(set.shellLum); u.gridSt = Float(set.grand ? Double.pi / 36 : Double.pi / 12)
        u.shellN = Int32(max(2, min(61, set.shellNEff))); u.shell = set.shell ? 1 : 0
        u.shellSolid = set.shellSolid ? 1 : 0; u.shellBare = set.shellBare ? 1 : 0; u.eq = set.eq ? 1 : 0
        u.passes = Int32(set.passes) | Int32(max(8, min(60, set.shCap)) << 8); u.orient = set.orient ? 1 : 0; u.lite = set.lite ? 1 : 0; u.webTies = set.webTies ? 1 : 0
        u.glow = Float(set.glow); u.edr = Float(edrBoost)
        u.pic = Int32(set.mk == 1 ? 1 : set.mk == 2 ? 2 : 0); u.ghostBack = set.ghostBack ? 1 : 0; u.picLine = Float(set.picLine)
        u.lens = Int32(set.lens)
        let fov = set.lens == 0 ? min(150, set.fov) : set.lens == 1 ? set.fov : 180
        u.fovY = Float(fov * d2r); u.tanF = Float(tan(min(150, set.fov) * d2r / 2))
        u.space = set.space ? 1 : 0; u.hazeK = Float(set.hazeK); u.lineViv = Float(set.lineViv); u.band = Float(set.band); u.wireFloor = Float(set.wireFloor)
        u.shAx = set.shAxis ? Int32((set.shAxX ? 1 : 0) | (set.shAxY ? 2 : 0) | (set.shAxZ ? 4 : 0) | (set.shAxW ? 8 : 0)) : 0
        if set.shAxis && u.shAx == 0 { u.shAx = 8 }                  // 軸を 1 つも選んでいない時は w だけ
        if !set.shAxis && set.rainbow4 { u.shAx = 15 | 16 }          // 4 方向レインボー：x・y・z・w の 4 組の殻を、レインボーの色で
        u.neb = set.space && set.nebula && set.nebK > 0 ? 1 : 0; u.nebK = Float(set.nebK); u.nebStep = 0.08
        if set.cine { u.edr = max(u.edr, 1.2) }                    // 映画のような光：線の芯は白より少し明るく（色の締めで丸め、あふれる光にもなる）
        u.circ = set.circ ? 1 : 0; u.room = set.room && !set.roomLines ? 1 : 0; u.lineW = set.lineCrisp ? Float(set.lineW) : 0; u.solidWire = Float(set.solidWire)
        u.pixAng = Float((set.lens == 2 ? Double.pi : fov * d2r) / Double(max(1, height)))
        if set.world {                                                   // 地面と物体の世界（テスト）：はじめて出す時、今いる所の足もとに地面を置く
            if world == nil { buildWorld() }
            if let w = world { u.world = 1; u.wn = Int32(w.balls.count); u.wh = Int32(w.holes.count); u.WN = SIMD4<Float>(w.N); u.WS = SIMD4<Float>(w.S); u.WE0 = SIMD4<Float>(w.E[0]); u.WE1 = SIMD4<Float>(w.E[1]); u.WE2 = SIMD4<Float>(w.E[2]) }
        } else if world != nil { world = nil }
        return u
    }
    /// 殻の表：i 番目の殻の w の値（±cos θ）と色（ウェブ版のシェーダーの shellW・shellCol と同じ式を、1 コマに 1 回だけ）
    func shellTable() -> [SIMD4<Float>] {
        let n = max(2, min(61, set.shellNEff)), shMin = shellMinTheta
        func hsl2rgb(_ h: Double, _ s: Double, _ l: Double) -> SIMD3<Double> {
            func ch(_ o: Double) -> Double { let x = (h * 6 + o).truncatingRemainder(dividingBy: 6); return min(1, max(0, abs((x < 0 ? x + 6 : x) - 3) - 1)) }
            let rgb = SIMD3(ch(0), ch(4), ch(2))
            return l + s * (rgb - 0.5) * (1 - abs(2 * l - 1))
        }
        return (0..<(2 * n - 1)).map { i in
            let j = i < n ? i : 2 * n - 2 - i, t = Double(j) / Double(n - 1)
            let th = shMin + t * (Double.pi / 2 - shMin), wc = i < n ? cos(th) : -cos(th)
            let c = hsl2rgb(i < n ? t * 0.5 : 0.8 - t * 0.3, 0.95, 0.52)
            let lum = c.x * 0.299 + c.y * 0.587 + c.z * 0.114
            let k = min(0.55, max(0, (set.shellLum - lum) / (1 - lum)))
            let cc = c + (SIMD3(1, 1, 1) - c) * k
            return SIMD4<Float>(Float(wc), Float(cc.x), Float(cc.y), Float(cc.z))
        }
    }
    func encode(_ cb: MTLCommandBuffer, _ rpd: MTLRenderPassDescriptor, _ fmt: MTLPixelFormat, _ w: Int, _ h: Int) {
        guard set.cine else { encodeScene(cb, rpd, fmt, w, h); return }
        // 映画のような光：景色 → HDR の絵 → 明るい所を半分ずつ小さく集める → 大きくしながら足し戻す → 色を締めて画面へ
        // 景色（殻・線）は「描く細かさ」の大きさで描き、仕上げ（ぼかし・色の締め）は画面の大きさへ広げる。星は仕上げのあと画面の細かさで足す
        let sw = max(1, Int((Double(w) * sceneScale).rounded())), sh = max(1, Int((Double(h) * sceneScale).rounded()))
        let tx = postTextures(sw, sh)
        let srpd = MTLRenderPassDescriptor()
        srpd.colorAttachments[0].texture = tx.hdr; srpd.colorAttachments[0].loadAction = .dontCare; srpd.colorAttachments[0].storeAction = .store
        srpd.colorAttachments[1].texture = tx.neb; srpd.colorAttachments[1].loadAction = .clear; srpd.colorAttachments[1].clearColor = MTLClearColorMake(0, 0, 0, 0); srpd.colorAttachments[1].storeAction = .store
        encodeScene(cb, srpd, .rgba16Float, sw, sh, split: true, stars: false)
        var pu = PostU(); pu.thr = 1.0; pu.knee = 0.35
        func pass(_ dst: MTLTexture, _ pipe: MTLRenderPipelineState, _ load: MTLLoadAction, _ srcs: [MTLTexture], _ p: PostU, _ r: MTLRenderPassDescriptor? = nil) {
            let d = r ?? { let d = MTLRenderPassDescriptor(); d.colorAttachments[0].texture = dst; d.colorAttachments[0].loadAction = load; d.colorAttachments[0].storeAction = .store; return d }()
            guard let e = cb.makeRenderCommandEncoder(descriptor: d) else { return }
            var q = p
            e.setRenderPipelineState(pipe)
            for (i, t) in srcs.enumerated() { e.setFragmentTexture(t, index: i) }
            e.setFragmentBytes(&q, length: MemoryLayout<PostU>.stride, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        var src = tx.hdr
        for (k, m) in tx.mips.enumerated() {
            pu.src = SIMD2(Float(src.width), Float(src.height)); pu.dst = SIMD2(Float(m.width), Float(m.height)); pu.first = k == 0 ? 1 : 0
            pass(m, postPipe("fdown", .rgba16Float, add: false), .dontCare, [src], pu); src = m
        }
        for k in stride(from: tx.mips.count - 1, to: 0, by: -1) {
            let a = tx.mips[k], b = tx.mips[k - 1]
            pu.src = SIMD2(Float(a.width), Float(a.height)); pu.dst = SIMD2(Float(b.width), Float(b.height)); pu.first = 0
            pass(b, postPipe("fup", .rgba16Float, add: true), .load, [a], pu)
        }
        pu.dst = SIMD2(Float(w), Float(h)); pu.inten = Float(set.bloom) / Float(tx.mips.count) * 2.2; pu.expo = Float(set.expo)
        pu.head = set.edrOn ? Float(max(1, min(edrHead, 4))) : 1; pu.grain = Float(set.grain); pu.vign = 0.22
        pu.time = Float(CACurrentMediaTime().truncatingRemainder(dividingBy: 100))
        pass(tx.hdr, postPipe("fcomp", fmt, add: false), .dontCare, [tx.hdr, tx.mips.first ?? tx.hdr, tx.neb], pu, rpd)
        // 星：画面の細かさで、景色の透けて残った所（仕上げの絵のアルファ）にだけ足す
        if set.space && set.stars > 0, let sb = starBuf {
            let r2 = MTLRenderPassDescriptor()
            r2.colorAttachments[0].texture = rpd.colorAttachments[0].texture; r2.colorAttachments[0].loadAction = .load; r2.colorAttachments[0].storeAction = .store
            if let e = cb.makeRenderCommandEncoder(descriptor: r2) {
                let u = uniforms(width: w, height: h)
                var su = StarU(P: u.P, R: u.R, U: u.U, F: u.F, res: u.res, tanF: u.tanF, fovY: u.fovY, lens: u.lens, fog: Float(set.fog),
                               lum: Float(set.stars) * 1.6, maxD: u.maxD, edr: Float(max(1.5, min(edrHead, 4))), px: max(1, Float(h) / 1000))
                e.setRenderPipelineState(starPipeline(fmt))
                e.setVertexBuffer(sb, offset: 0, index: 0)
                e.setVertexBytes(&su, length: MemoryLayout<StarU>.stride, index: 1)
                e.setFragmentBytes(&su, length: MemoryLayout<StarU>.stride, index: 0)
                e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Renderer.starN * 2)
                e.endEncoding()
            }
        }
    }
    // ---- 光の仕上げの道具 ----
    private var postPipes: [String: MTLRenderPipelineState] = [:]
    private var postTexs: [(w: Int, h: Int, hdr: MTLTexture, neb: MTLTexture, mips: [MTLTexture])] = []   // 大きさごと（動いている時の粗い絵と、止まった時の細かい絵）
    func postPipe(_ f: String, _ fmt: MTLPixelFormat, add: Bool) -> MTLRenderPipelineState {
        let key = "\(f)-\(fmt.rawValue)-\(add)"
        if let p = postPipes[key] { return p }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "vmain"); d.fragmentFunction = library.makeFunction(name: f)
        let c = d.colorAttachments[0]!; c.pixelFormat = fmt
        if add { c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .one }
        let p = try! device.makeRenderPipelineState(descriptor: d)
        postPipes[key] = p; return p
    }
    /// HDR の絵（画面と同じ大きさ）、星雲の光だけの絵、ブルームの段（半分ずつ、6 段まで）
    func postTextures(_ w: Int, _ h: Int) -> (hdr: MTLTexture, neb: MTLTexture, mips: [MTLTexture]) {
        if let t = postTexs.first(where: { $0.w == w && $0.h == h }) { return (t.hdr, t.neb, t.mips) }
        func tex(_ a: Int, _ b: Int) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: max(1, a), height: max(1, b), mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
            return device.makeTexture(descriptor: d)!
        }
        let hdr = tex(w, h), neb = tex(w, h); var mips: [MTLTexture] = []; var a = w, b = h
        while mips.count < 6 && min(a, b) >= 16 { a /= 2; b /= 2; mips.append(tex(a, b)) }
        postTexs.append((w, h, hdr, neb, mips)); if postTexs.count > 2 { postTexs.removeFirst() }
        return (hdr, neb, mips)
    }
    // ---- 星雲のかたまり（中心・色・広がり）と、模様のノイズの箱 ----
    /// 8 つ。アナ極（出発点）からは 0.8〜2.6 離して置く（出発してすぐガスの中、にならないように）。いつも同じ並び
    static let nebBlobs: [SIMD4<Float>] = {
        var x: UInt64 = 0x5DEECE66D
        func rnd() -> Double { x = x &* 6364136223846793005 &+ 1442695040888963407; return Double(x >> 11) / Double(1 << 53) }
        func gauss() -> Double { sqrt(-2 * log(max(1e-12, rnd()))) * cos(2 * Double.pi * rnd()) }
        let cols: [SIMD3<Float>] = [[1.0, 0.30, 0.62], [0.22, 0.72, 0.85], [1.0, 0.52, 0.22], [0.55, 0.32, 1.0], [1.0, 0.34, 0.36], [0.30, 0.52, 1.0], [0.32, 0.92, 0.62], [1.0, 0.80, 0.42]]
        var out: [SIMD4<Float>] = []
        var k = 0
        while k < 8 {
            let p = nrm(V4(gauss(), gauss(), gauss(), gauss())); let d = acos(max(-1, min(1, p.w)))
            if d < 0.8 || d > 2.6 { continue }
            out.append(SIMD4<Float>(p)); out.append(SIMD4(cols[k], Float(0.22 + 0.3 * rnd()))); k += 1
        }
        return out
    }()
    /// 64³ のくり返すノイズ（なめらかな値のノイズを 3 段重ね）を 3 つ、色の r・g・b に（r：大きなふさ、g：2 倍細かいすじ、b：ちり）。0〜1
    lazy var noise3D: MTLTexture? = {
        let N = 64
        var x: UInt64 = 0x2545F4914F6CDD1D
        func rnd() -> Float { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return Float(x % 1_000_000) / 1_000_000 }
        func fbm(_ octs: [(Int, Float)]) -> [Float] {
            var vol = [Float](repeating: 0, count: N * N * N)
            for (per, amp) in octs {
                let lat = (0..<(per * per * per)).map { _ in rnd() }
                func L(_ i: Int, _ j: Int, _ k: Int) -> Float { lat[((k % per) * per + (j % per)) * per + (i % per)] }
                let sc = Float(per) / Float(N)
                func sm(_ t: Float) -> Float { t * t * (3 - 2 * t) }
                func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
                for k in 0..<N { for j in 0..<N { for i in 0..<N {
                    let fx = Float(i) * sc, fy = Float(j) * sc, fz = Float(k) * sc
                    let ix = Int(fx), iy = Int(fy), iz = Int(fz)
                    let tx = sm(fx - Float(ix)), ty = sm(fy - Float(iy)), tz = sm(fz - Float(iz))
                    let c00 = lerp(L(ix, iy, iz), L(ix + 1, iy, iz), tx), c10 = lerp(L(ix, iy + 1, iz), L(ix + 1, iy + 1, iz), tx)
                    let c01 = lerp(L(ix, iy, iz + 1), L(ix + 1, iy, iz + 1), tx), c11 = lerp(L(ix, iy + 1, iz + 1), L(ix + 1, iy + 1, iz + 1), tx)
                    vol[(k * N + j) * N + i] += amp * lerp(lerp(c00, c10, ty), lerp(c01, c11, ty), tz)
                } } }
            }
            return vol
        }
        let r = fbm([(8, 0.5), (16, 0.3), (32, 0.2)]), g = fbm([(16, 0.5), (32, 0.3), (64, 0.2)]), b = fbm([(16, 0.55), (32, 0.3), (64, 0.15)])
        var bytes = [UInt8](repeating: 255, count: N * N * N * 4)
        for i in 0..<(N * N * N) {
            bytes[4 * i] = UInt8(max(0, min(255, r[i] * 255))); bytes[4 * i + 1] = UInt8(max(0, min(255, g[i] * 255))); bytes[4 * i + 2] = UInt8(max(0, min(255, b[i] * 255)))
        }
        let d = MTLTextureDescriptor(); d.textureType = .type3D; d.pixelFormat = .rgba8Unorm; d.width = N; d.height = N; d.depth = N; d.usage = .shaderRead
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        bytes.withUnsafeBytes { t.replace(region: MTLRegionMake3D(0, 0, 0, N, N, N), mipmapLevel: 0, slice: 0, withBytes: $0.baseAddress!, bytesPerRow: N * 4, bytesPerImage: N * N * 4) }
        return t
    }()
    /// 景色（と星）を rpd に描く
    func encodeScene(_ cb: MTLCommandBuffer, _ rpd: MTLRenderPassDescriptor, _ fmt: MTLPixelFormat, _ w: Int, _ h: Int, split: Bool = false, stars: Bool = true) {
        var u = uniforms(width: w, height: h)
        var mk = markers(); u.nm = Int32(mk.count)
        if mk.isEmpty { mk.append(MkGPU(c: .zero, col: .zero)) }
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rpd) else { return }
        enc.setRenderPipelineState(split ? pipelineMRT() : pipeline(fmt))
        enc.setFragmentBytes(&u, length: MemoryLayout<Uni>.stride, index: 0)
        enc.setFragmentBytes(mk, length: MemoryLayout<MkGPU>.stride * mk.count, index: 1)
        let sh = shellTable()
        enc.setFragmentBytes(sh, length: MemoryLayout<SIMD4<Float>>.stride * sh.count, index: 2)
        enc.setFragmentTexture(atlas, index: 0)
        enc.setFragmentBytes(Renderer.roomPlanes, length: MemoryLayout<SIMD4<Float>>.stride * 12, index: 3)
        enc.setFragmentBytes(Renderer.nebBlobs, length: MemoryLayout<SIMD4<Float>>.stride * Renderer.nebBlobs.count, index: 4)
        enc.setFragmentTexture(noise3D, index: 1)
        var wo = world?.gpu ?? []; if wo.isEmpty { wo = [.zero, .zero] }
        enc.setFragmentBytes(wo, length: MemoryLayout<SIMD4<Float>>.stride * wo.count, index: 5)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if set.room && set.roomLines, let rb = roomSegBuf {             // 120 胞体の部屋の辺：光る線（近回りと遠回りの 2 つの像）。星と同じ写し方
            var ru = StarU(P: u.P, R: u.R, U: u.U, F: u.F, res: u.res, tanF: u.tanF, fovY: u.fovY, lens: u.lens, fog: Float(set.fog),
                           lum: 1, maxD: u.maxD, edr: 1, px: max(1, Float(h) / 1000))
            enc.setRenderPipelineState(roomPipeline(fmt, split: split))
            enc.setVertexBuffer(rb, offset: 0, index: 0)
            enc.setVertexBytes(&ru, length: MemoryLayout<StarU>.stride, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: Renderer.roomSegs.count / 3 * 2)
        }
        if stars && set.space && set.stars > 0, let sb = starBuf {    // 星：景色の透けて残った所（アルファ）にだけ足す
            var su = StarU(P: u.P, R: u.R, U: u.U, F: u.F, res: u.res, tanF: u.tanF, fovY: u.fovY, lens: u.lens, fog: Float(set.fog),   // 星は遠くの光：宇宙の大きさでもやを濃くしない
                          
                           lum: Float(set.stars), maxD: u.maxD, edr: set.cine ? 8 : Float(max(1, min(edrHead, 4))), px: max(1, Float(h) / 1000))
            enc.setRenderPipelineState(starPipeline(fmt, split: split))
            enc.setVertexBuffer(sb, offset: 0, index: 0)
            enc.setVertexBytes(&su, length: MemoryLayout<StarU>.stride, index: 1)
            enc.setFragmentBytes(&su, length: MemoryLayout<StarU>.stride, index: 0)
            enc.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Renderer.starN * 2)
        }
        enc.endEncoding()
    }
    // ---- 星（宇宙の時）----
    static let starN = 12000
    static let noCut = ProcessInfo.processInfo.environment["S3_NOCUT"] != nil
    private var starPipes: [MTLPixelFormat: MTLRenderPipelineState] = [:], starPipeMRT: MTLRenderPipelineState?, sceneMRT: MTLRenderPipelineState?
    /// 映画の光の時の景色：色（HDR の絵）と星雲の光（別の絵）を同時に書く
    func pipelineMRT() -> MTLRenderPipelineState {
        let v = variant, key = "mrt-\(v)"
        if let p = pipesV[key] { return p }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = lib(v).makeFunction(name: "vmain"); d.fragmentFunction = lib(v).makeFunction(name: "fmainMRT")
        d.colorAttachments[0].pixelFormat = .rgba16Float; d.colorAttachments[1].pixelFormat = .rgba16Float
        let p = try! device.makeRenderPipelineState(descriptor: d)
        pipesV[key] = p; return p
    }
    /// 120 胞体の部屋の辺：辺 1200 本を 6 つに区切った線分（a・b・色）。色は w の高さの虹（アナ側が赤、カタ側が紫。超球の窓の 120 胞体と同じ並び）
    static let roomSegs: [SIMD4<Float>] = {
        func hue(_ h: Double) -> SIMD3<Double> { let f: (Double) -> Double = { k in 0.5 + 0.5 * cos(2 * .pi * (h + k / 3)) }; return SIMD3<Double>(f(0), f(1), f(2)) }
        var out: [SIMD4<Float>] = []
        for (a, b) in Cell120.shared.edges {
            var prev = a
            for s in 1...6 {
                let t = Double(s) / 6
                let q: SIMD4<Double> = simd_normalize(a * (1 - t) + b * t)
                let w: Double = (prev.w + q.w) / 2, h: Double = 0.02 + 0.72 * (1 - w) / 2
                let base: SIMD3<Double> = hue(h)
                let c: SIMD3<Double> = simd_mix(base, SIMD3<Double>(repeating: 1), SIMD3<Double>(repeating: 0.1))
                out += [SIMD4<Float>(prev), SIMD4<Float>(q), SIMD4<Float>(SIMD3<Float>(c), 1)]; prev = q
            }
        }
        return out
    }()
    lazy var roomSegBuf: MTLBuffer? = { let s = Renderer.roomSegs; return device.makeBuffer(bytes: s, length: MemoryLayout<SIMD4<Float>>.stride * s.count) }()
    private var roomPipes: [String: MTLRenderPipelineState] = [:]
    func roomPipeline(_ fmt: MTLPixelFormat, split: Bool) -> MTLRenderPipelineState {
        let key = "\(fmt.rawValue)-\(split)"
        if let p = roomPipes[key] { return p }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "vroom"); d.fragmentFunction = library.makeFunction(name: "froom")
        let c = d.colorAttachments[0]!; c.pixelFormat = split ? .rgba16Float : fmt; c.isBlendingEnabled = true; c.writeMask = [.red, .green, .blue]
        c.rgbBlendOperation = .add; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .one   // 光：足し合わせる
        if split { d.colorAttachments[1].pixelFormat = .rgba16Float; d.colorAttachments[1].writeMask = [] }
        let p = try! device.makeRenderPipelineState(descriptor: d)
        roomPipes[key] = p; return p
    }
    static let starList = Renderer.makeStars(Renderer.starN)          // 星の並び（S³ の決まった点。目印を星に置く時にも使う）
    lazy var starBuf: MTLBuffer? = { let s = Renderer.starList; return device.makeBuffer(bytes: s, length: MemoryLayout<StarGPU>.stride * s.count) }()
    /// さんぽの星の shader（超球のダイブに「さんぽと同じ星」を描く時に使う）
    func starFunctions() -> (MTLFunction?, MTLFunction?) { (library.makeFunction(name: "vstar"), library.makeFunction(name: "fstar")) }
    func starPipeline(_ fmt: MTLPixelFormat, split: Bool = false) -> MTLRenderPipelineState {
        if !split, let p = starPipes[fmt] { return p }
        if split, let p = starPipeMRT { return p }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "vstar"); d.fragmentFunction = library.makeFunction(name: "fstar")
        let c = d.colorAttachments[0]!; c.pixelFormat = fmt; c.isBlendingEnabled = true
        c.rgbBlendOperation = .add; c.sourceRGBBlendFactor = .destinationAlpha; c.destinationRGBBlendFactor = .one   // 色 += 星 × 透けて残った割合
        c.alphaBlendOperation = .add; c.sourceAlphaBlendFactor = .zero; c.destinationAlphaBlendFactor = .one
        if split { d.colorAttachments[1].pixelFormat = .rgba16Float; d.colorAttachments[1].writeMask = [] }   // 星雲の光の絵には書かない
        let p = try! device.makeRenderPipelineState(descriptor: d)
        if split { starPipeMRT = p } else { starPipes[fmt] = p }
        return p
    }
    /// 星を S³ にまく（いつも同じ並び）：半分ほどは天の川（大円 y・z のまわり）、1 割は星雲（もう 1 つの大円のまわり）、残りは一様。
    ///   色は青白・白・黄・橙、明るさはほとんど暗く、ごく一部が明るい。8 つの極のすぐそばには置かない
    static func makeStars(_ n: Int) -> [StarGPU] {
        var x: UInt64 = 0x9E3779B97F4A7C15
        func rnd() -> Double { x &+= 0x9E3779B97F4A7C15; var z = x; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; z ^= z >> 31; return Double(z >> 11) / Double(1 << 53) }
        func gauss() -> Double { sqrt(-2 * log(max(1e-12, rnd()))) * cos(2 * Double.pi * rnd()) }
        let h = 0.5.squareRoot()
        var out: [StarGPU] = []
        while out.count < n {
            let k = rnd(), s = rnd() * 2 * Double.pi
            var p: V4
            if k < 0.45 { p = V4(gauss() * 0.11, cos(s), sin(s), gauss() * 0.11) }
            else if k < 0.55 { let g1 = gauss() * 0.22, g2 = gauss() * 0.22; p = V4(h * (cos(s) + g1), h * (cos(s) - g1), h * (sin(s) + g2), h * (-sin(s) + g2)) }
            else { p = V4(gauss(), gauss(), gauss(), gauss()) }
            p = nrm(p)
            if FIXED.contains(where: { dot4($0.c, p) > cos(0.2) }) { continue }
            let t = rnd()
            let col: SIMD3<Float> = t < 0.5 ? [0.78, 0.86, 1] : t < 0.78 ? [1, 1, 1] : t < 0.92 ? [1, 0.9, 0.72] : [1, 0.72, 0.52]
            out.append(StarGPU(p: SIMD4<Float>(p), c: SIMD4(col, Float(0.3 + 2.4 * pow(rnd(), 6)))))
        }
        return out
    }

    // ---- 歩く（ウェブ版の loop の一部）----
    /// さんぽの画面が描かれていない時（iPad で 4D 球アナロジーを全画面で出している時など）に、ほかの画面から歩く計算を進める。
    ///   さんぽの窓を止めている間（walkShut）も、超球の画面のコマごとにここで進める（別々の時計だと、絵の 1 コマごとの進みが不ぞろいになる）。
    ///   さんぽの画面が描いている間は何もしない（2 重に進めない）
    /// ほかの画面（1 つの窓の「さんぽ」）がこの景色を描いた：さんぽの窓が描いていない時は、ここで fps を数えて、表示と保存（onStats）を回す
    func noteOuterFrame() {
        let now = CACurrentMediaTime()
        guard now - drawT > 0.12 else { return }
        fpsN += 1
        if now - fpsT0 >= 0.5 { fps = Double(fpsN) / (now - fpsT0); fpsN = 0; fpsT0 = now; onStats?(self) }
    }
    func driveIfIdle() {
        let now = CACurrentMediaTime()
        guard !HyperLabState.pauseNow else { lastT = now; return }
        guard HyperLabState.walkShut || now - drawT > 0.12 else { return }
        let dt = min(0.1, now - lastT); lastT = now                        // 重い画面（10 fps まで）でも速さは落とさない
        step(dt); frameCount += 1
    }
    /// 速さのメリハリ：設定の速さは全体の平均。直線で上限へ近づき（近いほど加速がゆるむ＝空気の抵抗）、決まった道はカーブの手前で減速する。
    ///   高さ（コースター）も掛ける。倍率の時間平均を 45 秒ほどで 1 へ戻すので、平均の速さは設定のまま
    private func shapeSpeed(_ dt: Double) {
        guard (coastOn || meriK > 0), walking || pathMode != .none, !rewinding, dt > 0 else {
            coastM += (1 - coastM) * (1 - exp(-dt * 3)); coastA = 0; lastF = nil; shapeM = 1; shapeAvg = 1; kapS = 0; return
        }
        if meriK > 0 {
            if pathMode != .none {
                planT += dt
                if planT >= 0.1 {                                          // 先の道の曲がり具合を 1 秒に 10 回見る（走り抜ける 1 秒ぶん先まで）
                    planT = 0
                    let pts = plannedPath(), la = 0.9 * set.spd * coastM * pathSpeed / set.moveR * 1.0
                    var k = 0.0, i = 0, d = 0.0
                    while i + 8 < pts.count && d <= la {
                        let a = pts[i + 4] - pts[i], b = pts[i + 8] - pts[i + 4], l = simd_length(a) * simd_length(b)
                        if l > 1e-12 { let th = acos(max(-1, min(1, dot4(a, b) / l))), c = th / max(1e-6, simd_length(a)); k = max(k, (max(0, c * c - 1)).squareRoot()) }
                        d += simd_length(a); i += 4
                    }
                    kapS = k
                }
            } else {
                let f = cam.w.f
                if let f0 = lastF {
                    let d0 = f - f0, df = d0 - cam.w.p * dot4(d0, cam.w.p), ds = max(1e-6, 0.9 * set.spd * coastM * autoSpeed * dt / set.moveR)
                    kapS += (simd_length(df) / ds - kapS) * (1 - exp(-dt * 6))
                }
                lastF = f
            }
        }
        let t = max(0, min(1, (kapS - 0.9) / 1.9)), straight = 1 - t * t * (3 - 2 * t), to = 0.72 + (topK - 0.72) * straight
        shapeM += (to - shapeM) * (1 - exp(-dt * (to > shapeM ? 0.8 : 2.5)))    // 上限まで約 3.5 秒、減速は約 1 秒
        let h = coastOn ? (0.2 + 0.9 * (1 - cam.w.p.w)).squareRoot() : 1
        let raw = max(0.3, min(topK * 1.35, (1 + meriK * (shapeM - 1)) * h))
        shapeAvg += (raw - shapeAvg) * (1 - exp(-dt / 45))
        let m0 = coastM; coastM = raw / max(0.3, shapeAvg); coastA = (coastM - m0) / dt
    }
    var world: S3World? = nil                                     // 地面と物体の世界（テスト。RendererWorld.swift）
    /// ドリル（超球の窓）：0 掘り始め・1 中心（特異点）を抜けて反対側の点へ・3 鏡の世界で抜ける・2 着いた。掘っている間は S³ の上を歩かない（世界の大きさだけ変わる）
    var drillHold = false
    func drillEvent(_ e: Int) {
        switch e {
        case 0: drillHold = true
        case 1: cam.w.p = -cam.w.p; cam.w.r = -cam.w.r; orthoFrame(&cam.w); goodCam = cam   // 4 次元で 180° 宙返りして抜ける（右も逆にして、鏡写しにしない）
        case 3:                                                       // 鏡の世界：体の向きのまま抜ける。反対側では、世界に対して自分が鏡写し（右と左が入れかわる）
            cam.w.p = -cam.w.p; orthoFrame(&cam.w); goodCam = cam
            say?(mirrored ? "鏡の世界に出た（右と左が入れかわった。もう一度抜けると元へ）" : "元の世界にもどった（鏡写しが直った）")
        default: drillHold = false
        }
    }
    /// 超球ラン：超球の窓が動かす体の場所と前の向き（歩くのは止めてある）
    func runPose(_ p: V4, _ f: V4) { cam.w.p = p; cam.w.f = f; orthoFrame(&cam.w); goodCam = cam }
    /// D の字めぐり：まっすぐ a（角度）だけ歩いて止まり、超球の窓へ知らせる。歩いている間は記録した速さの自動で
    var tourLeft: Double? = nil, tourDist0 = 0.0
    var onTourArrived: (() -> Void)?
    func tourWalk(_ a: Double) {
        tourDist0 = journey.dist; tourLeft = a
        roaming = false; pathMode = .none; turboPrev = nil; walking = true; autoCruise = true; stopping = false
        say?("D の字めぐり：地表を半周、まっすぐ歩く")
    }
    func tourStep() {
        guard let a = tourLeft else { return }
        if !walking || pathMode != .none || roaming { tourLeft = nil; return }   // 手で止めた・ほかの道にした時はやめる
        if journey.dist - tourDist0 >= a { tourLeft = nil; walking = false; autoSpeed = 0; onTourArrived?() }
    }
    /// 鏡の世界にいる：体の枠（右・上・前・場所）の向きが、ふつうの裏返し
    var mirrored: Bool { simd_double4x4(rows: [cam.w.r, cam.w.u, cam.w.f, cam.w.p]).determinant < 0 }
    func step(_ dt: Double) {
        // 安全装置：体の向きが計算できない値になったら、最後の正常な所へ戻して止まる（地図・景色・保存がみんな止まるので）
        func ok(_ v: V4) -> Bool { (v.x + v.y + v.z + v.w).isFinite }
        if ok(cam.w.p) && ok(cam.w.f) && ok(cam.w.r) && ok(cam.w.u) { goodCam = cam }
        else {
            if let g = goodCam { cam = g } else { repairFrame(&cam.w) }
            pathMode = .none; walking = false; roaming = false; say?("道の計算が壊れたので、直前の場所で止めました")
        }
        if drillHold { return }                                          // ドリルの間は歩かない
        tourStep()                                                       // D の字めぐり：半周歩いたら止まる
        // 泳ぐ（4 つ目の向き）：ZR（R2）・Page Up で外へ、ZL（L2）・Page Down で内へ。R の世界の R をなめらかに変える（0.05〜1。走っている時は速めに）。
        //   歩きながら押すと、前へ進む動きと内・外へ動く動きが合わさって、超球の中をななめに切りこむ
        let swimIn = (set.gamepad ? game.swimAxis() : 0) + (keys.contains(116) ? 1 : 0) - (keys.contains(121) ? 1 : 0)
        if swimIn != 0 {
            let v = max(-1, min(1, swimIn)) * Renderer.swimSpeed * (walking ? 1 + 0.5 * min(2, autoSpeed) : 1)
            let r1 = max(0.05, min(1, set.stageK + v * dt))
            if abs(r1 - set.stageK) > 1e-9 { set.stageR = r1; HyperLabState.worldRFromWalk?(r1) }
        }
        // 残す軌跡：x·π より古い所は消す（点は 0.02 おき）。S² の仲間の軌跡も同じ数だけ
        if set.trailKeep > 0 {
            let maxN = max(2, Int(set.trailKeep * Double.pi / 0.02))
            if journey.trail.count > maxN { journey.trail.removeFirst(journey.trail.count - maxN) }
            if journey.trail2.count > maxN { journey.trail2.removeFirst(journey.trail2.count - maxN) }
        }
        game.swapSticks = set.padSwap
        if set.turboHold { turboRelease() }
        if set.gridSpin && set.gridSpinRate != 0 { gridSpinAng = (gridSpinAng + dt * 2 * Double.pi * set.gridSpinRate / 60).truncatingRemainder(dividingBy: 2 * Double.pi) }   // 球層の網目の自転
        shapeSpeed(dt)
        var sp = 0.9 * set.spd * coastM * dt * (shiftFast ? 3 : 1) / set.moveR   // 宇宙が大きいほど、同じ速さで進む角度は小さい（速さを宇宙に合わせる時は ×17 で頭打ち）
        var mv = SIMD3<Double>(0, 0, 0)
        if roaming { journey.roam(&cam, dt, set.roamK) }
        if pathMode != .none {                                   // 決まった道：自動で進む（キーで歩いたらやめる。コントローラーは B でやめる）
            let manual = keys.contains(where: { [13, 1, 0, 2, 12, 14].contains($0) })
            if manual { pathMode = .none; say?("決まった道をやめた（歩いた）") }
            else {
                // コントローラー：見回し・前を見る・速さだけ効く（歩く・上下・縦横無尽などは効かない。B で中止。padDuringAuto）
                //   右スティック 見回し（頭だけ。見回しモードでなくても）、A か左スティックの前後を倒し続けると、だんだん速く・遅く
                //   （1 秒で 2 倍・半分。最高は自走の最高速まで、いちばん遅くて 0.1 倍）
                if set.gamepad {
                    var g = game.read(); let pg = set.padGame
                    maskCamSticks(&g)
                    let lx = g.look.x * (set.padInvX ? -1 : 1), ly = g.look.y * (set.padInvY ? -1 : 1)
                    let cx = pg ? lx * abs(lx) : lx, cy = pg ? ly * abs(ly) : ly
                    if cx != 0 || cy != 0 { leveling = false; cam.hy += cx * (pg ? 140 : 90) * dt; cam.hp += cy * (pg ? 100 : 60) * dt }
                    let dy = max(-1, min(1, g.move.z + (game.held("A") ? 1 : 0)))   // A を押している間・スティックの前後で、だんだん速く・遅く
                    if dy != 0 { pathSpeed = max(0.1, min(set.autoMax, pathSpeed * exp(dy * 0.69 * dt))) }
                    padLookOnly = false; padVel = .zero; padMove = .zero
                }
                if leveling {                                    // 前を見る（見回しだけ戻す。進む向きは道が決める）
                    let k = max(0, 1 - dt * 10); cam.hy *= k; cam.hp *= k
                    if abs(cam.hy) < 0.05 && abs(cam.hp) < 0.05 { cam.hy = 0; cam.hp = 0; leveling = false }
                }
                cam.clampAngles(free: set.free360)
                var ds = 0.9 * set.spd * coastM * dt * (shiftFast ? 3 : 1) / set.moveR * pathSpeed
                // 速い時も道からはずれないよう、0.02 ずつに分けて進む
                while ds > 1e-12 && pathMode != .none { let h = min(ds, 0.02); if pathMode == .custom { crStep(h) } else if pathMode.isTurn { turnStep(h) } else { pathStep(h) }; ds -= h }
                return
            }
        }
        // ゲームコントローラー：スティックの倒し具合で速さも変わる
        var padMul = 1.0
        if set.gamepad {
            var g = game.read(); maskCamSticks(&g)
            if lookToggle { g.lookOnly = true }                           // 見回しモード（R3）
            let lx = g.look.x * (set.padInvX ? -1 : 1), ly = g.look.y * (set.padInvY ? -1 : 1)   // 右スティックの反転（左右・上下それぞれ）
            // 右スティック：進む向きを変える（矢印キー・Shift＋ドラッグ。地図も回る）。見回しモード（R3）の間は見回しだけ（頭だけ＝マウスのドラッグ。
            //   地図は回らず、水色の円すいが見ている向きを指す）。左スティックは進む向きへ歩く（W・S・A・D）。L3 で前を見る（進む向きは変えない）、
            //   見回しモードを使わずに切るだけでも前を見る。見回しモードの間の Y で見ている向きを進む向きに（Enter）。見回しと進む向きは別（ウェブ版と同じ仕組み）。ここまでは「ゲームのような操作」のオン・オフによらない。
            //   ゲームのような操作：少し倒した時はゆっくり（倒し具合の 2 乗）・速めに回る・動き出し・止まりに慣性
            let game = set.padGame
            let cx = game ? lx * abs(lx) : lx, cy = game ? ly * abs(ly) : ly
            let turnX = game ? 140.0 : 90.0, turnY = game ? 100.0 : 60.0
            if cx != 0 || cy != 0 { leveling = false; headGoing = false }   // スティックを動かしたら、前を見る・この向きへ進むの途中はやめる
            if g.lookOnly {
                cam.hy += cx * turnX * dt; cam.hp += cy * turnY * dt
            } else {
                cam.az += cx * turnX * dt; cam.el += cy * turnY * dt
            }
            var target = g.move
            // 左スティック（入れかえた時は右）はいつも進む：走っている時は前後がアクセルとブレーキ（手前で巻き戻し）、左右は横へ（少し弱め。向きを変えるのは右スティック）。上下（L・R）はそのまま
            padThrottle = walking ? target.z : 0
            if walking { target.z = 0; target.x *= 0.6 }
            if game {
                padVel += (target - padVel) * min(1, dt * 6)
                if simd_length(padVel) < 0.02 && target == .zero { padVel = .zero }
            } else { padVel = target }
            // 加速：前でも後ろでも横でも、倒しきって（0.93 以上）0.3 秒たつと、1〜2 秒かけて 2.5 倍へ。戻すと早めに元へ
            let mag = (target.x * target.x + target.z * target.z).squareRoot()
            padHold = mag > 0.93 ? padHold + dt : 0
            let goal = padHold > 0.3 ? 2.5 : 1.0
            padRun += (goal - padRun) * min(1, dt * (goal > padRun ? 1.6 : 5))
            if g.fast { padMul *= 3 }
            padMul *= padRun
            // 見回しモード（R3）：入れている間は右スティックで見回し。右スティックも Y も使わずに切ったら、前を見る（進む向きへ目を戻す。進む向きは変えない）
            if g.lookOnly { if !padLookOnly { zlUsed = false }; if cx != 0 || cy != 0 { zlUsed = true } }
            else if padLookOnly && !zlUsed { levelView() }
            padLookOnly = g.lookOnly
            padMove = padVel
        } else { padMove = .zero; padVel = .zero; padRun = 1 }
        // 自走の速さ：十字の上下でだんだん速く・遅く（離すとその速さのまま）、左スティックを手前へ倒すとブレーキ、止まってもまだ倒していると軌跡を巻き戻す
        let aLo = max(0, min(set.autoMin, set.autoMax)), aHi = max(aLo, set.autoMax)
        // 歩き始め：A で走り出した時は、車のようにゆっくりから（×0.25）。Y（自動）・キーの K・ターボで走り出した時は、自動（記録した速さを保つ）
        if walking && !walkingWas {
            if turboStart { turboStart = false; autoCruise = true }
            else if startByA { turboPrev = nil; autoSpeed = aLo; autoCruise = false }   // A：0 から（いきなり速さを入れない）
            else {
                turboPrev = nil; autoSpeed = max(aLo, min(aHi, set.cruise)); autoCruise = true
            }
            startByA = false; stopping = false; rewinding = false; rewindSpeed = 0; aIn = 0; bIn = 0
        }
        walkingWas = walking
        if walking && set.gamepad {
            // 車のゲームのように（速さの増え方・減り方は、速いほど大きく＋少しの一定分。なめらかに 0 まで）：
            //   アクセル（A・スティックの前）：押している間だけ加速。離すと、ゆっくり減速して止まる（エンジンブレーキ。自動の時は減速しない＝今の速さを保つ）
            //   ブレーキ（B・スティックの手前）：押し始めはやわらかく、押し続けるほど強く（B は 0.5 秒で最大）。0 まで、なめらかに減る
            //   手で走る時（A・B）の最高速は、自動（Y）の半分（autoMax ÷ 2）。アクセル・ブレーキ・離した時の減り方は、どれもゆるやかに（慣性を強めに）
            let th = padThrottle
            let topHi = autoCruise || turboPrev != nil ? aHi : max(aLo, aHi / 2)   // 手で走る時は、自動の半分まで
            // A は 0.3 秒、B は 0.5 秒でいっぱいまで入り、離すと 0.2 秒で抜ける（なめらかな S 字で。スティックを倒す・戻すのと同じ）
            let aT = game.held("A") ? 1.0 : 0.0, bT = game.held("B") ? 1.0 : 0.0
            aIn = aT > aIn ? min(aT, aIn + dt / 0.3) : max(aT, aIn - dt / 0.2)
            bIn = bT > bIn ? min(bT, bIn + dt / 0.5) : max(bT, bIn - dt / 0.2)
            let aE = aIn * aIn * (3 - 2 * aIn), bE = bIn * bIn * (3 - 2 * bIn)
            let acc = max(aE, th > 0.2 ? th : 0)
            let brk = max(bE, th < -0.2 ? -th : 0)
            if brk > 0 {
                if turboPrev != nil { turboPrev = nil; turboHolding = false }   // ターボ中のブレーキ：ターボの速さから、なめらかに（急に落とさない）
                // 自動の時は、ブレーキでも自動のまま（遅くした速さを保つ。離しても減速しない。やめるのは Y か、止まるまでブレーキ）
                autoSpeed = max(0, autoSpeed - (1.6 * autoSpeed + 0.9) * brk * dt)
                if autoCruise { recordCruise() }
            }
            if acc > 0 && brk == 0 {
                if rewinding { rewinding = false; rewindSpeed = 0 }
                if turboPrev == nil && autoSpeed < topHi {
                    // 止まっている所からの走り出しだけ、少し強く（×0.5 まで。0 から出ても遅すぎないように）
                    let launch = 0.5 * max(0, 1 - autoSpeed / 0.5)
                    autoSpeed = min(topHi, autoSpeed + (0.5 * set.autoAccelK * autoSpeed + 0.3 + launch) * acc * dt); recordCruise()
                }
            } else if brk == 0 && !autoCruise && turboPrev == nil && !stopping {
                autoSpeed = max(0, autoSpeed - (0.18 * autoSpeed + 0.05) * dt)   // アクセルを離した：ゆるやかに減速（慣性が強め。×1 から止まるまで約 8 秒）
            }
            if stopping { autoSpeed = max(0, autoSpeed - (1.4 * autoSpeed + 0.5) * dt) }   // Y で自動をやめた：なめらかに止まる
            // 止まった（速さがほぼ 0）：巻き戻し（スティックを手前へ倒し続けている時だけ）か、歩くのをやめる
            if autoSpeed < 0.015 && (brk > 0 || (!autoCruise && acc == 0)) {
                if th < -0.2 && set.autoRewind && aLo < 0.02 {
                    if !rewinding { say?("巻き戻し：通ってきた軌跡を逆にたどる") }
                    autoSpeed = 0; rewinding = true; rewindSpeed = min(6, rewindSpeed + 1.5 * -th * dt)
                } else if !rewinding { walking = false; stopping = false; autoSpeed = 0; if brk > 0 { say?("止まった（ブレーキ）") } }
            } else if rewinding && th >= -0.2 { rewinding = false; rewindSpeed = 0 }
            autoSpeed = min(aHi, autoSpeed)
            if aLo > 0.02 && brk > 0 { autoSpeed = max(aLo, autoSpeed) }      // 最低速を決めている時は、ブレーキでもそこまで
            sp *= autoSpeed
        } else { rewinding = false }
        if rewinding { rewindStep(0.9 * set.spd * dt * max(0.3, rewindSpeed) / set.moveR) }
        // W（または歩き続ける・縦横無尽）。自動で進んでいる時に左スティックを倒すと、自動の前進はスティックに入れかわる
        //   （手前に倒すと後ろへ。足し合わせると前後が打ち消し合い、残った少しの横の傾きが全速の横歩きになってしまっていた）
        let keyWalk = keys.contains(where: { [13, 1, 0, 2, 12, 14].contains($0) })
        if keys.contains(13) { mv.z += 1 } else if (walking || roaming) && !rewinding { mv.z += max(0, 1 - min(1, abs(padMove.z))) }   // 自動の前進は、スティックの前後の分だけ入れかわる（横に倒しても前進は弱めない）
        if keys.contains(1) { mv.z -= 1 }                     // S
        if keys.contains(0) { mv.x -= 1 }                     // A
        if keys.contains(2) { mv.x += 1 }                     // D
        if keys.contains(12) { mv.y += 1 }                    // Q
        if keys.contains(14) { mv.y -= 1 }                    // E
        mv += padMove
        // スティックの時の速さ：倒し具合（自動の前進と混ぜた長さ）× 加速。キーで歩いている時は倒し具合を見ない
        let padScale = padMove == .zero ? 1 : (keyWalk ? 1 : min(1, simd_length(mv))) * padMul
        let turn = 60 * dt * (shiftFast ? 2 : 1)
        if keys.contains(123) { cam.az -= turn }              // ←
        if keys.contains(124) { cam.az += turn }              // →
        if keys.contains(126) { cam.el += turn }              // ↑
        if keys.contains(125) { cam.el -= turn }              // ↓
        if leveling {
            let k = max(0, 1 - dt * 10); cam.hy *= k; cam.hp *= k; if levelEl { cam.el *= k }
            if (!levelEl || abs(cam.el) < 0.05) && abs(cam.hy) < 0.05 && abs(cam.hp) < 0.05 { if levelEl { cam.el = 0 }; cam.hy = 0; cam.hp = 0; leveling = false }
        }
        if headGoing && alignHeading(dt) { headGoing = false }
        cam.clampAngles(free: set.free360)
        if set.free360 && abs(cam.el) > 60 { rebaseBody() }               // 真上・真下へ近づいたら体の上下を整え直す（宙返りしても左右が逆にならない）
        if mv != .zero {
            // S³ と、S² の仲間を同じだけ進める（ウェブ版の walkStep：上下の成分は S² に無いので、斜めに上下する時は少しだけ進む）
            var s2 = sp * (padMove != .zero ? padScale : 1)
            let F = cam.lookFrame(), d = nrm(F.R * mv.x + F.U * mv.y + F.L * mv.z)   // 進む向きへ（見回していても。ウェブ版と同じ）
            let ca = cos(cam.az * d2r), sa = sin(cam.az * d2r), w2 = journey.w2
            let L2 = w2.f * ca + w2.r * sa, R2 = simd_normalize(w2.f * -sa + w2.r * ca), h2 = (mv.x * mv.x + mv.z * mv.z).squareRoot()
            if h2 > 1e-6 { s2 *= h2 / simd_length(mv); moveAlong2(&journey.w2, simd_normalize(R2 * mv.x + L2 * mv.z), s2) }
            moveAlong(&cam.w, d, s2)
            ringFollow(d, s2, side: abs(mv.x) > 1e-9 || abs(mv.y) > 1e-9)   // 小円の上を走っている時は、円の上へ置き直す
            lastDir = nrm(d - cam.w.p * dot4(d, cam.w.p)); lastDirT = CACurrentMediaTime()
            let wt = MapRenderer.worldTag(set.stageK); journey.worldTag = wt.isEmpty ? "" : " " + wt
            journey.walked(cam.w.p, s2, footOn: set.foot) { [weak self] m in
                if self?.set.haptics == true { Haptic.milestone() }
                self?.say?(m)
            }
            // 球層の殻を通ったら、かすかな触覚（今いる殻と殻の間の番号が変わった時）
            if set.haptics && set.shell {
                let w = Float(cam.w.p.w), band = shellTable().filter { $0.x > w }.count
                if lastBand >= 0 && band != lastBand { Haptic.tick() }
                lastBand = band
            }
        }
        worldCollide(dt)                                                 // 地面と物体の世界：ぶつかる・穴を落ちる
    }
    /// 巻き戻し：通ってきた軌跡の点を、新しい方から順に ds だけ逆にたどる（体の向きはそのまま＝後ろ向きに戻る）。S² の仲間も同じ割合で
    func rewindStep(_ ds: Double) {
        var left = ds, n = 0
        while left > 1e-9 && n < 64 {
            n += 1
            guard let tgt = journey.trail.last else { rewinding = false; rewindSpeed = 0; say?("軌跡のはじまりまで戻った"); return }
            let p = cam.w.p, c = max(-1, min(1, dot4(p, tgt))), a = acos(c)
            if a < 1e-7 { journey.trail.removeLast(); if !journey.trail2.isEmpty { journey.trail2.removeLast() }; continue }
            let st = min(left, a), d = nrm(tgt - p * c)
            moveAlong(&cam.w, d, st)
            if let t2 = journey.trail2.last {
                let p2 = journey.w2.p, c2 = max(-1, min(1, simd_dot(p2, t2))), a2 = acos(c2)
                if a2 > 1e-7 { moveAlong2(&journey.w2, simd_normalize(t2 - p2 * c2), a2 * st / a) }
            }
            journey.dist = max(0, journey.dist - st); journey.lastTrail = journey.dist
            left -= st
            if st >= a - 1e-9 { journey.trail.removeLast(); if !journey.trail2.isEmpty { journey.trail2.removeLast() } }
        }
    }
    /// 体の枠を進む向きの枠に合わせ直す。S² の仲間は方位 az で進むので、その分だけ S² の枠も回して向きを保つ
    func rebaseBody() {
        let a = cam.az * d2r, w2 = journey.w2
        journey.w2.f = w2.f * cos(a) + w2.r * sin(a); journey.w2.r = w2.f * -sin(a) + w2.r * cos(a)
        cam.rebase()
    }
    /// 進む向きを、見ている向きへ少し回す（1 秒に 200° まで）。見ている向きは動かさない（見回しの角を新しい枠で出し直す）。そろったら true
    @discardableResult func alignHeading(_ dt: Double) -> Bool {
        let v = cam.viewFrame().L
        let taz = atan2(dot4(v, cam.w.r), dot4(v, cam.w.f)) / d2r, tel = asin(max(-1, min(1, dot4(v, cam.w.u)))) / d2r
        let da = (taz - cam.az + 540).truncatingRemainder(dividingBy: 360) - 180, de = tel - cam.el
        let turn = (da * da + de * de).squareRoot()
        if turn < 0.05 { cam.face(v); return true }
        let k = min(1, 200 * dt / turn)
        cam.az += da * k; cam.el = max(-89, min(89, cam.el + de * k))
        let F = cam.lookFrame()
        cam.hp = asin(max(-1, min(1, dot4(v, F.U)))) / d2r; cam.hy = atan2(dot4(v, F.R), dot4(v, F.L)) / d2r
        return false
    }
    // ---- 中の景色の上の 8 つの極（ウェブ版の poleLabels）：色の点と「名前 距離」。遠い極ほど点が小さい ----
    struct PoleLab { var x: Double; var y: Double; var name: String; var col: SIMD3<Float>; var d: Double; var isN: Bool }
    var onPoles: (([PoleLab]) -> Void)?
    /// 極の点の色（ウェブ版の dotCss）：軸の色の球層の時はその軸の色、ふだんは地図と同じ色
    func poleCol(_ k: Int) -> SIMD3<Float> {
        if set.shAxis { let i = FIXED[k].c.indices.first { abs(FIXED[k].c[$0]) > 0.5 } ?? 3; return AXIS_RGB[i] }
        return MapRenderer.poleDotCol(k)
    }
    /// 自分の枠での向き（右・上・前）→ 画面の位置（−1〜1、ウェブ版の poleScreen）。写らなければ nil
    func screenPos(_ dr: Double, _ du: Double, _ dl: Double, aspect: Double) -> (Double, Double)? {
        if set.lens == 1 {
            let ang = acos(max(-1, min(1, dl))), r = ang / (set.fov * d2r / 2), l = max(1e-9, (dr * dr + du * du).squareRoot())
            return ang < Double.pi - 1e-3 ? (r * dr / l / aspect, r * du / l) : nil
        }
        if set.lens == 2 { return (atan2(dr, dl) / Double.pi, asin(max(-1, min(1, du))) / (Double.pi / 2)) }
        guard dl > 1e-3 else { return nil }
        let tf = tan(set.fov * d2r / 2)
        return (dr / dl / (tf * aspect), du / dl / tf)
    }
    func poleLabels(aspect: Double) -> [PoleLab] {
        guard set.poles && set.mk != 1 else { return [] }                 // 絵のモードでは、極はいつもの絵のまま（ウェブ版と同じ）
        let F = cam.viewFrame(), p = cam.w.p
        var out: [PoleLab] = []
        for (k, m) in FIXED.enumerated() {
            let c = max(-1, min(1, dot4(p, m.c))), t = acos(c)
            let dv = m.c - p * c, l = simd_length(dv)
            guard l > 1e-6, t <= set.maxDEff, let sp = screenPos(dot4(dv, F.R) / l, dot4(dv, F.U) / l, dot4(dv, F.L) / l, aspect: aspect),
                  abs(sp.0) <= 1.02, abs(sp.1) <= 1.02 else { continue }
            out.append(PoleLab(x: sp.0, y: sp.1, name: MapRenderer.poleName(m) + " " + String(format: "%.2f", t), col: poleCol(k), d: t, isN: m.label == "N"))
        }
        return out
    }
    /// 軌跡（道すじと足あと）を消す。場所はそのまま（ウェブ版の「道すじを消す」）
    func clearTrail() {
        journey.trail = []; journey.trail2 = []; journey.foot = []; journey.foot2 = []
        say?("軌跡（道すじ・足あと）を消した")
    }
    /// 好きな所から出発：点 p から 向き f へまっすぐ（＝ その大円の上を）自動で走る。跡は消す。進む向き（方位 az・仰角 el）はそのままで、
    ///   見ている向き L がちょうど f になるよう 体の枠を作る（体の上は 今の上にいちばん近い向き。左右の向きは アナ極の体と同じ回り）
    /// 小円（size ＜ 1）：出発点で 向き f に接して、曲がる向き turn（0° 左・90° 上・180° 右・270° 下）へ曲がっていく、半径 size（4D の中のまっすぐな長さ。1 が大円）の円
    func takeOff(p p0: V4, f f0: V4, size: Double = 1, turn: Double = 0) {
        let p: V4 = nrm(p0)
        var F: V4 = f0 - p * dot4(f0, p); guard simd_length(F) > 1e-9 else { return }; F = nrm(F)
        cam.w = bodyFrame(p: p, F: F); cam.hy = 0; cam.hp = 0
        var ring = RingS3(c: V4(0, 0, 0, 0), e1: p, e2: F, rho: 1)
        if size < 0.999 {
            let rho: Double = max(0.05, size), h: Double = (1 - rho * rho).squareRoot(), lf = cam.lookFrame(), th: Double = turn * d2r
            var n: V4 = lf.U * sin(th) - lf.R * cos(th)
            n = nrm(n - p * dot4(n, p) - F * dot4(n, F))
            ring = RingS3(c: (p * h + n * rho) * h, e1: p * rho - n * h, e2: F, rho: rho)
        }
        gcRide = ring; ringAz = cam.az; ringEl = cam.el
        railCache = (ring.isGreat ? "大円の上を自由に" : "小円の上を走る", (0...240).map { k in ring.point(Double(k) / 240 * 2 * .pi) }); railGen &+= 1
        planCache = (-1, [])
        journey.trail = []; journey.trail2 = []; journey.foot = []; journey.foot2 = []
        pathMode = .none; roaming = false; walking = true; stopping = false; autoCruise = true; autoSpeed = max(0.2, set.cruise)
        say?(ring.isGreat ? "大円の上から出発（自動で走る。Y でやめる）" : String(format: "小円（大きさ ×%.2f）の上から出発（自動で走る。Y でやめる・ハンドルを切ると まっすぐに）", ring.rho))
    }
    /// 小円の上を走る：まっすぐ進んだ分だけ、円の上を進めて 体を円の上へ置き直す（横・上下へ動いたり、方位・仰角を変えたら 小円をやめる）
    func ringFollow(_ d: V4, _ s: Double, side: Bool) {
        guard var g = gcRide, !g.isGreat, pathMode == .none else { return }
        if side || abs(cam.az - ringAz) > 1e-6 || abs(cam.el - ringEl) > 1e-6 { gcRide = nil; planCache = (-1, []); return }
        let sg: Double = dot4(d, g.tangent(g.t)) >= 0 ? 1 : -1
        g.t += sg * s / g.rho
        cam.w = bodyFrame(p: g.point(g.t), F: g.tangent(g.t))
        gcRide = g
    }
    /// 点 p で 見ている向き L がちょうど F になる体の枠（進む向き 方位・仰角はそのまま。体の上は今の上にいちばん近い向き。左右の向きは アナ極の体と同じ回り）
    func bodyFrame(p: V4, F: V4) -> Walker {
        var X: V4 = cam.w.u - p * dot4(cam.w.u, p) - F * dot4(cam.w.u, F)
        if simd_length(X) < 0.1 {
            for e in [V4(1, 0, 0, 0), V4(0, 1, 0, 0), V4(0, 0, 1, 0), V4(0, 0, 0, 1)] {
                let v: V4 = e - p * dot4(e, p) - F * dot4(e, F); if simd_length(v) > 0.3 { X = v; break }
            }
        }
        X = nrm(X)
        var Y = V4(0, 0, 0, 0)
        for e in [V4(1, 0, 0, 0), V4(0, 1, 0, 0), V4(0, 0, 1, 0), V4(0, 0, 0, 1)] {
            let v: V4 = e - p * dot4(e, p) - F * dot4(e, F) - X * dot4(e, X); if simd_length(v) > 0.3 { Y = nrm(v); break }
        }
        let ca = cos(cam.az * d2r), sa = sin(cam.az * d2r), ce = cos(cam.el * d2r), se = sin(cam.el * d2r)
        func frame(_ Yv: V4) -> Walker {
            let u: V4 = F * se + X * ce, H: V4 = F * ce - X * se          // L ＝ H·ce ＋ u·se ＝ F
            return Walker(p: p, r: H * sa + Yv * ca, u: u, f: H * ca - Yv * sa)   // H ＝ f·ca ＋ r·sa
        }
        func det(_ w: Walker) -> Double { simd_double4x4(columns: (w.p, w.r, w.u, w.f)).determinant }
        var w = frame(Y)
        if (det(w) > 0) != (det(Walker.north) > 0) { w = frame(-Y) }
        orthoFrame(&w)
        return w
    }
    /// アナ極に戻る（ウェブ版の resetNorth・R キー）。置いた目印は残す
    func resetNorth() {
        let marks = journey.marks, marks2 = journey.marks2, kinds = journey.markKinds
        gcRide = nil; planCache = (-1, [])
        cam = Camera(); journey = Journey(); journey.marks = marks; journey.marks2 = marks2; journey.markKinds = kinds   // 目印の模型の種類も残す
        walking = false; roaming = false; pathMode = .none
    }
    /// 球層の網目の枠 → 世界の xyz の 3×3（行ごと）。M ＝ Rz(向き)·Ry(傾き)·Rz(自転)（ウェブ版の gridM と同じ）
    func gridM() -> [[Double]] {
        let t = set.gridTilt * d2r, a = set.gridAz * d2r, sp = gridSpinAng
        func Rz(_ c: Double, _ s: Double) -> [[Double]] { [[c, -s, 0], [s, c, 0], [0, 0, 1]] }
        let Ry = [[cos(t), 0, sin(t)], [0, 1, 0], [-sin(t), 0, cos(t)]]
        func mul(_ A: [[Double]], _ B: [[Double]]) -> [[Double]] { A.map { r in (0..<3).map { j in r[0] * B[0][j] + r[1] * B[1][j] + r[2] * B[2][j] } } }
        return mul(mul(Rz(cos(a), sin(a)), Ry), Rz(cos(sp), sin(sp)))
    }
    var gridKey: String { String(format: "%g/%g/%.3f/%d", set.gridTilt, set.gridAz, gridSpinAng, set.gridPoleY ? 1 : 0) }
    /// 描く時の網目の枠 → 世界。極を y にする時は、網目の (x, y, z) を世界の (−x, z, y) へ（ダイブの殻と同じ：緯度 ＝ asin y、経度 ＝ atan2(z, −x)）
    func gridMView() -> [[Double]] {
        let M = gridM()
        guard set.gridPoleY else { return M }
        return [M[0].map { -$0 }, M[2], M[1]]
    }
    /// ターボ：いきなり最高速（自走の最高速）。決まった道の間は道の速さ、歩き続けている時は自走の速さ。もう一度で元の速さに戻る。
    ///   止まっている時は、最高速で歩き続け始める
    private var turboPrev: Double? = nil, turboStart = false, turboKey: UInt16? = nil, turboPadHeld = false, turboHolding = false
    /// ターボのキー・ボタンを押した：切りかえの時は切りかえ、押している間だけの時は押し始め（離したら step で元へ）
    func turboPress(key: UInt16? = nil, pad: Bool = false) {
        guard set.turboHold else { turbo(); return }
        if key != nil { turboKey = key }; if pad { turboPadHeld = true }
        if !turboHolding { turboHolding = true; turboPrev = nil; turbo() }
    }
    /// 押している間だけの時：キーもボタンも離したら元の速さに
    func turboRelease() {
        guard turboHolding else { return }
        let held = (turboKey.map { keys.contains($0) } ?? false) || (turboPadHeld && set.gamepad && game.turboButtonHeld())
        if !held { turboHolding = false; turboKey = nil; turboPadHeld = false; turbo() }
    }
    /// アクセル・十字で合わせた自走の速さを記録する（ターボ中・巻き戻し中は記録しない。ブレーキでの減速も記録しない＝止めても前の速さで再開できる）
    func recordCruiseNow() { if autoSpeed >= 0.1 && turboPrev == nil { set.cruise = (autoSpeed * 100).rounded() / 100 } }
    private func recordCruise() {
        guard turboPrev == nil, !rewinding, autoSpeed >= 0.1 else { return }
        if abs(set.cruise - autoSpeed) > 0.005 { set.cruise = (autoSpeed * 100).rounded() / 100 }
    }
    func turbo() {
        let mx = max(1, set.autoMax)
        if pathMode != .none {
            if let p = turboPrev, pathSpeed >= mx - 1e-6 { pathSpeed = p; turboPrev = nil; say?(String(format: "ターボをやめた（×%.1f）", p)) }
            else { turboPrev = pathSpeed; pathSpeed = mx; say?(String(format: "ターボ！ 決まった道を最高速 ×%.0f で", mx)) }
            return
        }
        if !walking { walking = true; roaming = false; turboPrev = max(0.1, set.cruise); autoSpeed = mx; turboStart = true; say?(String(format: "ターボ！ 最高速 ×%.0f で歩き始めた（やめると記録した ×%.1f に）", mx, max(0.1, set.cruise))); return }
        if let p = turboPrev, autoSpeed >= mx - 1e-6 { autoSpeed = p; turboPrev = nil; say?(String(format: "ターボをやめた（×%.1f）", p)) }
        else { turboPrev = autoSpeed; autoSpeed = mx; say?(String(format: "ターボ！ 最高速 ×%.0f", mx)) }
    }
    /// 体験：遠回りの光で見える像を、見やすい見え方にして見る。前の見え方は覚えておき、「元の見え方に戻す」で戻す
    ///   self：自分の後ろ姿（光が S³ を 1 周して、2π 先から自分の背中が見える。振り返ると自分の顔）。
    ///   flip：ここに目印を置いて 1.2 進む → 前を見ると、目印を反対側から回ってきた光で、上下・左右が逆（180° 回った像）の向こう側の面が見える
    func experience(_ kind: String) {
        if expSaved == nil { expSaved = set }
        // 見やすいように：もやを薄く、光の距離を 2π の手前まで（自分の像は 2π で空いっぱいに広がるので、その手前で止める）、球層・赤道の膜・極は隠す
        //   ついてくる仲間は宇宙の大きさはそのまま（小さくならず、もやも濃くならない）。上下反転の像は置いた目印なので宇宙 ×1 に
        set.mk = 4; if kind != "self" { set.uniL = 0 }; set.fog = min(set.fog, 0.03); set.fade = 0; set.maxD = 6.1; set.shell = false; set.eq = false; set.poles = false; set.selfBall = false
        cam.hy = 0; cam.hp = 0; cam.az = 0; cam.el = 0; pathMode = .none; walking = false; roaming = false
        if kind == "self" {
            set.follower = true
            say?("ついてくる仲間：振り返ると、後ろから追いかけてくる顔。前を見ると、光が反対側を回ってきて、仲間の後ろ姿が上下・左右逆に見える。歩くとついてくる")
        } else {
            set.marksOn = true; set.modelMarks = true
            addMark(); cam.walk([0, 0, 1], 1.2)
            say?("前に見えるのは、いま置いた目印を反対側から回ってきた光の像（距離 2π − 1.2）：上下も左右も逆で、向こう側の面。振り返ると、ふつうの向きの目印")
        }
    }
    /// デモ「背中が迫ってくる」：ここに模型（怪獣 0・竜 1・たこ 7・いか 8）を自分と同じ向きで置いて、前へ歩き続ける。
    ///   前を見ると、反対側を回ってきた光で、模型の背中が上下・左右逆に見え、離れるほど（光の道のり 2π − 距離が短くなるので）大きく迫ってくる。振り返ると顔が遠ざかる
    func backDemo(_ kind: Int, _ name: String) {
        if expSaved == nil { expSaved = set }
        // 極は出したまま（地図で場所が分かるように）。球層・赤道の膜・自分の玉・ついてくる仲間は隠す
        // 宇宙の大きさはそのまま（仲間・デモの模型は宇宙の大きさで小さくならず、もやも濃くならない）
        set.mk = 4; set.fog = min(set.fog, 0.05); set.fade = 0; set.maxD = 6.2; set.shell = false; set.eq = false; set.selfBall = false; set.follower = false; set.modelPoles = false
        // アナ極から始める（模型はアナ極に、体と同じ向き＝前は x の方・東極へ。地図で場所が分かりやすいように）
        let s = set; resetNorth(); set = s
        let L = cam.lookFrame()
        demo = (cam.w.p, L.R, L.U, L.L, kind, name)
        cam.walk([0, 0, 1], 0.35); walking = true
        say?("デモ：\(name)をここに同じ向きで置いて、前へ歩く。前に見えるのは、反対側を回ってきた光で見える\(name)の背中（上下・左右が逆）。はじめは小さくなり、π/2 を過ぎると大きく迫ってきて、π で空いっぱいに。振り返ると\(name)の顔が遠ざかる（十字の上下で速さ）")
    }
    func endExperience() {
        demo = nil
        guard let s = expSaved else { return }
        let marks = set.marksOn; set = s; set.marksOn = marks; expSaved = nil
        say?("元の見え方に戻した")
    }
    /// 画面の真ん中にいちばん近く見える明るい星（距離 0.05〜2.5）に、目印を置く。模型のモードならそこに模型が立ち、
    ///   星と同じ S³ の点なので、歩くと星といっしょに動き、反対側（距離 π）に近づくと星といっしょに大きく広がって（ゆがんで）見える
    func markAtStar() {
        let P = cam.w.p, V = cam.viewFrame().L
        var best: (V4, Double, Double)? = nil
        for s in Renderer.starList where s.c.w > 0.9 {
            let q = V4(Double(s.p.x), Double(s.p.y), Double(s.p.z), Double(s.p.w)), c = dot4(q, P), d = acos(max(-1, min(1, c)))
            guard d > 0.05 && d < 2.5 else { continue }
            let t = nrm(q - P * c), ang = acos(max(-1, min(1, dot4(t, V))))
            if best == nil || ang < best!.1 { best = (q, ang, d) }
        }
        guard let (q, ang, d) = best, ang < 0.6 else { say?("真ん中のあたりに明るい星が見つからない（宇宙の背景で、星の方を向いて）"); return }
        journey.marks.append(q); journey.marks2.append(journey.w2.p); journey.markKinds.append(nextMarkKind())
        say?(String(format: "目印 %d を、真ん中に見える星（距離 %.2f）に置いた。星といっしょに動き、反対側に近づくといっしょに広がって見える", journey.marks.count, d * set.uniR) + modelNote())
    }
    /// ここに目印を置く（ウェブ版の addMark・M キー）
    func addMark() {
        journey.marks.append(cam.w.p); journey.marks2.append(journey.w2.p); journey.markKinds.append(nextMarkKind())
        say?("目印 \(journey.marks.count) を置いた（ぐるっと回って戻ってくると、また会える）" + modelNote())
    }
    /// ダイブのカメラに使っているスティックの分を、歩くのに使わないよう消す（入れかえの設定の時は、手で持った左右と役目が入れかわる）
    func maskCamSticks(_ g: inout (move: SIMD3<Double>, look: SIMD2<Double>, fast: Bool, push: Bool, lookOnly: Bool)) {
        guard padCamMask != 0 else { return }
        let mMove = set.padSwap ? 2 : 1, mLook = set.padSwap ? 1 : 2
        if padCamMask & mMove != 0 { g.move.x = 0; g.move.z = 0 }
        if padCamMask & mLook != 0 { g.look = .zero }
    }
    /// 目印をまとめて置く（ランダムな点の道など）
    func addMarks(_ qs: [V4]) {
        for q in qs { journey.marks.append(q); journey.marks2.append(journey.w2.p); journey.markKinds.append(nextMarkKind()) }
    }
    /// 次に置く目印の模型（ランダムの時は、ひとつ前の目印と違う種類から選ぶ）
    func nextMarkKind() -> Int {
        if set.markModel >= 0 { return min(8, set.markModel) }
        var k = Int.random(in: 0..<9); while k == journey.markKinds.last && journey.markKinds.count > 0 { k = Int.random(in: 0..<9) }
        return k
    }
    private func modelNote() -> String { set.mk == 4 && set.modelMarks ? "：" + Renderer.modelNames[markKind(journey.marks.count - 1)] : "" }
    /// 目印 i を消す（あとの目印の番号・色は 1 つずつ前へ）
    ///   routes：「自分の道」に、この目印から足した点があれば、それも外す（確かめの時は false）
    func removeMark(_ i: Int, routes: Bool = true) {
        guard i < journey.marks.count else { return }
        let p = journey.marks[i]
        journey.marksHit.removeAll { simd_distance($0, p) < 1e-9 }   // 通った記録も一緒に消す
        journey.marks.remove(at: i)
        if i < journey.marks2.count { journey.marks2.remove(at: i) }
        if i < journey.markKinds.count { journey.markKinds.remove(at: i) }
        if routes { let n = RouteStore.shared.removeMarkPoints([p]); if n > 0 { stopRouteAfterRemoval(); say?("目印を消した（自分の道からも \(n) 点外した）") } }
    }
    /// 目印を全部消す：置いた目印と、「自分の道」に入っている目印の点、ついてくる仲間、デモの模型（目印のように残って見えるものを全部）
    func clearMarks() {
        let ps = journey.marks
        journey.marks = []; journey.marks2 = []; journey.markKinds = []; journey.marksHit = []; journey.lap = 1
        let n = RouteStore.shared.removeMarkPoints(ps)
        if n > 0 { stopRouteAfterRemoval() }
        let fol = set.follower, dem = demo != nil
        set.follower = false; demo = nil
        var msg = "目印を全部消した"
        if n > 0 { msg += "・自分の道から \(n) 点外した" }
        if fol { msg += "・ついてくる仲間も消した" }
        if dem { msg += "・デモの模型も消した" }
        say?(msg)
    }
    /// 自分の道を歩いている途中で、その道から点を外した時は止める（点の並びが変わったので）
    private func stopRouteAfterRemoval() { if pathMode == .custom { pathMode = .none } }
    /// 目印 i の模型を変える
    func setMarkKind(_ i: Int, _ k: Int) {
        while journey.markKinds.count < journey.marks.count { journey.markKinds.append(-1) }
        if i < journey.markKinds.count { journey.markKinds[i] = k }
    }

    // 確かめ用：S3_CAM_LOG のファイルへ、2 秒ごとに今の向きと見え方の設定を足す（景色がおかしい時に、同じ場面を画面の外で描き直すため）
    static let camLog = ProcessInfo.processInfo.environment["S3_CAM_LOG"]
    private var camLogT = 0.0
    private func writeCamLog(_ w: Int, _ h: Int) {
        guard let path = Renderer.camLog else { return }
        func f(_ v: V4) -> String { String(format: "%.4f,%.4f,%.4f,%.4f", v.x, v.y, v.z, v.w) }
        let c = cam.w, t = String(format: "%.1f", Date().timeIntervalSince1970)
        let line = "\(t) coast \(coastM) kap \(kapS) p \(f(c.p)) f \(f(c.f)) r \(f(c.r)) u \(f(c.u)) az \(cam.az) el \(cam.el) uniL \(set.uniL) fog \(set.fog) fade \(set.fade) fov \(set.fov) maxD \(set.maxD) space \(set.space) shell \(set.shell) solid \(set.shellSolid) bare \(set.shellBare) range \(set.shellRange) op \(set.shellOp) cine \(set.cine) bloom \(set.bloom) expo \(set.expo) stars \(set.stars) quiet \(set.quiet) scale \(set.scale) sceneScale \(sceneScale) idle \(idle) skip \(skipEncode) shut \(HyperLabState.walkShut) path \(pathMode) size \(w)x\(h)\n"
        guard let d = line.data(using: .utf8) else { return }
        if let h = FileHandle(forWritingAtPath: path) { _ = try? h.seekToEnd(); try? h.write(contentsOf: d); try? h.close() } else { FileManager.default.createFile(atPath: path, contents: d) }
    }

    // ---- MTKViewDelegate ----
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { drawSize = size }

    func draw(in view: MTKView) {
        let t0 = CACurrentMediaTime()
        drawBody(in: view)
        HyperLabState.swapNote("描くさんぽの窓", since: t0)
    }
    func drawBody(in view: MTKView) {
        let now = CACurrentMediaTime(); gapRun = max(gapRun, (now - lastT) * 1000); drawT = now
        if HyperLabState.pauseNow { lastT = now }                         // 一時停止：歩く計算は進めない（絵は変わった時だけ描き直す。ダイブで大きさが変わっても描ける）
        else if !HyperLabState.walkShut || now - lastT > 0.12 {                 // さんぽの窓を止めている間は driveIfIdle が進める（超球の画面も止まっていたら、ここで）
            let dt = min(HyperLabState.walkShut ? 0.2 : 0.05, now - lastT); lastT = now
            step(dt)
        }
        let w = Int(view.drawableSize.width), h = Int(view.drawableSize.height)
        if Renderer.camLog != nil, now - camLogT > 2 { camLogT = now; writeCamLog(w, h) }
        // 4D 球アナロジーで「さんぽの窓は止める」：真っ黒を 1 回だけ出して、あとは描かずにコマだけ進める（景色の画面・ダイブが描き直すように）
        if HyperLabState.walkShut {
            if blackSize != view.drawableSize, let rpd = view.currentRenderPassDescriptor, let d = view.currentDrawable, let cb = queue.makeCommandBuffer() {
                rpd.colorAttachments[0].loadAction = .clear; rpd.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
                cb.makeRenderCommandEncoder(descriptor: rpd)?.endEncoding()
                cb.present(d); cb.commit(); blackSize = view.drawableSize; onPoles?([])
            }
            frameCount += 1; fpsN += 1
            if now - fpsT0 >= 0.5 { fps = Double(fpsN) / (now - fpsT0); fpsN = 0; fpsT0 = now; onStats?(self) }
            return
        }
        if blackSize != nil { blackSize = nil; lastSig = nil; refined = false; stillSince = now }   // 戻った：すぐ描き直す
        // 動いていない時は描き直さない（前のコマのまま）。止まって 0.3 秒たったら 1 回だけ細かく（描く細かさ 1）描いてから休む
        let sig = FrameSig(set: set, cam: cam, marks: journey.marks.count, kinds: journey.markKinds, foot: journey.foot.count, w2: journey.w2.p, demo: demo?.c, grid: gridSpinAng, w: w, h: h, edr: edrHead, sceneScale: sceneScale)
        if sig != lastSig { lastSig = sig; stillSince = now; refined = false; idle = false }
        else if set.idleReuse {
            if refined { idle = true; if now - fpsT0 >= 0.5 { fpsT0 = now; fpsN = 0; onStats?(self) }; return }
            if now - stillSince < 0.3 { idle = false } else { refining = true }
        }
        if skipEncode {                                                  // 隠れている：描かずに、コマだけ進める（景色の画面が描き直すように）
            frameCount += 1; fpsN += 1
            if now - fpsT0 >= 0.5 { fps = Double(fpsN) / (now - fpsT0); fpsN = 0; fpsT0 = now; onStats?(self) }
            return
        }
        onPoles?(poleLabels(aspect: view.drawableSize.width / max(1, view.drawableSize.height)))
        guard let rpd = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let cb = queue.makeCommandBuffer() else { refining = false; return }
        let keepScale = sceneScale
        if refining { sceneScale = 1 }                                   // 止まった時の 1 枚：細かく
        encode(cb, rpd, view.colorPixelFormat, w, h)
        if refining { sceneScale = keepScale; refining = false; refined = true }
        cb.addCompletedHandler { [weak self] cb in
            guard let self else { return }
            let g = (cb.gpuEndTime - cb.gpuStartTime) * 1000
            self.gpuLock.lock(); if g > 0 { self.gpuSum += g; self.gpuN += 1 }; self.gpuLock.unlock()
        }
        cb.present(drawable)
        cb.commit()
        frameCount += 1; fpsN += 1
        if now - fpsT0 >= 0.5 {
            fps = Double(fpsN) / (now - fpsT0); fpsN = 0; fpsT0 = now; maxGap = gapRun; gapRun = 0
            gpuLock.lock(); if gpuN > 0 { gpuMs = gpuSum / Double(gpuN) }; gpuSum = 0; gpuN = 0; gpuLock.unlock()
            onStats?(self)
        }
    }

    // ---- 地図に出す模型の小さな絵：景色と同じ描き方で、東極に置いた模型を斜め前から 1 回だけ描いて覚えておく（暗い背景）----
    private var thumbs: [Int: CGImage] = [:]
    /// 東極から距離 d、(w ＋ y)／√2 の向きにずれた所で、東極の方を向いて立つ（上は z）
    static func nearEast(_ d: Double) -> Walker {
        let n = V4(0, 1, 0, 1) / 2.0.squareRoot(), p = V4(1, 0, 0, 0) * cos(d) + n * sin(d), f = nrm(V4(1, 0, 0, 0) * sin(d) - n * cos(d)), u = V4(0, 0, 1, 0)
        var r = V4(0, 1, 0, -1) / 2.0.squareRoot(); r -= p * dot4(r, p); r -= f * dot4(r, f); r = nrm(r)
        let m = simd_double4x4(rows: [r, u, f, p])
        if m.determinant < 0 { r = -r }
        return Walker(p: p, r: r, u: u, f: f)
    }
    func modelThumb(_ kind: Int, size: Int = 96) -> CGImage? {
        if let t = thumbs[kind] { return t }
        let s0 = set, c0 = cam, d0 = demo, j0 = journey, sc0 = sceneScale
        defer { set = s0; cam = c0; demo = d0; journey = j0; sceneScale = sc0 }
        var s = Settings.plain
        s.mk = 4; s.modelSize = 1; s.shell = false; s.eq = false; s.lite = false; s.circ = false; s.room = false; s.poles = false
        s.selfBall = false; s.foot = false; s.marksOn = false; s.follower = false; s.fog = 0; s.fade = 0; s.space = true; s.stars = 0; s.band = 0; s.nebula = false
        s.cine = false; s.glow = 0; s.wireFloor = 0; s.uniL = 0; s.fov = 38
        set = s; journey = Journey(); sceneScale = 1
        // 模型は東極に、極の模型と同じ向き（上は z、前はアナ極の方 w）。自分は東極から 0.5、w と y の間から見る（確かめの「斜め前から」と同じ）
        demo = (V4(1, 0, 0, 0), V4(0, -1, 0, 0), V4(0, 0, 1, 0), V4(0, 0, 0, 1), kind, "")
        cam = Camera(); cam.w = Renderer.nearEast(0.62); cam.az = 0; cam.el = 0
        let px = renderOffscreen(width: size, height: size)
        var b = [UInt8](repeating: 255, count: size * size * 4)
        for i in 0..<(size * size) { for c in 0..<3 { b[i * 4 + c] = UInt8(max(0, min(255, px[i * 4 + c] * 255))) } }
        guard let ctx = CGContext(data: &b, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let img = ctx.makeImage() else { return nil }
        thumbs[kind] = img
        return img
    }

    // ---- 画面の外に描いて画素を読む（確かめ・計測用）----
    func renderOffscreen(width: Int, height: Int) -> [Float] {
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: width, height: height, mipmapped: false)
        td.usage = [.renderTarget]; td.storageMode = .shared
        let tex = device.makeTexture(descriptor: td)!
        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = tex; rpd.colorAttachments[0].loadAction = .clear; rpd.colorAttachments[0].storeAction = .store
        let cb = queue.makeCommandBuffer()!
        encode(cb, rpd, .rgba32Float, width, height)
        cb.commit(); cb.waitUntilCompleted()
        var px = [Float](repeating: 0, count: width * height * 4)
        tex.getBytes(&px, bytesPerRow: width * 16, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return px
    }
    /// 画面の外に n コマ続けて描いて、1 コマの GPU の時間（ミリ秒）。1 コマずつ待つと GPU が休んで遅く出るので、続けて流す
    func benchmark(width: Int, height: Int, frames n: Int = 120) -> Double {
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        td.usage = [.renderTarget]; td.storageMode = .private
        let tex = device.makeTexture(descriptor: td)!
        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = tex; rpd.colorAttachments[0].loadAction = .dontCare; rpd.colorAttachments[0].storeAction = .store
        func run(_ k: Int) -> Double {
            var cbs: [MTLCommandBuffer] = []
            for _ in 0..<k {
                let cb = queue.makeCommandBuffer()!
                encode(cb, rpd, .bgra8Unorm, width, height); cb.commit(); cbs.append(cb)
                cam.walk([0, 0, 1], 0.004)                    // 少しずつ歩きながら（同じ絵ばかりにならないように）
            }
            cbs.last!.waitUntilCompleted()
            return (cbs.last!.gpuEndTime - cbs.first!.gpuStartTime) * 1000 / Double(k)
        }
        _ = run(20)                                           // 暖める
        return run(n)
    }
}

// ---- 動いていない時は前のコマを使い回す：景色を決めるものが前のコマと同じかを比べる ----
extension Settings: Equatable {}
struct FrameSig: Equatable {
    var set: Settings, cam: Camera, marks: Int, kinds: [Int], foot: Int, w2: V3, demo: V4?, grid: Double, w: Int, h: Int, edr: Double, sceneScale: Double
}

/// 超球面の上の円：c ＋ ρ(cos t·e1 ＋ sin t·e2)。大円は c ＝ 0・ρ ＝ 1（e1・e2 は直交する長さ 1 の向き、c はどちらにも垂直）
struct RingS3 {
    var c: V4, e1: V4, e2: V4, rho: Double, t = 0.0
    func point(_ t: Double) -> V4 { c + (e1 * cos(t) + e2 * sin(t)) * rho }
    func tangent(_ t: Double) -> V4 { e2 * cos(t) - e1 * sin(t) }
    var isGreat: Bool { rho > 0.999 }
    /// 点 p に いちばん近い円の上の角度と、円からのずれ
    func locate(_ p: V4) -> (t: Double, off: Double) {
        let q: V4 = p - c, x: Double = dot4(q, e1), y: Double = dot4(q, e2)
        let rest: V4 = q - e1 * x - e2 * y, r: Double = (x * x + y * y).squareRoot()
        return (atan2(y, x), simd_length(rest) + abs(r - rho))
    }
}
