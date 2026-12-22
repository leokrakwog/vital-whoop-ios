# VITAL 0.2.2 — note tecniche

## Modifiche

### Persistenza a batch

Le notifiche HR aggiornano subito lo stato pubblicato dell'app, ma non riscrivono più il JSON a ogni pacchetto BLE. L'ultimo snapshot in memoria viene accodato e salvato con un intervallo massimo di una scrittura ogni cinque secondi durante uno stream continuo. Quando la scena iOS lascia lo stato attivo, l'app prova a svuotare immediatamente la coda.

Questa è una riduzione del carico di I/O, non ancora un sistema di archiviazione raw: il modello continua a conservare uno snapshot aggregato per giorno. I campioni HR/RR grezzi e SQLite con migrazioni restano attività successive.

### Timeout BLE

- La scansione termina automaticamente dopo 20 secondi.
- Una connessione in attesa viene annullata dopo 15 secondi.
- Non è stata aggiunta una riconnessione automatica: deve essere progettata e verificata con il WHOOP reale per evitare cicli di connessione indesiderati.

La scansione continua a filtrare sul service UUID WHOOP documentato nelle note. Se il firmware non lo pubblicizza nell'advertising, il dispositivo potrebbe non apparire: serve test fisico prima di cambiare strategia di discovery.

### CI

Il workflow installa XcodeGen tramite Homebrew, ma verifica che la versione risultante sia esattamente 2.49.1. Se Homebrew aggiorna la formula, la pipeline fallirà in modo esplicito: aggiornare deliberatamente `XCODEGEN_VERSION` nel workflow e ritestare.

## Verifiche eseguite

- `swift test --package-path VITALCore`: 22 test superati su Swift 6.2.1 / Linux.
- La build completa SwiftUI/CoreBluetooth su iOS non è stata eseguita in questo ambiente; deve essere verificata da GitHub Actions su `xcode-27`.
- La scansione e la connessione BLE non sono state testate con il WHOOP fisico.
