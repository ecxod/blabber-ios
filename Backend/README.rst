Private XMPP.de push gateway
===========================

The new ``de.xmpp.blabber`` identity has a separate, prepared configuration at
``deploy/config.blabber.example.json`` for ``push-blabber.xmpp.de``. The original
deployment below continues to serve the old app during the transition. See
``Documentation/restructured/App_identity_switch.rst`` for the coordinated
TestFlight/App Store switch and deployment prerequisites. The isolated new
instance is deployed separately on obsi. On 21 December 2026, APNs accepted
real-device VoIP pushes after the new app topic was added to the existing key.
Android-to-iPhone calls with the iPhone app in the background were confirmed on
physical devices; see the APNs incident section in the identity-switch document.

The gateway implements the compatible XEP-0050 device registration and XEP-0357
push component interface. Current Blabber uses ``push-blabber.xmpp.de`` and
Apple's production APNs topic ``de.xmpp.blabber`` (plus ``.voip`` for calls).
Use ``deploy/config.blabber.example.json`` for this app. The generic historical
``deploy/config.example.json`` and ``push.xmpp.de`` instance belong exclusively
to the separate old app, whose device tokens cannot be reassigned to Blabber.
No Tigase server or Tigase server binary participates in delivery.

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
operational status, not device/provider tokens or notification content. APNs
rejections include only a documented error identifier (for example
``BadDeviceToken``); unexpected response bodies remain private. Accepted VoIP
notifications are logged separately so transport acceptance can be distinguished
from an APNs rejection. Acceptance does not confirm that the phone rang.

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

The new Blabber deployment uses its own service account, database, configuration,
APNs topic and Prosody component secret:

* Code and isolated Python environment: ``/opt/blabber-push``.
* Private config and APNs key: ``/etc/blabber-push`` (not in Git).
* Device registrations and queued ciphertext: ``/var/lib/blabber-push/state.sqlite3``.
* Service log: ``/var/log/blabber-push/gateway.log``.
* SysV service: ``/etc/init.d/blabber-push`` (enabled for boot).
* Gateway HTTP listener: ``127.0.0.1:8766``.
* Apache TLS proxy: ``https://push-blabber.xmpp.de`` using the existing
  ``*.xmpp.de`` certificate.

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
so APNs must reject them with HTTP 400 and the explicit ``BadDeviceToken``
reason on both paths; no real recipient is notified. The probe requires the
current gateway reason logging. Generic HTTP 400 or ``TopicDisallowed`` results
are not a successful probe. Invalid-token checks do not replace a real-device
test of topic authorization and CallKit delivery. It then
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


Group push on muc.xmpp.de
------------------------

``prosody/mod_muc_offline_delivery.lua`` implements the room registration
extension used by Siskin/Blabber, based on Prosody community module version 7,
revision ``4abb33a15897`` (MIT). Its source rock was downloaded from
https://modules.prosody.im/rocks/mod_muc_offline_delivery-7-1.src.rock with SHA256
``1e742359fe7c989f35435dc44ac33f31c4a0007a489626480810dc520a141489``.
The protocol namespace containing ``tigase.org`` is an XML identifier; delivery
remains on our MUC/account server and ``push.xmpp.de`` before APNs.

Enable ``muc_offline_delivery`` only under the ``muc.xmpp.de`` MUC component.
``muc_offline_delivery_default = true`` enables absent members with a reserved
nickname unless they explicitly opted out. Local registration handlers update
preferences without changing the nickname and return the stored setting. They
retain private-room membership restrictions, reject banned users and nick
conflicts, and allow local users to register in public rooms without relaxing
Prosody's global ``allow_unaffiliated_register`` option. Self-echoes are ignored.
No reload of the MUC core or disconnect of existing room occupants is needed.

The account push filters treat rooms explicitly listed in the app's group rules
as known, independently of the contact roster. Muted rules still block; unknown
rooms and unknown direct senders retain the unknown-contact filter. Mentions
recognize XEP-0372 references (including percent-encoded nicknames), with an
``@nickname`` text fallback for older unencrypted clients without reference
metadata. The app emits reference metadata for group mentions before OMEMO
encryption; message bodies stay encrypted.

Load/update the reviewed plugins using ``prosodyctl check config`` and the admin
shell's ``config reload`` / ``module load`` or ``module reload`` for
``muc_offline_delivery`` on ``muc.xmpp.de`` and ``cloud_notify_filters`` on
``xmpp.de``. Keep configuration/plugin backups under ``/var/backups/xmpp-push``.
The already reviewed host was updated without restarting the account service.

Offline module checks (no network)::

    lua5.4 tests/muc_offline_delivery_probe.lua prosody/mod_muc_offline_delivery.lua prosody/mod_cloud_notify_filters.lua

The workflow runs the same checks from the repository root.
``tests/live_muc_probe.py`` is a root-only obsi integration test. It creates two
disposable accounts and a room, verifies registration on/off/on with the same
nickname, enables encrypted push with the unknown-contact filter and a
mentions-only rule, and disconnects the recipient. Ordinary text must not queue
a notification; a targeted room-nickname reference must reach our private
outbox. The probe authenticates/decrypts that synthetic notification and checks
group identity, nickname and mutable-content metadata. It uses only an invalid
APNs token and cleans up the room, accounts and push registration. Both this
probe and the existing direct-message/VoIP probe passed on obsi. Actual alerts
on a physical iPhone still need testing with its real token.


Registration notification country suffix
----------------------------------------

``mod_registration_geoip.lua`` adds ``$countrysuffix`` to the existing
``mod_watchregistrations`` event before it formats its message. It uses only the
local GeoLite2-Country.mmdb country name, never a city/coordinate or HTTP lookup.
The host template is ``User $username ($username@$host) just registered on $host
from IP $ip$countrysuffix``. Known countries produce e.g. `` from Germany``;
missing/private/unknown IPs, administrative registrations and unavailable data
produce an empty suffix. Recipients and registration behavior are unchanged.

On obsi, the existing database is ``/var/lib/GeoIP/GeoLite2-Country.mmdb``. The
module reloads it hourly; a temporarily failed refresh retains its last working
snapshot. Pure-Lua mmdblua (MIT, pinned in ``vendor/mmdblua/UPSTREAM``) is installed
as ``/usr/local/share/lua/5.4/mmdb/init.lua``. No additional daemon, network API or
registration-IP history is introduced. Existing GeoIP database updates remain.

The xmpp.de host enables ``registration_geoip`` and sets the notification template;
the module is installed in the configured custom plugin directory
``/var/lib/prosody/custom_plugins/share/lua/5.4/``. Validate with ``prosodyctl check
config``, reload config, load/reload ``registration_geoip xmpp.de`` and reload
``watchregistrations xmpp.de``. No Prosody restart or client disconnection is
required. Backups are under ``/var/backups/xmpp-push/registration-geoip-*``.

CI runs ``lua5.4 Backend/tests/registration_geoip_unit.lua`` with mock database
records. The real server-side reader/IP/database contract is checked with
``lua5.4 Backend/tests/registration_geoip_probe.lua PATH_TO_MODULE``. That probe
neither creates accounts nor sends notifications. GeoIP gives the country
associated with an IP, without establishing the person's physical location.
