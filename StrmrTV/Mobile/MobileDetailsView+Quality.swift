#if os(iOS)
import SwiftUI

/// Quality: the quality preset Play and Choose Source rank releases with, as the TV page's
/// Quality dropdown (`DetailsView+Quality`). A pick is this device's preset for every title until
/// another is picked. A dropdown right of Play by default; "Move to More Options" lists it in the
/// More menu instead (`DetailsButtonsStore`, shared with the TV page). Hidden without presets.
extension MobileDetailsView {
    private var qualityInRow: Bool { detailsButtons.inRow(.quality) }

    @ViewBuilder
    private var qualityItems: some View {
        if let choices = qualityPresets.choices(for: target) {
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

    /// Beside Play: a capsule naming the active preset.
    @ViewBuilder
    var qualityDropdown: some View {
        if qualityInRow, let choices = qualityPresets.choices(for: target) {
            Menu {
                qualityItems
                Section {
                    Button { DetailsButtonsStore.shared.setInRow(.quality, false) } label: {
                        Label("Move to More Options", systemImage: "ellipsis.circle")
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(choices.activeName(isMovie: target.isMovie, picked: qualityPresets.picked(target)))
                        .lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption.weight(.bold))
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 4)
            }
            .modifier(MobileSecondaryActionStyle())
            .buttonBorderShape(.capsule)
            .frame(maxWidth: 150)
            .accessibilityLabel(choices.label(isMovie: target.isMovie, picked: qualityPresets.picked(target)))
        }
    }

    /// In the More menu, while it isn't beside Play.
    @ViewBuilder
    var qualityMenu: some View {
        if !qualityInRow, let choices = qualityPresets.choices(for: target) {
            Menu {
                qualityItems
                Section {
                    Button { DetailsButtonsStore.shared.setInRow(.quality, true) } label: {
                        Label("Show Beside Play", systemImage: "rectangle.and.hand.point.up.left")
                    }
                }
            } label: {
                Label(choices.label(isMovie: target.isMovie, picked: qualityPresets.picked(target)), systemImage: "dial.medium")
            }
        }
    }
}
#endif
