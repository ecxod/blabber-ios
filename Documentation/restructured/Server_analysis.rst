Serveranalyse und geplantes Onboarding
=====================================

Stand: 10. Dezember 2026. Die neue Übersicht wird mit den GitHub-Prüfungen
und dem iOS-Simulator-Build validiert. Ein TestFlight-Upload gehört nicht zu
dieser Änderung.

Konto-Onboarding
-----------------

Beide Wege, „Vorhandenes Konto hinzufügen“ und „Neues Konto erstellen“, bieten
XMPP.de sowie andere Server an. XMPP.de erhält den kurzen Einstieg mit
Benutzername und Passwort. Andere Server bieten zusätzlich Domain,
Verbindungshost, Port, STARTTLS/direktes TLS und Ressource. DNS/SRV für
``_xmpps-client._tcp`` und ``_xmpp-client._tcp`` liefert bearbeitbare Vorschläge.
Automatik behält DNS-Failover; manuelle Eingaben frieren den gewählten Endpunkt
fest. Verspätete DNS-Antworten überschreiben keine Benutzereingaben.

Vorhandene Konten werden vor der Speicherung geprüft, neue Konten nach der
serverseitigen Registrierung. Zusätzliche Pflichtfelder oder CAPTCHA des
gewählten Anbieters werden als Serverformular angezeigt. Ein Abbruch der
anschließenden Prüfung löscht ein bereits erstelltes Serverkonto nicht; die
Oberfläche sagt ausdrücklich, dass dieses noch nicht lokal hinzugefügt wurde.

Pflicht für das Hinzufügen sind aktive, domainbezogen geprüfte TLS-Verbindung,
erfolgreiche Anmeldung und abgeschlossene Serverabfrage ohne Abbruch oder
Zeitüberschreitung. Diese Anforderungen sind nicht umgehbar. Weitere Fähigkeiten
werden einzeln mit ihren Grenzen angezeigt; die Einrichtung behauptet keine
vollständige Funktionalität. Insbesondere bleibt Push für fremde Konten bis zur
separaten Öffnung und Prüfung unseres Gateways eingeschränkt. Upload, Anrufe
und Hintergrundzustellung sind mit Disco-Angaben allein nicht praktisch bewiesen.

Automatische oder manuelle Endpunkte werden in der Diagnose, Registrierung,
Haupt-App und Share-Erweiterung berücksichtigt. Die Zertifikatsidentität bleibt
die Kontodomain, unabhängig vom Verbindungshost. Haupt-App und Share-Erweiterung
verweigern auch bei späteren Wiederverbindungen jede Anmeldung ohne aktives TLS. Der Test verwendet eine eigene
Ressource, damit er keine bereits angemeldete Ressource verdrängt. Registrierungspasswörter werden
auch bei Wiederholungen nur mit aktivem TLS übermittelt. Ein eigener Ablauf
wartet auf die von Martins Sitzungslogik bestätigte Verbindung, bevor er
Registrierungsformular, Vorab-Token oder Passwort sendet. Skriptgesteuerte Tests
prüfen STARTTLS, klassische Formulare, Datenformulare und fehlendes TLS ohne
Netzwerkzugriff. HTTPS-Medien dürfen
andere Hosts verwenden; Weiterleitungen mit APNs-Gerätedaten bleiben auf unseren
festen Pushdienst beschränkt.

Vorbereiteter Diagnosebaustein
------------------------------

„Serverfunktionen“ liegt in den Eigenschaften des jeweiligen Kontos unter
Status → Serverfunktionen und prüft genau dieses Konto beim Öffnen. Der Einstieg
ist über Du → Kontoeinstellungen oder Chats → Einstellungen → Konten → Konto
möglich. Verfügbarkeit und Statusnachricht liegen ebenfalls in dieser
kontobezogenen Statusseite. Die bisherigen Statussektionen direkt unter Du
und in den allgemeinen Einstellungen entfallen; vorhandene Statuswerte bleiben
als Vorgaben erhalten und können pro Konto überschrieben werden.
Die Prüfung verwendet die bestehende Verbindung, ohne das Passwort erneut
abzufragen. Sie meldet das Konto weder neu an noch ab und verändert keine
Zugangsdaten. Bei einem getrennten Konto fordert die Zusammenfassung zum
Verbinden und erneuten Prüfen auf.

Die Übersicht vergleicht die angekündigten Fähigkeiten mit den von dieser
Blabber-Version verwendeten Funktionen. „Auf einen Blick“ nennt fehlende und
eingeschränkte Funktionen sowie die Anzahl noch offener Prüfungen. Darunter
stehen fehlende/eingeschränkte, ungeprüfte und unterstützte Funktionen in dieser
Reihenfolge. Jede Funktion erhält eine verständliche Beschreibung bzw. die
konkrete Auswirkung fehlender Unterstützung. Ein grüner Haken steht für eine
bestätigte Verbindung oder angekündigte Fähigkeit, ein rotes Kreuz für eine
fehlende Anforderung, Orange für Einschränkungen und ein Fragezeichen für
ungeklärte Ergebnisse. Protokollkennungen und technische Nachweise sind über
die Info-Schaltfläche erreichbar. Ein grüner Haken für eine Serverankündigung
ist kein Praxistest der Zustellung.

