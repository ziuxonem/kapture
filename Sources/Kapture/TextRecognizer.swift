@preconcurrency import Vision
import CoreGraphics

enum TextRecognizer {
    struct NoTextFound: LocalizedError {
        var errorDescription: String? { "No text was found in the selected area." }
    }

    /// Runs on-device OCR with automatic language detection.
    /// If nothing is found, retries on an enlarged copy of the image, which helps
    /// with small text and tight selections that crop letters at the edges.
    static func recognize(in image: CGImage) async throws -> String {
        let text = try await run(on: image)
        Log.write("ocr pass 1 (\(image.width)x\(image.height)): \(text.count) chars")
        if !text.isEmpty { return text }

        if let padded = enlarged(image, scale: 2, padding: 24) {
            let retry = try await run(on: padded)
            Log.write("ocr pass 2 (\(padded.width)x\(padded.height)): \(retry.count) chars")
            if !retry.isEmpty { return retry }
        }
        throw NoTextFound()
    }

    private static func run(on image: CGImage) async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            let request = VNRecognizeTextRequest { request, error in
                if let error { return cont.resume(throwing: error) }
                let lines = (request.results as? [VNRecognizedTextObservation] ?? [])
                    .compactMap { $0.topCandidates(1).first?.string }
                cont.resume(returning: lines.joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines))
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true

            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try VNImageRequestHandler(cgImage: image).perform([request])
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    /// Scales the image up and surrounds it with a margin filled with the
    /// image's corner color, so text touching the selection edge is readable.
    private static func enlarged(_ image: CGImage, scale: Int, padding: Int) -> CGImage? {
        let w = image.width * scale + padding * 2
        let h = image.height * scale + padding * 2
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.setFillColor(cornerColor(of: image) ?? CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: padding, y: padding,
                                   width: image.width * scale, height: image.height * scale))
        return ctx.makeImage()
    }

    private static func cornerColor(of image: CGImage) -> CGColor? {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let corner = image.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1))
        else { return nil }
        ctx.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return CGColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                       blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }
}
