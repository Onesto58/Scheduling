import 'trascrizione_engine_types.dart';

export 'trascrizione_engine_types.dart';

/// Implementazione per le piattaforme senza trascrizione locale (web).
class _TrascrizioneEngineStub implements TrascrizioneEngine {
  @override
  bool get supportato => false;

  Never _nonSupportato() {
    throw UnsupportedError(
      'La trascrizione automatica è disponibile nell\'app su iPhone e '
      'Android. Da qui puoi leggere e correggere il testo.',
    );
  }

  @override
  Future<bool> modelloPronto(ModelloTrascrizione modello) async => false;

  @override
  Future<int> dimensioneModello(ModelloTrascrizione modello) async => 0;

  @override
  Future<void> scaricaModello(ModelloTrascrizione modello) async {
    _nonSupportato();
  }

  @override
  Future<RisultatoTrascrizione> trascrivi({
    required String percorsoAudio,
    required ModelloTrascrizione modello,
    required String lingua,
    void Function(int percento)? onProgress,
  }) async {
    _nonSupportato();
  }
}

TrascrizioneEngine creaTrascrizioneEngine() => _TrascrizioneEngineStub();
