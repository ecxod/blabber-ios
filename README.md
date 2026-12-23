# Blabber — XMPP.de Messenger for iOS

An iPhone and iPad XMPP client based on Siskin IM by Tigase, Inc., restricted to
the XMPP.de infrastructure.

## Infrastructure

- Accounts: only `user@xmpp.de`.
- XMPP connections: direct TLS to `xmpp.de:5223`, including account registration
  and the share extension.
- Push: exclusively `push.xmpp.de`, with no third-party discovery or fallback.
- Uploads, downloads and remote profile images: HTTPS on `xmpp.de` and its
  subdomains, with the same restriction applied to redirects.
- Calls: ICE services advertised by our server on `xmpp.de` or its subdomains;
  no public STUN fallback.
- Automatic web link previews are disabled.
- Optional public OpenPGP key lookup uses `keys.openpgp.org` and
  `keyserver.ubuntu.com`. It searches the peer's JID and explicitly linked contact
  email addresses; it never uploads the address book. Disable it in Chat settings.

Apple APNs remains the delivery service for iOS notifications. XMPP federation
and WebRTC peer connections are not disabled by these app-side restrictions.

See [deployment and Apple configuration](Documentation/restructured/XMPP_de.rst)
for the network policy, app identifiers and remaining setup. Protocol identifiers,
copyright notices and library names containing `tigase` do not designate runtime
connections to Tigase. Upstream libraries are fetched from GitHub during builds.

## Builds and releases

[GitHub Actions](https://github.com/ecxod/blabber-ios/actions) runs checks and creates
signed iPhone archives only for `ios-build-*` tags (or an explicit manual run).
Pushing to master does not start a second build. Pull requests also compile the
iOS Simulator app. Signed [releases](https://github.com/ecxod/blabber-ios/releases)
include the IPA and its SHA-256 checksum; `source-release-*` tags run source checks.

The [private push gateway](Backend/README.rst) is deployed on obsi using our own
APNs credentials. Device/TestFlight distribution still requires signing with our
Apple Developer account. The upstream App Store app uses a different app identity
and push service; it is not this fork.

## Classic OpenPGP attachments

Incoming `.pgp` / `.gpg` attachments (including `photo.jpg.pgp`) are decrypted
with the receiving account's stored private keys before being cached or previewed.
The original filename extension and media type are restored for the normal image,
audio or video preview. Tap an encrypted file cached by an older build to decrypt
it locally. OpenPGP key attachments still open the key import screen.

Unsigned classic files are supported; embedded signatures must validate against
an assigned, trusted key for the actual sender. Damaged files and unavailable
keys leave the attachment in the retryable error state. Limits are 20 MiB for
the encrypted download and 16 MiB for the decrypted/decompressed file.

## Emoji reactions and messages

Long-press a message on iOS 14 or newer for six quick reactions and a **+** above
its preview, with message actions below it. **+** opens an offline emoji sheet
with categories, German/English search and skin tone variants. It bundles the
complete Unicode 18.0 catalog and offers sequences supported by the device's
emoji font. The old reaction details screen also opens the same picker.

Messages containing exactly one emoji (including a family, flag or skin tone
sequence) appear large in their own bubble. Mixed text and multiple emojis keep
the normal message style. Forwarding uses the iOS share sheet; **Delete locally**
removes the message only from this installation, with confirmation.

Catalog sources and checksums are pinned in `Tools/generate_emoji_catalog.py`;
run that script to regenerate the bundled data. Unicode's license is bundled
beside the catalog. No emoji catalog or search terms are fetched at runtime.

## Group ownership and moderation

Group owners can edit the server-side name, avatar and subject through **Manage
group**. Owners can prepare an existing room for OMEMO or OpenPGP: the room becomes
hidden, members-only and non-anonymous, current participants keep membership,
and the server's privacy settings and complete membership list are checked before
the device's outgoing encryption is selected. Other devices choose their own
message encryption; this does not retroactively encrypt history.

The participant list offers role and affiliation actions according to current
XEP-0045 privileges. Owners can appoint administrators/owners; owners and admins
can assign moderators and manage permanent memberships/bans, including offline
users. Moderators can kick and control voice within their authority. Banning
requires owner/admin affiliation, and muting requires a moderated room. An owner
can enable moderation in group settings. Actions recheck permissions and occupant
identity at confirmation; the server remains authoritative.

Encrypted sends require a complete, current member snapshot. Offline members
remain recipients. Membership changes invalidate snapshots and obsolete requests
cannot restore removed recipients; an in-flight encryption is checked again before
sending. A retryable failed message is kept while membership is unavailable.

## Development

On macOS with Xcode and Go 1.27.5 installed:

```sh
bash update-frameworks.sh
python3 Tools/install_sdk_privacy.py
bash Tools/build_openpgp.sh
swiftc -swift-version 5 Shared/DeploymentPolicy.swift Tests/DeploymentPolicyTests.swift -o /tmp/deployment-policy-tests
/tmp/deployment-policy-tests
xcodebuild -project SiskinIM.xcodeproj -scheme 'Siskin IM' \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

For a local ARM64 compilation with Xcode 27.3, which rejects the project's iOS 13
deployment target, supply iOS 15 only on the command line:

```sh
xcodebuild -project SiskinIM.xcodeproj -scheme 'Siskin IM' \
  -configuration Debug -destination 'generic/platform=iOS' \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=YES IPHONEOS_DEPLOYMENT_TARGET=15.0 \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

This compiles the app and both extensions without an installed simulator runtime.
It does not change the checked-in iOS 13 deployment target or the signed release
workflow. The resulting unsigned app is a compilation check, not an App Store IPA.

## Attribution and license

Siskin IM is developed by Tigase, Inc. This repository contains an independent
deployment-specific fork. Upstream copyright notices are retained.

Copyright (c) 2004 Tigase, Inc. Licensed under GPL version 3;
see [COPYING](COPYING). GitHub recognizes this file as the repository license.

The XMPP.de server restriction above describes the official build's configuration.
It is not an additional license condition: recipients retain the GPL rights to
modify and redistribute the code, including its server configuration. We do not
replace the inherited GPL with a server-restricted custom license.

Bundled artwork and dependencies retain their respective licenses; see
[Blabber artwork](Artwork/Blabber/LICENSE),
[OpenPGP notices](SiskinIM/openpgp/OpenPGP-Licenses.txt), and the dependency sources.

## Call & Chat Preview 7.7.2

Use the chat button in an ongoing call to keep talking while using Blabber.
Return through the green call bar or “Return to call” in the chat menu.
Behavior and M1 validation: [call navigation](Documentation/call-navigation.md).

The current iPhone minimum is **iOS 15** (approved 23 December 2026). iPhone and
Simulator builds run exclusively on the M1; GitHub hosts source, tags and release
artifacts. See `Tools/build_m1_iphone.py` and the call-navigation document for the
local signing/archive/export workflow.
