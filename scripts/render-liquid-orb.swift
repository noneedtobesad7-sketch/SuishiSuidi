#!/usr/bin/env swift
import Foundation
import Metal
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import simd

struct SnapshotUniforms {
    var size: SIMD2<Float>
    var orbCenter: SIMD2<Float>
    var orbRadius: Float
    var rotation: SIMD4<Float>
    var lightDir: SIMD2<Float>
    var time: Float
    var sunIntensity: Float
    var warmth: Float
    var rippleAge: Float
    var lightColor: SIMD4<Float>
}

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    fputs("usage: render-liquid-orb.swift <LiquidGlassOrbSnapshot.metal> <output-dir>\n", stderr)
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
    fputs("Orb snapshot shader failed to compile: \(error)\n", stderr)
    exit(1)
}

guard let vertex = library.makeFunction(name: "snap_vertex"),
      let fragment = library.makeFunction(name: "snap_fragment"),
      let queue = device.makeCommandQueue() else {
    fputs("Snapshot shader functions missing\n", stderr)
    exit(1)
}

let pipelineDescriptor = MTLRenderPipelineDescriptor()
pipelineDescriptor.vertexFunction = vertex
pipelineDescriptor.fragmentFunction = fragment
pipelineDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
let pipeline = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)

let size = 320
func makeTexture(pixels: [UInt8]) -> MTLTexture {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .bgra8Unorm,
        width: size,
        height: size,
        mipmapped: false
    )
    descriptor.usage = [.shaderRead, .renderTarget]
    descriptor.storageMode = .shared
    let texture = device.makeTexture(descriptor: descriptor)!
    texture.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, withBytes: pixels, bytesPerRow: size * 4)
    return texture
}

func warmInterior() -> [UInt8] {
    var pixels = [UInt8](repeating: 0, count: size * size * 4)
    for y in 0..<size {
        for x in 0..<size {
            let i = (y * size + x) * 4
            let window = x > 190 && y < 140
            pixels[i + 0] = window ? 90 : UInt8(40 + y / 8)
            pixels[i + 1] = window ? 150 : UInt8(70 + x / 10)
            pixels[i + 2] = window ? 220 : UInt8(150 + y / 6)
            pixels[i + 3] = 255
        }
    }
    return pixels
}

func skyPhoto() -> [UInt8] {
    var pixels = [UInt8](repeating: 0, count: size * size * 4)
    for y in 0..<size {
        for x in 0..<size {
            let i = (y * size + x) * 4
            let t = Float(y) / Float(size)
            pixels[i + 0] = UInt8(210 - 40 * t)
            pixels[i + 1] = UInt8(170 - 20 * t)
            pixels[i + 2] = UInt8(90 + 40 * t)
            pixels[i + 3] = 255
            if y > 230 {
                pixels[i + 0] = 40
                pixels[i + 1] = 90
                pixels[i + 2] = 50
            }
        }
    }
    return pixels
}

let targetDescriptor = MTLTextureDescriptor.texture2DDescriptor(
    pixelFormat: .bgra8Unorm,
    width: size,
    height: size,
    mipmapped: false
)
targetDescriptor.usage = [.renderTarget, .shaderRead]
targetDescriptor.storageMode = .shared
let target = device.makeTexture(descriptor: targetDescriptor)!

struct Shot {
    var name: String
    var background: String
    var lightDir: SIMD2<Float>
    var warmth: Float
    var lightColor: SIMD4<Float>
    var rotation: SIMD4<Float>
}

