import Foundation
import Combine

public enum SMSDirection: String, Codable {
    case incoming
    case outgoing
}

public struct SyncedSMS: Identifiable, Codable, Equatable {
    public var id: String
    public var address: String
    public var body: String
    public var timestamp: Int64
    public var direction: SMSDirection
    public var status: String
    public var isRead: Bool
    public var requestID: String?

    public var date: Date { Date(timeIntervalSince1970: Double(timestamp) / 1000) }
}

public struct SMSConversation: Identifiable {
    public let address: String
    public let messages: [SyncedSMS]
    public var id: String { address }
    public var latest: SyncedSMS? { messages.max { $0.timestamp < $1.timestamp } }
}

public final class SMSStore: ObservableObject {
    public static let shared = SMSStore()

    @Published public private(set) var messages: [SyncedSMS] = []
    @Published public private(set) var isSyncing = false
    @Published public private(set) var syncError: String?

    private var stagedMessages: [SyncedSMS] = []
    private var expectedChunks = 0
    private let fileURL: URL

    private init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhoneBridge", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("sms-history.json")
        load()
    }

    public var conversations: [SMSConversation] {
        let grouped = Dictionary(grouping: messages, by: { $0.address })
        return grouped.map { SMSConversation(address: $0.key, messages: $0.value.sorted { $0.timestamp < $1.timestamp }) }
            .sorted { ($0.latest?.timestamp ?? 0) > ($1.latest?.timestamp ?? 0) }
    }

    public func messages(for address: String) -> [SyncedSMS] {
        messages.filter { $0.address == address }.sorted { $0.timestamp < $1.timestamp }
    }

    public func requestHistory() {
        guard BLEClient.shared.isConnected else {
            syncError = "اتصال بلوتوث برقرار نیست"
            return
        }
        syncError = nil
        isSyncing = true
        BLEClient.shared.sendCommand(["cmd": "REQUEST_SMS_HISTORY"])
    }

    public func process(_ event: [String: Any]) {
        guard let type = event["type"] as? String else { return }
        switch type {
        case "SMS_HISTORY_BEGIN":
            expectedChunks = event["totalChunks"] as? Int ?? 0
            stagedMessages.removeAll(keepingCapacity: true)
            isSyncing = true
            syncError = nil
        case "SMS_HISTORY_CHUNK":
            guard let items = event["items"] as? [[String: Any]] else { return }
            stagedMessages.append(contentsOf: items.compactMap(Self.decode))
        case "SMS_HISTORY_COMPLETE":
            finishSync()
        case "SMS_HISTORY_ERROR":
            isSyncing = false
            syncError = event["error"] as? String ?? "همگام‌سازی پیامک ناموفق بود"
        case "SMS_INCOMING":
            let timestamp = (event["timestamp"] as? Int64) ?? Int64(Date().timeIntervalSince1970 * 1000)
            let address = (event["sender"] as? String) ?? "ناشناس"
            let body = (event["body"] as? String) ?? ""
            upsert(SyncedSMS(
                id: (event["id"] as? String) ?? "live-\(UUID().uuidString)",
                address: address,
                body: body,
                timestamp: timestamp < 10_000_000_000 ? timestamp * 1000 : timestamp,
                direction: .incoming,
                status: "received",
                isRead: false,
                requestID: nil
            ))
        case "SMS_SEND_RESULT":
            let requestID = event["requestId"] as? String ?? ""
            let success = event["success"] as? Bool ?? false
            let error = event["error"] as? String
            resolve(requestID: requestID, success: success, error: error)
        default:
            break
        }
    }

    public func addOutgoingPending(address: String, body: String, requestID: String) {
        upsert(SyncedSMS(
            id: "pending-\(requestID)",
            address: address,
            body: body,
            timestamp: Int64(Date().timeIntervalSince1970 * 1000),
            direction: .outgoing,
            status: "pending",
            isRead: true,
            requestID: requestID
        ))
    }

    private func resolve(requestID: String, success: Bool, error: String?) {
        guard let index = messages.firstIndex(where: { $0.requestID == requestID }) else { return }
        messages[index].status = success ? "submitted" : "failed"
        if !success, let error, !error.isEmpty { syncError = error }
        save()
    }

    private func finishSync() {
        let remoteIDs = Set(stagedMessages.map(\.id))
        let pending = messages.filter { $0.status == "pending" || $0.status == "failed" }
            .filter { !remoteIDs.contains($0.id) }
        messages = (stagedMessages + pending).sorted { $0.timestamp > $1.timestamp }
        stagedMessages.removeAll(keepingCapacity: false)
        expectedChunks = 0
        isSyncing = false
        save()
    }

    private func upsert(_ message: SyncedSMS) {
        if let index = messages.firstIndex(where: { $0.id == message.id }) {
            messages[index] = message
        } else if message.direction == .incoming,
                  let duplicate = messages.firstIndex(where: {
                      $0.direction == .incoming && $0.address == message.address && $0.body == message.body && abs($0.timestamp - message.timestamp) < 20_000
                  }) {
            messages[duplicate] = message
        } else {
            messages.append(message)
        }
        messages.sort { $0.timestamp > $1.timestamp }
        save()
    }

    private static func decode(_ json: [String: Any]) -> SyncedSMS? {
        guard let id = json["id"] as? String,
              let address = json["address"] as? String,
              let body = json["body"] as? String else { return nil }
        let rawTimestamp = (json["timestamp"] as? Int64) ?? 0
        return SyncedSMS(
            id: "android-\(id)",
            address: address,
            body: body,
            timestamp: rawTimestamp < 10_000_000_000 ? rawTimestamp * 1000 : rawTimestamp,
            direction: (json["direction"] as? String).flatMap(SMSDirection.init(rawValue:)) ?? .incoming,
            status: json["status"] as? String ?? "sent",
            isRead: json["read"] as? Bool ?? false,
            requestID: nil
        )
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let loaded = try? JSONDecoder().decode([SyncedSMS].self, from: data) else { return }
        messages = loaded.sorted { $0.timestamp > $1.timestamp }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(messages) else { return }
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUnlessOpen])
    }
}
