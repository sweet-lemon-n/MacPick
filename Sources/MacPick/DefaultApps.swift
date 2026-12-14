import Foundation
import CoreServices

enum DefaultApps {
    /// macOS shows a confirmation sheet for each type, so the in-app action
    /// intentionally asks only for the common ZIP type. Other formats can be
    /// changed from Finder's Get Info when needed.
    static let zipType = "public.zip-archive"

    @discardableResult
    static func setZipAsDefault() -> OSStatus {
        guard let bundleID = Bundle.main.bundleIdentifier else { return OSStatus(paramErr) }
        return LSSetDefaultRoleHandlerForContentType(
            zipType as CFString,
            LSRolesMask.all,
            bundleID as CFString
        )
    }
}
