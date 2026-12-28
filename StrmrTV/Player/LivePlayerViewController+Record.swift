import UIKit

/// Record / Stop Recording in the live player (`LiveChannelRecorder`), without going back to the
/// guide. It records what's on now even while the playhead is behind live; an archive of a
/// programme that has ended has nothing to record, so the button goes away there. The TV's bar
/// has it in its row, the phone's controls next to Cast (`MobilePlayerControls+Record`). While
/// the channel records the button turns red and the TV bar's headline says REC.
extension LivePlayerViewController {
    func startRecorder() {
        recorder.onChange = { [weak self] in self?.recordingChanged() }
        recorder.onNotice = { [weak self] in self?.showRecordNotice($0) }
        recorder.onQuestion = { [weak self] in self?.ask($0) }
        recorder.start()
        #if os(iOS)
        mobileControls.setRecordAction { [weak self] in self?.recorder.toggle() }
        #endif
    }

    var recordable: Bool { catchupArchive.map { $0.program.isAiring(at: Date()) } ?? true }

    var recordItems: [UIMenuElement] {
        guard recordable else { return [] }
        let title = LiveRecordButton.title(recorder.recording)
        return [UIAction(title: title, image: LiveRecordButton.image(recorder.recording)) { [weak self] _ in
            self?.recorder.toggle()
        }]
    }

    /// "● REC" before a headline's second line while the channel records.
    func recordingHeadline(_ text: (String, String?)) -> (String, String?) {
        guard recorder.recording?.isUnderway == true else { return text }
        return (text.0, [RecordingPlayerViewController.recBadgeText, text.1].compactMap { $0 }.joined(separator: " · "))
    }

    private func recordingChanged() {
        #if os(iOS)
        mobileControls.updateRecordButton(recorder.recording)
        #endif
        refreshProgrammeRow()
        refreshProgrammeBar()
    }

    private func showRecordNotice(_ text: String) {
        guard !didFinish else { return }
        log.notice("record: \(text)")
        if recordStatus.superview == nil { recordStatus.install(in: view) }
        recordStatus.show(text, hideAfter: 4)
    }

    private func ask(_ question: LiveChannelRecorder.Question) {
        guard !didFinish, presentedViewController == nil else { return }
        let alert: UIAlertController
        switch question {
        case let .stop(recording):
            alert = UIAlertController(title: String(localized: "Stop Recording?"),
                                      message: String(localized: "What has been recorded so far is kept."),
                                      preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: String(localized: "Stop Recording"), style: .destructive) {
                [weak self] _ in self?.recorder.cancel(recording)
            })
        case let .overLimit(usage):
            let (current, limit) = (Int(usage.currentStreams), Int(usage.maxStreams))
            alert = UIAlertController(
                title: String(localized: "Stream Limit Reached"),
                message: String(localized: "This source has \(current) of \(limit) streams in use. Recording opens one more, so it may fail or interrupt what you are watching."),
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: String(localized: "Record Anyway"), style: .default) {
                [weak self] _ in self?.recorder.recordAnyway()
            })
        }
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        present(alert, animated: true)
    }
}

/// The record button's name and symbol for the channel's recording.
@MainActor
enum LiveRecordButton {
    static func title(_ recording: Recording?) -> String {
        guard let recording else { return String(localized: "Record") }
        return recording.isUnderway ? String(localized: "Stop Recording") : String(localized: "Cancel Scheduled Recording")
    }

    static func image(_ recording: Recording?) -> UIImage? {
        guard let recording else { return UIImage(systemName: "record.circle") }
        return UIImage(systemName: recording.isUnderway ? "record.circle.fill" : "clock.badge.xmark")?
            .withTintColor(.systemRed, renderingMode: .alwaysOriginal)
    }
}

extension Recording {
    /// Recording now, or about to: one made for a programme already on is pending for a moment.
    var isUnderway: Bool { status == .running || status == .starting || (status == .pending && startAt <= Date()) }
}
