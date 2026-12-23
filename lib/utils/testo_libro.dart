import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/libro.dart';

/// Divide i blocchi di testo in parole, conservando grassetto e corsivo.
///
/// Restituisce le parole e, per ogni blocco, l'indice della sua prima
/// parola (per i blocchi senza testo, l'indice della parola successiva).
({List<ParolaLibro> parole, List<int> parolaInizialeBlocco}) tokenizzaBlocchi(
  List<BloccoLibro> blocchi,
) {
  final parole = <ParolaLibro>[];
  final parolaInizialeBlocco = <int>[];

  for (var b = 0; b < blocchi.length; b++) {
    final blocco = blocchi[b];
    parolaInizialeBlocco.add(parole.length);
    if (!_bloccoHaTesto(blocco.tipo)) continue;

    // Espande i segmenti in caratteri con il loro stile, così una parola
    // spezzata tra due segmenti (es. "par<b>ola</b>") resta una parola sola.
    final caratteri = <String>[];
    final grassetti = <bool>[];
    final corsivi = <bool>[];
    for (final segmento in blocco.segmenti) {
      for (final runa in segmento.testo.runes) {
        caratteri.add(String.fromCharCode(runa));
        grassetti.add(segmento.grassetto);
        corsivi.add(segmento.corsivo);
      }
    }

    final paroleBlocco = <ParolaLibro>[];
    var inizio = -1;
    void chiudiParola(int fine) {
      if (inizio < 0) return;
      final testo = caratteri.sublist(inizio, fine).join();
      paroleBlocco.add(
        ParolaLibro(
          testo: testo,
          blocco: b,
          capitolo: blocco.capitolo,
          grassetto: grassetti[inizio],
          corsivo: corsivi[inizio],
          fineFrase: _chiudeFrase(testo),
          paginaPdf: blocco.paginaPdf,
        ),
      );
      inizio = -1;
    }

    for (var i = 0; i < caratteri.length; i++) {
      if (_eSpazio(caratteri[i])) {
        chiudiParola(i);
      } else if (inizio < 0) {
        inizio = i;
      }
    }
    chiudiParola(caratteri.length);

    if (paroleBlocco.isNotEmpty) {
      final ultima = paroleBlocco.last;
      paroleBlocco[paroleBlocco.length - 1] = ParolaLibro(
        testo: ultima.testo,
        blocco: ultima.blocco,
        capitolo: ultima.capitolo,
        grassetto: ultima.grassetto,
        corsivo: ultima.corsivo,
        fineFrase: ultima.fineFrase,
        fineParagrafo: true,
        paginaPdf: ultima.paginaPdf,
      );
    }
    parole.addAll(paroleBlocco);
  }

  return (parole: parole, parolaInizialeBlocco: parolaInizialeBlocco);
}

bool _bloccoHaTesto(TipoBlocco tipo) {
  return tipo == TipoBlocco.paragrafo ||
      tipo == TipoBlocco.titolo ||
      tipo == TipoBlocco.citazione ||
      tipo == TipoBlocco.elementoLista;
}

bool _eSpazio(String carattere) {
  return carattere == ' ' ||
      carattere == '\n' ||
      carattere == '\r' ||
      carattere == '\t' ||
      carattere == '\u00A0' ||
      carattere == '\u202F';
}

/// Vero se la parola chiude una frase (punto, punto esclamativo, ...),
/// ignorando virgolette e parentesi finali e le iniziali puntate ("G.").
bool _chiudeFrase(String parola) {
  var testo = parola;
  while (testo.isNotEmpty && '»"\'’”)]'.contains(testo[testo.length - 1])) {
    testo = testo.substring(0, testo.length - 1);
  }
  if (testo.isEmpty) return false;
  final ultima = testo[testo.length - 1];
  if (ultima == '!' || ultima == '?' || ultima == '…') return true;
  if (ultima != '.') return false;
  // Un'iniziale puntata ("G.") non chiude la frase.
  final corpo = testo.substring(0, testo.length - 1);
  if (corpo.length == 1 && corpo.toUpperCase() == corpo) return false;
  return true;
}

