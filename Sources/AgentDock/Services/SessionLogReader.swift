import Foundation

// Append-only replay preserves a turn's start even when it is far outside a large log's tail.
// Compare the previous file boundary as well as inode/size so replacements and truncation reset state.
enum SessionLogReader {
    private struct Entry {
        var inode: UInt64
        var offset: UInt64 = 0
        var anchor = Data()
        var pending = Data()
        var preview = ChatLogPreview()
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var entries: [String: Entry] = [:]

    static func read(_ file: URL, vendor: AgentVendor) -> ChatLogPreview {
        lock.lock()
        defer { lock.unlock() }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            let inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
            let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            var entry = entries[file.path] ?? Entry(inode: inode)
            var reset = entry.inode != inode || size < entry.offset
            if !reset, entry.offset > 0 {
                try handle.seek(toOffset: entry.offset - UInt64(entry.anchor.count))
                reset = try handle.read(upToCount: entry.anchor.count) != entry.anchor
            }
            if reset { entry = Entry(inode: inode) }
            try handle.seek(toOffset: entry.offset)
            while entry.offset < size {
                let count = Int(min(65_536, size - entry.offset))
                guard let block = try handle.read(upToCount: count), !block.isEmpty else { break }
                entry.offset += UInt64(block.count)
                entry.pending.append(block)
                var start = entry.pending.startIndex
                while let end = entry.pending[start...].firstIndex(of: 10) {
                    entry.preview.consume([Data(entry.pending[start..<end])], vendor: vendor)
                    start = entry.pending.index(after: end)
                }
                entry.pending.removeSubrange(entry.pending.startIndex..<start)
            }
            if !entry.pending.isEmpty, (try? JSONSerialization.jsonObject(with: entry.pending)) != nil {
                entry.preview.consume([entry.pending], vendor: vendor)
                entry.pending.removeAll(keepingCapacity: true)
            }
            let anchorSize = Int(min(64, entry.offset))
            try handle.seek(toOffset: entry.offset - UInt64(anchorSize))
            entry.anchor = try handle.read(upToCount: anchorSize) ?? Data()
            if entries.count >= 512, entries[file.path] == nil { entries.removeAll() }
            entries[file.path] = entry
            return entry.preview
        } catch {
            entries.removeValue(forKey: file.path)
            return ChatLogPreview()
        }
    }
}
