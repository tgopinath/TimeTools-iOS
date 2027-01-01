import SwiftUI
import SwiftData
import UIKit
import TimeToolsCore

// MARK: - Payload: the inputs stored with a history entry so it can refill the form

struct Payload {
    let values: [String: Any]

    init?(json: String?) {
        guard let json, let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        values = obj
    }

    func str(_ key: String, _ fallback: String = "") -> String {
        switch values[key] {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        default: return fallback
        }
    }

    func bool(_ key: String, _ fallback: Bool = false) -> Bool {
        switch values[key] {
        case let b as Bool: return b
        case let s as String: return s == "true"
        case let n as NSNumber: return n.boolValue
        default: return fallback
        }
    }

    /// Encodes inputs as a JSON object with sorted keys, so the same inputs give the same text (for de-duplication).
    static func encode(_ pairs: [String: Any?]) -> String {
        let clean = pairs.compactMapValues { $0 }
        let data = (try? JSONSerialization.data(withJSONObject: clean, options: [.sortedKeys])) ?? Data("{}".utf8)
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}

// MARK: - ToolHost: what a tool screen can ask of the app (the Android ToolHost)

@MainActor @Observable final class ToolHost {
    let tool: ToolDefinition
    /// Inputs of the history entry the user reopened, or nil.
    let restored: Payload?
    private let context: ModelContext
    var toast: String?

    init(tool: ToolDefinition, restoredJSON: String?, context: ModelContext) {
        self.tool = tool
        self.restored = Payload(json: restoredJSON)
        self.context = context
    }

    /// Saves a result to History; the same tool + inputs replaces the older entry instead of duplicating it.
    func saveToHistory(_ summary: String, detail: String, payload: [String: Any?], announce: Bool = true) {
        let json = Payload.encode(payload)
        let toolId = tool.id
        let existing = (try? context.fetch(FetchDescriptor<HistoryEntry>(predicate: #Predicate { $0.toolId == toolId && $0.payload == json }))) ?? []
        existing.forEach { context.delete($0) }
        context.insert(HistoryEntry(toolId: toolId, summary: summary, detail: detail, payload: json))
        try? context.save()
        if announce { show("Saved to History") }
    }

    func copy(_ text: String) {
        UIPasteboard.general.string = text
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        show("Copied")
    }

    func show(_ message: String) {
        toast = message
        UIAccessibility.post(notification: .announcement, argument: message)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if toast == message { toast = nil }
        }
    }
}

// MARK: - Results

struct ResultLine: Identifiable {
    let id = UUID()
    let label: String
    let value: String
    var emphasized = false
}

extension Array where Element == ResultLine {
    /// Copy/share text: one "label: value" per line.
    func asText(_ title: String) -> String { tr(title) + "\n" + map { "\(tr($0.label)): \(tr($0.value))" }.joined(separator: "\n") }
}

/// A result card: the headline value large, the rest as label–value rows, with Copy and Share.
struct ResultSection: View {
    let host: ToolHost
    let lines: [ResultLine]
    var title: String? = nil
    var shareTitle: String
    var note: String? = nil

    var body: some View {
        Section {
            ForEach(lines) { line in
                if line.emphasized {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(line.label).font(.subheadline).foregroundStyle(.secondary)
                        Text(line.value).font(.title2.weight(.semibold)).monospacedDigit().textSelection(.enabled)
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                } else {
                    LabeledContent(line.label) { Text(line.value).monospacedDigit().textSelection(.enabled) }
                }
            }
            HStack(spacing: 12) {
                Button { host.copy(lines.asText(shareTitle)) } label: { Label("Copy", systemImage: "doc.on.doc") }
                    .buttonStyle(.bordered)
                ShareLink(item: lines.asText(shareTitle)) { Label("Share", systemImage: "square.and.arrow.up") }
                    .buttonStyle(.bordered)
            }
            .labelStyle(.titleAndIcon)
            .listRowSeparator(.hidden)
        } header: {
            Text(title ?? "Result")
        } footer: {
            if let note { Text(note) }
        }
    }
}

// MARK: - Inputs

/// A labelled number field with optional ₹ prefix / unit suffix and an error line under it.
struct NumberField: View {
    let label: String
    @Binding var text: String
    var prefix: String? = nil
    var suffix: String? = nil
    var error: String? = nil
    var supporting: String? = nil
    var allowNegative = false
    var allowDecimal = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(label)
                Spacer(minLength: 8)
                if let prefix { Text(prefix.trimmingCharacters(in: .whitespaces)).foregroundStyle(.secondary) }
                TextField("0", text: $text)
                    .keyboardType(allowNegative ? .numbersAndPunctuation : (allowDecimal ? .decimalPad : .numberPad))
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(minWidth: 80)
                    .accessibilityLabel(label)
                    .accessibilityHint([prefix, suffix].compactMap { $0 }.joined(separator: " "))
                if let suffix { Text(suffix).foregroundStyle(.secondary) }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.circle.fill")
                    .font(.footnote).foregroundStyle(Kolam.danger)
            } else if let supporting {
                Text(supporting).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

/// Calculate + Reset, in their own section at the end of the inputs.
struct FormActions: View {
    var primary = "Calculate"
    let onPrimary: () -> Void
    let onReset: () -> Void

    var body: some View {
        Section {
            Button {
                hideKeyboard()
                onPrimary()
            } label: {
                Text(primary).font(.headline).frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            Button("Reset", role: .destructive) { hideKeyboard(); onReset() }
                .frame(maxWidth: .infinity)
        }
    }
}

enum BannerTone { case info, warning, error, success }

/// Coloured note in a form, always with an icon so colour isn't the only signal.
struct InfoBanner: View {
    let text: String
    var tone: BannerTone = .info

    var body: some View {
        let (icon, fg, bg): (String, Color, Color) = {
            switch tone {
            case .info: return ("info.circle.fill", Kolam.info, Kolam.infoSoft)
            case .warning: return ("exclamationmark.triangle.fill", Kolam.warning, Kolam.warningSoft)
            case .error: return ("xmark.octagon.fill", Kolam.danger, Kolam.dangerSoft)
            case .success: return ("checkmark.circle.fill", Kolam.success, Kolam.successSoft)
            }
        }()
        Label { Text(text).foregroundStyle(Kolam.ink) } icon: { Image(systemName: icon).foregroundStyle(fg) }
            .font(.footnote)
            .listRowBackground(bg)
    }
}

/// "Save to history" row.
struct SaveToHistoryButton: View {
    let action: () -> Void
    var body: some View {
        Section { Button(action: action) { Label("Save to History", systemImage: "bookmark") } }
    }
}

@MainActor func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

// MARK: - Formatting shortcuts used by the tool screens

/// "15 Dec 2026"
func formatDate(_ d: CivilDate) -> String { d.date().formatted(date: .abbreviated, time: .omitted) }
/// "Tue, 15 Dec"
func formatShortDay(_ d: CivilDate) -> String { d.date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
/// "Tue, 15 Dec 2026"
func formatLongDay(_ d: CivilDate) -> String { d.date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()) }
func plural(_ n: Int, _ one: String) -> String { "\(n) \(one)" + (n == 1 ? "" : "s") }
func grouped(_ n: Int) -> String { MilestoneMath.grouped(n) }
func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