/// Divide una parola in (prima, lettera focale, dopo) per la lettura
/// veloce: la lettera focale è il punto su cui l'occhio si ferma, sempre
/// nella stessa posizione sullo schermo (metodo Spritz).
(String, String, String) dividiPerLetteraFocale(String parola) {
  final rune = parola.runes.toList();
  if (rune.isEmpty) return ('', '', '');

  // Il nucleo della parola: salta la punteggiatura iniziale.
  var inizio = 0;
  while (inizio < rune.length && !_eLettera(rune[inizio])) {
    inizio++;
  }
  var fine = rune.length;
  while (fine > inizio && !_eLettera(rune[fine - 1])) {
    fine--;
  }
  final lunghezza = fine - inizio;
  final focaleRelativa = switch (lunghezza) {
    <= 1 => 0,
    <= 5 => 1,
    <= 9 => 2,
    <= 13 => 3,
    _ => 4,
  };
  final focale = math.min(inizio + focaleRelativa, rune.length - 1);
  return (
    String.fromCharCodes(rune.sublist(0, focale)),
    String.fromCharCodes(rune.sublist(focale, focale + 1)),
    String.fromCharCodes(rune.sublist(focale + 1)),
  );
}

bool _eLettera(int runa) {
  final carattere = String.fromCharCode(runa);
  return RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(carattere);
}

/// Quanto resta sullo schermo una parola nella lettura veloce, in base
/// alla velocità scelta e alla punteggiatura.
Duration durataParola(ParolaLibro parola, int paroleAlMinuto) {
  final base = 60000 / paroleAlMinuto;
  var moltiplicatore = 1.0;
  if (parola.testo.length > 8) moltiplicatore *= 1.2;
  if (parola.fineParagrafo) {
    moltiplicatore *= 2.6;
  } else if (parola.fineFrase) {
    moltiplicatore *= 2.0;
  } else if (_finisceConPausaBreve(parola.testo)) {
    moltiplicatore *= 1.5;
  }
  return Duration(milliseconds: math.max(40, (base * moltiplicatore).round()));
}

bool _finisceConPausaBreve(String parola) {
  var testo = parola;
  while (testo.isNotEmpty && '»"\'’”)]'.contains(testo[testo.length - 1])) {
    testo = testo.substring(0, testo.length - 1);
  }
  if (testo.isEmpty) return false;
  final ultima = testo[testo.length - 1];
  return ultima == ',' || ultima == ';' || ultima == ':';
}

/// L'indice della prima parola della frase che contiene [indice].
int _inizioFrase(List<ParolaLibro> parole, int indice) {
  var i = math.min(indice, parole.length - 1);
  while (i > 0 && !parole[i - 1].fineFrase && !parole[i - 1].fineParagrafo) {
    i--;
  }
  return i;
}

/// L'indice della prima parola della frase precedente a [indice]: se
/// [indice] è in mezzo a una frase, torna al suo inizio; se è già
/// all'inizio, va all'inizio della frase prima.
int inizioFrasePrecedente(List<ParolaLibro> parole, int indice) {
  final inizio = _inizioFrase(parole, indice);
  if (inizio < indice) return inizio;
  if (inizio <= 0) return 0;
  return _inizioFrase(parole, inizio - 1);
}

/// L'indice della prima parola della frase successiva a [indice].
int inizioFraseSuccessiva(List<ParolaLibro> parole, int indice) {
  var i = indice;
  while (i < parole.length - 1 &&
      !parole[i].fineFrase &&
      !parole[i].fineParagrafo) {
    i++;
  }
  return math.min(i + 1, parole.length - 1);
}

/// Un risultato della ricerca nel testo del libro.
class RisultatoRicercaLibro {
  final int parola;
  final String prima;
  final String corrispondenza;
  final String dopo;

  const RisultatoRicercaLibro({
    required this.parola,
    required this.prima,
    required this.corrispondenza,
    required this.dopo,
  });
}

