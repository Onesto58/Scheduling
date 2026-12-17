/// Selezione del motore di rendering PDF.
///
/// Su iOS e macOS usa PDFKit di sistema (pdfrx_coregraphics) invece di
/// PDFium, che non viene più incluso nella build Apple. L'importazione
/// è condizionale perché pdfrx_coregraphics trascina codice FFI non
/// disponibile sul web, dove resta il motore standard di pdfrx (WASM).
library;

export 'motore_pdf_stub.dart' if (dart.library.io) 'motore_pdf_io.dart';
