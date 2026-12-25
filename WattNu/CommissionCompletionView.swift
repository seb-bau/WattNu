import SwiftUI

struct CommissionCompletionView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: SessionStore

    let commission: Commission
    let completionAction: (Commission) -> Void

    @State private var completed = true
    @State private var tenantCharge: Bool
    @State private var reason = ""
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var materialWarningMessage = ""
    @State private var isMaterialWarningPresented = false

    init(commission: Commission, completionAction: @escaping (Commission) -> Void) {
        self.commission = commission
        self.completionAction = completionAction
        _tenantCharge = State(initialValue: commission.tenantChargeDefault ?? false)
    }

    private var normalizedReason: String? {
        let value = reason.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        return value.isEmpty ? nil : value
    }

    private var canSubmit: Bool {
        !isSaving
            && (
                completed
                || normalizedReason != nil
            )
    }

    var body: some View {
        let completionQuestion: LocalizedStringKey = "Konnte der Auftrag vollumfänglich abgeschlossen werden?"

        Form {
            Section {
                Picker(
                    completionQuestion,
                    selection: $completed
                ) {
                    Text("Ja")
                        .tag(true)

                    Text("Nein")
                        .tag(false)
                }
                .pickerStyle(.segmented)
            } header: {
                Text(completionQuestion)
                    .textCase(nil)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if completed {
                Section("Mieterbelastung") {
                    Toggle(
                        "Rechnung an den Mieter",
                        isOn: $tenantCharge
                    )

                    if tenantCharge {
                        Text(
                            "Der Auftrag geht zur Mieterbelastung in die Auftragsprüfung."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    } else {
                        Text(
                            "Der Auftrag wird in Wowiport abgeschlossen."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }

                Section("Kommentar") {
                    TextField(
                        "Kommentar zum Abschluss (optional)",
                        text: $reason,
                        axis: .vertical
                    )
                    .lineLimit(3...8)
                }
            } else {
                Section {
                    TextEditor(text: $reason)
                        .frame(minHeight: 130)
                } header: {
                    Text("Grund")
                } footer: {
                    Text(
                        "Der Grund ist erforderlich und wird als Ablehnungsgrund an Wowiport übertragen."
                    )
                }
            }

            Section {
                LabeledContent(
                    "Auftrag",
                    value: commission.displayNumber
                )

                LabeledContent(
                    "Status",
                    value: commission.localStatusLabel
                )
            }
        }
        .navigationTitle("Auftrag abschließen")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(isSaving)
        .toolbar {
            ToolbarItem(
                placement: .cancellationAction
            ) {
                Button("Abbrechen") {
                    dismiss()
                }
            }

            ToolbarItem(
                placement: .confirmationAction
            ) {
                Button("Übermitteln") {
                    Task {
                        await submit(
                            confirmMissingMaterial: false
                        )
                    }
                }
                .disabled(!canSubmit)
            }
        }
        .overlay {
            if isSaving {
                ProgressView(
                    "Abschluss wird übertragen …"
                )
                .padding()
                .background(.regularMaterial)
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: 14
                    )
                )
            }
        }
        .confirmationDialog(
            "Materialbuchung vorgesehen",
            isPresented: $isMaterialWarningPresented,
            titleVisibility: .visible
        ) {
            Button(
                "Trotzdem abschließen",
                role: .destructive
            ) {
                Task {
                    await submit(
                        confirmMissingMaterial: true
                    )
                }
            }

            Button(
                "Abbrechen",
                role: .cancel
            ) {
                isMaterialWarningPresented = false
            }
        } message: {
            Text(materialWarningMessage)
        }
        .alert(
            "Fehler",
            isPresented: Binding(
                get: {
                    errorMessage != nil
                },
                set: { newValue in
                    if !newValue {
                        errorMessage = nil
                    }
                }
            )
        ) {
            Button(
                "OK",
                role: .cancel
            ) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func submit(
        confirmMissingMaterial: Bool
    ) async {
        guard canSubmit else {
            errorMessage = (
                "Bitte einen Grund angeben."
            )
            return
        }

        isSaving = true

        defer {
            isSaving = false
        }

        do {
            if (
                completed
                && !confirmMissingMaterial
            ) {
                let check = try await session
                    .apiClient
                    .fetchCommissionCompletionCheck(
                        id: commission.id
                    )

                if check.requiresConfirmation {
                    materialWarningMessage = (
                        check.message
                        ?? (
                            "Für diesen Auftrag ist "
                            + "eine Materialbuchung "
                            + "vorgesehen. Auftrag "
                            + "trotzdem abschließen?"
                        )
                    )
                    isMaterialWarningPresented = true
                    return
                }
            }

            if completed {
                session.reportSynchronizationProblems()
            }

            let updatedCommission = try await session
                .apiClient
                .completeCommission(
                    id: commission.id,
                    completed: completed,
                    tenantCharge: (
                        completed
                        && tenantCharge
                    ),
                    reason: normalizedReason,
                    confirmMissingMaterial:
                        confirmMissingMaterial
                )

            completionAction(
                updatedCommission
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
