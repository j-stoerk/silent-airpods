import SwiftUI

struct UseView: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    AirPodsStatus().card()
                    listening
                    HoldButton(label: "Halten und\nstumm sprechen")
                        .padding(.vertical, 8)
                    if let outcome = engine.outcome { result(outcome) }
                }
                .padding()
            }
            .screenBackground()
            .navigationTitle("SilentPods")
        }
    }

    private var listening: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $engine.handsFree) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sprachfunktion").font(.headline)
                    Text("Hört ohne Taste zu, solange SilentPods offen ist.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            if engine.isListening, engine.streaming {
                Divider()
                HStack(spacing: 12) {
                    Text(listeningText).font(.subheadline.weight(.medium))
                    Spacer()
                    ProgressView(value: min(max(engine.activity - 1, 0) / 3, 1))
                        .frame(width: 90)
                        .accessibilityHidden(true)
                }
            }
            if engine.handsFree, engine.count(noneWord) < Engine.takesPerPhrase {
                Text("Damit nichts versehentlich startet, nimm unter „Training“ mindestens "
                    + "\(Engine.takesPerPhrase)-mal „Mund geschlossen“ auf.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
        .card()
    }

    private var listeningText: String {
        if engine.measuringRest { return "Kurz stillhalten …" }
        if engine.capturing { return "Bewegung erkannt …" }
        return engine.listeningOnce && !engine.handsFree ? "Wartet auf einen Befehl" : "Hört zu"
    }

    private func result(_ outcome: Engine.Outcome) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(outcome.title).font(.title3.weight(.semibold))
            } icon: {
                Image(systemName: outcome.accepted ? "checkmark.circle.fill" : "questionmark.circle")
                    .foregroundStyle(outcome.accepted ? Color.green : Color.secondary)
            }
            Text(outcome.detail).font(.subheadline).foregroundStyle(.secondary)
            if let suggestion = outcome.suggestion, !outcome.corrected {
                Button("Ja, ausführen") { engine.confirm() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityHint(suggestion.phrase)
            }
            if outcome.corrected {
                Text("Gemerkt und dazugelernt.").font(.subheadline)
            } else {
                Menu("Das war etwas anderes") {
                    ForEach(engine.commands) { command in
                        Button(command.phrase) { engine.correct(to: command.phrase) }
                    }
                    Button("Gar kein Befehl") { engine.correct(to: noneWord) }
                }
                .font(.subheadline)
            }
        }
        .card()
    }
}
