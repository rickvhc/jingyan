import Foundation
import JingyanInstallerCore

struct JingyanTrashRequest: Equatable, Identifiable {
    let id = UUID()
    let documents: [JingyanDocument]
}
