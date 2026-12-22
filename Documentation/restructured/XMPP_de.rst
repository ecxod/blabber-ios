XMPP.de deployment
==================

This fork uses the XMPP.de infrastructure. Network destinations are defined in
``Shared/DeploymentPolicy.swift`` and shared by the app and its extensions.

Connections
-----------

* Only accounts with a local part and the exact domain ``xmpp.de`` are accepted.
  Other accounts already present in the keychain are ignored, not deleted.
* Account validation, registration, normal sessions and the share extension use
  direct TLS to ``xmpp.de:5223``. Custom endpoints, cached reconnection endpoints
  and XMPP ``see-other-host`` redirects cannot change that destination.
* The push component is always ``push-blabber.xmpp.de``. Discovery does not select other
  components. Foreign stored push settings are ignored, including during account
  removal; the fork does not contact the old service to unregister.
* File uploads, downloads, remote vCard images and registration form images use
  HTTPS on ``xmpp.de`` or its subdomains. Redirects to other hosts or to HTTP are
  rejected. Embedded profile images remain supported.
* Web link previews are disabled. The metadata provider only inspects local files,
  because remote previews can load arbitrary third-party subresources.
* No public STUN fallback is included. Only ICE services advertised by the account
  server with hosts on ``xmpp.de`` or its subdomains are accepted.

The protocol/provider string ``tigase:messenger:apns:1`` identifies a wire format;
it is not a network destination. The gateway must expose that provider using our
own Apple credentials. Tigase library/package names, protocol namespaces and
upstream copyright notices are retained. GitHub package/framework downloads
happen at build time. The contact screen links to xmpp.de and this fork's GitHub
repository when explicitly opened by the user.

This restriction concerns the app's account and infrastructure services. It does
not disable federation on the XMPP server or prevent WebRTC peer connections to
call participants. Apple APNs remains the final delivery service for iOS push.

Apple registration
------------------

The project is configured for team ``B7N29972VM`` and these identifiers:

* Main app: ``de.xmpp.blabber`` (Push Notifications, App Groups and Communication
  Notifications).
* Share extension: ``de.xmpp.blabber.Share`` (App Groups).
* Notification service extension: ``de.xmpp.blabber.NotificationService`` (App Groups).
* App Group shared by all three: ``group.de.xmpp.blabber.shared``.

The app and share extension also share the keychain group
``$(AppIdentifierPrefix)de.xmpp.blabber``. These identifiers form a separate app;
data from the upstream app's groups is not migrated automatically.

Register the identifiers and App Group in the owner's Apple Developer account,
then create an APNs key or certificate authorized for this app. Private keys,
signing certificates and provisioning credentials must never be committed.
The private push gateway and its HTTPS endpoint are deployed on obsi; see
``Backend/README.rst`` for service paths, safeguards and integration probes.
Historical note: the first signed build, before the app identity switch, completed on 4 December 2026:
https://github.com/ecxod/blabber-ios/actions/runs/47425714444
It verified signatures and exported the IPA for the main app and both extensions.
Apple rejected that first IPA with code 90725 because the runner default selected
Xcode 16.4 / iOS SDK 18.5. The consolidated workflow explicitly selects Xcode 26.3 / SDK
26.2, and reject SDKs older than iOS 26 before building/uploading. Real iPhone
notification delivery still requires a successful TestFlight build and device test.

Validation
----------

There is exactly one workflow file: ``.github/workflows/ios-signed.yml``.
An ordinary master push starts no Actions run. Pushing an ``ios-build-*`` tag
starts one workflow containing the Linux protocol/signing/upload checks followed
by the single signed iPhone archive and release. A ``source-release-*`` tag runs
only the Linux checks and a source release, without a Mac build. Pull requests
run the Linux checks and one Simulator build in the same workflow. A manual
workflow dispatch runs checks and the signed archive. New release runs cancel
obsolete release runs; pull request concurrency is isolated by PR number.


Simulator validation does not test APNs delivery. End-to-end notification delivery
must be tested with the deployed gateway and a correctly signed app on an iPhone.


Signed iPhone builds
-------------------

