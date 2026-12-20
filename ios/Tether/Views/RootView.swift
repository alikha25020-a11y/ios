import Perception
import SwiftUI
import TetherCore

struct RootView: View {
    @Environment(\.appModel) private var model
    @Environment(\.router) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The Link sheet is still on screen (also while it slides away): iOS drops a full-screen cover presented meanwhile.
    @State private var linkSheetUp = false
    /// The call screen's cover is asked for / really on screen. iOS can drop a presentation asked for while the window is
    /// still coming up (the app opened by answering a call); then it is asked for again, see `syncCallCover`.
    @State private var callCover = false
    @State private var callCoverUp = false

    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    static func badgeText(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return count > 99 ? "99+" : "\(count)"
    }

    var body: some View { WithPerceptionTracking { bodyContent } }

    @ViewBuilder private var bodyContent: some View {
        @Perception.Bindable var router = router
        @Perception.Bindable var model = model
        let hasCall = model.callScreen != nil
        let showCall = model.showCallScreen && hasCall
        let showingLinkSheet = isPhone && router.tab == .link && !showCall
        let showUssdMain = model.showUssd && !showingLinkSheet
        let showCallCover = showCall && !linkSheetUp

        let tabSelection: Binding<Router.Tab> = isPhone
            ? Binding(
                get: { router.tab == .link ? router.lastMainTab : router.tab },
                set: { router.tab = $0 }
            )
            : $router.tab

        TabView(selection: tabSelection) {
            FavouritesView()
                .tabItem { Label("Favourites", systemImage: "star") }
                .tag(Router.Tab.favourites)
            RecentsView()
                .tabItem { Label("Recents", systemImage: "clock") }
                .badge(Self.badgeText(model.missedCount))
                .tag(Router.Tab.recents)
            ContactsView()
                .tabItem { Label("Contacts", systemImage: "person.crop.circle") }
                .tag(Router.Tab.contacts)
            KeypadView()
                .tabItem { Label("Keypad", systemImage: "circle.grid.3x3.fill") }
                .tag(Router.Tab.keypad)
            MessagesView()
                .tabItem { Label("Messages", systemImage: "message") }
                .badge(Self.badgeText(model.unreadTotal))
                .tag(Router.Tab.messages)
            if !isPhone {
                LinkView()
                    .tabItem { Label("Link", systemImage: "antenna.radiowaves.left.and.right") }
                    .tag(Router.Tab.link)
            }
        }
        .tabBarMinimizeOnScrollDown()
        .overlay(alignment: .bottom) {
            if !showingLinkSheet {
                let hasCapsule = !model.linkState.isConnected || (!model.showCallScreen && model.callScreen != nil && model.callScreen?.state != "ended") || !model.remoteCalls.isEmpty
                ToastOverlay(bottomPadding: hasCapsule ? 132 : 72)
            }
        }
        .modifier(RootAlertModifier(active: !showingLinkSheet))
        // First launch: nothing to show until paired, so start with Link and the setup steps.
        .onAppear {
            if !model.isPaired && router.pairRequest == nil && router.dialRequest == nil { router.tab = .link }
            #if DEBUG
            // -TetherOpenURL <url>: open a link as if from outside (screenshots of the pairing question).
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-TetherOpenURL"), i + 1 < args.count, let u = URL(string: args[i + 1]) { router.open(url: u) }
            #endif
        }
        .animation(Motion.adaptive(Motion.smooth, reduceMotion: reduceMotion), value: model.lastError)
        .animation(Motion.adaptive(Motion.smooth, reduceMotion: reduceMotion), value: model.notice)
        .sheet(isPresented: Binding(
            get: { showingLinkSheet },
            set: { if !$0 { router.closeLink() } }
        )) {
            LinkSheetHost()
                .environment(\.appModel, AppModel.shared)
                .environment(\.router, Router.shared)
                .appTheme()
                .onAppear { linkSheetUp = true }
                .onDisappear { linkSheetUp = false }
        }
        .onAppear { syncCallCover(showCallCover) }
        .onChangeCompat(of: showCallCover) { syncCallCover($0) }
        .fullScreenCover(isPresented: Binding(get: { callCover },
                                              set: { callCover = $0; if !$0 && callCoverUp { model.showCallScreen = false } })) {
            // Presented content does not always inherit environment objects: pass them explicitly.
            // InCallView stays dark as in iOS.
            InCallView().environment(\.appModel, AppModel.shared).environment(\.router, Router.shared)
                .onAppear { callCoverUp = true }
                .onDisappear { callCoverUp = false }
        }
        .sheet(isPresented: Binding(get: { showUssdMain }, set: { if !$0 { model.closeUssd() } })) {
            UssdSheet().environment(\.appModel, AppModel.shared).appTheme()
        }
        .modifier(CallSimQuestion())
        .appTheme()
        .task {
            if !model.isPaired { router.tab = .link }
        }
    }

