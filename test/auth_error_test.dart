import 'package:flutter_test/flutter_test.dart';
import 'package:scheduling/providers/auth_provider.dart';

void main() {
  group('messaggioErroreAuth', () {
    test('credenziali errate danno un messaggio unico e chiaro', () {
      expect(
        messaggioErroreAuth('invalid-credential'),
        'Email o password non corretti.',
      );
      expect(
        messaggioErroreAuth('wrong-password'),
        'Email o password non corretti.',
      );
      expect(
        messaggioErroreAuth('user-not-found'),
        'Email o password non corretti.',
      );
    });

    test('email non valida', () {
      expect(
        messaggioErroreAuth('invalid-email'),
        'Indirizzo email non valido.',
      );
    });

    test('codici sconosciuti hanno un messaggio generico', () {
      expect(messaggioErroreAuth('qualcosa'), 'Accesso non riuscito. Riprova.');
    });
  });
}
