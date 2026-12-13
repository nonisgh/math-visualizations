// 中の景色の光線追跡（ウェブ版 s3walk.html の RAY_FRAG を Metal へ）。起動の時にこの文字列から作る（Xcode が無くても動くように）
//   移したもの：光の道（大円）・目印の玉（markersTop、手前から 4 つ）・球層（shellsAll／shellsBetween、レインボー・ふつう／立体）・
//   赤道の膜・もや（uFog）と透け（uFade）・層を手前から重ねる合成。まだ移していない：軽い線・管（経線・部屋）・絵・空の色の地図・魚眼・ダイソン球
let shaderSource = #"""
#include <metal_stdlib>
using namespace metal;

constant float PI = 3.14159265;
// 組み立ての種類（Swift から NEB・AXIS を渡す）：使わない機能のコードを入れないので、いつもの見え方は軽いまま
//   NEB：星雲を重ねる（宇宙の時）、AXIS：軸色の球層（殻の組を 4 つまで道のりの順に混ぜる）。0 ならレインボー（w の 1 組）の速い作り
#ifndef NEB
#define NEB 1
#endif
#ifndef AXIS
#define AXIS 1
#endif
#ifndef SHSTRIDE
#define SHSTRIDE 1
#endif
#if NEB
#define NEBSEG(...) nebSeg(__VA_ARGS__)
#else
#define NEBSEG(...) ((void)0)
#endif

struct Uni {
    float4 P, R, U, F;                       // 位置と、画面の右・上・前（4 次元の正規直交の組）
    float4 L0;                               // 立体の殻を照らす光の向き：normalize(−0.45R + 0.75U − 0.5F)
    float2 res; float tanF; float maxD;
    float fog, fade, uni, depth;
    float shellOp, shellBack, shellRange, shMin;
    float shellLum, gridSt; int shellN; int shell;
    int shellSolid, shellBare, eq, nm;
    int passes, orient, lite, webTies;      // webTies：確かめ用。ウェブ版と同じく、同じ道のりの層の片方を落とす
    float glow, edr, band, nebStep;         // band：宇宙の時の天の川の明るさ、nebStep：星雲を進む刻み（角度）。光る線：glow（0〜1）＝にじみの強さ、edr＝線の芯の明るさの倍率（EDR の画面で 1 より大きく）
    int pic, ghostBack, lens, neb;           // pic：目印 0 玉・1 絵・2 色の点、ghostBack：遠回りの像を絵の裏から、lens：0 ふつう・1 魚眼・2 360°、neb：星雲（宇宙の時）
    float fovY, picLine, nebK, wireFloor;    // fovY：縦の視野（ラジアン）、picLine：絵・色の点の時の線の濃さ、nebK：星雲の濃さ、wireFloor：もやで消える時も網目の線を残す濃さ
    int circ, room, space, shAx;             // 管：circ＝経線（x・y・z と w の大円）と赤道の輪、room＝120 胞体の部屋の辺。space：背景 0 深海（もや）・1 宇宙。shAx：球層の色 0 レインボー、それ以外は軸色で、囲む軸（1 x・2 y・4 z・8 w）
    float tube, pixAng, lineW, solidWire;    // （下に続く）
    float hazeK, lineViv, shCut, xpad2;      // hazeK：深海の時のもやの色の明るさ（1 でウェブ版と同じ。小さいほど殻の間が暗く、殻の境目が浮かぶ）、lineViv：網目の線の鮮やかさ（地図の色味へ。0 でウェブ版と同じ）、shCut：殻を調べる道のりの打ち切り（もやで見えなくなる所まで）
    float4 BR, BU, BF;                       // 体の向き（進む向きの枠）：自分の模型はこの向きで立つ（前を見ると光が 1 周して自分の背中、振り返ると顔）
    float4 G0, G1, G2;                       // 世界の xyz → 球層の網目の枠（行ごと。網目の傾き・自転。ウェブ版の uGridM）
    float4 DR, DU, DF;                       // デモの模型の向き（置いた時の体の向き）
    float4 WN, WS, WE0, WE1, WE2;            // 地面と物体のある世界（テスト）：地面（大球面）の上向き WN・太陽の向き WS・地面の上の座標の枠 WE0〜2
    int world, wn, wh, wpad1;                // world：地面と物体を出す、wn：物体（玉）の数、wh：地面の穴の数（玉のあとに 中心・半径）
    //   tube：管の太さ（角度）、pixAng：1 画素の角度、lineW：網目の線の太さ（画素。0 でウェブ版と同じ角度の太さ）、solidWire：立体の殻の網目の濃さ（ウェブ版は 0.35）
};
struct Mk { float4 c; float4 col; float4 info; };   // c：中心（S³ の点）、col.xyz：色、col.w：半径（角度）、info.x：絵の表のます目（−1 で絵なし）

struct VOut { float4 pos [[position]]; };
vertex VOut vmain(uint vid [[vertex_id]]) {  // 画面いっぱいの三角形 1 枚
    float2 p = float2(float((vid << 1) & 2), float(vid & 2));
    VOut o; o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0); return o;
}

// GLSL と同じ mod・smoothstep（Metal の fmod は負の数で GLSL とちがう。smoothstep は端が逆向きでも同じ式で）
inline float gmod(float x, float y) { return x - y * floor(x / y); }
inline float3 gmod3(float3 x, float y) { return x - y * floor(x / y); }
inline float ss(float e0, float e1, float x) { float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0); return t * t * (3.0 - 2.0 * t); }

inline float3 bgc(float3 d, int sp) {
    if (sp == 1) return mix(float3(0.002, 0.003, 0.008), float3(0.006, 0.005, 0.014), 0.5 + 0.5 * d.y);   // 宇宙：ほとんど黒
    return mix(float3(0.012, 0.02, 0.05), float3(0.05, 0.04, 0.12), 0.5 + 0.5 * d.y);
}
// 空気のもや（散乱光）の色。宇宙の時は、遠くのものが暗闇に溶ける（青みのほんのり残る黒）
inline float3 haze(float3 d, int sp) {
    if (sp == 1) return mix(float3(0.010, 0.013, 0.030), float3(0.016, 0.016, 0.038), 0.5 + 0.5 * d.y);
    return mix(float3(0.16, 0.19, 0.30), float3(0.22, 0.24, 0.36), 0.5 + 0.5 * d.y);
}
// 天の川（宇宙の時）：大円 C（a1・a2 の張る平面）のまわりに集まった、ひとつずつは見分けられない星の淡い光。
//   光の道 p(t) と C との距離は sin²＝f(t)＝1 − (p·a1)² − (p·a2)²。f は cos t・sin t の 2 次の式なので、いちばん近い所 λmin と広がり λmax が 2×2 の固有値で出る
inline float bandGlow(float4 p0, float4 v, float4 a1, float4 a2, float sig) {
    float pa = dot(p0, a1), pb = dot(p0, a2), va = dot(v, a1), vb = dot(v, a2);
    float a = 1.0 - pa * pa - pb * pb, c = 1.0 - va * va - vb * vb, b = -(pa * va + pb * vb);
    float m = 0.5 * (a + c), r = sqrt(max(0.0, 0.25 * (a - c) * (a - c) + b * b));
    float lmin = max(0.0, m - r), lmax = m + r, s2 = sig * sig;
    return exp(-lmin / s2) * sqrt(s2 / (s2 + lmax - lmin));
}
// 線の遠近感：近いほど明るく、遠いほど暗く（距離は宇宙の大きさ込み）
inline float depthMul(float t, constant Uni& u) { float d = t * u.uni; return mix(1.0, min(1.35, 1.6 * exp(-0.35 * d) + 0.12), u.depth); }

// 軽い線の太さの遠近感：近いほど太く、遠いほど細く
inline float depthW(float t, constant Uni& u) { float d = t * u.uni; return mix(1.0, 0.55 + 1.6 * exp(-0.9 * d), u.depth); }
// 網目の線の濃さ（x：線の芯、y：光のにじみ）。da・db：緯線・経線までの角度、lw：線の太さ（殻の上の角度）、fp：1 画素が殻の上で占める角度。
//   lineW > 0：芯の太さを画面で lineW 画素までにする。殻の上で決まった角度の太さのままだと、すぐそばの殻の線が画面いっぱいの太い帯になってぼやけるので。
//   1 画素より細い線は、そのぶん薄く。lineW ＝ 0：ウェブ版の前の見え方（殻の上の角度の太さ、やわらかいふち）
inline float2 lineProfile(float da, float db, float lw, float fp, constant Uni& u) {
    float d = min(da, db);
    if (u.lineW <= 0.0 || fp <= 0.0) {
        float h = 1.0 - ss(lw * 0.5, lw * 3.0, d);
        return float2(max(ss(lw, 0.0, da), ss(lw, 0.0, db)), h * h * h);
    }
    float w = min(0.5 * lw, 0.5 * u.lineW * fp);                    // 芯の半分の太さ
    float cov = min(1.0, 2.0 * w / fp);
    float core = clamp((w - d) / fp + 0.5, 0.0, 1.0) * cov;        // ふちは 1 画素ぶんだけなめらかに
    float h = 1.0 - ss(w, w + 3.0 * max(w, fp), d);
    return float2(core, h * h * h);
}
// 1 画素が、道のり t の所の面の上で占める角度（面の半径 sinR、光が面に当たる角の cos を ci。かすめる所は 4 倍まで）
inline float pixFoot(float t, float ci, float sinR, constant Uni& u) { return abs(sin(t)) * u.pixAng / max(abs(ci), 0.25) / max(sinR, 1e-3); }
// 間隔 st の緯度・経度の線（線の太さも間隔に比例。wm＝遠近の太さ）
inline float2 gridLineS(float lat, float lon, float coslat, float st, float wm, float fp, constant Uni& u) {
    float lw = 0.03 * st / (PI / 6.0) / sqrt(u.uni) * wm;
    float da = abs(fract(lat / st + 0.5) - 0.5) * st, db = abs(fract(lon / st + 0.5) - 0.5) * st * coslat;
    return lineProfile(da, db, lw, fp, u);                          // x：線の芯、y：光のにじみ
}

