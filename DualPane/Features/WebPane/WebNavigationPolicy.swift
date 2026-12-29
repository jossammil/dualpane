import Foundation
import WebKit

/// Decides what a web pane does with a link, and what a failed load means.
enum WebNavigationPolicy {
    enum Decision: Equatable {
        case load
        /// Hand it to another app, such as Mail or Phone.
        case openOutside
        case ignore
    }

    private static let webSchemes: Set = ["http", "https", "about", "data", "blob"]
    private static let contactSchemes: Set = ["mailto", "tel", "sms", "facetime", "facetime-audio"]

    static func decide(for url: URL?, isUserTap: Bool) -> Decision {
        guard let scheme = url?.scheme?.lowercased() else { return .ignore }
        if webSchemes.contains(scheme) { return .load }
        if contactSchemes.contains(scheme) { return .openOutside }
        // Pages can redirect to their own app without being asked. Only follow a real tap.
        return isUserTap && scheme != "file" ? .openOutside : .ignore
    }

    static func isWebAddress(_ url: URL?) -> Bool {
        ["http", "https"].contains(url?.scheme?.lowercased() ?? "")
    }

    /// The failure to show, or nil if the page on screen is still fine.
    static func failure(for error: Error) -> WebLoadFailure? {
        let error = error as NSError
        guard error.domain == NSURLErrorDomain else {
            // WebKit reports a page that became a download or was handed to another app as an
            // "interrupted" load (102) or as handled elsewhere (204).
            return error.domain == "WebKitErrorDomain" && [102, 204].contains(error.code) ? nil : .unavailable
        }
        switch URLError.Code(rawValue: error.code) {
        case .cancelled:
            return nil
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return .offline
        case .badURL, .unsupportedURL:
            return .invalidAddress
        case .secureConnectionFailed, .serverCertificateHasBadDate,
             .serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
             .serverCertificateNotYetValid, .clientCertificateRejected:
            return .secureConnectionFailed
        default:
            return .unavailable
        }
    }
}

enum WebLoadFailure: Equatable {
    case offline
    case invalidAddress
    case secureConnectionFailed
    case stoppedResponding
    case unavailable

    var title: String {
        switch self {
        case .offline: "You’re Offline"
        case .invalidAddress: "Invalid Address"
        case .secureConnectionFailed: "Secure Connection Failed"
        case .stoppedResponding: "Page Keeps Stopping"
        case .unavailable: "Page Could Not Load"
        }
    }

    var message: String {
        switch self {
        case .offline:
            "Check your internet connection, then try again."
        case .invalidAddress:
            "Enter a complete website address or a search phrase."
        case .secureConnectionFailed:
            "The website’s secure connection could not be verified. Try Safari or contact the site owner."
        case .stoppedResponding:
            "The page used too much memory or crashed several times in a row."
        case .unavailable:
            "The site may be unavailable or incompatible with the in-app browser."
        }
    }

    var systemImage: String {
        self == .offline ? "wifi.slash" : "exclamationmark.triangle"
    }
}