``.github/workflows/ios-signed.yml`` starts manually from GitHub Actions
(``Siskin checks and releases``) or when a tag matching ``ios-build-*`` is pushed. It archives the app and both extensions on macOS,
verifies the code signatures and exports an App Store Connect IPA and debug
symbols as an Actions artifact. An App Store IPA is installed through
TestFlight or App Store distribution; it cannot be sideloaded directly.
For a tag-triggered build, the verified exported IPA and SHA256SUMS are also
published as GitHub release assets on that tag, allowing local authenticated
Apple upload without another manual artifact download. The workflow does not
upload to Apple or submit an App Store release.

The repository Actions secret ``IOS_SIGNING_BUNDLE`` contains a compressed,
base64-encoded JSON bundle with a distribution PKCS#12 identity, its password and
three App Store provisioning profiles. It does not contain the APNs key or the
App Store Connect API key. The installer checks the team, each exact app ID,
profile expiry, the App Group and production push entitlements. Individual
profiles are assigned only to their corresponding Release app/extension targets;
the Shared framework has no provisioning profile. Keychain and profile files are
removed at the end of the ephemeral job. Never place signing credentials in
repository files, release attachments or build-log artifacts.

Create the credentials locally with ``Tools/provision_apple.py`` using an App
Store Connect team API key authorized to manage certificates and profiles.
Dependencies are pinned in ``Tools/signing-requirements.txt``. Pass ``--key``,
``--key-id``, ``--issuer`` and an ``--output`` directory outside this repository.
The script creates a distribution certificate and the three App Store profiles,
checks their identities and entitlements, and writes ``IOS_SIGNING_BUNDLE.txt``.
Keep the output directory private and backed up: its state and private key let
subsequent invocations reuse the same certificate and profiles. The script never
revokes existing credentials. If Apple's certificate quota is exhausted, review
existing signing identities rather than deleting another project's certificate.
Enable Communication Notifications in the Developer portal before creating the
main profile; Apple's public provisioning API cannot enable that capability.

Paste the complete generated bundle into the repository Actions secret with the
same name. The signed workflow can then run without an Apple account password.
An App Store Connect app record for ``de.xmpp.blabber`` and a separate authorized
upload are needed before TestFlight testing. The workflow run number is used as
the build number; rerunning the same run does not allocate a new build number.

The workflow uses ``actions/checkout@v7.0.1`` and
``actions/upload-artifact@v7.0.2``, both with the Node.js 24 runtime. This removes
the Node.js 20 deprecation annotation from subsequent runs. That annotation on
the first signed build did not invalidate its code signatures or exported IPA.


Local TestFlight upload
----------------------

The App Store Connect record for this fork is ``6844179039`` (Blabber XMPP Client,
``de.xmpp.blabber``). After a signed GitHub build, download its Actions artifact
using the authenticated GitHub browser session, or download a tag build's IPA
and SHA256SUMS from its GitHub release. Verify the artifact ZIP against
its SHA-256 digest from GitHub before extracting the IPA. The following Build 1 digest is historical; that old binary is not a current Blabber release:
``2bc5ba605ffeb83d8715e2716fb9dd4a0a9ba3ff8431f4bd1b66a7faa4580a0b``.

``Tools/upload_testflight.py`` uploads the IPA directly using Apple's documented
Build Uploads API. It runs locally on Linux or macOS with the same Python packages
as the provisioning helper. Run it as ``python -m Tools.upload_testflight`` from
the repository root (direct script invocation also works). Pass ``--ipa``, ``--app-id``, ``--key``, ``--key-id``,
``--issuer`` and a private ``--state-dir`` outside the repository. It validates
all three bundle identifiers and their matching versions before making Apple
requests, then checks that the Apple app record has the expected bundle ID.

The App Store Connect private key stays local. Short-lived signed JWTs go only to
the Apple API; file parts use a separate HTTP client with the storage headers
provided by Apple, without forwarding the API authorization. Uploads require
HTTPS, reject redirects and verify that the part ranges cover the complete IPA.
The commit includes the IPA's MD5 transfer checksum. A SHA-256-named private state
file records upload IDs so the same command can resume an interrupted transfer.
Use ``--status`` to read Apple's upload and build-processing states without
uploading or modifying Apple data.

A successful transfer is followed by Apple's server-side build validation.
Check that processing succeeds and complete any encryption/compliance questions
in App Store Connect before adding internal TestFlight testers. The uploader
does not change export-compliance answers, add testers, submit an App Store
review or release the app publicly.


