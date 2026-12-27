import Flutter
import UIKit
import UniformTypeIdentifiers

/// Channel `timetrack/backup`: saves a backup through the share sheet and reads one back from the Files app.
final class BackupPlugin: NSObject, FlutterPlugin, UIDocumentPickerDelegate {
  private var pending: FlutterResult?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "timetrack/backup", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(BackupPlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "share":
      guard let args = call.arguments as? [String: Any], let name = args["name"] as? String,
        let text = args["text"] as? String
      else {
        result(FlutterError(code: "args", message: "bad arguments", details: nil))
        return
      }
      share(name: name, text: text, result)
    case "pick":
      pick(result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap { $0.windows }
    var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
    while let next = top?.presentedViewController { top = next }
    return top
  }

  /// Answers true once the file was saved or sent, false if the sheet was closed.
  private func share(name: String, text: String, _ result: @escaping FlutterResult) {
    guard let top = topViewController() else {
      result(FlutterError(code: "ui", message: "no window", details: nil))
      return
    }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    do {
      try text.write(to: url, atomically: true, encoding: .utf8)
    } catch {
      result(FlutterError(code: "io", message: error.localizedDescription, details: nil))
      return
    }
    let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = top.view
    var answered = false
    sheet.completionWithItemsHandler = { _, completed, _, error in
      // The sheet stays open after a cancelled action; answer when it is done.
      if answered { return }
      answered = true
      try? FileManager.default.removeItem(at: url)
      if let error {
        result(FlutterError(code: "share", message: error.localizedDescription, details: nil))
      } else {
        result(completed)
      }
    }
    top.present(sheet, animated: true)
  }

  /// Answers the file's text, or nil if nothing was picked.
  private func pick(_ result: @escaping FlutterResult) {
    guard pending == nil, let top = topViewController() else {
      result(FlutterError(code: "ui", message: "cannot open the file picker", details: nil))
      return
    }
    pending = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: true)
    picker.delegate = self
    top.present(picker, animated: true)
  }

  private func answer(_ value: Any?) {
    pending?(value)
    pending = nil
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let url = urls.first else {
      answer(nil)
      return
    }
    do {
      answer(try String(contentsOf: url, encoding: .utf8))
    } catch {
      answer(FlutterError(code: "io", message: error.localizedDescription, details: nil))
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    answer(nil)
  }
}
