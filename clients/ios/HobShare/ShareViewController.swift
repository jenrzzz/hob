import SwiftUI
import UIKit

/// "Share to Hob": what the share sheet opens. It hands what was shared to
/// `ShareModel` and shows `ShareView`, which queues a mission for an agent
/// with the photos attached (POST /v1/missions). The key is the app's, read
/// from the keychain group both targets belong to; nothing here signs in.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let model = ShareModel(providers: items.flatMap { $0.attachments ?? [] }, client: Config.client())
        model.done = { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
        model.cancelled = { [weak self] in self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled)) }

        let host = UIHostingController(rootView: ShareView(model: model))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}
