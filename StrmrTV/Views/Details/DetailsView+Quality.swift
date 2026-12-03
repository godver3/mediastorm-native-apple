import SwiftUI

/// Quality: the quality preset Play and Choose Source rank releases with, on servers that offer
/// presets for the title (`QualityPresetStore`). A dropdown of the offered presets in the
/// server's order, the default marked, the current one checked; a pick is this device's preset
/// for every title until another is picked. Sits right of Play / Resume, naming the preset
/// (Customize Buttons can move it into More Options); without offered presets it is hidden.
extension DetailsView {
    var qualityChoices: QualityPresetChoices? { qualityPresets.choices(for: target) }

    /// "Quality: German HD".
    var qualityLabel: String {
        qualityChoices?.label(isMovie: target.isMovie, picked: qualityPresets.picked(target))
            ?? String(localized: "Quality")
    }

    /// Actions this title doesn't offer, left out of Customize Buttons.
    var unofferedActions: Set<DetailsAction> { qualityChoices == nil ? [.quality] : [] }

    @ViewBuilder
    var qualityMenuItems: some View {
        if let choices = qualityChoices {
            let active = choices.activeID(isMovie: target.isMovie, picked: qualityPresets.picked(target))
            let defaultID = choices.defaultSelection(isMovie: target.isMovie).id
            Section {
                ForEach(choices.offered(isMovie: target.isMovie)) { preset in
                    let name = preset.id == defaultID ? String(localized: "\(preset.name) (default)") : preset.name
                    Button { qualityPresets.pick(preset.id, for: target) } label: {
                        if preset.id == active { Label(name, systemImage: "checkmark") } else { Text(name) }
                    }
                }
            } header: {
                Text("Used for every title on this device.")
            }
        }
    }

    /// The active preset's name, for the dropdown in the row.
    var qualityName: String {
        qualityChoices?.activeName(isMovie: target.isMovie, picked: qualityPresets.picked(target))
            ?? String(localized: "Quality")
    }

    /// In the row, right of Play: a dropdown naming the preset.
    @ViewBuilder
    var qualityButton: some View {
        if qualityChoices != nil {
            Menu { qualityMenuItems } label: {
                HStack(spacing: 12) {
                    Text(qualityName).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 22, weight: .semibold))
                }
                .accessibilityLabel(qualityLabel)
            }
            .focused($focus, equals: .action(.quality))
            .focusCaption(String(localized: "Quality for every title"), shown: focus == .action(.quality))
        }
    }

    /// In More Options.
    @ViewBuilder
    var qualityMoreItem: some View {
        if qualityChoices != nil {
            Menu { qualityMenuItems } label: { Label(qualityLabel, systemImage: DetailsAction.quality.symbol) }
        }
    }
}
