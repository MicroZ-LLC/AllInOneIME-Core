import Foundation

struct ClipboardHistoryField {
    enum Row: Equatable {
        var isImage: Bool {
            switch self {
            case .image, .keptImage: return true
            case .text, .permission: return false
            }
        }

        case text(String, copiedAt: Date?)
        case image
        case keptImage(ClipboardHistoryImage, copiedAt: Date)
        case permission
    }

    var reads = 0
    var reading: (id: Int, command: Bool)?
    var rows: [Row] = []
    var all: [Row] = []
    var chosen = 0
    var anchor: Int?
    var top = 0
    var filter = ""
    var keys: [ClipboardFilter.Key?]?
    var index: ClipboardFilter.Index?
    var found = ""
    var putOnFound = false
    var held: [(event: KeyEvent, context: FieldContext)] = []
    var shown = false
    var command = false
    var first = false
    var passesPasteKey = false
    var clean = false
    var cleanSaid: String?
    var widthSetBy: (rows: [Row], clean: Bool)?
    var cleaned: [String: PasteCleaning.Cleaned?] = [:]
}
