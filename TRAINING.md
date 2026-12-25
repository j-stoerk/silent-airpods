# Training: Schritt für Schritt

Ziel: Du bewegst den Mund lautlos zu „Spiele Lieblingssongs auf Spotify“, und Spotify startet am PC deine Lieblingssongs.

## A. Einmalig vorbereiten

1. **WLAN auf „Privat“ stellen** (nur zu Hause): Windows-Einstellungen › Netzwerk und Internet › WLAN › Eigenschaften deines Netzes › *Privates Netzwerk*. iPhone und PC müssen im selben WLAN sein.
2. **iTunes und iCloud** installieren, und zwar die Versionen von Apples Website, nicht die aus dem Microsoft Store. Die Links stehen in der [Sideloadly-FAQ](https://sideloadly.io/faq.html).
3. **Sideloadly** von [sideloadly.io](https://sideloadly.io) installieren.
4. **App-Datei holen:** in diesem Repo *Actions › Build iPhone app › Run workflow*. Nach dem Bau liegt `SilentPods.ipa` unter *Releases*.
5. **Aufs iPhone laden:** iPhone per Kabel anschließen und *Vertrauen* tippen. `SilentPods.ipa` in Sideloadly ziehen, Apple-ID eintragen, *Start*. Am besten eine separate Apple-ID verwenden.
6. **Am iPhone freigeben:**
   - Einstellungen › Allgemein › VPN & Geräteverwaltung › deiner Apple-ID vertrauen
   - Einstellungen › Datenschutz & Sicherheit › Entwicklermodus einschalten, iPhone neu starten, bestätigen
   - SilentPods öffnen und *Bewegung & Fitness* sowie *Lokales Netzwerk* erlauben

## B. Verbinden

1. SilentPods am PC starten. Fragt die Firewall, nur *Private Netzwerke* erlauben.
2. **Einen** AirPod einsetzen, ab jetzt immer im selben Ohr. Den anderen ins Case legen.
3. SilentPods am iPhone öffnen und offen lassen. Beide Seiten sollten grün werden. Falls nicht, mit der iPhone-Kamera den QR-Code am PC scannen.

## C. Trainieren (Tab „2. Train“)

Vorbereitet sind vier Phrasen mit unterschiedlichem Rhythmus: *Spiele Lieblingssongs auf Spotify*, *ja bitte*, *nein vielen Dank*, *stopp*. Die drei kurzen helfen dem Programm, deinen Befehl von anderen Mundbewegungen zu unterscheiden.

1. Kopf anlehnen und ruhig halten.
2. **Leertaste drücken und halten**, einen Moment warten.
3. Die angezeigte Phrase lautlos und etwas deutlicher als normal sprechen, immer gleich schnell.
4. Einen Moment warten, **loslassen**, eine halbe Sekunde Pause machen. Wer sofort wieder drückt, verliert die nächste Aufnahme.
5. Bei *Keep your mouth closed and still* den Mund geschlossen und still halten, nicht schlucken.
6. Verpatzt? *Undo last take* und wiederholen.

Eine Runde sind 15 Aufnahmen je Phrase plus 15-mal „Mund geschlossen“, zusammen 75.

**Zweite Runde:** AirPod herausnehmen, wieder einsetzen, *Start next session*, noch einmal 75. Eine weitere Runde an einem anderen Tag hilft am meisten.

## D. Ehrlich testen (Tab „3. Use“)

Der Prozentwert im Trainings-Tab ist zu optimistisch, denn er vergleicht nur deine eigenen Aufnahmen miteinander. Deshalb:

1. Den Haken bei *Type recognised phrases…* **entfernen**, dann wird nichts getippt und nichts gestartet.
2. **Rechte Strg-Taste halten**, Phrase lautlos sprechen, loslassen. Jede Phrase 5-mal, also 20 Versuche.
3. Treffer zählen. Ab etwa 16 von 20 lohnt es sich weiterzumachen, sonst erst eine weitere Runde trainieren.

Gibt es keine rechte Strg-Taste, im selben Tab F8 oder F9 wählen.

## E. Benutzen

1. Den Haken wieder setzen und den Tab „3. Use“ offen lassen. Das Fenster darf im Hintergrund liegen.
2. Rechte Strg-Taste halten, lautlos „Spiele Lieblingssongs auf Spotify“ sprechen, loslassen.
3. Startet Spotify ungewollt, *How sure before typing* höher stellen. Kommt oft *not sure*, etwas niedriger stellen.

## Eigene Kommandos

*Edit list…* im Trainings-Tab, eine Phrase pro Zeile:

```
Spiele Lieblingssongs auf Spotify => {spotify:liked}
neue Zeile => {enter}
Grußformel => Mit freundlichen Grüßen
```

Trainingsdaten und Einstellungen liegen nur auf deinem PC in `%APPDATA%\SilentPods` und gehören nicht in dieses Repo.
