import SwiftUI
import LocalAuthentication

struct LockOverlayView: View {
    let appName: String
    let bundleId: String
    
    @State private var passcode: String = ""
    @State private var shakeOffset: CGFloat = 0.0
    @State private var isAuthenticatingWithTouchID: Bool = false
    @State private var errorMessage: String? = nil
    
    @ObservedObject private var lockerService = LockerService.shared
    
    // Focus state for automatic keyboard focus
    @FocusState private var isFieldFocused: Bool
    
    var body: some View {
        ZStack {
            // Fullscreen Blurred Background
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                .ignoresSafeArea()
            
            // Glassmorphic Card
            VStack(spacing: 28) {
                // Lock Icon with pulsing glow
                ZStack {
                    Circle()
                        .fill(Color.accentColor.opacity(0.15))
                        .frame(width: 80, height: 80)
                        .scaleEffect(isAuthenticatingWithTouchID ? 1.15 : 1.0)
                        .animation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true), value: isAuthenticatingWithTouchID)
                    
                    Image(systemName: "lock.fill")
                        .font(.system(size: 36, weight: .semibold))
                        .foregroundColor(.accentColor)
                }
                .padding(.top, 10)
                
                // App Information
                VStack(spacing: 8) {
                    if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 64, height: 64)
                            .cornerRadius(14)
                            .shadow(color: Color.black.opacity(0.2), radius: 6, x: 0, y: 3)
                    } else {
                        Image(systemName: "app.dashed")
                            .resizable()
                            .frame(width: 64, height: 64)
                            .foregroundColor(.gray)
                    }
                    
                    Text("\(appName)")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundColor(.primary)
                    
                    Text("This application is locked")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.secondary)
                }
                
                // Passcode Input Box
                VStack(spacing: 12) {
                    SecureField("Enter Passcode", text: $passcode)
                        .textFieldStyle(PlainTextFieldStyle())
                        .font(.system(size: 16, weight: .semibold, design: .monospaced))
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 10)
                        .padding(.horizontal, 16)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(Color(NSColor.textBackgroundColor).opacity(0.5))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(Color.primary.opacity(0.15), lineWidth: 1)
                                )
                        )
                        .frame(width: 220)
                        .focused($isFieldFocused)
                        .onSubmit {
                            validatePasscode()
                        }
                    
                    if let error = errorMessage {
                        Text(error)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.red)
                            .transition(.opacity)
                    }
                }
                .offset(x: shakeOffset)
                
                // Action Buttons
                HStack(spacing: 20) {
                    Button(action: {
                        lockerService.cancelLock()
                    }) {
                        Text("Cancel")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 16)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.primary.opacity(0.05))
                            )
                    }
                    .buttonStyle(PlainButtonStyle())
                    
                    if lockerService.useTouchID {
                        Button(action: {
                            triggerTouchID()
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: "touchid")
                                Text("Touch ID")
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 16)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.accentColor)
                            )
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
                .padding(.bottom, 10)
            }
            .padding(40)
            .background(
                RoundedRectangle(cornerRadius: 24)
                    .fill(Color(NSColor.windowBackgroundColor).opacity(0.75))
                    .overlay(
                        RoundedRectangle(cornerRadius: 24)
                            .stroke(Color.white.opacity(0.15), lineWidth: 1.5)
                    )
            )
            .shadow(color: Color.black.opacity(0.25), radius: 20, x: 0, y: 10)
            .frame(width: 420)
        }
        .onAppear {
            isFieldFocused = true
            
            // Automatically prompt for Touch ID if enabled
            if lockerService.useTouchID {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    triggerTouchID()
                }
            }
        }
    }
    
    // MARK: - Authentication Methods
    
    private func validatePasscode() {
        let savedPasscode = KeychainHelper.getPasscode()
        
        // If no passcode is set, let them in but warn them
        if savedPasscode == nil {
            lockerService.unlockCurrentApp()
            return
        }
        
        if passcode == savedPasscode {
            errorMessage = nil
            lockerService.unlockCurrentApp()
        } else {
            // Failed passcode entry
            errorMessage = "Incorrect Passcode"
            passcode = ""
            shake()
        }
    }
    
    private func triggerTouchID() {
        guard !isAuthenticatingWithTouchID else { return }
        isAuthenticatingWithTouchID = true
        
        let context = LAContext()
        var error: NSError?
        
        // Check if biometrics or password authentication is possible
        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock \(appName)") { success, authError in
                DispatchQueue.main.async {
                    self.isAuthenticatingWithTouchID = false
                    if success {
                        self.lockerService.unlockCurrentApp()
                    } else {
                        // User clicked cancel or failed
                        if let error = authError as? LAError {
                            if error.code != .userCancel && error.code != .appCancel {
                                self.errorMessage = "Touch ID authentication failed"
                            }
                        }
                    }
                }
            }
        } else {
            isAuthenticatingWithTouchID = false
            self.errorMessage = "Touch ID not available"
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

// Helper NSViewRepresentable for macOS Visual Effect View
struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode
    
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }
    
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
