import Foundation

enum URLInputResolution: Equatable {
    case url(URL)
    case invalid
}

enum URLNormalizer {
    private static let searchBase = "https://www.google.com/search"

    static func resolve(_ rawValue: String) -> URLInputResolution {
        let input = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return .invalid }

        if input.contains("://") {
            guard
                let components = URLComponents(string: input),
                let scheme = components.scheme?.lowercased(),
                ["http", "https"].contains(scheme),
                let host = components.host,
                !host.isEmpty,
                let url = components.url
            else { return .invalid }
            return .url(url)
        }

        if looksLikeDomain(input), let url = URL(string: "https://\(input)") {
            return .url(url)
        }

        var components = URLComponents(string: searchBase)
        components?.queryItems = [URLQueryItem(name: "q", value: input)]
        guard let url = components?.url else { return .invalid }
        return .url(url)
    }

    private static func looksLikeDomain(_ input: String) -> Bool {
        guard
            !input.contains(where: { $0.isWhitespace }),
            let components = URLComponents(string: "https://\(input)"),
            let host = components.host,
            host.contains(".")
        else {
            return false
        }

        let labels = host.split(separator: ".")
        guard labels.count >= 2 else { return false }

        return labels.allSatisfy { label in
            !label.isEmpty && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
        }
    }
}
