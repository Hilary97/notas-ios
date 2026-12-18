import SwiftUI
import UIKit
import NotasCore

/// The reading stage: a plain UIScrollView around one label so the
/// auto-scroll engine can write exact offsets, exactly like the web pane.
@MainActor
final class StageController {
    weak var scrollView: UIScrollView?
    weak var label: UILabel?
    var onTap: (() -> Void)?
    var onFingerDown: (() -> Void)?
    var onFingerUp: (() -> Void)?

    var offset: CGFloat { scrollView?.contentOffset.y ?? 0 }
    var maxScroll: CGFloat {
        guard let scrollView else { return 0 }
        return max(0, scrollView.contentSize.height - scrollView.bounds.height)
    }

    func setOffset(_ value: CGFloat) {
        scrollView?.contentOffset.y = value
    }
}

/// The stage scroll view. Event mode ignores the safe area so the black sheet
/// reaches the screen edges, but the lyric starts below the status bar and the
/// notch: the top margin follows the real safe-area inset instead of a fixed
/// constant, so the first lines are never covered on any device.
final class StageScroll: UIScrollView {
    /// Breathing room between the safe-area edge and the first lyric line.
    static let topBreathing: CGFloat = 28

    var topMargin: NSLayoutConstraint?

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let topMargin else { return }
        let wanted = max(Self.topBreathing, safeAreaInsets.top + Self.topBreathing)
        if topMargin.constant != wanted {
            topMargin.constant = wanted
        }
    }
}

struct StageScrollView: UIViewRepresentable {
    let text: String
    let fontSize: CGFloat
    let controller: StageController

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = StageScroll()
        scroll.backgroundColor = .black
        scroll.indicatorStyle = .white
        scroll.alwaysBounceVertical = true
        scroll.contentInsetAdjustmentBehavior = .never

        let label = UILabel()
        label.numberOfLines = 0
        label.textColor = .white
        label.backgroundColor = .clear
        label.translatesAutoresizingMaskIntoConstraints = false

        scroll.addSubview(label)
        let topMargin = label.topAnchor.constraint(
            equalTo: scroll.contentLayoutGuide.topAnchor,
            constant: StageScroll.topBreathing
        )
        scroll.topMargin = topMargin
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 18),
            label.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -18),
            topMargin,
            label.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -36),
            label.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -36),
        ])

        controller.scrollView = scroll
        controller.label = label

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
        tap.cancelsTouchesInView = false
        scroll.addGestureRecognizer(tap)
        tap.require(toFail: scroll.panGestureRecognizer)

        scroll.panGestureRecognizer.addTarget(context.coordinator, action: #selector(Coordinator.panChanged(_:)))

        context.coordinator.apply(text: text, fontSize: fontSize)
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        context.coordinator.apply(text: text, fontSize: fontSize)
    }

    @MainActor
    final class Coordinator: NSObject {
        let controller: StageController

        init(controller: StageController) {
            self.controller = controller
        }

        func apply(text: String, fontSize: CGFloat) {
            guard let label = controller.label else { return }
            if label.text != text { label.text = text }
            let font = UIFont.systemFont(ofSize: fontSize)
            if label.font != font { label.font = font }
            label.sizeToFit()
        }

        @objc func tapped() {
            controller.onTap?()
        }

        @objc func panChanged(_ gesture: UIPanGestureRecognizer) {
            switch gesture.state {
            case .began:
                controller.onFingerDown?()
            case .ended, .cancelled, .failed:
                controller.onFingerUp?()
            default:
                break
            }
        }
    }
}

/// A CADisplayLink that reports its frame timestamp in milliseconds, the same
/// clock the web `requestAnimationFrame` loop uses.
@MainActor
final class FrameTicker {
    private var link: CADisplayLink?
    private var target: Target?

    final class Target: NSObject {
        let handler: (Double) -> Void

        init(handler: @escaping (Double) -> Void) {
            self.handler = handler
        }

        @objc func tick(_ link: CADisplayLink) {
            handler(link.timestamp * 1000)
        }
    }

    func start(_ handler: @escaping (Double) -> Void) {
        stop()
        let target = Target(handler: handler)
        let link = CADisplayLink(target: target, selector: #selector(Target.tick(_:)))
        link.add(to: .main, forMode: .common)
        self.target = target
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        target = nil
    }
}

/// The engine boxed so per-frame mutations do not re-render the screen.
@MainActor
final class StageEngine {
    var engine: AutoScrollEngine

    init(speed: Double) {
        engine = AutoScrollEngine(speed: speed)
    }
}

/// Full-screen event mode: the lyric alone on pure black, auto-scrolling from
/// the moment the stage opens, with the floating panel on a tap.
struct EventModeView: View {
    @Environment(AppModel.self) private var model
    let song: Song

    @State private var controller = StageController()
    @State private var stage = StageEngine(speed: Prefs.defaults.scrollSpeed)
    @State private var ticker = FrameTicker()
    @State private var chromeVisible = false
    @State private var scrolling = false
    /// Entering the stage must land on the first line, so the top reset waits
    /// for a measurable layout instead of being lost before the label is laid
    /// out.
    @State private var pendingStartFromTop = false