/// Cerca [query] tra le parole del libro (anche come frase di più parole),
/// senza distinguere maiuscole e accenti.
List<RisultatoRicercaLibro> cercaNelLibro(
  ContenutoLibro contenuto,
  String query, {
  int massimoRisultati = 100,
}) {
  final termini = _normalizza(
    query,
  ).split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
  if (termini.isEmpty) return const [];

  final parole = contenuto.parole;
  final normalizzate = parole.map((p) => _normalizza(p.testo)).toList();
  final risultati = <RisultatoRicercaLibro>[];

  for (var i = 0; i + termini.length <= parole.length; i++) {
    var combacia = true;
    for (var t = 0; t < termini.length; t++) {
      if (!normalizzate[i + t].contains(termini[t])) {
        combacia = false;
        break;
      }
    }
    if (!combacia) continue;
    final da = math.max(0, i - 6);
    final a = math.min(parole.length, i + termini.length + 8);
    risultati.add(
      RisultatoRicercaLibro(
        parola: i,
        prima: parole.sublist(da, i).map((p) => p.testo).join(' '),
        corrispondenza: parole
            .sublist(i, i + termini.length)
            .map((p) => p.testo)
            .join(' '),
        dopo: parole
            .sublist(i + termini.length, a)
            .map((p) => p.testo)
            .join(' '),
      ),
    );
    if (risultati.length >= massimoRisultati) break;
  }
  return risultati;
}

const Map<String, String> _accenti = {
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ä': 'a',
  'ã': 'a',
  'è': 'e',
  'é': 'e',
  'ê': 'e',
  'ë': 'e',
  'ì': 'i',
  'í': 'i',
  'î': 'i',
  'ï': 'i',
  'ò': 'o',
  'ó': 'o',
  'ô': 'o',
  'ö': 'o',
  'õ': 'o',
  'ù': 'u',
  'ú': 'u',
  'û': 'u',
  'ü': 'u',
  'ç': 'c',
  'ñ': 'n',
};

String _normalizza(String testo) {
  final buffer = StringBuffer();
  for (final runa in testo.toLowerCase().runes) {
    final carattere = String.fromCharCode(runa);
    buffer.write(_accenti[carattere] ?? carattere);
  }
  return buffer.toString();
}

// ---------------------------------------------------------------------------
// Impaginazione
// ---------------------------------------------------------------------------

/// Una porzione di blocco mostrata in una pagina.
class PorzionePagina {
  final int blocco;

  /// Parole del blocco mostrate in questa porzione (da [parolaDa] a
  /// [parolaA], esclusa). Per le immagini le due sono uguali.
  final int parolaDa;
  final int parolaA;

  /// Altezza riservata all'immagine; 0 per le porzioni di testo.
  final double altezzaImmagine;

  const PorzionePagina({
    required this.blocco,
    required this.parolaDa,
    required this.parolaA,
    this.altezzaImmagine = 0,
  });

  bool get eImmagine => altezzaImmagine > 0;
}

/// Una pagina calcolata del libro.
class PaginaLibro {
  final List<PorzionePagina> porzioni;
  final int parolaIniziale;
  final int parolaFinale;

  const PaginaLibro({
    required this.porzioni,
    required this.parolaIniziale,
    required this.parolaFinale,
  });
}

/// Lo stile di base del testo di un blocco, condiviso tra impaginazione e
/// visualizzazione così le righe misurate sono quelle mostrate.
TextStyle stileBlocco({
  required TipoBlocco tipo,
  required int livelloTitolo,
  required double dimensioneCarattere,
  required bool serif,
  required double interlinea,
  required Color colore,
}) {
  final famiglie = serif
      ? const ['Georgia', 'Times New Roman', 'serif']
      : const ['Roboto', 'Helvetica', 'sans-serif'];
  var dimensione = dimensioneCarattere;
  var peso = FontWeight.normal;
  if (tipo == TipoBlocco.titolo) {
    peso = FontWeight.bold;
    dimensione = switch (livelloTitolo) {
      <= 1 => dimensioneCarattere * 1.5,
      2 => dimensioneCarattere * 1.3,
      _ => dimensioneCarattere * 1.15,
    };
  }
  return TextStyle(
    fontSize: dimensione,
    height: interlinea,
    fontWeight: peso,
    color: colore,
    fontFamilyFallback: famiglie,
  );
}

/// Lo stile di una singola parola (grassetto/corsivo sopra lo stile base).
TextStyle stileParola(TextStyle base, ParolaLibro parola) {
  return base.copyWith(
    fontWeight: parola.grassetto ? FontWeight.bold : base.fontWeight,
    fontStyle: parola.corsivo ? FontStyle.italic : FontStyle.normal,
  );
}

/// Il rientro a sinistra di un blocco (citazioni ed elenchi).
double rientroBlocco(TipoBlocco tipo) {
  return (tipo == TipoBlocco.citazione || tipo == TipoBlocco.elementoLista)
      ? 18
      : 0;
}

