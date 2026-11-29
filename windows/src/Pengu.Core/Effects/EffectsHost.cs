namespace Pengu.Core.Effects;

/// <summary>
/// PHASE 8. Port of Swift EffectsHost (Sources/Pengu/Effects/OverlayEffect.swift) as the brain's IBrainEffects: owns the
/// current effect, hands the brain its body pose and the overlay its drawing. No effect = zero cost (the host draws
/// nothing; the pet loop skips the layers). The worn outfits are not here (Windows keeps them in the 3D pass: PetOutfit).
/// One instance per brain (the pet's, and the panel stage's for previews). Not thread-safe: the brain's thread only,
/// except <see cref="IsActive"/> / <see cref="Draw"/>, which the same render loop calls right after advancing.
/// </summary>
public sealed class EffectsHost : IBrainEffects
{
    IOverlayEffect? effect;
    PenguinAnchors anchors = new();

    public Action? OnSceneEnded { get; set; }
    public IOverlayEffect? Effect => effect;
    public PenguinAnchors Anchors => anchors;
    public bool IsActive => effect != null;
    public FallScene? Scene => effect as FallScene;
    public bool HasScene => Scene != null;
    public bool SceneIsLive => Scene?.Live ?? false;
    public double? WindowFallLimit() => Scene?.WindowFallLimit();
    public void WindowLanded() => Scene?.WindowLanded();

    public void Play(IOverlayEffect e) => effect = e;

    public void Stop()
    {
        if (effect == null) return;
        effect = null;
        OnSceneEnded?.Invoke();
    }

    /// <summary>Steps the effect; returns the body pose to drive the penguin with (null = no scene, brain behaves normally).</summary>
    public ReactionPose? Advance(double dt)
    {
        if (effect is not { } e) return null;
        e.Update(dt, anchors);
        if (e.IsFinished) { Stop(); return null; }
        return (e as FallScene)?.Pose;
    }

    /// <summary>After the brain posed the scene: measure the landmarks for the next update and the draw.</summary>
    public void FinishFrame(PenguinScene scene)
    {
        if (effect == null) return;
        anchors = scene.MeasureAnchors();
    }

    /// <summary>Draws one layer: <paramref name="viewWidth"/> = the target's width in device px (the 400 px prototype
    /// canvas is scaled to it, like the Mac host's view width / FX.W).</summary>
    public void Draw(CgContext ctx, double viewWidth, OverlayLayer layer)
    {
        if (effect is not { } e) return;
        ctx.SaveGState();
        double k = viewWidth / FX.W;
        ctx.ScaleBy(k, k);
        e.Draw(ctx, new SizeD(FX.W, FX.H), anchors, layer);
        ctx.RestoreGState();
    }

    // ---- drag / throw (Swift DragThrowScene via PenguinBrain) ----

    DragThrowScene? Drag => effect as DragThrowScene;
    public bool HasDragScene => Drag != null;
    public bool DragDizzyActive => Drag?.DizzyActive ?? false;

    public bool StartDrag()
    {
        var d = new DragThrowScene();
        d.StartHeld();
        Play(d);
        return true;
    }

    public void FeedDrag(PetMotion motion, double dt) => Drag?.Feed(DragInput.From(motion), dt);
    public void DragThrown(VectorD velocity) => Drag?.OnThrown(velocity);
    public void DragBounced(double speed, VectorD normal) => Drag?.OnBounced(speed, normal);
    public void DragWallSplat(int side) => Drag?.OnWallSplat(side);
    public void DragCeilingBonk() => Drag?.OnCeilingBonk();
    public void DragSettled() => Drag?.OnSettled();
    public bool HasDragPreview(string name) => DragThrowScene.Preview(name) != null;
    public void PlayDragPreview(string name) { if (DragThrowScene.Preview(name) is { } d) Play(d); }

    // ---- fall scenes (Swift FallDirector / PenguinBrain.playScene) ----

    public string? PlayFall(double height, string? lastSceneId, double roll)
    {
        if (FallDirector.Pick(height, lastSceneId, roll) is not { } make) return null;
        var s = make();
        s.Live = true;
        s.ConfigureLive(height);
        Play(s);
        return s.Id;
    }

    public bool PlayFallPreview(string name)
    {
        if (FallDirector.Create(name) is not { } s) return false;
        s.Live = false;
        Play(s);
        return true;
    }

    public void PlaySmallDrop() => Play(new SmallDropScene());
}
