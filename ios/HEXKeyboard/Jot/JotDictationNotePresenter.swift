import UIKit

/// Announces a finished dictation's note and clears it from both keyboard surfaces.
@MainActor
final class JotDictationNotePresenter {
    private var dismissWork: DispatchWorkItem?

    func show(_ note: String?, on model: KeyboardViewModel, duration: TimeInterval, refreshStrip: @escaping () -> Void) {
        dismissWork?.cancel()
        dismissWork = nil
        if model.jotNote != note {
            model.jotNote = note
            refreshStrip()
        }
        guard let note else { return }
        UIAccessibility.post(notification: .announcement, argument: note)
        let work = DispatchWorkItem { [weak self, weak model] in
            guard let model else { return }
            self?.show(nil, on: model, duration: duration, refreshStrip: refreshStrip)
        }
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}
