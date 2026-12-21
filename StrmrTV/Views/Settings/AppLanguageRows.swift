import SwiftUI

/// Settings › Language on the TV: the app's language, and how to apply a change.
struct AppLanguageRows: View {
    @ObservedObject private var store = AppLanguageStore.shared

    var body: some View {
        ChoiceRow(title: "Language", selection: $store.choice,
                  choices: AppLanguage.allCases.map { .init(value: $0, name: $0.label) })
            .accessibilityHint(Text("Sets the language of the app's menus and messages"))
        if let notice = store.restartNotice {
            Text(verbatim: notice).font(.caption).foregroundStyle(.secondary)
        }
    }
}

#if os(iOS)
/// The phone's Language section.
struct MobileLanguageSection: View {
    @ObservedObject private var store = AppLanguageStore.shared

    var body: some View {
        Section {
            Picker(selection: $store.choice) {
                ForEach(AppLanguage.allCases) { Text(verbatim: $0.label).tag($0) }
            } label: {
                Label("Language", systemImage: "globe")
            }
            .pickerStyle(.menu)
        } footer: {
            if let notice = store.restartNotice { Text(verbatim: notice) }
        }
    }
}
#endif
