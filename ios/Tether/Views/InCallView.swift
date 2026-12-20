import Perception
import SwiftUI
@_spi(TetherApp) import TetherCore
import UIKit

/// Full-screen call UI matching the iPhone's own call screen: status above caller name at the top,
/// two rows of three 80 pt glass circles at the bottom (with End in the centre of row 2). Actions
/// go through CallKit immediately so system state stays in sync and never waits for an animation.
struct InCallView: View {
    @Environment(\.appModel) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if DEBUG
    @State private var keypad = ProcessInfo.processInfo.arguments.contains("-TetherDemoKeypad")
    #else
    @State private var keypad = false
    #endif
    @State private var typed = ""
    @State private var dragOffset: CGFloat = 0
    @State private var endDismissTask: Task<Void, Never>?

    private static let endRed = Color(red: 0xE0 / 255.0, green: 0x14 / 255.0, blue: 0x14 / 255.0)
    private static let acceptGreen = Color(red: 0x28 / 255.0, green: 0xCD / 255.0, blue: 0x41 / 255.0)
    private static let bgTop = Color(red: 0x64 / 255.0, green: 0x6E / 255.0, blue: 0x6C / 255.0)
    private static let bgMid = Color(red: 0x55 / 255.0, green: 0x5B / 255.0, blue: 0x63 / 255.0)
    private static let bgBottom = Color(red: 0x47 / 255.0, green: 0x49 / 255.0, blue: 0x4E / 255.0)

    var body: some View { WithPerceptionTracking { bodyContent } }

