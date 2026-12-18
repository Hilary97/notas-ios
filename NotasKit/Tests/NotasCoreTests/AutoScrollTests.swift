import XCTest
@testable import NotasCore

/// Parity with the web event-mode auto-scroll tests in `App.test.tsx`.
/// Timestamps are milliseconds, exactly like `performance.now()` on the web.
final class AutoScrollTests: XCTestCase {
    /// The web lyric pane in these tests: `scrollHeight 1000, clientHeight 400`
    /// → 600 px of scrollable distance, 3 px per 100 ms frame at 30 px/s.
    private let maxScroll = 600.0

    /// A stand-in for the browser's truncating `scrollTop`: each write floors
    /// the value and reads report the floored pixels back.
    private struct TruncatingScrollStore {
        private(set) var pixels = 0

        mutating func write(_ offset: Int) {
            pixels = offset
        }
    }

    /// Drives a fresh engine through event-mode entry and the given frames,
    /// writing every returned offset into a truncating store.
    private func startedEngine(frames: [(Double)] = []) -> (AutoScrollEngine, TruncatingScrollStore) {
        var engine = AutoScrollEngine()
        engine.start(maxScroll: maxScroll, at: 0)
        var store = TruncatingScrollStore()
        for now in frames {
            if let offset = engine.frame(now: now) {
                store.write(offset)
            }
        }
        return (engine, store)
    }

    // MARK: Entering event mode

    func testStartsScrollingAsSoonAsEventModeOpensWithoutPressingPlay() {
        var engine = AutoScrollEngine()
        engine.start(maxScroll: maxScroll, at: 0)
        XCTAssertTrue(engine.running)
        XCTAssertFalse(engine.touchPaused)

        // The first frame only sets the clock, then 30 px/s default advances
        // 3 px per 100 ms frame: 30 px after a full second, no play press.
        XCTAssertNil(engine.frame(now: 0))
        var lastOffset: Int?
        for time in stride(from: 100.0, through: 1000.0, by: 100) {
            lastOffset = engine.frame(now: time)
        }
        XCTAssertEqual(lastOffset, 30)
        XCTAssertEqual(engine.position, 30, accuracy: 0.000001)
    }

    func testEnteringEventModeStartsFromTheTopEvenWhenThePaneStillSitsLower() {
        // The stage was opened before and the pane kept its old offset: the
        // reading must still begin at the very top so the first lines are read.
        var engine = AutoScrollEngine(maxScroll: maxScroll)
        engine.start(maxScroll: maxScroll, at: 320)
        XCTAssertEqual(engine.position, 320, accuracy: 0.000001)

        XCTAssertEqual(engine.startFromTop(maxScroll: maxScroll), 0)
        XCTAssertEqual(engine.position, 0, accuracy: 0.000001)
        XCTAssertTrue(engine.running)
        XCTAssertFalse(engine.touchPaused)
        XCTAssertNil(engine.frame(now: 0))
        XCTAssertEqual(engine.frame(now: 100), 3)
    }

    func testFrameAlwaysWritesTheWholePixelValue() {
        var engine = AutoScrollEngine(maxScroll: maxScroll)
        engine.start(maxScroll: maxScroll, at: 0)
        engine.setSpeed(120)
        // 120 px/s * 16 ms = 1.92 px: the write truncates like a browser.
        _ = engine.frame(now: 0)
        let offset = engine.frame(now: 16)
        XCTAssertEqual(offset, 1)
        XCTAssertEqual(engine.position, 1.92, accuracy: 0.000001)
    }

    // MARK: Touch hold and resume

    func testHoldsTheReadingWhileAFingerIsOnTheGlassAndResumesWhereItStopped() {
        let frames = (0...1000).map { Double($0) }
        var (engine, store) = startedEngine(frames: frames)
        XCTAssertEqual(store.pixels, 30)

        // A finger rests on the glass: the loop holds without losing position.
        engine.fingerDown()
        XCTAssertTrue(engine.touchPaused)
        XCTAssertTrue(engine.running)
        for time in stride(from: 1100.0, through: 2000.0, by: 100) {
            XCTAssertNil(engine.frame(now: time))
        }
        XCTAssertEqual(engine.position, 30, accuracy: 0.000001)
        XCTAssertEqual(store.pixels, 30)

        // Lifting the finger resumes where the reading stopped; the first
        // frame after a resume only sets the clock.
        engine.fingerUp()
        XCTAssertFalse(engine.touchPaused)
        XCTAssertNil(engine.frame(now: 2100))
        for time in stride(from: 2200.0, through: 2600.0, by: 100) {
            if let offset = engine.frame(now: time) {
                store.write(offset)
            }
        }
        XCTAssertEqual(store.pixels, 45)
    }

