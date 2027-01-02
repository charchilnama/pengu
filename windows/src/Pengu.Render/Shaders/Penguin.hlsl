// HLSL port of Resources/Shaders/PenguinShaders.metal (main fur/standard pass and the contact shadow).
// The Metal file is the reference: keep this one in step with it. Sprite and outfit passes are ported in phase 5.
// Matrices are column_major (the default) and uploaded in Swift simd / Pengu.Core.Mat4 column order: mul(M, v) = M * v.
#pragma pack_matrix(column_major)

static const float PI_F = 3.14159265358979;
static const float CLUMP_RANGE = 1.0 / 14.0;
static const float2 EYE_UV_L = float2(185.0 / 1024.0, 180.0 / 512.0);
static const float2 EYE_UV_R = float2(325.0 / 1024.0, 180.0 / 512.0);
static const float PATCH_LEN = 0.45;
static const float3 FLIPPER_DARK = float3(0.0262, 0.0262, 0.0343);
static const float LINING_FADE = 0.5;
#define CHEEK_X 0.50
#define CHEEK_Y 1.66
#define CHEEK_Z 0.80
#define CHEEK_RX 0.2
#define CHEEK_RY 0.15
#define CHEEK_RZ 0.4

float patchLength(float texLen, float2 uv, float patchFur) {
  if (patchFur <= 0.0) return texLen;
  float2 s = float2(1024.0, 512.0);
  float dd = min(length((uv - EYE_UV_L) * s), length((uv - EYE_UV_R) * s));
  float w = (1.0 - smoothstep(30.0, 44.0, dd)) * patchFur;
  return max(texLen, PATCH_LEN * w);
}

cbuffer FrameCB : register(b1) {
  float4x4 viewProj;
  float4 camPos;
  float4 keyDir;  float4 keyCol;
  float4 fillDir; float4 fillCol;
  float4 rimDir;  float4 rimCol;
  float4 backDir; float4 backCol;
  float4 hemiSky; float4 hemiGround;
  float4 envAmbient;
  float4 misc;
};

cbuffer DrawCB : register(b2) {
  float4x4 model;
  float4x4 normalMat;
  float4x4 headMatrix;
  float4 headRange;
  float4 baseColor;
  float furLength; float inset; float shellCount; float gravity;
  float comb; float seatGravity; float seatFloor; float clump;
  float4 seatY;
  float4 combDir;
  float strandScale; float rootShade; float tipLift; float tipGrey;
  float specular; float roughness; float flowAlign; float fragLenCut;
  float partDark; float bareLift; float ivoryScale; float ivoryWarm;
  int isShell; int hasMaps; int hasMap; int useVColor;
  int kind; float clearcoat; float pad1; float furPink;
  float blush; float pad2; float pad3; float pad4;
  float4 tintCol;        // rgb: pink fur tint (linear), a: brightness floor
};

Texture2D lengthMap : register(t0);
Texture2D flowMap   : register(t1);
Texture2D strands   : register(t2);
Texture2D clumps    : register(t3);
Texture2D albedoMap : register(t4);
SamplerState sMap    : register(s0);  // linear, u repeat, v clamp, no mips   (Metal: ms)
SamplerState sStrand : register(s1);  // linear + linear mips, repeat          (Metal: rs)
SamplerState sAlbedo : register(s2);  // linear + linear mips, repeat          (Metal: albs)

struct VIn {
  float3 pos    : POSITION;
  float3 normal : NORMAL;
  float2 uv     : TEXCOORD0;
  float4 color  : COLOR0;
  uint   iid    : SV_InstanceID;
};

struct VOut {
  float4 position    : SV_Position;
  float3 worldPos    : TEXCOORD0;
  float3 worldNormal : TEXCOORD1;
  float3 furPos      : TEXCOORD2;
  float3 furNormal   : TEXCOORD3;
  float2 uv          : TEXCOORD4;
  float4 color       : TEXCOORD5;
  float3 flowConst   : TEXCOORD6;
  float  shellH      : TEXCOORD7;
  float  part        : TEXCOORD8;
  float  clumpMul    : TEXCOORD9;
};

float headWeight(float3 p) {
  return headRange.y > headRange.x ? smoothstep(headRange.x, headRange.y, p.y) : 0.0;
}