    /// Follows the model at once; a cover that did not come up is asked for again for a few seconds.
    private func syncCallCover(_ wanted: Bool) {
        callCover = wanted
        guard wanted else { return }
        Task { @MainActor in
            for _ in 0..<6 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard model.showCallScreen, model.callScreen != nil, !linkSheetUp, !callCoverUp else { return }
                callCover = false
                try? await Task.sleep(nanoseconds: 50_000_000)
                guard model.showCallScreen, model.callScreen != nil, !linkSheetUp else { return }
                callCover = true
            }
        }
    }
}

/// Hosts Link inside an iPhone sheet with its own perception-tracked USSD sheet, alerts and toasts.
private struct LinkSheetHost: View {
    @Environment(\.appModel) private var model

    var body: some View { WithPerceptionTracking { bodyContent } }

    @ViewBuilder private var bodyContent: some View {
        let showUssd = model.showUssd
        LinkView(isSheet: true)
            .overlay(alignment: .bottom) { ToastOverlay(bottomPadding: 24) }
            .modifier(RootAlertModifier(active: true))
            .sheet(isPresented: Binding(get: { showUssd }, set: { if !$0 { model.closeUssd() } })) {
                UssdSheet().environment(\.appModel, AppModel.shared).appTheme()
            }
    }
}

/// Shared alert presentation for external dial and pairing links (active either on RootView or on the Link sheet).
private struct RootAlertModifier: ViewModifier {
    @Environment(\.appModel) private var model
    @Environment(\.router) private var router
    let active: Bool

    private enum PendingAlert: Identifiable {
        case dial(Router.DialRequest)
        case pair(Router.PairRequest)
        var id: UUID {
            switch self {
            case .dial(let r): r.id
            case .pair(let r): r.id
            }
        }
    }

    func body(content: Content) -> some View {
        WithPerceptionTracking {
            let pairReq = router.pairRequest
            let dialReq = router.dialRequest
            let pendingAlert: PendingAlert? = active ? (pairReq.map(PendingAlert.pair) ?? dialReq.map(PendingAlert.dial)) : nil
            content.alert(item: Binding(
                get: { pendingAlert },
                set: { if $0 == nil { router.pairRequest = nil; router.dialRequest = nil } }
            )) { item in
                switch item {
                case .dial(let req):
                    let linked = model.linkState.isConnected
                    let who = model.name(for: req.number)
                    return Alert(
                        title: Text("Call \(who ?? model.formatted(req.number))?"),
                        message: Text(linked
                            ? (who == nil ? "The call goes through your Android phone." : "\(model.formatted(req.number)) · through your Android phone.")
                            : "The Android phone is not connected. Keep it nearby and open Link, then call from the Keypad."),
                        primaryButton: .default(Text(linked ? "Call" : "Show in Keypad")) {
                            if linked { model.call(req.number) } else { router.keypadNumber = req.number }
                        },
                        secondaryButton: .cancel { router.keypadNumber = req.number })
                case .pair(let req):
                    let name = req.code.deviceName.isEmpty ? String(localized: "the Android phone") : req.code.deviceName
                    return Alert(
                        title: Text("Pair with \(name)?"),
                        message: Text(model.isPaired
                            ? "This replaces the current pairing and removes the synced data from this iPhone."
                            : "Calls, texts, contacts and call history of that phone will come to this iPhone over Bluetooth."),
                        primaryButton: .default(Text("Pair")) { model.pair(req.code) },
                        secondaryButton: .cancel())
                }
            }
        }
    }
}

/// Floating error and short confirmation capsules.
private struct ToastOverlay: View {
    @Environment(\.appModel) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let bottomPadding: CGFloat

    var body: some View { WithPerceptionTracking { bodyContent } }

    @ViewBuilder private var bodyContent: some View {
        VStack(spacing: 8) {
            if let err = model.lastError {
                Text(err)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .glassCapsule(interactive: false)
                    .onTapGesture { model.lastError = nil }
                    .transition(Motion.capsuleTransition(reduceMotion: reduceMotion))
            }
            if let n = model.notice {
                Label(n, systemImage: "checkmark.circle.fill")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .glassCapsule(interactive: false)
                    .transition(Motion.capsuleTransition(reduceMotion: reduceMotion))
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, bottomPadding)
    }
}

/// Floating capsules inset at the bottom above the tab bar: return-to-call and remote-call above connection state.
/// Placed inside each tab's safeAreaInset so scrolled content is never hidden behind them.
private struct FloatingCapsulesModifier: ViewModifier {
    @Environment(\.appModel) private var model
    @Environment(\.router) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glassNamespace

