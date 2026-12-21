import ManagedSettings
import ManagedSettingsUI
import UIKit

final class WakeShield: ShieldConfigurationDataSource {
    private let shield = ShieldConfiguration(
        backgroundBlurStyle: .systemUltraThinMaterialDark,
        backgroundColor: .black,
        icon: UIImage(systemName: "figure.walk")?.withTintColor(WakeShield.plate, renderingMode: .alwaysOriginal),
        title: .init(text: String(localized: "Leave home first"), color: .white),
        subtitle: .init(
            text: String(localized: "Everything opens again as soon as you leave home. Discord, WhatsApp, Spotify and Lift stay open."),
            color: .lightGray),
        primaryButtonLabel: .init(text: String(localized: "OK"), color: UIColor(red: 0.11, green: 0.09, blue: 0, alpha: 1)),
        primaryButtonBackgroundColor: WakeShield.plate)

    private static let plate = UIColor(red: 1, green: 0.776, blue: 0.102, alpha: 1)

    override func configuration(shielding application: Application) -> ShieldConfiguration { shield }
    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration { shield }
    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration { shield }
    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration { shield }
}
