// HLSL port of the sprite pass in Resources/Shaders/PenguinShaders.metal (vs_sprite / fs_sprite): camera-facing
// textured quads (props / particles from reactions), one instanced triangle-strip draw. Standalone file.
#pragma pack_matrix(column_major)

struct SpriteInst {
  float4 posSize;   // xyz world position, w height (model units)
  float4 uvRect;    // u0 v0 u1 v1
  float4 tint;      // rgb multiply, a opacity
  float4 rotAspect; // x cos, y sin, z aspect (w/h), w flipX (+1 / -1)
};

cbuffer SpriteCB : register(b0) {
  float4x4 spViewProj;
  float4 spCamPos;
};

StructuredBuffer<SpriteInst> inst : register(t0);
Texture2D atlas : register(t1);   // pixel stage (Metal: texture(0))
SamplerState sm : register(s0);   // linear + linear mips, clamp to edge

struct SpriteOut {
  float4 position : SV_Position;
  float2 uv : TEXCOORD0;
  float4 tint : COLOR0;
};

SpriteOut vs_sprite(uint vid : SV_VertexID, uint iid : SV_InstanceID) {
  SpriteInst s = inst[iid];
  float2 c = float2((vid & 1) ? 1.0 : -1.0, (vid & 2) ? 1.0 : -1.0);   // corner, y up
  float3 toCam = normalize(spCamPos.xyz - s.posSize.xyz);
  float3 right = normalize(cross(float3(0.0, 1.0, 0.0), toCam));
  float3 up = cross(toCam, right);
  float h = s.posSize.w, w = h * s.rotAspect.z;
  float2 q = float2(c.x * 0.5 * w, c.y * 0.5 * h);
  q = float2(q.x * s.rotAspect.x - q.y * s.rotAspect.y, q.x * s.rotAspect.y + q.y * s.rotAspect.x);
  float3 wp = s.posSize.xyz + right * q.x + up * q.y;
  SpriteOut o;
  o.position = mul(spViewProj, float4(wp, 1.0));
  float uu = (c.x * s.rotAspect.w + 1.0) * 0.5;
  float vv = 1.0 - (c.y + 1.0) * 0.5;
  o.uv = float2(lerp(s.uvRect.x, s.uvRect.z, uu), lerp(s.uvRect.y, s.uvRect.w, vv));
  o.tint = s.tint;
  return o;
}

float4 fs_sprite(SpriteOut i) : SV_Target {
  float4 t = atlas.Sample(sm, i.uv);               // premultiplied display colour
  return float4(t.rgb * i.tint.rgb * i.tint.a, t.a * i.tint.a);
}
