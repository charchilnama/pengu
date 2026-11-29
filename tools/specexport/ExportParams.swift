import Foundation
import CoreGraphics
import simd

// params.json: constants the Windows port must share. Every entry: {"value", "source"} where source is
// "<file under Sources/Pengu> : <symbol>". `origin` is "exported" when the value is read from the real symbol,
// "copied" when the symbol is private or lives in code that cannot be linked here (the value was typed in from
// the source; Tests/test-specexport.sh cannot see drift of copied values, so keep them few).

func P(_ value: J, _ source: String, copied: Bool = false) -> J {
    .obj([("value", value), ("source", .str(source)), ("origin", .str(copied ? "copied" : "exported"))])
}

func rng(_ r: ClosedRange<Double>) -> J { .nums([r.lowerBound, r.upperBound]) }
func rng(_ r: ClosedRange<CGFloat>) -> J { .nums([Double(r.lowerBound), Double(r.upperBound)]) }
func pt(_ p: CGPoint) -> J { .nums([Double(p.x), Double(p.y)]) }
func sz(_ s: CGSize) -> J { .nums([Double(s.width), Double(s.height)]) }
func rect(_ r: CGRect) -> J { .nums([Double(r.minX), Double(r.minY), Double(r.width), Double(r.height)]) }
func v3(_ v: SIMD3<Float>) -> J { .nums([Double(v.x), Double(v.y), Double(v.z)]) }
func mat(_ m: float4x4) -> J {
    // column-major, as simd stores it: element [c*4 + r]
    var a: [Double] = []
    for c in 0..<4 { for r in 0..<4 { a.append(Double(m[c][r])) } }
    return .nums(a)
}

/// Model-space boxes (x min, x max, y min, y max) of PetGeometry.headgearBoxes (private in the app).
/// Copied; `verifyHeadgearCopy()` projects them and compares with PetGeometry.headgearRects so drift aborts the export.
let headgearBoxesCopy: [(String, [(Float, Float, Float, Float)])] = [
    ("beanie", [(-1.26, 1.26, 1.80, 2.16), (-1.21, 1.21, 2.11, 2.46), (-1.07, 1.07, 2.42, 2.77),
                (-0.76, 0.76, 2.73, 3.08), (-0.60, 0.60, 3.04, 3.38), (-0.43, 0.43, 3.34, 3.52)]),
    ("partyhat", [(-0.70, 0.69, 2.55, 2.90), (-0.55, 0.69, 2.86, 3.21), (-0.39, 0.69, 3.17, 3.52),
                  (-0.24, 0.74, 3.47, 3.82), (-0.09, 0.75, 3.78, 4.04)]),
    ("tophat", [(-1.28, 1.29, 2.51, 2.86), (-1.03, 1.11, 2.82, 3.17), (-0.86, 0.80, 3.12, 3.47), (-0.85, 0.79, 3.43, 3.73)]),
    ("headphones", [(-1.46, -0.69, 1.23, 1.58), (0.90, 1.46, 1.23, 1.58), (-1.46, -0.66, 1.54, 1.89),
                    (0.93, 1.46, 1.54, 1.89), (-1.45, -0.65, 1.85, 2.20), (0.90, 1.45, 1.85, 2.20),
                    (-1.28, -0.72, 2.16, 2.51), (0.76, 1.28, 2.16, 2.51), (-1.06, -0.24, 2.46, 2.82),
                    (0.29, 1.06, 2.46, 2.82), (-0.70, 0.68, 2.77, 3.12)]),
]

/// Window-point rects of a head item as the app computes them (setHeadgear), read back from PetGeometry.
func headgearRects(for id: String?) -> [CGRect] {
    PetGeometry.setHeadgear(id)
    let r = PetGeometry.headgearRects
    PetGeometry.setHeadgear(nil)
    return r
}

func verifyHeadgearCopy() {
    for (id, boxes) in headgearBoxesCopy {
        let real = headgearRects(for: id)
        var mine: [CGRect] = []
        for b in boxes {
            let a = PetGeometry.project(SIMD3(b.0, b.2, 0)), c = PetGeometry.project(SIMD3(b.1, b.3, 0))
            mine.append(CGRect(x: min(a.x, c.x), y: min(a.y, c.y), width: abs(c.x - a.x), height: abs(c.y - a.y)))
        }
        if real != mine { fail("headgear boxes copied in tools/specexport no longer match PetGeometry (\(id)); update ExportParams.swift") }
    }
    // An id the app knows nothing about must give no rects.
    if !headgearRects(for: "no-such-item").isEmpty { fail("PetGeometry.setHeadgear(unknown) should clear the rects") }
}

