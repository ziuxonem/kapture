import SwiftUI
import Translation
import NaturalLanguage

@MainActor
final class ResultModel: ObservableObject {
    let original: String
    let image: CGImage?
    @Published var translated: String = ""
    @Published var status: String
    @Published var error: String?
    @Published var config: TranslationSession.Configuration?

    private let english = Locale.Language(identifier: "en")

    init(original: String, image: CGImage?, error: String?) {
        self.original = original
        self.image = image
        self.error = error
        self.status = ""
        guard error == nil else { return }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(original)
        let detected = Self.refineCJK(recognizer.dominantLanguage, text: original)
        Log.write("detected language: \(detected?.rawValue ?? "none")")

        if detected == .english {
            translated = original
            status = "Detected English — no translation needed"
        } else {
            let source = detected.map { Locale.Language(identifier: $0.rawValue) }
            let name = detected.flatMap { Locale.current.localizedString(forIdentifier: $0.rawValue) } ?? "auto-detect"
            status = "Translating from \(name)…"
            // Setting a configuration triggers .translationTask below.
            config = TranslationSession.Configuration(source: source, target: english)
        }
    }

    /// Kanji/Hanja-heavy Japanese or Korean can be misdetected as Chinese.
    /// Any kana means Japanese; any hangul means Korean.
    private static func refineCJK(_ lang: NLLanguage?, text: String) -> NLLanguage? {
        guard lang == .simplifiedChinese || lang == .traditionalChinese else { return lang }
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F: return .japanese
            case 0xAC00...0xD7AF, 0x1100...0x11FF, 0x3130...0x318F: return .korean
            default: continue
            }
        }
        return lang
    }

    func translate(with session: TranslationSession) async {
        let source = config?.source?.minimalIdentifier ?? "auto"
        do {
            let response = try await session.translate(original)
            translated = response.targetText
            let from = Locale.current.localizedString(forIdentifier: response.sourceLanguage.minimalIdentifier)
                ?? response.sourceLanguage.minimalIdentifier
            status = "Translated from \(from)"
            Log.write("translated (\(source) → en): \(response.targetText.count) chars")
        } catch {
            Log.write("translation failed (\(source) → en): \(error)")
            if config?.source != nil {
                // Detection on short or mixed text is often wrong; let the
                // Translation framework pick the source language instead.
                status = "Retrying with automatic language detection…"
                config = TranslationSession.Configuration(source: nil, target: english)
            } else {
                self.error = "Translation failed: \(error.localizedDescription)"
                status = ""
            }
        }
    }
}

struct ResultView: View {
    @ObservedObject var model: ResultModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let error = model.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
            if let image = model.image {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Captured area").font(.headline)
                    Image(decorative: image, scale: 2)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 120, alignment: .leading)
                        .border(.separator)
                }
            }
            if !model.original.isEmpty {
                section(title: "Extracted text", text: model.original)
                section(title: "English", text: model.translated, placeholder: model.status)
                if !model.status.isEmpty {
                    Text(model.status).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding()
        .frame(minWidth: 380, minHeight: 300)
        .translationTask(model.config) { session in
            await model.translate(with: session)
        }
    }

    @ViewBuilder
    private func section(title: String, text: String, placeholder: String = "") -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .disabled(text.isEmpty)
            }
            ScrollView {
                Text(text.isEmpty ? placeholder : text)
                    .foregroundStyle(text.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
        }
    }
}
