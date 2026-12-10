OTR in Blabber
==============

Grundlage ist die XMPP-Einbettung nach XEP-0364. Diese informative,
zurückgestellte XEP beschreibt den Einsatz von OTRv2/v3 für Einzelchats;
sie definiert keine OTR-Gruppenverschlüsselung. MUC-/MIX-Gruppen bleiben bei
OMEMO bzw. der bereits vorhandenen OpenPGP-Unterstützung.

Die optionale OTR-Auswahl im Einzelchat erlaubt Version 3 und für ältere
Gegenstellen Version 2. Version 1 wird nicht angeboten. Die native Umsetzung
verwendet den fest gepinnten Stand von ``github.com/coyim/otr3`` und denselben
Go-Laufzeitkern wie OpenPGP. Es wird keine eigene Kryptographie implementiert.
OTR ist nicht die globale Voreinstellung und keine Serverfunktion.
Der mitgelieferte Bibliotheksquelltext ergänzt ausschließlich eine Methode zum
Leeren des internen Klartext-Wiederholungspuffers nach jedem API-Aufruf. Damit
bleiben Wiederholungen vollständig unter der Kontrolle der aktuellen Sitzungs-
und Fingerabdruckprüfung der App; Kryptoprimitiven und Paketformate sind
unverändert. Der Ursprungsstand und diese Anpassung sind im Unterverzeichnis
``Native/OpenPGP/third_party/otr3`` dokumentiert.

Die Kontoeinstellungen zeigen unter OMEMO und PGP den eigenen OTR-Fingerabdruck.
Die Schlüsselverwaltung speichert die private Identität ausschließlich im
lokalen, gerätegebundenen Schlüsselbund. Öffentliche Fingerabdrücke und
Bestätigungen liegen in den lokalen Einstellungen. Neue Schlüssel übernehmen
keine Bestätigung eines anderen Fingerabdrucks.

Die Sitzungsansicht bindet OTR an eine ausgewählte vollständige JID mit Ressource.
Beide Clients müssen verbunden sein. Vor dem Versand verlangt Blabber eine
verschlüsselte Sitzung sowie einen manuellen Fingerabdruckvergleich oder eine
erfolgreiche SMP-Prüfung mit einem gemeinsamen Geheimnis. Das Geheimnis wird
nicht als Chatnachricht gesendet. Ein SMP-Erfolg gilt nur für den dabei
bestätigten Fingerabdruck. Geräte- und Kontowechsel sowie neue XMPP-Verbindungen
verwenden keine alte Sitzung weiter.

Ausgehende OTR-Pakete enthalten ``no-copy``, ``no-permanent-store`` und das
Carbons-``private``-Element sowie die explizite Verschlüsselungskennzeichnung.
Der Server kann Speicherhinweise ignorieren; sie sind keine Löschgarantie.
Steuernachrichten und Handshakes werden nicht als Chattext angezeigt.
Archivierte und durch Carbons kopierte OTR-Nachrichten werden nicht verarbeitet.
Zustellbestätigungen werden nach erfolgreicher Entschlüsselung an die konkrete
Ressource gesendet. Die Nachrichtenanzeige übernimmt nur den authentifizierten
Text; äußere XML-Erweiterungen dürfen ihn nicht als Korrektur, Rücknahme,
Reaktion oder Anhang missbrauchen. Automatische Linkvorschauen bleiben aus.

Anhänge, Gruppenchats und authentifizierte Nachrichtenkorrekturen werden in
OTR nicht angeboten. Gescheiterte OTR-Sendungen werden nach einer neuen
Verbindung nicht als OMEMO oder Klartext erneut versendet. Es gibt keinen
unbemerkten Klartext-Rückfall. Ausstehende Eingaben bleiben beim Benutzer.
Die Erweiterungen greifen nicht auf den OTR-Laufzeitkern zu; Benachrichtigungen
zeigen einen allgemeinen Hinweis statt technischer OTR-Pakete.

Auf dem iPhone angezeigte Nachrichten bleiben im vorhandenen lokalen Verlauf,
bis dieser gelöscht wird. Flüchtige OTR-Sitzungsschlüssel werden nicht
archiviert. Ein Serverarchiv oder ein später wiederhergestellter privater
OTR-Identitätsschlüssel kann alte OTR-Nachrichten nicht erneut entschlüsseln.

Validierung
------------

* Go-Tests prüfen beide Versionen, Ressourcengrenzen, Kontogrenzen,
  Fragmentierung, UTF-8, manipulierte Daten, Wiederholungen, Sitzungsende,
  SMP und die Bindung der Bestätigung an den richtigen Fingerabdruck.
* Ein eigenständiger ``libotr``-Prozess prüft im Linux-CI OTRv2 und OTRv3 über
  lokale Pipes. Er verwendet weder XMPP-Verbindungen noch echte Konten.
* Portable Swift-Tests prüfen Transportregeln und ignorierte Archiv-/Carbons-
  Nachrichten. Ein nativer Apple-Test prüft den Swift/C/Go-Übergang und eine
  vollständige Sitzung. Der iOS-Simulator-Build prüft die App-Integration.
* Die vorhandene signierte UIKit-Test-App enthält zusätzlich OTR-Schlüsselbund-
  Prüfungen mit isolierten Zufallskonten. Sie laufen beim signierten Apple-Build;
  der unsignierte PR-Build ersetzt diese iOS-Schlüsselbund-Laufzeitprüfung nicht.

Die Clientliste des Benutzers beschreibt Kompatibilitätsziele, keine bereits
auf echten Geräten getesteten Kombinationen. Die Clients benötigen passende
OTR-Unterstützung und einen gemeinsamen Transport. Ein IRC-Client benötigt
zusätzlich eine Verbindung zum XMPP-Netz; das OTR-Protokoll übernimmt diese
Transportbrücke nicht.

Quellen
--------

* https://xmpp.org/extensions/xep-0364.html
* https://otr.cypherpunks.ca/Protocol-v3-4.1.1.html
* https://github.com/coyim/otr3
* https://github.com/off-the-record/libotr
