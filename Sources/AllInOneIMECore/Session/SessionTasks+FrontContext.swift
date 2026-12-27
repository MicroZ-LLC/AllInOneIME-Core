import Foundation

extension SessionTasks {
    public struct Request: Sendable {
        public var input: String
        public var escapedLayers: [NSRange]
        public var command: Command?
        public var plan: CommandPlan?
        public var fresh: Bool
        public var replyPage: String
        public var replyPageEscapedLayers: [NSRange]
        public var replyContext: ReplyContext?
        public var conversation: QuestionConversation?
        public var yourName: String

        public init(
            input: String, escapedLayers: [NSRange] = [], command: Command? = nil, plan: CommandPlan? = nil,
            fresh: Bool = false, replyPage: String = "", replyPageEscapedLayers: [NSRange] = [],
            replyContext: ReplyContext? = nil, conversation: QuestionConversation? = nil, yourName: String = ""
        ) {
            self.input = input
            self.escapedLayers = escapedLayers
            self.command = command
            self.plan = plan
            self.fresh = fresh
            self.replyPage = replyPage
            self.replyPageEscapedLayers = replyPageEscapedLayers
            self.replyContext = replyContext
            self.conversation = conversation
            self.yourName = yourName
        }
    }

    static func replyPlanPrompt(
        context: ReplyContext, intent: String, replyPage: String,
        replyPageEscapedLayers: [NSRange]
    ) -> PromptText {
        Prompt.replyMessageWithLayers(context.withIntent(intent))
            .appending(PromptText(replyPage, escapedLayers: replyPageEscapedLayers))
    }

    public func readPage(_ read: @escaping @Sendable () -> PageContext?) -> TaskID {
        start(nil) { post in post(.page(await Self.offThePool(read))) }
    }

    public func readFront(_ read: @escaping @Sendable () throws -> FrontContext?, id: Int, focus: Int = 0) {
        let started = Date()
        start(nil) { post in
            do {
                let outcome = try await ScreenText.firstOf(seconds: FrontContext.timeout) {
                    await Self.offThePool { () -> Result<FrontContext?, FrontContextRefusal> in
                        do {
                            return .success(try read())
                        } catch let refusal as FrontContextRefusal {
                            return .failure(refusal)
                        } catch {
                            return .failure(.privateField)
                        }
                    }
                }
                let seconds = String(format: "%.2f", Date().timeIntervalSince(started))
                switch outcome {
                case let .success(context):
                    let length = context?.text(limit: .max).count ?? 0
                    Self.log.notice("front context \(id): \(context?.kind ?? "nothing readable"), \(length) chars in \(seconds)s")
                    post(.front(.read(context), request: id, focus: focus))
                case let .failure(refusal):
                    Self.log.notice("front context \(id): refused in \(seconds)s")
                    post(.front(.refused(refusal), request: id, focus: focus))
                }
            } catch {
                Self.log.notice("front context \(id): not read in time")
                post(.front(.timedOut, request: id, focus: focus))
            }
        }
    }

    public func frontPause(_ id: Int, after seconds: TimeInterval) {
        start(nil) { post in
            try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
            post(.frontPaused(request: id))
        }
    }
    public func recognize(_ image: Data, id: Int, languages: [String], with recognizer: any TextRecognizer) {
        let started = Date()
        start(nil) { post in
            do {
                let (text, small) = try await ScreenText.recognizeWithImage(image, with: recognizer, languages: languages)
                Self.log.notice(
                    "screenshot \(id): \(text?.lineCount ?? 0) lines read in \(String(format: "%.2f", Date().timeIntervalSince(started)))s")
                post(.recognized(text, image: small, request: id))
            } catch {
                Self.log.notice("screenshot \(id): not read (\(String(describing: type(of: error))))")
                post(.recognitionFailed(error, request: id))
            }
        }
    }

    static func offThePool<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: work()) }
        }
    }
}
