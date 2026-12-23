import Flutter
import HeraldSDK
import HeraldUI
import UIKit
import UserNotifications

/// Forwards the Dart API to the native Herald SDK (HeraldSDK, HeraldUI), and push callbacks from the app delegate.
public class HeraldFlutterPlugin: NSObject, FlutterPlugin {
    private let channel: FlutterMethodChannel
    private let inApp: InAppBridge
    /// For the Flutter view, which anchor rects are relative to.
    private weak var registrar: FlutterPluginRegistrar?

    init(channel: FlutterMethodChannel) {
        self.channel = channel
        inApp = MainActor.assumeIsolated { InAppBridge(channel: channel) }
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "herald_flutter", binaryMessenger: registrar.messenger())
        let instance = HeraldFlutterPlugin(channel: channel)
        instance.registrar = registrar
        registrar.addMethodCallDelegate(instance, channel: channel)
        registrar.addApplicationDelegate(instance)
        Task { @MainActor in
            for await cards in Herald.shared.contentCards.updates {
                channel.invokeMethod("contentCardsChanged", arguments: cards.map(Self.cardMap))
            }
        }
    }

    // Flutter calls this on the main thread.
    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        MainActor.assumeIsolated { handleOnMain(call, result: result) }
    }

    @MainActor
    private func handleOnMain(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        let herald = Herald.shared
        func props(_ key: String) -> [String: HeraldValue] { Self.object(args[key]) }
        func card() -> ContentCard? { herald.contentCards.cards.first { $0.id == args["id"] as? String } }
        func banner() -> Banner? { herald.banners.banners.first { $0.id == args["id"] as? String } }

        switch call.method {
        case "configure":
            guard let appKey = args["appKey"] as? String, let endpoint = (args["endpoint"] as? String).flatMap(URL.init(string:)) else {
                return result(FlutterError(code: "bad_args", message: "configure needs appKey and a valid endpoint URL", details: nil))
            }
            var configuration = HeraldConfiguration(appKey: appKey, endpoint: endpoint)
            Self.apply(args["options"] as? [String: Any] ?? [:], to: &configuration)
            Herald.configure(configuration)
            if herald.inAppMessagePresenter == nil { Herald.useDefaultInAppUI() }
        case "identify": herald.identify(userId: args["userId"] as? String ?? "", traits: props("traits"))
        case "setUserToken": herald.setUserToken(args["token"] as? String)
        case "reset": herald.reset()
        case "heraldId": return result(herald.heraldId)
        case "experience": return result(herald.experience(args["key"] as? String ?? "").map { Self.plain(.object($0)) })
        case "track": herald.track(args["event"] as? String ?? "", properties: props("properties"), schemaVersion: args["schemaVersion"] as? String)
        case "screen": herald.screen(args["name"] as? String ?? "", properties: props("properties"))
        case "trackPurchase":
            herald.trackPurchase(
                productId: args["productId"] as? String ?? "",
                price: (args["price"] as? NSNumber)?.doubleValue ?? .nan,
                currency: args["currency"] as? String ?? "",
                quantity: (args["quantity"] as? NSNumber)?.intValue ?? 1,
                properties: props("properties")
            )
        case "setAttribute": herald.setAttribute(args["key"] as? String ?? "", Self.value(args["value"]))
        case "setAttributes": herald.setAttributes(props("attributes"))
        case "setEmail": herald.setEmail(args["email"] as? String)
        case "setPhone": herald.setPhone(args["phone"] as? String)
        case "flush": herald.flush()
        case "setEnabled": herald.setEnabled(args["enabled"] as? Bool ?? true)
        case "isEnabled": return result(herald.isEnabled)
        case "wipeData": herald.wipeData()
        case "requestPushAuthorization":
            Task { result(await herald.requestPushAuthorization()) }
            return
        case "setPushToken":
            guard let token = (args["token"] as? String).flatMap(Self.hexData) else {
                return result(FlutterError(code: "bad_args", message: "setPushToken needs the APNs token as hex", details: nil))
            }
            herald.setPushToken(token)
        case "contentCards": return result(herald.contentCards.cards.map(Self.cardMap))
        case "refreshContentCards": herald.refreshContentCards()
        case "logImpression": if let c = card() { herald.logImpression(c) }
        case "logClick": if let c = card() { herald.logClick(c) }
        case "logDismissal": if let c = card() { herald.logDismissal(c) }
        case "banner": return result(herald.banner(for: args["placement"] as? String ?? "").map(Self.bannerMap))
        case "logBannerImpression": if let b = banner() { herald.logImpression(b) }
        case "logBannerClick": if let b = banner() { herald.logClick(b) }
        case "setInAppMessageHandler": herald.inAppMessageDelegate = (args["enabled"] as? Bool ?? false) ? inApp : nil
        case "showNext": herald.showNext()
        case "registerAnchor":
            // True once placed: Dart sends the rect again otherwise.
            guard let id = args["id"] as? String, let host = registrar?.viewController?.view, let window = host.window else {
                return result(false)
            }
            func n(_ key: String) -> Double { (args[key] as? NSNumber)?.doubleValue ?? 0 }
            // Flutter's logical pixels are points from the Flutter view's top left.
            let rect = CGRect(x: n("x"), y: n("y"), width: n("width"), height: n("height"))
            AnchorProxies.set(id, host.convert(rect, to: window), in: window)
            return result(true)
        case "unregisterAnchor": AnchorProxies.remove(args["id"] as? String ?? "")
        default: return result(FlutterMethodNotImplemented)
        }
        result(nil)
    }

    // Push callbacks FlutterAppDelegate forwards to plugins. The app sets UNUserNotificationCenter's delegate to its
    // FlutterAppDelegate (see README) for the notification response to arrive.

    public func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Herald.shared.setPushToken(deviceToken)
    }

    public func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) -> Bool {
        guard userInfo["herald_sync"] as? String == "1" else { return false }
        Task { @MainActor in
            completionHandler(await Herald.shared.handleRemoteNotification(userInfo) ? .newData : .noData)
        }
        return true
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        // Flutter hands every plugin the same handler: answer only for Herald's own taps.
        if Herald.shared.handleNotificationResponse(response) { completionHandler() }
    }

    /// Shows a Herald push that arrives while the app is open as a banner, as the native iOS setup does. Other
    /// notifications are left to the app's other plugins: answering for them here could override their choice.
    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if Self.isHeraldPush(notification.request.content.userInfo) { completionHandler([.banner, .list, .sound]) }
    }

    /// A Herald push carries a decision or message id; a sync push is silent and never shown.
    static func isHeraldPush(_ userInfo: [AnyHashable: Any]) -> Bool {
        guard userInfo["herald_sync"] as? String != "1" else { return false }
        return ["nexus_decision_id", "herald_message_id"].contains { !((userInfo[$0] as? String) ?? "").isEmpty }
    }

    // Conversions

    static func apply(_ options: [String: Any], to c: inout HeraldConfiguration) {
        if let v = (options["deviceDataCollection"] as? String).flatMap(DeviceDataCollection.init(rawValue:)) { c.deviceDataCollection = v }
        if let v = options["flushInterval"] as? NSNumber { c.flushInterval = v.doubleValue }
        if let v = options["flushAt"] as? NSNumber { c.flushAt = v.intValue }
        if let v = options["foregroundSessionTimeout"] as? NSNumber { c.foregroundSessionTimeout = v.doubleValue }
        if let v = options["backgroundSessionTimeout"] as? NSNumber { c.backgroundSessionTimeout = v.doubleValue }
        if let v = options["inAppMinimumInterval"] as? NSNumber { c.inAppMinimumInterval = v.doubleValue }
        if let v = options["logLevel"] as? String {
            c.logLevel = ["none": .none, "error": .error, "warning": .warning, "info": .info][v] ?? .debug
        }
        if let v = options["trackLifecycleEvents"] as? Bool { c.trackLifecycleEvents = v }
        if let v = options["trackDeepLinks"] as? Bool { c.trackDeepLinks = v }
        if let v = options["trackDeepLinkQuery"] as? Bool { c.trackDeepLinkQuery = v }
        if let v = options["trackExternalPushes"] as? Bool { c.trackExternalPushes = v }
        if let v = options["crashReports"] as? Bool { c.crashReports = v }
    }

    /// A Dart value (StandardMessageCodec) as a HeraldValue. Dart bools arrive as boolean NSNumbers.
    static func value(_ any: Any?) -> HeraldValue {
        switch any {
        case let s as String: return .string(s)
        case let n as NSNumber: return CFGetTypeID(n) == CFBooleanGetTypeID() ? .bool(n.boolValue) : .number(n.doubleValue)
        case let a as [Any]: return .array(a.map(value))
        case let o as [String: Any]: return .object(o.mapValues(value))
        default: return .null
        }
    }

    static func object(_ any: Any?) -> [String: HeraldValue] { (any as? [String: Any] ?? [:]).mapValues(value) }

    static func plain(_ v: HeraldValue) -> Any {
        switch v {
        case let .string(s): return s
        // Whole numbers become Int, as on Android, so Dart gets an int on both platforms.
        case let .number(n): return n.rounded() == n && abs(n) <= 9_007_199_254_740_992 ? Int(n) : n
        case let .bool(b): return b
        case let .array(a): return a.map(plain)
        case let .object(o): return o.mapValues(plain)
        case .null: return NSNull()
        }
    }

    static func millis(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 * 1000).rounded()) }

    static func bannerMap(_ b: Banner) -> [String: Any] {
        [
            "id": b.id,
            "placement": b.placement,
            "title": b.title as Any,
            "body": b.body as Any,
            "cta": b.cta as Any,
            "imageUrl": b.imageUrl?.absoluteString as Any,
            "url": b.url?.absoluteString as Any,
            "expiresAt": b.expiresAt.map(millis) as Any,
            "decisionId": b.decisionId as Any,
        ]
    }

    static func cardMap(_ c: ContentCard) -> [String: Any] {
        [
            "id": c.id,
            "type": c.type.rawValue,
            "title": c.title as Any,
            "body": c.body as Any,
            "cta": c.cta as Any,
            "imageUrl": c.imageUrl?.absoluteString as Any,
            "url": c.url?.absoluteString as Any,
            "extras": c.extras.mapValues(plain),
            "pinned": c.pinned,
            "dismissible": c.dismissible,
            "categories": c.categories,
            "createdAt": millis(c.createdAt),
            "expiresAt": c.expiresAt.map(millis) as Any,
            "viewed": c.viewed,
            "clicked": c.clicked,
            "dismissed": c.dismissed,
            "decisionId": c.decisionId as Any,
            "videoUrl": c.videoUrl?.absoluteString as Any,
            "videoPosterUrl": c.videoPosterUrl?.absoluteString as Any,
            "videoAutoplay": c.videoAutoplay,
            "credit": c.credit.map {
                ["name": $0.name, "profileUrl": $0.profileUrl?.absoluteString as Any, "sourceUrl": $0.sourceUrl?.absoluteString as Any] as [String: Any]
            } as Any,
        ]
    }

    static func hexData(_ hex: String) -> Data? {
        guard hex.count % 2 == 0, !hex.isEmpty else { return nil }
        var data = Data(capacity: hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        return data
    }
}

