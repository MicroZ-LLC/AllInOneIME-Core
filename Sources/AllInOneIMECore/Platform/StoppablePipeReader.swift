import Foundation
#if os(Windows)
import WinSDK
#endif

final class StoppablePipeReader: @unchecked Sendable {
    #if os(Windows)
    private static let pollInterval = DispatchTimeInterval.milliseconds(10)
    private let source: any DispatchSourceTimer
    #else
    private let source: any DispatchSourceRead
    #endif

    init(_ handle: FileHandle, read: @escaping @Sendable (Data) -> Void, ended: @escaping @Sendable () -> Void) {
        let queue = DispatchQueue(label: "com.allinoneime.pipe-reader")
        #if os(Windows)
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now(), repeating: Self.pollInterval, leeway: .milliseconds(5))
        source.setEventHandler {
            while !source.isCancelled {
                guard let waiting = Self.bytesWaiting(in: handle) else { return source.cancel() }
                guard waiting > 0 else { return }
                guard let chunk = try? handle.read(upToCount: waiting), !chunk.isEmpty else { return source.cancel() }
                read(chunk)
            }
        }
        #else
        let source = DispatchSource.makeReadSource(fileDescriptor: handle.fileDescriptor, queue: queue)
        source.setEventHandler {
            repeat {
                let chunk = handle.availableData
                if chunk.isEmpty { return source.cancel() }
                read(chunk)
            } while !source.isCancelled && handle.hasMoreToRead
        }
        #endif
        source.setCancelHandler {
            try? handle.close()
            ended()
        }
        self.source = source
        source.resume()
    }

    func stop() { source.cancel() }

    #if os(Windows)
    private static func bytesWaiting(in handle: FileHandle) -> Int? {
        var waiting: DWORD = 0
        guard PeekNamedPipe(handle._handle, nil, 0, nil, &waiting, nil) else { return nil }
        return Int(waiting)
    }
    #endif
}
