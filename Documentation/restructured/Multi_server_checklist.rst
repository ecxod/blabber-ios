Checkliste: Blabber mit anderen XMPP-Servern
============================================

Aktueller Umsetzungsstand, 10. Dezember 2026
-------------------------------------------

Beide Kontoabläufe erlauben jetzt fremde Domains und DNS/SRV mit manuellen
Endpunkten. Haupt-App, Diagnose, Registrierung und Share-Erweiterung verwenden
die jeweiligen Kontoeinstellungen. HTTPS-Medien und angekündigte Relays sind
nicht mehr an XMPP.de gebunden. Der Pushdienst bleibt ausdrücklich auf eigene
Konten begrenzt; im Kompatibilitätsbericht erscheint diese Grenze.

Das konkrete Pflichtprofil und der Ablauf stehen in ``Server_analysis.rst``.
Die folgenden Punkte dokumentieren die **historische Bestandsaufnahme vor diesem
Umbau**. Insbesondere die damaligen ausschließlichen XMPP.de-Sperren und die
ungeklärte Entscheidung über fremde Neuregistrierungen beschreiben nicht mehr
den aktuellen Code. Ausstehend sind weiterhin die praktische Abnahmematrix,
Push-Föderation und Tests mit echten Geräten verschiedener Anbieter.

Historische Bestandsaufnahme
----------------------------

Ziel und bisherige Festlegung
-----------------------------

Vorhandene Konten anderer Anbieter sollen nutzbar werden. XMPP.de kann weiterhin
der angebotene Anbieter für neue Konten sein. Laut ``Server_analysis.rst`` sollen
nur vollständig kompatible Server zugelassen werden, ohne „Trotzdem fortfahren“.
Was dafür Pflicht ist, muss noch verbindlich festgelegt werden. Eine erfolgreiche
Anmeldung oder eine Disco-Featureliste allein genügt dafür nicht.

Die heutige Grenze betrifft unsere eigenen Konten und Infrastrukturverbindungen.
Sie ist kein generelles Verbot fremder Kontakt-JIDs, fremder Räume oder direkter
WebRTC-Verbindungen. Ob diese erreichbar sind, hängt zusätzlich von Federation,
Raumrechten, Gegenstelle und Netzwerk ab. Auch mit einem XMPP.de-Konto blockiert
die heutige HTTP-Policy Medien, deren Downloadhost außerhalb von XMPP.de liegt.

Direkte Sperren: zuerst bearbeiten
----------------------------------

* [ ] **MS-01 – Kontozulassung und Kontospeicherung öffnen.**
  ``Shared/DeploymentPolicy.swift`` akzeptiert ausschließlich ``name@xmpp.de``.
  ``SiskinIM/util/AccountManager.swift`` filtert andere gespeicherte Konten beim
  Auflisten und Lesen und lehnt ihr Speichern ab. Zusätzlich sperren
  ``SiskinIM/settings/AddAccountController.swift`` und die Share-Erweiterung.
  Künftig JIDs korrekt validieren und die Kompatibilitätsfreigabe zentral vor
  der dauerhaften Einrichtung durchsetzen. Bestehende Konten erhalten; Konten,
  Schlüssel, Medien und Benachrichtigungen verschiedener Domains getrennt testen.

* [ ] **MS-02 – Serververbindung aus der Kontodomain ermitteln.**
  Haupt-App, Anmeldetest, Kontospeicherung und Share-Erweiterung erzwingen direkte
  TLS-Verbindungen zu ``xmpp.de:5223``. Die Verbindungseinstellungen sind gesperrt.
  DNS/SRV für direkte TLS-Verbindungen und STARTTLS verwenden, statt nur einen
  anderen Standardhost einzutragen. Wiederverbindung, gespeicherte Endpunkte,
  optionale manuelle Einstellungen und ``see-other-host`` bewusst regeln.
  Zertifikatsprüfung an die richtige XMPP-Dienstidentität binden; niemals wegen
  eines anderen Anbieters TLS oder die Zertifikatsprüfung abschalten.

  Fundstellen: ``SiskinIM/service/XmppService.swift``,
  ``SiskinIM/settings/AddAccountController.swift``,
  ``SiskinIM/settings/AccountConnectivitySettingsViewController.swift``,
  ``SiskinIM/util/AccountManager.swift``,
  ``SiskinIM - Share/ShareViewController.swift``.
  Die isolierte ``SiskinIM/settings/ServerAnalysisProbe.swift`` verwendet bereits
  Domainauflösung und domainbezogene TLS-Prüfung; diese Grundlage wiederverwenden.

