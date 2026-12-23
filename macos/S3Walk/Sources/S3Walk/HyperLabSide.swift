// 超球の窓の新しい並び（たたき台）：右に縦のパネル（アイコンのタブ＋たためるカード）、下に基本操作の帯。
//   次元おりがみ（ネイティブ版）の並びを手本に。つまみは 1 行に 1 つ、上から順に。
//   前の並び（下の横長のパネル＋設定の浮かぶ窓）には、設定の「画面 → パネルの並び」でもどせる（st.sideUI）
import SwiftUI

// MARK: - 縦の並びかどうか（HLRow・HLWrap・つまみの幅・スイッチの形が、これを見て変わる）
private struct HLVerticalKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var hlVertical: Bool { get { self[HLVerticalKey.self] } set { self[HLVerticalKey.self] = newValue } } }
/// 透かす時の地の濃さ（1 で透かさない）。カードはこれより少し濃く
private struct HLAlphaKey: EnvironmentKey { static let defaultValue = 1.0 }
extension EnvironmentValues { var hlAlpha: Double { get { self[HLAlphaKey.self] } set { self[HLAlphaKey.self] = newValue } } }

/// 横の並びでは決まった幅、縦の並びではパネルの幅いっぱい
struct HLWMod: ViewModifier {
    let w: CGFloat
    @Environment(\.hlVertical) private var v
    func body(content: Content) -> some View {
        if v { content.frame(maxWidth: .infinity, alignment: .leading) } else { content.frame(width: w) }
    }
}
/// 選ぶもの（区切りボタン）：横の並びでは区切りボタン、縦の並びでは入りきらないのでポップアップ
struct HLSegMod: ViewModifier {
    let w: CGFloat
    @Environment(\.hlVertical) private var v
    func body(content: Content) -> some View {
        if v { content.pickerStyle(.menu).frame(maxWidth: .infinity, alignment: .leading) } else { content.pickerStyle(.segmented).frame(width: w) }
    }
}
/// スイッチ：横の並びでは小さなスイッチ、縦の並びでは「名前 …… スイッチ」の 1 行
struct HLToggleMod: ViewModifier {
    @Environment(\.hlVertical) private var v
    func body(content: Content) -> some View {
        if v { content.toggleStyle(HLSideToggleStyle()) } else { content.toggleStyle(.switch).controlSize(.mini).font(.caption).fixedSize() }
    }
}
struct HLSideToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.label.font(.caption).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            Toggle("", isOn: configuration.$isOn).labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
    }
}
extension View {
    func hlw(_ w: CGFloat) -> some View { modifier(HLWMod(w: w)) }
    func hlSeg(_ w: CGFloat) -> some View { modifier(HLSegMod(w: w)) }
    func hlToggle() -> some View { modifier(HLToggleMod()) }
}
/// 横の並びでは横に、縦の並びでは縦に積む
struct HLLine<C: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder let content: () -> C
    @Environment(\.hlVertical) private var v
    var body: some View {
        if v { VStack(alignment: .leading, spacing: 6) { content() } } else { HStack(spacing: spacing) { content() } }
    }
}

/// タブのアイコン（walkmap：地図に歩く人を重ねる）
struct HLTabIcon: View {
    let icon: String
    var size: CGFloat = 13
    var body: some View {
        if icon == "walkmap" {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: "map").font(.system(size: size))
                Image(systemName: "figure.walk").font(.system(size: size * 0.62, weight: .bold)).offset(x: size * 0.3, y: size * 0.15)
            }
        } else { Image(systemName: icon).font(.system(size: size)) }
    }
}
/// 幅に収める：中身の本当の幅を測って、はみ出す時だけ縮めて出す（さんぽの窓のパネルを、右のパネルの幅で見切れずに）
private struct HLFitSizeKey: PreferenceKey { static var defaultValue: CGSize = .zero; static func reduce(value: inout CGSize, nextValue: () -> CGSize) { let n = nextValue(); value = CGSize(width: max(value.width, n.width), height: max(value.height, n.height)) } }
struct HLFitWidth<C: View>: View {
    let width: CGFloat
    @ViewBuilder let content: () -> C
    @State private var size = CGSize(width: 1, height: 1)
    var body: some View {
        let k = min(1, width / max(1, size.width))
        content()
            .background(GeometryReader { g in Color.clear.preference(key: HLFitSizeKey.self, value: g.size) })
            .onPreferenceChange(HLFitSizeKey.self) { v in if abs(v.width - size.width) > 0.5 || abs(v.height - size.height) > 0.5 { size = v } }
            .frame(width: width, alignment: .topLeading)
            .scaleEffect(k, anchor: .topLeading)
            .frame(width: width, height: max(1, size.height * k), alignment: .topLeading)
    }
}

// MARK: - たためるカード（たたんだ見出しは覚えておく）
final class HLFold: ObservableObject {
    static let shared = HLFold()
    @Published var closed: Set<String>
    private init() { closed = Set(UserDefaults.standard.stringArray(forKey: "hlFoldClosed") ?? []) }
    /// はじめはたたんであるカード（さんぽのタブなど）のうち、ひらいたもの
    @Published var opened: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "hlFoldOpened") ?? [])
    func toggle(_ t: String) {
        if closed.contains(t) { closed.remove(t) } else { closed.insert(t) }
        UserDefaults.standard.set(Array(closed).sorted(), forKey: "hlFoldClosed")
    }
    func toggleOpened(_ t: String) {
        if opened.contains(t) { opened.remove(t) } else { opened.insert(t) }
        UserDefaults.standard.set(Array(opened).sorted(), forKey: "hlFoldOpened")
    }
}
struct HLCard<C: View>: View {
    let title: String
    var icon: String? = nil
    var startClosed = false                                            // はじめはたたんでおく（中身が重いカード。ひらいたら覚える）
    @ViewBuilder let content: () -> C
    @ObservedObject private var fold = HLFold.shared
    @Environment(\.hlAlpha) private var alpha
    var body: some View {
        let closed = startClosed ? !fold.opened.contains(title) : fold.closed.contains(title), ca = alpha >= 1 ? 1 : min(1, alpha + 0.22)
        VStack(alignment: .leading, spacing: 9) {
            Button { withAnimation(.easeInOut(duration: 0.12)) { if startClosed { fold.toggleOpened(title) } else { fold.toggle(title) } } } label: {
                HStack(spacing: 6) {
                    Image(systemName: closed ? "chevron.right" : "chevron.down").font(.system(size: 9, weight: .bold)).frame(width: 10)
                    if let icon { Image(systemName: icon).font(.caption) }
                    Text(title).font(.caption.weight(.semibold))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Color(red: 0.62, green: 0.8, blue: 1)).contentShape(Rectangle())
            }.buttonStyle(.plain).help(closed ? "ひらく" : "たたむ")
            if !closed { content().frame(maxWidth: .infinity, alignment: .leading) }
        }
        .padding(10)
        .background(Color(red: 0.07, green: 0.1, blue: 0.17).opacity(ca), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(red: 0.3, green: 0.4, blue: 0.55).opacity(alpha >= 1 ? 0.55 : 0.45)))
    }
}

