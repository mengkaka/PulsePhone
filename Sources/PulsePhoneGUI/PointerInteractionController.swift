import Foundation
import enum PulsePhoneCommandPlanner.ArgumentNormalizer
import struct PulsePhoneCommandPlanner.NormalizedPointV1
import PulsePhoneSharedDefinitions

public struct PointerViewPoint: Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct PointerVisibleImageRect: Equatable, Sendable {
    public let height: Double
    public let width: Double
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public enum PointerInteractionFrameKind: String, Equatable, Sendable {
    case begin
    case cancel
    case end
    case move
}

public enum PointerEdgeClassification: String, Equatable, Sendable {
    case bottom
    case left
    case none
    case right
    case top
}

public struct PointerInteractionFrame: Equatable, Sendable {
    public let edge: PointerEdgeClassification
    public let expectedGeometry: GeometryAssertionDTO
    public let kind: PointerInteractionFrameKind
    public let point: NormalizedPointV1
    public let sequence: UInt64
}

public enum PointerInteractionControllerError: Error, Equatable, Sendable {
    case alreadyActive
    case invalidPoint
    case invalidVisibleRect
    case notActive
    case outsideInteractionRegion
    case sequenceExhausted
}

public struct PointerInteractionController: Sendable {
    public static let edgeSlopPoints = 28.0
    public static let edgeSnapPoints = 18.0
    public static let edgeGestureDragThresholdPoints = 6.0
    public static let edgeTapHoldCommitMilliseconds: UInt64 = 300

    private struct ActiveInteraction: Sendable {
        var geometry: GeometryAssertionDTO
        var lastEdge: PointerEdgeClassification
        var lastPoint: NormalizedPointV1
        var nextSequence: UInt64
    }

    private struct PendingEdgeCandidate: Sendable {
        var geometry: GeometryAssertionDTO
        let startPoint: PointerViewPoint
        let startRect: PointerVisibleImageRect
        let candidateEdges: [PointerEdgeClassification]
    }

    private var active: ActiveInteraction?
    private var pendingEdge: PendingEdgeCandidate?

    public init() {}

    public var isActive: Bool { active != nil || pendingEdge != nil }
    public var hasPendingEdgeDisambiguation: Bool { pendingEdge != nil }

    public mutating func begin(
        at point: PointerViewPoint,
        visibleImageRect: PointerVisibleImageRect,
        geometry: DisplayGeometryDTO
    ) throws -> PointerInteractionFrame {
        guard active == nil, pendingEdge == nil else {
            throw PointerInteractionControllerError.alreadyActive
        }
        let projection = try project(
            point,
            in: visibleImageRect,
            requiresInitialHit: true,
            allowEdgeSnap: true
        )
        return activate(
            geometry: GeometryAssertionDTO(
                expectedConnectionEpoch: geometry.connectionEpoch,
                expectedGeometryRevision: geometry.geometryRevision
            ),
            point: projection.point,
            edge: projection.edge
        )
    }

    public mutating func beginGesture(
        at point: PointerViewPoint,
        visibleImageRect: PointerVisibleImageRect,
        geometry: DisplayGeometryDTO
    ) throws -> [PointerInteractionFrame] {
        guard active == nil, pendingEdge == nil else {
            throw PointerInteractionControllerError.alreadyActive
        }
        try validate(point: point, rect: visibleImageRect, requiresInitialHit: true)
        let assertion = GeometryAssertionDTO(
            expectedConnectionEpoch: geometry.connectionEpoch,
            expectedGeometryRevision: geometry.geometryRevision
        )
        let outsideRect = point.x < visibleImageRect.x
            || point.x > visibleImageRect.x + visibleImageRect.width
            || point.y < visibleImageRect.y
            || point.y > visibleImageRect.y + visibleImageRect.height
        if outsideRect {
            let projection = try project(
                point,
                in: visibleImageRect,
                requiresInitialHit: false,
                allowEdgeSnap: true
            )
            return [activate(
                geometry: assertion,
                point: projection.point,
                edge: projection.edge
            )]
        }

        let candidateEdges = candidateEdgesWithinSnapZone(
            point: point,
            in: visibleImageRect
        )
        if candidateEdges.isEmpty {
            let projection = try project(
                point,
                in: visibleImageRect,
                requiresInitialHit: false,
                allowEdgeSnap: false
            )
            return [activate(
                geometry: assertion,
                point: projection.point,
                edge: .none
            )]
        }

        pendingEdge = PendingEdgeCandidate(
            geometry: assertion,
            startPoint: point,
            startRect: visibleImageRect,
            candidateEdges: candidateEdges
        )
        return []
    }

