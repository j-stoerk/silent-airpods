# SilentPods

Steuere dein iPhone, indem du Sätze **lautlos mitsprichst**. Der Bewegungssensor eines AirPods spürt deinen Kiefer,
die App erkennt den Satz und öffnet eine App, startet einen Kurzbefehl, ruft an oder schaltet die Taschenlampe.
Alles läuft auf dem iPhone, ohne PC, ohne Mikrofon und ohne Internet.

```
AirPod ──Bluetooth──► SilentPods auf dem iPhone: erkennen ──► App, Kurzbefehl, Anruf, Taschenlampe
```

| Benutzen | Training | Befehle |
|---|---|---|
| ![Benutzen](docs/use.png) | ![Training](docs/train.png) | ![Befehle](docs/commands.png) |

> **Das ist ein Experiment.** Es erkennt nur wenige Sätze, die du selbst trainierst, und liegt manchmal daneben.

**Schritt für Schritt: [TRAINING.md](TRAINING.md)**

## Was du brauchst

- iPhone mit iOS 17 oder neuer
- AirPods mit Bewegungssensor: AirPods Pro, AirPods 3 oder 4, AirPods Max
- Einmalig einen PC mit [Sideloadly](https://sideloadly.io), um die App aufzuspielen

## Was iOS erlaubt und was nicht

- SilentPods hört nur zu, **solange es geöffnet ist**. Aus dem Hintergrund darf eine App keine andere öffnen.
- Es kann Apps **öffnen**, aber nicht darin tippen. Für mehr nimmst du einen Kurzbefehl aus Apples Kurzbefehle-App.
- Mit *Auf Rückseite tippen* oder der Aktionstaste holst du SilentPods aus jeder App nach vorn, und es hört sofort zu.

## Aufbau

| Ordner | Inhalt |
|---|---|
| `ios/SilentPods` | App: Oberfläche, AirPods, Aktionen |
| `ios/SilentCore` | Erkennung in Swift, ohne iPhone-Teile, mit Tests |
| `pc` | Frühere Windows-Version. Die Swift-Erkennung wird gegen sie geprüft (`tools/make_fixtures.py`) |

Die Erkennung vergleicht jede Aufnahme mit allen Trainingsaufnahmen (DTW), die drei ähnlichsten stimmen ab. Jede
Änderung wird auf GitHub getestet und gebaut. Die fertige `SilentPods-<Version>.ipa` hängt am jeweiligen Lauf unter *Actions*.

## Dank

Beruht auf [cleb0x/silentpods](https://github.com/cleb0x/silentpods). Erkennung und Trainingsmethode stammen von
[Spiro-12/silent-speech](https://github.com/Spiro-12/silent-speech), die Idee von
[joeblau/subvox](https://github.com/joeblau/subvox). Alles MIT, siehe [LICENSE](LICENSE).
