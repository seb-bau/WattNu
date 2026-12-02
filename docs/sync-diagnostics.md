# Synchronisierungsdiagnose

Unter „Synchronisierung“ zeigen die technischen Details die Methode, den API-Pfad und den bekannten HTTP-Status eines fehlgeschlagenen Vorgangs. Lesebestätigungen heißen ausdrücklich „Lesebestätigung“ und lassen sich so von neu geschriebenen Vorgangsinformationen unterscheiden.

Die App übernimmt diese Angaben in den Gerätebericht des Backends. Query-Parameter, Fragmente und Anfrageinhalte gehören nicht zu den Anfragedetails. Bei gruppierten Problemen werden bis zu 20 unterschiedliche Anfragen angezeigt; die vollständige Anzahl bleibt im Bericht erhalten. Bekannte HTTP-Statuswerte werden über App-Neustarts gespeichert. Ältere Warteschlangen ohne diese Angaben bleiben lesbar und erhalten keinen nachträglich geratenen Status.

Scheitert ein gesamter Sammelabruf, wird `POST /api/mobile/offline-data` mit dessen HTTP-Status gemeldet. Die betroffenen Datenbereiche erscheinen zusätzlich ohne Einzelstatus. Ein Fehler eines einzelnen Datenbereichs erhält dessen eigenen Status. Das Nachladen der App-Konfiguration wird separat verarbeitet, sodass dessen Fehler bereits erfolgreich geladene Datenbereiche nicht als fehlerhaft markiert.

Das zugehörige Backend-Update isoliert ungültige Datenbereiche innerhalb eines Sammelabrufs. Gültige Anfragen desselben Blocks werden weiter geladen. Zuerst das Backend und danach die App aktualisieren. Ältere Backends akzeptieren die zusätzlichen Berichtsfelder, speichern sie aber noch nicht. Alte Berichte im Backend erhalten die Details mit der nächsten Meldung der aktualisierten App.
