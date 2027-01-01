# Merlin iOS – Projektstruktur

Merlin iOS ist ein Leselisten-Client für Nextcloud (iOS 17+, Swift 6, SwiftUI). Die App besteht aus zwei Targets: der Hauptapp **Merlin** und der Share-Extension **MerlinShare**, die die Einbindung in das iOS-Teilen-Menü ermöglicht.

---

## Konfigurationsdateien

| Datei | Zweck |
|-------|-------|
| `Package.swift` | Swift Package Manager-Konfiguration; definiert die Targets `Merlin`, `MerlinShare` und `MerlinShared` (von beiden genutzt) sowie `MerlinSharedTests`, iOS-Mindestversion (17+) und Swift-Version (6.0) |
| `xtool.yml` | Build-Konfiguration für das xtool-Buildsystem; legt App-Name, Bundle-ID (`dev.merlin.app`), Icon-Pfad und Share-Extension-Metadaten fest |
| `Sources/Merlin/Info.plist` | App-Metadaten: Bundle-ID, Anzeigename, unterstützte Orientierungen (Portrait + Landscape), Launch-Screen |
| `Sources/MerlinShare/Info.plist` | Metadaten und Konfiguration der Share-Extension |

---

## App-Einstieg (`Sources/Merlin/MerlinApp.swift`)

| Bestandteil | Zweck |
|-------|-------|
| `MerlinApp` (`@main`) | App-Entry-Point; hält das geteilte `ArticlesViewModel`, mappt das Reader-Theme auf `preferredColorScheme`, zeigt in der Hauptansicht einen `SplashView` bis der erste Artikel-Load abgeschlossen ist, migriert Credentials beim Start in den App-Group-Container |
| `RootView` | Zeigt je nach `FirstRunStore` die Ersteinrichtung (`FirstRunView`) oder `ArticleListView` und speichert ohne Anmeldung geteilte Links, sobald angemeldet |
| `AppNavigator` | `@Observable`-Singleton, das Deep-Link-Navigation (z. B. „Erinnerung angetippt → Artikel öffnen“) vom `AppDelegate` an `ArticleListView` weiterreicht (`articleIdToOpen`) |
| `AppDelegate` | `UNUserNotificationCenterDelegate`; verarbeitet Tippen auf Erinnerungs-Benachrichtigungen (setzt `AppNavigator.articleIdToOpen`, markiert Reminder als `fired`) und zeigt Benachrichtigungen auch im Vordergrund als Banner |
| `SplashView` | Minimaler Ladebildschirm mit Merlin-Logo, eingeblendet bis Artikel geladen sind |

---

## Models (`Sources/Merlin/Models/`)

Reine Datenstrukturen ohne Logik, die die API-Antworten abbilden.

| Datei | Zweck |
|-------|-------|
| `Article.swift` | Datenmodell für einen Artikel (id, url, title, content, excerpt, author, authorUrl, authors (`ArticleAuthor`: Name, Profil-Link, Foto, Bio), siteName, imageUrl, isFavorite, isArchived, readingTime, feedId, publishedAt, createdAt/updatedAt/archivedAt, tags, isProcessing, category, requiresLoginDomain/requiresLoginPage, `fileId`/`fileMime` bei Datei-Einträgen aus „Merlin Dateien“); berechnete Properties `displayTitle`, `displaySiteName`, `authorProfileURL` (nur http(s), nur mit Autorname), `faviconUrl`, `isPDF` (Kategorie `PDF` oder URL endet auf `.pdf`), `pdfSourceURL` (bei Datei-Einträgen der signierte Link aus `data-pdf-src`, sonst `url`); eigene `Equatable`-Implementierung, die neben `id` auch `isProcessing`, `updatedAt`, `requiresLoginDomain` und die Tag-IDs vergleicht, damit SwiftUI Listenzeilen nach Server-Updates zuverlässig neu rendert |
| `FileMetadata.swift` | `FileMetadataParser`: liest den Metadaten-Abschnitt (`section.merlin-file-metadata`, vom Server unter Datei-Einträgen erzeugt) aus dem Content in `FileMetadataGroup`s (Titel + Label/Wert-Paare, Entities dekodiert) |
| `FileShareItem.swift` | Datei eines Datei-Eintrags zum Teilen: Download über den signierten Link (`data-download-src` am Metadaten-Abschnitt) in einen eigenen Temp-Ordner unter dem Dateinamen (Endung notfalls aus dem MIME-Typ); `Article.fileShareItem` |
| `RecognizedTextEvent.swift` | Termin aus dem erkannten Text eines Bildes (`section.merlin-file-text`): `NSDataDetector` (Datum, Adresse), Titel aus der ersten Textzeile, ganztägig ohne Uhrzeit; `addingEventLink` setzt den Link „Termin erstellen“ (`merlin-event:create`) unter den Text |
| `Highlight.swift` | Datenmodell für eine Textmarkierung (id, articleId, highlightedText, XPath-Koordinaten, Farbe, Erstellungsdatum, Urheber `authorType`/`authorName` – Besitzer oder Gast hinter dem Share-Link; in PDFs `pdfPage`/`pdfRects` statt XPaths); inkl. `HighlightCreate`-Struct für API-Requests |
| `Comment.swift` | Kommentar (Thread-Wurzel mit `replies` oder Antwort, an einer Markierung oder am Artikel, Besitzer oder Gast); `CommentsPayload` (Threads + Markierungen + Änderungsmarke) und `CommentStreamEvent` für den Push-Kanal |
| `Reminder.swift` | Datenmodell für eine Artikel-Erinnerung (id, articleId, articleTitle, triggerAt, status `pending/fired/cancelled`, createdAt) |
| `Tag.swift` | Datenmodell für einen Tag (id, name, optionale Hex-Farbe, `parentId` für verschachtelte Tags, nil = oberste Ebene); `Equatable` |
| `TagTree.swift` | Baumsicht auf die Tag-Liste (Gegenstück zu `src/tag-tree.js` im Server): Zeilen in Baumreihenfolge mit Tiefe (eingeklappte Äste ausgelassen), Nachfahren und `scope` eines Tags (Tag + Unter-Tags für Filter/Ausblenden), Pfad „Reisen › Japan“, `canMove` gegen Kreise, Auswahl-Regeln `toggling`/`selecting` (Unter-Tag zieht Eltern-Tags mit, Abwählen nimmt Unter-Tags mit); Tags ohne vorhandenen Eltern-Tag gelten als oberste Ebene |

