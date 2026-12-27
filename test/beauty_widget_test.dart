import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:intl/date_symbol_data_local.dart';
import 'package:scheduling/models/prodotto_beauty.dart';
import 'package:scheduling/providers/beauty_provider.dart';
import 'package:scheduling/providers/theme_provider.dart';
import 'package:scheduling/screens/beauty_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Foto finta 200x200 a tinta unita, generata in memoria.
final _fotoFinta = base64Encode(
  img.encodeJpg(
    img.fill(
      img.Image(width: 200, height: 200),
      color: img.ColorRgb8(30, 140, 220),
    ),
  ),
);

final _profili = [
  const ProfiloBeauty(id: '1', nome: 'Luca'),
  const ProfiloBeauty(id: '2', nome: 'Lory'),
  const ProfiloBeauty(id: '3', nome: 'Fede'),
];

List<ProdottoBeauty> _prodottiFinti() {
  final oggi = DateTime.now();
  return [
    ProdottoBeauty(
      id: '1',
      profiloId: '1',
      nome: 'Retinolo notte',
      marca: 'Neutrogena',
      categoria: 'Skincare',
      fotoBase64: _fotoFinta,
      apertoIl: oggi.subtract(const Duration(days: 200)),
      scadenzaFissa: true,
      scadenzaFissaData: oggi.subtract(const Duration(days: 20)),
      quantitaRimasta: 80,
    ),
    ProdottoBeauty(
      id: '2',
      profiloId: '1',
      nome: 'Detergente viso',
      marca: 'CeraVe',
      categoria: 'Skincare',
      fotoBase64: _fotoFinta,
      paoMesi: 12,
      apertoIl: oggi.subtract(const Duration(days: 320)),
    ),
    ProdottoBeauty(
      id: '3',
      profiloId: '1',
      nome: 'Sun gel',
      marca: 'La Roche-Posay',
      categoria: 'Solare',
      scadenzaFissa: true,
      scadenzaFissaData: oggi.add(const Duration(days: 450)),
    ),
    ProdottoBeauty(
      id: '4',
      profiloId: '1',
      nome: 'Balsamo labbra',
      marca: 'Nivea',
      categoria: 'Mani e piedi',
      paoMesi: 6,
      apertoIl: oggi.subtract(const Duration(days: 175)),
    ),
  ];
}

ThemeData _temaTest({required bool scuro}) {
  final base = scuro ? ThemeData.dark() : ThemeData.light();
  return base.copyWith(
    scaffoldBackgroundColor: scuro
        ? const Color(0xFF0F172A)
        : const Color(0xFFF8FAFC),
    colorScheme: scuro
        ? const ColorScheme.dark(
            primary: Color(0xFF1E3A8A),
            secondary: Color(0xFF3B82F6),
            surface: Color(0xFF1E293B),
            onPrimary: Colors.white,
            onSurface: Colors.white70,
          )
        : const ColorScheme.light(
            primary: Color(0xFF2563EB),
            secondary: Color(0xFF3B82F6),
            surface: Colors.white,
            onPrimary: Colors.white,
            onSurface: Color(0xFF1E293B),
          ),
    cardTheme: CardThemeData(
      color: scuro
          ? const Color(0xFF1E293B).withValues(alpha: 0.7)
          : Colors.white,
      elevation: scuro ? 0 : 2,
      shadowColor: Colors.black12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: scuro
              ? Colors.white.withValues(alpha: 0.1)
              : Colors.black.withValues(alpha: 0.05),
        ),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      centerTitle: true,
      iconTheme: scuro ? null : const IconThemeData(color: Color(0xFF0F172A)),
      titleTextStyle: scuro
          ? null
          : const TextStyle(
              color: Color(0xFF0F172A),
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
    ),
  );
}

Future<void> _montaBeauty(
  WidgetTester tester, {
  bool profiloScelto = false,
  bool scuro = false,
}) async {
  SharedPreferences.setMockInitialValues({
    'theme_mode': scuro ? 'dark' : 'light',
    if (profiloScelto) 'beauty_profilo_id': '1',
    if (profiloScelto) 'beauty_profilo_nome': 'Luca',
  });
  final prefs = await SharedPreferences.getInstance();

  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        beautyProfiliStreamProvider.overrideWith(
          (ref) => Stream.value(_profili),
        ),
        beautyProdottiStreamProvider.overrideWith(
          (ref) => Stream.value(_prodottiFinti()),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        // Tema speculare ad AppTheme ma senza Google Fonts: nei test
        // il font Outfit non è scaricabile e google_fonts lancerebbe
        // un'eccezione. Colori, card e AppBar sono gli stessi.
        theme: _temaTest(scuro: false),
        darkTheme: _temaTest(scuro: true),
        themeMode: scuro ? ThemeMode.dark : ThemeMode.light,
        home: const BeautyScreen(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  // Lascia decodificare le foto finte prima delle verifiche.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 200)),
  );
  await tester.pump();
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('it_IT', null);
  });

  testWidgets('scelta profili proporzionata, senza overflow', (tester) async {
    await _montaBeauty(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('Chi sta utilizzando l\'app?'), findsOneWidget);
    for (final nome in ['Luca', 'Lory', 'Fede']) {
      expect(find.text(nome), findsOneWidget);
      // Card a tutta larghezza, non pillole strette sul contenuto.
      final card = find.ancestor(
        of: find.text(nome),
        matching: find.byType(Card),
      );
      expect(tester.getSize(card).width, greaterThan(300));
      expect(tester.getSize(card).height, lessThan(90));
    }
  });

  testWidgets('lista prodotti compatta, senza overflow', (tester) async {
    await _montaBeauty(tester, profiloScelto: true);

    expect(tester.takeException(), isNull);
    expect(find.text('I tuoi prodotti'), findsOneWidget);
    expect(find.text('Totale'), findsOneWidget);
    expect(find.text('Scaduti'), findsOneWidget);
    expect(find.text('Retinolo notte'), findsOneWidget);
    expect(find.text('80% rimasto'), findsOneWidget);
    expect(find.text('Aggiungi prodotto'), findsOneWidget);
    // Niente più importazione da file.
    expect(find.textContaining('Importa'), findsNothing);
  });

  testWidgets('lista in tema scuro, senza overflow', (tester) async {
    await _montaBeauty(tester, profiloScelto: true, scuro: true);

    expect(tester.takeException(), isNull);
  });

  testWidgets('form modifica in foglio dal basso, azioni fisse', (
    tester,
  ) async {
    await _montaBeauty(tester, profiloScelto: true);

    await tester.tap(find.text('Retinolo notte'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Modifica prodotto'), findsOneWidget);
    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('Galleria'), findsOneWidget);
    expect(find.text('Annulla'), findsOneWidget);
    expect(find.text('Salva'), findsOneWidget);
  });

  testWidgets('filtro marca in foglio dal basso', (tester) async {
    await _montaBeauty(tester, profiloScelto: true);

    await tester.tap(find.text('Marca'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Tutte le marche'), findsOneWidget);
    expect(find.text('CeraVe'), findsWidgets);

    await tester.tap(find.text('CeraVe').last);
    await tester.pumpAndSettle();
    expect(find.text('Detergente viso'), findsOneWidget);
    expect(find.text('Retinolo notte'), findsNothing);
  });
}