Die zusätzliche Ansicht „Server-Kompatibilität“ unter Chats → Zahnrad →
Chat-Einstellungen bleibt für die Analyse einer beliebigen Domain verfügbar.

Eine Domain genügt für den öffentlichen Verbindungscheck. Eine vollständige JID
und ein optionales Passwort ermöglichen eine einmalige Testanmeldung. Die
Verbindung läuft direkt vom iPhone zum gewählten Server, unabhängig von dessen
Software: Prosody, Openfire, ejabberd oder andere Implementierungen.

* Die DNS-Ermittlung berücksichtigt direkte TLS-Verbindungen und STARTTLS.
* Die TLS-Prüfung bindet das Systemvertrauen an die eingegebene Kontodomain.
  Zertifikatsausnahmen werden nicht angeboten. Der Passwortversand setzt eine
  aktive TLS-Verbindung voraus; die Oberfläche verwendet mindestens TLS 1.2.
* Die Analyse einer beliebigen Domain nutzt eine separate Ressource. Sie
  speichert kein Konto und kein Passwort, veröffentlicht keine Präsenz, erstellt
  keine Konten, verändert keine Kontakte und registriert keine Geräte beim
  Push-Gateway. Die Prüfung unter „Du“ sendet nur lesende Abfragen auf der
  bestehenden Kontoverbindung und trennt diese auch bei Abbruch nicht.
* Abfragen lesen Server- und Konto-Disco, bis zu zwölf Dienstkomponenten und
  STUN-/TURN-Serviceankündigungen. Räume und Benutzer werden nicht aufgezählt.
  TURN-Zugangsdaten werden nicht im Bericht behalten.
* Push wird ausdrücklich an der eigenen Bare-JID abgefragt. Ein Push-Feature an
  der Serverdomain allein beweist keine Freigabe für das konkrete Konto.
* Abgebrochene, fehlgeschlagene oder begrenzte Abfragen bleiben ungeprüft.
  Ein leeres, gültiges Disco-Ergebnis wird davon unterschieden.
* Einzelfragen haben acht Sekunden Antwortzeit, der ganze Lauf maximal
  55 Sekunden. Abbruch und Neustart machen verspätete Antworten wirkungslos.

Die Statuswerte sind „Bestätigt“, „Vom Server angekündigt“, „Eingeschränkt“,
„Nicht verfügbar“ und „Noch nicht geprüft“. Nur eine erfolgreiche Verbindung bzw.
Anmeldung erhält in diesem Baustein „Bestätigt“. Upload, Push und Relay-Auflistung
erhalten daraus allein keinen Nachweis für eine tatsächliche Übertragung.

Der Bericht umfasst Verlauf, Carbons, Stream Management, Push samt Blabber-
Erweiterungen, HTTP-Upload samt Dateilimit, Gruppen, PEP für Profil/Schlüssel,
Lesezeichen und TURN. Fehlende lokale MUC-Dienste werden nicht als Verbot für
Räume auf anderen Servern interpretiert. Ältere Private-Storage-Lesezeichen
werden durch fehlende Disco-Werbung nicht pauschal ausgeschlossen.

Der Bericht lässt sich bewusst über das Teilen-Menü exportieren. Er enthält
Domain, App-Version, Buildnummer, Zeitpunkt, Ergebnisse und begrenzte Featurelisten, aber keine
Anmelde-JID, Passwörter, Geräteschlüssel, TURN-Zugangsdaten oder rohen XML-Pakete.
Es gibt keinen automatischen Upload zu einem Analysedienst.

Push und verschiedene Serverprodukte
------------------------------------

Die Prüfung verwendet Protokolle und Versionskennungen statt Produktnamen als
Zulassungskriterium. Ein Openfire-Push-Plugin kann XEP-0357 anbieten; damit sind
Blabbers verschlüsselte Push-Nutzdaten und Anruf-Erweiterungen noch nicht belegt.
Unsere Prosody-Lua-Module sind keine direkt installierbaren Openfire-Plugins.

Das aktuelle Gateway akzeptiert weiterhin ausschließlich XMPP.de-Konten. Diese
App-/Gateway-Grenze erscheint getrennt von den beobachteten Serverfunktionen.
Die Analyse verändert weder Gateway-Konfiguration noch Servermodule.

Prüfungen vor einem späteren Build
---------------------------------

``Tests/ServerAnalysisReportTests.swift`` prüft Abfragebereiche, unbekannte versus
fehlende Funktionen und die Trennung von Ankündigung und Praxisnachweis.
Der vorhandene native RegistrationHarness prüft zusätzlich die reale
Martin-Konfiguration, Domainbindung der Zertifikatsprüfung, den Schutz vor SASL
ohne TLS und das Auslesen des richtigen Upload-Datenformulars.

Die GitHub-Prüfungen führen die Berichtstests und den iOS-Simulator-Build aus.
Der Simulator-Job führt zusätzlich den nativen RegistrationHarness ohne
Netzwerkzugriff aus. Er prüft unter anderem Offline-Konten, den Schutz vor
Abfragen mit einer fremden Kontoverbindung und den Erhalt der Zugangsdaten.
Die Berichtstests prüfen auch die vollständige Statusgruppierung, die
Zusammenfassung fehlender Funktionen und unbekannte Stream-Fähigkeiten.
