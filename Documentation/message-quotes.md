# Selected text and media quotations

Long-press a message and choose **Select text…**. Select the desired passage in
the native scrollable text view and choose **Quote selection**. An existing text
selection is also captured by **Reply…**. The excerpt is added to the current
draft without replacing its text; emoji, line breaks and nested quotes survive.

Replying to a photo, video or audio attachment inserts a compact media card in
the composer. Message bubbles show the matching image thumbnail or local audio
waveform. The card serializes back to a readable text quote and a message
reference, preserving the existing sending, encryption and saved-draft paths.
Deleting the inline card removes its reference too.

References contain the original message ID and sender, not the attachment's
URL or encryption key. Lookups are scoped to the current account/conversation
and sender. There is no media re-upload, remote preview fetch or automatic audio
playback. A missing, removed or unavailable original shows an image/audio
placeholder with the quoted filename. Older/other clients show the plain text
fallback; this change does not add XEP-0461 protocol support to those clients.
At most four media previews are displayed per message; earlier quote labels
remain readable. The editor retains all quoted cards.

## Checks on the M1

- `python3 Tools/check_quote_reference_scope.py` exercises the production lookup
  SQL with colliding IDs in different chats/accounts and opaque message IDs.
- `python3 Tools/check_message_quotes.py` creates temporary iPhone/iPad UIKit
  apps using the production quote parser, selection controller, composer,
  thumbnail loader and waveform renderer. Account/database/file lookup services
  are fixture stand-ins. It uses existing local image/audio fixtures and sends
  no messages. Logs, results and preview screenshots remain under
  `$RUNNER_TEMP/blabber-message-quote-checks` (default `/tmp`).
- `python3 Tools/check_composer_scrolling.py` checks the existing long-message
  typing, scrolling, selection and viewport behavior.

A physical iPhone and iPhone/Android reply exchange still need confirmation.

## Verified checkpoint, 28 December 2026

The iPhone and iPad quote checks passed, including German/emoji text selections,
draft and inline-card round-trips, secure clipboard archive restoration, adjacent
cards, deletion, real image thumbnails and audio waveforms, missing/foreign-chat
originals and cancelled/reused views. Narrow composer widths of 280 and 320
points preserve the existing text-field width; cards fit the available text area.
The existing long-message scrolling checks also passed on both device families.
The account/conversation-scoped reference lookup SQL checks passed.

The preview loader coalesces concurrent requests for the same local file and
cancels subscribers independently. Reader startup uses the main queue to avoid a
cold Simulator media-service startup stall; PCM reading and waveform analysis
remain on the bounded background queue. It does not activate audio playback.

`python3 Tools/check_message_utf8.py` passed 24 round-trips through the unchanged,
pinned Martin XML serializer/parser. German umlauts, ß, emoji, combining marks
and XML escapes survived byte-for-byte, including one-byte network chunks.
The inspected socket and OMEMO send/receive paths use UTF-8. Reproducing the
reported Gajim-specific problem still requires an original/corrupted text pair,
the message direction and the encryption mode.

The complete iPhone app and both extensions were archived, signed and exported
on the M1 with Xcode 27.3 as 7.7.2 build 155, minimum iOS 15. App/IPA signing,
SDK and privacy checks passed. Binary source:
`83e099af4ef66f16568d5f634268b5e8b08cad4d` (clean tracked files).
IPA SHA-256: `eed8ba8a47e189c3cced0f12caf1f3c5dc47910dae9a4008b37559bec1bf917c`.
The final archive and logs are in
`~/Library/Caches/BlabberBuild/rich-quotes-155-r2` on the M1; the earlier
`rich-quotes-155` checkpoint is superseded and is not the distribution artifact.
