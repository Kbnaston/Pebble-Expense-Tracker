import SwiftData
import SwiftUI

struct DashboardView: View {
    @Binding var selectedTab: AppTab
    @Binding var planSection: PlanSection
    @Environment(\.modelContext) private var context
    @State private var month = Date.now
    @State private var showSettings = false
    @Environment(AppSettings.self) private var settings

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    DashboardContent(month: month, selectedTab: $selectedTab, planSection: $planSection)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .background(Theme.background)
            .toolbar(.hidden, for: .navigationBar)
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !settings.userName.isEmpty {
                Text("\(Self.greeting()), \(settings.userName)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
            HStack {
                MonthPicker(month: $month)
                Spacer()
                Button { showSettings = true } label: {
                    ProfileBadge(size: 34)
                }
                .accessibilityLabel("You and settings")
            }
        }
        .padding(.top, 8)
    }

    static func greeting(at date: Date = .now) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }
}

private struct DashboardContent: View {
    let month: Date
    let interval: DateInterval
    @Binding var selectedTab: AppTab
    @Binding var planSection: PlanSection
    @Environment(AppSettings.self) private var settings
    @Query private var monthEntries: [LedgerEntry]
    @Query(sort: \BudgetCategory.sortOrder) private var categories: [BudgetCategory]
    @Query(sort: \Bill.nextDueDate) private var bills: [Bill]
    @Query(DashboardContent.recentDescriptor) private var recent: [LedgerEntry]
    @Query private var accounts: [Account]
    @Query private var goals: [SavingsGoal]

    static var recentDescriptor: FetchDescriptor<LedgerEntry> {
        var descriptor = FetchDescriptor<LedgerEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 5
        return descriptor
    }

    init(month: Date, selectedTab: Binding<AppTab>, planSection: Binding<PlanSection>) {
        self.month = month
        let interval = MonthRange.interval(containing: month)
        self.interval = interval
        _selectedTab = selectedTab
        _planSection = planSection
        let start = interval.start
        let end = interval.end
        _monthEntries = Query(filter: #Predicate<LedgerEntry> { $0.date >= start && $0.date < end },
                              sort: \LedgerEntry.date, order: .reverse)
    }

    private var isCurrentMonth: Bool { Calendar.current.isDate(month, equalTo: .now, toGranularity: .month) }
    private var spent: Decimal { monthEntries.filter(\.countsTowardBudget).reduce(0) { $0 + $1.amount } }
    private var income: Decimal { monthEntries.filter { $0.kind == .income && !$0.isExcluded }.reduce(0) { $0 + $1.amount } }
    private var budgeted: Decimal { categories.filter { !$0.isIncome }.compactMap(\.monthlyLimit).reduce(0, +) }
    private var left: Decimal { budgeted - spent }

    /// What's left in everyday budgets, leaving out fixed costs like rent and bills,
    /// so the per-day figure isn't inflated by a payment that hasn't gone out yet.
    private var everydayLeft: Decimal? { everyday.map { $0.limit - $0.used } }

    /// Everyday budgets (not rent or bills): their total limit and what's been spent in them.
    private var everyday: (limit: Decimal, used: Decimal)? {
        let cats = categories.filter { category in
            !category.isIncome && (category.monthlyLimit ?? 0) > 0 && !DefaultData.fixedCostKeys.contains(category.key ?? "")
        }
        guard !cats.isEmpty else { return nil }
        let ids = Set(cats.map(\.id))
        let limit = cats.compactMap(\.monthlyLimit).reduce(0, +)
        let used = monthEntries.filter { $0.countsTowardBudget && ($0.category.map { ids.contains($0.id) } ?? false) }
            .reduce(Decimal.zero) { $0 + $1.amount }
        return (limit, used)
    }

    /// Days left in the month including today.
    private var daysLeft: Int {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let days = calendar.dateComponents([.day], from: today, to: interval.end).day ?? 0
        return max(days, 1)
    }

    /// The everyday category closest to (or furthest over) its limit, if any is past the warning line.
    /// Fixed costs like rent are left out: they're meant to use their whole budget.
    private var topAlert: (category: BudgetCategory, spent: Decimal, limit: Decimal)? {
        categories.compactMap { category -> (BudgetCategory, Decimal, Decimal)? in
            guard !category.isIncome, !AlertRules.skipsBudgetAlerts(categoryKey: category.key),
                  let limit = category.monthlyLimit, limit > 0 else { return nil }
            let spent = category.spent(in: interval)
            return (spent / limit).doubleValue >= settings.budgetWarningThreshold ? (category, spent, limit) : nil
        }
        .max { $0.1 / $0.2 < $1.1 / $1.2 }
    }

