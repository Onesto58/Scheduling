/// Punto di accesso al servizio dei file dei libri.
///
/// Sulle piattaforme con dart:io i file sono copiati nei documenti
/// dell'app; sul web restano in memoria per la sessione.
library;

export 'libro_file_service_stub.dart'
    if (dart.library.io) 'libro_file_service_io.dart';
