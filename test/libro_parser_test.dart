import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scheduling/models/libro.dart';
import 'package:scheduling/services/libro_parser_service.dart';

Uint8List _byte(String testo) => Uint8List.fromList(utf8.encode(testo));

void main() {
  group('analizzaLibro', () {
    test('legge un file di testo semplice', () async {
      final analizzato = await analizzaLibro(
        _byte(
          'Il viaggio\n\nLuca parte per il mare. Il treno corre veloce '
          'tra le colline verdi e i campi di grano.',
        ),
        'viaggio.txt',
      );
      expect(analizzato.formato, FormatoLibro.txt);
      expect(analizzato.contenuto.parole.length, greaterThan(10));
      expect(
        analizzato.contenuto.parole.map((p) => p.testo),
        contains('mare.'),
      );
    });

    test('legge un FB2 con titolo, autore e sezioni', () async {
      final fb2 = '''<?xml version="1.0" encoding="utf-8"?>
<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0">
  <description>
    <title-info>
      <genre>prose</genre>
      <author><first-name>Luca</first-name><last-name>Prova</last-name></author>
      <book-title>Il libro di prova</book-title>
      <lang>it</lang>
    </title-info>
  </description>
  <body>
    <section>
      <title><p>Capitolo uno</p></title>
      <p>Era una mattina luminosa e Luca leggeva in giardino.</p>
      <p>Il libro parlava di viaggi lontani e di mari sconosciuti.</p>
    </section>
    <section>
      <title><p>Capitolo due</p></title>
      <p>La sera arrivò presto, ma la storia non era finita.</p>
    </section>
  </body>
</FictionBook>''';
      final analizzato = await analizzaLibro(_byte(fb2), 'prova.fb2');
      expect(analizzato.formato, FormatoLibro.fb2);
      expect(analizzato.titolo, 'Il libro di prova');
      expect(analizzato.autore, contains('Prova'));
      expect(analizzato.contenuto.capitoli.length, greaterThanOrEqualTo(2));
      expect(
        analizzato.contenuto.parole.map((p) => p.testo),
        contains('giardino.'),
      );
    });

    test('legge un EPUB con capitoli e immagine', () async {
      final analizzato = await analizzaLibro(_epubCampione(), 'prova.epub');
      expect(analizzato.formato, FormatoLibro.epub);
      expect(analizzato.titolo, 'Libro campione');
      expect(analizzato.autore, contains('Autrice Campione'));
      expect(analizzato.contenuto.capitoli.length, greaterThanOrEqualTo(2));
      expect(
        analizzato.contenuto.blocchi.where(
          (b) => b.tipo == TipoBlocco.immagine,
        ),
        isNotEmpty,
      );
      expect(
        analizzato.contenuto.parole.map((p) => p.testo),
        contains('schermo.'),
      );
    });

    test('legge un PDF e mappa le parole sulle pagine', () async {
      final analizzato = await analizzaLibro(_pdfCampione(), 'prova.pdf');
      expect(analizzato.formato, FormatoLibro.pdf);
      expect(analizzato.numeroPagine, 2);
      expect(analizzato.contenuto.ePdf, isTrue);
      expect(analizzato.contenuto.parole.length, greaterThan(8));
      // La prima parola della seconda pagina è dopo quelle della prima.
      final inizioSeconda = analizzato.contenuto.parolaInizialePaginaPdf[1];
      expect(inizioSeconda, greaterThan(0));
      expect(analizzato.contenuto.parole[inizioSeconda].paginaPdf, 1);
    });

    test('un file illeggibile dà un errore chiaro', () async {
      // Un archivio zip troncato: sembra un EPUB ma è danneggiato.
      final danneggiato = Uint8List.fromList([
        0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x00, 0x00, 0x08, 0x00, 0xFF, 0xFF,
      ]);
      expect(
        () => analizzaLibro(danneggiato, 'prova.epub'),
        throwsA(isA<FormatException>()),
      );
    });
  });
}

