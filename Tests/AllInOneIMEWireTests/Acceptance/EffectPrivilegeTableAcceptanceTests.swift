@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

struct EffectPrivilegeTableAcceptanceTests {

    @Test func theTableHasFiftyThreeCases() {
        #expect(EffectCase.allCases.count == 53)
        #expect(EffectTable.rows.count == 60)
    }

    @Test func everyCaseHasARow() {
        let named = Set(EffectTable.rows.map { EffectCase($0.effect) })
        let missing = EffectCase.allCases.filter { !named.contains($0) }
        #expect(missing.isEmpty, "cases with no row: \(missing.map(\.rawValue))")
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

    @Test(arguments: EffectTable.rows)
    func aRefusedRequestIsHandedBack(_ row: EffectRow) {
        #expect(row.privileged == (row.refused != .never), "\(row.label)")
        #expect(row.privileged == (row.check != .none), "\(row.label)")
        if row.privileged, let id = row.id, EffectCase(row.effect) != .report {
            #expect(row.refused.handsBack == id, "\(row.label)")
        }
    }

    @Test(arguments: EffectTable.rows)
    func privilegeIsAsTheTableSays(_ row: EffectRow) {
        #expect(ComposerSession.isPrivileged(row.effect) == row.privileged)
    }

    @Test(arguments: EffectTable.rows)
    func takingTheForegroundIsAsTheTableSays(_ row: EffectRow) {
        #expect(ComposerSession.takesForeground(row.effect) == row.foreground)
    }
}
