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
      'stato': StatoTrascrizione.completata.name,
      'modelloUsato': modelloUsato,
      'lingua': lingua,
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  Future<void> deleteTrascrizione(String id) async {
    await _firestore.collection(collectionPath).doc(id).delete();
  }
}