/// Un EPUB minimo ma valido: due capitoli e un'immagine.
Uint8List _epubCampione() {
  // PNG 1x1 trasparente.
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==',
  );
  final archivio = Archive()
    ..addFile(
      ArchiveFile('mimetype', 20, utf8.encode('application/epub+zip'))
        ..compression = CompressionType.none,
    )
    ..addFile(
      ArchiveFile(
        'META-INF/container.xml',
        0,
        utf8.encode('''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>'''),
      ),
    )
    ..addFile(
      ArchiveFile(
        'OEBPS/content.opf',
        0,
        utf8.encode('''<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" unique-identifier="bookid" version="2.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:opf="http://www.idpf.org/2007/opf">
    <dc:title>Libro campione</dc:title>
    <dc:creator opf:role="aut">Autrice Campione</dc:creator>
    <dc:language>it</dc:language>
    <dc:identifier id="bookid">urn:uuid:prova-1234</dc:identifier>
  </metadata>
  <manifest>
    <item id="cap1" href="cap1.xhtml" media-type="application/xhtml+xml"/>
    <item id="cap2" href="cap2.xhtml" media-type="application/xhtml+xml"/>
    <item id="img1" href="img/punto.png" media-type="image/png"/>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
  </manifest>
  <spine toc="ncx">
    <itemref idref="cap1"/>
    <itemref idref="cap2"/>
  </spine>
</package>'''),
      ),
    )
    ..addFile(
      ArchiveFile(
        'OEBPS/toc.ncx',
        0,
        utf8.encode('''<?xml version="1.0" encoding="utf-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <head><meta name="dtb:uid" content="urn:uuid:prova-1234"/></head>
  <docTitle><text>Libro campione</text></docTitle>
  <navMap>
    <navPoint id="n1" playOrder="1">
      <navLabel><text>Capitolo uno</text></navLabel>
      <content src="cap1.xhtml"/>
    </navPoint>
    <navPoint id="n2" playOrder="2">
      <navLabel><text>Capitolo due</text></navLabel>
      <content src="cap2.xhtml"/>
    </navPoint>
  </navMap>
</ncx>'''),
      ),
    )
    ..addFile(
      ArchiveFile(
        'OEBPS/cap1.xhtml',
        0,
        utf8.encode('''<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
<head><title>Capitolo uno</title></head>
<body>
  <h1>Capitolo uno</h1>
  <p>Luca apre il libro campione e comincia a leggere con calma, '
          'una pagina dopo l'altra.</p>
  <p><img src="img/punto.png" alt="Un punto"/></p>
  <p>La storia parla di un viaggio in treno verso il mare.</p>
</body>
</html>'''),
      ),
    )
    ..addFile(
      ArchiveFile(
        'OEBPS/cap2.xhtml',
        0,
        utf8.encode('''<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
<head><title>Capitolo due</title></head>
<body>
  <h1>Capitolo due</h1>
  <p>Nel secondo capitolo la lettura diventa veloce: una parola alla '
          'volta, sempre al centro dello schermo.</p>
</body>
</html>'''),
      ),
    )
    ..addFile(ArchiveFile('OEBPS/img/punto.png', png.length, png));
  return Uint8List.fromList(ZipEncoder().encode(archivio));
}

/// Un PDF minimo di due pagine con testo vero.
Uint8List _pdfCampione() {
  String flusso(String testo) {
    return 'BT /F1 20 Tf 72 720 Td ($testo) Tj ET\n'
        'BT /F1 12 Tf 72 690 Td (Seconda riga della pagina con altre parole) Tj ET';
  }

  final oggetti = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] '
        '/Contents 6 0 R /Resources << /Font << /F1 5 0 R >> >> >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] '
        '/Contents 7 0 R /Resources << /Font << /F1 5 0 R >> >> >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '',
    '',
  ];
  final flusso1 = flusso('Capitolo uno del PDF campione');
  final flusso2 = flusso('Capitolo due del PDF campione');
  oggetti[5] = '<< /Length ${flusso1.length} >>\nstream\n$flusso1\nendstream';
  oggetti[6] = '<< /Length ${flusso2.length} >>\nstream\n$flusso2\nendstream';

  final buffer = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (var i = 0; i < oggetti.length; i++) {
    offsets.add(buffer.length);
    buffer.write('${i + 1} 0 obj\n${oggetti[i]}\nendobj\n');
  }
  final xref = buffer.length;
  buffer.write('xref\n0 ${oggetti.length + 1}\n');
  buffer.write('0000000000 65535 f \n');
  for (final offset in offsets) {
    buffer.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  buffer.write(
    'trailer\n<< /Size ${oggetti.length + 1} /Root 1 0 R >>\n'
    'startxref\n$xref\n%%EOF',
  );
  return Uint8List.fromList(latin1.encode(buffer.toString()));
}
