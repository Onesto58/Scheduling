import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/trascrizione.dart';

class TrascrizioniFirestoreService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final String collectionPath = 'trascrizioni';

  Stream<List<Trascrizione>> getTrascrizioni() {
    return _firestore.collection(collectionPath).snapshots().map((snapshot) {
      final trascrizioni = snapshot.docs
          .map((doc) => Trascrizione.fromMap(doc.data(), doc.id))
          .toList();
      // Dalla più recente alla più vecchia.
      trascrizioni.sort((a, b) {
        final dataA = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final dataB = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return dataB.compareTo(dataA);
      });
      return trascrizioni;
    });
  }

  /// Salva una trascrizione e restituisce il suo id.
  Future<String> saveTrascrizione(Trascrizione trascrizione) async {
    final daSalvare = trascrizione.copyWith(updatedAt: DateTime.now());
    if (trascrizione.id.isEmpty) {
      final riferimento = await _firestore
          .collection(collectionPath)
          .add(daSalvare.toMap());
      return riferimento.id;
    }
    await _firestore
        .collection(collectionPath)
        .doc(trascrizione.id)
        .set(daSalvare.toMap());
    return trascrizione.id;
  }

  /// Aggiorna solo il testo (salvataggio automatico durante la correzione).
  Future<void> aggiornaTesto(String id, String testo) async {
    await _firestore.collection(collectionPath).doc(id).update({
      'testo': testo,
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  Future<void> aggiornaStato(
    String id,
    StatoTrascrizione stato, {
    String? modelloUsato,
    String? lingua,
  }) async {
    await _firestore.collection(collectionPath).doc(id).update({
      'stato': stato.name,
      'modelloUsato': ?modelloUsato,
      'lingua': ?lingua,
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  /// Salva il risultato di una trascrizione automatica.
  /// La nuova trascrizione azzera la correzione di sincronia; i nomi
  /// delle persone restano quelli già impostati.
  Future<void> salvaRisultato({
    required String id,
    required String testo,
    required List<SegmentoTrascrizione> segmenti,
    required String modelloUsato,
    required String lingua,
  }) async {
    await _firestore.collection(collectionPath).doc(id).update({
      'testo': testo,
      'segmenti': segmenti.map((s) => s.toMap()).toList(),
      'offsetMs': 0,
      'stato': StatoTrascrizione.completata.name,
      'modelloUsato': modelloUsato,
      'lingua': lingua,
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  /// Salva i blocchi modificati a mano (testi, assegnazioni alle persone,
  /// divisioni e unioni) insieme al testo completo ricomposto.
  Future<void> aggiornaSegmenti(
    String id,
    List<SegmentoTrascrizione> segmenti,
    String testo,
  ) async {
    await _firestore.collection(collectionPath).doc(id).update({
      'segmenti': segmenti.map((s) => s.toMap()).toList(),
      'testo': testo,
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  /// Salva i nomi delle due persone e il testo completo ricomposto.
  Future<void> aggiornaParlanti(
    String id,
    List<String> nomiParlanti,
    String testo,
  ) async {
    await _firestore.collection(collectionPath).doc(id).update({
      'nomiParlanti': nomiParlanti,
      'testo': testo,
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  /// Salva la correzione di sincronia dei blocchi.
  Future<void> aggiornaOffset(String id, int offsetMs) async {
    await _firestore.collection(collectionPath).doc(id).update({
      'offsetMs': offsetMs,
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  Future<void> deleteTrascrizione(String id) async {
    await _firestore.collection(collectionPath).doc(id).delete();
  }
}
