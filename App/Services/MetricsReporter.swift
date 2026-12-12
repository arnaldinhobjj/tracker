import Foundation
import MetricKit
import os

/// Receives MetricKit's daily metrics and diagnostics (crashes, hangs, CPU, battery, background
/// location time) from iOS. Nothing is sent anywhere: payloads are logged and the most recent ones
/// are kept in Caches/MetricKit as JSON, so they can be inspected on a development device (Xcode →
/// Devices → Download Container) or exported later. MetricKit only reports for users who share
/// analytics with app developers.
///
/// It also marks two intervals with MetricKit signposts, which come back in the daily payload's
/// `signpostMetrics` (durations as a histogram, never amounts or merchants):
/// - "Launch" (category Launch): from `start()` at app launch until Today first shows the cached
///   transactions. A launch that takes longer than `maxLaunchDuration` (the app was launched in
///   the background, or sat on onboarding or Face ID) is left unfinished, so MetricKit drops it.
/// - "Insights load" (category Insights): a month of Insights being worked out. A month shown
///   straight from the cache is marked with an "Insights cache hit" event instead.
final class MetricsReporter: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    static let shared = MetricsReporter()
    static let maxStoredPayloads = 20
    /// Longer than this from launch to Today isn't a launch time worth recording.
    static let maxLaunchDuration: TimeInterval = 20

    enum Interval: Sendable, Hashable { case launch, insightsLoad, insightsCacheHit }
    enum Phase: Sendable, Hashable { case begin, end, event }

    /// One signpost interval (or event), as handed to the emitter.
    struct Signpost: Sendable, Hashable {
        let interval: Interval
        let id: UInt64
    }

    typealias Emitter = @Sendable (Phase, Signpost) -> Void

    private enum LaunchState { case notStarted, running(since: Date, signpost: Signpost), finished }

    private let directory: URL?
    private let emit: Emitter
    private let lock = NSLock()
    private var launch = LaunchState.notStarted
    private var lastSignpostID: UInt64 = 0

    init(directory: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("MetricKit"),
         emit: @escaping Emitter = { MetricsReporter.emitToMetricKit($0, $1) }) {
        self.directory = directory
        self.emit = emit
        super.init()
    }

    /// Called once at launch: subscribes to MetricKit's payloads and starts the launch interval.
    func start(now: Date = Date()) {
        MXMetricManager.shared.add(self)
        beginLaunch(now: now)
    }

    // MARK: Signposts

    func beginLaunch(now: Date = Date()) {
        let signpost: Signpost? = lock.withLock {
            guard case .notStarted = launch else { return nil }
            let signpost = makeSignpost(.launch)
            launch = .running(since: now, signpost: signpost)
            return signpost
        }
        if let signpost { emit(.begin, signpost) }
    }

    /// Today is showing the cached transactions: the launch is over. Only the first call after
    /// `beginLaunch` counts; returns whether this call recorded the launch.
    @discardableResult
    func endLaunch(now: Date = Date()) -> Bool {
        let signpost: Signpost? = lock.withLock {
            guard case let .running(since, signpost) = launch else { return nil }
            launch = .finished
            return now.timeIntervalSince(since) <= Self.maxLaunchDuration ? signpost : nil
        }
        guard let signpost else { return false }
        emit(.end, signpost)
        return true
    }

    /// Starts an "Insights load" interval; pass the result to `endInsightsLoad`.
    func beginInsightsLoad() -> Signpost {
        let signpost = lock.withLock { makeSignpost(.insightsLoad) }
        emit(.begin, signpost)
        return signpost
    }

    func endInsightsLoad(_ signpost: Signpost) {
        emit(.end, signpost)
    }

    /// Insights showed a month straight from its cache.
    func insightsCacheHit() {
        emit(.event, lock.withLock { makeSignpost(.insightsCacheHit) })
    }

    /// Call with the lock held.
    private func makeSignpost(_ interval: Interval) -> Signpost {
        lastSignpostID += 1
        return Signpost(interval: interval, id: lastSignpostID)
    }

    // OSLog handles are thread-safe.
    nonisolated(unsafe) private static let launchLog = MXMetricManager.makeLogHandle(category: "Launch")
    nonisolated(unsafe) private static let insightsLog = MXMetricManager.makeLogHandle(category: "Insights")

    static func emitToMetricKit(_ phase: Phase, _ signpost: Signpost) {
        let type: OSSignpostType
        switch phase {
        case .begin: type = .begin
        case .end: type = .end
        case .event: type = .event
        }
        let id = OSSignpostID(signpost.id)
        switch signpost.interval {
        case .launch: mxSignpost(type, log: launchLog, name: "Launch", signpostID: id)
        case .insightsLoad: mxSignpost(type, log: insightsLog, name: "Insights load", signpostID: id)
        case .insightsCacheHit: mxSignpost(type, log: insightsLog, name: "Insights cache hit", signpostID: id)
        }
    }

    // MARK: Payloads

    func didReceive(_ payloads: [MXMetricPayload]) {
        for payload in payloads {
            let background = payload.applicationTimeMetrics?.cumulativeBackgroundLocationTime.converted(to: .minutes).value ?? 0
            let cpu = payload.cpuMetrics?.cumulativeCPUTime.converted(to: .seconds).value ?? 0
            let launches = payload.applicationLaunchMetrics?.histogrammedTimeToFirstDraw.totalBucketCount ?? 0
            Log.metrics.info("""
                Daily metrics: \
                CPU \(cpu, format: .fixed(precision: 1), privacy: .public)s, \
                background location \(background, format: .fixed(precision: 1), privacy: .public) min, \
                launches \(launches, privacy: .public)
                """)
            for signpost in payload.signpostMetrics ?? [] {
                Log.metrics.info("""
                    Signpost \(signpost.signpostCategory, privacy: .public)/\(signpost.signpostName, privacy: .public): \
                    \(signpost.totalCount, privacy: .public) recorded
                    """)
            }
            store(payload.jsonRepresentation(), kind: "metrics")
        }
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            Log.metrics.error("""
                Diagnostics: \(payload.crashDiagnostics?.count ?? 0, privacy: .public) crashes, \
                \(payload.hangDiagnostics?.count ?? 0, privacy: .public) hangs, \
                \(payload.cpuExceptionDiagnostics?.count ?? 0, privacy: .public) CPU exceptions, \
                \(payload.diskWriteExceptionDiagnostics?.count ?? 0, privacy: .public) disk-write exceptions
                """)
            store(payload.jsonRepresentation(), kind: "diagnostics")
        }
    }

    /// Writes the payload and keeps only the newest `maxStoredPayloads` files.
    func store(_ json: Data, kind: String, now: Date = Date()) {
        guard let directory else { return }
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            let name = "\(kind)-\(Int(now.timeIntervalSince1970 * 1000)).json"
            try json.write(to: directory.appendingPathComponent(name), options: .atomic)
            let files = try manager.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix(".json") }.sorted()
            for old in files.dropLast(Self.maxStoredPayloads) {
                try? manager.removeItem(at: directory.appendingPathComponent(old))
            }
        } catch {
            Log.metrics.error("Couldn't store a MetricKit payload: \(error.localizedDescription, privacy: .public)")
        }
    }
}
