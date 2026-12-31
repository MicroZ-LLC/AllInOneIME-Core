import Foundation

extension PinyinScheme {
    var packData: [String] {
        switch self {
        case .zhuyin: return Self.zhuyinData
        case .wubi: return Self.wubiData
        case .quick: return Self.quickData
        default: return []
        }
    }

    var packDataItTypesBestWith: [String] { self == .quick ? packData + ["essay.txt"] : packData }

    private var compiledFiles: [String] {
        guard !isPinyin else { return [] }
        let dictionary = self == .zhuyin ? "terra_pinyin" : rawValue
        return ["\(schema).schema.yaml", "\(schema).prism.bin", "\(dictionary).table.bin", "\(dictionary).reverse.bin"]
    }

    func typesFromCompiledFiles(in rimeUserFolder: URL) -> Bool {
        let build = rimeUserFolder.appendingPathComponent("build", isDirectory: true)
        return !compiledFiles.isEmpty
            && compiledFiles.allSatisfy { FileManager.default.fileExists(atPath: build.appendingPathComponent($0).path) }
    }
}
