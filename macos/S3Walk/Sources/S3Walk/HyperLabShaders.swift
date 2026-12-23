// 超球の窓の Metal：頂点と定数の形（シェーダーの V・U・HR と同じ並び）とシェーダー
import SwiftUI
import MetalKit
import CoreVideo

/// 描く頂点：位置・法線・色（w は透明度）
struct HLVert { var p: SIMD4<Float>; var n: SIMD4<Float>; var c: SIMD4<Float> }
/// 描く時の定数：key・rim は照り返しライトの向き（カメラについて回る）、camR・camU はカメラの右・上（グレアの帯）、g は（光沢・グレア・光を当てる・未使用）
/// 右の殻の毎コマの定数（シェーダーの HR）
struct HLRight { var m4 = matrix_identity_float4x4; var q = SIMD4<Float>(1, 1, 3.8, 1.55); var r = SIMD4<Float>(1.35, 48, 0, 0); var d = SIMD4<Float>(0.6, 0, 0, 0); var e = SIMD4<Float>(0, 0, 0, 0); var s = SIMD4<Float>(0, 0, 0, 0); var t = SIMD4<Float>(0, 0, 0, 0); var f = SIMD4<Float>(0, 0, 0, 0)
    var a0 = SIMD4<Float>(0, 0, 0, 0), a1 = SIMD4<Float>(0, 0, 0, 0), a2 = SIMD4<Float>(0, 0, 0, 0), a3 = SIMD4<Float>(0, 0, 0, 0), n = SIMD4<Float>(0, 0, 0, 0), v = SIMD4<Float>(0, 0, 0, 0), ey = SIMD4<Float>(0, 0, 1, 0), fd = SIMD4<Float>(0, 0, 0, 0), ms = SIMD4<Float>(1, 0, 0, 0), cz = SIMD4<Float>(0, 0, 0, 0), bc = SIMD4<Float>(0, 0, 0, 0), hp = SIMD4<Float>(0, 0, 0, 1), gf = SIMD4<Float>(0, 0, 0, 0), tr = SIMD4<Float>(0, 0, 0, 0), fl = SIMD4<Float>(0, 0, 0, 0), sm = SIMD4<Float>(0, 0, 0, 0) }   // fl：切り口をまっすぐ（x 強さ・y 刃の軸・z 刃の位置）   // bc.x：地平球の強さ、bc.y：4D の地上（1）、bc.z：その目の高さ（半径の倍）、hp：自分のいる所（S³ の点）、gf：4D の目の見る向き、tr：4D の目へ動かす分（回したあとに足す）   // a0〜a3：予定の道の矢印の明かり（S³ の点。強さは t.w）   // f：進む向き（S³ の接する向き。ヘッドライト）   // s：自分のいる所（S³ の点）、t.x：その近くを濃くする強さ（下の HR と同じ）
/// 名前の札の頂点（位置・文字の絵の座標）
struct HLLabelVert { var p: SIMD4<Float>; var uv: SIMD4<Float> }
struct HLCometVert { var p: SIMD4<Float>; var q: SIMD4<Float>; var c = SIMD4<Float>(1, 1, 1, 1) }
extension HLCometVert {
    /// 板の頂点：場所 p、板の上の位置 x・y、q の残り z・w、色。型を書いた関数を通す（SIMD4(...) の中に長い式を書くと、型の推論だけで 1 か所数秒かかる）
    static func at(_ p: SIMD3<Double>, _ x: Double, _ y: Double, _ z: Float, _ w: Float, _ col: SIMD4<Float>) -> HLCometVert {
        let pf = SIMD3<Float>(p)
        return HLCometVert(p: SIMD4<Float>(pf, 1), q: SIMD4<Float>(Float(x), Float(y), z, w), c: col)
    }
}
/// 4D の切り口の球（シェーダーの SL）：inv は回した後の 4D → 物体の 4D、loc は右の 3D → 球の向き、a は（R・切る位置 c・切る軸・層の数）、b は（いちばん内の θ・θ の間・帯の半分の幅・半球）
struct HLSlice { var inv = matrix_identity_float4x4; var loc = matrix_identity_float4x4; var a = SIMD4<Float>(0, 0, 3, 2); var b = SIMD4<Float>(0, 0.1, 0.28, 0); var k = SIMD4<Float>(0, 0, 0, 0); var m = SIMD4<Float>(0, 0, 0, 0); var e = SIMD4<Float>(1, 0, 0, 0); var f = SIMD4<Float>(0, 0, 0, 0); var g = SIMD4<Float>(1, 0, 0, 0) }   // g.x：表と裏の明るさの差をどれだけ付けるか（1 ふつう … 0 同じ明るさ。面がぺらぺらで 2 枚が重なる時）。e・f：超球を詰めた時の内側の切り口（e.x 濃さ・e.y 内核の演出・e.z 時刻・e.w 脈の速さ、f.x 外の R・f.y ゆらぎ）。f.z：リボンの帯の塗りの濃さ（0 はふつう）。f.w：色の場の濃さ（刃が緯度の殻とどれだけ平行か）。k.x：すける（宇宙モード）、k.y：描く面（0 奥の面・1 手前の面）
/// 左の輪 1 本（シェーダーの RI）
struct HLRing { var a: SIMD4<Float>; var c: SIMD4<Float>; var b = SIMD4<Float>(0, 0, 0, 0); var d = SIMD4<Float>(0, 0, 0, 0) }   // d：だ円の 2 本目の半径の向き・管の太さ（4 軸（斜め））   // b.xyz：傾けたあとに足す中心のずれ（投影（回転）のつぶす戻り）
struct HLUni {
    var mvp = matrix_identity_float4x4; var model = matrix_identity_float4x4
    var eye = SIMD4<Float>(0, 0, 5, 1), key = SIMD4<Float>(0, 0, 1, 0), rim = SIMD4<Float>(0, 0, -1, 0)
    var camR = SIMD4<Float>(1, 0, 0, 0), camU = SIMD4<Float>(0, 1, 0, 0), g = SIMD4<Float>(1, 1, 1, 0)
    var cut = SIMD4<Float>(0, 0, 0, 0)                                // 断面カット：（0 なし・1 画面に固定・2 物体に固定・3 平面、中心の角、開きの半分）
    var cutN = SIMD4<Float>(0, 0, 1, 0)                               // 平面で切る：平面の向き（xyz）と位置（w）。向きの側（手前）を消す
    var halo = SIMD4<Float>(0, 0, 0, 0)                               // 地図のカーソルのまわりを薄くする（画素の位置 xy・半径 z・強さ w）
    var hv = SIMD4<Float>(0, 0, 0, 0)                                 // ヘビーモードの殻：x 入り切り・y 斜めの濃さ（h.t.z）・z ふち（h.r.z）を画素ごとに。w：ダイブ画面の地平線の陰影の強さ
    var sa = SIMD4<Float>(0, 0, 0, 0), sb = SIMD4<Float>(0, 0, 0, 0), sd = SIMD4<Float>(0, 0, 0, 0)   // 赤星・紫星までの視線を開ける（画素の位置 xy・半径 z・強さ w）、sd：カメラから星までの距離
    var ellX = SIMD4<Float>(0, 0, 0, 0), ellY = SIMD4<Float>(0, 0, 0, 0), ellZ = SIMD4<Float>(0, 0, 0, 0)   // だ円体でえぐる：xyz ＝ 軸 × √係数 ／ r（えぐる形の中の点 q ＝ 3 つの内積。|q| ＜ 1 が中）。ellX.w ＝ 1 で使う
    var hb = SIMD4<Float>(0, 0, 0, 0)
    var mcN = SIMD4<Float>(0, 0, 0, 0)                                // えぐりまくる：x 残した穴の数（最大 16）・y 今のえぐる球も本当にくいこんでいるか（1）
    var mc: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) = (SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0))   // 残した穴 1 つに 4 つ：中心と半径・だ円体の 3 本（ellX・Y・Z と同じ形）                                 // 殻の半分だけ描く：xyz 殻の中心、w 0 全部・1 奥の半分だけ・2 手前の半分だけ（切り口がこちらを向いている時の重ね順）
    // 超広角（魚眼）：fish.x 混ぜる割合（0 ならふつうの遠近）・y 角度 1 ラジアンの画面での長さ・z ふつうの遠近の 1 ／ tan（視野の半分）・w 横÷縦、fishL.x 描く角度の限り、vw カメラの向き、post 仕上げのずらし
    var fish = SIMD4<Float>(0, 0, 0, 1), fishL = SIMD4<Float>(3, 0, 0, 0)
    var vw = matrix_identity_float4x4, post = matrix_identity_float4x4
    var me = SIMD4<Float>(0, 0, 0, 1)                                    // 風景花火：今いる所（S³ の上、長さ 1）
}