// 目印の玉の色（当たった点 q・そこでの光の向き vt）。orient＝1：玉の右上に赤い点（像の向きを確かめる印。見る人を向いた絵と同じ貼り方）
//   pic＝1：見る人の方を向いた絵を貼る（ウェブ版と同じ。back＝1 なら遠回りの像を絵の裏から見た形＝左右を鏡に）、pic＝2：平らな色の点
float3 markerShade(float3 base, float cellT, float4 c, float4 q, float4 vt, float back, constant Uni& u, texture2d<float> atlas) {
    float4 n = normalize(q - c * dot(q, c)); float li = 0.3 + 0.7 * max(0.0, -dot(n, vt));
    if (u.pic == 2) return base * (0.75 + 0.25 * li);
    if (u.pic == 1 && cellT >= 0.0) {
        constexpr sampler smp(filter::linear, mip_filter::linear, address::clamp_to_edge);
        float4 Rp = normalize(u.R - c * dot(u.R, c));
        float4 Up = u.U - c * dot(u.U, c); Up = normalize(Up - Rp * dot(Up, Rp));
        float2 xy = float2(dot(n, Rp), dot(n, Up)) * 0.8;          // ふち（|xy| = 1）が絵のます目のふちに来るように
        if (back > 0.5) xy.x = -xy.x;
        float cx = gmod(cellT, 8.0), cy = floor(cellT / 8.0);
        float2 uv = clamp(0.5 + 0.5 * xy, 0.02, 0.98);
        float4 tx = atlas.sample(smp, float2((cx + uv.x) / 8.0, (cy + 1.0 - uv.y) / 8.0));
        return mix(mix(float3(0.97), base, 0.25), tx.rgb, tx.a) * (0.55 + 0.45 * li);
    }
    if (u.orient == 1) {
        float4 Rp = normalize(u.R - c * dot(u.R, c));
        float4 Up = u.U - c * dot(u.U, c); Up = normalize(Up - Rp * dot(Up, Rp));
        float2 xy = float2(dot(n, Rp), dot(n, Up)) * 0.8;
        if (length(xy - float2(0.42, 0.42)) < 0.17) return float3(1.0, 0.12, 0.12) * (0.55 + 0.45 * li);
    }
    float str = 0.85 + 0.15 * sin(12.0 * atan2(dot(n, u.U), dot(n, u.R)));
    return base * li * str;
}
// 重ねる層（目印・赤道の膜・軽い線）：当たる道のり t だけを覚えておき、色は重ねる時にその場で計算する
//   （ウェブ版は 17 の層の色を配列にためるが、Metal ではレジスタが足りなくなって全体が遅くなるので）
struct Layers {
    float mt0, mt1, mt2, mt3; int mi0, mi1, mi2, mi3;   // 目印：手前から 4 つまでの t と、目印の番号
    float te;                                            // 赤道の膜：1 回目に通る t（2 回目は te + π）
    float lt[10];                                        // 軽い線：5 枚の殻 × 2 回
    float k0, dlt;                                       // 軽い線：いちばん内側の殻の番号と、殻の間隔
    float tt; float3 tc; float ta;                       // 管：当たる道のり・色・不透明度（少しずつ進めて探すので、その場で色も決める）
    float wt; float3 wcl; float wa;                      // 地面と物体の世界：いちばん手前の当たり・色・不透明度（その場で色も決める）
};
// 手前から 4 つまでの当たりを並べて入れる（添字を決まった数にして、レジスタに乗るように）
inline void ins4(float t, int i, thread Layers& L) {
    if (t >= L.mt3) return;
    if (t < L.mt2) { L.mt3 = L.mt2; L.mi3 = L.mi2; } else { L.mt3 = t; L.mi3 = i; return; }
    if (t < L.mt1) { L.mt2 = L.mt1; L.mi2 = L.mi1; } else { L.mt2 = t; L.mi2 = i; return; }
    if (t < L.mt0) { L.mt1 = L.mt0; L.mi1 = L.mi0; } else { L.mt1 = t; L.mi1 = i; return; }
    L.mt0 = t; L.mi0 = i;
}
// 目印の玉：光の道 cos t·p₀ + sin t·v と、玉（中心 c・半径 r：c との内積 ≥ cos r）の交わりを式で。1 周先（t + 2π）も見る
void markersTop(float4 p0, float4 v, thread Layers& L, constant Mk* mk, constant Uni& u) {
    L.mt0 = L.mt1 = L.mt2 = L.mt3 = 1e9; L.mi0 = L.mi1 = L.mi2 = L.mi3 = 0;
    int np = clamp(u.passes & 255, 1, 4);                            // passes の下 8 ビット（上は軸色で重ねる殻の数）
    for (int i = 0; i < u.nm; i++) {
        float4 c = mk[i].c; float cr = cos(mk[i].col.w);
        float Aa = dot(p0, c), Bb = dot(v, c); float amp = sqrt(Aa * Aa + Bb * Bb);
        if (amp < cr) continue;
        float phi = atan2(Bb, Aa); float dt = acos(clamp(cr / amp, -1.0, 1.0));
        float t = gmod(phi - dt, 2.0 * PI);
        for (int k = 0; k < 2; k++) {
            float tcut = np >= 4 ? L.mt3 : np == 3 ? L.mt2 : np == 2 ? L.mt1 : L.mt0;   // 要る数より奥の当たりは入れない
            if (t > 1e-4 && t < u.maxD && t < tcut) ins4(t, i, L);
            t += 2.0 * PI;
        }
    }
    if (np < 4) L.mt3 = 1e9; if (np < 3) L.mt2 = 1e9; if (np < 2) L.mt1 = 1e9;
}
// ---- 管（経線・赤道の輪・部屋の辺）：光を少しずつ進めて、管にいちばん近づいた所を探す（ウェブ版と同じ）----
inline float circDist(float4 p, int i, int j) { float a = p[i], b = p[j]; return acos(clamp(sqrt(a * a + b * b), 0.0, 1.0)); }
inline float pixW(float t, constant Uni& u) { return min(abs(sin(t)) * u.pixAng * 1.6, 0.3); }
void tubes(float4 p0, float4 v, thread Layers& L, constant Uni& u, constant float4* uN) {
    float tube = u.pic >= 1 ? u.tube * 0.5 : u.tube;                // 絵・色の点のモードでは細く
    float4 p = p0, vv = v, pf = p0, vf = v; float t = 0.0;
    for (int i = 0; i < 160; i++) {
        float d = 1e9; float3 cc = float3(1.0); float li = 1.0;
        if (u.circ == 1) {
            float dx = circDist(p, 0, 3), dy = circDist(p, 1, 3), dz = circDist(p, 2, 3);
            float e1 = circDist(p, 0, 1), e2 = circDist(p, 1, 2), e3 = circDist(p, 2, 0);
            float4 n;
            d = dx; cc = float3(1.0, 0.36, 0.42); n = float4(0.0, p.y, p.z, 0.0);
            if (dy < d) { d = dy; cc = float3(0.24, 0.86, 0.52); n = float4(p.x, 0.0, p.z, 0.0); }
            if (dz < d) { d = dz; cc = float3(0.34, 0.66, 1.0); n = float4(p.x, p.y, 0.0, 0.0); }
            if (e1 < d) { d = e1; cc = float3(0.85, 0.86, 0.95); n = float4(0.0, 0.0, p.z, p.w); }
            if (e2 < d) { d = e2; cc = float3(0.85, 0.86, 0.95); n = float4(p.x, 0.0, 0.0, p.w); }
            if (e3 < d) { d = e3; cc = float3(0.85, 0.86, 0.95); n = float4(0.0, p.y, 0.0, p.w); }
            li = 0.55 + 0.45 * dot(normalize(n + 1e-6), u.U);
        }
        if (u.room == 1) {
            // 120 胞体の基本の部屋の中へ、面で折り返す（光の向きもいっしょに）
            for (int pass = 0; pass < 4; pass++) { bool any = false; for (int f = 0; f < 12; f++) { float s = dot(pf, uN[f]); if (s > 1e-7) { pf -= 2.0 * s * uN[f]; vf -= 2.0 * dot(vf, uN[f]) * uN[f]; any = true; } } if (!any) break; }
            float e1 = -1e9, e2 = -1e9;
            for (int f = 0; f < 12; f++) { float s = asin(clamp(dot(pf, uN[f]), -1.0, 1.0)); if (s > e1) { e2 = e1; e1 = s; } else if (s > e2) { e2 = s; } }
            float dr = sqrt(e1 * e1 + e2 * e2);                         // いちばん近い 2 枚の面の交わり＝部屋の辺
            if (dr < d) { d = dr; cc = float3(0.62, 0.5, 0.95); li = 0.5 + 0.5 * cos(2.0 * atan2(-e2, -e1) - 0.7); }
        }
        float wpx = pixW(t, u); float sd = d - tube - wpx;
        float st;
        if (sd < 0.0015) {
            if (t > 0.1) { if (t < u.maxD) { float cover = tube / (tube + wpx); L.tt = t; L.tc = cc * 1.15 * li; L.ta = (u.pic >= 1 ? u.picLine : 0.92) * cover; } break; }
            st = 0.012;                                                 // 出発点のすぐそば（管の中）は通りぬける
        } else st = max(sd * 0.9, 0.003);
        float c = cos(st), s = sin(st);
        float4 np = c * p + s * vv; vv = -s * p + c * vv; p = np;
        float4 npf = c * pf + s * vf; vf = -s * pf + c * vf; pf = npf;
        t += st; if (t > u.maxD) break;
    }
}

