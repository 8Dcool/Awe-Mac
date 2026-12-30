// SPDX-License-Identifier: GPL-3.0-only
// swiftc Packages/AweCore/Sources/AweCore/Media/{DYStreamPlan,VideoMemoryCache}.swift scripts/TestVideoMemoryCache.swift -o build/test-memory && build/test-memory
import Foundation

@main
enum TestVideoMemoryCache {
    static func main() {
        precondition(VideoMemoryCache.capacity == 512 * 1024 * 1024)
        let cache = VideoMemoryCache(capacity: 16, pageSize: 4)
        cache.write(Data([5,6,7,8]), key: "a", id: "a", at: 4)
        cache.write(Data([1,2,3]), key: "a", id: "a", at: 0)
        precondition(cache.read("a", at: 0, count: 8) == nil)
        cache.write(Data([3,4,5]), key: "a", id: "a", at: 2)
        precondition(cache.read("a", at: 1, count: 6) == Data([2,3,4,5,6,7]))
        cache.write(Data([9]), key: "a~720", id: "a", at: 0)
        precondition(cache.read("a", at: 0, count: 1) == Data([1]))
        precondition(cache.read("a~720", at: 0, count: 1) == Data([9]))
        cache.prioritize("a")
        cache.keepNearby(["b"])
        cache.write(Data([3]), key: "old", id: "old", at: 1000000000)
        cache.write(Data([4]), key: "b", id: "b", at: 8)
        precondition(cache.ranges("old").isEmpty && cache.usedBytes == 16)
        precondition(cache.read("a", at: 0, count: 8) != nil)
        cache.trim(to: 0)
        precondition(cache.usedBytes == 0 && cache.ranges("a").isEmpty)
        // 同一视频超过容量，淘汰中间一页后必须保留两侧的有效数据。
        cache.write(Data(0..<16), key: "a", id: "a", at: 0)
        precondition(cache.read("a", at: 0, count: 1) == Data([0]))
        cache.write(Data([16]), key: "a", id: "a", at: 16)
        precondition(cache.ranges("a") == [0..<4, 8..<17])
        precondition(cache.read("a", at: 3, count: 6) == nil)
        cache.trim(to: 4)
        precondition(cache.usedBytes == 4 && cache.read("a", at: 16, count: 1) == Data([16]))
        let concurrent = VideoMemoryCache(capacity: 4096, pageSize: 256)
        DispatchQueue.concurrentPerform(iterations: 1000) { i in
            let k = String(i % 8)
            concurrent.write(Data(repeating: UInt8(i % 8), count: 130), key: k, id: k, at: Int64(i))
            if let data = concurrent.read(k, at: Int64(i), count: 130) {
                precondition(data.allSatisfy { $0 == UInt8(i % 8) })
            }
            precondition(concurrent.usedBytes <= 4096)
        }
        print("VideoMemoryCache checks passed")
    }
}
