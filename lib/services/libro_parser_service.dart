import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:image/image.dart' as img;
import 'package:unseal/unseal.dart' as unseal;

import '../models/libro.dart';
import '../utils/testo_libro.dart';

/// Analizza il file di un libro e lo trasforma nel contenuto pronto per
/// le due letture (pagine e parola per parola).
///
/// L'analisi gira in un isolate separato dove possibile, così l'app non
/// si blocca con i libri grandi. Lancia [LibroDrmException] per i libri
/// protetti da DRM e [LibroPasswordException] per i PDF cifrati.
Future<LibroAnalizzato> analizzaLibro(
  Uint8List bytes,
  String nomeFile, {
  String password = '',
}) async {
  final risultato = await compute(_analizzaInIsolate, (
    bytes,
    nomeFile,
    password,
  ));
  if (risultato.libro != null) return risultato.libro!;
  switch (risultato.erroreTipo) {
    case 'drm':
      throw LibroDrmException(risultato.erroreMessaggio ?? '');
    case 'password':
      throw LibroPasswordException(risultato.erroreMessaggio ?? '');
    default:
      throw FormatException(risultato.erroreMessaggio ?? 'File non leggibile');
  }
}

class _RisultatoAnalisi {
  final LibroAnalizzato? libro;
  final String? erroreTipo;
  final String? erroreMessaggio;

  const _RisultatoAnalisi.ok(this.libro)
    : erroreTipo = null,
      erroreMessaggio = null;
  const _RisultatoAnalisi.errore(this.erroreTipo, this.erroreMessaggio)
    : libro = null;
}

Future<_RisultatoAnalisi> _analizzaInIsolate(
  (Uint8List, String, String) argomenti,
) async {
  final (bytes, nomeFile, password) = argomenti;
  try {
    final libro = await _analizza(bytes, nomeFile, password);
    return _RisultatoAnalisi.ok(libro);
  } on unseal.DrmProtectedException {
    return const _RisultatoAnalisi.errore(
      'drm',
      'Questo libro è protetto da DRM (ad esempio un acquisto Kindle o '
          'Apple Books) e nessuna app esterna può aprirlo. Convertilo prima '
          'in un formato libero, ad esempio con Calibre sul computer, e '
          'importa il file convertito.',
    );
  } on unseal.PdfEncryptedException {
    return const _RisultatoAnalisi.errore(
      'password',
      'Questo PDF è protetto da una password.',
    );
  } on unseal.UnsealException catch (e) {
    return _RisultatoAnalisi.errore(
      'formato',
      'Non riesco a leggere questo file: ${e.message}',
    );
  } catch (e) {
    return _RisultatoAnalisi.errore(
      'formato',
      'Non riesco a leggere questo file: $e',
    );
  }
}

