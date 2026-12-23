import 'package:flutter_test/flutter_test.dart';
import 'package:scheduling/models/libro.dart';
import 'package:scheduling/utils/testo_libro.dart';

BloccoLibro _paragrafo(String testo, {int capitolo = 0}) {
  return BloccoLibro(
    tipo: TipoBlocco.paragrafo,
    segmenti: [SegmentoTesto(testo: testo)],
    capitolo: capitolo,
  );
}

ContenutoLibro _contenutoDaBlocchi(List<BloccoLibro> blocchi) {
  final tokenizzati = tokenizzaBlocchi(blocchi);
  final capitoli = <CapitoloLibro>[];
  final capitoliVisti = <int>{};
  for (var b = 0; b < blocchi.length; b++) {
    if (capitoliVisti.add(blocchi[b].capitolo)) {
      capitoli.add(
        CapitoloLibro(
          titolo: 'Capitolo ${blocchi[b].capitolo + 1}',
          bloccoIniziale: b,
          parolaIniziale: tokenizzati.parolaInizialeBlocco[b],
        ),
      );
    }
  }
  return ContenutoLibro(
    blocchi: blocchi,
    parole: tokenizzati.parole,
    capitoli: capitoli,
    indice: const [],
    parolaInizialeBlocco: tokenizzati.parolaInizialeBlocco,
  );
}

