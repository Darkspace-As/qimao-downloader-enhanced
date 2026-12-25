import Flutter
import UIKit

#if compiler(>=6.2)
import SwiftUI

private struct BookActionRow {
  let title: String
  let detail: String
  let fraction: Double?
  let symbol: String
  let destructive: Bool
  let enabled: Bool

  init(_ spec: [String: Any]) {
    let label = spec["title"] as? String ?? ""
    title = label
    detail = spec["detail"] as? String ?? ""
    fraction = spec["fraction"] as? Double
    symbol = spec["symbol"] as? String ?? "circle"
    destructive = spec["destructive"] as? Bool == true
    enabled = spec["enabled"] as? Bool == true && !label.isEmpty
  }
}

private struct BookField {
  let actions: [BookActionRow]
  let label: String
  let hint: String
  let limit: Int?
  let number: Bool
  let multiline: Bool
  let nonempty: Bool

  let options: [[String]]
  let bounds: [Double]
  let style: String
  let help: String

  init(_ spec: [String: Any]) {
    actions = (spec["actions"] as? [[String: Any]] ?? []).map(BookActionRow.init)
    options = (spec["options"] as? [[String]] ?? []).filter { $0.count == 2 }
    bounds = spec["bounds"] as? [Double] ?? []
    style = spec["style"] as? String ?? ""
    help = spec["help"] as? String ?? ""
    label = spec["label"] as? String ?? ""
    hint = spec["hint"] as? String ?? ""
    limit = spec["limit"] as? Int
    number = spec["number"] as? Bool == true
    multiline = spec["multiline"] as? Bool == true
    nonempty = spec["nonempty"] as? Bool == true
  }
}

@available(iOS 26.0, *)
private struct MaoFanFieldRow: View {
  let field: BookField
  @Binding var value: String

  private var tint: Binding<Color> {
    Binding(get: {
      let n = Int(value.dropFirst(), radix: 16) ?? 0
      return Color(.sRGB, red: Double(n >> 16 & 255) / 255,
        green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
    }, set: { selected in
      var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
      guard UIColor(selected).getRed(&r, green: &g, blue: &b, alpha: &a) else { return }
      func byte(_ x: CGFloat) -> Int { Int((min(1, max(0, x)) * 255).rounded()) }
      value = String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    })
  }

  @ViewBuilder var body: some View {
    if field.style == "color" {
      ColorPicker(field.label, selection: tint, supportsOpacity: false)
      Text(value).font(.body.monospaced()).foregroundStyle(.secondary)
    } else if field.style == "toggle" {
      Toggle(field.label, isOn: Binding(get: { value == "true" }, set: { value = String($0) }))
    } else if !field.options.isEmpty {
      Picker(field.label, selection: $value) {
        ForEach(field.options.indices, id: \.self) { index in
          let item = field.options[index]
          Text(item[1]).tag(item[0])
        }
      }
      .pickerStyle(.navigationLink)
    } else if field.bounds.count == 3 {
      let limits = field.bounds[0]...field.bounds[1]
      let step = field.bounds[2]
      let amount = Binding<Double>(get: { Double(value) ?? limits.lowerBound },
        set: { value = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), $0) })
      Stepper(value: amount, in: limits, step: step) {
        Text("\(field.label)  \(value)").monospacedDigit()
      }
      Slider(value: amount, in: limits, step: step)
        .accessibilityLabel(Text(field.label))
        .accessibilityValue(Text(value))
    } else {
      TextField(field.hint, text: $value, axis: field.multiline ? .vertical : .horizontal)
        .accessibilityLabel(Text(field.label))
        .keyboardType(field.number ? .numberPad : .default)
        .lineLimit(field.multiline ? 4...10 : 1...1)
    }
  }
}

@available(iOS 26.0, *)
private struct MaoFanActions: View {
  let title: String
  let message: String
  let rows: [BookActionRow]
  let finish: ([String]?) -> Void
  @State private var query = ""

  private var matches: [Int] {
    rows.indices.filter { i in
      query.isEmpty || rows[i].title.localizedCaseInsensitiveContains(query)
        || rows[i].detail.localizedCaseInsensitiveContains(query)
    }
  }

