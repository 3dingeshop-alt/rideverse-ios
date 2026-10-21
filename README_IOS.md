# Ridiverse – iOS (SwiftUI)

Dieser Ordner ist **komplett eigenständig**: Er enthält die ganze iOS-App, die Build-Konfiguration
und den GitHub-Workflow, der daraus automatisch eine installierbare `.ipa` baut. Er hat keine
Verbindung zum Android-Projekt – du kannst ihn einzeln auf GitHub hochladen.

Pfad auf deinem PC: `C:\Users\marce\Documents\ScootVerse\ios\Ridiverse\`

## So kommst du zur .ipa (3 Schritte)

### 1. Firebase-Datei einmalig ablegen
1. [Firebase Console](https://console.firebase.google.com) → Projekt `scootverse-d7c90` → Zahnrad → **Projekteinstellungen** → **App hinzufügen** → **iOS**.
2. Bundle-ID exakt: `com.scootverse.app`  (App-Name/Store-ID kannst du leer lassen).
3. In Firebase Authentication den Anbieter **Google** aktivieren und speichern.
4. Danach die aktuelle **GoogleService-Info.plist** herunterladen und in diesen Ordner legen:
   `Ridiverse\Resources\GoogleService-Info.plist`

Ohne diese Datei bricht der Workflow absichtlich mit einer klaren Fehlermeldung ab.

### 2. Auf GitHub hochladen
Auf github.com ein **neues, leeres Repository** anlegen (privat reicht), dann einer von zwei Wegen:

- **Weg A (empfohlen):** Rechtsklick auf `push-to-github.ps1` → „Mit PowerShell ausführen“ → Repo-Adresse einfügen. Das lädt alles hoch, auch den versteckten Ordner `.github`.
- **Weg B (Browser):** Im Repo „uploading an existing file“ → den **Inhalt** dieses Ordners hineinziehen (nicht den Ordner selbst). Erscheint danach im Tab *Actions* kein Workflow, lege ihn von Hand an – siehe `ios-ipa-build.workflow.txt`.

Lade bitte **nur diesen Ordner** hoch, nicht das ganze Android-Projekt (dort liegen Signier-Schlüssel).

### 3. .ipa herunterladen und installieren
1. GitHub-Repo → **Actions** → **Build iOS IPA** → **Run workflow** (läuft auch automatisch bei jedem Push). Dauer: ca. 10–20 Minuten.
2. Fertigen Lauf öffnen → unten bei **Artifacts** → `Ridiverse-IPA` herunterladen → entpacken → `Ridiverse.ipa`.
3. In **Sideloadly** die `.ipa` auswählen, deine Apple-ID eintragen, iPhone per USB → **Start**. (Kostenlose Apple-ID: die App läuft 7 Tage, dann einfach erneut installieren.)

Schlägt der Build fehl, hängt am Lauf ein Artifact `build-log` mit dem kompletten Protokoll – das schickst du mir, dann behebe ich es.

## Update-Hinweis für iOS-Nutzer
Die App zeigt nach dem Login einmal pro Version einen Hinweis „Neue Version verfügbar“ (nur Info, mit
„Herunterladen“ und „Später“). Er wird in der Firebase Console gesteuert, ohne App-Update:

Firestore → Sammlung `appConfig` → Dokument `ios` mit den Feldern (alle Text):
- `latestVersion` – die neueste Version, z.B. `0.4.1` (muss größer sein als die installierte)
- `message` – optionaler eigener Text
- `downloadUrl` – Link, der beim Tippen auf „Herunterladen“ geöffnet wird (z.B. die GitHub-Actions-Seite)

Nach jedem neuen Build also: Version in `project.yml` (`MARKETING_VERSION`) erhöhen und `latestVersion` setzen.
Setzt `firestore.rules` voraus (Regel für `appConfig`), also einmal neu veröffentlichen.

## Was die iOS-App kann
Anmeldung/Registrierung (mit Fahrzeug-Auswahl), Simson-S51-Startanimation, Shorts-Pager im
TikTok-Stil (Like, Kommentare, Teilen, Dreipunkt-Menü), Feed mit Text-/Bildbeiträgen,
Kategorie-Filter, Benachrichtigungsleiste, klickbare Profile, Gold-Verifizierungs-Emblem,
Nutzer blockieren, Beiträge löschen, Folgen, Upload von Videos/Bildern/Texten, Profil mit
Profilbild, Konto löschen (mit verständlicher „neu anmelden“-Meldung), Garage, Shop,
Reparatur-Datenbank mit Fehlercode-Suche und eine Moderationsansicht für Admin-Konten.

**Noch nicht in der iOS-App:** Plus-Abo-Kauf (Apple In-App-Kauf), Push-Benachrichtigungen,
Kommentar-Bearbeiten/Herzen, Video-Download mit Wasserzeichen. App Check ist auf iOS nicht
eingebunden – solange es in der Firebase Console nicht auf „Erzwingen“ steht, ist das unkritisch.

## Technik
- SwiftUI, iOS 16+, Firebase iOS SDK 11 (Auth, Firestore, Storage, Functions) per Swift Package Manager.
- Das Xcode-Projekt wird aus `project.yml` mit XcodeGen erzeugt (nichts von Hand pflegen).
- Dieselben Firestore-Sammlungen und Felder wie die Android-App – beide Apps teilen dieselben Daten.
- Der Shorts-Pager rastet ab iOS 17 seitenweise ein; auf iOS 16 scrollt er frei.
