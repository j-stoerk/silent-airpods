import SwiftUI

struct CommandsView: View {
    @EnvironmentObject var engine: Engine
    @State private var editing: Command?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(engine.commands) { command in
                        Button { editing = command } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(command.phrase).foregroundStyle(.primary)
                                Text(command.action.summary).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .tint(.primary)
                    }
                } footer: {
                    Text("iOS erlaubt SilentPods, Apps zu öffnen und Kurzbefehle zu starten. In anderen Apps tippen "
                        + "kann es nicht, dafür nimmst du einen Kurzbefehl.")
                }
            }
            .navigationTitle("Befehle")
            .toolbar {
                Button("Neuer Befehl", systemImage: "plus") {
                    editing = Command(phrase: "", action: CommandAction(kind: .link))
                }
            }
            .sheet(item: $editing) { CommandEditor(command: $0) }
        }
    }
}

extension CommandAction {
    var summary: String {
        switch kind {
        case .link: return value.isEmpty ? "Öffnet noch nichts" : "Öffnet \(value)"
        case .shortcut: return value.isEmpty ? "Kurzbefehl fehlt noch" : "Kurzbefehl „\(value)“"
        case .call: return value.isEmpty ? "Nummer fehlt noch" : "Ruft \(value) an"
        case .torch: return "Taschenlampe an/aus"
        case .show: return "Zeigt nur den Satz an"
        }
    }
}

struct CommandEditor: View {
    @EnvironmentObject var engine: Engine
    @Environment(\.dismiss) private var dismiss
    @State var command: Command
    @State private var problem: String?
    @State private var confirmDelete = false

    /// Addresses that open an app. The app has to be installed.
    private static let apps = [
        ("Spotify: Lieblingssongs", "spotify:collection:tracks"),
        ("Kalender", "calshow://"),
        ("Karten", "maps://"),
        ("Musik", "music://"),
        ("Mail", "message://"),
        ("Nachrichten", "sms:"),
        ("WhatsApp", "whatsapp://"),
        ("YouTube", "youtube://"),
    ]

    private var isNew: Bool { !engine.commands.contains { $0.id == command.id } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Zum Beispiel: Öffne meinen Kalender", text: $command.phrase, axis: .vertical)
                } header: {
                    Text("Satz")
                } footer: {
                    Text("Längere Sätze mit unterschiedlich vielen Silben lassen sich besser unterscheiden.")
                }
                Section("Aktion") {
                    Picker("Aktion", selection: $command.action.kind) {
                        Text("App oder Link öffnen").tag(CommandAction.Kind.link)
                        Text("Kurzbefehl starten").tag(CommandAction.Kind.shortcut)
                        Text("Anrufen").tag(CommandAction.Kind.call)
                        Text("Taschenlampe an/aus").tag(CommandAction.Kind.torch)
                        Text("Nur anzeigen").tag(CommandAction.Kind.show)
                    }
                    details
                    Button("Aktion jetzt testen") { Task { problem = await engine.test(command.action) } }
                        .disabled(command.action.url == nil && command.action.kind != .torch)
                }
                if let problem { Text(problem).foregroundStyle(.red) }
                if !isNew {
                    Section {
                        Button("Befehl löschen", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .onChange(of: command.action.kind) { command.action.value = "" }
            .navigationTitle(isNew ? "Neuer Befehl" : "Befehl")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        problem = engine.save(command)
                        if problem == nil { dismiss() }
                    }
                }
            }
            .confirmationDialog("Befehl und seine Aufnahmen löschen?", isPresented: $confirmDelete,
                                titleVisibility: .visible) {
                Button("Löschen", role: .destructive) {
                    engine.delete(command)
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder private var details: some View {
        switch command.action.kind {
        case .link:
            TextField("Adresse, z. B. spotify: oder https://…", text: $command.action.value)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Menu("App aus Liste wählen") {
                ForEach(Self.apps, id: \.1) { app in
                    Button(app.0) { command.action.value = app.1 }
                }
            }
        case .shortcut:
            TextField("Genauer Name des Kurzbefehls", text: $command.action.value)
                .autocorrectionDisabled()
            Toggle("Danach zurück zu SilentPods", isOn: $command.action.comeBack)
        case .call:
            TextField("Telefonnummer", text: $command.action.value)
                .keyboardType(.phonePad)
        case .torch, .show:
            EmptyView()
        }
    }
}
