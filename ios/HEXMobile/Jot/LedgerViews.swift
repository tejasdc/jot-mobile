import SwiftUI

struct LedgerHomeBackground: View {
    var body: some View {
        ZStack {
            HexTheme.bgDeep
            JotLedgerRules()
        }
        .ignoresSafeArea()
    }
}

struct LedgerReadyLabel: View {
    var body: some View {
        Text("Ready")
            .textCase(.uppercase)
            .font(JotLedger.labelFont(11))
            .tracking(2)
            .foregroundStyle(HexTheme.textMuted)
    }
}

struct LedgerOnboardingDemoKey: View {
    let isActive: Bool

    var body: some View {
        HexMarkView(
            size: 16,
            color: isActive ? JotLedger.ink : HexTheme.textBase,
            coreColor: isActive ? JotLedger.ink : nil
        )
        .frame(width: 34, height: 30)
        .background(isActive ? JotLedger.amber : Color.white.opacity(0.09), in: Capsule())
    }
}

struct OnboardingHexagon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(
            center: CGPoint(x: rect.midX, y: rect.midY),
            radius: min(rect.width, rect.height) / 2,
            startAngle: .degrees(-90), endAngle: .degrees(270), clockwise: false
        )
        return path
    }
}

struct SettingsSectionHeader: View {
    let title: LocalizedStringKey

    var body: some View {
        // Ledger labels: monospaced tracked capitals.
        Text(title)
            .textCase(.uppercase)
            .font(JotLedger.labelFont(11))
            .tracking(2)
            .foregroundStyle(HexTheme.textMuted)
            .padding(.leading, 16)
            .padding(.top, 12)
    }
}
