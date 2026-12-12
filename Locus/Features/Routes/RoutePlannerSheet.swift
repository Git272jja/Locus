import CoreLocation
import SwiftUI

struct RoutePlannerSheet: View {
    @Binding var start: CLLocationCoordinate2D?
    @Binding var end: CLLocationCoordinate2D?
    @Binding var isRouting: Bool
    /// Length of the built / drawn route in meters (0 if none) — used for the time estimate.
    var routeDistance: CLLocationDistance = 0
    var onBuild: () -> Void
    var onPlay: () -> Void
    var onImportGPX: () -> Void
    var onExportGPX: () -> Void
    var onUseDrawn: () -> Void

    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Road route") {
                    Button("Use current pin / spoof as start") {
                        start = session.simulated ?? session.pin
                    }
                    Button("Use current pin as end") {
                        end = session.pin
                    }
                    LabeledContent("Start") {
                        Text(coordText(start)).font(.caption.monospaced())
                    }
                    LabeledContent("End") {
                        Text(coordText(end)).font(.caption.monospaced())
                    }
                    Button {
                        onBuild()
                    } label: {
                        if isRouting {
                            ProgressView()
                        } else {
                            Label("Build walk/drive route on roads", systemImage: "road.lanes")
                        }
                    }
                    .disabled(isRouting)
                }

                SpeedControls(routeDistance: routeDistance)

                Section("Play / draw / GPX") {
                    Button {
                        onUseDrawn()
                    } label: {
                        Label("Use drawn path from map", systemImage: "pencil.tip")
                    }
                    Button(action: onPlay) {
                        Label("Follow route", systemImage: "play.fill")
                    }
                    Button(action: onImportGPX) {
                        Label("Import GPX", systemImage: "square.and.arrow.down")
                    }
                    Button(action: onExportGPX) {
                        Label("Export GPX", systemImage: "square.and.arrow.up")
                    }
                }

                Section {
                    Text("Routes follow Apple Maps roads/footpaths for the selected travel mode. Pick a speed above — you can change it while a route is playing.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Routes")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func coordText(_ c: CLLocationCoordinate2D?) -> String {
        guard let c else { return "—" }
        return String(format: "%.5f, %.5f", c.latitude, c.longitude)
    }
}


// MARK: - Speed selector

/// List section with the speed readout, presets, slider and unit toggle.
struct SpeedControls: View {
    @EnvironmentObject private var session: SpoofSession
    var routeDistance: CLLocationDistance = 0

    @State private var typedSpeed = ""
    @FocusState private var typing: Bool

    private var unit: SpeedUnit { session.speedUnit }

    /// Log-scale slider (0...1) so low speeds stay easy to dial in while still reaching the top.
    private var sliderBinding: Binding<Double> {
        Binding(
            get: {
                let range = unit.sliderRange
                let value = min(max(unit.fromMetersPerSecond(session.currentSpeed), range.lowerBound), range.upperBound)
                return log(value / range.lowerBound) / log(range.upperBound / range.lowerBound)
            },
            set: { t in
                let range = unit.sliderRange
                var value = range.lowerBound * pow(range.upperBound / range.lowerBound, t)
                value = value < 100 ? value.rounded() : (value / 5).rounded() * 5
                session.setCustomSpeed(unit.toMetersPerSecond(value))
            }
        )
    }

    var body: some View {
        Section("Speed") {
            HStack(alignment: .firstTextBaseline) {
                Text(unit.format(session.currentSpeed))
                    .font(.title2.weight(.bold).monospacedDigit())
                Spacer()
                Text(session.isCustomSpeed ? "Custom" : "Auto · \(session.travelMode.title)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(session.isCustomSpeed ? LocusTheme.accentSecondary : .secondary)
            }

            Slider(value: sliderBinding, in: 0...1)
                .tint(LocusTheme.accent)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("Auto", selected: !session.isCustomSpeed) {
                        session.resetSpeedToAuto()
                    }
                    ForEach(unit.presets, id: \.self) { preset in
                        let selected = session.isCustomSpeed
                            && abs(unit.fromMetersPerSecond(session.currentSpeed) - preset) < 0.5
                        chip("\(Int(preset))", selected: selected) {
                            session.setCustomSpeed(unit.toMetersPerSecond(preset))
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            HStack {
                TextField("Type any speed (\(unit.label))", text: $typedSpeed)
                    .keyboardType(.decimalPad)
                    .focused($typing)
                Button("Set") { applyTypedSpeed() }
                    .buttonStyle(.borderedProminent)
                    .tint(LocusTheme.accent)
                    .disabled(parsedTypedSpeed == nil)
            }

            Picker("Unit", selection: $session.speedUnit) {
                ForEach(SpeedUnit.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)

            Toggle("Natural speed variation", isOn: $session.speedVariation)
                .tint(LocusTheme.accent)

            if routeDistance > 20 {
                LabeledContent("Route") {
                    Text(distanceText(routeDistance))
                        .font(.callout.monospacedDigit())
                }
                LabeledContent("Estimated time") {
                    Text(durationText(routeDistance / max(0.25, session.currentSpeed)))
                        .font(.callout.monospacedDigit())
                }
            }
        }
    }

    private var parsedTypedSpeed: Double? {
        let cleaned = typedSpeed.replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespaces)
        guard let value = Double(cleaned), value > 0 else { return nil }
        return value
    }

    private func applyTypedSpeed() {
        guard let value = parsedTypedSpeed else { return }
        session.setCustomSpeed(unit.toMetersPerSecond(value))
        typedSpeed = ""
        typing = false
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? .black : .primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(selected ? LocusTheme.accent : Color.primary.opacity(0.08)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func distanceText(_ meters: CLLocationDistance) -> String {
        switch unit {
        case .kmh:
            return meters >= 1000 ? String(format: "%.2f km", meters / 1000) : "\(Int(meters)) m"
        case .mph:
            return String(format: "%.2f mi", meters / 1609.344)
        }
    }

    private func durationText(_ seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2
        return formatter.string(from: seconds) ?? "—"
    }
}

/// Standalone speed sheet opened from the bottom tray.
struct SpeedSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                SpeedControls()
                Section {
                    Text("Applies to routes and the joystick. The slider goes to 1000 km/h; type a number to go faster. Changes take effect immediately, even while a route is playing. Switching Walk / Run / Cycle / Drive returns to Auto.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Speed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
