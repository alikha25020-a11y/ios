import AccessorySetupKit
import CoreBluetooth
import SwiftUI
import UIKit
import UserNotifications

final class Journal: ObservableObject {
    private static let linesKey = "journalLines"
    private static let maxLines = 200
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f
    }()
    @Published private(set) var lines: [String] = UserDefaults.standard.stringArray(forKey: Journal.linesKey) ?? []

    func log(_ text: String, sync: Bool = false) {
        let work = {
            self.lines.append("\(Self.formatter.string(from: Date())) \(text)")
            if self.lines.count > Self.maxLines { self.lines.removeFirst(self.lines.count - Self.maxLines) }
            UserDefaults.standard.set(self.lines, forKey: Self.linesKey)
            if sync { UserDefaults.standard.synchronize() }
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    func clear() {
        let work = { self.lines = []; UserDefaults.standard.removeObject(forKey: Self.linesKey) }
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }
}

final class Probe: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let shared = Probe()
    private static let serviceUUID = CBUUID(string: "5ABF5C3C-2BF1-4B1C-9E8E-5D153F835BD5")
    private static let restoreIdentifier = "simpol.test.central"
    private static let hasAccessoryKey = "hasAccessory"
    private static let bluetoothIDKey = "bluetoothID"
    private static let terminatedByUserKey = "terminatedByUser"
    private static let resultKey = "result"

    let journal = Journal()
    private let defaults = UserDefaults.standard
    private var session: ASAccessorySession?
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var savedBluetoothID: UUID?
    private var everActive = false

    @Published private(set) var hasAccessory: Bool
    @Published private(set) var result: Bool
    @Published private(set) var isConnected = false
    @Published private(set) var isBluetoothOff = false

    var statusText: String {
        if !hasAccessory { return "هنوز تنظیم نشده" }
        if isBluetoothOff { return "بلوتوث خاموش" }
        return isConnected ? "وصل" : "منتظر گوشی"
    }

    private override init() {
        let store = UserDefaults.standard
        hasAccessory = store.bool(forKey: Self.hasAccessoryKey)
        result = store.bool(forKey: Self.resultKey)
        if let raw = store.string(forKey: Self.bluetoothIDKey) { savedBluetoothID = UUID(uuidString: raw) }
        super.init()
    }

    func start(launchedForBluetooth: Bool) {
        guard session == nil else { return }
        let wasTerminated = defaults.bool(forKey: Self.terminatedByUserKey)
        defaults.set(false, forKey: Self.terminatedByUserKey)
        let head = launchedForBluetooth ? "started by iOS for Bluetooth" : "started"
        journal.log("\(head) (\(wasTerminated ? "prev=terminated" : "prev=normal"))")
        if launchedForBluetooth { noteRelaunch() }
        if hasAccessory { ensureCentral() }
        let newSession = ASAccessorySession()
        session = newSession
        newSession.activate(on: .main) { [weak self] event in self?.handleEvent(event) }
    }

    /// iOS started this process by itself. A suspended app that is swiped away gets no applicationWillTerminate, so
    /// the result does not depend on it.
    private func noteRelaunch() {
        guard !result else { return }
        journal.log("RESULT: started again by iOS")
        result = true
        defaults.set(true, forKey: Self.resultKey)
    }

    /// The screen was shown in this process: it was opened by hand, or iOS started it earlier.
    func becameActive() { everActive = true }

    func willTerminate() {
        defaults.set(true, forKey: Self.terminatedByUserKey)
        journal.log("closed by the user or iOS", sync: true)
    }

    func requestNotificationsAndPick() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, error in
            DispatchQueue.main.async {
                if let error { self?.journal.log("notifications error\(Self.errText(error))") }
                else { self?.journal.log("notifications: \(granted ? "allowed" : "denied")") }
                self?.pick()
            }
        }
    }

    func pick() {
        guard let session else { journal.log("pick: session not ready"); return }
        let descriptor = ASDiscoveryDescriptor()
        descriptor.bluetoothServiceUUID = Self.serviceUUID
        let item = ASPickerDisplayItem(name: "Simpol", productImage: Self.makeProductImage(), descriptor: descriptor)
        journal.log("showing picker")
        session.showPicker(for: [item]) { [weak self] error in
            if let error { self?.journal.log("picker error\(Self.errText(error))") }
        }
    }

    func clearLogAndResult() {
        journal.clear()
        result = false
        defaults.set(false, forKey: Self.resultKey)
    }

    private func handleEvent(_ event: ASAccessoryEvent) {
        switch event.eventType {
        case .activated:
            let list = session?.accessories ?? []
            journal.log("ASK activated (count=\(list.count))")
            if let first = list.first {
                saveAccessory(first.bluetoothIdentifier)
                ensureCentral()
                if central?.state == .poweredOn { connectNow() }
            }
        case .accessoryAdded:
            journal.log("ASK accessoryAdded")
            saveAccessory(event.accessory?.bluetoothIdentifier ?? session?.accessories.first?.bluetoothIdentifier)
        case .accessoryRemoved:
            journal.log("ASK accessoryRemoved")
            hasAccessory = false; savedBluetoothID = nil; isConnected = false; isBluetoothOff = false
            peripheral = nil; central = nil
            defaults.set(false, forKey: Self.hasAccessoryKey)
            defaults.removeObject(forKey: Self.bluetoothIDKey)
        case .accessoryChanged:
            journal.log("ASK accessoryChanged")
            if let id = event.accessory?.bluetoothIdentifier { saveBluetoothID(id) }
        case .pickerDidPresent: journal.log("ASK pickerDidPresent")
        case .pickerDidDismiss:
            journal.log("ASK pickerDidDismiss")
            if hasAccessory && central == nil { ensureCentral() }
        case .invalidated: journal.log("ASK invalidated")
        case .migrationComplete: journal.log("ASK migrationComplete")
        @unknown default: journal.log("ASK event \(event.eventType.rawValue)")
        }
    }

    private func saveAccessory(_ id: UUID?) {
        hasAccessory = true; defaults.set(true, forKey: Self.hasAccessoryKey)
        if let id { saveBluetoothID(id) }
    }

    private func saveBluetoothID(_ id: UUID) {
        savedBluetoothID = id; defaults.set(id.uuidString, forKey: Self.bluetoothIDKey)
    }

    private func ensureCentral() {
        guard central == nil else { return }
        journal.log("creating CBCentralManager")
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionRestoreIdentifierKey: Self.restoreIdentifier])
    }

    private func connectNow() {
        guard let central, central.state == .poweredOn else { return }
        if let existing = peripheral, existing.state == .connected || existing.state == .connecting {
            isConnected = (existing.state == .connected)
            journal.log("connectNow: already \(existing.state == .connected ? "connected" : "connecting")")
            return
        }
        guard let id = savedBluetoothID ?? session?.accessories.first?.bluetoothIdentifier else {
            journal.log("connectNow: no saved identifier"); return
        }
        guard let target = central.retrievePeripherals(withIdentifiers: [id]).first else {
            journal.log("connectNow: retrievePeripherals empty"); return
        }
        peripheral = target; target.delegate = self
        if target.state == .connected || target.state == .connecting {
            isConnected = (target.state == .connected)
            journal.log("connectNow: retrieved \(target.state == .connected ? "connected" : "connecting")")
            return
        }
        journal.log("connecting")
        central.connect(target, options: nil)
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        guard let first = restored.first else { journal.log("willRestoreState: 0 peripherals"); return }
        peripheral = first; first.delegate = self
        if savedBluetoothID == nil { saveBluetoothID(first.identifier) }
        isConnected = (first.state == .connected)
        journal.log("willRestoreState: \(restored.count) peripheral, state=\(first.state.rawValue)")
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let name: String
        switch central.state {
        case .unknown: name = "unknown"; case .resetting: name = "resetting"; case .unsupported: name = "unsupported"
        case .unauthorized: name = "unauthorized"; case .poweredOff: name = "poweredOff"; case .poweredOn: name = "poweredOn"
        @unknown default: name = "other(\(central.state.rawValue))"
        }
        journal.log("central state: \(name)")
        isBluetoothOff = (central.state == .poweredOff)
        if central.state == .poweredOn { connectNow() } else { isConnected = false }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        self.peripheral = peripheral; peripheral.delegate = self; isConnected = true
        journal.log("connected")
        guard UIApplication.shared.applicationState != .active else { return }
        let relaunched = !everActive
        if relaunched { noteRelaunch() }
        let content = UNMutableNotificationContent()
        content.title = "Simpol Test"
        content.body = relaunched ? "iOS برنامه را بعد از بسته شدن دوباره اجرا کرد" : "در پس‌زمینه وصل شد"
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) { [weak self] error in
            if let error { self?.journal.log("notification error\(Self.errText(error))") }
        }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        reconnect(central, peripheral, label: "disconnected", error: error)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        reconnect(central, peripheral, label: "didFailToConnect", error: error)
    }

    private func reconnect(_ central: CBCentralManager, _ peripheral: CBPeripheral, label: String, error: Error?) {
        isConnected = false
        journal.log("\(label)\(Self.errText(error))")
        if central.state == .poweredOn && hasAccessory {
            self.peripheral = peripheral; peripheral.delegate = self
            central.connect(peripheral, options: nil)
        }
    }

    private static func errText(_ error: Error?) -> String {
        guard let error else { return "" }
        let ns = error as NSError
        return " (\(ns.domain) \(ns.code))"
    }

    private static func makeProductImage() -> UIImage {
        let size = CGSize(width: 180, height: 120)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let config = UIImage.SymbolConfiguration(pointSize: 64, weight: .regular)
            guard let symbol = UIImage(systemName: "iphone.radiowaves.left.and.right", withConfiguration: config)?
                .withTintColor(.systemBlue, renderingMode: .alwaysOriginal) else { return }
            let scale = min((size.width - 24) / max(symbol.size.width, 1), (size.height - 24) / max(symbol.size.height, 1), 1)
            let w = symbol.size.width * scale, h = symbol.size.height * scale
            symbol.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Probe.shared.start(launchedForBluetooth: launchOptions?[.bluetoothCentrals] != nil)
        return true
    }
    func applicationWillTerminate(_ application: UIApplication) { Probe.shared.willTerminate() }
}