    private var upcomingBills: [Bill] {
        let horizon = Calendar.current.date(byAdding: .day, value: 14, to: .now) ?? .now
        return Array(bills.filter { $0.nextDueDate <= horizon }.prefix(3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            safeToSpendCard
            if !accounts.isEmpty { accountStrip }
            if let alert = topAlert { alertBanner(alert.category, spent: alert.spent, limit: alert.limit) }
            recentSection
            if !upcomingBills.isEmpty { billsSection }
            if !homeBudgets.isEmpty { budgetsSection }
            if isCurrentMonth, let plan = goals.first(where: { $0.id == settings.homePlanGoalID }) {
                SavingsPlanCard(goal: plan)
            }
            if isCurrentMonth { InsightsCard(limit: 1) }
            SpendingCard(entries: monthEntries, month: month)
        }
    }

    // MARK: Sections

    /// Money you can spend now: bank, savings, e-wallet and cash accounts.
    private var inAccounts: Decimal { accounts.filter(\.kind.isSpendable).reduce(0) { $0 + $1.balance } }

    /// Everyday budget left for the rest of the month, shared over the days left.
    private var safeToday: Decimal? {
        guard isCurrentMonth, budgeted > 0 else { return nil }
        let available = everydayLeft ?? left
        return max(available, 0) / Decimal(daysLeft)
    }

    /// The one number up top: what you can spend today, then the month at a glance.
    private var safeToSpendCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            if budgeted > 0 {
                HStack {
                    Text(isCurrentMonth ? "Safe to spend today" : "Left to spend")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    let onTrack = left >= 0 && (paceRatio <= 1.1 || !isCurrentMonth)
                    let status = left < 0 ? Theme.negative : left == 0 ? Theme.warning : onTrack ? Theme.positive : Theme.warning
                    Text(left < 0 ? "Over budget" : left == 0 ? "Budget hit" : onTrack ? "On track" : "Spending fast")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .foregroundStyle(status)
                        .background(status.opacity(0.14), in: Capsule())
                }
                MoneyText(amount: safeToday ?? left)
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                    .foregroundStyle(left < 0 ? Theme.negative : Color.primary)
                    .minimumScaleFactor(0.6).lineLimit(1)
                let progress = (spent / budgeted).doubleValue
                ProgressBar(value: progress, tint: Theme.budgetColor(progress: progress, warningAt: settings.budgetWarningThreshold), height: 8)
                Text(isCurrentMonth
                     ? "\(settings.format(max(left, 0))) left of \(settings.format(budgeted)) · \(daysLeft) day\(daysLeft == 1 ? "" : "s") to go"
                     : "\(settings.format(spent)) of \(settings.format(budgeted))")
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            } else {
                Text("In your accounts").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                MoneyText(amount: inAccounts).font(.system(size: 52, weight: .bold, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
                Button {
                    planSection = .budgets
                    selectedTab = .plan
                } label: {
                    Label("Set monthly budgets to see what's safe to spend", systemImage: "plus")
                        .font(.subheadline.weight(.medium))
                }
            }
            HStack(spacing: 8) {
                miniTile("In accounts", inAccounts) { selectedTab = .accounts }
                NavigationLink { TransactionsView(month: month) } label: { miniTileLabel("Spent", spent, dot: Theme.warning) }
                NavigationLink { TransactionsView(month: month) } label: { miniTileLabel("Income", income, color: Theme.positive, dot: Theme.positive) }
            }
            .buttonStyle(.plain)
        }
        .glowPanel(Theme.accent)
        .padding(.top, 8)
    }

    /// How far spending is ahead of the calendar: 1 means exactly on pace.
    /// Uses everyday budgets only, so rent paid on the 1st doesn't count as spending fast.
    private var paceRatio: Double {
        let (limit, used) = everyday ?? (budgeted, spent)
        guard limit > 0 else { return 0 }
        // Give the first few days some slack: one coffee on day one isn't "fast".
        let elapsed = max(MonthRange.elapsedFraction(of: interval), 0.1)
        return (used / limit).doubleValue / elapsed
    }

    private func miniTile(_ title: String, _ amount: Decimal, action: @escaping () -> Void) -> some View {
        Button(action: action) { miniTileLabel(title, amount) }
    }

    /// A small stat tile. The coloured dot is the same colour code used everywhere: gold accounts, orange spending, green income.
    private func miniTileLabel(_ title: String, _ amount: Decimal, color: Color = .primary, dot: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle().fill(dot ?? Theme.accent).frame(width: 7, height: 7).accessibilityHidden(true)
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
            MoneyText(amount: amount).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                .minimumScaleFactor(0.7).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 9)
        .background(Theme.card.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
    }

    /// Each account as a small card in its own colour; tap for its page.
    private var accountStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(orderedAccounts) { account in
                    NavigationLink { TransactionsView(account: account) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                AccountBadge(account: account, size: 26)
                                Text(account.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            }
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                MoneyText(amount: account.balance).font(.headline)
                                if account.kind.isLiability { Text("owed").font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                        .frame(width: 150, alignment: .leading)
                        .card(padding: 14, tint: account.color)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    /// Main account first, then money you can spend, then cards and loans.
    private var orderedAccounts: [Account] {
        accounts.sorted { a, b in
            let mainA = a.id == settings.mainAccountID, mainB = b.id == settings.mainAccountID
            if mainA != mainB { return mainA }
            if a.kind.isSpendable != b.kind.isSpendable { return a.kind.isSpendable }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// Spent the whole budget exactly: "budget hit" in amber. Only going past it is red.
    private func alertBanner(_ category: BudgetCategory, spent: Decimal, limit: Decimal) -> some View {
        let over = spent > limit, hit = spent == limit
        let ratio = (spent / limit).doubleValue
        return Button {
            planSection = .budgets
            selectedTab = .plan
        } label: {
            HStack(spacing: 10) {
                Image(systemName: over ? "exclamationmark.circle.fill" : hit ? "flag.checkered" : "exclamationmark.triangle.fill")
                Text(over ? "\(category.name) is over budget" : hit ? "\(category.name): budget hit"
                     : "\(category.name) is at \(Int(ratio * 100))% of budget")
                    .font(.subheadline.weight(hit ? .semibold : .medium))
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
            }
            .foregroundStyle(over ? Theme.negative : Theme.warning)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(over ? Theme.negative.opacity(0.1) : hit ? Theme.warning.opacity(0.16) : Theme.warningSoft,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// The everyday budgets that most need watching: the three furthest through their limit.
    /// Rent and bills are left out; they're paid in one go and have their own section.
    private var homeBudgets: [(category: BudgetCategory, spent: Decimal)] {
        categories.compactMap { category -> (BudgetCategory, Decimal)? in
            guard !category.isIncome, let limit = category.monthlyLimit, limit > 0,
                  !AlertRules.skipsBudgetAlerts(categoryKey: category.key) else { return nil }
            return (category, category.spent(in: interval))
        }
        .sorted { ($0.1 / ($0.0.monthlyLimit ?? 1)) > ($1.1 / ($1.0.monthlyLimit ?? 1)) }
        .prefix(3)
        .map { (category: $0.0, spent: $0.1) }
    }

    private var budgetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Budgets") {
                Button("See all") {
                    planSection = .budgets
                    selectedTab = .plan
                }
            }
            VStack(spacing: 0) {
                ForEach(homeBudgets, id: \.category.id) { item in
                    NavigationLink {
                        CategoryDetailView(category: item.category, interval: interval)
                    } label: {
                        BudgetRow(category: item.category, spent: item.spent, interval: interval)
                    }
                    .buttonStyle(.plain)
                    if item.category.id != homeBudgets.last?.category.id { Divider().padding(.leading, 48) }
                }
            }
            .card(padding: 12)
        }
    }

    private var billsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Upcoming") {
                Button("See all") {
                    planSection = .bills
                    selectedTab = .plan
                }
            }
            VStack(spacing: 0) {
                ForEach(upcomingBills) { bill in
                    BillRow(bill: bill).padding(.vertical, 4)
                    if bill.id != upcomingBills.last?.id { Divider().padding(.leading, 48) }
                }
            }
            .card(padding: 12)
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Recent") {
                NavigationLink("See all") { TransactionsView() }
            }
            if recent.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "plus.circle").font(.title2).foregroundStyle(Theme.accent)
                    Text("Tap + to add your first expense.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .card(padding: 24)
            } else {
                VStack(spacing: 0) {
                    ForEach(recent) { entry in
                        TransactionRow(entry: entry).padding(.vertical, 4)
                        if entry.id != recent.last?.id { Divider().padding(.leading, 48) }
                    }
                }
                .card(padding: 12)
            }
        }
    }
}