let hlShader = """
#include <metal_stdlib>
using namespace metal;
struct V { float4 p; float4 n; float4 c; };
struct U { float4x4 mvp; float4x4 model; float4 eye; float4 key; float4 rim; float4 camR; float4 camU; float4 g; float4 cut; float4 cutN; float4 halo; float4 hv; float4 sa; float4 sb; float4 sd; float4 ellX; float4 ellY; float4 ellZ; float4 hb; float4 mcN; float4 mc[64]; float4 fish; float4 fishL; float4x4 vw; float4x4 post; float4 me; };
// 3D の点 → 画面。ふつうは遠近、超広角は魚眼（等距離射影：画面の真ん中からの長さ ＝ 見る向きからの角度）
// 前（−z）からの角度。atan2(l, −z) は、ちょうど真横（z ＝ 0）で逆の向きを返すことがあるので使わない
inline float fishTh(float l, float z) { return 1.57079633 + atan(z / max(l, 1e-9)); }
inline float2 fishDir(float3 v, constant float4& f) {
    float l = length(v.xy), th = fishTh(l, v.z), r = th * f.y;
    if (f.x < 1.0) r = mix(tan(min(th, 1.45)) * f.z, r, f.x);
    float2 n = l > 1e-9 ? v.xy / l * r : float2(0.0);
    return float2(n.x / f.w, n.y);
}
inline float4 proj(constant U& u, float4 P) {
    if (u.fish.x <= 0.0) {
        float4 c = u.mvp * P;
        if (u.fishL.y > 0.0) c.z = 1.001001 * (1.0 - 0.1 / max(length(P.xyz - u.eye.xyz), 1e-6)) * c.w;   // 360° の写真：近すぎる物を、面の向きでなく目からの距離で切る（6 面のつなぎ目でずれない）
        return c;
    }
    float3 v = (u.vw * P).xyz; float d = max(length(v), 1e-6), th = fishTh(length(v.xy), v.z);
    float z = 1.001001 * (1.0 - 0.1 / d);
    z = min(z, (u.fishL.x - th) * 20.0);                                // 描く角度の限りより後ろは、画面の手前の外へ（切り落とす。真うしろをまたぐ三角形が画面を横切らない）
    return u.post * float4(fishDir(v, u.fish) * d, z * d, d);
}
// 地図のカーソルのまわり（u.halo：画素の位置 xy・半径 z・強さ w）：殻と網目だけをやわらかく薄くする（黒く塗らないので、奥の星や空間は見える）
// 赤星・紫星までの視線を開ける：星のまわりの画面で、星より手前の殻と網目を薄くする（星の奥はそのまま）
inline float sightK(float2 px, float3 wp, constant U& u) {
    float k = 1.0, d = distance(wp, u.eye.xyz);
    if (u.sd.z > 0.0) k *= smoothstep(u.sd.z * 0.15, u.sd.z, d);        // カメラが通り抜ける殻は、手前で溶かす（通る瞬間に画面全体の色が飛ばない）
    if (u.sa.w > 0.0 && d < u.sd.x) k *= 1.0 - u.sa.w * (1.0 - smoothstep(u.sa.z * 0.35, u.sa.z, distance(px, u.sa.xy)));
    if (u.sb.w > 0.0 && d < u.sd.y) k *= 1.0 - u.sb.w * (1.0 - smoothstep(u.sb.z * 0.35, u.sb.z, distance(px, u.sb.xy)));
    return k;
}
// ポリゴンカット：超球の上の点（物体の 4D の座標）を押した時の向き・遠近で写して、押した時のくさびの中か（画素ごとに切るので、どの向きでもふちがまっすぐ）
// 殻の半分だけ描く（u.hb）：中心から見てカメラの側（手前）か、その反対（奥）か（線用。面は法線で本当の輪郭で分ける halfCutN）
inline bool halfCut(float3 wp, constant U& u) {
    if (u.hb.w < 0.5) return false;
    bool front = dot(wp - u.hb.xyz, u.eye.xyz - wp) > 0.0;
    return u.hb.w < 1.5 ? front : !front;
}
inline bool halfCutN(float3 wp, float3 n, constant U& u) {
    if (u.hb.w < 0.5) return false;
    float3 out = wp - u.hb.xyz; if (dot(n, n) < 1e-12) n = out;
    float sg = dot(n, out) >= 0.0 ? 1.0 : -1.0;                       // 法線を外向きにそろえる（4D で回した殻でも、網目の向きは殻ごとに一定）
    bool front = sg * dot(n, u.eye.xyz - wp) > 0.0;
    return u.hb.w < 1.5 ? front : !front;
}
inline float haloK(float2 px, constant U& u) {
    if (u.halo.w <= 0.0) return 1.0;
    return 1.0 - u.halo.w * (1.0 - smoothstep(u.halo.z * 0.45, u.halo.z, distance(px, u.halo.xy)));
}
struct O { float4 pos [[position]]; float3 n; float3 wp; float4 c; float2 ph; float hole [[flat]]; };   // ph：芯の面のまわりの角度をはかる 2 本の成分（物体に固定の断面カット。画素ごとに atan2）、hole：このポリゴンを抜く
// 断面カットの芯 s（0 W-X・1 W-Y・2 W-Z・3 X-Y・4 X-Z・5 Y-Z）の角度の面の成分（−P, Q）：atan2(y, x) が角度。芯 W-Y は殻の経度（x ＝ −cosφ、z ＝ sinφ）と同じ。
//   HyperLabState.spinePQ と同じ表。頂点の角度を補間すると、角度の継ぎ目（±180°）をまたぐ三角形で切り口がずれるので、成分を補間して画素ごとに atan2
inline float2 cutPQ(float4 b, float s) { int k = clamp(int(s + 0.5), 0, 5), p = (k == 0 || k == 4) ? 1 : (k == 3 ? 2 : 0), q = k <= 1 ? 2 : (k == 2 ? 1 : 3); return float2(-b[p], b[q]); }
vertex O hlv(uint vid [[vertex_id]], constant V* vs [[buffer(0)]], constant U& u [[buffer(1)]]) {
    V v = vs[vid]; O o; o.hole = 0.0; float4 w = u.model * float4(v.p.xyz, 1.0);
    o.pos = proj(u, w); o.wp = w.xyz; o.n = (u.model * float4(v.n.xyz, 0.0)).xyz; o.c = v.c; o.ph = float2(0.0); return o;
}
float4 lightHL(float3 nIn, float3 wp, float4 c, float roughAdd, constant U& u);
// 左の輪（細い管）：1 本の型（cos u, sin u, cos v, sin v）を、輪ごとの半径 ρ・高さ h・管の太さで GPU が組み立てる（Z-W を動かしても CPU で作り直さない）
struct RI { float4 a; float4 c; float4 b; float4 d; };                            // a：ρ・h・管の太さ、c：色
vertex O ringv(uint vid [[vertex_id]], uint iid [[instance_id]], const device float4* m [[buffer(0)]], constant U& u [[buffer(1)]], const device RI* ri [[buffer(2)]]) {
    float4 q = m[vid]; RI r = ri[iid];
    float3 n = float3(q.z * q.x, q.z * q.y, q.w), p = float3(r.a.x * q.x, r.a.x * q.y, r.a.y) + n * r.a.z;
    if (r.a.w < -50.0) {                                                 // 4 軸（斜め）：だ円の太い管。中心 b.xyz、半径の向き a.xyz・d.xyz、管の太さ d.w
        float3 e1 = r.a.xyz, e2 = r.d.xyz, t = -e1 * q.y + e2 * q.x, pn = cross(e1, e2);
        if (length(pn) < 1e-6) { pn = cross(t, float3(0.0, 0.0, 1.0)); if (length(pn) < 1e-6) pn = cross(t, float3(1.0, 0.0, 0.0)); }   // 真横から見て線になる時
        pn = normalize(pn); float3 m = normalize(cross(t, pn) + 1e-9);
        if (dot(m, e1 * q.x + e2 * q.y) < 0.0) m = -m;                  // 外向き
        n = q.z * m + q.w * pn; p = e1 * q.x + e2 * q.y + n * r.d.w;
    } else if (r.a.w < -10.5) {                                          // 投影（回転）で x を z に化けさせた時：輪の束ごと y 軸のまわりに傾ける（t ＝ −11 − a.w）
        float t = -11.0 - r.a.w, ct = cos(t), st = sin(t);
        p = float3(ct * p.x + st * p.z, p.y, -st * p.x + ct * p.z); n = float3(ct * n.x + st * n.z, n.y, -st * n.x + ct * n.z);
    } else if (r.a.w < -0.5) {                                           // 投影（回転）：輪の束ごと x 軸のまわりに傾ける（t ＝ −1 − a.w ＝ Z-W の角。見えない z は y の向きを借りる）
        float t = -1.0 - r.a.w, ct = cos(t), st = sin(t);
        p = float3(p.x, ct * p.y - st * p.z, st * p.y + ct * p.z); n = float3(n.x, ct * n.y - st * n.z, st * n.y + ct * n.z);
        if (r.d.x != 0.0) {                                              // z を y の所ではなく、右の z に合わせた向きに出す時：z(w) のまわりに d.x だけ回す（輪は z(w) のまわりで丸いので、傾きの向きだけが変わる）
            float cp = cos(r.d.x), sp = sin(r.d.x);
            p = float3(cp * p.x - sp * p.y, sp * p.x + cp * p.y, p.z); n = float3(cp * n.x - sp * n.y, sp * n.x + cp * n.y, n.z);
        }
    } else if (r.a.w > 2.5) {                                            // 経度（β）：z の両極を通る大きな輪。xy の輪を立てて（xz へ）、z のまわりに回す。a.w − 3 ＝ 4 × 軸（0 z・1 x・2 y）＋ 回す角
        float t = r.a.w - 3.0, ax = floor(t / 4.0), ph = t - 4.0 * ax, cp = cos(ph), sp = sin(ph); float3 p1 = float3(p.x, -p.z, p.y), n1 = float3(n.x, -n.z, n.y);
        p = float3(cp * p1.x - sp * p1.y, sp * p1.x + cp * p1.y, p1.z); n = float3(cp * n1.x - sp * n1.y, sp * n1.x + cp * n1.y, n1.z);
        if (ax > 1.5) { p = p.xzy; n = n.xzy; } else if (ax > 0.5) { p = p.zxy; n = n.zxy; }   // 殻の輪と同じ入れかえ：y・x の両極を通る輪
    } else if (r.a.w > 1.5) { p = p.xzy; n = n.xzy; } else if (r.a.w > 0.5) { p = p.zxy; n = n.zxy; }   // 4 方向・軸の色：y・x の軸のまわりの輪
    p += r.b.xyz;                                                        // 中心のずれ（ふだんは 0）
    O o; o.hole = 0.0; float4 w = u.model * float4(p, 1.0); o.pos = proj(u, w); o.wp = w.xyz; o.n = (u.model * float4(n, 0.0)).xyz; o.c = r.c; o.ph = float2(0.0);
    if (r.b.w > 0.5) {                                                   // 両方（新）の遠近：カメラの向きで奥の側ほど暗く（b.w ＝ 球の半径）
        float k = clamp(dot(w.xyz, normalize(u.eye.xyz)) / r.b.w, -1.0, 1.0);
        o.c.rgb *= mix(0.2, 1.0, 0.5 + 0.5 * k);
    }
    return o;
}
// 右の殻（GPU で 4D の回転・遠近）：元の点（層ごとに緯度 × 経度の 4D の点）は 1 度だけ送り、回す行列だけを毎コマ渡す。
//   法線はとなりの点を同じように写して求める。4D の裏側（4D の視点から見て奥の半分）は暗く・くすませる（ウェブ版の「裏側を暗く」）
struct HR { float4x4 m4; float4 q; float4 r; float4 d; float4 e; float4 s; float4 t; float4 f; float4 a0; float4 a1; float4 a2; float4 a3; float4 n; float4 v; float4 ey; float4 fd; float4 ms; float4 cz; float4 bc; float4 hp; float4 gf; float4 tr; float4 fl; float4 sm; };   // v：地図の殻の立体感（x 強さ・yzw 光の向き）、ey：xyz は地図ではカメラの向き・ダイブではカメラの場所、w は升の大きさ。fd：遠くの線と殻を消す（x 強さ・y 始まり・z 終わりの距離）   // a0〜a3：矢印の明かり   // f：進む向き（ヘッドライト）   // s：自分のいる所（S³ の点）、t.x：その近くの殻・網目を濃くする強さ（selfK）
// 自分のいる所の近さ（0〜1）：S³ の上の角度で 0.15 以内は 1、0.6 で 0 へ（殻が自分のそばを通り過ぎる時に浮かぶ）
// ヘッドライト（h.t.y）：自分のいる所から S³ の上で遠いほど暗く（0.35 で 1、1.6 で 0.4 倍）。ダイブの景色の時だけ
inline float headK(float4 b, constant HR& h) {
    if (h.t.y <= 0.0) return 1.0;
    float4 p = b / h.r.x; float cs = clamp(dot(p, h.s), -1.0, 1.0), a = acos(cs);
    // 夜道のヘッドライト：まわりはぼんやり、進む向きの前の方は遠くまで照らす（光のすじ）。横と後ろは暗く
    float4 t = p - h.s * cs; float tl = length(t), ahead = tl > 1e-5 ? dot(t / tl, h.f) : 1.0;
    float around = 1.0 - smoothstep(0.3, 1.1, a);
    float beam = smoothstep(0.55, 0.92, ahead) * (1.0 - smoothstep(0.9, 2.4, a));
    return mix(1.0, 0.42 + 0.58 * max(around, beam), h.t.y);
}
// 矢印の明かり（h.t.w）：予定の道の矢印のそば（S³ の上で 0.16 以内）の殻・網目をほんのり明るく（矢印が道を照らす）
inline float arrowK(float4 b, constant HR& h) {
    if (h.t.w <= 0.0) return 0.0; float4 p = b / h.r.x; float k = 0.0;
    float4 a[4] = { h.a0, h.a1, h.a2, h.a3 };
    for (int i = 0; i < 4; i++) { if (dot(a[i], a[i]) < 0.5) continue; float g = acos(clamp(dot(p, a[i]), -1.0, 1.0)); k = max(k, 1.0 - smoothstep(0.03, 0.16, g)); }
    return k * h.t.w;
}
inline float selfK(float4 b, constant HR& h) { if (h.t.x <= 0.0) return 0.0; float a = acos(clamp(dot(b / h.r.x, h.s), -1.0, 1.0)); return h.t.x * (1.0 - smoothstep(0.15, 0.6, a)); }   // e：4D の遠近（x かすみ・y ぼかし の強さ）    // q：色の倍率・透明度・camW・SCALE、r：R・網目の細かさ M、d.x：遠近の下限（ふだん 0.6、ダイブで近づく時は小さく）
// 4D の奥行き：見る人の 4 次元の視線（w′）に沿って、手前（＋R）0 〜 奥（−R）1。物体の w 軸ではなく、回したあとの w′（見る向き）で測る
inline float dep4(float vw, constant HR& h) { return clamp((h.r.x - vw) / (2.0 * h.r.x), 0.0, 1.0); }
// 赤玉・紫玉の間を透かす（h.e.w）：軸（h.d.w。0 x・1 y・2 z・3 w）の両端のまわりだけ残して、間の殻を透明に
inline float ballK(float4 b, constant HR& h) { if (h.e.w <= 0.0) return 1.0; return mix(1.0, max(0.07, smoothstep(0.80, 0.96, abs(b[int(h.d.w)]) / h.r.x) * (1.0 + 0.9 * h.e.w)), h.e.w); }   // 間の殻も消しきらず、うっすら残す（表と裏が入れかわる所が見える）
// 赤と紫が重なる所（h.fd.y）：いちばん内側の殻の面は重なって平らな桃色の円盤になるので、面だけ透明に（線の立体は残す。中が見える）
inline float coreK(float4 b, constant HR& h) { return h.fd.x > 0.0 || h.fd.y <= 0.0 ? 1.0 : 1.0 - h.fd.y * 0.94 * smoothstep(0.78, 0.92, abs(b.w) / h.r.x); }
// 赤玉・紫玉のまわりの殻：遠くても消さない（暗くすると、黒い穴に見える）
inline float poleKeep(float4 b, constant HR& h) { return smoothstep(0.62, 0.86, abs(b.w) / h.r.x); }
// 地平球（h.bc.x）：ダイブの間、自分のいる所（h.hp）から 90° より先を隠す（78°〜90° でなめらかに薄く）
inline float hzA(float4 b, constant HR& h) {
    if (h.bc.x <= 0.0 && h.bc.y <= 0.0) return 1.0;
    float l = length(b); if (l < 1e-6) return 1.0;
    float4 p = b / l; float c = dot(p, h.hp), a = 1.0;
    if (h.bc.x > 0.0) a *= 1.0 - h.bc.x * (1.0 - smoothstep(0.0, 0.2, c));
    // 4D の地上：目（自分のいる所の bc.z 倍の所）から見て、惑星の中身の向こう（地平線の先：cos ＜ 1／bc.z）は見えない。目の前の 70° より外も描かない
    if (h.bc.y > 0.0) { float4 q = p - h.hp * h.bc.z; float fr = dot(q, h.gf) / max(1e-5, length(q)); a *= 1.0 - h.bc.y * (1.0 - smoothstep(1.0 / h.bc.z - 0.003, 1.0 / h.bc.z + 0.003, c) * smoothstep(0.25, 0.4, fr)); }   // bc.y：地上へ入った割合
    return a;
}
// 4D の地上の空気：目からの距離（地平線までを 0〜1）で遠くほど空の色にかすみ、地平線ぎわは明るいふち（大気を斜めに長く通る光）。近くは少し明るく
inline float3 gAir(float4 b, float3 col, constant HR& h) {
    if (h.bc.y <= 0.0) return col;
    float l = length(b); if (l < 1e-6) return col;
    float4 p = b / l; float H = h.bc.z, dn = clamp(length(p - h.hp * H) / sqrt(max(1e-4, H * H - 1.0)), 0.0, 1.0);
    float lim = 1.0 - smoothstep(0.0, 0.06, dot(p, h.hp) - 1.0 / H);
    float3 c = col * (1.0 + 0.3 * (1.0 - dn));
    c = mix(c, float3(0.16, 0.27, 0.50), 0.6 * pow(dn, 1.6));
    c += float3(0.45, 0.62, 1.0) * 0.4 * lim;
    return mix(col, c, h.bc.y);
}
// なめらか（境目なしの球面。h.sm：x 入り切り・y くすみ・z 暗さ）の色：4 軸の色まぜ。座標の 2 乗の重みで x 赤・y 緑・z 青・w 紫をまぜる。
//   ＋の側はあざやか、−の側はくすませて（k）少し暗く（d）。色は Swift の smoothCol と同じ
inline float3 smoothCol(float4 p, float k, float d) {
    float3 o = float3(0.0);
    for (int i = 0; i < 4; i++) {
        float3 c = i == 0 ? float3(1.0, 0.365, 0.424) : i == 1 ? float3(0.239, 0.863, 0.518) : i == 2 ? float3(0.337, 0.659, 1.0) : float3(0.690, 0.486, 1.0);
        if (p[i] < 0.0) { float L = dot(c, float3(0.299, 0.587, 0.114)); c = mix(c, float3(L), k) * d; }
        o += c * p[i] * p[i];
    }
    float Lo = dot(o, float3(0.299, 0.587, 0.114));                    // まぜると白っぽくなるので、色みを少し強める
    return max(float3(0.0), mix(float3(Lo), o, 1.4));
}
inline float3 hproj(float4 b, constant HR& h) {
    float4 v = h.m4 * (b * (1.0 - h.ms.w)) + h.tr; float s = h.q.z / max(h.d.x, h.q.z - v.w) * h.q.w; float3 P = v.xyz * s;
    if (h.fl.x > 0.0) { int a = int(h.fl.y + 0.5); P[a] -= h.fl.x * h.fl.z * (s - h.q.w); }   // 切り口をまっすぐ：刃の向きにだけ w の遠近の広がりを戻す（殻は丸いまま横にすべる）
    return P;
}   // ms.w：超球の内側の殻（半径を 1 − ms.w 倍）
// 内核の演出（h.cz：x 強さ 0〜1・y 時刻・z 脈の速さ（回／秒）・w ゆらぎの大きさ）：R が小さい殻ほど、焼けた鉄の色・かげろうのようにゆらぐ網目・脈打つ明るさ
inline float chaosN(float4 b, constant HR& h) { float t = h.cz.y; return sin(dot(b.xyz, float3(7.1, 5.3, 6.7)) * 2.6 + t * 5.5) * sin(dot(b.yzw, float3(4.3, 6.1, 5.2)) * 2.2 - t * 3.7); }
inline float3 hprojC(float4 b, constant HR& h) { float3 P = hproj(b, h); return h.cz.w > 0.0 ? P * (1.0 + h.cz.w * chaosN(b, h)) : P; }
inline float3 heatCol(float t) {                                       // 0 暗い赤 → だいだい → 1 黄色（地球のマントル → 外核 → 内核）
    float3 a = float3(0.59, 0.08, 0.04), b = float3(0.9, 0.27, 0.08), c = float3(1.0, 0.59, 0.16), d = float3(1.0, 0.84, 0.47);
    float s = clamp(t, 0.0, 1.0) * 3.0; return s < 1.0 ? mix(a, b, s) : s < 2.0 ? mix(b, c, s - 1.0) : mix(c, d, s - 2.0);
}
inline float3 chaosCol(float3 col, constant HR& h) {                    // 明るさはそのまま色だけ熱く（まぶしくして網目が見えなくならないように）、明るさを脈打たせる
    if (h.cz.x <= 0.0) return col;
    float k = h.cz.x, L = dot(col, float3(0.299, 0.587, 0.114));
    float3 hc = heatCol(min(1.0, k * 1.15)); hc *= L / max(1e-3, dot(hc, float3(0.299, 0.587, 0.114)));
    float pulse = 0.5 + 0.5 * sin(h.cz.y * 6.2832 * h.cz.z);
    return mix(col, min(hc, float3(1.0)), min(1.0, k * 1.4)) * (1.0 + 0.35 * k * pulse);
}
// 自分のまわりの穴（h.n.w。xyz はカメラの向き、h.fd.w はカメラの距離）：ポインタのまわりの画面の円の中に、4 つの角が全部収まる升だけを、奥行きの全部にわたって抜く
inline float holeRad(float3 P, constant HR& h) { float al = dot(P, h.n.xyz); return length(P - h.n.xyz * al) * h.fd.w / max(0.1, h.fd.w - al) / (h.r.x * h.q.w); }
inline bool cellIn(const device float4* base, uint o0, uint ci, uint cj, uint S, uint M1, constant HR& h) {
    float lim = 0.42 * h.n.w;
    return holeRad(hproj(base[o0 + ci * M1 + cj], h), h) < lim && holeRad(hproj(base[o0 + (ci + S) * M1 + cj], h), h) < lim
        && holeRad(hproj(base[o0 + ci * M1 + cj + S], h), h) < lim && holeRad(hproj(base[o0 + (ci + S) * M1 + cj + S], h), h) < lim;
}
// 三日月切り（cut.x ＝ 8）：ph.x ＞ 0 が太陽に照らされた側、ph.y ＞ 0 が見える側。cut.y の印 1 影の太陽（照らされた所を消す）・2 見える側だけ
//   4 太陽の光で塗る（cut.w の整数部 くっきり×100・小数部 影のトーン×0.99）・8 月の色
//   cut.z ＝ 2：球でえぐる（3D の絵の中の えぐる球 cutN.xyz 中心・cutN.w 半径。中に入った所を消す。影の太陽は えぐり取った かたまりだけ残す）
//   cut.y の小数部 ×8：芯を残す半径（3D の絵の中。えぐる時、ここより内側は消さない）
// えぐる形の中の座標：球なら (p − 中心)／半径、だ円体なら 軸ごとの内積（|q| ＝ 1 がえぐる面）
inline float3 ellQ(float3 p, constant U& u) {
    float3 d = p - u.cutN.xyz;
    if (u.ellX.w < 0.5) {
        float3 q = d / max(u.cutN.w, 1e-6);
        // 球＋円柱（cut.y の印 64。自分地図のえぐり）：球の真ん中から目の方へ、同じ半径の円柱をのばす（底が丸い弾丸の形。目から見ると丸い窓）
        if ((int(floor(u.cut.y + 1e-3)) & 64) != 0) {
            float3 a = u.eye.xyz - u.cutN.xyz;
            float la = length(a);
            if (la > 1e-6) { a /= la; float t = dot(q, a); if (t > 0.0) q -= a * t; }
        }
        return q;
    }
    return float3(dot(d, u.ellX.xyz), dot(d, u.ellY.xyz), dot(d, u.ellZ.xyz));
}
// えぐりまくる：残した穴 i の中の座標（|q| ＝ 1 がえぐる面）と、どれかの穴の中か
inline float3 mcQ(float3 p, constant U& u, int i) {
    float3 d = p - u.mc[i * 4].xyz;
    return float3(dot(d, u.mc[i * 4 + 1].xyz), dot(d, u.mc[i * 4 + 2].xyz), dot(d, u.mc[i * 4 + 3].xyz));
}
inline bool mcInside(float3 p, constant U& u) {
    int n = min(16, int(u.mcN.x + 0.5));
    for (int i = 0; i < n; i++) { float3 q = mcQ(p, u, i); if (dot(q, q) < 1.0) return true; }
    return false;
}
inline bool moonCut(float2 ph, float3 wp, constant U& u) {
    int fl = int(floor(u.cut.y + 1e-3));
    if (u.cut.z > 1.5) {
        bool inside = u.cut.z > 2.5 ? ph.x < 0.0 : (length(ellQ(wp, u)) < 1.0 || mcInside(wp, u));
        if (length(wp) < fract(u.cut.y) * 8.0) inside = false;          // 芯を残す
        bool keep = (fl & 1) != 0 ? inside : !inside;   // cut.z ＝ 3＋半径：4D の球でえぐる（ph.x）
        if ((fl & 4) != 0 && fract(u.cut.w) > 0.004) keep = true;
        return !keep;
    }
    bool lit = ph.x > 0.0, keep = (fl & 1) != 0 ? !lit : lit;
    if ((fl & 4) != 0 && fract(u.cut.w) > 0.004) keep = true;          // 影のトーン：影の側も切らずに、暗く残す
    if ((fl & 2) != 0 && ph.y < 0.0) keep = false;
    return !keep;
}
// 太陽の光で塗る：太陽の向きとの cos（ph.x）で明るさを決める。くっきり 0 ふつうの球の陰影（ランバート）〜 1 白と黒にくっきり。
//   影のトーン：影の側の明るさの底。月の色：殻の虹色をやめて、月の灰色 1 色に（明暗だけで形が読める）。影の太陽は 反対側から照らす
// くし切りの えぐるふう（試し）：くさびの切れ目（画面に固定 cut.x 1・3D cut.x 6。絵の中の角度）の中か
inline bool wedgeInside(float3 p, constant U& u) {
    float a;
    if (u.cut.x > 5.5) {
        int k = int(u.cut.w + 0.5);
        float2 q = k == 0 ? float2(p.y, p.z) : k == 1 ? float2(p.z, p.x) : float2(p.x, p.y);
        a = atan2(q.y, q.x) - u.cut.y;
    } else {
        a = atan2(dot(p, u.camR.xyz), dot(p, cross(u.camR.xyz, u.camU.xyz))) - u.cut.y;
    }
    a -= 2.0 * M_PI_F * floor((a + M_PI_F) / (2.0 * M_PI_F));
    return abs(a) < u.cut.z;
}
// 目からこの点への線が、玉の中で切れ目を通る（切れ目ごしに見えている）殻を濃く。裏を向けた面（殻の内側）は おわんの内側のように少し暗い殻の色（球でえぐるの 32 と同じ色づかい）
inline float4 wedgeInnerTone(float4 c, float3 wp, constant U& u) {
    float3 E = u.eye.xyz, dv = wp - E;
    float rb2 = u.cutN.y * u.cutN.y;
    bool hit = false;
    for (int i = 1; i < 32 && !hit; i++) {
        float3 x = E + dv * (float(i) / 32.0);
        if (dot(x, x) < rb2 && wedgeInside(x, u)) hit = true;
    }
    if (!hit) return c;
    float3 nO = normalize(wp), toE = normalize(E - wp);
    float fc = dot(nO, toE);
    float3 ic = c.rgb * (0.42 + 0.38 * abs(fc)) + float3(0.02, 0.015, 0.03);
    float3 oc = min(c.rgb * 1.15, float3(1.0));
    return float4(fc < 0.0 ? ic : oc, max(c.a, fc < 0.0 ? 0.82 : 0.6));
}
inline float4 moonTone(float4 c, float2 ph, float3 wp, constant U& u) {
    if (u.cutN.x > 0.5 && u.cut.z > 0.0 && ((u.cut.x > 0.5 && u.cut.x < 1.5) || (u.cut.x > 5.5 && u.cut.x < 6.5))) return wedgeInnerTone(c, wp, u);
    if (u.cut.x < 7.5) return c;
    int fl = int(floor(u.cut.y + 1e-3));
    if (u.cut.z > 1.5 && u.cut.z < 2.5 && (fl & 16) != 0 && length(wp) >= fract(u.cut.y) * 8.0) {   // リボン：クレーターのふちのすぐ外の殻を、その殻の色のまま濃い帯に
        float d = abs(length(ellQ(wp, u)) - 1.0) * u.cutN.w, bw = 0.05 * u.cutN.w;
        float k = (u.mcN.x < 0.5 || u.mcN.y > 0.5) ? 1.0 - smoothstep(0.55 * bw, bw, d) : 0.0;
        int nr = min(16, int(u.mcN.x + 0.5));                          // えぐりまくる：残した穴のふちも
        for (int i = 0; i < nr; i++) { float ri = u.mc[i * 4].w, di = abs(length(mcQ(wp, u, i)) - 1.0) * ri, bi = 0.05 * ri; k = max(k, 1.0 - smoothstep(0.55 * bi, bi, di)); }
        c = float4(mix(c.rgb, min(c.rgb * 1.8 + 0.06, float3(1.0)), k), mix(c.a, max(c.a, 0.88), k));
    }
    if (u.cut.z > 1.5 && u.cut.z < 2.5 && (fl & 32) != 0) {          // 穴から殻の内側：目からこの点への線がクレーターの球を通る（穴ごしに見えている）殻を濃く。
        float3 E = u.eye.xyz, dv = wp - E;                              //   裏を向けた面（殻の内側）は おわんの内側のように 少し暗い殻の色で、外を向けた面（穴の底の殻）はそのまま濃く
        float k = 0.0;
        if ((fl & 1) != 0) {                                            // 反転（かたまりを残す）：消えたのは「玉の中で、どのえぐる形にも入っていない所」。線がそこを通れば 断面ごしに見えている
            float rb2 = u.mcN.z * u.mcN.z;
            for (int i = 1; i < 40 && k < 0.5; i++) {
                float3 x = E + dv * (float(i) / 40.0);
                if (dot(x, x) < rb2 && length(ellQ(x, u)) >= 1.0 && !mcInside(x, u)) k = 1.0;
            }
        } else {
        float3 Eq = ellQ(E, u), dq = ellQ(wp, u) - Eq;                  // えぐる形の中の座標で（線はまっすぐのまま）、線と形の中心のいちばん近い所
        float ts = clamp(dot(-Eq, dq) / max(dot(dq, dq), 1e-8), 0.0, 1.0), dm = (u.mcN.x < 0.5 || u.mcN.y > 0.5) ? length(Eq + dq * ts) : 9.0;
        int nmc = min(16, int(u.mcN.x + 0.5));                          // えぐりまくる：残した穴を通って見えている殻も
        for (int i = 0; i < nmc; i++) {
            float3 e0 = mcQ(E, u, i), d0 = mcQ(wp, u, i) - e0;
            float t0 = clamp(dot(-e0, d0) / max(dot(d0, d0), 1e-8), 0.0, 1.0);
            dm = min(dm, length(e0 + d0 * t0));
        }
        k = 1.0 - smoothstep(0.97, 1.0, dm);
        }
        if (k > 0.0) {
            float3 nO = normalize(wp), toE = normalize(E - wp);
            float fc = dot(nO, toE);
            float3 ic = c.rgb * (0.42 + 0.38 * abs(fc)) + float3(0.02, 0.015, 0.03);
            float3 oc = min(c.rgb * 1.15, float3(1.0));
            float3 col = fc < 0.0 ? ic : oc;
            c = float4(mix(c.rgb, col, k), mix(c.a, max(c.a, fc < 0.0 ? 0.82 : 0.6), k));
        }
    }
    if ((fl & 4) == 0) return c;
    float x = ph.x;
    if (u.cut.z > 2.5) x = clamp(ph.x * 2.0, -1.0, 1.0);
    if (u.cut.z > 1.5 && length(wp) < fract(u.cut.y) * 8.0) x = 1.0;   // 残した芯は明るいまま
    else if (u.cut.z > 1.5) {                                          // 球でえぐる：見ている人の方を向いた所ほど明るい（ヘッドライト）。穴の中の殻も こちらを向いた所は明るい。
        x = abs(dot(normalize(wp), normalize(u.eye.xyz - wp)));        //   前は「えぐった球面から離れるほど明るい」で、穴の中（えぐった面のすぐそば）が いつも真っ黒になっていた
    }
    if ((fl & 1) != 0) x = -x;
    float hard = floor(u.cut.w) / 100.0, tone = fract(u.cut.w) / 0.99;
    float lo = tone * 0.3 + (u.cut.z > 1.5 && u.cut.z < 2.5 ? 0.1 : 0.0);   // 球でえぐる時は 影も切り取らないので、真っ黒にしない底
    float b = saturate(x / mix(1.0, 0.012, hard)), k = lo + (1.0 - lo) * b;
    float3 rgb = (fl & 8) != 0 ? float3(0.95, 0.93, 0.88) : c.rgb;
    return float4(rgb * k, c.a);
}
// 断面カットの頂点の成分：くさびは芯の面のまわりの角度の 2 成分、4D ばっさり（cut.x ＝ 5）は、回した後の 4D で超平面 v[軸] ＝ c からのはみ出し（x）
inline float2 cutPH(float4 b, constant U& u, constant HR& h) {
    if (u.cut.x > 7.5 && u.cut.z > 2.5) { float4 v = h.m4 * (b * (1.0 - h.ms.w)), d = v - u.cutN; float rr = (u.cut.z - 3.0) * 4.0 * h.r.x; return float2((dot(d, d) - rr * rr) / (h.r.x * h.r.x), 0.0); }   // 4D の球でえぐる：x ＜ 0 がえぐる球の中
    if (u.cut.x > 7.5) { float4 v = h.m4 * (b * (1.0 - h.ms.w)); return float2(u.cut.z > 0.5 ? dot(v.xyz, u.cutN.xyz) / max(length(v.xyz), 1e-4) : dot(v, u.cutN) / max(length(v), 1e-4), u.cut.z > 0.5 ? dot(v.xyz, cross(u.camR.xyz, u.camU.xyz)) : v.w); }   // 三日月切り：x 太陽の向きとの cos（光の当たり方にも使う）・y 見る側（4D の目 w′ ＞ 0、3D の太陽は 3D のカメラの側）
    if (u.cut.x > 4.5 && u.cut.x < 5.5) { float4 v = h.m4 * (b * (1.0 - h.ms.w)); return float2(v[clamp(int(u.cut.y + 0.5), 0, 3)] - u.cut.w, 0.0); }
    return cutPQ(b, u.cut.w);
}
// ---- 風景花火：S³ の点を、打ち上げた所 P からまっすぐ（大円で）角度 t だけ遠ざける ----
//   P からの角度 s・向き d の点 cos s・P ＋ sin s・d を、cos(s ＋ t)・P ＋ sin(s ＋ t)・d へ。s ＋ t が 180° を過ぎた物は、真裏を通りぬけて反対側から戻ってくる
//   k[0]：P、k[1]：前（P や真裏にぴったり重なる点の向き）、k[2]：cos t・sin t・引きのばされた升を消す強さ・1 列の点の数（0：網目でない）
inline float4 flowPt(float4 p, constant float4* k) {
    float a = clamp(dot(p, k[0]), -1.0, 1.0); float4 q = p - k[0] * a; float l = length(q);
    float4 d = l > 1e-5 ? q / l : (a > 0.0 ? k[1] : -k[1]);
    return normalize(k[0] * (a * k[2].x - l * k[2].y) + d * (l * k[2].x + a * k[2].y));
}
//   P のまわりの升は、飛ばすと穴をまたいで大きく引きのばされるので、長さを少し縮めて「描かない」の印にする（flowGone）。
//   消した升のとなりの点（穴に面した点）は、殻にそって P のそばへ寄せる：穴のふちが、ちょうど彗星と同じ角度 t にそろう（寄せないと平均 10° 先に進んで見えた）
inline float flowCell(const device float4* in, uint o, uint i, uint j, uint M1) {
    float4 b = in[o + i * M1 + j];
    return max(length(in[o + (i + 1 < M1 ? i + 1 : i - 1) * M1 + j] - b), length(in[o + i * M1 + (j + 1 < M1 ? j + 1 : j - 1)] - b));
}
inline bool flowCut(const device float4* in, uint o, int i, int j, uint M1, constant float4* k) {
    if (i < 0 || i >= int(M1)) return false;
    int M = int(M1) - 1; uint jj = uint((j + M) % M);
    float4 b = in[o + uint(i) * M1 + jj];
    return length(b - k[0] * dot(b, k[0])) < 1.1 * k[2].z * flowCell(in, o, uint(i), jj, M1);
}
kernel void flowk(uint t [[thread_position_in_grid]], const device float4* in [[buffer(0)]], device float4* out [[buffer(1)]], constant float4* k [[buffer(2)]], constant uint& n [[buffer(3)]]) {
    if (t >= n) return;
    float4 b = in[t]; float R = length(b); if (R < 1e-6) { out[t] = b; return; }
    float mark = 1.0;
    uint M1 = uint(k[2].w), per = M1 * M1, o = M1 > 1 ? t / per * per : 0;
    if (k[2].z > 0.0 && M1 > 2 && o + per <= n) {
        uint i = (t - o) / M1, j = (t - o) % M1;
        float c = flowCell(in, o, i, j, M1);
        if (length(b - k[0] * dot(b, k[0])) < 6.0 * c) {                 // P（か真裏）の近くの点だけ
            int a = int(i), d = int(j);
            if (flowCut(in, o, a, d, M1, k)) mark = 0.998;
            else if (flowCut(in, o, a + 1, d, M1, k) || flowCut(in, o, a - 1, d, M1, k) || flowCut(in, o, a, d + 1, M1, k) || flowCut(in, o, a, d - 1, M1, k)
                     || flowCut(in, o, a + 1, d + 1, M1, k) || flowCut(in, o, a - 1, d - 1, M1, k)) {
                float4 e1 = in[o + (i + 1 < M1 ? i + 1 : i - 1) * M1 + j] - b, e2 = in[o + i * M1 + (j + 1 < M1 ? j + 1 : j - 1)] - b;
                e1 /= max(length(e1), 1e-9); e2 -= e1 * dot(e2, e1); e2 /= max(length(e2), 1e-9);      // 殻にそった 2 つの向き
                float4 g = k[0] * (dot(b, k[0]) > 0.0 ? R : -R) - b, v = e1 * dot(g, e1) + e2 * dot(g, e2);
                float rho = length(v);
                if (rho > 1e-6) b = normalize(b + v * max(0.0, 1.0 - 0.05 * c / rho)) * R;
            }
        }
    }
    out[t] = flowPt(b / R, k) * (R * mark);
}
struct FlowStar { float4 p; float4 c; };
kernel void flowsk(uint t [[thread_position_in_grid]], const device FlowStar* in [[buffer(0)]], device FlowStar* out [[buffer(1)]], constant float4* k [[buffer(2)]], constant uint& n [[buffer(3)]]) {
    if (t >= n) return;
    out[t].p = flowPt(in[t].p, k); out[t].c = in[t].c;
}
inline bool flowGone(float4 b, constant U& u, constant HR& h) { return u.fishL.z > 0.0 && dot(b, b) < h.r.x * h.r.x * 0.998; }
//   ダイブ中、飛んでいる風景が自分の体をすれすれに通る所は、画面いっぱいに引きのばされるので、近いほどすかす
inline float flowNear(float4 b, constant U& u) {
    if (u.fishL.z <= 1.0) return 1.0;
    return mix(1.0, smoothstep(u.fishL.w * 0.3, u.fishL.w, acos(clamp(dot(normalize(b), u.me), -1.0, 1.0))), u.fishL.z - 1.0);
}
inline O hrvBody(uint vid, const device float4* base, constant U& u, constant HR& h, const device float4* lc) {
    uint M = uint(h.r.y), M1 = M + 1, per = M1 * M1, L = vid / per, k = vid % per, i = k / M1, j = k % M1, o0 = L * per;
    float4 b = base[vid], v = h.m4 * b + h.tr; float3 P = hprojC(b, h);
    float3 a = hproj(base[o0 + min(M, i + 1) * M1 + j], h) - hproj(base[o0 + (i > 0 ? i - 1 : 0) * M1 + j], h);
    float3 c = hproj(base[o0 + i * M1 + (j + 1) % M1], h) - hproj(base[o0 + i * M1 + (j + M - 1) % M], h);
    float3 n = cross(a, c); if (length(n) < 1e-7) n = P;
    float R = h.r.x, face = mix((v.w - R * R / h.q.z) / R, 1.0, h.bc.y), bk = 0.6 * (1.0 - smoothstep(-0.1, 0.05, face));   // 4D の地上は、見えない所を消すので暗くしない
    if (h.sm.x > 0.5) bk = 0.0;                                         // なめらか：4D の裏側も暗くしない（ちがいは色だけ）
    float3 col = chaosCol((h.sm.x > 0.5 ? smoothCol(b / max(length(b), 1e-6), h.sm.y, h.sm.z) : lc[L].rgb) * h.q.x, h); float gray = dot(col, float3(0.299, 0.587, 0.114));
    O o; o.pos = proj(u, float4(P, 1.0)); o.wp = P; o.n = n; float hz = h.e.x * pow(dep4(v.w, h), 1.3);                          // 4D のかすみ：奥ほど背景の色へ溶けて淡く
    col = mix(col, float3(0.012, 0.027, 0.07), hz * 0.85); col = gAir(b, col, h);
    o.c = float4((col + (gray - col) * (0.4 * bk)) * (1.0 - 0.5 * bk), h.q.y * lc[L].a * (1.0 - 0.55 * hz)); o.ph = cutPH(b, u, h);
    // 殻（g.z ＝ 2）：光は頂点ごとに計算して面の上でなめらかにつなぐ（21 枚の半透明の殻を全部の画素で計算すると、とても重い。殻はなめらかな球なので頂点で十分）
    // 4 方向レインボー（h.r.z）：殻が何枚も重なるので、表面をざらっと（てかりがぼんやり広がる。殻ごとの小さなてかりが点々と並んで白い筋にならない）
    if (u.g.z > 1.5) o.c = lightHL(n, P, o.c, h.r.z > 0.0 || h.sm.x > 0.5 ? 0.6 : 0.0, u);
    // 自分の近くの殻：少し濃く・明るく（離れるほど元に）
    { float sk = selfK(b, h), ak = arrowK(b, h); o.c.a *= 1.0 + 1.6 * sk + 0.9 * ak; o.c.rgb *= (1.0 + 0.35 * sk) * max(headK(b, h), 0.7 + 0.3 * ak) + float3(1.0, 0.78, 0.35) * 0.12 * ak; }
    // 斜めから見た殻は濃く（薄い膜を斜めに通る光は、膜の中を長く通る：1 −（1 − a）^(1／cos)）。ふつうのレインボー（h.t.z）。
    //   4 方向・4 軸は下の「殻のふち」で同じ見え方を作っているので、ここでは足さない
    if (h.t.z > 0.0 && u.hv.x < 0.5) { float cv = max(0.25, abs(dot(normalize(n), normalize(u.eye.xyz - P)))); float a0 = clamp(o.c.a, 0.0, 0.95); o.c.a = mix(o.c.a, 1.0 - pow(1.0 - a0, 1.0 / cv), h.t.z); }
    // 殻のふち（h.r.z。4 方向レインボー）：横から見ている所ほど少し濃く・明るく（ガラスの球のように形と奥行きが浮かぶ）
    if (h.r.z > 0.0 && u.hv.x < 0.5) { float rim = 1.0 - abs(dot(normalize(n), normalize(u.eye.xyz - P))); float rk = pow(rim, 3.0) * h.r.z; o.c.a *= 1.0 + 1.8 * rk; o.c.rgb *= 1.0 + 0.5 * rk; }
    // カタ側の殻（ふつうのレインボー）：青から紫へ行くほど色が暗く沈むので、少し持ち上げる。殻が固まって見える所は、ふち（横から見ている所）に淡いハイライト（さかいめが見える）
    //   アナ側・なめらか・4 方向（ふちの光がある）は変えない
    if (h.r.z <= 0.0 && h.sm.x < 0.5 && h.sm.w <= 0.0 && u.hv.x < 0.5) {
        float kt = smoothstep(-0.05, 0.75, -b.w / h.r.x);
        if (kt > 0.0) {
            // ふちのハイライトは、殻が固まって見える所だけ：となりの殻の同じ点との画面の上のすき間がせまいほど強く（ゆったり並ぶ所は出さない）
            float crowd = 0.0;
            if (L > 0) {
                float4 c0 = proj(u, float4(P, 1.0)), c1 = proj(u, float4(hprojC(base[vid - per], h), 1.0));
                if (c0.w > 1e-4 && c1.w > 1e-4) crowd = 1.0 - smoothstep(0.012, 0.05, length(c0.xy / c0.w - c1.xy / c1.w));
            }
            float rim = 1.0 - abs(dot(normalize(n), normalize(u.eye.xyz - P))), rk = pow(rim, 2.5) * kt * crowd;
            o.c.rgb *= (1.0 + 0.2 * kt) * (1.0 + 0.6 * rk); o.c.a *= 1.0 + 1.3 * rk;   // 色の持ち上げはいつも（せっかくのレインボーの半分が同じトーンに沈まない）
        }
    }
    // なめらか（h.sm.w）：殻のふち（横から見ている所）を透かす。殻ごとの丸い輪郭が消えて、重なりが もやの玉のようにつながる
    if (h.sm.w > 0.0) { float nv = abs(dot(normalize(n), normalize(u.eye.xyz - P))); o.c.a *= mix(1.0, smoothstep(0.0, 0.7, nv), h.sm.w); }
    // 地図の殻の立体感：外向きの面を上からの明かりで照らして（上の面は明るく、下の面は暗く）、地図の手前ほど明るく・濃く、奥ほど暗く・淡く
    if (h.v.x > 0.0) {
        float3 C = hproj(0.5 * (base[o0] + base[o0 + M * M1]), h), N = normalize(n); if (dot(N, P - C) < 0.0) N = -N;
        float sky = 0.5 + 0.5 * dot(N, h.v.yzw), near = clamp(dot(P, h.ey.xyz) / (h.r.x * h.q.w), -1.0, 1.0);
        o.c.rgb *= mix(1.0, (0.4 + 0.9 * sky) * (0.85 + 0.3 * near), h.v.x); o.c.a *= mix(1.0, 0.9 + 0.3 * near, h.v.x);
    }
    // ダイブ画面の遠くの殻：線の役目を色に渡して、暗く青く溶かす（空間の広さが見える）
    if (h.fd.x > 0.0) { float far = smoothstep(h.fd.y * 1.5, h.fd.z * 1.4, distance(P, h.ey.xyz)) * (1.0 - poleKeep(b, h)); o.c.rgb = mix(o.c.rgb * (1.0 + 0.25 * h.fd.x * (1.0 - far)), float3(0.012, 0.03, 0.09), 0.45 * h.fd.x * far); }
    // 面の 1 組目の頂点（k）が、その升の値を決める（flat）。線で囲まれた升ごとに抜くかどうか決める
    o.hole = 0.0;
    if (h.n.w > 0.0 && holeRad(P, h) < 0.42 * h.n.w + 0.35) { uint S = uint(h.ey.w), ci = min(i - i % S, M - S), cj = min(j - j % S, M - S); if (cellIn(base, o0, ci, cj, S, M1, h)) o.hole = 1.0; }
    // W 消失地図の演出：h.ms.x は殻ごとの濃さ（玉ねぎ）、h.ms.y は升をばらばらに抜く割合（ポリゴン）、h.ms.z は抜き方の種
    if (h.ms.y > 0.0) { uint S = max(1u, M / 10), ci = i - i % S, cj = j - j % S; if (fract(sin(dot(float2(ci, cj) + h.ms.z, float2(12.9898, 78.233))) * 43758.5453) < h.ms.y) o.hole = 1.0; }
    o.c.a *= h.ms.x;
    if (flowGone(b, u, h)) o.pos = float4(as_type<float>(0x7fc00000u));   // 引きのばされた升は描かない
    o.c.a *= flowNear(b, u);
    o.c.a *= ballK(b, h) * coreK(b, h) * hzA(b, h);                                                           // 反射・斜めの濃さ・ふちも一緒に透かす（どれも不透明さを足すので、いちばんあとで。ふちだけ残らない）
    return o;
}
vertex O hrv(uint vid [[vertex_id]], const device float4* base [[buffer(0)]], constant U& u [[buffer(1)]], constant HR& h [[buffer(2)]], const device float4* lc [[buffer(3)]]) { return hrvBody(vid, base, u, h, lc); }
// ---- なめらかの「もやの玉」（丸ごと見る時）：殻を使わず、画素ごとに視線が玉の中を通る間の色を集める ----
//   絵の中の点 P には、超球面の 2 つの点（4D の手前がわ・奥がわ）が重なっている。P ＝ v.xyz・S・C／（C − w）、|v| ＝ R を w について解くと
//   （k²＋1）w² − 2k²C w ＋ k²C² − R² ＝ 0（k ＝ |P|／（S・C））。2 つの根が その 2 点。どちらも同じ重みで色（4 軸の色まぜ）を足して平均する。
//   濃さは 玉の中を通る長さだけで決まる（まん中が濃く、ふちが うすい）。緯度の殻・光・裏の暗さ・描く順番が無いので、ちがいは色だけ。
//   h.q.y：全体の濃さ（宇宙では うすく）
//   切った時（丸ごと と同じ もやのまま切る）：
//   ・切り口をまっすぐ（h.fl ＝ 強さ k・軸 a・刃の位置 c）：絵は P_a ＝ v_a・s − k・c・（s − S）。u ＝ 1／s と置くと
//       A u² ＋ B u ＋ D ＝ 0（A ＝ |P′|² ＋ S²C²、B ＝ 2kc・P′_a − 2SC²、D ＝ k²c² ＋ C² − R²、P′ ＝ P − e_a・kcS）。k ＝ 0 なら上の式と同じ。
//       視線の上で 根がある範囲（B² − 4AD ≥ 0）は t の 2 次式なので、玉の中を通る区間を ぴったり求められる（ふちが段々にならない）
//   ・4D ばっさり（u.cut ＝ 5・軸・1・c）：2 つの点それぞれ、v[軸] ＜ c の側だけを数える。区切りの両はしの値から 境目を直線で見つけて、段々にしない。
//       ぬった切り口の面（h.sm.w ＝ 1。面は先に描いてある）は向こうが見えないので、視線が面に当たった所で止める（面の手前の もやだけ重ねる）
//   ・平面で切る（u.cut.x ＝ 3、u.cutN ＝ 向き・位置）：視線の区間を平面で切る。平面から入る視線には、入った所の色の面（h.sm.x ＝ 面の濃さ）を重ねる
//   ・くさび（断面カット。u.cut.x ＝ 1 画面に固定・2 物体に固定とポリゴンカット・6 3D のくさび）：角度をはかる 2 本の成分 q（画面・3D は絵の点から、物体は 4D の点から）で、
//       くさびの 2 枚の壁を q の上の 2 本の半直線にする（開きが 180° までは 2 枚の内がわの重なり、それより広いと合わせた所）。atan2 を使わないので継ぎ目が無い。
//       視線が くさびの中（切った所）から残した所へ入る境目に、そこの色の面を重ねる（手前の もや → 面 → 奥の もや の順）
struct FogPre { float4 a; float4 b; };
// 絵の点（まっすぐの分をずらした P′）に重なる 2 つの 4D の点（a：4D の手前がわ、b：奥がわ。回したあとの向き）
inline FogPre fogPre(float3 Pp, float kc, int fx, float S, float C, float D) {
    float SC = S * C, A = dot(Pp, Pp) + SC * SC, B = 2.0 * kc * Pp[fx] - 2.0 * S * C * C, sd = sqrt(max(0.0, B * B - 4.0 * A * D));
    float ua = (-B - sd) / (2.0 * A), ub = (-B + sd) / (2.0 * A);     // 1／s：小さい方が 4D の手前がわの点
    FogPre r; r.a = float4(Pp * ua, C - SC * ua); r.b = float4(Pp * ub, C - SC * ub); r.a[fx] += kc; r.b[fx] += kc; return r;
}
// 切るかどうかの印（負：残す）。mode：1 ばっさり・2 画面に固定のくさび・3 物体に固定のくさび（芯の面のまわり）・4 3D のくさび
inline float fogG(float4 v, float3 P, int mode, constant U& u, constant HR& h, float2 n1, float2 n2, bool both) {
    if (mode == 1) return v[clamp(int(u.cut.y + 0.5), 0, 3)] - u.cut.w;
    float2 q;
    if (mode == 2) { q = float2(dot(P, cross(u.camR.xyz, u.camU.xyz)), dot(P, u.camR.xyz)); }
    else if (mode == 3) { q = cutPQ(v * h.m4, u.cut.w); }
    else { int k = int(u.cut.w + 0.5); q = k == 0 ? P.yz : (k == 1 ? P.zx : P.xy); }
    float f1 = dot(n1, q), f2 = dot(n2, q);
    return both ? min(f1, f2) : max(f1, f2);
}
// くさびの角度をはかる 2 本の成分（画面に固定・3D のくさび）：絵の点の 1 次式なので、視線の上では t の 1 次式
inline float2 fogQ(float3 P, int mode, constant U& u) {
    if (mode == 2) return float2(dot(P, cross(u.camR.xyz, u.camU.xyz)), dot(P, u.camR.xyz));
    int k = int(u.cut.w + 0.5); return k == 0 ? P.yz : (k == 1 ? P.zx : P.xy);
}
// 物体に固定のくさびの壁：もとの 4D の点 b の 1 次式 l・b（＝ n・cutPQ(b)）
inline float4 fogL(float2 n, float s) {
    int k = clamp(int(s + 0.5), 0, 5), p = (k == 0 || k == 4) ? 1 : (k == 3 ? 2 : 0), q = k <= 1 ? 2 : (k == 2 ? 1 : 3);
    float4 l = float4(0.0); l[p] = -n.x; l[q] = n.y; return l;
}
// 手前から順に重ねる：Fp ここまでの もやの濃さ・Tr 残りの透け・Wf もやの色の重み・fc 面の色（重みつき）
struct FogAcc { float Fp; float Tr; float Wf; float3 fc; };
inline FogAcc fogSlab(FogAcc s, float Fe) {                            // ここまでの もや（濃さ Fe まで）を重ねる
    float a = max(0.0, (Fe - s.Fp) / max(1e-4, 1.0 - s.Fp)); s.Wf += s.Tr * a; s.Tr *= 1.0 - a; s.Fp = max(s.Fp, Fe); return s;
}
inline FogAcc fogFace(FogAcc s, float Fe, float k, float3 col) {       // 切り口の面（濃さ k・色 col）を重ねる
    s = fogSlab(s, Fe); s.fc += s.Tr * k * col; s.Tr *= 1.0 - k; return s;
}
fragment float4 fogf(O in [[stage_in]], constant U& u [[buffer(1)]], constant HR& h [[buffer(2)]]) {
    float C = h.q.z, S = h.q.w, R = h.r.x, SC = S * C, Rb = SC * R / sqrt(max(1e-4, C * C - R * R));
    int fx = clamp(int(h.fl.y + 0.5), 0, 2); float kc = h.fl.x > 0.0 ? h.fl.x * h.fl.z : 0.0;
    float3 ro = u.eye.xyz, rd = normalize(in.wp - ro), rp = ro; rp[fx] -= kc * S;
    float D = kc * kc + C * C - R * R, b0 = 2.0 * kc * rp[fx] - 2.0 * S * C * C, b1 = 2.0 * kc * rd[fx], pr = dot(rp, rd), pp = dot(rp, rp) + SC * SC;
    float q2 = b1 * b1 - 4.0 * D, q1 = 2.0 * b0 * b1 - 8.0 * D * pr, q0 = b0 * b0 - 4.0 * D * pp, dq = q1 * q1 - 4.0 * q2 * q0;
    if (dq <= 0.0 || q2 >= 0.0) discard_fragment();
    float sq = sqrt(dq), t0 = max(0.0, (-q1 + sq) / (2.0 * q2)), t1 = (-q1 - sq) / (2.0 * q2), tb0 = t0, tb1 = t1;
    bool plane = u.cut.x > 2.5 && u.cut.x < 3.5, inFace = false;
    if (plane) {                                                       // 残すのは dot(P, n) ≤ d の側
        float dn = dot(rd, u.cutN.xyz), on = dot(ro, u.cutN.xyz) - u.cutN.w;
        if (abs(dn) < 1e-6) { if (on > 0.0) discard_fragment(); }
        else { float tp = -on / dn; if (dn > 0.0) { t1 = min(t1, tp); } else if (tp > t0) { t0 = tp; inFace = true; } }
    }
    if (t1 <= t0) discard_fragment();
    int mode = (u.cut.x > 4.5 && u.cut.x < 5.5) ? 1 : ((u.cut.x > 0.5 && u.cut.x < 1.5) ? 2 : ((u.cut.x > 1.5 && u.cut.x < 2.5) ? 3 : (u.cut.x > 5.5 && u.cut.x < 6.5 ? 4 : 0)));
    float hw = abs(u.cut.z); bool both = hw <= 0.5 * M_PI_F, opaque = h.sm.w > 0.5, stop = false, walls = mode >= 2 && h.sm.x > 0.0;
    float2 n1 = float2(-sin(u.cut.y - hw), cos(u.cut.y - hw)), n2 = float2(sin(u.cut.y + hw), -cos(u.cut.y + hw));
    const int N = 20; float dt = (t1 - t0) / float(N), len = 0.0, pg0 = 0.0, pg1 = 0.0, kq = 3.2 * dt * 0.5 / (2.0 * Rb);   // kq：数えた長さ（len）→ もやの濃さの指数
    float3 acc = float3(0.0), pc0 = float3(0.0), pc1 = float3(0.0);
    FogAcc fs; fs.Fp = 0.0; fs.Tr = 1.0; fs.Wf = 0.0; fs.fc = float3(0.0);
    // くさびの壁の面：視線が壁を通る所を 式で ぴったり求める（区切りの間で 入ってすぐ出る細い所も のがさない。区切りで探すと 壁のふちがギザギザになった）。
    //   画面・3D のくさび：壁は絵の中の平面（t の 1 次式）。物体に固定：壁は 4D の超平面 L・v ＝ 0（v ＝ 回したあとの点）で、絵では球になる。
    //   L・v ＝ α(t)・u ＋ β（u ＝ 1／s）なので、u ＝ −β／α を A u² ＋ B u ＋ D ＝ 0 に入れると t の 2 次式（A β² − B β α ＋ D α² ＝ 0）。
    //   ぬるのは、切った所 → 残す所へ入る向きの壁だけ（もう 1 枚の壁の側が くさびの中になっている所）
    float et[4]; float3 ec[4]; int ne = 0;
    if (walls) {
        for (int w = 0; w < 2; w++) {
            float2 nw = w == 0 ? n1 : n2, no = w == 0 ? n2 : n1;
            if (mode != 3) {
                float fa0 = dot(nw, fogQ(ro, mode, u)), fa1 = dot(nw, fogQ(rd, mode, u));
                if (fa1 < -1e-7) {
                    float tc = -fa0 / fa1, fo = dot(no, fogQ(ro + rd * tc, mode, u));
                    if (tc > t0 && tc < t1 && (both ? fo > 0.0 : fo < 0.0)) {
                        FogPre pc = fogPre(rp + rd * tc, kc, fx, S, C, D);
                        et[ne] = tc; ec[ne] = 0.5 * (smoothCol((pc.a * h.m4) / R, h.sm.y, h.sm.z) + smoothCol((pc.b * h.m4) / R, h.sm.y, h.sm.z)); ne++;
                    }
                }
            } else {
                float4 lw = fogL(nw, u.cut.w), lo = fogL(no, u.cut.w), Lw = h.m4 * lw;
                float be = C * Lw.w + kc * Lw[fx], al0 = dot(Lw.xyz, rp) - SC * Lw.w, al1 = dot(Lw.xyz, rd);
                float k2 = be * be - be * b1 * al1 + D * al1 * al1, k1 = 2.0 * pr * be * be - be * (b0 * al1 + b1 * al0) + 2.0 * D * al0 * al1, k0 = pp * be * be - be * b0 * al0 + D * al0 * al0;
                float dk = k1 * k1 - 4.0 * k2 * k0; bool lin = abs(k2) < 1e-6 * (abs(k1) + abs(k0));
                if (lin ? abs(k1) > 1e-9 : dk > 0.0) {
                    float sk = lin ? 0.0 : sqrt(dk);
                    for (int r = 0; r < (lin ? 1 : 2); r++) {
                        float tc = lin ? -k0 / k1 : (-k1 + (r == 0 ? -sk : sk)) / (2.0 * k2), al = al0 + al1 * tc;
                        if (tc <= t0 || tc >= t1 || abs(al) < 1e-7) continue;
                        FogPre pc = fogPre(rp + rd * tc, kc, fx, S, C, D);
                        float us = -be / al; bool isA = abs(us - (C - pc.a.w) / SC) <= abs(us - (C - pc.b.w) / SC);   // どちらの点が壁の上か
                        float4 bc = (isA ? pc.a : pc.b) * h.m4; float fo = dot(lo, bc);
                        if (!(both ? fo > 0.0 : fo < 0.0)) continue;
                        float ep = 0.02 * Rb; FogPre pm = fogPre(rp + rd * (tc - ep), kc, fx, S, C, D), pq = fogPre(rp + rd * (tc + ep), kc, fx, S, C, D);
                        if (dot(lw, (isA ? pm.a : pm.b) * h.m4) <= dot(lw, (isA ? pq.a : pq.b) * h.m4)) continue;      // 残す所 → 切った所（裏向きの壁）は ぬらない
                        et[ne] = tc; ec[ne] = smoothCol(bc / R, h.sm.y, h.sm.z); ne++;
                    }
                }
            }
        }
    }
    for (int i = 0; i <= N && !stop; i++) {
        float t = t0 + float(i) * dt; float3 P = ro + rd * t;
        FogPre pv = fogPre(rp + rd * t, kc, fx, S, C, D);
        float3 c0 = smoothCol((pv.a * h.m4) / R, h.sm.y, h.sm.z), c1 = smoothCol((pv.b * h.m4) / R, h.sm.y, h.sm.z);   // v * m4 ＝ m4 の逆（回転なので転置）で もとの 4D の点へ
        float g0 = mode == 0 ? -1.0 : fogG(pv.a, P, mode, u, h, n1, n2, both), g1 = mode == 0 ? -1.0 : fogG(pv.b, P, mode, u, h, n1, n2, both);   // 負：残す側
        if (i == 0) {
            if (inFace) { fs = fogFace(fs, 0.0, h.sm.x * smoothstep(0.0, 0.08 * Rb, t1 - t0), 0.5 * (c0 + c1)); }   // 平面の切り口の面（ふちは やわらかく）
        } else {
            bool x0 = (pg0 < 0.0) != (g0 < 0.0), x1 = (pg1 < 0.0) != (g1 < 0.0);
            float s0 = x0 ? pg0 / (pg0 - g0) : 1.0, s1 = x1 ? pg1 / (pg1 - g1) : 1.0, lim = 1.0;
            if (opaque && (x0 || x1)) { lim = min(s0, s1); stop = true; }
            float f0 = pg0 < 0.0 ? min(s0, lim) : (g0 < 0.0 ? max(0.0, lim - s0) : 0.0);
            float f1 = pg1 < 0.0 ? min(s1, lim) : (g1 < 0.0 ? max(0.0, lim - s1) : 0.0);
            for (int e = 0; e < ne; e++) {                             // この区切りの中にある壁の面
                if (et[e] > t - dt && et[e] <= t) {
                    float la = len + (et[e] - (t - dt)) / dt * (f0 + f1);
                    fs = fogFace(fs, h.q.y * (1.0 - exp(-kq * la)), h.sm.x * smoothstep(0.0, 0.06 * Rb, min(et[e] - tb0, tb1 - et[e])), ec[e]);
                }
            }
            acc += (pc0 + c0) * (0.5 * f0) + (pc1 + c1) * (0.5 * f1); len += f0 + f1;
        }
        pc0 = c0; pc1 = c1; pg0 = g0; pg1 = g1;
    }
    fs = fogSlab(fs, h.q.y * (1.0 - exp(-kq * len)));                  // 残りの もや
    float a = 1.0 - fs.Tr;
    if (a < 1e-4) discard_fragment();
    float3 col = ((len > 1e-4 ? acc / len : float3(0.0)) * fs.Wf + fs.fc) / a;
    float L = dot(col, float3(0.299, 0.587, 0.114));
    col = max(float3(0.0), mix(float3(L), col, 1.25));                 // 視線に沿って平均すると色が うすまるので、色みを少し戻す
    return float4(col, a);
}
// ---- なめらかの「剛体」（詰めた時）：層を使わず、中までぎっしりの 1 つのかたまりとして描く（透けない）----
//   絵の中の点 P には、中身のある超球（B⁴）では 4D の視線の線（弦：手前の点 a から奥の点 b まで）がまるごと重なっている。
//   その弦の色の平均（中の点の色 ＝ 4 軸の色まぜ × r²／R² ＋ 白 ×（1 − r²／R²）。表面は今までの色、芯へ向かって白く）を、絵の点の色にして、
//   視線に沿って手前から重ねる。濃さは 弦の長さ × 進んだ長さ × h.t.x（とても濃いので、手前の ごく浅い所で止まる ＝ 透けない。ふちだけ やわらかい）。
//   切る：ばっさり・物体に固定のくさびは 弦のうち残す範囲（λ の区間。境目は 1 次式）だけを数える。平面・画面と 3D のくさびは視線の区間を切る。
//   視線の上で残す所が変わる時刻（壁を通る所）を式で求めて、その間ごとに手前を細かく刻む（細い所も のがさず、ふちがギザギザにならない）
inline float3 axisC(int i, bool neg, float k, float d) {
    float3 c = i == 0 ? float3(1.0, 0.365, 0.424) : i == 1 ? float3(0.239, 0.863, 0.518) : i == 2 ? float3(0.337, 0.659, 1.0) : float3(0.690, 0.486, 1.0);
    if (neg) { float L = dot(c, float3(0.299, 0.587, 0.114)); c = mix(c, float3(L), k) * d; }
    return c;
}
inline float sqInt(float p, float d, float a, float b) { return p * p * (b - a) + p * d * (b * b - a * a) + d * d * (b * b * b - a * a * a) / 3.0; }   // ∫（p ＋ λd）² dλ
// 弦（ba 手前の端・bb 奥の端。もとの 4D の点）の λ ＝ l0〜l1 の色の積分（xyz）と λ の長さ（w）
inline float4 chordCol(float4 ba, float4 bb, float l0, float l1, float R, float k, float d) {
    if (l1 <= l0) return float4(0.0);
    float3 o = float3(0.0); float m = 0.0;
    for (int i = 0; i < 4; i++) {
        float p = ba[i], dd = bb[i] - ba[i], ls = abs(dd) > 1e-9 ? clamp(-p / dd, l0, l1) : l0;      // ls：この軸の ＋・− が入れかわる所
        float i1 = sqInt(p, dd, l0, ls), i2 = sqInt(p, dd, ls, l1);
        o += axisC(i, p + dd * 0.5 * (l0 + ls) < 0.0, k, d) * i1 + axisC(i, p + dd * 0.5 * (ls + l1) < 0.0, k, d) * i2; m += i1 + i2;
    }
    o /= R * R; m /= R * R;
    float Lo = dot(o, float3(0.299, 0.587, 0.114)); o = max(float3(0.0), mix(float3(Lo), o, 1.4));
    return float4(o + float3(0.95) * max(0.0, (l1 - l0) - m), l1 - l0);
}
inline float2 posRange(float fa, float fb) {                           // 弦の上で 1 次式が正の区間（無ければ x ＞ y）
    if (fa > 0.0 && fb > 0.0) return float2(0.0, 1.0);
    if (fa <= 0.0 && fb <= 0.0) return float2(1.0, 0.0);
    float x = fa / (fa - fb); return fa > 0.0 ? float2(0.0, x) : float2(x, 1.0);
}
inline float2 keptOf(float2 r) { return r.x > r.y ? float2(0.0, 1.0) : (r.x <= 0.0 ? float2(r.y, 1.0) : float2(0.0, r.x)); }   // その残り（はしから始まる区間の反対がわ）
fragment float4 solidf(O in [[stage_in]], constant U& u [[buffer(1)]], constant HR& h [[buffer(2)]]) {
    float C = h.q.z, S = h.q.w, R = h.r.x, SC = S * C;
    int fx = clamp(int(h.fl.y + 0.5), 0, 2); float kc = h.fl.x > 0.0 ? h.fl.x * h.fl.z : 0.0;
    float3 ro = u.eye.xyz, rd = normalize(in.wp - ro), rp = ro; rp[fx] -= kc * S;
    float D = kc * kc + C * C - R * R, b0 = 2.0 * kc * rp[fx] - 2.0 * S * C * C, b1 = 2.0 * kc * rd[fx], pr = dot(rp, rd), pp = dot(rp, rp) + SC * SC;
    float q2 = b1 * b1 - 4.0 * D, q1 = 2.0 * b0 * b1 - 8.0 * D * pr, q0 = b0 * b0 - 4.0 * D * pp, dq = q1 * q1 - 4.0 * q2 * q0;
    if (dq <= 0.0 || q2 >= 0.0) discard_fragment();
    float sq = sqrt(dq), t0 = max(0.0, (-q1 + sq) / (2.0 * q2)), t1 = (-q1 - sq) / (2.0 * q2);
    if (u.cut.x > 2.5 && u.cut.x < 3.5) {                              // 平面で切る：残すのは dot(P, n) ≤ d の側
        float dn = dot(rd, u.cutN.xyz), on = dot(ro, u.cutN.xyz) - u.cutN.w;
        if (abs(dn) < 1e-6) { if (on > 0.0) discard_fragment(); }
        else { float tp = -on / dn; if (dn > 0.0) { t1 = min(t1, tp); } else { t0 = max(t0, tp); } }
    }
    if (t1 <= t0) discard_fragment();
    int mode = (u.cut.x > 4.5 && u.cut.x < 5.5) ? 1 : ((u.cut.x > 0.5 && u.cut.x < 1.5) ? 2 : ((u.cut.x > 1.5 && u.cut.x < 2.5) ? 3 : (u.cut.x > 5.5 && u.cut.x < 6.5 ? 4 : 0)));
    int ca = clamp(int(u.cut.y + 0.5), 0, 3); float hw = abs(u.cut.z); bool both = hw <= 0.5 * M_PI_F;
    float2 n1 = float2(-sin(u.cut.y - hw), cos(u.cut.y - hw)), n2 = float2(sin(u.cut.y + hw), -cos(u.cut.y + hw));
    float4 l1v = fogL(n1, u.cut.w), l2v = fogL(n2, u.cut.w);
    // 残す所が変わる時刻（壁・刃を通る所）
    float ct[6]; int nc = 0; ct[nc] = t0; nc++;
    if (mode == 2 || mode == 4) {
        for (int w = 0; w < 2; w++) {
            float2 nw = w == 0 ? n1 : n2; float fa0 = dot(nw, fogQ(ro, mode, u)), fa1 = dot(nw, fogQ(rd, mode, u));
            if (abs(fa1) > 1e-7) { float tc = -fa0 / fa1; if (tc > t0 && tc < t1) { ct[nc] = tc; nc++; } }
        }
    } else if (mode == 1 || mode == 3) {
        for (int w = 0; w < (mode == 1 ? 1 : 2); w++) {
            float4 Lw = float4(0.0); float cst = 0.0;
            if (mode == 1) { Lw[ca] = 1.0; cst = -u.cut.w; } else { Lw = h.m4 * (w == 0 ? l1v : l2v); }
            float be = C * Lw.w + kc * Lw[fx] + cst, al0 = dot(Lw.xyz, rp) - SC * Lw.w, al1 = dot(Lw.xyz, rd);
            float k2 = be * be - be * b1 * al1 + D * al1 * al1, k1 = 2.0 * pr * be * be - be * (b0 * al1 + b1 * al0) + 2.0 * D * al0 * al1, k0 = pp * be * be - be * b0 * al0 + D * al0 * al0;
            float dk = k1 * k1 - 4.0 * k2 * k0; bool lin = abs(k2) < 1e-6 * (abs(k1) + abs(k0));
            if (lin ? abs(k1) > 1e-9 : dk > 0.0) {
                float sk = lin ? 0.0 : sqrt(dk);
                for (int r = 0; r < (lin ? 1 : 2); r++) {
                    float tc = lin ? -k0 / k1 : (-k1 + (r == 0 ? -sk : sk)) / (2.0 * k2);
                    if (tc > t0 && tc < t1 && nc < 5) { ct[nc] = tc; nc++; }
                }
            }
        }
    }
    ct[nc] = t1; nc++;
    for (int i = 1; i < nc; i++) { float v = ct[i]; int j = i - 1; while (j >= 0 && ct[j] > v) { ct[j + 1] = ct[j]; j--; } ct[j + 1] = v; }
    const int M = 5; float Tr = 1.0, kap = h.t.x; float3 acc = float3(0.0);
    for (int s = 0; s + 1 < nc && Tr > 0.004; s++) {
        float ta = ct[s], dl = ct[s + 1] - ta;
        if (dl < 1e-5) continue;
        for (int j = 0; j < M && Tr > 0.004; j++) {
            float x0 = float(j) / float(M), x1 = float(j + 1) / float(M); x0 = x0 * x0 * x0; x1 = x1 * x1 * x1;   // 手前ほど細かく
            float t = ta + dl * 0.5 * (x0 + x1); float3 P = ro + rd * t;
            FogPre pv = fogPre(rp + rd * t, kc, fx, S, C, D);
            float4 ba = pv.a * h.m4, bb = pv.b * h.m4, cc = float4(0.0);                                       // v * m4 ＝ もとの 4D の点
            if (mode == 0) { cc = chordCol(ba, bb, 0.0, 1.0, R, h.sm.y, h.sm.z); }
            else if (mode == 2 || mode == 4) { if (fogG(pv.a, P, mode, u, h, n1, n2, both) < 0.0) cc = chordCol(ba, bb, 0.0, 1.0, R, h.sm.y, h.sm.z); }
            else if (mode == 1) { float2 kr = keptOf(posRange(pv.a[ca] - u.cut.w, pv.b[ca] - u.cut.w)); cc = chordCol(ba, bb, kr.x, kr.y, R, h.sm.y, h.sm.z); }
            else {
                float2 r1 = posRange(dot(l1v, ba), dot(l1v, bb)), r2 = posRange(dot(l2v, ba), dot(l2v, bb));
                if (both) {                                            // くさびの中 ＝ 2 枚とも正の所。その両がわを残す
                    float lo = max(r1.x, r2.x), hi = min(r1.y, r2.y);
                    if (lo >= hi) { cc = chordCol(ba, bb, 0.0, 1.0, R, h.sm.y, h.sm.z); }
                    else { cc = chordCol(ba, bb, 0.0, lo, R, h.sm.y, h.sm.z) + chordCol(ba, bb, hi, 1.0, R, h.sm.y, h.sm.z); }
                } else { float2 a1 = keptOf(r1), a2 = keptOf(r2); cc = chordCol(ba, bb, max(a1.x, a2.x), min(a1.y, a2.y), R, h.sm.y, h.sm.z); }
            }
            if (cc.w > 1e-6) { float a = 1.0 - exp(-kap * length(pv.a - pv.b) * cc.w * dl * (x1 - x0)); acc += Tr * a * cc.xyz / cc.w; Tr *= 1.0 - a; }
        }
    }
    float al = 1.0 - Tr;
    if (al < 1e-3) discard_fragment();
    return float4(acc / al, al * h.q.y);
}
// ---- 太さのある線（ワイヤー）：1 画素の線（.line）は Retina では髪の毛ほど細く、色が薄く見えるので、線分ごとに画面の上で帯に広げる ----
//   ふちは 1 画素ぶんやわらかく。k：（画面の幅・高さ（画素）・線の太さの半分（画素）・未使用）
//   blA・blB：4D のぼかし（端ごと。太さを最大 6 倍、ふちのやわらかさを太さぶんまで）
struct WO { float4 pos [[position]]; float4 c; float3 wp; float2 ph; float side; float hw; float sf; };
inline WO wideLine(float4 ca, float4 cb, float4 colA, float4 colB, float3 wa, float3 wb, float2 pha, float2 phb, uint vid, float4 k, float blA, float blB) {
    float2 ha = k.xy * 0.5;
    WO o;
    if (ca.w <= 1e-4 || cb.w <= 1e-4) { o.pos = float4(0, 0, -2, 1); o.c = 0; o.wp = 0; o.ph = float2(0); o.side = 0; o.hw = 1; o.sf = 0; return o; }
    float2 sa = ca.xy / ca.w * ha, sb = cb.xy / cb.w * ha, d = sb - sa; float L = length(d); d = L > 1e-4 ? d / L : float2(1, 0);
    float2 n = float2(-d.y, d.x);
    int corner = vid == 0 ? 0 : vid == 1 ? 1 : vid == 2 ? 2 : vid == 3 ? 2 : vid == 4 ? 1 : 3;
    bool atB = corner >= 2; float side = (corner == 1 || corner == 3) ? 1.0 : -1.0;
    float bl = atB ? blB : blA, w0 = k.z * (1.0 + 5.0 * bl), sf = (k.z + 1.5) * 3.0 * bl;
    float hw = w0 + 0.5 + sf * 0.5;
    float4 p = atB ? cb : ca;
    float2 off = n * side * hw + d * (atB ? 0.5 : -0.5);
    p.xy += off / ha * p.w;
    o.pos = p; o.c = atB ? colB : colA; o.wp = atB ? wb : wa; o.ph = atB ? phb : pha; o.side = side * hw; o.hw = w0; o.sf = sf;
    return o;
}
// 右の網目：線分 iid の両はしの番号は idx[2 iid]・idx[2 iid ＋ 1]（殻と同じ写し方・色）
inline void hshade(uint vid, const device float4* base, constant HR& h, const device float4* lc, thread float3& P, thread float4& c, thread float& ph, thread float& bl) {
    uint M = uint(h.r.y), M1 = M + 1, per = M1 * M1, L = vid / per, kk = vid % per, j = kk % M1;
    float4 b = base[vid], v = h.m4 * b + h.tr; P = hprojC(b, h);
    float R = h.r.x, face = mix((v.w - R * R / h.q.z) / R, 1.0, h.bc.y), bk = 0.6 * (1.0 - smoothstep(-0.1, 0.05, face));   // 4D の地上は、見えない所を消すので暗くしない
    float3 col = lc[L].rgb * h.q.x;
    // 4 方向レインボー：光の線にするので、暗い色（紫・青）は明るさをそろえて光らせる（色合いはそのまま）
    if (h.r.z > 0.0) { float mx = max(max(col.r, col.g), col.b); col = col / max(mx, 0.05) * mix(0.75, mx, 0.4); }
    col = chaosCol(col, h);
    float gray = dot(col, float3(0.299, 0.587, 0.114));
    float dp = dep4(v.w, h), hz = h.e.x * pow(dp, 1.3);
    col = mix(col, float3(0.012, 0.027, 0.07), hz * 0.85); col = gAir(b, col, h);
    bl = h.e.y * pow(dp, 1.25);                                         // 4D のぼかし：奥ほど太く・やわらかく・淡く（ぼけた線の見え方）
    float la = h.r.z > 0.0 ? min(lc[L].a, h.r.z) : lc[L].a;              // 網目の濃さの上限（4 方向レインボー）
    float sk = selfK(b, h), ak = arrowK(b, h); la *= 1.0 + 1.3 * sk + 0.8 * ak; col = col * (1.0 + 0.4 * sk) * max(headK(b, h), 0.7 + 0.3 * ak) + float3(1.0, 0.78, 0.35) * 0.18 * ak;   // 自分の近くの網目：少し強く（離れるほど元に）。遠くはヘッドライトで暗く
    c = float4((col + (gray - col) * (h.d.y * bk)) * (1.0 - h.d.z * bk), h.q.y * la * (1.0 - 0.5 * hz) / (1.0 + 3.5 * bl) * ballK(base[vid], h)); ph = float(j) / float(M) * 2.0 * M_PI_F;   // 網目の裏側：灰色へ寄せる割合 d.y・暗くする割合 d.z
    if (h.v.x > 0.0) { float near = clamp(dot(P, h.ey.xyz) / (h.r.x * h.q.w), -1.0, 1.0); c.rgb *= mix(1.0, 0.8 + 0.3 * near, h.v.x); c.a *= mix(1.0, 0.7 + 0.45 * near, h.v.x); }   // 地図の網目も、手前ほど明るく・濃く
    c.a *= h.ms.x * hzA(b, h);
    if (h.fd.x > 0.0) c.a *= 1.0 - h.fd.x * smoothstep(h.fd.y, h.fd.z, distance(P, h.ey.xyz)) * (1.0 - poleKeep(base[vid], h));   // ダイブ画面の網目は近くだけ残す（遠くの線が重なると奥行きがわからなくなる）
}
vertex WO hrwv(uint vid [[vertex_id]], uint iid [[instance_id]], const device float4* base [[buffer(0)]], constant U& u [[buffer(1)]], constant HR& h [[buffer(2)]],
               const device float4* lc [[buffer(3)]], const device uint* idx [[buffer(4)]], constant float4& k [[buffer(5)]]) {
    uint ia = idx[iid * 2], ib = idx[iid * 2 + 1];
    // 線の 6 つの点は、どれも片方のはし（自分のはし）の色・太さ・角度しか使わない（wideLine）。
    //   重い色の計算（hshade）は自分のはしだけにして、反対のはしは場所（向きと長さを決める）だけ求める。結果は前と同じで、計算はほぼ半分
    bool atB = vid == 2 || vid == 3 || vid == 5;                        // wideLine の corner ≥ 2 と同じ
    uint io = atB ? ib : ia;
    float3 Po; float4 co; float po, bo;
    hshade(io, base, h, lc, Po, co, po, bo); co.a *= flowNear(base[io], u);
    float3 Pa = atB ? hprojC(base[ia], h) : Po, Pb = atB ? Po : hprojC(base[ib], h);
    float4 cA = co, cB = co; float ba = bo, bb = bo;
    float2 qo = cutPH(base[io], u, h), qa = qo, qb = qo;                  // 断面カットの芯の面のまわりの角度（殻と同じ。自分のはしだけ使う）
    if (h.n.w > 0.0 && holeRad(Pa, h) < 0.42 * h.n.w + 0.35) {           // 自分のまわりの穴：両側の升が抜ける線だけを抜く（穴のふちの線は残る）
        uint M = uint(h.r.y), M1 = M + 1, per = M1 * M1, S = uint(h.ey.w), o0 = (ia / per) * per, a = ia % per, c = ib % per, i0 = a / M1, j0 = a % M1, i1 = c / M1, j1 = c % M1;
        uint ci = min(min(i0, i1) - min(i0, i1) % S, M - S), cj = min(min(j0, j1) - min(j0, j1) % S, M - S);
        bool gone;
        if (i0 == i1) gone = (i0 == 0 || cellIn(base, o0, i0 - S, cj, S, M1, h)) && (i0 >= M || cellIn(base, o0, i0, cj, S, M1, h));   // 緯線
        else if (j0 == j1) gone = cellIn(base, o0, ci, j0 == 0 ? M - S : j0 - S, S, M1, h) && cellIn(base, o0, ci, min(j0, M - S), S, M1, h);   // 経線
        else gone = cellIn(base, o0, ci, cj, S, M1, h);                 // 升の斜めの線
        if (gone) return wideLine(float4(0), float4(0), cA, cB, Pa, Pb, qa, qb, vid, k, ba, bb);
    }
    if (flowGone(base[ia], u, h) || flowGone(base[ib], u, h)) return wideLine(float4(0), float4(0), cA, cB, Pa, Pb, qa, qb, vid, k, ba, bb);
    float4 ca = proj(u, float4(Pa, 1)), cb = proj(u, float4(Pb, 1));
    // 線の自動整理（h.fd.w）：線で囲まれた升が画面の上で小さい所は、線が密で奥行きがつぶれるので薄くする
    if (h.fd.x > 0.0 && h.fd.w > 0.5 && ca.w > 1e-4 && cb.w > 1e-4) {
        float cell = length((ca.xy / ca.w - cb.xy / cb.w) * 0.5) * h.ey.w, dense = mix(0.2 + 0.8 * smoothstep(0.03, 0.14, cell), 1.0, poleKeep(base[ia], h));
        cA.a *= dense; cB.a *= dense;
    }
    return wideLine(ca, cb, cA, cB, Pa, Pb, qa, qb, vid, k, ba, bb);
}
// 網目の点ごとの計算を 1 回だけ（たぬおエンジン）：hshade・hprojC・cutPH の答えを点ごとに取っておく。
//   線の 6 つの点がそれぞれ同じ計算をしていた（1 つの点を 4 本の線 × 3 回 ＝ 約 12 回）。h.ms.x（殻ごとの濃さ）は 1 にして、線を描く時にかける
struct HC { float4 p; half4 c; float2 q; };                             // 32 バイト。p.xyz 場所・p.w ぼかし、c 色、q 断面カットの角度
//   使う殻の点だけ（rg.x から rg.y 個）を計算する。入れ物は点の番号そのままの場所に書く
kernel void hcache(uint t [[thread_position_in_grid]], const device float4* base [[buffer(0)]], constant U& u [[buffer(1)]], constant HR& h [[buffer(2)]],
                   const device float4* lc [[buffer(3)]], device HC* out [[buffer(4)]], constant uint2& rg [[buffer(5)]]) {
    if (t >= rg.y) return;
    uint vid = rg.x + t;
    float3 P; float4 c; float ph, bl;
    hshade(vid, base, h, lc, P, c, ph, bl); c.a *= flowNear(base[vid], u);
    out[vid].p = float4(P, bl); out[vid].c = half4(c); out[vid].q = cutPH(base[vid], u, h);
}
// hrwv と同じ線を、取っておいた点の答えで描く
// 線の荷物を小さく（たぬおエンジン）：GPU にためこむ 1 点の値を 64 → 52 バイトに（色と太さ・ぼかしを half に）。場所・角度は float のまま
struct WOC { float4 pos [[position]]; half4 c; float3 wp; float2 ph; float side; half2 hs; };
inline WOC toC(WO o) { WOC r; r.pos = o.pos; r.c = half4(o.c); r.wp = o.wp; r.ph = o.ph; r.side = o.side; r.hs = half2(o.hw, o.sf); return r; }
inline WO hrwvBody(uint vid0, uint iid, const device float4* base, constant U& u, constant HR& h, const device HC* hc, const device uint* idx, constant float4& k, constant float4& lod) {
    // 帯（triangle strip）で描く時は vertexStart 100 から 4 つの点：0 A−・1 A＋・2 B−・3 B＋（wideLine の 6 点の並びの 0・1・2・5 と同じ角）
    uint vid = vid0 >= 100 ? (vid0 == 103 ? 5u : vid0 - 100) : vid0;
    uint ia = idx[iid * 2], ib = idx[iid * 2 + 1];
    bool atB = vid == 2 || vid == 3 || vid == 5;
    uint io = atB ? ib : ia;
    HC o = hc[io];
    float3 Po = o.p.xyz; float4 co = float4(o.c); co.a *= h.ms.x; float bo = o.p.w;
    float3 Pa = atB ? hc[ia].p.xyz : Po, Pb = atB ? Po : hc[ib].p.xyz;
    float4 cA = co, cB = co; float ba = bo, bb = bo;
    float2 qo = o.q, qa = qo, qb = qo;
    // 測るだけ（k.w）：1 線を全部描かない（頂点だけの重さ）・2 両はしとも見えない線（濃さ 0.003 未満）を描かない・3 ぼかしで太くしない・4 線を半分の太さに
    if (k.w > 0.5 && k.w < 1.5) return wideLine(float4(0), float4(0), cA, cB, Pa, Pb, qa, qb, vid, k, ba, bb);
    if (k.w > 1.5 && k.w < 2.5 && max(float(hc[ia].c.a), float(hc[ib].c.a)) * h.ms.x < 0.003) return wideLine(float4(0), float4(0), cA, cB, Pa, Pb, qa, qb, vid, k, ba, bb);
    if (k.w > 2.5 && k.w < 3.5) { ba = 0.0; bb = 0.0; }
    float4 kk = k; if (k.w > 3.5 && k.w < 4.5) kk.z *= 0.5;
    // 遠くだけ線を半分（lod.x）：緯線（i）・経線（j）・升の斜め（i − j）のうち、升 2 つおきでない線（1 本おきの線）は、自分から遠いほどうすく、その先は描かない
    if (lod.x > 0.5) {
        uint M1 = uint(h.r.y) + 1u, per = M1 * M1, a = ia % per, c = ib % per; int S2 = 2 * max(1, int(h.ey.w));
        int i0 = int(a / M1), j0 = int(a % M1), d = int(c) - int(a), li = d < int(M1) ? i0 : (d % int(M1) == 0 ? j0 : i0 - j0);   // 極の玉は 2 つ飛びの線（d ＝ 2・2M1・2M1＋2）
        float far = smoothstep(lod.y, lod.z, distance(0.5 * (Pa + Pb), u.eye.xyz));
        if (((li % S2) + S2) % S2 != 0) {
            if (far > 0.995) return wideLine(float4(0), float4(0), cA, cB, Pa, Pb, qa, qb, vid, kk, ba, bb);
            cA.a *= 1.0 - far; cB.a *= 1.0 - far;
        } else if (lod.x < 1.5) { cA.a = min(0.95, cA.a * (1.0 + 0.35 * far)); cB.a = min(0.95, cB.a * (1.0 + 0.35 * far)); }   // 残す線は、となりが消えた分だけ少し濃く（全部を半分にする時の 1.35 倍と同じ。ないと遠くの殻が暗く沈む）
    }
    // 自分地図のすれちがいの光（lod.w）：アナ・カタ（w の ±）のまわりの線だけ、少し明るく・少し太く。明るくしすぎない
    if (lod.w > 0.001) {
        float g = lod.w * smoothstep(0.5, 0.9, abs(0.5 * (base[ia].w + base[ib].w)) / h.r.x);
        cA.rgb *= 1.0 + 0.45 * g; cB.rgb *= 1.0 + 0.45 * g;
        cA.a = min(1.0, cA.a * (1.0 + 0.5 * g)); cB.a = min(1.0, cB.a * (1.0 + 0.5 * g));
        kk.z *= 1.0 + 0.3 * g;
    }
    if (h.n.w > 0.0 && holeRad(Pa, h) < 0.42 * h.n.w + 0.35) {
        uint M = uint(h.r.y), M1 = M + 1, per = M1 * M1, S = uint(h.ey.w), o0 = (ia / per) * per, a = ia % per, c = ib % per, i0 = a / M1, j0 = a % M1, i1 = c / M1, j1 = c % M1;
        uint ci = min(min(i0, i1) - min(i0, i1) % S, M - S), cj = min(min(j0, j1) - min(j0, j1) % S, M - S);
        bool gone;
        if (i0 == i1) gone = (i0 == 0 || cellIn(base, o0, i0 - S, cj, S, M1, h)) && (i0 >= M || cellIn(base, o0, i0, cj, S, M1, h));
        else if (j0 == j1) gone = cellIn(base, o0, ci, j0 == 0 ? M - S : j0 - S, S, M1, h) && cellIn(base, o0, ci, min(j0, M - S), S, M1, h);
        else gone = cellIn(base, o0, ci, cj, S, M1, h);
        if (gone) return wideLine(float4(0), float4(0), cA, cB, Pa, Pb, qa, qb, vid, kk, ba, bb);
    }
    // 殻の半分だけ描く時（断面カットで手前を切った時は、殻を奥の半分・手前の半分の 2 回描く）：線がまるごと捨てる側なら、画素ごとに捨てる前に線ごと描かない。
    //   手前 ＝ 中心とカメラを直径の両はしにした球の中（halfCut と同じ）。奥の半分の時は両はしが球の中なら全部中（球はふくらんでいる）。
    //   手前の半分の時は、線分の球の中心にいちばん近い所も球の外なら全部外。どちらも画素ごとの答えと同じ（絵は変わらない）。k.w 9：しない（くらべる用）
    if (u.hb.w > 0.5 && !(k.w > 8.5)) {
        float3 m = 0.5 * (u.hb.xyz + u.eye.xyz); float r2 = 0.25 * length_squared(u.eye.xyz - u.hb.xyz);
        bool gone;
        if (u.hb.w < 1.5) gone = length_squared(Pa - m) < r2 * 0.999 && length_squared(Pb - m) < r2 * 0.999;
        else { float3 d = Pb - Pa; float t = clamp(dot(m - Pa, d) / max(dot(d, d), 1e-12), 0.0, 1.0); gone = length_squared(Pa + d * t - m) > r2 * 1.001; }
        if (gone) return wideLine(float4(0), float4(0), cA, cB, Pa, Pb, qa, qb, vid, kk, ba, bb);
    }
    if (flowGone(base[ia], u, h) || flowGone(base[ib], u, h)) return wideLine(float4(0), float4(0), cA, cB, Pa, Pb, qa, qb, vid, k, ba, bb);
    float4 ca = proj(u, float4(Pa, 1)), cb = proj(u, float4(Pb, 1));
    if (h.fd.x > 0.0 && h.fd.w > 0.5 && ca.w > 1e-4 && cb.w > 1e-4) {
        float cell = length((ca.xy / ca.w - cb.xy / cb.w) * 0.5) * h.ey.w, dense = mix(0.2 + 0.8 * smoothstep(0.03, 0.14, cell), 1.0, poleKeep(base[ia], h));
        cA.a *= dense; cB.a *= dense;
    }
    return wideLine(ca, cb, cA, cB, Pa, Pb, qa, qb, vid, kk, ba, bb);
}
vertex WO hrwvC(uint vid0 [[vertex_id]], uint iid [[instance_id]], const device float4* base [[buffer(0)]], constant U& u [[buffer(1)]], constant HR& h [[buffer(2)]],
                const device HC* hc [[buffer(3)]], const device uint* idx [[buffer(4)]], constant float4& k [[buffer(5)]], constant float4& lod [[buffer(9)]]) { return hrwvBody(vid0, iid, base, u, h, hc, idx, k, lod); }
vertex WOC hrwvS(uint vid0 [[vertex_id]], uint iid [[instance_id]], const device float4* base [[buffer(0)]], constant U& u [[buffer(1)]], constant HR& h [[buffer(2)]],
                 const device HC* hc [[buffer(3)]], const device uint* idx [[buffer(4)]], constant float4& k [[buffer(5)]], constant float4& lod [[buffer(9)]]) { return toC(hrwvBody(vid0, iid, base, u, h, hc, idx, k, lod)); }
// 左など：線分 iid ＝ 頂点 2 iid と 2 iid ＋ 1（HLVert の並び）
vertex WO segwv(uint vid [[vertex_id]], uint iid [[instance_id]], constant V* vs [[buffer(0)]], constant U& u [[buffer(1)]], constant float4& k [[buffer(5)]]) {
    V a = vs[iid * 2], b = vs[iid * 2 + 1];
    float4 wa = u.model * float4(a.p.xyz, 1), wb = u.model * float4(b.p.xyz, 1);
    return wideLine(proj(u, wa), proj(u, wb), a.c, b.c, wa.xyz, wb.xyz, float2(0), float2(0), vid, k, 0, 0);
}
// 3D のくさび（断面カットの「3D」）：絵の x・y・z 軸（cut.w）のまわりの角度で、どの殻も中身も同じ所を切る（cut.y 真ん中・cut.z 開きの半分。負は中だけ描く）
//   角度の 0：y 軸のまわりは +z、x 軸のまわりは +y、z 軸のまわりは +x から測る
inline bool cut3D(float3 p, constant U& u) {
    int k = int(u.cut.w + 0.5);
    float2 q = k == 0 ? float2(p.y, p.z) : k == 1 ? float2(p.z, p.x) : float2(p.x, p.y);
    float a = atan2(q.y, q.x) - u.cut.y;
    a -= 2.0 * M_PI_F * floor((a + M_PI_F) / (2.0 * M_PI_F));
    return (abs(a) < abs(u.cut.z)) != (u.cut.z < 0.0);
}
inline float4 wlfBody(WO in, constant U& u) {
    if (halfCut(in.wp, u)) discard_fragment();
    if (u.cut.x > 7.5) { if (moonCut(in.ph, in.wp, u)) discard_fragment(); }   // 三日月切り
    else if (u.cut.x > 5.5) { if (cut3D(in.wp, u)) discard_fragment(); }   // 3D のくさび
    else if (u.cut.x > 4.5) { if ((in.ph.x > 0.0) != (u.cut.z < 0.0)) discard_fragment(); }   // 4D ばっさり：超平面の向こう側を消す（cut.z が負：向こう側だけ描く。分けた半分）
    else if (u.cut.x > 3.5) { if (dot(in.wp, u.cutN.xyz) > 0.0 && dot(in.wp, u.cut.yzw) > 0.0) discard_fragment(); }   // 2 枚の面の両方の側（地球の断面図のくさび）
    else if (u.cut.x > 2.5) { if (dot(in.wp, u.cutN.xyz) > u.cutN.w) discard_fragment(); }
    else if (u.cut.x > 0.5) {
        float a = (u.cut.x < 1.5 ? atan2(dot(in.wp, u.camR.xyz), dot(in.wp, cross(u.camR.xyz, u.camU.xyz))) : atan2(in.ph.y, in.ph.x)) - u.cut.y;
        a -= 2.0 * M_PI_F * floor((a + M_PI_F) / (2.0 * M_PI_F));
        if ((abs(a) < abs(u.cut.z)) != (u.cut.z < 0.0)) discard_fragment();   // cut.z が負：くさびの中だけ描く（引き出した 1 切れ）
    }
    float a = clamp((in.hw + 0.5 + in.sf * 0.5 - abs(in.side)) / (1.0 + in.sf), 0.0, 1.0);   // ふちは 1 画素（ぼかしの時は、そのぶん広く）やわらかく
    if (in.sf > 0.01) a = a * a * (3.0 - 2.0 * a);
    if (a <= 0.0) discard_fragment();
    return moonTone(float4(in.c.rgb, in.c.a * a * haloK(in.pos.xy, u) * sightK(in.pos.xy, in.wp, u)), in.ph, in.wp, u);
}
fragment float4 wlf(WO in [[stage_in]], constant U& u [[buffer(1)]]) { return wlfBody(in, u); }
fragment float4 wlfC(WOC in [[stage_in]], constant U& u [[buffer(1)]]) {
    WO o; o.pos = in.pos; o.c = float4(in.c); o.wp = in.wp; o.ph = in.ph; o.side = in.side; o.hw = float(in.hs.x); o.sf = float(in.hs.y);
    return wlfBody(o, u);
}
// 名前の札：文字の絵（色・ふちどり済み、アルファを掛けてある）を、いつも画面に向く板に貼る。奥行きは見ない（いつも見える）
struct LVert { float4 p; float4 uv; };
struct LO { float4 pos [[position]]; float2 uv; };
vertex LO lbv(uint vid [[vertex_id]], constant LVert* vs [[buffer(0)]], constant U& u [[buffer(1)]]) { LO o; o.pos = proj(u, float4(vs[vid].p.xyz, 1.0)); o.uv = vs[vid].uv.xy; return o; }
fragment float4 lbf(LO in [[stage_in]], texture2d<float> t [[texture(0)]]) { constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge); return t.sample(s, in.uv); }
// 花火の「光のはがき」：撮った画面を貼った板。uv.xy は写真の中の場所、uv.z は濃さ。k.x：横÷縦、k.y：画面で見て右のふちが uv.x の 1 側か（＋1）0 側か（−1）
struct CDO { float4 pos [[position]]; float4 uv; };
vertex CDO cardv(uint vid [[vertex_id]], constant LVert* vs [[buffer(0)]], constant U& u [[buffer(1)]]) { CDO o; o.pos = proj(u, float4(vs[vid].p.xyz, 1.0)); o.uv = vs[vid].uv; return o; }
fragment float4 cardf(CDO in [[stage_in]], texture2d<float> t [[texture(0)]], constant float4& k [[buffer(0)]]) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float2 p = (in.uv.xy - 0.5) * float2(k.x, 1.0), h = float2(k.x, 1.0) * 0.5, q = abs(p) - h;   // ふちからの距離（縦の長さを 1 とする）
    float d = max(q.x, q.y), aa = max(fwidth(d), 1e-4);
    float3 pic = t.sample(s, in.uv.xy).rgb;
    // ふち：上はピンク・右は水色（上下・右左の子供彗星と同じ色）・ほかは白。ひっくり返ったのが分かるように
    bool side = q.x > q.y;
    float3 fc = side ? (p.x * k.y > 0.0 ? float3(0.35, 0.9, 1.0) : float3(1.0)) : (p.y < 0.0 ? float3(1.0, 0.45, 0.8) : float3(1.0));
    float w = max(0.012, aa * 1.5), line = smoothstep(-w - aa, -w, d), glow = 0.45 * exp(min(0.0, d + w) / 0.02);
    float a = in.uv.z;
    return float4(mix(pic, fc, clamp(line + glow, 0.0, 1.0)), clamp(a + line * 0.6 * step(0.001, a), 0.0, 1.0));
}
// 360° の光のはがき：まわり 6 枚の写真（立方体）を、泡の全面に。uv.xyz：打ち上げた所から見た向き、uv.w：濃さ。k：上・右・前の向き（そこに小さな輪の印：上はピンク・右は水色・前は白）
fragment float4 panof(CDO in [[stage_in]], texturecube<float> t [[texture(0)]], constant float4* k [[buffer(0)]]) {
    constexpr sampler s(filter::linear, mip_filter::linear);
    float3 v = normalize(in.uv.xyz), pic = t.sample(s, float3(-v.x, v.y, v.z)).rgb;
    const float3 col[3] = { float3(1.0, 0.45, 0.8), float3(0.35, 0.9, 1.0), float3(1.0) };
    float a = in.uv.w, ring = 0.0;
    for (int i = 0; i < 3; i++) {
        float d = abs(acos(clamp(dot(v, k[i].xyz), -1.0, 1.0)) - 0.14), aa = max(fwidth(d), 1e-4);
        float r = 0.85 * (1.0 - smoothstep(0.0018, 0.0018 + aa * 1.5, d)), g = 0.3 * exp(-d / 0.008);
        pic = mix(pic, col[i], clamp(r + g, 0.0, 1.0)); ring = max(ring, r);
    }
    return float4(pic, clamp(a + ring * 0.5 * step(0.001, a), 0.0, 1.0));
}
// はがき「視界いっぱい」：画面の 1 点ごとに、自分のいる所 W からその向き v へまっすぐ（大円で）進んで、泡 { q：q・P ＝ cos t } に最初に当たる所の写真の色を出す。
//   W からの点は cos s・W ＋ sin s・v。a ＝ W・P、b ＝ v・P とすると a cos s ＋ b sin s ＝ cos t。当たらない向きは、すけて本物の景色
//   k[0〜2]：輪の印の向き、k[3]：（b を作る 3 つ・a）、k[4〜6].xyz：v → 写真の向き・w：cos t／sin t／濃さ、k[7]：W の写真の向きの成分・近すぎる当たりを捨てる角度
fragment float4 panofull(CDO in [[stage_in]], texturecube<float> t [[texture(0)]], constant float4* k [[buffer(0)]]) {
    constexpr sampler s(filter::linear, mip_filter::linear);
    float3 v = normalize(in.uv.xyz);
    float a = k[3].w, b = dot(v, k[3].xyz), ct = k[4].w, sn = k[5].w, r = length(float2(a, b)), m = r - abs(ct);
    float edge = smoothstep(0.0, max(fwidth(m), 1e-6) * 1.5, m); if (r < 0.9999) { if (m <= 0.0) discard_fragment(); } else edge = 1.0;
    float h = acos(clamp(ct / max(r, 1e-6), -1.0, 1.0)), f = precise::atan2(b, a), s1 = f - h, s2 = f + h;
    if (s1 < k[7].w) s1 += 2.0 * M_PI_F;
    if (s2 < k[7].w) s2 += 2.0 * M_PI_F;
    float g = min(s1, s2);
    if (g > M_PI_F + 1e-3) discard_fragment();                          // 遠回りの像は、ダイブの画面と同じく出さない
    float3 q = normalize((cos(g) * k[7].xyz + sin(g) * (k[4].xyz * v.x + k[5].xyz * v.y + k[6].xyz * v.z)) / sn);
    float3 pic = t.sample(s, float3(-q.x, q.y, q.z), level(0.0)).rgb;
    const float3 col[3] = { float3(1.0, 0.45, 0.8), float3(0.35, 0.9, 1.0), float3(1.0) };
    for (int i = 0; i < 3; i++) {
        float d = abs(acos(clamp(dot(q, k[i].xyz), -1.0, 1.0)) - 0.14), aa = max(fwidth(d), 1e-4);
        pic = mix(pic, col[i], clamp(0.85 * (1.0 - smoothstep(0.0018, 0.0018 + aa * 1.5, d)) + 0.3 * exp(-d / 0.008), 0.0, 1.0));
    }
    return float4(pic, k[6].w * edge);
}
// 札をあとから（濃さ a をかける。札の絵は濃さをかけた色なので、4 つともかける）
fragment float4 lbfA(LO in [[stage_in]], texture2d<float> t [[texture(0)]], constant float& a [[buffer(0)]]) { constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge); return t.sample(s, in.uv) * a; }
// 光の彗星：頭（コマ）と尾を、画面に向く板に光の式で描く（足し合わせ）。q.xy：板の上の位置（頭は −1〜1 の丸、尾は x が頭からの割合 0〜1・y が横 −1〜1）、q.z：0 頭・1 尾、q.w：濃さ
//   q.z：4 通った極・目印（色の光と十字のきらめき）・5 まだの極・目印（色の光の輪）。c：その色
struct CV { float4 p; float4 q; float4 c; };
struct CMO { float4 pos [[position]]; float4 q; float4 c; };
vertex CMO cmv(uint vid [[vertex_id]], constant CV* vs [[buffer(0)]], constant U& u [[buffer(1)]]) { CMO o; o.pos = proj(u, float4(vs[vid].p.xyz, 1.0)); o.q = vs[vid].q; o.c = vs[vid].c; return o; }
// 尾の帯の角を丸く：横のふちは 0 へなめらかに消し、頭の側の端は丸いふた（カプセルの端のように）。s：頭からの割合、v：横（−1〜1）
inline float tailWin(float s, float v) {
    float cap = max(0.0, 1.0 - s / 0.07), av = abs(v);
    return 1.0 - smoothstep(0.5, 1.0, length(float2(av, cap * av)));   // 真ん中（v ＝ 0）は頭までつながる。角だけ丸く
}
fragment float4 cmf(CMO in [[stage_in]], constant float4& tm [[buffer(2)]]) {
    float sp = clamp(tm.y, 0.0, 1.0), t = tm.x * (1.0 + 2.5 * sp), glow = 1.0 + 0.7 * sp;   // 速いほど、すじが速く流れて明るく（派手に）
    float3 col;
    if (in.q.z > 21.5) {
        // 子供彗星の尾の色の下地（kind 22、上にのせる重ね方）：明るい網目の上でも、尾の色が白く飛ばないように。q・c は kind 19 と同じ
        float s = clamp(in.q.x, 0.0, 1.0), v = in.q.y, sd = in.c.w * 5.3;
        float stri = 0.8 + 0.2 * sin(v * 15.0 + s * 9.0 - t * 1.6 + sd) * sin(v * 8.0 - s * 6.0 + t * 0.8 + sd * 1.7);
        float a = (exp(-v * v * 4.5) * 0.5 + exp(-v * v * 16.0) * 0.45) * pow(1.0 - s, 1.25) * stri * (1.0 - smoothstep(0.7, 1.0, abs(v))) * tailWin(s, v);
        return float4(mix(in.c.rgb, float3(0.35, 0.45, 1.0), (in.c.w < 5.5 ? 0.1 : 0.4) * s), in.q.w * a);   // 0〜5（前後・右左・上下）は、向きの色のまま
    }
    if (in.q.z > 20.5) {
        // 泡の糸（kind 21、上にのせる重ね方）：q.y は帯の横 −1〜1。真ん中は細く白い光の芯、まわりに糸の色のにじみ
        float v = abs(in.q.y), fw = max(fwidth(in.q.y), 1e-4);
        float core = 1.0 - smoothstep(max(0.0, 0.13 - fw), 0.13 + fw, v), halo = 0.6 * exp(-v * v * 6.0) * (1.0 - smoothstep(0.7, 1.0, v));
        return float4(mix(in.c.rgb, float3(1.0), 0.35 * core), in.q.w * max(core, halo));
    }
    if (in.q.z > 19.5) {
        // 子供彗星の頭（kind 20）：白い芯・色の光・ふんわり広がるコマ・細い十字のきらめき（ゆっくりまたたく）
        float2 p = in.q.xy; float r = length(p), fade = 1.0 - smoothstep(0.6, 1.0, r);
        float3 c = in.c.rgb, cw = mix(c, float3(1.0), 0.6);
        float ph = in.c.r * 7.0 + in.c.g * 13.0 + in.c.b * 3.0, tw = 0.85 + 0.15 * sin(t * 3.1 + ph) * sin(t * 1.7 + ph * 0.6);
        float core = exp(-r * r / 0.0032), inner = exp(-r * r / 0.02), coma = exp(-r / 0.16);
        float ray = exp(-abs(p.x) * 55.0) * exp(-abs(p.y) * 5.0) + exp(-abs(p.y) * 55.0) * exp(-abs(p.x) * 5.0);
        col = (float3(1.0) * core * 1.8 + mix(c, float3(1.0), 0.35) * inner * 0.6 + c * coma * 0.4 + cw * ray * 0.4 * tw) * fade * tw;
        return float4(col, in.q.w);
    }
    if (in.q.z > 18.5) {
        // 子供彗星の尾（kind 19）：q.x は頭からの割合 0〜1、q.y は横 −1〜1、c はその彗星の色、c.w は尾の番号（模様をずらす）
        //   うすく広がるちりの尾・細く明るいイオンの芯・縦に流れるすじ・流れるきらきらの粒。頭は白く、先へ行くほど自分の色から青く淡く
        float s = clamp(in.q.x, 0.0, 1.0), v = in.q.y, sd = in.c.w * 5.3;
        float3 c = in.c.rgb, tip = mix(c, float3(0.35, 0.5, 1.0), in.c.w < 5.5 ? 0.1 : 0.45);
        float edge = 1.0 - smoothstep(0.7, 1.0, abs(v)), fall = pow(1.0 - s, 1.7);
        float dust = exp(-v * v * 5.0), ion = exp(-v * v * mix(90.0, 30.0, s)), mid = exp(-v * v * mix(28.0, 12.0, s));
        float stri = 0.74 + 0.26 * sin(v * 15.0 + s * 9.0 - t * 1.6 + sd) * sin(v * 8.0 - s * 6.0 + t * 0.8 + sd * 1.7);
        float3 body = mix(mix(float3(1.0, 0.98, 0.94), c, smoothstep(0.0, 0.12, s)), tip, smoothstep(0.35, 1.0, s));
        col = (body * dust * 0.14 * stri + body * mid * 0.24 * stri + mix(float3(1.0), c, smoothstep(0.0, 0.5, s)) * ion * 0.6) * fall;
        float2 g = float2(s * 34.0 + t * 1.5, v * 2.6 + sd), id = floor(g), f = fract(g) - 0.5;   // きらきら：尾に沿って後ろへ流れる粒
        float h = fract(sin(dot(id, float2(127.1, 311.7)) + sd) * 43758.5453), h2 = fract(h * 57.31);
        float2 o = (float2(h, h2) - 0.5) * 0.5, q = (f - o) * float2(1.0, 1.15);
        float spark = step(0.62, h2) * exp(-dot(q, q) * 90.0) * (0.45 + 0.55 * sin(t * (4.0 + 6.0 * h) + h * 40.0));
        col += mix(float3(1.0), c, 0.35) * max(0.0, spark) * 0.8 * pow(1.0 - s, 0.8) * dust;
        return float4(col * edge * tailWin(s, v), in.q.w);
    }
    if (in.q.z > 17.5) {
        // やわらかい光の玉（kind 18）：まん中ほど明るく、ふちへ なめらかに消える（輪も芯もない。なめらかの「自分のまわりの光」）
        float r = length(in.q.xy);
        return float4(in.c.rgb, in.q.w * exp(-r * r * 4.0) * (1.0 - smoothstep(0.8, 1.0, r)));   // 濃さで消す（上にのせる重ね方でも、足し合わせでも使える）
    }
    if (in.q.z > 16.5) {
        // 立体の矢印の面（kind 17）：q.x は面の明るさ（光の当たり方）
        return float4(in.c.rgb * in.q.x, in.q.w);
    }
    if (in.q.z > 15.5) {
        // 小さな金平糖（kind 16）：まるい玉のふちに 11 個のまるいでこぼこ。でこぼこの先がきらっと光り、まん中ほど明るい。
        //   左上に小さなつや（粒が回ると、つやも回る）。まわりにうっすらにじむ光
        float2 p = in.q.xy; float r = length(p), th = atan2(p.y, p.x);
        float bump = pow(0.5 + 0.5 * cos(th * 11.0), 1.5), R = 0.78 + 0.2 * bump, fw = max(fwidth(r), 1e-4);
        float core = 1.0 - smoothstep(R - 0.05 - fw, R + fw, r), sh = sqrt(max(0.0, 1.0 - (r / R) * (r / R)));
        float tip = core * smoothstep(0.6, 0.95, r / R) * bump;
        float halo = exp(-max(r - R, 0.0) * max(r - R, 0.0) * 8.0) * (1.0 - core);
        float2 g = p - float2(-0.25, 0.25); float hot = exp(-dot(g, g) * 8.0);
        return float4(in.c.rgb * (core * (0.3 + 0.55 * sh) + tip * 0.4 + halo * 0.3) + float3(1.0) * hot * core * 0.35, in.q.w);
    }
    if (in.q.z > 14.5) {
        // 光のビーズ（kind 15）：q.xy はビーズの半径を 1 とした位置（楕円は頂点の側で引きのばす）。
        //   玉はふちがはっきりして（ふちに少し明るい輪）、まん中ほど明るい（光る玉）。まわりにうっすらにじむ光
        float2 p = in.q.xy; float r = length(p), fw = max(fwidth(r), 1e-4);
        float core = 1.0 - smoothstep(0.95 - fw, 1.0 + fw, r), rim = core * smoothstep(0.7, 0.95, r);
        float sh = sqrt(max(0.0, 1.0 - r * r));
        float halo = exp(-max(r - 0.9, 0.0) * max(r - 0.9, 0.0) * 5.0) * (1.0 - core);
        float hot = exp(-r * r * 6.0);
        return float4(in.c.rgb * (core * (0.3 + 0.6 * sh) + rim * 0.45 + halo * 0.3) + float3(1.0) * hot * core * 0.35, in.q.w);
    }
    if (in.q.z > 11.5) {
        // 「»」の 1 つを初心者マークのように前後に引きのばした矢印（kind 12）：太い腕の「＞」、先はとがり（約 60°）、腕のはしは上下に水平に切る。角はほんの少しだけ丸い。
        //   6 つの角の多角形（先・外の上・内の上・内の切りこみ・内の下・外の下）の本当の距離を測り、0.08 だけふくらませて角を丸める（やさしく、腕は細め）
        //   （多角形はそのぶん小さめに作る。内の切りこみの角はとがったまま）
        float2 p = in.q.xy;
        float2 v[6] = { float2(0.52, 0.0), float2(-0.04, 0.33), float2(-0.24, 0.33), float2(0.32, 0.0), float2(-0.24, -0.33), float2(-0.04, -0.33) };
        float dd = dot(p - v[0], p - v[0]), sg = 1.0;
        for (int i = 0, j = 5; i < 6; j = i, i++) {
            float2 e = v[j] - v[i], w = p - v[i], b = w - e * clamp(dot(w, e) / dot(e, e), 0.0, 1.0);
            dd = min(dd, dot(b, b));
            bool c0 = p.y >= v[i].y, c1 = p.y < v[j].y, c2 = e.x * w.y > e.y * w.x;
            if ((c0 && c1 && c2) || (!c0 && !c1 && !c2)) sg = -sg;
        }
        float d = sg * sqrt(dd) - 0.08;
        float fw = max(fwidth(d), 1e-4), core = 1.0 - smoothstep(-fw, fw, d);
        float halo = exp(-max(d, 0.0) * max(d, 0.0) / 0.006) * (1.0 - core);
        //   陰影：上の腕は 1、下の腕は c.w の明るさ（折り紙のように少し折った腕に光が当たる）。境目はなめらかに。うしろほど少し暗く
        float shade = mix(in.c.w, 1.0, smoothstep(-0.04, 0.04, p.y)) * (0.82 + 0.18 * smoothstep(-0.3, 0.5, p.x));
        return float4((mix(in.c.rgb, float3(1.0), 0.25) * core * 1.05 + in.c.rgb * halo * 0.8) * shade, in.q.w);
    }
    if (in.q.z > 10.5) {
        // 矢印のポリゴンのまわりの光（kind 11）：帯の真ん中ほど明るく、ふちで 0 へ（q.y：帯の横 −1〜1）
        float x = in.q.x, dx = max(0.0, -x) + max(0.0, x - in.c.w), d = length(float2(dx, in.q.y));   // 丸いカプセルの中の距離
        float g = exp(-d * d * 3.5) * (1.0 - smoothstep(0.7, 1.0, d));
        return float4(in.c.rgb * g * 0.7, in.q.w);
    }
    if (in.q.z > 9.5) {
        // 矢印のポリゴンの芯（kind 10）：くっきりした光の帯（ふちは 1 画素ぶんやわらかく）
        float x = in.q.x, dx = max(0.0, -x) + max(0.0, x - in.c.w), d = length(float2(dx, in.q.y));   // 丸いカプセル（はしも先も丸く）
        float core = 1.0 - smoothstep(0.45, 1.0, d), w = fwidth(d);
        core = max(core, 1.0 - smoothstep(0.45, 0.45 + 1.5 * w, d)) * (1.0 - smoothstep(1.0 - w, 1.0, d));   // ふちは画素の大きさでやわらかく（ギザギザしない）
        return float4(mix(in.c.rgb, float3(1.0), 0.45) * core * 1.8, in.q.w);
    }
    if (in.q.z > 8.5) {
        // レンズフレアの横の筋（kind 9）：細く横に伸びる光（真ん中ほど明るい）
        float2 p = in.q.xy; float g = exp(-p.y * p.y * 4.0) * pow(max(0.0, 1.0 - abs(p.x)), 2.5);
        return float4(in.c.rgb * g, in.q.w);
    }
    if (in.q.z > 7.5) {
        // レンズフレアの光の輪（kind 8）：やわらかい円盤にうすい縁（レンズの中で反射した光のゴースト）
        float r = length(in.q.xy);
        float disc = exp(-r * r * 3.0) * 0.6 + exp(-pow((r - 0.82) / 0.08, 2.0)) * 0.5;
        return float4(in.c.rgb * disc * (1.0 - smoothstep(0.92, 1.0, r)), in.q.w);
    }
    if (in.q.z > 6.5) {
        // 予定の道の光の矢印（kind 7）：進む向き（板の x）を指す「＞」の形の光。白い芯と、まわりの色の光（c）。q.w：濃さ
        float2 p = in.q.xy; float r = length(p);
        float2 tip = float2(0.42, 0.0);
        float2 a0 = float2(-0.3, 0.5) - tip, a1 = float2(-0.3, -0.5) - tip, pa = p - tip;
        float d0 = length(pa - a0 * clamp(dot(pa, a0) / dot(a0, a0), 0.0, 1.0)), d1 = length(pa - a1 * clamp(dot(pa, a1) / dot(a1, a1), 0.0, 1.0));
        float d = min(d0, d1);
        float core = exp(-d * d / 0.006), halo = exp(-d * d / 0.04);
        col = (mix(in.c.rgb, float3(1.0), 0.5) * core * 2.0 + in.c.rgb * halo * 0.8) * (1.0 - smoothstep(0.8, 1.0, r));
        return float4(col, in.q.w);
    }
    if (in.q.z > 5.5) {
        // 当たった瞬間（kind 6、q.w が光の強さ 1 → 0）：星の色の混じった光が弾けて、輪が広がる・十字の長い光
        float2 p = in.q.xy; float r = length(p), fl = in.q.w;
        float3 c = in.c.rgb, cw = mix(c, float3(1.0), 0.55);
        float ringR = 0.22 + 0.62 * (1.0 - fl), ring = exp(-pow((r - ringR) / 0.05, 2.0)) * fl;
        float burst = exp(-r * r / 0.035) * fl * fl * 2.2;
        float sp = (exp(-abs(p.x) * 30.0) * exp(-abs(p.y) * 1.6) + exp(-abs(p.y) * 30.0) * exp(-abs(p.x) * 1.6)) * fl * 1.3;
        col = (cw * burst + c * ring * 1.3 + cw * sp) * (1.0 - smoothstep(0.85, 1.0, r));
        return float4(col, 1.0);
    }
    if (in.q.z > 3.5) {
        float2 p = in.q.xy; float r = length(p), fade = 1.0 - smoothstep(0.7, 1.0, r);
        float3 c = in.c.rgb, cw = mix(c, float3(1.0), 0.55);
        float ph = in.c.r * 7.0 + in.c.g * 13.0 + in.c.b * 3.0, tw = 0.82 + 0.18 * sin(t * 2.6 + ph) * sin(t * 1.3 + ph * 0.7);   // またたき（色ごとにずれる）
        if (in.q.z < 4.5) {
            // 通った：白い芯・色の光・ぼんやりした外の光・十字のきらめき（細い斜めの十字も少し）
            float core = exp(-r * r / 0.004), halo = exp(-r * r / 0.03), outer = exp(-r / 0.2);
            float2 d = float2(p.x + p.y, p.x - p.y) * 0.7071;
            float sp = exp(-abs(p.x) * 38.0) * exp(-abs(p.y) * 3.2) + exp(-abs(p.y) * 38.0) * exp(-abs(p.x) * 3.2);
            float sd = exp(-abs(d.x) * 45.0) * exp(-abs(d.y) * 6.0) + exp(-abs(d.y) * 45.0) * exp(-abs(d.x) * 6.0);
            col = (float3(1.0) * core * 1.8 + c * (halo * 1.1 + outer * 0.35) + cw * (sp * 0.75 + sd * 0.25) * tw) * fade;   // 白く光る星に、極の色がほんのり
        } else {
            // まだ：色の光の輪（中はうすく）
            float ring = exp(-pow((r - 0.3) / 0.055, 2.0)), inner = exp(-r * r / 0.03);
            col = (c * ring * 1.0 + c * inner * 0.22 + cw * exp(-r * r / 0.002) * 0.35) * fade * (0.9 + 0.1 * tw);
        }
        return float4(col, in.q.w);
    }
    if (in.q.z < 0.5) {
        // 頭：白く飛んだ核・青白い内側の光・青緑のコマ（ぼんやり広がる）
        float r = length(in.q.xy), fade = 1.0 - smoothstep(0.55, 0.98, r);
        // カーブの時のゆがみ（c.xy：曲がる向き・強さ）：核は曲がる側へ少し出て、コマは反対（外側・後ろ）へ引きずられて伸びる
        float2 wv = in.c.xy; float wm = min(1.0, length(wv));
        if (wm > 1e-3) {
            float2 u = wv / length(wv), p = in.q.xy; float a = dot(p, u) - 0.05 * wm, b = dot(p, float2(-u.y, u.x));
            a = a < 0.0 ? a / (1.0 + 1.1 * wm) : a * (1.0 + 0.4 * wm); b *= 1.0 + 0.3 * wm;
            r = length(float2(a, b));
        }
        // 巨大彗星（c.z：大きさの割合 0〜1）：芯と内側の光を太く、コマを明るく（引きの絵でも、ひと目でわかる光の玉に）
        float gb = in.c.z;
        //   白い芯は出さず、真ん中を少し暗くした光の玉にする（足し合わせで真っ白に飛ぶと、中のふつうの彗星が見えない）
        float core = exp(-r * r / 0.0035) * (1.0 - gb), inner = exp(-r * r / (0.03 * (1.0 + 2.0 * gb))) * (1.0 - 0.55 * gb), coma = exp(-r / (0.22 * (1.0 + 0.3 * gb))) * (1.0 + 1.2 * gb);
        float hollow = 1.0 - gb * 0.8 * (1.0 - smoothstep(0.03, 0.28, r));
        float tw = 0.93 + (0.07 + 0.12 * sp) * sin(t * 2.3) * sin(t * 1.7 + 1.0);      // ゆらめく（速いほど強く）
        col = (float3(1.0) * core * 2.2 * glow + float3(0.85, 0.95, 1.0) * inner * 0.9 * glow + float3(0.45, 0.95, 0.85) * coma * (0.45 + 0.35 * sp)) * fade * tw * hollow;
    } else if (in.q.z > 2.5) {
        // イオンの尾（寄った時）：細めの青い光。まっすぐ長く、縦のすじ（磁力線に沿うガス）が入って、ゆっくり流れる
        float s = clamp(in.q.x, 0.0, 1.0), v = in.q.y;
        float g = exp(-v * v * 5.0), fil = 0.62 + 0.38 * (0.5 + 0.5 * sin(v * 23.0 + s * 4.0 - t * 0.6)) * (0.6 + 0.4 * sin(v * 9.0 - s * 7.0 + t * 0.4));
        float fall = pow(1.0 - s, 1.1) * smoothstep(0.0, 0.06, s);
        col = mix(float3(0.55, 0.78, 1.0), float3(0.25, 0.45, 1.0), s) * g * fil * fall * 0.9 * glow * tailWin(s, v);
    } else if (in.q.z > 1.5) {
        // ちりの尾（寄った時）：頭の所は白く、先へ行くほど扇のように広がって淡く（形はハレ・ボップ彗星の写真のように）
        float s = clamp(in.q.x, 0.0, 1.0), v = in.q.y;
        float g = exp(-v * v * 2.2) + 0.25 * exp(-(v - 0.6) * (v - 0.6) * 10.0);        // 片方のふちが少し明るい
        //   明るさは白く飛ばない所まで（足し合わせで 1 を超えると、白く飛んだ所のふちが尾を横切るまっすぐな線＝四角い切れ目に見える）
        float fall = pow(1.0 - s, 2.2) * 0.42 + exp(-s * 5.0) * 0.2;
        col = mix(float3(1.0, 0.97, 0.9), float3(0.55, 0.75, 1.0), smoothstep(0.0, 0.7, s)) * g * fall * glow * tailWin(s, v);   // 色はふつうの尾と同じ（白 → 青白）
    } else {
        // 尾：ふちはぼかし（ガウス）、真ん中に細い光のすじ（イオンの尾）、流れるすじ模様。先へ行くほど淡く・青く
        float s = clamp(in.q.x, 0.0, 1.0), v = in.q.y;
        float g = exp(-v * v * 4.0), core = exp(-v * v * 36.0), ion = exp(-v * v * 12.0);
        float stri = 0.78 + 0.22 * sin(v * 17.0 + s * 11.0 - t * 1.7) * sin(v * 7.0 - s * 5.0 + t * 0.9);
        float fall = pow(1.0 - s, 1.5);
        float3 dust = mix(float3(1.0, 0.97, 0.9), float3(0.55, 0.75, 1.0), s);
        col = (dust * g * 0.5 + float3(0.9, 0.97, 1.0) * core * 0.85 + float3(0.45, 0.7, 1.0) * ion * 0.35) * fall * stri * tailWin(s, v);
    }
    return float4(col, in.q.w);
}
struct QO { float4 pos [[position]]; float2 uv; };   // 画面いっぱいの三角形（背景・縮める）
// 宇宙モードの星（球面さんぽと同じ S³ の星）：右は超球の上を殻と同じ 4D の回転・遠近で、左は 4 つ目を落とした影 (x, y, w)（球の中に詰まる）。
//   カメラに向いた小さな板に、光の点（芯とにじみ）を足し合わせて描く。明るい星ほど大きく。右の超球の奥（4D の裏）の星は少し暗く
struct Star { float4 p; float4 c; };
// さんぽと同じ空（実験）の天の川の淡い光：さんぽの画面と同じ式（bandGlow）を、画面全体に 1 回だけ。
//   画素ごとに、その向きへ出る光の道（S³ の大円）が天の川の大円（y・z）にどれだけ近づくかで光らせる（遠回りの像も式に入っている）
struct SkyU { float4 P, R, U, F; float2 res; float tanF; float sz; float lum; float maxD; float pad0; float pad1; };
struct SkyO { float4 pos [[position]]; float2 ndc; };
vertex SkyO skyHazeV(uint vid [[vertex_id]]) {
    float2 p = float2(vid == 1 ? 3.0 : -1.0, vid == 2 ? 3.0 : -1.0);
    SkyO o; o.pos = float4(p, 0.0, 1.0); o.ndc = p; return o;
}
inline float skyBand(float4 p0, float4 v, float4 a1, float4 a2, float sig) {
    float pa = dot(p0, a1), pb = dot(p0, a2), va = dot(v, a1), vb = dot(v, a2);
    float a = 1.0 - pa * pa - pb * pb, c = 1.0 - va * va - vb * vb, b = -(pa * va + pb * vb);
    float m = 0.5 * (a + c), r = sqrt(max(0.0, 0.25 * (a - c) * (a - c) + b * b));
    float lmin = max(0.0, m - r), lmax = m + r, s2 = sig * sig;
    return exp(-lmin / s2) * sqrt(s2 / (s2 + lmax - lmin));
}
fragment float4 skyHazeF(SkyO in [[stage_in]], constant SkyU& u [[buffer(1)]]) {
    float asp = u.res.x / u.res.y;
    float4 v = normalize(u.R * (in.ndc.x * u.tanF * asp) + u.U * (in.ndc.y * u.tanF) + u.F);
    float g1 = skyBand(u.P, v, float4(0.0, 1.0, 0.0, 0.0), float4(0.0, 0.0, 1.0, 0.0), 0.16);                 // 天の川（青白）
    float g2 = skyBand(u.P, v, float4(0.7071, 0.7071, 0.0, 0.0), float4(0.0, 0.0, 0.7071, -0.7071), 0.3);      // 淡い星雲の帯（赤紫。さんぽと同じ）
    return float4(u.lum * (g1 * float3(0.42, 0.46, 0.62) + g2 * float3(0.30, 0.08, 0.26)), 0.0);
}
// さんぽと同じ空の天の川：ダイブの天の川と同じ作り方。帯（y・z の大円のまわり）の星を、少し大きくやわらかい光の粒に（密な所ほど重なって白っぽく浮かぶ）
// 星を正確な位置に（実験）：自分から星までの光の道（S³ の大円 P cos t + w sin t、0 < t < d）が、球層（座標 k ＝ 決まった値の球面）を何枚通るか数え、
//   通った殻 1 枚ごとにガラスで暗くする（tr 倍）。x.on ＝ 0 なら暗くしない（全部奥：殻のあとから足さない描き方の時）
struct SkyX { float4 fam; float n; float tr; float on; float pad; };
inline float shellT(float4 P, float4 w, float d, constant float* lv, constant SkyX& x) {
    if (x.on < 0.5) return 1.0;
    float cnt = 0.0; int n = int(x.n);
    for (int k = 0; k < 4; k++) {
        if (x.fam[k] < 0.5) continue;
        float pk = P[k], vk = w[k], A = sqrt(pk * pk + vk * vk);
        if (A < 1e-5) continue;
        float ph = atan2(vk, pk);                                         // 座標 k は A cos(t − ph)
        for (int i = 0; i < n; i++) {
            float c = lv[i]; if (abs(c) >= A) continue;
            float a = acos(c / A);
            for (int sg = -1; sg <= 1; sg += 2) {
                float t0 = ph + float(sg) * a; t0 -= 2.0 * M_PI_F * floor(t0 / (2.0 * M_PI_F));
                if (t0 < d) cnt += 1.0;
                if (t0 + 2.0 * M_PI_F < d) cnt += 1.0;
            }
        }
    }
    return pow(x.tr, cnt);
}
// さんぽの星（vstar と同じ写し方・明るさ・大きさ）＋ 通った殻の数で暗く
struct SkyStarU { float4 P, R, U, F; float2 res; float tanF; float fovY; int lens; float fog; float lum; float maxD; float edr; float px; float spad0; float spad1; };
struct SkyStarO { float4 pos [[position]]; float sz [[point_size]]; float3 col; };
vertex SkyStarO hlSkyStarV(uint vid [[vertex_id]], const device Star* st [[buffer(0)]], constant SkyStarU& u [[buffer(1)]], constant float* lv [[buffer(3)]], constant SkyX& x [[buffer(4)]]) {
    SkyStarO o; o.pos = float4(3.0, 3.0, 0.0, 1.0); o.sz = 1.0; o.col = float3(0.0);
    Star s = st[vid >> 1];
    float c = clamp(dot(s.p, u.P), -1.0, 1.0); float4 w = s.p - c * u.P; float l = length(w);
    if (l < 1e-5) return o;
    w /= l; float d = acos(c);
    if ((vid & 1u) == 1u) { w = -w; d = 2.0 * M_PI_F - d; }
    if (d > u.maxD) return o;
    float3 dir = float3(dot(w, u.R), dot(w, u.U), -dot(w, u.F));
    if (dir.z > -1e-3 && u.spad0 <= 0.0) return o;
    float asp = u.res.x / u.res.y; float2 uv = float2(dir.x / (-dir.z) / (u.tanF * asp), dir.y / (-dir.z) / u.tanF);
    if (u.spad0 > 0.0) { float l = length(dir.xy), r = fishTh(l, dir.z) * u.spad0; uv = l > 1e-9 ? dir.xy / l * r / float2(asp, 1.0) : float2(0.0); }   // 超広角（魚眼）
    if (abs(uv.x) > 1.05 || abs(uv.y) > 1.05) return o;
    float sn = sin(d), b = s.c.w * min(8.0, 0.8 / max(sn * sn, 0.02)) * exp(-d * u.fog * 0.35) * u.lum;
    float T = shellT(u.P, w, d, lv, x);
    if (b * T < 0.003) return o;
    o.pos = float4(uv, 0.0, 1.0);
    o.sz = clamp((1.6 + 2.4 * sqrt(b)) * u.px, 1.5, 28.0);
    o.col = s.c.rgb * b * T;
    return o;
}
fragment float4 hlSkyStarF(SkyStarO in [[stage_in]], float2 pc [[point_coord]]) {
    float r2 = dot(pc - 0.5, pc - 0.5) * 4.0;
    float3 c = in.col * (exp(-r2 * 10.0) + 0.18 * exp(-r2 * 3.0)) * (1.0 - smoothstep(0.7, 1.0, r2));
    return float4(min(c, float3(1.0)), 0.0);
}
struct BGO { float4 pos [[position]]; float3 col; float2 q; float ph; float tw; float hl; };
vertex BGO skyBandV(uint vid [[vertex_id]], uint iid [[instance_id]], const device Star* st [[buffer(0)]], constant SkyU& u [[buffer(1)]], constant float* lv [[buffer(3)]], constant SkyX& x [[buffer(4)]]) {
    BGO o; o.pos = float4(3.0, 3.0, 0.0, 1.0); o.col = float3(0.0); o.q = float2(0.0); o.ph = 0.0; o.tw = 0.0; o.hl = 0.0;
    Star s = st[iid >> 1];
    float band = exp(-(s.p.x * s.p.x + s.p.w * s.p.w) / 0.04);
    if (band < 0.08) return o;
    float c = clamp(dot(s.p, u.P), -1.0, 1.0); float4 w = s.p - c * u.P; float l = length(w);
    if (l < 1e-5) return o;
    w /= l; float d = acos(c);
    if ((iid & 1u) == 1u) { w = -w; d = 2.0 * M_PI_F - d; }
    if (d > u.maxD) return o;
    float3 dir = float3(dot(w, u.R), dot(w, u.U), -dot(w, u.F));
    if (dir.z > -1e-3 && u.pad1 <= 0.0) return o;
    float asp = u.res.x / u.res.y; float2 uv = float2(dir.x / (-dir.z) / (u.tanF * asp), dir.y / (-dir.z) / u.tanF);
    if (u.pad1 > 0.0) { float l = length(dir.xy), r = fishTh(l, dir.z) * u.pad1; uv = l > 1e-9 ? dir.xy / l * r / float2(asp, 1.0) : float2(0.0); }   // 超広角（魚眼）
    if (abs(uv.x) > 1.2 || abs(uv.y) > 1.2) return o;
    // 画素での半径：さんぽの星の大きさ × 帯ほど少し大きく × 近い星ほど大きく・遠い星（遠回りの像も）ほど小さく（ぼやけた輪で遠近をこわさない）
    float pf = clamp(pow(1.2 / max(d, 0.15), 0.5), 0.45, 1.6);
    // 粒ごとの個性（同じ光り方を並べない）：明るさ 0.25〜1.5 倍・大きさ 0.7〜1.3 倍・またたきの位相と速さ。少数だけ、ひときわ明るい粒
    uint hs = (iid >> 1) * 2654435761u; float h1 = float(hs & 1023u) / 1023.0, h2 = float((hs >> 10) & 1023u) / 1023.0, h3 = float((hs >> 20) & 1023u) / 1023.0;
    float ind = mix(0.25, 1.5, h1 * h1) * (h2 > 0.97 ? 1.8 : 1.0);
    float b = s.c.w, rpx = clamp(1.6 + 2.4 * sqrt(b), 1.6, 5.0) * u.sz * (1.0 + 0.7 * band) * 1.15 * pf * mix(0.7, 1.3, h2);
    o.ph = h3 * 6.2832; o.tw = 0.8 + 2.2 * h1;
    // 暗さに応じて光り方を変える：全体を暗くした時は、粒を小さく・にじみなし（芯だけ）。明るい時ほど、明るい粒から大きく・にじみを
    float gk = smoothstep(0.05, 0.9, u.lum), sb = clamp(ind * sqrt(b), 0.0, 2.0);
    rpx *= mix(0.55, 1.0, gk) * mix(0.85, 1.15, clamp(sb * 0.6, 0.0, 1.0)); o.hl = gk * clamp(sb, 0.2, 1.5);
    const float2 cs[6] = { float2(-1, -1), float2(1, -1), float2(1, 1), float2(-1, -1), float2(1, 1), float2(-1, 1) };
    float2 q = cs[vid % 6];
    o.pos = float4(uv + q * rpx * 2.0 / u.res, 0.0, 1.0); o.q = q; o.col = s.c.rgb * (min(2.2, 0.45 + 0.7 * b) * band * u.lum * ind) * shellT(u.P, w, d, lv, x);
    return o;
}
fragment float4 skyBandF(BGO in [[stage_in]], constant SkyU& u [[buffer(1)]]) {
    float d2 = dot(in.q, in.q); if (d2 > 1.0) discard_fragment();
    float a = exp(-d2 * mix(10.0, 7.0, min(1.0, in.hl))) + 0.1 * in.hl * exp(-d2 * 2.2);   // くっきりした芯と、明るさに応じたごく淡いにじみ
    float w = 1.0 + 0.3 * sin(u.pad0 * in.tw + in.ph);                  // 粒ごとにずれた、ゆっくりしたまたたき
    return float4(in.col * a * 0.9 * w, 0.0);
}
struct SO { float4 pos [[position]]; float4 c; float2 q; float ph; float sp; };   // ph：またたきの位相、sp：ぼかしの量（ズーム時の遠い星）
vertex SO stv(uint vid [[vertex_id]], uint iid [[instance_id]], const device Star* st [[buffer(0)]], constant U& u [[buffer(1)]], constant HR& h [[buffer(2)]], constant float4& k [[buffer(3)]], constant float4& tz [[buffer(4)]]) {
    // tz：時刻・またたきの強さ・遠近の強さ（ズームで寄るほど。遠い星を透明に・ぼかす）・引きの絵の遠近の強さ（超球の向こう側ほど）
    Star s = st[uint(float(iid) * k.z)];                                // k：大きさ・左右（0 右・1 左）・間引き（全体の何個に 1 個か。小数で、全体から均等に選ぶ）・明るさ
    float R = h.r.x; float3 P; float vis = 1.0, sblur = 0.0;
    if (k.y < 0.5) {
        float4 v = h.m4 * (s.p * R) + h.tr; float sk = h.q.z / max(h.d.x, h.q.z - v.w) * h.q.w; P = v.xyz * sk;
        if (h.fl.x > 0.0) { int a = int(h.fl.y + 0.5); P[a] -= h.fl.x * h.fl.z * (sk - h.q.w); }   // 切り口をまっすぐ（殻と同じ）
        vis = mix(0.45 + 0.55 * smoothstep(-0.1, 0.05, (v.w - R * R / h.q.z) / R), 1.0, h.bc.y) * hzA(s.p, h);
        float dp = dep4(v.w, h), bl = h.e.y * pow(dp, 1.5);
        vis *= (1.0 - 0.6 * h.e.x * pow(dp, 1.3)) / (1.0 + 3.0 * bl); sblur = bl;
        if (u.cut.x > 7.5) { float4 mv = h.m4 * (s.p * R); float4 md = mv - u.cutN; float mr = (u.cut.z - 3.0) * 4.0 * R; if (moonCut(u.cut.z > 2.5 ? float2((dot(md, md) - mr * mr) / (R * R), 0.0) : float2(dot(mv, u.cutN), u.cut.z > 0.5 ? dot(mv.xyz, cross(u.camR.xyz, u.camU.xyz)) : mv.w), P, u)) vis = 0.0; }   // 三日月切り：星も
        if (u.cut.x > 4.5 && u.cut.x < 5.5) { float sv = (h.m4 * (s.p * R))[clamp(int(u.cut.y + 0.5), 0, 3)] - u.cut.w; if ((sv > 0.0) != (u.cut.z < 0.0)) vis = 0.0; }   // 4D ばっさり：刃の向こう側の星も消す（分けた半分は向こう側だけ）
    } else if (k.y > 1.5) {                                             // 4D で切る：超平面（法線 h.r.w の軸）＝ h.r.z のすぐそばの星だけ（切り口の 3D の中に、遠近なしで。切った軸の所に w を置く）
        float4 v = h.m4 * (s.p * R); int ax = int(h.r.w + 0.5) % 4; float vk = v[ax];   // r.w：軸（4 を足してあれば w′ の向きが −1）
        float3 q = v.xyz; if (ax < 3) q[ax] = v.w * (h.r.w > 3.5 ? -1.0 : 1.0); P = q * h.q.w;
        float dw = (vk - h.r.z) / 0.07; vis = exp(-dw * dw);
        if (h.r.y > 0.0) vis = max(vis, 1.0 - smoothstep(h.r.y * 0.85, h.r.y, abs(vk - h.r.z)));   // 厚みのある切り口：板の中の星は全部
    } else { P = (u.model * float4(float3(s.p.x, s.p.y, s.p.w) * R, 1.0)).xyz; }
    float2 q = float2((vid == 1 || vid == 2 || vid == 4) ? 1.0 : -1.0, (vid == 2 || vid == 4 || vid == 5) ? 1.0 : -1.0);
    float b = s.c.w;
    // ズーム時の遠近（tz.z ＝ 寄った割合）：自分から遠い星ほど透明に・大きくぼかす（近くの星だけくっきり。画面がうるさくならない）
    // 天の川の帯（さんぽと同じ y・z の円のまわり：S³ の x・w が小さい所）の星：遠くても消さない（星が密に集まって、天の川に見える）
    float band = exp(-(s.p.x * s.p.x + s.p.w * s.p.w) / 0.04);
    float ed = length(u.eye.xyz - P), far = tz.z * smoothstep(0.25, 2.2, ed) * (1.0 - 0.85 * band);
    // 引きの絵：超球の真ん中より奥（向こう側）の星ほど（右の画面だけ）
    if (k.y < 0.5) { float rel = (ed - length(u.eye.xyz)) / max(0.1, h.r.x * h.q.w); far = max(far, tz.w * smoothstep(-0.5, 0.9, rel)); }
    vis *= 1.0 - 0.9 * far;
    // 遠近の星（h.e.z。4 方向レインボー）：遠い星ほど淡く（近い星がくっきり浮かんで、空間の奥行きがわかる）
    float pz = h.e.z;
    vis *= mix(1.0, clamp(pow(2.0 / max(ed, 0.05), 0.6), 0.2, 1.0), pz);
    // 寄った時：帯から外れた星は少し暗く（まぶしくない）、帯の星はそのまま（天の川が浮かぶ）
    if (k.y < 0.5 && tz.z > 0.0) { vis *= 1.0 - 0.35 * tz.z * (1.0 - band); }
    // 寄った時の帯の星は、少し大きくやわらかい光の粒に（星が密な所ほど重なって、天の川が白っぽく浮かぶ。まばらな所は暗いまま）
    float bz = (k.y < 0.5) ? band * tz.z : 0.0;
    //   遠近の星は、画面の上の大きさも距離で変える（近いほど大きく・遠いほど小さく）。遠い星を大きくぼかさない（牡丹雪のようにならない）
    float pf = mix(1.0, clamp(pow(1.6 / max(ed, 0.05), 0.65), 0.3, 1.8), pz);
    float r = k.x * (0.55 + 0.45 * sqrt(b)) * clamp(ed / 7.5, 0.02, 1.0) * (1.0 + 1.6 * sblur) * mix(1.0 + 1.8 * far, 1.0, pz) * (1.0 + 2.2 * bz) * pf;   // 4D のぼかし：奥の星は大きくぼんやり。カメラに近い星も、画面の上の大きさは同じくらいに（ダイブ）
    float3 bR = u.camR.xyz, bU = u.camU.xyz;
    if (u.fish.x > 0.0) {                                               // 超広角：星の板を、画面でなく目の方へ向ける
        float3 a = cross(bU, bR), f = normalize(P - u.eye.xyz), s2 = (a + f) / max(1.0 + dot(a, f), 1e-3);
        bR -= s2 * dot(bR, f); bU -= s2 * dot(bU, f);
    }
    P += (bR * q.x + bU * q.y) * r;
    // ほとんど見えない星（芯の明るさが 0.6% 未満）は板を作らない：足し合わせても見えないのに、ぼかした大きな板を塗るのが重い
    float spv = max(far * (1.0 - pz), 0.7 * bz);
    if (min(2.2, 0.45 + 0.7 * b) * vis * k.w * 1.5 / (1.0 + 1.5 * spv) < 0.006) { SO n0; n0.pos = float4(2.0, 2.0, 2.0, 1.0); n0.c = float4(0.0); n0.q = float2(0.0); n0.ph = 0.0; n0.sp = 0.0; return n0; }
    SO o; o.pos = proj(u, float4(P, 1.0)); o.c = float4(s.c.rgb, min(2.2, 0.45 + 0.7 * b) * vis * k.w); o.q = q;
    o.ph = fract(float(iid) * 0.6180339) * 6.2832; o.sp = max(far * (1.0 - pz), 0.7 * bz); return o;
}
fragment float4 stf(SO in [[stage_in]], constant float4& tz [[buffer(4)]]) {
    float d2 = dot(in.q, in.q); if (d2 > 1.0) discard_fragment();
    // ぼかし（遠い星）：芯をやわらかく広げる
    float dd = d2, soft = 1.0 + 4.0 * in.sp;
    float a = in.c.a * (exp(-dd * 9.0 / soft) + 0.18 * exp(-dd * 2.5)) / (1.0 + 1.5 * in.sp);   // 元の光り方（ぼかしの時だけ芯をやわらかく）
    // またたき：星ごとに速さと位相をずらして、明るさがゆらぐ
    float w = 1.0 + tz.y * (0.55 * sin(tz.x * (1.7 + 2.3 * fract(in.ph * 0.37)) + in.ph) + 0.25 * sin(tz.x * 5.3 + in.ph * 2.1));
    return float4(in.c.rgb, max(0.0, a * w));                          // 足し合わせ（色 × a を足す）
}
// 宇宙の背景：深い紺に、うすい星雲（紫・青・桃）と、小さな遠い星
inline float hh(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }
inline float vn(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hh(i), hh(i + float2(1, 0)), f.x), mix(hh(i + float2(0, 1)), hh(i + float2(1, 1)), f.x), f.y); }
inline float fbm(float2 p) { float s = 0.0, a = 0.5; for (int i = 0; i < 5; i++) { s += a * vn(p); p = p * 2.03 + float2(1.7, 9.2); a *= 0.5; } return s; }
vertex QO bgv(uint vid [[vertex_id]]) { float2 p = float2((vid << 1) & 2, vid & 2); QO o; o.pos = float4(p * 2.0 - 1.0, 1.0, 1.0); o.uv = p; return o; }
fragment float4 bgf(QO in [[stage_in]], constant float4& k [[buffer(0)]]) {
    float2 uv = in.uv * float2(k.x, 1.0);                               // k.x：横÷縦
    float3 c = mix(float3(0.006, 0.010, 0.030), float3(0.020, 0.028, 0.075), smoothstep(1.3, 0.0, length(in.uv - 0.5) * 1.6));
    float n1 = fbm(uv * 2.2 + float2(3.1, 1.3)), n2 = fbm(uv * 3.7 + float2(8.4, 2.2));
    c += float3(0.30, 0.14, 0.42) * pow(smoothstep(0.45, 0.95, n1), 2.0) * 0.55 + float3(0.10, 0.22, 0.45) * pow(smoothstep(0.5, 1.0, n2), 2.0) * 0.5;
    float2 g = floor(in.uv * float2(k.x, 1.0) * 260.0); float r = hh(g);
    if (r > 0.9965) { float2 f = fract(in.uv * float2(k.x, 1.0) * 260.0) - 0.5; c += float3(0.8, 0.85, 1.0) * (r - 0.9965) * 250.0 * exp(-dot(f, f) * 30.0); }
    return float4(c, 1.0);
}
// 4D の地上の空と地面：k.x 強さ（地上へ入った割合）・k.y 宇宙の背景あり（1：星が見えるよう空を薄く）。
//   hy[64]：画面の横 64 等分ごとの地平線の高さ（uv の y、0 が上）。上は空（地平線ぎわが明るい薄明かり）、下は地面の空気（遠い地平線ほど明るく、足もとは暗い）
fragment float4 gskyf(QO in [[stage_in]], constant float4& k [[buffer(0)]], constant float* hy [[buffer(1)]]) {
    float x = clamp(in.uv.x, 0.0, 1.0) * 63.0; int i0 = int(floor(x)), i1 = min(63, i0 + 1);
    float yh = mix(hy[i0], hy[i1], x - float(i0)), t = yh - in.uv.y;   // t > 0：空（地平線からの高さ）
    float3 c; float a;
    if (t >= 0.0) {
        c = mix(float3(0.16, 0.26, 0.50), float3(0.010, 0.018, 0.050), smoothstep(0.0, 0.55, t)) + float3(0.55, 0.70, 1.0) * 0.30 * exp(-t * 70.0);
        a = mix(0.95, 0.55, k.y) * (0.35 + 0.65 * exp(-t * 4.0));
    } else {
        c = mix(float3(0.11, 0.18, 0.34), float3(0.006, 0.010, 0.026), smoothstep(0.0, 0.5, -t)) + float3(0.55, 0.70, 1.0) * 0.22 * exp(t * 90.0);
        a = 0.95;
    }
    return float4(c, a * k.x);
}
// 作っておいた背景の絵を、そのまま貼る
fragment float4 cpf(QO in [[stage_in]], texture2d<float> t [[texture(0)]]) { constexpr sampler s(filter::linear, address::clamp_to_edge); return t.sample(s, in.uv); }
// 縮める（左の輪：2 倍の大きさで描いた絵を、4 点を混ぜて縮める）
vertex QO dsv(uint vid [[vertex_id]]) { float2 p = float2((vid << 1) & 2, vid & 2); QO o; o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0); o.uv = float2(p.x, 1.0 - p.y); return o; }
// ダイブの鏡：外から見た超球と、中から見た景色は左右が逆（天球儀と夜空のように）。鏡は回転では作れないので、
//   描いた絵の鏡を、画面の真ん中の縦の線から左右へなめらかに広げる（真ん中＝自分のいる所は、元の絵と鏡の絵がちょうど重なる）。k.x：広がった幅（0〜0.5 で画面の端）
fragment float4 mirf(QO in [[stage_in]], texture2d<float> t [[texture(0)]], constant float4& k [[buffer(0)]], constant float& cx [[buffer(1)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float d = abs(in.uv.x - cx), m = 1.0 - smoothstep(k.x - 0.08, k.x + 0.08, d);   // cx：鏡の真ん中（ふだん 0.5。窓の並びが変わって絵をすーっと動かす間はずれる）
    float mx = 2.0 * cx - in.uv.x;
    float fw = min(0.03, abs(cx - 0.5));                               // 鏡の向こうが絵の外（真ん中がずれている間だけ）は鏡にしない（はしの画素の引き延ばし線が出ないように）。
    if (fw > 1e-4) m *= smoothstep(0.0, fw, min(mx, 1.0 - mx));          //   真ん中の時（ふだん）は何もしない（はしに帯が出ないように）
    float4 col = mix(t.sample(s, in.uv), t.sample(s, float2(mx, in.uv.y)), m);
    // ダイブの景色の仕上げ（k.y）：黒をより黒く・暗い所を沈めてコントラストを上げ、画面の端ほど暗く（周辺減光。真ん中の彗星へ目が行く）
    if (k.y > 0.0) {
        float sy = k.y; float2 p = (in.uv - 0.5) * float2(k.z, 1.0); float r = length(p) / length(float2(k.z, 1.0) * 0.5);
        float3 c = max(col.rgb - 0.01 * sy, 0.0) / (1.0 - 0.01 * sy);
        c = pow(c, float3(1.0 + 0.1 * sy));
        col.rgb = c * (1.0 - 0.35 * sy * smoothstep(0.55, 1.1, r));
    }
    col.rgb *= k.w;                                                     // 明るさ（シースルーを暗く見せる）
    return col;
}
fragment float4 dsf(QO in [[stage_in]], texture2d<float> t [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 px = 1.0 / float2(t.get_width(), t.get_height()) * 0.0;   // 縦横ちょうど 2 倍：出す画素の真ん中は 2×2 の画素のかど＝ 1 回の線形の読みで 2×2 の平均（広げると線がにじんで、色が薄く見える）
    return 0.25 * (t.sample(s, in.uv + float2(-px.x, -px.y)) + t.sample(s, in.uv + float2(px.x, -px.y)) + t.sample(s, in.uv + float2(-px.x, px.y)) + t.sample(s, in.uv + float2(px.x, px.y)));
}
// 鏡のような照り返し（three.js の MeshStandardMaterial と同じ GGX）
inline float3 ggxSpec(float3 n, float3 v, float3 l, float3 F0, float rough) {
    float al = max(rough, 0.0525); al = al * al; float a2 = al * al;
    float3 h = normalize(l + v); float nl = saturate(dot(n, l)), nv = saturate(dot(n, v)), nh = saturate(dot(n, h)), lh = saturate(dot(l, h));
    float3 F = F0 + (1.0 - F0) * pow(1.0 - lh, 5.0);
    float gv = nl * sqrt(a2 + (1.0 - a2) * nv * nv), gl = nv * sqrt(a2 + (1.0 - a2) * nl * nl), G = 0.5 / max(gv + gl, 1e-6);
    float dd = nh * nh * (a2 - 1.0) + 1.0, D = a2 / (M_PI_F * dd * dd);
    return F * (G * D);
}
// 映り込むスタジオ：紺の空（上ほど明るい）と、照り返しライトの大きなやわらかい光 2 つ（次元おりがみのグレアと同じ）
inline float3 studio(float3 r, constant U& u) {
    float3 c = mix(float3(0.020, 0.030, 0.070), float3(0.10, 0.13, 0.22), 0.5 + 0.5 * r.y);
    c += float3(1.0, 0.98, 1.04) * 1.7 * pow(smoothstep(0.30, 0.97, dot(r, u.key.xyz)), 1.6);
    c += float3(0.80, 0.90, 1.0) * 0.8 * pow(smoothstep(0.50, 0.98, dot(r, u.rim.xyz)), 1.6);
    return c;
}
// 明るさ：ウェブ版（three.js r128 の MeshStandardMaterial）と同じ式。環境光（白 0.95）＋平行光 2 つ（白 1.2 を右上前 (5, 12, 8) から、水色 0.8 を左下奥 (−8, −5, −6) から）。
//   左の輪（g.w＝1）：金属 0.35・粗さ 0.15・自分の光 0.4。右の殻：金属 0.3・粗さ 0.2・両面。粗さには面の曲がり具合を足す（細い管がチラつかない。three.js と同じ）。
//   左の輪は、球の奥の半分を暗く・くすませる（ウェブ版の「裏側を暗く」0.6。どちらが手前かが分かる）。
//   光沢（g.x）はこの上に足す：照り返しライト（主光は左上前・逆光は右うしろ、カメラについて回る）のキラッとした照り返しと、スタジオの映り込み（斜めほど強く）。
//   照り返した所は不透明に（半透明の殻でもキラッと見える）。グレア（g.y）：色を深く・ふちほど白く光る・画面を斜めに横切るやわらかい帯
// 光の計算（画素ごと＝左の輪・座標軸、頂点ごと＝右の殻）。roughAdd：面の曲がり具合（画素ごとの時だけ）
float4 lightHL(float3 nIn, float3 wp, float4 c, float roughAdd, constant U& u) {
    float3 n = normalize(nIn), v = normalize(u.eye.xyz - wp);
    if (dot(n, v) < 0.0) n = -n;
    bool tube = u.g.w > 0.5;
    float3 C = c.rgb; float a = c.a, gl = u.g.x;
    float metal = tube ? 0.35 : 0.3;
    float rough = min(max(tube ? 0.15 : 0.2, 0.0525) + roughAdd, 1.0);
    float3 diff = C * (1.0 - metal), F0 = mix(float3(0.04), C, metal);
    const float3 L1 = normalize(float3(5, 12, 8)), L2 = normalize(float3(-8, -5, -6));
    const float3 C1 = float3(1.2), C2 = float3(0.220, 0.741, 0.973) * 0.8;
    float3 dD = diff * 0.95, dS = float3(0.0);
    float nl = saturate(dot(n, L1)); dD += diff * C1 * nl; dS += C1 * nl * M_PI_F * ggxSpec(n, v, L1, F0, rough);
    nl = saturate(dot(n, L2)); dD += diff * C2 * nl; dS += C2 * nl * M_PI_F * ggxSpec(n, v, L2, F0, rough);
    float3 col = dD + dS * (tube ? 1.0 : u.eye.w) + (tube ? C * 0.4 : float3(0.0));   // eye.w：強い照り返しのよけ（殻の固定の光の照り返しも弱める）
    if (gl > 0.0) {
        // 殻は何枚も重なるので、ひかえめに。透明さも変えない（重なって白く曇り、ウェブ版のような織物の線が埋もれないよう）
        gl *= tube ? 1.0 : 0.35; float aK = tube ? 1.0 : 0.0;
        float nv = saturate(dot(n, v));
        float3 lk = u.key.xyz, lr = u.rim.xyz, cr = float3(0.86, 0.92, 1.0) * 0.8;
        float nk = saturate(dot(n, lk)), nr = saturate(dot(n, lr));
        float3 sS = nk * M_PI_F * ggxSpec(n, v, lk, F0, rough) + cr * nr * M_PI_F * ggxSpec(n, v, lr, F0, rough);
        float Fr = 0.04 + 0.96 * pow(1.0 - nv, 5.0);
        float3 e = studio(reflect(-v, n), u) * (0.10 + 0.90 * Fr) * gl;
        col += e; a = clamp(a + max(e.r, max(e.g, e.b)) * 0.35 * aK, 0.0, 1.0);
        float gr = u.g.y;
        if (gr > 0.0) {
            float Y = dot(col, float3(0.299, 0.587, 0.114));
            col = max(float3(0.0), mix(float3(Y), col, 1.0 + 0.4 * gr));
            float gF = pow(1.0 - nv, 3.0);
            float vx = dot(-v, u.camR.xyz), vy = dot(-v, u.camU.xyz);
            float gB = exp(-pow((vx * 0.62 - vy * 0.78 - 0.10) / 0.085, 2.0));
            col += float3(gF * 0.25 + gB * 0.14) * gr * (tube ? 1.0 : 0.4); a = clamp(a + (gF * 0.2 + gB * 0.08) * gr * aK, 0.0, 1.0);
        }
        float sp = max(sS.r, max(sS.g, sS.b));
        col += gl * (sS * 2.0 + float3(sp * 1.6)); a = clamp(a + gl * sp * (tube ? 3.0 : 0.8), 0.0, 1.0);
    }
    if (tube) {                                               // 球の奥の半分の輪を暗く・くすませる（球の中心は原点）
        float face = dot(normalize(wp), v);
        float bk = (1.0 - smoothstep(-0.1, 0.05, face)) * 0.6;
        float Y = dot(col, float3(0.299, 0.587, 0.114));
        col = mix(col, float3(Y), 0.4 * bk) * (1.0 - 0.5 * bk);
    }
    return float4(col, a);
}
// 4D で切った切り口の本当の球：表面の 1 点ずつ 4D のどこかを戻して、どの殻の上か（w の緯度 θ）で塗り分ける。
//   殻の所はその殻の色の帯、殻と殻のあいだは黒っぽいつやつや。光は殻の管と同じ（照り返し・グレア）
struct SL { float4x4 inv; float4x4 loc; float4 a; float4 b; float4 k; float4 m; float4 e; float4 f; float4 g; };
// 超球を詰めた時の内側の超球面の切り口：内核の演出（殻と同じ、焼けた鉄の色・脈打つ明るさ）と、詰めていく途中のうすさ
inline float4 sliceInner(float4 r, constant SL& s) {
    float k = s.e.y;
    if (k > 0.0) {
        float L = dot(r.rgb, float3(0.299, 0.587, 0.114));
        float3 hc = heatCol(min(1.0, k * 1.15)); hc *= L / max(1e-3, dot(hc, float3(0.299, 0.587, 0.114)));
        float pulse = 0.5 + 0.5 * sin(s.e.z * 6.2832 * s.e.w);
        r.rgb = mix(r.rgb, min(hc, float3(1.0)), min(1.0, k * 1.4)) * (1.0 + 0.35 * k * pulse);
    }
    r.a *= s.e.x; return r;
}
// 内核の演出のゆらぎ：殻と同じ波（chaosN と同じ式。外の殻の大きさの点で）で、4D の点を半径の向きに少しゆらす（網目の線の切り口が かげろうのようにゆらぐ）
inline float4 sliceWobble(float4 p, constant SL& s) {
    if (s.f.y <= 0.0) return p;
    float l = max(length(p), 1e-6), t = s.e.z; float4 b = p / l * s.f.x;
    float N = sin(dot(b.xyz, float3(7.1, 5.3, 6.7)) * 2.6 + t * 5.5) * sin(dot(b.yzw, float3(4.3, 6.1, 5.2)) * 2.2 - t * 3.7);
    return p * (1.0 + s.f.y * N);
}
// 表（手前の面）と裏（奥の面）の明るさ：表はいつも 1、裏はふつう back。面がぺらぺら（ばっさりのレンズが原点のそばで平ら）で 2 枚が重なる時は、
//   g.x が 0 へ下がって 裏も 1 に（刃が原点をまたいで 2 枚の表裏が入れかわっても、明るさがぱっと変わらない。表を暗くしないので 光の強さはそのまま）
inline float fbK(bool front, float back, constant SL& s) { return front ? 1.0 : mix(1.0, back, clamp(s.g.x, 0.0, 1.0)); }
// 切り口の 1 点の塗り分け（pw：その点の物体の w）。切り口の球（slf）と、ばっさりの切り口の面（sff）で同じ
inline float4 sliceShade(float4 p4, O in, constant U& u, constant SL& s, const device float4* lc, const device float4* cz) {
    float pw = p4.w, R = s.a.x; int n = max(2, int(s.a.w + 0.5));
    float4 pu = p4 / max(length(p4), 1e-6);                            // 物体の 4D の向き（単位）
    int cm = int(s.m.x + 0.5);                                         // 座標の面：0 緯度・1 経度・2 両方・3 円錐・4 全部・5 正 120 胞体
    if (cm == 6) {                                                     // なめらか（境目なし）：帯もすき間もなく、4 軸の色まぜだけ
        float3 sc6 = smoothCol(pu, 0.55, 0.82);
        float3 vv6 = normalize(u.eye.xyz - in.wp), nn6 = normalize(in.n);
        bool front6 = dot(nn6, vv6) > 0.0;
        if (s.k.x > 0.5) {                                             // すける見た目（宇宙）：光るガスの膜。ふちほど強く光り、真ん中は星がすける。奥の面を先に、手前の面をあとに
            if (front6 != (s.k.y > 0.5)) discard_fragment();
            float rim6 = pow(1.0 - abs(dot(nn6, vv6)), 2.0), bk6 = fbK(front6, 0.6, s);
            return float4(sc6 * (0.75 + 0.9 * rim6) * bk6, clamp(0.22 + 0.7 * rim6, 0.0, 0.9));
        }
        return lightHL(in.n, in.wp, float4(sc6 * 0.48 * fbK(front6, 0.6, s), 1.0), 0.45, u);   // 全面をぬるので、光で白く飛ばないよう 色は 0.48 倍・照り返しは少しぼんやり
    }
    // 緯度：w 一定の殻
    float th = acos(clamp(pw / R, -1.0, 1.0));                         // 0 アナ極 … π カタ極
    bool south = th > M_PI_F * 0.5;
    float t = ((south ? M_PI_F - th : th) - s.b.x) / s.b.y;            // 殻の番号（小数）
    int i = clamp(int(round(t)), 0, n - 1);
    float tr = float(i), ftw = fwidth(t), angT = s.b.y;                // tr：いちばん近い面の番号・ftw：番号の画素あたりの変化・angT：番号 1 つぶんの S³ の上の角度
    int hemi = int(s.b.w + 0.5);
    bool shown = !((hemi == 1 && south) || (hemi == 2 && !south));
    float3 sc = lc[south && i < n - 1 ? n + i : i].rgb;
    bool picked = lc[south && i < n - 1 ? n + i : i].a > 0.5;           // 「えらんだ球層だけ」で隠した球層の帯は描かない
    bool useLat = cm == 0 || cm == 2 || cm == 4;
    if (useLat && !picked) shown = false;
    float tLat = t; bool southLat = south, shownLat = shown;           // 緯度の殻の番号（ほかの面にゆずる前の）
    int fam = 0, cell = 0; float tint = 0.0, d3w = 1.0, fw3 = 1.0;     // fam：0 緯度・1 経度・2 円錐・3 正 120 胞体
    float best = useLat && picked ? abs(t - tr) / max(ftw, 1e-4) : 1e9;          // いちばん近い面（画素）。両方・全部は、近い方の面の色と帯
    if (cm == 1 || cm == 2 || cm == 4) {                               // 経度：x・y の角度 φ が kπ/n の大きな球面（アナ・カタを通る）
        float hs = M_PI_F / float(n);
        float a0 = atan2(pu.y, pu.x) + 0.5 * hs; a0 -= M_PI_F * floor(a0 / M_PI_F);
        float a1 = a0 + 0.5 * M_PI_F; a1 -= M_PI_F * floor(a1 / M_PI_F);   // つなぎ目を別の所に置いたもう 1 つ（画素あたりの変化を、つなぎ目で飛ばさない）
        float tL = a0 / hs - 0.5, fL = min(fwidth(tL), fwidth(a1 / hs));
        float rL = round(tL), dL = abs(tL - rL) / max(fL, 1e-4);
        if (dL < best) { best = dL; t = tL; tr = rL; ftw = fL; angT = hs; fam = 1; south = false; shown = true;
            i = ((int(rL) % n) + n) % n; sc = lc[2 * n + i].rgb; }
    }
    if (cm == 3 || cm == 4) {                                          // 円錐：x・y・z の中で z からの角度が一定の面
        float hc = M_PI_F / float(n + 1);
        float al = acos(clamp(pu.z / max(length(pu.xyz), 1e-6), -1.0, 1.0));
        float tC = al / hc - 1.0, fC = fwidth(tC);
        int ic = clamp(int(round(tC)), 0, n - 1);
        float dC = abs(tC - float(ic)) / max(fC, 1e-4);
        if (dC < best) { best = dC; t = tC; tr = float(ic); ftw = fC; angT = hc; fam = 2; south = false; shown = true; i = ic; sc = lc[3 * n + ic].rgb; }
    }
    if (cm == 5) {                                                     // 正 120 胞体：いちばん近い部屋の中心。壁は 2 つの部屋から同じ近さ、辺は 3 つ
        float d1 = -2.0, d2 = -2.0, d3 = -2.0; int c1 = 0;
        for (int k = 0; k < 120; k++) {
            float dd = dot(pu, cz[k]);
            if (dd > d1) { d3 = d2; d2 = d1; d1 = dd; c1 = k; } else if (dd > d2) { d3 = d2; d2 = dd; } else if (dd > d3) { d3 = dd; }
        }
        t = (d1 - d2) * 5.0; tr = 0.0; ftw = fwidth(t); angT = 0.32;    // 壁で 0、部屋の真ん中でだいたい 0.95（壁の帯は部屋の 3 割ほど。殻の帯より細く）
        d3w = (d1 - d3) * 5.0; fw3 = fwidth(d3w);
        fam = 3; cell = c1; south = false; shown = true; i = 0; sc = cz[120 + c1].rgb; tint = 0.16;
    }
    float d = abs(t - tr), fw = max(ftw * 0.8, 1e-4);
    float band = shown ? 1.0 - smoothstep(s.b.z - fw, s.b.z + fw, d) : 0.0;
    float edge = shown ? (1.0 - smoothstep(0.0, fw * 1.5, abs(d - s.b.z))) : 0.0;   // 帯のふちの細い光
    // 色の場（f.w ＝ 刃が緯度の殻とどれだけ平行か）：平行に近いと 切り口の輪がほとんどない（ぴったり平行なら 1 本もない）。
    //   そこで切り口の面を、その点の殻の番号で 上下の殻の色をまぜた光でうっすら包む（殻に近いほど明るく、ふちほど強く）。
    //   刃が傾くと 明るい所が輪のまわりの帯になり、f.w が下がって 輪だけへ なめらかに変わる
    float4 fld = float4(0.0); float fgl = 0.0;
    if (s.f.w > 0.001 && useLat && shownLat) {
        float tt = max(tLat, 0.0); int j0 = clamp(int(floor(tt)), 0, n - 1), j1 = min(j0 + 1, n - 1);
        float3 c0 = lc[southLat && j0 < n - 1 ? n + j0 : j0].rgb, c1 = lc[southLat && j1 < n - 1 ? n + j1 : j1].rgb;
        float3 fc = min(mix(c0, c1, smoothstep(0.0, 1.0, tt - float(j0))) * 1.25, float3(1.0));
        float dd = abs(tLat - float(clamp(int(round(tLat)), 0, n - 1)));
        float3 fv = normalize(u.eye.xyz - in.wp), fn = normalize(in.n);
        float fnv = dot(fn, fv), frm = pow(1.0 - abs(fnv), 2.2), fbk = fbK(fnv > 0.0, 0.45, s);
        fgl = (0.42 + 0.58 * max(0.0, 1.0 - 2.0 * dd)) * s.f.w;
        fld = float4(fc * (0.30 + 1.1 * frm), 0.24 + 0.7 * frm) * fgl * fbk;
    }
    if (s.k.x > 5.5 && s.k.x < 6.5) {                                  // 宇宙ステンド：本物だけでできたステンドグラス（宇宙が透ける）
        // 板 ＝ となりの面と面のあいだの層（4D で本当にある厚い層）の切り口。色は座標の値でなめらかに（むらの飾りはなし）
        // 鉛の枠 ＝ 殻（面）の本当の切り口（輪。中に光る芯）と、網目の線を殻から殻へのばした座標の面の切り口
        // 宝石 ＝ 網目の線が切り口を貫く点（宇宙のままの光る粒と同じ所）。120 胞体は 部屋 ＝ 板・壁 ＝ 枠・辺 ＝ 宝石
        float3 vv = normalize(u.eye.xyz - in.wp), nn = normalize(in.n);
        bool front = dot(nn, vv) > 0.0;
        if (front != (s.k.y > 0.5)) discard_fragment();
        if (!shown) discard_fragment();
        // 網目の線（宇宙のままと同じ。画素あたりの変化は分かれ道の外で）
        float3 du = p4.xyz; if (s.k.z < 0.0) du = float3(du.x, du.z, -du.y);   // k.z が負：網目の極を z に（殻の網目と同じ入れかえを戻す）
        float lu = max(length(du), 1e-6);
        float thu = acos(clamp(du.y / lu, -1.0, 1.0)), phu = atan2(du.z, -du.x);
        if (phu < 0.0) phu += 2.0 * M_PI_F;
        float M0 = max(abs(s.k.z), 1.0), ga = thu / M_PI_F * M0, gb = phu / (2.0 * M_PI_F) * M0, gc = ga - gb;
        float far = (1.0 - smoothstep(0.05, 0.25, sin(thu))) * 99.0;
        float fga = max(fwidth(ga), 1e-4), fgb = max(fwidth(gb), 1e-4);
        float da = abs(fract(ga + 0.5) - 0.5) / fga, db = abs(fract(gb + 0.5) - 0.5) / fgb + far;
        float dc = abs(fract(gc + 0.5) - 0.5) / max(fwidth(gc), 1e-4) + far;
        float la = abs(fract(ga * 0.5 + 0.5) - 0.5) / (fga * 0.5), lb = abs(fract(gb * 0.5 + 0.5) - 0.5) / (fgb * 0.5) + far;   // 枠は 1 本おき
        float ch = acos(clamp(pu.w, -1.0, 1.0)), ph0 = float(i) * M_PI_F / float(n);
        float ps = fam == 1 ? atan2(pu.z, pu.x * cos(ph0) + pu.y * sin(ph0)) : atan2(pu.y, pu.x);
        if (ps < 0.0) ps += 2.0 * M_PI_F;
        float M1 = max(s.m.z, 1.0), ha = ch / M_PI_F * M1, hb = ps / (2.0 * M_PI_F) * M1;
        float far2 = (1.0 - smoothstep(0.05, 0.25, sin(ch))) * 99.0;
        float fha = max(fwidth(ha), 1e-4), fhb = max(fwidth(hb), 1e-4);
        float ea = abs(fract(ha + 0.5) - 0.5) / fha, eb = abs(fract(hb + 0.5) - 0.5) / fhb + far2;
        float ma = abs(fract(ha * 0.5 + 0.5) - 0.5) / (fha * 0.5), mb = abs(fract(hb * 0.5 + 0.5) - 0.5) / (fhb * 0.5) + far2;
        // 板の色：面の番号 t の小数で、となりの 2 枚の面の色をなめらかにまぜる（色が座標の値そのもの）
        float3 pane;
        if (fam == 0) {
            float tt = max(t, 0.0); int i0 = clamp(int(floor(tt)), 0, n - 1), i1 = min(i0 + 1, n - 1);
            float3 c0 = lc[south && i0 < n - 1 ? n + i0 : i0].rgb, c1 = lc[south && i1 < n - 1 ? n + i1 : i1].rgb;
            pane = mix(c0, c1, smoothstep(0.0, 1.0, fract(tt)));
        } else if (fam == 1) {
            float fl = floor(t); int i0 = ((int(fl) % n) + n) % n, i1 = (i0 + 1) % n;
            pane = mix(lc[2 * n + i0].rgb, lc[2 * n + i1].rgb, smoothstep(0.0, 1.0, t - fl));
        } else if (fam == 2) {
            float tt = clamp(t, 0.0, float(n - 1)); int i0 = int(floor(tt)), i1 = min(i0 + 1, n - 1);
            pane = mix(lc[3 * n + i0].rgb, lc[3 * n + i1].rgb, smoothstep(0.0, 1.0, fract(tt)));
        } else { pane = sc; }
        // 枠までの画素：本当の殻（面）の切り口・座標の面の切り口
        float dr = d / max(ftw, fam == 3 ? 1e-4 : 0.012);             // 面の輪まで（120 胞体は壁まで）。刃が殻と平行なら、殻のそばは まるごと切り口
        float dg = fam == 3 ? 1e9 : fam == 0 ? min(la, lb) : min(ma, mb);
        float dj = fam == 3 ? d3w / max(fw3, 1e-4) : length(float2(dr, fam == 0 ? min(da, min(db, dc)) : min(ea, eb)));   // 宝石まで
        float ring = 1.0 - smoothstep(1.1, 2.3, dr), grid = 1.0 - smoothstep(0.5, 1.3, dg);
        float lead = max(ring, grid * 0.85);
        float bevel = smoothstep(0.0, 7.0, min(dr, dg));               // 板の真ん中ほど明るい（ガラスの厚み）
        float nv = abs(dot(nn, vv)), rim = pow(1.0 - nv, 3.0), bk = fbK(front, 0.5, s), bl = fbK(front, 0.28, s);   // bl：奥の面の輪と宝石はうんと控えめ（手前の線とまざらない）
        float3 glow = mix(sc, float3(1.0), 0.08) * 1.15;
        float3 col = pane * (0.55 + 0.45 * bevel) * (0.7 + 0.3 * nv) * bk + float3(0.35, 0.55, 1.0) * rim * 0.3 * bk;
        float a = (0.28 + 0.08 * bevel) * bk + rim * 0.25 * bk;          // うすいガラス：後ろの宇宙が透ける
        col = mix(col, float3(0.012, 0.012, 0.02), lead * 0.92); a = mix(a, (front ? 0.9 : 0.45), lead);
        float hk = s.b.z;
        if (hk > 0.0) {                                                // 厚み：殻の輪が、本当の厚み（4D の長さ）の光る帯に
            float dS = R * angT * d, aS = max(fwidth(dS), 1e-5);
            float memb = 1.0 - smoothstep(hk - aS, hk + aS, dS);
            col = mix(col, glow * bl, memb * 0.85); a = max(a, memb * 0.8 * bl);
        }
        float core = (fam == 3 ? 0.8 : 1.0) * (1.0 - smoothstep(0.1, 0.75, dr));   // 枠の中の光る芯（本当の切り口の線）
        float halo = exp(-dr * 0.6) * 0.16;
        col += glow * (core * 1.3 + halo) * bl; a = max(a, core * 0.9 * bl);
        float jw = 1.0 - smoothstep(0.9, 2.0, dj), jc = 1.0 - smoothstep(0.2, 0.8, dj);   // 宝石：小さなきらめき。まわりが殻の色、芯が白く光る
        col += (mix(sc, float3(1.0), 0.45) * jw * 1.2 + float3(jc * 0.8)) * bl; a = max(a, jw * bl);
        if (front) { float3 spec = lightHL(in.n, in.wp, float4(float3(0.02), 1.0), 0.0, u).rgb; float sp = max(spec.r, max(spec.g, spec.b)); col += spec * (1.0 - lead); a += sp * 0.35 * (1.0 - lead); }
        return float4(col, clamp(a, 0.0, 0.97));
    }
    if (s.k.x > 4.5) {                                                 // 宇宙のまま：殻（膜）の切り口は輪、網目の線の切り口は点。殻の輪の上に、線が刺さった所の光る粒
        float3 vv = normalize(u.eye.xyz - in.wp), nn = normalize(in.n);
        bool front = dot(nn, vv) > 0.0;
        if (front != (s.k.y > 0.5)) discard_fragment();
        if (!shown) discard_fragment();
        // 網目の線（どの面の網目も、画素あたりの変化は分かれ道の外で求める）
        // 緯度の殻の網目（buildRight と同じ）：緯線 θ ＝ i/M0·π、経線 φ ＝ j/M0·2π、升目の斜め（緯線の番号 − 経線の番号 ＝ 整数）
        float3 du = p4.xyz; if (s.k.z < 0.0) du = float3(du.x, du.z, -du.y);   // k.z が負：網目の極を z に（殻の網目と同じ入れかえを戻す）
        float lu = max(length(du), 1e-6);
        float thu = acos(clamp(du.y / lu, -1.0, 1.0)), phu = atan2(du.z, -du.x);
        if (phu < 0.0) phu += 2.0 * M_PI_F;
        float M0 = max(abs(s.k.z), 1.0), ga = thu / M_PI_F * M0, gb = phu / (2.0 * M_PI_F) * M0, gc = ga - gb;
        float far = (1.0 - smoothstep(0.05, 0.25, sin(thu))) * 99.0;      // 極の近くは経線と斜めが集まるので数えない
        float da = abs(fract(ga + 0.5) - 0.5) / max(fwidth(ga), 1e-4);
        float db = abs(fract(gb + 0.5) - 0.5) / max(fwidth(gb), 1e-4) + far;
        float dc = abs(fract(gc + 0.5) - 0.5) / max(fwidth(gc), 1e-4) + far;
        // 切り口の面が 網目の面（経線の面 φ ＝ 一定 など）とぴったり重なる時（物体に固定のくし切りで 位置 0°・開き 90° など）：
        //   その網目の線は 面を貫かず 面の中に寝ている（殻の切れ目の輪と同じ線）。点にならないので 数えない
        //   （数えると 線までの距離がどこでも 0 になって、粒と はしごの段が 帯ぜんたいに広がり、白く太く光る）。
        //   見分け方：面の上で網目の番号が 1 画素にどれだけ変わるか ÷ ふつうに貫く時の変わり方（＝ 面と網目の面の角度の sin）
        float apx = max(length(fwidth(pu)), 1e-7), sch = max(length(pu.xyz), 0.02);
        float refA = M0 / M_PI_F * apx / sch, refB = M0 / (2.0 * M_PI_F) * apx / max(sch * sin(thu), 0.02);
        da += (1.0 - smoothstep(0.03, 0.10, fwidth(ga) / refA)) * 99.0;
        db += (1.0 - smoothstep(0.03, 0.10, fwidth(gb) / refB)) * 99.0;
        dc += (1.0 - smoothstep(0.03, 0.10, fwidth(gc) / length(float2(refA, refB)))) * 99.0;
        // 経度・円錐の面の網目：アナからの角度 χ と、面のまわりの角度
        float ch = acos(clamp(pu.w, -1.0, 1.0)), ph0 = float(i) * M_PI_F / float(n);
        float ps = fam == 1 ? atan2(pu.z, pu.x * cos(ph0) + pu.y * sin(ph0)) : atan2(pu.y, pu.x);
        if (ps < 0.0) ps += 2.0 * M_PI_F;
        float M1 = max(s.m.z, 1.0), ha = ch / M_PI_F * M1, hb = ps / (2.0 * M_PI_F) * M1;
        float far2 = (1.0 - smoothstep(0.05, 0.25, sin(ch))) * 99.0;
        float ea = abs(fract(ha + 0.5) - 0.5) / max(fwidth(ha), 1e-4), eb = abs(fract(hb + 0.5) - 0.5) / max(fwidth(hb), 1e-4) + far2;
        if (fam == 1 || fam == 2) { da = ea; db = eb; dc = 1e9; }
        if (fam == 3) { da = d3w / max(fw3, 1e-4); db = 1e9; dc = 1e9; }   // 120 胞体：壁の切り口は線、辺（3 つの部屋のさかい）の切り口は点
        // 刃が殻と平行（軸に垂直に切った時）は、切り口の上で殻の番号 t がどこも同じで fwidth(t) が 0 になる。
        //   殻のすぐそば（t で 0.012 以内）なら、殻がまるごと切り口（網目の線も点ではなく線のまま）。殻と殻のすき間なら、本当に何もない
        float ft = ftw;
        float dl = min(da, min(db, dc)), dr = d / max(ft, 0.012);      // 線まで・殻の輪までの画素
        float bk = fbK(front, 0.45, s);
        float ring = s.k.w > 0.5 ? 0.0 : (1.0 - smoothstep(0.5, 1.3, dr)) * mix(0.35, 1.0, smoothstep(0.003, 0.012, ft));  // k.w：粒だけ（ばっさりの殻のまま。輪は別に描く）。殻がまるごとの時は膜をうすく
        float rr = length(float2(dr, dl));
        float bead = 1.0 - smoothstep(1.8, 3.4, rr), core = 1.0 - smoothstep(0.4, 1.4, rr);
        if (s.k.w > 0.5) { float kb = 1.0 - clamp(s.m.y, 0.0, 1.0); bead *= kb; core *= kb; }   // ネオン：m.y ＝ 粒を消す割合。球になるほど粒は消える（ただの丸い蛍光灯の輪に）
        float3 col = (sc * ring * 0.9 + mix(sc, float3(1.0), 0.45) * bead * 1.5 + float3(core * 0.7)) * bk;
        float a = max(ring * 0.7, bead) * bk;
        if (s.k.x > 6.5) {                                             // ネオン：殻の輪を、世界の長さで決まった太さ（m.y ＝ 半分の幅）の光る管に。ばっさりの切れ目のふちと同じ太さ
            float3 vd = normalize(in.wp - u.eye.xyz), wx = dfdx(in.wp), wy = dfdy(in.wp);
            float px = max(0.5 * (length(wx - dot(wx, vd) * vd) + length(wy - dot(wy, vd) * vd)), 1e-6);   // 1 画素の世界の長さ（面の傾きによらない）
            float hw = max(s.m.y / px, 0.8), bn = fbK(front, 0.75, s);  // 管の半分の幅（画素）
            float tube = (1.0 - smoothstep(hw - 0.7, hw + 0.7, dr)) * mix(0.35, 1.0, smoothstep(0.003, 0.012, ft));
            float glo = exp(-max(dr - hw, 0.0) / max(hw * 0.9, 1.0)) * 0.22 * (1.0 - tube);
            float3 nc = min(sc * 1.3, float3(1.0));
            col = (nc * (tube + glo) + mix(sc, float3(1.0), 0.45) * bead * 1.2 + float3(core * 0.6)) * bn;
            a = max(max(tube, glo), bead) * bn;
            if (s.g.y < 0.5) {                                         // 宇宙のネオン：ふちを なめらかに、芯を白く、にじみを広く強く
                float fadeT = mix(0.35, 1.0, smoothstep(0.003, 0.012, ft)), xS = dr / max(hw, 1e-3);
                float tubeS = (1.0 - smoothstep(hw - 1.6, hw + 1.2, dr)) * fadeT;
                float coreS = exp(-xS * xS * 2.5) * tubeS;
                float gloS = exp(-max(dr - 0.6 * hw, 0.0) / max(hw * 1.8, 1.5)) * 0.45 * fadeT * (1.0 - tubeS);
                col = (nc * (tubeS + gloS) + mix(nc, float3(1.0), 0.6) * coreS * 0.5 + mix(sc, float3(1.0), 0.45) * bead * 1.2 + float3(core * 0.6)) * bn;
                a = max(max(tubeS, gloS), bead) * bn;
            }
            if (s.g.y > 0.5) {                                         // 通常の姿：光らない色ガラスの管（にじみなし。管のまん中は明るく、ふちは濃い色）
                float x = clamp(dr / max(hw, 1e-3), 0.0, 1.0);
                float3 gl = mix(sc * 0.75, mix(sc, float3(1.0), 0.6), (1.0 - x * x) * 0.85);
                col = (gl * tube + mix(sc, float3(1.0), 0.35) * bead * 0.8) * bn;
                a = max(tube * 0.92, bead * 0.8) * bn;
            }
            col += fld.rgb; a = max(a, fld.a);                         // 色の場（平行に近い時）
            if (fam == 0 && fgl > 0.0) { float ln = (1.0 - smoothstep(0.5, 1.4, dl)) * fgl; col += mix(sc, float3(1.0), 0.45) * ln * bn; a = max(a, ln * 0.8 * bn); }   // 網目の線も
            if (a < 0.004) discard_fragment();
            return float4(col, clamp(a, 0.0, 1.0));
        }
        if (fam == 3) { col += sc * 0.10 * bk; a = max(a, 0.06 * bk); }   // 120 胞体：部屋もうっすら色
        float nrg = mix(0.2, 1.0, smoothstep(0.05, 0.3, fam == 3 ? t : abs(t - clamp(round(t), 0.0, float(n - 1)))));   // ネオン：輪のすぐそばは膜をうすく（輪の光と霞が重なって かどが目立たない）
        if (s.k.w > 0.5 && s.b.z > 0.0 && front) {                     // ネオン（粒だけ）：球の表にシャボン玉のようなふちの光と、ほんのりの陰影（線は足さない。b.z ＝ 強さ）
            float nv2 = abs(dot(nn, vv)), rimB = pow(1.0 - nv2, 2.6) * s.b.z * smoothstep(0.02, 0.28, nv2) * nrg;   // 球の輪郭のきわは膜を透明に（輪とぶつかって かくかくに見えない）
            float lam = max(dot(nn, normalize(u.key.xyz)), 0.0) * s.b.z;
            float3 bc = float3(0.55, 0.75, 1.0);
            col += bc * (rimB * 0.55 + lam * 0.05); a = max(a, max(rimB * 0.42, lam * 0.05));
        }
        if (s.k.w > 0.5 && s.b.z > 0.0) {                              // ネオン：輪の光が 球の表面に映る（近くの線の色ほど濃く、斜めに見えるふちほど強く映る）。線は足さずに球に見える。緯度・経度・円錐・120 胞体の壁
            float tt = t; int i0 = 0, i1 = 0; float w0 = 0.0, w1 = 0.0; float3 e0 = sc, e1 = sc;
            if (fam == 0) {
                if (tt < 0.0) { w0 = exp(2.2 * tt); }                  // 極のまわり：いちばん内の輪から離れるほど暗く
                else { i0 = clamp(int(floor(tt)), 0, n - 1); i1 = min(i0 + 1, n - 1); float fr = tt - float(i0); w0 = exp(-2.2 * fr); w1 = i1 != i0 ? exp(-2.2 * (1.0 - fr)) : 0.0; }
                e0 = lc[south && i0 < n - 1 ? n + i0 : i0].rgb; e1 = lc[south && i1 < n - 1 ? n + i1 : i1].rgb;
            } else if (fam == 1) {                                     // 経度：となりの 2 枚（ぐるっと一周つながる）
                float fl = floor(tt), fr = tt - fl; i0 = ((int(fl) % n) + n) % n; i1 = (i0 + 1) % n;
                w0 = exp(-2.2 * fr); w1 = exp(-2.2 * (1.0 - fr)); e0 = lc[2 * n + i0].rgb; e1 = lc[2 * n + i1].rgb;
            } else if (fam == 2) {                                     // 円錐：極のまわりは いちばん近い 1 枚から離れるほど暗く
                if (tt < 0.0) { w0 = exp(2.2 * tt); }
                else if (tt > float(n - 1)) { i0 = n - 1; w0 = exp(-2.2 * (tt - float(n - 1))); }
                else { i0 = clamp(int(floor(tt)), 0, n - 1); i1 = min(i0 + 1, n - 1); float fr = tt - float(i0); w0 = exp(-2.2 * fr); w1 = i1 != i0 ? exp(-2.2 * (1.0 - fr)) : 0.0; }
                e0 = lc[3 * n + i0].rgb; e1 = lc[3 * n + i1].rgb;
            } else {                                                   // 120 胞体：壁から部屋の真ん中へ暗く（部屋の色）
                w0 = exp(-2.2 * max(tt, 0.0));
            }
            e0 = min(e0 * 1.3, float3(1.0)); e1 = min(e1 * 1.3, float3(1.0));
            float nv0 = abs(dot(nn, vv)), rr0 = pow(1.0 - nv0, 2.0), rs = (0.32 + 0.95 * rr0) * s.b.z * fbK(front, 0.45, s) * smoothstep(0.02, 0.28, nv0) * nrg;   // 輪郭のきわ・線のすぐそばは透明に近く
            col += (e0 * w0 + e1 * w1) * rs; a = max(a, min(1.0, (w0 + w1) * rs * 0.8));
        }
        if (s.k.w > 0.5 && fam == 0) {                                 // ネオン：刃が殻と平行（w′ で回さずに切る）で殻がまるごと切り口の瞬間、その色の光る玉（ほんのり中まで、ふちが強く光る）
            float whole = (1.0 - smoothstep(0.002, 0.006, ft)) * (1.0 - smoothstep(0.5, 1.3, dr));
            if (whole > 0.0) {
                float rm = pow(1.0 - abs(dot(nn, vv)), 2.2);
                float3 gc = min(sc * 1.3, float3(1.0));
                col += gc * whole * (0.22 + 1.1 * rm) * bk; a = max(a, whole * (0.16 + 0.75 * rm) * bk);
            }
        }
        float hk = s.b.z;
        if (hk > 0.0 && s.k.w < 0.5) {                                 // リボン（b.z ＝ 板の半分の厚さ、4D の長さ）：殻の切れ目を うすい帯に。両はしの光るふち・まん中の光る芯（本当の切れ目）・網目の線は帯を渡る はしごの段（まん中ほど太い ひし形）
            float dS = R * angT * d, aS = max(fwidth(dS), 1e-5);       // 殻までの 4D の距離（超球面の上の角度 × R）
            float memb = 1.0 - smoothstep(hk - aS, hk + aS, dS);
            float v = clamp(dS / hk, 0.0, 1.0), cv = 1.0 - v * v;      // 帯のまん中 0 … ふち 1
            float rim = (1.0 - smoothstep(0.5, 1.5, abs(dS - hk) / aS)) * smoothstep(1.5, 3.0, hk / aS);   // ふちの細い線（帯が画素ほど細い時は出さない）
            float rung = (1.0 - smoothstep(0.5, 1.4, dl / max(1.0 - 0.75 * v, 0.25))) * memb;
            float3 lit = mix(sc, float3(1.0), 0.45);
            float fz = s.f.z > 0.0 ? s.f.z : 1.0;                       // 帯の塗りの濃さ（ばっさりの面は うすく）
            col = (sc * memb * (0.16 + 0.22 * cv) * fz + mix(sc, float3(1.0), 0.25) * rim * 1.1 + lit * rung * 1.1 + lit * bead * 1.2 + float3(core * 0.6) + sc * ring * 0.9) * bk;
            a = max(max(memb * (0.14 + 0.16 * cv) * fz, max(rim * 0.9, rung * 0.85)), max(bead, ring * 0.7)) * bk;
            if (s.g.y > 0.5 && s.g.y < 1.5) {                          // 通常の姿（宇宙モードでない）：光の当たった つやのある布の帯（自分では光らない）。まん中は殻の色、ふちは少し暗い折り返し
                float3 cloth = lightHL(in.n, in.wp, float4(sc * (0.62 + 0.38 * cv) * bk, 1.0), 0.0, u).rgb;
                // ばっさりの面の上（fz ＜ 1）：等高線のような ふちの線はやめて、まん中が盛り上がった丸みのある帯に（ビーズの玉のような立体感）。
                //   幅の向きに 丸い陰（まん中が明るく、ふちへ なめらかに暗く）と、まん中に細い つやの筋。引きはがして球になるほど ふつうの布の帯へ
                float cut = s.g.w > 0.5 ? 1.0 : clamp((fz - 0.35) / 0.65, 0.0, 1.0);   // 0 ばっさりの面 … 1 切り口だけの球（g.w：くらべる絵用に 球の見た目のまま）
                // 帯の盛り上がり（まん中 1 … ふち 0）：ふちで急に落ちないよう なだらかな山に（かくつかない）。ふちは 2 画素ぶん ぼかして消す
                float vs = clamp(dS / max(hk + aS, 1e-6), 0.0, 1.0);
                float hump = 1.0 - vs * vs;
                float soft = 1.0 - smoothstep(hk - 2.0 * aS, hk + aS, dS);
                // 丸みの強さ hk2（g.w ＝ 0.25 ×（1 − 強さ））：弱めるほど 断面図のような 平らな帯に近づく（ふちは なめらかなまま）
                float hk2 = s.g.w > 0.5 ? 1.0 : 1.0 - 4.0 * s.g.w;
                float humpC = mix(1.0, hump, hk2);
                float3 rnd = lightHL(in.n, in.wp, float4(sc * (0.4 + 0.6 * humpC) * bk, 1.0), 0.0, u).rgb;
                float3 shine = mix(sc, float3(1.0), 0.75) * pow(hump, 6.0) * 0.55 * hk2 * bk;   // まん中の つやの筋
                float3 roundC = rnd + shine;
                float roundA = soft * mix(0.8, 0.25 + 0.7 * hump, hk2);
                float fill = memb * (0.62 + 0.3 * cv);
                float rimA = rim * 0.85 * cut;                             // 球の時だけ ふちの線
                float3 flatC = mix(cloth, sc * 0.42 * bk, rimA / 0.85);
                col = mix(roundC, flatC, cut);
                col = mix(col, mix(sc, float3(1.0), 0.3) * bk, max(rung * 0.45, ring * 0.55) * cut);
                a = max(mix(roundA, max(fill, rimA), cut), max(rung * 0.45, ring * 0.55) * cut) * bk;
                a *= 1.0 - clamp(s.g.y - 1.0, 0.0, 0.45);              // 宇宙の布のリボン：ばっさりの面の上で少しすける（g.y ＝ 1 ＋ すける割合）
                if (s.g.z > 0.0) {                                         // 宇宙の布のリボン：星の光が映る照り返し（g.z ＝ 強さ）
                    float3 nn2 = normalize(in.n), vv2 = normalize(u.eye.xyz - in.wp);
                    if (dot(nn2, vv2) < 0.0) nn2 = -nn2;
                    float3 rf = reflect(-vv2, nn2);
                    // 1. 空の照り返し：映る向きが画面の上（空）ほど 青白いつや。その中に 白く光る照り返しの筋
                    float up = dot(rf, normalize(u.camU.xyz - 0.35 * u.camR.xyz));
                    float sheen = smoothstep(0.05, 0.85, up) * 0.32;
                    float spec = pow(clamp(up, 0.0, 1.0), 28.0) * 0.9;
                    // 2. 星の映り込み：帯の上を まばらな白い点が光って またたく（点は画面で 2〜3 画素。場所で決まるので 回すと流れる）
                    float px2 = max(length(dfdx(in.wp)), length(dfdy(in.wp)));
                    float cell = 1.0 / 45.0;
                    float3 q = floor(in.wp / cell);
                    float h = fract(sin(dot(q, float3(127.1, 311.7, 74.7))) * 43758.5453);
                    float3 cc = (q + 0.5 + 0.3 * (float3(fract(h * 13.1), fract(h * 71.7), fract(h * 37.3)) - 0.5)) * cell;
                    float rd = max(0.16 * cell, 1.4 * px2);
                    float spk = step(0.88, h) * (1.0 - smoothstep(0.35 * rd, rd, length(in.wp - cc)));
                    float tw = 0.45 + 0.55 * sin(u.camU.w * (1.6 + 1.4 * h) + h * 40.0);
                    float onBand = clamp(a / max(bk, 1e-3), 0.0, 1.0);    // 帯の上だけ
                    float3 sky = float3(0.6, 0.75, 1.0);
                    col = mix(col, sky * bk, sheen * s.g.z * onBand) + float3(1.0) * spec * s.g.z * onBand * bk;
                    col = mix(col, float3(1.0) * bk, clamp(spk * tw * s.g.z, 0.0, 1.0) * onBand);
                    a = max(a, clamp(spk * tw * s.g.z, 0.0, 1.0) * onBand * bk);
                }
            }
        }
        if (fam == 0 && fgl > 0.0) {                                   // 色の場の網目：殻の網目の線も うっすら（平行に近いと 切り口の球は 殻そのものの形）。宇宙・リボン・ネオンのどれも
            float ln = (1.0 - smoothstep(0.5, 1.4, dl)) * fgl;
            col += mix(sc, float3(1.0), 0.45) * ln * bk; a = max(a, ln * 0.8 * bk);
        }
        if (s.k.w < 0.5) { col *= 1.18; a = min(1.0, a * 1.1); }      // 宇宙・リボン：光を少し強く（輪・粒・帯・はしごの段をまとめて）
        if (s.g.y > 1.5) {                                             // 通常の線（宇宙モードでない）：光らない 少し太めの色の線（光が当たって陰がつく）と、網目の線が刃を貫く所に つやのある点
            float ringN = (1.0 - smoothstep(0.9, 2.0, dr)) * mix(0.35, 1.0, smoothstep(0.003, 0.012, ft));
            float dotN = 1.0 - smoothstep(2.0, 3.4, rr), dotCore = 1.0 - smoothstep(0.3, 1.2, length(float2(dr, dl) - float2(0.6, 0.6)));
            float3 lc = lightHL(in.n, in.wp, float4(sc * 0.85 * bk, 1.0), 0.0, u).rgb;
            float3 dc = mix(sc * 0.9, float3(1.0), 0.15 + 0.55 * dotCore) * bk;   // 点：殻の色の玉に 左上の照り返し
            col = mix(lc, dc, dotN);
            a = max(ringN * 0.92, dotN * 0.95) * bk;
        }
        float fk = s.k.w > 0.5 ? 1.0 - clamp(s.b.z, 0.0, 1.0) : 1.0;   // ネオンの球は 輪の光の映り込みの膜がもうある（そのぶん 色の場は出さない）
        col += fld.rgb * fk; a = max(a, fld.a * fk);
        if (a < 0.004) discard_fragment();
        return float4(col, clamp(a, 0.0, 1.0));
    }
    if (s.k.x > 3.5) {                                                 // ステンドグラス：殻ごとの色ガラスの板を、鉛の枠で区切る。奥の面を先に、手前の面をあとに
        float3 vv = normalize(u.eye.xyz - in.wp), nn = normalize(in.n);
        bool front = dot(nn, vv) > 0.0;
        if (front != (s.k.y > 0.5)) discard_fragment();
        if (!shown) discard_fragment();
        // 枠：殻と殻のさかい（t が半端）と、殻の網目の続き（その点の x・y・z の向きの経度・緯度。SphereGeometry：x ＝ −cosφ·sinθ、y ＝ cosθ、z ＝ sinφ·sinθ）
        float3 du = p4.xyz; if (s.k.z < 0.0) du = float3(du.x, du.z, -du.y);   // k.z が負：網目の極を z に（殻の網目と同じ入れかえを戻す）
        float lu = max(length(du), 1e-6);
        float thu = acos(clamp(du.y / lu, -1.0, 1.0)), phu = atan2(du.z, -du.x);
        float gx = (phu / (2.0 * M_PI_F) + 0.5) * abs(s.k.z), gy = thu / M_PI_F * s.k.w;
        float lx = abs(fract(gx + 0.5) - 0.5) / max(fwidth(gx), 1e-4), ly = abs(fract(gy + 0.5) - 0.5) / max(fwidth(gy), 1e-4);
        float lt = (0.5 - abs(fract(t) - 0.5)) / max(ftw, 1e-4);       // 殻と殻のさかい（t ＝ i ＋ 0.5）までの画素
        float sinu = sin(thu);
        float lead = fam != 0 ? 1.0 - smoothstep(0.8, 2.0, lt)        // 経度・円錐：面と面のさかいだけが枠
            : max(max((1.0 - smoothstep(0.6, 1.6, lx)) * smoothstep(0.08, 0.3, sinu), 1.0 - smoothstep(0.6, 1.6, ly)), 1.0 - smoothstep(0.8, 2.0, lt));
        if (fam == 3) lead = 1.0 - smoothstep(0.8, 2.2, d / max(ftw, 1e-4));   // 120 胞体：部屋ごとの板、壁が枠
        // 板ごとに少しずつ明るさと色合いをずらす（手作りのガラスのむら）
        float2 cellK = fam == 3 ? float2(float(cell), 7.0) : fam != 0 ? float2(float(i), float(fam) * 31.0) : float2(floor(gx), floor(gy)) + float2(float(i) * 17.0, south ? 91.0 : 0.0);
        float hsh = fract(sin(dot(cellK, float2(12.9898, 78.233))) * 43758.5453);
        int j = clamp(i + (hsh > 0.5 ? 1 : -1), 0, n - 1);
        float3 nc = fam == 0 ? lc[south && j < n - 1 ? n + j : j].rgb : sc;
        float3 glass = mix(sc, nc, 0.18 + 0.12 * hsh) * (0.75 + 0.5 * hsh);
        float bk = fbK(front, 0.5, s);                                      // 奥の面は暗く（奥行きがわかる）
        float nv = abs(dot(nn, vv)), rim = pow(1.0 - nv, 3.0);
        float shell = fam == 3 ? 0.0 : 1.0 - smoothstep(0.0, 1.4, d / max(ftw, 1e-4));   // 本当の殻の切れ目：光る線
        float3 col = glass * (0.85 + 0.25 * nv) * bk + sc * shell * 1.3 * bk + float3(0.35, 0.55, 1.0) * rim * 0.35;
        float a = (0.42 + 0.1 * hsh) * bk + rim * 0.3;
        col = mix(col, float3(0.015, 0.015, 0.02), lead * 0.9);          // 鉛の枠：黒っぽく、ほぼ不透明
        a = mix(a, 0.92 * (front ? 1.0 : 0.7), lead);
        a = max(a, shell * 0.85 * bk);
        if (front) { float3 spec = lightHL(in.n, in.wp, float4(float3(0.02), 1.0), 0.0, u).rgb; float sp = max(spec.r, max(spec.g, spec.b)); col += spec; a += sp * 0.4; }   // 手前の面の照り返し
        return float4(col, clamp(a, 0.0, 0.96));
    }
    if (s.k.x > 1.5) {                                                 // すき間なし：殻の帯だけ（すき間とふちは描かない）。奥の面を先に、手前の面をあとに
        float3 vv = normalize(u.eye.xyz - in.wp);
        bool front = dot(normalize(in.n), vv) > 0.0;
        if (front != (s.k.y > 0.5)) discard_fragment();
        float a = max(band, edge * 0.6);
        if (a < 0.003) discard_fragment();
        float4 L = lightHL(in.n, in.wp, float4(sc * fbK(front, 0.5, s), 1.0), 0.0, u);   // 裏（内側から見ている帯）は暗く
        return float4(L.rgb, a);
    }
    if (s.k.x > 0.5) {                                                 // ガラス：すける光の球。奥の面を先に、手前の面をあとに（2 回に分けて描く）
        float3 vv = normalize(u.eye.xyz - in.wp), nn = normalize(in.n);
        bool front = dot(nn, vv) > 0.0;
        if (front != (s.k.y > 0.5)) discard_fragment();
        float nv = abs(dot(nn, vv)), rim = pow(1.0 - nv, 3.0);
        float bk = fbK(front, 0.55, s);                                    // 奥の面は少し暗く（奥行きがわかる）
        float3 glow = sc * (1.15 * band + 0.9 * edge + tint) * bk + float3(0.35, 0.55, 1.0) * rim * 0.45;   // tint：120 胞体の部屋の色
        float a = clamp((0.55 * band + 0.5 * edge + tint) * bk + (s.g.z > 0.5 ? 0.015 : 0.05) + rim * 0.35, 0.0, 0.92);   // 宇宙の姿：すき間はもっと透けて 奥の星が見える
        float3 spec = front ? lightHL(in.n, in.wp, float4(float3(0.02), 1.0), 0.0, u).rgb : float3(0.0);   // 手前の面の照り返しだけ（ガラスの玉のように）
        float sp = max(spec.r, max(spec.g, spec.b));
        return float4(glow + spec, clamp(a + sp * 0.5, 0.0, 0.95));
    }
    float3 dark = s.g.z > 0.5 ? float3(0.012, 0.018, 0.055) : float3(0.05, 0.055, 0.07);   // 宇宙の姿：夜空の色
    float3 col = mix(dark + sc * tint, sc, band) + sc * edge * 0.45;   // tint：120 胞体の部屋の色
    float4 Lb = lightHL(in.n, in.wp, float4(col, 1.0), 0.0, u);
    if (s.g.z > 0.5) { float rimS = pow(1.0 - abs(dot(normalize(in.n), normalize(u.eye.xyz - in.wp))), 3.0); Lb.rgb += float3(0.25, 0.42, 0.95) * rimS * 0.35; }   // 夜空の球のふちに うすい青い光
    return Lb;
}
fragment float4 slf(O in [[stage_in]], constant U& u [[buffer(1)]], constant SL& s [[buffer(2)]], const device float4* lc [[buffer(3)]], const device float4* cz [[buffer(4)]]) {
    float R = s.a.x, c = s.a.y; int ax = clamp(int(s.a.z + 0.5), 0, 3);
    float rho = sqrt(max(0.0, R * R - c * c));
    float3 q = normalize((s.loc * float4(in.wp, 0.0)).xyz) * rho;     // 球の上の点（切り口の 3D。切った軸の所に w′）
    float4 v = float4(q, c);
    if (ax < 3) { v.w = q[ax] * (s.m.w < -0.5 ? -1.0 : 1.0); v[ax] = c; }   // m.w：w′ の向き（マイナス側で切った時は −1）
    float4 p = s.inv * v;                                              // 物体の 4D の点
    return sliceInner(sliceShade(sliceWobble(p, s), in, u, s, lc, cz), s);
}
// 4D ばっさりの切り口の面：CPU で超平面の上の球面を写した網。n.w にその点の物体の w
vertex O sfv(uint vid [[vertex_id]], constant V* vs [[buffer(0)]], constant U& u [[buffer(1)]]) {
    V v = vs[vid]; O o; o.hole = 0.0; float4 w = u.model * float4(v.p.xyz, 1.0);
    o.pos = proj(u, w); o.wp = w.xyz; o.n = v.n.xyz; o.c = v.c; o.ph = float2(v.n.w, 0.0); return o;
}
fragment float4 sff(O in [[stage_in]], constant U& u [[buffer(1)]], constant SL& s [[buffer(2)]], const device float4* lc [[buffer(3)]], const device float4* cz [[buffer(4)]]) {
    return sliceInner(sliceShade(sliceWobble(float4(in.c.xyz, in.ph.x), s), in, u, s, lc, cz), s);   // c に物体の点の x・y・z
}
inline float4 hlfBody(O in, constant U& u) {
    if (in.hole > 0.5 || halfCutN(in.wp, in.n, u)) discard_fragment();
    // 断面カット（ウェブ版と同じ）：画面に固定は、画面から見た向き（0 ＝ 手前・右回りに 90° ＝ 右）、物体に固定は殻の経度。くさびの中は描かない
    if (u.cut.x > 7.5) { if (moonCut(in.ph, in.wp, u)) discard_fragment(); }   // 三日月切り
    else if (u.cut.x > 5.5) { if (cut3D(in.wp, u)) discard_fragment(); }   // 3D のくさび
    else if (u.cut.x > 4.5) { if ((in.ph.x > 0.0) != (u.cut.z < 0.0)) discard_fragment(); }   // 4D ばっさり：超平面の向こう側を消す（cut.z が負：向こう側だけ描く。分けた半分）
    else if (u.cut.x > 3.5) { if (dot(in.wp, u.cutN.xyz) > 0.0 && dot(in.wp, u.cut.yzw) > 0.0) discard_fragment(); }   // 2 枚の面の両方の側（地球の断面図のくさび）
    else if (u.cut.x > 2.5) { if (dot(in.wp, u.cutN.xyz) > u.cutN.w) discard_fragment(); }   // 平面で切る：向きの側（手前）を消す
    else if (u.cut.x > 0.5) {
        float a = (u.cut.x < 1.5 ? atan2(dot(in.wp, u.camR.xyz), dot(in.wp, cross(u.camR.xyz, u.camU.xyz))) : atan2(in.ph.y, in.ph.x)) - u.cut.y;
        a -= 2.0 * M_PI_F * floor((a + M_PI_F) / (2.0 * M_PI_F));
        if ((abs(a) < abs(u.cut.z)) != (u.cut.z < 0.0)) discard_fragment();   // cut.z が負：くさびの中だけ描く（引き出した 1 切れ）
    }
    if (u.g.z < 0.5 || u.g.z > 1.5) {                                   // 光なし（線・札）か、頂点で光を計算済み（右の殻）
        float4 c0 = in.c;
        if (u.hv.x > 0.5 || u.hv.w > 0.0) {
            float cs = abs(dot(normalize(in.n), normalize(u.eye.xyz - in.wp)));
            if (u.hv.x > 0.5) {                                         // ヘビーモードの殻：色と光はふつうのまま、斜めの濃さとふちだけ画素ごとに（地平線の線がなめらかに）
                if (u.hv.y > 0.0) { float cv = max(0.25, cs), a0 = clamp(c0.a, 0.0, 0.95); c0.a = mix(c0.a, 1.0 - pow(1.0 - a0, 1.0 / cv), u.hv.y); }
                if (u.hv.z > 0.0) { float rk = pow(1.0 - cs, 3.0) * u.hv.z; c0.a *= 1.0 + 1.8 * rk; c0.rgb *= 1.0 + 0.5 * rk; }
            }
            c0.rgb *= 1.0 - u.hv.w * (1.0 - smoothstep(0.0, 0.5, cs));  // ダイブ画面の殻の地平線の陰影：面が視線と平行になる所へ向かって暗く（丸みが見える）
            if (u.hv.w > 0.0) { float edge = 1.0 - smoothstep(0.0, 0.1, cs); c0.rgb += in.c.rgb * 1.2 * edge * u.hv.w; c0.a = min(1.0, c0.a * (1.0 + 2.5 * edge * u.hv.w)); }   // 地平線のいちばん外に細い光のふち（線が減っても球だとわかる）
        }
        return float4(c0.rgb, c0.a * haloK(in.pos.xy, u) * sightK(in.pos.xy, in.wp, u));
    }
    float3 nn = normalize(in.n), dxy = max(abs(dfdx(nn)), abs(dfdy(nn)));   // 粗さに面の曲がり具合を足す（細い管がチラつかない。three.js と同じ）
    if (u.g.w < -0.5) {                                                 // 少し透ける玉（なめらかの左）：奥の面（−1）と手前の面（−2）を分けて描く。奥は暗く、ふちは濃く（丸みが残る）
        float nv = dot(nn, normalize(u.eye.xyz - in.wp)); bool back = nv < 0.0;
        if (back != (u.g.w > -1.5)) discard_fragment();
        float4 c = lightHL(in.n, in.wp, in.c, max(max(dxy.x, dxy.y), dxy.z), u);
        if (back) { c.rgb *= 0.55; c.a *= 0.8; } else { c.a = min(1.0, c.a * (1.0 + 0.6 * pow(1.0 - nv, 3.0))); }
        return c;
    }
    return lightHL(in.n, in.wp, in.c, max(max(dxy.x, dxy.y), dxy.z), u);
}
fragment float4 hlf(O in [[stage_in]], constant U& u [[buffer(1)]]) { return moonTone(hlfBody(in, u), in.ph, in.wp, u); }   // 三日月切りの太陽の光で塗る
// M1 モード：網目の線を殻の面の中で描く（線の帯を描かない）。網目の線は面と同じ点を通る（M1 モードは線の曲がり＝面の細かさ）ので、
//   面の画素が網目の (i, j) を知っていれば、緯線（i が S おき）・経線（j が S おき）・升の斜め（i − j が S おき）までの画素の距離がわかる。
//   線の色・ぼかしは網目の点の答え（hc）をそのまま使い、帯と同じ太さ・ふちのやわらかさで、面の上に重ねた色を 1 回で返す（重ね方の式は同じ）
struct OF { float4 pos [[position]]; float3 n; float3 wp; float4 c; float2 ph; float hole [[flat]]; float2 g; float4 lc; float lb; float pk; };
vertex OF hrvF(uint vid [[vertex_id]], const device float4* base [[buffer(0)]], constant U& u [[buffer(1)]], constant HR& h [[buffer(2)]], const device float4* lc [[buffer(3)]],
               const device HC* hc [[buffer(6)]], constant float4& fk [[buffer(7)]]) {
    O b = hrvBody(vid, base, u, h, lc);
    OF o; o.pos = b.pos; o.n = b.n; o.wp = b.wp; o.c = b.c; o.ph = b.ph; o.hole = b.hole;
    uint M = uint(h.r.y), M1 = M + 1, k = vid % (M1 * M1);
    o.g = float2(float(k / M1), float(k % M1));
    HC q = hc[vid]; o.lc = float4(q.c); o.lc.a *= fk.z; o.lb = q.p.w; o.pk = poleKeep(base[vid], h);
    return o;
}
inline float fuseA(float e, float S, float w0, float sf) {
    float2 gd = float2(dfdx(e), dfdy(e)); float gl = max(length(gd), 1e-6);
    float d = abs(e / S - round(e / S)) * S / gl;                       // 線までの画素の距離
    float a = clamp((w0 + 0.5 + sf * 0.5 - d) / (1.0 + sf), 0.0, 1.0);
    if (sf > 0.01) a = a * a * (3.0 - 2.0 * a);
    return a;
}
// ダイブ画面の「線の自動整理」（hrwvBody と同じ）：線で囲まれた升が画面の上で小さい所は薄く。升の画面の大きさは、網目の (i, j) の画素あたりの変わり方の逆から
inline float fuseDense(float2 st, float2 vp, float ew, float pk) {
    float cell = length(st / vp) * ew;
    return mix(0.2 + 0.8 * smoothstep(0.03, 0.14, cell), 1.0, pk);
}
fragment float4 hlfF(OF in [[stage_in]], constant U& u [[buffer(1)]], constant float4& fk [[buffer(7)]], constant float4& fk2 [[buffer(8)]], constant float4& lod [[buffer(9)]]) {
    O b; b.pos = in.pos; b.n = in.n; b.wp = in.wp; b.c = in.c; b.ph = in.ph; b.hole = in.hole;
    float4 f = moonTone(hlfBody(b, u), in.ph, in.wp, u);
    float S = fk.x, bl = max(in.lb, 0.0), w0 = fk.y * (1.0 + 5.0 * bl), sf = (fk.y + 1.5) * 3.0 * bl;
    float ai = fuseA(in.g.x, S, w0, sf), aj = fuseA(in.g.y, S, w0, sf), ad = fuseA(in.g.x - in.g.y, S, w0, sf);
    // 遠くだけ線を半分（lod.x）：2 升おきの線はそのまま、1 本おきの線は自分から遠いほどうすく（hrwvBody と同じ）。dfdx を使うので、分かれ道は画面全体で同じ lod.x だけで
    if (lod.x > 0.5) {
        float k = 1.0 - smoothstep(lod.y, lod.z, distance(in.wp, u.eye.xyz));
        float S2 = 2.0 * S;
        ai = max(fuseA(in.g.x, S2, w0, sf), ai * k); aj = max(fuseA(in.g.y, S2, w0, sf), aj * k); ad = max(fuseA(in.g.x - in.g.y, S2, w0, sf), ad * k);
    }
    float di = 1.0, dj = 1.0, dd = 1.0;
    if (fk2.z > 0.5) {
        float2 gx = dfdx(in.g), gy = dfdy(in.g); float det = gx.x * gy.y - gy.x * gx.y;
        if (abs(det) > 1e-12) {
            float2 si = float2(gy.y, -gx.y) / det, sj = float2(-gy.x, gx.x) / det;   // (i, j) が 1 進む時の画素の動き
            di = fuseDense(sj, fk2.xy, fk2.w, in.pk); dj = fuseDense(si, fk2.xy, fk2.w, in.pk); dd = fuseDense(si + sj, fk2.xy, fk2.w, in.pk);
        }
    }
    float la0 = in.lc.a;
    float cov = 1.0 - (1.0 - la0 * ai * di) * (1.0 - la0 * aj * dj) * (1.0 - la0 * ad * dd);   // 交わる所は 2 本ぶん重ねたのと同じ濃さ
    float4 l = moonTone(float4(in.lc.rgb, cov * haloK(in.pos.xy, u) * sightK(in.pos.xy, in.wp, u)), in.ph, in.wp, u);
    float la = clamp(l.a, 0.0, 1.0), fa = clamp(f.a, 0.0, 1.0), A = 1.0 - (1.0 - fa) * (1.0 - la);
    if (A <= 1e-5) discard_fragment();
    float3 fc = clamp(f.rgb, 0.0, 1.0), lcc = clamp(l.rgb, 0.0, 1.0);   // 画面の色は重ねる前に 0〜1 に切られる（てかりの 1 をこえる明るさ）。同じ順で
    // 色に濃さを掛けた形で返す（重ね方：src ＋ dst ×（1 − a））。fk.w 2：光の線（宇宙の姿など）は線を足し合わせ（面を塗ってから線を足したのと同じ）
    if (fk.w > 1.5) return float4(fc * fa + lcc * la, fa);
    return float4(fc * fa * (1.0 - la) + lcc * la, A);        // 面を塗ってから線を重ねたのと同じ色
}
"""
