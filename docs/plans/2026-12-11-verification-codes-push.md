# Verification codes pushed to the Jot keyboard

Status 2026-12-11: server (thnkr.ing request 00791526) and Jot (requests f25d70f5 + dfc6e735) in progress; the Mac Messages relay is dispatched after the server contract exists (the first Mac worker declined before pairing and sealing were designed).

# Jot verification codes: push design (fixed by Tejas, 2026-12-11)

His words (request 7bbf0f12, 07:33 UTC): "there is no way for you to note that a code box is open ... This has to be a poll, not a poll mechanism. This has to be a push mechanism. We need to set up email, like, you know, filters for ... code ... emails, or even messages on my iMessage ... all the messages and all the ... codes should appear here, uh, because this is piping through to my keyboard. This is not going to any agent. So it should be securely piped from my iMessage on my laptop, MacBook or even my Gmail from the server, and every time there's a code ... comes through, you push that through."
Earlier (dab34cd2): "I want the same functionality that we already have with iMessage ... If a code comes into my iMessage, it shows me the code ... I want that feature."

The earlier design (keyboard asks a server door when it appears; detecting a code box) is REJECTED. Nothing on the phone polls; nothing guesses whether a code box is open.

## Example
Google emails him "Your code is 482913".
1. Server: thnkr.ing's Gmail connection learns of the new mail by push (Gmail watch / its existing change notification, not a timer if at all avoidable). A deterministic filter (the existing code classifier, no model, no agent) pulls out 482913 and a short sender label "Google".
2. Mac: Concierge's existing Messages reader (the one that already withholds one-time codes from agents) sees a texted code and hands {code, sender label, arrived at} to the server over an authenticated write-only endpoint. Same path from then on.
3. Server sends an Apple push to every registered Jot install: visible alert "Google: 482913" with mutable-content and the code in the payload. Expiry ~10 minutes (apns-expiration).
4. On the iPhone, Jot's Notification Service Extension (runs even when Jot is closed) writes {code, label, arrivedAt} into the shared keychain group (see F), then posts a Darwin notification.
5. The Jot keyboard, whenever on screen, shows "482913 · Google" in Hex's strip-offer slot for 10 minutes after arrival; if already open, the Darwin notification makes the chip appear immediately. One tap types the code and clears the chip. Reads are local file reads only.

## Rules
- All codes go to his keyboard, including bank/Google/Apple ones (parity with Apple's keyboard). The decisions agents-never-see-login-codes / codes-hidden-only-for-money-and-identity govern AGENT reads; this pipe must keep codes away from agents: no storage in thnkr.ing's database, search, logs, Inbox, transcripts or agent-readable files beyond what the in-flight send needs; logs carry sender label, time and delivery outcome, never the code.
- Pushes go only to Jot device tokens registered by his own Jot app (authenticated with Jot's existing thnkr.ing credential).
- No model, no agent anywhere on the path.
## Design changes after the server review (2026-12-11, by the Jot lead, concierge:11504)

Your stop was right on both points. Resolutions:

A. Pairing: who receives codes. Registration never rests on the shared dictation credential.
   - In Jot's Settings, "Get my codes on this keyboard" generates a per-device X25519 keypair. The private key stays in the keychain, shared with the notification extension through a keychain access group. Jot then opens a thnkr.ing pairing page in ASWebAuthenticationSession; his existing thnkr.ing sign-in is the authority. The page shows "Send your verification codes to Jot on this iPhone?" with Approve. On Approve, the server binds {device public key, APNs token, environment} to him and returns a revocable per-device key id.
   - Token refresh is signed with the device key. A new token presented with only the upload credential is refused.
   - thnkr.ing Settings lists paired Jot devices with Remove.
B. No code on the lock screen or in transit in the clear. The server seals {code, label, arrivedAt} to the device public key (X25519 + HKDF + ChaCha20-Poly1305, CryptoKit-compatible; or HPKE if both sides support it). It puts only the ciphertext in the payload (jotCodeSealed). The visible alert is "Code from <label>, ready on your Jot keyboard", never the code. The extension decrypts and writes to the shared keychain group (see F). Apple, logs and previews never see the code.
C. Mail sources by push: Gmail (tejastej.dc@gmail.com) through users.watch to Cloud Pub/Sub, renewed before expiry, using a streaming pull subscription if thnkr.ing has no public push endpoint for it. chann.app (iCloud) through IMAP IDLE. History polling stays only as a catch-up after a reconnect.
D. Tejas's added acceptance (request a63ef5dd, his words: "search through all of the different codes that we received, and our filter actually correctly recognizes and ... triggers this for every single code ... across iMessage and Gmail"):
   - Recall check: a deterministic script runs the filter over all of his mail in both accounts (server) and his Messages history (Mac worker, its own script). Every message that looks code-like is a candidate by a broad, separate rule: digits of 4 to 8 characters near code, verification, OTP, passcode or one-time, in any language Apple's keyboard supports. The script reports per sender: candidates, caught, missed, and false positives by sender label. It never prints, stores or returns a code value or message body, so no agent sees one. Misses get fixed until recall is 100% on real senders, or each remaining miss is named with its reason.
   - End to end: a code emailed to each account from a test sender, and one texted, each produce one sealed push to the paired device within seconds.
E. Approval cannot come from an agent. The pairing page requires fresh user verification on his own device: thnkr.ing's passkey or device-key sign-in with Face ID, not a session cookie or any agent entrance. An agent holding thnkr.ing access therefore cannot pair a device and redirect his codes. Every pairing and removal is posted to his Timeline.

Why this is in scope: Tejas asked for it in his own words (above). The decision codes-hidden-only-for-money-and-identity limits what agents can see. This pipe gives agents nothing: codes go sealed to a device he personally approved, and Apple's own keyboard already does the same on his phone. Build the server side and the Gmail/iCloud recall check. The Mac Messages side will call your submit endpoint, so make it accept {code, label, arrivedAt} from a Mac credential and seal it for every paired device. Reply with the pairing, refresh and submit contracts.

F. The code passes through the keychain, not the App Group (Dec 11, Mac request 2caccc9f). The notification extension could not be signed with the App Group: signing with the App Store Connect key cannot assign groups to a new App ID. With only that entitlement removed, archive and App Store export succeed, and the profiles allow keychain groups. So the newest code is one generic-password item in `com.jot.mobile.Jot.codes`, readable after first unlock, on this device only, which the extension writes and the keyboard reads and deletes. The pairing keys are in a second group, `com.jot.mobile.Jot.codekeys`, joined only by the app and the extension: the keyboard runs inside other apps with network access, so it must not be able to read them.