// MARK: - 下の基本操作の帯：さんぽの「歩く・停止・最初から」など（半秒ごとに様子を読む）
struct HLBasicWalk: View {
    @ObservedObject var st: HyperLabState
    @State private var tick = 0
    @ObservedObject private var store = RouteStore.shared
    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()
    var body: some View {
        let _ = tick
        HStack(spacing: 6) {
            Image(systemName: "figure.walk").foregroundStyle(Color(red: 0.55, green: 0.8, blue: 1.0))
            if let r = HyperLabState.walkRendererGet?() {
                // 再生と最初からは 1 つのボタン：止まっている時は ▶（歩く）、歩いている間は ⏮（最初から）
                let going = (r.walking || r.pathMode != .none || r.roaming) && !st.paused
                Button { if st.paused { st.setPaused(false) } else if going { r.restartRoute() } else { r.walkFromHere() }; tick &+= 1 } label: {
                    Image(systemName: going ? "backward.end.fill" : "play.fill").imageScale(.large).frame(width: 18).padding(.horizontal, 2)
                }
                    .help(going ? "最初から：道の設定に入っている道を、最初の点から走り直す。跡と周回も初めから" : "歩く：道の設定に入っている道を、今いる所から作り直して歩く。道がなければ、ただ歩く。一時停止中は、止めた所から続ける")
                Button { st.setPaused(!st.paused); tick &+= 1 } label: { Image(systemName: "pause.fill") }
                    .tint(st.paused ? Color(red: 1.0, green: 0.75, blue: 0.3) : nil)
                    .help(st.paused ? "一時停止中：もう一度押すか ▶ で、止めた所から続ける" : "一時停止：絵をそのままぴたっと止める（歩く・回る・彗星もすべて）")
                Button { st.stopAll(r); tick &+= 1 } label: { Image(systemName: "stop.fill") }
                    .help("停止：全部はじめに戻す。アナ極へ戻って跡を消し（置いた目印は残す）、さんぽの景色を隠す。▶ でアナ極から歩き出す")
                // 道を選んだら、すぐ最初から走る（アナ極へ戻して跡を消してから。道なしは、アナ極からただ歩く）
                Picker("道", selection: Binding<UUID?>(get: { r.routePickID(store) }, set: { id in
                    st.setPaused(false)
                    if id == nil { st.stopAll(r); r.walking = true } else { r.routePick(id, store); r.restartRoute() }
                    tick &+= 1
                })) {
                    Text(r.savableRoute == nil ? "道なし" : "保存していない道").tag(UUID?.none)
                    Text("飛び回る（その場で道を作る）").tag(UUID?.some(RouteStore.roamID))
                    ForEach(store.routes.filter { !$0.pts.isEmpty }) { Text($0.name).tag(UUID?.some($0.id)) }
                }.labelsHidden().frame(width: 140).help("道を選ぶと、アナ極へ戻って跡を消し、その道を最初から走る")
                Slider(value: Binding(get: { r.set.cruise }, set: { r.set.cruise = $0; if r.walking { r.autoSpeed = $0 }; tick &+= 1 }), in: 0.2...8).frame(width: 90).help("歩く速さ")
                Text(String(format: "×%.1f", r.set.cruise)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
                let moving = r.walking || r.pathMode != .none || r.roaming
                Circle().fill(moving ? Color(red: 0.45, green: 0.95, blue: 0.55) : Color.white.opacity(0.25)).frame(width: 7, height: 7)
                    .help(moving ? "歩いている" : "止まっている")
            } else {
                Text("さんぽの窓がありません").font(.caption).foregroundStyle(.secondary)
            }
        }
        .onReceive(timer) { _ in tick &+= 1 }
    }
}

/// 下の帯の「道」：さんぽの道（呼び出し・保存・決まった道・道の速さ・目印）を、記録と同じように上へ開く
struct HLWalkPopButton: View {
    @ObservedObject var st: HyperLabState
    @State private var open = false
    var body: some View {
        Button { open.toggle() } label: { Label("道", systemImage: "map") }
            .font(.caption.weight(.semibold)).buttonStyle(.borderedProminent).tint(Color(red: 0.2, green: 0.45, blue: 0.72))
            .disabled(HyperLabState.walkRendererGet?() == nil)
            .help("さんぽの道：保存した道の呼び出しと保存・決まった道（螺旋・回る輪・極めぐり）・道の速さ・目印")
            .popover(isPresented: $open, arrowEdge: .top) {
                if let r = HyperLabState.walkRendererGet?() {
                    HLWalkMenu(r: r, close: { open = false }, openPanels: { st.sideTab = 8; open = false }, panelsOn: false,
                               toggleBar: { st.mainBarOn.toggle(); st.bump() }, barOn: st.mainBarOn).padding(6)
                }
            }
    }
}

/// 下の帯のボタンから開く、右のパネルの中身（縦の並び）
struct HLPopButton<C: View>: View {
    let title: String, icon: String, help: String
    @ViewBuilder let content: () -> C
    @State private var open = false
    var body: some View {
        Button { open.toggle() } label: { Label(title, systemImage: icon) }
            .help(help)
            .popover(isPresented: $open, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 9) { content() }
                    .environment(\.hlVertical, true)
                    .padding(12).frame(width: 320, alignment: .leading)
            }
    }
}

/// 下の帯の「切る」：押すと断面カットの入・切。長押しで切るの設定（右のパネルの「切る」と同じ中身）
struct HLCutButton<C: View>: View {
    @ObservedObject var st: HyperLabState
    @ViewBuilder let content: () -> C
    @State private var open = false
    @State private var hover = false
    var body: some View {
        // ボタンではなく、軽く押す・長押しを分けて受ける形（Mac のボタンは長押しを受けにくいので）
        let on = st.cutOn, orange = Color(red: 1.0, green: 0.58, blue: 0.22)
        Image(systemName: "scissors")
            .font(.system(size: 11.5, weight: on ? .semibold : .regular))
            .foregroundStyle(on ? Color.white : Color.primary)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5).fill(on ? orange.opacity(0.55) : Color.white.opacity(hover ? 0.2 : 0.12)))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(on ? orange : Color.clear, lineWidth: 1))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture { st.cutOn.toggle(); st.armPoly(); st.bump() }
            .onLongPressGesture(minimumDuration: 0.45) { open = true }
            .hlOnRightClick { open = true }
            .help("押す：断面カットの入・切。右クリック・長押し：切るの設定（くし切り・輪切り、切る角度など。右のパネルの「切る」と同じ）")
            .popover(isPresented: $open, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 9) { content() }
                    .environment(\.hlVertical, true)
                    .padding(12).frame(width: 320, alignment: .leading)
            }
    }
}

// MARK: - 宇宙ボタン（下の帯）：押すと宇宙モードの入・切。右クリック・長押しで、見た目の設定（宇宙・球層の形・星・4D の遠近）
struct HLSpaceButton<C: View>: View {
    @ObservedObject var st: HyperLabState
    @ViewBuilder let content: () -> C
    @State private var open = false
    @State private var hover = false
    var body: some View {
        let on = st.spaceMode == 1 || (st.spaceMode == 0 && st.spaceNow), blue = Color(red: 0.45, green: 0.6, blue: 1.0)
        Image(systemName: "sparkles")
            .font(.system(size: 11.5, weight: on ? .semibold : .regular))
            .foregroundStyle(on ? Color.white : Color.primary)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5).fill(on ? blue.opacity(0.55) : Color.white.opacity(hover ? 0.2 : 0.12)))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(on ? blue : Color.clear, lineWidth: 1))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture { st.spaceMode = on ? 2 : 1; st.bump() }          // 「さんぽと同じ」の時も、押したら今と反対にはっきり決める
            .onLongPressGesture(minimumDuration: 0.45) { open = true }
            .hlOnRightClick { open = true }
            .help("押す：宇宙モードの入・切。右クリック・長押し：見た目の設定（宇宙・球層の形〈緯度・経度・円錐…〉・星・4D の遠近）")
            .popover(isPresented: $open, arrowEdge: .top) {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 9) { content() }
                        .environment(\.hlVertical, true)
                        .padding(.leading, 12).padding(.trailing, 22).padding(.vertical, 12).frame(width: 352, alignment: .leading)
                }
                .frame(maxHeight: 560)
            }
    }
}

// MARK: - カメラのボタン（下の帯）：押すとフリー ⇄ オート（または定点）。右クリック・長押しで、オートか定点かとカメラの設定
struct HLCamButton<C: View>: View {
    @ObservedObject var st: HyperLabState
    @ViewBuilder let content: () -> C
    @State private var open = false
    @State private var hover = false
    var body: some View {
        // 切るボタン・宇宙ボタンと同じ形（Mac のボタンは長押しを受けにくいので、軽く押す・長押しを分けて受ける）
        let on = !st.freeCam, blue = Color(red: 0.45, green: 0.7, blue: 1.0)   // 色つき＝オート・定点（カメラが自分で決まった所へ動く）、色なし＝フリー
        Image(systemName: on ? "video.fill" : "video")
            .font(.system(size: 11.5, weight: on ? .semibold : .regular))
            .foregroundStyle(on ? Color.white : Color.primary)
            .overlay(alignment: .bottomTrailing) {                       // 定点の時は小さなピン（オートの時は何もなし）
                if on && !st.autoCam { Image(systemName: "pin.fill").font(.system(size: 6.5, weight: .bold)).foregroundStyle(Color(red: 1, green: 0.75, blue: 0.3)).offset(x: 4, y: 3) }
            }
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5).fill(on ? blue.opacity(0.55) : Color.white.opacity(hover ? 0.2 : 0.12)))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(on ? blue : Color.clear, lineWidth: 1))
            .opacity(st.diveThird ? 1 : 0.5)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture { st.setCamMode(on ? 0 : (st.autoCam ? 1 : 2)) }
            .onLongPressGesture(minimumDuration: 0.45) { open = true }
            .hlOnRightClick { open = true }
            .help("三人称のダイブのカメラ。押す：オート（よく見える角度へ自動で。青く光る）または定点（後ろ・見下ろす・斜め の角度に止める。青に小さなピン）⇄ フリー（ドラッグで回すとそこに止まる・スクロール・ピンチで寄る・引く。色なし）。右クリック・長押し：オートか定点かを選ぶ・ショーカメラ・角度。一人称の間は薄く表示（三人称で効く。一人称｜三人称もこのメニューで切りかえる）")
            .popover(isPresented: $open, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 9) { content() }
                    .environment(\.hlVertical, true)
                    .padding(12).frame(width: 320, alignment: .leading)
            }
    }
}

