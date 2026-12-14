# Risoluzione dei problemi

Il log è in `~/Library/Logs/TapTranslate.log`. La riga `avviata, trusted=...` indica se il permesso c'è.

| Sintomo | Causa probabile | Soluzione |
|---|---|---|
| Nessun popup, log con `trusted=false` | Manca il permesso Accessibilità | Concedilo (vedi README). Se l'app non compare, aggiungila con **+**. Poi riavvia l'app |
| Il permesso sembra concesso ma resta `trusted=false` | Voce obsoleta dopo una ricompilazione con firma ad-hoc | `tccutil reset Accessibility local.taptranslate`, riaggiungi l'app, riavvia. Meglio: firma con `SIGN_ID` |
| Popup "Manca il pacchetto offline…" | Lingue non scaricate | Impostazioni → Lingua e zona → Lingue di traduzione |
| "Nessuna selezione trovata" | L'app non espone la selezione e Cmd+C non ha copiato nulla | Riprova con la selezione ancora attiva; controlla che l'app permetta di copiare |
| Il popup compare vicino al cursore, non sopra la frase | L'app non espone la posizione della selezione | Limite noto (Chrome, Electron) |
| Il tap non fa nulla ma il log non mostra `tap rilevato` | Tap troppo lento o con movimento | Tocca rapidamente senza muovere le dita; verifica i gesti in Impostazioni → Trackpad |
| Il tap attiva anche Mission Control o altro | Gesto di sistema a 4 dita | Disattivalo in Impostazioni → Trackpad |
| Crash al tap | Bug | Allega il report in `~/Library/Logs/DiagnosticReports/TapTranslate-*.ips` |
| Dopo un aggiornamento di macOS non rileva più il tap | L'API privata è cambiata | Apri una issue con la versione di macOS |

## Reinstallare da zero
```sh
pkill -x TapTranslate
tccutil reset Accessibility local.taptranslate
rm -rf ~/Applications/TapTranslate.app
./build.sh && open ~/Applications/TapTranslate.app
```
