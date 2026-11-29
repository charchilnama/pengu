using System.Runtime.InteropServices;
using Vortice.D3DCompiler;
using Vortice.Direct3D;

namespace Pengu.Render;

/// <summary>Embedded HLSL sources and runtime compilation for the phase 5 passes (same flags as PenguinRenderer).</summary>
internal static class ShaderKit
{
    public static string Load(string logicalName)
    {
        using var s = typeof(ShaderKit).Assembly.GetManifestResourceStream(logicalName)
            ?? throw new InvalidOperationException($"embedded shader {logicalName} missing");
        using var r = new StreamReader(s);
        return r.ReadToEnd();
    }

    public static byte[] Compile(string src, string entry, string profile, string fileName)
    {
        var res = Compiler.Compile(src, Array.Empty<ShaderMacro>(), null!, entry, fileName, profile,
            ShaderFlags.OptimizationLevel3, EffectFlags.None, out Blob? blob, out Blob? errors);
        if (res.Failure || blob == null)
        {
            string msg = errors != null ? Marshal.PtrToStringAnsi(errors.BufferPointer) ?? "" : res.ToString();
            throw new InvalidOperationException($"HLSL compile failed ({fileName}:{entry}): {msg}");
        }
        var bytes = blob.AsBytes();
        blob.Dispose();
        errors?.Dispose();
        return bytes;
    }
}