/// 右クリックを受ける（Mac）。左クリック・長押しはそのまま下のものへ通す。iPad では何もしない（長押しで開く）
extension View {
    func hlOnRightClick(_ f: @escaping () -> Void) -> some View {
        #if os(macOS)
        overlay(HLRightClick(action: f))
        #else
        self
        #endif
    }
}
#if os(macOS)
struct HLRightClick: NSViewRepresentable {
    let action: () -> Void
    final class Catcher: NSView {
        var action: (() -> Void)?
        override func hitTest(_ p: NSPoint) -> NSView? { NSApp.currentEvent?.type == .rightMouseDown ? super.hitTest(p) : nil }   // 右クリックの時だけ受ける
        override func rightMouseDown(with e: NSEvent) { action?() }
    }
    func makeNSView(context: Context) -> Catcher { let v = Catcher(); v.action = action; return v }
    func updateNSView(_ v: Catcher, context: Context) { v.action = action }
}
#endif

// MARK: - タブの取り外し（Adobe のソフトのように、右のパネルのタブを景色の上に浮かべる。場所は覚えておく）
final class HLFloats: ObservableObject {
    static let shared = HLFloats()
    @Published var tabs: [Int: CGPoint] = [:]                         // 浮かべたタブと、その左上の位置（景色の画面の中の座標）
    private init() {
        for (k, v) in (UserDefaults.standard.dictionary(forKey: "hlFloatTabs") as? [String: String]) ?? [:] {
            let p = v.split(separator: ",").compactMap { Double($0) }
            if let i = Int(k), p.count == 2 { tabs[i] = CGPoint(x: p[0], y: p[1]) }
        }
    }
    private func save() { UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: tabs.map { (String($0.key), "\($0.value.x),\($0.value.y)") }), forKey: "hlFloatTabs") }
    func float(_ i: Int) { tabs[i] = CGPoint(x: 40 + CGFloat(tabs.count % 5) * 28, y: 60 + CGFloat(tabs.count % 5) * 28); save() }
    func dock(_ i: Int) { tabs[i] = nil; save() }
    func move(_ i: Int, _ p: CGPoint) { tabs[i] = p; save() }
}
/// 浮かべたタブを並べる層（景色の画面の上）
struct HLFloatLayer: View {
    let view: HyperLabView
    @ObservedObject var st: HyperLabState
    @ObservedObject private var floats = HLFloats.shared
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                ForEach(floats.tabs.keys.sorted(), id: \.self) { i in
                    HLFloatPanel(view: view, st: st, tab: i, area: g.size)
                }
            }.frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        }
    }
}
struct HLFloatPanel: View {
    let view: HyperLabView
    @ObservedObject var st: HyperLabState
    let tab: Int
    let area: CGSize
    @State private var drag: CGSize = .zero
    var body: some View {
        let s = CGFloat(st.uiScale), W = HyperLabView.sideW
        let p0 = HLFloats.shared.tabs[tab] ?? CGPoint(x: 40, y: 60)
        // 窓の外へ出て見失わないように、見出しが必ず見える所に
        let x = min(max(p0.x + drag.width, -W * s + 80), area.width - 80), y = min(max(p0.y + drag.height, 0), area.height - 40)
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal").font(.caption2).foregroundStyle(.secondary)
                HLTabIcon(icon: HyperLabView.sideTabs[tab].icon, size: 11)
                Text(HyperLabView.sideTabs[tab].name).font(.caption.weight(.semibold))
                Spacer(minLength: 4)
                Button { HLFloats.shared.dock(tab) } label: { Image(systemName: "arrow.down.right.and.arrow.up.left") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("右のパネルへもどす")
            }
            .foregroundStyle(Color(red: 0.62, green: 0.82, blue: 1))
            .padding(.horizontal, 10).padding(.vertical, 7)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { v in drag = v.translation }
                .onEnded { v in HLFloats.shared.move(tab, CGPoint(x: x, y: y)); drag = .zero })
            Rectangle().fill(Color(red: 0.16, green: 0.21, blue: 0.3)).frame(height: 1)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 10) { view.sideContentFor(tab) }
                    .padding(.leading, 10).padding(.trailing, HyperLabView.sideBarGap).padding(.vertical, 10).frame(width: W, alignment: .topLeading)
            }
            .frame(height: min(560, max(160, area.height / s - 80)))
        }
        .frame(width: W)
        .environment(\.hlVertical, true).environment(\.hlPanelW, W - 10 - HyperLabView.sideBarGap).environment(\.hlAlpha, st.sideSee ? st.sideAlpha : 1)
        .controlSize(.small).font(.caption)
        .background(Color(red: 0.02, green: 0.04, blue: 0.09).opacity(st.sideSee ? max(0.35, st.sideAlpha) : 0.96), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 0.3, green: 0.4, blue: 0.55).opacity(0.6)))
        .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
        .hlUI()
        .scaleEffect(s, anchor: .topLeading)
        .offset(x: x, y: y)
    }
}