    let tab: Router.Tab
    let showConnection: Bool

    func body(content: Content) -> some View {
        WithPerceptionTracking {
            let isActive = router.tab == tab
            let hasReturnCall = model.callScreen != nil && !model.showCallScreen && model.callScreen?.state != "ended"
            let hasRemote = !model.remoteCalls.isEmpty
            let hasConnection = showConnection && !model.linkState.isConnected
            let anyVisible = isActive && (hasReturnCall || hasRemote || hasConnection)

            content.safeAreaInset(edge: .bottom, spacing: 0) {
                if anyVisible {
                    GlassGroup(spacing: 8) {
                        VStack(spacing: 8) {
                            if hasReturnCall {
                                ReturnToCallBanner()
                                    .glassID("returnToCall", in: glassNamespace)
                                    .transition(Motion.capsuleTransition(reduceMotion: reduceMotion))
                            }
                            if hasRemote {
                                RemoteCallBanner(namespace: glassNamespace)
                                    .transition(Motion.capsuleTransition(reduceMotion: reduceMotion))
                            }
                            if hasConnection {
                                ConnectionCapsule()
                                    .glassID("connection", in: glassNamespace)
                                    .transition(Motion.capsuleTransition(reduceMotion: reduceMotion))
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                        .padding(.bottom, 10)
                    }
                    .animation(Motion.adaptive(Motion.smooth, reduceMotion: reduceMotion), value: hasReturnCall)
                    .animation(Motion.adaptive(Motion.smooth, reduceMotion: reduceMotion), value: hasRemote)
                    .animation(Motion.adaptive(Motion.smooth, reduceMotion: reduceMotion), value: hasConnection)
                }
            }
        }
    }
}

extension View {
    /// Attaches the floating return-to-call, remote-call and disconnected-state capsules above the tab bar.
    func floatingCapsules(tab: Router.Tab, showConnection: Bool = true) -> some View {
        modifier(FloatingCapsulesModifier(tab: tab, showConnection: showConnection))
    }
}

/// Small tappable capsule shown above the tab bar only when the Android phone is not connected.
struct ConnectionCapsule: View {
    @Environment(\.appModel) private var model
    @Environment(\.router) private var router

    var body: some View { WithPerceptionTracking { bodyContent } }

    @ViewBuilder private var bodyContent: some View {
        Button {
            router.openLink()
        } label: {
            HStack(spacing: 8) {
                Circle().fill(dotColor).frame(width: 8, height: 8)
                Text(stateText)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    Text("Link").font(.footnote.weight(.medium))
                    Image(systemName: "chevron.forward").font(.caption2.weight(.semibold))
                }
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .glassCapsule()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("connection.capsule")
    }

    private var dotColor: Color {
        switch model.linkState {
        case .connected: .green
        case .connecting, .handshaking: .orange
        case .searching: model.isPaired ? .orange : .gray
        default: model.isPaired ? .red : .gray
        }
    }

    private var stateText: LocalizedStringKey {
        switch model.linkState {
        case .connected: "Connected"
        case .connecting, .handshaking: "Connecting…"
        case .poweredOff: "Bluetooth is off"
        case .unauthorized: "Bluetooth not allowed"
        case .unpaired: "Not paired"
        case .searching: model.isPaired ? "Searching…" : "Not paired"
        }
    }
}

/// A call whose audio is on the other device (answered or dialed there): one tap moves it here.
struct RemoteCallBanner: View {
    @Environment(\.appModel) private var model
    var namespace: Namespace.ID? = nil

    var body: some View { WithPerceptionTracking { bodyContent } }

    @ViewBuilder private var bodyContent: some View {
        ForEach(model.remoteCalls, id: \.cid) { c in
            let row = HStack(spacing: 8) {
                Image(systemName: "arrow.left.arrow.right")
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.displayName(c.num)).font(.footnote.weight(.semibold)).lineLimit(1)
                    Text("On \(c.at ?? String(localized: "another device"))").font(.caption2).opacity(0.88)
                }
                Spacer(minLength: 6)
                Button {
                    model.calls.take(c.cid)
                } label: {
                    Text("Move here").font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(.white.opacity(0.22), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .glassCapsule(tint: .indigo)

            if let namespace {
                row.glassID("remote.\(c.cid)", in: namespace)
            } else {
                row
            }
        }
    }
}

/// Compact SIM signal and battery summary of the Android phone (navigation bar of Recents, and Link's first section).
struct PhoneStatusCompact: View {
    @Environment(\.appModel) private var model
    var showSimNames: Bool = false

    var body: some View { WithPerceptionTracking { bodyContent } }

    @ViewBuilder private var bodyContent: some View {
        if let s = model.status, model.linkState.isConnected || AppModel.demoMode {
            HStack(spacing: 8) {
                ForEach(s.sims) { sim in
                    SimStatus(sim: sim, showName: showSimNames && s.sims.count > 1)
                }
                HStack(spacing: 2) {
                    Image(systemName: s.charging ? "battery.100.bolt" : Self.batteryIcon(s.battery))
                        .font(.caption2)
                    Text("\(s.battery)%")
                        .font(.caption2.monospacedDigit())
                }
                .foregroundStyle(s.battery <= 15 && !s.charging ? .red : .secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    static func batteryIcon(_ p: Int) -> String {
        switch p {
        case ..<13: "battery.0"
        case ..<38: "battery.25"
        case ..<63: "battery.50"
        case ..<88: "battery.75"
        default: "battery.100"
        }
    }
}

/// Trailing navigation-bar gear button on iPhone to open Link (since Link leaves the 5-item iPhone tab bar).
struct LinkGearButton: View {
    @Environment(\.router) private var router

    var body: some View {
        if UIDevice.current.userInterfaceIdiom == .phone {
            Button {
                router.openLink()
            } label: {
                Image(systemName: "gearshape")
                    .accessibilityLabel(Text("Link"))
            }
            .accessibilityIdentifier("link.open")
        }
    }
}

/// One SIM in status summaries: bars, network type (5G / LTE+ / H+ …), roaming, or "No service".
struct SimStatus: View {
    let sim: SimInfo
    var showName = true

    var body: some View {
        HStack(spacing: 3) {
            if showName { Text(sim.name).font(.caption2).lineLimit(1) }
            if sim.hasService {
                SignalBars(level: sim.signal)
                if let n = sim.net { Text(n).font(.caption2.weight(.semibold)) }
                if sim.roaming == true { Text("R").font(.caption2.weight(.bold)).foregroundStyle(.orange) }
            } else {
                Text(sim.service == "emergency" ? "SOS" : String(localized: "No service")).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct SignalBars: View {
    let level: Int
    var body: some View {
        HStack(alignment: .bottom, spacing: 1) {
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i < level ? Color.primary : Color.secondary.opacity(0.3))
                    .frame(width: 3, height: CGFloat(4 + i * 2))
            }
        }
        .accessibilityLabel(Text("Signal \(level) of 4"))
    }
}

struct Avatar: View {
    let name: String
    var photo: String? = nil
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let photo, let data = Data(base64Encoded: photo), let img = UIImage(data: data) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [Color(red: 0.65, green: 0.67, blue: 0.72), Color(red: 0.52, green: 0.54, blue: 0.58)],   // theme: ok, Apple's contact-avatar grey
                                   startPoint: .top, endPoint: .bottom)
                    if let text = AvatarImage.initials(name) {
                        Text(text).font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(.white)
                    } else {
                        Image(systemName: "person.fill").font(.system(size: size * 0.5)).foregroundStyle(.white)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

/// SIM choice for a call or a conversation.
struct SimPicker: View {
    @Environment(\.appModel) private var model
    @Binding var sub: Int?

    var body: some View { WithPerceptionTracking { bodyContent } }

    @ViewBuilder private var bodyContent: some View {
        if model.sims.count > 1 {
            Menu {
                ForEach(model.sims) { sim in
                    Button {
                        sub = sim.sub
                    } label: {
                        Label("\(sim.name) · \(sim.carrier)", systemImage: sub == sim.sub ? "checkmark" : "simcard")
                    }
                }
                .onAppear { hideKeyboard() }   // the menu must not open under / over the keyboard
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "simcard")
                    Text(label).font(.caption.weight(.medium))
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color(.tertiarySystemFill), in: Capsule())
            }
            .accessibilityIdentifier("sim.picker")
        }
    }

    private var label: String {
        guard let sim = model.sims.first(where: { $0.sub == sub }) else { return String(localized: "SIM") }
        return sim.name.isEmpty ? "SIM \(sim.slot + 1)" : sim.name
    }
}

extension Date {
    init(millis: Int64) { self.init(timeIntervalSince1970: Double(millis) / 1000) }
}

func shortTime(_ ms: Int64) -> String {
    let d = Date(millis: ms)
    if Calendar.current.isDateInToday(d) { return d.formatted(date: .omitted, time: .shortened) }
    if Calendar.current.isDateInYesterday(d) { return String(localized: "Yesterday") }
    return d.formatted(.dateTime.day().month(.abbreviated))
}

/// Puts the keyboard away (before a menu, sheet or dialog opens over a text field).
@MainActor func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

extension View {
    /// A "Done" button above number / phone pads, which have no return key to close them.
    func keyboardDoneButton() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { hideKeyboard() }.fontWeight(.semibold)
            }
        }
    }
}
