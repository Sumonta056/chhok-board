import AppKit
import ImageIO
import UniformTypeIdentifiers

extension BoardModel {
    public func attach(_ data: Data, named name: String, to key: TaskKey) async -> Attachment? {
        await store([Source(label: name) { (name, data) }], to: key).first
    }

    public func attach(filesAt urls: [URL], to key: TaskKey) async -> [Attachment] {
        let disk = disk
        return await store(urls.map { url in
            Source(label: url.lastPathComponent) { try await disk.readSource(url) }
        }, to: key)
    }

    public func paste(_ content: PastedContent, to key: TaskKey) async -> [Attachment] {
        switch content {
        case .files(let urls): await attach(filesAt: urls, to: key)
        case .image(let data):
            await store([Source(label: "screenshot.png") { ("screenshot.png", try await PastedContent.png(from: data)) }], to: key)
        }
    }

    public func removeAttachment(_ name: String, from key: TaskKey) async {
        guard attachmentsInRemoval[key, default: []].insert(name).inserted else { return }
        await run(onAttachment: true) {
            await self.moveToTrash(name, of: key)
            self.attachmentsInRemoval[key]?.remove(name)
        }
    }

    private func moveToTrash(_ name: String, of key: TaskKey) async {
        do {
            let removed = RemovedAttachment(name: name, trashed: try await disk.trashAttachment(name, of: key))
            saveCount += 1
            await reload()
            show("Attachment moved to the Trash", about: key) { [weak self] in await self?.undo(removed) }
        } catch {
            await reload()
            show("“\(name)” could not be moved to the Trash. \(error.localizedDescription)", about: key)
        }
    }

    private func undo(_ removed: RemovedAttachment) async {
        guard !removed.isUsed else { return }
        removed.isUsed = true
        await run(onAttachment: true) {
            do {
                try await self.disk.restoreAttachment(removed.trashed)
                self.saveCount += 1
                await self.reload()
            } catch {
                let isInTrash = await self.disk.isInTrash(removed.trashed)
                await self.reload()
                let place = isInTrash ? "It is in the Trash." : "It is not in the Trash."
                self.show(
                    "“\(removed.name)” could not be restored. \(place) \(error.localizedDescription)", about: removed.trashed.key
                )
            }
        }
    }

    private func store(_ sources: [Source], to key: TaskKey) async -> [Attachment] {
        guard !sources.isEmpty else { return [] }
        var saved: [Attachment] = []
        await run(onAttachment: true) {
            var failed: [(label: String, reason: String)] = []
            for source in sources {
                do {
                    let file = try await source.load()
                    saved.append(try await self.disk.attach(file.data, named: file.name, to: key))
                    self.saveCount += 1
                } catch {
                    failed.append((source.label, error.localizedDescription))
                }
            }
            await self.reload()
            if let text = Self.message(about: failed) { self.show(text, about: key) }
        }
        return saved
    }

    private static func message(about failed: [(label: String, reason: String)]) -> String? {
        guard let first = failed.first else { return nil }
        guard failed.count > 1 else { return "“\(first.label)” was not attached. \(first.reason)" }
        let names = failed.prefix(5).map { "“\($0.label)”" }.joined(separator: ", ")
        let others = failed.count > 5 ? " and \(failed.count - 5) more" : ""
        return "\(failed.count) files were not attached: \(names)\(others). Check that each one is a file that you can open."
    }
}

private struct Source: Sendable {
    let label: String
    let load: @Sendable () async throws -> (name: String, data: Data)
}

@MainActor
private final class RemovedAttachment {
    let name: String
    let trashed: TrashedTask
    var isUsed = false

    init(name: String, trashed: TrashedTask) {
        self.name = name
        self.trashed = trashed
    }
}

public enum PastedContent: Equatable, Sendable {
    case files([URL]), image(Data)

    public init?(_ pasteboard: NSPasteboard) {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !urls.isEmpty {
            self = .files(urls.map { ($0 as NSURL).filePathURL ?? $0 })
        } else if let type = Self.imageType(on: pasteboard), let data = pasteboard.data(forType: type) {
            self = .image(data)
        } else {
            return nil
        }
    }

    public static func hasFiles(on pasteboard: NSPasteboard) -> Bool {
        pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    public static func hasImage(on pasteboard: NSPasteboard) -> Bool {
        imageType(on: pasteboard) != nil
    }

    private static func imageType(on pasteboard: NSPasteboard) -> NSPasteboard.PasteboardType? {
        pasteboard.availableType(from: [.png, .tiff])
            ?? pasteboard.types?.first { UTType($0.rawValue)?.conforms(to: .image) == true }
    }

    @concurrent
    fileprivate static func png(from data: Data) async throws -> Data {
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           CGImageSourceGetType(source) as String? == UTType.png.identifier, CGImageSourceGetCount(source) > 0 {
            return data
        }
        let images = NSBitmapImageRep.imageReps(with: data).compactMap { $0 as? NSBitmapImageRep }
        guard let image = images.max(by: { $0.pixelsWide < $1.pixelsWide }),
              let png = image.representation(using: .png, properties: [:]) else { throw AttachmentError.brokenImage }
        return png
    }
}

public enum AttachmentOpening: Sendable {
    case image, app, finder
}

extension Attachment {
    public var opening: AttachmentOpening {
        var file = url
        file.removeAllCachedResourceValues()
        if let facts = try? file.resourceValues(forKeys: [.isAliasFileKey, .isRegularFileKey]),
           facts.isAliasFile == true || facts.isRegularFile == false { return .finder }
        let ending = url.pathExtension.lowercased()
        guard !Self.unsafeEndings.contains(ending), let type = UTType(filenameExtension: ending), !type.isDynamic,
              !Self.unsafeTypes.contains(where: type.conforms) else { return .finder }
        if type.conforms(to: .image), Self.readableImages.contains(type.identifier) { return .image }
        return NSWorkspace.shared.urlForApplication(toOpen: type) == nil ? .finder : .app
    }

    private static let unsafeEndings: Set = [
        "terminal", "workflow", "action", "mobileconfig", "shortcut", "prefpane", "saver", "webloc", "inetloc", "fileloc",
        "configprofile", "provisionprofile", "wflow", "term", "jnlp", "mobileprovision", "p12", "pfx", "cer", "crt",
        "webbookmark", "safariextz", "crx", "internetconnect", "networkconnect",
    ]

    private static let unsafeTypes = [UTType.executable, .script, .application, .diskImage, .internetLocation]
        + ["com.apple.installer-package-archive", "public.stored-url", "public.x509-certificate", "com.apple.keychain"]
        .compactMap { UTType($0) }

    private static let readableImages = Set(CGImageSourceCopyTypeIdentifiers() as? [String] ?? [])
}
