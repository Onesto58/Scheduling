import 'dart:typed_data';

/// Conserva i file dei libri sul dispositivo.
///
/// Come per gli audio delle trascrizioni, il file resta locale: su
/// Firestore viaggiano solo metadati, progresso e segnalibri. Sul web il
/// file vive in memoria per la sessione e va selezionato di nuovo alla
/// riapertura; l'impronta SHA-256 lo riconosce e riprende la lettura dal
/// punto salvato.
abstract class LibroFileService {
  /// Salva i byte del libro e restituisce il riferimento locale
  /// (nome del file nella cartella dei libri).
  Future<String> salva(String impronta, String estensione, Uint8List bytes);

  /// I byte del libro, o null se il file non è su questo dispositivo.
  Future<Uint8List?> leggi(String riferimento);

  /// Vero se il file del libro è presente su questo dispositivo.
  Future<bool> esiste(String riferimento);

  /// Elimina il file del libro da questo dispositivo.
  Future<void> elimina(String riferimento);

  /// Il riferimento locale di un libro dalla sua impronta ed estensione.
  String riferimentoPer(String impronta, String estensione);
}
