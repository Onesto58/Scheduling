import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// Protezione locale del modulo Trascrizioni.
///
/// Il PIN non viene mai salvato in chiaro: nel portachiavi del
/// dispositivo (Keychain su iOS) finisce solo il suo hash con un sale
/// casuale. Lo sblocco può avvenire con il PIN oppure, se attivata,
/// con la biometria del telefono (Face ID o impronta).
///
/// Nota: è una protezione di accesso sul dispositivo. I testi
/// sincronizzati su Firestore restano quelli di sempre: per proteggerli
/// anche sul cloud servirebbe l'autenticazione Firebase con regole
/// dedicate, che è un passo separato.
class ProtezioneService {
  ProtezioneService({FlutterSecureStorage? storage, LocalAuthentication? auth})
    : _storage = storage ?? const FlutterSecureStorage(),
      _auth = auth ?? LocalAuthentication();

  final FlutterSecureStorage _storage;
  final LocalAuthentication _auth;

  static const _chiaveAttiva = 'trascrizioni_protezione_attiva';
  static const _chiaveBiometria = 'trascrizioni_protezione_biometria';
  static const _chiaveSale = 'trascrizioni_pin_sale';
  static const _chiaveHash = 'trascrizioni_pin_hash';
  static const _chiaveLunghezza = 'trascrizioni_pin_lunghezza';

  /// La protezione è disponibile su telefono e tablet. Sul web non
  /// esiste biometria e il modulo resta aperto come prima.
  bool get supportata => !kIsWeb;

  Future<bool> protezioneAttiva() async {
    if (!supportata) return false;
    return await _storage.read(key: _chiaveAttiva) == '1';
  }

  Future<bool> biometriaAttiva() async {
    if (!supportata) return false;
    return await _storage.read(key: _chiaveBiometria) == '1';
  }

  Future<bool> biometriaDisponibile() async {
    if (!supportata) return false;
    try {
      if (!await _auth.isDeviceSupported()) return false;
      final tipi = await _auth.getAvailableBiometrics();
      return tipi.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Nome da mostrare per la biometria del dispositivo.
  Future<String> nomeBiometria() async {
    try {
      final tipi = await _auth.getAvailableBiometrics();
      if (tipi.contains(BiometricType.face)) return 'Face ID';
      if (tipi.contains(BiometricType.fingerprint)) {
        return 'impronta digitale';
      }
    } catch (_) {
      // Si ricade sul nome generico qui sotto.
    }
    return 'biometria';
  }

  String _hash(String pin, String sale) {
    return sha256.convert(utf8.encode('$sale:$pin')).toString();
  }

  /// Imposta (o sostituisce) il PIN e attiva la protezione.
  Future<void> impostaPin(String pin, {required bool usaBiometria}) async {
    final casuale = Random.secure();
    final sale = base64Encode(
      List<int>.generate(16, (_) => casuale.nextInt(256)),
    );
    await _storage.write(key: _chiaveSale, value: sale);
    await _storage.write(key: _chiaveHash, value: _hash(pin, sale));
    await _storage.write(key: _chiaveLunghezza, value: '${pin.length}');
    await _storage.write(key: _chiaveAttiva, value: '1');
    await _storage.write(
      key: _chiaveBiometria,
      value: usaBiometria ? '1' : '0',
    );
  }

  Future<void> impostaBiometria(bool attiva) async {
    await _storage.write(key: _chiaveBiometria, value: attiva ? '1' : '0');
  }

  /// Lunghezza del PIN impostato (serve alla schermata di sblocco per
  /// sapere quando verificare senza contare tentativi a vuoto).
  Future<int> lunghezzaPin() async {
    final valore = await _storage.read(key: _chiaveLunghezza);
    return int.tryParse(valore ?? '') ?? 4;
  }

  Future<bool> verificaPin(String pin) async {
    final sale = await _storage.read(key: _chiaveSale);
    final hash = await _storage.read(key: _chiaveHash);
    if (sale == null || hash == null) return false;
    return _hash(pin, sale) == hash;
  }

  /// Chiede lo sblocco biometrico. Restituisce false se l'utente annulla
  /// o la biometria non è disponibile: in quel caso resta il PIN.
  Future<bool> sbloccaConBiometria() async {
    if (!supportata) return false;
    try {
      return await _auth.authenticate(
        localizedReason: 'Sblocca il modulo Trascrizioni',
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }

  /// Disattiva la protezione e cancella PIN e impostazioni salvate.
  Future<void> disattiva() async {
    await _storage.delete(key: _chiaveAttiva);
    await _storage.delete(key: _chiaveBiometria);
    await _storage.delete(key: _chiaveSale);
    await _storage.delete(key: _chiaveHash);
    await _storage.delete(key: _chiaveLunghezza);
  }
}
