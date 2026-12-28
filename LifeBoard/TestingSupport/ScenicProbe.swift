#if DEBUG
import UIKit
import os

/// Observe the existing main loop only in opted-in measurements. A pulse is
/// scoped to synchronous driver fan-out. Layout-triggered frames have no pulse.
@MainActor
enum ScenicPulse {
    struct Stamp: Sendable {
        let deadline, delivered: Double
        let events: Int
        let awakeCPU: Double?
        let previousSleep, previousWake, lastBody, lastLayout, lastCommit: Double

        @MainActor init(deadline: Double, delivered: Double, events: Int) {
            self.deadline = deadline
            self.delivered = delivered
            self.events = events
            previousSleep = ScenicPulse.sleepAt
            previousWake = ScenicPulse.wokeAt
            // Main-thread CPU since the run loop last woke. Wall time also
            // includes blocking and time descheduled by the host.
            awakeCPU = ScenicPulse.wakeCPU.map { ScenicPulse.threadCPU - $0 }
            lastBody = ScenicPulse.lastBody
            lastLayout = ScenicPulse.lastLayout
            lastCommit = ScenicPulse.lastCommit
        }
    }
    // These are prior main-thread landmarks, not exclusive CPU durations.
    // Never capture dynamic strings or view contents.
    private static var lastBody = 0.0
    private static var lastLayout = 0.0
    private static var lastCommit = 0.0
    static func bodyEvaluated(_ name: StaticString) {
        if DepthPreview.collecting { lastBody = CACurrentMediaTime() }
        event(name)
    }
    static func layout() {
        if DepthPreview.collecting { lastLayout = CACurrentMediaTime() }
        event("SkyLayout")
    }
    static func committed() {
        if DepthPreview.collecting { lastCommit = CACurrentMediaTime() }
        event("SkyTransactionEnd")
    }
    static var current: Stamp?
    static var sleepAt = 0.0
    static var wokeAt = 0.0
    private static var wakeCPU: Double?
    private static var threadCPU: Double {
        Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9
    }
    static let log = OSLog(subsystem: "LifeBoard", category: "Scenic")
    static let profiling = ProcessInfo.processInfo.environment["LIFEBOARD_SCENIC_PROFILE"] == "1"
    static func event(_ name: StaticString) {
        if profiling { os_signpost(.event, log: log, name: name) }
    }
    static let observe: Void = {
        let activities = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.afterWaiting.rawValue
        let observer = CFRunLoopObserverCreateWithHandler(nil, activities, true, 0) { _, activity in
            MainActor.assumeIsolated {
                if activity == .beforeWaiting { sleepAt = CACurrentMediaTime() }
                else {
                    wakeCPU = threadCPU
                    wokeAt = CACurrentMediaTime()
                }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }()
}

/// Measure only when explicitly requested. The simulator SDK has no presentation
/// callback, so its samples are completed frames observed by the main thread.
nonisolated final class ScenicProbe: @unchecked Sendable {
    private let lock = NSLock()
    struct Submission: Sendable {
        let number: Int
        let offered: Double
        var delivery: Delivery?
    }

    /// Single writer in order: worker -> command callback -> MainActor.
    /// The presentation handler uses only the immutable submission number.
    /// Copy the values into the locked path only when observation finishes.
    final class Delivery: @unchecked Sendable {
        let pulse: ScenicPulse.Stamp?
        var worker = 0.0
        var locked = 0.0
        var unlocked = 0.0
        var finish = 0.0
        var released = 0.0
        var enqueue = 0.0
        var entered = 0.0
        var sleepAt = 0.0
        var wokeAt = 0.0
        init(pulse: ScenicPulse.Stamp?) { self.pulse = pulse }
    }

    private typealias Point = (time: Double, frame: Int?)
    private struct Path: Sendable {
        var awakeCPU: Double?
        var timerDelay = 0.0
        var actorDelay = 0.0
        let offered, requested, acquired, encoded, callback: Double
        let gpuEnd: Double
        var observed: Double?
        var gpu: Double?
        var delivery: [Double]?
        var events = 0
    }

    private var shown: [Point] = []
    private var paths: [Int: Path] = [:]
    private var acquisitions: [(time: Double, wait: Double)] = []
    private var busyTicks: [(time: Double, refreshed: Bool)] = []
    private var start: Double?
    private var finished: [(time: Double, cost: Double, detailed: Bool, frame: Int?)] = []
    private var cpuStart: (time: Double, cpu: Double)?

    func acquired(at time: Double, requested: Double) {
        lock.withLock {
            if acquisitions.count < 4096 { acquisitions.append((time, time - requested)) }
        }
    }

    func skipped(at time: Double, refreshed: Bool = false) {
        lock.withLock {
            if busyTicks.count < 4096 { busyTicks.append((time, refreshed)) }
        }
    }

    func returned(_ submission: Submission, requested: Double, acquired: Double,
                  encoded: Double, callback: Double, gpuEnd: Double = 0) {
        lock.withLock {
            submission.delivery?.locked = CACurrentMediaTime()
            guard paths.count < 4096 else { return }
            paths[submission.number] = Path(offered: submission.offered, requested: requested,
                                            acquired: acquired, encoded: encoded, callback: callback, gpuEnd: gpuEnd)
        }
        submission.delivery?.unlocked = CACurrentMediaTime()
    }

    func record(presentation: Double, submission: Submission? = nil) {
        guard presentation > 0 else { return }
        lock.withLock {
            if shown.count < 4096 { shown.append((presentation, submission?.number)) }
        }
    }

    private var cpu: Double {
        Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e9
    }

    func complete(at time: Double, cost: Double, detailed: Bool, submission: Submission? = nil) {
        lock.withLock {
            if start == nil { start = time }
            guard let start, time - start <= 91, finished.count < 4096 else { return }
            if cpuStart == nil && time - start >= 6 { cpuStart = (time, cpu) }
            finished.append((time, cost, detailed, submission?.number))
            if let id = submission?.number {
                paths[id]?.observed = time
                paths[id]?.gpu = cost
                if let d = submission?.delivery {
                    paths[id]?.delivery = [d.worker, d.locked, d.unlocked, d.finish, d.released, d.enqueue,
                                           d.entered, d.sleepAt, d.wokeAt, d.pulse?.deadline ?? 0, d.pulse?.delivered ?? 0,
                                           d.pulse?.previousSleep ?? 0, d.pulse?.previousWake ?? 0,
                                           d.pulse?.lastBody ?? 0, d.pulse?.lastLayout ?? 0, d.pulse?.lastCommit ?? 0]
                    paths[id]?.awakeCPU = d.pulse?.awakeCPU
                    paths[id]?.timerDelay = d.pulse.map { $0.delivered - $0.deadline } ?? 0
                    paths[id]?.actorDelay = d.entered - d.enqueue
                    paths[id]?.events = d.pulse?.events ?? 0
                }
            }
        }
    }

    /// Join the actual endpoints, including on hardware where presentation
    /// handlers can arrive out of order. Only relative microseconds leave
    /// this probe. A boundary gap has no pair to attribute to a frame.
    private static func peakTrace(_ samples: [Point], first: Double, last: Double, paths: [Int: Path]) -> String {
        guard let left = samples.first, let right = samples.last else { return "" }
        var longest = max(left.time - first, last - right.time)
        var pair: (Point, Point)?
        for (a, b) in zip(samples, samples.dropFirst()) where b.time - a.time > longest {
            longest = b.time - a.time
            pair = (a, b)
        }
        func timing(_ point: Point) -> String? {
            guard let id = point.frame, let path = paths[id],
                  let observed = path.observed, let gpu = path.gpu else { return nil }
            let times = [path.offered, path.requested, path.acquired, path.encoded, path.callback, observed, point.time]
            let values = times.map { $0 - first } + [gpu]
            guard values.allSatisfy({ $0.isFinite && abs($0) < 120 }) else { return nil }
            var fields = values.map { String(Int(($0 * 1_000_000).rounded())) }
            if let extra = path.delivery {
                fields += extra.map { value in
                    value > 0 && abs(value - first) < 120 ? String(Int(((value - first) * 1e6).rounded())) : "_"
                }
                // Only correlate Metal timestamps when the clocks agree. Keep
                // the original completion gap on unsupported devices.
                if path.gpuEnd <= path.callback, path.gpuEnd - gpu >= path.encoded {
                    fields.append(String(Int(((path.gpuEnd - first) * 1e6).rounded())))
                } else {
                    fields.append("_")
                }
                fields.append(path.awakeCPU.map { String(Int(($0 * 1e6).rounded())) } ?? "_")
                fields.append(String(path.events))
            }
            return fields.joined(separator: ",")
        }
        guard let (a, b) = pair, let prior = timing(a), let next = timing(b) else { return "" }
        return " peakBeforeUs=\(prior) peakAfterUs=\(next)"
    }

    /// A maximum alone can hide a second cause in a slow five-second
    /// interval. Count stages exceeding one idle period, by completion time.
    /// Stages can overlap. These counters never replace presentation counts.
    private struct Delays {
        var timer = 0, drawable = 0, completion = 0, actor = 0
        mutating func observe(_ path: Path) {
            if path.timerDelay > 0.045 { timer += 1 }
            if path.acquired - path.requested > 0.045 { drawable += 1 }
            if path.callback - path.encoded > 0.045 { completion += 1 }
            if path.actorDelay > 0.045 { actor += 1 }
        }
        var receipt: String { "\(timer),\(drawable),\(completion),\(actor)" }
    }

    func report(until seconds: Int) -> String {
        pendingReport(until: seconds)()
    }

    /// Freeze the milestone before queuing serialization. In particular, a
    /// delayed writer cannot pick up later frames or extend the CPU interval.
    func pendingReport(until seconds: Int) -> @Sendable () -> String {
        let (start, cpuStart, finished, shown, acquisitions, busyTicks, paths) = lock.withLock {
            (self.start, self.cpuStart, self.finished, self.shown, self.acquisitions, self.busyTicks, self.paths)
        }
        guard let start, let cpuStart, let end = finished.last?.time,
              seconds >= 12, end > cpuStart.time else { return { "" } }
        let pct = 100 * (cpu - cpuStart.cpu) / (end - cpuStart.time)
        return {
            // Exclude launch, the five-second interaction burst and the most
            // recent second, which may still have a pending presentation.
            let first = start + 6, last = start + Double(seconds - 1)
            let work = finished.filter { $0.time >= first && $0.time < last }
            #if targetEnvironment(simulator)
            let source = "completion"
            let samples: [Point] = work.map { ($0.time, $0.frame) }
            #else
            let source = "drawable"
            let samples = shown.filter { $0.time >= first && $0.time < last }.sorted { $0.time < $1.time }
            #endif
            let points = samples.map { $0.time }
            let trace = Self.peakTrace(samples, first: first, last: last, paths: paths)
            let gaps = zip(points + [last], [first] + points).map { ($0 - $1) * 1000 }.sorted()
            let gpu = work.map { $0.cost * 1000 }.sorted()
            // Both sources are ordered. Drain the disjoint half-open bins
            // once, retaining the partial tail for overall rate and gaps only.
            var cursor = 0
            let bins = stride(from: 6, through: seconds-6, by: 5).map { i -> Int in
                let left = cursor
                let right = start + Double(i + 5)
                while cursor < points.count && points[cursor] < right { cursor += 1 }
                return cursor - left
            }
            var delays = Array(repeating: Delays(), count: (seconds - 7 + 4) / 5)
            for sample in work {
                guard let id = sample.frame, let path = paths[id] else { continue }
                let index = Int((sample.time - first) / 5)
                delays[index].observe(path)
            }
            let pressure = delays.map { $0.receipt }.joined(separator: "/")
            let waits = acquisitions.filter { $0.time >= first && $0.time < last }.map { $0.wait * 1000 }.sorted()
            let busy = busyTicks.filter { $0.time >= first && $0.time < last }
            let slow = work.filter { !$0.detailed }.count
            let p95 = gpu.isEmpty ? 0 : gpu[(gpu.count-1)*95/100]
            return " source=\(source) idleFrames=\(points.count) idleSeconds=\(seconds-7)" +
                " fiveSecondCounts=\(bins.map(String.init).joined(separator: ","))" +
                " gapP95ms=\(gaps[(gaps.count-1)*95/100]) maxGapMs=\(gaps.last ?? 0)" +
                " skippedBusy=\(busy.count) refreshedPoses=\(busy.filter { $0.refreshed }.count) maxDrawableMs=\(waits.last ?? 0)" +
                " gpuP95ms=\(p95) cpuPercent=\(pct)\(trace) delayBins45=\(pressure) reducedFrames=\(slow)"
        }
    }
}
#endif