* [ ] **MS-03 – Registrierung und Anmeldung getrennt behandeln.**
  ``RegisterAccountController.swift`` bietet nur XMPP.de an und lässt die Domain
  nicht wechseln. ``RegistrationXMPPClient.swift`` erzwingt zusätzlich Host, Port
  und Zertifikatsprüfung für XMPP.de. Entscheiden, ob ausschließlich die Anmeldung
  fremder bestehender Konten oder auch fremde In-Band-Registrierung angeboten wird.
  Bei weiterhin exklusiver XMPP.de-Neuregistrierung darf dieser Weg fest bleiben.
  Anmeldeoberfläche und Übersetzungen entsprechend erklären. Fremde Registrierung
  nur bei angebotener Funktion, mit Formularen, CAPTCHA und möglichen Verweisen
  auf die Website des Anbieters unterstützen.

* [ ] **MS-04 – HTTP-Regeln für Medien und Dienstbilder aufteilen.**
  ``DeploymentPolicy.allowsHTTP`` lässt nur HTTPS auf ``xmpp.de`` und dessen
  Subdomains zu. Das betrifft Upload-PUT- und Download-GET-URLs, Anhänge,
  entfernte Avatare/vCards und Bilder in Registrierungsformularen. Die Dienst-
  und Medienhosts können vom Kontodomainnamen abweichen; eine Ersetzung durch
  „nur Subdomains des jeweiligen Kontos“ reicht deshalb ebenfalls nicht.
  Kontodienste, empfangene Medien und feste App-Dienste getrennt regeln.
  HTTPS, URL-Validierung, Größenlimits und die Prüfung von Weiterleitungen
  beibehalten beziehungsweise vervollständigen. Bei Upload-Weiterleitungen auch
  den Umgang mit Slot-Headern und Zugangsdaten prüfen. HEAD und GET einbeziehen.

  Fundstellen: ``Shared/DeploymentPolicy.swift``,
  ``Shared/util/HTTPFileUploadHelper.swift``,
  ``SiskinIM/util/DownloadManager.swift``, ``AvatarManager.swift``,
  ``VCardManager.swift`` und ``SiskinIM/ui/DataFormController.swift``.

* [ ] **MS-05 – Anruf-Relays anderer Anbieter zulassen und testen.**
  ``SiskinIM/voip/ExternalServiceDiscovery_Service_extension.swift`` verwirft
  angekündigte STUN-/TURN-Hosts außerhalb von XMPP.de. Dienste des angemeldeten
  Servers einschließlich externer Relaydomains und temporärer Zugangsdaten
  verarbeiten. ``CallManager.swift`` besitzt keinen öffentlichen STUN-Fallback;
  bei fehlenden Relays werden dennoch Verbindungen ohne ICE-Server versucht.
  Für die Freigabe belastbare Relaytests vorsehen. TURN/TLS-Vertrauen prüfen:
  der Adapter setzt derzeit ``tlsCertPolicy: .insecureNoCheck``.

Push: eigener Dienst, aber bisher nur für eigene Konten
-------------------------------------------------------

* [ ] **MS-06 – Unser Push-Gateway für fremde Konten entwerfen.**
  ``push-blabber.xmpp.de`` kann als appbezogener Dienst bestehen bleiben.
  Ein fremder XMPP-Anbieter muss dafür keinen eigenen Blabber-APNs-Schlüssel
  bekommen. Das heutige Gateway ist aber ausdrücklich geschlossen:
  ``Backend/gateway.py`` prüft die Kontodomain bei Geräteanmeldung und HTTP-
  Abmeldung, die Absenderdomain aller IQs und den exakten Absender ``xmpp.de``
  bei Push-Publishes. Komponenten- und App-Topic-Paare sind ebenfalls festgelegt.

  Für die Öffnung Federation zum Push-Component prüfen und Berechtigungen pro
  Konto, registriertem Node und zugehörigem Kontoserver definieren. Ein fremder
  Server darf nicht an fremde Nodes publizieren oder Geräte anderer Konten
  abmelden. Missbrauchsgrenzen und Mehrkontobetrieb berücksichtigen. Eine bloße
  Entfernung der Domainprüfungen wäre dafür unzureichend. Die APNs-Zugangsdaten
  verbleiben beim App-Betreiber.

