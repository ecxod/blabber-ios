Serveranalyse und geplantes Onboarding
=====================================

Stand: 7. Dezember 2026. Vorbereiteter Code für einen späteren Sammelbuild;
kein neuer iOS-Build und kein TestFlight-Upload für diese Änderung gestartet.

Festgelegte Richtung für das Onboarding
--------------------------------------

* „Vorhandenes Konto verwenden“ und „Neues Konto auf XMPP.de erstellen“
  erhalten denselben Stellenwert.
* Ein vorhandenes Konto soll vor seiner dauerhaften Einrichtung geprüft werden.
* Nur vollständig kompatible Server sollen zugelassen werden. Fehlende oder
  ungeprüfte Pflichtfunktionen dürfen keine positive Freigabe ergeben;
  Zeitüberschreitungen ermöglichen eine erneute Prüfung.
  Es gibt keinen „Trotzdem fortfahren“-Weg. Die spätere Prüfung muss in der
  zentralen Kontoeinrichtung durchgesetzt werden, nicht nur in deren Oberfläche.
* „Vollständig“ bezieht sich auf ein konkret festzulegendes Blabber-Pflichtprofil.
  Fähigkeiten des Chatpartners, fremder Räume und fremder Clients sind davon
  getrennt. Es bedeutet nicht Unterstützung aller jemals veröffentlichten XEPs.
* Mikrofon, Kamera und Adressbuch werden bei Benutzung der jeweiligen Funktion
  angefragt. Die komplette erste Einrichtung wird noch gemeinsam geplant.

Der bisherige Konto-Einstieg und die Beschränkung regulärer Konten auf XMPP.de
werden durch den Diagnosebaustein noch nicht geöffnet. Die spätere
Onboarding-Freigabe darf nicht allein aus einer Liste angekündigter Features
abgeleitet werden. Insbesondere fehlen in diesem lesenden Check noch praktische
Nachweise für Push-Zustellung, Medienübertragung und Anrufe.

Vorbereiteter Diagnosebaustein
------------------------------

Die Ansicht „Server-Kompatibilität“ ist über Chats → Zahnrad → Chat-Einstellungen
und über „Serverfunktionen“ in den Kontoeinstellungen erreichbar.

Eine Domain genügt für den öffentlichen Verbindungscheck. Eine vollständige JID
und ein optionales Passwort ermöglichen eine einmalige Testanmeldung. Die
Verbindung läuft direkt vom iPhone zum gewählten Server, unabhängig von dessen
Software: Prosody, Openfire, ejabberd oder andere Implementierungen.

* Die DNS-Ermittlung berücksichtigt direkte TLS-Verbindungen und STARTTLS.
* Die TLS-Prüfung bindet das Systemvertrauen an die eingegebene Kontodomain.
  Zertifikatsausnahmen werden nicht angeboten. Der Passwortversand setzt eine
  aktive TLS-Verbindung voraus; die Oberfläche verwendet mindestens TLS 1.2.
* Die Analyse nutzt eine separate Ressource. Sie speichert kein Konto und kein
  Passwort, veröffentlicht keine Präsenz, erstellt keine Konten, verändert keine
  Kontakte und registriert keine Geräte beim Push-Gateway.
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

Die Ausführung dieser Swift-Tests und die UIKit-/SDK-Kompilierung folgen beim
nächsten ausdrücklich angeforderten Build auf GitHub. Eine lokale Syntaxprüfung
in WSL ersetzt diese Laufzeit- und SDK-Prüfungen nicht.
