import Foundation

/// hob at a glance. Mirrors Dashboard#as_json (app/services/dashboard.rb).
struct Dashboard: Decodable {
    let waiting: Waiting
    let ward: Ward
    let threats: [Threat]
    let usage: Usage
    let sentinel: Sentinel
    let missions: Missions
    let schedules: Schedules
    let agents: [Agent]
    let loops: Loops
    let situation: Situation
    let phones: [Phone]
    let board: [Post]
    let counts: [Count]

    struct Waiting: Decodable {
        let requests: Int
        let petitions: Int
        let proposals: [Proposal]
        let frozen: [Frozen]

        var total: Int { requests + petitions + proposals.count + frozen.count }

        struct Proposal: Decodable, Hashable {
            let threat: String
            let about: String
            let title: String
        }

        struct Frozen: Decodable, Identifiable {
            let id: Int
            let name: String
            let since: Date
            var reason: String?
        }
    }

    struct Ward: Decodable {
        let failing: Int
        let errors: Int
        let warnings: Int
        let acknowledged: Int
        let stale: [String]
        var headline: String?
        var run: String?
    }

    struct Threat: Decodable, Identifiable {
        let id: String
        let title: String
        var severity: String?
        let status: String
        let exploited: Bool
        let updatedAt: Date
    }

    struct Usage: Decodable {
        let periods: [Period]
        let models: [Model]
        let errors: [Failure]

        struct Period: Decodable, Identifiable {
            let label: String
            let period: String
            let calls: Int
            let inputTokens: Int
            let outputTokens: Int
            let cost: Double
            /// False when some calls have no price, so the cost is a floor.
            let priced: Bool
            let failed: Int

            var id: String { period }
        }

        struct Model: Decodable, Identifiable {
            let model: String
            let calls: Int
            let cost: Double

            var id: String { model }
        }

        struct Failure: Decodable, Identifiable {
            let id: String
            let status: String
            var model: String?
            var surface: String?
            var error: String?
            let createdAt: Date
        }
    }

    struct Sentinel: Decodable {
        let statuses: [String: Int]
        let top: [Asked]

        struct Asked: Decodable, Identifiable {
            let capability: String
            let count: Int

            var id: String { capability }
        }
    }

    struct Missions: Decodable {
        let counts: [String: Int]
        let open: [Row]
        let failed: [Row]

        struct Row: Decodable, Identifiable {
            let id: String
            let title: String
            let assignee: String
            let status: String
            let attempts: Int
            var error: String?
            /// The forge's own, with a page of its own. Absent from an older hob.
            var forge: Bool?
            let at: Date
        }
    }

    struct Schedules: Decodable {
        let upcoming: [Row]
        let skipping: [Row]

        struct Row: Decodable, Hashable {
            let name: String
            let assignee: String
            var nextFireAt: Date?
        }
    }

    struct Agent: Decodable, Identifiable {
        let id: Int
        let name: String
        let clearance: String
        let frozen: Bool
        var lastSeenAt: Date?
    }

    struct Loops: Decodable {
        let matched: Int
        let items: [Row]

        struct Row: Decodable, Hashable {
            var person: String?
            var who: String?
            let kind: String
            let ageDays: Int
            var summary: String?
        }
    }

    struct Situation: Decodable {
        var dayPart: String?
        let lines: [String]
    }

    struct Phone: Decodable, Hashable {
        let person: String
        let name: String
        var lastSeenAt: Date?
    }

    struct Post: Decodable, Identifiable {
        let id: String
        let sender: String
        let thread: String
        let body: String
        let createdAt: Date
    }

    struct Count: Decodable, Identifiable {
        let label: String
        let count: Int

        var id: String { label }
    }
}