/// The Dart in-app handler answers asynchronously: the first offer of a message asks Dart and keeps the message
/// pending (`later`); the answer is stored and returned on the next offer (`showNext()`).
struct InAppAnswers {
    private var answers: [String: InAppMessageDisplayChoice] = [:]
    private var asking: Set<String> = []

    /// The choice for this offer, and whether to ask Dart now (not while it is already deciding).
    mutating func offer(_ id: String) -> (choice: InAppMessageDisplayChoice, ask: Bool) {
        if let answer = answers.removeValue(forKey: id) { return (answer, false) }
        return (.later, asking.insert(id).inserted)
    }

    /// Records Dart's reply; true when the message should be offered again now.
    mutating func reply(_ id: String, _ choice: String?) -> Bool {
        asking.remove(id)
        switch choice {
        case "later": return false
        case "discard": answers[id] = .discard
        default: answers[id] = .display
        }
        return true
    }
}

@MainActor
final class InAppBridge: InAppMessageDelegate {
    private let channel: FlutterMethodChannel
    private var answers = InAppAnswers()

    init(channel: FlutterMethodChannel) { self.channel = channel }

    func shouldDisplay(_ message: InAppMessage) -> InAppMessageDisplayChoice {
        let (choice, ask) = answers.offer(message.id)
        guard ask else { return choice }
        let args: [String: Any] = [
            "id": message.id,
            "type": message.type.rawValue,
            "priority": message.priority,
            "header": message.content.header as Any,
            "body": message.content.body as Any,
            "imageUrl": message.content.imageUrl?.absoluteString as Any,
            "decisionId": message.decisionId as Any,
        ]
        channel.invokeMethod("shouldDisplayInAppMessage", arguments: args) { [weak self] reply in
            MainActor.assumeIsolated {
                if self?.answers.reply(message.id, reply as? String) == true { Herald.shared.showNext() }
            }
        }
        return choice
    }
}

/// Invisible stand-ins for anchors that Flutter draws: laid over the app's window at the widget's rect, they never take
/// touches, and HeraldUI's tooltip points at them through the native `registerAnchor`. Removing one takes the anchor
/// off screen (the SDK holds it weakly and needs a window).
@MainActor
enum AnchorProxies {
    private static var views: [String: UIView] = [:]

    /// `frame` in `window`'s points.
    static func set(_ id: String, _ frame: CGRect, in window: UIWindow) {
        let view = views[id] ?? UIView()
        view.isUserInteractionEnabled = false
        view.frame = frame
        if view.superview !== window { window.addSubview(view) }
        views[id] = view
        // Every update: a tooltip that waited while the anchor was off screen is offered again.
        Herald.registerAnchor(id, view)
    }

    static func remove(_ id: String) { views.removeValue(forKey: id)?.removeFromSuperview() }
}