// MARK: - 前は「パネル」についていた、窓の決まりごと（キー・窓を閉じた時など）。どちらの並びでも働くように窓ごとに
struct HLHooks: ViewModifier {
    @ObservedObject var st: HyperLabState
    func body(content: Content) -> some View {
        content
        .onAppear {
            HyperLabState.walkShut = st.shutWalk; HyperLabState.shutAuto = st.shutAuto; HyperLabState.opModeNow = st.opMode
            // 超球の窓のショートカットキー：4 球層の色を 4 方向レインボー ⇄ レインボー、D ダイブ（自動で寄る）⇄ 戻る、スペース パネルを隠す ⇄ 出す、O 操作モード、K ナイフモード、0 左右の見る向きを正面へ、9 右の超球を左の球の角度へ、B ドリル
            let hs = st
            HyperLabState.worldRFromWalk = { [weak hs] v in if let st = hs, abs(st.worldR - v) > 1e-9 { st.worldR = v } }
            HyperLabState.padAction = { [weak hs] a in
                guard let st = hs else { return }
                switch a {
                case "diveOn": guard HyperLabState.walkSource != nil else { return }; st.diveManual = false; st.diveOn = true
                case "diveOff": st.diveManual = false; st.diveOn = false
                case "drill": st.startDrill()
                default: return
                }
                st.bump()
            }
            HyperLabState.toggleWalkMode = { [weak hs] in if let st = hs { st.setWalkMode(!st.walkMode) } }
            HyperLabState.viewAction = { [weak hs] a in
                guard let st = hs else { return }
                switch a {
                case "panel": withAnimation(.easeInOut(duration: 0.18)) { st.panelHidden.toggle() }
                case "zoomIn": st.zoomUI(1)
                case "zoomOut": st.zoomUI(-1)
                case "zoom0": st.zoomUI(0)
                default: break
                }
            }
            #if os(macOS)
            if st.hideWalkWin { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { HyperLabWindow.hideWalk() } }   // さんぽの窓（前の形）は隠しておく
            #endif
            HyperLabState.hyperKey = { [weak hs] c in
                guard let st = hs else { return false }
                switch c {
                case "4": st.shellMode = st.shellModeNow == 1 ? 0 : 1; return true
                case "d", "D": guard HyperLabState.walkSource != nil else { return false }; st.diveManual = false; st.diveOn.toggle(); st.bump(); return true
                case " ": st.panelHidden.toggle(); return true
                case "o", "O": st.opMode.toggle(); return true
                case "b", "B": st.startDrill(); return true
                case "0": st.resetViews(); st.bump(); return true          // 左右の見る向き（カメラ）だけを正面へ（4D の角度は変えない）
                case "9": st.alignRightToLeft(); st.bump(); return true    // 右の超球の見る角度を、左の球の角度へそろえる
                case "k", "K": st.knifeOn.toggle(); if !st.knifeOn { st.knifeLon = nil; st.knifeDown = false }; st.bump(); return true
                case "\t": guard HyperLabState.walkModeView != nil else { return false }; st.setWalkMode(!st.walkMode); return true   // Tab：超球 ⇄ さんぽ
                default: return false
                }
            }
        }
        .onChange(of: st.shutAuto) { _, v in
            HyperLabState.shutAuto = v
            if !v { HyperLabState.walkShut = st.shutWalk; HyperLabState.hyperIdle = false }
        }
        .onChange(of: st.shutWalk) { _, v in
            guard !st.shutAuto else { return }
            HyperLabState.walkShut = v
            // 窓を勝手に前へ出すことはしない（どちらの窓でも好きに使えるように）
        }
        .onAppear { HyperLabState.wipeLow = st.wipeLow; HyperLabState.poleENNow = st.poleEN; Journey.lapClearsTrail = st.lapClear }
        .onChange(of: st.lapClear) { _, v in Journey.lapClearsTrail = v }
        .onChange(of: st.poleEN) { _, v in HyperLabState.poleENNow = v }
        .onChange(of: st.wipeLow) { _, v in HyperLabState.wipeLow = v }
        // 窓を閉じた（iPad は全画面を閉じた）：さんぽはまた描く・音も止める
        .onChange(of: st.opMode) { _, v in HyperLabState.opModeNow = v }
        .onDisappear { HyperLabState.walkModeNow = false; HyperLabState.toggleWalkMode = nil; HyperLabState.viewAction = nil; HyperLabState.opModeNow = false; HyperLabState.walkShut = false; HyperLabState.shutAuto = false; HyperLabState.hyperIdle = false; HyperSound.shared.stop() }
    }
}

