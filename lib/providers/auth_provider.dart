import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Stato di accesso Firebase: emette l'utente collegato, oppure null
/// se nessuno ha effettuato l'accesso. Tutta l'app è visibile solo
/// con un utente collegato; le regole Firestore consentono lettura e
/// scrittura dei dati solo a quell'account.
final authStateProvider = StreamProvider<User?>(
  (ref) => FirebaseAuth.instance.authStateChanges(),
);

final authServiceProvider = Provider<AuthService>((ref) => AuthService());

class AuthService {
  AuthService({FirebaseAuth? auth}) : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;

  Future<void> accedi({required String email, required String password}) {
    return _auth.signInWithEmailAndPassword(email: email, password: password);
  }

  Future<void> esci() => _auth.signOut();
}

/// Traduce i codici di errore di Firebase Auth in messaggi chiari.
String messaggioErroreAuth(String codice) {
  switch (codice) {
    case 'invalid-email':
      return 'Indirizzo email non valido.';
    case 'user-disabled':
      return 'Questo account è stato disattivato.';
    case 'user-not-found':
    case 'wrong-password':
    case 'invalid-credential':
      return 'Email o password non corretti.';
    case 'too-many-requests':
      return 'Troppi tentativi: riprova tra qualche minuto.';
    case 'network-request-failed':
      return 'Connessione non riuscita: controlla la rete e riprova.';
    case 'operation-not-allowed':
      return 'Accesso email/password non ancora attivato su Firebase.';
    default:
      return 'Accesso non riuscito. Riprova.';
  }
}
