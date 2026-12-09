import XCTest
@testable import Budget

final class SavingsCoachTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)
    private let now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 1))!
    private let dining = UUID(), shopping = UUID()

    private func month(_ offset: Int, income: Decimal, dining diningSpend: Decimal, shopping shoppingSpend: Decimal) -> [Insights.Txn] {
        let date = calendar.date(byAdding: .month, value: offset, to: now)!
        return [
            .init(date: date, amount: income, kind: .income, merchant: "Pay", categoryID: nil),
            .init(date: date, amount: diningSpend, kind: .expense, merchant: "Cafe", categoryID: dining),
            .init(date: date, amount: shoppingSpend, kind: .expense, merchant: "Shop", categoryID: shopping),
        ]
    }

    private func answers(target: Decimal, months: Int, saved: Decimal = 0, frequency: SavingsCoach.PayFrequency = .monthly,
                         pace: SavingsCoach.Pace = .steady) -> SavingsCoach.Answers {
        SavingsCoach.Answers(
            kind: .trip, name: "Japan", target: target, alreadySaved: saved,
            deadline: calendar.date(byAdding: .month, value: months, to: now)!, frequency: frequency, payday: 25, pace: pace,
            cutCategories: [.init(id: dining, key: "dining", name: "Food & Drinks"), .init(id: shopping, key: "shopping", name: "Shopping")],
            savingsAccount: "High-Yield Savings")
    }

    func testPerPaydayFollowsPayFrequency() {
        let history = [month(-3, income: 3000, dining: 400, shopping: 200)]
        let monthly = SavingsCoach.make(answers(target: 1200, months: 6), history: history, now: now, calendar: calendar)
        // 182 days to 1 June: a 31-day month needs 1,200 × 31 ÷ 182 = 204.4, rounded up.
        XCTAssertEqual(monthly.monthly, 205)
        XCTAssertEqual(monthly.perPayday, 205)
        let fortnightly = SavingsCoach.make(answers(target: 1200, months: 6, frequency: .fortnightly), history: history, now: now, calendar: calendar)
        XCTAssertEqual(fortnightly.perPayday, 95) // 205 × 12 ÷ 26 = 94.6, rounded up
    }

    func testStepsUseTheUsersOwnNumbers() {
        // Income only just covers spending, so the $500/month must come from cuts.
        let history = [month(-1, income: 600, dining: 400, shopping: 200)]
        let plan = SavingsCoach.make(answers(target: 600, months: 6, saved: 0, pace: .ambitious), history: history, now: now, calendar: calendar)
        let titles = plan.steps.map(\.title)
        XCTAssertEqual(titles.first, "Keep it in High-Yield Savings")
        XCTAssertTrue(titles.contains("Move $103 on the 25th of each month"))
        let diningStep = plan.steps.first { $0.id == "cut-dining" }
        XCTAssertNotNil(diningStep)
        XCTAssertTrue(diningStep!.detail.contains("You usually spend $400"))
        XCTAssertTrue(diningStep!.detail.contains("Cook at home"))
        XCTAssertEqual(plan.steps.last?.id, "checkin")
    }

    func testFlagsAGapWhenTheGoalDoesNotFit() {
        let history = [month(-1, income: 600, dining: 400, shopping: 200)]
        let plan = SavingsCoach.make(answers(target: 6000, months: 3, pace: .gentle), history: history, now: now, calendar: calendar)
        XCTAssertGreaterThan(plan.basis.shortBy, 0)
        XCTAssertTrue(plan.steps.contains { $0.id == "gap" })
    }

    func testAlreadySavedAddsAStepAndCountsTowardMilestones() {
        let plan = SavingsCoach.make(answers(target: 1000, months: 4, saved: 200), history: [], now: now, calendar: calendar)
        XCTAssertTrue(plan.steps.contains { $0.id == "start" })
        XCTAssertEqual(plan.milestones.map(\.amount), [405, 610, 796, 1000]) // by day: 31, 31, 28 and 31 days
    }

    func testLongPlansShowFiveCheckpointsEndingAtTheTarget() {
        let plan = SavingsCoach.make(answers(target: 2400, months: 24), history: [], now: now, calendar: calendar)
        XCTAssertEqual(plan.milestones.count, 5)
        XCTAssertEqual(plan.milestones.last?.amount, 2400)
    }

    func testStartingNowCountsThisMonth() {
        // 9 Dec, saving $1,500 for 28 Feb: 81 days (23 + 31 + 27), shared out by day.
        let today = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9))!
        var a = answers(target: 1500, months: 0)
        a.deadline = calendar.date(from: DateComponents(year: 2027, month: 2, day: 28))!
        let plan = SavingsCoach.make(a, history: [], now: today, calendar: calendar)
        XCTAssertEqual(plan.months, 3)
        XCTAssertEqual(plan.monthly, 575)
        XCTAssertEqual(plan.milestones.map { calendar.component(.month, from: $0.date) }, [12, 1, 2])
        XCTAssertEqual(plan.milestones.map(\.saving), [426, 575, 499])
        XCTAssertEqual(plan.milestones.map(\.amount), [426, 1001, 1500])
        XCTAssertFalse(plan.steps.contains { $0.id == "begin" })
    }

    func testStartingLaterSpreadsOverTheMonthsFromThen() {
        let today = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9))!
        var a = answers(target: 1500, months: 0)
        a.deadline = calendar.date(from: DateComponents(year: 2027, month: 2, day: 28))!
        a.startMonth = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        let plan = SavingsCoach.make(a, history: [], now: today, calendar: calendar)
        XCTAssertEqual(plan.months, 2)
        XCTAssertEqual(plan.monthly, 802) // January is 31 of the 58 days
        XCTAssertEqual(plan.milestones.map { calendar.component(.month, from: $0.date) }, [1, 2])
        XCTAssertEqual(plan.steps.first?.id, "begin")
        XCTAssertEqual(plan.steps.first?.title, "Start saving in January")
    }

    func testStartMonthsRunFromNextMonthToTheDeadline() {
        let today = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9))!
        let deadline = calendar.date(from: DateComponents(year: 2027, month: 2, day: 28))!
        let months = GoalMath.startMonths(deadline: deadline, now: today, calendar: calendar)
        XCTAssertEqual(months.map { calendar.component(.month, from: $0) }, [1, 2])
        XCTAssertTrue(months.allSatisfy { calendar.component(.day, from: $0) == 1 })
    }

    func testFindsTheUsualPayday() {
        let dates = [25, 25, 24].map { calendar.date(from: DateComponents(year: 2026, month: 9, day: $0))! }
        XCTAssertEqual(SavingsCoach.usualPayday(dates, calendar: calendar), 25)
        XCTAssertNil(SavingsCoach.usualPayday([dates[0]], calendar: calendar))
    }

    func testEmergencyFundIsThreeMonthsOfSpending() {
        XCTAssertEqual(SavingsCoach.emergencyTarget(usualSpending: 3040.33), 9200)
    }

    func testExpectedProgress() {
        let start = calendar.date(byAdding: .month, value: -2, to: now)!
        XCTAssertEqual(SavingsCoach.expected(startSaved: 100, monthly: 200, target: 1000, start: start, now: now, calendar: calendar), 500)
    }

    func testOrdinals() {
        XCTAssertEqual([1, 2, 3, 11, 22, 25].map(SavingsCoach.ordinal), ["1st", "2nd", "3rd", "11th", "22nd", "25th"])
    }
}

