import 'dart:io';

import 'package:whisper_ggml/whisper_ggml.dart';

import '../models/trascrizione.dart';
import 'trascrizione_engine_types.dart';

export 'trascrizione_engine_types.dart';

/// Trascrizione locale con Whisper (whisper.cpp tramite whisper_ggml).
///
/// Gestisce direttamente i file delle memo vocali (.m4a) e gli altri formati
/// comuni: la conversione nel formato richiesto da Whisper avviene in
/// automatico sul dispositivo.
class _TrascrizioneEngineWhisper implements TrascrizioneEngine {
  final WhisperController _controller = WhisperController();

  WhisperModel _modelloWhisper(ModelloTrascrizione modello) {
    switch (modello) {
      case ModelloTrascrizione.veloce:
        return WhisperModel.tiny;
      case ModelloTrascrizione.consigliato:
        return WhisperModel.base;
      case ModelloTrascrizione.preciso:
        return WhisperModel.small;
    }
  }

  @override
  bool get supportato => true;

  @override
  Future<bool> modelloPronto(ModelloTrascrizione modello) async {
    final whisperModel = _modelloWhisper(modello);
    final percorso = await _controller.getPath(whisperModel);
    final file = File(percorso);
    if (!await file.exists()) return false;
    return await file.length() == whisperModel.sizeBytes;
  }

  @override
  Future<int> dimensioneModello(ModelloTrascrizione modello) async {
    return _modelloWhisper(modello).sizeBytes;
  }

  @override
  Future<void> scaricaModello(ModelloTrascrizione modello) async {
    await _controller.downloadModel(_modelloWhisper(modello));
  }

  @override
  Future<RisultatoTrascrizione> trascrivi({
    required String percorsoAudio,
    required ModelloTrascrizione modello,
    required String lingua,
    void Function(int percento)? onProgress,
  }) async {
    final risultato = await _controller.transcribe(
      model: _modelloWhisper(modello),
      audioPath: percorsoAudio,
      lang: lingua,
      withSegments: true,
      // Tempi per parola: i tempi dei segmenti "a frase" di Whisper sono
      // spesso spostati rispetto all'audio, quelli per parola permettono
      // di costruire blocchi allineati molto meglio.
      splitOnWord: true,
      suppressNonSpeechTokens: true,
      initialPrompt: lingua == 'it'
          ? 'Trascrizione in italiano, con punteggiatura corretta.'
          : null,
      onProgress: onProgress,
    );
    if (risultato == null) {
      throw StateError('La trascrizione non ha prodotto un risultato.');
    }
    final parole = <SegmentoTrascrizione>[];
    for (final segmento in risultato.transcription.segments ?? []) {
      if (segmento.text.trim().isEmpty) continue;
      parole.add(
        SegmentoTrascrizione(
          inizioMs: segmento.fromTs.inMilliseconds,
          fineMs: segmento.toTs.inMilliseconds,
          testo: segmento.text,
        ),
      );
    }
    final segmenti = _raggruppaParole(parole);
    final testo = segmenti.isNotEmpty
        ? segmenti.map((s) => s.testo).join(' ')
        : risultato.transcription.text.trim();
    return RisultatoTrascrizione(testo: testo, segmenti: segmenti);
  }

  /// Raggruppa le parole con i tempi in blocchi leggibili (frasi brevi),
  /// chiudendo un blocco alle pause, alla punteggiatura di fine frase o
  /// quando diventa troppo lungo.
  List<SegmentoTrascrizione> _raggruppaParole(
    List<SegmentoTrascrizione> parole,
  ) {
    final blocchi = <SegmentoTrascrizione>[];
    var gruppo = <SegmentoTrascrizione>[];

    void chiudiGruppo() {
      if (gruppo.isEmpty) return;
      final testo = gruppo
          .map((p) => p.testo)
          .join()
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final inizio = gruppo.first.inizioMs;
      var fine = gruppo.last.fineMs;
      if (fine <= inizio) fine = inizio + 200;
      if (testo.isNotEmpty) {
        blocchi.add(
          SegmentoTrascrizione(inizioMs: inizio, fineMs: fine, testo: testo),
        );
      }
      gruppo = [];
    }

    for (final parola in parole) {
      if (gruppo.isNotEmpty) {
        final pausa = parola.inizioMs - gruppo.last.fineMs;
        final durataGruppo = parola.fineMs - gruppo.first.inizioMs;
        if (pausa > 700 || durataGruppo > 12000 || gruppo.length >= 18) {
          chiudiGruppo();
        }
      }
      gruppo.add(parola);
      final testoParola = parola.testo.trim();
      final fineFrase =
          testoParola.endsWith('.') ||
          testoParola.endsWith('!') ||
          testoParola.endsWith('?') ||
          testoParola.endsWith('…');
      if (fineFrase && gruppo.length >= 3) {
        chiudiGruppo();
      }
    }
    chiudiGruppo();
    return blocchi;
  }
}

TrascrizioneEngine creaTrascrizioneEngine() => _TrascrizioneEngineWhisper();