---

## Services (`Sources/Merlin/Services/`)

Zustandslose bzw. aktorbasierte Dienste, die Netzwerk, Authentifizierung, Caching und Persistenz kapseln.

| Datei | Zweck |
|-------|-------|
| `MerlinAPI.swift` | Zentraler REST-API-Client für das Nextcloud-Backend (thread-sicher via `actor`); stellt alle API-Methoden bereit: Artikel laden/erstellen/löschen/suchen, Status toggeln (favorit/archiviert), Tags verwalten, Highlights CRUD, Counts, Settings lesen/schreiben, Verbindungstest, TTS-Stream-URL, Paywall-Abo-Zugangsdaten (`getSiteCredentials`/`updateSiteCredential`/`deleteSiteCredential`, eigene Statuscode-Behandlung für `{message, reason}`-Fehler); implementiert außerdem einen SSE-Stream (`articleUpdateStream`) für Echtzeit-Updates beim Artikel-Verarbeiten |
| `CommentStore.swift` | `@Observable`-Zustand der Kommentare des offenen Artikels; hält den SSE-Push-Kanal (`MerlinAPI.commentStream`) offen, verbindet nach ~50 s bzw. Netzfehlern neu, stoppt bei `.closed` (kein Share-Link) und im Hintergrund; liefert Zähler je Markierung und das JS für den WebView (`webViewScript`); bei merlin-server (`404`) `isAvailable == false` |
| `CredentialsStore.swift` | Sichert Nextcloud-Zugangsdaten (URL, Nutzername, App-Passwort, Backend-Art) im **iOS-Schlüsselbund** über `SharedKeychain` (Target `MerlinShared`), damit Hauptapp und Share-Extension dieselben Credentials nutzen; migriert beim Start den Login aus der alten Access-Group `2R735BXV66.XTL-2R735BXV66.dev.merlin.app` in die geteilte App-Group sowie ältere `UserDefaults`-Daten in den Schlüsselbund (`migrateToGroupDefaultsIfNeeded`) |
| `LoginFlowService.swift` | Implementiert den Nextcloud Login Flow v2 (OAuth-ähnlich): öffnet Browser-Login, pollt alle 5 Sekunden auf Abschluss (Timeout: 5 min; Netzfehler unterbrechen das nicht), liefert die Fehlertexte (`userMessage(for:)`), speichert erhaltene Credentials im `CredentialsStore` |
| `FirstRunStore.swift` | Stand der Ersteinrichtung (Willkommen, Anmelden, Einrichten, Erster Artikel, Hauptansicht) und Merker für die Hinweiskarte im Reader; erkennt einmalig Bestandsnutzer (angemeldet oder Tour gesehen), die nichts Neues sehen. Dazu `ServerSettings.pull()` und `PendingShareSaver` (ohne Anmeldung geteilte Links speichern) |
| `InstalledFonts.swift` | Listet installierte Schriftfamilien (`UIFont.familyNames`, nur mit lateinischen Grundzeichen) für die freie Schriftwahl im Erscheinungsbild-Sheet |
| `PreferencesStore.swift` | Persistiert Nutzerpräferenzen (kein Login-bezogenes): Standard-Filter, Thumbnail-Anzeige, Reader-Schriftgröße/-Theme/-Schriftart (inkl. lokal gespeicherter installierter Schrift `readerCustomFontFamily`), Fortschrittsbalken-Position (`progressEdge`), Lese-/Scrollpositions-Speicherung (`saveProgress`, `resumeOnOpen`), Bild-Prefetch nur über WLAN (`prefetchImagesOnWifiOnly`), ausgeblendete Tags (`excludedTagIds`), „Archivierte ausblenden“ in der Tag-Ansicht (`hideArchivedInTagView`) sowie Leseposition pro Artikel; postet `articleProgressDidUpdate`-Notification |
| `GeniosLibraryStore.swift` | Bibliotheksliste vom Server (zwischengespeichert) und angehakte Bibliotheken (Einstellung `geniosLibraries`, mit dem Web synchron; bewusst nicht in `toServerDict()`) |
| `RetentionStore.swift` | **Löschfrist** archivierter Artikel (serverseitig, nur merlin-nextcloud): Admin-Maximum, Nutzerwahl und effektive Fristen aus `GET /settings` (`retention*`-Felder; fehlen beim Standalone-Server → `isSupported == false`), speichert die Nutzerwahl direkt per PUT (bewusst nicht über `SettingsSyncQueue`), bestätigt den einmaligen Hinweis (`POST /retention/notice`) und liefert den Text für Einrichten und Hinweis |
| `ArticleCacheService.swift` | **Offline-Cache**: persistiert komplette `Article`-Objekte (inkl. Inhalt) als JSON unter `Application Support/merlin/`, damit die App ohne Netzwerk nutzbar bleibt; additiver Merge nach Artikel-ID, liefert gefilterte Listen passend zu `ArticleFilter`/Tag; Eviction-Policy: archivierte Artikel werden 24 h nach `archivedAt` entfernt, gelöschte sofort (`actor`) |
| `ArticleBackgroundSync.swift` | Lädt im App-Refresh der Erinnerungen (höchstens alle 3 h) bis zu 200 ungelesene Artikel in den Cache und wärmt die Bilder vor; nicht bei 0 Tagen Offline-Speicherung |
| `PDFCacheService.swift` | **PDF-Cache** für PDF-Artikel: lädt die PDF von der Quell-URL (schlichte `URLSession`, ohne Merlin-Zugangsdaten; Status-, `%PDF-`- und 100-MB-Prüfung) nach `Application Support/merlin/pdf-cache/<sha256>.pdf`; `prune(olderThanDays:)` beim Start, `remove(_:)` beim Löschen, `clear()` aus den Einstellungen (`actor`) |
| `ImageCacheService.swift` | **Bild-Cache** für Offline-Lesen: lädt und speichert Artikel-, Favicon- und Inline-Bilder persistent unter `Application Support/merlin/img-cache/` (SHA-256-Dateinamen mit erkannter Dateiendung, Index `articleId → [URLs]` für gezielte Eviction); `localURL(for:)` ist `nonisolated`/synchron für direkten Zugriff aus SwiftUI-Views; `prefetch(for:)` lädt mit max. 4 parallelen Downloads, respektiert WLAN-only-Einstellung, sendet artikel-eigenen `Referer`-Header gegen Hotlink-Schutz (`actor`) |
| `OfflineMutationQueue.swift` | Persistiert API-Mutationen (Favorit/Archiv toggeln, Tags setzen), die wegen Netzwerkfehlern fehlschlugen, und spielt sie via `NWPathMonitor` automatisch ab, sobald das Gerät wieder online ist; dedupliziert Toggles (gerade Anzahl = No-op) und Tag-Änderungen (nur letzter Stand pro Artikel zählt) |
| `ReminderService.swift` | Verwaltet Artikel-Erinnerungen: persistiert sie als JSON (gleiches Muster wie `ArticleCacheService`) und plant/storniert lokale Benachrichtigungen über `UNUserNotificationCenter` (`UNCalendarNotificationTrigger`); fordert bei Bedarf Benachrichtigungs-Berechtigung an (`actor`) |
| `ReportService.swift` | Sendet Artikel-Meldungen (URL + optionaler Kommentar) an den eigenen Merlin-Server; fragt ab, ob Meldungen an die Merlin-Entwickler gehen (Hinweis im Melde-Sheet). |
| `PiperAudioService.swift` | **TTS-Engine**: lädt Audio vom Nextcloud-TTS-Endpunkt via `URLSession.bytes` (Streaming), schreibt 64-KB-Blöcke in eine Temp-Datei, startet AVPlayer nach 256 KB Puffer (≈ 32 s bei 64 kbps). Verwaltet Playback-State (`isPlaying`, `isPaused`, `elapsed`, `totalDuration`), Stall-Recovery-Timer und `refreshPlayerItem` für wachsende Dateien während des Downloads. Spracherkennung via `NLLanguageRecognizer` |
| `AudioPlaybackService.swift` | **Artikel-Audio** (Datei/HLS): `AVPlayer`, Position pro Artikel + Tempo in `PreferencesStore`, Now-Playing/Remote-Commands, Unterbrechungen. Eine Instanz in `ArticleListView` |
| `MediaPositionStore.swift` | **Wiedergabeposition** von Audio und Video: lokal + Server (`ProgressSyncQueue.media`), neuerer Zeitstempel gewinnt; `MediaPositionTracker` für den nativen Videoplayer |
| `MediaMarker.swift` | Parser für den Medien-Marker (`div.merlin-media`) im Content, Auflösung der Audio-Quelle (Marker → `GET /articles/{id}/media`), Abtrennen des führenden Hero Images |

