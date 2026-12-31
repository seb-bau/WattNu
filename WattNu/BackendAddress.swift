import Foundation

struct BackendAddress {
    let url: URL

    init?(_ input: String, lowercaseHost: Bool = false) {
        let server = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !server.isEmpty,
              server.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              !server.contains("\\") else {
            return nil
        }

        let destination: Substring
        if let separator = server.range(of: "://") {
            let scheme = server[..<separator.lowerBound].lowercased()
            guard scheme == "http" || scheme == "https" else { return nil }
            destination = server[separator.upperBound...]
        } else {
            destination = server[...]
        }

        let authority = destination.prefix { $0 != "/" }
        guard !authority.isEmpty, !authority.hasSuffix(":"),
              var components = URLComponents(string: "https://\(destination)"),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              components.port.map({ (1...65535).contains($0) }) ?? true else {
            return nil
        }

        if lowercaseHost {
            components.host = host.lowercased()
        }
        guard let url = components.url else { return nil }
        self.url = url
    }
}
