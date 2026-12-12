# App-Datenschutz für Blabber iOS 7.7.0 (144)

**Aktualisierter Stand vom 12. Dezember 2026:** Die reguläre Einreichung steht inzwischen auf `WAITING_FOR_REVIEW`. Der frühere Datenschutz-Hinderungsgrund ist erledigt; die folgende Ausfüllhilfe bleibt als Dokumentation erhalten.

App: **Blabber XMPP Client**, ID **6844179039**, Bundle **de.xmpp.blabber**.

Die Apple-Validierung der vorbereiteten Einreichung meldet `STATE_ERROR.APP_DATA_USAGES_REQUIRED`: Antworten müssen im neuen App-Eintrag veröffentlicht werden. Der hinterlegte Datenschutz-Link und das Datenschutzmanifest ersetzen diese Veröffentlichung nicht.

Öffne [App Store Connect](https://appstoreconnect.apple.com/apps/6844179039), wähle **App-Datenschutz**, beantworte die Fragen, speichere die Antworten und klicke **Veröffentlichen**. Apples [Anleitung](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/) beschreibt die Schritte. Das gilt für den neuen Eintrag; Antworten der alten App werden nicht automatisch übernommen.

Die folgenden Angaben entsprechen `Privacy/MainApp/PrivacyInfo.xcprivacy` des geprüften Build-Tags `ios-build-20261211-2` und der [öffentlichen Datenschutzerklärung](https://xmpp.de/blabber-ios.html#privacy). Sie sind die vorbereitete Ausfüllhilfe; prüfe sie gegen den tatsächlich betriebenen Dienst.

**Datenerfassung: Ja.** Die XMPP.de-Dienste verarbeiten Konto- und Zustelldaten sowie vom Nutzer geteilte Inhalte. Die App ist deshalb nicht mit „Keine Daten erfasst“ zu deklarieren.

| Apple-Datentyp | Verwendung im Dienst |
| --- | --- |
| Name | Freiwillig veröffentlichtes Profil |
| E-Mail-Adresse | Freiwillige Profil-/Kontaktangaben |
| Telefonnummer | Freiwillige Profilangaben |
| Physische Adresse | Freiwillige Profilanschrift |
| Sonstige Nutzer-Kontaktinformationen | Veröffentlichte Kontakt-/Profildaten |
| Genauer Standort | Vom Nutzer ausdrücklich geteilte Position |
| Kontakte | XMPP-Kontaktliste/Roster; kein vollständiger Upload des iPhone-Adressbuchs |
| Nutzer-ID | XMPP-Adresse/JID und Kontozuordnung |
| Geräte-ID | Push-Token und technische Zustellzuordnung |
| E-Mails oder Textnachrichten | Versendete Nachrichten |
| Fotos oder Videos | Geteilte Medien und Profilbilder |
| Audiodaten | Geteilte Sprachnachrichten |
| Sonstige Nutzerinhalte | Geteilte Dateien, öffentliche Schlüssel und weitere Inhalte |

Für alle oben genannten Typen ist im Manifest angegeben:

- Zweck: **App-Funktionalität**.
- Mit der Identität des Nutzers verknüpft: **Ja**.
- Für Tracking verwendet: **Nein**.

Kein Werbetracking, keine Werbung, kein Sentry und keine automatischen Anrufdiagnosen. Freiwillige Support-/TestFlight-Berichte sind davon getrennt. Ende-zu-Ende-Verschlüsselung schützt unterstützte Nachrichteninhalte, beseitigt aber die Verarbeitung von Konto-, Zustell- und Verbindungsdaten nicht.

Sobald die Antworten veröffentlicht sind, lässt sich die vorbereitete reguläre App-Store-Einreichung erneut validieren. Die App-Store-Freigabe ist getrennt von TestFlight.
