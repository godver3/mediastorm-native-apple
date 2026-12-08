import SwiftUI

/// Settings › Appearance: Background (seven colours, "Default" follows the profile) and
/// Background Blur.
struct PageBackgroundRows: View {
    @ObservedObject private var store = PageBackgroundStore.shared

    var body: some View {
        ChoiceRow(title: "Background", selection: $store.colorOverride,
                  defaultValue: store.serverColor ?? .graphite,
                  choices: PageColor.allCases.map { .init(value: $0, name: $0.label, swatch: $0.hex) })
            .accessibilityHint(Text("The colour behind every page"))
        ChoiceRow(title: "Background Blur", selection: Binding(get: { store.blur }, set: { store.blur = $0 ?? false }),
                  defaultValue: nil, choices: [
                      .init(value: true, name: String(localized: "On")),
                      .init(value: false, name: String(localized: "Off")),
                  ])
            .accessibilityHint(Text("Shows the last title's artwork, blurred, behind every page"))
    }
}
