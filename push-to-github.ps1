# Lädt diesen Ordner per git auf GitHub hoch (inkl. .github/workflows, das beim Web-Upload
# manchmal fehlt). Vorher auf github.com ein NEUES, LEERES Repository anlegen (privat reicht) und
# die Adresse kopieren, z.B. https://github.com/DEINNAME/ridiverse-ios.git
#
# Start: Rechtsklick auf die Datei -> "Mit PowerShell ausführen"
#        (oder in diesem Ordner:  powershell -ExecutionPolicy Bypass -File .\push-to-github.ps1)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

if (-not (Test-Path "Ridiverse\Resources\GoogleService-Info.plist")) {
    Write-Host ""
    Write-Host "STOPP: Ridiverse\Resources\GoogleService-Info.plist fehlt." -ForegroundColor Red
    Write-Host "Firebase Console -> Projekteinstellungen -> iOS-App (Bundle-ID com.scootverse.app) -> Datei herunterladen"
    Write-Host "und in den Ordner Ridiverse\Resources legen. Danach dieses Skript erneut starten."
    Read-Host "Enter zum Beenden"
    exit 1
}

$url = Read-Host "GitHub-Repository-Adresse (z.B. https://github.com/NAME/ridiverse-ios.git)"
if ([string]::IsNullOrWhiteSpace($url)) { Write-Host "Keine Adresse eingegeben."; exit 1 }

if (-not (Test-Path ".git")) { git init | Out-Null }
git add -A
git commit -m "Ridiverse iOS" 2>$null
git branch -M main
$existing = git remote 2>$null
if ($existing -contains "origin") { git remote set-url origin $url } else { git remote add origin $url }
git push -u origin main

Write-Host ""
Write-Host "Fertig. Jetzt auf GitHub: Tab 'Actions' -> 'Build iOS IPA' -> 'Run workflow'." -ForegroundColor Green
Read-Host "Enter zum Beenden"