final class SavingsPlannerPrecisionTests: XCTestCase {
    /// Amounts that don't split evenly used to turn into NaN on the second pass and drop every cut.
    func testUnevenSplitsStillProduceCuts() {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let a = UUID(), b = UUID()
        let month = [
            Insights.Txn(date: now, amount: 600, kind: .income, merchant: "Pay", categoryID: nil),
            Insights.Txn(date: now, amount: 400, kind: .expense, merchant: "A", categoryID: a),
            Insights.Txn(date: now, amount: 200, kind: .expense, merchant: "B", categoryID: b),
        ]
        let plan = SavingsPlanner.make(target: 600, deadline: calendar.date(byAdding: .month, value: 6, to: now)!,
                                       history: [month], flexibleCategories: [a, b], now: now, calendar: calendar)
        XCTAssertEqual(plan.cuts.map(\.cut), [69, 35])
        XCTAssertEqual(plan.shortBy, 0)
    }
}

final class WholeBudgetTests: XCTestCase {
    private let food = UUID(), fun = UUID()

    func testKeepsUsualSpendingWhenEverythingFits() {
        let budget = SavingsCoach.wholeBudget(
            income: 5000, fixed: 2000, goals: [.init(name: "Trip", monthly: 600, isNew: true), .init(name: "Laptop", monthly: 150)],
            everyday: [food: 400, fun: 100], daysInMonth: 30)
        XCTAssertEqual(budget.goalsTotal, 750)
        XCTAssertEqual(budget.spendable, 2250)
        XCTAssertEqual(budget.lines.map(\.cap), [400, 100])
        XCTAssertEqual(budget.spare, 1750)
        XCTAssertEqual(budget.daily, Decimal(string: "16.66"))
        XCTAssertFalse(budget.isTight)
    }

