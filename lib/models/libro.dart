import 'dart:typed_data';

/// Formato di un libro importato nel modulo Libri.
enum FormatoLibro {
  epub('EPUB'),
  pdf('PDF'),
  mobi('MOBI'),
  azw3('AZW3'),
  fb2('FB2'),
  txt('Testo'),
  markdown('Markdown'),
  html('HTML'),
  docx('Word'),
  odt('ODT'),
  rtf('RTF'),
  cbz('Fumetto'),
  altro('Libro');

  const FormatoLibro(this.label);

  final String label;

  static FormatoLibro fromString(String? value) {
    return FormatoLibro.values.firstWhere(
      (formato) => formato.name == value,
      orElse: () => FormatoLibro.altro,
    );
  }

  /// I fumetti si leggono solo a pagine: non hanno testo per la lettura
  /// parola per parola.
  bool get haTesto => this != FormatoLibro.cbz;
}

/// Un segnalibro dentro un libro: la posizione è l'indice globale della
/// parola, la stessa usata dalle due modalità di lettura.
class SegnalibroLibro {
  final int parola;
  final String etichetta;
  final DateTime? creatoIl;

  const SegnalibroLibro({
    required this.parola,
    required this.etichetta,
    this.creatoIl,
  });

  Map<String, dynamic> toMap() {
    return {
      'parola': parola,
      'etichetta': etichetta,
      'creatoIl': creatoIl?.toIso8601String(),
    };
  }

  factory SegnalibroLibro.fromMap(Map<String, dynamic> map) {
    return SegnalibroLibro(
      parola: (map['parola'] as num?)?.toInt() ?? 0,
      etichetta: map['etichetta'] as String? ?? '',
      creatoIl: DateTime.tryParse(map['creatoIl'] as String? ?? ''),
    );
  }
}

/// Un libro della libreria.
///
/// I metadati, il progresso e i segnalibri sono sincronizzati su Firestore
/// (collezione `libri`), come le trascrizioni. Il file del libro invece
/// resta sul dispositivo in cui è stato importato: [id] è l'impronta
/// SHA-256 del file, così lo stesso libro importato su telefono e web
/// condivide progresso e segnalibri.
class Libro {
  /// Impronta SHA-256 del file (esadecimale), usata anche come id del
  /// documento Firestore.
  final String id;
  final String titolo;
  final String autore;
  final FormatoLibro formato;
  final String nomeFile;
  final int numeroParole;
  final int numeroCapitoli;

  /// Pagine del documento per PDF e fumetti; 0 per gli altri formati.
  final int numeroPagine;

  /// Miniatura della copertina in base64 (JPEG ridotto), se il file ne ha una.
  final String? copertinaBase64;

  /// Indice globale della parola corrente: è la posizione di lettura,
  /// condivisa tra lettura a pagine e parola per parola.
  final int posizioneParola;

  /// Pagina corrente (da 1) per PDF e fumetti.
  final int paginaCorrente;

  final List<SegnalibroLibro> segnalibri;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? ultimoAccesso;

  const Libro({
    required this.id,
    required this.titolo,
    required this.autore,
    required this.formato,
    required this.nomeFile,
    required this.numeroParole,
    required this.numeroCapitoli,
    this.numeroPagine = 0,
    this.copertinaBase64,
    this.posizioneParola = 0,
    this.paginaCorrente = 1,
    this.segnalibri = const [],
    this.createdAt,
    this.updatedAt,
    this.ultimoAccesso,
  });

  /// Avanzamento della lettura, da 0 a 1.
  double get percentuale {
    if (formato == FormatoLibro.cbz) {
      if (numeroPagine <= 1) return numeroPagine == 1 ? 1 : 0;
      return ((paginaCorrente - 1) / (numeroPagine - 1)).clamp(0.0, 1.0);
    }
    if (numeroParole <= 1) return numeroParole == 1 ? 1 : 0;
    return (posizioneParola / (numeroParole - 1)).clamp(0.0, 1.0);
  }

  bool get iniziato => percentuale > 0;
  bool get finito => percentuale >= 1;