* [ ] **MS-07 – Die benötigten Push-Erweiterungen beim Kontoserver absichern.**
  Der aktuelle Gateway-Code lehnt unverschlüsselte Push-Nutzdaten ab.
  Die App handelt zusätzlich Verschlüsselung, Priorität, Filter für unbekannte
  Kontakte, stumme Chats und Gruppen sowie Jingle-/Anruf-Push aus.
  ``Backend/prosody/mod_cloud_notify_encrypted.lua``,
  ``mod_cloud_notify_filters.lua`` und ``mod_xmpp_de_push.lua`` liefern dafür
  angepasste Prosody-Funktionen. Diese Lua-Dateien sind keine Openfire- oder
  ejabberd-Plugins. XEP-0357 allein belegt nicht unsere vollständige Push-Kette.
  Pro erforderlicher Erweiterung Kompatibilität nachweisen oder eine alternative
  Implementierung planen. Fehlende Verschlüsselung nicht durch Klartext-Push
  umgehen. Die Bezeichnung ``tigase:messenger:apns:1`` ist ein Protokollformat,
  keine Verbindung zu einem Tigase-Dienst.

* [ ] **MS-08 – Push in App und Erweiterungen für mehrere Domains prüfen.**
  ``SiskinIM/xmpp/SiskinPushNotificationsModule.swift`` wählt immer unser Gateway;
  ``AccountManager.swift`` verwirft andere gespeicherte Push-Komponenten.
  ``SiskinIM/service/PushEventHandler.swift`` verwendet dessen festes HTTPS-
  Abmeldeverfahren. Entscheiden, ob ein einziges appbezogenes Gateway bleibt.
  Danach Registrierung, Aktualisierung, Abmeldung und Kontolöschung für fremde
  Konten durchgängig unterstützen. Benachrichtigungsentschlüsselung,
  NotificationService, Antworten aus Mitteilungen und PushKit/CallKit pro Konto
  auf echten iPhones testen, auch gesperrt und bei mehreren Konten.

Weitere eigene Dienste und zugeschnittene Funktionen
----------------------------------------------------

