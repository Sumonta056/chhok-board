import Foundation

public enum PreviewImage: Equatable, Sendable {
    case attachment(Attachment), web(URL), missing(String)

    public init(source: String, attachments: [Attachment]) {
        if let file = attachments.first(where: { $0.link == source }) {
            self = .attachment(file)
        } else if let url = URL(string: source), url.scheme?.lowercased() == "https", url.host()?.isEmpty == false {
            self = .web(url)
        } else {
            self = .missing(source)
        }
    }
}
