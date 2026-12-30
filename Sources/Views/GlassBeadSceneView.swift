import SceneKit
import SwiftUI
import UIKit
import simd

struct GlassBeadSceneView: UIViewRepresentable {
    var orientation: simd_quatf
    var light: SunLightState
    var frame: UIImage?
    var interacting: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = context.coordinator.scene
        view.backgroundColor = .clear
        view.isOpaque = false
        view.autoenablesDefaultLighting = false
        view.allowsCameraControl = false
        view.isUserInteractionEnabled = false
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 30
        view.rendersContinuously = false
        context.coordinator.apply(
            orientation: orientation,
            light: light,
            frame: frame,
            interacting: interacting,
            view: view
        )
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.apply(
            orientation: orientation,
            light: light,
            frame: frame,
            interacting: interacting,
            view: view
        )
    }

    final class Coordinator {
        let scene = SCNScene()
        private let beadNode = SCNNode()
        private let lightNode = SCNNode()
        private let glintNode = SCNNode()
        private let glass = SCNMaterial()
        private var lastFrameID: ObjectIdentifier?

        init() {
            scene.background.contents = UIColor.clear

            let camera = SCNCamera()
            camera.fieldOfView = 28
            camera.zNear = 0.1
            camera.zFar = 10
            let cameraNode = SCNNode()
            cameraNode.camera = camera
            cameraNode.position = SCNVector3(0, 0, 2.4)
            scene.rootNode.addChildNode(cameraNode)

            let sphere = SCNSphere(radius: 0.52)
            sphere.segmentCount = 64
            glass.lightingModel = .physicallyBased
            glass.diffuse.contents = UIColor(white: 0.08, alpha: 1)
            glass.metalness.contents = 0.0
            glass.roughness.contents = 0.02
            glass.transparency = 1
            glass.transparencyMode = .dualLayer
            glass.fresnelExponent = 2.4
            glass.isDoubleSided = false
            glass.blendMode = .alpha
            glass.writesToDepthBuffer = true
            glass.shaderModifiers = [
                .fragment: Self.refractionShader
            ]
            glass.setValue(Self.placeholderFrame(), forKey: "cameraImage")
            glass.setValue(NSValue(scnMatrix4: SCNMatrix4Identity), forKey: "ballRotation")
            glass.setValue(Float(0.4), forKey: "lightX")
            glass.setValue(Float(-0.6), forKey: "lightY")
            glass.setValue(Float(0.8), forKey: "sunIntensity")
            sphere.materials = [glass]
            beadNode.geometry = sphere
            beadNode.name = "glass"
            scene.rootNode.addChildNode(beadNode)

            let glint = SCNSphere(radius: 0.045)
            glint.segmentCount = 16
            let glintMaterial = SCNMaterial()
            glintMaterial.lightingModel = .constant
            glintMaterial.diffuse.contents = UIColor(white: 1, alpha: 0.92)
            glintMaterial.emission.contents = UIColor(white: 1, alpha: 1)
            glintMaterial.transparency = 0.85
            glintMaterial.writesToDepthBuffer = false
            glint.materials = [glintMaterial]
            glintNode.geometry = glint
            glintNode.renderingOrder = 10
            beadNode.addChildNode(glintNode)

            let sun = SCNLight()
            sun.type = .directional
            sun.intensity = 1400
            sun.castsShadow = false
            lightNode.light = sun
            scene.rootNode.addChildNode(lightNode)

            let ambient = SCNLight()
            ambient.type = .ambient
            ambient.intensity = 180
            ambient.color = UIColor(white: 0.9, alpha: 1)
            let ambientNode = SCNNode()
            ambientNode.light = ambient
            scene.rootNode.addChildNode(ambientNode)
        }

        func apply(
            orientation: simd_quatf,
            light: SunLightState,
            frame: UIImage?,
            interacting: Bool,
            view: SCNView
        ) {
            // Keep the sphere itself unrotated so the sun specular stays fixed.
            // Rotation is applied only to the refraction sampling direction.
            beadNode.simdOrientation = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))

            let matrix = simd_float3x3(orientation)
            glass.setValue(NSValue(scnMatrix4: SCNMatrix4(matrix)), forKey: "ballRotation")
            glass.setValue(Float(light.lightX), forKey: "lightX")
            glass.setValue(Float(light.lightY), forKey: "lightY")
            glass.setValue(Float(light.intensity), forKey: "sunIntensity")

            if let frame {
                let id = ObjectIdentifier(frame)
                if lastFrameID != id {
                    glass.setValue(frame, forKey: "cameraImage")
                    lastFrameID = id
                }
            }

            let direction = simd_normalize(SIMD3(Float(light.lightX), Float(-light.lightY), 0.85))
            lightNode.position = SCNVector3(direction.x * 2, direction.y * 2, direction.z * 2)
            lightNode.look(at: SCNVector3Zero)
            lightNode.light?.intensity = CGFloat(900 + 900 * light.intensity)
            lightNode.light?.color = UIColor(
                red: light.red,
                green: light.green,
                blue: light.blue,
                alpha: 1
            )

            // Internal caustic sits opposite the sun, then rolls with the ball.
            let opposite = simd_act(orientation, -direction) * 0.28
            glintNode.simdPosition = opposite
            glintNode.opacity = CGFloat(0.35 + 0.65 * light.intensity)

            let live = interacting || frame != nil
            view.preferredFramesPerSecond = interacting ? 60 : (frame == nil ? 12 : 15)
            view.rendersContinuously = live
            if !live {
                view.setNeedsDisplay()
            }
        }

        private static func placeholderFrame() -> UIImage {
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8))
            return renderer.image { context in
                UIColor(white: 0.18, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
            }
        }

        private static let refractionShader = """
        #pragma arguments
        texture2d<float> cameraImage;
        float4x4 ballRotation;
        float lightX;
        float lightY;
        float sunIntensity;

        #pragma body
        float3 n = normalize(_surface.normal);
        float3 viewDir = normalize(_surface.view);
        float3 refr = refract(-viewDir, n, 1.0 / 1.5);
        float3x3 rot = float3x3(ballRotation[0].xyz, ballRotation[1].xyz, ballRotation[2].xyz);
        float3 sampleDir = rot * refr;
        float2 uv = sampleDir.xy * 0.46 + 0.5;
        float2 centered = uv - 0.5;
        float radius2 = dot(centered, centered);
        uv = 0.5 + centered * (1.0 + 1.15 * radius2);
        uv = clamp(float2(1.0 - uv.x, 1.0 - uv.y), 0.001, 0.999);
        constexpr sampler cameraSampler(coord::normalized, filter::linear, address::clamp_to_edge);
        float3 sceneColor = cameraImage.sample(cameraSampler, uv).rgb;
        float fresnel = pow(1.0 - saturate(dot(n, viewDir)), 3.0);
        float rim = smoothstep(0.72, 0.98, fresnel);
        float3 rimColor = mix(sceneColor * 0.35, float3(1.0), rim);
        float3 lit = mix(sceneColor, rimColor, rim);
        float2 sun = normalize(float2(lightX, -lightY) + float2(0.0001));
        float spec = pow(saturate(dot(n.xy, sun)), 48.0) * (0.35 + 0.65 * sunIntensity);
        lit += float3(spec);
        _output.color.rgb = lit;
        _output.color.a = 1.0;
        """
    }
}

private extension SCNMatrix4 {
    init(_ matrix: simd_float3x3) {
        self.init(
            m11: matrix.columns.0.x, m12: matrix.columns.0.y, m13: matrix.columns.0.z, m14: 0,
            m21: matrix.columns.1.x, m22: matrix.columns.1.y, m23: matrix.columns.1.z, m24: 0,
            m31: matrix.columns.2.x, m32: matrix.columns.2.y, m33: matrix.columns.2.z, m34: 0,
            m41: 0, m42: 0, m43: 0, m44: 1
        )
    }
}
