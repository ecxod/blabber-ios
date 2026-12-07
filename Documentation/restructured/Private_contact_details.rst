Persönliche Kontaktangaben
=========================

Vorbereitet für den nächsten Sammelbuild; noch nicht als iPhone-Build geprüft.

Unter „Kontakt bearbeiten → Persönliche Kontaktangaben“ lassen sich eine
Telefonnummer, eine E-Mail-Adresse, eine mehrzeilige Anschrift und persönliche
Anmerkungen speichern. Der Einstieg ist auch über die Anrufliste erreichbar.
Der Unterdialog speichert seine Angaben mit seinem eigenen Speichern-Knopf.
Es werden weder das öffentliche Profil des Kontakts noch Apple Kontakte geändert.

Protokoll und Sichtbarkeit
-------------------------

* Die Anmerkungen verwenden XEP-0145, ``storage:rosternotes``. Das Dokument
  enthält höchstens eine Notiz pro Bare-JID, mit UTC-Erstellungs- und Änderungszeit.
* Telefon, E-Mail und Anschrift sind private Angaben des Kontoinhabers.
  Ihr Blabber-spezifisches Format liegt separat in
  ``urn:xmpp:blabber:private-contact-details:0``. Es ist kein Bestandteil
  von XEP-0145 oder des öffentlichen vCard-Profils.
* Beide Dokumente verwenden XEP-0049 auf dem eigenen authentifizierten Konto.
  Die IQs haben kein ``to``-Attribut und gehen nicht an den beschriebenen Kontakt.
  Es erfolgen keine PEP-Veröffentlichung und keine Adressbuchübertragung.
* „Privat“ bezeichnet die Zugriffskontrolle für andere XMPP-Nutzer. Diese Daten
  sind nicht Ende-zu-Ende-verschlüsselt; der eigene Server kann sie lesen.
* Eigene Geräte können die Daten vom Server nachladen. Andere Clients können
  standardkonforme Notizen verwenden, sofern sie XEP-0145 unterstützen.
  Die zusätzlichen Kontaktfelder benötigen Unterstützung des Blabber-Formats.

Speichern und Fehler
-------------------

Der Editor lädt die vorhandenen Dokumente vor dem Bearbeiten. Wenn der Server
den privaten Speicher nicht unterstützt oder eine Abfrage fehlschlägt, wird
kein vermeintlich leeres Dokument geschrieben. „Neu laden“ ermöglicht einen
erneuten Versuch. Eine leere Notiz löscht nur diese eine Notiz.

Vor jedem Schreiben wird das betroffene Dokument erneut gelesen. Änderungen
anderer Kontakte und unbekannte Erweiterungsfelder bleiben erhalten. Ein seit
dem Öffnen veränderter Eintrag desselben Kontakts führt zu einem Konflikt statt
zum stillen Überschreiben. Entwürfe bleiben im offenen Editor erhalten;
Neuladen bei ungespeicherten Änderungen verlangt eine ausdrückliche Bestätigung.

XEP-0049 bietet keine atomare Compare-and-Swap-Operation. Zwei gleichzeitig
schreibende Clients können daher trotz erneuter Abfrage kollidieren.
Notizen und Zusatzfelder sind getrennte Dokumente und werden nacheinander
gespeichert. Scheitert der zweite Schritt, bleibt der erfolgreiche erste Schritt
gespeichert; der Editor hält die übrigen Änderungen zum erneuten Speichern bereit.

Referenzen und Prüfung
---------------------

* https://xmpp.org/extensions/xep-0145.html
* https://xmpp.org/extensions/xep-0049.html
* ``Tests/RegistrationHarness/RosterNotesChecks.swift`` prüft mit synthetischen
  IQ-Antworten Zieladressen, Namespaces, XML-Escaping, Datumsfelder, Löschen,
  Erhalt anderer Kontakte, Konflikte und fehlgeschlagene Leseoperationen.
  Die Ausführung erfolgt beim nächsten freigegebenen macOS-Prüflauf.
