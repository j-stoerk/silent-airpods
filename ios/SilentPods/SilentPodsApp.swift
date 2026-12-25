import SwiftUI

@main
struct SilentPodsApp: App {
    @StateObject private var engine = Engine.current
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(engine)
                .onOpenURL { engine.open($0) }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    switch phase {
                    case .active: engine.enterForeground()
                    case .background: engine.enterBackground()
                    default: break
                    }
                }
        }
    }
}

extension Engine {
    /// The simulator has no AirPods; started with "-demo" it shows made-up data (see Demo.swift).
    static var current: Engine {
        #if targetEnvironment(simulator)
        if let demo = Demo.engine { return demo }
        #endif
        return shared
    }
}

struct RootView: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        TabView(selection: $engine.screen) {
            UseView()
                .tabItem { Label("Benutzen", systemImage: "mouth") }
                .tag(Engine.Screen.use)
            TrainView()
                .tabItem { Label("Training", systemImage: "waveform") }
                .tag(Engine.Screen.train)
            CommandsView()
                .tabItem { Label("Befehle", systemImage: "list.bullet") }
                .tag(Engine.Screen.commands)
        }
        .alert(engine.notice ?? "", isPresented: Binding(get: { engine.notice != nil },
                                                        set: { if !$0 { engine.notice = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }
}