VOut vs_main(VIn i) {
  VOut o;
  float3 position = i.pos;
  float3 normal = i.normal;
  float w = headWeight(position);
  float3 objNormal = normalize(lerp(normal, mul(headMatrix, float4(normal, 0.0)).xyz, w));

  o.furPos = position;
  o.furNormal = normal;
  o.shellH = 0.0;
  o.uv = i.uv;
  o.part = 0.0;
  o.clumpMul = 1.0;
  float lenMul = 1.0;
  float3 flow = combDir.xyz;
  if (hasMaps != 0) {
    float4 lm = lengthMap.SampleLevel(sMap, i.uv, 0);
    lenMul = patchLength(lm.r * 1.5, i.uv, pad1);
    o.clumpMul = lm.g * 1.5;
    o.part = lm.b;
    flow = flowMap.SampleLevel(sMap, i.uv, 0).rgb * 2.0 - 1.0;
  }
  o.flowConst = flow;
  float3 t = position;
  if (kind == 0) {
    float len = furLength * lenMul;
    t -= normal * inset * lenMul;
    if (isShell != 0) {
      float h = (float(i.iid) + 1.0) / shellCount;
      o.shellH = h;
      t += normal * h * len;
      float seatK = lerp(seatGravity, 1.0, smoothstep(seatY.x, seatY.y, position.y));
      t.y -= h * h * len * gravity * seatK;
      float3 c = flow - normal * dot(flow, normal);
      t += c * pow(h, 1.5) * len * comb;
      t.y = max(t.y, min(position.y, seatFloor));
    }
  }
  t = lerp(t, mul(headMatrix, float4(t, 1.0)).xyz, w);
  float4 wp = mul(model, float4(t, 1.0));
  o.worldPos = wp.xyz;
  o.worldNormal = normalize(mul(normalMat, float4(objNormal, 0.0)).xyz);
  o.color = useVColor != 0 ? i.color : float4(1.0, 1.0, 1.0, 1.0);
  o.position = mul(viewProj, wp);
  return o;
}

// ---- fur strands ----
// Metal float2x2(c0, c1) takes COLUMNS; R * v = c0 * v.x + c1 * v.y. Kept as two explicit columns here.
void furRot(float2 fv, float align, out float2 c0, out float2 c1) {
  float m = length(fv);
  float2 t = m > 1e-4 ? fv / m : float2(0.0, -1.0);
  t = normalize(lerp(float2(0.0, -1.0), t, align * smoothstep(0.08, 0.35, m)));
  c0 = float2(-t.y, -t.x);
  c1 = float2(t.x, -t.y);
}
float2 rot2(float2 c0, float2 c1, float2 v) { return c0 * v.x + c1 * v.y; }

float2 strandPlane(float2 uv, float2 gx, float2 gy, float h, float k, float2 fv, float align) {
  float4 cl = clumps.SampleGrad(sStrand, uv, gx, gy);
  float pull = k * h;
  float2 offset = (cl.rg * 2.0 - 1.0) * CLUMP_RANGE;
  float2 root = uv - offset * pull / (1.0 - pull);
  float2 c0, c1;
  furRot(fv, align, c0, c1);
  float s = strands.SampleGrad(sStrand, rot2(c0, c1, root), rot2(c0, c1, gx), rot2(c0, c1, gy)).r;
  s *= 1.0 - k * 0.3 * cl.a;
  return float2(s, cl.b);
}

float3 neutralTonemap(float3 color) {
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
  return lerp(color, float3(newPeak, newPeak, newPeak), g);
}

float3 srgbEncode(float3 c) {
  c = clamp(c, 0.0, 1.0);
  float3 hi = 1.055 * pow(c, 1.0 / 2.4) - 0.055;
  float3 lo = c * 12.92;
  return lerp(hi, lo, step(c, 0.0031308));   // c <= 0.0031308 ? lo : hi (Metal select)
}

