# Applicare VITAL 0.2.2 su Windows

1. Chiudi eventuali editor che hanno aperto il repository.
2. Estrai questo archivio nella cartella locale esistente `vital-whoop-ios` e scegli di sostituire i file quando Windows lo chiede.
3. **Non eliminare e non sostituire la cartella `.git`**: questo archivio non la contiene e serve a mantenere il collegamento al repository GitHub.
4. Apri PowerShell nella cartella `vital-whoop-ios` e verifica il repository: `git status`.
5. Pubblica la versione: 

```powershell
git add -A
git commit -m "Release VITAL 0.2.2"
git push
```

6. Apri GitHub Actions e verifica che sia `Core tests` sia `Build unsigned iOS app` terminino con successo. Il job iOS verifica XcodeGen 2.49.1, genera il progetto e produce un IPA non firmato.
7. Scarica `VITAL-unsigned-IPA` dalla run riuscita e firmalo con Sideloadly.

Mantieni installata la versione precedente: lo stesso bundle identifier (`com.vital.personal`) consente di aggiornare l'app mantenendo i dati locali. Prima di ogni aggiornamento importante, conserva comunque un backup dei dati che non vuoi rischiare di perdere.
