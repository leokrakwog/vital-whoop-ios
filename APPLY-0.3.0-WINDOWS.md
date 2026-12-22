# Applicare VITAL 0.3.0 su Windows

1. Estrai questo archivio dentro la tua cartella di lavoro `vital-whoop-ios`, sovrascrivendo i file esistenti.
2. **Non cancellare `.git`**: contiene il collegamento al repository GitHub e la cronologia.
3. L'estrazione di Windows non rimuove automaticamente i file che non sono più presenti nello ZIP. Da PowerShell, nella cartella del repository, esegui il comando di pulizia seguente e poi pubblica.

```powershell
git rm --ignore-unmatch VITALCore/Sources/VITALCore/Storage/LocalJSONStore.swift APPLY-0.2.2-WINDOWS.md
git status
git add -A
git commit -m "Release VITAL 0.3.0 - SQLite storage and simulator"
git push
```

4. Apri GitHub Actions e verifica che siano riusciti sia `Core tests` sia `Build unsigned iOS app`.

Non è necessario installare l'IPA per continuare lo sviluppo. Installala soltanto quando sarà utile verificare l'interfaccia o il BLE sul dispositivo fisico.

Se `git status` mostra modifiche personali non pertinenti o il repository non è sul branch previsto, fermati e controlla prima di eseguire il commit.
