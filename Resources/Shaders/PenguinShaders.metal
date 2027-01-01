// Native port of the approved shell-fur shader (pengu-blender-poc rig-poc/viewer/pocFur.ts, fur v6b)
// plus a small studio lighting model approximating the app's Stage (hemisphere + 4 directional lights,
// Neutral tone mapping, sRGB output). Compiled at runtime with MTLDevice.makeLibrary(source:).
#include <metal_stdlib>
using namespace metal;

constant float CLUMP_RANGE = 1.0 / 14.0;
// Eye patch: the length map has zero-length (bare) discs where the eyes sit. They are hidden by the open eye, but show
// as smooth skin while blinking; patchFur (0 = eyes open, 1 = closed) grows body-like fur there. UV pixel space of the
// 1024x512 maps: eye centres and fade radii.
constant float2 EYE_UV_L = float2(185.0 / 1024.0, 180.0 / 512.0);
constant float2 EYE_UV_R = float2(325.0 / 1024.0, 180.0 / 512.0);
constant float PATCH_LEN = 0.45;
static float patchLength(float texLen, float2 uv, float patchFur) {
  if (patchFur <= 0.0) return texLen;
  float2 s = float2(1024.0, 512.0);
  float dd = min(length((uv - EYE_UV_L) * s), length((uv - EYE_UV_R) * s));
  float w = (1.0 - smoothstep(30.0, 44.0, dd)) * patchFur;
  return max(texLen, PATCH_LEN * w);
}
constant float3 FLIPPER_DARK = float3(0.0262, 0.0262, 0.0343);   // dominant flipper vertex colour (linear)
constant float LINING_FADE = 0.5;

struct VIn {
  float3 pos    [[attribute(0)]];
  float3 normal [[attribute(1)]];
  float2 uv     [[attribute(2)]];
  float4 color  [[attribute(3)]];
};

struct Frame {
  float4x4 viewProj;
  float4   camPos;
  float4   keyDir;   float4 keyCol;    // xyz dir towards light, w unused; rgb*intensity
  float4   fillDir;  float4 fillCol;
  float4   rimDir;   float4 rimCol;
  float4   backDir;  float4 backCol;
  float4   hemiSky;  float4 hemiGround;  // rgb*intensity
  float4   envAmbient;                   // rgb: diffuse env approximation, w: specular env strength
  float4   misc;                         // x: mask mode
};

struct Draw {
  float4x4 model;
  float4x4 normalMat;
  float4x4 headMatrix;   // body-space head bend (only used when headRange.y > headRange.x)
  float4   headRange;    // xy
  float4   baseColor;    // linear rgb, a
  // fur
  float furLength, inset, shellCount, gravity;
  float comb, seatGravity, seatFloor, clump;
  float4 seatY;          // xy
  float4 combDir;        // xyz
  float strandScale, rootShade, tipLift, tipGrey;
  float specular, roughness, flowAlign, fragLenCut;
  float partDark, bareLift, ivoryScale, ivoryWarm;
  int   isShell, hasMaps, hasMap, useVColor;
  int   kind;            // 0 fur, 1 felt/standard, 2 eye (glossy), 3 highlight (unlit white)
  float clearcoat, pad1, pad2, blush;
  float4 tintCol;        // rgb: fur tint colour (linear), a: brightness floor
};

#define CHEEK_X 0.50
#define CHEEK_Y 1.66
#define CHEEK_Z 0.80
#define CHEEK_RX 0.2
#define CHEEK_RY 0.15
#define CHEEK_RZ 0.4

struct VOut {
  float4 position [[position]];
  float3 worldPos;
  float3 worldNormal;
  float3 furPos;
  float3 furNormal;
  float2 uv;
  float4 color;
  float3 flowConst;
  float  shellH;
  float  part;
  float  clumpMul;
};

static float headWeight(constant Draw& d, float3 p) {
  return d.headRange.y > d.headRange.x ? smoothstep(d.headRange.x, d.headRange.y, p.y) : 0.0;
}

