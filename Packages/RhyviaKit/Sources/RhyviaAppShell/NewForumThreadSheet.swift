import SwiftUI
import RhyviaAuth
import RhyviaCore
import RhyviaDesignSystem

struct NewForumThreadSheet: View {
    @Bindable var store: ForumStore
    let currentSession: () -> StoredAuthSession?
    var resolveSession: (@MainActor () async -> StoredAuthSession?)?
    let onDismiss: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                if let draft = store.threadDraft {
                    Section("Category") {
                        Picker(
                            "Category",
                            selection: Binding(
                                get: { draft.categoryID },
                                set: { store.threadDraft?.categoryID = $0 }
                            )
                        ) {
                            ForEach(store.categories) { cat in
                                Text(cat.name).tag(cat.id)
                            }
                        }
                    }
                    Section("Thread") {
                        TextField(
                            "Title (3-180 chars)",
                            text: Binding(
                                get: { draft.title },
                                set: { store.threadDraft?.title = $0 }
                            )
                        )
                        TextEditor(
                            text: Binding(
                                get: { draft.body },
                                set: { store.threadDraft?.body = $0 }
                            )
                        )
                        .frame(minHeight: 120)
                    }
                }
                if case .failed(let err) = store.threadWriteState {
                    Section { StatusPill(label: err.message, tone: .critical) }
                } else if case .succeeded(_, let dup) = store.threadWriteState {
                    Section {
                        StatusPill(label: dup ? "Thread already published" : "Thread published", tone: .healthy)
                    }
                }
            }
            .navigationTitle("New Discussion")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", action: onDismiss) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Publish") {
                        Task {
                            _ = await store.submitThread {
                                if let resolveSession { return await resolveSession() }
                                return currentSession()
                            }
                        }
                    }
                }
            }
        }
    }
}
