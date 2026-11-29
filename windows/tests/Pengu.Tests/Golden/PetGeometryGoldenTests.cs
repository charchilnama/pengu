using System.Numerics;
using System.Text.Json;
using Pengu.Core;
using Xunit;

namespace Pengu.Tests.Golden;

public class PetGeometryGoldenTests
{
    static JsonElement G => Spec.Golden("pet_geometry.json");
    static JsonElement P => Spec.Params.GetProperty("petGeometry");
    static double[] V(string name)
    {
        var v = P.GetProperty(name).GetProperty("value");
        return v.ValueKind == JsonValueKind.Number ? [v.GetDouble()] : Spec.Doubles(v);
    }

    [Fact]
    public void ProjectMatchesWithin1e3WindowPoints()
    {
        var m = new Mismatches();
        foreach (var row in G.GetProperty("project").EnumerateArray())
        {
            var r = Spec.Doubles(row);
            var w = PetGeometry.ProjectMac(new((float)r[0], (float)r[1], (float)r[2]));
            m.Near(w.X, r[3], 1e-3, 0, $"project({r[0]},{r[1]},{r[2]}).x");
            m.Near(w.Y, r[4], 1e-3, 0, $"project({r[0]},{r[1]},{r[2]}).y");
            // top-left variant is the vertical flip
            var t = PetGeometry.Project(new((float)r[0], (float)r[1], (float)r[2]));
            m.Near(t.Y, PetGeometry.Height - r[4], 1e-3, 0, $"projectTopLeft.y({r[0]},{r[1]},{r[2]})");
        }
        Assert.True(m.Checked > 100);
        m.AssertNone("PetGeometry.project");
    }

    [Fact]
    public void IsOverBodyFlagsMatchForNoItemAndEachHeadItem()
    {
        var m = new Mismatches();
        var seen = new List<string>();
        foreach (var set in G.GetProperty("isOverBody").EnumerateArray())
        {
            var h = set.GetProperty("headgear");
            string? id = h.ValueKind == JsonValueKind.Null ? null : h.GetString();
            seen.Add(id ?? "none");
            var rects = PetGeometry.HeadgearRectsFor(id);
            if (id is not null) Assert.NotEmpty(rects);
            foreach (var pt in set.GetProperty("points").EnumerateArray())
            {
                var r = Spec.Doubles(pt);
                bool want = r[2] != 0;
                m.Equal(PetGeometry.IsOverBodyMac(( float)r[0], (float)r[1], rects), want, $"{id ?? "none"} isOverBody({r[0]},{r[1]})");
                // top-left API must agree on the flipped point
                if (id is null)
                    m.Equal(PetGeometry.IsOverBody((float)r[0], PetGeometry.Height - (float)r[1]) , PetGeometry.IsOverBodyMac((float)r[0], (float)r[1]), $"topLeft({r[0]},{r[1]})");
            }
        }
        Assert.Equal(["none", "beanie", "partyhat", "tophat", "headphones"], seen);
        m.AssertNone("PetGeometry.isOverBody");
    }

    [Fact]
    public void SetHeadgearDrivesIsOverBodyMac()
    {
        // Runs against global state; restore it afterwards. Only compares with the same rects, so a parallel test cannot break it.
        try
        {
            PetGeometry.SetHeadgear("tophat");
            Assert.Equal(PetGeometry.HeadgearRectsFor("tophat").Length, PetGeometry.HeadgearRects.Count);
            PetGeometry.SetHeadgear("nope");
            Assert.Empty(PetGeometry.HeadgearRects);
        }
        finally { PetGeometry.SetHeadgear(null); }
    }

