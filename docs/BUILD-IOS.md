# Build iOS (non firmata, per AltStore)

La build iOS gira su GitHub Actions (`.github/workflows/build_ios.yml`) a ogni
push su `main` e produce un IPA non firmato da installare con AltStore.
La build web viene pubblicata su GitHub Pages da `deploy.yml`.

## Runner

Il job `scegli-runner` sceglie la macchina in base all'ora italiana
(Europe/Rome):

- 02:00-15:00: `macos-latest` (Apple Silicon, piu veloce)
- 15:00-02:00: `macos-15-intel` (fascia di punta americana)

Da novembre 2026 i runner macOS di GitHub hanno problemi di capacita:
un job puo restare in coda circa 15 minuti e poi essere annullato senza
aver eseguito nessuno step ("capacity constraints"). In quel caso basta
rilanciare la build (nuovo push o "Re-run jobs").

## Firma

La build usa `flutter build ios --release --no-codesign`: Flutter disattiva
la firma per tutti i target (`CODE_SIGNING_ALLOWED=NO`). Il target Runner
usa firma manuale, identita vuota e `DEVELOPMENT_TEAM = "UNSIGNED"` come
placeholder non vuoto. Il placeholder non abilita la firma: serve a evitare
che Flutter interpreti un errore Xcode come un Development Team mancante,
perche `xcodebuild -showBuildSettings` omette i valori vuoti. In questo modo
Flutter puo mostrare gli errori effettivi del report Xcode.

## Pdfrx

`pdfrx_engine` 0.4.4 e mantenuto in `third_party/pdfrx_engine` per correggere
la promozione nullable persa dentro la callback di lettura. L'override locale
mantiene la versione compatibile con `pdfrx` e `pdfrx_coregraphics`.

## Swift Package Manager

SPM e disattivato (`enable-swift-package-manager: false` in `pubspec.yaml`):
con SPM attivo la build non firmata richiede un Development Team.
Si usa CocoaPods; il Podfile forza iOS 15.6 su tutti i pod (minimo
richiesto da whisper_ggml) e disattiva la firma sui target dei pod.
