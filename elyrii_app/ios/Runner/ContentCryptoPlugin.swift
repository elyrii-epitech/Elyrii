import Flutter
import Foundation

final class ContentCryptoPlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.elyrii/content_crypto", binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(ContentCryptoPlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "newKey" {
      result(FlutterStandardTypedData(bytes: AppleContentCrypto.newKey()))
      return
    }
    guard call.method == "seal" || call.method == "open" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let arguments = call.arguments as? [String: Any],
      let data = arguments["data"] as? FlutterStandardTypedData,
      let key = arguments["key"] as? FlutterStandardTypedData,
      let aad = arguments["aad"] as? FlutterStandardTypedData
    else {
      result(FlutterError(
        code: "CONTENT_CRYPTO_INVALID_INPUT", message: "Invalid content encryption input", details: nil
      ))
      return
    }
    do {
      let output = try call.method == "seal"
        ? AppleContentCrypto.seal(data.data, key: key.data, aad: aad.data)
        : AppleContentCrypto.open(data.data, key: key.data, aad: aad.data)
      result(FlutterStandardTypedData(bytes: output))
    } catch {
      // Do not expose keys, plaintext, ciphertext or authentication details.
      result(FlutterError(code: "CONTENT_CRYPTO_FAILED", message: "Content encryption failed", details: nil))
    }
  }
}
