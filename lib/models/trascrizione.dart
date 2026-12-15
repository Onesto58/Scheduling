/// Stato di una trascrizione.
enum StatoTrascrizione {
  daTrascrivere('Da trascrivere'),
  inTrascrizione('Trascrizione in corso'),
  completata('Completata'),
  errore('Errore');

  const StatoTrascrizione(this.label);

  final String label;

  static StatoTrascrizione fromString(String? value) {
    return StatoTrascrizione.values.firstWhere(
      (stato) => stato.name == value,
      orElse: () => StatoTrascrizione.daTrascrivere,
    );
  }
}

/// Un segmento di trascrizione con i tempi nell'audio originale.
/// Toccare un segmento permette di saltare a quel punto della registrazione.
class SegmentoTrascrizione {
  final int inizioMs;
  final int fineMs;
  final String testo;

  /// Persona che parla in questo blocco: 0 o 1, null se non assegnato.
  /// I nomi delle due persone sono in [Trascrizione.nomiParlanti].
  final int? parlante;

  const SegmentoTrascrizione({
    required this.inizioMs,
    required this.fineMs,
    required this.testo,
    this.parlante,
  });

  Duration get inizio => Duration(milliseconds: inizioMs);
  Duration get fine => Duration(milliseconds: fineMs);

  SegmentoTrascrizione copyWith({
    int? inizioMs,
    int? fineMs,
    String? testo,
    int? parlante,
    bool rimuoviParlante = false,
  }) {
    return SegmentoTrascrizione(
      inizioMs: inizioMs ?? this.inizioMs,
      fineMs: fineMs ?? this.fineMs,
      testo: testo ?? this.testo,
      parlante: rimuoviParlante ? null : (parlante ?? this.parlante),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'inizioMs': inizioMs,
      'fineMs': fineMs,
      'testo': testo,
      'parlante': ?parlante,
    };
  }

  factory SegmentoTrascrizione.fromMap(Map<String, dynamic> map) {
    final parlante = (map['parlante'] as num?)?.toInt();
    return SegmentoTrascrizione(
      inizioMs: (map['inizioMs'] as num?)?.toInt() ?? 0,
      fineMs: (map['fineMs'] as num?)?.toInt() ?? 0,
      testo: map['testo'] as String? ?? '',
      parlante: (parlante == 0 || parlante == 1) ? parlante : null,
    );
  }
}

/// Una registrazione audio con la sua trascrizione.
///
/// Il testo e i metadati sono sincronizzati su Firestore (collezione
/// `trascrizioni`), come le bobine. Il file audio invece resta sul
/// dispositivo in cui è stato importato: [percorsoLocale] punta alla copia
/// salvata nei documenti dell'app e sugli altri dispositivi l'audio non è
/// disponibile, ma il testo sì.
class Trascrizione {
  final String id;
  final String titolo;

  /// Nome del file audio originale (es. la memo vocale esportata).
  final String nomeFile;

  /// Nome del file della copia locale dell'audio nella cartella audio
  /// dell'app, null se non c'è audio (trascrizione scritta a mano).
  /// Il percorso assoluto va ricavato con
  /// AudioImportService.percorsoAssoluto: su un altro dispositivo il file
  /// non esiste e l'audio risulta mancante, ma il testo resta disponibile.
  final String? percorsoLocale;

  final int dimensioneByte;
  final int durataSecondi;

  /// Testo della trascrizione, modificabile a mano.
  final String testo;

  /// Segmenti con i tempi, prodotti dalla trascrizione automatica.
  final List<SegmentoTrascrizione> segmenti;

  /// Nomi delle due persone della conversazione (indice 0 e 1).
  /// Può essere vuota o contenere stringhe vuote: in quel caso l'app
  /// mostra "Persona 1" e "Persona 2".
  final List<String> nomiParlanti;

  /// Correzione di sincronia dei segmenti, in millisecondi: viene sommata
  /// ai tempi dei blocchi per allinearli all'audio originale. I tempi
  /// stimati da Whisper possono infatti essere spostati di qualche
  /// frazione di secondo o di pochi secondi.
  final int offsetMs;

  final StatoTrascrizione stato;

  /// Nome del modello usato per l'ultima trascrizione automatica.
  final String modelloUsato;

  /// Lingua usata per l'ultima trascrizione automatica (it, en, auto...).
  final String lingua;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  const Trascrizione({
    required this.id,
    required this.titolo,
    this.nomeFile = '',
    this.percorsoLocale,
    this.dimensioneByte = 0,
    this.durataSecondi = 0,
    this.testo = '',
    this.segmenti = const [],
    this.nomiParlanti = const [],
    this.offsetMs = 0,
    this.stato = StatoTrascrizione.daTrascrivere,
    this.modelloUsato = '',
    this.lingua = 'it',
    this.createdAt,
    this.updatedAt,
  });

  bool get haAudio => percorsoLocale != null && percorsoLocale!.isNotEmpty;

  bool get haTesto => testo.trim().isNotEmpty;

  /// True se almeno un blocco è stato assegnato a una persona.
  bool get haParlanti => segmenti.any((s) => s.parlante != null);

  /// Nome da mostrare per la persona [indice] (0 o 1).
  String nomeParlante(int indice) {
    if (indice >= 0 && indice < nomiParlanti.length) {
      final nome = nomiParlanti[indice].trim();
      if (nome.isNotEmpty) return nome;
    }
    return 'Persona ${indice + 1}';
  }