Future<LibroAnalizzato> _analizza(
  Uint8List bytes,
  String nomeFile,
  String password,
) async {
  final estensione = nomeFile.split('.').last.toLowerCase();
  final unseal.Book book;
  if (estensione == 'md' || estensione == 'markdown' || estensione == 'mdown') {
    book = unseal.parseMarkdownBook(bytes, sourceName: nomeFile);
  } else {
    book = await unseal.Unseal.read(bytes, password: password);
  }

  final formato = _formatoDaUnseal(book.format);
  final titolo =
      _titoloValido(book.metadata.title) ?? _titoloDaNomeFile(nomeFile);
  final autore = book.metadata.authors.join(', ');
  final copertina = _miniaturaCopertina(_byteCopertina(book));

  if (book is unseal.ComicBook) {
    return LibroAnalizzato(
      contenuto: ContenutoLibro(
        blocchi: const [],
        parole: const [],
        capitoli: const [],
        indice: const [],
        parolaInizialeBlocco: const [],
        pagineImmagine: book.pages.map((p) => p.content).toList(),
      ),
      titolo: titolo,
      autore: autore,
      formato: formato,
      copertinaBase64: copertina,
      numeroPagine: book.pageCount,
    );
  }

  final List<BloccoLibro> blocchiGrezzi;
  final List<int> bloccoInizialeSezione;
  if (book is unseal.PdfBook) {
    final risultatoPdf = _blocchiDaPdf(book);
    blocchiGrezzi = risultatoPdf.blocchi;
    bloccoInizialeSezione = risultatoPdf.bloccoInizialePagina;
  } else {
    final risultatoHtml = _blocchiDaHtml(book);
    blocchiGrezzi = risultatoHtml.blocchi;
    bloccoInizialeSezione = risultatoHtml.bloccoInizialeSezione;
  }

  final capitoliGrezzi = _capitoliDaIndice(
    book,
    blocchiGrezzi,
    bloccoInizialeSezione,
  );
  final blocchi = _assegnaCapitoli(blocchiGrezzi, capitoliGrezzi);
  final tokenizzati = tokenizzaBlocchi(blocchi);
  final parole = tokenizzati.parole;
  final parolaInizialeBlocco = tokenizzati.parolaInizialeBlocco;

  final capitoli = [
    for (final capitolo in capitoliGrezzi)
      CapitoloLibro(
        titolo: capitolo.titolo,
        bloccoIniziale: capitolo.bloccoIniziale,
        parolaIniziale: capitolo.bloccoIniziale < parolaInizialeBlocco.length
            ? parolaInizialeBlocco[capitolo.bloccoIniziale]
            : parole.length,
      ),
  ];

  final indice = _indiceDaNavPoints(
    book,
    blocchi,
    bloccoInizialeSezione,
    parolaInizialeBlocco,
    parole.length,
  );

  var parolaInizialePaginaPdf = const <int>[];
  var numeroPagine = 0;
  if (book is unseal.PdfBook) {
    numeroPagine = book.pageCount;
    parolaInizialePaginaPdf = _parolaInizialePaginePdf(book, parole);
  }

  return LibroAnalizzato(
    contenuto: ContenutoLibro(
      blocchi: blocchi,
      parole: parole,
      capitoli: capitoli,
      indice: indice,
      parolaInizialeBlocco: parolaInizialeBlocco,
      parolaInizialePaginaPdf: parolaInizialePaginaPdf,
    ),
    titolo: titolo,
    autore: autore,
    formato: formato,
    copertinaBase64: copertina,
    numeroPagine: numeroPagine,
  );
}

FormatoLibro _formatoDaUnseal(unseal.BookFormat formato) {
  return switch (formato) {
    unseal.BookFormat.epub => FormatoLibro.epub,
    unseal.BookFormat.mobi => FormatoLibro.mobi,
    unseal.BookFormat.azw3 => FormatoLibro.azw3,
    unseal.BookFormat.fb2 => FormatoLibro.fb2,
    unseal.BookFormat.cbz ||
    unseal.BookFormat.cbr ||
    unseal.BookFormat.cb7 ||
    unseal.BookFormat.cbc => FormatoLibro.cbz,
    unseal.BookFormat.pdf || unseal.BookFormat.azw4 => FormatoLibro.pdf,
    unseal.BookFormat.txt || unseal.BookFormat.txtz => FormatoLibro.txt,
    unseal.BookFormat.markdown => FormatoLibro.markdown,
    unseal.BookFormat.html || unseal.BookFormat.htmlz => FormatoLibro.html,
    unseal.BookFormat.docx => FormatoLibro.docx,
    unseal.BookFormat.odt => FormatoLibro.odt,
    unseal.BookFormat.rtf => FormatoLibro.rtf,
    _ => FormatoLibro.altro,
  };
}

String? _titoloValido(String? titolo) {
  final pulito = titolo?.trim();
  if (pulito == null || pulito.isEmpty) return null;
  return pulito;
}

String _titoloDaNomeFile(String nomeFile) {
  final senzaEstensione = nomeFile.replaceAll(RegExp(r'\.[^.]+$'), '');
  final pulito = senzaEstensione.replaceAll(RegExp(r'[_-]+'), ' ').trim();
  return pulito.isEmpty ? 'Senza titolo' : pulito;
}

