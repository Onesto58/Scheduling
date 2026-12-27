// Modulo Beauty: replica in Scheduling di Beauty Shelf Life.
//
// I profili (Luca, Lory, Fede) sono semplici elenchi interni: l'accesso
// all'app resta quello Firebase di Luca, come per gli altri moduli.
// I dati vivono su Firestore nelle collezioni `beauty_profili` e
// `beauty_prodotti`; le foto sono JPEG compresse in base64 dentro il
// documento del prodotto, così non dipendono da servizi esterni.

/// Un profilo Beauty (elenco di prodotti di una persona).
class ProfiloBeauty {
  /// Id del documento Firestore.
  final String id;
  final String nome;

  const ProfiloBeauty({required this.id, required this.nome});

  Map<String, dynamic> toMap() => {'nome': nome};

  factory ProfiloBeauty.fromMap(Map<String, dynamic> map, String docId) {
    return ProfiloBeauty(id: docId, nome: map['nome'] as String? ?? '');
  }
}

/// Stato di scadenza calcolato, come nella vecchia app:
/// scaduto sotto 0 giorni, pericolo sotto 30, attenzione sotto 90,
/// sicuro da 90 in su.
enum StatoScadenza { sicuro, attenzione, pericolo, scaduto }

/// Un cosmetico con la sua scadenza (PAO dall'apertura o data fissa).
class ProdottoBeauty {
  /// Id del documento Firestore (vuoto per un prodotto nuovo).
  final String id;

  /// Profilo a cui appartiene il prodotto (id del documento profilo).
  final String profiloId;

  final String nome;
  final String? marca;
  final String? categoria;

  /// Foto JPEG compressa in base64, oppure null se non c'è.
  final String? fotoBase64;

  /// Mesi di PAO (Period After Opening), se noti.
  final int? paoMesi;

  /// Data di apertura: se presente il prodotto è "Aperto", altrimenti "Nuovo".
  final DateTime? apertoIl;

  /// Se vero, la scadenza è [scadenzaFissaData] e il PAO viene ignorato.
  final bool scadenzaFissa;
  final DateTime? scadenzaFissaData;

  /// Consumato del tutto (ha senso per i prodotti scaduti).
  final bool finito;

  /// Percentuale rimasta 0-100, se indicata (prodotti scaduti non finiti).
  final int? quantitaRimasta;

  /// Non più utilizzato: nascosto dalla lista se non si mostrano i terminati.
  final bool nonPiuUtilizzato;

  final DateTime? creatoIl;

  const ProdottoBeauty({
    required this.id,
    required this.profiloId,
    required this.nome,
    this.marca,
    this.categoria,
    this.fotoBase64,
    this.paoMesi,
    this.apertoIl,
    this.scadenzaFissa = false,
    this.scadenzaFissaData,
    this.finito = false,
    this.quantitaRimasta,
    this.nonPiuUtilizzato = false,
    this.creatoIl,
  });

  bool get aperto => apertoIl != null;

  /// Scadenza calcolata: la data fissa ha priorità, altrimenti
  /// apertura + mesi di PAO. Null se non calcolabile (es. nuovo senza PAO
  /// e senza scadenza fissa).
  DateTime? get scadenzaCalcolata {
    if (scadenzaFissa && scadenzaFissaData != null) {
      return scadenzaFissaData;
    }
    if (apertoIl != null && paoMesi != null && paoMesi! > 0) {
      return aggiungiMesi(apertoIl!, paoMesi!);
    }
    return null;
  }

  /// Giorni interi che mancano alla scadenza rispetto a [adesso]
  /// (negativi se già scaduto), oppure null senza scadenza calcolata.
  int? giorniRimanenti(DateTime adesso) {
    final scadenza = scadenzaCalcolata;
    if (scadenza == null) return null;
    return scadenza.difference(adesso).inDays;
  }

  StatoScadenza? statoScadenza(DateTime adesso) {
    final giorni = giorniRimanenti(adesso);
    if (giorni == null) return null;
    if (giorni < 0) return StatoScadenza.scaduto;
    if (giorni < 30) return StatoScadenza.pericolo;
    if (giorni < 90) return StatoScadenza.attenzione;
    return StatoScadenza.sicuro;
  }

