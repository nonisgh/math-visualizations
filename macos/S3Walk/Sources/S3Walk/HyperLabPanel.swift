// 超球の窓のパネル：いつも見える段（デモ・回転・視点切りかえ…）と、観察に使う 5 つのタブ（見る・歩く・左の球・切る・球層）。
//   あまり触らないものは「設定」の浮かぶ窓（settingsPopup、8 つのタブ）
import SwiftUI
import MetalKit
import CoreVideo

extension HyperLabView {
    var controls: some View {
        VStack(alignment: .leading, spacing: 6) {
            // いつも見える段：タブと、よく使うボタン（タブの名前は仮）
            HLWrap(spacing: 8) {
                hlTabPicker
                hlSetButton
                hlDemoButtons
                hlShotExtras
                hlDiveButton
                hlRotateMenu
                hlContExtras
                hlRot2PairPick
                hlRot2Extras
                Button("初期位置") { st.reset() }
                RecordPanelButton()
                Spacer(minLength: 4)
                hlZoomButtons
                hlHideButton
                HLStatsLabel(stats: st.stats).frame(width: 250, alignment: .trailing)   // 幅を決めておく（数字が変わってもパネルの並びを動かさない）
            }
            Group {
                switch st.panelTab {
                case 0: panelTab0
                case 1: panelTab1
                case 2: panelTab2
                case 3: panelTab3
                case 4: panelTab4
                default: panelTab0                                      // 前の 8 タブ・10 タブの時に保存した番号は「見る」へ
                }
            }.frame(minHeight: 92, alignment: .topLeading)   // タブを変えても、画面の大きさが動かないように
        }
        .padding(10)
        .background(Color(red: 0.04, green: 0.06, blue: 0.11))
        .controlSize(.small)
    }
    /// 見る：ダイブ・カメラ・4D の地上・自分を追う・向き
    var panelTab0: some View {
        VStack(alignment: .leading, spacing: 6) {
            HLRow(title: "大円") {
                // どの大円か（4 つの数字）
                slider("方位", Binding(get: { remainder(st.gcAz, 360) }, set: { st.gcAz = $0; st.gcPlane = nil; st.bump() }), -180, 180, fmt: "%+.0f°").hlw(150)
                    .help("アナにいちばん近い所で進む向き：方位 0 ＝東（+x）、90 ＝北（+y）、−90 ＝南（−y）。プリセットの −75° は 285° と同じ")
                slider("仰角", Binding(get: { st.gcEl }, set: { st.gcEl = $0; st.gcPlane = nil; st.bump() }), -90, 90).hlw(150)
                    .help("進む向き：仰角 90 ＝天（+z）、−90 ＝地（−z）")
                slider("アナから離す", Binding(get: { st.gcOff }, set: { st.gcOff = $0; st.gcPlane = nil; st.bump() }), 0, 90, fmt: "%.0f°").hlw(150)
                    .help("大円が アナから どれだけ離れて通るか。0° アナ（とカタ）を通る・90° 赤道（w ＝ 0）だけを通る。大円のいちばん高い所の w ＝ cos(この角度)")
                slider("離す向き", Binding(get: { st.gcOffDir }, set: { st.gcOffDir = $0; st.gcPlane = nil; st.bump() }), 0, 360, fmt: "%.0f°").hlw(150)
                    .help("アナから どちらへ離すか：0° 進む向きの左（水平）・90° 上・180° 右・270° 下")
                // 見せ方
                HLBreak()
                    Toggle("道", isOn: Binding(get: { st.gcShow }, set: { st.gcShow = $0; st.gcShowT0 = -1; st.bump() })).hlToggle()
                        .help("今の円（大円、小円で出発した時は その小円）を金色の線で出す。さんぽが通った所から消えていく")
                    Toggle("3 秒で消す", isOn: Binding(get: { st.gcFade }, set: { st.gcFade = $0; if !$0 { st.gcShowT0 = -1 }; st.bump() })).hlToggle()
                        .help("「大円に見せる」「線に見せる」で出す金の線を、3 秒たったら ふわっと消して、いつもの予定の道と矢印だけにする（「道」を自分でオンにした時と、出発した時は 出しっぱなし）")
                    HStack(spacing: 6) {                                     // 大円に見せる・線に見せる は横にならべる
                    Button(st.gcSmall != nil ? "小円に見せる" : "大円に見せる") { st.gcVar = 0; st.gcShowNow() }
                        .help("今さんぽが走っている円（なければ 今まっすぐ歩いている大円、それもなければ 上の数字の大円）を見せる。大円は 外の球面いっぱいの円に、小円は 円の面を正面に向けて まん丸の輪に")
                    Button("線に見せる") { st.gcVar = 0; st.gcLineNow() }
                        .help("今の円（今走っている円、なければ 今まっすぐ歩いている大円、それもなければ 数字の大円）を 真横から見て まっすぐな線に見せる。大円は真ん中を通る線、小円は ずれた線。円の平面が 4D の目を通る角度へ回す")
                    }
                    HStack(spacing: 3) {                                     // 画面の上へ向ける軸：文字は軸の色。線に見せる時は「正面方向」（その軸の極にいちばん近い点を 線のまん中＝目の真正面に）
                        let lineK = st.gcLastKind == 2
                        if lineK { Text("正面方向").font(.system(size: 11)).foregroundStyle(.secondary).padding(.trailing, 2) }
                        ForEach([(3, "w"), (0, "x"), (1, "y"), (2, "z")], id: \.0) { k, n0 in
                            let n = lineK ? n0 : n0 + "↑"
                            let c: SIMD3<Float> = k < 4 ? HyperLabRenderer.axisCol[k] : SIMD3<Float>(0.92, 0.92, 0.92), on = st.gcUp == k
                            Button { if st.gcUp == k { st.gcVar += 1 } else { st.gcUp = k; st.gcVar = 0 }; st.gcRedo() } label: {   // 同じ軸をもう一度：別の角度（w の絡む回転がちがう向き）から
                                Text(n).font(.system(size: 12, weight: .bold)).foregroundStyle(Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)))
                                    .frame(width: k < 4 ? 34 : 46, height: 20).background(on ? Color.white.opacity(0.2) : Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 5))
                                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.white.opacity(on ? 0.55 : 0.12), lineWidth: 1))
                            }.buttonStyle(.plain)
                            .help(lineK ? "線に見せる時：この軸の極にいちばん近い円の点を、線のまん中（4D の目の真正面）に置く。円がその極を通る時は、極と反対の極が まん中でピタッと重なる。もう一度押すたびに 別の角度から" : "この軸を画面の上へ向ける。もう一度押すたびに、同じ円・線を 別の角度から（4D の目の向き w′ がちがう向き。いちばん多くて 8 通りを順に）")
                        }
                    }
                        .help("大円に見せる・線に見せる 時に、画面の上へ向ける軸。同じ円・同じ線のまま、残りの 3D の向きだけを変える（軸が奥を向いている時は 上にしきれないこともある）")
                    Toggle("裏から", isOn: Binding(get: { st.gcBack }, set: { st.gcBack = $0; st.gcRedo() })).hlToggle()
                        .help("反対の側から見る（左右が鏡のように入れかわる）。断面で切った側が手前に来た時などに")
                    Button("今の道で") { if let p = st.gcDetect().plane { st.gcFromPlane(p) } }
                        .disabled(!st.gcNote.hasPrefix("大円 ✓"))
                        .help("球面さんぽで今 歩いている道が大円なら、その大円を外の球面いっぱいの円に見せて、4 つの数字も入れる")
                    Toggle("自動", isOn: Binding(get: { st.gcAuto }, set: { st.gcAuto = $0; st.bump() })).hlToggle()
                        .help("今の道が大円だと分かったら、自動で数字を入れて その大円の角度へ回す（別の大円に変わった時だけ）")
                // 小円（円の大きさ 1 なら大円のまま）
                HLBreak()
                    slider("小円の大きさ", Binding(get: { st.circSize }, set: { st.circSize = $0; st.bump() }), 0.1, 1, fmt: st.circSize > 0.999 ? "大円" : "×%.2f").hlw(160)
                        .help("出発した後に走る円の大きさ（4D の中のまっすぐな半径。1 ＝ 大円＝まっすぐ）。小さいほど ハンドルを切ったように 急に曲がる。どの「出発」ボタンにも効く")
                    slider("曲がる向き", Binding(get: { st.circTurn }, set: { st.circTurn = $0; st.bump() }), 0, 360, fmt: "%.0f°").hlw(150)
                        .disabled(st.circSize > 0.999)
                        .help("小円で 曲がっていく向き（出発の時の体から見て）：0° 左・90° 上・180° 右・270° 下。4 次元なので 左右・上下・ななめ どこへでも")
                // 出発
                HLBreak()
                    slider("出発点", Binding(get: { st.gcStartDeg }, set: { st.gcStartDeg = $0; st.bump() }), 0, 360, fmt: "%.0f°").hlw(150)
                        .help("大円の上の、出発する所（0° は 大円のいちばんアナに近い所。アナを通る大円ならアナ）。金の小さな輪が目印")
                    Button("ここから出発") { st.gcTakeOff() }.disabled(HyperLabState.walkRendererGet?() == nil)
                        .help("さんぽを 金の輪の所へ置いて、大円にそって（小円の大きさ ＜ 1 なら 小円で）自動で走らせる（跡は消す。Y でやめる）")
                    Button("道として保存") { st.gcSaveRoute() }
                        .help("今の円（「大円に見せる」と同じ円。小円で走っている時は その小円）を、さんぽの道のプリセットに保存して選ぶ。大円は 90° おきの 4 点、小円は 16 点で 1 周。さんぽメニューの「道」から呼び出せて、道の設定の「セット」で ほかの道とつなげる")
                    Button("真ん中から出発") { st.gcCenterTakeOff() }.disabled(HyperLabState.walkRendererGet?() == nil)
                        .help("絵の真ん中（手前）に見えている点から、画面の上の向きへ 自動で走る（例：W-Y 90° なら 南極 (0, −1, 0, 0)）。見る角度は そのまま")
                HLBreak()
                    CoordEntry(ci: $st.gcCI, compact: true)
                    Button("🎲") { st.gcCI.setR(st.worldR); st.gcCI.setRandom() }.help("ランダムな座標（超球面の上に むらなく）")
                    Button("座標から出発") { st.gcCoordTakeOff() }.disabled(HyperLabState.walkRendererGet?() == nil)
                        .help("x² ＋ y² ＋ z² ＋ w² ＝ R²（今の R）の座標から、方位・仰角の赤道の点の方へ 自動で走る（小円の大きさ ＜ 1 なら 小円で）。簡易入力：4 → 0.4、45 → 0.45")
                HLBreak()
                HLGcNote(live: st.live)
                if let g = st.gcLast { Text(String(format: "W-Z %+.0f°　X-Y %+.0f°　W-Y %+.0f°　W-X 0°　カメラ %+.0f°・%+.0f°", -g[0] * 180 / .pi, remainder(g[1] * 180 / .pi, 360), -g[2] * 180 / .pi, g[4] * 180 / .pi, g[5] * 180 / .pi)).font(.caption).foregroundStyle(.secondary).hlNoteWidth() }
            }
            HLRow(title: "ダイブ") {
                    slider("ズーム", Binding(get: { st.diveT }, set: { st.diveManual = true; st.diveT = $0; st.diveOn = $0 > 0.5; st.bump() }), 0, 1, fmt: "%.2f").hlw(120)
                    Picker("", selection: Binding(get: { st.diveThird }, set: { st.diveThird = $0; st.bump() })) { Text("一人称").tag(false); Text("三人称").tag(true) }
                        .pickerStyle(.segmented).hlw(120).labelsHidden()
                        .help("ダイブの行き先。一人称：自分の目へ（さんぽの景色）。三人称：斜め後ろの少し上で止まって、走る自分（彗星）を追う")
                    Picker("", selection: Binding(get: { st.diveSpin }, set: { st.diveSpin = $0; st.bump() })) { Text("ふつう").tag(0); Text("くるくる").tag(1); Text("ぐるぐる").tag(2) }
                        .pickerStyle(.segmented).hlw(190).labelsHidden()
                        .help("ダイブの回り方。くるくる：入る間に、画面の右と 4 次元の奥の面でもう 1 周回って入る（4 次元をくるっと宙返り）。ぐるぐる：2 周。寄り切った時の向きはふつうと同じ")
                    if st.diveThird {
                        slider("後ろ", Binding(get: { st.chaseDist }, set: { st.chaseDist = $0; st.bump() }), 0.1, 2, fmt: "%.2f").hlw(100)
                        slider("見下ろす", Binding(get: { st.chasePitch }, set: { st.chasePitch = $0; st.bump() }), -70, 80, fmt: "%+.0f°").hlw(100)
                            .help("上から見下ろす角度。マイナスにすると、下から見上げる")
                        slider("斜め", Binding(get: { st.chaseYaw }, set: { st.chaseYaw = $0; st.bump() }), -90, 90).hlw(100)
                    }
                    Toggle("フリーカメラ", isOn: Binding(get: { st.freeCam }, set: { st.freeCam = $0; if $0 { st.setFreeDist(st.chaseDistS / max(1e-6, st.chaseDist)); st.freeArm = true }; st.bump() })).hlToggle().disabled(!st.diveThird)
                        .help("ズーム（三人称）のカメラを自由に：ドラッグ（コントローラーのカメラのスティックでも）で彗星のまわりを回すと、離してもそこに止まる。スクロール・ピンチで寄る・引く。入れた時の見え方から始まり、その間はオート・ショーカメラと先回りの動きはお休み。切ると、オートカメラ（切っていれば 後ろ・見下ろす・斜め の角度）へゆっくり戻る。スライダーの値は変えない")
                    Toggle("オートカメラ", isOn: $st.autoCam).hlToggle().disabled(!st.diveThird)
                        .help("ズーム（三人称）の時、よく見える角度へ自動で：ゆっくり周りを漂い、曲がる時は外側へ回り込む。きついカーブや垂直に近い動きの時は、水平の目線から真上近くへ大きく展開して、曲がる道すじ全体を見せる（ダイナミック）。ドラッグで回すとその間は止まる")
                    Toggle("ショーカメラ", isOn: $st.camShow).hlToggle().disabled(!st.diveThird || !st.autoCam)
                        .help("オートカメラの仲間：カーブが近づくと彗星の真後ろの低い所へ回り込んで、ターンを後ろから見せる。まっすぐな所では 7 秒ごとにランダムに、大きく引いた全体も交えて、斜め右上（傾ける）・右の真横・真上の近く・斜め左上（傾ける）・左の真横・高く引いた全体・低い斜め後ろ、と角度を切りかえる。下から見上げて、彗星を画面の左上・右上に置く構図も（極めぐりのショーと相性がいい）")
                    Picker("", selection: $st.showMode) { Text("A").tag(0); Text("B").tag(1); Text("C").tag(2); Text("D").tag(3) }
                        .pickerStyle(.segmented).frame(width: 132).labelsHidden().disabled(!st.diveThird || !st.autoCam || !st.camShow)
                        .help("ショーカメラの演出。C：広角ダイナミック（大きく引いた全体を見せながら回り込む。見下ろしの大旋回・急降下してまた引く・地平線を傾ける・見上げる・前から・横から・後ろから前へ回り込みながら引く・らせん・前から後ろへ。動きも速さも毎回少しずつちがう。カーブは外側の高い所から。アナ・カタの交差では逆にぐっと引いて、上から・横から・斜め上から全体のまわりをぐるぐる回る）。A：いろいろな構図を順に回して、カーブでは真後ろの斜めに構える。B：ジェットコースターのように、先の落ち込み・昇り・急カーブを読んで先回りする（落ち込みでは前の高い所へ舞い上がり、向かってくる彗星を見下ろす）。どちらもゆっくり落ち着いて動く。D：外から（S³ の外から見るズーム。撮影カメラのまま、自分地図と同じ向き・進む向きが上で引いていく。彗星と矢印は 3D の大きさのまま。ドラッグで回せて、離すと戻る）")
                    Toggle("景色に溶かす", isOn: $st.diveBlend).hlToggle()
                        .disabled(st.diveThird).help("ダイブの最後に、さんぽの景色へ溶け込ませる（一人称の時）。切ると、寄ったまま超球の網目（4D の外から見た姿）で見続けられる（左下の景色と見比べに）")
                    Toggle("シースルー", isOn: $st.seeThrough).hlToggle()
                        .help("ダイブ ⇄ 超球の変形の間、左の窓を暗く透かして、右の絵の続きを見せる")
            }
            HLRow(title: "地上・地平") {
                    Toggle("4D の地上", isOn: Binding(get: { st.groundOn }, set: { st.groundOn = $0; if $0 { st.viewYaw = 0.35; st.viewPitch = 0.15; st.groundYaw = 0; st.groundPitch = 0 }; st.bump() })).hlToggle()
                        .help("S³ を 4 次元の惑星の地面とみなして、4 次元人が自分のいる所の少し上（半径の 15%）から、進む向きを横に見た景色を右の画面に出す（ダイブ中も地上のまま）。光は 4 次元をまっすぐ進み、惑星の中身にさえぎられるので、地平線（約 30° 先）の向こうは見えない。球殻・極・跡は地面の上の物で、進むと地平線から地面にそって現れる。右の画面は 4 次元人の目に映る 3 次元の景色（下が地面・上が空）。ドラッグで首を振る（目はそのまま、見る向きだけ。入れ直すと正面へ）。⌥＋ドラッグで、目に映った景色をまわりから眺める")
                    Toggle("赤道の霧", isOn: Binding(get: { HyperLabState.walkRendererGet?()?.set.horizon ?? false }, set: { HyperLabState.walkRendererGet?()?.set.horizon = $0; st.bump() })).hlToggle().disabled(HyperLabState.walkRendererGet?() == nil)
                        .help("中から見た S³ で、自分から 90°（π/2）より先を隠す（近い半分だけを映す表示）。遠くの殻・極・跡は、90° の赤道を越えた所で小さく薄く現れて、近づくほど大きくなる。ダイブ（一人称・三人称）とさんぽの景色の両方に効く（さんぽの設定と同じスイッチ）。本当の S³ では光が裏まで回り込むので、裏まで見えるのが正しい見え方")
            }
            HLRow(title: "自分を追う") {
                    Menu(st.followXYZ ? "自分を追う（xyz のみ）" : st.followOn ? (st.followSlack < 1 ? "追う：いつも中心" : String(format: "追う：遊び %.0f°", st.followSlack)) : "自分を追う") {
                        Button("いつも中心（さんぽの自分中心と同じ）") { st.followOn = true; st.followSlack = 0; st.followHeading = true }
                        Button("奥に行ったら回す（手前の半分は自由）") { st.followOn = true; st.followSlack = 90; st.followHeading = false }
                        Button("自分を追う（xyz のみ：カメラが回り込む）") { st.followXYZ = true }
                        Button("自由（追わない）") { st.followKind = 0 }
                        Divider()
                        Toggle("進む向きも合わせる", isOn: $st.followHeading)
                    }.fixedSize().help("さんぽで歩く自分を、超球の手前に保つ。遊び：真ん中からどこまで自由に動けるか。0° ならいつも中心、90° なら奥（4D の裏）へ行きかけた時だけ回す")
                    if st.followKind != 0 {
                        slider("遊び", Binding(get: { st.followSlack }, set: { st.followSlack = $0.rounded() }), 0, 150, fmt: "%.0f°").hlw(120)
                        slider("戻す速さ", Binding(get: { st.followSpeed }, set: { st.followSpeed = $0 }), 0.2, 3, fmt: "%.1f").hlw(120)
                        slider("ゆるく回す", Binding(get: { st.followDrift }, set: { st.followDrift = $0 }), 0, 1, fmt: "%.2f").hlw(120)
                            .help("遊びの中でも、弱い力で少しずつ自分の方へ回り続ける。0 で遊びの中は止まる")
                        if st.followXYZ {
                            Toggle("全体像（ゆったり）", isOn: Binding(get: { st.followCalm }, set: { st.followCalm = $0; st.bump() })).hlToggle()
                                .help("カメラの動き出しをやわらかくして、回る速さに上限を付ける。ぴったり追わずに、自分が超球の中を動いていくのを ながめる（全体像をつかむ）。自分が超球の裏へ回りかけた時だけ、上限の 4 倍まで速く回って追う。切ると今までの追い方")
                            Toggle("往復はぐるっと", isOn: Binding(get: { st.followOrbit }, set: { st.followOrbit = $0; st.bump() })).hlToggle()
                                .help("自分が同じ直線の上を行ったり来たりしている時（w がつぶれた見え方で、アナ・カタを通る道など）は、カメラが左右に振られるのをやめて、その直線のまわりをゆっくり一方向に回る。直線から外れると、ふつうの追い方に戻る")
                            if st.followOrbit {
                                slider("回る速さ", Binding(get: { st.followOrbitDeg }, set: { st.followOrbitDeg = $0.rounded() }), 2, 20, fmt: "%.0f°/秒").hlw(150)
                            }
                            if st.followCalm {
                                slider("回る速さの上限", Binding(get: { st.followCalmMax }, set: { st.followCalmMax = $0.rounded() }), 2, 30, fmt: "%.0f°/秒").hlw(170)
                                    .help("カメラが回る速さの上限（度／秒）。小さいほど ゆったり。自分が裏へ回りかけた時は、この 4 倍まで")
                            }
                        }
                    }
            }
            HLRow(title: "4D の向き") {
                HLLiveAngleSlider(st: st, live: st.live, k: 0, name: "左右傾き W-X").hlw(170)
                    .help("W-X の傾き。＋で w（アナ）が x の＋（東）の方へ倒れる")
                HLLiveAngleSlider(st: st, live: st.live, k: 1, name: "前後傾き W-Y").hlw(170)
                    .help("W-Y の傾き。＋で w（アナ）が y の＋（北）の方へ倒れる")
                HLLiveAngleSlider(st: st, live: st.live, k: 2, name: "W-Z 傾き").hlw(170)
                    .help("W-Z の傾き。＋で w（アナ）が z の＋（天）の方へ倒れる")
            }
        }
    }
    /// 歩く：跡と道・今いる所・目印と極（見た目の細かい所は設定の「跡と道」）
    var panelTab1: some View {
        VStack(alignment: .leading, spacing: 6) {
            HLRow(title: "跡と道") {
                Toggle("歩いた跡", isOn: $st.walk).hlToggle()
                Toggle("予定の道", isOn: $st.planOn).hlToggle().disabled(!st.walk)
                    .help("決まった道（螺旋・回る輪・極めぐりなど）や自分の道（巡回）を歩いている時、これから進む道を光の点線で出す（点は進む向きへゆっくり流れ、先へ行くほど淡く）")
                Toggle("先に道を描く", isOn: $st.railOn).hlToggle().disabled(!st.walk)
                    .help("決まった道・自分の道の 1 周ぶんを、歩く前から薄赤の線で描く（太さは跡の太さ）。彗星はこの上を走り、歩いた所は白っぽい青緑に塗りかわる。「1 周で跡を消す」が入っていれば、1 周で薄赤へ戻る")
                Toggle("道を全部", isOn: $st.planLong).hlToggle().disabled(!st.walk || !st.planOn)
                    .help("ダイブで寄った時も、左上の地図と同じように予定の道の終わりまで矢印を出す（遠くは 4D の遠近で小さく詰まって見える）。切ると、彗星の先のほどよい長さまで")
            }
            HLRow(title: "今いる所") {
                Picker("", selection: $st.cursor) { Text("さんぽ").tag(0); Text("彗星").tag(1); Text("大彗星").tag(4); Text("巨大彗星").tag(3); Text("線の彗星").tag(2) }
                    .hlSeg(310).labelsHidden().disabled(!st.walk)
                    .help("今いる所の印。さんぽ：青緑と白の三重の輪。彗星：光で描く（白く飛んだ核と青緑のコマ、ぼけてすじの流れる尾）。大彗星：引きの絵では大きな光の玉の中に、白い頭と尾のふつうの彗星（どこにいるかひと目でわかる）。巨大彗星：光の玉をさらに大きく（ダイブ中の全体像でも目立つ）。大彗星・巨大彗星もダイブで寄るとふつうの彗星。線の彗星：線で描いた前の形")
                Toggle("座標", isOn: $st.coordOn).hlToggle().disabled(!st.walk)
                    .help("走行中の座標を右の画面の左上に（S³ の上の x・y・z・w、アナ極からの角度、いちばん近い極、速さ）。計器のように書きかわる")
                Toggle("色の配合", isOn: $st.mixOn).hlToggle().disabled(!st.walk || st.coordModel != 6)
                    .help("球面モデルが「なめらか」の時、自分のいる所を 4 色の絵の具の割合で右の画面の右下に（x² ＋ y² ＋ z² ＋ w² ＝ 1 なので、合計 100%）。＋ はあざやか、− はくすんだ色。左の玉はその場所の色。自分のまわりのもやも、その色で明るくなる")
            }
            HLRow(title: "目印・極") {
                Toggle("目印", isOn: $st.marksOn).hlToggle()
                    .help("球面さんぽで置いた目印。歩いて通った目印（チェックポイント）は塗りつぶしと ✓、まだの目印は輪")
                Picker("極", selection: $st.polesMode) { Text("出さない").tag(0); Text("通ると出る").tag(1); Text("いつも").tag(2) }
                    .pickerStyle(.segmented).hlw(210).font(.caption)
                    .help("8 つの極（アナ極・カタ極・東西南北・天・地）。通ると出る：歩いて通った極だけ ✓ つきで出てくる。いつも：全部出し、通った極は ✓")
                Toggle("通過のテロップ", isOn: $st.passOn).hlToggle()
                    .help("極のそばを通ると、左上に「Ana Pole（アナ極）通過」のように 3 秒ほど出す。スマホで動画を見ても読める大きさ。動画にも入る")
                Toggle("解説のテロップ", isOn: $st.noteOn).hlToggle()
                    .help("赤玉・紫玉へ近づいた時に、上の地図の下へ短い解説を出す。動画にも入る")
            }
        }
    }
    /// 左の球：見せ方を 1 つ選ぶと、その見せ方のスイッチだけが出る
    var panelTab2: some View {
        VStack(alignment: .leading, spacing: 6) {
            HLLine {
                Toggle("3D球アナロジー", isOn: Binding(get: { st.analogyOn }, set: { st.setAnalogy($0) })).hlToggle()
                    .help("入：左の 3D 球（x・y・縦 w）を右の超球のたとえにする（右の超球では w が 4 次元の奥＝真ん中へつぶれる）。切：初めから右の超球の z を消して、アナ極（w の＋）を z の先へ出した形で始める（初期位置もこの形。覚える）。右の z の札を押すと一時的に入れかえ。見せ方が 断面・影・両方・投影（回転）か、投影（新）・輪郭で z を捨てている時に効く")
                    .disabled(!st.zSwapOK)
            }
            HLLine {
                Text("見せ方").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: Binding(get: { st.lzw }, set: { if st.roundView { if st.lzw == 8 && $0 != 8 { st.roundEnd() } else if st.lzw != 8 && $0 == 8 { st.roundBegin() } }; st.lzw = $0; if $0 != 4 { st.zwMorph = 0 }; if $0 != 5 { st.d5CamOn = false; st.extraR = matrix_identity_double4x4; st.rot2L = matrix_identity_double3x3 }; st.zwEyeOn = false; if $0 == 3 || $0 == 8 { st.p3Capture() }; st.bump() })) { Text("断面").tag(0); Text("影（投影）").tag(1); Text("両方").tag(2); Text("投影（新）").tag(3); Text("投影（回転）").tag(4); Text("4D 変身").tag(5); Text("両方（新）").tag(6); Text("軸入れかえ").tag(7); Text("輪郭").tag(8) }
                    .hlSeg(720).labelsHidden()
                    .help("断面：z′＝0 で切った円（断面と交わらなくなると消える）。影：z の向きから見た影。輪は消えず、各層が平たい楕円体（パンケーキ）に。両方：断面の輪＋影を薄く。4D 変身：ふだんは 3D の球（x・y・w、輪は球殻の輪郭）。⇧ を押している間は、右の超球と同じ角度・同じ見え方（x・y・z、w は遠近）へ変身し、⇧＋横ドラッグで W-Z を回す。離すと 3D の球へ戻る（見る角度は右と同じ角度のまま、矢印は体の軸の今の向きで）。軸入れかえ：⇧ を押すたびに見える軸が x・y・w → y・z・w → z・x・w と入れかわる（いつも w と、ほかの 2 本。切る面が 0.35 秒で回る）。ドラッグは見えている 2 本と w の回転（W-X・W-Y・W-Z の 3 つ全部がドラッグで回せる）。絵は断面（前の組で回した角度は残るので、組を入れかえると輪が消えたりずれたりする）。輪郭：投影（新）と同じで、輪を影（パンケーキ）の外側の線で描く。W-Z で 0° はだ円、90° は正円の同心円（右の超球に近い見え方）になり、また回るとパンケーキに戻る。投影（新）：座標軸を出している時、左の球の x・y・z の札をクリックすると、その軸を捨てて、つぶれをそこへ移せる（⇧＋横ドラッグはつぶれている軸と w の回転に）。まっすぐの影（輪は本当の大きさで、上下が同じだけつぶれ、180° で裏返る）。見えない z の分は、右の超球の z が向いている向きそのものへ少しずらし（右の見る向きにいつもついていく）、手前ほど明るく。真ん中の大円は動かない。投影（回転）：⇧ で W-Z を回す間は「z を見る目」（y の所に z を出す。y の矢印が z に）で、輪は元の大きさのまま束ごと傾く。⇧ を離すと、元の x・y・w の目へなめらかに戻る（点線は輪の束の軸）。4 軸（斜め）：左の球も 4D で回して、1 本の軸を斜めに描く平行な影で写す（どの回転も右と対応）。座標軸を出している時は、左の球の x・y の札をクリックすると、その軸が z に化ける（y なら上下ドラッグ、x なら左右ドラッグが W-Z に。もう一度クリックで元へ）。W-Z だけなら右と対応、ほかの傾きも足すと少しずれる。各層の輪が、右の同じ色の球殻の奥行き（w′）と同じ高さに動く（右で手前に来て大きく見える層ほど、z(w) の矢印の向きへ）")
            }
            if st.lzw == 4 {
            HLLine {
                Text("投影（回転）で手を離すと").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: Binding(get: { st.zwBack }, set: { st.zwBack = $0; st.bump() })) { Text("つぶす").tag(1); Text("断面").tag(0); Text("超球の輪郭（試作）").tag(2) }
                    .hlSeg(300).labelsHidden().disabled(st.lzw != 4)
                    .help("z を見る目（⇧ で回す間・軸を化けさせた間）から戻る時の形。つぶす：輪は本当の大きさのまま、傾きを戻しながら真ん中の軸へ寄って、つぶれた形（影の赤道）に。断面：z＝0 の切り口に（大きく回したままだと外側の輪が消える）。超球の輪郭（試作）：つぶすを本物の影に。各層の影は厚み r·|sinθ| の平たいだ円体で、輪はその見えている外側の線（見る向きで形が変わる）。輪の束の外側は、いつも超球の影（半径 1 の球）にぴったり")
            }
            }
            if st.p3 {
            HLLine {
                Toggle("潰した時の遠近", isOn: Binding(get: { st.lPersp }, set: { st.lPersp = $0; st.bump() })).hlToggle().disabled(!st.p3)
                    .help("⇧ で潰した時（W-Z ±90°）、左の影は捨てた z の向きから見ているので、アナ側とカタ側の殻がぴったり重なる。その z の向きにも 4D と同じ遠近をつけて、z の＋側の殻を大きく・−側を小さくし、右の超球の玉ねぎを左でも見えるようにする。潰していない時は変わらない。z(w) の札で z を出している時（アナロジーを捨てるモード）は、捨てた z が右の 4D の目の向きなので、左が右の超球とまったく同じ写し方になる")
                Toggle("輪郭の外側をいつも円に", isOn: Binding(get: { st.outlineRound }, set: { st.outlineRound = $0; st.bump() })).hlToggle().disabled(st.lzw != 8)
                    .help("輪郭モードで、全部の輪を合わせた外側の形を、画面の上でのばしたり縮めたりしていつも正円（超球の影の大きさ）にする。ずらす演出がなければ外側はもともと正円なので、つぶれるのはずらした分。そのかわり中の輪が少しゆがむ。のばし・縮めは 0.5〜2 倍まで")
                Toggle("ずらす向きを止める", isOn: Binding(get: { st.hintFixed }, set: { st.hintFixed = $0; st.bump() })).hlToggle().disabled(!st.p3)
                    .help("投影（新）・輪郭で、輪をずらす向き（捨てた z の深さの代わり）を、⇧ を押した時の向きのまま止める。X-Y・W-Y・W-X の回転は z を変えないので、球殻はそれぞれの場所でこまのように回り、W-Z 90° の時のアナ・カタ（こまの軸）は止まったまま。これが 4D の本当の動き。切ると前の作り（ずらす向きも球といっしょに回る。回しても表と裏が同じ見え方）")
                Toggle("輪郭を正円の向きから見る", isOn: Binding(get: { st.roundView }, set: { st.roundView = $0; if $0 { st.roundBegin() } else { st.roundEnd() }; st.bump() })).hlToggle().disabled(st.lzw != 8)
                    .help("輪郭：左の球の見る向きを、輪が正円に見える向きへ自動で向ける。層の影（パンケーキ）はどれも同じ向きの、よこ r・r で厚みだけうすい形なので、厚みの向きから見ると全部の輪がゆがみのない正円（大きさ r）になる。ずらしは投影（新）と同じ。オンにした時と ⇧＋ドラッグ（形が変わる回転）の間は、すーっと正円の向きへついていく（矢印も一緒に回る）。ふつうのドラッグで回すと追いかけるのをやめる（かたまりの回転は、正円の向きから見ると打ち消されて見えないので）。もう一度正円にしたい時は ⇧＋ドラッグか、スイッチを入れ直す。スイッチを切る・ほかのモードへ移ると、入れる前の見る向きへ戻る。0° ではメントスの山を真上から見る形になり、高さの差は見えにくい")
            }
            }
            if st.lzw == 6 {
            HLLine {
                Text("両方（新）の内側の輪").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: Binding(get: { st.zwSink }, set: { st.zwSink = $0; st.bump() })) { Text("暗く").tag(0); Text("遠近").tag(1); Text("両方").tag(2) }
                    .pickerStyle(.segmented).hlw(170).labelsHidden().disabled(st.lzw != 6)
                    .help("両方（新）：太い輪は影の赤道（高さ w·cosθ＝右の球殻の奥行き、大きさはそのまま）で、W-Z で回すと球の内側へ入りこみ、180° でまた表へ。細い輪は断面（z′＝0 の切り口、表面のわく）。同じ層は細い線でつながる。⇧ を押している間は W-Z の世界線（y の所に z が入った x・z・w の世界）。⇧＋横ドラッグで W-Z を回すと、輪の束がかたまりのまま傾き、中心が大円をえがく。回したあとは離してもそのまま（輪の束も w の向きも傾いたまま）、⇧ をポンと押すと元の世界（つぶれた形）へ戻る。暗く：入りこんだ深さで暗く。遠近：カメラから見て奥の側ほど暗く")
                Toggle("右の見方で面も", isOn: Binding(get: { st.zwFace }, set: { st.zwFace = $0; st.bump() })).hlToggle().disabled(st.lzw != 6)
                    .help("⇧ で「右の見方」にした時、球殻をうすいガラスの面でも描く（右の超球とそっくりに）。左の見方へ戻ると面が消えて輪郭の輪だけになる")
            }
            }
            if st.lzw == 5 {
            HLLine {
                Text("4 軸で斜めにする軸").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: Binding(get: { st.proj4 }, set: { st.proj4 = $0; st.bump() })) { Text("まっすぐ").tag(1); Text("斜め").tag(0) }
                    .pickerStyle(.segmented).hlw(130).labelsHidden().disabled(st.lzw != 5)
                    .help("写し方。まっすぐ：見えない向きを直角に写す（右の超球と同じ考え方。全体の輪郭はいつも正円の球、回すと中の輪がだ円にゆがむ）。斜め：見取り図のような斜めの影（中の輪は円のまま、全体の輪郭が卵形に）")
                Picker("", selection: Binding(get: { st.obl4 }, set: { st.obl4 = $0; st.bump() })) { Text("x").tag(0); Text("y").tag(1); Text("z").tag(2); Text("w").tag(3) }
                    .pickerStyle(.segmented).hlw(160).labelsHidden().disabled(st.lzw != 5)
                    .help("4 軸（斜め）：左の球も右と同じ 4D の回転を全部かけて、選んだ軸を斜めに短く描く平行な影で 3D に写す（見取り図の奥行きと同じ）。球殻ごとに xy・xz・yz の 3 つの円。左の球の札をクリックしても選べる")
            }
            }
            if st.lzw == 5 {                                                // 4 軸（斜め）：4 次元らしい回転は w を使う 3 つ。3D の回転（x-y・x-z・y-z）は右の超球のドラッグで
                HLLine {
                    Text("4D の回転（w を使う 3 つ）").font(.caption).foregroundStyle(.secondary)
                    slider("左右 W-X", Binding(get: { st.wxDeg }, set: { st.wxDeg = $0; st.bump() }), -180, 180, axis: 0).hlw(190)
                        .help("x と w の面で回す（左の球の左右ドラッグと同じ）")
                    slider("前後 W-Y", Binding(get: { st.wyDeg }, set: { st.wyDeg = $0; st.bump() }), -180, 180, axis: 1).hlw(190)
                        .help("y と w の面で回す（左の球の上下ドラッグと同じ）")
                    slider("W-Z", Binding(get: { st.wzDeg }, set: { st.wzDeg = $0; st.bump() }), -180, 180, axis: 2).hlw(170)
                        .help("z と w の面で回す（⇧＋横ドラッグと同じ）")
                    Text("3D の回転は右の超球をドラッグ").font(.caption2).foregroundStyle(.secondary)
                }
                HLLine {
                    Text("4 軸の見やすさ").font(.caption).foregroundStyle(.secondary)
                    slider("斜めの長さ", Binding(get: { st.oblLen }, set: { st.oblLen = $0; st.bump() }), 0.15, 1.2, fmt: "%.2f").hlw(200)
                        .help("斜めに描く軸の長さ。短いほど右の超球の写し方に近く、回した時のゆがみ（ぐらつき）が小さい。長いほど 4 本目がよく見える")
                    slider("遠近", Binding(get: { st.persp4 }, set: { st.persp4 = $0; st.bump() }), 0, 1, fmt: "%.2f").hlw(170)
                        .help("見えない向き（写すと消える 4D の向き）の手前に来た球殻ほど大きく明るく、奥ほど小さく暗く（右の超球の遠近と同じ考え方）。0 でなし")
                }
            }
        }
    }
    /// 芯の面の名前：「芯 W-Y」の軸の文字を軸の色で（W 紫・X 赤・Y 緑・Z 青）。つないだ 1 つの Text
    func spineLabel(_ k: Int) -> Text {
        var t = Text("芯 ").foregroundColor(.secondary)
        for ch in HyperLabState.spineNames[max(0, min(5, k))] {
            let i = "XYZW".firstIndex(of: ch).map { "XYZW".distance(from: "XYZW".startIndex, to: $0) }
            t = t + Text(String(ch)).foregroundColor(i.map { HLSlider.axisColor($0) } ?? .secondary).bold()
        }
        return t.font(.caption)
    }
    /// ビーズの形（まる・細長・2D）：ビーズを選んだ時だけ出る小さな選び窓（輪切りは sliceGap、くし切りは wedgeLook）
    func beadShapeLine(_ kp: ReferenceWritableKeyPath<HyperLabState, Int>) -> some View {
        HLLine {
            Text("ビーズの形").font(.caption).foregroundColor(.secondary)
            Picker("", selection: Binding(get: { st[keyPath: kp] }, set: { st[keyPath: kp] = $0; st.cutOn = true; st.bump() })) { Text("まる").tag(9); Text("細長").tag(10); Text("2D").tag(12) }
                .hlSeg(200).labelsHidden()
                .help("まる：光る丸い玉。細長：輪の向きに少し細長い粒（点線のように）。2D：厚みのない平たい まるい粒を 切り口の面にそって寝かせる（横から見ると うすい線になって 面の傾きがわかる。3D のくし切りと相性がよい）")
        }
    }
    /// 切る：断面カット・ナイフ
    ///   くさびと平面は、どちらも「画面に固定・物体に固定・ポリゴンカット」から選ぶ（1 段目）。2 段目はその形の中身
    var panelTab3: some View {
        VStack(alignment: .leading, spacing: 6) {
            HLLine {
                Toggle("断面カット", isOn: Binding(get: { st.cutOn }, set: { on in st.cutOn = on; st.armPoly(); st.bump() })).hlToggle()
                    .help("超球を切って中をのぞく。くし切り（刃 2 枚。キャベツを切るように）・輪切り（刃 1 枚。4D の超平面でまっぷたつ）")
                // 輪切り：前の「平面」と「4D」を 1 つに。いつも画面に固定の 4D の刃（x′・y′・z′・w′）。固定のしかたを選ぶのは くさびだけ
                Picker("", selection: Binding(get: { st.cutKind == 0 ? 0 : st.cutKind == 3 ? 2 : 1 }, set: { k in
                    st.cutKind = k == 0 ? 0 : k == 2 ? 3 : 2
                    if k == 2 { st.moonCarve = true }                    // 三日月切りは 球でえぐる だけ（太陽で切るのは 2026-12-15 にお蔵入り）
                    st.cutOn = true; st.armPoly(); st.bump() })) {
                    Text("くし切り").tag(0); Text("輪切り").tag(1); Text("球でえぐる").tag(2) }
                    .pickerStyle(.segmented).hlw(210).labelsHidden()
                    .help("くし切り：刃 2 枚で、くし形に切り欠く（開き具合 180° で輪切りと同じ）。輪切り：刃 1 枚（4D の超平面。画面に固定で、玉を回すと切れる所が変わる）で玉をまっぷたつにして、半分を残す・切り口だけを見る。刃の向き x′・y′・z′ は前の「平面」（見えている向きで切る）、w′ は前の「4D」（見えない 4 つめの奥で切る）")
                if st.cutKind == 0 {
                    Picker("", selection: Binding(get: { st.cutKind == 2 ? 0 : st.cutRef }, set: { r in
                        if st.cutKind == 0 { st.cutRef = r; if r == 2 { st.cutOn = true; st.cutWDeg = 90 } }
                        else if r == 0 { st.cutKind = 2 } else { st.cutKind = 1; st.cutRef = r; if r == 2 { st.cutOn = true } }
                        st.armPoly(); st.bump() })) { Text("画面に固定").tag(0); Text("物体に固定").tag(1); Text("ポリゴンカット").tag(2); if st.cutKind == 0 { Text("3D").tag(3) } }
                        .hlSeg(st.cutKind == 0 ? 340 : 300).labelsHidden()
                        .help("画面に固定：見る人から見て同じ側を切る（回しても切り口は画面の同じ所）。物体に固定：超球に付いた向きで切る（回すと切り口も動く）。ポリゴンカット：押した時に手前を向いている所を切って、そのあとは超球に固定（もう一度押すと今の手前で切り直す）。3D（くし切りだけ）：絵の x・y・z 軸のまわりのくし切りで、殻も中の玉も全部同じ所を 3 次元のまま切る（芯の選び窓で軸、切り欠きの位置・開き具合で形）。くし切りは芯の面のまわりの角度で、どの殻も同じ経度を切る（すいかの 1 切れ）。平面は押した時の手前を向いた平面")
                }
            }
            HLLine {
                switch st.cutKind {
                case 0:
                    // 芯の面（物体に固定・ポリゴンカット・ナイフ）：小さな選び窓 1 つで。軸の色の名前
                    Menu {
                        Picker("", selection: Binding(get: { st.cutSpine }, set: { v in st.cutSpine = v; st.armPoly(); st.bump() })) {
                            Section("3D の軸のまわり（芯に w）") { ForEach(0..<3, id: \.self) { k in Text("芯 " + HyperLabState.spineNames[k] + "　（" + ["x", "y", "z"][k] + " 軸のまわり）").tag(k) } }
                            Section("4D らしい切り方（層ごとにずれる）") { ForEach(3..<6, id: \.self) { k in Text("芯 " + HyperLabState.spineNames[k]).tag(k) } }
                        }.pickerStyle(.inline).labelsHidden()
                    } label: { spineLabel(st.cutSpine) }                 // 選び窓のラベルは Text 1 つだけ描かれるので、つないだ 1 つの Text で
                    .menuStyle(.borderlessButton).fixedSize().disabled(st.cutRef == 0)   // 3D のくさびの時は、上の 3 つ（x・y・z 軸のまわり）が軸
                    .help("くし切りの芯（2 枚の切り口が合わさる面）。3D の「y 軸のまわり」は、4D では芯 W-Y。芯 W-X・W-Z は x・z 軸のまわりで殻をむく。芯 X-Y・X-Z・Y-Z は角度の面に w が入るので、アナ側とカタ側の殻で切れる所がずれる（ナイフは芯に w がある 3 つだけ）。画面に固定では使わない")
                    slider("切り欠きの位置", Binding(get: { st.cutRef == 2 ? (st.cutPhi * 180 / .pi).truncatingRemainder(dividingBy: 360) + (st.cutPhi < 0 ? 360 : 0) : st.cutAngDeg },
                                                   set: { if st.cutRef == 2 { st.cutPhi = $0 * .pi / 180; st.bump() } else { st.cutAngDeg = $0 } }), 0, 360, fmt: "%.0f°").disabled(!st.cutOn)   // ポリゴンカットは中心の経度
                    slider("開き具合", Binding(get: { st.cutWDeg }, set: { st.cutWDeg = $0.rounded() }), 10, 300, fmt: "%.0f°").disabled(!st.cutOn)
                case 3:                                                   // 三日月切り：4D の太陽で照らされて、しかも見える所だけ
                    // 4D の太陽・3D の太陽で切るのは わかりにくかったので お蔵入り（コードは残す）。三日月切りは いつも 球でえぐる
                    Color.clear.frame(width: 0, height: 0).onAppear { if !st.moonCarve { st.moonCarve = true; st.bump() } }
                        .help("4D の太陽：4D の目から見た 4 次元の三日月（4D の奥の半分は消える）。3D の太陽：画面に描いた 3D の絵で照らして切る（4D の表と裏は同じ所に重なっているので、4 次元の裏側も残る。殻 1 枚ずつが ふつうの月の形）")
                    slider("満ち欠け", Binding(get: { st.moonPhase }, set: { st.moonPhase = $0; st.moonPlay = false; st.bump() }), 0, 360, fmt: "%.0f°")
                        .help(st.moonCarve ? "えぐる球のずれ。0° 外で触れるだけ（えぐらない）・90° 半分ほど重なる・180° 真ん中（大きさ 1 以上なら全部えぐれる）。180° を越えると反対の側から" : "4D の太陽の位置。0° 満月（太陽が 4D の目のうしろ）・90° 半月・180° 新月・270° 反対側の半月")
                    Toggle("満ち欠けを再生", isOn: Binding(get: { st.moonPlay }, set: { st.moonPlay = $0; st.bump() })).hlToggle()
                        .help("太陽を自動で回して、満ち欠けをくり返す（1 周 15 秒）")
                    Picker("", selection: Binding(get: { st.moonRef }, set: { st.moonRef = $0; st.meteorClear() })) { Text("画面に固定").tag(0); Text("物体に固定").tag(1) }
                        .pickerStyle(.segmented).hlw(200).labelsHidden()
                        .help("太陽の置き方。画面に固定：見る人から見た向きに太陽を置く（球を回しても、光はいつも同じ角度から当たる）。物体に固定：x′・y′・z′ の軸の向き（球といっしょに回る）")
                    if st.moonRef == 0 {
                        Picker("", selection: Binding(get: { HyperLabState.moonPresets.firstIndex { abs($0.1 - st.moonAz) < 0.5 && abs($0.2 - st.moonEl) < 0.5 } ?? -1 },
                                                      set: { i in if i >= 0 { let p = HyperLabState.moonPresets[i]; st.moonAz = p.1; st.moonEl = p.2; st.meteorClear() } })) {
                            ForEach(0..<HyperLabState.moonPresets.count, id: \.self) { i in Text(HyperLabState.moonPresets[i].0).tag(i) } }
                            .pickerStyle(.segmented).hlw(300).labelsHidden()
                            .help("太陽の向き（見る人から見て）。手前：正面から光が当たる・奥：逆光・左右上下：横から")
                        slider("横の向き", Binding(get: { st.moonAz }, set: { st.moonAz = $0; st.meteorClear() }), 0, 360, fmt: "%.0f°")
                            .help("0° 手前・90° 右・180° 奥・270° 左")
                        slider("縦の向き", Binding(get: { st.moonEl }, set: { st.moonEl = $0; st.meteorClear() }), -90, 90, fmt: "%+.0f°")
                            .help("+90° 上・−90° 下")
                    } else {
                    HLAxisSeg(items: [("x′", 0), ("y′", 1), ("z′", 2)], sel: Binding(get: { st.moonAxis }, set: { st.moonAxis = $0; st.meteorClear() }))
                        .help("太陽が回る向き：w′（4D の目の向き）と この軸の面の中で太陽が回る。明暗の境目が この軸の向きから満ち欠けする")
                    }
                    if st.moonCarve {
                        // 3D でえぐる・4D でえぐるの選び方は 2026-12-15 にパネルから外した（3D でえぐるだけで十分。4D のコードは残す）
                        Color.clear.frame(width: 0, height: 0).onAppear { if st.moonCarve4D { st.moonCarve4D = false; st.bump() } }
                        if st.moonCarve4D {
                            slider("4D の向き", Binding(get: { st.moonCarveW }, set: { st.moonCarveW = $0; st.bump() }), 0, 90, fmt: "%.0f°")
                                .help("えぐる球が来る向き。0°：横（太陽と反対の向き）から・90°：4D の目の側（w′）から（穴は絵の真ん中から あらわれる）")
                        }
                        slider("えぐる球の大きさ", Binding(get: { st.moonCarveR }, set: { st.moonCarveR = $0; st.bump() }), 0.2, 1.6, fmt: "×%.2f")
                            .help("えぐる球の半径（超球の 3D の絵の大きさを 1 として）。1 より小さいと 小さな球でえぐった くぼみ、大きいと 細い三日月")
                        slider("芯を残す", Binding(get: { st.moonCore }, set: { st.moonCore = $0; st.bump() }), 0, 0.95, fmt: "%.2f")
                            .help("えぐる球の中でも、真ん中から この割合（絵の半径を 1 として）より内側の殻は消さない。外の殻だけが丸くくりぬかれて、穴から中の色つきの殻が丸ごと見える（地球の断面図のように）")
                        if !st.moonCarve4D {
                            Picker("", selection: Binding(get: { st.moonSect }, set: { st.moonSect = $0; st.bump() })) {
                                Text("断面なし").tag(0); Text("表の断面").tag(1); Text("裏の断面").tag(2); Text("両方").tag(3) }
                                .pickerStyle(.segmented).hlw(300).labelsHidden().disabled(st.coordModel == 6)
                                .help("えぐれた球面に、殻が通る所を殻の色の帯で描く（玉ねぎの輪切り）。3D の絵では 4D の表と裏の殻が同じ所に重なっているので、表（4D の手前）・裏（4D の奥）・両方から選ぶ")
                            if st.moonSect > 0 {
                                Toggle("すき間を黒く", isOn: Binding(get: { st.moonSectGap }, set: { st.moonSectGap = $0; st.bump() })).hlToggle()
                                    .help("断面の帯と帯のあいだを黒く塗る（切：うすいガラス）")
                            }
                            Picker("", selection: Binding(get: { st.moonEdge }, set: { st.moonEdge = $0; st.bump() })) {
                                Text("線なし").tag(0); Text("光る線").tag(1); Text("ネオン").tag(2); Text("ビーズ").tag(3); Text("リボン").tag(4); Text("スペースリボン").tag(5) }
                                .pickerStyle(.segmented).hlw(400).labelsHidden().disabled(st.coordModel == 6)
                                .help("クレーター（えぐった所）で殻が切れたふちを、いつもの切り口の見た目で描く。光る線・ネオン・ビーズは殻ごとのふちの輪、リボンはふちのすぐそばの殻を その殻の色の濃い帯に")
                            Toggle("ミラーボール（推奨）", isOn: Binding(get: { st.moonInner }, set: { st.moonInner = $0; st.bump() })).hlToggle()
                                .help("クレーターの穴ごしに見える殻を濃くして、空洞の殻の内側の壁（おわんの内側）が奥に見えるように。切：穴のまわりと同じすりガラス")
                        }
                        if !st.moonCarve4D {
                            HStack(spacing: 8) {
                                Button("☄️ 隕石を落とす") { st.meteorClick = CGPoint(x: 0.5 + Double.random(in: -0.12...0.12), y: 0.5 + Double.random(in: -0.12...0.12)); st.bump() }
                                    .help("超球の真ん中あたりへ隕石を落とす：飛んできて ドカン、その所にクレーターが広がる（深さと大きさは 満ち欠け・えぐる球の大きさ と同じ）")
                                Toggle("クリックで落とす", isOn: Binding(get: { st.meteorArm }, set: { st.meteorArm = $0; st.bump() })).hlToggle()
                                    .help("入：超球をクリックすると、その所へ隕石が落ちる（ドラッグで回すのはそのまま）")
                                Button("元の向きへ") { st.meteorClear() }.disabled(st.meteorDir == nil)
                                    .help("隕石のクレーターをやめて、太陽の向き・満ち欠けで決まる いつものクレーターへ戻す")
                            }
                            HStack(spacing: 8) {
                                slider("a 進む向き", Binding(get: { st.moonEllA }, set: { st.moonEllA = $0; st.bump() }), 0.2, 4, fmt: "%.2f").hlw(170)
                                    .help("だ円体でえぐる：a·x² ＋ b·y² ＋ c·z² ＝ r²。x は進む向き（隕石は飛んできた向き、それ以外は えぐる向き）。大きいほど その向きに うすく（半径 r／√a）")
                                slider("b 地面", Binding(get: { st.moonEllB }, set: { st.moonEllB = $0; st.bump() }), 0.2, 4, fmt: "%.2f").hlw(170)
                                    .help("y は地面を走る向き（隕石の道を表面にうつした向き。まっすぐ当たった時・隕石でない時は 絵の上）。小さいほど その向きに長いみぞ")
                                slider("c 横", Binding(get: { st.moonEllC }, set: { st.moonEllC = $0; st.bump() }), 0.2, 4, fmt: "%.2f").hlw(170)
                                    .help("z は横の向き（x と y に垂直）")
                                Button("球") { st.moonEllA = 1; st.moonEllB = 1; st.moonEllC = 1; st.bump() }
                                    .disabled(st.moonEllA == 1 && st.moonEllB == 1 && st.moonEllC == 1)
                                    .help("a・b・c を 1 にもどす（球でえぐる）")
                            }
                        }
                        Toggle("反転（えぐり取った かたまりを残す）", isOn: Binding(get: { st.moonShadow }, set: { st.moonShadow = $0; st.bump() })).hlToggle()
                            .help("削る側と削られる側を入れかえる：えぐる球の中だけを残して、ほかを消す（えぐりまくるの時は、どの穴のかたまりも残る）。前の「影の太陽」と同じしくみ")
                        HLLine {
                            Toggle("えぐりまくる", isOn: Binding(get: { st.carveMany }, set: { st.carveMany = $0; st.bump() })).hlToggle()
                                .help("隕石を落とす（超球をクリック）たびに、前の穴を残して 穴を増やす（最大 16 こ。古い穴から消える）。穴ごしの殻は ミラーボール（穴から殻の内側）の見せ方で。ふちの線・断面の帯・光る膜は 今の穴だけ")
                            if st.carveMany {
                                Button("穴を残す") { st.carvePinReq = true; st.bump() }.help("今のえぐる球の穴を残す（満ち欠け・太陽の向きで動かしてから、また残せる）")
                                Button("1 つ戻す") { if !st.carveList.isEmpty { st.carveList.removeLast(); st.bump() } }.disabled(st.carveList.isEmpty)
                                Button("全部消す") { st.carveList = []; st.bump() }.disabled(st.carveList.isEmpty)
                                Text("\(st.carveList.count)/\(HyperLabState.carveMax)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                        Toggle("えぐった面を光らせる", isOn: Binding(get: { st.moonCarveGlow }, set: { st.moonCarveGlow = $0; st.bump() })).hlToggle()
                            .help("えぐった球面を、エネルギーの球のように うっすら光らせる（えぐれのふちほど明るく）")
                    }
                    Toggle("太陽の光で塗る", isOn: Binding(get: { st.moonLight }, set: { st.moonLight = $0; st.bump() })).hlToggle()
                        .help("照らされた所は明るく、影は暗く。本物の月のように、色ではなく明暗で 立体の三日月の形が見える")
                    if st.moonLight {
                        slider("くっきり", Binding(get: { st.moonHard }, set: { st.moonHard = $0; st.bump() }), 0, 1, fmt: "%.2f")
                            .help("0：ふつうの球のような やわらかい陰影・1：白と黒に くっきり分かれる")
                        slider("影のトーン", Binding(get: { st.moonTone }, set: { st.moonTone = $0; st.bump() }), 0, 1, fmt: "%.2f")
                            .help("0：影の側は切り取る（いつもの三日月切り）。上げると、影の側を切らずに 暗いシルエットとして残す（地球照のように）")
                        Toggle("月の色", isOn: Binding(get: { st.moonGray }, set: { st.moonGray = $0; st.bump() })).hlToggle()
                            .help("殻の虹色をやめて、月の灰色 1 色に。明暗だけで形が読める")
                    }
                    if !st.moonCarve {                                    // 影の太陽（反転）は太陽で切る時だけ（お蔵入り）
                    Toggle("影の太陽", isOn: Binding(get: { st.moonShadow }, set: { st.moonShadow = $0; st.bump() })).hlToggle()
                        .help("反転：太陽に照らされた所を切り取って、影の側を残す")
                    }
                    if !st.moonCarve {
                    Toggle("見える側だけ", isOn: Binding(get: { st.moonSee }, set: { st.moonSee = $0; st.bump() })).hlToggle()
                        .help("入：右の超球の 4D の目から見える側だけ（本当の 4 次元の三日月）。切：照らされた半分ぜんぶ（4D の半球）")
                    Toggle("つのの輪", isOn: Binding(get: { st.moonRing }, set: { st.moonRing = $0; st.bump() })).hlToggle().disabled(!st.moonSee || st.coordModel == 6)
                        .help("明暗の境目と見えるふちが交わる所（3D の月の 2 つの「つの」）を光る輪で。4D では つのが輪になる")
                    }
                case 1:
                    if st.cutRef == 0 {
                        HLAxisSeg(items: [("手前", nil), ("右", nil), ("上", nil)], sel: Binding(get: { st.planeDir }, set: { st.planeDir = $0; st.cutOn = true; st.bump() }))
                            .help("切る平面の向き（画面に固定）：見る人から見て、その側を消す")
                    } else if st.cutRef == 1 {
                        HLAxisSeg(items: [("x", 0), ("y", 1), ("z", 2)], sel: Binding(get: { st.planeAx }, set: { st.planeAx = $0; st.cutOn = true; st.bump() }))
                            .help("切る平面の向き（物体に固定）：その軸のプラス側を消す（左は球と一緒に傾く）")
                    }
                    slider("切り口の位置", Binding(get: { st.cutPos }, set: { st.cutPos = $0; st.cutSweep = false; st.bump() }), -1, 1, fmt: "%+.2f", axis: st.cutRef == 1 ? st.planeAx : nil)
                    Toggle("自動で動かす", isOn: Binding(get: { st.cutSweep }, set: { st.setSweep($0) })).hlToggle()
                        .help("切り口をゆっくり行ったり来たりさせる（MRI の輪切りのように）")
                default:
                    HLAxisSeg(items: [("x′", 0), ("y′", 1), ("z′", 2), ("w′", 3)], sel: Binding(get: { st.cut4Axis }, set: { st.setCutAxis($0); st.cutOn = true; st.bump() }))
                        .help("4D で切る向き（超平面に垂直な軸）。w′：見る人の 4 次元の奥行きの向き。x′・y′・z′：層を積んだ向きと直角に切るので、殻が円になって積み重なる（左の輪を積んだ球のアナロジー）。4D で回すと斜めの切断にも")
                    slider(["x′", "y′", "z′", "w′"][max(0, min(3, st.cut4Axis))] + " の位置", Binding(get: { st.cutPos }, set: { st.cutPos = $0; st.cutSweep = false; st.cutFollow = false; st.bump() }), -1, 1, fmt: "%+.2f", axis: st.cut4Axis)
                    Toggle("自動で動かす", isOn: Binding(get: { st.cutSweep }, set: { st.setSweep($0) })).hlToggle()
                        .help("切り口をゆっくり行ったり来たりさせる（MRI の輪切りのように）")
                    Toggle("歩いている所を追いかける", isOn: Binding(get: { st.cutFollow }, set: { st.setFollow($0) })).hlToggle()
                        .help("追いかけ輪切り：刃の位置が 彗星（歩いている所）を追いかけて、いつも彗星のいる所で切る。彗星と 刃のそばの跡・予定の道・矢印は いつも切り口の球の上に。刃の軸の極に近づくと球は小さく、赤道で大きく")
                }
            }
            if st.cutKind == 0 {
                HLLine {
                    Toggle("切り口だけ", isOn: Binding(get: { st.wedgeOnly }, set: { st.wedgeOnly = $0; st.cutOn = true; st.bump() })).hlToggle()
                        .help("くし切りの 2 枚の切り口だけを取り出して見る（画面に固定・物体に固定・ポリゴンカット・3D）。画面に固定は 見る人から見た向きで切るので、切り口は 3D と同じ平らな板 2 枚で、見る向きを回すと 板は画面について回り もようが流れる。3D のくし切りは 絵の軸のまわりで切るので、切り口はいつも平らな板 2 枚で、4D で回すと 板の上のもようが流れる。超球面をくし切りにした切り口は、半球のドーム 2 枚が ふちの大円でつながった形。ふだんの向きでは 平らな板 2 枚（開いた本）に見えるが、4D の向き（左右傾き W-X など）で回すと 半球にふくらむ。開き具合 180° で、2 枚がぴったり 1 つの球になる")
                    Picker("", selection: Binding(get: { st.wedgeFaceNone && !st.wedgeOnly ? -1 : HyperLabState.isBead(st.wedgeLookNow) ? 9 : st.wedgeLookNow }, set: { v in if v < 0 { st.wedgeFaceNone = true } else { st.wedgeFaceNone = false; st.wedgeLook = v == 9 && HyperLabState.isBead(st.wedgeLook) ? st.wedgeLook : v }; st.cutOn = true; st.bump() })) {
                        if !st.wedgeOnly { Text("なし").tag(-1) }
                        Text("黒").tag(0); Text("ガラス").tag(1); Text("帯だけ").tag(2); Text("宇宙").tag(3); Text("リボン").tag(7); Text("スペースリボン").tag(11); Text("ビーズ").tag(9) }
                        .hlSeg(st.wedgeOnly ? 500 : 550).labelsHidden().disabled(st.coordModel == 6)
                        .help("くし切りの切り口の見た目（画面に固定・物体に固定・ポリゴンカット・3D。切り口だけの時も、本体を切った時も）。なし：切り口の面を描かず、殻が切れ目で終わるだけ（本体を切った時だけ）。スペースリボン：切り口の面にそって寝た 光るふちの帯（横から見ると うすい）。ビーズの形は下で選ぶ（まる・細長・2D）。黒：殻と殻のすき間を黒でふさぐ。ガラス：すき間はうすいガラス。帯だけ：殻の帯だけ。宇宙：面を描かず、殻が切り口で終わる切れ目だけを細く光らせる（殻は厚さのない膜なので、本当はこれだけ）。リボン：切れ目のまわりの殻を うすい帯で残す（両はしの光るふちと まん中の光る芯）。ビーズ：切れ目の線に、丸を糸に通したようにならべる。宇宙・リボン・ビーズは、経度・円錐・正 120 胞体の線も出る。なめらかは 色まぜのまま")
                }
                if !(st.wedgeFaceNone && !st.wedgeOnly) && HyperLabState.isBead(st.wedgeLookNow) { beadShapeLine(\.wedgeLook) }
                HLLine {
                    Toggle("ミラーボール", isOn: Binding(get: { st.wedgeInner }, set: { st.wedgeInner = $0; st.cutOn = true; st.bump() })).hlToggle()
                        .disabled(!(st.cutRef == 0 || st.cutRef == 3))
                        .help("球でえぐるの「ミラーボール」（穴から殻の内側を見せる）と同じ見せ方：切れ目ごしに見える殻を濃く、殻の内側は おわんの内側の色に。切り口の面「なし」と合わせると えぐるモードに近い。画面に固定・3D のくし切りだけ")
                }
            }
            if st.cutKind == 3 && !st.moonCarve {                         // 三日月切り：2 枚の境目に、くし切りと同じ切り口の見た目
                HLLine {
                    Text("境目").foregroundStyle(.secondary)
                    Picker("", selection: Binding(get: { st.wedgeFaceNone ? -1 : HyperLabState.isBead(st.wedgeLookNow) ? 9 : st.wedgeLookNow }, set: { v in if v < 0 { st.wedgeFaceNone = true } else { st.wedgeFaceNone = false; st.wedgeLook = v == 9 && HyperLabState.isBead(st.wedgeLook) ? st.wedgeLook : v }; st.bump() })) {
                        Text("なし").tag(-1); Text("黒").tag(0); Text("ガラス").tag(1); Text("帯だけ").tag(2); Text("宇宙").tag(3); Text("リボン").tag(7); Text("スペースリボン").tag(11); Text("ビーズ").tag(9) }
                        .hlSeg(520).labelsHidden().disabled(st.coordModel == 6)
                        .help("三日月の 2 枚の境目（明暗の境目・見えるふち）の見た目。くし切りの切り口と同じ（設定もくし切りと共通）。なし：殻が境目で終わるだけ")
                }
                if !st.wedgeFaceNone && HyperLabState.isBead(st.wedgeLookNow) { beadShapeLine(\.wedgeLook) }
            }
            if st.cutKind == 2 {
                HLLine {
                    Picker("", selection: Binding(get: { st.cut4Keep }, set: { st.cut4Keep = $0; st.cutOn = true; st.bump() })) { Text("半分を残す").tag(1); Text("切り口だけ").tag(0) }
                        .hlSeg(180).labelsHidden()
                        .help("切り口だけ：超平面で切った切り口（球）だけを見る。半分を残す（前の「ばっさり」）：4D の超平面で玉全体をまっぷたつにして、半分（超平面の手前の側を消して、残りの側）を見る。切り口の面は、切り口の球と同じしまで塗り分ける。4D で回すと、斜めにばっさり")
                    if st.cut4Keep == 0 {
                        Toggle("立体の球", isOn: Binding(get: { st.cut4Solid }, set: { st.cut4Solid = $0; st.bump() })).hlToggle()
                            .help("4D の超球を超平面で切った切り口は、本当に球。中身のつまった立体の球で描き、殻の所は殻の色の帯、殻と殻のあいだは黒いつやつやに塗り分ける。右の画面をドラッグすると、球をつまんで 3D にぐるぐる回せる（はなすと勢いで回り続ける）。切ると線だけの前の描き方")
                        Toggle("くるくる", isOn: Binding(get: { st.sliceSpin }, set: { st.sliceSpin = $0; st.bump() })).hlToggle().disabled(!st.cut4Solid)
                            .help("切り口の球が、ひとりでにゆっくり回り続ける")
                        Toggle("中から見る", isOn: Binding(get: { st.sliceInside }, set: { st.sliceInside = $0; st.bump() })).hlToggle().disabled(!st.cut4Solid)
                            .help("断面プラネタリウム：切り口の球の真ん中にカメラを置いて、内がわを見回す。ドラッグで空をつまんで回せる。切り口を動かすと、輪が 2 つの極へ流れて消える（球が小さくなっても、空は空いっぱいのまま）")
                    }
                    // 形だけを選ぶ（通常と宇宙の姿は 宇宙モードで自動に入れかわる）：帯だけ ⇔ 宇宙の線、ステンド ⇔ 宇宙ステンド は同じ形の 2 つの姿
                    Picker("", selection: Binding(get: { st.cutFaceNone && st.cut4Keep == 1 ? -1 : st.sliceGap == 5 ? 4 : HyperLabState.isBead(st.sliceGap) ? 9 : st.sliceGap }, set: { v in if v < 0 { st.cutFaceNone = true } else { st.cutFaceNone = false; st.sliceGap = v == 9 && HyperLabState.isBead(st.sliceGap) ? st.sliceGap : v }; st.bump() })) {
                        if st.cut4Keep == 1 { Text("なし").tag(-1) }
                        Text("黒").tag(0); Text("ガラス").tag(1); Text("帯だけ").tag(2); Text("線").tag(3); Text("リボン").tag(7); Text("スペースリボン").tag(11); Text("ビーズ").tag(9); Text("ホップ").tag(8); Text("ネオン").tag(6); Text("ステンド").tag(4) }
                        .hlSeg(st.cut4Keep == 1 ? 720 : 670).labelsHidden().disabled(st.cut4Keep == 0 && !st.cut4Solid)
                        .help("なし（半分を残す時だけ）：切り口の面を描かず、殻が刃の所で切れて終わるだけ（中の殻がそのまま見える）。どの形も、宇宙モードの時は 宇宙の姿（自分で光る）、ふだんは 通常の姿（光の当たった物の質感）に自動で入れかわる。線：宇宙は細く光る線、通常は 光らない色の線と つやの点。リボン：光の当たった布の帯（宇宙では ばっさりの面の上で少しすける）。スペースリボン：光るふちの線と粒のリボン（どちらのモードでも）。ビーズの形は下で選ぶ（まる・細長・2D）。ステンド ⇔ 宇宙ステンド。ビーズ：通常は つやのある玉、宇宙は またたく星。リボン：通常は つやのある布の帯、宇宙は細く光る帯。ネオン：通常は 色ガラスの管、宇宙は光る管。ホップ：通常は つやのある玉、宇宙は ぼんやり光る星。黒：宇宙では夜空の色。ガラス：宇宙では 奥の星がよく透ける。\n切り口の殻と殻のすき間：黒（つやつやの黒でふさぐ）・ガラス（すける光。奥の面のしまも見える）・帯だけ（すき間もふちも描かない。殻が切り口を通る所だけなので、いちばん本物に近い。形は目と脳がおぎなう）・宇宙（殻は厚さのない膜なので本当は切り口の面はできない。面を描かず、殻が刃で終わる切れ目（輪）を細く光らせ、網目の線が刃を貫く所は光る粒に。宇宙モードのままで切った本当の姿。ばっさりでも切り口だけでも同じ）・リボン（宇宙の切り口を、刃を 2 ％ の厚さのうすい板にして見る。殻の切れ目は、両はしの光るふちとまん中の光る芯のうすい帯に、網目の線は帯を渡るはしごの段に。ばっさりの面も同じ）・ビーズ（宇宙・リボンと同じ 殻の切り口の輪を、くっきりした丸を糸に通したように ならべて描く。色は殻の色。経度・円錐・正 120 胞体の線も 丸の列に）・ホップ（S³ をすき間なくうめる ホップの輪（たがいに 1 回ずつからみあった大円）を 3000 本描いておいて切る。輪は線なので、切り口では 1 本が 2 つの光る点に。同じ色の 2 つは同じ輪の仲間。刃を動かすと 2 つずつダンスして、くっついて消えたり生まれたりする。4D の向きから光を当てて、昼の側は明るく夜の側はほんのり）・ネオン（宇宙の輪を、アナロジー球のような太い光る管に。ばっさりから引きはがしても、ネオンのまま球に広がる）・ステンド（ステンドグラスの球。殻ごとの色ガラスを、殻の網目（経度・緯度）の続きの鉛の枠で区切る。本当の殻の切れ目は光る線。宇宙モードで星といっしょに）・宇宙ステンド（本物だけでできたステンドグラス。鉛の枠は殻の本当の切り口（中に光る芯）と、網目の線を殻から殻へのばした座標の面の切り口。ガラスの板は、となりの殻と殻のあいだの層の切り口で、色は座標の値でなめらかに変わる。枠が交わる宝石は、網目の線が切り口を貫く点（宇宙の光る粒と同じ所）。ガラスはうすく、後ろの宇宙と、切り口の中の星が透ける）")
                }
                if !(st.cutFaceNone && st.cut4Keep == 1) && HyperLabState.isBead(st.sliceGap) && st.coordModel != 6 { beadShapeLine(\.sliceGap) }
            }
            if st.cutKind == 0 || (st.cutKind == 2 && st.cut4Keep == 1) {
                HLLine {
                    Toggle("分ける", isOn: Binding(get: { st.cutSplit }, set: { st.setSplit($0) })).hlToggle().disabled(!st.cutOn)
                        .help(st.cutKind == 0 ? "切った 1 切れを消さずに、するっと外へ引き出す（すいかの 1 切れを引き出すように）。切ると、するっと元へもどる。本体の切り口と 1 切れの切り口は同じ形" : "ばっさり切った反対の半分を消さずに、するっと外へずらす（りんごを半分に切って、両方の切り口を見るように）。切ると、するっと元へもどる")
                    slider("分ける距離", Binding(get: { st.cutPull * 100 }, set: { st.setPull($0 / 100) }), 0, 100, fmt: "%.0f%%").disabled(!st.cutOn)
                }
            }
            if st.cutKind == 2 && st.cut4Keep == 1 {
                HLLine {
                    Text("切り口").font(.caption).foregroundStyle(.secondary)
                    Picker("", selection: Binding(get: { st.cutFlat }, set: { st.cutFlat = $0; st.bump() })) { Text("遠近").tag(false); Text("平ら").tag(true) }
                        .hlSeg(120).labelsHidden().disabled(!st.cutOn || st.cut4Axis == 3)
                        .help("遠近：4D の遠近のまま（w の手前は大きく、奥は小さく写るので、真ん中からずれて切ると切り口がレンズのようにふくらむ）。平ら：殻を刃の向きにだけ少しすべらせて、切り口を平らに（横から見ると 1 本の線）。殻は丸いまま。真ん中で切る時と w′ で切る時は、もともとまっすぐなので変わらない")
                }
            }
            HLLine {
                Toggle("ナイフ（K）", isOn: Binding(get: { st.knifeOn }, set: { st.knifeOn = $0; if !$0 { st.knifeLon = nil; st.knifeDown = false }; st.bump() })).hlToggle()
                    .help("ナイフモード：右の超球をドラッグすると、芯の面のまわり（ふだんは y 軸のまわり）にその角度から切れていく（ポリゴンカットと同じ、どの殻も同じ経度）。その間ドラッグで見る向きは回さない。もう一度 K で戻る")
                Picker("", selection: $st.knifeMove) { Text("引いて広げる").tag(false); Text("付いてくる").tag(true) }
                    .pickerStyle(.segmented).hlw(190).labelsHidden().disabled(!st.knifeOn)
                    .help("引いて広げる：押した所からドラッグした所までが切れていく。付いてくる：開き具合ぶんの切り欠きがナイフと一緒に動く")
            }
            HLRow(title: "自分地図") {                                   // ダイブの自分地図だけを、手前から自分まで 球でえぐる（右の大きな絵は切らない）
                Toggle("えぐる 👁", isOn: Binding(get: { st.naviCarve }, set: { st.naviCarve = $0; st.bump() })).hlToggle()
                    .help("自分地図を、手前から自分（真ん中）まで 球でえぐって中をのぞく（自分地図の右下の目のボタンと同じ）")
                Picker("", selection: Binding(get: { st.naviCarveCyl }, set: { st.naviCarveCyl = $0; st.bump() })) { Text("球＋円柱").tag(true); Text("球だけ").tag(false) }
                    .pickerStyle(.segmented).hlw(150).labelsHidden().help("えぐる形。球＋円柱：自分に接する球から、手前（カメラの方）へ同じ半径の円柱をのばす（手前が全部抜けて、丸い窓から自分が見える）。球だけ：球の中だけ")
                slider("半径", Binding(get: { min(1, st.naviCarveR) }, set: { st.naviCarveR = $0; st.bump() }), 0.05, 1, fmt: "×%.2f").hlw(170)
                    .help("えぐる球の半径（地図の玉の半径を 1 として）。球のいちばん奥が いつも自分にちょうど接する。小さいと細い穴、1 で玉と同じ大きさ、大きいほど平らに近い（真ん中で平らに切る）")
                Picker("", selection: Binding(get: { st.naviCarveEdge }, set: { st.naviCarveEdge = $0; st.bump() })) { Text("ふちなし").tag(0); Text("リボン").tag(1) }
                    .pickerStyle(.segmented).hlw(140).labelsHidden().help("えぐった穴のふち：リボン＝ふちのすぐ外の殻を 濃い帯に")
                Toggle("おわんの色", isOn: Binding(get: { st.naviCarveBowl }, set: { st.naviCarveBowl = $0; st.bump() })).hlToggle()
                    .help("穴から見える殻の内側を、おわんのように少し暗い色に（球でえぐるのミラーボールと同じ）")
            }
        }
    }
    /// 球層を選んで見せる：番号のボタン（色はその球層の色）を押して、出す・消す。何枚でも選べる
    @ViewBuilder var pickRow: some View {
        let n: Int = max(2, st.layers), c: Int = st.pickCount
        HLRow(title: "見せる球層") {
            Toggle("えらんだ球層だけ", isOn: Binding(get: { st.pickOn }, set: { on in
                st.pickOn = on
                if on && st.pickSet.isEmpty { st.pickSet = [1, n, c] }     // はじめて使う時：アナのまわり・赤道・カタのまわり
                st.bump()
            })).hlToggle().disabled(!st.pickWorks)
                .help("球層を番号で選んで、選んだものだけを見せる（ダイブ・地図・左の球・切り口も）。形が 緯度・両方・全部 の時")
            if st.pickOn && st.pickWorks {
                Button("◀") { st.pickShift(-1) }.help("選んだ球層を、まとめて 1 つアナ側へ")
                Button("▶") { st.pickShift(1) }.help("選んだ球層を、まとめて 1 つカタ側へ")
                Button("全部") { st.pickAll(Set(1...c)) }
                Button("消す") { st.pickAll([]) }.help("1 枚も出さない（彗星・極・道だけになる）")
                Button("1 つおき") { st.pickAll(Set(stride(from: 1, through: c, by: 2))) }
                Button("はし・赤道") { st.pickAll([1, n, c]) }.help("アナ極のすぐまわり・赤道・カタ極のすぐまわりの 3 枚")
                Button("入れかえ") { st.pickAll(Set(1...c).subtracting(st.pickSet)) }.help("出ている球層と、消えている球層を入れかえる")
            }
        }
        if st.pickOn && st.pickWorks {
            HLFlow(spacing: 3, lineSpacing: 3) {
                ForEach(1...c, id: \.self) { m in pickChip(m, n, c) }
            }
            Text("1 ＝ アナ極のすぐまわり　\(n) ＝ 赤道　\(c) ＝ カタ極のすぐまわり").font(.caption2).foregroundStyle(.secondary)
        }
    }
    func pickChip(_ m: Int, _ n: Int, _ c: Int) -> some View {
        let south: Bool = m > n, i: Int = south ? c - m : m - 1, on: Bool = st.pickSet.contains(m)
        let v: SIMD3<Float> = HyperLabRenderer.layerColor(i, n, south)
        let col = Color(red: Double(v.x), green: Double(v.y), blue: Double(v.z))
        return Button { st.pickToggle(m) } label: {
            Text("\(m)").font(.system(size: 11, weight: on ? .bold : .regular).monospacedDigit())
                .foregroundStyle(on ? Color.black : col.opacity(0.75))
                .frame(width: c > 99 ? 26 : 22, height: 19)
                .background(RoundedRectangle(cornerRadius: 5).fill(on ? col : col.opacity(0.10)))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(col.opacity(on ? 1 : 0.4), lineWidth: m == n ? 2 : 1))
        }.buttonStyle(.plain).help(m == n ? "\(m) 番目：赤道" : south ? "\(m) 番目：カタ極から \(c - m + 1) 枚目" : "\(m) 番目：アナ極から \(m) 枚目")
    }
    /// 球層：形（緯度・経度…）・色・層数・座標軸（光・線・宇宙は設定へ）
    var panelTab4: some View {
        VStack(alignment: .leading, spacing: 6) {
            HLRow(title: "球層") {
                Picker("", selection: Binding(get: { st.mode }, set: { st.mode = $0; st.bump() })) { Text("ハイブリッド").tag(0); Text("ワイヤー").tag(1); Text("半透明").tag(2) }
                    .pickerStyle(.segmented).hlw(240).labelsHidden()
                Picker("", selection: Binding(get: { st.coordModel }, set: { st.coordModel = $0; st.bump() })) { Text("緯度").tag(0); Text("経度β").tag(1); Text("両方β").tag(2); Text("円錐β").tag(3); Text("全部β").tag(4); Text("120胞体").tag(5); Text("なめらか").tag(6) }
                    .hlSeg(410).labelsHidden()
                    .help("超球の座標の面：緯度（w 一定の殻。今まで通り）・経度（アナ極・カタ極を通る大きな球面）・両方（地球儀の格子）・円錐（xyz での極角が一定の面）・全部（座標の 3 つの家族）・正 120 胞体（正十二面体 120 個で超球面を埋める。左は五角形 12 枚の球面の正十二面体）・なめらか（境目なし。層の数を ∞ にした球面で、線も帯もなく色だけ。4 本の軸の色を座標の 2 乗でまぜ、＋の側はあざやか、−の側はくすんだ色。切ると色がなめらかに変わる球。切り口の見た目は選べず、宇宙モードでは光るガスの膜になる）。左の球も一緒に切りかわる")
                Toggle("極を z に", isOn: Binding(get: { st.gridPoleZ }, set: { v in st.gridPoleZ = v; HyperLabState.walkRendererGet?()?.set.gridPoleY = !v; st.bump() })).hlToggle()
                    .help("球殻の網目の極（緯線の集まる所）を z（天・地）に。切ると y（北・南）。さんぽの景色の網目（網目の極を y に）もそろえる")
                if st.coordModel == 5 {
                    Toggle("輪ごとの色", isOn: Binding(get: { st.c120Ring }, set: { st.c120Ring = $0; st.bump() }))
                        .help("10 部屋が 1 本の輪につながり、12 本の輪で超球面を埋めつくす（ホップ束）。輪ごとに色を変え、輪の芯の大円も描く。切ると高さ w の虹色")
                    slider("ダイブの部屋の色", Binding(get: { st.roomTint }, set: { st.roomTint = $0 }), 0, 3, fmt: "×%.1f").hlw(170)
                        .help("正 120 胞体でダイブした時、自分のまわりの部屋の壁の色の濃さ（遠くの部屋は淡いまま）。0 で色を足さない")
                }
                Picker("", selection: Binding(get: { st.hemi }, set: { st.hemi = $0; st.bump() })) { Text("全球").tag(0); Text("北").tag(1); Text("南").tag(2) }
                    .pickerStyle(.segmented).hlw(140).labelsHidden()
                Picker("球層", selection: Binding(get: { st.shellMode }, set: { st.shellMode = $0; st.bump() })) {
                    Text("レインボー").tag(0); Text("4 方向").tag(1); Text("軸の色").tag(2); Text("さんぽと同じ").tag(3) }
                    .hlSeg(330).font(.caption)
                    .help("球層の色と向き。レインボー：w の向きに積んだ殻（ふだん）。4 方向：x・y・z・w のそれぞれの向きに殻を重ねる（レインボー）。軸の色：同じく 4 方向に、囲む軸の色で（x 赤・y 緑・z 青・w 紫）。左の球は z を落とすので x・y・z(w) の 3 方向。さんぽと同じ：球面さんぽの球層の色に合わせる。4 方向・軸の色は重い。キーの 4 で 4 方向 ⇄ レインボー")
                slider("層数", Binding(get: { Double(st.layers) }, set: { st.setLayers(Int($0.rounded())) }), 3, 61, fmt: "%.0f").hlw(170)
                Toggle("極のまわりの玉", isOn: Binding(get: { st.poleBalls }, set: { st.poleBalls = $0; st.bump() })).hlToggle()
                    .help("東西（±x）・北南（±y）・天地（±z）の極のまわりにも、アナ星・カタ星のような網目の小さな玉（極から少しの角度の本物の殻。色はバッチと同じ）。レインボーの時")
                if st.poleBalls { slider("玉の大きさ", Binding(get: { st.poleBallK }, set: { st.poleBallK = $0; st.bump() }), 0.3, 1.2, fmt: "%.2f").hlw(170) }
            }
            pickRow
            HLRow(title: "座標軸") {
                Toggle("座標軸", isOn: Binding(get: { st.axes }, set: { st.axes = $0; st.bump() })).hlToggle()
                    .help("座標の矢印。左は x・y・z（z は右の w に当たるので紫）、右は x・y・z・w を超球と一緒に 4D で回す")
            }
        }
    }
    /// 設定・感じ：勢い・空気・コースター・星の音・メーター・揺れ
    var setFeel: some View {
        VStack(alignment: .leading, spacing: 6) {
            HLRow(title: "感じ") {
                    slider("勢い", Binding(get: { st.feelK }, set: { st.feelK = $0 }), 1, 3, fmt: "×%.1f").hlw(100)
                        .help("本当の速さは変えず、音・尾・揺れ・彗星の派手さだけ、この倍率の速さのように見せる。×1 で本当の速さのまま")
                    Toggle("空気", isOn: $st.airOn).hlToggle()
                        .help("彗星のまわりの空気をナビエ・ストークス方程式で解く（2 次元の断面）。渦のゆれが音の息づかいとカメラの揺れになる。切ると今までの音と揺れ")
                    Toggle("コースター", isOn: $st.coaster).hlToggle()
                        .help("アナ極を高い所、カタ極を低い所として、下りで加速・上りで減速する。道の形は同じで、1 周の時間だけ変わる")
                    Toggle("星の音", isOn: $st.dopplerOn).hlToggle()
                        .help("極に近づくと高く、通り過ぎると低くなるドップラーの音。カタ星は後ろから追いかけてきて追い抜く。本当は鳴らないのでエンタメ")
                    slider("星の大きさ", Binding(get: { st.dopK }, set: { st.dopK = $0 }), 0.2, 2, fmt: "%.1f").hlw(100).disabled(!st.dopplerOn)
                    slider("メリハリ", Binding(get: { st.meriK }, set: { st.meriK = $0 }), 0, 1, fmt: "%.1f").hlw(100)
                        .help("設定の速さを全体の平均にして、直線で速く、カーブで遅くする。0 で一定の速さ")
                    slider("上限", Binding(get: { st.topK }, set: { st.topK = $0 }), 1.2, 2.5, fmt: "×%.1f").hlw(100).disabled(st.meriK == 0)
                        .help("直線で平均の何倍まで速くなるか。近づくほど加速がゆるむ（空気の抵抗）ので、長い直線でも上がり続けない")
                    Toggle("メーター", isOn: $st.meterOn).hlToggle()
                    Toggle("動画にも", isOn: $st.meterVideo).hlToggle().disabled(!st.meterOn)
                    slider("揺れ", Binding(get: { st.shakeK }, set: { st.shakeK = $0 }), 0, 3, fmt: "×%.1f").hlw(100).disabled(!st.diveThird)
                        .help("ズーム（三人称）で疾走している時のカメラの揺れ。速いほど細かく震えて、きついカーブでは強く揺れる。×0 でなし")
            }
        }
    }
    /// 設定・跡と道：跡の色と太さ・消し方・予定の道の見た目・目印と極の描き方
    var setTrail: some View {
        VStack(alignment: .leading, spacing: 6) {
            HLRow(title: "歩いた跡") {
                Picker("", selection: $st.trailCol) { Text("桃色").tag(0); Text("白い光").tag(1); Text("軸の色").tag(2); Text("青緑").tag(3) }
                    .pickerStyle(.segmented).hlw(220).labelsHidden().disabled(!st.walk)
                    .help("歩いた跡の色。桃色：古い所は桃色、新しい所は白。白い光：青白から白。軸の色：その場所がいちばん近い軸の色（x 赤・y 緑・z 青・w 紫）。青緑：青緑のにじみに白っぽい芯（彗星の色）")
                slider("跡の太さ", Binding(get: { st.trailW }, set: { st.trailW = $0 }), 0.2, 2, fmt: "×%.1f").frame(width: 90).disabled(!st.walk)
                Toggle("光の回り込み", isOn: $st.lightWrap).hlToggle().disabled(!st.walk)
                    .help("アナ極・カタ極の近くで、光が超球を回って自分へ届く道を見せる。自分から全方向へ出た光は反対側の 1 点に集まるので、その極の色が視界いっぱいに追い上げて見える")
                    .help("球面さんぽで歩いた跡と今いる所を、右の超球（S³ そのもの）と左の球（影）に描く")
                Toggle("光のゴースト", isOn: $st.lightGhost).hlToggle().disabled(!st.walk)
                    .help("左の球（2 次元のたとえ）：カタ極から出た光が、輪になって球の表面を広がり、アナ極で 1 点に集まって、またカタ極へ戻る。自分の足もとの板は、世界がまっすぐだと思い込んだ時の自分のまわり（縮めてある）。光が届いた向きと道のりの所に、見える大きさのゴーストが立つ（カタ星は赤、アナ星は紫。近い道と遠回りの 2 つずつ）。カタ星の光の束のふち 2 本を、球の上の曲がった弧と、板の上のまっすぐな線で描く。90° をこえて遠ざかるカタ星は、光が集まるので大きく見え、うしろから追いかけてくる。輪が自分に当たるとゴーストが光る")
                Toggle("1 周で跡を消す", isOn: $st.lapClear).hlToggle()
                    .help("1 周したら、チェックと一緒に歩いた跡も消す（その周の跡だけ残る）。1 周＝置いた目印（2 つ以上）を全部通る。目印がなければ 8 つの極を全部通る。周回は右上の隅とさんぽの窓に小さく出る")
                Toggle("前方の跡を消す", isOn: $st.clearAhead).hlToggle().disabled(!st.walk)
                    .help("同じ道をまた通る時、今いる所（彗星）の前とすぐそばの古い跡を一時的に薄くして、今いる所を目立たせる。通り過ぎるとまた見える")
            }
            HLRow(title: "予定の道") {
                Toggle("粗密", isOn: $st.planDense).hlToggle().disabled(!st.walk || !st.planOn)
                    .help("予定の道の矢印の間隔を、まっすぐな所は広く、カーブでは密に（急なカーブで 2.5 倍ほど）。矢印は道の上に止まったまま")
                // 回り方は「拍・進路A・進路B」の 3 つに整理（カーブ・両方・波・らせんは選べないようにした。仕組みは残してある）
                Picker("", selection: Binding(get: { [0, 5, 6].contains(st.spinMode) ? st.spinMode : 0 }, set: { st.spinMode = $0 })) { Text("拍").tag(0); Text("進路A").tag(5); Text("進路B").tag(6) }
                    .pickerStyle(.segmented).hlw(170).labelsHidden().disabled(!st.walk || !st.planOn || st.planMark != 0)
                    .help("立体の矢印の回り方。拍：彗星の音（エンジンの低いうなり）に合わせて、手前から順にドミノのように回る。カーブ：道が曲がっている所の矢印が、曲がる向きへ自分から回り続ける（右へ曲がる所は右回り、左は左回り。急なほど速く。まっすぐな所は止まる）。両方：その両方。波：傾きがサインカーブの波になって手前から先へ伝わる（拍に合わせて）。らせん：1 枚ごとにねじれて並び、鎖全体が拍に合わせて回り続ける。進路A：今走っている向きと矢印の向きの角度で、平行なら立って薄く、直角なら寝て面が見える（まっすぐ先ほど薄く）。進路B：その逆で、直角なら立って線に見える（遠くでカーブしている板ほどひねったテープのように薄く）。どちらも進むにつれて次々に寝たり起き上がったりする（回らない。ゆがんだ矢印のスピード感を生かす）。回っている間は光る")
                Toggle("球殻の色に染まる", isOn: $st.planShell).hlToggle().disabled(!st.walk || !st.planOn || st.planMark != 0)
                    .help("立体の矢印を、その場所の球殻の色にほんのり染める（緑の所なら半透明の緑）。切ると、手前から奥へ軸の 4 色のグラデーション")
                Picker("", selection: $st.planMark) { Text("立体の矢印").tag(0); Text("楕円の光").tag(1); Text("金平糖").tag(2) }
                    .pickerStyle(.segmented).hlw(190).labelsHidden().disabled(!st.walk || !st.planOn)
                    .help("予定の道の目印。立体の矢印：厚みのある「»」、青白にほんのり軸の色。向きは S³ の上で道に沿って平行移動で運ぶ（まっすぐな所でそろい、道のねじれに合わせてねじれる）。楕円の光：暖かい白、まっすぐな所で進む向きに伸びる。金平糖：青白にほんのり軸の色、くるくる回る")
            }
            HLRow(title: "目印・極の見た目") {
                Toggle("光で描く", isOn: $st.symGlow).hlToggle().disabled(!st.marksOn && st.polesMode == 0)
                    .help("極と目印を光る星で描く（通った所は白く光る星に極の色がほんのり、十字のきらめき。まだの所は光の輪。ゆっくりまたたく）。切ると前の丸と輪")
                Toggle("英語", isOn: $st.poleEN).hlToggle()
                    .help("極の名前を英語に（セリフ体で小さく）：Ana・Kata・North・South・East・West・Zenith・Nadir。さんぽの景色の画面も")
            }
        }
    }
    /// 設定・球層と線：さんぽとの連動・光・線・座標軸の見た目
    var setShell: some View {
        VStack(alignment: .leading, spacing: 6) {
            HLRow(title: "球層の数") {
                Toggle("球層の数をさんぽと同じに", isOn: Binding(get: { st.layersLink }, set: { on in st.layersLink = on; if on, let w = HyperLabState.walkShells { st.setLayers(w.get()) } }))
                    .hlToggle().disabled(HyperLabState.walkShells == nil)
                    .help("入れると、球層の数を球面さんぽと同じにする。さんぽで増やす・減らすとこちらも、こちらで変えるとさんぽも変わる（3〜21）")
            }
            HLRow(title: "光") {
                slider("ダイブの球殻の明るさ", Binding(get: { st.diveShellK }, set: { st.diveShellK = $0; st.bump() }), 1, 1.7, fmt: "%.2f").hlw(170)
                    .help("ダイブ画面の球殻（ガラスの面と網目の線）を明るくする。1.00 は明るくする前と同じ。外から見た超球・地図・「なめらか」は変わらない")
                slider("光沢", Binding(get: { st.gloss }, set: { st.gloss = $0 }), 0, 1.5, fmt: "%.2f").hlw(170)
                Toggle("グレア", isOn: $st.glare).hlToggle()
                Toggle("強い反射をよける", isOn: $st.glareAuto).hlToggle()
                    .help("地図の殻の向きで照り返しが白いかたまりになったら、1 秒あまりテカーッと見せてから、さっと切る。その向きにいる間も、ときどきテカーッと光る。弱くなったら戻す（自動）。ダイブ画面はいつもよける")
            }
            HLRow(title: "線") {
                slider("線の太さ（ダイブ）", Binding(get: { st.wireW }, set: { st.wireW = $0 }), 0.6, 4, fmt: "%.1f").hlw(170)
                    .help("ダイブ画面などのワイヤー（網目の線）の太さ（画面の画素）。細いと色が薄く見え、太いと鮮やかに")
                slider("線の太さ（地図）", Binding(get: { st.wireWMap > 0 ? st.wireWMap : st.wireW }, set: { st.wireWMap = $0 }), 0.6, 4, fmt: "%.1f").hlw(170)
                    .help("2 枚の地図のワイヤーの太さ（画面の画素）")
                slider("線の透明度", Binding(get: { st.wireT }, set: { st.wireT = $0 }), 0, 1, fmt: "%.2f").hlw(170)
                    .help("ワイヤー（網目の線）の透明度。0 はそのまま、1 で見えなくなる（ダイブ画面と地図の両方）")
                Toggle("線の自動整理", isOn: $st.wireAuto).hlToggle()
                    .help("ダイブ画面で、線が密な所と遠い線を自動で薄くして、遠い殻を溶かし、赤星・紫星までの視線を開ける。切ると、全部の線をそのまま見せる")
            }
            HLRow(title: "座標軸の見た目") {
                Toggle("ズーム中も", isOn: Binding(get: { st.axesDive }, set: { st.axesDive = $0; st.bump() })).hlToggle().disabled(!st.axes)
                    .help("ダイブ（超ズーム）で寄っていく間も、座標軸と軸の名前を出す")
                Toggle("＋のみ", isOn: $st.axPlus).hlToggle().disabled(!st.axes)
                    .help("座標軸をプラスの向きだけにする")
                Picker("", selection: $st.axThin) { Text("線").tag(true); Text("立体").tag(false) }
                    .pickerStyle(.segmented).frame(width: 90).labelsHidden().disabled(!st.axes)
                    .help("線：細い軸線と平たい矢じり。立体：つやのある管と円すいの矢印")
            }
        }
    }
    /// 設定・宇宙と 4D の遠近
    var setSpace: some View {
        VStack(alignment: .leading, spacing: 6) {
            HLRow(title: "宇宙・遠近") {
                Picker("宇宙", selection: $st.spaceMode) { Text("さんぽと同じ").tag(0); Text("入").tag(1); Text("切").tag(2) }
                    .pickerStyle(.segmented).hlw(200).font(.caption).fixedSize()
                    .help("宇宙モード：球面さんぽと同じ 12000 個の星を超球に（右は S³ の上、左は影で球の中）、背景は宇宙、網目は光る線。さんぽと同じ：さんぽで宇宙の背景を入れている時に入る")
                Toggle("ダイブは必ず宇宙", isOn: $st.diveSpace).hlToggle()
                    .help("入：ダイブ画面（寄った右の画面・左下のダイブ画面）は、左の「宇宙」が切でも いつも宇宙モードで描く。地図も宇宙にするかは 右の「地図も宇宙」で。ふだんの超球の見た目は 左の設定のまま")
                Toggle("地図も宇宙", isOn: $st.diveSpaceMap).hlToggle().disabled(!st.diveSpace)
                    .help("「ダイブは必ず宇宙」の中の選択。入：ダイブ中の地図（自分地図・下の地図）も宇宙モードで描く。切：地図は 左の「宇宙」の設定のまま（ダイブ画面だけ宇宙）")
                slider("星の数", Binding(get: { st.starsPct * 120 }, set: { st.starsPct = $0 / 120 }), 300, 12000, fmt: "%.0f 個").frame(width: 90).disabled(!st.spaceNow && st.spaceMode != 1)
                Toggle("さんぽと同じ星（実験）", isOn: Binding(get: { st.sanpoStars }, set: { st.sanpoStars = $0; if $0 { st.starsPct = 100 } })).hlToggle()
                    .help("ダイブ中、さんぽの画面と同じ星をそのまま描く（自分の目から見た空・遠回りの像も。12000 個ぜんぶ）。入れると星の数もいっぱいに")
                Toggle("星を正確な位置に（実験）", isOn: $st.sanpoTrue).hlToggle().disabled(!st.sanpoStars)
                    .help("切：星は全部、殻より奥の空。入：星は S³ の本当の位置。自分と殻の間の星は殻より手前に、奥の星は通った殻の数だけガラスで暗く")
                Toggle("天の川の光も", isOn: $st.sanpoMilky).hlToggle().disabled(!st.sanpoStars)
                    .help("さんぽと同じ星に、天の川の淡い光（ぼんやりした光の帯）も足す。星雲は重いので入れない")
                slider("その明るさ", Binding(get: { st.sanpoStarLum }, set: { st.sanpoStarLum = $0 }), 0.1, 1.5, fmt: "%.2f").frame(width: 90).disabled(!st.sanpoStars)
                slider("星の遠近", Binding(get: { st.starDepth }, set: { st.starDepth = $0 }), 0, 1, fmt: "%.2f").frame(width: 90).disabled(!st.spaceNow && st.spaceMode != 1)
                    .help("引きの絵で、超球の向こう側の遠い星ほど透明に・ぼかす（0 で今まで通り）。半透明の時などに。ズームで寄った時は、いつも遠い星を透明に")
                Toggle("4D の遠近", isOn: $st.depth4On).hlToggle()
                    .help("右の超球で、4 次元で遠い所ほど、かすませる・ぼかす")
                Picker("", selection: $st.depth4) { Text("かすみ").tag(1); Text("ぼかし").tag(2); Text("両方").tag(3) }
                    .pickerStyle(.segmented).hlw(170).labelsHidden().disabled(!st.depth4On)
                    .help("右の超球で、4 次元で遠い所ほど：かすみ＝背景の色へ溶けて淡く、ぼかし＝網目の線が太くやわらかく淡く（ピンぼけのように）・星は大きくぼんやり。奥行きは物体の w 軸ではなく、見る人の 4 次元の視線（w′）で測る（4D で回すと、x・y・z・w の混ざった向きになる）")
                slider("強さ", Binding(get: { st.depth4K }, set: { st.depth4K = $0 }), 0, 1, fmt: "%.2f").frame(width: 90).disabled(!st.depth4On)
            }
        }
    }
    /// 設定・画面：画面の並び・地図
    var setScreen: some View {
        VStack(alignment: .leading, spacing: 6) {
            HLRow(title: "パネルの並び") {
                Toggle("右の縦のパネル（新しい並び・試作）", isOn: $st.sideUI).hlToggle()
                    .help("入：右に縦のパネル、下に基本操作の帯（次元おりがみと同じ並び）。切：前の並び（下の横長のパネルと、設定の浮かぶ窓）")
                Toggle("右のパネルを透かす（シースルー）", isOn: $st.sideSee).hlToggle().disabled(!st.sideUI)
                    .help("右のパネルを景色の上に重ねて、景色を透かして見せる。切ると、景色の右に並べる（透かさない）")
                Toggle("下の帯を景色に重ねて透かす", isOn: $st.barSee).hlToggle().disabled(!st.sideUI)
                    .help("下の基本操作の帯を景色の上に重ねる。切ると、景色の下に並べる（景色の下の文字とかぶらない）")
                Picker("スペースで隠すもの", selection: $st.barAlways) { Text("右のパネルだけ").tag(true); Text("右と下の帯").tag(false) }.hlSeg(260).disabled(!st.sideUI)
                    .help("スペース・⌘⌥P・「右のパネル」のボタンで隠すもの。右のパネルだけ：下の帯は残す。右と下の帯：両方を隠して景色だけに（もう一度押すと両方出る）")
                if st.sideSee || st.barSee { slider("透かす濃さ", $st.sideAlpha, 0.2, 1, fmt: "%.2f").hlw(170).help("透かすパネルの地の濃さ。カードは少し濃く、文字が読めるように") }
            }
            HLRow(title: "並び") {
                    Toggle("さんぽの景色", isOn: $st.walkView).hlToggle().disabled(HyperLabState.walkRendererGet?() == nil)
                        .help("さんぽの窓と同じ景色（今いる所から見た S³）を、画面を割って出す")
                    Picker("", selection: $st.wipeLow) { Text("低負荷").tag(true); Text("きれい").tag(false) }
                        .pickerStyle(.segmented).hlw(120).labelsHidden().disabled(!st.walkView)
                        .help("さんぽの景色の画面（ワイプ）の描き方。低負荷：画素は半分（超球の方に力を回す）。きれい：画面の細かさ。どちらも 1 秒 60 コマ")
                    Toggle("重い時は粗く", isOn: $st.wipeAuto).hlToggle()
                        .help("入：コマ数が届かない時だけ、動いている間のさんぽの景色・ダイブ画面を自動で粗く描く（半分まで。超球の画質とコマ数を守る）。止まると元の細かさに戻る。切：いつも上の選択のまま")
                    Picker("", selection: $st.lowView) { Text("さんぽの景色").tag(0); Text("ダイブ画面").tag(1); Text("両方").tag(2) }
                        .pickerStyle(.segmented).hlw(240).labelsHidden().disabled(!st.walkView)
                        .help("ダイブしていない間に出す画面。ダイブ画面：景色の場所にダイブの絵を出す。両方：上にダイブ画面、下にさんぽの景色（3D の球はその間消える。超球の窓のレイアウトの動画にも入る）。どちらも少し重くなる。ダイブ中は今まで通り")
                    Toggle("止まったら 3D の球だけ", isOn: $st.hideIdleWalk).hlToggle().disabled(!st.walkView)
                        .help("ダイブしていない間、歩くのを止めて 1.5 秒たったら、さんぽの景色を隠して左の列を 3D の球だけにする。歩き出すとすぐ戻る（景色の場所にさんぽの景色を出している時）")
                    Toggle("上下を入れかえ", isOn: $st.lowSwap).hlToggle().disabled(st.lowView != 2)
                        .help("両方の時に、上にさんぽの景色、下にダイブ画面を出す")
                    Toggle("3D の球", isOn: $st.show3D).hlToggle()
                        .help("左の 3D の球（リングを積む）を出す。切ると、さんぽの景色と 4D の超球だけの並びに")
                    Button("⟳ 並び") { let o = st.order; st.order = [o[2], o[0], o[1]] }
                        .help("3 つの画面（3D の球・さんぽの景色・4D の超球）の置き場所を順に回す（左上 → 左下 → 右）")
                Toggle("地図 2 枚", isOn: $st.map2).hlToggle()
                        .help("ダイブの間、さんぽの景色の場所を下の地図にする（上は自分地図：自分を追う。下は軸を消失させた地図）。切ると、さんぽの景色に戻す")
            }
            HLRow(title: "地図") {
                    Toggle("自分地図を隠す", isOn: $st.hideNavi).hlToggle()
                    Toggle("隠した時はダイブにミニ地図", isOn: $st.miniMap).hlToggle().disabled(!st.hideNavi)
                    Toggle("ミニ地図を 2 つ（下の地図も）", isOn: $st.miniTwo).hlToggle().disabled(!st.hideNavi || !st.miniMap)
                        .help("下の地図の窓も隠している時、下の地図もミニ地図にして縦に並べる（左上なら自分地図の下、右下なら上）")
                    Picker("ミニ地図の場所", selection: $st.miniTL) { Text("右下").tag(false); Text("左上").tag(true) }.pickerStyle(.segmented).disabled(!st.hideNavi || !st.miniMap)
                        .help("ダイブの間の自分地図を出さない（描かないので軽くなる）。交差で動く仕切りも止めて、初めの位置に戻す")
                    Toggle("下の地図を隠す", isOn: $st.hideOv).hlToggle().disabled(!st.map2)
                        .help("ダイブの間の下の地図（地図 2 枚の時）を出さない（描かないので軽くなる）。2 枚とも隠すと、ダイブ画面が横いっぱいに")
                    Toggle("ダイブは画面とそろう速さで", isOn: $st.diveEven).hlToggle().disabled(st.m1Mode)
                        .help("144 Hz や可変（VRR）の画面のダイブで、ダイブ画面を間かくのそろう速さで出す（画面 n 回に 1 コマ：144 Hz・可変 144 は 48・36、フルサイズの時だけ 72 も。95 Hz は 47・31。上限は 60）。届く中でいちばん速い段を自動で選ぶ。数は少し減っても、間かくがそろってなめらかに見える（60 Hz の画面で 30 がなめらかなのと同じ）")
                    Toggle("ダイブが遅い時は地図がゆずる", isOn: $st.mapYield).hlToggle()
                        .help("ダイブ画面がねらいの速さに届かない間は、自分地図と下の地図をかわりばんこに 1 コマおきに描く（地図は 1 秒 30 コマ・等間隔。ダイブ画面に GPU をゆずる）。余裕が戻ったら元へ（すぐまた遅くなったら、戻すまでを倍に）")
                    Toggle("線を半分（ダイブと地図・軽く）", isOn: $st.diveWireHalf).hlToggle().disabled(st.m1Mode || st.heavy)
                        .help("右の超球・ダイブ画面の網目の線の本数を 1 本おきに（目が縦横 2 倍。ダイブ画面・右の超球・地図）、ダイブの 1 本の線のなめらかさも面の網目と同じに（ふだんは 2 倍）。ダイブ中は殻の光沢を少し強くして立体的に。ダイブ画面のワイヤーは重さの約半分なので、通過のあたりで大きく軽くなる。線の自動整理も、新しい目の大きさに合わせて効く")
                    Toggle("線を半分は 3 つの窓のダイブだけ", isOn: $st.wireHalf3).hlToggle().disabled(!st.diveWireHalf || st.m1Mode || st.heavy)
                        .help("窓が 3 つ並んでダイブしている間だけ線を半分にする。フルサイズ・超球だけ・ダイブしていない時（断面を見る時など）は、全部の線で細かく。切りかえはダイブの出入りで窓の並びが変わる時にまぎれる")
                    Toggle("線を半分は遠くだけ（近くは全部）", isOn: $st.wireLOD).hlToggle().disabled(!st.diveWireHalf && !st.m1Mode)
                        .help("線を半分の時、ダイブ画面は自分のまわりの線を全部の本数で描き、遠くは 1 本おきの線をきょりにそってうすくして描かない（遠くの線は細かい線の間引きなので、近くの線とずれない）。M1 モードにも効く。地図はいつも半分")
                    Toggle("地図だけ M1 の描き方（とても軽く）", isOn: $st.mapM1).hlToggle().disabled(st.m1Mode)
                        .help("自分地図・下の地図だけ、M1 モードと同じ描き方に（線を面の中で描く・網目を半分）。ダイブ画面はふだんのきれいさのまま。地図 1 枚 約 7 ms → 1〜3 ms。線の見え方が少し変わる")
                    Toggle("地図の線をあらく（軽く）", isOn: $st.mapWireHalf).hlToggle().disabled(st.m1Mode || st.mapM1)
                        .help("地図 2 枚の光の線の曲がりを、短い直線 96 本 → 48 本のつなぎで描く（線の本数・色・ガラスの面はそのまま）。地図の重さのほとんどは線なので軽くなる。大きく映った円に、かすかな角が出ることがある。M1 モードでは、はじめから あらい")
                    Toggle("自分が真ん中", isOn: $st.naviCenter).hlToggle()
                        .help("ダイブの間、上の地図を車のナビのように：自分がいつも真ん中で背景が動き、進む向きが上。赤い玉へ向かうと赤い玉が近づき、裏から紫の玉が寄ってくる。赤い玉・紫の玉のそばを通る間は、間の球層が透けて重なる所が見える（ほかの極星は軽く）")
                    Toggle("重なりの光", isOn: $st.overlapGlow).hlToggle()
                        .help("地図で赤玉と紫玉が重なる時に、2 つの色の光の円が近づいて、重なった所が白く光る。切ると、殻をそのまま見せる")
                    Toggle("カーソルのまわりを抜く", isOn: $st.holeOn).hlToggle()
                    .help("上の地図で、カーソルのまわりの円に収まる網目を、奥行きの全部にわたってポリゴンごと抜く")
                    Toggle("下の地図の動き", isOn: $st.ovShow).hlToggle().disabled(!st.walk)
                        .help("下の地図の演出。いつも水平（アナ極が上、球層は横に重なる）で、奥へ向かう動きや上り下りには、カメラがゆっくり回り込む。w に沿って中を上り下りする間は、間の殻を消して、赤玉・紫玉の側だけを残す。地図の奥深くを横へ通る時は、ときどき手前を切って中を見せる。玉の近くを w に沿って上り下りする時は、ときどき地球の断面図のように 90° 開いて中を見せる")
                    Toggle("ダイブ中は全体像", isOn: $st.diveOverview).hlToggle()
                        .help("ダイブしている間、3D の球の場所に、外から見た超球の全体像を出す（どこを走っているかを見ながらダイブできる）。3D の球を出している時だけ")
                    Picker("", selection: $st.ovCursor) { Text("同じ").tag(-1); Text("さんぽ").tag(0); Text("彗星").tag(1); Text("大").tag(4); Text("巨大").tag(3); Text("線").tag(2) }
                        .pickerStyle(.segmented).hlw(245).labelsHidden().disabled(!st.diveOverview)
                        .help("全体像の今いる所の印。同じ：ふつうと同じ。さんぽ：青緑と白の三重の輪（遠くからでも見つけやすい）。彗星・線：光の彗星・線の彗星")
            }
        }
    }
    /// 風景花火：風景ぜんぶを飛ばす
    @ViewBuilder var hlFlowRow: some View {
        let on = st.fireOn && st.fireFlow
        HLLine {
            Button(on ? "■ 風景花火を止める" : "🌌 風景花火") { if on { st.fireFlow = false; st.fireOn = false } else { st.fireFlow = true }; st.bump() }
                .tint(on ? Color(red: 0.6, green: 0.75, blue: 1) : nil)
                .help("風景そのものが花火になる。殻・網目・極星・星の点を全部、今いる所からまっすぐ同じ速さで飛ばす。自分のまわりに穴が広がり、90° で宇宙の半分がからっぽに、180° で全部の点が真裏に着いて、風景がぴったり組み直る（アナとカタが入れかわる）。360° で元どおり。時刻 t に全部の点がどこにいるかの絵で、目に届いた光の絵ではない")
            if on {
                Toggle("180° で止める", isOn: Binding(get: { st.fireHold }, set: { st.fireHold = $0; st.bump() })).hlToggle()
                    .help("アナとカタが入れかわった世界のまま止める。そのまま走って、アナに着くとカタの風景があるのを確かめられる。切ると、続きから 360° へ進む")
            }
        }
        if on && st.fireCard && st.fireFullHidden { Text("風景花火の間は、はがき「視界いっぱい」はお休み（風景がかくれるので）").font(.caption).foregroundStyle(.secondary) }
        if on && st.coordModel == 6 { Text("「なめらか」の殻は飛ばせない。ほかの色分けにすると見える").font(.caption).foregroundStyle(.secondary) }
        if st.fireOn {
            HLLine {
                if !st.fireSync {
                    Toggle("🐢 ゆっくり", isOn: Binding(get: { st.fireSlow }, set: { st.fireSlow = $0; st.bump() })).hlToggle()
                        .help("4 倍の時間をかけて飛ばす。途中で切りかえても、今の角度から続く")
                }
                Button(st.fireMan ? "▶ 続き" : "⏸ 一時停止") { st.fireMan.toggle(); st.bump() }
                    .help("花火の時間を止める。止めている間は、つまみと −15°・＋15° で好きな角度へ動かせる。花火・はがき・風景花火のどれにも効く。「続き」でその角度から動きだす")
                if st.fireMan {
                    Button("−15°") { st.fireManDeg = max(0, ((st.fireManDeg - 0.5) / 15).rounded(.down) * 15); st.bump() }
                    Button("＋15°") { st.fireManDeg = min(360, ((st.fireManDeg + 0.5) / 15).rounded(.up) * 15); st.bump() }
                }
            }
            if st.fireMan { slider("打ち上げからの角度", Binding(get: { st.fireManDeg }, set: { st.fireManDeg = $0; st.bump() }), 0, 360, fmt: "%.0f°") }
        }
    }
    /// 超広角（見る・検証）：ダイブの画面を魚眼で
    @ViewBuilder var hlWideRow: some View {
        HLLine {
            Toggle("🐟 超広角（見る・検証）", isOn: Binding(get: { st.wideOn }, set: { st.wideOn = $0; st.bump() })).hlToggle()
                .help("ダイブの画面を魚眼で写して、前だけでなく横も後ろも 1 枚に入れる。画面の真ん中からの長さが、そのまま見る向きからの角度（等距離射影）なので、花火の泡や光のはがきがどの向きに何度広がったかを目で測れる。まっすぐな線は曲がって見える。ダイブしている間だけ効く")
            if st.wideOn {
                Toggle("角度の輪", isOn: Binding(get: { st.wideRings }, set: { st.wideRings = $0; st.bump() })).hlToggle()
                    .help("見ている向きから 45°・90°（真横）・135° の所に、うすい輪と数字を出す")
            }
        }
        if st.wideOn {
            Picker("画角", selection: Binding(get: { st.wideDeg }, set: { st.wideDeg = $0; st.bump() })) { Text("120°").tag(120.0); Text("180°").tag(180.0); Text("240°").tag(240.0); Text("360°").tag(360.0) }
                .hlSeg(240).font(.caption)
                .help("画面の狭い方の端から端までの角度。180°：前の半分ぜんぶ。360°：まわり全部（丸い絵のふちが真うしろ）")
            slider("画角", Binding(get: { st.wideDeg }, set: { st.wideDeg = $0; st.bump() }), 100, 360, fmt: "%.0f°")
            if !(st.diveOn || st.diveT > 0) { Text("ダイブすると効く").font(.caption).foregroundStyle(.secondary) }
        }
    }
    /// アナ花火のボタンと、進んだ角度（デモのカード・B⁴Lab）
    @ViewBuilder var hlFireRow: some View {
        HLLine {
            Button(st.fireOn ? "■ 花火を止める" : "🎆 花火（子供彗星）") { st.fireToggle() }
                .tint(st.fireOn ? Color(red: 1, green: 0.6, blue: 0.3) : nil)
                .help("今いる所から、前後・右左・上下と斜め 8 つの 14 の向きへ、子供彗星を同じ速さでまっすぐ（大円で）打ち上げる。位置 ＝ cos t・打ち上げた所 ＋ sin t・向き なので、どの彗星も 180° で真裏に集まり、360° で打ち上げた所に戻る。止まっていれば全部が自分に帰ってくる。走っていると、うしろに打った彗星が 1 周して前から来る。演出なしの本当の位置。周が終わるとその時いる所から打ち直す")
            if st.fireOn {
                TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                    Text(String(format: "打ち上げから %.0f°（真裏は 180°）", st.fireNow.t * 180 / Double.pi)).font(.caption.monospacedDigit())
                }
            }
        }
        if st.fireOn {                                                       // 色の見かた（− には頭に輪）
            HLLine {
                ForEach(0..<6, id: \.self) { k in
                    let q = HyperLabState.fireCols[k], c = Color(red: Double(q.c.x), green: Double(q.c.y), blue: Double(q.c.z))
                    HStack(spacing: 4) {
                        Circle().fill(c).frame(width: 8, height: 8).padding(3).overlay { if k % 2 == 1 { Circle().stroke(c, lineWidth: 1.5) } }
                        Text(q.name).font(.caption)
                    }
                }
            }.help("打ち上げた時の向きの色。金と赤だいだいは前後、水色と青は右左、ピンクとむらさきは上下。後ろ・左・下は頭に輪がつく。180° を過ぎると、前へ飛ばした金が後ろから帰ってくる")
        }
        HLLine {
            Toggle("座標と角度の札", isOn: Binding(get: { st.fireTag }, set: { st.fireTag = $0; st.bump() })).hlToggle()
                .help("右の画面の左上に、打ち上げた所の座標（打ち直すまで変わらない）と、打ち上げからの角度 t を度と π で出す。半径 1 の S³ では、t は彗星が進んだ長さでもある。書き出す動画にも入る")
            Toggle("■ でその場に止まる", isOn: Binding(get: { st.fireStop }, set: { st.fireStop = $0; st.bump() })).hlToggle()
                .help("花火の間は、下の ■（停止）でアナ極に戻らず、その場に止まって、そこから打ち上げ直す。いろいろな所で止まって打ち上げられる")
            Toggle("自分と同じ速さ", isOn: Binding(get: { st.fireSync }, set: { st.fireSync = $0; st.bump() })).hlToggle()
                .help("走っている間は、彗星が進む角度を、自分が歩いた角度と同じにする。止まっている間も、下の帯の「歩く速さ」で歩いた時と同じ速さで進み続ける。まっすぐ（大円で）走ると、前に打った彗星とずっと並び、180° 進んだ真裏で全部の彗星が自分に落ちてきて、360° で打ち上げた所でもう一度落ちてくる。曲がると、その分だけずれる")
        }
        HLLine {
            Button("📍 ここから打ち上げ") { st.fireFrom(0) }.help("今いる所と向きから、すぐに打ち上げる")
            Button("🔴 アナから") { st.fireFrom(1) }.help("今いる所と関係なく、アナ極ちょうどから打ち上げる。打ち直しもアナ極から。180° でカタ極に集まる")
            Button("🟣 カタから") { st.fireFrom(-1) }.help("今いる所と関係なく、カタ極ちょうどから打ち上げる。打ち直しもカタ極から。180° でアナ極に集まる")
        }
        HLLine {
            Text("通ったら自動で発射").font(.caption).foregroundStyle(.secondary)
            Toggle("アナ", isOn: Binding(get: { st.fireAuto & 1 != 0 }, set: { st.fireAuto = $0 ? st.fireAuto | 1 : st.fireAuto & ~1; st.bump() })).hlToggle()
            Toggle("カタ", isOn: Binding(get: { st.fireAuto & 2 != 0 }, set: { st.fireAuto = $0 ? st.fireAuto | 2 : st.fireAuto & ~2; st.bump() })).hlToggle()
        }.help("走っていて、アナ極・カタ極にいちばん近づいた瞬間（20° より近い時）に、その場から打ち上げる。花火を切っていても打つ。「自分と同じ速さ」でまっすぐ走れば、反対の極で合流する")
        Picker("乗る花火", selection: Binding(get: { st.fireRide }, set: { st.fireRide = $0; st.bump() })) {
            Text("彗星").tag(-1); Text("後ろ").tag(1); Text("前").tag(0); Text("右").tag(2); Text("左").tag(3); Text("上").tag(4); Text("下").tag(5)
        }.hlSeg(330).font(.caption)
            .help("ダイブの目を、選んだ花火に移す（花火が切れていれば打ち上げて乗る。ダイブしていなければダイブする）。彗星と地図は今まで通り。後ろ：「自分と同じ速さ」でまっすぐ走れば 180° で、止まっていれば 360° で、前から来た彗星と会う。もう一度「彗星」を押すと、いつでも戻れる")
        Picker("乗った時のカメラ", selection: Binding(get: { st.fireWatch ? 1 : 0 }, set: { st.fireWatch = $0 == 1; st.bump() })) { Text("👀 彗星を見る").tag(1); Text("進む向き").tag(0) }
            .hlSeg(220).font(.caption)
            .help("彗星を見る：乗った花火から、いつも彗星の方を向く（近道の向き。彗星が反対側のいちばん遠い所を通りこすと、くるっとふり返る）。オートカメラの回り込みは休む。進む向き：花火の飛んでいく先を見る")
        Picker("玉の大きさ", selection: Binding(get: { st.fireReal ? 1 : 0 }, set: { st.fireReal = $0 == 1; st.bump() })) { Text("正確").tag(1); Text("見やすく").tag(0) }
            .hlSeg(200).font(.caption)
            .help("正確：ダイブでは花火の玉を、球殻と同じ 4D の遠近の計算のままの大きさで描く。打ち出しとすれちがいは、画面いっぱいのアップになる。地図では、どの角度でもほぼ同じ大きさ。見やすく：ダイブでは大きすぎる時に、90° 先の 5 倍で止める。地図では、14 個が集まる所（打ち上げ・真裏）で玉を小さくする")
        Toggle("会ったら彗星に戻る", isOn: Binding(get: { st.fireRideBack }, set: { st.fireRideBack = $0; st.bump() })).hlToggle()
            .help("乗った花火が彗星とすれちがった時と、花火が終わった時に、自分の目へなめらかに戻る。切ると、打ち直した花火の同じ向きに乗り続ける")
        Toggle("波面の泡", isOn: Binding(get: { st.fireWave }, set: { st.fireWave = $0; st.bump() })).hlToggle()
            .help("打ち上げた所から、今の角度だけ離れた所ぜんぶを、うすいガラスの泡で描く。光がピカッと出た時に広がる面（波面）そのもの。彗星はいつもこの泡の上にいる。アナから打つと虹の球殻とぴったり重なり、ほかの所から打つと殻をななめに横切る。90° でいちばん大きくなり、真裏へしぼむ。360° の時は、真裏からまた広がって（前後・左右・上下がさかさま）、打ち上げた所へ戻る")
        if st.fireWave {
            Toggle("泡の明るさ（光の分けっこ）", isOn: Binding(get: { st.fireLum }, set: { st.fireLum = $0; st.bump() })).hlToggle()
                .help("打ち上げた光の量はずっと同じ。それを泡の広さで分けるので、泡の明るさは 1/sin²t になる。90°（泡がいちばん広い）でいちばん暗く、180° で真裏の 1 点に集まって、またまぶしくなる。泡の面は、この比のとおりに濃くする（集まる所では濃さの上限で止める。ダイブの中では、景色が見えるように上限を低くする）。糸はその平方根でゆるやかに変える。彗星は「決まった向きへ飛ぶひとかたまりの光」で、広がっても減らないので、明るさは変えない")
            Picker("泡の線", selection: Binding(get: { st.fireLines }, set: { st.fireLines = $0; st.bump() })) { Text("手毬").tag(0); Text("経線だけ").tag(1); Text("なし").tag(2) }
                .hlSeg(220).font(.caption)
                .help("白く細い光の糸。手毬：たて糸（経線）48 本と赤道に、ななめの大円 4 本。彗星はいつもこの糸の上を走る。経線だけ：たて糸 48 本と赤道。前後・右左・上下の軸を通る 3 本は、その先にある極星の色がほんのりつく（180° を過ぎると、色の場所もさかさまになる）")
        }
        HLLine {
            Toggle("光のはがき", isOn: Binding(get: { st.fireCard }, set: { st.fireCard = $0; st.bump() })).hlToggle()
                .help("打ち上げた瞬間のダイブの画面を写真に撮って、広がる泡に貼って飛ばす（ダイブの画面が出ている時に撮れる）。90° でいちばん大きく、180° で 1 点につぶれ、そのあとは前後・上下・左右がさかさまになって、360° で元に戻る。打ち上げた所に止まって一人称で見ると、180° までは見た目が変わらない（広がる分と遠ざかる分が打ち消し合う）。三人称は少しうしろから見るので、はがきが小さい所から広がって見える。ふちは上がピンク・右が水色。本当に目に入った光は、通り抜けて反対の向きへ進む（形の変わり方は同じで、向きだけ逆）")
        }
        if st.fireCard {
            Picker("はがきの広さ", selection: Binding(get: { st.fireCard360 ? (st.fireFull ? 2 : 1) : 0 }, set: { st.fireFull = $0 == 2; st.fireCard360 = $0 > 0; st.bump() })) { Text("前だけ").tag(0); Text("360°").tag(1); Text("視界いっぱい").tag(2) }
                .hlSeg(240).font(.caption)
                .help("視界いっぱい：360° の写真をすけずに見せて、まわりをぜんぶ、打ち上げた瞬間の景色でおおう。その場に止まっていれば 180° まで同じ絵のまま、180° を過ぎると前後・上下・左右がぜんぶ逆になる。走って離れると、絵がゆがんでいく。一人称だと、花火とぴったり合う。前だけ：ダイブの画面をそのまま 1 枚。360°：打ち上げた所から見た、まわり全部の景色（一人称。自分の彗星と花火は写らない）を泡の全面に貼る。ダイブしていなくても撮れる。小さな輪の印は、ピンクが上・水色が右・白が前。180° を過ぎると、前を向いた時に、うしろの景色が上下さかさまに見える。打ち上げた所から少し歩くと、近い側は広がり、遠い側は縮んで、形が変わっていくのが見える")
        }
        if st.fireCard && !(st.fireCard360 && st.fireFull) { slider("はがきの濃さ", Binding(get: { st.fireCardA }, set: { st.fireCardA = $0; st.bump() }), 0.2, 1, fmt: "%.2f") }
        Picker("打ち上げ間隔", selection: Binding(get: { st.fireHalf ? 1 : 0 }, set: { st.fireHalf = $0 == 1; st.bump() })) { Text("360°").tag(0); Text("180°").tag(1) }
            .hlSeg(160).font(.caption)
            .help("360°：真裏でそのまま交差して、打ち上げた所に戻ってきたら打ち直す。180°：真裏で全部が合流したら終わって、その時いる所から打ち直す")
        if !st.fireSync { slider("1 周の秒数", Binding(get: { st.firePeriod }, set: { st.firePeriod = $0; st.bump() }), 8, 40, fmt: "%.0f 秒")
            .help("打ち上げてから真裏（180°）を通って戻ってくるまでの秒数。長いほどゆっくり") }
    }
    /// 設定・B⁴Lab（前の名前は「実験」）：中身のある超球 B⁴ の試作の置き場（同じ体積ずつの殻・芯の近道レース・超球を詰める・超球面拡張・ドリル・超球ラン・スーパーマップ）
    var setLab: some View {
        VStack(alignment: .leading, spacing: 6) {
            HLWrap(spacing: 10) {
                Button(st.fillOn ? "■ 超球をやめる" : "▶ 超球を詰める（試作）") { st.toggleFill() }.disabled(st.diveOn)
                    .help("半径のちがう超球面を 10 枚、外から中心へ敷き詰めて、超球の中身まで見せる試作。殻の数だけ重くなる")
                if st.fillOn {
                    TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                        Text(String(format: "体積 %.2f / %.2f（%.1f%%）", HyperLabState.fillVolume(st.fillA), HyperLabState.fillVolume(0), (1 - pow(st.fillA, 4)) * 100)).font(.caption.monospacedDigit())
                    }
                }
                if st.fillOn {
                    slider("詰める数", Binding(get: { Double(st.fillCount) }, set: { st.fillCount = Int($0.rounded()); st.bump() }), 2, 30, fmt: "%.0f")
                        .help("外の R ＝ 1 から中心へ、等しい間隔で何枚の超球面を詰めるか（ふつう 20 枚）。重さは「詰める数 × 内側の球層」。内側の球層を自動にしておくと、詰める数を増やしても重さが同じくらいになるよう、内側の球層が減る")
                }
                if st.fillOn {
                    Picker("殻の間隔", selection: Binding(get: { st.fillEqual ? 1 : 0 }, set: { st.fillEqual = $0 == 1; st.bump() })) { Text("等しい間隔").tag(0); Text("同じ体積ずつ").tag(1) }
                        .hlSeg(230).font(.caption)
                        .help("同じ体積ずつ：殻と殻のあいだに入る 4 次元の体積が、どこも同じになるように殻を置く（半径 ＝ 割合の 4 乗根）。体積は半径の 4 乗で増えるので、殻は外がわにぎゅっと集まり、芯はすかすかになる。超球の体積の半分は、半径 0.84 より外のうすい皮の中にある")
                }
                hlFireRow
                HLLine {
                    Button(st.raceOn ? "■ 近道レースを止める" : "▶ 芯の近道レース") { st.raceOn.toggle(); st.bump() }
                        .tint(st.raceOn ? Color(red: 1, green: 0.6, blue: 0.3) : nil)
                        .help("B⁴ ならでは：同じ速さの 2 つの光が、今いる所から真裏の点まで競走する。ピンクの光は表面（S³）をまっすぐ半周（長さ πR ≒ 3.14R）、金色の光は芯をまっすぐ通る（長さ 2R）。表面に住む人には半周がいちばんの近道だけれど、中身があると 1.57 倍も近い道がある。止めるまでくり返す（毎回、今いる所と向きから出発）")
                    if st.raceOn {
                        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                            Text(String(format: "芯 %.2f / 2R　表面 %.2f / πR", st.raceCoreK * 2, st.raceSurfK * Double.pi)).font(.caption.monospacedDigit())
                        }
                    }
                }
                if st.fillOn || st.expandOn {
                    slider("内側の球層", Binding(get: { Double(st.fillLayers) }, set: { st.fillLayers = Int($0.rounded()); st.fillAuto = false; st.bump() }), 1, Double(max(2, st.layers)), fmt: "%.0f")
                        .help("内側の超球（詰める・拡張のステージ）を、R ＝ 1 の層の数のうち何層ぶん描くか。いちばん右で R ＝ 1 と同じ。多いほど重い。動かすと自動は切れる")
                    Toggle("自動", isOn: $st.fillAuto).hlToggle()
                        .help("内側の球層を自動で（VBR）：重くてコマ数が落ちる時は 1 枚ずつ減らし、コマ数・画質がいっぱいで GPU に 4 割の余裕があれば、R ＝ 1 の層の数まで 1 枚ずつ増やす")
                }
                Button(st.expandOn ? "■ 拡張をやめる" : "▶ 超球面拡張（試作）") { st.expandOn.toggle(); st.bump() }.disabled(st.diveOn)
                    .help("超球の中の小さい S³（ステージ：半径 0.8・0.6・0.4・0.2）と、下のステージへの入口のブラックホールを見せる。黒い玉が入口、紫の線が下のステージへの穴、白い輪が出口。第 1 段階は外から見る絵だけ")
                if st.expandOn {
                    Picker("光らせるステージ", selection: $st.stageView) { ForEach(0..<HyperLabState.stageR.count, id: \.self) { i in Text(i == 0 ? "外 R 1" : String(format: "R %.1f", HyperLabState.stageR[i])).tag(i) } }
                        .hlSeg(330).font(.caption)
                        .help("どのステージを光らせるか（第 2 段階で、彗星が今いるステージになる）")
                    Toggle("ほかのステージを消す", isOn: $st.stageOnly).hlToggle()
                        .help("光らせるステージの S³ とブラックホールだけを描く。内側のステージも、外の超球と同じに全部の層と網目で描くので、1 つのステージの形がよく見える")
                }
                Picker("いる世界", selection: Binding(get: { HyperLabState.stageR.indices.min(by: { abs(HyperLabState.stageR[$0] - st.worldR) < abs(HyperLabState.stageR[$1] - st.worldR) }) ?? 0 },
                                                   set: { i in st.worldR = HyperLabState.stageR[i]; st.stageView = i; st.bump() })) {
                    ForEach(0..<HyperLabState.stageR.count, id: \.self) { i in Text(i == 0 ? "外 R 1" : String(format: "R %.1f", HyperLabState.stageR[i])).tag(i) } }
                    .hlSeg(380).font(.caption)
                    .help("R の世界へ行く：超球の中の半径 R の S³ を歩く。自分の大きさはそのままなので、R が小さいほど速く 1 周し、さんぽの景色の目印・極の惑星が近く大きく見える。超球の窓の彗星・跡・目印もその S³ の上に")
                slider("いる世界の R", Binding(get: { st.worldR }, set: { st.worldR = ($0 * 1000).rounded() / 1000; st.bump() }), 0.05, 1, fmt: "%.3f").disabled(st.drillOn)
                HStack(spacing: 6) {
                    Button("▼ 降りる") { st.glideDir = st.glideDir == -1 ? 0 : -1 }.tint(st.glideDir == -1 ? Color(red: 1, green: 0.6, blue: 0.3) : nil)
                        .help("R の小さい世界へ、なめらかに降りていく（歩きながらだと、らせん階段のように）。もう一度押すと止まる。いちばん下（R 0.05）では減速して着地")
                    Button("▲ 上る") { st.glideDir = st.glideDir == 1 ? 0 : 1 }.tint(st.glideDir == 1 ? Color(red: 0.4, green: 0.8, blue: 1) : nil)
                        .help("外の世界（R 1）へ、なめらかに上っていく。もう一度押すと止まる")
                    Button("■") { st.glideDir = 0 }.help("その R で、すっと減速して止まる")
                    slider("速さ", Binding(get: { st.glideSpeed }, set: { st.glideSpeed = $0 }), 0.2, 3, fmt: "×%.1f").hlw(100)
                    if st.glideDir != 0 { Text(String(format: "%@ R %.3f", st.glideDir < 0 ? "降下中" : "上昇中", st.worldR)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                }.disabled(st.drillOn)
                Button(st.drillOn ? "ドリル中…" : "▶ ドリル（B）") { st.startDrill() }.disabled(st.drillOn || st.runOn)
                    .help("今いる所から超球の中心をまっすぐ通って、反対側の点まで掘り進む（R は今の R → 0.05 → 今の R）。中心（特異点）で反対側の点へ抜ける。ダイブ中は少し引いて、殻のあいだを落ちていくのを見せる。掘っている間は歩かない")
                Picker("ドリルの道", selection: $st.drillTour) { Text("なし").tag(0); Text("往復ドリル").tag(1); Text("D の字めぐり").tag(2) }
                    .pickerStyle(.segmented).hlw(270).font(.caption).disabled(st.runOn)
                    .help("往復ドリル：中心を通って反対側へ抜け、少し止まって、また中心を通って戻る（ふりこのように行ったり来たり）。D の字めぐり：中心を通るドリル（長さ 2）で反対側へ、地表をまっすぐ半周（π）歩いて元の所へ。1 回りで D の字をかく。なしで止める")
                HLLine {
                    Button(st.runOn ? "■ 超球ランを止める" : "▶ 超球ラン") { st.runOn.toggle() }.disabled(st.drillOn && !st.runOn)
                        .tint(st.runOn ? Color(red: 1, green: 0.6, blue: 0.3) : nil)
                        .help("スター・ウォーズのように：外の殻の表面すれすれを飛び、穴から殻と殻のすき間（トンネル）へ、すき間を飛んでまた次の穴へ、…、中心の炉を抜けて反対側へまっすぐ脱出、をくり返す。自分を通る 4D の断面（上下・前後・左右）で見るので、中心の向きがそのまま画面の下")
                    Toggle("トンネルで見る（ラン・ドリル）", isOn: $st.tunnelView).hlToggle()
                        .help("ドリル・往復ドリル・D の字めぐりも、超球ランと同じトンネル（自分を通る 4D の断面）で見る。通る殻に穴があく")
                }
                Picker("ランの曲がり方", selection: $st.runTurn) { Text("まっすぐ").tag(0); Text("左右に曲がる").tag(1); Text("4D にも曲がる").tag(2) }
                    .hlSeg(330).font(.caption)
                    .help("まっすぐ：1 つの面の中の平らなうずまき。左右に曲がる：トンネルの 3D（上下・前後・左右）の中だけで右へ左へ曲がって、立体のうずまきに（トンネル・3D の断面マップで全部見える）。4D にも曲がる：4 つめの向きへも曲がるので、トンネルや断面マップの外へはみ出す所がある。走っている間に変えると、次の回りから")
                Toggle("鏡の世界", isOn: $st.drillMirror).hlToggle()
                    .help("ドリルで中心を抜ける時に、体を回さずに（体の向きのまま）つきぬける。反対側では、世界に対して自分が鏡写しになって、さんぽの景色の右と左が入れかわる。もう一度抜けると元にもどる。切っている時は、4 次元で 180° 宙返りして抜けるので鏡写しにならない")
                HLLine {
                Toggle("スーパーマップ", isOn: $st.superMap).hlToggle()
                    .help("超球の中のどこにいるかを、4 つの小さな窓で同時に見せる（左下）。断面マップ（自分の道をふくむ面で切った超球）・S³ の地図（どの向きか。真ん中がアナ極）・深さのものさし（R の動き）・4 本の首（x y z w）。今の地図はそのまま")
                Toggle("3D（左の列に 2 つ）", isOn: $st.superMap3D).hlToggle()
                    .help("窓の左の列に、3D の断面マップ（殻は入れ子の球）と 3D の S³ の地図を縦に 2 つ。宇宙の背景で、ドラッグで回せる。深さのものさしと 4 本の首は、右下に小さく")
                }
                Toggle("内核の演出", isOn: $st.chaosOn).hlToggle()
                    .help("R が小さい殻ほど、地球の内核のように焼けた鉄の色（明るさはそのまま）・かげろうのようにゆらぐ網目・脈打つ明るさに。R の世界・ドリル・この R だけ・拡張のステージで効く")
                Toggle("この R だけ表示", isOn: $st.rOnly).hlToggle()
                    .help("つまみで選んだ半径 R の S³ だけを描く（ステージのほかの R も見られる）")
                if st.rOnly {
                    slider("R", Binding(get: { st.rOnlyR }, set: { st.rOnlyR = max(0.05, $0); st.bump() }), 0.05, 1, fmt: "%.2f")
                }
            }
        }
    }
    /// 設定・音
    var setSound: some View {
        VStack(alignment: .leading, spacing: 6) {
            HLRow(title: "音") {
                    Toggle("音", isOn: $st.soundOn).hlToggle()
                        .help("音を出す：彗星が空気を押し切って走る風切り音（速いほど高く大きく・重く、曲がる時は外側へ風が流れてひと吹き強まる、ズームで寄るほど大きく）と、チェックポイントに当たった時の「チリン」")
                    slider("音量", Binding(get: { st.soundVol }, set: { st.soundVol = $0 }), 0, 1, fmt: "%.2f").frame(width: 80).disabled(!st.soundOn)
                    slider("場所の音", Binding(get: { st.soundPlace }, set: { st.soundPlace = $0 }), 0, 1, fmt: "%.2f").hlw(120).disabled(!st.soundOn)
                        .help("w の高さで音色が変わる（アナ極の側は明るく軽く、カタ極の側は暗く重く）。0 でなし")
                    Toggle("ダイブの外でも走る音", isOn: $st.soundFar).hlToggle().disabled(!st.soundOn)
                        .help("ダイブしていない時も、彗星が走る音を小さく鳴らす。切ると、ダイブの外はほとんど聞こえない")
                    slider("外の大きさ", Binding(get: { st.soundFarK }, set: { st.soundFarK = $0 }), 0.05, 0.6, fmt: "%.2f").hlw(120).disabled(!st.soundOn || !st.soundFar)
                    Toggle("球層を横切る音", isOn: $st.soundLayer).hlToggle().disabled(!st.soundOn)
                        .help("球層を横切るたびに、小さく「スッ」と鳴る")
                    slider("線路の音", Binding(get: { st.soundRail }, set: { st.soundRail = $0 }), 0, 2, fmt: "×%.1f").hlw(120).disabled(!st.soundOn)
                        .help("光の矢印を通るたびに、線路のつなぎ目のように「カタン」とかすかに鳴る。矢印が見えるダイブの間だけ")
                    slider("渦の歌", Binding(get: { st.soundSong }, set: { st.soundSong = $0 }), 0, 2, fmt: "×%.1f").hlw(120).disabled(!st.soundOn)
                        .help("彗星のまわりのナビエ・ストークスの渦を波形にして鳴らす。速いほど高く、直線でさらに伸びる。カーブでは渦が崩れて音色が荒れる")
                    slider("風の音", Binding(get: { st.soundWind }, set: { st.soundWind = $0 }), 0, 1, fmt: "×%.1f").hlw(120).disabled(!st.soundOn)
                        .help("ゴーッ・シューなどの風の音の大きさ。×1.0 が今までの風。プープーの機械の音はこのままで鳴る")
                    slider("低音", Binding(get: { st.soundBass }, set: { st.soundBass = $0 }), 0.3, 3, fmt: "×%.1f").hlw(120).disabled(!st.soundOn)
                        .help("低いうなり・ゴーッ・ばたつき・エンジンの低い音をまとめて強める。×1.0 が元のまま")
                    slider("荒さ", Binding(get: { st.soundRough }, set: { st.soundRough = $0 }), 0, 2.5, fmt: "×%.1f").hlw(120).disabled(!st.soundOn)
                    slider("直線の加速", Binding(get: { st.soundRush }, set: { st.soundRush = $0 }), 0, 2, fmt: "×%.1f").hlw(130).disabled(!st.soundOn)
                        .help("まっすぐ走り続けるほど突進音が強まり、エンジンの音が上がり、ガラララが速くなる。アナ極・カタ極へまっすぐ向かう時はもっと強く。曲がると消えて風切りの音になる。0 で切る")
                    Toggle("ヘッドホン用", isOn: $st.soundPhones).hlToggle().disabled(!st.soundOn)
                        .help("ガラララを少し高い音にして強め、打つ瞬間だけ低音を下げる。ヘッドホンの低音に隠れにくくなる。スピーカーで聞く時は切る")
                        .help("疾走する時の「ガラララッ」という荒い連打の音。速いほど強く、カーブで強まる。×0 でなし")
                    Toggle("空間オーディオ", isOn: $st.soundSpatial).hlToggle().disabled(!st.soundOn)
                        .help("彗星のいる方向から音が聞こえる（ヘッドホンだと左右だけでなく上下・前後も。広い場所の残響を少し）。切ると左右だけのステレオ")
            }
        }
    }
    /// 設定・操作と重さ
    var setOps: some View {
        VStack(alignment: .leading, spacing: 6) {
            HLRow(title: "操作") {
                    Toggle("さんぽメニュー", isOn: $st.walkMenu).hlToggle().disabled(HyperLabState.walkRendererGet?() == nil)
                        .help("この窓に、さんぽの操作の小窓を浮かべる（歩く・止まる・速さ・目印・跡を消す・アナ極へ・決まった道）。✕ で隠す")
                    Toggle("ゲームパッド", isOn: Binding(get: { st.padOn }, set: { on in st.padOn = on; if !on { HyperLabState.walkRendererGet?()?.game.vClear() } }))
                        .hlToggle().disabled(HyperLabState.walkRendererGet?() == nil)
                        .help("画面のゲームパッドを出す（さんぽの窓と同じ。押すとコントローラーと同じ働きで歩く）。パネルを隠していても出る")
                    Toggle("操作モード", isOn: $st.opMode).hlToggle()
                        .help("ダイブの画面を見ながら、さんぽの窓と同じように歩く（キーの W・A・S・D・矢印、コントローラーのスティック・ボタンがみんな歩く操作に。スティックでカメラは回さない）。キーの O で入る（操作モードの間は、D・O などのキーはさんぽの操作なので、切るのはこのスイッチで）")
                    Toggle("カメラをコントローラーで", isOn: $st.padCam).hlToggle().disabled(!st.diveThird)
                        .help("ズーム（三人称）の間、コントローラーのスティックで自分（彗星）のまわりのカメラを回す（離すとゆっくり元の角度へ）。オートカメラ・ショーカメラは止めず、その上に足す。そのスティックは歩くのには使わない")
                    Picker("", selection: $st.padCamStick) { Text("左").tag(0); Text("右").tag(1); Text("両方").tag(2) }
                        .pickerStyle(.segmented).hlw(110).labelsHidden().disabled(!st.padCam || !st.diveThird)
                        .help("カメラを回すスティック（手で持った時の左右）")
            }
            HLRow(title: "重さ") {
                Toggle("ヘビー", isOn: $st.heavy).hlToggle()
                    .help("ヘビーモード：色はそのままで、ダイブの殻を細かく描く（網目を 2 倍に・地平線のふちを画素ごとに・画質を自動で下げない）。GPU をたくさん使う")
                Picker("静かさ", selection: $st.hyperQ) { Text("さんぽに合わせる").tag(0); Text("静か").tag(1); Text("高画質").tag(2) }
                    .pickerStyle(.segmented).hlw(280).font(.caption)
                    .help("この窓の描き方。さんぽに合わせる：さんぽの静かモードの時だけ静か。静か：いつも静か（コマ数を少し下げる。144Hz の画面なら 72 → 48。さんぽの景色の画面は 30 コマ。描く画素は減らさないので、色や線の見え方は変わらない）。高画質：さんぽが静かモードでも、この窓はいつもなめらかに")
                Toggle("M1 モード", isOn: $st.m1Mode).hlToggle().disabled(HyperLabState.phoneM1)
                    .help("軽い描き方（見た目が少し変わる）：自分地図・下の地図の網目の曲がりを半分の細かさに、大きな画面・ダイブの網目の線の曲がりも半分に。線の本数・色・重ね方はそのまま。地図のコマは落とさない")
                Picker("コマ", selection: $st.rateHalf) { Text("フル").tag(false); Text("ハーフ").tag(true) }
                    .pickerStyle(.segmented).hlw(130).font(.caption)
                    .help("コマの速さの上限。フル：画面の速さいっぱい（144Hz なら 144、60Hz なら 60）。ハーフ：その半分（144Hz なら 72、60Hz なら 30。GPU に余裕ができて熱くなりにくい）。届かない時はそのまま出す")
                Toggle("30 でそろえる", isOn: $st.lock30).hlToggle().disabled(!st.m1Mode)
                    .help("M1 モードの時だけ：40 fps くらい描ける力で、いつも 30 fps ぴったりの間で出す。少し重いコマが来ても間がゆれない。中の大きさの自動は、30 で 2 割の余裕を残すように")
                Toggle("M1 のつもり", isOn: $st.m1Sim).hlToggle()
                    .help("覚えるので、次に開いた時もこのまま。GPU の時間を 4 倍にして、M1（GPU 8 コア）の Mac ではどのくらいの速さかを見る。右上の数字が「M1 のつもり」の fps・GPU の時間（4 倍した目安）・このアプリのメモリに変わる。本物の M1 より少しきびしめの目安")
                Picker("画質", selection: $st.quality) { Text("自動").tag(0); Text("高").tag(1); Text("中").tag(2); Text("低").tag(3) }
                    .pickerStyle(.segmented).hlw(190).font(.caption)
                    .help("描く画素の数。自動：コマ数が目標に届かない時は下げ、余裕が戻ったら上げる（なめらかさ優先）")
                Toggle("走る間は画質を自動で", isOn: $st.dynRes).hlToggle().disabled(st.m1Mode)
                    .help("ふつうモードで、走っている間だけ・余裕がない時だけ：赤玉・紫玉に突っ込む瞬間から通過したあと（＋4 秒）と、fps が落ちた時に、大きな窓を 75% の大きさで描いて MetalFX で引きのばす（塗る量が約半分に。少しやわらかい絵に）。交差で要るかは、地図の数・球層ごとに覚えて、ときどき 100% を試す。通過する前（近づいている間）・止まっている時・地図はいつもそのまま。名前の札はくっきりのまま")
                Toggle("ダイブ画面を先に（ヌルヌル）", isOn: $st.diveFirst).hlToggle()
                    .help("大きな窓（ダイブ画面）が描き終わった直後に、同じ合図で地図を描く（3 つの窓がばらばらに出てデコボコにならない）。間に合わない時は、地図を自分地図・下の地図で交互に休ませる（ダイブ画面は毎コマ）")
                Toggle("見せ場はダイブと自分地図を優先", isOn: $st.hlPrio).hlToggle().disabled(st.m1Mode)
                    .help("ノーマルモード：赤玉・紫玉の交差（アナ・カタが重なる見せ場。自分地図が大きくなる間）だけ、下の地図を 1 コマおきに描いて、ダイブ画面（星の通過）と自分地図を毎コマなめらかに")
                Toggle("地図は 1 コマおき", isOn: $st.mapHalf).hlToggle()
                    .help("入：コマ数が届かない時、おだやかな間は 自分地図・下の地図を 1 コマおきに描く（そのぶん大きな画面が速くなる）。赤玉・紫玉の交差などの見せ場と、手で回している間は毎コマ。切：いつも毎コマ")
                Toggle("省電力", isOn: $st.adaptive).hlToggle()
                    .help("止まっている間は 1 秒 10 コマに落とし、動かすとすぐ画面のいちばん速いコマ数に戻す（iPhone の ProMotion のように）")
                Toggle("前の窓だけ描く（自動）", isOn: $st.shutAuto).hlToggle()
                    .help("今前にある窓の景色と地図だけを描く：超球の窓が前なら、さんぽの窓はオフ（真っ暗）。さんぽの窓が前なら、さんぽの景色と地図を描いて、この窓はオフ（真っ暗）。窓を選ぶと瞬時に切りかわる")
                Toggle("起動したらさんぽの窓（前の形）を隠す", isOn: $st.hideWalkWin).hlToggle()
                    .help("さんぽの景色と地図は、この窓の下の帯の「超球｜さんぽ」（Tab・⇧⌘J）で出す。前の形の窓は、メニューの「ウインドウ」→「さんぽの窓（前の形）を出す」でいつでも出せる")
                Toggle("さんぽの窓は止める（この窓だけで描く）", isOn: $st.shutWalk).hlToggle().disabled(st.shutAuto)
                    .help("重い時に。（歩くキーはこの窓でそのまま効く）。さんぽの窓（景色・地図）は真っ黒にして描かず、GPU をこの窓（超球・さんぽの景色の画面・ダイブ）だけに使う。この窓も 1 秒 72 コマ（120Hz の画面は 60）までにして静かに。この窓を閉じると、さんぽはまた描く。歩く計算・跡・目印・自分を追うはそのまま（コントローラーで歩ける）")
            }
        }
    }
    /// 超球の設定：あまり触らないもの（感じ・跡と道の見た目・光と線・宇宙・画面・B⁴Lab・音・操作と重さ）を、浮かぶ窓にタブで。⚙ で出す・✕ で隠す
    static let setTitles = ["感じ", "跡と道", "球層と線", "宇宙・遠近", "画面", "B⁴Lab", "音", "操作・重さ"]
    var settingsPopup: some View {
        let titles = Self.setTitles
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("超球の設定").font(.caption.weight(.semibold))
                Spacer()
                Button { st.setOn = false } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary).help("超球の設定を隠す")
            }
            HStack(spacing: 4) {
                ForEach(titles.indices, id: \.self) { i in
                    Button(titles[i]) { st.setTab = i }
                        .buttonStyle(.plain).font(.caption2).padding(.horizontal, 7).padding(.vertical, 3)
                        .background((st.setTab == i ? Color(red: 0.25, green: 0.4, blue: 0.65) : Color.white.opacity(0.06)), in: Capsule())
                }
            }
            ScrollView {
                Group {
                    switch st.setTab {
                    case 1: setTrail
                    case 2: setShell
                    case 3: setSpace
                    case 4: setScreen
                    case 5: setLab
                    case 6: setSound
                    case 7: setOps
                    default: setFeel
                    }
                }.frame(maxWidth: .infinity, alignment: .topLeading).padding(.trailing, 6)
            }
            .frame(maxHeight: 340)
        }
        .environment(\.hlPanelW, 596)                                   // 行の折り返し（HLRow・HLWrap）をこの窓の幅で
        .controlSize(.small).font(.caption)
        .padding(10).frame(width: 620, alignment: .leading)
        .background(Color(red: 0.05, green: 0.08, blue: 0.14).opacity(0.94), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 0.2, green: 0.25, blue: 0.33)))
    }
    func slider(_ name: String, _ v: Binding<Double>, _ lo: Double, _ hi: Double, fmt: String = "%+.0f°", axis: Int? = nil) -> some View {
        HLSlider(name: name, value: v, lo: lo, hi: hi, fmt: fmt, tint: axis.map { HLSlider.axisColor($0) })   // axis：W-X なら 0（x の赤）
    }
}
