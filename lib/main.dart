import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'firebase_options.dart';
import 'providers/theme_provider.dart';
import 'theme/app_theme.dart';
import 'services/motore_pdf.dart';
import 'services/notification_service.dart';
import 'services/quick_actions_service.dart';
import 'screens/selection_screen.dart';
import 'screens/home_screen.dart';
import 'screens/sync_diary_home_screen.dart';
import 'screens/psico_migrazione_gate.dart';
import 'screens/pianificatore_grafico_screen.dart';
import 'screens/bobine_screen.dart';
import 'screens/libri_screen.dart';
import 'screens/trascrizioni_screen.dart';
import 'providers/app_choice_provider.dart';
import 'providers/auth_provider.dart';
import 'providers/trascrizioni_provider.dart';
import 'screens/login_screen.dart';
import 'screens/segui_intervalli_screen.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Motore PDF: su iOS/macOS usa PDFKit di sistema invece di PDFium,
  // che non viene più incluso nella build Apple. Sul web resta il
  // motore standard di pdfrx (WASM).
  impostaMotorePdfApple();
  await pdfrxFlutterInitialize();

  // Try loading .env if present (e.g. in local development)
  try {
    await dotenv.load(fileName: ".env");
  } catch (_) {
    // .env file is optional (e.g. in CI/CD build environments)
  }

  // Initialize date formatting for Italian locale
  await initializeDateFormatting('it_IT', null);

  // Initialize SharedPreferences
  final prefs = await SharedPreferences.getInstance();

  // Initialize Supabase with .env, environment vars, or direct fallback credentials
  final supabaseUrl =
      (dotenv.isInitialized ? dotenv.env['SUPABASE_URL'] : null) ??
      const String.fromEnvironment(
        'SUPABASE_URL',
        defaultValue: 'https://pjwdjgkfpubdlcidmcbo.supabase.co',
      );
  final supabaseAnonKey =
      (dotenv.isInitialized ? dotenv.env['SUPABASE_ANON_KEY'] : null) ??
      const String.fromEnvironment(
        'SUPABASE_ANON_KEY',
        defaultValue:
            'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InBqd2RqZ2tmcHViZGxjaWRtY2JvIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODUyOTM5MDgsImV4cCI6MjEwMDg2OTkwOH0.WTWrRwcfLHPxYBQqt3YvQX07XXtxd1kdsDJH3X2lK-8',
      );

  if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty) {
    await Supabase.initialize(
      url: supabaseUrl,
      publishableKey: supabaseAnonKey,
    );
  }

  // Start Firebase initialization in parallel with app startup
  final firebaseInitialization = Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Initialize notifications. Toccando una notifica degli intervalli
  // si rientra nello schermo intero, se una sessione è attiva.
  await NotificationService().init(
    onTap: (payload) {
      if (payload == NotificationService.payloadSeguiIntervalli &&
          prefs.getString('intervalli_sessione_v1') != null) {
        navigatorKey.currentState?.push(
          MaterialPageRoute(builder: (_) => const SeguiIntervalliScreen()),
        );
      }
    },
  );

  runApp(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      child: SchedulingApp(firebaseInitialization: firebaseInitialization),
    ),
  );
}

class SchedulingApp extends ConsumerStatefulWidget {
  final Future<FirebaseApp> firebaseInitialization;

  const SchedulingApp({super.key, required this.firebaseInitialization});

  @override
  ConsumerState<SchedulingApp> createState() => _SchedulingAppState();
}

class _SchedulingAppState extends ConsumerState<SchedulingApp> {
  // Canale per gli audio condivisi verso Scheduling (es. da Memo Vocali).
  static const _incomingAudioChannel = MethodChannel(
    'scheduling/incoming_audio',
  );

  @override
  void initState() {
    super.initState();
    // Initialize QuickActions only once
    QuickActionsService().initialize(navigatorKey);
    _inizializzaAudioInArrivo();
  }

  void _inizializzaAudioInArrivo() {
    _incomingAudioChannel.setMethodCallHandler((call) async {
      if (call.method == 'onAudioFile' && call.arguments is String) {
        _gestisciAudioInArrivo(call.arguments as String);
      }
    });
    // Avvio a freddo da un file condiviso: recupera l'audio in attesa.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final percorso = await _incomingAudioChannel.invokeMethod<String>(
          'getPendingAudio',
        );
        if (percorso != null && percorso.isNotEmpty) {
          _gestisciAudioInArrivo(percorso);
        }
      } catch (_) {
        // Piattaforma senza condivisione file (web, Android): nessuna azione.
      }
    });
  }

  void _gestisciAudioInArrivo(String percorso) {
    _incomingAudioChannel
        .invokeMethod<void>('clearPendingAudio')
        .catchError((_) {});
    ref.read(appChoiceProvider.notifier).setAppChoice('trascrizioni');
    ref.read(pendingAudioProvider.notifier).imposta(percorso);
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeProvider);
    final appChoice = ref.watch(appChoiceProvider);

    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'Scheduling App',
      debugShowCheckedModeBanner: false,
      locale: const Locale('it', 'IT'),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('it', 'IT')],
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      home: FutureBuilder(
        future: widget.firebaseInitialization,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.done) {
            // Senza accesso Firebase nessun contenuto è visibile:
            // i dati sono protetti anche dalle regole Firestore.
            final auth = ref.watch(authStateProvider);
            final utente = auth.value;
            if (auth.isLoading) {
              return Scaffold(
                backgroundColor: Theme.of(context).scaffoldBackgroundColor,
                body: const Center(child: CircularProgressIndicator()),
              );
            }
            if (utente == null) {
              return const LoginScreen();
            }
            if (appChoice == 'scheduling') {
              return const HomeScreen();
            } else if (appChoice == 'sync_diary') {
              // Prima di mostrare Psico, la migrazione una tantum
              // sposta i dati da Supabase a Firestore (dopo il login).
              return const PsicoMigrazioneGate(child: SyncDiaryHomeScreen());
            } else if (appChoice == 'pianificatore_grafico') {
              return const PianificatoreGraficoScreen();
            } else if (appChoice == 'bobine') {
              return const BobineScreen();
            } else if (appChoice == 'trascrizioni') {
              return const TrascrizioniScreen();
            } else if (appChoice == 'libri') {
              return const LibriScreen();
            } else {
              return const SelectionScreen();
            }
          }
          // Show a blank screen with theme background while initializing
          return Scaffold(
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          );
        },
      ),
    );
  }
}
