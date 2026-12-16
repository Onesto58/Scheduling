import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/trascrizione.dart';
import '../providers/app_choice_provider.dart';
import '../providers/protezione_provider.dart';
import '../providers/theme_provider.dart';
import '../providers/trascrizioni_provider.dart';
import '../services/audio_import_service.dart';
import '../services/trascrizione_engine.dart';
import '../utils/trascrizioni_format.dart';
import 'protezione_settings_screen.dart';
import 'trascrizione_detail_screen.dart';
import 'trascrizioni_lock_screen.dart';

const _accent = Color(0xFF0D9488); // Verde acqua, colore del modulo.

class TrascrizioniScreen extends ConsumerStatefulWidget {
  const TrascrizioniScreen({super.key});

  @override
  ConsumerState<TrascrizioniScreen> createState() => _TrascrizioniScreenState();
}

class _TrascrizioniScreenState extends ConsumerState<TrascrizioniScreen>
    with WidgetsBindingObserver {
  final _searchController = TextEditingController();
  String _query = '';
  StatoTrascrizione? _statoFiltro;
  bool _importInCorso = false;

  // Audio condivisi verso Scheduling in attesa di importazione.
  final List<String> _codaAudioInArrivo = [];

  // Istante in cui l'app è andata in background: se la pausa dura più
  // di un minuto, il modulo protetto si riblocca.
  DateTime? _inizioPausa;

  Timer? _timerFallback;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // La verifica della protezione parte da qui, all'apertura del
    // modulo. Rete di sicurezza: se resta in attesa oltre 8 secondi,
    // il modulo si apre comunque (senza protezione per questa
    // sessione) invece di restare bloccato.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(protezioneProvider.notifier).verifica();
        // Audio condiviso arrivato prima che il modulo si aprisse
        // (ad esempio durante l'accesso): va elaborato ora.
        final percorso = ref.read(pendingAudioProvider);
        if (percorso != null) {
          ref.read(pendingAudioProvider.notifier).consuma();
          _codaAudioInArrivo.add(percorso);
          _processaCodaAudio();
        }
      }
    });
    _timerFallback = Timer(const Duration(seconds: 8), () {
      if (mounted) {
        ref.read(protezioneProvider.notifier).forzaFallback();
      }
    });
  }

  @override
  void dispose() {
    _timerFallback?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState stato) {
    if (stato == AppLifecycleState.paused) {
      _inizioPausa = DateTime.now();
    } else if (stato == AppLifecycleState.resumed) {
      final inizio = _inizioPausa;
      _inizioPausa = null;
      if (inizio != null &&
          DateTime.now().difference(inizio) > const Duration(seconds: 60)) {
        ref.read(protezioneProvider.notifier).blocca();
      }
    }
  }

  List<Trascrizione> _filtra(List<Trascrizione> tutte) {
    final query = _query.trim().toLowerCase();
    return tutte.where((trascrizione) {
      if (_statoFiltro != null && trascrizione.stato != _statoFiltro) {
        return false;
      }
      if (query.isEmpty) return true;
      final testo =
          '${trascrizione.titolo} ${trascrizione.nomeFile} '
                  '${trascrizione.testo}'
              .toLowerCase();
      return testo.contains(query);
    }).toList();
  }

  void _apriDettaglio(Trascrizione trascrizione) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) =>
            TrascrizioneDetailScreen(trascrizione: trascrizione),
      ),
    );
  }

  void _mostraMessaggio(String messaggio) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(messaggio)));
  }

  Future<void> _importaAudio() async {
    final importService = ref.read(audioImportServiceProvider);
    if (!importService.supportato) {
      await _mostraDialogoWeb();
      return;
    }

    final List<PlatformFile> files;
    try {
      files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: AudioImportService.estensioniAudio,
      );
    } catch (e) {
      _mostraMessaggio('Impossibile aprire il selettore di file: $e');
      return;
    }
    if (files.isEmpty) return;

    setState(() => _importInCorso = true);
    final importate = <Trascrizione>[];
    try {
      for (final file in files) {
        final audio = await importService.importa(file);
        final durata = await importService.durataSecondi(audio.percorsoLocale);
        final trascrizione = Trascrizione(
          id: '',
          titolo: titoloDaNomeFile(audio.nomeFile),
          nomeFile: audio.nomeFile,
          percorsoLocale: audio.percorsoLocale,
          dimensioneByte: audio.dimensioneByte,
          durataSecondi: durata ?? 0,
          lingua: ref.read(linguaTrascrizioneProvider),
          createdAt: DateTime.now(),
        );
        final id = await ref
            .read(trascrizioniServiceProvider)
            .saveTrascrizione(trascrizione);
        importate.add(trascrizione.copyWith(id: id));
      }
    } catch (e) {
      _mostraMessaggio('Importazione non riuscita: $e');
    } finally {
      if (mounted) setState(() => _importInCorso = false);
      _processaCodaAudio();
    }

    if (importate.length == 1) {
      _apriDettaglio(importate.first);
    } else if (importate.isNotEmpty) {
      _mostraMessaggio(
        '${importate.length} registrazioni importate. Tocca una scheda per '
        'trascriverla.',
      );
    }
  }

  void _processaCodaAudio() {
    if (_importInCorso || _codaAudioInArrivo.isEmpty) return;
    final percorso = _codaAudioInArrivo.removeAt(0);
    _importaDaPercorso(percorso);
  }

  Future<void> _importaDaPercorso(String percorso) async {
    final importService = ref.read(audioImportServiceProvider);
    if (!importService.supportato) return;
    final nomeFile = percorso.split('/').last;
    setState(() => _importInCorso = true);
    try {
      final audio = await importService.importaDaPercorso(percorso, nomeFile);
      final durata = await importService.durataSecondi(audio.percorsoLocale);
      final trascrizione = Trascrizione(
        id: '',
        titolo: titoloDaNomeFile(audio.nomeFile),
        nomeFile: audio.nomeFile,
        percorsoLocale: audio.percorsoLocale,
        dimensioneByte: audio.dimensioneByte,
        durataSecondi: durata ?? 0,
        lingua: ref.read(linguaTrascrizioneProvider),
        createdAt: DateTime.now(),
      );
      final id = await ref
          .read(trascrizioniServiceProvider)
          .saveTrascrizione(trascrizione);
      if (ref.read(protezioneProvider).richiedeSblocco) {
        // Con il modulo bloccato la registrazione viene importata ma
        // non aperta: si sblocca prima, poi la si trova in elenco.
        _mostraMessaggio(
          'Registrazione importata da Memo Vocali: sblocca il modulo '
          'per aprirla.',
        );
      } else {
        _mostraMessaggio('Registrazione importata da Memo Vocali.');
        _apriDettaglio(trascrizione.copyWith(id: id));
      }
    } catch (e) {
      _mostraMessaggio('Importazione non riuscita: $e');
    } finally {
      if (mounted) setState(() => _importInCorso = false);
      _processaCodaAudio();
    }
  }

  Future<void> _nuovaManuale() async {
    final controller = TextEditingController();
    final titolo = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nuova trascrizione manuale'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Titolo',
            hintText: 'Es. Appunti riunione',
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
            child: const Text('Crea'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (titolo == null) return;

    try {
      final trascrizione = Trascrizione(
        id: '',
        titolo: titolo.trim().isEmpty ? 'Senza titolo' : titolo.trim(),
        stato: StatoTrascrizione.completata,
        createdAt: DateTime.now(),
      );
      final id = await ref
          .read(trascrizioniServiceProvider)
          .saveTrascrizione(trascrizione);
      _apriDettaglio(trascrizione.copyWith(id: id));
    } catch (e) {
      _mostraMessaggio('Errore: $e');
    }
  }

  Future<void> _rinomina(Trascrizione trascrizione) async {
    final controller = TextEditingController(text: trascrizione.titolo);
    final titolo = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rinomina'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Titolo',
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
            child: const Text('Salva'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (titolo == null || titolo.trim().isEmpty) return;

    try {
      await ref
          .read(trascrizioniServiceProvider)
          .saveTrascrizione(trascrizione.copyWith(titolo: titolo.trim()));
    } catch (e) {
      _mostraMessaggio('Errore: $e');
    }
  }

  Future<void> _elimina(Trascrizione trascrizione) async {
    final conferma = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminare la trascrizione?'),
        content: Text(
          '"${trascrizione.titolo}" e la sua copia locale dell\'audio '
          'verranno rimosse. La registrazione originale in Memo Vocali '
          'non viene toccata.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (conferma != true) return;

    try {
      await ref
          .read(trascrizioniServiceProvider)
          .deleteTrascrizione(trascrizione.id);
      if (trascrizione.haAudio) {
        await ref
            .read(audioImportServiceProvider)
            .elimina(trascrizione.percorsoLocale!);
      }
      _mostraMessaggio('Trascrizione eliminata: ${trascrizione.titolo}');
    } catch (e) {
      _mostraMessaggio('Errore: $e');
    }
  }

  Future<void> _mostraDialogoWeb() async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Importa dall\'iPhone'),
        content: const Text(
          'L\'importazione e la trascrizione automatica degli audio sono '
          'disponibili nell\'app su iPhone e Android.\n\n'
          'Da qui puoi leggere, correggere e condividere le trascrizioni '
          'sincronizzate.',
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

  void _apriImpostazioni() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => const _ImpostazioniTrascrizioneSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDarkMode = ref.watch(themeProvider) == ThemeMode.dark;
    final trascrizioniAsync = ref.watch(trascrizioniStreamProvider);
    final protezione = ref.watch(protezioneProvider);

    // Audio condivisi verso Scheduling (ad esempio da Memo Vocali).
    ref.listen<String?>(pendingAudioProvider, (precedente, percorso) {
      if (percorso == null) return;
      ref.read(pendingAudioProvider.notifier).consuma();
      _codaAudioInArrivo.add(percorso);
      _processaCodaAudio();
    });

    // Protezione del modulo: finché non è sbloccato si vede solo la
    // schermata di sblocco, senza alcun contenuto delle trascrizioni.
    if (!protezione.caricata) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text(
                'Verifica della protezione in corso…',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 4),
              Text(
                'Lettura delle impostazioni dal portachiavi del '
                'dispositivo: dura al massimo pochi secondi.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }
    if (protezione.richiedeSblocco) {
      return TrascrizioniLockScreen(
        onSbloccato: () =>
            ref.read(protezioneProvider.notifier).segnaSbloccato(),
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.apps_rounded),
          tooltip: 'Cambia applicazione',
          onPressed: () {
            ref.read(appChoiceProvider.notifier).setAppChoice(null);
          },
        ),
        title: const Text('Trascrizioni'),
        actions: [
          IconButton(
            icon: const Icon(Icons.note_add_outlined),
            tooltip: 'Nuova trascrizione manuale',
            onPressed: _nuovaManuale,
          ),
          IconButton(
            icon: const Icon(Icons.tune_rounded),
            tooltip: 'Modello e lingua',
            onPressed: _apriImpostazioni,
          ),
          IconButton(
            icon: Icon(
              protezione.attiva ? Icons.lock_rounded : Icons.lock_open_rounded,
            ),
            tooltip: 'Protezione del modulo',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => const ProtezioneSettingsScreen(),
                ),
              );
            },
          ),
          IconButton(
            icon: Icon(
              isDarkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
            tooltip: 'Cambia tema',
            onPressed: () {
              ref.read(themeProvider.notifier).toggleTheme();
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: _accent,
        foregroundColor: Colors.white,
        onPressed: _importInCorso ? null : _importaAudio,
        icon: _importInCorso
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.audio_file_rounded),
        label: Text(_importInCorso ? 'Importazione…' : 'Importa audio'),
      ),
      body: trascrizioniAsync.when(
        loading: () => const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text(
                'Caricamento delle trascrizioni…',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 4),
              Text(
                'Lettura dell\'elenco da Firebase in corso.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Impossibile caricare le trascrizioni da Firebase.\n$error',
              textAlign: TextAlign.center,
            ),
          ),
        ),
        data: (tutte) {
          final completate = tutte
              .where((t) => t.stato == StatoTrascrizione.completata)
              .length;
          final daTrascrivere = tutte
              .where((t) => t.stato == StatoTrascrizione.daTrascrivere)
              .length;
          final visibili = _filtra(tutte);

          return Column(
            children: [
              if (protezione.errore != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Card(
                    color: Colors.orange.shade100,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        'Verifica della protezione non riuscita, modulo '
                        'aperto senza protezione per questa sessione.\n'
                        'Dettaglio: ${protezione.errore}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _riepilogo(
                          Icons.mic_rounded,
                          '${tutte.length}',
                          tutte.length == 1 ? 'registrazione' : 'registrazioni',
                        ),
                        _riepilogo(
                          Icons.check_circle_outline_rounded,
                          '$completate',
                          'completate',
                        ),
                        _riepilogo(
                          Icons.hourglass_empty_rounded,
                          '$daTrascrivere',
                          'da trascrivere',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: TextField(
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                  decoration: InputDecoration(
                    hintText: 'Cerca nel titolo o nel testo…',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  children: [
                    ChoiceChip(
                      label: const Text('Tutte'),
                      selected: _statoFiltro == null,
                      onSelected: (_) => setState(() => _statoFiltro = null),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('Da trascrivere'),
                      selected: _statoFiltro == StatoTrascrizione.daTrascrivere,
                      onSelected: (selezionato) => setState(
                        () => _statoFiltro = selezionato
                            ? StatoTrascrizione.daTrascrivere
                            : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('Completate'),
                      selected: _statoFiltro == StatoTrascrizione.completata,
                      onSelected: (selezionato) => setState(
                        () => _statoFiltro = selezionato
                            ? StatoTrascrizione.completata
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: visibili.isEmpty
                    ? _statoVuoto(tutte.isEmpty)
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                        itemCount: visibili.length,
                        itemBuilder: (context, index) =>
                            _cardTrascrizione(visibili[index], isDarkMode),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _riepilogo(IconData icon, String valore, String etichetta) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: _accent),
        const SizedBox(height: 4),
        Text(
          valore,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        Text(etichetta, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  Widget _statoVuoto(bool elencoVuoto) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.mic_rounded,
              size: 64,
              color: _accent.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 16),
            Text(
              elencoVuoto
                  ? 'Nessuna registrazione'
                  : 'Nessuna trascrizione corrisponde alla ricerca',
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              elencoVuoto
                  ? 'Per trascrivere una memo vocale: in Memo Vocali tocca '
                        'Condividi e scegli Scheduling, oppure salva la memo '
                        'in File e poi tocca "Importa audio" qui.\n\n'
                        'La trascrizione avviene sul telefono, in italiano, '
                        'e puoi correggerla a mano mentre riascolti l\'audio.'
                  : 'Prova a cambiare ricerca o filtri.',
              textAlign: TextAlign.center,
            ),
            if (elencoVuoto) ...[
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _importInCorso ? null : _importaAudio,
                icon: const Icon(Icons.audio_file_rounded),
                label: const Text('Importa audio'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _cardTrascrizione(Trascrizione trascrizione, bool isDarkMode) {
    final dettagli = <String>[
      formattaDataOra(trascrizione.createdAt),
      if (trascrizione.durataSecondi > 0)
        formattaDurataSecondi(trascrizione.durataSecondi),
      if (trascrizione.dimensioneByte > 0)
        formattaDimensione(trascrizione.dimensioneByte),
    ].join(' · ');

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => _apriDettaglio(trascrizione),
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: _accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      trascrizione.haAudio
                          ? Icons.graphic_eq_rounded
                          : Icons.notes_rounded,
                      color: _accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trascrizione.titolo,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          dettagli,
                          style: TextStyle(
                            fontSize: 12,
                            color: isDarkMode
                                ? Colors.white60
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Azioni',
                    onSelected: (azione) {
                      if (azione == 'rinomina') _rinomina(trascrizione);
                      if (azione == 'elimina') _elimina(trascrizione);
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: 'rinomina',
                        child: ListTile(
                          leading: Icon(Icons.edit_outlined),
                          title: Text('Rinomina'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      PopupMenuItem(
                        value: 'elimina',
                        child: ListTile(
                          leading: Icon(Icons.delete_outline_rounded),
                          title: Text('Elimina'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                trascrizione.haTesto
                    ? trascrizione.anteprima
                    : 'Nessun testo ancora: apri la scheda e avvia la '
                          'trascrizione automatica.',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isDarkMode ? Colors.white70 : const Color(0xFF475569),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _chipStato(trascrizione.stato),
                  const Spacer(),
                  if (trascrizione.haTesto)
                    Text(
                      '${trascrizione.numeroParole} parole',
                      style: const TextStyle(fontSize: 12),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chipStato(StatoTrascrizione stato) {
    final (colore, icona) = switch (stato) {
      StatoTrascrizione.daTrascrivere => (
        Colors.orange,
        Icons.hourglass_empty_rounded,
      ),
      StatoTrascrizione.inTrascrizione => (Colors.blue, Icons.sync_rounded),
      StatoTrascrizione.completata => (
        Colors.green,
        Icons.check_circle_outline_rounded,
      ),
      StatoTrascrizione.errore => (Colors.red, Icons.error_outline_rounded),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colore.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icona, size: 14, color: colore),
          const SizedBox(width: 5),
          Text(
            stato.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colore,
            ),
          ),
        ],
      ),
    );
  }
}

/// Scelta del modello Whisper e della lingua, con download del modello.
class _ImpostazioniTrascrizioneSheet extends ConsumerStatefulWidget {
  const _ImpostazioniTrascrizioneSheet();

  @override
  ConsumerState<_ImpostazioniTrascrizioneSheet> createState() =>
      _ImpostazioniTrascrizioneSheetState();
}

class _ImpostazioniTrascrizioneSheetState
    extends ConsumerState<_ImpostazioniTrascrizioneSheet> {
  ModelloTrascrizione? _downloadInCorso;
  String? _erroreDownload;

  Future<void> _scarica(ModelloTrascrizione modello) async {
    setState(() {
      _downloadInCorso = modello;
      _erroreDownload = null;
    });
    try {
      await ref.read(trascrizioneEngineProvider).scaricaModello(modello);
    } catch (e) {
      if (mounted) {
        setState(() => _erroreDownload = 'Download non riuscito: $e');
      }
    } finally {
      if (mounted) setState(() => _downloadInCorso = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final engine = ref.watch(trascrizioneEngineProvider);
    final modelloScelto = ref.watch(modelloTrascrizioneProvider);
    final linguaScelta = ref.watch(linguaTrascrizioneProvider);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Trascrizione automatica',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            const Text(
              'La trascrizione avviene interamente sul telefono con '
              'Whisper: l\'audio non viene inviato a nessun server. Il '
              'modello si scarica una sola volta.',
            ),
            const SizedBox(height: 20),
            if (!engine.supportato)
              const Text(
                'Su questa piattaforma la trascrizione automatica non è '
                'disponibile: usa l\'app su iPhone o Android per trascrivere.',
              )
            else ...[
              Text(
                'Modello',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              for (final modello in ModelloTrascrizione.values)
                _rigaModello(modello, modello == modelloScelto),
              if (_erroreDownload != null) ...[
                const SizedBox(height: 8),
                Text(
                  _erroreDownload!,
                  style: const TextStyle(color: Colors.red),
                ),
              ],
              const SizedBox(height: 20),
              Text(
                'Lingua',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final lingua in Trascrizione.lingue)
                    ChoiceChip(
                      label: Text(lingua.label),
                      selected: linguaScelta == lingua.codice,
                      onSelected: (_) => ref
                          .read(linguaTrascrizioneProvider.notifier)
                          .imposta(lingua.codice),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _rigaModello(ModelloTrascrizione modello, bool scelto) {
    final engine = ref.read(trascrizioneEngineProvider);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: () =>
            ref.read(modelloTrascrizioneProvider.notifier).imposta(modello),
        leading: Icon(
          scelto
              ? Icons.radio_button_checked_rounded
              : Icons.radio_button_off_rounded,
          color: scelto ? _accent : null,
        ),
        title: Text(
          '${modello.label} · ${modello.descrizione}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: FutureBuilder<(bool, int)>(
          future: () async {
            final pronto = await engine.modelloPronto(modello);
            final dimensione = await engine.dimensioneModello(modello);
            return (pronto, dimensione);
          }(),
          builder: (context, snapshot) {
            if (!snapshot.hasData) return const Text('Verifica…');
            final (pronto, dimensione) = snapshot.data!;
            return Text(
              pronto
                  ? 'Scaricato (${formattaDimensione(dimensione)})'
                  : 'Da scaricare: ${formattaDimensione(dimensione)}',
            );
          },
        ),
        trailing: _downloadInCorso == modello
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : FutureBuilder<bool>(
                future: engine.modelloPronto(modello),
                builder: (context, snapshot) {
                  if (snapshot.data == true) {
                    return const Icon(
                      Icons.check_circle_rounded,
                      color: Colors.green,
                    );
                  }
                  return TextButton(
                    onPressed: _downloadInCorso == null
                        ? () => _scarica(modello)
                        : null,
                    child: const Text('Scarica'),
                  );
                },
              ),
      ),
    );
  }
}
