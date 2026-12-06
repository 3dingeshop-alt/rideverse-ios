# RideVerse V3 Redesign (iOS) – Änderungsliste

Ordner `C:\Users\marce\Documents\RideVerse-V3`, Branch `v3/redesign` (GitHub `3dingeshop-alt/rideverse-ios`), Version **0.13.6, Build 94**.
Plan: `PLAN-V3.md`. Android folgt später. Server-Teile in `ScootVerse-V2/functions` (deployt, nur neue Funktionen).

## Design-System V3 (wirkt in der ganzen App)
- `Core/Theme/AppColor.swift`: echtes Schwarz (Dunkel) bzw. Systemgrau (Hell), neutrale Flächen ohne Farbtönung; Farbe nur als Akzent der Farbwelt.
- `Core/Components/DesignSystem.swift` neu: Listen wie iOS-/WhatsApp-Einstellungen (`RVIconTile` farbige Symbol-Kacheln, `RVListRow`,
  `RVGroup` satt und rund), ruhige Abschnittstitel, `RVLargeTitle`, `RVIconButton`, `RVFilterBar` (Pillen-Filter), `RVStat` (Kennzahlen).
- `CommonComponents.swift`: Pillen-Buttons in Akzentfarbe, ruhige Eingabefelder, Chips.
- `RVPalette.swift`: Karten satt statt Glas, ruhiger Hintergrund.
- `Root/RideverseTabBar.swift`: schwebende Leiste mit Weichzeichnung, Beschriftungen unter den Symbolen, Erstellen-Knopf im TikTok-Stil, Haptik.

## Neu gebaute Screens
- **Profil** (TikTok-Stil): @-Name oben, großes Bild mittig, Zahlen Gefolgt/Follower/Likes, „Profil bearbeiten“ (Anzeigename, Benutzername,
  Bio gebündelt) und „Teilen“, Reiter Alle/Videos/Beiträge mit gleitendem Unterstrich.
- **Chats** (WhatsApp-Stil): großer Titel, Suche, Filter Alle · Ungelesen · Gruppen · Anfragen, Gruppen und 1:1 gemeinsam nach Zeit.
- **Chatverlauf**: runde Blasen, eigene in Akzentfarbe, Uhrzeit und Haken in der Blase (✓ gesendet, ✓✓ gelesen), Datums-Trenner,
  Eingabeleiste mit federndem Senden-Knopf.
- **Profilmenü** gebündelt (Konto · Nachrichten & Privatsphäre · Darstellung · Hilfe & Community), neuer Eintrag Partner-Deals.

## Ende-zu-Ende-Verschlüsselung (1:1-Chat)
- `Data/Crypto/ChatE2E.swift`: X25519 + HKDF-SHA256 + AES-GCM (CryptoKit). Privater Schlüssel nur im Schlüsselbund des Geräts.
- Server `chat-keys.js` (`setChatPublicKey`, `getChatPublicKey`, Tests): Schlüssel nur zwischen **zwei Erwachsenen** (`ageMode ADULT`) und
  ohne Sperre – Chats mit Minderjährigen bleiben unverschlüsselt (Jugendschutz prüfbar).
- Hinweis im Chat, Schloss an verschlüsselten Nachrichten; Chatliste/Push zeigen nur „Verschlüsselte Nachricht“.
- Melden: Die meldende Person gibt den entschlüsselten Text im Meldegrund mit (max. 300 Zeichen).
- Grenzen: nur zwischen V3-iPhones; Android/alte Apps zeigen verschlüsselte Nachrichten roh, werden aber nur angeschrieben,
  wenn die andere Person selbst einen V3-Schlüssel hat. Neues Gerät = neuer Schlüssel (alte Nachrichten dort nicht lesbar). Gruppen bleiben unverschlüsselt.

## Partner-Deals (Mehrwert für Sponsoren und Nutzer)
- Server `sponsor-deals.js` (`createSponsorDeal`, `listSponsorDeals`, `claimSponsorDeal`, `getMySponsorDeals`, `deleteSponsorDeal`, Tests):
  freigeschaltete Sponsoren legen Rabattcodes mit Laufzeit (1–90 Tage), Kontingent und optional „nur Plus“ an; höchstens 5 aktive Deals.
  Einlösen zeigt den Code einmal je Person und zählt einmal.
- iOS: `DealsView` (Karten, „Code holen“, Code-Blatt zum Kopieren, Link zum Partner), `MyDealsView` (Verwaltung + Formular).
  Einstiege: Profilmenü, Showcase, „Meine Reichweite“.

## Aufgeräumt
- Startanimation zeigt die echte Version (statt fest „V13.5“).
- „Kalender abonnieren“ entfernt (einzelne Termine weiter eintragbar und teilbar).

## Deploy (28.11.)
Neu erstellt: `setChatPublicKey`, `getChatPublicKey`, `createSponsorDeal`, `listSponsorDeals`, `claimSponsorDeal`, `getMySponsorDeals`,
`deleteSponsorDeal`. Bestehende Funktionen und Regeln unverändert. Server-Tests 508/508.
Offen: `deleteAccount` räumt `chatKeys`/`sponsorDealClaims` erst nach seinem nächsten Deploy auf.

## Prüfstand
- Server: 508/508 Tests.
- iOS: auf GitHub Actions (macOS 15) **kompiliert, Build erfolgreich** (Lauf 46153450492, Commit e6e8310). IPA im Projektordner unter release-artifacts, Datei RideVerse-V3-0.13.6-b94.ipa (Version 0.13.6, Build 94 im Info.plist geprüft).
- Nicht auf einem Gerät geprüft.


## 05.12.2026 (nach Build 104, noch nicht gebaut/kompiliert)
- Video-Feed: je Wisch höchstens eine Seite (OnePagePaging), gegen übersprungene Videos; Ursache nur vermutet.
- Profil: @Name oben auf dem Banner entfernt.
- Meldungen (Gefahren-Karte) und Moderationsansicht entfernt; Server bleibt für ältere Versionen.

## 05.12.2026 – Xiaomi-Werte anzeigen (Versuch, nur Admin)
- Garage → Fahrzeug verbinden: Werte eines Xiaomi-Scooters per Bluetooth anzeigen, ohne Steuerbefehle. Texte nur DE/EN.
- Bluetooth-Hinweistext ergänzt; Protokollprüfungen im IPA-Workflow.
- Committet (15963dc), IPA-Build 106 grün, nicht am Gerät geprüft. Siehe SCOOTER-ANZEIGE-Plan.md.
- Nachtrag: Suche zeigt jetzt alle Bluetooth-Geräte (vorher nur mit FE95-Kennung). Nicht committet, nicht kompiliert.
- Nachtrag (Build 107): ausführliches Anmeldeprotokoll in der Xiaomi-Ansicht, ohne Schlüssel und PIN.
- Nachtrag (Build 108): Begrüßungspakete zur Paketgröße werden beantwortet (Anmeldung brach beim Scooter 5 danach ab).
- Nachtrag (Build 109): Schlüsseltausch nutzt die ausgehandelte Paketgröße (Scooter 5 antwortete sonst 00 00 01 04); Kurzform beim Empfang.
