import Foundation

/// POST /v1/todos (TODOS.md): only what is set is sent, since hob refuses an
/// attribute it does not know. With no list it lands in the inbox of the
/// person's primary backend.
struct TodoDraft: Encodable {
    var title: String
    var notes: String?
    var flagged: Bool?
}

/// A todo as hob answers with one, in part.
struct Todo: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let backend: String
}
