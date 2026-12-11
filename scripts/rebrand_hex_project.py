"""Apply Jot's XcodeGen settings, bundled artwork, and upstream feature removals."""

import pathlib
import re
import shutil


JOT_IOS = pathlib.Path(__file__).resolve().parents[1] / "ios"
REMOVED = (
    "HEXResearch", "HEXResearchKeyboard", "HEXResearchTests", "HEXResearchUITests",
    "HEXMobile/Feedback", "HEXMobile/Feedback.xcconfig", "HEXMobile/HexLinks.swift",
    "ci_scripts", "docs/releasing.md", "docs/keyboard-research.md",
)
RESEARCH_TARGETS = ("HEXMobileResearch", "HEXKeyboardResearch", "HEXResearchTests", "HEXResearchUITests")
APP = ("targets", "HEXMobile")
KEYBOARD = ("targets", "HEXKeyboard")
WIDGETS = ("targets", "HEXWidgets")
TESTS = ("targets", "HEXMobileTests")
BASE = ("settings", "base")
PROPERTIES = ("info", "properties")
FIXTURES = {
    "tests/fixtures/vocabulary/audio/term-hex-1.wav": "fixtures/vocabulary/term-hex-1.wav",
    "tests/fixtures/hex-words": "fixtures/hex-words",
    "src/dictation/cleanup/v2/fixtures": "fixtures/cleanup/fixtures",
}


def one(text, pattern, anchor):
    matches = list(re.finditer(pattern, text, re.MULTILINE))
    if len(matches) != 1:
        raise ValueError(f"{anchor}: expected one anchor, found {len(matches)}")
    return matches[0]


def read(path):
    if not path.is_file():
        raise ValueError(f"{path}: expected file anchor")
    return path.read_text(encoding="utf-8")


def write(path, original, text):
    if text == original:
        return False
    path.write_text(text, encoding="utf-8")
    return True


def replace_span(text, match, replacement=""):
    return text[:match.start()] + replacement + text[match.end():]


def prior_comments(text, end, indent, leader):
    pattern = rf"(?:^ {{{indent}}}{re.escape(leader)}[^\n]*\n)+\Z"
    comments = re.search(pattern, text[:end], re.MULTILINE)
    return comments.start() if comments else end


class Project:
    """Edit XcodeGen's indented sections in place to preserve upstream comments and keys."""

    def __init__(self, path):
        self.path = path
        self.text = read(path)

    def section(self, keys, *, optional=False, nested=False):
        start, end = 0, len(self.text)
        for depth, key in enumerate(keys):
            segment = self.text[start:end]
            leaf = depth == len(keys) - 1
            indent = r" *" if leaf and nested else " " * (2 * depth)
            pattern = rf"^({indent})(?:- )?{re.escape(key)}:[^\n]*\n"
            matches = list(re.finditer(pattern, segment, re.MULTILINE))
            if not matches and leaf and optional:
                return None
            if len(matches) != 1:
                anchor = ".".join(keys[:depth + 1])
                raise ValueError(f"project.yml: {anchor}: expected one anchor, found {len(matches)}")
            match = matches[0]
            start, body = start + match.start(), start + match.end()
            depth_limit = len(match[1])
            following = re.search(rf"^ {{0,{depth_limit}}}[^ #\n]", self.text[body:end], re.MULTILINE)
            if following:
                end = body + following.start()
            # Leading comments and gaps belong to the next sibling.
            while end > body:
                previous = self.text.rfind("\n", body, end - 1) + 1 or body
                line = self.text[previous:end].strip()
                if line and not line.startswith("#"):
                    break
                end = previous
        return start, body, end

    def value(self, keys, *, nested=False):
        start, body, _ = self.section(keys, nested=nested)
        return self.text[start:body].partition(":")[2].strip()

    def set(self, keys, value, *, nested=False):
        start, body, _ = self.section(keys, nested=nested)
        declaration = self.text[start:body].partition(":")[0]
        self.text = self.text[:start] + f"{declaration}: {value}\n" + self.text[body:]

    def remove(self, keys, *, required, nested=False):
        section = self.section(keys, optional=not required, nested=nested)
        if section:
            start, _, end = section
            indent = len(self.text[start:]) - len(self.text[start:].lstrip(" "))
            start = prior_comments(self.text, start, indent, "#")
            self.text = self.text[:start] + self.text[end:]

    def change_body(self, keys, update, *, nested=False):
        _, body, end = self.section(keys, nested=nested)
        self.text = self.text[:body] + update(self.text[body:end]) + self.text[end:]

    def after(self, keys, addition):
        _, _, end = self.section(keys)
        self.text = self.text[:end] + addition + self.text[end:]


