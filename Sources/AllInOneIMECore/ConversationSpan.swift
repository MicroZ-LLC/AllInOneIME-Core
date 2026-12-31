import Foundation

enum ConversationSpan {
    static let leastMessages = 10
    static let longPause = 60
    static let longestGivenUp = 200

    static func latest(_ messages: [String], limit: Int) -> String {
        let all = messages.joined(separator: "\n")
        guard all.count > limit else { return all }
        let fitting = fittingSuffix(of: messages, limit: limit)
        guard !fitting.isEmpty else { return messages.last.map { ReplyContext.lastLines($0, limit: limit) } ?? "" }
        return underItsDate(from: startAfterPause(in: fitting), of: messages, limit: limit).joined(separator: "\n")
    }

    private static func underItsDate(from first: Int, of messages: [String], limit: Int) -> [String] {
        guard var day = messages[...first].lastIndex(where: MessageDates.tellsADay) else { return Array(messages[first...]) }
        var start = first
        var length = messages[start...].reduce(-1) { $0 + $1.count + 1 }
        while day < start, MessageDates.isDateLine(messages[day]) {
            if messages[day].count + 1 + length <= limit { return [messages[day]] + messages[start...] }
            guard start + 1 < messages.endIndex, messages[start].count <= longestGivenUp else { return Array(messages[first...]) }
            length -= messages[start].count + 1
            start += 1
            if MessageDates.tellsADay(messages[start]) { day = start }
        }
        return Array(messages[start...])
    }

    private static func fittingSuffix(of messages: [String], limit: Int) -> ArraySlice<String> {
        var start = messages.endIndex
        var total = 0
        while start > messages.startIndex {
            let added = messages[start - 1].count + (start == messages.endIndex ? 0 : 1)
            if total + added > limit { break }
            total += added
            start -= 1
        }
        return messages[start...]
    }

    private static func startAfterPause(in part: ArraySlice<String>) -> Int {
        let messages = TimedMessage.all(in: part)
        guard messages.count > leastMessages else { return part.startIndex }
        for index in 1...(messages.count - leastMessages) {
            guard let earlier = messages[index - 1].time, let later = messages[index].time,
                let pause = earlier.pause(until: later), pause >= longPause
            else { continue }
            return messages[index].start
        }
        return part.startIndex
    }
}

private struct TimedMessage {
    let start: Int
    let time: MessageTime?

    static func all(in part: ArraySlice<String>) -> [TimedMessage] {
        var clock = StampedClock()
        var messages: [TimedMessage] = []
        for index in part.indices {
            let entry = part[index]
            if MessageDates.isTime(entry), !MessageDates.isMessageLikeATime(entry) {
                clock.readStamp(entry, at: index)
            } else {
                messages.append(clock.readMessage(entry, at: index))
            }
        }
        return messages
    }
}

private struct StampedClock {
    private var day: MessageTime.Day?
    private var stampTime: MessageTime?
    private var stampStart: Int?

    mutating func readStamp(_ stamp: String, at index: Int) {
        stampStart = stampStart ?? index
        if let time = MessageTime(stamp) {
            stampTime = dated(time)
        } else if MessageTime.day(of: stamp) != .unstated {
            day = MessageTime.day(of: stamp)
        }
    }

    mutating func readMessage(_ message: String, at index: Int) -> TimedMessage {
        let start = stampStart ?? index
        let time = ownOrStampTime(of: message)
        stampTime = nil
        stampStart = nil
        return TimedMessage(start: start, time: time)
    }

    private mutating func ownOrStampTime(of message: String) -> MessageTime? {
        let firstLine = String(message.prefix { !$0.isNewline })
        guard let text = MessageDates.time(of: firstLine) else { return stampTime }
        if let time = MessageTime(text) { return dated(time) }
        if MessageTime.day(of: text) != .unstated { day = nil }
        return nil
    }

    private mutating func dated(_ time: MessageTime) -> MessageTime {
        guard time.day == .unstated else {
            day = nil
            return time
        }
        var time = time
        time.day = day ?? .unstated
        return time
    }
}
