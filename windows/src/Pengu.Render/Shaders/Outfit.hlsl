// HLSL port of the outfit pass in Resources/Shaders/PenguinShaders.metal (vs_outfit / fs_outfit): procedural 3D
// accessories (hats, glasses, scarf ...), skinned like the fur body. Same Frame lights, wrap lighting + rim for cloth,
// glossy GGX for plastic / metal, env reflection for glass.
// Compiled APPENDED to Penguin.hlsl (it reuses FrameCB, ggx, envReflect, neutralTonemap, srgbEncode, PI_F).
// ODraw sits at b3 because Penguin.hlsl already declares DrawCB at b2 (Metal: buffer(2)).

cbuffer ODrawCB : register(b3) {
  float4x4 oItem;        // rest-space item transform (secondary-motion sway about a pivot)
  float4x4 oModel;       // body_mesh world matrix
  float4x4 oNormalMat;
  float4x4 oHeadMatrix;  // body-space head bend (same as the fur body uses)
  float4   oFx;          // x fade (alpha), y glow (0...1), z time, w fade scale
  float4   oAnchor;      // xyz fade-scale anchor (rest space)
};

struct OVIn {
  float3 pos    : POSITION;
  float3 normal : NORMAL;
  float2 uv     : TEXCOORD0;
  float4 color  : COLOR0;     // linear rgb, alpha
  float4 color2 : COLOR1;     // second colour rgb, w = skin weight (0 body, 1 head)
  float4 params : TEXCOORD1;  // x material, y glow flag, z pattern, w pattern count
};

struct OOut {
  float4 position    : SV_Position;
  float3 worldPos    : TEXCOORD0;
  float3 worldNormal : TEXCOORD1;
  float2 uv          : TEXCOORD2;
  float4 color       : COLOR0;
  float4 color2      : COLOR1;
  float4 params      : TEXCOORD3;
};

OOut vs_outfit(OVIn i) {
  float3 p = mul(oItem, float4(i.pos, 1.0)).xyz;
  float3 n = mul(oItem, float4(i.normal, 0.0)).xyz;
  p = oAnchor.xyz + (p - oAnchor.xyz) * oFx.w;
  float w = i.color2.w;
  float3 pb = lerp(p, mul(oHeadMatrix, float4(p, 1.0)).xyz, w);
  float3 nb = normalize(lerp(n, mul(oHeadMatrix, float4(n, 0.0)).xyz, w));
  OOut o;
  float4 wp = mul(oModel, float4(pb, 1.0));
  o.worldPos = wp.xyz;
  o.worldNormal = normalize(mul(oNormalMat, float4(nb, 0.0)).xyz);
  o.uv = i.uv;
  o.color = i.color;
  o.color2 = i.color2;
  o.params = i.params;
  o.position = mul(viewProj, wp);
  return o;
}

