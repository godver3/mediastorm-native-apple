#if os(iOS)
import UIKit

/// The live player's record button, first in the menu row (`LivePlayerViewController+Record`).
extension MobilePlayerControls {
    func setRecordAction(_ action: @escaping () -> Void) {
        recordButton?.removeFromSuperview()
        let button = UIButton(configuration: Self.glassConfiguration(), primaryAction: UIAction { _ in action() })
        button.accessibilityIdentifier = "player.record"
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 44),
            button.heightAnchor.constraint(equalToConstant: 44),
        ])
        menuRow.insertArrangedSubview(button, at: 0)
        recordButton = button
        updateRecordButton(nil)
    }

    func updateRecordButton(_ recording: Recording?) {
        recordButton?.configuration?.image = LiveRecordButton.image(recording)
        recordButton?.accessibilityLabel = LiveRecordButton.title(recording)
    }
}
#endif