  private var choices: some View {
    let indexes = matches
    return List {
      if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
      if indexes.isEmpty && !query.isEmpty { Text("没有匹配项").foregroundStyle(.secondary) }
      ForEach(indexes, id: \.self) { i in
        let row = rows[i]
        Button(role: row.destructive ? .destructive : nil) {
          finish([String(i)])
        } label: {
          Label {
            VStack(alignment: .leading, spacing: 4) {
              Text(row.title)
              if !row.detail.isEmpty {
                Text(row.detail).font(.subheadline).foregroundStyle(.secondary)
              }
            }
            .fixedSize(horizontal: false, vertical: true)
          } icon: {
            Image(systemName: row.symbol)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
        }
        .disabled(!row.enabled)
      }
    }
    .listStyle(.insetGrouped)
  }

  var body: some View {
    NavigationStack {
      Group {
        if rows.count > 8 {
          choices.searchable(text: $query, prompt: "搜索")
        } else {
          choices
        }
      }
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("取消") { finish(nil) }
        }
      }
    }
  }
}

@available(iOS 26.0, *)
private struct MaoFanReport: View {
  let title: String
  let sections: [BookField]
  let finish: ([String]?) -> Void
  @Environment(\.dynamicTypeSize) private var typeSize

  @ViewBuilder
  private func line(_ row: BookActionRow) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      if row.title.isEmpty {
        Text(row.detail)
      } else if typeSize.isAccessibilitySize || row.detail.count > 20 || row.title.count > 12 {
        Text(row.title).font(.subheadline).foregroundStyle(.secondary)
        Text(row.detail)
      } else {
        LabeledContent(row.title, value: row.detail)
      }
      if let value = row.fraction, (0.0...1.0).contains(value) {
        ProgressView(value: value).accessibilityHidden(true)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .textSelection(.enabled)
    .accessibilityElement(children: .combine)
  }

  var body: some View {
    NavigationStack {
      List {
        ForEach(sections.indices, id: \.self) { i in
          let group = sections[i]
          Section {
            ForEach(group.actions.indices, id: \.self) { j in
              line(group.actions[j])
            }
          } header: {
            if !group.label.isEmpty { Text(group.label).textCase(nil) }
          } footer: {
            if !group.help.isEmpty { Text(group.help) }
          }
        }
      }
      .listStyle(.insetGrouped)
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("关闭") { finish(nil) }
        }
      }
    }
  }
}

// System Form, keyboard, sheet and toolbar materials follow Dynamic Type
// and Reduce Transparency. Use the same bounds again at the Dart boundary.
@available(iOS 26.0, *)
private struct MaoFanEditor: View {
  let title: String
  let message: String
  let confirm: String
  let destructive: Bool
  let fields: [BookField]
  let total: Int?
  @State var values: [String]
  let finish: ([String]?) -> Void

  private var issue: String? {
    for (i, field) in fields.enumerated() {
      if field.style == "template" {
        let rest = values[i].replacingOccurrences(of: "{title}", with: "")
          .replacingOccurrences(of: "{index}", with: "")
          .replacingOccurrences(of: "{volume}", with: "")
        if rest.contains("{") || rest.contains("}") { return "请检查标题模板中的占位符" }
      }
      if field.nonempty && values[i].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return "请输入\(field.label)"
      }
      if let limit = field.limit, values[i].count > limit {
        return "\(field.label)最多 \(limit) 个字符"
      }
    }
    if let total {
      guard values.count == 2, let first = Int(values[0]), let last = Int(values[1]),
            first > 0, last >= first, last <= total, last - first < 100 else {
        return "请选择有效范围，每个副本最多 100 章"
      }
    }
    return nil
  }

  var body: some View {
    if fields.first?.style == "report" {
      MaoFanReport(title: title, sections: fields, finish: finish)
    } else if let field = fields.first, field.style == "actions" {
      MaoFanActions(title: title, message: message, rows: field.actions, finish: finish)
    } else {
      editor
    }
  }

  private var editor: some View {
    NavigationStack {
      Form {
        if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
        if fields.isEmpty {
          Button(role: destructive ? .destructive : nil) {
            finish([])
          } label: {
            Text(confirm).frame(maxWidth: .infinity)
          }
        }
        ForEach(fields.indices, id: \.self) { i in
          let field = fields[i]
          Section {
            MaoFanFieldRow(field: field, value: $values[i])
          } header: {
            if field.style == "text" || field.style == "template" { Text(field.label) }
          } footer: {
            if !field.help.isEmpty { Text(field.help) }
            if let limit = field.limit {
              Text("\(values[i].count) / \(limit)").monospacedDigit()
            }
          }
        }
        if let issue { Text(issue).foregroundStyle(.red) }
      }
      .scrollDismissesKeyboard(.interactively)
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("取消") { finish(nil) }
        }
        if !fields.isEmpty {
          ToolbarItem(placement: .confirmationAction) {
            Button(confirm) { finish(values) }.disabled(issue != nil)
          }
        }
      }
    }
  }
}

