import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/protezione_provider.dart';

const _accent = Color(0xFF0D9488); // Verde acqua, colore del modulo.

/// Impostazioni di protezione del modulo Trascrizioni: PIN e sblocco
/// biometrico. Il PIN resta solo su questo dispositivo, nel
/// portachiavi di sistema, salvato come hash.
class ProtezioneSettingsScreen extends ConsumerStatefulWidget {
  const ProtezioneSettingsScreen({super.key});

  @override
  ConsumerState<ProtezioneSettingsScreen> createState() =>
      _ProtezioneSettingsScreenState();
}

class _ProtezioneSettingsScreenState
    extends ConsumerState<ProtezioneSettingsScreen> {
  bool _biometriaDisponibile = false;
  String _nomeBiometria = 'biometria';
  bool _inCorso = false;

  @override
  void initState() {
    super.initState();
    _caricaBiometria();
  }

  Future<void> _caricaBiometria() async {
    final service = ref.read(protezioneServiceProvider);
    final disponibile = await service.biometriaDisponibile();
    final nome = await service.nomeBiometria();
    if (mounted) {
      setState(() {
        _biometriaDisponibile = disponibile;
        _nomeBiometria = nome;
      });
    }
  }

  void _mostraMessaggio(String messaggio) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(messaggio)));
  }

  /// Chiede un PIN con una finestra di dialogo. Restituisce il PIN
  /// (da 4 a 8 cifre) oppure null se l'utente annulla.
  Future<String?> _chiediPin({
    required String titolo,
    required String testoConferma,
  }) async {
    final controller = TextEditingController();
    final pin = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(titolo),
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(8),
          ],
          decoration: const InputDecoration(
            labelText: 'PIN (da 4 a 8 cifre)',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(testoConferma),
          ),
        ],
      ),
    );
    controller.dispose();
    if (pin == null) return null;
    if (pin.length < 4) {
      _mostraMessaggio('Il PIN deve avere almeno 4 cifre.');
      return null;
    }
    return pin;
  }

  /// Verifica l'identità prima di cambiare le impostazioni: biometria
  /// se attiva, altrimenti PIN attuale.
  Future<bool> _verificaIdentita() async {
    final protezione = ref.read(protezioneProvider);
    final service = ref.read(protezioneServiceProvider);
    if (protezione.biometriaAttiva && _biometriaDisponibile) {
      if (await service.sbloccaConBiometria()) return true;
    }
    final pin = await _chiediPin(
      titolo: 'Conferma il PIN attuale',
      testoConferma: 'Verifica',
    );
    if (pin == null) return false;
    final ok = await service.verificaPin(pin);
    if (!ok) _mostraMessaggio('PIN non corretto.');
    return ok;
  }

  Future<void> _impostaNuovoPin({required bool primaAttivazione}) async {
    final pin = await _chiediPin(
      titolo: primaAttivazione ? 'Scegli un PIN' : 'Nuovo PIN',
      testoConferma: 'Continua',
    );
    if (pin == null) return;
    final conferma = await _chiediPin(
      titolo: 'Ripeti il PIN',
      testoConferma: 'Imposta',
    );
    if (conferma == null) return;
    if (conferma != pin) {
      _mostraMessaggio('I due PIN non coincidono: riprova.');
      return;
    }
    setState(() => _inCorso = true);
    try {
      final protezione = ref.read(protezioneProvider);
      await ref
          .read(protezioneServiceProvider)
          .impostaPin(
            pin,
            usaBiometria: primaAttivazione
                ? _biometriaDisponibile
                : protezione.biometriaAttiva,
          );
      await ref
          .read(protezioneProvider.notifier)
          .ricarica(mantieniSbloccato: true);
      _mostraMessaggio(
        primaAttivazione
            ? 'Protezione attivata: il modulo chiederà il PIN'
                  '${_biometriaDisponibile ? ' o $_nomeBiometria' : ''} '
                  'a ogni apertura.'
            : 'PIN aggiornato.',
      );
    } catch (e) {
      _mostraMessaggio('Operazione non riuscita: $e');
    } finally {
      if (mounted) setState(() => _inCorso = false);
    }
  }

  Future<void> _cambiaPin() async {
    if (!await _verificaIdentita()) return;
    await _impostaNuovoPin(primaAttivazione: false);
  }

  Future<void> _cambiaBiometria(bool attiva) async {
    if (!await _verificaIdentita()) return;
    setState(() => _inCorso = true);
    try {
      await ref.read(protezioneServiceProvider).impostaBiometria(attiva);
      await ref
          .read(protezioneProvider.notifier)
          .ricarica(mantieniSbloccato: true);
    } catch (e) {
      _mostraMessaggio('Operazione non riuscita: $e');
    } finally {
      if (mounted) setState(() => _inCorso = false);
    }
  }

  Future<void> _disattiva() async {
    if (!await _verificaIdentita()) return;
    setState(() => _inCorso = true);
    try {
      await ref.read(protezioneServiceProvider).disattiva();
      await ref
          .read(protezioneProvider.notifier)
          .ricarica(mantieniSbloccato: true);
      _mostraMessaggio('Protezione disattivata.');
    } catch (e) {
      _mostraMessaggio('Operazione non riuscita: $e');
    } finally {
      if (mounted) setState(() => _inCorso = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final protezione = ref.watch(protezioneProvider);
    final supportata = ref.read(protezioneServiceProvider).supportata;
    return Scaffold(
      appBar: AppBar(title: const Text('Protezione Trascrizioni')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        protezione.attiva
                            ? Icons.lock_rounded
                            : Icons.lock_open_rounded,
                        color: _accent,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        protezione.attiva
                            ? 'Protezione attiva'
                            : 'Protezione non attiva',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    !supportata
                        ? 'La protezione con PIN e biometria è disponibile '
                              'nell\'app su iPhone e Android. Da questa '
                              'versione web il modulo resta aperto.'
                        : protezione.attiva
                        ? 'All\'apertura del modulo viene chiesto il PIN'
                              '${protezione.biometriaAttiva ? ' o lo sblocco con $_nomeBiometria' : ''}. '
                              'Il modulo si riblocca dopo un minuto in '
                              'background.'
                        : 'Con la protezione attiva, all\'apertura del '
                              'modulo viene chiesto un PIN'
                              '${_biometriaDisponibile ? ' oppure lo sblocco con $_nomeBiometria' : ''}.',
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Il PIN è salvato solo su questo dispositivo, nel '
                    'portachiavi di sistema e in forma cifrata: non '
                    'viene mai inviato online. La protezione riguarda '
                    'l\'accesso dal telefono; i testi sincronizzati su '
                    'Firebase restano invariati.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (supportata && !protezione.attiva)
            FilledButton.icon(
              onPressed: _inCorso
                  ? null
                  : () => _impostaNuovoPin(primaAttivazione: true),
              icon: const Icon(Icons.lock_rounded),
              label: const Text('Attiva la protezione'),
            ),
          if (supportata && protezione.attiva) ...[
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: Text('Sblocco con $_nomeBiometria'),
                    subtitle: Text(
                      _biometriaDisponibile
                          ? 'Oltre al PIN, puoi sbloccare con $_nomeBiometria.'
                          : 'Biometria non disponibile su questo dispositivo.',
                    ),
                    value: protezione.biometriaAttiva,
                    onChanged: (_inCorso || !_biometriaDisponibile)
                        ? null
                        : _cambiaBiometria,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.pin_rounded, color: _accent),
                    title: const Text('Cambia PIN'),
                    onTap: _inCorso ? null : _cambiaPin,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(
                      Icons.lock_open_rounded,
                      color: Colors.red,
                    ),
                    title: const Text('Disattiva la protezione'),
                    onTap: _inCorso ? null : _disattiva,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
