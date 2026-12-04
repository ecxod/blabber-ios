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
* The push component is always ``push.xmpp.de``. Discovery does not select other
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

* Main app: ``de.xmpp.siskin`` (Push Notifications, App Groups and Communication
  Notifications).
* Share extension: ``de.xmpp.siskin.Share`` (App Groups).
* Notification service extension: ``de.xmpp.siskin.NotificationService`` (App Groups).
* App Group shared by all three: ``group.de.xmpp.siskin.shared``.

The app and share extension also share the keychain group
``$(AppIdentifierPrefix)de.xmpp.siskin``. These identifiers form a separate app;
data from the upstream app's groups is not migrated automatically.

Register the identifiers and App Group in the owner's Apple Developer account,
then create an APNs key or certificate authorized for this app. Private keys,
signing certificates and provisioning credentials must never be committed.
The private push gateway and its HTTPS endpoint are deployed on obsi; see
``Backend/README.rst`` for service paths, safeguards and integration probes.
The signed device/TestFlight build and real iPhone delivery test still need setup.

Validation
----------

GitHub Actions runs offline regression checks for account domains, push component
IDs, HTTPS host boundaries, redirects and authenticated push decryption, then builds the app and extensions for
the iOS Simulator without signing. A source release is published only after those
checks succeed on a push to master. Simulator validation does not test APNs
delivery. End-to-end notification delivery must be tested with the deployed
gateway and a correctly signed app on an iPhone. The gateway's Python protocol
and APNs boundary tests also run on GitHub Actions before release publication.