SDK and privacy preflight
-------------------------

The macOS image includes newer Xcode versions but defaults to Xcode 16.4. The
explicit ``DEVELOPER_DIR`` and ``Tools/check_apple_sdk.sh`` avoid silently creating
an IPA that Apple rejects. ``Tools/apple_build_validation.py`` checks the archive
and exported IPA for SDK >= 26, matching app/extension identities and versions,
and all six embedded privacy manifests. A status-only query can still inspect an
old rejected upload without enforcing the newer build requirements.

``Privacy/`` contains manifests for the app, share extension, notification
extension, Shared framework and the two checksum-pinned binary SDKs. Xcode copies
the four project manifests as target resources. ``Tools/install_sdk_privacy.py``
adds the reviewed OpenSSL and WebRTC manifests to their SDK slices after checksum
verification and before Xcode embeds and signs them; it refuses to replace a
different upstream manifest without review. The dependency ZIP checksums and
executable code are unchanged.

Required-reason declarations reflect the code: app/private and App Group user
defaults, timestamps/metadata for cached and user-selected files, the user-visible
disk-space chart, and WebRTC's elapsed-time media processing. Binary symbol
inspection of build 1 found stat/fstat in OpenSSL and stat/mach_absolute_time in
WebRTC; Shared accesses the App Group user defaults. No tracking is declared.
The app manifests declare account/profile, roster, message/attachment and push
routing data used for app functionality by the configured messaging services.
The crypto/media SDKs have no independent collection service. These declarations
do not mean chat data stays on-device; the existing deployment and encryption
boundaries still apply. Review the corresponding App Store privacy-label answers
before any public App Store submission.


The archive/export job normalizes Xcode's scheme-derived IPA filename
(``Siskin IM.ipa``) to ``Siskin.ipa`` and uploads the IPA/debug-symbol artifact
before publishing GitHub release assets. A later release publication failure
therefore retains the already built IPA for recovery without recompilation.
The artifact step runs whenever export succeeded, including after a later job
failure. The first Xcode 26 archive (build 2) passed SDK, manifest and signature
checks but its publication failed due to the unnormalized filename; build 3
repeats that archive with the corrected packaging order.


SDK origin signatures and late Apple validation
-----------------------------------------------

Apple invalidated build 3 after its initial ``VALID`` processing result and beta
submission. The rejection email identifies ITMS-91065 for OpenSSL. Its ordinary
app/framework code signatures were valid, but the exported IPA origin receipts
``Signatures/OpenSSL.xcframework-ios.signature`` and the corresponding WebRTC
receipt both explicitly contained ``signed = false`` and
``isSecureTimestamp = false``. App re-signing does not replace SDK provenance.

``Tools/sign_sdk_packages.py`` now signs each checksum-verified SDK's framework
slices and then its outer XCFramework package, using this fork's Apple
Distribution identity and Apple's secure timestamp service. The reviewed privacy
manifests are installed before signing. This identifies our repackaging; original
upstream code, authorship, licenses and pinned ZIP checksums are retained. The
script verifies signatures, team and timestamp before starting app compilation.
The exported IPA preflight requires both SDK origin receipts to report a signature,
our Apple Developer Program team and a nonempty certificate chain. In CI, each leaf
certificate must also match the imported distribution identity. Missing or foreign
signatures block publication/upload. The receipt timestamp flag is diagnostic;
the secure timestamp is checked directly on the signed SDK packages before build.
The IPA/debug symbols are saved before this preflight for diagnosis without a
repeat compilation if packaging fails.

Unused optional privacy keys are omitted rather than represented as empty arrays.
This includes ``NSPrivacyTrackingDomains`` when tracking is disabled, unused data
collection arrays in the SDKs and the notification extension's unused accessed-API
array. The validator rejects these forms and mismatched required-reason codes.
References:

* https://developer.apple.com/documentation/xcode/creating-a-multi-platform-binary-framework-bundle
* https://developer.apple.com/documentation/xcode/verifying-the-origin-of-your-xcframeworks
* https://developer.apple.com/documentation/technotes/tn3181-debugging-invalid-privacy-manifest
* https://developer.apple.com/forums/thread/842856

