import 'package:flutter/material.dart';

/// Stato di una bobina di filamento.
enum StatoBobina {
  nuova('Nuova'),
  aperta('Aperta'),
  montata('Montata sulla stampante'),
  finita('Finita');

  const StatoBobina(this.label);

  final String label;

  static StatoBobina fromString(String? value) {
    return StatoBobina.values.firstWhere(
      (stato) => stato.name == value,
      orElse: () => StatoBobina.nuova,
    );
  }
}

/// Una bobina di filamento per la stampa 3D.
class Bobina {
  final String id;

  /// Marca del filamento (es. Bambu Lab, eSUN, SUNLU...).
  /// Serve a distinguere bobine dello stesso materiale e colore.
  final String marca;

  /// Materiale (PLA, PETG, TPU...).
  final String materiale;

  /// Nome del colore così come lo chiama il produttore.
  final String coloreNome;

  /// Colore usato per il pallino nella lista.
  final int colorValue;

  /// Diametro del filamento in mm (di solito 1.75).
  final double diametroMm;

  /// Peso netto iniziale della bobina in grammi.
  final int pesoInizialeG;

  /// Peso stimato ancora disponibile in grammi.
  final int pesoRimanenteG;

  final StatoBobina stato;

  /// Dove si trova la bobina (scatola, essiccatore, scaffale...).
  final String posizione;

  /// Temperature consigliate, se note.
  final int? tempUgello;
  final int? tempLetto;

  final DateTime? dataAcquisto;
  final double? prezzoEuro;
  final String note;
  final DateTime? createdAt;

  const Bobina({
    required this.id,
    required this.marca,
    required this.materiale,
    required this.coloreNome,
    required this.colorValue,
    this.diametroMm = 1.75,
    this.pesoInizialeG = 1000,
    this.pesoRimanenteG = 1000,
    this.stato = StatoBobina.nuova,
    this.posizione = '',
    this.tempUgello,
    this.tempLetto,
    this.dataAcquisto,
    this.prezzoEuro,
    this.note = '',
    this.createdAt,
  });

  Color get colore => Color(colorValue);

  /// Frazione di filamento rimasta, tra 0 e 1.
  double get frazioneRimanente {
    if (pesoInizialeG <= 0) return 0;
    return (pesoRimanenteG / pesoInizialeG).clamp(0.0, 1.0);
  }

  /// Vero quando la bobina sta per finire (200 g o meno).
  bool get inEsaurimento =>
      stato != StatoBobina.finita && pesoRimanenteG <= 200;

  /// Titolo usato nelle liste: marca e materiale distinguono la bobina.
  String get titolo => '$marca $materiale';

  Map<String, dynamic> toMap() {
    return {
      'marca': marca,
      'materiale': materiale,
      'coloreNome': coloreNome,
      'colorValue': colorValue,
      'diametroMm': diametroMm,
      'pesoInizialeG': pesoInizialeG,
      'pesoRimanenteG': pesoRimanenteG,
      'stato': stato.name,
      'posizione': posizione,
      'tempUgello': tempUgello,
      'tempLetto': tempLetto,
      'dataAcquisto': dataAcquisto?.toIso8601String(),
      'prezzoEuro': prezzoEuro,
      'note': note,
      'createdAt': (createdAt ?? DateTime.now()).toIso8601String(),
    };
  }

  factory Bobina.fromMap(Map<String, dynamic> map, String docId) {
    return Bobina(
      id: docId,
      marca: map['marca'] as String? ?? '',
      materiale: map['materiale'] as String? ?? 'PLA',
      coloreNome: map['coloreNome'] as String? ?? '',
      colorValue:
          (map['colorValue'] as num?)?.toInt() ??
          Bobina.paletteColori.first.color.toARGB32(),
      diametroMm: (map['diametroMm'] as num?)?.toDouble() ?? 1.75,
      pesoInizialeG: (map['pesoInizialeG'] as num?)?.toInt() ?? 1000,
      pesoRimanenteG: (map['pesoRimanenteG'] as num?)?.toInt() ?? 1000,
      stato: StatoBobina.fromString(map['stato'] as String?),
      posizione: map['posizione'] as String? ?? '',
      tempUgello: (map['tempUgello'] as num?)?.toInt(),
      tempLetto: (map['tempLetto'] as num?)?.toInt(),
      dataAcquisto: _parseDate(map['dataAcquisto']),
      prezzoEuro: (map['prezzoEuro'] as num?)?.toDouble(),
      note: map['note'] as String? ?? '',
      createdAt: _parseDate(map['createdAt']),
    );
  }

  static DateTime? _parseDate(dynamic value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  Bobina copyWith({
    String? id,
    String? marca,
    String? materiale,
    String? coloreNome,
    int? colorValue,
    double? diametroMm,
    int? pesoInizialeG,
    int? pesoRimanenteG,
    StatoBobina? stato,
    String? posizione,
    int? tempUgello,
    int? tempLetto,
    DateTime? dataAcquisto,
    double? prezzoEuro,
    String? note,
    DateTime? createdAt,
  }) {
    return Bobina(
      id: id ?? this.id,
      marca: marca ?? this.marca,
      materiale: materiale ?? this.materiale,
      coloreNome: coloreNome ?? this.coloreNome,
      colorValue: colorValue ?? this.colorValue,
      diametroMm: diametroMm ?? this.diametroMm,
      pesoInizialeG: pesoInizialeG ?? this.pesoInizialeG,
      pesoRimanenteG: pesoRimanenteG ?? this.pesoRimanenteG,
      stato: stato ?? this.stato,
      posizione: posizione ?? this.posizione,
      tempUgello: tempUgello ?? this.tempUgello,
      tempLetto: tempLetto ?? this.tempLetto,
      dataAcquisto: dataAcquisto ?? this.dataAcquisto,
      prezzoEuro: prezzoEuro ?? this.prezzoEuro,
      note: note ?? this.note,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  static const List<String> materiali = [
    'PLA',
    'PLA+',
    'PETG',
    'TPU',
    'ABS',
    'ASA',
    'PA (Nylon)',
    'PC',
    'HIPS',
    'PVA',
    'Altro',
  ];

  static const List<({String nome, Color color})> paletteColori = [
    (nome: 'Nero', color: Color(0xFF1F2937)),
    (nome: 'Bianco', color: Color(0xFFF8FAFC)),
    (nome: 'Grigio', color: Color(0xFF9CA3AF)),
    (nome: 'Rosso', color: Color(0xFFEF4444)),
    (nome: 'Arancione', color: Color(0xFFF97316)),
    (nome: 'Giallo', color: Color(0xFFEAB308)),
    (nome: 'Verde', color: Color(0xFF22C55E)),
    (nome: 'Blu', color: Color(0xFF3B82F6)),
    (nome: 'Viola', color: Color(0xFF8B5CF6)),
    (nome: 'Rosa', color: Color(0xFFEC4899)),
    (nome: 'Marrone', color: Color(0xFF92400E)),
    (nome: 'Naturale', color: Color(0xFFE7E5E4)),
    (nome: 'Oro', color: Color(0xFFD4AF37)),
    (nome: 'Argento', color: Color(0xFFC0C0C0)),
  ];
}