float oHash(float2 p) { return frac(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }

// V-shaped knit stitches: returns a shade around 1.
float knitShade(float2 q) {
  float2 c = frac(q);
  float v = frac(q.y + abs(c.x - 0.5) * 0.9);
  float s = smoothstep(0.0, 0.45, v) * (1.0 - smoothstep(0.55, 1.0, v));
  return 0.80 + 0.30 * s;
}

float4 fs_outfit(OOut i, bool front : SV_IsFrontFace) : SV_Target {
  int mat = (int)(i.params.x + 0.5);
  int pat = (int)(i.params.z + 0.5);
  float cnt = i.params.w;
  float2 uv = i.uv;
  // derivatives up front, outside any branch (Metal computes them inside the weave branch; same values)
  float fwRaw = max(length(float2(ddx(uv.x), ddy(uv.x))), length(float2(ddx(uv.y), ddy(uv.y))));
  float fade = oFx.x;
  if (fade < 0.999 && mat != 4) {
    float ign = frac(52.9829189 * frac(dot(i.position.xy, float2(0.06711056, 0.00583715))));
    if (fade <= ign) discard;
  }
  float3 base = i.color.rgb;
  float alpha = i.color.a;
  float shade = 1.0;
  float rough = 0.9, spec = 0.0, envK = 0.0, wrap = 0.45, rimK = 0.18;
  float fuzz = 0.0;

  // ---- procedural pattern ----
  if (pat == 1) {                                     // knit ribs around (u), fine stitches
    float rib = 0.5 + 0.5 * cos(uv.x * cnt * 6.2831853);
    shade *= 0.72 + 0.34 * rib;
    shade *= knitShade(float2(uv.x * cnt * 1.0, uv.y * 46.0));
  } else if (pat == 2) {                              // stripes along v
    float band = step(0.5, frac(uv.y * cnt));
    float edge = smoothstep(0.0, 0.03, abs(frac(uv.y * cnt * 2.0) - 0.0));
    base = lerp(base, i.color2.rgb, band);
    shade *= knitShade(float2(uv.x * 14.0, uv.y * cnt * 9.0));
    shade *= 0.94 + 0.06 * edge;
  } else if (pat == 3) {                              // party hat: pink / cream / purple spiral + confetti
    float s = frac(uv.x * cnt + uv.y * 2.2);
    float3 pink = float3(0.80, 0.17, 0.33), cream = float3(0.96, 0.86, 0.68), purple = float3(0.20, 0.08, 0.60);
    base = s < 0.34 ? pink : (s < 0.67 ? cream : purple);
    float2 g = float2(uv.x * cnt * 3.0 + uv.y * 4.0, uv.y * 14.0);
    float2 cell = floor(g), fp = frac(g) - 0.5;
    float h = oHash(cell);
    float dotm = h > 0.72 ? (1.0 - smoothstep(0.10, 0.16, length(fp))) : 0.0;
    float3 conf = h > 0.9 ? float3(1.0, 0.8, 0.2) : (h > 0.8 ? float3(0.3, 0.8, 0.8) : float3(1.0, 1.0, 1.0));
    base = lerp(base, conf, dotm * 0.85);
  } else if (pat == 4) {                              // polka dots
    float2 g = float2(uv.x * cnt * 2.0, uv.y * cnt * 1.2);
    float2 fp = frac(g) - 0.5;
    float dm = 1.0 - smoothstep(0.25, 0.31, length(fp));
    base = lerp(base, i.color2.rgb, dm);
  } else if (pat == 5) {                              // canvas weave
    // filtered weave: fades out once a cell gets smaller than ~6 px so it can never alias / moire
    float fw = fwRaw * cnt;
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
  else if (mat == 5) { glowAmt = i.params.y; }
  else if (mat == 6) { fuzz = 1.0; rimK = 0.5; wrap = 0.6; shade *= 0.82 + 0.3 * oHash(floor(uv * float2(90.0, 50.0))); }
  else if (mat == 7) { rimK = 0.12; wrap = 0.35; }

  if (misc.x > 0.5) return float4(0, 0, 0, 1);

  float3 N = normalize(i.worldNormal);
  if (!front) N = -N;
  float3 V = normalize(camPos.xyz - i.worldPos);
  float nv = saturate(dot(N, V));

  float3 diffuse = float3(0.0, 0.0, 0.0), sp = float3(0.0, 0.0, 0.0);
  float3 Ls[4] = { keyDir.xyz, fillDir.xyz, rimDir.xyz, backDir.xyz };
  float3 Cs[4] = { keyCol.rgb, fillCol.rgb, rimCol.rgb, backCol.rgb };
  [unroll] for (int k = 0; k < 4; k++) {
    float3 L = normalize(Ls[k]);
    float ndl = dot(N, L);
    float nl = saturate((ndl + wrap) / (1.0 + wrap));
    diffuse += Cs[k] * nl;
    if (spec > 0.0) sp += Cs[k] * saturate(ndl) * ggx(N, V, L, rough);
  }
  float3 hemi = lerp(hemiGround.rgb, hemiSky.rgb, 0.5 * N.y + 0.5);
  float3 albedo = base * shade;
  float3 color;
  if (mat == 3) {
    color = albedo * (diffuse + hemi + envAmbient.rgb) * 0.5 / PI_F;
  } else {
    color = albedo * (diffuse + hemi + envAmbient.rgb) / PI_F;
  }
  float fres = 0.04 + 0.96 * pow(1.0 - nv, 5.0);
  float3 R = reflect(-V, N);
  if (mat == 3) color += envReflect(R) * albedo * envK * 1.0 * envAmbient.w + sp * albedo * 1.5;
  else color += sp * spec + envReflect(R) * fres * envK * envAmbient.w;
  // soft sheen / fuzz rim (cloth catches grazing light)
  float rim = pow(1.0 - nv, 2.5);
  color += albedo * rim * rimK * (keyCol.rgb + fillCol.rgb) * 0.35;
  if (fuzz > 0.0) color += float3(0.18, 0.18, 0.18) * rim * albedo;
  if (mat == 5) color = albedo * (0.6 + 2.2 * oFx.y * glowAmt);
  if (mat == 4) {
    // glass: tinted body + reflections; alpha grows with the fresnel term
    // sky gradient + a diagonal glint across the lens (lens uv: u around the centre, v radial)
    float ga = uv.x * 6.2831853;
    float2 lp = float2(cos(ga), sin(ga)) * uv.y;
    float glint = 1.0 - smoothstep(0.03, 0.10, abs(lp.x * 0.7 + lp.y * 0.7 - 0.38));
    glint += 0.6 * (1.0 - smoothstep(0.02, 0.06, abs(lp.x * 0.7 + lp.y * 0.7 - 0.62)));
    float3 sky = lerp(float3(0.10, 0.15, 0.26), float3(0.62, 0.76, 0.95), saturate(R.y * 0.9 + 0.35));
    float3 c = base * (diffuse + hemi) * 0.08 / PI_F * alpha + sp + envReflect(R) * (fres + 0.06) * envAmbient.w * (0.4 + 0.6 * alpha)
             + sky * (0.10 + 0.25 * fres) * alpha + float3(0.9, 0.95, 1.0) * glint * (0.06 + 0.22 * alpha) * saturate(uv.y * 1.6);
    float a = saturate(alpha + fres * 0.6 + length(sp) * 0.5 + glint * 0.18) * fade;
    float3 outc = srgbEncode(neutralTonemap(c));
    return float4(outc * a, a);
  }
  return float4(srgbEncode(neutralTonemap(color)), 1.0);
}
