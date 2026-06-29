import Foundation
import Combine

/// User configuration persisted in UserDefaults. Observable so the UI can bind to it.
final class Settings: ObservableObject {
    static let shared = Settings()
    private let d = UserDefaults.standard

    @Published var destination: String {
        didSet { d.set(destination, forKey: "destination") }
    }
    /// true = move (delete from camera after copying). false = copy only.
    @Published var deleteAfterCopy: Bool {
        didSet { d.set(deleteAfterCopy, forKey: "deleteAfterCopy") }
    }
    @Published var includePhotos: Bool {
        didSet { d.set(includePhotos, forKey: "includePhotos") }
    }
    @Published var organizeByDate: Bool {
        didSet { d.set(organizeByDate, forKey: "organizeByDate") }
    }

    private init() {
        let home = NSHomeDirectory()
        destination = d.string(forKey: "destination") ?? (home + "/Movies/Osmo")
        deleteAfterCopy = d.bool(forKey: "deleteAfterCopy")                  // default false
        includePhotos = d.object(forKey: "includePhotos") as? Bool ?? true
        organizeByDate = d.object(forKey: "organizeByDate") as? Bool ?? true
    }
}