  Map<String, dynamic> toMap() {
    return {
      'profiloId': profiloId,
      'nome': nome,
      'marca': marca,
      'categoria': categoria,
      'fotoBase64': fotoBase64,
      'paoMesi': paoMesi,
      'apertoIl': apertoIl?.toIso8601String(),
      'scadenzaFissa': scadenzaFissa,
      'scadenzaFissaData': scadenzaFissaData?.toIso8601String(),
      'finito': finito,
      'quantitaRimasta': quantitaRimasta,
      'nonPiuUtilizzato': nonPiuUtilizzato,
      'creatoIl': (creatoIl ?? DateTime.now()).toIso8601String(),
    };
  }

  factory ProdottoBeauty.fromMap(Map<String, dynamic> map, String docId) {
    return ProdottoBeauty(
      id: docId,
      profiloId: map['profiloId']?.toString() ?? '',
      nome: map['nome'] as String? ?? '',
      marca: map['marca'] as String?,
      categoria: map['categoria'] as String?,
      fotoBase64: map['fotoBase64'] as String?,
      paoMesi: (map['paoMesi'] as num?)?.toInt(),
      apertoIl: _parseData(map['apertoIl']),
      scadenzaFissa: map['scadenzaFissa'] as bool? ?? false,
      scadenzaFissaData: _parseData(map['scadenzaFissaData']),
      finito: map['finito'] as bool? ?? false,
      quantitaRimasta: (map['quantitaRimasta'] as num?)?.toInt(),
      nonPiuUtilizzato: map['nonPiuUtilizzato'] as bool? ?? false,
      creatoIl: _parseData(map['creatoIl']),
    );
  }

  ProdottoBeauty copyWith({
    String? id,
    String? profiloId,
    String? nome,
    String? marca,
    String? categoria,
    String? fotoBase64,
    int? paoMesi,
    DateTime? apertoIl,
    bool? scadenzaFissa,
    DateTime? scadenzaFissaData,
    bool? finito,
    int? quantitaRimasta,
    bool? nonPiuUtilizzato,
    DateTime? creatoIl,
  }) {
    return ProdottoBeauty(
      id: id ?? this.id,
      profiloId: profiloId ?? this.profiloId,
      nome: nome ?? this.nome,
      marca: marca ?? this.marca,
      categoria: categoria ?? this.categoria,
      fotoBase64: fotoBase64 ?? this.fotoBase64,
      paoMesi: paoMesi ?? this.paoMesi,
      apertoIl: apertoIl ?? this.apertoIl,
      scadenzaFissa: scadenzaFissa ?? this.scadenzaFissa,
      scadenzaFissaData: scadenzaFissaData ?? this.scadenzaFissaData,
      finito: finito ?? this.finito,
      quantitaRimasta: quantitaRimasta ?? this.quantitaRimasta,
      nonPiuUtilizzato: nonPiuUtilizzato ?? this.nonPiuUtilizzato,
      creatoIl: creatoIl ?? this.creatoIl,
    );
  }

  static DateTime? _parseData(dynamic value) {
    if (value is String && value.isNotEmpty) return DateTime.tryParse(value);
    return null;
  }
}

/// Aggiunge [mesi] a [data] come faceva la vecchia app (addMonths):
/// se il giorno non esiste nel mese di arrivo si ferma all'ultimo giorno
/// (31 gennaio + 1 mese = 28/29 febbraio).
DateTime aggiungiMesi(DateTime data, int mesi) {
  final totaleMesi = data.year * 12 + (data.month - 1) + mesi;
  final anno = totaleMesi ~/ 12;
  final mese = totaleMesi % 12 + 1;
  final ultimoGiorno = DateTime(anno, mese + 1, 0).day;
  final giorno = data.day > ultimoGiorno ? ultimoGiorno : data.day;
  return DateTime(
    anno,
    mese,
    giorno,
    data.hour,
    data.minute,
    data.second,
    data.millisecond,
    data.microsecond,
  );
}

