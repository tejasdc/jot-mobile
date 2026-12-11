"""Jot's appearance at Hex's declaration and rendering seams.

Transform the base and incoming release with the same rules. The Swift
implementations live with Jot. A missing or ambiguous seam stops the merge.
"""

import re


def find_one(text, expression, rule):
    found = list(re.finditer(expression, text, re.MULTILINE))
    if len(found) != 1:
        raise ValueError(f"{rule}: expected one anchor, found {len(found)}")
    return found[0]


def rewrite(text, rule, old, new, replacement):
    """Change one old anchor, or require exactly one already-applied anchor."""
    original = list(re.finditer(old, text, re.MULTILINE))
    applied = list(re.finditer(new, text, re.MULTILINE))
    if len(original) == len(applied) == 1:
        # A broad value anchor can also match the normalized value in the same declaration.
        start, end = original[0].span()
        if start < applied[0].end() and applied[0].start() < end:
            return text
    count = len(original) + len(applied)
    if count != 1:
        raise ValueError(f"{rule}: expected one anchor, found {count}")
    if original:
        match = original[0]
        return text[:match.start()] + replacement(match) + text[match.end():]
    return text


class Source:
    def __init__(self, ios, name):
        self.path = ios / name
        self.name = name
        self.text = self.path.read_text(encoding="utf-8")

    def rename(self, keyword, existing, renamed, span=None):
        declaration = rf"^([ \t]*(?:\w+ )*{keyword} )"
        start, end = span or (0, len(self.text))
        segment = self.text[start:end]
        segment = rewrite(
            segment, f"{self.name}: {existing}",
            declaration + rf"{existing}\b", declaration + rf"{renamed}\b",
            lambda m: m[1] + renamed,
        )
        self.text = self.text[:start] + segment + self.text[end:]

    def type_span(self, name):
        pattern = rf"^(?:\w+ )*(?:struct|enum|class) {name}\b[^\n]*\{{\n[\s\S]*?^\}}"
        return find_one(self.text, pattern, f"{self.name}: {name}").span()

    def value(self, declaration, name, value, owner=None):
        start, end = self.type_span(owner) if owner else (0, len(self.text))
        segment = self.text[start:end]
        expression = rf"^([ \t]*{declaration} {name}\s*= ).*$"
        match = find_one(segment, expression, f"{self.name}: {name}")
        segment = segment[:match.start()] + match[1] + value + segment[match.end():]
        self.text = self.text[:start] + segment + self.text[end:]

    def change(self, name, old, new, replacement, owner=None):
        start, end = self.type_span(owner) if owner else (0, len(self.text))
        segment = rewrite(self.text[start:end], f"{self.name}: {name}", old, new, replacement)
        self.text = self.text[:start] + segment + self.text[end:]

    def save(self):
        if self.text != self.path.read_text(encoding="utf-8"):
            self.path.write_text(self.text, encoding="utf-8")


def capsule(ios, palette):
    keys = Source(ios, "HEXShared/FullKeyboard/HexKeyViews.swift")
    removed_at_rest = "        } else if isHighlighted {\n" in keys.text and bool(
        re.search(r"^            let fill = isWarm \? palette\.stripHexWarmPressedFill :", keys.text, re.MULTILINE)
    )
    for name, pressed in (
        ("stripHexFill", "stripHexPressedFill"), ("stripHexWarmFill", "stripHexWarmPressedFill"),
    ):
        replacement = "upstream" + name[0].upper() + name[1:]
        if removed_at_rest:
            line = f"    var {replacement}: UIColor {{ .clear }}"
            palette.change(
                f"{name} from the pressed-only capsule", rf"^(    var {pressed}: UIColor[^\n]*)$(?!\n{re.escape(line)}$)",
                rf"^{re.escape(line)}$", lambda m: m[1] + "\n" + line,
                owner="FullKeyboardPalette",
            )
        else:
            palette.rename("var", name, replacement)
    for name in ("stripHexPressedFill", "stripHexWarmPressedFill"):
        palette.rename("var", name, "upstream" + name[0].upper() + name[1:])

    call = "            let fill = palette.jotCapsuleFill(warm: isWarm, pressed: isHighlighted)"
    keys.change(
        "strip capsule",
        r"^        \} else(?: if isHighlighted)? \{\n(?:            //[^\n]*\n)?"
        r"(?:            let fill = if isWarm \{\n[\s\S]*?^            \}|"
        r"            let fill = isWarm \? palette\.stripHexWarmPressedFill[^\n]*)\n"
        r"(?=            fill\.setFill\(\))",
        rf"^{re.escape(call)}$", lambda _: "        } else {\n" + call + "\n",
        owner="HexKeyControl",
    )
    keys.save()


