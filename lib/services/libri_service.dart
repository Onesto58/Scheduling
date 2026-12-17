import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/libro.dart';

class LibriFirestoreService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final String collectionPath = 'libri';

  Stream<List<Libro>> getLibri() {
    return _firestore.collection(collectionPath).snapshots().map((snapshot) {
      final libri = snapshot.docs
          .map((doc) => Libro.fromMap(doc.data(), doc.id))
          .toList();
      // Dall'ultimo letto al meno recente.
      libri.sort((a, b) {
        final dataA =
            a.ultimoAccesso ??
            a.createdAt ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final dataB =
            b.ultimoAccesso ??
            b.createdAt ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return dataB.compareTo(dataA);
      });
      return libri;
    });
  }

  /// Salva un libro (id = impronta del file) e restituisce il suo id.
  Future<String> salvaLibro(Libro libro) async {
    final ora = DateTime.now();
    final daSalvare = libro.copyWith(
      createdAt: libro.createdAt ?? ora,
      updatedAt: ora,
      ultimoAccesso: ora,
    );
    await _firestore
        .collection(collectionPath)
        .doc(libro.id)
        .set(daSalvare.toMap());
    return libro.id;
  }

  /// Aggiorna la posizione di lettura (parola e pagina PDF/fumetto).
  Future<void> aggiornaProgresso(
    String id, {
    required int posizioneParola,
    required int paginaCorrente,
  }) async {
    final ora = DateTime.now().toIso8601String();
    await _firestore.collection(collectionPath).doc(id).update({
      'posizioneParola': posizioneParola,
      'paginaCorrente': paginaCorrente,
      'updatedAt': ora,
      'ultimoAccesso': ora,
    });
  }

  Future<void> aggiornaSegnalibri(
    String id,
    List<SegnalibroLibro> segnalibri,
  ) async {
    await _firestore.collection(collectionPath).doc(id).update({
      'segnalibri': segnalibri.map((s) => s.toMap()).toList(),
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  Future<void> eliminaLibro(String id) async {
    await _firestore.collection(collectionPath).doc(id).delete();
  }
}