---

## ViewModel (`Sources/Merlin/ViewModels/`)

Vermittlungsschicht zwischen Services und Views.

| Datei | Zweck |
|-------|-------|
| `ArticlesViewModel.swift` | Haupt-State-Manager für die Artikelliste (`@Observable`); verwaltet: Array aller Artikel, aktiven Filter (inkl. neuem `videos`-Filter), Suchbegriff, Ladezustand, Offline-Status (`isOffline`), Fehlermeldungen, Zählerstände, ausgeblendete Tags. Bietet Mutationsmethoden mit optimistischen Updates (`toggleFavorite`, `toggleArchive`, `delete`, `setTags`), die bei Netzwerkfehlern in die `OfflineMutationQueue` einreihen; einen **Undo-Stack** (`UndoableAction`, `undo()`, `undoToast`) für rückgängig machbare Aktionen; zeigt beim Kaltstart zuerst den Stand aus `ArticleCacheService` (`isShowingCachedList`), lädt/cached Artikel darüber auch als Offline-Fallback; stößt Bild-Prefetching über `ImageCacheService` an; lauscht auf SSE-Events (`startProcessingListenerIfNeeded`) für Echtzeit-Aktualisierungen verarbeiteter Artikel |
| `SiteCredentialsViewModel.swift` | State für die Paywall-Abo-Zugangsdaten-Verwaltung (`@Observable`); lädt/speichert/löscht Zugangsdaten über `MerlinAPI.getSiteCredentials`/`updateSiteCredential`/`deleteSiteCredential`; liefert `connectableDomains` (unterstützte Domains ohne gespeicherte Zugangsdaten) für die "Abo hinzufügen"-Auswahl in `SiteCredentialsView` |

