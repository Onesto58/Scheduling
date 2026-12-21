import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/sync_appointment.dart';
import '../models/sync_payment.dart';
import '../models/sync_recurrence.dart';
import 'psico_migrazione_logica.dart';
import 'sync_supabase_service.dart';

/// Esito di un tentativo di migrazione Psico.
class PsicoMigrazioneEsito {
  /// Vero se la migrazione è stata eseguita in questa sessione;
  /// falso se era già completata in precedenza.
  final bool eseguitaOra;

  /// Conteggi e totali verificati su Firestore.
  final PsicoTotali totali;

  const PsicoMigrazioneEsito({required this.eseguitaOra, required this.totali});
}

/// Migrazione una tantum dei dati Psico da Supabase a Firestore.
///
/// Gira dentro l'app dopo il login Firebase, così le scritture su
/// Firestore avvengono con l'account di Luca e rispettano le regole.
/// È idempotente: scrive sempre gli stessi documenti con gli stessi ID
/// (quelli Supabase), quindi un nuovo tentativo dopo un fallimento
/// parziale completa la copia senza duplicati. I dati su Supabase non
/// vengono mai modificati.
class PsicoMigrazioneService {
  PsicoMigrazioneService({
    FirebaseFirestore? firestore,
    SyncSupabaseService? supabase,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _supabase = supabase ?? SyncSupabaseService();

  final FirebaseFirestore _firestore;
  final SyncSupabaseService _supabase;

  DocumentReference<Map<String, dynamic>> get _meta => _firestore
      .collection(PsicoCollezioni.meta)
      .doc(PsicoCollezioni.metaDocumentoMigrazione);

  /// Esegue la migrazione se non risulta già completata.
  ///
  /// [onProgress] riceve descrizioni brevi dell'avanzamento, con soli
  /// conteggi: mai contenuti delle righe.
  Future<PsicoMigrazioneEsito> eseguiSeNecessaria({
    void Function(String passo)? onProgress,
  }) async {
    void progresso(String passo) => onProgress?.call(passo);

    progresso('Controllo dello stato della migrazione…');
    final giaFatta = await _attendiOReclamaMigrazione(progresso);
    if (giaFatta != null) return giaFatta;

    try {
      progresso('Lettura dei dati da Supabase…');
      final righeAppuntamenti = await _supabase.leggiTabellaPerMigrazione(
        SyncSupabaseService.appointmentsTable,
      );
      final righePagamenti = await _supabase.leggiTabellaPerMigrazione(
        SyncSupabaseService.paymentsTable,
      );
      final righeRicorrenze = await _supabase.leggiTabellaPerMigrazione(
        SyncSupabaseService.recurrencesTable,
      );
      final righeRegole = await _supabase.leggiTabellaPerMigrazione(
        SyncSupabaseService.priceRulesTable,
      );

      final appuntamenti = righeAppuntamenti
          .map((riga) => SyncAppointment.fromMap(riga, _idStringa(riga)))
          .toList();
      final pagamenti = righePagamenti
          .map((riga) => SyncPayment.fromMap(riga, _idStringa(riga)))
          .toList();
      final ricorrenze = righeRicorrenze
          .map((riga) => SyncRecurrence.fromMap(riga, _idStringa(riga)))
          .toList();
      final regole = righeRegole
          .map((riga) => SyncPriceRule.fromMap(riga, _idStringa(riga)))
          .toList();

      final totaliSorgente = calcolaTotaliPsico(
        appuntamenti: appuntamenti,
        pagamenti: pagamenti,
        ricorrenze: ricorrenze,
        regolePrezzo: regole,
      );

      progresso(
        'Copia su Firestore: ${totaliSorgente.appuntamenti} appuntamenti, '
        '${totaliSorgente.pagamenti} pagamenti, '
        '${totaliSorgente.ricorrenze} ricorrenze, '
        '${totaliSorgente.regolePrezzo} regole prezzo…',
      );

      await _scriviDocumenti(
        PsicoCollezioni.appuntamenti,
        documentiAppuntamenti(appuntamenti, _createdAtPerId(righeAppuntamenti)),
      );
      await _scriviDocumenti(
        PsicoCollezioni.pagamenti,
        documentiPagamenti(pagamenti, _createdAtPerId(righePagamenti)),
      );
      await _scriviDocumenti(
        PsicoCollezioni.ricorrenze,
        documentiRicorrenze(ricorrenze, _createdAtPerId(righeRicorrenze)),
      );
      await _scriviDocumenti(
        PsicoCollezioni.regolePrezzo,
        documentiRegolePrezzo(regole, _createdAtPerId(righeRegole)),
      );

      progresso('Verifica della copia su Firestore…');
      final verifica = await _verifica(
        totaliSorgente: totaliSorgente,
        appuntamenti: appuntamenti,
        pagamenti: pagamenti,
        ricorrenze: ricorrenze,
        regole: regole,
      );

      if (!verifica.ok) {
        throw StateError(
          'La verifica della copia non è riuscita: '
          '${verifica.differenze.join('; ')}',
        );
      }

      await _meta.set({
        'stato': PsicoMigrazioneStato.completata,
        'totali': totaliSorgente.toMap(),
        'completata_il': FieldValue.serverTimestamp(),
        'sorgente': 'supabase',
      });

      progresso('Migrazione completata e verificata.');
      return PsicoMigrazioneEsito(eseguitaOra: true, totali: totaliSorgente);
    } catch (errore) {
      // Registra l'errore senza marcare la migrazione come completata:
      // Psico resta bloccato sulla schermata di migrazione con riprova.
      try {
        await _meta.set({
          'stato': PsicoMigrazioneStato.errore,
          'errore': errore.toString(),
          'ultimo_tentativo_il': FieldValue.serverTimestamp(),
        });
      } catch (_) {
        // Se anche la scrittura meta fallisce, l'errore originale
        // resta quello da mostrare.
      }
      rethrow;
    }
  }

  /// Reclama la migrazione per questo dispositivo, oppure aspetta che
  /// un altro dispositivo la completi.
  ///
  /// Restituisce l'esito "già fatta" se la migrazione risulta
  /// completata (da questo o da un altro dispositivo), oppure null se
  /// questo dispositivo ha reclamato l'esecuzione e deve procedere.
  /// Il reclamo è una transazione sul documento meta: due dispositivi
  /// che aprono Psico insieme non scrivono gli stessi documenti in
  /// parallelo, evitando che una copia vecchia sovrascriva modifiche
  /// fatte dopo il completamento sull'altro dispositivo.
  Future<PsicoMigrazioneEsito?> _attendiOReclamaMigrazione(
    void Function(String passo) progresso,
  ) async {
    final scadenzaAttesa = DateTime.now().add(const Duration(minutes: 3));

    while (true) {
      final esitoReclamo = await _firestore.runTransaction<String>((
        transazione,
      ) async {
        final snapshot = await transazione.get(_meta);
        final meta = snapshot.data();
        final stato = meta?['stato'] as String?;

        if (!serveMigrazionePsico(stato)) return 'completata';

        final inizio = meta?['inizio'];
        final inizioData = inizio is Timestamp ? inizio.toDate() : null;
        if (migrazioneInCorsoFresca(
          statoMeta: stato,
          inizio: inizioData,
          adesso: DateTime.now(),
        )) {
          return 'attendi';
        }

        transazione.set(_meta, {
          'stato': PsicoMigrazioneStato.inCorso,
          'inizio': FieldValue.serverTimestamp(),
        });
        return 'reclamata';
      });

      if (esitoReclamo == 'reclamata') return null;

      if (esitoReclamo == 'completata') {
        final meta = (await _meta.get()).data();
        return PsicoMigrazioneEsito(
          eseguitaOra: false,
          totali: _totaliDaMeta(meta),
        );
      }

      // Un altro dispositivo sta migrando: aspetta che finisca.
      if (DateTime.now().isAfter(scadenzaAttesa)) {
        throw StateError(
          'La migrazione risulta in corso su un altro dispositivo da '
          'troppo tempo. Riprova tra qualche minuto.',
        );
      }
      progresso('Migrazione in corso su un altro dispositivo, attendo…');
      await Future<void>.delayed(const Duration(seconds: 3));
    }
  }

  PsicoTotali _totaliDaMeta(Map<String, dynamic>? meta) {
    final totaliSalvati = meta?['totali'];
    if (totaliSalvati is Map) {
      return PsicoTotali.fromMap(
        totaliSalvati.map(
          (chiave, valore) => MapEntry(chiave.toString(), valore),
        ),
      );
    }
    return const PsicoTotali(
      appuntamenti: 0,
      pagamenti: 0,
      ricorrenze: 0,
      regolePrezzo: 0,
      totalePagamentiCentesimi: 0,
      totaleAppuntamentiCentesimi: 0,
    );
  }

  String _idStringa(Map<String, dynamic> riga) => riga['id'].toString();

  Map<String, String?> _createdAtPerId(List<Map<String, dynamic>> righe) {
    return {
      for (final riga in righe)
        _idStringa(riga): riga['created_at']?.toString(),
    };
  }

  Future<void> _scriviDocumenti(
    String collezione,
    PsicoDocumentiMigrazione documenti,
  ) async {
    final voci = documenti.entries.toList();
    const massimoPerBatch = 450;
    for (var inizio = 0; inizio < voci.length; inizio += massimoPerBatch) {
      final batch = _firestore.batch();
      final fine = inizio + massimoPerBatch > voci.length
          ? voci.length
          : inizio + massimoPerBatch;
      for (final voce in voci.sublist(inizio, fine)) {
        batch.set(_firestore.collection(collezione).doc(voce.key), voce.value);
      }
      await batch.commit();
    }
  }

  Future<PsicoVerifica> _verifica({
    required PsicoTotali totaliSorgente,
    required List<SyncAppointment> appuntamenti,
    required List<SyncPayment> pagamenti,
    required List<SyncRecurrence> ricorrenze,
    required List<SyncPriceRule> regole,
  }) async {
    final snapshotAppuntamenti = await _firestore
        .collection(PsicoCollezioni.appuntamenti)
        .get();
    final snapshotPagamenti = await _firestore
        .collection(PsicoCollezioni.pagamenti)
        .get();
    final snapshotRicorrenze = await _firestore
        .collection(PsicoCollezioni.ricorrenze)
        .get();
    final snapshotRegole = await _firestore
        .collection(PsicoCollezioni.regolePrezzo)
        .get();

    final totaliDestinazione = calcolaTotaliPsico(
      appuntamenti: snapshotAppuntamenti.docs
          .map((doc) => SyncAppointment.fromMap(doc.data(), doc.id))
          .toList(),
      pagamenti: snapshotPagamenti.docs
          .map((doc) => SyncPayment.fromMap(doc.data(), doc.id))
          .toList(),
      ricorrenze: snapshotRicorrenze.docs
          .map((doc) => SyncRecurrence.fromMap(doc.data(), doc.id))
          .toList(),
      regolePrezzo: snapshotRegole.docs
          .map((doc) => SyncPriceRule.fromMap(doc.data(), doc.id))
          .toList(),
    );

    return verificaMigrazionePsico(
      sorgente: totaliSorgente,
      destinazione: totaliDestinazione,
      idAppuntamentiSorgente: appuntamenti.map((a) => a.id).toSet(),
      idAppuntamentiDestinazione: snapshotAppuntamenti.docs
          .map((doc) => doc.id)
          .toSet(),
      idPagamentiSorgente: pagamenti.map((p) => p.id).toSet(),
      idPagamentiDestinazione: snapshotPagamenti.docs
          .map((doc) => doc.id)
          .toSet(),
      idRicorrenzeSorgente: ricorrenze.map((r) => r.id).toSet(),
      idRicorrenzeDestinazione: snapshotRicorrenze.docs
          .map((doc) => doc.id)
          .toSet(),
      idRegoleSorgente: regole.map((r) => r.id).toSet(),
      idRegoleDestinazione: snapshotRegole.docs.map((doc) => doc.id).toSet(),
    );
  }
}