private final class MaoFanPrompts: NSObject, UIAdaptivePresentationControllerDelegate {
  private var pending: FlutterResult?
  private var active: UIViewController?
  #if targetEnvironment(simulator)
  private var visibleKind: String?
  private var lastBounds: CGRect?
  // Only the smoke entry requests milestones. Never write user field data.
  var tracing = false
  func milestone(_ name: String) {
    guard tracing, let root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
    try? name.write(to: root.appendingPathComponent("native-stage"), atomically: true, encoding: .utf8)
  }

  var visiblePrompt: String? {
    guard !closing, let kind = visibleKind, let controller = active,
          !controller.isBeingPresented, !controller.isBeingDismissed,
          controller.transitionCoordinator == nil, let view = controller.viewIfLoaded,
          let window = view.window, !window.isHidden, !view.isHidden, view.alpha > 0.99 else {
      lastBounds = nil
      return nil
    }
    let bounds = view.convert(view.bounds, to: window)
    guard bounds.width > 0, bounds.height > 0,
          bounds.intersection(window.bounds).height >= bounds.height * 0.95 else {
      lastBounds = nil
      return nil
    }
    // Wait through a layout change, then let simctl prove a pixel change.
    defer { lastBounds = bounds }
    guard bounds == lastBounds else { return nil }
    milestone("stable")
    return kind
  }
  #endif
  private var closing = false

  @available(iOS 26.0, *)
  func present(_ args: [String: Any], from presenter: UIViewController, reply: @escaping FlutterResult) {
    guard pending == nil, presenter.presentedViewController == nil, presenter.view.window != nil else {
      reply(FlutterError(code: "busy", message: "请先关闭其他窗口", details: nil))
      return
    }
    guard let title = args["title"] as? String, let message = args["message"] as? String,
          let confirm = args["confirm"] as? String, let fields = args["fields"] as? [[String: Any]] else {
      reply(FlutterError(code: "invalid", message: "无法打开窗口", details: nil))
      return
    }
    // Present both kinds through the same native sheet lifecycle. Only
    // the explicit action can return []; swiping down always cancels.
    #if targetEnvironment(simulator)
    milestone("constructing")
    #endif
    let form = MaoFanEditor(title: title, message: message, confirm: confirm,
      destructive: args["destructive"] as? Bool == true,
      fields: fields.map(BookField.init), total: args["rangeTotal"] as? Int,
      values: fields.map { $0["value"] as? String ?? "" }) { [weak self] values in
        self?.dismiss(values)
      }
    let controller = UIHostingController(rootView: form)
    #if targetEnvironment(simulator)
    milestone("hosting")
    #endif
    controller.modalPresentationStyle = .formSheet
    if fields.isEmpty, let sheet = controller.sheetPresentationController {
      sheet.detents = [.medium(), .large()]
      sheet.prefersGrabberVisible = true
      controller.preferredContentSize = CGSize(width: 480, height: 380)
    }
    controller.overrideUserInterfaceStyle = args["dark"] as? Bool == true ? .dark : .light
    if let color = args["accent"] as? Int {
      controller.view.tintColor = UIColor(red: CGFloat((color >> 16) & 255) / 255,
        green: CGFloat((color >> 8) & 255) / 255, blue: CGFloat(color & 255) / 255, alpha: 1)
    }
    pending = reply
    active = controller
    controller.presentationController?.delegate = self
    #if targetEnvironment(simulator)
    milestone("presenting")
    #endif
    presenter.present(controller, animated: true) { [weak self, weak controller] in
      #if targetEnvironment(simulator)
      if let controller, self?.active === controller {
        self?.milestone("presented")
        let kind = fields.first?["style"] as? String ?? ""
        self?.visibleKind = fields.isEmpty ? "confirmation"
          : (["actions", "report"].contains(kind) ? kind : "editor")
      }
      #endif
    }
  }

  func dismiss(_ values: [String]?, completion: ((Bool) -> Void)? = nil) {
    guard let controller = active, !closing, controller.presentingViewController != nil else {
      completion?(false)
      return
    }
    closing = true
    controller.dismiss(animated: true) { [weak self] in
      self?.finish(controller, values)
      completion?(true)
    }
  }