---

## Views (`Sources/Merlin/Views/`)

SwiftUI-Views, die ausschließlich für Darstellung und Nutzereingabe zuständig sind.

| Datei | Zweck |
|-------|-------|
| `ArticleListView.swift` | **Hauptscreen**: zeigt Artikelliste oder -raster (Liste/Grid umschaltbar); Toolbar mit Tag-Filter (Sichtbarkeits-Icon; in der Tag-Ansicht ausgeblendet, dort steht „Archivierte ausblenden“ als erster Punkt im Zahnrad-Menü), Filter-Menü (Ungelesen/Alle/Favoriten/Archiv/Videos), Suche, Layout-Umschalter, Einstellungs- und Hinzufügen-Button; Pull-to-Refresh; Empty-State-Anzeige (leere Ungelesen-Liste mit „Link hinzufügen“ und Teilen-Erklärung); reagiert auf `AppNavigator.articleIdToOpen` (Deep-Link aus Erinnerungs-Benachrichtigung) und zeigt nach der Ersteinrichtung `OnboardingTourView`; zeigt einmalig den Löschfrist-Hinweis (Alert), wenn der Server eine neue oder kürzere Frist meldet |
| `ArticleRowView.swift` | Wiederverwendbare Listenzeile (`ArticleRowView`): zeigt Titel, Seitenname, Lesezeit, Excerpt, Tags, Favicon/Thumbnail, Leseforschritts-Indikator, bei archivierten Artikeln (`showArchivedState`) Hinweis „Archiviert“ und abgeblendet; Swipe-Aktionen (archivieren, favorisieren, löschen); Kontextmenü mit Teilen/Kopieren/Löschen/Tags bearbeiten/Erinnerung |
| `TagNavigationList.swift` | Tag-Baum zum Navigieren (`TagNavigationList`: auswählen, auf-/zuklappen, umbenennen, verschieben, löschen, Tag-Filter aufheben), genutzt vom Seitenmenü und vom Tag-Sheet der Kartenansicht (`TagNavigationSheet`) |
| `CardViewChrome.swift` | Schwebende Glas-Bedienelemente der Artikelliste (Karten- und Listenansicht): `CardViewBottomBar` (Medienart-Picker + Kategorie-Menü), Glas-Hintergründe (`floatingGlassCircle`/`floatingGlassCapsule`, Liquid Glass ab iOS 26), `ListOnlySearchable` (Suchleiste nur in der Listenansicht), `LiveTourAnchors` (Rahmen des „+“-Knopfs für die Tour) |
| `ArticleCardView.swift` | Eigenständige Rasterkarten-Variante (`ArticleCardView`) ohne Wischgesten (Aktionen über das Kontextmenü); Leseforschritts-Ring, Kontextmenü; archivierte Artikel (`showArchivedState`) mit Plakette `ArchivedBadge` auf dem Bild und abgeblendet |
| `ArticleReaderView.swift` | **Vollbild-Reader** (mit Abstand größte View, ~2300 Zeilen): rendert Artikelinhalt in `ArticleWebView` (`WKWebView`-Wrapper) mit eigenem HTML/CSS-Template; Highlight-System mit JS-Bridge und Farbauswahl-Toolbar (mit Knopf „Kommentieren“; Push-Updates zeichnen alle Markierungen neu, Kommentar-Zähler als Plakette an der Markierung, Rückfrage vor dem Entfernen kommentierter Markierungen); Kommentare über `CommentsSheet` (Seitenmenü bzw. Toolbar); Bild-Tap → `ImageLightboxView`; Lese-Einstellungen über eigenes Appearance-Sheet (Schriftgröße, Theme, Schriftart, Papierstruktur); konfigurierbarer Lesefortschrittsbalken; gespeicherte Scroll-/Leseposition (`ScrollPositionRestorer`); Link-Abfangung mit Aktionssheet; PDF-Artikel (`isPDF`) zeigen `PDFArticleView` statt des äußeren `ScrollView` (`pdfReader`: wegklappender Kopf, Datei-Metadaten als Sheet, Seite als Leseposition) (Vorlesen/Erscheinungsbild im Menü ausgeblendet); rechtes Seitenmenü (Drawer) mit Tags, Erinnerung, Melden, Teilen; eingebettetes Piper-TTS-Panel; eigene `ArticleTagSheet` für Tag-Bearbeitung (Tags als Baum über `TagTreeSelectionList`); Undo-Toast (theme-aware); Paywall-Warnbanner (`PaywallWarningBanner`, sichtbar bei gesetztem `requiresLoginDomain`) mit Sprung in `SiteCredentialsView` und Retry-Aktion (Löschen + Neu-Anlegen via `ArticlesViewModel`); Inline-Videos (`figure.merlin-inline-media` aus dem Server-`InlineMediaService`): `merlinInlineMediaJS` legt in `<merlin-inline-player>` ein natives `<video>`/`<audio>` (mp4/HLS, `allowsInlineMediaPlayback`) mit dem Vorschaubild als Poster darüber, Bild und "Zum Video"-Link werden per CSS ausgeblendet und kehren bei Wiedergabefehler zurück; Support-Infobox (Abo-/Spendenlink der Quelle, `Article.supportBox` aus `getArticle`): wird per JS (`supportBoxScript`, nicht Teil des HTML-Strings, damit spätes Eintreffen die Seite nicht neu lädt) als `<merlin-support-box>` nach einem pseudo-zufälligen Top-Level-`<p>` eingefügt, in der Akzentfarbe und mit dem Icon der konkreten Artikelseite als eigene Spalte (2,5 em, ohne Kachel-Hintergrund) über die volle Boxhöhe, Text rechts daneben vertikal zentriert (`SupportBox.iconUrl`, vom Server aus dem Seiten-HTML gelesen; ein nicht ladbares Icon wird entfernt, es ist von Lightbox-Tap, Debug-Panel und "Bild nicht abrufbar"-Platzhalter (`articleReader.imagePlaceholder.unavailable`) ausgenommen); Autorenboxen am Artikelende (`AuthorBoxHTML`) statt der Zeile „Autor, Medium“, sobald ein Autor Foto oder Bio hat |
| `AuthorBoxHTML.swift` | HTML/CSS der **Autorenboxen** (Foto, verlinkter Name, Kurzbiografie aus `Article.authors`, Content-Filter `<author-image>`/`<author-bio>` in merlin-nextcloud) als `<merlin-author-box>` hinter dem Artikeltext; URLs und Bluesky-Handles in der Bio werden zu Links; Gegenstück zu `src/author-box.js` im Web-Reader |
| `QuoteMode.swift` | Zitat-Ansicht im Reader: `QuoteModeController` (5-s-Timer nach stehender Auswahl, Abgreifen per `merlinEnterQuoteMode`/`merlinQuoteRects` im Reader-JS, WebView-Snapshot auf die Zeilen zugeschnitten, Fenster-Snapshot als Hintergrund), `QuoteModeLayer` (Overlay, Statusleiste, Lebenszyklus), `QuoteGlassOverlay` (Glas, gleitender Text, „Bild speichern“/„Teilen“), `QuoteImageRenderer` (Zuschnitt, Bild mit Core-Image-Unschärfe) und `QuoteImageActions` (Fotos „nur hinzufügen“, Teilen-Menü) |
| `ImageLightboxView.swift` | Vollbild-Bildbetrachter mit Pinch-Zoom und horizontalem Wischen zwischen allen Bildern eines Artikels (Endlos-Karussell via Index-Multiplikation); Drag-to-dismiss mit dynamischer Backdrop-Opazität (blockiert bei Zoom); Live-Text-Knopf (`ImageAnalyzer.isSupported`) legt `LiveTextImageView` über das aktuelle Bild (Zoom/Wischen/Dismiss solange aus) |
| `LiveTextImageView.swift` | `UIImageView` mit VisionKit `ImageAnalysisInteraction` (Text auswählen, kopieren, übersetzen, Datenerkennung); `LiveTextLoader` lädt Bild und Analyse |
| `EventEditSheet.swift` | EventKitUI `EKEventEditViewController` vorausgefüllt aus `RecognizedTextEvent` (läuft außerhalb der App, keine Kalenderberechtigung nötig) |
| `PDFArticleView.swift` | Zeigt die PDF eines PDF-Artikels im Reader: lädt über `PDFCacheService`, zeigt das ganze Dokument in einem eigenen, scrollenden `PDFView` (fortlaufend, Pinch-Zoom von Seitenbreite bis 5×), der bei PDFs den äußeren Reader-`ScrollView` ersetzt; Leseposition ist die Seite (`onPageChange` meldet `Seite / (Seitenzahl − 1)`, Wiederherstellung springt zur Seite, `onRestored` für den Quick-Close-Guard), `onScroll` blendet Leisten und Kopf ein/aus; native Textauswahl mit derselben Farbleiste wie bei Text-Artikeln (`HighlightToolbarView` über `onSelectionChanged`, Knöpfe über `HighlightActionHandler.pdfApplyColor`/`pdfComment`), Markierungen als `PDFAnnotation` nur im Speicher, gespeichert als Seite + normierte Rechtecke (`Highlight.pdfPage`/`pdfRects`, `PDFHighlightGeometry`, gleiche Form wie im Web), offline über `HighlightCacheService`/`OfflineHighlightQueue`; Tippen auf eine Markierung: Kommentare oder Entfernen; „Im Text zeigen“ per Notification `merlinRevealPDFHighlight`; Lade-, Fehler- (Retry + „Im Browser öffnen“) und Passwortschutz-Zustand |
| `FileMetadataSection.swift` | Metadaten unter einem Datei-Eintrag als ausklappbare Gruppen (nur unter PDFs nötig; sonst zeigt `ArticleWebView` den Abschnitt `section.merlin-file-metadata` aus dem Content selbst) |
| `ArticleShareLink.swift` | `ArticleShareLink` (Links per SwiftUI `ShareLink`, Dateien per Knopf) und `FileSharePresenter`: lädt die Datei mit Lade-Dialog (Abbrechen) und öffnet dann `UIActivityViewController` mit der lokalen Datei-URL vom obersten View Controller aus (geht auch aus Kontextmenüs); ein verzögerter `Transferable` mit `public.image` wurde von Telegram/Signal nicht angenommen |
| `RenameFileAlert.swift` | Alert zum Umbenennen eines Datei-Eintrags (Name ohne Endung, Endung bleibt), `ArticlesViewModel.renameFile` → `PUT /articles/{id}/file-name`; `.renameFileAlert(article:viewModel:)` |
| `RenameTagAlert.swift` | Alert zum Umbenennen eines Tags (langes Drücken in der Tag-Liste), `ArticlesViewModel.renameTag` → `PUT /tags/{id}`; `.renameTagAlert(tag:viewModel:)` |
| `CachedAsyncImage.swift` | Bildanzeige, die zuerst aus dem `ImageCacheService`-Diskcache liest und nur bei Cache-Miss über `URLSession` nachlädt (und dabei persistiert) – so laden wiederkehrende Bilder (Karte → Reader) sofort von der Platte |
| `NoImageView.swift` | Platzhalterbild (`no-img.png`) für Artikel ohne Vorschaubild (mit `isPDF`: PDF-Symbol statt Logo); lädt die PNG direkt aus dem Modul-Bundle (umgeht xcassets-Caching-Probleme bei SPM-Builds), Fallback: grauer Hintergrund |
| `OnboardingTourView.swift` | App-Tour mit vier Karten (Speichern, Bedienung, Lesemenü, andere Merlin-Apps), überspringbar und über das Zahnrad-Menü erneut startbar; nutzt `TourAnchorKey`/`tourAnchor(_:)`, um View-Frames für die Spotlight-Aussparung zu ermitteln; enthält `MerlinPlatformLinks` |
| `FirstRunViews.swift` | Ersteinrichtung: Willkommen, Anmelden (Login Flow im nicht-persistenten `WKWebView`), Einrichten (Akzentfarbe, Bibliotheksausweis, Löschfrist), Erster Artikel; `ShareExplanationSheet` |
| `AccentColorChooser.swift` | Farbpunkte plus eigener Farbwähler für die Akzentfarbe |
| `ReaderHints.swift` | Einmalige Hinweiskarte beim ersten Öffnen eines Text-Artikels (Markieren, Vorlesen, Zitat-Tafel, öffentlicher Link/Kommentare) |
| `AddArticleSheet.swift` | Modal-Sheet zum Hinzufügen eines neuen Artikels: URL-Eingabe, Tag-Raster mit Vorschlägen, Erstellung neuer Tags; löst Tags auf und persistiert via API |
| `TagFilterSheet.swift` | Sheet zum Verwalten ausgeblendeter Tags als eingerückter Baum; in der Liste ausgewählte Tags samt Unter-Tags werden aus `ArticleListView`/`ArticleCardView` herausgefiltert (`excludedTagIds`), mitausgeblendete Unter-Tags erscheinen abgeblendet |
| `MoveTagSheet.swift` | Sheet „Verschieben nach…“ aus dem Tag-Kontextmenü im Seitenmenü: wählt „Oberste Ebene“ oder einen neuen Eltern-Tag; der Tag selbst und seine Unter-Tags stehen nicht zur Wahl |
| `TagTreeSelectionList.swift` | Tag-Auswahl als eingerückter Baum mit Häkchen-Kreisen (wie in der Share-Extension) für „Tags bearbeiten“ (`ArticleTagSheet`); Antippen folgt `TagTree.toggling` |
| `TagParentPicker.swift` | Menü-Picker „Unter“ für den Eltern-Tag eines neu angelegten Tags (in `AddArticleSheet` und `ArticleTagSheet`) |
| `CommentsSheet.swift` | Kommentar-Dialog des Readers: Threads mit Antworten (Zitat der Textstelle, „Im Text zeigen“), neuer Kommentar an Markierung oder Artikel, Antworten, eigene Kommentare bearbeiten, beliebige löschen; filtert auf eine Markierung, „Alle Kommentare“ hebt das auf; liest live aus `CommentStore` |
| `ReminderSheet.swift` | Sheet zum Setzen/Ändern/Stornieren einer Erinnerung für einen Artikel (`DatePicker`, Fehlerbehandlung bei fehlender Benachrichtigungs-Berechtigung) |
| `RemindersView.swift` | Übersicht aller ausstehenden Erinnerungen, sortiert nach Fälligkeit; Swipe-to-Delete |
| `ReportArticleSheet.swift` | Melde-Sheet: optionaler Kommentar vor dem Versand der Meldung ans `merlin-reports`-Backend; `ReportFeedback`-Enum (`success`/`failure`) statt fragiler String-Prefix-Checks |
| `SettingsView.swift` | Einstellungs-Übersicht mit Unterseiten (`SettingsPages.swift`), Sprung in `SiteCredentialsView` (Paywall-Abos), Abmelden. Nur mit Anmeldung erreichbar |
| `SiteCredentialsView.swift` | Sheet zur Verwaltung von Paywall-Abo-Zugangsdaten (z. B. Tagesspiegel Plus): Liste verbundener Domains mit Status (verbunden/fehlgeschlagen/ungeprüft) und Swipe-to-Delete, Auswahl-Liste noch nicht verbundener, unterstützter Domains; öffnet pro Domain ein Eingabe-Sheet (`SiteCredentialEditView`, private) mit sofortigem Server-seitigem Login-Test beim Speichern; optionaler `preselectedDomain`-Parameter öffnet das Eingabe-Sheet automatisch (Aufruf aus dem Reader-Paywallbanner); Abschnitt „Bibliotheksausweis (Genios)“ mit Sprung in `GeniosLibraryPickerView` |
| `GeniosLibraryPickerView.swift` | Bibliotheken mit GENIOS eBib zum Anhaken, mit Suche (auch beim Einrichten) |

