import CoreGraphics
import Darwin

/// Brightness of the built-in display. There is no public API for it, so this looks up
/// the private DisplayServices framework at run time; nil if any of it is missing.
struct DisplayBrightness {
    private typealias CanChange = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private let canChange: CanChange
    private let get: Get
    private let set: Set

    init?() {
        guard let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let canChange = dlsym(library, "DisplayServicesCanChangeBrightness"),
              let get = dlsym(library, "DisplayServicesGetBrightness"),
              let set = dlsym(library, "DisplayServicesSetBrightness") else { return nil }
        self.canChange = unsafeBitCast(canChange, to: CanChange.self)
        self.get = unsafeBitCast(get, to: Get.self)
        self.set = unsafeBitCast(set, to: Set.self)
    }

    /// The built-in display, unless another one (such as a Studio Display) is adjustable
    /// too: then macOS has to choose which one the keys are for.
    static func target(among displays: [(id: CGDirectDisplayID, isBuiltIn: Bool, isAdjustable: Bool)]) -> CGDirectDisplayID? {
        let adjustable = displays.filter(\.isAdjustable)
        return adjustable.count == 1 && adjustable[0].isBuiltIn ? adjustable[0].id : nil
    }

    func target() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return nil }
        return Self.target(among: ids.prefix(Int(count)).map { ($0, CGDisplayIsBuiltin($0) != 0, canChange($0)) })
    }

    func value(of display: CGDirectDisplayID) -> Double? {
        var value: Float = -1
        return get(display, &value) == 0 && value >= 0 ? Double(value) : nil
    }

    /// Carries out one key press. Nil if the display refused.
    func perform(_ key: LevelKey, fine: Bool) -> LevelReading? {
        guard let display = target(), let current = value(of: display) else { return nil }
        let next = LevelStep.next(from: current, up: key == .brightnessUp, fine: fine)
        guard set(display, Float(next)) == 0 else { return nil }
        return LevelReading(kind: .brightness, value: next)
    }
}
