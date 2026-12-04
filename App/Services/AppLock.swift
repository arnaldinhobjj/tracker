import LocalAuthentication
import Observation
import SwiftUI
import UIKit

/// Face ID, Touch ID or the passcode. A protocol so tests don't need a device.
@MainActor
protocol DeviceAuthenticating: AnyObject {
    /// False when the iPhone has no passcode (so nothing could unlock the app).
    func canAuthenticate() -> Bool
    func authenticate(reason: String) async -> Bool
}

@MainActor
final class SystemDeviceAuthenticator: DeviceAuthenticating {
    func canAuthenticate() -> Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        return await withCheckedContinuation { continuation in
            // Falls back to the passcode when Face ID or Touch ID fails or isn't set up.
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, _ in
                continuation.resume(returning: success)
            }
        }
    }
}

/// Settings → Privacy → Require Face ID: DayLedger locks when it goes to the background and asks
/// for Face ID (or the passcode) when it opens. While it isn't active its screen is hidden, so the
/// app switcher doesn't show spending. Kept on this iPhone.
@MainActor
@Observable
final class AppLock {
    enum EnableResult: Equatable {
        case enabled
        case disabled
        /// No passcode on this iPhone.
        case unavailable
        /// The user cancelled or failed Face ID.
        case notConfirmed
    }

    private(set) var isLocked: Bool { didSet { onChange?() } }
    /// Hides the app's content (in the app switcher, and while locked).
    private(set) var isCovered: Bool { didSet { onChange?() } }
    private(set) var isAuthenticating = false
    /// Called whenever the lock or cover changes (to show or hide the lock window).
    @ObservationIgnored var onChange: (@MainActor () -> Void)?
    /// Ask for Face ID by itself the next time the app becomes active: at launch and after the
    /// background, but not after the user cancelled (that would ask again straight away).
    private var promptsWhenActive: Bool

    private let settings: AppSettings
    private let authenticator: DeviceAuthenticating

    init(settings: AppSettings, authenticator: DeviceAuthenticating) {
        self.settings = settings
        self.authenticator = authenticator
        isLocked = settings.appLockEnabled
        isCovered = settings.appLockEnabled
        promptsWhenActive = settings.appLockEnabled
    }

    var isEnabled: Bool { settings.appLockEnabled }

    var canUseLock: Bool { authenticator.canAuthenticate() }

    /// Turning the lock on asks for Face ID first, so it can't be turned on by someone who
    /// couldn't then unlock it.
    func setEnabled(_ enabled: Bool) async -> EnableResult {
        guard enabled else {
            settings.appLockEnabled = false
            isLocked = false
            isCovered = false
            return .disabled
        }
        guard authenticator.canAuthenticate() else { return .unavailable }
        guard await authenticator.authenticate(reason: String(localized: "Turn on the lock for DayLedger")) else { return .notConfirmed }
        settings.appLockEnabled = true
        return .enabled
    }

    func sceneDidChange(to phase: ScenePhase) {
        defer { onChange?() }
        guard settings.appLockEnabled else {
            isLocked = false
            isCovered = false
            return
        }
        switch phase {
        case .background:
            isLocked = true
            isCovered = true
            promptsWhenActive = true
        case .inactive:
            // The app switcher takes its snapshot now. (Face ID itself also makes the app
            // inactive; the cover goes again when it becomes active.)
            isCovered = true
        case .active:
            isCovered = isLocked
            if isLocked && promptsWhenActive {
                promptsWhenActive = false
                Task { await unlock() }
            }
        @unknown default:
            break
        }
    }

    func unlock() async {
        guard isLocked, !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        if await authenticator.authenticate(reason: String(localized: "Unlock DayLedger")) {
            isLocked = false
            isCovered = false
        }
    }
}

/// Shows `AppLockCover` in its own window above everything else, sheets and alerts included,
/// so nothing presented stays visible or usable while the app is locked.
@MainActor
final class AppLockWindow {
    private var window: UIWindow?

    func update(for lock: AppLock) {
        guard lock.isCovered || lock.isLocked else {
            window?.isHidden = true
            window = nil
            return
        }
        guard window == nil else { return }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        let host = UIHostingController(rootView: AppLockCover(lock: lock))
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.isHidden = false
        self.window = window
    }
}

/// Covers the app while it's locked or in the app switcher.
struct AppLockCover: View {
    let lock: AppLock

    var body: some View {
        if lock.isCovered || lock.isLocked {
            ZStack {
                Rectangle().fill(.background).ignoresSafeArea()
                VStack(spacing: 16) {
                    Image(systemName: "lock.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text("DayLedger is locked")
                        .font(.title3.weight(.semibold))
                    if lock.isLocked && !lock.isAuthenticating {
                        Button("Unlock") { Task { await lock.unlock() } }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("unlockApp")
                    }
                }
            }
            .transition(.opacity)
        }
    }
}