A complete transfer or an initial ``VALID`` value is not a lasting TestFlight
approval. The uploader checks the build itself even if Apple removes the
upload-to-build relationship after rejection, and fails for ``INVALID`` or
``FAILED``. Public testing additionally requires beta review approval. Future
April 2027 SDK/deployment warnings in build 3 are not the current rejection.


The former separate master ``Source checks`` workflow was removed after it still
created a second Actions run beside the build tag. Historical runs remain in
GitHub's audit history; subsequent master pushes have no trigger. Versioned macOS
SDK framework manifests are placed under ``Resources/PrivacyInfo.xcprivacy``
(normally resolving to ``Versions/Current/Resources``), rather than at the bundle
root, which would make SDK code signing reject the bundle as unsealed contents.
Flat iOS framework manifests stay at the framework root.


A ``source-release-recover-<run-id>`` tag uses the same workflow's Linux-only
source-release path to retrieve the already saved iPhone artifact from that run.
It checks the source workflow, app identifiers and build number, then publishes
the unchanged IPA, checksum and SDK receipt diagnostic summary with the original
app commit recorded in its release notes. The recovery job has read-only Actions
access for downloading that artifact; it has no Apple private key and performs no
Mac build or Apple upload. The recovered IPA still needs local preflight before
submission. This path avoids recompiling an app when only a post-export check
failed.


Build 5 receipt compatibility
-----------------------------

Build 5 successfully signed both SDK packages and exported the iPhone app. Its
receipts report ``signed = true``, team ``B7N29972VM`` and three certificates each;
the leaf certificates match our distribution certificate. Xcode nevertheless
emitted ``isSecureTimestamp = false``. The original post-export guard treated
that diagnostic flag as an error and blocked release after preserving the IPA.

The open-source Swift build implementation casts Security timestamp values to
``String``, whereas Security documents ``kSecCodeInfoTimestamp`` as ``CFDate``.
This suggests a reporting type mismatch; it does not justify changing the receipt
or exported binary. The corrected guard retains signature, provider and certificate
checks and uses the direct pre-build timestamp verification. The recovered build 5
IPA is uploaded unchanged, without another macOS compilation.

* https://github.com/swiftlang/swift-build/blob/main/Sources/SWBUtil/Signatures.swift
* https://developer.apple.com/documentation/security/kseccodeinfotimestamp


Blabber display name
--------------------

The app now displays ``Blabber`` on the home screen and within the app, share
action, Siri messaging intents and CallKit. The localized push settings text
identifies ``push-blabber.xmpp.de`` and Apple's delivery service. Upstream authorship and
license notices are retained in the About screen.

Bundle identifiers, App Group, keychain access, database filenames and Swift
modules keep their existing identifiers to preserve update and data continuity.
This source change does not rename the App Store Connect record or start an
iPhone build; those steps are deferred until the next requested device release.


Blabber artwork
---------------

The main and alternate app icons (including the share target), setup logo, About
header and QR background use the original Blabber graphics from
``ecxod/blabber/art``, pinned at commit
``2365679c380a795fddfce46e43859d05fe48bfbd``. The original camera-switch SVG
also replaces the corresponding call-control icon, including the meeting menu.

``Artwork/Blabber`` preserves the original files, checksums, attribution and
CC BY-SA 4.0 license. Derived artwork retains that license. The About screen
credits the source and license and identifies the iOS adaptations.
``Tools/render_blabber_art.py`` reproduces the asset sizes from those originals
with ``Tools/artwork-requirements.txt``. Every declared app-icon size is provided
without alpha; in-app logos retain transparency. The header retains its original
aspect ratio, and the camera icon uses template rendering for light/dark tint.

This source-only change does not start an iOS build or upload to Apple.


Refined Blabber identity
------------------------

The app name is exactly ``Blabber`` and its subtitle is
``XMPP.de Messenger for iOS``. The setup and About screens expose that subtitle
as native text. All four setup localizations use the same subtitle. The About
banner removes the original ``.im`` suffix.

The main icon and banner use AI-assisted refinements of the original artwork:
a restrained orange gradient, the three-dot chat bubble and a reduced shadow.
The alternate Simple icon keeps its original design. Final source images and
exact built-in Imagegen prompts are saved in ``Artwork/Blabber/refined``; all
originals remain available and adaptations retain the artwork license. The
renderer generates the device icon sizes without alpha from the refined source.
No iOS build or App Store Connect modification is part of this source release.


