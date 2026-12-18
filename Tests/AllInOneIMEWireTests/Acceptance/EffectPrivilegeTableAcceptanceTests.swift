@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

// MARK: - The table's checks

/// The effect table (`EffectPrivilegeTable.swift`) itself: every case has its rows, its columns agree with each other,
/// and the production code's classification (`isPrivileged`, `takesForeground`) is the table's.
struct EffectPrivilegeTableAcceptanceTests {
    // MARK: Completeness

    @Test func theTableHasFiftyThreeCases() {
        #expect(EffectCase.allCases.count == 53)
        #expect(EffectTable.rows.count == 60)
    }

    @Test func everyCaseHasARow() {
        let named = Set(EffectTable.rows.map { EffectCase($0.effect) })
        let missing = EffectCase.allCases.filter { !named.contains($0) }
        #expect(missing.isEmpty, "cases with no row: \(missing.map(\.rawValue))")
        // Only the cases whose payload decides something have more than one row.
        let repeated = Dictionary(grouping: EffectTable.rows, by: { EffectCase($0.effect) }).filter { $0.value.count > 1 }.keys
        #expect(Set(repeated) == [.startRefine, .report])
    }

    @Test func rowsAreNamedForTheirEffect() {
        for row in EffectTable.rows {
            #expect(EffectCase(row.effect).rawValue == String(String(describing: row.effect).prefix { $0 != "(" }), "\(row.label)")
        }
    }

    @Test(arguments: EffectTable.rows)
    func theIdColumnIsTheEffectsOwn(_ row: EffectRow) {
        #expect(row.id == carriedID(row.effect))
    }

    /// The rule #303 broke: a privileged effect that carries a request id must hand it back when refused, else the
    /// request stays pending. The one exception is pinned in its row.
    @Test(arguments: EffectTable.rows)
    func aRefusedRequestIsHandedBack(_ row: EffectRow) {
        #expect(row.privileged == (row.refused != .never), "\(row.label)")
        #expect(row.privileged == (row.check != .none), "\(row.label)")
        if row.privileged, let id = row.id, EffectCase(row.effect) != .report {
            #expect(row.refused.handsBack == id, "\(row.label)")
        }
    }

    // MARK: The production code against the table

    @Test(arguments: EffectTable.rows)
    func privilegeIsAsTheTableSays(_ row: EffectRow) {
        #expect(ComposerSession.isPrivileged(row.effect) == row.privileged)
    }

    @Test(arguments: EffectTable.rows)
    func takingTheForegroundIsAsTheTableSays(_ row: EffectRow) {
        #expect(ComposerSession.takesForeground(row.effect) == row.foreground)
    }
}
