import Foundation

extension NSNumber {
    var isBoolean: Bool {
        self === NSNumber(value: true) || self === NSNumber(value: false)
    }
}