  Libro copyWith({
    String? titolo,
    String? autore,
    FormatoLibro? formato,
    String? nomeFile,
    int? numeroParole,
    int? numeroCapitoli,
    int? numeroPagine,
    String? copertinaBase64,
    int? posizioneParola,
    int? paginaCorrente,
    List<SegnalibroLibro>? segnalibri,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? ultimoAccesso,
  }) {
    return Libro(
      id: id,
      titolo: titolo ?? this.titolo,
      autore: autore ?? this.autore,
      formato: formato ?? this.formato,
      nomeFile: nomeFile ?? this.nomeFile,
      numeroParole: numeroParole ?? this.numeroParole,
      numeroCapitoli: numeroCapitoli ?? this.numeroCapitoli,
      numeroPagine: numeroPagine ?? this.numeroPagine,
      copertinaBase64: copertinaBase64 ?? this.copertinaBase64,
      posizioneParola: posizioneParola ?? this.posizioneParola,
      paginaCorrente: paginaCorrente ?? this.paginaCorrente,
      segnalibri: segnalibri ?? this.segnalibri,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      ultimoAccesso: ultimoAccesso ?? this.ultimoAccesso,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'titolo': titolo,
      'autore': autore,
      'formato': formato.name,
      'nomeFile': nomeFile,
      'numeroParole': numeroParole,
      'numeroCapitoli': numeroCapitoli,
      'numeroPagine': numeroPagine,
      'copertinaBase64': ?copertinaBase64,
      'posizioneParola': posizioneParola,
      'paginaCorrente': paginaCorrente,
      'segnalibri': segnalibri.map((s) => s.toMap()).toList(),
      'createdAt': createdAt?.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
      'ultimoAccesso': ultimoAccesso?.toIso8601String(),
    };
  }

  factory Libro.fromMap(Map<String, dynamic> map, String id) {
    final segnalibriRaw = map['segnalibri'] as List<dynamic>? ?? const [];
    return Libro(
      id: id,
      titolo: map['titolo'] as String? ?? 'Senza titolo',
      autore: map['autore'] as String? ?? '',
      formato: FormatoLibro.fromString(map['formato'] as String?),
      nomeFile: map['nomeFile'] as String? ?? '',
      numeroParole: (map['numeroParole'] as num?)?.toInt() ?? 0,
      numeroCapitoli: (map['numeroCapitoli'] as num?)?.toInt() ?? 0,
      numeroPagine: (map['numeroPagine'] as num?)?.toInt() ?? 0,
      copertinaBase64: map['copertinaBase64'] as String?,
      posizioneParola: (map['posizioneParola'] as num?)?.toInt() ?? 0,
      paginaCorrente: (map['paginaCorrente'] as num?)?.toInt() ?? 1,
      segnalibri: segnalibriRaw
          .whereType<Map<String, dynamic>>()
          .map(SegnalibroLibro.fromMap)
          .toList(),
      createdAt: DateTime.tryParse(map['createdAt'] as String? ?? ''),
      updatedAt: DateTime.tryParse(map['updatedAt'] as String? ?? ''),
      ultimoAccesso: DateTime.tryParse(map['ultimoAccesso'] as String? ?? ''),
    );
  }
}

/// Tipo di blocco di testo in un libro analizzato.
enum TipoBlocco {
  paragrafo,
  titolo,
  citazione,
  elementoLista,
  immagine,
  separatore,
  saltoPagina,
}

/// Un tratto di testo con la sua formattazione essenziale.
class SegmentoTesto {
  final String testo;
  final bool grassetto;
  final bool corsivo;

  const SegmentoTesto({
    required this.testo,
    this.grassetto = false,
    this.corsivo = false,
  });
}

/// Un blocco del libro: un paragrafo, un titolo, un'immagine e così via.
///
/// I blocchi sono la struttura su cui si costruiscono sia le pagine sia la
/// sequenza di parole per la lettura veloce.
class BloccoLibro {
  final TipoBlocco tipo;
  final List<SegmentoTesto> segmenti;

  /// Livello del titolo (1 = più importante); 0 per gli altri blocchi.
  final int livelloTitolo;

  /// Byte dell'immagine per i blocchi immagine.
  final Uint8List? immagine;

  /// Rapporto larghezza/altezza dell'immagine, per impaginarla.
  final double rapportoImmagine;

  /// Identificativi di ancoraggio nel file originale (per l'indice):
  /// gli id degli elementi HTML che aprono questo blocco.
  final List<String> ancore;

  /// Capitolo a cui appartiene il blocco.
  final int capitolo;

  /// Pagina PDF (da 0) a cui appartiene il blocco; -1 se non è un PDF.
  final int paginaPdf;

  const BloccoLibro({
    required this.tipo,
    this.segmenti = const [],
    this.livelloTitolo = 0,
    this.immagine,
    this.rapportoImmagine = 4 / 3,
    this.ancore = const [],
    this.capitolo = 0,
    this.paginaPdf = -1,
  });

  /// Il testo del blocco con i segmenti uniti.
  String get testo => segmenti.map((s) => s.testo).join();
}