/// L'allineamento del testo di un blocco.
TextAlign allineamentoBlocco(TipoBlocco tipo) {
  return tipo == TipoBlocco.paragrafo ? TextAlign.justify : TextAlign.left;
}

/// Costruisce il testo formattato di una porzione di blocco (parole da
/// [parolaDa] a [parolaA]), usato sia per misurare sia per mostrare.
TextSpan costruisciSpanPorzione({
  required ContenutoLibro contenuto,
  required int blocco,
  required int parolaDa,
  required int parolaA,
  required TextStyle stileBase,
}) {
  final bloccoLibro = contenuto.blocchi[blocco];
  final spans = <TextSpan>[];
  if (bloccoLibro.tipo == TipoBlocco.elementoLista &&
      parolaDa == contenuto.parolaInizialeBlocco[blocco]) {
    spans.add(TextSpan(text: '• ', style: stileBase));
  }
  for (var i = parolaDa; i < parolaA; i++) {
    final parola = contenuto.parole[i];
    spans.add(
      TextSpan(
        text: i == parolaA - 1 ? parola.testo : '${parola.testo} ',
        style: stileParola(stileBase, parola),
      ),
    );
  }
  return TextSpan(children: spans);
}

/// Calcola le pagine del libro per una data area di lettura.
///
/// Le righe sono misurate con lo stesso motore di layout che le mostra,
/// quindi una pagina contiene esattamente le righe che ci stanno.
class Impaginatore {
  final ContenutoLibro contenuto;
  final double larghezza;
  final double altezza;
  final double dimensioneCarattere;
  final bool serif;
  final double interlinea;

  const Impaginatore({
    required this.contenuto,
    required this.larghezza,
    required this.altezza,
    required this.dimensioneCarattere,
    required this.serif,
    required this.interlinea,
  });

  double get _spazioParagrafo => dimensioneCarattere * 0.55;

  List<PaginaLibro> impagina() {
    final pagine = <PaginaLibro>[];
    var porzioni = <PorzionePagina>[];
    var altezzaUsata = 0.0;
    var parolaInizialePagina = 0;
    var parolaFinalePagina = 0;

    final blocchiInizioCapitolo = {
      for (final capitolo in contenuto.capitoli) capitolo.bloccoIniziale,
    };

    void chiudiPagina() {
      if (porzioni.isEmpty) return;
      pagine.add(
        PaginaLibro(
          porzioni: porzioni,
          parolaIniziale: parolaInizialePagina,
          parolaFinale: parolaFinalePagina,
        ),
      );
      porzioni = <PorzionePagina>[];
      altezzaUsata = 0;
      parolaInizialePagina = parolaFinalePagina;
    }

    void aggiungiPorzione(PorzionePagina porzione, double altezzaPorzione) {
      porzioni.add(porzione);
      altezzaUsata += altezzaPorzione;
      if (porzione.parolaA > parolaFinalePagina) {
        parolaFinalePagina = porzione.parolaA;
      }
    }

    for (var b = 0; b < contenuto.blocchi.length; b++) {
      final blocco = contenuto.blocchi[b];
      final parolaBlocco = contenuto.parolaInizialeBlocco[b];

      if (blocco.tipo == TipoBlocco.saltoPagina) {
        chiudiPagina();
        continue;
      }
      if (b > 0 && blocchiInizioCapitolo.contains(b)) {
        chiudiPagina();
      }

      if (blocco.tipo == TipoBlocco.separatore) {
        final altezzaSep = dimensioneCarattere * 1.4;
        if (altezzaUsata + altezzaSep > altezza && porzioni.isNotEmpty) {
          chiudiPagina();
        }
        aggiungiPorzione(
          PorzionePagina(
            blocco: b,
            parolaDa: parolaBlocco,
            parolaA: parolaBlocco,
          ),
          altezzaSep,
        );
        continue;
      }

      if (blocco.tipo == TipoBlocco.immagine) {
        var altezzaImmagine = larghezza / blocco.rapportoImmagine;
        altezzaImmagine = math.min(altezzaImmagine, altezza * 0.62);
        final spazio = porzioni.isEmpty ? 0.0 : _spazioParagrafo;
        if (altezzaUsata + spazio + altezzaImmagine > altezza &&
            porzioni.isNotEmpty) {
          chiudiPagina();
        }
        aggiungiPorzione(
          PorzionePagina(
            blocco: b,
            parolaDa: parolaBlocco,
            parolaA: parolaBlocco,
            altezzaImmagine: altezzaImmagine,
          ),
          (porzioni.length > 1 ? spazio : 0) + altezzaImmagine,
        );
        continue;
      }

      if (!_bloccoHaTesto(blocco.tipo)) continue;
      final parolaFineBlocco = b + 1 < contenuto.parolaInizialeBlocco.length
          ? contenuto.parolaInizialeBlocco[b + 1]
          : contenuto.parole.length;
      if (parolaFineBlocco <= parolaBlocco) continue;

      final righe = _righeBlocco(b, parolaBlocco, parolaFineBlocco);
      var spazioPrima = porzioni.isEmpty
          ? 0.0
          : (blocco.tipo == TipoBlocco.titolo
                ? dimensioneCarattere * 0.9
                : _spazioParagrafo);

      var rigaCorrente = 0;
      while (rigaCorrente < righe.length) {
        final riga = righe[rigaCorrente];
        if (altezzaUsata + spazioPrima + riga.altezza > altezza &&
            porzioni.isNotEmpty) {
          chiudiPagina();
          spazioPrima = 0;
          continue;
        }
        // Raggruppa in una porzione tutte le righe del blocco che stanno
        // in questa pagina.
        var altezzaPorzione = spazioPrima;
        var ultimaRiga = rigaCorrente;
        while (ultimaRiga < righe.length &&
            altezzaUsata + altezzaPorzione + righe[ultimaRiga].altezza <=
                altezza) {
          altezzaPorzione += righe[ultimaRiga].altezza;
          ultimaRiga++;
        }
        if (ultimaRiga == rigaCorrente) {
          // Una singola riga più alta della pagina (carattere enorme):
          // la mettiamo comunque, per non bloccarsi.
          altezzaPorzione += righe[rigaCorrente].altezza;
          ultimaRiga++;
        }
        aggiungiPorzione(
          PorzionePagina(
            blocco: b,
            parolaDa: righe[rigaCorrente].parolaDa,
            parolaA: righe[ultimaRiga - 1].parolaA,
          ),
          altezzaPorzione,
        );
        rigaCorrente = ultimaRiga;
        spazioPrima = 0;
      }
    }
    chiudiPagina();
    return pagine;
  }