func exportParams() -> J {
    verifyHeadgearCopy()
    let cam = PetGeometry.camera()

    let geometry: J = .obj([
        ("panelSize", P(sz(PetGeometry.panelSize), "Pet/PetGeometry.swift : PetGeometry.panelSize (width, height; window points, y up, origin bottom-left)")),
        ("referenceHeight", P(.n(PetGeometry.referenceHeight), "Pet/PetGeometry.swift : PetGeometry.referenceHeight")),
        ("cameraTarget", P(v3(PetGeometry.cameraTarget), "Pet/PetGeometry.swift : PetGeometry.cameraTarget")),
        ("cameraDistance", P(.num(Double(PetGeometry.cameraDistance)), "Pet/PetGeometry.swift : PetGeometry.cameraDistance")),
        ("cameraElevation", P(.num(Double(PetGeometry.cameraElevation)), "Pet/PetGeometry.swift : PetGeometry.cameraElevation")),
        ("fovYDegrees", P(.num(Double(PetGeometry.fovY)), "Pet/PetGeometry.swift : PetGeometry.fovY")),
        ("nearFar", P(.nums([0.1, 100]), "Pet/PetGeometry.swift : PetGeometry.camera(aspect:) (literals passed to perspective)", copied: true)),
        ("aspect", P(.num(Double(PetGeometry.aspect)), "Pet/PetGeometry.swift : PetGeometry.aspect (Float)")),
        ("cameraEye", P(v3(cam.eye), "Pet/PetGeometry.swift : PetGeometry.camera().eye (Float)")),
        ("viewProj", P(mat(cam.viewProj), "Pet/PetGeometry.swift : PetGeometry.camera().viewProj, column-major 16 values, Float; right-handed look-at, Metal NDC z in 0...1 (Render/PenguinRenderer.swift perspective/lookAt)")),
        ("feetPoint", P(pt(PetGeometry.feetPoint), "Pet/PetGeometry.swift : PetGeometry.feetPoint = project(0, 0, 0.25)")),
        ("headPoint", P(pt(PetGeometry.headPoint), "Pet/PetGeometry.swift : PetGeometry.headPoint = project(0, 1.75, 0.6)")),
        ("headTop", P(pt(PetGeometry.headTop), "Pet/PetGeometry.swift : PetGeometry.headTop = project(0, 2.62, 0)")),
        ("bodyRect", P(rect(PetGeometry.bodyRect), "Pet/PetGeometry.swift : PetGeometry.bodyRect (x, y, width, height); hit area is the ELLIPSE inscribed in it")),
        ("headgearBoxesModelSpace", P(.obj(headgearBoxesCopy.map { (id, boxes) in
            (id, J.arr(boxes.map { J.nums([Double($0.0), Double($0.1), Double($0.2), Double($0.3)]) }))
        }), "Pet/PetGeometry.swift : PetGeometry.headgearBoxes (private; each box = xMin, xMax, yMin, yMax in model units; verified against setHeadgear at export time)", copied: true)),
        ("headgearRectsWindowPoints", P(.obj(headgearBoxesCopy.map { (id, _) in
            (id, J.arr(headgearRects(for: id).map(rect)))
        }), "Pet/PetGeometry.swift : PetGeometry.headgearRects after setHeadgear(id) (x, y, width, height)")),
    ])

    typealias L = PetLogic
    let logic: J = .obj([
        ("walkSpeedRange", P(rng(L.walkSpeedRange), "Pet/PetLogic.swift : PetLogic.walkSpeedRange (pt/s, design points)")),
        ("minWalkDistance", P(.n(L.minWalkDistance), "Pet/PetLogic.swift : PetLogic.minWalkDistance")),
        ("hopDuration", P(.num(L.hopDuration), "Pet/PetLogic.swift : PetLogic.hopDuration")),
        ("hopHeight", P(.n(L.hopHeight), "Pet/PetLogic.swift : PetLogic.hopHeight")),
        ("travelDuration", P(.num(L.travelDuration), "Pet/PetLogic.swift : PetLogic.travelDuration")),
        ("travelChance", P(.num(L.travelChance), "Pet/PetLogic.swift : PetLogic.travelChance")),
        ("noticeDistance", P(.n(L.noticeDistance), "Pet/PetLogic.swift : PetLogic.noticeDistance")),
        ("sleepCursorDistance", P(.n(L.sleepCursorDistance), "Pet/PetLogic.swift : PetLogic.sleepCursorDistance")),
        ("sleepDelayRange", P(rng(L.sleepDelayRange), "Pet/PetLogic.swift : PetLogic.sleepDelayRange (seconds)")),
        ("lookDuration", P(rng(L.lookDuration), "Pet/PetLogic.swift : PetLogic.lookDuration")),
        ("restDuration", P(rng(L.restDuration), "Pet/PetLogic.swift : PetLogic.restDuration")),
        ("pauseBetween", P(rng(L.pauseBetween), "Pet/PetLogic.swift : PetLogic.pauseBetween")),
        ("dragMargin", P(.n(L.dragMargin), "Pet/PetLogic.swift : PetLogic.dragMargin")),
        ("dragThreshold", P(.n(L.dragThreshold), "Pet/PetLogic.swift : PetLogic.dragThreshold (pt before a press becomes a drag)")),
        ("gravity", P(.n(L.gravity), "Pet/PetLogic.swift : PetLogic.gravity (straight drop, pt/s^2; PetFlight has its own)")),
        ("maxFallSpeed", P(.n(L.maxFallSpeed), "Pet/PetLogic.swift : PetLogic.maxFallSpeed")),
        ("floorLift", P(.n(L.floorLift), "Pet/PetLogic.swift : PetLogic.floorLift")),
        ("throwSpeed", P(.n(L.throwSpeed), "Pet/PetLogic.swift : PetLogic.throwSpeed (release speed from which a release is a throw)")),
        ("rocketSpeed", P(.n(L.rocketSpeed), "Pet/PetLogic.swift : PetLogic.rocketSpeed")),
        ("maxReleaseSpeed", P(.n(L.maxReleaseSpeed), "Pet/PetLogic.swift : PetLogic.maxReleaseSpeed")),
        ("velocityWindow", P(.num(L.velocityWindow), "Pet/PetLogic.swift : PetLogic.velocityWindow (seconds)")),
        ("walkRangeEdgeFactor", P(.num(0.2), "Pet/PetLogic.swift : PetLogic.walkRange (literal: edge allowance = 0.2 x panel width)", copied: true)),
        ("activityLevels", P(.arr(ActivityLevel.allCases.map { l in
            .obj([("name", .str(String(describing: l))), ("rawValue", .int(l.rawValue)),
                  ("pauseFactor", .num(l.pauseFactor)), ("sleepFactor", .num(l.sleepFactor)),
                  ("roamingCuts", .nums([l.roamingCuts.walk, l.roamingCuts.look, l.roamingCuts.hop])),
                  ("stationaryCuts", .nums([l.stationaryCuts.look, l.stationaryCuts.rest]))])
        }), "Pet/PetTypes.swift : ActivityLevel (roamingCuts = cumulative walk, look, hop; stationaryCuts = cumulative look, rest)")),
        ("idleFrequencies", P(.arr(IdleFrequency.allCases.map { f in
            .obj([("name", .str(String(describing: f))), ("rawValue", .int(f.rawValue)),
                  ("interval", f.interval.map { rng($0) } ?? .null)])
        }), "Pet/PetTypes.swift : IdleFrequency.interval (seconds, null = never)")),
    ])

    typealias T = PetFlight.Tuning
    let flight: J = .obj([
        ("gravity", P(.n(T.gravity), "Pet/PetFlight.swift : PetFlight.Tuning.gravity (design pt/s^2, multiplied by pet scale)")),
        ("airDrag", P(.num(T.airDrag), "Pet/PetFlight.swift : PetFlight.Tuning.airDrag (1/s)")),
        ("spinDrag", P(.num(T.spinDrag), "Pet/PetFlight.swift : PetFlight.Tuning.spinDrag (1/s)")),
        ("restitution", P(.n(T.restitution), "Pet/PetFlight.swift : PetFlight.Tuning.restitution")),
        ("minBounceSpeed", P(.n(T.minBounceSpeed), "Pet/PetFlight.swift : PetFlight.Tuning.minBounceSpeed")),
        ("eventSpeed", P(.n(T.eventSpeed), "Pet/PetFlight.swift : PetFlight.Tuning.eventSpeed")),
        ("floorDecel", P(.n(T.floorDecel), "Pet/PetFlight.swift : PetFlight.Tuning.floorDecel")),
        ("floorExp", P(.num(T.floorExp), "Pet/PetFlight.swift : PetFlight.Tuning.floorExp")),
        ("stickSpeed", P(.n(T.stickSpeed), "Pet/PetFlight.swift : PetFlight.Tuning.stickSpeed")),
        ("wallStickHold", P(.num(T.wallStickHold), "Pet/PetFlight.swift : PetFlight.Tuning.wallStickHold")),
        ("wallStickMax", P(.num(T.wallStickMax), "Pet/PetFlight.swift : PetFlight.Tuning.wallStickMax")),
        ("wallSlideGravity", P(.n(T.wallSlideGravity), "Pet/PetFlight.swift : PetFlight.Tuning.wallSlideGravity")),
        ("ceilingStick", P(.num(T.ceilingStick), "Pet/PetFlight.swift : PetFlight.Tuning.ceilingStick")),
        ("bodyRadius", P(.n(T.bodyRadius), "Pet/PetFlight.swift : PetFlight.Tuning.bodyRadius")),
        ("restVy", P(.n(T.restVy), "Pet/PetFlight.swift : PetFlight.Tuning.restVy")),
        ("restVx", P(.n(T.restVx), "Pet/PetFlight.swift : PetFlight.Tuning.restVx")),
        ("restSurface", P(.n(T.restSurface), "Pet/PetFlight.swift : PetFlight.Tuning.restSurface")),
        ("hardTimeCap", P(.num(T.hardTimeCap), "Pet/PetFlight.swift : PetFlight.Tuning.hardTimeCap")),
        ("maxStep", P(.num(T.maxStep), "Pet/PetFlight.swift : PetFlight.Tuning.maxStep (internal sub-step, seconds)")),
        ("launchSpinDivisor", P(.num(130), "Pet/PetFlight.swift : PetFlight.launchSpin (literals: vx / (130 x scale), clamped to +-12)", copied: true)),
        ("launchSpinLimit", P(.num(12), "Pet/PetFlight.swift : PetFlight.launchSpin", copied: true)),
    ])

    let sitCarry: J = .obj([
        ("sitDownDuration", P(.num(SitMotion.downDuration), "Brain/SitCarry.swift : SitMotion.downDuration")),
        ("sitUpDuration", P(.num(SitMotion.upDuration), "Brain/SitCarry.swift : SitMotion.upDuration")),
        ("sitBusyDepth", P(.num(SitMotion.busyDepth), "Brain/SitCarry.swift : SitMotion.busyDepth")),
        ("sitReduceMotionDuration", P(.num(0.35), "Brain/SitCarry.swift : SitMotion.update (literal 1 / 0.35 rate with reduceMotion)", copied: true)),
        ("carryOmega", P(.num(CarryPendulum.omega), "Brain/SitCarry.swift : CarryPendulum.omega (rad/s)")),
        ("carryZeta", P(.num(CarryPendulum.zeta), "Brain/SitCarry.swift : CarryPendulum.zeta")),
        ("carryVelScale", P(.num(CarryPendulum.velScale), "Brain/SitCarry.swift : CarryPendulum.velScale (pt/s)")),
        ("carryMaxTilt", P(.num(CarryPendulum.maxTilt), "Brain/SitCarry.swift : CarryPendulum.maxTilt (rad)")),
        ("carryIdleSway", P(.num(CarryPendulum.idleSway), "Brain/SitCarry.swift : CarryPendulum.idleSway (rad)")),
        ("blinkDuration", P(.num(BlinkScheduler.duration), "Brain/BrainMath.swift : BlinkScheduler.duration")),
        ("reactionFadeSeconds", P(.num(0.12), "Brain/Reactions/ReactionCore.swift : ReactionPlayer.fade (private)", copied: true)),
        ("animatorCrossfadeSeconds", P(.num(0.35), "Render/PenguinPoses.swift : CROSSFADE_SECONDS (private)", copied: true)),
        ("animatorBlinkSeconds", P(.num(0.14), "Render/PenguinPoses.swift : BLINK_SECONDS (private)", copied: true)),
        ("animatorSeed", P(.int(20261012), "Render/PenguinPoses.swift : makePenguinSeededRNG(seed:) default")),
        ("flipperRest", P(.num(penguinFlipperRest), "Render/PenguinPoses.swift : penguinFlipperRest")),
    ])

    let sounds: J = .obj([
        ("sampleRate", P(.num(SoundSynth.sampleRate), "Sound/SoundSynth.swift : SoundSynth.sampleRate")),
        ("peakLevel", P(.num(Double(SoundSynth.peakLevel)), "Sound/SoundSynth.swift : SoundSynth.peakLevel")),
        ("ids", P(.arr(SoundID.allCases.map { s in
            .obj([("id", .str(s.rawValue)), ("category", .str(s.category.rawValue)),
                  ("cooldown", .num(s.cooldown)), ("baseGain", .num(s.baseGain))])
        }), "Sound/SoundLogic.swift : SoundID (cooldown seconds, baseGain before master volume)")),
        ("suppressedAfter", P(.obj(SoundID.suppressedAfter.sorted { $0.key.rawValue < $1.key.rawValue }.map { (k, v) in
            (k.rawValue, J.arr(v.map { J.obj([("suppresses", .str($0.0.rawValue)), ("seconds", .num($0.1))]) }))
        }), "Sound/SoundLogic.swift : SoundID.suppressedAfter")),
        ("landingMinSpeed", P(.num(SoundMap.landingMinSpeed), "Sound/SoundLogic.swift : SoundMap.landingMinSpeed")),
        ("bounceMinSpeed", P(.num(SoundMap.bounceMinSpeed), "Sound/SoundLogic.swift : SoundMap.bounceMinSpeed")),
        ("defaultVolume", P(.num(SoundPrefs.defaultVolume), "Sound/SoundLogic.swift : SoundPrefs.defaultVolume")),
        ("quietHoursDefault", P(.nums([Double(QuietHours().startMinute), Double(QuietHours().endMinute)]), "Sound/SoundLogic.swift : QuietHours (start, end minute of day; may wrap midnight)")),
        ("warmPolicy", P(.obj([("idleTimeout", .num(SoundWarmPolicy.idleTimeout)), ("retryBackoff", .num(SoundWarmPolicy.retryBackoff)),
                               ("startLead", .num(SoundWarmPolicy.startLead)), ("freshWindow", .num(SoundWarmPolicy.freshWindow)),
                               ("previewHold", .num(SoundWarmPolicy.previewHold))]), "Sound/SoundLogic.swift : SoundWarmPolicy (mostly Mac audio-engine policy; a WASAPI port may ignore it)")),
    ])

    let update: J = .obj([
        ("maxManifestBytes", P(.int(UpdateManifest.maxManifestBytes), "Update/UpdateLogic.swift : UpdateManifest.maxManifestBytes")),
        ("maxZipBytes", P(.int(UpdateManifest.maxZipBytes), "Update/UpdateLogic.swift : UpdateManifest.maxZipBytes")),
        ("maxNotesChars", P(.int(UpdateManifest.maxNotesChars), "Update/UpdateLogic.swift : UpdateManifest.maxNotesChars")),
        ("checkIntervalSeconds", P(.num(UpdatePolicy.interval), "Update/UpdateLogic.swift : UpdatePolicy.interval")),
        ("minGapSeconds", P(.num(UpdatePolicy.minGap), "Update/UpdateLogic.swift : UpdatePolicy.minGap")),
        ("manualDebounceSeconds", P(.num(UpdatePolicy.manualDebounce), "Update/UpdateLogic.swift : UpdatePolicy.manualDebounce")),
        ("canonicalMessageFormat", P(.str("pengu-update|<version>|<build>|<sha256>|<size>"), "Update/UpdateLogic.swift : UpdateSigning.canonicalMessage (UTF-8 bytes that are signed with Ed25519)")),
        ("signatureBytes", P(.int(64), "Update/UpdateLogic.swift : UpdateManifest.parse (base64 Ed25519 signature must decode to 64 bytes)", copied: true)),
        ("publicKeyBytes", P(.int(32), "Update/UpdateLogic.swift : UpdateSigning.publicKey (base64 raw key, 32 bytes)", copied: true)),
    ])

    func evs(_ a: [(String, Int)]) -> J { .arr(a.map { .obj([("event", .str($0.0)), ("timeoutSeconds", .int($0.1))]) }) }
    let hooks: J = .obj([
        ("serverPermission", P(.num(HookTimeouts.serverPermission), "Agents/HookTimeouts.swift : HookTimeouts.serverPermission (seconds; server gives up first)")),
        ("helperPermission", P(.num(HookTimeouts.helperPermission), "Agents/HookTimeouts.swift : HookTimeouts.helperPermission")),
        ("agentPermission", P(.int(HookTimeouts.agentPermission), "Agents/HookTimeouts.swift : HookTimeouts.agentPermission (Claude + Codex PermissionRequest)")),
        ("serverQuestion", P(.num(HookTimeouts.serverQuestion), "Agents/HookTimeouts.swift : HookTimeouts.serverQuestion")),
        ("helperQuestion", P(.num(HookTimeouts.helperQuestion), "Agents/HookTimeouts.swift : HookTimeouts.helperQuestion")),
        ("agentQuestion", P(.int(HookTimeouts.agentQuestion), "Agents/HookTimeouts.swift : HookTimeouts.agentQuestion")),
        ("agyApprovalAgent", P(.int(HookTimeouts.agyApprovalAgent), "Agents/HookTimeouts.swift : HookTimeouts.agyApprovalAgent")),
        ("eventAgent", P(.int(HookTimeouts.eventAgent), "Agents/HookTimeouts.swift : HookTimeouts.eventAgent")),
        ("claudeEvents", P(evs(HookInstaller.events), "Agents/HookInstaller.swift : HookInstaller.events")),
        ("claudeAskUserQuestionRow", P(.obj([("event", .str("PreToolUse")), ("matcher", .str("AskUserQuestion")),
                                             ("commandSuffix", .str(" --ask")), ("timeoutSeconds", .int(HookTimeouts.agentQuestion))]),
                                       "Agents/HookInstaller.swift : HookInstaller.expectedRows (matcher and ' --ask' suffix are literals there)", copied: true)),
        ("codexEvents", P(evs(CodexHooksFile.events), "Agents/Codex/CodexHooksFile.swift : CodexHooksFile.events")),
        ("antigravityEventShapes", P(.obj(AntigravityHooksFile.shapes.sorted { $0.key < $1.key }.map { ($0.key, J.str(String(describing: $0.value))) }),
                                     "Agents/Antigravity/AntigravityHooksFile.swift : AntigravityHooksFile.shapes (flat | grouped)")),
        ("antigravityPreToolUseApprovalGated", P(.strs(["edit_file", "multi_replace_file_content", "replace_file_content", "run_command", "write_file", "write_to_file"]),
                                                 "PenguHook/main.swift : agyGatedTools (top-level in a separate target, sorted here)", copied: true)),
        ("hookServerMaxMessageBytes", P(.int(1_048_576), "Agents/HookServer.swift : HookServer.maxMessageBytes (also PenguHook maxInput)", copied: true)),
        ("hookServerMaxConnections", P(.int(32), "Agents/HookServer.swift : HookServer.maxConnections", copied: true)),
        ("hookServerReadTimeoutSeconds", P(.num(5), "Agents/HookServer.swift : HookServer.readTimeout", copied: true)),
        ("helperEventWaitSeconds", P(.num(0.3), "PenguHook/main.swift : eventWait", copied: true)),
    ])

    return .obj([
        ("schemaVersion", .int(1)),
        ("generatedFrom", .str(generatedFromText)),
        ("conventions", .str("Every entry is {value, source, origin}. Lengths in design points (the 200x240 window), time in seconds, angles in radians. origin=copied means the number was typed into the exporter because the symbol is private or not linkable.")),
        ("petGeometry", geometry),
        ("petLogic", logic),
        ("petFlightTuning", flight),
        ("sitCarryAndAnimator", sitCarry),
        ("sounds", sounds),
        ("update", update),
        ("agentHooks", hooks),
    ])
}
