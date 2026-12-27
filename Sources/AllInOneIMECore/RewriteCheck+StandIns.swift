import Foundation

extension RewriteCheck {
    static func unkept(_ values: [RewriteValue], by others: [RewriteValue]) -> [RewriteValue] {
        let claimed = claimedNumbers(of: others, by: values)
        return values.filter { value in
            !others.indices.contains { value.isKept(by: others[$0]) && !(value.isMoment && claimed.contains($0)) }
        }
    }

    private static func claimedNumbers(of others: [RewriteValue], by values: [RewriteValue]) -> Set<Int> {
        var claimed: Set<Int> = [], open = values.filter(\.isNumber)
        let passes: [(RewriteValue, RewriteValue) -> Bool] = [{ $0.meaning == $1.meaning }, { $0.isKept(by: $1) }]
        for matches in passes {
            open = open.filter { number in
                guard
                    let index = others.indices.first(where: {
                        others[$0].isNumber && !claimed.contains($0) && matches(number, others[$0])
                    })
                else { return true }
                claimed.insert(index)
                return false
            }
        }
        return claimed
    }
}

extension RewriteValue {
    var isNumber: Bool {
        if case .number = meaning { return true }
        return false
    }

    var isMoment: Bool {
        switch meaning {
        case .time, .date: return true
        default: return false
        }
    }
}