  /// Le righe di un blocco, misurate con il motore di layout di Flutter.
  List<({int parolaDa, int parolaA, double altezza})> _righeBlocco(
    int blocco,
    int parolaDa,
    int parolaA,
  ) {
    final bloccoLibro = contenuto.blocchi[blocco];
    final stile = stileBlocco(
      tipo: bloccoLibro.tipo,
      livelloTitolo: bloccoLibro.livelloTitolo,
      dimensioneCarattere: dimensioneCarattere,
      serif: serif,
      interlinea: interlinea,
      colore: Colors.black,
    );
    final span = costruisciSpanPorzione(
      contenuto: contenuto,
      blocco: blocco,
      parolaDa: parolaDa,
      parolaA: parolaA,
      stileBase: stile,
    );
    final larghezzaTesto = larghezza - rientroBlocco(bloccoLibro.tipo);
    final painter = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
      textAlign: allineamentoBlocco(bloccoLibro.tipo),
    )..layout(maxWidth: larghezzaTesto);

    // Intervallo di caratteri di ogni parola nel testo del blocco.
    final iniziCarattere = <int>[];
    var posizione = 0;
    if (bloccoLibro.tipo == TipoBlocco.elementoLista) posizione = 2;
    for (var i = parolaDa; i < parolaA; i++) {
      iniziCarattere.add(posizione);
      posizione += contenuto.parole[i].testo.length + 1;
    }