---

## Extensions (`Sources/Merlin/Extensions/`)

| Datei | Zweck |
|-------|-------|
| `Color+Hex.swift` | Extension auf `SwiftUI.Color` zum Parsen von 6-stelligen Hex-Farbstrings (`#RRGGBB`) |
| `UIImpactFeedbackGenerator+Haptics.swift` | `HapticFeedback`-Enum mit benannten Haptik-Presets (`lightTap`, `mediumTap`, `heavyTap`, `success`, `error`, `warning`) für konsistentes Feedback bei Nutzerinteraktionen |
| `UIWindow+Shake.swift` | Erweitert `UIWindow.motionEnded`, um Schüttel-Gesten als `.deviceDidShake`-Notification app-weit zu posten (Standard-UIKit-Hook für Motion-Events in SwiftUI) |
| `View+Shake.swift` | `.onShake { }`-View-Modifier, der auf die `.deviceDidShake`-Notification reagiert (z. B. zum Auslösen von Undo) |

---

## Assets

| Pfad | Zweck |
|------|-------|
| `Sources/Merlin/Assets.xcassets/` | App-Icon und Akzentfarbe der Hauptapp |
| `Sources/MerlinShare/Assets.xcassets/` | App-Icon der Share-Extension |
| `Sources/MerlinShare/merlin-logo.png` | Merlin-Logo im Kopf der Share-Extension, als einfache Datei aus `Bundle.module` geladen (SwiftPM-Builds kompilieren keinen Asset-Katalog) |
| `Sources/Merlin/paper-texture.png` | Nahtlose Papier-Kachel (Graustufen, 512×512) für den Reader-Hintergrund in Hell/Sepia (`PaperBackground` in `ArticleReaderView.swift`); per `.copy` im Bundle, erzeugt von `scripts/generate-paper-texture.py` |

