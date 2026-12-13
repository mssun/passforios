import SwiftUI

struct OTPRing: View {
    let remaining: Int
    let period: TimeInterval

    private var progress: Double {
        guard period > 0 else {
            return 0
        }
        return min(max(Double(remaining) / period, 0), 1)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(.quaternary, lineWidth: 4)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(remaining <= 5 ? Color.red : Color.accentColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: progress)
            Text("\(remaining)")
                .font(.caption.monospacedDigit())
        }
        .frame(width: 36, height: 36)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(remaining)")
    }
}

#Preview("OTPRing") {
    HStack(spacing: 24) {
        OTPRing(remaining: 22, period: 30)
        OTPRing(remaining: 3, period: 30)
    }
    .padding()
}
