// 超球（Metal 版の試作）：ウェブ版 hypersphere_beta.html の核を、Swift と Metal で描く。
//   左：3D の球をリング（緯度の円）を積んで作る。右：4D の超球を球殻（w 一定の 2 次元の球面）を積んで作り、4D で回して 3D へ遠近で写す。
//   左の「リング ↔ 右の球殻」が 1 つずつ対応する（2 次元とのアナロジー：円を積むと球、球を積むと超球）。
//   回転の対応はウェブ版と同じ：左の前後傾き（x 軸まわり）＝右の Y-W、左右傾き（y 軸まわり）＝右の X-W（向きは逆）、面内（z 軸まわり）＝右の X-Y。
//   Z-W 傾きは左の 3D には無い第 4 の軸への傾きで、左では「z′＝0 で切った断面」としてリングが動く・消える。
//   ウェブ版の角度・色・遠近（camW）・層の作り方はそのまま。切り欠き・4D カメラ・旅・学習などは、まだ（ウェブ版の窓で）
import SwiftUI
import MetalKit
import CoreVideo

struct HyperLabView: View {
    @StateObject var st = HyperLabState()
    @State var last: CGSize = .zero
    @State var pinch0: Double? = nil
    var body: some View {
        GeometryReader { full in
        VStack(spacing: 0) {
            if st.mainBarOn && !st.panelHidden, let bar = HyperLabState.mainBar { bar(st) }   // パネルを隠す時は、上のメインメニューも隠す
            // 並び：3 つの時は［左上・左下・右］、さんぽの景色を出さない時は［左・右］（order の順。⟳ で回す）
            // 仕切りはドラッグで動かせる（位置は保存。ダブルクリックで半分に）。景色の画面を小さくすると、描く画素もそのぶん減って軽くなる
            HStack(spacing: 0) {
            HLSplitK(a: st.splitA, v: st.paneVis) { _ in GeometryReader { g in
                // 並びは この中で決める（ダイブの出入りの知らせ paneVis で、ここだけ描き直す）
                let items = st.orderNow.filter { ($0 != 1 || (st.paneMap2 ? !st.hideOv : (st.walkView && HyperLabState.walkRendererGet?() != nil && !st.walkHidden))) && ($0 != 0 || ((st.show3D || st.paneBoth) && !(st.hideNavi && st.paneDive && st.diveOverview))) }   // 隠した地図は並べない（描かない）
                let W = max(1, g.size.width), H = max(1, g.size.height), bar: CGFloat = 5
                let lw: CGFloat = min(W - 140, max(140, W * CGFloat(st.splitX))), naviPos = items.count == 3 ? (items[0] == 0 ? 0 : items[1] == 0 ? 1 : 2) : (items.first == 0 && items.count > 1 ? 0 : 2)
                // 右のパネルを透かして重ねている時：右の端の画面が 4D の超球なら、かくれる横の割合を渡す（超球を左へ寄せて、入らなければ小さく）
                let _ = { st.naviPos = naviPos; st.sphereBig = st.superMap3D || items.count == 1 || items.last == 2; let rw = items.count == 1 ? W : W - lw - bar; st.rightCover = !st.superMap3D && items.last == 2 && rw > 1 ? Double(min(rw * 0.6, seeTrail) / rw) : 0 }()
                HStack(spacing: 0) {
                    if st.superMap3D {                                     // スーパーマップ 3D：左の列に 3D の断面マップと 3D の S³ の地図、右に 4D の超球
                        HLSplitCol(a: st.splitA, st: st, H: H, navi: naviPos) { th in VStack(spacing: 0) {
                            HLSuper3DPane(st: st, kind: 0).frame(height: th)
                            HLSplitBar(vertical: false, onDrag: { y in st.setSplitY(min(0.9, max(0.1, Double(y / H)))) }, onReset: { st.setSplitY(0.5) })
                            HLSuper3DPane(st: st, kind: 1)
                        } }.frame(width: lw)
                        HLSplitBar(vertical: true, onDrag: { x in st.splitX = min(0.9, max(0.1, Double(x / W))) }, onReset: { st.splitX = 0.5 })
                        fadeSlot(2)
                    } else {
                    if items.count == 1 { fadeSlot(items[0]) }              // 4D の超球だけ
                    else if items.count == 3 {
                        HLSplitCol(a: st.splitA, st: st, H: H, navi: naviPos) { th in VStack(spacing: 0) {
                            fadeSlot(items[0]).frame(height: th)
                            HLSplitBar(vertical: false, onDrag: { y in let v = min(0.9, max(0.1, Double(y / H))); st.setSplitY(naviPos == 1 ? 1 - v : v) }, onReset: { st.setSplitY(0.5) })   // 自分地図が左下の時は、下からの割合で覚える
                            fadeSlot(items[1])
                        } }.overlay(paneShade).frame(width: lw)
                    } else { fadeSlot(items[0]).overlay(paneShade).frame(width: lw) }
                    if items.count > 1 {
                        HLSplitBar(vertical: true, onDrag: { x in st.splitX = min(0.9, max(0.1, Double(x / W))) }, onReset: { st.splitX = 0.5 })
                        fadeSlot(items[items.count - 1])
                    }
                    }
                }
            } }
            .coordinateSpace(name: "hlsplit")
            .overlay(alignment: .top) { HLMapRestore(st: st, v: st.paneVis) }   // 隠した地図を戻すボタン（ダイブ中だけ）
            .background(Color(red: 0.12, green: 0.16, blue: 0.23))
            // 1 つの窓の「さんぽ」：超球の画面の上に、さんぽの景色と地図を大きく重ねる（超球の画面は下で計算だけ続ける）。パネル・帯・浮かぶものはこの上
            .overlay { if st.walkMode, let v = HyperLabState.walkModeView { v().hlUI().transition(.opacity) } }
            // 新しい並びのシースルー：右のパネルと下の帯を、景色の上に透かして重ねる（ほかの浮かぶものはこの上）
            .overlay {
                if st.sideUI && ((!st.panelHidden && st.sideSee) || (st.barSee && barShown)) {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) { Spacer(minLength: 0); if !st.panelHidden && st.sideSee { sidePanel.hlUI() } }
                        if st.barSee && barShown { basicBar.hlUI() }
                    }.transition(.opacity)
                }
            }
            // 取り外したタブ（景色の上に浮かぶパネル。見出しをドラッグで動かす）
            .overlay { if st.sideUI { HLFloatLayer(view: self, st: st) } }
            // スーパーマップ（左下に浮かぶ。オプション）
            .overlay(alignment: .bottomLeading) {
                if st.superMap && !st.superMap3D { HLSuperMap(st: st, scale: CGFloat(st.uiScale) * 0.9) { st.superMap = false }.hlUI().padding(10) }
            }
            .overlay(alignment: .bottomTrailing) {                          // 3D の時：ものさしと 4 本の首だけ、右下に小さく
                if st.superMap3D { HLSuperMap(st: st, scale: CGFloat(st.uiScale) * 0.8, compact: true) { st.superMap3D = false }.hlUI().padding(10) }
            }
            // 画面のゲームパッド（下の真ん中。パネルを隠していても出す）
            .overlay(alignment: .bottom) {
                if st.padOn, let r = HyperLabState.walkRendererGet?() {
                    VirtualPad(game: r.game) { st.padOn = false; r.game.vClear() }.spaceControls().hlUI()
                        .padding(.bottom, 14).onAppear { r.set.gamepad = true }
                }
            }
            // さんぽメニュー（右上の少し下に浮かぶ。✕ で隠す。パネルの「さんぽメニュー」でまた出す）
            .overlay(alignment: .topTrailing) {
                // 閉じている時は、右上に小さな「さんぽ」ボタンだけ（押すとまた出る）
                if !st.sideUI, !st.walkMenu, HyperLabState.walkRendererGet?() != nil {
                    Button { withAnimation(.easeInOut(duration: 0.15)) { st.walkMenu = true } } label: {
                        Label("さんぽ", systemImage: "figure.walk").font(.caption).padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Color(red: 0.06, green: 0.09, blue: 0.16).opacity(0.8), in: Capsule())
                            .overlay(Capsule().stroke(Color(red: 0.2, green: 0.25, blue: 0.33)))
                    }.buttonStyle(.plain).foregroundStyle(Color(red: 0.55, green: 0.8, blue: 1.0)).hlUI().padding(.top, 74).padding(.trailing, 12)
                    .help("さんぽメニューを出す")
                }
                if !st.sideUI, st.walkMenu, let r = HyperLabState.walkRendererGet?() {
                    VStack(alignment: .trailing, spacing: 8) {
                        HLWalkMenu(r: r, close: { withAnimation(.easeInOut(duration: 0.15)) { st.walkMenu = false } }, openPanels: { st.walkPanelOn.toggle() }, panelsOn: st.walkPanelOn, toggleBar: { st.mainBarOn.toggle(); st.bump() }, barOn: st.mainBarOn)
                        if st.walkPanelOn, HyperLabState.walkPanel != nil { HLWalkPanels(st: st) }
                    }.hlUI().padding(.top, 74).padding(.trailing, 12)
                }
            }
            // 超球の設定（あまり触らないもの）：パネルの「設定」で出す浮かぶ窓。左下に（パネルを隠す時は一緒に隠す）
            .overlay(alignment: .bottomLeading) {
                if st.setOn && !st.panelHidden && !st.sideUI { settingsPopup.hlUI().padding(12).transition(.opacity) }
            }
            // パネルを隠している時：右下に小さな「パネル」ボタンだけ
            .overlay(alignment: .bottomTrailing) {
                if st.panelHidden && !(st.sideUI && barShown) {
                    Button { withAnimation(.easeInOut(duration: 0.18)) { st.panelHidden = false } } label: {
                        Label("パネル", systemImage: "slider.horizontal.3").font(.caption).padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Color(red: 0.06, green: 0.09, blue: 0.16).opacity(0.75), in: Capsule())
                            .overlay(Capsule().stroke(Color(red: 0.2, green: 0.25, blue: 0.33)))
                    }.buttonStyle(.plain).foregroundStyle(.secondary).hlUI().padding(12)
                    .help("パネルを出す（⌘⌥P）")
                }
            }
            // 新しい並び：右に縦のパネル（超球の画面の右に）
            if st.sideUI && !st.panelHidden && !st.sideSee { sidePanel.transition(.move(edge: .trailing).combined(with: .opacity)) }
            }
            if st.sideUI {
                if barShown && !st.barSee { basicBar.transition(.move(edge: .bottom).combined(with: .opacity)) }   // ふつうは景色の下に並べる（重ねない）
            } else if !st.panelHidden {
                HLScaled(s: CGFloat(st.uiScale), maxH: full.size.height * 0.42) { controls }.transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        }
        // ⌘⌥P：パネルを隠す・出す（見えないボタンでキーだけ受ける）
        .background(Button("") { withAnimation(.easeInOut(duration: 0.18)) { st.panelHidden.toggle() } }.keyboardShortcut("p", modifiers: [.command, .option]).opacity(0).allowsHitTesting(false))
        // ⌘＋・⌘−・⌘0：パネルと隅の表示の大きさ
        .background(Button("") { st.zoomUI(1) }.keyboardShortcut("=", modifiers: .command).opacity(0).allowsHitTesting(false))
        .background(Button("") { st.zoomUI(1) }.keyboardShortcut("+", modifiers: .command).opacity(0).allowsHitTesting(false))
        .background(Button("") { st.zoomUI(-1) }.keyboardShortcut("-", modifiers: .command).opacity(0).allowsHitTesting(false))
        .background(Button("") { st.zoomUI(0) }.keyboardShortcut("0", modifiers: .command).opacity(0).allowsHitTesting(false))
        .modifier(HLHooks(st: st))                                    // キー・窓を閉じた時など（どちらの並びでも）
        .background(Color(red: 3 / 255, green: 7 / 255, blue: 18 / 255))
        .preferredColorScheme(.dark)
    }
    /// 左の窓をおおう黒
    ///   黒とシースルーは、ダイブの出入りの知らせ（paneVis）を自分で見張る部品に分ける（外の closure の描き直しに任せると、合図が届かず透けないことがあった）
    var paneShade: some View { HLPaneShade(st: st, v: st.paneVis) }
    /// 画面の中身が変わる時（ダイブ ⇄ ダイブなし）：前の絵と次の絵を重ねて、スーッと切りかえる
    ///   ダイブの出入りでは、ダイブ中・ダイブなしの 2 つの候補の窓を両方置いておき、見せる・隠すだけ（窓を作り直さない）
    func fadeSlot(_ k: Int) -> some View {
        let d0 = st.paneDive, cur = st.paneKey(k, dive: d0), alt = st.paneKey(k, dive: !d0)
        let keys: [Int] = alt == cur ? [cur] : [cur, alt].sorted()          // 並びの順は決まった順（入れかえで並びが変わらないように）
        return ZStack {
            ForEach(keys, id: \.self) { key in
                let on = key == cur
                slot(k, dive: on ? d0 : !d0).transition(.opacity)
                    .opacity(on ? 1 : 0).allowsHitTesting(on).zIndex(on ? 1 : 0)
                    .environment(\.hlPaneActive, on)
            }
        }.animation(st.paneBusy ? nil : .easeInOut(duration: 0.7), value: cur)   // 黒い間は重ねずに入れかえる
    }
    @ViewBuilder func slot(_ k: Int, dive: Bool) -> some View {
        let both = st.lowView == 2 && st.walkView && !dive, m2 = st.map2 && dive, wipeK = st.lowView == 1 && st.walkView && !dive
        switch k {
        case 0:
            if both { if st.lowSwap { scenePane(dive) } else { bothDivePane } }
            else if st.diveOverview && dive {
                pane(.right, st.s3Flat ? (st.poleEN ? "S³ resident's map\nme at center\nball surface = antipode" : "S³ の住人の地図\n自分が真ん中\n玉の表面＝対せき点") : "自分地図\n自分が真ん中\n進む向きが上", overview: true).id(3)
                    .overlay(alignment: .bottomTrailing) {                // 自分地図 ⇄ S³ の住人の地図
                      HStack(spacing: 6) {
                        Button { st.hideNavi = true } label: { Image(systemName: "eye.slash").font(.system(size: 14)) }
                            .buttonStyle(.plain).foregroundStyle(Color.white.opacity(0.75))
                            .help("自分地図を隠す（描かないので軽くなる）。戻すのは上の「自分地図」のボタンか、設定の「画面」")
                        Button { st.naviCarve.toggle(); st.bump() } label: { Image(systemName: st.naviCarve ? "eye.circle.fill" : "eye.circle").font(.system(size: 17)) }
                            .buttonStyle(.plain).foregroundStyle(st.naviCarve ? Color(red: 0.84, green: 1, blue: 0.18) : Color.white.opacity(0.75))
                            .help("自分地図を、手前から自分（真ん中）まで 球でえぐって中をのぞく。半径・ふちは「切る」タブの「自分地図」で")
                        Toggle(st.poleEN ? "resident's map" : "住人の地図", isOn: $st.s3Flat).toggleStyle(.button).controlSize(.mini).font(.system(size: 10.5))
                            .help("自分地図と、S³ の住人の地図（自分を真ん中に、まわりを本当の距離と向きのまま置いた半径 180° の玉。正距方位図法の 3D 版）を切りかえる")
                      }.hlUI().padding(8)
                    }
                    .overlay(alignment: st.naviPos == 2 ? .topLeading : .topTrailing) {   // 右の窓にいる時は、右のパネル・メニューに隠れないよう、左上の札の下へ
                        paneRotateButton.hlUI().padding(st.naviPos == 2 ? 8 : 6).padding(.top, st.naviPos == 2 ? 62 : 0)
                    }   // ダイブの 3 つの窓を回す（自分地図の右上の端）
            } else {
                pane(.left, "【操作側】3D の球（リングを積む）　ドラッグで傾ける・⇧＋横ドラッグで W-Z").id(0)
            }
        case 1:
            if m2 { pane(.right, st.ovCaption, overview: true, motion: true).id(4) }
            else if wipeK { pane(.right, "【ダイブ画面】今いる所のまわり　ドラッグで回り込む", wipe: true).id(5) }
            else if both && st.lowSwap { bothDivePane }
            else { scenePane(dive) }
        default: pane(.right, "【観察側】4D の超球（球殻を積む）　ドラッグで見る向き").id(2)
            .overlay(alignment: .bottom) {                              // 4D で切る間：切り口をさぐる再生の帯（下の真ん中）
                if st.cutOn && st.cutKind == 2 && !st.walkMode && st.sphereBig { HLCutPlayer(st: st).hlUI().padding(.bottom, 3).transition(.opacity) }
            }
        }
    }
    /// ダイブの 3 つの窓（自分地図・下の地図・ダイブ画面）の置き場所を回す（左上 → 左下 → 右 → 左上）。パネルの「⟳ 並び」と同じ
    var paneRotateButton: some View {
        Button { withAnimation(.easeInOut(duration: 0.35)) { st.diveRot = (st.diveRot + 1) % 3 }; st.bump() } label: {
            HLRotateIcon(step: st.diveRot).frame(width: 26, height: 20)
                .frame(width: 32, height: 26).background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.25), lineWidth: 1))
        }.buttonStyle(.plain).help("窓を回す（ダイブの間だけ）：自分地図・下の地図・ダイブ画面の置き場所を順に入れかえる（左上 → 左下 → 右）。大きな右の窓で見たい地図を回してくる。3 回で元に。ダイブを出る時は元の並びに戻ってから出る")
    }
    /// 景色の場所：さんぽの景色か、一人称のダイブ画面
    @ViewBuilder func scenePane(_ dive: Bool) -> some View {
        if st.lowFirst && st.walkView && !dive { pane(.right, "【ダイブ 1 人称】自分の目で見る　ドラッグで見回す", wipe: true, wipeFirst: true).id(7) }
        else { walkPane.id(1) }
    }
    /// 「両方」の時のダイブ画面
    var bothDivePane: some View { pane(.right, "【ダイブ画面】今いる所のまわり　ドラッグで回り込む", wipe: true, wipeMain: true).id(6) }
    /// さんぽの景色（さんぽの窓と同じ景色。ここでは見るだけ。歩くのはさんぽの窓・コントローラーで）
    var walkPane: some View {
        ZStack(alignment: .topLeading) {
            WalkScenePane()
            HLHandoffNote(live: st.live)
            Text("【さんぽの景色】今いる所から見た S³（歩くのはさんぽの窓・コントローラーで）").font(.system(size: 11)).padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color(red: 0.06, green: 0.09, blue: 0.16).opacity(0.9), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(red: 0.2, green: 0.25, blue: 0.33)))
                .hlUI().padding(8).padding(.trailing, 225).allowsHitTesting(false)
            lowSwitch
        }
    }
    /// ダイブしていない間の画面の切りかえ：さんぽの景色・ダイブ画面・両方
    var lowSwitch: some View {
        HStack(spacing: 3) {
            ForEach([(0, "景色"), (1, "ダイブ"), (2, "両方")], id: \.0) { v, n in
                Button { st.lowView = v; st.bump() } label: {
                    Text(n).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.white.opacity(st.lowView == v ? 1 : 0.7))
                        .frame(width: 44, height: 20).background(st.lowView == v ? Color.white.opacity(0.2) : Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.white.opacity(st.lowView == v ? 0.55 : 0.12), lineWidth: 1))
                }.buttonStyle(.plain)
            }
            Button { st.lowFirst.toggle(); st.bump() } label: {
                Text("1人称").font(.system(size: 11, weight: .semibold)).foregroundStyle(st.lowFirst ? Color(red: 0.55, green: 1, blue: 0.75) : Color.white.opacity(0.7))
                    .frame(width: 42, height: 20).background(st.lowFirst ? Color.white.opacity(0.2) : Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))
            }.buttonStyle(.plain).help("さんぽの景色の場所を、一人称のダイブ画面にする（ダイブしていない間）")
            if st.lowView == 2 {
                Button { st.lowSwap.toggle(); st.bump() } label: {
                    Image(systemName: "arrow.up.arrow.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(st.lowSwap ? Color(red: 0.55, green: 1, blue: 0.75) : Color.white.opacity(0.7))
                        .frame(width: 26, height: 20).background(st.lowSwap ? Color.white.opacity(0.2) : Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))
                }.buttonStyle(.plain).help("さんぽの景色とダイブ画面の上下を入れかえる")
            }
        }
        .hlUI().help("ダイブしていない間に出す画面。景色：さんぽの景色。ダイブ：景色の場所にダイブ画面。両方：上にダイブ画面、下にさんぽの景色（⇅ で上下を入れかえる。3D の球はその間消える。超球の窓のレイアウトの動画にも入る）")
        .frame(maxWidth: .infinity, alignment: .topTrailing).padding(8)
    }
    /// シースルーの時、右のパネルと下の帯にかくれないように、右の画面の札（周回・座標・角度・メーター）をよける幅
    var seeTrail: CGFloat { st.sideUI && st.sideSee && !st.panelHidden ? Self.sideW * CGFloat(st.uiScale) : 0 }
    /// 右のパネルの幅と、その中でスクロールバーのために右に空ける幅（つまみやボタンがスクロールバーの下にもぐらないように）
    static let sideW: CGFloat = 352, sideBarGap: CGFloat = 22
    var seeBottom: CGFloat { st.sideUI && st.barSee && barShown ? 38 * CGFloat(st.uiScale) : 0 }
    /// 切り口さがしの帯（下の真ん中）が出ている間、右下の色の配合の札を その上へよける高さ
    var cutBarLift: CGFloat { st.cutOn && st.cutKind == 2 && !st.walkMode ? 26 : 0 }
    /// 下の帯を出すか：「いつも出す」なら右のパネルを隠しても残る
    var barShown: Bool { st.barAlways || !st.panelHidden }
    func pane(_ side: HyperLabRenderer.Side, _ tag: String, overview: Bool = false, motion: Bool = false, wipe: Bool = false, wipeMain: Bool = false, wipeFirst: Bool = false) -> some View {
        ZStack(alignment: .topLeading) {
            HyperPane(side: side, st: st, overview: overview, motion: motion, wipe: wipe, wipeMain: wipeMain, wipeFirst: wipeFirst)
                .onContinuousHover { ph in                              // 右の超球の上にカーソルがある間は、⇧ を左のアナロジー球（z の矢印など）に使わない
                    guard side == .right && !overview else { return }
                    switch ph { case .active: HyperLabState.cursorOnRight = true; case .ended: HyperLabState.cursorOnRight = false }
                }
                .gesture(DragGesture(minimumDistance: 1).onChanged { g in
                    let first = last == .zero                          // つまみ始め（切り口の面をつまんだか見る）
                    let d = CGSize(width: g.translation.width - last.width, height: g.translation.height - last.height); last = g.translation
                    #if os(macOS)
                    let opt = NSEvent.modifierFlags.contains(.option)
                    #else
                    let opt = false
                    #endif
                    #if os(macOS)
                    if side == .left && !overview { st.roundFollow = NSEvent.modifierFlags.contains(.shift) && !opt }   // 輪郭の正円の向き：⇧＋ドラッグの時だけ追いかける
                    #else
                    if side == .left && !overview { st.roundFollow = false }
                    #endif
                    if opt && side == .left && !overview {             // 左の ⌥＋ドラッグ：見る向き（カメラ）だけを回し、右も同じ角度にそろえる（4D の回転は変えない）。右の超球の ⌥ はふつうのドラッグのまま
                        st.lViewYaw = HyperLabState.norm(st.lViewYaw - Double(d.width) * 0.008); st.lViewPitch = max(-1.5, min(1.5, st.lViewPitch + Double(d.height) * 0.008))
                        st.viewYaw = st.lViewYaw; st.viewPitch = st.lViewPitch
                        st.alignT0 = -9; st.bump(); return
                    }
                    if side == .left {
                        #if os(macOS)
                        let shift = NSEvent.modifierFlags.contains(.shift)
                        #else
                        let shift = false
                        #endif
                        if st.lzw == 5 {                                // 4D 変身：今見えている軸で回す（積み重ねた回転に足す。右の超球にもかかる）
                            let len = (d.width * d.width + d.height * d.height).squareRoot()
                            if shift { st.extraRot(2, 3, Double(d.width) * 0.012) }          // ⇧＋横：今の見え方の z と w の間で回す
                            else if len > 0 {                                              // w を使う 3 つだけ：上下 Y-W・左右 X-W（今の見え方の軸で。X-Y はまぜない）
                                st.extraRot(1, 3, Double(d.height) * 0.012)
                                st.extraRot(0, 3, -Double(d.width) * 0.012)
                            }
                        } else if st.p3 {                         // 投影（新）：ふつうのドラッグは見えている 2 本と w、⇧＋横はつぶれている軸と w
                            let dw = Double(d.width) * 0.012, dh = Double(d.height) * 0.012
                            switch st.hide3 {
                            case 1: if shift { st.pitch = HyperLabState.norm(st.pitch + dw) } else { st.roll = HyperLabState.norm(st.roll + dw); st.zw = HyperLabState.norm(st.zw + dh) }      // y を捨てる：⇧ Y-W、左右 X-W、上下 Z-W
                            case 0: if shift { st.roll = HyperLabState.norm(st.roll + dw) } else { st.zw = HyperLabState.norm(st.zw + dw); st.pitch = HyperLabState.norm(st.pitch + dh) }    // x を捨てる：⇧ X-W、左右 Z-W、上下 Y-W
                            default: if shift { st.zw = HyperLabState.norm(st.zw + dw) } else { st.pitch = HyperLabState.norm(st.pitch + dh); st.roll = HyperLabState.norm(st.roll + dw) } // z を捨てる：いつもと同じ
                            }
                        } else if st.lzw == 7 {                         // 軸入れかえ：見えている 2 本と w の回転（左右＝左の x の所、上下＝左の y の所）
                            let dw = Double(d.width) * 0.012, dh = Double(d.height) * 0.012
                            switch st.axViewIdx() {
                            case 1: st.pitch = HyperLabState.norm(st.pitch + dw); st.zw = HyperLabState.norm(st.zw + dh)     // y・z・w：左右 Y-W、上下 Z-W
                            case 2: st.zw = HyperLabState.norm(st.zw + dw); st.roll = HyperLabState.norm(st.roll + dh)       // z・x・w：左右 Z-W、上下 X-W
                            default: st.pitch = HyperLabState.norm(st.pitch + dh); st.roll = HyperLabState.norm(st.roll + dw) // x・y・w：いつもと同じ
                            }
                        } else if shift { st.zw = HyperLabState.norm(st.zw + Double(d.width) * 0.012); if st.lzw == 4 && !st.wSwapNow() { if st.zwMorph == 0 { if st.zwEyeNow() < 0.02 { st.zwCapturePhi() }; st.zwAxis = 1 }; st.zwEyeOn = true } }   // 投影（回転）：回し始めに右の z の向きをおぼえる
                        else if st.lzw == 4 && st.zwMorph == 1 {        // y が z に化けている：上下ドラッグ ＝ Z-W（前後の傾きと同じ向きに回る）
                            st.zw = HyperLabState.norm(st.zw + Double(d.height) * 0.012); st.roll = HyperLabState.norm(st.roll + Double(d.width) * 0.012)
                        } else if st.lzw == 4 && st.zwMorph == 2 {      // x が z に化けている：左右ドラッグ ＝ Z-W（左右の傾きと同じ向きに回る）
                            st.pitch = HyperLabState.norm(st.pitch + Double(d.height) * 0.012); st.zw = HyperLabState.norm(st.zw - Double(d.width) * 0.012)
                        }
                        else { st.pitch = HyperLabState.norm(st.pitch + Double(d.height) * 0.012); st.roll = HyperLabState.norm(st.roll + Double(d.width) * 0.012) }
                    } else if side == .right && !overview && !wipe && !motion && st.axes && st.diveT <= 0.05 && !st.groundOn && (st.axGrabPlane != nil || (first && st.axGrabStart(g.startLocation))) {
                        if st.axTilt { st.axTiltDrag(Double(d.width), Double(d.height)) } else { st.axGrabDrag(Double(d.width), Double(d.height)) }   // 右の軸の矢印をつかんで回す（選んだ面・つかんだ軸と w・w は引いた方へ倒す）
                    } else if motion {                                 // 下の地図：手で回す（離すと元へ戻る）
                        st.ovDragging = true; st.ovDragYaw -= Double(d.width) * 0.008; st.ovDragPitch += Double(d.height) * 0.008
                    } else if overview && st.naviLive {                // 自分地図：手で少し回して 奥行きを確かめる（離すと ゆっくり元へ戻る。右の超球の見る向きは変えない）
                        st.naviDragBy(Double(d.width), Double(d.height))
                    } else if st.groundOn && !overview && opt {          // 4D の地上の ⌥＋ドラッグ：目に映った 3 次元の景色を、まわりから眺める
                        st.viewYaw -= Double(d.width) * 0.008; st.viewPitch = st.pitchDragged(Double(d.height) * 0.008)
                    } else if st.groundOn && !overview {
                        // 4D の地上：目は動かさずに首を振る（左右 ＝ 進む向きから右・左へ、上下 ＝ 空・足もとへ）。ダイブ中も同じ
                        st.groundYaw = HyperLabState.norm(st.groundYaw - Double(d.width) * 0.006)
                        st.groundPitch = max(-1.2, min(1.2, st.groundPitch + Double(d.height) * 0.006))
                    } else if (st.diveT > 0.05 || wipe) && !overview {
                        // ズーム中：自分のまわりを回す（鏡に合わせて左右の向きをそろえる）。離すと所定の角度へゆっくり戻る
                        st.diveDragging = true
                        st.diveYawOff += Double(d.width) * 0.008 * (st.diveLive > 0.65 ? 1 : -1); st.divePitchOff = max(-1.4, min(1.4, st.divePitchOff + Double(d.height) * 0.008))
                    } else if side == .right && st.bassariNow && !overview && !wipe && (st.faceGrab || (first && st.faceHitAt(g.startLocation))) {   // ばっさりの切り口の面をつまんで引きはなす
                        st.faceDragTo(g.translation)
                    } else if st.sliceSolidNow && !overview && !wipe {  // 4D の切り口の球：つまんで 3D にぐるぐる回す（見る向きは回さない）
                        st.sliceDrag(Double(d.width) * 0.01, Double(d.height) * 0.01)
                    } else if st.knifeOn && !overview && !wipe {        // ナイフモード：超球をドラッグすると、その経度から切れていく（見る向きは回さない）
                        st.knifeStart = g.startLocation; st.knifePtr = g.location; st.knifeDown = true
                    } else {
                        st.viewYaw -= Double(d.width) * 0.008; st.viewPitch = st.pitchDragged(Double(d.height) * 0.008)
                    }
                    st.bump()
                }.onEnded { _ in last = .zero; st.sliceRelease(); st.axGrabEnd()
                    #if os(macOS)
                    st.faceRelease(keep: NSEvent.modifierFlags.contains(.shift))   // ⇧ を押しながらはなす：断面の形のまま切り口だけへ
                    #else
                    st.faceRelease()
                    #endif
                    st.diveDragging = false; st.ovDragging = false; st.ovDragT = CACurrentMediaTime(); st.naviDragging = false; st.naviDragT = CACurrentMediaTime(); st.knifeDown = false; st.knifePtr = nil })
                .simultaneousGesture(SpatialTapGesture().onEnded { v in
                    if side == .right && !overview && !wipe && !motion && st.meteorArm {   // 隕石：押した所へ落とす
                        let sz = HyperLabState.rightViewSize; guard sz.width > 1 && sz.height > 1 else { return }
                        st.meteorClick = CGPoint(x: v.location.x / sz.width, y: v.location.y / sz.height); st.bump(); return
                    }
                    #if os(macOS)
                    if side == .right && !overview && !wipe && !motion && NSEvent.modifierFlags.contains(.shift) && st.cutOn && st.cutKind == 2 && st.cut4Keep == 0 { st.unwarpSlice(); return }   // ⇧ クリック：断面の形のままの球を 丸い球へ
                    #endif
                    if side == .right && !overview && !wipe && !motion && st.axes && st.cutOn && st.cutKind == 2 && st.cut4Keep == 0 {   // 切り口だけの軸の名前：その軸で切ったばっさりへ。真ん中（つぶれた軸）：元のばっさりへ戻る
                        let sz = HyperLabState.rightViewSize; guard sz.width > 1 && sz.height > 1 else { return }
                        func d(_ p: CGPoint) -> CGFloat { hypot(p.x * sz.width - v.location.x, p.y * sz.height - v.location.y) }
                        if let best = HyperLabState.sliceAxisHit.min(by: { d($0.value) < d($1.value) }), d(best.value) < 30 { st.sliceTo(best.key) }
                        else if let c = HyperLabState.sliceCenterHit, d(c) < 40 { st.sliceBack() }
                        return
                    }
                    if side == .right && !overview && !wipe && !motion && st.axes {   // 右の超球の x・y・z の札：押すと w と入れかえる（もう一度で戻す）
                        let sz = HyperLabState.rightViewSize; guard sz.width > 1 && sz.height > 1 else { return }
                        var best = -1, bd: CGFloat = 34
                        for (k, p) in HyperLabState.rightAxisHit where (k <= 2 && (k != 2 || st.zSwapOK)) || k == 3 { let dd = hypot(p.x * sz.width - v.location.x, p.y * sz.height - v.location.y); if dd < bd { bd = dd; best = k } }
                        let ah = st.diveT <= 0.05 ? st.axArrowHitD(v.location) : nil
                        if let h = ah, best < 0 || (bd > 22 && h.d < bd) { st.axSelToggle(h.k) }   // 矢印（矢じりも）のクリック：回す軸を選ぶ・外す。文字の上（22 ピクセル以内）はいつも文字（z のアナロジーの切りかえ・w との入れかえ）
                        else if best == 3 { st.pressRightW(back: HyperLabState.shiftDown()) }      // w：直前の組み合わせの回転を ＋90° 続ける（⇧ で −90°）
                        else if best >= 0 { st.pressRightAxis(best, back: HyperLabState.shiftDown()) }   // 押すたびに ＋90°（⇧ で −90°）
                        else { st.axSelClear() }                     // 矢印以外の所：選ぶのをやめる
                        return
                    }
                    guard side == .left && !overview && [0, 1, 2, 3, 4, 5, 8].contains(st.lzw) && st.axes else { return }   // 投影（回転）：x・y の札をクリックすると、その軸が z に化ける
                    let sz = HyperLabState.leftViewSize; guard sz.width > 1 && sz.height > 1 else { return }
                    var best = -1, bd: CGFloat = 46
                    for (k, p) in HyperLabState.leftAxisHit { let dd = hypot(p.x * sz.width - v.location.x, p.y * sz.height - v.location.y); if dd < bd { bd = dd; best = k } }
                    guard best >= 0 else { return }
                    if st.lzw == 5 { return }                          // 4D 変身：札のクリックは使わない
                    if st.p3 {                                        // 投影（新）・輪郭：クリックした軸へつぶれを移す
                        if best > 2 { return }                         // 縦の z(w)／z の札は押せない札（入れかえは右の z の札で）
                        if best <= 2 { if st.wHide != !st.analogyOn { st.toggleWHide() }; st.setHide3(best); st.bump() }   // 入れかえは、ふだんの形（3D球アナロジーの入・切）へ戻す
                        return
                    }
                    if best == 2 { return }                           // 縦の z(w)／z の札は押せない札（入れかえは右の z の札で。名前と光で今の意味を見せる）
                    guard st.lzw == 4 && !st.wSwapNow() else { return }   // x・y の札で z に化けさせるのは投影（回転）だけ（アナロジーを捨てるモードでは縦がもう z）
                    let m = best == 1 ? 1 : 2
                    st.zwMorph = st.zwMorph == m ? 0 : m; st.bump()
                })
                .onContinuousHover { ph in                            // ナイフモード：押さずに指している所に刃の線を出す
                    if side == .left && !overview {                    // 投影（新）：つぶれを移せる札を指すと、指のカーソルと【 】の札
                        var h = -1
                        if case .active(let p) = ph, st.p3, st.axes {       // 縦の z(w)／z の札は押せない（入れかえは右の z の札で）
                            let sz = HyperLabState.leftViewSize; var bd: CGFloat = 46
                            for (k, q) in HyperLabState.leftAxisHit where k <= 2 && k != st.hide3 { let dd = hypot(q.x * sz.width - p.x, q.y * sz.height - p.y); if dd < bd { bd = dd; h = k } }
                        }
                        if st.hoverAxis != h { st.hoverAxis = h; st.bump() }
                        #if os(macOS)
                        if h >= 0 { NSCursor.pointingHand.set() } else if st.p3 { NSCursor.arrow.set() }
                        #endif
                        return
                    }
                    if side == .right && !overview && !wipe && !motion {      // 右の超球の札を指す：その札と左の対応する札を光らせる（x・y・z は押せる）
                        var h = -1
                        if case .active(let p) = ph, st.axes {
                            let sz = HyperLabState.rightViewSize; var bd: CGFloat = 34
                            for (k, q) in HyperLabState.rightAxisHit { let dd = hypot(q.x * sz.width - p.x, q.y * sz.height - p.y); if dd < bd { bd = dd; h = k } }
                        }
                        let was = st.rightHover
                        if was != h { st.rightHover = h; st.bump() }
                        #if os(macOS)
                        if h >= 0 && h <= 2 && (h != 2 || st.zSwapOK) { NSCursor.pointingHand.set() }
                        else if h < 0, case .active(let p) = ph, st.axes, st.axArrowHit(p) != nil { NSCursor.openHand.set() }   // 矢印の上：つかめる手
                        else if h >= 0 || was >= 0 { NSCursor.arrow.set() }
                        #endif
                    }
                    guard side == .right && !overview && !wipe && !motion else { return }
                    if case .active(let p) = ph, st.knifeOn { st.knifeHover = p; st.bump() } else if st.knifeHover != nil { st.knifeHover = nil; st.bump() }
                }
                .simultaneousGesture(MagnificationGesture().onChanged { k in
                    if st.freeCam && st.diveThird && !overview && !motion && !wipeFirst && (st.diveT > 0.05 || wipe) {   // フリーカメラ：ピンチで寄る・引く
                        if pinch0 == nil { pinch0 = st.freeDist }
                        st.setFreeDist(pinch0! / Double(k)); st.bump(); return
                    }
                    guard !wipe else { return }
                    if pinch0 == nil { pinch0 = side == .left ? st.leftDist : st.viewDist }
                    let d = max(2.2, min(30, pinch0! / Double(k)))
                    if side == .left { st.leftDist = d } else { st.viewDist = d }
                    st.bump()
                }.onEnded { _ in pinch0 = nil })
            if motion && st.s2Map { HLIfActive { HLS2Dive(st: st).hlUI() } }
            if overview && !motion && st.s3Flat { HLIfActive { HLS3Map(st: st).hlUI() } }     // S³ の住人の地図：自分地図の上に重ねる（自分地図は描くのを休む）                  // S² のダイブ：下の地図の上に重ねる（下の地図は描くのを休む）
            Text(tag).font(.system(size: 11)).padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color(red: 0.06, green: 0.09, blue: 0.16).opacity(0.9), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(red: 0.2, green: 0.25, blue: 0.33)))
                .hlUI().padding(8).padding(.trailing, wipe ? 225 : 0).allowsHitTesting(false)
            if overview && !motion { HLNoteLabel(live: st.live) }
            if wipe { lowSwitch }
            if motion {                                                   // 下の地図の切りかえ：消失させる軸を選ぶ
                HStack(spacing: 2) {
                    ForEach([(1, "X", 0), (0, "Y", 1), (2, "Z", 2), (3, "W", 3)], id: \.0) { v, n, k in
                        let c = HyperLabRenderer.axisCol[k], on = st.ovView == v && !st.s2Map
                        Button { if st.s2Map { st.s2Map = false; st.ovView = v } else if st.ovView == v { st.ovFlip.toggle() } else { st.ovView = v; st.ovFlip = false } } label: {
                            Text(n).font(.system(size: 11.5, weight: .bold)).foregroundStyle(Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)))
                                .frame(width: 21, height: 19).background(on ? Color.white.opacity(0.2) : Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.white.opacity(on ? 0.55 : 0.12), lineWidth: 1))
                        }.buttonStyle(.plain)
                    }
                    Button { st.s2Map.toggle() } label: {                   // S² のダイブ（z を捨てた球面の上をすべる）
                        Text("S²").font(.system(size: 11.5, weight: .bold)).foregroundStyle(st.s2Map ? Color(red: 0.55, green: 1, blue: 0.75) : Color.white.opacity(0.75))
                            .frame(width: 25, height: 19).background(st.s2Map ? Color.white.opacity(0.2) : Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.white.opacity(st.s2Map ? 0.55 : 0.12), lineWidth: 1))
                    }.buttonStyle(.plain).help("S² のダイブ：今の動きを、z を捨てた球面 S² の上に写して、すぐ上から追いかける（アナロジー球のリングの上をすべる）。緯度＝いる球殻（アナ極からの角度）、経度＝x・y の向き")
                    if st.ovView == 3 && !st.s2Map {
                        Menu {
                            Picker("切り方", selection: $st.ovFx) {
                                Text("おまかせ").tag(0); Text("半分に切る").tag(1); Text("くさびで開く").tag(2); Text("玉ねぎむき").tag(3); Text("ポリゴン崩し").tag(4); Text("回る断面").tag(5)
                            }
                        } label: {
                            Image(systemName: "scissors").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color(red: 1, green: 0.8, blue: 0.55))
                                .frame(width: 22, height: 19).background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))
                        }.buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("W 消失地図の切り方。おまかせは、ほかの地図と同じく、走りに合わせて切ったり透かしたりする")
                        Button { st.ovZoom.toggle() } label: {
                            Image(systemName: st.ovZoom ? "minus.magnifyingglass" : "plus.magnifyingglass").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(st.ovZoom ? Color(red: 1, green: 0.75, blue: 0.85) : Color.white.opacity(0.75))
                                .frame(width: 22, height: 19).background(st.ovZoom ? Color.white.opacity(0.2) : Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))
                        }.buttonStyle(.plain).help("真ん中へ寄って、赤玉と紫玉が重なっている所を見る")
                    }
                    Button { st.ovShuffle.toggle() } label: {
                        Image(systemName: "shuffle").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(st.ovShuffle ? Color(red: 0.55, green: 1, blue: 0.75) : Color.white.opacity(0.7))
                            .frame(width: 22, height: 19).background(st.ovShuffle ? Color.white.opacity(0.2) : Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))
                    }.buttonStyle(.plain).help("消失させる軸を、14 秒ごとにランダムに切りかえる")
                    Button { st.hideOv = true } label: {
                        Image(systemName: "eye.slash").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color.white.opacity(0.75))
                            .frame(width: 22, height: 19).background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))
                    }.buttonStyle(.plain).help("下の地図を隠す（描かないので軽くなる）。戻すのは上の「下の地図」のボタンか、設定の「画面」")
                }
                .hlUI().help("下の地図で消失させる軸を選ぶ。選んでいるボタンをもう一度押すと、w の向きが反転する。Y：w が上で球層は水平。X：w が右で球層は縦。Z：w が手前でアナ極が正面。W：赤と紫が真ん中で重なり、走りに合わせて切ったり透かしたりして中を見せる")
                    .frame(maxWidth: .infinity, alignment: .topTrailing).padding(8)
            }
            if side == .right && !overview && !wipe && st.sphereBig {   // 小さい窓に回した時は隠す
                HLDiveOverlay(live: st.live)                                  // ダイブの最後：さんぽの景色へ溶け込む
                HLAnglesLabel(st: st, live: st.live).hlUI()                          // 左下の向きの札（押すと つまみの帯）
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(8).padding(.bottom, seeBottom)
                HLLapLabel(live: st.live, scale: CGFloat(st.uiScale)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(.trailing, seeTrail)   // 周回（右上の隅に小さく）
                HLPassLabel(live: st.live, scale: CGFloat(st.uiScale)).padding(.trailing, seeTrail)
                VStack(alignment: .leading, spacing: 0) { HLCoordLabel(live: st.live, scale: CGFloat(st.uiScale)); HLFireLabel(live: st.live, scale: CGFloat(st.uiScale)); HLDonutView(st: st, live: st.live, scale: CGFloat(st.uiScale)) }.hlUI().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.trailing, seeTrail)   // 走行中の座標（左上）
                HLMixLabel(live: st.live, scale: CGFloat(st.uiScale)).hlUI().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(.trailing, seeTrail).padding(.bottom, seeBottom + cutBarLift).animation(.easeInOut(duration: 0.18), value: cutBarLift)   // 色の配合の札（なめらか。右下。切り口さがしの帯が出ている間は その上へ）
                HLMeterLabel(live: st.live, scale: CGFloat(st.uiScale)).hlUI().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.trailing, seeTrail).padding(.bottom, seeBottom)   // 速度メーター（下）
            }
        }
    }
}

