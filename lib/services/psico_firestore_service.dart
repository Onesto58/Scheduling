import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/sync_appointment.dart';
import '../models/sync_payment.dart';
import '../models/sync_recurrence.dart';

/// Servizio Firestore del modulo Psico.
///
/// Stream in tempo reale e salvataggi per ID, con l'interfaccia usata
/// dai provider. Le regole Firestore permettono lettura e scrittura
/// solo all'account di Luca.
class PsicoFirestoreService {
  PsicoFirestoreService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _appuntamenti =>
      _firestore.collection('psico_appuntamenti');

  CollectionReference<Map<String, dynamic>> get _pagamenti =>
      _firestore.collection('psico_pagamenti');

  CollectionReference<Map<String, dynamic>> get _ricorrenze =>
      _firestore.collection('psico_ricorrenze');

  CollectionReference<Map<String, dynamic>> get _regolePrezzo =>
      _firestore.collection('psico_regole_prezzo');

  // --- Appuntamenti ---

  Stream<List<SyncAppointment>> getAppointments() {
    return _appuntamenti.snapshots().map((snapshot) {
      final appuntamenti = snapshot.docs
          .map((doc) => SyncAppointment.fromMap(doc.data(), doc.id))
          .toList();
      appuntamenti.sort((a, b) {
        final perData = a.date.compareTo(b.date);
        if (perData != 0) return perData;
        return confrontaIdPsico(a.id, b.id);
      });
      return appuntamenti;
    });
  }

  Future<String> saveAppointment(SyncAppointment appointment) async {
    if (appointment.id.isEmpty) {
      final doc = await _appuntamenti.add(appointment.toMap());
      return doc.id;
    }
    await _appuntamenti
        .doc(appointment.id)
        .set(appointment.toMap(), SetOptions(merge: true));
    return appointment.id;
  }

  Future<void> deleteAppointment(String id) async {
    await _appuntamenti.doc(id).delete();
  }

  // --- Pagamenti ---

  Stream<List<SyncPayment>> getPayments() {
    return _pagamenti.snapshots().map((snapshot) {
      final pagamenti = snapshot.docs
          .map((doc) => SyncPayment.fromMap(doc.data(), doc.id))
          .toList();
      pagamenti.sort((a, b) {
        final perData = a.paidOn.compareTo(b.paidOn);
        if (perData != 0) return perData;
        return confrontaIdPsico(a.id, b.id);
      });
      return pagamenti;
    });
  }

  Future<String> savePayment(SyncPayment payment) async {
    if (payment.id.isEmpty) {
      final doc = await _pagamenti.add(payment.toMap());
      return doc.id;
    }
    await _pagamenti
        .doc(payment.id)
        .set(payment.toMap(), SetOptions(merge: true));
    return payment.id;
  }

  // --- Ricorrenze ---

  Stream<List<SyncRecurrence>> getRecurrences() {
    return _ricorrenze.snapshots().map((snapshot) {
      final ricorrenze = snapshot.docs
          .map((doc) => SyncRecurrence.fromMap(doc.data(), doc.id))
          .toList();
      ricorrenze.sort((a, b) => confrontaIdPsico(a.id, b.id));
      return ricorrenze;
    });
  }

  Future<String> saveRecurrence(SyncRecurrence recurrence) async {
    if (recurrence.id.isEmpty) {
      final doc = await _ricorrenze.add(recurrence.toMap());
      return doc.id;
    }
    await _ricorrenze
        .doc(recurrence.id)
        .set(recurrence.toMap(), SetOptions(merge: true));
    return recurrence.id;
  }

  // --- Regole prezzo ---

  Stream<List<SyncPriceRule>> getPriceRules() {
    return _regolePrezzo.snapshots().map((snapshot) {
      final regole = snapshot.docs
          .map((doc) => SyncPriceRule.fromMap(doc.data(), doc.id))
          .toList();
      regole.sort((a, b) => confrontaIdPsico(a.id, b.id));
      return regole;
    });
  }

  Future<String> savePriceRule(SyncPriceRule rule) async {
    if (rule.id.isEmpty) {
      final doc = await _regolePrezzo.add(rule.toMap());
      return doc.id;
    }
    await _regolePrezzo.doc(rule.id).set(rule.toMap(), SetOptions(merge: true));
    return rule.id;
  }
}

/// Confronto tra ID che ordina gli ID numerici per valore numerico
/// e li mette prima degli ID automatici Firestore.
int confrontaIdPsico(String a, String b) {
  final numeroA = int.tryParse(a);
  final numeroB = int.tryParse(b);
  if (numeroA != null && numeroB != null) {
    return numeroA.compareTo(numeroB);
  }
  if (numeroA != null) return -1;
  if (numeroB != null) return 1;
  return a.compareTo(b);
}
