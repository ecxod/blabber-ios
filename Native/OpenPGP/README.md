# Blabber OpenPGP (OX)

Source implementation of XEP-0373 public-key discovery/publication and the
XEP-0374 signed-and-encrypted instant-messaging profile. The implementation is
available for beta testing. The production app compiles and signs with Xcode;
native iOS Simulator checks exercise the actual Swift/C/Go bridge, isolated
Keychain and production audio player. Real-device and full-client exchange
checks remain part of TestFlight testing.

## Implementation

- GopenPGP v3.5.2 (MIT) / Proton Go Crypto v1.5.2, with pinned CIRCL v1.6.5,
  x/crypto v0.60.0 and x/sys v0.50.0. All cryptography runs locally. No Proton
  account, API, keyserver or external key service is used.
- OpenPGP v4 keys with a self-certified `xmpp:bare-jid` identity. Newly generated
  keys use legacy Curve25519/Ed25519 for RFC 4880 compatibility. Existing protected
  OpenPGP keys can be imported; the UI explicitly explains adding an XMPP UID.
- PEP metadata/data nodes, multiple keys per JID, public-only key publication,
  and notifications without embedded payloads. Valid PEP publications are accepted
  automatically, including additional devices and new fingerprints. An optional
  personal comparison is recorded separately and never required for first use.
- All sends use signcrypt, recipient checks, signed timestamps and integrity/
  signature verification. Signed payload bodies accept jabber:client/server;
  OOB attachment URLs and corrections are handled. Bodies are released only after
  successful signature verification against an accepted sender key.
- Direct chats, self notes and private members-only non-anonymous MUCs. Group
  sends fetch all three affiliation lists freshly and fail if any list/key is
  unavailable. All advertised recipient keys plus the sender's own keys are used.
- Attachment contents use the existing AES-GCM upload format; its secret URL is
  carried inside the OpenPGP message. Typing states are suppressed in OX chats.
  Mention references remain visible outside encryption for the server's
  mention-only push filter. Notifications show a generic encrypted-message hint.
- The share extension blocks encrypted conversations before upload/connection
  and directs the user to the app. It has no Go runtime or access to OpenPGP
  secrets. This also prevents its previous unencrypted OMEMO share fallback.

The encryption selector sits beside the composer and offers OpenPGP, OMEMO,
no encryption, and a direct public-key import entry. Direct-chat sends first
retrieve the peer publication automatically. Only an authoritative missing
publication/key (not a timeout, invalid key or signature failure), with no usable
manual key, selects no encryption for that chat and displays a short notice.
The draft is retained and **is not automatically sent in plaintext**. The user
can then send in the visible new mode or import a key; an import launched from
the selector returns to OpenPGP. Other chats and the global default are unchanged.
Private groups do not automatically drop encryption for a missing member key.

Media uploads protect their bytes with AES-GCM for both OpenPGP and OMEMO. The
chosen mode is captured for each upload and its message wrapper, so changing the
composer while a file uploads does not expose an encrypted attachment URL key.

## Keys and durable history

Settings → Chats → OpenPGP keys and backups creates/imports keys, exports the
active key as an ordinary password-protected ASCII-armored private key, and saves
all private keys/old subkey versions in a password-encrypted `.pgp` backup.
The latter decrypts to the documented JSON envelope `blabber-openpgp-backup-1`,
with account, base64 binary keys and previously verified contact keys. Restore it in the same XMPP account.
Use a separate safe copy of the backup password (at least 12 characters).

Public-key file import is available both here and in a contact's OpenPGP screen.
Choose the owner's XMPP address and check the previewed primary fingerprint. The
file must contain exactly one public key with a valid self-signed XMPP identity;
private files and ambiguous exports with several key blocks are rejected. The
import accepts the selected key without claiming a personal fingerprint comparison
and does not create a private key. A manually imported key is usable when the
owner has no PEP publication; a complete current PEP list takes precedence.
Importing a private key already includes its corresponding public key.

