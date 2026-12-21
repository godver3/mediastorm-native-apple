import SwiftUI
import UIKit

/// Settings › This Device › Device Name: the nickname the server shows for this device in the
/// admin device list and Active Streams. Selecting it opens the keyboard; the name saves on Done or when the
/// field loses focus. An empty name clears
/// the nickname, so the server falls back to the device's own name.
struct DeviceNameRow: View {
    @State private var saved: String?
    @State private var text = ""
    @State private var status: String?
    @FocusState private var focused: Bool
    @State private var loaded = false

    var body: some View {
        TextField("Device Name", text: $text, prompt: Text(UIDevice.current.name))
            .autocorrectionDisabled()
            .textInputAutocapitalization(.words)
            .focused($focused)
            .onSubmit(save)
            // Leaving the keyboard with Menu commits the text without submitting it.
            .onChange(of: focused) { _, isFocused in if !isFocused { save() } }
            // Saves a moment after the keyboard closes even if focus stays on the field.
            .task(id: text) {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled, loaded { save() }
            }
            .accessibilityHint(Text("Names this device in the server's device list and Active Streams"))
            .task {
                saved = await APIClient.shared.deviceNickname()
                text = saved ?? ""
                loaded = true
            }
        if let status {
            Text(status).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func save() {
        let value = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        text = value
        guard loaded, value != (saved ?? "") else { return }
        status = String(localized: "Saving…")
        Task {
            do {
                saved = try await APIClient.shared.setDeviceNickname(value)
                text = saved ?? ""
                status = String(localized: "device.name.saved", defaultValue: "Saved")
            } catch {
                status = error.localizedDescription
            }
        }
    }
}
