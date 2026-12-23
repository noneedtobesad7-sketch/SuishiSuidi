import Foundation
import UIKit
import Photos
import ImageIO
import UniformTypeIdentifiers

enum PhotoSaveError: LocalizedError {
    case permissionDenied
    case encodingFailed
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "没有保存到相册的权限，请到系统设置里允许。"
        case .encodingFailed:
            return "生成图片失败。"
        case .saveFailed:
            return "保存到相册失败。"
        }
    }
}

enum PhotoSaver {
    static func saveWithoutMetadata(_ image: UIImage) async throws {
        let prepared = ImageUtilities.normalized(image)
        guard let cgImage = prepared.cgImage else {
            throw PhotoSaveError.encodingFailed
        }
        let data = try encodeJPEGWithoutMetadata(cgImage: cgImage)

        let status = await requestAddOnlyAuthorization()
        guard status == .authorized || status == .limited else {
            throw PhotoSaveError.permissionDenied
        }

        try await saveDataToPhotos(data)
    }

    private static func encodeJPEGWithoutMetadata(cgImage: CGImage) throws -> Data {
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw PhotoSaveError.encodingFailed
        }

        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.92
        ]
        CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw PhotoSaveError.encodingFailed
        }
        return mutableData as Data
    }

    private static func requestAddOnlyAuthorization() async -> PHAuthorizationStatus {
        await withCheckedContinuation { continuation in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                continuation.resume(returning: status)
            }
        }
    }

    private static func saveDataToPhotos(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
            }, completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? PhotoSaveError.saveFailed)
                }
            })
        }
    }
}
