import Contacts
import Foundation

/// Someone in the phone's contacts whom hob could know: a name, and a number
/// or an address to know them by.
struct PhoneContact: Identifiable {
    let id: String
    let name: String
    let names: [String]
    let handles: [ContactImport.Handle]
    let keyDates: [ContactImport.KeyDate]

    func card(as person: String? = nil) -> ContactImport.Card {
        ContactImport.Card(name: name, names: names, handles: handles, keyDates: keyDates, person: person)
    }

    func matches(_ search: String) -> Bool {
        ([name] + names + handles.map(\.address)).contains { $0.localizedStandardContains(search) }
    }
}

/// Reads the phone's contacts: names, numbers, email addresses, birthdays and
/// anniversaries. Nothing else on a card is asked for, and nothing is written.
enum ContactReader {
    static var status: CNAuthorizationStatus { CNContactStore.authorizationStatus(for: .contacts) }

    /// Asks the first time. Whether any may be read.
    static func allowed() async -> Bool {
        if status == .notDetermined { _ = try? await CNContactStore().requestAccess(for: .contacts) }
        return status != .denied && status != .restricted
    }

    /// Everyone the phone shares who has a number or an address, in the
    /// phone's own order.
    static func all() async throws -> [PhoneContact] {
        try await Task.detached(priority: .userInitiated) {
            let request = CNContactFetchRequest(keysToFetch: [
                CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
                CNContactNamePrefixKey, CNContactNicknameKey, CNContactOrganizationNameKey,
                CNContactPhoneNumbersKey, CNContactEmailAddressesKey, CNContactBirthdayKey, CNContactDatesKey,
            ].map { $0 as? CNKeyDescriptor ?? ($0 as! String) as CNKeyDescriptor })
            request.sortOrder = .userDefault
            var found: [PhoneContact] = []
            try CNContactStore().enumerateContacts(with: request) { contact, _ in
                if let read = read(contact) { found.append(read) }
            }
            return found
        }.value
    }

    private static func read(_ contact: CNContact) -> PhoneContact? {
        let handles = contact.phoneNumbers.map { handle($0.value.stringValue, "phone", $0.label) }
            + contact.emailAddresses.map { handle($0.value as String, "email", $0.label) }
        guard !handles.isEmpty else { return nil }

        // "Dr." is not what anyone is known by.
        let plain = contact.mutableCopy() as! CNMutableContact
        plain.namePrefix = ""
        let nickname = trimmed(contact.nickname)
        let full = trimmed(CNContactFormatter.string(from: plain, style: .fullName))
        guard let name = full ?? nickname ?? trimmed(contact.organizationName) else { return nil }

        var dates: [ContactImport.KeyDate] = []
        if let birthday = contact.birthday.flatMap(day) { dates.append(.init(kind: "birthday", date: birthday)) }
        if let anniversary = contact.dates.first(where: { $0.label == CNLabelDateAnniversary }).flatMap({ day($0.value as DateComponents) }) {
            dates.append(.init(kind: "anniversary", date: anniversary))
        }
        return PhoneContact(id: contact.identifier, name: String(name.prefix(200)), names: [nickname].compactMap { $0 }.filter { $0 != name },
                            handles: handles, keyDates: dates)
    }

    private static func handle(_ address: String, _ kind: String, _ label: String?) -> ContactImport.Handle {
        // "mobile", not "_$!<Mobile>!$_".
        let label = label.flatMap { trimmed(CNLabeledValue<NSString>.localizedString(forLabel: $0)) }
        return .init(address: address, kind: kind, label: label)
    }

    private static func day(_ date: DateComponents) -> String? {
        guard let month = date.month, let day = date.day else { return nil }
        // Some address books write "no year" as 1604.
        guard let year = date.year, year > 1604 else { return String(format: "--%02d-%02d", month, day) }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    private static func trimmed(_ text: String?) -> String? {
        let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }
}