struct ContentView: View {
    @ObservedObject var probe: Probe
    @ObservedObject var journal: Journal
    private static let steps = [
        "۱. بلوتوث سامسونگ را خاموش کن.",
        "۲. صبر کن اینجا بنویسد: منتظر گوشی.",
        "۳. برنامه را با انگشت بالا بکش و ببند.",
        "۴. ده ثانیه صبر کن، بعد بلوتوث سامسونگ را روشن کن.",
        "۵. یک دقیقه صبر کن: اگر اعلان آمد، جواب مثبت است."
    ]
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(probe.result ? "نتیجه: بله، دوباره اجرا شد" : "نتیجه: هنوز معلوم نیست")
                        .font(.title3.bold())
                        .foregroundStyle(probe.result ? Color.green : Color.primary)
                        .padding(.vertical, 4)
                    HStack {
                        Text("وضعیت").foregroundStyle(.secondary)
                        Spacer()
                        Text(probe.statusText).font(.headline)
                    }
                    Button("پیدا کردن گوشی") { probe.requestNotificationsAndPick() }
                        .disabled(probe.hasAccessory)
                }
                Section("روش تست") { ForEach(Self.steps, id: \.self) { Text($0).font(.subheadline) } }
                Section("گزارش") {
                    Button("پاک کردن گزارش", role: .destructive) { probe.clearLogAndResult() }
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(journal.lines.reversed().enumerated()), id: \.offset) { _, line in
                            Text(line).font(.caption2.monospaced())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, .leftToRight)
                    .textSelection(.enabled)
                }
            }
            .navigationTitle("تست سیم‌پل")
        }
    }
}

@main
struct SimpolTestApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            ContentView(probe: Probe.shared, journal: Probe.shared.journal)
                .environment(\.layoutDirection, .rightToLeft)
                .onChange(of: phase, initial: true) { _, p in if p == .active { Probe.shared.becameActive() } }
        }
    }
}