vertex VOut vs_main(VIn in [[stage_in]],
                    uint iid [[instance_id]],
                    constant Frame& f [[buffer(1)]],
                    constant Draw& d [[buffer(2)]],
                    texture2d<float> lengthMap [[texture(0)]],
                    texture2d<float> flowMap [[texture(1)]]) {
  constexpr sampler ms(filter::linear, s_address::repeat, t_address::clamp_to_edge);
  VOut o;
  float3 position = in.pos;
  float3 normal = in.normal;
  float w = headWeight(d, position);
  float3 objNormal = normalize(mix(normal, (d.headMatrix * float4(normal, 0.0)).xyz, w));

  o.furPos = position;
  o.furNormal = normal;
  o.shellH = 0.0;
  o.uv = in.uv;
  o.part = 0.0;
  o.clumpMul = 1.0;
  float lenMul = 1.0;
  float3 flow = d.combDir.xyz;
  if (d.hasMaps != 0) {
    float4 lm = lengthMap.sample(ms, in.uv, level(0));
    lenMul = patchLength(lm.r * 1.5, in.uv, d.pad1);
    o.clumpMul = lm.g * 1.5;
    o.part = lm.b;
    flow = flowMap.sample(ms, in.uv, level(0)).rgb * 2.0 - 1.0;
  }
  o.flowConst = flow;
  float3 t = position;
  if (d.kind == 0) {
    float len = d.furLength * lenMul;
    t -= normal * d.inset * lenMul;
    if (d.isShell != 0) {
      float h = (float(iid) + 1.0) / d.shellCount;
      o.shellH = h;
      t += normal * h * len;
      float seatK = mix(d.seatGravity, 1.0, smoothstep(d.seatY.x, d.seatY.y, position.y));
      t.y -= h * h * len * d.gravity * seatK;
      float3 c = flow - normal * dot(flow, normal);
      t += c * pow(h, 1.5) * len * d.comb;
      t.y = max(t.y, min(position.y, d.seatFloor));
    }
  }
  t = mix(t, (d.headMatrix * float4(t, 1.0)).xyz, w);
  float4 wp = d.model * float4(t, 1.0);
  o.worldPos = wp.xyz;
  o.worldNormal = normalize((d.normalMat * float4(objNormal, 0.0)).xyz);
  o.color = d.useVColor != 0 ? in.color : float4(1.0);
  o.position = f.viewProj * wp;
  return o;
}

// ---- fur strands ----
static float2x2 furRot(float2 fv, float flowAlign) {
  float m = length(fv);
  float2 t = m > 1e-4 ? fv / m : float2(0.0, -1.0);
  t = normalize(mix(float2(0.0, -1.0), t, flowAlign * smoothstep(0.08, 0.35, m)));
  return float2x2(float2(-t.y, -t.x), float2(t.x, -t.y));
}

static float2 strandPlane(float2 uv, float2 gx, float2 gy, float h, float k, float2 fv, float flowAlign,
                          texture2d<float> strands, texture2d<float> clumps) {
  constexpr sampler rs(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(1));
  float4 cl = clumps.sample(rs, uv, gradient2d(gx, gy));
  float pull = k * h;
  float2 offset = (cl.rg * 2.0 - 1.0) * CLUMP_RANGE;
  float2 root = uv - offset * pull / (1.0 - pull);
  float2x2 R = furRot(fv, flowAlign);
  float s = strands.sample(rs, R * root, gradient2d(R * gx, R * gy)).r;
  s *= 1.0 - k * 0.3 * cl.a;
  return float2(s, cl.b);
}

static float3 neutralTonemap(float3 color) {
  const float startCompression = 0.8 - 0.04;
  const float desaturation = 0.15;
  float x = min(color.r, min(color.g, color.b));
  float offset = x < 0.08 ? x - 6.25 * x * x : 0.04;
  color -= offset;
  float peak = max(color.r, max(color.g, color.b));
  if (peak < startCompression) return color;
  float dd = 1.0 - startCompression;
  float newPeak = 1.0 - dd * dd / (peak + dd - startCompression);
  color *= newPeak / peak;
  float g = 1.0 - 1.0 / (desaturation * (peak - newPeak) + 1.0);
  return mix(color, float3(newPeak), g);
}

