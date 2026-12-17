import 'dart:io';

import 'package:pdfrx/pdfrx.dart';
import 'package:pdfrx_coregraphics/pdfrx_coregraphics.dart';

/// Su iOS e macOS imposta PDFKit di sistema come motore di rendering
/// PDF; sulle altre piattaforme native resta PDFium.
void impostaMotorePdfApple() {
  if (Platform.isIOS || Platform.isMacOS) {
    PdfrxEntryFunctions.instance = PdfrxCoreGraphicsEntryFunctions();
  }
}
