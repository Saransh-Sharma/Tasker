// check_background_refresh.py compiles this with the production adapter and test probe.
@MainActor
private final class FixtureDelegate {
    private let request = RefreshRequestProbe()

    func run(_ mode: String) async {
        #if REPRODUCE_ORIGINAL
        if mode == "original" {
            legacyRegister(nil, request) { [weak self] task in
                guard let refreshTask = task as? RefreshRequestProbe else { return }
                self?.handleOccurrenceRefresh(task: refreshTask)
            }
            try? await Task.sleep(for: .seconds(2))
            exit(2) // The original callback returned or never ran.
        }
        #endif

        let handler = BackgroundRefreshExecution.handler { execution in
            MainActor.preconditionIsolated()
            precondition(self.request.hasExpirationHandler)
            if mode == "expire" || mode == "race" {
                await withCheckedContinuation { continuation in
                    DispatchQueue.global(qos: .utility).async { [request = self.request] in
                        if mode == "race" {
                            DispatchQueue.concurrentPerform(iterations: 64) { index in
                                if index.isMultiple(of: 2) {
                                    request.expire()
                                } else {
                                    execution.finish(success: true)
                                }
                            }
                        } else {
                            request.expire()
                        }
                        continuation.resume()
                    }
                }
            }
            execution.finish(success: true)
            execution.finish(success: false)
            precondition(!execution.isRunning)
            self.done = true
        }
        legacyRegister(mode == "main" ? .main : nil, request) { @Sendable task in
            guard let task = task as? RefreshRequestProbe else { return }
            handler(task)
        }
        for _ in 0..<400 {
            if done { break }
            try? await Task.sleep(for: .milliseconds(5))
        }
        let results = request.results
        guard done, results.count == 1, mode == "race" || results == [mode != "expire"] else {
            print("FAIL", mode, results)
            exit(1)
        }
        print("PASS", mode, "completed once", results)
    }

    private var done = false

    #if REPRODUCE_ORIGINAL
    private func handleOccurrenceRefresh(task: RefreshRequestProbe) {
        task.setTaskCompleted(success: true)
    }
    #endif
}

@main struct Run {
    static func main() async {
        let delegate = FixtureDelegate()
        await delegate.run(CommandLine.arguments[1])
    }
}
