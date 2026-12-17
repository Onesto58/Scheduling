import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'libro_file_service_types.dart';

export 'libro_file_service_types.dart';

class _LibroFileServiceIo implements LibroFileService {
  Future<Directory> _cartellaLibri() async {
    final documenti = await getApplicationDocumentsDirectory();
    final cartella = Directory('${documenti.path}/libri');
    if (!await cartella.exists()) {
      await cartella.create(recursive: true);
    }
    return cartella;
  }

  @override
  String riferimentoPer(String impronta, String estensione) {
    final est = estensione.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    return est.isEmpty ? impronta : '$impronta.$est';
  }

  Future<File> _file(String riferimento) async {
    final cartella = await _cartellaLibri();
    return File('${cartella.path}/$riferimento');
  }

  @override
  Future<String> salva(
    String impronta,
    String estensione,
    Uint8List bytes,
  ) async {
    final riferimento = riferimentoPer(impronta, estensione);
    final file = await _file(riferimento);
    await file.writeAsBytes(bytes, flush: true);
    return riferimento;
  }

  @override
  Future<Uint8List?> leggi(String riferimento) async {
    final file = await _file(riferimento);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<bool> esiste(String riferimento) async {
    final file = await _file(riferimento);
    return file.exists();
  }

  @override
  Future<void> elimina(String riferimento) async {
    final file = await _file(riferimento);
    if (await file.exists()) await file.delete();
  }
}

LibroFileService creaLibroFileService() => _LibroFileServiceIo();
