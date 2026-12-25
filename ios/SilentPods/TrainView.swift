import SwiftUI

struct TrainView: View {
    @EnvironmentObject var engine: Engine
    @State private var clearing: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    AirPodsStatus()
                    VStack(spacing: 14) {
                        prompt
                        HoldButton(label: engine.nextWord == noneWord ? "Halten und\nstill sein"
                                                                      : "Halten und\nstumm sprechen")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                Section {
                    ForEach(engine.words, id: \.self) { row($0) }
                } header: {
                    Text("Aufnahmen")
                } footer: {
                    Text("Tippe auf eine Zeile, um genau das aufzunehmen. Sonst kommt immer das mit den wenigsten "
                        + "Aufnahmen dran. Lehne den Kopf an und nimm immer denselben AirPod.")
                }
                Section {
                    Button("Letzte Aufnahme löschen", role: .destructive) { engine.removeLastTake() }
                        .disabled(engine.takes.isEmpty)
                }
            }
            .navigationTitle("Training")
            .confirmationDialog("Alle Aufnahmen davon löschen?",
                                isPresented: Binding(get: { clearing != nil }, set: { if !$0 { clearing = nil } }),
                                titleVisibility: .visible) {
                Button("Löschen", role: .destructive) { clearing.map(engine.removeTakes(of:)) }
            }
        }
    }

    private var prompt: some View {
        VStack(spacing: 4) {
            Text(name(engine.nextWord))
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(engine.nextWord == noneWord
                ? "Mund zu und etwa 4 Sekunden halten. Schluck dabei auch mal oder beweg leicht den Kopf."
                : "Deutlich, aber lautlos sprechen, dann loslassen.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private func row(_ word: String) -> some View {
        Button {
            engine.chosenWord = engine.chosenWord == word ? nil : word
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name(word)).foregroundStyle(.primary)
                    if let score = engine.scores.first(where: { $0.word == word }) {
                        Text(word == noneWord ? "Ruhe erkannt: \(score.right) von \(score.takes)"
                                              : "Erkannt: \(score.right) von \(score.takes)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if engine.chosenWord == word {
                    Image(systemName: "pin.fill").foregroundStyle(.tint).accessibilityLabel("ausgewählt")
                }
                Text("\(engine.count(word))/\(Engine.takesPerPhrase)")
                    .monospacedDigit()
                    .foregroundStyle(engine.count(word) >= Engine.takesPerPhrase ? Color.green : Color.secondary)
            }
        }
        .tint(.primary)
        .swipeActions {
            Button("Leeren") { clearing = word }.tint(.red)
        }
    }

    private func name(_ word: String) -> String { word == noneWord ? "Mund geschlossen" : word }
}
