import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../models/bobina.dart';
import '../providers/app_choice_provider.dart';
import '../providers/bobine_provider.dart';
import '../providers/theme_provider.dart';

const _accent = Color(0xFFF97316); // Arancione, colore del modulo Bobine.

class BobineScreen extends ConsumerStatefulWidget {
  const BobineScreen({super.key});

  @override
  ConsumerState<BobineScreen> createState() => _BobineScreenState();
}

class _BobineScreenState extends ConsumerState<BobineScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  String? _materialeFiltro;
  bool _mostraFinite = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Bobina> _filtra(List<Bobina> tutte) {
    final query = _query.trim().toLowerCase();
    return tutte.where((bobina) {
      if (!_mostraFinite && bobina.stato == StatoBobina.finita) return false;
      if (_materialeFiltro != null && bobina.materiale != _materialeFiltro) {
        return false;
      }
      if (query.isEmpty) return true;
      final testo =
          '${bobina.marca} ${bobina.materiale} ${bobina.coloreNome} '
                  '${bobina.posizione} ${bobina.note}'
              .toLowerCase();
      return testo.contains(query);
    }).toList();
  }

  Future<void> _salva(Bobina bobina) async {
    await ref.read(bobineServiceProvider).saveBobina(bobina);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Bobina salvata: ${bobina.titolo}')),
      );
    }
  }

  void _apriForm([Bobina? bobina]) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _BobinaFormSheet(bobina: bobina, onSave: _salva),
    );
  }

  Future<void> _scalaGrammi(Bobina bobina) async {
    final controller = TextEditingController();
    final grammi = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Scala grammi usati'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${bobina.titolo} ${bobina.coloreNome}\n'
              'Rimanenti: ${bobina.pesoRimanenteG} g',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Grammi usati nella stampa',
                suffixText: 'g',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () {
              final valore = int.tryParse(controller.text.trim());
              if (valore != null && valore > 0) {
                Navigator.pop(context, valore);
              }
            },
            child: const Text('Scala'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (grammi == null) return;

    try {
      await ref.read(bobineServiceProvider).registraUtilizzo(bobina, grammi);
      if (mounted) {
        final rimasti = (bobina.pesoRimanenteG - grammi).clamp(
          0,
          bobina.pesoInizialeG,
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              rimasti == 0
                  ? 'Bobina finita: ${bobina.titolo}'
                  : 'Scalati $grammi g, ne restano $rimasti g',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Errore: $e')));
      }
    }
  }

  Future<void> _duplica(Bobina bobina) async {
    // Utile quando si compra una seconda bobina identica.
    final copia = bobina.copyWith(
      id: '',
      pesoRimanenteG: bobina.pesoInizialeG,
      stato: StatoBobina.nuova,
      createdAt: DateTime.now(),
    );
    try {
      await _salva(copia);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Errore: $e')));
      }
    }
  }

  Future<void> _elimina(Bobina bobina) async {
    final conferma = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminare la bobina?'),
        content: Text(
          '${bobina.titolo} ${bobina.coloreNome} verrà rimossa '
          'dall\'inventario.',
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
      await ref.read(bobineServiceProvider).deleteBobina(bobina.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Bobina eliminata: ${bobina.titolo}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Errore: $e')));
      }
    }
  }

  String _formattaPeso(int grammi) {
    if (grammi >= 1000) {
      final kg = (grammi / 1000).toStringAsFixed(2).replaceAll('.', ',');
      return '$kg kg';
    }
    return '$grammi g';
  }

  @override
  Widget build(BuildContext context) {
    final isDarkMode = ref.watch(themeProvider) == ThemeMode.dark;
    final bobineAsync = ref.watch(bobineStreamProvider);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.apps_rounded),
          tooltip: 'Cambia applicazione',
          onPressed: () {
            ref.read(appChoiceProvider.notifier).setAppChoice(null);
          },
        ),
        title: const Text('Bobine'),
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
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: _accent,
        foregroundColor: Colors.white,
        onPressed: () => _apriForm(),
        icon: const Icon(Icons.add),
        label: const Text('Aggiungi bobina'),
      ),
      body: bobineAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Impossibile caricare le bobine da Firebase.\n$error',
              textAlign: TextAlign.center,
            ),
          ),
        ),
        data: (tutte) {
          final attive = tutte
              .where((b) => b.stato != StatoBobina.finita)
              .toList();
          final grammiTotali = attive.fold<int>(
            0,
            (somma, b) => somma + b.pesoRimanenteG,
          );
          final inEsaurimento = attive.where((b) => b.inEsaurimento).length;
          final visibili = _filtra(tutte);
          final materialiPresenti =
              tutte.map((b) => b.materiale).toSet().toList()..sort();

          return Column(
            children: [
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
                          Icons.donut_large_rounded,
                          '${attive.length}',
                          attive.length == 1 ? 'bobina' : 'bobine',
                        ),
                        _riepilogo(
                          Icons.scale_outlined,
                          _formattaPeso(grammiTotali),
                          'rimanenti',
                        ),
                        _riepilogo(
                          Icons.warning_amber_rounded,
                          '$inEsaurimento',
                          'in esaurimento',
                          colore: inEsaurimento > 0 ? Colors.red : null,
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
                    hintText: 'Cerca per marca, materiale, colore...',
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
                      label: const Text('Tutti'),
                      selected: _materialeFiltro == null,
                      onSelected: (_) =>
                          setState(() => _materialeFiltro = null),
                    ),
                    for (final materiale in materialiPresenti) ...[
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: Text(materiale),
                        selected: _materialeFiltro == materiale,
                        onSelected: (selezionato) => setState(
                          () =>
                              _materialeFiltro = selezionato ? materiale : null,
                        ),
                      ),
                    ],
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('Mostra finite'),
                      selected: _mostraFinite,
                      onSelected: (value) =>
                          setState(() => _mostraFinite = value),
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
                            _cardBobina(visibili[index], isDarkMode),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _riepilogo(
    IconData icon,
    String valore,
    String etichetta, {
    Color? colore,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: colore ?? _accent),
        const SizedBox(height: 4),
        Text(
          valore,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 16,
            color: colore,
          ),
        ),
        Text(etichetta, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  Widget _statoVuoto(bool inventarioVuoto) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.donut_large_rounded,
              size: 64,
              color: _accent.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 16),
            Text(
              inventarioVuoto
                  ? 'Nessuna bobina in inventario'
                  : 'Nessuna bobina corrisponde alla ricerca',
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              inventarioVuoto
                  ? 'Tocca "Aggiungi bobina" per registrare il primo filamento.'
                  : 'Prova a cambiare ricerca o filtri.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _cardBobina(Bobina bobina, bool isDarkMode) {
    final dettagli = <String>[
      if (bobina.coloreNome.isNotEmpty) bobina.coloreNome,
      'Ø ${bobina.diametroMm.toString().replaceAll('.', ',')} mm',
      if (bobina.posizione.isNotEmpty) bobina.posizione,
      if (bobina.tempUgello != null || bobina.tempLetto != null)
        'Ugello ${bobina.tempUgello ?? '-'}° / Letto ${bobina.tempLetto ?? '-'}°',
    ];

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _apriForm(bobina),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: bobina.colore,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isDarkMode ? Colors.white24 : Colors.black12,
                      ),
                    ),
                    child: Icon(
                      Icons.donut_large_rounded,
                      color: bobina.colore.computeLuminance() > 0.6
                          ? Colors.black54
                          : Colors.white,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bobina.titolo,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          dettagli.join(' • '),
                          style: TextStyle(
                            color: isDarkMode ? Colors.white70 : Colors.black54,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Azioni bobina',
                    onSelected: (azione) {
                      switch (azione) {
                        case 'scala':
                          _scalaGrammi(bobina);
                        case 'duplica':
                          _duplica(bobina);
                        case 'elimina':
                          _elimina(bobina);
                      }
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: 'scala',
                        child: ListTile(
                          leading: Icon(Icons.scale_outlined),
                          title: Text('Scala grammi usati'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'duplica',
                        child: ListTile(
                          leading: Icon(Icons.copy_outlined),
                          title: Text('Duplica (nuova uguale)'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'elimina',
                        child: ListTile(
                          leading: Icon(Icons.delete_outline),
                          title: Text('Elimina'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: _accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      bobina.stato.label,
                      style: const TextStyle(
                        color: _accent,
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (bobina.inEsaurimento) ...[
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: Colors.red,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    '${bobina.pesoRimanenteG} g / ${bobina.pesoInizialeG} g',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: bobina.inEsaurimento ? Colors.red : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: bobina.frazioneRimanente,
                  minHeight: 8,
                  backgroundColor: isDarkMode ? Colors.white12 : Colors.black12,
                  valueColor: AlwaysStoppedAnimation(
                    bobina.inEsaurimento ? Colors.red : _accent,
                  ),
                ),
              ),
              if (bobina.note.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  bobina.note,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontStyle: FontStyle.italic),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BobinaFormSheet extends StatefulWidget {
  const _BobinaFormSheet({required this.bobina, required this.onSave});

  final Bobina? bobina;
  final Future<void> Function(Bobina bobina) onSave;

  @override
  State<_BobinaFormSheet> createState() => _BobinaFormSheetState();
}

class _BobinaFormSheetState extends State<_BobinaFormSheet> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _marcaController;
  late final TextEditingController _coloreController;
  late final TextEditingController _pesoInizialeController;
  late final TextEditingController _pesoRimanenteController;
  late final TextEditingController _posizioneController;
  late final TextEditingController _tempUgelloController;
  late final TextEditingController _tempLettoController;
  late final TextEditingController _prezzoController;
  late final TextEditingController _noteController;

  late String _materiale;
  late int _colorValue;
  late double _diametroMm;
  late StatoBobina _stato;
  DateTime? _dataAcquisto;
  bool _salvataggioInCorso = false;
  String? _errorePesi;

  bool get _modifica => widget.bobina != null;

  @override
  void initState() {
    super.initState();
    final bobina = widget.bobina;
    _marcaController = TextEditingController(text: bobina?.marca ?? '');
    _coloreController = TextEditingController(
      text: bobina?.coloreNome ?? Bobina.paletteColori.first.nome,
    );
    _pesoInizialeController = TextEditingController(
      text: '${bobina?.pesoInizialeG ?? 1000}',
    );
    _pesoRimanenteController = TextEditingController(
      text: '${bobina?.pesoRimanenteG ?? 1000}',
    );
    _posizioneController = TextEditingController(text: bobina?.posizione ?? '');
    _tempUgelloController = TextEditingController(
      text: bobina?.tempUgello?.toString() ?? '',
    );
    _tempLettoController = TextEditingController(
      text: bobina?.tempLetto?.toString() ?? '',
    );
    _prezzoController = TextEditingController(
      text: bobina?.prezzoEuro?.toStringAsFixed(2).replaceAll('.', ',') ?? '',
    );
    _noteController = TextEditingController(text: bobina?.note ?? '');

    _materiale = bobina?.materiale ?? 'PLA';
    _colorValue =
        bobina?.colorValue ?? Bobina.paletteColori.first.color.toARGB32();
    _diametroMm = bobina?.diametroMm ?? 1.75;
    _stato = bobina?.stato ?? StatoBobina.nuova;
    _dataAcquisto = bobina?.dataAcquisto;
  }

  @override
  void dispose() {
    _marcaController.dispose();
    _coloreController.dispose();
    _pesoInizialeController.dispose();
    _pesoRimanenteController.dispose();
    _posizioneController.dispose();
    _tempUgelloController.dispose();
    _tempLettoController.dispose();
    _prezzoController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  InputDecoration _decorazione(String label, {String? suffix}) {
    return InputDecoration(
      labelText: label,
      suffixText: suffix,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    );
  }

  String? _validaIntero(String? value, {required bool obbligatorio}) {
    final testo = value?.trim() ?? '';
    if (testo.isEmpty) return obbligatorio ? 'Campo obbligatorio' : null;
    final numero = int.tryParse(testo);
    if (numero == null || numero < 0) return 'Inserisci un numero valido';
    return null;
  }

  Future<void> _scegliData() async {
    final scelta = await showDatePicker(
      context: context,
      initialDate: _dataAcquisto ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      locale: const Locale('it', 'IT'),
    );
    if (scelta != null) setState(() => _dataAcquisto = scelta);
  }

  Future<void> _salva() async {
    if (!_formKey.currentState!.validate()) return;

    final pesoIniziale = int.parse(_pesoInizialeController.text.trim());
    final pesoRimanente = int.parse(_pesoRimanenteController.text.trim());
    if (pesoRimanente > pesoIniziale) {
      setState(() {
        _errorePesi =
            'Il peso rimanente non può superare il peso iniziale. '
            'Se la bobina è più grande, aumenta il peso iniziale.';
      });
      return;
    }

    final prezzoTesto = _prezzoController.text.trim().replaceAll(',', '.');
    final bobina = Bobina(
      id: widget.bobina?.id ?? '',
      marca: _marcaController.text.trim(),
      materiale: _materiale,
      coloreNome: _coloreController.text.trim(),
      colorValue: _colorValue,
      diametroMm: _diametroMm,
      pesoInizialeG: pesoIniziale,
      pesoRimanenteG: pesoRimanente,
      stato: pesoRimanente == 0 ? StatoBobina.finita : _stato,
      posizione: _posizioneController.text.trim(),
      tempUgello: int.tryParse(_tempUgelloController.text.trim()),
      tempLetto: int.tryParse(_tempLettoController.text.trim()),
      dataAcquisto: _dataAcquisto,
      prezzoEuro: prezzoTesto.isEmpty ? null : double.tryParse(prezzoTesto),
      note: _noteController.text.trim(),
      createdAt: widget.bobina?.createdAt ?? DateTime.now(),
    );

    setState(() {
      _salvataggioInCorso = true;
      _errorePesi = null;
    });
    try {
      await widget.onSave(bobina);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _salvataggioInCorso = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Errore di salvataggio: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final materiali = Bobina.materiali.contains(_materiale)
        ? Bobina.materiali
        : [...Bobina.materiali, _materiale];

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                _modifica ? 'Modifica bobina' : 'Nuova bobina',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _marcaController,
                textCapitalization: TextCapitalization.words,
                decoration: _decorazione('Marca *'),
                validator: (value) => (value == null || value.trim().isEmpty)
                    ? 'La marca serve a distinguere le bobine'
                    : null,
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _materiale,
                      decoration: _decorazione('Materiale'),
                      items: materiali
                          .map(
                            (m) => DropdownMenuItem(value: m, child: Text(m)),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _materiale = value);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<double>(
                      initialValue: _diametroMm,
                      decoration: _decorazione('Diametro'),
                      items: const [
                        DropdownMenuItem(value: 1.75, child: Text('1,75 mm')),
                        DropdownMenuItem(value: 2.85, child: Text('2,85 mm')),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _diametroMm = value);
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _coloreController,
                textCapitalization: TextCapitalization.words,
                decoration: _decorazione('Nome colore'),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final voce in Bobina.paletteColori)
                    Tooltip(
                      message: voce.nome,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () {
                          setState(() {
                            _colorValue = voce.color.toARGB32();
                            final nomeAttuale = _coloreController.text.trim();
                            final nomeDaPalette = Bobina.paletteColori.any(
                              (p) => p.nome == nomeAttuale,
                            );
                            if (nomeAttuale.isEmpty || nomeDaPalette) {
                              _coloreController.text = voce.nome;
                            }
                          });
                        },
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: voce.color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _colorValue == voce.color.toARGB32()
                                  ? _accent
                                  : Colors.black26,
                              width: _colorValue == voce.color.toARGB32()
                                  ? 3
                                  : 1,
                            ),
                          ),
                          child: _colorValue == voce.color.toARGB32()
                              ? Icon(
                                  Icons.check,
                                  size: 18,
                                  color: voce.color.computeLuminance() > 0.6
                                      ? Colors.black54
                                      : Colors.white,
                                )
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _pesoInizialeController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: _decorazione('Peso iniziale', suffix: 'g'),
                      validator: (value) =>
                          _validaIntero(value, obbligatorio: true),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _pesoRimanenteController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: _decorazione('Peso rimanente', suffix: 'g'),
                      validator: (value) =>
                          _validaIntero(value, obbligatorio: true),
                    ),
                  ),
                ],
              ),
              if (_errorePesi != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorePesi!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 14),
              DropdownButtonFormField<StatoBobina>(
                initialValue: _stato,
                decoration: _decorazione('Stato'),
                items: StatoBobina.values
                    .map(
                      (stato) => DropdownMenuItem(
                        value: stato,
                        child: Text(stato.label),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _stato = value);
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _posizioneController,
                textCapitalization: TextCapitalization.sentences,
                decoration: _decorazione(
                  'Posizione (es. essiccatore, scatola 1)',
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _tempUgelloController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: _decorazione('Temp. ugello', suffix: '°C'),
                      validator: (value) =>
                          _validaIntero(value, obbligatorio: false),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _tempLettoController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: _decorazione('Temp. letto', suffix: '°C'),
                      validator: (value) =>
                          _validaIntero(value, obbligatorio: false),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _scegliData,
                      icon: const Icon(Icons.calendar_today_outlined),
                      label: Text(
                        _dataAcquisto == null
                            ? 'Data acquisto'
                            : DateFormat(
                                'd MMM yyyy',
                                'it_IT',
                              ).format(_dataAcquisto!),
                      ),
                    ),
                  ),
                  if (_dataAcquisto != null)
                    IconButton(
                      tooltip: 'Rimuovi data',
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() => _dataAcquisto = null),
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _prezzoController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: _decorazione('Prezzo', suffix: '€'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _noteController,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: _decorazione('Note'),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: _accent),
                  onPressed: _salvataggioInCorso ? null : _salva,
                  icon: _salvataggioInCorso
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(_modifica ? 'Salva modifiche' : 'Aggiungi'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
