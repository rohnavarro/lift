import ManagedSettings
import ManagedSettingsUI
import SwiftUI
import UIKit

final class WakeShield: ShieldConfigurationDataSource {
    private let shield = ShieldConfiguration(
        backgroundBlurStyle: .systemUltraThinMaterialDark,
        backgroundColor: UIColor(Color.screen),
        icon: UIImage(systemName: "figure.walk")?.withTintColor(UIColor(Color.done), renderingMode: .alwaysOriginal),
        title: .init(text: String(localized: "Leave home first"), color: .white),
        subtitle: .init(
            text: String(localized: "Everything opens again as soon as you leave home. Discord, WhatsApp, Spotify and Kilo stay open."),
            color: .lightGray),
        primaryButtonLabel: .init(text: String(localized: "OK"), color: UIColor(Color.onPlate)),
        primaryButtonBackgroundColor: UIColor(Color.plate))

    override func configuration(shielding application: Application) -> ShieldConfiguration { shield }
    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration { shield }
    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration { shield }
    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration { shield }
}
