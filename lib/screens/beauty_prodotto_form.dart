import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../models/prodotto_beauty.dart';
import '../providers/beauty_provider.dart';
import '../services/beauty_service.dart';

/// Form di aggiunta/modifica prodotto in un foglio dal basso, come
/// quello di Bobine: foto (camera, galleria o URL), nome, marca,
/// categoria, aperto + data, PAO, scadenza fissa e, per i prodotti
/// già scaduti, finito / quantità rimasta. Annulla e Salva restano
/// fissi in basso, sopra la tastiera.
class BeautyProdottoForm extends ConsumerStatefulWidget {
  /// Prodotto da modificare, oppure null per aggiungerne uno nuovo.
  final ProdottoBeauty? prodotto;

  /// Profilo a cui appartiene (o apparterrà) il prodotto.
  final String profiloId;

  const BeautyProdottoForm({super.key, required this.profiloId, this.prodotto});

  @override
  ConsumerState<BeautyProdottoForm> createState() => _BeautyProdottoFormState();
}

class _BeautyProdottoFormState extends ConsumerState<BeautyProdottoForm> {
  final _nomeController = TextEditingController();
  final _marcaController = TextEditingController();
  final _categoriaController = TextEditingController();
  final _paoController = TextEditingController();
  final _urlFotoController = TextEditingController();

  String? _fotoBase64;
  bool _aperto = false;
  DateTime? _apertoIl;
  bool _scadenzaFissa = false;
  DateTime? _scadenzaFissaData;
  bool _finito = false;
  int? _quantitaRimasta;
  bool _nonPiuUtilizzato = false;

  bool _mostraUrlFoto = false;
  bool _fotoInCorso = false;
  bool _salvataggioInCorso = false;

  bool get _modifica => widget.prodotto != null;

  @override
  void initState() {
    super.initState();
    final prodotto = widget.prodotto;
    if (prodotto != null) {
      _nomeController.text = prodotto.nome;
      _marcaController.text = prodotto.marca ?? '';
      _categoriaController.text = prodotto.categoria ?? '';
      _fotoBase64 = prodotto.fotoBase64;
      _paoController.text = prodotto.paoMesi?.toString() ?? '';
      _aperto = prodotto.aperto;
      _apertoIl = prodotto.apertoIl;
      _scadenzaFissa = prodotto.scadenzaFissa;
      _scadenzaFissaData = prodotto.scadenzaFissaData;
      _finito = prodotto.finito;
      _quantitaRimasta = prodotto.quantitaRimasta;
      _nonPiuUtilizzato = prodotto.nonPiuUtilizzato;
    }
    _nomeController.addListener(_aggiorna);
    _paoController.addListener(_aggiorna);
  }

