import SwiftUI
import RhyviaAuth
import RhyviaCore
import RhyviaDesignSystem

public struct ForumDiscoveryView: View {
    @Bindable private var store: ForumStore
    private let moderationStore: ModerationStore?
    @State private var searchDraft = ""
    @State private var showNewThreadSheet = false
    private let currentSession: () -> StoredAuthSession?
    private let onSignIn: (() -> Void)?
    private let resolveSession: (@MainActor () async -> StoredAuthSession?)?

    public init(
        store: ForumStore,
        moderationStore: ModerationStore? = nil,
        currentSession: @escaping () -> StoredAuthSession? = { nil },
        resolveSession: (@MainActor () async -> StoredAuthSession?)? = nil,
        onSignIn: (() -> Void)? = nil
    ) {
        self.store = store
        self.moderationStore = moderationStore
        self.currentSession = currentSession
        self.resolveSession = resolveSession
        self.onSignIn = onSignIn
    }

    public var body: some View {
        Group {
            if let detail = store.activeDetail {
                ForumThreadDetailView(
                    store: store,
                    moderationStore: moderationStore,
                    detail: detail,
                    currentSession: currentSession,
                    resolveSession: resolveSession
                )
            } else {
                threadListContent
            }
        }
        .sheet(isPresented: $showNewThreadSheet) {
            NewForumThreadSheet(
                store: store,
                currentSession: currentSession,
                resolveSession: resolveSession
            ) {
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
                composeAction
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            Section {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        categoryFilterBar.fixedSize()
                        Spacer()
                        sortPickerBar.fixedSize()
                    }
                    VStack(alignment: .leading) {
                        categoryFilterBar
                        sortPickerBar
                    }
                }
                .buttonStyle(.borderless)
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
        .searchable(text: $searchDraft, prompt: "Search discussions")
        .onAppear { searchDraft = store.searchQuery }
        .onSubmit(of: .search) {
            Task { await store.loadThreads(session: currentSession(), searchQuery: searchDraft) }
        }
        .onChange(of: searchDraft) { previous, current in
            if !previous.isEmpty && current.isEmpty && !store.searchQuery.isEmpty {
                Task { await store.loadThreads(session: currentSession(), searchQuery: "") }
            }
        }
        .refreshable {
            await store.loadThreads(session: currentSession())
        }
    }

    private func resetFilters() async {
        await store.loadThreads(session: currentSession(), keepCategory: false, searchQuery: "")
        searchDraft = ""
    }

    private var composeAction: some View {
        let guest = currentSession() == nil
        return Button {
            if guest {
                onSignIn?()
            } else {
                let category = store.selectedCategoryID ?? store.categories.first?.id ?? ""
                store.startThreadDraft(categoryID: category)
                showNewThreadSheet = true
            }
        } label: {
            ArcadeBanner(
                scene: .community,
                title: guest ? "Join in" : "New thread",
                detail: guest ? "Sign in to post or reply" : "Start a discussion"
            )
        }
        .buttonStyle(.plain)
        .disabled(moderationStore?.accountSafety.isBanned == true || (guest && onSignIn == nil))
    }

    private var categoryFilterBar: some View {
        let selected = store.categories.first { $0.id == store.selectedCategoryID }
        return Menu {
            Button("All topics") {
                Task { await store.loadThreads(session: currentSession(), keepCategory: false) }
            }
            ForEach(store.categories) { category in
                Button(category.name) {
                    Task {
                        await store.loadThreads(session: currentSession(), categoryID: category.id, keepCategory: false)
                    }
                }
            }
        } label: {
            Label(selected?.name ?? "All topics", systemImage: "number")
                .font(.subheadline.bold())
                .frame(minHeight: 44)
        }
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
        .pickerStyle(.menu)
        .labelsHidden()
        .frame(minHeight: 44)
    }

    @ViewBuilder
    private var threadsSection: some View {
        if store.isLoadingThreads && store.threads.isEmpty {
            Section { ProgressView("Loading discussions...") }
        } else if store.threads.isEmpty && store.error == nil {
            let filtered = !store.searchQuery.isEmpty || store.selectedCategoryID != nil
            Section {
                ContentUnavailableView {
                    Label(filtered ? "No matching threads" : "No threads yet", systemImage: "text.bubble")
                } description: {
                    Text(filtered ? "Try another topic or search." : "Be the first to share a tip or an arcade find.")
                } actions: {
                    if filtered {
                        Button("Clear filters") {
                            Task {
                                await resetFilters()
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .listRowBackground(Color.clear)
            }
        } else if !store.threads.isEmpty {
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
