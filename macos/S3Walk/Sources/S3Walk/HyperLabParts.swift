// 超球の窓の小さな部品：スライダー・さんぽのメニュー・パネルの並べ方・画面の上の文字
import SwiftUI
import MetalKit
import CoreVideo

/// 区切りボタン（自前）：x・y・z・w を軸の色の文字で（ふつうの区切りボタンは文字に色が付かないので）。axis が nil の項目はふつうの色
struct HLAxisSeg: View {
    let items: [(String, Int?)]                                       // 名前と軸（0 x 赤・1 y 緑・2 z 青・3 w 紫）
    @Binding var sel: Int
    var body: some View {
        HStack(spacing: 2) { ForEach(items.indices, id: \.self) { i in cell(i) } }
            .padding(2).background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.07)))
            .fixedSize()
    }
    private func cell(_ i: Int) -> some View {
        let on: Bool = sel == i
        let c: Color? = items[i].1.map { HLSlider.axisColor($0) }
        let ink: Color = c ?? (on ? Color.white : Color.primary)
        let edge: Color = on ? (c ?? Color.white).opacity(0.85) : Color.clear
        let fill: Color = on ? Color.white.opacity(0.2) : Color.clear
        let w: CGFloat = c == nil ? 34 : 24
        return Text(items[i].0).font(.system(size: 12, weight: c == nil ? .regular : .bold)).foregroundStyle(ink)
            .frame(minWidth: w).padding(.vertical, 2).padding(.horizontal, 5)
            .background(RoundedRectangle(cornerRadius: 4).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(edge, lineWidth: 1))
            .contentShape(Rectangle())
            .onTapGesture { sel = i }
    }
}

