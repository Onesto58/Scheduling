import 'routine.dart';

/// Un singolo intervallo da seguire: un nome e una durata.
class IntervalloConfig {
  final String id;
  final String nome;
  final int durataSecondi;

  const IntervalloConfig({
    required this.id,
    required this.nome,
    required this.durataSecondi,
  });

  Duration get durata => Duration(seconds: durataSecondi);

  IntervalloConfig copyWith({String? id, String? nome, int? durataSecondi}) {
    return IntervalloConfig(
      id: id ?? this.id,
      nome: nome ?? this.nome,
      durataSecondi: durataSecondi ?? this.durataSecondi,
    );
  }

  Map<String, dynamic> toMap() {
    return {'id': id, 'nome': nome, 'durataSecondi': durataSecondi};
  }

  factory IntervalloConfig.fromMap(Map<String, dynamic> map) {
    return IntervalloConfig(
      id: map['id'] as String? ?? '',
      nome: map['nome'] as String? ?? '',
      durataSecondi: (map['durataSecondi'] as num?)?.toInt() ?? 0,
    );
  }
}

enum FaseSessione { inAttesa, inCorso, inPausa, completata }

/// Fotografia dello stato di una sessione in un preciso istante.
class StatoSessione {
  final FaseSessione fase;

  /// Indice dell'intervallo corrente (0-based). In attesa è 0,
  /// a sessione completata è l'ultimo indice.
  final int indiceCorrente;
  final IntervalloConfig? corrente;
  final IntervalloConfig? prossimo;

  /// Tempo rimanente nell'intervallo corrente. In attesa è il tempo
  /// che manca all'inizio del primo intervallo.
  final Duration rimanenteCorrente;
  final Duration trascorsoCorrente;
  final Duration rimanenteTotale;

  const StatoSessione({
    required this.fase,
    required this.indiceCorrente,
    required this.corrente,
    required this.prossimo,
    required this.rimanenteCorrente,
    required this.trascorsoCorrente,
    required this.rimanenteTotale,
  });

  double get frazioneCorrente {
    final totale = corrente?.durata ?? Duration.zero;
    if (totale == Duration.zero) return 0;
    final f = trascorsoCorrente.inMilliseconds / totale.inMilliseconds;
    return f.clamp(0.0, 1.0).toDouble();
  }
}

/// Una sessione di intervalli da seguire a schermo intero.
///
/// Lo stato è sempre ricalcolato dall'orologio (inizio + pause), così la
/// sessione resta corretta anche se l'app viene chiusa e riaperta o il
/// telefono resta bloccato: non dipende da un timer in memoria.
class SessioneIntervalli {
  final String titolo;
  final List<IntervalloConfig> intervalli;

  /// Istante in cui inizia (o è iniziato) il primo intervallo.
  final DateTime inizio;

  /// Pause già concluse, sommate.
  final Duration pausaAccumulata;

  /// Se non è null, la sessione è in pausa da questo istante.
  final DateTime? pausaIniziata;

  final bool notificheAttive;
  final bool vibrazioneAttiva;
  final bool schermoSempreAcceso;
  final bool liveActivityAttiva;

  const SessioneIntervalli({
    required this.titolo,
    required this.intervalli,
    required this.inizio,
    this.pausaAccumulata = Duration.zero,
    this.pausaIniziata,
    this.notificheAttive = true,
    this.vibrazioneAttiva = true,
    this.schermoSempreAcceso = true,
    this.liveActivityAttiva = true,
  });

  bool get inPausa => pausaIniziata != null;

  Duration get durataTotale =>
      intervalli.fold(Duration.zero, (somma, i) => somma + i.durata);

  /// Tempo "utile" trascorso dall'inizio, pause escluse.
  Duration trascorsoUtile(DateTime adesso) {
    var trascorso = adesso.difference(inizio) - pausaAccumulata;
    final pausa = pausaIniziata;
    if (pausa != null) {
      trascorso -= adesso.difference(pausa);
    }
    return trascorso;
  }

