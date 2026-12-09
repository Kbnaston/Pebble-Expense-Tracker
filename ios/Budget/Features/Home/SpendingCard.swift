import Charts
import SwiftData
import SwiftUI

/// Home card: this month's spending by category, with the top five listed.
struct SpendingCard: View {
    let entries: [LedgerEntry]
    let month: Date
    @Environment(AppSettings.self) private var settings

    private var items: [CategorySpend] { CategorySpend.group(entries) }
    private var total: Decimal { items.reduce(0) { $0 + $1.amount } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Spending by category") {
                NavigationLink("See all") { SpendingBreakdownView(month: month) }
            }
            NavigationLink { SpendingBreakdownView(month: month) } label: {
                Group {
                    if items.isEmpty {
                        HStack(spacing: 12) {
                            Image(systemName: "chart.pie").font(.title2).foregroundStyle(Theme.accent)
                            Text("Your spending by category will show here once you add expenses this month.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        HStack(alignment: .center, spacing: 18) {
                            SpendingPieChart(items: items)
                                .frame(width: 136, height: 136)
                            VStack(alignment: .leading, spacing: 9) {
                                ForEach(items.prefix(5)) { item in
                                    HStack(spacing: 8) {
                                        Circle().fill(item.color).frame(width: 8, height: 8)
                                        Text(item.name).lineLimit(1)
                                        Spacer(minLength: 4)
                                        Text(SpendingPieChart.percent(item.amount, of: total))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                    .font(.footnote)
                                }
                                if items.count > 5 {
                                    Text("+\(items.count - 5) more").font(.caption).foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                }
                .card(padding: 16)
            }
            .buttonStyle(.plain)
        }
    }
}
