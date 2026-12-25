import UIKit

@MainActor final class IOSPlatformServices: ObservableObject, PlatformServices {
    struct Confirmation: Identifiable { let id = UUID(); let title, detail, action, cancel: String; let answer: (Bool) -> Void }
    @Published var confirmation: Confirmation?
    @Published var pickRequest: (imagesOnly: Bool, picked: ([URL]) -> Void)?
    @Published var readerStatusBarHidden = false
    var isActive: Bool { UIApplication.shared.applicationState == .active }
    var becameActive: Notification.Name { UIApplication.didBecomeActiveNotification }
    func applyAppearance(_ appearance: AppAppearance) {
        let style: UIUserInterfaceStyle = appearance == .light ? .light : appearance == .dark ? .dark : .unspecified
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { scene.windows.forEach { $0.overrideUserInterfaceStyle = style } }
    }
    func closeFrontWindow() {}
    func confirm(title: String, detail: String, action: String, cancel: String, _ answer: @escaping (Bool) -> Void) {
        if let previous = confirmation {
            confirmation = nil
            previous.answer(false)
        }
        confirmation = Confirmation(title:title,detail:detail,action:action,cancel:cancel,answer:answer)
    }
    func open(_ url: URL) { UIApplication.shared.open(url) }
    func reveal(_ url: URL) {}
    func pickFiles(message: String, imagesOnly: Bool, _ picked: @escaping ([URL]) -> Void) { pickRequest = (imagesOnly,picked) }
}
@MainActor func makePlatformServices() -> PlatformServices { IOSPlatformServices() }
