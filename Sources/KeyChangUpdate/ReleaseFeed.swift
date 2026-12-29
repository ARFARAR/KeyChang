import Foundation

/// All the networking of KeyChang (I8): the question which release is the latest, and the download of its image.
public enum ReleaseFeed {
    /// The whole of one request, an image over a slow line included.
    private static let resourceTimeout: TimeInterval = 10 * 60
    /// The only thing a request says about its sender (I8).
    private static let userAgent = "KeyChang"
    /// Said in place of the default, which lists the owner's languages.
    private static let neutralLanguage = "en"
    private static let ok = 200

    /// Keeps and sends nothing between requests: no cookies, no cache, no credentials.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCredentialStorage = nil
        configuration.httpAdditionalHeaders = ["User-Agent": userAgent, "Accept-Language": neutralLanguage]
        configuration.timeoutIntervalForResource = resourceTimeout
        return URLSession(configuration: configuration)
    }()

    /// The latest release as the feed at `url` names it.
    public static func latest(from url: URL) async throws -> Release {
        try Release(feed: await answer(from: url))
    }

    /// The image at `url`, saved as `file`. It passes through memory, a few megabytes: a download task that
    /// fails leaves an empty file in the owner's temporary folder and does not say where.
    static func download(_ url: URL, to file: URL) async throws {
        try await answer(from: url).write(to: file)
    }

    private static func answer(from url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        // A file, as the tests use, answers without a status.
        if let status = (response as? HTTPURLResponse)?.statusCode, status != ok { throw UpdateError.httpStatus(status) }
        return data
    }
}
