import Foundation
import AVFoundation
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

final class CameraController: NSObject, ObservableObject {
    @Published var isAuthorized: Bool = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    @Published var isReady = false
    @Published var isCapturing = false
    @Published var position: AVCaptureDevice.Position = .back
    @Published var flashMode: AVCaptureDevice.FlashMode = .off
    @Published var zoomFactor: CGFloat = 1.0
    @Published var exposureBias: Float = 0
    @Published var minExposureBias: Float = -2
    @Published var maxExposureBias: Float = 2

    let session = AVCaptureSession()
    let maxZoomFactor: CGFloat = 3.0

    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "suishisuidi.camera.session")
    private var videoInput: AVCaptureDeviceInput?
    private var currentPosition: AVCaptureDevice.Position = .back
    private var isConfigured = false
    private var activeDelegate: PhotoCaptureDelegate?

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
        let newMode: AVCaptureDevice.FlashMode = (flashMode == .on) ? .off : .on
        DispatchQueue.main.async { [weak self] in
            self?.flashMode = newMode
        }
    }

    func switchCamera() {
        sessionQueue.async { [weak self] in
            guard let self, self.isConfigured, let oldInput = self.videoInput else { return }
            let newPosition: AVCaptureDevice.Position = (self.currentPosition == .back) ? .front : .back
            guard let newDevice = AVCaptureDevice.default(
                .builtInWideAngleCamera,
                for: .video,
                position: newPosition
            ), let newInput = try? AVCaptureDeviceInput(device: newDevice) else {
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
                self.resetDeviceControls(newDevice)
                self.session.commitConfiguration()
                self.configurePhotoConnection()
                DispatchQueue.main.async {
                    self.position = newPosition
                    self.flashMode = .off
                    self.zoomFactor = 1.0
                    self.exposureBias = 0
                    self.minExposureBias = newDevice.minExposureTargetBias
                    self.maxExposureBias = newDevice.maxExposureTargetBias
                }
            } else {
                self.session.addInput(oldInput)
                self.session.commitConfiguration()
            }
        }
    }

    func setZoom(_ factor: CGFloat) {
        let target = max(1.0, min(factor, maxZoomFactor))
        sessionQueue.async { [weak self] in
            guard let self, let device = self.videoInput?.device else { return }
            let upper = min(self.maxZoomFactor, device.maxAvailableVideoZoomFactor)
            let clamped = max(device.minAvailableVideoZoomFactor, min(target, upper))
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = clamped
                device.unlockForConfiguration()
            } catch {
                return
            }
            DispatchQueue.main.async {
                self.zoomFactor = clamped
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

    func capturePhoto() async throws -> UIImage {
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
        settings.photoQualityPrioritization = .quality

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
        photoOutput.maxPhotoQualityPrioritization = .quality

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

        resetDeviceControls(input.device)

        session.commitConfiguration()
        isConfigured = true
        configurePhotoConnection()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.position = self.currentPosition
            self.flashMode = .off
            self.zoomFactor = 1.0
            self.exposureBias = 0
            if let device = self.videoInput?.device {
                self.minExposureBias = device.minExposureTargetBias
                self.maxExposureBias = device.maxExposureTargetBias
            }
        }
    }

    private func makeInput(for position: AVCaptureDevice.Position) -> AVCaptureDeviceInput? {
        guard let device = AVCaptureDevice.default(
            .builtInWideAngleCamera,
            for: .video,
            position: position
        ) else {
            return nil
        }
        return try? AVCaptureDeviceInput(device: device)
    }

    private func configurePhotoConnection() {
        guard let connection = photoOutput.connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
    }

    private func resetDeviceControls(_ device: AVCaptureDevice) {
        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = 1.0
            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
            device.setExposureTargetBias(0, completionHandler: nil)
            device.unlockForConfiguration()
        } catch {
            // Defaults are good enough if this fails.
        }
    }
}

private final class PhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private let completion: (Result<UIImage, Error>) -> Void
    private var completed = false

    init(completion: @escaping (Result<UIImage, Error>) -> Void) {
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
        guard let data = photo.fileDataRepresentation(), let image = UIImage(data: data) else {
            finish(.failure(CameraError.captureFailed))
            return
        }
        finish(.success(image))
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

    private func finish(_ result: Result<UIImage, Error>) {
        guard !completed else { return }
        completed = true
        completion(result)
    }
}
