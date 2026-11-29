# Pengu for Windows: design (draft 1, 28 Nov 2026)

Decision already taken by the user (HANDOFF, 28 Nov): a NATIVE Windows app, C# + WinUI 3 + Direct3D, a separate codebase from the Mac app. This document is the design and the plan. Nothing in it has been built or tried on Windows.

Honesty convention: `[UNVERIFIED]` marks a claim about a Windows or library API that comes from my memory or a single web result and has not been tried. `[VERIFIED-DOC]` marks something I read in the vendor documentation during this work (28 Nov). `[MAC-CODE]` marks a fact read from the Swift sources. Sections 5 and 6 hold the riskiest unverified items; the one-day spike (`windows/spike/`) exists to test the first of them.

Related files: `windows/spike/README.md` (spike steps), `windows/spec-proposal/README.md` (what to export from Swift for golden tests).

---

## 1. Goals, non-goals, day-one features

### Goals
1. The same plush penguin (geometry output-10, fur v6b, palette `#2D2D34 / #F8F8F8 / #FFA726`, eye `#1A1A1A`) living on the Windows desktop, with the same behaviour feel (roaming, waddle, poke, dizzy, drag, throw, fall, sleep).
2. Watch Claude Code, Codex and Antigravity through hooks; approve, deny, answer and chat from a card above the pet.
3. Stay in sync with the Mac app by sharing DATA and SPECS, not code: assets, constants, clip math, test vectors.
4. Low idle cost: target at most 5 % of one core and a small GPU load when idle-animating (the Mac Release build measures about 4-5 % [MAC-CODE, HANDOFF]).

### Non-goals (for the first Windows release)
- Code sharing with Swift through a cross-compiler or a rewritten core (no Swift-on-Windows, no Rust core, no Tauri/Three.js: the user chose native).
- ARM64 Windows as a primary target (build x64 first; ARM64 later is a RID switch, `[UNVERIFIED]` for Vortice native pieces).
- Windows 8 or Windows 10 before 1809. Target Windows 10 1903+ and Windows 11 (PerMonitorV2 DPI needs 1703; WinRT SMTC needs 1809; DirectComposition swap chains for composition need Windows 8+). `[UNVERIFIED exact minima]`
- Agents running inside WSL (see 6.7), the Mac "integrations", weekly recap UI polish, falls and drag/throw overlay scenes, outfits (all later phases).
- Store distribution in v1 (kept possible, see 8).

### Day-one feature set ("MVP", the user's priority order)
| Tier | Feature | Why |
|---|---|---|
| Day one | Pet window: render, roam, walk, poke, drag, fall, sleep, remembered position, tray icon, launch at login | the product |
| Day one | Agent cards: hook transport, Claude Code first, then Codex and Antigravity; Allow / Deny / Always, question answers, finished notice, terminal jump | the reason to run it |
| Day one | Chat card (`claude -p`, no API key) and file drop | next most used |
| Next | The 12 reaction clips with sprites, automatic reactions (agent moods), outfits (baked 3D meshes), sounds, shortcuts, settings panel | polish and delight |
| Later | Music beat dance (WASAPI loopback), dictation, recap, falls and throw scenes, integrations | after parity of the core |

---

## 2. Architecture

### 2.1 Solution layout
```
windows/
  Pengu.sln
  src/
    Pengu.Core/          net8.0 (or 10), NO Windows APIs. Pure logic, testable on any OS (macOS dotnet test included).
    Pengu.Render/        net8.0-windows10.0.19041. Direct3D 11: GLB loader, PenguinRenderer, HLSL, sprite pass, offscreen.
    Pengu.App/           WinUI 3 (Windows App SDK). Entry, cards, settings panel (WinUI), plus Platform/ (Win32 pet window,
                         tray, hotkeys, pipe server, audio, speech, installers' file IO).
    Pengu.Hook/          net8.0 Native AOT console exe = pengu-hook.exe.
  tests/
    Pengu.Core.Tests/    xUnit, golden vectors from spec/. Runs anywhere.
    Pengu.Render.Tests/  offscreen D3D (WARP or GPU) renders vs reference PNGs. Windows only.
  spec/                  (proposed) params/*.json + golden/*.json exported from Swift (see windows/spec-proposal/)
  assets/                links (MSBuild <Link>) to ../Resources/penguin, ../Resources/sprites: never copied by hand
```
Four projects as asked. A fifth, `Pengu.Platform`, is tempting but I would keep Platform code in `Pengu.App/Platform/` until it grows, so the dependency graph stays: `App -> Render -> Core`, `Hook -> Core` (only the tiny protocol types), `Tests -> Core/Render`.

Pengu.Core must not reference anything Windows-specific, so that (a) the golden tests run on this Mac and on CI, (b) the pure logic is the same code the hook helper can reuse (protocol types and reply mapping, built AOT-safe with `System.Text.Json` source generators, no reflection).

### 2.2 What is ported, what is shared
| Kind | Mac source | Windows plan |
|---|---|---|
| Penguin model | `Resources/penguin/blockout.glb` (427 KB, node TRS hierarchy, 14 meshes, no skins, no animations, `KHR_materials_clearcoat`) [MAC-CODE, checked] | SHARED file, loaded by a C# loader |
| Fur maps and params | `length.png`, `flow.png` (PNG), `strands_512.r8`, `clumps_256.rgba` (raw), `params.json` | SHARED files, byte for byte |
| Sprites | `Resources/sprites/*.svg` (38 kinds, 46 KB total, mostly simple paths) | SHARED sources; ship a BAKED atlas PNG (see 4.7) |
| Body fit table | `Render/BodyTable.swift` (generated) | export to JSON once, C# reads it |
| Outfit meshes | `Render/MeshKit.swift`, `OutfitMeshes.swift` (procedural, pure) | export BAKED vertex data per item (binary) from Swift in phase 5; port the generator only if wanted |
| Shaders | `PenguinShaders.metal` (510 lines) | PORTED to one HLSL file (section 4) |
| Reaction clips, poses, brain, pet logic/physics, router, installers' pure parts, chat/recap/shortcut/sound logic, beat analyzer | Swift, pure | PORTED to C# in Pengu.Core, TESTED against golden vectors from Swift |
| Window, tray, hotkeys, audio, speech, file drop, terminal jump | AppKit, Carbon, Core Audio | REWRITTEN per platform (section 5-6) |
| Overlay effects (falls, throw, outfits 2D) | CoreGraphics | later; need a 2D engine (see 4.9) |

