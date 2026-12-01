import SwiftUI
import RhyviaAuth
import RhyviaCore
import RhyviaDesignSystem

public struct ForumDiscoveryView: View {
    @Bindable private var store: ForumStore
    private let moderationStore: ModerationStore?
    @State private var showNewThreadSheet = false
    private let currentSession: () -> StoredAuthSession?

    public init(
        store: ForumStore,
        moderationStore: ModerationStore? = nil,
        currentSession: @escaping () -> StoredAuthSession? = { nil }
    ) {
        self.store = store
        self.moderationStore = moderationStore
        self.currentSession = currentSession
    }

    public var body: some View {
        Group {
            if let detail = store.activeDetail {
                ForumThreadDetailView(
                    store: store,
                    moderationStore: moderationStore,
                    detail: detail,
                    currentSession: currentSession
                )
            } else {
                threadListContent
            }
        }
        .sheet(isPresented: $showNewThreadSheet) {
            NewForumThreadSheet(store: store, currentSession: currentSession) {
                showNewThreadSheet = false
            }
        }
        .sheet(isPresented: abuseReportBinding) {
            if let moderationStore {
                AbuseReportSheetView(store: moderationStore, currentSession: currentSession)
            }
        }
        .task {
            _ = await moderationStore?.refreshAuthority(session: currentSession())
            if store.threads.isEmpty {
                await store.loadCategories()
                await store.loadThreads(session: currentSession())
            }
        }
    }

    private var abuseReportBinding: Binding<Bool> {
        Binding(
            get: { moderationStore?.abuseReportDraft != nil },
            set: { if !$0 { moderationStore?.dismissAbuseReport() } }
        )
    }

    private var threadListContent: some View {
        List {
            if let restriction = moderationStore?.accountSafety.restrictionBanner {
                Section { StatusPill(label: restriction, tone: .critical) }
            }
            Section {
                categoryFilterBar
                sortPickerBar
            }
            if let stale = store.staleBanner {
                Section { StatusPill(label: stale, tone: .warning) }
            }
            if let err = store.error, store.threads.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        StatusPill(label: err.message, tone: .warning)
                        Button("Retry") {
                            Task { await store.loadThreads(session: currentSession()) }
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            threadsSection
        }
        .navigationTitle("Community")
        .searchable(text: $store.searchQuery, prompt: "Search discussions")
        .onSubmit(of: .search) {
            Task { await store.loadThreads(session: currentSession(), searchQuery: store.searchQuery) }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Thread") {
                    let defaultCat = store.selectedCategoryID ?? store.categories.first?.id ?? ""
                    store.startThreadDraft(categoryID: defaultCat)
                    showNewThreadSheet = true
                }
                .disabled(moderationStore?.accountSafety.isBanned == true)
            }
        }
        .refreshable {
            await store.loadThreads(session: currentSession())
        }
    }

    private var categoryFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryButton(title: "All", isSelected: store.selectedCategoryID == nil) {
                    Task { await store.loadThreads(session: currentSession(), categoryID: nil, keepCategory: false) }
                }
                ForEach(store.categories) { cat in
                    categoryButton(title: cat.name, isSelected: store.selectedCategoryID == cat.id) {
                        Task {
                            await store.loadThreads(session: currentSession(), categoryID: cat.id, keepCategory: false)
                        }
                    }
                }
            }
        }
    }

    private func categoryButton(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.bordered)
            .tint(isSelected ? RhyviaColor.terracotta : .secondary)
    }

    private var sortPickerBar: some View {
        Picker(
            "Sort",
            selection: Binding(
                get: { store.sort },
                set: { newSort in
                    Task { await store.loadThreads(session: currentSession(), sort: newSort) }
                }
            )
        ) {
            ForEach(ForumSortOption.allCases) { option in
                Text(option.label).tag(option)
            }
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder
    private var threadsSection: some View {
        if store.isLoadingThreads && store.threads.isEmpty {
            Section { ProgressView("Loading discussions...") }
        } else if store.threads.isEmpty {
            Section {
                Text("No discussions match your filter yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } else {
            Section {
                ForEach(store.threads) { thread in
                    Button {
                        Task { await store.openThread(threadID: thread.id, session: currentSession()) }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                if thread.isPinned { StatusPill(label: "Pinned", tone: .healthy) }
                                if thread.isLocked { StatusPill(label: "Locked", tone: .warning) }
                            }
                            Text(thread.title).font(.headline)
                            Text(thread.bodyExcerpt).font(.caption).foregroundStyle(.secondary)
                            let meta = "\(thread.author.displayLabel) · \(thread.replyCount) replies"
                            Text("\(meta) · \(thread.lastActivityAt)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
                if store.hasMoreThreads {
                    Button(store.isLoadingMoreThreads ? "Loading..." : "Load More") {
                        Task { await store.loadMoreThreads(session: currentSession()) }
                    }
                    .disabled(store.isLoadingMoreThreads)
                }
            }
        }
    }
}

private struct ForumThreadDetailView: View {
    @Bindable var store: ForumStore
    let moderationStore: ModerationStore?
    let detail: ForumThreadDetailState
    let currentSession: () -> StoredAuthSession?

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
                        withAnimation { proxy.scrollTo(newTarget, anchor: .center) }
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
                    HStack(spacing: 8) {
                        TextField(
                            "Write a reply...",
                            text: Binding(
                                get: { store.replyDraft?.body ?? "" },
                                set: { store.replyDraft?.body = $0 }
                            )
                        )
                        .textFieldStyle(.roundedBorder)
                        let replyBody = (store.replyDraft?.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        Button("Reply") {
                            Task { _ = await store.submitReply(session: currentSession()) }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(replyBody.isEmpty)
                    }
                }
            }
            .padding(12)
        }
    }
}

private struct NewForumThreadSheet: View {
    @Bindable var store: ForumStore
    let currentSession: () -> StoredAuthSession?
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
                        Task { _ = await store.submitThread(session: currentSession()) }
                    }
                }
            }
        }
    }
}
