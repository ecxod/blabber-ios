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
