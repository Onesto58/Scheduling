import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/intervallo.dart';

/// Live Activity iOS per la sessione intervalli: mostra intervallo
/// corrente, conto alla rovescia e prossimo intervallo sulla
/// schermata di blocco e nella Dynamic Island.
///
/// Gli aggiornamenti sono locali: lo stato contiene gli orari
/// assoluti, quindi il conto alla rovescia avanza da solo. Serve
/// un aggiornamento solo al cambio di intervallo, in pausa/ripresa
/// e quando l'app torna in primo piano.
class LiveActivityService {
  static final LiveActivityService _instance = LiveActivityService._();
  factory LiveActivityService() => _instance;
  LiveActivityService._();

  static const MethodChannel _channel = MethodChannel(
    'scheduling/live_activity',
  );

  bool get _supportata =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<bool> startOrUpdate(SessioneIntervalli sessione) async {
    if (!_supportata || !sessione.liveActivityAttiva) return false;
    final adesso = DateTime.now();
    final stato = sessione.statoA(adesso);
    if (stato.fase == FaseSessione.completata) {
      await end();
      return false;
    }

    final orari = sessione.orariInizio();
    final inAttesa = stato.fase == FaseSessione.inAttesa;
    final indice = inAttesa ? 0 : stato.indiceCorrente;
    final corrente = sessione.intervalli[indice];
    final prossimo = indice + 1 < sessione.intervalli.length
        ? sessione.intervalli[indice + 1]
        : null;

    DateTime inizioIntervallo;
    DateTime fineIntervallo;
    if (inAttesa) {
      inizioIntervallo = orari.first;
      fineIntervallo = inizioIntervallo.add(corrente.durata);
    } else if (sessione.inPausa) {
      inizioIntervallo = adesso.subtract(stato.trascorsoCorrente);
      fineIntervallo = adesso.add(stato.rimanenteCorrente);
    } else {
      inizioIntervallo = orari[indice];
      fineIntervallo = inizioIntervallo.add(corrente.durata);
    }

    var fineTotale = sessione.finePrevista;
    final pausaIniziata = sessione.pausaIniziata;
    if (pausaIniziata != null) {
      fineTotale = fineTotale.add(adesso.difference(pausaIniziata));
    }

    try {
      final ok = await _channel.invokeMethod<bool>('startOrUpdate', {
        'titolo': sessione.titolo,
        'nomeIntervallo': corrente.nome,
        'inizioMs': inizioIntervallo.millisecondsSinceEpoch,
        'fineMs': fineIntervallo.millisecondsSinceEpoch,
        'nomeProssimo': prossimo?.nome,
        'durataProssimoSecondi': prossimo?.durataSecondi,
        'fineTotaleMs': fineTotale.millisecondsSinceEpoch,
        'inPausa': sessione.inPausa,
        'inAttesa': inAttesa,
        'rimanenteSecondi': stato.rimanenteCorrente.inSeconds,
      });
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> end() async {
    if (!_supportata) return;
    try {
      await _channel.invokeMethod<bool>('end');
    } on MissingPluginException {
      // Piattaforma senza Live Activity: niente da chiudere.
    } on PlatformException {
      // Chiusura non riuscita: l'attività scade da sola a fine sessione.
    }
  }
}
