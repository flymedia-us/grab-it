import Foundation

public enum PublicAccess {
    /// Legacy session references decode for history, but are never opened or imported.
    public static func require(_ reference: AuthReference) throws {
        guard reference == .none else { throw AppFailure.unsupported("This app downloads public media only. Inspect the public link again without a session.") }
    }
}
