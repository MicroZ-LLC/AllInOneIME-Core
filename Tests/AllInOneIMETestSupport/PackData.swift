import Foundation
import AllInOneIMECore

public enum PackData {
    public static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("LanguagePacks")
    public static let hangul = try! HangulTables.load(from: folder.appendingPathComponent("ko-hangul"))
    public static let hindi = try! HindiTables.load(from: folder.appendingPathComponent("hi-phonetic"))
}
