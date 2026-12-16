import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/protezione_provider.dart';

const _accent = Color(0xFF0D9488); // Verde acqua, colore del modulo.

/// Schermata di sblocco del modulo Trascrizioni: PIN con tastierino
/// numerico e, se attiva, biometria (Face ID o impronta).
class TrascrizioniLockScreen extends ConsumerStatefulWidget {
  const TrascrizioniLockScreen({super.key, required this.onSbloccato});

  final VoidCallback onSbloccato;

  @override
  ConsumerState<TrascrizioniLockScreen> createState() =>
      _TrascrizioniLockScreenState();
}

class _TrascrizioniLockScreenState
    extends ConsumerState<TrascrizioniLockScreen> {
  static const _lunghezzaMassima = 8;
  static const _tentativiPrimaPausa = 5;
  static const _pausaSecondi = 30;

  String _pin = '';
  int _lunghezzaAttesa = 4;
  int _tentativiFalliti = 0;
  int _pausaRimanente = 0;
  Timer? _timerPausa;
  bool _verificaInCorso = false;
  String _nomeBiometria = 'biometria';

  @override
  void initState() {
    super.initState();
    _caricaLunghezza();
    WidgetsBinding.instance.addPostFrameCallback((_) => _provaBiometria());
  }

  Future<void> _caricaLunghezza() async {
    final lunghezza = await ref.read(protezioneServiceProvider).lunghezzaPin();
    if (mounted) setState(() => _lunghezzaAttesa = lunghezza);
  }

  @override
  void dispose() {
    _timerPausa?.cancel();
    super.dispose();
  }

  Future<void> _provaBiometria() async {
    final protezione = ref.read(protezioneProvider);
    if (!protezione.biometriaAttiva) return;
    final service = ref.read(protezioneServiceProvider);
    if (!await service.biometriaDisponibile()) return;
    final nome = await service.nomeBiometria();
    if (mounted) setState(() => _nomeBiometria = nome);
    final ok = await service.sbloccaConBiometria();
    if (ok && mounted) widget.onSbloccato();
  }

  Future<void> _tastoPremuto(String tasto) async {
    if (_pausaRimanente > 0 || _verificaInCorso) return;
    if (tasto == 'cancella') {
      if (_pin.isNotEmpty) {
        setState(() => _pin = _pin.substring(0, _pin.length - 1));
      }
      return;
    }
    if (_pin.length >= _lunghezzaMassima) return;
    setState(() => _pin += tasto);
    if (_pin.length >= _lunghezzaAttesa) {
      await _verifica();
    }
  }

  Future<void> _verifica() async {
    setState(() => _verificaInCorso = true);
    final ok = await ref.read(protezioneServiceProvider).verificaPin(_pin);
    if (!mounted) return;
    if (ok) {
      widget.onSbloccato();
      return;
    }
    // PIN sbagliato: si riparte da capo. Dopo alcuni tentativi si
    // impone una breve pausa, per scoraggiare i tentativi a raffica.
    _tentativiFalliti++;
    setState(() {
      _pin = '';
      _verificaInCorso = false;
    });
    if (_tentativiFalliti >= _tentativiPrimaPausa) {
      _tentativiFalliti = 0;
      setState(() => _pausaRimanente = _pausaSecondi);
      _timerPausa = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        setState(() => _pausaRimanente--);
        if (_pausaRimanente <= 0) timer.cancel();
      });
    }
  }

  void _pinDimenticato() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('PIN dimenticato?'),
        content: const Text(
          'Il PIN è salvato solo su questo dispositivo e non può essere '
          'recuperato. Per azzerare la protezione puoi eliminare e '
          'reinstallare l\'app: i testi delle trascrizioni restano '
          'sincronizzati su Firebase e ricompaiono, mentre le copie '
          'locali degli audio andranno reimportate da Memo Vocali.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Ho capito'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final protezione = ref.watch(protezioneProvider);
    final inPausa = _pausaRimanente > 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Trascrizioni')),
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(),
            const Icon(Icons.lock_rounded, size: 56, color: _accent),
            const SizedBox(height: 16),
            const Text(
              'Modulo protetto',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              inPausa
                  ? 'Troppi tentativi: riprova tra $_pausaRimanente secondi.'
                  : 'Inserisci il PIN per aprire le trascrizioni.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _lunghezzaAttesa; i++)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 5),
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < _pin.length
                          ? _accent
                          : _accent.withValues(alpha: 0.2),
                    ),
                  ),
              ],
            ),
            const Spacer(),
            _tastierino(inPausa),
            const SizedBox(height: 8),
            if (protezione.biometriaAttiva)
              TextButton.icon(
                onPressed: inPausa ? null : _provaBiometria,
                icon: const Icon(Icons.face_rounded),
                label: Text('Sblocca con $_nomeBiometria'),
              ),
            TextButton(
              onPressed: _pinDimenticato,
              child: const Text('PIN dimenticato?'),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _tastierino(bool disabilitato) {
    Widget tasto(String valore, {IconData? icona}) {
      return SizedBox(
        width: 76,
        height: 64,
        child: TextButton(
          onPressed: disabilitato ? null : () => _tastoPremuto(valore),
          style: TextButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: icona != null
              ? Icon(icona, size: 26)
              : Text(
                  valore,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
      );
    }

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [tasto('1'), tasto('2'), tasto('3')],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [tasto('4'), tasto('5'), tasto('6')],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [tasto('7'), tasto('8'), tasto('9')],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(width: 76),
            tasto('0'),
            tasto('cancella', icona: Icons.backspace_outlined),
          ],
        ),
      ],
    );
  }
}
