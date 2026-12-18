// Semua efek digambar di GPU oleh satu fragment shader.
// Tata letak buffer u (float4): lihat Scene.pack() di efek.swift.
let shaderSource = """
#include <metal_stdlib>
using namespace metal;

struct V { float4 pos [[position]]; float2 uv; };
vertex V vmain(uint i [[vertex_id]]) {
    float2 p = float2((i << 1) & 2, i & 2);
    V o; o.pos = float4(p * 2 - 1, 0, 1); o.uv = p; return o;
}

// ---------- noise ----------
static inline float ih(int x, int y) {
    uint n = uint(x) * 374761393u + uint(y) * 668265263u;
    n = (n ^ (n >> 13)) * 1274126177u; n ^= n >> 16;
    return float(n & 0xffffu) / 65535.0;
}
static inline float noise(float2 p) {
    float2 f = floor(p), u = p - f; int2 i = int2(f);
    u = u * u * (3 - 2 * u);
    return mix(mix(ih(i.x, i.y), ih(i.x + 1, i.y), u.x),
               mix(ih(i.x, i.y + 1), ih(i.x + 1, i.y + 1), u.x), u.y);
}
static inline float fbm(float2 p) {
    return noise(p) * 0.53 + noise(p * 2.1 + 17) * 0.28 + noise(p * 4.3 + 41) * 0.19;
}
static inline float nl(float x, int seed) {
    float f = floor(x); return mix(ih(int(f), seed), ih(int(f) + 1, seed), x - f);
}
// garis bergerigi; versi Swift-nya harus sama (untuk menempelkan cabang petir)
static float jag(float s, int seed) {
    float v = 0, l = 34, a = 1;
    for (int o = 0; o < 5; o++) { v += (nl(s / l, seed + o * 57) - 0.5) * 2 * a; l *= 0.5; a *= 0.6; }
    return v;
}

// ---------- PETIR ----------
static float3 boltLight(float d, float w, float3 hue) {
    float core = 1 - smoothstep(w * 0.45, w * 0.45 + 0.55, d);
    float g = 2.2 * w / (d + 2.2 * w);
    return float3(0.95, 0.92, 1.0) * core + float3(0.60, 0.42, 1.0) * exp(-d / (1.3 * w)) * 0.9 + hue * g * g * g * 1.1;
}
static float3 petir(float2 p, float2 S, constant float4 *u) {
    float t = u[0].z, flash = u[1].y, en = u[1].x;
    const float3 indigo = float3(0.30, 0.24, 1.0), violet = float3(0.58, 0.20, 1.0), magenta = float3(0.80, 0.32, 1.0);
    float breathe = 0.55 + 0.25 * sin(t * 1.4) + 0.1 * sin(t * 3.7) + 0.25 * en;
    float n1 = noise(float2(p.x / 95 + t * 0.13, p.y / 34 + t * 0.21));
    float n2 = noise(float2(p.x / 60 - t * 0.17 + 40, p.y / 26 - t * 0.12));
    float3 aura = mix(indigo, violet, n1) * n1 * n1 + magenta * 0.5 * n2 * n2 * n2;
    float edge = abs(p.y / S.y - 0.5) * 2;
    float3 c = aura * (0.75 + 0.95 * edge * edge) * (0.90 * breathe + 0.80 * flash);

    float f0 = 0, f1 = 0;
    int seed = int(floor(t * 14)) & 4095;
    for (int k = 0; k < 2; k++) {   // busur yang merayap terus
        float x = p.x + (k == 0 ? -0.5 : 0.5);
        float y = S.y * (0.5 + 0.24 * sin(t * 0.6 + x * 0.008)) + (noise(float2(x / 55, t * 0.9)) - 0.5) * 17
                + (noise(float2(x / 17, t * 1.9 + 9)) - 0.5) * 7 + (nl(x / 6, seed) - 0.5) * 2.6 + (nl(x / 2.6, seed + 9) - 0.5) * 1.1;
        if (k == 0) f0 = y; else f1 = y;
    }
    float d = abs(p.y - (f0 + f1) * 0.5) / sqrt(1 + (f1 - f0) * (f1 - f0));
    c += boltLight(d, 0.75, indigo) * (0.50 + 0.12 * sin(t * 5) + 0.3 * flash + 0.25 * en);

    int nb = int(u[3].y);
    for (int i = 0; i < nb; i++) {
        float4 a = u[12 + i * 2], b = u[13 + i * 2];
        float2 ab = a.zw - a.xy; float L = length(ab); float2 dir = ab / max(L, 0.01);
        float2 q = p - a.xy; float s = dot(q, dir), v = dot(q, float2(-dir.y, dir.x));
        if (abs(v) > 34 || s < -22 || s > L + 22) continue;
        float sc = clamp(s, 0.0, L), e = min(14.0, L * 0.3);
        float env = smoothstep(0.0, e, sc) * smoothstep(0.0, e, L - sc) * min(L * 0.14, 9.0);
        float g0 = jag(sc - 0.35, int(b.x)) * env, g1 = jag(sc + 0.35, int(b.x)) * env;
        float sl = (g1 - g0) / 0.7;
        float dv = abs(v - (g0 + g1) * 0.5), ds = s - sc;
        float dp = dv * mix(1 / sqrt(1 + sl * sl), 1.0, smoothstep(0.8, 5.0, dv));
        float3 hue = b.w < 0.5 ? violet : (b.w < 1.5 ? indigo : magenta);
        c += boltLight(sqrt(dp * dp + ds * ds), b.z, hue) * b.y;
    }
    return c + violet * flash * 0.10;
}

// ---------- API ----------
static float3 heatColor(float v) {
    const float  k[8] = {0.00, 0.12, 0.28, 0.45, 0.62, 0.78, 0.91, 1.00};
    const float3 c[8] = {float3(0), float3(.133,.012,.008), float3(.47,.055,.012), float3(.84,.19,.016),
                         float3(1,.44,.031), float3(1,.714,.141), float3(1,.90,.47), float3(1,.98,.87)};
    v = saturate(v); float3 r = c[0];
    for (int i = 1; i < 8; i++) r = mix(r, c[i], saturate((v - k[i-1]) / (k[i] - k[i-1])));
    return r;
}
static float3 api(float2 p, float2 S, constant float4 *u) {
    float t = u[0].w, en = u[1].x, wind = u[1].z, drift = u[1].w;
    float x = p.x, y = p.y / S.y;
    float big = noise(float2((x - drift * 1.2) / 46, t * 0.45)), mid = noise(float2((x - drift) / 15 + 70, t * 0.95));
    float h = (0.20 + 0.62 * big + 0.38 * mid) * (1 + 0.07 * sin(t * 1.7) + 0.04 * sin(t * 4.3)) + en * 0.26;
    int nt = int(u[3].x);
    for (int i = 0; i < nt; i++) { float d = (x - u[4+i].x) / 21; h += u[4+i].z * 0.62 * exp(-d * d); }
    float lean = wind * (9 + 12 * noise(float2(x / 80 - t * 0.3, 40 + t * 0.2)));
    float sx = x - lean * y * y - drift;
    float wob = (noise(float2(sx / 17, y * 1.6 - t * 1.1 + 90)) - 0.5) * 9 * y;
    float n = noise(float2((sx + wob) / 8.5, y * 2.1 - t * 1.9)) * 0.62
            + noise(float2((sx + wob) / 3.9 + 33, y * 4.2 - t * 3.3)) * 0.28
            + noise(float2((sx + wob) / 1.9 + 71, y * 8.0 - t * 5.2)) * 0.10;
    float heat = saturate(((h - y) * 1.15 + (n - 0.5) * (0.35 + 1.25 * y)) * 1.05 + 0.12);
    heat = heat * heat * (3 - 2 * heat) * (0.46 + 0.55 * n + 0.07 * (1 - y));
    float aura = (0.29 + 0.10 * en) * max(0.0, 1 - max(0.0, y - h * 0.6) * 1.35);
    return heatColor(max(heat, aura * (0.75 + 0.25 * big)));
}

// ---------- AIR ----------
static float waterH(float x, constant float *dat) {
    float f = clamp(x * 0.5, 0.0, 272.0); int i = int(f); return mix(dat[i], dat[i + 1], f - i);
}
static float caustic(float2 p, float t) {
    float2 w = float2(noise(p * 0.9 + float2(t * 0.22, 7)), noise(p * 0.9 + float2(31, -t * 0.19))) - 0.5;
    p += w * 1.5;
    float2 a = float2(p.x * 0.80 - p.y * 0.60, p.x * 0.60 + p.y * 0.80), b = float2(p.x * 0.45 + p.y * 0.89, -p.x * 0.89 + p.y * 0.45);
    float n = abs(noise(a + t * 0.30) + noise(b * 1.37 - t * 0.26 + 50) - 1.0);
    return exp(-n * 7.5);
}
static float3 air(float2 p, float2 S, constant float4 *u, constant float *dat) {
    float t = u[0].z, en = u[1].x;
    float h = waterH(p.x, dat), sl = (waterH(p.x + 2, dat) - waterH(p.x - 2, dat)) * 0.25;
    float d = (h - p.y) / sqrt(1 + sl * sl);                 // > 0 = di dalam air
    // langit malam dan ombak jauh di belakang
    float3 c = mix(float3(0.0, 0.035, 0.075), float3(0.0, 0.008, 0.03), p.y / S.y);
    float back = 21 + 2.2 * sin(p.x * 0.021 - t * 0.55) + 1.4 * sin(p.x * 0.047 + t * 0.8);
    float bd = back - p.y;
    c = mix(c, float3(0.0, 0.10, 0.23) + float3(0.0, 0.16, 0.24) * exp(-max(bd, 0.0) / 2.5), smoothstep(-0.5, 0.5, bd));
    // badan air: makin dalam makin gelap, dengan cahaya kaustik yang dibiaskan ombak
    float2 q = p + float2(sl * 16, 0);
    float depth = saturate(d / 22);
    float3 w = mix(float3(0.01, 0.40, 0.68), float3(0.002, 0.045, 0.22), sqrt(depth));
    float ca = caustic(float2(q.x / 13, q.y / 6.5 - h * 0.06), t);
    w += float3(0.20, 0.72, 0.85) * ca * (0.42 + 0.3 * en) * (1 - depth * 0.75);
    w += float3(0.10, 0.45, 0.55) * exp(-d / 3.2);
    w *= 0.92 + clamp(sl * 1.2, -0.35, 0.6);
    c = mix(c, w, smoothstep(-0.45, 0.45, d));
    // garis permukaan berkilau + buih saat ombaknya curam
    float foam = saturate(abs(sl) * 2.4 - 0.12);
    c += mix(float3(0.35, 0.85, 1.0), float3(1.0), foam) * exp(-abs(d) / (0.55 + foam * 1.3)) * (0.55 + 0.45 * noise(float2(p.x / 9 - t, 3)) + foam * 0.5);
    c += float3(0.05, 0.35, 0.55) * exp(-max(-d, 0.0) / 3.5) * 0.35;
    return c;
}

// ---------- GALAKSI ----------
static float3 stars(float2 p, float cell, float t, float seed, float r) {
    float2 g = floor(p / cell), f = p - (g + 0.5) * cell; int2 i = int2(g) + int(seed);
    float a = ih(i.x, i.y), b = ih(i.x + 91, i.y + 37), k = ih(i.x + 7, i.y + 211);
    if (k < 0.42) return 0;
    float2 o = (float2(a, b) - 0.5) * cell * 0.62;
    float d = length(f - o), tw = 0.65 + 0.35 * sin(t * (1.5 + 3 * a) + b * 40);
    float m = (k - 0.42) / 0.58; m = 0.25 + m * m * m * 1.2;
    float edge = 1 - smoothstep(cell * 0.12, cell * 0.19, d);
    float l = (1 - smoothstep(r * 0.4, r * 0.4 + 0.5, d)) + 0.32 * r * r / (d * d + r * r * 0.6) * edge;
    return mix(float3(0.65, 0.78, 1.0), float3(1.0, 0.82, 0.68), a) * l * m * tw;
}
static float3 galaksi(float2 p, float2 S, constant float4 *u) {
    float t = u[0].z, fl = u[0].w, en = u[1].x;
    float2 q = p; float shadow = 1; float3 glow = 0;
    int nt = int(u[3].x);
    for (int i = 0; i < nt; i++) {      // jari ditahan = lubang hitam yang membengkokkan cahaya
        float k = u[4+i].z; if (k < 0.01) continue;
        float2 d = p - float2(u[4+i].x, clamp(u[4+i].y, 11.0, 19.0)); float r = length(d) + 0.01, R = 7.0 * k;
        float ang = k * 30 / (r + 6) ; float cs = cos(ang), sn = sin(ang);
        float2 ro = float2(d.x * cs - d.y * sn, d.x * sn + d.y * cs) * (1 - 2.4 * R * R / (r * r + R * R));
        q += (ro - d) * exp(-r / 90);
        shadow *= smoothstep(R * 0.86, R * 1.06, r);
        float th = atan2(d.y, d.x), sw = 0.65 + 0.35 * sin(th * 2 - t * 5 + r * 0.35);
        glow += float3(1.0, 0.62, 0.28) * exp(-abs(r - R * 1.18) / 0.9) * 1.25 * k;
        float2 e = float2(d.x / 4.2, d.y); float er = length(e);       // piringan akresi mendatar
        float disc = exp(-pow((er - R * 0.72) / (R * 0.30 + 0.1), 2.0)) * smoothstep(R * 0.5, R * 1.2, abs(d.x));
        glow += mix(float3(1.0, 0.36, 0.10), float3(1.0, 0.86, 0.62), exp(-er / 5)) * disc * sw * k;
        glow += float3(0.42, 0.20, 0.62) * exp(-r / 26) * 0.35 * k;
    }
    float2 m = float2(q.x - fl * 3.2, q.y);
    float w = fbm(float2(m.x / 70, m.y / 30 + t * 0.03));
    float n = fbm(float2(m.x / 44 + w * 1.6, m.y / 19 + w * 1.2 - t * 0.04));
    float n2 = fbm(float2(m.x / 58 + 90, m.y / 24 - w + t * 0.03));
    float3 c = float3(0.012, 0.008, 0.04);
    c += float3(0.26, 0.10, 0.78) * pow(n, 2.4) * 1.15;
    c += float3(0.95, 0.22, 0.46) * pow(saturate(n * n2 * 2.2 - 0.34), 1.5) * 0.85;
    c += float3(0.05, 0.55, 0.85) * pow(saturate(n2 - 0.34), 1.4) * 1.7;
    c *= 0.55 + 0.75 * smoothstep(0.28, 0.62, w);
    c *= 1 + 0.5 * en;
    c += stars(float2(q.x - fl * 2.0, q.y), 7.5, t, 0, 0.45) * 0.7;
    c += stars(float2(q.x - fl * 5.0, q.y + 3), 12, t, 300, 0.65);
    c += stars(float2(q.x - fl * 10.0, q.y + 7), 23, t, 700, 1.0) * 1.2;
    c = c * shadow + glow;
    int nb = int(u[3].y);
    for (int i = 0; i < nb; i++) {      // bintang jatuh
        float4 a = u[12 + i * 2], b = u[13 + i * 2];
        float2 ab = a.zw - a.xy, pa = p - a.xy; float h = saturate(dot(pa, ab) / dot(ab, ab));
        float d = length(pa - ab * h);
        c += float3(0.80, 0.90, 1.0) * (exp(-d / 0.55) + 0.25 * exp(-d / 2.5)) * h * h * b.y;
    }
    return c;
}

// ---------- MUSIK ----------
static float3 hueRamp(float x) {
    float3 a = float3(0.05, 0.85, 1.0), b = float3(0.42, 0.30, 1.0), c = float3(1.0, 0.18, 0.72), d = float3(1.0, 0.52, 0.12);
    x = saturate(x) * 3;
    return x < 1 ? mix(a, b, x) : (x < 2 ? mix(b, c, x - 1) : mix(c, d, x - 2));
}
static float3 musik(float2 p, float2 S, constant float4 *u, constant float *dat) {
    float t = u[0].z, beat = u[3].w;
    const float N = 64; float cw = S.x / N, f = p.x / cw; int i0 = int(floor(f));
    float cy = S.y * 0.5; float3 c = 0;
    float shift = 0.10 * sin(t * 0.35);
    for (int k = -2; k <= 2; k++) {
        int i = i0 + k; if (i < 0 || i >= int(N)) continue;
        int b = i < 32 ? 31 - i : i - 32;                 // bass di tengah, treble di pinggir
        float v = dat[b], hh = 1.2 + v * 12.6, hw = cw * 0.31;
        float2 d = abs(p - float2((float(i) + 0.5) * cw, cy)) - float2(hw, hh) + hw;
        float sd = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - hw;
        float3 col = hueRamp(abs(float(i) + 0.5 - 32) / 32 + shift);
        float inside = 1 - smoothstep(-0.35, 0.35, sd);
        float tip = saturate(abs(p.y - cy) / max(hh, 1.0));
        c += inside * mix(col * 0.85, mix(col, float3(1), 0.55), tip * tip * v + beat * 0.15);
        c += col * exp(-max(sd, 0.0) / 2.6) * (1 - inside) * (0.10 + 0.50 * v);
    }
    float cx = abs(p.x - S.x * 0.5) / (S.x * 0.5);
    float n = noise(float2(p.x / 70 - t * 0.25, p.y / 30 + t * 0.2));
    c += hueRamp(cx + shift) * n * n * (0.10 + 0.50 * beat * exp(-cx * 1.6));
    return c;
}

// ---------- KUCING ----------
static inline float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }
static inline float seg(float2 p, float2 a, float2 b, float r0, float r1) {
    float2 pa = p - a, ba = b - a; float h = saturate(dot(pa, ba) / max(dot(ba, ba), 1e-4));
    return length(pa - ba * h) - mix(r0, r1, h);
}
static float tri(float2 p, float2 a, float2 b, float2 c) {
    float2 e0 = b - a, e1 = c - b, e2 = a - c, v0 = p - a, v1 = p - b, v2 = p - c;
    float2 q0 = v0 - e0 * saturate(dot(v0, e0) / dot(e0, e0)), q1 = v1 - e1 * saturate(dot(v1, e1) / dot(e1, e1)), q2 = v2 - e2 * saturate(dot(v2, e2) / dot(e2, e2));
    float s = sign(e0.x * e2.y - e0.y * e2.x);
    float2 d = min(min(float2(dot(q0, q0), s * (v0.x * e0.y - v0.y * e0.x)), float2(dot(q1, q1), s * (v1.x * e1.y - v1.y * e1.x))), float2(dot(q2, q2), s * (v2.x * e2.y - v2.y * e2.x)));
    return -sqrt(d.x) * sign(d.y);
}
static inline float2 rot(float2 p, float a) { float c = cos(a), s = sin(a); return float2(p.x * c - p.y * s, p.x * s + p.y * c); }
// satu lapis bulu: isi gelap + garis cahaya tipis di tepi yang warnanya mengikuti efek
static inline float3 fur(float3 c, float d, float aa, float3 tint, float lift) {
    float rim = smoothstep(-1.25, -0.15, d);
    float3 f = float3(0.030, 0.028, 0.050) + tint * (0.035 + 0.05 * lift) + tint * rim * (0.55 + 0.35 * lift);
    return mix(c, f, 1 - smoothstep(-aa, aa, d));
}
static float3 kucing(float2 p, float3 c, float3 tint, float t, constant float4 *k) {
    float4 root = k[0]; float sc = root.w;
    int ni = int(k[13].z);
    for (int i = 0; i < ni; i++) {                       // hati, Z, !, not
        float4 ic = k[14 + i]; float2 q = p - ic.xy; if (dot(q, q) > 30) continue;
        float d; float3 col;
        if (ic.z < 0.5) { float2 h = float2(abs(q.x), q.y); d = min(length(h - float2(0.85, 0.5)) - 1.05, tri(q, float2(-1.75, 0.15), float2(1.75, 0.15), float2(0, -2.1)) - 0.12); col = float3(1.0, 0.36, 0.55); }
        else if (ic.z < 1.5) { d = min(min(seg(q, float2(-1.3, 1.4), float2(1.3, 1.4), 0.35, 0.35), seg(q, float2(1.3, 1.4), float2(-1.3, -1.4), 0.35, 0.35)), seg(q, float2(-1.3, -1.4), float2(1.3, -1.4), 0.35, 0.35)); col = float3(0.85, 0.92, 1.0); }
        else if (ic.z < 2.5) { d = min(seg(q, float2(0, 2.2), float2(0, -0.3), 0.75, 0.45), length(q - float2(0, -1.9)) - 0.62); col = float3(1.0, 0.85, 0.25); }
        else { d = min(min(length((q - float2(-0.7, -1.4)) * float2(0.85, 1.1)) - 0.85, seg(q, float2(0.1, -1.3), float2(0.1, 1.9), 0.25, 0.25)), seg(q, float2(0.1, 1.9), float2(1.5, 1.0), 0.35, 0.2)); col = float3(1.0, 0.95, 0.75); }
        c = mix(c, c * 0.35, (1 - smoothstep(0.0, 2.0, d)) * ic.w);
        c = mix(c, col, (1 - smoothstep(-0.3, 0.3, d)) * ic.w);
    }
    if (abs(p.x - root.x) > 32 * sc) return c;
    float fx = (root.z < 0 ? -1.0 : 1.0) * max(abs(root.z), 0.28);
    float2 q = float2((p.x - root.x) / fx, p.y - root.y) / sc;
    float4 hip = k[1], chest = k[2], head = k[3], mood = k[10], face = k[11], ex = k[12], ex2 = k[13];
    float2 pv = float2(0, 9); float2 bq = q;             // bq = tanpa rotasi badan
    q = rot(q - pv, -mood.x) + pv;
    float aa = 0.32 / sc, br = mood.y;
    float bump = br > 0.01 ? br * 0.75 * (noise(float2(atan2(q.y - 10, q.x) * 9, 3)) + noise(q * 1.6)) : 0;

    // ekor: kurva bezier
    float2 a = k[8].xy, b = k[8].zw, e = k[9].xy, f = k[9].zw, pr = a; float tail = 1e3;
    for (int i = 1; i <= 9; i++) { float s = i / 9.0, m = 1 - s; float2 n = a*m*m*m + 3*b*m*m*s + 3*e*m*s*s + f*s*s*s; tail = min(tail, seg(q, pr, n, 1.45, 1.40) - br * 1.3); pr = n; }
    // kaki dengan sedikit tekukan
    float legs[4];
    for (int i = 0; i < 4; i++) {
        float4 l = k[4 + i]; float2 h = l.xy, g = l.zw, kn = (h + g) * 0.5 + float2(i < 2 ? -0.8 : 0.5, 0);
        legs[i] = min(min(seg(q, h, kn, 1.7, 1.45), seg(q, kn, g, 1.45, 1.2)), length((q - g - float2(0.55, -0.1)) * float2(0.85, 1.1)) - 1.3);
    }
    float body = smin(seg(q, hip.xy, chest.xy, hip.z, chest.z), seg(q, chest.xy, mix(chest.xy, head.xy, 0.6), chest.z * 0.95, 3.1), 2.0) - bump;
    float nearLeg = min(legs[1], legs[3]);
    body = smin(body, nearLeg, 1.4);
    float2 hq = rot(q - head.xy, -head.w);
    float skull = length(hq * float2(0.90, 1.06)) - head.z * 0.955;
    skull = smin(skull, length(hq - float2(0.9, -1.9)) - 3.5, 1.6) - bump * 0.5;
    float fl = mood.z; float2 up = float2(0, 1);
    float2 eL = float2(-3.5 - fl * 2.2, 8.9 - fl * 3.6), eR = float2(4.6 + fl * 1.8, 8.8 - fl * 3.6);
    float earL = tri(hq, float2(-5.2, 2.2), float2(-0.9, 4.9), eL) - 0.45, earR = tri(hq, float2(5.5, 2.0), float2(1.5, 4.9), eR) - 0.45;
    float hd = smin(skull, min(earL, earR), 0.9);

    // pisahkan dari latar: gelapkan sedikit di sekeliling + pendar lembut
    float all = min(min(min(tail, body), hd), min(legs[0], legs[2]));
    c *= mix(0.40, 1.0, smoothstep(-0.5, 5.5, all));
    c += tint * 0.16 * exp(-max(all, 0.0) / 2.2);

    c = fur(c, min(legs[0], legs[2]), aa, tint, 0.0);
    c = fur(c, tail, aa, tint, 0.3);
    c = fur(c, body, aa, tint, 0.3);
    // kalung + lonceng
    float2 nk = head.xy + float2(-1.3, -5.6);
    c = mix(c, float3(0.95, 0.22, 0.35), (1 - smoothstep(-aa, aa, seg(q, nk + float2(-2.3, 0.7), nk + float2(2.9, -0.5), 0.6, 0.6))) * step(body, 0.2));

    if (ex.w > 0.01) {                                   // perahu kertas
        float2 o = rot(bq - float2(0, 2), -mood.x) + float2(0, 2);
        float hull = max((abs(o.x) - (10.5 + o.y * 1.25)) * 0.62, abs(o.y - 0.9) - 3.0) - 0.3;
        float3 hc = mix(float3(0.78, 0.84, 0.92), float3(1.0, 0.98, 0.95), smoothstep(-2.0, 3.5, o.y));
        hc = mix(hc, float3(0.95, 0.30, 0.34), 1 - smoothstep(0.5, 0.8, abs(o.y - 2.5)));
        hc *= 0.80 + 0.20 * smoothstep(-0.3, 0.3, o.x + o.y * 0.8);
        hc = mix(float3(0.05, 0.45, 0.72), hc, smoothstep(-1.4, 0.4, o.y));
        c = mix(c, hc, (1 - smoothstep(-aa, aa, hull)) * ex.w);
    }
    if (ex.z > 0.01) {                                   // laptop mini, layarnya menerangi muka
        float base = seg(bq, float2(9.6, 1.1), float2(16.8, 1.1), 0.6, 0.6), scr = seg(bq, float2(17.0, 1.3), float2(19.6, 9.0), 0.55, 0.45);
        c += float3(0.55, 0.80, 1.0) * ex.z * 0.35 * exp(-max(length(bq - float2(14.5, 6.0)) - 1.0, 0.0) / 2.8);
        c = mix(c, float3(0.62, 0.65, 0.74), (1 - smoothstep(-aa, aa, min(base, scr))) * ex.z);
        c = mix(c, float3(0.75, 0.93, 1.0), (1 - smoothstep(-aa, aa, seg(bq, float2(16.6, 2.4), float2(18.6, 8.4), 0.3, 0.3))) * ex.z);
        c = fur(c, legs[3], aa, tint, 0.6);
    }

    c = fur(c, hd, aa, tint, 0.35);
    c = mix(c, float3(0.80, 0.36, 0.48), 0.62 * (1 - smoothstep(-aa, aa, min(tri(hq, float2(-4.2, 3.4), float2(-2.2, 4.8), mix(float2(-3.2, 3.9), eL, 0.72)), tri(hq, float2(4.5, 3.2), float2(2.6, 4.8), mix(float2(3.6, 3.9), eR, 0.72))))));
    c = mix(c, float3(1.0, 0.80, 0.25), 1 - smoothstep(-aa, aa, length(q - nk - float2(1.2, -0.9)) - 1.05));   // lonceng

    // muka
    float2 fq = hq - float2(0.9 + ex.x * 0.35, -0.35 + ex.y * 0.2);
    float open = face.z, happy = face.y;
    for (int s = -1; s <= 1; s += 2) {
        float2 o = fq - float2(s * 2.55, 0.2);
        float ball = (1 - smoothstep(0.25, 0.75, happy)) * smoothstep(0.08, 0.25, open);
        float oy = max(open, 0.12) * 1.0;
        float d = (length(o / float2(1.62, 1.80 * oy)) - 1) * 1.6 * min(1.0, oy + 0.2);
        float3 iris = mix(float3(0.62, 1.0, 0.42), float3(1.0, 0.90, 0.30), smoothstep(-1.6, 1.4, o.y));
        c += iris * 0.20 * ball * exp(-max(d, 0.0) / 0.9);
        c = mix(c, iris, (1 - smoothstep(-aa, aa, d)) * ball);
        float pw = mix(0.78, 1.05, smoothstep(1.0, 1.3, open));
        float pd = length((o - ex.xy * float2(0.32, 0.22)) / float2(pw, 1.28 * oy)) - 1;
        c = mix(c, float3(0.02, 0.02, 0.05), (1 - smoothstep(-0.3, 0.3, pd)) * ball);
        c = mix(c, float3(1), (1 - smoothstep(0.30, 0.75, length(o - float2(0.42, 0.62 * oy)))) * ball * step(0.45, open));
        float smile = abs(length(o - float2(0, -0.9)) - 1.5), sleep = abs(length(o - float2(0, 1.1)) - 1.6);   // ^ ^ atau merem
        float ln = mix(max(sleep, o.y - 0.2), max(smile, -0.5 - o.y), smoothstep(0.25, 0.75, happy));
        c = mix(c, mix(float3(0.85, 0.95, 0.60), tint, 0.25), (1 - smoothstep(0.22, 0.62, ln)) * (1 - ball));
        float2 ck = fq - float2(s * 3.9, -1.9);
        c = mix(c, float3(1.0, 0.42, 0.52), 0.65 * face.x * exp(-dot(ck, ck) / 1.1));
        for (int w = 0; w < 2; w++)                      // kumis
            c = mix(c, float3(0.85), 0.34 * (1 - smoothstep(0.0, 0.42, seg(fq, float2(s * 3.4, -1.7 - w * 0.6), float2(s * 7.4, -1.0 - w * 1.7), 0.05, 0.0))));
    }
    c = mix(c, float3(1.0, 0.52, 0.60), 1 - smoothstep(0.35, 0.85, length((fq - float2(0, -1.75)) * float2(0.8, 1.2))));
    float m = mood.w;
    if (m > 0.03) { float d = length((fq - float2(0, -3.1 - m * 0.5)) / float2(1.3 + 0.3 * m, 0.3 + 1.7 * m)) - 1; c = mix(c, float3(0.72, 0.16, 0.26), 1 - smoothstep(-0.2, 0.2, d)); }
    else { float w = min(abs(length(fq - float2(-0.75, -2.45)) - 0.75), abs(length(fq - float2(0.75, -2.45)) - 0.75)); c = mix(c, float3(0.75, 0.70, 0.78), 0.55 * (1 - smoothstep(0.1, 0.5, max(w, fq.y + 2.5)))); }

    if (ex2.y > 0.01) {                                  // headphone
        float band = max(abs(length(hq - float2(0.2, 0.3)) - 6.5) - 0.55, 1.2 - hq.y);
        float cup = min(length((hq - float2(-6.0, 0.2)) * float2(1.25, 0.8)) - 1.9, length((hq - float2(6.5, 0.2)) * float2(1.25, 0.8)) - 1.9);
        c = mix(c, float3(0.96, 0.96, 1.0), (1 - smoothstep(-aa, aa, band)) * ex2.y);
        c = mix(c, mix(float3(0.10, 0.85, 1.0), float3(1.0, 0.30, 0.70), smoothstep(-1.5, 1.5, hq.y)), (1 - smoothstep(-aa, aa, cup)) * ex2.y);
    }
    if (ex2.x > 0.01) {                                  // helm astronot
        float2 o = hq - float2(0.3, 1.3); float r = length(o) - 9.3;
        c = mix(c, c + float3(0.10, 0.18, 0.30) * (0.5 + 0.5 * smoothstep(-9.0, 0.0, r)), (1 - smoothstep(-aa, aa, r)) * ex2.x);
        c = mix(c, float3(0.86, 0.92, 1.0), (1 - smoothstep(0.1, 0.75, abs(r))) * ex2.x * 0.9);
        float arc = max(abs(length(o) - 7.5) - 0.35, 5.6 - dot(o, normalize(float2(-0.75, 0.66))) );
        c = mix(c, float3(1), (1 - smoothstep(-aa, aa, arc)) * ex2.x * 0.75);
        c = mix(c, float3(0.80, 0.84, 0.92), (1 - smoothstep(-aa, aa, seg(hq, float2(-4.2, -7.4), float2(4.8, -7.4), 0.9, 0.9))) * ex2.x);
    }
    return c;
}

fragment float4 fmain(V in [[stage_in]], constant float4 *u [[buffer(0)]], constant float *dat [[buffer(1)]]) {
    float2 S = u[0].xy, p = in.uv * S; float t = u[0].z; int fx = int(u[2].w);
    float3 c, tint;
    switch (fx) {
        case 0: c = petir(p, S, u);        tint = float3(0.85, 0.55, 1.0); break;
        case 1: c = api(p, S, u);          tint = float3(1.0, 0.55, 0.16); break;
        case 2: c = air(p, S, u, dat);     tint = float3(0.55, 0.92, 1.0); break;
        case 3: c = galaksi(p, S, u);      tint = float3(0.75, 0.82, 1.0); break;
        default: c = musik(p, S, u, dat);  tint = float3(1.0, 0.6, 0.9);
    }
    int np = int(u[3].z);
    for (int i = 0; i < np; i++) {       // percikan, bara, gelembung
        float4 k = u[52 + i]; float2 dd = p - k.xy; float d2 = dot(dd, dd);
        if (d2 > 60) continue;
        float d = sqrt(d2);
        float l = fx == 2 ? exp(-abs(d - k.z * 1.6) / 0.35) * 0.8
                          : (1 - smoothstep(k.z * 0.6, k.z * 0.6 + 0.6, d)) * 1.2 + exp(-d / (k.z * 1.7)) * 0.6;
        c += mix(tint, float3(1), fx == 2 ? 0.3 : 0.45 * (1 - saturate(d / k.z))) * l * k.w;
    }
    if (u[113].w > 0.5) c = kucing(p, c / (1 + max(0.0, max(c.r, max(c.g, c.b)) - 1)), tint, t, u + 100);
    // indikator baterai: redup saat hampir habis, aliran energi + garis level saat dicas
    c *= u[2].z;
    if (u[2].y > 0.01) {
        float lv = u[2].x * S.x, ph = fract((p.x - t * 120) / 190);
        float sweep = pow(ph, 4.0) * (1 - smoothstep(0.80, 1.0, ph)) * 1.9 * smoothstep(lv + 12, lv - 12, p.x);
        c += (c * 0.8 + float3(0.10, 0.95, 0.42) * 0.20) * sweep * u[2].y;
        float line = (1 - smoothstep(1.0, 1.6, p.y)) * smoothstep(lv + 1, lv - 1, p.x);
        c = mix(c, float3(0.15, 1.0, 0.45) * (0.55 + 0.6 * sweep), line * 0.9 * u[2].y);
    }
    c = c / (1 + max(0.0, max(c.r, max(c.g, c.b)) - 1) * 0.6);      // sorot terang tidak pecah warnanya
    c += (ih(int(in.pos.x), int(in.pos.y)) - 0.5) / 255;            // dither, gradasi halus
    return float4(saturate(c), 1);
}
"""
