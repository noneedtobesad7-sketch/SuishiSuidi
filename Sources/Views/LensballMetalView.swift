import MetalKit
import SwiftUI
import simd
import CoreVideo
import os

struct LensballMetalView: UIViewRepresentable {
    var orientation: simd_quatf
    var light: SunLightState
    var pixelBuffer: CVPixelBuffer?
    var interacting: Bool

    func makeCoordinator() -> LensballRenderer {
        LensballRenderer()
    }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: context.coordinator.device)
        view.delegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.framebufferOnly = true
        view.colorPixelFormat = .bgra8Unorm
        view.isUserInteractionEnabled = false
        view.enableSetNeedsDisplay = false
        view.preferredFramesPerSecond = 15
        context.coordinator.apply(
            orientation: orientation,
            light: light,
            pixelBuffer: pixelBuffer,
            interacting: interacting,
            view: view
        )
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.apply(
            orientation: orientation,
            light: light,
            pixelBuffer: pixelBuffer,
            interacting: interacting,
            view: view
        )
    }
}

final class LensballRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice?
    private let logger = Logger(subsystem: "com.noneedtobesad7.suishisuidi", category: "lensball")
    private var commandQueue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var textureCache: CVMetalTextureCache?
    private var fallbackTexture: MTLTexture?
    private var pixelBuffer: CVPixelBuffer?
    private var uniforms = LensballUniforms(
        rotation: matrix_identity_float4x4,
        lightDir: SIMD2<Float>(0.35, 0.75),
        sunIntensity: 0.8,
        hasFrame: 0,
        lightColor: SIMD4<Float>(1, 1, 1, 1)
    )
    private var loggedFirstFrame = false
    private var loggedMissingFrame = false

    override init() {
        device = MTLCreateSystemDefaultDevice()
        super.init()
        guard let device else {
            logger.error("Metal device unavailable; lensball will stay empty")
            return
        }
        commandQueue = device.makeCommandQueue()
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &textureCache)
        fallbackTexture = Self.makeFallbackTexture(device: device)
        pipeline = Self.makePipeline(device: device, logger: logger)
    }

    func apply(
        orientation: simd_quatf,
        light: SunLightState,
        pixelBuffer: CVPixelBuffer?,
        interacting: Bool,
        view: MTKView
    ) {
        self.pixelBuffer = pixelBuffer
        uniforms.rotation = simd_float4x4(orientation)
        uniforms.lightDir = SIMD2<Float>(Float(light.lightX), Float(-light.lightY))
        uniforms.sunIntensity = Float(light.intensity)
        uniforms.lightColor = SIMD4<Float>(Float(light.red), Float(light.green), Float(light.blue), 1)
        uniforms.hasFrame = pixelBuffer == nil ? 0 : 1

        if pixelBuffer != nil {
            if !loggedFirstFrame, let pixelBuffer {
                loggedFirstFrame = true
                logger.info("Lensball received camera frame \(CVPixelBufferGetWidth(pixelBuffer))x\(CVPixelBufferGetHeight(pixelBuffer))")
            }
        } else if !loggedMissingFrame {
            loggedMissingFrame = true
            logger.info("Lensball camera frame not ready; drawing clear glass fallback")
        }

        view.preferredFramesPerSecond = interacting ? 60 : 15
        view.isPaused = false
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let pipeline,
              let commandQueue,
              let drawable = view.currentDrawable,
              let descriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            return
        }

        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        encoder.setRenderPipelineState(pipeline)
        var uniforms = self.uniforms
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<LensballUniforms>.stride, index: 0)

        if let texture = makeCameraTexture() {
            encoder.setFragmentTexture(texture, index: 0)
        } else if let fallbackTexture {
            uniforms.hasFrame = 0
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<LensballUniforms>.stride, index: 0)
            encoder.setFragmentTexture(fallbackTexture, index: 0)
        }

        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private func makeCameraTexture() -> MTLTexture? {
        guard let pixelBuffer, let textureCache else { return nil }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        var cvTexture: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            textureCache,
            pixelBuffer,
            nil,
            .bgra8Unorm,
            width,
            height,
            0,
            &cvTexture
        )
        guard status == kCVReturnSuccess, let cvTexture else {
            logger.error("CVMetalTextureCache failed with status \(status)")
            return nil
        }
        return CVMetalTextureGetTexture(cvTexture)
    }

    private static func makePipeline(device: MTLDevice, logger: Logger) -> MTLRenderPipelineState? {
        guard let library = device.makeDefaultLibrary(),
              let vertex = library.makeFunction(name: "lensball_vertex"),
              let fragment = library.makeFunction(name: "lensball_fragment") else {
            logger.error("Lensball Metal functions missing from the default library")
            return nil
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        descriptor.colorAttachments[0].isBlendingEnabled = true
        descriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = .one
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        do {
            return try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            logger.error("Lensball pipeline failed: \(error.localizedDescription)")
            return nil
        }
    }

    private static func makeFallbackTexture(device: MTLDevice) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: 2,
            height: 2,
            mipmapped: false
        )
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        var pixels: [UInt8] = [
            28, 32, 36, 255, 28, 32, 36, 255,
            28, 32, 36, 255, 28, 32, 36, 255
        ]
        texture.replace(
            region: MTLRegionMake2D(0, 0, 2, 2),
            mipmapLevel: 0,
            withBytes: &pixels,
            bytesPerRow: 8
        )
        return texture
    }
}

private struct LensballUniforms {
    var rotation: simd_float4x4
    var lightDir: SIMD2<Float>
    var sunIntensity: Float
    var hasFrame: Float
    var lightColor: SIMD4<Float>
}
