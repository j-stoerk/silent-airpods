# MVP: ein lautloser Befehl für Spotify

Ziel: Taste halten, lautlos „Spiele Lieblingssongs auf Spotify“ sprechen, loslassen, und die Lieblingssongs laufen.

## 1. App aufs iPhone bringen (einmalig)

1. Installieren, in dieser Reihenfolge: [iTunes](https://www.apple.com/itunes/download/win64), iCloud für Windows (Link auf [sideloadly.io](https://sideloadly.io), **nicht** aus dem Microsoft Store), dann [Sideloadly](https://sideloadly.io).
2. [SilentPods.ipa](https://github.com/cleb0x/silentpods/releases/download/latest/SilentPods.ipa) herunterladen.
3. iPhone per Kabel anschließen, *Vertrauen* tippen. Die Datei in Sideloadly ziehen, Apple-ID eintragen (am besten eine separate), *Start*.
4. Am iPhone:
   - Einstellungen › Allgemein › VPN & Geräteverwaltung › deiner Apple-ID vertrauen
   - Einstellungen › Datenschutz & Sicherheit › Entwicklermodus einschalten, neu starten, bestätigen

## 2. Verbinden

1. WLAN am PC auf *Privates Netzwerk* stellen (nur zu Hause). iPhone und PC im selben WLAN.
2. SilentPods am PC starten. Bei der Firewall-Frage nur *Private Netzwerke* erlauben.
3. **Einen** AirPod einsetzen, SilentPods am iPhone öffnen, *Bewegung* und *Lokales Netzwerk* erlauben. Die App offen lassen.
4. Beide Seiten grün? Falls nicht, mit der iPhone-Kamera den QR-Code am PC scannen.

## 3. Trainieren: 20 Aufnahmen (Tab „2. Train“)

1. Kopf anlehnen und ruhig halten.
2. **Leertaste halten**, kurz warten, lautlos und deutlich sprechen, kurz warten, **loslassen**.
3. Eine halbe Sekunde Pause, dann die nächste Aufnahme.
4. Bei *Keep your mouth closed and still*: genauso halten, Mund geschlossen, nicht schlucken.

Das sind 10-mal der Befehl und 10-mal „Mund geschlossen“. Verpatzt? *Undo last take*.

## 4. Ausprobieren (Tab „3. Use“)

1. **Rechte Strg-Taste halten**, Befehl lautlos sprechen, loslassen. Ohne rechte Strg-Taste F8 oder F9 wählen.
2. 10 Versuche machen und Treffer zählen.
3. Dann 10-mal etwas anderes sprechen, zum Beispiel „nein vielen Dank“. Spotify darf dabei nicht starten.

| Ergebnis | Was tun |
|---|---|
| Mindestens 8 Treffer, höchstens 1 Fehlstart | MVP geschafft |
| Oft *not sure* | AirPod neu einsetzen, *Start next session*, noch 20 Aufnahmen |
| Spotify startet bei anderen Phrasen | *How sure before typing* höher stellen oder eine zweite Phrase als Gegenbeispiel trainieren |

## Später ausbauen

*Edit list…* im Trainings-Tab, eine Phrase pro Zeile. Phrasen mit unterschiedlicher Silbenzahl lassen sich am besten unterscheiden:

```
Spiele Lieblingssongs auf Spotify => {spotify:liked}
neue Zeile => {enter}
nein vielen Dank
```

Der Prozentwert im Trainings-Tab ist eher zu optimistisch, weil er nur deine eigenen Aufnahmen miteinander vergleicht. Mehr Runden an verschiedenen Tagen helfen am meisten.

Trainingsdaten und Einstellungen liegen nur auf deinem PC in `%APPDATA%\SilentPods` und gehören nicht in dieses Repo.