Orange list headers
-------------------

The chat list, roster/search and bookmarks headers use a shared opaque orange
background with dark, readable text and buttons. Chat list and roster headers
say ``Chats``; the roster places the label left of the existing All/Available
selector. Bookmarks displays its localized title (``Lesezeichen`` in German).
Existing actions and filter bindings remain attached to their controls.

``BlabberHeaderStyle`` configures standard, scroll-edge and compact navigation
appearances. It also colors the search area, with a light search field and a
clear selected filter state in either appearance. Header styling is reapplied
when returning to each screen. Strings include German, English, Spanish and
Polish versions. Device layout verification is deferred to the next requested
iOS build; this source release starts no simulator or iPhone build.


Settings and conversation headers
---------------------------------

The settings navigation bar also uses the shared orange header appearance. Its
pushed settings pages inherit that navigation bar.
``BaseChatViewController`` applies the same style to individual conversations,
covering direct chats, group rooms and channels through their shared base class.
Custom conversation name/status labels use the dark foreground color so they
remain readable on orange in light and dark appearance. Presence and encryption
indicators, contact titles, call buttons and menu actions are retained. The style
is reapplied when entering or returning to these screens.

This remains a source-only change without an iOS build or Apple upload.


Larger chat composer touch targets
----------------------------------

The shared chat composer has a text field at least 56 points high, with vertical
text padding and a visible rounded background. It still grows for multiline
messages. The placeholder uses matching text insets.

Every bottom action (send, location, voice, file, photo library and camera) has
a 48 by 48 point button with a 28 point semibold symbol. Equal spacing distributes
the actions over the safe width. With all six actions visible, the row needs
298 points including its minimum gaps, fitting the 304 point usable width on a
320 point screen after the side margins. More width increases the gaps.

The location button previously also called the send-message action; that extra
handler is removed so tapping location preserves a draft. Long-press media
actions, return-to-send preferences and the recording overlay keep their behavior.
These changes apply to direct, group and channel chats through their shared
composer. Visual device verification is deferred until the next requested build.


Unified action icons and directional bubbles
--------------------------------------------

App-owned action icons use ``BlabberIconStyle`` and the semibold SF Symbols
family, including context menus, navigation buttons, tabs, media and call
controls. Phone, video, hang-up, microphone, participant and camera-switch
symbols replace the corresponding legacy button graphics with the same meaning.
Storyboard button classes apply the same configuration. Branding artwork and
non-interactive presence indicators retain their distinct roles.

Composer targets are 48 points square, custom chat call buttons are 44 points
square, audio playback uses 48 points and the video camera-switch target is
44 points square. The location button no longer also sends the current draft.

Conversation entries are grouped in rounded bubbles aligned by the stored
message direction: outgoing on the right in green, incoming on the left in gray,
including failed deliveries, attachments, locations, invitations and /me actions.
Light/dark color pairs keep body text and metadata readable. Text bubbles fit
short messages and cap their width at 82 percent of the row for multiline text.
Continuation messages also retain timestamps. Sender names remain visible for
incoming entries; timestamps, encryption and delivery/error indicators remain.
The table's existing inverted scrolling and payload actions are preserved.

The requested device release incorporates the prior Blabber name, subtitle,
artwork and orange headers together with these changes in one signed iOS build.


Configurable group notification defaults
----------------------------------------

Settings > Notifications > Groups offers All messages, Only mentions and Off.
The default is Only mentions. Direct chats retain their Always default. Individual
room/channel choices take precedence, with Use app setting available to restore
inheritance. Legacy omitted defaults inherit the app value; stored explicit
choices (especially mute) retain their raw ``notifications`` key.

``GroupNotificationPreference`` is shared, with a standalone Swift regression
check for inheritance, legacy decoding, round-trip preservation, explicit mute
and reset. The app renews account push rules after global changes and group
creation/removal. Every room, including a muted one, is included in the filter
map; the old code omitted muted rooms and could allow unwanted group alerts.
Group mentions carry XEP-0372 metadata, including when OMEMO encrypts the body.

The missing MUC offline-delivery support and room/roster filter compatibility
were installed on obsi. See ``Backend/README.rst`` for protocol, restrictions,
source attribution, opt-out behavior and passing unit/live probes. Only the
private push-blabber.xmpp.de gateway delivers to APNs.