// ---- 3D の模型の目印（mk.info.z ≥ 0：0 怪獣・1 タツノオトシゴの竜・2 うんこ）----
//   目印の玉（半径 r）を入れ物にして、その中を光の道（大円）に沿って形の距離（SDF）でたどる。形は目印のまわりの平らな地図（指数写像）の上で、
//   半径 1 の球に収まる大きさで決める。向きは目印ごとに決まっている（上は z の方、前はアナ極の方）ので、まわりを歩くと横や後ろも見え、
//   遠回りの像（反対側を回ってきた光）では、模型の向こう側の面が見える
inline float sdSph(float3 p, float3 c, float r) { return length(p - c) - r; }
inline float sdEll(float3 p, float3 c, float3 r) { float3 q = (p - c) / r; float k0 = length(q), k1 = length(q / r); return k0 * (k0 - 1.0) / max(k1, 1e-6); }
inline float sdCap(float3 p, float3 a, float3 b, float ra, float rb) {
    float3 pa = p - a, ba = b - a; float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - mix(ra, rb, h);
}
inline float sdTor(float3 p, float3 c, float R, float r) { float3 q = p - c; return length(float2(length(q.xz) - R, q.y)) - r; }
inline float smin(float a, float b, float k) { float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0); return mix(b, a, h) - k * h * (1.0 - h); }
// 材質：0 目の白・1 ひとみ・2 茶・3 体（目印の色）・4 おなか・5 背びれ・6 口
inline void un(thread float& d, thread float& m, float d2, float m2) { if (d2 < d) { d = d2; m = m2; } }
inline float2 modelSDF(float3 p, int id) {
    float d = 1e9, m = 3.0;
    if (id == 0) {                                                  // 怪獣：大きな頭・小さな手・太いしっぽ・背中の板（デフォルメ）
        p /= 0.86;
        float b = sdEll(p, float3(0.0, -0.22, -0.02), float3(0.33, 0.38, 0.32));
        b = smin(b, sdSph(p, float3(0.0, 0.27, 0.07), 0.27), 0.1);
        b = smin(b, sdEll(p, float3(0.0, 0.2, 0.29), float3(0.19, 0.13, 0.17)), 0.06);
        b = smin(b, sdCap(p, float3(0.0, -0.42, -0.22), float3(0.0, -0.62, -0.55), 0.17, 0.1), 0.08);
        b = smin(b, sdCap(p, float3(0.0, -0.62, -0.55), float3(0.13, -0.68, -0.76), 0.1, 0.05), 0.04);
        for (int s = -1; s <= 1; s += 2) {
            float sx = float(s);
            b = smin(b, sdCap(p, float3(0.25 * sx, -0.1, 0.12), float3(0.31 * sx, -0.2, 0.27), 0.075, 0.06), 0.04);
            b = smin(b, sdCap(p, float3(0.17 * sx, -0.48, 0.02), float3(0.19 * sx, -0.66, 0.08), 0.13, 0.11), 0.05);
            b = smin(b, sdEll(p, float3(0.19 * sx, -0.73, 0.13), float3(0.13, 0.07, 0.17)), 0.04);
        }
        d = b; m = 3.0;
        un(d, m, sdEll(p, float3(0.0, -0.24, 0.16), float3(0.24, 0.3, 0.19)), 4.0);
        un(d, m, sdEll(p, float3(0.0, 0.14, 0.33), float3(0.13, 0.04, 0.1)), 6.0);   // 口
        float pl = 1e9;
        pl = min(pl, sdEll(p, float3(0.0, 0.42, -0.14), float3(0.03, 0.11, 0.08)));
        pl = min(pl, sdEll(p, float3(0.0, 0.18, -0.27), float3(0.035, 0.13, 0.1)));
        pl = min(pl, sdEll(p, float3(0.0, -0.08, -0.34), float3(0.035, 0.14, 0.1)));
        pl = min(pl, sdEll(p, float3(0.0, -0.36, -0.4), float3(0.03, 0.12, 0.09)));
        pl = min(pl, sdEll(p, float3(0.0, -0.56, -0.6), float3(0.025, 0.09, 0.07)));
        un(d, m, pl, 5.0);
        for (int s = -1; s <= 1; s += 2) {
            float sx = float(s);
            un(d, m, sdSph(p, float3(0.11 * sx, 0.35, 0.27), 0.065), 0.0);
            un(d, m, sdSph(p, float3(0.11 * sx, 0.355, 0.325), 0.033), 1.0);
        }
        d *= 0.86;
    } else if (id == 1) {                                           // タツノオトシゴの竜：つき出た口・丸まったしっぽ・たてがみのひれ
        p = float3(-p.z, p.y, p.x) / 0.9;                            // 横顔がいちばんらしいので、横を前（アナ極の方）に向ける
        float b = sdEll(p, float3(0.0, 0.45, 0.04), float3(0.17, 0.19, 0.2));
        b = smin(b, sdCap(p, float3(0.0, 0.44, 0.14), float3(0.0, 0.39, 0.46), 0.075, 0.06), 0.05);
        b = smin(b, sdSph(p, float3(0.0, 0.39, 0.48), 0.075), 0.03);
        float3 ch[9] = { float3(0.0, 0.28, -0.02), float3(0.0, 0.06, 0.04), float3(0.0, -0.16, 0.0), float3(0.0, -0.35, -0.08), float3(0.0, -0.5, -0.02),
                         float3(0.0, -0.58, 0.12), float3(0.0, -0.52, 0.25), float3(0.0, -0.4, 0.26), float3(0.0, -0.33, 0.17) };
        float cr[9] = { 0.16, 0.21, 0.2, 0.15, 0.115, 0.09, 0.07, 0.055, 0.045 };
        b = smin(b, sdCap(p, float3(0.0, 0.45, 0.04), ch[0], 0.15, cr[0]), 0.06);
        for (int k = 0; k < 8; k++) b = smin(b, sdCap(p, ch[k], ch[k + 1], cr[k], cr[k + 1]), 0.05);
        d = b; m = 3.0;
        un(d, m, sdEll(p, float3(0.0, -0.04, 0.15), float3(0.14, 0.27, 0.1)), 4.0);
        float fn = 1e9;
        fn = min(fn, sdEll(p, float3(0.0, 0.62, -0.1), float3(0.02, 0.13, 0.12)));
        fn = min(fn, sdEll(p, float3(0.0, 0.42, -0.2), float3(0.02, 0.12, 0.12)));
        fn = min(fn, sdEll(p, float3(0.0, 0.12, -0.22), float3(0.025, 0.2, 0.12)));
        fn = min(fn, sdEll(p, float3(0.0, -0.2, -0.22), float3(0.022, 0.14, 0.1)));
        for (int s = -1; s <= 1; s += 2) fn = min(fn, sdEll(p, float3(0.18 * float(s), 0.24, -0.04), float3(0.03, 0.09, 0.13)));
        un(d, m, fn, 5.0);
        for (int s = -1; s <= 1; s += 2) {
            float sx = float(s);
            un(d, m, sdSph(p, float3(0.12 * sx, 0.5, 0.1), 0.06), 0.0);
            un(d, m, sdSph(p, float3(0.14 * sx, 0.505, 0.14), 0.03), 1.0);
        }
        d *= 0.9;
    } else if (id == 2) {                                           // うんこ：3 段の巻き・とんがり・目と口
        float b = sdTor(p, float3(0.0, -0.5, 0.0), 0.42, 0.21);
        b = smin(b, sdTor(p, float3(0.03, -0.17, 0.0), 0.31, 0.185), 0.1);
        b = smin(b, sdTor(p, float3(-0.02, 0.1, 0.01), 0.19, 0.15), 0.1);
        b = smin(b, sdCap(p, float3(0.0, 0.2, 0.0), float3(0.07, 0.45, -0.02), 0.14, 0.035), 0.1);
        d = b; m = 2.0;
        for (int s = -1; s <= 1; s += 2) {
            float sx = float(s);
            un(d, m, sdEll(p, float3(0.13 * sx, -0.12, 0.42), float3(0.08, 0.1, 0.06)), 0.0);
            un(d, m, sdSph(p, float3(0.13 * sx, -0.11, 0.475), 0.04), 1.0);
        }
        un(d, m, sdCap(p, float3(-0.09, -0.36, 0.55), float3(0.09, -0.36, 0.55), 0.035, 0.035), 6.0);
    } else if (id <= 6) {                                           // いぬ・ねこ・たぬき・きつね：おすわりした 2 頭身（大きな頭・小さな体・前足）
        float b = sdSph(p, float3(0.0, 0.2, 0.04), 0.3);
        b = smin(b, sdEll(p, float3(0.0, -0.33, -0.02), float3(0.27, 0.3, 0.25)), 0.1);
        for (int s = -1; s <= 1; s += 2) {
            float sx = float(s);
            b = smin(b, sdCap(p, float3(0.11 * sx, -0.4, 0.12), float3(0.12 * sx, -0.62, 0.17), 0.075, 0.08), 0.04);
            b = smin(b, sdEll(p, float3(0.2 * sx, -0.6, -0.02), float3(0.11, 0.08, 0.15)), 0.05);   // 後ろ足（おすわり）
        }
        d = b; m = 3.0;
        un(d, m, sdEll(p, float3(0.0, -0.3, 0.13), float3(0.17, 0.22, 0.14)), 4.0);   // おなか
        float acc = 1e9;                                            // 耳など（材質 5）
        if (id == 3) {                                              // いぬ：たれ耳・口のまわり・しっぽ
            for (int s = -1; s <= 1; s += 2) acc = min(acc, sdCap(p, float3(0.22 * float(s), 0.36, 0.0), float3(0.3 * float(s), 0.12, 0.02), 0.075, 0.06));
            un(d, m, sdEll(p, float3(0.0, 0.1, 0.27), float3(0.14, 0.1, 0.11)), 4.0);
            un(d, m, sdSph(p, float3(0.0, 0.15, 0.37), 0.05), 7.0);
            un(d, m, sdEll(p, float3(0.0, 0.03, 0.34), float3(0.04, 0.035, 0.03)), 6.0);   // べろ
            d = smin(d, sdCap(p, float3(0.0, -0.45, -0.22), float3(0.05, -0.22, -0.38), 0.06, 0.04), 0.04);
        } else if (id == 4) {                                       // ねこ：とがった耳・ピンクの鼻・長いしっぽ
            for (int s = -1; s <= 1; s += 2) {
                float sx = float(s);
                d = smin(d, sdCap(p, float3(0.14 * sx, 0.4, 0.03), float3(0.21 * sx, 0.58, 0.0), 0.1, 0.012), 0.03);
                acc = min(acc, sdCap(p, float3(0.145 * sx, 0.42, 0.06), float3(0.2 * sx, 0.55, 0.04), 0.06, 0.008));
            }
            un(d, m, sdSph(p, float3(0.0, 0.16, 0.335), 0.03), 6.0);
            un(d, m, sdEll(p, float3(0.0, 0.11, 0.3), float3(0.1, 0.055, 0.05)), 4.0);
            float tl = sdCap(p, float3(0.0, -0.52, -0.22), float3(0.18, -0.42, -0.38), 0.05, 0.045);
            tl = smin(tl, sdCap(p, float3(0.18, -0.42, -0.38), float3(0.22, -0.1, -0.4), 0.045, 0.04), 0.03);
            tl = smin(tl, sdCap(p, float3(0.22, -0.1, -0.4), float3(0.14, 0.04, -0.33), 0.04, 0.035), 0.03);
            d = smin(d, tl, 0.04);
        } else if (id == 5) {                                       // たぬき：丸い耳・目のまわりの黒・太いしっぽ・頭に葉っぱ
            for (int s = -1; s <= 1; s += 2) {
                float sx = float(s);
                acc = min(acc, sdSph(p, float3(0.19 * sx, 0.45, 0.0), 0.075));
                acc = min(acc, sdEll(p, float3(0.12 * sx, 0.24, 0.24), float3(0.1, 0.075, 0.06)));
            }
            un(d, m, sdEll(p, float3(0.0, 0.12, 0.28), float3(0.11, 0.08, 0.08)), 4.0);
            un(d, m, sdSph(p, float3(0.0, 0.15, 0.36), 0.04), 7.0);
            un(d, m, sdEll(p, float3(0.0, -0.3, 0.12), float3(0.2, 0.25, 0.16)), 4.0);
            d = smin(d, sdCap(p, float3(0.0, -0.52, -0.2), float3(0.1, -0.45, -0.5), 0.12, 0.1), 0.05);
            un(d, m, sdEll(p, float3(0.12, -0.45, -0.42), float3(0.12, 0.13, 0.04)), 5.0);   // しっぽのしま
            un(d, m, sdEll(p, float3(0.0, 0.5, 0.02), float3(0.13, 0.025, 0.08)), 8.0);      // 葉っぱ
        } else {                                                    // きつね：大きなとがった耳（先が黒）・長い口・ふさふさのしっぽ（先が白）
            for (int s = -1; s <= 1; s += 2) {
                float sx = float(s);
                d = smin(d, sdCap(p, float3(0.14 * sx, 0.38, 0.0), float3(0.22 * sx, 0.66, -0.02), 0.11, 0.015), 0.03);
                acc = min(acc, sdCap(p, float3(0.205 * sx, 0.6, -0.015), float3(0.22 * sx, 0.67, -0.02), 0.04, 0.012));
            }
            d = smin(d, sdCap(p, float3(0.0, 0.14, 0.18), float3(0.0, 0.1, 0.46), 0.13, 0.04), 0.06);
            un(d, m, sdCap(p, float3(0.0, 0.08, 0.2), float3(0.0, 0.07, 0.44), 0.1, 0.03), 4.0);
            un(d, m, sdSph(p, float3(0.0, 0.11, 0.48), 0.035), 7.0);
            d = smin(d, sdCap(p, float3(0.0, -0.5, -0.2), float3(0.22, -0.32, -0.52), 0.12, 0.13), 0.05);
            un(d, m, sdSph(p, float3(0.25, -0.29, -0.6), 0.1), 4.0);
            for (int s = -1; s <= 1; s += 2) acc = min(acc, sdCap(p, float3(0.11 * float(s), -0.5, 0.14), float3(0.12 * float(s), -0.66, 0.17), 0.078, 0.083));
        }
        un(d, m, acc, 5.0);
        for (int s = -1; s <= 1; s += 2) {
            float sx = float(s), ez = id == 5 ? 0.3 : 0.29;
            un(d, m, sdSph(p, float3(0.11 * sx, 0.26, ez), 0.055), 0.0);
            un(d, m, sdSph(p, float3(0.115 * sx, 0.265, ez + 0.04), 0.03), 1.0);
        }
    } else if (id == 7) {                                           // たこ：丸い頭・とがった口・8 本の足（くるんと巻く）・はちまき
        float b = sdEll(p, float3(0.0, 0.28, -0.06), float3(0.32, 0.38, 0.32));
        for (int k = 0; k < 8; k++) {
            float a = float(k) * PI / 4.0 + PI / 8.0, ca = cos(a), sa = sin(a);
            float3 p1 = float3(0.12 * ca, -0.1, 0.12 * sa - 0.04), p2 = float3(0.36 * ca, -0.42, 0.36 * sa - 0.04), p3 = float3(0.56 * ca, -0.5, 0.56 * sa - 0.04), p4 = float3(0.62 * ca, -0.38, 0.62 * sa - 0.04);
            b = smin(b, sdCap(p, p1, p2, 0.1, 0.07), 0.08);
            b = smin(b, sdCap(p, p2, p3, 0.07, 0.045), 0.04);
            b = smin(b, sdCap(p, p3, p4, 0.045, 0.025), 0.02);
        }
        d = b; m = 3.0;
        d = smin(d, sdCap(p, float3(0.0, 0.08, 0.2), float3(0.0, 0.06, 0.38), 0.07, 0.065), 0.05);
        un(d, m, sdTor(p.xzy, float3(0.0, -0.02, 0.06), 0.065, 0.025), 6.0);              // 口のふち
        un(d, m, sdTor(p, float3(0.0, 0.38, -0.06), 0.31, 0.035), 0.0);                  // はちまき
        for (int s = -1; s <= 1; s += 2) {
            float sx = float(s);
            un(d, m, sdSph(p, float3(0.12 * sx, 0.22, 0.24), 0.07), 0.0);
            un(d, m, sdSph(p, float3(0.12 * sx, 0.22, 0.305), 0.035), 1.0);
        }
    } else {                                                        // いか：とがった胴と三角のひれ・目・10 本の足（2 本は長い）
        float b = sdEll(p, float3(0.0, 0.25, 0.0), float3(0.19, 0.42, 0.19));
        b = smin(b, sdSph(p, float3(0.0, -0.2, 0.0), 0.17), 0.08);
        for (int k = 0; k < 8; k++) {
            float a = float(k) * PI / 4.0, ca = cos(a), sa = sin(a);
            b = smin(b, sdCap(p, float3(0.09 * ca, -0.3, 0.09 * sa), float3(0.17 * ca, -0.66, 0.17 * sa), 0.045, 0.018), 0.03);
        }
        for (int s = -1; s <= 1; s += 2) {
            float sx = float(s);
            b = smin(b, sdCap(p, float3(0.06 * sx, -0.3, 0.08), float3(0.12 * sx, -0.84, 0.12), 0.03, 0.02), 0.02);
            b = smin(b, sdEll(p, float3(0.12 * sx, -0.86, 0.12), float3(0.045, 0.07, 0.04)), 0.02);
        }
        d = b; m = 3.0;
        for (int s = -1; s <= 1; s += 2) un(d, m, sdEll(p, float3(0.17 * float(s), 0.55, 0.0), float3(0.17, 0.1, 0.03)), 5.0);
        for (int s = -1; s <= 1; s += 2) {
            float sx = float(s);
            un(d, m, sdSph(p, float3(0.1 * sx, -0.16, 0.12), 0.065), 0.0);
            un(d, m, sdSph(p, float3(0.11 * sx, -0.16, 0.17), 0.035), 1.0);
        }
    }
    return float2(d, m);
}
inline float3 modelCol(float m, float3 body, int id) {
    // 材質：0 目の白・1 ひとみ・2 茶（うんこ）・3 体（目印の色に少し染まる）・4 おなか・5 耳や背びれ・6 口・7 鼻・8 葉っぱ
    if (m < 0.5) return float3(0.97, 0.97, 0.97);
    if (m < 1.5) return float3(0.04, 0.03, 0.05);
    if (m < 2.5) return float3(0.48, 0.29, 0.12);
    if (m < 3.5) {
        float3 c = id == 0 ? float3(0.28, 0.6, 0.36) : id == 1 ? float3(0.22, 0.45, 0.98) : id == 3 ? float3(0.86, 0.66, 0.42) : id == 4 ? float3(0.98, 0.62, 0.25)
                 : id == 5 ? float3(0.55, 0.42, 0.3) : id == 6 ? float3(0.97, 0.5, 0.16) : id == 7 ? float3(0.96, 0.33, 0.33) : float3(0.96, 0.88, 0.84);
        return mix(c, body, id == 0 || id == 1 ? 0.28 : 0.15);
    }
    if (m < 4.5) return id == 0 ? float3(0.93, 0.86, 0.62) : id == 1 ? float3(1.0, 0.84, 0.35) : id == 5 ? float3(0.88, 0.78, 0.62) : float3(0.98, 0.95, 0.9);
    if (m < 5.5) return id == 0 ? float3(0.82, 0.93, 1.0) : id == 1 ? float3(0.7, 0.9, 1.0) : id == 3 ? float3(0.5, 0.33, 0.2) : id == 4 ? float3(1.0, 0.65, 0.7)
                      : id == 5 ? float3(0.2, 0.15, 0.12) : id == 6 ? float3(0.15, 0.1, 0.08) : id == 8 ? float3(1.0, 0.7, 0.7) : float3(0.97, 0.9, 0.85);
    if (m < 6.5) return id == 4 ? float3(1.0, 0.55, 0.65) : float3(0.85, 0.25, 0.3);
    if (m < 7.5) return float3(0.1, 0.08, 0.08);
    return float3(0.35, 0.75, 0.3);
}
// 4 次元の外積（a・b・c のどれにも直交）。det(cross4(a,b,c), a, b, c) > 0
inline float4 cross4(float4 a, float4 b, float4 c) {
    return float4(dot(a.yzw, cross(b.yzw, c.yzw)), -dot(a.xzw, cross(b.xzw, c.xzw)), dot(a.xyw, cross(b.xyw, c.xyw)), -dot(a.xyz, cross(b.xyz, c.xyz)));
}
// 目印 c での模型の向き（右 R・上 U・前 F）：上は z の方（c が ±z のそばなら y の方）、前はアナ極の方（c が ±w のそばなら x の方）
inline void modelFrame(float4 c, thread float4& R, thread float4& U, thread float4& F) {
    float4 up = abs(c.z) < 0.9 ? float4(0, 0, 1, 0) : float4(0, 1, 0, 0);
    U = normalize(up - c * dot(up, c));
    float4 fw = float4(0, 0, 0, 1); fw = fw - c * dot(fw, c) - U * dot(fw, U);
    if (length(fw) < 0.2) { fw = float4(1, 0, 0, 0); fw = fw - c * dot(fw, c) - U * dot(fw, U); }
    F = normalize(fw);
    R = normalize(cross4(U, F, c));
}
// 模型を光の道に沿ってたどる。当たれば色と不透明度（ふちは 1 画素ぶんなめらかに）。tIn：入れ物の玉に入る道のり、tOut：出る道のり
bool modelHit(float4 p0, float4 v, float tIn, float tOut, float4 c, float r, int id, float3 body, float me, constant Uni& u, thread float3& lc, thread float& la, thread float& tHit) {
    float4 R, U, F; modelFrame(c, R, U, F);
    if (me > 0.5) { R = u.BR; U = u.BU; F = u.BF; }                 // 自分の模型は体の向きで
    if (me > 1.5 && me < 8.5) { float d = me - 2.0; F = u.BF * cos(d) + u.P * sin(d); }
    if (me > 8.5) { R = u.DR; U = u.DU; F = u.DF; }                    // デモの模型：置いた時の体の向き   // ついてくる仲間：自分の後ろ d、同じ向き（前の向きを運んだもの）
    float t = tIn, best = 1e9, tb = tIn; float3 xb = float3(0.0); bool hit = false;
    for (int s = 0; s < 72; s++) {
        float4 q = cos(t) * p0 + sin(t) * v;
        float cq = clamp(dot(q, c), -1.0, 1.0), rho = acos(cq);
        float4 tau = (q - c * cq) * (rho / max(sin(rho), 1e-6));
        float3 x = float3(dot(tau, R), dot(tau, U), dot(tau, F)) / r;
        float d = modelSDF(x, id).x;
        float foot = abs(sin(t)) * u.pixAng / r;                       // 1 画素が模型の上で占める大きさ（半径 1 の単位で）
        if (d < best) { best = d; tb = t; xb = x; }
        if (d < 0.25 * foot || d < 1e-4) { hit = true; break; }
        t += max(d * 0.92, 0.002) * r;
        if (t > tOut) break;
    }
    float foot = abs(sin(tb)) * u.pixAng / r;
    float cov = hit ? 1.0 : clamp(1.0 - best / max(foot, 1e-6), 0.0, 1.0);
    if (cov <= 0.0) return false;
    float2 dm = modelSDF(xb, id); float e = 0.004;
    float3 n = normalize(float3(modelSDF(xb + float3(e, 0, 0), id).x - modelSDF(xb - float3(e, 0, 0), id).x,
                                modelSDF(xb + float3(0, e, 0), id).x - modelSDF(xb - float3(0, e, 0), id).x,
                                modelSDF(xb + float3(0, 0, e), id).x - modelSDF(xb - float3(0, 0, e), id).x));
    float4 q = cos(tb) * p0 + sin(tb) * v, vt = -sin(tb) * p0 + cos(tb) * v;
    float4 Lg = normalize(u.L0 - q * dot(u.L0, q));
    float3 L = normalize(float3(dot(Lg, R), dot(Lg, U), dot(Lg, F))), V = -normalize(float3(dot(vt, R), dot(vt, U), dot(vt, F)));
    float3 base = modelCol(dm.y, body, id);
    float dif = max(0.0, dot(n, L)), amb = 0.32 + 0.18 * n.y;
    float3 h = normalize(L + V); float sp = pow(max(0.0, dot(n, h)), dm.y < 1.5 ? 90.0 : 40.0) * (dm.y < 1.5 ? 0.9 : 0.45);
    float rim = pow(1.0 - clamp(dot(n, V), 0.0, 1.0), 3.0) * 0.35;
    lc = base * (amb + 0.85 * dif) + float3(1.0) * sp + mix(base, float3(1.0), 0.5) * rim;
    la = cov; tHit = tb;
    return true;
}

