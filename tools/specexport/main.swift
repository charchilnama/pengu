import Foundation

// specexport: writes deterministic golden data for the Windows (C#) port.
// Usage: specexport [output-dir]   (default: ../../windows/spec relative to this tool's directory, or ./spec when run elsewhere)
// Same input sources must give byte-identical output on every run (no clocks, no random, no absolute paths).

let generatedFromText = "tools/specexport (Swift exporter in the Pengu Mac repo) run against the Mac sources under Sources/Pengu; double-precision unless a value says Float; floats printed with 9 significant digits"

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write(Data(("specexport: " + msg + "\n").utf8))
    exit(1)
}

let args = CommandLine.arguments
guard args.count <= 2 else { fail("usage: specexport [output-dir]") }
let outDir: URL
if args.count == 2 {
    outDir = URL(fileURLWithPath: args[1], isDirectory: true)
} else {
    outDir = URL(fileURLWithPath: "windows/spec", isDirectory: true)
}

let files: [(String, () -> J)] = [
    ("params.json", exportParams),
    ("golden/reaction_clips.json", exportClips),
    ("golden/reaction_player.json", exportPlayer),
    ("golden/couple_clips.json", exportCoupleClips),
    ("golden/helpers.json", exportHelpers),
    ("golden/base_poses.json", exportBasePoses),
    ("golden/pet_geometry.json", exportGeometry),
    ("golden/pet_logic.json", exportPetLogic),
    ("golden/pet_flight.json", exportFlights),
    ("golden/sit_carry.json", exportSitCarry),
    ("golden/sounds.json", exportSounds),
    ("golden/update.json", exportUpdate),
]
for (name, make) in files {
    let before = nonFiniteCount
    let j = make()
    if nonFiniteCount != before { fail("\(name): \(nonFiniteCount - before) NaN/inf value(s)") }
    do { try JSONWriter.write(j, to: outDir.appendingPathComponent(name)) } catch { fail("cannot write \(name): \(error)") }
    print("wrote \(name)")
}

// The baked sprite atlas lives next to the spec folder: windows/assets/atlas.png.
SpriteAtlas.configure(folder: outDir.absoluteURL.appendingPathComponent("../../Resources/sprites").standardizedFileURL)
exportAtlas(to: outDir.deletingLastPathComponent().appendingPathComponent("assets/atlas.png"))
print("wrote assets/atlas.png")