  StatoSessione statoA(DateTime adesso) {
    if (intervalli.isEmpty) {
      return const StatoSessione(
        fase: FaseSessione.completata,
        indiceCorrente: 0,
        corrente: null,
        prossimo: null,
        rimanenteCorrente: Duration.zero,
        trascorsoCorrente: Duration.zero,
        rimanenteTotale: Duration.zero,
      );
    }

    final trascorso = trascorsoUtile(adesso);

    if (trascorso < Duration.zero) {
      return StatoSessione(
        fase: FaseSessione.inAttesa,
        indiceCorrente: 0,
        corrente: null,
        prossimo: intervalli.first,
        rimanenteCorrente: -trascorso,
        trascorsoCorrente: Duration.zero,
        rimanenteTotale: durataTotale - trascorso,
      );
    }

    var inizioIntervallo = Duration.zero;
    for (var i = 0; i < intervalli.length; i++) {
      final intervallo = intervalli[i];
      final fineIntervallo = inizioIntervallo + intervallo.durata;
      if (trascorso < fineIntervallo) {
        return StatoSessione(
          fase: inPausa ? FaseSessione.inPausa : FaseSessione.inCorso,
          indiceCorrente: i,
          corrente: intervallo,
          prossimo: i + 1 < intervalli.length ? intervalli[i + 1] : null,
          rimanenteCorrente: fineIntervallo - trascorso,
          trascorsoCorrente: trascorso - inizioIntervallo,
          rimanenteTotale: durataTotale - trascorso,
        );
      }
      inizioIntervallo = fineIntervallo;
    }

    return StatoSessione(
      fase: FaseSessione.completata,
      indiceCorrente: intervalli.length - 1,
      corrente: null,
      prossimo: null,
      rimanenteCorrente: Duration.zero,
      trascorsoCorrente: intervalli.last.durata,
      rimanenteTotale: Duration.zero,
    );
  }

  /// Istanti di inizio di ogni intervallo, pause concluse incluse.
  /// Se la sessione è in pausa gli istanti futuri non sono noti:
  /// in quel caso le notifiche vanno annullate e riprogrammate
  /// alla ripresa.
  List<DateTime> orariInizio() {
    final orari = <DateTime>[];
    var cursore = inizio.add(pausaAccumulata);
    for (final intervallo in intervalli) {
      orari.add(cursore);
      cursore = cursore.add(intervallo.durata);
    }
    return orari;
  }

  DateTime get finePrevista => inizio.add(pausaAccumulata).add(durataTotale);

  SessioneIntervalli mettiInPausa(DateTime adesso) {
    if (inPausa) return this;
    return copyWith(pausaIniziata: adesso);
  }

  SessioneIntervalli riprendi(DateTime adesso) {
    final pausa = pausaIniziata;
    if (pausa == null) return this;
    return SessioneIntervalli(
      titolo: titolo,
      intervalli: intervalli,
      inizio: inizio,
      pausaAccumulata: pausaAccumulata + adesso.difference(pausa),
      pausaIniziata: null,
      notificheAttive: notificheAttive,
      vibrazioneAttiva: vibrazioneAttiva,
      schermoSempreAcceso: schermoSempreAcceso,
      liveActivityAttiva: liveActivityAttiva,
    );
  }

  /// Termina subito l'intervallo corrente e passa al successivo.
  SessioneIntervalli saltaAlProssimo(DateTime adesso) {
    final stato = statoA(adesso);
    if (stato.fase == FaseSessione.completata ||
        stato.fase == FaseSessione.inAttesa) {
      return this;
    }
    // Riprende prima (se in pausa) e sposta l'inizio indietro del
    // tempo rimanente: l'intervallo corrente risulta concluso ora.
    final ripresa = riprendi(adesso);
    return ripresa.copyWith(
      inizio: ripresa.inizio.subtract(stato.rimanenteCorrente),
    );
  }

  SessioneIntervalli copyWith({
    String? titolo,
    List<IntervalloConfig>? intervalli,
    DateTime? inizio,
    Duration? pausaAccumulata,
    DateTime? pausaIniziata,
    bool? notificheAttive,
    bool? vibrazioneAttiva,
    bool? schermoSempreAcceso,
    bool? liveActivityAttiva,
  }) {
    return SessioneIntervalli(
      titolo: titolo ?? this.titolo,
      intervalli: intervalli ?? this.intervalli,
      inizio: inizio ?? this.inizio,
      pausaAccumulata: pausaAccumulata ?? this.pausaAccumulata,
      pausaIniziata: pausaIniziata ?? this.pausaIniziata,
      notificheAttive: notificheAttive ?? this.notificheAttive,
      vibrazioneAttiva: vibrazioneAttiva ?? this.vibrazioneAttiva,
      schermoSempreAcceso: schermoSempreAcceso ?? this.schermoSempreAcceso,
      liveActivityAttiva: liveActivityAttiva ?? this.liveActivityAttiva,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'titolo': titolo,
      'intervalli': intervalli.map((i) => i.toMap()).toList(),
      'inizio': inizio.toIso8601String(),
      'pausaAccumulataSecondi': pausaAccumulata.inSeconds,
      'pausaIniziata': pausaIniziata?.toIso8601String(),
      'notificheAttive': notificheAttive,
      'vibrazioneAttiva': vibrazioneAttiva,
      'schermoSempreAcceso': schermoSempreAcceso,
      'liveActivityAttiva': liveActivityAttiva,
    };
  }

