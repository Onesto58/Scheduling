import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import '../models/prodotto_beauty.dart';

/// Dati del modulo Beauty su Firestore.
///
/// Collezioni `beauty_profili` e `beauty_prodotti`, coperte dalle stesse
/// regole degli altri moduli: legge e scrive solo l'account Firebase di
/// Luca. Nessun collegamento con la vecchia app o con Supabase: i dati
/// esistenti arrivano una tantum dal file di importazione.
class BeautyFirestoreService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _profili =>
      _firestore.collection('beauty_profili');

  CollectionReference<Map<String, dynamic>> get _prodotti =>
      _firestore.collection('beauty_prodotti');

  Stream<List<ProfiloBeauty>> getProfili() {
    return _profili.snapshots().map((snapshot) {
      final profili = snapshot.docs
          .map((doc) => ProfiloBeauty.fromMap(doc.data(), doc.id))
          .toList();
      // Ordine stabile: id numerico crescente per i profili importati
      // (Luca, Lory, Fede), poi nome.
      profili.sort((a, b) {
        final idA = int.tryParse(a.id);
        final idB = int.tryParse(b.id);
        if (idA != null && idB != null) return idA.compareTo(idB);
        return a.nome.compareTo(b.nome);
      });
      return profili;
    });
  }

  /// Tutti i prodotti, dai più recenti: l'ordinamento per scadenza e il
  /// filtro per profilo avvengono nella schermata, come nella vecchia app.
  Stream<List<ProdottoBeauty>> getProdotti() {
    return _prodotti.snapshots().map((snapshot) {
      final prodotti = snapshot.docs
          .map((doc) => ProdottoBeauty.fromMap(doc.data(), doc.id))
          .toList();
      prodotti.sort((a, b) {
        final creatoA = a.creatoIl ?? DateTime.fromMillisecondsSinceEpoch(0);
        final creatoB = b.creatoIl ?? DateTime.fromMillisecondsSinceEpoch(0);
        return creatoB.compareTo(creatoA);
      });
      return prodotti;
    });
  }

  Future<void> salvaProdotto(ProdottoBeauty prodotto) async {
    if (prodotto.id.isEmpty) {
      await _prodotti.add(prodotto.toMap());
    } else {
      await _prodotti.doc(prodotto.id).set(prodotto.toMap());
    }
  }

  Future<void> eliminaProdotto(String id) async {
    await _prodotti.doc(id).delete();
  }

  /// Crea i tre profili vuoti per partire da zero senza importazione.
  Future<void> creaProfiliVuoti() async {
    final batch = _firestore.batch();
    const nomi = ['Luca', 'Lory', 'Fede'];
    for (var i = 0; i < nomi.length; i++) {
      batch.set(_profili.doc('${i + 1}'), {'nome': nomi[i]});
    }
    await batch.commit();
  }

  /// Importazione una tantum dal file preparato dalla vecchia app.
  ///
  /// Scrive profili e prodotti con gli id originali: rieseguirla non
  /// duplica nulla. Alla fine rilegge i conteggi per profilo da
  /// Firestore e li confronta con quelli attesi dal file.
  Future<Map<String, int>> importa(ImportBeauty dati) async {
    final batch = _firestore.batch();
    for (final profilo in dati.profili) {
      batch.set(_profili.doc(profilo.id), profilo.toMap());
    }
    for (final prodotto in dati.prodotti) {
      batch.set(_prodotti.doc(prodotto.id), prodotto.toMap());
    }
    await batch.commit();

    final snapshot = await _prodotti.get();
    final nomi = {for (final profilo in dati.profili) profilo.id: profilo.nome};
    final conteggi = <String, int>{
      for (final profilo in dati.profili) profilo.nome: 0,
    };
    for (final doc in snapshot.docs) {
      final profiloId = doc.data()['profiloId']?.toString() ?? '';
      final nome = nomi[profiloId];
      if (nome != null) conteggi[nome] = (conteggi[nome] ?? 0) + 1;
    }
    final attesi = dati.conteggiPerProfilo;
    for (final nome in attesi.keys) {
      if (conteggi[nome] != attesi[nome]) {
        throw StateError(
          'Importazione non verificata per $nome: attesi '
          '${attesi[nome]} prodotti, trovati ${conteggi[nome]}.',
        );
      }
    }
    return conteggi;
  }

  /// Scarica una foto da URL e la restituisce compressa in base64,
  /// così anche le foto da link vivono dentro Firestore.
  Future<String> fotoDaUrl(String url) async {
    final risposta = await http
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 30));
    if (risposta.statusCode != 200) {
      throw StateError(
        'Download foto fallito (codice ${risposta.statusCode}).',
      );
    }
    return comprimiFoto(risposta.bodyBytes);
  }
}

/// Riduce una foto a JPEG (lato lungo al massimo 800 px) in base64,
/// da salvare nel documento Firestore restando ben sotto il limite
/// di 1 MB per documento. Lancia [FormatException] se i byte non
/// sono un'immagine leggibile.
String comprimiFoto(Uint8List bytes) {
  final immagine = img.decodeImage(bytes);
  if (immagine == null) {
    throw const FormatException('Il file scelto non è un\'immagine valida.');
  }
  // Raddrizza le foto scattate con il telefono secondo l'orientamento EXIF.
  final dritta = img.bakeOrientation(immagine);
  const tentativi = [(800, 80), (640, 75), (480, 70), (360, 65)];
  var jpeg = <int>[];
  for (final (latoMassimo, qualita) in tentativi) {
    var ridotta = dritta;
    if (dritta.width > latoMassimo || dritta.height > latoMassimo) {
      ridotta = dritta.width >= dritta.height
          ? img.copyResize(dritta, width: latoMassimo)
          : img.copyResize(dritta, height: latoMassimo);
    }
    jpeg = img.encodeJpg(ridotta, quality: qualita);
    if (jpeg.length <= 180000) break;
  }
  return base64Encode(jpeg);
}
