import Foundation

enum MonthRange {
    static func interval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        calendar.dateInterval(of: .month, for: date) ?? DateInterval(start: date, duration: 0)
    }

    /// The `count` months ending with the month containing `date`, oldest first.
    static func trailing(_ count: Int, from date: Date, calendar: Calendar = .current) -> [DateInterval] {
        (0..<count).reversed().compactMap { offset in
            calendar.date(byAdding: .month, value: -offset, to: date).map { interval(containing: $0, calendar: calendar) }
        }
    }

    /// Fraction of the month elapsed (0...1), for "on pace" hints.
    static func elapsedFraction(of interval: DateInterval, now: Date = .now) -> Double {
        guard interval.duration > 0 else { return 1 }
        return min(max(now.timeIntervalSince(interval.start) / interval.duration, 0), 1)
    }
}

enum BillSchedule {
    static func advance(_ date: Date, by frequency: BillFrequency, calendar: Calendar = .current) -> Date {
        let next: Date? = switch frequency {
        case .weekly: calendar.date(byAdding: .day, value: 7, to: date)
        case .biweekly: calendar.date(byAdding: .day, value: 14, to: date)
        case .monthly: calendar.date(byAdding: .month, value: 1, to: date)
        case .quarterly: calendar.date(byAdding: .month, value: 3, to: date)
        case .yearly: calendar.date(byAdding: .year, value: 1, to: date)
        }
        return next ?? date
    }

    /// When to remind: `daysBefore` days ahead of the due date at `hour`:00 local time.
    static func reminderDate(due: Date, daysBefore: Int, hour: Int = 9, calendar: Calendar = .current) -> Date? {
        guard daysBefore >= 0,
              let day = calendar.date(byAdding: .day, value: -daysBefore, to: calendar.startOfDay(for: due)) else { return nil }
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)
    }

    /// Normalised monthly cost, so weekly and yearly bills can be totalled together.
    static func monthlyCost(amount: Decimal, frequency: BillFrequency) -> Decimal {
        switch frequency {
        case .weekly: amount * 52 / 12
        case .biweekly: amount * 26 / 12
        case .monthly: amount
        case .quarterly: amount / 3
        case .yearly: amount / 12
        }
    }

    static func daysUntil(_ date: Date, from now: Date = .now, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }
}

enum GoalMath {
    static func progress(saved: Decimal, target: Decimal) -> Double {
        guard target > 0 else { return 0 }
        return min(max((saved / target).doubleValue, 0), 1)
    }

    /// The most to save in any one month to hit the target by the deadline, splitting the
    /// amount by day (see `schedule`). A short first month needs less, so this is what a full month takes.
    static func monthlyNeeded(target: Decimal, saved: Decimal, deadline: Date?, now: Date = .now, calendar: Calendar = .current) -> Decimal? {
        guard let deadline else { return nil }
        let remaining = target - saved
        guard remaining > 0 else { return 0 }
        return schedule(remaining, from: now, to: deadline, calendar: calendar).map(\.amount).max() ?? remaining
    }

    /// One month of a savings schedule: how many of its days count and what to put aside in it.
    struct MonthShare: Equatable {
        var month: Date
        var days: Int
        var amount: Decimal
    }

