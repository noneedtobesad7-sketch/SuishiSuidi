import Foundation
import AVFoundation
import CoreImage
import CoreVideo
import UIKit
import Combine

enum CameraError: LocalizedError {
    case notAuthorized
    case notReady
    case capturing
    case noCamera
    case captureFailed

    var errorDescription: String? {
        switch self {
        case .notAuthorized:
            return "没有相机权限"
        case .notReady:
            return "相机还没有准备好"
        case .capturing:
            return "正在拍照"
        case .noCamera:
            return "找不到可用的摄像头"
        case .captureFailed:
            return "拍照失败"
        }
    }
}

struct ZoomPreset: Identifiable, Equatable {
    var id: String { label }
    let label: String
    let factor: CGFloat
}

final class CameraController: NSObject, ObservableObject {
    @Published var isAuthorized: Bool = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    @Published var isReady = false
    @Published var isCapturing = false
    @Published var position: AVCaptureDevice.Position = .back
    @Published var flashMode: AVCaptureDevice.FlashMode = .off
    @Published var zoomFactor: CGFloat = 1.0
    @Published var minZoomFactor: CGFloat = 1.0
    @Published var maxZoomFactor: CGFloat = 3.0
    @Published var zoomPresets: [ZoomPreset] = [
        ZoomPreset(label: "25", factor: 1.0),
        ZoomPreset(label: "35", factor: 1.4),
        ZoomPreset(label: "50", factor: 2.0)
    ]
    @Published var exposureBias: Float = 0
    @Published var minExposureBias: Float = -2
    @Published var maxExposureBias: Float = 2
    @Published var lensballPixelBuffer: CVPixelBuffer?
    @Published var lensballFrameCount = 0
    @Published var isFocusLocked = false

    let session = AVCaptureSession()

    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let videoQueue = DispatchQueue(label: "suishisuidi.camera.video")
    private let sessionQueue = DispatchQueue(label: "suishisuidi.camera.session")
    private let lensballContext = CIContext(options: [.cacheIntermediates: false])
    private var lastLensballFrameAt = Date.distantPast
    private var videoInput: AVCaptureDeviceInput?
    private var currentPosition: AVCaptureDevice.Position = .back
    private var isConfigured = false
    private var activeDelegate: PhotoCaptureDelegate?
    private var telemetryTimer: DispatchSourceTimer?
    private var focusLockedUntil = Date.distantPast
    private var usesUltraWideBase = false

    override init() {
        super.init()
        position = currentPosition
        isAuthorized = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    }

    func start() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        DispatchQueue.main.async { [weak self] in
            self?.isAuthorized = (status == .authorized)
        }