    func testUsesThePlansLowerLimits() {
        let budget = SavingsCoach.wholeBudget(income: 3000, fixed: 1000, goals: [], everyday: [food: 400, fun: 100],
                                              targets: [fun: 60])
        XCTAssertEqual(budget.lines.first { $0.categoryID == fun }?.cap, 60)
    }

    func testShrinksEverydaySpendingEvenlyWhenGoalsDontFit() {
        // 300 left for 500 of usual spending: everything scales to 60%.
        let budget = SavingsCoach.wholeBudget(income: 2000, fixed: 1200, goals: [.init(name: "Car", monthly: 500)],
                                              everyday: [food: 400, fun: 100])
        XCTAssertEqual(budget.lines.map(\.cap), [240, 60])
        XCTAssertLessThanOrEqual(budget.everydayTotal, budget.spendable)
        XCTAssertTrue(budget.isTight)
    }

    func testReportsShortfallWhenGoalsAndFixedCostsExceedIncome() {
        let budget = SavingsCoach.wholeBudget(income: 2000, fixed: 1800, goals: [.init(name: "Car", monthly: 500)],
                                              everyday: [food: 400])
        XCTAssertEqual(budget.shortBy, 300)
        XCTAssertTrue(budget.lines.isEmpty)
    }
}

final class WholeBudgetPriorityTests: XCTestCase {
    func testTrimsExtrasBeforeEssentials() {
        let groceries = UUID(), shopping = UUID()
        // 500 left: groceries (400) keep their usual amount, shopping gets the remaining 100.
        let budget = SavingsCoach.wholeBudget(income: 2000, fixed: 1000, goals: [.init(name: "Car", monthly: 500)],
                                              everyday: [groceries: 400, shopping: 300], essentials: [groceries])
        XCTAssertEqual(budget.lines.first { $0.categoryID == groceries }?.cap, 400)
        XCTAssertEqual(budget.lines.first { $0.categoryID == shopping }?.cap, 100)
    }

    func testOtherGoalsCountTowardWhetherAPlanFits() {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let fun = UUID()
        let month = [
            Insights.Txn(date: now, amount: 1000, kind: .income, merchant: "Pay", categoryID: nil),
            Insights.Txn(date: now, amount: 500, kind: .expense, merchant: "Fun", categoryID: fun),
        ]
        let deadline = calendar.date(byAdding: .month, value: 5, to: now)!
        let alone = SavingsPlanner.make(target: 1000, deadline: deadline, history: [month], flexibleCategories: [fun], now: now, calendar: calendar)
        XCTAssertTrue(alone.cuts.isEmpty) // 500 free covers 200 a month
        let withOthers = SavingsPlanner.make(target: 1000, deadline: deadline, history: [month], flexibleCategories: [fun],
                                             committed: 400, now: now, calendar: calendar)
        XCTAssertEqual(withOthers.cuts.map(\.cut), [106]) // only 100 free once other goals take 400
    }
}

final class WholeBudgetEssentialsTests: XCTestCase {
    func testFlagsWhenEssentialsDontFit() {
        let groceries = UUID()
        let budget = SavingsCoach.wholeBudget(income: 2000, fixed: 1000, goals: [.init(name: "Car", monthly: 800)],
                                              everyday: [groceries: 400], essentials: [groceries])
        XCTAssertEqual(budget.spendable, 200)
        XCTAssertTrue(budget.essentialsDontFit)
    }
}

final class IncomeOverrideTests: XCTestCase {
    /// Take-home pay typed in by the user is used when no income has been recorded.
    func testEnteredIncomeIsUsed() {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let fun = UUID()
        let month = [Insights.Txn(date: now, amount: 500, kind: .expense, merchant: "Fun", categoryID: fun)]
        let deadline = calendar.date(byAdding: .month, value: 5, to: now)!
        let plan = SavingsPlanner.make(target: 1000, deadline: deadline, history: [month], flexibleCategories: [fun],
                                       income: 3000, now: now, calendar: calendar)
        XCTAssertEqual(plan.usualIncome, 3000)
        XCTAssertTrue(plan.hasIncome)
        XCTAssertTrue(plan.cuts.isEmpty) // 2,500 free covers 200 a month
    }
}

