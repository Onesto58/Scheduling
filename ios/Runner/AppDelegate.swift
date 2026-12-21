import ActivityKit
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  // Canale per gli audio condivisi verso Scheduling (es. da Memo Vocali).
  private var incomingAudioChannel: FlutterMethodChannel?
  private var pendingAudioPath: String?

  // Canale per la Live Activity degli intervalli (schermata di blocco).
  private var liveActivityChannel: FlutterMethodChannel?
  private var liveActivityManager: Any?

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
    setupLiveActivityChannel()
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

  // Crea il canale Dart per la Live Activity appena il
  // FlutterViewController è disponibile.
  private func setupLiveActivityChannel() {
    if liveActivityChannel != nil {
      return
    }
    guard let controller = window?.rootViewController as? FlutterViewController else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "scheduling/live_activity",
      binaryMessenger: controller.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(false)
        return
      }
      switch call.method {
      case "startOrUpdate":
        guard let args = call.arguments as? [String: Any] else {
          result(false)
          return
        }
        self.startOrUpdateLiveActivity(args: args, result: result)
      case "end":
        self.endLiveActivity(result: result)
      case "enabled":
        if #available(iOS 16.1, *) {
          result(ActivityAuthorizationInfo().areActivitiesEnabled)
        } else {
          result(false)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    liveActivityChannel = channel
  }

  private func startOrUpdateLiveActivity(
    args: [String: Any],
    result: @escaping FlutterResult
  ) {
    guard #available(iOS 16.1, *) else {
      result(false)
      return
    }
    func data(_ chiave: String) -> Date {
      let ms = (args[chiave] as? NSNumber)?.doubleValue ?? 0
      return Date(timeIntervalSince1970: ms / 1000)
    }
    let stato = IntervalliAttributes.ContentState(
      nomeIntervallo: args["nomeIntervallo"] as? String ?? "",
      inizioIntervallo: data("inizioMs"),
      fineIntervallo: data("fineMs"),
      nomeProssimo: args["nomeProssimo"] as? String,
      durataProssimoSecondi: (args["durataProssimoSecondi"] as? NSNumber)?.intValue,
      fineTotale: data("fineTotaleMs"),
      inPausa: args["inPausa"] as? Bool ?? false,
      inAttesa: args["inAttesa"] as? Bool ?? false,
      rimanenteSecondi: (args["rimanenteSecondi"] as? NSNumber)?.intValue ?? 0
    )
    let titolo = args["titolo"] as? String ?? "Intervalli"
    let manager = (liveActivityManager as? LiveActivityManager) ?? LiveActivityManager()
    liveActivityManager = manager
    Task {
      let ok = await manager.startOrUpdate(stato: stato, titolo: titolo)
      await MainActor.run { result(ok) }
    }
  }

  private func endLiveActivity(result: @escaping FlutterResult) {
    guard #available(iOS 16.1, *),
      let manager = liveActivityManager as? LiveActivityManager
    else {
      result(true)
      return
    }
    Task {
      await manager.end()
      await MainActor.run { result(true) }
    }
  }
}

/// Gestisce la Live Activity degli intervalli. Gli aggiornamenti sono
/// locali (niente push): il conto alla rovescia avanza da solo nella
/// vista grazie agli orari assoluti contenuti nello stato.
@available(iOS 16.1, *)
final class LiveActivityManager {
  private var activity: Activity<IntervalliAttributes>?

  func startOrUpdate(
    stato: IntervalliAttributes.ContentState,
    titolo: String
  ) async -> Bool {
    guard ActivityAuthorizationInfo().areActivitiesEnabled else {
      return false
    }
    if let esistente = activity {
      await esistente.update(using: stato)
      return true
    }
    // Se l'app è stata riavviata, recupera un'eventuale attività
    // già attiva invece di crearne una seconda.
    if let attiva = Activity<IntervalliAttributes>.activities.first {
      activity = attiva
      await attiva.update(using: stato)
      return true
    }
    do {
      activity = try Activity.request(
        attributes: IntervalliAttributes(titolo: titolo),
        contentState: stato,
        pushType: nil
      )
      return true
    } catch {
      return false
    }
  }

  func end() async {
    for attiva in Activity<IntervalliAttributes>.activities {
      await attiva.end(dismissalPolicy: .immediate)
    }
    activity = nil
  }
}
