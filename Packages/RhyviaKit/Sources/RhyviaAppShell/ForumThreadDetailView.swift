import SwiftUI
import RhyviaAuth
import RhyviaCore
import RhyviaDesignSystem

struct ForumThreadDetailView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Bindable var store: ForumStore
    let moderationStore: ModerationStore?
    let detail: ForumThreadDetailState
    let currentSession: () -> StoredAuthSession?
    var resolveSession: (@MainActor () async -> StoredAuthSession?)?

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                List {
                    if let restriction = moderationStore?.accountSafety.restrictionBanner {
                        Section { StatusPill(label: restriction, tone: .critical) }
                    }
                    if let stale = detail.staleBanner {
                        Section { StatusPill(label: stale, tone: .warning) }
                    }
                    if let unavailable = detail.targetPostUnavailableBanner {
                        Section { StatusPill(label: unavailable, tone: .warning) }
                    }
                    if let err = detail.error, detail.thread == nil {
                        Section { StatusPill(label: err.message, tone: .critical) }
                    }
                    if let thread = detail.thread {
                        Section {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(thread.title).font(.title3.weight(.bold))
                                Text("\(thread.author.displayLabel) · \(thread.createdAt)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                SafeMarkdownBodyView(markdown: thread.body)
                                if let moderationStore {
                                    ForumThreadActionsBar(
                                        thread: thread,
                                        moderationStore: moderationStore,
                                        currentSession: currentSession
                                    ) {
                                        Task {
                                            await store.openThread(threadID: thread.id, session: currentSession())
                                        }
                                    }
                                }
                            }
                        }
                        Section("Replies (\(detail.posts.count))") {
                            ForEach(detail.posts) { post in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(post.author.displayLabel).font(.caption.weight(.semibold))
                                        Spacer()
                                        Text(post.createdAt).font(.caption2).foregroundStyle(.tertiary)
                                    }
                                    if detail.highlightedPostID == post.id {
                                        StatusPill(label: "Linked reply", tone: .healthy)
                                    }
                                    if post.isHidden {
                                        StatusPill(label: "Hidden by moderator", tone: .critical)
                                    }
                                    SafeMarkdownBodyView(markdown: post.body)
                                    if let moderationStore {
                                        ForumPostActionsBar(
                                            post: post,
                                            moderationStore: moderationStore,
                                            currentSession: currentSession
                                        ) {
                                            Task {
                                                await store.openThread(threadID: thread.id, session: currentSession())
                                            }
                                        }
                                    }
                                }
                                .padding(.vertical, 4)
                                .id(post.id)
                            }
                            if detail.hasMorePosts {
                                Button(detail.isLoadingMorePosts ? "Loading..." : "Load More Replies") {
                                    Task { await store.loadMorePosts(session: currentSession()) }
                                }
                                .disabled(detail.isLoadingMorePosts)
                            }
                        }
                    } else if detail.isLoading {
                        Section { ProgressView("Loading thread...") }
                    }
                }
                .onChange(of: detail.highlightedPostID) { _, newTarget in
                    if let newTarget {
                        if reduceMotion {
                            proxy.scrollTo(newTarget, anchor: .center)
                        } else {
                            withAnimation { proxy.scrollTo(newTarget, anchor: .center) }
                        }
                    }
                }
            }
            replyComposerFooter
        }
        .navigationTitle("Discussion")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Back") { store.closeThreadDetail() }
            }
        }
    }

    @ViewBuilder
    private var replyComposerFooter: some View {
        if let thread = detail.thread {
            VStack(alignment: .leading, spacing: 6) {
                if case .failed(let err) = store.replyWriteState {
                    StatusPill(label: err.message, tone: .critical)
                } else if case .succeeded(_, let dup) = store.replyWriteState {
                    StatusPill(label: dup ? "Reply already received" : "Reply posted", tone: .healthy)
                }
                if thread.isLocked || thread.isHidden || moderationStore?.accountSafety.isBanned == true {
                    StatusPill(label: "Replies are disabled for this thread or account", tone: .warning)
                } else {
                    replyInputRow
                }
            }
            .padding(12)
        }
    }

    @ViewBuilder
    private var replyInputRow: some View {
        let replyBody = (store.replyDraft?.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let field = TextField(
            "Write a reply...",
            text: Binding(
                get: { store.replyDraft?.body ?? "" },
                set: { store.replyDraft?.body = $0 }
            )
        )
        .textFieldStyle(.roundedBorder)
        let button = Button("Reply") {
            Task {
                _ = await store.submitReply {
                    if let resolveSession { return await resolveSession() }
                    return currentSession()
                }
            }
        }
        .buttonStyle(.borderedProminent)
        .disabled(replyBody.isEmpty)

        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                field
                button
            }
        } else {
            HStack(spacing: 8) {
                field
                button
            }
        }
    }
}
