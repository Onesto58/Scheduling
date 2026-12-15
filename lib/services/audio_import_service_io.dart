import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import 'audio_import_service_types.dart';

export 'audio_import_service_types.dart';

class _AudioImportServiceIo implements AudioImportService {
  @override
  bool get supportato => true;

  Future<Directory> _cartellaAudio() async {
    final documenti = await getApplicationDocumentsDirectory();
    final cartella = Directory('${documenti.path}/trascrizioni_audio');
    if (!await cartella.exists()) {
      await cartella.create(recursive: true);
    }
    return cartella;
  }

  String _nomeSicuro(String nomeFile) {
    var nome = nomeFile.trim();
    if (nome.isEmpty) nome = 'registrazione.m4a';
    nome = nome.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    if (!nome.contains('.')) nome = '$nome.m4a';
    return nome;
  }

  Future<File> _fileDestinazione(String nomeFile) async {
    final cartella = await _cartellaAudio();
    final prefisso = DateTime.now().millisecondsSinceEpoch;
    return File('${cartella.path}/${prefisso}_${_nomeSicuro(nomeFile)}');
  }

  @override
  Future<AudioImportato> importa(PlatformFile file) async {
    final destinazione = await _fileDestinazione(file.name);
    final sink = destinazione.openWrite();
    try {
      await sink.addStream(file.readAsByteStream());
      await sink.close();
    } catch (_) {
      await sink.close();
      if (await destinazione.exists()) await destinazione.delete();
      rethrow;
    }
    return AudioImportato(
      percorsoLocale: destinazione.path.split('/').last,
      nomeFile: file.name,
      dimensioneByte: await destinazione.length(),
    );
  }

  @override
  Future<AudioImportato> importaDaPercorso(
    String percorso,
    String nomeFile,
  ) async {
    final origine = File(percorso);
    if (!await origine.exists()) {
      throw StateError('File audio non trovato: $nomeFile');
    }
    final destinazione = await _fileDestinazione(nomeFile);
    await origine.copy(destinazione.path);
    // Se l'originale è nella cartella di passaggio dell'app (file condivisi
    // verso Scheduling), lo rimuoviamo dopo la copia.
    if (percorso.contains('trascrizioni_inbox')) {
      try {
        await origine.delete();
      } catch (_) {
        // La pulizia non deve far fallire l'importazione.
      }
    }
    return AudioImportato(
      percorsoLocale: destinazione.path.split('/').last,
      nomeFile: nomeFile,
      dimensioneByte: await destinazione.length(),
    );
  }

  @override
  Future<String> percorsoAssoluto(String riferimento) async {
    if (riferimento.startsWith('/')) return riferimento;
    final cartella = await _cartellaAudio();
    return '${cartella.path}/$riferimento';
  }

  @override
  Future<int?> durataSecondi(String percorso) async {
    final player = AudioPlayer();
    try {
      final durata = await player.setFilePath(await percorsoAssoluto(percorso));
      return durata?.inSeconds;
    } catch (_) {
      return null;
    } finally {
      await player.dispose();
    }
  }

  @override
  Future<bool> esiste(String percorso) async {
    if (percorso.isEmpty) return false;
    return File(await percorsoAssoluto(percorso)).exists();
  }

  @override
  Future<void> elimina(String percorso) async {
    if (percorso.isEmpty) return;
    final file = File(await percorsoAssoluto(percorso));
    if (await file.exists()) {
      await file.delete();
    }
  }
}

AudioImportService creaAudioImportService() => _AudioImportServiceIo();