    final metriche = painter.computeLineMetrics();
    final righe = <({int parolaDa, int parolaA, double altezza})>[];
    var offset = 0;
    final lunghezzaTesto = span.toPlainText().length;
    var indiceRiga = 0;
    while (offset < lunghezzaTesto) {
      final confine = painter.getLineBoundary(TextPosition(offset: offset));
      if (confine.end <= offset) break;
      final altezzaRiga = indiceRiga < metriche.length
          ? metriche[indiceRiga].height
          : painter.preferredLineHeight;
      var da = parolaA;
      var a = parolaDa;
      for (var w = 0; w < iniziCarattere.length; w++) {
        if (iniziCarattere[w] >= confine.start &&
            iniziCarattere[w] < confine.end) {
          da = math.min(da, parolaDa + w);
          a = math.max(a, parolaDa + w + 1);
        }
      }
      if (a > da) {
        righe.add((parolaDa: da, parolaA: a, altezza: altezzaRiga));
      }
      offset = confine.end;
      indiceRiga++;
    }
    final altezzaPreferita = painter.preferredLineHeight;
    painter.dispose();
    if (righe.isEmpty) {
      righe.add((
        parolaDa: parolaDa,
        parolaA: parolaA,
        altezza: altezzaPreferita,
      ));
    }
    return righe;
  }
}

/// Decide la parola corrente dopo un cambio pagina nella vista testo.
///
/// Senza salto programmatico ([destinazioneSalto] nullo) la posizione segue
/// la pagina mostrata: resta la parola corrente se è in pagina, altrimenti
/// diventa la prima parola della pagina.
///
/// Durante un salto programmatico verso [destinazioneSalto] (ad esempio il
/// ritorno dalla lettura parola per parola), le pagine attraversate
/// dall'animazione non devono spostare la posizione: ritorna null finché la
/// pagina mostrata non contiene la destinazione, poi ritorna la destinazione.
int? parolaDopoCambioPagina({
  required int parolaCorrente,
  required int? destinazioneSalto,
  required int parolaInizialePagina,
  required int parolaFinalePagina,
}) {
  bool inPagina(int parola) =>
      parola >= parolaInizialePagina && parola < parolaFinalePagina;
  if (destinazioneSalto != null) {
    return inPagina(destinazioneSalto) ? destinazioneSalto : null;
  }
  return inPagina(parolaCorrente) ? parolaCorrente : parolaInizialePagina;
}

/// Azione di un tocco nella vista parola per parola, in base alla zona
/// toccata (schema disegnato da Luca il 22 dicembre 2026).
enum AzioneToccoLetturaVeloce {
  /// Zona sinistra (gialla): indietro di una parola.
  indietro,

  /// Zona destra (blu): avanti di una parola.
  avanti,

  /// Zona inferiore (verde) e colonna centrale: pausa o ripresa.
  /// I pulsanti e lo slider dentro la zona verde hanno la precedenza:
  /// se il tocco li colpisce, vale il pulsante e questa azione non scatta.
  pausaRiprendi,
}

/// Frazione dell'altezza della vista parola per parola occupata
/// dall'anteprima della pagina intera (zona gialla dello schema di Luca
/// del 23 dicembre 2026). Sotto l'anteprima c'è la fascia con la parola
/// in riproduzione (zona blu), poi i controlli. La stessa frazione è il
/// confine delle zone di tocco: sopra si sposta di una parola, sotto si
/// mette in pausa o si riprende.
const double frazioneAltezzaAnteprimaPagina = 0.55;

/// Decide l'azione di un tocco nella lettura parola per parola dalle
/// frazioni (0..1) della posizione dentro la vista: la parte inferiore
/// (oltre l'anteprima della pagina) mette in pausa o riprende, nella
/// parte superiore il terzo sinistro torna indietro di una parola, il
/// terzo destro va avanti di una parola e la colonna centrale mette in
/// pausa o riprende.
AzioneToccoLetturaVeloce azioneToccoLetturaVeloce({
  required double frazioneX,
  required double frazioneY,
}) {
  if (frazioneY > frazioneAltezzaAnteprimaPagina) {
    return AzioneToccoLetturaVeloce.pausaRiprendi;
  }
  if (frazioneX < 0.35) return AzioneToccoLetturaVeloce.indietro;
  if (frazioneX > 0.65) return AzioneToccoLetturaVeloce.avanti;
  return AzioneToccoLetturaVeloce.pausaRiprendi;
}

/// La pagina (indice in [pagine]) che contiene la parola [parola].
int paginaDiParola(List<PaginaLibro> pagine, int parola) {
  var inizio = 0;
  var fine = pagine.length - 1;
  var risultato = 0;
  while (inizio <= fine) {
    final meta = (inizio + fine) ~/ 2;
    if (pagine[meta].parolaIniziale <= parola) {
      risultato = meta;
      inizio = meta + 1;
    } else {
      fine = meta - 1;
    }
  }
  return risultato;
}