    public mutating func move(
        to point: PointerViewPoint,
        visibleImageRect: PointerVisibleImageRect
    ) throws -> PointerInteractionFrame {
        try makeActiveFrame(
            kind: .move,
            point: point,
            visibleImageRect: visibleImageRect,
            endsInteraction: false
        )
    }

    public mutating func moveGesture(
        to point: PointerViewPoint,
        visibleImageRect: PointerVisibleImageRect
    ) throws -> [PointerInteractionFrame] {
        if active != nil {
            return [try makeActiveFrame(
                kind: .move,
                point: point,
                visibleImageRect: visibleImageRect,
                endsInteraction: false
            )]
        }
        guard let pending = pendingEdge else {
            throw PointerInteractionControllerError.notActive
        }
        try validate(point: point, rect: visibleImageRect, requiresInitialHit: false)
        let dx = point.x - pending.startPoint.x
        let dy = point.y - pending.startPoint.y
        guard hypot(dx, dy) >= Self.edgeGestureDragThresholdPoints else {
            return []
        }
        if let matchedEdge = matchedInwardEdge(
            candidates: pending.candidateEdges,
            dx: dx,
            dy: dy
        ) {
            pendingEdge = nil
            let snappedBegin = try projectSnapped(
                pending.startPoint,
                in: pending.startRect,
                edge: matchedEdge
            )
            let beginFrame = activate(
                geometry: pending.geometry,
                point: snappedBegin,
                edge: matchedEdge
            )
            let moveFrame = try makeActiveFrame(
                kind: .move,
                point: point,
                visibleImageRect: visibleImageRect,
                endsInteraction: false
            )
            return [beginFrame, moveFrame]
        }
        pendingEdge = nil
        let unsnappedBegin = try project(
            pending.startPoint,
            in: pending.startRect,
            requiresInitialHit: false,
            allowEdgeSnap: false
        )
        let beginFrame = activate(
            geometry: pending.geometry,
            point: unsnappedBegin.point,
            edge: .none
        )
        let moveFrame = try makeActiveFrame(
            kind: .move,
            point: point,
            visibleImageRect: visibleImageRect,
            endsInteraction: false
        )
        return [beginFrame, moveFrame]
    }

    public mutating func end(
        at point: PointerViewPoint,
        visibleImageRect: PointerVisibleImageRect
    ) throws -> PointerInteractionFrame {
        try makeActiveFrame(
            kind: .end,
            point: point,
            visibleImageRect: visibleImageRect,
            endsInteraction: true
        )
    }

    public mutating func endGesture(
        at point: PointerViewPoint,
        visibleImageRect: PointerVisibleImageRect
    ) throws -> [PointerInteractionFrame] {
        if active != nil {
            return [try makeActiveFrame(
                kind: .end,
                point: point,
                visibleImageRect: visibleImageRect,
                endsInteraction: true
            )]
        }
        guard let pending = pendingEdge else {
            throw PointerInteractionControllerError.notActive
        }
        try validate(point: point, rect: visibleImageRect, requiresInitialHit: false)
        pendingEdge = nil
        let unsnappedBegin = try project(
            pending.startPoint,
            in: pending.startRect,
            requiresInitialHit: false,
            allowEdgeSnap: false
        )
        let beginFrame = activate(
            geometry: pending.geometry,
            point: unsnappedBegin.point,
            edge: .none
        )
        let endFrame = try makeActiveFrame(
            kind: .end,
            point: point,
            visibleImageRect: visibleImageRect,
            endsInteraction: true
        )
        return [beginFrame, endFrame]
    }

    public mutating func commitPendingNormalTouch() throws
        -> PointerInteractionFrame?
    {
        guard let pending = pendingEdge else { return nil }
        pendingEdge = nil
        let unsnappedBegin = try project(
            pending.startPoint,
            in: pending.startRect,
            requiresInitialHit: false,
            allowEdgeSnap: false
        )
        return activate(
            geometry: pending.geometry,
            point: unsnappedBegin.point,
            edge: .none
        )
    }

    public mutating func cancel() throws -> PointerInteractionFrame {
        pendingEdge = nil
        guard let current = active else {
            throw PointerInteractionControllerError.notActive
        }
        let sequence = current.nextSequence
        guard sequence < UInt64.max else {
            throw PointerInteractionControllerError.sequenceExhausted
        }
        active = nil
        return PointerInteractionFrame(
            edge: current.lastEdge,
            expectedGeometry: current.geometry,
            kind: .cancel,
            point: current.lastPoint,
            sequence: sequence
        )
    }