def marks_and_tokens(ios):
    theme = Source(ios, "HEXShared/HexTheme.swift")
    theme.rename("struct", "HexMarkView", "UpstreamHexMarkView")
    for name, value in {
        "bgDeep": "JotLedger.ink",
        "bgBase": "JotLedger.inkSoft",
        "layer01": "JotLedger.color(0x1C1C20)",
        "layer02": "JotLedger.color(0x242429)",
        "borderWeak": "JotLedger.rule",
        "textContrast": "JotLedger.ink",
        "warmMic": "JotLedger.amber",
        "warmPearl": "JotLedger.amber",
        "agentBlue": "JotLedger.color(0xD9C08A)",
    }.items():
        theme.value("static let", name, value, owner="HexTheme")
    theme.change(
        "matrix badge tint", r"^(            let tint = cooling)\s*\n\s*\?.*\n\s*:.*$",
        r"^            let tint = JotLedger\.badgeTint\(cooling: cooling\)$",
        lambda _: "            let tint = JotLedger.badgeTint(cooling: cooling)",
        owner="HexDotMatrixBadge",
    )
    theme.save()

    key = Source(ios, "HEXShared/FullKeyboard/FullKeyboardPalette.swift")
    key.rename("enum", "HexMarkPath", "UpstreamHexMarkPath")
    capsule(ios, key)
    key.change(
        "keys by appearance", r"^(    private var colors: KeyboardThemeColors\? \{ )[^\n]*\}$",
        r"^    private var colors: KeyboardThemeColors\? \{ theme\.jotColors\(isDark: isDark\) \}$",
        lambda m: m[1] + "theme.jotColors(isDark: isDark) }",
    )
    key.change(
        "warm mic mark", r"^(    var warmCore: UIColor \{ )[^\n]*\}$",
        r"^    var warmCore: UIColor \{ JotLedger\.amberUI \}$",
        lambda m: m[1] + "JotLedger.amberUI }",
    )
    key.save()

    scope = Source(ios, "HEXShared/DotScope.swift")
    for name in ("palette", "strip"):
        scope.rename("func", name, "upstream" + name.capitalize(), scope.type_span("DotScopePalette"))
    scope.save()

    for file, name in (
        ("HEXMobile/OnboardingPieces.swift", "OnboardingHexagon"),
        ("HEXMobile/SettingsComponents.swift", "SettingsSectionHeader"),
    ):
        source = Source(ios, file)
        source.rename("struct", name, "Upstream" + name)
        source.save()


def key_theme(ios):
    source = Source(ios, "HEXShared/FullKeyboard/KeyboardTheme.swift")
    for rule, anchor, addition in (
        ("case", r"    case automatic", "    case ledger"),
        ("name", r"        case \.automatic: String\(localized: \"Automatic\"\)", '        case .ledger: String(localized: "Ledger")'),
        ("colors", r"        case \.automatic: nil", "        case .ledger: KeyboardThemeColors.ledger"),
    ):
        source.change(
            f"Ledger {rule}", rf"^({anchor})$(?!\n{re.escape(addition)}$)",
            rf"^{re.escape(addition)}$", lambda m: m[1] + "\n" + addition,
            owner="KeyboardTheme",
        )
    source.change(
        "Jot color construction", r"^(    )fileprivate init\(",
        r"^    init\(", lambda m: m[1] + "init(",
        owner="KeyboardThemeColors",
    )
    source.save()

    settings = Source(ios, "HEXShared/FullKeyboard/FullKeyboardSettings.swift")
    settings.change(
        "default Ledger look", r"^(            defaults\?\.string\(forKey: Key\.keyboardTheme\)\.flatMap\(KeyboardTheme\.init\(rawValue:\)\) \?\? )\.automatic$",
        r"^            defaults\?\.string\(forKey: Key\.keyboardTheme\).*\?\? \.ledger$",
        lambda m: m[1] + ".ledger",
    )
    settings.change(
        "Ledger with Key colors off", r"^(        keyboardThemesEnabled \? keyboardTheme : )\.automatic$",
        r"^        keyboardThemesEnabled \? keyboardTheme : \.ledger$", lambda m: m[1] + ".ledger",
    )
    settings.save()


def change_line(source, name, old, new, owner):
    source.change(name, rf"^([ \t]+){old}$", rf"^[ \t]+{re.escape(new)}$",
                  lambda match: match[1] + new, owner)


