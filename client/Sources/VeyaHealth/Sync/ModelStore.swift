import Foundation
import SwiftData

/// Opens the SwiftData store, and never lets a store that can't be opened stop the app from launching.
///
/// Model changes so far are ones SwiftData migrates by itself (a new model, a new property with a default). If an
/// update ever brings one it can't (a renamed or retyped property), opening fails: the store is then moved aside to
/// Application Support/Recovered/<date>/ (kept, not deleted) and a fresh one is made. Everything the account has on
/// the server comes back with the next pull (`wasReset` makes SyncEngine pull from the start; a record missing here
/// is never deleted on the server for that). Only changes that hadn't gone up yet stay behind in the moved-aside
/// store. If even a fresh store can't be made (the iPhone is out of space), the app runs from memory for this launch.
///
/// The plan for a change SwiftData can't migrate: freeze today's models as `SchemaV1: VersionedSchema` (a copy of
/// each @Model as it shipped), add `SchemaV2` with the change, and a `SchemaMigrationPlan` with a custom
/// `MigrationStage` between them, passed here as `migrationPlan`. It has to be done when that change is made (not
/// before): a plan that lists a version the installed store doesn't match won't open it.
@MainActor
enum ModelStore {
    /// The store couldn't be opened at this launch and was started again.
    private(set) static var wasReset = false
    private static var opened: ModelContainer?

    /// The app's container for these models, made once.
    static func container(for types: [any PersistentModel.Type]) -> ModelContainer {
        if let opened { return opened }
        let schema = Schema(types)
        let configuration = ModelConfiguration(schema: schema)
        let container: ModelContainer
        do {
            container = try ModelContainer(for: schema, configurations: configuration)
        } catch {
            Log.sync.fault("The store couldn't be opened (\((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)): starting it again")
            Diagnostics.report(area: "store", phase: "open", status: (error as NSError).code, requestID: nil)
            moveAside(configuration.url)
            wasReset = true
            if let fresh = try? ModelContainer(for: schema, configurations: configuration) {
                container = fresh
            } else {
                // Out of space or worse: this launch runs from memory, and the server fills it.
                container = try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
            }
        }
        opened = container
        return container
    }

    /// Moves the store's files (the database and its -shm and -wal) to Recovered/<date>/.
    private static func moveAside(_ url: URL) {
        let folder = URL.applicationSupportDirectory.appending(path: "Recovered/\(Int(Date.now.timeIntervalSince1970))")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for suffix in ["", "-shm", "-wal"] {
            let file = URL(filePath: url.path() + suffix)
            guard FileManager.default.fileExists(atPath: file.path()) else { continue }
            try? FileManager.default.moveItem(at: file, to: folder.appending(path: file.lastPathComponent))
        }
    }
}
