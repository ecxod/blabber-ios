Vollständiger Wechsel zur Kennung de.xmpp.blabber
================================================

Aktueller Abgleich vom 22. Dezember 2026
---------------------------------------

Die eingereichte IPA 7.7.1 (149) enthält ausschließlich die Hauptkennung
``de.xmpp.blabber`` sowie ``.Share`` und ``.NotificationService``. Xcode-Ziele,
App-Gruppen und Schlüsselbundgruppen verwenden die unten aufgeführten neuen
Kennungen. Der aktive Blabber-Dienst auf obsi verwendet
``push-blabber.xmpp.de``, APNs-Topic ``de.xmpp.blabber`` und Production.

``Tools/check_app_identity.py`` prüft Projekt, Entitlements, Push-Ziel und die
Blabber-Konfigurationsvorlage vor weiteren Builds. Sechs Regressionstests
verhindern versehentliche Rückwechsel. Die IPA-Prüfung beim Apple-Upload weist
zusätzlich Binärdateien mit der alten Kennung zurück. Beispiele und Archive des
getrennten Altdienstes sowie negative Testfälle bleiben ausdrücklich als solche
gekennzeichnet; sie sind keine Konfigurationsvorlage für die aktuelle App.

Historischer Ablauf des Wechsels
-------------------------------

Christian hat am 7. Dezember 2026 ausdrücklich eine neue App für TestFlight
und App Store gewählt. Am 10. Dezember wurde Version 7.5.0, Build 88, erfolgreich
gebaut und in den neuen App-Eintrag hochgeladen. Apple meldet ``VALID`` und
``IN_BETA_TESTING`` für interne Tests. Die externe Beta-Prüfung steht auf
``WAITING_FOR_BETA_REVIEW``. Die bisherige App wurde nicht aus dem Vertrieb genommen.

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

Das neue GitHub-Actions-Secret ``IOS_SIGNING_BUNDLE`` ist installiert; der
Profilimport wurde in den iOS-Läufen erfolgreich geprüft. Die lokale WSL-CLI
ist inzwischen als ``ecxod`` bei GitHub angemeldet. Der neue App-Store-Connect-
Eintrag heißt vorläufig „Blabber iOS“, Hauptsprache Englisch (USA, ``en-US``),
SKU ``blabber-ios-v2``, App-ID ``6844179039``. Der endgültige Name bleibt
„Blabber“; die Namensfreigabe des alten Eintrags ist ein gesonderter Schritt
vor Veröffentlichung im App Store.

Die Bundle-ID der bisherigen veröffentlichten App ``6843147928`` bleibt
``de.xmpp.siskin``. Apple erlaubt ihre Änderung nach dem ersten Build nicht.
Der bisherige TestFlight-Link gehört weiterhin zu dieser alten App und darf
nicht als Link für den neuen Eintrag ausgegeben werden.

Vorbereitung des Kennungswechsels
--------------------------------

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
   Entitlements prüfen. Das Actions-Secret ``IOS_SIGNING_BUNDLE`` wurde ersetzt.
   Das vorhandene gültige Team-Verteilungszertifikat wird wiederverwendet. Alte Zertifikate,
   Profile und lokale Schlüssel nicht widerrufen oder überschreiben.
6. Die neue Push-Instanz wie unten beschrieben in Betrieb nehmen. Tatsächliche
   APNs- und CallKit-Zustellung sind erst mit einem neuen Geräte-Build prüfbar.

Die lokalen Apple-Vorbereitungsdaten liegen geschützt außerhalb des Git-Repos
in ``~/.config/siskin-im/app-store/new-blabber-identity.json``. Der neue numerische
App-Store-App-Identifier ist ``6844179039``. Das Upload-Werkzeug prüft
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

Die neue Instanz ist auf obsi unter ``/opt/blabber-push``, ``/etc/blabber-push``,
``/var/lib/blabber-push`` und ``/var/log/blabber-push`` mit dem eigenen
Dienstnutzer ``blabber-push`` installiert. Die bestehende Installation unter
``xmpp-push`` bleibt unverändert. Der bisherige Installer installiert weiterhin
ausschließlich den alten Dienst und ist kein Installer für die neue Instanz.
Die neue Health-URL ``https://push-blabber.xmpp.de/healthz`` antwortet mit
HTTP 200; die Zustellung mit einem signierten Blabber-Build und echtem Gerät
steht noch aus.

Prosody erhält eine zusätzliche lokale Komponente ``push-blabber.xmpp.de``
mit eigenem Komponentengeheimnis auf dem bestehenden lokalen Port 5347.
``mod_xmpp_de_push.lua`` schützt beide Komponenten vor unverschlüsselter
Registrierung und unterdrückt leere Pings. Der neue Code akzeptiert nur die
fest zugeordneten Paare aus Komponenten-JID und APNs-Topic.

