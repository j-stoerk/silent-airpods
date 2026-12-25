import Foundation

/// What happens when a phrase is recognised.
struct CommandAction: Codable, Equatable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case link      // open an app or web page
        case shortcut  // run a shortcut from Apple's Shortcuts app
        case call      // phone call (iOS asks before it dials)
        case torch     // flashlight on/off
        case show      // only show the phrase
    }

    var kind: Kind
    var value = ""
    /// Shortcuts only: come back to SilentPods afterwards, so hands-free listening goes on.
    var comeBack = true

    /// The address iOS has to open for this action, nil if there is none or it is incomplete.
    var url: URL? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .link:
            guard !text.isEmpty else { return nil }
            let hasScheme = text.range(of: "^[A-Za-z][A-Za-z0-9+.-]*:", options: .regularExpression) != nil
            return URL(string: hasScheme ? text : "https://" + text)
        case .shortcut:
            guard !text.isEmpty, let name = Self.escape(text) else { return nil }
            guard comeBack else { return URL(string: "shortcuts://run-shortcut?name=\(name)") }
            return URL(string: "shortcuts://x-callback-url/run-shortcut?name=\(name)"
                + "&x-success=silentpods%3A%2F%2Fdone&x-cancel=silentpods%3A%2F%2Fdone"
                + "&x-error=silentpods%3A%2F%2Ffailed")
        case .call:
            let digits = text.filter { "+0123456789*#".contains($0) }
            guard digits.contains(where: { $0.isNumber }) else { return nil }
            return URL(string: "tel:" + digits.replacingOccurrences(of: "#", with: "%23"))
        case .torch, .show:
            return nil
        }
    }

    private static func escape(_ text: String) -> String? {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed)
    }
}

struct Command: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var phrase: String
    var action: CommandAction

    static let starter = [
        Command(phrase: "Spiele Lieblingssongs auf Spotify",
                action: CommandAction(kind: .link, value: "spotify:collection:tracks")),
    ]
}

/// Keeps phrases and takes as JSON files in one folder.
struct Store: Sendable {
    let folder: URL

    private var takesFile: URL { folder.appendingPathComponent("takes.json") }
    private var commandsFile: URL { folder.appendingPathComponent("commands.json") }

    func loadTakes() -> [Take] { (try? Self.readTakes(takesFile)) ?? [] }

    func loadCommands() -> [Command]? {
        (try? Data(contentsOf: commandsFile)).flatMap { try? JSONDecoder().decode([Command].self, from: $0) }
    }

    func save(_ takes: [Take]) throws { try write(takes, to: takesFile) }
    func save(_ commands: [Command]) throws { try write(commands, to: commandsFile) }

    /// Reads takes from this app or from the PC version (the same format).
    static func readTakes(_ file: URL) throws -> [Take] {
        try JSONDecoder().decode([Take].self, from: Data(contentsOf: file))
    }

    private func write<T: Encodable>(_ value: T, to file: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: file, options: .atomic)
    }
}
