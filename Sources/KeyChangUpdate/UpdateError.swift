import Foundation

/// Why there is no update, a case per refusal. No case names a file: a path can hold the owner's name.
public enum UpdateError: Error, Equatable {
    /// The feed's release is named by no version.
    case noVersionInFeed
    /// The feed's release carries no disk image.
    case noImageInFeed
    /// The server answered something other than 200.
    case httpStatus(Int)
    /// The app's folder cannot be written: run from the image, or from where macOS runs a downloaded app.
    case folderNotWritable
    /// `hdiutil`'s exit codes.
    case imageNotMounted(Int32)
    case imageNotDetached(Int32)
    /// The image's top holds no app, several, or a link in place of one.
    case notOneApp
    /// The app is not whole or not signed as this one is: the Security framework's answer.
    case notOurs(OSStatus)
    /// The app's Info.plist names no version, or no system it needs.
    case noVersionInApp
    case noMinimumSystemInApp
    case notNewer
    case needsNewerSystem
    /// The running app's own requirement cannot be read.
    case noOwnRequirement(OSStatus)
}