---

## Geteilter Code (`Sources/MerlinShared/`)

Von Hauptapp und Share-Extension genutzt, Tests in `Tests/MerlinSharedTests/`
(laufen ohne iOS-SDK, auch unter Linux).

| Datei | Zweck |
|-------|-------|
| `KeychainAccessGroups.swift` | Welche Keychain-Access-Groups den Login teilen: xtool ersetzt `keychain-access-groups` jedes Bundles durch dessen eigene Gruppe (`<Team>.<Bundle-ID>`), die Extension kann die Gruppe der App deshalb nicht lesen. Geteilt wird über die App-Group aus den Entitlements; ihr von xtool umgeschriebener Name (`group.XTL-<Team>.dev.merlin`, ohne xtool `group.dev.merlin`) wird zur Laufzeit aus der Bundle-ID abgeleitet. Danach die alte Gruppe `2R735BXV66.XTL-2R735BXV66.dev.merlin.app` (nur Lesen/Migration) |
| `SharedKeychain.swift` | Login-Speicher über ein `KeychainBackend` (echt: `SystemKeychainBackend` mit `SecItem*`): liest die Gruppen der Reihe nach, schreibt in die erste, die es annimmt (und aktualisiert vorhandene Kopien in den anderen), löscht in allen; `migrateIfNeeded()` kopiert Werte aus der alten Gruppe in die App-Group (ruft die Hauptapp beim Start auf, nur sie kann die alte Gruppe lesen) |
| `GeniosSearch.swift` | `GeniosLibrary` und Such-Link „Bei Genios suchen“ (GENIOS eBib der angehakten Bibliothek) für die Titel, die dort geführt werden: Autor in Anführungszeichen, sonst markante Wörter der Überschrift, plus 7 Tage um das Online-Datum; `nil` bei eigenem Login für die Website. Gegenstück: `frontend/src/genios.js` in merlin-nextcloud (gleiche Domainliste) |
| `PendingShare.swift` | Ohne Anmeldung geteilte Links in den `UserDefaults` der App-Group (Name wie beim Schlüsselbund aus `KeychainAccessGroups`) |
| `ReadInMerlinLink.swift` | Deep-Link `merlin://read?url=…` zwischen „Jetzt in Merlin lesen“ und der Hauptapp: baut ihn aus einer http(s)-URL (alles außer unreservierten Zeichen kodiert) und liest die Artikel-URL wieder heraus |

