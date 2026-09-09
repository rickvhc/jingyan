import JingyanInstallerCore

struct JingyanFailureNoticeContent: Equatable {
    let reason: String
    let confidence: FailureReasonConfidence

    var requiresUserJudgment: Bool {
        confidence != .confirmed
    }
}

enum JingyanResourcePresentation {
    static func failure(
        resourceType: JingyanResourceType,
        kind: String
    ) -> Bool {
        resourceType == .jingyan && kind == JingyanKind.failure.rawValue
    }

    static func failure(_ document: JingyanDocument) -> Bool {
        failure(resourceType: document.resourceType, kind: document.kind)
    }

    static func typeTitleKey(
        resourceType: JingyanResourceType,
        kind: String
    ) -> String {
        if failure(resourceType: resourceType, kind: kind) {
            return "library.type.failure"
        }
        return resourceType == .jingyan
            ? "library.type.jingyan"
            : "library.type.skill"
    }

    static func typeTitleKey(_ document: JingyanDocument) -> String {
        typeTitleKey(resourceType: document.resourceType, kind: document.kind)
    }

    static func icon(
        resourceType: JingyanResourceType,
        kind: String
    ) -> String {
        if failure(resourceType: resourceType, kind: kind) {
            return "exclamationmark.triangle.fill"
        }
        return resourceType == .jingyan ? "note.text" : "hammer"
    }

    static func icon(_ document: JingyanDocument) -> String {
        icon(resourceType: document.resourceType, kind: document.kind)
    }

    static func failureNotice(
        for document: JingyanDocument
    ) -> JingyanFailureNoticeContent? {
        guard failure(document),
              let reason = document.failureReason,
              let confidence = document.failureReasonConfidence else {
            return nil
        }
        return JingyanFailureNoticeContent(
            reason: reason,
            confidence: confidence
        )
    }
}
