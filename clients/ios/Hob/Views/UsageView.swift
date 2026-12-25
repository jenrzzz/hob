import Charts
import SwiftUI

/// Every model call the household made: what it cost over time, by what, and
/// the calls themselves. Tapping a bar, a color or a row narrows all of it.
struct UsageView: View {
    @Environment(Session.self) private var session
    @State var query = UsageQuery()
    @State private var report: UsageReport?
    @State private var calls: [UsageCall] = []
    @State private var next: String?
    @State private var loadingMore = false
    @State private var loadError: String?

    var body: some View {
        List {
            if let loadError {
                Section {
                    Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                    Button("Try again") { Task { await load() } }
                }
            }
            if let report {
                Section {
                    Picker("Period", selection: period) {
                        ForEach(report.periods, id: \.key) { Text($0.label).tag($0.key) }
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
                UsageChart(report: report, query: $query)
                if query.isNarrowed {
                    Section {
                        HStack {
                            Text("Showing \(Text(report.label ?? "a selection").fontWeight(.semibold))")
                            Spacer()
                            Button("Clear") { query.clear() }
                        }
                    }
                }
                totals(report)
                Section("By") {
                    ForEach(report.breakdowns.filter { !$0.rows.isEmpty }) { breakdown($0) }
                }
                Section("Calls (\(report.stats.calls.formatted()))") {
                    if calls.isEmpty { Text("No calls match").foregroundStyle(.secondary) }
                    ForEach(calls) { call in
                        NavigationLink(value: Route.usageCall(call.id)) { UsageCallRow(call: call) }
                    }
                    if next != nil, loadError == nil {
                        ProgressView().frame(maxWidth: .infinity)
                            .onAppear { Task { await more() } }
                            .id(calls.count)
                    }
                }
            }
        }
        .overlay { if report == nil && loadError == nil { ProgressView() } }
        .navigationTitle("Usage")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if let report { options(report) } }
        .refreshable { await load() }
        .task(id: query) { await load() }
    }

    private var period: Binding<String> {
        Binding(get: { query.period }, set: { query.period = $0; query.from = nil; query.to = nil })
    }

    private var status: Binding<String> {
        Binding(get: { query.filters["status"] ?? "" }, set: { query.filters["status"] = $0.isEmpty ? nil : $0 })
    }

    private func options(_ report: UsageReport) -> some View {
        Menu("Options", systemImage: "slider.horizontal.3") {
            Picker("Color by", selection: $query.group) {
                ForEach(report.groups, id: \.key) { Text($0.label).tag($0.key) }
            }
            .pickerStyle(.menu)
            Picker("Measure", selection: $query.metric) {
                Text("Cost").tag("cost")
                Text("Calls").tag("calls")
            }
            .pickerStyle(.menu)
            Picker("Status", selection: status) {
                Text("Any").tag("")
                ForEach(report.statuses, id: \.key) { Text($0.label).tag($0.key) }
            }
            .pickerStyle(.menu)
        }
    }

    private func totals(_ report: UsageReport) -> some View {
        let stats = report.stats
        return Section {
            LabeledContent("Cost", value: Money.text(stats.cost) + (stats.unpriced > 0 ? "+" : ""))
            LabeledContent("Tokens", value: "\(compact(stats.inputTokens)) in, \(compact(stats.outputTokens)) out")
            if stats.cacheReadTokens > 0 { LabeledContent("From cache", value: compact(stats.cacheReadTokens)) }
            if let average = stats.avgDurationMs { LabeledContent("Average time", value: Took.text(ms: average)) }
            Stats(items: [("calls", stats.calls), ("refused", stats.refused), ("empty", stats.empty), ("failed", stats.failed)])
        } footer: {
            if !report.unpricedModels.isEmpty {
                Text("No price is set for \(report.unpricedModels.joined(separator: ", ")), so the cost is more than this.")
            }
        }
    }

    private func breakdown(_ breakdown: UsageReport.Breakdown) -> some View {
        DisclosureGroup(breakdown.label) {
            ForEach(breakdown.rows) { row in
                Button { query.toggle(breakdown.dim, row.key) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            LabeledContent(row.name, value: row.cost.map(Money.text) ?? "\(row.calls.formatted())×")
                            if let tokens = row.tokens {
                                Text(["\(row.calls.formatted()) call\(row.calls == 1 ? "" : "s")", "\(compact(tokens)) tokens", row.avgDurationMs.map { "\(Took.text(ms: $0)) average" },
                                      count(row.refused, "refused"), count(row.failed, "failed")].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if query.filters[breakdown.dim] == row.key { Image(systemName: "checkmark").foregroundStyle(.tint) }
                    }
                    .contentShape(Rectangle())
                }
                .tint(.primary)
                .accessibilityAddTraits(query.filters[breakdown.dim] == row.key ? .isSelected : [])
            }
        }
    }

    private func count(_ number: Int?, _ word: String) -> String? {
        guard let number, number > 0 else { return nil }
        return "\(number.formatted()) \(word)"
    }

    private func compact(_ number: Int) -> String { number.formatted(.number.notation(.compactName)) }

    private func load() async {
        let asked = query
        do {
            async let report = session.reading { try await $0.usageReport(asked) }
            async let page = session.reading { try await $0.usageCalls(asked, before: nil) }
            let (freshReport, freshPage) = try await (report, page)
            guard !Task.isCancelled, asked == query else { return }
            self.report = freshReport
            calls = freshPage.calls
            next = freshPage.next
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func more() async {
        guard !loadingMore, let cursor = next else { return }
        loadingMore = true
        defer { loadingMore = false }
        let asked = query
        do {
            let page = try await session.reading { try await $0.usageCalls(asked, before: cursor) }
            // Narrowed, or refreshed, while this was on its way.
            guard asked == query, next == cursor else { return }
            calls += page.calls
            next = page.next
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }
}

/// Spend or calls per hour, day or week, stacked. The legend carries each
/// color's name and amount, and the same numbers are there as a table.
private struct UsageChart: View {
    let report: UsageReport
    @Binding var query: UsageQuery

    private var total: Double { report.series.reduce(0) { $0 + $1.total } }
    private var chosen: String? { query.filters[query.group] }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text(amount(total)).font(.title.weight(.semibold)).monospacedDigit()
                Text("\(query.metric == "calls" ? "calls" : "spent"), per \(report.unit)").font(.subheadline).foregroundStyle(.secondary)
                if total > 0 { chart.frame(height: 190).padding(.top, 8) }
            }
            ForEach(report.series.filter { $0.total > 0 || $0.key == chosen }) { legend($0) }
            if total > 0 {
                DisclosureGroup("As a table") {
                    ForEach(report.buckets.filter { $0.calls > 0 }.reversed()) { bucket in
                        Button { query.toggle(bucket) } label: {
                            LabeledContent(bucket.longLabel, value: "\(amount(bucket.total))\(query.metric == "calls" ? "" : " · \(bucket.calls.formatted())×")")
                        }
                        .tint(.primary)
                        .accessibilityAddTraits(query.from == bucket.from ? .isSelected : [])
                    }
                }
            }
        }
    }

    private var chart: some View {
        Chart {
            ForEach(report.buckets) { bucket in
                ForEach(report.series) { series in
                    if let value = bucket.values[series.key] {
                        BarMark(x: .value("When", bucket.id), y: .value("Amount", value), width: .ratio(0.8))
                            .foregroundStyle(Self.color(series.slot))
                            .opacity(dimmed(bucket, series) ? 0.3 : 1)
                            .accessibilityLabel("\(bucket.longLabel), \(series.name)")
                            .accessibilityValue(amount(value))
                    }
                }
            }
        }
        // Every bar has its place, so an empty day is a gap and not missing.
        .chartXScale(domain: report.buckets.map(\.id))
        .chartXAxis {
            // Charts marks every category whatever `values` says, so the rest are left blank here.
            AxisMarks { mark in
                if let id = mark.as(String.self), let label = ticks[id] {
                    AxisValueLabel(collisionResolution: .disabled) { Text(label).fixedSize() }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { mark in
                AxisGridLine()
                AxisValueLabel { if let value = mark.as(Double.self) { Text(tick(value)) } }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onTapGesture { point in
                        guard let frame = proxy.plotFrame, let id: String = proxy.value(atX: point.x - geometry[frame].origin.x),
                              let bucket = report.buckets.first(where: { $0.id == id }) else { return }
                        query.toggle(bucket)
                    }
            }
        }
    }

    private func legend(_ series: UsageReport.Series) -> some View {
        Button {
            if series.slot > 0 { query.toggle(query.group, series.key) }
        } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 3).fill(Self.color(series.slot)).frame(width: 12, height: 12).padding(.trailing, 4).accessibilityHidden(true)
                LabeledContent(series.name, value: amount(series.total))
                if chosen == series.key { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .font(.subheadline)
            .contentShape(Rectangle())
        }
        .tint(.primary)
        .opacity(chosen == nil || chosen == series.key ? 1 : 0.5)
        .accessibilityAddTraits(chosen == series.key ? .isSelected : [])
    }

    /// About five of the bars, by id, and what each says under it.
    private var ticks: [String: String] {
        let every = max(1, Int((Double(report.buckets.count) / 5).rounded(.up)))
        return Dictionary(uniqueKeysWithValues: report.buckets.enumerated().filter { $0.offset % every == 0 }.map { ($0.element.id, $0.element.label) })
    }

    private func dimmed(_ bucket: UsageReport.Bucket, _ series: UsageReport.Series) -> Bool {
        (query.from != nil && query.from != bucket.from) || (chosen != nil && chosen != series.key)
    }

    private func amount(_ value: Double) -> String {
        query.metric == "calls" ? Int(value).formatted() : Money.text(value)
    }

    private func tick(_ value: Double) -> String {
        query.metric == "calls" ? value.formatted(.number.notation(.compactName)) : value.formatted(.currency(code: "USD").precision(.fractionLength(value > 0 && value < 10 ? 2 : 0)))
    }

    /// The admin page's slots, light and dark, in its order.
    private static let slots: [(light: UInt32, dark: UInt32)] = [
        (0xa8a49c, 0x5c5852), (0x2a78d6, 0x3987e5), (0xeb6834, 0xd95926), (0x1baf7a, 0x199e70), (0xeda100, 0xc98500),
        (0xe87ba4, 0xd55181), (0x008300, 0x0ca30c), (0x6250d6, 0x9085e9), (0xe34948, 0xe66767),
    ]

    private static func color(_ slot: Int) -> Color {
        let pair = slots.indices.contains(slot) ? slots[slot] : slots[0]
        return Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? pair.dark : pair.light
            return UIColor(red: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: 1)
        })
    }
}

enum Took {
    static func text(ms: Int) -> String {
        ms < 1000 ? "\(ms)ms" : "\((Double(ms) / 1000).formatted(.number.precision(.fractionLength(1))))s"
    }

    static func text(seconds: Int) -> String {
        seconds < 90 ? "\(seconds)s" : "\(Int((Double(seconds) / 60).rounded()))m"
    }
}

/// How a call went; nothing when it simply worked.
struct CallStatusBadge: View {
    let status: String

    var body: some View {
        if status != "success" {
            WardBadge(text: status.replacingOccurrences(of: "_", with: " "), color: ["error", "rate_limited"].contains(status) ? .red : .orange)
        }
    }
}

struct UsageCallRow: View {
    let call: UsageCall

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(call.operation ?? "(no operation)")
                Spacer()
                CallStatusBadge(status: call.status)
                if let cost = call.cost { Text(Money.text(cost)).foregroundStyle(.secondary).monospacedDigit() }
            }
            Text([call.who, call.surface, call.model].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
            Text([call.at.formatted(date: .abbreviated, time: .shortened), "\(call.tokens.formatted(.number.notation(.compactName))) tokens",
                  call.durationMs.map(Took.text(ms:))].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
            if !call.tools.isEmpty { Text("→ \(call.tools.joined(separator: ", "))").font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            if let error = call.error { Text(error).font(.caption).foregroundStyle(.red).lineLimit(2) }
        }
    }
}
