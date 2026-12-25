import AppIntents

/// "Stumm zuhören" for the Shortcuts app, Back Tap, the Action button and Siri: opens SilentPods and listens for one
/// command right away, without touching the screen.
struct ListenIntent: AppIntent {
    static let title: LocalizedStringResource = "Stumm zuhören"
    static let description = IntentDescription("Öffnet SilentPods und wartet auf einen stummen Befehl.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Engine.shared.listenOnce()
        return .result()
    }
}

struct SilentPodsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ListenIntent(),
                    phrases: ["Stumm zuhören mit \(.applicationName)", "\(.applicationName) zuhören"],
                    shortTitle: "Stumm zuhören",
                    systemImageName: "mouth")
    }
}
