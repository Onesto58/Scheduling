/// Punto di accesso al servizio di importazione audio.
///
/// Sulle piattaforme con dart:io copia gli audio nei documenti dell'app;
/// sul web usa uno stub che dichiara la funzione non disponibile, così la
/// build web resta funzionante.
library;

export 'audio_import_service_stub.dart'
    if (dart.library.io) 'audio_import_service_io.dart';
