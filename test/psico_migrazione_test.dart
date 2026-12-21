import 'package:flutter_test/flutter_test.dart';
import 'package:scheduling/models/sync_appointment.dart';
import 'package:scheduling/models/sync_payment.dart';
import 'package:scheduling/models/sync_recurrence.dart';
import 'package:scheduling/services/psico_migrazione_logica.dart';

SyncAppointment appuntamento(
  String id, {
  String data = '2026-01-05',
  int prezzo = 5000,
  int? prezzoOverride,
  String? ricorrenzaId = '2',
}) {
  return SyncAppointment(
    id: id,
    date: data,
    status: 'svolto',
    priceCents: prezzo,
    overridePriceCents: prezzoOverride,
    recurrenceId: ricorrenzaId,
    userId: 1,
  );
}

SyncPayment pagamento(String id, int importo) {
  return SyncPayment(
    id: id,
    paidOn: '2026-01-10',
    amountCents: importo,
    userId: 1,
    appointments: [
      SyncPaymentAllocation(
        appointmentId: '10',
        date: '2026-01-05',
        allocatedCents: importo,
      ),
    ],
  );
}

void main() {
  group('calcolaTotaliPsico', () {
    test('conta righe e somma pagamenti e prezzi effettivi', () {
      final totali = calcolaTotaliPsico(
        appuntamenti: [
          appuntamento('10', prezzo: 5000),
          appuntamento('11', prezzo: 5000, prezzoOverride: 6000),
        ],
        pagamenti: [pagamento('1', 5000), pagamento('2', 6000)],
        ricorrenze: [
          SyncRecurrence(id: '2', title: 'Lunedì', weekday: 1, isActive: true),
        ],
        regolePrezzo: [
          SyncPriceRule(
            id: '7',
            recurrenceId: '2',
            effectiveFrom: '2026-01-01',
            priceCents: 5000,
          ),
        ],
      );

      expect(totali.appuntamenti, 2);
      expect(totali.pagamenti, 2);
      expect(totali.ricorrenze, 1);
      expect(totali.regolePrezzo, 1);
      expect(totali.totalePagamentiCentesimi, 11000);
      expect(totali.totaleAppuntamentiCentesimi, 11000);
    });

    test('liste vuote danno totali a zero', () {
      final totali = calcolaTotaliPsico(
        appuntamenti: const [],
        pagamenti: const [],
        ricorrenze: const [],
        regolePrezzo: const [],
      );
      expect(totali.appuntamenti, 0);
      expect(totali.totalePagamentiCentesimi, 0);
      expect(totali.totaleAppuntamentiCentesimi, 0);
    });
  });

  group('verificaMigrazionePsico', () {
    PsicoTotali totali({
      int appuntamenti = 2,
      int pagamenti = 1,
      int totalePagamenti = 5000,
      int totaleAppuntamenti = 10000,
    }) {
      return PsicoTotali(
        appuntamenti: appuntamenti,
        pagamenti: pagamenti,
        ricorrenze: 1,
        regolePrezzo: 1,
        totalePagamentiCentesimi: totalePagamenti,
        totaleAppuntamentiCentesimi: totaleAppuntamenti,
      );
    }

    PsicoVerifica verifica({
      required PsicoTotali sorgente,
      required PsicoTotali destinazione,
      Set<String> idDestinazione = const {'10', '11'},
    }) {
      return verificaMigrazionePsico(
        sorgente: sorgente,
        destinazione: destinazione,
        idAppuntamentiSorgente: const {'10', '11'},
        idAppuntamentiDestinazione: idDestinazione,
        idPagamentiSorgente: const {'1'},
        idPagamentiDestinazione: const {'1'},
        idRicorrenzeSorgente: const {'2'},
        idRicorrenzeDestinazione: const {'2'},
        idRegoleSorgente: const {'7'},
        idRegoleDestinazione: const {'7'},
      );
    }

    test('copia identica supera la verifica', () {
      final esito = verifica(sorgente: totali(), destinazione: totali());
      expect(esito.ok, isTrue);
      expect(esito.differenze, isEmpty);
    });

    test('conteggio diverso viene segnalato', () {
      final esito = verifica(
        sorgente: totali(),
        destinazione: totali(appuntamenti: 1),
      );
      expect(esito.ok, isFalse);
      expect(esito.differenze.join(' '), contains('Appuntamenti'));
    });

    test('totale diverso viene segnalato', () {
      final esito = verifica(
        sorgente: totali(),
        destinazione: totali(totalePagamenti: 4999),
      );
      expect(esito.ok, isFalse);
      expect(esito.differenze.join(' '), contains('Totale pagamenti'));
    });

    test('documento mancante o extra viene segnalato', () {
      final mancante = verifica(
        sorgente: totali(),
        destinazione: totali(),
        idDestinazione: const {'10'},
      );
      expect(mancante.ok, isFalse);
      expect(mancante.differenze.join(' '), contains('mancanti'));

      final extra = verifica(
        sorgente: totali(),
        destinazione: totali(),
        idDestinazione: const {'10', '11', '99'},
      );
      expect(extra.ok, isFalse);
      expect(extra.differenze.join(' '), contains('extra'));
    });
  });

  group('serveMigrazionePsico', () {
    test('salta solo se completata', () {
      expect(serveMigrazionePsico(PsicoMigrazioneStato.completata), isFalse);
      expect(serveMigrazionePsico(PsicoMigrazioneStato.errore), isTrue);
      expect(serveMigrazionePsico(null), isTrue);
      expect(serveMigrazionePsico('altro'), isTrue);
    });
  });

  group('migrazioneInCorsoFresca', () {
    final adesso = DateTime(2026, 12, 21, 20, 0);

    test('in corso da poco blocca un secondo dispositivo', () {
      expect(
        migrazioneInCorsoFresca(
          statoMeta: PsicoMigrazioneStato.inCorso,
          inizio: adesso.subtract(const Duration(minutes: 1)),
          adesso: adesso,
        ),
        isTrue,
      );
    });

    test('in corso da troppo tempo è considerato abbandonato', () {
      expect(
        migrazioneInCorsoFresca(
          statoMeta: PsicoMigrazioneStato.inCorso,
          inizio: adesso.subtract(const Duration(minutes: 10)),
          adesso: adesso,
        ),
        isFalse,
      );
    });

    test('altri stati non bloccano', () {
      expect(
        migrazioneInCorsoFresca(
          statoMeta: PsicoMigrazioneStato.errore,
          inizio: adesso,
          adesso: adesso,
        ),
        isFalse,
      );
      expect(
        migrazioneInCorsoFresca(
          statoMeta: PsicoMigrazioneStato.inCorso,
          inizio: null,
          adesso: adesso,
        ),
        isFalse,
      );
    });
  });

  group('documenti di migrazione', () {
    test('conservano ID Supabase, riferimenti e created_at', () {
      final documenti = documentiAppuntamenti(
        [appuntamento('268', ricorrenzaId: '3')],
        {'268': '2026-01-01T10:00:00Z'},
      );

      expect(documenti.keys, ['268']);
      final dati = documenti['268']!;
      expect(dati['recurrence_id'], '3');
      expect(dati['created_at'], '2026-01-01T10:00:00Z');
      expect(dati['price_cents'], 5000);
      expect(dati.containsKey('id'), isFalse);
    });

    test('pagamenti conservano le allocazioni con appointment_id', () {
      final documenti = documentiPagamenti([pagamento('16', 7500)], const {});
      final allocazioni = documenti['16']!['appointments'] as List;
      expect(allocazioni, hasLength(1));
      final allocazione = allocazioni.single as Map;
      expect(allocazione['appointment_id'], '10');
      expect(allocazione['allocated_cents'], 7500);
    });

    test('senza created_at il campo non viene aggiunto', () {
      final documenti = documentiRicorrenze([
        SyncRecurrence(id: '1', title: 'Martedì', weekday: 2, isActive: false),
      ], const {});
      expect(documenti['1']!.containsKey('created_at'), isFalse);
      expect(documenti['1']!['is_active'], isFalse);
    });
  });

  group('confrontaIdPsico', () {
    test('ordina gli ID numerici per valore, prima degli automatici', () {
      final id = ['abc', '10', '2', '268', 'xyz']..sort(confrontaIdPsico);
      expect(id, ['2', '10', '268', 'abc', 'xyz']);
    });
  });

  group('PsicoTotali', () {
    test('toMap/fromMap conservano i valori', () {
      const totali = PsicoTotali(
        appuntamenti: 268,
        pagamenti: 16,
        ricorrenze: 3,
        regolePrezzo: 3,
        totalePagamentiCentesimi: 772500,
        totaleAppuntamentiCentesimi: 2010000,
      );
      final riletti = PsicoTotali.fromMap(totali.toMap());
      expect(riletti.appuntamenti, 268);
      expect(riletti.pagamenti, 16);
      expect(riletti.totalePagamentiCentesimi, 772500);
      expect(riletti.totaleAppuntamentiCentesimi, 2010000);
    });
  });
}
