import SwiftUI
import Translation
import NaturalLanguage

@MainActor
final class ResultModel: ObservableObject {
    /// The extracted text; the user can edit it, which translates it again after a pause.
    @Published var original: String {
        didSet { if original != oldValue { scheduleRetranslation() } }
    }
    /// Whether the window shows the text boxes (false when nothing was extracted).
    let hasText: Bool
    let image: CGImage?
    @Published var translated: String = ""
    @Published var status: String
    @Published var error: String?
    @Published var config: TranslationSession.Configuration?
    /// Languages offered in the pickers; starts with the current choices until the full list loads.
    @Published var languages: [String]

    /// Source language: a minimal identifier, or `Languages.auto`. Changing it re-translates.
    @Published var from: String {
        didSet { if from != oldValue { Languages.from = from; start() } }
    }
    /// Target language. Changing it re-translates.
    @Published var to: String {
        didSet { if to != oldValue { Languages.to = to; start() } }
    }

    /// True when the source language came from detection, not from the user's choice.
    private var sourceWasDetected = false

    init(original: String, image: CGImage?, error: String?) {
        self.original = original
        self.hasText = !original.isEmpty
        self.image = image
        self.error = error
        self.status = ""
        self.from = Languages.from
        self.to = Languages.to
        self.languages = Array(Set([Languages.from, Languages.to]).subtracting([Languages.auto]))
            .sorted { Languages.name($0) < Languages.name($1) }

        Task {
            let all = await Languages.supported()
            // Keep the current choices selectable even if Translation doesn't list them.
            languages = all + [from, to].filter { $0 != Languages.auto && !all.contains($0) }
        }

        guard error == nil else { return }
        start()
    }

    func swap() {
        guard from != Languages.auto else { return }
        let oldFrom = from
        // Set both before translating once.
        Languages.from = to
        Languages.to = oldFrom
        withoutRestart { from = Languages.from; to = Languages.to }
        start()
    }

    private var pendingEdit: Task<Void, Never>?

    /// Waits until the user stops typing for a moment, then translates the edited text.
    private func scheduleRetranslation() {
        pendingEdit?.cancel()
        pendingEdit = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            Log.write("extracted text edited: \(original.count) chars")
            start()
        }
    }

    private var restartSuppressed = false
    private func withoutRestart(_ body: () -> Void) {
        restartSuppressed = true
        body()
        restartSuppressed = false
    }

    /// Works out the source language and starts a translation for the current choices.
    private func start() {
        guard !restartSuppressed else { return }
        error = nil
        translated = ""
        guard !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            status = ""
            config = nil
            return
        }

        var source: String?
        if from == Languages.auto {
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(original)
            let detected = Self.refineCJK(recognizer.dominantLanguage, text: original)
            Log.write("detected language: \(detected?.rawValue ?? "none")")
            source = detected?.rawValue
            sourceWasDetected = source != nil
        } else {
            source = from
            sourceWasDetected = false
        }

        if let source, Languages.same(source, to) {
            translated = original
            status = "Already in \(Languages.name(to)) — no translation needed"
            config = nil
            return
        }
        status = "Translating from \(source.map(Languages.name) ?? "auto-detect")…"
        let next = TranslationSession.Configuration(source: source.map { Locale.Language(identifier: $0) },
                                                   target: Locale.Language(identifier: to))
        if var current = config, current.source == next.source, current.target == next.target {
            current.invalidate() // same languages as before: run .translationTask again
            config = current
        } else {
            config = next // setting a configuration triggers .translationTask in the view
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
        let target = config?.target?.minimalIdentifier ?? to
        let text = original
        do {
            let response = try await session.translate(text)
            // The user may have picked other languages or edited the text while this ran.
            guard config?.target?.minimalIdentifier == target, original == text else { return }
            translated = response.targetText
            status = "Translated from \(Languages.name(response.sourceLanguage.minimalIdentifier))"
            Log.write("translated (\(source) → \(target)): \(response.targetText.count) chars")
        } catch {
            Log.write("translation failed (\(source) → \(target)): \(error)")
            if config?.source != nil, sourceWasDetected {
                // Detection on short or mixed text is often wrong; let the
                // Translation framework pick the source language instead.
                sourceWasDetected = false
                status = "Retrying with automatic language detection…"
                config = TranslationSession.Configuration(source: nil, target: Locale.Language(identifier: to))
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
            if model.hasText {
                languageBar
                section(title: "Extracted text", text: $model.original)
                section(title: Languages.name(model.to), text: $model.translated, placeholder: model.status)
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

    private var languageBar: some View {
        HStack(spacing: 6) {
            Text("From").foregroundStyle(.secondary)
            Picker("From", selection: $model.from) {
                Text(Languages.name(Languages.auto)).tag(Languages.auto)
                Divider()
                ForEach(model.languages, id: \.self) { Text(Languages.name($0)).tag($0) }
            }
            .labelsHidden()
            .frame(width: 150)
            Button {
                model.swap()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
            }
            .buttonStyle(.borderless)
            .disabled(model.from == Languages.auto)
            .help("Swap languages")
            Text("To").foregroundStyle(.secondary)
            Picker("To", selection: $model.to) {
                ForEach(model.languages, id: \.self) { Text(Languages.name($0)).tag($0) }
            }
            .labelsHidden()
            .frame(width: 150)
            Spacer()
        }
        .controlSize(.small)
    }

    @ViewBuilder
    private func section(title: String, text: Binding<String>, placeholder: String = "") -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text.wrappedValue, forType: .string)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .disabled(text.wrappedValue.isEmpty)
            }
            TextEditor(text: text)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(4)
                .overlay(alignment: .topLeading) {
                    if text.wrappedValue.isEmpty {
                        Text(placeholder)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .allowsHitTesting(false)
                    }
                }
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
        }
    }
}
