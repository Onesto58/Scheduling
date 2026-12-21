import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/intervallo.dart';
import '../providers/intervalli_provider.dart';
import '../services/notification_service.dart';
import 'segui_intervalli_screen.dart';

/// Schermata di prova: imposti gli intervalli (nome e durata) e le
/// opzioni; tutto viene salvato automaticamente sul dispositivo,
/// così non devi reinserire i parametri a ogni prova.
class IntervalliTestScreen extends ConsumerStatefulWidget {
  const IntervalliTestScreen({super.key});

  @override
  ConsumerState<IntervalliTestScreen> createState() =>
      _IntervalliTestScreenState();
}

class _IntervalliTestScreenState extends ConsumerState<IntervalliTestScreen> {
  final Map<String, TextEditingController> _nomeControllers = {};
  final Map<String, TextEditingController> _durataControllers = {};
  final Map<String, String> _unita = {}; // 'sec' oppure 'min'
  bool _avvioInCorso = false;

  @override
  void dispose() {
    for (final c in _nomeControllers.values) {
      c.dispose();
    }
    for (final c in _durataControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _controllerNome(IntervalloConfig intervallo) {
    return _nomeControllers.putIfAbsent(
      intervallo.id,
      () => TextEditingController(text: intervallo.nome),
    );
  }

  TextEditingController _controllerDurata(IntervalloConfig intervallo) {
    return _durataControllers.putIfAbsent(intervallo.id, () {
      final inMinuti =
          intervallo.durataSecondi >= 60 && intervallo.durataSecondi % 60 == 0;
      _unita[intervallo.id] = inMinuti ? 'min' : 'sec';
      return TextEditingController(
        text: inMinuti
            ? '${intervallo.durataSecondi ~/ 60}'
            : '${intervallo.durataSecondi}',
      );
    });
  }

  void _salva(ConfigProvaIntervalli config) {
    ref.read(configProvaIntervalliProvider.notifier).salva(config);
  }

  void _aggiornaIntervallo(
    ConfigProvaIntervalli config,
    int indice,
    IntervalloConfig nuovo,
  ) {
    final intervalli = List<IntervalloConfig>.from(config.intervalli);
    intervalli[indice] = nuovo;
    _salva(config.copyWith(intervalli: intervalli));
  }

  int _secondiDaInput(String id) {
    final valore = int.tryParse(_durataControllers[id]?.text ?? '') ?? 0;
    return (_unita[id] ?? 'sec') == 'min' ? valore * 60 : valore;
  }

  Future<void> _avviaProva(ConfigProvaIntervalli config) async {
    final validi = config.intervalli.where((i) => i.durataSecondi > 0).toList();
    if (validi.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Aggiungi almeno un intervallo con durata maggiore di zero',
          ),
        ),
      );
      return;
    }