float ggx(float3 N, float3 V, float3 L, float rough) {
  float3 H = normalize(V + L);
  float a = max(rough * rough, 0.002);
  float a2 = a * a;
  float nh = saturate(dot(N, H));
  float dn = nh * nh * (a2 - 1.0) + 1.0;
  float D = a2 / (PI_F * dn * dn);
  float nl = saturate(dot(N, L)), nv = saturate(dot(N, V)) + 1e-4;
  float k = a * 0.5;
  float G = (nl / (nl * (1.0 - k) + k)) * (nv / (nv * (1.0 - k) + k));
  float vh = saturate(dot(V, H));
  float F = 0.04 + 0.96 * pow(1.0 - vh, 5.0);
  return D * G * F / (4.0 * nl * nv + 1e-4);
}

float3 envReflect(float3 R) {
  float up = saturate(R.y * 0.5 + 0.5);
  float3 base = lerp(float3(0.06, 0.06, 0.06), float3(0.3, 0.3, 0.3), up);
  float win = smoothstep(0.9, 0.97, dot(normalize(R), normalize(float3(0.35, 0.75, 0.55))));
  return base + win * 4.0;
}

float4 fs_main(VOut i, bool front : SV_IsFrontFace) : SV_Target {
  // derivatives first (uniform control flow)
  float sc0 = strandScale;
  float3 dpx = ddx(i.furPos);
  float3 dpy = ddy(i.furPos);

  float3 albedo = baseColor.rgb;
  if (hasMap != 0) albedo *= albedoMap.Sample(sAlbedo, i.uv).rgb;

  if (kind == 3) {
    if (misc.x > 0.5) return float4(0, 0, 0, 1);
    float3 c = srgbEncode(neutralTonemap(float3(1.0, 1.0, 1.0)));
    return float4(c, 1.0);
  }

  if (kind == 0) {
    float texLen = hasMaps != 0 ? patchLength(lengthMap.Sample(sMap, i.uv).r * 1.5, i.uv, pad1) : 1.0;
    if (isShell != 0) {
      float lenFade = fragLenCut > 0.0 ? smoothstep(fragLenCut, fragLenCut * 3.0, texLen) : 1.0;
      float3 base = albedo * i.color.rgb;
      float cream = smoothstep(0.15, 0.6, dot(base, float3(0.3333, 0.3333, 0.3333)));
      float k = clump * i.clumpMul * lerp(1.0, 0.4, cream);
      float3 flow = hasMaps != 0 ? flowMap.Sample(sMap, i.uv).rgb * 2.0 - 1.0 : i.flowConst;
      float sc = sc0 * lerp(1.0, ivoryScale, cream);
      float3 n = i.furNormal;
      float3 wt = pow(abs(n), 8.0);
      wt /= (wt.x + wt.y + wt.z);
      float3 p = i.furPos * sc;
      float3 gx = dpx * sc, gy = dpy * sc;
      float h = i.shellH;
      float2 s = float2(0.0, 0.0);
      if (wt.x > 0.01) s += strandPlane(p.zy, gx.zy, gy.zy, h, k, flow.zy, flowAlign) * wt.x;
      if (wt.y > 0.01) s += strandPlane(p.zx, gx.zx, gy.zx, h, k, flow.zx, flowAlign) * wt.y;
      if (wt.z > 0.01) s += strandPlane(p.xy, gx.xy, gy.xy, h, k, flow.xy, flowAlign) * wt.z;
      float sh = s.x;
      float alpha = clamp((sh - h) * 14.0 + 0.2, 0.0, 1.0) * lenFade;
      float dither = frac(52.9829189 * frac(dot(i.position.xy, float2(0.06711056, 0.00583715))));
      if (alpha <= dither) discard;
      if (useVColor != 0 && hasMaps == 0) {
        base = lerp(base, albedo * FLIPPER_DARK, smoothstep(0.0, LINING_FADE, i.shellH));
      }
      albedo = base;
      albedo *= lerp(rootShade, 1.0 + tipLift, h);
      albedo *= lerp(1.0 - partDark * i.part, 1.0, h);
      albedo *= 0.86 + 0.28 * sh;
      albedo *= 1.0 + 0.3 * (s.y - 0.5) * lerp(1.0, 0.35, cream);
      albedo *= lerp(float3(1.0, 1.0, 1.0), float3(1.0, 0.955, 0.87), ivoryWarm * cream * (0.3 + 0.7 * h));
      albedo += tipGrey * h * h;
    } else {
      albedo *= i.color.rgb;
      if (hasMaps != 0) albedo *= lerp(bareLift, rootShade, smoothstep(0.0, 0.6, texLen));
      else albedo *= rootShade;
    }
  }

  if (misc.x > 0.5) return float4(0, 0, 0, 1);

  // Couple mode: the dark fur of the "her" penguin turns pink. The white belly (bright albedo) is untouched; the strand
  // shading (albedo variation) is kept by scaling the pink with the original brightness.
  if (kind == 0 && furPink > 0.0) {
    float lum = dot(albedo, float3(0.3333, 0.3333, 0.3333));
    float dark = 1.0 - smoothstep(0.05, 0.3, lum);
    float3 pink = tintCol.rgb * (tintCol.a + 5.0 * lum);
    albedo = lerp(albedo, pink, dark * furPink);
  }

  // FACE: cheek blush (couple mode). blush = 0 skips this block entirely.
  if (kind == 0 && blush > 0.0) {
    float3 q = i.furPos;
    float2 e = float2(abs(q.x) - CHEEK_X, q.y - CHEEK_Y);
    float m = 1.0 - smoothstep(0.0, 1.0, length(float3(e.x / CHEEK_RX, e.y / CHEEK_RY, (q.z - CHEEK_Z) / CHEEK_RZ)));
    float lum2 = dot(albedo, float3(0.3333, 0.3333, 0.3333));
    float3 bp = float3(0.95, 0.20, 0.30) * (0.35 + 1.2 * lum2);
    albedo = lerp(albedo, bp, saturate(m * blush * 0.85));
  }

  float3 N = normalize(i.worldNormal);
  if (!front) N = -N;
  float3 V = normalize(camPos.xyz - i.worldPos);
  float rough = roughness;
  float specK = kind == 0 ? specular : 1.0;

  float3 diffuse = float3(0.0, 0.0, 0.0), spec = float3(0.0, 0.0, 0.0);
  float3 Ls[4] = { keyDir.xyz, fillDir.xyz, rimDir.xyz, backDir.xyz };
  float3 Cs[4] = { keyCol.rgb, fillCol.rgb, rimCol.rgb, backCol.rgb };
  [unroll] for (int li = 0; li < 4; li++) {
    float3 L = normalize(Ls[li]);
    float nl = saturate(dot(N, L));
    diffuse += Cs[li] * nl;
    spec += Cs[li] * nl * ggx(N, V, L, rough);
  }
  float3 hemi = lerp(hemiGround.rgb, hemiSky.rgb, 0.5 * N.y + 0.5);
  float3 color = albedo * (diffuse + hemi + envAmbient.rgb) / PI_F + spec * specK;
  float3 R = reflect(-V, N);
  float fres = 0.04 + 0.96 * pow(1.0 - saturate(dot(N, V)), 5.0);
  float envK = kind == 2 ? 1.0 : (1.0 - rough) * 0.3;
  color += envReflect(R) * fres * envK * envAmbient.w * specK;
  if (kind == 2 && clearcoat > 0.0) {
    color += envReflect(R) * fres * clearcoat * envAmbient.w;
  }
  return float4(srgbEncode(neutralTonemap(color)), 1.0);
}

// ---- contact shadow (premultiplied: rgb 0, alpha = coverage) ----
cbuffer ShadowCB : register(b0) {
  float4x4 sViewProj;
  float4 sGeom;    // cx, cz, rx, rz
  float4 sParams;  // x: max alpha
};

struct ShadowOut {
  float4 position : SV_Position;
  float2 uv : TEXCOORD0;
};

ShadowOut vs_shadow(uint vid : SV_VertexID) {
  float2 c = float2((vid & 1) ? 1.0 : -1.0, (vid & 2) ? 1.0 : -1.0);
  ShadowOut o;
  o.uv = c;
  float3 wp = float3(sGeom.x + c.x * sGeom.z, 0.0, sGeom.y + c.y * sGeom.w);
  o.position = mul(sViewProj, float4(wp, 1.0));
  return o;
}

float4 fs_shadow(ShadowOut i) : SV_Target {
  float r = length(i.uv);
  float t = 1.0 - smoothstep(0.0, 1.0, r);
  float a = sParams.x * t * t;
  return float4(0.0, 0.0, 0.0, a);
}
