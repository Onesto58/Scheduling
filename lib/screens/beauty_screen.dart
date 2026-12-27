import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../models/prodotto_beauty.dart';
import '../providers/app_choice_provider.dart';
import '../providers/beauty_provider.dart';
import '../providers/theme_provider.dart';
import 'beauty_prodotto_form.dart';

/// Modulo Beauty: cosmetici con scadenze PAO, dentro Scheduling.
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

/// Blu, colore del modulo Beauty (come l'arancione di Bobine).
const _accent = Color(0xFF1E8FE8);

class _BeautyScreenState extends ConsumerState<BeautyScreen> {
  final _ricercaController = TextEditingController();
  String _ricerca = '';
  String? _marcaFiltro;
  String? _categoriaFiltro;
  bool _mostraTerminati = false;
  String? _profiloId;
  String? _profiloNome;
  bool _creazioneProfiliAvviata = false;
  String? _erroreCreazioneProfili;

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
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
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

  /// Se la collezione profili è vuota (prima apertura in assoluto) i
  /// tre profili vengono creati da soli, vuoti, e il modulo parte
  /// già pronto.
  void _creaProfiliSeVuoti() {
    if (_creazioneProfiliAvviata) return;
    _creazioneProfiliAvviata = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await ref.read(beautyServiceProvider).creaProfiliVuoti();
      } catch (e) {
        if (mounted) {
          setState(() => _erroreCreazioneProfili = '$e');
        }
      }
    });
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
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'I tuoi prodotti',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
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
            : const Text('Beauty'),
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
          ? FloatingActionButton.extended(
              backgroundColor: _accent,
              foregroundColor: Colors.white,
              onPressed: () => _apriForm(),
              icon: const Icon(Icons.add),
              label: const Text('Aggiungi prodotto'),
            )
          : null,
      body: profiliAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (errore, _) => _schermataErrore(_messaggioErrore(errore)),
        data: (profili) {
          if (profili.isEmpty) return _schermataProfiliVuoti();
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

  Widget _schermataProfiliVuoti() {
    if (_erroreCreazioneProfili != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Creazione dei profili non riuscita.\n'
                '$_erroreCreazioneProfili',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => setState(() {
                  _erroreCreazioneProfili = null;
                  _creazioneProfiliAvviata = false;
                }),
                child: const Text('Riprova'),
              ),
            ],
          ),
        ),
      );
    }
    _creaProfiliSeVuoti();
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Preparazione dei profili…'),
        ],
      ),
    );
  }

  Widget _schermataProfili(List<ProfiloBeauty> profili) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: _accent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(
                      Icons.auto_awesome,
                      color: Colors.white,
                      size: 26,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Beauty Shelf Life',
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  'Chi sta utilizzando l\'app?',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                for (final profilo in profili) ...[
                  Card(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _selezionaProfilo(profilo),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: Row(
                          children: [
                            const CircleAvatar(
                              radius: 22,
                              backgroundColor: _accent,
                              foregroundColor: Colors.white,
                              child: Icon(Icons.person_outline, size: 22),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                profilo.nome,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            Icon(
                              Icons.chevron_right,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        ),
      ],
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
    final statistiche = statisticheBeauty(prodottiProfilo, adesso);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _dashboard(statistiche),
                if (statistiche.inScadenzaEntro7Giorni.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _bannerScadenze(statistiche),
                ],
                const SizedBox(height: 14),
                TextField(
                  controller: _ricercaController,
                  onChanged: (valore) => setState(() => _ricerca = valore),
                  decoration: InputDecoration(
                    hintText: 'Cerca prodotti...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _ricerca.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () => setState(() {
                              _ricerca = '';
                              _ricercaController.clear();
                            }),
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (filtri.marche.isNotEmpty) ...[
                      _chipFiltro(
                        etichetta: marcaFiltro ?? 'Marca',
                        selezionato: marcaFiltro != null,
                        onTap: () => _scegliFiltro(
                          titolo: 'Marca',
                          tutteLabel: 'Tutte le marche',
                          valori: filtri.marche,
                          selezionato: marcaFiltro,
                          onScelta: (valore) =>
                              setState(() => _marcaFiltro = valore),
                        ),
                      ),
                    ],
                    if (filtri.categorie.isNotEmpty) ...[
                      _chipFiltro(
                        etichetta: categoriaFiltro ?? 'Categoria',
                        selezionato: categoriaFiltro != null,
                        onTap: () => _scegliFiltro(
                          titolo: 'Categoria',
                          tutteLabel: 'Tutte le categorie',
                          valori: filtri.categorie,
                          selezionato: categoriaFiltro,
                          onScelta: (valore) =>
                              setState(() => _categoriaFiltro = valore),
                        ),
                      ),
                    ],
                    FilterChip(
                      label: const Text('Mostra terminati'),
                      selected: _mostraTerminati,
                      onSelected: (valore) {
                        ref
                            .read(sharedPreferencesProvider)
                            .setBool(_chiaveMostraTerminati, valore);
                        setState(() => _mostraTerminati = valore);
                      },
                    ),
                    if (filtriAttivi) ...[
                      ActionChip(
                        avatar: const Icon(Icons.close, size: 16),
                        label: const Text('Rimuovi filtri'),
                        onPressed: () => setState(() {
                          _marcaFiltro = null;
                          _categoriaFiltro = null;
                          _ricerca = '';
                          _ricercaController.clear();
                        }),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                if (visibili.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Column(
                      children: [
                        Icon(
                          Icons.inventory_2_outlined,
                          size: 44,
                          color: _accent.withValues(alpha: 0.6),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Nessun prodotto',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          prodottiProfilo.isEmpty
                              ? 'Tocca "Aggiungi prodotto" per registrare '
                                    'il primo cosmetico.'
                              : 'Nessun prodotto corrisponde a ricerca '
                                    'e filtri.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  )
                else
                  for (final prodotto in visibili) ...[
                    _cardProdotto(prodotto, adesso),
                    const SizedBox(height: 10),
                  ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _chipFiltro({
    required String etichetta,
    required bool selezionato,
    required VoidCallback onTap,
  }) {
    return FilterChip(
      label: Text(etichetta),
      avatar: const Icon(Icons.arrow_drop_down, size: 18),
      showCheckmark: false,
      selected: selezionato,
      onSelected: (_) => onTap(),
    );
  }

  /// Scelta marca/categoria in un foglio dal basso, con voci di
  /// dimensione normale invece del menu a tendina.
  Future<void> _scegliFiltro({
    required String titolo,
    required String tutteLabel,
    required List<String> valori,
    required String? selezionato,
    required ValueChanged<String?> onScelta,
  }) async {
    final scelta = await showModalBottomSheet<({bool scelto, String? valore})>(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) {
        Widget voce(String etichetta, String? valore) {
          final attiva = selezionato == valore;
          return ListTile(
            dense: true,
            title: Text(etichetta),
            trailing: attiva
                ? const Icon(Icons.check, color: _accent, size: 20)
                : null,
            onTap: () =>
                Navigator.pop(sheetContext, (scelto: true, valore: valore)),
          );
        }

        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.7,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                child: Text(
                  titolo,
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 12),
                  children: [
                    voce(tutteLabel, null),
                    for (final valore in valori) voce(valore, valore),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
    if (scelta != null && scelta.scelto) onScelta(scelta.valore);
  }

  Widget _dashboard(StatisticheBeauty statistiche) {
    final celle = <(IconData, String, int, Color)>[
      (Icons.inventory_2_outlined, 'Totale', statistiche.totale, _accent),
      (Icons.lock_open_outlined, 'Aperti', statistiche.aperti, _accent),
      (Icons.auto_awesome_outlined, 'Nuovi', statistiche.nuovi, _accent),
      (
        Icons.warning_amber_rounded,
        'Scaduti',
        statistiche.scaduti,
        statistiche.scaduti > 0 ? Theme.of(context).colorScheme.error : _accent,
      ),
    ];

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        child: Row(
          children: [
            for (final (icona, etichetta, valore, colore) in celle)
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icona, color: colore, size: 20),
                    const SizedBox(height: 4),
                    Text(
                      '$valore',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: colore == _accent ? null : colore,
                      ),
                    ),
                    Text(
                      etichetta,
                      style: const TextStyle(fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _bannerScadenze(StatisticheBeauty statistiche) {
    const arancione = Color(0xFFF59E0B);
    final inScadenza = statistiche.inScadenzaEntro7Giorni;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: arancione.withValues(alpha: 0.10),
        border: Border.all(color: arancione.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: arancione,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  inScadenza.length == 1
                      ? '1 prodotto scade entro 7 giorni'
                      : '${inScadenza.length} prodotti scadono '
                            'entro 7 giorni',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final prodotto in inScadenza.take(3))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      prodotto.nome,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  Text(
                    prodotto.giorniRimanenti(DateTime.now()) == 0
                        ? 'Scade oggi!'
                        : '${prodotto.giorniRimanenti(DateTime.now())} giorni',
                    style: const TextStyle(
                      color: arancione,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          if (inScadenza.length > 3)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '+${inScadenza.length - 3} altri prodotti',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  Widget _cardProdotto(ProdottoBeauty prodotto, DateTime adesso) {
    final formatoData = DateFormat('dd MMM yyyy', 'it_IT');
    final scadenza = prodotto.scadenzaCalcolata;
    final stato = prodotto.statoScadenza(adesso);
    final giorni = prodotto.giorniRimanenti(adesso);
    final attenuata = prodotto.nonPiuUtilizzato || prodotto.finito;

    return Dismissible(
      key: ValueKey('beauty-${prodotto.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => _confermaEliminazione(prodotto),
      background: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.error,
          borderRadius: BorderRadius.circular(20),
        ),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete_outline, color: Colors.white, size: 24),
      ),
      child: Opacity(
        opacity: attenuata ? 0.65 : 1,
        child: Card(
          clipBehavior: Clip.antiAlias,
          margin: EdgeInsets.zero,
          child: InkWell(
            onTap: () => _apriForm(prodotto),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: prodotto.fotoBase64 != null
                            ? Image.memory(
                                base64Decode(prodotto.fotoBase64!),
                                fit: BoxFit.cover,
                                cacheWidth: 192,
                                gaplessPlayback: true,
                              )
                            : Icon(
                                Icons.inventory_2_outlined,
                                size: 26,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 1),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.55),
                            borderRadius: const BorderRadius.only(
                              bottomLeft: Radius.circular(12),
                              bottomRight: Radius.circular(12),
                            ),
                          ),
                          child: Text(
                            prodotto.aperto ? 'Aperto' : 'Nuovo',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 10,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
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
                                      fontSize: 15,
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
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 32,
                              ),
                              onPressed: () => _apriForm(prodotto),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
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
                                'Non più utilizzato',
                                Theme.of(context).colorScheme.error,
                              ),
                            if (prodotto.apertoIl != null)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.calendar_month_outlined,
                                    size: 13,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    formatoData.format(prodotto.apertoIl!),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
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
                                    children: [
                                      _badgeStato(
                                        'Scaduto',
                                        const Color(0xFF737373),
                                      ),
                                      const Spacer(),
                                      Text(
                                        '${prodotto.quantitaRimasta}% rimasto',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(999),
                                    child: LinearProgressIndicator(
                                      value: prodotto.quantitaRimasta! / 100,
                                      minHeight: 5,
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
                            Wrap(
                              spacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _badgeStato(
                                  '$giorni giorni',
                                  _coloreStato(stato),
                                ),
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
      child: Text(testo, style: TextStyle(fontSize: 11, color: colore)),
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
}