/// Una parola del libro, con la sua posizione nella struttura.
class ParolaLibro {
  final String testo;
  final int blocco;
  final int capitolo;
  final bool grassetto;
  final bool corsivo;

  /// La parola chiude una frase (punto, punto esclamativo, ...).
  final bool fineFrase;

  /// La parola è l'ultima del suo paragrafo.
  final bool fineParagrafo;

  /// Pagina PDF (da 0) della parola; -1 se non è un PDF.
  final int paginaPdf;

  const ParolaLibro({
    required this.testo,
    required this.blocco,
    required this.capitolo,
    this.grassetto = false,
    this.corsivo = false,
    this.fineFrase = false,
    this.fineParagrafo = false,
    this.paginaPdf = -1,
  });
}

/// Un capitolo del libro.
class CapitoloLibro {
  final String titolo;
  final int bloccoIniziale;
  final int parolaIniziale;

  const CapitoloLibro({
    required this.titolo,
    required this.bloccoIniziale,
    required this.parolaIniziale,
  });
}

/// Una voce dell'indice del libro.
class VoceIndice {
  final String titolo;
  final int parola;
  final int livello;

  /// Pagina PDF (da 1) della voce; 0 se non è un PDF.
  final int paginaPdf;

  const VoceIndice({
    required this.titolo,
    required this.parola,
    this.livello = 0,
    this.paginaPdf = 0,
  });
}

/// Il contenuto analizzato di un libro, pronto per le due letture.
///
/// [parole] è l'unica sequenza a cui fanno riferimento posizione,
/// segnalibri e ricerca: pagine e lettura parola per parola leggono e
/// aggiornano lo stesso indice.
class ContenutoLibro {
  final List<BloccoLibro> blocchi;
  final List<ParolaLibro> parole;
  final List<CapitoloLibro> capitoli;
  final List<VoceIndice> indice;

  /// Indice della prima parola di ogni blocco (allineato a [blocchi]).
  final List<int> parolaInizialeBlocco;

  /// Pagine immagine dei fumetti (CBZ), in ordine di lettura.
  final List<Uint8List> pagineImmagine;

  /// Prima parola di ogni pagina PDF (allineata alle pagine del PDF).
  final List<int> parolaInizialePaginaPdf;

  const ContenutoLibro({
    required this.blocchi,
    required this.parole,
    required this.capitoli,
    required this.indice,
    required this.parolaInizialeBlocco,
    this.pagineImmagine = const [],
    this.parolaInizialePaginaPdf = const [],
  });

  bool get haTesto => parole.isNotEmpty;
  bool get eFumetto => pagineImmagine.isNotEmpty;
  bool get ePdf => parolaInizialePaginaPdf.isNotEmpty;

  /// Il capitolo che contiene la parola [parola].
  CapitoloLibro? capitoloDiParola(int parola) {
    CapitoloLibro? corrente;
    for (final capitolo in capitoli) {
      if (capitolo.parolaIniziale <= parola) {
        corrente = capitolo;
      } else {
        break;
      }
    }
    return corrente;
  }

  /// La pagina PDF (da 0) che contiene la parola [parola].
  int paginaPdfDiParola(int parola) {
    var pagina = 0;
    for (var i = 0; i < parolaInizialePaginaPdf.length; i++) {
      if (parolaInizialePaginaPdf[i] <= parola) {
        pagina = i;
      } else {
        break;
      }
    }
    return pagina;
  }
}

/// Il risultato dell'analisi di un file libro: contenuto e metadati.
class LibroAnalizzato {
  final ContenutoLibro contenuto;
  final String titolo;
  final String autore;
  final FormatoLibro formato;
  final String? copertinaBase64;

  /// Pagine del documento per PDF e fumetti; 0 per gli altri formati.
  final int numeroPagine;

  const LibroAnalizzato({
    required this.contenuto,
    required this.titolo,
    required this.autore,
    required this.formato,
    this.copertinaBase64,
    this.numeroPagine = 0,
  });
}

/// Il libro è protetto da DRM e non può essere aperto.
class LibroDrmException implements Exception {
  final String messaggio;
  const LibroDrmException(this.messaggio);

  @override
  String toString() => messaggio;
}

/// Il libro è protetto da una password (PDF cifrato).
class LibroPasswordException implements Exception {
  final String messaggio;
  const LibroPasswordException(this.messaggio);

  @override
  String toString() => messaggio;
}

/// Il file del libro non è presente su questo dispositivo (succede sul web,
/// dove il file va selezionato di nuovo a ogni sessione).
class LibroFileMancanteException implements Exception {
  final String messaggio;
  const LibroFileMancanteException(this.messaggio);

  @override
  String toString() => messaggio;
}