Der neue HTTP-Host hat einen passenden DNS-Eintrag und verwendet das vorhandene
Wildcard-Zertifikat für ``*.xmpp.de``. Ein APNs-Schlüssel wurde für die Instanz hinterlegt. Die Zustellung auf
echten Geräten wurde am 21. Dezember 2026 nach Ergänzung der Topic-Freigabe
bestätigt (siehe nachfolgender Abschnitt). Benachrichtigungsinhalte bleiben verschlüsselt.

APNs-Topic-Freigabe und Gerätetest vom 21. Dezember 2026
------------------------------------------------------

Die Serverdiagnose zeigte für normale und VoIP-Benachrichtigungen den Fehler
``HTTP 400, TopicDisallowed``. Beim vorhandenen APNs-Schlüssel war zunächst nur
``de.xmpp.siskin`` freigegeben. Die neue App-Kennung ``de.xmpp.blabber`` fehlte.

Im Apple-Developer-Portal wurde ``de.xmpp.blabber`` zusätzlich freigegeben;
``de.xmpp.siskin`` blieb für den bisherigen Dienst erhalten. Die Share- und
NotificationService-Erweiterungen sind keine eigenen Push-Ziele dieser Gateways.
Die Gateway-Konfiguration verwendet weiterhin Production sowie
``de.xmpp.blabber`` und für VoIP ``de.xmpp.blabber.voip``.

Nach Neustart ausschließlich des Blabber-Push-Dienstes wurden Verbindung und
Provider-Token neu aufgebaut. Der Healthcheck war erfolgreich. APNs bestätigte
VoIP-Anfragen am 21. Dezember um 09:18:02, 09:18:17 und 09:18:38 UTC mit HTTP 200.
Der Gerätetest bestätigte anschließend Android-zu-iPhone-Anrufe, während die
Blabber-App auf dem iPhone im Hintergrund war. Diese Freigabekorrektur benötigte
keinen neuen iPhone-Build.

Die Gegenrichtung wird mit Android 3.1.11 (356) gesondert geprüft: Die Version
verbessert die Anrufanzeige im sichtbaren Chat, nutzt native Android-
Anrufbenachrichtigungen und bietet einen Einstellungslink zur Vollbild-Freigabe.
Eine erfolgreiche APNs-Annahme bestätigt den Transport; Klingeln und Gespräch
müssen zusätzlich auf den Geräten geprüft werden.

Die Transportprobe mit absichtlich ungültigen Gerätetokens prüft jetzt den
konkreten Fehlergrund ``BadDeviceToken``. Ein pauschaler HTTP-400-Status konnte
auch eine fehlende Topic-Freigabe verdecken und genügt nicht als Prüfergebnis.
Auch ein ``BadDeviceToken``-Ergebnis ersetzt keinen positiven Gerätetest.

Nutzer, TestFlight und Veröffentlichung
-------------------------------------

Am 10. Dezember 2026 wurden im neuen Eintrag die interne Gruppe „Interne
Vorbereitung“ und die externe Gruppe „Öffentlicher Testlink“ angelegt. Christian
ist der internen Gruppe mit einem eigenen Testerdatensatz der neuen App
zugeordnet; die Tester-ID des alten Eintrags konnte nicht übernommen werden.
Deutsche und englische Beta-Beschreibungen, Feedback-Adresse und vorhandene
Review-Kontaktdaten einschließlich des bestehenden Demo-Zugangs sind eingerichtet.
Zugangsdaten werden ausschließlich außerhalb des Repositorys gespeichert.

Build 88 wurde im grünen Actions-Lauf
https://github.com/ecxod/blabber-ios/actions/runs/48517729993 aus Commit
``bcd3a838b41d3d62d5015fb94342495d267082b2`` gebaut. Tag und IPA-Release:
https://github.com/ecxod/blabber-ios/releases/tag/ios-build-20261210-3.
Der native Test hat zuvor einen rekursiven Zugriff auf ``UIButton.titleLabel``
in der Geometrieberechnung des Verschlüsselungsbuttons aufgedeckt. Die feste
Caption-Schrift beseitigt den Absturz; der Composer-Regressionslauf prüft die
Initialisierung und das Umschalten des Sendebuttons in einem sichtbaren Fenster.

Christian ist intern eingeladen; beide Gruppen enthalten Build 88. Neuer
öffentlicher Link ausschließlich für ``de.xmpp.blabber``:
https://testflight.apple.com/join/ZX2MUDMG. Externe Installation setzt die
Freigabe der ersten Beta durch Apple voraus. Der alte Link gehört weiterhin
zur alten App. TestFlight-Beschreibungen und Testhinweise erklären die separate
Installation und die notwendige Sicherung privater Schlüssel.