// (last, lastId) より奥で、いちばん手前の層（kind：1 目印・2 赤道の膜・3 軽い線、idx：その中の番号、id：通し番号 0〜15）。
//   同じ道のりの層（赤道の膜と、赤道の軽い線は w ＝ 0 で同じ所）は、通し番号の順に両方重ねる
//   （ウェブ版は「t が前より大きい」だけで選ぶので、t がちょうど同じだと片方が抜ける。抜けるかどうかは丸めしだい）
// ---- 地面と物体のある世界（テスト）----
//   地面：S³ の「平らな面」＝大球面（WN に直角な点の集まり）。光の道 cos t·p₀ + sin t·v は、どの大円も地面と 2 回（π ごと）交わるので、
//   上を見ても、まっすぐ進んだ光はいつか地面に当たる（空も、遠くの地面）。物体：地面に乗った玉（中心と半径。wo[2i]・wo[2i+1]）
inline float worldBall(float4 p0, float4 v, float4 c, float r) {
    float cr = cos(r), A = dot(p0, c), B = dot(v, c), am = sqrt(A * A + B * B);
    if (am < cr) return 1e9;
    float t = gmod(atan2(B, A) - acos(clamp(cr / am, -1.0, 1.0)), 2.0 * PI);
    return t > 1e-4 ? t : 1e9;
}
void worldHit(float4 p0, float4 v, thread Layers& L, constant Uni& u, constant float4* wo, texture3d<float> nz) {
    L.wt = 1e9; L.wa = 0.0; L.wcl = float3(0.0);
    if (u.world == 0) return;
    float4 N = u.WN;
    float best = u.maxD; int hk = -1, hi = -1; float holeD = 9.0;
    float a = dot(p0, N), b = dot(v, N);
    if (a * a + b * b > 1e-12) {
        // 地面と交わるのは π ごと。穴の中なら通りぬけて、次（地面の反対の側）へ
        float t0 = gmod(atan2(b, a) + PI * 0.5, PI); if (t0 < 1e-4) t0 += PI;
        for (int k = 0; k < 3; k++) {
            float t = t0 + float(k) * PI; if (t >= best) break;
            float4 q = cos(t) * p0 + sin(t) * v; float hd = 9.0;
            for (int j = 0; j < u.wh; j++) hd = min(hd, acos(clamp(dot(q, wo[2 * u.wn + 2 * j]), -1.0, 1.0)) - wo[2 * u.wn + 2 * j + 1].x);
            if (hd < 0.0) continue;
            best = t; hk = 0; holeD = hd; break;
        }
    }
    for (int i = 0; i < u.wn; i++) { float t = worldBall(p0, v, wo[2 * i], wo[2 * i + 1].w); if (t < best) { best = t; hk = 1; hi = i; } }
    if (hk < 0) return;
    float t = best; float4 q = cos(t) * p0 + sin(t) * v, vt = -sin(t) * p0 + cos(t) * v;
    float4 Sun = u.WS, SunU = u.WS - 2.0 * N * dot(u.WS, N);           // 表の太陽と、裏の世界の太陽（地面で鏡に映した向き）
    float3 col;
    if (hk == 0) {
        bool top = dot(vt, N) < 0.0;                                    // 上（表）から当たった。下から当たったら裏の世界
        float4 S = normalize((top ? Sun : SunU) - q * dot(top ? Sun : SunU, q));
        float3 s3 = normalize(float3(dot(q, u.WE0), dot(q, u.WE1), dot(q, u.WE2)));   // 地面（球面 S²）の上の場所
        constexpr sampler sm(filter::linear, address::repeat);
        float4 nn = nz.sample(sm, s3 * 0.9 + (top ? 0.5 : 0.13)), n2 = nz.sample(sm, s3 * 3.1 + (top ? 0.27 : 0.71));
        float h = nn.r * 0.75 + n2.g * 0.25;                            // 土地の高さのような値（色を決めるだけ）
        float3 base;
        if (top) {
            float3 grass = mix(float3(0.16, 0.42, 0.17), float3(0.38, 0.62, 0.22), n2.r);
            base = h < 0.44 ? mix(float3(0.05, 0.18, 0.42), float3(0.12, 0.36, 0.6), ss(0.3, 0.44, h))   // 水
                 : h < 0.47 ? float3(0.82, 0.74, 0.5)                                                       // 砂浜
                 : h < 0.66 ? grass : mix(float3(0.42, 0.38, 0.34), float3(0.92, 0.94, 0.98), ss(0.72, 0.8, h));   // 岩と雪
        } else {                                                        // 裏の世界：夕暮れの砂漠・紫の湖・赤い岩
            base = h < 0.42 ? mix(float3(0.22, 0.08, 0.38), float3(0.45, 0.2, 0.62), ss(0.3, 0.42, h))
                 : h < 0.6 ? mix(float3(0.86, 0.52, 0.28), float3(0.96, 0.72, 0.42), n2.r)
                 : mix(float3(0.62, 0.24, 0.16), float3(0.36, 0.12, 0.1), ss(0.6, 0.76, h));
        }
        // 10° ごとの道（地面の経線・緯線）：遠近がわかるように。遠いほど・細かすぎるほど薄く
        float lat = asin(clamp(s3.z, -1.0, 1.0)), lon = atan2(s3.y, s3.x), st = PI / 18.0;
        float dl = abs(fract(lat / st + 0.5) - 0.5) * st, dn = abs(fract(lon / st + 0.5) - 0.5) * st * cos(lat);
        float fp = max(abs(sin(t)) * u.pixAng / max(abs(dot(vt, N)), 0.08), 1e-4);
        float g = (1.0 - ss(0.0015, 0.0015 + fp * 1.5, min(dl, dn))) * ss(st * 0.5, st * 0.05, fp * 6.0);
        base = mix(base, float3(0.95, 0.9, 0.75), g * 0.55);
        float4 n = top ? N : -N;
        float dif = max(0.0, dot(n, S));
        // 影：太陽へ向かう光の道が玉に当たれば影
        float sh = 1.0;
        for (int i = 0; i < u.wn; i++) { if (worldBall(q, S, wo[2 * i], wo[2 * i + 1].w) < 1.2) { sh = 0.45; break; } }
        col = base * (0.32 + 0.8 * dif * sh);
        if (holeD < 0.012) col = mix(col, float3(0.45, 0.95, 1.0) * 1.4, ss(0.012, 0.0, holeD));   // 穴のふち：光る輪
    } else {
        float4 c = wo[2 * hi]; float3 base = wo[2 * hi + 1].xyz;
        float4 S = normalize((dot(c, N) < 0.0 ? SunU : Sun) - q * dot(dot(c, N) < 0.0 ? SunU : Sun, q));   // 裏の世界の物体は、裏の太陽で
        float4 n = normalize(q - c * dot(q, c));
        float dif = max(0.0, dot(n, S));
        float4 hh = normalize(S - vt); float sp = pow(max(0.0, dot(n, hh)), 40.0);
        float rim = pow(1.0 - clamp(-dot(n, vt), 0.0, 1.0), 3.0);
        col = base * (0.28 + 0.8 * dif) + float3(1.0) * sp * 0.45 + mix(base, float3(1.0), 0.5) * rim * 0.25;
    }
    col = mix(col, u.space == 1 ? float3(0.05, 0.06, 0.12) : float3(0.12, 0.26, 0.36), 1.0 - exp(-t * 0.55));   // 遠いほど霞む（空気の遠近）
    L.wt = t; L.wcl = col; L.wa = 1.0;
}
inline bool after(float t, int id, float last, int lastId, int webTies) { return t > last || (webTies == 0 && t == last && id > lastId); }
inline float nextLayer(thread const Layers& L, float last, int lastId, thread int& kind, thread int& idx, thread int& id, constant Uni& u) {
    float best = 1e9; kind = 0; idx = 0; id = 99;
    if (after(L.mt0, 0, last, lastId, u.webTies) && L.mt0 < best) { best = L.mt0; kind = 1; idx = 0; id = 0; }
    if (after(L.mt1, 1, last, lastId, u.webTies) && L.mt1 < best) { best = L.mt1; kind = 1; idx = 1; id = 1; }
    if (after(L.mt2, 2, last, lastId, u.webTies) && L.mt2 < best) { best = L.mt2; kind = 1; idx = 2; id = 2; }
    if (after(L.mt3, 3, last, lastId, u.webTies) && L.mt3 < best) { best = L.mt3; kind = 1; idx = 3; id = 3; }
    for (int k = 0; k < 2; k++) {
        float te = L.te + float(k) * PI;
        if (te > 0.002 && te < u.maxD && after(te, 4 + k, last, lastId, u.webTies) && te < best) { best = te; kind = 2; idx = k; id = 4 + k; }
    }
    if (u.lite == 1) {
        for (int j = 0; j < 10; j++) { float t = L.lt[j]; if (after(t, 6 + j, last, lastId, u.webTies) && t < best) { best = t; kind = 3; idx = j; id = 6 + j; } }
    }
    if (after(L.tt, 16, last, lastId, u.webTies) && L.tt < best) { best = L.tt; kind = 4; idx = 0; id = 16; }
    if (after(L.wt, 17, last, lastId, u.webTies) && L.wt < best) { best = L.wt; kind = 5; idx = 0; id = 17; }
    return best;
}
// 層の色 lc と不透明度 la（ウェブ版で配列に入れていた値と同じ）
// 極の惑星は自分で光る目印なので、宇宙の大きさでもや・透けを濃くしない（遠くからでも向かう先が見える）
inline float layerFogScale(int kind, int idx, thread const Layers& L, constant Mk* mk, constant Uni& u) {
    if (kind == 5) return 0.0;                                           // 地面と物体：透けない（遠さは worldHit で霞の色に）
    if (kind != 1) return 1.0;
    int i = idx == 0 ? L.mi0 : idx == 1 ? L.mi1 : idx == 2 ? L.mi2 : L.mi3;
    return mk[i].info.y > 0.5 || mk[i].info.y < -0.5 || mk[i].info.w > 1.5 ? 1.0 / u.uni : 1.0;   // 惑星・宇宙と一緒に大きい目印（info.y ＝ −1）・ついてくる仲間・デモの模型は、宇宙の大きさでもやを濃くしない
}
void shadeLayer(int kind, int idx, float t, float4 p0, float4 v, thread const Layers& L, constant Mk* mk, constant Uni& u, thread float3& lc, thread float& la, thread float3& em, texture2d<float> atlas) {
    em = float3(0.0);
    if (kind == 4) { lc = L.tc; la = L.ta; return; }
    if (kind == 5) { lc = L.wcl; la = L.wa; return; }
    float4 q = cos(t) * p0 + sin(t) * v;
    if (kind == 1) {
        int i = idx == 0 ? L.mi0 : idx == 1 ? L.mi1 : idx == 2 ? L.mi2 : L.mi3;
        float4 c = mk[i].c; float4 mc = mk[i].col; float cr = cos(mc.w);
        float Aa = dot(p0, c), Bb = dot(v, c); float amp = sqrt(Aa * Aa + Bb * Bb);
        float4 vt = -sin(t) * p0 + cos(t) * v;
        float back = (u.ghostBack == 1 && gmod(atan2(Bb, Aa), 2.0 * PI) > PI) ? 1.0 : 0.0;   // 目印の真ん中が π より先＝遠回りの像
        if (mk[i].info.z >= 0.0) {                                       // 3D の模型：入れ物の玉の中をたどる（当たらなければ透明）
            float dt = acos(clamp(cr / max(amp, 1e-6), -1.0, 1.0)), th;
            if (!modelHit(p0, v, t, t + 2.0 * dt, c, mc.w, int(mk[i].info.z + 0.5), mc.xyz, mk[i].info.w, u, lc, la, th)) { lc = float3(0.0); la = 0.0; }
            return;
        }
        lc = markerShade(mc.xyz, mk[i].info.x, c, q, vt, back, u, atlas);
        if (u.lineW > 0.0) la = clamp((mc.w - acos(min(amp, 1.0))) / max(abs(sin(t)) * u.pixAng, 1e-6), 0.0, 1.0);   // くっきり：ふちは 1 画素ぶんだけなめらかに（玉の中への深さ ÷ 1 画素の大きさ）
        else la = ss(0.0, 0.25, (amp - cr) / max(1.0 - cr, 1e-4));  // ふちはやわらかく（ウェブ版の前の見え方）
        if (mk[i].info.y > 0.5) {
            // 極の惑星：少し透けた、つやのある玉。光は左上・手前から（殻と同じ L0）、照り返し、ふちほど濃く光る（フレネル）。ふちの光はあふれる光にもなる
            float4 n = normalize(q - c * dot(q, c));
            float ndv = clamp(-dot(n, vt), 0.0, 1.0), fr = pow(1.0 - ndv, 3.0);
            float4 Lg = normalize(u.L0 - q * dot(u.L0, q));
            float dif = 0.35 + 0.65 * max(0.0, dot(n, Lg));
            float4 hh = normalize(Lg - vt); float spec = pow(max(0.0, dot(n, hh)), 60.0);
            float3 base = mc.xyz;
            lc = base * dif * 0.9 + float3(1.0) * spec * 0.9 + mix(base, float3(1.0), 0.35) * fr * 0.9;
            la *= clamp(0.38 + 0.55 * fr + 0.6 * spec, 0.0, 0.95);
            em = base * fr * 0.35 * u.edr;
            // 近いほど透明（中心までの距離が半径の 4 倍から 1.3 倍へ近づくにつれて。中に入るとほとんど透ける）、
            //   画面のふちほど透明（後ろから追い越してくる時、外から入ってきてだんだん見えてくる）。面・照り返し・ふちの光ぜんぶに
            float dC = acos(clamp(dot(c, p0), -1.0, 1.0));
            float nearK = mix(0.1, 1.0, ss(1.3, 4.0, dC / max(mc.w, 1e-4)));
            float edgeT = acos(clamp(dot(v, u.F), -1.0, 1.0)) / max(u.fovY * 0.5 * 1.6, 1e-3);
            float edgeK = 1.0 - 0.85 * ss(0.5, 1.0, edgeT);
            la *= nearK * edgeK; em *= nearK * edgeK;
        }
    } else if (kind == 2) {
        float3 qg = float3(dot(u.G0.xyz, q.xyz), dot(u.G1.xyz, q.xyz), dot(u.G2.xyz, q.xyz));   // 網目の枠へ（極の向き・傾き・自転）
        float lat = asin(clamp(qg.z, -1.0, 1.0)), lon = atan2(qg.y, qg.x);
        float vtw = -sin(t) * p0.w + cos(t) * v.w;                      // 光の向きの w 成分＝赤道の膜（w ＝ 0）に当たる角の cos
        float g = lineProfile(abs(fract(lat / (PI / 6.0) + 0.5) - 0.5) * (PI / 6.0), abs(fract(lon / (PI / 6.0) + 0.5) - 0.5) * (PI / 6.0) * cos(lat), 0.06, pixFoot(t, vtw, 1.0, u), u).x;
        lc = mix(float3(0.3, 0.45, 0.9), float3(0.8, 0.9, 1.0), g); la = (0.08 + 0.4 * g) * (u.pic >= 1 ? u.picLine : 1.0);   // 絵・色の点の時は薄く
    } else {
        float thk = (L.k0 + float(idx / 2)) * L.dlt, wc = cos(thk), st = min(PI / 6.0, L.dlt / max(sin(thk), 1e-3));   // 殻が小さいほど角度で広く（距離で同じに）
        float3 sp1 = normalize(q.xyz), sp = float3(dot(u.G0.xyz, sp1), dot(u.G1.xyz, sp1), dot(u.G2.xyz, sp1));   // 網目の枠へ
        float vtw = -sin(t) * p0.w + cos(t) * v.w;
        float2 gg = gridLineS(asin(clamp(sp.z, -1.0, 1.0)), atan2(sp.y, sp.x), length(sp.xy), st, depthW(t, u), pixFoot(t, vtw / max(sin(thk), 1e-3), sin(thk), u), u);
        float g = gg.x;
        float uu = (wc + 1.0) * 0.5;                                    // アナ（w が＋）は赤紫、カタ（w が−）は水色、赤道は白っぽく
        lc = mix(float3(0.45, 0.85, 1.0), float3(1.0, 0.55, 0.85), uu); if (abs(thk - PI / 2.0) < L.dlt * 0.5) lc = float3(0.85, 0.9, 1.0);
        la = g > 0.01 ? min(0.95, (u.pic >= 1 ? max(u.picLine, 0.0) * 1.2 : 0.55) * g * depthMul(t, u)) : 0.0;
        em = lc * (gg.y * u.glow * 0.05 * min(1.0, depthMul(t, u)) * u.edr);   // 線のまわりの光
        lc *= u.edr;                                                    // 線の芯（EDR の画面では明るく）
    }
}

