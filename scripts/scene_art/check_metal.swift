// Run with xcrun swift scripts/scene_art/check_metal.swift on a Metal Mac.
// Offscreen shader diagnostic. Excludes SwiftUI, presentation and texture upload.
import Foundation
import MetalKit

guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
    fatalError("A Metal device is required")
}
let source = try String(contentsOfFile: "LifeBoard/Foundation/Design/ScenicPass.metal", encoding: .utf8)
let library = try device.makeLibrary(source: source, options: nil)
let pipeline = try device.makeComputePipelineState(function: library.makeFunction(name: "resolveScenicFrame")!)
func map(_ key: String, _ w: Int, _ h: Int, depth: Int = 1, channels: Int = 4) throws -> MTLTexture {
    let path = "LifeBoard/Assets.xcassets/SceneLighting/Sky\(key).dataset/payload.bin"
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    let stride = w * channels
    precondition(data.count == stride * h * depth)
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: channels == 1 ? .r8Unorm : .rgba8Unorm,
                                                    width: w, height: h, mipmapped: false)
    if depth > 1 { d.textureType = .type3D; d.depth = depth }
    d.storageMode = .shared
    d.usage = .shaderRead
    let texture = device.makeTexture(descriptor: d)!
    data.withUnsafeBytes {
        texture.replace(region: MTLRegionMake3D(0,0,0,w,h,depth), mipmapLevel: 0, slice: 0,
                        withBytes: $0.baseAddress!, bytesPerRow: stride, bytesPerImage: depth > 1 ? stride*h : 0)
    }
    return texture
}
let pulse = CommandLine.arguments.contains("--interaction")
let waves = try map("Reservoir",256,256)
let geo = try map("Geometry",768,1551)
let film = try map("Film",32,32,depth:32)
let clouds = try map("Cloud",768,256,channels:1)
for phase in ["Morning","Night","Dawn","Midday","GoldenHour","Twilight"] {
let image = try map(phase,768,1551)
for mode in ["spatial", "temporal", "temporal + scroll shutter"] {
for (w,h) in [(590,1278), (393,852)] {
    func texture(_ format: MTLPixelFormat) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
        d.storageMode = .shared
        d.usage = [.shaderWrite,.shaderRead]
        return device.makeTexture(descriptor: d)!
    }
    let history = [texture(.rgba8Unorm), texture(.rgba8Unorm)]
    let result = texture(.bgra8Unorm)
    let sx = Float(w*image.height)/Float(h*image.width)
    func read() -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: w*h*4)
        result.getBytes(&bytes, bytesPerRow: 4*w, from: MTLRegionMake2D(0,0,w,h), mipmapLevel: 0)
        precondition(stride(from: 3, to: bytes.count, by: 4).allSatisfy { bytes[$0] == 255 })
        return bytes
    }
    var samples: [Double] = []
    var first: [UInt8] = []
    // Keep the final three diagnostic dispatches out of all timings. Freeze
    // camera, wave, wind and jitter, changing only the age of the touch.
    let checkResponse = pulse && w == 393 && mode == "temporal"
    for i in 0...(checkResponse ? 67 : 64) {
        let reset = i == 0 || i >= 64
        let t = reset ? Float.zero : Float(i)*Float.pi/480
        let shift: Float = reset || mode == "spatial" ? 0 : (i % 2 == 0 ? 0.25 : -0.25)
        var age: Float = reset || !pulse ? -1 : Float(i)/30
        if i == 65 || i == 67 { age = 0.42 }
        if i == 66 { age = 1.6 }
        var params = (SIMD4<Float>(sx,1,(1-sx)/2,0), SIMD4<Float>(t,t-Float.pi/480,1/30,0.28),
                      SIMD4<Float>(shift,-shift,mode.hasSuffix("shutter") && !reset ? 3/Float(h) : 0, reset || mode == "spatial" ? 0 : 1),
                      SIMD4<Float>(0.76,0.13,0.3,phase == "Night" ? 1 : 0),
                      SIMD4<Float>(1,0,1,mode.hasSuffix("shutter") ? 1 : 0), SIMD4<Float>(age,i == 67 ? 0 : 1,0,0))
        let buffer = queue.makeCommandBuffer()!
        let encoder = buffer.makeComputeCommandEncoder()!
        encoder.setComputePipelineState(pipeline)
        encoder.setTextures([image,history[i%2],history[1-i%2],result,geo,film,clouds,waves], range: 0..<8)
        encoder.setBytes(&params,length: MemoryLayout.size(ofValue: params),index: 0)
        encoder.dispatchThreadgroups(MTLSize(width:(w+7)/8,height:(h+7)/8,depth:1),
                                     threadsPerThreadgroup:MTLSize(width:8,height:8,depth:1))
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        precondition(buffer.status == .completed)
        if i == 0 { first = read() }
        if i == 63 { precondition(first != read()) }
        if i == 64 { precondition(first == read(), "History survived an invalidation") }
        if i == 65 || i == 67 {
            let test = read()
            // In this crop, the upper third is sky and ridges. The lower
            // third contains the lake. The scenario with detail disabled
            // may change aerial perspective in the mountains.
            let lower = w*h*4*2/3
            if i == 65 {
                precondition(test.prefix(w*h*4/3) == first.prefix(w*h*4/3), "Ripple escaped into the header")
                let changed = (lower..<first.count).filter { first[$0] != test[$0] }.count
                precondition(changed > 32, "Expected lake response")
            } else {
                precondition(test[lower...] == first[lower...], "Reduced mode still draws the touch ring")
            }
        }
        if i == 66 { precondition(first == read(), "Expired ripple still visible") }
        if (4...63).contains(i) { samples.append(1000*(buffer.gpuEndTime-buffer.gpuStartTime)) }
    }
    samples.sort()
    print(device.name,phase,mode, "\(w)×\(h)",String(format:"60 GPU samples · median %.3f ms · p95 %.3f ms",samples[30],samples[56]))
}
}
}