Apple hat den Build akzeptiert und zwei künftige Vorgaben angekündigt:
Ab April 2027 sind mindestens das iOS-27-SDK/Xcode 27 und iOS 15 als Deployment-
Ziel erforderlich (Warnungen 90725 und 90068). Der aktuelle Build verwendet
das iOS-26.2-SDK und unterstützt weiterhin iOS 13; diese Warnungen blockieren
die jetzige Beta nicht.

Die neue Bundle-ID bedeutet eine separate Installation und einen eigenen
App-Datenbereich, einschließlich neuem Schlüsselbund. Konten, lokale Archive
und Schlüssel werden nicht durch ein Update automatisch übernommen. Vor
einem Entfernen der alten Installation müssen Nutzer ihre privaten
OpenPGP-Schlüssel sichern und anschließend in der neuen App importieren.
Private Kontaktangaben aus XEP-0049 sind kontogebunden und können nach der
Anmeldung wieder geladen werden.

Build, Upload, Testergruppen und neuer Einladungslink sind eingerichtet. Offen
sind der interne Gerätetest, insbesondere neue Push-/CallKit-Zustellung, und
Apples erste externe Beta-Freigabe. Anschließend werden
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

TestFlight 7.6.0 (119)
---------------------

Am 10. Dezember 2026 wurde Version 7.6.0, Build 119, aus Commit
``9621dbe9f4e298000f65f47c9d6272b3cd94d702`` signiert gebaut und zu Apple
hochgeladen. Der vollständig erfolgreiche Actions-Lauf ist
https://github.com/ecxod/blabber-ios/actions/runs/48624565900; IPA und
SHA-256-Prüfsumme liegen im Release
https://github.com/ecxod/blabber-ios/releases/tag/ios-build-20261210-4.
Der Upload wurde gegen die GitHub-Artefakt-Prüfsumme und die veröffentlichte
IPA-Prüfsumme geprüft. Apple bestätigt ``VALID`` für ``de.xmpp.blabber``.

Die Version enthält die Kontomenüs mit Status und Serverfunktionen,
PGP-Verknüpfung, bestätigtes Löschen des Serverkontos, OTRv2/v3 für direkte
Live-Chats, private Anruflistensynchronisierung und beide Einrichtungswege für
fremde Server mit DNS/SRV-Vorschlägen und bearbeitbaren Verbindungsdaten.
Die nativen TLS-Registrierungs-, Schlüsselbund- und Medienprüfungen sowie die
unabhängigen libotr-Tests waren erfolgreich. Push-Benachrichtigungen und
eingehende Anrufe im Hintergrund erfordern weiterhin ein XMPP.de-Konto.

Build 119 ist beiden bestehenden Testergruppen zugeordnet. Deutsche und
englische Testhinweise sind gespeichert. Der bestätigte interne Status lautet
``IN_BETA_TESTING``. Die externe Beta wurde zur Prüfung eingereicht und steht
auf ``WAITING_FOR_BETA_REVIEW``. Der öffentliche Link bleibt
https://testflight.apple.com/join/ZX2MUDMG; die externe Installation dieser
Version setzt Apples Freigabe voraus. Ein App-Store-Release wurde nicht
eingereicht. Die bereits dokumentierten künftigen SDK- und Deployment-Vorgaben
für April 2027 erscheinen weiterhin als nicht blockierende Upload-Warnungen.

TestFlight 7.7.0 (144)
---------------------

Am 11. Dezember 2026 wurde Version 7.7.0, Build 144, aus Commit
``ffe631bc021dbf6feb0b37741f322cc29c0d4f2a`` signiert gebaut.
Der vollständig erfolgreiche Actions-Lauf ist
https://github.com/ecxod/blabber-ios/actions/runs/48881837570; IPA und
SHA-256-Prüfsumme liegen im Release
https://github.com/ecxod/blabber-ios/releases/tag/ios-build-20261211-2.
Die lokale Upload-Datei wurde gegen den GitHub-Artefakt-Digest und die
veröffentlichte IPA-Prüfsumme geprüft:
``53b9a802df7d19a3120fb0f9e51adb24b72a5342f9e47c477a21b8dd2a22c992``.

Die Version ergänzt die vollständige Offline-Emoji-Auswahl mit Kategorien,
Suche und Hautfarben, sechs schnelle Reaktionen und Plus oberhalb der
Nachrichtenblase sowie die Nachrichtenaktionen darunter. Genau ein Emoji
wird groß dargestellt; Familien, Flaggen und Modifikatoren zählen als Einheit.
Empfangene PGP-Anhänge wie ``foto.jpg.pgp`` werden unabhängig vom Bildformat
entschlüsselt und mit dem ursprünglichen Dateinamen und Medientyp angezeigt.