static float3 srgbEncode(float3 c) {
  c = clamp(c, 0.0, 1.0);
  return select(1.055 * pow(c, float3(1.0 / 2.4)) - 0.055, c * 12.92, c <= 0.0031308);
}

static float ggx(float3 N, float3 V, float3 L, float rough) {
  float3 H = normalize(V + L);
  float a = max(rough * rough, 0.002);
  float a2 = a * a;
  float nh = saturate(dot(N, H));
  float dn = nh * nh * (a2 - 1.0) + 1.0;
  float D = a2 / (M_PI_F * dn * dn);
  float nl = saturate(dot(N, L)), nv = saturate(dot(N, V)) + 1e-4;
  float k = a * 0.5;
  float G = (nl / (nl * (1.0 - k) + k)) * (nv / (nv * (1.0 - k) + k));
  float vh = saturate(dot(V, H));
  float F = 0.04 + 0.96 * pow(1.0 - vh, 5.0);
  return D * G * F / (4.0 * nl * nv + 1e-4);
}

// Bright studio "room" seen in glossy reflections (stand-in for three's RoomEnvironment).
static float3 envReflect(float3 R) {
  float up = saturate(R.y * 0.5 + 0.5);
  float3 base = mix(float3(0.06), float3(0.3), up);
  float win = smoothstep(0.9, 0.97, dot(normalize(R), normalize(float3(0.35, 0.75, 0.55))));
  return base + win * 4.0;
}

