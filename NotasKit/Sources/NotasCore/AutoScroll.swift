import Foundation

/// Pure, deterministic model of the web reader's event-mode auto-scroll
/// (`src/components/Reader.tsx`). No UIKit or SwiftUI dependency: the owner
/// drives it with injected frame timestamps and writes the returned integer
/// offsets into the real scroll view.
///
/// The float accumulator lives here, exactly like the web loop. Browsers
/// report `scrollTop` truncated to whole pixels, so reading it back every
/// frame and writing `0.6 + 0.6` would be floored to 0 on each write and slow
/// speeds would never move at all; the fraction has to live in the engine.
public struct AutoScrollEngine: Sendable {
    /// The browser pauses animation frames in a hidden tab and iOS suspends a
    /// backgrounded app; a capped gap keeps the return from spending the whole
    /// suspension on one jump ahead (web `MAX_FRAME_MS`).
    public static let maxFrameGap: Double = 100

    /// Pixels per second the reading advances. Clamped to the web panel range
    /// (`10...120`) by `Prefs.clampScrollSpeed`.
    public private(set) var speed: Double

    /// Float accumulator: the authoritative reading position. Never re-read
    /// from a truncating pixel getter while a run is under way; only re-armed
    /// from the real scroll offset when a run starts or is played again.
    public private(set) var position: Double

    /// Scrollable distance (`scrollHeight - clientHeight`, never negative).
    public private(set) var maxScroll: Double

    /// The play state: stays true while a resting finger only holds the motion.
    public private(set) var running: Bool

    /// True while a finger rests on the glass and holds an active run; it
    /// releases when the finger lifts, also after a cancelled pointer that
    /// never produced a lift event.
    public private(set) var touchPaused: Bool

    /// Timestamp of the previous frame, or nil until the first frame of a run
    /// sets the clock: a first frame never moves, like the web loop.
    private var last: Double?

    public init(
        speed: Double = Prefs.defaults.scrollSpeed,
        maxScroll: Double = 0,
        position: Double = 0
    ) {
        self.speed = Prefs.clampScrollSpeed(speed)
        self.maxScroll = max(maxScroll, 0)
        self.position = position
        running = false
        touchPaused = false
    }

    /// True when the reading is actually advancing (running and not held).
    public var isScrolling: Bool { running && !touchPaused }

    // MARK: Speed

    /// Sets the speed clamped to `10...120`, rounded to whole pixels per
    /// second, exactly like the web `clampScrollSpeed`. A mid-run change
    /// re-arms the clock (the web effect restarts on a `scrollSpeed` change)
    /// but keeps the float accumulator intact.
    public mutating func setSpeed(_ value: Double) {
        speed = Prefs.clampScrollSpeed(value)
        if running { last = nil }
    }

    /// Moves the speed by `steps` taps of the panel stepper (±5 px/s each),
    /// clamped to the same range.
    public mutating func stepSpeed(_ steps: Int) {
        setSpeed(speed + Double(steps) * scrollSpeedStep)
    }

    // MARK: Run lifecycle

    /// Entering event mode starts the reading on its own, from wherever the
    /// pane currently sits, without pressing play.
    public mutating func start(maxScroll newMaxScroll: Double, at offset: Double) {
        maxScroll = max(newMaxScroll, 0)
        position = offset
        last = nil
        touchPaused = false
        running = true
    }

    /// Entering event mode always starts the reading from the very top of the
    /// lyric, even when the pane still sits at an old offset from a previous
    /// visit, so the first lines are readable before the scroll moves. Returns
    /// the offset to write into the scroll view (0), the same way `resume`
    /// returns a restart offset.
    @discardableResult
    public mutating func startFromTop(maxScroll newMaxScroll: Double) -> Int {
        start(maxScroll: newMaxScroll, at: 0)
        return 0
    }

    /// The play button while running: pause in place, keeping the position.
    public mutating func pause() {
        running = false
        touchPaused = false
    }

    /// The play button while stopped: resume from the real scroll offset. When
    /// pressed on the last line the reading starts over from the top, which
    /// needs the offset written back, so this returns it; otherwise nil.
    @discardableResult
    public mutating func resume(at offset: Double) -> Int? {
        if maxScroll > 0 && offset >= maxScroll - 1 {
            position = 0
            last = nil
            touchPaused = false
            running = true
            return 0
        }
        position = offset
        last = nil
        touchPaused = false
        running = true
        return nil
    }

    /// The play button: pause/resume toggle. Returns the offset to write into
    /// the scroll view (a restart from the top writes 0), nil when nothing
    /// must be written.
    @discardableResult
    public mutating func toggle(at offset: Double) -> Int? {
        if running {
            pause()
            return nil
        }
        return resume(at: offset)
    }

    // MARK: Touch

    /// A finger rests on the glass: hold an active run without losing position.
    /// A tap while stopped does not arm anything.
    public mutating func fingerDown() {
        if running { touchPaused = true }
    }

    /// The finger lifts: resume, but only if the touch had paused a running
    /// reading. The first frame after a resume only sets the clock.
    public mutating func fingerUp() {
        if touchPaused {
            touchPaused = false
            last = nil
        }
    }

    // MARK: Frames

    /// One animation frame at the injected timestamp in milliseconds
    /// (`performance.now()` on the web, `CACurrentMediaTime() * 1000` under
    /// CADisplayLink). Returns the integer-truncating scroll offset to write,
    /// or nil when nothing moved. Reaching the last line stops the engine
    /// (`running` goes false) instead of running forever.
    @discardableResult
    public mutating func frame(now: Double) -> Int? {
        guard running, !touchPaused else { return nil }
        guard let previous = last else {
            last = now
            return nil
        }
        let elapsed = min(max(now - previous, 0), Self.maxFrameGap)
        position = min(maxScroll, position + (speed * elapsed) / 1000)
        last = now
        let offset = Int(position)
        if position >= maxScroll {
            running = false
            touchPaused = false
        }
        return offset
    }
}
