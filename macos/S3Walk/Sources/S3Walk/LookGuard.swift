#if os(macOS)
import Foundation
import CoreGraphics
import ImageIO
import simd
/// 見た目の番人（--lookguard）：ノーマルモード（画質優先）の決まった場面を描いて、お手本の絵と 1 画素ずつくらべる。
///   --lookguard save … 今の見え方をお手本にする。あなたの設定を番人のフォルダに写して（設定は読むだけ。覚えない）、以後はその設定で描く
///   --lookguard      … お手本とくらべる。ちがった場面は くらべ/ に ならべた絵（左 お手本・中 今・右 ちがいを 8 倍）
///   フォルダは S3_LG_DIR（ふだんは S3Walk/見た目の番人）。S3_LG_TAG を付けると くらべ/ の絵の名前に足す
enum LookGuard {
    static let dir = ProcessInfo.processInfo.environment["S3_LG_DIR"] ?? (FileManager.default.homeDirectoryForCurrentUser.path + "/math-visualizations/macos/S3Walk/見た目の番人")
    struct Scene { let name: String; let w: Int; let h: Int; let kind: Int }
    /// kind：0 右の超球・1 ミラーボール・2 ダイブ・3 自分地図・4 下の地図・5 自分地図（アナの近く）
    static let scenes: [Scene] = [
        Scene(name: "右の超球", w: 1600, h: 852, kind: 0),
        Scene(name: "ミラーボール", w: 1600, h: 852, kind: 1),
        Scene(name: "ダイブ", w: 1600, h: 1020, kind: 2),
        Scene(name: "自分地図", w: 1156, h: 826, kind: 3),
        Scene(name: "下の地図", w: 1156, h: 1034, kind: 4),
        Scene(name: "自分地図_アナの近く", w: 1156, h: 826, kind: 5),
    ]
    static let warm = Int(ProcessInfo.processInfo.environment["S3_LG_WARM"] ?? "") ?? 3
    static func run(save: Bool) -> Int32 {
        let fm = FileManager.default
        let setURL = URL(fileURLWithPath: dir + "/設定.plist")
        try? fm.createDirectory(atPath: dir + "/お手本", withIntermediateDirectories: true)
        try? fm.createDirectory(atPath: dir + "/くらべ", withIntermediateDirectories: true)
        let prefs: [String: Any]
        if save {
            guard let d = UserDefaults(suiteName: "io.github.nonisgh.s3walk")?.dictionary(forKey: HyperLabState.saveKey),
                  let data = try? PropertyListSerialization.data(fromPropertyList: d, format: .xml, options: 0) else { print("✗ 設定が読めない"); return 1 }
            do { try data.write(to: setURL) } catch { print("✗ 設定を写せない"); return 1 }
            prefs = d
        } else {
            guard let data = try? Data(contentsOf: setURL),
                  let d = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] else { print("✗ お手本がまだない（--lookguard save で作る）"); return 1 }
            prefs = d
        }
        let tag = ProcessInfo.processInfo.environment["S3_LG_TAG"].map { "_" + $0 } ?? ""
        var lines: [String] = [], bad = 0
        for sc in scenes {
            guard let img = render(sc, prefs) else { lines.append("✗ \(sc.name)：描けない"); bad += 1; continue }
            let ref = dir + "/お手本/\(sc.name).png"
            if save {
                write(img, ref)
                // ゆれる所：同じ場面を あと 2 回描いて、1 回でもちがった画素（まわり 3 画素も）を覚える。くらべる時はそこを見ない
                var shake = [Bool](repeating: false, count: img.width * img.height)
                let p0 = pixels(img)
                for _ in 0..<2 { if let b = render(sc, prefs) { let pb = pixels(b); for i in 0..<shake.count where !shake[i] { let o = i * 4; if p0[o] != pb[o] || p0[o + 1] != pb[o + 1] || p0[o + 2] != pb[o + 2] { shake[i] = true } } } }
                shake = grow(shake, img.width, img.height, 3)
                let nShake = shake.filter { $0 }.count
                let mp = dir + "/お手本/\(sc.name)_ゆれる所.png"
                if nShake > 0, let m = maskImage(shake, img.width, img.height) { write(m, mp) } else { try? FileManager.default.removeItem(atPath: mp) }
                lines.append(String(format: "お手本：%@%@", sc.name, nShake > 0 ? String(format: "（ゆれる所 %.2f%% はくらべない）", Double(nShake) / Double(shake.count) * 100) : ""))
                continue
            }
            guard let a = read(ref) else { lines.append("✗ \(sc.name)：お手本の絵がない"); bad += 1; continue }
            guard a.width == img.width && a.height == img.height else { lines.append("✗ \(sc.name)：大きさがちがう"); bad += 1; continue }
            let c = compare(a, img, mask: read(dir + "/お手本/\(sc.name)_ゆれる所.png").map { pixels($0).enumerated().compactMap { $0.offset % 4 == 0 ? $0.element > 127 : nil } })
            let same = c.mean < 0.1 && c.pct < 0.05
            let msg = String(format: "%@ %@：%@（ちがい 平均 %.2f・最大 %d・8 より大きい画素 %.3f%%）", same ? "✓" : "△", sc.name, same ? "同じ" : "ちがう", c.mean, c.maxD, c.pct)
            lines.append(same ? msg : msg + " → くらべ/\(sc.name)\(tag).png")
            if !same { bad += 1; if let s = sideBySide(a, img, c.diff) { write(s, dir + "/くらべ/\(sc.name)\(tag).png") } }
        }
        let head = save ? "見た目の番人：お手本を作った" : (bad == 0 ? "見た目の番人：ノーマルモードの見た目は お手本と同じ" : "見た目の番人：\(bad) つの場面が お手本とちがう")
        let out = ([head] + lines).joined(separator: "\n")
        print(out)
        if !save { try? (out + "\n").write(toFile: dir + "/結果\(tag).txt", atomically: true, encoding: .utf8) }
        return bad == 0 ? 0 : 2
    }
    /// 場面を 1 枚描く。設定は毎回まっさらな入れ物に当てはめる（覚えない）
    static func render(_ sc: Scene, _ prefs: [String: Any]) -> CGImage? {
        let st = HyperLabState(); st.noSave = true
        st.apply(prefs)
        st.m1Mode = false                                              // 番人が見るのはノーマルモード
        if ProcessInfo.processInfo.environment["S3_MAPHALF"] != nil { st.mapWireHalf = true }   // くらべ用：地図の線をあらく
        if sc.kind == 1 { st.cutOn = true; st.cutKind = 3; st.moonCarve = true; st.moonCarve4D = false }
        let ov = sc.kind >= 3
        guard let r = HyperLabRenderer(side: .right, state: st, view: nil, ms: ov ? HyperLabRenderer.mapMS(st) : nil) else { return nil }
        r.clockOverride = 100
        if sc.kind >= 2 {
            let p = sc.kind == 5 ? simd_normalize(SIMD4<Double>(0.05, 0.25, 0.04, 0.96)) : simd_normalize(SIMD4<Double>(0.05, 1, 0.04, 0.06))
            func clean(_ v: SIMD4<Double>, _ o: [SIMD4<Double>]) -> SIMD4<Double> { var t = v; for q in o { t -= q * simd_dot(t, q) }; return simd_normalize(t) }
            let f = clean(SIMD4(0, 0, 0, 1), [p]), rr = clean(SIMD4(1, 0, 0, 0), [p, f]), uu = clean(SIMD4(0, 0, 1, 0), [p, f, rr])
            r.walkOverride = { .init(trail: [], pos: p, fwd: f, vR: rr, vU: uu, vL: f) }
            st.diveT = 1; st.diveOn = true; st.diveManual = true
            if ov { r.overview = true; r.ovMotion = sc.kind == 4; r.domOverride = 1 }
        }
        st.bump()
        // 作った直後は 取っておく物の準備が追いつかないことがあるので、何枚か描いて落ち着いてから写す（同じ時刻のまま）
        for _ in 0..<warm { _ = r.image(sc.w, sc.h) }
        return r.image(sc.w, sc.h)
    }
    static func write(_ img: CGImage, _ path: String) {
        guard let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
    }
    static func read(_ path: String) -> CGImage? {
        guard let s = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(s, 0, nil)
    }
    static func pixels(_ img: CGImage) -> [UInt8] {
        let w = img.width, h = img.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        buf.withUnsafeMutableBytes { p in
            if let ctx = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
        }
        return buf
    }
    /// ちがい：平均（0〜255）・いちばん大きいちがい・8 より大きくちがう画素の割合（%）と、ちがいを 8 倍にした絵
    /// 白い所がゆれる所の絵
    static func maskImage(_ m: [Bool], _ w: Int, _ h: Int) -> CGImage? {
        var buf = [UInt8](repeating: 255, count: w * h * 4)
        for i in 0..<m.count where !m[i] { buf[i * 4] = 0; buf[i * 4 + 1] = 0; buf[i * 4 + 2] = 0 }
        var img: CGImage?
        buf.withUnsafeMutableBytes { p in if let ctx = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) { img = ctx.makeImage() } }
        return img
    }
    /// まわり r 画素まで広げる
    static func grow(_ m: [Bool], _ w: Int, _ h: Int, _ r: Int) -> [Bool] {
        var a = m
        for _ in 0..<r {
            var b = a
            for y in 0..<h { for x in 0..<w where a[y * w + x] {
                if x > 0 { b[y * w + x - 1] = true }; if x < w - 1 { b[y * w + x + 1] = true }
                if y > 0 { b[(y - 1) * w + x] = true }; if y < h - 1 { b[(y + 1) * w + x] = true }
            } }
            a = b
        }
        return a
    }
    static func compare(_ a: CGImage, _ b: CGImage, mask: [Bool]? = nil) -> (mean: Double, maxD: Int, pct: Double, diff: CGImage?) {
        let pa = pixels(a), pb = pixels(b), w = a.width, h = a.height, n = w * h
        var sum = 0.0, mx = 0, over = 0, seen = 0
        var dimg = [UInt8](repeating: 255, count: n * 4)
        let mk = mask?.count == n ? mask : nil
        for i in 0..<n {
            let o = i * 4
            if let mk, mk[i] { dimg[o] = 0; dimg[o + 1] = 0; dimg[o + 2] = 60; continue }   // ゆれる所（青っぽく）
            seen += 1
            let d0 = abs(Int(pa[o]) - Int(pb[o])), d1 = abs(Int(pa[o + 1]) - Int(pb[o + 1])), d2 = abs(Int(pa[o + 2]) - Int(pb[o + 2]))
            let d = max(d0, max(d1, d2))
            sum += Double(d0 + d1 + d2) / 3
            if d > mx { mx = d }
            if d > 8 { over += 1 }
            let v = UInt8(min(255, d * 8))
            dimg[o] = v; dimg[o + 1] = v; dimg[o + 2] = v
        }
        var di: CGImage?
        dimg.withUnsafeMutableBytes { p in
            if let ctx = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) { di = ctx.makeImage() }
        }
        let m = Double(max(1, seen))
        return (sum / m, mx, Double(over) / m * 100, di)
    }
    /// ならべた絵：左 お手本・中 今・右 ちがい（8 倍）
    static func sideBySide(_ a: CGImage, _ b: CGImage, _ d: CGImage?) -> CGImage? {
        let w = a.width, h = a.height, gap = 8
        guard let ctx = CGContext(data: nil, width: w * 3 + gap * 2, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w * 3 + gap * 2, height: h))
        ctx.draw(a, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(b, in: CGRect(x: w + gap, y: 0, width: w, height: h))
        if let d { ctx.draw(d, in: CGRect(x: (w + gap) * 2, y: 0, width: w, height: h)) }
        return ctx.makeImage()
    }
}
#endif
