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
      suppressNonSpeechTokens: true,
      initialPrompt: lingua == 'it'
          ? 'Trascrizione in italiano, con punteggiatura corretta.'
          : null,
      onProgress: onProgress,
    );
    if (risultato == null) {
      throw StateError('La trascrizione non ha prodotto un risultato.');
    }
    final segmenti = <SegmentoTrascrizione>[];
    for (final segmento in risultato.transcription.segments ?? []) {
      final testo = segmento.text.trim();
      if (testo.isEmpty) continue;
      segmenti.add(
        SegmentoTrascrizione(
          inizioMs: segmento.fromTs.inMilliseconds,
          fineMs: segmento.toTs.inMilliseconds,
          testo: testo,
        ),
      );
    }
    return RisultatoTrascrizione(
      testo: risultato.transcription.text.trim(),
      segmenti: segmenti,
    );
  }
}

TrascrizioneEngine creaTrascrizioneEngine() => _TrascrizioneEngineWhisper();
