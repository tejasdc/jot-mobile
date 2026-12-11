"""Ledger styling at Hex's system, onboarding, and keyboard menu seams."""

import re

from rebrand_hex_ledger import Source


def replace(source, rule, old, new, owner):
    source.change(rule, rf"^{re.escape(old)}$", rf"^{re.escape(new)}$", lambda _: new, owner)


def controls_and_shortcuts(ios):
    control = Source(ios, "HEXWidgets/HexDictationControl.swift")
    replace(control, "Dictate control symbol and tint",
            '                Label("Dictate", systemImage: "mic.fill")\n'
            '                Text("Ga·ri")\n'
            '            }',
            '                Label("Dictate", systemImage: "waveform.badge.mic")\n'
            '                Text("Ga·ri")\n'
            '            }\n'
            '            .tint(JotLedger.amber)',
            "HexDictationControl")
    control.save()

    shortcuts = Source(ios, "HEXMobile/HexIntents.swift")
    replace(shortcuts, "Dictate shortcut symbol",
            '            systemImageName: "mic.fill"',
            '            systemImageName: "waveform.badge.mic"',
            "HexShortcutsProvider")
    replace(shortcuts, "Shortcut tile color",
            '    static var appShortcuts: [AppShortcut] {',
            '    static var shortcutTileColor: ShortcutTileColor { .orange }\n\n'
            '    static var appShortcuts: [AppShortcut] {',
            "HexShortcutsProvider")
    shortcuts.save()


def live_activity(ios):
    activity = Source(ios, "HEXWidgets/HexDictationLiveActivity.swift")
    for rule, old, new in (
        ("Compact leading mark",
         '                HexDotMatrixBadge(columns: 9, rows: 5, pitch: 2.2, cooling: isCooling)',
         '                HexMarkView(size: 18)'),
        ("Compact timer",
         '                        .font(.system(size: 13, weight: .semibold))\n'
         '                        .monospacedDigit()\n'
         '                        .foregroundStyle(HexTheme.warmPearl)',
         '                        .font(.system(size: 13, weight: .semibold, design: .monospaced))\n'
         '                        .foregroundStyle(JotLedger.amber)'),
        ("Minimal mark",
         '                HexDotMatrixBadge(columns: 7, rows: 5, pitch: 2.1, cooling: isCooling)',
         '                HexMarkView(\n'
         '                    size: 18,\n'
         '                    color: isCooling ? HexTheme.textMuted : HexTheme.textBase,\n'
         '                    coreColor: isRecording ? .red : nil\n'
         '                )'),
        ("Dynamic Island keyline",
         '            .keylineTint(isRecording ? HexTheme.warmPearl : HexTheme.agentBlue)',
         '            .keylineTint(JotLedger.amber)'),
    ):
        replace(activity, rule, old, new, "HexDictationLiveActivity")
    replace(activity, "Expanded and Lock Screen status",
            '                HexDotMatrixBadge(\n'
            '                    columns: activeStage == .recording ? 25 : 19,\n'
            '                    rows: 7,\n'
            '                    pitch: 2.5,\n'
            '                    cooling: activeStage == .transcribing\n'
            '                )',
            '                LedgerLiveActivityStatus(isRecording: activeStage == .recording)',
            "LockScreenBanner")
    replace(activity, "Expanded and Lock Screen timer",
            '                        .font(.system(size: 13, weight: .semibold))\n'
            '                        .monospacedDigit()\n'
            '                        .foregroundStyle(HexTheme.textMuted)',
            '                        .font(.system(size: 13, weight: .semibold, design: .monospaced))\n'
            '                        .foregroundStyle(JotLedger.amber)',
            "LockScreenBanner")
    activity.save()


