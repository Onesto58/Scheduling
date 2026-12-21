import '../models/sync_appointment.dart';
import '../models/sync_payment.dart';
import '../models/sync_recurrence.dart';

/// Logica pura della migrazione Psico da Supabase a Firestore.
///
/// Contiene solo calcoli deterministici sui modelli (conteggi, totali,
/// costruzione dei documenti di destinazione e decisione di esecuzione),
/// senza chiamate di rete: è la parte coperta dai test unitari.

/// Nomi delle collezioni Firestore di destinazione.
class PsicoCollezioni {
  static const String appuntamenti = 'psico_appuntamenti';
  static const String pagamenti = 'psico_pagamenti';
  static const String ricorrenze = 'psico_ricorrenze';
  static const String regolePrezzo = 'psico_regole_prezzo';
  static const String meta = 'psico_meta';
  static const String metaDocumentoMigrazione = 'migrazione';
}

/// Stato registrato nel documento meta della migrazione.
class PsicoMigrazioneStato {
  static const String completata = 'completata';
  static const String errore = 'errore';
  static const String inCorso = 'in_corso';
}

/// Vero se un altro dispositivo ha dichiarato la migrazione in corso
/// da poco: in quel caso questo dispositivo aspetta invece di scrivere
/// gli stessi documenti in parallelo. Oltre la soglia il tentativo è
/// considerato abbandonato (app chiusa a metà) e si può ripartire.
bool migrazioneInCorsoFresca({
  required String? statoMeta,
  required DateTime? inizio,
  required DateTime adesso,
}) {
  if (statoMeta != PsicoMigrazioneStato.inCorso || inizio == null) {
    return false;
  }
  return adesso.difference(inizio) < const Duration(minutes: 5);
}

/// Conteggi e totali usati per verificare che la copia su Firestore
/// corrisponda alla sorgente Supabase.
class PsicoTotali {
  final int appuntamenti;
  final int pagamenti;
  final int ricorrenze;
  final int regolePrezzo;

  /// Somma di `amount_cents` dei pagamenti, in centesimi.
  final int totalePagamentiCentesimi;

  /// Somma del prezzo effettivo degli appuntamenti, in centesimi.
  final int totaleAppuntamentiCentesimi;

  const PsicoTotali({
    required this.appuntamenti,
    required this.pagamenti,
    required this.ricorrenze,
    required this.regolePrezzo,
    required this.totalePagamentiCentesimi,
    required this.totaleAppuntamentiCentesimi,
  });

  Map<String, dynamic> toMap() {
    return {
      'appuntamenti': appuntamenti,
      'pagamenti': pagamenti,
      'ricorrenze': ricorrenze,
      'regole_prezzo': regolePrezzo,
      'totale_pagamenti_centesimi': totalePagamentiCentesimi,
      'totale_appuntamenti_centesimi': totaleAppuntamentiCentesimi,
    };
  }

  factory PsicoTotali.fromMap(Map<String, dynamic> map) {
    int leggi(String chiave) {
      final valore = map[chiave];
      if (valore is num) return valore.toInt();
      return 0;
    }

    return PsicoTotali(
      appuntamenti: leggi('appuntamenti'),
      pagamenti: leggi('pagamenti'),
      ricorrenze: leggi('ricorrenze'),
      regolePrezzo: leggi('regole_prezzo'),
      totalePagamentiCentesimi: leggi('totale_pagamenti_centesimi'),
      totaleAppuntamentiCentesimi: leggi('totale_appuntamenti_centesimi'),
    );
  }
}

/// Calcola conteggi e totali da liste di modelli Psico.
PsicoTotali calcolaTotaliPsico({
  required List<SyncAppointment> appuntamenti,
  required List<SyncPayment> pagamenti,
  required List<SyncRecurrence> ricorrenze,
  required List<SyncPriceRule> regolePrezzo,
}) {
  return PsicoTotali(
    appuntamenti: appuntamenti.length,
    pagamenti: pagamenti.length,
    ricorrenze: ricorrenze.length,
    regolePrezzo: regolePrezzo.length,
    totalePagamentiCentesimi: pagamenti.fold<int>(
      0,
      (somma, p) => somma + p.amountCents,
    ),
    totaleAppuntamentiCentesimi: appuntamenti.fold<int>(
      0,
      (somma, a) => somma + a.effectivePriceCents,
    ),
  );
}

/// Esito del confronto sorgente/destinazione: elenco di differenze
/// descritte solo con conteggi e totali, mai con contenuti delle righe.
class PsicoVerifica {
  final List<String> differenze;

  const PsicoVerifica(this.differenze);

  bool get ok => differenze.isEmpty;
}

