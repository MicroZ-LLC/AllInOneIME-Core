import Foundation

final class StoppablePipeReader: @unchecked Sendable {
    private let source: any DispatchSourceRead

    init(_ handle: FileHandle, read: @escaping @Sendable (Data) -> Void, ended: @escaping @Sendable () -> Void) {
        let source = DispatchSource.makeReadSource(fileDescriptor: handle.fileDescriptor,
                                                   queue: DispatchQueue(label: "com.allinoneime.pipe-reader"))
        source.setEventHandler {
            repeat {
                let chunk = handle.availableData
                if chunk.isEmpty { return source.cancel() }
                read(chunk)
            } while !source.isCancelled && handle.hasMoreToRead
        }
        source.setCancelHandler {
            try? handle.close()
            ended()
        }
        self.source = source
        source.resume()
    }

    func stop() { source.cancel() }
}