final class TypicalSplitTests: XCTestCase {
    func testSplitsByWeight() {
        let a = UUID(), b = UUID()
        let split = SavingsCoach.split(1000, weights: [a: 3, b: 1])
        XCTAssertEqual(split[a], 750)
        XCTAssertEqual(split[b], 250)
        XCTAssertTrue(SavingsCoach.split(0, weights: [a: 1]).isEmpty)
    }
}

final class SmallBudgetTests: XCTestCase {
    func testSmallAmountsKeepEveryCategory() {
        let ids = (0..<6).map { _ in UUID() }
        let everyday = Dictionary(uniqueKeysWithValues: ids.map { ($0, Decimal(10)) })
        let budget = SavingsCoach.wholeBudget(income: 1000, fixed: 0, goals: [.init(name: "Trip", monthly: 940)], everyday: everyday)
        XCTAssertEqual(budget.lines.count, 6) // $10 each, none rounded away
        XCTAssertEqual(budget.everydayTotal, 60)
    }
}

final class DailyScheduleTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d))! }

    /// $1,500 from 9 Dec for 1 Mar: 82 days, so $18.29 a day. December has 23 days left
    /// ($420.73), January 31 ($567.07) and February 28 (the rest).
    func testSplitsByDayThenByMonth() {
        let shares = GoalMath.schedule(1500, from: day(2026, 12, 9), to: day(2027, 3, 1), calendar: calendar)
        XCTAssertEqual(shares.map(\.days), [23, 31, 28])
        XCTAssertEqual(shares.map(\.amount), [421, 568, 511])
        XCTAssertEqual(shares.reduce(Decimal.zero) { $0 + $1.amount }, 1500)
    }

    func testADeadlineTomorrowIsOneDay() {
        let shares = GoalMath.schedule(100, from: day(2026, 12, 9), to: day(2026, 12, 10), calendar: calendar)
        XCTAssertEqual(shares.map(\.days), [1])
        XCTAssertEqual(shares.first?.amount, 100)
    }
}

final class SpareTests: XCTestCase {
    private let food = UUID(), groceries = UUID(), fun = UUID()

    /// $1,000 pay, $500 to the trip: $500 left. About 15% ($75) stays spare and the other $425
    /// is shared between the categories, so nothing sits unplanned.
    func testKeepsACushionAndSharesTheRest() {
        let budget = SavingsCoach.wholeBudget(income: 1000, fixed: 0, goals: [.init(name: "Japan", monthly: 500)],
                                              everyday: SavingsCoach.split(500, weights: [food: 18, groceries: 24, fun: 7]),
                                              keepSpare: true)
        XCTAssertEqual(budget.spendable, 500)
        XCTAssertLessThanOrEqual(budget.everydayTotal, 425)
        XCTAssertGreaterThan(budget.everydayTotal, 410)
        XCTAssertGreaterThanOrEqual(budget.spare, 75)
        XCTAssertLessThan(budget.spare, 90)
    }

    /// Usual spending well under what's free: the extra is shared out, but a category this plan
    /// is cutting back keeps its lower limit.
    func testSharesLeftoverButKeepsCuts() {
        let budget = SavingsCoach.wholeBudget(income: 3000, fixed: 1000, goals: [], everyday: [food: 200, fun: 100],
                                              targets: [fun: 60], keepSpare: true)
        XCTAssertEqual(budget.lines.first { $0.categoryID == fun }?.cap, 60)
        XCTAssertGreaterThan(budget.lines.first { $0.categoryID == food }?.cap ?? 0, 1500)
        XCTAssertEqual(budget.spare, 2000 - budget.everydayTotal)
    }

    /// A single $8 lunch must never become the month's food budget: with no full month of
    /// history, typical proportions give food a real share.
    func testTypicalSplitGivesFoodARealShare() {
        let split = SavingsCoach.split(425, weights: [food: 18, groceries: 24, fun: 7])
        XCTAssertGreaterThan(split[food] ?? 0, 150)
    }
}