/// Confronta totali e insiemi di ID tra sorgente e destinazione.
PsicoVerifica verificaMigrazionePsico({
  required PsicoTotali sorgente,
  required PsicoTotali destinazione,
  required Set<String> idAppuntamentiSorgente,
  required Set<String> idAppuntamentiDestinazione,
  required Set<String> idPagamentiSorgente,
  required Set<String> idPagamentiDestinazione,
  required Set<String> idRicorrenzeSorgente,
  required Set<String> idRicorrenzeDestinazione,
  required Set<String> idRegoleSorgente,
  required Set<String> idRegoleDestinazione,
}) {
  final differenze = <String>[];

  void confrontaConteggio(String nome, int atteso, int trovato) {
    if (atteso != trovato) {
      differenze.add('$nome: attesi $atteso, trovati $trovato');
    }
  }

  void confrontaId(String nome, Set<String> attesi, Set<String> trovati) {
    final mancanti = attesi.difference(trovati).length;
    final extra = trovati.difference(attesi).length;
    if (mancanti > 0) {
      differenze.add('$nome: $mancanti documenti mancanti su Firestore');
    }
    if (extra > 0) {
      differenze.add('$nome: $extra documenti extra su Firestore');
    }
  }

  confrontaConteggio(
    'Appuntamenti',
    sorgente.appuntamenti,
    destinazione.appuntamenti,
  );
  confrontaConteggio('Pagamenti', sorgente.pagamenti, destinazione.pagamenti);
  confrontaConteggio(
    'Ricorrenze',
    sorgente.ricorrenze,
    destinazione.ricorrenze,
  );
  confrontaConteggio(
    'Regole prezzo',
    sorgente.regolePrezzo,
    destinazione.regolePrezzo,
  );
  confrontaConteggio(
    'Totale pagamenti (centesimi)',
    sorgente.totalePagamentiCentesimi,
    destinazione.totalePagamentiCentesimi,
  );
  confrontaConteggio(
    'Totale appuntamenti (centesimi)',
    sorgente.totaleAppuntamentiCentesimi,
    destinazione.totaleAppuntamentiCentesimi,
  );
  confrontaId(
    'Appuntamenti',
    idAppuntamentiSorgente,
    idAppuntamentiDestinazione,
  );
  confrontaId('Pagamenti', idPagamentiSorgente, idPagamentiDestinazione);
  confrontaId('Ricorrenze', idRicorrenzeSorgente, idRicorrenzeDestinazione);
  confrontaId('Regole prezzo', idRegoleSorgente, idRegoleDestinazione);

  return PsicoVerifica(differenze);
}

/// Decide se la migrazione deve essere eseguita in base allo stato meta.
///
/// Solo lo stato `completata` la salta: assenza del documento o un
/// precedente errore fanno ripartire la migrazione, che è idempotente
/// perché scrive sempre gli stessi documenti con gli stessi ID.
bool serveMigrazionePsico(String? statoMeta) {
  return statoMeta != PsicoMigrazioneStato.completata;
}

/// Confronto tra ID che ordina gli ID numerici (ereditati da Supabase)
/// per valore numerico e li mette prima degli ID automatici Firestore.
int confrontaIdPsico(String a, String b) {
  final numeroA = int.tryParse(a);
  final numeroB = int.tryParse(b);
  if (numeroA != null && numeroB != null) {
    return numeroA.compareTo(numeroB);
  }
  if (numeroA != null) return -1;
  if (numeroB != null) return 1;
  return a.compareTo(b);
}

/// Documenti Firestore da scrivere per una collezione: ID documento ->
/// dati. Gli ID Supabase sono conservati come ID documento (stringhe),
/// così i riferimenti `recurrence_id` e `appointment_id` restano validi.
typedef PsicoDocumentiMigrazione = Map<String, Map<String, dynamic>>;

/// Costruisce i documenti di destinazione dai modelli sorgente,
/// conservando anche `created_at` quando la riga Supabase lo contiene.
PsicoDocumentiMigrazione documentiAppuntamenti(
  List<SyncAppointment> appuntamenti,
  Map<String, String?> createdAtPerId,
) {
  return {
    for (final appuntamento in appuntamenti)
      appuntamento.id: {
        ...appuntamento.toMap(),
        if (createdAtPerId[appuntamento.id] != null)
          'created_at': createdAtPerId[appuntamento.id],
      },
  };
}

PsicoDocumentiMigrazione documentiPagamenti(
  List<SyncPayment> pagamenti,
  Map<String, String?> createdAtPerId,
) {
  return {
    for (final pagamento in pagamenti)
      pagamento.id: {
        ...pagamento.toMap(),
        if (createdAtPerId[pagamento.id] != null)
          'created_at': createdAtPerId[pagamento.id],
      },
  };
}

PsicoDocumentiMigrazione documentiRicorrenze(
  List<SyncRecurrence> ricorrenze,
  Map<String, String?> createdAtPerId,
) {
  return {
    for (final ricorrenza in ricorrenze)
      ricorrenza.id: {
        ...ricorrenza.toMap(),
        if (createdAtPerId[ricorrenza.id] != null)
          'created_at': createdAtPerId[ricorrenza.id],
      },
  };
}

PsicoDocumentiMigrazione documentiRegolePrezzo(
  List<SyncPriceRule> regole,
  Map<String, String?> createdAtPerId,
) {
  return {
    for (final regola in regole)
      regola.id: {
        ...regola.toMap(),
        if (createdAtPerId[regola.id] != null)
          'created_at': createdAtPerId[regola.id],
      },
  };
}
