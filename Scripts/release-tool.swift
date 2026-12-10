// 2fold's release helper (2fold's, carried over): the release key, its signatures, and latest.json.
// From the 2fold folder: swift Scripts/release-tool.swift <command>. release.sh uses it.
//
//   create-key       make the release key and keep it in this Mac's Keychain (an item called
//                    "2fold release key"); prints its public half, which goes into
//                    Resources/Info.plist as TwofoldUpdatePublicKey. Refuses if one exists.
//   public-key       print the public half of the key in the Keychain (--previous: of the
//                    previous key, while there is one)
//   backup-key       put the key on the clipboard, to paste into a password manager
//   restore-key      store a key from the clipboard in this Mac's Keychain (a new Mac)
//   rotate-key       replace the key with a new one: the old one stays in the Keychain as the
//                    previous key ("2fold release key (previous)"), and the new one's public
//                    half is printed for Resources/Info.plist. release.sh signs the next
//                    version with the previous key, which the copies out there trust; that
//                    version carries the new public half, so from then on 2fold takes only the
//                    new key.
//   forget-previous-key
//                    delete the previous key, once that version is out to everyone
//   feed --version V --zip Z --url U --notes N --minimum-macos M --out O
//                    sign the zip, check the signature against the key the installed copies
//                    trust (Info.plist's, or --public-key K), and write latest.json (notes: a
//                    file whose "- " lines are what's new). --previous-key signs with the
//                    previous key; it needs --public-key.
//
// The private key is never printed and never written to a file: it stays in the Keychain, and
// is on the clipboard only during backup-key and restore-key. Tests use `--key-file <path>`
// with a throwaway key instead of the Keychain.

import AppKit
import CryptoKit
import Foundation
import Security

let service = "2fold release key"
let account = "release"
let previousAccount = "previous"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("release-tool: \(message)\n".utf8))
    exit(1)
}

var arguments = Array(CommandLine.arguments.dropFirst())
let command = arguments.isEmpty ? "" : arguments.removeFirst()

func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

func required(_ name: String) -> String {
    guard let value = option(name) else { fail("\(command) needs \(name)") }
    return value
}

// MARK: The key

/// A key in the Keychain: the release key, or (`previousAccount`) the one before it.
func keychainKey(_ which: String = account) -> Curve25519.Signing.PrivateKey? {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: which,
        kSecReturnData as String: true,
        kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = result as? Data else { fail("the Keychain said \(status)") }
    return privateKey(fromBase64: String(decoding: data, as: UTF8.self))
}

func storeInKeychain(_ key: Curve25519.Signing.PrivateKey, as which: String = account) {
    let isPrevious = which == previousAccount
    let item: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: which,
        kSecAttrLabel as String: isPrevious ? "\(service) (previous)" : service,
        kSecAttrComment as String: isPrevious
            ? "The release key before the last rotate-key: it signs the one version that moves 2fold to the new key. forget-previous-key deletes it."
            : "Signs 2fold's updates (Scripts/release-tool.swift). Keep a copy in a password manager.",
        kSecValueData as String: Data(key.rawRepresentation.base64EncodedString().utf8),
    ]
    let status = SecItemAdd(item as CFDictionary, nil)
    guard status == errSecSuccess else { fail("the Keychain didn't take the key (\(status))") }
}

/// Puts a new key in the place of the release key.
func replaceInKeychain(_ key: Curve25519.Signing.PrivateKey) {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: account,
    ]
    let change: [String: Any] = [kSecValueData as String: Data(key.rawRepresentation.base64EncodedString().utf8)]
    let status = SecItemUpdate(query as CFDictionary, change as CFDictionary)
    guard status == errSecSuccess else { fail("the Keychain didn't take the new key (\(status)); the release key is unchanged") }
}

func privateKey(fromBase64 text: String) -> Curve25519.Signing.PrivateKey {
    guard let data = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) else {
        fail("that isn't a 2fold release key")
    }
    return key
}

/// The key to sign with: the Keychain's (its previous one with --previous-key), or a test key file.
func signingKey() -> Curve25519.Signing.PrivateKey {
    if let path = option("--key-file") {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { fail("can't read \(path)") }
        return privateKey(fromBase64: text)
    }
    if arguments.contains("--previous-key") {
        guard let key = keychainKey(previousAccount) else {
            fail("there is no previous release key in this Mac's Keychain (rotate-key keeps one)")
        }
        return key
    }
    guard let key = keychainKey() else {
        fail("there is no release key in this Mac's Keychain (create-key, or restore-key on a new Mac)")
    }
    return key
}

/// The public key the installed copies trust: the one given with --public-key, or the one 2fold
/// carries (Resources/Info.plist).
func appPublicKey() -> String? {
    if let given = option("--public-key") { return given }
    let info = NSDictionary(contentsOfFile: "Resources/Info.plist")
    return info?["TwofoldUpdatePublicKey"] as? String
}

func publicText(_ key: Curve25519.Signing.PrivateKey) -> String {
    key.publicKey.rawRepresentation.base64EncodedString()
}

// MARK: Commands

