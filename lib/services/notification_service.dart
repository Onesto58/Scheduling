import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as tz;
import '../models/intervallo.dart';
import '../models/routine.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._();
  factory NotificationService() => _instance;
  NotificationService._();

  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  void Function(String? payload)? _onTap;

  static const String payloadSeguiIntervalli = 'segui_intervalli';

  // Blocchi di ID stabili: ogni routine ha il suo blocco da 120 ID,
  // la sessione a schermo intero usa il blocco 500000-500119.
  static const int _baseSessione = 500000;
  static const int _idNotificaProva = 500200;

  static const NotificationDetails _dettagli = NotificationDetails(
    android: AndroidNotificationDetails(
      'routine_channel',
      'Routine Notifications',
      importance: Importance.max,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(
      presentAlert: true,
      presentBanner: true,
      presentList: true,
      presentBadge: true,
      presentSound: true,
    ),
  );

  Future<void> init({void Function(String? payload)? onTap}) async {
    _onTap = onTap;
    tz.initializeTimeZones();

    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const DarwinInitializationSettings initializationSettingsIOS =
        DarwinInitializationSettings(
          requestAlertPermission: true,
          requestBadgePermission: true,
          requestSoundPermission: true,
          defaultPresentAlert: true,
          defaultPresentBanner: true,
          defaultPresentList: true,
          defaultPresentBadge: true,
          defaultPresentSound: true,
        );

    const InitializationSettings initializationSettings =
        InitializationSettings(
          android: initializationSettingsAndroid,
          iOS: initializationSettingsIOS,
        );

    await _notificationsPlugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: (response) {
        _onTap?.call(response.payload);
      },
    );
  }

  /// Payload della notifica che ha aperto l'app, se l'app è stata
  /// avviata toccando una notifica.
  Future<String?> payloadAvvioDaNotifica() async {
    try {
      final dettagli = await _notificationsPlugin
          .getNotificationAppLaunchDetails();
      if (dettagli?.didNotificationLaunchApp ?? false) {
        return dettagli?.notificationResponse?.payload;
      }
    } catch (_) {
      // Piattaforma senza notifiche (web): nessun payload.
    }
    return null;
  }

  /// Chiede i permessi per le notifiche. Ritorna true se concessi
  /// (o se la piattaforma non richiede un permesso esplicito).
  Future<bool> requestPermissions() async {
    try {
      final ios = _notificationsPlugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null) {
        final concessi = await ios.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return concessi ?? false;
      }
      final android = _notificationsPlugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        final concessi = await android.requestNotificationsPermission();
        // Sveglie esatte: se negate, le notifiche possono arrivare
        // con qualche minuto di ritardo a telefono inattivo.
        await android.requestExactAlarmsPermission();
        return concessi ?? false;
      }
    } catch (_) {
      // Web o piattaforma senza permessi: si prosegue senza bloccare.
    }
    return true;
  }

  Future<void> showTestNotification() async {
    await _notificationsPlugin.show(
      id: _idNotificaProva,
      title: 'Notifica di prova',
      body: 'Le notifiche di Scheduling funzionano.',
      notificationDetails: _dettagli,
      payload: payloadSeguiIntervalli,
    );
  }

  /// Programma una notifica di prova tra [secondi] secondi: serve a
  /// verificare la consegna vera a telefono bloccato, che è il caso
  /// degli intervalli seguiti con lo schermo spento.
  Future<void> scheduleTestNotification({int secondi = 10}) async {
    final quando = DateTime.now().add(Duration(seconds: secondi));
    await _notificationsPlugin.zonedSchedule(
      id: _idNotificaProva + 1,
      title: 'Notifica di prova',
      body: 'Arrivata a telefono bloccato: le notifiche funzionano.',
      scheduledDate: tz.TZDateTime.from(quando, tz.local),
      notificationDetails: _dettagli,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: payloadSeguiIntervalli,
    );
  }

  /// Stato attuale del permesso notifiche, senza chiedere nulla.
  /// Ritorna null se la piattaforma non espone lo stato (web).
  Future<bool?> notificationsEnabled() async {
    try {
      final ios = _notificationsPlugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null) {
        final opzioni = await ios.checkPermissions();
        return opzioni?.isEnabled;
      }
      final android = _notificationsPlugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        return await android.areNotificationsEnabled();
      }
    } catch (_) {
      // Stato non leggibile: la diagnosi in app lo segnalerà.
    }
    return null;
  }

  /// Quante notifiche della sessione a schermo intero risultano
  /// programmate nel sistema in questo momento.
  Future<int> pendingSessionNotificationsCount() async {
    try {
      final richieste = await _notificationsPlugin
          .pendingNotificationRequests();
      return richieste
          .where((r) => r.id >= _baseSessione && r.id < _baseSessione + 120)
          .length;
    } catch (_) {
      return 0;
    }
  }

  // ------------------------------------------------------------------
  // Sessione a schermo intero
  // ------------------------------------------------------------------

  Future<void> scheduleSessionNotifications(SessioneIntervalli sessione) async {
    await cancelSessionNotifications();
    if (!sessione.notificheAttive || sessione.inPausa) return;
    if (sessione.intervalli.isEmpty) return;

    final adesso = DateTime.now();
    final orari = sessione.orariInizio();

    for (var i = 0; i < sessione.intervalli.length; i++) {
      final intervallo = sessione.intervalli[i];
      final inizio = orari[i];
      final prossimo = i + 1 < sessione.intervalli.length
          ? sessione.intervalli[i + 1]
          : null;
      final corpo = prossimo == null
          ? 'Durata ${formattaDurataBreve(intervallo.durata)}. Ultimo intervallo.'
          : 'Durata ${formattaDurataBreve(intervallo.durata)}. '
                'Prossimo: ${prossimo.nome} (${formattaDurataBreve(prossimo.durata)}).';

      if (inizio.isAfter(adesso.add(const Duration(seconds: 1)))) {
        await _notificationsPlugin.zonedSchedule(
          id: _baseSessione + i,
          title: 'Inizia: ${intervallo.nome}',
          body: corpo,
          scheduledDate: tz.TZDateTime.from(inizio, tz.local),
          notificationDetails: _dettagli,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          payload: payloadSeguiIntervalli,
        );
      } else if (i == 0 && adesso.difference(inizio).inSeconds < 10) {
        // Primo intervallo appena iniziato: notifica immediata,
        // perché un orario già passato non verrebbe mai consegnato.
        await _notificationsPlugin.show(
          id: _baseSessione + i,
          title: 'Inizia: ${intervallo.nome}',
          body: corpo,
          notificationDetails: _dettagli,
          payload: payloadSeguiIntervalli,
        );
      }
    }

    final fine = sessione.finePrevista;
    if (fine.isAfter(adesso)) {
      await _notificationsPlugin.zonedSchedule(
        id: _baseSessione + 119,
        title: 'Sessione completata',
        body: '"${sessione.titolo}" è terminata.',
        scheduledDate: tz.TZDateTime.from(fine, tz.local),
        notificationDetails: _dettagli,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: payloadSeguiIntervalli,
      );
    }
  }

  Future<void> cancelSessionNotifications() async {
    for (var i = 0; i < 120; i++) {
      await _notificationsPlugin.cancel(id: _baseSessione + i);
    }
  }

  // ------------------------------------------------------------------
  // Routine salvate (notifiche all'inizio di ogni intervallo previsto)
  // ------------------------------------------------------------------

  /// Hash stabile tra un avvio e l'altro dell'app (String.hashCode
  /// non è garantito stabile): serve per ritrovare e annullare le
  /// notifiche di una routine quando viene modificata.
  static int _hashStabile(String valore) {
    var hash = 5381;
    for (final codice in valore.codeUnits) {
      hash = ((hash * 33) ^ codice) & 0x3fffffff;
    }
    return hash;
  }

  static int _baseRoutine(String routineId) {
    return 200000 + (_hashStabile(routineId) % 800) * 120;
  }

  Future<void> scheduleRoutineNotifications(Routine routine) async {
    // Annulla prima le notifiche precedenti della stessa routine,
    // così una modifica non lascia notifiche vecchie in giro.
    await cancelRoutineNotifications(routine.id);

    final adesso = DateTime.now();
    final base = _baseRoutine(routine.id);

    // Occorrenza successiva: se la routine di oggi è finita,
    // programma quella di domani (stessi orari).
    var spostamento = Duration.zero;
    while (!routine.targetEndTime.add(spostamento).isAfter(adesso)) {
      spostamento += const Duration(days: 1);
    }

    Future<void> programma(
      List<Map<String, dynamic>> schedule,
      int offsetId,
      String prefissoTitolo,
    ) async {
      for (var i = 0; i < schedule.length && i < 50; i++) {
        final item = schedule[i];
        final startTime = (item['startTime'] as DateTime).add(spostamento);
        final task = item['task'];
        if (!startTime.isAfter(adesso)) continue;

        final prossimo = i + 1 < schedule.length
            ? schedule[i + 1]['task']
            : null;
        final corpo = prossimo == null
            ? 'Durata ${formattaDurataBreve(task.duration as Duration)}.'
            : 'Durata ${formattaDurataBreve(task.duration as Duration)}. '
                  'Prossimo: ${prossimo.title} '
                  '(${formattaDurataBreve(prossimo.duration as Duration)}).';

        await _notificationsPlugin.zonedSchedule(
          id: base + offsetId + i,
          title: '$prefissoTitolo${task.title}',
          body: corpo,
          scheduledDate: tz.TZDateTime.from(startTime, tz.local),
          notificationDetails: _dettagli,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          payload: 'routine:${routine.id}',
        );
      }
    }

    await programma(routine.getSchedule(), 0, 'Ora di iniziare: ');
    await programma(routine.getBedtimeSchedule(), 60, 'Prep. Sonno: ');

    final uscita = routine.targetEndTime.add(spostamento);
    if (uscita.isAfter(adesso)) {
      await _notificationsPlugin.zonedSchedule(
        id: base + 119,
        title: 'Tempo scaduto! È ora di uscire',
        body: 'La routine "${routine.name}" è completata.',
        scheduledDate: tz.TZDateTime.from(uscita, tz.local),
        notificationDetails: _dettagli,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: 'routine:${routine.id}',
      );
    }
  }

  Future<void> cancelRoutineNotifications(String routineId) async {
    final base = _baseRoutine(routineId);
    for (var i = 0; i < 120; i++) {
      await _notificationsPlugin.cancel(id: base + i);
    }
  }
}