def app_sources(text, upstream):
    icon = r"^      - path: \.\./app/AppIcon\.icon\n(?: {8}[^\n]+\n)*"
    if upstream or re.search(icon, text, re.MULTILINE):
        text = replace_span(text, one(text, icon, "project.yml: HEXMobile sources / AppIcon.icon"))
    return text


def widget_sources(text):
    """Ledger's values, the mark's picture and its lettering, which the Live Activity draws."""
    anchor = "HEXShared/HexTheme.swift"
    for source in ("HEXShared/Jot/Ledger.swift", "HEXShared/Jot/Art/JotArt.xcassets",
                   "HEXShared/Jot/Art/gari-kannada.ttf"):
        entry = rf"^      - {re.escape(source)}$"
        if re.search(entry, text, re.MULTILINE):
            one(text, entry, f"project.yml: HEXWidgets sources / {source}")
        else:
            before = one(text, rf"^      - {re.escape(anchor)}\n", f"project.yml: HEXWidgets sources / {anchor}")
            text = text[:before.end()] + f"      - {source}\n" + text[before.end():]
        anchor = source
    return text


def test_sources(text):
    for original, local in FIXTURES.items():
        source = re.escape(f"../{original}")
        entry = one(text, rf"^      - path: (?:{source}|{re.escape(local)})$", f"project.yml: HEXMobileTests sources / {local}")
        text = replace_span(text, entry, f"      - path: {local}")
    return text


def remove_feedback_config(project, upstream):
    config = (*APP, "configFiles")
    section = project.section(config, optional=not upstream)
    if not section:
        return
    for build in ("Debug", "Release"):
        keys = (*config, build)
        found = project.section(keys, optional=not upstream)
        if found and project.value(keys) == "HEXMobile/Feedback.xcconfig":
            project.remove(keys, required=True)
        elif upstream:
            raise ValueError(f"project.yml: HEXMobile.configFiles.{build}: expected Feedback.xcconfig")
    _, start, end = project.section(config)
    if not project.text[start:end].strip():
        project.remove(config, required=True)


def remove_privacy_audit(project, upstream):
    scripts = (*APP, "postBuildScripts")
    section = project.section(scripts, optional=not upstream)
    if not section:
        return
    _, start, end = section
    existing = project.text[start:end]
    anchor = r"^      - name: Audit public privacy boundary\n"
    if not upstream and not re.search(anchor, existing, re.MULTILINE):
        return
    audit = one(existing, anchor, "project.yml: HEXMobile.postBuildScripts / Audit public privacy boundary")
    following = re.search(r"^      - ", existing[audit.end():], re.MULTILINE)
    end_audit = len(existing)
    if following:
        end_audit = prior_comments(existing, audit.end() + following.start(), 6, "#")
    start_audit = prior_comments(existing, audit.start(), 6, "#")
    remaining = existing[:start_audit] + existing[end_audit:]
    if remaining.strip():
        project.text = project.text[:start] + remaining + project.text[end:]
    else:
        project.remove(scripts, required=True)


def url_scheme(text):
    declaration = one(text, r"^( +)- (?:hex|jot)-dictation\n",
                      "project.yml: HEXMobile.info.properties.CFBundleURLSchemes / dictation")
    return replace_span(text, declaration, f"{declaration[1]}- jot-dictation\n")


