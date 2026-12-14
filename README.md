# TapTranslate

App per la barra dei menu di macOS: **seleziona del testo, fai un tap con 4 dita sul trackpad** e la
traduzione compare in un popup sopra la selezione, come il dizionario di sistema.

## Funzionalità

- Traduzione **offline** con il framework `Translation` di Apple (nessun dato lascia il Mac)
- Lingua di origine con **rilevamento automatico** o a scelta, lingua di destinazione dal menu
- Popup animato, posizionato **sopra la frase** (sotto se manca spazio), sempre dentro lo schermo
- Pulsanti **Copia** e **Ascolta** (sintesi vocale) nel popup
- Icona nella barra dei menu con interruttore Attivo/Disattivo e "Avvia al login"
- Se la selezione non è leggibile via Accessibilità, ripiega su Cmd+C e ripristina gli appunti

## Requisiti

- macOS 26 o successivo (serve `TranslationSession` con lingue già installate)
- Trackpad (integrato o Magic Trackpad)
- Xcode / Command Line Tools con `swiftc`

## Installazione

```sh
git clone https://github.com/Stocca05/TapTranslate.git
cd TapTranslate
./build.sh                         # compila e installa in ~/Applications
open ~/Applications/TapTranslate.app
```

Configurazione iniziale:

1. **Accessibilità** – Impostazioni di Sistema → Privacy e sicurezza → Accessibilità → attiva TapTranslate
   (se non compare, premi **+** e aggiungi `~/Applications/TapTranslate.app`).
2. **Lingue offline** – Impostazioni di Sistema → Lingua e zona → Lingue di traduzione, oppure
   dal menu dell'app: *Scarica lingue offline…*
3. **Gesti** – se il tap a 4 dita attiva altre azioni, disattivale in Impostazioni → Trackpad.

> **Firma e permessi.** Con la firma ad-hoc (predefinita) macOS invalida il permesso Accessibilità a ogni
> ricompilazione. Per evitarlo firma con un certificato stabile:
> `SIGN_ID="Apple Development: Nome (TEAMID)" ./build.sh`
> (elenco: `security find-identity -v -p codesigning`).

## Uso

1. Seleziona una parola o una frase in qualsiasi app.
2. Tocca il trackpad con **4 dita** (un tap veloce, senza muovere le dita).
3. Il popup si chiude con un clic fuori, un tasto, o dopo 60 secondi.

Dal menu nella barra: **Attivo**, **Da** (origine), **A** (destinazione), **Scarica lingue offline…**,
**Avvia al login**, **Esci**.

## Documentazione

- [Architettura](docs/ARCHITETTURA.md) – come funziona, componenti, scelte tecniche
- [Risoluzione dei problemi](docs/RISOLUZIONE-PROBLEMI.md) – permessi, lingue, popup che non compare
- [Changelog](CHANGELOG.md)

## Limiti noti

- Il rilevamento del tap usa l'API **privata** `MultitouchSupport`: può cambiare con gli aggiornamenti di macOS.
- Alcune app (es. Chrome, app Electron) non espongono la selezione né la sua posizione: il popup compare
  vicino al cursore.
- Le coppie di lingue disponibili dipendono dai pacchetti offline di Apple.

## Licenza

MIT – vedi [LICENSE](LICENSE).
