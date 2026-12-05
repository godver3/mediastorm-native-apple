import SwiftUI

/// The admin page's "Identify" button (`POST /api/clients/{id}/ping`) queues a ping that the
/// server keeps for 30 s and hands out once. While Settings is open this polls for it, as the
/// Expo app did, and shows an alert so the user can tell which device they pressed it for.
extension APIClient {
    private struct PingCheck: Decodable { let ping: Bool }

    /// Whether the admin page pinged this device; the server clears the ping on read.
    func checkIdentifyPing() async -> Bool {
        let result: PingCheck? = try? await send("GET", "/api/clients/\(Self.segment(Config.clientID))/ping",
                                                 promptOnLock: false, timeout: 10)
        return result?.ping ?? false
    }
}

private struct IdentifyPingAlert: ViewModifier {
    @State private var received = false

    func body(content: Content) -> some View {
        content
            .task {
                while !Task.isCancelled {
                    if await APIClient.shared.checkIdentifyPing() { received = true }
                    try? await Task.sleep(for: .seconds(3))
                }
            }
            .alert("Ping Received", isPresented: $received) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("This is the device you identified from the admin page.")
            }
    }
}

extension View {
    /// Polls for the admin page's Identify ping while this view is on screen and shows an alert.
    func identifyPingAlert() -> some View { modifier(IdentifyPingAlert()) }
}
