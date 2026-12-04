Private XMPP.de push gateway
===========================

The gateway implements Siskin's XEP-0050 device registration and XEP-0357 push
component interface. It runs on obsi as ``push.xmpp.de`` and sends notifications
directly to Apple's production HTTP/2 APNs API for ``de.xmpp.siskin``. No Tigase
server or Tigase server binary participates in delivery.

Only accounts on ``xmpp.de`` can register. Publish requests are accepted only
from the local account server, and only for an existing unpredictable node.
Regular Apple device tokens and PushKit/VoIP tokens are stored separately.
Registration is idempotent and limited to 32 devices per account.

Privacy and delivery
--------------------

Prosody encrypts notification details using the per-account AES-128-GCM key
shared with the app. The gateway receives ciphertext and never receives that
decryption key. It refuses to relay plaintext notification summaries. Apple
receives the device token, the account JID used by Siskin to select a local key,
delivery metadata and encrypted notification details. The visible fallback alert
is the generic text ``Neue Nachricht``; sender names and message contents are
inside the encrypted payload.

The included Prosody encrypted-push module is based on the installed community
module at revision ``ca7feb293d55``. It uses Prosody 13's native AES-GCM function
to append an authentic tag instead of the upstream placeholder tag. The iOS
notification and VoIP handlers use CryptoKit to authenticate it before decoding.
The filters module also has a guard for empty notification pings. Their MIT
license is retained in ``prosody/LICENSE.prosody-modules``.

Pending notifications survive restarts in a SQLite outbox. Updates coalesce per
device and notification kind, without overwriting a pending important alert with
an unimportant one. Transient APNs failures retry with bounded backoff; expired
jobs and notifications rejected for invalid devices are discarded. Logs contain
operational status, not device/provider tokens or notification content.

Deployment on obsi
------------------

Runtime files:

* Code and isolated Python environment: ``/opt/xmpp-push``.
* Private config and APNs key: ``/etc/xmpp-push`` (not in Git).
* Device registrations and queued ciphertext: ``/var/lib/xmpp-push/state.sqlite3``.
* Service log: ``/var/log/xmpp-push/gateway.log``.
* SysV service: ``/etc/init.d/xmpp-push`` (enabled for boot).
* Prosody external component: ``127.0.0.1:5347``.
* Gateway HTTP listener: ``127.0.0.1:8765``.
* Apache TLS proxy: ``https://push.xmpp.de`` using the existing wildcard certificate.

The service runs as ``xmpp-push``. Its key and configuration are root-owned and
readable only by root and the dedicated service group. The state database is
mode 600. Staging copies of the APNs key should be removed after installation.
Neither the APNs key nor signing credentials belong in this repository or in
GitHub build logs.

The host-specific installer is ``deploy/install_obsi.py``. It backs up existing
host configuration under ``/var/backups/xmpp-push``, validates Prosody and Apache
before reloading, and creates the local component listener. Newly declared hosts
and modules must also be activated through the Prosody admin shell; a configuration
reload alone is insufficient. Review the installer before using it on another host.
For code updates, restart the gateway and reload any changed Prosody modules.

Operational checks::

    service xmpp-push status
    curl --fail https://push.xmpp.de/healthz
    prosodyctl shell module info xmpp_de_push xmpp.de

The HTTP API supports the two unregistration paths used by Siskin:
``/unregister-device/push.xmpp.de`` and
``/rest/push/unregister-device/push.xmpp.de``. Both require the account, provider
identifier and device token in JSON; a token only removes registrations for the
matching account. Requests are size- and rate-limited. Unknown routes return 404.

Verification
------------

Run the offline Python regression suite from this directory::

    python -m pip install -r requirements.txt
    python -m unittest discover -s tests -v

The suite covers registration ownership, malformed/foreign requests, resource
limits, discovery, encrypted payload requirements, durable queue state, coalescing,
retry scheduling, APNs signing/topic selection and HTTP unregistration.

``tests/prosody_crypto_probe.lua`` verifies the deployed module's authentic GCM
tag and rejection of tampering using synthetic data. ``tests/live_probe.py`` is
an explicit root-only integration probe for obsi: it creates two temporary XMPP
accounts, enables encrypted push, sends a synthetic message and Jingle proposal,
and checks both relay paths. It uses deliberately invalid all-zero device tokens,
so APNs must reject them with HTTP 400; no real recipient is notified. It then
unregisters the test device and deletes both accounts.

These probes passed on obsi. Actual notification delivery and CallKit behavior on
an iPhone still require a signed device/TestFlight build and real device tokens.

Future Android transport
------------------------

The installed implementation supports APNs only. An Android app can reuse the
XMPP component and account authorization, but needs another registration/provider
and delivery adapter for UnifiedPush or FCM. The existing ``notify.xmpp.de``
UnifiedPush service is a candidate for that separate integration. Its Android
distributor and app-side support must also be configured and tested. The Apple
key is not an Android credential.
