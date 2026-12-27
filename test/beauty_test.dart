import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:scheduling/models/prodotto_beauty.dart';
import 'package:scheduling/services/beauty_service.dart';

ProdottoBeauty prodotto({
  String id = '1',
  String profiloId = '1',
  String nome = 'Crema',
  String? marca,
  String? categoria,
  int? paoMesi,
  DateTime? apertoIl,
  bool scadenzaFissa = false,
  DateTime? scadenzaFissaData,
  bool finito = false,
  int? quantitaRimasta,
  bool nonPiuUtilizzato = false,
}) {
  return ProdottoBeauty(
    id: id,
    profiloId: profiloId,
    nome: nome,
    marca: marca,
    categoria: categoria,
    paoMesi: paoMesi,
    apertoIl: apertoIl,
    scadenzaFissa: scadenzaFissa,
    scadenzaFissaData: scadenzaFissaData,
    finito: finito,
    quantitaRimasta: quantitaRimasta,
    nonPiuUtilizzato: nonPiuUtilizzato,
  );
}

void main() {
  group('calcolo scadenza', () {
    test('PAO: apertura + mesi', () {
      final p = prodotto(apertoIl: DateTime(2026, 1, 12), paoMesi: 6);
      expect(p.scadenzaCalcolata, DateTime(2026, 7, 12));
      expect(p.aperto, isTrue);
    });

    test('scadenza fissa ha priorità sul PAO', () {
      final p = prodotto(
        apertoIl: DateTime(2026, 1, 12),
        paoMesi: 6,
        scadenzaFissa: true,
        scadenzaFissaData: DateTime(2028, 3, 23),
      );
      expect(p.scadenzaCalcolata, DateTime(2028, 3, 23));
    });

    test('nuovo senza scadenza fissa non ha scadenza calcolata', () {
      final p = prodotto(paoMesi: 12);
      expect(p.scadenzaCalcolata, isNull);
      expect(p.aperto, isFalse);
      expect(p.statoScadenza(DateTime(2026, 12, 27)), isNull);
    });

    test('aggiungiMesi si ferma a fine mese', () {
      expect(aggiungiMesi(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
      expect(aggiungiMesi(DateTime(2024, 1, 31), 1), DateTime(2024, 2, 29));
      expect(aggiungiMesi(DateTime(2026, 12, 15), 2), DateTime(2027, 2, 15));
    });

    test('soglie stato: scaduto, pericolo <30, attenzione <90, sicuro', () {
      final adesso = DateTime(2026, 12, 27, 12);
      ProdottoBeauty conScadenzaTra(int giorni) => prodotto(
        scadenzaFissa: true,
        scadenzaFissaData: adesso.add(Duration(days: giorni)),
      );
      expect(conScadenzaTra(-1).statoScadenza(adesso), StatoScadenza.scaduto);
      expect(conScadenzaTra(0).statoScadenza(adesso), StatoScadenza.pericolo);
      expect(conScadenzaTra(29).statoScadenza(adesso), StatoScadenza.pericolo);
      expect(
        conScadenzaTra(30).statoScadenza(adesso),
        StatoScadenza.attenzione,
      );
      expect(
        conScadenzaTra(89).statoScadenza(adesso),
        StatoScadenza.attenzione,
      );
      expect(conScadenzaTra(90).statoScadenza(adesso), StatoScadenza.sicuro);
      expect(conScadenzaTra(45).giorniRimanenti(adesso), 45);
    });
  });

  group('ordinamento e filtri', () {
    final adesso = DateTime(2026, 12, 27, 12);
    ProdottoBeauty conScadenza(String id, String nome, int? giorni) => prodotto(
      id: id,
      nome: nome,
      scadenzaFissa: giorni != null,
      scadenzaFissaData: giorni == null
          ? null
          : adesso.add(Duration(days: giorni)),
    );

    test('scaduti prima, poi scadenza crescente, senza scadenza in fondo', () {
      final ordinati = ordinaPerScadenza([
        conScadenza('1', 'Lontano', 300),
        conScadenza('2', 'Senza scadenza', null),
        conScadenza('3', 'Scaduto da poco', -5),
        conScadenza('4', 'Presto', 10),
        conScadenza('5', 'Scaduto da tanto', -100),
      ], adesso);
      expect(ordinati.map((p) => p.nome).toList(), [
        'Scaduto da tanto',
        'Scaduto da poco',
        'Presto',
        'Lontano',
        'Senza scadenza',
      ]);
    });

    test('ricerca solo sul nome, marca, categoria, terminati nascosti', () {
      final prodotti = [
        prodotto(
          id: '1',
          nome: 'Crema viso',
          marca: 'CeraVe',
          categoria: 'Skincare',
        ),
        prodotto(
          id: '2',
          nome: 'Shampoo',
          marca: 'CeraVe',
          categoria: 'Capelli',
          nonPiuUtilizzato: true,
        ),
        prodotto(id: '3', nome: 'Balsamo', marca: 'Nivea'),
      ];
      // "cerave" è una marca: la ricerca sul nome non la trova.
      expect(filtraProdotti(prodotti, ricerca: 'cerave'), isEmpty);
      expect(filtraProdotti(prodotti, ricerca: 'crema').map((p) => p.id), [
        '1',
      ]);
      expect(filtraProdotti(prodotti, marca: 'CeraVe').map((p) => p.id), ['1']);
      expect(
        filtraProdotti(
          prodotti,
          marca: 'CeraVe',
          mostraTerminati: true,
        ).map((p) => p.id),
        ['1', '2'],
      );
      expect(
        filtraProdotti(
          prodotti,
          categoria: 'Capelli',
          mostraTerminati: true,
        ).map((p) => p.id),
        ['2'],
      );
    });

    test('marche e categorie derivate dai dati, alfabetiche', () {
      final filtri = marcheECategorie([
        prodotto(id: '1', marca: 'Vichy', categoria: 'Skincare'),
        prodotto(id: '2', marca: 'CeraVe', categoria: 'Capelli'),
        prodotto(id: '3', marca: 'Vichy'),
        prodotto(id: '4'),
      ]);
      expect(filtri.marche, ['CeraVe', 'Vichy']);
      expect(filtri.categorie, ['Capelli', 'Skincare']);
    });
  });

  group('statistiche dashboard', () {
    test('contano tutti, anche finiti e non più utilizzati', () {
      final adesso = DateTime(2026, 12, 27, 12);
      final prodotti = [
        // Aperto, scaduto, finito.
        prodotto(
          id: '1',
          apertoIl: DateTime(2025, 1, 1),
          paoMesi: 6,
          finito: true,
        ),
        // Aperto, scade tra 3 giorni: banner 7 giorni.
        prodotto(
          id: '2',
          scadenzaFissa: true,
          scadenzaFissaData: adesso.add(const Duration(days: 3)),
          apertoIl: DateTime(2026, 6, 1),
        ),
        // Nuovo, scadenza fissa lontana.
        prodotto(
          id: '3',
          scadenzaFissa: true,
          scadenzaFissaData: DateTime(2028, 3, 23),
        ),
        // Nuovo senza scadenza, non più utilizzato e scaduto da fisso.
        prodotto(
          id: '4',
          scadenzaFissa: true,
          scadenzaFissaData: DateTime(2026, 1, 1),
          nonPiuUtilizzato: true,
        ),
        // Scade tra 8 giorni: fuori dal banner.
        prodotto(id: '5', apertoIl: DateTime(2026, 1, 5), paoMesi: 12),
      ];
      final statistiche = statisticheBeauty(prodotti, adesso);
      expect(statistiche.totale, 5);
      expect(statistiche.aperti, 3);
      expect(statistiche.nuovi, 2);
      expect(statistiche.scaduti, 2);
      expect(statistiche.inScadenzaEntro7Giorni.map((p) => p.id).toList(), [
        '2',
      ]);
    });
  });

  group('importazione da file', () {
    test('legge profili, prodotti, foto e conteggi per profilo', () {
      final contenuto = jsonEncode({
        'formato': 'scheduling-beauty-import',
        'versione': 1,
        'profili': [
          {'id': 1, 'nome': 'Luca'},
          {'id': 2, 'nome': 'Lory'},
          {'id': 3, 'nome': 'Fede'},
        ],
        'prodotti': [
          {
            'idOriginale': 10,
            'profiloId': 1,
            'nome': 'Crema',
            'marca': 'Marca',
            'categoria': 'Skincare',
            'fotoBase64': 'aGVsbG8=',
            'paoMesi': 12,
            'apertoIl': '2026-01-29T00:00:00+00:00',
            'scadenzaFissa': false,
            'scadenzaFissaData': null,
            'finito': false,
            'quantitaRimasta': null,
            'nonPiuUtilizzato': false,
            'creatoIl': '2026-01-29T10:00:00+00:00',
          },
          {
            'idOriginale': 11,
            'profiloId': 2,
            'nome': 'Profumo',
            'marca': null,
            'categoria': null,
            'fotoBase64': null,
            'paoMesi': null,
            'apertoIl': null,
            'scadenzaFissa': true,
            'scadenzaFissaData': '2028-03-23T00:00:00+00:00',
            'finito': false,
            'quantitaRimasta': null,
            'nonPiuUtilizzato': true,
            'creatoIl': null,
          },
        ],
      });
      final dati = parseImportBeauty(contenuto);
      expect(dati.profili.map((p) => p.nome), ['Luca', 'Lory', 'Fede']);
      expect(dati.prodotti.length, 2);
      expect(dati.prodotti.first.id, '10');
      expect(dati.prodotti.first.profiloId, '1');
      expect(dati.prodotti.first.fotoBase64, 'aGVsbG8=');
      final scadenza = dati.prodotti.first.scadenzaCalcolata!;
      expect((scadenza.year, scadenza.month, scadenza.day), (2027, 1, 29));
      expect(dati.conteggiPerProfilo, {'Luca': 1, 'Lory': 1, 'Fede': 0});
    });

    test('rifiuta file sbagliati con messaggio chiaro', () {
      expect(
        () => parseImportBeauty('non json'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => parseImportBeauty('{"formato":"altro"}'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => parseImportBeauty(
          jsonEncode({
            'formato': 'scheduling-beauty-import',
            'profili': [
              {'id': 1, 'nome': 'Luca'},
            ],
            'prodotti': [
              {'idOriginale': 1, 'profiloId': 99, 'nome': 'X'},
            ],
          }),
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('compressione foto', () {
    test('riduce una foto grande a JPEG base64 sotto il limite', () {
      final grande = img.Image(width: 2000, height: 1500);
      img.fill(grande, color: img.ColorRgb8(30, 140, 220));
      final png = Uint8List.fromList(img.encodePng(grande));
      final base64Foto = comprimiFoto(png);
      final jpeg = base64Decode(base64Foto);
      expect(jpeg.length, lessThanOrEqualTo(180000));
      final ridotta = img.decodeJpg(jpeg);
      expect(ridotta, isNotNull);
      expect(ridotta!.width, lessThanOrEqualTo(800));
    });

    test('rifiuta byte che non sono un\'immagine', () {
      expect(
        () => comprimiFoto(Uint8List.fromList([1, 2, 3])),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
