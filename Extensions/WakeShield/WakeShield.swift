import Core
import ManagedSettings
import ManagedSettingsUI
import SwiftUI
import UIKit

final class WakeShield: ShieldConfigurationDataSource {
    /// Read on every call: the extension's process may outlive the day.
    private var shield: ShieldConfiguration {
        // On a penalty day leaving home unlocks nothing.
        CommitmentStore.shared.reload()
        let gymOnly = !CommitmentStore.shared.status.penalty.isEmpty
        return ShieldConfiguration(
            backgroundBlurStyle: .systemUltraThinMaterialDark,
            backgroundColor: UIColor(Color.screen),
            icon: UIImage(systemName: gymOnly ? "dumbbell" : "figure.walk")?.withTintColor(UIColor(Color.done), renderingMode: .alwaysOriginal),
            title: .init(text: gymOnly ? String(localized: "Go to the gym first") : String(localized: "Leave home first"), color: .white),
            subtitle: .init(
                text: gymOnly
                    ? String(localized: "Penalty day: everything opens again once you get to the gym. Discord, WhatsApp, Spotify and Kilo stay open.")
                    : String(localized: "Everything opens again as soon as you leave home. Discord, WhatsApp, Spotify and Kilo stay open."),
                color: .lightGray),
            primaryButtonLabel: .init(text: String(localized: "OK"), color: UIColor(Color.onPlate)),
            primaryButtonBackgroundColor: UIColor(Color.plate))
    }

    override func configuration(shielding application: Application) -> ShieldConfiguration { shield }
    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration { shield }
    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration { shield }
    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration { shield }
}