    func testFingerUpDoesNotStartAReadingThatWasNeverRunning() {
        var engine = AutoScrollEngine(maxScroll: maxScroll)
        engine.fingerDown()
        XCTAssertFalse(engine.touchPaused)
        engine.fingerUp()
        XCTAssertFalse(engine.running)
        XCTAssertNil(engine.frame(now: 100))
    }

    // MARK: Cancelled pointer

    func testStaysPausedAfterACancelledPointerUntilTheFingerLifts() {
        var (engine, store) = startedEngine(frames: [0, 100, 200, 300, 400, 500])
        XCTAssertEqual(store.pixels, 15)

        // The system takes the touch for native panning and cancels the
        // pointer while the finger is still down: nothing to release here, the
        // hold simply persists.
        engine.fingerDown()
        XCTAssertNil(engine.frame(now: 600))
        XCTAssertNil(engine.frame(now: 700))
        XCTAssertEqual(engine.position, 15, accuracy: 0.000001)

        // The finger finally lifts: the touch ending resumes the reading.
        engine.fingerUp()
        XCTAssertNil(engine.frame(now: 800))
        XCTAssertEqual(engine.frame(now: 900), 18)
        XCTAssertTrue(engine.running)
    }

    // MARK: Last line and restart

    func testStopsAtTheLastLineAndStartsOverWhenPlayedAgain() {
        var (engine, store) = startedEngine(frames: [0, 100, 200, 300, 400, 500])
        XCTAssertEqual(store.pixels, 15)

        // Pause first, as the web test does: the play press re-arms from the
        // real scroll offset, so the last line has to be in place before it.
        engine.pause()
        XCTAssertFalse(engine.running)
        XCTAssertNil(engine.frame(now: 600))
        XCTAssertEqual(store.pixels, 15)

        // The reading was moved to 595 while paused (5 px short of the end).
        // Play arms the loop from there: two 100 ms frames land on the end.
        XCTAssertEqual(engine.resume(at: 595), nil)
        XCTAssertTrue(engine.running)
        XCTAssertNil(engine.frame(now: 0), "the frame after playing again sets the clock")
        XCTAssertEqual(engine.frame(now: 100), 598)
        XCTAssertEqual(engine.frame(now: 200), 600)
        XCTAssertFalse(engine.running, "the last line ends the run")

        // The final write landed exactly on the end.
        XCTAssertEqual(store.pixels, 15, "frames after the stop write nothing")
        store.write(600)

        // Pressing play on the last line starts the reading over from the top.
        XCTAssertEqual(engine.toggle(at: 600), 0)
        XCTAssertTrue(engine.running)
        XCTAssertEqual(engine.position, 0, accuracy: 0.000001)
    }

    func testPlayNearButNotOnTheLastLineResumesFromThere() {
        var engine = AutoScrollEngine(maxScroll: maxScroll)
        // One full pixel past the restart slack keeps the position.
        XCTAssertEqual(engine.resume(at: maxScroll - 2), nil)
        XCTAssertTrue(engine.running)
        XCTAssertEqual(engine.position, maxScroll - 2, accuracy: 0.000001)
    }

    // MARK: Toggle

    func testTogglePausesAndResumesInPlace() {
        var (engine, store) = startedEngine(frames: [0, 100, 200, 300, 400, 500])
        XCTAssertEqual(store.pixels, 15)

        XCTAssertEqual(engine.toggle(at: 15), nil)
        XCTAssertFalse(engine.running)
        XCTAssertNil(engine.frame(now: 600))
        XCTAssertEqual(store.pixels, 15)

        // Resuming away from the last line writes nothing and keeps the place.
        XCTAssertEqual(engine.toggle(at: 15), nil)
        XCTAssertTrue(engine.running)
        XCTAssertNil(engine.frame(now: 700))
        XCTAssertEqual(engine.frame(now: 800), 18)
    }

    func testToggleDuringATouchHoldReleasesTheHoldToo() {
        var (engine, _) = startedEngine(frames: [0, 100, 200, 300, 400, 500])
        engine.fingerDown()
        XCTAssertTrue(engine.touchPaused)
        XCTAssertEqual(engine.toggle(at: 15), nil)
        XCTAssertFalse(engine.touchPaused)
        XCTAssertFalse(engine.running)
    }

    // MARK: Speed stepper

