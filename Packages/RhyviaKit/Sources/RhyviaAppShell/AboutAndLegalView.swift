import SwiftUI
import RhyviaCore
import RhyviaNetworking

public struct AboutAndLegalView: View {
    @State private var searchQuery = ""
    @State private var selectedNotice: OpenSourceNotice?
    @State private var showRhyviaNotice = false

    private let environment: RhyviaEnvironment
    private let appVersion: String

    public init(environment: RhyviaEnvironment, appVersion: String) {
        self.environment = environment
        self.appVersion = appVersion
    }

    private var filteredNotices: [OpenSourceNotice] {
        OpenSourceNoticesCatalog.search(searchQuery)
    }

    public var body: some View {
        Form {
            buildInfoSection
            legalAndSupportSection
            readinessDisclosuresSection
            openSourceNoticesSection
        }
        .sheet(isPresented: $showRhyviaNotice) {
            noticeReaderSheet(
                title: "RHYVIA Apple NOTICE & Apache-2.0",
                bodyText: OpenSourceNoticesCatalog.rhyviaNoticeText
                    + "\n\n---\n\n"
                    + OpenSourceNoticesCatalog.licenseFullText(for: "Apache-2.0")
            )
        }
        .sheet(item: $selectedNotice) { notice in
            noticeReaderSheet(
                title: "\(notice.name) (\(notice.spdxLicense))",
                bodyText: formattedNoticeBody(notice)
            )
        }
    }

    private var buildInfoSection: some View {
        Section("RHYVIA Apple") {
            LabeledContent("Version", value: appVersion)
            LabeledContent("Environment", value: environment.name)
            LabeledContent("Origin", value: environment.webOrigin)
        }
    }

    private var legalAndSupportSection: some View {
        Section("Policies & Support") {
            if let privacyURL = environment.privacyPolicyURL {
                Link("Privacy Policy", destination: privacyURL)
            }
            if let termsURL = environment.termsOfServiceURL {
                Link("Terms of Service", destination: termsURL)
            }
            if let deleteURL = environment.accountDeletionURL {
                Link("Account Deletion & Data Info", destination: deleteURL)
            }
            if environment.hasConfiguredSupport {
                if let supportURL = environment.validatedSupportURL {
                    Link("Support Portal", destination: supportURL)
                }
                if let supportEmail = environment.validatedSupportEmail {
                    LabeledContent("Support Email", value: supportEmail)
                }
            } else {
                Text(
                    "Support channel pending configuration: no dedicated support email or help "
                        + "portal is configured for this pre-release build yet."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if let repoURL = URL(string: OpenSourceNoticesCatalog.rhyviaAppleRepoURL) {
                Link("View Apple Source Repository", destination: repoURL)
            }
        }
    }

    private var readinessDisclosuresSection: some View {
        Section("Pre-Release Readiness Notes") {
            Text(
                "Push notifications: APNs token lifecycle UI is implemented, while live APNs "
                    + "delivery remains disabled until aps-environment and credentials are provisioned."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            Text(
                "Moderation: All permissions are enforced server-side. Initial forum pin/lock/hide "
                    + "controls are restricted to administrators."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            Text(
                "Diagnostics: Zero third-party crash-reporting, advertising, or tracking SDKs "
                    + "are embedded in this application."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var openSourceNoticesSection: some View {
        Section("Open-Source Notices (\(filteredNotices.count))") {
            Button("Read RHYVIA NOTICE & Apache-2.0 License") {
                showRhyviaNotice = true
            }
            TextField("Search packages or licenses", text: $searchQuery)
                .accessibilityLabel("Search open-source packages or licenses")
            ForEach(filteredNotices) { notice in
                Button {
                    selectedNotice = notice
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(notice.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("\(notice.packageIdentity) · \(notice.version)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                        Text("\(notice.spdxLicense) · \(notice.relationship)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func formattedNoticeBody(_ notice: OpenSourceNotice) -> String {
        [
            "Package: \(notice.packageIdentity)",
            "Version: \(notice.version)",
            "License: \(notice.spdxLicense)",
            "Relationship: \(notice.relationship)",
            "Source: \(notice.sourceURL)",
            "",
            notice.notes,
            "",
            "---",
            "",
            OpenSourceNoticesCatalog.licenseFullText(for: notice.spdxLicense)
        ].joined(separator: "\n")
    }

    private func noticeReaderSheet(title: String, bodyText: String) -> some View {
        NavigationStack {
            ScrollView {
                Text(bodyText)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        showRhyviaNotice = false
                        selectedNotice = nil
                    }
                }
            }
        }
    }
}
