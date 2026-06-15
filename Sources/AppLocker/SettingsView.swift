import SwiftUI
import ServiceManagement

struct AppInfo: Identifiable, Hashable {
    var id: String { bundleIdentifier }
    let name: String
    let bundleIdentifier: String
    let path: String
}

struct SettingsView: View {
    @ObservedObject private var lockerService = LockerService.shared
    
    // Tab selection
    @State private var selectedTab: Int = 0
    
    // General Settings States
    @State private var launchAtLogin: Bool = false
    
    // App Scanning States
    @State private var installedApps: [AppInfo] = []
    @State private var searchQuery: String = ""
    @State private var isScanningApps: Bool = false
    
    // Passcode States
    @State private var currentPasscode: String = ""
    @State private var newPasscode: String = ""
    @State private var confirmPasscode: String = ""
    @State private var passcodeError: String? = nil
    @State private var passcodeSuccess: String? = nil
    
    var body: some View {
        VStack(spacing: 0) {
            // Tab Header
            HStack(spacing: 20) {
                TabButton(title: "General", icon: "gearshape.fill", tag: 0, selection: $selectedTab)
                TabButton(title: "Locked Apps", icon: "lock.shield.fill", tag: 1, selection: $selectedTab)
                TabButton(title: "Passcode", icon: "key.fill", tag: 2, selection: $selectedTab)
            }
            .padding(.horizontal)
            .padding(.top, 16)
            .padding(.bottom, 8)
            .background(Color(NSColor.windowBackgroundColor))
            
            Divider()
            
            // Tab Contents
            Group {
                switch selectedTab {
                case 0:
                    generalSettingsTab
                case 1:
                    lockedAppsTab
                case 2:
                    passcodeTab
                default:
                    EmptyView()
                }
            }
            .frame(height: 380)
            .background(Color(NSColor.controlBackgroundColor))
        }
        .frame(width: 520, height: 440)
        .onAppear {
            updateLoginItemStatus()
        }
    }
    
    // MARK: - Tab Button Component
    struct TabButton: View {
        let title: String
        let icon: String
        let tag: Int
        @Binding var selection: Int
        
