import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/psico_migrazione_logica.dart';
import '../services/psico_migrazione_service.dart';

/// Cancello di ingresso al modulo Psico.
///
/// Prima di mostrare Psico esegue (una sola volta, dopo il login) la
/// migrazione dei dati da Supabase a Firestore. Se la migrazione era
/// già completata si entra subito; se viene eseguita ora si mostra
/// l'esito con i conteggi verificati; se fallisce si mostra l'errore
/// con la possibilità di riprovare, senza mostrare dati vuoti come se
/// la migrazione fosse riuscita.
class PsicoMigrazioneGate extends StatefulWidget {
  final Widget child;

  const PsicoMigrazioneGate({super.key, required this.child});

  @override
  State<PsicoMigrazioneGate> createState() => _PsicoMigrazioneGateState();
}

class _PsicoMigrazioneGateState extends State<PsicoMigrazioneGate> {
  final _servizio = PsicoMigrazioneService();

  bool _inCorso = true;
  bool _mostraEsito = false;
  bool _entra = false;
  String _passo = 'Controllo dello stato della migrazione…';
  PsicoTotali? _totali;
  Object? _errore;

  @override
  void initState() {
    super.initState();
    _esegui();
  }

  Future<void> _esegui() async {
    setState(() {
      _inCorso = true;
      _errore = null;
      _passo = 'Controllo dello stato della migrazione…';
    });
    try {
      final esito = await _servizio.eseguiSeNecessaria(
        onProgress: (passo) {
          if (mounted) setState(() => _passo = passo);
        },
      );
      if (!mounted) return;
      setState(() {
        _inCorso = false;
        _totali = esito.totali;
        _mostraEsito = esito.eseguitaOra;
        _entra = !esito.eseguitaOra;
      });
    } catch (errore) {
      if (!mounted) return;
      setState(() {
        _inCorso = false;
        _errore = errore;
      });
    }
  }

  String _euro(int centesimi) {
    return NumberFormat.currency(
      locale: 'it_IT',
      symbol: '€',
      decimalDigits: 2,
    ).format(centesimi / 100);
  }

  @override
  Widget build(BuildContext context) {
    if (_entra) return widget.child;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Psico',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: _contenuto(context),
          ),
        ),
      ),
    );
  }

  Widget _contenuto(BuildContext context) {
    if (_inCorso) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 24),
          Text(
            'Spostamento dei dati Psico su Firebase',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Text(_passo, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          const Text(
            'Ci vuole qualche secondo. Non chiudere l\'app.',
            textAlign: TextAlign.center,
          ),
        ],
      );
    }

    if (_errore != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.error_outline,
            size: 56,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(height: 20),
          Text(
            'Lo spostamento non è riuscito',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          const Text(
            'I tuoi dati su Supabase non sono stati modificati. '
            'Controlla la connessione e riprova: la copia riparte '
            'senza creare duplicati.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          SelectableText(
            '$_errore',
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _esegui,
            icon: const Icon(Icons.refresh),
            label: const Text('Riprova'),
          ),
        ],
      );
    }

    if (_mostraEsito && _totali != null) {
      final totali = _totali!;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.check_circle_outline,
            size: 56,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 20),
          Text(
            'Dati Psico spostati su Firebase',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Text(
            'Copiati e verificati:\n'
            '• ${totali.appuntamenti} appuntamenti '
            '(totale ${_euro(totali.totaleAppuntamentiCentesimi)})\n'
            '• ${totali.pagamenti} pagamenti '
            '(totale ${_euro(totali.totalePagamentiCentesimi)})\n'
            '• ${totali.ricorrenze} ricorrenze\n'
            '• ${totali.regolePrezzo} regole prezzo',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          const Text(
            'Ora Psico legge e scrive su Firebase, dove solo il tuo '
            'account può accedere. Controlla che appuntamenti e '
            'pagamenti siano a posto.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => setState(() => _entra = true),
            child: const Text('Apri Psico'),
          ),
        ],
      );
    }

    return const CircularProgressIndicator();
  }
}
