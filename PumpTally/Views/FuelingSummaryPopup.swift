import SwiftUI

// MARK: - Value-type snapshot of a fueling record for the summary popup.
// Using a plain struct instead of the SwiftData model object avoids any
// issues with model faulting / context invalidation during sheet transitions.
struct FuelingSummaryData {
    let vehicleName: String
    let date: Date
    let odometer: Double
    let fuelAmount: Double
    let pricePerFuelUnit: Double
    let totalCost: Double
    let isBaseline: Bool
    let fillUpType: FillUpType
    let previousOdometer: Double
    let efficiencyRaw: Double
    let costPerDistance: Double
    let distanceDriven: Double
    let unitSystem: UnitSystem
    let metricEfficiencyFormat: MetricEfficiencyFormat

    /// Presentation consumes the committed value result, without retaining a
    /// model from the write transaction.
    init(
        record: SavedFuelingRecord,
        vehicleName: String,
        unitSystem: UnitSystem,
        metricEfficiencyFormat: MetricEfficiencyFormat = .defaultFormat
    ) {
        self.vehicleName = vehicleName
        self.date = record.values.date
        self.odometer = unitSystem.distanceValue(record.values.odometer, from: record.storageUnit)
        self.fuelAmount = unitSystem.fuelValue(record.values.fuelAmount, from: record.storageUnit)
        self.pricePerFuelUnit = unitSystem.priceValue(record.values.pricePerFuelUnit, from: record.storageUnit)
        self.totalCost = record.values.totalCost
        self.isBaseline = record.isBaseline
        self.fillUpType = record.values.fillUpType
        self.previousOdometer = unitSystem.distanceValue(record.previousOdometer, from: record.storageUnit)
        self.efficiencyRaw = unitSystem.efficiencyValue(record.efficiency, from: record.storageUnit)
        self.costPerDistance = unitSystem.costPerDistanceValue(
            record.costPerDistance, from: record.storageUnit)
        self.distanceDriven = unitSystem.distanceValue(record.distanceDriven, from: record.storageUnit)
        self.unitSystem = unitSystem
        self.metricEfficiencyFormat = metricEfficiencyFormat
    }

    var efficiencyDisplay: Double {
        unitSystem.efficiencyDisplayValue(
            from: efficiencyRaw,
            metricFormat: metricEfficiencyFormat
        )
    }

    var hasEfficiency: Bool {
        !isBaseline && fillUpType == .full && efficiencyRaw > 0
    }
}

struct FuelingSummaryPopup: View {
    let data: FuelingSummaryData

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    receipt
                    efficiency
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 24)
            }
            Divider()
            Button {
                dismiss()
            } label: {
                Text("Done")
                    .font(.appButton)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .padding(.vertical, 4)
                    .background(
                        Color(red: 0, green: 0.38, blue: 0.43),
                        in: RoundedRectangle(cornerRadius: 14))
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 10)
        }
        .background(Color(.systemGroupedBackground))
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        let layout =
            dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(LinearGradient.success)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("Fill-up Recorded!")
                    .font(.appTitle2)
                    .fontWeight(.bold)
                    .accessibilityAddTraits(.isHeader)
                Text(data.vehicleName)
                    .font(.appHeadline)
                Text(data.date.formatted(.dateTime.month(.abbreviated).day().year().hour().minute().locale(locale)))
                    .font(.appSubheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
    }

    private var receipt: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
            SummaryDetailCard(
                title: String(localized: "Total Cost"),
                value: data.totalCost.currencyFormatted(locale: locale, fractionDigits: 2),
                icon: "creditcard.fill", color: .pink
            )
            SummaryDetailCard(
                title: data.unitSystem.fuelName,
                value:
                    "\(data.fuelAmount.formatted(.number.locale(locale).precision(.fractionLength(3)))) \(data.unitSystem.fuelUnit)",
                icon: "fuelpump.fill", color: .green
            )
            SummaryDetailCard(
                title: data.unitSystem.pricePerFuelLabel,
                value: data.pricePerFuelUnit.currencyFormatted(locale: locale, fractionDigits: 3),
                icon: "tag.fill", color: .teal
            )
            if data.previousOdometer > 0 {
                SummaryDetailCard(
                    title: String(localized: "\(data.unitSystem.distanceName) Driven"),
                    value:
                        "\(data.distanceDriven.formatted(FuelingHistoryRecord.odometerStyle(locale: locale))) \(data.unitSystem.distanceUnit)",
                    icon: "road.lanes", color: .blue
                )
            } else {
                SummaryDetailCard(
                    title: String(localized: "Odometer"),
                    value:
                        "\(data.odometer.formatted(FuelingHistoryRecord.odometerStyle(locale: locale))) \(data.unitSystem.distanceUnit)",
                    icon: "speedometer", color: .blue
                )
            }
        }
    }

    @ViewBuilder
    private var efficiency: some View {
        if data.hasEfficiency {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                SummaryDetailCard(
                    title: String(localized: "Fuel Efficiency"),
                    value:
                        "\(data.efficiencyDisplay.formatted(.number.locale(locale).precision(.fractionLength(1)))) \(data.unitSystem.efficiencyUnit(for: data.metricEfficiencyFormat))",
                    icon: "gauge.with.dots.needle.67percent", color: .purple
                )
                SummaryDetailCard(
                    title: data.unitSystem.costPerDistanceLabel,
                    value: data.costPerDistance.currencyFormatted(locale: locale),
                    icon: "creditcard.circle.fill", color: .orange
                )
            }
        } else if !data.isBaseline && data.fillUpType == .partial {
            Label("Partial fill-up — efficiency may be less accurate", systemImage: "exclamationmark.triangle.fill")
                .font(.appFootnote)
                .foregroundStyle(.secondary)
        } else {
            UnavailableEfficiencyLabel(fillUpType: data.fillUpType, isBaseline: data.isBaseline)
                .font(.appFootnote)
                .foregroundStyle(.secondary)
        }
    }
}

private struct SummaryDetailCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 16))
                    .foregroundStyle(color)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.appCaption)
                    .foregroundStyle(.secondary)
            }

            Text(value)
                .font(.appTitle3)
                .fontWeight(.semibold)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

#Preview {
    let vehicle = Vehicle(name: "Test Car")
    let record = FuelingRecord(
        odometer: 12500,
        pricePerFuelUnit: 3.459,
        fuelAmount: 10.5,
        totalCost: 36.32,
        vehicle: vehicle
    )
    record.cachedPreviousOdometer = 12200
    record.cachedDistanceDriven = 300
    record.cachedEfficiency = 300.0 / 10.5
    record.cachedCostPerDistance = 36.32 / 300.0
    let previous = FuelingRecord(
        date: record.date.addingTimeInterval(-86_400), odometer: 12200,
        pricePerFuelUnit: 3.40, fuelAmount: 10, totalCost: 34, vehicle: vehicle)
    vehicle.fuelingRecords = [previous, record]
    return FuelingSummaryPopup(
        data: FuelingSummaryData(
            record: SavedFuelingRecord(record: record), vehicleName: vehicle.displayName, unitSystem: .imperial)
    )
}
