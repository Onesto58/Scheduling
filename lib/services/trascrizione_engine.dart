/// Punto di accesso al motore di trascrizione automatica.
///
/// Sulle piattaforme con dart:io (iPhone, Android, desktop) usa Whisper in
/// locale; sul web usa uno stub che dichiara la funzione non disponibile,
/// così la build web resta funzionante.
library;

export 'trascrizione_engine_stub.dart'
    if (dart.library.io) 'trascrizione_engine_io.dart';
