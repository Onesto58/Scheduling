import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/libro.dart';
import '../providers/libri_provider.dart';
import '../services/libri_service.dart';
import '../utils/testo_libro.dart';

const _accent = Color(0xFFD97706); // Ambra, colore del modulo.

enum _ModoLettura { pagina, parolaPerParola }

/// I colori del lettore per il tema scelto.
({Color sfondo, Color testo, Color tenue}) _coloriTema(TemaLettura tema) {
  return switch (tema) {
    TemaLettura.chiaro => (
      sfondo: Colors.white,
      testo: const Color(0xFF1A1A1A),
      tenue: const Color(0xFF6B7280),
    ),
    TemaLettura.seppia => (
      sfondo: const Color(0xFFF6EEDD),
      testo: const Color(0xFF4A3721),
      tenue: const Color(0xFF8A7358),
    ),
    TemaLettura.scuro => (
      sfondo: const Color(0xFF101014),
      testo: const Color(0xFFE9E9EC),
      tenue: const Color(0xFF9CA3AF),
    ),
  };
}

class LettoreScreen extends ConsumerStatefulWidget {
  final Libro libro;

  const LettoreScreen({super.key, required this.libro});

  @override
  ConsumerState<LettoreScreen> createState() => _LettoreScreenState();
}

class _LettoreScreenState extends ConsumerState<LettoreScreen>
    with WidgetsBindingObserver {
  _ModoLettura _modo = _ModoLettura.pagina;

  /// La parola corrente: è la posizione di lettura condivisa tra le due
  /// modalità.
  late int _parolaCorrente;

  /// Pagina corrente per PDF e fumetti (da 1).
  late int _paginaCorrente;

  /// Parola da evidenziare nella pagina (dopo un salto o il ritorno dalla
  /// lettura veloce).
  int? _parolaEvidenziata;

  /// Destinazione di un salto programmatico in corso nella vista testo.
  /// Finché è impostata, le pagine attraversate dall'animazione non
  /// spostano la posizione di lettura.
  int? _parolaDestinazioneSalto;

  // Impaginazione del testo.
  List<PaginaLibro>? _pagine;
  String _chiaveImpaginazione = '';

  /// Dimensioni dell'area di testo impaginata (senza i margini della
  /// pagina): servono a disegnare la pagina intera in miniatura nella
  /// vista parola per parola.
  double _larghezzaImpaginazione = 0;
  double _altezzaImpaginazione = 0;
  PageController? _pageController;
  int _paginaTesto = 0;
  final Map<int, List<TapGestureRecognizer>> _riconoscitoriPagina = {};

  /// Riconoscitori della pagina in miniatura nella vista parola per
  /// parola: lì il tocco semplice sposta di una parola (zone laterali),
  /// quindi per saltare a una parola serve tenere premuto.
  final Map<int, List<LongPressGestureRecognizer>> _riconoscitoriAnteprima = {};

  // PDF.
  final PdfViewerController _pdfController = PdfViewerController();
  bool _sincronizzazionePdf = false;

  // Fumetti.
  PageController? _fumettoController;

  // Lettura parola per parola.
  bool _inRiproduzione = false;
  Timer? _timerRsvp;

  // Salvataggio del progresso.
  Timer? _timerSalvataggio;
  DateTime _ultimoSalvataggio = DateTime.fromMillisecondsSinceEpoch(0);

  // Rete di sicurezza sull'apertura: oltre 90 secondi si mostra l'errore
  // con il dettaglio invece di restare sul caricamento.
  bool _aperturaScaduta = false;
  Timer? _timerApertura;

  bool get _ePdf => widget.libro.formato == FormatoLibro.pdf;
  bool get _eFumetto => widget.libro.formato == FormatoLibro.cbz;

  late final LibriFirestoreService _libriService;

  @override
  void initState() {
    super.initState();
    _libriService = ref.read(libriServiceProvider);
    WidgetsBinding.instance.addObserver(this);
    _parolaCorrente = widget.libro.posizioneParola;
    _paginaCorrente = math.max(1, widget.libro.paginaCorrente);
    _timerApertura = Timer(const Duration(seconds: 90), () {
      if (mounted) setState(() => _aperturaScaduta = true);
    });
  }

  @override
  void dispose() {
    _salvaProgresso();
    WidgetsBinding.instance.removeObserver(this);
    _timerRsvp?.cancel();
    _timerSalvataggio?.cancel();
    _timerApertura?.cancel();
    _pageController?.dispose();
    _fumettoController?.dispose();
    for (final riconoscitori in _riconoscitoriPagina.values) {
      for (final riconoscitore in riconoscitori) {
        riconoscitore.dispose();
      }
    }
    for (final riconoscitori in _riconoscitoriAnteprima.values) {
      for (final riconoscitore in riconoscitori) {
        riconoscitore.dispose();
      }
    }
    unawaited(WakelockPlus.disable());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState stato) {
    if (stato == AppLifecycleState.paused ||
        stato == AppLifecycleState.inactive) {
      _fermaRsvp();
      _salvaProgresso();
    }
  }

  // -------------------------------------------------------------------------
  // Progresso
  // -------------------------------------------------------------------------

  void _programmaSalvataggio() {
    _timerSalvataggio?.cancel();
    _timerSalvataggio = Timer(const Duration(seconds: 2), _salvaProgresso);
  }

  void _salvaProgresso() {
    _ultimoSalvataggio = DateTime.now();
    unawaited(
      _libriService
          .aggiornaProgresso(
            widget.libro.id,
            posizioneParola: _parolaCorrente,
            paginaCorrente: _paginaCorrente,
          )
          .catchError((_) {}),
    );
  }

  // -------------------------------------------------------------------------
  // Navigazione
  // -------------------------------------------------------------------------

  void _vaiAParola(
    int parola,
    ContenutoLibro contenuto, {
    bool evidenzia = true,
  }) {
    if (contenuto.parole.isEmpty) return;
    final destinazione = parola.clamp(0, contenuto.parole.length - 1);
    setState(() {
      _parolaCorrente = destinazione;
      _parolaEvidenziata = evidenzia ? destinazione : null;
      if (contenuto.ePdf) {
        _paginaCorrente = contenuto.paginaPdfDiParola(destinazione) + 1;
      }
    });
    if (_modo == _ModoLettura.pagina) {
      if (_ePdf) {
        // Se il visualizzatore non è ancora pronto (ad esempio al ritorno
        // dalla lettura veloce) lo farà la pagina iniziale del widget.
        if (_pdfController.isReady) {
          _sincronizzazionePdf = true;
          unawaited(
            _pdfController
                .goToPage(pageNumber: _paginaCorrente)
                .whenComplete(() => _sincronizzazionePdf = false),
          );
        }
      } else if (_pagine != null) {
        final pagina = paginaDiParola(_pagine!, destinazione);
        if (_pageController == null || !_pageController!.hasClients) {
          // La vista a pagine non è ancora montata (ad esempio al ritorno
          // dalla lettura parola per parola, dove _cambiaModo chiama qui
          // prima del rebuild): animare o saltare con un controller senza
          // vista va a vuoto e la pagina mostrata resta quella vecchia.
          // Ricreo il controller già posizionato sulla pagina giusta.
          _parolaDestinazioneSalto = null;
          _paginaTesto = pagina;
          final vecchioController = _pageController;
          _pageController = PageController(initialPage: pagina);
          if (vecchioController != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              vecchioController.dispose();
            });
          }
        } else if (pagina != _paginaTesto) {
          _parolaDestinazioneSalto = destinazione;
          if ((pagina - _paginaTesto).abs() <= 2) {
            unawaited(
              _pageController!
                  .animateToPage(
                    pagina,
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOut,
                  )
                  .whenComplete(_completaSaltoTesto),
            );
          } else {
            _pageController!.jumpToPage(pagina);
          }
        }
      }
    }
    _programmaSalvataggio();
  }

  /// Chiude un salto programmatico nella vista testo quando l'animazione
  /// finisce: se la pagina di destinazione non è stata raggiunta (ad esempio
  /// l'utente ha interrotto l'animazione), allinea la posizione alla pagina
  /// effettivamente mostrata.
  void _completaSaltoTesto() {
    if (!mounted ||
        _parolaDestinazioneSalto == null ||
        _pagine == null ||
        _pageController == null ||
        !_pageController!.hasClients) {
      // Senza vista montata _paginaTesto è la pagina vecchia: allineare
      // la posizione a quella distruggerebbe la parola di destinazione.
      return;
    }
    setState(() {
      _parolaDestinazioneSalto = null;
      final paginaLibro = _pagine![_paginaTesto];
      final inPagina =
          _parolaCorrente >= paginaLibro.parolaIniziale &&
          _parolaCorrente < paginaLibro.parolaFinale;
      if (!inPagina) {
        _parolaCorrente = paginaLibro.parolaIniziale;
        _parolaEvidenziata = null;
      }
    });
    _programmaSalvataggio();
  }

  void _cambiaModo(_ModoLettura modo, ContenutoLibro contenuto) {
    if (modo == _modo) return;
    if (modo == _ModoLettura.parolaPerParola && !contenuto.haTesto) {
      _mostraMessaggio(
        _eFumetto
            ? 'I fumetti si leggono solo a pagine: non hanno testo.'
            : 'Questo documento non ha testo da leggere parola per parola '
                  '(probabilmente è una scansione).',
      );
      return;
    }
    _fermaRsvp();
    setState(() {
      _modo = modo;
      if (modo == _ModoLettura.pagina) {
        _parolaEvidenziata = _parolaCorrente;
      }
    });
    if (modo == _ModoLettura.parolaPerParola) {
      unawaited(WakelockPlus.enable());
    } else {
      unawaited(WakelockPlus.disable());
      _vaiAParola(_parolaCorrente, contenuto);
    }
    _salvaProgresso();
  }

  void _mostraMessaggio(String messaggio) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(messaggio)));
  }

  // -------------------------------------------------------------------------
  // Lettura parola per parola
  // -------------------------------------------------------------------------

  void _avviaRsvp(ContenutoLibro contenuto) {
    if (contenuto.parole.isEmpty) return;
    setState(() {
      _inRiproduzione = true;
      // L'evidenziazione segue la parola in riproduzione, così
      // nell'anteprima della pagina si vede dove si è arrivati.
      _parolaEvidenziata = _parolaCorrente;
    });
    _programmaProssimaParola(contenuto);
  }

  void _fermaRsvp() {
    _timerRsvp?.cancel();
    if (_inRiproduzione && mounted) {
      setState(() => _inRiproduzione = false);
    } else {
      _inRiproduzione = false;
    }
  }

  /// Sposta la posizione di una parola avanti o indietro (zone laterali
  /// della vista parola per parola). Se la lettura è in corso continua
  /// dalla nuova parola, con la sua durata intera.
  void _passoParola(ContenutoLibro contenuto, int direzione) {
    if (contenuto.parole.isEmpty) return;
    final nuova = (_parolaCorrente + direzione).clamp(
      0,
      contenuto.parole.length - 1,
    );
    if (nuova == _parolaCorrente) return;
    setState(() {
      _parolaCorrente = nuova;
      _parolaEvidenziata = nuova;
    });
    if (_inRiproduzione) {
      _programmaProssimaParola(contenuto);
    }
    _programmaSalvataggio();
  }

  void _programmaProssimaParola(ContenutoLibro contenuto) {
    _timerRsvp?.cancel();
    final impostazioni = ref.read(impostazioniLetturaProvider);
    final totale = contenuto.parole.length;
    final fine = math.min(
      _parolaCorrente + impostazioni.parolePerVolta,
      totale,
    );
    var durata = Duration.zero;
    for (var i = _parolaCorrente; i < fine; i++) {
      durata += durataParola(contenuto.parole[i], impostazioni.paroleAlMinuto);
    }
    _timerRsvp = Timer(durata, () {
      if (!mounted) return;
      if (fine >= totale) {
        setState(() {
          _parolaCorrente = totale - 1;
          _parolaEvidenziata = totale - 1;
          _inRiproduzione = false;
        });
        _salvaProgresso();
        _mostraMessaggio('Hai finito il libro. 🎉');
        return;
      }
      setState(() {
        _parolaCorrente = fine;
        _parolaEvidenziata = fine;
      });
      if (DateTime.now().difference(_ultimoSalvataggio) >
          const Duration(seconds: 5)) {
        _salvaProgresso();
      }
      _programmaProssimaParola(contenuto);
    });
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final impostazioni = ref.watch(impostazioniLetturaProvider);
    final colori = _coloriTema(impostazioni.tema);
    final contenutoAsync = ref.watch(contenutoLibroProvider(widget.libro));

    return Scaffold(
      backgroundColor: colori.sfondo,
      appBar: AppBar(
        backgroundColor: colori.sfondo,
        foregroundColor: colori.testo,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Torna alla libreria',
          onPressed: () {
            _fermaRsvp();
            _salvaProgresso();
            Navigator.of(context).pop();
          },
        ),
        title: Text(
          widget.libro.titolo,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16),
        ),
        actions: [
          contenutoAsync.maybeWhen(
            data: (analizzato) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: Icon(
                    _modo == _ModoLettura.pagina
                        ? Icons.speed
                        : Icons.menu_book,
                  ),
                  tooltip: _modo == _ModoLettura.pagina
                      ? 'Leggi parola per parola'
                      : 'Leggi pagina per pagina',
                  onPressed: () => _cambiaModo(
                    _modo == _ModoLettura.pagina
                        ? _ModoLettura.parolaPerParola
                        : _ModoLettura.pagina,
                    analizzato.contenuto,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.list),
                  tooltip: 'Indice',
                  onPressed: () => _mostraIndice(analizzato.contenuto),
                ),
                IconButton(
                  icon: const Icon(Icons.search),
                  tooltip: 'Cerca nel libro',
                  onPressed: () => _mostraRicerca(analizzato.contenuto),
                ),
                IconButton(
                  icon: const Icon(Icons.bookmark_border),
                  tooltip: 'Segnalibri',
                  onPressed: () => _mostraSegnalibri(analizzato.contenuto),
                ),
                IconButton(
                  icon: const Icon(Icons.text_fields),
                  tooltip: 'Impostazioni di lettura',
                  onPressed: _mostraImpostazioni,
                ),
              ],
            ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: contenutoAsync.when(
        loading: () => _vistaCaricamento(colori),
        error: (errore, _) => _vistaErrore(errore, colori),
        data: (analizzato) {
          _timerApertura?.cancel();
          return _modo == _ModoLettura.parolaPerParola
              ? _vistaParolaPerParola(
                  analizzato.contenuto,
                  impostazioni,
                  colori,
                )
              : _vistaPagina(analizzato.contenuto, impostazioni, colori);
        },
      ),
    );
  }

  Widget _vistaCaricamento(({Color sfondo, Color testo, Color tenue}) colori) {
    if (_aperturaScaduta) {
      return _vistaErrore(
        'L\'apertura del libro sta impiegando troppo tempo (oltre 90 '
        'secondi). Il file potrebbe essere molto grande o danneggiato.',
        colori,
      );
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(color: _accent),
          const SizedBox(height: 16),
          Text(
            'Apertura e analisi del libro…',
            style: TextStyle(color: colori.testo),
          ),
        ],
      ),
    );
  }

  Widget _vistaErrore(
    Object errore,
    ({Color sfondo, Color testo, Color tenue}) colori,
  ) {
    final String titolo;
    final String dettaglio;
    final Widget azione;
    if (errore is LibroFileMancanteException) {
      titolo = 'Il file non è su questo dispositivo';
      dettaglio =
          'I file dei libri restano sul dispositivo in cui li hai '
          'importati. Seleziona di nuovo il file "${widget.libro.nomeFile}": '
          'lo riconoscerò e riprenderai da dove eri.';
      azione = FilledButton.icon(
        onPressed: _riselezionaFile,
        icon: const Icon(Icons.folder_open),
        label: const Text('Seleziona il file'),
      );
    } else if (errore is LibroPasswordException) {
      titolo = 'PDF protetto da password';
      dettaglio =
          'Questo PDF è cifrato. Inserisci la password per aprirlo: verrà '
          'conservata nel portachiavi del dispositivo.';
      azione = FilledButton.icon(
        onPressed: _inserisciPassword,
        icon: const Icon(Icons.lock_open),
        label: const Text('Inserisci la password'),
      );
    } else {
      titolo = 'Non riesco ad aprire il libro';
      dettaglio = 'Dettaglio: $errore';
      azione = FilledButton(
        onPressed: () {
          setState(() => _aperturaScaduta = false);
          ref.invalidate(contenutoLibroProvider(widget.libro));
        },
        child: const Text('Riprova'),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 48, color: colori.tenue),
            const SizedBox(height: 16),
            Text(
              titolo,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colori.testo,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              dettaglio,
              textAlign: TextAlign.center,
              style: TextStyle(color: colori.tenue),
            ),
            const SizedBox(height: 20),
            azione,
          ],
        ),
      ),
    );
  }

  Future<void> _riselezionaFile() async {
    final List<PlatformFile> files;
    try {
      files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const [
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
        ],
      );
    } catch (e) {
      _mostraMessaggio('Impossibile aprire il selettore di file: $e');
      return;
    }
    if (!mounted || files.isEmpty) return;
    final file = files.first;
    final Uint8List bytes;
    try {
      bytes = await leggiByteFile(file);
    } catch (_) {
      _mostraMessaggio('Non riesco a leggere il file selezionato.');
      return;
    }
    if (improntaLibro(bytes) != widget.libro.id) {
      _mostraMessaggio(
        'Questo file non corrisponde al libro in libreria: seleziona '
        '"${widget.libro.nomeFile}".',
      );
      return;
    }
    final servizioFile = ref.read(libroFileServiceProvider);
    await servizioFile.salva(
      widget.libro.id,
      estensioneLibro(widget.libro),
      bytes,
    );
    ref.invalidate(byteLibroProvider(widget.libro));
    ref.invalidate(contenutoLibroProvider(widget.libro));
  }

  Future<void> _inserisciPassword() async {
    final controller = TextEditingController();
    final password = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Password del PDF'),
        content: TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Password',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (valore) => Navigator.pop(dialogContext, valore),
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
    if (password == null || !mounted) return;
    await salvaPasswordLibro(widget.libro.id, password);
    ref.invalidate(contenutoLibroProvider(widget.libro));
  }

  // -------------------------------------------------------------------------
  // Vista a pagine
  // -------------------------------------------------------------------------

  Widget _vistaPagina(
    ContenutoLibro contenuto,
    ImpostazioniLettura impostazioni,
    ({Color sfondo, Color testo, Color tenue}) colori,
  ) {
    if (_eFumetto) return _vistaFumetto(contenuto, colori);
    if (_ePdf) return _vistaPdf(contenuto, colori);
    return _vistaTesto(contenuto, impostazioni, colori);
  }

  Widget _vistaTesto(
    ContenutoLibro contenuto,
    ImpostazioniLettura impostazioni,
    ({Color sfondo, Color testo, Color tenue}) colori,
  ) {
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, vincoli) {
              final larghezza = vincoli.maxWidth - 40;
              final altezza = vincoli.maxHeight - 24;
              _assicuraImpaginazione(
                contenuto,
                impostazioni,
                larghezza,
                altezza,
              );
              final pagine = _pagine!;
              if (pagine.isEmpty) {
                return Center(
                  child: Text(
                    'Questo libro non contiene testo leggibile.',
                    style: TextStyle(color: colori.tenue),
                  ),
                );
              }
              return Stack(
                children: [
                  PageView.builder(
                    controller: _pageController,
                    itemCount: pagine.length,
                    onPageChanged: (pagina) {
                      setState(() {
                        _paginaTesto = pagina;
                        final paginaLibro = pagine[pagina];
                        final nuova = parolaDopoCambioPagina(
                          parolaCorrente: _parolaCorrente,
                          destinazioneSalto: _parolaDestinazioneSalto,
                          parolaInizialePagina: paginaLibro.parolaIniziale,
                          parolaFinalePagina: paginaLibro.parolaFinale,
                        );
                        if (nuova == null) {
                          // Salto programmatico in transito: la parola
                          // resta quella di destinazione.
                        } else if (_parolaDestinazioneSalto != null) {
                          _parolaCorrente = nuova;
                          _parolaEvidenziata = nuova;
                          _parolaDestinazioneSalto = null;
                        } else {
                          if (nuova != _parolaCorrente) {
                            _parolaEvidenziata = null;
                          }
                          _parolaCorrente = nuova;
                        }
                      });
                      _programmaSalvataggio();
                    },
                    itemBuilder: (context, indice) => _paginaTestoWidget(
                      contenuto,
                      pagine[indice],
                      indice,
                      impostazioni,
                      colori,
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: vincoli.maxWidth * 0.16,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: () => _cambiaPaginaTesto(-1),
                    ),
                  ),
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    width: vincoli.maxWidth * 0.16,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: () => _cambiaPaginaTesto(1),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        _barraInferioreTesto(contenuto, colori),
      ],
    );
  }

  void _assicuraImpaginazione(
    ContenutoLibro contenuto,
    ImpostazioniLettura impostazioni,
    double larghezza,
    double altezza,
  ) {
    _larghezzaImpaginazione = larghezza;
    _altezzaImpaginazione = altezza;
    final chiave =
        '$larghezza|$altezza|${impostazioni.dimensioneCarattere}|'
        '${impostazioni.serif}|${impostazioni.interlinea}|'
        '${contenuto.parole.length}';
    if (chiave == _chiaveImpaginazione && _pagine != null) return;
    _chiaveImpaginazione = chiave;
    _pagine = Impaginatore(
      contenuto: contenuto,
      larghezza: larghezza,
      altezza: altezza,
      dimensioneCarattere: impostazioni.dimensioneCarattere,
      serif: impostazioni.serif,
      interlinea: impostazioni.interlinea,
    ).impagina();
    for (final riconoscitori in _riconoscitoriPagina.values) {
      for (final riconoscitore in riconoscitori) {
        riconoscitore.dispose();
      }
    }
    _riconoscitoriPagina.clear();
    for (final riconoscitori in _riconoscitoriAnteprima.values) {
      for (final riconoscitore in riconoscitori) {
        riconoscitore.dispose();
      }
    }
    _riconoscitoriAnteprima.clear();
    final paginaIniziale = _pagine!.isEmpty
        ? 0
        : paginaDiParola(_pagine!, _parolaCorrente);
    _paginaTesto = paginaIniziale;
    // Nuova impaginazione e nuovo controller: un eventuale salto
    // programmatico precedente non è più in corso.
    _parolaDestinazioneSalto = null;
    // Il vecchio controller si chiude dopo il frame: chiuderlo durante la
    // build, mentre la PageView lo usa ancora, darebbe errore.
    final vecchioController = _pageController;
    _pageController = PageController(initialPage: paginaIniziale);
    if (vecchioController != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        vecchioController.dispose();
      });
    }
  }

  void _cambiaPaginaTesto(int direzione) {
    final pagine = _pagine;
    if (pagine == null || _pageController == null) return;
    final destinazione = (_paginaTesto + direzione).clamp(0, pagine.length - 1);
    if (destinazione == _paginaTesto) return;
    // Navigazione manuale: annulla un eventuale salto programmatico.
    _parolaDestinazioneSalto = null;
    unawaited(
      _pageController!.animateToPage(
        destinazione,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      ),
    );
  }

  /// Salta alla parola scelta toccandola nella pagina (o tenendola
  /// premuta nella miniatura): se la lettura parola per parola è in
  /// corso, continua dalla nuova parola.
  void _saltaAParola(ContenutoLibro contenuto, int parola) {
    setState(() {
      _parolaCorrente = parola;
      _parolaEvidenziata = parola;
    });
    if (_inRiproduzione) {
      _programmaProssimaParola(contenuto);
    }
    _programmaSalvataggio();
  }

  Widget _paginaTestoWidget(
    ContenutoLibro contenuto,
    PaginaLibro pagina,
    int indicePagina,
    ImpostazioniLettura impostazioni,
    ({Color sfondo, Color testo, Color tenue}) colori, {
    bool anteprima = false,
  }) {
    var indiceRiconoscitore = 0;
    // Nella pagina a schermo intero il tocco su una parola ci salta;
    // nella miniatura della vista parola per parola il tocco semplice è
    // delle zone laterali (indietro/avanti di una parola), quindi per
    // saltare a una parola bisogna tenerla premuta (scelta di Luca del
    // 23 dicembre 2026).
    GestureRecognizer riconoscitorePer(int parola) {
      if (anteprima) {
        final riconoscitori = _riconoscitoriAnteprima.putIfAbsent(
          indicePagina,
          () => [],
        );
        while (riconoscitori.length <= indiceRiconoscitore) {
          riconoscitori.add(LongPressGestureRecognizer());
        }
        final riconoscitore = riconoscitori[indiceRiconoscitore++];
        riconoscitore.onLongPress = () => _saltaAParola(contenuto, parola);
        return riconoscitore;
      }
      final riconoscitori = _riconoscitoriPagina.putIfAbsent(
        indicePagina,
        () => [],
      );
      while (riconoscitori.length <= indiceRiconoscitore) {
        riconoscitori.add(TapGestureRecognizer());
      }
      final riconoscitore = riconoscitori[indiceRiconoscitore++];
      riconoscitore.onTap = () => _saltaAParola(contenuto, parola);
      return riconoscitore;
    }

    final figli = <Widget>[];
    for (var p = 0; p < pagina.porzioni.length; p++) {
      final porzione = pagina.porzioni[p];
      final blocco = contenuto.blocchi[porzione.blocco];
      final inizioBlocco =
          porzione.parolaDa == contenuto.parolaInizialeBlocco[porzione.blocco];
      if (p > 0 && inizioBlocco) {
        figli.add(
          SizedBox(
            height: blocco.tipo == TipoBlocco.titolo
                ? impostazioni.dimensioneCarattere * 0.9
                : impostazioni.dimensioneCarattere * 0.55,
          ),
        );
      }
      if (porzione.eImmagine) {
        figli.add(
          SizedBox(
            height: porzione.altezzaImmagine,
            width: double.infinity,
            child: blocco.immagine == null
                ? const SizedBox.shrink()
                : Image.memory(blocco.immagine!, fit: BoxFit.contain),
          ),
        );
        continue;
      }
      if (blocco.tipo == TipoBlocco.separatore) {
        figli.add(
          SizedBox(
            height: impostazioni.dimensioneCarattere * 1.4,
            child: Center(
              child: Text(
                '✦ ✦ ✦',
                style: TextStyle(color: colori.tenue, fontSize: 13),
              ),
            ),
          ),
        );
        continue;
      }
      final stileBase = stileBlocco(
        tipo: blocco.tipo,
        livelloTitolo: blocco.livelloTitolo,
        dimensioneCarattere: impostazioni.dimensioneCarattere,
        serif: impostazioni.serif,
        interlinea: impostazioni.interlinea,
        colore: colori.testo,
      );
      final spans = <TextSpan>[];
      if (blocco.tipo == TipoBlocco.elementoLista && inizioBlocco) {
        spans.add(TextSpan(text: '• ', style: stileBase));
      }
      for (var i = porzione.parolaDa; i < porzione.parolaA; i++) {
        final parola = contenuto.parole[i];
        var stile = stileParola(stileBase, parola);
        if (i == _parolaEvidenziata) {
          stile = stile.copyWith(
            backgroundColor: _accent.withValues(alpha: 0.28),
          );
        }
        spans.add(
          TextSpan(
            text: i == porzione.parolaA - 1 ? parola.testo : '${parola.testo} ',
            style: stile,
            recognizer: riconoscitorePer(i),
          ),
        );
      }
      figli.add(
        Padding(
          padding: EdgeInsets.only(left: rientroBlocco(blocco.tipo)),
          child: RichText(
            textAlign: allineamentoBlocco(blocco.tipo),
            text: TextSpan(children: spans),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: figli,
      ),
    );
  }

  Widget _barraInferioreTesto(
    ContenutoLibro contenuto,
    ({Color sfondo, Color testo, Color tenue}) colori,
  ) {
    final pagine = _pagine;
    final totaleParole = contenuto.parole.length;
    final percentuale = totaleParole <= 1
        ? 0
        : (_parolaCorrente / (totaleParole - 1) * 100).round();
    final capitolo = contenuto.capitoloDiParola(_parolaCorrente);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (capitolo != null)
              Text(
                capitolo.titolo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colori.tenue, fontSize: 12),
              ),
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  color: colori.testo,
                  tooltip: 'Pagina precedente',
                  onPressed: () => _cambiaPaginaTesto(-1),
                ),
                Expanded(
                  child: Slider(
                    value: totaleParole <= 1
                        ? 0
                        : _parolaCorrente / (totaleParole - 1),
                    activeColor: _accent,
                    onChanged: (valore) {
                      final parola = (valore * (totaleParole - 1)).round();
                      _vaiAParola(parola, contenuto, evidenzia: false);
                    },
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  color: colori.testo,
                  tooltip: 'Pagina successiva',
                  onPressed: () => _cambiaPaginaTesto(1),
                ),
              ],
            ),
            Text(
              pagine == null
                  ? '$percentuale%'
                  : 'Pagina ${_paginaTesto + 1} di ${pagine.length} · $percentuale%',
              style: TextStyle(color: colori.tenue, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Vista PDF
  // -------------------------------------------------------------------------

  Widget _vistaPdf(
    ContenutoLibro contenuto,
    ({Color sfondo, Color testo, Color tenue}) colori,
  ) {
    final byteAsync = ref.watch(byteLibroProvider(widget.libro));
    return byteAsync.when(
      loading: () => _vistaCaricamento(colori),
      error: (errore, _) => _vistaErrore(errore, colori),
      data: (bytes) {
        if (bytes == null) {
          return _vistaErrore(
            const LibroFileMancanteException('File mancante'),
            colori,
          );
        }
        return Column(
          children: [
            Expanded(
              child: PdfViewer.data(
                Uint8List.fromList(bytes),
                sourceName: widget.libro.id,
                controller: _pdfController,
                initialPageNumber: _paginaCorrente,
                params: PdfViewerParams(
                  textSelectionParams: const PdfTextSelectionParams(
                    enabled: true,
                  ),
                  onPageChanged: (pagina) {
                    if (pagina == null || _sincronizzazionePdf) return;
                    setState(() {
                      _paginaCorrente = pagina;
                      if (contenuto.haTesto &&
                          pagina - 1 <
                              contenuto.parolaInizialePaginaPdf.length) {
                        _parolaCorrente =
                            contenuto.parolaInizialePaginaPdf[pagina - 1];
                      }
                    });
                    _programmaSalvataggio();
                  },
                ),
              ),
            ),
            _barraInferiorePagine(
              colori,
              paginaCorrente: _paginaCorrente,
              numeroPagine: widget.libro.numeroPagine,
              onPagina: (pagina) {
                _sincronizzazionePdf = true;
                setState(() {
                  _paginaCorrente = pagina;
                  if (contenuto.haTesto &&
                      pagina - 1 < contenuto.parolaInizialePaginaPdf.length) {
                    _parolaCorrente =
                        contenuto.parolaInizialePaginaPdf[pagina - 1];
                  }
                });
                unawaited(
                  _pdfController
                      .goToPage(pageNumber: pagina)
                      .whenComplete(() => _sincronizzazionePdf = false),
                );
                _programmaSalvataggio();
              },
            ),
          ],
        );
      },
    );
  }

  // -------------------------------------------------------------------------
  // Vista fumetto
  // -------------------------------------------------------------------------

  Widget _vistaFumetto(
    ContenutoLibro contenuto,
    ({Color sfondo, Color testo, Color tenue}) colori,
  ) {
    final pagine = contenuto.pagineImmagine;
    if (pagine.isEmpty) {
      return Center(
        child: Text(
          'Questo fumetto non contiene pagine.',
          style: TextStyle(color: colori.tenue),
        ),
      );
    }
    _fumettoController ??= PageController(
      initialPage: (_paginaCorrente - 1).clamp(0, pagine.length - 1),
    );
    return Column(
      children: [
        Expanded(
          child: PageView.builder(
            controller: _fumettoController,
            itemCount: pagine.length,
            onPageChanged: (pagina) {
              setState(() => _paginaCorrente = pagina + 1);
              _programmaSalvataggio();
            },
            itemBuilder: (context, indice) => InteractiveViewer(
              child: Center(
                child: Image.memory(pagine[indice], fit: BoxFit.contain),
              ),
            ),
          ),
        ),
        _barraInferiorePagine(
          colori,
          paginaCorrente: _paginaCorrente,
          numeroPagine: pagine.length,
          onPagina: (pagina) {
            setState(() => _paginaCorrente = pagina);
            _fumettoController?.jumpToPage(pagina - 1);
            _programmaSalvataggio();
          },
        ),
      ],
    );
  }

  Widget _barraInferiorePagine(
    ({Color sfondo, Color testo, Color tenue}) colori, {
    required int paginaCorrente,
    required int numeroPagine,
    required ValueChanged<int> onPagina,
  }) {
    final totale = math.max(1, numeroPagine);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  color: colori.testo,
                  tooltip: 'Pagina precedente',
                  onPressed: paginaCorrente > 1
                      ? () => onPagina(paginaCorrente - 1)
                      : null,
                ),
                Expanded(
                  child: Slider(
                    value: totale <= 1
                        ? 0
                        : (paginaCorrente - 1) / (totale - 1),
                    activeColor: _accent,
                    onChanged: totale <= 1
                        ? null
                        : (valore) =>
                              onPagina((valore * (totale - 1)).round() + 1),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  color: colori.testo,
                  tooltip: 'Pagina successiva',
                  onPressed: paginaCorrente < totale
                      ? () => onPagina(paginaCorrente + 1)
                      : null,
                ),
              ],
            ),
            Text(
              'Pagina $paginaCorrente di $totale',
              style: TextStyle(color: colori.tenue, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Vista parola per parola
  // -------------------------------------------------------------------------

  /// La pagina intera in miniatura da mostrare sopra la fascia con la
  /// parola in riproduzione (zona gialla dello schema di Luca del
  /// 23 dicembre 2026): è la stessa pagina della lettura a pagine,
  /// rimpicciolita per stare nello spazio ridotto, con la parola corrente
  /// evidenziata. Ritorna null per i PDF, che non hanno l'impaginazione
  /// del testo: per loro la vista resta quella di prima.
  Widget? _anteprimaPagina(
    ContenutoLibro contenuto,
    ImpostazioniLettura impostazioni,
    ({Color sfondo, Color testo, Color tenue}) colori,
    int indice,
  ) {
    final pagine = _pagine;
    if (_ePdf ||
        pagine == null ||
        pagine.isEmpty ||
        _larghezzaImpaginazione <= 0 ||
        _altezzaImpaginazione <= 0) {
      return null;
    }
    final indicePagina = paginaDiParola(pagine, indice);
    return FittedBox(
      fit: BoxFit.contain,
      child: SizedBox(
        // Dimensioni naturali della pagina (area di testo più margini):
        // il FittedBox la rimpicciolisce per farla stare tutta.
        width: _larghezzaImpaginazione + 40,
        height: _altezzaImpaginazione + 24,
        child: _paginaTestoWidget(
          contenuto,
          pagine[indicePagina],
          indicePagina,
          impostazioni,
          colori,
          anteprima: true,
        ),
      ),
    );
  }

  Widget _vistaParolaPerParola(
    ContenutoLibro contenuto,
    ImpostazioniLettura impostazioni,
    ({Color sfondo, Color testo, Color tenue}) colori,
  ) {
    final totale = contenuto.parole.length;
    final indice = _parolaCorrente.clamp(0, totale - 1);
    final fine = math.min(indice + impostazioni.parolePerVolta, totale);
    final (prima, focale, dopoPrima) = dividiPerLetteraFocale(
      contenuto.parole[indice].testo,
    );
    final resto = fine > indice + 1
        ? ' ${contenuto.parole.sublist(indice + 1, fine).map((p) => p.testo).join(' ')}'
        : '';
    final dopo = '$dopoPrima$resto';
    final capitolo = contenuto.capitoloDiParola(indice);
    final percentuale = totale <= 1 ? 0 : (indice / (totale - 1) * 100).round();
    final minutiRimanenti = ((totale - indice) / impostazioni.paroleAlMinuto)
        .ceil();

    final stileParola = TextStyle(
      fontSize: 54,
      fontWeight: FontWeight.w600,
      color: colori.testo,
      fontFamilyFallback: impostazioni.serif
          ? const ['Georgia', 'Times New Roman', 'serif']
          : const ['Roboto', 'Helvetica', 'sans-serif'],
    );

    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, vincoliVista) {
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (dettagli) {
              // Zone di tocco disegnate da Luca: a sinistra indietro di
              // una parola, a destra avanti di una parola, sotto pausa o
              // ripresa. Pulsanti e slider hanno la precedenza: il loro
              // tocco vince nell'arena dei gesti e questo non scatta.
              final azione = azioneToccoLetturaVeloce(
                frazioneX: dettagli.localPosition.dx / vincoliVista.maxWidth,
                frazioneY: dettagli.localPosition.dy / vincoliVista.maxHeight,
              );
              switch (azione) {
                case AzioneToccoLetturaVeloce.indietro:
                  _passoParola(contenuto, -1);
                case AzioneToccoLetturaVeloce.avanti:
                  _passoParola(contenuto, 1);
                case AzioneToccoLetturaVeloce.pausaRiprendi:
                  if (_inRiproduzione) {
                    _fermaRsvp();
                    _salvaProgresso();
                  } else {
                    _avviaRsvp(contenuto);
                  }
              }
            },
            child: Column(
              children: [
                // Zona gialla dello schema di Luca (23 dicembre 2026): la
                // pagina intera in miniatura. Sotto, nella zona blu, la
                // fascia con la parola in riproduzione.
                if (_anteprimaPagina(contenuto, impostazioni, colori, indice)
                    case final anteprima?) ...[
                  SizedBox(
                    height:
                        vincoliVista.maxHeight * frazioneAltezzaAnteprimaPagina,
                    child: anteprima,
                  ),
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: _accent.withValues(alpha: 0.25),
                  ),
                ],
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, vincoli) {
                      return Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned(
                            top: vincoli.maxHeight / 2 - 52,
                            child: Container(
                              width: 2,
                              height: 14,
                              color: _accent,
                            ),
                          ),
                          Positioned(
                            top: vincoli.maxHeight / 2 + 38,
                            child: Container(
                              width: 2,
                              height: 14,
                              color: _accent,
                            ),
                          ),
                          SizedBox(
                            width: vincoli.maxWidth,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: SizedBox(
                                width: vincoli.maxWidth,
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Align(
                                        alignment: Alignment.centerRight,
                                        child: Text(prima, style: stileParola),
                                      ),
                                    ),
                                    Text(
                                      focale,
                                      style: stileParola.copyWith(
                                        color: _accent,
                                      ),
                                    ),
                                    Expanded(
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: Text(dopo, style: stileParola),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (!_inRiproduzione)
                            Positioned(
                              bottom: 24,
                              child: Text(
                                'Tocca per iniziare',
                                style: TextStyle(color: colori.tenue),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: totale <= 1 ? 0 : indice / (totale - 1),
                          minHeight: 6,
                          color: _accent,
                          backgroundColor: _accent.withValues(alpha: 0.15),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        [
                          if (capitolo != null) capitolo.titolo,
                          '$percentuale%',
                          minutiRimanenti <= 1
                              ? 'meno di 1 min alla fine'
                              : '~$minutiRimanenti min alla fine',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colori.tenue, fontSize: 13),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.skip_previous),
                            color: colori.testo,
                            iconSize: 30,
                            tooltip: 'Frase precedente',
                            onPressed: () {
                              _fermaRsvp();
                              _vaiAParola(
                                inizioFrasePrecedente(contenuto.parole, indice),
                                contenuto,
                              );
                            },
                          ),
                          const SizedBox(width: 12),
                          FilledButton(
                            onPressed: () {
                              if (_inRiproduzione) {
                                _fermaRsvp();
                                _salvaProgresso();
                              } else {
                                _avviaRsvp(contenuto);
                              }
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: _accent,
                              shape: const CircleBorder(),
                              padding: const EdgeInsets.all(16),
                            ),
                            child: Icon(
                              _inRiproduzione ? Icons.pause : Icons.play_arrow,
                              size: 30,
                            ),
                          ),
                          const SizedBox(width: 12),
                          IconButton(
                            icon: const Icon(Icons.skip_next),
                            color: colori.testo,
                            iconSize: 30,
                            tooltip: 'Frase successiva',
                            onPressed: () {
                              _fermaRsvp();
                              _vaiAParola(
                                inizioFraseSuccessiva(contenuto.parole, indice),
                                contenuto,
                              );
                            },
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Text(
                            '${impostazioni.paroleAlMinuto} parole/min',
                            style: TextStyle(color: colori.tenue, fontSize: 13),
                          ),
                          Expanded(
                            child: Slider(
                              // Una velocità salvata fuori intervallo (ad esempio
                              // 75) non deve rompere lo slider: il valore mostrato
                              // è limitato, la velocità salvata resta quella.
                              value: impostazioni.paroleAlMinuto
                                  .clamp(100, 1000)
                                  .toDouble(),
                              min: 100,
                              max: 1000,
                              divisions: 36,
                              activeColor: _accent,
                              onChanged: (valore) {
                                ref
                                    .read(impostazioniLetturaProvider.notifier)
                                    .aggiorna(
                                      impostazioni.copyWith(
                                        paroleAlMinuto: valore.round(),
                                      ),
                                    );
                                if (_inRiproduzione) {
                                  _programmaProssimaParola(contenuto);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Fogli: indice, ricerca, segnalibri, impostazioni
  // -------------------------------------------------------------------------

  void _mostraIndice(ContenutoLibro contenuto) {
    final voci = contenuto.indice.isNotEmpty
        ? contenuto.indice
        : [
            for (final capitolo in contenuto.capitoli)
              VoceIndice(
                titolo: capitolo.titolo,
                parola: capitolo.parolaIniziale,
              ),
          ];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: voci.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Questo libro non ha un indice.'),
              )
            : ListView.builder(
                shrinkWrap: true,
                itemCount: voci.length,
                itemBuilder: (context, indice) {
                  final voce = voci[indice];
                  final corrente =
                      voce.parola <= _parolaCorrente &&
                      (indice == voci.length - 1 ||
                          voci[indice + 1].parola > _parolaCorrente);
                  return ListTile(
                    contentPadding: EdgeInsets.only(
                      left: 16.0 + voce.livello * 18,
                      right: 16,
                    ),
                    title: Text(
                      voce.titolo,
                      style: TextStyle(
                        fontWeight: corrente
                            ? FontWeight.bold
                            : FontWeight.normal,
                        color: corrente ? _accent : null,
                      ),
                    ),
                    trailing: voce.paginaPdf > 0
                        ? Text('p. ${voce.paginaPdf}')
                        : null,
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _fermaRsvp();
                      _vaiAParola(voce.parola, contenuto);
                    },
                  );
                },
              ),
      ),
    );
  }

  void _mostraRicerca(ContenutoLibro contenuto) {
    if (!contenuto.haTesto) {
      _mostraMessaggio('Questo libro non ha testo da cercare.');
      return;
    }
    final controller = TextEditingController();
    var risultati = <RisultatoRicercaLibro>[];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setStateSheet) => SafeArea(
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    controller: controller,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Cerca una parola o una frase',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (valore) {
                      setStateSheet(() {
                        risultati = valore.trim().length < 2
                            ? []
                            : cercaNelLibro(contenuto, valore);
                      });
                    },
                  ),
                ),
                if (controller.text.trim().length >= 2 && risultati.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('Nessun risultato.'),
                  ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: risultati.length,
                    itemBuilder: (context, indice) {
                      final risultato = risultati[indice];
                      return ListTile(
                        title: RichText(
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          text: TextSpan(
                            style: DefaultTextStyle.of(context).style,
                            children: [
                              TextSpan(text: '${risultato.prima} '),
                              TextSpan(
                                text: risultato.corrispondenza,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: _accent,
                                ),
                              ),
                              TextSpan(text: ' ${risultato.dopo}'),
                            ],
                          ),
                        ),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          _fermaRsvp();
                          _vaiAParola(risultato.parola, contenuto);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(controller.dispose);
  }

  void _mostraSegnalibri(ContenutoLibro contenuto) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => Consumer(
        builder: (context, ref, _) {
          final libri = ref.watch(libriStreamProvider).value ?? const [];
          Libro? libroAggiornato;
          for (final libro in libri) {
            if (libro.id == widget.libro.id) libroAggiornato = libro;
          }
          final segnalibri = libroAggiornato?.segnalibri ?? const [];
          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.bookmark_add, color: _accent),
                  title: const Text('Segna questa posizione'),
                  onTap: () async {
                    final capitolo = contenuto.capitoloDiParola(
                      _parolaCorrente,
                    );
                    final totale = contenuto.parole.length;
                    final percentuale = totale <= 1
                        ? 0
                        : (_parolaCorrente / (totale - 1) * 100).round();
                    final etichetta = capitolo == null
                        ? 'Al $percentuale%'
                        : '${capitolo.titolo} · $percentuale%';
                    final nuovi = [
                      ...segnalibri,
                      SegnalibroLibro(
                        parola: _parolaCorrente,
                        etichetta: etichetta,
                        creatoIl: DateTime.now(),
                      ),
                    ]..sort((a, b) => a.parola.compareTo(b.parola));
                    await ref
                        .read(libriServiceProvider)
                        .aggiornaSegnalibri(widget.libro.id, nuovi);
                    if (sheetContext.mounted) Navigator.pop(sheetContext);
                    _mostraMessaggio('Segnalibro aggiunto.');
                  },
                ),
                const Divider(height: 1),
                if (segnalibri.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Nessun segnalibro per questo libro.'),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: segnalibri.length,
                      itemBuilder: (context, indice) {
                        final segnalibro = segnalibri[indice];
                        return ListTile(
                          leading: const Icon(Icons.bookmark, color: _accent),
                          title: Text(segnalibro.etichetta),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            tooltip: 'Elimina segnalibro',
                            onPressed: () async {
                              final nuovi = [...segnalibri]..removeAt(indice);
                              await ref
                                  .read(libriServiceProvider)
                                  .aggiornaSegnalibri(widget.libro.id, nuovi);
                            },
                          ),
                          onTap: () {
                            Navigator.pop(sheetContext);
                            _fermaRsvp();
                            _vaiAParola(segnalibro.parola, contenuto);
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _mostraImpostazioni() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => Consumer(
        builder: (context, ref, _) {
          final impostazioni = ref.watch(impostazioniLetturaProvider);
          final notifier = ref.read(impostazioniLetturaProvider.notifier);
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Impostazioni di lettura',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Text('A', style: TextStyle(fontSize: 13)),
                      Expanded(
                        child: Slider(
                          value: impostazioni.dimensioneCarattere,
                          min: 14,
                          max: 28,
                          divisions: 14,
                          activeColor: _accent,
                          onChanged: (valore) => notifier.aggiorna(
                            impostazioni.copyWith(dimensioneCarattere: valore),
                          ),
                        ),
                      ),
                      const Text('A', style: TextStyle(fontSize: 22)),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Carattere con grazie'),
                    subtitle: const Text('Come nei libri stampati'),
                    value: impostazioni.serif,
                    activeThumbColor: _accent,
                    onChanged: (valore) =>
                        notifier.aggiorna(impostazioni.copyWith(serif: valore)),
                  ),
                  Row(
                    children: [
                      const Text('Interlinea'),
                      Expanded(
                        child: Slider(
                          value: impostazioni.interlinea,
                          min: 1.2,
                          max: 2.0,
                          divisions: 8,
                          activeColor: _accent,
                          onChanged: (valore) => notifier.aggiorna(
                            impostazioni.copyWith(interlinea: valore),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text('Tema'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final tema in TemaLettura.values)
                        ChoiceChip(
                          label: Text(tema.label),
                          selected: impostazioni.tema == tema,
                          selectedColor: _accent.withValues(alpha: 0.25),
                          onSelected: (_) => notifier.aggiorna(
                            impostazioni.copyWith(tema: tema),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text('Parole alla volta (lettura veloce)'),
                  const SizedBox(height: 8),
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 1, label: Text('1')),
                      ButtonSegment(value: 2, label: Text('2')),
                      ButtonSegment(value: 3, label: Text('3')),
                    ],
                    selected: {impostazioni.parolePerVolta},
                    onSelectionChanged: (scelta) => notifier.aggiorna(
                      impostazioni.copyWith(parolePerVolta: scelta.first),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
