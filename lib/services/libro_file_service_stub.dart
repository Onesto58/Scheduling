import 'dart:typed_data';

import 'libro_file_service_types.dart';

export 'libro_file_service_types.dart';

/// Implementazione per il web: i file dei libri restano in memoria per la
/// sessione. Alla riapertura il file va selezionato di nuovo; l'impronta
/// lo riconosce e la lettura riprende dal punto salvato su Firestore.
class _LibroFileServiceStub implements LibroFileService {
  static final Map<String, Uint8List> _memoria = {};

  @override
  String riferimentoPer(String impronta, String estensione) {
    final est = estensione.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    return est.isEmpty ? impronta : '$impronta.$est';
  }

  @override
  Future<String> salva(
    String impronta,
    String estensione,
    Uint8List bytes,
  ) async {
    final riferimento = riferimentoPer(impronta, estensione);
    _memoria[riferimento] = bytes;
    return riferimento;
  }

  @override
  Future<Uint8List?> leggi(String riferimento) async => _memoria[riferimento];

  @override
  Future<bool> esiste(String riferimento) async =>
      _memoria.containsKey(riferimento);

  @override
  Future<void> elimina(String riferimento) async {
    _memoria.remove(riferimento);
  }
}

LibroFileService creaLibroFileService() => _LibroFileServiceStub();
