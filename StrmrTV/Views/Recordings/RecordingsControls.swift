import SwiftUI

/// The Recordings screen's top row, styled as the Live tab's: a channel menu, search, a
/// clear button while anything narrows the list, and Refresh.
struct RecordingsControls: View {
    @ObservedObject var store: RecordingsStore
    var focus: FocusState<RecordingsFocus?>.Binding

    var body: some View {
        HStack(spacing: 24) {
            channelMenu
                .fixedSize()
                .focused(focus, equals: .channel)
                .accessibilityIdentifier("recordings.channelMenu")
            TextField("Search Recordings", text: $store.searchText)
                .frame(maxWidth: 440)
                .focused(focus, equals: .search)
                .accessibilityIdentifier("recordings.search")
            if store.isNarrowed {
                Button {
                    store.clearNarrowing()
                } label: {
                    Label("Clear", systemImage: "xmark")
                }
                .focused(focus, equals: .clear)
                .accessibilityIdentifier("recordings.clear")
            }
            Spacer(minLength: 0)
            NavigationLink {
                RecordingRulesView().pinsSideMenu()
            } label: {
                Label("Rules & Padding", systemImage: "repeat.circle")
            }
            .focused(focus, equals: .rules)
            .accessibilityIdentifier("recordings.rules")
            Button {
                Task { await store.load(refresh: true) }
            } label: {
                Label(store.refreshing ? "Refreshing…" : "Refresh", systemImage: "arrow.clockwise")
            }
            .disabled(store.refreshing)
            .focused(focus, equals: .refresh)
            .accessibilityIdentifier("recordings-refresh")
        }
        .font(.callout)
        .focusSection()
    }

    private var channelMenu: some View {
        Menu {
            Button {
                store.channel = nil
            } label: {
                Label("All Channels", systemImage: store.channel == nil ? "checkmark" : "tv")
            }
            if !store.channels.isEmpty {
                Section("Channels") {
                    ForEach(store.channels, id: \.self) { name in
                        Button {
                            store.channel = name
                        } label: {
                            if store.channel == name { Label(name, systemImage: "checkmark") } else { Text(name) }
                        }
                    }
                }
            }
        } label: {
            Label(store.channelLabel, systemImage: "line.3.horizontal.decrease")
        }
    }
}
