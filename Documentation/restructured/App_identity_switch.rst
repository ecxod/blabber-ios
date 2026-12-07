Vollständiger Wechsel zur Kennung de.xmpp.blabber
================================================

Christian hat am 7. Dezember 2026 ausdrücklich eine neue App für TestFlight
und App Store gewählt. Quellcode und Konfiguration sind vorbereitet. Es ist
noch kein Build, Upload, neuer öffentlicher TestFlight-Link oder App-Store-Release
erstellt worden. Die bisherige App wurde nicht aus dem Vertrieb genommen.

Identitäten
-----------

===================================== =========================================
Bereich                               Neue Kennung
===================================== =========================================
Haupt-App                             de.xmpp.blabber
Share-Erweiterung                     de.xmpp.blabber.Share
Benachrichtigungserweiterung          de.xmpp.blabber.NotificationService
Gemeinsame App-Gruppe                 group.de.xmpp.blabber.shared
Privater OpenPGP-Schlüsselbund        B7N29972VM.de.xmpp.blabber.openpgp
Push-Komponente                      push-blabber.xmpp.de
APNs-Topic                           de.xmpp.blabber
VoIP-Topic                           de.xmpp.blabber.voip
===================================== =========================================

Die drei Bundle-IDs wurden über die Apple-API registriert:

* Haupt-App: ``9N7V94NKHK``; App Groups und Push Notifications aktiviert.
* Share-Erweiterung: ``M9XSZ93J2Z``; App Groups aktiviert.
* Benachrichtigungserweiterung: ``6HWH99TN33``; App Groups aktiviert.

Nach Christians Portal-Zuordnung am 7. Dezember wurden alle drei neuen
Verteilungsprofile erzeugt und ihre Entitlements geprüft: Die neue App-Gruppe
ist in allen drei Profilen enthalten; die Haupt-App hat Produktions-Push und
Communication Notifications. Das vorhandene Verteilungszertifikat wurde
wiederverwendet; Zertifikat und Profile sind bis 4. Dezember 2027 gültig.
Die getrennten lokalen Signierungsdateien liegen unter
``~/.config/siskin-im/signing-blabber/``. Die bisherigen Dateien unter
``signing/`` bleiben erhalten.

Das neue ``IOS_SIGNING_BUNDLE.txt`` ist fertig, das GitHub-Actions-Secret aber
noch nicht ersetzt: In dieser WSL-Umgebung ist kein angemeldeter GitHub-API-
Zugang verfügbar. Der neue App-Store-Connect-Eintrag soll zunächst als
„Blabber iOS“ mit Hauptsprache Englisch (USA, ``en-US``) und SKU
``blabber-ios-v2`` angelegt. Apple hat dafür die neue App-ID ``6844179039``
bestätigt. Deutsch kann anschließend als zusätzliche Lokalisierung ergänzt
werden. Der endgültige Name bleibt „Blabber“; die Namensfreigabe des alten
Eintrags ist ein gesonderter Schritt vor Veröffentlichung.

Die Bundle-ID der bisherigen veröffentlichten App ``6843147928`` bleibt
``de.xmpp.siskin``. Apple erlaubt ihre Änderung nach dem ersten Build nicht.
Der bisherige TestFlight-Link gehört weiterhin zu dieser alten App und darf
nicht als Link für den neuen Eintrag ausgegeben werden.

Noch vor dem nächsten Build
--------------------------

1. Erledigt: Im Developer-Portal die App-Gruppe ``group.de.xmpp.blabber.shared`` anlegen
   und allen drei neuen Kennungen zuordnen. Das bloße Aktivieren von App Groups
   über die API erstellt diese Zuordnung nicht.
2. Erledigt: Für ``de.xmpp.blabber`` „Communication Notifications“ aktivieren. Der Versuch
   über die API wurde mit HTTP 409 abgewiesen; diese Berechtigung muss im Portal
   gespeichert werden. Broadcast und Time Sensitive Notifications sind hierfür
   nicht erforderlich.
3. Erledigt: Einen neuen App-Store-Connect-App-Eintrag mit Bundle-ID
   ``de.xmpp.blabber`` anlegen. Der neue Eintrag ``6844179039`` bedient sowohl TestFlight als auch
   den App Store. Plattform iOS, Hauptsprache Englisch (USA, ``en-US``), SKU
   ``blabber-ios-v2``; weiterhin kostenlos und möglichst weltweit. Deutsch kann
   danach als zusätzliche Lokalisierung hinzugefügt werden.
4. Den Namen koordinieren: „Blabber“ wird bereits vom alten Eintrag belegt.
   Apple verlangt eine Namensänderung per Update oder das Entfernen des alten
   App-Store-Connect-Eintrags, bevor ein neuer Eintrag denselben Namen in
   derselben Sprache verwenden kann. Entfernen aus dem Verkauf allein ist
   nicht als Freigabe des Namens zugesichert. Für die Vorbereitung kann ein
   vorläufiger abweichender Eintragsname verwendet werden; vor der öffentlichen
   Freigabe ist die endgültige Namensübernahme zu klären. Der Anzeigename auf
   dem iPhone bleibt „Blabber“. Den alten Eintrag nicht vorschnell entfernen.