  void _aggiorna() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _nomeController.dispose();
    _marcaController.dispose();
    _categoriaController.dispose();
    _paoController.dispose();
    _urlFotoController.dispose();
    super.dispose();
  }

  int? get _paoMesi {
    final testo = _paoController.text.trim();
    if (testo.isEmpty) return null;
    return int.tryParse(testo);
  }

  /// Come nella vecchia app, la sezione "Prodotto scaduto" compare solo
  /// modificando un prodotto che risulta scaduto con i valori attuali
  /// del form.
  bool get _scaduto {
    final prodotto = widget.prodotto;
    if (prodotto == null) return false;
    final daValutare = ProdottoBeauty(
      id: prodotto.id,
      profiloId: prodotto.profiloId,
      nome: prodotto.nome,
      paoMesi: _paoMesi,
      apertoIl: _aperto ? (_apertoIl ?? DateTime.now()) : null,
      scadenzaFissa: _scadenzaFissa,
      scadenzaFissaData: _scadenzaFissa ? _scadenzaFissaData : null,
    );
    return daValutare.statoScadenza(DateTime.now()) == StatoScadenza.scaduto;
  }

  Future<void> _scegliFoto(ImageSource sorgente) async {
    if (_fotoInCorso) return;
    setState(() => _fotoInCorso = true);
    try {
      final scelta = await ImagePicker().pickImage(
        source: sorgente,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 90,
      );
      if (scelta == null) return;
      final bytes = await scelta.readAsBytes();
      final compressa = comprimiFoto(bytes);
      if (mounted) setState(() => _fotoBase64 = compressa);
    } catch (e) {
      _mostraErrore('Foto non caricata: $e');
    } finally {
      if (mounted) setState(() => _fotoInCorso = false);
    }
  }

  Future<void> _aggiungiFotoDaUrl() async {
    final url = _urlFotoController.text.trim();
    if (url.isEmpty || _fotoInCorso) return;
    setState(() => _fotoInCorso = true);
    try {
      final compressa = await ref.read(beautyServiceProvider).fotoDaUrl(url);
      if (!mounted) return;
      setState(() {
        _fotoBase64 = compressa;
        _mostraUrlFoto = false;
        _urlFotoController.clear();
      });
    } catch (e) {
      _mostraErrore('Foto da URL non scaricata: $e');
    } finally {
      if (mounted) setState(() => _fotoInCorso = false);
    }
  }

  void _mostraErrore(String messaggio) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(messaggio)));
  }

  Future<void> _scegliData({
    required DateTime? iniziale,
    required ValueChanged<DateTime> onScelta,
  }) async {
    final oggi = DateTime.now();
    final scelta = await showDatePicker(
      context: context,
      initialDate: iniziale ?? oggi,
      firstDate: DateTime(2000),
      lastDate: DateTime(oggi.year + 15),
      locale: const Locale('it', 'IT'),
    );
    if (scelta != null) onScelta(scelta);
  }

  Future<void> _salva() async {
    final nome = _nomeController.text.trim();
    if (nome.isEmpty || _salvataggioInCorso) return;
    final pao = _paoMesi;
    if (_paoController.text.trim().isNotEmpty &&
        (pao == null || pao < 1 || pao > 60)) {
      _mostraErrore('PAO: inserisci un numero di mesi tra 1 e 60.');
      return;
    }
    if (_scadenzaFissa && _scadenzaFissaData == null) {
      _mostraErrore('Scegli la data di scadenza fissa.');
      return;
    }

    final scaduto = _scaduto;
    final prodotto = ProdottoBeauty(
      id: widget.prodotto?.id ?? '',
      profiloId: widget.profiloId,
      nome: nome,
      marca: _marcaController.text.trim().isEmpty
          ? null
          : _marcaController.text.trim(),
      categoria: _categoriaController.text.trim().isEmpty
          ? null
          : _categoriaController.text.trim(),
      fotoBase64: _fotoBase64,
      paoMesi: pao,
      apertoIl: _aperto ? (_apertoIl ?? DateTime.now()) : null,
      scadenzaFissa: _scadenzaFissa,
      scadenzaFissaData: _scadenzaFissa ? _scadenzaFissaData : null,
      // Come nella vecchia app: finito e quantità rimasta valgono
      // solo per i prodotti scaduti.
      finito: scaduto ? _finito : false,
      quantitaRimasta: scaduto && !_finito ? _quantitaRimasta : null,
      nonPiuUtilizzato: _nonPiuUtilizzato,
      creatoIl: widget.prodotto?.creatoIl ?? DateTime.now(),
    );

    setState(() => _salvataggioInCorso = true);
    try {
      await ref.read(beautyServiceProvider).salvaProdotto(prodotto);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _modifica
                ? 'Prodotto aggiornato con successo!'
                : 'Prodotto aggiunto con successo!',
          ),
        ),
      );
    } catch (e) {
      _mostraErrore(
        _modifica
            ? 'Errore durante l\'aggiornamento del prodotto: $e'
            : 'Errore durante l\'aggiunta del prodotto: $e',
      );
    } finally {
      if (mounted) setState(() => _salvataggioInCorso = false);
    }
  }

  InputDecoration _decorazione(String label, {String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    );
  }

  Widget _rigaSwitch({
    required String titolo,
    required String descrizione,
    required bool valore,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titolo,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(descrizione, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch(value: valore, onChanged: onChanged),
        ],
      ),
    );
  }

  Widget _campoData({
    required String etichetta,
    required DateTime? data,
    required ValueChanged<DateTime> onScelta,
  }) {
    final formatoData = DateFormat('dd MMMM yyyy', 'it_IT');
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _scegliData(iniziale: data, onScelta: onScelta),
      child: InputDecorator(
        decoration: _decorazione(etichetta),
        child: Row(
          children: [
            Expanded(
              child: Text(
                data == null ? 'Seleziona data' : formatoData.format(data),
                style: const TextStyle(fontSize: 15),
              ),
            ),
            Icon(
              Icons.calendar_month_outlined,
              size: 20,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scaduto = _scaduto;
    final altezzaMassima = MediaQuery.of(context).size.height * 0.92;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: altezzaMassima),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 10),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _modifica ? 'Modifica prodotto' : 'Nuovo prodotto',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Chiudi',
                    onPressed: _salvataggioInCorso
                        ? null
                        : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Foto
                    const _Etichetta('Foto'),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Stack(
                          children: [
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                color: Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: Theme.of(context).dividerColor,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: _fotoInCorso
                                  ? const Center(
                                      child: CircularProgressIndicator(),
                                    )
                                  : _fotoBase64 != null
                                  ? Image.memory(
                                      base64Decode(_fotoBase64!),
                                      fit: BoxFit.cover,
                                      cacheWidth: 216,
                                    )
                                  : Icon(
                                      Icons.image_outlined,
                                      size: 28,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                            ),
                            if (_fotoBase64 != null && !_fotoInCorso)
                              Positioned(
                                top: 4,
                                right: 4,
                                child: Material(
                                  color: Theme.of(context).colorScheme.error,
                                  shape: const CircleBorder(),
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: () =>
                                        setState(() => _fotoBase64 = null),
                                    child: const Padding(
                                      padding: EdgeInsets.all(3),
                                      child: Icon(
                                        Icons.close,
                                        size: 12,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _pulsanteFoto(
                                icona: Icons.photo_camera_outlined,
                                etichetta: 'Camera',
                                onPressed: _fotoInCorso
                                    ? null
                                    : () => _scegliFoto(ImageSource.camera),
                              ),
                              _pulsanteFoto(
                                icona: Icons.image_outlined,
                                etichetta: 'Galleria',
                                onPressed: _fotoInCorso
                                    ? null
                                    : () => _scegliFoto(ImageSource.gallery),
                              ),
                              _pulsanteFoto(
                                icona: Icons.link,
                                etichetta: 'URL',
                                onPressed: _fotoInCorso
                                    ? null
                                    : () => setState(
                                        () => _mostraUrlFoto = !_mostraUrlFoto,
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (_mostraUrlFoto) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _urlFotoController,
                              keyboardType: TextInputType.url,
                              decoration: _decorazione(
                                'URL foto',
                                hint: 'https://...',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            onPressed: _fotoInCorso ? null : _aggiungiFotoDaUrl,
                            child: const Text('Aggiungi'),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 18),
                    TextField(
                      controller: _nomeController,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: _decorazione('Nome *'),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _marcaController,
                      textCapitalization: TextCapitalization.words,
                      decoration: _decorazione('Marca'),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _categoriaController,
                      textCapitalization: TextCapitalization.words,
                      decoration: _decorazione('Categoria'),
                    ),
                    const SizedBox(height: 10),
                    _rigaSwitch(
                      titolo: 'Prodotto aperto',
                      descrizione:
                          'Attiva per calcolare la scadenza con il PAO',
                      valore: _aperto,
                      onChanged: (valore) => setState(() {
                        _aperto = valore;
                        if (valore && _apertoIl == null) {
                          _apertoIl = DateTime.now();
                        }
                      }),
                    ),
                    if (_aperto) ...[
                      const SizedBox(height: 6),
                      _campoData(
                        etichetta: 'Data di apertura',
                        data: _apertoIl,
                        onScelta: (data) => setState(() => _apertoIl = data),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        SizedBox(
                          width: 120,
                          child: TextField(
                            controller: _paoController,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: _decorazione('PAO', hint: '12'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'mesi dall\'apertura',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Checkbox(
                            value: _scadenzaFissa,
                            visualDensity: VisualDensity.compact,
                            onChanged: (valore) => setState(
                              () => _scadenzaFissa = valore ?? false,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Expanded(
                            child: Text(
                              'Scadenza fissa (ignora il PAO)',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_scadenzaFissa) ...[
                      const SizedBox(height: 6),
                      _campoData(
                        etichetta: 'Data di scadenza',
                        data: _scadenzaFissaData,
                        onScelta: (data) =>
                            setState(() => _scadenzaFissaData = data),
                      ),
                    ],
                    _rigaSwitch(
                      titolo: 'Prodotto non più utilizzato',
                      descrizione:
                          'Nascondi il prodotto dalla lista principale',
                      valore: _nonPiuUtilizzato,
                      onChanged: (valore) =>
                          setState(() => _nonPiuUtilizzato = valore),
                    ),
                    if (scaduto) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                        decoration: BoxDecoration(
                          color: Colors.grey.withValues(alpha: 0.08),
                          border: Border.all(
                            color: Colors.grey.withValues(alpha: 0.35),
                          ),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Row(
                              children: [
                                Icon(
                                  Icons.check_circle_outline,
                                  color: Colors.grey,
                                  size: 20,
                                ),
                                SizedBox(width: 8),
                                Text(
                                  'Prodotto scaduto',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: Colors.grey,
                                  ),
                                ),
                              ],
                            ),
                            _rigaSwitch(
                              titolo: 'Prodotto finito',
                              descrizione: 'Hai consumato tutto il prodotto',
                              valore: _finito,
                              onChanged: (valore) => setState(() {
                                _finito = valore;
                                if (valore) _quantitaRimasta = null;
                              }),
                            ),
                            if (!_finito) ...[
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('Prodotto rimasto'),
                                  Text(
                                    '${_quantitaRimasta ?? 50}%',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                              Slider(
                                value: (_quantitaRimasta ?? 50).toDouble(),
                                min: 0,
                                max: 100,
                                divisions: 20,
                                onChanged: (valore) => setState(
                                  () => _quantitaRimasta = valore.round(),
                                ),
                              ),
                              const Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('0%', style: TextStyle(fontSize: 11)),
                                  Text('50%', style: TextStyle(fontSize: 11)),
                                  Text('100%', style: TextStyle(fontSize: 11)),
                                ],
                              ),
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: (_quantitaRimasta ?? 50) / 100,
                                  minHeight: 6,
                                  color: const Color(0xFFF59E0B),
                                  backgroundColor: Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainerHighest,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _salvataggioInCorso
                            ? null
                            : () => Navigator.of(context).pop(),
                        child: const Text('Annulla'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF1E8FE8),
                          foregroundColor: Colors.white,
                        ),
                        onPressed:
                            _nomeController.text.trim().isEmpty ||
                                _salvataggioInCorso
                            ? null
                            : _salva,
                        child: _salvataggioInCorso
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(_modifica ? 'Salva' : 'Aggiungi'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pulsanteFoto({
    required IconData icona,
    required String etichetta,
    required VoidCallback? onPressed,
  }) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icona, size: 18),
      label: Text(etichetta),
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
    );
  }
}

class _Etichetta extends StatelessWidget {
  final String testo;

  const _Etichetta(this.testo);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        testo,
        style: Theme.of(
          context,
        ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }
}