let shots: [Shot] = [
    Shot(name: "warm-sun-left-rot0", background: "warm", lightDir: SIMD2(-0.85, -0.25), warmth: 0.85, lightColor: SIMD4(1, 0.72, 0.42, 1), rotation: SIMD4(0, 0, 0, 1)),
    Shot(name: "warm-sun-left-rot1", background: "warm", lightDir: SIMD2(-0.85, -0.25), warmth: 0.85, lightColor: SIMD4(1, 0.72, 0.42, 1), rotation: SIMD4(0.35, 0.55, 0.15, 0.74)),
    Shot(name: "warm-sun-right-rot0", background: "warm", lightDir: SIMD2(0.88, -0.18), warmth: 0.8, lightColor: SIMD4(1, 0.78, 0.5, 1), rotation: SIMD4(0, 0, 0, 1)),
    Shot(name: "sky-sun-top-rot0", background: "sky", lightDir: SIMD2(0.05, -0.92), warmth: 0.2, lightColor: SIMD4(1, 0.98, 0.94, 1), rotation: SIMD4(0, 0, 0, 1)),
    Shot(name: "sky-sun-top-rot1", background: "sky", lightDir: SIMD2(0.05, -0.92), warmth: 0.2, lightColor: SIMD4(1, 0.98, 0.94, 1), rotation: SIMD4(0.35, 0.55, 0.15, 0.74)),
    Shot(name: "sky-sun-right-rot1", background: "sky", lightDir: SIMD2(0.88, -0.18), warmth: 0.15, lightColor: SIMD4(0.85, 0.9, 1, 1), rotation: SIMD4(0.35, 0.55, 0.15, 0.74))
]

let warmTexture = makeTexture(pixels: warmInterior())
let skyTexture = makeTexture(pixels: skyPhoto())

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
        fputs("Unable to write PNG\n", stderr)
        exit(1)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { exit(1) }
}

var failed = false
let orbCenter = SIMD2<Float>(Float(size) * 0.5, Float(size) * 0.52)
let orbRadius: Float = 78

for shot in shots {
    let background = shot.background == "warm" ? warmTexture : skyTexture
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = target
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

    guard let commandBuffer = queue.makeCommandBuffer(),
          let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
        exit(1)
    }

    var uniforms = SnapshotUniforms(
        size: SIMD2(Float(size), Float(size)),
        orbCenter: orbCenter,
        orbRadius: orbRadius,
        rotation: shot.rotation,
        lightDir: shot.lightDir,
        time: 1.4,
        sunIntensity: 0.9,
        warmth: shot.warmth,
        rippleAge: -1,
        lightColor: shot.lightColor
    )
    encoder.setRenderPipelineState(pipeline)
    encoder.setFragmentTexture(background, index: 0)
    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<SnapshotUniforms>.stride, index: 0)
    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    encoder.endEncoding()
    commandBuffer.commit()
    commandBuffer.waitUntilCompleted()

    var pixels = [UInt8](repeating: 0, count: size * size * 4)
    target.getBytes(&pixels, bytesPerRow: size * 4, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)

    var dark = 0
    var lit = 0
    var left = 0
    var right = 0
    var top = 0
    var bottom = 0
    let cx = Int(orbCenter.x)
    let cy = Int(orbCenter.y)
    let inner = Int(orbRadius) - 10
    for y in 0..<size {
        for x in 0..<size {
            let dx = x - cx
            let dy = y - cy
            if dx * dx + dy * dy > inner * inner { continue }
            let i = (y * size + x) * 4
            let b = Int(pixels[i])
            let g = Int(pixels[i + 1])
            let r = Int(pixels[i + 2])
            let luma = r + g + b
            if luma < 70 { dark += 1 }
            if luma > 140 { lit += 1 }
            if x < cx - 12 { left += luma }
            if x > cx + 12 { right += luma }
            if y < cy - 12 { top += luma }
            if y > cy + 12 { bottom += luma }
        }
    }

    let path = (outputDir as NSString).appendingPathComponent("\(shot.name).png")
    writePNG(pixels: &pixels, to: path)
    print("\(shot.name): dark=\(dark) lit=\(lit) left=\(left) right=\(right) top=\(top) bottom=\(bottom)")

    if dark > 80 {
        fputs("\(shot.name) has a dark region inside the orb\n", stderr)
        failed = true
    }
    if lit < 400 {
        fputs("\(shot.name) is not bright enough to read as glass\n", stderr)
        failed = true
    }
    if shot.lightDir.x < -0.4 && left <= right {
        fputs("\(shot.name) highlight is not on the left sun side\n", stderr)
        failed = true
    }
    if shot.lightDir.x > 0.4 && right <= left {
        fputs("\(shot.name) highlight is not on the right sun side\n", stderr)
        failed = true
    }
    if shot.lightDir.y < -0.4 && top <= bottom {
        fputs("\(shot.name) highlight is not on the top sun side\n", stderr)
        failed = true
    }
}

if failed { exit(1) }
