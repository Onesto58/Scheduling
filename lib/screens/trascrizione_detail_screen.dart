import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:just_audio/just_audio.dart';
import 'package:share_plus/share_plus.dart';

import '../models/trascrizione.dart';
import '../providers/trascrizioni_provider.dart';
import '../services/audio_import_service.dart';
import '../services/trascrizioni_service.dart';
import '../services/trascrizione_engine.dart';
import '../utils/trascrizioni_format.dart';

const _accent = Color(0xFF0D9488); // Verde acqua, colore del modulo.

class TrascrizioneDetailScreen extends ConsumerStatefulWidget {
  final Trascrizione trascrizione;

  const TrascrizioneDetailScreen({super.key, required this.trascrizione});

  @override
  ConsumerState<TrascrizioneDetailScreen> createState() =>
      _TrascrizioneDetailScreenState();
}

class _TrascrizioneDetailScreenState
    extends ConsumerState<TrascrizioneDetailScreen> {
  // Riferimento catturato in initState: serve per il salvataggio finale
  // in dispose, quando ref non è più utilizzabile.
  late final TrascrizioniFirestoreService _service;

  late Trascrizione _trascrizione;
  late final TextEditingController _textController;
  Timer? _timerSalvataggio;
  bool _modificato = false;
  String? _oraUltimoSalvataggio;

  // Blocchi della conversazione: copia di lavoro modificabile, con un
  // controller di testo per blocco. Il salvataggio è automatico.
  List<SegmentoTrascrizione> _segmentiLocali = [];
  List<TextEditingController> _controllerSegmenti = [];
  Timer? _timerSegmenti;
  bool _segmentiModificati = false;
  late final TextEditingController _nome1Controller;
  late final TextEditingController _nome2Controller;
  Timer? _timerNomi;
  double? _offsetSlider;

  AudioPlayer? _player;
  bool _caricamentoAudio = false;
  bool _audioMancante = false;
  Duration _durata = Duration.zero;
  double _velocita = 1.0;
  double? _valoreSlider;

  bool _scaricandoModello = false;
  bool _trascrivendo = false;
  int _percentoTrascrizione = 0;
  String? _erroreTrascrizione;
  bool _collegandoAudio = false;

  @override
  void initState() {
    super.initState();
    _service = ref.read(trascrizioniServiceProvider);
    _trascrizione = widget.trascrizione;
    _textController = TextEditingController(text: _trascrizione.testo);
    _segmentiLocali = List.of(_trascrizione.segmenti);
    _sincronizzaControllerSegmenti();
    _nome1Controller = TextEditingController(
      text: _trascrizione.nomiParlanti.isNotEmpty
          ? _trascrizione.nomiParlanti[0]
          : '',
    );
    _nome2Controller = TextEditingController(
      text: _trascrizione.nomiParlanti.length > 1
          ? _trascrizione.nomiParlanti[1]
          : '',
    );
    if (_trascrizione.haAudio) {
      _inizializzaPlayer();
    }
  }

  @override
  void dispose() {
    _timerSalvataggio?.cancel();
    _timerSegmenti?.cancel();
    _timerNomi?.cancel();
    if (_segmentiModificati) {
      _service
          .aggiornaSegmenti(
            _trascrizione.id,
            _segmentiLocali,
            _testoCompostoLocale(),
          )
          .catchError((_) {});
    } else if (_modificato) {
      // Salvataggio finale senza bloccare la chiusura della schermata.
      _service
          .aggiornaTesto(_trascrizione.id, _textController.text)
          .catchError((_) {});
    }
    _textController.dispose();
    for (final controller in _controllerSegmenti) {
      controller.dispose();
    }
    _nome1Controller.dispose();
    _nome2Controller.dispose();
    _player?.dispose();
    super.dispose();
  }

  void _mostraMessaggio(String messaggio) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(messaggio)));
  }

  // ---------------------------------------------------------------- player

  Future<void> _inizializzaPlayer() async {
    if (kIsWeb || !_trascrizione.haAudio) return;
    setState(() {
      _caricamentoAudio = true;
      _audioMancante = false;
    });
    final importService = ref.read(audioImportServiceProvider);
    final percorso = await importService.percorsoAssoluto(
      _trascrizione.percorsoLocale!,
    );
    final esiste = await importService.esiste(percorso);
    if (!esiste) {
      if (mounted) {
        setState(() {
          _caricamentoAudio = false;
          _audioMancante = true;
        });
      }
      return;
    }
    final player = AudioPlayer();
    try {
      final durata = await player.setFilePath(percorso);
      if (!mounted) {
        await player.dispose();
        return;
      }
      setState(() {
        _player = player;
        _durata = durata ?? Duration.zero;
        _caricamentoAudio = false;
      });
    } catch (e) {
      await player.dispose();
      if (mounted) {
        setState(() {
          _caricamentoAudio = false;
          _audioMancante = true;
        });
      }
    }
  }

  Future<void> _playPausa() async {
    final player = _player;
    if (player == null) return;
    if (player.playing) {
      await player.pause();
      return;
    }
    if (player.processingState == ProcessingState.completed) {
      await player.seek(Duration.zero);
    }
    await player.play();
  }

  Future<void> _salta(Duration delta) async {
    final player = _player;
    if (player == null) return;
    var destinazione = player.position + delta;
    if (destinazione < Duration.zero) destinazione = Duration.zero;
    if (_durata > Duration.zero && destinazione > _durata) {
      destinazione = _durata;
    }
    await player.seek(destinazione);
  }

  /// Tempo di inizio del blocco nell'audio originale, con la correzione
  /// di sincronia applicata.
  int _inizioEffettivoMs(SegmentoTrascrizione segmento) {
    final valore = segmento.inizioMs + _trascrizione.offsetMs;
    return valore < 0 ? 0 : valore;
  }

  int _fineEffettivaMs(SegmentoTrascrizione segmento) {
    final valore = segmento.fineMs + _trascrizione.offsetMs;
    final inizio = _inizioEffettivoMs(segmento);
    return valore <= inizio ? inizio + 100 : valore;
  }

  Future<void> _vaiAlSegmento(SegmentoTrascrizione segmento) async {
    final player = _player;
    if (player == null) return;
    await player.seek(Duration(milliseconds: _inizioEffettivoMs(segmento)));
    await player.play();
  }

  // ------------------------------------------------------------- salvataggio

  void _testoModificato(String testo) {
    setState(() => _modificato = true);
    _timerSalvataggio?.cancel();
    _timerSalvataggio = Timer(const Duration(milliseconds: 900), _salvaTesto);
  }

  Future<void> _salvaTesto() async {
    if (!_modificato) return;
    final testo = _textController.text;
    try {
      await ref
          .read(trascrizioniServiceProvider)
          .aggiornaTesto(_trascrizione.id, testo);
      if (!mounted) return;
      setState(() {
        _modificato = false;
        _oraUltimoSalvataggio = DateFormat(
          'HH:mm:ss',
          'it_IT',
        ).format(DateTime.now());
        _trascrizione = _trascrizione.copyWith(testo: testo);
      });
    } catch (e) {
      _mostraMessaggio('Salvataggio non riuscito: $e');
    }
  }

  // ------------------------------------------------- blocchi conversazione

  String _firmaSegmenti(List<SegmentoTrascrizione> segmenti) {
    return segmenti
        .map((s) => '${s.inizioMs}|${s.fineMs}|${s.parlante}|${s.testo}')
        .join('§');
  }

  /// Allinea i controller dei blocchi alla copia di lavoro, ricreandoli
  /// solo quando serve (per non disturbare chi sta scrivendo).
  void _sincronizzaControllerSegmenti() {
    if (_controllerSegmenti.length != _segmentiLocali.length) {
      for (final controller in _controllerSegmenti) {
        controller.dispose();
      }
      _controllerSegmenti = [
        for (final segmento in _segmentiLocali)
          TextEditingController(text: segmento.testo),
      ];
      return;
    }
    for (var i = 0; i < _segmentiLocali.length; i++) {
      if (_controllerSegmenti[i].text != _segmentiLocali[i].testo) {
        _controllerSegmenti[i].text = _segmentiLocali[i].testo;
      }
    }
  }

  String _testoCompostoLocale() {
    return _trascrizione
        .copyWith(segmenti: _segmentiLocali)
        .testoComposto(conNomi: true);
  }

  void _programmaSalvataggioSegmenti() {
    _segmentiModificati = true;
    _timerSegmenti?.cancel();
    _timerSegmenti = Timer(const Duration(milliseconds: 900), _salvaSegmenti);
  }

  Future<void> _salvaSegmenti() async {
    if (!_segmentiModificati) return;
    final composto = _testoCompostoLocale();
    try {
      await _service.aggiornaSegmenti(
        _trascrizione.id,
        _segmentiLocali,
        composto,
      );
      if (!mounted) return;
      setState(() {
        _segmentiModificati = false;
        _oraUltimoSalvataggio = DateFormat(
          'HH:mm:ss',
          'it_IT',
        ).format(DateTime.now());
        _trascrizione = _trascrizione.copyWith(
          segmenti: List.of(_segmentiLocali),
          testo: composto,
        );
        _textController.text = composto;
      });
    } catch (e) {
      _mostraMessaggio('Salvataggio non riuscito: $e');
    }
  }

  void _segmentoTestoModificato(int indice, String testo) {
    _segmentiLocali[indice] = _segmentiLocali[indice].copyWith(testo: testo);
    _programmaSalvataggioSegmenti();
    setState(() {});
  }

  void _assegnaParlante(int indice, int? parlante) {
    setState(() {
      _segmentiLocali[indice] = parlante == null
          ? _segmentiLocali[indice].copyWith(rimuoviParlante: true)
          : _segmentiLocali[indice].copyWith(parlante: parlante);
    });
    _programmaSalvataggioSegmenti();
  }

  /// Tocca il nome sul blocco per ruotare: nessuno → Persona 1 →
  /// Persona 2 → nessuno.
  void _ruotaParlante(int indice) {
    final attuale = _segmentiLocali[indice].parlante;
    _assegnaParlante(indice, attuale == null ? 0 : (attuale == 0 ? 1 : null));
  }

  void _assegnaAlternando() {
    setState(() {
      for (var i = 0; i < _segmentiLocali.length; i++) {
        _segmentiLocali[i] = _segmentiLocali[i].copyWith(parlante: i % 2);
      }
    });
    _programmaSalvataggioSegmenti();
    _mostraMessaggio(
      'Blocchi assegnati alternando le due persone: scorri quelli '
      'sbagliati per correggerli.',
    );
  }

  void _invertiParlanti() {
    setState(() {
      for (var i = 0; i < _segmentiLocali.length; i++) {
        final parlante = _segmentiLocali[i].parlante;
        if (parlante != null) {
          _segmentiLocali[i] = _segmentiLocali[i].copyWith(
            parlante: parlante == 0 ? 1 : 0,
          );
        }
      }
    });
    _programmaSalvataggioSegmenti();
  }

  /// Divide un blocco in due: al punto attuale di ascolto se è dentro il
  /// blocco, altrimenti a metà. Il testo viene diviso in proporzione e
  /// la seconda parte passa all'altra persona (è il caso tipico del
  /// cambio di turno); resta comunque correggibile con uno scorrimento.
  void _dividiSegmento(int indice) {
    final segmento = _segmentiLocali[indice];
    final durata = segmento.fineMs - segmento.inizioMs;
    if (durata < 400) {
      _mostraMessaggio('Blocco troppo breve da dividere.');
      return;
    }
    var taglioMs = segmento.inizioMs + durata ~/ 2;
    final player = _player;
    if (player != null) {
      final posizioneGrezza =
          player.position.inMilliseconds - _trascrizione.offsetMs;
      if (posizioneGrezza > segmento.inizioMs + 200 &&
          posizioneGrezza < segmento.fineMs - 200) {
        taglioMs = posizioneGrezza;
      }
    }
    final parole = segmento.testo
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    var primaParte = segmento.testo.trim();
    var secondaParte = '';
    if (parole.length >= 2) {
      final frazione = (taglioMs - segmento.inizioMs) / durata;
      var taglioParole = (parole.length * frazione).round();
      if (taglioParole < 1) taglioParole = 1;
      if (taglioParole > parole.length - 1) taglioParole = parole.length - 1;
      primaParte = parole.sublist(0, taglioParole).join(' ');
      secondaParte = parole.sublist(taglioParole).join(' ');
    }
    final altroParlante = segmento.parlante == null
        ? null
        : (segmento.parlante == 0 ? 1 : 0);
    setState(() {
      _segmentiLocali[indice] = segmento.copyWith(
        fineMs: taglioMs,
        testo: primaParte,
      );
      _segmentiLocali.insert(
        indice + 1,
        SegmentoTrascrizione(
          inizioMs: taglioMs,
          fineMs: segmento.fineMs,
          testo: secondaParte,
          parlante: altroParlante,
        ),
      );
      _sincronizzaControllerSegmenti();
    });
    _programmaSalvataggioSegmenti();
  }

  void _unisciAlPrecedente(int indice) {
    if (indice <= 0) return;
    final precedente = _segmentiLocali[indice - 1];
    final corrente = _segmentiLocali[indice];
    final testo = [
      precedente.testo.trim(),
      corrente.testo.trim(),
    ].where((t) => t.isNotEmpty).join(' ');
    setState(() {
      _segmentiLocali[indice - 1] = precedente.copyWith(
        fineMs: corrente.fineMs,
        testo: testo,
      );
      _segmentiLocali.removeAt(indice);
      _sincronizzaControllerSegmenti();
    });
    _programmaSalvataggioSegmenti();
  }

  void _eliminaSegmento(int indice) {
    setState(() {
      _segmentiLocali.removeAt(indice);
      _sincronizzaControllerSegmenti();
    });
    _programmaSalvataggioSegmenti();
  }

  /// Allinea la sincronia: il blocco scelto inizia esattamente al punto
  /// attuale di ascolto.
  Future<void> _sincronizzaQui(int indice) async {
    final player = _player;
    if (player == null) return;
    final offset =
        player.position.inMilliseconds - _segmentiLocali[indice].inizioMs;
    await _salvaOffset(offset);
    _mostraMessaggio(
      'Sincronia allineata su questo blocco (${formattaOffset(offset)}).',
    );
  }

  Future<void> _salvaOffset(int offsetMs) async {
    final limitato = offsetMs.clamp(-30000, 30000);
    setState(() {
      _trascrizione = _trascrizione.copyWith(offsetMs: limitato);
      _offsetSlider = null;
    });
    try {
      await _service.aggiornaOffset(_trascrizione.id, limitato);
    } catch (e) {
      _mostraMessaggio('Salvataggio non riuscito: $e');
    }
  }

  void _nomiModificati() {
    _timerNomi?.cancel();
    _timerNomi = Timer(const Duration(milliseconds: 900), _salvaNomi);
  }

  Future<void> _salvaNomi() async {
    final nomi = [_nome1Controller.text.trim(), _nome2Controller.text.trim()];
    final composto = _trascrizione
        .copyWith(segmenti: _segmentiLocali, nomiParlanti: nomi)
        .testoComposto(conNomi: true);
    try {
      await _service.aggiornaParlanti(_trascrizione.id, nomi, composto);
      if (!mounted) return;
      setState(() {
        _trascrizione = _trascrizione.copyWith(
          nomiParlanti: nomi,
          testo: composto,
        );
        _textController.text = composto;
        _oraUltimoSalvataggio = DateFormat(
          'HH:mm:ss',
          'it_IT',
        ).format(DateTime.now());
      });
    } catch (e) {
      _mostraMessaggio('Salvataggio non riuscito: $e');
    }
  }

  // ---------------------------------------------------------- trascrizione

  Future<void> _trascrivi() async {
    final engine = ref.read(trascrizioneEngineProvider);
    if (!engine.supportato || !_trascrizione.haAudio) return;
    if (_trascrivendo || _scaricandoModello) return;

    if (_textController.text.trim().isNotEmpty) {
      final conferma = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Sostituire il testo attuale?'),
          content: const Text(
            'La trascrizione automatica sostituirà il testo presente, '
            'incluse le correzioni manuali e le assegnazioni alle '
            'persone. I nomi delle persone e i nuovi tempi saranno '
            'ricalcolati da zero.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Trascrivi'),
            ),
          ],
        ),
      );
      if (conferma != true) return;
    }

    final modello = ref.read(modelloTrascrizioneProvider);
    final lingua = ref.read(linguaTrascrizioneProvider);
    final service = ref.read(trascrizioniServiceProvider);

    try {
      final pronto = await engine.modelloPronto(modello);
      if (!pronto) {
        final dimensione = await engine.dimensioneModello(modello);
        if (!mounted) return;
        final scarica = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Scaricare il modello?'),
            content: Text(
              'Per trascrivere serve il modello "${modello.label}" '
              '(${formattaDimensione(dimensione)}). Si scarica una sola '
              'volta e poi la trascrizione funziona anche senza '
              'connessione. Consigliata una rete Wi-Fi.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Annulla'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Scarica e trascrivi'),
              ),
            ],
          ),
        );
        if (scarica != true) return;
        setState(() {
          _scaricandoModello = true;
          _erroreTrascrizione = null;
        });
        await engine.scaricaModello(modello);
        if (!mounted) return;
        setState(() => _scaricandoModello = false);
      }

      setState(() {
        _trascrivendo = true;
        _percentoTrascrizione = 0;
        _erroreTrascrizione = null;
      });
      await service.aggiornaStato(
        _trascrizione.id,
        StatoTrascrizione.inTrascrizione,
        modelloUsato: modello.label,
        lingua: lingua,
      );

      final percorsoAudio = await ref
          .read(audioImportServiceProvider)
          .percorsoAssoluto(_trascrizione.percorsoLocale!);
      final risultato = await engine.trascrivi(
        percorsoAudio: percorsoAudio,
        modello: modello,
        lingua: lingua,
        onProgress: (percento) {
          if (mounted) setState(() => _percentoTrascrizione = percento);
        },
      );

      await service.salvaRisultato(
        id: _trascrizione.id,
        testo: risultato.testo,
        segmenti: risultato.segmenti,
        modelloUsato: modello.label,
        lingua: lingua,
      );
      if (!mounted) return;
      setState(() {
        _trascrizione = _trascrizione.copyWith(
          testo: risultato.testo,
          segmenti: risultato.segmenti,
          offsetMs: 0,
          stato: StatoTrascrizione.completata,
          modelloUsato: modello.label,
          lingua: lingua,
        );
        _segmentiLocali = List.of(risultato.segmenti);
        _segmentiModificati = false;
        _sincronizzaControllerSegmenti();
        _textController.text = risultato.testo;
        _modificato = false;
        _oraUltimoSalvataggio = DateFormat(
          'HH:mm:ss',
          'it_IT',
        ).format(DateTime.now());
      });
      _mostraMessaggio(
        'Trascrizione completata: ${_trascrizione.numeroParole} parole. '
        'Puoi correggere i blocchi qui sotto.',
      );
    } catch (e) {
      try {
        await service.aggiornaStato(
          _trascrizione.id,
          StatoTrascrizione.errore,
          modelloUsato: modello.label,
          lingua: lingua,
        );
      } catch (_) {
        // L'errore principale è quello mostrato sotto.
      }
      if (mounted) {
        setState(() => _erroreTrascrizione = 'Trascrizione non riuscita: $e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _trascrivendo = false;
          _scaricandoModello = false;
        });
      }
    }
  }

  // ------------------------------------------------------------ audio extra

  Future<void> _collegaAudio() async {
    final importService = ref.read(audioImportServiceProvider);
    if (!importService.supportato) {
      _mostraMessaggio(
        'L\'importazione audio è disponibile nell\'app su iPhone e Android.',
      );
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

    setState(() => _collegandoAudio = true);
    try {
      final audio = await importService.importa(files.first);
      final durata = await importService.durataSecondi(audio.percorsoLocale);
      final aggiornata = _trascrizione.copyWith(
        nomeFile: audio.nomeFile,
        percorsoLocale: audio.percorsoLocale,
        dimensioneByte: audio.dimensioneByte,
        durataSecondi: durata ?? 0,
        stato: _trascrizione.haTesto
            ? StatoTrascrizione.completata
            : StatoTrascrizione.daTrascrivere,
      );
      await ref.read(trascrizioniServiceProvider).saveTrascrizione(aggiornata);
      if (!mounted) return;
      setState(() => _trascrizione = aggiornata);
      await _player?.dispose();
      _player = null;
      await _inizializzaPlayer();
      _mostraMessaggio('Audio collegato: ${audio.nomeFile}');
    } catch (e) {
      _mostraMessaggio('Importazione non riuscita: $e');
    } finally {
      if (mounted) setState(() => _collegandoAudio = false);
    }
  }

  // ---------------------------------------------------------------- azioni

  Rect? _origineCondivisione() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Testo da copiare/condividere/esportare: con i blocchi presenti è il
  /// testo composto con i nomi delle persone.
  String _testoDaCondividere() {
    if (_segmentiLocali.isNotEmpty) return _testoCompostoLocale();
    return _textController.text;
  }

  Future<void> _copiaTesto() async {
    await Clipboard.setData(ClipboardData(text: _testoDaCondividere()));
    _mostraMessaggio('Testo copiato negli appunti.');
  }

  Future<void> _condividiTesto() async {
    await SharePlus.instance.share(
      ShareParams(
        text: _testoDaCondividere(),
        subject: _trascrizione.titolo,
        sharePositionOrigin: _origineCondivisione(),
      ),
    );
  }

  Future<void> _esportaTxt() async {
    final nomeFile =
        '${_trascrizione.titolo.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}.txt';
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            utf8.encode(_testoDaCondividere()),
            mimeType: 'text/plain',
          ),
        ],
        fileNameOverrides: [nomeFile],
        subject: _trascrizione.titolo,
        sharePositionOrigin: _origineCondivisione(),
      ),
    );
  }

  Future<void> _condividiAudio() async {
    if (!_trascrizione.haAudio) return;
    final percorso = await ref
        .read(audioImportServiceProvider)
        .percorsoAssoluto(_trascrizione.percorsoLocale!);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(percorso)],
        subject: _trascrizione.titolo,
        sharePositionOrigin: _origineCondivisione(),
      ),
    );
  }

  Future<void> _rinomina() async {
    final controller = TextEditingController(text: _trascrizione.titolo);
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
      final aggiornata = _trascrizione.copyWith(titolo: titolo.trim());
      await ref.read(trascrizioniServiceProvider).saveTrascrizione(aggiornata);
      if (mounted) setState(() => _trascrizione = aggiornata);
    } catch (e) {
      _mostraMessaggio('Errore: $e');
    }
  }

  Future<void> _elimina() async {
    final conferma = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminare la trascrizione?'),
        content: Text(
          '"${_trascrizione.titolo}" e la sua copia locale dell\'audio '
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
      await _player?.pause();
      await ref
          .read(trascrizioniServiceProvider)
          .deleteTrascrizione(_trascrizione.id);
      if (_trascrizione.haAudio) {
        await ref
            .read(audioImportServiceProvider)
            .elimina(_trascrizione.percorsoLocale!);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      _mostraMessaggio('Errore: $e');
    }
  }

  // ------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    // Aggiornamenti da Firestore (ad esempio da un altro dispositivo).
    ref.listen<AsyncValue<List<Trascrizione>>>(trascrizioniStreamProvider, (
      precedente,
      successivo,
    ) {
      final lista = successivo.value;
      if (lista == null) return;
      for (final aggiornata in lista) {
        if (aggiornata.id != _trascrizione.id) continue;
        if (!mounted) return;
        setState(() => _trascrizione = aggiornata);
        if (!_modificato && _textController.text != aggiornata.testo) {
          _textController.text = aggiornata.testo;
        }
        if (!_segmentiModificati &&
            _firmaSegmenti(aggiornata.segmenti) !=
                _firmaSegmenti(_segmentiLocali)) {
          _segmentiLocali = List.of(aggiornata.segmenti);
          _sincronizzaControllerSegmenti();
        }
        final nome1 = aggiornata.nomiParlanti.isNotEmpty
            ? aggiornata.nomiParlanti[0]
            : '';
        final nome2 = aggiornata.nomiParlanti.length > 1
            ? aggiornata.nomiParlanti[1]
            : '';
        if (_nome1Controller.text != nome1 && _timerNomi?.isActive != true) {
          _nome1Controller.text = nome1;
        }
        if (_nome2Controller.text != nome2 && _timerNomi?.isActive != true) {
          _nome2Controller.text = nome2;
        }
        break;
      }
    });

    final testoEffettivo = _segmentiLocali.isNotEmpty
        ? _testoCompostoLocale()
        : _textController.text;
    final testoVuoto = testoEffettivo.trim().isEmpty;
    final parole = testoVuoto
        ? 0
        : testoEffettivo.trim().split(RegExp(r'\s+')).length;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _trascrizione.titolo,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Azioni',
            onSelected: (azione) {
              switch (azione) {
                case 'rinomina':
                  _rinomina();
                case 'audio':
                  _condividiAudio();
                case 'elimina':
                  _elimina();
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'rinomina',
                child: ListTile(
                  leading: Icon(Icons.edit_outlined),
                  title: Text('Rinomina'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              if (_trascrizione.haAudio)
                const PopupMenuItem(
                  value: 'audio',
                  child: ListTile(
                    leading: Icon(Icons.share_outlined),
                    title: Text('Condividi audio'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              const PopupMenuItem(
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
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _cardInformazioni(),
          const SizedBox(height: 12),
          _cardPlayer(),
          const SizedBox(height: 12),
          _cardTrascrizioneAutomatica(),
          if (_segmentiLocali.isNotEmpty) ...[
            const SizedBox(height: 12),
            _cardConversazione(),
          ],
          const SizedBox(height: 12),
          _cardEditor(parole, testoVuoto),
        ],
      ),
    );
  }

  Widget _cardInformazioni() {
    final righe = <(String, String)>[
      ('Creata', formattaDataOra(_trascrizione.createdAt)),
      if (_trascrizione.nomeFile.isNotEmpty) ('File', _trascrizione.nomeFile),
      if (_trascrizione.durataSecondi > 0)
        ('Durata', formattaDurataSecondi(_trascrizione.durataSecondi)),
      if (_trascrizione.dimensioneByte > 0)
        ('Dimensione', formattaDimensione(_trascrizione.dimensioneByte)),
      ('Stato', _trascrizione.stato.label),
      if (_trascrizione.modelloUsato.isNotEmpty)
        (
          'Modello',
          '${_trascrizione.modelloUsato} · '
              '${Trascrizione.labelLingua(_trascrizione.lingua)}',
        ),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            for (var i = 0; i < righe.length; i++) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 110,
                    child: Text(
                      righe[i].$1,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Expanded(child: Text(righe[i].$2)),
                ],
              ),
              if (i < righe.length - 1) const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }

  Widget _cardPlayer() {
    if (!_trascrizione.haAudio) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.notes_rounded, color: _accent),
                  SizedBox(width: 10),
                  Text(
                    'Trascrizione manuale',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Questa scheda non ha un audio collegato: scrivi il testo '
                'qui sotto, oppure collega una registrazione per '
                'trascriverla automaticamente.',
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _collegandoAudio ? null : _collegaAudio,
                icon: const Icon(Icons.audio_file_rounded),
                label: Text(
                  _collegandoAudio ? 'Importazione…' : 'Collega un audio',
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (kIsWeb) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, color: _accent),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'L\'audio resta sul dispositivo in cui è stato importato: '
                  'da qui puoi leggere e correggere il testo sincronizzato. '
                  'Per riascoltare o ritrascrivere, apri l\'app sull\'iPhone.',
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_caricamentoAudio) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    if (_audioMancante || _player == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: Colors.orange),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Audio non presente su questo dispositivo',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Il testo è sincronizzato, ma la copia dell\'audio si trova '
                'sul dispositivo in cui è stata importata. Importa di nuovo '
                'il file per riascoltarlo e ritrascriverlo qui.',
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _collegandoAudio ? null : _collegaAudio,
                icon: const Icon(Icons.audio_file_rounded),
                label: Text(
                  _collegandoAudio ? 'Importazione…' : 'Importa audio',
                ),
              ),
            ],
          ),
        ),
      );
    }

    final player = _player!;
    final durataMs = _durata.inMilliseconds;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          children: [
            StreamBuilder<Duration>(
              stream: player.positionStream,
              initialData: player.position,
              builder: (context, snapshot) {
                final posizione = snapshot.data ?? Duration.zero;
                final frazione = durataMs > 0
                    ? (posizione.inMilliseconds / durataMs).clamp(0.0, 1.0)
                    : 0.0;
                return Column(
                  children: [
                    Slider(
                      value: _valoreSlider ?? frazione,
                      onChanged: durataMs > 0
                          ? (valore) => setState(() => _valoreSlider = valore)
                          : null,
                      onChangeEnd: durataMs > 0
                          ? (valore) async {
                              await player.seek(
                                Duration(
                                  milliseconds: (valore * durataMs).round(),
                                ),
                              );
                              if (mounted) {
                                setState(() => _valoreSlider = null);
                              }
                            }
                          : null,
                      activeColor: _accent,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            formattaDurata(posizione),
                            style: const TextStyle(fontSize: 12),
                          ),
                          Text(
                            formattaDurata(_durata),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.replay_10_rounded, size: 30),
                  tooltip: 'Indietro di 10 secondi',
                  onPressed: () => _salta(const Duration(seconds: -10)),
                ),
                const SizedBox(width: 8),
                StreamBuilder<PlayerState>(
                  stream: player.playerStateStream,
                  initialData: player.playerState,
                  builder: (context, snapshot) {
                    final inRiproduzione = snapshot.data?.playing ?? false;
                    return FilledButton(
                      onPressed: _playPausa,
                      style: FilledButton.styleFrom(
                        backgroundColor: _accent,
                        foregroundColor: Colors.white,
                        shape: const CircleBorder(),
                        padding: const EdgeInsets.all(16),
                      ),
                      child: Icon(
                        inRiproduzione
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 30,
                      ),
                    );
                  },
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.forward_10_rounded, size: 30),
                  tooltip: 'Avanti di 10 secondi',
                  onPressed: () => _salta(const Duration(seconds: 10)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final velocita in [0.75, 1.0, 1.25, 1.5, 2.0])
                  ChoiceChip(
                    label: Text('${velocita.toString().replaceAll('.', ',')}×'),
                    selected: _velocita == velocita,
                    onSelected: (_) async {
                      await player.setSpeed(velocita);
                      if (mounted) setState(() => _velocita = velocita);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _cardTrascrizioneAutomatica() {
    final engine = ref.watch(trascrizioneEngineProvider);
    final modello = ref.watch(modelloTrascrizioneProvider);
    final lingua = ref.watch(linguaTrascrizioneProvider);
    final occupato = _trascrivendo || _scaricandoModello;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.auto_awesome_rounded, color: _accent),
                SizedBox(width: 10),
                Text(
                  'Trascrizione automatica',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (!engine.supportato)
              const Text(
                'Disponibile nell\'app su iPhone e Android: la trascrizione '
                'avviene sul telefono, senza inviare l\'audio a server.',
              )
            else if (!_trascrizione.haAudio)
              const Text('Collega un audio per trascriverlo automaticamente.')
            else if (_audioMancante)
              const Text(
                'L\'audio non è presente su questo dispositivo: importa '
                'di nuovo il file qui sopra per trascriverlo.',
              )
            else ...[
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<ModelloTrascrizione>(
                      initialValue: modello,
                      decoration: const InputDecoration(
                        labelText: 'Modello',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final m in ModelloTrascrizione.values)
                          DropdownMenuItem(value: m, child: Text(m.label)),
                      ],
                      onChanged: occupato
                          ? null
                          : (valore) {
                              if (valore != null) {
                                ref
                                    .read(modelloTrascrizioneProvider.notifier)
                                    .imposta(valore);
                              }
                            },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: lingua,
                      decoration: const InputDecoration(
                        labelText: 'Lingua',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final l in Trascrizione.lingue)
                          DropdownMenuItem(
                            value: l.codice,
                            child: Text(l.label),
                          ),
                      ],
                      onChanged: occupato
                          ? null
                          : (valore) {
                              if (valore != null) {
                                ref
                                    .read(linguaTrascrizioneProvider.notifier)
                                    .imposta(valore);
                              }
                            },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_scaricandoModello) ...[
                const LinearProgressIndicator(color: _accent),
                const SizedBox(height: 8),
                const Text(
                  'Download del modello in corso… resta connesso, serve '
                  'una sola volta.',
                ),
              ] else if (_trascrivendo) ...[
                LinearProgressIndicator(
                  value: _percentoTrascrizione / 100,
                  color: _accent,
                ),
                const SizedBox(height: 8),
                Text('Trascrizione in corso… $_percentoTrascrizione%'),
              ] else
                FilledButton.icon(
                  onPressed: _trascrivi,
                  icon: const Icon(Icons.mic_rounded),
                  label: Text(
                    _trascrizione.haTesto
                        ? 'Ritrascrivi automaticamente'
                        : 'Trascrivi automaticamente',
                  ),
                ),
              if (_erroreTrascrizione != null) ...[
                const SizedBox(height: 10),
                Text(
                  _erroreTrascrizione!,
                  style: const TextStyle(color: Colors.red),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _cardEditor(int parole, bool testoVuoto) {
    final haSegmenti = _segmentiLocali.isNotEmpty;
    final composto = haSegmenti ? _testoCompostoLocale() : '';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.edit_note_rounded, color: _accent),
                const SizedBox(width: 10),
                Text(
                  haSegmenti ? 'Testo completo' : 'Testo',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                const Spacer(),
                Text(
                  '$parole parole · '
                  '${(haSegmenti ? composto : _textController.text).length} caratteri',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (haSegmenti) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: composto.trim().isEmpty
                    ? const Text(
                        'Il testo completo apparirà qui, composto dai '
                        'blocchi della conversazione.',
                      )
                    : SelectableText(composto),
              ),
              const SizedBox(height: 8),
              const Text(
                'Per correggere il testo modifica i blocchi qui sopra: '
                'questo testo si aggiorna da solo, con i nomi delle '
                'persone.',
                style: TextStyle(fontSize: 12),
              ),
            ] else
              TextField(
                controller: _textController,
                onChanged: _testoModificato,
                minLines: 10,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText:
                      'Il testo della trascrizione apparirà qui. Puoi anche '
                      'scriverlo o correggerlo a mano mentre ascolti l\'audio.',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  (haSegmenti ? _segmentiModificati : _modificato)
                      ? Icons.cloud_upload_outlined
                      : Icons.cloud_done_outlined,
                  size: 16,
                  color: _accent,
                ),
                const SizedBox(width: 6),
                Text(
                  (haSegmenti ? _segmentiModificati : _modificato)
                      ? 'Modifiche in salvataggio…'
                      : (_oraUltimoSalvataggio != null
                            ? 'Salvato alle $_oraUltimoSalvataggio'
                            : 'Salvataggio automatico attivo'),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: testoVuoto ? null : _copiaTesto,
                  icon: const Icon(Icons.copy_rounded),
                  label: const Text('Copia'),
                ),
                OutlinedButton.icon(
                  onPressed: testoVuoto ? null : _condividiTesto,
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Condividi'),
                ),
                OutlinedButton.icon(
                  onPressed: testoVuoto ? null : _esportaTxt,
                  icon: const Icon(Icons.description_outlined),
                  label: const Text('Esporta .txt'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Color _coloreParlante(int parlante) {
    return parlante == 0 ? Theme.of(context).colorScheme.primary : _accent;
  }

  Widget _cardConversazione() {
    final player = _player;
    return Card(
      child: ExpansionTile(
        initiallyExpanded: true,
        leading: const Icon(Icons.forum_rounded, color: _accent),
        title: Text(
          'Conversazione (${_segmentiLocali.length} blocchi)',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: const Text('Modifica i blocchi e assegna chi parla'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _nome1Controller,
                        onChanged: (_) => _nomiModificati(),
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: 'Persona 1',
                          hintText: 'Nome',
                          prefixIcon: Icon(
                            Icons.circle,
                            size: 12,
                            color: _coloreParlante(0),
                          ),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _nome2Controller,
                        onChanged: (_) => _nomiModificati(),
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: 'Persona 2',
                          hintText: 'Nome',
                          prefixIcon: Icon(
                            Icons.circle,
                            size: 12,
                            color: _coloreParlante(1),
                          ),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Scorri un blocco a destra per assegnarlo alla Persona 1, '
                  'a sinistra per la Persona 2 (oppure tocca il nome sul '
                  'blocco). Tocca l\'orario per ascoltare da lì.',
                  style: TextStyle(fontSize: 12),
                ),
                if (player != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.sync_rounded, size: 18, color: _accent),
                      const SizedBox(width: 6),
                      Text(
                        'Sincronia: '
                        '${formattaOffset(((_offsetSlider ?? _trascrizione.offsetMs / 1000) * 1000).round())}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Expanded(
                        child: Slider(
                          value:
                              _offsetSlider ??
                              (_trascrizione.offsetMs / 1000).clamp(-10, 10),
                          min: -10,
                          max: 10,
                          divisions: 80,
                          label: formattaOffset(
                            ((_offsetSlider ?? _trascrizione.offsetMs / 1000) *
                                    1000)
                                .round(),
                          ),
                          onChanged: (valore) =>
                              setState(() => _offsetSlider = valore),
                          onChangeEnd: (valore) =>
                              _salvaOffset((valore * 1000).round()),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Azzera la sincronia',
                        onPressed: _trascrizione.offsetMs == 0
                            ? null
                            : () => _salvaOffset(0),
                        icon: const Icon(Icons.restart_alt_rounded),
                      ),
                    ],
                  ),
                  const Text(
                    'Se i blocchi sono spostati rispetto alle voci, regola '
                    'la sincronia, oppure tieni premuto l\'orario di un '
                    'blocco mentre lo ascolti per allinearlo.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _assegnaAlternando,
                      icon: const Icon(Icons.swap_horiz_rounded),
                      label: const Text('Assegna alternando'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _invertiParlanti,
                      icon: const Icon(Icons.swap_vert_rounded),
                      label: const Text('Inverti persone'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (player == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                children: [
                  for (var i = 0; i < _segmentiLocali.length; i++)
                    _bloccoSegmento(i, attivo: false),
                ],
              ),
            )
          else
            StreamBuilder<Duration>(
              stream: player.positionStream,
              initialData: player.position,
              builder: (context, snapshot) {
                final posizioneMs =
                    (snapshot.data ?? Duration.zero).inMilliseconds;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Column(
                    children: [
                      for (var i = 0; i < _segmentiLocali.length; i++)
                        _bloccoSegmento(
                          i,
                          attivo:
                              posizioneMs >=
                                  _inizioEffettivoMs(_segmentiLocali[i]) &&
                              posizioneMs <
                                  _fineEffettivaMs(_segmentiLocali[i]),
                        ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _sfondoSwipe(int parlante, Alignment allineamento) {
    final colore = _coloreParlante(parlante);
    return Container(
      alignment: allineamento,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: colore.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            parlante == 0
                ? Icons.arrow_forward_rounded
                : Icons.arrow_back_rounded,
            color: colore,
          ),
          const SizedBox(width: 6),
          Text(
            _trascrizione.nomeParlante(parlante),
            style: TextStyle(fontWeight: FontWeight.bold, color: colore),
          ),
        ],
      ),
    );
  }

  Widget _bloccoSegmento(int indice, {required bool attivo}) {
    final segmento = _segmentiLocali[indice];
    final parlante = segmento.parlante;
    final schema = Theme.of(context).colorScheme;
    final coloreSfondo = parlante == null
        ? schema.surfaceContainerHighest.withValues(alpha: 0.5)
        : _coloreParlante(parlante).withValues(alpha: 0.12);
    final margine = parlante == 0
        ? const EdgeInsets.only(right: 36, bottom: 8)
        : parlante == 1
        ? const EdgeInsets.only(left: 36, bottom: 8)
        : const EdgeInsets.only(bottom: 8);

    return Dismissible(
      key: ValueKey('segmento-$indice-${segmento.inizioMs}'),
      direction: DismissDirection.horizontal,
      confirmDismiss: (direzione) async {
        _assegnaParlante(
          indice,
          direzione == DismissDirection.startToEnd ? 0 : 1,
        );
        return false;
      },
      background: _sfondoSwipe(0, Alignment.centerLeft),
      secondaryBackground: _sfondoSwipe(1, Alignment.centerRight),
      child: Container(
        margin: margine,
        padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
        decoration: BoxDecoration(
          color: coloreSfondo,
          borderRadius: BorderRadius.circular(14),
          border: attivo
              ? Border.all(color: _accent, width: 1.6)
              : Border.all(color: Colors.transparent),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _chipTempo(segmento, indice, attivo: attivo),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    onTap: () => _ruotaParlante(indice),
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 2,
                      ),
                      child: Text(
                        parlante == null
                            ? 'Non assegnato · tocca per assegnare'
                            : _trascrizione.nomeParlante(parlante),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: parlante == null
                              ? schema.onSurfaceVariant
                              : _coloreParlante(parlante),
                        ),
                      ),
                    ),
                  ),
                  TextField(
                    controller: _controllerSegmenti[indice],
                    onChanged: (testo) =>
                        _segmentoTestoModificato(indice, testo),
                    maxLines: null,
                    keyboardType: TextInputType.multiline,
                    textCapitalization: TextCapitalization.sentences,
                    style: TextStyle(
                      fontWeight: attivo ? FontWeight.w600 : FontWeight.normal,
                    ),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 4),
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Azioni sul blocco',
              onSelected: (azione) {
                switch (azione) {
                  case 'sincronizza':
                    _sincronizzaQui(indice);
                  case 'dividi':
                    _dividiSegmento(indice);
                  case 'unisci':
                    _unisciAlPrecedente(indice);
                  case 'elimina':
                    _eliminaSegmento(indice);
                }
              },
              itemBuilder: (context) => [
                if (_player != null)
                  const PopupMenuItem(
                    value: 'sincronizza',
                    child: ListTile(
                      leading: Icon(Icons.sync_rounded),
                      title: Text('Sincronizza qui'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                const PopupMenuItem(
                  value: 'dividi',
                  child: ListTile(
                    leading: Icon(Icons.call_split_rounded),
                    title: Text('Dividi blocco'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                if (indice > 0)
                  const PopupMenuItem(
                    value: 'unisci',
                    child: ListTile(
                      leading: Icon(Icons.merge_rounded),
                      title: Text('Unisci al precedente'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                const PopupMenuItem(
                  value: 'elimina',
                  child: ListTile(
                    leading: Icon(Icons.delete_outline_rounded),
                    title: Text('Elimina blocco'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _chipTempo(
    SegmentoTrascrizione segmento,
    int indice, {
    required bool attivo,
  }) {
    return InkWell(
      onTap: _player == null ? null : () => _vaiAlSegmento(segmento),
      onLongPress: _player == null ? null : () => _sincronizzaQui(indice),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: _accent.withValues(alpha: attivo ? 0.3 : 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          formattaDurata(Duration(milliseconds: _inizioEffettivoMs(segmento))),
          style: TextStyle(
            fontSize: 12,
            fontWeight: attivo ? FontWeight.bold : FontWeight.w600,
            color: _accent,
          ),
        ),
      ),
    );
  }
}
