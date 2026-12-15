import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/trascrizione.dart';
import '../services/audio_import_service.dart';
import '../services/trascrizione_engine.dart';
import '../services/trascrizioni_service.dart';
import 'theme_provider.dart';

final trascrizioniServiceProvider = Provider(
  (ref) => TrascrizioniFirestoreService(),
);

final trascrizioniStreamProvider = StreamProvider<List<Trascrizione>>((ref) {
  ref.keepAlive();
  final service = ref.watch(trascrizioniServiceProvider);
  return service.getTrascrizioni();
});

final trascrizioneEngineProvider = Provider<TrascrizioneEngine>(
  (ref) => creaTrascrizioneEngine(),
);

final audioImportServiceProvider = Provider<AudioImportService>(
  (ref) => creaAudioImportService(),
);

/// Percorso di un audio condiviso verso Scheduling (ad esempio da Memo
/// Vocali) in attesa di essere importato nel modulo Trascrizioni.
final pendingAudioProvider = NotifierProvider<PendingAudioNotifier, String?>(
  PendingAudioNotifier.new,
);

class PendingAudioNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void imposta(String? percorso) {
    state = percorso;
  }

  void consuma() {
    state = null;
  }
}

const String _modelloKey = 'trascrizioni_modello';
const String _linguaKey = 'trascrizioni_lingua';

/// Modello Whisper scelto per le trascrizioni automatiche.
final modelloTrascrizioneProvider =
    NotifierProvider<ModelloTrascrizioneNotifier, ModelloTrascrizione>(
      ModelloTrascrizioneNotifier.new,
    );

class ModelloTrascrizioneNotifier extends Notifier<ModelloTrascrizione> {
  late SharedPreferences _prefs;

  @override
  ModelloTrascrizione build() {
    _prefs = ref.watch(sharedPreferencesProvider);
    return ModelloTrascrizione.fromString(_prefs.getString(_modelloKey));
  }

  void imposta(ModelloTrascrizione modello) {
    state = modello;
    _prefs.setString(_modelloKey, modello.name);
  }
}

/// Lingua scelta per le trascrizioni automatiche.
final linguaTrascrizioneProvider =
    NotifierProvider<LinguaTrascrizioneNotifier, String>(
      LinguaTrascrizioneNotifier.new,
    );

class LinguaTrascrizioneNotifier extends Notifier<String> {
  late SharedPreferences _prefs;

  @override
  String build() {
    _prefs = ref.watch(sharedPreferencesProvider);
    return _prefs.getString(_linguaKey) ?? 'it';
  }

  void imposta(String lingua) {
    state = lingua;
    _prefs.setString(_linguaKey, lingua);
  }
}