    [Fact]
    public void WindowScaleCasesMatch()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("windowScale").EnumerateArray())
        {
            float s = (float)c.GetProperty("scale").GetDouble();
            var size = Spec.Doubles(c.GetProperty("windowSize"));
            var feet = Spec.Doubles(c.GetProperty("windowFeet"));
            var head = Spec.Doubles(c.GetProperty("windowHead"));
            var top = Spec.Doubles(c.GetProperty("windowHeadTop"));
            var body = Spec.Doubles(c.GetProperty("windowBodyRect"));
            string k = $"scale {s}";
            var ws = PetGeometry.WindowSizeAt(s);
            m.Near(ws.X, size[0], 1e-3, 0, k + " size.w"); m.Near(ws.Y, size[1], 1e-3, 0, k + " size.h");
            var f = PetGeometry.WindowFeetAt(s); m.Near(f.X, feet[0], 1e-3, 0, k + " feet.x"); m.Near(f.Y, feet[1], 1e-3, 0, k + " feet.y");
            var hd = PetGeometry.WindowHeadAt(s); m.Near(hd.X, head[0], 1e-3, 0, k + " head.x"); m.Near(hd.Y, head[1], 1e-3, 0, k + " head.y");
            var ht = PetGeometry.WindowHeadTopAt(s); m.Near(ht.X, top[0], 1e-3, 0, k + " headTop.x"); m.Near(ht.Y, top[1], 1e-3, 0, k + " headTop.y");
            var b = PetGeometry.WindowBodyRectAt(s);
            m.Near(b.X, body[0], 1e-3, 0, k + " body.x"); m.Near(b.Y, body[1], 1e-3, 0, k + " body.y");
            m.Near(b.W, body[2], 1e-3, 0, k + " body.w"); m.Near(b.H, body[3], 1e-3, 0, k + " body.h");
            foreach (var pt in c.GetProperty("isOverWindowBody_x_y_hit").EnumerateArray())
            {
                var r = Spec.Doubles(pt);
                m.Equal(PetGeometry.IsOverWindowBodyAt(s, (float)r[0], (float)r[1], []), r[2] != 0, $"{k} isOverWindowBody({r[0]},{r[1]})");
            }
        }
        m.AssertNone("PetGeometry window scale");
    }

    [Fact]
    public void ParamsConstantsAndLandmarksMatch()
    {
        var m = new Mismatches();
        var ps = V("panelSize"); m.Near(PetGeometry.Width, ps[0], 1e-9, 1e-9, "width"); m.Near(PetGeometry.Height, ps[1], 1e-9, 1e-9, "height");
        m.Near(PetGeometry.ReferenceHeight, V("referenceHeight")[0], 1e-9, 1e-9, "referenceHeight");
        var tgt = V("cameraTarget");
        m.Near(PenguinCamera.PetTarget.X, tgt[0], 1e-6, 0, "target.x"); m.Near(PenguinCamera.PetTarget.Y, tgt[1], 1e-6, 0, "target.y"); m.Near(PenguinCamera.PetTarget.Z, tgt[2], 1e-6, 0, "target.z");
        m.Near(PenguinCamera.PetDistance, V("cameraDistance")[0], 1e-6, 0, "distance");
        m.Near(PenguinCamera.PetElevation, V("cameraElevation")[0], 1e-6, 0, "elevation");
        m.Near(PenguinCamera.PetFovY, V("fovYDegrees")[0], 1e-6, 0, "fovY");
        m.Near(PenguinCamera.PetAspect, V("aspect")[0], 1e-6, 0, "aspect");

        var (vp, eye) = PenguinCamera.Pet();
        var e = V("cameraEye");
        m.Near(eye.X, e[0], 1e-4, 1e-5, "eye.x"); m.Near(eye.Y, e[1], 1e-4, 1e-5, "eye.y"); m.Near(eye.Z, e[2], 1e-4, 1e-5, "eye.z");
        var want = V("viewProj");
        Vector4[] cols = [vp.C0, vp.C1, vp.C2, vp.C3];
        for (int c = 0; c < 4; c++)
            for (int r = 0; r < 4; r++)
                m.Near(cols[c][r], want[c * 4 + r], 1e-4, 1e-5, $"viewProj[col {c}][row {r}]");

        void Pt(string n, Vector2 v) { var w = V(n); m.Near(v.X, w[0], 1e-3, 0, n + ".x"); m.Near(v.Y, w[1], 1e-3, 0, n + ".y"); }
        Pt("feetPoint", PetGeometry.FeetPointMac); Pt("headPoint", PetGeometry.HeadPointMac); Pt("headTop", PetGeometry.HeadTopMac);
        var br = V("bodyRect"); var b = PetGeometry.BodyRectMac;
        m.Near(b.X, br[0], 1e-3, 0, "bodyRect.x"); m.Near(b.Y, br[1], 1e-3, 0, "bodyRect.y"); m.Near(b.W, br[2], 1e-3, 0, "bodyRect.w"); m.Near(b.H, br[3], 1e-3, 0, "bodyRect.h");

        // head item boxes (model space, Float) and the resulting window rects
        foreach (var item in P.GetProperty("headgearBoxesModelSpace").GetProperty("value").EnumerateObject())
        {
            var boxes = PetGeometry.HeadgearBoxes[item.Name];
            Assert.Equal(item.Value.GetArrayLength(), boxes.Length);
            int i = 0;
            foreach (var bx in item.Value.EnumerateArray())
            {
                var a = Spec.Doubles(bx); var c = boxes[i++];
                m.Near(c.Item1, a[0], 1e-6, 0, $"{item.Name} box{i} xmin"); m.Near(c.Item2, a[1], 1e-6, 0, $"{item.Name} box{i} xmax");
                m.Near(c.Item3, a[2], 1e-6, 0, $"{item.Name} box{i} ymin"); m.Near(c.Item4, a[3], 1e-6, 0, $"{item.Name} box{i} ymax");
            }
        }
        foreach (var item in P.GetProperty("headgearRectsWindowPoints").GetProperty("value").EnumerateObject())
        {
            var rects = PetGeometry.HeadgearRectsFor(item.Name);
            Assert.Equal(item.Value.GetArrayLength(), rects.Length);
            int i = 0;
            foreach (var rr in item.Value.EnumerateArray())
            {
                var a = Spec.Doubles(rr); var c = rects[i++];
                m.Near(c.X, a[0], 1e-3, 0, $"{item.Name} rect{i}.x"); m.Near(c.Y, a[1], 1e-3, 0, $"{item.Name} rect{i}.y");
                m.Near(c.W, a[2], 1e-3, 0, $"{item.Name} rect{i}.w"); m.Near(c.H, a[3], 1e-3, 0, $"{item.Name} rect{i}.h");
            }
        }
        m.AssertNone("petGeometry params");
    }
}
