# Plan: Xiaomi Scooter 5 – nur Anzeige (05.12.2026)

Status: **auf „los“ gebaut**, siehe „Stand“ am Ende.

## Ziel

Der Inhaber sieht in RideVerse (iOS) Werte seines Xiaomi Electric Scooter 5. Keine Steuerung.

## Feste Grenzen

- Nur lesen: ausschließlich Anmeldung und „Wert abfragen“ (GET). Ein Schreibbefehl (SET) wird gar nicht programmiert.
- Auch beim Lesen muss die App Anmelde- und Abfragenachrichten an den Scooter senden.
- Nur für Admin-Konten sichtbar, als „Versuch“ gekennzeichnet.
- Schlüssel und PIN bleiben auf dem iPhone (Keychain, nur dieses Gerät). Nichts davon an Server, Protokolle oder Chat.
- Kein Server, keine Firestore-Regeln, kein Deploy, keine neue Abhängigkeit.
- Android erst, wenn iOS gefällt.

## Anzeige

Eigener Bildschirm unter Garage → Fahrzeug verbinden, kompakte Liste:

| Gruppe | Werte |
|---|---|
| Akku | Ladestand, Restreichweite, lädt, Zustand, Ladezyklen, Temperatur |
| Fahrt | Gesamtkilometer, Tageskilometer, Fahrzeit, Durchschnitts- und Höchsttempo |
| Scooter | Temperatur, Fehlercode |

Dazu „Verbinden“, „Trennen“, Zeitpunkt der letzten Abfrage und „Schlüssel entfernen“.
Seriennummern und Sperrstatus werden nicht abgefragt. Ein aktuelles Tempo ist in den Quellen nicht vorgesehen.

## Technik (neue Dateien unter `Ridiverse/Core/Scooter/`)

1. `XiaomiCCM.swift` – AES-CCM selbst, auf dem AES-Block von CommonCrypto (CryptoKit kann kein CCM).
2. `XiaomiProtocol.swift` – reine Funktionen: Anmeldung (ECDH P-256, HKDF-SHA256), Pakete bauen und lesen.
3. `XiaomiScooterSession.swift` – CoreBluetooth-Ablauf mit Zeitlimits; bei jeder unerwarteten Antwort abbrechen.
4. Bildschirm in `Presentation/Garage/`, getrennt vom bestehenden `ScooterConnectView`.
5. `Tests/XiaomiProtocolChecks.swift` – CCM mit den Prüfwerten aus RFC 3610, Paketaufbau, kaputte Antworten; im IPA-Workflow ausgeführt.
6. Bluetooth-Hinweistext in `project.yml` um „Fahrzeug auslesen“ ergänzen (nennt bisher nur SOS).

Texte zunächst nur Deutsch/Englisch.

## Quellen und Lizenz

- Grundlage: `mehesbalazs/xiaomi-scooter-4-pro-2`, Datei `docs/protocol.md` (MIT, Copyright-Hinweis mitführen).
- `desperado0044/xiaomi-scooter-link` (PolyForm Noncommercial): **kein Code übernehmen.**
- Beide Projekte sind inoffiziell.

## Offenes Risiko

Die MIT-Beschreibung gilt für das **4 Pro (2. Gen)**, nicht für den Scooter 5. Sie vermerkt selbst, dass sich
Befehlsnummern von der 5-Pro-Variante unterscheiden. Ob der erste Versuch mit dem Scooter 5 klappt, ist offen.
Deine sichtbaren Kennungen (0010, 0016, 001A, 001B, 001C) passen zum Aufbau.

Vor dem Bauen zu klären: Modellkennung des Scooter 5 und die öffentliche Xiaomi-Wertebeschreibung dazu.

## Bluetooth-Schlüssel (erklären wir später)

Wird erst beim Testen gebraucht. Du holst ihn selbst; Passwort, PIN und Schlüssel gehören nicht in den Chat.
Die App bekommt nur ein Eingabefeld, **keine** Xiaomi-Anmeldung.

## Prüfung

Kompiliert wird erst mit der nächsten IPA (hier auf Windows nicht möglich). Ob Werte ankommen, kann nur
der Test an deinem Scooter zeigen. Mi Home muss dabei getrennt sein.

## Stand 05.12.2026

Gebaut nach diesem Plan (committet 15963dc, IPA-Build 106 kompiliert, Protokollprüfungen bestanden; nicht am Scooter geprüft).
Abweichungen: Statt `XiaomiCCM.swift` heißt die Datei `XiaomiCrypto.swift`; zusätzlich `XiaomiKeyStore.swift`.
Die PIN wird nicht gespeichert, nur der entschlüsselte Schlüssel. Die CCM-Prüfwerte stammen aus Node.js statt RFC 3610.
Als Vorlage diente außer `docs/protocol.md` auch der Swift-Code des MIT-Projekts.
