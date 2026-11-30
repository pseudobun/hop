import AppKit

/// After a toggle that needed the administrator prompt, offers the password-free helper:
/// once per launch, never again after "Don't Ask Again".
@MainActor
enum WireGuardHelperOffer {
    static let declinedKey = "WireGuardHelperOfferDeclined"
    private static var askedThisLaunch = false

    static func shouldOffer(helperInstalled: Bool = WireGuardPrivilege.helperInstalled,
                            declined: Bool = UserDefaults.standard.bool(forKey: declinedKey),
                            askedThisLaunch: Bool = askedThisLaunch) -> Bool {
        !helperInstalled && !declined && !askedThisLaunch
    }

    /// Call after a toggle succeeded; does nothing when the helper is there or the offer was made.
    static func afterToggle() {
        guard shouldOffer() else { return }
        askedThisLaunch = true
        // Let the toggle's HUD and the launcher settle before the dialog.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            present()
        }
    }

    private static func present() {
        let alert = NSAlert()
        alert.messageText = "Toggle WireGuard tunnels without a password?"
        alert.informativeText = "hop can install a small helper so tunnels switch without the administrator prompt. Installing it asks for your password once. See SECURITY.md for what it allows."
        alert.addButton(withTitle: "Install Helper")
        alert.addButton(withTitle: "Not Now")
        alert.addButton(withTitle: "Don't Ask Again")
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            Task {
                switch await WireGuardPrivilege.installHelper() {
                case .ok: HUD.shared.show("WireGuard helper installed")
                case .cancelled: HUD.shared.warn("Cancelled")
                case .failed(let m): HUD.shared.fail(m)
                }
            }
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(true, forKey: declinedKey)
        default:
            break
        }
    }
}
