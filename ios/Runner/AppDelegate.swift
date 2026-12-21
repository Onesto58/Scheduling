import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  // Canale per gli audio condivisi verso Scheduling (es. da Memo Vocali).
  private var incomingAudioChannel: FlutterMethodChannel?
  private var pendingAudioPath: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    // Necessario perché iOS mostri le notifiche locali anche mentre
    // l'app è in primo piano e gestisca il tocco sulle notifiche:
    // senza delegato, le notifiche in primo piano vengono soppresse
    // in silenzio. FlutterAppDelegate inoltra gli eventi ai plugin.
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate =
        self as? UNUserNotificationCenterDelegate
    }
    let result = super.application(
      application,
      didFinishLaunchingWithOptions: launchOptions
    )
    setupIncomingAudioChannel()
    return result
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if let copiedPath = copyIncomingAudio(from: url) {
      pendingAudioPath = copiedPath
      setupIncomingAudioChannel()
      incomingAudioChannel?.invokeMethod("onAudioFile", arguments: copiedPath)
      return true
    }
    return super.application(app, open: url, options: options)
  }

  // Crea il canale Dart appena il FlutterViewController è disponibile.
  // Il percorso in attesa resta salvato finché Dart non lo recupera con
  // getPendingAudio, così l'avvio a freddo da un file condiviso funziona
  // anche se il canale non era ancora pronto.
  private func setupIncomingAudioChannel() {
    if incomingAudioChannel != nil {
      return
    }
    guard let controller = window?.rootViewController as? FlutterViewController else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "scheduling/incoming_audio",
      binaryMessenger: controller.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "getPendingAudio":
        result(self?.pendingAudioPath)
        self?.pendingAudioPath = nil
      case "clearPendingAudio":
        self?.pendingAudioPath = nil
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    incomingAudioChannel = channel
  }

  // Copia il file condiviso nei documenti dell'app, così resta disponibile
  // anche dopo che iOS revoca l'accesso all'URL originale.
  private func copyIncomingAudio(from url: URL) -> String? {
    let accessed = url.startAccessingSecurityScopedResource()
    defer {
      if accessed {
        url.stopAccessingSecurityScopedResource()
      }
    }
    let fileManager = FileManager.default
    guard let documents = fileManager.urls(
      for: .documentDirectory,
      in: .userDomainMask
    ).first else {
      return nil
    }
    let inbox = documents.appendingPathComponent(
      "trascrizioni_inbox",
      isDirectory: true
    )
    do {
      try fileManager.createDirectory(
        at: inbox,
        withIntermediateDirectories: true
      )
      let destination = inbox.appendingPathComponent(url.lastPathComponent)
      if fileManager.fileExists(atPath: destination.path) {
        try fileManager.removeItem(at: destination)
      }
      try fileManager.copyItem(at: url, to: destination)
      return destination.path
    } catch {
      return nil
    }
  }
}
