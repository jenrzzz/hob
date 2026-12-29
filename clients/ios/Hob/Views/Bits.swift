import SwiftUI

/// The small parts the detail screens share.
struct StatusBadge: View {
    let status: String

    var body: some View {
        Text(status)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }

    private var color: Color {
        switch status {
        case "pending": return .orange
        case "granted", "completed": return .green
        case "denied", "failed": return .red
        case "building", "proposed", "executing": return .blue
        default: return .secondary
        }
    }
}

/// A labelled value; hidden when there is nothing to show.
struct Field: View {
    let label: String
    let value: String?

    init(_ label: String, _ value: String?) {
        self.label = label
        self.value = value
    }

    var body: some View {
        if let value, !value.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text(value).textSelection(.enabled)
            }
        }
    }
}

/// What hob's reviewers spent on a decision, and the way to their calls.
struct DecidingCostRow: View {
    let usage: DecidingCost?

    var body: some View {
        if let usage, usage.calls > 0, let ref = usage.ref {
            NavigationLink(value: Route.usage(UsageQuery(period: "all", filters: ["ref": ref]))) { Field("Cost of deciding", usage.text) }
        } else {
            Field("Cost of deciding", usage?.text)
        }
    }
}

/// Pretty-printed JSON in a scrolling monospace block; hidden when empty.
struct JSONBlock: View {
    let label: String
    let value: JSONValue?

    init(_ label: String, _ value: JSONValue?) {
        self.label = label
        self.value = value
    }

    var body: some View {
        if let value, !value.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                ScrollView(.horizontal) {
                    Text(value.pretty)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
        }
    }
}

extension JSONValue {
    /// Who and what first, then the short values, then the long ones.
    private static let leading = ["to", "cc", "bcc", "from", "subject", "title", "name", "url"]

    static func ordered(_ fields: [String: JSONValue]) -> [(key: String, value: JSONValue)] {
        func rank(_ key: String, _ value: JSONValue) -> Int {
            if let index = leading.firstIndex(of: key.lowercased()) { return index }
            let text = value.pretty
            return text.count > 80 || text.contains("\n") ? leading.count + 1 : leading.count
        }
        return fields.sorted { (rank($0.key, $0.value), $0.key) < (rank($1.key, $1.value), $1.key) }
            .map { (key: $0.key, value: $0.value) }
    }

    static func label(_ key: String) -> String {
        let words = key.replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// This value with any long run of base64 replaced by its size.
    var withoutFiles: JSONValue {
        switch self {
        case .string(let text) where text.utf8.count > 1024 && text.utf8.prefix(1024).allSatisfy(Self.isBase64):
            return .string("(a file, \(ByteCountFormatter.string(fromByteCount: Int64(text.utf8.count / 4 * 3), countStyle: .file)))")
        case .array(let items): return .array(items.map(\.withoutFiles))
        case .object(let fields): return .object(fields.mapValues(\.withoutFiles))
        default: return self
        }
    }

    private static func isBase64(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
             UInt8(ascii: "+"), UInt8(ascii: "/"), UInt8(ascii: "="): return true
        default: return false
        }
    }

    /// The JSON object a person typed, `{}` for nothing typed; throws what is wrong with it.
    static func object(from text: String) throws -> JSONValue {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .object([:]) }
        guard let value = try? JSONDecoder().decode(JSONValue.self, from: Data(trimmed.utf8)), case .object = value else {
            throw HobClient.Failure(status: 0, message: "Constraints must be a JSON object, like {\"days\": {\"max\": 14}}.")
        }
        return value
    }

    /// Arguments as a line of text, for a row: "To: … · Subject: …".
    var summary: String {
        guard case .object(let fields) = withoutFiles else { return pretty }
        return Self.ordered(fields).map { "\(Self.label($0.key)): \($0.value.stringValue ?? $0.value.pretty)" }.joined(separator: " · ")
    }
}

/// What the agent would act with, a field an argument and nothing cut short:
/// this is what a person is approving. The exact JSON is under "As sent".
struct ArgumentsSection: View {
    var title = "With"
    let value: JSONValue?

    var body: some View {
        // Files travel in arguments as base64: said, not shown.
        if let value = value?.withoutFiles, !value.isEmpty {
            Section(title) {
                if case .object(let fields) = value {
                    ForEach(JSONValue.ordered(fields), id: \.key) { key, value in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(JSONValue.label(key)).font(.caption).foregroundStyle(.secondary)
                            Self.text(value).textSelection(.enabled)
                        }
                    }
                    DisclosureGroup("As sent") {
                        Self.code(value)
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                } else {
                    Self.text(value).textSelection(.enabled)
                }
            }
        }
    }

    @ViewBuilder
    private static func text(_ value: JSONValue) -> some View {
        switch value {
        case .string(let text) where text.isEmpty:
            Text("empty").italic().foregroundStyle(.secondary)
        case .null:
            Text("null").italic().foregroundStyle(.secondary)
        case .array(let items) where !items.isEmpty && items.allSatisfy({ $0.stringValue != nil }):
            Text(items.compactMap(\.stringValue).joined(separator: "\n"))
        case .array, .object:
            code(value)
        default:
            Text(value.pretty)
        }
    }

    private static func code(_ value: JSONValue) -> some View {
        Text(value.pretty)
            .font(.system(.footnote, design: .monospaced))
            .foregroundStyle(.primary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The comment that becomes the decision's rationale, on the record.
struct CommentField: View {
    @Binding var text: String
    var lines: ClosedRange<Int> = 2...6

    var body: some View {
        TextField("Comment (kept as the rationale)", text: $text, axis: .vertical)
            .lineLimit(lines)
    }
}

/// The comment and the buttons that decide, pinned under a form so a long
/// ask is read with the answer in reach.
struct DecisionBar<Buttons: View>: View {
    @Binding var comment: String
    let submitting: Bool
    @ViewBuilder let buttons: Buttons

    var body: some View {
        VStack(spacing: 12) {
            CommentField(text: $comment, lines: 1...4)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            HStack(spacing: 12) { buttons }
                .controlSize(.large)
                .disabled(submitting)
        }
        .padding(.horizontal)
        .padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

/// A rule in brief: its effect, what the reviewer is told, what it admits.
struct HeldGrantRow: View {
    let grant: HeldGrant

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            EffectBadge(effect: grant.effect)
            if let guidance = grant.guidance, !guidance.isEmpty { Text(guidance).font(.footnote).lineLimit(4) }
            if let bounds = grant.bounds { Text(bounds).font(.footnote.monospaced()).foregroundStyle(.secondary) }
            if let release = grant.release, !release.isNone { Label(release.summary, systemImage: "arrow.down.to.line").font(.footnote).foregroundStyle(.secondary) }
        }
    }
}