fragment float4 fs_main(VOut in [[stage_in]],
                        bool front [[front_facing]],
                        constant Frame& f [[buffer(1)]],
                        constant Draw& d [[buffer(2)]],
                        texture2d<float> lengthMap [[texture(0)]],
                        texture2d<float> flowMap [[texture(1)]],
                        texture2d<float> strands [[texture(2)]],
                        texture2d<float> clumps [[texture(3)]],
                        texture2d<float> albedoMap [[texture(4)]]) {
  constexpr sampler ms(filter::linear, s_address::repeat, t_address::clamp_to_edge);
  constexpr sampler albs(filter::linear, mip_filter::linear, address::repeat);

  // derivatives first (uniform control flow)
  float sc0 = d.strandScale;
  float3 dpx = dfdx(in.furPos);
  float3 dpy = dfdy(in.furPos);

  float3 albedo = d.baseColor.rgb;
  if (d.hasMap != 0) albedo *= albedoMap.sample(albs, in.uv).rgb;

  if (d.kind == 3) {
    if (f.misc.x > 0.5) return float4(0, 0, 0, 1);
    float3 c = srgbEncode(neutralTonemap(float3(1.0)));
    return float4(c, 1.0);
  }

  if (d.kind == 0) {
    float texLen = d.hasMaps != 0 ? patchLength(lengthMap.sample(ms, in.uv).r * 1.5, in.uv, d.pad1) : 1.0;
    if (d.isShell != 0) {
      float lenFade = d.fragLenCut > 0.0 ? smoothstep(d.fragLenCut, d.fragLenCut * 3.0, texLen) : 1.0;
      float3 base = albedo * in.color.rgb;
      float cream = smoothstep(0.15, 0.6, dot(base, float3(0.3333)));
      float k = d.clump * in.clumpMul * mix(1.0, 0.4, cream);
      float3 flow = d.hasMaps != 0 ? flowMap.sample(ms, in.uv).rgb * 2.0 - 1.0 : in.flowConst;
      float sc = sc0 * mix(1.0, d.ivoryScale, cream);
      float3 n = in.furNormal;
      float3 wt = pow(abs(n), float3(8.0));
      wt /= (wt.x + wt.y + wt.z);
      float3 p = in.furPos * sc;
      float3 gx = dpx * sc, gy = dpy * sc;
      float h = in.shellH;
      float2 s = float2(0.0);
      if (wt.x > 0.01) s += strandPlane(p.zy, gx.zy, gy.zy, h, k, flow.zy, d.flowAlign, strands, clumps) * wt.x;
      if (wt.y > 0.01) s += strandPlane(p.zx, gx.zx, gy.zx, h, k, flow.zx, d.flowAlign, strands, clumps) * wt.y;
      if (wt.z > 0.01) s += strandPlane(p.xy, gx.xy, gy.xy, h, k, flow.xy, d.flowAlign, strands, clumps) * wt.z;
      float sh = s.x;
      float alpha = clamp((sh - h) * 14.0 + 0.2, 0.0, 1.0) * lenFade;
      float dither = fract(52.9829189 * fract(dot(in.position.xy, float2(0.06711056, 0.00583715))));
      if (alpha <= dither) discard_fragment();
      // flipper lining (vertex colour on the flipper only): cream at the roots, dark at the tips, so it does not
      // glint as a bright fleck along the rim where the shells are seen edge-on.
      if (d.useVColor != 0 && d.hasMaps == 0) {
        base = mix(base, albedo * FLIPPER_DARK, smoothstep(0.0, LINING_FADE, in.shellH));   // = the flipper's own dark vertex colour
      }
      albedo = base;
      albedo *= mix(d.rootShade, 1.0 + d.tipLift, h);
      albedo *= mix(1.0 - d.partDark * in.part, 1.0, h);
      albedo *= 0.86 + 0.28 * sh;
      albedo *= 1.0 + 0.3 * (s.y - 0.5) * mix(1.0, 0.35, cream);
      albedo *= mix(float3(1.0), float3(1.0, 0.955, 0.87), d.ivoryWarm * cream * (0.3 + 0.7 * h));
      albedo += d.tipGrey * h * h;
    } else {
      albedo *= in.color.rgb;
      if (d.hasMaps != 0) albedo *= mix(d.bareLift, d.rootShade, smoothstep(0.0, 0.6, texLen));
      else albedo *= d.rootShade;
    }
  }

  if (f.misc.x > 0.5) return float4(0, 0, 0, 1);

  // Couple mode: the dark fur of the "her" penguin turns pink (pad2 = amount). The white belly (bright albedo) is untouched;
  // the strand shading (albedo variation) is kept by scaling the pink with the original brightness.
  if (d.kind == 0 && d.pad2 > 0.0) {
    float lum = dot(albedo, float3(0.3333));
    float dark = 1.0 - smoothstep(0.05, 0.3, lum);
    float3 pink = d.tintCol.rgb * (d.tintCol.a + 5.0 * lum);
    albedo = mix(albedo, pink, dark * d.pad2);
  }

  // FACE: cheek blush (couple mode). blush = 0 skips this block entirely.
  if (d.kind == 0 && d.blush > 0.0) {
    float3 q = in.furPos;
    float2 e = float2(abs(q.x) - CHEEK_X, q.y - CHEEK_Y);
    float m = 1.0 - smoothstep(0.0, 1.0, length(float3(e.x / CHEEK_RX, e.y / CHEEK_RY, (q.z - CHEEK_Z) / CHEEK_RZ)));
    float lum2 = dot(albedo, float3(0.3333));
    float3 bp = float3(0.95, 0.20, 0.30) * (0.35 + 1.2 * lum2);
    albedo = mix(albedo, bp, saturate(m * d.blush * 0.85));
  }

  float3 N = normalize(in.worldNormal);
  if (!front) N = -N;
  float3 V = normalize(f.camPos.xyz - in.worldPos);
  float rough = d.kind == 0 ? d.roughness : d.roughness;
  float specK = d.kind == 0 ? d.specular : 1.0;

  float3 diffuse = float3(0.0), spec = float3(0.0);
  float3 Ls[4] = { f.keyDir.xyz, f.fillDir.xyz, f.rimDir.xyz, f.backDir.xyz };
  float3 Cs[4] = { f.keyCol.rgb, f.fillCol.rgb, f.rimCol.rgb, f.backCol.rgb };
  for (int i = 0; i < 4; i++) {
    float3 L = normalize(Ls[i]);
    float nl = saturate(dot(N, L));
    diffuse += Cs[i] * nl;
    spec += Cs[i] * nl * ggx(N, V, L, rough);
  }
  float3 hemi = mix(f.hemiGround.rgb, f.hemiSky.rgb, 0.5 * N.y + 0.5);
  float3 color = albedo * (diffuse + hemi + f.envAmbient.rgb) / M_PI_F + spec * specK;
  // glossy env reflection (eyes / clearcoat), weak elsewhere
  float3 R = reflect(-V, N);
  float fres = 0.04 + 0.96 * pow(1.0 - saturate(dot(N, V)), 5.0);
  float envK = d.kind == 2 ? 1.0 : (1.0 - rough) * 0.3;
  color += envReflect(R) * fres * envK * f.envAmbient.w * specK;
  if (d.kind == 2 && d.clearcoat > 0.0) {
    color += envReflect(R) * fres * d.clearcoat * f.envAmbient.w;
  }
  return float4(srgbEncode(neutralTonemap(color)), 1.0);
}

