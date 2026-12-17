import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/libro.dart';
import '../providers/app_choice_provider.dart';
import '../providers/libri_provider.dart';
import '../services/libro_parser_service.dart';
import 'lettore_screen.dart';

const _accent = Color(0xFFD97706); // Ambra, colore del modulo.

const _estensioniLibri = [
  'epub',
  'pdf',
  'mobi',
  'azw3',
  'azw',
  'azw4',
  'fb2',
  'txt',
  'md',
  'markdown',
  'html',
  'htm',
  'docx',
  'odt',
  'rtf',
  'cbz',
  'cbr',
  'cb7',
];

class LibriScreen extends ConsumerStatefulWidget {
  const LibriScreen({super.key});

  @override
  ConsumerState<LibriScreen> createState() => _LibriScreenState();
}

class _LibriScreenState extends ConsumerState<LibriScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  bool _importInCorso = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Libro> _filtra(List<Libro> tutti) {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return tutti;
    return tutti.where((libro) {
      final testo = '${libro.titolo} ${libro.autore} ${libro.nomeFile}'
          .toLowerCase();
      return testo.contains(query);
    }).toList();
  }

  void _mostraMessaggio(String messaggio) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(messaggio)));
  }

  void _apriLettore(Libro libro) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => LettoreScreen(libro: libro),
      ),
    );
  }

  Future<void> _importaLibro() async {
    if (_importInCorso) return;
    final List<PlatformFile> files;
    try {
      files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: _estensioniLibri,
      );
    } catch (e) {
      _mostraMessaggio('Impossibile aprire il selettore di file: $e');
      return;
    }
    if (!mounted || files.isEmpty) return;
    final file = files.first;

    setState(() => _importInCorso = true);
    _dialogoProgressoAperto = true;
    final fase = ValueNotifier<String>('Lettura del file…');
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(color: _accent),
              const SizedBox(width: 20),
              Expanded(
                child: ValueListenableBuilder<String>(
                  valueListenable: fase,
                  builder: (context, testo, _) => Text(testo),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      final bytes = await _leggiByte(file);
      final impronta = improntaLibro(bytes);
      final libriEsistenti = ref.read(libriStreamProvider).value ?? const [];
      Libro? esistente;
      for (final libro in libriEsistenti) {
        if (libro.id == impronta) esistente = libro;
      }

      fase.value = 'Analisi del libro…';
      var analizzato = await _analizzaConPassword(bytes, file.name, impronta);
      if (analizzato == null) return; // Password annullata da Luca.

      fase.value = 'Salvataggio…';
      final servizioFile = ref.read(libroFileServiceProvider);
      final estensione = file.name.split('.').last.toLowerCase();
      await servizioFile.salva(impronta, estensione, bytes);

      final Libro libro;
      if (esistente != null) {
        libro = esistente;
        _mostraMessaggio(
          'Questo libro è già in libreria: riprendi da dove eri.',
        );
      } else {
        libro = Libro(
          id: impronta,
          titolo: analizzato.titolo,
          autore: analizzato.autore,
          formato: analizzato.formato,
          nomeFile: file.name,
          numeroParole: analizzato.contenuto.parole.length,
          numeroCapitoli: analizzato.contenuto.capitoli.length,
          numeroPagine: analizzato.numeroPagine,
          copertinaBase64: analizzato.copertinaBase64,
        );
        await ref.read(libriServiceProvider).salvaLibro(libro);
      }
      _chiudiDialogoProgresso();
      if (mounted) _apriLettore(libro);
    } on LibroDrmException catch (e) {
      _chiudiDialogoProgresso();
      _mostraDialogoErrore('Libro protetto da DRM', e.messaggio);
    } catch (e) {
      _chiudiDialogoProgresso();
      _mostraDialogoErrore(
        'Importazione non riuscita',
        'Non riesco a importare questo file.\n\nDettaglio: $e',
      );
    } finally {
      _chiudiDialogoProgresso();
      if (mounted) setState(() => _importInCorso = false);
    }
  }

  bool _dialogoProgressoAperto = false;

  void _chiudiDialogoProgresso() {
    if (!_dialogoProgressoAperto || !mounted) return;
    _dialogoProgressoAperto = false;
    Navigator.of(context, rootNavigator: true).pop();
  }

  Future<Uint8List> _leggiByte(PlatformFile file) => leggiByteFile(file);

  /// Analizza il libro; se è un PDF cifrato chiede la password e riprova.
  /// Restituisce null se Luca annulla la richiesta di password.
  Future<LibroAnalizzato?> _analizzaConPassword(
    Uint8List bytes,
    String nomeFile,
    String impronta,
  ) async {
    try {
      return await analizzaLibro(bytes, nomeFile);
    } on LibroPasswordException {
      if (!mounted) return null;
      final password = await _chiediPassword();
      if (password == null) return null;
      final analizzato = await analizzaLibro(
        bytes,
        nomeFile,
        password: password,
      );
      await salvaPasswordLibro(impronta, password);
      return analizzato;
    }
  }

  Future<String?> _chiediPassword() async {
    final controller = TextEditingController();
    final password = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('PDF protetto da password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Inserisci la password del PDF: verrà conservata nel '
              'portachiavi del dispositivo per le prossime aperture.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Password',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (valore) => Navigator.pop(dialogContext, valore),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Apri'),
          ),
        ],
      ),
    );
    controller.dispose();
    return password;
  }

  void _mostraDialogoErrore(String titolo, String messaggio) {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(titolo),
        content: Text(messaggio),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Ho capito'),
          ),
        ],
      ),
    );
  }

  Future<void> _eliminaLibro(Libro libro) async {
    final conferma = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminare il libro?'),
        content: Text(
          '"${libro.titolo}" verrà rimosso dalla libreria, con il suo '
          'progresso e i segnalibri. Il file originale fuori dall\'app '
          'non viene toccato.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (conferma != true || !mounted) return;
    final servizioFile = ref.read(libroFileServiceProvider);
    await servizioFile.elimina(riferimentoLibro(servizioFile, libro));
    await ref.read(libriServiceProvider).eliminaLibro(libro.id);
    ref.invalidate(contenutoLibroProvider(libro));
    ref.invalidate(byteLibroProvider(libro));
    _mostraMessaggio('Libro eliminato.');
  }

  void _mostraDettagli(Libro libro) {
    final aggiunto = libro.createdAt;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(libro.titolo),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (libro.autore.isNotEmpty) Text('Autore: ${libro.autore}'),
            Text('Formato: ${libro.formato.label}'),
            if (libro.numeroParole > 0)
              Text('Parole: ${_formattaNumero(libro.numeroParole)}'),
            if (libro.numeroCapitoli > 0)
              Text('Capitoli: ${libro.numeroCapitoli}'),
            if (libro.numeroPagine > 0) Text('Pagine: ${libro.numeroPagine}'),
            Text('File: ${libro.nomeFile}'),
            if (aggiunto != null)
              Text(
                'Aggiunto il ${aggiunto.day}/${aggiunto.month}/${aggiunto.year}',
              ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Chiudi'),
          ),
        ],
      ),
    );
  }

  String _formattaNumero(int numero) {
    final testo = numero.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < testo.length; i++) {
      if (i > 0 && (testo.length - i) % 3 == 0) buffer.write('.');
      buffer.write(testo[i]);
    }
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final libriAsync = ref.watch(libriStreamProvider);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Torna alla selezione',
          onPressed: () {
            ref.read(appChoiceProvider.notifier).setAppChoice(null);
          },
        ),
        title: const Text('Libri'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _importInCorso ? null : _importaLibro,
        backgroundColor: _accent,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Aggiungi libro'),
      ),
      body: libriAsync.when(
        loading: () => const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: _accent),
              SizedBox(height: 16),
              Text('Caricamento della libreria…'),
            ],
          ),
        ),
        error: (errore, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 48),
                const SizedBox(height: 16),
                const Text(
                  'Non riesco a caricare la libreria.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Dettaglio: $errore',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => ref.invalidate(libriStreamProvider),
                  child: const Text('Riprova'),
                ),
              ],
            ),
          ),
        ),
        data: (libri) => _corpoLibreria(libri),
      ),
    );
  }

  Widget _corpoLibreria(List<Libro> libri) {
    if (libri.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.menu_book_rounded,
                size: 72,
                color: _accent.withValues(alpha: 0.7),
              ),
              const SizedBox(height: 20),
              Text(
                'La tua libreria è vuota',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'Aggiungi un libro in EPUB, PDF, MOBI, AZW3, FB2 e altri '
                'formati: potrai leggerlo pagina per pagina oppure parola '
                'per parola a tutto schermo, per leggere più in fretta.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _importInCorso ? null : _importaLibro,
                icon: const Icon(Icons.add),
                label: const Text('Aggiungi il primo libro'),
              ),
            ],
          ),
        ),
      );
    }

    final filtrati = _filtra(libri);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            controller: _searchController,
            onChanged: (valore) => setState(() => _query = valore),
            decoration: InputDecoration(
              hintText: 'Cerca titolo o autore',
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
                borderRadius: BorderRadius.circular(14),
              ),
              isDense: true,
            ),
          ),
        ),
        Expanded(
          child: filtrati.isEmpty
              ? const Center(
                  child: Text('Nessun libro corrisponde alla ricerca.'),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  itemCount: filtrati.length,
                  itemBuilder: (context, indice) =>
                      _schedaLibro(filtrati[indice]),
                ),
        ),
      ],
    );
  }

  Widget _schedaLibro(Libro libro) {
    final copertina = byteCopertina(libro);
    final percentuale = (libro.percentuale * 100).round();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => _apriLettore(libro),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _copertina(libro, copertina),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      libro.titolo,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (libro.autore.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        libro.autore,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _chip(libro.formato.label),
                        const SizedBox(width: 8),
                        _statoLettura(libro, percentuale),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: libro.percentuale,
                        minHeight: 6,
                        color: _accent,
                        backgroundColor: _accent.withValues(alpha: 0.15),
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Opzioni del libro',
                onSelected: (scelta) {
                  if (scelta == 'dettagli') _mostraDettagli(libro);
                  if (scelta == 'elimina') _eliminaLibro(libro);
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'dettagli', child: Text('Dettagli')),
                  PopupMenuItem(value: 'elimina', child: Text('Elimina')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _copertina(Libro libro, List<int>? copertina) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 56,
        height: 80,
        child: copertina != null
            ? Image.memory(
                Uint8List.fromList(copertina),
                fit: BoxFit.cover,
                errorBuilder: (context, _, _) => _copertinaVuota(libro),
              )
            : _copertinaVuota(libro),
      ),
    );
  }

  Widget _copertinaVuota(Libro libro) {
    final iniziali = libro.titolo
        .split(RegExp(r'\s+'))
        .where((parola) => parola.isNotEmpty)
        .take(2)
        .map((parola) => parola[0].toUpperCase())
        .join();
    return Container(
      color: _accent.withValues(alpha: 0.18),
      alignment: Alignment.center,
      child: Text(
        iniziali.isEmpty ? '?' : iniziali,
        style: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.bold,
          color: _accent,
        ),
      ),
    );
  }

  Widget _chip(String testo) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: _accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        testo,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: _accent,
        ),
      ),
    );
  }

  Widget _statoLettura(Libro libro, int percentuale) {
    final String testo;
    if (libro.finito) {
      testo = 'Finito';
    } else if (!libro.iniziato) {
      testo = 'Non iniziato';
    } else {
      testo = 'Letto al $percentuale%';
    }
    return Text(testo, style: Theme.of(context).textTheme.bodySmall);
  }
}