        switch status {
        case .authorized:
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    self?.isAuthorized = granted
                }
                if granted {
                    self?.startSession()
                }
            }
        case .denied, .restricted:
            DispatchQueue.main.async { [weak self] in
                self?.isAuthorized = false
                self?.isReady = false
            }
        @unknown default:
            break
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.stopTelemetryTimer()
            if self.session.isRunning {
                self.session.stopRunning()
            }
            DispatchQueue.main.async {
                self.isReady = false
            }
        }
    }

    func toggleFlash() {
        guard position != .front else { return }
        let newMode: AVCaptureDevice.FlashMode
        switch flashMode {
        case .off:
            newMode = .on
        case .on:
            newMode = .auto
        default:
            newMode = .off
        }
        DispatchQueue.main.async { [weak self] in
            self?.flashMode = newMode
        }
    }

    func switchCamera() {
        sessionQueue.async { [weak self] in
            guard let self, self.isConfigured, let oldInput = self.videoInput else { return }
            let newPosition: AVCaptureDevice.Position = (self.currentPosition == .back) ? .front : .back
            guard let newDevice = self.preferredDevice(for: newPosition),
                  let newInput = try? AVCaptureDeviceInput(device: newDevice) else {
                return
            }

            self.session.beginConfiguration()
            self.session.removeInput(oldInput)
            if self.session.canAddInput(newInput) {
                self.session.addInput(newInput)
                self.videoInput = newInput
                self.currentPosition = newPosition
                if let connection = self.photoOutput.connection(with: .video),
                   connection.isVideoRotationAngleSupported(90) {
                    connection.videoRotationAngle = 90
                }
                self.configureVideoConnection()
                self.resetDeviceControls(newDevice)
                self.session.commitConfiguration()
                self.configurePhotoConnection()
                self.publishDeviceState(newDevice, position: newPosition, resetFlash: true)
            } else {
                self.session.addInput(oldInput)
                self.session.commitConfiguration()
            }
        }
    }

    func setZoom(_ factor: CGFloat, animated: Bool = false) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.videoInput?.device else { return }
            let display = self.clampedDisplayZoom(factor, device: device)
            let deviceZoom = self.deviceZoom(fromDisplay: display, device: device)
            do {
                try device.lockForConfiguration()
                if animated {
                    device.ramp(toVideoZoomFactor: deviceZoom, withRate: 8)
                } else {
                    device.videoZoomFactor = deviceZoom
                }
                device.unlockForConfiguration()
            } catch {
                return
            }
            DispatchQueue.main.async {
                self.zoomFactor = display
            }
        }
    }

    func focusAndExpose(at devicePoint: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.videoInput?.device else { return }
            let point = CGPoint(
                x: min(max(devicePoint.x, 0), 1),
                y: min(max(devicePoint.y, 0), 1)
            )
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = point
                    if device.isFocusModeSupported(.autoFocus) {
                        device.focusMode = .autoFocus
                    } else if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    }
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = point
                    if device.isExposureModeSupported(.autoExpose) {
                        device.exposureMode = .autoExpose
                    } else if device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                }
                device.unlockForConfiguration()
            } catch {
                return
            }
            self.focusLockedUntil = Date().addingTimeInterval(2.4)
            DispatchQueue.main.async {
                self.isFocusLocked = false
            }
        }
    }

    func lockFocusAndExposure(at devicePoint: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.videoInput?.device else { return }
            let point = CGPoint(
                x: min(max(devicePoint.x, 0), 1),
                y: min(max(devicePoint.y, 0), 1)
            )
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = point
                }
                if device.isFocusModeSupported(.locked) {
                    device.focusMode = .locked
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = point
                }
                if device.isExposureModeSupported(.locked) {
                    device.exposureMode = .locked
                }
                device.unlockForConfiguration()
            } catch {
                return
            }
            self.focusLockedUntil = Date.distantFuture
            DispatchQueue.main.async {
                self.isFocusLocked = true
            }
        }
    }

    func setExposureBias(_ bias: Float) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.videoInput?.device else { return }
            let clamped = min(max(bias, device.minExposureTargetBias), device.maxExposureTargetBias)
            do {
                try device.lockForConfiguration()
                device.setExposureTargetBias(clamped, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {
                return
            }
            DispatchQueue.main.async {
                self.exposureBias = clamped
                self.minExposureBias = device.minExposureTargetBias
                self.maxExposureBias = device.maxExposureTargetBias
            }
        }
    }

    func capturePhotoData() async throws -> Data {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            throw CameraError.notAuthorized
        }
        guard isReady else {
            throw CameraError.notReady
        }
        guard !isCapturing else {
            throw CameraError.capturing
        }

        let mode = flashMode
        let settings = AVCapturePhotoSettings()
        if photoOutput.supportedFlashModes.contains(mode) {
            settings.flashMode = mode
        }
        settings.photoQualityPrioritization = .balanced

        isCapturing = true
        return try await withCheckedThrowingContinuation { continuation in
            let delegate = PhotoCaptureDelegate { [weak self] result in
                DispatchQueue.main.async {
                    self?.isCapturing = false
                    self?.activeDelegate = nil
                }
                continuation.resume(with: result)
            }
            self.activeDelegate = delegate
            self.photoOutput.capturePhoto(with: settings, delegate: delegate)
        }
    }

    private func startSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                self.configureSession()
            }
            guard self.isConfigured else {
                DispatchQueue.main.async {
                    self.isReady = false
                }
                return
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
            self.startTelemetryTimer()
            DispatchQueue.main.async {
                self.isReady = self.session.isRunning
            }
        }
    }

    private func configureSession() {
        session.beginConfiguration()
        session.sessionPreset = .photo

        guard session.canAddOutput(photoOutput) else {
            session.commitConfiguration()
            return
        }
        session.addOutput(photoOutput)
        photoOutput.maxPhotoQualityPrioritization = .balanced
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
        }
        if photoOutput.isResponsiveCaptureSupported {
            photoOutput.isResponsiveCaptureEnabled = true
        }
        if photoOutput.isFastCapturePrioritizationSupported {
            photoOutput.isFastCapturePrioritizationEnabled = true
        }

        var input = makeInput(for: currentPosition)
        if input == nil {
            currentPosition = .back
            input = makeInput(for: .back)
        }
        guard let input, session.canAddInput(input) else {
            session.commitConfiguration()
            return
        }

        session.addInput(input)
        videoInput = input

        if let connection = photoOutput.connection(with: .video),
           connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        configureVideoConnection()

        resetDeviceControls(input.device)

        session.commitConfiguration()
        isConfigured = true
        configurePhotoConnection()
        publishDeviceState(input.device, position: currentPosition, resetFlash: true)
    }

    private func configureVideoConnection() {
        guard let connection = videoOutput.connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        if connection.isVideoMirroringSupported {
            connection.isVideoMirrored = currentPosition == .front
        }
    }

    private func makeInput(for position: AVCaptureDevice.Position) -> AVCaptureDeviceInput? {
        guard let device = preferredDevice(for: position) else { return nil }
        return try? AVCaptureDeviceInput(device: device)
    }

    private func preferredDevice(for position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        if position == .back {
            let types: [AVCaptureDevice.DeviceType] = [
                .builtInTripleCamera,
                .builtInDualWideCamera,
                .builtInDualCamera,
                .builtInWideAngleCamera
            ]
            for type in types {
                if let device = AVCaptureDevice.default(type, for: .video, position: .back) {
                    return device
                }
            }
        }
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
    }

    private func configurePhotoConnection() {
        guard let connection = photoOutput.connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
    }

    private func resetDeviceControls(_ device: AVCaptureDevice) {
        usesUltraWideBase = device.constituentDevices.contains {
            $0.deviceType == .builtInUltraWideCamera
        }
        let startDisplay: CGFloat = 1.0
        let startDevice = deviceZoom(fromDisplay: startDisplay, device: device)
        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = startDevice
            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
            if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                device.whiteBalanceMode = .continuousAutoWhiteBalance
            }
            device.setExposureTargetBias(0, completionHandler: nil)
            device.unlockForConfiguration()
        } catch {
            // Defaults are good enough if this fails.
        }
    }

    private func publishDeviceState(
        _ device: AVCaptureDevice,
        position: AVCaptureDevice.Position,
        resetFlash: Bool
    ) {
        let minDisplay = displayZoom(fromDevice: device.minAvailableVideoZoomFactor, device: device)
        let maxDisplay = min(
            3.0,
            displayZoom(fromDevice: device.maxAvailableVideoZoomFactor, device: device)
        )
        let presets = makeZoomPresets(minZoom: minDisplay, maxZoom: maxDisplay)
        DispatchQueue.main.async {
            self.position = position
            if resetFlash {
                self.flashMode = .off
            }
            self.zoomFactor = 1.0
            self.minZoomFactor = minDisplay
            self.maxZoomFactor = max(maxDisplay, minDisplay)
            self.zoomPresets = presets
            self.exposureBias = 0
            self.minExposureBias = device.minExposureTargetBias
            self.maxExposureBias = device.maxExposureTargetBias
        }
    }

    private func makeZoomPresets(minZoom: CGFloat, maxZoom: CGFloat) -> [ZoomPreset] {
        let candidates: [ZoomPreset] = [
            ZoomPreset(label: "13", factor: 0.5),
            ZoomPreset(label: "25", factor: 1.0),
            ZoomPreset(label: "35", factor: 1.4),
            ZoomPreset(label: "50", factor: 2.0)
        ]
        return candidates.filter { preset in
            preset.factor + 0.01 >= minZoom && preset.factor - 0.01 <= maxZoom
        }
    }

    private func clampedDisplayZoom(_ factor: CGFloat, device: AVCaptureDevice) -> CGFloat {
        let minDisplay = displayZoom(fromDevice: device.minAvailableVideoZoomFactor, device: device)
        let maxDisplay = min(
            3.0,
            displayZoom(fromDevice: device.maxAvailableVideoZoomFactor, device: device)
        )
        return min(max(factor, minDisplay), max(maxDisplay, minDisplay))
    }

    private func displayZoom(fromDevice factor: CGFloat, device: AVCaptureDevice) -> CGFloat {
        usesUltraWideBase ? factor / 2.0 : factor
    }

    private func deviceZoom(fromDisplay factor: CGFloat, device: AVCaptureDevice) -> CGFloat {
        let raw = usesUltraWideBase ? factor * 2.0 : factor
        return min(max(raw, device.minAvailableVideoZoomFactor), device.maxAvailableVideoZoomFactor)
    }

    private func startTelemetryTimer() {
        stopTelemetryTimer()
        let timer = DispatchSource.makeTimerSource(queue: sessionQueue)
        timer.schedule(deadline: .now(), repeating: 0.25)
        timer.setEventHandler { [weak self] in
            self?.refreshTelemetry()
        }
        telemetryTimer = timer
        timer.resume()
    }

    private func stopTelemetryTimer() {
        telemetryTimer?.cancel()
        telemetryTimer = nil
    }

    private func refreshTelemetry() {
        guard let device = videoInput?.device else { return }
        if Date() >= focusLockedUntil,
           device.focusMode == .autoFocus,
           device.isFocusModeSupported(.continuousAutoFocus) {
            do {
                try device.lockForConfiguration()
                device.focusMode = .continuousAutoFocus
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                device.unlockForConfiguration()
            } catch {
                // Keep the current focus mode if the device cannot be locked.
            }
        }
        let display = displayZoom(fromDevice: device.videoZoomFactor, device: device)
        DispatchQueue.main.async {
            if abs(self.zoomFactor - display) > 0.01 {
                self.zoomFactor = display
            }
        }
    }
}

