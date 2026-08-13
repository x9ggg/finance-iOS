import Foundation
import Security

struct AgentCredentialStatus: Equatable {
    var exists: Bool
    var mask: String?

    var displayValue: String {
        if exists, let mask, !mask.isEmpty { return mask }
        return "未设置"
    }
}

enum AgentCredentialStoreError: Error, Equatable {
    case emptySecret
    case persistFailed(OSStatus)
    case deleteFailed(OSStatus)
    case missing
    case unreadable
}

enum AgentCredentialStore {
    static let serviceName = "com.nineofour.finance.agent.credential"

    static func accountName(for kind: ProviderKind) -> String {
        "api-key.\(kind.rawValue)"
    }

    static func status(for kind: ProviderKind) -> AgentCredentialStatus {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountName(for: kind),
            kSecReturnAttributes as String: true,
            kSecReturnData as String: false,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let attributes = item as? [String: Any] else {
            return AgentCredentialStatus(exists: false, mask: nil)
        }
        let mask = attributes[kSecAttrLabel as String] as? String
        return AgentCredentialStatus(exists: true, mask: mask?.isEmpty == false ? mask : nil)
    }

    static func save(_ secret: String, for kind: ProviderKind) throws {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AgentCredentialStoreError.emptySecret }

        let base = baseQuery(for: kind)
        SecItemDelete(base as CFDictionary)

        var add = base
        add[kSecValueData as String] = Data(trimmed.utf8)
        add[kSecAttrLabel as String] = MaskSecret.mask(trimmed)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw AgentCredentialStoreError.persistFailed(status)
        }
    }

    static func delete(for kind: ProviderKind) throws {
        let status = SecItemDelete(baseQuery(for: kind) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AgentCredentialStoreError.deleteFailed(status)
        }
    }

    static func authorize(_ request: inout URLRequest, for kind: ProviderKind) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountName(for: kind),
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { throw AgentCredentialStoreError.missing }
        guard let data = item as? Data, let secret = String(data: data, encoding: .utf8) else {
            throw AgentCredentialStoreError.unreadable
        }
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AgentCredentialStoreError.unreadable }
        request.setValue("Bearer \(trimmed)", forHTTPHeaderField: "Authorization")
    }

    private static func baseQuery(for kind: ProviderKind) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountName(for: kind),
        ]
    }
}
