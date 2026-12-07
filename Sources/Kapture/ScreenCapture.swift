import AppKit

enum ScreenCapture {
    /// Lets the user drag-select a screen region (macOS's built-in crosshair UI)
    /// and returns it as an image. Returns nil if the user cancelled with Esc.
    static func selectArea() async throws -> CGImage? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("kapture-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        // -i: interactive selection (drag a rectangle; Space toggles window mode; Esc cancels), -x: no sound
        process.arguments = ["-i", "-x", url.path]

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { _ in cont.resume() }
            do { try process.run() } catch { cont.resume(throwing: error) }
        }

        // Read the file into memory and decode it now: a CGImage created from a URL is
        // decoded lazily, and the file is deleted by the `defer` above when we return.
        guard let data = try? Data(contentsOf: url) else {
            Log.write("screencapture exit \(process.terminationStatus): no image (cancelled?)")
            return nil
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(
                  source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else {
            Log.write("screencapture: could not decode \(data.count) bytes")
            return nil
        }
        Log.write("captured \(image.width)x\(image.height) (\(data.count) bytes)")
        return image
    }
}