        var body: some View {
            Button(action: {
                selection = tag
            }) {
                VStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.system(size: 18))
                    Text(title)
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundColor(selection == tag ? .accentColor : .secondary)
                .frame(width: 80, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(selection == tag ? Color.accentColor.opacity(0.1) : Color.clear)
                )
            }
            .buttonStyle(PlainButtonStyle())
        }
    }
    
    // MARK: - 1. General Settings Tab
    private var generalSettingsTab: some View {
        Form {
            Section {
                Toggle("Enable App Locker Service", isOn: $lockerService.isEnabled)
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.vertical, 8)
                
                Toggle("Unlock with Touch ID", isOn: $lockerService.useTouchID)
                    .disabled(!lockerService.isEnabled)
                
                Toggle("Launch AppLocker at Login", isOn: Binding(
                    get: { self.launchAtLogin },
                    set: { self.toggleLoginItem($0) }
                ))
            } header: {
                Text("Service Status")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.secondary)
                    .padding(.top, 10)
            }
            
            Section {
                Picker("Auto-Lock Delay:", selection: $lockerService.autoLockDelay) {
                    Text("Immediately").tag(0.0)
                    Text("1 Minute").tag(60.0)
                    Text("5 Minutes").tag(300.0)
                    Text("15 Minutes").tag(900.0)
                    Text("Only on App Quit").tag(-1.0)
                }
                .pickerStyle(PopUpButtonPickerStyle())
                .frame(width: 300)
                .disabled(!lockerService.isEnabled)
                
                Text("Locked apps will remain unlocked in the background until the specified time elapses, or the Mac goes to sleep / screensaver starts.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 2)
            } header: {
                Text("Lock Rules")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.secondary)
                    .padding(.top, 16)
            }
        }
        .padding(24)
    }
    
    // MARK: - 2. Locked Apps Tab
    private var lockedAppsTab: some View {
        VStack(spacing: 0) {
            // Search Bar & Add Custom Button
            HStack(spacing: 12) {
                // Search Field
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("Search applications...", text: $searchQuery)
                        .textFieldStyle(PlainTextFieldStyle())
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
                .background(Color(NSColor.textBackgroundColor))
                .cornerRadius(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.primary.opacity(0.15), lineWidth: 1)
                )
                
                Button(action: addAppFromFinder) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                        Text("Add Custom...")
                    }
                    .font(.system(size: 12))
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(NSColor.windowBackgroundColor))
            
            Divider()
            
            // App List
            if isScanningApps {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Scanning applications...")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                .frame(maxHeight: .infinity)
            } else {
                List {
                    let filteredApps = installedApps.filter { app in
                        searchQuery.isEmpty || app.name.localizedCaseInsensitiveContains(searchQuery)
                    }
                    
                    if filteredApps.isEmpty {
                        Text("No applications found")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 40)
                    } else {
                        ForEach(filteredApps) { app in
                            HStack {
                                if let appURL = URL(string: "file://\(app.path)") {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                                        .resizable()
                                        .frame(width: 24, height: 24)
                                        .cornerRadius(4)
                                } else {
                                    Image(systemName: "app.dashed")
                                        .resizable()
                                        .frame(width: 24, height: 24)
                                }
                                
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(app.name)
                                        .font(.system(size: 13, weight: .medium))
                                    Text(app.bundleIdentifier)
                                        .font(.system(size: 10))
                                        .foregroundColor(.secondary)
                                }
                                
                                Spacer()
                                
                                Toggle("", isOn: Binding(
                                    get: { lockerService.lockedApps.contains(app.bundleIdentifier) },
                                    set: { isLocked in
                                        if isLocked {
                                            lockerService.lockedApps.insert(app.bundleIdentifier)
                                        } else {
                                            lockerService.lockedApps.remove(app.bundleIdentifier)
                                        }
                                    }
                                ))
                                .toggleStyle(SwitchToggleStyle())
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                .listStyle(SidebarListStyle())
            }
        }
        .onAppear {
            if installedApps.isEmpty {
                scanInstalledApplications()
            }
        }
    }
    
    // MARK: - 3. Passcode Tab
    private var passcodeTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            let isPasscodeConfigured = KeychainHelper.getPasscode() != nil
            
            Text(isPasscodeConfigured ? "Change Custom Passcode" : "Create Master Passcode")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.primary)
            
            Text("The master passcode is used as a secure backup to unlock applications if Touch ID is unavailable, and is required to open Settings or Quit AppLocker.")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            
            VStack(spacing: 12) {
                if isPasscodeConfigured {
                    HStack {
                        Text("Current Passcode:")
                            .frame(width: 130, alignment: .trailing)
                        SecureField("Required", text: $currentPasscode)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                            .frame(width: 180)
                    }
                }
                
                HStack {
                    Text(isPasscodeConfigured ? "New Passcode:" : "Enter Passcode:")
                        .frame(width: 130, alignment: .trailing)
                    SecureField("4-6 digits or text", text: $newPasscode)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .frame(width: 180)
                }
                
                HStack {
                    Text("Confirm Passcode:")
                        .frame(width: 130, alignment: .trailing)
                    SecureField("Confirm", text: $confirmPasscode)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .frame(width: 180)
                }
            }
            .font(.system(size: 13))
            .padding(.vertical, 8)
            
            HStack {
                Spacer()
                
                if let error = passcodeError {
                    Text(error)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.red)
                }
                
                if let success = passcodeSuccess {
                    Text(success)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.green)
                }
                
                Button(action: savePasscode) {
                    Text("Save Passcode")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.vertical, 4)
                        .padding(.horizontal, 16)
                }
                .buttonStyle(BorderedProminentButtonStyle())
            }
        }
        .padding(24)
    }
    
    // MARK: - App Operations
    
    private func scanInstalledApplications() {
        isScanningApps = true
        
        Task.detached(priority: .background) {
            let fileManager = FileManager.default
            var apps = [AppInfo]()
            let searchPaths = ["/Applications", "/System/Applications"]
            
            for path in searchPaths {
                do {
                    let contents = try fileManager.contentsOfDirectory(atPath: path)
                    for item in contents {
                        if item.hasSuffix(".app") {
                            let appPath = (path as NSString).appendingPathComponent(item)
                            let appURL = URL(fileURLWithPath: appPath)
                            
                            // Load bundle identifier
                            if let bundle = Bundle(url: appURL) {
                                let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                                    ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                                    ?? item.replacingOccurrences(of: ".app", with: "")
                                
                                let bundleId = bundle.bundleIdentifier ?? ""
                                
                                // Ignore system agents without bundle IDs or our own app
                                if !bundleId.isEmpty && bundleId != Bundle.main.bundleIdentifier {
                                    apps.append(AppInfo(name: name, bundleIdentifier: bundleId, path: appPath))
                                }
                            }
                        }
                    }
                } catch {
                    print("Error scanning \(path): \(error)")
                }
            }
            
            let sortedApps = apps.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
            
            await MainActor.run {
                self.installedApps = sortedApps
                self.isScanningApps = false
            }
        }
    }
    
    private func addAppFromFinder() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.message = "Select an application to lock"
        
        if panel.runModal() == .OK, let url = panel.url {
            if let bundle = Bundle(url: url), let bundleId = bundle.bundleIdentifier {
                let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                    ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                    ?? url.deletingPathExtension().lastPathComponent
                
                // Add to installed app cache if not there
                let newApp = AppInfo(name: name, bundleIdentifier: bundleId, path: url.path)
                if !installedApps.contains(where: { $0.bundleIdentifier == bundleId }) {
                    installedApps.append(newApp)
                    installedApps.sort { $0.name.localizedCompare($1.name) == .orderedAscending }
                }
                
                // Automatically lock this app
                lockerService.lockedApps.insert(bundleId)
            }
        }
    }
    
    // MARK: - Passcode Logic
    
    private func savePasscode() {
        passcodeError = nil
        passcodeSuccess = nil
        
        let savedPasscode = KeychainHelper.getPasscode()
        
        if savedPasscode != nil {
            // Validate current passcode
            if currentPasscode != savedPasscode {
                passcodeError = "Current passcode is incorrect"
                return
            }
        }
        
        if newPasscode.count < 4 {
            passcodeError = "New passcode must be at least 4 characters"
            return
        }
        
        if newPasscode != confirmPasscode {
            passcodeError = "Passcode confirmation does not match"
            return
        }
        
        if KeychainHelper.savePasscode(newPasscode) {
            passcodeSuccess = "Passcode saved successfully!"
            currentPasscode = ""
            newPasscode = ""
            confirmPasscode = ""
        } else {
            passcodeError = "Failed to write passcode to Keychain"
        }
    }
    
    // MARK: - Login Item Status Management
    
    private func updateLoginItemStatus() {
        // Retrieve current registration status of mainApp
        self.launchAtLogin = SMAppService.mainApp.status == .enabled
    }
    
    private func toggleLoginItem(_ enable: Bool) {
        do {
            if enable {
                try SMAppService.mainApp.register()
                print("Registered launch at login")
            } else {
                try SMAppService.mainApp.unregister()
                print("Unregistered launch at login")
            }
            launchAtLogin = enable
        } catch {
            print("Failed to toggle login item: \(error)")
            // Reset state to reflect actual status
            updateLoginItemStatus()
        }
    }
}