    public mutating func geometryDidChange(
        to geometry: DisplayGeometryDTO
    ) throws -> PointerInteractionFrame? {
        if let pending = pendingEdge {
            do {
                try pending.geometry.validate(geometry)
                return nil
            } catch is GeometryDTOValidationError {
                pendingEdge = nil
                return nil
            }
        }
        guard let current = active else { return nil }
        do {
            try current.geometry.validate(geometry)
            return nil
        } catch is GeometryDTOValidationError {
            return try cancel()
        }
    }

    mutating func adoptGeometryRevision(
        from previous: DisplayGeometryDTO,
        to accepted: DisplayGeometryDTO
    ) -> Bool {
        guard previous.connectionEpoch == accepted.connectionEpoch,
              previous.logicalWidth == accepted.logicalWidth,
              previous.logicalHeight == accepted.logicalHeight,
              previous.orientation == accepted.orientation,
              accepted.geometryRevision >= previous.geometryRevision
        else { return false }
        let previousAssertion = GeometryAssertionDTO(
            expectedConnectionEpoch: previous.connectionEpoch,
            expectedGeometryRevision: previous.geometryRevision
        )
        let acceptedAssertion = GeometryAssertionDTO(
            expectedConnectionEpoch: accepted.connectionEpoch,
            expectedGeometryRevision: accepted.geometryRevision
        )
        if var pending = pendingEdge {
            guard pending.geometry == previousAssertion else { return false }
            pending.geometry = acceptedAssertion
            pendingEdge = pending
            return true
        }
        guard var current = active else { return true }
        guard current.geometry == previousAssertion else { return false }
        current.geometry = acceptedAssertion
        active = current
        return true
    }

    private mutating func activate(
        geometry: GeometryAssertionDTO,
        point: NormalizedPointV1,
        edge: PointerEdgeClassification
    ) -> PointerInteractionFrame {
        active = ActiveInteraction(
            geometry: geometry,
            lastEdge: edge,
            lastPoint: point,
            nextSequence: 1
        )
        return PointerInteractionFrame(
            edge: edge,
            expectedGeometry: geometry,
            kind: .begin,
            point: point,
            sequence: 0
        )
    }

    private mutating func makeActiveFrame(
        kind: PointerInteractionFrameKind,
        point: PointerViewPoint,
        visibleImageRect: PointerVisibleImageRect,
        endsInteraction: Bool
    ) throws -> PointerInteractionFrame {
        guard var current = active else {
            throw PointerInteractionControllerError.notActive
        }
        let projection = try project(
            point,
            in: visibleImageRect,
            requiresInitialHit: false,
            allowEdgeSnap: false
        )
        let sequence = current.nextSequence
        guard sequence < UInt64.max else {
            throw PointerInteractionControllerError.sequenceExhausted
        }
        current.nextSequence += 1
        current.lastPoint = projection.point
        current.lastEdge = projection.edge
        active = endsInteraction ? nil : current
        return PointerInteractionFrame(
            edge: projection.edge,
            expectedGeometry: current.geometry,
            kind: kind,
            point: projection.point,
            sequence: sequence
        )
    }

    private func validate(
        point: PointerViewPoint,
        rect: PointerVisibleImageRect,
        requiresInitialHit: Bool
    ) throws {
        guard point.x.isFinite, point.y.isFinite else {
            throw PointerInteractionControllerError.invalidPoint
        }
        guard rect.x.isFinite, rect.y.isFinite,
              rect.width.isFinite, rect.height.isFinite,
              rect.width > 0, rect.height > 0
        else {
            throw PointerInteractionControllerError.invalidVisibleRect
        }
        if requiresInitialHit {
            let slop = Self.edgeSlopPoints
            guard point.x >= rect.x - slop,
                  point.x <= rect.x + rect.width + slop,
                  point.y >= rect.y - slop,
                  point.y <= rect.y + rect.height + slop
            else {
                throw PointerInteractionControllerError.outsideInteractionRegion
            }
        }
    }