// ---- contact shadow (premultiplied: rgb 0, alpha = coverage) ----
struct ShadowU {
  float4x4 viewProj;
  float4   geom;    // cx, cz, rx, rz
  float4   params;  // x: max alpha
};

struct ShadowOut {
  float4 position [[position]];
  float2 uv;
};

vertex ShadowOut vs_shadow(uint vid [[vertex_id]], constant ShadowU& u [[buffer(0)]]) {
  float2 c = float2((vid & 1) ? 1.0 : -1.0, (vid & 2) ? 1.0 : -1.0);
  ShadowOut o;
  o.uv = c;
  float3 wp = float3(u.geom.x + c.x * u.geom.z, 0.0, u.geom.y + c.y * u.geom.w);
  o.position = u.viewProj * float4(wp, 1.0);
  return o;
}

fragment float4 fs_shadow(ShadowOut in [[stage_in]], constant ShadowU& u [[buffer(0)]]) {
  float r = length(in.uv);
  float t = 1.0 - smoothstep(0.0, 1.0, r);
  float a = u.params.x * t * t;
  return float4(0.0, 0.0, 0.0, a);
}

// ---- sprite pass: camera-facing textured quads (props / particles from reactions), one instanced draw ----
struct SpriteInst {
  float4 posSize;   // xyz world position, w height (model units)
  float4 uvRect;    // u0 v0 u1 v1
  float4 tint;      // rgb multiply, a opacity
  float4 rotAspect; // x cos, y sin, z aspect (w/h), w flipX (+1 / -1)
};
struct SpriteU { float4x4 viewProj; float4 camPos; };
struct SpriteOut { float4 position [[position]]; float2 uv; float4 tint; };

vertex SpriteOut vs_sprite(uint vid [[vertex_id]], uint iid [[instance_id]],
                           constant SpriteU& u [[buffer(0)]], constant SpriteInst* inst [[buffer(1)]]) {
  SpriteInst s = inst[iid];
  float2 c = float2((vid & 1) ? 1.0 : -1.0, (vid & 2) ? 1.0 : -1.0);   // corner, y up
  float3 toCam = normalize(u.camPos.xyz - s.posSize.xyz);
  float3 right = normalize(cross(float3(0.0, 1.0, 0.0), toCam));
  float3 up = cross(toCam, right);
  float h = s.posSize.w, w = h * s.rotAspect.z;
  float2 q = float2(c.x * 0.5 * w, c.y * 0.5 * h);
  q = float2(q.x * s.rotAspect.x - q.y * s.rotAspect.y, q.x * s.rotAspect.y + q.y * s.rotAspect.x);
  float3 wp = s.posSize.xyz + right * q.x + up * q.y;
  SpriteOut o;
  o.position = u.viewProj * float4(wp, 1.0);
  float uu = (c.x * s.rotAspect.w + 1.0) * 0.5;
  float vv = 1.0 - (c.y + 1.0) * 0.5;
  o.uv = float2(mix(s.uvRect.x, s.uvRect.z, uu), mix(s.uvRect.y, s.uvRect.w, vv));
  o.tint = s.tint;
  return o;
}