extension CameraController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let now = Date()
        guard now.timeIntervalSince(lastLensballFrameAt) >= 1.0 / 12.0 else { return }
        lastLensballFrameAt = now
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        guard let owned = makeLensballBuffer(from: pixelBuffer) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lensballPixelBuffer = owned
            self.lensballFrameCount += 1
            if self.lensballFrameCount == 1 {
                NSLog(
                    "Lensball camera frame ready %dx%d",
                    CVPixelBufferGetWidth(owned),
                    CVPixelBufferGetHeight(owned)
                )
            }
        }
    }

    private func makeLensballBuffer(from pixelBuffer: CVPixelBuffer) -> CVPixelBuffer? {
        let image = CIImage(cvPixelBuffer: pixelBuffer)
        let longest = max(image.extent.width, image.extent.height)
        let scale = longest > 0 ? min(1, 192 / longest) : 1
        let scaled = image
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let normalized = scaled.transformed(
            by: CGAffineTransform(translationX: -scaled.extent.origin.x, y: -scaled.extent.origin.y)
        )
        let width = max(Int(normalized.extent.width.rounded()), 1)
        let height = max(Int(normalized.extent.height.rounded()), 1)
        var output: CVPixelBuffer?
        let attributes: [String: Any] = [
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attributes as CFDictionary,
            &output
        )
        guard status == kCVReturnSuccess, let output else { return nil }
        lensballContext.render(normalized, to: output)
        return output
    }
}

private final class PhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private let completion: (Result<Data, Error>) -> Void
    private var completed = false

    init(completion: @escaping (Result<Data, Error>) -> Void) {
        self.completion = completion
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        if let error {
            finish(.failure(error))
            return
        }
        guard let data = photo.fileDataRepresentation() else {
            finish(.failure(CameraError.captureFailed))
            return
        }
        finish(.success(data))
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        if let error {
            finish(.failure(error))
        }
    }

    private func finish(_ result: Result<Data, Error>) {
        guard !completed else { return }
        completed = true
        completion(result)
    }
}
