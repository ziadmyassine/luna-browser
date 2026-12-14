//
//  Aria2Secret.swift
//  Luna
//
//  The RPC secret for Send Link to Motrix / aria2, as a generic password in
//  the login Keychain. Not `CredentialStore`: that holds website logins and
//  lists every item it holds in Settings › Passwords. Local only, never
//  synchronizable: the secret belongs to an app on this Mac.
//

import Foundation
import Security

enum Aria2Secret {

    static let service = "Luna download manager RPC secret"
    private static let account = "aria2"

    static func read(service: String = service) -> String? {
        var query = base(service)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let secret = String(data: data, encoding: .utf8), !secret.isEmpty
        else { return nil }
        return secret
    }

    /// Whether one is saved, without reading it: the data is what the
    /// Keychain guards with the saving app's signature, so a read from a build
    /// signed differently can stop to ask for the login password.
    static func exists(service: String = service) -> Bool {
        var query = base(service)
        query[kSecReturnAttributes as String] = true
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    /// An empty secret removes the item.
    @discardableResult
    static func write(_ secret: String, service: String = service) -> Bool {
        guard !secret.isEmpty else {
            let status = SecItemDelete(base(service) as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let data = Data(secret.utf8)
        let update = SecItemUpdate(base(service) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return true }
        guard update == errSecItemNotFound else { return false }
        var add = base(service)
        add[kSecValueData as String] = data
        add[kSecAttrLabel as String] = service
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    private static func base(_ service: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any
        ]
    }
}
