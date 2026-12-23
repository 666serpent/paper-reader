import Foundation

/// Core ML's CPU decoder can use more stack than an iOS cooperative thread
/// provides. Keep predictions on one reusable thread with an explicit 8 MB
/// stack, including calls made by Swift actors and streaming producers. Each
/// job chooses its quality of service, which Core ML's CPU work inherits.
final class SynthesisThread: @unchecked Sendable {
    private let condition = NSCondition()
    private var jobs: [() -> Void] = []
    private var thread: Thread!

    init() {
        thread = Thread { [self] in
            while true {
                condition.lock()
                while jobs.isEmpty { condition.wait() }
                let job = jobs.removeFirst()
                condition.unlock()
                autoreleasepool { job() }
            }
        }
        thread.name = "Still.KokoroSynthesis"
        thread.qualityOfService = .userInitiated
        thread.stackSize = 8 * 1024 * 1024
        thread.start()
    }

    func run<Value>(quality: QualityOfService = .userInitiated, _ operation: @escaping () throws -> Value) throws -> Value {
        // Public synthesis calls also reach the per-chunk entry point.
        if Thread.current === thread { return try operation() }

        let completion = NSCondition()
        var result: Result<Value, Error>?
        condition.lock()
        jobs.append {
            pthread_set_qos_class_self_np(quality == .utility ? QOS_CLASS_UTILITY : QOS_CLASS_USER_INITIATED, 0)
            let value = Result { try operation() }
            completion.lock()
            result = value
            completion.signal()
            completion.unlock()
        }
        condition.signal()
        condition.unlock()

        completion.lock()
        while result == nil { completion.wait() }
        let value = result!
        completion.unlock()
        return try value.get()
    }
}