def normalize_project(path):
    project = Project(path)
    original = project.text
    upstream = project.value(("options", "bundleIdPrefix")) != "com.jot.mobile"
    canonical = Project(JOT_IOS / "project.yml")

    for name in RESEARCH_TARGETS:
        project.remove(("targets", name), required=upstream)
    remove_feedback_config(project, upstream)
    remove_privacy_audit(project, upstream)
    project.remove((*APP, *PROPERTIES, "BellhopReportKey"), required=upstream)
    project.change_body((*APP, "sources"), lambda body: app_sources(body, upstream))
    project.change_body((*WIDGETS, "sources"), widget_sources)
    project.change_body((*TESTS, "sources"), test_sources)

    for keys, value in (
        (("options", "bundleIdPrefix"), "com.jot.mobile"),
        ((*BASE, "DEVELOPMENT_TEAM"), "6966SNKBNF"),
        # The bundle on disk stays Jot.app; people read CFBundleDisplayName.
        ((*APP, *BASE, "PRODUCT_NAME"), "Jot"),
        ((*APP, *BASE, "ASSETCATALOG_COMPILER_ACCENT_COLOR_NAME"), "AccentColor"),
        ((*APP, *BASE, "ASSETCATALOG_COMPILER_APPICON_NAME"), "AppIcon"),
        ((*APP, *PROPERTIES, "UILaunchScreen", "UIColorName"), "LaunchBackground"),
        ((*TESTS, *BASE, "TEST_HOST"), "$(BUILT_PRODUCTS_DIR)/Jot.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/Jot"),
    ):
        project.set(keys, value)
    for target, suffix in ((APP, ""), (KEYBOARD, ".Keyboard"), (WIDGETS, ".Widget"), (TESTS, ".Tests")):
        project.set((*target, *BASE, "PRODUCT_BUNDLE_IDENTIFIER"), f"com.jot.mobile.Jot{suffix}")
    for target, display in ((APP, "Ga·ri"), (KEYBOARD, "Gari Keyboard"), (WIDGETS, "Ga·ri")):
        project.set((*target, *PROPERTIES, "CFBundleDisplayName"), display)
        for key in ("CURRENT_PROJECT_VERSION", "MARKETING_VERSION"):
            keys = (*target, *BASE, key)
            project.set(keys, canonical.value(keys))

    for target in (APP, KEYBOARD):
        for key in ("NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription"):
            keys = (*target, *PROPERTIES, key)
            project.set(keys, re.sub(r"\b(?:Hex|Jot)\b", "Gari", project.value(keys)))
    for section, key, value in (
        ("CFBundleDocumentTypes", "CFBundleTypeName", "Gari words file"),
        ("UTExportedTypeDeclarations", "UTTypeDescription", "Gari words file"),
        ("CFBundleURLTypes", "CFBundleURLName", "com.jot.mobile.Jot.Keyboard-session"),
    ):
        project.set((*APP, *PROPERTIES, section, key), value, nested=True)
    scheme = (*APP, *PROPERTIES, "CFBundleURLTypes", "CFBundleURLSchemes")
    project.change_body(scheme, url_scheme, nested=True)

    # Jot: the app sends dictation records in a processing task (DictationUploader).
    modes = (*APP, *PROPERTIES, "UIBackgroundModes")
    project.change_body(modes, lambda body: body if "- processing\n" in body else body + "          - processing\n")
    if not project.section((*APP, *PROPERTIES, "BGTaskSchedulerPermittedIdentifiers"), optional=True):
        project.after(modes, "        BGTaskSchedulerPermittedIdentifiers:\n          - com.jot.mobile.Jot.upload-dictations\n")

    module = (*APP, *BASE, "PRODUCT_MODULE_NAME")
    if not project.section(module, optional=True):
        project.after((*APP, *BASE, "PRODUCT_NAME"), "        # The module stays HEX so Hex's tests keep importing it.\n        PRODUCT_MODULE_NAME: HEX\n")
    project.set(module, "HEX")

    for key, options in (
        ("OTHER_LDFLAGS", "-weak_framework FoundationModels"),
        ("OTHER_SWIFT_FLAGS", "-Xfrontend -disable-autolink-framework -Xfrontend FoundationModels"),
    ):
        keys = (*KEYBOARD, *BASE, key)
        if project.section(keys, optional=True):
            old = project.value(keys)
            if options not in old:
                project.set(keys, f"{old} {options}")
        else:
            anchor = "PRODUCT_NAME" if key == "OTHER_LDFLAGS" else "OTHER_LDFLAGS"
            reason = "        # Jot: My style and spoken commands use the on-device model in the keyboard too.\n" if key == "OTHER_LDFLAGS" else ""
            project.after((*KEYBOARD, *BASE, anchor), f"{reason}        {key}: $(inherited) {options}\n")

    # Jot: verification codes his server pushes reach the keyboard through this extension.
    notifications = ("targets", "HEXNotifications")
    if not project.section(notifications, optional=True):
        start, _, end = canonical.section(notifications)
        start = prior_comments(canonical.text, start, 2, "#")
        at = prior_comments(project.text, project.section(TESTS)[0], 2, "#")
        project.text = project.text[:at] + canonical.text[start:end] + project.text[at:]
        project.change_body((*APP, "dependencies"),
                            lambda body: body + "      - target: HEXNotifications\n        embed: true\n")

    header = "# Jot's iPhone app: Hex for iPhone, rebranded (see ../AGENTS.md). Target and folder\n# names stay Hex's so Hex's later fixes keep merging.\n"
    if not project.text.startswith(header):
        project.text = header + project.text
    return original, project.text, upstream


