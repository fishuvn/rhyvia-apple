import SwiftUI
import RhyviaCore

public struct VenueFreshnessRowsView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let verifiedAt: String?
    private let inventoryConfirmedAt: String?

    public init(verifiedAt: String?, inventoryConfirmedAt: String?) {
        self.verifiedAt = verifiedAt
        self.inventoryConfirmedAt = inventoryConfirmedAt
    }

    public var body: some View {
        let verifiedText = VenueDiscoveryGeometry.formatFreshnessTimestamp(verifiedAt)
        let confirmedText = VenueDiscoveryGeometry.formatFreshnessTimestamp(inventoryConfirmedAt)
        VStack(alignment: .leading, spacing: 4) {
            freshnessRow(label: "Moderator verified", value: verifiedText ?? "Not yet verified")
            freshnessRow(label: "Inventory confirmed", value: confirmedText ?? "Unconfirmed")
        }
    }

    @ViewBuilder
    private func freshnessRow(label: String, value: String) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(value)
                        .font(.caption.monospacedDigit().weight(.medium))
                }
            } else {
                HStack {
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(value)
                        .font(.caption.monospacedDigit().weight(.medium))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
