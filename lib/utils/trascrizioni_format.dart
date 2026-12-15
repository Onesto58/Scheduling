import 'package:intl/intl.dart';

/// Formattazioni condivise dal modulo Trascrizioni.

String formattaDurata(Duration durata) {
  final ore = durata.inHours;
  final minuti = durata.inMinutes.remainder(60);
  final secondi = durata.inSeconds.remainder(60);
  final mm = minuti.toString().padLeft(2, '0');
  final ss = secondi.toString().padLeft(2, '0');
  if (ore > 0) return '$ore:$mm:$ss';
  return '$mm:$ss';
}

String formattaDurataSecondi(int secondiTotali) {
  return formattaDurata(Duration(seconds: secondiTotali));
}

String formattaDimensione(int byte) {
  if (byte <= 0) return '—';
  if (byte < 1024) return '$byte B';
  if (byte < 1024 * 1024) {
    return '${(byte / 1024).toStringAsFixed(0)} KB';
  }
  final mb = byte / (1024 * 1024);
  return '${mb.toStringAsFixed(mb >= 100 ? 0 : 1).replaceAll('.', ',')} MB';
}

/// Correzione di sincronia in secondi con segno, es. "+1,25 s".
String formattaOffset(int offsetMs) {
  if (offsetMs == 0) return '0 s';
  final secondi = offsetMs / 1000;
  final segno = secondi > 0 ? '+' : '−';
  final valore = secondi.abs().toStringAsFixed(2).replaceAll('.', ',');
  return '$segno$valore s';
}

String formattaDataOra(DateTime? data) {
  if (data == null) return '—';
  return DateFormat('d MMM yyyy, HH:mm', 'it_IT').format(data);
}

/// Titolo ricavato dal nome di un file audio (senza estensione).
String titoloDaNomeFile(String nomeFile) {
  var titolo = nomeFile.trim();
  titolo = titolo.replaceAll(RegExp(r'\.[^.]+$'), '');
  titolo = titolo.replaceAll(RegExp(r'[_-]+'), ' ').trim();
  if (titolo.isEmpty) return 'Registrazione';
  return titolo[0].toUpperCase() + titolo.substring(1);
}