def home_links(text, upstream):
    rule = "HEXMobile/ContentView.swift: homeLinksColumn acknowledgements card"
    home = one(text, r"^    private var homeLinksColumn\b[^\n]*\{\n[\s\S]*?^    \}\n", rule)
    card_pattern = r"^            SettingsCard \{\n[\s\S]*?^            \}\n"
    cards = [card for card in re.finditer(card_pattern, home[0], re.MULTILINE)
             if "showAcknowledgements = true" in card[0]]
    if len(cards) != 1:
        raise ValueError(f"{rule}: expected one anchor, found {len(cards)}")
    card = cards[0]
    rows = card[0]
    if not upstream and not re.search(r"\b(?:HexLinks|FeedbackRow)\b", rows):
        return text

    button = r"^                Button \{\n[\s\S]*?^                \} label: \{\n[\s\S]*?^                \}\n(?: {16}\.[^\n]+\n)*"
    divider = r"\n(?:                SettingsDivider\([^\n]*\)\n\n)?"
    for name in ("privacyPolicy", "support", "appStoreReview", "site"):
        matches = [row for row in re.finditer(button, rows, re.MULTILINE) if f"HexLinks.{name}" in row[0]]
        if len(matches) != 1:
            raise ValueError(f"{rule}: HexLinks.{name}: expected one anchor, found {len(matches)}")
        row = matches[0]
        following = re.match(divider, rows[row.end():])
        end = row.end() + (following.end() if following else 0)
        rows = rows[:prior_comments(rows, row.start(), 16, "//")] + rows[end:]

    feedback = one(rows, r"^                FeedbackRow\([^\n]*\)\n" + divider, f"{rule}: FeedbackRow")
    rows = rows[:prior_comments(rows, feedback.start(), 16, "//")] + rows[feedback.end():]
    start = prior_comments(text, home.start() + card.start(), 12, "//")
    comment = (
        "            // The licence notices. Hex's privacy, support, review and desktop links are\n"
        "            // Anomaly's pages, so Jot has none of them.\n"
    )
    return text[:start] + comment + rows + text[home.start() + card.end():]


def remove_feedback(text, upstream, path):
    pattern = r"^            if Feedback\.isAvailable\s*\{\n[\s\S]*?^            \}\n"
    if not upstream and not re.search(pattern, text, re.MULTILINE):
        return text
    block = one(text, pattern, f"{path}: Feedback.isAvailable")
    start = prior_comments(text, block.start(), 12, "//")
    if text[start - 2:start] == "\n\n":
        start -= 1
    return text[:start] + text[block.end():]


def whats_new_release_span(text):
    rule = "HEXMobile/WhatsNew/WhatsNew.swift: WhatsNew.releases"
    owner = one(text, r"^enum WhatsNew\s*\{\n[\s\S]*?^\}\n", rule)
    declarations = r"^    static let releases: \[WhatsNewRelease\]\s*=\s*\[(?:\]\n|\n[\s\S]*?^    \]\n)"
    release = one(owner[0], declarations, rule)
    start = prior_comments(text, owner.start() + release.start(), 4, "///")
    return start, owner.start() + release.end()


def whats_new(text):
    start, end = whats_new_release_span(text)
    source = read(JOT_IOS / "HEXMobile/WhatsNew/WhatsNew.swift")
    source_start, source_end = whats_new_release_span(source)
    return text[:start] + source[source_start:source_end] + text[end:]


def copy_assets(ios):
    catalog = pathlib.Path("HEXMobile/Assets.xcassets")
    source = JOT_IOS / catalog
    target = ios / catalog
    for anchor in ("Contents.json", "AccentColor.colorset/Contents.json", "LaunchBackground.colorset/Contents.json"):
        if not (target / anchor).is_file():
            raise ValueError(f"{catalog / anchor}: expected asset anchor")
    assets = ("AppIcon.appiconset", "AccentColor.colorset", "LaunchBackground.colorset", "WhatsNew")
    for asset in assets:
        anchor = source / asset / "Contents.json"
        if not anchor.is_file():
            raise ValueError(f"{anchor}: expected Jot asset anchor")
    if source.resolve() == target.resolve():
        return 0
    changed = 0
    for asset in assets:
        origin = source / asset
        destination = target / asset
        wanted = {path.relative_to(origin) for path in origin.rglob("*") if path.is_file()}
        existing = {path.relative_to(destination) for path in destination.rglob("*") if path.is_file()}
        for obsolete in existing - wanted:
            path = destination / obsolete
            # Retire the upstream images as asset sets, so Xcode sees no empty sets.
            path.unlink()
            for directory in path.parents:
                if directory == destination or any(directory.iterdir()):
                    break
                directory.rmdir()
            changed += 1
        for name in wanted:
            path = destination / name
            data = (origin / name).read_bytes()
            if not path.is_file() or path.read_bytes() != data:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(data)
                changed += 1
    return changed


