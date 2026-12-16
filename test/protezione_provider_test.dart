import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scheduling/providers/protezione_provider.dart';
import 'package:scheduling/services/protezione_service.dart';

class _StorageAppeso extends FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) {
    // Simula un portachiavi che non risponde mai.
    return Completer<String?>().future;
  }
}

void main() {
  test('il provider completa il caricamento anche se il portachiavi '
      'non risponde', () async {
    final container = ProviderContainer(
      overrides: [
        protezioneServiceProvider.overrideWithValue(
          ProtezioneService(storage: _StorageAppeso()),
        ),
      ],
    );
    addTearDown(container.dispose);

    final iniziale = container.read(protezioneProvider);
    expect(iniziale.caricata, isFalse);

    // La verifica parte dalla schermata, come nell'app.
    unawaited(container.read(protezioneProvider.notifier).verifica());

    await Future<void>.delayed(const Duration(seconds: 5));
    final dopo = container.read(protezioneProvider);
    expect(dopo.caricata, isTrue, reason: 'caricata deve diventare true');
    expect(dopo.errore, isNotNull);
  });
}