#if os(macOS)
/// Mac：Metal 版の試作を別の窓で
enum HyperLabWindow {
    static var window: NSWindow?
    /// 超球 ⇄ さんぽ（⇧⌘J）：この窓の画面を切りかえる（窓がなければ開く）
    static func flip() {
        if window == nil { open(); return }
        window?.makeKeyAndOrderFront(nil); HyperLabState.toggleWalkMode?()
    }
    /// さんぽの窓（球面さんぽ）
    static var walkWindow: NSWindow? { NSApp.windows.first { $0 !== window && $0.isVisible && $0.title.hasPrefix("球面さんぽ") } }
    /// 隠したさんぽの窓（前の形。メニューからまた出す）
    static weak var walkWinRef: NSWindow?
    static func hideWalk() {
        guard window != nil, let wk = walkWindow else { return }
        walkWinRef = wk; wk.orderOut(nil); window?.makeKeyAndOrderFront(nil)
    }
    static func showWalkWindow() { (walkWindow ?? walkWinRef)?.makeKeyAndOrderFront(nil) }
    static func open() {
        if let w = window { w.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "超球（Metal 版の試作）"; w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: .darkAqua)
        w.contentView = NSHostingView(rootView: HyperLabView())
        w.setFrameAutosaveName("S3WalkHyperLab"); if !w.setFrameUsingName("S3WalkHyperLab") { w.center() }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
            window = nil; HyperLabState.walkShut = false; HyperLabState.walkModeNow = false
            if let wk = walkWinRef, !wk.isVisible { wk.makeKeyAndOrderFront(nil) }   // さんぽの窓を隠していたら、出す（アプリが窓なしにならないように）
        }
        window = w; w.makeKeyAndOrderFront(nil)
    }
}
#endif

