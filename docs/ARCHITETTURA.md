# Architettura

Tutto il codice è in `main.swift` (~370 righe), diviso in sezioni.

## Flusso

```
trackpad ──► MultitouchSupport ──► tap a 4 dita? ──► lettura selezione ──► traduzione ──► popup
```

## Componenti

### 1. Rilevamento del tap (`MultitouchSupport`)
Si registra una callback sui frame di contatto del trackpad (`MTRegisterContactFrameCallback`) tramite
`dlopen`/`dlsym` sul framework privato. Un contatto è un **tap a 4 dita** se:
- il numero massimo di dita nello stesso contatto è esattamente **4**;
- dura **meno di 0,4 s**;
- il centroide si sposta **meno di 0,06** (coordinate normalizzate), per escludere gli swipe.

La struttura `MTTouch` ha passo di 96 byte; la posizione normalizzata è agli offset 32 (x) e 36 (y).
Il tap viene inoltrato al thread principale.

### 2. Lettura della selezione
1. **Accessibilità**: `kAXSelectedTextAttribute` dell'elemento con il focus, più
   `kAXBoundsForRangeParameterizedAttribute` per il rettangolo della selezione (usato per posizionare il popup).
2. **Fallback Cmd+C**: salva gli appunti, simula Cmd+C, legge il testo, ripristina gli appunti. Il popup
   si ancora alla posizione del cursore.

### 3. Traduzione
- Lingua di origine: scelta dall'utente oppure `NLLanguageRecognizer`.
- `LanguageAvailability` verifica che il pacchetto offline sia **installato**; altrimenti il popup spiega cosa scaricare.
- `TranslationSession(installedSource:target:)` esegue la traduzione senza interfaccia SwiftUI.

### 4. Popup (`Popup`)
`NSPanel` borderless e non attivante (non ruba il focus), con `NSVisualEffectView`. Animazione di
dissolvenza e scorrimento, pulsanti Copia/Ascolta (`AVSpeechSynthesizer`). Si chiude tramite monitor
globali di eventi (clic, tasti) o timer.

### 5. App barra dei menu (`AppDelegate`)
`NSStatusItem` con menu ricostruito a ogni apertura (`menuNeedsUpdate`). Preferenze in `UserDefaults`
(`source`, `target`, `enabled`). "Avvia al login" usa `SMAppService.mainApp`.

## Concorrenza
`Popup`, `AppDelegate` e `translateSelection` sono `@MainActor`: creare viste AppKit fuori dal thread
principale causa un crash (autolayout). La callback del trackpad gira su un altro thread e rimanda al main.

## Build
`build.sh` compila con `swiftc`, crea il bundle `.app` (`Info.plist` con `LSUIElement` = nessuna icona nel Dock)
e firma. Il permesso Accessibilità è legato all'identità di firma.