  private func finish(_ controller: UIViewController?, _ values: [String]?) {
    guard let controller, controller === active else { return }
    let reply = pending
    active = nil
    #if targetEnvironment(simulator)
    visibleKind = nil
    lastBounds = nil
    milestone("closed")
    #endif
    pending = nil
    closing = false
    reply?(values)
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    finish(presentationController.presentedViewController, nil)
  }
}
#endif

// Export a copy from the app's Documents container. The system owns the
// destination picker and can copy large books without passing bytes to Dart.
private final class MaoFanBookExport: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  private var pending: FlutterResult?
  private weak var active: UIDocumentPickerViewController?

  func present(path: String, from presenter: UIViewController, reply: @escaping FlutterResult) {
    guard pending == nil, presenter.presentedViewController == nil, presenter.view.window != nil else {
      reply(FlutterError(code: "busy", message: "请先关闭其他窗口", details: nil))
      return
    }
    let url = URL(fileURLWithPath: path).standardizedFileURL
    guard let root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
          url.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/"),
          ["epub", "txt"].contains(url.pathExtension.lowercased()),
          let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
          values.isRegularFile == true, values.isSymbolicLink != true else {
      reply(FlutterError(code: "invalid_export", message: "未找到可导出的本地书籍", details: nil))
      return
    }
    let picker: UIDocumentPickerViewController
    if #available(iOS 14.0, *) {
      picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
    } else {
      picker = UIDocumentPickerViewController(url: url, in: .exportToService)
    }
    pending = reply
    active = picker
    picker.delegate = self
    picker.modalPresentationStyle = .formSheet
    picker.presentationController?.delegate = self
    presenter.present(picker, animated: true)
  }

  private func finish(_ controller: UIViewController, saved: Bool) {
    guard controller === active else { return }
    let reply = pending
    pending = nil
    active = nil
    reply?(saved)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    finish(controller, saved: !urls.isEmpty)
  }
  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish(controller, saved: false)
  }
  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    finish(presentationController.presentedViewController, saved: false)
  }
}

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
  #if compiler(>=6.2)
  private let prompts = MaoFanPrompts()
  private var promptChannel: FlutterMethodChannel?
  #endif
  private let bookExport = MaoFanBookExport()
  private var appearanceChannel: FlutterMethodChannel?
  private var glassCapabilityChannel: FlutterMethodChannel?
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
      let glassCapability = FlutterMethodChannel(name: "maofan/glass", binaryMessenger: controller.binaryMessenger)
      glassCapabilityChannel = glassCapability
      var glassSupported = false
      #if compiler(>=6.2)
      if #available(iOS 26.0, *), let registrar = self.registrar(forPlugin: "MaoFanGlassNavigation") {
        registrar.register(MaoFanGlassFactory(messenger: registrar.messenger()), withId: "maofan/glass-navigation")
        registrar.register(MaoFanBookBarFactory(messenger: registrar.messenger()), withId: "maofan/book-bar")
        let channel = FlutterMethodChannel(name: "maofan/prompts", binaryMessenger: controller.binaryMessenger)
        promptChannel = channel
        channel.setMethodCallHandler { [weak self, weak controller] call, reply in
          guard let self, let controller else { reply(nil); return }
          #if targetEnvironment(simulator)
          if call.method == "traceNativePrompts" {
            self.prompts.tracing = true
            self.prompts.milestone("enabled")
            reply(true)
            return
          }
          if call.method == "visibleNativePrompt" {
            reply(self.prompts.visiblePrompt)
            return
          }
          if call.method == "dismissPrompt" {
            self.prompts.dismiss(nil) { reply($0) }
            return
          }
          #endif
          guard call.method == "present", let args = call.arguments as? [String: Any] else {
            reply(FlutterMethodNotImplemented)
            return
          }
          self.prompts.present(args, from: controller, reply: reply)
        }
        glassSupported = true
      }
      #endif
      let supported = glassSupported
      glassCapability.setMethodCallHandler { call, reply in
        // RunnerTests defines DEBUG, but Runner does not always inherit
        // that Swift flag. Only the simulator driver issues this request.
        #if targetEnvironment(simulator)
        if call.method == "keepSimulatorAwake" {
          UIApplication.shared.isIdleTimerDisabled = true
          reply(UIApplication.shared.isIdleTimerDisabled)
          return
        }
        #endif
        if call.method == "supported" { reply(supported) }
        else { reply(FlutterMethodNotImplemented) }
      }
      let appearance = FlutterMethodChannel(name: "maofan/appearance", binaryMessenger: controller.binaryMessenger)
      appearanceChannel = appearance
      appearance.setMethodCallHandler { call, reply in
        if call.method == "currentIcon" {
          reply(["supported": UIApplication.shared.supportsAlternateIcons,
                 "name": UIApplication.shared.alternateIconName ?? ""])
          return
        }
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
              name == nil || ["MaoFanMono", "MaoFanOcean", "MaoFanTeal"].contains(name!) else {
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
        case "exportCopy":
          guard let presenter = self.window?.rootViewController,
                let args = call.arguments as? [String: Any], let path = args["path"] as? String else {
            reply(FlutterError(code: "unavailable", message: "无法打开文件选择器", details: nil))
            return
          }
          self.bookExport.present(path: path, from: presenter, reply: reply)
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

#if compiler(>=6.2)
@available(iOS 26.0, *)
private final class MaoFanGlassFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger
  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    MaoFanGlassNavigation(frame: frame, id: viewId, args: args, messenger: messenger)
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
}

@available(iOS 26.0, *)
private final class MaoFanGlassNavigation: NSObject, FlutterPlatformView {
  private let root: UIView
  private let channel: FlutterMethodChannel
  private let glass: UIVisualEffectView
  private var buttons: [UIButton] = []
  private var selected = 0
  private var accent: UIColor = .systemTeal
  private let labels = ["七猫", "番茄", "书籍设置", "设置"]
  private let symbols = ["safari", "book", "text.book.closed", "gearshape"]
  private let selectedSymbols = ["safari.fill", "book.fill", "text.book.closed.fill", "gearshape.fill"]

  init(frame: CGRect, id: Int64, args: Any?, messenger: FlutterBinaryMessenger) {
    root = UIView(frame: frame)
    glass = UIVisualEffectView(effect: nil)
    channel = FlutterMethodChannel(name: "maofan/glass-navigation/\(id)", binaryMessenger: messenger)
    super.init()
    root.backgroundColor = .clear
    root.isOpaque = false
    glass.cornerConfiguration = .capsule()
    glass.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(glass)
    NSLayoutConstraint.activate([
      glass.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      glass.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      glass.topAnchor.constraint(equalTo: root.topAnchor),
      glass.bottomAnchor.constraint(equalTo: root.bottomAnchor)
    ])
    let stack = UIStackView()
    stack.axis = .horizontal
    stack.distribution = .fillEqually
    stack.spacing = 2
    stack.translatesAutoresizingMaskIntoConstraints = false
    glass.contentView.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: 5),
      stack.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -5),
      stack.topAnchor.constraint(equalTo: glass.contentView.topAnchor, constant: 4),
      stack.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor, constant: -4)
    ])
    for index in labels.indices {
      let button = UIButton(type: .system)
      button.tag = index
      button.accessibilityLabel = labels[index]
      button.addTarget(self, action: #selector(selectTab(_:)), for: .touchUpInside)
      buttons.append(button)
      stack.addArrangedSubview(button)
    }
    stack.shouldGroupAccessibilityChildren = true
    NotificationCenter.default.addObserver(self, selector: #selector(refreshMaterial),
      name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(refreshMaterial),
      name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    refreshMaterial()
    apply(args)
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self = self else { reply(FlutterMethodNotImplemented); return }
      if call.method == "update" {
        self.apply(call.arguments)
        reply(nil)
      } else { reply(FlutterMethodNotImplemented) }
    }
  }

  @objc private func refreshMaterial() {
    if UIAccessibility.isReduceTransparencyEnabled {
      glass.effect = nil
      glass.contentView.backgroundColor = .secondarySystemBackground
    } else {
      let effect = UIGlassEffect(style: .regular)
      effect.isInteractive = !UIAccessibility.isReduceMotionEnabled
      glass.contentView.backgroundColor = .clear
      glass.effect = effect
    }
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
    channel.setMethodCallHandler(nil)
  }
  func view() -> UIView { root }

  private func apply(_ raw: Any?) {
    if let values = raw as? [String: Any] {
      if let index = values["selected"] as? Int, labels.indices.contains(index) { selected = index }
      if let dark = values["dark"] as? Bool { root.overrideUserInterfaceStyle = dark ? .dark : .light }
      if let argb = values["accent"] as? NSNumber {
        let value = argb.uint32Value
        accent = UIColor(red: CGFloat((value >> 16) & 255) / 255,
                         green: CGFloat((value >> 8) & 255) / 255,
                         blue: CGFloat(value & 255) / 255, alpha: 1)
      }
    }
    for (index, button) in buttons.enumerated() {
      let active = index == selected
      var configuration = UIButton.Configuration.plain()
      configuration.title = labels[index]
      configuration.image = UIImage(systemName: active ? selectedSymbols[index] : symbols[index])
      configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 20, weight: active ? .semibold : .regular)
      configuration.imagePlacement = .top
      configuration.imagePadding = 3
      configuration.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)
      configuration.baseForegroundColor = active ? accent : .label
      configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
        var attributes = incoming
        attributes.font = UIFont.preferredFont(forTextStyle: .caption2)
        return attributes
      }
      if active {
        configuration.background.backgroundColor = accent.withAlphaComponent(0.12)
        configuration.background.cornerRadius = 26
      }
      button.configuration = configuration
      button.accessibilityTraits = active ? [.button, .selected] : [.button]
    }
  }

  @objc private func selectTab(_ button: UIButton) {
    guard labels.indices.contains(button.tag) else { return }
    selected = button.tag
    apply(nil)
    channel.invokeMethod("selected", arguments: selected)
  }
}
#endif


