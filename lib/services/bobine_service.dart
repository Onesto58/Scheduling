import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/bobina.dart';

class BobineFirestoreService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final String collectionPath = 'bobine';

  Stream<List<Bobina>> getBobine() {
    return _firestore.collection(collectionPath).snapshots().map((snapshot) {
      final bobine = snapshot.docs
          .map((doc) => Bobina.fromMap(doc.data(), doc.id))
          .toList();
      // Ordine stabile e leggibile: marca, materiale, colore.
      bobine.sort((a, b) {
        final perMarca = a.marca.toLowerCase().compareTo(b.marca.toLowerCase());
        if (perMarca != 0) return perMarca;
        final perMateriale = a.materiale.compareTo(b.materiale);
        if (perMateriale != 0) return perMateriale;
        return a.coloreNome.toLowerCase().compareTo(b.coloreNome.toLowerCase());
      });
      return bobine;
    });
  }

  Future<void> saveBobina(Bobina bobina) async {
    if (bobina.id.isEmpty) {
      await _firestore.collection(collectionPath).add(bobina.toMap());
    } else {
      await _firestore
          .collection(collectionPath)
          .doc(bobina.id)
          .set(bobina.toMap());
    }
  }

  Future<void> deleteBobina(String id) async {
    await _firestore.collection(collectionPath).doc(id).delete();
  }

  /// Scala i grammi usati per una stampa dal peso rimanente.
  /// Se il filamento arriva a zero, la bobina viene segnata come finita.
  Future<void> registraUtilizzo(Bobina bobina, int grammiUsati) async {
    final nuovoPeso = (bobina.pesoRimanenteG - grammiUsati).clamp(
      0,
      bobina.pesoInizialeG,
    );
    await _firestore.collection(collectionPath).doc(bobina.id).update({
      'pesoRimanenteG': nuovoPeso,
      if (nuovoPeso == 0) 'stato': StatoBobina.finita.name,
    });
  }
}
