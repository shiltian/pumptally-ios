import SwiftData
import SwiftUI
import UIKit

/// Chronology validation needs the vehicle's live history only while an editor
/// is presented. Browsing History and Dashboard owns no managed history query.
struct FuelingRecordEditorView: View {
    let vehicle: Vehicle
    let selection: FuelingRecordEditSelection?
    let onSave: ((SavedFuelingRecord) -> Void)?
    @Query private var records: [FuelingRecord]

    init(
        vehicle: Vehicle, selection: FuelingRecordEditSelection? = nil,
        onSave: ((SavedFuelingRecord) -> Void)? = nil
    ) {
        self.vehicle = vehicle
        self.selection = selection
        self.onSave = onSave
        let id = vehicle.id
        _records = Query(filter: #Predicate<FuelingRecord> { $0.vehicleRelationship?.id == id })
    }

    var body: some View {
        let history = FuelingRecordEditorHistory(records: records)
        if let selection {
            EditRecordView(selection: selection, vehicle: vehicle, history: history)
        } else {
            AddRecordView(vehicle: vehicle, history: history, onSave: onSave)
        }
    }
}

struct FuelingRecordEditorNavigation<Content: View>: View {
    let title: LocalizedStringKey
    let isSaving: Bool
    let canSave: Bool
    let hasChanges: Bool
    @Binding var saveError: String?
    let save: () -> Void
    @ViewBuilder var content: () -> Content

    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDiscard = false

    var body: some View {
        NavigationStack {
            content()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: requestDismissal)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save", action: save)
                            .fontWeight(.semibold)
                            .disabled(!canSave)
                    }
                }
                .alert("Discard Changes?", isPresented: $confirmingDiscard) {
                    Button("Keep Editing", role: .cancel) {}
                    Button("Discard Changes", role: .destructive) { dismiss() }
                } message: {
                    Text("Your unsaved changes will be lost.")
                }
                .alert(
                    "Unable to Save",
                    isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } }),
                    presenting: saveError
                ) { _ in
                    Button("OK", role: .cancel) {}
                } message: { error in
                    Text(error)
                }
        }
        .background {
            FuelingEditorSheetDismissal(isBlocked: isSaving || hasChanges, onAttempt: requestDismissal)
                .accessibilityHidden(true)
        }
        .disabled(isSaving)
    }

    private func requestDismissal() {
        guard !isSaving else { return }
        if hasChanges {
            confirmingDiscard = true
        } else {
            dismiss()
        }
    }
}

/// SwiftUI can block a sheet swipe. UIKit also tells us when the user tried it.
private struct FuelingEditorSheetDismissal: UIViewControllerRepresentable {
    let isBlocked: Bool
    let onAttempt: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> Observer {
        let observer = Observer()
        observer.coordinator = context.coordinator
        return observer
    }

    func updateUIViewController(_ observer: Observer, context: Context) {
        context.coordinator.isBlocked = isBlocked
        context.coordinator.onAttempt = onAttempt
        observer.connectAfterUpdate()
    }

    static func dismantleUIViewController(_ observer: Observer, coordinator: Coordinator) {
        coordinator.detach()
        observer.coordinator = nil
    }

    final class Observer: UIViewController {
        weak var coordinator: Coordinator?

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent != nil { connectAfterUpdate() }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            connectAfterUpdate()
        }

        func connectAfterUpdate() {
            Task { @MainActor [weak self] in
                var ancestor = self?.parent
                while let controller = ancestor {
                    if controller.presentingViewController != nil, let presentation = controller.presentationController
                    {
                        self?.coordinator?.attach(to: presentation)
                        return
                    }
                    ancestor = controller.parent
                }
            }
        }
    }

    final class Coordinator: NSObject, UIAdaptivePresentationControllerDelegate {
        var isBlocked = false
        var onAttempt: (() -> Void)?
        private weak var presentation: UIPresentationController?
        private weak var originalDelegate: (any UIAdaptivePresentationControllerDelegate)?

        func attach(to presentation: UIPresentationController) {
            guard presentation.delegate !== self else { return }
            detach()
            originalDelegate = presentation.delegate
            self.presentation = presentation
            presentation.delegate = self
        }

        func detach() {
            if presentation?.delegate === self { presentation?.delegate = originalDelegate }
            presentation = nil
            originalDelegate = nil
        }

        func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
            !isBlocked && (originalDelegate?.presentationControllerShouldDismiss?(presentationController) ?? true)
        }

        func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
            if isBlocked {
                onAttempt?()
            } else {
                originalDelegate?.presentationControllerDidAttemptToDismiss?(presentationController)
            }
        }

        func presentationControllerWillDismiss(_ presentationController: UIPresentationController) {
            originalDelegate?.presentationControllerWillDismiss?(presentationController)
        }

        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            originalDelegate?.presentationControllerDidDismiss?(presentationController)
        }
    }
}
