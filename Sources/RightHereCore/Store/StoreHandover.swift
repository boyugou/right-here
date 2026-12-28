import Foundation

/// What the Finder extension of the store edition leaves for its app, in the folder that the two share: the items that were selected, and what to do with them. The
/// link that opens the app has only the number, so a page on the web that knows the link can neither name a file nor start anything.
public struct StoreHandover: Codable, Equatable, Sendable {
    public enum Purpose: Codable, Equatable, Sendable {
        case window, ask
        /// Open the items in the app with this id, once the person let the edition open the folder they are in.
        case open(String)
    }

    public let id: UUID
    public let purpose: Purpose
    public let items: [URL]

    public init(_ purpose: Purpose, _ items: [URL], id: UUID = UUID()) {
        self.id = id
        self.purpose = purpose
        self.items = items
    }
}
