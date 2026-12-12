import XCTest
import SwiftData
@testable import MonBudget

final class MoneyTests: XCTestCase {
    func testParseFrenchAndAmericanFormats() {
        XCTAssertEqual(Money.parse("1 234,56"), Decimal(string: "1234.56"))
        XCTAssertEqual(Money.parse("1,234.56"), Decimal(string: "1234.56"))
        XCTAssertEqual(Money.parse("12,5"), Decimal(string: "12.5"))
        XCTAssertEqual(Money.parse("-80"), -80)
        XCTAssertEqual(Money.parse("1\u{202F}200,00 €"), 1200)
        XCTAssertNil(Money.parse(""))
        XCTAssertNil(Money.parse("abc"))
    }
}

@MainActor
final class BalanceTests: XCTestCase {
    private var container: ModelContainer!
    private var calendar: Calendar!

    override func setUp() async throws {
        container = try ModelContainer(
            for: BudgetEntry.self, Account.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d))!
    }

    private func insert(_ entry: BudgetEntry) -> BudgetEntry {
        container.mainContext.insert(entry)
        return entry
    }

    func testMonthlyOn31stDoesNotDrift() {
        let entry = insert(BudgetEntry(name: "Loyer", amount: 700, kind: .expense,
                                       frequency: .monthly, startDate: date(2027, 1, 31)))
        let dates = entry.occurrenceDates(after: date(2027, 1, 1), through: date(2027, 5, 31), calendar: calendar)
        let days = dates.map { calendar.component(.day, from: $0) }
        XCTAssertEqual(days, [31, 28, 31, 30, 31])
    }

    func testEndDateAndPause() {
        let entry = insert(BudgetEntry(name: "Crédit", amount: 100, kind: .expense, frequency: .monthly,
                                       startDate: date(2027, 1, 5), endDate: date(2027, 3, 5)))
        XCTAssertEqual(entry.occurrenceDates(after: date(2026, 12, 31), through: date(2027, 12, 31), calendar: calendar).count, 3)
        entry.isActive = false
        XCTAssertTrue(entry.occurrenceDates(after: date(2026, 12, 31), through: date(2027, 12, 31), calendar: calendar).isEmpty)
    }

    func testBalanceExcludesReferenceDayAndIncludesTarget() {
        let salary = insert(BudgetEntry(name: "Salaire", amount: 2000, kind: .income,
                                        frequency: .monthly, startDate: date(2027, 1, 28)))
        let rent = insert(BudgetEntry(name: "Loyer", amount: 700, kind: .expense,
                                      frequency: .monthly, startDate: date(2027, 1, 5)))
        let engine = BalanceEngine(startingBalance: 1000, referenceDate: date(2027, 2, 5),
                                   entries: [salary, rent], calendar: calendar)

        // Le loyer du 5 février est déjà inclus dans le solde de départ.
        XCTAssertEqual(engine.balance(on: date(2027, 2, 5)), 1000)
        XCTAssertEqual(engine.balance(on: date(2027, 2, 27)), 1000)
        XCTAssertEqual(engine.balance(on: date(2027, 2, 28)), 3000)
        XCTAssertEqual(engine.balance(on: date(2027, 3, 5)), 2300)
        // Dans le passé : on retire ce qui s'est passé depuis.
        XCTAssertEqual(engine.balance(on: date(2027, 1, 27)), 1000 - 2000 + 700)
    }

    func testProjectionMatchesBalance() {
        let phone = insert(BudgetEntry(name: "Téléphone", amount: 20, kind: .expense,
                                       frequency: .weekly, startDate: date(2027, 1, 1)))
        let engine = BalanceEngine(startingBalance: 500, referenceDate: date(2027, 1, 1),
                                   entries: [phone], calendar: calendar)
        let points = engine.projection(from: date(2027, 1, 1), days: 30)
        XCTAssertEqual(points.count, 31)
        for point in points {
            XCTAssertEqual(point.balance, engine.balance(on: point.date))
        }
        XCTAssertEqual(points.last?.balance, 500 - 4 * 20)
    }

    func testMonthSummaryRemainingBudget() {
        let salary = insert(BudgetEntry(name: "Salaire", amount: 2500, kind: .income,
                                        frequency: .monthly, startDate: date(2027, 1, 28)))
        let rent = insert(BudgetEntry(name: "Loyer", amount: 800, kind: .expense, frequency: .monthly,
                                      startDate: date(2027, 1, 5), category: "Logement"))
        let edf = insert(BudgetEntry(name: "EDF", amount: 90, kind: .expense, frequency: .monthly,
                                     startDate: date(2027, 1, 12), category: "Énergie"))
        let insurance = insert(BudgetEntry(name: "Assurance", amount: 300, kind: .expense,
                                           frequency: .yearly, startDate: date(2027, 3, 15), category: "Logement"))
        // Le solde de départ et sa date n'influencent pas le budget du mois.
        let engine = BalanceEngine(startingBalance: 42, referenceDate: date(2027, 3, 20),
                                   entries: [salary, rent, edf, insurance], calendar: calendar)

        let march = engine.monthSummary(containing: date(2027, 3, 17))
        XCTAssertEqual(march.month, date(2027, 3, 1))
        XCTAssertEqual(march.daysInMonth, 31)
        XCTAssertEqual(march.income, 2500)
        XCTAssertEqual(march.expenses, 1190)
        XCTAssertEqual(march.remaining, 1310)
        XCTAssertEqual(march.expensesByCategory.first?.category, "Logement")
        XCTAssertEqual(march.expensesByCategory.first?.total, 1100)

        let april = engine.monthSummary(containing: date(2027, 4, 2))
        XCTAssertEqual(april.remaining, 2500 - 890)
        XCTAssertEqual(april.daysInMonth, 30)

        XCTAssertEqual(engine.monthSummaries(around: date(2027, 3, 17), before: 2, after: 12).count, 15)
    }

    func testClearingAndLeftToSpend() {
        let salary = insert(BudgetEntry(name: "Salaire", amount: 2000, kind: .income,
                                        frequency: .monthly, startDate: date(2027, 1, 28)))
        let rent = insert(BudgetEntry(name: "Loyer", amount: 700, kind: .expense,
                                      frequency: .monthly, startDate: date(2027, 1, 5)))
        // Solde saisi le 1er février : 300 €.
        var engine = BalanceEngine(startingBalance: 300, referenceDate: date(2027, 2, 1),
                                   entries: [salary, rent], calendar: calendar)
        let end = date(2027, 3, 1)
        XCTAssertEqual(engine.checklist(through: end).count, 2)          // loyer 5/02, salaire 28/02
        XCTAssertEqual(engine.leftToSpend(through: end), 300 - 700 + 2000)

        // Projection depuis le 10/02 : le loyer non pointé est en retard, compté dès le 1er point.
        let points = engine.pendingProjection(from: date(2027, 2, 10), through: end)
        XCTAssertEqual(points.first?.balance, 300 - 700)
        XCTAssertEqual(points.last?.balance, 300 - 700 + 2000)

        // Pointage du loyer : il passe dans le solde (comme le fait l'écran).
        rent.setCleared(true, on: date(2027, 2, 5), calendar: calendar)
        XCTAssertTrue(rent.isCleared(on: date(2027, 2, 5), calendar: calendar))
        engine = BalanceEngine(startingBalance: 300 - 700, referenceDate: date(2027, 2, 1),
                               entries: [salary, rent], calendar: calendar)
        XCTAssertEqual(engine.leftToSpend(through: end), 300 - 700 + 2000)
        XCTAssertEqual(engine.checklist(through: end).filter(\.isCleared).count, 1)

        rent.setCleared(false, on: date(2027, 2, 5), calendar: calendar)
        XCTAssertFalse(rent.isCleared(on: date(2027, 2, 5), calendar: calendar))
    }

    func testLoanRemainingAmount() {
        let loan = insert(BudgetEntry(name: "Prêt auto", amount: 250, kind: .expense, frequency: .monthly,
                                      startDate: date(2026, 1, 10), endDate: date(2027, 12, 10)))
        loan.isLoan = true
        // 24 mensualités (janv. 2026 → déc. 2027). Au 15 mars 2027 : 15 payées, 9 restantes.
        let status = loan.loanStatus(today: date(2027, 3, 15), calendar: calendar)
        XCTAssertEqual(status?.totalPayments, 24)
        XCTAssertEqual(status?.remainingPayments, 9)
        XCTAssertEqual(status?.remainingAmount, 2250)
        XCTAssertEqual(status?.paidAmount, 3750)
        XCTAssertEqual(status?.nextDate, date(2027, 4, 10))

        // Le jour d'une mensualité : comptée tant qu'elle n'est pas pointée.
        XCTAssertEqual(loan.loanStatus(today: date(2027, 4, 10), calendar: calendar)?.remainingPayments, 9)
        loan.setCleared(true, on: date(2027, 4, 10), calendar: calendar)
        XCTAssertEqual(loan.loanStatus(today: date(2027, 4, 10), calendar: calendar)?.remainingPayments, 8)

        XCTAssertEqual(loan.loanStatus(today: date(2028, 1, 1), calendar: calendar)?.isFinished, true)
        loan.endDate = nil
        XCTAssertNil(loan.loanStatus(today: date(2027, 3, 15), calendar: calendar))
    }

    func testClearedOnRemembersWhenChecked() {
        let rent = insert(BudgetEntry(name: "Loyer", amount: 700, kind: .expense,
                                      frequency: .monthly, startDate: date(2027, 1, 5)))
        XCTAssertNil(rent.clearedOn(date(2027, 2, 5), calendar: calendar))
        // Échéance du 5 février cochée en retard, le 9.
        rent.setCleared(true, on: date(2027, 2, 5), at: date(2027, 2, 9), calendar: calendar)
        rent.setCleared(true, on: date(2027, 3, 5), at: date(2027, 3, 5), calendar: calendar)
        XCTAssertEqual(rent.clearedOn(date(2027, 2, 5), calendar: calendar), date(2027, 2, 9))
        XCTAssertEqual(rent.clearedOn(date(2027, 3, 5), calendar: calendar), date(2027, 3, 5))
        rent.setCleared(false, on: date(2027, 2, 5), calendar: calendar)
        XCTAssertNil(rent.clearedOn(date(2027, 2, 5), calendar: calendar))
        XCTAssertEqual(rent.clearedOn(date(2027, 3, 5), calendar: calendar), date(2027, 3, 5))

        // Le moteur transmet le jour du pointage ; une échéance non cochée reste à venir.
        let engine = BalanceEngine(startingBalance: 0, referenceDate: date(2027, 1, 31),
                                   entries: [rent], calendar: calendar)
        let list = engine.checklist(through: date(2027, 4, 30))
        XCTAssertEqual(list.map(\.isCleared), [false, true, false])
        XCTAssertEqual(list[1].clearedOn, date(2027, 3, 5))
    }

    func testOnceEntry() {
        let gift = insert(BudgetEntry(name: "Cadeau", amount: 50, kind: .expense,
                                      frequency: .once, startDate: date(2027, 6, 10)))
        let engine = BalanceEngine(startingBalance: 0, referenceDate: date(2027, 6, 1),
                                   entries: [gift], calendar: calendar)
        XCTAssertEqual(engine.balance(on: date(2027, 6, 9)), 0)
        XCTAssertEqual(engine.balance(on: date(2027, 12, 31)), -50)
    }

    // MARK: - Plusieurs comptes

    private func insertAccount(_ name: String, _ balance: Decimal, since start: Date, index: Int) -> Account {
        let account = Account(name: name, balance: balance, trackingStart: start, sortIndex: index)
        container.mainContext.insert(account)
        return account
    }

    func testTwoAccountsSeparateAndCombined() {
        let main = insertAccount("Caisse d'Épargne", 1000, since: date(2027, 2, 1), index: 0)
        let other = insertAccount("Banque 2", 200, since: date(2027, 2, 1), index: 1)
        let rent = insert(BudgetEntry(name: "Loyer", amount: 700, kind: .expense,
                                      frequency: .monthly, startDate: date(2027, 1, 5)))
        let phone = insert(BudgetEntry(name: "Téléphone", amount: 20, kind: .expense,
                                       frequency: .monthly, startDate: date(2027, 1, 10)))
        rent.account = main
        phone.account = other
        // Sans compte : rattachée au premier compte.
        let gift = insert(BudgetEntry(name: "Cadeau", amount: 50, kind: .expense,
                                      frequency: .once, startDate: date(2027, 2, 20)))
        let accounts = [main, other]
        XCTAssertTrue(gift.owner(in: accounts) === main)

        let end = date(2027, 2, 28)
        let all = Ledger.make(accounts: accounts, entries: [rent, phone, gift], calendar: calendar)
        XCTAssertEqual(all.balance, 1200)
        XCTAssertEqual(all.leftToSpend(through: end), 1200 - 700 - 20 - 50)
        XCTAssertEqual(all.parts.count, 2)
        XCTAssertEqual(all.parts[0].engine.leftToSpend(through: end), 1000 - 700 - 50)
        XCTAssertEqual(all.parts[1].engine.leftToSpend(through: end), 200 - 20)
        XCTAssertEqual(all.checklist(through: end).map(\.accountName), ["Caisse d'Épargne", "Banque 2", "Caisse d'Épargne"])
        XCTAssertEqual(all.pendingProjection(from: date(2027, 2, 1), through: end).last?.balance, 1200 - 770)
        XCTAssertEqual(all.monthSummary(containing: date(2027, 2, 15)).expenses, 770)

        let onlyOther = Ledger.make(accounts: accounts, entries: [rent, phone, gift], scope: other, calendar: calendar)
        XCTAssertEqual(onlyOther.balance, 200)
        XCTAssertEqual(onlyOther.checklist(through: end).map(\.name), ["Téléphone"])
    }

    func testSavingsCountInTotalOnly() {
        let main = insertAccount("Courant", 300, since: date(2027, 2, 1), index: 0)
        let livret = insertAccount("Livret A", 5000, since: date(2027, 2, 1), index: 1)
        livret.isSavings = true
        let rent = insert(BudgetEntry(name: "Loyer", amount: 700, kind: .expense,
                                      frequency: .monthly, startDate: date(2027, 1, 5)))
        let accounts = [main, livret]
        XCTAssertEqual(accounts.totalBalance, 5300)
        XCTAssertEqual(accounts.current.map(\.name), ["Courant"])
        let ledger = Ledger.make(accounts: accounts, entries: [rent], calendar: calendar)
        XCTAssertEqual(ledger.parts.count, 1)          // l'épargne n'entre pas dans le reste à dépenser
        XCTAssertEqual(ledger.leftToSpend(through: date(2027, 2, 28)), 300 - 700)
    }

    func testOverdraftWarningDate() {
        let main = insertAccount("Courant", 500, since: date(2027, 2, 1), index: 0)
        let other = insertAccount("Banque 2", 100, since: date(2027, 2, 1), index: 1)
        let rent = insert(BudgetEntry(name: "Loyer", amount: 700, kind: .expense,
                                      frequency: .monthly, startDate: date(2027, 1, 15)))
        rent.account = main
        let ledger = Ledger.make(accounts: [main, other], entries: [rent], calendar: calendar)
        let warnings = ledger.overdraftWarnings(from: date(2027, 2, 3), through: date(2027, 5, 3))
        XCTAssertEqual(warnings.count, 1)
        XCTAssertEqual(warnings.first?.accountName, "Courant")
        XCTAssertEqual(warnings.first?.date, date(2027, 2, 15))
        XCTAssertEqual(warnings.first?.balance, -200)
        XCTAssertEqual(warnings.first?.isAlreadyNegative, false)
    }

    func testWeeklySummary() {
        let main = insertAccount("Courant", 1000, since: date(2027, 2, 1), index: 0)
        let rent = insert(BudgetEntry(name: "Loyer", amount: 700, kind: .expense,
                                      frequency: .monthly, startDate: date(2027, 1, 2)))
        let salary = insert(BudgetEntry(name: "Salaire", amount: 2000, kind: .income,
                                        frequency: .monthly, startDate: date(2027, 1, 12)))
        let ledger = Ledger.make(accounts: [main], entries: [rent, salary], calendar: calendar)
        // Mercredi 10 février 2027 : le loyer du 2 février n'est pas coché → première semaine.
        let weeks = ledger.weeks(from: date(2027, 2, 10), count: 3)
        XCTAssertEqual(weeks.count, 3)
        XCTAssertEqual(weeks[0].occurrences.map(\.name), ["Loyer", "Salaire"])   // retard + 12/02
        XCTAssertEqual(weeks[0].balances.first?.balance, 1000 - 700 + 2000)
        XCTAssertTrue(weeks[1].occurrences.isEmpty)
        XCTAssertEqual(weeks[1].balances.first?.balance, 2300)
        XCTAssertEqual(calendar.dateComponents([.day], from: weeks[0].start, to: weeks[1].start).day, 7)
    }

    func testOverdueStaysUntilChecked() {
        let account = insertAccount("Compte", 500, since: date(2027, 2, 1), index: 0)
        let rent = insert(BudgetEntry(name: "Loyer", amount: 700, kind: .expense,
                                      frequency: .monthly, startDate: date(2027, 1, 5)))
        // Le solde est corrigé à la main bien après la date du loyer : le loyer reste à pointer.
        account.balance = 900
        let ledger = Ledger.make(accounts: [account], entries: [rent], calendar: calendar)
        let list = ledger.checklist(through: date(2027, 3, 1))
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list.first?.date, date(2027, 2, 5))
        XCTAssertFalse(list.first?.isCleared ?? true)
    }

    func testSortEntries() {
        let rent = insert(BudgetEntry(name: "Loyer", amount: 700, kind: .expense,
                                      frequency: .monthly, startDate: date(2027, 1, 5)))
        let loan = insert(BudgetEntry(name: "Auto", amount: 250, kind: .expense, frequency: .monthly,
                                      startDate: date(2027, 1, 20), endDate: date(2027, 6, 20)))
        let netflix = insert(BudgetEntry(name: "netflix", amount: 15, kind: .expense,
                                         frequency: .monthly, startDate: date(2027, 1, 12), category: "Abonnements"))
        let entries = [rent, loan, netflix]
        let today = date(2027, 3, 8)

        XCTAssertEqual(EntrySort.name.sorted(entries, ascending: true, today: today, calendar: calendar).map(\.name),
                       ["Auto", "Loyer", "netflix"])
        XCTAssertEqual(EntrySort.amount.sorted(entries, ascending: false, today: today, calendar: calendar).map(\.name),
                       ["Loyer", "Auto", "netflix"])
        XCTAssertEqual(EntrySort.nextDate.sorted(entries, ascending: true, today: today, calendar: calendar).map(\.name),
                       ["netflix", "Auto", "Loyer"])   // 12/03, 20/03, 05/04
        // Restant : seul le crédit en a un (4 × 250 € au 8 mars), les autres vont à la fin.
        XCTAssertEqual(EntrySort.remaining.sorted(entries, ascending: true, today: today, calendar: calendar).first?.name, "Auto")
        XCTAssertEqual(loan.installmentStatus(today: today, calendar: calendar)?.remainingAmount, 1000)
        XCTAssertNil(rent.installmentStatus(today: today, calendar: calendar))
        XCTAssertEqual(EntrySort.category.sorted(entries, ascending: true, today: today, calendar: calendar).first?.name, "netflix")
    }
}
