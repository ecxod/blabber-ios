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
