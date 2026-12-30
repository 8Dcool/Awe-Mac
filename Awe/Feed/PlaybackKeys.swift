// SPDX-License-Identifier: GPL-3.0-only
#if targetEnvironment(macCatalyst)
import AweCore
import SwiftUI

struct PlaybackKeys: ViewModifier {
    let model: FeedModel
    let enabled: Bool
    let openComments: (() -> Void)?
    @Environment(\.scenePhase) private var phase
    @FocusState private var focused: Bool
    @State private var hold: Task<Void, Never>?
    @State private var pendingToggle: KeyEquivalent?
    @State private var heldKey: KeyEquivalent?
    @State private var boosted: PlayerPool?

    func body(content: Content) -> some View {
        content
            .focusable()
            .focusEffectDisabled()
            .focused($focused)
            .onKeyPress(keys: ["w", "s", "a", "d", "x", "h", .leftArrow, .rightArrow], phases: .all, action: handle)
            .onChange(of: enabled && phase == .active, initial: true) { _, active in
                // 输入框已经接管焦点时，不要再清空整个播放页的焦点。
                if active { focused = true } else { reset() }
            }
            .onChange(of: focused) { _, active in if !active { reset() } }
            .onChange(of: model.current?.id) { reset() }
            .onChange(of: ObjectIdentifier(model)) { reset() }
            .onDisappear { reset() }
    }

    private func handle(_ press: KeyPress) -> KeyPress.Result {
        guard enabled else { return .ignored }
        let key = press.key
        let modified = !press.modifiers.intersection([.command, .control, .option, .shift]).isEmpty
        // 松开后再改变窗口或键盘焦点，忽略系统长按连发。
        if key == "h" || key == "x" {
            guard !modified else { pendingToggle = nil; return .ignored }
            if press.phase == .down { pendingToggle = key }
            if press.phase == .up, pendingToggle == key {
                pendingToggle = nil
                if key == "h" { MacFullScreen.toggle() } else { openComments?() }
            }
            return .handled
        }
        if press.phase == .up {
            if key == heldKey {
                let tap = boosted == nil
                reset()
                if tap { skip(5) }
            }
            return .handled
        }
        guard !modified else { return .ignored }
        guard press.phase == .down else { return .handled }
        if key == "w" || key == "s" {
            reset()
            model.onStep?(key == "w" ? -1 : 1)
        } else if key == "a" || key == .leftArrow {
            reset()
            skip(-5)
        } else if heldKey == nil, let id = videoID, model.pool.boost == nil {
            heldKey = key
            // 松开才确认短按，长按期间不额外跳过五秒。
            hold = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, videoID == id, model.pool.boost == nil else { return }
                boosted = model.pool
                model.pool.boost = 2
                if model.pool.clock.isPaused { model.pool.resume() }
            }
        }
        return .handled
    }

    private var videoID: String? {
        guard let post = model.current, !post.isGallery, post.live == nil,
              model.pool.currentID == post.id else { return nil }
        return post.id
    }

    private func skip(_ delta: Double) {
        let clock = model.pool.clock
        guard videoID != nil, clock.duration > 0, clock.duration.isFinite, clock.time.isFinite else { return }
        model.pool.scrub(to: min(max(clock.time + delta, 0), clock.duration), final: true)
    }

    private func reset() {
        pendingToggle = nil
        hold?.cancel()
        hold = nil
        heldKey = nil
        if boosted?.boost == 2 { boosted?.boost = nil }
        boosted = nil
    }
}
#endif