switch command {
case "create-key":
    let key = Curve25519.Signing.PrivateKey()
    if let path = option("--key-file") {
        guard !FileManager.default.fileExists(atPath: path) else { fail("\(path) exists already") }
        FileManager.default.createFile(atPath: path, contents: Data(key.rawRepresentation.base64EncodedString().utf8),
                                       attributes: [.posixPermissions: 0o600])
    } else {
        if keychainKey() != nil { fail("this Mac's Keychain has a release key already; nothing changed") }
        storeInKeychain(key)
    }
    print(publicText(key))

case "public-key":
    if arguments.contains("--previous") {
        guard let key = keychainKey(previousAccount) else { fail("there is no previous release key in this Mac's Keychain") }
        print(publicText(key))
    } else {
        print(publicText(signingKey()))
    }

case "backup-key":
    let key = signingKey()
    let board = NSPasteboard.general
    board.clearContents()
    board.setString(key.rawRepresentation.base64EncodedString(), forType: .string)
    // Asks clipboard managers not to keep a copy.
    board.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
    print("The release key is on the clipboard. Paste it into your password manager now, then copy something else.")

case "restore-key":
    guard let text = NSPasteboard.general.string(forType: .string) else { fail("the clipboard holds no text") }
    let key = privateKey(fromBase64: text)
    if keychainKey() != nil { fail("this Mac's Keychain has a release key already; nothing changed") }
    if let expected = appPublicKey(), expected != publicText(key) {
        fail("that key doesn't match the public key in Resources/Info.plist; nothing changed")
    }
    storeInKeychain(key)
    NSPasteboard.general.clearContents()
    print("Stored the release key in this Mac's Keychain (and cleared the clipboard).")

case "rotate-key":
    guard let old = keychainKey() else { fail("there is no release key in this Mac's Keychain to replace") }
    if keychainKey(previousAccount) != nil {
        fail("this Mac's Keychain still holds a previous release key: publish the version that moves to the newer key and run forget-previous-key first. Nothing changed.")
    }
    storeInKeychain(old, as: previousAccount)
    guard keychainKey(previousAccount)?.rawRepresentation == old.rawRepresentation else {
        fail("the old key didn't read back as the previous key; the release key is unchanged")
    }
    let new = Curve25519.Signing.PrivateKey()
    replaceInKeychain(new)
    guard keychainKey()?.rawRepresentation == new.rawRepresentation else {
        fail("the new key didn't read back; the old one is kept as the previous key")
    }
    FileHandle.standardError.write(Data(("Made a new release key. The old one stays in the Keychain as the previous key until "
        + "forget-previous-key.\nThe new public half, for Resources/Info.plist (TwofoldUpdatePublicKey):\n").utf8))
    print(publicText(new))

case "forget-previous-key":
    guard keychainKey(previousAccount) != nil else { fail("there is no previous release key in this Mac's Keychain") }
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: previousAccount,
    ]
    let status = SecItemDelete(query as CFDictionary)
    guard status == errSecSuccess else { fail("the Keychain didn't delete it (\(status))") }
    print("Deleted the previous release key from this Mac's Keychain.")

case "feed":
    let version = required("--version")
    let zipPath = required("--zip")
    let url = required("--url")
    let minimum = required("--minimum-macos")
    let out = required("--out")
    guard let zip = FileManager.default.contents(atPath: zipPath) else { fail("can't read \(zipPath)") }
    guard let notesText = try? String(contentsOfFile: required("--notes"), encoding: .utf8) else { fail("can't read the notes") }
    let notes = notesText.split(separator: "\n").filter { $0.hasPrefix("- ") }.map { String($0.dropFirst(2)) }
    guard !notes.isEmpty else { fail("the notes have no \"- \" lines") }
    if arguments.contains("--previous-key"), option("--public-key") == nil {
        fail("--previous-key needs --public-key: the key the copies out there trust")
    }

    let key = signingKey()
    guard let expected = appPublicKey() else { fail("Resources/Info.plist has no TwofoldUpdatePublicKey") }
    guard publicText(key) == expected else {
        fail("the signing key isn't the one the installed copies trust: 2fold would refuse this update")
    }
    let signature = try key.signature(for: zip)
    guard key.publicKey.isValidSignature(signature, for: zip) else { fail("the new signature doesn't check out") }

    let digest = SHA256.hash(data: zip).map { String(format: "%02x", $0) }.joined()
    let date = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
    let feed: [String: Any] = [
        "version": version,
        "date": date,
        "minimumSystemVersion": minimum,
        "notes": notes,
        "mac": [
            "url": url,
            "sha256": digest,
            "size": zip.count,
            "signature": signature.base64EncodedString(),
        ] as [String: Any],
    ]
    let json = try JSONSerialization.data(withJSONObject: feed, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    guard FileManager.default.createFile(atPath: out, contents: json + Data("\n".utf8)) else { fail("can't write \(out)") }
    print("Wrote \(out): 2fold \(version), \(zip.count) bytes, SHA-256 \(digest.prefix(12))…, signed")

default:
    fail("commands: create-key, public-key, backup-key, restore-key, rotate-key, forget-previous-key, feed (see the top of this file)")
}
