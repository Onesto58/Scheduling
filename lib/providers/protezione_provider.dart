import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/protezione_service.dart';

final protezioneServiceProvider = Provider<ProtezioneService>(
  (ref) => ProtezioneService(),
);

/// Stato della protezione del modulo Trascrizioni per questa sessione.
class StatoProtezione {
  const StatoProtezione({
    required this.caricata,
    required this.attiva,
    required this.biometriaAttiva,
    required this.sbloccato,
    this.errore,
  });

  /// True quando le impostazioni salvate sono state lette.
  final bool caricata;

  /// True se l'utente ha impostato un PIN.
  final bool attiva;

  /// True se lo sblocco biometrico è consentito.
  final bool biometriaAttiva;

  /// True se in questa sessione il modulo è già stato sbloccato.
  final bool sbloccato;

  /// Errore di lettura del portachiavi, se la verifica è fallita e il
  /// modulo è stato aperto senza protezione per questa sessione.
  final String? errore;

  bool get richiedeSblocco => caricata && attiva && !sbloccato;

  StatoProtezione copyWith({
    bool? caricata,
    bool? attiva,
    bool? biometriaAttiva,
    bool? sbloccato,
    String? errore,
  }) {
    return StatoProtezione(
      caricata: caricata ?? this.caricata,
      attiva: attiva ?? this.attiva,
      biometriaAttiva: biometriaAttiva ?? this.biometriaAttiva,
      sbloccato: sbloccato ?? this.sbloccato,
      errore: errore ?? this.errore,
    );
  }
}

final protezioneProvider =
    NotifierProvider<ProtezioneNotifier, StatoProtezione>(
      ProtezioneNotifier.new,
    );

class ProtezioneNotifier extends Notifier<StatoProtezione> {
  bool _verificaInCorso = false;

  @override
  StatoProtezione build() {
    // Lo sblocco vale per tutta la sessione dell'app: il provider non
    // deve essere ricreato uscendo e rientrando nel modulo.
    ref.keepAlive();
    return const StatoProtezione(
      caricata: false,
      attiva: false,
      biometriaAttiva: false,
      sbloccato: false,
    );
  }

  ProtezioneService get _service => ref.read(protezioneServiceProvider);

  /// Legge le impostazioni di protezione dal portachiavi. Va chiamata
  /// dalla schermata del modulo all'apertura: avviare la lettura da
  /// qui, e non dalla build del provider, evita che il caricamento
  /// resti appeso senza mai completarsi.
  Future<void> verifica() async {
    if (state.caricata || _verificaInCorso) return;
    _verificaInCorso = true;
    try {
      await _carica();
    } finally {
      _verificaInCorso = false;
    }
  }

  Future<void> _carica() async {
    if (!_service.supportata) {
      state = const StatoProtezione(
        caricata: true,
        attiva: false,
        biometriaAttiva: false,
        sbloccato: true,
      );
      return;
    }
    try {
      // Se la lettura del portachiavi fallisce o resta appesa, il
      // modulo deve comunque aprirsi: mai un caricamento infinito.
      final attiva = await _service.protezioneAttiva().timeout(
        const Duration(seconds: 3),
      );
      final biometria = await _service.biometriaAttiva().timeout(
        const Duration(seconds: 3),
      );
      state = StatoProtezione(
        caricata: true,
        attiva: attiva,
        biometriaAttiva: biometria,
        sbloccato: !attiva,
      );
    } catch (e) {
      state = StatoProtezione(
        caricata: true,
        attiva: false,
        biometriaAttiva: false,
        sbloccato: true,
        errore: '$e',
      );
    }
  }

  /// Sblocco di emergenza chiamato dalla schermata se la verifica
  /// resta in attesa oltre il tempo massimo: il modulo si apre senza
  /// protezione per questa sessione e l'errore viene mostrato.
  void forzaFallback() {
    if (state.caricata) return;
    state = const StatoProtezione(
      caricata: true,
      attiva: false,
      biometriaAttiva: false,
      sbloccato: true,
      errore: 'La lettura del portachiavi non ha risposto in tempo.',
    );
  }

  /// Rilegge le impostazioni dopo una modifica nelle impostazioni di
  /// protezione. Chi ha appena impostato o confermato il PIN resta
  /// sbloccato.
  Future<void> ricarica({bool mantieniSbloccato = false}) async {
    final eraSbloccato = state.sbloccato;
    await _carica();
    if (mantieniSbloccato && eraSbloccato) {
      state = state.copyWith(sbloccato: true);
    }
  }

  void segnaSbloccato() {
    state = state.copyWith(sbloccato: true);
  }

  /// Riblocca il modulo (ad esempio dopo una pausa in background).
  void blocca() {
    if (state.attiva) {
      state = state.copyWith(sbloccato: false);
    }
  }
}