// ---- 球層（超球アプリの「球殻積層」と同じ見た目）：アナ・カタそれぞれ n 枚の w = ±cos θ の球殻（赤道は共通）----
// 殻の表（Swift の Renderer.shellTable で作る。1 枚ごとに x＝w の値 ±cos θ、yzw＝色：アナ極 赤 → 赤道 水色 → カタ極 紫）
// 球層の網目（ふだんは 15° ごと、壮大モードでは 5° ごと）
//   戻り値 x：線の芯（ウェブ版と同じ）、y：線のまわりの光のにじみ（芯の 3 倍の幅で、なだらかに消える）
inline float2 gridLine15(float lat, float lon, float coslat, float fp, constant Uni& u) {
    float st = u.gridSt, lw = 0.025 * st / (PI / 12.0);
    float da = abs(fract(lat / st + 0.5) - 0.5) * st, db = abs(fract(lon / st + 0.5) - 0.5) * st * coslat;
    return lineProfile(da, db, lw, fp, u);
}
// 1 枚の殻との当たり（道のり t、殻の番号 i）の色 cc と不透明度 al（ウェブ版の shellsBetween の中身、レインボー・w 軸の場合）
//   q・vt：当たった点と、そこでの光の向き（呼ぶ側で三角関数なしに求める）。fadeR：遠さで薄める割合。
//   wc：この殻の w（q.w ＝ wc）、vw：光の向きの w 成分（vt.w）、hz：もやの色
//   殻の面に直交する向き nP ＝ ±(e_w − q·wc)／√(1 − wc²) なので、cv ＝ vt·nP ＝ ±vt.w／√(1 − wc²)、q の xyz の長さも √(1 − wc²)（正規化が要らない）
//   em：光る線のにじみ（後ろを隠さずに足す光）
//   q・vt は「囲む軸が w に来るように並べかえた」座標（軸色の時。レインボーは w の組だけで、そのまま）。c0：殻の色、L0：光の向き（同じ並べかえ）
void shadeShell(float t, float fadeR, int i, int n, float4 q, float4 vt, float wc, float vw, float3 hz, constant Uni& u, float3 c0, float4 L0, thread float3& cc, thread float& al, thread float3& em) {
    float faceK = min(1.0, 1.5 / u.shellRange);
    float spF = u.space == 1 ? 0.3 : 0.25 + 0.75 * u.hazeK;           // 宇宙の時は殻の面を薄く（網目の線は残す）。深海でも、もやを暗くした分だけ面を薄く（殻の間が暗く、境目が浮かぶ）
    float sg = i < n ? 1.0 : -1.0;                                  // この殻が囲む極（アナ ＋、カタ −）
    float iS = rsqrt(max(1.0 - wc * wc, 1e-8));
    float cv = sg * vw * iS;
    float3 c = c0;
    float rimK = clamp(1.0 - abs(cv), 0.0, 1.0);
    float3 sp0 = q.xyz * iS, sp = float3(dot(u.G0.xyz, sp0), dot(u.G1.xyz, sp0), dot(u.G2.xyz, sp0));   // 網目の枠へ（傾き・自転）
    // 緯度・経度・1 画素の大きさは 1 回だけ計算（網目と目印の線の両方で使う）
    float latS = asin(clamp(sp.z, -1.0, 1.0)), lonS = atan2(sp.y, sp.x), cosS = length(sp.xy), fpS = pixFoot(t, cv, 1.0 / iS, u);
    float2 gg = u.shellBare == 1 ? float2(0.0) : gridLine15(latS, lonS, cosS, fpS, u);   // 網目（cos 緯度 ＝ xy の長さ）
    float g = gg.x;
    // 線の芯の色（EDR の画面では 1 より明るく）。鮮やかさ lineViv：暗い色の持ち上げで白っぽくなった色を、地図の色味（純色に近い）へ戻して少し明るく
    float lum0 = dot(c0, float3(0.299, 0.587, 0.114));
    float3 cLine = clamp(lum0 + (c0 - lum0) * (1.0 + 1.3 * u.lineViv), 0.0, 1.0) * (1.0 + 0.3 * u.lineViv);
    float3 core = cLine * u.edr;
    if (u.shellSolid == 1) {   // 立体版：面に光（左上・手前から）、つや、ふちは暗い輪郭
        float4 nP = sg * (float4(0.0, 0.0, 0.0, 1.0) - q * wc) * iS;
        float4 nn = cv < 0.0 ? -nP : nP;
        float4 Lg = normalize(L0 - q * dot(L0, q));                   // 光の向き（左上・手前から。L0 は Swift で 1 コマに 1 回）
        float dif = 0.4 + 0.6 * max(0.0, dot(nn, Lg));
        float4 h = normalize(Lg - vt); float spec = pow(max(0.0, dot(nn, h)), 28.0) * 0.55;
        c = c * dif + float3(spec);
        if (cv < 0.0) c *= 1.0 - u.shellBack * 0.5;
        float edge = ss(0.80, 0.97, rimK) * ss(0.08, 0.45, t);
        g *= u.solidWire * (1.0 + 0.6 * u.lineViv);                 // 網目の濃さ（ウェブ版は 0.35＝ごく薄く。強めると線も少し明るく。鮮やかさでも少し濃く）
        cc = mix(mix(c, core * (1.3 + 0.8 * max(0.0, u.solidWire - 0.35)), g), c * 0.2, edge);
        al = min(0.9, (u.shellOp * 1.8 * faceK * spF + 0.25 * g) * (0.12 + 0.88 * abs(cv)) + 0.3 * edge * faceK);
    } else {
        c *= 1.0 - 0.5 * pow(rimK, 1.6);                              // ふちほど暗く（リム影）
        if (cv < 0.0) c *= 1.0 - u.shellBack * 0.6;                   // 極の側から見た面は暗く
        cc = mix(c, core * 1.4, g * 0.8);
        al = min(0.9, (u.shellOp * faceK * spF + 0.62 * g) * (0.25 + 0.75 * abs(cv)));
    }
    float dm = min(1.0, depthMul(t, u)), fg = exp(-t * u.fog);
    if (u.lineW > 0.0) al *= mix(0.25 + 0.75 * g, 1.0, ss(0.02, 0.3, t));   // くっきりの時：すぐそばの殻は面を薄く（線は残す）。画面いっぱいに殻の色がかからないように
    al = min(0.95, al * fadeR * dm);
    if (u.space == 1) al *= fg; else cc = mix(cc, hz, 1.0 - fg);         // 宇宙の時は、遠い殻は暗いもやの色にせず透けて消える（奥の星を黒い格子で隠さない）
    em = cLine * (gg.y * u.glow * 0.07 * fadeR * dm * fg * (0.25 + 0.75 * abs(cv)) * u.edr);   // 線のまわりの光（遠いほど・もやの中ほど弱く）
    // 目印の線（CG ソフトの補助線のような細い線）：宇宙を大きくすると出てくる（×1 では出ず、×10 で全部）。画面で 1 画素ほどの細さ、殻の色、もやで消さない。
    //   遠くて網目の間が数画素より細かくなる所は、線が面のようにつぶれるので薄くする
    float gK = u.wireFloor * clamp(log10(max(u.uni, 1.0)), 0.0, 1.0);
    if (gK > 0.0 && u.shellBare == 0) {
        float st = u.gridSt, fp = fpS;
        float da = abs(fract(latS / st + 0.5) - 0.5) * st, db = abs(fract(lonS / st + 0.5) - 0.5) * st * cosS;
        float gl = clamp(1.0 - min(da, db) / max(0.8 * fp, 1e-6), 0.0, 1.0) * (1.0 - ss(0.04, 0.16, fp / st));
        // もやで消える所だけに出す（近くのもやの手前の殻には重ねない。前は近くの殻にも重なって、少し動くと殻ごとの線が七色の帯に見えた）
        float aG = gK * gl * fadeR * (1.0 - fg);
        float na = al + aG * (1.0 - al);
        cc = (cc * al + mix(cLine, float3(1.0), 0.15 * (1.0 - min(1.0, u.lineViv))) * aG * (1.0 - al)) / max(na, 1e-4); al = na;
    }
}