## Share-Extension (`Sources/MerlinShare/`)

Eigenständiges Target, das im iOS-Teilen-Menü erscheint.

| Datei | Zweck |
|-------|-------|
| `ShareViewController.swift` | Herzstück der Share-Extension; drei UI-Modi: *Ohne Anmeldung* (geteilten Link für die App merken bzw. Hinweis zum Anmelden), *Staging* (URL-Vorschau bzw. Dateiname/Anzahl + Größe, dazu Tag-Auswahl als eingerückter Baum; ein Unter-Tag wählt seine Eltern-Tags mit aus, ein abgewählter Tag seine Unter-Tags ab), *Saving* (Fortschrittsanzeige, beim Hochladen mit Balken „Datei x von y“); extrahiert URLs aus `NSExtensionItem` und, wenn keine Web-URL dabei ist, Dateien (Fotos, Videos, Audios, PDFs, sonstige Dokumente; kopiert per `loadFileRepresentation` in einen eigenen Temp-Ordner); lädt Tag-Liste vom Server; erstellt Artikel via POST; teilt Credentials über `SharedKeychain` (App-Group als Schlüsselbund-Access-Group) mit der Hauptapp |
| `ImageCompressor.swift` | Komprimierungsstufen für geteilte Fotos (stark: 1600 px/JPEG 0,55, schwach: 4096 px/JPEG 0,8, unkomprimiert) über ImageIO, je mit Gesamtgröße und Vorschau-Ausschnitt; GIF/SVG bleiben unverändert |
| `TextRecognizer.swift` | Texterkennung (Vision `VNRecognizeTextRequest`, genau, Sprache automatisch) in geteilten Fotos nach der Komprimierung; der Text geht als `text` an `POST /files` |
| `CompressionTile.swift` | Kachel einer Komprimierungsstufe im Share-Sheet (Vorschau, Titel, Größe) |
| `FileUploader.swift` | Lädt geteilte Dateien in den Nextcloud-Ordner „Merlin Dateien“ (nur merlin-nextcloud ab 1.0.18): `POST /files/target` (Zielpfad im Unterordner der Dateiart), WebDAV-Upload (ein `PUT` bis 10 MB, darüber Chunked Upload v2 mit 10-MB-Stücken, einzelne Wiederholung je Stück), dann `POST /files` (Eintrag in der Liste mit Tags) |

