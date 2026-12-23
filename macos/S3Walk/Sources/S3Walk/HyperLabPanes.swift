// 超球の窓の画面の入れ物：さんぽの景色・シースルー・左右の画面（Mac は NSView、iPad は UIView）
import SwiftUI
import MetalKit
import CoreVideo

// ---- 窓を消さずに取っておく（ダイブの出入り）：候補の窓を並べておき、見せる・隠すだけ ----
/// この窓が今見えているか（隠れている候補の窓は描かない・押せない）
struct HLPaneActiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var hlPaneActive: Bool { get { self[HLPaneActiveKey.self] } set { self[HLPaneActiveKey.self] = newValue } }
}
/// 見えている窓の時だけ中身を出す（隠れた窓の上の重ね物が動き続けないように）
struct HLIfActive<C: View>: View {
    @Environment(\.hlPaneActive) var on
    let c: () -> C
    init(@ViewBuilder _ c: @escaping () -> C) { self.c = c }
    var body: some View { if on { c() } }
}
/// 窓の見せる・隠す：見せる時に描き手を作り（窓そのもの＝MTKView は作り直さない）、隠す時は止めて描き手を放す。
///   描き手を毎回作り直すので、持ち主・音・カメラなどは 今までの作り直しと同じ動き（中身の片付け漏れがない）
class HLPaneCtl {
    /// 今ある窓（画面まるごと書き出しで、窓の場所と種類を覚えるため）
    static let all = NSHashTable<HLPaneCtl>.weakObjects()
    init() { HLPaneCtl.all.add(self) }
    var r: MTKViewDelegate?
    weak var v: MTKView?
    var on = false, gen = 0
    var make: (() -> MTKViewDelegate?)?
    var keepR = false                                                  // 描き手を放さない（止めるだけ。見せ直す時は作り直さずに動かすだけ）
    var wake: ((MTKViewDelegate) -> Void)?                             // 取っておいた描き手を見せ直す時に呼ぶ
    /// 描き手を作り直す（地図：M1 モードの切りかえでマルチサンプルの数が変わった時）
    func rebuild() { r = nil; guard on, let v else { return }; r = make?(); v.delegate = r }
    func set(_ want: Bool, linger: Double) {
        guard let v else { return }
        if want == on { if want { v.isHidden = false } else if r == nil { v.isHidden = true }; return }
        on = want; gen &+= 1
        if want {
            HyperLabState.paneShownN &+= 1
            if r == nil { let t0 = CACurrentMediaTime(); r = make?(); HyperLabState.swapNote("作る描き手", since: t0, over: 0.002) }
            else if let r { wake?(r) }
            v.delegate = r; v.isHidden = false; v.isPaused = false
        } else {
            let g = gen
            let park = { [weak self] in
                guard let self, self.gen == g, !self.on, let v = self.v else { return }
                v.isPaused = true; v.isHidden = true
                if !self.keepR { v.delegate = nil; self.r = nil }
            }
            if linger <= 0 { park() } else { DispatchQueue.main.asyncAfter(deadline: .now() + linger, execute: park) }   // 0.7 秒のスーッと切りかえる間は描き続ける
        }
    }
}
// ---- 画面まるごと書き出しの目印：窓の上の札・ボタン・パネル（書き出しで、ここは画面の録画からそのまま写す） ----
#if os(macOS)
final class HLUIMarkView: NSView {
    static let all = NSHashTable<HLUIMarkView>.weakObjects()
    var on = true, offT = 0.0                                           // offT：出さなくなった時刻（薄くなって消える間も写す）
    override init(frame: NSRect) { super.init(frame: frame); HLUIMarkView.all.add(self) }
    required init?(coder: NSCoder) { super.init(coder: coder); HLUIMarkView.all.add(self) }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }              // 押すのは下の札・ボタンへ
}
struct HLUIMark: NSViewRepresentable {
    var on: Bool
    func makeNSView(context: Context) -> HLUIMarkView { let v = HLUIMarkView(frame: .zero); v.on = on; return v }
    func updateNSView(_ v: HLUIMarkView, context: Context) { if v.on && !on { v.offT = CACurrentMediaTime() }; v.on = on }
}
#endif
extension View {
    /// 画面まるごと書き出しの目印をつける（on が false の間は写さない）
    @ViewBuilder func hlUI(_ on: Bool = true) -> some View {
        #if os(macOS)
        self.background(HLUIMark(on: on))
        #else
        self
        #endif
    }
}
// ---- 画面：左右の 2 枚と、下のパネル ----
/// さんぽの景色を描く：さんぽの窓と同じ Renderer の「描く」だけを呼ぶ（歩く計算はさんぽの窓が 1 回だけ）。
///   さんぽの窓が新しいコマを描いた時（frameCount が進んだ時）か、大きさが変わった時だけ描き直す（止まっている間は休む）
final class WalkWipe: NSObject, MTKViewDelegate {
    private var lastFrame = -1, lastSize = CGSize.zero, sizeT = 0.0, offShown = false
    private var seenFrame = -1, moveT = 0.0                           // 細かさの自動：さんぽのコマが最後に進んだ時刻（止まったら細かく戻す）
    let big: Bool                                                    // ダイブで右に重ねる大きな画面か（小さい方は、その間は休む）
    #if os(macOS)
    weak var overlay: PoleOverlay?                                    // 景色の上の極（色の点と名前。さんぽの窓と同じ）
    #else
    weak var overlay: PoleOverlayIOS?
    #endif
    init(big: Bool) { self.big = big }
    var fresh = false                                                  // 見せ直したばかり：次のコマで「出せる」と知らせる
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        let t0 = CACurrentMediaTime()
        drawBody(in: view)
        if fresh { fresh = false; HyperLabState.paneWipeDrawn = true }   // 景色の窓は大きな画面へ受け渡し中は描かないので、描いたかどうかに関わらず知らせる
        HyperLabState.swapNote(big ? "描く景色（大）" : "描く景色", since: t0)
    }
    func drawBody(in view: MTKView) {
        guard let r = HyperLabState.walkRendererGet?() else { return }
        if VideoExport.shared.rendering { return }                      // 動画を書き出している間は休む（さんぽの景色も書き出しに使うので）
        if !big && HyperLabState.walkBigShown { return }               // 右の大きな画面へ受け渡し中
        if HyperLabState.walkModeNow { return }                          // 1 つの窓の「さんぽ」：景色は大きな画面で描くので、隠れた小さい方は休む
        if HyperLabState.hyperIdle {                                     // 前の窓だけ描く：さんぽの窓が前の間はオフ（真っ暗を 1 回）
            if !offShown, let rpd = view.currentRenderPassDescriptor, let d = view.currentDrawable, let cb = r.queue.makeCommandBuffer() {
                rpd.colorAttachments[0].loadAction = .clear; rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
                cb.makeRenderCommandEncoder(descriptor: rpd)?.endEncoding(); cb.present(d); cb.commit(); offShown = true
            }
            return
        }
        if offShown { offShown = false; lastFrame = -1 }                  // 戻った：すぐ描き直す
        let low = HyperLabState.wipeLow && !big                         // 低負荷：画素は半分・1 秒 60 コマ（右に重ねる大きな画面はそのまま）
        // 細かさの自動：動いている間だけ、持ち主が決めた細かさ（sceneK）で。0.5 秒止まったら元の細かさで描き直す
        let nowK = CACurrentMediaTime()
        if r.frameCount != seenFrame { seenFrame = r.frameCount; moveT = nowK }
        let moving = nowK - moveT <= 0.5
        let autoK: Double = moving ? HyperLabState.sceneK : 1
        HyperLabRenderer.fit(view, extra: max(0.5, (low ? 0.5 : 1) * autoK))
        // 静かモードの時は 30 コマ（画面の速さを割り切れる 30 以上のいちばん遅い速さ）
        let hz = max(60, view.window.flatMap { w -> Int? in
            #if os(macOS)
            return w.screen?.maximumFramesPerSecond
            #else
            return w.screen.maximumFramesPerSecond
            #endif
        } ?? 60)
        // ふだんは超球の窓と同じ「画面とそろう速さ」（144Hz で 60 にすると 2 回分・3 回分の見せ方がまざってガタつく）
        let fps = HyperLabState.quietNow && !big ? hz / max(1, hz / 30) : min(hz, max(1, HyperLabState.paneEvenFPS))
        if view.preferredFramesPerSecond != fps { view.preferredFramesPerSecond = fps }
        let sz = view.drawableSize
        // さんぽが止まっていて（コマが進まない）も、出したばかり・大きさが変わったばかりの 0.6 秒は描き直す（最初の 1 枚が乱れたまま残らないように）
        let now = CACurrentMediaTime()
        if sz != lastSize { sizeT = now }
        if (r.frameCount == lastFrame && sz == lastSize && now - sizeT > 0.6) || VideoExport.shared.proxyNow || HyperLabState.paneFreezeNow { return }
        guard sz.width >= 8, sz.height >= 8, let rpd = view.currentRenderPassDescriptor, let d = view.currentDrawable, let cb = r.queue.makeCommandBuffer() else { return }
        lastFrame = r.frameCount; lastSize = sz
        if moving { HyperLabState.sceneDrawT = nowK }
        r.encode(cb, rpd, view.colorPixelFormat, Int(sz.width), Int(sz.height))
        cb.present(d); cb.commit()
        var ls = r.poleLabels(aspect: Double(sz.width / max(1, sz.height)))   // 描いた時だけ（景色が変わった時）
        let en = HyperLabState.poleENNow
        if en { for i in ls.indices { ls[i].name = MapRenderer.poleNameToEN(ls[i].name) } }
        overlay?.serif = en; overlay?.update(ls)
    }
}
#if os(macOS)
struct WalkScenePane: NSViewRepresentable {
    var big = false
    final class Holder: HLPaneCtl { let wipe: WalkWipe; init(_ b: Bool) { wipe = WalkWipe(big: b); super.init(); keepR = true; r = wipe; wake = { ($0 as? WalkWipe)?.fresh = true } } }
    func makeCoordinator() -> Holder { Holder(big) }
    func makeNSView(context: Context) -> MTKView {
        let t0 = CACurrentMediaTime(); defer { HyperLabState.swapNote("作る景色の窓", since: t0, over: 0.002) }
        let v = MTKView(frame: .zero, device: HyperLabState.walkRendererGet?()?.device ?? MTLCreateSystemDefaultDevice())
        v.colorPixelFormat = .rgba16Float; v.colorspace = CGColorSpace(name: CGColorSpace.extendedSRGB)   // さんぽの窓と同じ（EDR）
        (v.layer as? CAMetalLayer)?.wantsExtendedDynamicRangeContent = true
        v.framebufferOnly = true; v.preferredFramesPerSecond = 60; v.delegate = context.coordinator.wipe
        let po = PoleOverlay(frame: v.bounds); po.autoresizingMask = [.width, .height]; v.addSubview(po); context.coordinator.wipe.overlay = po
        let c = context.coordinator; c.v = v; c.on = true; c.set(context.environment.hlPaneActive, linger: 0)
        return v
    }
    func updateNSView(_ v: MTKView, context: Context) { context.coordinator.set(context.environment.hlPaneActive, linger: HyperLabState.paneBusyNow ? 0 : 0.75) }
}
#else
struct WalkScenePane: UIViewRepresentable {
    var big = false
    final class Holder: HLPaneCtl { let wipe: WalkWipe; init(_ b: Bool) { wipe = WalkWipe(big: b); super.init(); keepR = true; r = wipe; wake = { ($0 as? WalkWipe)?.fresh = true } } }
    func makeCoordinator() -> Holder { Holder(big) }
    func makeUIView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: HyperLabState.walkRendererGet?()?.device ?? MTLCreateSystemDefaultDevice())
        v.colorPixelFormat = .bgra8Unorm; v.framebufferOnly = true; v.preferredFramesPerSecond = 60; v.delegate = context.coordinator.wipe
        let po = PoleOverlayIOS(frame: v.bounds); po.autoresizingMask = [.flexibleWidth, .flexibleHeight]; po.isUserInteractionEnabled = false; v.addSubview(po); context.coordinator.wipe.overlay = po
        let c = context.coordinator; c.v = v; c.on = true; c.set(context.environment.hlPaneActive, linger: 0)
        return v
    }
    func updateUIView(_ v: MTKView, context: Context) { context.coordinator.set(context.environment.hlPaneActive, linger: HyperLabState.paneBusyNow ? 0 : 0.75) }
}
#endif
/// シースルーの絵を出す窓（描くのは右の窓の renderer。同じコマで出す）
private func makeSeeView() -> MTKView {
    let v = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice()); v.colorPixelFormat = .bgra8Unorm; v.isPaused = true; v.enableSetNeedsDisplay = false
    v.framebufferOnly = true; HyperLabRenderer.seeView = v; return v
}
#if os(macOS)
struct SeePane: NSViewRepresentable {
    func makeNSView(context: Context) -> MTKView { makeSeeView() }
    func updateNSView(_ v: MTKView, context: Context) {}
}
#else
struct SeePane: UIViewRepresentable {
    func makeUIView(context: Context) -> MTKView { makeSeeView() }
    func updateUIView(_ v: MTKView, context: Context) {}
}
#endif
#if os(macOS)
/// 超球の窓の画面：スクロールを受ける（フリーカメラの寄る・引く）
final class HLPaneView: MTKView {
    var onScroll: ((Double) -> Bool)?
    override func scrollWheel(with e: NSEvent) {
        let k = e.hasPreciseScrollingDeltas ? 0.004 : 0.08
        if onScroll?(Double(e.scrollingDeltaY) * k) == true { return }
        super.scrollWheel(with: e)
    }
}
struct HyperPane: NSViewRepresentable {
    let side: HyperLabRenderer.Side; let st: HyperLabState; var overview = false; var motion = false; var wipe = false; var wipeMain = false; var wipeFirst = false
    func makeCoordinator() -> HLPaneCtl { HLPaneCtl() }
    func makeNSView(context: Context) -> MTKView {
        let t0 = CACurrentMediaTime(); defer { HyperLabState.swapNote("作る窓" + (side == .left ? "（左）" : overview ? "（地図）" : wipe ? "（ダイブ）" : "（右）"), since: t0, over: 0.002) }
        let v = HLPaneView(), st = st, overview = overview, motion = motion, wipe = wipe, wipeFirst = wipeFirst
        v.onScroll = { dy in                                              // フリーカメラ：スクロールで寄る・引く（ほかの時は今まで通り）
            // ショーカメラ D（ズーム）：ホイール・スワイプで寄る・引く（引きのスライダーと同じ値。離しても戻さない）
            if st.camShow && st.autoCam && st.showMode == 3 && !st.freeCam && st.diveThird && !overview && !motion && !wipeFirst && (st.diveT > 0.05 || wipe) {
                st.showDT = max(0, min(1, st.showDT - dy * 0.5)); st.bump(); return true
            }
            guard st.freeCam && st.diveThird && !overview && !motion && !wipeFirst && (st.diveT > 0.05 || wipe) else { return false }
            st.setFreeDist(st.freeDist * exp(-dy)); st.bump(); return true
        }
        let side = side, wipeMain = wipeMain
        context.coordinator.v = v
        let ctl = context.coordinator
        context.coordinator.make = { [weak v, weak ctl] in
            guard let v, let r = HyperLabRenderer(side: side, state: st, view: v, ms: overview ? HyperLabRenderer.mapMS(st) : nil) else { return nil }
            r.overview = overview; r.ovMotion = motion; r.diveWipe = wipe; r.wipeMain = wipeMain; r.wipeFirst = wipeFirst
            if overview { r.wantRemake = { [weak ctl] in DispatchQueue.main.async { ctl?.rebuild() } } }
            return r
        }
        context.coordinator.keepR = true; context.coordinator.wake = { ($0 as? HyperLabRenderer)?.bornT = CACurrentMediaTime() }   // 隠しても描き手を取っておく（見せ直す時に作り直さない）
        v.isPaused = true; v.isHidden = true
        context.coordinator.set(context.environment.hlPaneActive, linger: 0)
        return v
    }
    func updateNSView(_ v: MTKView, context: Context) { context.coordinator.set(context.environment.hlPaneActive, linger: st.paneBusy ? 0 : 0.75) }
}
#else
struct HyperPane: UIViewRepresentable {
    let side: HyperLabRenderer.Side; let st: HyperLabState; var overview = false; var motion = false; var wipe = false; var wipeMain = false; var wipeFirst = false
    func makeCoordinator() -> HLPaneCtl { HLPaneCtl() }
    func makeUIView(context: Context) -> MTKView {
        let v = MTKView(), st = st, side = side, overview = overview, motion = motion, wipe = wipe, wipeMain = wipeMain, wipeFirst = wipeFirst
        context.coordinator.v = v
        let ctl = context.coordinator
        context.coordinator.make = { [weak v, weak ctl] in
            guard let v, let r = HyperLabRenderer(side: side, state: st, view: v, ms: overview ? HyperLabRenderer.mapMS(st) : nil) else { return nil }
            r.overview = overview; r.ovMotion = motion; r.diveWipe = wipe; r.wipeMain = wipeMain; r.wipeFirst = wipeFirst
            if overview { r.wantRemake = { [weak ctl] in DispatchQueue.main.async { ctl?.rebuild() } } }
            return r
        }
        context.coordinator.keepR = true; context.coordinator.wake = { ($0 as? HyperLabRenderer)?.bornT = CACurrentMediaTime() }   // 隠しても描き手を取っておく（見せ直す時に作り直さない）
        v.isPaused = true; v.isHidden = true
        context.coordinator.set(context.environment.hlPaneActive, linger: 0)
        return v
    }
    func updateUIView(_ v: MTKView, context: Context) { context.coordinator.set(context.environment.hlPaneActive, linger: st.paneBusy ? 0 : 0.75) }
}
#endif
