import CryptoKit
import Foundation

/// Preserves aesgcm1's 32-byte key and nonce(12) + ciphertext + tag(16) format.
enum AppleContentCrypto {
  enum InputError: Error {
    case invalidKey
    case invalidPayload
  }

  static func newKey() -> Data {
    SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
  }

  static func seal(_ clear: Data, key: Data, aad: Data) throws -> Data {
    guard key.count == 32 else { throw InputError.invalidKey }
    let box = try AES.GCM.seal(clear, using: SymmetricKey(data: key), authenticating: aad)
    guard let combined = box.combined else { throw InputError.invalidPayload }
    return combined
  }

  static func open(_ combined: Data, key: Data, aad: Data) throws -> Data {
    guard key.count == 32 else { throw InputError.invalidKey }
    guard combined.count >= 28 else { throw InputError.invalidPayload }
    return try AES.GCM.open(
      AES.GCM.SealedBox(combined: combined),
      using: SymmetricKey(data: key),
      authenticating: aad
    )
  }
}