/// 4D で切る間だけ、右の超球の画面の下に出る「切り口さがし」の帯：切る向き・戻る・再生／一時停止・進む・位置・速さ
struct HLCutPlayer: View {
    @ObservedObject var st: HyperLabState
    static let speeds: [Double] = [0.25, 0.5, 1, 2]
    var body: some View {
        let ax = max(0, min(3, st.cut4Axis)), name = ["x′", "y′", "z′", "w′"][ax]
        let cols = [Color(red: 1, green: 0.42, blue: 0.42), Color(red: 0.4, green: 0.95, blue: 0.5), Color(red: 0.45, green: 0.7, blue: 1), Color(red: 0.75, green: 0.55, blue: 1)], tint = cols[ax]
        HStack(spacing: 8) {
            HStack(spacing: 2) {                                        // 切る向き
                ForEach(0..<4, id: \.self) { k in
                    Button { st.setCutAxis(k) } label: {
                        Text(["x′", "y′", "z′", "w′"][k]).font(.system(size: 12, weight: k == ax ? .bold : .regular, design: .serif)).italic()
                            .foregroundStyle(cols[k].opacity(k == ax ? 1 : 0.6))   // 軸の色の文字
                            .frame(width: 22, height: 18)
                            .background(k == ax ? Color.white.opacity(0.16) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                    }.buttonStyle(.plain).help("この向きで切る（超平面の向き）")
                }
            }
            Button { st.stepCut(-0.05) } label: { Image(systemName: "backward.frame.fill") }.buttonStyle(.plain).help("少しもどす（−0.05）")
            Button { st.setSweep(!st.cutSweep) } label: {
                Image(systemName: st.cutSweep ? "pause.fill" : "play.fill").font(.system(size: 14)).frame(width: 24, height: 20)
                    .background(Color.white.opacity(0.12), in: Circle())
            }.buttonStyle(.plain).help(st.cutSweep ? "一時停止" : "再生：切り口を行ったり来たり動かす（今の位置から）")
            Button { st.stepCut(0.05) } label: { Image(systemName: "forward.frame.fill") }.buttonStyle(.plain).help("少し進める（＋0.05）")
            Button { st.setFollow(!st.cutFollow) } label: {
                Image(systemName: "figure.walk").font(.system(size: 12, weight: st.cutFollow ? .bold : .regular)).frame(width: 24, height: 20)
                    .foregroundStyle(st.cutFollow ? Color.white : Color.white.opacity(0.7))
                    .background(st.cutFollow ? tint.opacity(0.45) : Color.white.opacity(0.12), in: Circle())
            }.buttonStyle(.plain).help(st.cutFollow ? "追いかけをやめる" : "追いかけ輪切り：刃の位置が 歩いている所（彗星）を追いかける")
            Slider(value: Binding(get: { st.cutPos }, set: { st.cutPos = $0; st.cutSweep = false; st.cutFollow = false; st.bump() }), in: -1...1).controlSize(.small).frame(width: 170)
                .help("切り口の位置（ドラッグで止めて動かす）")
            Text(String(format: "%@ = %+.2f", name, st.cutPos)).font(.system(size: 12, design: .monospaced)).foregroundStyle(tint).frame(width: 76, alignment: .leading)
            Menu {
                ForEach(Self.speeds, id: \.self) { v in Button(String(format: "×%g", v)) { st.sweepSpeed = v; st.bump() } }
            } label: { Text(String(format: "×%g", st.sweepSpeed)).font(.system(size: 12)) }
            .menuStyle(.borderlessButton).fixedSize().help("再生の速さ")
        }
        .foregroundStyle(Color(red: 0.8, green: 0.88, blue: 1))
        .font(.system(size: 11))
        .padding(.horizontal, 10).padding(.vertical, 3)                     // 低く小さく（球にかからないように）
        .background(Color(red: 0.05, green: 0.08, blue: 0.15).opacity(0.72), in: Capsule())
        .overlay(Capsule().stroke(Color(red: 0.2, green: 0.26, blue: 0.36)))
    }
}

/// 「窓を回す」のアイコン：3 つの窓の並び（左上・左下・右）を、ぐるっと回る 2 本の矢印でかこむ。
/// step（0〜2）：今どの窓が大きな右の場所にいるかを、右の窓の色で見せる
struct HLRotateIcon: View {
    var step = 0
    var body: some View {
        Canvas { cx, sz in
            let w = sz.width, h = sz.height, s = min(w / 26, h / 20)
            func R(_ x: Double, _ y: Double, _ ww: Double, _ hh: Double) -> CGRect { CGRect(x: w / 2 + (x - 13) * s, y: h / 2 + (y - 10) * s, width: ww * s, height: hh * s) }
            func P(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: w / 2 + (x - 13) * s, y: h / 2 + (y - 10) * s) }
            // 3 つの窓：左上・左下（小さい）と右（大きい）。右の窓は回した回数で色を変える（ダイブ画面 紫 → 下の地図 だいだい → 自分地図 水色）
            let big: [Color] = [Color(red: 0.75, green: 0.6, blue: 1), Color(red: 1, green: 0.75, blue: 0.45), Color(red: 0.55, green: 0.85, blue: 1)]
            let line = Color.white.opacity(0.85)
            for r in [R(7, 6, 5, 3.6), R(7, 10.4, 5, 3.6)] { cx.stroke(Path(roundedRect: r, cornerRadius: 0.8 * s), with: .color(line), lineWidth: 1.1 * s) }
            let rr = R(13, 6, 6, 8)
            cx.fill(Path(roundedRect: rr, cornerRadius: 0.9 * s), with: .color(big[max(0, min(2, step))].opacity(0.55)))
            cx.stroke(Path(roundedRect: rr, cornerRadius: 0.9 * s), with: .color(line), lineWidth: 1.1 * s)
            // まわりの 2 本の矢印（上は左から右へ、下は右から左へ。時計回り）
            let arrow = Color(red: 0.55, green: 1, blue: 0.75)
            func arc(_ a0: Double, _ a1: Double) {
                var p = Path(); let n = 24
                for i in 0...n {
                    let a = (a0 + (a1 - a0) * Double(i) / Double(n)) * .pi / 180
                    let q = P(13 + 11.5 * cos(a), 10 + 8.6 * sin(a))
                    if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
                }
                cx.stroke(p, with: .color(arrow), style: StrokeStyle(lineWidth: 1.3 * s, lineCap: .round))
                // 矢じり：終わりの向き（接線）に合わせた小さな三角
                let a = a1 * .pi / 180, d = a1 > a0 ? 1.0 : -1.0
                let tip = P(13 + 11.5 * cos(a), 10 + 8.6 * sin(a))
                let tx = -11.5 * sin(a) * d, ty = 8.6 * cos(a) * d, tl = max(0.001, (tx * tx + ty * ty).squareRoot())
                let ux = tx / tl, uy = ty / tl, k = 2.6 * s
                var hd = Path()
                hd.move(to: CGPoint(x: tip.x + ux * k, y: tip.y + uy * k))
                hd.addLine(to: CGPoint(x: tip.x - uy * k * 0.75, y: tip.y + ux * k * 0.75))
                hd.addLine(to: CGPoint(x: tip.x + uy * k * 0.75, y: tip.y - ux * k * 0.75))
                hd.closeSubpath()
                cx.fill(hd, with: .color(arrow))
            }
            arc(200, 318)
            arc(20, 138)
        }
    }
}
