import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/intervallo.dart';
import '../providers/intervalli_provider.dart';
import '../services/live_activity_service.dart';

/// Schermo intero per seguire gli intervalli: nome dell'intervallo
/// corrente in grande, tempo rimanente con timer, e in piccolo
/// nome e durata dell'intervallo successivo.
class SeguiIntervalliScreen extends ConsumerStatefulWidget {
  const SeguiIntervalliScreen({super.key});

  @override
  ConsumerState<SeguiIntervalliScreen> createState() =>
      _SeguiIntervalliScreenState();
}

class _SeguiIntervalliScreenState extends ConsumerState<SeguiIntervalliScreen>
    with WidgetsBindingObserver {
  Timer? _timer;
  int _ultimoIndice = -1;
  FaseSessione? _ultimaFase;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    final sessione = ref.read(sessioneIntervalliProvider);
    if (sessione?.schermoSempreAcceso ?? true) {
      WakelockPlus.enable();
    }
    _timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted) return;
      _controllaCambioIntervallo();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    WakelockPlus.disable();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Al ritorno in primo piano lo stato viene ricalcolato
    // dall'orologio: nessun tempo perso mentre l'app era chiusa.
    if (state == AppLifecycleState.resumed && mounted) {
      _controllaCambioIntervallo();
      // Riallinea la Live Activity: mentre l'app era in background
      // gli intervalli possono essere cambiati senza aggiornamenti.
      final sessione = ref.read(sessioneIntervalliProvider);
      if (sessione != null) {
        LiveActivityService().startOrUpdate(sessione);
      }
      setState(() {});
    }
  }

  void _controllaCambioIntervallo() {
    final sessione = ref.read(sessioneIntervalliProvider);
    if (sessione == null) return;
    final stato = sessione.statoA(DateTime.now());
    final cambiato =
        stato.indiceCorrente != _ultimoIndice || stato.fase != _ultimaFase;
    if (cambiato && _ultimoIndice != -1 && sessione.vibrazioneAttiva) {
      HapticFeedback.heavyImpact();
    }
    if (cambiato && _ultimoIndice != -1) {
      // Nuovo intervallo (o fine sessione): aggiorna la Live
      // Activity, che a completamento viene chiusa dal servizio.
      LiveActivityService().startOrUpdate(sessione);
    }
    _ultimoIndice = stato.indiceCorrente;
    _ultimaFase = stato.fase;
  }

  Future<void> _termina() async {
    final conferma = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Terminare la sessione?'),
        content: const Text(
          'Le notifiche degli intervalli rimanenti verranno annullate.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Termina'),
          ),
        ],
      ),
    );
    if (conferma == true && mounted) {
      await ref.read(sessioneIntervalliProvider.notifier).termina();
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sessione = ref.watch(sessioneIntervalliProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF0B1120),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF111C36), Color(0xFF0B1120)],
          ),
        ),
        child: SafeArea(
          child: sessione == null ? _schermataVuota() : _contenuto(sessione),
        ),
      ),
    );
  }

  Widget _schermataVuota() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.timer_off_outlined,
              size: 56,
              color: Colors.white54,
            ),
            const SizedBox(height: 16),
            const Text(
              'Nessuna sessione in corso',
              style: TextStyle(color: Colors.white, fontSize: 20),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Torna indietro'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _contenuto(SessioneIntervalli sessione) {
    final adesso = DateTime.now();
    final stato = sessione.statoA(adesso);
    final ora = DateFormat('HH:mm:ss');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Intestazione: titolo sessione e posizione.
          Row(
            children: [
              Expanded(
                child: Text(
                  sessione.titolo,
                  style: const TextStyle(color: Colors.white70, fontSize: 15),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (stato.fase == FaseSessione.inCorso ||
                  stato.fase == FaseSessione.inPausa)
                Text(
                  'Intervallo ${stato.indiceCorrente + 1} di ${sessione.intervalli.length}',
                  style: const TextStyle(color: Colors.white54, fontSize: 13),
                ),
            ],
          ),
          const Spacer(),
          if (stato.fase == FaseSessione.inAttesa) ...[
            const Icon(Icons.schedule, size: 64, color: Colors.white54),
            const SizedBox(height: 20),
            Text(
              'Inizia alle ${ora.format(sessione.inizio)}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Tra ${formattaDurata(stato.rimanenteCorrente)}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 20),
            ),
            if (stato.prossimo != null) ...[
              const SizedBox(height: 20),
              Text(
                'Primo intervallo: ${stato.prossimo!.nome} '
                '(${formattaDurataBreve(stato.prossimo!.durata)})',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white54, fontSize: 15),
              ),
            ],
          ] else if (stato.fase == FaseSessione.completata) ...[
            const Icon(
              Icons.check_circle_outline,
              size: 80,
              color: Color(0xFF34D399),
            ),
            const SizedBox(height: 20),
            const Text(
              'Sessione completata',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 30,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Durata totale ${formattaDurataBreve(sessione.durataTotale)}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 16),
            ),
          ] else ...[
            // Intervallo corrente in grande.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                stato.corrente?.nome ?? '',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 54,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              formattaDurata(stato.rimanenteCorrente),
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 84,
                fontWeight: FontWeight.w300,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              stato.fase == FaseSessione.inPausa
                  ? 'In pausa'
                  : 'rimanenti in questo intervallo',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: stato.fase == FaseSessione.inPausa
                    ? const Color(0xFFFBBF24)
                    : Colors.white54,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 24),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: stato.frazioneCorrente,
                minHeight: 10,
                backgroundColor: Colors.white12,
                valueColor: const AlwaysStoppedAnimation<Color>(
                  Color(0xFF38BDF8),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Totale rimanente ${formattaDurata(stato.rimanenteTotale)}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white54, fontSize: 13),
            ),
          ],
          const Spacer(),
          // Prossimo intervallo, in piccolo.
          if (stato.fase == FaseSessione.inCorso ||
              stato.fase == FaseSessione.inPausa)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                stato.prossimo == null
                    ? 'Prossimo: fine della sessione'
                    : 'Prossimo: ${stato.prossimo!.nome} · '
                          '${formattaDurataBreve(stato.prossimo!.durata)}',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 15),
              ),
            ),
          const SizedBox(height: 20),
          // Controlli.
          if (stato.fase == FaseSessione.completata)
            FilledButton(
              onPressed: () async {
                await ref.read(sessioneIntervalliProvider.notifier).termina();
                if (mounted) Navigator.pop(context);
              },
              child: const Text('Fine'),
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _pulsanteControllo(
                  icona: Icons.stop_circle_outlined,
                  etichetta: 'Termina',
                  onPressed: _termina,
                ),
                if (stato.fase == FaseSessione.inPausa)
                  _pulsanteControllo(
                    icona: Icons.play_circle_fill,
                    etichetta: 'Riprendi',
                    grande: true,
                    onPressed: () => ref
                        .read(sessioneIntervalliProvider.notifier)
                        .riprendi(),
                  )
                else if (stato.fase == FaseSessione.inCorso)
                  _pulsanteControllo(
                    icona: Icons.pause_circle_filled,
                    etichetta: 'Pausa',
                    grande: true,
                    onPressed: () => ref
                        .read(sessioneIntervalliProvider.notifier)
                        .mettiInPausa(),
                  ),
                if (stato.fase == FaseSessione.inCorso ||
                    stato.fase == FaseSessione.inPausa)
                  _pulsanteControllo(
                    icona: Icons.skip_next,
                    etichetta: 'Salta',
                    onPressed: () => ref
                        .read(sessioneIntervalliProvider.notifier)
                        .saltaAlProssimo(),
                  ),
              ],
            ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              'Esci dallo schermo intero (la sessione continua)',
              style: TextStyle(color: Colors.white54),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pulsanteControllo({
    required IconData icona,
    required String etichetta,
    required VoidCallback onPressed,
    bool grande = false,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: Icon(icona, size: grande ? 64 : 40, color: Colors.white),
          onPressed: onPressed,
        ),
        Text(
          etichetta,
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ],
    );
  }
}