Owner können Gruppenbild, Namen und Thema verwalten sowie Rollen und
dauerhafte Mitgliedschaften einschließlich Offline-Mitgliedern und Sperren
ändern. Moderatoren können innerhalb ihrer Rechte Teilnehmer hinauswerfen
und Schreibrechte entziehen; Bannen erfordert Admin-/Owner-Rechte. Die
Vorbereitung einer Gruppe für OMEMO/OpenPGP erhält aktuelle Teilnehmer als
Mitglieder und prüft Raumkonfiguration und vollständige Empfängerliste.
Die Verschlüsselungswahl gilt für neue ausgehende Nachrichten dieses Geräts.

Erfolgreich waren die Backend- und unabhängigen libotr-Tests, die nativen
Registrierungs-/TLS- und Gruppen-IQ/Formularprüfungen, die echte UIKit-Auswahl
mit hellen/dunklen Screenshots sowie die PGP-Schlüsselbund- und Medienprüfungen.
Das signierte Archiv und der IPA-Export enthalten App und beide Erweiterungen.
Live-Gruppen wurden für Tests nicht verändert; Gruppenrechte und Zustellung
sollten zusätzlich zwischen echten Geräten und unterschiedlichen Clients
geprüft werden.

Apple bestätigt ``VALID`` für ``de.xmpp.blabber``. Build 144 ist beiden
bestehenden Testergruppen zugeordnet; deutsche und englische Testhinweise sind
gespeichert. Intern lautet der bestätigte Status ``IN_BETA_TESTING``. Die
externe Beta wurde eingereicht und steht auf ``WAITING_FOR_BETA_REVIEW``.
Der öffentliche Link bleibt https://testflight.apple.com/join/ZX2MUDMG;
externe Installation dieser Version erfordert noch Apples Beta-Freigabe.
Ein App-Store-Release wurde nicht eingereicht.

App-Store-Vorbereitung 7.7.0 (144)
--------------------------------

Am 12. Dezember 2026 wurde die reguläre App-Store-Version 7.7.0 im neuen
Eintrag ``6844179039`` vorbereitet und dem gültigen Build 144 zugeordnet.
Der Store-Name lautet auf Deutsch und Englisch ``Blabber XMPP Client``, damit
beide Wörter der gewünschten Suche „xmpp client“ im Namen vorkommen. Texte,
Untertitel und ergänzende Keywords sind in beiden Sprachen gespeichert und
zurückgelesen worden. Die öffentliche Suchplatzierung ist erst nach der
Freigabe prüfbar und wird nicht garantiert.

Der Preis ist 0 €, der Vertrieb ist in 173 Store-Ländern eingerichtet.
Die bisherigen Ausnahmen Frankreich und Festland-China wegen ausstehender
Dokumentation bleiben bestehen. Review-Kontakt und vorhandener Demo-Zugang
sind hinterlegt; Zugangsdaten stehen ausschließlich außerhalb von Git.
Die vorhandenen sechs Screenshots vom 6. Dezember wurden auf Nutzerwunsch
wiederverwendet und für beide Lokalisierungen neu hochgeladen. Apple bestätigt
für alle zwölf Assets ``COMPLETE``. Die signierte IPA bleibt unverändert.

Zunächst blockierte die Apple-Validierung an
``STATE_ERROR.APP_DATA_USAGES_REQUIRED``. Die erneute Statusprüfung am
12. Dezember bestätigt inzwischen für Version 7.7.0 (144) und die reguläre
Einreichung ``b697c2dc-7060-4bc8-87ad-82ae50b1b529`` den Status
``WAITING_FOR_REVIEW``. Der Datenschutz-Hinderungsgrund ist damit erledigt;
eine erneute Einreichung ist nicht nötig. Nach Freigabe ist die
Veröffentlichung automatisch vorgesehen (``AFTER_APPROVAL``).
Die öffentliche Apple-Abfrage für Deutschland liefert noch den bisherigen
Eintrag ``6843147928`` mit Version 7.5.0, Build 74; der neue Eintrag ist noch
nicht öffentlich abrufbar. Die installierte Version lässt sich in der App
unter Chats → Zahnrad → Über die App prüfen.
Die Support- und Datenschutzseite wurde für fremde XMPP-Konten, neue
Kontolöschung und getrennte App-Installation aktualisiert und live geprüft.

Store-Texte, Screenshot-Prüfsummen und die vorbereitete Datenschutz-Ausfüllhilfe
liegen unter ``Documentation/app-store/7.7.0/``. Der bisherige App-Eintrag
wurde weder entfernt noch umbenannt.

Referenzen
----------

* https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/
* https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/
* https://developer.apple.com/help/account/identifiers/enable-app-capabilities
