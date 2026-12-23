import AVFoundation
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

struct ImportResult: Sendable {
    var songs: [Song] = []
    var duplicates = 0
    var failed = 0
}

actor AudioImporter {
    let disk: LibraryDisk
    init(disk: LibraryDisk) { self.disk = disk }

    func collect(_ roots: [URL], excluding: Set<String>) async -> ImportResult {
        var seen = excluding
        var result = ImportResult()
        let fm = FileManager.default
        for root in roots {
            let access = root.startAccessingSecurityScopedResource()
            defer { if access { root.stopAccessingSecurityScopedResource() } }
            var directory: ObjCBool = false
            guard fm.fileExists(atPath: root.path, isDirectory: &directory) else {
                result.failed += 1
                continue
            }
            var urls = [root]
            if directory.boolValue {
                guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
                    result.failed += 1
                    continue
                }
                urls = enumerator.compactMap { value -> URL? in
                    guard let file = value as? URL,
                        Self.isAudio(file),
                        (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
                    return file
                }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            }
            for file in urls {
                do {
                    if let song = try await ingest(file, known: seen) {
                        seen.insert(song.id)
                        result.songs.append(song)
                        if directory.boolValue {
                            let lrc = file.deletingPathExtension().appendingPathExtension("lrc")
                            if (try? lrc.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey]).isSymbolicLink) == false {
                                try? disk.writeLyric(lrc, id: song.id)
                            }
                        }
                    } else { result.duplicates += 1 }
                } catch { result.failed += 1 }
            }
        }
        return result
    }

    private static func isAudio(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ["mp3","flac","m4a","wav","aac","aif","aiff","caf","alac"].contains(ext)
            || UTType(filenameExtension: ext)?.conforms(to: .audio) == true
    }

    private func ingest(_ file: URL, known: Set<String>) async throws -> Song? {
        let fm = FileManager.default
        let ext = file.pathExtension.lowercased()
        guard !ext.isEmpty, ext.allSatisfy({ $0.isLetter || $0.isNumber }),
              (try file.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink != true
        else { throw CocoaError(.fileReadUnsupportedScheme) }
        try fm.createDirectory(at: disk.root, withIntermediateDirectories: true)
        let temp = disk.root.appendingPathComponent("." + UUID().uuidString + "." + ext)
        defer { try? fm.removeItem(at: temp) }
        var copyError: Error?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &coordinationError) { url in
            do { try fm.copyItem(at: url, to: temp) } catch { copyError = error }
        }
        if let problem = coordinationError ?? copyError { throw problem }
        let handle = try FileHandle(forReadingFrom: temp)
        defer { try? handle.close() }
        var digest = SHA256()
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty { digest.update(data: chunk) }
        let id = digest.finalize().map { String(format: "%02x", $0) }.joined()
        if known.contains(id) { return nil }

        let audio = try AVAudioPlayer(contentsOf: temp)
        let length = audio.duration
        guard length.isFinite && length > 0 && length < 1e9 else { throw CocoaError(.fileReadCorruptFile) }
        let asset = AVURLAsset(url: temp)
        let meta = (try? await asset.load(.commonMetadata)) ?? []
        func value(_ key: AVMetadataKey, or fallback: String) async -> String {
            guard let item = meta.first(where: { $0.commonKey == key }),
                  let text = try? await item.load(.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { return fallback }
            return text
        }
        let song = await Song(id: id, name: value(.commonKeyTitle, or: file.deletingPathExtension().lastPathComponent),
            singer: value(.commonKeyArtist, or: "未知歌手"), albumName: value(.commonKeyAlbumName, or: ""),
            durationMs: Int(length * 1000), ext: ext)
        if let cover = meta.first(where: { $0.commonKey == .commonKeyArtwork }),
            let data = try? await cover.load(.dataValue) { saveCover(data, to: disk.artwork(id)) }
        if let text = try? await asset.load(.lyrics), !Lyrics.parse(text).isEmpty {
            try? text.write(to: disk.lyric(id), atomically:true, encoding:.utf8)
        }
        let target = disk.url(song)
        if !fm.fileExists(atPath: target.path) { try fm.moveItem(at: temp, to: target) }
        return song
    }

    private func saveCover(_ data: Data, to url: URL) {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 768, kCGImageSourceCreateThumbnailWithTransform: true]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
}