    func testSpeedDefaultsToTheWebValueAndClampsToThePanelRange() {
        XCTAssertEqual(AutoScrollEngine().speed, 30)
        var engine = AutoScrollEngine(maxScroll: maxScroll)
        engine.setSpeed(200)
        XCTAssertEqual(engine.speed, 120)
        engine.setSpeed(3)
        XCTAssertEqual(engine.speed, 10)
        engine.setSpeed(.infinity)
        XCTAssertEqual(engine.speed, 30, "a non-finite speed falls back to the default, like the web clamp")
        engine.setSpeed(.nan)
        XCTAssertEqual(engine.speed, 30, "a non-finite speed falls back to the default")
        engine.setSpeed(33.5)
        XCTAssertEqual(engine.speed, 34, "fractional speeds round like the web clamp")
    }

    func testSpeedStepperMovesInFivePixelTapsWithinTheClampedRange() {
        var engine = AutoScrollEngine()
        // Ten slower taps floor out at the minimum.
        for _ in 0..<10 { engine.stepSpeed(-1) }
        XCTAssertEqual(engine.speed, 10)
        // Thirty faster taps clamp at the maximum.
        for _ in 0..<30 { engine.stepSpeed(1) }
        XCTAssertEqual(engine.speed, 120)
        // Two taps from the default reach 40, as the web test records.
        var fresh = AutoScrollEngine()
        fresh.stepSpeed(1)
        fresh.stepSpeed(1)
        XCTAssertEqual(fresh.speed, 40)
    }

    func testChangingSpeedMidRunKeepsThePositionAndReArmsTheClock() {
        var (engine, store) = startedEngine(frames: [0, 100, 200, 300, 400, 500])
        XCTAssertEqual(store.pixels, 15)
        engine.setSpeed(60)
        XCTAssertEqual(engine.position, 15, accuracy: 0.000001)
        XCTAssertNil(engine.frame(now: 600), "the frame after a speed change sets the clock")
        if let offset = engine.frame(now: 700) {
            store.write(offset)
        }
        XCTAssertEqual(store.pixels, 21)
    }

    // MARK: Frame gap cap

    func testHoldsItsPlaceWhenFramesResumeAfterALongGap() {
        var (engine, store) = startedEngine(frames: (0...1000).map { Double($0) })
        XCTAssertEqual(store.pixels, 30)

        // The app slept for half a minute: the frame that resumes must not
        // spend the whole suspension on one jump ahead.
        if let offset = engine.frame(now: 31000) {
            store.write(offset)
        }
        XCTAssertEqual(store.pixels, 33)
        XCTAssertTrue(engine.running)
    }

    func testFramesNeverMoveBackwardsForAClockThatJumpsBack() {
        var (engine, _) = startedEngine(frames: [0, 100, 200])
        XCTAssertEqual(engine.position, 6, accuracy: 0.000001)
        XCTAssertEqual(engine.frame(now: 150), 6)
        XCTAssertEqual(engine.position, 6, accuracy: 0.000001)
    }

    // MARK: Truncating store

    func testKeepsMovingAtSlowSpeedsWhenTheStoreTruncatesEachWrite() {
        var engine = AutoScrollEngine()
        engine.start(maxScroll: maxScroll, at: 0)
        var store = TruncatingScrollStore()

        // 30 px/s over one second in 25 ms frames: 0.75 px per frame, under a
        // pixel. The store floors every write and reports the floored value
        // back; the engine's float accumulator is what carries the fraction.
        XCTAssertNil(engine.frame(now: 0))
        for time in stride(from: 25.0, through: 1000.0, by: 25) {
            if let offset = engine.frame(now: time) {
                store.write(offset)
            }
        }

        XCTAssertEqual(store.pixels, 30)
        XCTAssertEqual(engine.position, 30.0, accuracy: 0.000001)
        XCTAssertTrue(engine.running)
    }

    func testSlowSpeedNeverStallsWhenEachFrameIsUnderOnePixel() {
        var engine = AutoScrollEngine()
        engine.start(maxScroll: maxScroll, at: 0)
        engine.setSpeed(10)
        var store = TruncatingScrollStore()
        // 10 px/s in 16 ms frames: 0.16 px per frame for six seconds. The
        // 376th frame (6016 ms) is included because 0.16 is not exactly
        // representable and 375 accumulated frames land a hair below 60.
        XCTAssertNil(engine.frame(now: 0))
        for step in 1...376 {
            if let offset = engine.frame(now: Double(step) * 16) {
                store.write(offset)
            }
        }
        XCTAssertEqual(store.pixels, 60)
    }

    // MARK: Degenerate layout

    func testContentThatFitsStopsOnTheFirstFrame() {
        var engine = AutoScrollEngine(maxScroll: 0)
        engine.start(maxScroll: 0, at: 0)
        XCTAssertTrue(engine.running)
        XCTAssertNil(engine.frame(now: 0))
        XCTAssertEqual(engine.frame(now: 100), 0)
        XCTAssertFalse(engine.running, "with nothing to scroll the run ends immediately")
    }
}
