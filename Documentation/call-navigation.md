# Call and chat navigation

The call screen has a chat button at the top right. It minimizes only the UI;
the CallManager, CallKit call and existing WebRTC session remain active. A green
“Return to call” bar identifies the peer above the main app navigation. It reserves
safe-area space, supports Dynamic Type and VoiceOver, and can be used after
switching to another conversation. The chat menu offers “Return to call” while a
call is active. Call actions from the roster/history also return to that session.

The same call controller is retained and shown again, preserving media renderers
and controls. Mute reflects the session state, including CallKit changes. New
outgoing registrations are rejected while another call is active. An unanswered
incoming call cannot be accepted by tapping a chat call action.

Returning from the background preserves deliberate minimization. Rapid minimize/
resume and ending during a UIKit transition are reconciled on the main queue.
The end of a minimized call removes the bar without dismissing an attachment
picker or other unrelated modal controller. Late callbacks from a previous call
cannot remove a newer call's screen. New strings are provided in DE/EN/ES/PL.

## Validation

Run `python3 Tools/check_call_navigation.py` on the ARM64 M1 with an installed iOS
Simulator runtime. It builds an isolated UIKit fixture around the unchanged
production navigation coordinator. Dedicated temporary iPhone/iPad devices are
created and deleted; existing Simulator devices and account data are not used.
The fixture uses the scene lifecycle required by SDK 27.

The iPhone and iPad checks passed: the same call screen and control state survive
navigation, local test audio continues, text in another chat is retained, the
return button works, app activation preserves minimization, rapid resume does not
duplicate screens, an ended call does not dismiss a replacement call or an
unrelated attachment sheet, and safe-area space is restored after ending.
The fixture does not establish a real XMPP/WebRTC call or send a message/photo.

## M1 release workflow

Christian approved iOS 15 as the new minimum on 23 December 2026. The app and both
extensions now use that target without a command-line override. The single-scene
lifecycle forwards foreground/background handling, XMPP URLs and user activities
to the existing app delegate. The App Store Connect API key remains on WSL.

All iPhone and Simulator builds run on the M1 over SSH. The former GitHub Actions
build and screenshot-build workflows were disabled at Christian's request.
`Tools/build_m1_iphone.py` creates a private source snapshot from a clean commit,
installs the approved local distribution identity into a separate build keychain,
verifies/packs the pinned SDKs, builds the native library from source, archives
and exports the signed IPA with both extensions. Signing adjustments stay in the
snapshot. The signing-bundle environment is not forwarded to Xcode build phases.

Example on the M1:

```sh
/opt/homebrew/bin/python3.13 Tools/build_m1_iphone.py --build-number 152 \
  --output "$HOME/Library/Caches/BlabberBuild/call-chat-152"
```

The default signing bundle lives outside Git at
`~/.config/blabber-build/signing.bundle` (mode 0600, private parent). The private
output directory contains build logs, the archive/export and `Blabber.ipa`,
`IPA-info.json`, `SHA256SUMS`. Upload only the explicit IPA/public metadata;
never publish the private staging directory or signing material.

Live iPhone/Android audio/video calls, media sharing and background/foreground
transitions still need confirmation with the signed build. Simulator navigation
and unsigned compilation alone do not prove a successful real-device call.

### Verified local release checkpoint

On 23 December 2026 the M1 exported version 7.7.2 build 152 from source
`afc4e4dda6137ad41062c93643a67b01451a1e52` with Xcode 27.3. The archive and
IPA passed signing, SDK-origin and privacy preflight for the app and both
extensions; the exported minimum OS is 15.0. The official Apple WWDR G3
intermediate certificate was installed for the distribution certificate chain.
The App Store Connect API key was not transferred to the M1.

The complete app also built for the Simulator and passed an account-free start,
background/foreground return in the same process, and an XMPP URL open without
an exception. Existing simulator devices and personal accounts were not used.
The isolated iPhone/iPad navigation checks and call-end/duplicate-delivery tests
also passed. Real-device call/media checks remain pending.