#if compiler(>=6.2)
@available(iOS 26.0, *)
private final class MaoFanBookBarFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger
  init(messenger: FlutterBinaryMessenger) { self.messenger = messenger; super.init() }
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
  func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments args: Any?) -> FlutterPlatformView {
    MaoFanBookBar(frame: frame, id: id, params: args as? [String: Any] ?? [:], messenger: messenger)
  }
}

// UIKit owns the navigation, menu presentation, contrast and toolbar material.
@available(iOS 26.0, *)
private final class MaoFanBookBar: NSObject, FlutterPlatformView {
  private let bar: UIView
  init(frame: CGRect, id: Int64, params: [String: Any], messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "maofan/book-bar/\(id)", binaryMessenger: messenger)
    func action(_ name: String, _ title: String, _ symbol: String? = nil) -> UIAction {
      UIAction(title: title, image: symbol.flatMap { UIImage(systemName: $0) }) { _ in
        channel.invokeMethod("action", arguments: name)
      }
    }
    if params["top"] as? Bool == true {
      let nav = UINavigationBar(frame: frame)
      let item = UINavigationItem(title: params["title"] as? String ?? "书籍详情")
      let page = params["page"] as? [String: Any]
      if page?["back"] as? Bool ?? true {
        let back = UIBarButtonItem(image: UIImage(systemName: "chevron.backward"), primaryAction: action("back",""))
        back.accessibilityLabel = "返回"
        item.leftBarButtonItem = back
      }
      if let page {
        let commands = page["commands"] as? [[String: Any]] ?? []
        let items = commands.enumerated().map { index, spec -> UIAction in
          let command = action(String(index), spec["title"] as? String ?? "")
          if spec["enabled"] as? Bool != true { command.attributes = .disabled }
          return command
        }
        if items.count == 1, let first = items.first {
          let button = UIBarButtonItem(image: UIImage(systemName: "tray.and.arrow.down"), primaryAction: first)
          button.accessibilityLabel = first.title
          item.rightBarButtonItem = button
        } else if !items.isEmpty {
          let menu = UIMenu(children: items)
          item.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: menu)
          item.rightBarButtonItem?.accessibilityLabel = "更多"
        }
      } else {
        let menu = UIMenu(children: [
          action("catalog","完整目录","list.bullet"),
          action("reviews","浏览书评","text.bubble"),
          action("txt","下载 TXT","doc.text"),
          action("tasks","任务管理","tray.full")
        ])
        item.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: menu)
        item.rightBarButtonItem?.accessibilityLabel = "更多"
      }
      nav.items = [item]
      bar = nav
    } else {
      let toolbar = UIToolbar(frame: frame)
      let main = UIBarButtonItem(primaryAction: action("epub","整本 EPUB"))
      main.style = .prominent
      toolbar.items = [main, .flexibleSpace(), UIBarButtonItem(primaryAction: action("bookReviews","下载书评")),
        .flexibleSpace(), UIBarButtonItem(primaryAction: action("notes","下载段评"))]
      bar = toolbar
    }
    super.init()
    bar.overrideUserInterfaceStyle = params["dark"] as? Bool == true ? .dark : .light
    if let rgb = (params["accent"] as? NSNumber)?.uint32Value {
      bar.tintColor = UIColor(red: CGFloat((rgb >> 16) & 255)/255, green: CGFloat((rgb >> 8) & 255)/255,
        blue: CGFloat(rgb & 255)/255, alpha: 1)
    }
  }
  func view() -> UIView { bar }
}
#endif
