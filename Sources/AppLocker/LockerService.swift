import AppKit
import SwiftUI
import LocalAuthentication

class LockerService: ObservableObject {
    static let shared = LockerService()
    
    // Published states for UI updates
    @Published var isEnabled: Bool = true {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "AppLockerEnabled")
            if !isEnabled {
                unlockAll()
            }
        }
    }
    
    @Published var lockedApps: Set<String> = [] {
        didSet {
            UserDefaults.standard.set(Array(lockedApps), forKey: "AppLockerLockedApps")
        }
    }
    
    @Published var useTouchID: Bool = true {
        didSet {
            UserDefaults.standard.set(useTouchID, forKey: "AppLockerUseTouchID")
        }
    }
    
    // Auto-lock delay in seconds. Default is 60 seconds (1 minute).
    // Options: 0 (immediate), 60 (1 min), 300 (5 min), 900 (15 min), -1 (on app quit/session end)
    @Published var autoLockDelay: Double = 60.0 {
        didSet {
            UserDefaults.standard.set(autoLockDelay, forKey: "AppLockerAutoLockDelay")
        }
    }
    
    @Published var isLocked: Bool = false
    @Published var activeLockedAppBundleId: String? = nil
    @Published var activeLockedAppName: String? = nil
    
    // Internal tracking lists
    private var activeUnlockedApps: Set<String> = []
    private var backgroundUnlockedApps: [String: Date] = [:]
    private var activeLockedAppProcess: NSRunningApplication?
    
    // Window management
    private var overlayWindow: NSWindow?
    
    private init() {
        // Load configurations from UserDefaults
        self.isEnabled = UserDefaults.standard.object(forKey: "AppLockerEnabled") as? Bool ?? true
        
        let savedApps = UserDefaults.standard.stringArray(forKey: "AppLockerLockedApps") ?? [
            "com.apple.Safari",
            "com.google.Chrome",
            "com.apple.mail",
            "com.apple.MobileSMS",
            "com.apple.Notes",
            "com.apple.Photos",
            "com.apple.Terminal",
            "com.apple.iChat"
        ]
        self.lockedApps = Set(savedApps)
        self.useTouchID = UserDefaults.standard.object(forKey: "AppLockerUseTouchID") as? Bool ?? true
        self.autoLockDelay = UserDefaults.standard.object(forKey: "AppLockerAutoLockDelay") as? Double ?? 60.0
    }
    
    func startMonitoring() {
        let notificationCenter = NSWorkspace.shared.notificationCenter
        
        // App Activation Observer
        notificationCenter.addObserver(
            self,
            selector: #selector(appDidActivate(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        
        // App Deactivation Observer
        notificationCenter.addObserver(
            self,
            selector: #selector(appDidDeactivate(_:)),
            name: NSWorkspace.didDeactivateApplicationNotification,
            object: nil
        )
        
        // System Sleep & Lock Observers
        notificationCenter.addObserver(
            self,
            selector: #selector(systemWillSleepOrLock(_:)),
            name: NSWorkspace.screensDidSleepNotification,
            object: nil
        )
        
        notificationCenter.addObserver(
            self,
            selector: #selector(systemWillSleepOrLock(_:)),
            name: NSWorkspace.sessionDidResignActiveNotification,
            object: nil
        )
        
        // Observe our own app deactivation (e.g. user switching away from lock overlay)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(ourAppDidDeactivate(_:)),
            name: NSApplication.didResignActiveNotification,
            object: nil
        )
    }
    
    func stopMonitoring() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self, name: NSApplication.didResignActiveNotification, object: nil)
    }
    
    // MARK: - Observer Handlers
    
    @objc private func appDidActivate(_ notification: Notification) {
        guard isEnabled else { return }
        
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let bundleId = app.bundleIdentifier else { return }
        
        log("appDidActivate: \(bundleId) (activeUnlockedApps: \(activeUnlockedApps))")
        
        // Ignore ourselves
        if bundleId == Bundle.main.bundleIdentifier {
            return
        }
        
        // If the app is in the locked list
        if lockedApps.contains(bundleId) {
            // Check if it is currently active and unlocked
            if activeUnlockedApps.contains(bundleId) {
                // If it was in background unlocked, move to active
                backgroundUnlockedApps.removeValue(forKey: bundleId)
                return
            }
            
            // Check if it's in background unlocked list and still within the time window
            if let deactivateDate = backgroundUnlockedApps[bundleId] {
                let timeElapsed = Date().timeIntervalSince(deactivateDate)
                if autoLockDelay >= 0 && timeElapsed <= autoLockDelay {
                    // Re-activate session without prompt
                    activeUnlockedApps.insert(bundleId)
                    backgroundUnlockedApps.removeValue(forKey: bundleId)
                    return
                }
            }
            
            // Otherwise, we must lock it!
            triggerLock(for: app)
        }
    }
    
    @objc private func appDidDeactivate(_ notification: Notification) {
        guard isEnabled else { return }
        
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let bundleId = app.bundleIdentifier else { return }
        
        log("appDidDeactivate: \(bundleId) (activeUnlockedApps: \(activeUnlockedApps))")
        
        // If a locked app was active, and it is now deactivated (e.g. user switches to another app)
        if lockedApps.contains(bundleId) {
            if activeUnlockedApps.contains(bundleId) {
                // Move from active to background list with current timestamp
                activeUnlockedApps.remove(bundleId)
                backgroundUnlockedApps[bundleId] = Date()
                log("Moved \(bundleId) to backgroundUnlockedApps")
            }
        }
    }
    
    @objc private func ourAppDidDeactivate(_ notification: Notification) {
        guard isEnabled && isLocked else { return }
        
        // Check frontmost app after a short delay to allow system focus transitions to settle
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self = self else { return }
            if let frontmost = NSWorkspace.shared.frontmostApplication {
                // If the user switched to a regular (user-facing) application, cancel the lock.
                // We ignore system agents (like Touch ID UI or Security Agent) so they don't break the prompt.
                if frontmost.activationPolicy == .regular && frontmost.bundleIdentifier != Bundle.main.bundleIdentifier {
                    self.log("AppLocker deactivated. User switched to regular app: \(frontmost.bundleIdentifier ?? ""). Cancelling lock.")
                    self.cancelLock()
                } else {
                    self.log("AppLocker deactivated. Frontmost app is not regular: \(frontmost.bundleIdentifier ?? ""). Keeping lock active.")
                }
            }
        }
    }
    
    @objc private func systemWillSleepOrLock(_ notification: Notification) {
        // System sleep or lock means we lock everything immediately!
        lockAll()
    }
    
    // MARK: - Lock Actions
    
    private func triggerLock(for app: NSRunningApplication) {
        log("triggerLock: \(app.bundleIdentifier ?? "")")
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            
            // If we are already locked for this or another app, close previous overlay first
            if self.isLocked {
                self.closeOverlayWindow()
            }
            
            self.activeLockedAppProcess = app
            self.activeLockedAppBundleId = app.bundleIdentifier
            self.activeLockedAppName = app.localizedName ?? "Application"
            self.isLocked = true
            
            // Show overlay on the screen the user is currently working on
            let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first!
            
            self.showOverlayWindow(on: screen)
            
            // Activate our AppLocker app so the window gets focus
            NSApp.activate()
            
            // Now hide the target app (so it is hidden in the background while we show the overlay)
            // Hiding it after we take focus makes sure it disappears smoothly
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                app.hide()
                if let appName = self.activeLockedAppName {
                    self.runAppleScript("tell application \"System Events\" to set visible of process \"\(appName)\" to false")
                }
            }
        }
    }
    
    func unlockCurrentApp() {
        guard let bundleId = activeLockedAppBundleId,
              let app = activeLockedAppProcess else {
            log("unlockCurrentApp failed: target app is nil")
            cleanupLockState()
            return
        }
        
        log("unlockCurrentApp: \(bundleId)")
        
        // Mark as active and unlocked
        activeUnlockedApps.insert(bundleId)
        backgroundUnlockedApps.removeValue(forKey: bundleId)
        
        // Unhide and reactivate target app
        app.unhide()
        app.activate()
        if let appName = activeLockedAppName {
            runAppleScript("tell application \"\(appName)\" to activate")
        }
        
        // Dismiss overlay
        closeOverlayWindow()
        cleanupLockState()
    }
    
    func cancelLock() {
        log("cancelLock: \(activeLockedAppBundleId ?? "")")
        // Hide the target app if it is still running
        if let app = activeLockedAppProcess {
            app.hide()
            if let appName = activeLockedAppName {
                runAppleScript("tell application \"System Events\" to set visible of process \"\(appName)\" to false")
            }
        }
        
        closeOverlayWindow()
        cleanupLockState()
    }
    
    func lockAll() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.activeUnlockedApps.removeAll()
            self.backgroundUnlockedApps.removeAll()
            
            // If a locked app is currently frontmost, trigger lock immediately
            if let activeApp = NSWorkspace.shared.frontmostApplication,
               let bundleId = activeApp.bundleIdentifier,
               self.lockedApps.contains(bundleId) {
                self.triggerLock(for: activeApp)
            }
        }
    }
    
    func unlockAll() {
        activeUnlockedApps.removeAll()
        backgroundUnlockedApps.removeAll()
        closeOverlayWindow()
        cleanupLockState()
    }
    
    private func cleanupLockState() {
        log("cleanupLockState")
        isLocked = false
        activeLockedAppBundleId = nil
        activeLockedAppName = nil
        activeLockedAppProcess = nil
    }
    
    // MARK: - Window Management
    
    private func showOverlayWindow(on screen: NSScreen) {
        let window = NSWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = false
        
        // Set SwiftUI View
        let overlayView = LockOverlayView(
            appName: activeLockedAppName ?? "Application",
            bundleId: activeLockedAppBundleId ?? ""
        )
        
        window.contentView = NSHostingView(rootView: overlayView)
        window.makeKeyAndOrderFront(nil)
        
        self.overlayWindow = window
    }
    
    private func closeOverlayWindow() {
        overlayWindow?.orderOut(nil)
        overlayWindow = nil
    }
    
    // MARK: - AppleScript Support
    
    func log(_ message: String) {
        let logMessage = "[\(Date())] \(message)\n"
        let logURL = URL(fileURLWithPath: "/Users/apple/Downloads/snistexam/app lock/applock.log")
        if let data = logMessage.data(using: .utf8) {
            if FileManager.default.fileExists(atPath: logURL.path) {
                if let fileHandle = try? FileHandle(forWritingTo: logURL) {
                    fileHandle.seekToEndOfFile()
                    fileHandle.write(data)
                    fileHandle.closeFile()
                }
            } else {
                try? data.write(to: logURL)
            }
        }
    }
    
    private func runAppleScript(_ source: String) {
        log("runAppleScript: \(source)")
        DispatchQueue.global(qos: .userInitiated).async {
            if let script = NSAppleScript(source: source) {
                var error: NSDictionary?
                script.executeAndReturnError(&error)
                if let error = error {
                    self.log("AppleScript execution failed: \(error)")
                }
            }
        }
    }
}
