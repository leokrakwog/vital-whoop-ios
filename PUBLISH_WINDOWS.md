# Publish VITAL to a public GitHub repository (Windows)

The source project is ready for its first public push. No Apple Developer subscription is needed for this step.

## 1. Create the empty GitHub repository

1. Sign in at https://github.com/new.
2. Repository name: `vital-whoop-ios` (or another name you prefer).
3. Set visibility to **Public**.
4. Do **not** pre-create a README, `.gitignore`, or license: this folder already contains them.
5. Create the repository and copy its HTTPS URL, for example `https://github.com/YOUR-USERNAME/vital-whoop-ios.git`.

## 2. Install Git

Install Git for Windows from https://git-scm.com/download/win, or install GitHub Desktop from https://desktop.github.com/ (which includes Git).

Open PowerShell in the extracted `VITAL` folder and check:

```powershell
git --version
```

If this is your first Git commit on this PC, set an author name and email (the email can be your GitHub no-reply address):

```powershell
git config --global user.name "Your Name"
git config --global user.email "YOUR-GITHUB-NOREPLY-EMAIL"
```

## 3. Initialize and push

The easiest route is to run the included PowerShell helper from the extracted `VITAL` folder:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\publish-to-github.ps1
```

Paste the HTTPS URL displayed by GitHub when prompted. The script initializes Git if needed, commits the project, adds `origin` and pushes the `main` branch. It will stop rather than overwrite an existing, different `origin` remote.

Alternatively, run these commands manually from the `VITAL` folder, replacing the URL with the one GitHub displayed:

```powershell
git init -b main
git add .
git commit -m "Initial VITAL foundation"
git remote add origin https://github.com/YOUR-USERNAME/vital-whoop-ios.git
git push -u origin main
```

Git may open a browser window for GitHub authentication. Never paste a password or personal access token into this project or commit one to the repository.

If Git says the repository is already initialized, do not repeat `git init`; continue from `git status` and check `git remote -v` first.

## 4. Check the build

1. Open the repository on GitHub.
2. Select **Actions**.
3. Open the workflow named **VITAL iOS build**.
4. Wait for the first run to finish. The Linux job runs the Swift core tests; the macOS job generates the Xcode project and attempts an unsigned iOS build.
5. If the run succeeds, download the `VITAL-unsigned-IPA` artifact from that workflow run. It is an unsigned build artifact, not yet an installable signed app. AltStore/SideStore signing and installation are a separate step.

The workflow is configured for a public repository so GitHub-hosted standard runners can be used without consuming private-repository minutes. Check GitHub's current Actions usage/billing page before changing the repository visibility or enabling paid overages.

## Privacy before publishing

The project must contain only source code, documentation and synthetic/demo fixtures. Never commit WHOOP exports, raw BLE captures, personal health measurements, screenshots containing personal information, Apple signing certificates, provisioning profiles, or passwords/tokens. Any device captures added later must first be reviewed and sanitized.