// ---- 球層の組：囲む軸ごと（軸色の時は x・y・z・w の 4 組まで。ウェブ版の shFams）----
//   殻は「その軸の成分＝一定」の球面。軸が w に来るように座標を並べかえれば、w の殻と同じ式でたどれる（網目はのこりの 3 成分で。ウェブ版の qo と同じ並び）
inline float4 axPerm(float4 a, int ax) { return ax == 3 ? a : ax == 0 ? float4(a.y, a.z, a.w, a.x) : ax == 1 ? float4(a.x, a.z, a.w, a.y) : float4(a.x, a.y, a.w, a.z); }
// 軸色の殻の色（ウェブ版の axisShellCol）：＋の極のそばは明るく、−の極のそばは少し暗く、赤道へ行くほど落ち着いた色
inline float3 axisShellCol(int ax, int i, int n, float lumT) {
    float3 ac = ax == 0 ? float3(1.0, 0.365, 0.424) : ax == 1 ? float3(0.239, 0.863, 0.518) : ax == 2 ? float3(0.337, 0.659, 1.0) : float3(0.690, 0.486, 1.0);
    int j = i < n ? i : 2 * n - 2 - i; float t = float(j) / max(float(n - 1), 1.0);
    float3 c = i < n ? mix(mix(ac, float3(1.0), 0.35), ac, t) : mix(ac * 0.62, ac * 0.9, t);
    float lum = dot(c, float3(0.299, 0.587, 0.114));
    return mix(c, float3(1.0), clamp((lumT - lum) / (1.0 - lum), 0.0, 0.2));
}
// 1 つの組の殻を、道のりの順に 1 枚ずつ出す（半周ごとに、w(t) ＝ amp·cos(t − φ) が減る半周・増える半周で殻を順に）
//   覚えておく値は少なく（4 組ぶんを持つので、多いとレジスタからあふれて遅くなる）：E1・E2 は当たった時に A・B から作る
struct ShIt { float A, B, amp, s0; int m0, ph, k; bool end; };
inline ShIt shInit(float4 p0, float4 v, int ax) {
    ShIt it; float A = axPerm(p0, ax).w, B = axPerm(v, ax).w;
    it.A = A; it.B = B; it.amp = sqrt(A * A + B * B);
    it.s0 = gmod(-atan2(B, A), 2.0 * PI); if (it.s0 > 2.0 * PI - 1e-4) it.s0 -= 2.0 * PI;
    it.m0 = int(floor(it.s0 / PI)); it.ph = 0; it.k = 0; it.end = it.amp < 1e-5;
    return it;
}
inline bool shNext(thread ShIt& it, constant float4* sh, constant Uni& u, thread float& t, thread int& i, thread bool& dec, thread float& wc) {
    int n = u.shellN, nTot = 2 * n - 1;
    while (!it.end && it.ph < 11) {
        int m = it.m0 + it.ph; bool d = gmod(float(m), 2.0) < 0.5;
        if (float(m) * PI - it.s0 > u.shCut) { it.end = true; return false; }
        while (it.k < nTot && it.k < 121) {
            int kk = it.k; it.k++;
            int ii = d ? kk : nTot - 1 - kk;
            if (SHSTRIDE > 1 && ((n - 1 - (ii < n ? ii : 2 * n - 2 - ii)) % SHSTRIDE) != 0) continue;   // 軸色の時は殻を間引く（赤道の殻は残す）
            float w = sh[ii].x;
            if (d ? w > it.amp : w < -it.amp) continue;                     // この半周ではまだ届かない殻
            if (abs(w) > it.amp) { it.k = nTot; break; }                    // ここから先の殻には届かない
            float a = acos(clamp(w / max(it.amp, 1e-5), -1.0, 1.0));
            float tt = (d ? float(m) * PI + a : float(m + 1) * PI - a) - it.s0;   // 半周の中では k とともに増える
            if (tt < 0.002) continue;
            if (tt >= u.shCut) { it.end = true; return false; }
            t = tt; i = ii; dec = d; wc = w; return true;
        }
        it.ph++; it.k = 0;
    }
    it.end = true; return false;
}

// ---- 星雲（宇宙の時）：S³ に浮かぶ色のついたガス ----
//   かたまり 8 つ（中心 c、色、広がり σ）。濃さ ≈ exp(−(1 − q·c)／σ²)（1 − cos θ ≈ θ²／2 なので、距離 θ のガウス）。
//   すじ・ふさ・ちりの模様は、3 次元のノイズの箱（くり返し）を S³ の点のなめらかな式で引く（どこでもつながっている）
constant int NEBN = 8;
// 光の道ごとに、近くを通るかたまりを 4 つまで選んでおく（ほかは調べない）。かたまり k と光の道の点 p(t) の内積は c·p(t) ＝ A cos t ＋ B sin t
//   （A ＝ c·p0、B ＝ c·v）なので、刻みごとの計算は掛け算と exp だけ。lo 〜 hi：かたまりの近くを通る道のりの範囲（その外は調べない）
struct NebRay { float4 A0, B0, i0, A1, B1, i1; int cnt; float lo, hi; };
inline NebRay nebPrep(float4 p0, float4 v, constant float4* nb) {
    NebRay r; r.A0 = r.B0 = r.i0 = r.A1 = r.B1 = r.i1 = float4(0.0); r.cnt = 0; r.lo = 1e9; r.hi = -1e9;
    for (int k = 0; k < NEBN; k++) {
        float4 c = nb[2 * k]; float sg = nb[2 * k + 1].w;
        float a = dot(c, p0), b = dot(c, v), cmax = sqrt(a * a + b * b), x = (1.0 - cmax) / (sg * sg);
        if (x >= 5.0) continue;                                         // いちばん近づいても e^−5 より薄いかたまりは数えない
        float ts = atan2(b, a); if (ts < 0.0) ts += 2.0 * PI;
        float dl = acos(clamp((1.0 - 5.0 * sg * sg) / max(cmax, 1e-5), -1.0, 1.0));
        r.lo = min(r.lo, ts - dl); r.hi = max(r.hi, ts + dl);
        if (ts - dl < 0.0) r.hi = 1e9;                                    // 後ろ側にもはみ出す（反対回りの所も）
        if (ts + dl > 2.0 * PI) r.lo = 0.0;
        if (k < 4) { r.A0[k] = a; r.B0[k] = b; r.i0[k] = 1.0 / (sg * sg); } else { r.A1[k - 4] = a; r.B1[k - 4] = b; r.i1[k - 4] = 1.0 / (sg * sg); }
        r.cnt++;
    }
    r.lo = max(r.lo, 0.0);
    return r;
}
struct Neb { float3 e; float a; };                                      // 光る色（道のりあたり）・吸う割合（道のりあたり）
// 濃さ dens・色の和 e の所の、すじ・ふさ・ちりの模様（超立方体の部屋の星雲も、同じ模様で）
inline Neb nebMat(float4 q, float dens, float3 e, texture3d<float> nz) {
    constexpr sampler sm(filter::linear, address::repeat);
    Neb o;
    float3 P = q.xyz * 1.7 + q.w * float3(1.31, -0.73, 0.97);
    float4 nn = nz.sample(sm, P * 0.3);                                 // 1 回で 3 つの模様（r：大きなふさ、g：細かいすじ、b：ちり）
    float n1 = nn.r, n2 = nn.g, n3 = nn.b;
    float n = n1 * 0.6 + n2 * 0.4;
    float wisp = ss(0.40, 0.86, n); wisp *= wisp;                       // すじ・ふさ（はっきりと）
    float dust = ss(0.50, 0.72, n3);                                    // ちり（暗いすじ）
    float dd = dens * wisp;
    float3 c = e / dens;
    float3 hot = mix(c, float3(1.0, 0.95, 0.92), ss(0.45, 1.3, dd * (0.6 + 0.8 * n2)));   // 濃い所ほど白く熱く
    o.e = hot * pow(dd, 1.2) * (2.2 + 4.0 * n2 * n2);
    o.a = dd * 0.3 + dens * dust * (1.0 - wisp * 0.6) * 1.8;
    return o;
}
inline Neb nebAt(float4 q, float ct, float st, thread const NebRay& r, constant float4* nb, texture3d<float> nz) {
    float4 x0 = (1.0 - (r.A0 * ct + r.B0 * st)) * r.i0, x1 = (1.0 - (r.A1 * ct + r.B1 * st)) * r.i1;   // 8 つのかたまりまでの距離²／σ²（数えないかたまりは i ＝ 0 → 下で消す）
    float4 g0 = select(float4(0.0), exp(-x0), r.i0 > 0.0), g1 = select(float4(0.0), exp(-x1), r.i1 > 0.0);
    float dens = g0.x + g0.y + g0.z + g0.w + g1.x + g1.y + g1.z + g1.w;
    Neb o; o.e = float3(0.0); o.a = 0.0;
    if (dens < 0.015) return o;
    float3 e = nb[1].rgb * g0.x + nb[3].rgb * g0.y + nb[5].rgb * g0.z + nb[7].rgb * g0.w + nb[9].rgb * g1.x + nb[11].rgb * g1.y + nb[13].rgb * g1.z + nb[15].rgb * g1.w;
    return nebMat(q, dens, e, nz);
}
// 道のり t0 〜 t1 の間の星雲を、手前から重ねる（col・T を更新）。jit：画素ごとのずらし（刻みの縞を目立たせない）
inline void nebSeg(float t0, float t1, float4 p0, float4 v, thread const NebRay& nr, float jit, constant float4* nb, texture3d<float> nz, constant Uni& u, thread float3& col, thread float& T, thread float3& nacc, float w) {
    t0 = max(t0, nr.lo); t1 = min(t1, nr.hi);                           // かたまりの近くを通る所だけ
    if (u.neb == 0 || nr.cnt == 0 || t1 <= t0 + 1e-5 || T < 0.003) return;
    int n = clamp(int(ceil((t1 - t0) / u.nebStep)), 1, 28);
    float ds = (t1 - t0) / float(n);
    for (int i = 0; i < n; i++) {
        float t = t0 + (float(i) + jit) * ds;
        float ct = cos(t), st = sin(t); float4 q = ct * p0 + st * v;
        Neb m = nebAt(q, ct, st, nr, nb, nz);
        if (m.a <= 0.0) continue;
        float fd = exp(-t * u.fade / u.uni * 0.35);                    // 星雲は宇宙の大きさで薄くしない（遠くまで見える光）
        float3 add = T * m.e * (u.nebK * ds * fd * w); col += add; nacc += add;   // nacc：星雲の光だけ（映画の光の時は、あとでなめらかにしてから足す）
        T *= exp(-m.a * u.nebK * ds);
        if (T < 0.003) break;
    }
}
// 画素ごとの小さなずらし（でたらめ。規則のあるずらしだと斜めの縞が見える）
inline float ign(float2 p) { return fract(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453); }

