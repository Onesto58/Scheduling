import '../models/trascrizione.dart';

/// Modelli di trascrizione automatica disponibili sul dispositivo.
///
/// I modelli più grandi sono più precisi ma più lenti e occupano più
/// spazio: vengono scaricati una sola volta, alla prima trascrizione.
enum ModelloTrascrizione {
  veloce('Veloce', 'Più rapido, precisione ridotta'),
  consigliato('Consigliato', 'Buon equilibrio tra velocità e precisione'),
  preciso('Preciso', 'Più lento, migliore precisione');

  const ModelloTrascrizione(this.label, this.descrizione);

  final String label;
  final String descrizione;

  static ModelloTrascrizione fromString(String? value) {
    return ModelloTrascrizione.values.firstWhere(
      (modello) => modello.name == value,
      orElse: () => ModelloTrascrizione.consigliato,
    );
  }
}

/// Risultato di una trascrizione automatica.
class RisultatoTrascrizione {
  final String testo;
  final List<SegmentoTrascrizione> segmenti;

  const RisultatoTrascrizione({required this.testo, required this.segmenti});
}

/// Motore di trascrizione automatica.
///
/// Su iPhone e Android usa Whisper in locale (nessun server, nessuna chiave
/// API, l'audio non lascia il dispositivo). Sul web non è disponibile: lì il
/// modulo permette di leggere e correggere le trascrizioni sincronizzate.
abstract class TrascrizioneEngine {
  /// Vero quando la trascrizione automatica è disponibile su questa
  /// piattaforma.
  bool get supportato;

  /// Vero quando il modello è già stato scaricato sul dispositivo.
  Future<bool> modelloPronto(ModelloTrascrizione modello);

  /// Dimensione del download del modello, in byte.
  Future<int> dimensioneModello(ModelloTrascrizione modello);

  /// Scarica il modello se non è già presente. Può richiedere tempo e
  /// connessione: va chiamato solo dopo la conferma dell'utente.
  Future<void> scaricaModello(ModelloTrascrizione modello);

  /// Trascrive il file audio in [percorsoAudio].
  ///
  /// [lingua] è un codice Whisper (`it`, `en`, ...) oppure `auto`.
  /// [onProgress] riceve l'avanzamento in percentuale (0-100).
  Future<RisultatoTrascrizione> trascrivi({
    required String percorsoAudio,
    required ModelloTrascrizione modello,
    required String lingua,
    void Function(int percento)? onProgress,
  });
}