    var body: some View {
        ZStack(alignment: .bottom) {
            StageScrollView(
                text: song.lyrics,
                fontSize: CGFloat(model.prefs.fontSize),
                controller: controller
            )
            .ignoresSafeArea()

            if chromeVisible {
                panel
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
            }
        }
        .background(Color.black)
        .onAppear { start() }
        .onDisappear { stop() }
    }

    private var panel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                FontControl(
                    value: model.prefs.fontSize,
                    minValue: minFontSize,
                    maxValue: maxFontSize,
                    onChange: { model.setFontSize($0) }
                )
                Button {
                    toggleScrolling()
                } label: {
                    Image(systemName: stage.engine.isScrolling ? "pause.fill" : "play.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 52, height: 48)
                }
                .accessibilityLabel(stage.engine.isScrolling ? "Pausar desplazamiento" : "Iniciar desplazamiento")

                HStack(spacing: 2) {
                    Button {
                        stage.engine.stepSpeed(-1)
                        model.setScrollSpeed(stage.engine.speed)
                    } label: {
                        Text("−").font(.system(size: 20, weight: .semibold)).frame(width: 46, height: 48)
                    }
                    .disabled(stage.engine.speed <= minScrollSpeed)
                    .accessibilityLabel("Desplazamiento más lento")

                    Text("\(Int(stage.engine.speed))")
                        .font(.system(size: 15, weight: .medium))
                        .frame(minWidth: 26)

                    Button {
                        stage.engine.stepSpeed(1)
                        model.setScrollSpeed(stage.engine.speed)
                    } label: {
                        Text("+").font(.system(size: 20, weight: .semibold)).frame(width: 46, height: 48)
                    }
                    .disabled(stage.engine.speed >= maxScrollSpeed)
                    .accessibilityLabel("Desplazamiento más rápido")
                }
            }.frame(maxWidth: .infinity)

            Button {
                stop()
                model.exitEventMode()
            } label: {
                Text("Salir")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .accessibilityLabel("Salir del modo evento")
        }
        .foregroundStyle(.white)
        .padding(12)
        .background(.ultraThinMaterial.opacity(0.9), in: RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous).stroke(.white.opacity(0.15)))
    }

    // MARK: Stage lifecycle

    private func start() {
        UIApplication.shared.isIdleTimerDisabled = true
        stage.engine = AutoScrollEngine(speed: model.prefs.scrollSpeed)
        controller.onTap = { chromeVisible.toggle() }
        controller.onFingerDown = {
            stage.engine.fingerDown()
            scrolling = stage.engine.isScrolling
        }
        controller.onFingerUp = {
            stage.engine.fingerUp()
            if stage.engine.isScrolling {
                // The finger moved the pane while the engine held still: restart
                // from the real offset, like the web effect re-running on resume.
                resync(running: true)
            }
            scrolling = stage.engine.isScrolling
        }
        // Entering event mode starts the reading on its own, from the very top
        // of the lyric: the pane may still sit where the last visit left it.
        pendingStartFromTop = true
        resync(running: true)

        ticker.start { now in
            let max = Double(controller.maxScroll)
            if abs(max - stage.engine.maxScroll) > 0.5 {
                resync(running: stage.engine.running || pendingStartFromTop)
            }
            if let write = stage.engine.frame(now: now) {
                controller.setOffset(CGFloat(write))
            }
            if stage.engine.isScrolling != scrolling {
                scrolling = stage.engine.isScrolling
            }
        }
    }

    private func stop() {
        ticker.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func resync(running: Bool) {
        let max = Double(controller.maxScroll)
        if pendingStartFromTop {
            // The top reset waits for a measurable layout: before the lyric has
            // height the pane cannot be positioned and the run would stop on
            // its first frame.
            guard max > 0 else {
                controller.setOffset(0)
                stage.engine = AutoScrollEngine(speed: stage.engine.speed, maxScroll: max, position: 0)
                if running { stage.engine.start(maxScroll: max, at: 0) }
                scrolling = stage.engine.isScrolling
                return
            }
            pendingStartFromTop = false
            stage.engine = AutoScrollEngine(speed: stage.engine.speed, maxScroll: max)
            controller.setOffset(CGFloat(stage.engine.startFromTop(maxScroll: max)))
            scrolling = stage.engine.isScrolling
            return
        }
        stage.engine = AutoScrollEngine(speed: stage.engine.speed, maxScroll: max, position: Double(controller.offset))
        if running {
            stage.engine.start(maxScroll: max, at: stage.engine.position)
        }
        scrolling = stage.engine.isScrolling
    }

    private func toggleScrolling() {
        if stage.engine.isScrolling {
            stage.engine.pause()
        } else if let write = stage.engine.resume(at: Double(controller.offset)) {
            controller.setOffset(CGFloat(write))
        }
        scrolling = stage.engine.isScrolling
    }
}