/// スライダー：ドラッグ・矢印キー（スライダーを押してから。← → ↑ ↓、Shift で 10 倍）・数字の入力（右の欄に打って Return）
struct HLSlider: View {
    let name: String
    @Binding var value: Double
    let lo: Double, hi: Double, fmt: String
    var tint: Color? = nil                                            // 軸のからむスライダー：名前と棒を軸の色に（W-X は x の赤、など）
    var numTint: Color? = nil                                         // 数字の色（なければ いつもの水色）
    /// 軸の色（x 赤・y 緑・z 青・w 紫。右の超球の軸と同じ）
    static func axisColor(_ i: Int) -> Color { let c = HyperLabRenderer.axisCol[max(0, min(3, i))]; return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)) }
    @State private var text = ""
    @FocusState private var editing: Bool
    @FocusState private var focused: Bool
    /// 1 回のキーで動く量：表示のけた（%.0f なら 1、%.1f なら 0.1、%.2f なら 0.01）
    static func step(_ fmt: String) -> Double {
        if let r = fmt.range(of: #"\.(\d)f"#, options: .regularExpression), let d = Int(fmt[r].dropFirst().dropLast()) { return pow(10, -Double(d)) }
        return 1
    }
    /// 打った文字を数に（全角・−・°・% などは読み飛ばす。範囲の外は端に）。読めなければ nil
    static func parse(_ s: String, _ lo: Double, _ hi: Double) -> Double? {
        let a = s.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? s
        let b = a.replacingOccurrences(of: "−", with: "-").filter { "0123456789.-+".contains($0) }
        guard let x = Double(b) else { return nil }
        return min(hi, max(lo, x))
    }
    /// 矢印キー k 回ぶん（k は ±1 か ±10）。けたにそろえて範囲の中に
    static func nudged(_ v: Double, _ k: Double, _ fmt: String, _ lo: Double, _ hi: Double) -> Double {
        let s = step(fmt)
        return min(hi, max(lo, ((v + k * s) / s).rounded() * s))
    }
    /// 書式を「前の記号（× など）」「数字の書式」「単位（°・%・°/秒・秒 など）」に分ける。記号と単位は数字の欄の外に出す（打ちこむ時に邪魔にならないように）
    static func split(_ fmt: String) -> (pre: String, num: String, unit: String) {
        guard let r = fmt.range(of: #"%[-+ 0#]*[0-9]*(\.[0-9]+)?[fgde]"#, options: .regularExpression) else { return ("", fmt, "") }
        func plain(_ s: Substring) -> String { s.replacingOccurrences(of: "%%", with: "%").trimmingCharacters(in: .whitespaces) }
        return (plain(fmt[..<r.lowerBound]), String(fmt[r]), plain(fmt[r.upperBound...]))
    }
    /// 数字だけ（記号・単位なし）。「+50」の「+」は付けない（マイナスの「-」は残す）。0 に丸まった時の「-0」は「0」に
    static func number(_ fmt: String, _ v: Double) -> String {
        let s = String(format: split(fmt).num.replacingOccurrences(of: "%+", with: "%"), v)
        return s.hasPrefix("-") && s.dropFirst().allSatisfy({ $0 == "0" || $0 == "." }) ? String(s.dropFirst()) : s
    }
    private var shown: String { Self.number(fmt, value) }
    private func commit() {
        if let x = Self.parse(text, lo, hi) { value = x }
        text = shown
    }
    private func nudge(_ k: Double) { value = Self.nudged(value, k, fmt, lo, hi); text = shown }
    @State private var typing = false                                 // 数字をクリックして打ちこんでいる間
    @State private var scrub0: Double? = nil                           // 数字を左右にドラッグし始めた時の値
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(name).font(.caption).foregroundStyle(tint ?? .primary)
                Spacer(minLength: 2)
                let parts = Self.split(fmt)
                if !parts.pre.isEmpty { Text(parts.pre).font(.caption).foregroundStyle(.secondary) }
                if typing {
                    TextField("", text: $text)
                        .font(.caption.monospacedDigit()).multilineTextAlignment(.trailing)
                        .textFieldStyle(.plain).frame(width: 60).focused($editing)
                        #if os(iOS)
                        .keyboardType(.numbersAndPunctuation)
                        #endif
                        .onSubmit { commit(); typing = false }
                        .onChange(of: editing) { _, e in if !e { commit(); typing = false } }
                        .onAppear { text = shown; DispatchQueue.main.async { editing = true } }
                } else {
                    // Premiere のような数字：左右にドラッグで値が変わる（Shift で細かく）・クリックで打ちこむ
                    Text(shown).font(.caption.monospacedDigit()).foregroundStyle(numTint ?? Color(red: 0.42, green: 0.72, blue: 1))
                        .padding(.horizontal, 3).padding(.vertical, 1)
                        .background(Color.white.opacity(scrub0 == nil ? 0.0001 : 0.08), in: RoundedRectangle(cornerRadius: 3))
                        .gesture(DragGesture(minimumDistance: 2).onChanged { g in
                            if scrub0 == nil { scrub0 = value }
                            #if os(macOS)
                            let fine = NSEvent.modifierFlags.contains(.shift)
                            #else
                            let fine = false
                            #endif
                            let per = (hi - lo) / 360 * (fine ? 0.1 : 1), st = Self.step(fmt)
                            let v = (scrub0 ?? value) + Double(g.translation.width) * per
                            value = min(hi, max(lo, (v / st).rounded() * st))
                        }.onEnded { _ in scrub0 = nil })
                        .simultaneousGesture(TapGesture().onEnded { typing = true })
                        #if os(macOS)
                        .onHover { h in if h { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
                        #endif
                        .help("左右にドラッグで値を変える（Shift で細かく）。クリックで数字を打つ")
                }
                if !parts.unit.isEmpty { Text(parts.unit).font(.caption).foregroundStyle(.secondary).padding(.leading, -3) }   // 単位は欄の外（数字にくっつけて）
            }
            HLBarSlider(value: $value, lo: lo, hi: hi, onTouch: { if !focused { focused = true } }, tint: tint)
                .focusable().focused($focused).focusEffectDisabled()
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { p in
                    let down = p.key == .leftArrow || p.key == .downArrow
                    nudge((down ? -1 : 1) * (p.modifiers.contains(.shift) ? 10 : 1)); return .handled
                }
        }
        .onAppear { text = shown }
        .onChange(of: value) { _, _ in if !editing { text = shown } }
    }
}
/// つまみの棒：細い線の上を「｜」のつまみが動く。0 をまたぐ範囲は 0 から色を付ける。線のどこを押しても、そこへ飛んでドラッグできる
struct HLBarSlider: View {
    @Binding var value: Double
    let lo: Double, hi: Double
    var onTouch: () -> Void = {}
    var tint: Color? = nil
    var body: some View {
        GeometryReader { g in
            let w = max(1, g.size.width - 6), span = max(1e-12, hi - lo)
            let t = CGFloat(min(1, max(0, (value - lo) / span))), x = 3 + t * w
            let z = lo < 0 && hi > 0 ? 3 + CGFloat(-lo / span) * w : 3
            let blue = tint ?? Color(red: 0.36, green: 0.62, blue: 1)
            ZStack(alignment: .topLeading) {
                Capsule().fill(Color.white.opacity(0.16)).frame(width: w, height: 2).offset(x: 3, y: 7)
                Capsule().fill(blue).frame(width: max(0, abs(x - z)), height: 2).offset(x: min(x, z), y: 7)
                if lo < 0 && hi > 0 { Rectangle().fill(Color.white.opacity(0.35)).frame(width: 1, height: 6).offset(x: z - 0.5, y: 5) }
                RoundedRectangle(cornerRadius: 1).fill(Color.white).frame(width: 3, height: 14).shadow(color: .black.opacity(0.5), radius: 1).offset(x: x - 1.5, y: 1)
            }
            .frame(width: g.size.width, height: 16, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                onTouch()
                value = lo + span * Double(min(1, max(0, (v.location.x - 3) / w)))
            })
        }
        .frame(height: 16)
    }
}
/// さんぽメニュー：超球の窓に浮かぶ、さんぽの操作の小窓（さんぽの窓へ行かなくても歩ける）。半秒ごとに今の様子を読む
struct HLWalkMenu: View {
    let r: Renderer
    var close: () -> Void
    var openPanels: () -> Void = {}
    var panelsOn = false
    var toggleBar: () -> Void = {}
    var barOn = true
    @State private var tick = 0
    @State private var folded = false
    @State private var saving = false
    @State private var saveName = ""
    @ObservedObject private var store = RouteStore.shared
    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()
    var body: some View {
        let _ = tick
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "figure.walk").foregroundStyle(Color(red: 0.55, green: 0.8, blue: 1.0))
                Text("さんぽ").font(.caption.weight(.semibold))
                Text(r.walking || r.pathMode != .none || r.roaming ? "歩いている" : "止まっている").font(.caption2).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if HyperLabState.mainBar != nil {
                    Button { toggleBar() } label: { Image(systemName: "menubar.rectangle") }.buttonStyle(.plain)
                        .foregroundStyle(barOn ? Color(red: 0.55, green: 0.8, blue: 1.0) : .secondary).help(barOn ? "メインメニューを隠す" : "メインメニューを出す")
                }
                Button { openPanels() } label: { Image(systemName: panelsOn ? "slider.horizontal.3" : "slider.horizontal.below.rectangle") }.buttonStyle(.plain)
                    .foregroundStyle(panelsOn ? Color(red: 0.55, green: 0.8, blue: 1.0) : .secondary).help("さんぽの設定（さんぽの窓のパネル全部。記録した道も）を出す・隠す")
                Button { folded.toggle() } label: { Image(systemName: folded ? "chevron.down" : "chevron.up") }.buttonStyle(.plain).help(folded ? "ひらく" : "たたむ")
                Button { close() } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary).help("さんぽメニューを隠す（パネルの「さんぽメニュー」でまた出す）")
            }
            if !folded {
                HStack(spacing: 6) {
                    Button("▶︎ 歩く") { r.walkFromHere(); tick &+= 1 }.help("道の設定に入っている道を、今いる所から作り直して歩く。道がなければ、ただ歩く")
                    Button("■ 停止") { r.stopWalking(); tick &+= 1 }.help("止まる。道の設定は残るので、「歩く」でその場から続けられる")
                    Button("⏮ 最初から") { r.restartRoute(); tick &+= 1 }.help("道の設定に入っている道を、最初の点から走り直す。跡と周回も初めから")
                    Button("縦横無尽") { r.roaming.toggle(); r.walking = r.roaming; r.pathMode = .none; tick &+= 1 }.help("歩き続けながら、向きがゆっくり変わる")
                }
                HStack(spacing: 4) {
                    Text("道").font(.caption2).foregroundStyle(.secondary)
                    Picker("道", selection: Binding<UUID?>(get: { r.routePickID(store) }, set: { id in r.routePick(id, store); tick &+= 1 })) {
                        Text(r.savableRoute == nil ? "道なし" : "保存していない道").tag(UUID?.none)
                    Text("飛び回る（その場で道を作る）").tag(UUID?.some(RouteStore.roamID))
                        ForEach(store.routes.filter { !$0.pts.isEmpty }) { Text($0.name).tag(UUID?.some($0.id)) }
                    }.labelsHidden().frame(width: 150).help("保存した道を呼び出す。「歩く」で今いる所から、「最初から」で最初の点から走る")
                    Button("保存") { saveName = r.savableRoute?.name ?? ""; saving = true }.disabled(r.savableRoute == nil).help("今の道に名前をつけて保存する。同じ名前があれば入れかえる")
                        .popover(isPresented: $saving) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("道の名前").font(.caption)
                                TextField("道の名前", text: $saveName).textFieldStyle(.roundedBorder).frame(width: 220)
                                Button("保存") {
                                    let n = saveName.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if !n.isEmpty, let rt = r.savableRoute { r.pickRoute(store.saveAs(n, rt)) }
                                    saving = false; tick &+= 1
                                }.disabled(saveName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }.padding(12)
                        }
                }
                HStack(spacing: 4) {
                    Text("速さ").font(.caption2).foregroundStyle(.secondary)
                    Slider(value: Binding(get: { r.set.cruise }, set: { r.set.cruise = $0; if r.walking { r.autoSpeed = $0 }; tick &+= 1 }), in: 0.2...8).frame(width: 120)
                    Text(String(format: "×%.1f", r.set.cruise)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).frame(width: 34, alignment: .trailing)
                }
                HStack(spacing: 6) {
                    Button("目印を置く") { r.addMark(); tick &+= 1 }
                    Button("跡を消す") { r.clearTrail(); tick &+= 1 }
                    Button("アナ極へ") { r.resetNorth(); tick &+= 1 }.help("出発点（アナ極）に戻る。目印は残す")
                }
                HStack(spacing: 4) {
                    // 道の速さ：歩いている道の今の速さと、次に歩き始める時の速さ（出発の速さ）をいっしょに
                    Text("道の速さ").font(.caption2).foregroundStyle(.secondary)
                    Slider(value: Binding(get: { r.pathMode != .none ? r.pathSpeed : r.set.routeStart }, set: { v in r.set.routeStart = v; if r.pathMode != .none { r.pathSpeed = v }; tick &+= 1 }), in: 0.2...16).frame(width: 100)
                        .help("決まった道・自分の道の速さ。次に歩き始める時も、この速さから")
                    Text(String(format: "×%.1f", r.pathMode != .none ? r.pathSpeed : r.set.routeStart)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).frame(width: 34, alignment: .trailing)
                }
                HStack(spacing: 4) {
                    Text("決まった道").font(.caption2).foregroundStyle(.secondary)
                    ForEach([(PathMode.spiral, "螺旋"), (.ring, "回る輪"), (.tour, "極めぐり")], id: \.0.rawValue) { m, name in
                        let on = m == .tour ? r.tourActive : r.pathMode == m
                        Button(name) { if on { r.pathMode = .none } else { r.startPath(m) }; tick &+= 1 }
                            .tint(on ? Color(red: 0.55, green: 0.8, blue: 1.0) : nil)
                    }
                }
            }
        }
        .controlSize(.small).font(.caption)
        .padding(10).frame(width: 250, alignment: .leading)
        .background(Color(red: 0.05, green: 0.08, blue: 0.14).opacity(0.86), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 0.2, green: 0.25, blue: 0.33)))
        .onReceive(timer) { _ in tick &+= 1 }
    }
}
/// さんぽの設定：さんぽの窓のパネル（歩く・決まった道（記録した自分の道も）・目印・球層・見え方…）を、そのまま浮かぶ窓に。上のタブで切りかえ
struct HLWalkPanels: View {
    @ObservedObject var st: HyperLabState
    @State private var w: CGFloat = 330                               // パネルの幅：中身（切りかえの段など縮まない部品）に合わせて広げる。上限 600
    var body: some View {
        let titles = HyperLabState.walkPanelTitles
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("さんぽの設定").font(.caption.weight(.semibold))
                Spacer()
                Button { st.walkPanelOn = false } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary).help("さんぽの設定を隠す")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(titles.indices, id: \.self) { i in
                        Button(titles[i]) { st.walkPanelSel = i }
                            .buttonStyle(.plain).font(.caption2).padding(.horizontal, 7).padding(.vertical, 3)
                            .background((st.walkPanelSel == i ? Color(red: 0.25, green: 0.4, blue: 0.65) : Color.white.opacity(0.06)), in: Capsule())
                    }
                }
            }
            ScrollView {
                (HyperLabState.walkPanel?(min(st.walkPanelSel, max(0, titles.count - 1))) ?? AnyView(EmptyView())).padding(.trailing, 6)
                    .background(GeometryReader { q in Color.clear.preference(key: HLWidthKey.self, value: q.size.width) })
            }
            .frame(maxHeight: 420)
        }
        .controlSize(.small).font(.caption)
        .padding(10).frame(width: w, alignment: .leading)
        // 中身が幅より広い時だけ広げる（広げた分で収まれば、測った幅＝並べた幅になって止まる）。狭めはしない（タブを変えても同じ幅のまま）
        .onPreferenceChange(HLWidthKey.self) { v in
            let nw: CGFloat = min(600, max(330, (v + 20).rounded(.up)))
            if nw > w + 0.5 { w = nw }
        }
        .background(Color(red: 0.05, green: 0.08, blue: 0.14).opacity(0.9), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 0.2, green: 0.25, blue: 0.33)))
    }
}
/// パネルを s 倍の大きさで（幅は窓に合わせ、中身を 1/s の幅で並べてから s 倍に。高さは中身に合わせる。はみ出したら横にスクロール）
struct HLScaled<C: View>: View {
    let s: CGFloat
    var maxH: CGFloat = .infinity                                     // 見せる高さの上限（窓の高さの 4 割ほど。超球の画面を必ず残す）
    @ViewBuilder let content: () -> C
    @State private var h: CGFloat = 100
    var body: some View {
        // パネルは窓を押し広げない：横にはみ出した分も、上限より高い分も、スクロールして見る（全画面・iPad で端が切れない）
        let vis = min(h * s, max(80, maxH))
        GeometryReader { g in
            ScrollView([.horizontal, .vertical], showsIndicators: true) {
                content().environment(\.hlPanelW, g.size.width / s).frame(minWidth: g.size.width / s, alignment: .topLeading).fixedSize(horizontal: true, vertical: true)
                    .background(GeometryReader { q in Color.clear.preference(key: HLHeightKey.self, value: q.size.height) })
            }
            .frame(width: g.size.width / s, height: vis / s, alignment: .topLeading)
            .scaleEffect(s, anchor: .topLeading)
        }
        .frame(height: vis)
        .onPreferenceChange(HLHeightKey.self) { v in if abs(v - h) > 0.5 { h = v } }
    }
}
/// パネルの中身を並べる幅（HLScaled が入れる。折り返す段 HLWrap が使う）
private struct HLPanelWKey: EnvironmentKey { static let defaultValue: CGFloat = .infinity }
extension EnvironmentValues { var hlPanelW: CGFloat { get { self[HLPanelWKey.self] } set { self[HLPanelWKey.self] = newValue } } }
/// 並べる幅（hlPanelW）が limit より狭い時だけ narrow を、広い時は wide を出す
struct HLIfNarrow<N: View, W: View>: View {
    @Environment(\.hlPanelW) private var w
    let limit: CGFloat
    @ViewBuilder let narrow: () -> N
    @ViewBuilder let wide: () -> W
    var body: some View { if w < limit { narrow() } else { wide() } }
}
/// 横に並べて、幅を越える所で次の行へ折り返す（各行は縦の真ん中でそろえる）
/// 長い説明の文：横に並べる段では 幅 380 で折り返す。右の縦のパネル（カード）では カードの幅いっぱいで折り返す（幅を広げない）
struct HLNoteWidth: ViewModifier {
    @Environment(\.hlVertical) private var vert
    func body(content: Content) -> some View {
        content.fixedSize(horizontal: false, vertical: true).frame(width: vert ? nil : 380, alignment: .leading)
    }
}
extension View { func hlNoteWidth() -> some View { modifier(HLNoteWidth()) } }
/// HLFlow の改行：ここで次の行へ（大きさ 0。縦のパネルでは何もしない）
struct HLBreakKey: LayoutValueKey { static let defaultValue = false }
struct HLBreak: View {
    var body: some View { Color.clear.frame(width: 0, height: 0).layoutValue(key: HLBreakKey.self, value: true) }
}
struct HLFlow: Layout {
    var spacing: CGFloat = 8, lineSpacing: CGFloat = 6, maxW: CGFloat = .infinity
    private func lines(_ sv: Subviews, _ w: CGFloat) -> [[(Int, CGSize)]] {
        var out: [[(Int, CGSize)]] = [[]], x: CGFloat = 0
        for (i, v) in sv.enumerated() {
            if v[HLBreakKey.self] { if !out[out.count - 1].isEmpty { out.append([]); x = 0 }; continue }
            let sz = v.sizeThatFits(.unspecified)
            if !out[out.count - 1].isEmpty && x + spacing + sz.width > w { out.append([]); x = 0 }
            x += (out[out.count - 1].isEmpty ? 0 : spacing) + sz.width
            out[out.count - 1].append((i, sz))
        }
        return out
    }
    private func width(_ p: ProposedViewSize) -> CGFloat { min(maxW, p.width ?? .infinity) }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ls = lines(subviews, width(proposal))
        var w: CGFloat = 0, h: CGFloat = 0
        for l in ls {
            var lw: CGFloat = 0, lh: CGFloat = 0
            for (_, sz) in l { lw += sz.width; lh = max(lh, sz.height) }
            lw += spacing * CGFloat(max(0, l.count - 1))
            w = max(w, lw); h += lh
        }
        h += lineSpacing * CGFloat(max(0, ls.count - 1))
        return CGSize(width: w, height: h)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for l in lines(subviews, width(proposal)) {
            var lh: CGFloat = 0
            for (_, sz) in l { lh = max(lh, sz.height) }
            var x = bounds.minX
            for (i, sz) in l { subviews[i].place(at: CGPoint(x: x, y: y + (lh - sz.height) / 2), proposal: ProposedViewSize(sz)); x += sz.width + spacing }
            y += lh + lineSpacing
        }
    }
}
/// パネルの 1 段：パネルの幅に収まらない時は、次の行へ折り返す（右の端が見切れて触れなくならないように）
struct HLWrap<C: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: () -> C
    @Environment(\.hlPanelW) private var pw
    @Environment(\.hlVertical) private var vert
    var body: some View {
        if vert { VStack(alignment: .leading, spacing: 8) { content() } } else { HLFlow(spacing: spacing, maxW: max(300, pw - 28)) { content() } }
    }
}
struct HLWidthKey: PreferenceKey { static var defaultValue: CGFloat = 0; static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) } }
struct HLHeightKey: PreferenceKey { static var defaultValue: CGFloat = 0; static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) } }
/// 画面の仕切り（ドラッグで動かす。位置は仕切りの並ぶ範囲の中の座標で渡す）
struct HLSplitBar: View {
    let vertical: Bool                                                // true：左右を分ける縦の仕切り
    let onDrag: (CGFloat) -> Void, onReset: () -> Void
    @State private var hover = false
    var body: some View {
        Rectangle().fill(hover ? Color(red: 0.35, green: 0.55, blue: 0.85) : Color(red: 0.12, green: 0.16, blue: 0.23))
            .frame(width: vertical ? 5 : nil, height: vertical ? nil : 5)
            .contentShape(Rectangle().inset(by: -4))
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("hlsplit")).onChanged { v in onDrag(vertical ? v.location.x : v.location.y) })
            .simultaneousGesture(TapGesture(count: 2).onEnded { onReset() })
            .onHover { h in
                hover = h
                #if os(macOS)
                if h { (vertical ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push() } else { NSCursor.pop() }
                #endif
            }
            .help("ドラッグで画面の大きさを変える（ダブルクリックで半分に）")
    }
}
/// コマ数の表示（1 秒ごとに変わる。ここだけ描き直す）
final class HLStats: ObservableObject { @Published var text = "" }
/// たぬおエンジン：画面の部品の「変わった」の知らせを数える（S3_PROF_APP の時だけ。1 秒ごとに S3_GPU_LOG へ）。多いものが SwiftUI の描き直し・並べ直しのもと
import Combine
enum UIChurn {
    static let on = ProcessInfo.processInfo.environment["S3_PROF_APP"] != nil
    static let lock = NSLock()
    static var n: [String: Int] = [:]
    static var subs: [AnyCancellable] = []
    static func watch(_ name: String, _ p: ObservableObjectPublisher) {
        guard on else { return }
        lock.lock(); subs.append(p.sink { _ in
            // 超球の設定：誰が知らせたか（書きかえた所の関数名）も数える。パネルまるごとの描き直しの元をさがすため
            var who = ""
            if name == "超球の設定" {
                let fr = Thread.callStackSymbols.dropFirst(1).prefix(14).map { l -> String in let p = l.split(separator: " ", omittingEmptySubsequences: true); return p.count > 3 ? String(p[3]) : l }
                who = fr.first { $0.contains("S3Walk") && !$0.contains("UIChurn") && !$0.contains("objectWillChange") && !$0.contains("Published") } ?? "?"
            }
            lock.lock(); n[name, default: 0] += 1; if !who.isEmpty { w[who, default: 0] += 1 }; lock.unlock() }); lock.unlock()
    }
    static var w: [String: Int] = [:]
    static func take() -> String {
        guard on else { return "" }
        lock.lock(); let d = n, ww = w; n = [:]; w = [:]; lock.unlock()
        let a: [String] = d.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }
        let b: [String] = ww.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }
        var out = ""
        if !a.isEmpty { out += "  画面の部品の知らせ（1 秒）：" + a.joined(separator: "、") + "\n" }
        if !b.isEmpty { out += "  超球の設定を知らせた所：" + b.joined(separator: " ／ ") + "\n" }
        return out
    }
}
/// 動いている間に変わる表示（角度の読み・景色の重ねぐあい）。パネル全体を描き直すと 40 ms ほど止まってカクつくので、ここだけ描き直す
final class HLLive: ObservableObject {
    @Published var donut = false                                          // ドーナツ窓を出すか
    @Published var fire: [String] = []                                     // 花火の札：打ち上げた所・角度・今どんな所か
    @Published var gcNote = ""                                             // 大円の判定（パネルの 1 行だけ描き直す）
    @Published var angles = ""; @Published var fade = 0.0; @Published var lap = ""; @Published var coords = ""; @Published var pass = ""; @Published var passA = 0.0; @Published var passCol = SIMD3<Float>(1, 1, 1); @Published var noteA = 0.0; @Published var meter = 1.0; @Published var meterA = 0.0; @Published var meterShow = false; @Published var meterTop = 1.6
    /// 色の配合の札（なめらか）：自分のいる所の x・y・z・w（符号つき、0.005 きざみ）。札が 2 乗して割合にする
    /// 左下の向きの札：W-X・W-Y・W-Z・X-Y・Y-Z・X-Z の角度（度）。Y-Z・X-Z は 3D のカメラの縦・横。angOpen：つまみの帯が出ている間（描く係が毎コマ新しくする）
    @Published var ang: [Double] = [0, 0, 0, 0, 0, 0]
    /// 連続回転：回っている面（ビット 0 W-X・1 W-Y・2 W-Z・3 X-Y）と、面ごとの速さ（度／秒）。描く係が毎コマ合わせる
    @Published var contMask = 0
    @Published var contV: [Double] = [20, 13, 8, 10, 11, 17]
    var angOpen = false
    /// 設定の「4D の向き」のつまみが出ている数（出ている間は 毎コマ ang を合わせる）
    var angPanel = 0
    @Published var mixShow = false
    @Published var mix = SIMD4<Double>(0, 0, 0, 1)
    /// 割合（合計 100 にそろえる：切り捨ててから、端数の大きい順に 1 ずつ足す）
    static func percents(_ v: [Double]) -> [Int] {
        let s = max(1e-12, v.reduce(0, +)), x = v.map { $0 / s * 100 }
        var f = x.map { Int($0.rounded(.down)) }
        let rest = max(0, 100 - f.reduce(0, +))
        for i in x.indices.sorted(by: { x[$0] - Double(f[$0]) > x[$1] - Double(f[$1]) }).prefix(rest) { f[i] += 1 }
        return f
    }
    static func mixCol(_ i: Int, _ neg: Bool) -> Color { let c = HyperLabRenderer.axisSignCol(i, neg: neg); return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)) }
    /// 速度メーターの色：ふだん青緑、加速で明るく、減速で赤、上限で金
    static func meterRGB(_ m: Double, _ a: Double, _ top: Double) -> SIMD3<Double> {
        m >= top * 0.97 ? SIMD3(1, 0.82, 0.32) : a < -0.04 ? SIMD3(1, 0.36, 0.34) : a > 0.03 ? SIMD3(0.55, 1, 0.9) : SIMD3(0.3, 0.8, 0.86)
    }
}
/// 速度メーター（右の画面の下）：バーが今の速さ、白い印が平均、×は平均の何倍か
struct HLMeterLabel: View {
    @ObservedObject var live: HLLive
    var scale: CGFloat = 1
    var body: some View {
        if live.meterShow {
            let w = 190 * scale, h = 7 * scale, top = live.meterTop * 1.2, c = HLLive.meterRGB(live.meter, live.meterA, live.meterTop), col = Color(red: c.x, green: c.y, blue: c.z)
            HStack(spacing: 7 * scale) {
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.black.opacity(0.5)).overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 1))
                    Capsule().fill(col).frame(width: w * CGFloat(min(1, live.meter / top))).shadow(color: col.opacity(0.8), radius: 4 * scale)
                    Rectangle().fill(Color.white).frame(width: 2 * scale, height: h + 7 * scale).offset(x: w / CGFloat(top) - scale)
                }.frame(width: w, height: h)
                Text(String(format: "×%.1f", live.meter)).font(.system(size: 11 * scale, weight: .semibold, design: .monospaced)).foregroundStyle(col).frame(width: 36 * scale, alignment: .leading)
            }.padding(.bottom, 34 * scale).allowsHitTesting(false)
        }
    }
}
/// 赤玉・紫玉の交差で、左の列の仕切りをゆっくり下げる量（0〜1）。パネル全体を描き直さないよう、ここだけ見る
final class HLSplitAnim: ObservableObject { @Published var k = 0.0 }
/// ダイブの出入りで窓の並びだけが変わった：窓の並び（HLSplitK の中）だけを描き直す知らせ（パネル全体は描き直さない）
final class HLPaneVis: ObservableObject {}
/// 隠した地図を戻すボタン（ダイブ中だけ、画面の上の真ん中に小さく）。ダイブの出入りの知らせ（paneVis）と st の両方を見張る
struct HLMapRestore: View {
    @ObservedObject var st: HyperLabState
    @ObservedObject var v: HLPaneVis
    var body: some View {
        let navi = st.hideNavi && st.diveOverview && (st.show3D || st.paneBoth), ov = st.hideOv && st.map2
        let full = st.hideNavi && (st.hideOv || !st.map2)
        if st.paneDive && !st.walkMode {
            HStack(spacing: 6) {
                if !full {
                    Button { withAnimation(nil) { st.hideNavi = true; st.hideOv = true } } label: {
                        Label("フルサイズ", systemImage: "arrow.up.left.and.arrow.down.right").font(.system(size: 10.5)).padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color(red: 0.06, green: 0.09, blue: 0.16).opacity(0.8), in: Capsule())
                            .overlay(Capsule().stroke(Color(red: 0.2, green: 0.25, blue: 0.33)))
                    }.buttonStyle(.plain).foregroundStyle(Color.white.opacity(0.75)).fixedSize().help("地図を 2 枚とも隠して、ダイブを画面いっぱいに（上のボタンで戻せる）")
                }
                if full { chip("地図を両方") { st.hideNavi = false; st.hideOv = false } }
                if navi { chip("自分地図") { st.hideNavi = false } }
                if ov { chip("下の地図") { st.hideOv = false } }
                if st.hideNavi {
                    Button { st.miniMap.toggle() } label: {
                        Label("ミニ地図", systemImage: st.miniMap ? "map.fill" : "map").font(.system(size: 10.5)).padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color(red: 0.06, green: 0.09, blue: 0.16).opacity(0.8), in: Capsule())
                            .overlay(Capsule().stroke(st.miniMap ? Color(red: 0.45, green: 0.65, blue: 0.95) : Color(red: 0.2, green: 0.25, blue: 0.33)))
                    }.buttonStyle(.plain).foregroundStyle(Color.white.opacity(st.miniMap ? 0.9 : 0.6)).fixedSize().help("小さな自分地図（透けるガラスの小窓）を出す・消す。右クリックで 右下／左上")
                    .contextMenu {
                        Button { st.miniTL = false; st.miniMap = true } label: { Label("右下", systemImage: st.miniTL ? "" : "checkmark") }
                        Button { st.miniTL = true; st.miniMap = true } label: { Label("左上", systemImage: st.miniTL ? "checkmark" : "") }
                    }
                }
            }.hlUI().padding(.top, 6).transition(.opacity)
        }
    }
    func chip(_ name: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Label(name, systemImage: "eye").font(.system(size: 10.5)).padding(.horizontal, 8).padding(.vertical, 3)
                .background(Color(red: 0.06, green: 0.09, blue: 0.16).opacity(0.8), in: Capsule())
                .overlay(Capsule().stroke(Color(red: 0.2, green: 0.25, blue: 0.33)))
        }.buttonStyle(.plain).foregroundStyle(Color.white.opacity(0.75)).fixedSize().help("隠した\(name)を、また出す")
    }
}
/// 左の窓をおおう黒とシースルー：ダイブの出入りの知らせ（paneVis）と st の両方を見張って、合図が来たら必ず描き直す
struct HLPaneShade: View {
    @ObservedObject var st: HyperLabState
    @ObservedObject var v: HLPaneVis
    var body: some View {
        ZStack {
            Color.black.opacity(st.paneBlack ? 1 : 0).animation(.easeOut(duration: st.paneBlack ? HyperLabState.paneOut : HyperLabState.paneIn), value: st.paneBlack)
            SeePane().opacity(st.paneSee ? 1 : 0).animation(st.paneSee ? nil : .easeOut(duration: HyperLabState.seeOut), value: st.paneSee)   // 地図へは、そのまま重ねて入れかえる
        }.allowsHitTesting(false).hlUI(st.paneBlack || st.paneSee)   // 黒い覆い・シースルーの間は、左の列を録画のまま
    }
}
struct HLSplitK<C: View>: View {
    let a: HLSplitAnim                                                 // 分ける動きは HLSplitCol だけが見る（並び全体を毎コマ作り直さない）
    @ObservedObject var v: HLPaneVis
    let c: (Double) -> C
    init(a: HLSplitAnim, v: HLPaneVis, @ViewBuilder c: @escaping (Double) -> C) { self.a = a; self.v = v; self.c = c }
    var body: some View { c(a.k) }
}
/// 左の列（上下 2 つの窓）：赤玉・紫玉の交差で上の地図を大きくする動き（splitA）は、この列だけ描き直す
struct HLSplitCol<C: View>: View {
    @ObservedObject var a: HLSplitAnim
    let st: HyperLabState
    let H: CGFloat
    let navi: Int
    let c: (CGFloat) -> C
    init(a: HLSplitAnim, st: HyperLabState, H: CGFloat, navi: Int, @ViewBuilder c: @escaping (CGFloat) -> C) { self.a = a; self.st = st; self.H = H; self.navi = navi; self.c = c }
    var body: some View {
        let bar: CGFloat = 5
        c(min(H - bar - 90, max(90, (H - bar) * CGFloat(st.splitAt(a.k, navi: navi)))))
    }
}
/// 周回（右の画面の隅に小さく）
struct HLLapLabel: View {
    @ObservedObject var live: HLLive
    var scale: CGFloat = 1
    var body: some View {
        GeometryReader { g in
            if !live.lap.isEmpty {
                let narrow: Bool = g.size.width < 420 * scale             // 狭い時（縦向きの iPad など）は左上の座標の札と重なるので、その下へ
                Text(live.lap).font(.system(size: 14 * scale, weight: .semibold, design: .serif)).foregroundStyle(Color(red: 0.85, green: 1.0, blue: 0.75))
                    .padding(.horizontal, 11).padding(.vertical, 5).background(Color.black.opacity(0.5), in: Capsule())
                    .overlay(Capsule().stroke(Color(red: 0.64, green: 1.0, blue: 0.24).opacity(0.8), lineWidth: 1.5))   // 周回は蛍光の縁で目立たせる
                    .hlUI()
                    .padding(.top, narrow ? 40 + 92 * scale : 40).padding(.trailing, 12)
                    .frame(width: g.size.width, height: g.size.height, alignment: .topTrailing)
            }
        }
        .allowsHitTesting(false)
    }
}
/// 走行中の座標（右の画面の左上。計器のように 1 秒に 10 回書きかわる）
struct HLCoordLabel: View {
    @ObservedObject var live: HLLive
    var scale: CGFloat = 1
    var body: some View {
        if !live.coords.isEmpty {
            Text(live.coords).font(.system(size: 10.5 * scale, weight: .medium, design: .monospaced))
                .foregroundStyle(Color(red: 0.62, green: 0.92, blue: 1.0)).lineSpacing(2)
                .shadow(color: Color(red: 0.3, green: 0.8, blue: 1.0).opacity(0.7), radius: 3)
                .padding(.horizontal, 9).padding(.vertical, 6)
                .background(Color.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(red: 0.4, green: 0.85, blue: 1.0).opacity(0.35), lineWidth: 1))
                .padding(.top, 40).padding(.leading, 12).allowsHitTesting(false)
        }
    }
}
/// ドーナツ窓（ドーナツの裏返しを飛んでいる間、左上に）：S³ の中の同じ 1 枚の面を、立体射影で 2 つの向きから見る。
///   左：天極から写すと、W-X の大円（アナ・東・カタ・西）が丸い輪になり、面はそのまわりのドーナツ（太さ a）。
///   右：東極から写すと、Y-Z の大円（北・天・南・地）が丸い輪になり、同じ面がそのまわりのドーナツ（太さ 90° − a）。左が太るほど、右がほそる。
///   どちらも本当の形（立体射影では、この面はちょうど回転体のドーナツになる）。大きさだけ、外の直径が同じになるようにそろえている
struct HLDonutView: View {
    let st: HyperLabState
    @ObservedObject var live: HLLive
    var scale: CGFloat = 1
    var fixed: (SIMD4<Double>, [SIMD4<Double>], Bool)? = nil              // 確かめの絵用：場所・道・太っていく途中か
    static let gold = SIMD3<Double>(1, 0.7, 0.25), blue = SIMD3<Double>(0.3, 0.78, 1)
    static func rgb(_ c: SIMD3<Double>, _ a: Double = 1) -> Color { Color(red: min(1, c.x), green: min(1, c.y), blue: min(1, c.z)).opacity(a) }
    var body: some View {
        if live.donut || fixed != nil {
            TimelineView(.animation(minimumInterval: 1.0 / 20)) { _ in
                let s = now()
                VStack(alignment: .leading, spacing: 4 * scale) {
                    Text("🍩 乗っているドーナツ（同じ 1 枚の面を、両側から）").font(.system(size: 10.5 * scale, weight: .bold)).foregroundStyle(Color.white.opacity(0.9))
                    Canvas(rendersAsynchronously: fixed == nil) { g, sz in draw(g, sz, s) }.frame(width: 272 * scale, height: 104 * scale)
                    HStack(spacing: 0) {
                        Text("アナ・東・カタ・西 の輪").foregroundStyle(Self.rgb(Self.gold)).frame(width: 136 * scale)
                        Text("北・天・南・地 の輪").foregroundStyle(Self.rgb(Self.blue)).frame(width: 136 * scale)
                    }.font(.system(size: 9.5 * scale, weight: .medium))
                    Text(Self.words(s.0, s.2)).font(.system(size: 11.5 * scale, weight: .semibold).monospacedDigit()).foregroundStyle(Color(red: 1, green: 0.93, blue: 0.75))
                }
                .padding(.horizontal, 9).padding(.vertical, 7)
                .background(Color(red: 0.02, green: 0.04, blue: 0.09).opacity(0.72), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.18), lineWidth: 1))
            }
            .padding(.top, live.coords.isEmpty && live.fire.isEmpty ? 40 : 6).padding(.leading, 12).allowsHitTesting(false)
        }
    }
    /// 今の様子のことば。p：いる所、grow：金のドーナツが太っていく途中か
    static func words(_ p: SIMD4<Double>, _ grow: Bool) -> String {
        let d = HyperLabState.donutFat(p) * 180 / .pi, num = String(format: "金の太さ %.0f°　", d)
        switch d {
        case ..<8: return num + "ほそ〜い金の輪"
        case ..<42: return num + (grow ? "金がだんだん太る" : "金がほそくなっていく")
        case ..<48: return num + "金と青が同じ太さ"
        case ..<82: return num + (grow ? "穴がつぶれて、青がほそる" : "青がだんだん太る")
        default: return num + "裏返った！ ほそ〜い青の輪"
        }
    }
    /// いる所・通ってきた道・太っていく途中か
    func now() -> (SIMD4<Double>, [SIMD4<Double>], Bool) {
        if let f = fixed { return f }
        guard let r = HyperLabState.walkRendererGet?() else { return (SIMD4(0, 0, 0, 1), [], true) }
        var tr: [SIMD4<Double>] = [], grow = true
        if let tb = r.cr.flow, tb.len > 1 {
            grow = r.cr.flowS / tb.len < 0.53
            for i in 0...130 {
                let q = TurnGeo.at(tb, ((r.cr.flowS - 7.5 * Double(130 - i) / 130 + tb.len) / tb.len).truncatingRemainder(dividingBy: 1))
                tr.append(SIMD4<Double>(q[0], q[1], q[2], q[3]))
            }
        }
        return (r.cam.w.p, tr, grow)
    }
    /// 立体射影：k ＝ 0 左（輪の面は w・x、まっすぐ上は y、天極から）、1 右（輪の面は y・z、上は w、東極から）。外の半径が 1 になる大きさで。
    ///   p・q は、面の上の回り（W-X と Y-Z）、a は面の太さ
    static func place(_ k: Int, _ p: Double, _ q: Double, _ a: Double) -> SIMD3<Double> {
        let c = cos(a), s = sin(a), x = c * sin(p), w = c * cos(p), y = s * cos(q), z = s * sin(q)
        if k == 0 { let m: Double = c / (1 + s) / max(1e-6, 1 - z); return SIMD3(w * m, x * m, y * m) }
        let m: Double = s / (1 + c) / max(1e-6, 1 - x); return SIMD3(y * m, z * m, w * m)
    }
    func draw(_ g: GraphicsContext, _ sz: CGSize, _ s: (SIMD4<Double>, [SIMD4<Double>], Bool)) {
        let a = max(0.02, min(.pi / 2 - 0.02, HyperLabState.donutFat(s.0))), W = Double(sz.width) / 2, S: Double = min(W * 0.47, Double(sz.height) * 0.56)
        let el = 0.72, V = SIMD3<Double>(0, -cos(el), sin(el)), U = SIMD3<Double>(0, sin(el), cos(el)), Li = simd_normalize(SIMD3<Double>(-0.5, -0.45, 0.85))
        for k in 0..<2 {
            let cx: Double = W * (Double(k) + 0.5), cy = Double(sz.height) / 2
            func scr(_ p: SIMD3<Double>) -> CGPoint { CGPoint(x: cx + p.x * S, y: cy - simd_dot(p, U) * S) }
            let sn: Double = k == 0 ? sin(a) : cos(a), R: Double = 1 / (1 + sn), r: Double = sn / (1 + sn), base = k == 0 ? Self.gold : Self.blue
            // 面：表を向いた四角だけ、奥から手前へ
            let NF = 40, NT = 16
            var cell: [(Double, Path, SIMD3<Double>)] = []; cell.reserveCapacity(NF * NT / 2)
            func pt(_ f: Double, _ t: Double) -> SIMD3<Double> { let rr: Double = R + r * cos(t); return SIMD3(rr * cos(f), rr * sin(f), r * sin(t)) }
            for i in 0..<NF { for j in 0..<NT {
                let f0 = 2 * Double.pi * Double(i) / Double(NF), f1 = 2 * Double.pi * Double(i + 1) / Double(NF), t0 = 2 * Double.pi * Double(j) / Double(NT), t1 = 2 * Double.pi * Double(j + 1) / Double(NT)
                let fm = (f0 + f1) / 2, tm = (t0 + t1) / 2, n = SIMD3<Double>(cos(tm) * cos(fm), cos(tm) * sin(fm), sin(tm))
                let face = simd_dot(n, V); guard face > -0.12 else { continue }
                var ph = Path(); ph.move(to: scr(pt(f0, t0))); ph.addLine(to: scr(pt(f1, t0))); ph.addLine(to: scr(pt(f1, t1))); ph.addLine(to: scr(pt(f0, t1))); ph.closeSubpath()
                let dif = max(0, simd_dot(n, Li)), h = simd_normalize(Li + V), sp = pow(max(0, simd_dot(n, h)), 40)
                let band = (i / 2 + j) % 2 == 0 ? 1.0 : 0.82
                let c: SIMD3<Double> = base * ((0.16 + 0.62 * dif) * band) + SIMD3<Double>(repeating: 0.75 * sp)
                cell.append((simd_dot(pt(fm, tm), V), ph, c))
            } }
            cell.sort { $0.0 < $1.0 }
            for (_, ph, c) in cell { g.fill(ph, with: .color(Self.rgb(c))); g.stroke(ph, with: .color(Self.rgb(c)), lineWidth: 0.6) }
            // 通ってきた道と彗星：今の面の上に。裏側はうすく
            func onto(_ v: SIMD4<Double>) -> (CGPoint, Bool) {
                let P = Self.place(k, atan2(v.x, v.w), atan2(v.z, v.y), a), l = max(1e-9, (P.x * P.x + P.y * P.y).squareRoot())
                let n = P - SIMD3<Double>(P.x / l * R, P.y / l * R, 0)
                return (scr(P), simd_dot(n, V) > 0)
            }
            let q = s.1.map(onto), m = q.count
            if m > 1 {
                for i in 1..<m {
                    let d = hypot(q[i].0.x - q[i - 1].0.x, q[i].0.y - q[i - 1].0.y); guard d < S * 0.45 else { continue }
                    var ph = Path(); ph.move(to: q[i - 1].0); ph.addLine(to: q[i].0)
                    let al = pow(Double(i) / Double(m), 1.4) * (q[i].1 ? 1 : 0.22)
                    g.stroke(ph, with: .color(Color.white.opacity(al)), style: StrokeStyle(lineWidth: 1.7 * scale, lineCap: .butt))
                }
            }
            let (c, front) = onto(s.0), rd = 9 * scale
            g.fill(Path(ellipseIn: CGRect(x: c.x - rd, y: c.y - rd, width: rd * 2, height: rd * 2)), with: .radialGradient(Gradient(colors: [Color(red: 0.6, green: 1, blue: 0.95).opacity(front ? 0.95 : 0.4), .clear]), center: c, startRadius: 0, endRadius: rd))
            let r2 = 2.6 * scale
            g.fill(Path(ellipseIn: CGRect(x: c.x - r2, y: c.y - r2, width: r2 * 2, height: r2 * 2)), with: .color(Color.white.opacity(front ? 1 : 0.5)))
        }
    }
    #if os(macOS)
    /// 確かめの絵（--donutpng <dir>）：1 周のいろいろな所
    @MainActor static func png(_ dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let st = HyperLabState(); st.noSave = true
        func at(_ t: Double) -> SIMD4<Double> { let v = RouteStore.wildCurve(5, t) ?? [0, 0, 0, 1]; return SIMD4(v[0], v[1], v[2], v[3]) }
        for (i, t) in [0.1, 0.2, 0.28, 0.36, 0.45, 0.53, 0.7, 0.85].enumerated() {
            let tr = (0...130).map { at(t - 0.125 * Double(130 - $0) / 130) }
            print(String(format: "t %.2f", t), words(at(t), t < 0.53))
            let r = ImageRenderer(content: HLDonutView(st: st, live: HLLive(), scale: 1.4, fixed: (at(t), tr, t < 0.53)).background(Color(red: 0.03, green: 0.1, blue: 0.12)))
            r.scale = 1
            if let img = r.nsImage, let tf = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tf), let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: dir + "/donut_\(i).png")) }
        }
    }
    #endif
}
/// 花火の札（座標の札のすぐ下）：打ち上げた所と、打ち上げからの角度 t（度と π）
struct HLFireLabel: View {
    @ObservedObject var live: HLLive
    var scale: CGFloat = 1
    var body: some View {
        if live.fire.count == 3 {
            VStack(alignment: .leading, spacing: 3 * scale) {
                Text(live.fire[0]).font(.system(size: 10.5 * scale, weight: .medium, design: .monospaced)).lineSpacing(2).foregroundStyle(Color(red: 1, green: 0.86, blue: 0.66))
                Text(live.fire[1]).font(.system(size: 17 * scale, weight: .bold, design: .monospaced)).foregroundStyle(Color(red: 1, green: 0.93, blue: 0.7))
                Text(live.fire[2]).font(.system(size: 10.5 * scale, weight: .medium)).foregroundStyle(Color(red: 1, green: 0.8, blue: 0.55))
            }
            .shadow(color: Color(red: 1, green: 0.6, blue: 0.2).opacity(0.6), radius: 3)
            .padding(.horizontal, 9).padding(.vertical, 6)
            .background(Color.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(red: 1, green: 0.7, blue: 0.35).opacity(0.4), lineWidth: 1))
            .padding(.top, live.coords.isEmpty ? 40 : 6).padding(.leading, 12).allowsHitTesting(false)
        }
    }
    #if os(macOS)
    /// 確かめの絵（--firetagpng <dir>）
    @MainActor static func png(_ dir: String) {
        let st = HyperLabState(); st.noSave = true; st.noSink = true; st.fireOn = true; st.fireMan = true
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        var ok = 0
        for (i, c) in [(0.0, false, false), (37.2, false, false), (90.0, false, false), (120.0, true, false), (180.0, false, false), (200.0, true, false), (270.0, false, false), (345.0, false, true)].enumerated() {
            st.fireP = c.1 ? simd_normalize(SIMD4<Double>(0.55, 0, 0.3, 0.75)) : SIMD4(0, 0, 0, 1); st.fireManDeg = c.0; st.poleEN = c.2
            guard let q = st.fireTagText() else { print("✗ 札なし"); continue }
            let live = HLLive(); live.fire = [q.place, q.angle, q.phase]; live.coords = i % 2 == 0 ? "S³  x +0.000  y +0.000  z +0.000  w +1.000\nアナ極から    0.0°   近い極 アナ極   0.0°   速さ 0.00 rad/s" : ""
            print(q.angle, "｜", q.phase, "｜", q.place.replacingOccurrences(of: "\n", with: " "))
            let r = ImageRenderer(content: VStack(alignment: .leading, spacing: 0) { HLCoordLabel(live: live); HLFireLabel(live: live) }.frame(width: 460, height: 190, alignment: .topLeading).background(Color(red: 0.05, green: 0.12, blue: 0.2)))
            r.scale = 2
            if let img = r.nsImage, let tf = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tf), let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: dir + "/tag\(i).png")); ok += 1 }
        }
        print("描いた \(ok)")
    }
    #endif
}
/// 色の配合の札（なめらか。右の画面の右下）：超球面の上では x² ＋ y² ＋ z² ＋ w² ＝ 1 なので、自分のいる所を「4 色の絵の具の割合（合計 100%）」として帯で出す。
///   ＋ はあざやか、− はくすんだ色（殻の色まぜと同じ式）。左の玉は、その場所の色（＝まわりのもやの色）
struct HLMixLabel: View {
    @ObservedObject var live: HLLive
    var scale: CGFloat = 1
    var body: some View {
        if live.mixShow {
            let p = live.mix, sq = [p.x * p.x, p.y * p.y, p.z * p.z, p.w * p.w], sum = max(1e-9, sq.reduce(0, +)), pc = HLLive.percents(sq), W = 210 * scale
            let me = HyperLabRenderer.smoothCol(p / sum.squareRoot()), meC = Color(red: Double(me.x), green: Double(me.y), blue: Double(me.z))
            VStack(alignment: .leading, spacing: 5 * scale) {
                HStack(spacing: 8 * scale) {
                    Circle().fill(meC).frame(width: 18 * scale, height: 18 * scale).overlay(Circle().stroke(Color.white.opacity(0.55), lineWidth: 1)).shadow(color: meC.opacity(0.9), radius: 6 * scale)
                    HStack(spacing: 0) { ForEach(0..<4, id: \.self) { i in Rectangle().fill(HLLive.mixCol(i, p[i] < 0)).frame(width: W * sq[i] / sum) } }
                        .frame(width: W, height: 11 * scale, alignment: .leading).clipShape(RoundedRectangle(cornerRadius: 3 * scale))
                }
                HStack(spacing: 9 * scale) {
                    ForEach(0..<4, id: \.self) { i in Text(String(format: "%@%@%3d%%", HyperLabRenderer.axisName[i], p[i] < 0 ? "−" : "+", pc[i])).foregroundStyle(HLLive.mixCol(i, p[i] < 0)) }
                }.font(.system(size: 10.5 * scale, weight: .semibold, design: .monospaced))
            }
            .padding(.horizontal, 9 * scale).padding(.vertical, 7 * scale)
            .background(Color.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.22), lineWidth: 1))
            .padding(10).allowsHitTesting(false)
        }
    }
}
/// 極の通過のテロップ：スマホで見ても読める大きさ（画面の高さの 3.6%）。座標の下に出す
struct HLPassLabel: View {
    @ObservedObject var live: HLLive
    var scale: CGFloat = 1
    var body: some View {
        GeometryReader { g in
            if live.passA > 0.01 {
                let c = Color(red: Double(live.passCol.x), green: Double(live.passCol.y), blue: Double(live.passCol.z)), u = g.size.height / 1080, tc = PassCaption.textCol(live.passCol)
                Text(live.pass).font(PassCaption.fontName.map { .custom($0, size: g.size.height * 0.036) } ?? .system(size: g.size.height * 0.036, weight: .semibold)).foregroundStyle(Color(red: Double(tc.x), green: Double(tc.y), blue: Double(tc.z))).shadow(color: c.opacity(0.8), radius: 8 * u)
                    .padding(.horizontal, 16 * u).padding(.vertical, 8 * u)
                    .background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 9 * u))
                    .background(c.opacity(0.14), in: RoundedRectangle(cornerRadius: 9 * u))   // 枠の中に、薄い同系色
                    .overlay(RoundedRectangle(cornerRadius: 9 * u).stroke(c.opacity(0.9), lineWidth: max(1, 2 * u))).hlUI()
                    .padding(.top, (live.coords.isEmpty ? 40 : 100) * scale + (live.fire.isEmpty ? 0 : CGFloat(92 + 14 * live.fire[2].filter { $0 == "\n" }.count) * scale)).padding(.leading, 12 * scale)
                    .opacity(live.passA).animation(.linear(duration: 0.1), value: live.passA)
            }
        }.allowsHitTesting(false)
    }
}
/// 赤玉・紫玉の解説のテロップ：上の地図の下に。玉へ近づいた時だけ（大きさは地図の幅の 4.2%）
struct HLNoteLabel: View {
    static let text = "赤と紫は正反対の点\n奥行きをつぶした地図では重なる"
    @ObservedObject var live: HLLive
    var body: some View {
        GeometryReader { g in
            if live.noteA > 0.01 {
                let u = g.size.width / 620, sz = g.size.width * 0.042
                Text(Self.text).font(PassCaption.fontName.map { .custom($0, size: sz) } ?? .system(size: sz, weight: .semibold))
                    .foregroundStyle(Color(red: 0.93, green: 0.9, blue: 1)).lineSpacing(3 * u)
                    .padding(.horizontal, 12 * u).padding(.vertical, 7 * u)
                    .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8 * u)).hlUI()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(8 * u)
                    .opacity(live.noteA).animation(.linear(duration: 0.1), value: live.noteA)
            }
        }.allowsHitTesting(false)
    }
}
/// 極をいちばん近くで通った瞬間を見つける（テロップとチャイムで同じ。そばを通り過ぎ始めた時。何周目でも、何度通っても。はじめから極にいる時は数えない）
struct PolePass {
    private var inside = -1, best = -2.0, armed = false, first = true
    mutating func update(_ p: SIMD4<Double>) -> Int? {
        var bk = 0, bd = -2.0
        for (k, m) in FIXED.enumerated() { let d = simd_dot(p, m.c); if d > bd { bd = d; bk = k } }
        defer { first = false }
        if bd > 0.975 {
            if inside != bk { inside = bk; best = bd; armed = !first; return nil }
            if bd > best { best = bd } else if armed && bd < best - 1e-7 { armed = false; return bk }
        } else if bd < 0.9 { inside = -1; armed = false }
        else if armed { armed = false; return inside >= 0 ? inside : nil }           // とても速くて、近づく間に遠ざかった時
        return nil
    }
}
/// 極の通過のテロップの動き：極のそばに入ったら、3 秒ほど出す（画面と書き出しで同じ動き）
struct PassCaption {
    private var pass = PolePass(), shown = 0, t0 = -99.0
    /// 字幕のような丸文字：筑紫 A 丸ゴシック。ない時（iPad など）はヒラギノ丸ゴシック、それもなければ太字のシステム文字
    /// 文字の色：極の色を白へ寄せた、けばけばしくない同系色
    static func textCol(_ c: SIMD3<Float>) -> SIMD3<Float> { c * 0.38 + SIMD3<Float>(repeating: 0.62) }
    static let fontName: String? = ["TsukuARdGothic-Bold", "HiraMaruProN-W4"].first { HUDFont(name: $0, size: 12) != nil }
    mutating func update(_ p: SIMD4<Double>, _ t: Double, r: Double = 1) -> (text: String, col: SIMD3<Float>, a: Double) {   // r：今いる R の世界（R0.2 などを添える）
        if t < t0 { t0 = -99; pass = PolePass() }
        if let k = pass.update(p) { shown = k; t0 = t }
        let e = t - t0, m = FIXED[shown], en = MapRenderer.poleNameEN(m), a = min(1, max(0, e / 0.2)) * (1 - max(0, min(1, (e - 2.6) / 0.5)))
        let wt = MapRenderer.worldTag(r)
        return ("\(en == "Zenith" || en == "Nadir" ? en : en + " Pole")（\(MapRenderer.poleName(m))）\(wt.isEmpty ? "" : wt + " ")通過", MapRenderer.poleDotCol(shown), a)
    }
}
/// 左下の向きの札（4D の回転の角度）。項目を押すと、その上に線のつまみの帯が出る：線をドラッグ・数字を左右にドラッグ・数字をクリックして手入力・矢印キー。
///   面の字と数字は軸の色（W-X は全部 x の赤、W-Y は y の緑、W-Z は z の青。面内 X-Y だけ 字は X 赤・Y 緑で、数字は白）
/// 設定の「4D の向き」の 1 本（k：0 W-X・1 W-Y・2 W-Z）。自動回転の間も 毎コマ今の角度を映す（左下の札と同じ live.ang から読む）
///   つまみを動かした直後の少しの間は、手で置いた値を見せる（つまみが指の下から逃げないように）
struct HLLiveAngleSlider: View {
    let st: HyperLabState
    @ObservedObject var live: HLLive
    let k: Int
    let name: String
    @State private var held: (v: Double, t: TimeInterval)? = nil
    private func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }
    private func get() -> Double {
        if let h = held, now() - h.t < 0.3 { return h.v }
        let v: Double = live.ang.count == 6 ? live.ang[k] : (k == 0 ? st.wxDeg : k == 1 ? st.wyDeg : st.wzDeg)
        return HLAnglesLabel.wrap(v)
    }
    private func set(_ v: Double) {
        switch k { case 0: st.wxDeg = v; case 1: st.wyDeg = v; default: st.wzDeg = v }
        st.bump()
        held = (v, now())
        if live.ang.count == 6 { live.ang[k] = v }
    }
    var body: some View {
        HLSlider(name: name, value: Binding(get: { get() }, set: { set($0) }), lo: -180, hi: 180, fmt: "%+.0f°", tint: HLSlider.axisColor(k))
            .onAppear { live.angPanel += 1 }
            .onDisappear { live.angPanel = max(0, live.angPanel - 1) }
    }
}
struct HLAnglesLabel: View {
    let st: HyperLabState
    @ObservedObject var live: HLLive
    @State private var open: Int? = nil
    static let items: [(name: String, plane: String, axis: Int?)] = [("左右", "W-X", 0), ("前後", "W-Y", 1), ("", "W-Z", 2), ("面内", "X-Y", nil), ("3D たて", "Y-Z", nil), ("3D よこ", "X-Z", nil)]   // 上の段：w を使う 3 つ。下の段：w を使わない 3 つ（Y-Z・X-Z は 3D のカメラ）
    static func tint(_ k: Int) -> Color { items[k].axis.map { HLSlider.axisColor($0) } ?? Color(white: 0.92) }
    /// −180〜180 にそろえる（自動の回転でたまった分を落とす）
    static func wrap(_ v: Double) -> Double { v.remainder(dividingBy: 360) }
    private func val(_ k: Int) -> Double { live.ang.count == 6 ? live.ang[k] : 0 }
    private func set(_ k: Int, _ v: Double) {
        switch k {
        case 0: st.wxDeg = v; case 1: st.wyDeg = v; case 2: st.wzDeg = v; case 3: st.yaw = v * .pi / 180
        case 4: st.viewPitch = v * .pi / 180                                 // 3D のカメラの縦（つまみは 頭の上をこえて 1 周できる。手のドラッグは ±86° まで）
        default: st.viewYaw = v * .pi / 180
        }
        st.bump()
        if live.ang.count == 6 { live.ang[k] = v }
    }
    private func item(_ k: Int) -> Text {
        let it = Self.items[k]
        var t = Text("")                                                   // 札は面の字と角度だけ（左右・前後などの名前は 帯の題に）
        for ch in it.plane where ch != "-" {                               // 札は「WX」：字ごとの色が区切りになるので「-」は書かない（角度のマイナスと まぎれない）
            let i = "XYZW".firstIndex(of: ch).map { "XYZW".distance(from: "XYZW".startIndex, to: $0) }
            let own: Color = i.map { HLSlider.axisColor($0) } ?? Color.white.opacity(0.55)
            // 字は その軸の色（W は紫）。角度の数字と ▶ は、W の面なら相手の軸の色
            t = t + Text(String(ch)).foregroundColor(own).bold()
        }
        t = t + Text(" ")
        return t + Text(String(format: "%+.0f°", val(k))).foregroundColor(Self.tint(k)) + Text(spinning(k) ? " ▶" : "").foregroundColor(Self.tint(k))
    }
    private func spinning(_ k: Int) -> Bool { live.contMask & (1 << k) != 0 }
    private func setSpin(_ k: Int, _ on: Bool) {
        st.contSet(k, on); st.bump()
        live.contMask = on ? live.contMask | (1 << k) : live.contMask & ~(1 << k)
    }
    private func speed(_ k: Int) -> Double { live.contV.count == 6 ? live.contV[k] : 0 }
    private func setSpeed(_ k: Int, _ v: Double) {
        st.setContSpeed(k, v); st.bump()
        if live.contV.count == 6 { live.contV[k] = v }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let k = open {
                let it = Self.items[k]
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .center, spacing: 8) {
                        HLSlider(name: (it.name.isEmpty ? "" : it.name + " ") + it.plane.replacingOccurrences(of: "-", with: ""), value: Binding(get: { Self.wrap(val(k)) }, set: { set(k, $0) }),
                                 lo: -180, hi: 180, fmt: "%+.0f°", tint: Self.tint(k), numTint: Self.tint(k))
                            .frame(width: 300)
                        Button { set(k, 0) } label: { Text("0°").font(.caption2) }.buttonStyle(.plain).foregroundStyle(.secondary).help("0° に戻す")
                        Button { withAnimation(.easeInOut(duration: 0.18)) { open = nil } } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary).help("つまみを閉じる")
                    }
                    // 連続回転：この面を回し続ける・止める、と速さ
                    HStack(alignment: .center, spacing: 10) {
                        Button { setSpin(k, !spinning(k)) } label: {
                            Text(spinning(k) ? "■ 止める" : "▶ 回し続ける").font(.caption).foregroundStyle(Self.tint(k))
                                .frame(width: 92).padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 5).fill(Self.tint(k).opacity(spinning(k) ? 0.2 : 0.0001)))
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Self.tint(k).opacity(0.6), lineWidth: 1))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .help("この面を延々と回し続ける（連続回転）。もう一度押すと止まる。ほかの面も、それぞれの帯から入れられる。4D 回転・2 重回転・自分を追う（xyzw）とは同時に使えない")
                        HLSlider(name: "速さ", value: Binding(get: { speed(k) }, set: { setSpeed(k, $0) }),
                                 lo: -60, hi: 60, fmt: "%+.0f°/秒", tint: Self.tint(k), numTint: Self.tint(k))
                            .frame(width: 198)
                            .help("回し続ける速さ（度／秒）。マイナスは逆回り、0 で止まる")
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Self.tint(k).opacity(0.45), lineWidth: 1))
                .transition(.opacity.combined(with: .offset(y: 8)))
                .id(k)
            }
            // 2 段：上は w を使う面（W-X・W-Y・W-Z）、下は使わない面（X-Y・Y-Z・X-Z）
            VStack(alignment: .leading, spacing: 1) { ForEach(0..<2, id: \.self) { row in HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { col in
                    let k: Int = row * 3 + col
                    item(k).font(.system(size: 10, design: .monospaced))
                        .frame(minWidth: 74, alignment: .leading)
                        .padding(.horizontal, 4).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(open == k ? 0.16 : 0.0001)))
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(.easeInOut(duration: 0.18)) { open = open == k ? nil : k } }
                        .help("押すと、つまみの帯が出る（線をドラッグ・数字を左右にドラッグ・数字をクリックして手入力・矢印キー）。もう一度押すと消える。上の段は w を使う 4D の回転、下の段は w を使わない回転（Y-Z・X-Z は 3D のカメラ：右の超球をドラッグして回すのと同じ）")
                }
            } } }
            .padding(.horizontal, 3).padding(.vertical, 4)
            .background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        }
        .onChange(of: open) { _, o in live.angOpen = o != nil }
        .onDisappear { live.angOpen = false }
    }
}
struct HLDiveOverlay: View {
    @ObservedObject var live: HLLive
    var body: some View { if live.fade > 0 { WalkScenePane(big: true).opacity(live.fade).allowsHitTesting(false) } }
}
struct HLHandoffNote: View {
    @ObservedObject var live: HLLive
    var body: some View {
        if live.fade > 0.99 {
            Text("景色は右の大きな画面へ（ダイブ中）").font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black.opacity(0.6)).allowsHitTesting(false)
        }
    }
}
struct HLStatsLabel: View {
    @ObservedObject var stats: HLStats
    var body: some View { Text(stats.text).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true) }   // 2 行（決まった幅に収まるよう、GPU から下の行へ）
}
/// パネルの 1 行：左に小さな見出し、右に関係のあるスイッチを横に並べる（はみ出したら次の行へ）
struct HLRow<C: View>: View {
    let title: String
    @ViewBuilder let content: () -> C
    @Environment(\.hlPanelW) private var pw
    @Environment(\.hlVertical) private var vert
    var body: some View {
        if vert {                                                     // 右の縦のパネル：たためるカードに、上から 1 つずつ
            HLCard(title: title) { VStack(alignment: .leading, spacing: 9) { content() } }
        } else {
        HStack(alignment: .top, spacing: 8) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Color(red: 0.55, green: 0.75, blue: 1))
                .frame(width: 66, alignment: .leading).padding(.top, 3)
            HLFlow(spacing: 10, maxW: max(240, pw - 28 - 74)) { content() }
        }
        }
    }
}