/// Ordina per scadenza crescente: prima gli scaduti da più tempo, poi chi
/// scade prima; i prodotti senza scadenza calcolata vanno in fondo.
/// A parità resta l'ordine di partenza (creazione più recente prima,
/// come la query della vecchia app).
List<ProdottoBeauty> ordinaPerScadenza(
  List<ProdottoBeauty> prodotti,
  DateTime adesso,
) {
  final ordinati = [...prodotti];
  ordinati.sort((a, b) {
    final scadenzaA = a.scadenzaCalcolata;
    final scadenzaB = b.scadenzaCalcolata;
    if (scadenzaA == null && scadenzaB == null) return 0;
    if (scadenzaA == null) return 1;
    if (scadenzaB == null) return -1;
    final giorniA = a.giorniRimanenti(adesso) ?? 0;
    final giorniB = b.giorniRimanenti(adesso) ?? 0;
    return giorniA.compareTo(giorniB);
  });
  return ordinati;
}

/// Marche e categorie presenti nei prodotti del profilo, in ordine
/// alfabetico: i filtri nascono dai dati, come nella vecchia app.
({List<String> marche, List<String> categorie}) marcheECategorie(
  List<ProdottoBeauty> prodotti,
) {
  final marche = <String>{};
  final categorie = <String>{};
  for (final prodotto in prodotti) {
    if (prodotto.marca != null && prodotto.marca!.isNotEmpty) {
      marche.add(prodotto.marca!);
    }
    if (prodotto.categoria != null && prodotto.categoria!.isNotEmpty) {
      categorie.add(prodotto.categoria!);
    }
  }
  return (
    marche: marche.toList()..sort(),
    categorie: categorie.toList()..sort(),
  );
}

/// Filtri della lista: ricerca solo sul nome, marca, categoria e
/// visibilità dei prodotti non più utilizzati ("Mostra prodotti
/// terminati" nella vecchia app nascondeva proprio questi).
List<ProdottoBeauty> filtraProdotti(
  List<ProdottoBeauty> prodotti, {
  String ricerca = '',
  String? marca,
  String? categoria,
  bool mostraTerminati = false,
}) {
  final termine = ricerca.toLowerCase();
  return prodotti.where((prodotto) {
    if (marca != null && prodotto.marca != marca) return false;
    if (categoria != null && prodotto.categoria != categoria) return false;
    if (!prodotto.nome.toLowerCase().contains(termine)) return false;
    if (!mostraTerminati && prodotto.nonPiuUtilizzato) return false;
    return true;
  }).toList();
}

/// Numeri della dashboard: contano TUTTI i prodotti del profilo, anche
/// quelli finiti o non più utilizzati nascosti dalla lista.
class StatisticheBeauty {
  final int totale;
  final int aperti;
  final int nuovi;
  final int scaduti;

  /// Prodotti che scadono entro 7 giorni (da oggi a +7, non scaduti),
  /// in ordine di scadenza: alimentano il banner di avviso.
  final List<ProdottoBeauty> inScadenzaEntro7Giorni;

  const StatisticheBeauty({
    required this.totale,
    required this.aperti,
    required this.nuovi,
    required this.scaduti,
    required this.inScadenzaEntro7Giorni,
  });
}

StatisticheBeauty statisticheBeauty(
  List<ProdottoBeauty> prodotti,
  DateTime adesso,
) {
  final inScadenza = prodotti.where((prodotto) {
    final giorni = prodotto.giorniRimanenti(adesso);
    return giorni != null &&
        giorni >= 0 &&
        giorni <= 7 &&
        prodotto.statoScadenza(adesso) != StatoScadenza.scaduto;
  }).toList();
  return StatisticheBeauty(
    totale: prodotti.length,
    aperti: prodotti.where((p) => p.aperto).length,
    nuovi: prodotti.where((p) => !p.aperto).length,
    scaduti: prodotti
        .where((p) => p.statoScadenza(adesso) == StatoScadenza.scaduto)
        .length,
    inScadenzaEntro7Giorni: ordinaPerScadenza(inScadenza, adesso),
  );
}
