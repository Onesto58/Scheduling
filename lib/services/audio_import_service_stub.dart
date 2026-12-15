import 'package:file_picker/file_picker.dart';

import 'audio_import_service_types.dart';

export 'audio_import_service_types.dart';

/// Implementazione per le piattaforme senza file locali (web).
class _AudioImportServiceStub implements AudioImportService {
  @override
  bool get supportato => false;

  Never _nonSupportato() {
    throw UnsupportedError(
      'L\'importazione audio è disponibile nell\'app su iPhone e Android. '
      'Da qui puoi leggere e correggere le trascrizioni sincronizzate.',
    );
  }

  @override
  Future<AudioImportato> importa(PlatformFile file) async {
    _nonSupportato();
  }

  @override
  Future<AudioImportato> importaDaPercorso(
    String percorso,
    String nomeFile,
  ) async {
    _nonSupportato();
  }

  @override
  Future<String> percorsoAssoluto(String riferimento) async => riferimento;

  @override
  Future<int?> durataSecondi(String percorso) async => null;

  @override
  Future<bool> esiste(String percorso) async => false;

  @override
  Future<void> elimina(String percorso) async {}
}

AudioImportService creaAudioImportService() => _AudioImportServiceStub();
