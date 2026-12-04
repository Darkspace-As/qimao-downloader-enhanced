import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, URLSessionDownloadDelegate {
  private struct Transfer {
    let destination: URL
    let reply: FlutterResult
  }
  private let transferID = (Bundle.main.bundleIdentifier ?? "lingmao") + ".book-transfer.v1"
  private var transfers: [Int: Transfer] = [:]
  private var finishedPaths: [Int: String] = [:]
  private var transferErrors: [Int: String] = [:]
  private var backgroundEvents: (() -> Void)?
  private var channel: FlutterMethodChannel?
  private var appearanceChannel: FlutterMethodChannel?
  private var assertion: UIBackgroundTaskIdentifier = .invalid

  private lazy var session: URLSession = {
    let config = URLSessionConfiguration.background(withIdentifier: transferID)
    config.isDiscretionary = false
    config.sessionSendsLaunchEvents = true
    config.timeoutIntervalForResource = 3600
    return URLSession(configuration: config, delegate: self, delegateQueue: OperationQueue.main)
  }()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      let appearance = FlutterMethodChannel(name: "maofan/appearance", binaryMessenger: controller.binaryMessenger)
      appearanceChannel = appearance
      appearance.setMethodCallHandler { call, reply in
        guard call.method == "setIcon" else {
          reply(FlutterMethodNotImplemented)
          return
        }
        guard let args = call.arguments as? [String: Any],
              UIApplication.shared.supportsAlternateIcons else {
          reply(FlutterError(code: "unsupported", message: "系统不支持桌面图标切换", details: nil))
          return
        }
        let raw = args["name"]
        let name = raw as? String
        guard (raw is NSNull || raw == nil || name != nil),
              name == nil || ["MaoFanMono", "MaoFanOcean"].contains(name!) else {
          reply(FlutterError(code: "invalid_icon", message: "未知图标", details: nil))
          return
        }
        if UIApplication.shared.alternateIconName == name {
          reply(nil)
          return
        }
        UIApplication.shared.setAlternateIconName(name) { error in
          DispatchQueue.main.async {
            if error != nil {
              reply(FlutterError(code: "icon_failed", message: "系统未能切换图标", details: nil))
            } else {
              reply(nil)
            }
          }
        }
      }
      let bridge = FlutterMethodChannel(name: "lingmao/book_transfer", binaryMessenger: controller.binaryMessenger)
      channel = bridge
      bridge.setMethodCallHandler { [weak self] call, reply in
        guard let self = self else {
          reply(FlutterError(code: "unavailable", message: "后台传输不可用", details: nil))
          return
        }
        switch call.method {
        case "begin":
          self.beginAssertion()
          reply(nil)
        case "end":
          self.endAssertion()
          reply(nil)
        case "download":
          guard self.transfers.isEmpty,
                let args = call.arguments as? [String: Any],
                let raw = args["url"] as? String, let url = URL(string: raw),
                url.scheme?.lowercased() == "https", url.host != nil else {
            reply(FlutterError(code: "invalid", message: "后台传输参数无效或已有任务", details: nil))
            return
          }
          // The native downloader owns its workspace. Never compare a Dart
          // temporary path against Foundation's potentially different temp root.
          let root = FileManager.default.temporaryDirectory
          let workspace = root.appendingPathComponent("lingmao-transfer-" + UUID().uuidString, isDirectory: true)
          do {
            try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: false, attributes: nil)
          } catch {
            reply(FlutterError(code: "workspace_unavailable", message: "无法创建系统后台传输目录", details: nil))
            return
          }
          let target = workspace.appendingPathComponent("book.zip", isDirectory: false)
          let task = self.session.downloadTask(with: url)
          self.transfers[task.taskIdentifier] = Transfer(destination: target, reply: reply)
          task.resume()
        default:
          reply(FlutterMethodNotImplemented)
        }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func beginAssertion() {
    guard assertion == .invalid else { return }
    assertion = UIApplication.shared.beginBackgroundTask(withName: "Finish book processing") { [weak self] in
      self?.endAssertion()
      self?.channel?.invokeMethod("executionExpired", arguments: nil)
    }
  }

  private func endAssertion() {
    if assertion != .invalid {
      UIApplication.shared.endBackgroundTask(assertion)
      assertion = .invalid
    }
  }

  override func application(_ application: UIApplication,
      handleEventsForBackgroundURLSession identifier: String,
      completionHandler: @escaping () -> Void) {
    guard identifier == transferID else {
      super.application(application, handleEventsForBackgroundURLSession: identifier, completionHandler: completionHandler)
      return
    }
    backgroundEvents = completionHandler
    _ = session
  }

  func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
      didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
      totalBytesExpectedToWrite: Int64) {
    guard transfers[downloadTask.taskIdentifier] != nil else { return }
    channel?.invokeMethod("progress", arguments: ["received": totalBytesWritten, "total": totalBytesExpectedToWrite])
  }

  func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
      didFinishDownloadingTo location: URL) {
    let id = downloadTask.taskIdentifier
    // If the original Flutter process was terminated, no live task owns this
    // file. Do not silently reconstruct a download from unverified metadata.
    guard let transfer = transfers[id] else { return }
    guard let http = downloadTask.response as? HTTPURLResponse,
          (200..<300).contains(http.statusCode) else {
      transferErrors[id] = "来源未返回成功下载状态"
      return
    }
    do {
      try FileManager.default.moveItem(at: location, to: transfer.destination)
      finishedPaths[id] = transfer.destination.path
    } catch {
      transferErrors[id] = "后台下载文件保存失败"
    }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask,
      didCompleteWithError error: Error?) {
    let id = task.taskIdentifier
    guard let transfer = transfers.removeValue(forKey: id) else { return }
    let path = finishedPaths.removeValue(forKey: id)
    let problem = transferErrors.removeValue(forKey: id)
    if error != nil || problem != nil || path == nil {
      try? FileManager.default.removeItem(at: transfer.destination.deletingLastPathComponent())
      transfer.reply(FlutterError(code: "transfer_failed", message: problem ?? "后台正文传输未完成", details: nil))
    } else {
      // A completed OS-managed transfer can be followed by bounded local processing.
      if UIApplication.shared.applicationState == .active { beginAssertion() }
      transfer.reply(path)
    }
  }

  func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    let completion = backgroundEvents
    backgroundEvents = nil
    completion?()
  }
}
