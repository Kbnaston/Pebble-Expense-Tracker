import Charts
import SwiftData
import SwiftUI

/// Full breakdown for a month: an interactive pie chart and every category with its share.
struct SpendingBreakdownView: View {
    @State var month: Date

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                MonthPicker(month: $month)
                    .frame(maxWidth: .infinity)
                BreakdownContent(interval: MonthRange.interval(containing: month))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .background(Theme.background)
        .navigationTitle("Spending")
        .navigationBarTitleDisplayMode(.inline)
    }
}