fragment float4 fs_sprite(SpriteOut in [[stage_in]], texture2d<float> atlas [[texture(0)]]) {
  constexpr sampler sm(filter::linear, mip_filter::linear, address::clamp_to_edge);
  float4 t = atlas.sample(sm, in.uv);               // premultiplied display colour
  return float4(t.rgb * in.tint.rgb * in.tint.a, t.a * in.tint.a);
}

// ---- outfit pass: procedural 3D accessories (hats, glasses, scarf ...), skinned like the fur body ----
// Same Frame lights, wrap lighting + rim for cloth, glossy GGX for plastic / metal, env reflection for glass.
struct OVIn {
  float3 pos    [[attribute(0)]];
  float3 normal [[attribute(1)]];
  float2 uv     [[attribute(2)]];
  float4 color  [[attribute(3)]];   // linear rgb, alpha
  float4 color2 [[attribute(4)]];   // second colour rgb, w = skin weight (0 body, 1 head)
  float4 params [[attribute(5)]];   // x material, y glow flag, z pattern, w pattern count
};

struct ODraw {
  float4x4 item;        // rest-space item transform (secondary-motion sway about a pivot)
  float4x4 model;       // body_mesh world matrix
  float4x4 normalMat;
  float4x4 headMatrix;  // body-space head bend (same as the fur body uses)
  float4   fx;          // x fade (alpha), y glow (0...1), z time, w fade scale
  float4   anchor;      // xyz fade-scale anchor (rest space)
};

struct OOut {
  float4 position [[position]];
  float3 worldPos;
  float3 worldNormal;
  float2 uv;
  float4 color;
  float4 color2;
  float4 params;
};

vertex OOut vs_outfit(OVIn in [[stage_in]], constant Frame& f [[buffer(1)]], constant ODraw& d [[buffer(2)]]) {
  float3 p = (d.item * float4(in.pos, 1.0)).xyz;
  float3 n = (d.item * float4(in.normal, 0.0)).xyz;
  p = d.anchor.xyz + (p - d.anchor.xyz) * d.fx.w;
  float w = in.color2.w;
  float3 pb = mix(p, (d.headMatrix * float4(p, 1.0)).xyz, w);
  float3 nb = normalize(mix(n, (d.headMatrix * float4(n, 0.0)).xyz, w));
  OOut o;
  float4 wp = d.model * float4(pb, 1.0);
  o.worldPos = wp.xyz;
  o.worldNormal = normalize((d.normalMat * float4(nb, 0.0)).xyz);
  o.uv = in.uv;
  o.color = in.color;
  o.color2 = in.color2;
  o.params = in.params;
  o.position = f.viewProj * wp;
  return o;
}

static float oHash(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }

// V-shaped knit stitches: returns a shade around 1.
static float knitShade(float2 q) {
  float2 c = fract(q);
  float v = fract(q.y + abs(c.x - 0.5) * 0.9);
  float s = smoothstep(0.0, 0.45, v) * (1.0 - smoothstep(0.55, 1.0, v));
  return 0.80 + 0.30 * s;
}

