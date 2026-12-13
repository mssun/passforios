import passKit
import SwiftUI

/// Generator settings. Every change reports back so the editor can regenerate the password, as the old cells did.
struct GeneratorCard: View {
    @Binding var generator: PasswordGenerator
    let onChange: () -> Void
    let onRegenerate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("PasswordGeneratorFlavor".localize(), selection: flavor) {
                ForEach(PasswordGeneratorFlavor.allCases, id: \.self) { flavor in
                    Text(flavor.localized).tag(flavor)
                }
            }
            .pickerStyle(.segmented)

            slider("Length".localize(), value: length, range: generator.flavor.lengthLimits.min ... generator.flavor.lengthLimits.max)
            Toggle("Digits".localize(), isOn: toggle(\.useDigits))
            Toggle("VaryCases".localize(), isOn: toggle(\.varyCases))
            Toggle("SpecialSymbols".localize(), isOn: toggle(\.useSpecialSymbols))
            if generator.flavor == .random {
                slider("Groups".localize(), value: groups, range: 0 ... 6)
            }

            Button(action: onRegenerate) {
                Label("Regenerate", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassCapsule)
        }
        .padding(16)
        .glassCard()
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Int>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(value.wrappedValue))")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: Double(range.lowerBound) ... Double(range.upperBound), step: 1)
        }
    }

    private var flavor: Binding<PasswordGeneratorFlavor> {
        Binding(
            get: { generator.flavor },
            set: { newValue in
                guard generator.flavor != newValue else {
                    return
                }
                generator.flavor = newValue
                onChange()
            }
        )
    }

    private var length: Binding<Double> {
        Binding(
            get: { Double(generator.limitedLength) },
            set: { newValue in
                guard Int(newValue) != generator.length else {
                    return
                }
                generator.length = Int(newValue)
                onChange()
            }
        )
    }

    private var groups: Binding<Double> {
        Binding(
            get: { Double(generator.groups) },
            set: { newValue in
                guard Int(newValue) != generator.groups, generator.isAcceptable(groups: Int(newValue)) else {
                    return
                }
                generator.groups = Int(newValue)
                onChange()
            }
        )
    }

    private func toggle(_ keyPath: WritableKeyPath<PasswordGenerator, Bool>) -> Binding<Bool> {
        Binding(
            get: { generator[keyPath: keyPath] },
            set: { newValue in
                generator[keyPath: keyPath] = newValue
                onChange()
            }
        )
    }
}
