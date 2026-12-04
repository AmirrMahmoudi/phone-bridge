import CryptoKit
import Foundation
import Security

/// Per-connection AES-GCM channel. The fresh Android challenge scopes keys and replay counters to one BLE session.
final class SecureSession {
    let sessionID: String
    let challenge: String
    private var inboundSequences: [String: UInt64] = ["i2a": 0, "a2i": 0]
    private var outboundSequences: [String: UInt64] = ["i2a": 0, "a2i": 0]
    private let keys: [String: SymmetricKey]

    init?(pairingKey: Data, challenge: String) {
        guard let challengeData = Self.decodeBase64URL(challenge), challengeData.count == 32 else { return nil }
        self.sessionID = challenge
        self.challenge = challenge
        let salt = challengeData
        let inputKey = SymmetricKey(data: pairingKey)
        self.keys = [
            "i2a": HKDF<SHA256>.deriveKey(
                inputKeyMaterial: inputKey,
                salt: salt,
                info: Data("PhoneBridge/1/i2a".utf8),
                outputByteCount: 32
            ),
            "a2i": HKDF<SHA256>.deriveKey(
                inputKeyMaterial: inputKey,
                salt: salt,
                info: Data("PhoneBridge/1/a2i".utf8),
                outputByteCount: 32
            )
        ]
    }

    static func decodePairingCode(_ code: String) -> Data? {
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        guard let data = Data(base64Encoded: normalized + String(repeating: "=", count: (4 - normalized.count % 4) % 4)),
              data.count == 32 else { return nil }
        return data
    }

    static func encodeBase64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func decodeBase64URL(_ value: String) -> Data? {
        let normalized = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: normalized + String(repeating: "=", count: (4 - normalized.count % 4) % 4))
    }

    func seal(_ payload: [String: Any], direction: String) -> Data? {
        guard let key = keys[direction],
              let plaintext = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        let sequence = (outboundSequences[direction] ?? 0) + 1
        outboundSequences[direction] = sequence
        do {
            let nonceData = Self.randomBytes(count: 12)
            let nonce = try AES.GCM.Nonce(data: nonceData)
            let sealed = try AES.GCM.seal(plaintext, using: key, nonce: nonce, authenticating: aad(direction, sequence: sequence))
            var ciphertextAndTag = sealed.ciphertext
            ciphertextAndTag.append(sealed.tag)
            let envelope: [String: Any] = [
                "type": "SECURE_FRAME",
                "version": 1,
                "sessionId": sessionID,
                "direction": direction,
                "sequence": sequence,
                "nonce": Self.encodeBase64URL(nonceData),
                "ciphertext": Self.encodeBase64URL(ciphertextAndTag)
            ]
            return try JSONSerialization.data(withJSONObject: envelope)
        } catch {
            return nil
        }
    }

    func open(_ envelope: [String: Any], expectedDirection: String) -> [String: Any]? {
        guard envelope["type"] as? String == "SECURE_FRAME",
              envelope["version"] as? Int == 1,
              envelope["sessionId"] as? String == sessionID,
              envelope["direction"] as? String == expectedDirection,
              let sequence = (envelope["sequence"] as? NSNumber)?.uint64Value,
              sequence > (inboundSequences[expectedDirection] ?? 0),
              let nonceString = envelope["nonce"] as? String,
              let nonceData = Self.decodeBase64URL(nonceString),
              let combined = Self.decodeBase64URL(envelope["ciphertext"] as? String ?? ""),
              combined.count >= 16,
              let key = keys[expectedDirection] else { return nil }
        do {
            let nonce = try AES.GCM.Nonce(data: nonceData)
            let ciphertext = combined.dropLast(16)
            let tag = combined.suffix(16)
            let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)
            let plaintext = try AES.GCM.open(box, using: key, authenticating: aad(expectedDirection, sequence: sequence))
            guard let result = try JSONSerialization.jsonObject(with: plaintext) as? [String: Any] else { return nil }
            inboundSequences[expectedDirection] = sequence
            return result
        } catch {
            return nil
        }
    }

    private func aad(_ direction: String, sequence: UInt64) -> Data {
        Data("PhoneBridge/1/\(sessionID)/\(direction)/\(sequence)".utf8)
    }

    private static func randomBytes(count: Int) -> Data {
        var data = Data(count: count)
        _ = data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, count, $0.baseAddress!) }
        return data
    }
}

/// Keychain-backed persistence for the high-entropy pairing secret.
enum PairingKeychain {
    private static let service = "com.personal.phonebridge"
    private static let account = "pairing-key-v1"

    static func load() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    static func save(_ key: Data) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = key
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}