// MARK: - S² のダイブ
/// S² のダイブのカメラ（コマをまたいで覚える）：なめらかにした今いる所 q・進む向き h、手で回した分
final class HLS2Cam {
    var q = SIMD3<Double>(0, 1, 0), h = SIMD3<Double>(1, 0, 0), last = 0.0, ready = false
    var dragYaw = 0.0, dragPitch = 0.0, dragT = 0.0, dragging = false
    var mir = 1.0, mirOn = false                                       // ダイブ画面と左右をそろえる鏡（1 そのまま・−1 反転。めくる途中は間）
    /// 星（向きだけ。決まった並び）
    let stars: [(SIMD3<Double>, Double)] = {
        var out: [(SIMD3<Double>, Double)] = []
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) }
        for _ in 0..<260 {
            let z = rnd() * 2 - 1, a = rnd() * 2 * .pi, r = (1 - z * z).squareRoot()
            out.append((SIMD3(r * cos(a), z, r * sin(a)), 0.25 + 0.75 * rnd() * rnd()))
        }
        return out
    }()
}
/// S² のダイブ：S³ の自分を、z を捨てた球面 S² の上へ写して、すぐ上から追いかける（アナロジー球のリングの上をすべる）。
///   写し方：緯度は w のまま（アナ極からの角度。いる球殻がそのまま緯度の円）、経度は x・y の向き（atan2(y, x)）。
///   z の極のそばでは x・y がどちらも 0 に近いので、経度が速く回る（z を捨てたことのゆがみ）
struct HLS2Dive: View {
    @ObservedObject var st: HyperLabState
    @State private var cam = HLS2Cam()
    @State private var lastDrag = CGSize.zero
    /// S³ の点 → S² の点（上が w。x が右、y が奥）
    static func s2(_ p: SIMD4<Double>) -> SIMD3<Double> {
        let l = max(1e-9, simd_length(p)), w = max(-1, min(1, p.w / l)), rho = (1 - w * w).squareRoot()
        let lam = atan2(p.y, p.x)
        return SIMD3(rho * cos(lam), w, -rho * sin(lam))
    }
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            TimelineView(.animation) { tl in
                Canvas { gc, size in Self.paint(&gc, size, tl.date.timeIntervalSinceReferenceDate, st: st, cam: cam, walk: HyperLabState.walkSource?()) }
            }
            .gesture(DragGesture(minimumDistance: 1).onChanged { g in
                let d = CGSize(width: g.translation.width - lastDrag.width, height: g.translation.height - lastDrag.height); lastDrag = g.translation
                cam.dragging = true
                cam.dragYaw = max(-2.5, min(2.5, cam.dragYaw - Double(d.width) * 0.008))
                cam.dragPitch = max(-0.6, min(1.2, cam.dragPitch - Double(d.height) * 0.006))
            }.onEnded { _ in lastDrag = .zero; cam.dragging = false; cam.dragT = CACurrentMediaTime() })
            HStack(spacing: 6) {
                Toggle("住人の地図", isOn: $st.s2Flat).toggleStyle(.button).controlSize(.mini).font(.system(size: 10.5))
                    .help("2 次元の住人の地図：自分を真ん中・見る向きを上にして、まわりを本当の距離と向きのまま平らに広げる（ふちは対せき点）。下の帯は住人の目に映るもの（まわり 360° の 1 本の線）")
                if !st.s2Flat {
                    Text("寄り").font(.system(size: 10.5)).foregroundStyle(.secondary)
                    Slider(value: $st.s2Near, in: 0...2).frame(width: 130).controlSize(.mini)
                        .help("0：外から球ぜんぶ。1：球面すれすれを追いかける。1〜2：地面へ下りて、最後は 2 次元の住人の目（見えるのは地平線の 1 本の線だけ）")
                    if st.s2Near > 1.02 { Text(st.s2Near > 1.55 ? "住人の目" : "地面へ").font(.system(size: 10.5)).foregroundStyle(.secondary) }
                }
                Toggle("カメラと連動", isOn: $st.s2Link).toggleStyle(.button).controlSize(.mini).font(.system(size: 10.5))
                    .help("S² のカメラの左右の向きを、ダイブ画面のカメラの見る向きに合わせる（見る向きを S² へ写す。z の向きを見ている時は、進む向き）")
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 6)).padding(8)
            .help("0：外から球ぜんぶを見る。1：球面すれすれを追いかける（2 次元の球面の上をすべる）。ドラッグで回り込む（離すと戻る）")
        }
        .background(Color(red: 3 / 255, green: 6 / 255, blue: 14 / 255))
        .clipped()
    }
    /// 緯度の円：アナロジー球のリングと同じ数・緯度・色（北はアナ極から赤→水色、南は紫→青）
    static func ringList(_ st: HyperLabState) -> [(y: Double, rho: Double, col: SIMD3<Float>)] {
        let n = max(2, st.layers), minT = HyperLabRenderer.MIN_THETA
        var rings: [(y: Double, rho: Double, col: SIMD3<Float>)] = []
        for south in [false, true] {
            for i in 0..<n {
                if south && i == n - 1 { continue }
                if !st.shellShown(i, south, n) { continue }          // 「えらんだ球層だけ」
                let th = minT + Double(i) / Double(n - 1) * (Double.pi / 2 - minT)
                rings.append(((south ? -1 : 1) * cos(th), sin(th), HyperLabRenderer.layerColor(i, n, south)))
            }
        }
        return rings
    }
    /// 住人の地図：2 次元の住人が持つ地図。自分を真ん中・見る向きを上にして、まわりを本当の距離と向きのまま平らに広げる（正距方位図法）。
    ///   ふち（180° 先）は、ぜんぶ自分の対せき点（そのそばのものは、ふちにそって大きく広がる＝ダイブの回り込みと同じ）。
    ///   下の帯は、住人の目に映るもの：まわり 360° へ光をまっすぐ（大円にそって）飛ばして、最初に当たった緯度の円の色。
    ///   円をかすめて見る所は、線の中を長く通るので明るい。遠いほど暗い
    /// 住人の目：今いる所 q から向き dir（q に接する長さ 1）へ光を大円にそって飛ばして、最初に当たった緯度の円までの角度・色・明るさ。
    ///   円をかすめて見る所は、線の中を長く通るので明るい。遠いほど暗い
    static func rayHit(q: SIMD3<Double>, dir: SIMD3<Double>, rings: [(y: Double, rho: Double, col: SIMD3<Float>)]) -> (Double, SIMD3<Float>, Double)? {
        let amp = (q.y * q.y + dir.y * dir.y).squareRoot()
        guard amp > 1e-9 else { return nil }
        let del = atan2(dir.y, q.y)
        var best = 1e9, bc = SIMD3<Float>(0, 0, 0)
        for rg in rings {
            let cc = rg.y / amp; guard abs(cc) <= 1 else { continue }
            let ac = acos(cc)
            for s0 in [del + ac, del - ac] {
                var sv = s0.truncatingRemainder(dividingBy: 2 * .pi); if sv < 0 { sv += 2 * .pi }
                if sv < 1e-3 { sv += 2 * .pi }
                if sv < best { best = sv; bc = rg.col }
            }
        }
        guard best < 1e8 else { return nil }
        let p: SIMD3<Double> = q * cos(best) + dir * sin(best)
        let tv: SIMD3<Double> = dir * cos(best) - q * sin(best)
        var east = simd_cross(SIMD3<Double>(0, 1, 0), p); let el = simd_length(east)
        var sinI = 1.0
        if el > 1e-6 { east /= el; let ci = abs(simd_dot(tv, east)); sinI = max(0, 1 - ci * ci).squareRoot() }
        let graze = min(3, 1 / max(sinI, 0.33))
        let fog = exp(-best * 0.45)
        return (best, bc, min(1, (0.3 + 0.25 * graze) * (0.3 + 0.7 * fog)))
    }
    /// 住人の目（ガラスの円）：円を半透明として、光の通り道（1 周まで）に重なる円の色を手前から重ねる。奥の円も透けて見える。
    ///   円 1 本の濃さは、かすめるほど濃く、遠いほど暗い。返すのは重ねた色（黒の上に足す）
    static func rayGlass(q: SIMD3<Double>, dir: SIMD3<Double>, rings: [(y: Double, rho: Double, col: SIMD3<Float>)]) -> SIMD3<Double> {
        let amp = (q.y * q.y + dir.y * dir.y).squareRoot()
        guard amp > 1e-9 else { return SIMD3<Double>(0, 0, 0) }
        let del = atan2(dir.y, q.y)
        var hits: [(Double, SIMD3<Float>)] = []
        for rg in rings {
            let cc = rg.y / amp; guard abs(cc) <= 1 else { continue }
            let ac = acos(cc)
            for s0 in [del + ac, del - ac] {
                var sv = s0.truncatingRemainder(dividingBy: 2 * .pi); if sv < 0 { sv += 2 * .pi }
                if sv < 1e-3 { sv += 2 * .pi }
                hits.append((sv, rg.col))
            }
        }
        hits.sort { $0.0 < $1.0 }
        var col = SIMD3<Double>(0, 0, 0), tr = 1.0
        for (sv, c) in hits {
            let p: SIMD3<Double> = q * cos(sv) + dir * sin(sv)
            let tv: SIMD3<Double> = dir * cos(sv) - q * sin(sv)
            var east = simd_cross(SIMD3<Double>(0, 1, 0), p); let el = simd_length(east)
            var sinI = 1.0
            if el > 1e-6 { east /= el; let ci = abs(simd_dot(tv, east)); sinI = max(0, 1 - ci * ci).squareRoot() }
            let graze = min(3, 1 / max(sinI, 0.33))
            let op = min(0.85, 0.42 * graze)
            let c3 = SIMD3<Double>(Double(c.x), Double(c.y), Double(c.z))
            col += c3 * (tr * op * (0.35 + 0.65 * exp(-sv * 0.4)) * 1.5)
            tr *= 1 - op
            if tr < 0.03 { break }
        }
        return col
    }
    static func paintFlat(_ gc: inout GraphicsContext, W: Double, H: Double, st: HyperLabState, q: SIMD3<Double>, hd: SIMD3<Double>, wk: HyperLabState.Walk, mir: Double = 1) {
        let rgt = simd_normalize(simd_cross(hd, q)) * mir                  // mir −1：ダイブ画面と左右をそろえる鏡
        let en = st.poleEN
        let stripH = 18.0, stripY = H - 74.0
        let cx = W / 2, cy = (stripY - 24) / 2 + 6
        let R = max(20, min(W / 2 - 18, cy - 16))
        let sc = R / Double.pi
        func mapPt(_ p: SIMD3<Double>) -> CGPoint? {
            let c = max(-1, min(1, simd_dot(p, q))), d = acos(c)
            var t: SIMD3<Double> = p - q * c; let l = simd_length(t)
            if l < 1e-9 { return d < 1 ? CGPoint(x: cx, y: cy) : nil }   // 対せき点そのものは向きが決まらない
            t /= l
            return CGPoint(x: cx + d * simd_dot(t, rgt) * sc, y: cy - d * simd_dot(t, hd) * sc)
        }
        func dirAngle(_ p: SIMD3<Double>) -> (Double, Double)? {
            let c = max(-1, min(1, simd_dot(p, q))), d = acos(c)
            let t: SIMD3<Double> = p - q * c
            guard simd_length(t) > 1e-6 else { return nil }
            return (atan2(simd_dot(t, rgt), simd_dot(t, hd)), d)
        }
        // 円盤（地面）・90° の円・ふち
        let disc = Path(ellipseIn: CGRect(x: cx - R, y: cy - R, width: R * 2, height: R * 2))
        gc.fill(disc, with: .radialGradient(Gradient(colors: [Color(red: 0.07, green: 0.11, blue: 0.22), Color(red: 0.03, green: 0.05, blue: 0.11)]), center: CGPoint(x: cx, y: cy), startRadius: 0, endRadius: CGFloat(R)))
        gc.stroke(Path(ellipseIn: CGRect(x: cx - R / 2, y: cy - R / 2, width: R, height: R)), with: .color(Color.white.opacity(0.10)), style: StrokeStyle(lineWidth: 1, dash: [3, 5]))
        gc.stroke(disc, with: .color(Color(red: 1, green: 0.75, blue: 0.45).opacity(0.55)), style: StrokeStyle(lineWidth: 1.2, dash: [6, 5]))
        gc.draw(Text(en ? "rim = antipode (180°)" : "ふち＝対せき点（180° 先）").font(.system(size: 10)).foregroundColor(Color(red: 1, green: 0.78, blue: 0.5).opacity(0.8)), at: CGPoint(x: cx, y: cy - R - 8))
        gc.draw(Text("90°").font(.system(size: 9)).foregroundColor(Color.white.opacity(0.3)), at: CGPoint(x: cx + R / 2 * 0.71 + 10, y: cy - R / 2 * 0.71))
        // 緯度の円（ふちをまたぐ所＝対せき点のそばは切る）
        let rings = Self.ringList(st)
        let jump = R * 0.35
        for rg in rings {
            let col = Color(red: Double(rg.col.x), green: Double(rg.col.y), blue: Double(rg.col.z))
            var path = Path(); var prev: CGPoint? = nil
            for j in 0...480 {
                let a = Double(j) / 480 * 2 * .pi
                guard let pt = mapPt(SIMD3(rg.rho * cos(a), rg.y, -rg.rho * sin(a))) else { prev = nil; continue }
                if let pv = prev, hypot(pt.x - pv.x, pt.y - pv.y) < jump { path.addLine(to: pt) } else { path.move(to: pt) }
                prev = pt
            }
            gc.stroke(path, with: .color(col.opacity(0.22)), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            gc.stroke(path, with: .color(col.opacity(0.95)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
        // 歩いた跡
        var tr = wk.trail
        if tr.count > 1600 { tr = Array(tr.suffix(1600)) }
        tr.append(wk.pos)
        let tq = tr.map { Self.s2($0) }
        var tp = Path(); var tprev: CGPoint? = nil
        for i in 0..<tq.count {
            guard let pt = mapPt(tq[i]) else { tprev = nil; continue }
            if i > 0, let pv = tprev, simd_distance(tq[i - 1], tq[i]) < 0.25, hypot(pt.x - pv.x, pt.y - pv.y) < jump { tp.addLine(to: pt) } else { tp.move(to: pt) }
            tprev = pt
        }
        gc.stroke(tp, with: .color(Color(red: 0.4, green: 0.85, blue: 1).opacity(0.25)), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        gc.stroke(tp, with: .color(Color(red: 0.85, green: 0.97, blue: 1).opacity(0.9)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
        // 極
        let poleList: [(Int, SIMD3<Double>)] = [(0, SIMD3(0, 1, 0)), (1, SIMD3(0, -1, 0)), (2, SIMD3(1, 0, 0)), (3, SIMD3(-1, 0, 0)), (4, SIMD3(0, 0, -1)), (5, SIMD3(0, 0, 1))]
        func poleCol(_ kk: Int) -> Color { let cc = MapRenderer.poleDotCol(kk); return Color(red: Double(cc.x), green: Double(cc.y), blue: Double(cc.z)) }
        func poleNm(_ kk: Int) -> String { let nm0 = MapRenderer.poleName(FIXED[kk]); return en ? MapRenderer.poleNameToEN(nm0) : nm0 }
        for (kk, p3) in poleList {
            guard let pt = mapPt(p3) else { continue }
            let col = poleCol(kk)
            gc.fill(Path(ellipseIn: CGRect(x: pt.x - 9, y: pt.y - 9, width: 18, height: 18)), with: .color(col.opacity(0.18)))
            gc.fill(Path(ellipseIn: CGRect(x: pt.x - 4.5, y: pt.y - 4.5, width: 9, height: 9)), with: .color(col.opacity(0.95)))
            gc.draw(Text(poleNm(kk)).font(.system(size: 11, weight: .semibold)).foregroundColor(col.opacity(0.9)), at: CGPoint(x: pt.x, y: pt.y - 14))
        }
        // 自分（真ん中）と見る向き（上）
        var ar = Path(); ar.move(to: CGPoint(x: cx, y: cy - 8)); ar.addLine(to: CGPoint(x: cx, y: cy - 26))
        gc.stroke(ar, with: .color(Color.white.opacity(0.85)), lineWidth: 1.5)
        var ah = Path(); ah.move(to: CGPoint(x: cx - 5, y: cy - 21)); ah.addLine(to: CGPoint(x: cx, y: cy - 29)); ah.addLine(to: CGPoint(x: cx + 5, y: cy - 21))
        gc.stroke(ah, with: .color(Color.white.opacity(0.85)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        gc.fill(Path(ellipseIn: CGRect(x: cx - 15, y: cy - 15, width: 30, height: 30)), with: .radialGradient(Gradient(colors: [Color.white.opacity(0.5), Color(red: 0.4, green: 0.85, blue: 1).opacity(0)]), center: CGPoint(x: cx, y: cy), startRadius: 0, endRadius: 15))
        gc.fill(Path(ellipseIn: CGRect(x: cx - 4.5, y: cy - 4.5, width: 9, height: 9)), with: .color(.white))
        // 目に映るもの：まわり 360° の 1 本の線（まん中が前、両はしが後ろ）
        let x0 = 24.0, sw = W - 48
        gc.fill(Path(CGRect(x: x0, y: stripY, width: sw, height: stripH)), with: .color(Color(red: 0.02, green: 0.03, blue: 0.06)))
        let N = max(90, min(900, Int(sw)))
        for i in 0..<N {
            let phi = -Double.pi + (Double(i) + 0.5) / Double(N) * 2 * .pi
            let dir: SIMD3<Double> = hd * cos(phi) + rgt * sin(phi)
            guard let hit = Self.rayHit(q: q, dir: dir, rings: rings) else { continue }
            let bc = hit.1, a = hit.2
            let xx = x0 + Double(i) / Double(N) * sw
            gc.fill(Path(CGRect(x: xx, y: stripY, width: sw / Double(N) + 0.6, height: stripH)), with: .color(Color(red: Double(bc.x), green: Double(bc.y), blue: Double(bc.z)).opacity(a)))
        }
        gc.stroke(Path(CGRect(x: x0, y: stripY, width: sw, height: stripH)), with: .color(Color.white.opacity(0.25)), lineWidth: 0.8)
        // 極の向き（帯の上に小さな三角）と、前・後ろの印
        // 同じ向きの極は名前を上へ積む（重ならないように）。はしの名前は帯の内側へ寄せる
        var ticks: [(Double, Int)] = []
        for (kk, p3) in poleList {
            guard let pa = dirAngle(p3), pa.1 > 0.03, pa.1 < Double.pi - 0.03 else { continue }
            ticks.append((x0 + (pa.0 + Double.pi) / (2 * Double.pi) * sw, kk))
        }
        ticks.sort { $0.0 < $1.0 }
        var placed: [Double] = []
        for (xx, kk) in ticks {
            let col = poleCol(kk)
            var tri = Path(); tri.move(to: CGPoint(x: xx - 4, y: stripY - 9)); tri.addLine(to: CGPoint(x: xx + 4, y: stripY - 9)); tri.addLine(to: CGPoint(x: xx, y: stripY - 2)); tri.closeSubpath()
            gc.fill(tri, with: .color(col.opacity(0.9)))
            let lx = max(x0 + 16, min(x0 + sw - 16, xx))
            let lvl = placed.filter { abs($0 - lx) < 30 }.count
            placed.append(lx)
            gc.draw(Text(poleNm(kk)).font(.system(size: 9.5, weight: .semibold)).foregroundColor(col.opacity(0.85)), at: CGPoint(x: lx, y: stripY - 17 - Double(lvl) * 11))
        }
        let mk = Color.white.opacity(0.55)
        gc.draw(Text(en ? "front" : "前").font(.system(size: 9.5)).foregroundColor(mk), at: CGPoint(x: x0 + sw / 2, y: stripY + stripH + 8))
        gc.draw(Text(en ? "back" : "後ろ").font(.system(size: 9.5)).foregroundColor(mk), at: CGPoint(x: x0 + 10, y: stripY + stripH + 8))
        gc.draw(Text(en ? "back" : "後ろ").font(.system(size: 9.5)).foregroundColor(mk), at: CGPoint(x: x0 + sw - 10, y: stripY + stripH + 8))
        gc.draw(Text(en ? "what the resident sees: one line (360°)" : "住人の目に映るもの：1 本の線（まわり 360°）").font(.system(size: 10)).foregroundColor(Color.white.opacity(0.6)), at: CGPoint(x: x0 + sw * 0.75, y: stripY + stripH + 8))
        // z の極のそば
        let xy = (wk.pos.x * wk.pos.x + wk.pos.y * wk.pos.y).squareRoot(), zz = abs(wk.pos.z)
        if zz > 0.85 && xy < 0.5 {
            gc.draw(Text(en ? "near the z pole: longitude spins fast" : "z の極のそば：経度が速く回る（z を捨てたゆがみ）").font(.system(size: 10.5)).foregroundColor(Color(red: 1, green: 0.8, blue: 0.5).opacity(0.85)), at: CGPoint(x: W / 2, y: 14))
        }
    }
    static func paint(_ gc: inout GraphicsContext, _ size: CGSize, _ now: Double, st: HyperLabState, cam: HLS2Cam, walk: HyperLabState.Walk?) {
        let W = Double(size.width), H = Double(size.height)
        guard W > 4, H > 4 else { return }
        guard let wk = walk else {
            gc.draw(Text("さんぽが動いていません").font(.system(size: 12)).foregroundColor(.secondary), at: CGPoint(x: W / 2, y: H / 2)); return
        }
        let c = cam
        let dt = c.ready ? max(0, min(0.1, now - c.last)) : 1; c.last = now
        // 今いる所と進む向き（S² の上）
        let q = Self.s2(wk.pos)
        var hRaw = SIMD3<Double>(0, 0, 0)
        func headOf(_ v: SIMD4<Double>) -> SIMD3<Double> { let qa = Self.s2(wk.pos + v * 0.02), d = qa - q; return d - q * simd_dot(d, q) }
        if simd_length(wk.fwd) > 1e-9 { hRaw = headOf(wk.fwd) }
        // ダイブ画面のカメラと連動（左右の向きだけ）：カメラの見る向きを S² へ写した向き。z の向き（捨てた軸）を見ている時は向きが決まらないので、進む向きのまま
        if st.s2Link, let lk = HyperLabState.diveLook4 { let hl = headOf(lk); if simd_length(hl) > 0.004 { hRaw = hl } }
        if !c.ready { c.q = q; if simd_length(hRaw) > 1e-9 { c.h = simd_normalize(hRaw) }; c.ready = true }
        c.q = simd_normalize(c.q + (q - c.q) * (1 - exp(-dt * 9)))
        if simd_length(hRaw) > 1e-9 { c.h += (simd_normalize(hRaw) - c.h) * (1 - exp(-dt * 2.2)) }
        var hh = c.h - c.q * simd_dot(c.h, c.q)
        if simd_length(hh) < 1e-6 { hh = simd_cross(c.q, abs(c.q.y) < 0.9 ? SIMD3<Double>(0, 1, 0) : SIMD3<Double>(1, 0, 0)) }
        c.h = simd_normalize(hh)
        // 手で回した分：離して 1 秒たったら、ゆっくり戻す
        if !c.dragging && CACurrentMediaTime() - c.dragT > 1 {
            let k = 1 - exp(-dt * 1.4); c.dragYaw -= c.dragYaw * k; c.dragPitch -= c.dragPitch * k
        }
        let up0 = c.q, side0 = simd_cross(c.h, up0)
        let hd: SIMD3<Double> = c.h * cos(c.dragYaw) + side0 * sin(c.dragYaw)
        // ダイブ画面と左右をそろえる：ダイブの右を S² へ写した向きが S² の画面の右と逆なら、S² の右を反転（カードのようにめくる。のりしろつき）。
        //   z を捨てた写し方では、S³ の右が S² の右になるか左になるかが場所で変わるので
        func updMirror(_ refR: SIMD3<Double>) {
            var on = c.mirOn
            if let fr = HyperLabState.diveFrame4 {
                let rr = headOf(fr.r), l = simd_length(rr)
                let rt: SIMD3<Double> = refR - up0 * simd_dot(refR, up0), lt = simd_length(rt)
                if l > 0.004 && lt > 1e-6 { let s = simd_dot(rr / l, rt / lt); if s < -0.25 { on = true } else if s > 0.25 { on = false } }
            } else { on = false }
            c.mirOn = on
            let to: Double = on ? -1 : 1
            c.mir += (to - c.mir) * (1 - exp(-dt * 9)); if abs(to - c.mir) < 1e-3 { c.mir = to }
        }
        if st.s2Flat {
            let hn = simd_normalize(hd); updMirror(simd_cross(hn, up0))
            Self.paintFlat(&gc, W: W, H: H, st: st, q: up0, hd: hn, wk: wk, mir: c.mir < 0 ? -1 : 1); return
        }
        // カメラ：寄り 0 は外の高い所から球ぜんぶ、1 は球面すれすれの斜め後ろ（進む向きの先を見る）
        func sstep(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = max(0, min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
        let kAll = st.s2Near, k = min(1, kAll), e = k * k * (3 - 2 * k)
        // 寄りの 1〜2：地面へ下りて（前半）、最後は住人の目（上と下が暗くなって、地平線の 1 本の帯だけ）
        let k2 = max(0, min(1, kAll - 1)), dsc = sstep(0, 0.6, k2), slit = sstep(0.5, 1, k2)
        let lift = 1 + c.dragPitch * 0.8 * (1 - dsc)
        // 外から：自分の真上の少し後ろ（球の真ん中を見る。自分が画面の真ん中あたり）。近く：球面すれすれの後ろ
        let farEye: SIMD3<Double> = simd_normalize(up0 - hd * (0.25 + 0.3 * c.dragPitch)) * 3.6
        let nearEye: SIMD3<Double> = up0 * (1.0 + 0.06 * lift) - hd * 0.36
        let farT = SIMD3<Double>(0, 0, 0), nearT: SIMD3<Double> = up0 * 0.985 + hd * 0.6
        var eye: SIMD3<Double> = farEye + (nearEye - farEye) * e
        var tgt: SIMD3<Double> = farT + (nearT - farT) * e
        if dsc > 0 {                                                    // 住人の目へ：地面すれすれ（高さ 0.0006）に下りて、まっすぐ前（地平線）を見る
            let lowEye: SIMD3<Double> = up0 * 1.0006
            let lowT: SIMD3<Double> = lowEye + hd
            eye += (lowEye - eye) * dsc; tgt += (lowT - tgt) * dsc
        }
        let f = simd_normalize(tgt - eye)
        // 上の向き：外からはアナ極が上（球の向きが落ち着く）、近くは足もとの球面の上（地面が水平）
        let upW: SIMD3<Double> = SIMD3<Double>(0, 1, 0) * (1 - e) + up0 * e
        var r = simd_cross(f, upW); if simd_length(r) < 1e-6 { r = simd_cross(f, hd) }
        r = simd_normalize(r); let u = simd_cross(r, f)
        updMirror(r); r = r * c.mir                                     // ダイブ画面と左右をそろえる鏡（上はそのまま）
        let focal = 0.5 * H / tan(32 * Double.pi / 180)
        func proj(_ p: SIMD3<Double>, clampZ: Bool = false) -> (CGPoint, Double)? {
            let d = p - eye; var z = simd_dot(d, f)
            if z < 0.012 { if clampZ { z = 0.012 } else { return nil } }
            return (CGPoint(x: W / 2 + simd_dot(d, r) / z * focal, y: H / 2 - simd_dot(d, u) / z * focal), z)
        }
        func front(_ p: SIMD3<Double>) -> Bool { simd_dot(p, eye - p) > 0 }
        // 星
        for (dir, b) in c.stars {
            let dd = simd_dot(dir, f); guard dd > 0.05 else { continue }
            let x = W / 2 + simd_dot(dir, r) / dd * focal, y = H / 2 - simd_dot(dir, u) / dd * focal
            guard x > -2, x < W + 2, y > -2, y < H + 2 else { continue }
            let s = 0.6 + 1.1 * b
            gc.fill(Path(ellipseIn: CGRect(x: x - s / 2, y: y - s / 2, width: s, height: s)), with: .color(Color.white.opacity(0.25 + 0.5 * b)))
        }
        // 球面（地面）：地平線の円の内側をうっすら塗る
        let D = simd_length(eye)
        if D > 1.0005 {
            let n = eye / D, cen = n / D, rh = (1 - 1 / (D * D)).squareRoot()
            var a1 = simd_cross(n, SIMD3<Double>(0, 1, 0)); if simd_length(a1) < 1e-6 { a1 = simd_cross(n, SIMD3<Double>(1, 0, 0)) }
            a1 = simd_normalize(a1); let a2 = simd_cross(n, a1)
            var path = Path(); var started = false
            for i in 0...160 {
                let t = Double(i) / 160 * 2 * .pi
                let p3: SIMD3<Double> = cen + (a1 * cos(t) + a2 * sin(t)) * rh
                guard let pr = proj(p3, clampZ: true) else { continue }; let pt = pr.0
                if started { path.addLine(to: pt) } else { path.move(to: pt); started = true }
            }
            path.closeSubpath()
            let cp = proj(-n * 0.3, clampZ: true)?.0 ?? CGPoint(x: W / 2, y: H)
            gc.fill(path, with: .radialGradient(Gradient(colors: [Color(red: 0.07, green: 0.11, blue: 0.22), Color(red: 0.03, green: 0.05, blue: 0.11)]), center: cp, startRadius: 0, endRadius: CGFloat(max(W, H))))
        }
        // 太さを遠近で：線の世界の太さ ww を、深さ z の所の画面の太さへ（いくつかの太さの束にまとめて描く）
        func widthBin(_ z: Double, _ ww: Double) -> Int { max(0, min(7, Int((ww * focal / z) / 0.9))) }
        func binW(_ b: Int) -> Double { 0.9 * (Double(b) + 0.6) }
        // 緯度の円：アナロジー球のリングと同じ数・緯度・色（北はアナ極から赤→水色、南は紫→青）
        let rings = Self.ringList(st)
        let seg = 220
        for rg in rings {
            let col = Color(red: Double(rg.col.x), green: Double(rg.col.y), blue: Double(rg.col.z))
            var fr = [Path](repeating: Path(), count: 8), bk = Path()
            var prev: (CGPoint, Double, SIMD3<Double>)? = nil
            for j in 0...seg {
                let a = Double(j) / Double(seg) * 2 * .pi
                let p3 = SIMD3<Double>(rg.rho * cos(a), rg.y, -rg.rho * sin(a))
                guard let pr = proj(p3) else { prev = nil; continue }; let pt = pr.0, z = pr.1
                if let pv = prev { let pp = pv.0, pz = pv.1, pq = pv.2
                    let mid = (pq + p3) * 0.5
                    if front(simd_normalize(mid)) { let b = widthBin((pz + z) / 2, 0.011); fr[b].move(to: pp); fr[b].addLine(to: pt) }
                    else { bk.move(to: pp); bk.addLine(to: pt) }
                }
                prev = (pt, z, p3)
            }
            gc.stroke(bk, with: .color(col.opacity(0.13)), lineWidth: 1)
            for b in 0..<8 where !fr[b].isEmpty {
                let w = binW(b)
                gc.stroke(fr[b], with: .color(col.opacity(0.22)), style: StrokeStyle(lineWidth: w * 3.2 + 2, lineCap: .round))   // 光のにじみ
                gc.stroke(fr[b], with: .color(col.opacity(0.95)), style: StrokeStyle(lineWidth: w, lineCap: .round))
            }
        }
        // 極：アナ（上）・カタ（下）と、赤道の上の x・y の極（z の極は、z を捨てたので場所がない）
        let en = st.poleEN
        let poleList: [(Int, SIMD3<Double>)] = [(0, SIMD3(0, 1, 0)), (1, SIMD3(0, -1, 0)), (2, SIMD3(1, 0, 0)), (3, SIMD3(-1, 0, 0)), (4, SIMD3(0, 0, -1)), (5, SIMD3(0, 0, 1))]
        for (kk, p3) in poleList {
            guard let pr = proj(p3) else { continue }; let pt = pr.0, z = pr.1
            let vis = front(p3), cc = MapRenderer.poleDotCol(kk), col = Color(red: Double(cc.x), green: Double(cc.y), blue: Double(cc.z))
            let rad = max(2.5, min(26, 0.035 * focal / z))
            let a = vis ? 1.0 : 0.25
            gc.fill(Path(ellipseIn: CGRect(x: pt.x - rad * 2.2, y: pt.y - rad * 2.2, width: rad * 4.4, height: rad * 4.4)), with: .color(col.opacity(0.18 * a)))
            gc.fill(Path(ellipseIn: CGRect(x: pt.x - rad, y: pt.y - rad, width: rad * 2, height: rad * 2)), with: .color(col.opacity(0.95 * a)))
            let nm0 = MapRenderer.poleName(FIXED[kk]), nm = en ? MapRenderer.poleNameToEN(nm0) : nm0
            gc.draw(Text(nm).font(.system(size: max(9, min(15, 9 + rad * 0.3)), weight: .semibold)).foregroundColor(col.opacity(0.9 * a)), at: CGPoint(x: pt.x, y: pt.y - rad - 9))
        }
        // 歩いた跡（S² の上へ写す。z の極のそばで経度がとんだ所は切る）
        var tr = wk.trail
        if tr.count > 1600 { tr = Array(tr.suffix(1600)) }
        tr.append(wk.pos)
        let tq = tr.map { Self.s2($0) }
        var tf = [Path](repeating: Path(), count: 8), tb = Path()
        var tprev: (CGPoint, Double)? = nil
        for i in 0..<tq.count {
            let p3 = tq[i]
            guard let pr = proj(p3) else { tprev = nil; continue }; let pt = pr.0, z = pr.1
            if i > 0, let tv = tprev, simd_distance(tq[i - 1], p3) < 0.25 { let pp = tv.0, pz = tv.1
                if front(simd_normalize((tq[i - 1] + p3) * 0.5)) { let b = widthBin((pz + z) / 2, 0.0035); tf[b].move(to: pp); tf[b].addLine(to: pt) }
                else { tb.move(to: pp); tb.addLine(to: pt) }
            }
            tprev = (pt, z)
        }
        let trailCol = Color(red: 0.85, green: 0.97, blue: 1)
        gc.stroke(tb, with: .color(trailCol.opacity(0.12)), lineWidth: 1)
        for b in 0..<8 where !tf[b].isEmpty {
            let w = binW(b)
            gc.stroke(tf[b], with: .color(Color(red: 0.4, green: 0.85, blue: 1).opacity(0.25)), style: StrokeStyle(lineWidth: w * 3 + 2, lineCap: .round))
            gc.stroke(tf[b], with: .color(trailCol.opacity(0.9)), style: StrokeStyle(lineWidth: w, lineCap: .round))
        }
        // 自分（彗星の頭）
        if let pr = proj(q) { let pt = pr.0, z = pr.1
            let rad = max(2.5, min(11, 0.008 * focal / z)), a = front(q) ? 1.0 : 0.3
            gc.fill(Path(ellipseIn: CGRect(x: pt.x - rad * 3, y: pt.y - rad * 3, width: rad * 6, height: rad * 6)), with: .radialGradient(Gradient(colors: [Color.white.opacity(0.55 * a), Color(red: 0.4, green: 0.85, blue: 1).opacity(0)]), center: pt, startRadius: 0, endRadius: CGFloat(rad * 3)))
            gc.fill(Path(ellipseIn: CGRect(x: pt.x - rad, y: pt.y - rad, width: rad * 2, height: rad * 2)), with: .color(Color.white.opacity(a)))
        }
        // z の極のそば：経度が速く回る（ゆがみの印）
        let xy = (wk.pos.x * wk.pos.x + wk.pos.y * wk.pos.y).squareRoot(), zz = abs(wk.pos.z)
        if zz > 0.85 && xy < 0.5 {
            gc.draw(Text(en ? "near the z pole: longitude spins fast" : "z の極のそば：経度が速く回る（z を捨てたゆがみ）").font(.system(size: 10.5)).foregroundColor(Color(red: 1, green: 0.8, blue: 0.5).opacity(0.85)), at: CGPoint(x: W / 2, y: H - 14))
        }
        if slit > 0.001 { Self.paintSlit(&gc, W: W, H: H, slit: slit, eye: eye, f: f, r: r, q: up0, focal: focal, rings: rings, poleList: poleList, en: en) }
    }
    /// 住人の目（寄りの 1〜2 の後半）：上と下を暗くして、地平線の 1 本の帯だけ残す。
    ///   帯の色は、画面のその列の向きへ光を大円にそって飛ばして、最初に当たった緯度の円（住人に見えるもの）。極の向きは帯の上に小さな三角
    static func paintSlit(_ gc: inout GraphicsContext, W: Double, H: Double, slit: Double, eye: SIMD3<Double>, f: SIMD3<Double>, r: SIMD3<Double>, q: SIMD3<Double>, focal: Double, rings: [(y: Double, rho: Double, col: SIMD3<Float>)], poleList: [(Int, SIMD3<Double>)], en: Bool) {
        func sstep(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = max(0, min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
        // 地平線の高さ（見る向きの先の、地面に接する所）
        let D = max(1.00001, simd_length(eye)), n = eye / D, rh = (1 - 1 / (D * D)).squareRoot()
        var hp: SIMD3<Double> = f - n * simd_dot(f, n); if simd_length(hp) < 1e-6 { hp = simd_cross(r, n) }
        hp = simd_normalize(hp)
        let hpt: SIMD3<Double> = n / D + hp * rh, dh = hpt - eye
        let zz = simd_dot(dh, f), uu = simd_normalize(simd_cross(simd_normalize(r), f))
        let hy = zz > 1e-6 ? H / 2 - simd_dot(dh, uu) / zz * focal : H / 2
        let bandH = 26.0, half = bandH / 2 + (max(hy, H - hy) - bandH / 2) * (1 - slit)
        let dark = Color.black.opacity(min(1, slit * 1.15))
        gc.fill(Path(CGRect(x: 0, y: 0, width: W, height: max(0, hy - half))), with: .color(dark))
        gc.fill(Path(CGRect(x: 0, y: hy + half, width: W, height: max(0, H - hy - half))), with: .color(dark))
        let la = sstep(0.45, 1, slit)
        guard la > 0 else { return }
        let fT0: SIMD3<Double> = f - q * simd_dot(f, q), rT0: SIMD3<Double> = r - q * simd_dot(r, q)
        guard simd_length(fT0) > 1e-6, simd_length(rT0) > 0.05 else { return }   // 鏡をめくる途中は描かない
        let fT = simd_normalize(fT0), rT = simd_normalize(rT0)
        let bh = min(bandH, half * 2), by = hy - bh / 2
        gc.fill(Path(CGRect(x: 0, y: by, width: W, height: bh)), with: .color(Color(red: 0.02, green: 0.03, blue: 0.06).opacity(la)))
        let N = max(90, min(700, Int(W)))
        for i in 0..<N {
            let xs = (Double(i) + 0.5) / Double(N) * W
            let dir: SIMD3<Double> = simd_normalize(fT * focal + rT * (xs - W / 2))
            let cc = Self.rayGlass(q: q, dir: dir, rings: rings)
            gc.fill(Path(CGRect(x: Double(i) / Double(N) * W, y: by, width: W / Double(N) + 0.6, height: bh)), with: .color(Color(red: min(1, cc.x), green: min(1, cc.y), blue: min(1, cc.z)).opacity(la)))
        }
        gc.stroke(Path(CGRect(x: -1, y: by, width: W + 2, height: bh)), with: .color(Color.white.opacity(0.25 * la)), lineWidth: 0.8)
        // 極の向き（帯の上の小さな三角と名前）
        var ticks: [(Double, Int)] = []
        for (kk, p3) in poleList {
            let t: SIMD3<Double> = p3 - q * simd_dot(p3, q), a = simd_dot(t, fT)
            guard simd_length(t) > 1e-6, a > 1e-6 else { continue }
            let xp = W / 2 + simd_dot(t, rT) / a * focal
            if xp > 8 && xp < W - 8 { ticks.append((xp, kk)) }
        }
        ticks.sort { $0.0 < $1.0 }
        var lastX = -1e9, lvl = 0
        for (xp, kk) in ticks {
            lvl = xp - lastX < 34 ? lvl + 1 : 0; lastX = xp
            let cc = MapRenderer.poleDotCol(kk), col = Color(red: Double(cc.x), green: Double(cc.y), blue: Double(cc.z))
            var tri = Path(); tri.move(to: CGPoint(x: xp - 4, y: by - 7)); tri.addLine(to: CGPoint(x: xp + 4, y: by - 7)); tri.addLine(to: CGPoint(x: xp, y: by - 1)); tri.closeSubpath()
            gc.fill(tri, with: .color(col.opacity(0.9 * la)))
            let nm0 = MapRenderer.poleName(FIXED[kk]), nm = en ? MapRenderer.poleNameToEN(nm0) : nm0
            gc.draw(Text(nm).font(.system(size: 10, weight: .semibold)).foregroundColor(col.opacity(0.85 * la)), at: CGPoint(x: xp, y: by - 15 - Double(lvl) * 12))
        }
        let halfDeg = atan(W / 2 / focal) * 180 / .pi
        gc.draw(Text(en ? "the 2D resident's eye: all it sees is one line (light runs along the ground; the circles are glass)" : "2 次元の住人の目：見えるのは 1 本の線だけ（光は地面にそって進む。円はガラスで、奥の円も透ける）").font(.system(size: 11, weight: .semibold)).foregroundColor(Color.white.opacity(0.75 * la)), at: CGPoint(x: W / 2, y: by + bh + 18))
        gc.draw(Text(String(format: en ? "center = ahead · edges = %.0f° left / right" : "まん中が前・はしは左右 %.0f°", halfDeg)).font(.system(size: 10)).foregroundColor(Color.white.opacity(0.5 * la)), at: CGPoint(x: W / 2, y: by + bh + 34))
    }
}

#if os(macOS)
extension HLS2Dive {
    /// 確かめの絵（--s2png <dir>）：アナ極から x の向きへの大円の途中・z の極のそばを、寄り 0.85 と 0 で PNG へ
    @MainActor static func png(_ dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let st = HyperLabState()
        func walkAt(_ path: (Double) -> SIMD4<Double>, _ t1: Double) -> HyperLabState.Walk {
            let tr = stride(from: max(0, t1 - 2.4), to: t1, by: 0.01).map { path($0) }
            var wk = HyperLabState.Walk(trail: tr, pos: path(t1)); wk.fwd = simd_normalize(path(t1 + 1e-3) - path(t1)); return wk
        }
        let anaX: (Double) -> SIMD4<Double> = { t in SIMD4(sin(t), 0, 0, cos(t)) }
        let tilt: (Double) -> SIMD4<Double> = { t in simd_normalize(SIMD4(sin(t) * 0.8, sin(t) * 0.45, sin(t) * 0.4, cos(t))) }
        let zPole: (Double) -> SIMD4<Double> = { t in SIMD4(0.15 * cos(t * 0.5), 0.1, sin(t), 0.3 * cos(t)) }
        let flatCases: [(String, (Double) -> SIMD4<Double>, Double, Double, Bool)] = [("s2_住人_アナのそば", anaX, 0.3, 0, true), ("s2_住人_アナからx", anaX, 1.0, 0, true), ("s2_住人_赤道", anaX, 1.57, 0, true), ("s2_住人_ななめ", tilt, 2.2, 0, true)]
        let cases: [(String, (Double) -> SIMD4<Double>, Double, Double, Bool)] = [("s2_近い_アナからx", anaX, 1.0, 0.85, false), ("s2_外から_アナからx", anaX, 1.0, 0.0, false), ("s2_近い_ななめ", tilt, 2.2, 0.85, false), ("s2_中くらい_ななめ", tilt, 2.2, 0.45, false), ("s2_近い_zの極", zPole, 1.5, 0.85, false), ("s2_住人の目_下りる", anaX, 1.0, 1.4, false), ("s2_住人の目_線", anaX, 1.0, 2.0, false), ("s2_住人の目_ななめ", tilt, 2.2, 2.0, false)] + flatCases
        for (name, path, t1, near, flat) in cases {
            st.s2Near = near; st.s2Flat = flat
            let cam = HLS2Cam(), wk = walkAt(path, t1)
            let v = Canvas { gc, size in
                for k in 0..<40 { var g2 = gc; g2.opacity = 0; HLS2Dive.paint(&g2, size, Double(k) / 30, st: st, cam: cam, walk: wk) }   // カメラをなじませる
                HLS2Dive.paint(&gc, size, 41.0 / 30, st: st, cam: cam, walk: wk)
            }.frame(width: 900, height: 560).background(Color(red: 3 / 255, green: 6 / 255, blue: 14 / 255))
            let r = ImageRenderer(content: v); r.scale = 1
            if let img = r.nsImage, let tf = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tf), let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: dir + "/" + name + ".png")); print("書いた", name)
            } else { print("✗ 描けない", name) }
        }
    }
}
#endif

// ---- S³ の住人の地図：S² の住人の地図（正距方位図法）の 3D 版 ----
final class HLS3Cam {
    var yaw = 0.35, pitch = 0.42, dragging = false
    var f = SIMD4<Double>(0, 0, 1, 0), r = SIMD4<Double>(1, 0, 0, 0), u = SIMD4<Double>(0, 1, 0, 0), last = 0.0, ready = false
}
/// S³ の住人の地図：自分をまん中に置いて、まわりの S³ を本当の距離と向きのまま 3D の玉へ広げる（半径 π＝180°）。
///   玉の表面はぜんぶ自分の対せき点。球殻（w ＝ 一定の 2 次元の球面）は玉の中の曲がった面になる：
///   アナ極のそばでは自分をかこむ入れ子の球、赤道の殻の上では自分を通る平らな板、対せき点のそばの殻は表面にそって大きく広がる（回り込み）。
///   向き：右・上・前はダイブ画面のカメラと同じ（ダイブしていない時は、さんぽの景色の向き）。外から眺めて、ドラッグで回す。
///   輪切り：自分を通る水平の面（右・前の 2 本が張る大きな S²）で切った切り口。S² の住人の地図と同じ絵になる
struct HLS3Map: View {
    @ObservedObject var st: HyperLabState
    @State private var cam = HLS3Cam()
    @State private var lastDrag = CGSize.zero
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            TimelineView(.animation) { tl in
                Canvas { gc, size in Self.paint(&gc, size, tl.date.timeIntervalSinceReferenceDate, st: st, cam: cam, walk: HyperLabState.walkSource?()) }
            }
            .gesture(DragGesture(minimumDistance: 1).onChanged { g in
                let d = CGSize(width: g.translation.width - lastDrag.width, height: g.translation.height - lastDrag.height); lastDrag = g.translation
                cam.dragging = true
                cam.yaw -= Double(d.width) * 0.008
                cam.pitch = max(-1.45, min(1.45, cam.pitch + Double(d.height) * 0.008))
            }.onEnded { _ in lastDrag = .zero; cam.dragging = false })
            HStack(spacing: 6) {
                Picker("", selection: $st.s3Cuts) {
                    Text(st.poleEN ? "1 cut" : "輪切り 1 枚").tag(1)
                    Text(st.poleEN ? "3 cuts" : "3 枚").tag(3)
                }.pickerStyle(.segmented).labelsHidden().controlSize(.mini).frame(width: 130)
                    .help("自分を通る輪切り。1 枚：水平の面を明るく（S² の住人の地図と同じ絵）、たての 2 枚はうすく。3 枚：直交する 3 枚を同じ明るさで")
                Button(st.poleEN ? "reset view" : "正面へ") { cam.yaw = 0.35; cam.pitch = 0.42 }.controlSize(.mini).font(.system(size: 10.5))
                    .help("玉を眺める向きを、はじめ（自分の斜め後ろの上から）に戻す。ドラッグで回す")
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 6)).padding(8)
        }
        .background(Color(red: 3 / 255, green: 6 / 255, blue: 14 / 255))
        .clipped()
    }
    /// 今いる所に接する、直交する 3 本（前・右・上）。v を p と前の向きに直交させて長さ 1 に
    static func frame(_ p: SIMD4<Double>, _ f0: SIMD4<Double>, _ r0: SIMD4<Double>, _ u0: SIMD4<Double>) -> (SIMD4<Double>, SIMD4<Double>, SIMD4<Double>) {
        func orth(_ v: SIMD4<Double>, _ bs: [SIMD4<Double>]) -> SIMD4<Double>? { var t = v; for b in bs { t -= b * simd_dot(t, b) }; let l = simd_length(t); return l > 1e-6 ? t / l : nil }
        let axes: [SIMD4<Double>] = [SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1)]
        var f = orth(f0, [p]); if f == nil { for a in axes { if let v = orth(a, [p]) { f = v; break } } }
        let ff = f!
        var r = orth(r0, [p, ff]); if r == nil { for a in axes { if let v = orth(a, [p, ff]) { r = v; break } } }
        let rr = r!
        var u = orth(u0, [p, ff, rr]); if u == nil { for a in axes { if let v = orth(a, [p, ff, rr]) { u = v; break } } }
        return (ff, rr, u!)
    }
    static func paint(_ gc: inout GraphicsContext, _ size: CGSize, _ now: Double, st: HyperLabState, cam: HLS3Cam, walk: HyperLabState.Walk?) {
        let W = Double(size.width), H = Double(size.height)
        guard W > 4, H > 4 else { return }
        guard let wk = walk else {
            gc.draw(Text("さんぽが動いていません").font(.system(size: 12)).foregroundColor(.secondary), at: CGPoint(x: W / 2, y: H / 2)); return
        }
        let en = st.poleEN
        let c = cam
        let dt = c.ready ? max(0, min(0.1, now - c.last)) : 1; c.last = now
        let p = simd_normalize(wk.pos)
        // 向き：ダイブ画面のカメラ → さんぽの景色の向き → 進む向き
        var f0 = wk.vL, r0 = wk.vR, u0 = wk.vU
        if let fr = HyperLabState.diveFrame4 { f0 = fr.f; r0 = fr.r; u0 = fr.u }
        else if simd_length(f0) < 1e-6 { f0 = wk.fwd }
        let tgt = Self.frame(p, f0, r0, u0)
        if !c.ready { (c.f, c.r, c.u) = tgt; c.ready = true }
        let k = 1 - exp(-dt * 6)
        let sm = Self.frame(p, c.f + (tgt.0 - c.f) * k, c.r + (tgt.1 - c.r) * k, c.u + (tgt.2 - c.u) * k)
        (c.f, c.r, c.u) = sm
        let F = sm.0, R = sm.1, U = sm.2
        // 4D の点 → 地図（3D。x 右・y 上・z 前。長さ ＝ 自分からの距離）
        func m3(_ x: SIMD4<Double>) -> SIMD3<Double> {
            let a0 = max(-1, min(1, simd_dot(x, p))), a = SIMD3<Double>(simd_dot(x, R), simd_dot(x, U), simd_dot(x, F))
            let l = simd_length(a); return l > 1e-9 ? a / l * acos(a0) : SIMD3(0, 0, 0)
        }
        // 基底の成分（p・R・U・F）→ 地図
        func mB(_ v: SIMD4<Double>) -> SIMD3<Double> {
            let a = SIMD3<Double>(v.y, v.z, v.w), l = simd_length(a)
            return l > 1e-9 ? a / l * acos(max(-1, min(1, v.x))) : SIMD3(0, 0, 0)
        }
        // 眺めるカメラ：玉の外、斜め後ろの上から まん中を見る
        let cy = cos(c.pitch), vf = SIMD3<Double>(sin(c.yaw) * cy, -sin(c.pitch), cos(c.yaw) * cy)
        let D = 3.4 * Double.pi, eye = -vf * D
        let wu = SIMD3<Double>(0, 1, 0)
        var vr = simd_cross(wu, vf); if simd_length(vr) < 1e-6 { vr = SIMD3(1, 0, 0) }
        vr = simd_normalize(vr); let vu = simd_cross(vf, vr)
        let cx = W / 2, cyS = H / 2 + 6
        let rs0 = 0.42 * min(W, H - 40)
        let focal = rs0 * (D * D - Double.pi * Double.pi).squareRoot() / Double.pi
        func proj(_ m: SIMD3<Double>) -> (CGPoint, Double) {
            let d = m - eye, z = max(0.1, simd_dot(d, vf))
            return (CGPoint(x: cx + simd_dot(d, vr) / z * focal, y: cyS - simd_dot(d, vu) / z * focal), z)
        }
        func depthA(_ z: Double) -> Double { max(0.22, min(1, 0.6 + (D - z) / (2 * Double.pi) * 0.8)) }
        // 玉（表面 ＝ 対せき点）
        let ballR = rs0
        let ball = Path(ellipseIn: CGRect(x: cx - ballR, y: cyS - ballR, width: ballR * 2, height: ballR * 2))
        gc.fill(ball, with: .radialGradient(Gradient(colors: [Color(red: 0.06, green: 0.09, blue: 0.19), Color(red: 0.025, green: 0.04, blue: 0.09)]), center: CGPoint(x: cx, y: cyS), startRadius: 0, endRadius: CGFloat(ballR)))
        gc.stroke(ball, with: .color(Color(red: 1, green: 0.75, blue: 0.45).opacity(0.55)), style: StrokeStyle(lineWidth: 1.2, dash: [6, 5]))
        gc.draw(Text(en ? "ball surface = antipode (180°)" : "玉の表面＝対せき点（180° 先）").font(.system(size: 10)).foregroundColor(Color(red: 1, green: 0.78, blue: 0.5).opacity(0.8)), at: CGPoint(x: cx, y: cyS - ballR - 9))
        let rings = HLS2Dive.ringList(st)
        let jump = 0.7
        // 線を、奥ほど淡く（いくつかの濃さの束にまとめて描く）
        func strokeBins(_ pts: [(SIMD3<Double>)], col: Color, base: Double, width: Double, glow: Bool) {
            var bins = [Path](repeating: Path(), count: 4)
            var prev: (CGPoint, SIMD3<Double>)? = nil
            for m in pts {
                let (pt, z) = proj(m)
                if let pv = prev, simd_distance(pv.1, m) < jump {
                    let b = max(0, min(3, Int(depthA(z) * 4 - 0.001))); bins[b].move(to: pv.0); bins[b].addLine(to: pt)
                }
                prev = (pt, m)
            }
            for b in 0..<4 where !bins[b].isEmpty {
                let a = base * (Double(b) + 1) / 4
                if glow { gc.stroke(bins[b], with: .color(col.opacity(0.22 * a)), style: StrokeStyle(lineWidth: width * 3 + 2, lineCap: .round)) }
                gc.stroke(bins[b], with: .color(col.opacity(a)), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
        }
        // 輪切り：自分を通る 3 枚の直交する面（水平 ＝ 右・前、たて ＝ 上・前、横 ＝ 右・上）。それぞれ大きな S²（自分を通る）で、
        //   球殻（w ＝ h）との切り口は円になる。基底（p・R・U・F）の成分で、捨てる 1 本を 0 にした 3 次元の中：中心 n3̂·h／|n3|
        let n4 = simd_normalize(SIMD4<Double>(p.w, R.w, U.w, F.w))
        let three = st.s3Cuts == 3
        for (drop, bright) in [(2, true), (1, three), (3, three)] {          // drop：0 にする成分（1 R・2 U・3 F）
            func put(_ v: SIMD3<Double>) -> SIMD4<Double> { drop == 1 ? SIMD4(v.x, 0, v.y, v.z) : drop == 2 ? SIMD4(v.x, v.y, 0, v.z) : SIMD4(v.x, v.y, v.z, 0) }
            let keep: [Int] = [0, 1, 2, 3].filter { $0 != drop }
            // 面のふち（半径 π の円）
            var dp = Path()
            for j in 0...96 { let a = Double(j) / 96 * 2 * .pi
                let v4 = put(SIMD3(0, cos(a), sin(a)))
                let pt = proj(SIMD3(v4.y, v4.z, v4.w) * Double.pi).0
                if j == 0 { dp.move(to: pt) } else { dp.addLine(to: pt) } }
            dp.closeSubpath()
            if bright { gc.fill(dp, with: .color(Color(red: 0.5, green: 0.7, blue: 1).opacity(three ? 0.035 : 0.06))) }
            gc.stroke(dp, with: .color(Color(red: 1, green: 0.75, blue: 0.45).opacity(bright ? 0.4 : 0.15)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            let n3 = SIMD3<Double>(n4[keep[0]], n4[keep[1]], n4[keep[2]]), L = simd_length(n3)
            guard L > 1e-6 else { continue }
            let nh = n3 / L
            var f1 = simd_cross(nh, abs(nh.x) < 0.9 ? SIMD3<Double>(1, 0, 0) : SIMD3<Double>(0, 1, 0)); f1 = simd_normalize(f1)
            let f2 = simd_cross(nh, f1)
            for rg in rings {
                let hh = rg.y / L; guard abs(hh) < 1 else { continue }
                let rr = (1 - hh * hh).squareRoot(), c3 = nh * hh
                var pts: [SIMD3<Double>] = []
                for j in 0...240 { let a = Double(j) / 240 * 2 * .pi
                    pts.append(mB(put(c3 + (f1 * cos(a) + f2 * sin(a)) * rr))) }
                strokeBins(pts, col: Color(red: Double(rg.col.x), green: Double(rg.col.y), blue: Double(rg.col.z)), base: bright ? (three ? 0.85 : 1) : 0.2, width: bright ? (three ? 1.3 : 1.7) : 0.9, glow: bright)
            }
        }
        // 歩いた跡
        var tr = wk.trail
        if tr.count > 1600 { tr = Array(tr.suffix(1600)) }
        tr.append(wk.pos)
        strokeBins(tr.map { m3(simd_normalize($0)) }, col: Color(red: 0.85, green: 0.97, blue: 1), base: 0.9, width: 1.3, glow: true)
        // 8 つの極
        for kk in 0..<8 {
            let m = m3(FIXED[kk].c), (pt, z) = proj(m), a = depthA(z)
            guard simd_length(m) < Double.pi - 0.02 else { continue }
            let cc = MapRenderer.poleDotCol(kk), col = Color(red: Double(cc.x), green: Double(cc.y), blue: Double(cc.z))
            gc.fill(Path(ellipseIn: CGRect(x: pt.x - 8, y: pt.y - 8, width: 16, height: 16)), with: .color(col.opacity(0.18 * a)))
            gc.fill(Path(ellipseIn: CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)), with: .color(col.opacity(0.95 * a)))
            let nm0 = MapRenderer.poleName(FIXED[kk]), nm = en ? MapRenderer.poleNameToEN(nm0) : nm0
            gc.draw(Text(nm).font(.system(size: 10.5, weight: .semibold)).foregroundColor(col.opacity(0.9 * a)), at: CGPoint(x: pt.x, y: pt.y - 13))
        }
        // 自分（まん中）と、前・上の向き
        let o = proj(SIMD3(0, 0, 0)).0
        for (v, colr) in [(SIMD3<Double>(0, 0, 0.55), Color.white), (SIMD3<Double>(0, 0.35, 0), Color.white.opacity(0.45))] {
            let e = proj(v).0
            var ar = Path(); ar.move(to: o); ar.addLine(to: e)
            gc.stroke(ar, with: .color(colr.opacity(0.85)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            let dx = e.x - o.x, dy = e.y - o.y, l = max(1e-6, hypot(dx, dy)), ux = dx / l, uy = dy / l
            var ah = Path(); ah.move(to: CGPoint(x: e.x - ux * 7 - uy * 4, y: e.y - uy * 7 + ux * 4)); ah.addLine(to: e); ah.addLine(to: CGPoint(x: e.x - ux * 7 + uy * 4, y: e.y - uy * 7 - ux * 4))
            gc.stroke(ah, with: .color(colr.opacity(0.85)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        gc.fill(Path(ellipseIn: CGRect(x: o.x - 14, y: o.y - 14, width: 28, height: 28)), with: .radialGradient(Gradient(colors: [Color.white.opacity(0.5), Color(red: 0.4, green: 0.85, blue: 1).opacity(0)]), center: o, startRadius: 0, endRadius: 14))
        gc.fill(Path(ellipseIn: CGRect(x: o.x - 4.5, y: o.y - 4.5, width: 9, height: 9)), with: .color(.white))
        let fp = proj(SIMD3<Double>(0, 0, 0.55)).0
        gc.draw(Text(en ? "front" : "前").font(.system(size: 9.5)).foregroundColor(Color.white.opacity(0.7)), at: CGPoint(x: fp.x + (fp.x - o.x) * 0.25, y: fp.y + (fp.y - o.y) * 0.25 - 8))
    }
}

#if os(macOS)
extension HLS3Map {
    /// 確かめの絵（--s3png <dir>）：アナ極のそば・アナ極から x へ進む途中・赤道の上・ななめ、輪切りありとなし
    @MainActor static func png(_ dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let st = HyperLabState()
        func walkAt(_ path: (Double) -> SIMD4<Double>, _ t1: Double) -> HyperLabState.Walk {
            let tr = stride(from: max(0, t1 - 2.4), to: t1, by: 0.01).map { path($0) }
            var wk = HyperLabState.Walk(trail: tr, pos: path(t1)); wk.fwd = simd_normalize(path(t1 + 1e-3) - path(t1)); return wk
        }
        let anaX: (Double) -> SIMD4<Double> = { t in SIMD4(sin(t), 0, 0, cos(t)) }
        let tilt: (Double) -> SIMD4<Double> = { t in simd_normalize(SIMD4(sin(t) * 0.8, sin(t) * 0.45, sin(t) * 0.4, cos(t))) }
        let cases: [(String, (Double) -> SIMD4<Double>, Double, Int)] = [("s3_住人_アナのそば", anaX, 0.3, 1), ("s3_住人_アナからx", anaX, 1.0, 1), ("s3_住人_赤道", anaX, 1.57, 1), ("s3_住人_ななめ", tilt, 2.2, 1), ("s3_住人_アナからx_3枚", anaX, 1.0, 3), ("s3_住人_ななめ_3枚", tilt, 2.2, 3)]
        for (name, path, t1, cuts) in cases {
            st.s3Cuts = cuts
            let cam = HLS3Cam(), wk = walkAt(path, t1)
            let v = Canvas { gc, size in
                for k in 0..<20 { var g2 = gc; g2.opacity = 0; HLS3Map.paint(&g2, size, Double(k) / 30, st: st, cam: cam, walk: wk) }
                HLS3Map.paint(&gc, size, 21.0 / 30, st: st, cam: cam, walk: wk)
            }.frame(width: 700, height: 620).background(Color(red: 3 / 255, green: 6 / 255, blue: 14 / 255))
            let r = ImageRenderer(content: v); r.scale = 1
            if let img = r.nsImage, let tf = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tf), let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: dir + "/" + name + ".png")); print("書いた", name)
            } else { print("✗ 描けない", name) }
        }
    }
}
#endif

/// 大円の判定の 1 行（0.3 秒ごとに変わるので、ここだけ描き直す）
struct HLGcNote: View {
    @ObservedObject var live: HLLive
    var body: some View {
        Text(live.gcNote).font(.caption).foregroundStyle(live.gcNote.hasPrefix("大円 ✓") ? Color.green : Color.secondary)
            .hlNoteWidth()
    }
}