fragment float4 fs_outfit(OOut in [[stage_in]], bool front [[front_facing]],
                          constant Frame& f [[buffer(1)]], constant ODraw& d [[buffer(2)]]) {
  int mat = int(in.params.x + 0.5);
  int pat = int(in.params.z + 0.5);
  float cnt = in.params.w;
  float2 uv = in.uv;
  float fade = d.fx.x;
  if (fade < 0.999 && mat != 4) {
    float ign = fract(52.9829189 * fract(dot(in.position.xy, float2(0.06711056, 0.00583715))));
    if (fade <= ign) discard_fragment();
  }
  float3 base = in.color.rgb;
  float alpha = in.color.a;
  float shade = 1.0;
  float rough = 0.9, spec = 0.0, envK = 0.0, wrap = 0.45, rimK = 0.18, sheen = 0.0;
  float fuzz = 0.0;

  // ---- procedural pattern ----
  if (pat == 1) {                                     // knit ribs around (u), fine stitches
    float rib = 0.5 + 0.5 * cos(uv.x * cnt * 6.2831853);
    shade *= 0.72 + 0.34 * rib;
    shade *= knitShade(float2(uv.x * cnt * 1.0, uv.y * 46.0));
  } else if (pat == 2) {                              // stripes along v
    float band = step(0.5, fract(uv.y * cnt));
    float edge = smoothstep(0.0, 0.03, abs(fract(uv.y * cnt * 2.0) - 0.0));
    base = mix(base, in.color2.rgb, band);
    shade *= knitShade(float2(uv.x * 14.0, uv.y * cnt * 9.0));
    shade *= 0.94 + 0.06 * edge;
  } else if (pat == 3) {                              // party hat: pink / cream / purple spiral + confetti
    float s = fract(uv.x * cnt + uv.y * 2.2);
    float3 pink = float3(0.80, 0.17, 0.33), cream = float3(0.96, 0.86, 0.68), purple = float3(0.20, 0.08, 0.60);
    base = s < 0.34 ? pink : (s < 0.67 ? cream : purple);
    float2 g = float2(uv.x * cnt * 3.0 + uv.y * 4.0, uv.y * 14.0);
    float2 cell = floor(g), fp = fract(g) - 0.5;
    float h = oHash(cell);
    float dotm = h > 0.72 ? (1.0 - smoothstep(0.10, 0.16, length(fp))) : 0.0;
    float3 conf = h > 0.9 ? float3(1.0, 0.8, 0.2) : (h > 0.8 ? float3(0.3, 0.8, 0.8) : float3(1.0));
    base = mix(base, conf, dotm * 0.85);
  } else if (pat == 4) {                              // polka dots
    float2 g = float2(uv.x * cnt * 2.0, uv.y * cnt * 1.2);
    float2 fp = fract(g) - 0.5;
    float dm = 1.0 - smoothstep(0.25, 0.31, length(fp));
    base = mix(base, in.color2.rgb, dm);
  } else if (pat == 5) {                              // canvas weave
    // filtered weave: fades out once a cell gets smaller than ~6 px so it can never alias / moire
    float fw = max(length(float2(dfdx(uv.x), dfdy(uv.x))), length(float2(dfdx(uv.y), dfdy(uv.y)))) * cnt;
    float aa = 1.0 - smoothstep(0.06, 0.16, fw);
    float wv = 0.5 + 0.5 * sin(uv.x * cnt * 6.2831853) * sin(uv.y * cnt * 6.2831853);
    shade *= 1.0 - aa * 0.14 * (1.0 - wv);
  } else if (pat == 6) {                              // plain knit
    shade *= knitShade(float2(uv.x * 20.0, uv.y * 20.0));
  }

  // ---- material ----
  float glowAmt = 0.0;
  if (mat == 1) { rough = 0.32; spec = 0.5; envK = 0.35; wrap = 0.2; rimK = 0.1; }
  else if (mat == 2) { rough = 0.22; spec = 1.0; envK = 0.9; wrap = 0.0; rimK = 0.0; }
  else if (mat == 3) { rough = 0.28; spec = 1.0; envK = 1.0; wrap = 0.0; rimK = 0.0; }
  else if (mat == 4) { rough = 0.08; spec = 1.0; envK = 1.0; wrap = 0.0; rimK = 0.0; }
  else if (mat == 5) { glowAmt = in.params.y; }
  else if (mat == 6) { fuzz = 1.0; rimK = 0.5; wrap = 0.6; shade *= 0.82 + 0.3 * oHash(floor(uv * float2(90.0, 50.0))); }
  else if (mat == 7) { rimK = 0.12; wrap = 0.35; }

  if (f.misc.x > 0.5) return float4(0, 0, 0, 1);

  float3 N = normalize(in.worldNormal);
  if (!front) N = -N;
  float3 V = normalize(f.camPos.xyz - in.worldPos);
  float nv = saturate(dot(N, V));

  float3 diffuse = float3(0.0), sp = float3(0.0);
  float3 Ls[4] = { f.keyDir.xyz, f.fillDir.xyz, f.rimDir.xyz, f.backDir.xyz };
  float3 Cs[4] = { f.keyCol.rgb, f.fillCol.rgb, f.rimCol.rgb, f.backCol.rgb };
  for (int i = 0; i < 4; i++) {
    float3 L = normalize(Ls[i]);
    float ndl = dot(N, L);
    float nl = saturate((ndl + wrap) / (1.0 + wrap));
    diffuse += Cs[i] * nl;
    if (spec > 0.0) sp += Cs[i] * saturate(ndl) * ggx(N, V, L, rough);
  }
  float3 hemi = mix(f.hemiGround.rgb, f.hemiSky.rgb, 0.5 * N.y + 0.5);
  float3 albedo = base * shade;
  float3 color;
  if (mat == 3) {
    color = albedo * (diffuse + hemi + f.envAmbient.rgb) * 0.5 / M_PI_F;
  } else {
    color = albedo * (diffuse + hemi + f.envAmbient.rgb) / M_PI_F;
  }
  float fres = 0.04 + 0.96 * pow(1.0 - nv, 5.0);
  float3 R = reflect(-V, N);
  if (mat == 3) color += envReflect(R) * albedo * envK * 1.0 * f.envAmbient.w + sp * albedo * 1.5;
  else color += sp * spec + envReflect(R) * fres * envK * f.envAmbient.w;
  // soft sheen / fuzz rim (cloth catches grazing light)
  float rim = pow(1.0 - nv, 2.5);
  color += albedo * rim * rimK * (f.keyCol.rgb + f.fillCol.rgb) * 0.35;
  if (fuzz > 0.0) color += float3(0.18) * rim * albedo;
  if (mat == 5) color = albedo * (0.6 + 2.2 * d.fx.y * glowAmt);
  if (mat == 4) {
    // glass: tinted body + reflections; alpha grows with the fresnel term
    // sky gradient + a diagonal glint across the lens (lens uv: u around the centre, v radial)
    float ga = uv.x * 6.2831853;
    float2 lp = float2(cos(ga), sin(ga)) * uv.y;
    float glint = 1.0 - smoothstep(0.03, 0.10, abs(lp.x * 0.7 + lp.y * 0.7 - 0.38));
    glint += 0.6 * (1.0 - smoothstep(0.02, 0.06, abs(lp.x * 0.7 + lp.y * 0.7 - 0.62)));
    float3 sky = mix(float3(0.10, 0.15, 0.26), float3(0.62, 0.76, 0.95), saturate(R.y * 0.9 + 0.35));
    float3 c = base * (diffuse + hemi) * 0.08 / M_PI_F * alpha + sp + envReflect(R) * (fres + 0.06) * f.envAmbient.w * (0.4 + 0.6 * alpha)
             + sky * (0.10 + 0.25 * fres) * alpha + float3(0.9, 0.95, 1.0) * glint * (0.06 + 0.22 * alpha) * saturate(uv.y * 1.6);
    float a = saturate(alpha + fres * 0.6 + length(sp) * 0.5 + glint * 0.18) * fade;
    float3 outc = srgbEncode(neutralTonemap(c));
    return float4(outc * a, a);
  }
  return float4(srgbEncode(neutralTonemap(color)), 1.0);
}
