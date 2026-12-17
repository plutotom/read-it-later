import Foundation

public enum ArticleLibraryFilter: String, CaseIterable, Sendable {
    case queue = "Queue"
    case favorites = "Favorites"
    case archive = "Archive"
    case search = "Search"

    public func includes(_ article: Article) -> Bool {
        switch self {
        case .queue: !article.isArchived
        case .favorites: article.isFavorite
        case .archive: article.isArchived
        case .search: true
        }
    }
}

/// The first action on each edge is the full swipe.
public struct ArticleSwipeAction: Equatable, Sendable {
    public enum Kind: String, Sendable { case favorite, archive, delete }
    public enum Edge: String, Sendable { case leading, trailing }
    public enum Tint: String, Sendable { case blue, orange, gray }

    public let kind: Kind
    public let edge: Edge
    public let title: String
    public let systemImage: String
    public let accessibilityLabel: String
    public let tint: Tint?
    public let isDestructive: Bool

    public static func all(for article: Article) -> [ArticleSwipeAction] {
        [favorite(for: article), archive(for: article), delete]
    }

    public static func leading(for article: Article) -> [ArticleSwipeAction] {
        [favorite(for: article)]
    }

    public static func trailing(for article: Article) -> [ArticleSwipeAction] {
        [archive(for: article), delete]
    }

    public static func favorite(for article: Article) -> ArticleSwipeAction {
        ArticleSwipeAction(
            kind: .favorite,
            edge: .leading,
            title: article.isFavorite ? "Unstar" : "Favorite",
            systemImage: article.isFavorite ? "star.slash" : "star",
            accessibilityLabel: article.isFavorite ? "Remove from Favorites" : "Favorite",
            tint: .orange,
            isDestructive: false
        )
    }

    public static func archive(for article: Article) -> ArticleSwipeAction {
        ArticleSwipeAction(
            kind: .archive,
            edge: .trailing,
            title: article.isArchived ? "Queue" : "Archive",
            systemImage: article.isArchived ? "tray.fill" : "archivebox.fill",
            accessibilityLabel: article.isArchived ? "Back to Queue" : "Archive",
            tint: .gray,
            isDestructive: false
        )
    }

    public static let delete = ArticleSwipeAction(
        kind: .delete,
        edge: .trailing,
        title: "Delete",
        systemImage: "trash.fill",
        accessibilityLabel: "Delete article",
        tint: nil,
        isDestructive: true
    )
}
