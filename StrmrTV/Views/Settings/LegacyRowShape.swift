import SwiftUI

/// Apple TVs that predate tvOS's glass look (Apple TV HD and the first Apple TV 4K, A8 /
/// A10X) still draw grouped list rows from a rounded-rectangle image, where newer ones draw
/// capsules. On those, settings rows get a capsule background of their own.
enum LegacyRowShape {
    static let isLegacyDevice: Bool = {
        var info = utsname()
        uname(&info)
        let machine = withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return machine.hasPrefix("AppleTV5,") || machine.hasPrefix("AppleTV6,")
    }()
}

/// The row's background on those devices: a capsule, white while its cell is focused. Drawn
/// in UIKit from the cell's own focus (SwiftUI's `isFocused` doesn't reach a row background
/// for every row type), with the cell's rounded-rectangle focus platter turned off.
struct CapsuleRowBackground: UIViewRepresentable {
    func makeUIView(context: Context) -> CapsuleView { CapsuleView() }
    func updateUIView(_ uiView: CapsuleView, context: Context) { uiView.refresh() }

    final class CapsuleView: UIView {
        private weak var cell: UITableViewCell?

        override init(frame: CGRect) {
            super.init(frame: frame)
            layer.cornerCurve = .continuous
            NotificationCenter.default.addObserver(self, selector: #selector(focusChanged),
                                                   name: UIFocusSystem.didUpdateNotification, object: nil)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        @objc private func focusChanged() { refresh() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            var view = superview
            while let current = view, !(current is UITableViewCell) { view = current.superview }
            cell = view as? UITableViewCell
            cell?.focusStyle = .custom
            refresh()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            layer.cornerRadius = bounds.height / 2
        }

        func refresh() {
            backgroundColor = cell?.isFocused == true ? .white : UIColor.white.withAlphaComponent(0.1)
        }
    }
}

extension View {
    @ViewBuilder func legacyCapsuleRows() -> some View {
        if LegacyRowShape.isLegacyDevice {
            listRowBackground(CapsuleRowBackground())
        } else {
            self
        }
    }
}

/// A settings `Form` whose rows are capsules on every Apple TV (see `LegacyRowShape`).
/// The Group hands the row background to each section, and so to each row.
struct SettingsForm<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Form {
            Group { content }.legacyCapsuleRows()
        }
    }
}
