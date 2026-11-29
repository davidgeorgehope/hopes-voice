import CryptoKit
import Foundation
import LocalAuthentication
import Security

/// 4-digit caregiver PIN helpers. The PIN itself is never logged or written to a backup.
enum CaregiverPIN {
    static let length = 4
    static let maxAttempts = 5

    static func isValid(_ pin: String) -> Bool {
        pin.count == length && pin.allSatisfy(\.isNumber)
    }

    static func hash(_ pin: String, salt: Data) -> Data {
        var hasher = SHA256()
        hasher.update(data: salt)
        hasher.update(data: Data(pin.utf8))
        return Data(hasher.finalize())
    }

    struct Record: Codable, Equatable, Sendable {
        var salt: Data
        var hash: Data

        static func make(pin: String) -> Record {
            var salt = Data(count: 16)
            salt.withUnsafeMutableBytes { raw in
                guard let base = raw.baseAddress else { return }
                _ = SecRandomCopyBytes(kSecRandomDefault, 16, base)
            }
            return Record(salt: salt, hash: CaregiverPIN.hash(pin, salt: salt))
        }

        func matches(_ pin: String) -> Bool {
            let candidate = CaregiverPIN.hash(pin, salt: salt)
            return Self.equal(candidate, hash)
        }

        /// Constant-time compare so a guess cannot be timed digit by digit.
        private static func equal(_ a: Data, _ b: Data) -> Bool {
            guard a.count == b.count else { return false }
            var acc: UInt8 = 0
            for (x, y) in zip(a, b) { acc |= x ^ y }
            return acc == 0
        }
    }
}

protocol PINStoring: AnyObject {
    func read() throws -> Data?
    func write(_ data: Data) throws
    func delete() throws
}

/// In-memory store for tests. Never used in the running app.
final class MemoryPINStore: PINStoring {
    private var data: Data?
    init(data: Data? = nil) { self.data = data }
    func read() throws -> Data? { data }
    func write(_ data: Data) throws { self.data = data }
    func delete() throws { data = nil }
}

/// PIN record lives in the Keychain on this device only, and is not included in iCloud or app backups.
final class KeychainPINStore: PINStoring {
    static let service = "app.hopesvoice.caregiverPIN"
    static let account = "pin"
    let service: String
    let account: String

    init(service: String = KeychainPINStore.service, account: String = KeychainPINStore.account) {
        self.service = service
        self.account = account
    }

    func read() throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw PINStoreError.keychain(status) }
        return item as? Data
    }

    func write(_ data: Data) throws {
        try delete()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw PINStoreError.keychain(status) }
    }

    func delete() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status == errSecSuccess || status == errSecItemNotFound { return }
        throw PINStoreError.keychain(status)
    }
}

enum PINStoreError: Error {
    case keychain(OSStatus)
}

protocol DeviceOwnerUnlocking {
    func unlock(reason: String) async -> Bool
}

struct LiveDeviceOwnerUnlock: DeviceOwnerUnlocking {
    func unlock(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return false
        }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }
}

struct StubDeviceOwnerUnlock: DeviceOwnerUnlocking {
    var succeeds: Bool
    func unlock(reason: String) async -> Bool { succeeds }
}

enum CaregiverUnlockResult: Equatable {
    case unlocked
    case needsPIN
}

enum CaregiverPINResult: Equatable {
    case ok
    case wrong(remaining: Int)
    case lockedOut
}

enum CaregiverPINChallenge: Equatable, Identifiable {
    case unlock
    case create
    case change
    case remove

    var id: String {
        switch self {
        case .unlock: return "unlock"
        case .create: return "create"
        case .change: return "change"
        case .remove: return "remove"
        }
    }
}