5. Profile und Entitlement-Prüfung erledigt: Neue App-Store-Verteilungsprofile
   für alle drei neuen IDs erzeugen, die neue App-Gruppe und erforderlichen
   Entitlements prüfen. Noch offen: das Actions-Secret ``IOS_SIGNING_BUNDLE``
   ersetzen. Das vorhandene gültige
   Team-Verteilungszertifikat kann wiederverwendet werden. Alte Zertifikate,
   Profile und lokale Schlüssel nicht widerrufen oder überschreiben.
6. Die neue Push-Instanz wie unten beschrieben in Betrieb nehmen. Tatsächliche
   APNs- und CallKit-Zustellung sind erst mit einem neuen Geräte-Build prüfbar.

Die lokalen Apple-Vorbereitungsdaten liegen geschützt außerhalb des Git-Repos
in ``~/.config/siskin-im/app-store/new-blabber-identity.json``. Ein neuer numerischer
App-Store-App-Identifier ist noch nicht vorhanden. Das Upload-Werkzeug prüft
die Bundle-ID und lehnt den alten App-Eintrag bzw. die alte IPA ab.

Push während des Übergangs
--------------------------

Der bestehende Dienst ``push.xmpp.de`` bleibt für ``de.xmpp.siskin`` bestehen.
Das neue Backend wird separat mit eigener Datenbank, Dienstkennung und
HTTP-Port 8766 eingerichtet. Alte Gerätetokens dürfen nicht unter dem neuen
APNs-Topic versendet werden. Vorbereitete Dateien:

* ``Backend/deploy/config.blabber.example.json``
* ``Backend/deploy/blabber-push.init``
* ``Backend/deploy/push-blabber.xmpp.de.conf``

Für die neue Instanz auf obsi sind ``/opt/blabber-push``, ``/etc/blabber-push``,
``/var/lib/blabber-push``, ``/var/log/blabber-push`` und ein eigener Dienstnutzer
``blabber-push`` vorgesehen. Die bestehende Installation unter ``xmpp-push``
darf dafür nicht überschrieben werden. Der bisherige Installer installiert
weiterhin ausschließlich den alten Dienst und ist kein Installer für die neue
Instanz. Die Beispieldateien enthalten keine echten Geheimnisse.

Prosody erhält eine zusätzliche lokale Komponente ``push-blabber.xmpp.de``
mit eigenem Komponentengeheimnis auf dem bestehenden lokalen Port 5347.
``mod_xmpp_de_push.lua`` schützt beide Komponenten vor unverschlüsselter
Registrierung und unterdrückt leere Pings. Der neue Code akzeptiert nur die
fest zugeordneten Paare aus Komponenten-JID und APNs-Topic.

Der neue HTTP-Host benötigt einen passenden DNS-Eintrag und ein Zertifikat,
das ``push-blabber.xmpp.de`` abdeckt. Die Apache-Vorlage verwendet die
bisherigen Zertifikatspfade; die tatsächliche Domain-Abdeckung ist vor der
Aktivierung zu prüfen. Ein Team-APNs-Schlüssel kann nur wiederverwendet werden,
wenn sein Geltungsbereich die neue App erlaubt. Ein an die alte App gebundener
Schlüssel genügt nicht. Benachrichtigungsinhalte bleiben verschlüsselt.

Nutzer, TestFlight und Veröffentlichung
-------------------------------------

Die neue Bundle-ID bedeutet eine separate Installation und einen eigenen
App-Datenbereich, einschließlich neuem Schlüsselbund. Konten, lokale Archive
und Schlüssel werden nicht durch ein Update automatisch übernommen. Vor
einem Entfernen der alten Installation müssen Nutzer ihre privaten
OpenPGP-Schlüssel sichern und anschließend in der neuen App importieren.
Private Kontaktangaben aus XEP-0049 sind kontogebunden und können nach der
Anmeldung wieder geladen werden.

Nach einem ausdrücklich freigegebenen grünen Build folgen Upload in den neuen
App-Eintrag, interner Gerätetest, neue externe TestFlight-Gruppe, gegebenenfalls
Beta-Prüfung und ein neuer öffentlicher Einladungslink. Anschließend werden
Webseite und Download-Verweise auf die neuen Links umgestellt. Die neue
App-Store-App benötigt vollständige Metadaten, Screenshots, Datenschutzangaben,
Preis-/Länderfreigaben und eigene Apple-Prüfung. Alte Bewertungen, Tester und
Installationen werden nicht automatisch zum neuen App-Eintrag umgezogen.

Das Ende der alten Verfügbarkeit und alter TestFlight-Builds wird bewusst mit
der Bereitstellung des neuen Eintrags koordiniert. Die alte installierte App
und ihre Daten werden durch diese Quellcode-Vorbereitung nicht gelöscht.

Der Screenshot-Workflow verlangt künftig den ausdrücklich ausgewählten grünen
``ios-build-*``-Tag der neuen App als ``validated_build_ref``; bei Tag-Auslösung
kommt er aus ``STORE_VALIDATED_BUILD_REF``. Er verweigert Tags der alten
App-Identität und verwendet nicht das alte Simulatorpaket von Build 74.

Referenzen
----------

* https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/
* https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/
* https://developer.apple.com/help/account/identifiers/enable-app-capabilities
