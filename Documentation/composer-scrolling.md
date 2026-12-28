# Long message input on iPhone and iPad

The chat composer grows with short multiline messages and then scrolls within a
bounded viewport. Its height is limited to six lines and 40% of the available
chat area above the keyboard (with a 56-point minimum for the controls). This
also applies when restoring a draft or loading an existing message for correction.

The text view supplies its own intrinsic height while keeping scrolling enabled.
Text and selection changes reveal the caret after the new layout is applied.
Width and available-height changes update the viewport and reveal the selection;
ordinary manual scrolling does not trigger a return to the caret. Clearing or
sending a message lets the composer shrink back to a single row.

## Validation

Run `python3 Tools/check_composer_scrolling.py` on the M1. The check builds an
isolated UIKit app with the production input bar, text view and TextKit layout.
Account/upload services and Markdown styling are fixture stand-ins. It creates
and deletes dedicated iPhone and iPad simulators without using existing accounts
or devices. Results and the build log are written under
`$RUNNER_TEMP/blabber-composer-scrolling-checks` (default `/tmp`).

The checks cover multiline growth, loading and correcting a long message,
typing/pasting beyond the height limit, caret visibility, scrolling to both ends
without snapping back, narrow and landscape-sized chat areas, larger fonts,
send-button visibility changes and clearing the draft. No message is sent.

### Verified on 28 December 2026

Both the isolated iPhone and iPad checks passed on the M1 with iOS Simulator
27.3. The same fixture using the original composer sources from `a605853`
failed with `long composer cannot be scrolled`, reproducing the reported bug.

The full app and both extensions were archived, signed and exported on the M1
with Xcode 27.3 as version 7.7.2 build 153, minimum iOS 15. The app and exported
IPA passed the signing, SDK and privacy checks. Binary source:
`94b1b28f581a3ffb52048fe6151b8939a1a3dea9` (clean tracked files).
IPA SHA-256: `730db513d6d306614882add0eea92712cd7ff041c130864e4c6b4394b8324af0`.
The private archive and logs remain under
`~/Library/Caches/BlabberBuild/composer-scroll-153` on the M1.

This is an App Store Connect IPA, not an ad-hoc install package. This task did
not upload build 153 to TestFlight or change App Store distribution. A physical
iPhone check of typing, scrolling and message correction remains pending.