Uint8List? _byteCopertina(unseal.Book book) {
  final copertina = book.metadata.cover;
  if (copertina != null && copertina.bytes.isNotEmpty) return copertina.bytes;
  if (book is unseal.ComicBook && book.cover.content.isNotEmpty) {
    return book.cover.content;
  }
  return null;
}

/// Riduce la copertina a una miniatura JPEG in base64, da sincronizzare
/// su Firestore senza appesantire il documento.
String? _miniaturaCopertina(Uint8List? bytes) {
  if (bytes == null || bytes.isEmpty) return null;
  try {
    final immagine = img.decodeImage(bytes);
    if (immagine == null) return null;
    var miniatura = img.copyResize(immagine, width: 240);
    var jpeg = img.encodeJpg(miniatura, quality: 72);
    if (jpeg.length > 45000) {
      miniatura = img.copyResize(immagine, width: 160);
      jpeg = img.encodeJpg(miniatura, quality: 60);
    }
    return base64Encode(jpeg);
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------------------
// PDF
// ---------------------------------------------------------------------------

({List<BloccoLibro> blocchi, List<int> bloccoInizialePagina}) _blocchiDaPdf(
  unseal.PdfBook book,
) {
  final blocchi = <BloccoLibro>[];
  final bloccoInizialePagina = <int>[];

  for (var pagina = 0; pagina < book.pageTexts.length; pagina++) {
    bloccoInizialePagina.add(blocchi.length);
    final testoPagina = book.pageTexts[pagina];
    final paragrafi = _paragrafiDaRighe(
      testoPagina.lines.map((riga) => riga.text).toList(),
    );
    for (final paragrafo in paragrafi) {
      blocchi.add(
        BloccoLibro(
          tipo: TipoBlocco.paragrafo,
          segmenti: [SegmentoTesto(testo: paragrafo)],
          paginaPdf: pagina,
        ),
      );
    }
    if (pagina < book.pageTexts.length - 1) {
      blocchi.add(BloccoLibro(tipo: TipoBlocco.saltoPagina, paginaPdf: pagina));
    }
  }
  return (blocchi: blocchi, bloccoInizialePagina: bloccoInizialePagina);
}

/// Ricompone i paragrafi dalle righe estratte da un PDF: le righe vuote
/// separano i paragrafi e le parole spezzate con il trattino a fine riga
/// vengono riunite.
List<String> _paragrafiDaRighe(List<String> righe) {
  final paragrafi = <String>[];
  final corrente = StringBuffer();

  void chiudi() {
    final testo = corrente.toString().trim();
    if (testo.isNotEmpty) paragrafi.add(testo);
    corrente.clear();
  }

  for (final rigaGrezza in righe) {
    final riga = rigaGrezza.trim();
    if (riga.isEmpty) {
      chiudi();
      continue;
    }
    if (corrente.isEmpty) {
      corrente.write(riga);
      continue;
    }
    final precedente = corrente.toString();
    if (precedente.endsWith('-') &&
        riga.isNotEmpty &&
        riga[0].toLowerCase() == riga[0]) {
      // Parola spezzata a fine riga: riunisci senza trattino né spazio.
      final senzaTrattino = precedente.substring(0, precedente.length - 1);
      corrente.clear();
      corrente.write('$senzaTrattino$riga');
    } else {
      corrente.write(' $riga');
    }
  }
  chiudi();
  return paragrafi;
}

List<int> _parolaInizialePaginePdf(
  unseal.PdfBook book,
  List<ParolaLibro> parole,
) {
  final risultato = List<int>.filled(book.pageCount, parole.length);
  for (var i = 0; i < parole.length; i++) {
    final pagina = parole[i].paginaPdf;
    if (pagina >= 0 && pagina < risultato.length && risultato[pagina] > i) {
      risultato[pagina] = i;
    }
  }
  // Le pagine senza testo ereditano la posizione della pagina successiva.
  for (var p = risultato.length - 2; p >= 0; p--) {
    if (risultato[p] > risultato[p + 1]) risultato[p] = risultato[p + 1];
  }
  return risultato;
}

// ---------------------------------------------------------------------------
// HTML (EPUB, MOBI, FB2, DOCX, TXT, ...)
// ---------------------------------------------------------------------------

({List<BloccoLibro> blocchi, List<int> bloccoInizialeSezione}) _blocchiDaHtml(
  unseal.Book book,
) {
  final blocchi = <BloccoLibro>[];
  final bloccoInizialeSezione = <int>[];
  final immagini = _IndiceImmagini(book.files.images);

  final htmlPerPercorso = {for (final file in book.files.html) file.path: file};

  for (final sezione in book.readingOrder) {
    bloccoInizialeSezione.add(blocchi.length);
    if (!sezione.isHtml) continue;
    final file = htmlPerPercorso[sezione.name];
    if (file == null) continue;
    final documento = html_parser.parse(file.content);
    final corpo = documento.body;
    if (corpo == null) continue;
    _CamminataHtml(blocchi, immagini).visitaFigli(corpo);
  }
  return (blocchi: blocchi, bloccoInizialeSezione: bloccoInizialeSezione);
}

/// Risolve i riferimenti alle immagini negli HTML del libro.
class _IndiceImmagini {
  final Map<String, unseal.BinaryFile> _perPercorso = {};
  final Map<String, unseal.BinaryFile> _perNome = {};

  _IndiceImmagini(List<unseal.BinaryFile> immagini) {
    for (final immagine in immagini) {
      _perPercorso[_normalizzaPercorso(immagine.path)] = immagine;
      _perNome[immagine.name.toLowerCase()] = immagine;
    }
  }

  static String _normalizzaPercorso(String percorso) {
    var pulito = percorso.trim();
    try {
      pulito = Uri.decodeComponent(pulito);
    } catch (_) {
      // Percorso non codificato: lo usiamo com'è.
    }
    pulito = pulito.replaceAll('\\', '/');
    while (pulito.startsWith('../') || pulito.startsWith('./')) {
      pulito = pulito.substring(pulito.indexOf('/') + 1);
    }
    return pulito.toLowerCase();
  }

  unseal.BinaryFile? risolvi(String src) {
    final normalizzato = _normalizzaPercorso(src);
    final esatta = _perPercorso[normalizzato];
    if (esatta != null) return esatta;
    for (final voce in _perPercorso.entries) {
      if (voce.key.endsWith('/$normalizzato') ||
          normalizzato.endsWith('/${voce.key}')) {
        return voce.value;
      }
    }
    final nome = normalizzato.split('/').last;
    return _perNome[nome];
  }
}

/// Trasforma l'HTML di una sezione in blocchi di lettura.
class _CamminataHtml {
  final List<BloccoLibro> blocchi;
  final _IndiceImmagini immagini;

  List<SegmentoTesto> _segmenti = [];
  final List<String> _ancoreInAttesa = [];

  _CamminataHtml(this.blocchi, this.immagini);

  void visitaFigli(dom.Element elemento) {
    for (final nodo in elemento.nodes) {
      _visita(nodo, grassetto: false, corsivo: false);
    }
    _svuota(TipoBlocco.paragrafo);
  }

  void _svuota(TipoBlocco tipo, {int livelloTitolo = 0}) {
    final segmenti = _segmentiPuliti();
    _segmenti = [];
    if (segmenti.isEmpty) return;
    blocchi.add(
      BloccoLibro(
        tipo: tipo,
        segmenti: segmenti,
        livelloTitolo: livelloTitolo,
        ancore: List.of(_ancoreInAttesa),
      ),
    );
    _ancoreInAttesa.clear();
  }

  List<SegmentoTesto> _segmentiPuliti() {
    final puliti = <SegmentoTesto>[];
    for (final segmento in _segmenti) {
      final testo = segmento.testo.replaceAll(RegExp(r'\s+'), ' ');
      if (testo.trim().isEmpty && puliti.isEmpty) continue;
      puliti.add(
        SegmentoTesto(
          testo: testo,
          grassetto: segmento.grassetto,
          corsivo: segmento.corsivo,
        ),
      );
    }
    while (puliti.isNotEmpty && puliti.last.testo.trim().isEmpty) {
      puliti.removeLast();
    }
    if (puliti.isNotEmpty) {
      final primo = puliti.first;
      puliti[0] = SegmentoTesto(
        testo: primo.testo.trimLeft(),
        grassetto: primo.grassetto,
        corsivo: primo.corsivo,
      );
      final ultimo = puliti.last;
      puliti[puliti.length - 1] = SegmentoTesto(
        testo: ultimo.testo.trimRight(),
        grassetto: ultimo.grassetto,
        corsivo: ultimo.corsivo,
      );
    }
    return puliti.where((s) => s.testo.isNotEmpty).toList();
  }

  void _aggiungiTesto(String testo, bool grassetto, bool corsivo) {
    if (testo.isEmpty) return;
    _segmenti.add(
      SegmentoTesto(testo: testo, grassetto: grassetto, corsivo: corsivo),
    );
  }

  void _visita(
    dom.Node nodo, {
    required bool grassetto,
    required bool corsivo,
  }) {
    if (nodo is dom.Text) {
      _aggiungiTesto(nodo.text, grassetto, corsivo);
      return;
    }
    if (nodo is! dom.Element) return;

    final tag = nodo.localName?.toLowerCase() ?? '';
    final id = nodo.attributes['id'] ?? nodo.attributes['name'];
    if (id != null && id.isNotEmpty && !_ancoreInAttesa.contains(id)) {
      _ancoreInAttesa.add(id);
    }

    switch (tag) {
      case 'script' || 'style' || 'head' || 'title' || 'meta' || 'link':
        return;
      case 'br':
        _aggiungiTesto(' ', grassetto, corsivo);
        return;
      case 'strong' || 'b':
        _visitaFigliInline(nodo, grassetto: true, corsivo: corsivo);
        return;
      case 'em' || 'i':
        _visitaFigliInline(nodo, grassetto: grassetto, corsivo: true);
        return;
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        _svuota(TipoBlocco.paragrafo);
        _visitaFigliInline(nodo, grassetto: grassetto, corsivo: corsivo);
        _svuota(TipoBlocco.titolo, livelloTitolo: int.parse(tag.substring(1)));
        return;
      case 'p':
        _svuota(TipoBlocco.paragrafo);
        _visitaFigliInline(nodo, grassetto: grassetto, corsivo: corsivo);
        _svuota(TipoBlocco.paragrafo);
        return;
      case 'li':
        _svuota(TipoBlocco.paragrafo);
        _visitaFigliInline(nodo, grassetto: grassetto, corsivo: corsivo);
        _svuota(TipoBlocco.elementoLista);
        return;
      case 'blockquote':
        _svuota(TipoBlocco.paragrafo);
        _visitaFigliInline(nodo, grassetto: grassetto, corsivo: corsivo);
        _svuota(TipoBlocco.citazione);
        return;
      case 'pre':
        _svuota(TipoBlocco.paragrafo);
        _aggiungiTesto(nodo.text, grassetto, corsivo);
        _svuota(TipoBlocco.paragrafo);
        return;
      case 'img':
        _svuota(TipoBlocco.paragrafo);
        _aggiungiImmagine(nodo);
        return;
      case 'hr':
        _svuota(TipoBlocco.paragrafo);
        blocchi.add(
          BloccoLibro(
            tipo: TipoBlocco.separatore,
            ancore: List.of(_ancoreInAttesa),
          ),
        );
        _ancoreInAttesa.clear();
        return;
      case 'table':
        _svuota(TipoBlocco.paragrafo);
        _visitaTabella(nodo);
        return;
      case 'figcaption':
        _svuota(TipoBlocco.paragrafo);
        _visitaFigliInline(nodo, grassetto: grassetto, corsivo: true);
        _svuota(TipoBlocco.paragrafo);
        return;
      default:
        // Contenitori (div, section, article, ul, figure, a, span, ...):
        // si scende nei figli mantenendo lo stile corrente.
        for (final figlio in nodo.nodes) {
          _visita(figlio, grassetto: grassetto, corsivo: corsivo);
        }
        if (_eContenitoreBlocco(tag)) {
          _svuota(TipoBlocco.paragrafo);
        }
        return;
    }
  }

  bool _eContenitoreBlocco(String tag) {
    return const {
      'div',
      'section',
      'article',
      'main',
      'header',
      'footer',
      'nav',
      'aside',
      'figure',
      'ul',
      'ol',
      'dl',
      'dd',
      'dt',
      'address',
    }.contains(tag);
  }

  void _visitaFigliInline(
    dom.Element elemento, {
    required bool grassetto,
    required bool corsivo,
  }) {
    for (final figlio in elemento.nodes) {
      if (figlio is dom.Element && figlio.localName?.toLowerCase() == 'img') {
        _svuota(TipoBlocco.paragrafo);
        _aggiungiImmagine(figlio);
      } else {
        _visita(figlio, grassetto: grassetto, corsivo: corsivo);
      }
    }
  }

  void _visitaTabella(dom.Element tabella) {
    for (final riga in tabella.querySelectorAll('tr')) {
      final celle = riga
          .querySelectorAll('td, th')
          .map((cella) => cella.text.replaceAll(RegExp(r'\s+'), ' ').trim())
          .where((testo) => testo.isNotEmpty)
          .toList();
      if (celle.isEmpty) continue;
      blocchi.add(
        BloccoLibro(
          tipo: TipoBlocco.paragrafo,
          segmenti: [SegmentoTesto(testo: celle.join(' · '))],
          ancore: List.of(_ancoreInAttesa),
        ),
      );
      _ancoreInAttesa.clear();
    }
  }

  void _aggiungiImmagine(dom.Element elemento) {
    final src = elemento.attributes['src'] ?? '';
    if (src.isEmpty) return;
    Uint8List? bytes;
    if (src.startsWith('data:')) {
      final virgola = src.indexOf(',');
      if (virgola > 0) {
        try {
          bytes = base64Decode(src.substring(virgola + 1));
        } catch (_) {
          bytes = null;
        }
      }
    } else {
      bytes = immagini.risolvi(src)?.content;
    }
    if (bytes == null || bytes.isEmpty) return;
    blocchi.add(
      BloccoLibro(
        tipo: TipoBlocco.immagine,
        immagine: bytes,
        rapportoImmagine: _rapportoImmagine(bytes),
        ancore: List.of(_ancoreInAttesa),
      ),
    );
    _ancoreInAttesa.clear();
  }
}

/// Rapporto larghezza/altezza di un'immagine, letto dall'intestazione del
/// file (PNG, JPEG, GIF, WebP) senza decodificarla tutta.
double _rapportoImmagine(Uint8List bytes) {
  try {
    final dimensioni = _dimensioniImmagine(bytes);
    if (dimensioni == null) return 4 / 3;
    final (larghezza, altezza) = dimensioni;
    if (larghezza <= 0 || altezza <= 0) return 4 / 3;
    return larghezza / altezza;
  } catch (_) {
    return 4 / 3;
  }
}

(int, int)? _dimensioniImmagine(Uint8List b) {
  if (b.length < 10) return null;
  // PNG: larghezza e altezza big-endian nell'IHDR.
  if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
    final larghezza = (b[16] << 24) | (b[17] << 16) | (b[18] << 8) | b[19];
    final altezza = (b[20] << 24) | (b[21] << 16) | (b[22] << 8) | b[23];
    return (larghezza, altezza);
  }
  // GIF: larghezza e altezza little-endian.
  if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) {
    return (b[6] | (b[7] << 8), b[8] | (b[9] << 8));
  }
  // JPEG: cerca il marcatore SOF.
  if (b[0] == 0xFF && b[1] == 0xD8) {
    var i = 2;
    while (i + 9 < b.length) {
      if (b[i] != 0xFF) {
        i++;
        continue;
      }
      final marcatore = b[i + 1];
      if (marcatore >= 0xC0 &&
          marcatore <= 0xCF &&
          marcatore != 0xC4 &&
          marcatore != 0xC8 &&
          marcatore != 0xCC) {
        final altezza = (b[i + 5] << 8) | b[i + 6];
        final larghezza = (b[i + 7] << 8) | b[i + 8];
        return (larghezza, altezza);
      }
      final lunghezza = (b[i + 2] << 8) | b[i + 3];
      i += 2 + lunghezza;
    }
    return null;
  }
  // WebP: formati VP8, VP8L e VP8X.
  if (b.length > 30 &&
      b[0] == 0x52 &&
      b[1] == 0x49 &&
      b[2] == 0x46 &&
      b[3] == 0x46 &&
      b[8] == 0x57 &&
      b[9] == 0x45 &&
      b[10] == 0x42 &&
      b[11] == 0x50) {
    final tipo = String.fromCharCodes(b.sublist(12, 16));
    if (tipo == 'VP8X') {
      final larghezza = 1 + (b[24] | (b[25] << 8) | (b[26] << 16));
      final altezza = 1 + (b[27] | (b[28] << 8) | (b[29] << 16));
      return (larghezza, altezza);
    }
    if (tipo == 'VP8L') {
      final larghezza = 1 + (((b[22] & 0x3F) << 8) | b[21]);
      final altezza =
          1 + (((b[24] & 0x0F) << 10) | (b[23] << 2) | ((b[22] & 0xC0) >> 6));
      return (larghezza, altezza);
    }
    if (tipo == 'VP8 ') {
      final larghezza = (b[26] | (b[27] << 8)) & 0x3FFF;
      final altezza = (b[28] | (b[29] << 8)) & 0x3FFF;
      return (larghezza, altezza);
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// Capitoli e indice
// ---------------------------------------------------------------------------

class _CapitoloGrezzo {
  final String titolo;
  final int bloccoIniziale;
  const _CapitoloGrezzo(this.titolo, this.bloccoIniziale);
}

/// Appiattisce l'indice del libro in (punto, livello).
List<(unseal.NavPoint, int)> _appiattisciIndice(
  List<unseal.NavPoint> punti,
  int livello,
) {
  final risultato = <(unseal.NavPoint, int)>[];
  for (final punto in punti) {
    risultato.add((punto, livello));
    risultato.addAll(_appiattisciIndice(punto.subNavPoints, livello + 1));
  }
  return risultato;
}

/// Il blocco a cui punta una voce di indice, o null se non risolvibile.
int? _bloccoDiVoceIndice(
  unseal.Book book,
  unseal.NavPoint punto,
  List<BloccoLibro> blocchi,
  List<int> bloccoInizialeSezione,
) {
  final destinazione = book.navTargetOf(punto);
  if (destinazione == null) return null;
  final sezione = destinazione.sectionIndex;
  if (sezione < 0 || sezione >= bloccoInizialeSezione.length) return null;
  final bloccoSezione = bloccoInizialeSezione[sezione];
  final bloccoFineSezione = sezione + 1 < bloccoInizialeSezione.length
      ? bloccoInizialeSezione[sezione + 1]
      : blocchi.length;

  final ancora = destinazione.anchorId;
  if (ancora != null) {
    for (var b = bloccoSezione; b < bloccoFineSezione; b++) {
      if (blocchi[b].ancore.contains(ancora)) return b;
    }
  }
  return bloccoSezione < blocchi.length ? bloccoSezione : null;
}

List<_CapitoloGrezzo> _capitoliDaIndice(
  unseal.Book book,
  List<BloccoLibro> blocchi,
  List<int> bloccoInizialeSezione,
) {
  final capitoli = <_CapitoloGrezzo>[];
  final blocchiVisti = <int>{};
  for (final (punto, _) in _appiattisciIndice(book.navigation.navPoints, 0)) {
    final blocco = _bloccoDiVoceIndice(
      book,
      punto,
      blocchi,
      bloccoInizialeSezione,
    );
    if (blocco == null || blocchiVisti.contains(blocco)) continue;
    final titolo = punto.label.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (titolo.isEmpty) continue;
    blocchiVisti.add(blocco);
    capitoli.add(_CapitoloGrezzo(titolo, blocco));
  }
  capitoli.sort((a, b) => a.bloccoIniziale.compareTo(b.bloccoIniziale));

  if (capitoli.isEmpty && blocchi.isNotEmpty) {
    // Senza indice: un capitolo per sezione, con il titolo dal primo
    // titolo trovato nella sezione.
    for (var s = 0; s < bloccoInizialeSezione.length; s++) {
      final da = bloccoInizialeSezione[s];
      final a = s + 1 < bloccoInizialeSezione.length
          ? bloccoInizialeSezione[s + 1]
          : blocchi.length;
      if (da >= a) continue;
      var titolo = 'Sezione ${s + 1}';
      for (var b = da; b < a; b++) {
        if (blocchi[b].tipo == TipoBlocco.titolo &&
            blocchi[b].testo.trim().isNotEmpty) {
          titolo = blocchi[b].testo.trim();
          break;
        }
      }
      capitoli.add(_CapitoloGrezzo(titolo, da));
    }
  }
  if (capitoli.isEmpty && blocchi.isNotEmpty) {
    capitoli.add(const _CapitoloGrezzo('Libro', 0));
  }
  return capitoli;
}

List<BloccoLibro> _assegnaCapitoli(
  List<BloccoLibro> blocchi,
  List<_CapitoloGrezzo> capitoli,
) {
  if (capitoli.isEmpty) return blocchi;
  return [
    for (var b = 0; b < blocchi.length; b++)
      BloccoLibro(
        tipo: blocchi[b].tipo,
        segmenti: blocchi[b].segmenti,
        livelloTitolo: blocchi[b].livelloTitolo,
        immagine: blocchi[b].immagine,
        rapportoImmagine: blocchi[b].rapportoImmagine,
        ancore: blocchi[b].ancore,
        capitolo: _capitoloDiBlocco(capitoli, b),
        paginaPdf: blocchi[b].paginaPdf,
      ),
  ];
}

int _capitoloDiBlocco(List<_CapitoloGrezzo> capitoli, int blocco) {
  var capitolo = 0;
  for (var i = 0; i < capitoli.length; i++) {
    if (capitoli[i].bloccoIniziale <= blocco) {
      capitolo = i;
    } else {
      break;
    }
  }
  return capitolo;
}

List<VoceIndice> _indiceDaNavPoints(
  unseal.Book book,
  List<BloccoLibro> blocchi,
  List<int> bloccoInizialeSezione,
  List<int> parolaInizialeBlocco,
  int numeroParole,
) {
  final voci = <VoceIndice>[];
  for (final (punto, livello) in _appiattisciIndice(
    book.navigation.navPoints,
    0,
  )) {
    final blocco = _bloccoDiVoceIndice(
      book,
      punto,
      blocchi,
      bloccoInizialeSezione,
    );
    if (blocco == null) continue;
    final titolo = punto.label.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (titolo.isEmpty) continue;
    final destinazione = book.navTargetOf(punto);
    voci.add(
      VoceIndice(
        titolo: titolo,
        parola: blocco < parolaInizialeBlocco.length
            ? parolaInizialeBlocco[blocco]
            : numeroParole,
        livello: livello,
        paginaPdf: book is unseal.PdfBook && destinazione != null
            ? destinazione.sectionIndex + 1
            : 0,
      ),
    );
  }
  return voci;
}