The first UI archive (build 13) was already complete when the global setting was
requested. The next signed build includes that additional client setting and
filter fix; the server changes do not require a separate native build.


TLS server certificate validation
---------------------------------

The account-creation warning on 2026-12-05 was reproduced against a valid,
complete xmpp.de:5223 chain (leaf SHA1 8b09af1e9aa41346c4e43ce5887a52418951d381,
valid until 2027-01-28). The inherited OpenSSL bridge incorrectly selected
``SecPolicyCreateSSL(false, hostname)``, requiring clientAuth instead of serverAuth.
``TLSServerTrust`` now uses the server policy, requires a hostname and returns
Apple's trust evaluation directly. No trust bypass or new application CA is added.
The OpenSSL-owned peer stack is read without removing certificates; wrappers take
an additional reference. DER serialization uses matching Swift allocation instead
of incorrectly releasing DER bytes as an X509 object.

A macOS Security regression test uses the captured public certificate chain and
an explicit verification date: the real chain passes, the old client policy fails,
and wrong/missing hostnames, an untrusted chain and an expired leaf fail.
Fixture roots are confined to tests; the app retains the operating system trust store.


Voice recording controls and lifecycle
--------------------------------------

The recording overlay now separates a status line from three equally sized,
rounded buttons: Cancel, Stop/Listen and Send. Each target is at least 64 points
square with a 28 point semibold symbol; iOS 15+ also displays its label. Targets
are installed on the actual view instance during setup. Stable accessibility
identifiers distinguish cancellation, action, send and status.

The old view retained its stopped/playing action between recordings. Reopening
it could therefore start recording while the action button started playback
instead of stopping the microphone. ``VoiceRecordingState`` starts a fresh
session and prevents playback while recording. A permission callback cannot
start a dismissed or superseded session. The standalone Swift regression check
covers repeated recordings, stop/preview transitions and cancelled/stale callbacks.

Recording and playback completion/interruption update the controls; cancellation
and leaving the chat stop audio, invalidate the timer and delete only the current
unsubmitted temporary file. Sending transfers file ownership to the upload before
dismissal. Failures to start recording or playback now display an error. The
actual microphone, speaker and finger interaction still require device testing.

Build 14 was already running when the recording problem was reported. It is
retained as an intermediate artifact; the following device build includes this
fix together with the certificate, group push and interface changes.


In-chat media previews
----------------------

Downloaded/decrypted attachments now use ``AttachmentContentView`` rather than
Link Presentation's local-file link cards. Photos are downsampled locally through
ImageIO (including EXIF orientation); videos receive an AVAssetImageGenerator
standstill frame with preferred rotation, a play overlay and duration. One tap
opens the original through the native document preview; file sharing/deletion
remain in the context menu. Existing download/contact/size preferences remain.
``DownloadStore.FILE_AVAILABLE`` refreshes the matching visible row after an
outgoing original or downloaded file becomes available; dangling links no longer
pretend that an absent file exists.

Audio attachments show a 56 point play/pause button beside a 48-bin waveform
computed from decoded PCM samples through AVAssetReader. Both PCM and AAC are
tested against a known quiet/loud signal. Playback colors the waveform, displays
elapsed/total time and can pause/resume. Tapping the waveform also toggles playback.
Starting a second attachment pauses the first; starting the recorder also pauses
inline playback so it cannot be recorded into the voice message. Cell reuse, leaving the view,
completion and audio interruption release playback safely.

Preview generation is cancellable on cell reuse, runs on two background workers,
uses a 32 MiB/128-entry memory cache and limits photo/video thumbnails to 1024
pixels. Only local files are accepted; no remote preview service is contacted.
The macOS regression check decodes synthetic rotated JPEG, H.264 video, WAV and
AAC fixtures and verifies thumbnails, actual signal shape, cancellation and safe
failure for corrupt input. Device verification of the full chat UI remains required.

Build 15 passed before this additional media request was complete. The subsequent
signed archive combines media previews with all preceding requested fixes.


Group identity details
-----------------------

