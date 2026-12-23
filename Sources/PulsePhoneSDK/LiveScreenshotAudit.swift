import PulsePhoneSharedDefinitions

package struct LiveScreenshotAudit: Sendable {
    package enum Outcome: String, Sendable { case cancelled, failed, succeeded }
    let target: CanonicalUDID
    let actionID: CanonicalUUID
    let outcome: Outcome?
    let timestamp = SystemMonotonicClock().now().nanoseconds

    package init(actionID: CanonicalUUID, target: CanonicalUDID, outcome: Outcome? = nil) {
        self.actionID = actionID
        self.target = target
        self.outcome = outcome
    }

    package func body(clientInstanceID: CanonicalUUID) throws -> RepositoryJSONObject {
        let payload = try object(outcome.map { [("outcome", .string($0.rawValue))] } ?? [])
        return try object([
            ("actionID", .string(actionID.canonicalString)), ("canonicalUDID", .string(target.rawValue)),
            ("commandID", .string("screenshot.gui")), ("eventKind", .string(outcome == nil ? "action.begin" : "action.terminal")),
            ("payload", .object(payload)), ("sourceClientInstanceID", .string(clientInstanceID.canonicalString)),
            ("sourceRole", .string("gui")), ("timestampMonotonicNs", .number(.uint64(timestamp))),
        ])
    }
}
