@preconcurrency import Vision
import CoreGraphics

enum TextRecognizer {
    struct NoTextFound: LocalizedError {
        var errorDescription: String? { "No text was found in the selected area." }
    }

    /// Runs on-device OCR. With `language` nil (or one Vision can't read) the language is
    /// detected automatically; otherwise Vision reads the text as that language, which helps
    /// when detection picks the wrong one (often with CJK). If nothing is found, retries on an enlarged copy of the image, which helps
    /// with small text and tight selections that crop letters at the edges.
    static func recognize(in image: CGImage, language: String? = nil) async throws -> String {
        let vision = language.flatMap(visionLanguage)
        Log.write("ocr language: \(vision ?? "auto")")
        let text = try await run(on: image, language: vision)
        Log.write("ocr pass 1 (\(image.width)x\(image.height)): \(text.count) chars")
        if !text.isEmpty { return text }

        if let padded = enlarged(image, scale: 2, padding: 24) {
            let retry = try await run(on: padded, language: vision)
            Log.write("ocr pass 2 (\(padded.width)x\(padded.height)): \(retry.count) chars")
            if !retry.isEmpty { return retry }
        }
        throw NoTextFound()
    }

    /// Vision's identifier for a Translation language, like "ja-JP" for "ja", or nil if
    /// Vision can't recognize text in it.
    private static func visionLanguage(_ id: String) -> String? {
        let supported = (try? VNRecognizeTextRequest().supportedRecognitionLanguages()) ?? []
        return supported.first { Languages.same($0, id) }
    }

    private static func run(on image: CGImage, language: String?) async throws -> String {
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
            if let language {
                request.recognitionLanguages = [language]
                request.automaticallyDetectsLanguage = false
            } else {
                request.automaticallyDetectsLanguage = true
            }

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