MUC properties now include selectable Group JID, Owner JIDs and the JIDs of
currently present moderators. Owners are requested through the existing XEP-0045
affiliation-list API; the list includes offline owners when the server permits it.
The occupants publisher keeps current moderator roles/JIDs updated. Real JIDs
are displayed without resource parts. Visible owner identities remain available
when a complete owner-list request is denied; the UI explicitly labels that list
as incomplete. Hidden moderator JIDs are marked as hidden by the room, never
replaced with room/nick addresses or guessed from nicknames. No room privacy or
membership rules are changed. Text is selectable for copying, with stable
accessibility identifiers and a footer that adapts to width and list length.


Uniform, wrapping OMEMO fingerprints
------------------------------------

All OMEMO fingerprint labels in contact information, account settings and the
local/other-devices list use the same regular iOS system font (San Francisco,
14 points scaled with Dynamic Type). Storyboard Courier/paragraph attributes are
cleared, individual shrinking/tightening is disabled, and fingerprints wrap using
the existing eight-character groups. Stored identity values and trust operations
remain unchanged. The contact/remote-device row places device ID and the native
trust switch in a separate header; the fingerprint has the full row width below.
The fixed 34 point fingerprint height and 49 point switch-width constraint are
removed. Rows size automatically, including on narrow screens and at larger text
sizes, while the switch remains inside the layout margins.


Dark-mode header contrast
--------------------------

Header title, navigation controls, contact filters (Chats / All / Available) and
search text use dynamic white foreground in dark mode. The shared orange header
uses a deeper orange in dark mode so white text remains readable; light-mode
orange and charcoal text retain their colors. Selected pills and search fields
also receive dynamic backgrounds, avoiding white text on a white field. Search
scope images are regenerated for the current appearance, and the contacts view
reapplies the full header style when its appearance changes.


Registration-task connector regression (build 19 follow-up)
----------------------------------------------------------

The first TLS fix corrected the app's OpenSSL processor, but did not exercise
``InBandRegistrationModule.AccountRegistrationTask``. That task unconditionally
rewrites the configured ``SocketConnectorNetwork.Options`` into legacy
``SocketConnector.Options`` immediately before login. This discards the fixed
endpoint and OpenSSL provider and reaches the library's separate legacy
``SecPolicyCreateSSL(false, ...)`` implementation. Hence new-account creation
still warned for the valid xmpp.de server certificate in build 19.

``RegistrationXMPPClient`` reapplies the network connector, xmpp.de:5223 direct
TLS, one app TLS provider and disabled redirects at every login/retry. The task
also receives the explicit shared server/hostname validator. A user-selected
certificate pin retains its previous explicit semantics; there is no automatic
trust bypass or new CA anchor. Valid registration requires no trust exception.

``Tools/check_registration.sh`` resolves the application's Swift packages, then
compiles the same adapter, deployment policy and trust helper against that exact
Martin checkout in a temporary macOS harness. It constructs the actual library
registration task to reproduce the lost options, verifies the fixed endpoint and
validator after initialization/retry, and evaluates the real xmpp.de fixture plus
untrusted/expired certificates through the captured registration validator.
The live probe retrieves only the registration form through the library's legacy
flow using that same explicit validator; it never submits a form or creates an
account. The signed iOS archive reuses the same resolved package checkout.


Audio crash, personal notes and simpler navigation
--------------------------------------------------

Apple's build-19 crash report identifies an unrecognized Objective-C selector in
``AttachmentChatTableViewCell.gestureRecognizer(_:shouldReceive:)``. Calling the
optional UITableViewCell superclass callback is unsafe: the SDK declaration does
not imply a runtime implementation. ``AttachmentTapInteraction`` now owns the
attachment recognizer as a separate NSObject delegate, without that override or
super call. Buttons and waveform controls retain their touches; ordinary media
preview taps remain available. ``Tools/check_attachment_playback.py`` compiles a
small simulator app using the production view, player and interaction code,
exercises actual AAC playback/pause/resume and cross-cell coordination, and
checks delegate ownership and nested-control hit filtering. Only database/file
lookup is replaced by local fixtures. It does not replace physical-device testing.

Chats > + > Notes to myself opens an ordinary chat addressed to the account's own
bare JID, asking which account when needed. It retains existing history, file
transfer and encryption behavior. The title is localized as Notes; typing states,
receipts, calls, self-block actions and notifications are suppressed for this
conversation. The private push filter independently rejects own-sender direct
messages across resource parts while retaining ordinary direct-message delivery.
The Lua probe covers both cases; ``Backend/tests/live_self_chat_probe.py`` checks
a real TLS login and own-JID round trip with one disposable account and cleanup.

