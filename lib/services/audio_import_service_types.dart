import 'package:file_picker/file_picker.dart';

/// Un file audio importato e copiato nei documenti dell'app.
class AudioImportato {
  /// Nome del file nella cartella audio dell'app (non un percorso assoluto:
  /// i percorsi assoluti cambiano tra dispositivi e reinstallazioni).
  /// Usare [AudioImportService.percorsoAssoluto] per ottenere il percorso
  /// completo sul dispositivo corrente.
  final String percorsoLocale;
  final String nomeFile;
  final int dimensioneByte;

  const AudioImportato({
    required this.percorsoLocale,
    required this.nomeFile,
    required this.dimensioneByte,
  });
}

/// Importazione e gestione locale dei file audio.
///
/// iOS non permette a un'app di leggere la libreria di Memo Vocali: le
/// registrazioni arrivano qui tramite il selettore di file (dopo averle
/// salvate in File) oppure condividendole direttamente verso Scheduling.
/// In entrambi i casi l'audio viene copiato nei documenti dell'app, così
/// resta disponibile anche se l'originale viene spostato o eliminato.
abstract class AudioImportService {
  /// Vero quando l'importazione audio è disponibile su questa piattaforma.
  bool get supportato;

  /// Copia un file scelto con il selettore di sistema nei documenti
  /// dell'app e restituisce i dati della copia.
  Future<AudioImportato> importa(PlatformFile file);

  /// Copia nei documenti dell'app un file già presente sul dispositivo
  /// (ad esempio una memo vocale condivisa verso Scheduling).
  Future<AudioImportato> importaDaPercorso(String percorso, String nomeFile);

  /// Percorso assoluto sul dispositivo corrente per un riferimento salvato
  /// in [AudioImportato.percorsoLocale] (accetta anche percorsi assoluti).
  Future<String> percorsoAssoluto(String riferimento);

  /// Durata dell'audio in secondi, null se non è stato possibile leggerla.
  Future<int?> durataSecondi(String percorso);

  /// Vero se la copia locale dell'audio esiste ancora.
  Future<bool> esiste(String percorso);

  /// Elimina la copia locale dell'audio, se esiste.
  Future<void> elimina(String percorso);

  /// Estensioni audio accettate dal selettore di file.
  static const List<String> estensioniAudio = [
    'm4a',
    'mp3',
    'wav',
    'aac',
    'caf',
    'aiff',
    'flac',
    'ogg',
    'opus',
    'mp4',
    'mov',
  ];
}