// MARK: - 部品（前の並びの上の段と、新しい並びで使い回す）
extension HyperLabView {
    @ViewBuilder var hlTabPicker: some View {
                Picker("", selection: $st.panelTab) { Text("見る").tag(0); Text("歩く").tag(1); Text("3D球").tag(2); Text("切る").tag(3); Text("球層").tag(4) }
                    .pickerStyle(.segmented).frame(width: 320).labelsHidden()
    }
    @ViewBuilder var hlSetButton: some View {
                Button { withAnimation(.easeInOut(duration: 0.15)) { st.setOn.toggle() } } label: { Label("設定", systemImage: "gearshape") }
                    .tint(st.setOn ? Color(red: 0.45, green: 0.7, blue: 1) : nil)
                    .help("あまり触らない設定（感じ・跡と道の見た目・光と線・宇宙・画面・B⁴Lab・音・操作と重さ）を、浮かぶ窓で出す・隠す")
    }
    @ViewBuilder var hlDemoButtons: some View {
                    Button(st.demoOn ? "■ デモを止める" : "▶ 超球デモ") { st.toggleDemo() }.disabled(st.diveOn)
                        .help("W 消失の真正面で、超球の中に閉じ込められた赤玉を見せ、4D の回転で表へ出す約 1 分のデモ。終わると元の向きへ戻る")
                    Button(st.shotOn ? "■ 視点切りかえを止める" : "▶ 視点切りかえ") { st.shotOn.toggle() }.disabled(st.diveOn || st.demoOn)
                        .help("左下の地図のように、Y・X・Z・W の消失の見え方へ、ぱっ、ぱっと切りかえるデモ。「回転」の 2 重回転や W-Z 回転と一緒に使える。W-Z を回している間は Z 消失を飛ばす")
    }
    @ViewBuilder var hlShotExtras: some View {
                    if st.shotOn {
                        Picker("", selection: $st.shotCurve) { Text("ぱっ").tag(false); Text("カーブ").tag(true) }
                            .pickerStyle(.segmented).hlw(110).labelsHidden()
                            .help("つなぎ方。ぱっ：間隔ごとに切りかえる。カーブ：見え方を順に通るなめらかな曲線の上を、止まらずに流れる")
                        if st.shotCurve {
                            slider("間隔", $st.shotCurveEvery, 0.4, 10, fmt: "%.1f 秒").hlw(170).help("1 つの見え方から次の見え方まで")
                        } else {
                            slider("間隔", $st.shotEvery, 0.4, 5, fmt: "%.1f 秒").hlw(170)
                            slider("つなぎ", $st.shotEase, 0, 0.6, fmt: "%.2f 秒").hlw(170).help("0 にすると、1 コマで切りかわる")
                        }
                        Toggle("3D の向きも", isOn: $st.shotCam).hlToggle()
                            .help("切りかえの時に、3D のカメラの向きも変える。切ると 4D の見え方だけが変わる")
                        Text(st.shotName).font(.caption).frame(minWidth: 84, alignment: .leading)
                    }
    }
    @ViewBuilder var hlDiveButton: some View {
                    Button(st.diveOn ? "⤴ 戻る" : "⤵ ダイブ") { st.diveManual = false; st.diveOn.toggle(); st.bump() }
                        .disabled(HyperLabState.walkSource == nil)
                        .help("超ズームで、今いる所へ飛び込んで、さんぽの景色に入る（ゆっくり約 5 秒）。もう一度押すと外へ出る。キーの D でも（ほかのキー：スペースでパネルを隠す・出す、4 で球層の色を 4 方向 ⇄ レインボー）")
    }
    /// 回転のメニューの中身（アイコンの長押し・右クリックで出る）
    @ViewBuilder var hlRotateItems: some View {
                    Toggle("連続回転（W-X・W-Y・W-Z を、面ごとの速さで回し続ける）", isOn: Binding(get: { st.contW }, set: { st.contW = $0; st.bump() }))
                    Toggle("4D 回転（w のからむ回転で、超球の姿を変え続ける）", isOn: $st.auto)
                    Toggle("3D 回転（今の 4D の姿のまま、3D でぐるぐる回す）", isOn: $st.spin3D)
                    ForEach(0..<3, id: \.self) { k in
                        Toggle("2 重回転：\(HyperLabState.rot2A[k]) と \(HyperLabState.rot2B[k])（2 つの面を同時に回す）", isOn: Binding(get: { st.rot2PairGet(k) }, set: { st.rot2PairSet(k, $0); st.bump() }))
                    }
                    Toggle("\(st.rot2NameB) 回転だけ（\(st.rot2NameB) を回し続けて、ほかは自分で動かす）", isOn: $st.rot2ZWOnly)
                    Toggle("止まっている間ゆらゆら（3D のカメラを少しゆらす）", isOn: $st.idleSway)
                    Divider()
                    Picker("自分を追う", selection: Binding(get: { st.followKind }, set: { st.followKind = $0 })) {
                        Text("追わない").tag(0); Text("自分を追う（xyz のみ）").tag(1); Text("自分を追う（xyzw）").tag(2)
                    }.pickerStyle(.inline)
                    Divider()
                    Button("全部止める") { st.auto = false; st.spin3D = false; st.rot2On = false; st.followKind = 0; st.contOn = HyperLabState.contNone; st.bump() }
    }
    /// 回転ボタン：アイコン 1 つ。押すと入・切（切る時の組み合わせを おぼえて、次は同じ物で回す）。長押し・右クリックで メニュー
    @ViewBuilder var hlRotateMenu: some View {
                let menu = Menu { hlRotateItems } label: {
                    Image(systemName: st.rotAny ? "rotate.3d.fill" : "rotate.3d").font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(st.rotAny ? Color(red: 0.45, green: 0.85, blue: 1.0) : Color.primary)
                } primaryAction: { st.rotToggle(); st.bump() }.menuIndicator(.hidden).fixedSize()
                    .help("回転：押すと 入・切（切る時に 今の組み合わせを おぼえて、次に押すと同じ物で回す。はじめては 4D 回転）。長押し（押したまま）か 右クリックで、回転のメニュー。自動の回転は 5 つ：連続回転（W-X・W-Y・W-Z の面を、面ごとの速さで回し続ける。左下の向きの札を押した帯からも、面ごとに入れられる）・4D 回転（w のからむ回転。左の 3D の球の傾きと同じ角度）・3D 回転（4D の角度はそのままで、右の 3D のカメラを回す）・2 重回転（X-Y と W-Z の面を同時に回す。下の欄で速さを変えられる）・自分を追う（xyz のみ：超球の姿はそのままで、カメラが自分の見える側へ回り込む。xyzw：w もからめて超球を回す）。動画に撮る時は「全部止める」")
                #if os(macOS)
                menu.contextMenu { hlRotateItems }
                #else
                menu
                #endif
    }
    /// 連続回転：面ごとのスイッチと速さ（どれかが回っている間だけ出す。X-Y は左下の向きの札から）
    @ViewBuilder var hlContExtras: some View {
                if st.contW {
                    ForEach(0..<3, id: \.self) { k in
                        HStack(spacing: 6) {
                            Toggle(HLAnglesLabel.items[k].plane, isOn: Binding(get: { st.contOn[k] }, set: { st.contSet(k, $0); st.bump() })).hlToggle()
                                .help("この面を回し続ける・止める（止めた面は、手で動かせる）")
                            slider("速さ", Binding(get: { st.contSpeed(k) }, set: { st.setContSpeed(k, $0); st.bump() }), -60, 60, fmt: "%+.0f°/秒", axis: k).hlw(150)
                                .disabled(!st.contOn[k])
                                .help("この面の回る速さ（度／秒）。マイナスは逆回り、0 で止まる。3 つを ちがう数にすると、なかなか同じ姿に戻らない")
                        }
                    }
                }
    }
    /// 2 重回転の面の組み合わせの選び窓（上の帯用。見た目の「回転」では スイッチ 3 つを並べる）
    @ViewBuilder var hlRot2PairPick: some View {
                if st.rot2On {
                    Picker("", selection: Binding(get: { st.rot2PairNow }, set: { st.rot2Pair = $0; st.bump() })) {
                        Text("X-Y と W-Z").tag(0); Text("X-Z と W-Y").tag(1); Text("Y-Z と W-X").tag(2)
                    }.pickerStyle(.segmented).hlw(270).labelsHidden()
                        .help("2 重回転の面の組み合わせ。4 本の軸を 2 つの面に分ける分け方は、この 3 通りで全部。2 つめ・3 つめは 超球そのものが回る（左下の札の角度は変わらない。初期位置で元へ）")
                }
    }
    @ViewBuilder var hlRot2Extras: some View {
                if st.rot2On {
                    slider("\(st.rot2NameA) の速さ", $st.rot2XY, -90, 90, fmt: "%+.0f°/秒").hlw(190)
                    slider("\(st.rot2NameB) の速さ", Binding(get: { 0 - st.rot2ZW }, set: { st.rot2ZW = -$0 }), -90, 90, fmt: "%+.0f°/秒", axis: 2 - st.rot2PairNow).hlw(190)
                    HStack(spacing: 2) {
                        Button("1 : 1") { st.rot2Ratio(-1) }.help("同じ速さ：クリフォード回転。全部の点が同じ速さで大円を回る")
                        Button("1 : −1") { st.rot2Ratio(1) }.help("同じ速さで逆向き：クリフォード回転のもう一方のねじれ")
                        Button("1 : 2") { st.rot2Ratio(-2) }.help("\(st.rot2NameB) が 2 倍：\(st.rot2NameA) が 1 周する間に \(st.rot2NameB) が 2 周して、元の姿に戻る")
                        Button("1 : φ") { st.rot2Ratio(-(1 + 5.0.squareRoot()) / 2) }.help("黄金比：いつまでたっても元の姿に戻らない")
                        Button("1 : 0") { st.rot2Ratio(0) }.help("\(st.rot2NameB) を止める：ふつうの回転。\(st.rot2NameB) の円は動かない")
                        Button("0 : 1") { st.rot2ZWOnly = true }.help("\(st.rot2NameA) を止める：\(st.rot2NameB) だけを回し続ける。ほかは左の球のドラッグ（前後・左右）と面内のスライダーで動かす")
                        Button { st.rot2SwapSpeeds() } label: { Image(systemName: "arrow.left.arrow.right") }
                            .help("2 つの面の速さを入れかえる（1 : 2 → 2 : 1）。もう一度 押すと元へ")
                    }
                    Picker("", selection: $st.rot2Swing) { Text("回す").tag(false); Text("ゆらす").tag(true) }
                        .pickerStyle(.segmented).hlw(110).labelsHidden()
                        .help("ゆらす：単振動。面内と W-Z の角度を sin で行ったり来たりさせる（真ん中は始めた時の角度。1 往復は 360 ÷ 速さ 秒、30°/秒なら 12 秒）")
                    if st.rot2Swing { slider("ゆれ幅", $st.rot2Amp, 10, 180, fmt: "%.0f°").hlw(170) }
                    Toggle("3D 回転", isOn: $st.spin3D).hlToggle()
                        .help("今の 4D の姿のまま、3D のカメラをろくろのように回す。2 重回転と一緒に使える")
                    Toggle("2 つの円", isOn: $st.rot2Rings).hlToggle()
                        .help("回る 2 つの面の円。だいだいが \(st.rot2NameA)、桃色が \(st.rot2NameB)（はじめの組なら、X-Y は 東・北・西・南、W-Z は アナ・天・カタ・地）。円の形は動かず、点線が円に沿って流れる")
                    if st.rot2ZWOnly {
                        slider("面内", Binding(get: { st.yaw * 180 / .pi }, set: { st.yaw = $0 * .pi / 180; st.bump() }), -180, 180).hlw(170)
                    }
                    Text(st.rot2Kind).font(.caption)
                }
    }
    @ViewBuilder var hlZoomButtons: some View {
                HStack(spacing: 2) {
                    Button("A−") { st.zoomUI(-1) }.help("パネルを小さく（⌘−）")
                    Text(String(format: "%.0f%%", st.uiScale * 100)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 36)
                        .onTapGesture(count: 2) { st.zoomUI(0) }.help("パネルの大きさ（ダブルクリック・⌘0 で 100%）")
                    Button("A＋") { st.zoomUI(1) }.help("パネルを大きく（⌘＋）")
                }
    }
    @ViewBuilder var hlHideButton: some View {
                Button { withAnimation(.easeInOut(duration: 0.18)) { st.panelHidden = true } } label: { Label("パネルを隠す", systemImage: "rectangle.bottomthird.inset.filled") }
                    .help("パネルを隠して、画面いっぱいに超球と景色だけ（右下の「パネル」か ⌘⌥P で戻す）")
    }
    /// 連続回転の面ごとの行（縦の並び用）：6 つの面を 1 行ずつ、スイッチと速さ。上 3 つは w のからむ 4D の回転、下 3 つは xyz の回転（Y-Z・X-Z は 3D のカメラ）
    @ViewBuilder var hlContCard: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(0..<6, id: \.self) { k in
                let on: Bool = st.contOn[k], ax: Int? = k < 3 ? k : nil
                HStack(spacing: 6) {
                    Toggle("", isOn: Binding(get: { st.contOn[k] }, set: { st.contSet(k, $0); st.bump() })).toggleStyle(.switch).controlSize(.mini).labelsHidden()
                    slider(HLAnglesLabel.items[k].plane, Binding(get: { st.contSpeed(k) }, set: { st.setContSpeed(k, $0); st.bump() }), -60, 60, fmt: "%+.0f°/秒", axis: ax)
                        .frame(maxWidth: .infinity).opacity(on ? 1 : 0.55)
                }
                .padding(.top, k == 3 ? 5 : 0)
                .help(k < 3 ? "この面を回し続ける・止める、と速さ（度／秒。マイナスは逆回り）。w のからむ 4D の回転：超球の姿が変わり、左の 3D の球も回る"
                      : k == 3 ? "X-Y（面内）を回し続ける・止める、と速さ（度／秒。マイナスは逆回り）"
                      : k == 4 ? "Y-Z：3D のカメラを たてに回し続ける（でんぐり返し。頭の上をこえる間は さかさま）。右の超球だけが回る"
                      : "X-Z：3D のカメラを 横に回し続ける（ろくろ）。右の超球だけが回る。4D の回転と いっしょに使える")
            }
        }
    }
    /// 回転（縦の並び用）：メニューにしまわずに、スイッチを並べる
    @ViewBuilder var hlRotateInline: some View {
        Toggle("連続回転（W-X・W-Y・W-Z）", isOn: Binding(get: { st.contW }, set: { st.contW = $0; st.bump() })).hlToggle()
            .help("W-X・W-Y・W-Z の 3 つの面を、面ごとの速さで延々と回し続ける。入れると、下に面ごとのスイッチと速さが出る。左下の向きの札を押した帯からも、面ごとに入れられる。4D 回転・2 重回転・自分を追う（xyzw）とは同時に使えない")
        hlContCard
        Toggle("4D 回転（超球の姿を変え続ける）", isOn: $st.auto).hlToggle()
            .help("w のからむ回転。左の 3D の球の傾きと同じ角度で回し続ける")
        Toggle("3D 回転（3D でぐるぐる）", isOn: $st.spin3D).hlToggle()
            .help("今の 4D の姿のまま、3D のカメラをろくろのように回す")
        // 2 重回転：1 行に（スイッチ＋面の組み合わせ 3 通りの選び窓。4 本の軸を 2 つの面に分ける分け方の全部）。選び窓は 切ってある間も選べる
        HStack(spacing: 6) {
            Toggle("", isOn: Binding(get: { st.rot2Both }, set: { st.rot2Both = $0; st.bump() })).toggleStyle(.switch).controlSize(.mini).labelsHidden()
            Text("2 重回転").font(.caption)
            Picker("", selection: Binding(get: { st.rot2Pair }, set: { st.rot2Pair = $0; st.bump() })) {
                ForEach(0..<3, id: \.self) { k in Text("\(HyperLabState.rot2A[k]) と \(HyperLabState.rot2B[k])").tag(k) }
            }.pickerStyle(.menu).labelsHidden().font(.caption).fixedSize()
            Button { st.rot2SwapSpeeds() } label: { Image(systemName: "arrow.left.arrow.right").font(.caption) }
                .buttonStyle(.borderless)
                .help("2 つの面の速さを入れかえる（1 : 2 → 2 : 1）。もう一度 押すと元へ")
        }
        .help("2 つの面を同時に回す。右の選び窓で 面の組み合わせ（X-Y と W-Z・X-Z と W-Y・Y-Z と W-X）を選ぶ。4 本の軸を 2 つの面に分ける分け方は この 3 通りで全部。X-Y と W-Z は 面内と W-Z の角度が進む。ほかの 2 つは 超球そのものが回る（左下の札の角度は変わらない。初期位置で元へ）")
        Toggle("\(st.rot2NameB) 回転だけ", isOn: $st.rot2ZWOnly).hlToggle()
            .help("\(st.rot2NameB) を回し続けて、ほかは自分で動かす（面の組み合わせは、上の 2 重回転の選び窓で選んだもの）")
        Toggle("止まっている間ゆらゆら", isOn: $st.idleSway).hlToggle()
            .help("歩いていない間（2.5 秒たったら）、3D のカメラを右も左もゆっくり少しゆらす。4D の角度は変えない。歩き出すと、なめらかに元の向きへ戻る")
        Picker("自分を追う", selection: Binding(get: { st.followKind }, set: { st.followKind = $0 })) {
            Text("追わない").tag(0); Text("自分を追う（xyz のみ）").tag(1); Text("自分を追う（xyzw）").tag(2)
        }.pickerStyle(.menu).font(.caption)
        Button("全部止める") { st.auto = false; st.spin3D = false; st.rot2On = false; st.followKind = 0; st.contOn = HyperLabState.contNone; st.bump() }
    }

    static let sideTabs: [(name: String, icon: String)] = [
        ("見る", "eye"), ("軌跡・目印", "mappin.and.ellipse"), ("3D球", "circle.lefthalf.filled"), ("切る", "scissors"), ("球層", "circle.circle"),
        ("感じ・音", "waveform"), ("画面", "rectangle.split.3x1"), ("B⁴Lab", "flask"), ("さんぽ", "walkmap")
    ]
    /// タブの並ぶ順（番号は sideTabs の番号のまま。覚えた番号・取り外しの番号が変わらないように）。さんぽは 2 番目
    static let sideOrder = [0, 8, 1, 2, 3, 4, 5, 6, 7]
    /// 右の縦のパネル：上にアイコンのタブ、下にたためるカードを縦に
    /// 地の濃さ（透かさない時は 1）
    var sideA: Double { st.sideSee ? st.sideAlpha : 1 }
    var sidePanel: some View {
        let s = CGFloat(st.uiScale), W = Self.sideW
        return GeometryReader { g in
            VStack(spacing: 0) {
                sideTabBar.padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 6)
                Rectangle().fill(Color(red: 0.16, green: 0.21, blue: 0.3)).frame(height: 1)
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 10) {
                        if HLFloats.shared.tabs[st.sideTab] != nil {
                            Text("このタブは取り外して、景色の上に浮かべています").font(.caption).foregroundStyle(.secondary)
                            Button("右のパネルへもどす") { HLFloats.shared.dock(st.sideTab) }
                        } else {
                            Button { HLFloats.shared.float(st.sideTab) } label: { Label("このタブを取り外す", systemImage: "rectangle.portrait.and.arrow.forward") }
                                .buttonStyle(.plain).font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .trailing)
                                .help("このタブを景色の上に浮かぶパネルにする（見出しをドラッグで動かす。「もどす」で右のパネルへ）")
                            sideContent
                        }
                    }
                        .padding(.leading, 10).padding(.trailing, Self.sideBarGap).padding(.vertical, 10).frame(width: W, alignment: .topLeading)
                }
            }
            .frame(width: W, height: g.size.height / s, alignment: .top)
            .scaleEffect(s, anchor: .topLeading)
        }
        .frame(width: W * s)
        .environment(\.hlVertical, true).environment(\.hlPanelW, W - 10 - Self.sideBarGap).environment(\.hlAlpha, sideA)
        .controlSize(.small).font(.caption)
        .background(Color(red: 0.02, green: 0.04, blue: 0.09).opacity(sideA))
        .overlay(alignment: .leading) { Rectangle().fill(Color(red: 0.16, green: 0.21, blue: 0.3)).frame(width: 1) }
    }
    var sideTabBar: some View {
        HStack(spacing: 2) {
            ForEach(Self.sideOrder, id: \.self) { i in
                let on = st.sideTab == i
                Button { st.sideTab = i } label: {
                    VStack(spacing: 3) {
                        HLTabIcon(icon: Self.sideTabs[i].icon, size: 13)
                        Text(Self.sideTabs[i].name).font(.system(size: 8.5)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(width: 34, height: 38)
                    .foregroundStyle(on ? Color(red: 0.62, green: 0.82, blue: 1) : .secondary)
                    .background(on ? Color(red: 0.2, green: 0.32, blue: 0.52) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).help(Self.sideTabs[i].name)
                .contextMenu {
                    if HLFloats.shared.tabs[i] != nil { Button("右のパネルへもどす") { HLFloats.shared.dock(i) } }
                    else { Button("取り外して浮かべる") { HLFloats.shared.float(i) } }
                }
            }
        }
    }
    var sideContent: some View { sideContentFor(st.sideTab) }
    @ViewBuilder func sideContentFor(_ tab: Int) -> some View {
        switch tab {
        case 1:
            panelTab1
            setTrail
        case 2:
            HLCard(title: "3D球の見せ方") { panelTab2 }
        case 3:
            HLCard(title: "切る") { panelTab3 }
        case 4:
            panelTab4
            setShell
            setSpace
        case 5:
            setFeel
            setSound
        case 6:
            setScreen
            setOps
        case 7:
            HLCard(title: "B⁴Lab") { setLab }
        case 8:
            let titles = HyperLabState.walkPanelTitles
            if let p = HyperLabState.walkPanel, !titles.isEmpty {
                Text("さんぽの窓のパネル（いずれ 1 つの窓にまとめる時の下見）").font(.caption2).foregroundStyle(.secondary)
                ForEach(titles.indices, id: \.self) { i in
                    // はじめはたたんでおく（13 枚を全部いっぺんに作ると重い）。ひらいたカードだけ中身を作る。詰めた並びで幅に収まるので、測って縮めるのはやめた
                    HLCard(title: "さんぽ・" + titles[i], startClosed: true) { p(i).environment(\.hlVertical, false).environment(\.walkCompact, true).controlSize(.small) }
                }
            } else {
                Text("さんぽの窓がありません").foregroundStyle(.secondary)
            }
        default:
            HLCard(title: "デモ") {
                VStack(alignment: .leading, spacing: 9) { hlDemoButtons; hlShotExtras; hlFireRow; hlFlowRow; hlWideRow }
            }
            HLCard(title: "回転") {
                VStack(alignment: .leading, spacing: 6) { hlRotateInline; hlRot2Extras }
            }
            panelTab0
        }
    }
    /// カメラの設定（下の帯のカメラを右クリック・長押し）
    @ViewBuilder var hlCamSettings: some View {
        Text("カメラ").font(.headline)
        Picker("", selection: Binding(get: { st.diveThird }, set: { st.diveThird = $0; st.bump() })) { Text("一人称").tag(false); Text("三人称").tag(true) }
            .pickerStyle(.segmented).frame(width: 140).labelsHidden()
            .help("ダイブの行き先。一人称：自分の目へ。三人称：走る自分（彗星）を斜め後ろから追う（下のフリー・オート・定点は三人称の時に効く）")
        Divider()
        Text("ボタンを押すと、フリー ⇄ ここで選んだ方").font(.caption).foregroundStyle(.secondary)
        Picker("", selection: Binding(get: { st.autoCam }, set: { st.setCamMode($0 ? 1 : 2) })) { Text("オート").tag(true); Text("定点").tag(false) }
            .pickerStyle(.segmented).frame(width: 160).labelsHidden()
            .help("オート：よく見える角度へ自動で（曲がる時は外側へ回り込む）。定点：下の 後ろ・見下ろす・斜め の角度に止める。選ぶとフリーは切れて、そのカメラになる")
        Toggle("赤道の霧（裏側を隠す）", isOn: Binding(get: { HyperLabState.walkRendererGet?()?.set.horizon ?? false }, set: { HyperLabState.walkRendererGet?()?.set.horizon = $0; st.bump() }))
            .hlToggle().disabled(HyperLabState.walkRendererGet?() == nil)
            .help("自分から 90°（自分の赤道）より先を霧で隠す。光の回り込みを止めて、手前の半分だけを映す。殻・極・跡は 90° の内側に入ると霧から現れる（本当の S³ では裏まで見える）。右のパネルの「赤道の霧」と同じ")
        Divider()
        Toggle("ショーカメラ", isOn: $st.camShow).hlToggle().disabled(!st.autoCam)
            .help("オートの仲間：カーブでは真後ろの低い所から、まっすぐな所はいろいろな角度へ切りかえて見せる（オートの時だけ）")
        Picker("", selection: $st.showMode) { Text("A 構図").tag(0); Text("B 先回り").tag(1); Text("C 広角").tag(2); Text("D 外から").tag(3) }
            .pickerStyle(.segmented).frame(width: 280).labelsHidden().disabled(!st.autoCam || !st.camShow)
            .help("A：いろいろな構図を順に回す。B：先回り（ジェットコースターのように、先の落ち込み・昇り・急カーブを読む）。C：広角ダイナミック（大きく引いた全体を見せながら回り込む。アナ・カタの交差ではぐっと引いてぐるぐる回る）。D：外から（S³ の外から見るズーム。撮影カメラのまま、自分地図と同じ向き・進む向きが上で引いていく。彗星と矢印は 3D の大きさのまま。ドラッグで回せて、離すと戻る）")
        HStack(spacing: 6) {
            Text("D の引き").font(.caption)
            Text("寄る").font(.caption2)
            Slider(value: $st.showDT, in: 0...1).frame(width: 140)
            Text("全体").font(.caption2)
        }.disabled(!st.autoCam || !st.camShow || st.showMode != 3)
            .help("D 外からの引き：左はしは自分の真上へ寄る、右はしは球が画面にぎりぎり入るまで引く")
        Divider()
        Text("定点の角度（オートの時は基本の角度）").font(.caption).foregroundStyle(.secondary)
        slider("後ろ", Binding(get: { st.chaseDist }, set: { st.chaseDist = $0; st.bump() }), 0.1, 2, fmt: "%.2f")
        slider("見下ろす", Binding(get: { st.chasePitch }, set: { st.chasePitch = $0; st.bump() }), -70, 80, fmt: "%+.0f°")
        slider("斜め", Binding(get: { st.chaseYaw }, set: { st.chaseYaw = $0; st.bump() }), -90, 90)
        Button("角度を元に戻す（0.50・+25°・+20°）") { st.chaseDist = 0.5; st.chasePitch = 25; st.chaseYaw = 20; st.bump() }
    }
    /// 右のパネルを出す・隠すボタン（下の帯。縦向きの iPad など幅が足りない時は左のはしへ）
    private var hlPanelButton: some View {
        Button { withAnimation(.easeInOut(duration: 0.18)) { st.panelHidden.toggle() } } label: { Label(st.barAlways ? "右のパネル" : "パネルを隠す", systemImage: st.barAlways ? "sidebar.right" : "rectangle.split.2x1.slash") }
            .tint(st.panelHidden ? nil : Color(red: 0.45, green: 0.7, blue: 1))
            .help(st.barAlways ? "右のパネルを出す・隠す（スペース・⌘⌥P）。右クリックで、下の帯も一緒に隠すかを選ぶ" : "右のパネルと下の帯を隠す（スペース・⌘⌥P）。右クリックで、右のパネルだけにするかを選ぶ")
            .contextMenu {
                Picker("スペースで隠すもの", selection: $st.barAlways) { Text("右のパネルだけ").tag(true); Text("右と下の帯").tag(false) }.pickerStyle(.inline)
            }
    }
    /// 下の基本操作の帯（いつも見える）
    var basicBar: some View {
        basicBarBody
    }
    private var basicBarBody: some View {
        HLScaled(s: CGFloat(st.uiScale), maxH: 80) {
            HStack(spacing: 6) {
                HLIfNarrow(limit: 1000) { hlPanelButton } wide: { EmptyView() }   // 縦向きの iPad など：帯が横にはみ出すので、パネルのボタンを先頭に
                if HyperLabState.walkModeView != nil {                   // 1 つの窓の画面の切りかえ：超球 ⇄ さんぽ（景色と地図）
                    Picker("", selection: Binding(get: { st.walkMode }, set: { v in withAnimation(.easeInOut(duration: 0.2)) { st.setWalkMode(v) } })) {
                        Text("超球").tag(false); Text("さんぽ").tag(true)
                    }
                    .pickerStyle(.segmented).frame(width: 112).labelsHidden()
                    .help("この窓の画面を切りかえる。超球：4D の超球とアナロジー。さんぽ：さんぽの景色と地図を大きく（歩くキーがそのまま効く）。Tab・⇧⌘J でも")
                    Rectangle().fill(Color(red: 0.2, green: 0.25, blue: 0.33)).frame(width: 1, height: 18)
                }
                HLBasicWalk(st: st)
                Rectangle().fill(Color(red: 0.2, green: 0.25, blue: 0.33)).frame(width: 1, height: 18)
                if !st.walkMode {                                        // 超球の画面だけの操作（さんぽの画面の間はしまう）
                    hlDiveButton
                    HLCamButton(st: st) { hlCamSettings }
                    hlRotateMenu
                }
                HLWalkPopButton(st: st)
                if !st.walkMode {
                    HLCutButton(st: st) { panelTab3 }
                    HLSpaceButton(st: st) { panelTab4; setSpace }
                }
                RecordPanelButton()
                if !st.walkMode { Button("初期位置") { st.reset() } }
                Spacer(minLength: 4)
                Button { st.muteAll.toggle() } label: { HLSpeakerIcon(muted: st.muteAll).frame(width: 22, height: 16) }
                    .help(st.muteAll ? "音を戻す（いまは すべての音が消えている）" : "すべての音を消す（ミュート）")
                hlZoomButtons
                HLIfNarrow(limit: 1000) { EmptyView() } wide: { hlPanelButton }   // 幅が足りる時は右のはし
                HLStatsLabel(stats: st.stats).frame(width: 230, alignment: .trailing)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
        }
        .environment(\.hlVertical, false)
        .controlSize(.small)
        .background(Color(red: 0.02, green: 0.04, blue: 0.09).opacity(st.barSee ? st.sideAlpha : 1))
        .overlay(alignment: .top) { Rectangle().fill(Color(red: 0.16, green: 0.21, blue: 0.3)).frame(height: 1) }
    }
}

#if os(macOS)
import AppKit
extension HyperLabView {
    /// 確かめの絵（--sidepng <dir>）：右の縦のパネルをタブごとに、下の基本操作の帯と一緒に PNG へ（本物のスイッチ・つまみで描く。設定は読まず・書かない）
    @MainActor static func sidePNG(_ dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let st = HyperLabState()
        func shot<V: View>(_ v: V, _ size: CGSize, _ name: String) {
            let hv = NSHostingView(rootView: v.environment(\.colorScheme, .dark))
            hv.frame = CGRect(origin: .zero, size: size)
            let win = NSWindow(contentRect: hv.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            win.appearance = NSAppearance(named: .darkAqua)
            win.contentView = hv
            hv.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
            guard let rep = hv.bitmapImageRepForCachingDisplay(in: hv.bounds) else { print("✗ 描けない", name); return }
            hv.cacheDisplay(in: hv.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: dir + "/" + name + ".png")); print("書いた", name) }
        }
        let H = Double(ProcessInfo.processInfo.environment["S3_SIDEH"] ?? "") ?? 1800
        // さんぽのタブも写すため、さんぽの窓の中身を作る（読むだけ。保存はしない）
        if HyperLabState.walkPanel == nil {
            let m = AppModel()
            HyperLabState.walkPanelTitles = PanelID.allCases.filter { $0.shown }.map { $0.title }
            HyperLabState.walkPanel = { i in
                let ids = PanelID.allCases.filter { $0.shown }
                guard i >= 0, i < ids.count else { return AnyView(EmptyView()) }
                return AnyView(PanelContent(model: m, id: ids[i]).spaceControls())
            }
        }
        // S3_CUT="形,基準"（例 "1,2"）：切るの設定を写す（横の並びの「切る」も 1 枚）
        if let c = ProcessInfo.processInfo.environment["S3_CUT"] {
            let v = c.split(separator: ",").compactMap { Int($0) }
            st.cutOn = true; st.cutKind = v.first ?? 0; st.cutRef = v.count > 1 ? v[1] : 0
            shot(HyperLabView(st: st).panelTab3.environment(\.hlVertical, false).controlSize(.small).font(.caption).padding(10)
                    .frame(width: 620, alignment: .leading).background(Color(red: 0.05, green: 0.08, blue: 0.14)), CGSize(width: 620, height: 130), "cut_" + c.replacingOccurrences(of: ",", with: "_"))
        }
        // さんぽの「決まった道」パネルを開いた形で（ふつうの幅と、右に詰めた幅）
        if ProcessInfo.processInfo.environment["S3_PATHPNG"] != nil {
            let pm = AppModel(), bg = Color(red: 0.05, green: 0.08, blue: 0.14)
            CustomRoutePanel.forceOpen = ProcessInfo.processInfo.environment["S3_PATHPNG"] == "open"
            if ProcessInfo.processInfo.environment["S3_PATHPNG"] == "parts" {   // はみ出しを探す：まとまりごとに写す
                let cp = CustomRoutePanel(model: pm)
                let parts: [(String, AnyView)] = [("card", AnyView(cp.currentCard)), ("preset", AnyView(cp.presetSection)), ("saved", AnyView(cp.savedPicker)),
                                                  ("group", AnyView(cp.hubGroup("道の設定（速さ・曲がり方・つなぎ方・飛び回る）", "gearshape", .constant(false)) { EmptyView() }))]
                for (n, v) in parts {
                    shot(v.spaceControls().padding(12).frame(width: 460, alignment: .topLeading).frame(maxHeight: .infinity, alignment: .top).background(bg), CGSize(width: 460, height: 400), "part_" + n)
                }
            }
            shot(PanelContent(model: pm, id: .path).spaceControls().padding(12).frame(width: 460, alignment: .topLeading).frame(maxHeight: .infinity, alignment: .top).background(bg),
                 CGSize(width: 460, height: H), "walk_path")
            shot(PanelContent(model: pm, id: .path).spaceControls().environment(\.walkCompact, true).padding(10).frame(width: 340, alignment: .topLeading).frame(maxHeight: .infinity, alignment: .top).background(bg),
                 CGSize(width: 340, height: H), "walk_path_compact")
        }
        for i in sideTabs.indices {
            st.sideTab = i
            shot(HyperLabView(st: st).sidePanel, CGSize(width: HyperLabView.sideW, height: H), String(format: "side_%d_", i) + sideTabs[i].name)
        }
        shot(HyperLabView(st: st).basicBar, CGSize(width: 1700, height: 46), "bar")
    }
}
#endif

/// 下の帯のスピーカー（球面さんぽのオリジナル）：丸いスピーカーから、殻のような 3 色の音の輪（緑・黄・オレンジ）。
///   ミュートの時は 全部 白黒：輪が灰色にしずんで、白っぽい × がつく
struct HLSpeakerIcon: View {
    var muted: Bool
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height, cy = h / 2
            // 本体：角の丸い箱と、ひらいたラッパ
            var box = Path(roundedRect: CGRect(x: w * 0.02, y: cy - h * 0.17, width: w * 0.17, height: h * 0.34), cornerRadius: h * 0.06)
            var horn = Path()
            horn.move(to: CGPoint(x: w * 0.17, y: cy - h * 0.17))
            horn.addQuadCurve(to: CGPoint(x: w * 0.44, y: cy - h * 0.44), control: CGPoint(x: w * 0.3, y: cy - h * 0.2))
            horn.addQuadCurve(to: CGPoint(x: w * 0.44, y: cy + h * 0.44), control: CGPoint(x: w * 0.52, y: cy))
            horn.addQuadCurve(to: CGPoint(x: w * 0.17, y: cy + h * 0.17), control: CGPoint(x: w * 0.3, y: cy + h * 0.2))
            horn.closeSubpath()
            box.addPath(horn)
            let body = Gradient(colors: muted ? [Color(white: 0.55), Color(white: 0.35)] : [Color(red: 0.55, green: 0.95, blue: 1.0), Color(red: 0.25, green: 0.55, blue: 1.0)])
            ctx.fill(box, with: .linearGradient(body, startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: w * 0.45, y: h)))
            // ラッパの真ん中の小さな玉（4 次元の極の星のように）
            ctx.fill(Path(ellipseIn: CGRect(x: w * 0.29, y: cy - h * 0.07, width: h * 0.14, height: h * 0.14)), with: .color(muted ? Color(white: 0.75) : .white))
            // 音の輪：殻のように 3 重
            let cols: [Color] = [Color(red: 0.35, green: 1.0, blue: 0.55), Color(red: 1.0, green: 0.9, blue: 0.3), Color(red: 1.0, green: 0.55, blue: 0.2)]
            for i in 0..<3 {
                let r = h * (0.2 + 0.17 * CGFloat(i))
                var arc = Path()
                arc.addArc(center: CGPoint(x: w * 0.46, y: cy), radius: r, startAngle: .degrees(-48), endAngle: .degrees(48), clockwise: false)
                ctx.stroke(arc, with: .color(muted ? Color(white: 0.4).opacity(0.55) : cols[i]), style: StrokeStyle(lineWidth: max(1.2, h * 0.1), lineCap: .round))
            }
            if muted {                                                   // ミュートの ×
                var x = Path()
                let c = CGPoint(x: w * 0.76, y: cy), d = h * 0.22
                x.move(to: CGPoint(x: c.x - d, y: c.y - d)); x.addLine(to: CGPoint(x: c.x + d, y: c.y + d))
                x.move(to: CGPoint(x: c.x + d, y: c.y - d)); x.addLine(to: CGPoint(x: c.x - d, y: c.y + d))
                ctx.stroke(x, with: .color(Color(white: 0.85)), style: StrokeStyle(lineWidth: max(1.6, h * 0.13), lineCap: .round))
            }
        }
        .accessibilityLabel(muted ? "ミュート中" : "音あり")
    }
}