// 地平球（u.xpad2 ＞ 0）：自分から π/2 より先を隠す。ふちの手前 0.2 で薄くして、遠くからじわっと現れる
inline float hzE(float t, constant Uni& u) { return u.xpad2 > 0.0 ? 1.0 - smoothstep(u.xpad2 - 0.2, u.xpad2, t) : 1.0; }
// 景色の 1 画素。split：星雲の光を nacc に分けて、景色の色からは除く（映画の光の時。星雲だけあとでなめらかにする）
inline float4 sceneMain(VOut in, constant Uni& u, constant Mk* mk, constant float4* sh, constant float4* uN, constant float4* nb, constant float4* wo, texture2d<float> atlas, texture3d<float> nz, thread float3& nacc, bool split) {
    float2 uv = in.pos.xy / u.res * 2.0 - 1.0; uv.y = -uv.y;          // Metal の画素は上から下へ
    float asp = u.res.x / u.res.y;
    float3 dir;
    if (u.lens == 0) { dir = normalize(float3(uv.x * u.tanF * asp, uv.y * u.tanF, -1.0)); }   // ふつう（ピンホール）
    else if (u.lens == 1) {                                             // 魚眼（等距離射影）：縦の半径 1 ↔ 視野の半分
        float2 sc = float2(uv.x * asp, uv.y); float r = length(sc); float ang = r * u.fovY * 0.5;
        if (ang > PI) return float4(0.01, 0.015, 0.03, 1.0);
        float2 d2 = r > 1e-6 ? sc / r : float2(0.0); dir = float3(sin(ang) * d2, -cos(ang));
    } else {                                                            // 360°（正距円筒）：横 360°・縦 180°
        float lon = uv.x * PI, lat = uv.y * PI * 0.5; dir = float3(cos(lat) * sin(lon), sin(lat), -cos(lat) * cos(lon));
    }
    float4 p0 = u.P; float4 v = normalize(dir.x * u.R + dir.y * u.U - dir.z * u.F);
    // ---- 重ねる層の t を集める ----
    Layers L;
    markersTop(p0, v, L, mk, u);
    L.te = 1e9;
    if (u.eq == 1 && (u.pic == 0 || u.picLine > 0.0)) { float te = atan2(-p0.w, v.w); if (te < 0.0) te += PI; L.te = te; }   // 赤道の膜 S²（w = 0）
    for (int j = 0; j < 10; j++) L.lt[j] = 1e9;
    L.k0 = 0.0; L.dlt = 1.0;
    L.tt = 1e9; L.tc = float3(0.0); L.ta = 0.0;
    if ((u.pic == 0 || u.picLine > 0.0) && (u.circ == 1 || u.room == 1)) tubes(p0, v, L, u, uN);
    worldHit(p0, v, L, u, wo, nz);                                      // 地面と物体の世界（テスト）
    // 光の道を φ だけ回した組 E1・E2：p(t) = cos(t−φ)·E1 + sin(t−φ)·E2、w(t) = amp·cos(t−φ)。
    //   w ＝ wc の殻との当たりでは cos(t−φ) ＝ wc／amp、sin(t−φ) ＝ ±√(1 − (wc／amp)²) なので、cos t・sin t が要らない
    float Aw = p0.w, Bw = v.w; float amp = sqrt(Aw * Aw + Bw * Bw); float phiW = atan2(Bw, Aw);
    float ia = 1.0 / max(amp, 1e-5);
    float4 E1 = (Aw * p0 + Bw * v) * ia, E2 = (-Bw * p0 + Aw * v) * ia;
    // 軽い線：アナ極のまわりの w = 一定の殻（どれも球面 S²）のうち、自分のまわりの 5 枚。殻の間は「決まった距離」（R＝1 の時の 30°）。
    //   線（網目）にかかる当たりだけを覚える（ウェブ版と同じ）
    if (u.lite == 1) {
        float dlt = PI / 6.0 / u.uni, kMax = floor(PI / dlt + 0.5) - 1.0;
        float k0 = max(1.0, min(floor(acos(clamp(p0.w, -1.0, 1.0)) / dlt + 0.5) - 2.0, kMax - 4.0));
        L.k0 = k0; L.dlt = dlt;
        for (int s = 0; s < 5; s++) {
            float kk = k0 + float(s); if (kk > kMax + 0.5) break;
            float thk = kk * dlt, wc = cos(thk), st = min(PI / 6.0, dlt / max(sin(thk), 1e-3));
            if (amp < abs(wc) + 1e-6) continue;
            float cs = clamp(wc * ia, -1.0, 1.0), dt = acos(cs), sd = sqrt(max(0.0, 1.0 - cs * cs));
            for (int k = 0; k < 2; k++) {
                float t = gmod(k == 0 ? phiW - dt : phiW + dt, 2.0 * PI);
                if (t > 0.002 && t < u.maxD) {
                    float4 q = cs * E1 + (k == 0 ? -sd : sd) * E2; float3 sp1 = normalize(q.xyz), sp = float3(dot(u.G0.xyz, sp1), dot(u.G1.xyz, sp1), dot(u.G2.xyz, sp1));
                    float sk = sin(thk);
                    float2 g = gridLineS(asin(clamp(sp.z, -1.0, 1.0)), atan2(sp.y, sp.x), length(sp.xy), st, depthW(t, u), pixFoot(t, sd * amp / max(sk, 1e-3), sk, u), u);
                    if (g.x > 0.01 || (u.glow > 0.0 && g.y > 0.02)) L.lt[s * 2 + k] = t;   // 線（か、そのまわりの光）にかかる時だけ
                }
            }
        }
    }
    // ---- 手前から重ねる：遠いほど透け（fade）、遠いほどもやに溶ける（fog）----
    //   殻を手前から 1 回だけたどり、その手前にある層を先に重ねる（ウェブ版と重なる順は同じ）。
    //   殻：w(t) = amp·cos(t − φ) なので、減る半周・増える半周ごとに殻を順にたどれば、t の順に並ぶ
    float3 col = float3(0.0); float T = 1.0; bool done = false; float3 hz = haze(dir, u.space) * (u.space == 1 ? 1.0 : u.hazeK);
    float tN = 0.0, jit = ign(in.pos.xy); NebRay nr; nr.cnt = 0; nr.lo = 0.0; nr.hi = 0.0;
#if NEB
    if (u.neb == 1) nr = nebPrep(p0, v, nb);
#endif
    float nebW = 1.0;   // 星雲：ここまで重ねた道のり・ずらし・近くを通るかたまり
    int kind, idx, lid; float nt = nextLayer(L, -1.0, -1, kind, idx, lid, u);
#if AXIS
    if (u.shell == 1) {
        // 殻の組（レインボーは w の 1 組、軸色は選んだ軸の組）を、それぞれ道のりの順に出し、いちばん手前のものから重ねる
        int n = u.shellN;
        int fam = u.shAx == 0 ? 8 : (u.shAx & 15);                     // 16 のビット：4 方向レインボー（組は 4 つ、色はレインボー）
        ShIt i0 = shInit(p0, v, 3), i1 = shInit(p0, v, 0), i2 = shInit(p0, v, 1), i3 = shInit(p0, v, 2);
        float t0_ = 1e9, t1_ = 1e9, t2_ = 1e9, t3_ = 1e9; int k0 = 0, k1 = 0, k2 = 0, k3 = 0; bool d0 = true, d1 = true, d2 = true, d3 = true; float w0 = 0.0, w1 = 0.0, w2 = 0.0, w3 = 0.0;
        if ((fam & 8) != 0 && !shNext(i0, sh, u, t0_, k0, d0, w0)) t0_ = 1e9;
        if ((fam & 1) != 0 && !shNext(i1, sh, u, t1_, k1, d1, w1)) t1_ = 1e9;
        if ((fam & 2) != 0 && !shNext(i2, sh, u, t2_, k2, d2, w2)) t2_ = 1e9;
        if ((fam & 4) != 0 && !shNext(i3, sh, u, t3_, k3, d3, w3)) t3_ = 1e9;
        int hits = 0;                                                   // 重ねた殻の枚数。組が多いと重いので、手前から決まった枚数（設定の「軸色で重ねる殻の数」、passes の上のビット）で打ち切る
        for (int guard = 0; guard < 400 && !done; guard++) {
            // いちばん手前の組（同じ道のりなら w・x・y・z の順）
            int f = 0; float t = t0_;
            if (t1_ < t) { f = 1; t = t1_; }
            if (t2_ < t) { f = 2; t = t2_; }
            if (t3_ < t) { f = 3; t = t3_; }
            if (t >= 1e8) break;
            int i = f == 0 ? k0 : f == 1 ? k1 : f == 2 ? k2 : k3;
            bool dec = f == 0 ? d0 : f == 1 ? d1 : f == 2 ? d2 : d3;
            float wc = f == 0 ? w0 : f == 1 ? w1 : f == 2 ? w2 : w3;
            float A = f == 0 ? i0.A : f == 1 ? i1.A : f == 2 ? i2.A : i3.A, B = f == 0 ? i0.B : f == 1 ? i1.B : f == 2 ? i2.B : i3.B;
            float amp = sqrt(A * A + B * B), ia = 1.0 / max(amp, 1e-5);
            int ax = f == 0 ? 3 : f - 1;
            float4 P = axPerm(p0, ax), V = axPerm(v, ax), E1 = (A * P + B * V) * ia, E2 = (-B * P + A * V) * ia;
            // この組の次の殻を用意しておく
            if (f == 0) { if (!shNext(i0, sh, u, t0_, k0, d0, w0)) t0_ = 1e9; }
            else if (f == 1) { if (!shNext(i1, sh, u, t1_, k1, d1, w1)) t1_ = 1e9; }
            else if (f == 2) { if (!shNext(i2, sh, u, t2_, k2, d2, w2)) t2_ = 1e9; }
            else { if (!shNext(i3, sh, u, t3_, k3, d3, w3)) t3_ = 1e9; }
            while (nt <= t) {                                               // この殻より手前の層を先に
                NEBSEG(tN, nt, p0, v, nr, jit, nb, nz, u, col, T, nacc, nebW); tN = max(tN, nt);
                float3 lc, le; float la; shadeLayer(kind, idx, nt, p0, v, L, mk, u, lc, la, le, atlas);
                float fs = layerFogScale(kind, idx, L, mk, u), fgL = exp(-nt * u.fog * fs), hE = hzE(nt, u), aL = la * exp(-nt * u.fade * fs) * (u.space == 1 ? fgL : 1.0) * hE; le *= hE;
                col += T * (aL * mix(lc, hz, u.space == 1 ? 0.0 : 1.0 - fgL) + le * fgL * exp(-nt * u.fade * fs)); T *= (1.0 - aL);
                nt = nextLayer(L, nt, lid, kind, idx, lid, u);
                if (T < 0.003) { done = true; break; }
            }
            if (done) break;
            NEBSEG(tN, t, p0, v, nr, jit, nb, nz, u, col, T, nacc, nebW); tN = max(tN, t);
            if (T < 0.003) { done = true; break; }
            float fadeR = clamp(1.0 - t / u.shellRange, 0.0, 1.0); fadeR *= fadeR * (3.0 - 2.0 * fadeR);   // 遠い殻ほど薄く、見える距離で 0
            fadeR *= ss(0.004, 0.04, t) * hzE(t, u);                                    // ちょうど殻の上にいる時は消す
            if (T * fadeR < 0.003) { if (t > 0.05) break; continue; }      // 目に見えないほど薄い殻は計算しない。遠いほど薄くなるだけなので、この先も全部見えない（打ち切る）
            // もやで見えなくなった殻：目印の線（もやで消さない線）が無ければ、この先の殻も全部見えない（打ち切る）。宇宙の時は透けて消え、深海の時はもやの色と同じになる
            if (u.wireFloor * clamp(log10(max(u.uni, 1.0)), 0.0, 1.0) <= 0.0 && T * fadeR * exp(-t * u.fog) < 0.004) break;
            float cs = wc * ia, sn = sqrt(max(0.0, 1.0 - cs * cs)); if (!dec) sn = -sn;
            float4 q = cs * E1 + sn * E2, vt = -sn * E1 + cs * E2;
            float3 c0 = (u.shAx == 0 || (u.shAx & 16) != 0) ? sh[i].yzw : axisShellCol(ax, i, n, u.shellLum);
            float3 cc, em; float al; shadeShell(t, fadeR, i, n, q, vt, wc, -sn * amp, hz, u, c0, axPerm(u.L0, ax), cc, al, em);
            // 4 方向レインボー：殻が 4 倍重なるので 1 枚ずつ薄く（白っぽく埋まらないように）。極に近い殻（赤・紫など）ほど濃く、赤道に近い殻ほど薄く
            //   （真ん中の緑・水色に埋もれず、極の色が前に浮き出る。平均の濃さは前と同じくらい）
            if ((u.shAx & 16) != 0) { float pk = smoothstep(0.1, 0.9, abs(wc)); al *= 0.08 + 0.72 * pk; em *= 0.12 + 0.9 * pk; }
            col += T * (al * cc + em); T *= (1.0 - al);
            if (T < 0.01) { done = true; break; }
            // 4 方向レインボーは 1 枚ずつ薄いので、手前 16 枚までで十分（奥は見た目がほとんど変わらない。重さは枚数にほぼ比例）
            if (++hits >= ((u.shAx & 16) != 0 ? min(16, max(8, u.passes >> 8)) : max(8, u.passes >> 8))) break;
        }
    }
#else
    // レインボー（w の殻の 1 組）：半周ごとに殻を順にたどる速い作り
    if (u.shell == 1) {
        int n = u.shellN; int nTot = 2 * n - 1;
        float s0 = gmod(-phiW, 2.0 * PI); if (s0 > 2.0 * PI - 1e-4) s0 -= 2.0 * PI;
        int m0 = int(floor(s0 / PI));
        bool end = amp < 1e-5;
        for (int ph = 0; ph < 11 && !end && !done; ph++) {
            int m = m0 + ph; bool dec = gmod(float(m), 2.0) < 0.5;
            if (float(m) * PI - s0 > u.shCut) break;
            for (int k = 0; k < 121; k++) {
                if (k >= nTot) break;
                int i = dec ? k : nTot - 1 - k;
                float wc = sh[i].x;
                if (dec ? wc > amp : wc < -amp) continue;                   // この半周ではまだ届かない殻
                if (abs(wc) > amp) break;                                   // ここから先の殻には届かない
                float a = acos(clamp(wc * ia, -1.0, 1.0));
                float t = (dec ? float(m) * PI + a : float(m + 1) * PI - a) - s0;   // 半周の中では k とともに増える
                if (t < 0.002) continue;
                if (t >= u.shCut) { end = true; break; }
                while (nt <= t) {                                           // この殻より手前の層を先に
                    NEBSEG(tN, nt, p0, v, nr, jit, nb, nz, u, col, T, nacc, nebW); tN = max(tN, nt);
                    float3 lc, le; float la; shadeLayer(kind, idx, nt, p0, v, L, mk, u, lc, la, le, atlas);
                    float fs = layerFogScale(kind, idx, L, mk, u), fgL = exp(-nt * u.fog * fs), hE = hzE(nt, u), aL = la * exp(-nt * u.fade * fs) * (u.space == 1 ? fgL : 1.0) * hE; le *= hE;
                    col += T * (aL * mix(lc, hz, u.space == 1 ? 0.0 : 1.0 - fgL) + le * fgL * exp(-nt * u.fade * fs)); T *= (1.0 - aL);
                    nt = nextLayer(L, nt, lid, kind, idx, lid, u);
                    if (T < 0.003) { done = true; break; }
                }
                if (done) break;
                NEBSEG(tN, t, p0, v, nr, jit, nb, nz, u, col, T, nacc, nebW); tN = max(tN, t);
                if (T < 0.003) { done = true; break; }
                float fadeR = clamp(1.0 - t / u.shellRange, 0.0, 1.0); fadeR *= fadeR * (3.0 - 2.0 * fadeR);   // 遠い殻ほど薄く、見える距離で 0
                fadeR *= ss(0.004, 0.04, t) * hzE(t, u);                                // ちょうど殻の上にいる時は消す
                if (T * fadeR < 0.003) continue;                            // 目に見えないほど薄い殻（1/255 未満）は、色を計算しない
                float cs = wc * ia, sn = sqrt(max(0.0, 1.0 - cs * cs)); if (!dec) sn = -sn;
                float4 q = cs * E1 + sn * E2, vt = -sn * E1 + cs * E2;
                float3 cc, em; float al; shadeShell(t, fadeR, i, n, q, vt, wc, -sn * amp, hz, u, sh[i].yzw, u.L0, cc, al, em);
                col += T * (al * cc + em); T *= (1.0 - al);
                if (T < 0.01) { done = true; break; }
            }
        }
    }
#endif
    while (!done && nt < 1e8) {                                             // 残りの層
        NEBSEG(tN, min(nt, u.maxD), p0, v, nr, jit, nb, nz, u, col, T, nacc, nebW); tN = max(tN, min(nt, u.maxD));
        float3 lc, le; float la; shadeLayer(kind, idx, nt, p0, v, L, mk, u, lc, la, le, atlas);
        float fs = layerFogScale(kind, idx, L, mk, u), fgL = exp(-nt * u.fog * fs), hE = hzE(nt, u), aL = la * exp(-nt * u.fade * fs) * (u.space == 1 ? fgL : 1.0) * hE; le *= hE;
        col += T * (aL * mix(lc, hz, u.space == 1 ? 0.0 : 1.0 - fgL) + le * fgL * exp(-nt * u.fade * fs)); T *= (1.0 - aL);
        nt = nextLayer(L, nt, lid, kind, idx, lid, u);
        if (T < 0.003) break;
    }
    if (!done) NEBSEG(tN, u.maxD, p0, v, nr, jit, nb, nz, u, col, T, nacc, nebW);    // 残りの星雲
    float3 bg = bgc(dir, u.space);
    if (u.space == 1 && u.band > 0.0) {                                     // 天の川（青白）と、淡い星雲（赤紫）
        float g1 = bandGlow(p0, v, float4(0.0, 1.0, 0.0, 0.0), float4(0.0, 0.0, 1.0, 0.0), 0.16);
        float g2 = bandGlow(p0, v, float4(0.7071, 0.7071, 0.0, 0.0), float4(0.0, 0.0, 0.7071, -0.7071), 0.3);
        bg += u.band * (g1 * float3(0.42, 0.46, 0.62) + g2 * float3(0.30, 0.08, 0.26));
    }
    col += T * mix(bg, hz, 1.0 - exp(-u.maxD * u.fog * (u.space == 1 ? 1.0 / u.uni : 1.0) * 0.6));   // 宇宙の時の天の川は、宇宙の大きさでもやに沈めない
    // 宇宙の時は、透けて残った割合 T をアルファに書く（あとで星を、その割合だけ足す）
    float3 cOut = split ? col - nacc : col;
    return float4(pow(max(cOut, 0.0), float3(0.9)), u.space == 1 ? T : 1.0);
}
fragment float4 fmain(VOut in [[stage_in]], constant Uni& u [[buffer(0)]], constant Mk* mk [[buffer(1)]], constant float4* sh [[buffer(2)]], constant float4* uN [[buffer(3)]], constant float4* nb [[buffer(4)]], constant float4* wo [[buffer(5)]], texture2d<float> atlas [[texture(0)]], texture3d<float> nz [[texture(1)]]) {
    float3 na = float3(0.0); return sceneMain(in, u, mk, sh, uN, nb, wo, atlas, nz, na, false);
}
struct SceneMRT { float4 c [[color(0)]]; float4 n [[color(1)]]; };
fragment SceneMRT fmainMRT(VOut in [[stage_in]], constant Uni& u [[buffer(0)]], constant Mk* mk [[buffer(1)]], constant float4* sh [[buffer(2)]], constant float4* uN [[buffer(3)]], constant float4* nb [[buffer(4)]], constant float4* wo [[buffer(5)]], texture2d<float> atlas [[texture(0)]], texture3d<float> nz [[texture(1)]]) {
    float3 na = float3(0.0); SceneMRT o; o.c = sceneMain(in, u, mk, sh, uN, nb, wo, atlas, nz, na, true); o.n = float4(max(na, 0.0), 1.0); return o;
}