    setState(() => _avvioInCorso = true);
    try {
      if (config.notificheAttive) {
        final concessi = await NotificationService().requestPermissions();
        if (!concessi && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Permesso notifiche non concesso: la prova parte senza notifiche. '
                'Puoi concederlo nelle Impostazioni del telefono.',
              ),
            ),
          );
        }
      }
      final configValida = config.copyWith(
        intervalli: validi
            .map(
              (i) => i.nome.trim().isEmpty ? i.copyWith(nome: 'Intervallo') : i,
            )
            .toList(),
      );
      await ref
          .read(sessioneIntervalliProvider.notifier)
          .avviaProva(configValida);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SeguiIntervalliScreen()),
      );
    } finally {
      if (mounted) setState(() => _avvioInCorso = false);
    }
  }

  Future<void> _notificaDiProva() async {
    final concessi = await NotificationService().requestPermissions();
    if (!mounted) return;
    if (!concessi) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Permesso notifiche non concesso: controlla le Impostazioni del telefono.',
          ),
        ),
      );
      return;
    }
    await NotificationService().showTestNotification();
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Notifica di prova inviata')));
  }

  Future<void> _ripristinaPreset() async {
    final conferma = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Ripristinare il preset?'),
        content: const Text(
          'Gli intervalli attuali verranno sostituiti dal preset di prova.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Ripristina'),
          ),
        ],
      ),
    );
    if (conferma == true) {
      _nomeControllers.clear();
      _durataControllers.clear();
      _unita.clear();
      ref.read(configProvaIntervalliProvider.notifier).ripristinaPreset();
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(configProvaIntervalliProvider);
    final sessione = ref.watch(sessioneIntervalliProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Prova intervalli'),
        actions: [
          IconButton(
            icon: const Icon(Icons.restart_alt),
            tooltip: 'Ripristina preset',
            onPressed: _ripristinaPreset,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Imposta gli intervalli della prova. I parametri vengono '
            'salvati automaticamente e restano memorizzati per la '
            'prossima volta.',
          ),
          const SizedBox(height: 8),
          Text(
            'Durata totale: ${formattaDurataBreve(config.durataTotale)}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),
          if (sessione != null) ...[
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: ListTile(
                leading: const Icon(Icons.play_circle_fill),
                title: Text('Sessione in corso: ${sessione.titolo}'),
                subtitle: const Text('Tocca per tornare allo schermo intero'),
                trailing: IconButton(
                  icon: const Icon(Icons.stop_circle_outlined),
                  tooltip: 'Termina sessione',
                  onPressed: () =>
                      ref.read(sessioneIntervalliProvider.notifier).termina(),
                ),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const SeguiIntervalliScreen(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          for (var i = 0; i < config.intervalli.length; i++)
            _rigaIntervallo(config, i),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () {
              final nuovo = IntervalloConfig(
                id: 'int_${DateTime.now().microsecondsSinceEpoch}',
                nome: 'Intervallo ${config.intervalli.length + 1}',
                durataSecondi: 30,
              );
              _salva(
                config.copyWith(intervalli: [...config.intervalli, nuovo]),
              );
            },
            icon: const Icon(Icons.add),
            label: const Text('Aggiungi intervallo'),
          ),
          const SizedBox(height: 24),
          const Text(
            'Opzioni',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          SwitchListTile(
            title: const Text('Notifica a ogni intervallo'),
            subtitle: const Text(
              'Avviso all\'inizio di ogni intervallo, anche a telefono bloccato',
            ),
            value: config.notificheAttive,
            onChanged: (v) => _salva(config.copyWith(notificheAttive: v)),
          ),
          SwitchListTile(
            title: const Text('Vibrazione al cambio intervallo'),
            value: config.vibrazioneAttiva,
            onChanged: (v) => _salva(config.copyWith(vibrazioneAttiva: v)),
          ),
          SwitchListTile(
            title: const Text('Schermo sempre acceso'),
            subtitle: const Text('Lo schermo non si spegne durante la prova'),
            value: config.schermoSempreAcceso,
            onChanged: (v) => _salva(config.copyWith(schermoSempreAcceso: v)),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _notificaDiProva,
            icon: const Icon(Icons.notifications_outlined),
            label: const Text('Invia notifica di prova'),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _avvioInCorso ? null : () => _avviaProva(config),
            icon: _avvioInCorso
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.fullscreen),
            label: const Text('Avvia prova a schermo intero'),
          ),
        ],
      ),
    );
  }

  Widget _rigaIntervallo(ConfigProvaIntervalli config, int indice) {
    final intervallo = config.intervalli[indice];
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            CircleAvatar(
              radius: 14,
              child: Text(
                '${indice + 1}',
                style: const TextStyle(fontSize: 12),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: TextField(
                controller: _controllerNome(intervallo),
                decoration: const InputDecoration(
                  labelText: 'Nome',
                  isDense: true,
                ),
                onChanged: (testo) => _aggiornaIntervallo(
                  config,
                  indice,
                  intervallo.copyWith(nome: testo),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 64,
              child: TextField(
                controller: _controllerDurata(intervallo),
                decoration: const InputDecoration(
                  labelText: 'Durata',
                  isDense: true,
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => _aggiornaIntervallo(
                  config,
                  indice,
                  intervallo.copyWith(
                    durataSecondi: _secondiDaInput(intervallo.id),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            DropdownButton<String>(
              value: _unita[intervallo.id] ?? 'sec',
              items: const [
                DropdownMenuItem(value: 'sec', child: Text('sec')),
                DropdownMenuItem(value: 'min', child: Text('min')),
              ],
              onChanged: (unita) {
                if (unita == null) return;
                setState(() => _unita[intervallo.id] = unita);
                _aggiornaIntervallo(
                  config,
                  indice,
                  intervallo.copyWith(
                    durataSecondi: _secondiDaInput(intervallo.id),
                  ),
                );
              },
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Elimina intervallo',
              onPressed: config.intervalli.length <= 1
                  ? null
                  : () {
                      _nomeControllers.remove(intervallo.id);
                      _durataControllers.remove(intervallo.id);
                      _unita.remove(intervallo.id);
                      final intervalli = List<IntervalloConfig>.from(
                        config.intervalli,
                      )..removeAt(indice);
                      _salva(config.copyWith(intervalli: intervalli));
                    },
            ),
          ],
        ),
      ),
    );
  }
}
