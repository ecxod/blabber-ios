# Blabber iOS 7.7.0 – App-Store-Vorbereitung

Stand: 12. Dezember 2026.

Die reguläre App-Store-Version **7.7.0** ist im neuen App-Eintrag **Blabber XMPP Client** angelegt und dem bereits akzeptierten **Build 144** zugeordnet.

| Feld | Vorbereiteter Stand |
| --- | --- |
| App-ID / Bundle | `6844179039` / `de.xmpp.blabber` |
| App-Store-Version | `b4b15668-994a-4efc-9e27-b6b5baa3bdc3` |
| Build | `144`, Apple `VALID` |
| Signierter Build | [erfolgreicher Actions-Lauf](https://github.com/ecxod/blabber-ios/actions/runs/48881837570) |
| IPA / Quellcode | [Release](https://github.com/ecxod/blabber-ios/releases/tag/ios-build-20261211-2) |
| Store-Texte | Deutsch und Englisch; siehe `metadata.json` |
| Review-Angaben | Kontakt und bestehender Demo-Zugang hinterlegt; Zugangsdaten ausschließlich außerhalb von Git |
| Kategorie | Social Networking |
| Preis | Kostenlos, verifizierter Preis 0 € |
| Store-Länder | 173; bisherige Ausnahmen Frankreich und Festland-China wegen ausstehender Dokumentation beibehalten |
| Veröffentlichung | Nach Apple-Freigabe (`AFTER_APPROVAL`) |
| Support / Datenschutz | [aktualisierte zweisprachige Seite](https://xmpp.de/blabber-ios.html) |
| Screenshots | Alle sechs Bilder für beide Lokalisierungen übertragen; Apple meldet 12 × `COMPLETE` |
| Reguläre Einreichung | Eingereicht: `WAITING_FOR_REVIEW`; Apple hat die Prüfung noch nicht begonnen |
| Öffentlich im deutschen Store | Bisheriger Eintrag `6843147928`: Version `7.5.0`, Build `74` |

Die vorhandenen sechs Screenshots vom 6. Dezember werden auf ausdrücklichen Nutzerwunsch erneut verwendet: jeweils Chats, Unterhaltung und Anrufe für iPhone und iPad. Sie stammen aus tatsächlichen App-Ansichten mit fiktiven Offline-Konten; es wird nicht behauptet, sie seien neu mit Build 144 aufgenommen. Die gleichen deutschen Ansichten sind in beiden Store-Lokalisierungen hinterlegt. Herkunft: [veröffentlichte Screenshot-Dateien](https://github.com/ecxod/blabber-ios/releases/tag/store-assets-20261206-10). `screenshots.json` hält Maße und Prüfsummen fest. Die veröffentlichte IPA bleibt unverändert.

**Aktueller Prüfstand:** Apple bestätigt für Version 7.7.0 (144) und die reguläre Einreichung `b697c2dc-7060-4bc8-87ad-82ae50b1b529` den Status **WAITING_FOR_REVIEW**. Der bisherige Datenschutz-Hinderungsgrund blockiert die Einreichung nicht mehr. Es ist kein weiterer Einreichungsversuch erforderlich.

Die öffentliche Apple-Abfrage für Deutschland liefert weiterhin **Blabber 7.5.0 (74)** mit Bundle `de.xmpp.siskin`. Der neue Eintrag `de.xmpp.blabber` ist noch nicht öffentlich abrufbar. Die TestFlight-Änderungen von 7.7.0 sind deshalb im derzeitigen öffentlichen Store-Download noch nicht enthalten. Die eingereichte Version ist ausdrücklich Build 144; Veröffentlichung ist nach Apples Freigabe vorgesehen.

Die installierte Version steht in der App unter **Chats → Zahnrad → Über die App**.

Die eingereichte Version gehört ausschließlich zum neuen Eintrag. Der bisherige App-Store-Eintrag wird nicht entfernt oder geändert. Lokale Verläufe und Schlüssel werden zwischen den beiden App-Identitäten nicht automatisch übertragen; die Supportseite erklärt die Sicherung vor einem Umstieg.

## Auffindbarkeit für „xmpp client“

Der Store-Name lautet in beiden Lokalisierungen **Blabber XMPP Client**. Beide Wörter der gewünschten Suchanfrage stehen damit im Namen. Untertitel und ergänzende Keywords beschreiben Chat, Gruppen, Anrufe, Jabber, OMEMO und OpenPGP, ohne die Wörter des Namens unnötig zu wiederholen. Die gespeicherten Werte wurden aus App Store Connect zurückgelesen und mit `metadata.json` verglichen.

Apple berücksichtigt unter anderem die Textrelevanz von Name und Keywords; die tatsächliche Suchplatzierung ist nicht garantiert. Siehe [App Store search](https://developer.apple.com/app-store/search/). Die öffentliche Auffindbarkeit der neuen App kann erst nach Apples App-Store-Freigabe geprüft werden.