    private func candidateEdgesWithinSnapZone(
        point: PointerViewPoint,
        in rect: PointerVisibleImageRect
    ) -> [PointerEdgeClassification] {
        let distances: [(PointerEdgeClassification, Double)] = [
            (.left, point.x - rect.x),
            (.right, rect.x + rect.width - point.x),
            (.top, point.y - rect.y),
            (.bottom, rect.y + rect.height - point.y),
        ]
        return distances
            .filter { $0.1 <= Self.edgeSnapPoints }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    private func matchedInwardEdge(
        candidates: [PointerEdgeClassification],
        dx: Double,
        dy: Double
    ) -> PointerEdgeClassification? {
        var best: (
            edge: PointerEdgeClassification,
            inward: Double,
            isVertical: Bool
        )?
        for edge in candidates {
            let inward: Double
            let parallel: Double
            let isVertical: Bool
            switch edge {
            case .left:
                inward = dx
                parallel = abs(dy)
                isVertical = false
            case .right:
                inward = -dx
                parallel = abs(dy)
                isVertical = false
            case .top:
                inward = dy
                parallel = abs(dx)
                isVertical = true
            case .bottom:
                inward = -dy
                parallel = abs(dx)
                isVertical = true
            case .none:
                continue
            }
            guard inward > 0, inward >= parallel * 0.5 else { continue }
            if let current = best {
                if inward > current.inward + 0.5
                    || (abs(inward - current.inward) <= 0.5
                        && isVertical
                        && !current.isVertical)
                {
                    best = (edge, inward, isVertical)
                }
            } else {
                best = (edge, inward, isVertical)
            }
        }
        return best?.edge
    }

    private func projectSnapped(
        _ point: PointerViewPoint,
        in rect: PointerVisibleImageRect,
        edge: PointerEdgeClassification
    ) throws -> NormalizedPointV1 {
        var clampedX = min(max(point.x, rect.x), rect.x + rect.width)
        var clampedY = min(max(point.y, rect.y), rect.y + rect.height)
        switch edge {
        case .left: clampedX = rect.x
        case .right: clampedX = rect.x + rect.width
        case .top: clampedY = rect.y
        case .bottom: clampedY = rect.y + rect.height
        case .none: break
        }
        return try normalize(clampedX: clampedX, clampedY: clampedY, in: rect)
    }

    private func project(
        _ point: PointerViewPoint,
        in rect: PointerVisibleImageRect,
        requiresInitialHit: Bool,
        allowEdgeSnap: Bool
    ) throws -> (point: NormalizedPointV1, edge: PointerEdgeClassification) {
        try validate(point: point, rect: rect, requiresInitialHit: requiresInitialHit)

        var clampedX = min(max(point.x, rect.x), rect.x + rect.width)
        var clampedY = min(max(point.y, rect.y), rect.y + rect.height)
        let edge: PointerEdgeClassification
        if allowEdgeSnap {
            let candidates: [(PointerEdgeClassification, Double)] = [
                (.left, clampedX - rect.x),
                (.right, rect.x + rect.width - clampedX),
                (.top, clampedY - rect.y),
                (.bottom, rect.y + rect.height - clampedY),
            ]
            let closest = candidates.min { $0.1 < $1.1 }
            if let closest, closest.1 <= Self.edgeSnapPoints {
                edge = closest.0
                switch edge {
                case .left: clampedX = rect.x
                case .right: clampedX = rect.x + rect.width
                case .top: clampedY = rect.y
                case .bottom: clampedY = rect.y + rect.height
                case .none: break
                }
            } else {
                edge = .none
            }
        } else {
            edge = .none
        }

        return (try normalize(clampedX: clampedX, clampedY: clampedY, in: rect), edge)
    }

    private func normalize(
        clampedX: Double,
        clampedY: Double,
        in rect: PointerVisibleImageRect
    ) throws -> NormalizedPointV1 {
        let x = try canonicalUnit((clampedX - rect.x) / rect.width)
        let y = try canonicalUnit((clampedY - rect.y) / rect.height)
        let normalized = try ArgumentNormalizer.normalize(
            schemaID: "normalizedPoint.v1",
            raw: ["point": "\(x),\(y)"]
        )
        guard case .point(let value)? = normalized.values["point"] else {
            throw PointerInteractionControllerError.invalidPoint
        }
        return value
    }

    private func canonicalUnit(_ value: Double) throws -> String {
        if value <= 0 { return "0" }
        if value >= 1 { return "1" }
        var text = String(
            format: "%.18f",
            locale: Locale(identifier: "en_US_POSIX"),
            value
        )
        while text.last == "0" { text.removeLast() }
        if text.last == "." { text.removeLast() }
        guard !text.isEmpty else {
            throw PointerInteractionControllerError.invalidPoint
        }
        return text
    }
}
