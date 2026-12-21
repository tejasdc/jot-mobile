# Gari autofill: his saved details, one tap into any field

Status: fixed design (Dec 20, 2026), after ChatGPT Pro's critique (request 19f27368). Building.

## Why

Tejas, Dec 20 (with a picture of American Airlines' "Find your trip" form, where iOS offered only
"AutoFill Contact" on a last-name box): "I am sick and tired of autofill nonsense on the iOS app …
even if iOS doesn't recognise the field, there's an autofill button or a selection button to select
what to fill, based on whatever details I want. This information we store locally and privately. We
should also support credit cards … every single field I want, how to complete it, should be possible
for me to store and reuse in whichever field I want … one piece of information should be able to fill
multiple fields." Requirement record "Gari keyboard autofill" (list:68980373c4b67c2a).

Invariant: recognising the field is an optimisation, never a prerequisite. On the AA form, even with no
hint from Safari, his last name is two predictable taps away.

## What iOS allows (Pro's review, citing Apple docs and WebKit source)

- A keyboard reads the field's keyboard type, return key and textContentType through the text document
  proxy, plus text around the cursor and a document identifier. No label, placeholder, app or site.
- WebKit maps some HTML autocomplete values to content types (given-name, family-name, postal-code,
  email, one-time-code) but not cc-number, cc-exp, cc-csc or bday. So hints are ranking only.
- A keyboard is never used in secure fields or phone-pad fields, cannot move focus, and must not launch
  its app (App Review 4.4.1). It must stay usable without Full Access.
- Since iOS 18 an AutoFill credential provider extension can insert arbitrary user-chosen text through
  the system AutoFill menu (`ProvidesTextToInsert`, `prepareInterfaceForUserChoosingTextToInsert`,
  `completeRequest(withTextToInsert:)`), with its own UI where Face ID is supported. It works with any
  keyboard, including Apple's in fields Gari can't reach.

## Design

1. **Structured details, stored once.** Person (first, middle, last; gives first, last, full, initials),
   email, phone (gives international, national, digits only), address (gives street, unit, city, state,
   postal code, full), birth date (gives month, day, year and common formats), loyalty and traveller
   numbers, reservation codes, free-text snippets, cards (number, expiry giving MM, YY, YYYY, MM/YY,
   name on card). **CVC is never saved.** Groups ("Me", "Travel", "Amex") reference details, so editing an
   address updates every group. Edited in the Gari app, Settings › Autofill; the existing saved email
   addresses migrate in, then the old copies are removed.
2. **Two keychain groups.** Everyday details: app + keyboard + provider, WhenUnlockedThisDeviceOnly.
   Sensitive details (cards, passport, birth date and anything he marks private): app + provider only,
   WhenPasscodeSetThisDeviceOnly with biometryCurrentSet, read with a fresh Face ID each time. The keyboard
   holds only masked labels for them ("Amex ••1004"). Explicit access group on every keychain call; values
   never touch the clipboard, dictation records, typing logs, learning or the network.
3. **Keyboard: Fill.** A Fill chip in a fixed place in the strip on every text field, plus up to two
   suggestions ranked by: pinned details, strong content-type match, the open group's next item, prefix
   match on what is typed, then his usage counts (stored per detail, never host text). Sensitive details
   are never suggested automatically. Fill opens a panel in place of the keys with stable, pinnable
   places, a small suggestions area, and search typed into the panel (never into the field).
4. **Groups as a tray, not a fixed order.** Choosing a group keeps its parts in the strip while he moves
   through the form; the likely next part is emphasised, any part can be tapped, the tray clears on
   dismissal or inactivity. Gari never sends Return or Tab.
5. **Careful insertion.** Empty field: insert all. Matching typed prefix with cursor at end: insert the
   rest. Selection: replace it. Anything else: insert only on an explicit choice; never delete
   automatically. Re-read the field just before inserting.
6. **Sensitive details and secure fields: Gari in iOS AutoFill.** A new credential provider extension
   offers every saved detail through the system AutoFill menu (on any keyboard, in any field iOS allows),
   asking for Face ID before releasing a sensitive one. In the keyboard, a masked sensitive detail shows
   the one-line route: press and hold the field › AutoFill › Gari.

## How it is checked

The provider has no field identifier, and iOS may complete the fill while Apple's keyboard is
active. The keyboard does not infer provenance from the field or a timer. Typing logs may keep
text from Gari's own key input, dictation, and everyday fills. Dictation learning applies known
keyboard edits inside the dictation span. Unattributed field text is used transiently for layout,
formatting, suggestions and Rewrite. Retained context has lengths, presence or field traits,
without surrounding words. The old permanent pause marker is removed on upgrade. Card numbers
are redacted at retention boundaries, and numeric key fragments are omitted from typing logs so
separate events cannot reconstruct a card number. Private values are inserted by the provider.

Simulator on the Mac (no phone automation): the AA form structure, a native form with content types, a
card form; screenshots of the strip, panel, group tray and the AutoFill menu with Gari's picker. Tests for
ranking, representations, group tray and insertion rules; a test that the keyboard target cannot read the
sensitive group; that test secrets appear in no record, log or request. Released through the Gari release
review. Face ID inside the provider is checked on his phone in his own use.
