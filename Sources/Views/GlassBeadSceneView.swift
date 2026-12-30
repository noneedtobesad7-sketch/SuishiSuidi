import SceneKit
import SwiftUI
import UIKit
import simd

struct GlassBeadSceneView: UIViewRepresentable {
    var orientation: simd_quatf
    var light: SunLightState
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
        context.coordinator.apply(orientation: orientation, light: light, interacting: interacting, view: view)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.apply(orientation: orientation, light: light, interacting: interacting, view: view)
    }

    final class Coordinator {
        let scene = SCNScene()
        private let beadNode = SCNNode()
        private let lightNode = SCNNode()
        private var lastOrientation = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))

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
            sphere.segmentCount = 48
            let glass = SCNMaterial()
            glass.lightingModel = .physicallyBased
            glass.diffuse.contents = UIColor(white: 1, alpha: 0.06)
            glass.metalness.contents = 0.0
            glass.roughness.contents = 0.04
            glass.transparency = 0.28
            glass.transparencyMode = .dualLayer
            glass.fresnelExponent = 1.8
            glass.isDoubleSided = true
            glass.blendMode = .alpha
            glass.writesToDepthBuffer = false
            sphere.materials = [glass]
            beadNode.geometry = sphere
            beadNode.name = "glass"
            scene.rootNode.addChildNode(beadNode)

            addInclusions()
            addFaintTexture()

            let sun = SCNLight()
            sun.type = .directional
            sun.intensity = 1100
            sun.castsShadow = false
            lightNode.light = sun
            scene.rootNode.addChildNode(lightNode)

            let ambient = SCNLight()
            ambient.type = .ambient
            ambient.intensity = 280
            ambient.color = UIColor(white: 0.85, alpha: 1)
            let ambientNode = SCNNode()
            ambientNode.light = ambient
            scene.rootNode.addChildNode(ambientNode)

            scene.lightingEnvironment.contents = Self.environmentImage()
            scene.lightingEnvironment.intensity = 1.15
        }

        func apply(orientation: simd_quatf, light: SunLightState, interacting: Bool, view: SCNView) {
            beadNode.simdOrientation = orientation
            lastOrientation = orientation

            let direction = simd_normalize(SIMD3(Float(light.lightX), Float(-light.lightY), 0.85))
            lightNode.position = SCNVector3(direction.x * 2, direction.y * 2, direction.z * 2)
            lightNode.look(at: SCNVector3Zero)
            lightNode.light?.intensity = CGFloat(700 + 700 * light.intensity)
            lightNode.light?.color = UIColor(
                red: light.red,
                green: light.green,
                blue: light.blue,
                alpha: 1
            )

            view.preferredFramesPerSecond = interacting ? 60 : 20
            view.rendersContinuously = interacting
            if !interacting {
                view.setNeedsDisplay()
            }
        }

        private func addInclusions() {
            let spots: [(SIMD3<Float>, CGFloat)] = [
                (SIMD3(0.16, 0.10, 0.12), 0.035),
                (SIMD3(-0.18, 0.06, -0.08), 0.028),
                (SIMD3(0.04, -0.20, 0.10), 0.032),
                (SIMD3(-0.08, -0.12, 0.18), 0.022),
                (SIMD3(0.20, -0.04, -0.14), 0.026),
                (SIMD3(-0.14, 0.18, 0.04), 0.020),
                (SIMD3(0.02, 0.08, -0.22), 0.024)
            ]
            for (position, radius) in spots {
                let bubble = SCNSphere(radius: radius)
                bubble.segmentCount = 12
                let material = SCNMaterial()
                material.lightingModel = .physicallyBased
                material.diffuse.contents = UIColor(white: 1, alpha: 0.55)
                material.metalness.contents = 0
                material.roughness.contents = 0.08
                material.transparency = 0.45
                bubble.materials = [material]
                let node = SCNNode(geometry: bubble)
                node.simdPosition = position
                beadNode.addChildNode(node)
            }
        }

        private func addFaintTexture() {
            let shell = SCNSphere(radius: 0.515)
            shell.segmentCount = 36
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.diffuse.contents = Self.surfaceTexture()
            material.transparency = 0.18
            material.writesToDepthBuffer = false
            shell.materials = [material]
            let node = SCNNode(geometry: shell)
            beadNode.addChildNode(node)
        }

        private static func surfaceTexture() -> UIImage {
            let size = CGSize(width: 128, height: 64)
            let renderer = UIGraphicsImageRenderer(size: size)
            return renderer.image { context in
                UIColor.clear.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                UIColor(white: 1, alpha: 0.35).setStroke()
                let path = UIBezierPath()
                path.lineWidth = 0.6
                for index in 0..<6 {
                    let y = CGFloat(index) * 10 + 4
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y + 2))
                }
                path.stroke()
            }
        }

        private static func environmentImage() -> UIImage {
            let size = CGSize(width: 64, height: 32)
            let renderer = UIGraphicsImageRenderer(size: size)
            return renderer.image { context in
                let colors = [
                    UIColor(red: 0.75, green: 0.86, blue: 1.0, alpha: 1).cgColor,
                    UIColor(red: 0.95, green: 0.95, blue: 0.92, alpha: 1).cgColor,
                    UIColor(red: 0.55, green: 0.62, blue: 0.70, alpha: 1).cgColor
                ]
                let gradient = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: colors as CFArray,
                    locations: [0, 0.45, 1]
                )!
                context.cgContext.drawLinearGradient(
                    gradient,
                    start: .zero,
                    end: CGPoint(x: 0, y: size.height),
                    options: []
                )
            }
        }
    }
}