The composer location control uses a map pin. The contact header's left Chats
label is replaced by the standard-weight gear and opens the existing contact
settings (groups, hidden group, automatic authorization and blocked contacts).
All/Available and Name/Status filters remain directly accessible in the header.
The settings screen retains the shared orange header style.

The Tigase Meet meeting UI, managers, event handler, module registration and
storyboard scene are removed. Standard one-to-one Jingle audio/video calls and
MUC/MIX text groups retain their existing implementation. The upstream Martin
package remains intact; no Meet module is registered by Blabber.


Contact snapshots and bookmark list preferences
-----------------------------------------------

Contacts > gear includes an opt-in Use address book switch and Link contacts.
Select an existing XMPP roster entry, then an individual iPhone contact through
CNContactPickerViewController. The system picker grants the selected data without
full address-book authorization. Only the chosen display name and a bounded
256-pixel JPEG thumbnail are stored in the app's local Application Support data,
protected until first unlock. No phone numbers, emails, addresses, contact-store
identifiers, CardDAV credentials or entire contact lists are imported or uploaded.

Local names override roster/vCard display names in the contact list, chat list,
chat headers and information view; local photos override buddy display avatars.
The real JID remains visible in the contact list and information view. Search and
sorting use the local display name. Roster names and vCards are never written.
Group nicknames/avatars and the self-chat Notes title remain independent.
Disable restores server-derived display while retaining removable links; unlink
removes only that account/JID snapshot. Account removal deletes its snapshots.
A persistence failure does not switch the in-memory feature state.

This is explicit linking with local snapshots, not continuous address-book sync.
Select a contact again to refresh its name/photo. CardDAV contacts are available
when their account is configured in iOS; Blabber implements no separate CardDAV
client. The switch is off by default. Storage/persistence tests cover opt-in,
account isolation, disable/unlink, cleanup and failed-save rollback.

Bookmarks > gear adds local Sort by account, Only autojoined rooms and Show room
JID options. Default sorting remains by name, all rooms are visible and JIDs are
shown. Filtering preserves the underlying complete bookmark list and context-menu
actions target the visible room. It does not change server autojoin flags or
remove bookmarks. Per-room autojoin/removal stay in the context menu. Returning
from settings applies the preferences when the list subscribes again.


Simulator runner initialization
-------------------------------

The first UIKit smoke run on the cold Intel runner timed out inside Apple's
LaunchServices data migration before the app was installed or launched. Prefer
an installed iOS 18 iPhone runtime for this test (latest available as fallback),
print the chosen runtime, and allow five minutes for initial boot. Cleanup
failures must not mask the original diagnostic. The signed app still uses the
required Xcode 26.3 / iOS 26.2 SDK; this changes only the smoke-test destination.


Private group creation: explicit protection and a group image
------------------------------------------------------------

New private groups now offer Private and encrypted (default) or Private and
unencrypted. Both remain invitation-only. The encrypted choice uses MUC and
stores RoomOptions.encryption = OMEMO; unencrypted stores an explicit None,
independently of the global default. Public creation retains its prior default.
The room is joined/created first, then configured and verified through server
discovery before it is opened or bookmarked. A pre-existing room is never
reconfigured or destroyed by this flow. Configuration/verification failure
aborts and cleans up only the newly created room, without a plaintext fallback.
Room sending and file preparation also retain an explicit OMEMO choice when
features/modules are temporarily unavailable, instead of falling back to plain
messages or files.

The creation form includes a group-image row with a preview, native photo/camera
selection, crop and removal before submission. The selected image is bounded to
512 pixels and published as PNG through the room vCard, preserving transparency.
The local avatar cache is updated only after successful publication. Publication
failure offers Retry or explicitly Continue without image. Name/image metadata
are stored on the server; the form explains that OMEMO protects messages and
attachments rather than that metadata.

GroupCreationChecks in the app-resolved Martin harness validates both protection
choices, default OMEMO, actual submitted form fields and refusal of missing
private-room features. The root-only live_private_group_creation_probe checks
the actual xmpp.de room contract with disposable accounts/rooms: membership-only,
hidden discovery, real member JIDs, outsider rejection and a vCard image round
trip. All created test resources are removed afterwards.