## Aktion „Jetzt in Merlin lesen“ (`Sources/MerlinRead/`)

Action-Extension (`com.apple.ui-services`), erscheint im Teilen-Menü als „Jetzt in Merlin lesen“ / „Read in Merlin“, also auch nach langem Drücken auf einen Link → „Teilen…“.

| Datei | Zweck |
|-------|-------|
| `ActionViewController.swift` | Holt die URL aus dem geteilten Inhalt (Web-URL, sonst erster Link im Text), öffnet die Hauptapp per `merlin://read?url=…` (über die Responder-Kette, `UIApplication.open`) und schließt sich sofort; braucht weder Login noch Netzwerk. Ohne Link oder wenn die App nicht aufgeht, ein kurzer Hinweis zum Wegtippen |
| `BundleRoot/<lang>.lproj/InfoPlist.strings` | Übersetzter Menütitel (`CFBundleDisplayName`); `xtool.yml` kopiert die Ordner in den Bundle-Root, weil iOS den Namen nur dort liest |

Die Hauptapp registriert das Schema `merlin` (`Info.plist`), `MerlinApp` reicht die URL über `AppNavigator.urlToRead` an `ArticleListView` weiter: ist der Link schon in der Liste, öffnet der Reader ihn direkt, sonst wird er wie ein geteilter Link gespeichert (`addArticle`) und sofort geöffnet; der Reader zeigt den Lade-Spinner, bis der Server den Inhalt extrahiert hat.

---

## Lesestatistik

Speichern und Archivieren erfasst der Server selbst (`/api/stats`, merlin-server). App und
Teilen-Menü liefern Gerät und Zeitpunkt mit (`MerlinShared/StatsContext.swift`) und, nur wenn
eingeschaltet, den Standort (`MerlinShared/StatsLocator.swift`, CoreLocation). Die App misst die
Lesedauer (`Services/StatsService.swift`, `ReadingSession`) und zeigt die Auswertung in
`Views/StatisticsView.swift` (Einstellungen → Statistik). Ob eine Share-Extension den Standort
bekommt, ist noch auf keinem Gerät geprüft.

Die Karte der Orte (`Views/StatsMap.swift`) ist eine `WKWebView` mit dem mitgelieferten Leaflet 1.9.4
(`Resources/leaflet`, BSD-2-Clause; `stats-map.js` zeichnet, gleichlautend in merlin-android). Aus dem
Netz kommen nur die Kacheln von tile.openstreetmap.org, mit eigener Kennung und ohne Referer.

## Architektur-Überblick

Die App folgt einem klaren MVVM-Muster mit Offline-First-Erweiterungen:

```
Views  ←→  ViewModel  ←→  Services (API, Caches, Queue, Reminder, Report, Credentials, Preferences)
                ↑                          ↑
            Models               Persistenz (Disk-JSON, Keychain, UserDefaults)
       (Article, Tag, Highlight, Reminder)
```

Besondere Muster:
- **`actor`-basierte Services** (`MerlinAPI`, `ArticleCacheService`, `ImageCacheService`, `ReminderService`, `ReportService`) für Thread-Sicherheit
- **`@Observable`-Makro** (SwiftUI 5+) statt `ObservableObject`
- **Offline-First**: `ArticleCacheService` + `ImageCacheService` halten die App ohne Netzwerk nutzbar; `OfflineMutationQueue` puffert fehlgeschlagene Mutationen und spielt sie via `NWPathMonitor` automatisch nach
- **Optimistische Updates + Undo-Stack** in `ArticlesViewModel` für sofortiges UI-Feedback bei Mutationen
- **SSE-Streaming** via `AsyncThrowingStream` für Echtzeit-Artikel-Updates
- **Schlüsselbund-Sharing** (Access-Group `2R735BXV66.XTL-2R735BXV66.dev.merlin.app`) für Credential-Sharing zwischen Hauptapp und Share-Extension
- **JavaScript-Bridge** (`WKScriptMessageHandler`) für Highlight- und Bild-Tap-Operationen im WebView
- **Lokale Benachrichtigungen** (`UNUserNotificationCenter`) für Artikel-Erinnerungen mit Deep-Link-Navigation über `AppNavigator`
- **Ersteinrichtung** vor der Artikelliste (`FirstRunStore`), danach die **Spotlight-App-Tour** via `PreferenceKey`-basierter Geometrie-Erfassung (`tourAnchor`)
