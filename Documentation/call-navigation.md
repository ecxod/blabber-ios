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
The fixture uses the scene lifecycle required by SDK 27; the shipping app still
uses the existing iOS 13 deployment model and established Xcode 26.3 release path.

The iPhone and iPad checks passed: the same call screen and control state survive
navigation, local test audio continues, text in another chat is retained, the
return button works, app activation preserves minimization, rapid resume does not
duplicate screens, an ended call does not dismiss a replacement call or an
unrelated attachment sheet, and safe-area space is restored after ending.
This fixture does not establish a real XMPP/WebRTC call or send a message/photo.

The complete app and both extensions compile unsigned on the M1 with Xcode 27.3
and a command-line iOS 15 test override. The project still declares iOS 13. The
M1 has no Apple signing identity; its successful build is not an installable
TestFlight/App Store binary. Live iPhone/Android audio/video calls, media sharing
and background/foreground transitions require confirmation with the signed build.