  /// Testo completo composto dai blocchi: i blocchi consecutivi della
  /// stessa persona formano un paragrafo. Con [conNomi] ogni paragrafo
  /// assegnato è preceduto dal nome di chi parla. Senza blocchi
  /// restituisce [testo].
  String testoComposto({bool conNomi = false}) {
    if (segmenti.isEmpty) return testo;
    final paragrafi = <String>[];
    int? parlanteCorrente;
    final buffer = StringBuffer();
    void chiudiParagrafo() {
      final contenuto = buffer.toString().trim();
      buffer.clear();
      if (contenuto.isEmpty) return;
      final parlante = parlanteCorrente;
      if (conNomi && parlante != null) {
        paragrafi.add('${nomeParlante(parlante)}: $contenuto');
      } else {
        paragrafi.add(contenuto);
      }
    }

    for (final segmento in segmenti) {
      if (segmento.parlante != parlanteCorrente && buffer.isNotEmpty) {
        chiudiParagrafo();
      }
      parlanteCorrente = segmento.parlante;
      final parte = segmento.testo.trim();
      if (parte.isEmpty) continue;
      if (buffer.isNotEmpty) buffer.write(' ');
      buffer.write(parte);
    }
    chiudiParagrafo();
    return paragrafi.join('\n\n');
  }

  int get numeroParole {
    final pulito = testo.trim();
    if (pulito.isEmpty) return 0;
    return pulito.split(RegExp(r'\s+')).length;
  }

  /// Prime parole del testo, per le anteprime nelle liste.
  String get anteprima {
    final pulito = testo.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (pulito.length <= 140) return pulito;
    return '${pulito.substring(0, 140)}…';
  }

  Map<String, dynamic> toMap() {
    return {
      'titolo': titolo,
      'nomeFile': nomeFile,
      'percorsoLocale': percorsoLocale,
      'dimensioneByte': dimensioneByte,
      'durataSecondi': durataSecondi,
      'testo': testo,
      'segmenti': segmenti.map((s) => s.toMap()).toList(),
      'nomiParlanti': nomiParlanti,
      'offsetMs': offsetMs,
      'stato': stato.name,
      'modelloUsato': modelloUsato,
      'lingua': lingua,
      'createdAt': (createdAt ?? DateTime.now()).toIso8601String(),
      'updatedAt': (updatedAt ?? DateTime.now()).toIso8601String(),
    };
  }

  factory Trascrizione.fromMap(Map<String, dynamic> map, String docId) {
    final segmentiGrezzi = map['segmenti'];
    final segmenti = <SegmentoTrascrizione>[];
    if (segmentiGrezzi is List) {
      for (final elemento in segmentiGrezzi) {
        if (elemento is Map) {
          segmenti.add(
            SegmentoTrascrizione.fromMap(Map<String, dynamic>.from(elemento)),
          );
        }
      }
    }
    final nomiGrezzi = map['nomiParlanti'];
    final nomiParlanti = <String>[
      if (nomiGrezzi is List)
        for (final nome in nomiGrezzi) nome is String ? nome : '',
    ];
    return Trascrizione(
      id: docId,
      titolo: map['titolo'] as String? ?? 'Senza titolo',
      nomeFile: map['nomeFile'] as String? ?? '',
      percorsoLocale: map['percorsoLocale'] as String?,
      dimensioneByte: (map['dimensioneByte'] as num?)?.toInt() ?? 0,
      durataSecondi: (map['durataSecondi'] as num?)?.toInt() ?? 0,
      testo: map['testo'] as String? ?? '',
      segmenti: segmenti,
      nomiParlanti: nomiParlanti,
      offsetMs: (map['offsetMs'] as num?)?.toInt() ?? 0,
      stato: StatoTrascrizione.fromString(map['stato'] as String?),
      modelloUsato: map['modelloUsato'] as String? ?? '',
      lingua: map['lingua'] as String? ?? 'it',
      createdAt: _parseDate(map['createdAt']),
      updatedAt: _parseDate(map['updatedAt']),
    );
  }

  static DateTime? _parseDate(dynamic value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  Trascrizione copyWith({
    String? id,
    String? titolo,
    String? nomeFile,
    String? percorsoLocale,
    bool rimuoviAudio = false,
    int? dimensioneByte,
    int? durataSecondi,
    String? testo,
    List<SegmentoTrascrizione>? segmenti,
    List<String>? nomiParlanti,
    int? offsetMs,
    StatoTrascrizione? stato,
    String? modelloUsato,
    String? lingua,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Trascrizione(
      id: id ?? this.id,
      titolo: titolo ?? this.titolo,
      nomeFile: nomeFile ?? this.nomeFile,
      percorsoLocale: rimuoviAudio
          ? null
          : (percorsoLocale ?? this.percorsoLocale),
      dimensioneByte: dimensioneByte ?? this.dimensioneByte,
      durataSecondi: durataSecondi ?? this.durataSecondi,
      testo: testo ?? this.testo,
      segmenti: segmenti ?? this.segmenti,
      nomiParlanti: nomiParlanti ?? this.nomiParlanti,
      offsetMs: offsetMs ?? this.offsetMs,
      stato: stato ?? this.stato,
      modelloUsato: modelloUsato ?? this.modelloUsato,
      lingua: lingua ?? this.lingua,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Lingue offerte per la trascrizione automatica.
  static const List<({String codice, String label})> lingue = [
    (codice: 'it', label: 'Italiano'),
    (codice: 'auto', label: 'Rilevamento automatico'),
    (codice: 'en', label: 'Inglese'),
  ];

  static String labelLingua(String codice) {
    for (final lingua in lingue) {
      if (lingua.codice == codice) return lingua.label;
    }
    return codice;
  }
}