void main() {
  group('tokenizzaBlocchi', () {
    test('divide in parole conservando apostrofi e punteggiatura', () {
      final risultato = tokenizzaBlocchi([
        _paragrafo("L'amico di Luca legge un libro. Poi dorme!"),
      ]);
      final parole = risultato.parole;
      expect(parole.map((p) => p.testo).toList(), [
        "L'amico",
        'di',
        'Luca',
        'legge',
        'un',
        'libro.',
        'Poi',
        'dorme!',
      ]);
      expect(parole[5].fineFrase, isTrue);
      expect(parole[7].fineFrase, isTrue);
      expect(parole[7].fineParagrafo, isTrue);
      expect(parole[0].fineFrase, isFalse);
    });

    test('una parola spezzata tra segmenti resta una parola sola', () {
      final risultato = tokenizzaBlocchi([
        const BloccoLibro(
          tipo: TipoBlocco.paragrafo,
          segmenti: [
            SegmentoTesto(testo: 'La let'),
            SegmentoTesto(testo: 'tura', grassetto: true),
            SegmentoTesto(testo: ' veloce'),
          ],
        ),
      ]);
      expect(risultato.parole.map((p) => p.testo).toList(), [
        'La',
        'lettura',
        'veloce',
      ]);
      expect(risultato.parole[1].grassetto, isFalse);
    });

    test("un'iniziale puntata non chiude la frase", () {
      final risultato = tokenizzaBlocchi([
        _paragrafo('G. Verdi scrisse opere. Fine.'),
      ]);
      expect(risultato.parole[0].fineFrase, isFalse);
      expect(risultato.parole[3].fineFrase, isTrue);
    });

    test('parolaInizialeBlocco salta i blocchi senza testo', () {
      final risultato = tokenizzaBlocchi([
        _paragrafo('Uno due tre.'),
        const BloccoLibro(tipo: TipoBlocco.separatore),
        _paragrafo('Quattro cinque.'),
      ]);
      expect(risultato.parolaInizialeBlocco, [0, 3, 3]);
      expect(risultato.parole.length, 5);
    });
  });

  group('dividiPerLetteraFocale', () {
    test('parole di lunghezza diversa', () {
      expect(dividiPerLetteraFocale('a'), ('', 'a', ''));
      expect(dividiPerLetteraFocale('casa'), ('c', 'a', 'sa'));
      expect(dividiPerLetteraFocale('lettura'), ('le', 't', 'tura'));
      expect(dividiPerLetteraFocale('velocemente'), ('vel', 'o', 'cemente'));
    });

    test('salta la punteggiatura iniziale', () {
      expect(dividiPerLetteraFocale('«ciao»'), ('«c', 'i', 'ao»'));
    });
  });

  group('durataParola', () {
    ParolaLibro parola(
      String testo, {
      bool fineFrase = false,
      bool fineParagrafo = false,
    }) {
      return ParolaLibro(
        testo: testo,
        blocco: 0,
        capitolo: 0,
        fineFrase: fineFrase,
        fineParagrafo: fineParagrafo,
      );
    }

    test('a 300 parole al minuto la base è 200 ms', () {
      expect(durataParola(parola('casa'), 300).inMilliseconds, 200);
    });

    test('le pause su punteggiatura e paragrafo allungano la durata', () {
      expect(durataParola(parola('casa,'), 300).inMilliseconds, 300);
      expect(
        durataParola(parola('casa.', fineFrase: true), 300).inMilliseconds,
        400,
      );
      expect(
        durataParola(
          parola('casa.', fineFrase: true, fineParagrafo: true),
          300,
        ).inMilliseconds,
        520,
      );
    });

    test('le parole lunghe restano un po\' di più', () {
      expect(durataParola(parola('velocemente'), 300).inMilliseconds, 240);
    });
  });

  group('salti di frase', () {
    final contenuto = _contenutoDaBlocchi([
      _paragrafo('Prima frase qui. Seconda frase più lunga di prima. Terza.'),
    ]);

    test('inizioFraseSuccessiva', () {
      expect(inizioFraseSuccessiva(contenuto.parole, 0), 3);
      expect(inizioFraseSuccessiva(contenuto.parole, 4), 9);
    });

    test('inizioFrasePrecedente', () {
      expect(inizioFrasePrecedente(contenuto.parole, 9), 3);
      expect(inizioFrasePrecedente(contenuto.parole, 3), 0);
      expect(inizioFrasePrecedente(contenuto.parole, 0), 0);
    });
  });

  group('cercaNelLibro', () {
    final contenuto = _contenutoDaBlocchi([
      _paragrafo('La città è bella. Una città sul mare, città di luce.'),
    ]);

    test('trova senza distinguere accenti e maiuscole', () {
      final risultati = cercaNelLibro(contenuto, 'CITTA');
      expect(risultati.length, 3);
      expect(risultati.first.parola, 1);
    });

    test('trova le frasi di più parole', () {
      final risultati = cercaNelLibro(contenuto, 'città sul mare');
      expect(risultati.length, 1);
      expect(risultati.first.corrispondenza, 'città sul mare,');
    });
  });

  group('Impaginatore', () {
    test('le pagine coprono tutte le parole in ordine', () {
      final contenuto = _contenutoDaBlocchi([
        const BloccoLibro(
          tipo: TipoBlocco.titolo,
          livelloTitolo: 1,
          segmenti: [SegmentoTesto(testo: 'Capitolo uno')],
        ),
        _paragrafo(
          'Luca legge un libro sul divano. Il libro parla di viaggi e di '
          'mari lontani, di città antiche e di persone coraggiose che '
          'attraversano il mondo con una mappa e molta pazienza. Ogni '
          'pagina porta una sorpresa nuova e una parola da ricordare.',
        ),
        const BloccoLibro(tipo: TipoBlocco.separatore),
        _paragrafo(
          'La sera cala piano sulla casa. Fuori piove, dentro il tè è '
          'caldo e la storia continua senza fretta, una parola dopo '
          'l\'altra, fino all\'ultima riga del capitolo.',
        ),
        const BloccoLibro(
          tipo: TipoBlocco.titolo,
          livelloTitolo: 1,
          segmenti: [SegmentoTesto(testo: 'Capitolo due')],
          capitolo: 1,
        ),
        _paragrafo(
          'Il secondo capitolo comincia con un viaggio in treno. Luca '
          'guarda dal finestrino e pensa alla lettura veloce: una parola '
          'alla volta, sempre al centro dello schermo.',
          capitolo: 1,
        ),
      ]);

      final pagine = Impaginatore(
        contenuto: contenuto,
        larghezza: 320,
        altezza: 420,
        dimensioneCarattere: 16,
        serif: true,
        interlinea: 1.5,
      ).impagina();

      expect(pagine.length, greaterThan(1));

      // Ogni parola compare in esattamente una porzione, in ordine.
      final coperte = <int>[];
      for (final pagina in pagine) {
        for (final porzione in pagina.porzioni) {
          for (var i = porzione.parolaDa; i < porzione.parolaA; i++) {
            coperte.add(i);
          }
        }
      }
      expect(coperte, List.generate(contenuto.parole.length, (i) => i));

      // Il secondo capitolo comincia a inizio pagina.
      final parolaCapitolo2 = contenuto.capitoli[1].parolaIniziale;
      final paginaCapitolo2 = paginaDiParola(pagine, parolaCapitolo2);
      expect(pagine[paginaCapitolo2].parolaIniziale, parolaCapitolo2);

      // paginaDiParola è coerente con le pagine.
      for (var p = 0; p < pagine.length; p++) {
        expect(paginaDiParola(pagine, pagine[p].parolaIniziale), p);
      }
    });

    test('un carattere più grande produce più pagine', () {
      final contenuto = _contenutoDaBlocchi([
        _paragrafo(
          'Parole parole parole parole parole parole parole parole '
          'parole parole parole parole parole parole parole parole '
          'parole parole parole parole parole parole parole parole.',
        ),
      ]);
      final piccole = Impaginatore(
        contenuto: contenuto,
        larghezza: 320,
        altezza: 420,
        dimensioneCarattere: 14,
        serif: false,
        interlinea: 1.4,
      ).impagina();
      final grandi = Impaginatore(
        contenuto: contenuto,
        larghezza: 320,
        altezza: 420,
        dimensioneCarattere: 26,
        serif: false,
        interlinea: 1.4,
      ).impagina();
      expect(grandi.length, greaterThanOrEqualTo(piccole.length));
    });
  });

  group('parolaDopoCambioPagina', () {
    test('cambio manuale: parola in pagina resta', () {
      expect(
        parolaDopoCambioPagina(
          parolaCorrente: 150,
          destinazioneSalto: null,
          parolaInizialePagina: 100,
          parolaFinalePagina: 200,
        ),
        150,
      );
    });

    test(
      'cambio manuale: parola fuori pagina diventa la prima della pagina',
      () {
        expect(
          parolaDopoCambioPagina(
            parolaCorrente: 50,
            destinazioneSalto: null,
            parolaInizialePagina: 100,
            parolaFinalePagina: 200,
          ),
          100,
        );
      },
    );

    test('salto programmatico: pagina intermedia non sposta la posizione', () {
      expect(
        parolaDopoCambioPagina(
          parolaCorrente: 250,
          destinazioneSalto: 250,
          parolaInizialePagina: 100,
          parolaFinalePagina: 200,
        ),
        isNull,
      );
    });

    test('salto programmatico: pagina di destinazione conferma la parola', () {
      expect(
        parolaDopoCambioPagina(
          parolaCorrente: 250,
          destinazioneSalto: 250,
          parolaInizialePagina: 200,
          parolaFinalePagina: 300,
        ),
        250,
      );
    });

    test('salto programmatico all indietro: transito e arrivo', () {
      expect(
        parolaDopoCambioPagina(
          parolaCorrente: 120,
          destinazioneSalto: 120,
          parolaInizialePagina: 200,
          parolaFinalePagina: 300,
        ),
        isNull,
      );
      expect(
        parolaDopoCambioPagina(
          parolaCorrente: 120,
          destinazioneSalto: 120,
          parolaInizialePagina: 100,
          parolaFinalePagina: 200,
        ),
        120,
      );
    });
  });

  group('azioneToccoLetturaVeloce', () {
    test('zona gialla a sinistra: indietro di una parola', () {
      expect(
        azioneToccoLetturaVeloce(frazioneX: 0.1, frazioneY: 0.3),
        AzioneToccoLetturaVeloce.indietro,
      );
      expect(
        azioneToccoLetturaVeloce(frazioneX: 0.34, frazioneY: 0.05),
        AzioneToccoLetturaVeloce.indietro,
      );
    });

    test('zona blu a destra: avanti di una parola', () {
      expect(
        azioneToccoLetturaVeloce(frazioneX: 0.9, frazioneY: 0.3),
        AzioneToccoLetturaVeloce.avanti,
      );
      expect(
        azioneToccoLetturaVeloce(frazioneX: 0.66, frazioneY: 0.05),
        AzioneToccoLetturaVeloce.avanti,
      );
    });

    test('zona verde sotto: pausa o ripresa su tutta la larghezza', () {
      for (final x in [0.05, 0.5, 0.95]) {
        expect(
          azioneToccoLetturaVeloce(frazioneX: x, frazioneY: 0.8),
          AzioneToccoLetturaVeloce.pausaRiprendi,
        );
      }
    });

    test('colonna centrale sopra: pausa o ripresa', () {
      expect(
        azioneToccoLetturaVeloce(frazioneX: 0.5, frazioneY: 0.3),
        AzioneToccoLetturaVeloce.pausaRiprendi,
      );
    });

    test('confine anteprima pagina: sopra sposta, sotto pausa', () {
      expect(
        azioneToccoLetturaVeloce(
          frazioneX: 0.1,
          frazioneY: frazioneAltezzaAnteprimaPagina,
        ),
        AzioneToccoLetturaVeloce.indietro,
      );
      expect(
        azioneToccoLetturaVeloce(
          frazioneX: 0.1,
          frazioneY: frazioneAltezzaAnteprimaPagina + 0.01,
        ),
        AzioneToccoLetturaVeloce.pausaRiprendi,
      );
    });
  });
}
