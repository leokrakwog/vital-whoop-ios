$ErrorActionPreference = 'Stop'

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw 'Git non trovato. Installa Git for Windows o GitHub Desktop, poi riapri PowerShell.'
}

$repoUrl = Read-Host 'Incolla l URL HTTPS del repository GitHub pubblico vuoto'
if ([string]::IsNullOrWhiteSpace($repoUrl) -or $repoUrl -notmatch '^https://github\.com/[^/]+/[^/]+\.git$') {
    throw 'URL non valido. Deve essere nel formato https://github.com/UTENTE/REPOSITORY.git'
}

$authorName = git config --get user.name
$authorEmail = git config --get user.email
if ([string]::IsNullOrWhiteSpace($authorName) -or [string]::IsNullOrWhiteSpace($authorEmail)) {
    Write-Host 'Prima configura il nome e l email Git. Puoi usare la mail no-reply di GitHub:' -ForegroundColor Yellow
    Write-Host '  git config --global user.name "Your Name"'
    Write-Host '  git config --global user.email "YOUR-GITHUB-NOREPLY-EMAIL"'
    throw 'Configurazione Git autore mancante.'
}

Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    if (-not (Test-Path '.git')) {
        git init -b main
        if ($LASTEXITCODE -ne 0) { throw 'git init non riuscito.' }
    } else {
        git branch -M main
        if ($LASTEXITCODE -ne 0) { throw 'Impossibile impostare il branch main.' }
    }

    git add -A
    if ($LASTEXITCODE -ne 0) { throw 'git add non riuscito.' }

    git diff --cached --quiet
    $diffExitCode = $LASTEXITCODE
    if ($diffExitCode -eq 1) {
        git commit -m 'Initial VITAL foundation'
        if ($LASTEXITCODE -ne 0) { throw 'Commit non riuscito.' }
    } elseif ($diffExitCode -gt 1) {
        throw 'Impossibile verificare le modifiche in staging.'
    }

    $currentRemote = git remote get-url origin 2>$null
    if ($LASTEXITCODE -ne 0) {
        git remote add origin $repoUrl
        if ($LASTEXITCODE -ne 0) { throw 'Impossibile aggiungere il remote origin.' }
    } elseif ($currentRemote.Trim() -ne $repoUrl) {
        throw "Esiste gia un remote origin diverso: $currentRemote. Non lo modifico automaticamente."
    }

    git push -u origin main
    if ($LASTEXITCODE -ne 0) { throw 'Push non riuscito. Controlla autenticazione e URL del repository.' }

    Write-Host 'VITAL pubblicato su GitHub.' -ForegroundColor Green
    Write-Host 'Apri Actions nel repository per controllare i test e la build iOS.'
} finally {
    Pop-Location
}
