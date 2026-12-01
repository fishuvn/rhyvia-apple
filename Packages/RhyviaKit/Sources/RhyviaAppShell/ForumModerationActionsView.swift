import SwiftUI
import RhyviaAuth
import RhyviaCore

struct ForumThreadActionsBar: View {
    let thread: ForumThreadSummary
    let moderationStore: ModerationStore
    let currentSession: () -> StoredAuthSession?
    let onConfirmedChange: () -> Void
    @State private var pendingConfirm: (title: String, patch: ForumThreadModerationPatch)?

    var body: some View {
        let safety = moderationStore.accountSafety
        HStack(spacing: 12) {
            if safety.canSubmitAbuseReport && !thread.isHidden {
                Button("Report") {
                    moderationStore.startAbuseReport(
                        AbuseReportDraft(targetType: .thread, targetID: thread.id, targetAvailable: !thread.isHidden)
                    )
                }
                .font(.caption)
                .buttonStyle(.bordered)
            }
            if safety.canModerateForum {
                Button(thread.isPinned ? "Unpin" : "Pin") {
                    let patch = ForumThreadModerationPatch(isPinned: !thread.isPinned)
                    Task {
                        let res = await moderationStore.moderateForumThread(
                            session: currentSession(),
                            threadID: thread.id,
                            patch: patch
                        )
                        if case .success = res { onConfirmedChange() }
                    }
                }
                .font(.caption)
                .buttonStyle(.bordered)
                Button(thread.isLocked ? "Unlock" : "Lock") {
                    let label = thread.isLocked ? "Unlock this thread?" : "Lock this thread?"
                    pendingConfirm = (label, ForumThreadModerationPatch(isLocked: !thread.isLocked))
                }
                .font(.caption)
                .buttonStyle(.bordered)
                Button(thread.isHidden ? "Unhide" : "Hide", role: .destructive) {
                    let label = thread.isHidden ? "Unhide this thread?" : "Hide this thread?"
                    pendingConfirm = (label, ForumThreadModerationPatch(isHidden: !thread.isHidden))
                }
                .font(.caption)
                .buttonStyle(.bordered)
            }
        }
        .alert(pendingConfirm?.title ?? "Confirm", isPresented: confirmBinding) {
            Button("Confirm", role: .destructive) {
                if let patch = pendingConfirm?.patch {
                    Task {
                        let res = await moderationStore.moderateForumThread(
                            session: currentSession(),
                            threadID: thread.id,
                            patch: patch
                        )
                        if case .success = res { onConfirmedChange() }
                    }
                }
                pendingConfirm = nil
            }
            Button("Cancel", role: .cancel) { pendingConfirm = nil }
        } message: {
            Text("Server moderation permissions are re-verified before updating thread state.")
        }
    }

    private var confirmBinding: Binding<Bool> {
        Binding(get: { pendingConfirm != nil }, set: { if !$0 { pendingConfirm = nil } })
    }
}

struct ForumPostActionsBar: View {
    let post: ForumPostItem
    let moderationStore: ModerationStore
    let currentSession: () -> StoredAuthSession?
    let onConfirmedChange: () -> Void
    @State private var confirmHideToggle = false

    var body: some View {
        let safety = moderationStore.accountSafety
        HStack(spacing: 12) {
            if safety.canSubmitAbuseReport && !post.isHidden {
                Button("Report") {
                    moderationStore.startAbuseReport(
                        AbuseReportDraft(targetType: .post, targetID: post.id, targetAvailable: !post.isHidden)
                    )
                }
                .font(.caption)
                .buttonStyle(.bordered)
            }
            if safety.canModerateForum {
                Button(post.isHidden ? "Unhide Reply" : "Hide Reply", role: .destructive) {
                    confirmHideToggle = true
                }
                .font(.caption)
                .buttonStyle(.bordered)
            }
        }
        .alert(post.isHidden ? "Restore hidden reply?" : "Hide this reply?", isPresented: $confirmHideToggle) {
            Button("Confirm", role: .destructive) {
                Task {
                    let res = await moderationStore.moderateForumPost(
                        session: currentSession(),
                        postID: post.id,
                        isHidden: !post.isHidden
                    )
                    if case .success = res { onConfirmedChange() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Server moderation permissions are re-verified before updating reply visibility.")
        }
    }
}
