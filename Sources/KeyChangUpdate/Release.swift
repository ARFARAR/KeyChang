import Foundation

/// A published version and the disk image it comes in.
public struct Release: Equatable, Sendable {
    public let version: AppVersion
    public let image: URL

    public init(version: AppVersion, image: URL) {
        self.version = version
        self.image = image
    }

    /// GitHub's answer to `releases/latest`: the tag is the version, the first disk image among the assets is the app.
    public init(feed: Data) throws {
        let answer = try JSONDecoder().decode(Answer.self, from: feed)
        guard let version = AppVersion(answer.tag) else { throw UpdateError.noVersionInFeed }
        guard let image = answer.assets.first(where: { $0.name.hasSuffix(Self.imageSuffix) }) else { throw UpdateError.noImageInFeed }
        self.init(version: version, image: image.url)
    }

    /// `make dist` packs the app into a disk image (D8).
    private static let imageSuffix = ".dmg"

    /// The parts of GitHub's answer that are used, by its own names.
    private struct Answer: Decodable {
        let tag: String
        let assets: [Asset]

        enum CodingKeys: String, CodingKey {
            case tag = "tag_name"
            case assets
        }
    }

    private struct Asset: Decodable {
        let name: String
        let url: URL

        enum CodingKeys: String, CodingKey {
            case name
            case url = "browser_download_url"
        }
    }
}
