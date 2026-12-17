import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/libro.dart';
import '../services/libri_service.dart';
import '../services/libro_file_service.dart';
import '../services/libro_parser_service.dart';
import 'theme_provider.dart';

final libriServiceProvider = Provider((ref) => LibriFirestoreService());

final libriStreamProvider = StreamProvider<List<Libro>>((ref) {
  ref.keepAlive();
  final service = ref.watch(libriServiceProvider);
  return service.getLibri();
});

final libroFileServiceProvider = Provider<LibroFileService>(
  (ref) => creaLibroFileService(),
);

/// L'estensione del file di un libro, per ritrovare il file locale.
String estensioneLibro(Libro libro) {
  final nome = libro.nomeFile;
  final punto = nome.lastIndexOf('.');
  return punto >= 0 ? nome.substring(punto + 1).toLowerCase() : '';
}

/// Il riferimento locale del file di un libro.
String riferimentoLibro(LibroFileService servizio, Libro libro) {
  return servizio.riferimentoPer(libro.id, estensioneLibro(libro));
}

/// L'impronta SHA-256 di un file libro: è l'identità del libro in
/// libreria, uguale su ogni dispositivo.
String improntaLibro(List<int> bytes) {
  return sha256.convert(bytes).toString();
}

/// Legge tutti i byte di un file scelto con il selettore di file.
Future<Uint8List> leggiByteFile(PlatformFile file) async {
  final buffer = BytesBuilder(copy: false);
  await for (final pezzo in file.readAsByteStream()) {
    buffer.add(pezzo);
  }
  return buffer.takeBytes();
}

/// Il contenuto analizzato di un libro, caricato dal file locale.
///
/// Se il file non è su questo dispositivo lancia
/// [LibroFileMancanteException]: la schermata chiede di selezionare di
/// nuovo il file e verifica che l'impronta corrisponda.
final contenutoLibroProvider = FutureProvider.family<LibroAnalizzato, Libro>((
  ref,
  libro,
) async {
  ref.keepAlive();
  final servizioFile = ref.watch(libroFileServiceProvider);
  final bytes = await servizioFile.leggi(riferimentoLibro(servizioFile, libro));
  if (bytes == null) {
    throw const LibroFileMancanteException(
      'Il file di questo libro non è su questo dispositivo.',
    );
  }
  final password = await leggiPasswordLibro(libro.id);
  return analizzaLibro(bytes, libro.nomeFile, password: password ?? '');
});

/// I byte originali del file di un libro (servono al visualizzatore PDF).
final byteLibroProvider = FutureProvider.family<List<int>?, Libro>((
  ref,
  libro,
) async {
  ref.keepAlive();
  final servizioFile = ref.watch(libroFileServiceProvider);
  return servizioFile.leggi(riferimentoLibro(servizioFile, libro));
});

const _secureStorage = FlutterSecureStorage();

/// La password salvata per un PDF cifrato, se Luca l'ha inserita prima.
Future<String?> leggiPasswordLibro(String impronta) async {
  try {
    return await _secureStorage.read(key: 'libro_password_$impronta');
  } catch (_) {
    return null;
  }
}

/// Salva la password di un PDF cifrato nel portachiavi del dispositivo.
Future<void> salvaPasswordLibro(String impronta, String password) async {
  try {
    await _secureStorage.write(
      key: 'libro_password_$impronta',
      value: password,
    );
  } catch (_) {
    // Senza portachiavi la password verrà chiesta a ogni apertura.
  }
}

/// Tema di lettura del lettore, indipendente dal tema dell'app.
enum TemaLettura {
  chiaro('Chiaro'),
  seppia('Seppia'),
  scuro('Scuro');

  const TemaLettura(this.label);

  final String label;

  static TemaLettura fromString(String? value) {
    return TemaLettura.values.firstWhere(
      (tema) => tema.name == value,
      orElse: () => TemaLettura.chiaro,
    );
  }
}

/// Le impostazioni di lettura scelte da Luca, conservate sul dispositivo.
class ImpostazioniLettura {
  final double dimensioneCarattere;
  final bool serif;
  final double interlinea;
  final TemaLettura tema;
  final int paroleAlMinuto;
  final int parolePerVolta;

  const ImpostazioniLettura({
    this.dimensioneCarattere = 18,
    this.serif = true,
    this.interlinea = 1.5,
    this.tema = TemaLettura.chiaro,
    this.paroleAlMinuto = 300,
    this.parolePerVolta = 1,
  });

  ImpostazioniLettura copyWith({
    double? dimensioneCarattere,
    bool? serif,
    double? interlinea,
    TemaLettura? tema,
    int? paroleAlMinuto,
    int? parolePerVolta,
  }) {
    return ImpostazioniLettura(
      dimensioneCarattere: dimensioneCarattere ?? this.dimensioneCarattere,
      serif: serif ?? this.serif,
      interlinea: interlinea ?? this.interlinea,
      tema: tema ?? this.tema,
      paroleAlMinuto: paroleAlMinuto ?? this.paroleAlMinuto,
      parolePerVolta: parolePerVolta ?? this.parolePerVolta,
    );
  }
}

const String _dimensioneKey = 'libri_dimensione_carattere';
const String _serifKey = 'libri_serif';
const String _interlineaKey = 'libri_interlinea';
const String _temaKey = 'libri_tema_lettura';
const String _ppmKey = 'libri_parole_al_minuto';
const String _parolePerVoltaKey = 'libri_parole_per_volta';

final impostazioniLetturaProvider =
    NotifierProvider<ImpostazioniLetturaNotifier, ImpostazioniLettura>(
      ImpostazioniLetturaNotifier.new,
    );

class ImpostazioniLetturaNotifier extends Notifier<ImpostazioniLettura> {
  late SharedPreferences _prefs;

  @override
  ImpostazioniLettura build() {
    _prefs = ref.watch(sharedPreferencesProvider);
    return ImpostazioniLettura(
      dimensioneCarattere: _prefs.getDouble(_dimensioneKey) ?? 18,
      serif: _prefs.getBool(_serifKey) ?? true,
      interlinea: _prefs.getDouble(_interlineaKey) ?? 1.5,
      tema: TemaLettura.fromString(_prefs.getString(_temaKey)),
      paroleAlMinuto: _prefs.getInt(_ppmKey) ?? 300,
      parolePerVolta: _prefs.getInt(_parolePerVoltaKey) ?? 1,
    );
  }

  void aggiorna(ImpostazioniLettura nuove) {
    state = nuove;
    _prefs.setDouble(_dimensioneKey, nuove.dimensioneCarattere);
    _prefs.setBool(_serifKey, nuove.serif);
    _prefs.setDouble(_interlineaKey, nuove.interlinea);
    _prefs.setString(_temaKey, nuove.tema.name);
    _prefs.setInt(_ppmKey, nuove.paroleAlMinuto);
    _prefs.setInt(_parolePerVoltaKey, nuove.parolePerVolta);
  }
}

/// Decodifica la miniatura della copertina di un libro, se presente.
List<int>? byteCopertina(Libro libro) {
  final base64 = libro.copertinaBase64;
  if (base64 == null || base64.isEmpty) return null;
  try {
    return base64Decode(base64);
  } catch (_) {
    return null;
  }
}
