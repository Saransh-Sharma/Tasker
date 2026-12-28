"""Compile the app's actual pool against real packed Metal datasets on macOS.
The old path recreated textures every time a scene was mounted or resized.
Compare with that same load routine, eliminating disk I/O from both paths.
"""
from pathlib import Path
import subprocess
import tempfile

src = Path("LifeBoard/Foundation/Design/ScenicSurface.swift").read_text()
start = src.index("private final class ScenicTexturePool")
end = src.index("// End of portable texture pool.", start)
code = "import Foundation\nimport Metal\n" + src[start:end] + r'''
guard let device = MTLCreateSystemDefaultDevice() else { fatalError("Metal required") }
let names = ["SkyGeometry", "SkyFilm", "SkyCloud", "SkyReservoir", "SkyMorning", "SkyNight", "SkyDawn"]
let bytes = try Dictionary(uniqueKeysWithValues: names.map { key in
    (key, try Data(contentsOf: URL(fileURLWithPath:
         "LifeBoard/Assets.xcassets/SceneLighting/\(key).dataset/payload.bin")))
})
var uploads = 0
private let pool = ScenicTexturePool(device:device) { key in uploads += 1; return bytes[key] }
func fingerprint(_ map: MTLTexture) -> [UInt8] {
    var sample=[UInt8](repeating:0,count:4)
    map.getBytes(&sample, bytesPerRow:4, from:MTLRegionMake2D(99,312,1,1),mipmapLevel:0)
    return sample
}
func verify() {
    let first = pool.textures(for:"SkyMorning")!
    let pixel = 4*(312*768+99)
    precondition(fingerprint(first[0]) == Array(bytes["SkyMorning"]![pixel..<(pixel+4)]))
    let second = pool.textures(for:"SkyNight")!
    precondition(first[0] !== second[0] && first[1] === second[1] && uploads == 6)
    precondition(pool.textures(for:"SkyMorning")![0] === first[0])
    _ = pool.textures(for:"SkyDawn")!
    precondition(pool.textures(for:"SkyNight")![0] !== second[0] && uploads == 8)
    pool.purge()
    precondition(pool.textures(for:"SkyMorning")![0] !== first[0] && uploads == 13)
    precondition(pool.textures(for:"Absent") == nil)
    precondition(pool.textures(for:"SkyMorning") != nil)
}
verify()
func bench(cold: Bool) -> (samples: [Double], loads: Int) {
    pool.purge()
    for phase in ["SkyMorning","SkyNight"] { _=pool.textures(for:phase) }
    let before=uploads
    var durations=[Double]()
    for i in 0..<72 {
        autoreleasepool {
            if cold { pool.purge() }
            let key = i%2==0 ? "SkyMorning" : "SkyNight"
            let start = DispatchTime.now().uptimeNanoseconds
            let set = pool.textures(for:key)!
            let stop = DispatchTime.now().uptimeNanoseconds
            precondition(set.count==5 && set[0].width==768 && set[4].height==256)
            if i>=8 { durations.append(Double(stop-start)/1000) }
        }
    }
    return (durations.sorted(),uploads-before)
}
let warm = bench(cold:false)
let cold = bench(cold:true)
precondition(cold.loads == 72*5 && warm.loads == 0)
print(device.name, "two alternating phases, 8 warm-up and 64 measured requests")
print("Cold median \(cold.samples[32]) µs, p95 \(cold.samples[60]) µs")
print("Warm median \(warm.samples[32]) µs, p95 \(warm.samples[60]) µs")
print("Uploads over 72 repeated requests \(cold.loads) vs \(warm.loads)")
print("Median speedup \(Int(cold.samples[32]/max(warm.samples[32],0.001)))× for texture setup only")
print("Readback, eviction, missing asset, warm reuse and purge passed")
'''
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory)
    (path/'pool.swift').write_text(code)
    subprocess.run(["xcrun","swiftc","-O",str(path/"pool.swift"),"-o",str(path/"pool")],check=True)
    subprocess.run([str(path/"pool")],check=True)
