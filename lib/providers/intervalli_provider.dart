import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/intervallo.dart';
import '../services/notification_service.dart';
import 'theme_provider.dart';

const String _chiaveConfigTest = 'intervalli_test_v1';
const String _chiaveSessione = 'intervalli_sessione_v1';

/// Parametri della prova intervalli, salvati sul dispositivo:
/// restano memorizzati tra un avvio e l'altro dell'app.
class ConfigProvaIntervalli {
  final List<IntervalloConfig> intervalli;
  final bool notificheAttive;
  final bool vibrazioneAttiva;
  final bool schermoSempreAcceso;

  const ConfigProvaIntervalli({
    required this.intervalli,
    this.notificheAttive = true,
    this.vibrazioneAttiva = true,
    this.schermoSempreAcceso = true,
  });

  static const ConfigProvaIntervalli preset = ConfigProvaIntervalli(
    intervalli: [
      IntervalloConfig(id: 'preset_1', nome: 'Preparazione', durataSecondi: 10),
      IntervalloConfig(id: 'preset_2', nome: 'Lavoro', durataSecondi: 30),
      IntervalloConfig(id: 'preset_3', nome: 'Pausa', durataSecondi: 10),
      IntervalloConfig(id: 'preset_4', nome: 'Lavoro', durataSecondi: 30),
      IntervalloConfig(id: 'preset_5', nome: 'Chiusura', durataSecondi: 10),
    ],
  );

  Duration get durataTotale =>
      intervalli.fold(Duration.zero, (somma, i) => somma + i.durata);

  ConfigProvaIntervalli copyWith({
    List<IntervalloConfig>? intervalli,
    bool? notificheAttive,
    bool? vibrazioneAttiva,
    bool? schermoSempreAcceso,
  }) {
    return ConfigProvaIntervalli(
      intervalli: intervalli ?? this.intervalli,
      notificheAttive: notificheAttive ?? this.notificheAttive,
      vibrazioneAttiva: vibrazioneAttiva ?? this.vibrazioneAttiva,
      schermoSempreAcceso: schermoSempreAcceso ?? this.schermoSempreAcceso,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'intervalli': intervalli.map((i) => i.toMap()).toList(),
      'notificheAttive': notificheAttive,
      'vibrazioneAttiva': vibrazioneAttiva,
      'schermoSempreAcceso': schermoSempreAcceso,
    };
  }

  factory ConfigProvaIntervalli.fromMap(Map<String, dynamic> map) {
    return ConfigProvaIntervalli(
      intervalli: (map['intervalli'] as List? ?? [])
          .map(
            (e) =>
                IntervalloConfig.fromMap(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
      notificheAttive: map['notificheAttive'] as bool? ?? true,
      vibrazioneAttiva: map['vibrazioneAttiva'] as bool? ?? true,
      schermoSempreAcceso: map['schermoSempreAcceso'] as bool? ?? true,
    );
  }
}

final configProvaIntervalliProvider =
    NotifierProvider<ConfigProvaIntervalliNotifier, ConfigProvaIntervalli>(
      ConfigProvaIntervalliNotifier.new,
    );

class ConfigProvaIntervalliNotifier extends Notifier<ConfigProvaIntervalli> {
  late SharedPreferences _prefs;

  @override
  ConfigProvaIntervalli build() {
    _prefs = ref.watch(sharedPreferencesProvider);
    final salvata = _prefs.getString(_chiaveConfigTest);
    if (salvata == null) return ConfigProvaIntervalli.preset;
    try {
      return ConfigProvaIntervalli.fromMap(
        Map<String, dynamic>.from(jsonDecode(salvata) as Map),
      );
    } catch (_) {
      return ConfigProvaIntervalli.preset;
    }
  }

  void salva(ConfigProvaIntervalli config) {
    state = config;
    _prefs.setString(_chiaveConfigTest, jsonEncode(config.toMap()));
  }

  void ripristinaPreset() => salva(ConfigProvaIntervalli.preset);
}

/// Sessione in corso (prova o routine seguita), salvata sul
/// dispositivo: chiudendo e riaprendo l'app si ritrova al punto
/// giusto, perché lo stato è ricalcolato dall'orologio.
final sessioneIntervalliProvider =
    NotifierProvider<SessioneIntervalliNotifier, SessioneIntervalli?>(
      SessioneIntervalliNotifier.new,
    );

class SessioneIntervalliNotifier extends Notifier<SessioneIntervalli?> {
  late SharedPreferences _prefs;

  @override
  SessioneIntervalli? build() {
    _prefs = ref.watch(sharedPreferencesProvider);
    final salvata = _prefs.getString(_chiaveSessione);
    if (salvata == null) return null;
    try {
      return SessioneIntervalli.fromMap(
        Map<String, dynamic>.from(jsonDecode(salvata) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _salvaEProgramma(SessioneIntervalli? sessione) async {
    state = sessione;
    if (sessione == null) {
      await _prefs.remove(_chiaveSessione);
      await NotificationService().cancelSessionNotifications();
    } else {
      await _prefs.setString(_chiaveSessione, jsonEncode(sessione.toMap()));
      await NotificationService().scheduleSessionNotifications(sessione);
    }
  }

  Future<void> avvia(SessioneIntervalli sessione) => _salvaEProgramma(sessione);

  Future<void> avviaProva(ConfigProvaIntervalli config) {
    return avvia(
      SessioneIntervalli(
        titolo: 'Prova intervalli',
        intervalli: config.intervalli,
        inizio: DateTime.now(),
        notificheAttive: config.notificheAttive,
        vibrazioneAttiva: config.vibrazioneAttiva,
        schermoSempreAcceso: config.schermoSempreAcceso,
      ),
    );
  }

  Future<void> mettiInPausa() async {
    final sessione = state;
    if (sessione == null) return;
    await _salvaEProgramma(sessione.mettiInPausa(DateTime.now()));
  }

  Future<void> riprendi() async {
    final sessione = state;
    if (sessione == null) return;
    await _salvaEProgramma(sessione.riprendi(DateTime.now()));
  }

  Future<void> saltaAlProssimo() async {
    final sessione = state;
    if (sessione == null) return;
    await _salvaEProgramma(sessione.saltaAlProssimo(DateTime.now()));
  }

  Future<void> termina() => _salvaEProgramma(null);
}
