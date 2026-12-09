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
/// 横に並べて、幅を越える所で次の行へ折り返す（各行は縦の真ん中でそろえる）
struct HLFlow: Layout {
    var spacing: CGFloat = 8, lineSpacing: CGFloat = 6, maxW: CGFloat = .infinity
    private func lines(_ sv: Subviews, _ w: CGFloat) -> [[(Int, CGSize)]] {
        var out: [[(Int, CGSize)]] = [[]], x: CGFloat = 0
        for (i, v) in sv.enumerated() {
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
/// 動いている間に変わる表示（角度の読み・景色の重ねぐあい）。パネル全体を描き直すと 40 ms ほど止まってカクつくので、ここだけ描き直す
final class HLLive: ObservableObject { @Published var angles = ""; @Published var fade = 0.0; @Published var lap = ""; @Published var coords = ""; @Published var pass = ""; @Published var passA = 0.0; @Published var passCol = SIMD3<Float>(1, 1, 1); @Published var noteA = 0.0; @Published var meter = 1.0; @Published var meterA = 0.0; @Published var meterShow = false; @Published var meterTop = 1.6
    /// 色の配合の札（なめらか）：自分のいる所の x・y・z・w（符号つき、0.005 きざみ）。札が 2 乗して割合にする
    /// 左下の向きの札：W-X・W-Y・W-Z・X-Y・Y-Z・X-Z の角度（度）。Y-Z・X-Z は 3D のカメラの縦・横。angOpen：つまみの帯が出ている間（描く係が毎コマ新しくする）
    @Published var ang: [Double] = [0, 0, 0, 0, 0, 0]
    /// 連続回転：回っている面（ビット 0 W-X・1 W-Y・2 W-Z・3 X-Y）と、面ごとの速さ（度／秒）。描く係が毎コマ合わせる
    @Published var contMask = 0
    @Published var contV: [Double] = [20, 13, 8, 10, 11, 17]
    var angOpen = false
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
struct HLSplitK<C: View>: View {
    @ObservedObject var a: HLSplitAnim
    let c: (Double) -> C
    init(a: HLSplitAnim, @ViewBuilder c: @escaping (Double) -> C) { self.a = a; self.c = c }
    var body: some View { c(a.k) }
}
/// 周回（右の画面の隅に小さく）
struct HLLapLabel: View {
    @ObservedObject var live: HLLive
    var scale: CGFloat = 1
    var body: some View {
        if !live.lap.isEmpty {
            Text(live.lap).font(.system(size: 14 * scale, weight: .semibold, design: .serif)).foregroundStyle(Color(red: 0.85, green: 1.0, blue: 0.75))
                .padding(.horizontal, 11).padding(.vertical, 5).background(Color.black.opacity(0.5), in: Capsule())
                .overlay(Capsule().stroke(Color(red: 0.64, green: 1.0, blue: 0.24).opacity(0.8), lineWidth: 1.5))   // 周回は蛍光の縁で目立たせる
                .padding(.top, 40).padding(.trailing, 12).allowsHitTesting(false)
        }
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
                    .overlay(RoundedRectangle(cornerRadius: 9 * u).stroke(c.opacity(0.9), lineWidth: max(1, 2 * u)))
                    .padding(.top, (live.coords.isEmpty ? 40 : 100) * scale).padding(.leading, 12 * scale)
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
                    .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8 * u))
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
    var body: some View { Text(stats.text).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1) }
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