def onboarding(ios):
    pages = Source(ios, "HEXMobile/Onboarding.swift")
    replace(pages, "Ruled onboarding page",
            '        .frame(maxWidth: .infinity, maxHeight: .infinity)\n'
            '        .environment(\\.onboardingPillSpace, reduceMotion ? nil : pillSpace)',
            '        .frame(maxWidth: .infinity, maxHeight: .infinity)\n'
            '        .background { LedgerHomeBackground() }\n'
            '        .environment(\\.onboardingPillSpace, reduceMotion ? nil : pillSpace)',
            "OnboardingView")
    replace(pages, "Demo's active Jot key",
            '                HexMarkView(size: 16, color: beat == 1 || beat == 2 ? HexTheme.textContrast : HexTheme.textBase)\n'
            '                    .frame(width: 34, height: 30)\n'
            '                    .background(beat == 1 || beat == 2 ? HexTheme.bgContrast : Color.white.opacity(0.09), in: Capsule())',
            '                LedgerOnboardingDemoKey(isActive: beat == 1 || beat == 2)',
            "OnboardingDemoPage")
    pages.save()

    pieces = Source(ios, "HEXMobile/OnboardingPieces.swift")
    replace(pieces, "Model download ring",
            '                    .stroke(model.isReady ? HexTheme.success : HexTheme.textBase, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))',
            '                    .stroke(model.isReady ? HexTheme.success : JotLedger.amber, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))',
            "OnboardingProgressPill")
    replace(pieces, "Model download status typography",
            '                        .monospacedDigit()\n'
            '                }\n'
            '            }\n'
            '            .foregroundStyle(large ? HexTheme.textBase : HexTheme.textMuted)',
            '                }\n'
            '            }\n'
            '            .textCase(.uppercase)\n'
            '            .font(JotLedger.labelFont(large ? 13 : 11))\n'
            '            .tracking(1)\n'
            '            .foregroundStyle(large ? HexTheme.textBase : HexTheme.textMuted)',
            "OnboardingProgressPill")
    replace(pieces, "Onboarding primary action",
            '                .background(enabled ? HexTheme.bgContrast : Color.white.opacity(0.07), in: Capsule())',
            '                .background(enabled ? JotLedger.amber : JotLedger.rule, in: Capsule())',
            "OnboardingPrimaryButton")
    pieces.save()


def keyboard_menu(ios):
    menu = Source(ios, "HEXShared/FullKeyboard/HexKeyViews.swift")
    for rule, old, new in (
        ("Jot menu surface", '        panel.backgroundColor = palette.popupFill',
         '        panel.backgroundColor = palette.jotMenuBackground'),
        ("Jot menu selection",
         "                // The menu is on the system look, so its pressed row is the system's grey.\n"
         '                let fill = activeHover ? palette.systemPressedFill : palette.selectFill',
         '                let fill = palette.jotMenuRowFill(isPressed: activeHover)'),
        ("Jot menu checkmark",
         '                    .withTintColor(chevron ? palette.textMuted : ink, renderingMode: .alwaysOriginal) {',
         '                    .withTintColor(chevron ? palette.textMuted : palette.jotMenuCheckmark, renderingMode: .alwaysOriginal) {'),
    ):
        replace(menu, rule, old, new, "HexStyleMenuView")
    menu.save()

    compact = Source(ios, "HEXShared/KeyboardSurface.swift")
    def style_selection(fill):
        return (rf"^[ \t]+{re.escape(fill)}\n"
                r"[ \t]+\}\n[ \t]+\.buttonStyle\(TopBarChipButtonStyle\(\n"
                r"[ \t]+leadingHitInset: candidate == firstStyle")

    old_fill = '.background(active ? p.chipActiveFill : p.chipIdleFill, in: Capsule())'
    new_fill = old_fill.replace('p.chipActiveFill', 'JotLedger.menuSelection')
    compact.change("Compact style selection", style_selection(old_fill), style_selection(new_fill),
                   lambda m: m[0].replace(old_fill, new_fill), "KeyboardSurfaceView")
    for rule, next_lines in (
        ("Compact translation selection", '        }\n'
         '        .buttonStyle(TopBarChipButtonStyle())\n'
         '        .accessibilityLabel(title)'),
        ("Compact language selection", '        }\n'
         '        .buttonStyle(TopBarChipButtonStyle())\n'
         '        .simultaneousGesture('),
    ):
        replace(compact, rule, '                ' + old_fill + '\n' + next_lines,
                '                ' + new_fill + '\n' + next_lines,
                "KeyboardSurfaceView")
    compact.save()


def transform(ios):
    controls_and_shortcuts(ios)
    live_activity(ios)
    onboarding(ios)
    keyboard_menu(ios)
