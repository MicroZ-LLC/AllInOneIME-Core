import Foundation

extension SessionTasks {
    public func autocomplete(_ context: Autocomplete.Context, app: String?, id: Int, converter: Converter) {
        start(.autocomplete) { post in
            do {
                let answer = try await converter.autocomplete(context, app: app)
                post(.suggested(.answered(.success(answer), request: id)))
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                post(.suggested(.answered(.failure(error), request: id)))
            }
        }
    }
}
