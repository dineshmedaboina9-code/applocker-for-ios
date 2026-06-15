import AppKit
import SwiftUI
import LocalAuthentication

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem?
    var settingsWindow: NSWindow?
    var passcodePromptWindow: NSWindow?
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Start app monitoring
        LockerService.shared.startMonitoring()
        
        // Hide Dock Icon (LSUIElement in Info.plist makes it run as agent,
        // but we can also set the activation policy programmatically to double ensure)
        NSApp.setActivationPolicy(.accessory)
        
        // Setup Status Bar Menu Item
        setupStatusItem()
        
        // If passcode is not configured, show Settings immediately to set up passcode
        if KeychainHelper.getPasscode() == nil {
            openSettingsDirectly()
        }
    }
    
    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button {
            button.title = "🔒"
        }
        
        let menu = NSMenu()
        
        let titleItem = NSMenuItem(title: "AppLocker: Running", action: nil, keyEquivalent: "")
        titleItem.isEnabled = false
        menu.addItem(titleItem)
        
        menu.addItem(NSMenuItem.separator())
        
        let settingsItem = NSMenuItem(title: "Settings...", action: #selector(settingsClicked), keyEquivalent: "s")
        settingsItem.target = self
        menu.addItem(settingsItem)
        
        let lockAllItem = NSMenuItem(title: "Lock All Apps Now", action: #selector(lockAllClicked), keyEquivalent: "l")
        lockAllItem.target = self
        menu.addItem(lockAllItem)
        
        menu.addItem(NSMenuItem.separator())
        
        let quitItem = NSMenuItem(title: "Quit AppLocker", action: #selector(quitClicked), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        
        statusItem?.menu = menu
    }
    
    @objc func settingsClicked() {
        authenticateUser(reason: "Open Settings") { [weak self] success in
            if success {
                self?.openSettingsWindow()
            }
        }
    }
    
    @objc func lockAllClicked() {
        LockerService.shared.lockAll()
    }
    
    @objc func quitClicked() {
        authenticateUser(reason: "Quit AppLocker") { success in
            if success {
                NSApp.terminate(nil)
            }
        }
    }
    
    func openSettingsWindow() {
        if settingsWindow != nil {
            settingsWindow?.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 440),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.title = "AppLocker Settings"
        window.contentView = NSHostingView(rootView: SettingsView())
        window.isReleasedWhenClosed = false
        
        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        
        // Listen for window close to clean up reference
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsWindowClosed),
            name: NSWindow.willCloseNotification,
            object: window
        )
    }
    
    func openSettingsDirectly() {
        openSettingsWindow()
    }
    
    @objc func settingsWindowClosed(notification: Notification) {
        if let window = notification.object as? NSWindow, window == settingsWindow {
            settingsWindow = nil
        }
    }
    
    // MARK: - Passcode & Touch ID Verification Utility
    
    func authenticateUser(reason: String, completion: @escaping (Bool) -> Void) {
        let savedPasscode = KeychainHelper.getPasscode()
        
        // If passcode is not set, allow action (first run case)
        if savedPasscode == nil {
            completion(true)
            return
        }
        
        let context = LAContext()
        var error: NSError?
        
        if LockerService.shared.useTouchID && context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, _ in
                DispatchQueue.main.async {
                    if success {
                        completion(true)
                    } else {
                        // User canceled or Touch ID failed, show passcode prompt
                        self.showPasscodePrompt(reason: reason, completion: completion)
                    }
                }
            }
        } else {
            // Fallback to passcode dialog
            showPasscodePrompt(reason: reason, completion: completion)
        }
    }
    
    func showPasscodePrompt(reason: String, completion: @escaping (Bool) -> Void) {
        if passcodePromptWindow != nil {
            passcodePromptWindow?.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.title = "Authentication"
        
        let promptView = PasscodePromptView(reason: reason) { [weak self] success in
            self?.passcodePromptWindow?.close()
            self?.passcodePromptWindow = nil
            completion(success)
        }
        
        window.contentView = NSHostingView(rootView: promptView)
        window.isReleasedWhenClosed = false
        
        passcodePromptWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}

// MARK: - Backup Passcode Verification SwiftUI View

struct PasscodePromptView: View {
    let reason: String
    let completion: (Bool) -> Void
    
    @State private var passcode: String = ""
    @State private var errorMsg: String? = nil
    @State private var shakeOffset: CGFloat = 0.0
    
    @FocusState private var isFieldFocused: Bool
    
    var body: some View {
        VStack(spacing: 16) {
            Text(reason)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(.primary)
                .padding(.top, 5)
            
            SecureField("Enter Passcode", text: $passcode)
                .textFieldStyle(RoundedBorderTextFieldStyle())
                .font(.system(size: 14, design: .monospaced))
                .multilineTextAlignment(.center)
                .frame(width: 180)
                .focused($isFieldFocused)
                .onSubmit {
                    verify()
                }
            
            if let error = errorMsg {
                Text(error)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.red)
            } else {
                Spacer().frame(height: 12)
            }
            
            HStack(spacing: 16) {
                Button("Cancel") {
                    completion(false)
                }
                .buttonStyle(BorderedButtonStyle())
                .keyboardShortcut(.cancelAction)
                
                Button("Verify") {
                    verify()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(BorderedProminentButtonStyle())
            }
        }
        .padding(20)
        .frame(width: 320, height: 180)
        .offset(x: shakeOffset)
        .onAppear {
            isFieldFocused = true
        }
    }
    
    private func verify() {
        let savedPasscode = KeychainHelper.getPasscode()
        if passcode == savedPasscode {
            completion(true)
        } else {
            errorMsg = "Incorrect passcode"
            passcode = ""
            shake()
        }
    }
    
    private func shake() {
        withAnimation(.default) {
            shakeOffset = 10
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            withAnimation(.default) {
                shakeOffset = -10
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                withAnimation(.default) {
                    shakeOffset = 10
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    withAnimation(.default) {
                        shakeOffset = 0
                    }
                }
            }
        }
    }
}
