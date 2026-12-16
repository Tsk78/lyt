import AppKit
import os

/// The one private call this app makes: macOS draws the lock screen at absolute level 300, and only a window moved into
/// a SkyLight space above that (we use 400) shows over it. Ordinary window levels never do. Loaded at run time, so a macOS
/// without these functions just means no lock-screen card, never a crash. Checked on macOS 27 (2026-12-16).
@MainActor
enum SkyLight {
    private typealias FMain = @convention(c) () -> Int32
    private typealias FCreate = @convention(c) (Int32, Int32, Int32) -> UInt64
    private typealias FLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias FShow = @convention(c) (Int32, CFArray) -> Int32
    private typealias FAdd = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32

    private static let log = Logger(subsystem: "io.github.tsk78.lyt", category: "lock")
    private static var space: UInt64?

    private struct Calls { let main: FMain, create: FCreate, level: FLevel, show: FShow, add: FAdd }
    private static let calls: Calls? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let m = dlsym(h, "SLSMainConnectionID"), let c = dlsym(h, "SLSSpaceCreate"),
              let l = dlsym(h, "SLSSpaceSetAbsoluteLevel"), let s = dlsym(h, "SLSShowSpaces"),
              let a = dlsym(h, "SLSSpaceAddWindowsAndRemoveFromSpaces") else { return nil }
        return Calls(main: unsafeBitCast(m, to: FMain.self), create: unsafeBitCast(c, to: FCreate.self),
                     level: unsafeBitCast(l, to: FLevel.self), show: unsafeBitCast(s, to: FShow.self),
                     add: unsafeBitCast(a, to: FAdd.self))
    }()

    static var available: Bool { calls != nil }

    /// Moves `window` above the lock screen. (The calls' results aren't meaningful on macOS 27, so they aren't checked.)
    static func raiseAboveLockScreen(_ window: NSWindow) {
        guard let c = calls else { log.notice("lock screen: SkyLight calls not found"); return }
        let cid = c.main()
        let s = space ?? {
            let new = c.create(cid, 1, 0)
            _ = c.level(cid, new, 400)
            _ = c.show(cid, [NSNumber(value: new)] as CFArray)
            return new
        }()
        space = s
        _ = c.add(cid, s, [NSNumber(value: window.windowNumber)] as CFArray, 7)
        log.notice("lock screen: card raised")
    }
}
