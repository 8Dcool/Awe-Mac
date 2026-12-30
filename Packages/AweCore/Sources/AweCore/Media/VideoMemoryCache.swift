// SPDX-License-Identifier: GPL-3.0-only
#if targetEnvironment(macCatalyst) || os(macOS)
import Foundation

/// 视频和清晰度共同确定 key。同一个锁保护页表和有效区间，不回调播放器或条目锁。
final class VideoMemoryCache: @unchecked Sendable {
    static let shared = VideoMemoryCache()
    static let capacity = 512 * 1024 * 1024
    private struct Address: Hashable {
        let key: String
        let index: Int64
    }
    private final class Page {
        let id: String
        var bytes: Data
        var stamp: UInt64 = 0
        init(id: String, size: Int) { self.id = id; bytes = Data(count: size) }
    }

    private let lock = NSLock()
    private let pageSize: Int
    private let limit: Int
    private var pages: [Address: Page] = [:]
    private var spans: [String: [Range<Int64>]] = [:]
    private var stamp: UInt64 = 0
    private var current: String?
    private var neighbors: Set<String> = []
    private let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global(qos: .utility))

    init(capacity: Int = VideoMemoryCache.capacity, pageSize: Int = 256 * 1024) {
        precondition(pageSize > 0 && capacity >= pageSize)
        self.pageSize = pageSize
        limit = capacity / pageSize
        pressure.setEventHandler { [weak self] in
            guard let self else { return }
            let target = self.pressure.data.contains(.critical) ? 32 : 128
            self.trim(to: target * 1024 * 1024)
        }
        pressure.resume()
    }
    deinit { pressure.cancel() }

    var usedBytes: Int { lock.withLock { pages.count * pageSize } }
    func prioritize(_ id: String?) { lock.withLock { current = id } }
    func keepNearby(_ ids: Set<String>) { lock.withLock { neighbors = ids } }
    func ranges(_ key: String) -> [Range<Int64>] { lock.withLock { spans[key] ?? [] } }

    func write(_ data: Data, key: String, id: String, at offset: Int64) {
        guard offset >= 0, offset <= Int64.max - Int64(data.count) else { return }
        lock.lock(); defer { lock.unlock() }
        var done = 0
        while done < data.count {
            let pos = offset + Int64(done)
            let address = Address(key: key, index: pos / Int64(pageSize))
            let start = Int(pos % Int64(pageSize))
            let n = min(pageSize - start, data.count - done)
            let page: Page
            if let cached = pages[address] {
                page = cached
            } else {
                // 分批淘汰，长视频也只保留实际访问过的页，不按文件大小分配。
                if pages.count >= limit { evict(to: limit - max(1, limit / 64)) }
                page = Page(id: id, size: pageSize)
                pages[address] = page
            }
            stamp &+= 1
            page.stamp = stamp
            let i = data.startIndex + done
            page.bytes.replaceSubrange(start..<(start+n), with: data[i..<(i+n)])
            spans[key] = DYStreamPlan.insert(pos..<(pos + Int64(n)), into: spans[key] ?? [])
            done += n
        }
    }

    func read(_ key: String, at offset: Int64, count: Int) -> Data? {
        lock.lock(); defer { lock.unlock() }
        guard count > 0, offset >= 0,
              DYStreamPlan.contiguous(from: offset, in: spans[key] ?? []) >= Int64(count) else { return nil }
        var result = Data(capacity: count)
        while result.count < count {
            let pos = offset + Int64(result.count)
            let start = Int(pos % Int64(pageSize))
            let n = min(pageSize - start, count - result.count)
            guard let page = pages[Address(key: key, index: pos / Int64(pageSize))] else { return nil }
            stamp &+= 1
            page.stamp = stamp
            result.append(page.bytes[start..<(start+n)])
        }
        return result
    }

    func trim(to bytes: Int) {
        lock.withLock { evict(to: max(0, bytes / pageSize)) }
    }

    private func evict(to target: Int) {
        guard pages.count > target else { return }
        if target == 0 { pages.removeAll(); spans.removeAll(); return }
        func priority(_ page: Page) -> Int {
            (page.id == current || neighbors.contains(page.id)) ? 1 : 0
        }
        let victims = pages.sorted {
            (priority($0.value), $0.value.stamp) < (priority($1.value), $1.value.stamp)
        }.prefix(pages.count - target)
        for (address, _) in victims {
            pages[address] = nil
            let lo = address.index * Int64(pageSize)
            let hi = lo + min(Int64(pageSize), Int64.max - lo)
            var kept: [Range<Int64>] = []
            for r in spans[address.key] ?? [] {
                if r.lowerBound < lo { kept.append(r.lowerBound..<min(lo, r.upperBound)) }
                if r.upperBound > hi { kept.append(max(hi, r.lowerBound)..<r.upperBound) }
            }
            spans[address.key] = kept.isEmpty ? nil : kept
        }
    }
}
#endif
