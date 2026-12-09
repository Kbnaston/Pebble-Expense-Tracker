import Charts
import SwiftData
import SwiftUI

/// The chart and category list inside the Spending page.
struct BreakdownContent: View {
    let interval: DateInterval
    @Query private var entries: [LedgerEntry]
    @Environment(AppSettings.self) private var settings
    @State private var selectedID: String?

    init(interval: DateInterval) {
        self.interval = interval
        let start = interval.start
        let end = interval.end
        _entries = Query(filter: #Predicate<LedgerEntry> { $0.date >= start && $0.date < end })
    }

    private var items: [CategorySpend] { CategorySpend.group(entries) }
    private var total: Decimal { items.reduce(0) { $0 + $1.amount } }

    var body: some View {
        if items.isEmpty {
            ContentUnavailableView("No spending this month", systemImage: "chart.pie",
                                   description: Text("Expenses you add or import for this month will be broken down here."))
                .padding(.top, 40)
        } else {
            VStack(spacing: 16) {
                VStack(spacing: 12) {
                    SpendingPieChart(items: items, selectedID: selectedID, lineWidthRatio: 0.62)
                        .chartOverlay { proxy in
                            GeometryReader { geometry in
                                Rectangle().fill(.clear).contentShape(Rectangle())
                                    .onTapGesture { location in
                                        guard let frame = proxy.plotFrame else { return }
                                        let tapped = item(at: location, in: geometry[frame])?.id
                                        withAnimation(.snappy) { selectedID = tapped == selectedID ? nil : tapped }
                                    }
                            }
                        }
                        .frame(height: 260)
                    Text(selectedID == nil ? "Tap a slice or a category to highlight it." : "Tap again to show everything.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .card(padding: 20)

                VStack(spacing: 0) {
                    ForEach(items) { item in
                        row(item)
                        if item.id != items.last?.id { Divider().padding(.leading, 48) }
                    }
                }
                .card(padding: 12)
            }
        }
    }

    private func row(_ item: CategorySpend) -> some View {
        let share = total > 0 ? (item.amount / total).doubleValue : 0
        let content = HStack(spacing: 12) {
            if let category = item.category {
                CategoryIcon(category: category)
            } else {
                CategoryIcon(symbol: "questionmark", colorHex: CategorySpend.uncategorizedHex)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(item.name).font(.body)
                    Spacer()
                    MoneyText(amount: item.amount).font(.body.weight(.medium))
                }
                HStack(spacing: 8) {
                    ProgressBar(value: share, tint: item.color, height: 4)
                    Text(SpendingPieChart.percent(item.amount, of: total))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 38, alignment: .trailing)
                }
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .opacity(selectedID == nil || selectedID == item.id ? 1 : 0.45)

        return Group {
            if let category = item.category {
                NavigationLink { CategoryDetailView(category: category, interval: interval) } label: { content }
                    .buttonStyle(.plain)
            } else {
                // No category page to open, so tapping highlights it in the chart instead.
                Button { toggleSelection(item) } label: { content }
                    .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func toggleSelection(_ item: CategorySpend) {
        withAnimation(.snappy) { selectedID = selectedID == item.id ? nil : item.id }
    }

    /// Finds the slice under a tap. Slices start at 12 o'clock and run clockwise;
    /// a tap in the hole or outside the ring selects nothing.
    private func item(at point: CGPoint, in plot: CGRect) -> CategorySpend? {
        let dx = point.x - plot.midX
        let dy = point.y - plot.midY
        let radius = min(plot.width, plot.height) / 2
        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance <= radius, distance >= radius * 0.62 else { return nil }
        var angle = atan2(dx, -dy)
        if angle < 0 { angle += 2 * .pi }
        let target = angle / (2 * .pi) * total.doubleValue
        var running = 0.0
        for item in items {
            running += item.amount.doubleValue
            if target <= running { return item }
        }
        return items.last
    }
}