def home(ios):
    source = Source(ios, "HEXMobile/ContentView.swift")
    change_line(source, "Ledger page background", r"\.background\(HexTheme\.bgDeep\.ignoresSafeArea\(\)\)",
                ".background { LedgerHomeBackground() }", "ContentView")
    for indent, condition in ((" " * 12, "showRecordingPill"), (" " * 24, "showRecordingControls")):
        source.change(
            f"{condition} wordmark",
            rf"^{indent}HexMarkView\(\n[\s\S]*?\b{condition} \?[^\n]*\n{indent}\)\n\n"
            rf'{indent}Text\("Gari"\)\n(?:{indent}    \.[^\n]+\n)+',
            rf"^{indent}JotWordmark\(\)$",
            lambda _: indent + "JotWordmark()\n", "ContentView",
        )
    for width in ("stageDoneWidth", "handoffDoneWidth"):
        source.change(
            f"{width} Done colors",
            rf"^([ \t]+)\.foregroundStyle\(HexTheme\.textBase\)\n"
            rf"(\1\.frame\(width: {width},[^\n]+\)\n)"
            r"\1\.background\([^\n]+, in: Capsule\(\)\)$",
            rf"^([ \t]+)\.foregroundStyle\(JotLedger\.ink\)\n\1\.frame\(width: {width},[^\n]+\)\n"
            r"\1\.background\(JotLedger\.amber, in: Capsule\(\)\)$",
            lambda m: f"{m[1]}.foregroundStyle(JotLedger.ink)\n{m[2]}{m[1]}.background(JotLedger.amber, in: Capsule())",
            "ContentView",
        )
    for name, old_color, placement in (
        ("primary action icon", "textMuted", r"(?=\n                        Text\(primaryActionLabel\))"),
        ("primary action label", "textBase",
         r"(?=\n                    \}\n                    \.padding\(\.horizontal, 12\)\n                    \.frame\(minWidth: idleWidth\))"),
    ):
        source.change(
            name, rf"^(                            )\.foregroundStyle\(HexTheme\.{old_color}\){placement}",
            rf"^                            \.foregroundStyle\(JotLedger\.ink\){placement}",
            lambda m: m[1] + ".foregroundStyle(JotLedger.ink)", "ContentView",
        )
    source.change(
        "primary action fill", r"(?<=\.frame\(height: stageControlHeight\)\n)"
        r"^                    \.background\(Color\.white\.opacity\([^\n]+, in: Capsule\(\)\)$",
        r"\.frame\(height: stageControlHeight\)\n                    \.background\(JotLedger\.amber, in: Capsule\(\)\)$",
        lambda _: "                    .background(JotLedger.amber, in: Capsule())", "ContentView",
    )
    source.save()

    setup = Source(ios, "HEXMobile/KeyboardSetup.swift")
    setup.change(
        "Ready label",
        r'(?<=                if stepsLeft == 0 \{\n)^                    Image\(systemName: "checkmark\.circle\.fill"\)'
        r'[\s\S]*?^                    Text\("Ready"\)\n(?:                        \.[^\n]+\n)+',
        r"^                    LedgerReadyLabel\(\)$",
        lambda _: "                    LedgerReadyLabel()\n", "SetupStatusRow",
    )
    setup.save()