  factory SessioneIntervalli.fromMap(Map<String, dynamic> map) {
    final pausaIniziataRaw = map['pausaIniziata'] as String?;
    return SessioneIntervalli(
      titolo: map['titolo'] as String? ?? 'Sessione',
      intervalli: (map['intervalli'] as List? ?? [])
          .map(
            (e) =>
                IntervalloConfig.fromMap(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
      inizio:
          DateTime.tryParse(map['inizio'] as String? ?? '') ?? DateTime.now(),
      pausaAccumulata: Duration(
        seconds: (map['pausaAccumulataSecondi'] as num?)?.toInt() ?? 0,
      ),
      pausaIniziata: pausaIniziataRaw == null
          ? null
          : DateTime.tryParse(pausaIniziataRaw),
      notificheAttive: map['notificheAttive'] as bool? ?? true,
      vibrazioneAttiva: map['vibrazioneAttiva'] as bool? ?? true,
      schermoSempreAcceso: map['schermoSempreAcceso'] as bool? ?? true,
      liveActivityAttiva: map['liveActivityAttiva'] as bool? ?? true,
    );
  }
}

/// Costruisce una sessione dagli intervalli previsti di una routine.
///
/// Se la routine di oggi è già finita, la sessione viene spostata al
/// giorno successivo; se siamo già dentro la routine, la sessione
/// parte dal suo inizio previsto, così si entra nell'intervallo
/// corrente con il tempo rimanente corretto.
SessioneIntervalli sessioneDaRoutine(
  Routine routine, {
  required bool preparazioneSonno,
  required DateTime adesso,
  bool notificheAttive = true,
  bool vibrazioneAttiva = true,
  bool schermoSempreAcceso = true,
  bool liveActivityAttiva = true,
}) {
  final schedule = preparazioneSonno
      ? routine.getBedtimeSchedule()
      : routine.getSchedule();

  final intervalli = <IntervalloConfig>[];
  for (var i = 0; i < schedule.length; i++) {
    final task = schedule[i]['task'];
    final durata = task.duration as Duration;
    if (durata <= Duration.zero) continue;
    final nome = (task.title as String).trim();
    intervalli.add(
      IntervalloConfig(
        id: 'routine_${routine.id}_$i',
        nome: nome.isEmpty ? 'Intervallo ${i + 1}' : nome,
        durataSecondi: durata.inSeconds,
      ),
    );
  }

  var inizio = schedule.isNotEmpty
      ? schedule.first['startTime'] as DateTime
      : adesso;
  final fine = schedule.isNotEmpty
      ? schedule.last['endTime'] as DateTime
      : adesso;

  // Occorrenza successiva: sposta di un giorno finché la fine è futura.
  var fineSpostata = fine;
  while (!fineSpostata.isAfter(adesso)) {
    inizio = inizio.add(const Duration(days: 1));
    fineSpostata = fineSpostata.add(const Duration(days: 1));
  }

  return SessioneIntervalli(
    titolo: preparazioneSonno
        ? '${routine.name} · Preparazione sonno'
        : routine.name,
    intervalli: intervalli,
    inizio: inizio,
    notificheAttive: notificheAttive,
    vibrazioneAttiva: vibrazioneAttiva,
    schermoSempreAcceso: schermoSempreAcceso,
    liveActivityAttiva: liveActivityAttiva,
  );
}

/// Formatta una durata come `mm:ss` (o `h:mm:ss` oltre l'ora).
String formattaDurata(Duration durata) {
  final totaleSecondi = durata.inSeconds < 0 ? 0 : durata.inSeconds;
  final ore = totaleSecondi ~/ 3600;
  final minuti = (totaleSecondi % 3600) ~/ 60;
  final secondi = totaleSecondi % 60;
  final mm = minuti.toString().padLeft(2, '0');
  final ss = secondi.toString().padLeft(2, '0');
  return ore > 0 ? '$ore:$mm:$ss' : '$mm:$ss';
}

/// Formatta una durata in parole brevi, es. `30 sec`, `5 min`, `1 h 05`.
String formattaDurataBreve(Duration durata) {
  final secondiTotali = durata.inSeconds;
  if (secondiTotali < 60) return '$secondiTotali sec';
  final ore = secondiTotali ~/ 3600;
  final minuti = (secondiTotali % 3600) ~/ 60;
  final secondi = secondiTotali % 60;
  if (ore > 0) {
    return secondi > 0
        ? '$ore h ${minuti.toString().padLeft(2, '0')} min $secondi sec'
        : '$ore h ${minuti.toString().padLeft(2, '0')} min';
  }
  return secondi > 0 ? '$minuti min $secondi sec' : '$minuti min';
}