### 2.3 The language-neutral spec (`spec/`)
Everything that must feel identical is written down as data:
- `spec/params/*.json`: constants (PetLogic, PetFlight.Tuning, geometry and camera, light rig, sounds table, hook timeouts). Both apps are CHECKED against them (the Swift side by a test that re-exports and diffs, the C# side loads or asserts equality).
- `spec/golden/*.json`: input to output vectors exported from the Swift code: every reaction clip sampled at 60 Hz as full `ReactionPose` (+ sprites), `Ease`/`Hash`/`BrainMath` helpers, base poses and the seeded blink sequence, `PetLogic`, `PetFlight` (200 flights), beat analyzer on a synthetic track, router/installer JSON transforms.
- `spec/render/*.png`: Metal reference renders for the IoU test.
`windows/spec-proposal/README.md` lists every Swift file and symbol. Order of value: clips first (the pure functions of time are exactly what a port gets wrong silently: `Hash.unit` uses UInt64 wrap arithmetic, `Ease` smoothing, sprite order), physics second, agents text transforms third.

Process rule (proposal): a change to a clip or constant in Swift must regenerate `spec/`; CI on the Windows side fails when the C# result differs. The reverse (C# first) is not allowed; the Mac app is the source of truth until the user decides otherwise.

### 2.4 Repo question (decision D1)
Keep `windows/` inside the `pengu-app` repo (shares `Resources/`, `spec/`, one history), or a separate repo with `spec/` and assets as a git submodule or release artifact. I recommend the subfolder for now: the repo is not even a git repo yet and a second repo doubles the GitHub-account and release plumbing. The user's own rule: never create GitHub repos without being asked; nothing here does.

---

## 3. Map to the requested lettering

(a) = section 1, (b) = section 2, (c) renderer = section 4, (d) pet window = section 5, (e) agents = section 6, (f) platform services = section 7, (g) update and signing = section 8, (h) testing = section 9, (i) risks = 10, phased plan = 11, user decisions = 12.

---

## 4. Renderer plan (Pengu.Render)

### 4.1 API choice: Direct3D 11, via Vortice.Windows
- D3D11 over D3D12: the scene is one skinned-by-node model, about 70 instanced fur draws plus a few small passes, rendered into a 200x240 DIP window (300x360 px at 150 %). D3D12 buys nothing here and costs explicit resource, barrier and descriptor management. D3D11 feature level 11_0 runs on every GPU and on WARP (the software rasterizer), which is what makes CI renders possible.
- Binding library: **Vortice.Windows** (managed DirectX wrappers, MIT) rather than raw TerraFX.Interop.Windows or Silk.NET. Reason: closest to the D3D11 C++ API, typed, actively used for DirectComposition + D3D11 + D3DCompiler in one family (`Vortice.Direct3D11`, `Vortice.DXGI`, `Vortice.DirectComposition`, `Vortice.D3DCompiler`). `[UNVERIFIED: current package versions and that the DirectComposition package is current; pin versions at least two weeks old when starting]`. Fallback: TerraFX (thin, generated, more verbose) if Vortice stalls.
- Vertex layout identical to the Mac: 48-byte vertices (pos3, normal3, uv2, color4) `[MAC-CODE]`, so the loader output is a straight port.

### 4.2 glTF loading: hand-written loader, not SharpGLTF
Justification:
- The Mac loader (`Render/GLB.swift`) is 156 lines and supports exactly what the model uses: float/uint16/uint32/uint8 accessors, TRS nodes (it throws on `matrix`), base colour factor, one embedded PNG, `KHR_materials_clearcoat` factor, `COLOR_0`. The file has no skins and no animations `[checked with a script: skins False, animations False]`.
- A C# port is about 150-200 lines on `System.Text.Json` + `BinaryPrimitives`, zero dependency, trim- and AOT-friendly, identical vertex output, trivially unit-tested (vertex counts, node names, bounding boxes compared with the Swift values).
- SharpGLTF (MIT) is a good library, but it brings a full object model, its own validation and math glue, and a dependency whose only benefit (arbitrary models, animations, skins) we do not need. Use it, if at all, as a dev-only oracle in a test to cross-check our loader.
- Texture decode: albedo PNG and `length.png`/`flow.png` via `StbImageSharp` (public domain) or WIC (`System.Drawing` is not appropriate); raw `.r8`/`.rgba` files upload directly.

### 4.3 "Skinning" is a node hierarchy, not GPU skinning
`[MAC-CODE]` There is no bone palette. The renderer keeps the GLB node tree (root > body > head ..., flippers, feet, beak, eyes), computes a world matrix per node every frame from `NodePose` overrides (position, Euler XYZ rotation, scale; flippers have a wrapper with a counter-rotation by `flipperRest` 0.6), and draws each mesh with its own `model` matrix. The only deformation is in the vertex shader: vertices with `y` in the neck range (1.2...1.5) blend between the body matrix and `headMatrix` by `smoothstep` (`headWeight`), pivoting at `neckPivot (0, 1.35, 0)`. The Windows port is therefore a 1:1 port of `localMatrix/worldMatrix` (about 25 nodes, trivial CPU cost, System.Numerics.Matrix4x4) and a constant buffer per draw. The eyes (open eyes scaled in y by blink, happy arcs from a generated torus, highlights) and the contact shadow are rebuilt the same way.

Pitfall: System.Numerics uses ROW vectors (`v * M`) and row-major layout; Metal/simd and the Swift code use COLUMN vectors (`M * v`). Port the matrix helpers (`perspective`, `lookAt`, `translation`, `eulerXYZ`) with column-vector semantics in a small own `Mat4` struct, or transpose on upload; pick one and keep it for the whole project. A golden test for `viewProj * point` against the Swift `PetGeometry.project` values catches this on day one.

### 4.4 Fur shells
Same technique as the Mac [MAC-CODE]: the body mesh is drawn once as a base, then drawn `shellCount` times with `DrawIndexedInstanced` (the shader derives the shell height `h = (instance + 1) / shellCount`; total fur length does not change with the count). Counts from `params.json`: body 32, flipper 18, tail 18, scaled by `shellScale` (about 0.5 at pet size; `recommendedShellScale(pixelHeight:)`, minimum 6). Strand shape from a triplanar lookup into `strands_512.r8` through `clumps_256.rgba` offsets; alpha is turned into a screen-space dither `discard` (no blending, depth write on, 4x MSAA). The fragment shader is the expensive part: for the Windows target the render surface is small (300x360 px at 150 %), so the cost is dominated by shell count times covered pixels; an integrated GPU should cope, but this is `[UNVERIFIED]` until measured (risk R3).

### 4.5 HLSL port: Metal construct map
One file `PenguinShaders.hlsl`, shader model 5.0 (`vs_5_0`/`ps_5_0`). Compile with `D3DCompile` at startup like the Mac compiles Metal source at launch (cache the bytecode on disk, keyed by a hash), or precompile with `fxc` in the build; start with runtime compile (less tooling, matches the Mac).

| Metal | HLSL / D3D11 | Notes and pitfalls |
|---|---|---|
| `#include <metal_stdlib>`, `using namespace metal` | nothing | |
| `struct VIn { float3 pos [[attribute(0)]]; ... }` + `MTLVertexDescriptor` | struct with semantics `POSITION, NORMAL, TEXCOORD0, COLOR0` + `ID3D11InputLayout` (stride 48) | |
| `[[position]]` | `SV_Position` | |
| `[[instance_id]]`, `[[vertex_id]]` | `SV_InstanceID`, `SV_VertexID` | `vs_shadow`/`vs_sprite` build quads from `vid` bits: same code |
| `[[front_facing]]` bool | `SV_IsFrontFace` | winding: set `FrontCounterClockwise` to match the Metal `frontFacingWinding` the Swift code configures; verify with a back-face test (the shader flips `N` when not front) |
| `constant Frame& f [[buffer(1)]]`, `constant Draw& d [[buffer(2)]]` | `cbuffer Frame : register(b1)`, `cbuffer Draw : register(b2)` | cbuffer packing is 16-byte rows: the Swift structs are already grouped in float4s, but `int isShell, hasMaps, hasMap, useVColor;` and `float furLength, inset, shellCount, gravity;` rows must stay aligned. Add a C# `Marshal.SizeOf` assert and an HLSL-reflection size check |
| `float4x4` columns, `M * v` | `column_major float4x4`, `mul(M, v)` | upload with the convention from 4.3; Metal `float4x4(columns:...)` vs HLSL row-wise constructors |
| `float2x2(float2 a, float2 b)` (COLUMNS) in `furRot` | HLSL `float2x2(a.x, a.y, b.x, b.y)` fills ROWS | classic bug: write `furRot` as explicit dots: `R*v = (-t.y*v.x + t.x*v.y, -t.x*v.x - t.y*v.y)` |
| `texture2d<float> t [[texture(n)]]` | `Texture2D t : register(tn)` | |
| `constexpr sampler(filter::linear, s_address::repeat, t_address::clamp_to_edge)` | static `SamplerState` objects created in C# (AddressU Wrap, AddressV Clamp); one for trilinear+repeat (`albs`, `rs`) | D3D11 samplers are objects, not shader literals |
| `tex.sample(s, uv, level(0))` | `tex.SampleLevel(s, uv, 0)` | in the vertex shader this is the only legal form |
| `tex.sample(s, uv, gradient2d(gx, gy))` | `tex.SampleGrad(s, uv, gx, gy)` | `strandPlane` relies on analytic gradients from `dfdx/dfdy(furPos)` computed up front |
| `dfdx`, `dfdy` | `ddx`, `ddy` (or `ddx_fine`) | keep them at the top, outside divergent branches (the Metal code already does) |
| `max_anisotropy(1)` | `Filter = MIN_MAG_MIP_LINEAR`, `MaxAnisotropy = 1` | |
| `discard_fragment()` | `discard` (or `clip(-1)`) | Warning X3570-style gradient-in-flow-control: use `SampleLevel/SampleGrad` inside branches, `Sample` only in uniform flow |
| `mix` / `fract` / `saturate` / `smoothstep` / `pow` / `normalize` / `reflect` | `lerp` / `frac` / `saturate` / `smoothstep` / `pow` / `normalize` / `reflect` | `smoothstep(edge0, edge1, x)` same argument order |
| `select(a, b, cond)` (returns `b` when true) in `srgbEncode` | `cond ? b : a`, or per component `lerp(a, b, step(...))` | argument order is the trap; vector ternary needs HLSL 2021 / SM6 semantics, so use `lerp`+`step` for SM5 |
| `M_PI_F` | `static const float PI = 3.14159265` | |
| `float3 Ls[4] = {...}` local arrays | same syntax | |
| `constant SpriteInst* inst [[buffer(1)]]` | `StructuredBuffer<SpriteInst> : register(t0)` | or instance-rate vertex stream |
| `float4 position [[position]]` in fragment (`in.position.xy` for dither) | `SV_Position.xy` (pixel centres at +0.5 in both) | dither noise matches if the origin is top-left in both (D3D and Metal agree) |
| depth `.less`, write on, `depth32Float` | `D3D11_DEPTH_STENCIL_DESC` LESS, `D32_FLOAT` | Swift `perspective` is right-handed with depth 0...1 (`z = far/(near-far)`): the same as D3D, so port the matrix verbatim and keep `no flip` |
| premultiplied blend: `One`, `OneMinusSourceAlpha` (rgb and alpha) | `BlendState`: SrcBlend ONE, DestBlend INV_SRC_ALPHA, same for alpha | used for shadow and sprites |
| `rasterSampleCount = 4` | render into a 4x MSAA texture, `ResolveSubresource` into the swap-chain buffer | flip-model swap chains cannot be multisampled; clear MSAA target to (0,0,0,0) so resolved edges are correctly premultiplied |
| `generateMipmaps` on r8 / rgba8 textures (blit encoder) | build the mip chain on the CPU (box filter) and upload all levels | deterministic, no `GENERATE_MIPS` render-target-format dependency `[UNVERIFIED for R8_UNORM]` |
| Metal output `srgbEncode(neutralTonemap(color))` written to `bgra8Unorm` | same math, swap chain `B8G8R8A8_UNORM` (NOT `_SRGB`) | otherwise gamma is applied twice |
| outfit pass (`vs_outfit/fs_outfit`, 170 lines, procedural knit/stripes/dots, wrap lighting, glass) | second HLSL file, ported after the fur | phase 5 |

Expected outcome: a bit-close, not bit-exact, result (different dither phase if MSAA sample positions differ; rounding). Acceptance is by IoU and mean colour distance (section 9), not by identical pixels.

### 4.6 Sprite pass
Camera-facing billboard quads from a single atlas (8 x 6 cells of 128 px, cell index = `SpriteKind.rawValue`, premultiplied RGBA), up to 128 instances per frame, two passes (behind/front of the penguin, `ReactionSprite.front`). Port: `StructuredBuffer` of `SpriteInst`, `DrawInstanced(4)` triangle strip, premultiplied blend, depth off. The atlas content is the issue, see 4.7.

### 4.7 Sprite art (decision D9)
`SpriteAtlas.swift` rasterizes the SVGs with `NSImage` and a CoreGraphics fallback `[MAC-CODE]`. On Windows rendering SVG is a dependency choice (Direct2D SVG `[UNVERIFIED subset]`, Svg.Skia, resvg). Recommendation: BAKE the atlas ON THE MAC once (a tiny `tools/` script using the existing `SpriteAtlas.makeTexture` path writes `atlas.png` + `atlas.json` with per-kind aspect), ship the PNG to Windows, and keep the SVGs as the editable source. Result: pixel-identical sprites, no SVG engine on Windows. Re-bake when art changes; the spec check lists the SVG hashes.

### 4.8 Offscreen render for tests
Mirror the Mac design (`PenguinRenderer` "owns no window"): `PenguinRenderer.Encode(context, rtv, dsv, viewProj, camPos)` has no swap-chain knowledge. `OffscreenRenderer` creates a device (hardware or `D3D_DRIVER_TYPE_WARP`), a 4x MSAA colour + depth target, resolves into a `B8G8R8A8` texture, copies to a staging texture, maps it and writes a PNG (alpha kept). The pet window path just supplies a different target. This is what `Pengu.Render.Tests` and the IoU comparison use.

### 4.9 Overlay effects and 2D (later)
Falls, throw scenes and the old 2D art use CoreGraphics (`Effects/Art.swift`, `Verlet.swift` draw code) `[MAC-CODE]`. The pure parts (Rope, Cloth, Spring, scene timelines) port to Core; the drawing needs a 2D library. Candidates: SkiaSharp (closest to CoreGraphics: paths, gradients, shadows; roughly 10 MB native), Direct2D through Vortice (no extra binary, more code), Win2D (WinUI-friendly, maintenance mode `[UNVERIFIED]`). Not decided; not needed for day one. Decision D9b, deferred.

### 4.10 Renderer risks specific to this plan
Constant-buffer packing mismatches, handedness/winding, matrix convention, MSAA resolve alpha, gradient instructions inside branches. All are caught by the first offscreen render compared to the Mac reference, which is why the renderer phase starts with the offscreen path, before any window.

---

## 5. The pet window (d)

### 5.1 Technique
- A top-level popup window created with `WS_EX_NOREDIRECTIONBITMAP | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE`, no frame. `WS_EX_TOOLWINDOW` keeps it out of the taskbar and Alt+Tab; `WS_EX_NOACTIVATE` stops clicks from stealing focus (the Mac panel is also non-activating).
- Transparency: a D3D11 swap chain created with `IDXGIFactory2::CreateSwapChainForComposition`, `DXGI_ALPHA_MODE_PREMULTIPLIED`, `B8G8R8A8_UNORM`, flip model, attached to a DirectComposition visual: `DCompositionCreateDevice` -> `CreateTargetForHwnd(hwnd, topmost: true)` -> `visual.SetContent(swapChain)` -> `Commit()`. This is the standard recipe for a per-pixel-alpha GPU window `[UNVERIFIED in this project: from memory of the usual samples; confirm in phase 1 on the laptop]`. Flip-sequential vs flip-discard with premultiplied alpha: start with `FLIP_SEQUENTIAL` `[UNVERIFIED]`.
- Why not WinUI 3 for the pet itself: a XAML window with a truly transparent client area is not a supported WinUI 3 scenario as far as I know `[UNVERIFIED]`, and XAML would own the composition tree. So the pet is a raw Win32 window, owned by `Pengu.App/Platform/PetWindow`, with WinUI 3 used for the cards and panel windows. (If WinUI 3 transparency for cards also proves painful, see D2: WPF or plain Win32 + Direct2D for the borderless cards.)
- The spike (`windows/spike/`) uses the older, simpler layered-window path (`WS_EX_LAYERED` + `UpdateLayeredWindow`, CPU raster) so that the first test needs no D3D package. Phase 1 replaces it with the DComp swap chain.

### 5.2 Click-through except over the body
Mac: the panel is `ignoresMouseEvents` except while the cursor is over the body ellipse (`PetController.tick`, `PetGeometry.isOverBody`) `[MAC-CODE]`. Windows plan:
1. Primary: toggle `WS_EX_TRANSPARENT` with `SetWindowLongPtr(GWL_EXSTYLE)` from a poll. A window with `WS_EX_TRANSPARENT` receives no mouse input; the poll runs in the pet's frame tick (60 Hz while the cursor is within the window rectangle or dragging, 10 Hz otherwise), using `GetCursorPos` against the body ellipse + headgear boxes (the same `isOverBody` port). `WM_NCHITTEST` returning `HTTRANSPARENT` does NOT work across processes (it only passes the hit to sibling windows of the same thread) `[UNVERIFIED: remembered from Win32 docs/forum lore; the spike will show it]`.
2. Known imperfection: a click in the first frame after the cursor enters the body can pass through. Mitigation: 60 Hz poll near the pet; the spike README asks you to observe it.
3. Alternative B (only if A is not good enough): `SetWindowRgn` with the union of body ellipse and headgear rectangles; the OS then does the hit test, no polling race. Drawbacks: props outside the region (sprites, effects) could not be clicked or drawn... they would be CLIPPED, since a window region also clips painting. So B is only usable while no effect plays. Rejected as the default.
4. Do not use a global low-level mouse hook (`WH_MOUSE_LL`): input latency risk, antivirus attention.
5. Layered per-pixel-alpha windows (the spike's path) hit-test through zero-alpha pixels by themselves in the legacy `UpdateLayeredWindow` mode `[UNVERIFIED]`, but DComp windows do not, hence the toggle in the main design.

### 5.3 Dragging, throwing
`WM_LBUTTONDOWN` + `SetCapture`, move with `SetWindowPos(SWP_NOSIZE | SWP_NOACTIVATE)` from the cursor delta; 4 px threshold distinguishes click (poke / open card) from drag (the Mac uses 3 pt + 24 pt margin clamp). Release velocity: least-squares over the last 0.1 s of 60 Hz pointer samples, cap 1650, classification at 225 and 1150 `[MAC-CODE: PetLogic]`. All of that is pure logic in Core and golden-tested. Units: the Mac works in points with y up; Windows works in physical px with y down. Convert at one boundary (`PetWindow`), exactly like the Mac converts real to design via `PetGeometry.scale`: the design space stays 200x240 DIP and the physics `scale` parameter already in `PetLogic`/`PetFlight` becomes `userSize * dpi / 96`.

### 5.4 DPI and multiple monitors
- Manifest `PerMonitorV2` (the spike has it) `[VERIFIED-DOC for existence; behaviour UNVERIFIED here]`. All geometry in physical pixels; window size = `round(200 * dpi / 96) x round(240 * dpi / 96)` times the user's pet size setting; handle `WM_DPICHANGED` (suggested rect in `lParam`) by resizing the swap chain (`ResizeBuffers`), the MSAA/depth targets and the hit areas; the camera aspect is unchanged (same 200:240 shape), so the rendering is the same at any size, only the pixel count changes (this mirrors the Mac "Pet size 60-160 %").
- Monitor list from `EnumDisplayMonitors` + `GetMonitorInfo` (`rcWork` = work area) + `GetDpiForMonitor` (shcore); refresh on `WM_DISPLAYCHANGE` and `WM_SETTINGCHANGE` (`SPI_SETWORKAREA`). Roaming `traveling` between monitors (Mac: `.traveling`) moves the window in one piece and resizes when the DPI changes; to avoid a visible half-pet at mixed DPI, cross only where monitors touch and finish the hop inside one monitor, as the Mac pet "stays on its screen during a flight".
- Mixed-DPI drag: during a drag the OS sends `WM_DPICHANGED` when the window mostly crosses; ignore the suggested position for pet drags and keep following the cursor `[UNVERIFIED feel]`.

### 5.5 Taskbar and work area
Floor = bottom of `rcWork` of the pet's monitor (the Mac uses `visibleFrame` and the Dock, `PetLogic.floorY`). The taskbar can sit on any edge, be auto-hidden, and change at runtime; the work area handles the first, `WM_SETTINGCHANGE` the rest. With an auto-hidden taskbar the work area may extend over it `[UNVERIFIED]`: the pet then stands at the screen edge and the revealed taskbar covers it, acceptable. Windows 11 centred icons need nothing. Optional later: standing on top of the foreground window's title bar (a Windows-only toy, non-goal now).

### 5.6 Always on top, fullscreen apps, sleep, lock
- `HWND_TOPMOST` shares its band with other topmost windows; re-assert with `SetWindowPos(HWND_TOPMOST)` on foreground changes (`SetWinEventHook(EVENT_SYSTEM_FOREGROUND)`) and every few seconds `[UNVERIFIED necessity]`.
- Fullscreen handling: `SHQueryUserNotificationState` reports `QUNS_BUSY`, `QUNS_RUNNING_D3D_FULL_SCREEN`, `QUNS_PRESENTATION_MODE` `[UNVERIFIED details; documented shell API]`. Default: hide the pet and stop rendering while one of those holds, with a setting "show over fullscreen apps". Exclusive fullscreen games hide topmost windows by themselves; borderless fullscreen games and video would show the pet, which most people do not want.
- Pause rendering and timers on session lock (`WTSRegisterSessionNotification` -> `WTS_SESSION_LOCK`) and display off (`RegisterPowerSettingNotification` with `GUID_CONSOLE_DISPLAY_STATE`) `[UNVERIFIED APIs from memory]`, the Mac equivalent of screen sleep/lock observers. Idle asleep: 10 Hz, like the Mac.
- Frame pacing: 30 Hz normal, 60 Hz dragging/falling, 10 Hz asleep (Mac values `[MAC-CODE]`). Use `Present(1, 0)` on a flip-model chain and a `PeriodicTimer`/multimedia timer; avoid `timeBeginPeriod(1)` (battery). Consider opting into EcoQoS while asleep `[UNVERIFIED]`.

### 5.7 Cards and panel windows
Agent card and chat card: borderless, always-on-top WinUI 3 windows (`AppWindow` with a customised `OverlappedPresenter`, no title bar) positioned above the pet by the same `layout()` logic as the Mac. The agent card must not take keyboard focus on its own (`WS_EX_NOACTIVATE`), the chat card must be focusable for typing. Transparent corners on WinUI 3 windows: `[UNVERIFIED]`; the safe fallback is a rectangular card with a solid or Mica/Acrylic background `[UNVERIFIED availability for unpackaged apps]` and rounded corners via `DWMWA_WINDOW_CORNER_PREFERENCE` (Windows 11 only). Card dragging: handle press-and-move at the window level like `AgentCardPanel.sendEvent` rather than through XAML hit-testing (the Mac lesson: dragging through SwiftUI background views never worked) `[MAC-CODE, HANDOFF]`.

---

## 6. Agent integration on Windows (e)

### 6.1 Transport: a named pipe with an ACL for the current user
Mac: AF_UNIX socket at `~/Library/Application Support/Pengu/pengu.sock`, 0600, same-UID check, 32 connections cap, 1 MB message cap, one JSON line each way, held connections for permission (114 s) and question (120 s) with detection of the helper going away `[MAC-CODE: HookServer]`. Windows keeps the same PROTOCOL (JSON lines, same kinds and replies) over a named pipe:
- Name: `\\.\pipe\pengu-hook-<SID>` (SID of the current user, so two users on one PC do not collide; `PENGU_PIPE` env overrides for tests).
- Server: `NamedPipeServerStream` with `PipeOptions.Asynchronous | CurrentUserOnly` plus an explicit `PipeSecurity` that grants only the current user SID (and denies `NETWORK` S-1-5-2 to refuse remote clients), via `NamedPipeServerStreamAcl.Create` (.NET) `[UNVERIFIED exact API surface in current .NET; documented in System.IO.Pipes]`. `maxNumberOfServerInstances` 32 (same cap), a new server instance is created after each accept, a held permission/question connection keeps its stream and a pending 1-byte read detects the client closing (read returns 0), which maps the Mac `requestAbandoned`.
- Why a pipe and not AF_UNIX: Windows 10 1803+ supports AF_UNIX and .NET exposes it (`UnixDomainSocketEndPoint`), which would let the protocol code be nearly identical to the Mac; but file-based ACLs on a socket path are weaker and awkward than a pipe DACL. Pipe is the idiomatic choice; AF_UNIX stays a fallback `[UNVERIFIED]`.
- Elevated agents: a Claude Code running as Administrator under the same user can still open the pipe (same SID); a different user cannot, by design.

### 6.2 The helper: AOT-compiled .NET, not Rust (decision, with a gate)
Runs once per hook event (the Claude installer registers 12 events plus the AskUserQuestion matcher `[MAC-CODE: HookInstaller.events]`), so startup time matters; it must never break the agent (the Mac helper exits 0 silently on any failure).
| | .NET 8+ Native AOT console | Rust |
|---|---|---|
| Startup | typically 10-30 ms, a few MB exe `[UNVERIFIED, measure]` | about 2-5 ms, a few hundred KB `[UNVERIFIED]` |
| Toolchain | same as the app (one language, shared `Pengu.Core` protocol types and reply mapping, tests in xUnit) | second toolchain, second test setup, protocol types duplicated |
| Build prerequisite | AOT publish needs the MSVC build tools / Windows SDK linker on the build machine `[UNVERIFIED current requirement]` | needs MSVC linker (or the GNU target) too |
| Named pipe, stdin bytes, JSON | `System.IO.Pipes`, `Console.OpenStandardInput`, source-generated `System.Text.Json` | `windows-sys`/std, `serde_json` |
| AV risk | unsigned native exe that talks to a pipe: some heuristic risk for both | same |
Recommendation: C# Native AOT, because maintainability across one language beats a 15 ms difference per hook; GATE: measure cold start p95 on the laptop in phase 3; if above 50 ms or if Defender scans make it worse than Rust, switch to Rust (the protocol is a 100-line program, cheap to rewrite). The helper copy lives at `%LOCALAPPDATA%\Pengu\bin\pengu-hook.exe` (stable path, not inside the update-swapped app folder), like the Mac copies to Application Support.

Helper details: read stdin as raw bytes (do NOT use `Console.In` text decoding: code pages differ), limit 1 MB, write replies as UTF-8 WITHOUT BOM, exit 0 on every failure, same `--ask`, `--statusline`, `--agent <name>`, `--approve` flags and the same timeouts (115 s permission, 125 s question, 0.3 s event ack) `[MAC-CODE: PenguHook/main.swift]`. `pengu_env` differs: no `tty`; instead `term_program` and `TERM_SESSION_ID` where set, `WT_SESSION` (Windows Terminal), the parent process chain (PID, name, main window handle of the nearest ancestor with a window) for "jump to terminal" `[design; UNVERIFIED that the HWND is recoverable for all hosts]`. Terminal jump on Windows = `SetForegroundWindow(hwnd)` of that ancestor; it is allowed when the user just clicked the card (foreground rights) `[UNVERIFIED]`; tab selection inside Windows Terminal is not available through the API I know of (non-goal).

### 6.3 Where each agent keeps its config on Windows, and how hooks run

**Claude Code** `[VERIFIED-DOC: code.claude.com/docs/en/settings, /hooks, read 28 Nov]`
- User settings: `%USERPROFILE%\.claude\settings.json`; `CLAUDE_CONFIG_DIR` relocates it (the Mac installer does not honour this yet; the Windows one should from day one). Project `.claude/settings.json`, `.claude/settings.local.json`.
- Hooks on Windows: each command hook has a `shell` field, `"bash"` or `"powershell"`; default bash, or PowerShell on Windows when Git Bash is not installed. If Git Bash is installed, shell-form commands run in Git Bash. Without Git Bash any exit code other than 0 or 2 counts as failure.
- EXEC FORM: a hook may specify `command` plus an `args` array; on Windows `command` must resolve to a real `.exe` (not `.cmd`/`.bat`) and `shell` is ignored when `args` is set. This is the right form for `pengu-hook.exe`: no shell, no quoting problems, same on every machine. Example entry:
  `{"type":"command","command":"C:/Users/<user>/AppData/Local/Pengu/bin/pengu-hook.exe","args":["--agent","claude"],"timeout":10}` (AskUserQuestion matcher adds `"--ask"` and `timeout` 130). `[UNVERIFIED: minimum Claude Code version that supports `args`; the installer must read the installed version (`claude --version`) and fall back to shell form with `"shell":"powershell"` and `& 'C:\...\pengu-hook.exe' --agent claude`, since a PowerShell command that is only a quoted string prints it instead of running it (VERIFIED-DOC: needs the `&` call operator)]`.
- Pitfalls: backslashes in JSON must be escaped (`\\`), so always write through a JSON serializer and prefer forward slashes (`C:/...`) in `command`, which work in Git Bash, PowerShell and the exec form; spaces or non-ASCII characters in the user name are handled by exec form only; Git Bash would eat unquoted backslashes; `${CLAUDE_PROJECT_DIR}` and similar variables exist in the docs but Pengu does not need them.
- Status line (`--statusline`) the Mac forwards but does not use; same on Windows.

**Codex CLI**
- Hooks file `~/.codex/hooks.json` = `%USERPROFILE%\.codex\hooks.json`; also inline `[hooks]` in `config.toml`, project `<repo>/.codex/hooks.json`; the Codex home is `%USERPROFILE%\.codex` on native Windows (OpenAI Windows app doc via search) and `CODEX_HOME` overrides (the Mac installer reads it) `[partly VERIFIED-DOC via search results; exact Windows resolution UNVERIFIED]`.
- The hooks docs mention an optional Windows-only override `commandWindows` / `command_windows` `[search result, UNVERIFIED]`: use it, with the helper path, if present in the installed version. How the plain `command` string is executed on Windows (cmd, PowerShell, or direct exec) is NOT confirmed; reports exist of `powershell.exe -NoProfile -Command ...` and `cmd.exe /c` forms working `[UNVERIFIED, third-party]`. Decision: write the command as a single quoted path with forward slashes plus `--agent codex`, then verify with a real hook run; keep a PowerShell form behind a flag.
- Hooks must be trusted by the user in `/hooks` (as on the Mac). Reports that PreToolUse does not intercept every shell call on Windows with `unified_exec`, and an older exit-code-2 failing open on Windows `[third-party, UNVERIFIED]`: permission handling should prefer the documented JSON decision on stdout, which is what the helper prints.
- Older guides say hooks were experimental/disabled on Windows and needed a `codex_hooks` flag; the current docs list Windows overrides, so probably outdated `[UNVERIFIED]`.

**Antigravity CLI (`agy`)**
- Official docs: global hooks file `~/.gemini/config/hooks.json` (workspace `.agents/hooks.json`) `[VERIFIED-DOC via search of antigravity.google/docs/hooks; one Medium guide disagrees, docs preferred]`. On Windows presumably `%USERPROFILE%\.gemini\config\hooks.json` `[UNVERIFIED inference]`; whether the Windows CLI exists and loads it is unknown (a forum report says `.agents/hooks.json` hooks never fired in the IDE 1.107.0 on Windows 11; CLI untested there). Treat Antigravity on Windows as best-effort, last in the phase order, gated on a real `/hooks` listing on the laptop.
- agy has no permission event; the Mac "Approve from Pengu" gates `PreToolUse` and the helper prints `{"decision":"ask"}` when Pengu is away `[MAC-CODE]`: port as is.

### 6.4 Hook execution pitfalls (all agents)
1. Each hook spawn is a new process on a machine with Defender real-time scanning: measure latency; keep the exe small; exclude nothing automatically (never touch AV settings).
2. stdin/stdout encodings: raw UTF-8 bytes in and out; Windows PowerShell 5.1 pipes can add a BOM or re-encode when a hook is run through a script wrapper, another reason for exec form `[UNVERIFIED]`.
3. Paths: store `C:/...` in configs; `cwd` in payloads arrives as `C:\...` (or `/mnt/c/...` under WSL): the router takes the last path segment for the project name with both separators.
4. Atomic config writes: write temp + `File.Replace` + dated backup like the Mac installer; JSON via `JsonNode` to keep unknown keys and order; UTF-8 without BOM; the agent may hold the file open (retry briefly).
5. Uninstall must remove only entries whose command contains `pengu-hook` (same marker rule as the Mac), and the helper copy.
6. Coucou-style conflict warning (another tool's hooks) carries over as a name check.

### 6.5 Router, session store, cards
`AgentEventRouter`, `SessionStore`, `DiffEngine`, adapters (Codex, Antigravity), `AskQuestion`: pure Swift, ported to Core (about 1.1k lines) with the existing hand-written fixtures as golden inputs (note: no real Codex or agy payload has ever been recorded even on the Mac, so those fixtures are weak evidence). The card UI is rewritten in WinUI 3 XAML (Home, agents list, steps, diffs, permission buttons, question options).

### 6.6 Chat
`claude -p --output-format stream-json ...` as a child process with the user's own login `[MAC-CODE: ClaudeRunner]`; on Windows find `claude.exe` (native installer location, `where claude`, or the npm shim `claude.cmd`, which cannot be started with `CreateProcess` directly: use `cmd.exe /c` or resolve the real `node` entry `[UNVERIFIED Claude Code install layouts]`), pass arguments with `ProcessStartInfo.ArgumentList` (correct quoting), read stdout as UTF-8 line by line. `--setting-sources ""` stays so Pengu's own hooks do not fire for chat turns. Path quoting in `ChatLogic` needs Windows rules and tests.

**As built (phase 4, 2026-11-29):** only real `.exe` files are used (no npm `claude.cmd` via cmd.exe, whose quoting would mangle prompts); search order `~\.local\bin`, `~\.claude\local`, `~\.bun\bin`, PATH, then the Claude desktop app's bundled copy (`%LOCALAPPDATA%\Claude-Data\claude_<id>\claude-code\<version>\<hash>\claude.exe`, newest version). That copy is not signed in outside the app: it needs its own one-time `claude.exe auth login` (the user's choice on 2026-11-29: use it, no CLI install). The child gets no `CLAUDECODE` / `CLAUDE_CODE_*` / `CLAUDE_AGENT_SDK_*` variables. Paths in the prompt use double quotes. File drop: the pet window is an OLE drop target (approved design, see `windows/src/Pengu.Pet/FileDrop.cs`).

### 6.7 WSL (non-goal for v1)
Agents running inside WSL read the Linux home, not `%USERPROFILE%`. A WSL hook could call the Windows helper through WSL interop (`/mnt/c/Users/<u>/AppData/Local/Pengu/bin/pengu-hook.exe`), which then talks to the pipe as a Windows process `[UNVERIFIED]`. Postponed; needs an installer variant that edits the WSL home.

---

## 7. Platform services (f)

| Service | Plan | Notes |
|---|---|---|
| Tray icon | Own `Shell_NotifyIconW` wrapper (about 150 lines) + native popup menu (`TrackPopupMenu`), multi-resolution `.ico`; re-add on the `TaskbarCreated` broadcast; left click opens the panel | No WinUI built-in; the community `H.NotifyIcon` is an alternative dependency `[UNVERIFIED current state]`. Windows 11 puts new tray icons in the overflow chevron by default and an app cannot promote itself: also offer the same menu from a right-click on the pet. Menu items = the Mac menu (Show/Hide, Roaming, Sleep, Chat, Today's recap, Panel, Launch at login, Quit) |
| Launch at login | `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` value pointing at the stable launcher; read `StartupApproved\Run` to show "disabled in Task Manager" | MSIX would use `StartupTask`; not used with Velopack |
| Global hotkeys | `RegisterHotKey` on a message-only window (`MOD_CONTROL \| MOD_SHIFT \| MOD_NOREPEAT`, `WM_HOTKEY`); `UnregisterHotKey` while the recorder is active (same as the Mac) | key recorder maps Win32 VK codes; the Mac stores Carbon key codes, so the cross-platform pref format must be names (`"ctrl+shift+p"`), not codes. Defaults need care: `Ctrl+Shift+C` is COPY in Windows Terminal and DevTools in browsers, and a global hotkey swallows it system-wide; `Ctrl+Alt+<key>` is AltGr on many European layouts. Proposed defaults: show/hide `Ctrl+Alt+Shift+P`, chat `Ctrl+Alt+Shift+C`, panel unset, approve/deny unset (decision D8). Reserved `Win+` combos cannot be registered |
| Sound | Synthesize in C# (port `SoundSynth`: 8 sounds, 44.1 kHz, pure maths, 170 lines) and play through NAudio `WasapiOut` (shared mode) fed by a `MixingSampleProvider` kept running ("warm engine", the Mac fix for late/cut-off sounds). Justification: (1) one managed MIT dependency (NAudio) that wraps WASAPI correctly; (2) miniaudio needs per-arch native binaries and an unofficial wrapper; (3) `SoundPlayer`/`MediaPlayer` start late and cannot overlap; (4) `AudioGraph` (WinRT) is heavier and packaging-sensitive `[UNVERIFIED]`. Golden-compare the synthesized buffers against WAVs exported by the existing `tools/soundexport` | Same warm-engine trade-off as the Mac: an open shared stream keeps Bluetooth headphones in the audio profile; keep the 90 s idle stop. Mute check: `MMDevice.AudioEndpointVolume.Mute`. "Music is playing" suppression: read other apps' audio sessions (`AudioSessionManager2`, active sessions and peak meters via NAudio `CoreAudioApi`) |
| Music detection | `GlobalSystemMediaTransportControlsSessionManager` (WinRT SMTC) for Spotify/Apple Music/browser playing state (Windows 10 1809+) replaces the Mac distributed notifications; per-process audio-session activity replaces the any-audio flag `[UNVERIFIED availability from unpackaged apps]` |
| Beat detection | WASAPI loopback of the default render device (`WasapiLoopbackCapture`): no microphone permission, no prompt. It hears the whole mix INCLUDING Pengu's own sounds: mute own cues while the beat listener runs, or use the process-loopback API with "exclude my process" (`ActivateAudioInterfaceAsync`, `AUDIOCLIENT_ACTIVATION_PARAMS`, newer Windows builds only `[UNVERIFIED which build]`). Known quirk: loopback delivers NO packets during silence `[from memory]`, so treat "no data" as silence with a timeout. Analyzer: port `BeatAnalyzer` (FFT 2048, hop 512, ACF tempo 60-180 BPM, comb phase) with an own radix-2 FFT instead of Accelerate (about 100 lines); golden test by BPM within 0.5 % and phase within 10 ms on the synthetic track |
| Dictation | `Windows.Media.SpeechRecognition.SpeechRecognizer` with a dictation topic constraint. Needs microphone access for desktop apps (Settings > Privacy) and "Online speech recognition" enabled for dictation grammars; audio then goes to a Microsoft service, unlike the Mac's on-device Apple Speech when supported `[UNVERIFIED, privacy decision D7]`. Cheap fallback with zero code: tell the user to press Win+H (system voice typing) into the focused chat box. Offline alternative later: whisper.cpp |
| File drop | OLE `IDropTarget` on the pet window (`RegisterDragDrop`, `CF_HDROP`). The pet is click-through, so it cannot receive drags: arm the window (clear `WS_EX_TRANSPARENT`) while the left button is down AND the cursor is within about 12 DIP of the pet AND the button was already down when the cursor entered (a drag from elsewhere), mirroring `FileDropController` `[MAC-CODE]`. Windows has no global "drag pasteboard changed" event, hence the heuristic `[UNVERIFIED]`. Pitfall: UIPI blocks drops from an elevated (admin) source onto a non-elevated Pengu |
| Single instance | named mutex `Local\Pengu` (the Mac has a guard) |
| Logs | `%LOCALAPPDATA%\Pengu\logs\pengu.log` |

---

## 8. Auto-update, signing, installer (g)

### 8.1 What exists on the Mac
**Update 2026-11-29 (phase 7):** the Mac now HAS its own updater (`Sources/Pengu/Update/*`, `tools/releasesign`, `scripts/release.sh`): `latest.json` on the latest GitHub release (tag `v<version>`), Ed25519 over `pengu-update|<version>|<build>|<sha256>|<size>`, install only on a button press, skip version, revert. The paragraph below is the 28 Nov state, kept for history; section 8.5 is what Windows built.

HANDOFF (28 Nov): the user decided on "own small updater (no Sparkle); public repo under `charchilnama`"; the app is ad-hoc signed; no Developer ID; the project is not a git repo; a design proposal is "pending approval". The source tree has NO `Update/` folder yet `[checked]`. So there is no Ed25519 code to reuse; what can be reused is the DESIGN: GitHub Releases as the host, a release manifest, an Ed25519 signature over it with the public key embedded in the app. The Windows design below is written so both apps can use the same manifest and the same signing key. (Decision D5.)

### 8.2 Options
| | Velopack | MSIX (+ App Installer) | Own updater |
|---|---|---|---|
| What it is | Squirrel-style per-user installer and updater, `vpk pack`, GitHub Releases source, delta packages | Microsoft packaging, clean install/uninstall, `.appinstaller` auto-update or Store | A downloader + swap-the-folder helper |
| Admin needed | No (installs into `%LOCALAPPDATA%`) | Sideload needs the signing cert trusted, or Store | No |
| Signing | Optional but recommended; it signs its own Setup/Update binaries during packaging when given sign parameters `[VERIFIED-DOC: docs.velopack.io/packaging/signing, via search]` | Mandatory, and the cert must chain to a trusted root for sideload; Store signs for you | Your own |
| GitHub Releases | First-class (`GithubSource`) | Needs HTTPS hosting of the package and appinstaller | Yours |
| File system | Normal | Package identity, virtualized writes inside the package's AppData; the agent config files outside it are not virtualized as far as I know `[UNVERIFIED]` | Normal |
| WinRT APIs (SMTC, speech consent, toasts) | Some need identity or have unpackaged quirks `[UNVERIFIED]` | Easiest | Same as Velopack |
| Effort for us | about 1-2 days | 2-4 days + cert pain | 4-6 days (replace a running exe, rollback, delta absent) |
Recommendation: **Velopack** for direct distribution (per-user, no admin, GitHub Releases, deltas, built-in uninstaller entry, handles the running-exe swap), and keep **MSIX/Store** as an optional second channel later (the Store signs packages, avoiding the certificate purchase and SmartScreen for those users). Do not write an own updater. `[UNVERIFIED: Velopack's current API names and that it supports a custom signature check; confirm in phase 7]`.

Reusing the Mac trust model on top of Velopack: publish `release.json` (version, per-asset SHA-256, notes) plus `release.json.sig` (Ed25519) as extra GitHub release assets. At startup the app fetches both, verifies the signature with the embedded public key, then lets Velopack download only an asset whose SHA-256 matches the signed manifest, using Velopack's custom update source hook `[UNVERIFIED]`, or verifies the hash after download and before apply. .NET's BCL has no Ed25519 `[UNVERIFIED for .NET 10]`: use NSec.Cryptography (libsodium) or BouncyCastle. This is defence in depth beyond Authenticode and matches the Mac flow. Auto-install policy (silent vs ask), update channel and the "never update while a permission request is waiting" rule (the Mac deploy waits for no waiting card) are product decisions.

### 8.3 Code signing and SmartScreen
- What unsigned means: the browser marks the download (Mark of the Web), SmartScreen shows "Windows protected your PC" with the app unrecognised; the user must click More info > Run anyway; Defender may also flag a new unsigned native exe such as the AOT hook `[UNVERIFIED degree]`.
- What a certificate changes: the publisher name appears instead of "Unknown publisher"; reputation attaches to the certificate/publisher over time instead of to each new file hash, so later releases stop warning; Velopack can sign Setup/Update/app binaries; fewer antivirus false positives. What it does NOT do: instant SmartScreen trust. Microsoft's current guidance says Azure Artifact Signing (formerly Trusted Signing) does not give instant SmartScreen reputation, and new releases may still warn until reputation builds `[VERIFIED-DOC via search of Microsoft Learn code-signing options]`. The old belief that an EV certificate bypasses SmartScreen immediately should not be relied on `[UNVERIFIED current behaviour]`.
- Options: Azure Artifact Signing, about 10 USD a month per Velopack's docs (dated April 2024, re-check price and ELIGIBILITY for the user's country and entity type before planning around it) `[UNVERIFIED]`; a classic OV certificate from a CA (yearly cost, hardware token or cloud HSM required by CA rules `[UNVERIFIED]`); Store distribution (no certificate needed from us, Microsoft signs). v1 can ship unsigned with a clear README note; decision D4.
- Never commit certificates or tokens; signing happens only in a release job, on the user's say-so.

### 8.4 Installer
Velopack `Setup.exe` (per-user), shortcut in Start menu, optional desktop shortcut off, uninstall entry; first run opens the setup window (connect agents with preview/confirm/backup, same flow as the Mac). Uninstall hook: remove Pengu entries from agent configs only after asking (the Mac "Uninstall leaves the helper copy behind" is a known gap) and delete `%LOCALAPPDATA%\Pengu\bin`. **As built:** Velopack's uninstall hook may not show UI, so the entries are removed without asking (with dated backups); see 8.5.

### 8.5 As built (phase 7, 2026-11-29, user-approved plan)
- **Packaging:** Velopack 1.2.161 (`vpk` as a repo-local dotnet tool, `windows/dotnet-tools.json`). `windows/tools/release.ps1 -Version X -Build N` builds the Native AOT helper, publishes Pengu with `-p:PenguShip=true` (WinExe, self-contained .NET 10 + Windows App Runtime, `Resources/penguin` + `Resources/sprites` next to the exe, `Pengu.Pet.pri` copied by a target because `dotnet publish` leaves it out), packs `PenguApp` (`--runtime win-x64 --delta None --noPortable --shortcuts StartMenuRoot`), writes and re-checks the signed `latest-windows.json`. It publishes nothing; it prints `gh release create windows-v<X> ... --latest=false`. Sizes at 0.1.x: full package ~79 MB, Setup ~86 MB. Installs to `%LOCALAPPDATA%\PenguApp` (Start menu "Pengu", Apps & features "Pengu", publisher charchilnama). Unsigned (D4).
- **Trust model (same as the Mac):** `latest-windows.json` has the Mac manifest fields; Ed25519 (BouncyCastle.Cryptography 2.7.0; .NET has no Ed25519) over the Mac's canonical message; a separate Windows key (D5): private key `%USERPROFILE%\.pengu-release\windows-ed25519.key` (ACL: the user only), public key in `Pengu.Pet.csproj`. The app finds the newest published, non-pre-release `windows-v*` release with `latest-windows.json` through the GitHub API (`ReleaseFeed`), verifies the signature before any download, accepts only a `-full.nupkg` URL in this repo's `windows-v*` releases, lets Velopack download (deltas off), then checks size + SHA-256 of the downloaded package before `WaitExitThenApplyUpdates`. `SetAutoApplyOnStartup(false)`: a downloaded package is never applied without that check. Windows releases are never "latest", so the Mac's `releases/latest/download/latest.json` keeps working.
- **App:** About -> Updates (Mac UpdatesGroup: version line, last checked, Check for updates, Install and restart, Skip this version, Check automatically), tray "Check for Updates...", check 20 s after launch then daily (Mac UpdatePolicy). Hooks: first run opens the Agents page; after an update the helper copy is refreshed (also at every launch); before uninstall: a running Pengu from the same install folder is closed (Velopack's own check missed it in the first live run), Pengu's entries are removed from Claude Code / Codex / agy (backups), the helper copy is deleted when unused, launch at login is switched off. Log file `%LOCALAPPDATA%\Pengu\logs\pengu.log` when there is no console. `PENGU_UPDATE_FEED=<folder>` points the updater at a local feed for tests (same checks).
- **Gaps vs the Mac:** no "Go back to previous version" (Velopack keeps no previous version); no code signing (SmartScreen warns); not tested on a clean machine.

### 8.6 Effects overlay as built (phase 8, 2026-11-29, user-approved plan; D9b = Direct2D)
- **Port shape:** the Mac scenes draw with CoreGraphics. `Pengu.Core/Effects/CgContext.cs` is a pure C# context with CoreGraphics' semantics (current path in device space, state stack with CTM / colours / line style / alpha / blend / shadow / clip, gradients that paint the clip, text), so `FXMath`, `Art`, `Props`, `FallScene`, `Verlet`, the fall scenes (`Falls/`) and `DragThrowScene` (`Throw/`) are line-by-line ports. It sends device-space commands to an `IDrawSink`: `Pengu.Render/D2DSink.cs` (Direct2D + DirectWrite from the already pinned Vortice.Direct2D1 3.8.3, no new package) on screen, `RecordingSink` in tests. A clip followed by one gradient (the common "circle, clip, radial gradient" pattern) becomes one gradient fill instead of a clip layer.
- **Layers:** `Pengu.Render/EffectsLayers.cs`. BEHIND (Mac: the overlay view under the Metal view) is drawn into a texture and composited first in `PenguinRenderer.Encode` (`underlay`), under the ground shadow and the penguin; FRONT is drawn on the resolved image before present (`CompositionSurface.Present(overlay)`, `OffscreenTarget.ReadBgra(overlay)` for the panel stage). Both fade at the window edge (Mac: 12 pt edge mask; here 12 px per 200 px of window width). Nothing is created or drawn while no scene plays.
- **Host:** `Pengu.Core/Effects/EffectsHost.cs` implements the brain's `IBrainEffects` (port of Swift EffectsHost minus outfits, which stay in the 3D pass); anchors come from `PenguinScene.MeasureAnchors()` (Swift PenguinAnchors.measure). The pet and the panel stage each have one; the Reactions page has the Mac's Falls and Drag & throw preview cards.
- **Differences from the Mac:** shadows are approximated (offset copy + soft widened edge; Direct2D's blur needs an image pipeline); comic text uses Arial Rounded MT Bold when installed (it ships with Office), else Segoe UI Bold; the edge fade scales with the pet size (Mac: fixed 12 pt). Not checked live (the user asked to skip testing).

---

## 9. Testing strategy (h)

1. Unit tests with golden vectors (`Pengu.Core.Tests`, xUnit): run on this Mac (`dotnet test`, once a .NET SDK exists), on any dev box and in CI. Vectors from `spec/golden` (clips at 60 Hz, `Ease/Hash/BrainMath`, base poses, seeded blink/RNG, `PetLogic`, `PetFlight` 200 flights, beat analyzer, router/installer JSON). Tolerance 1e-9 for double math (C# `Math.Sin` and Swift `sin` agree to the last bit only usually: allow 1e-9 absolute), 1e-6 where the Swift code uses Float/CGFloat. Add a tests-the-tests control (flip one constant, confirm failure), as the Mac harnesses do.
2. Offscreen D3D renders (`Pengu.Render.Tests`, Windows only, hardware GPU or WARP): render the reference poses (idle t=0, walk t=0.3, happy t=0.5, love t=1.2, ...) at 400x480 transparent and compare with `spec/render/*.png` made by the Mac bench tool. Metrics: (a) silhouette IoU of the alpha mask at threshold 0.5, initial acceptance IoU >= 0.95 (to be calibrated on the first real pair, do not relax silently: report); (b) mean absolute RGB difference inside the intersection; (c) optional SSIM. Not pixel equality: MSAA sample patterns, dither phase and float precision differ. A rendering bug (matrix convention, winding) shows as IoU under 0.8.
3. Hook/transport tests: a Windows version of `test-hook-transport.sh` (spawn the helper, talk to a test pipe, check replies, timeouts, large message, abandoned client, wrong user ACL where testable).
4. Installer/merge tests: pure JSON transforms from Core with Windows paths (backslashes, spaces, non-ASCII user names).
5. Performance: `dotnet-counters`/Task Manager CPU and GPU; target at most 5 % of one core idle-animating at 30 Hz on the user's laptop; record GPU adapter (integrated vs discrete), shell scale, and compare with the spike number.
6. Manual checklists on the laptop (cannot be automated here): see 9.1.

### 9.1 What needs the Windows laptop (all of it that touches the OS)
Transparency and premultiplied edges, click-through toggle feel, drag, DPI scaling 100/125/150/200 %, mixed-DPI multi-monitor, taskbar positions and auto-hide, fullscreen detection, always-on-top fights, tray overflow, hotkey conflicts, WASAPI sound latency and Bluetooth, loopback beat capture, SMTC, speech permissions, file drop incl. UIPI, SmartScreen/Defender behaviour, Velopack install/update/uninstall, and above all REAL Claude Code / Codex / Antigravity hook runs (which shell runs the hook, `args` support, trust prompts). None of this can be verified from macOS. Workflow suggestion: run Claude Code ON the Windows laptop so edit-build-run is one loop; the Mac side keeps `spec/` and the Swift source of truth. (A Windows VM on this Mac would not exercise real GPU/DWM behaviour reliably `[UNVERIFIED]`, and installing one is not done here.)

---

## 10. Risks
| # | Risk | Likelihood / impact | Mitigation |
|---|---|---|---|
| R1 | DComp transparent window or click-through toggle misbehaves (flicker, missed first click, z-order fights) | medium / high (product-defining) | the spike first; fallback paths: layered window + CPU/Direct2D readback, region-based hit area |
| R2 | WinUI 3 cannot do a good borderless always-on-top card (transparency, no-activate, rounded corners), or unpackaged deployment is painful (Windows App SDK runtime install) | medium / medium | D2: prototype one card in phase 2; fallback WPF or Win32+Direct2D for cards only |
| R3 | Fur shader too heavy on integrated GPUs or in WARP; MSAA resolve cost | medium / medium | shell scale from `recommendedShellScale`, lower MSAA, 15 Hz fallback, measure on the laptop in phase 1 |
| R4 | Silent divergence of the C# port from Swift (clips, physics) | high without tests / medium | golden vectors, regenerate on every Swift change, CI |
| R5 | Agent hook behaviour on Windows differs from the docs (Codex shell, agy loading, Claude `args` support, Git Bash vs PowerShell) | high / high | verify each agent with a real hook on the laptop before writing the installer; exec form first; fallback forms ready; version detection |
| R6 | Antivirus / SmartScreen flags the unsigned app or the AOT helper; hook latency from scanning | medium / medium | sign when decided (D4), measure latency, keep helper tiny, Rust fallback |
| R7 | Matrix/handedness/packing mistakes in the shader port | high at first / low once caught | offscreen render + reference IoU as the first milestone |
| R8 | Third-party NuGet churn (Vortice, NAudio, NSec) | low-medium | pin exact versions at least two weeks old, vendor if abandoned, keep wrappers thin |
| R9 | Time estimate error: first Windows laptop contact reveals more | high | estimates below carry +-40 %; spike gates phase 1 |
| R10 | Two codebases drift in features | certain over time | the spec folder, a feature matrix, Mac remains source of truth for clips |
| R11 | Mac and Windows agents edit shared `Resources/` concurrently | low | assets are read-only for Windows work; changes go through the Mac side and `spec/` |

---

## 11. Phased plan with estimates (working days; one developer plus AI agents; laptop access assumed)

| Phase | Content | Days | Exit criterion |
|---|---|---|---|
| 0 Spike | `windows/spike` run on the laptop; checklist in its README | 1 (scaffolded) | transparency, click-through, DPI, CPU numbers reported |
| 1 Renderer | `spec` export tool on the Mac (1.5 d, can run in parallel), GLB loader, offscreen D3D11 renderer, HLSL fur port, node poses, shadow, eyes, DComp window with the real penguin | 9-11 | idle/walk/happy offscreen renders IoU against Metal references; real penguin in the transparent window at an acceptable CPU |
| 2 Pet behaviour | Pengu.Core ports of PetLogic/PetFlight/Brain basics + golden tests, roaming, drag/throw/fall, sleep, multi-monitor + DPI, work area, fullscreen/lock handling, tray, launch at login, single instance, settings store | 7-9 | behaves like the Mac P0 on two monitors |
| 3 Agents | pipe server, `pengu-hook.exe` (AOT), installers (Claude, then Codex, then agy) with preview/backup, router/session store/diff port, agent card + setup window in WinUI 3, terminal jump, real-agent verification | 11-13 | a real Claude Code permission is answered from the card; helper cold start measured |
| 4 Chat | ClaudeRunner on Windows, chat card, file drop | 4-5 | two-turn chat, drop a file |
| **MVP (0-4)** | pet + cards + chat | **32-39** | day-one scope reached |
| 5 Reactions and outfits | sprite atlas bake + sprite pass, 12 clips + `ReactionPlayer`, automatic reaction policy, outfit meshes (baked) + outfit shader | 7-9 | clips match golden vectors, visual IoU on key frames |
| 6 Sound, music, input | synth + NAudio, SMTC, loopback beat analyzer + groove layer port, shortcuts, dictation, recap, panel pages | 9-12 | |
| 7 Ship | Velopack packaging, signing (if decided), updater with signed manifest, installer QA, uninstall cleanup | 4-6 | install, update, uninstall on a clean machine |
| 8 Later | falls, throw scenes, overlays (2D engine decision), integrations | 10+ | not in the first release |
Total to feature-lite parity about 52-68 days; MVP about 32-39 days. These are guesses (+-40 %), not measurements.

---

## 12. Decisions the user must make
| # | Decision | My recommendation |
|---|---|---|
| D0 | Do you have a Windows machine for the loop (which Windows version, GPU, how many monitors/scaling)? Can I (or another Claude session) run on it directly? | needed before phase 0 runs; strongly prefer Claude Code running on the laptop |
| D1 | Repo layout: `windows/` inside `pengu-app`, or a separate repo | subfolder for now |
| D2 | UI toolkit for cards/panel: WinUI 3 (your choice) vs WPF, if WinUI 3 transparency or unpackaged deployment fails the card prototype | WinUI 3, with WPF as the pre-agreed fallback, decided after the phase 2 card prototype |
| D3 | Helper language: C# AOT (recommended) vs Rust | C# AOT with the 50 ms gate |
| D4 | Code signing: ship unsigned v1 (SmartScreen warning), buy an OV/Azure Artifact Signing identity (eligibility and price unverified for your country), or Store-only | unsigned for the first friends-and-family build, decide before any public release |
| D5 | Update source: GitHub Releases under `charchilnama` with Velopack and an Ed25519-signed manifest; reuse the same key as the Mac app or a new one; whether the Mac updater design is approved first | Velopack + signed manifest; separate key per platform is safer, same manifest format |
| D6 | Day-one scope confirmation (pet, cards, chat) and agent order (Claude, then Codex, then agy; WSL postponed) | as in section 1 |
| D7 | Dictation: Windows online speech (audio leaves the PC) vs Win+H hint vs later offline whisper | Win+H hint now, offline later |
| D8 | Default global hotkeys (Windows terminal/browser clashes, AltGr) | `Ctrl+Alt+Shift+P/C`, others unset |
| D9 | Sprite pipeline: bake the atlas on the Mac (recommended) vs an SVG renderer on Windows; D9b 2D effects engine (SkiaSharp / Direct2D) deferred | bake on the Mac |
| D10 | The golden-spec process: Mac stays the source of truth and every clip/constant change regenerates `spec/` | yes |
| D11 | Fullscreen policy default: hide the pet over fullscreen apps (recommended) or show | hide, with a setting |
| D12 | Minimum Windows version (10 1903+ and 11 assumed) and x64 only for now | as assumed |
| D13 | Product name/branding on Windows: same "Pengu", same icon, tray icon design (monochrome template like the Mac menu-bar icon vs coloured) | same name; coloured tray icon |
| D14 | Where the spike result gates the plan: go/no-go criteria (e.g. click-through feels right, CPU under about 5 % with real rendering) | adopt the README checklist |

**Answers recorded 2026-11-29 11:43 +0530 (Windows session):**
- D0: answered; see `docs/WINDOWS_HANDOFF.md` section 7.
- D1: `windows/` subfolder in this repo. This is how the repo is already laid out; the user was not asked separately.
- D2-D13: **the user approved the recommendations in the table above, as written** ("Approved, defaults"). In short: WinUI 3 with WPF fallback (D2), C# Native AOT helper with the 50 ms gate (D3), unsigned first build (D4), Velopack + Ed25519 manifest with a separate Windows key (D5), full scope with agent order Claude, then Codex, then agy, WSL postponed (D6), Win+H hint for dictation (D7), Ctrl+Alt+Shift+P/C (D8), sprite atlas baked on the Mac (D9; D9b still deferred), Mac is the source of truth for `spec/` (D10), hide over fullscreen with a setting (D11), Windows 10 1903+ / 11, x64 only (D12), same name and icon with a coloured tray icon (D13).
- D3 gate, **restated by the user on 2026-11-29 15:3x**: the literal "p95 < 50 ms" cannot be met on the dev laptop by any helper, because a trivial system exe (`hostname.exe`, Defender on) already starts in median 34 / p95 48 ms. The C# Native AOT `pengu-hook.exe` measured median 44-48 / p95 50-57 ms with Pengu running (40 runs each; JIT build 99-110 / 102-131 ms). New gate: **within ~15 ms of a trivial exe's start on the same machine**; C# Native AOT is kept (Rust could save at most a few ms).
- D9, **changed by the user on 2026-11-29 (phase 5 session)**: the sprite atlas is rasterised on Windows from `Resources/sprites/*.svg` with Direct2D's built-in SVG renderer (Vortice.Direct2D1 3.8.3); a Mac-baked `Resources/sprites/atlas.png` takes precedence when present. Outfit meshes are generated on Windows (port of MeshKit / OutfitMeshes) instead of baked. Wardrobe tiles use 3D thumbnails instead of the Mac's 2D OutfitArt.
- D14: **go**, decided by the user on 2026-11-29 11:41 after a partial spike run. Live DPI change, fullscreen and the cause of the low fps are left unverified (see the handoff Status log).
- Scope: the user asked for **full Mac feature parity** (phases 1-7 of section 11), built in that order. The automated parity tests (golden vectors, render IoU) stay in; only the manual spike checklist was cut short.

---

## 13. Sources used (28 Nov 2026)
- Claude Code docs: `https://code.claude.com/docs/en/hooks` and `/settings` (hook `shell`, exec form `args`, Windows notes, `%USERPROFILE%\.claude`, `CLAUDE_CONFIG_DIR`).
- OpenAI Codex hooks docs (`https://developers.openai.com/codex/hooks`) via web search summaries: `~/.codex/hooks.json`, `commandWindows` override, `/hooks` trust; third-party reports on Windows behaviour are marked unverified.
- Antigravity hooks docs (`https://antigravity.google/docs/hooks`) via web search summary: `~/.gemini/config/hooks.json`; Windows path inferred.
- Velopack signing docs (`https://docs.velopack.io/packaging/signing`) and Microsoft Learn "code signing options" via web search summaries: Azure Artifact Signing, no instant SmartScreen trust.
- Everything marked `[MAC-CODE]` was read from `Sources/Pengu/`, `Resources/` and `docs/HANDOFF.md` in this repo; the GLB structure was checked with a script on `Resources/penguin/blockout.glb`.