    @ViewBuilder private var bodyContent: some View {
        if let call = model.callScreen {
            GeometryReader { geo in
                let metrics = CallLayoutMetrics(size: geo.size, safeTop: geo.safeAreaInsets.top)
                let other = secondaryCall(for: call)
                ZStack {
                    background(call, size: geo.size)
                    VStack(spacing: 0) {
                        header(call, secondary: other, metrics: metrics)
                            .padding(.top, metrics.headerTop)
                            .padding(.horizontal, 24)

                        Spacer(minLength: 8)

                        if call.state == "ringing" {
                            incomingControls(call, metrics: metrics)
                                .padding(.bottom, metrics.bottomPadding)
                        } else if keypad {
                            keypadLayout(call, metrics: metrics)
                                .padding(.bottom, metrics.bottomPadding)
                                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
                        } else {
                            controlsGrid(call, hasSecondary: other != nil, metrics: metrics)
                                .padding(.bottom, metrics.bottomPadding)
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
                .offset(y: dragOffset)
                .gesture(
                    DragGesture(minimumDistance: 24)
                        .onChanged { value in
                            guard !keypad, call.state != "ended",
                                  value.translation.height > 0,
                                  value.translation.height > abs(value.translation.width) else { return }
                            dragOffset = reduceMotion ? 0 : value.translation.height * 0.45
                        }
                        .onEnded { value in
                            if !keypad, call.state != "ended",
                               value.translation.height > 80 || value.predictedEndTranslation.height > 140 {
                                dragOffset = 0
                                hideCallScreen()
                            } else {
                                withAnimation(Motion.adaptive(Motion.snappy, reduceMotion: reduceMotion)) {
                                    dragOffset = 0
                                }
                            }
                        }
                )
            }
            .ignoresSafeArea()
            .foregroundStyle(.white)
            .preferredColorScheme(.dark)
            .animation(Motion.adaptive(Motion.snappy, reduceMotion: reduceMotion), value: keypad)
            .onChangeCompat(of: call.uuid) { _ in
                keypad = false
                typed = ""
                dragOffset = 0
            }
            .onDisappear {
                endDismissTask?.cancel()
                endDismissTask = nil
            }
        }
    }

    // MARK: - Background

    private func background(_ call: CallScreen, size: CGSize) -> some View {
        ZStack {
            if let img = photo(call) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .blur(radius: 36, opaque: true)
                LinearGradient(
                    colors: [.black.opacity(0.32), .black.opacity(0.55)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                LinearGradient(
                    colors: [Self.bgTop, Self.bgMid, Self.bgBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func photo(_ call: CallScreen) -> UIImage? {
        guard let b64 = model.photo(for: call.number), let data = Data(base64Encoded: b64) else { return nil }
        return UIImage(data: data)
    }

    // MARK: - Header

    private func header(_ call: CallScreen, secondary: CallInfo?, metrics: CallLayoutMetrics) -> some View {
        VStack(spacing: 2) {
            CallStatusText(call: call, phoneLabel: model.phoneLabel(for: call.number))
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityIdentifier("incall.status")

            if keypad && !typed.isEmpty {
                Text(typed)
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .multilineTextAlignment(.center)
                    .environment(\.layoutDirection, .leftToRight)
            } else if let other = secondary {
                Text(call.name ?? model.formatted(call.number))
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .multilineTextAlignment(.center)
                HStack(spacing: 6) {
                    Text(model.name(for: other.num) ?? other.name ?? model.formatted(other.num))
                        .font(.system(size: 20, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text("·")
                        .font(.system(size: 17, weight: .semibold))
                    Text(secondaryStatus(other))
                        .font(.system(size: 17, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(.white.opacity(0.65))
                .padding(.top, 2)
            } else {
                Text(call.name ?? model.formatted(call.number))
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .multilineTextAlignment(.center)
            }

            if CallAudioNotice.forCall(state: call.state, helper: model.status?.helper) == .needsWifi {
                // The Android phone's audio helper is down and cannot start without Wi-Fi: the call has no audio at all.
                Label("No call audio: turn on Wi-Fi on the Android phone for a moment.", systemImage: "speaker.slash.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.yellow)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                    .accessibilityIdentifier("incall.noAudio")
            }
            if let w = model.micWarning, call.state != "ended" {
                // The other side cannot hear this iPhone (#14): say it where the call is, not only in the Link tab.
                Label(Microphone.text(w), systemImage: "mic.slash.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.yellow)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Controls

    private func controlsGrid(_ call: CallScreen, hasSecondary: Bool, metrics: CallLayoutMetrics) -> some View {
        let enabled = call.state != "ended"
        let holdEnabled = enabled && (call.state == "active" || call.state == "holding")
        let endDisabled = call.state == "ended" && call.endTone == nil

        return GlassGroup(spacing: metrics.rowSpacing) {
            VStack(spacing: metrics.rowSpacing) {
                // Row 1: Speaker / Audio, Hold (or Swap), Mute
                HStack(spacing: 0) {
                    Group {
                        if call.routes.contains(where: { !$0.kind.isBuiltIn }) {
                            AudioRouteMenu(call: call, diameter: metrics.circleDiameter) {
                                model.calls.selectRoute($0)
                            }
                            .accessibilityIdentifier("incall.speaker")
                        } else {
                            RoundControl(
                                icon: "speaker.wave.3.fill",
                                label: "Speaker",
                                on: call.speaker,
                                diameter: metrics.circleDiameter
                            ) {
                                model.calls.setSpeaker(!call.speaker)
                            }
                            .accessibilityIdentifier("incall.speaker")
                        }
                    }
                    .frame(width: metrics.colPitch)
                    .disabled(!enabled)

                    Group {
                        if hasSecondary {
                            RoundControl(
                                icon: "arrow.left.arrow.right",
                                label: "Swap",
                                on: false,
                                diameter: metrics.circleDiameter
                            ) {
                                model.calls.setHeld(call.uuid, !call.held)
                            }
                            .accessibilityIdentifier("incall.swap")
                        } else {
                            RoundControl(
                                icon: "pause.fill",
                                label: "Hold",
                                on: call.held,
                                diameter: metrics.circleDiameter
                            ) {
                                model.calls.setHeld(call.uuid, !call.held)
                            }
                            .accessibilityIdentifier("incall.hold")
                        }
                    }
                    .frame(width: metrics.colPitch)
                    .disabled(!holdEnabled)

                    RoundControl(
                        icon: "mic.slash.fill",
                        label: "Mute",
                        on: call.muted,
                        diameter: metrics.circleDiameter
                    ) {
                        model.calls.setMuted(call.uuid, !call.muted)
                    }
                    .frame(width: metrics.colPitch)
                    .disabled(!enabled)
                    .accessibilityIdentifier("incall.mute")
                }

                // Row 2: More, End, Keypad
                HStack(spacing: 0) {
                    moreMenu(call, diameter: metrics.circleDiameter)
                        .frame(width: metrics.colPitch)
                        .disabled(!enabled)

                    CallButton(
                        color: Self.endRed,
                        icon: "phone.down.fill",
                        label: "End",
                        diameter: metrics.circleDiameter
                    ) {
                        endCall(call)
                    }
                    .frame(width: metrics.colPitch)
                    .disabled(endDisabled)
                    .accessibilityIdentifier("incall.end")

                    RoundControl(
                        icon: "circle.grid.3x3.fill",
                        label: "Keypad",
                        on: false,
                        diameter: metrics.circleDiameter
                    ) {
                        keypad = true
                    }
                    .frame(width: metrics.colPitch)
                    .disabled(!enabled)
                    .accessibilityIdentifier("incall.keypad")
                }
            }
        }
    }

    private func moreMenu(_ call: CallScreen, diameter: CGFloat) -> some View {
        MoreControlMenu(
            diameter: diameter,
            simName: model.simName(call.sub),
            onHide: { hideCallScreen() },
            onContacts: {
                hideCallScreen()
                Router.shared.tab = .contacts
            },
            onMessage: {
                hideCallScreen()
                Router.shared.tab = .messages
                if let t = model.thread(for: call.number) {
                    Router.shared.openThread = t
                } else {
                    Router.shared.compose(to: call.number)
                }
            }
        )
        .accessibilityIdentifier("incall.more")
    }

    private func incomingControls(_ call: CallScreen, metrics: CallLayoutMetrics) -> some View {
        GlassGroup(spacing: 24) {
            HStack(spacing: 0) {
                CallButton(
                    color: Self.endRed,
                    icon: "phone.down.fill",
                    label: "Decline",
                    diameter: metrics.circleDiameter
                ) {
                    model.calls.end(call.uuid)
                }
                .frame(width: metrics.colPitch)
                .accessibilityIdentifier("incall.decline")

                Color.clear
                    .frame(width: metrics.colPitch, height: metrics.cellHeight)

                CallButton(
                    color: Self.acceptGreen,
                    icon: "phone.fill",
                    label: "Accept",
                    diameter: metrics.circleDiameter
                ) {
                    model.calls.answer(call.uuid)
                }
                .frame(width: metrics.colPitch)
                .accessibilityIdentifier("incall.accept")
            }
        }
    }

    private func keypadLayout(_ call: CallScreen, metrics: CallLayoutMetrics) -> some View {
        let endDisabled = call.state == "ended" && call.endTone == nil

        return VStack(spacing: metrics.keypadBottomGap) {
            KeypadPad(
                typed: $typed,
                diameter: metrics.keypadDiameter,
                colPitch: metrics.colPitch,
                rowSpacing: metrics.keypadRowSpacing
            ) { d in
                model.calls.dtmf(call.uuid, d)
            }

            HStack(spacing: 0) {
                Color.clear
                    .frame(width: metrics.colPitch, height: metrics.cellHeight)

                CallButton(
                    color: Self.endRed,
                    icon: "phone.down.fill",
                    label: "End",
                    diameter: metrics.circleDiameter
                ) {
                    endCall(call)
                }
                .frame(width: metrics.colPitch)
                .disabled(endDisabled)
                .accessibilityIdentifier("incall.end")

                VStack(spacing: CallLayoutMetrics.labelGap) {
                    Button {
                        keypad = false
                    } label: {
                        Text("Hide")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: metrics.circleDiameter, height: metrics.circleDiameter)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Hide"))
                    .accessibilityIdentifier("incall.keypad.hide")

                    Color.clear
                        .frame(height: CallLayoutMetrics.labelHeight)
                }
                .frame(width: metrics.colPitch)
            }
        }
    }

    // MARK: - Actions & helpers

    private func hideCallScreen() {
        model.showCallScreen = false
        model.callScreenDismissed = true
    }

    /// Ends the call immediately (never waits for an animation), then shows "Call ended" for ~1 s
    /// when no second call takes over and no busy/failure tone was already showing.
    private func endCall(_ call: CallScreen) {
        let alreadyEnded = call.state == "ended"
        var endedSnapshot = call
        endedSnapshot.state = "ended"
        endedSnapshot.endTone = nil
        model.calls.end(call.uuid)
        guard !alreadyEnded, model.callScreen == nil else { return }
        model.notice = nil
        model.callScreen = endedSnapshot
        model.showCallScreen = true
        endDismissTask?.cancel()
        endDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            if model.callScreen?.uuid == endedSnapshot.uuid && model.callScreen?.state == "ended" {
                model.callScreen = nil
                model.showCallScreen = false
            }
        }
    }

    private func secondaryCall(for current: CallScreen) -> CallInfo? {
        let currentCid = model.calls.cid(for: current.uuid)
        let others = model.activeCalls.values.filter { c in
            !c.isEnded && !c.isElsewhere && (
                currentCid != nil
                    ? c.cid != currentCid
                    : PhoneNumber.matchKey(c.num) != PhoneNumber.matchKey(current.number)
            )
        }
        return others.sorted { $0.cid < $1.cid }.first
    }

    private func secondaryStatus(_ c: CallInfo) -> String {
        switch c.state {
        case "holding": return String(localized: "On hold")
        case "ringing": return String(localized: "Incoming call")
        case "dialing", "connecting": return String(localized: "Calling…")
        default: return String(localized: "On hold")
        }
    }
}

/// Measured layout metrics from Apple's call screen (402 × 874 pt), adapted for compact screens (667 pt).
private struct CallLayoutMetrics {
    static let labelGap: CGFloat = 5
    static let labelHeight: CGFloat = 20

    let circleDiameter: CGFloat
    let rowDistance: CGFloat
    let colPitch: CGFloat
    let bottomPadding: CGFloat
    let rowSpacing: CGFloat
    let headerTop: CGFloat
    let keypadDiameter: CGFloat
    let keypadRowSpacing: CGFloat
    let keypadBottomGap: CGFloat

    var cellHeight: CGFloat { circleDiameter + Self.labelGap + Self.labelHeight }

    init(size: CGSize, safeTop: CGFloat) {
        let compact = size.height <= 700
        circleDiameter = compact ? 72 : 80
        rowDistance = compact ? 112 : 128
        colPitch = min(size.width * 0.30, 140)
        let cellH = circleDiameter + Self.labelGap + Self.labelHeight
        let lowerRowCenterFromBottom: CGFloat = 117
        bottomPadding = max(16, lowerRowCenterFromBottom - (circleDiameter / 2 + Self.labelGap + Self.labelHeight))
        rowSpacing = max(8, rowDistance - cellH)
        headerTop = max(safeTop + 16, compact ? 72 : 115.5)
        keypadDiameter = compact ? 68 : 80
        keypadRowSpacing = compact ? 12 : 16
        keypadBottomGap = compact ? 16 : 24
    }
}

/// "Calling mobile…", "Calling…", "00:42", "On hold", "Call ended" – ticking once a second.
struct CallStatusText: View {
    let call: CallScreen
    var phoneLabel: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let text = status(at: ctx.date)
            Text(text)
                .monospacedDigit()
                .numericContentTransition(reduceMotion: reduceMotion)
                .animation(Motion.adaptive(Motion.smooth, reduceMotion: reduceMotion), value: text)
        }
    }

    private func status(at now: Date) -> String {
        switch call.state {
        case "dialing", "connecting":
            if let raw = phoneLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
                return String(format: String(localized: "Calling %@…"), Self.localizedPhoneLabel(raw))
            }
            return String(localized: "Calling…")
        case "ringing": return String(localized: "Incoming call")
        case "holding": return String(localized: "On hold")
        case "ended":
            switch call.endTone {
            case .busy: return String(localized: "Busy")
            case .congestion: return String(localized: "Call failed")
            case nil: return String(localized: "Call ended")
            }
        default:
            if let t = call.connectedAt {
                return Duration.seconds(Int(now.timeIntervalSince(t))).formatted(.time(pattern: .minuteSecond))
            } else {
                return ""
            }
        }
    }

    private static func localizedPhoneLabel(_ raw: String) -> String {
        switch raw.lowercased() {
        case "mobile": return String(localized: "Mobile").localizedLowercase
        case "home": return String(localized: "Home").localizedLowercase
        case "work": return String(localized: "Work").localizedLowercase
        case "main": return String(localized: "Main").localizedLowercase
        case "other": return String(localized: "Other").localizedLowercase
        default: return raw
        }
    }
}

/// "More" menu in row 2: Hide, Contacts, Message, and the active SIM's name (disabled) when there are two SIMs.
private struct MoreControlMenu: View {
    let diameter: CGFloat
    let simName: String?
    let onHide: () -> Void
    let onContacts: () -> Void
    let onMessage: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Menu {
            Button(action: onHide) {
                Label("Hide", systemImage: "chevron.down")
            }
            .accessibilityIdentifier("incall.hide")

            Button(action: onContacts) {
                Label("Contacts", systemImage: "person.crop.circle")
            }
            .accessibilityIdentifier("incall.contacts")

            Button(action: onMessage) {
                Label("Message", systemImage: "message")
            }
            .accessibilityIdentifier("incall.message")

            if let simName {
                Divider()
                Button {} label: {
                    Label(simName, systemImage: "simcard")
                }
                .disabled(true)
            }
        } label: {
            VStack(spacing: CallLayoutMetrics.labelGap) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(.white.opacity(enabled ? 1 : 0.5))
                    .frame(width: diameter, height: diameter)
                    .callGlassCircle()
                Text("More")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(height: CallLayoutMetrics.labelHeight)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("More"))
    }
}

/// The call's audio menu once a headset, car or other accessory is available (like the Phone app's "Audio"):
/// iPhone, Speaker and each accessory, with the current one checked. It follows routes chosen elsewhere.
struct AudioRouteMenu: View {
    let call: CallScreen
    var diameter: CGFloat = 80
    let select: (String) -> Void
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func icon(_ k: RouteKind) -> String {
        switch k {
        case .receiver: return "iphone"
        case .speaker: return "speaker.wave.3.fill"
        case .bluetooth: return "headphones"
        case .car: return "car.fill"
        case .wired: return "headphones"
        case .usb: return "cable.connector"
        case .airPlay: return "airplayaudio"
        case .other: return "speaker.wave.2.fill"
        }
    }

    var body: some View {
        let onAccessory = !call.route.isBuiltIn
        let active = onAccessory || call.speaker
        let symbol = Self.icon(call.route == .receiver ? .speaker : call.route)

        Menu {
            ForEach(call.routes) { r in
                Button { select(r.id) } label: {
                    if r.id == call.selectedRoute {
                        Label(r.id == RouteOption.speakerID ? String(localized: "Speaker") : r.name, systemImage: "checkmark")
                    } else {
                        Label(r.id == RouteOption.speakerID ? String(localized: "Speaker") : r.name, systemImage: Self.icon(r.kind))
                    }
                }
            }
        } label: {
            VStack(spacing: CallLayoutMetrics.labelGap) {
                Group {
                    if active {
                        Image(systemName: symbol)
                            .font(.system(size: 30, weight: .medium))
                            .foregroundStyle(Color(white: 0.12).opacity(enabled ? 1 : 0.5))
                            .frame(width: diameter, height: diameter)
                            .background(Color.white, in: Circle())
                    } else {
                        Image(systemName: symbol)
                            .font(.system(size: 30, weight: .medium))
                            .foregroundStyle(Color.white.opacity(enabled ? 1 : 0.5))
                            .frame(width: diameter, height: diameter)
                            .callGlassCircle()
                    }
                }
                .bounceSymbol(value: active)
                .animation(Motion.adaptive(Motion.snappy, reduceMotion: reduceMotion), value: active)

                Text("Audio")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(height: CallLayoutMetrics.labelHeight)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Audio"))
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct RoundControl: View {
    let icon: String
    let label: LocalizedStringKey
    let on: Bool
    var diameter: CGFloat = 80
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            VStack(spacing: CallLayoutMetrics.labelGap) {
                Group {
                    if on {
                        Image(systemName: icon)
                            .font(.system(size: 30, weight: .medium))
                            .foregroundStyle(Color(white: 0.12).opacity(enabled ? 1 : 0.5))
                            .frame(width: diameter, height: diameter)
                            .background(Color.white, in: Circle())
                    } else {
                        Image(systemName: icon)
                            .font(.system(size: 30, weight: .medium))
                            .foregroundStyle(Color.white.opacity(enabled ? 1 : 0.5))
                            .frame(width: diameter, height: diameter)
                            .callGlassCircle()
                    }
                }
                .bounceSymbol(value: on)
                .animation(Motion.adaptive(Motion.snappy, reduceMotion: reduceMotion), value: on)

                Text(label)
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(height: CallLayoutMetrics.labelHeight)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct CallButton: View {
    let color: Color
    let icon: String
    var label: LocalizedStringKey? = nil
    var diameter: CGFloat = 80
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let accessibilityText: LocalizedStringKey = label ?? (icon.contains("down") ? "End" : icon.contains("xmark") ? "Decline" : "Answer")
        Button(action: action) {
            VStack(spacing: CallLayoutMetrics.labelGap) {
                Image(systemName: icon)
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(.white.opacity(enabled ? 1 : 0.5))
                    .frame(width: diameter, height: diameter)
                    .background(color, in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
                if let label {
                    Text(label)
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(height: CallLayoutMetrics.labelHeight)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(accessibilityText))
    }
}

/// Interactive in-call keypad key that lights up immediately on touch down with light haptic feedback.
private struct CallKeypadKeyStyle: ButtonStyle {
    let diameter: CGFloat
    let onTouchDown: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, diameter: diameter, onTouchDown: onTouchDown)
    }

    private struct BodyView: View {
        let configuration: Configuration
        let diameter: CGFloat
        let onTouchDown: () -> Void
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var lit = false

        var body: some View {
            configuration.label
                .frame(width: diameter, height: diameter)
                .callGlassCircle()
                .overlay {
                    Circle()
                        .fill(Color.white.opacity(lit ? 0.28 : 0))
                        .allowsHitTesting(false)
                }
                .onChangeCompat(of: configuration.isPressed) { pressed in
                    if pressed {
                        onTouchDown()
                        lit = true
                    } else if reduceMotion {
                        lit = false
                    } else {
                        withAnimation(.easeOut(duration: 0.25)) { lit = false }
                    }
                }
        }
    }
}

/// DTMF keypad shown inside the call screen, matching the Keypad tab's keys and layout.
struct KeypadPad: View {
    @Binding var typed: String
    var diameter: CGFloat = 80
    var colPitch: CGFloat = 120
    var rowSpacing: CGFloat = 16
    let send: (String) -> Void
    @State private var haptic = UIImpactFeedbackGenerator(style: .light)

    private struct KeyDef: Identifiable {
        let digit: String
        let latin: String
        let persian: String
        var id: String { digit }
    }

    private let rows: [[KeyDef]] = [
        [KeyDef(digit: "1", latin: "", persian: ""), KeyDef(digit: "2", latin: "ABC", persian: "ابپتث"), KeyDef(digit: "3", latin: "DEF", persian: "جچحخ")],
        [KeyDef(digit: "4", latin: "GHI", persian: "دذرزژ"), KeyDef(digit: "5", latin: "JKL", persian: "سشصض"), KeyDef(digit: "6", latin: "MNO", persian: "طظعغ")],
        [KeyDef(digit: "7", latin: "PQRS", persian: "فقکگ"), KeyDef(digit: "8", latin: "TUV", persian: "لمن"), KeyDef(digit: "9", latin: "WXYZ", persian: "وهی")],
        [KeyDef(digit: "*", latin: "", persian: ""), KeyDef(digit: "0", latin: "+", persian: ""), KeyDef(digit: "#", latin: "", persian: "")],
    ]

    private var showPersianLetters: Bool {
        Locale.preferredLanguages.first?.hasPrefix("fa") == true
    }

    var body: some View {
        GlassGroup(spacing: rowSpacing) {
            VStack(spacing: rowSpacing) {
                ForEach(rows.indices, id: \.self) { r in
                    HStack(spacing: 0) {
                        ForEach(rows[r]) { key in
                            Button {
                                typed.append(key.digit)
                                send(key.digit)
                            } label: {
                                VStack(spacing: 0) {
                                    Text(key.digit)
                                        .font(.system(size: diameter < 74 ? 32 : 36, weight: .regular))
                                        .foregroundStyle(.white)
                                    if key.digit == "0" {
                                        Text("+")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(.white.opacity(0.75))
                                    } else if !key.latin.isEmpty {
                                        Text(key.latin)
                                            .font(.system(size: 10, weight: .bold))
                                            .tracking(1.6)
                                            .foregroundStyle(.white.opacity(0.75))
                                        if showPersianLetters && !key.persian.isEmpty {
                                            Text(key.persian)
                                                .font(.system(size: 9, weight: .medium))
                                                .foregroundStyle(.white.opacity(0.75))
                                        }
                                    } else {
                                        Text(" ")
                                            .font(.system(size: 10, weight: .bold))
                                    }
                                }
                            }
                            .buttonStyle(CallKeypadKeyStyle(diameter: diameter) {
                                haptic.impactOccurred()
                                haptic.prepare()
                            })
                            .frame(width: colPitch)
                            .accessibilityLabel(Text(key.digit))
                            .accessibilityIdentifier("dtmf.\(key.digit)")
                        }
                    }
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .onAppear { haptic.prepare() }
    }
}

/// Floating green capsule above the tab bar while a call runs with the call screen hidden.
struct ReturnToCallBanner: View {
    @Environment(\.appModel) private var model

    var body: some View { WithPerceptionTracking { bodyContent } }

    @ViewBuilder private var bodyContent: some View {
        if let call = model.callScreen, !model.showCallScreen, call.state != "ended" {
            Button {
                model.callScreenDismissed = false
                model.showCallScreen = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "phone.fill")
                    Text("Touch to return to call").font(.footnote.weight(.semibold))
                    Spacer(minLength: 6)
                    CallStatusText(call: call).font(.footnote)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .glassCapsule(tint: .green)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("call.return")
        }
    }
}
