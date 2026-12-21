# WattNu

iOS-App für Aufträge und Sicherheitsprüfungen mit dem Backend [datlaeuft](https://github.com/seb-bau/datlaeuft).

## Auftragsreiter

Die Standardreihenfolge in der Auftragsdetailansicht ist **Auftrag → Zeit → Infos → Fotos → Lager → Verlauf**.
Administratoren können sie in datlaeuft unter **Einstellungen → Mobile App → Reihenfolge der Auftragsreiter in der App** für alle Nutzer dieses Backends ändern.
Die App übernimmt die Reihenfolge mit der vorhandenen Konfiguration beim Start und beim erneuten Aktivieren. Bei einer angemeldeten Sitzung wird sie über den vorhandenen Offline-Speicher auch nach einem Neustart ohne Verbindung bereitgestellt.
Fehlt die Einstellung oder enthält sie ungültige, doppelte oder unvollständige Reiter, bleiben alle sechs Reiter in der Standardreihenfolge verfügbar. Beim Umsortieren bleibt der aktuell ausgewählte Reiter erhalten. Es gibt keinen zusätzlichen Konfigurationsabruf beim Tabwechsel.

Die optionale JSON-Eigenschaft `commission_detail_tab_order` von `GET /api/mobile/config` enthält eine vollständige Reihenfolge der IDs `order`, `time`, `infos`, `photos`, `materials`, `history`. Ältere Backends ohne diese Eigenschaft bleiben kompatibel; ältere App-Versionen behalten ihre bisherige Reihenfolge.

## Bevorzugte Auftragskontakte

Version 1.8.9 (Build 90) zeigt auftragsbezogen bevorzugte Telefonnummern zuerst, mit grünem Hintergrund, Stern und kleinem „bevorzugt“-Hinweis. Die Auswahl erfolgt durch Sachbearbeiter im datlaeuft-Kontaktkasten und gilt nur für den jeweiligen Auftrag; mehrere Nummern sind möglich. Rufnummer und Kommentar bleiben als eigene Zeile zusammen sichtbar.

Die App fragt `GET /api/commissions/<id>/contacts?contact_format=2` ab. Die optionale Liste `phones` enthält pro Person `id`, `type_id`, `number`, `comment` und `is_preferred`. Die Kontaktweg-ID unterscheidet auch Nummern mit identischem Inhalt. Fehlt die Liste auf einem älteren Backend, verwendet die App weiterhin die bisherigen Telefon-, Mobil- und Zusatznummernfelder. Strukturierte Kontakte einschließlich Favoriten werden offline gespeichert; vorhandene Kontakte aus älteren App-Versionen bleiben bis zum nächsten erfolgreichen Abruf lesbar. Änderungen im Büro werden nach erfolgreichem Neuladen oder Synchronisieren sichtbar.

Das Backend muss für neue Favoriten zunächst aktualisiert und mit `flask db upgrade` migriert werden. Bereits installierte ältere Apps erhalten ohne App-Update einen Texthinweis über ihre bestehenden Rollen- und Kommentarfelder, sobald sie die Kontakte neu laden. Die Wählfelder enthalten weiterhin ausschließlich die Rufnummern.

## Push-Einstellungen

Neue und geänderte Prüfaufträge werden nicht mehr als Push-Optionen angeboten. Dringende Sicherheitsmängel bleiben konfigurierbar. Die App zeigt von ihren bekannten Mitteilungstypen nur die Schlüssel an, die das Backend mit `GET /api/push/preferences` im Objekt `events` zurückgibt. Ein vorhandener Wert `false` bleibt als ausgeschalteter Schalter sichtbar; fehlende Schlüssel werden ausgeblendet und können nicht aktiviert werden. Unbekannte oder entfernte Mitteilungstypen werden ignoriert. Liefert ein älteres Backend noch kein `events`-Objekt, gelten weiterhin die bisherigen Standardwerte für die verbleibenden Mitteilungstypen.

Die zugehörige Backend-Änderung ist [datlaeuft PR #162](https://github.com/seb-bau/datlaeuft/pull/162). Das Backend unterbindet den Versand auch für bereits installierte ältere Apps. Damit die beiden Schalter in WattNu verschwinden, muss zusätzlich diese App-Version verteilt werden; ältere Apps bauen die Liste noch statisch auf.

## Urheberrecht und Nutzung

Copyright (c) 2026 Sebastian Bauhaus. Alle Rechte vorbehalten.

Für die urheberrechtlich geschützten Projektbeiträge von Sebastian Bauhaus gelten der [Copyright-Hinweis](COPYRIGHT.md) und der [proprietäre Rechtevorbehalt](LICENSE). Nutzung und Weitergabe benötigen seine vorherige ausdrückliche Erlaubnis, soweit keine dort genannten Ausnahmen greifen.

Die Lizenzen eingebundener Bibliotheken bleiben bestehen. Die über Swift Package Manager eingebundene [Microsoft Authentication Library](https://github.com/AzureAD/microsoft-authentication-library-for-objc/blob/19c3c7d48c9fa73f9ef6384b53c1e9da53c07dd0/LICENSE) steht in der aktuell aufgelösten Version 2.12.1 unter der MIT-Lizenz; deren Hinweise sind bei einer entsprechenden Weitergabe ebenfalls zu beachten.

Ein öffentliches GitHub-Repository bleibt einsehbar und im Rahmen der GitHub-Nutzungsbedingungen forkbar. Der Rechtevorbehalt stellt keine technische Zugriffssperre dar.
