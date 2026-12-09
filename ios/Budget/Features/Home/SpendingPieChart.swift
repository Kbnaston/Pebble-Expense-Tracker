import Charts
import SwiftData
import SwiftUI

/// Pie (donut) chart of spending by category. The middle shows the total, or the
/// selected category when a slice is highlighted.
struct SpendingPieChart: View {
    let items: [CategorySpend]
    var selectedID: String? = nil
    var lineWidthRatio: CGFloat = 0.6
    @Environment(AppSettings.self) private var settings

    private var total: Decimal { items.reduce(0) { $0 + $1.amount } }
    private var selected: CategorySpend? { items.first { $0.id == selectedID } }

    var body: some View {
        Chart(items) { item in
            SectorMark(angle: .value("Spent", item.amount.doubleValue),
                       innerRadius: .ratio(lineWidthRatio),
                       angularInset: 1.5)
                .cornerRadius(4)
                .foregroundStyle(item.color)
                .opacity(selectedID == nil || selectedID == item.id ? 1 : 0.3)
        }
        .chartLegend(.hidden)
        .chartBackground { proxy in
            GeometryReader { geometry in
                if let frame = proxy.plotFrame {
                    let rect = geometry[frame]
                    VStack(spacing: 2) {
                        Text(selected?.name ?? "Spent")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text(settings.compact(selected?.amount ?? total))
                            .font(.system(.headline, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        if let selected, total > 0 {
                            Text(Self.percent(selected.amount, of: total))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: rect.width * lineWidthRatio * 0.85)
                    .position(x: rect.midX, y: rect.midY)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Spending by category")
        .accessibilityValue(items.prefix(5).map { "\($0.name) \(Self.percent($0.amount, of: total))" }.joined(separator: ", "))
    }

    static func percent(_ part: Decimal, of whole: Decimal) -> String {
        guard whole > 0 else { return "0%" }
        let value = (part / whole).doubleValue
        return value < 0.01 && value > 0 ? "<1%" : "\(Int((value * 100).rounded()))%"
    }
}
