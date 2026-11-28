# RideVerse V3 (iOS) – Plan, 28.11.2026

Ordner: `C:\Users\marce\Documents\RideVerse-V3` (eigener Arbeitsbaum des iOS-Repos, Branch `v3/redesign`, Start bei Build 93).
Server-Teile liegen weiter in `C:\Users\marce\Documents\ScootVerse-V2\functions`. Android folgt später.

Grundsatz: **Funktionsweise übernehmen** (Models, Repositories, ViewModels, Server-Verträge bleiben), **Design komplett neu**
(neues Design-System + neu gebaute Hauptscreens). Keine Funktion fällt weg. Ausnahme auf Wunsch: „Kalender abonnieren“ entfällt.

## Designsprache „V3“ (orientiert an TikTok und WhatsApp 2026)
- Medien zuerst: echtes Schwarz im Dunkelmodus, ruhige neutrale Flächen (keine Farbtönung), Farbe nur als Akzent der Farbwelt.
- Große, fette Titel; kompakte Listen im Stil der iOS-/WhatsApp-Einstellungen (farbige Symbol-Kacheln, feine Trennlinien).
- Volle Pillen-Buttons, schwebende Tab-Leiste, runde Nachrichtenblasen mit Zeit und Haken in der Blase.
- Bewegung: kurzes Einblenden, federnde Auswahl, Respekt vor „Bewegung reduzieren“.

## Schritte
1. **Design-System V3**: neue Farben/Flächen in `AppColor`, neue Bausteine (Gruppe, Listenzeile mit Symbol-Kachel, Abschnittstitel,
   Buttons, Eingabefeld, Pillen-Filter, Statistik, Kopfzeile), schwebende Tab-Leiste, ruhiger Hintergrund. Wirkt in allen Screens.
2. **Hauptscreens neu**: Profil (TikTok-Kopf, Zahlen, Raster), Chatliste (Filter Alle/Ungelesen/Gruppen) und Chatverlauf
   (WhatsApp-Blasen, Eingabeleiste), Profilmenü, Garage, Fahrt/SOS-Start, Reparatur, Zweitakt, Showcase/Deals.
3. **Ende-zu-Ende-Verschlüsselung (1:1-Chat)**: Curve25519 + AES-GCM (CryptoKit), privater Schlüssel nur im Schlüsselbund des Geräts.
   Öffentliche Schlüssel über neue Server-Funktionen (`setChatPublicKey`, `getChatPublicKey`), keine Regeländerung.
   Aktiv nur, wenn beide Konten erwachsen sind und beide ein V3-Gerät mit Schlüssel haben (Jugendschutz bleibt prüfbar);
   sonst normal wie bisher. Push und Chatliste zeigen bei verschlüsselten Nachrichten „Verschlüsselte Nachricht“.
   Melden: Die meldende Person schickt den entschlüsselten Text mit.
4. **Partner-Deals**: Sponsoren geben Fahrerinnen und Fahrern echte Vorteile (Rabattcode/Gutschein mit Ablauf und Kontingent).
   Server `sponsor-deals.js` (anlegen, auflisten, einlösen, Statistik), iOS-Bereich „Deals“ und Deal-Erstellung für Sponsoren.
   Einlösungen erscheinen in „Meine Reichweite“.
5. **Aufräumen**: Startanimation zeigt die echte Version (statt fest „V13.5“), „Kalender abonnieren“ entfernt.
6. **Prüfen**: Server-Tests, Kompilieren auf GitHub (macOS), Fehler beheben, IPA bauen (Build 94).
7. **Deploy** nur neue Funktionen (alte Apps unberührt).

## Grenzen (ehrlich)
- Kein Gerät hier: Aussehen und Gesten erst auf dem iPhone prüfbar.
- Ende-zu-Ende gilt nur zwischen V3-iPhones; Android/alte Apps schreiben weiter unverschlüsselt. Neues Gerät = neuer Schlüssel,
  ältere verschlüsselte Nachrichten sind dort nicht lesbar (wie bei Messengern ohne Backup).