def upload_task_plist(text):
    """The app's Info.plist as XcodeGen writes it from project.yml, so a merge compares like with like."""
    if "BGTaskSchedulerPermittedIdentifiers" in text:
        return text
    audio = one(text, r"^\t\t<string>audio</string>\n", "HEXMobile/Info.plist: UIBackgroundModes audio")
    text = replace_span(text, audio, audio[0] + "\t\t<string>processing</string>\n")
    first = one(text, r"^\t<key>CADisableMinimumFrameDurationOnPhone</key>\n", "HEXMobile/Info.plist: first key")
    keys = "\t<key>BGTaskSchedulerPermittedIdentifiers</key>\n\t<array>\n\t\t<string>com.jot.mobile.Jot.upload-dictations</string>\n\t</array>\n"
    return replace_span(text, first, keys + first[0])


def keychain_entitlement(text, group):
    """The one keychain group of pushed codes this target joins (JotKeychainGroup)."""
    if "<key>keychain-access-groups</key>" in text:
        return text
    groups = one(text, r"^\t<key>com\.apple\.security\.application-groups</key>\n", "entitlements: app groups")
    keys = f"\t<key>keychain-access-groups</key>\n\t<array>\n\t\t<string>$(AppIdentifierPrefix)com.jot.mobile.Jot.{group}</string>\n\t</array>\n"
    return replace_span(text, groups, keys + groups[0])


def push_entitlements(text):
    """The app receives pushes and holds the keys they are sealed to."""
    text = keychain_entitlement(text, "codekeys")
    if "<key>aps-environment</key>" in text:
        return text
    keychain = one(text, r"^\t<key>keychain-access-groups</key>\n", "HEXMobile.entitlements: keychain groups")
    return replace_span(text, keychain, "\t<key>aps-environment</key>\n\t<string>development</string>\n" + keychain[0])


def transform(ios):
    """Return the number of changed files, or raise an error naming a drifted anchor."""
    project = ios / "project.yml"
    original, updated, upstream = normalize_project(project)
    edits = [(project, original, updated)]
    for name, update in (
        ("HEXMobile/ContentView.swift", lambda text: home_links(text, upstream)),
        ("HEXMobile/Settings/ExperimentsSettingsPage.swift", lambda text: remove_feedback(text, upstream, "ExperimentsSettingsPage.swift")),
        ("HEXMobile/Settings/PrivacySettingsPage.swift", lambda text: remove_feedback(text, upstream, "PrivacySettingsPage.swift")),
        ("HEXMobile/WhatsNew/WhatsNew.swift", whats_new),
        ("HEXMobile/Info.plist", upload_task_plist),
        ("HEXMobile/HEXMobile.entitlements", push_entitlements),
        ("HEXKeyboard/HEXKeyboard.entitlements", lambda text: keychain_entitlement(text, "codes")),
    ):
        path = ios / name
        original = read(path)
        edits.append((path, original, update(original)))

    expected = {path: updated for path, _, updated in edits}
    removed_references = re.compile(r"\b(?:HexLinks|FeedbackRow|FeedbackForm|Feedback\.isAvailable)\b")
    for path in (ios / "HEXMobile").rglob("*.swift"):
        if path.is_relative_to(ios / "HEXMobile/Feedback") or path == ios / "HEXMobile/HexLinks.swift":
            continue
        content = expected[path] if path in expected else read(path)
        match = removed_references.search(content)
        if match:
            raise ValueError(f"{path.relative_to(ios)}: unexpected remaining reference to {match[0]}")

    changed = copy_assets(ios)
    changed += sum(write(*edit) for edit in edits)
    for name in REMOVED:
        path = ios / name
        if path.is_dir():
            changed += sum(item.is_file() for item in path.rglob("*"))
            shutil.rmtree(path)
        elif path.is_file():
            path.unlink()
            changed += 1
    return changed