* [ ] **MS-09 – Gruppen-Push und Offlinezustellung getrennt bewerten.**
  ``SiskinIM/groupchat/MucChatSettingsViewController.swift`` verwendet die
  Tigase-MUC-Registrierung für den Gruppen-Push-Schalter. Unser
  ``Backend/prosody/mod_muc_offline_delivery.lua`` ergänzt dafür das Feld
  ``{http://tigase.org/protocol/muc}offline``. Die erleichterte Registrierung
  bisher nicht zugehöriger Nutzer öffentlicher Räume gilt darin ausdrücklich
  nur für ``xmpp.de``; fremde Nutzer benötigen nach diesem Pfad eine bestehende
  Affiliation. Raumrechte und Mitgliedschaft erhalten. Fremde Konten in unseren
  Räumen und unsere Konten in fremden Räumen getrennt prüfen. Normales MUC ist
  von dieser Zusatzfunktion zu unterscheiden.

* [ ] **MS-10 – Öffentliches Raumverzeichnis als App-Dienst einordnen.**
  ``SiskinIM/search/PublicRoomDirectory.swift`` lädt fest
  ``https://xmpp.de/api/public-rooms/rooms.json.gz``. Der Collector unter
  ``Backend/directory/`` spiegelt öffentliche Räume von search.jabber.network
  ungefähr wöchentlich. Suchbegriffe werden lokal verarbeitet; ein lokaler Cache
  ist vorhanden. Dieser Dienst kann auch für fremde Konten bleiben. Ausfall,
  veraltete Daten, Quellenangabe und manuelles Beitreten prüfen. Das Verzeichnis
  ist keine vollständige Liste aller Räume oder ein Verzeichnis aller Nutzer.

* [ ] **MS-11 – Profil, Schlüssel und private Kontaktdaten auf fremden Servern prüfen.**
  OMEMO, modernes OpenPGP, Profil-/Avatar-Publishing und Lesezeichen hängen von
  den jeweils verwendeten XMPP-Funktionen und Versionen ab, nicht vom Namen
  XMPP.de. PEP-Rechte, Schlüsselaustausch, mehrere Geräte und Synchronisierung
  testen. Klassisches PGP mit manuell importierten Schlüsseln separat behandeln.
  ``SiskinIM/roster/RosterNotes.swift`` speichert Notizen und Blabber-spezifische
  Kontaktfelder im Private Storage des eigenen Kontos. Dafür XEP-0049 praktisch
  prüfen, fehlende Unterstützung verständlich behandeln und Schreibfehler nicht
  als erfolgreiche Speicherung anzeigen. Der eigene XML-Namespace erfordert
  nicht automatisch ein eigenes Servermodul; andere Clients müssen ihn jedoch
  nicht verstehen. Lokale Adressbuchverknüpfungen bleiben eine Gerätefunktion.

* [ ] **MS-12 – Bestehende externe Schlüsselsuche ausdrücklich dokumentieren.**
  ``SiskinIM/openpgp/OpenPGPKeyserverSearch.swift`` verwendet bereits
  ``keys.openpgp.org`` und ``keyserver.ubuntu.com`` mit eigenen Downloadregeln,
  unabhängig von der XMPP.de-HTTP-Policy. Die Suche ist standardmäßig aktiviert,
  abschaltbar und übermittelt die gesuchten Adressen an diese Dienste.
  Einstellung, Datenschutzhinweis und ausdrückliche Schlüsselzuordnung erhalten.
  Diese Abhängigkeit ist kein Hindernis für fremde XMPP-Konten und kein eigener
  XMPP.de-Schlüsselserver.

* [ ] **MS-13 – Texte, Datenschutz und Diagnose nachziehen.**
  Login-/Registrierungstexte, Beispiele, App-Beschreibung und das Banner
  „XMPP.de Messenger for iOS“ auf das beschlossene Angebot abstimmen.
  Betreiberlinks dürfen auf XMPP.de bleiben: ``AboutController.swift`` öffnet
  ``https://xmpp.de/blabber-ios.html`` für Datenschutz, ``GetInTouchViewController``
  verweist auf XMPP.de und unser GitHub-Projekt. Die Datenschutzerklärung muss
  den gewählten Kontobetreiber und verbleibende App-Dienste korrekt beschreiben.
  Der Kompatibilitätsbericht muss App-Sperre, Gateway-Freigabe und beobachtete
  Serverfähigkeiten getrennt darstellen. Remote-Linkvorschauen sind in
  ``MetadataCache.swift`` auf lokale Dateien beschränkt; sie zur Serveröffnung
  wieder einzuschalten ist nicht erforderlich.

* [ ] **MS-14 – Betriebsfunktionen vom Clientprofil abgrenzen.**
  ``Backend/prosody/mod_registration_geoip.lua`` ergänzt Länderinformationen in
  unseren Betreiberbenachrichtigungen über Neuregistrierungen. Diese Funktion
  ist keine Clientvoraussetzung und muss nicht auf fremde Server übertragen
  werden. Ebenso sind unsere Prosody-/Apache-Installationspfade, Zertifikate und
  Obsi-Dienste Betriebsdetails unserer Infrastruktur. Die Releasefassung besitzt
  keinen aktiven Telemetriedienst: ``SiskinIM/diagnostics/CallDiagnostics.swift``
  enthält dafür ausschließlich deaktivierte beziehungsweise leere Funktionen.

Was bei derselben App bestehen bleiben kann
-------------------------------------------

Die Apple-App-Identität ``de.xmpp.blabber``, ihre Erweiterungen, die App Group
``group.de.xmpp.blabber.shared`` und die zugehörigen Keychain-Gruppen identifizieren
die App, nicht die erlaubten Kontodomains. Für fremde XMPP-Konten brauchen wir
deshalb keine neue App-Identität und keinen weiteren TestFlight-Eintrag.
APNs bleibt der iOS-Zustellweg. Der Pushdienst kann weiterhin von uns betrieben
werden, wenn MS-06 bis MS-08 erfüllt sind. Bibliotheksnamen und XML-Namespaces
von Tigase sind ebenfalls keine fest eingebauten Zielserver.

GitHub Actions, der Obsi-Runner sowie Apple-Signierung und SDKs gehören zum
Buildprozess. Andere XMPP-Anbieter erfordern keinen anderen Buildanbieter.
Aktuelle App-/Push-Identität siehe ``App_identity_switch.rst``; ältere Abschnitte
in ``XMPP_de.rst`` nennen noch ``de.xmpp.siskin`` und ``push.xmpp.de``.

Freigabe und Abnahme
--------------------

* [ ] **MS-15 – Verbindliches Pflichtprofil festlegen und zentral durchsetzen.**
  Für Verlauf/MAM, Carbons, Stream Management, Upload, verschlüsselten Push,
  Anruf-Push, Relay, Schlüssel/PEP und private Speicherung jeweils entscheiden:
  Voraussetzung für das Konto oder optionaler Funktionsumfang? Abhängigkeiten
  von fremden Räumen und Gesprächspartnern getrennt behandeln. Das Profil muss
  konkrete Versionen, Prüfbelege und den Umgang mit ungeprüften Ergebnissen
  festlegen. Produktnamen wie Prosody oder Openfire ersetzen diese Prüfung nicht.
  Die bisherige Vorgabe ohne Umgehungspfad aus ``Server_analysis.rst`` erhalten.

* [ ] **MS-16 – Vorhandene Analyse zur belastbaren Freigabe erweitern.**
  ``ServerAnalysisProbe.swift`` und ``ServerAnalysisReport.swift`` prüfen bereits
  fremde Domains isoliert, speichern dabei kein Konto und melden kein Gerät
  beim Pushdienst an. TLS/Anmeldung können bestätigt werden; andere Funktionen
  sind überwiegend nur angekündigt oder ungeprüft. Praktische Tests für Upload,
  Download, Relay und Push samt kontrollierter Testdaten und Aufräumen ergänzen.
  Zeitüberschreitungen und unvollständige Abfragen dürfen keine Freigabe ergeben.

* [ ] **MS-17 – Abnahmematrix ausführen und Ergebnisse dokumentieren.**
  Mindestens XMPP.de als Regression und einen unabhängigen Kontoserver prüfen;
  vor Aussagen über weitere Serverprodukte auch deren konkrete Konfiguration.
  Gleiche Matrix für zwei gleichzeitige Konten unterschiedlicher Domains:

  * TLS/SRV/STARTTLS, Anmeldung, Neustart und Wiederverbindung; ungültige
    Zertifikate sowie gefälschte Domainähnlichkeiten ablehnen.
  * Einzelchat, Offlinezustellung, Verlauf, Carbons, Kontakte und Lesezeichen.
  * Medien in beide Richtungen, externe Upload-/Downloadhosts, Share-Erweiterung,
    Größenlimits und erlaubte beziehungsweise abgewiesene Weiterleitungen.
  * OMEMO/OpenPGP, Profil und private Kontaktdaten mit Synchronisierung und Fehlern.
  * Gruppen auf beiden Anbietern einschließlich Mitgliedschaft, Offlinezustellung,
    Erwähnungen, Stummschaltung und Gruppen-Push.
  * Push-Nachrichten und eingehende Audio-/Videoanrufe auf echten iPhones,
    im Vordergrund, im Hintergrund und gesperrt; Medienfluss über getrennte
    Netze und TURN; Abmeldung/Kontolöschung ohne Beeinträchtigung anderer Konten.
  * Negativtests im Gateway: fremder Server/fremder Node, unberechtigte
    Registrierung/Abmeldung, Klartext-Push und falsche App-Topics.

* [ ] **MS-18 – Tests und Veröffentlichung anpassen.**
  ``Tests/DeploymentPolicyTests.swift`` sichert heute gerade die XMPP.de-Sperren
  ab. Bei der Umsetzung durch positive Mehrdomain- und negative Sicherheitsfälle
  ersetzen; nicht ersatzlos entfernen. ``Tests/RegistrationHarness/``,
  ``Tests/ServerAnalysisReportTests.swift``, ICE-Tests und ``Backend/tests/``
  entsprechend erweitern. Linux-Prüfungen auf Obsi, Apple-Kompilierung und native
  Tests über GitHub Actions ausführen. Anschließend gezielt einen TestFlight-
  Kandidaten bauen; diese Dokumentation benötigt keinen neuen iOS-Build.

Empfohlene Reihenfolge: Pflichtprofil MS-15 festlegen, Push-Konzept MS-06/MS-07
klären, Konten/Transport/HTTP/Relays umsetzen, Freigabe integrieren und zuletzt
die Abnahmematrix durchführen. Komfortfunktionen parallel nach ihrem tatsächlichen
Pflichtstatus bearbeiten. Ein anderer Hostname allein macht die App nicht fertig.

Protokollreferenzen
-------------------

* `XEP-0357: Push Notifications <https://xmpp.org/extensions/xep-0357.html>`_
  beschreibt die Trennung von Kontoserver und appbezogenem Pushdienst.
* `XEP-0363: HTTP File Upload <https://xmpp.org/extensions/xep-0363.html>`_
  beschreibt Upload-Slots mit PUT- und GET-URL.
* `XEP-0215: External Service Discovery <https://xmpp.org/extensions/xep-0215.html>`_
  beschreibt externe Dienste einschließlich temporärer Zugangsdaten.
