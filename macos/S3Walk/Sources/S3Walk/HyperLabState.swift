// 超球の窓の共通の状態（左右の画面とパネルで共有）：設定・ダイブ・自分を追う・さんぽとのつなぎ・設定の保存
import SwiftUI
import MetalKit
import CoreVideo

/// 共通の状態（左右の画面とパネルで共有）
final class HyperLabState: ObservableObject {
    // 傾き（ラジアン）は、描く側が毎コマ読むふつうの値。パネルの表示は、手で変えた時と、自動で回している間は 1 秒に 10 回だけ更新する
    //   （毎コマ SwiftUI の画面を作り直すと、それだけで重くなってコマ数が落ちる）
    var pitch = 0.0                                                   // 前後傾き
    var roll = 0.0                                                    // 左右傾き
    var yaw = 0.0                                                     // 面内
    var zw = 0.0                                                      // Z-W 傾き
    var gpuL = 0.0, gpuR = 0.0                                        // 左右それぞれの 1 コマの GPU の時間（ミリ秒、ならした値）
    @Published var layers = 11 { didSet { if layers != oldValue { remapPick(oldValue) } } }
    // 球層を選んで見せる：番号は w の並びの順（1 ＝ アナ極のすぐまわり … 層数 n ＝ 赤道 … 2n−1 ＝ カタ極のすぐまわり）。4 方向の時は、どの軸も同じ番号
    @Published var pickOn = false
    @Published var pickSet: Set<Int> = [] { didSet { pickKey = "pk" + pickSet.sorted().map { String($0) }.joined(separator: ".") + "," } }
    var pickKey = "pk,"
    var pickCount: Int { 2 * max(2, layers) - 1 }
    /// 選ぶのが効く時（なめらか・経度だけ・円錐だけ・120 胞体には、緯度の球層がない）
    var pickWorks: Bool { coordModel == 0 || coordModel == 2 || coordModel == 4 }
    var pickNow: Bool { pickOn && pickWorks }
    /// 層の番号（i：極から数えて 0〜n−1、south：カタ側）→ 通しの番号
    static func pickNo(_ i: Int, _ south: Bool, _ n: Int) -> Int { south ? 2 * n - 1 - i : i + 1 }
    func shellShown(_ i: Int, _ south: Bool, _ n: Int) -> Bool { !pickNow || pickSet.contains(Self.pickNo(i, south, n)) }
    func pickToggle(_ m: Int) { if pickSet.contains(m) { pickSet.remove(m) } else { pickSet.insert(m) }; bump() }
    func pickAll(_ s: Set<Int>) { pickSet = s; bump() }
    /// 選んだ球層を、まとめて 1 つとなりへ（はしまで行ったら反対のはしへ）
    func pickShift(_ d: Int) { let c = pickCount; pickAll(Set(pickSet.filter { $0 >= 1 && $0 <= c }.map { ($0 - 1 + d + c) % c + 1 })) }
    /// 層数を変えたら、選んだ球層もだいたい同じ緯度の番号へ（赤道は赤道のまま）
    func remapPick(_ old: Int) {
        guard !pickSet.isEmpty else { return }
        let a = Double(2 * max(2, old) - 2), b = Double(pickCount - 1)
        pickSet = Set(pickSet.map { max(1, min(pickCount, Int((Double($0 - 1) / a * b).rounded()) + 1)) })
    }
    @Published var auto = false { didSet { if auto { claim(.auto) } } }   // 4D 回転：超球そのものをゆっくり回す（回転ボタン）
    // 連続回転：W-X・W-Y・W-Z・X-Y の面を、面ごとに回し続ける（入れた面だけ進める。ほかの面は手で動かせる）。並びは左下の向きの札と同じ
    @Published var contOn: [Bool] = HyperLabState.contNone { didSet { if contOn != oldValue && contOn.prefix(4).contains(true) { claim(.cont) } } }   // 6 つ：W-X・W-Y・W-Z・X-Y・Y-Z・X-Z（札と同じ並び）。Y-Z・X-Z は 3D のカメラを縦・横に回す（Y-Z は頭の上をこえて 1 周する）
    static let contNone = [Bool](repeating: false, count: 6)
    /// 回転ボタン（アイコン）で止めた時の組み合わせ（次に押した時に 同じ物で回す。保存はしない）
    var rotMemo: (auto: Bool, spin: Bool, rot2: Bool, cont: [Bool], follow: Int)? = nil
    // 連続回転の速さ（度／秒）。札の角度が増える向きが ＋。3 つを少しずつ ちがう数にして、なかなか同じ姿に戻らないようにしてある
    var contVX = 20.0, contVY = 13.0, contVZ = 8.0, contVXY = 10.0, contVXZ = 17.0, contVYZ = 11.0
    @Published var spin3D = false                                     // 3D 回転：今の 4D の姿（角度）はそのままで、右の 3D のカメラをゆっくり回し続ける（ろくろのように。w はからまない）
    // 2 重回転：直交する 2 つの面（X-Y と Z-W）を同時に回す。回す順は Z-W → 面内 X-Y → 前後 → 左右なので、面内と Z-W を進めると超球そのものが回り、
    //   前後・左右の傾きは見る向きのまま残る。2 つの円はそれぞれ自分の上をすべるだけで、円の形は動かない。速さが同じならクリフォード回転（全部の点が同じ速さで大円を回る）
    @Published var rot2On = false { didSet { if rot2On { claim(.rot2); if !oldValue { swingStart() } } } }
    // ゆらす（単振動）：一方向に回し続ける代わりに、面内と Z-W の角度を sin で行ったり来たりさせる（始めた時の角度が真ん中）。
    //   位相は「速さ」で進むので、1 往復は 360 ÷ 速さ 秒（30°/秒なら 12 秒）。比のボタンはそのまま 2 つの振動の速さの比になる
    @Published var rot2Swing = false { didSet { if rot2Swing != oldValue { swingStart() } } }
    @Published var rot2Amp = 60.0                                     // ゆれ幅（度）
    @Published var rot2XY = 30.0                                      // X-Y の面の速さ（度／秒）
    @Published var rot2ZW = 30.0                                      // Z-W の面の速さ（度／秒）
    // 2 重回転の面の組み合わせ：4 本の軸を 2 つの面に分ける分け方は 3 通り（0：X-Y と W-Z・1：X-Z と W-Y・2：Y-Z と W-X）。
    //   0 は面内と Z-W の角度を進める。1・2 は その角度が無いので、物体の座標での回転を extraR に積む（objSpin）
    @Published var rot2Pair = 0 { didSet { if rot2Pair != oldValue { swingStart() } } }
    @Published var rot2Rings = true                                   // 2 つの円を出す
    @Published var coordModel = 0                                    // 超球の座標の面：0 緯度（w 一定の殻）・1 経度（アナ・カタを通る大きな球面）・2 両方・3 円錐（xyz での極角が一定の面）・4 全部（β。ウェブ版と同じ）・5 正 120 胞体（正十二面体 120 個で S³ を埋める）
    var lonOn: Bool { coordModel != 0 && coordModel != 6 }
    /// なめらか（境目なし）の右の殻の数：3 倍に増やして 1 枚ずつ薄く（殻の段々が見えないように）。重くなりすぎないよう 36 枚まで（もとが多ければ そのまま）
    var layersNow: Int { coordModel == 6 ? max(layers, min(36, layers * 3)) : max(2, layers) }           // 6 なめらか（境目なし）：形は緯度の殻のまま、色を 4 軸の色まぜの式でぬって、網目の線を出さない
    /// 今の切り口の見た目：なめらか（境目なし）は帯がないので、ぬった球（0）か、宇宙では光るガスの膜（1）だけ
    var sliceGapNow: Int { coordModel == 6 ? (spaceNow ? 1 : 0) : Self.gapFor(sliceGap, spaceNow) }
    /// 断面の形の、通常と宇宙の作り分け：ステンド（4）と宇宙ステンド（5）は 同じ形の 2 つの姿。宇宙モードで自動に入れかわる
    static func gapFor(_ g: Int, _ space: Bool) -> Int { g == 4 || g == 5 ? (space ? 5 : 4) : g == 10 || g == 12 ? 9 : g == 11 ? 7 : g }
    /// 細長いビーズ（10）：形と光り方はビーズ（9）と同じで、粒を 輪の向きに少し細長く（点線のように）。
    ///   2D ビーズ（12）：粒を 切り口の面にそって寝かせた 厚みのない平たい まるい粒に（横から見ると うすい線）
    var beadLongNow: Bool { sliceGap == 10 && coordModel != 6 }
    var beadFlatNow: Bool { sliceGap == 12 && coordModel != 6 }
    static func isBead(_ g: Int) -> Bool { g == 9 || g == 10 || g == 12 }   // 帯だけ（2）と線（3）は どちらのモードでも別々に選べる（線は ふだん：光らない細い色の線）
    @Published var c120Ring = true                                   // 正 120 胞体を 10 部屋の輪ごとの色で塗る（切ると高さ w の虹色）
    @Published var roomTint = 1.0                                     // 正 120 胞体のダイブ中の部屋の色の濃さ（自分のまわりの壁）                               // 緯度だけの時は、今までの殻の作り方
    @Published var mode = 0                                          // 0 ハイブリッド・1 ワイヤー・2 半透明
    @Published var camW = 3.8                                         // 4D の遠近（視点は +w 側の camW の所）
    @Published var hemi = 0                                           // 0 全球・1 北・2 南
    /// 投影（回転）：⇧ で Z-W を回している間は「z を見る目」（左の球を y＝0 で切る。x・z・w が見える）。⇧ を離すと 0.6 秒で元の目（z＝0 で切る。x・y・w）へ
    ///   軸の矢印をクリックして、x か y を z に化けさせても同じ目になる（zwMorph。もう一度クリックで元へ）
    var zwEyeOn = false { didSet { eyeRetarget(oldValue || zwMorph != 0) } }
    @Published var zwMorph = 0 {                                     // クリックで z に化けた軸：0 なし・1 y・2 x
        didSet {
            if zwMorph != 0 && oldValue != 0 && zwMorph != oldValue { zwAxis = zwMorph; zwEyeFrom = 0; zwEyeT0 = HLClock.now(); return }   // 別の軸へ：元の目から化け直す
            if zwMorph != 0 { zwAxis = zwMorph; zwPhi = .pi / 2 }        // 札で選んだ時は、その軸の所に z を出す（右に合わせた向きは使わない）
            eyeRetarget(zwEyeOn || oldValue != 0)
        }
    }
    var roundSaved: (Double, Double)?                                  // 正円の向きを入れる前の左のカメラ（切ったら、そこへなめらかに戻す）
    func roundBegin() { roundSaved = (lViewYaw, lViewPitch); roundFollow = true }
    func roundEnd() { let s = roundSaved ?? (0, 0); roundSaved = nil; alignViews(right: (viewYaw, viewPitch), left: s) }   // おぼえていない時（開き直した時など）は正面へ
    var roundFollow = true                                             // 正円の向きを追いかけるか：⇧＋ドラッグ（形が変わる回転）で追いかけ、ふつうのドラッグ・⌥ ドラッグでやめる（かたまりの回転が見えるように）
    @Published var hintFixed = true                                  // 投影（新）・輪郭：ずらす向きを止める（X-Y・Y-W・X-W で回しても、ずらす向きは画面の中で動かない。捨てた z は 3 つの回転で変わらないので、こちらが 4D の本当の動き）
    /// 投影（新）・輪郭：潰した時の遠近（玉ねぎ）。左の影を、捨てた軸（ふだん z）の向きから 4D の目と同じ遠近で見る（その向きの深さで殻ごと camW／(camW − 深さ) 倍）。
    ///   潰していない時は殻の中心が捨てた向きに出ないので変わらない。潰すと、重なっていたアナ側とカタ側の殻が大きさで分かれる。
    ///   アナロジーを捨てるモードでは、捨てた z がちょうど右の 4D の目の向き（w′ ＝ −z）なので、向きを反対にして右とまったく同じ写し方に
    @Published var lPersp = false
    func lPerspK() -> Double { lPersp && p3 ? 1 : 0 }
    @Published var outlineRound = true                               // 輪郭：外側の輪をいつも正円に（画面に平行な短い向きだけをのばす。中の輪も正円になり、中心の位置がその分ずれる）
    @Published var roundView = false                                  // 輪郭：左のカメラを、輪が正円に見える向き（パンケーキの厚みの向き）へ自動で向ける
    @Published var zwFace = false                                     // 両方（新）の右の見方で、球殻をうすいガラスの面でも描く（右の超球とそっくりに。左の見方へ戻ると面が消えて輪郭だけ）
    @Published var zwSub = 0                                         // 両方（新）（lzw 6）：影の描き方 0 細い輪（影の赤道）・1 ガラスのパンケーキ（つぶれた球）・2 両方
    /// 投影（新）：捨てる軸（つぶれを移す軸。0 x・1 y・2 z）。札のクリックで切りかえ、0.35 秒でくるっと回す
    @Published var hide3 = 2
    /// 投影（新）の仲間（3 投影（新）・8 輪郭）：捨てる軸・つぶれの移植・⇧ の z の矢印などを共有する
    var p3: Bool { lzw == 3 || lzw == 8 }
    /// 4D 変身：一度 ⇧ で変身したら、見る角度は右の超球と同じ角度のまま（離しても戻さない）。0.35 秒でそちらへ
    var d5CamOn = false { didSet { if d5CamOn != oldValue { d5CamFrom = d5CamK(); d5CamT0 = HLClock.now() } } }
    var d5CamFrom = 0.0, d5CamT0 = -9.0
    func d5CamK() -> Double { let u = min(1, max(0, (HLClock.now() - d5CamT0) / 0.35)), e = u * u * (3 - 2 * u); return d5CamFrom + ((d5CamOn ? 1 : 0) - d5CamFrom) * e }
    var h3From = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1), h3T0 = -9.0
    var hoverAxis = -1                                               // 左の球で指している札の軸（−1 なし）
    var rightHover = -1                                              // 右の超球で指している札の軸（0 x・1 y・2 z・3 w、−1 なし）。左の対応する札も光らせる
    // 右の札で w と入れかえる：押した軸 k へ W-k を ＋90°（アナが +k の所へ）。もう一度押すと戻す。ほかの札を押すと、前を戻してから入れかえる
    //   x・y は全体の W-X・W-Y（左の球も一緒に倒れる）。z は右だけ（アナロジーを捨てる見せ方。左の縦の札が z(w) → z）
    var swapLast = -1                                                 // 最後に押した x・y・z の札（w の札で、その組み合わせの回転を続ける）
    var swapAxis = -1, swapKeep = 0.0                                // 入れかえ中の軸（x・y の時は押す前の角度、度）
    struct SwapTween { var axis: Int; var from: Double; var to: Double; var t0: Double }
    var swapTw: [SwapTween] = []
    /// z の入れかえができる見せ方か（右だけ W-Z を回す見せ方。ほかの見せ方では z の札は押せない）
    var zSwapOK: Bool { [0, 1, 2, 4].contains(lzw) || (p3 && hide3 == 2) }
    /// 札を押すたびに ＋90°（back＝⇧ クリックで −90°）。ほかの札を押すと、前の入れかえを戻してから
    func pressRightAxis(_ k: Int, back: Bool = false) {
        guard (0...2).contains(k), k != 2 || zSwapOK else { return }
        //   z も x・y と同じく 全体の Z-W を ＋90°（wzDeg。アナ極を z の先へ。左の 3D 球もいっしょに回る：アナロジーを入れていれば縦に潰れ、切っていれば w が消える）。
        //   左の表示の形（札の名前・⇧ で潰す軸）は 3D球アナロジーのトグルだけが切りかえる（前は z の札がトグルと同じ wHide も切りかえていた。2026-12-15）
        let prev = swapAxis
        swapLast = k
        if prev >= 0 && prev != k {                                      // ほかの札の入れかえを戻す
            swapTween(prev, swapKeep)
            swapAxis = -1
        }
        let now: Double = k == 0 ? wxDeg : k == 1 ? wyDeg : wzDeg
        let cur: Double = swapTw.last(where: { $0.axis == k })?.to ?? now   // 回っている途中なら、行き先から続ける
        if swapAxis != k { swapAxis = k; swapKeep = now }
        swapTween(k, remainder(cur + (back ? -90 : 90), 360))
        bump()
    }
    /// w の札：直前に組み合わせた軸（x・y・z）との回転を、さらに ＋90° 続ける（z で 90° のあと w で 180°・270°・360°）。その軸の札で元の角度に戻る
    func pressRightW(back: Bool = false) {
        let k = swapAxis >= 0 ? swapAxis : swapLast
        guard (0...2).contains(k), k != 2 || zSwapOK else { return }
        let now: Double = k == 0 ? wxDeg : k == 1 ? wyDeg : wzDeg
        let cur: Double = swapTw.last(where: { $0.axis == k })?.to ?? now   // 回っている途中なら、行き先から続ける
        if swapAxis < 0 { swapAxis = k; swapKeep = now }
        swapTween(k, remainder(cur + (back ? -90 : 90), 360))
        bump()
    }
    func swapTween(_ k: Int, _ to: Double) {
        swapTw.removeAll { $0.axis == k }
        swapTw.append(SwapTween(axis: k, from: k == 0 ? wxDeg : k == 1 ? wyDeg : wzDeg, to: to, t0: HLClock.now()))
    }
    /// 毎コマ：x・y の入れかえを 0.6 秒でなめらかに（近い回り方で）
    func swapStep() {
        guard !swapTw.isEmpty else { return }
        let now = HLClock.now()
        swapTw = swapTw.filter { tw in
            let u = min(1, max(0, (now - tw.t0) / 0.6)), e = u * u * (3 - 2 * u)
            let v = remainder(tw.from + remainder(tw.to - tw.from, 360) * e, 360)
            if tw.axis == 0 { wxDeg = v } else if tw.axis == 1 { wyDeg = v } else { wzDeg = v }
            return u < 1
        }
        version &+= 1
    }
    /// 入れかえた直後（0.8 秒）：左の縦の札を光らせる
    func swapFlash() -> Bool { HLClock.now() - wHideT0 < 0.8 }
    /// アナロジーを捨てるモード（z(w) の札をクリック）：右の超球だけ Z-W を −90° 回して、アナ極（w の＋）を z 軸の先へ。
    ///   左の 3D 球の形はそのまま、縦の札が z(w) → z になる（左の縦の w が、右の z の所に来るので）。0.6 秒でなめらかに
    var wHide = false, wHideFrom = 0.0, wHideT0 = -9.0
    /// 3D球アナロジー（3D球のタブのスイッチ。覚える）：入れている時（ふだん）は、左の 3D 球の縦 w が右の超球の 4 次元の奥（真ん中へつぶれる w）に当たる。
    ///   切ると、初めから「アナロジーを捨てる」形（右の超球の z を消して、アナ極を z の先へ＝wHide）で始まる。初期位置もこの形へ。右の z の札で一時的に入れかえられる
    @Published var analogyOn = true
    func setAnalogy(_ on: Bool) {
        analogyOn = on
        if wHide == on { toggleWHide() }                                 // wHide ＝ アナロジーを切っている（0.6 秒でなめらかに）
        bump()
    }
    func wHideK() -> Double {
        let to = wHide ? 1.0 : 0.0, t = (HLClock.now() - wHideT0) / 0.6
        if t >= 1 { return to }
        let e = t * t * (3 - 2 * t); return wHideFrom + (to - wHideFrom) * e
    }
    /// 入れかえの進み具合（入れかえのできる見せ方だけ。投影（新）・輪郭は z を捨てている時だけ）
    func zwSwapK() -> Double {
        let ok = [0, 1, 2, 4].contains(lzw) || (p3 && hide3 == 2)
        return ok ? wHideK() : 0
    }
    /// 右の超球に（回転を全部かけたあとで）足す Z-W の角度（左の縦 w が右の z の＋ へ）
    func zwRightAdd() -> Double { -zwSwapK() * .pi / 2 }
    /// 左の縦の札・矢印を z と呼ぶ（半分より先）
    func wSwapNow() -> Bool { zwSwapK() > 0.5 }
    func toggleWHide() { wHideFrom = wHideK(); wHide.toggle(); wHideT0 = HLClock.now(); bump() }
    /// 捨てる軸 i の見方：(x,y,z) を（左の x の所・y の所・捨てる向き）へ写す回転（行列式 ＋1 になるよう、捨てる向きの符号をそろえる）
    static func h3Frame(_ i: Int) -> simd_quatd {
        switch i {
        case 1: return simd_quatd(simd_double3x3(columns: (SIMD3<Double>(1, 0, 0), SIMD3<Double>(0, 0, 1), SIMD3<Double>(0, -1, 0))))   // y を捨てる：x・z・w
        case 0: return simd_quatd(simd_double3x3(columns: (SIMD3<Double>(0, 0, 1), SIMD3<Double>(0, 1, 0), SIMD3<Double>(-1, 0, 0))))   // x を捨てる：z・y・w
        default: return simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)                                                                               // z を捨てる：x・y・w
        }
    }
    func h3Prog() -> Double { min(1, max(0, (HLClock.now() - h3T0) / 0.35)) }
    func h3Q() -> simd_quatd { let u = h3Prog(), e = u * u * (3 - 2 * u); return simd_slerp(h3From, Self.h3Frame(hide3), e) }
    func setHide3(_ i: Int) { guard i != hide3 else { return }; h3From = h3Q(); h3T0 = HLClock.now(); hide3 = i }
    @Published var zwSink = 0                                        // 沈む輪（lzw 6）：沈んだ輪の見せ方 0 暗く（沈んだ深さで）・1 遠近（カメラから遠いほど暗く）・2 両方
    /// 軸入れかえ（lzw 7）：見える軸の組（0 x・y・w、1 y・z・w、2 z・x・w）。⇧ を押すたびに 1 つ進む（切る面を 0.35 秒で回す）
    var axView = 0.0, axViewFrom = 0.0, axViewT0 = -9.0
    func axViewNow() -> Double {
        let u = min(1, max(0, (HLClock.now() - axViewT0) / 0.35)), e = u * u * (3 - 2 * u)
        return axViewFrom + (axView - axViewFrom) * e
    }
    func axViewIdx() -> Int { ((Int(axView.rounded()) % 3) + 3) % 3 }
    func axViewStep() { axViewFrom = axViewNow(); axViewT0 = HLClock.now(); axView += 1 }
    @Published var oblLen = 0.7                                      // 4 軸：斜めの軸の長さ（短いほど右の超球の写し方に近く、ゆがみが小さい）
    @Published var persp4 = 0.5                                      // 4 軸：見えない向きの遠近の強さ（0 なし。手前の球殻ほど大きく明るく）
    @Published var proj4 = 1                                         // 4 軸の写し方：1 まっすぐ（直角に写す。輪郭はいつも正円、中の輪がゆがむ）・0 斜め（斜めの影。中の輪は円、輪郭が卵形）
    @Published var obl4 = 3                                          // 4 軸（斜め）：斜めに短く描く軸（0 x・1 y・2 z・3 w）。ほかの 3 本は左の x・y・z(w) の所へ。ふだんは w（z が手前＝右の超球の z と同じ向き）
    @Published var zwBack = 1                                        // 投影（回転）で z の目から戻る先：1 つぶす（影の赤道と同じ所へ、輪は本当の大きさのまま）・0 断面（z＝0 の切り口）
    var zwDir = SIMD3<Double>(0, -1, 0)                              // 両方（新）：z を出す向き（傾ける前の左の 3D。⇧ を押した時の、右の超球の z の向きそのもの）
    var zwU = -Double.pi / 2                                         // 両方（新）：z を出す向き（傾ける前の x・y の面の中の角度）。⇧ を押した時、右の超球の z と画面で同じ向きに
    var zwSign = -1.0                                                // 両方（新）：z を出す向き（その軸の ＋ か −）。⇧ を押した時、右の超球の z に画面でいちばん近い向きを選ぶ
    var zwAxis = 1                                                   // 目が z に置きかえる軸（1 y・2 x）。元へ戻る途中もこの軸のまま
    /// 投影（回転）：z を出す向き（傾ける前の左の x・y の面の中の角度。π/2 ＝ y の所）。⇧＋横ドラッグを始めた瞬間に、
    ///   右の超球で z が見えている向き（左の画面で同じ向き）を、左の球の傾け（前後・左右・面内）を戻した向きでおぼえる。
    ///   そのあとは左の球と一緒に回る（右を回してもついていかない。投影（新）と同じ）。右の z が左の z(w) とほぼ同じ向きの時は y の所
    var zwPhi = Double.pi / 2
    var zwPhiOn: Bool { lzw == 4 && zwMorph == 0 && zwAxis == 1 }
    /// y の所から、z を出す向きまでの角度（z(w) のまわり。ふだんは 0）
    var zwPsi: Double { zwPhiOn ? zwPhi - .pi / 2 : 0 }
    func zwCapturePhi() {
        let zc = Self.camAxes(viewYaw, viewPitch) * SIMD3<Double>(0, 0, 1)          // 右の z：右のカメラから見た 右・上・手前
        let wv = Self.camAxes(lViewYaw, lViewPitch).transpose * zc                  // 左の画面で同じ向き（左の世界で）
        func rx(_ a: Double) -> simd_double3x3 { simd_double3x3(rows: [[1, 0, 0], [0, cos(a), -sin(a)], [0, sin(a), cos(a)]]) }
        func ry(_ a: Double) -> simd_double3x3 { simd_double3x3(rows: [[cos(a), 0, sin(a)], [0, 1, 0], [-sin(a), 0, cos(a)]]) }
        func rz(_ a: Double) -> simd_double3x3 { simd_double3x3(rows: [[cos(a), -sin(a), 0], [sin(a), cos(a), 0], [0, 0, 1]]) }
        let c = (ry(roll) * rx(pitch) * rz(yaw)).transpose * wv                     // 左の球の傾け（leftRot と同じ）を戻す
        zwPhi = (c.x * c.x + c.y * c.y).squareRoot() > 0.2 ? atan2(c.y, c.x) : .pi / 2
    }
    var zwEyeFrom = 0.0, zwEyeT0 = -9.0, zwEyeDur = 0.6               // 今の切りかえにかける秒（両方（新）：右の見方へ 0.35 秒・戻りは 0.6 秒）
    private func eyeValue(_ on: Bool) -> Double {
        let u = min(1, max(0, (HLClock.now() - zwEyeT0) / zwEyeDur)), e = u * u * (3 - 2 * u)
        return zwEyeFrom + ((on ? 1 : 0) - zwEyeFrom) * e
    }
    private func eyeRetarget(_ was: Bool) {
        let now = zwEyeOn || zwMorph != 0
        if now != was { zwEyeFrom = eyeValue(was); zwEyeT0 = HLClock.now(); zwEyeDur = lzw == 6 || lzw == 3 || lzw == 8 || lzw == 5 ? (now ? 0.35 : 0.6) : 0.6 }
    }
    /// 今の目：1 ＝ z を見る目（z に化けた軸＝0 で切る）、0 ＝ 元の目（z＝0 で切る）。間は切る面を、その軸と z の間で回す
    func zwEyeNow() -> Double { eyeValue(zwEyeOn || zwMorph != 0) }
    /// 左の球の x・y の札の画面の位置（0〜1、左上が 0）と、左の画面の大きさ（クリックで軸を化けさせる）
    static var leftAxisHit: [Int: CGPoint] = [:]
    /// ⇧ を押しながらのクリックか（iPad はいつも false）
    static func shiftDown() -> Bool {
        #if os(macOS)
        return NSEvent.modifierFlags.contains(.shift)
        #else
        return false
        #endif
    }
    static var leftViewSize = CGSize.zero
    static var rightAxisHit: [Int: CGPoint] = [:]                    // 右の超球の札の画面の位置（0〜1。押して w と入れかえる）
    static var rightArrowSeg: [Int: (CGPoint, CGPoint)] = [:]        // 右の超球の矢印の画面の線分（0〜1。根もと → 先。つかんで回す）
    var axSel: [Int] = []                                              // 右の矢印で選んだ軸（クリックで選ぶ・外す。2 本まで。0 x・1 y・2 z・3 w）
    var axGrabK = -1                                                   // 今つかんでいる矢印の軸（ドラッグ中だけ。−1 なし）
    var axGrabPlane: (Int, Int)? = nil                                 //   つかんでいる間に回す面（i を j の方へ）
    var axSelUsed = false                                              // 今の選び方で回した（このあとのクリックは選び直し。次元おりがみと同じ）
    /// 右の画面の点（ピクセル）にいちばん近い矢印（14 ピクセルより遠ければ nil）
    func axArrowHit(_ p: CGPoint) -> Int? { axArrowHitD(p)?.k }
    func axArrowHitD(_ p: CGPoint) -> (k: Int, d: CGFloat)? {
        let sz = Self.rightViewSize; guard sz.width > 1 && sz.height > 1 else { return nil }
        var best: Int? = nil, bd: CGFloat = 14
        for (k, sg) in Self.rightArrowSeg {
            let ax: CGFloat = sg.0.x * sz.width, ay: CGFloat = sg.0.y * sz.height, bx: CGFloat = sg.1.x * sz.width, by: CGFloat = sg.1.y * sz.height
            let vx: CGFloat = bx - ax, vy: CGFloat = by - ay, l2: CGFloat = vx * vx + vy * vy
            let t: CGFloat = l2 > 1e-6 ? max(0, min(1, ((p.x - ax) * vx + (p.y - ay) * vy) / l2)) : 0
            let dd: CGFloat = hypot(ax + vx * t - p.x, ay + vy * t - p.y)
            if dd < bd { bd = dd; best = k }
        }
        return best.map { ($0, bd) }
    }
    /// 矢印のクリック：選ぶ・外す（2 本まで。3 本目はいちばん古いのと入れかえ）。回したあとのクリックは選び直し（その軸だけに。その 1 本だけを選んでいた時は外す）
    func axSelToggle(_ k: Int) {
        if axSelUsed && axSel != [k] { axSel = [k] }
        else if let i = axSel.firstIndex(of: k) { axSel.remove(at: i) } else { axSel.append(k); if axSel.count > 2 { axSel.removeFirst() } }
        axSelUsed = false
        bump()
    }
    /// ドラッグを始めた：回す面を決める。矢印を選んでいる間は 超球のどこをドラッグしても その面の 4D 回転（3D の見る向きは回さない）。
    ///   選んだ 2 本ならその面、1 本ならその軸と w（w だけなら Z-W。次元おりがみと同じ）。何も選んでいない時は、つかんだ矢印の軸と w（矢印の上から始めた時だけ）
    func axGrabStart(_ p: CGPoint) -> Bool {
        let k: Int = axArrowHit(p) ?? -1
        guard k >= 0 || !axSel.isEmpty else { return false }
        let A: [Int] = axSel.isEmpty ? [k] : axSel
        var pl: (Int, Int)
        axTilt = false
        if A.count == 2 { pl = A.contains(k) ? (k, A[0] == k ? A[1] : A[0]) : (A[0], A[1]) }
        else if A[0] != 3 { pl = (A[0], 3) }
        else { pl = (3, 2); axTilt = true }                            // w だけ：引いた方へ w を倒す
        axGrabK = k; axGrabPlane = pl; bump()
        return true
    }
    var axTilt = false                                                 // w を引いた方へ倒している（axGrabPlane の 2 つめは、いちばんまざっている軸。光らせる用）
    /// w を引いた方へ倒す：画面の右・上（右の超球の見る向きで）を 3D の向きにして、見えている座標で w の向きをその方へ回す（w の先がカーソルについてくる）。
    ///   左の 3D の球（x・y・w）にも、物体の座標での x・y の分だけ倒す
    func axTiltDrag(_ dx: Double, _ dy: Double) {
        let len: Double = (dx * dx + dy * dy).squareRoot()
        guard len > 0 else { return }
        let f = SIMD3<Double>(sin(viewYaw) * cos(viewPitch), sin(viewPitch), cos(viewYaw) * cos(viewPitch))
        let Rr = SIMD3<Double>(cos(viewYaw), 0, -sin(viewYaw)), Ur: SIMD3<Double> = simd_cross(f, Rr)
        let m3: SIMD3<Double> = Rr * dx - Ur * dy
        let T: simd_double4x4 = extraR * angleM()
        let tw: SIMD4<Double> = simd_normalize(T[3])                   // 見えている座標での w の向き
        var u = SIMD4<Double>(m3.x, m3.y, m3.z, 0)
        u -= tw * simd_dot(u, tw)
        guard simd_length(u) > 1e-9 else { return }
        u = simd_normalize(u)
        let a: Double = len * 0.012, s: Double = sin(a), c1: Double = cos(a) - 1
        func outer(_ p: SIMD4<Double>, _ q: SIMD4<Double>) -> simd_double4x4 { simd_double4x4(columns: (p * q.x, p * q.y, p * q.z, p * q.w)) }
        let G: simd_double4x4 = matrix_identity_double4x4 + (outer(u, tw) - outer(tw, u)) * s + (outer(tw, tw) + outer(u, u)) * c1
        let m: simd_double4x4 = G * extraR
        var cc: [SIMD4<Double>] = [m[0], m[1], m[2], m[3]]
        for i in 0..<4 {
            for j in 0..<i { cc[i] -= cc[j] * simd_dot(cc[i], cc[j]) }
            cc[i] = simd_normalize(cc[i])
        }
        extraR = simd_double4x4(columns: (cc[0], cc[1], cc[2], cc[3]))
        let uo: SIMD4<Double> = T.transpose * u                       // 物体の座標での倒す向き（w に垂直）
        var mix = 0; for i in 1..<3 where abs(uo[i]) > abs(uo[mix]) { mix = i }
        axGrabPlane = (3, mix)
        let hxy: Double = (uo.x * uo.x + uo.y * uo.y).squareRoot()
        if hxy > 1e-6 {                                                // 左の球（x・y・w）：w を (x, y) の向きへ a·|xy| だけ倒す
            let ul = SIMD3<Double>(uo.x / hxy, uo.y / hxy, 0), wl = SIMD3<Double>(0, 0, 1), al: Double = a * hxy
            func o3(_ p: SIMD3<Double>, _ q: SIMD3<Double>) -> simd_double3x3 { simd_double3x3(columns: (p * q.x, p * q.y, p * q.z)) }
            leftSpin(matrix_identity_double3x3 + (o3(ul, wl) - o3(wl, ul)) * sin(al) + (o3(wl, wl) + o3(ul, ul)) * (cos(al) - 1))
        }
        if !axSel.isEmpty { axSelUsed = true }
        version &+= 1
    }
    /// 矢印以外の所をクリック：選ぶのをやめる（4D 回転をおしまいに）
    func axSelClear() { if !axSel.isEmpty { axSel = []; axSelUsed = false; bump() } }
    /// つかんだ矢印のドラッグ：面 (i, j) で回す（i の矢印が j の矢印の向きへドラッグすると i が j の方へ）。物体の座標で回すので、矢印がそのままついてくる。
    ///   左の 3D の球（x・y・w）にも入る面（X-Y・X-W・Y-W）は、左の球も同じだけ回す
    func axGrabDrag(_ dx: Double, _ dy: Double) {
        guard let pl = axGrabPlane else { return }
        let i: Int = pl.0, j: Int = pl.1
        let a: Double = (dx - dy) * 0.012                              // 左右でも上下でも回る。→ と ↑ がプラス（i が j の方へ）
        guard a != 0 else { return }
        if !axSel.isEmpty { axSelUsed = true }
        if (i == 2 && j == 3) || (i == 3 && j == 2) {                   // Z-W の面：4 つの角度のいちばん内側が Z-W なので、物体の座標で回すのは Z-W の角度を足すのと同じ。
            zw = remainder(zw + (i == 2 ? a : -a), 2 * .pi)               //   札（wzDeg）と同じ角度を回す（左の 3D 球も同じく縦に潰れる。積み重ねた回転に入れると、左の輪は潰れず跡・極だけ回っていた）
            version &+= 1; return
        }
        objSpin(Self.planeRot(i, j, a))
        let lm: [Int: Int] = [0: 0, 1: 1, 3: 2]                       // 左の球の座標（x・y・w）
        if let li = lm[i], let lj = lm[j] {
            var m = matrix_identity_double3x3; let c: Double = cos(a), s: Double = sin(a)
            m[li][li] = c; m[lj][lj] = c; m[li][lj] = s; m[lj][li] = -s
            leftSpin(m)
        }
        version &+= 1
    }
    func axGrabEnd() { if axGrabPlane != nil { axGrabK = -1; axGrabPlane = nil; axTilt = false; bump() } }
    /// 光らせる矢印：回している面の 2 本。回していない時は 選んだ軸の面の 2 本（1 本だけ選んだ時は相方の w も。次元おりがみと同じ）
    func axGlow(_ k: Int) -> Bool {
        if let pl = axGrabPlane { return pl.0 == k || pl.1 == k }
        if axSel == [3] { return k == 3 }                             // w だけ：引いた方へ倒す（倒している間は、いちばんまざっている軸も）
        if axSel.count == 1 { return axSel[0] == k || k == 3 }
        return axSel.contains(k)
    }
    static var rightViewSize = CGSize.zero
    @Published var lzw = 0                                            // Z-W 傾きを左の球でどう見せる：0 断面（z′＝0 で切る）・1 影（投影）・2 両方・4 投影（回転）（輪の束ごと傾ける）・3 投影（新）（まっすぐの影＋見えない z を等角の斜めへ少しずらす）
    // 断面カット（くさび形に切り欠いて中をのぞく。ウェブ版の「断面カット」）：基準 0 画面に固定・1 物体に固定（超球の経度）・2 ポリゴンカット
    //   （押した時に画面の手前を向いている 90° ぶんの網目を作らない。次に押すまで超球に固定）
    @Published var cutOn = false
    @Published var cutRef = 0
    @Published var cutAngDeg = 0.0                                    // 切り欠きの位置（画面に固定：0° 手前・90° 右／物体に固定：経度）
    @Published var cutWDeg = 120.0                                    // 開き具合
    @Published var cutPull = 0.8                                      // 分ける距離（1 で半径の 1.3 倍ぶん、画面の上で外へ）
    @Published var cutSplit = false                                   // 分ける：くさびの 1 切れ・ばっさりの反対の半分を、消さずに外へずらす（アニメーションで）
    var pullNow = 0.0                                                 // 今ずらしている量（分ける・もどすのアニメーションの途中も）
    private var pullFrom = 0.0, pullTo = 0.0, pullT = 1.0
    /// 分ける距離のスライダー：分けている間は、動かした分がすぐ見えるように
    func setPull(_ v: Double) { cutPull = v; if cutSplit { pullNow = v; pullFrom = v; pullTo = v; pullT = 1 }; bump() }
    func setSplit(_ on: Bool) { cutSplit = on; if on && cutPull < 0.05 { cutPull = 0.8 }; bump() }
    // くさびの芯の面（物体に固定・ポリゴンカット・ナイフ）：3D の「y 軸のまわり」は、4D では 2 枚の切り口が合わさる面（芯）が Y-W 面。
    //   0 W-X・1 W-Y（ふだん）・2 W-Z・3 X-Y・4 X-Z・5 Y-Z。角度は残りの 2 本の面ではかる（芯 W-Y なら X-Z 面＝殻の経度）。
    //   芯に w が入らない 3 つは角度の面に w が入るので、アナ側とカタ側の殻で切れる所がずれる（4D らしい切り方）
    @Published var cutSpine = 1
    /// くさびの切り口だけ（物体に固定・ポリゴンカット）：殻を出さず、2 枚の切り口（超球面を切った半球のドーム。芯の面の大円をふちに共有）だけを描く。
    ///   ふだんの向きでは w の向きを真横から見ているので平らな板 2 枚（開いた本）。4D で回すと 半球にふくらむ。開き 180° で 1 つの球（ばっさりの切り口）
    @Published var wedgeOnly = false
    @Published var wedgeInner = false                                 // くし切りの ミラーボール（前の名前「えぐるふう（試し）」。2026-12-15）：切れ目ごしに見える殻を濃く、殻の内側は おわんの内側の色に（球でえぐるの「穴から殻の内側」と同じ。画面に固定・3D だけ）
    var wedgeOnlyNow: Bool { cutOn && cutKind == 0 && wedgeOnly }   // 画面に固定（cutRef 0）でも
    /// くさびの切り口だけの見た目（4D の切り口の sliceGap と同じ番号）：0 黒・1 ガラス・2 帯だけ・3 宇宙（面なし。殻の切れ目の光る線）・7 リボン（切れ目のまわりの殻のうすい帯）・9 ビーズ
    @Published var wedgeLook = 1
    @Published var wedgeFaceNone = false                              // くさび（切り口だけでない時）：切り口の面を描かない（殻が切れ目で終わるだけ。前の見え方）
    @Published var cutFaceNone = false                                // 輪切り（4D の半分を残す）：切り口の面を描かない
    var wedgeFaceNow: Bool { cutOn && ((cutKind == 0 && !wedgeOnly) || (cutKind == 3 && !moonCarve)) && !wedgeFaceNone && coordModel != 6 }   // くさびの本体に、切り口の面（2 枚の半球）を重ねる
    var wedgeLookNow: Int { coordModel == 6 ? 1 : wedgeLook }          // なめらかは 線なしの色まぜのまま
    static let spineNames = ["W-X", "W-Y", "W-Z", "X-Y", "X-Z", "Y-Z"]
    /// 芯 s の角度をはかる面の 2 本（P, Q）：角度 φ の向きは −cosφ·P ＋ sinφ·Q（芯 W-Y で SphereGeometry の経度 x ＝ −cosφ・z ＝ sinφ と同じ）。シェーダーの cutPQ と同じ表
    static func spinePQ(_ s: Int) -> (Int, Int) { let k = max(0, min(5, s)); return ([1, 0, 0, 2, 1, 0][k], [2, 2, 1, 3, 3, 3][k]) }
    func spineDir(_ ph: Double) -> SIMD4<Double> { let (p, q) = Self.spinePQ(cutSpine); var v = SIMD4<Double>(); v[p] = -cos(ph); v[q] = sin(ph); return v }
    /// 4D の点（超球の座標）の、芯のまわりの角度。芯の上（角度の面の成分がない）なら nil
    func spineAngle(_ v: SIMD4<Double>) -> Double? { let (p, q) = Self.spinePQ(cutSpine); guard hypot(v[p], v[q]) > 1e-3 else { return nil }; return atan2(v[q], -v[p]) }
    /// 芯に w が入っているか（ナイフはこの 3 つだけ：いちばん外の殻 w ＝ 0 の上で角度が決まる）
    var spineHasW: Bool { cutSpine <= 2 }
    var cutPhi = Double.pi * 1.75, polyArm = 0                        // ポリゴンカットの中心の経度（押した時に決める）・押した回数
    @Published var knifeOn = false                                   // ナイフモード（K）：右の超球をドラッグすると、y 軸のまわりにその経度から切れていく
    @Published var knifeMove = false                                 // ナイフのドラッグ：true 開き具合の切り欠きがナイフに付いてくる・false 引いて広げる
    var knifePtr: CGPoint? = nil, knifeStart = CGPoint.zero, knifeDown = false, knifeHover: CGPoint? = nil, knifeLon: Double? = nil   // 画面の上のナイフ（点）・押した所・押している間・押さずに指している所・指している経度（刃の線）
    // 切り方：0 くさび・1 平面で切る（その平面より手前を消す）。どちらも画面に固定・物体に固定・ポリゴンカット（cutRef）から選ぶ。2 4D で切る（超平面 w′ ＝ 一定の切り口だけ見る。ウェブ版の切断面）
    @Published var cutKind = 0 {                                     // 0 くさび・2 輪切り（4D の刃、画面に固定）。1（前の「平面」）は輪切りへ読みかえる
        didSet { if cutKind == 1 { let ax = cutRef == 1 ? planeAx : [2, 0, 1][max(0, min(2, planeDir))]; cutKind = 2; cut4Axis = max(0, min(2, ax)); cut4Keep = 1 } }   // 手前 → z′・右 → x′・上 → y′
    }
    @Published var planeDir = 0                                       // 平面の向き（画面に固定）：0 手前・1 右・2 上
    // 三日月切り（cutKind 3）：4D の太陽に照らされた半分（v·s ＞ 0）と、右の超球の 4D の目から見える半分（v.w ＞ |v|²／目の距離）の重なりだけを残す。
    //   月の満ち欠けの 4 次元版。2 つの境目（明暗の境・見えるふち）が交わる「つの」は、3D の月では 2 点、4D では輪（大円の仲間）になる。
    //   s ＝ cos(満ち欠け)・w′ ＋ sin(満ち欠け)・（x′・y′・z′ のどれか）。0° 満月（太陽が目のうしろ）・90° 半月・180° 新月
    //   見える側は w′ ＞ 0 の半分（本当の地平線より少し奥）。こうすると 2 つの境目は どちらも芯の面（つのの輪）を通る半分の超平面になり、
    //   くし切りの 2 枚の切り口と同じ形なので、切り口の見た目（黒・ガラス・帯だけ・宇宙・リボン・ビーズ）をそのまま使える
    @Published var moonPhase = 140.0
    @Published var moonAxis = 0                                       // 太陽が回る向き（物体に固定）：0 x′・1 y′・2 z′
    @Published var moon3D = false                                     // 3D の太陽：照らされた所も見える側も、画面に描いた 3D の絵で決める（4D の目の w′ の代わりに 3D のカメラの向き）。
                                                                      //   4D の表と裏は 3D の同じ場所に重なっているので、4 次元の裏側もいっしょに残る。殻 1 枚ずつが ふつうの 3D の月の形に
    @Published var moonCarve = false                                  // 球でえぐる：平らな境目でなく、3D の絵に もう 1 つの球（えぐる球）を重ねて、重なった所をきれいに えぐり取る。
                                                                      //   少しずらすと 残りが立体の三日月（2 つの球のちがい）。満ち欠けで ずれが変わる（0° 重ならない・180° 真ん中）
    @Published var moonCarveR = 1.0                                   //   えぐる球の大きさ（超球の 3D の絵の大きさに対して）
    @Published var moonCarve4D = false                                //   4D でえぐる：4D の球でえぐる（重なった 4D の表と裏は 別々。S³ の上では本物の球の穴。絵では 4D の遠近でたまご形）
    @Published var moonCarveW = 45.0                                  //   4D でえぐる向き：0° 横（えぐる向きの軸）〜 90° 4D の目の側（w′。穴は絵の真ん中から）
    @Published var moonCore = 0.0                                     //   芯を残す：えぐる時、3D の絵の真ん中から この割合（絵の半径に対して）より内側の殻は消さない（外の殻だけ くりぬいて、中の殻をのぞく）
    /// 大円に見せる：アナから 方位 gcAz・仰角 gcEl（「向きから作る道」と同じ決まり：方位 0 東 +x・90 北 +y、仰角 90 天 +z）へ進む大円を、
    ///   外の球面（w ＝ 0）いっぱいの円に写す角度へ回す。面内 X-Y ＝ −方位（進む向きを x・z の面へ）、W-Y ＝ 90°（y を 4D の奥へかくし、アナを +y へ）、
    ///   W-X・W-Z ＝ 0。大円の面は y と (cos 仰角, 0, sin 仰角) なので、カメラは その法線から（見る向き ＝ −仰角、見下ろし 0）
    @Published var gcAz = 45.0
    @Published var gcEl = 45.0
    @Published var gcShow = false
    @Published var gcFade = true                                      // 大円に見せる・線に見せる の金の線を、3 秒たったら消して いつもの予定の道と矢印に
    var gcRunPrev = false                                             // 前のコマで さんぽが走っていたか（走り出した時に金の線を消す）
    var gcShowT0: Double = -1                                          // 金の線を出した時刻（消すまで数える。−1 は出しっぱなし）
    var gcAutoLast: (a: SIMD4<Double>, b: SIMD4<Double>)? = nil        // 自動で最後に見せた大円（同じ大円の上にいる間は、道をオフにしても出し直さない）
    @Published var naviCarve = false                                  // 自分地図：手前から自分（真ん中）まで 球でえぐる
    @Published var naviCarveR = 1.0                                   // そのえぐる球の半径（地図の玉の半径に対して。大きいほど平らに近い）
    @Published var naviCarveEdge = 1                                  // ふち：0 なし・1 リボン
    @Published var naviCarveBowl = true                               // 穴から見える殻の内側を おわんの色に
    @Published var naviCarveCyl = true                                // えぐる形：true 球＋円柱（球の真ん中から目の方へ同じ半径の円柱。手前が全部抜ける）・false 球だけ
    @Published var gridPoleZ = false                                  // 球殻の網目の極を z（天・地）に。切ると y（北・南。ウェブ版の SphereGeometry と同じ）。さんぽの景色の網目もそろえる
    var gcVar = 0                                                     // 同じ軸のボタンを押した回数（0 は いちばんよい向き。1 から 別の角度のバリエーション）
    @Published var gcUp = 3                                           // 大円・線に見せる時に 画面の上にする軸（0 x・1 y・2 z・3 w・4 ふだん：x 右・z 手前・上は y か w）
    @Published var gcBack = false                                     //   裏から見る（左右が鏡のように入れかわる）
    var gcLastKind = 0                                                 // 最後に押した見せ方（0 なし・1 大円・小円に見せる・2 線に見せる）
    /// 隕石を落とす：クレーター（3D でえぐる）を、隕石が飛んできてぶつかった所に作る。向き（3D の絵の中の単位ベクトル）・落とした時刻。
    ///   飛ぶ 0.75 秒 → ドカン（光・衝撃の輪・かけら・ゆれ）→ 1.4 秒でクレーターが広がる。できたクレーターは 次の隕石か「元の向きへ」まで残る
    /// だ円体でえぐる：a·x² + b·y² + c·z² = r²（x 進む向き・y 地面を走る向き・z 横。半径は r／√a など。1・1・1 で球）
    @Published var moonEllA = 1.0
    @Published var moonEllB = 1.0
    @Published var moonEllC = 1.0
    var meteorS: SIMD3<Double>? = nil, meteorC: SIMD3<Double>? = nil   // 隕石の飛ぶ道（2 次のベジェ：S → C → 当たる所）。落とした時のカメラで決めて、あとは動かさない
    var meteorFly: SIMD3<Double>? = nil, meteorPrevFly: SIMD3<Double>? = nil   // 当たった時に飛んでいた向き（だ円体の x）
    @Published var meteorArm = false                                  // 超球をクリックすると、その所へ隕石を落とす
    var meteorDir: SIMD3<Double>? = nil, meteorPrevDir: SIMD3<Double>? = nil, meteorT0 = -99.0, meteorSeed: UInt64 = 1
    var meteorAgeFix: Double? = nil                                   // 確かめ用：落としてからの秒をこの値に
    var meteorClick: CGPoint? = nil                                   // 押された所（右の窓の中の 0〜1）。次のコマで 描く側が 3D の向きに直して落とす
    var meteorSnd = 0                                                 // 鳴らした音の番号（同じ音を 2 度鳴らさない）
    static let meteorFly = 0.75, meteorGrow = 1.4
    var meteorAge: Double { meteorAgeFix ?? (HLClock.now() - meteorT0) }
    func meteorDrop(_ n: SIMD3<Double>) {
        if let d = meteorDir, meteorAge > Self.meteorFly { meteorPrevDir = d; meteorPrevFly = meteorFly } else if meteorDir == nil { meteorPrevDir = nil; meteorPrevFly = nil }
        meteorS = nil; meteorC = nil; meteorFly = nil
        meteorDir = simd_normalize(n); meteorT0 = HLClock.now(); meteorSeed = UInt64.random(in: 1...UInt64.max); meteorSnd = 0
        cutOn = true; cutKind = 3; moonCarve = true; moonCarve4D = false
        bump()
    }
    /// 隕石のクレーターをやめて、太陽の向き・軸で決まる いつものクレーターへ（太陽の置き方・向き・軸を動かした時も）
    func meteorClear() { meteorDir = nil; meteorPrevDir = nil; meteorClick = nil; meteorS = nil; meteorC = nil; meteorFly = nil; meteorPrevFly = nil; bump() }
    /// 毎コマ：動いている間は描き直し、音（シュパッ → ドン → 殻をぬくたびにチ）
    func meteorStep() {
        guard meteorDir != nil, meteorAgeFix == nil else { return }
        let a = meteorAge
        guard a < Self.meteorFly + Self.meteorGrow + 1.6 else { return }
        version &+= 1
        let snd = HyperSound.shared
        guard snd.running else { return }
        if meteorSnd == 0 { snd.icePop(); meteorSnd = 1 }
        if meteorSnd == 1 && a >= Self.meteorFly { snd.shellPass(); snd.kickAgain(); meteorSnd = 2 }
        if meteorSnd >= 2 && meteorSnd < 7 && a >= Self.meteorFly + Self.meteorGrow * Double(meteorSnd - 1) / 5 { snd.layerPass(); meteorSnd += 1 }
    }
    @Published var gcOff = 0.0                                        // アナから離す（度）：0° アナを通る・90° 赤道（w ＝ 0）だけを通る。大円のいちばん高い所の w ＝ cos(離す)
    @Published var gcOffDir = 0.0                                     // 離す向き（度）：0° 進む向きの左（水平）・90° 上
    @Published var gcCI: CoordInput = { var c = CoordInput(); c.v = [0, 0, 0, 1]; c.set(0, 0); c.set(1, 0); c.set(2, 0); return c }()   // 座標から出発（はじめはアナ）
    @Published var gcStartDeg = 0.0
    @Published var circSize = 1.0                                     // 小円：円の大きさ（4D の中のまっすぐな半径。1 ＝ 大円・小さいほど急に曲がる）
    @Published var circTurn = 0.0                                     // 小円：曲がる向き（0° 左・90° 上・180° 右・270° 下。出発の時の体から見て）
    var gcSmall: RingS3? = nil                                        // 小円から出発した時の円（金の線をこの円に。大円の面を変えると消える）                                   // 大円の上の出発点（0° ＝ 大円の面の 1 本め（アナから の時はアナ）。進む向きの側へ）
    var gcCover: [Double] = Array(repeating: -1, count: 240)          // 大円を 240 に分けて、さんぽが通った時刻（−1 まだ）。通った所から金の線が消えていく
    var gcCoverKey: SIMD4<Double> = .zero                              // 通った所の記録がどの大円のものか（面が変わったら消す）
    var gcCoverLast: Double? = nil                                     // 前のコマで大円の上にいた時の角度
    @Published var gcAuto = true                                      // 今の道が大円だと分かったら、自動でその大円に見せる（道が別の大円に変わった時だけ）
    var gcPlane: (a: SIMD4<Double>, b: SIMD4<Double>)? = nil { didSet { gcSmall = nil } }          // どこからでも：大円の面（a → b の向きに進む。nil ならアナから 方位・仰角）
    var gcLast: [Double]? = nil                                        // 最後に向かった角度（zw・yaw・pitch・roll・viewYaw・viewPitch。パネルの表示用）
    var gcNote = ""                                                    // 今の道の判定（パネルの表示用）
    var gcCheckT = 0.0, gcCand: (a: SIMD4<Double>, b: SIMD4<Double>)? = nil
    var gcTw: (from: [Double], to: [Double], t0: Double)? = nil
    func gcTarget() -> [Double] {
        if let s = gcSmall { return gcPlaneTarget(s.e1, s.e2) }       // 小円は、面を正面に（まん丸の輪に見える）
        if let p = gcPlane { return gcPlaneTarget(p.a, p.b) }
        if gcOff != 0 { let p = gcAnaPlane(); return gcPlaneTarget(p.a, p.b) }
        let p = gcAnaPlane(); return gcPlaneTarget(p.a, p.b)          // アナを通る大円も同じ決め方で（上にする軸を画面の上へ）
    }
    /// 4 つの数字から作る大円の面：a ＝ いちばんアナに近い所（アナから 離す の角度だけ 離す向きへ）、b ＝ そこで進む向き（方位・仰角）。離す 0° なら アナ → 向き d
    func gcAnaPlane() -> (a: SIMD4<Double>, b: SIMD4<Double>) { Self.gcPlaneOf(az: gcAz, el: gcEl, off: gcOff, offDir: gcOffDir) }
    static func gcPlaneOf(az azD: Double, el elD: Double, off gcOff: Double, offDir gcOffDir: Double) -> (a: SIMD4<Double>, b: SIMD4<Double>) {
        let az: Double = azD * .pi / 180, el: Double = elD * .pi / 180
        let d = SIMD3<Double>(cos(el) * cos(az), cos(el) * sin(az), sin(el)), e1 = SIMD3<Double>(-sin(az), cos(az), 0), e2: SIMD3<Double> = simd_cross(d, e1)
        let ps: Double = gcOffDir * .pi / 180, dl: Double = gcOff * .pi / 180
        let e: SIMD3<Double> = e1 * cos(ps) + e2 * sin(ps)
        let a = SIMD4<Double>(e.x * sin(dl), e.y * sin(dl), e.z * sin(dl), cos(dl))
        return (a, SIMD4(d.x, d.y, d.z, 0))
    }
    /// 大円の面から 4 つの数字（方位・仰角・離す・離す向き。度）：アナを面にうつした所が いちばんアナに近い所、そこで進む向き（a → b の回り方）が 方位・仰角
    static func gcParams(_ p: (a: SIMD4<Double>, b: SIMD4<Double>), keepDir: Double) -> (az: Double, el: Double, off: Double, offDir: Double) {
        let a: SIMD4<Double> = simd_normalize(p.a), bb: SIMD4<Double> = p.b - a * simd_dot(p.b, a), b: SIMD4<Double> = simd_normalize(bb)
        let q: SIMD4<Double> = a * a.w + b * b.w, cq: Double = simd_length(q)
        var A: SIMD4<Double> = a, B: SIMD4<Double> = b
        if cq > 1e-6 { A = q / cq; B = b * simd_dot(A, a) - a * simd_dot(A, b) }
        let d: SIMD3<Double> = simd_normalize(SIMD3(B.x, B.y, B.z))
        let az: Double = atan2(d.y, d.x), el: Double = asin(max(-1, min(1, d.z)))
        let off: Double = acos(max(-1, min(1, cq)))
        var offDir: Double = keepDir
        if off > 1e-4 {
            let e1 = SIMD3<Double>(-sin(az), cos(az), 0), e2: SIMD3<Double> = simd_cross(d, e1)
            let ev = SIMD3<Double>(A.x, A.y, A.z)
            offDir = atan2(simd_dot(ev, e2), simd_dot(ev, e1)) * 180 / .pi
            if offDir < 0 { offDir += 360 }
        }
        return (az * 180 / .pi, el * 180 / .pi, off * 180 / .pi, offDir)
    }
    /// どこからでも：面 (a, b) の大円を、外の球面（w′ ＝ 0）いっぱいの円に写す角度。
    ///   回した後の w′ は  w′ ＝ r·v、r ＝ (sin p sin y, sin p cos y, cos p sin zw, cos p cos zw)（roll ＝ 0 の時。Z-W → X-Y → Y-W の順）。
    ///   r は 4 次元のどんな向きにもなれるので、r を 大円の面に垂直（a・b の両方に垂直）に選べば、大円はまるごと w′ ＝ 0 に入る（4D の遠近でゆがまない、本当の円）。
    ///   r の選び方は 1 つの輪（a・b に垂直な 2 次元の中）ぶんあるので、カメラが真上・真下にならず、今の回し方に近いものを選ぶ。カメラは 3D の大円の面の正面から
    func gcPlaneTarget(_ a0: SIMD4<Double>, _ b0: SIMD4<Double>) -> [Double] {
        let a: SIMD4<Double> = simd_normalize(a0)
        let bb: SIMD4<Double> = b0 - a * simd_dot(b0, a), b: SIMD4<Double> = simd_normalize(bb)
        // a・b に垂直な 2 本（グラム・シュミット）
        var cs: [SIMD4<Double>] = []
        for i in 0..<4 {
            var e = SIMD4<Double>(0, 0, 0, 0); e[i] = 1
            var v: SIMD4<Double> = e - a * simd_dot(e, a) - b * simd_dot(e, b)
            for c in cs { v -= c * simd_dot(v, c) }
            if simd_length(v) > 0.3 { cs.append(simd_normalize(v)) }
            if cs.count == 2 { break }
        }
        guard cs.count == 2 else { return [zw, yaw, pitch, roll, viewYaw, viewPitch] }
        let rCur: SIMD4<Double> = gcCurR()
        var best: [Double] = [zw, yaw, pitch, roll, viewYaw, viewPitch], bestS = -Double.infinity
        var cands: [GcCand] = []
        // r の候補：輪を 90 等分 ＋ どれかの成分がちょうど 0 になる所（アナを通る大円などは、そこでだけ Z-W・X-Y の角度が自由になり、上にする軸を上へ向けられる）
        var ths: [Double] = (0..<90).map { Double($0) / 90 * 2 * .pi }
        for i in 0..<4 { let t0: Double = atan2(-cs[0][i], cs[1][i]); ths += [t0, t0 + .pi] }
        for th in ths {
            var r: SIMD4<Double> = cs[0] * cos(th) + cs[1] * sin(th)
            for i in 0..<4 where abs(r[i]) < 1e-9 { r[i] = 0 }
            for g in gcSolveAll(r) {
                let ra: SIMD4<Double> = rot4(a, g), rb: SIMD4<Double> = rot4(b, g)
                guard abs(ra.w) < 1e-6, abs(rb.w) < 1e-6 else { continue }
                // カメラは面の正面。表 ＝ 円が反時計回りに見える側（裏から なら反対側）
                var n: SIMD3<Double> = simd_cross(SIMD3(ra.x, ra.y, ra.z), SIMD3(rb.x, rb.y, rb.z))
                guard simd_length(n) > 1e-6 else { continue }
                n = simd_normalize(n); if gcBack { n = -n }
                let vp: Double = asin(max(-1, min(1, n.y))), vy: Double = atan2(n.x, n.z)
                let up: Double = gcUpScore(g, n), sc: Double = up + 0.05 * simd_dot(r, rCur) - (abs(vp) > 1.1 ? 3 + abs(vp) : 0)
                cands.append((sc, up, r, [g[0], g[1], g[2], g[3], vy, vp]))
                if sc > bestS { bestS = sc; best = [g[0], g[1], g[2], g[3], vy, vp] }
            }
        }
        return gcPickVar(cands, best)
    }
    /// 候補から選ぶ：gcVar ＝ 0 は いちばんよい向き（今まで通り）。1 から：上にする軸がちゃんと上を向く（0.5 より上）候補の中で、
    ///   4D の目の向き r（w′ になる向き）が いちばんよいものと ちがう（w の絡む回転がちがう）ものを、上を向く順に 8 通りまで、押すたびに順に
    typealias GcCand = (sc: Double, up: Double, r: SIMD4<Double>, t: [Double])
    func gcPickVar(_ c: [GcCand], _ best: [Double]) -> [Double] {
        guard gcVar > 0, let top = c.max(by: { $0.sc < $1.sc }) else { return best }
        var picks: [GcCand] = [top]
        for x in c.sorted(by: { $0.up > $1.up }) where x.up > 0.5 && x.sc > -2 {
            if picks.allSatisfy({ abs(simd_dot($0.r, x.r)) < 0.92 }) { picks.append(x) }
            if picks.count >= 8 { break }
        }
        return picks[gcVar % picks.count].t
    }
    /// 今の回し方で w′ になっている 4D の向き（つながりのよい角度を選ぶため）
    func gcCurR() -> SIMD4<Double> {
        let cur = SIMD4<Double>(zw, yaw, pitch, roll)
        var rCur = SIMD4<Double>(0, 0, 0, 0)
        for i in 0..<4 { var e = SIMD4<Double>(0, 0, 0, 0); e[i] = 1; rCur[i] = rot4(e, cur).w }
        return rCur
    }
    /// 4D の向き r を w′（4D の目の方）へ回す角度 (zw, yaw, pitch, roll) を、roll（X-W）の 24 通り × 2 通りぶん。
    ///   roll を ρ にすると、Z-W → X-Y → Y-W のあとで r が (−sin ρ, 0, 0, cos ρ) になればよい：Z-W で z を 0 に、X-Y で x を −sin ρ に、Y-W で y を 0 に。
    ///   同じ r でも 残りの 3D の向きが変わるので、「上にする軸」を画面の上へ向けられる
    func gcSolveAll(_ r: SIMD4<Double>) -> [SIMD4<Double>] {
        var out: [SIMD4<Double>] = []
        let h01: Double = (r[0] * r[0] + r[1] * r[1]).squareRoot(), h23: Double = (r[2] * r[2] + r[3] * r[3]).squareRoot()
        let zs: [Double] = h23 > 1e-9 ? [atan2(r[2], r[3])] : (0..<12).map { Double($0) / 12 * 2 * .pi }   // z・w が 0 なら Z-W は自由
        let al: Double = atan2(r[1], r[0])
        for z in zs {
        for j in 0..<24 {
            let rho: Double = (Double(j) / 24 - 0.5) * 2 * .pi
            let t0: Double = -sin(rho), t3: Double = cos(rho)
            guard abs(t0) <= h01 + 1e-12 else { continue }
            let ca: Double = h01 > 1e-9 ? acos(max(-1, min(1, t0 / h01))) : .pi / 2
            let ys: [Double] = h01 > 1e-9 ? [ca - al, -ca - al] : (0..<12).map { Double($0) / 12 * 2 * .pi }   // x・y が 0 なら X-Y は自由
            for y in ys {
                let r1: Double = h01 * sin(al + y)
                var p: Double = atan2(r1, h23)
                if t3 < 0 { p += .pi }
                let g = SIMD4<Double>(z, y, p, rho)
                let v: SIMD4<Double> = rot4(r, g)
                guard abs(v.x) + abs(v.y) + abs(v.z) < 1e-6, v.w > 0.999 else { continue }
                out.append(g)
            }
        }
        }
        return out
    }
    /// 「上にする軸」（gcUp：0 x・1 y・2 z・3 w）が、カメラ（向き n の側から見る。上は y）の画面で どれだけ上を向くか
    func gcUpScore(_ g: SIMD4<Double>, _ n: SIMD3<Double>) -> Double {
        if gcUp == 4 { return gcHomeScore(g, n) }
        var e = SIMD4<Double>(0, 0, 0, 0); e[max(0, min(3, gcUp))] = 1
        let v4: SIMD4<Double> = rot4(e, g), v = SIMD3<Double>(v4.x, v4.y, v4.z)
        var up: SIMD3<Double> = SIMD3<Double>(0, 1, 0) - n * n.y
        guard simd_length(up) > 1e-6 else { return -9 }
        up = simd_normalize(up)
        let vs: SIMD3<Double> = v - n * simd_dot(v, n)
        return simd_dot(vs, up)
    }
    /// 「ふだん」：軸の矢印を できるだけ ふだんの形に（x は右・z は手前・上は y か w の上を向けやすい方）。円の見え方は変えず、残りの向きの選び方だけ
    func gcHomeScore(_ g: SIMD4<Double>, _ n: SIMD3<Double>) -> Double {
        var up: SIMD3<Double> = SIMD3<Double>(0, 1, 0) - n * n.y
        guard simd_length(up) > 1e-6 else { return -9 }
        up = simd_normalize(up)
        let right: SIMD3<Double> = simd_cross(up, n)
        func ax(_ k: Int) -> SIMD3<Double> { var e = SIMD4<Double>(0, 0, 0, 0); e[k] = 1; let v4: SIMD4<Double> = rot4(e, g); return SIMD3<Double>(v4.x, v4.y, v4.z) }
        let vx: SIMD3<Double> = ax(0), vy: SIMD3<Double> = ax(1), vz: SIMD3<Double> = ax(2), vw: SIMD3<Double> = ax(3)
        let upBest: Double = max(simd_dot(vy, up), simd_dot(vw, up))
        return (1.5 * upBest + simd_dot(vx, right) + 0.6 * simd_dot(vz, n)) / 3.1
    }
    /// 今の道（球面さんぽで歩いている道）が大円かどうか：今いる所と進む向きの面から、跡と先の道がはなれていないか。
    ///   大円なら その面（進む向き つき）。短すぎて分からない時・曲がっている時は nil。note はパネルに出す文
    func gcDetect() -> (plane: (a: SIMD4<Double>, b: SIMD4<Double>)?, note: String) {
        guard let w = walkFrame() else { return (nil, "道なし") }
        let a: SIMD4<Double> = simd_normalize(w.pos)
        let f: SIMD4<Double> = w.fwd - a * simd_dot(w.fwd, a)
        guard simd_length(f) > 1e-6 else { return (nil, "向きが分からない") }
        let b: SIMD4<Double> = simd_normalize(f)
        func off(_ v: SIMD4<Double>) -> Double { simd_length(v - a * simd_dot(v, a) - b * simd_dot(v, b)) }
        var span: Double = 0, dev: Double = 0, prev = a
        for v in w.trail.reversed() {                                    // 今から後ろへ 0.8 ラジアンぶん（約 46°）
            dev = max(dev, off(v)); span += acos(max(-1, min(1, simd_dot(prev, v)))); prev = v
            if span > 0.8 { break }
        }
        prev = a
        var ahead: Double = 0
        for v in w.plan.prefix(400) { dev = max(dev, off(v)); ahead += acos(max(-1, min(1, simd_dot(prev, v)))); prev = v; if ahead > 0.8 { break } }
        if span + ahead < 0.5 { return (nil, "道が短くて、まだ分からない") }
        if dev > 0.004 { return (nil, String(format: "大円ではない（ずれ %.3f）", dev)) }
        return ((a, b), "大円 ✓")
    }
    /// 大円の面がアナを通る時の、アナから進む向き（方位・仰角。度。方位は −180〜180）
    static func gcAnaDir(_ p: (a: SIMD4<Double>, b: SIMD4<Double>)) -> (az: Double, el: Double)? {
        let ana = SIMD4<Double>(0, 0, 0, 1), ca: Double = p.a.w, cb: Double = p.b.w
        guard ca * ca + cb * cb > 0.9999 else { return nil }
        let t: SIMD4<Double> = p.b * ca - p.a * cb                       // 面の中で アナから 進む向き（a → b の回り方）に 90°
        let d: SIMD4<Double> = t - ana * simd_dot(t, ana)
        guard simd_length(d) > 1e-6 else { return nil }
        let n = simd_normalize(d)
        return (atan2(n.y, n.x) * 180 / .pi, asin(max(-1, min(1, n.z))) * 180 / .pi)
    }
    /// 毎コマ（0.3 秒ごと）：自動の時、今の道が 2 回続けて同じ大円なら、その大円に見せる（前に見せた大円と同じなら何もしない）
    func gcAutoStep() {
        let now = HLClock.now()
        guard now - gcCheckT > 0.3 else { return }
        gcCheckT = now
        let d = gcDetect()
        var note = d.note
        func same(_ p: (a: SIMD4<Double>, b: SIMD4<Double>), _ q: (a: SIMD4<Double>, b: SIMD4<Double>)) -> Bool {
            func pr(_ v: SIMD4<Double>) -> Double { let x = simd_dot(v, q.a), y = simd_dot(v, q.b); return x * x + y * y }
            return pr(p.a) + pr(p.b) > 2 - 2e-4
        }
        if let p = d.plane {
            let g = Self.gcParams(p, keepDir: gcOffDir)
            if g.off < 0.5 { note += String(format: "　アナを通る：方位 %+.0f°・仰角 %+.0f°", g.az, g.el) }
            else { note += String(format: "　アナから %.0f° 離れて通る：方位 %+.0f°・仰角 %+.0f°・離す向き %.0f°", g.off, g.az, g.el, g.offDir) }
            if gcAuto && gcTw == nil {
                let shown = gcPlane ?? gcAnaPlane()
                if gcShow && same(p, shown) { gcAutoLast = p; gcCand = nil }
                else if !(gcAutoLast.map { same(p, $0) } ?? false) {         // 別の大円に変わった時だけ（道をオフにした・3 秒で消えた時に 出し直さない）
                    if let c = gcCand, same(p, c) { gcCand = nil; gcAutoLast = p; gcFromPlane(p) } else { gcCand = p }
                }
            }
        } else { gcCand = nil }
        // 判定の文は 0.3 秒ごとに角度が変わるので、軽い表示（live）だけ描き直す。超球の設定ぜんぶに知らせると、
        // パネルまるごとの描き直しで 25〜30 ms 止まり、ダイブの入りが 0.3 秒ごとにカクついていた。「今の道で」のボタンの可否が変わる時だけ知らせる
        if note != live.gcNote { live.gcNote = note }
        if note != gcNote { let flip = note.hasPrefix("大円 ✓") != gcNote.hasPrefix("大円 ✓"); gcNote = note; if flip { objectWillChange.send() } }
    }
    /// 面から：アナを通れば 方位・仰角 の数字も入れて、その大円に見せる
    func gcFromPlane(_ p: (a: SIMD4<Double>, b: SIMD4<Double>), instant: Bool = false) {
        gcPlane = p
        let g = Self.gcParams(p, keepDir: gcOffDir)
        gcAz = g.az; gcEl = g.el; gcOff = g.off; gcOffDir = g.offDir
        gcGo(instant: instant)
    }
    func gcGo(instant: Bool = false) {
        extraR = matrix_identity_double4x4; rot2L = matrix_identity_double3x3   // 4D 変身で積んだ回転は外す（角度だけで決まるように）
        gcShow = true; gcCoverReset(); gcLastKind = 1; gcShowT0 = gcFade ? HLClock.now() : -1
        let to = gcTarget()
        gcLast = to
        if instant { gcTw = nil; gcSet(to) } else { gcTw = (from: [zw, yaw, pitch, roll, viewYaw, viewPitch], to: to, t0: HLClock.now()) }
        bump()
    }
    /// 今さんぽが乗っている円：大円・小円で走っている時（gcRide。決まった道・自分の道の間は 前に走った円が残っていても使わない。
    ///   アナを通る円どうしは アナで重なるので、前の円が「乗っている」と取りちがえていた）・自分の道（大円のプリセット・てまり など）の 2 点のあいだの大円の弧
    func gcRideRing() -> RingS3? {
        guard let r = HyperLabState.walkRendererGet?() else { return nil }
        if r.pathMode == .none, let g = r.gcRide, g.locate(r.cam.w.p).off < 0.02 { return g }
        if r.pathMode == .custom && r.cr.flow == nil && r.cr.len > 1e-6 {
            let a: SIMD4<Double> = simd_normalize(r.cr.P), bb: SIMD4<Double> = r.cr.b - a * simd_dot(r.cr.b, a)
            guard simd_length(bb) > 1e-6 else { return nil }
            let b: SIMD4<Double> = simd_normalize(bb), p: SIMD4<Double> = r.cam.w.p
            guard simd_length(p - a * simd_dot(p, a) - b * simd_dot(p, b)) < 0.02 else { return nil }   // 今いる所が その弧の大円の上（ターンの途中などは使わない）
            return RingS3(c: SIMD4<Double>(0, 0, 0, 0), e1: a, e2: b, rho: 1)
        }
        return nil
    }
    /// 「大円に見せる」：今さんぽが走っている円（出発した大円・小円）→ 今まっすぐ歩いている大円 → スライダーの数字の大円 の順に、見つかったものを見せる
    func gcShowNow() {
        if let g = gcRideRing() {
            if g.isGreat { gcFromPlane((g.e1, g.e2)) } else { var s = g; s.t = 0; gcSmall = s; gcGo() }
            return
        }
        if let p = gcDetect().plane { gcFromPlane(p); return }
        gcPlane = nil; gcGo()
    }
    /// 「線に見せる」：見せたい円（今走っている円 → 今まっすぐ歩いている大円 → 数字の大円・小円）を選んで、円を真横から見る角度へ回す
    func gcLineNow() {
        if let g = gcRideRing() {
            if g.isGreat { gcPlaneSet((g.e1, g.e2)) } else { var s = g; s.t = 0; gcSmall = s }
        } else if let p = gcDetect().plane { gcPlaneSet(p) }
        extraR = matrix_identity_double4x4; rot2L = matrix_identity_double3x3
        gcShow = true; gcCoverReset(); gcLastKind = 2; gcShowT0 = gcFade ? HLClock.now() : -1
        let to = gcLineTarget(gcRingNow())
        gcLast = to
        gcTw = (from: [zw, yaw, pitch, roll, viewYaw, viewPitch], to: to, t0: HLClock.now())
        bump()
    }
    /// 面を覚えて、4 つの数字も入れる（回さない）
    func gcPlaneSet(_ p: (a: SIMD4<Double>, b: SIMD4<Double>)) {
        gcPlane = p
        let g = Self.gcParams(p, keepDir: gcOffDir)
        gcAz = g.az; gcEl = g.el; gcOff = g.off; gcOffDir = g.offDir
    }
    /// 円を線に見せる角度：円の平面が 4D の目（回したあとの (0, 0, 0, camW)）を通るように回す。
    ///   w′ ＝ r·v なので、目に写る元の点は camW·r。それが円の平面（c ＋ e1・e2 の広がり）に入るよう r ＝ (c ＋ α e1 ＋ β e2) / camW、α² ＋ β² ＝ camW² − |c|²。
    ///   α・β の選び方（1 つの輪）の中から、今の回し方に近く、3D のカメラが線を横から見られるものを選ぶ（大円なら 真ん中を通る線、小円なら ずれた線）
    func gcLineTarget(_ g: RingS3) -> [Double] {
        let cw: Double = max(1.05, camW / HyperLabRenderer.R), h: Double = simd_length(g.c), k2: Double = cw * cw - h * h   // 目の距離は 半径 1 の超球で測る（絵の超球の半径は R）
        guard k2 > 0 else { return [zw, yaw, pitch, roll, viewYaw, viewPitch] }
        let k: Double = k2.squareRoot()
        let rCur: SIMD4<Double> = gcCurR()
        var best: [Double] = [zw, yaw, pitch, roll, viewYaw, viewPitch], bestS = -Double.infinity
        var cands: [GcCand] = []
        func place(_ x: SIMD4<Double>, _ gg: SIMD4<Double>) -> SIMD3<Double> {
            let v: SIMD4<Double> = rot4(x, gg), s: Double = cw / max(0.05, cw - v.w)
            return SIMD3<Double>(v.x, v.y, v.z) * s
        }
        // まん中で重ねる：4D の目を、円の上でいちばん「上の軸」（w↑ ならアナ）に近い点の真正面に置く。
        //   その点と反対の点（アナを通る円なら アナとカタ）が、線のまん中でピタッと重なる（初期位置で見た時と同じ）。ほかの角度はバリエーションに残す
        var phs: [(ph: Double, bonus: Double)] = (0..<90).map { (Double($0) / 90 * 2 * .pi, 0.0) }
        var eu = SIMD4<Double>(0, 0, 0, 0); eu[gcUp >= 3 ? 3 : max(0, gcUp)] = 1          // ふだん（4）も w
        let pxU: Double = simd_dot(eu, g.e1), pyU: Double = simd_dot(eu, g.e2)
        if pxU * pxU + pyU * pyU > 1e-12 {
            let f0: Double = atan2(pyU, pxU)
            phs += [(f0, 2.0), (f0 + .pi, 1.9)]                                            // 上の軸の点を正面に（反対の点を正面にするのは次点）
        }
        for (ph, bonus) in phs {
            let rr: SIMD4<Double> = g.c + g.e1 * (k * cos(ph)) + g.e2 * (k * sin(ph))
            let r: SIMD4<Double> = simd_normalize(rr)
            for gg in gcSolveAll(r) {
                // 写した線の向き（円の 3 点から、いちばん長い差）
                let P0: SIMD3<Double> = place(g.point(0), gg), P1: SIMD3<Double> = place(g.point(2.1), gg), P2: SIMD3<Double> = place(g.point(4.2), gg)
                var dl: SIMD3<Double> = P1 - P0
                if simd_length(P2 - P0) > simd_length(dl) { dl = P2 - P0 }
                guard simd_length(dl) > 1e-6 else { continue }
                dl = simd_normalize(dl)
                var u1: SIMD3<Double> = simd_cross(dl, SIMD3<Double>(0, 1, 0))
                if simd_length(u1) < 1e-3 { u1 = simd_cross(dl, SIMD3<Double>(1, 0, 0)) }
                u1 = simd_normalize(u1)
                let u2: SIMD3<Double> = simd_cross(dl, u1)
                // カメラは線に垂直な向きの中から（線を横から見る）
                for q in 0..<16 {
                    let fq: Double = Double(q) / 16 * 2 * .pi
                    var n: SIMD3<Double> = u1 * cos(fq) + u2 * sin(fq)
                    if gcBack { n = -n }
                    let vp: Double = asin(max(-1, min(1, n.y))), vy: Double = atan2(n.x, n.z)
                    let up: Double = gcUpScore(gg, n), sc: Double = up + bonus + 0.05 * simd_dot(r, rCur) - (abs(vp) > 1.1 ? 3 + abs(vp) : 0) - (gcBack ? 0 : 0.01 * fq)
                    cands.append((sc, up, r, [gg[0], gg[1], gg[2], gg[3], vy, vp]))
                    if sc > bestS { bestS = sc; best = [gg[0], gg[1], gg[2], gg[3], vy, vp] }
                }
            }
        }
        return gcPickVar(cands, best)
    }
    /// 上にする軸・裏から を変えた時：最後に押した見せ方（大円・小円に見せる／線に見せる）をやり直す
    func gcRedo() {
        if gcLastKind == 2 { gcLineNow() } else if gcLastKind == 1 { gcGo() } else { bump() }
    }
    /// 出発した円が小円なら、金の線をその円に
    func gcSmallFrom(_ r: Renderer) { if let g = r.gcRide, !g.isGreat { var s = g; s.t = 0; gcSmall = s } else { gcSmall = nil } }
    /// 金の線の円（小円で出発していれば その小円、ふだんは大円）
    func gcRingNow() -> RingS3 {
        if let s = gcSmall { return s }
        let pl = gcPlane ?? gcAnaPlane()
        return RingS3(c: .zero, e1: pl.a, e2: pl.b, rho: 1)
    }
    /// 今の円（大円に見せる・線に見せると同じ円）を、さんぽの道にする：大円は出発点から 90° おきの 4 点、小円は 22.5° おきの 16 点、
    ///   最後に ① へ戻る点を足して 1 周（素通りで歩くので、点の間は大円の弧＝円の上をぐるっと回る）。保存はしない（gcSaveRoute）
    func gcRoute() -> CustomRoute {
        let rg = gcRingNow(), great: Bool = rg.isGreat, n: Int = great ? 4 : 16
        let t0: Double = great && gcSmall == nil ? gcStartDeg * .pi / 180 : 0
        var pts: [RoutePoint] = []
        for i in 0...n {
            let t: Double = t0 + Double(i % n) / Double(n) * 2 * .pi
            let p: SIMD4<Double> = simd_normalize(rg.point(t))
            pts.append(RoutePoint(p: [p.x, p.y, p.z, p.w], name: RouteStore.nums[i % n]))
        }
        let name: String = great ? String(format: "大円（方位 %+.0f°・仰角 %+.0f°・アナから %.0f°）", remainder(gcAz, 360), gcEl, gcOff)
                                 : String(format: "小円（大きさ ×%.2f・曲がる向き %.0f°）", rg.rho, circTurn)
        return CustomRoute(name: name, pts: pts, flow: true)
    }
    /// 今の円を、さんぽの道のプリセットとして保存して選ぶ（同じ名前があれば入れかえ）。あとは「歩く」「最初から」・セットでつなぐ のいつもの道
    func gcSaveRoute() {
        let saved = RouteStore.shared.saveAs(gcRoute().name, gcRoute())
        if let r = HyperLabState.walkRendererGet?() { r.pickRoute(saved); r.say?("「\(saved.name)」を道として保存した") }
        bump()
    }
    func gcCoverReset() { gcCover = Array(repeating: -1, count: 240); gcCoverLast = nil }
    /// 大円の上の出発点と 進む向き
    func gcStartPoint() -> (p: SIMD4<Double>, f: SIMD4<Double>) {
        let pl = gcPlane ?? gcAnaPlane(), t: Double = gcStartDeg * .pi / 180
        return (pl.a * cos(t) + pl.b * sin(t), pl.b * cos(t) - pl.a * sin(t))
    }
    /// ここから出発：さんぽを 大円の上の出発点へ置いて、大円にそって自動で走らせる
    func gcTakeOff() {
        guard let r = HyperLabState.walkRendererGet?() else { return }
        let s = gcStartPoint()
        r.takeOff(p: s.p, f: s.f, size: circSize, turn: circTurn); gcSmallFrom(r)
        gcShow = true; gcCoverReset(); gcCand = nil; gcShowT0 = HLClock.now() - 2   // 走り出すので、1 秒見せたら ふわっと消して いつもの予定の道に
        bump()
    }
    /// 座標から出発：入れた座標の点から、方位・仰角の赤道の点へ向かう大円を まっすぐ。その大円を金の線に（見る角度は変えない）
    func gcCoordTakeOff() {
        guard let r = HyperLabState.walkRendererGet?() else { return }
        gcCI.setR(worldR)
        let p = gcCI.point, f = CoordInput.headTo(p, az: gcAz, el: gcEl)
        let P = SIMD4<Double>(p[0], p[1], p[2], p[3]), F = SIMD4<Double>(f[0], f[1], f[2], f[3])
        gcPlane = (P, F); gcStartDeg = 0
        r.takeOff(p: P, f: F, size: circSize, turn: circTurn); gcSmallFrom(r)
        gcShow = true; gcCoverReset(); gcCand = nil; gcShowT0 = HLClock.now() - 2   // 走り出すので、1 秒見せたら ふわっと消して いつもの予定の道に
        bump()
    }
    /// 真ん中から出発：絵の真ん中（手前）に見えている点から、画面の上の向きへ。その大円を金の線にして（見る角度は変えない）、出発点は 0°
    func gcCenterTakeOff() {
        guard let hr = HyperLabRenderer.liveMain, let r = HyperLabState.walkRendererGet?(), let c = hr.centerPoint() else { return }
        gcPlane = (c.p, c.f)
        let g = Self.gcParams((c.p, c.f), keepDir: gcOffDir)
        gcAz = g.az; gcEl = g.el; gcOff = g.off; gcOffDir = g.offDir; gcStartDeg = 0
        r.takeOff(p: c.p, f: c.f, size: circSize, turn: circTurn); gcSmallFrom(r)
        gcShow = true; gcCoverReset(); gcCand = nil; gcShowT0 = HLClock.now() - 2   // 走り出すので、1 秒見せたら ふわっと消して いつもの予定の道に
        bump()
    }
    /// 毎コマ：さんぽが大円の上を進んだら、通った所に時刻を付ける（大円からはずれている間は 付けない。金の線は消さない）
    func gcCoverStep() {
        guard gcShow, let w = walkFrame() else { gcCoverLast = nil; return }
        let ring = gcRingNow(), v: SIMD4<Double> = w.pos
        let key: SIMD4<Double> = ring.e1 + ring.e2 * 2.17 + ring.c * 3.1
        if simd_length(key - gcCoverKey) > 1e-9 { gcCoverReset(); gcCoverKey = key }
        let loc = ring.locate(v)
        guard loc.off < 0.012 else { gcCoverLast = nil; return }
        var t: Double = loc.t; if t < 0 { t += 2 * .pi }
        let now = HLClock.now(), n = gcCover.count
        func mark(_ a: Double) {
            let fr: Double = a / (2 * Double.pi) * Double(n)
            let i: Int = ((Int(fr.rounded(.down)) % n) + n) % n
            if gcCover[i] < 0 { gcCover[i] = now }
        }
        if let t0 = gcCoverLast {
            let d: Double = remainder(t - t0, 2 * .pi)
            if abs(d) < 0.6 {
                let steps: Double = abs(d) / (2 * Double.pi) * Double(n) * 2
                let k: Int = max(1, Int(steps))
                for j in 0...k { let fj: Double = Double(j) / Double(k); mark(t0 + d * fj) }
            }
        }
        mark(t); gcCoverLast = t
    }
    func gcSet(_ v: [Double]) { zw = v[0]; yaw = v[1]; pitch = v[2]; roll = v[3]; viewYaw = v[4]; viewPitch = v[5] }
    /// 毎コマ：大円に見せる角度へ 1.6 秒でなめらかに（どの角度も近い回り方で）
    func gcStep() {
        guard let tw = gcTw else { return }
        let u: Double = min(1, max(0, (HLClock.now() - tw.t0) / 1.6)), e: Double = u * u * (3 - 2 * u)
        var v: [Double] = []
        for k in 0..<6 { let d: Double = remainder(tw.to[k] - tw.from[k], 2 * .pi); v.append(tw.from[k] + d * e) }
        if u >= 1 { gcTw = nil; v = v.map { remainder($0, 2 * .pi) } }   // 着いたら −180°〜180° に戻す（向きは同じ。数字だけが 490° などに積み上がらないように）
        gcSet(v)
        version &+= 1
    }
    @Published var moonInner = true                                   // クレーターの穴から殻の内側を見せる：穴ごしに見える殻を濃く、内側の面（裏を向けた面）はおわんの内側の色に
    @Published var moonEdge = 0                                       // えぐれ（クレーター）の切り口の線：0 なし・1 光る線・2 ネオン・3 ビーズ・4 リボン・5 スペースリボン（殻ごとのふちの輪。いつもの切り口の見た目）
    @Published var moonSect = 1                                       //   えぐれ面の断面（3D でえぐる）：0 光る膜だけ・1 表の殻・2 裏の殻・3 両方。えぐれた球面に、殻が通る所を殻の色の帯で（玉ねぎの輪切り）
    @Published var moonSectGap = true                                 //   断面の帯のすき間を黒く（切：うすいガラス）
    @Published var carveMany = false                                  // えぐりまくる：隕石を落とすたびに、前の穴を残して増やす（最大 carveMax。古い穴から消える）
    var carveList: [[SIMD4<Float>]] = []                              //   残した穴（3D の絵の中。シェーダーの mc と同じ 4 つ組）。覚えておかない（開き直すと 0）
    var carvePinReq = false                                           //   「穴を残す」ボタン：次に描く時に、今のえぐる球を残す
    static let carveMax = 16
    func carveAdd(_ v: [SIMD4<Float>]) {
        carveList.append(v)
        if carveList.count > Self.carveMax { carveList.removeFirst(carveList.count - Self.carveMax) }
        bump()
    }
    @Published var moonCarveGlow = true                               //   えぐった面を光らせる（エネルギーの球のように）
    var moonCarveNow: Bool { moonNow && moonCarve }
    @Published var moonLight = false                                  // 太陽の光で塗る：照らされた所は明るく、影は暗く（本物の月のように明暗で形を見せる）
    @Published var moonHard = 1.0                                     //   くっきり：0 ふつうの球の陰影 〜 1 白と黒にくっきり
    @Published var moonTone = 0.0                                     //   影のトーン：0 影の側は切り取る（いつもの三日月切り）・上げると 影の側を暗く残す
    @Published var moonGray = false                                   //   月の色：殻の虹色をやめて 月の灰色 1 色に
    @Published var moonRef = 0                                        // 太陽の置き方：0 画面に固定（見る人から見た向き。球を回しても光はいつも同じ角度から）・1 物体に固定（x′・y′・z′）
    @Published var moonAz = 0.0                                       // 画面に固定の太陽の向き：横の角度（0 手前・90 右・180 奥・270 左）
    @Published var moonEl = 0.0                                       //   縦の角度（90 上・−90 下）
    static let moonPresets: [(String, Double, Double)] = [("手前", 0, 0), ("奥", 180, 0), ("左", 270, 0), ("右", 90, 0), ("上", 0, 90), ("下", 0, -90)]
    @Published var moonPlay = false                                   // 満ち欠けを自動で進める
    @Published var moonSpeed = 1.0
    @Published var moonShadow = false                                 // 影の太陽：照らされた所を切り取る（残すのは影の側）
    @Published var moonSee = true                                     // 見える側だけ（切ると、照らされた半分ぜんぶ）
    @Published var moonRing = true                                    // つのの輪：2 つの境目が交わる輪を光らせる
    var moonNow: Bool { cutOn && cutKind == 3 }
    @Published var planeAx = 0                                        // 平面の向き（物体に固定）：0 x・1 y・2 z（その軸のプラス側を消す）
    var planeN = SIMD3<Double>(0, 0, 1)                               // 平面の向き（ポリゴンカット）：押した時に手前を向いていた向き（右の超球の座標）
    /// ポリゴンカット（くさび・平面）：今の手前で切り直す（決めるのは右の超球を描く係）
    /// 3D のくさび（cutRef 3）の軸：芯 W-X・W-Y・W-Z は x・y・z 軸のまわり。4D らしい芯（3〜5）の時は y 軸
    var cut3Axis: Int { cutSpine < 3 ? cutSpine : 1 }
    /// 3D のくさびの真ん中の向き（右の 3D）：y 軸のまわりは +z から +x へ、x 軸のまわりは +y から +z へ、z 軸のまわりは +x から +y へ
    static func cut3Dir(_ a: Double, _ k: Int) -> SIMD3<Double> {
        switch k { case 0: return SIMD3(0, cos(a), sin(a)); case 2: return SIMD3(cos(a), sin(a), 0); default: return SIMD3(sin(a), 0, cos(a)) }
    }
    func armPoly() { if cutOn && cutKind <= 1 && cutRef == 2 { polyArm &+= 1 } }
    @Published var cutPos = 0.0                                       // 切り口の位置（−1〜1。平面は半径の何倍か、4D は w′ ＝ cutPos × R）
    @Published var cutSweep = false                                   // 切り口を自動で行ったり来たり
    /// 追いかけ輪切り：輪切りの刃の位置が、歩いている所（彗星）を追いかける。彗星は いつも切り口の球の上にいて、
    ///   刃の軸の向きの極に近づくと球は小さく、軸と直角の所（赤道）では大きくなる
    @Published var cutFollow = false
    @Published var cut4Axis = 3                                       // 4D で切る向き（超平面の法線）：0 x′・1 y′・2 z′・3 w′（見る人の向き。回すと斜めの切断にも）
    private var cutPhase = 0.0
    /// 自動の行ったり来たりの振れ幅：はじ（±1）を少し通りすぎる所まで。位置は ±1 で止めるので、切り口は点になって消え、ひと息（約 1 秒）何もなく、また点から生まれる（前は 0.95 で折り返して消えなかった）
    static let sweepReach = 1.03
    @Published var sweepSpeed = 1.0                                   // 切り口を自動で動かす速さ（1 で 1 往復およそ 14 秒）
    /// 切り口の自動の行ったり来たりを始める・止める。始める時は今の位置から続ける（ぱっと飛ばない）
    func setSweep(_ on: Bool) {
        if on && !cutSweep { cutPhase = asin(max(-1, min(1, cutPos / Self.sweepReach))) }
        cutSweep = on; if on { cutFollow = false }; bump()
    }
    /// 切る向きを変える。切り口だけの時は、球の向きを少し回して、変わらない軸（もう 1 本の見る人の軸と w′）の画面の向きをそのまま保つ
    func setCutAxis(_ k: Int) {
        let o = cut4Axis
        if cutOn && cutKind == 2 && cut4Keep == 0 && o != k && o < 3 && k < 3 {   // w′ と入れかえる時は、残りの 3 本がそのままなので回さない
            var en = SIMD3<Double>(0, 0, 0), eo = SIMD3<Double>(0, 0, 0); en[k] = 1; eo[o] = 1
            sliceQ = simd_normalize(sliceQ * simd_quatd(from: en, to: eo)); slicePend = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)   // 新しく w′ が入る所を、今まで w′ があった向きへ
        }
        cut4Axis = k; bump()
    }
    private var wasSliceOnly = false, wasBassari = false
    /// 切り口だけの球の w′ の向き（＋1 か −1）。切る位置がマイナスの時は、切り口の 3D の向きを外向き（マイナス側）の法線で決めて、
    ///   w′ がマイナス側へのびる（ばっさりで見えていたとおり）。入った時に決めて、切り口だけの間は変えない（行ったり来たりで裏返らない）
    var sliceFlip = 1.0
    var faceFlip = 1.0                                                // ばっさりのレンズで w が＋の半分が見えている側（描く係が毎コマ）。引きはがすと sliceFlip に
    /// 切り口だけに入った時の球の向き：ばっさりからなら切り口の面の向き（faceQ。面の上の軸がそのまま）、ほかからなら回さない向き
    ///   （見る人の軸と同じ。切った軸の所に w′ が入るので、残りの 2 本は超球の画面と同じ向き）
    func noteSliceEntry() {
        let now = cutOn && cutKind == 2 && cut4Keep == 0
        if now && !wasSliceOnly && faceMode == 0 {
            sliceQ = wasBassari ? faceQ : simd_quatd(ix: 0, iy: 0, iz: 0, r: 1); sliceFlip = wasBassari ? faceFlip : cutPos < 0 ? -1 : 1
            slicePend = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1); sliceVel = .zero
        }
        if !now && wasSliceOnly { warpMem = matrix_identity_double3x3; if faceMode != 3 { sliceWarp = matrix_identity_double3x3; warpK = 1 } }   // 切り口だけを出たら ゆがみはおしまい（軸の名前で戻る間は 戻りきってから）
        wasSliceOnly = now; wasBassari = bassariNow
    }
    /// 切り口を少しだけ動かす（一時停止のまま）
    func setFollow(_ on: Bool) { cutFollow = on; if on { cutSweep = false; walk = true }; bump() }
    func stepCut(_ d: Double) { cutSweep = false; cutFollow = false; cutPos = max(-1, min(1, cutPos + d)); bump() }
    // 4D で切った切り口を、本当の球（中身のつまった立体）で描く。殻の所は殻の色の帯、殻と殻のあいだは黒っぽいつやつや
    @Published var cut4Solid = true
    @Published var cutFlat = true                                     // ばっさりの切り口をまっすぐに（x′・y′・z′ で真ん中からずれて切ると、4D の遠近で切り口がレンズのようにふくらむ。殻を刃の向きにすべらせて、横から見て線になるように。殻は丸いまま）
    @Published var cut4Keep = 0                                       // 4D で切った時の見せ方：0 切り口だけ・1 ばっさり（4D の超平面で玉全体をまっぷたつにして、半分を残す）
    @Published var sliceGap = 0                                       // 切り口の殻のすき間：0 黒いつやつや・1 ガラス（すける光の玉）・2 なし（帯だけ。脳が球をおぎなう）・3 宇宙（面を描かず切れ目の輪と粒）・4 ステンド・5 宇宙ステンド・6 ネオン（太い光る管の輪）・7 リボン（宇宙を 2 ％ の厚さの板で切る：うすい帯の輪）・8 ホップ（ホップの輪が刃を貫く虹の点）・9 ビーズ（殻の切り口の輪を くっきりした丸の列で）
    var sliceThick: Double { sliceGapNow == 7 ? 0.02 : 0 }   // 切り口の厚さ（R に対する割合）：宇宙は 0（本物の超平面。殻は輪・線は点）、リボンは 2 ％ のうすい板（殻は帯・線は はしごの段）
    /// リボンを 布の帯で描くか：リボン（7）は どちらのモードでも布の帯。スペースリボン（11）は どちらのモードでも 光るリボン（宇宙モードの姿のまま）
    var ribCloth: Bool { sliceGapNow == 7 && sliceGap != 11 }
    @Published var sliceSpin = true                                   // くるくる：切り口の球がゆっくり回り続ける
    @Published var sliceInside = false                                // 中から見る（断面プラネタリウム）：切り口だけの球の真ん中にカメラを置いて、内がわを見回す
    var sliceInK = 0.0                                                // 外 0 → 中 1（1.4 秒で すーっと入る・出る）
    var sliceQ = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)                // 切り口の球の向き（右の 3D の座標。はじめは軸にそろう）
    var slicePend = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)             // まだ球に足していない回し（画面の向きで。右・上・手前）。描く係がカメラの向きで sliceQ へ
    var sliceVel = SIMD2<Double>(0, 0), sliceDragT = 0.0, sliceHeld = false   // 手をはなした時の勢い（ラジアン／秒）
    /// 切り口の球を画面の向きで回す：dx は上の軸のまわり（右へ）、dy は右の軸のまわり（下へ）
    func sliceTurn(_ dx: Double, _ dy: Double) {
        let a = simd_quatd(angle: dx, axis: SIMD3<Double>(0, 1, 0)), b = simd_quatd(angle: dy, axis: SIMD3<Double>(1, 0, 0))
        slicePend = simd_normalize(a * b * slicePend)
    }
    /// ドラッグ（右の画面）：つまんだ球が指に付いてくる。勢いもおぼえる
    func sliceDrag(_ dx: Double, _ dy: Double) {
        let now = CACurrentMediaTime(), dt = max(1.0 / 240, now - sliceDragT)
        let s = sliceInK > 0.5 ? -0.45 : 1.0                              // 中から見ている時：向こうの壁（空）が指に付いてくる向きに。画角が広いぶん ゆっくり
        sliceTurn(dx * s, dy * s)
        sliceVel = now - sliceDragT < 0.1 ? sliceVel * 0.5 + SIMD2(dx, dy) * s / dt * 0.5 : .zero
        sliceDragT = now; sliceHeld = true; version &+= 1
    }
    func sliceRelease() {
        guard sliceHeld else { return }
        sliceHeld = false
        if CACurrentMediaTime() - sliceDragT > 0.12 { sliceVel = .zero }    // 止めてからはなした
        let l = simd_length(sliceVel); if l > 8 { sliceVel *= 8 / l }
    }
    var sliceSolidNow: Bool { cutOn && cutKind == 2 && cut4Keep == 0 && cut4Solid }
    // ---- ばっさりの切り口を引きはなす：切り口の面をつまんで外へ引き出す。はなすと、切り口だけ（くるくる回せる球）へなめらかに変わる ----
    var bassariNow: Bool { cutOn && cutKind == 2 && cut4Keep == 1 }
    static var faceHit: [CGPoint]? = nil                              // 右の画面の上の切り口の面の輪郭（凸包・0〜1 の割合）。描く係が毎コマ
    var faceGrab = false                                              // 切り口の面をつまんでいる
    var faceDrag = CGSize.zero                                        // 面をずらしている量（画面の画素）
    var faceDrag0 = CGSize.zero                                       // はなした時のずれ（ここから戻す・切り口だけへ変わる）
    var faceMorph = 0.0                                               // 0 ばっさりの切り口の形 → 1 切り口だけの球（真ん中・殻は消える）
    var sliceWarp = matrix_identity_double3x3                          // 切り口だけの球のゆがみ（⇧ を押しながら引きはがした時の断面の形のまま。球の向き sliceQ の前にかける。切り口の 3D の座標で）
    var faceW = matrix_identity_double3x3                              // ばっさりの面の形（切り口の 3D → 画面のうち、向き faceQ をのぞいた所）。描く係が毎コマ
    var unwarpFrom = matrix_identity_double3x3, unwarpTo = matrix_identity_double3x3, unwarpT = 1.0   // ⇧ クリック：切り口だけの球の形を 行き来する途中（0 → 1）
    var warpK = 1.0, warpKFrom = 1.0, warpKTo = 1.0                     // 切り口だけの球の丸さ（0 断面の形のまま … 1 丸）。リボンの幅もこれで（つぶれた形はばっさりと同じ細さ）
    var warpMem = matrix_identity_double3x3                            // ⇧ で引きはがした時の断面の形（⇧ クリックで 丸 ↔ この形）。切り口だけを出たら忘れる
    /// ⇧ クリック：切り口だけのまま、断面の形 ↔ 丸い球 を行き来する（0.45 秒で）。軸もいっしょに
    func unwarpSlice() {
        guard cutOn && cutKind == 2 && cut4Keep == 0 && faceMode == 0 else { return }
        func ident(_ a: simd_double3x3) -> Bool { !(0..<3).contains(where: { c in (0..<3).contains { abs(a[c][$0] - (c == $0 ? 1 : 0)) > 1e-9 } }) }
        let goal = unwarpT < 1 ? unwarpTo : sliceWarp                  // 動いている途中に押したら、向かう先を見て決める
        if !ident(goal) { unwarpTo = matrix_identity_double3x3 } else if !ident(warpMem) { unwarpTo = warpMem } else { return }
        unwarpFrom = sliceWarp; unwarpT = 0; warpKFrom = warpK; warpKTo = ident(unwarpTo) ? 1 : 0; bump()
    }
    static var cursorOnRight = false                                  // マウスのカーソルが右の超球の上にある（⇧ は右の操作：引きはがす・⇧ クリック）
    var faceKeep = false                                              // ⇧ で引きはがした：球にせず、断面の形のまま切り口だけへ
    /// 引きはがす・戻る間の 球の形のゆがみ（⇧ で引きはがす間は 断面の形、ゆがんだ切り口だけから戻る間は そのゆがみ）
    var faceWarpNow: simd_double3x3 { faceMode == 1 && faceKeep ? faceW : faceMode == 3 ? sliceWarp : matrix_identity_double3x3 }
    var faceMode = 0, faceT = 0.0                                     // 0 なし・1 切り口だけへ変わる途中・2 元へ戻る途中・3 切り口だけからばっさりへ戻る途中
    var faceBackQ = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)             // ばっさりへ戻り始めた時の切り口の球の向き（ここから断面の向きへ回しながら戻す）
    static var sliceAxisHit: [Int: CGPoint] = [:]                     // 切り口だけの軸の名前の画面の場所（0〜1 の割合。押すとその軸で切ったばっさりへ）
    static var sliceCenterHit: CGPoint? = nil                         // 切り口だけの真ん中（つぶれた軸の名前・点）の画面の場所（押すと元のばっさりへ戻る）
    /// 切り口だけの軸の名前を押した：球が断面の場所・形へ動きながら戻り、殻が現れて、ばっさりに（引きはなすの逆）
    func sliceBack() {
        guard cutOn && cutKind == 2 && cut4Keep == 0 && faceMode == 0 else { return }
        faceBackQ = sliceQ; sliceVel = .zero
        cut4Keep = 1; faceMode = 3; faceT = 0; faceMorph = 1; faceDrag = .zero; faceDrag0 = .zero
        Self.sliceAxisHit = [:]; Self.sliceCenterHit = nil; bump()
    }
    /// 切り口だけの軸の名前 k を押した：その向き（x → x′・w → w′）で切り直したばっさりへ、回しながら戻る
    func sliceTo(_ k: Int) {
        guard cutOn && cutKind == 2 && cut4Keep == 0 && faceMode == 0, (0...3).contains(k) else { return }
        cut4Axis = k; sliceBack()
    }
    var faceQ = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)                 // 切り口だけの球の向き（今の切り口の面の向きにそろえる。描く係が求める）
    /// 右の画面のこの点（画素）が切り口の面の上か
    func faceHitAt(_ p: CGPoint) -> Bool {
        guard let h = Self.faceHit, h.count >= 3, faceMode == 0 else { return false }
        let sz = Self.rightViewSize; guard sz.width > 1 && sz.height > 1 else { return false }
        let H: [CGPoint] = h.map { CGPoint(x: $0.x * sz.width, y: $0.y * sz.height) }   // 画素で比べる
        var pos = false, neg = false                                    // 輪郭の内側（どの辺に対しても同じ側）
        for i in H.indices {
            let a = H[i], b = H[(i + 1) % H.count], c = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
            if c > 0 { pos = true } else if c < 0 { neg = true }
        }
        if !(pos && neg) { return true }
        // 面が ほぼ真横を向いて 細い帯に見えている時：つかめる幅が faceGrabMin 画素より細い分だけ、輪郭の外側にも つかめる所を足す
        //   （広く見えている面は 今まで通り 内側だけ）
        var wid = CGFloat.infinity                                      // 輪郭の いちばん細い向きの幅
        for i in H.indices {
            let a = H[i], b = H[(i + 1) % H.count], l = hypot(b.x - a.x, b.y - a.y); if l < 1e-6 { continue }
            var far: CGFloat = 0
            for q in H { far = max(far, abs((b.x - a.x) * (q.y - a.y) - (b.y - a.y) * (q.x - a.x)) / l) }
            wid = min(wid, far)
        }
        let slack: CGFloat = (Self.faceGrabMin - wid) / 2; guard slack > 0 else { return false }
        for i in H.indices {                                            // 輪郭までの近さ
            let a = H[i], b = H[(i + 1) % H.count], dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy
            let t: CGFloat = l2 < 1e-9 ? 0 : max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2))
            if hypot(p.x - (a.x + dx * t), p.y - (a.y + dy * t)) <= slack { return true }
        }
        return false
    }
    static let faceGrabMin: CGFloat = 64                              // 切り口の面の つかめる幅の下限（画素）
    func faceDragTo(_ t: CGSize) { faceGrab = true; faceDrag = t; faceMorph = 0; version &+= 1 }
    /// はなした：十分に引き出していたら切り口だけへ変わる。少しだけなら元へ戻る
    func faceRelease(keep: Bool = false) {
        guard faceGrab else { return }
        faceGrab = false; faceDrag0 = faceDrag; faceT = 0
        faceMode = hypot(faceDrag.width, faceDrag.height) > 40 ? 1 : 2; faceKeep = keep && faceMode == 1; version &+= 1
    }
    func tickFace(_ dt: Double) {
        guard faceMode != 0 else { return }
        if !bassariNow { faceMode = 0; faceMorph = 0; faceDrag = .zero; faceKeep = false; return }
        faceT = min(1, faceT + dt / (faceMode == 2 ? 0.35 : 1.3))
        let k = faceT * faceT * (3 - 2 * faceT)
        faceDrag = CGSize(width: faceDrag0.width * (1 - k), height: faceDrag0.height * (1 - k))
        if faceMode == 1 { faceMorph = k }
        if faceMode == 3 { faceMorph = 1 - k }                           // ばっさりへ戻る：球から断面の形へ
        if faceT >= 1 {
            if faceMode == 1 {                                            // 切り口だけへ：今の面の向きのまま、くるくる回せる球に
                sliceQ = faceQ; slicePend = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1); sliceVel = .zero
                cut4Solid = true; cut4Keep = 0; bump()
                sliceWarp = faceKeep ? faceW : matrix_identity_double3x3; warpMem = faceW; warpK = faceKeep ? 0 : 1   // ⇧：断面の形のまま（軸もいっしょにゆがむ）。⇧ なしでも 断面の形を覚えて、⇧ クリックで行き来できる
            }
            if faceMode == 3 { sliceWarp = matrix_identity_double3x3; warpK = 1 }   // ばっさりへ戻った
            faceMode = 0; faceMorph = 0; faceDrag = .zero; faceKeep = false
        }
        version &+= 1
    }
    /// 書き出しの再生中：切り口の見え方は記録のとおりに当てはめるので、自分では進めない（引きはがし・くるくる・分ける・自動の往復）
    var cutReplay = false
    static let cutLookN = 52
    /// 切り口の見え方をまるごと（記録が 1 コマずつ覚えて、書き出しが当てはめる）。
    ///   0…11 は切りかわる物（切る・切り方・切り口だけ／ばっさり・向き・すき間・引きはがしの段階）、12…20 は数、21…32 は向き 3 つ、33…50 は形 2 つ
    var cutLook: [Double] {
        func q(_ x: simd_quatd) -> [Double] { [x.imag.x, x.imag.y, x.imag.z, x.real] }
        func m(_ x: simd_double3x3) -> [Double] { [x[0].x, x[0].y, x[0].z, x[1].x, x[1].y, x[1].z, x[2].x, x[2].y, x[2].z] }
        let a: [Double] = [cutOn ? 1 : 0, Double(cutKind), Double(cut4Keep), Double(cut4Axis), cut4Solid ? 1 : 0, Double(sliceGap), cutFlat ? 1 : 0, Double(cutRef), Double(cutSpine), cutSplit ? 1 : 0, Double(faceMode), faceKeep ? 1 : 0]
        let b: [Double] = [cutAngDeg, cutWDeg, pullNow, faceMorph, Double(faceDrag.width), Double(faceDrag.height), warpK, sliceFlip, faceFlip]
        return a + b + q(sliceQ) + q(faceQ) + q(faceBackQ) + m(sliceWarp) + m(faceW) + [sliceInK]   // 51：中から見る（0 外 … 1 中）
    }
    /// 記録した見え方を当てはめる（a と b の間の k の所）。切りかわる物が a と b でちがう時は、間を作らずに a のまま
    func setCutLook(_ a: [Double], _ b0: [Double], _ k0: Double) {
        guard a.count >= Self.cutLookN else { return }
        let same = b0.count >= Self.cutLookN && (0..<12).allSatisfy { a[$0] == b0[$0] } && a[19] == b0[19] && a[20] == b0[20]
        let b = same ? b0 : a, k = same ? k0 : 0
        func L(_ i: Int) -> Double { a[i] + (b[i] - a[i]) * k }
        func Q(_ i: Int) -> simd_quatd {
            let x = simd_quatd(ix: a[i], iy: a[i + 1], iz: a[i + 2], r: a[i + 3]), y = simd_quatd(ix: b[i], iy: b[i + 1], iz: b[i + 2], r: b[i + 3])
            return simd_length(x.vector) > 1e-9 && simd_length(y.vector) > 1e-9 ? simd_slerp(simd_normalize(x), simd_normalize(y), k) : simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
        }
        func M(_ i: Int) -> simd_double3x3 { simd_double3x3(columns: (SIMD3(L(i), L(i + 1), L(i + 2)), SIMD3(L(i + 3), L(i + 4), L(i + 5)), SIMD3(L(i + 6), L(i + 7), L(i + 8)))) }
        func setB(_ p: ReferenceWritableKeyPath<HyperLabState, Bool>, _ v: Bool) { if self[keyPath: p] != v { self[keyPath: p] = v } }
        func setI(_ p: ReferenceWritableKeyPath<HyperLabState, Int>, _ v: Int) { if self[keyPath: p] != v { self[keyPath: p] = v } }
        setB(\.cutOn, a[0] > 0.5); setI(\.cutKind, Int(a[1])); setI(\.cut4Keep, Int(a[2])); setI(\.cut4Axis, Int(a[3])); setB(\.cut4Solid, a[4] > 0.5); setI(\.sliceGap, Int(a[5]))
        setB(\.cutFlat, a[6] > 0.5); setI(\.cutRef, Int(a[7])); setI(\.cutSpine, Int(a[8])); setB(\.cutSplit, a[9] > 0.5)
        faceMode = Int(a[10]); faceKeep = a[11] > 0.5
        let ang = L(12), wd = L(13); if cutAngDeg != ang { cutAngDeg = ang }; if cutWDeg != wd { cutWDeg = wd }
        pullNow = L(14); faceMorph = L(15); faceDrag = CGSize(width: L(16), height: L(17)); warpK = L(18); sliceFlip = a[19]; faceFlip = a[20]
        sliceQ = Q(21); faceQ = Q(25); faceBackQ = Q(29); sliceWarp = M(33); faceW = M(42); sliceInK = L(51)
        slicePend = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1); sliceVel = .zero; sliceHeld = false; faceGrab = false; unwarpT = 1
    }
    /// 切り口を自動で動かす・切り口の球を回す（左の画面が毎コマ呼ぶ）
    func tickCut(_ dt: Double) {
        if cutReplay { return }
        let inTgt = sliceInside && sliceSolidNow ? 1.0 : 0.0             // 中から見る：すーっと入る・出る
        if sliceInK != inTgt { sliceInK = inTgt > sliceInK ? min(inTgt, sliceInK + dt / 1.4) : max(inTgt, sliceInK - dt / 1.4); version &+= 1 }
        let tgt = cutOn && cutSplit ? cutPull : 0                        // 分ける・もどす：1.1 秒で、ゆっくり始まってゆっくり止まる
        if tgt != pullTo { pullFrom = pullNow; pullTo = tgt; pullT = 0 }
        if pullT < 1 {
            pullT = min(1, pullT + dt / 1.1); let k = pullT * pullT * (3 - 2 * pullT)
            pullNow = pullFrom + (pullTo - pullFrom) * k; version &+= 1
        }
        if sliceSolidNow && !sliceHeld {
            sliceVel *= exp(-dt * 0.45)                                   // 勢いはゆっくり弱まる
            let w = sliceVel + (sliceSpin ? SIMD2(0.32, 0.11) : .zero)
            if simd_length(w) > 1e-4 { sliceTurn(w.x * dt, w.y * dt); version &+= 1 }
        }
        if unwarpT < 1 {
            unwarpT = min(1, unwarpT + dt / 0.45); let k = 1 - pow(1 - unwarpT, 3)   // さっと動き出して、やわらかく止まる
            sliceWarp = unwarpFrom * (1 - k) + unwarpTo * k; warpK = warpKFrom + (warpKTo - warpKFrom) * k; version &+= 1
            if !(cutOn && cutKind == 2 && cut4Keep == 0) && faceMode != 3 { unwarpT = 1; sliceWarp = matrix_identity_double3x3; warpK = 1 }
        }
        tickFace(dt)
        noteSliceEntry()
        if moonNow && moonPlay { moonPhase = (moonPhase + dt * 24 * moonSpeed).truncatingRemainder(dividingBy: 360); version &+= 1 }   // 1 周 15 秒（×1）
        guard cutOn && cutSweep && (cutKind == 1 || cutKind == 2) else { return }
        cutPhase += dt * 0.45 * sweepSpeed; cutPos = max(-1, min(1, sin(cutPhase) * Self.sweepReach)); version &+= 1
    }
    @Published var gloss = 1.0                                        // 光沢（照り返しライト・映り込み）の強さ。0 で今までの見た目
    @Published var glare = true                                       // グレア（色を深く・ふちが白く光る・斜めの映り込みの帯）
    /// 1 秒あたりのコマ数の表示（左の画面で数える。1 秒ごと）。パネル全体を描き直さないよう、表示だけの小さな部品（HLStats）が見る
    let stats = HLStats()
    let live = HLLive()
    @Published var adaptive = true                                    // 止まっている間はコマ数を落とす（ProMotion のように。動かすとすぐ最高に戻す）
    @Published var walk = true                                        // 球面さんぽで歩いた跡と今いる所を描く（お遊び）
    @Published var axes = true                                        // 座標の矢印（左は x・y・z、右は x・y・z・w）
    @Published var axPlus = false                                     // 座標軸はプラスの向きだけ
    @Published var axThin = true                                      // 座標軸を細い線（平たい矢じり）で。切ると立体の矢印
    @Published var marksOn = true                                     // 球面さんぽの目印（通った目印＝チェックポイントは塗りつぶしと ✓）
    @Published var polesMode = 1                                      // 8 つの極：0 出さない・1 通ると出てくる・2 いつも出す（通った極は ✓）
    // 宇宙モード（球面さんぽの宇宙の景色）：さんぽと同じ 12000 個の星を超球に、背景は宇宙、網目は光る線。0 さんぽと同じ・1 入・2 切
    @Published var spaceMode = 0
    /// ダイブは必ず宇宙：ダイブ画面（寄った右の画面・左下のダイブ画面）と、ダイブ中の地図（自分地図・下の地図）は、上の宇宙の設定が切でも 宇宙モードで描く
    @Published var diveSpace = false
    @Published var diveSpaceMap = true                               // ダイブは必ず宇宙の小さな選択：ダイブ中の地図（自分地図・下の地図）も宇宙モードで
    @Published var sanpoStars = false                                 // ダイブに、さんぽの画面と同じ星（自分の目から見た空。遠回りの像も）を描く（実験）
    @Published var sanpoTrue = false                                  // さんぽと同じ星を正確な位置に（実験）：手前の星は殻より手前に（通った殻の数だけガラスで暗く）
    @Published var sanpoMilky = true                                  // さんぽと同じ星に、天の川の淡い光も（星雲は重いので入れない）
    @Published var sanpoStarLum = 0.45                                // さんぽと同じ星の明るさ（さんぽの画面の何倍か。そのままだとまぶしいので控えめ）
    @Published var starsPct = 100.0                                   // 星の数（重い時は間引く）
    var spaceNow = false                                              // 今、宇宙モードか（描く側が毎コマ決める）
    // 球層の数をさんぽと連動（入れると、さんぽで増減したらこっちへ、こっちで増減したらさんぽへ。さんぽは 3〜21 なので、その間で）
    @Published var layersLink = false
    // さんぽの景色の画面（今いる所から見た S³。さんぽの窓と同じ景色を、描くだけ）。並び：order の順に［左上・左下・右］へ（0 3D の球・1 さんぽの景色・2 4D の超球）
    @Published var walkView = true
    @Published var lowView = 0                                        // ダイブしていない間の画面：0 さんぽの景色・1 景色の場所にダイブ画面・2 両方（上にダイブ画面、下にさんぽの景色）
    @Published var lightGhost = false                                 // 光のゴースト：左の球に、カタ極から広がる光の輪と、思い込みの板の上のゴースト
    @Published var lightWrap = false                                  // 光の回り込み：アナ極・カタ極の近くで、光が超球を回って自分へ届く道を見せる
    @Published var lowFirst = false                                   // ダイブしていない間、さんぽの景色の場所に一人称のダイブ画面を出す
    var lowFirstNow: Bool { lowFirst && walkView && !diveOn && diveT == 0 }
    @Published var mainBarOn = true                                   // 窓の上のメインメニューを出す
    @Published var lowSwap = false                                    // 両方の時に上下を入れかえる（上にさんぽの景色、下にダイブ画面）
    var lowDiveNow: Bool { lowView == 1 && walkView && !diveOn && diveT == 0 }
    var lowBothNow: Bool { lowView == 2 && walkView && !diveOn && diveT == 0 }
    // 左の窓の中身と、左の窓を黒くおおう濃さ
    var paneDive = false, paneCover = 0.0
    private var paneStep = 0, paneT = 0.0
    var paneSwapT = 0.0, paneDrawn = false
    // シースルー：変形の間、左の窓に右の絵の続きを暗く透かす。paneSee 出している、paneSeeB 明るさ、paneSeeA 重ねる濃さ
    @Published var seeThrough = true
    var paneSee = false, paneSeeB = 0.0, paneSeeA = 0.0
    static let seeBright = 0.4
    var paneBusy: Bool { paneStep != 0 }
    static var paneBusyNow = false                                    // さんぽの景色の窓から見る paneBusy（窓は st を持たない）
    /// その場所（0 左上・1 左下・2 右）に、ダイブ中か（dive）で出す画面の番号（HyperLab の slot と同じ決め方）
    func paneKey(_ k: Int, dive: Bool) -> Int {
        let first = lowFirst && walkView && !dive, wipe = lowView == 1 && walkView && !dive, both = lowView == 2 && walkView && !dive, m2 = map2 && dive
        switch k {
        case 0: return both ? (lowSwap ? 7 : 6) : diveOverview && dive ? 3 : 0
        case 1: return m2 ? 4 : wipe ? 5 : both && lowSwap ? 6 : first ? 7 : 1
        default: return 2
        }
    }
    /// 左の窓を黒くする間（ボタンを押した瞬間から。毎コマの進みを待たない）
    var paneBlack: Bool { (paneStep >= 1 && paneStep <= 3) || (paneStep == 0 && paneDue) }
    /// 左の窓を入れかえる番が来た（ズームを始める・ぱっと切りかえた。ズームのスライダーを手で動かしている間は、そのまま）
    private var paneDue: Bool { !diveManual && (diveT != (diveOn ? 1 : 0) || (diveOn || diveT > 0) != paneDive) }
    static let paneOut = 0.12, paneIn = 0.15, seeOut = 0.3            // 黒くする・出す（どちらもすばやく）・シースルーから地図へ入れかえる
    static var paneFreezeNow = false
    static var paneShownN = 0, paneWipeDrawn = false                   // 見せた窓の数（入れかえで新しく見せた窓があるか）・景色の窓が出せる
    private var paneShownAt = 0
    var paneFirst: Bool { lowFirst && walkView && !paneDive }
    var paneWipe: Bool { lowView == 1 && walkView && !paneDive }
    var paneBoth: Bool { lowView == 2 && walkView && !paneDive }
    var paneMap2: Bool { map2 && paneDive }
    // アニメーションなしの切りかえ：右の画面を前の絵からリゾルブする（左の窓は黒を通って入れかわる）
    var resolveArmed = false, resolveT = -9.0, resolveDur = 0.7      // 覚えた絵を重ねて消す長さ（動画の切りかえ 0.7 秒・ダイブの入りで断面を消す 0.45 秒）
    /// ダイブのカメラの計算が見るズーム：ダイブ画面を別に出している間は、寄り切っているのと同じ
    var diveLive: Double { lowDiveNow || lowBothNow || lowFirstNow || exWipeNow ? 1 : diveT }
    var exWipeNow = false                                             // 決まった道から作る書き出しで、ダイブ画面を出している（カメラは書き出しの中で動かす）
    /// 超球の窓のショートカットキー（押した文字を渡す。使ったら true）
    static var hyperKey: ((String) -> Bool)? = nil
    @Published var shellMode = 0                                     // 球層の色：0 レインボー（w の 1 方向）・1 4 方向レインボー（x・y・z・w に重ねる）・2 軸の色・3 さんぽと同じ
    /// 今の球層の色（さんぽと同じ の時は、さんぽの設定から）
    var shellModeNow: Int {
        guard shellMode == 3 else { return shellMode }
        guard let s = HyperLabState.walkRendererGet?()?.set else { return 0 }
        return s.shAxis ? 2 : s.rainbow4 ? 1 : 0
    }
    @Published var padOn = false                                      // 画面のゲームパッド（さんぽと同じ。コントローラーと同じ働き）
    /// 右のパネルを景色の上に透かして重ねている時の幅（ポイント。軸の文字をその下へもぐらせないため）
    var seeTrailW: CGFloat { sideUI && sideSee && !panelHidden ? HyperLabView.sideW * CGFloat(uiScale) : 0 }
    @Published var muteAll = false { didSet { HyperSound.shared.muted = muteAll } }   // 下の帯のスピーカー：すべての音を消す
    @Published var panelHidden = false                                // パネルを隠す（画面いっぱいに超球と景色だけ）
    @Published var mixOn = true                                       // 色の配合の札（なめらかの時、右の画面の右下。自分のいる所の x²・y²・z²・w² を 4 色の割合で）
    @Published var coordOn = true                                     // 走行中の座標（右の画面の左上。x・y・z・w・アナ極からの角度・近い極・速さ）
    @Published var poleEN = false                                     // 英語モード：極の名前を英語（セリフ体で小さく）
    @Published var starDepth = 0.0                                    // 星の遠近（引きの絵）：超球の向こう側の遠い星ほど透明に・ぼかす（0 で今まで通り）
    @Published var soundOn = false                                    // 音：彗星が走る「シューッ」（速さ・ズームに合わせて）と、チェックポイントの「チリン」
    @Published var soundSpatial = true                                // 空間オーディオ：彗星のいる方向から聞こえる（ヘッドホンで上下・前後も）
    @Published var soundPlace = 0.7                                   // 場所の音の強さ（w の高さの音色。0 なし）
    @Published var passOn = true                                      // 極の通過のテロップ
    @Published var noteOn = true                                      // 赤玉・紫玉の解説のテロップ
    @Published var soundLayer = false                                 // 球層を横切る音
    @Published var soundBass = 1.0                                    // 低音の倍率（1 が元のまま）
    @Published var soundRough = 1.0                                   // ガラララッの荒さ（0 なし）
    @Published var soundRail = 1.0                                    // 線路の音：光の矢印を通るたびの、かすかな「カタン」（0 なし）
    @Published var soundSong = 0.0                                    // 渦の歌：流体の渦を波形にした音（0 なし）
    @Published var soundWind = 1.0                                    // 風の音の大きさ（プープーの機械音は別）
    @Published var soundRush = 1.0                                    // 直線の加速：まっすぐ走るほど音が伸びていく強さ（0 なし）
    @Published var soundPhones = false                                // ヘッドホン用：低音に隠れないようにガラララッを調整する
    @Published var soundVol = 0.7                                     // 音の大きさ
    @Published var soundFar = true                                    // ダイブの外でも、彗星の走る音を小さく鳴らす
    @Published var airOn = true                                       // 空気あり：彗星のまわりの空気をナビエ・ストークス方程式で解いて、音とカメラの揺れを動かす
    @Published var coaster = true                                     // ジェットコースター：アナ極が高く、カタ極が低い。下りで速く、上りで遅く（道の形はそのまま）
    var airLift = 0.0, coastG = 0.0, meterM = 1.0                     // 空気の揚力（渦でゆれる）・加速の強さ（＋で加速）・速さの倍率（平均が 1）
    @Published var dopplerOn = true                                   // 極のドップラー：近づくと高く、通り過ぎると低い音。カタ星は後ろから追い抜く（エンタメ）
    @Published var dopK = 0.9                                         // 極の音の大きさ
    var flyA = 0.0, flySide = 0.0                                     // 極の音の強さ・左右（空気を乱す）
    @Published var meriK = 0.7                                        // メリハリ：直線で速く、カーブで遅く（0 で一定の速さ）。設定の速さは全体の平均
    @Published var topK = 1.6                                         // 直線の上限（平均の何倍まで）
    @Published var meterOn = true                                     // 速度メーター（右の画面の下）
    @Published var meterVideo = true                                  // 速度メーターを動画にも入れる
    @Published var feelK = 1.6                                        // 勢いの強さ：本当の速さはそのまま、音・尾・揺れ・彗星の派手さだけ何倍の速さに見せるか（1 で本当の速さのまま）
    @Published var soundFarK = 0.2                                    // ダイブの外の大きさ（ダイブの音に対して）
    @Published var uiScale = 1.0                                      // パネルと隅の表示の大きさ（⌘＋・⌘−・⌘0。0.75〜2）
    @Published var lapClear = true                                    // 1 周（目印を全部通る）したら歩いた跡も消す
    @Published var show3D = true                                      // 左の 3D の球を出す（切ると、さんぽの景色と 4D の超球だけ）
    @Published var clearAhead = true                                  // 前方の跡を消す：同じ道をまた通る時、彗星（今いる所）の前の古い跡を一時的に薄くする
    @Published var trailW = 0.6                                       // 歩いた跡の太さ（倍率。1 が前の太さ）
    @Published var trailCol = 0                                       // 歩いた跡の色：0 桃色（古い所）→ 白（新しい所）・1 白い光・2 軸の色（いちばん近い軸の色）
    @Published var depth4On = false                                   // 4D の遠近（見る人の 4 次元の視線 w′ に沿って奥ほど）を入れる
    @Published var depth4 = 3                                         // 4D の遠近の種類：1 かすみ・2 ぼかし・3 両方
    @Published var symGlow = true                                     // 極・目印を光る星で描く（白い光に極の色がほんのり・十字のきらめき）。切ると前の丸と輪
    @Published var depth4K = 0.7                                      // 4D の遠近の強さ
    @Published var diveSpin = 0                                       // ダイブの回り方：0 ふつう・1 くるくる（入る間に 4 次元をもう 1 周）・2 ぐるぐる（2 周）
    @Published var diveThird = false                                  // ダイブの行き先：false 一人称（自分の目＝さんぽの景色へ）・true 三人称（斜め後ろから自分＝彗星を追う）
    @Published var chaseDist = 0.5                                    // 三人称：後ろへの距離（3D の画面の長さ）
    @Published var chasePitch = 25.0                                  // 三人称：上から見下ろす角度（°）
    @Published var chaseYaw = 20.0                                    // 三人称：斜めの角度（°、＋で右うしろ）
    @Published var ovCursor = -1                                      // 全体像の今いる所の印：−1 ふつうと同じ・0 さんぽ・1 彗星・2 線の彗星・3 巨大彗星・4 大彗星
    @Published var diveOverview = false                               // ダイブ中は 3D の球の場所に、外から見た超球の全体像を出す（ダイブしながら全体も分かる）
    @Published var camShow = false                                    // ショーカメラ（オートカメラの仲間）：カーブは真後ろの低い所から、まっすぐな所はいろいろな角度へ切りかえて見せる
    var showDist = 1.0                                                // ショーカメラのカメラの距離の倍率（ゆっくり追う）
    var showFrame = SIMD2<Double>(0, 0)                               // ショーカメラの、彗星を画面に置く場所（ゆっくり追う）
    var showRoll = 0.0                                                // ショーカメラの傾き（斜めに構えて迫力を出す。ゆっくり追う）
    @Published var autoCam = true                                     // オートカメラ（ズームの三人称）：ゆっくり周りを漂い、曲がる時は外側へ回り込む（よく見える角度へ）
    @Published var splitX = 0.5                                       // 画面の仕切り：左の列の幅（窓の幅に対して）
    let splitA = HLSplitAnim()
    let paneVis = HLPaneVis()                                         // ダイブの出入りの知らせ（窓の並びだけ描き直す。パネル全体の objectWillChange は 1 回約 40 ms）
    var ovDragYaw = 0.0, ovDragPitch = 0.0, ovDragging = false, ovDragT = 0.0   // 下の地図を手で回した分（離すと、少し待って元へ戻る）
    /// 自分地図を手で少し回した分（3D の見る向きだけ。4D の向き＝地図の中身は変えない）。自分が玉のまん中（奥）にいるのを確かめるため。
    ///   離すと 0.5 秒待って、ゆっくり元（真正面）へ戻る。naviLive：自分地図が出ている間（地図の窓のドラッグが これを回す）
    var naviDragYaw = 0.0, naviDragPitch = 0.0, naviDragging = false, naviDragT = 0.0, naviLive = false
    func naviDragBy(_ dx: Double, _ dy: Double) {
        naviDragging = true
        naviDragYaw = max(-1.4, min(1.4, naviDragYaw - dx * 0.008)); naviDragPitch = max(-1.2, min(1.2, naviDragPitch + dy * 0.008))
    }
    func naviDragStep(_ dt: Double, _ now: Double) {
        guard !naviDragging, now - naviDragT > 0.5, naviDragYaw != 0 || naviDragPitch != 0 else { return }
        let k = 1 - exp(-dt * 1.2); naviDragYaw -= naviDragYaw * k; naviDragPitch -= naviDragPitch * k
        if abs(naviDragYaw) < 1e-4 && abs(naviDragPitch) < 1e-4 { naviDragYaw = 0; naviDragPitch = 0 }
    }
    var wBallD = 9.0, wBallOut = false                                // アナ・カタの極までの角度（ラジアン、遠い時は 9）と、遠ざかっている（通過した）か。走る間の自動が見る
    var splitK = 0.0, splitP = 0.0                                    // 交差で仕切りを下げる量（0〜1）とその進み
    /// 左の列の上の窓の高さ（割合）。navi：自分地図のいる所
    ///   0 左上：仕切りは上からの割合。交差で下がる
    ///   1 左下：上下さかさま（仕切りは下からの割合。左上にいる時と同じ大きさで見える）。交差で上がる
    ///   2 右など：仕切りは上からの割合のまま、動かさない
    func splitAt(_ k: Double, navi: Int = 0) -> Double {
        switch navi {
        case 1: return 1 - max(splitYNow, min(0.8, splitYNow + 0.13 * k))
        case 2: return splitYNow
        default: return max(splitYNow, min(0.8, splitYNow + 0.13 * k))
        }
    }
    /// 自分地図のいる所（描く時に決める）：0 左上・1 左下・2 右（窓を回すボタンを、右のパネルに隠れない所へずらす）
    var naviPos = 0
    @Published var splitY = 0.5                                       // 画面の仕切り：左の列の上の画面の高さ（ダイブしていない間）
    @Published var splitYDive = 0.5                                   // 同じ仕切りの、ダイブしている間の高さ（別々に覚える）
    var splitYNow: Double { paneDive ? splitYDive : splitY }
    func setSplitY(_ v: Double) { if paneDive { splitYDive = v } else { splitY = v } }
    // ダイブしていない間、歩くのを止めたら（少し待って）さんぽの景色を隠し、左の列を 3D の球だけにする。歩き出したらすぐ戻す
    @Published var hideIdleWalk = true
    @Published var walkIdleNow = false
    /// 停止（■）を押した：待たずに、さんぽの景色をすぐ隠す。また歩き出したら戻す
    @Published var stopHide = false
    private var idleLastP = V4(repeating: 9), idleMoveT = -99.0
    func tickWalkIdle(_ now: Double) {
        guard let r = HyperLabState.walkRendererGet?() else { if walkIdleNow { walkIdleNow = false }; return }
        let p = r.cam.w.p
        let moving = r.walking || r.roaming || r.pathMode != .none || r.tourActive || simd_distance(p, idleLastP) > 1e-6
        if moving { idleMoveT = now; if stopHide { stopHide = false } }
        idleLastP = p
        stillFor = now - idleMoveT
        let idle = hideIdleWalk && stillFor > 1.5
        if idle != walkIdleNow { walkIdleNow = idle }
    }
    /// 停止（■）：全部はじめに戻す。アナ極へ戻って跡を消し（置いた目印は残す）、さんぽの景色を隠す。一時停止も解く
    func stopAll(_ r: Renderer) {
        setPaused(false)
        if fireOn && fireStop {                                           // 花火の間：その場に止まって、ここから打ち上げ直す
            r.fullStop(); fireStart(); return
        }
        r.stopWalking(); r.resetNorth()
        r.railCache = ("", []); r.railGen &+= 1                          // 予定の道（先に描く道の控え）も消す。▶ で歩き出すと作り直す
        HyperSound.shared.stop()                                         // 音も止める（歩き出すと鳴る）
        idleLastP = r.cam.w.p; idleMoveT = -99; stillFor = 99; stopHide = true
    }
    /// 一時停止：絵をそのまま止める（歩く計算・自動の動きを進めず、変わった時だけ描く。ダイブはできる）。音も止める。もう一度押すか ▶ で続き
    @Published var paused = false
    static var pauseNow = false
    func setPaused(_ on: Bool) {
        paused = on; Self.pauseNow = on; if on { HyperSound.shared.stop() }
        if on { if fireOn && fireHalt == nil { fireHalt = HLClock.now() } }               // 飛んでいる花火も、その角度で止める
        else if let h = fireHalt { fireT0 += HLClock.now() - h; fireHalt = nil }          // 続き：止めていた分だけ時計をずらす（角度がとばない）
    }
    /// 一時停止を押した時の花火の時計（止まっている間だけ。止めている間に打ち上げ直すと nil になり、その花火は飛ぶ）
    var fireHalt: Double? = nil
    /// 自分と同じ速さ：最後に自分が動いた時刻（少し止まったら、ふつうの速さに切りかえる）
    var fireMoveT = -9.0
    var fireClock: Double { fireHalt ?? HLClock.now() }
    /// 右の画面のうち、透かした右のパネルにかくれる横の割合（0〜1。ダイブしていない間、超球をその分左へ寄せて、入らなければ小さく）
    var rightCover = 0.0
    /// 自分（さんぽ）が止まってからの秒（歩いている間は 0）。自分を追う・ゆらゆらが見る
    var stillFor = 99.0
    // 止まっている間のゆらゆら：3D のカメラ（右と左）だけを、ゆっくり少しゆらす（4D の角度は触らない）。歩き出すと、なめらかに元の向きへ
    @Published var idleSway = true
    private var swayK = 0.0, swayT = 0.0, swayDone = SIMD4<Double>(0, 0, 0, 0)
    func tickSway(_ dt: Double) {
        let want = idleSway && stillFor > 2.5 && !auto && !contAny && !spin3D && !rot2On && !shotOn && !diveOn && diveT == 0
        swayK += ((want ? 1 : 0) - swayK) * (1 - exp(-dt * (want ? 0.5 : 2.5)))
        guard swayK > 1e-4 || swayDone != .zero else { return }
        swayT += dt * swayK
        let o = SIMD4<Double>(0.20 * sin(swayT * 0.21), 0.07 * sin(swayT * 0.29 + 1.3), 0.16 * sin(swayT * 0.17 + 0.6), 0.06 * sin(swayT * 0.33 + 2.1)) * swayK
        let d = o - swayDone; swayDone = swayK > 1e-4 ? o : .zero
        viewYaw = Self.norm(viewYaw + d.x); viewPitch += d.y; lViewYaw = Self.norm(lViewYaw + d.z); lViewPitch += d.w
        version &+= 1
    }
    /// 今、さんぽの景色を隠しているか（ダイブしていない間。景色・ダイブ画面・両方・一人称のどれを出していても隠す）
    var walkHidden: Bool { ((hideIdleWalk && walkIdleNow) || stopHide) && !paneDive && !paneMap2 }
    @Published var axesDive = true                                    // ズーム（ダイブ）の間も座標軸を出す
    @Published var railOn = false                                     // 先に道を描く：決まった道・自分の道の 1 周ぶんを、歩く前から細い線で（ジェットコースターのレール）
    @Published var planOn = true                                      // 予定の道：決まった道・自分の道（巡回）を歩く時、これから先の道を光の点線で
    @Published var showDT = 0.85                                      // ショーカメラ D（ズーム）の引き：0 自分の真上へ寄る … 1 球が画面にぎりぎり入る
    @Published var showMode = 1                                       // ショーカメラ：0 A（構図を順に回す＋カーブで真後ろの斜め構え）・1 B（ジェットコースター：先の落ち込み・昇り・急カーブへ先回り）
    @Published var spinMode = 0                                       // 矢印の回り方：0 拍（音のうなりに合わせたドミノ）・1 カーブ（曲がる所で自分から回る）・2 両方・3 波・4 らせん
    @Published var spinAmp = 90.0                                     // 波：振れ幅（度）。らせん：1 枚ごとのねじれ（度）
    @Published var spinLen = 6.0                                      // 波：波長（矢印の枚数）。らせん：拍 2 つで何回りするか（×0.1）
    @Published var opMode = false                                     // 操作モード（ダイブを見ながら、さんぽの窓と同じように歩く。スティックはカメラに使わない）
    @Published var planDense = true                                   // 粗密：まっすぐな所は矢印の間隔を広く、カーブは密に
    @Published var planLong = false                                   // 予定の道を全部（ダイブでも、左上の地図と同じように道の終わりまで矢印を出す）
    @Published var planShell = true                                   // 予定の道の矢印を、その場所の球殻の色にほんのり染める（緑の所なら半透明の緑）
    @Published var planMark = 0                                       // 予定の道の目印：0 立体の矢印・1 楕円の光（暖かい白）・2 金平糖（矢印と金平糖は青白にほんのり軸の色）
    @Published var heavy = false                                      // ヘビーモード：色はそのままで、ダイブの殻を細かく描く（網目 2 倍・地平線のふちを画素ごとに・画質を下げない）
    @Published var hyperQ = 0                                         // 超球の窓の静かさ：0 さんぽに合わせる（さんぽの静かモードの時だけ静か）・1 いつも静か・2 いつも高画質
    @Published var wipeLow = true                                     // さんぽの景色の画面（ワイプ）を低負荷で：画素は半分（1 秒 60 コマ）
    @Published var wipeAuto = true                                    // さんぽの景色の画面：重い時だけ自動で粗く（コマ数を守る。止まると細かく戻る）
    @Published var mapHalf = false                                    // 重い時、おだやかな間は 地図（自分地図・下の地図）を 1 コマおきに描く（見せ場は毎コマ）。初めは切（地図のなめらかさは大事、と言われた）
    @Published var walkPanelOn = false                                // さんぽの設定（さんぽのパネルを全部）を、この窓に浮かべる
    @Published var walkPanelSel = 1                                   // 開いているさんぽのパネル（ふだん「決まった道」）
    @Published var walkMenu = true                                    // さんぽメニュー（この窓に浮かぶ、さんぽの操作の小窓）を出す
    @Published var shutAuto = false                                   // 前の窓だけ描く（自動）：超球の窓が前ならさんぽの窓（景色・地図）を止め、さんぽの窓が前ならさんぽを描いて超球は控えめに。瞬時に切りかえ
    @Published var shutWalk = false                                   // さんぽの窓は描かない：さんぽの窓（景色・地図）を止め、描くのはこの窓だけ（景色の画面・ダイブは描く。歩く計算・跡はそのまま）
    @Published var naviCenter = true                                  // 上の地図を車のナビのように（自分がいつも真ん中で、背景が動く）
    /// 地図を隠す（負荷を減らす。隠した地図は描かない）：自分地図・下の地図。自分地図を隠したら、交差で動く仕切りも止めて初めの位置へ
    @Published var hideNavi = false { didSet { if hideNavi != oldValue { splitK = 0; splitP = 0; if splitA.k != 0 { splitA.k = 0 }; if hideNavi { naviLive = false } } } }
    @Published var hideOv = false
    @Published var miniTwo = false                                    // ミニ地図を 2 つ（下の地図も。下の地図の窓を隠している時、縦に並べる）
    @Published var miniTL = false                                     // ミニ地図を左上に（切ると右下）
    @Published var miniMap = true                                     // 自分地図を隠した時は、大きな窓の右下にミニ地図（透けるガラスの小窓。ゲームのミニマップのように）
    @Published var mapWireHalf = false
    @Published var wireLOD = true                                      // 線を半分は遠くだけ：ダイブ画面は近くの線は全部、遠くは 1 本おきの線をうすくして描かない
    @Published var diveEven = true                                     // 144 Hz・可変の画面のダイブ：大きな窓を画面とそろう速さで（144 Hz は 72・48・36、可変は 60・48・40・36・30 から、届く速さを自動で）
    @Published var mapYield = true                                     // ダイブ画面が遅い間は、地図を 1 コマおき（自分地図と下の地図で交互）にして GPU をゆずる
    @Published var poleBalls = true                                     // 極のまわりの玉：±x・±y・±z の極のまわりにも、アナ星・カタ星のような網目の小さな殻（バッチと同じ色。レインボーの時）
    @Published var poleBallK = 0.8                                      // その大きさ（アナ星・カタ星の殻を 1 として）
    @Published var wireHalf3 = false                                   // 線を半分は 3 つの窓でダイブしている間だけ（フルサイズ・超球だけ・ダイブしていない時は全部の線）
    /// 窓の並びの設定で決まる窓の数（3D の球・さんぽの景色・4D の超球。スーパーマップ 3D も 3）。
    ///   ダイブの出入り・止まっている間に景色を隠す などの一時的な出し入れは数えない（前は画面の並びから取っていて、
    ///   ダイブから戻った時に古い数が残り、線が半分だったり全部だったりした）
    ///   画面の並べ方（HyperLab の items）と同じ決まり：ダイブ中に地図を隠す（フルサイズ）と 1 つ。止まっている間に景色を隠す時だけは数えない（止まるたびに線が変わらないように）
    var paneModeN: Int {
        Self.paneCount(superMap3D: superMap3D, walkOK: HyperLabState.walkRendererGet?() != nil, walkView: walkView, show3D: show3D, lowView: lowView,
                       dive: paneDive, map2: map2, hideOv: hideOv, hideNavi: hideNavi, diveOverview: diveOverview)
    }
    static func paneCount(superMap3D: Bool, walkOK: Bool, walkView: Bool, show3D: Bool, lowView: Int, dive: Bool, map2: Bool, hideOv: Bool, hideNavi: Bool, diveOverview: Bool) -> Int {
        if superMap3D { return 3 }
        let both = lowView == 2 && walkView && !dive, map2Now = map2 && dive
        let walk = map2Now ? !hideOv : (walkView && walkOK)               // 左下：ダイブ中は Y-W 地図（隠せる）、ふだんはさんぽの景色
        let ball = (show3D || both) && !(hideNavi && dive && diveOverview) // 左上：3D の球（ダイブ中の全体像は隠せる）
        return 1 + (walk ? 1 : 0) + (ball ? 1 : 0)
    }
    /// 今、線を半分にするか（3 つの窓の時だけ、を入れていれば、3 つの窓でダイブしている間だけ。ダイブしていない時（断面を見る時など）は全部の線）
    var wireHalfNow: Bool { diveWireHalf && (!wireHalf3 || (paneDive && paneModeN == 3)) }
    @Published var diveWireHalf = false                                // 右の超球・ダイブ画面の網目の線を半分の細かさに（面の網目と同じ。ふだんは 2 倍の細かさ）
    @Published var mapM1 = false                                       // 地図だけ M1 モードの描き方（線を面の中で・網目を半分）。ダイブ画面はふだんのまま
    @Published var dynRes = false                                     // 走る間は画質を自動で（ふつうモード・大きな窓だけ）：重い時・交差の見せ場は 75% で描いて MetalFX で引きのばす。止まっている時と地図はそのまま
    @Published var diveFirst = false                                   // ヌルヌル作戦：大きな窓（ダイブ画面）が先に描いて、同じ合図で地図を描かせる。間に合わない時は地図を交互に休ませる
    @Published var hlPrio = true                                      // 見せ場の優先：赤玉・紫玉の交差の間は、下の地図を 1 コマおきに（ダイブ画面と自分地図をなめらかに。ノーマルモード）                                // 地図の線をあらく（ノーマルモードの地図だけ。線の曲がりのつなぎを半分に。軽くなる）
    @Published var map2 = true                                        // ダイブの間、さんぽの景色の場所をY-W 地図にする（地図 2 枚）
    var map2Now: Bool { map2 && (diveOn || diveT > 0) }
    @Published var ovShow = true                                      // 地図の構図：ダイブの間、全体像の向きを自動で（横から球層を見せる・赤と紫の玉を重ねて見せる）
    @Published var glareAuto = false                                  // 地図の強い照り返しをよける（白いかたまりになる向きの間だけ、さっと弱める）。ふだんは切る（強い反射も見せる）。ダイブ画面はいつもよける
    @Published var cursor = 1                                         // 今いる所の印：0 さんぽ（青緑と白の三重の輪）・1 彗星（光で描く。コマと、ぼけた尾）・2 線の彗星（前の形）・3 巨大彗星・4 大彗星（光の玉の中に彗星。巨大はさらに大きく。ダイブで寄るとふつう）
    @Published var panelTab = 0                                       // パネルのタブ
    @Published var setOn = false                                      // 超球の設定（あまり触らないもの）の浮かぶ窓を出す
    @Published var setTab = 0                                         // 超球の設定の窓で開いているタブ
    @Published var sideUI = true                                      // 新しい並び（右に縦のパネル・下に基本操作の帯）。切ると前の並び
    @Published var sideTab = 0                                        // 右の縦のパネルで開いているタブ
    @Published var sideSee = true                                     // 新しい並びのパネルと帯を、景色の上に透かして重ねる
    /// 1 つの窓の「超球｜さんぽ」：さんぽにすると、この窓いっぱいにさんぽの景色（地図つき）を出す。キーは歩く操作に
    @Published var walkMode = false
    @Published var hideWalkWin = true                                 // 起動したら、さんぽの窓（前の形）は隠しておく（この窓の「さんぽ」で見る。メニューからいつでも出せる）
    private var tabBeforeWalk: Int?
    func setWalkMode(_ on: Bool) {
        guard on != walkMode, !on || Self.walkModeView != nil else { return }
        walkMode = on; Self.walkModeNow = on
        if on { tabBeforeWalk = sideTab; sideTab = 8 }                 // 右のパネルは「さんぽ」のタブに（戻したら前のタブへ）
        else {
            if let t = tabBeforeWalk, sideTab == 8 { sideTab = t }
            tabBeforeWalk = nil
            Self.hyperIdle = false
            if !shutAuto { Self.walkShut = shutWalk }
        }
        version &+= 1
    }
    @Published var sideAlpha = 0.55                                   // そのパネルの濃さ（カードは少し濃く）
    @Published var barSee = false                                     // 下の帯を景色に重ねて透かす（切：景色の下に並べる）
    @Published var barAlways = true                                   // 下の帯をいつも出す（右のパネルを隠しても残る）
    @Published var ovFlip = false                                     // 下の地図の w の頭とケツを入れかえる
    @Published var ovFx = 0                                           // W 消失地図の切り方：0 おまかせ（ほかの地図と同じ見せ場）・手で選ぶ時は 1 半分・2 くさび・3 玉ねぎ・4 ポリゴン・5 回る断面
    @Published var ovZoom = false                                     // W 消失地図の真ん中へ寄る
    @Published var overlapGlow = false                                // 地図で赤玉と紫玉が重なる時の光の円（ふだんは切って、殻をそのまま見せる）
    @Published var ovShuffle = false                                  // 下の地図の軸をランダムに切りかえる
    @Published var ovView = 0                                         // 下の地図：消失させる軸（0 y・1 x・2 z・3 w）
    /// 下の地図の場所に S² のダイブ（z を捨てた球面 S² の上を、アナロジー球のリングの上をすべるように追う）
    @Published var s2Map = false
    @Published var s3Flat = false                                     // 自分地図の窓を「S³ の住人の地図」（自分が真ん中の、半径 180° の中身のつまった玉）に切りかえる
    @Published var s3Cuts = 1                                         // S³ の住人の地図の輪切り：1 ＝ 水平の 1 枚を明るく（S² の住人の地図と同じ絵）、3 ＝ 直交する 3 枚を同じ明るさで
    @Published var s2Flat = false                                     // S² の「住人の地図」（自分が真ん中の平らな円盤＋目に映る 1 本の線）
    @Published var s2Link = true                                      // S² のカメラの左右の向きを、ダイブ画面のカメラの見る向きに合わせる
    @Published var s2Near = 0.8                                       // 寄り（0 外から球ぜんぶ・1 地面すれすれ）
    var ovCaption: String {
        if s2Map && s2Flat { return poleEN ? "S² resident's map\nme at center\nrim = antipode" : "S² の住人の地図\n自分が真ん中\nふち＝対せき点" }
        if s2Map { return poleEN ? "S² dive\nz dropped\nAna on top" : "S² のダイブ\nz を捨てた球面\n緯度＝いる球殻" }
        let n = ["Y 消失地図\n球層を横から\n", "X 消失地図\n球層が縦に並ぶ\n", "Z 消失地図\n", "W 消失地図\n赤と紫が真ん中\n"][max(0, min(3, ovView))]
        return n + [ovFlip ? "カタ極が上" : "アナ極が上", ovFlip ? "カタ極が右" : "アナ極が右", ovFlip ? "カタ極が正面\n頭が奥" : "アナ極が正面\n頭が手前", ovFlip ? "カタ極が手前" : "アナ極が手前"][max(0, min(3, ovView))]
    }
    @Published var shakeK = 1.0                                       // 疾走の揺れの強さ（0 なし）
    @Published var holeOn = false                                     // 上の地図のカーソルのまわりを、ポリゴンごと抜く
    /// ダイブの球殻の明るさ（殻の面と網目の線。なめらかは変えない）
    @Published var diveShellK = 1.25
    @Published var wireWMap = -1.0                                    // 地図のワイヤーの太さ（0 以下はダイブ画面と同じ）
    // 自分を追う（さんぽの「自分中心」を広げたもの）：歩く人が真ん中（4D の手前、超球の正面）から「遊び」の角度より離れたら、
    //   傾き（Z-W・面内・前後・左右）を少しずつ動かして手前へ連れ戻す。遊び 0° ＝ いつも中心、90° ＝ 手前の半分は自由に横断して奥へ行きかけたら回す。
    //   「進む向きも合わせる」は、進む向きがいつも画面の上を向くように回す（さんぽの自分中心と同じ）
    @Published var followOn = false { didSet { if followOn { claim(.follow) } } }
    @Published var followXYZ = false { didSet { if followXYZ { claim(.followXYZ) } } }   // 自分を追う（xyz のみ）：超球の姿はそのままで、右の 3D のカメラが自分の見える側へ回り込む。遊び・戻す速さ・ゆるく回すは共通
    /// 自分を追う：0 追わない・1 xyz のみ・2 xyzw
    var followKind: Int {
        get { followXYZ ? 1 : followOn ? 2 : 0 }
        set { followXYZ = newValue == 1; followOn = newValue == 2 }
    }
    @Published var followSlack = 90.0                                 // 遊び（度）
    @Published var followSpeed = 1.0                                  // 戻す速さ
    @Published var followHeading = false                              // 進む向きも合わせる
    // ダイブ（超ズームで、さんぽの景色に入る）：diveT 0 ＝ 外から見た超球（ロングショット）、1 ＝ 中から見た景色。
    //   0〜0.3 で超球を景色と同じ向きへ回し、0.25〜0.92 で 4D のカメラを自分のいる所へ近づける（本当の 4D の遠近）、最後に景色へ溶かす
    @Published var diveOn = false
    var diveFade = 0.0                                                // 景色の重ねぐあい（最後の溶け込み）。表示は live.fade
    @Published var diveBlend = true                                   // 最後にさんぽの景色へ溶かす（切ると、寄ったまま超球の網目で見続ける）
    var diveT = 0.0, diveManual = false
    /// 彗星（今いる所）が見ている人からどれだけ近いか（0 奥〜1 手前）。右の画面が描く時に決める。引きの絵の音の大きさに
    var cometNear = 0.5
    /// 彗星の速さ（0〜1、ならしたもの）。速いほど彗星を派手に
    var cometSpd = 0.0
    /// 彗星の場所（見る人から見て：x 右・y 上・z 手前。長さ 1）。空間オーディオの向きに
    var cometDir = SIMD3<Double>(0, 0, -1)
    var camTan = SIMD4<Double>(0, 0, 0, 0)                            // オートカメラの視点：今いる所から見たカメラの向き（S³ の接線。全体像のカーソルのまわりに出す）
    /// ズーム中に回した分（ドラッグで足す。手を離すと所定の角度へゆっくり戻る）
    var diveYawOff = 0.0, divePitchOff = 0.0, diveDragging = false
    var padHolding = false                                            // コントローラーのスティックでダイブのカメラを回している間
    var camHeld: Bool { diveDragging || (freeCam && diveThird) }                                // マウスで回している間（オートカメラは休む）。コントローラーはオートカメラの上に足す（止めない）
    // フリーカメラ（三人称のダイブ）：ドラッグ・スティックで回した角度はそこに止まる（戻らない）。スクロール・ピンチで寄る・引く。
    //   オート・ショーと先回り（おくれて追う・行き先へずらす・迫る）はその間お休み。切ると、オートかスライダーの角度へゆっくり戻る（スライダーの値は変えない）
    @Published var freeCam = false
    // 4D の地上（地平線を見る）：S³ を 4 次元の惑星の地面とみなし、4 次元人が自分のいる所の少し上（半径の 15%）から、進む向きを横に見た景色。
    //   光は 4 次元をまっすぐ進み、惑星の中身にさえぎられるので、地平線の向こうは見えない。球殻・極・跡は地面の上の物。右の画面（ダイブ中も地上のまま）
    @Published var groundOn = false
    // 4D の地上の首振り（目の位置はそのまま、4D の見る向きだけを回す）：yaw は進む向き → 右、pitch は進む向き → 上（惑星の外向き）。ダイブ中も地上のまま
    var groundYaw = 0.0, groundPitch = 0.0
    var freeDist = 1.0                                                // フリーカメラの距離の倍率（後ろのスライダーにかける）
    var freeArm = false                                               // 入れた瞬間：今の見え方（オートの角度・寄り）を引き継ぐ（受け持ちの画面が 1 度だけ）
    var surgeMix = 1.0                                                // 彗星が迫る動きの強さ（オートの入り切りでなめらかに）
    /// フリーカメラの距離の倍率を、後ろの長さが 0.06〜4 に収まるように
    func setFreeDist(_ x: Double) { let c = max(1e-6, chaseDist); freeDist = max(0.06 / c, min(4 / c, x)) }
    /// 下の帯のカメラの切りかえ（三人称のダイブで効く）：0 フリー・1 オート・2 定点（後ろ・見下ろす・斜め の角度に止める）
    var camMode: Int { freeCam ? 0 : (autoCam ? 1 : 2) }
    func setCamMode(_ m: Int) {
        switch m {
        case 0:
            if !freeCam { freeCam = true; setFreeDist(chaseDistS / max(1e-6, chaseDist)); freeArm = true }   // パネルのフリーカメラと同じ入れ方（今の見え方から始める）
        case 1: freeCam = false; autoCam = true
        default: freeCam = false; autoCam = false
        }
        bump()
    }
    @Published var padCam = false                                     // ダイブのカメラをコントローラーのスティックで回す
    @Published var padCamStick = 1                                    // そのスティック：0 左・1 右・2 両方
    /// オートカメラの角度（ラジアン、なめらかに追う）と時刻
    var autoYaw = 0.0, autoPitch = 0.0, autoT = 0.0, autoDyn = 0.0   // autoDyn：ダイナミックの強さ（0〜1）
    private var diveYawVel = 0.0, divePitchVel = 0.0               // 戻る速さ（ばねのように：静かに動き出して、ゆっくり止まる）
    /// なめらかに追いかける値（三人称の割合・後ろ・見下ろす・斜め）：切りかえやスライダーで、カメラがパッと動かないように
    var thirdK = 0.0, chaseDistS = 0.5, chasePitchS = 25.0, chaseYawS = 20.0
    private var smoothReady = false
    /// ダイブを進める（受け持ちの画面が毎コマ呼ぶ）：ゆっくり入る（約 4.8 秒）・出る（約 4 秒）。ズームのスライダーを動かしている間は手で
    /// パネルの大きさ：+1 大きく・−1 小さく・0 元に（0.75〜2、0.1 ずつ）
    func zoomUI(_ d: Int) { uiScale = d == 0 ? 1 : min(2, max(0.75, ((uiScale + 0.1 * Double(d)) * 10).rounded() / 10)) }
    /// 切りかえの順番：左の窓をすばやく黒くする → 右の画面が変わる → 左の中身を入れかえて出す。ぱっと切りかえる時は、右がリゾルブする間に左が同じように黒を通る
    private func tickPane(_ dt: Double) {
        let zooming = !diveManual && diveT != (diveOn ? 1 : 0)
        Self.paneBusyNow = paneStep != 0
        func swapPane() { let want = diveOn || diveT > 0; if paneDive != want { paneDive = want; paneSwapT = HLClock.now(); paneDrawn = false; paneShownAt = Self.paneShownN; Self.paneWipeDrawn = false; paneVis.objectWillChange.send() } else { paneDrawn = true } }
        switch paneStep {
        case 0: if paneDue { paneStep = 1 } else { swapPane() }
        case 1:
            paneCover = min(1, paneCover + dt / Self.paneOut)
            if paneCover == 1 {
                paneStep = 2; paneT = 0
                if seeThrough && zooming { paneSee = true; paneSeeA = 1; paneSeeB = 0; paneVis.objectWillChange.send() }   // 黒の上に重ねて、黒から少しずつ見せる
            }
        case 2:
            paneT += dt; if paneT > 0.1 { Self.paneFreezeNow = true }          // 黒が画面に出てから、左の窓を描くのをやめて右の画面へ力を回す
            if paneSee { paneSeeB = min(Self.seeBright, paneSeeB + dt / 0.9) }
            if !zooming { paneStep = 3; paneT = 0; Self.paneFreezeNow = false; swapPane() }
        case 3:                                                                // 新しい窓の最初の絵ができたら、すぐ出す
            // 新しい窓が描けた・景色の窓が出せる・新しく見せた窓がない（少し待っても）なら、すぐ出す。0.3 秒で打ち切り
            paneT += dt; if paneDrawn || Self.paneWipeDrawn || (paneT > 0.05 && Self.paneShownN == paneShownAt) || paneT > 0.3 { paneStep = 4; paneVis.objectWillChange.send() }
        default:
            paneCover = max(0, paneCover - dt / Self.paneIn)
            if paneSee { paneSee = false; paneVis.objectWillChange.send() }
            paneSeeA = max(0, paneSeeA - dt / Self.seeOut)
            if paneCover == 0 && paneSeeA == 0 { paneStep = 0; paneSeeB = 0; paneVis.objectWillChange.send(); objectWillChange.send() }   // 終わった：パネル（寄りのつまみ）もここで 1 回   // 終わったら並びを決め直す（orderNow）
        }
    }
    /// 確かめ用：切りかえの間だけ、毎コマの間隔を覚えて、終わったら S3_CAM_LOG の横のファイルへ足す
    private static let zoomLog = ProcessInfo.processInfo.environment["S3_CAM_LOG"].map { $0 + ".zoom" }
    /// 確かめ用：切りかえの間に、時間のかかった仕事（窓を作る・描く）を覚えて、その コマの行に書き足す
    static let swapLogOn = ProcessInfo.processInfo.environment["S3_CAM_LOG"] != nil
    static var swapNotes: [String] = []
    static var drawEndT = 0.0, idleObsOn = false
    /// 確かめ用：大きな画面を描き終えてから、メインの係が手すきになるまで（SwiftUI の描き直し・並べ直し・画面への送り）を「あと片付け」として測る
    static func idleObsInstall() {
        guard swapLogOn, !idleObsOn else { return }
        idleObsOn = true
        let o = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max) { _, _ in
            if drawEndT > 0 { swapNote("あと片付け", since: drawEndT, over: 0.002); drawEndT = 0 }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
    }
    static func swapNote(_ what: String, since t0: Double, over: Double = 0.012) {
        guard swapLogOn else { return }
        let ms = (CACurrentMediaTime() - t0) * 1000
        if ms >= over * 1000 { swapNotes.append(String(format: "%@ %.0f", what, ms)); if swapNotes.count > 40 { swapNotes.removeFirst(swapNotes.count - 40) } }
    }
    private var zoomLines: [String] = [], zoomT = 0.0
    private func logZoom(_ dt: Double) {
        guard let path = Self.zoomLog else { return }
        Self.idleObsInstall()
        let now = CACurrentMediaTime()
        if paneBusy || demoOn || (diveT != 0 && diveT != 1) {
            zoomLines.append(String(format: "%.3f 間隔 %.0f dt %.0f 寄り %.4f 順 %d 細かさ %.3f", now, (now - zoomT) * 1000, dt * 1000, diveT, paneStep, Self.renderK)
                             + (Self.swapNotes.isEmpty ? "" : " ｜ " + Self.swapNotes.joined(separator: "・")))
        } else if !zoomLines.isEmpty {
            let text = (zoomLines + ["---"]).joined(separator: "\n") + "\n"; zoomLines = []
            if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
            if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(Data(text.utf8)); try? h.close() }
        }
        zoomT = now; Self.swapNotes = []
    }
    /// 確かめ用（環境変数 S3_SEE_DEMO）：起動の 3 秒あとに 1 度だけ、ダイブに入る（シースルーを実際の画面で見る）
    private static var seeDemoT = ProcessInfo.processInfo.environment["S3_SEE_DEMO"] != nil ? CACurrentMediaTime() + 3 : Double.infinity
    func tickDive(_ dt: Double) {
        logZoom(dt)
        if CACurrentMediaTime() > Self.seeDemoT {
            Self.seeDemoT = .infinity
            if ProcessInfo.processInfo.environment["S3_SEE_DEMO"] == "demo" { toggleDemo() } else { diveManual = false; diveOn = true; bump() }
        }
        if demoOn { tickDemo(dt) }                                     // 大きな画面が描くたびに、ちょうど 1 回進める（別の窓の間隔にひきずられない）
        tickRun(dt)
        tickDrill(dt)
        tickRace(dt)
        tickFire()
        tickRide()
        tickGlide(dt)
        if fillOn && fillA > 0 { fillA = max(0, fillA - min(0.05, dt) / Self.fillLen); version &+= 1 }
        if !diveManual {
            let tgt = diveOn ? (drillOn || runOn || tunnelNow ? 0.45 : 1.0) : 0.0                // ドリルの間は少し引いて、殻のあいだを落ちるのを見せる
            if diveT != tgt && paneStep == 2 { diveT = tgt > diveT ? min(tgt, diveT + dt / 4.8) : max(tgt, diveT - dt / 4.0); version &+= 1; if diveT == tgt { paneVis.objectWillChange.send() } }   // パネルへの知らせは、切りかえの終わり（paneStep 0）でまとめて
        }
        tickPane(dt)
        if !smoothReady { thirdK = diveThird ? 1 : 0; chaseDistS = chaseDist; chasePitchS = chasePitch; chaseYawS = chaseYaw; smoothReady = true }
        let k = 1 - exp(-dt * 2.0)                                     // 0.5 秒ほどで追いつく
        func ease(_ v: inout Double, _ to: Double, _ eps: Double) { if abs(to - v) > eps { v += (to - v) * k } else { v = to } }
        // ズーム中に回した分：離している間は、ゆーっくり所定の角度へ戻る（ちょうど止まるばね。静かに動き出して、約 6 秒でそっと止まる）
        if camHeld || padHolding { diveYawVel = 0; divePitchVel = 0 }   // 回している間は、戻すばねも休む
        else if diveYawOff != 0 || divePitchOff != 0 {
            let w = 0.75, h = min(dt, 0.05)
            diveYawVel += (-w * w * diveYawOff - 2 * w * diveYawVel) * h; diveYawOff += diveYawVel * h
            divePitchVel += (-w * w * divePitchOff - 2 * w * divePitchVel) * h; divePitchOff += divePitchVel * h
            if abs(diveYawOff) < 2e-4 && abs(divePitchOff) < 2e-4 && abs(diveYawVel) < 2e-4 && abs(divePitchVel) < 2e-4 { diveYawOff = 0; divePitchOff = 0; diveYawVel = 0; divePitchVel = 0 }
        }
        ease(&thirdK, diveThird ? 1 : 0, 1e-3); ease(&chaseDistS, chaseDist * (freeCam && diveThird ? freeDist : 1), 1e-4); ease(&chasePitchS, chasePitch, 0.01); ease(&chaseYawS, chaseYaw, 0.01)
        // 溶け込み：ズームの 0.86〜0.98 で少しずつ（段なしに）。表示の更新は変わった時だけ
        let x = max(0, min(1, (diveT - 0.86) / 0.12)), f = diveBlend ? x * x * (3 - 2 * x) * (1 - thirdK) : 0
        if abs(f - diveFade) > 0.01 || (f == 0 && diveFade != 0) || (f == 1 && diveFade != 1) { diveFade = f; live.fade = f }
    }
    @Published var followDrift = 0.3                                  // ゆるく回す：遊びの中でも、弱い力で少しずつ自分の方へ回り続ける（止まって見えないように。奥へ縮む距離が分かる）
    // 全体像（ゆったり）：自分を追う（xyz のみ）で、カメラの動き出しをやわらかく、回る速さに上限を付ける（自分が画面の中を動いていくのを ながめる）。
    //   自分が超球の裏へ回りかけた時だけ、上限を 4 倍までゆるめて追う
    @Published var followCalm = false
    /// 往復はぐるっと（自分を追う xyz のみ）：右の画面で自分が同じ直線の上を行ったり来たりしている時（アナ・カタを通る大円は、w がつぶれて真ん中を通る直線になる）は、
    ///   カメラが左右に振られるのをやめて、その直線のまわりをゆっくり一方向に回る（ターンテーブル）。直線を真正面から見る向きの近くでは、少し上から見る
    @Published var followOrbit = true
    @Published var followOrbitDeg = 6.0                               // 回る速さ（度／秒）
    var followCalmMax = 8.0                                            // 回る速さの上限（度／秒）
    /// 見せる角度（度）は w が主役：＋で w（アナ）が軸の＋の方へ倒れる（W-X・W-Y・W-Z）。中の roll・pitch・zw はそのまま
    ///   （W-X は roll と同じ向き、W-Y・W-Z は pitch・zw の逆向き。パネル・下の表示・書き出しの文字はこれを使う）
    //   0 − x と書くのは、0 の時に −0（「-0°」と出る）にしないため
    var wxDeg: Double { get { roll * 180 / .pi } set { roll = newValue * .pi / 180 } }
    var wyDeg: Double { get { 0 - pitch * 180 / .pi } set { pitch = -newValue * .pi / 180 } }
    var wzDeg: Double { get { 0 - zw * 180 / .pi } set { zw = -newValue * .pi / 180 } }
    /// 4D の回転（描く側の xf と同じ順：Z-W → 面内 X-Y → 前後 Y-W → 左右 X-W、向きは逆）
    func rot4(_ v0: SIMD4<Double>, _ a: SIMD4<Double>? = nil) -> SIMD4<Double> {
        let g = a ?? SIMD4(zw, yaw, pitch, roll)
        var v = v0
        let steps: [(Int, Int, Double)] = [(2, 3, g[0]), (0, 1, g[1]), (1, 3, g[2]), (0, 3, -g[3])]   // 型を書く（型なしの組の一覧は型の推論が重い）
        for (i, j, ang) in steps where ang != 0 {
            let c = cos(ang), s = sin(ang), t = v[i] * c - v[j] * s
            v[j] = v[i] * s + v[j] * c; v[i] = t
        }
        guard a == nil else { return v }
        return zwOutApply(extraR * v)                                   // 4D 変身で積み重ねた回転（見えている軸のまま回す）を最後に
    }
    /// アナロジーを捨てるモードで右を描いている間だけ：回転を全部かけたあと（右に写す直前）に足す Z-W。
    ///   左の x・y・縦（w）が、いつも右の x・y・z になる（左をどう回しても、右では x・y・z の中の回転だけ＝右の w には触らない）
    var zwOut = 0.0
    func zwOutApply(_ v0: SIMD4<Double>) -> SIMD4<Double> {
        guard zwOut != 0 else { return v0 }
        var v = v0; let c = cos(zwOut), s = sin(zwOut), t = v.z * c - v.w * s
        v.w = v.z * s + v.w * c; v.z = t; return v
    }
    /// 4D 変身のドラッグで積み重ねた回転（回したあとの座標で、4 つの角度のあとにかける）。右の超球にもかかる。モードを変える・初期位置で元へ
    var extraR = matrix_identity_double4x4
    /// 2 重回転の 2 つめ・3 つめの組で、左の 3D の球（x・y・w）にも見える分（W-Y か W-X の面の回転）を積んだもの。
    ///   左の球は extraR を読まないので（4D 変身の分は左にかけない作り）、2 重回転の分だけ ここで左へ渡す。z のまざる面（X-Z・Y-Z）は左の球の回転にはならないので入れない。
    ///   投影（新）・4 軸（斜め）・軸入れかえの左は 4D のまま（extraR ごと）回すので、そちらでは使わない。初期位置・左の見方を変えると元へ
    var rot2L = matrix_identity_double3x3
    /// 4D 変身の見る角度：右の超球のカメラの向きへ d5CamK だけ回した向き
    var d5Yaw = 0.0, d5Pitch = 0.0                                   // 4D 変身：⇧ を押した瞬間の右の超球の見る角度（そのあとは固定。右を動かしても左は動かない）
    func d5CamQ() -> simd_quatd {
        let f = SIMD3<Double>(sin(d5Yaw) * cos(d5Pitch), sin(d5Pitch), cos(d5Yaw) * cos(d5Pitch))
        let Rr = SIMD3<Double>(cos(d5Yaw), 0, -sin(d5Yaw)), Ur = simd_cross(f, Rr)
        return simd_slerp(simd_quatd(ix: 0, iy: 0, iz: 0, r: 1), simd_quatd(simd_double3x3(rows: [Rr, Ur, f])), d5CamK())
    }
    /// 左の球の見る角度（右の viewYaw・viewPitch と同じ決め方）。ふだんは正面（0・0）。⌥＋ドラッグで回し、右と同じ角度にそろう
    var lViewYaw = 0.0, lViewPitch = 0.0
    /// 見る向き（カメラ）だけを、0.5 秒でなめらかに動かす（4D の角度は変えない）。alignT0 < 0 は動いていない
    ///   キー 9：右の超球の見る角度を、左の球の角度へ。キー 0：左右とも正面（0・0）へ
    var alignT0 = -9.0
    var alignFrom = SIMD4<Double>(0, 0, 0, 0), alignTo = SIMD4<Double>(0, 0, 0, 0)   // 右の yaw・pitch、左の yaw・pitch
    func alignViews(right: (Double, Double), left: (Double, Double)) {
        alignFrom = SIMD4(viewYaw, viewPitch, lViewYaw, lViewPitch)
        alignTo = SIMD4(right.0, right.1, left.0, left.1)
        alignT0 = HLClock.now()
    }
    func alignRightToLeft() { alignViews(right: (lViewYaw, lViewPitch), left: (lViewYaw, lViewPitch)) }
    func resetViews() { alignViews(right: (0, 0), left: (0, 0)) }
    func alignStep() {
        guard alignT0 >= 0 else { return }
        let u = min(1, max(0, (HLClock.now() - alignT0) / 0.5)), e = u * u * (3 - 2 * u)
        viewYaw = Self.norm(alignFrom[0] + Self.norm(alignTo[0] - alignFrom[0]) * e); viewPitch = alignFrom[1] + (alignTo[1] - alignFrom[1]) * e
        lViewYaw = Self.norm(alignFrom[2] + Self.norm(alignTo[2] - alignFrom[2]) * e); lViewPitch = alignFrom[3] + (alignTo[3] - alignFrom[3]) * e
        if u >= 1 { alignT0 = -9 }
        version &+= 1
    }
    /// 投影（新）・輪郭：輪のずれと z の矢印に使う、右の超球の見る角度。⇧ を押した瞬間・モードを選んだ時だけ右から読む（右を回しても左は動かない）
    var p3Yaw = 0.0, p3Pitch = 0.0
    var p3FromYaw = 0.0, p3FromPitch = 0.0, p3T0 = -9.0
    /// 今の角度（おぼえ直した時は 0.35 秒でなめらかに移る）
    func p3Cam() -> (Double, Double) {
        let u = min(1, max(0, (HLClock.now() - p3T0) / 0.35)), e = u * u * (3 - 2 * u)
        return (p3FromYaw + Self.norm(p3Yaw - p3FromYaw) * e, p3FromPitch + (p3Pitch - p3FromPitch) * e)
    }
    /// 右の今の見る角度をおぼえ直す。z を捨てる時は、ずれの向きを「回す前の左の座標（x・y・w）」でもおぼえる（そのあとは球といっしょに回る）
    func p3Capture() {
        let base = p3BaseNow()
        let (y, p) = p3Cam(); p3FromYaw = y; p3FromPitch = p
        p3Yaw = viewYaw; p3Pitch = viewPitch
        p3BaseFrom = base; p3BaseTo = p3Disp().transpose * p3HintFor(viewYaw, viewPitch); p3BaseSet = true
        p3T0 = HLClock.now()
    }
    /// カメラの角度（yaw・pitch）から、行が 右・上・目の向き の行列（右の超球・左の球で同じ決め方）
    static func camAxes(_ yaw: Double, _ pit: Double) -> simd_double3x3 {
        let f = SIMD3<Double>(sin(yaw) * cos(pit), sin(pit), cos(yaw) * cos(pit))
        let Rr = SIMD3<Double>(cos(yaw), 0, -sin(yaw)), Ur = simd_cross(f, Rr)
        return simd_double3x3(rows: [Rr, Ur, f])
    }
    /// 捨てた軸が、右の超球（見る角度 yaw・pitch）で向いている向きを、左の世界の向きで
    func p3HintFor(_ yaw: Double, _ pit: Double) -> SIMD3<Double> {
        let h = h3Q().act(SIMD3<Double>(0, 0, 1))
        return Self.camAxes(lViewYaw, lViewPitch).transpose * (Self.camAxes(yaw, pit) * h)
    }
    /// z を捨てる時の左の見え方の回転（x・y・w の 3 次元で）：Z-W 以外の 3 つの角度（面内・前後・左右）だけで回した x・y・w の軸
    func p3Disp() -> simd_double3x3 {
        let a = SIMD4<Double>(0, yaw, pitch, roll)
        func col(_ e: SIMD4<Double>) -> SIMD3<Double> { let v = rot4(e, a); return SIMD3(v.x, v.y, v.w) }
        return simd_double3x3(columns: (col(SIMD4(1, 0, 0, 0)), col(SIMD4(0, 1, 0, 0)), col(SIMD4(0, 0, 0, 1))))
    }
    /// ずれの向き（回す前の座標）：おぼえ直した時は 0.35 秒でなめらかに移る。まだおぼえていなければ、今の右の角度からおぼえる
    var p3BaseFrom = SIMD3<Double>(0, 0, 1), p3BaseTo = SIMD3<Double>(0, 0, 1), p3BaseSet = false
    func p3BaseNow() -> SIMD3<Double> {
        if !p3BaseSet { p3BaseTo = p3Disp().transpose * p3HintFor(p3Yaw, p3Pitch); p3BaseFrom = p3BaseTo; p3BaseSet = true }
        let u = min(1, max(0, (HLClock.now() - p3T0) / 0.35)), e = u * u * (3 - 2 * u)
        let v = p3BaseFrom + (p3BaseTo - p3BaseFrom) * e
        return simd_length(v) > 1e-6 ? simd_normalize(v) : p3BaseTo
    }
    /// 4D 変身：回したあとの座標の 4D の面（i・j）で角度 a だけ回すのを、積み重ねた回転に足す。3 つの添字 idx の空間で軸 ax のまわりに回す時は rot3
    func extraRot(_ i: Int, _ j: Int, _ a: Double) {
        var m = matrix_identity_double4x4; let c = cos(a), s = sin(a)
        m[i][i] = c; m[j][j] = c; m[i][j] = s; m[j][i] = -s                // 列 i が i から j へ a だけ回る
        extraR = m * extraR
    }
    func extraRot3(_ idx: [Int], _ ax: SIMD3<Double>, _ a: Double) {
        guard simd_length(ax) > 1e-9, a != 0 else { return }
        let r3 = simd_double3x3(simd_quatd(angle: a, axis: simd_normalize(ax)))
        var m = matrix_identity_double4x4
        for (ci, c) in idx.enumerated() { for (ri, r) in idx.enumerated() { m[c][r] = r3[ci][ri] } }
        extraR = m * extraR
    }
    /// 自分を追う（左の画面が毎コマ呼ぶ）：遊びの外に出た分と、向きのずれを小さくするよう、傾きの 4 つを少しずつ動かす（数値で坂を下る）
    ///   walk：追う相手（書き出しで、裏で歩くさんぽを追う時）。nil なら今のさんぽ
    func tickFollow(_ dt: Double, walk: Walk? = nil) {
        guard followOn || followXYZ, let w = walk ?? Self.walkSource?() else { return }
        // 初期位置を押した後は、自分が動き出すまで追わない（追うと、すぐ自分の所へ回り直して Z-W などが入ってしまう）
        if walk == nil, let hp = followHoldP { if simd_distance(w.pos, hp) < 1e-4 { return }; followHoldP = nil }
        if followXYZ { tickFollowXYZ(dt, w); return }
        let p = w.pos, f = w.fwd
        let slack = followSlack * .pi / 180, head = followHeading
        func cost(_ a: SIMD4<Double>) -> Double {
            let v = rot4(p, a), th = acos(max(-1, min(1, v.w)))
            var e = max(0, th - slack); e = e * e
            e += followDrift * 0.05 * th * th                              // ゆるく回す（弱い力。歩く速さよりずっとゆっくり）
            if head { let fv = rot4(f, a); e += 0.35 * (1 - fv.y) * max(0, 1 - th / 1.2) }   // 真ん中の近くで、進む向きを画面の上へ
            return e
        }
        var a = SIMD4(zw, yaw, pitch, roll)
        let e0 = cost(a); guard e0 > 1e-7 else { return }
        var g = SIMD4<Double>(0, 0, 0, 0); let hgt = 1e-4
        for k in 0..<4 { var b = a; b[k] += hgt; g[k] = (cost(b) - e0) / hgt }
        if !head { g[1] = 0 }                                            // 向きを合わせない時は、面内（X-Y）は回さない
        let gl = simd_length(g)
        if gl < 1e-6 { pitch += 0.02; version &+= 1; return }                  // 真裏などで坂がない時は、少しずらす
        let step = min(followSpeed * 2.2 * dt, 3 * followSpeed * dt * gl) // 1 秒に最大 2.2 rad × 速さ
        a -= g / gl * step
        zw = Self.norm(a[0]); yaw = Self.norm(a[1]); pitch = Self.norm(a[2]); roll = Self.norm(a[3]); version &+= 1
    }
    /// 自分を追う（xyz のみ）：4D の角度はさわらず、カメラの向きを自分のいる向きへ寄せる。遊びの中は「ゆるく回す」の分だけ
    private func tickFollowXYZ(_ dt: Double, _ w: Walk) {
        let keepOut = zwOut; zwOut = zwRightAdd(); defer { zwOut = keepOut }   // 右の超球と同じ写し方で（アナロジーを捨てるモードも）
        let v = rot4(w.pos), l = simd_length(SIMD3(v.x, v.y, v.z))
        let orb = tickFollowOrbit(dt, w, v)                               // 往復はぐるっと（0〜1）：その分だけ、ふつうの追い方を弱める
        guard l > 0.02 else { return }                                    // 超球の真ん中：向きが決まらない
        let d = SIMD3(v.x, v.y, v.z) / l
        let eye = SIMD3(sin(viewYaw) * cos(viewPitch), sin(viewPitch), cos(viewYaw) * cos(viewPitch))
        // 進む線を真正面・真後ろから見ると跡が点につぶれる（アナ・カタの直進は、超球の真ん中から外へまっすぐ）。
        //   右の 3D の画面での進む向き m とカメラが 60° より近い時は、進む線から 60° はなれた所（ななめ横）から見る。自分の見える側はそのまま
        var tgt = d, headOn = 0.0
        if let m = moveDir3(w) {
            let c = simd_dot(d, m)
            if abs(c) > 0.5 {
                let dp = d - m * c, ep = eye - m * simd_dot(eye, m)
                var u = dp + (simd_length(ep) > 1e-6 ? simd_normalize(ep) * 0.25 : SIMD3<Double>(0, 0, 0))   // 真正面の近くは、今のカメラのずれている側へ
                if simd_length(u) < 1e-6 { u = simd_cross(m, abs(m.y) < 0.9 ? SIMD3<Double>(0, 1, 0) : SIMD3<Double>(1, 0, 0)) }
                if abs(m.y) < 0.9 {                                       // 横の向きは水平に（カメラの高さにつられて上へ逃げない）。どちら側かだけ u で決める
                    var h = simd_normalize(simd_cross(SIMD3<Double>(0, 1, 0), m)); if simd_dot(h, u) < 0 { h = -h }; u = h
                }
                tgt = m * (c > 0 ? 0.5 : -0.5) + simd_normalize(u) * 0.8660254
                // 少し上から見下ろす（カメラが下にいる時は、少し下から見上げる）：画面の上下の向きへ 20° 起こす
                let up = SIMD3<Double>(0, eye.y < -0.05 ? -1 : 1, 0), vp = up - tgt * simd_dot(up, tgt)
                if simd_length(vp) > 0.3 { tgt = simd_normalize(tgt * cos(0.35) + simd_normalize(vp) * sin(0.35)) }   // もう上下を向いている時はそのまま
            }
            headOn = abs(simd_dot(eye, m))
        }
        let toYaw = atan2(tgt.x, tgt.z), toPit = max(-1.2, min(1.2, asin(max(-1, min(1, tgt.y)))))
        let th = acos(max(-1, min(1, simd_dot(eye, d))))
        let out = th > 1e-6 ? max(0, th - followSlack * .pi / 180) / th : 0
        let t = max(0, min(1, (l - 0.05) / 0.25)), sure = t * t * (3 - 2 * t)   // 真ん中のそばは向きが急に変わるので、効きを弱める
        let hs = max(0, min(1, (headOn - 0.55) / 0.25)), side = hs * hs * (3 - 2 * hs)   // 進む線の正面に近いほど、ななめ横へ回す力を強く
        let k = (out * (1 - exp(-dt * 1.5 * followSpeed)) + (1 - exp(-dt * 0.15 * followDrift)) + side * (1 - exp(-dt * 1.2 * followSpeed))) * sure * (1 - orb)
        // ゆらーっと：決まった分をすぐ動かさず、回る速さになめらかに乗せる（動き出しと止まりがやわらかく、少し遅れて追う）
        let now = CACurrentMediaTime(); if now - folT > 0.25 { folVY = 0; folVP = 0 }; folT = now
        guard dt > 1e-6 else { return }
        let wantY = Self.norm(toYaw - viewYaw) * k / dt, wantP = (toPit - viewPitch) * k / dt, a = 1 - exp(-dt * (followCalm ? 0.5 : 1.3))
        folVY += (wantY - folVY) * a; folVP += (wantP - folVP) * a
        if followCalm {                                                    // 全体像（ゆったり）：回る速さの上限。裏へ回りかけた時（自分との角度 80°→130°）だけ 4 倍までゆるめる
            let bk: Double = max(0, min(1, (th - 1.4) / 0.87)), boost: Double = 1 + 3 * bk * bk * (3 - 2 * bk)
            let vmax: Double = followCalmMax * .pi / 180 * boost, vv: Double = (folVY * folVY + folVP * folVP).squareRoot()
            if vv > vmax { folVY *= vmax / vv; folVP *= vmax / vv }
        }
        viewYaw = Self.norm(viewYaw + folVY * dt); viewPitch = abs(viewPitch) <= 1.5 ? max(-1.2, min(1.2, viewPitch + folVP * dt)) : viewPitch + folVP * dt; version &+= 1
    }
    private var folVY = 0.0, folVP = 0.0, folT = -9.0
    // 往復の見つけ方：右の画面での進む線（向きの符号はそろえる）・最後に向きが反対になった時刻・直線の上を往復している度合い（0〜1）・回る向き
    private var folAxis = SIMD3<Double>(0, 0, 0), folSign = 1.0, folFlip = -99.0, folClock = 0.0, folOrbDir = 1.0
    private(set) var folLine = 0.0
    /// 往復はぐるっと：直線の上の往復を見つけて、カメラをその直線のまわりにゆっくり回す。返すのは効き（0〜1）
    private func tickFollowOrbit(_ dt: Double, _ w: Walk, _ v: SIMD4<Double>) -> Double {
        folClock += dt
        var onLine = false
        if followOrbit, let m = moveDir3(w) {
            let cw = camW, p3 = SIMD3(v.x, v.y, v.z) * (cw / max(0.6, cw - v.w))
            let perp = simd_length(p3 - m * simd_dot(p3, m))             // 進む線が真ん中からどれだけ離れているか
            if simd_length(folAxis) < 0.5 || perp > 0.2 { folAxis = m; folSign = 1; folFlip = -99 }   // 直線から外れたら、見つけ直し
            let sd = simd_dot(m, folAxis), sg: Double = sd >= 0 ? 1 : -1
            if abs(sd) > 0.9 && sg != folSign { folSign = sg; folFlip = folClock }   // 向きが反対になった＝折り返した
            folAxis = simd_normalize(folAxis + (m * sg - folAxis) * (1 - exp(-dt * 0.5)))
            onLine = perp < 0.12 && abs(sd) > 0.97 && folClock - folFlip < 25        // 同じ直線の上で、25 秒以内に折り返している
        }
        let was = folLine
        folLine = max(0, min(1, folLine + (onLine ? dt / 4 : -dt / 2.5)))  // 4 秒かけて回り始め、2.5 秒かけてふつうに戻る
        if was == 0 && folLine > 0 { folOrbDir = folVY >= 0 ? 1 : -1 }     // 回る向きは、今カメラが動いている向きのまま
        let s = folLine * folLine * (3 - 2 * folLine)
        guard s > 0 else { return 0 }
        viewYaw = Self.norm(viewYaw + folOrbDir * followOrbitDeg * .pi / 180 * s * dt)
        // 直線を真正面から見る向き（ターンテーブルの半周ごと）では、少し上から見て、直線がつぶれないように
        let hz = sin(viewYaw) * folAxis.x + cos(viewYaw) * folAxis.z
        let pitTo = (viewPitch < -0.05 ? -1.0 : 1.0) * (0.25 + 0.5 * hz * hz)
        viewPitch += (pitTo - viewPitch) * s * (1 - exp(-dt * 0.8)); version &+= 1
        return s
    }
    /// 右の 3D の画面での進む向き（4D の遠近も入れて、今いる所から少し進んだ所との差）。進んでいない・向きがない時は nil
    func moveDir3(_ w: Walk) -> SIMD3<Double>? {
        guard simd_length(w.fwd) > 1e-6 else { return nil }
        let cw = camW
        func P(_ p: SIMD4<Double>) -> SIMD3<Double> { let v = rot4(p); return SIMD3(v.x, v.y, v.z) * (cw / max(0.6, cw - v.w)) }
        let a = P(w.pos), b = P(simd_normalize(w.pos + w.fwd * 1e-3)), d = b - a
        return simd_length(d) > 1e-7 ? simd_normalize(d) : nil
    }
    @Published var order = [0, 1, 2]
    /// ダイブの中の窓の並び（回した回数 0〜2）。ダイブしていない時の並び（order）とは別に覚える
    @Published var diveRot = 0
    /// 4D の超球が大きな右の窓にいるか（描く時に決める）。小さい窓に回した時は、数字の札と再生の帯を隠す
    var sphereBig = true
    /// 今の並び：
    ///   ダイブしていない間 → order（パネルの「⟳ 並び」）
    ///   ダイブの中 → 元の並びを diveRot 回まわす（自分地図の端のボタン）
    ///   入る・出るの間 → いつも元の並び（ズームは大きな右の窓で、左の列の黒は地図をおおう）
    var orderNow: [Int] {
        if diveOn && paneDive && diveT >= 1 && !paneBusy {
            var o = [0, 1, 2]; for _ in 0..<(diveRot % 3) { o = [o[2], o[0], o[1]] }; return o
        }
        if !diveOn && !paneDive && diveT <= 0 && !paneBusy { return order }
        return [0, 1, 2]
    }
    static var walkRendererGet: (() -> Renderer?)?
    /// ダイブ中・自分を追う間は、さんぽの窓も画面のいちばん速いコマ数で（さんぽの「60 fps 前後」をゆるめる。景色がなめらかに流れるよう）
    static var boostWalk = false
    /// さんぽの窓は止める：さんぽの窓（景色・地図）は真っ黒にして、描くのは 4D 球アナロジーの窓だけ。4D 球アナロジーの窓を閉じたら、さんぽはまた描く
    static var walkShut = false
    /// 操作モード：超球の窓が前でも、キーとコントローラーをさんぽと同じ「歩く操作」に（スティックをカメラに使わない）
    static var opModeNow = false
    /// 前の窓だけ描く（自動）の時：さんぽの窓が前で、超球の窓は控えめに描く（1 秒 30 コマ）
    static var shutAuto = false, hyperIdle = false
    /// 1 つの窓で「さんぽ」を出している間（キーは歩く操作へ・超球の画面は描かずに計算だけ・さんぽの景色はこの窓の大きな画面で）
    static var walkModeNow = false
    /// さんぽの画面（景色と地図）を作る：Mac のアプリが入れる（iPad はなし。その時は切りかえも出さない）
    static var walkModeView: (() -> AnyView)? = nil
    /// メニューの「超球 ⇄ さんぽ」から切りかえる
    static var toggleWalkMode: (() -> Void)? = nil
    /// メニューの「表示」から、この窓のパネルを隠す・大きさを変える（panel・zoomIn・zoomOut・zoom0）
    static var viewAction: ((String) -> Void)? = nil
    /// さんぽの景色の画面（ワイプ）を低負荷で描く（WalkWipe が読む）
    static var wipeLow = true
    /// さんぽの景色の画面の細かさの自動（WalkWipe が読む。持ち主の画面が、コマ数が届かない時に下げる）：1 そのまま 〜 0.5
    static var sceneK = 1.0
    /// 地図を 1 コマおきに描くのは この時刻まで（持ち主の画面が、コマ数が届かない時に 30 秒先へのばす。届いている時は 30 秒後に毎コマへ戻して試す）
    static var mapHalfUntil = 0.0
    /// 地図のこのコマを描かずに飛ばすか：入れていて・重くて・おだやかで・1 つおきの番で・前に描いてから 0.1 秒たっていない時だけ
    static func mapSkipNow(on: Bool, heavy: Bool, calm: Bool, odd: Bool, since: Double) -> Bool { on && heavy && calm && odd && since < 0.1 }
    static var sceneCap = 1.0                                          // 上げる時の上限（下げた直後の値の少し下。30 秒で忘れる）
    static var sceneCapT = 0.0
    static var sceneDrawT = 0.0                                        // 景色の画面が、動きながら最後に描いた時刻（描いていない間は細かさを変えない）
    /// 景色の細かさを 1 段動かす：遅い時は 0.8 倍（0.5 まで）にして、その時の値の少し下を上限に覚える。余裕がある時は 1.1 倍（上限と 1 まで）
    static func sceneKStep(_ k: Double, cap: Double, slow: Bool) -> (k: Double, cap: Double) {
        if slow { return (max(0.5, k * 0.8), max(0.5, k * 0.95)) }
        return (min(1, cap, k * 1.1), cap)
    }
    /// 超球の窓が今ねらっている「画面とそろう速さ」（持ち主の画面が毎コマ決める。景色の窓も合わせる）
    static var paneEvenFPS = 60
    static var quietNow = false                                        // 今、超球の窓を静かに描くか（hyperQ とさんぽの静かモードから。持ち主の画面が毎コマ決める）
    /// 英語モード（ワイプの極の名前も。WalkWipe が読む）
    static var poleENNow = false
    // 網目（ワイヤー）の色の加減（確かめ用に環境変数でも変えられる）：裏側を灰色へ寄せる割合・暗くする割合、宇宙モードでの濃さ
    static var wireBackGray = Double(ProcessInfo.processInfo.environment["S3_WG"] ?? "") ?? 0.15   // 網目は灰色へ寄せすぎない（黄色・緑がオリーブ色に濁って闇に溶ける）
    static var wireBackDark = Double(ProcessInfo.processInfo.environment["S3_WD"] ?? "") ?? 0.4
    static var spaceWire = Double(ProcessInfo.processInfo.environment["S3_SW"] ?? "") ?? 0.62   // 宇宙モードの網目（中の星を見せるため控えめに。0.45 だと暖かい色が闇に溶けた）
    static var shellPixelLight = ProcessInfo.processInfo.environment["S3_PIXLIGHT"] != nil   // 確かめ用：殻の光を画素ごとに（前のやり方）
    // 画質：0 自動・1 高・2 中・3 低。描く画素の数（画面の細かさ × renderK）。自動は、コマ数が目標に届かない時に下げ、余裕が戻ったら上げる
    @Published var quality = 0
    /// M1 のつもり（覚える。前は確かめ用で覚えなかった）：GPU の時間を 4 倍にして、M1（GPU 8 コア）の Mac ではどのくらいかを見る
    @Published var m1Sim = false { didSet { Self.m1On = m1Sim; Self.m1CleanFrom = 0 } }
    /// M1 モード：見た目が少し変わる軽い描き方（地図の網目の曲がりを半分の細かさに・大きな画面の網目の線の曲がりを半分に。線の本数・色・重ね方はそのまま）
    @Published var m1Mode = false
    /// iPhone では M1 モードを切れないようにする
    static var phoneM1: Bool {
        #if os(iOS)
        return UIDevice.current.userInterfaceIdiom == .phone
        #else
        return false
        #endif
    }
    /// 30 でそろえる（M1 モードの時だけ効く）：余裕を残して、いつも 30 fps ぴったりの間で出す（可変の画面は 1 コマ 33.3 ms 以上の決まりで出す）
    @Published var lock30 = false
    /// コマの速さ：false フル（画面の速さいっぱい）・true ハーフ（その半分）。届かない時はそのまま出す
    @Published var rateHalf = false
    static var m1On = false
    /// M1 のつもり：3 秒ごとに少しの間おもりを止めて、素の GPU の時間を測る（この間のコマは fps に数えない）。
    ///   止める長さは、その時の 1 コマの 5 倍（0.12〜2 秒）。積んであったおもりが全部終わってから描いたコマだけを素の時間にする
    ///   （前は 0.06 秒待つだけで、1 コマが重い時は残りのおもりと重なった時間を素の時間にして、おもりがどんどん増えていた）
    static var m1CleanFrom = 0.0
    static var m1Window = 0.12
    static let m1Period = 3.0
    static let m1K = 4
    @Published var wireW = 1.8                                        // ワイヤー（網目の線）の太さ（画面の画素。Retina の 1 画素の線は細すぎて色が薄く見える）
    @Published var wireT = 0.0                                        // ワイヤーの透明度（0 そのまま・1 見えない）
    @Published var wireAuto = true                                    // 線の自動整理（ダイブ画面：密な線と遠い線を薄くして、遠い殻を溶かし、赤星・紫星までの視線を開ける）
    static var renderK = 1.0
    /// ダイブで右に景色が出ている：左下の景色の画面は休む（右の大きな画面へ受け渡し）
    static var walkBigShown = false
    static var walkShells: (get: () -> Int, set: (Int) -> Void)?
    /// 連動の時、さんぽの層数を読んでこちらへ（毎コマ。変わっていれば形を作り直す）
    func pullLayers() {
        guard layersLink, let w = Self.walkShells else { return }
        let n = max(3, min(61, w.get()))                                 // 殻を宇宙に合わせている時は 21 より多くなる（こちらも 61 まで。多いと網目を粗くして軽く）
        if n != layers { layers = n; bump() }
    }
    /// こちらで層数を変えた：連動の時はさんぽへも
    func setLayers(_ n: Int) {
        let v = max(3, min(61, n))
        layers = v; bump()
        if layersLink, let w = Self.walkShells, w.get() != v { w.set(v) }
    }
    /// 球面さんぽの歩いた跡（S³ の上の長さ 1 の点。古い順）・今いる所・目印と通ったかどうか。アプリが起動した時に入れる（無ければ描かない）
    struct Walk { var trail: [SIMD4<Double>]; var pos: SIMD4<Double>; var marks: [SIMD4<Double>] = []; var hit: [Bool] = []; var poles: [Int] = []; var lap = 1; var head: SIMD4<Double>? = nil; var space = false; var fwd = SIMD4<Double>(0, 0, 1, 0)
        var vR = SIMD4<Double>(0, 0, 0, 0), vU = SIMD4<Double>(0, 0, 0, 0), vL = SIMD4<Double>(0, 0, 0, 0), fov = 70.0
        var plan: [SIMD4<Double>] = []; var dist = 0.0; var rail: [SIMD4<Double>] = []; var railGen = 0 }   // plan：決まった道・自分の道の、これから先の道（予定の道を出す時だけ）。dist：歩いた道のり   // fwd：進む向き。vR・vU・vL：景色を写す向き（右・上・見ている向き）、fov：景色の縦の視野（度）   // poles：通った極（FIXED の番号）
    static var walkSource: (() -> Walk)?
    static var diveFrame4: (f: SIMD4<Double>, r: SIMD4<Double>, u: SIMD4<Double>)?   // ダイブ画面のカメラの前・右・上（S³ の上の向き）。S³ の住人の地図の向き用
    static var diveLook4: SIMD4<Double>?                            // ダイブ画面のカメラが見ている向き（S³ の上の向き）。S² のダイブの連動用
    static var mainBar: ((HyperLabState) -> AnyView)?                 // 窓の上の段（さんぽの窓のツールバーと同じ操作。Mac だけ）
    static var arrowLight = false                                      // 予定の道の矢印のまわりの殻を明るくするか（切ってある）
    static var railWanted = false                                      // 先に道を描くか（さんぽの側は、この時だけ 1 周ぶんの道を作る）
    static var planWanted = false                                      // 予定の道を描くか（さんぽの側は、この時だけ先の道を作る）
    static var planActive = false                                      // 今、予定の道がある（決まった道・自分の道を歩いている）
    /// さんぽのパネル（さんぽの窓と同じ中身）：番号で 1 枚ずつ。さんぽのアプリが入れる
    static var walkPanel: ((Int) -> AnyView)?
    static var walkPanelTitles: [String] = []
    /// 1 コマに 1 度だけ読む（跡は 1 万点を超えることもあるので、何度も写さない）＋なめらかに：さんぽの窓と超球の窓はコマの速さがちがう（72 と 144 など）ので、
    ///   さんぽが進めた 1 歩を、次の 1 歩までの間に少しずつ動かして見せる（1 歩ぶん遅れて、そのかわりカクつかない）
    private var wfT = -1.0, wfCache: Walk?, wPrev: Walk?, wCur: Walk?, wPrevT = 0.0, wCurT = 0.0
    func walkFrame() -> Walk? {
        let now = CACurrentMediaTime()
        if let c = wfCache, abs(now - wfT) < 0.003 { return c }
        guard let src = HyperLabState.walkSource else { return nil }
        let w = src()
        if let c = wCur, simd_distance(w.pos, c.pos) < 1e-12 { wCur = w } else { wPrev = wCur; wPrevT = wCurT; wCur = w; wCurT = now }
        var out = w
        if let p = wPrev, let c = wCur {
            let iv = wCurT - wPrevT
            if iv > 0.002 && iv < 0.25 && simd_distance(p.pos, c.pos) < 0.3 {
                let f = min(1, (now - wCurT) / iv)
                func mix(_ a: SIMD4<Double>, _ b: SIMD4<Double>) -> SIMD4<Double> { let m = a + (b - a) * f, l = simd_length(m); return l > 1e-9 ? m / l : b }
                out.dist = p.dist + (c.dist - p.dist) * f
                out.pos = mix(p.pos, c.pos); out.fwd = mix(p.fwd, c.fwd); out.vR = mix(p.vR, c.vR); out.vU = mix(p.vU, c.vU); out.vL = mix(p.vL, c.vL)
                if let ph = p.head, let ch = c.head { out.head = mix(ph, ch) }
                // 跡の先が、見せている所より前にあれば外す（彗星の前に跡が飛び出さない）
                let mv = c.pos - p.pos
                var k = 0
                while k < 3, let last = out.trail.last, simd_dot(last - out.pos, mv) > 0 { out.trail.removeLast(); k += 1 }
            }
        }
        wfT = now; wfCache = out
        return out
    }
    var viewYaw = 0.0, viewPitch = 0.0, viewDist = 7.5                // 右の 3D 視点（ドラッグで回す）
    var leftDist = 5.5
    var version = 0                                                   // 形が変わったら増やす（描く側は変わった時だけ作り直す）
    /// 形や向きが変わった：描く側は version で知る。パネルの表示（SwiftUI）は 1 秒に 12 回までにまとめる（ドラッグのたびに作り直すと、操作がひっかかる）
    // ---- 設定の保存（アプリの中に覚える。窓を開き直しても、アプリを開き直しても同じ） ----
    static let saveKey = "s3walk.hyperlab.v1"
    private var lastSaved = ""
    /// 覚える設定の一覧（保存のキーと値）。保存も読み込みもこの表から作るので、設定を足すのはここ 1 か所（並びは読み込む順。後の didSet が前の値を直すことがある）
    enum Saved { case d(String, ReferenceWritableKeyPath<HyperLabState, Double>), i(String, ReferenceWritableKeyPath<HyperLabState, Int>), b(String, ReferenceWritableKeyPath<HyperLabState, Bool>) }
    static let savedKeys: [Saved] = [
        .d("pitch", \.pitch), .d("roll", \.roll), .d("yaw", \.yaw), .d("zw", \.zw), .d("viewYaw", \.viewYaw), .d("viewPitch", \.viewPitch), .d("viewDist", \.viewDist), .d("p3Yaw", \.p3Yaw), .d("p3Pitch", \.p3Pitch), .d("lViewYaw", \.lViewYaw), .d("lViewPitch", \.lViewPitch),
        .d("leftDist", \.leftDist), .i("layers", \.layers), .i("mode", \.mode), .d("camW", \.camW), .i("hemi", \.hemi), .d("gloss", \.gloss), .b("glare", \.glare),
        .i("lzw", \.lzw), .i("zwBack", \.zwBack), .i("obl4", \.obl4), .i("proj4", \.proj4), .d("oblLen", \.oblLen), .d("persp4", \.persp4), .i("zwSink", \.zwSink), .i("zwSub", \.zwSub), .i("hide3", \.hide3), .b("zwFaceOn", \.zwFace), .b("roundViewOn", \.roundView), .b("outlineRound", \.outlineRound), .b("lPerspOn", \.lPersp), .b("hintFixed", \.hintFixed), .b("cutOn", \.cutOn), .i("cutRef", \.cutRef), .b("analogyOn", \.analogyOn), .i("cutSpine", \.cutSpine), .b("wedgeOnly", \.wedgeOnly), .i("wedgeLook", \.wedgeLook), .d("cutAngDeg", \.cutAngDeg), .d("cutWDeg", \.cutWDeg), .d("cutPull", \.cutPull), .b("cutSplit", \.cutSplit), .b("cutFlatOn", \.cutFlat), .i("cut4Keep", \.cut4Keep), .i("cutKind", \.cutKind),
        .i("planeDir", \.planeDir), .i("planeAx", \.planeAx), .d("cutPos", \.cutPos), .i("cut4Axis", \.cut4Axis), .b("cut4Solid", \.cut4Solid), .b("cutFaceNone", \.cutFaceNone), .b("wedgeFaceNone", \.wedgeFaceNone), .i("sliceGap", \.sliceGap), .b("sliceSpin", \.sliceSpin), .b("sliceInside", \.sliceInside), .b("fillEqual", \.fillEqual), .b("cutSweep", \.cutSweep), .d("sweepSpeed", \.sweepSpeed), .b("axes", \.axes), .b("axPlus", \.axPlus),
        .b("axThin", \.axThin), .i("gcUp", \.gcUp), .b("gcBack", \.gcBack), .b("wedgeInner", \.wedgeInner), .b("carveMany", \.carveMany), .b("muteAll", \.muteAll), .b("gcFade", \.gcFade), .b("gridPoleZ", \.gridPoleZ), .b("naviCarve", \.naviCarve), .d("naviCarveR", \.naviCarveR), .i("naviCarveEdge", \.naviCarveEdge), .b("naviCarveBowl", \.naviCarveBowl), .b("naviCarveCyl", \.naviCarveCyl), .i("coordModel", \.coordModel), .d("roomTint", \.roomTint), .b("c120Ring", \.c120Ring), .b("walk", \.walk), .b("marksOn", \.marksOn), .i("polesMode", \.polesMode), .i("spaceMode", \.spaceMode), .b("diveSpace", \.diveSpace), .b("diveSpaceMap", \.diveSpaceMap), .b("cutFollow", \.cutFollow), .d("moonPhase", \.moonPhase), .i("moonAxis", \.moonAxis), .i("moonRef", \.moonRef), .b("moon3D", \.moon3D), .b("moonLight", \.moonLight), .b("moonCarve", \.moonCarve), .d("moonCarveR", \.moonCarveR), .b("moonCarveGlow", \.moonCarveGlow), .d("moonCore", \.moonCore), .i("moonSect", \.moonSect), .i("moonEdge", \.moonEdge), .b("moonInner", \.moonInner), .d("moonEllA", \.moonEllA), .d("moonEllB", \.moonEllB), .d("moonEllC", \.moonEllC), .d("gcAz", \.gcAz), .d("gcEl", \.gcEl), .d("gcOff", \.gcOff), .d("circSize", \.circSize), .d("circTurn", \.circTurn), .d("gcOffDir", \.gcOffDir), .b("gcShow", \.gcShow), .b("gcAuto", \.gcAuto), .b("moonSectGap", \.moonSectGap), .b("moonCarve4D", \.moonCarve4D), .d("moonCarveW", \.moonCarveW), .d("moonHard", \.moonHard), .d("moonTone", \.moonTone), .b("moonGray", \.moonGray), .d("moonAz", \.moonAz), .d("moonEl", \.moonEl), .d("moonSpeed", \.moonSpeed), .b("moonShadow", \.moonShadow), .b("moonSee", \.moonSee), .b("moonRing", \.moonRing), .d("starsPct", \.starsPct),
        .b("spin3Dview", \.spin3D), .b("layersLink", \.layersLink), .b("walkView", \.walkView), .i("lowView", \.lowView), .b("lowSwap", \.lowSwap), .b("superMap", \.superMap), .i("runTurn", \.runTurn), .b("superMap3D", \.superMap3D), .b("superSpin", \.superSpin), .b("superLink", \.superLink),
        .b("lightWrap", \.lightWrap), .b("lightGhost", \.lightGhost), .i("ovFx2", \.ovFx), .b("mainBarOn", \.mainBarOn), .b("lowFirst", \.lowFirst), .b("followOn", \.followOn),
        .b("followXYZ", \.followXYZ), .b("followCalm", \.followCalm), .b("followOrbit", \.followOrbit), .d("followOrbitDeg", \.followOrbitDeg), .d("followCalmMax", \.followCalmMax), .d("followSlack", \.followSlack), .d("followSpeed", \.followSpeed), .b("followHeading", \.followHeading),
        .d("followDrift", \.followDrift), .b("diveBlend", \.diveBlend), .b("soundPhones", \.soundPhones), .d("soundRush", \.soundRush), .b("seeThrough", \.seeThrough),
        .d("soundRail", \.soundRail), .d("soundSong2", \.soundSong), .d("soundWind2", \.soundWind), .b("soundFar", \.soundFar), .d("soundFarK", \.soundFarK),
        .d("feelK", \.feelK), .b("airOn", \.airOn), .b("coaster", \.coaster), .b("dopplerOn", \.dopplerOn), .d("dopK", \.dopK), .d("meriK", \.meriK), .d("topK", \.topK),
        .b("meterOn", \.meterOn), .b("meterVideo", \.meterVideo), .i("quality", \.quality), .b("m1Mode", \.m1Mode), .b("m1Sim", \.m1Sim), .b("lock30", \.lock30), .b("rateHalf", \.rateHalf), .b("adaptive", \.adaptive), .d("wireW", \.wireW),
        .d("soundPlace", \.soundPlace), .b("passOn", \.passOn), .b("noteOn", \.noteOn), .b("soundLayer", \.soundLayer), .d("soundBass", \.soundBass),
        .d("soundRough", \.soundRough), .d("wireT", \.wireT), .b("wireAuto", \.wireAuto), .i("panelTab", \.panelTab), .i("diveRot", \.diveRot), .b("setOn", \.setOn), .i("setTab", \.setTab), .b("sideUI", \.sideUI), .i("sideTab", \.sideTab), .b("sideSee", \.sideSee), .d("sideAlpha", \.sideAlpha), .b("barSee", \.barSee), .b("barAlways", \.barAlways), .i("ovView", \.ovView),
        .b("ovShuffle", \.ovShuffle), .b("overlapGlow", \.overlapGlow), .b("ovZoom", \.ovZoom), .b("ovFlip", \.ovFlip), .d("shakeK", \.shakeK), .b("holeOn", \.holeOn),
        .d("wireWMap", \.wireWMap), .d("diveShellK", \.diveShellK), .b("wireHalf3", \.wireHalf3), .b("poleBalls", \.poleBalls), .d("poleBallK", \.poleBallK), .i("cursor", \.cursor), .b("naviCenter", \.naviCenter), .b("map2", \.map2), .b("hideNavi", \.hideNavi), .b("hideOv", \.hideOv), .b("miniMap", \.miniMap), .b("miniTL", \.miniTL), .b("miniTwo", \.miniTwo), .b("mapWireHalf", \.mapWireHalf), .b("mapM1", \.mapM1), .b("diveWireHalf", \.diveWireHalf), .b("mapYield", \.mapYield), .b("diveEven", \.diveEven), .b("wireLOD", \.wireLOD), .b("hlPrio", \.hlPrio), .b("diveFirst2", \.diveFirst), .b("dynRes", \.dynRes), .b("ovShow", \.ovShow), .b("s2Map", \.s2Map), .d("s2Near", \.s2Near), .b("s2Link", \.s2Link), .b("s2Flat", \.s2Flat), .b("s3Flat", \.s3Flat), .i("s3Cuts", \.s3Cuts), .b("glareAuto2", \.glareAuto),
        .b("shutWalk", \.shutWalk), .b("hideWalkWin", \.hideWalkWin), .b("shutAuto", \.shutAuto), .b("walkMenu", \.walkMenu), .b("walkPanelOn", \.walkPanelOn), .i("walkPanelSel", \.walkPanelSel),
        .b("axesDive", \.axesDive), .b("wipeLow", \.wipeLow), .b("wipeAuto", \.wipeAuto), .b("mapHalf", \.mapHalf), .i("hyperQ", \.hyperQ), .b("heavy", \.heavy), .b("planOn", \.planOn), .b("railOn", \.railOn),
        .i("planMark", \.planMark), .b("planShell", \.planShell), .b("planLong", \.planLong), .b("planDense", \.planDense), .b("opMode", \.opMode),
        .i("showMode", \.showMode), .b("sanpoStars", \.sanpoStars), .b("sanpoMilky", \.sanpoMilky), .b("sanpoTrue", \.sanpoTrue), .d("sanpoStarLum", \.sanpoStarLum), .d("showDT", \.showDT), .i("spinMode", \.spinMode), .d("spinAmp", \.spinAmp), .d("spinLen", \.spinLen), .i("shellMode", \.shellMode), .d("splitX", \.splitX),
        .d("splitY", \.splitY), .d("splitYDive", \.splitYDive), .b("hideIdleWalk", \.hideIdleWalk), .b("idleSway", \.idleSway), .b("diveThird", \.diveThird), .d("chaseDist", \.chaseDist), .d("chasePitch", \.chasePitch), .d("chaseYaw", \.chaseYaw),
        .b("autoCam", \.autoCam), .b("freeCam", \.freeCam), .b("groundOn", \.groundOn), .d("groundYaw", \.groundYaw), .d("groundPitch", \.groundPitch), .b("camShow", \.camShow), .b("padCam", \.padCam), .i("padCamStick", \.padCamStick), .b("diveOverview", \.diveOverview),
        .i("ovCursor", \.ovCursor), .i("depth4", \.depth4), .d("depth4K", \.depth4K), .b("depth4On", \.depth4On), .b("symGlow", \.symGlow), .d("trailW", \.trailW),
        .i("trailCol", \.trailCol), .b("poleEN", \.poleEN), .b("coordOn", \.coordOn), .b("mixOn", \.mixOn), .b("panelHidden", \.panelHidden), .b("padOn", \.padOn),
        .b("clearAhead", \.clearAhead), .b("show3D", \.show3D), .b("lapClear", \.lapClear), .b("soundOn", \.soundOn), .d("soundVol", \.soundVol),
        .b("soundSpatial", \.soundSpatial), .d("starDepth", \.starDepth), .d("rot2XY", \.rot2XY), .d("rot2ZW", \.rot2ZW), .d("contVX", \.contVX), .d("contVY", \.contVY), .d("contVZ", \.contVZ), .d("contVXY", \.contVXY), .d("contVXZ", \.contVXZ), .d("contVYZ", \.contVYZ), .b("rot2Rings", \.rot2Rings), .i("rot2Pair", \.rot2Pair),
        .b("rot2Swing", \.rot2Swing), .d("rot2Amp", \.rot2Amp), .d("shotEvery", \.shotEvery), .d("shotEase", \.shotEase), .b("shotCam", \.shotCam),
        .b("shotCurve", \.shotCurve), .d("shotCurveEvery", \.shotCurveEvery), .d("uiScale", \.uiScale), .b("pickOn", \.pickOn), .b("donutOn", \.donutOn)]
    var snapshot: [String: Any] {
        var s: [String: Any] = ["order": order, "pickSet": pickSet.sorted()]
        for k in Self.savedKeys {
            switch k {
            case .d(let n, let p): s[n] = self[keyPath: p]
            case .i(let n, let p): s[n] = self[keyPath: p]
            case .b(let n, let p): s[n] = self[keyPath: p]
            }
        }
        return s
    }
    func load() {
        guard let d = UserDefaults.standard.dictionary(forKey: Self.saveKey) else { return }
        apply(d)
        if !analogyOn { wHide = true; wHideFrom = 1; wHideT0 = -9 }    // 3D球アナロジーを切っていた：初めから z を消した形で（動かさずに）
    }
    /// 覚えた設定を当てはめる（load と、確かめの往復）
    func apply(_ d: [String: Any]) {
        for k in Self.savedKeys {
            switch k {
            case .d(let n, let p): if let x = d[n] as? Double { self[keyPath: p] = x }
            case .i(let n, let p): if let x = d[n] as? Int { self[keyPath: p] = x }
            case .b(let n, let p): if let x = d[n] as? Bool { self[keyPath: p] = x }
            }
        }
        if let p = d["pickSet"] as? [Int] { pickSet = Set(p) }
        if let o = d["order"] as? [Int], o.count == 3, Set(o) == [0, 1, 2] { order = o }
        if ![0, 5, 6].contains(spinMode) { spinMode = 0 }
        uiScale = min(2, max(0.75, uiScale))
        if d["planeAx"] == nil && planeDir >= 3 { planeAx = planeDir - 3; planeDir = 0; if cutKind == 1 { cutRef = 1 } }   // 前の保存：平面の x・y・z は planeDir 3〜5 だった
        planeDir = max(0, min(2, planeDir)); planeAx = max(0, min(2, planeAx))
        armPoly()                                                         // ポリゴンカットは開いた時の手前で作り直す
        lastSaved = "\(snapshot)"
    }
    /// 変わっていれば覚える（左の画面が 1 秒ごとに呼ぶ）
    /// いちばん最近 設定を覚えた入れ物（アプリを止められる時に、最後にもう一度覚えさせる）
    static weak var lastSaver: HyperLabState?
    func saveIfChanged() {
        guard !noSave else { return }
        Self.lastSaver = self                                     // さんぽの窓の地図の写しは覚えない（超球の窓の設定を上書きしない）
        let s = snapshot, k = "\(s)"
        if k != lastSaved { lastSaved = k; UserDefaults.standard.set(s, forKey: Self.saveKey) }
    }
    /// さんぽの窓の地図の写し：覚えない
    var noSave = false
    /// さんぽの窓の地図にする：超球の窓の見た目（覚えた設定）を借りて、地図に要らない動き（ダイブ・切る・デモ・自動の回転）は止める。
    ///   球層の色・向きと層の数は、さんぽと同じに（さんぽの「球層」のレインボー・4 方向・軸の色が、そのまま地図にも）。覚えない
    func setupAsMap() {
        noSave = true
        diveOn = false; diveT = 0; paneDive = false; cutOn = false; demoOn = false; shotOn = false
        auto = false; rot2On = false; spin3D = false; followOn = false; freeCam = false
        walk = true; shellMode = 3; layersLink = true
    }
    /// 確かめ（--verify・--hyperpng など）の時は、覚えた設定を読まない（いつも同じ初めの状態で）
    init() {
        if !CommandLine.arguments.contains(where: { $0.hasPrefix("--") }) || CommandLine.arguments.contains("--userset") { load() }
        if Self.phoneM1 { m1Mode = true }                              // iPhone はいつも M1 モード（GPU が小さく、ファンもない）
        UIChurn.watch("超球の設定", objectWillChange); UIChurn.watch("動く表示", live.objectWillChange); UIChurn.watch("右上の数字", stats.objectWillChange)
        UIChurn.watch("分ける", splitA.objectWillChange); UIChurn.watch("窓の見え", paneVis.objectWillChange)
    }
    func bump() {
        version &+= 1
        let now = CACurrentMediaTime()
        if now - lastSend > 0.16 { lastSend = now; objectWillChange.send() }
        else if !sendLater { sendLater = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.17) { [weak self] in self?.sendLater = false; self?.lastSend = CACurrentMediaTime(); self?.objectWillChange.send() } }
    }
    private var lastSend = 0.0, sendLater = false
    func reset() { wHide = !analogyOn; wHideFrom = wHide ? 1 : 0; wHideT0 = -9; swapAxis = -1; swapTw = []; extraR = matrix_identity_double4x4; rot2L = matrix_identity_double3x3; pitch = 0; roll = 0; yaw = 0; zw = 0; viewYaw = 0; viewPitch = 0; p3Yaw = 0; p3Pitch = 0; p3FromYaw = 0; p3FromPitch = 0; p3T0 = -9; p3BaseSet = false; lViewYaw = 0; lViewPitch = 0; alignT0 = -9; viewDist = 7.5; leftDist = 5.5; followHoldP = Self.walkSource?().pos; bump() }
    /// 初期位置を押した時の自分の場所（そこから動くまで「自分を追う」を休む）
    var followHoldP: V4?
    static func norm(_ a: Double) -> Double { var x = (a + .pi).truncatingRemainder(dividingBy: 2 * .pi); if x < 0 { x += 2 * .pi }; return x - .pi }
    // ---- 自動の動き（超球デモ・超球を詰める・視点切りかえ）の設定。動かす中身は HyperLabMotion.swift ----
    @Published var demoOn = false
    var demoGlass = 1.0                                                // デモの殻の濃さ：W 消失の真正面では透かして、中の赤玉を見せる
    // 超球（試作）：半径のちがう超球面を重ねて、外から中心へ敷き詰める。半径 r の超球面の広がり 2π²r³ を積分すると、超球の体積 π²/2
    @Published var fillOn = false
    var fillA = 1.0                                                    // どこまで詰めたか（残っている内側の半径。1 → 0）
    @Published var fillLayers = 4 { didSet { version &+= 1 } }        // 内側の超球（詰める・拡張のステージ）の球層の数：R ＝ 1 の層の数のうち何層ぶん描くか（1〜R ＝ 1 の層の数。多いほど重い）
    @Published var fillCount = 20 { didSet { version &+= 1 } }        // 詰める数：外の R ＝ 1 から中心へ、等しい間隔で何枚の超球面を詰めるか（2〜30。多いほど重い）
    @Published var fillAuto = true                                    // 内側の球層を自動で（VBR）：重い時は減らし、余裕があれば R ＝ 1 の層の数まで増やす
    @Published var fillEqual = false { didSet { version &+= 1 } }     // 殻の間隔：同じ体積ずつ（半径 ＝ 割合の 4 乗根。殻が外がわに集まる）
    // 芯の近道レース（B⁴Lab）：同じ速さの 2 つの光が、出発点 raceP から真裏の −raceP まで競走する。表面（S³）は大円を半周で πR、芯はまっすぐ 2R（HyperLabMotion.swift）
    @Published var raceOn = false { didSet { if raceOn { raceStart() }; version &+= 1 } }
    var raceT = 0.0, raceP = SIMD4<Double>(0, 0, 0, 1), raceQ = SIMD4<Double>(0, 0, 1, 0)
    /// 超広角（見る・検証）：ダイブの画面を魚眼で写して、横も後ろも 1 枚に。画角は画面の狭い方の端から端まで（度）
    @Published var wideOn = false { didSet { version &+= 1 } }
    @Published var wideDeg = 240.0
    @Published var wideRings = true
    // 花火：今いる所から 14 個の子供彗星をまっすぐ（大円で）打ち上げる。どの向きでも 180° で真裏に集まり、360° で打ち上げた所に戻る（HyperLabMotion.swift）
    @Published var fireOn = false { didSet { if fireOn && !oldValue { fireStart() }; version &+= 1 } }
    /// 花火の間は、■（停止）でアナに戻らず、その場に止まる（止まった所から打ち上げ直す）
    @Published var fireStop = true
    /// 風景花火：彗星だけでなく、風景（殻・網目・極星・星）ぜんぶの点を、打ち上げた所からまっすぐ同じ角度だけ飛ばす。180° で全部の点がちょうど真裏に着く
    @Published var fireFlow = false { didSet { if fireFlow != oldValue { if fireFlow && !fireOn { fireOn = true } else if fireOn { fireStart() } }; version &+= 1 } }
    /// 180° で止める：アナとカタが入れかわった世界のまま歩ける
    @Published var fireHold = false { didSet { if oldValue && !fireHold && flowHeld(true) { fireSeek(Double.pi) }; version &+= 1 } }
    /// 手で動かす：打ち上げからの角度（度）をつまみで
    @Published var fireMan = false { didSet { if fireMan != oldValue { if fireMan { fireManDeg = fireAngRaw * 180 / Double.pi } else { fireHalt = nil; fireSeek(fireManDeg * Double.pi / 180) } }; version &+= 1 } }
    @Published var fireManDeg = 0.0
    /// 風景花火の間は、はがき「視界いっぱい」を出さない（飛んでいく風景がかくれるので）
    var fireFullHidden: Bool { fireFlow && fireFull && fireCard360 }
    var fireMute = false                                                 // 検査だけ：彗星・泡を描かない
    /// 自分と同じ速さ：彗星の進む角度 ＝ 自分が歩いた角度。まっすぐ（大円）走れば、真裏と打ち上げた所で全部が自分に落ちてくる
    /// 打ち上げ間隔：false 360°（真裏でそのまま交差して、打ち上げた所に戻ったら打ち直す）・true 180°（真裏で合流したら終わって打ち直す）
    @Published var fireHalf = false
    /// 波面の泡：打ち上げた所から同じ距離（今の角度）の所ぜんぶ ＝ 光が広がる面。彗星はいつもこの泡の上
    @Published var fireWave = true
    /// ドーナツの裏返し：乗っているドーナツを見せる（空間の中の光る網と、左上の小さなドーナツ窓）
    @Published var donutOn = true
    var donutForce = false                                               // 検査だけ：道に関係なく描く
    /// 泡の線（白い光）：0 手毬（経線 48 本 ＋ 赤道 ＋ ななめの大円 4 本）・1 経線だけ（48 本 ＋ 赤道）・2 なし
    @Published var fireLines = 0
    /// 光のはがき：打ち上げた瞬間のダイブの画面を 1 枚の写真に撮って、広がる泡（波面）に貼って飛ばす。入れた時は、その場から打ち直して撮る
    @Published var fireCard = false { didSet { if fireCard && !oldValue && fireOn { fireStart() }; version &+= 1 } }
    /// はがきに撮る広さ：false 前だけ（ダイブの画面そのまま）・true 360°（打ち上げた所から見た、まわり全部を 6 面で）。変えたら打ち直して撮り直す
    @Published var fireCard360 = true { didSet { if fireCard360 != oldValue && fireCard && fireOn { fireStart() }; version &+= 1 } }
    /// 360° のはがきを、すけずに視界いっぱいに見る（今いる所から見える泡を、見る向きごとに）
    @Published var fireFull = false
    /// はがきの濃さ
    @Published var fireCardA = 0.9
    /// 撮った写真（貼る向きの網目つき）と、「次のコマで撮る」の合図。描く側（ダイブの画面）が撮って入れる
    var fireShot: FireShot? = nil
    var fireShotNeed = false
    @Published var fireSync = true { didSet { if fireSync != oldValue { if fireSync { fireAng = max(0, fireClock - fireT0) / firePer * 2 * Double.pi; fireLast = nil; fireClk = nil } else { fireSeek(fireAng) } } } }   // 切りかえても、今の角度から続く
    /// 花火の札：打ち上げた所の座標と角度 t を、右の画面の左上に
    @Published var fireTag = true
    /// 通ったら自動で発射：1 アナ極・2 カタ極・3 両方（0 なし）。極にいちばん近づいた瞬間に、その場から打つ（まっすぐ走れば、同じ速さの花火と真裏で合流する）
    @Published var fireAuto = 0 { didSet { if fireAuto != oldValue { fireAutoUp = nil } } }
    var fireAutoW = 0.0, fireAutoUp: Bool? = nil
    /// 打ち上げる所：0 今いる所・1 アナ極・−1 カタ極（離れていても、そこから。打ち直しも同じ所から）
    var firePole = 0
    /// 泡の明るさ：同じ量の光を泡の広さ（4π sin²t）で分けるので、明るさは 1/sin²t。90° でいちばん暗く、180° と 360° でまた集まる
    @Published var fireLum = true
    /// 🐢 ゆっくり：4 倍の時間をかけて飛ばす（今の角度はそのまま）
    @Published var fireSlow = false { didSet { if fireSlow != oldValue { let n = fireClock; fireT0 = n - (n - fireT0) * (fireSlow ? 4 : 0.25) }; version &+= 1 } }
    var fireAng = 0.0, fireLast: SIMD4<Double>? = nil, fireClk: Double? = nil
    /// 1 周（打ち上げ → 真裏 → 戻る）の秒数。変えても、今の角度はそのまま
    @Published var firePeriod = 24.0 { didSet { if firePeriod != oldValue, oldValue > 0 { let n = fireClock; fireT0 = n - (n - fireT0) * firePeriod / oldValue } } }
    var fireT0 = 0.0, fireSnd = (k: -1, s: 0)
    // 花火に乗る：ダイブの目だけを、選んだ花火の場所と向きへ移す（彗星・地図・音はそのまま）
    /// 乗っている花火（0〜5：前・後ろ・右・左・上・下。−1 は彗星＝自分）
    @Published var fireRide = -1 { didSet { if fireRide != oldValue && !rideQuiet { rideChange() } } }
    /// 彗星と会ったら（花火が終わった時も）自分の目へ戻る。切ると（はじめはこちら）、一周しても、次の花火の同じ向きに乗り続ける
    @Published var fireRideBack = false
    struct RideSeat {
        var P: SIMD4<Double>, d: SIMD4<Double>, u: SIMD4<Double>, r: SIMD4<Double>, a: Double
        var fix: simd_double4x4? = nil
        /// 首の向き：席の 前・上・右 を 3 次元の座標にして、そこから回した分（席といっしょにまっすぐ運ばれる）
        var look = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
        var pos: SIMD4<Double> { fix?.columns.0 ?? P * cos(a) + d * sin(a) }
        /// 席の座標の向き → S³ の向き（今の角度から da 進んだ所の）
        func out(_ v: SIMD3<Double>) -> SIMD4<Double> { let f: SIMD4<Double> = d * cos(a) - P * sin(a); return f * v.x + u * v.y + r * v.z }
        /// 列 ＝ 場所・前・上・右
        var frame: simd_double4x4 { fix ?? simd_double4x4(columns: (pos, out(look.act(SIMD3(1, 0, 0))), out(look.act(SIMD3(0, 1, 0))), out(look.act(SIMD3(0, 0, 1))))) }
        /// 点 q の見える向き（近道の向き。席の座標）と、そこまでの角度。重なっている時・ちょうど反対側では向きが決まらないので nil
        func toward(_ q: SIMD4<Double>) -> (v: SIMD3<Double>?, sep: Double) {
            let p = pos, f: SIMD4<Double> = d * cos(a) - P * sin(a), v = SIMD3(simd_dot(q, f), simd_dot(q, u), simd_dot(q, r)), l = simd_length(v)
            return (l > 0.02 ? v / l : nil, atan2(l, simd_dot(q, p)))
        }
    }
    var rideFrom: RideSeat? = nil, rideTo: RideSeat? = nil, rideT0 = -99.0, rideQuiet = false
    var rideAng = 0.0, rideGen = -1, fireGen = 0, fireWrapped = false, rideRate = 0.0, rideClk = 0.0, rideAway = false, rideSep = 9.0
    /// 乗っている間、いつも彗星の方を見る（切ると花火の進む向き）
    @Published var fireWatch = true
    /// ダイブで見る花火の玉の大きさ：正確（球殻と同じ遠近のまま。打ち出しは画面いっぱい。地図でも縮めない）。切ると「見やすく」：大きすぎる時は 5 倍（90° 先を 1 とした倍率）で止め、地図では集まる所で小さく
    @Published var fireReal = true
    var rideWatchK = 0.0, rideAim: SIMD3<Double>? = nil, rideTurn = 0.0, rideMe: SIMD4<Double>? = nil, rideMeV = SIMD4<Double>(0, 0, 0, 0), rideRateS = 0.0
    var rideNote = "", rideNoteT = -99.0
    var ridePQ: (p: simd_quatd, q: simd_quatd)? = nil
    /// 書き出し：記録した目（場所・前・上・右の 16 個と、彗星を見る割合）。空は「乗っていない」
    var rideReplay: [Double]? = nil
    var fireP = SIMD4<Double>(0, 0, 0, 1), fireF = SIMD4<Double>(0, 0, 1, 0), fireR = SIMD4<Double>(1, 0, 0, 0), fireU = SIMD4<Double>(0, 1, 0, 0)   // 打ち上げた所と、その時の前・右・上
    // 超球面拡張（試作）：超球の中の小さい S³（ステージ）と、下のステージへの入口のブラックホール。第 1 段階は外から見る絵だけ（HyperLabExpand.swift）
    @Published var expandOn = false { didSet { if expandOn { fillOn = false }; version &+= 1 } }
    @Published var stageView = 0                                      // 光らせるステージ（0 外の R ＝ 1・1 R ＝ 0.8 …）
    @Published var stageOnly = false                                  // ほかのステージを消す（光らせるステージの S³ とブラックホールだけ）
    /// 今いる R の世界（超球の中の半径 R の S³。0.05〜1）：さんぽは宇宙の大きさに R をかけ（自分の大きさはそのまま。速さ・目印の見かけは 1/R）、
    ///   超球の窓の彗星・跡・目印・ダイブはこの半径の S³ の上に。R ＝ 0 は割り算がこわれるので 0.05 まで（特異点はいつか別の駅に）
    @Published var worldR = 1.0 { didSet { let v = max(0.05, min(1, worldR)); if v != worldR { worldR = v }; if worldR != oldValue { if !noSink { Self.worldRSink?(worldR) }; version &+= 1 } } }
    var noSink = false                                                // 書き出し用の状態：R の世界をさんぽの窓へ知らせない（再生で、今のさんぽの世界を変えないように）
    static var worldRSink: ((Double) -> Void)?
    /// さんぽの窓で泳いだ R を、超球の窓の今いる世界へ（超球の窓が開いている時）。コントローラーの十字（ダイブ・ドリル）も超球の窓へ
    static var worldRFromWalk: ((Double) -> Void)?, padAction: ((String) -> Void)?
    /// ドリル（B・十字の左）：今いる所から超球の中心をまっすぐ通って、反対側の点まで掘り進む。R は R0 → 0.05 → R0 となめらかに（中心で反対側の点へ抜ける）。
    ///   drillS：進んだ道のり（R0 を 1 として 0〜2。1 が中心）、drillK：超球の窓の見せ方の効き（掘る間 1、着いたら 0 へ）。ダイブ中は少し引いて、殻のあいだを落ちるのを見せる
    @Published var drillOn = false
    /// ドリルの決まった道：0 なし・1 往復ドリル（中心を通って行ったり来たり）・2 D の字めぐり（中心を通るドリル ＋ 地表を半周歩いて戻る）。端に着いたら少し止まる
    @Published var drillTour = 0 { didSet { if drillTour == 0 { tourWait = nil } else if oldValue == 0 && !drillOn { startDrill() } } }
    var tourWait: Double? = nil                                       // 次のドリルまで待つ秒数
    static let tourPause = 1.0
    static var tourWalkSink: ((Double) -> Void)?                      // D の字めぐり：さんぽの窓で、まっすぐこの角度だけ歩く（着いたら tourArrived）
    func tourArrived() { if drillTour == 2 { tourWait = Self.tourPause } }
    @Published var drillMirror = false                                // 鏡の世界：中心を抜ける時に体を回さない（本当に体の向きのままつきぬける）。反対側では、世界に対して自分が鏡写しになる。もう一度抜けると元へ
    var drillS = 0.0, drillU = 0.0, drillR0 = 1.0, drillK = 0.0
    static let drillLen = 7.0                                         // 掘り始めから反対側に着くまでの秒数
    static var drillSink: ((Int) -> Void)?
    func startDrill() { guard !drillOn, !runOn else { return }; drillR0 = worldR; drillU = 0; drillS = 0; drillOn = true; runLine = false; tunnelDrillStart(); Self.drillSink?(0); bump() }
    /// 超球ラン（B トンネル）：表面すれすれ → 穴から殻と殻のすき間へ → すき間を飛ぶ → … → 中心の炉 → 反対側へ脱出、をくり返す（HyperLabTunnel.swift）
    @Published var runOn = false { didSet { if runOn != oldValue { if runOn { startRun() } else { stopRun() } } } }
    /// ドリル・ドリルの道もトンネル（自分を通る 4D の断面）で見る
    @Published var tunnelView = false
    // ダイブ画面で見る超球ラン：通った道（4D の点。7 秒分）を金色の線で。書き出しでは記録した点を使う
    var runLine = false, runClock = 0.0
    var runTrail: [(t: Double, x: SIMD4<Double>)] = []
    var runPathOverride: [SIMD4<Double>]? = nil
    let hrun = HyperRun()
    var runT = 0.0, runGen = 0, runFlips = 0
    var tunHoles: [TunnelHole] = [], tunBase: TunnelBase? = nil
    var tunForce: Bool? = nil, tunOverride: SIMD4<Double>? = nil      // 書き出し：記録したトンネルの見え方（彗星の場所）をそのまま使う
    static var runPoseSink: ((SIMD4<Double>, SIMD4<Double>) -> Void)?   // ラン：さんぽの体の場所と前の向きを合わせる
    /// R の世界を滑らかに降りる・上る：−1 降りる・＋1 上る・0 止まる。速さは約 2 秒でなめらかに乗って、止める時もすっと減速する
    @Published var glideDir = 0
    @Published var glideSpeed = 1.0                                   // 降りる速さの倍率（1 で R 1 → 0.05 が約 16 秒）
    private(set) var glideV = 0.0                                      // 今の R の変わる速さ（1 秒あたり）
    static let glideMax = 0.06
    func tickGlide(_ dt: Double) {
        guard !drillOn, dt > 0 else { glideV = 0; return }
        let room = glideDir < 0 ? worldR - 0.05 : glideDir > 0 ? 1 - worldR : 1
        let to = Double(glideDir) * Self.glideMax * glideSpeed * min(1, max(0.1, room / 0.08))   // いちばん下・外の手前では減速して着地（ゆっくりでも必ず着く）
        glideV += (to - glideV) * (1 - exp(-dt * 1.5))
        if glideDir == 0 && abs(glideV) < 2e-4 { glideV = 0; return }   // ほとんど止まったら止める
        var r = worldR + glideV * dt
        if r <= 0.05 + 1e-4 && glideV < 0 { r = 0.05; glideDir = 0; glideV = 0 }
        if r >= 1 - 1e-4 && glideV > 0 { r = 1; glideDir = 0; glideV = 0 }
        if r != worldR { worldR = r }
    }
    func tickDrill(_ dt: Double) {
        if !drillOn, let w = tourWait { let left = w - dt; tourWait = left > 0 ? left : nil; if left <= 0 && drillTour != 0 { startDrill() } }   // 決まった道：止まったあと、次のドリル
        if !drillOn && runOn && !tunnelNow { if drillK < 1 { drillK = min(1, drillK + dt / 0.6); version &+= 1 }; return }   // ダイブ画面で見るラン：殻をうっすら出しておく
        guard drillOn else { if drillK > 0 { drillK = max(0, drillK - dt / 0.8); version &+= 1 }; return }
        drillK = min(1, drillK + dt / 0.6)
        let was = drillS
        drillU = min(1, drillU + dt / Self.drillLen)
        drillS = 2 * drillU * drillU * (3 - 2 * drillU)                  // 中心のあたりがいちばん速い
        if was < 1 && drillS >= 1 { Self.drillSink?(drillMirror ? 3 : 1) }   // 3：鏡の世界（体を回さずに抜ける）
        worldR = drillU >= 1 ? drillR0 : max(0.05, drillR0 * abs(1 - drillS))
        if drillU >= 1 {
            drillOn = false; Self.drillSink?(2)
            if drillTour == 1 { tourWait = Self.tourPause }                    // 往復ドリル：少し止まって、また中心へ
            else if drillTour == 2 { Self.tourWalkSink?(.pi) }               // D の字めぐり：地表をまっすぐ半周（π）歩いて、反対側（掘り始めた所）へ
        }
        version &+= 1
    }
    @Published var runTurn = 0                                       // 超球ランの曲がり方：0 まっすぐ・1 左右に曲がる・2 4D にも曲がる（次の回りから）
    @Published var superMap3D = false                                // スーパーマップ 3D：左の列に 3D の断面マップと 3D の S³ の地図（HyperLabSuper3D.swift）
    @Published var superSpin = true
    @Published var superLink = true                 // 3D の地図：離している間ゆっくり自転・2 枚を一緒に回す
    @Published var superMap = false                                  // スーパーマップ：超球の中のどこにいるかを 4 つの小さな窓で（オプション。HyperLabSuperMap.swift）
    @Published var chaosOn = false { didSet { version &+= 1 } }      // 内核の演出：R が小さい殻ほど、焼けた鉄の色・ゆらぐ網目・脈打つ明るさ（オプション）
    @Published var rOnly = false { didSet { version &+= 1 } }        // つまみで選んだ半径 R の S³ だけを描く
    @Published var rOnlyR = 0.6 { didSet { version &+= 1 } }
    // 視点切りかえ（左下の地図のデモ版）：消失させる軸のちがう見え方へ、ぱっ、ぱっと切りかえる。傾き（前後・左右）を動かすので、2 重回転や Z-W 回転はそのまま回り続ける
    @Published var shotOn = false { didSet { if shotOn { claim(.shots); run.shotT = shotEvery; run.curveK = [] } else { shotName = "" } } }
    // つなぎ方：ぱっ（間隔ごとに切りかえる）・カーブ（見え方を順に通るなめらかな曲線の上を、止まらずに流れる。キャットマル・ロムの曲線）
    @Published var shotCurve = true { didSet { run.curveK = []; run.shotT = shotEvery } }
    @Published var shotCurveEvery = 3.0                               // カーブ：1 つの見え方から次までの時間（秒）
    @Published var shotEvery = 1.2                                    // 切りかえの間隔（秒）
    @Published var shotEase = 0.15                                    // つなぎの時間（秒）。0 ならその 1 コマで切りかわる
    @Published var shotCam = true                                     // 3D のカメラの向きも一緒に切りかえる
    @Published var shotName = ""                                      // 今の見え方の名前
    var run = HLMotionRun()                                            // 自動の動きの途中の値（時刻・つなぎの目印など。覚えない）
}