Tap a fingerprint and choose **Delete key…** to remove a key locally and forget
its verification. Deleting a private key additionally requires typing `DELETE`
and removes its old private-subkey versions; the active private key is protected
until another key is explicitly selected. Deleted entries stay hidden on later
discovery until explicitly reimported. An own deleted key is removed from the
published PEP metadata list on the next successful publication/connection; other
devices may announce it again. Its public data node is retained for archives.
If a contact still advertises a deliberately deleted device key, sending fails
rather than silently excluding that device. Explicit reimport accepts it again
without restoring a deleted personal confirmation. Explicitly reimporting a key clears its local deletion.

Private keys use a separate device-only Keychain group granted only to the main
app. The existing distribution profile already permits this group; build preflight
checks it explicitly. Keys are never uploaded automatically.
Accepted contact public keys are included so old signatures can also be verified
after restoring on another device. Optional `verified` and `manuallyImported`
backup fields preserve the distinction between automatic acceptance, a personal
comparison and a manual file import. Legacy backups remain readable; historical
PEP keys do not become manually pinned just because a backup is restored. Keep **all** old private keys; importing an updated key does not discard old
subkeys even if the primary fingerprint is unchanged. Public-key versions remain
available for historical verification. No Forward Secrecy or OMEMO ratchet is used
for OX messages. This permits later decryption when the corresponding ciphertext
and private key are still available; key backups alone do not back up messages.

The app keeps the original ciphertext in protected local files, independently of
server MAM retention. A successful key import/fingerprint verification retries
previously undecryptable local history. Explicit local history/message deletion
also removes its retained ciphertext. Keys are not automatically deleted together
with chat history. There is no full media/history export feature in this change;
server upload retention and separate device/media backups still matter.

## Validation and build

```
go test ./...
go run golang.org/x/vuln/cmd/govulncheck@v1.10.0 ./...
```

Tests use synthetic keys and isolated temporary GnuPG homes. They exercise
cross-implementation OpenPGP encryption/signatures, self decryption, multiple
recipient devices, private groups, password-protected export/import and full
key-backup restore. Wrong passwords/accounts/identities/recipients, missing member
keys, tampering, unsigned messages and unsigned correction mismatches fail closed.
No test accounts, production messages or notifications are sent.

The signed-build workflow also runs `Tools/check_attachment_playback.py`. A
standard Xcode app wraps the production crypto, Keychain and attachment-player
sources. Its mandatory runtime result verifies key generation, automatic contact/device
acceptance, optional personal verification, authenticated encryption, tamper rejection, retained private-key versions,
encrypted backup recovery and protected private-key export/import, followed by
native AAC playback, pause/resume and coordination between chat cells.

Only an authorized Apple workflow runs `Tools/build_openpgp.sh` with Go 1.27.4.
It builds device/simulator C static archives from pinned Go sources, combines
simulator slices and creates an XCFramework linked only into the main app.
Licenses are bundled as `OpenPGP-Licenses.txt`. The main privacy manifest declares
SystemBootTime reason 35F9.1 for Go runtime scheduling/elapsed intervals; these
monotonic clock values do not leave the device. Notification/Share extensions do
not link this library. Source-release tags run Ubuntu tests and skip Apple jobs.

The automated policy checks now also cover additional own/contact devices, key
rotation without carrying personal confirmation to a different fingerprint,
legacy metadata, missing-versus-unusable keys and manual keys without PEP. These
native checks passed in build 38, and the complete app, including the composer
controls, compiled, archived and exported successfully for TestFlight.

## Scope and next device checks

XEP-0373 and XEP-0374 remain experimental/deferred specifications. Passing these
checks does not establish full client interoperability or production readiness.
Optional secret-key synchronization through a private PEP node and legacy
XEP-0027 are not implemented. Unsupported encrypted extensions are not applied
from unsigned outer XML. Offline MUC history needs a real sender JID from the
server/known occupant; otherwise it remains unverifiable. After key recovery,
late message corrections may appear as separate recovered messages. Native device
checks should cover automatic first-use key discovery and optional fingerprint comparison, key export/restore,
attachment playback, MUC membership/archived senders and Gajim OX exchange during
TestFlight testing.

Primary references:
https://xmpp.org/extensions/xep-0373.html
https://xmpp.org/extensions/xep-0374.html
https://github.com/ProtonMail/gopenpgp/tree/v3.5.2
