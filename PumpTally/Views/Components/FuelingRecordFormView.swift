import SwiftUI
import UIKit

struct FuelingRecordFormView: View {
    let vehicleName: String
    let metricEfficiencyFormat: MetricEfficiencyFormat
    @Binding var draft: FuelingRecordDraft
    let validation: OdometerChronologyValidation?
    let preview: FuelingRecordPreview?
    let canSave: Bool
    let save: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var odometerWidth = 120.0
    @ScaledMetric(relativeTo: .body) private var odometerHeight = 22.0
    @FocusState private var nativeFocus: Field?
    @State private var numericFocus: FuelingRecordDraft.Field?

    private enum Field: Hashable {
        case odometer, fuel(FuelingRecordDraft.Field), notes
    }

    private static let fuelingFields: [FuelingRecordDraft.Field] = [.pricePerFuelUnit, .fuelAmount, .totalCost]
    private static let entryOrder: [Field] = [.odometer] + fuelingFields.map(Field.fuel)
    private var unitSystem: UnitSystem { draft.inputUnit }

    private var previewEfficiency: Double? {
        preview?.efficiency.map {
            unitSystem.efficiencyDisplayValue(from: $0, metricFormat: metricEfficiencyFormat)
        }
    }

    var body: some View {
        ScrollViewReader { scroll in
            Form {
                dateSection
                odometerSection
                fuelSection(scroll: scroll)
                previewSection
                fillUpTypeSection
                notesSection
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                guard nativeFocus == .odometer, !dynamicTypeSize.isAccessibilitySize,
                    let lastFuelField = Self.fuelingFields.last
                else { return }
                scroll.scrollTo(Field.fuel(lastFuelField), anchor: .bottom)
            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    if let nativeFocus {
                        let action = keyboardAction(after: nativeFocus, scroll: scroll)
                        Button(action.title, action: action.perform)
                            .accessibilityIdentifier(FuelingKeyboardAction.accessibilityIdentifier)
                            .disabled(!action.isEnabled)
                    }
                    Spacer()
                    if #available(iOS 26.0, *) {
                        Button(role: .confirm, action: dismissNativeKeyboard)
                    } else {
                        Button("Done", action: dismissNativeKeyboard)
                    }
                }
            }
        }
    }

    private func keyboardAction(after field: Field, scroll: ScrollViewProxy) -> FuelingKeyboardAction {
        if !canSave {
            let order = Self.entryOrder
            let start = order.firstIndex(of: field).map { $0 + 1 } ?? 0
            if let next = (order.dropFirst(start) + order.prefix(start)).first(where: {
                $0 != field && needsInput($0)
            }) {
                return FuelingKeyboardAction(title: String(localized: "Next"), isEnabled: true) {
                    scroll.scrollTo(next)
                    switch next {
                    case .fuel(let numericField): numericFocus = numericField
                    case .odometer, .notes: nativeFocus = next
                    }
                }
            }
        }
        return FuelingKeyboardAction(title: String(localized: "Save Record"), isEnabled: canSave, perform: save)
    }

    private func needsInput(_ field: Field) -> Bool {
        switch field {
        case .odometer: validation?.isValid != true
        case .fuel(.fuelAmount): draft.fuelAmount <= 0
        case .fuel(let numericField): draft.input(for: numericField) == nil
        case .notes: false
        }
    }

    private func dismissNativeKeyboard() {
        nativeFocus = nil
        hideKeyboard()
    }

    // MARK: - Date Section

    private var dateSection: some View {
        Section {
            LabeledContent("Vehicle", value: vehicleName)
                .font(.appBody)
            DatePicker("Date & Time", selection: $draft.date, in: ...Date())
                .font(.appBody)
        }
    }

    // MARK: - Odometer Section

    private var odometerSection: some View {
        Section {
            inputRow(for: .odometer, focus: { nativeFocus = .odometer }) {
                Text("Odometer Reading")
            } input: {
                TextField(
                    "", text: $draft.odometerString,
                    prompt: nativeFocus == .odometer ? nil : Text("—").foregroundStyle(.secondary)
                )
                    .accessibilityIdentifier("fueling.odometer")
                .accessibilityLabel("Odometer Reading (\(unitSystem.distanceName))")
                .focused($nativeFocus, equals: .odometer)
                    .keyboardType(.decimalPad)
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.trailing)
                .frame(
                    width: dynamicTypeSize.isAccessibilitySize ? nil : odometerWidth,
                    height: max(44, odometerHeight))
                Text(unitSystem.distanceUnit)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        } footer: {
            if nativeFocus != .odometer, !draft.odometerString.isEmpty, let issue = validation?.issue {
                odometerValidationMessage(for: issue)
                    .foregroundStyle(.red)
            } else if let previous = validation?.neighbors.predecessor {
                Text("Previous reading: \(displayedReading(previous)) \(unitSystem.distanceUnit)")
            }
        }
    }

    private func displayedReading(_ reading: OdometerReadingSnapshot) -> String {
        unitSystem.distanceValue(reading.odometer, from: draft.storageUnit)
            .formatted(.number.locale(locale).precision(.fractionLength(0...2)))
    }

    @ViewBuilder
    private func odometerValidationMessage(for issue: OdometerChronologyIssue) -> some View {
        switch issue {
        case .invalidReading:
            Text("Odometer must be greater than zero.")
        case .notGreaterThanPredecessor(let predecessor):
            Text(
                "Odometer must be greater than the previous reading (\(displayedReading(predecessor)) \(unitSystem.distanceUnit))."
            )
        case .notLessThanSuccessor(let successor):
            Text(
                "Odometer must be less than the next reading (\(displayedReading(successor)) \(unitSystem.distanceUnit))."
            )
        }
    }

    // MARK: - Fuel Section

    private func fuelSection(scroll: ScrollViewProxy) -> some View {
        Section {
            ForEach(Self.fuelingFields, id: \.self) { field in
                fuelRow(for: field, scroll: scroll)
            }
        } header: {
            Text("Fuel Details")
                .font(.appCaption)
        } footer: {
            Text("Enter any 2 fields and the third will be calculated automatically")
                .font(.appCaption)
        }
    }

    private func fuelRow(for field: FuelingRecordDraft.Field, scroll: ScrollViewProxy) -> some View {
        let isCalculated = draft.calculatedValueField == field
        let currency = field == .fuelAmount ? nil : locale.displayCurrencySymbol
        let title: String
        let identifier: String
        switch field {
        case .totalCost:
            title = String(localized: "Total Cost")
            identifier = "fueling.cost"
        case .fuelAmount:
            title = unitSystem.fuelName
            identifier = "fueling.fuel"
        case .pricePerFuelUnit:
            title = isCalculated ? effectivePriceLabel : unitSystem.pricePerFuelLabel
            identifier = "fueling.price"
        }
        let name = currency.map { "\(title) (\($0))" } ?? title
        return inputRow(for: .fuel(field), focus: { numericFocus = field }) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                if isCalculated {
                    Text("Calculated")
                        .font(.appCaption)
                        .foregroundStyle(.secondary)
                }
            }
        } input: {
            CurrencyInputField(
                value: Binding(get: { draft.input(for: field) }, set: { draft.edit(field, input: $0) }),
                decimalPlaces: field.decimalPlaces,
                accessibilityIdentifier: identifier,
                accessibilityLabel: isCalculated ? String(localized: "\(name), calculated") : name,
                isFocused: Binding(
                    get: { numericFocus == field },
                    set: { focused in
                        if focused { numericFocus = field } else if numericFocus == field { numericFocus = nil }
                    }),
                keyboardAction: keyboardAction(after: .fuel(field), scroll: scroll)
            )
            if field == .fuelAmount {
                Text(unitSystem.fuelUnit)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
    }

    private var effectivePriceLabel: String {
        switch unitSystem {
        case .imperial: String(localized: "Effective Price per Gallon")
        case .metric: String(localized: "Effective Price per Liter")
        }
    }

    private func inputRow<Label: View, Input: View>(
        for field: Field, focus: @escaping () -> Void,
        @ViewBuilder label: () -> Label, @ViewBuilder input: () -> Input
    ) -> some View {
        let layout =
            dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout())
        return layout {
            label()
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
            HStack(spacing: 4, content: input)
        }
        .font(.appBody)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 4)
        .background {
            Color.clear.contentShape(Rectangle()).onTapGesture(perform: focus)
        }
        .listRowInsets(EdgeInsets())
        .id(field)
    }

    // MARK: - Preview Section

    @ViewBuilder
    private var previewSection: some View {
        if let preview {
            Section {
                HStack {
                    Image(systemName: "road.lanes")
                        .foregroundStyle(.teal)
                        .accessibilityHidden(true)
                    Text("\(unitSystem.distanceName) This Trip")
                        .font(.appBody)
                    Spacer()
                    Text(preview.distanceDriven.formatted(.number.locale(locale).precision(.fractionLength(0))))
                        .font(.appBody)
                        .fontWeight(.semibold)
                        .foregroundStyle(.teal)
                }
                if let efficiency = previewEfficiency {
                    HStack {
                        Image(systemName: "gauge.with.dots.needle.67percent")
                            .foregroundColor(.purple)
                        Text("Estimated \(unitSystem.efficiencyUnit(for: metricEfficiencyFormat))")
                            .font(.appBody)
                        Spacer()
                        Text("\(efficiency.formatted(.number.precision(.fractionLength(1)))) \(unitSystem.efficiencyUnit(for: metricEfficiencyFormat))")
                            .font(.appBody)
                            .fontWeight(.semibold)
                            .foregroundColor(.purple)
                    }
                }

                if let cpd = preview.costPerDistance {
                    HStack {
                        Image(systemName: "creditcard.circle")
                            .foregroundColor(.orange)
                        Text(unitSystem.costPerDistanceLabel)
                            .font(.appBody)
                        Spacer()
                        Text(cpd.currencyFormatted(locale: locale))
                            .font(.appBody)
                            .fontWeight(.semibold)
                            .foregroundColor(.orange)
                    }
                }
            } header: {
                Text("Preview")
                    .font(.appCaption)
            }
        }
    }

    // MARK: - Fill-Up Type Section

    private var fillUpTypeSection: some View {
        Section {
            Picker("Fill-up Type", selection: $draft.fillUpType) {
                ForEach(FillUpType.allCases, id: \.self) { type in
                    HStack {
                        Image(systemName: type.icon)
                            .foregroundColor(type.color)
                        Text(type.displayName)
                    }
                    .tag(type)
                }
            }
            .font(.appBody)
            .pickerStyle(.menu)
        } footer: {
            Text(draft.fillUpType.description)
                .font(.appCaption)
        }
    }

    // MARK: - Notes Section

    private var notesSection: some View {
        Section {
            TextField("Add notes (optional)", text: $draft.notes, axis: .vertical)
                .accessibilityIdentifier("fueling.notes")
                .focused($nativeFocus, equals: .notes)
                .font(.appBody)
                .lineLimit(3...6)
        } header: {
            Text("Notes")
                .font(.appCaption)
        }
    }

}
