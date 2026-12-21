import 'package:flutter_test/flutter_test.dart';
import 'package:scheduling/models/app_task.dart';
import 'package:scheduling/models/intervallo.dart';
import 'package:scheduling/models/routine.dart';

SessioneIntervalli _sessione({DateTime? inizio}) {
  return SessioneIntervalli(
    titolo: 'Prova',
    intervalli: const [
      IntervalloConfig(id: 'a', nome: 'Primo', durataSecondi: 30),
      IntervalloConfig(id: 'b', nome: 'Secondo', durataSecondi: 20),
      IntervalloConfig(id: 'c', nome: 'Terzo', durataSecondi: 10),
    ],
    inizio: inizio ?? DateTime(2026, 12, 21, 8, 0, 0),
  );
}

void main() {
  group('SessioneIntervalli.statoA', () {
    test(
      'prima dell\'inizio è in attesa con il primo intervallo come prossimo',
      () {
        final stato = _sessione().statoA(DateTime(2026, 12, 21, 7, 59, 30));
        expect(stato.fase, FaseSessione.inAttesa);
        expect(stato.prossimo?.nome, 'Primo');
        expect(stato.rimanenteCorrente, const Duration(seconds: 30));
      },
    );

    test(
      'durante il primo intervallo riporta corrente, prossimo e rimanente',
      () {
        final stato = _sessione().statoA(DateTime(2026, 12, 21, 8, 0, 10));
        expect(stato.fase, FaseSessione.inCorso);
        expect(stato.indiceCorrente, 0);
        expect(stato.corrente?.nome, 'Primo');
        expect(stato.prossimo?.nome, 'Secondo');
        expect(stato.rimanenteCorrente, const Duration(seconds: 20));
        expect(stato.rimanenteTotale, const Duration(seconds: 50));
      },
    );

    test('al confine esatto passa all\'intervallo successivo', () {
      final stato = _sessione().statoA(DateTime(2026, 12, 21, 8, 0, 30));
      expect(stato.indiceCorrente, 1);
      expect(stato.corrente?.nome, 'Secondo');
      expect(stato.rimanenteCorrente, const Duration(seconds: 20));
    });

    test('nell\'ultimo intervallo il prossimo è nullo', () {
      final stato = _sessione().statoA(DateTime(2026, 12, 21, 8, 0, 55));
      expect(stato.corrente?.nome, 'Terzo');
      expect(stato.prossimo, isNull);
      expect(stato.rimanenteCorrente, const Duration(seconds: 5));
    });

    test('dopo la fine è completata', () {
      final stato = _sessione().statoA(DateTime(2026, 12, 21, 8, 1, 0));
      expect(stato.fase, FaseSessione.completata);
      expect(stato.rimanenteTotale, Duration.zero);
    });
  });

  group('Pausa e ripresa', () {
    test('in pausa il tempo rimanente resta congelato', () {
      final inPausa = _sessione().mettiInPausa(
        DateTime(2026, 12, 21, 8, 0, 10),
      );
      final stato = inPausa.statoA(DateTime(2026, 12, 21, 8, 5, 0));
      expect(stato.fase, FaseSessione.inPausa);
      expect(stato.rimanenteCorrente, const Duration(seconds: 20));
    });

    test('dopo la ripresa il conto riparte da dove era rimasto', () {
      final ripresa = _sessione()
          .mettiInPausa(DateTime(2026, 12, 21, 8, 0, 10))
          .riprendi(DateTime(2026, 12, 21, 8, 2, 0));
      final stato = ripresa.statoA(DateTime(2026, 12, 21, 8, 2, 5));
      expect(stato.fase, FaseSessione.inCorso);
      expect(stato.rimanenteCorrente, const Duration(seconds: 15));
    });
  });

  group('Salta al prossimo', () {
    test('chiude subito l\'intervallo corrente', () {
      final saltata = _sessione().saltaAlProssimo(
        DateTime(2026, 12, 21, 8, 0, 10),
      );
      final stato = saltata.statoA(DateTime(2026, 12, 21, 8, 0, 10));
      expect(stato.corrente?.nome, 'Secondo');
      expect(stato.rimanenteCorrente, const Duration(seconds: 20));
    });
  });

  group('Serializzazione', () {
    test('roundtrip JSON della sessione', () {
      final originale = _sessione().mettiInPausa(
        DateTime(2026, 12, 21, 8, 0, 10),
      );
      final ricaricata = SessioneIntervalli.fromMap(originale.toMap());
      expect(ricaricata.titolo, originale.titolo);
      expect(ricaricata.intervalli.length, 3);
      expect(ricaricata.intervalli[1].nome, 'Secondo');
      expect(ricaricata.inPausa, isTrue);
      expect(ricaricata.inizio, originale.inizio);
    });
  });

  group('sessioneDaRoutine', () {
    Routine routine() {
      return Routine(
        id: 'r1',
        name: 'Mattina',
        targetEndTime: DateTime(2026, 12, 21, 8, 30),
        tasks: [
          AppTask(
            id: 't1',
            title: 'Sveglia',
            duration: const Duration(minutes: 10),
          ),
          AppTask(
            id: 't2',
            title: 'Colazione',
            duration: const Duration(minutes: 20),
          ),
        ],
      );
    }

    test('prima dell\'inizio la sessione è in attesa alle 08:00', () {
      final sessione = sessioneDaRoutine(
        routine(),
        preparazioneSonno: false,
        adesso: DateTime(2026, 12, 21, 7, 0),
      );
      expect(sessione.inizio, DateTime(2026, 12, 21, 8, 0));
      expect(sessione.intervalli.map((i) => i.nome), ['Sveglia', 'Colazione']);
      expect(
        sessione.statoA(DateTime(2026, 12, 21, 7, 0)).fase,
        FaseSessione.inAttesa,
      );
    });

    test('dentro la routine entra nell\'intervallo corrente', () {
      final sessione = sessioneDaRoutine(
        routine(),
        preparazioneSonno: false,
        adesso: DateTime(2026, 12, 21, 8, 15),
      );
      final stato = sessione.statoA(DateTime(2026, 12, 21, 8, 15));
      expect(stato.corrente?.nome, 'Colazione');
      expect(stato.rimanenteCorrente, const Duration(minutes: 15));
    });

    test('routine finita: sposta la sessione al giorno successivo', () {
      final sessione = sessioneDaRoutine(
        routine(),
        preparazioneSonno: false,
        adesso: DateTime(2026, 12, 21, 9, 0),
      );
      expect(sessione.inizio, DateTime(2026, 12, 22, 8, 0));
    });
  });

  group('Formattazione', () {
    test('formattaDurata', () {
      expect(formattaDurata(const Duration(seconds: 65)), '01:05');
      expect(
        formattaDurata(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
      expect(formattaDurata(const Duration(seconds: -5)), '00:00');
    });

    test('formattaDurataBreve', () {
      expect(formattaDurataBreve(const Duration(seconds: 30)), '30 sec');
      expect(formattaDurataBreve(const Duration(minutes: 5)), '5 min');
      expect(formattaDurataBreve(const Duration(minutes: 90)), '1 h 30 min');
    });
  });

  group('Live Activity', () {
    test('attiva di default e salvata nella sessione', () {
      final sessione = _sessione();
      expect(sessione.liveActivityAttiva, isTrue);
      final riletta = SessioneIntervalli.fromMap(sessione.toMap());
      expect(riletta.liveActivityAttiva, isTrue);
    });

    test('sessioni salvate prima del campo restano compatibili', () {
      final mappa = _sessione().toMap()..remove('liveActivityAttiva');
      expect(SessioneIntervalli.fromMap(mappa).liveActivityAttiva, isTrue);
    });

    test('copyWith e pausa conservano la scelta', () {
      final sessione = _sessione().copyWith(liveActivityAttiva: false);
      expect(sessione.copyWith().liveActivityAttiva, isFalse);
      expect(
        sessione
            .mettiInPausa(DateTime(2026, 12, 21, 8, 0, 5))
            .riprendi(DateTime(2026, 12, 21, 8, 0, 20))
            .liveActivityAttiva,
        isFalse,
      );
    });
  });
}
