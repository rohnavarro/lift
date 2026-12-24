import Core
import Intents
import SwiftUI
import UserNotifications

/// Kilo's notifications look and behave like messages in his chat: his face, one thread, a reply from the lock screen.
/// Each one that fired is also a line of the chat (`takeHeard`), so opening it never shows a conversation that didn't happen.
@MainActor final class KiloMessages: NSObject, UNUserNotificationCenterDelegate {
    static let shared = KiloMessages()
    private static let category = "kilo", reply = "reply", going = "going"

    private weak var session: CoachSession?
    /// The chat is on screen: a message lands in it instead of over it.
    var chatIsOpen = false
    /// A notification was tapped before the app had a view to open the chat in.
    var opensChat = false

    /// At launch, before anything else: a reply that wakes the app is lost without a delegate.
    func start(session: CoachSession) {
        self.session = session
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: Self.category,
                actions: [
                    UNTextInputNotificationAction(
                        identifier: Self.reply, title: String(localized: "Reply"), options: [],
                        textInputButtonTitle: String(localized: "Send"), textInputPlaceholder: String(localized: "Message")),
                    UNNotificationAction(identifier: Self.going, title: String(localized: "On my way"), options: []),
                ],
                intentIdentifiers: []),
        ])
    }

    /// One message from Kilo, with the face of his mood. Falls back to a plain notification.
    /// shortcut: plain and never urgent until the App ID has Communication and Time Sensitive Notifications. Apple's API
    /// refuses them, so turn them on at developer.apple.com, then add both `usernotifications` entitlements to project.yml.
    /// shortcut: Apple documents this for messages that arrive, not for scheduled ones; check on the iPhone.
    static func content(_ text: String, heat: Heat, urgent: Bool = false) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = Coach.name
        content.body = text
        content.sound = .default
        content.threadIdentifier = category
        content.categoryIdentifier = category
        if urgent { content.interruptionLevel = .timeSensitive }
        let kilo = INPerson(
            personHandle: INPersonHandle(value: category, type: .unknown), nameComponents: nil, displayName: Coach.name,
            image: face(heat).map { INImage(imageData: $0) }, contactIdentifier: nil, customIdentifier: category)
        let intent = INSendMessageIntent(
            recipients: nil, outgoingMessageType: .outgoingMessageText, content: text, speakableGroupName: nil,
            conversationIdentifier: category, serviceName: nil, sender: kilo, attachments: nil)
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .incoming
        interaction.donate(completion: nil)
        return (try? content.updating(from: intent)) ?? content
    }

    private static var faces: [Heat: Data] = [:]
    private static func face(_ heat: Heat) -> Data? {
        if let face = faces[heat] { return face }
        // Square: the system cuts the circle.
        let renderer = ImageRenderer(content: Mascot(mood: heat.face, animated: false).frame(width: 88).frame(width: 120, height: 120).background(heat.color))
        renderer.scale = 2
        faces[heat] = renderer.uiImage?.pngData()
        return faces[heat]
    }

    // MARK: What Kilo said, for the chat

    struct Said: Codable {
        /// The notification's.
        var id: String
        var kind: NudgeKind
        var text: String
        var at: Date
    }

    private static var said: [Said] {
        get { UserDefaults.standard.data(forKey: "coachSaid").flatMap { try? JSONDecoder().decode([Said].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "coachSaid") }
    }

    static func add(_ new: Said) { said = said.filter { $0.id != new.id } + [new] }
    /// Cancelled before it fired.
    static func forget(_ ids: Set<String>) { said.removeAll { ids.contains($0.id) && $0.at > .now } }
    /// The rest of a burst that has begun.
    static func midBurst() -> Set<String> { Set(said.filter { $0.at > .now && $0.at.timeIntervalSinceNow < burst.last! && !$0.id.hasSuffix(".0") }.map(\.id)) }
    /// Seconds from the first message of a burst to each one, as someone typing.
    static let burst: [TimeInterval] = [0, 20, 50]

    /// The messages that fired since the last call, oldest first.
    static func takeHeard() -> [Said] {
        let now = Date.now
        let heard = said.filter { $0.at <= now }.sorted { $0.at < $1.at }
        if !heard.isEmpty { said.removeAll { $0.at <= now } }
        return heard
    }

    // MARK: UNUserNotificationCenterDelegate

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // The others (rest over, the scale) have the app itself to tell.
        guard notification.request.identifier.hasPrefix("coach.") else { return [] }
        guard chatIsOpen else { return [.banner, .list, .sound] }
        session?.hear()
        return []
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.notification.request.identifier.hasPrefix("coach."), let session else { return }
        let text: String
        switch response.actionIdentifier {
        case Self.reply: text = (response as? UNTextInputNotificationResponse)?.userText.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        case Self.going: text = String(localized: "On my way")
        case UNNotificationDefaultActionIdentifier:
            opensChat = true
            NotificationCenter.default.post(name: .openKilo, object: nil)
            return
        default: return
        }
        guard !text.isEmpty else { return }
        session.hear()
        let failed = await session.send(text) != nil
        let answer = failed ? String(localized: "I didn't get that, no connection. Talk to me in the app.") : session.lines.last { $0.role == .assistant }.map { Coach.shown($0.text) } ?? ""
        guard !answer.isEmpty else { return }
        try? await center.add(UNNotificationRequest(identifier: "coach.now.answer", content: Self.content(answer, heat: .calm), trigger: nil))
    }
}