// ---- 星（宇宙の時）：S³ の決まった点。自分から見える向きは 2 つ（近回り d と、反対向きの遠回り 2π − d）----
struct StarU { float4 P, R, U, F; float2 res; float tanF; float fovY; int lens; float fog; float lum; float maxD; float edr; float px; float spad0; float spad1; };
struct Star { float4 p; float4 c; };                                   // p：S³ の点、c.rgb：色、c.w：明るさ
struct SOut { float4 pos [[position]]; float sz [[point_size]]; float3 col; };
vertex SOut vstar(uint vid [[vertex_id]], constant Star* st [[buffer(0)]], constant StarU& u [[buffer(1)]]) {
    SOut o; o.pos = float4(3.0, 3.0, 0.0, 1.0); o.sz = 1.0; o.col = float3(0.0);   // 写らない時は画面の外へ
    Star s = st[vid >> 1];
    float c = clamp(dot(s.p, u.P), -1.0, 1.0); float4 w = s.p - c * u.P; float l = length(w);
    if (l < 1e-5) return o;
    w /= l; float d = acos(c);
    if ((vid & 1u) == 1u) { w = -w; d = 2.0 * PI - d; }
    if (d > u.maxD) return o;
    float3 dir = float3(dot(w, u.R), dot(w, u.U), -dot(w, u.F));
    float asp = u.res.x / u.res.y; float2 uv;
    if (u.lens == 0) { if (dir.z > -1e-3) return o; uv = float2(dir.x / (-dir.z) / (u.tanF * asp), dir.y / (-dir.z) / u.tanF); }
    else if (u.lens == 1) {
        float ang = acos(clamp(-dir.z, -1.0, 1.0)), r2 = length(dir.xy), rr = ang / (u.fovY * 0.5);
        float2 d2 = r2 > 1e-6 ? dir.xy / r2 : float2(0.0); uv = float2(d2.x * rr / asp, d2.y * rr);
    } else { uv = float2(atan2(dir.x, -dir.z) / PI, asin(clamp(dir.y, -1.0, 1.0)) / (PI * 0.5)); }
    if (abs(uv.x) > 1.05 || abs(uv.y) > 1.05) return o;
    // 明るさ：S³ では星の光が広がる球面の広さが 4π·sin²d。反対側（d ≈ π）でまた集まって明るくなる（上限つき）。遠いほどもやで少し暗く
    float sn = sin(d), b = s.c.w * min(8.0, 0.8 / max(sn * sn, 0.02)) * exp(-d * u.fog * 0.35) * u.lum;
    o.pos = float4(uv, 0.0, 1.0);
    o.sz = clamp((1.6 + 2.4 * sqrt(b)) * u.px, 1.5, 28.0);
    o.col = s.c.rgb * b;
    return o;
}
fragment float4 fstar(SOut in [[stage_in]], float2 pc [[point_coord]], constant StarU& u [[buffer(0)]]) {
    float r2 = dot(pc - 0.5, pc - 0.5) * 4.0;                           // 0 真ん中 〜 1 ふち
    float3 c = in.col * (exp(-r2 * 10.0) + 0.18 * exp(-r2 * 3.0)) * (1.0 - ss(0.7, 1.0, r2));
    return float4(min(c, float3(u.edr)), 0.0);                          // 明るい星は EDR の画面で 1 より明るく
}

// ---- 120 胞体の部屋の辺（光る線）：線分の両はしを星と同じ写し方で画面へ（近回りと遠回りの 2 つの像）。画素ごとに光の道をたどる管より、ずっと軽い ----
//   近い辺ほど太く（S³ の上で、半径 r の管は距離 d で角度 r／sin d に見える）、遠いほどもやで淡く。芯は白く、まわりはにじむ
struct ROut { float4 pos [[position]]; float3 col; float side; float hw; };
inline bool s3uv(float4 q, constant StarU& u, bool far, thread float2& uv, thread float& d) {
    float c = clamp(dot(q, u.P), -1.0, 1.0); float4 w = q - c * u.P; float l = length(w);
    if (l < 1e-5) return false;
    w /= l; d = acos(c); if (far) { w = -w; d = 2.0 * PI - d; }
    if (d > u.maxD) return false;
    float3 dir = float3(dot(w, u.R), dot(w, u.U), -dot(w, u.F));
    float asp = u.res.x / u.res.y;
    if (u.lens == 0) { if (dir.z > -1e-3) return false; uv = float2(dir.x / (-dir.z) / (u.tanF * asp), dir.y / (-dir.z) / u.tanF); }
    else if (u.lens == 1) {
        float ang = acos(clamp(-dir.z, -1.0, 1.0)), r2 = length(dir.xy), rr = ang / (u.fovY * 0.5);
        float2 d2 = r2 > 1e-6 ? dir.xy / r2 : float2(0.0); uv = float2(d2.x * rr / asp, d2.y * rr);
    } else { uv = float2(atan2(dir.x, -dir.z) / PI, asin(clamp(dir.y, -1.0, 1.0)) / (PI * 0.5)); }
    return true;
}
vertex ROut vroom(uint vid [[vertex_id]], uint iid [[instance_id]], constant float4* sg [[buffer(0)]], constant StarU& u [[buffer(1)]]) {
    ROut o; o.pos = float4(3.0, 3.0, 0.0, 1.0); o.col = float3(0.0); o.side = 0.0; o.hw = 1.0;
    uint s = (iid >> 1) * 3u; bool far = (iid & 1u) == 1u;
    float2 ua, ub; float da, db;
    if (!s3uv(sg[s], u, far, ua, da) || !s3uv(sg[s + 1u], u, far, ub, db)) return o;
    float2 hf = u.res * 0.5, pa = ua * hf, pb = ub * hf, dd = pb - pa; float L = length(dd);
    if (L > u.res.y * 0.35) return o;                                  // 画面の端をまたいで飛ぶ線分（360° レンズの継ぎ目など）は描かない
    float2 dr = L > 1e-4 ? dd / L : float2(1.0, 0.0), n = float2(-dr.y, dr.x);
    int corner = vid == 0 ? 0 : vid == 1 ? 1 : vid == 2 ? 2 : vid == 3 ? 2 : vid == 4 ? 1 : 3;
    bool atB = corner >= 2; float side = (corner == 1 || corner == 3) ? 1.0 : -1.0, dist = atB ? db : da;
    float ang = 0.007 / max(sin(dist), 0.06);
    float hw = clamp(ang * u.res.y / max(u.fovY, 0.3), 0.6, 9.0) * u.px + 1.4 * u.px;   // 管の太さ＋にじみ
    float2 p = (atB ? pb : pa) + n * side * hw + dr * (atB ? 1.0 : -1.0) * hw * 0.5;
    o.pos = float4(p / hf, 0.0, 1.0);
    float fk = exp(-dist * max(0.9, u.fog * 2.0)) * (far ? 0.3 : 1.0);   // 遠い辺ほどはっきり淡く（重なっても白く飛ばない）。反対回りの像はさらに淡く
    o.col = sg[s + 2u].rgb * fk * u.lum; o.side = side * hw; o.hw = hw;
    return o;
}
fragment float4 froom(ROut in [[stage_in]]) {
    float x = abs(in.side) / max(in.hw, 1e-3), core = exp(-x * x * 14.0), halo = exp(-x * x * 3.5) * 0.18;
    return float4(in.col * (core * 0.9 + halo), 0.0);
}

// ---- 光の仕上げ（映画のような光）：景色を明るさを切らずに持ち（HDR）、あふれる光（ブルーム）を足し、色を締める（トーンマップ）----
//   ブルーム：半分ずつ小さくしながら明るい所を集め（13 点、Jimenez 2014）、大きくしながら足し戻す（3×3 のテント）
struct PostU { float2 src; float2 dst; float thr, knee, inten, expo; float head, grain, vign, time; int first, ppad0, ppad1, ppad2; };
inline float3 toLin(float3 c) { return pow(max(c, 0.0), float3(2.2)); }   // 景色の色（画面の色）→ 光の量
inline float3 dtap(texture2d<float> src, float2 uv, float2 d, float x, float y, int first) {
    constexpr sampler sm(filter::linear, address::clamp_to_edge);
    float3 c = src.sample(sm, uv + float2(x, y) * d).rgb;
    return first == 1 ? min(toLin(c), float3(64.0)) : c;
}
fragment float4 fdown(VOut in [[stage_in]], texture2d<float> src [[texture(0)]], constant PostU& p [[buffer(0)]]) {
    float2 uv = in.pos.xy / p.dst, d = 1.0 / p.src; int f1 = p.first;
    float3 a = dtap(src, uv, d, -2, -2, f1), b = dtap(src, uv, d, 0, -2, f1), c = dtap(src, uv, d, 2, -2, f1);
    float3 e = dtap(src, uv, d, -1, -1, f1), f = dtap(src, uv, d, 1, -1, f1);
    float3 g = dtap(src, uv, d, -2, 0, f1), h = dtap(src, uv, d, 0, 0, f1), i = dtap(src, uv, d, 2, 0, f1);
    float3 j = dtap(src, uv, d, -1, 1, f1), k = dtap(src, uv, d, 1, 1, f1);
    float3 l = dtap(src, uv, d, -2, 2, f1), m = dtap(src, uv, d, 0, 2, f1), n = dtap(src, uv, d, 2, 2, f1);
    float3 o = (e + f + j + k) * 0.125 + (a + b + g + h) * 0.03125 + (b + c + h + i) * 0.03125 + (g + h + l + m) * 0.03125 + (h + i + m + n) * 0.03125;
    if (p.first == 1) {                                                 // 明るい所だけ（やわらかいしきい）
        float br = max(o.r, max(o.g, o.b)), sk = clamp(br - p.thr + p.knee, 0.0, 2.0 * p.knee);
        sk = sk * sk / (4.0 * p.knee + 1e-4);
        o *= max(sk, br - p.thr) / max(br, 1e-4);
    }
    return float4(o, 1.0);
}
fragment float4 fup(VOut in [[stage_in]], texture2d<float> src [[texture(0)]], constant PostU& p [[buffer(0)]]) {
    float2 uv = in.pos.xy / p.dst, d = 1.0 / p.src;
    float3 o = dtap(src, uv, d, -1, -1, 0) + dtap(src, uv, d, 1, -1, 0) + dtap(src, uv, d, -1, 1, 0) + dtap(src, uv, d, 1, 1, 0)
             + 2.0 * (dtap(src, uv, d, 0, -1, 0) + dtap(src, uv, d, -1, 0, 0) + dtap(src, uv, d, 1, 0, 0) + dtap(src, uv, d, 0, 1, 0)) + 4.0 * dtap(src, uv, d, 0, 0, 0);
    return float4(o / 16.0, 1.0);
}
// 色の締め：ふつうの明るさ（肩 k まで）はそのまま、白より明るい所だけやわらかく丸めて上限 top へ（色ごとに丸めるので、明るい色ほど白く熱く）。
//   景色の色はもともと画面の色で作ってあるので、ACES のように中間まで変えると平らに白っぽくなる
inline float3 shoulder(float3 x, float k, float top) { float3 e = max(x - k, 0.0); return min(x, float3(k)) + (top - k) * (1.0 - exp(-e / (top - k))); }
fragment float4 fcomp(VOut in [[stage_in]], texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]], texture2d<float> neb [[texture(2)]], constant PostU& p [[buffer(0)]]) {
    constexpr sampler sm(filter::linear, address::clamp_to_edge);
    float2 uv = in.pos.xy / p.dst, px = 1.0 / p.dst;
    // 星雲の光：刻みのざらつきを、まわり 13 点（半径 2.5 画素ほど）でならす
    const float2 ofs[12] = { float2(1, 0), float2(-1, 0), float2(0, 1), float2(0, -1), float2(0.7, 0.7), float2(-0.7, 0.7), float2(0.7, -0.7), float2(-0.7, -0.7), float2(2, 0.5), float2(-2, -0.5), float2(0.5, -2), float2(-0.5, 2) };
    float3 nc = neb.sample(sm, uv).rgb;
    for (int i = 0; i < 12; i++) nc += neb.sample(sm, uv + ofs[i] * px * 1.4).rgb;
    nc /= 13.0;
    float4 s4 = scene.sample(sm, uv); float3 sc = s4.rgb;                // 景色は粗い大きさで描いてあることがある（なめらかに広げる）
    float3 x = (toLin(sc + nc) + bloom.sample(sm, uv).rgb * p.inten) * p.expo;   // 星雲は景色と同じ画面の色で足してから、光の量へ
    float3 y = shoulder(x, 0.8, max(1.0, p.head));                     // EDR の画面では、白より明るい所を余白の分だけさらに光らせる
    float2 c = uv - 0.5; y *= 1.0 - p.vign * dot(c, c) * 1.6;           // まわりを少し暗く
    float3 g = pow(max(y, 0.0), float3(1.0 / 2.2));
    float r = fract(sin(dot(in.pos.xy + p.time * 61.7, float2(12.9898, 78.233))) * 43758.5453);
    g += (r - 0.5) * p.grain * 0.035;                                   // フィルムの粒
    return float4(g, s4.a);                                            // アルファ：透けて残った割合（あとで星を足す所）
}
"""#
