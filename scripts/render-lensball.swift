#!/usr/bin/env swift
import Foundation
import Metal
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import simd

struct LensballUniforms {
    var rotation: simd_float4x4
    var lightDir: SIMD2<Float>
    var sunIntensity: Float
    var hasFrame: Float
    var lightColor: SIMD4<Float>
}

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    fputs("usage: render-lensball.swift <Lensball.metal> <output.png>\n", stderr)
    exit(1)
}

let metalPath = arguments[1]
let outputPath = arguments[2]
let source = try String(contentsOfFile: metalPath, encoding: .utf8)

guard let device = MTLCreateSystemDefaultDevice() else {
    fputs("Metal device unavailable\n", stderr)
    exit(1)
}

let library: MTLLibrary
do {
    library = try device.makeLibrary(source: source, options: nil)
} catch {
    fputs("Lensball shader failed to compile: \(error)\n", stderr)
    exit(1)
}

guard let vertex = library.makeFunction(name: "lensball_vertex"),
      let fragment = library.makeFunction(name: "lensball_fragment"),
      let queue = device.makeCommandQueue() else {
    fputs("Lensball shader functions missing\n", stderr)
    exit(1)
}

let pipelineDescriptor = MTLRenderPipelineDescriptor()
pipelineDescriptor.vertexFunction = vertex
pipelineDescriptor.fragmentFunction = fragment
pipelineDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
let pipeline = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)

let size = 256
let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
    pixelFormat: .bgra8Unorm,
    width: size,
    height: size,
    mipmapped: false
)
textureDescriptor.usage = [.renderTarget, .shaderRead]
textureDescriptor.storageMode = .shared
guard let target = device.makeTexture(descriptor: textureDescriptor) else {
    fputs("Unable to create render target\n", stderr)
    exit(1)
}

let cameraDescriptor = MTLTextureDescriptor.texture2DDescriptor(
    pixelFormat: .bgra8Unorm,
    width: 64,
    height: 64,
    mipmapped: false
)
cameraDescriptor.usage = .shaderRead
cameraDescriptor.storageMode = .shared
guard let camera = device.makeTexture(descriptor: cameraDescriptor) else {
    fputs("Unable to create camera texture\n", stderr)
    exit(1)
}

var cameraPixels = [UInt8](repeating: 0, count: 64 * 64 * 4)
for y in 0..<64 {
    for x in 0..<64 {
        let i = (y * 64 + x) * 4
        let checker = ((x / 8) + (y / 8)) % 2 == 0
        cameraPixels[i + 0] = checker ? 40 : 210
        cameraPixels[i + 1] = UInt8(40 + y * 3)
        cameraPixels[i + 2] = checker ? 200 : 50
        cameraPixels[i + 3] = 255
    }
}
camera.replace(
    region: MTLRegionMake2D(0, 0, 64, 64),
    mipmapLevel: 0,
    withBytes: cameraPixels,
    bytesPerRow: 64 * 4
)

let pass = MTLRenderPassDescriptor()
pass.colorAttachments[0].texture = target
pass.colorAttachments[0].loadAction = .clear
pass.colorAttachments[0].storeAction = .store
pass.colorAttachments[0].clearColor = MTLClearColor(red: 0.12, green: 0.18, blue: 0.22, alpha: 1)

guard let commandBuffer = queue.makeCommandBuffer(),
      let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
    fputs("Unable to encode lensball render\n", stderr)
    exit(1)
}

var uniforms = LensballUniforms(
    rotation: matrix_identity_float4x4,
    lightDir: SIMD2<Float>(0.45, 0.72),
    sunIntensity: 0.9,
    hasFrame: 1,
    lightColor: SIMD4<Float>(1, 0.96, 0.88, 1)
)
encoder.setRenderPipelineState(pipeline)
encoder.setFragmentBytes(&uniforms, length: MemoryLayout<LensballUniforms>.stride, index: 0)
encoder.setFragmentTexture(camera, index: 0)
encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
encoder.endEncoding()
commandBuffer.commit()
commandBuffer.waitUntilCompleted()

var pixels = [UInt8](repeating: 0, count: size * size * 4)
target.getBytes(
    &pixels,
    bytesPerRow: size * 4,
    from: MTLRegionMake2D(0, 0, size, size),
    mipmapLevel: 0
)

var whiteCount = 0
var darkCount = 0
var colorfulCount = 0
let center = size / 2
for y in 0..<size {
    for x in 0..<size {
        let dx = x - center
        let dy = y - center
        if dx * dx + dy * dy > (center - 8) * (center - 8) { continue }
        let i = (y * size + x) * 4
        let b = Int(pixels[i])
        let g = Int(pixels[i + 1])
        let r = Int(pixels[i + 2])
        if r > 240 && g > 240 && b > 240 { whiteCount += 1 }
        if r < 30 && g < 30 && b < 30 { darkCount += 1 }
        if abs(r - g) > 25 || abs(g - b) > 25 { colorfulCount += 1 }
    }
}

let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let context = CGContext(
    data: &pixels,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: size * 4,
    space: colorSpace,
    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
), let image = context.makeImage() else {
    fputs("Unable to create snapshot image\n", stderr)
    exit(1)
}

let url = URL(fileURLWithPath: outputPath)
guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fputs("Unable to create PNG destination\n", stderr)
    exit(1)
}
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else {
    fputs("Unable to write PNG\n", stderr)
    exit(1)
}

print("lensball snapshot \(outputPath)")
print("interior white pixels: \(whiteCount)")
print("interior dark pixels: \(darkCount)")
print("interior colorful pixels: \(colorfulCount)")

if whiteCount > 800 {
    fputs("Snapshot looks like an opaque white disc\n", stderr)
    exit(1)
}
if colorfulCount < 400 {
    fputs("Snapshot does not show a refracted scene\n", stderr)
    exit(1)
}
