# Siskin IM for XMPP.de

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

Apple APNs remains the delivery service for iOS notifications. XMPP federation
and WebRTC peer connections are not disabled by these app-side restrictions.

See [deployment and Apple configuration](Documentation/restructured/XMPP_de.rst)
for the network policy, app identifiers and remaining setup. Protocol identifiers,
copyright notices and library names containing `tigase` do not designate runtime
connections to Tigase. Upstream libraries are fetched from GitHub during builds.

## Builds and releases

[GitHub Actions](https://github.com/ecxod/siskin-im/actions) checks the deployment
policy and builds the app and extensions for the iOS Simulator. Successful pushes
to master produce a [source release](https://github.com/ecxod/siskin-im/releases).
These releases do not contain a signed, installable iPhone app.

The [private push gateway](Backend/README.rst) is deployed on obsi using our own
APNs credentials. Device/TestFlight distribution still requires signing with our
Apple Developer account. The upstream App Store app uses a different app identity
and push service; it is not this fork.

## Development

On macOS with Xcode installed:

```sh
bash update-frameworks.sh
swiftc -swift-version 5 Shared/DeploymentPolicy.swift Tests/DeploymentPolicyTests.swift -o /tmp/deployment-policy-tests
/tmp/deployment-policy-tests
xcodebuild -project SiskinIM.xcodeproj -scheme 'Siskin IM' \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

## Attribution and license

Siskin IM is developed by Tigase, Inc. This repository contains an independent
deployment-specific fork. Upstream copyright notices are retained.

Copyright (c) 2004 Tigase, Inc. Licensed under GPL version 3;
see [COPYING](COPYING).
