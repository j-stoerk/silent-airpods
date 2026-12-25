import SwiftUI

/// Whether the AirPods deliver motion, and from which ear.
struct AirPodsStatus: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(title).font(.headline)
            } icon: {
                Image(systemName: engine.streaming ? "checkmark.circle.fill" : "circle.dashed")
                    .foregroundStyle(engine.streaming ? Color.green : Color.orange)
            }
            if let detail {
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: String {
        guard engine.streaming else { return "Keine Daten von den AirPods" }
        switch engine.bud {
        case "left": return "Linker AirPod verbunden"
        case "right": return "Rechter AirPod verbunden"
        default: return "AirPods verbunden"
        }
    }

    private var detail: String? {
        if let problem = engine.sensorProblem { return problem }
        guard engine.streaming else { return "Setz einen AirPod ein und verbinde ihn mit diesem iPhone." }
        guard let ear = engine.wrongEar else { return nil }
        return "Trainiert hast du mit dem \(ear == "right" ? "rechten" : "linken") AirPod. Nimm am besten wieder den."
    }
}

/// Round button that records while it is held.
struct HoldButton: View {
    @EnvironmentObject var engine: Engine
    let label: String
    @GestureState private var pressed = false

    var body: some View {
        ZStack {
            Circle().fill(engine.capturing ? Color.red : Color.accentColor)
            VStack(spacing: 6) {
                Image(systemName: engine.capturing ? "waveform" : "mouth")
                    .font(.system(size: 40, weight: .semibold))
                Text(engine.capturing ? "Nimmt auf …" : label)
                    .font(.headline)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.white)
            .padding(16)
        }
        .frame(width: 190, height: 190)
        .scaleEffect(pressed ? 0.95 : 1)
        .animation(.easeOut(duration: 0.12), value: pressed)
        .opacity(engine.streaming ? 1 : 0.4)
        .gesture(DragGesture(minimumDistance: 0).updating($pressed) { _, state, _ in state = true })
        .onChange(of: pressed) { _, down in engine.hold(down) }
        .allowsHitTesting(engine.streaming)
        .accessibilityLabel(label)
    }
}

extension View {
    func card() -> some View {
        padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemGroupedBackground)))
    }

    func screenBackground() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
    }
}
