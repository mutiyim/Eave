import SwiftUI

struct SettingsTabView: View {
    @ObservedObject var launchAtLogin: LaunchAtLoginService

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "power")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Launch at login")
                        .font(.system(size: 13, weight: .semibold))
                    Text(launchAtLogin.needsApproval
                         ? "Waiting for approval in System Settings"
                         : "Start Eave automatically when you log in")
                        .font(.system(size: 11))
                        .foregroundStyle(launchAtLogin.needsApproval ? .yellow : .white.opacity(0.5))
                }
                Spacer(minLength: 8)
                if launchAtLogin.needsApproval {
                    PillButton(title: "Open", symbol: nil, tint: .yellow, action: launchAtLogin.openLoginItemsSettings)
                }
                IslandSwitch(isOn: launchAtLogin.isEnabled) { launchAtLogin.setEnabled($0) }
            }
            if let error = launchAtLogin.lastError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red.opacity(0.8))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            HStack {
                Text("Eave \(version)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.35))
                Spacer()
                PillButton(title: "Quit Eave", symbol: "xmark", tint: .white) {
                    NSApp.terminate(nil)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .onAppear(perform: launchAtLogin.refresh)
    }
}

/// A small on/off switch drawn in SwiftUI, matching the island's style.
struct IslandSwitch: View {
    let isOn: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        Button { onChange(!isOn) } label: {
            Capsule()
                .fill(isOn ? Color.green : Color.white.opacity(0.2))
                .frame(width: 34, height: 20)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle().fill(Color.white).padding(2)
                        .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
                }
                .animation(.snappy(duration: 0.2), value: isOn)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Launch at login")
        .accessibilityValue(isOn ? "On" : "Off")
    }
}
