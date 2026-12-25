import Foundation

/// Everyone who holds hob keys (V1::PrincipalsController).
struct PrincipalList: Decodable {
    let principals: [Principal]
    /// Lowest first.
    let realms: [String]
    let kinds: [String]

    /// What a key for this principal may be given.
    func clearances(for principal: Principal) -> [String] {
        guard let top = realms.firstIndex(of: principal.maxClearance) else { return realms }
        return Array(realms[...top])
    }
}

struct Principal: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String
    let kind: String
    let maxClearance: String
    let signsIn: Bool
    var frozenAt: Date?
    var freezeReason: String?
    let keys: [Key]

    struct Key: Decodable, Identifiable, Hashable {
        let id: Int
        let surface: String
        let clearance: String
        /// Set when it asks for more than its principal may have.
        var asks: String?
        let createdAt: Date
        var lastUsedAt: Date?
        /// The one this app is using.
        let current: Bool
    }
}

struct NewPrincipal: Encodable {
    var name = ""
    var kind = "agent"
    var maxClearance = "household"
}

struct NewKey: Encodable {
    var surface = ""
    var clearance = ""
}

/// A key's raw token: hob keeps only a digest, so this is the one time it is seen.
struct MintedKey: Decodable, Identifiable {
    let token: String
    let principal: String
    let surface: String
    let clearance: String
    let rotated: Int

    var id: String { token }
}

/// One edit to a gofer or herald key, on the record.
struct KeyChange: Decodable, Identifiable {
    let id: String
    let at: Date
    var `where`: String?
    let keyName: String
    var by: String?
    var before: String?
    let after: String
    var rationale: String?
}

struct GoferKeys: Decodable {
    let browsers: [String]
    let history: [KeyChange]
}

/// The key a browser uses, as gofer has it.
struct GoferKey: Decodable {
    let name: String
    var domains: [String]?
}

/// `domains` is one per line and replaces the whole list.
struct GoferKeyEdit: Encodable {
    var browser = ""
    var keyName = ""
    var domains = ""
    var unrestricted = false
    var rationale = ""
}

struct HeraldKeys: Decodable {
    let heralds: [String]
    let history: [KeyChange]
}

struct HeraldKeyList: Decodable {
    let keys: [HeraldKey]
}

struct HeraldKey: Decodable, Identifiable {
    let name: String
    let permissions: [String]
    let chats: [String]
    let handles: [String]
    let unscoped: Bool
    var changedAt: String?

    var id: String { name }
}

/// `chats` and `handles` are one per line and replace the whole scope.
struct HeraldKeyEdit: Encodable, Identifiable {
    let backend: String
    let keyName: String
    var permissions: [String]
    var chats: String
    var handles: String
    var unscoped: Bool
    var rationale = ""

    var id: String { "\(backend)/\(keyName)" }

    init(backend: String, key: HeraldKey) {
        self.backend = backend
        keyName = key.name
        permissions = key.permissions
        chats = key.chats.joined(separator: "\n")
        handles = key.handles.joined(separator: "\n")
        unscoped = key.unscoped
    }
}