    /// Splits `amount` evenly by day from `start` up to the deadline (the day the money is needed,
    /// so it isn't counted), then adds the days up month by month. Starting on 9 Dec with $1,500 for
    /// 1 Mar is 82 days (23 + 31 + 28): December needs 23 days' worth, January 31 and February the
    /// rest. Each month is rounded up to whole dollars and the last month takes what's left, so the
    /// months always add up to `amount`.
    static func schedule(_ amount: Decimal, from start: Date, to deadline: Date, calendar: Calendar = .current) -> [MonthShare] {
        let first = calendar.startOfDay(for: start)
        let dayBefore = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: deadline)) ?? first
        let last = max(dayBefore, first)
        var months: [(month: Date, days: Int)] = []
        var day = first
        while day <= last, months.count < 1200 {
            guard let interval = calendar.dateInterval(of: .month, for: day) else { break }
            let end = min(interval.end, calendar.date(byAdding: .day, value: 1, to: last) ?? interval.end)
            let days = max(calendar.dateComponents([.day], from: day, to: end).day ?? 0, 1)
            months.append((interval.start, days))
            day = interval.end
        }
        guard amount > 0, !months.isEmpty else { return months.map { MonthShare(month: $0.month, days: $0.days, amount: 0) } }
        let totalDays = Decimal(months.reduce(0) { $0 + $1.days })
        var shares: [MonthShare] = []
        var given = Decimal.zero
        for (index, item) in months.enumerated() {
            let share: Decimal
            if index == months.count - 1 {
                share = max(amount - given, 0)
            } else {
                share = min(SavingsPlanner.roundUp(amount * Decimal(item.days) / totalDays), amount - given)
            }
            given += share
            shares.append(MonthShare(month: item.month, days: item.days, amount: share))
        }
        return shares
    }

    /// Months left to save in, counting the current month (at least 1). A part month counts as a
    /// whole one, so on 9 Dec a 28 Feb deadline gives 3: December, January and February.
    /// Compares calendar days, so a date picked as "30 May" counts the same whatever the time of day.
    static func monthsUntil(_ deadline: Date, now: Date = .now, calendar: Calendar = .current) -> Int {
        let gap = calendar.dateComponents([.month, .day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: deadline))
        let months = (gap.month ?? 0) + ((gap.day ?? 0) > 0 ? 1 : 0)
        return max(months, 1)
    }

    /// The first day of each month from next month up to the deadline's month: the months a
    /// plan can be set to start in.
    static func startMonths(deadline: Date, now: Date = .now, calendar: Calendar = .current) -> [Date] {
        guard let thisMonth = calendar.dateInterval(of: .month, for: now)?.start else { return [] }
        var months: [Date] = []
        var next = calendar.date(byAdding: .month, value: 1, to: thisMonth)
        while let month = next, month <= deadline, months.count < 120 {
            months.append(month)
            next = calendar.date(byAdding: .month, value: 1, to: month)
        }
        return months
    }
}

enum AlertRules {
    enum Level: Int, Comparable {
        case warning = 1, exceeded = 2
        static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Fixed costs like rent and bills are meant to use their whole budget, so they never get
    /// budget alerts: not on Home and not as notifications.
    static func skipsBudgetAlerts(categoryKey: String?) -> Bool {
        DefaultData.fixedCostKeys.contains(categoryKey ?? "")
    }

    /// Which budget alert (if any) applies for this spend against its monthly limit.
    static func level(spent: Decimal, limit: Decimal, warningThreshold: Double) -> Level? {
        guard limit > 0 else { return nil }
        let ratio = (spent / limit).doubleValue
        if ratio >= 1 { return .exceeded }
        if ratio >= warningThreshold { return .warning }
        return nil
    }

    /// True when `minimumCount` purchases happen within `window` seconds of each other.
    static func hasRapidBurst(_ dates: [Date], window: TimeInterval = 10 * 60, minimumCount: Int = 3) -> Bool {
        guard minimumCount > 1, dates.count >= minimumCount else { return false }
        let sorted = dates.sorted()
        for start in 0...(sorted.count - minimumCount) {
            if sorted[start + minimumCount - 1].timeIntervalSince(sorted[start]) <= window { return true }
        }
        return false
    }

    /// Days on which at least `threshold` purchases were made (for purchases logged without a time).
    static let busyDayThreshold = 8

    static func busyDays(_ dates: [Date], threshold: Int = busyDayThreshold, calendar: Calendar = .current) -> [Date] {
        Dictionary(grouping: dates, by: { calendar.startOfDay(for: $0) })
            .filter { $0.value.count >= threshold }
            .keys.sorted()
    }
}

struct CategorySpend: Identifiable {
    let category: BudgetCategory?
    let amount: Decimal
    var id: String { category?.id.uuidString ?? "uncategorized" }

    /// Groups budget-counting expenses by category, largest first.
    static func group(_ entries: [LedgerEntry]) -> [CategorySpend] {
        Dictionary(grouping: entries.filter(\.countsTowardBudget), by: { $0.category?.id })
            .map { _, items in CategorySpend(category: items.first?.category, amount: items.reduce(Decimal.zero) { $0 + $1.amount }) }
            .sorted { $0.amount > $1.amount }
    }
}

struct CategoryUsage: Identifiable {
    let category: BudgetCategory
    let ratio: Double
    var id: UUID { category.id }
}
