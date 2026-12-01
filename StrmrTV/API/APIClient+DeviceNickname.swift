import Foundation

/// This device's nickname on the server (`/api/clients/{id}`), shown in the admin device list
/// and Active Streams. Settings on both iPhone and tvOS edit it.
extension APIClient {
    private struct ClientRecord: Decodable { let nickname: String? }

    /// This device's nickname on the server; nil when none is set (or the server can't say).
    func deviceNickname() async -> String? {
        let client: ClientRecord? = try? await send("GET", "/api/clients/\(Self.segment(Config.clientID))",
                                                    promptOnLock: false, timeout: 10)
        return client?.nickname.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Sets (or, with an empty name, clears) this device's nickname; returns the saved one. The
    /// device is registered when a profile opens, so this updates its record.
    func setDeviceNickname(_ name: String) async throws -> String? {
        let client: ClientRecord = try await send("PUT", "/api/clients/\(Self.segment(Config.clientID))",
                                                  jsonObject: ["nickname": name])
        return client.nickname.flatMap { $0.isEmpty ? nil : $0 }
    }
}
