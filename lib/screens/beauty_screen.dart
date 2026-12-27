import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../models/prodotto_beauty.dart';
import '../providers/app_choice_provider.dart';
import '../providers/beauty_provider.dart';
import '../providers/theme_provider.dart';
import 'beauty_prodotto_form.dart';

/// Modulo Beauty: replica di Beauty Shelf Life dentro Scheduling.
///
/// Prima si sceglie il profilo (Luca, Lory, Fede; la scelta resta
/// salvata sul dispositivo e si riapre da sola), poi si vedono i suoi
/// prodotti ordinati per scadenza, con ricerca, filtri, dashboard e
/// avviso per le scadenze entro 7 giorni. Dati e foto su Firestore.
class BeautyScreen extends ConsumerStatefulWidget {
  const BeautyScreen({super.key});

  @override
  ConsumerState<BeautyScreen> createState() => _BeautyScreenState();
}

const _chiaveProfiloId = 'beauty_profilo_id';
const _chiaveProfiloNome = 'beauty_profilo_nome';
const _chiaveMostraTerminati = 'beauty_mostra_terminati';

/// Blu-ciano del gradiente della vecchia app.
const _primario = Color(0xFF1E8FE8);
const _ciano = Color(0xFF2BB3E0);

class _BeautyScreenState extends ConsumerState<BeautyScreen> {
  final _ricercaController = TextEditingController();
  String _ricerca = '';
  String? _marcaFiltro;
  String? _categoriaFiltro;
  bool _mostraTerminati = false;
  String? _profiloId;
  String? _profiloNome;
  bool _importInCorso = false;

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(sharedPreferencesProvider);
    _profiloId = prefs.getString(_chiaveProfiloId);
    _profiloNome = prefs.getString(_chiaveProfiloNome);
    _mostraTerminati = prefs.getBool(_chiaveMostraTerminati) ?? false;
  }

  @override
  void dispose() {
    _ricercaController.dispose();
    super.dispose();
  }

  void _selezionaProfilo(ProfiloBeauty profilo) {
    final prefs = ref.read(sharedPreferencesProvider);
    prefs.setString(_chiaveProfiloId, profilo.id);
    prefs.setString(_chiaveProfiloNome, profilo.nome);
    setState(() {
      _profiloId = profilo.id;
      _profiloNome = profilo.nome;
      _marcaFiltro = null;
      _categoriaFiltro = null;
      _ricerca = '';
      _ricercaController.clear();
    });
  }

  void _cambiaUtente() {
    final prefs = ref.read(sharedPreferencesProvider);
    prefs.remove(_chiaveProfiloId);
    prefs.remove(_chiaveProfiloNome);
    setState(() {
      _profiloId = null;
      _profiloNome = null;
    });
  }

  void _apriForm([ProdottoBeauty? prodotto]) {
    final profiloId = _profiloId;
    if (profiloId == null) return;
    showDialog<void>(
      context: context,
      builder: (context) =>
          BeautyProdottoForm(profiloId: profiloId, prodotto: prodotto),
    );
  }

  Future<void> _elimina(ProdottoBeauty prodotto) async {
    try {
      await ref.read(beautyServiceProvider).eliminaProdotto(prodotto.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Prodotto eliminato con successo!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Errore durante l\'eliminazione del prodotto: $e'),
          ),
        );
      }
    }
  }

  Future<bool> _confermaEliminazione(ProdottoBeauty prodotto) async {
    final conferma = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Conferma eliminazione'),
        content: Text(
          'Sei sicuro di voler eliminare "${prodotto.nome}"? '
          'Questa azione non può essere annullata.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (conferma == true) {
      await _elimina(prodotto);
      return true;
    }
    return false;
  }

  /// Importazione una tantum dei dati della vecchia app dal file JSON
  /// preparato per Luca (profili, prodotti e foto incorporate).
  Future<void> _importaDaFile() async {
    if (_importInCorso) return;
    final List<PlatformFile> files;
    try {
      files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
    } catch (e) {
      _mostraMessaggio('Impossibile aprire il selettore di file: $e');
      return;
    }
    if (!mounted || files.isEmpty) return;
    final buffer = BytesBuilder(copy: false);
    await for (final pezzo in files.first.readAsByteStream()) {
      buffer.add(pezzo);
    }
    final bytes = buffer.takeBytes();
    if (!mounted) return;

    setState(() => _importInCorso = true);
    try {
      final dati = parseImportBeauty(utf8.decode(bytes));
      final conteggi = await ref.read(beautyServiceProvider).importa(dati);
      if (!mounted) return;
      final dettaglio = conteggi.entries
          .map((voce) => '${voce.key}: ${voce.value}')
          .join(', ');
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Importazione completata'),
          content: Text(
            'Prodotti importati su Firestore e verificati.\n$dettaglio.\n\n'
            'Ora puoi scegliere il profilo: i dati sono tutti dentro '
            'Scheduling e la vecchia app non serve più.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Ok'),
            ),
          ],
        ),
      );
    } on FormatException catch (e) {
      _mostraMessaggio(e.message);
    } catch (e) {
      _mostraMessaggio('Importazione non riuscita: $e');
    } finally {
      if (mounted) setState(() => _importInCorso = false);
    }
  }

  Future<void> _iniziaDaZero() async {
    if (_importInCorso) return;
    setState(() => _importInCorso = true);
    try {
      await ref.read(beautyServiceProvider).creaProfiliVuoti();
    } catch (e) {
      _mostraMessaggio('Creazione profili non riuscita: $e');
    } finally {
      if (mounted) setState(() => _importInCorso = false);
    }
  }

  void _mostraMessaggio(String messaggio) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(messaggio)));
  }

  String _messaggioErrore(Object errore) {
    if (errore is FirebaseException && errore.code == 'permission-denied') {
      return 'Firestore ha negato l\'accesso ai dati Beauty. '
          'Controlla di essere entrato con il tuo account: le regole '
          'permettono lettura e scrittura solo a te.';
    }
    return 'Errore nel caricamento dei prodotti.\n$errore';
  }

  @override
  Widget build(BuildContext context) {
    final isDarkMode = ref.watch(themeProvider) == ThemeMode.dark;
    final profiliAsync = ref.watch(beautyProfiliStreamProvider);
    final prodottiAsync = ref.watch(beautyProdottiStreamProvider);
    final profiloSelezionato = _profiloId != null;

    return Scaffold(
      appBar: AppBar(
        leading: profiloSelezionato
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Cambia utente',
                onPressed: _cambiaUtente,
              )
            : IconButton(
                icon: const Icon(Icons.apps_rounded),
                tooltip: 'Cambia applicazione',
                onPressed: () {
                  ref.read(appChoiceProvider.notifier).setAppChoice(null);
                },
              ),
        title: profiloSelezionato
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'I tuoi prodotti',
                    style: GoogleFonts.playfairDisplay(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (_profiloNome != null)
                    Text(
                      _profiloNome!,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              )
            : Text(
                'Beauty',
                style: GoogleFonts.playfairDisplay(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
        actions: [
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
      floatingActionButton: profiloSelezionato
          ? FloatingActionButton(
              backgroundColor: _primario,
              foregroundColor: Colors.white,
              tooltip: 'Aggiungi prodotto',
              onPressed: () => _apriForm(),
              child: const Icon(Icons.add),
            )
          : null,
      body: profiliAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (errore, _) => _schermataErrore(_messaggioErrore(errore)),
        data: (profili) {
          if (profili.isEmpty) return _schermataImportazione();
          if (!profiloSelezionato ||
              !profili.any((profilo) => profilo.id == _profiloId)) {
            return _schermataProfili(profili);
          }
          return prodottiAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (errore, _) => _schermataErrore(_messaggioErrore(errore)),
            data: (tutti) => _schermataProdotti(
              tutti.where((p) => p.profiloId == _profiloId).toList(),
            ),
          );
        },
      ),
    );
  }

  Widget _schermataErrore(String messaggio) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(messaggio, textAlign: TextAlign.center),
      ),
    );
  }

  /// Prima apertura, collezione vuota: importazione una tantum dal file
  /// preparato, oppure partenza da zero con i tre profili vuoti.
  Widget _schermataImportazione() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [_primario, _ciano],
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.auto_awesome,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Beauty Shelf Life',
                style: GoogleFonts.playfairDisplay(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'Per portare qui i prodotti della vecchia app, importa '
                'il file preparato per te (profili, prodotti e foto). '
                'Succede una volta sola: poi i dati vivono su Firestore, '
                'dentro Scheduling.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _importInCorso ? null : _importaDaFile,
                icon: _importInCorso
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.file_upload_outlined),
                label: const Text('Importa i dati da file'),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: _importInCorso ? null : _iniziaDaZero,
                child: const Text(
                  'Inizia da zero con i profili Luca, Lory e Fede',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _schermataProfili(List<ProfiloBeauty> profili) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [_primario, _ciano],
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.auto_awesome,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Beauty Shelf Life',
                style: GoogleFonts.playfairDisplay(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Chi sta utilizzando l\'app?',
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              for (final profilo in profili) ...[
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _selezionaProfilo(profilo),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Column(
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [_primario, _ciano],
                              ),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.person_outline,
                              color: Colors.white,
                              size: 32,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            profilo.nome,
                            style: GoogleFonts.playfairDisplay(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _schermataProdotti(List<ProdottoBeauty> prodottiProfilo) {
    final adesso = DateTime.now();
    final ordinati = ordinaPerScadenza(prodottiProfilo, adesso);
    final filtri = marcheECategorie(prodottiProfilo);
    // Se la marca/categoria scelta non esiste più, il filtro si azzera.
    final marcaFiltro = filtri.marche.contains(_marcaFiltro)
        ? _marcaFiltro
        : null;
    final categoriaFiltro = filtri.categorie.contains(_categoriaFiltro)
        ? _categoriaFiltro
        : null;
    final visibili = filtraProdotti(
      ordinati,
      ricerca: _ricerca,
      marca: marcaFiltro,
      categoria: categoriaFiltro,
      mostraTerminati: _mostraTerminati,
    );
    final filtriAttivi =
        marcaFiltro != null || categoriaFiltro != null || _ricerca.isNotEmpty;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _ricercaController,
                  onChanged: (valore) => setState(() => _ricerca = valore),
                  decoration: InputDecoration(
                    hintText: 'Cerca prodotti...',
                    prefixIcon: const Icon(Icons.search),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    isDense: true,
                  ),
                ),
                if (filtri.marche.isNotEmpty ||
                    filtri.categorie.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Icon(Icons.filter_list, size: 18),
                      if (filtri.marche.isNotEmpty)
                        DropdownButton<String?>(
                          value: marcaFiltro,
                          hint: const Text('Marca'),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('Tutte le marche'),
                            ),
                            for (final marca in filtri.marche)
                              DropdownMenuItem<String?>(
                                value: marca,
                                child: Text(marca),
                              ),
                          ],
                          onChanged: (valore) =>
                              setState(() => _marcaFiltro = valore),
                        ),
                      if (filtri.categorie.isNotEmpty)
                        DropdownButton<String?>(
                          value: categoriaFiltro,
                          hint: const Text('Categoria'),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('Tutte le categorie'),
                            ),
                            for (final categoria in filtri.categorie)
                              DropdownMenuItem<String?>(
                                value: categoria,
                                child: Text(categoria),
                              ),
                          ],
                          onChanged: (valore) =>
                              setState(() => _categoriaFiltro = valore),
                        ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Switch(
                            value: _mostraTerminati,
                            onChanged: (valore) {
                              ref
                                  .read(sharedPreferencesProvider)
                                  .setBool(_chiaveMostraTerminati, valore);
                              setState(() => _mostraTerminati = valore);
                            },
                          ),
                          const Text('Mostra prodotti terminati'),
                        ],
                      ),
                      if (filtriAttivi)
                        TextButton.icon(
                          onPressed: () => setState(() {
                            _marcaFiltro = null;
                            _categoriaFiltro = null;
                            _ricerca = '';
                            _ricercaController.clear();
                          }),
                          icon: const Icon(Icons.close, size: 16),
                          label: const Text('Rimuovi filtri'),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                if (visibili.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Column(
                      children: [
                        Icon(
                          Icons.inventory_2_outlined,
                          size: 48,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Nessun prodotto',
                          style: GoogleFonts.playfairDisplay(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Aggiungi il tuo primo cosmetico per iniziare '
                          'a tracciare le scadenze',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  )
                else
                  for (final prodotto in visibili) ...[
                    _cardProdotto(prodotto, adesso),
                    const SizedBox(height: 12),
                  ],
                const SizedBox(height: 16),
                Text(
                  'Dashboard',
                  style: GoogleFonts.playfairDisplay(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                _dashboard(statisticheBeauty(prodottiProfilo, adesso)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _cardProdotto(ProdottoBeauty prodotto, DateTime adesso) {
    final formatoData = DateFormat('dd MMM yyyy', 'it_IT');
    final scadenza = prodotto.scadenzaCalcolata;
    final stato = prodotto.statoScadenza(adesso);
    final giorni = prodotto.giorniRimanenti(adesso);

    return Dismissible(
      key: ValueKey('beauty-${prodotto.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => _confermaEliminazione(prodotto),
      background: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.error,
          borderRadius: BorderRadius.circular(16),
        ),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete_outline, color: Colors.white, size: 28),
      ),
      child: Card(
        clipBehavior: Clip.antiAlias,
        margin: EdgeInsets.zero,
        child: InkWell(
          onTap: () => _apriForm(prodotto),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Foto con badge Aperto/Nuovo
                Stack(
                  children: [
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        color: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHighest,
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(8),
                          topRight: Radius.circular(8),
                          bottomLeft: Radius.circular(8),
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: prodotto.fotoBase64 != null
                          ? Image.memory(
                              base64Decode(prodotto.fotoBase64!),
                              fit: BoxFit.cover,
                              cacheWidth: 240,
                              gaplessPlayback: true,
                            )
                          : Icon(
                              prodotto.aperto
                                  ? Icons.inventory_2_outlined
                                  : Icons.inventory_outlined,
                              size: 32,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHighest,
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(6),
                          ),
                        ),
                        child: Text(
                          prodotto.aperto ? 'Aperto' : 'Nuovo',
                          style: const TextStyle(fontSize: 10),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  prodotto.nome,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (prodotto.marca != null &&
                                    prodotto.marca!.isNotEmpty)
                                  Text(
                                    prodotto.marca!,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            tooltip: 'Modifica',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _apriForm(prodotto),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (prodotto.categoria != null &&
                              prodotto.categoria!.isNotEmpty)
                            _badge(
                              prodotto.categoria!,
                              Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          if (prodotto.nonPiuUtilizzato)
                            _badge(
                              'Prodotto non più utilizzato',
                              Theme.of(context).colorScheme.error,
                            ),
                          if (prodotto.apertoIl != null)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.calendar_month_outlined,
                                  size: 14,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  formatoData.format(prodotto.apertoIl!),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                        ],
                      ),
                      if (scadenza != null && stato != null) ...[
                        const SizedBox(height: 8),
                        if (stato == StatoScadenza.scaduto)
                          if (prodotto.finito)
                            _badgeStato(
                              'Finito',
                              const Color(0xFF16A34A),
                              icona: Icons.check_circle_outline,
                            )
                          else if (prodotto.quantitaRimasta != null)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    _badgeStato(
                                      'Scaduto',
                                      const Color(0xFF737373),
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.speed_outlined,
                                          size: 14,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '${prodotto.quantitaRimasta}% rimasto',
                                          style: Theme.of(
                                            context,
                                          ).textTheme.bodySmall,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: LinearProgressIndicator(
                                    value: prodotto.quantitaRimasta! / 100,
                                    minHeight: 6,
                                    color: const Color(0xFFF59E0B),
                                    backgroundColor: Theme.of(
                                      context,
                                    ).colorScheme.surfaceContainerHighest,
                                  ),
                                ),
                              ],
                            )
                          else
                            _badgeStato('Scaduto', const Color(0xFF737373))
                        else
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _badgeStato(
                                '$giorni giorni',
                                _coloreStato(stato),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Scade il ${formatoData.format(scadenza)}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                      ],
                      if (scadenza == null && !prodotto.aperto) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Apri il prodotto per calcolare la scadenza',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(fontStyle: FontStyle.italic),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color _coloreStato(StatoScadenza stato) {
    return switch (stato) {
      StatoScadenza.sicuro => const Color(0xFF16A34A),
      StatoScadenza.attenzione => const Color(0xFFF59E0B),
      StatoScadenza.pericolo => const Color(0xFFEF4444),
      StatoScadenza.scaduto => const Color(0xFF737373),
    };
  }

  Widget _badge(String testo, Color colore) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: colore.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(testo, style: TextStyle(fontSize: 10, color: colore)),
    );
  }

  Widget _badgeStato(String testo, Color colore, {IconData? icona}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colore.withValues(alpha: 0.10),
        border: Border.all(color: colore.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icona != null) ...[
            Icon(icona, size: 13, color: colore),
            const SizedBox(width: 4),
          ],
          Text(
            testo,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: colore,
            ),
          ),
        ],
      ),
    );
  }

  Widget _dashboard(StatisticheBeauty statistiche) {
    final celle = <(IconData, String, int, Color)>[
      (Icons.auto_awesome, 'Totale', statistiche.totale, Colors.grey),
      (Icons.inventory_2_outlined, 'Aperti', statistiche.aperti, _primario),
      (Icons.inventory_outlined, 'Nuovi', statistiche.nuovi, _ciano),
      (
        Icons.cancel_outlined,
        'Scaduti',
        statistiche.scaduti,
        Theme.of(context).colorScheme.error,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 2.4,
          children: [
            for (final (icona, etichetta, valore, colore) in celle)
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: colore.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(icona, color: colore, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$valore',
                            style: GoogleFonts.playfairDisplay(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            etichetta,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (statistiche.inScadenzaEntro7Giorni.isNotEmpty) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFF59E0B).withValues(alpha: 0.10),
              border: Border.all(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.20),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.warning_amber_rounded,
                        color: Color(0xFFF59E0B),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Attenzione!',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            statistiche.inScadenzaEntro7Giorni.length == 1
                                ? '1 prodotto scade entro 7 giorni'
                                : '${statistiche.inScadenzaEntro7Giorni.length} '
                                      'prodotti scadono entro 7 giorni',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (final prodotto in statistiche.inScadenzaEntro7Giorni.take(
                  3,
                )) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(
                        context,
                      ).colorScheme.surface.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            prodotto.nome,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w500),
                          ),
                        ),
                        Text(
                          prodotto.giorniRimanenti(DateTime.now()) == 0
                              ? 'Scade oggi!'
                              : '${prodotto.giorniRimanenti(DateTime.now())} giorni',
                          style: const TextStyle(
                            color: Color(0xFFF59E0B),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (statistiche.inScadenzaEntro7Giorni.length > 3)
                  Center(
                    child: Text(
                      '+${statistiche.inScadenzaEntro7Giorni.length - 3} '
                      'altri prodotti',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
