#!/usr/bin/env swift
import Foundation
import Metal
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import simd

struct OrbUniforms {
    var rotation: SIMD4<Float>
    var size: SIMD2<Float>
    var lightDir: SIMD2<Float>
    var time: Float
    var sunIntensity: Float
    var warmth: Float
    var rippleAge: Float
    var lightColor: SIMD4<Float>
}

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    fputs("usage: render-liquid-orb.swift <LiquidGlassOrb.metal> <output-dir>\n", stderr)
    exit(1)
}

let metalPath = arguments[1]
let outputDir = arguments[2]
let source = try String(contentsOfFile: metalPath, encoding: .utf8)
try FileManager.default.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

guard let device = MTLCreateSystemDefaultDevice() else {
    fputs("Metal device unavailable\n", stderr)
    exit(1)
}

let library: MTLLibrary
do {
    library = try device.makeLibrary(source: source, options: nil)
} catch {
    fputs("Liquid glass orb shader failed to compile: \(error)\n", stderr)
    exit(1)
}

guard let vertex = library.makeFunction(name: "orb_vertex"),
      let fragment = library.makeFunction(name: "orb_fragment"),
      let queue = device.makeCommandQueue() else {
    fputs("Orb shader functions missing\n", stderr)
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

struct Shot {
    var name: String
    var lightDir: SIMD2<Float>
    var warmth: Float
    var lightColor: SIMD4<Float>
    var rotation: SIMD4<Float>
}

let shots: [Shot] = [
    Shot(name: "sun-left-rot0", lightDir: SIMD2(-0.85, 0.25), warmth: 0.85, lightColor: SIMD4(1.0, 0.72, 0.42, 1), rotation: SIMD4(0, 0, 0, 1)),
    Shot(name: "sun-left-rot1", lightDir: SIMD2(-0.85, 0.25), warmth: 0.85, lightColor: SIMD4(1.0, 0.72, 0.42, 1), rotation: SIMD4(0.35, 0.55, 0.15, 0.74)),
    Shot(name: "sun-top-rot0", lightDir: SIMD2(0.05, 0.92), warmth: 0.5, lightColor: SIMD4(1.0, 0.98, 0.94, 1), rotation: SIMD4(0, 0, 0, 1)),
    Shot(name: "sun-top-rot1", lightDir: SIMD2(0.05, 0.92), warmth: 0.5, lightColor: SIMD4(1.0, 0.98, 0.94, 1), rotation: SIMD4(0.35, 0.55, 0.15, 0.74)),
    Shot(name: "sun-right-rot0", lightDir: SIMD2(0.88, 0.18), warmth: 0.2, lightColor: SIMD4(0.62, 0.76, 1.0, 1), rotation: SIMD4(0, 0, 0, 1)),
    Shot(name: "sun-right-rot1", lightDir: SIMD2(0.88, 0.18), warmth: 0.2, lightColor: SIMD4(0.62, 0.76, 1.0, 1), rotation: SIMD4(0.35, 0.55, 0.15, 0.74))
]

func writePNG(pixels: inout [UInt8], to path: String) {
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
    let url = URL(fileURLWithPath: path)
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fputs("Unable to create PNG destination\n", stderr)
        exit(1)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        fputs("Unable to write PNG\n", stderr)
        exit(1)
    }
}

var failed = false
for shot in shots {
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = target
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    pass.colorAttachments[0].clearColor = MTLClearColor(red: 0.08, green: 0.10, blue: 0.12, alpha: 1)

    guard let commandBuffer = queue.makeCommandBuffer(),
          let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
        fputs("Unable to encode orb render\n", stderr)
        exit(1)
    }

    var uniforms = OrbUniforms(
        rotation: shot.rotation,
        size: SIMD2(Float(size), Float(size)),
        lightDir: shot.lightDir,
        time: 1.4,
        sunIntensity: 0.9,
        warmth: shot.warmth,
        rippleAge: -1,
        lightColor: shot.lightColor
    )
    encoder.setRenderPipelineState(pipeline)
    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<OrbUniforms>.stride, index: 0)
    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    encoder.endEncoding()
    commandBuffer.commit()
    commandBuffer.waitUntilCompleted()

    var pixels = [UInt8](repeating: 0, count: size * size * 4)
    target.getBytes(&pixels, bytesPerRow: size * 4, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)

    var whiteCount = 0
    var litCount = 0
    var colorfulCount = 0
    var leftLuma = 0
    var rightLuma = 0
    var topLuma = 0
    let center = size / 2
    for y in 0..<size {
        for x in 0..<size {
            let dx = x - center
            let dy = y - center
            if dx * dx + dy * dy > (center - 18) * (center - 18) { continue }
            let i = (y * size + x) * 4
            let b = Int(pixels[i])
            let g = Int(pixels[i + 1])
            let r = Int(pixels[i + 2])
            let luma = r + g + b
            if r > 240 && g > 240 && b > 240 { whiteCount += 1 }
            if luma > 80 { litCount += 1 }
            if abs(r - g) > 18 || abs(g - b) > 18 { colorfulCount += 1 }
            if x < center - 20 { leftLuma += luma }
            if x > center + 20 { rightLuma += luma }
            if y < center - 20 { topLuma += luma }
        }
    }

    let path = (outputDir as NSString).appendingPathComponent("\(shot.name).png")
    writePNG(pixels: &pixels, to: path)
    print("\(shot.name): white=\(whiteCount) lit=\(litCount) colorful=\(colorfulCount) left=\(leftLuma) right=\(rightLuma) top=\(topLuma)")

    if whiteCount > 1200 {
        fputs("\(shot.name) looks like an opaque white disc\n", stderr)
        failed = true
    }
    if litCount < 800 || colorfulCount < 200 {
        fputs("\(shot.name) does not show a lit glass orb\n", stderr)
        failed = true
    }
}

if failed {
    exit(1)
}