def chrome(ios):
    for file, owner in (
        ("HEXMobile/SettingsComponents.swift", "SettingsToggleRow"),
        ("HEXMobile/LanguageSettingsRows.swift", "KeyboardLanguagesPage"),
        ("HEXMobile/TranslateDictationRow.swift", "TranslateDictationRow"),
    ):
        source = Source(ios, file)
        change_line(source, "switch tint", r"\.tint\(HexTheme\.\w+\)", ".tint(JotLedger.amber)", owner)
        source.save()

    model = Source(ios, "HEXMobile/KeyboardParakeetDownload.swift")
    change_line(model, "keyboard model title", r'Text\("New: [^"]+"\)',
                'Text("New: a speech model for the keyboard")', "SpeechModelHomeCard")
    model.change(
        "model card surface", r"(\.background\(\n            )Color\.white\.opacity\([^\n]+,",
        r"\.background\(\n            HexTheme\.bgBase,",
        lambda m: m[1] + "HexTheme.bgBase,", "SpeechModelHomeCard",
    )
    model.save()

    compact = Source(ios, "HEXShared/KeyboardSurface.swift")
    for name, color in (
        ("actionFill", "JotLedger.amber"),
        ("actionPressedFill", "JotLedger.color(JotLedger.amberPressedHex)"),
    ):
        change_line(compact, name, rf"var {name}: Color \{{ [^\n]+ \}}",
                    f"var {name}: Color {{ {color} }}", "KeyboardChromePalette")
    change_line(compact, "time font", r"\.font\(\.system\(size: 13, weight: \.medium\)\)",
                ".font(.system(size: 13, weight: .semibold, design: .monospaced))", "KeyboardWarmRemainingText")
    change_line(compact, "compact Gari key", r"HexMarkView\(size: 18, color: [^\n]+\)",
                "JotBarKey(model: model)", "KeyboardSurfaceView")
    compact.change(
        "compact space signature",
        r'^        Text\("space"\)\n            \.font\([^\n]+\)\n            \.foregroundStyle\(palette\.textMuted\)$',
        r"^        LedgerBarSpaceLabel\(ink: palette\.textBase, isDark: palette\.isDark\)$",
        lambda _: "        LedgerBarSpaceLabel(ink: palette.textBase, isDark: palette.isDark)", "TrackpadSpaceKey",
    )
    change_line(compact, "compact return color",
                r"guard model\.returnKey\.isAction, !isTrackpadActive else \{ return nil \}",
                "guard !isTrackpadActive else { return nil }", "KeyboardSurfaceView")
    change_line(compact, "compact disabled return color", r": \(p\.actionDisabledFill, p\.actionDisabledFill\)",
                ": (p.actionFill, p.actionFill)", "KeyboardSurfaceView")
    change_line(compact, "compact disabled return ink",
                r"if !model\.returnKeyEnabled \{ return p\.returnDisabledInk \}",
                "if !model.returnKeyEnabled { return JotLedger.ink.opacity(0.55) }", "KeyboardSurfaceView")
    change_line(compact, "compact action key ink",
                r"return model\.returnKey\.isAction \? (?:\.white|JotLedger\.ink) : p\.textBase",
                "return isTrackpadActive ? p.textBase : JotLedger.ink", "KeyboardSurfaceView")
    for label, fill in (("icon", "textMuted"), ("text", "textBase")):
        compact.change(
            f"Dictate {label} ink",
            rf"^(?=                            \.font\(\.system\(size: spec\.isDictate)[^\n]+\n"
            rf"(                            )\.foregroundStyle\(p\.{fill}\)$",
            rf"^                            \.foregroundStyle\(spec\.isDictate \? JotLedger\.ink : p\.{fill}\)$",
            lambda m: m[0][:m[0].rfind("\n") + 1] + m[1] + f".foregroundStyle(spec.isDictate ? JotLedger.ink : p.{fill})",
            owner="KeyboardSurfaceView",
        )
    compact.change(
        "Dictate capsule fill",
        r"(?<=height: spec\.isDictate \? Self\.dictateHeight : Self\.controlHeight\)\n)"
        r"^                    \.background\(p\.idleTriggerFill, in: Capsule\(\)\)$",
        r"^                    \.background\(spec\.isDictate \? JotLedger\.amber : p\.idleTriggerFill, in: Capsule\(\)\)$",
        lambda _: "                    .background(spec.isDictate ? JotLedger.amber : p.idleTriggerFill, in: Capsule())",
        owner="KeyboardSurfaceView",
    )
    compact.save()

    plane = Source(ios, "HEXShared/FullKeyboard/KeyboardKeyPlaneView.swift")
    plane.change(
        "active return key ink", r"(?<=else if activeAction \{\n)                    \.white$",
        r"else if activeAction \{\n                    palette\.actionText$",
        lambda _: "                    palette.actionText", "KeyboardKeyPlaneView",
    )
    for name, old, new in (
        ("Ledger action return", r"let isAction = returnStyle\.isAction && !hideGlyphs",
         "let isAction = (returnStyle.isAction || palette.theme == .ledger) && !hideGlyphs"),
        ("disabled Ledger return fill", r"palette\.actionDisabledFill", "palette.ledgerDisabledReturnFill"),
        ("disabled Ledger return ink", r"palette\.returnDisabledInk", "palette.ledgerDisabledReturnInk"),
    ):
        change_line(plane, name, old, new, "KeyboardKeyPlaneView")
    space = "                if showGlyphs(), palette.drawSpaceSignature(in: labelFrame, language: ledgerSpaceLanguage) { continue }"
    plane.change(
        "Ledger space signature",
        rf"(?<!{re.escape(space)}\n)^(                guard showGlyphs\(\), let spaceLabel else \{{ continue \}})$",
        rf"^{re.escape(space)}$", lambda m: space + "\n" + m[1], "KeyboardKeyPlaneView",
    )
    language = "    var ledgerSpaceLanguage: String? { didSet { if ledgerSpaceLanguage != oldValue { setNeedsDisplay() } } }"
    plane.change(
        "Ledger space language field",
        rf"^(    var spaceLabel: String\?[^\n]*)$(?!\n{re.escape(language)}$)",
        rf"^{re.escape(language)}$", lambda m: m[1] + "\n" + language, "KeyboardKeyPlaneView",
    )
    plane.save()

    keyboard = Source(ios, "HEXShared/FullKeyboard/View/FullKeyboardView.swift")
    language = "        plane.ledgerSpaceLanguage = languages.spaceLabel"
    keyboard.change(
        "Ledger bilingual space label",
        rf"^(    private func refreshSpaceLabel\(\) \{{)$(?!\n{re.escape(language)}$)",
        rf"^{re.escape(language)}$", lambda m: m[1] + "\n" + language, "FullKeyboardView",
    )
    keyboard.save()

    fixture = Source(ios, "HEXMobile/FullKeyboardSnapshotStage.swift")
    change_line(fixture, "multilingual space fixture",
                r"view\.languageOverride = FullKeyboardSnapshotStage\.layout",
                'view.languageOverride = state == "multilingual" ? nil : FullKeyboardSnapshotStage.layout',
                "FullKeyboardFixture")
    fixture.save()

    keys = Source(ios, "HEXShared/FullKeyboard/HexKeyViews.swift")
    change_line(keys, "Jot key ink", r"private var ink: UIColor \{ inStrip \? palette\.textBase : palette\.keyText \}",
                "private var ink: UIColor { inStrip ? palette.stripMarkInk : palette.keyText }", "HexKeyControl")
    for name, anchor, addition in (
        ("recording status field", "    private let well = UIView()", "    private let statusChip = LedgerRecordingStatus()"),
        ("recording status attachment", "        well.addSubview(scope)", "        statusChip.attach(to: well)"),
        ("recording status update", "        showsSpinner = phase == .starting || phase == .processing", "        statusChip.update(phase: phase)"),
        ("recording status layout", "        scope.frame = well.bounds", "        statusChip.position(rowHeight: rowH)"),
        ("recording layout invalidation", "        statusChip.update(phase: phase)", "        setNeedsLayout()"),
    ):
        keys.change(name, rf"^({re.escape(anchor)})$(?!\n{re.escape(addition)}$)",
                    rf"^{re.escape(addition)}$", lambda m: m[1] + "\n" + addition, "HexKeyRecordingPanel")
    # Gari sits on Done. The button never draws Hex's tick, so no transition can show one.
    change_line(keys, "no tick on Done", r"if let symbol \{",
                'if let symbol, symbol != "checkmark" {', "PanelKeyButton")
    amber_flag = "        let isAmber = isPrimary && !isPlain && isEnabled && palette.theme == .ledger"
    guard = "        guard let context = UIGraphicsGetCurrentContext() else { return }"
    keys.change(
        "primary action accent flag",
        rf"^({re.escape(guard)})$(?!\n(?:        //[^\n]*\n)?{re.escape(amber_flag)}$)",
        rf"^{re.escape(amber_flag)}$", lambda m: m[1] + "\n" + amber_flag, "PanelKeyButton",
    )
    for name, existing, accent in (
        ("pressed action fill", "isPlain ? palette.systemPressedFill : palette.keyPressedFill", "palette.actionPressedFill"),
        ("idle action fill", "isPrimary ? palette.keyFill : palette.functionFill", "palette.actionFill"),
        ("action ink", "onKey ? palette.keyText : palette.textBase", "JotLedger.inkUI"),
    ):
        old = re.escape(existing)
        keys.change(
            name, rf"^(.*(?:fill: |\? \()){old}(?=[,)])",
            rf"isAmber \? {re.escape(accent)} : {old}",
            lambda m: m[1] + f"isAmber ? {accent} : {existing}", "PanelKeyButton",
        )
    keys.save()

    activity = Source(ios, "HEXWidgets/HexDictationLiveActivity.swift")
    change_line(activity, "Lock Screen Activity tint", r"\.activityBackgroundTint\([^\n]+\)",
                ".activityBackgroundTint(JotLedger.ink)", "HexDictationLiveActivity")
    change_line(activity, "Lock Screen Done color", r"\.background\(HexTheme\.bgContrast, in: Capsule\(\)\)",
                ".background(JotLedger.amber, in: Capsule())", "LockScreenBanner")
    activity.save()


def transform(ios):
    marks_and_tokens(ios)
    key_theme(ios)
    home(ios)
    chrome(ios)
