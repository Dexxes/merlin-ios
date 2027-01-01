# Changelog

All notable changes to Merlin for iOS are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- New first-run setup: welcome, sign-in, accent color, library card and deletion period on one
  page, and saving your first article. Existing users see nothing of it.
- A one-time card in the reader explains highlighting, reading aloud, the quote card and public
  links.
- The empty reading list offers to add a link and explains sharing.
- Sharing a link while signed out keeps it and saves it after you sign in.
- Unread articles and their images are fetched in the background when iOS allows it (at most
  every three hours), so they are available offline without opening the app (images only on
  Wi-Fi if that option is on; off when articles are not saved offline).
- The app starts with the saved article list right away and updates it from the server
  afterwards, instead of keeping the splash screen up until the server answered.
- Titles and teasers are hyphenated: in the article list, the reader header and the reminders.

### Fixed
- Signing in no longer fails on a brief network error; errors are shown in your language below
  the address instead of behind the login page, and cancelling shows no error.
- No "not configured" error on the first start without an account.
- Signing out also discards a library selection not yet sent to the server.
- Builds with xtool 1.x: the share sheet and "Read in Merlin" keep their code, so
  they no longer risk opening as an empty white sheet.

### Changed
- The app tour is down to four cards (saving, controls, reading menu, other Merlin apps).
- The share sheet no longer asks for server, username and app password; sign in in the app.
- The app tour now also offers to share the link to the Firefox add-on.
- "Clear cache" no longer signs you out. Cached content is removed; reminders and
  changes not yet synced are kept.

### Added
- Reading statistics: places are shown on an OpenStreetMap map (Leaflet, BSD-2-Clause, bundled).
- Reading statistics (Settings → Statistics): websites, times of day, waiting times, places.
- Measured reading time, and optional places at the best GPS accuracy when saving, archiving and
  reading (off by default, per device).
- App icon variants for the dark and tinted (monochrome) home screen, with a
  transparent background.
- New menu entry “Merlin apps and extensions” in the article list with links to the other Merlin platforms.
- Share a subscription login with other accounts on your server (username or
  e-mail address), and remove logins shared with you. Needs a server with
  subscription sharing.
- Card view shows two columns in landscape, on phones and tablets.
- Sites Merlin cannot read are reported as soon as you save them (share sheet,
  "+", links in an article), and no article is created. Needs the matching
  merlin-nextcloud or standalone server.
- "Read from here": select a word in an article and tap the new button next to
  "Quote card" to have it read aloud from that word on. Needs a server with the
  matching merlin-nextcloud change; older servers start at the beginning.
- Rename tags: long-press a tag in the tag list and choose "Rename…".
- "Hide archived" as the first item of the gear menu while a tag is open. It
  replaces the eye button there, and the choice is remembered.
- The full-screen image viewer shows the image caption and credit. Long captions
  are shortened; tap to read them in full. Tap the image to hide the caption
  and the other controls.
- The full-screen image viewer uses the whole screen height, also under the
  status bar and home indicator. A zoomed image can no longer be dragged off
  the screen.
- Reminders right in the share sheet, with quick choices (this evening, tomorrow,
  weekend, next week, own date and time). The reminder sheet in the reader offers
  the same choices; their times are set in Settings.
- Reminders and quick-choice times sync across all devices (on opening the app and
  when iOS allows a background refresh; needs merlin-nextcloud 1.1.4 or the
  matching standalone server). A hint warns when a reminder is less than 30
  minutes away.
- Audio players in the middle of an article (e.g. ARD Sounds episodes on ard.de)
  show the episode cover, and every player remembers its own playback position,
  synced across devices. Needs merlin-nextcloud 1.1.2.
- "Search on Genios" button on articles that are behind a paywall, for newspapers
  and magazines that public libraries offer through GENIOS. It appears once you tick a library you
  have a card for (under the subscription logins, or in the app tour) and opens
  that library's search in the browser with the author and the publication week;
  you sign in yourself. Not shown for sites where your own subscription login
  works.
- The playback position of videos is remembered now (ARD/ZDF/Arte player, lead
  video and YouTube articles), and audio and video positions are synced across
  devices. Needs merlin-nextcloud with the `media-position` endpoint; follows
  the "save reading progress" setting.

### Added
- Read aloud: a download button in the player saves the audio for offline
  listening. The first download asks how long to keep it (until archived, 7 days
  or a custom number of days); it can be changed in the settings. Archiving or
  deleting an article always removes its audio.
  The download shows its progress in percent. Cards and list rows mark
  articles whose audio is on the device.

### Fixed
- The local storage figure in the settings now includes downloaded read-aloud audio.
- Read aloud shows the correct audio length: the finished file is measured
  instead of assuming 64 kbps, and the estimate while loading comes from the
  server (`X-Merlin-Audio-Duration`).
- A YouTube video at the top of an article (e.g. heise.de c't uplink) is shown in
  place of the lead image and can be played, flush below the header like the image.
- ARD, ZDF, 3sat and Arte videos play with sound when the ring switch is off.
- Their video now sits edge to edge under the article header, like a lead image,
  instead of as a small card inside the article.
- Settings: the sheet for website credentials no longer closes by itself when
  it is opened for the first time.
- The TikTok and X logos used as lead image and thumbnail are white instead of
  black in dark mode.
- PDFs that use fonts which are neither embedded nor available on iOS (for
  example printed papers of the Berlin parliament) are readable now. PDFKit
  tore their words apart; those fonts are replaced by Helvetica while the
  document is shown. The cached file stays unchanged.
- Read aloud no longer breaks off in the middle of an article. The player
  stopped at the length the audio file had when it was opened; it now reopens
  the file and carries on. A download that fails is reported instead of ending
  silently, and a phone call or unplugged headphones pause the playback.

### Changed
- Reports go to your own Merlin server instead of an external report backend.
  They are anonymous; by default the server passes them on to the Merlin
  developers, and the report sheet says so. Needs the matching merlin-nextcloud or standalone server.
- Read aloud starts sooner: playback begins once about 3–4 seconds of audio have
  arrived instead of about 10.
- Article view: smaller title, and the caption of the lead image is no longer
  bold. The bottom bar and the hands-free reading bar now float as glass
  capsules in the accent color. Read aloud uses one flat capsule above the
  bar (play/pause, progress, X to stop) instead of the expanded and
  minimized panel.
- Article view: the bottom bar is Back, Archive, Share and "…". Share opens a
  menu: share, open in browser, copy the original link, share the reading view
  by link, report the article. "…" holds the article actions, including
  hands-free reading, which is now always offered; its switch in the
  appearance sheet is gone.
- Article view: the side menus on both edges are gone (the navigation menu
  on the left too). Appearance moved to
  the "…" menu, which also holds "Move to Reading List" for archived
  articles and "Rename" for files. The app tour shows the new menu.

### Added
- Article view: automatic hyphenation in body text, lists and captions, in
  the language detected from the article. Headings, quotes, code and tables
  are not hyphenated.
- "Read in Merlin" ("Jetzt in Merlin lesen") in the share sheet, also after
  long-pressing a link and choosing "Share…": the link is saved like a
  shared one and the article opens in the reader right away (while the
  server is still extracting it, the reader shows its loading spinner). A
  link that is already in the list opens directly without being saved
  twice. Implemented as a separate action extension (`MerlinRead`) that
  hands the URL to the app via `merlin://read?url=…`.
- Card view without a navigation bar: the tag filter (top left), search
  and "+" (top right) float as glass buttons over the cards. The
  magnifying glass opens a search field in their place, the X closes it
  and clears the search. At the bottom center a glass bar combines a
  picker for Text, Video, Audio and Files with the current view
  (e.g. "Unread"), which opens a menu of the views for that media type.
  All floating controls hide while scrolling down and come back when
  scrolling up. The list view keeps its navigation bar and search bar.
- Card view replaces the side menu: reminders and settings sit next to
  the tag filter in the top left glass group (the gear also offers list
  view and the app tour), and a tag button at the right of the bottom bar
  opens the tag tree as a sheet (select, move, delete, clear the tag
  filter). The list view uses the same floating glass buttons and bottom
  bar instead of its navigation bar, search bar and side menu; swiping
  from the left edge in the article list no longer opens a side menu (the
  reader keeps it). The gear switches between list and card view. The
  app tour explains the new controls instead of the side menu.
- Quote card: selecting text in an article shows a glass "Quote card"
  button next to the highlight toolbar. Tapping it lets colorless frosted
  glass cover the reader and the selected text glides to the
  middle of the screen on its own, without the highlight toolbar, bottom
  bar, system menu or status bar, ready for a screenshot. "Save Image" puts
  the same view (without the buttons) into Photos, "Share" opens the share
  sheet with it. Two checkboxes, "Author" and "Source", add a line such
  as "— Jane Doe · spiegel.de" under the quote, on screen and in the image
  (remembered on the device). Swiping sideways changes what lies behind
  the glass: the article itself, colorful bubbles, sunset, ocean, hearts,
  a rainbow, aurora or candy colors (dots below the Dynamic Island show the
  position; remembered on the device). "Design" opens a panel with typefaces (Original as in the
  article, Modern, Classic, Rounded, Georgia, Typewriter, Handwriting,
  Script), a size slider, text colors, a slider for the glass blur and a switch for the glow behind the
  text; the choice is remembered. The
  quote can be dragged anywhere on the screen and pinched to zoom it (just
  the view, the font size setting stays as it is); the saved image keeps
  position and zoom, and with a drawn background it shows exactly what is
  on screen. A few seconds after opening, a hint suggests turning the phone
  for the other format ("Rotate phone for 16:9" in portrait, "... for 9:16" in
  landscape), so images come out as 9:16 or 16:9. An X button at the top
  right or a tap anywhere else returns to the article; the
  selection is gone afterwards. Works for new selections and tapped
  highlights, in portrait and landscape, follows the reader theme, and uses
  a solid background with "Reduce Transparency". With VoiceOver every
  button of the highlight toolbar also offers a "Quote card" action.
  The button can be turned off under "Quote card" in the Appearance sheet. Text
  articles only for now.
- Free font choice in the reader's Appearance sheet: besides the four presets,
  "Installed font" opens a searchable list of every font family installed on
  the device (each shown in its own typeface). The chosen font applies to the
  article text and the poster header. It is stored on the device only; the
  server keeps receiving the preset, which also serves as fallback. Fonts
  installed via apps or profiles (Settings → General → Fonts) are not listed,
  since iOS only exposes them through the system font picker.
- "Contact Developer" under Settings → About opens a new email to the
  developer with the subject "Merlin/iOS: ".
- Privacy policy (PRIVACY.md, German and English), linked under Settings →
  About.
- Hands-free reading: the article scrolls down by itself. A fourth button in
  the bottom bar (on iPhone in landscape: in the action button's fan) starts
  it; "Hands-free reading" in the reader's Appearance sheet hides the button
  (shown by default). Tapping it starts scrolling and turns the bottom bar
  into a control bar with pause/resume, a speed slider (tortoise to hare,
  10–150 pt/s, remembered on the device) and a button to stop. Dragging the
  text yourself pauses it briefly; 1.5 s after letting go it continues from
  the new position. Selecting text, opening a sheet, the side menu, search,
  an image or video, or leaving the app pauses it until you tap play. At the
  end of the article it stops and does not move on to the next one. The
  screen stays on while it scrolls. Works in text articles and PDFs.
- Find in article: "Find in Article" in the reader's side menu (or ⌘F with
  a keyboard) opens a search bar at the top. All matches are highlighted in
  yellow, the current one in orange; the arrows (or Return, ⌘G / ⇧⌘G) jump
  to the next or previous match and the bar shows "3 of 12". The search
  ignores upper/lower case, finds text across formatting (e.g. half in
  italics) and starts at the current reading position. Works in text
  articles and PDFs. "Done" or Esc closes it and removes the highlights.
- Resize highlights: tap an own highlight in an article or PDF and drag the
  selection handles; when you let go, the highlight takes the new length and
  the handles stay so you can keep dragging. It is saved in place (same id),
  so comments stay attached and their quote follows. Changing the colour of
  a tapped highlight now works the same way instead of deleting and
  re-creating it, so commented highlights keep their comments. In PDFs,
  tapping a highlight now shows the handles and the colour bar (comments,
  remove) instead of a menu. Guest highlights and comment underlines are not
  resized. Works offline like other highlight changes. Needs merlin-nextcloud
  1.0.21; with older servers highlights behave as before.
- Article list: scrolling down in the card or list view now loads older
  articles, 50 at a time, instead of stopping after the newest 50. A spinner
  shows at the end of the list while they load; if loading fails, a button
  there tries again. Pull-to-refresh and returning to the app keep the
  articles already loaded. Works in every view (Unread, Continue, Favourites,
  Archive, tag view); offline, the cached articles are shown as before.
- Reader in landscape on iPhone: instead of the bottom bar there is a small
  round button in the bottom-right corner. Tapping it fans out Archive,
  Share, Tags, Appearance (not for PDFs) and Back in a quarter circle.
  Tapping the text switches the closed button between almost invisible and
  the accent colour. Portrait and iPad keep the bottom bar.
- Highlighting in PDFs: text in a saved PDF (link or file) can be selected
  in the reader. The same colour bar as in text articles highlights it in one of the five
  colours or starts a comment; tapping a highlight offers its comments or
  removing it. Highlights are stored on the server as page + rectangles, so
  the web reader shows them in the same place, and work offline like text
  highlights. Needs merlin-nextcloud 1.0.20.
- PDFs can be pinch-zoomed in the reader (up to five times the page width).
  The PDF now scrolls in its own viewer; the article header folds away while
  scrolling down and returns at the top, file details open as a sheet. The
  reading position of a PDF is the page: it is saved and synced as before
  and reopens at the start of that page (zoom is not saved).
- Share sheet: photos, videos, audio, PDFs and other files can be shared to
  Merlin. They are uploaded to the Nextcloud folder "Merlin files" (sorted
  into sub-folders by type, named in your Nextcloud language) and appear in
  the reading list like articles, with the tags you pick. Large videos go up
  in chunks with a progress bar. Links are saved as articles as before; files
  need merlin-nextcloud 1.0.18 and are not available with the Merlin server.
  Shared photos can be compressed before the upload: "Compress strongly"
  (up to 1600 px), "Compress lightly" (up to 4096 px) or "Uncompressed",
  each with a preview of the image detail and the resulting size; the last
  choice is remembered. Compressed photos keep all metadata (location,
  camera, date, IPTC/XMP) unchanged.
- Side menu: new "Files" tab (Nextcloud only) next to Text/Video/Audio with
  the files saved from the phone (not opened, favorites, archive), in list
  and card view. Uploaded videos and audio appear only there.
- Reader: below a saved file all embedded metadata is listed (file details,
  EXIF/GPS, IPTC, XMP, ID3, QuickTime/MP4, PDF info), grouped and
  collapsible; also below PDFs.
- Sharing a saved file (list, cards, reader) now shares the file itself, for
  example a photo you can save to Photos or a PDF for Files, instead of its
  Nextcloud link. The file is downloaded first (with a cancel button), then
  the share sheet opens with the file, so apps like Telegram and Signal
  accept it.
- Saved files can be renamed ("Rename…" in the context menu of list and
  cards and in the reader's side menu). The file in Nextcloud is renamed
  too and keeps its extension. Needs merlin-nextcloud 1.0.19.
- Text in images: when photos are shared to Merlin, the text in them is
  recognised on the device (Vision) and saved with the entry, shown under
  "Recognized text" and found by the search. In the full-screen image view
  a Live Text button lets you select, copy, translate or look up the text
  of the current image. "Done" at the top left leaves Live Text again.
- Recognized text with a date gets a "Create event" button below it. It
  opens the iOS "New Event" dialog filled in with title, date and time,
  place and the text as notes; you pick the calendar and save there. No
  calendar permission is needed.
- Reader: the article background now has a subtle paper texture in the Light
  and Sepia themes; the fibers scroll along with the text. It can be turned
  off with "Paper texture" in the appearance sheet. Dark stays pure black.
- Tags: tags can be nested like on Nextcloud. The side menu shows the tag
  tree with an arrow to expand or collapse sub-tags (remembered across
  launches); long-press a tag and choose "Move to…" to put it below another
  tag or back on the top level. Opening a tag also lists the articles of all
  its sub-tags, and hiding a tag hides its sub-tags too. When creating a new
  tag while adding or tagging an article, "Below" picks its parent tag.
  Selecting a sub-tag (in the app or the share sheet) also selects its parent
  tags; deselecting a tag also deselects its sub-tags. The share sheet and
  "Edit tags" list the tags as an indented tree instead of chips.

### Changed
- App tour updated to the current app: a new step explains the reader's
  bottom bar (back, archive, hands-free reading, share; landscape action
  button). The demo menus now show Continue reading, App Tour, Find in
  Article and Create Public Link, and the texts mention switching between
  Text/Video/Audio, sharing files, paper texture and installed fonts, and
  resizing highlights. A "Skip Tour" link ends the tour at any step.
  On iOS 26 the step card and its buttons use Liquid Glass ("Next" in the
  accent colour).
- App icon now has a purple background (#6C4AD0) instead of transparency,
  which App Store Connect rejects. The app itself keeps showing the
  transparent logo, including in the article list's title bar.
- Reader: author boxes at the end of an article now have two rows: photo and
  name (or author link) centred on top, the biography left-aligned and
  slightly smaller below, separated by a subtle centred line in the accent
  colour. The author link is in the accent colour and the coloured bar on
  the left is gone.
- App tour matches the current app: the "Quick Actions" step is gone, the
  sample article shows the poster header in the accent colour (topline,
  title, teaser, meta line, hero image and tone steps; the hero image is a
  drawn river landscape with an otter), and the highlight
  step shows the full-width bar docked to the screen edge with the five
  colours, Comment and Remove. The highlighted phrase now also shows in
  German.
- Card view: cards no longer react to swipes (no share on the left, no
  favorite/archive/delete on the right, no full-swipe archive). All these
  actions stay in the long-press menu; the list view keeps its swipe
  actions. The tour's "Share Articles" step now only appears in list view.

### Removed
- "Open via archive.ph" in the reader's side menu.

### Fixed
- Audio articles: the caption below the cover is no longer set in capitals.
- Instagram embeds are shown at their full height instead of being cut off.
- Reading progress no longer floods the server with requests. Positions
  for articles that were deleted on the server (404/410 or another
  permanent 4xx) are dropped instead of being re-sent every second while
  reading. While scrolling, the position goes to the server at most every
  15 seconds and only when it changed; closing the article or leaving the
  app still sends it right away. Failed pushes wait 1 s, 2 s, 4 s … up to
  5 minutes, a position is given up after 10 server errors, and only a real
  reconnect (not every Wi-Fi/cellular handover) triggers a retry.
- Share extension: no white card unfolds behind the dimmed background any
  more when it opens; the app behind it stays visible under the dimming.
- Share extension: it asked for the server, username and app password
  although the app was logged in. Builds with xtool 2.0 sign the extension
  with its own Keychain access group only, so it could no longer read the
  app's group. The login is now kept in the app group that both share
  (`group.dev.merlin`, under xtool `group.XTL-<Team>.dev.merlin`); the app
  copies an existing login there at launch, so open Merlin once after
  updating. The group names come from the embedded provisioning profile,
  because xtool may reuse an app group created earlier under another name.
  Long-pressing the logo in the share extension (and the developer section
  in Settings) shows which Keychain groups can be read. Shared code lives in
  the new `MerlinShared` target, with tests.
- Quote card: rotating the phone no longer flashes the article or a blank
  screen. The old text and glass stay in place, fitted to the new screen; the
  new glass is drawn underneath, fully opaque, and only then does the old one
  fade out.
- App tour: the step card no longer runs off the screen in landscape or with
  large text sizes (its text scrolls instead), and VoiceOver stays inside the
  tour and reads the step number. The retention step is no longer shown with
  the Merlin server, which has no retention period to set.
- Offline, the side menu no longer shows 0 for every count and no tags: the
  last known counts and tags are stored on the device and shown until the
  server answers again, also after a cold start without a connection. A
  failed tag refresh keeps the current tags instead of clearing them.
  Logging out and "Clear cache" remove the stored state. Not built or run
  on a device yet.
- Saving an image or video to Photos (share sheet of a file, or the image menu
  in the reader) no longer crashes the app: the required photo-library
  purpose string is now in the Info.plist.
- The login page now has a "Cancel" button at the top. Before, it covered
  the whole screen and there was no way back without finishing the login.
- Logging out now also removes cached articles, images, PDFs, highlights,
  reading positions, reminders and changes not yet synced from the device,
  and empties the article list. Before, they stayed readable after logout,
  and pending changes could be sent to the next account that logged in.
- Error messages, TTS progress texts, the reminder notification and the
  "Standalone server" label were partly fixed to German or English; they
  are now localized in both languages.
- Site icons are no longer fetched from DuckDuckGo. They were downloaded
  and cached for every article but never shown, and the request told
  DuckDuckGo the domain of each saved article.
- Removed 221 unused `merlinServer.*` strings (left over from the web UI)
  from the app and the share extension.
- Tags: archiving, restoring or (un)favoriting an article inside a tag view
  no longer makes it vanish from the list (or stay when it should go); the
  list now follows the tag view and its archive toggle instead of the main
  filter underneath.
- Comments: with "Newest reply first", the thread with the newest reply
  now also comes first among several threads on the same passage (they kept
  the server order before).
- Share extension: it now declares which content it accepts (one web link
  or page, text, up to 50 photos, 20 videos, 20 files) instead of
  `TRUEPREDICATE`, which App Review rejects.
- Share extension: uploading shared photos starts sooner; the compression
  levels you didn't pick are stopped, so text recognition no longer waits
  for all three. "Preparing…" shows until the first file starts.
- Share extension: errors stay on screen until you tap (or 10 s pass)
  instead of closing after 3 s, and the sheet grows so longer messages fit.
- Share extension: a rate-limit notice no longer stays under the spinner
  when you save again; after entering credentials it says "Reading shared
  content…" instead of "Saving…"; two error messages were English-only;
  German typo "Geteilten Inhalt wird gelesen".
- Share extension: the dimmed background now reaches the top edge of the
  screen.
- Share extension: in landscape the sheet is centred (at most 540 pt wide)
  inside the safe area instead of running under the notch, and its content
  scrolls when it doesn't fit, also with the keyboard open; the focused
  field scrolls into view. The save button stays pinned below the
  scrolling content, so it is always visible.
- Share extension: the Merlin logo in the sheet's header shows again. It is
  now loaded as a plain PNG, because SwiftPM builds don't compile the asset
  catalog it was in.

### Added
- Tags: a tag can now be deleted. Long-press it in the side menu's tag list
  and choose "Delete tag"; after confirming, the tag and its sub-tags are
  removed from all articles (the articles stay). If the deleted tag was
  open, the list goes back to the normal view.
- Tags: a tag view now shows archived articles by default, like Nextcloud.
  In lists that mix active and archived articles (a tag, Favorites) archived
  ones carry an "Archived" label and are slightly faded. The eye button still
  hides them.
- App tour: the last step now lets you pick your accent color (progress bar
  and highlights) from a few suggestions or any custom color. It is the same
  setting as "Accent color" under Appearance in the reader menu and is synced
  to the server when the tour ends.
- Comments: highlighted passages and the whole article can be commented on,
  with threaded replies. The highlight toolbar has a new "Comment" button: on
  a fresh selection it opens the comment field with the quoted passage
  without marking anything; only once the comment is sent is the passage
  underlined (not colored). Tapping an underlined passage opens its comments,
  and deleting its last comment removes the underline. On an existing
  highlight the button opens its comments. Highlights with comments show a
  count badge. All comments are reachable from the side menu. Comments and
  highlights from visitors of the public share link (and from other devices)
  appear right away: the reader keeps a push connection to the server
  (Server-Sent Events) instead of polling. Your own comments can be edited,
  any comment can be deleted. Removing a highlight that has comments asks
  first; its threads are kept with the quoted text. The share link sheet has
  a switch "Visitors can highlight and comment". Requires Merlin for
  Nextcloud with comments; with merlin-server nothing changes.
- Side menu: the "Audio" category (Continue listening, Not listened,
  Favorites, Archive with counts) is now shown alongside Pages and Videos, as
  in Merlin for Nextcloud. Audio articles (server category `Audio`) no longer
  appear under Pages; "Audio" views can also be chosen as the start view.
- Author links: when the server delivers a profile link for the author
  (`authorUrl`, detected automatically or set by a content filter's
  `<metadata><author-link>` rule), the author name in the reader header is
  underlined and opens the link dialog on tap (if the name is truncated, the
  flyout with the full name carries the link). The byline at the end of the
  article links the name too. Only absolute http(s) links are used; older
  servers without the field are unaffected.
- Lead videos in text articles: when the server delivers the article's lead
  medium as a video (`div.merlin-media` with `data-media-kind="video"` and an
  https file/HLS source, e.g. the JSON-LD VideoObject on tagesschau.de), the
  reader now plays it on top of the hero image, like the web reader does.
  Previously only the hero image plus a "Zum Video" link were shown. The
  player reuses the inline-video player (hero image as poster, caption below);
  if playback fails, image and link come back.
- Inline videos: videos in the middle of an article (server `<media><inline>`,
  e.g. the ARD player on rbb24.de, delivered as `figure.merlin-inline-media`
  with a poster image and a `div.merlin-inline-media-source` marker) now play
  directly in the reader. A native WebKit player (mp4 or HLS, inline with a
  fullscreen option) replaces the poster image and the "Zum Video" link; if
  playback fails, image and link come back. The caption stays below the
  player, highlights in it keep working.
- Audio articles: instead of the hero image plus a "Zum Audio" link, the reader
  header now shows a native audio player with the hero image as cover and the
  controls as an overlay (play/pause, scrubber with elapsed/remaining time,
  back 15 s / forward 30 s, speed 0.75-2x, AirPlay, version picker when the
  server offers several). The source comes from the article's media marker
  (`div.merlin-media`) or `GET /articles/{id}/media`; the caption and tonal
  steps move below the player. Playback continues in the background with
  lock-screen / control-centre controls, a mini player in the article list
  (tap to return to the article), and remembers position and speed. Starting
  read-aloud pauses the audio and vice versa. Video articles and embeds are
  unchanged.
- PDF articles: a saved link to a PDF (server category `PDF`, or a URL ending in
  `.pdf`) opens in the reader as the document itself. The server stores only
  the URL; the app downloads the PDF from the source when the article is opened
  (plain `URLSession`, never with the Merlin login), renders it page by page
  inside the reader's scroll view (reading progress and position restore work
  as for text articles) and keeps a local copy for offline reading
  (`PDFCacheService`; pruned by the cache retention, on delete and by "Clear
  Cache"). Lists show a PDF placeholder instead of the logo. Limitations: no
  pinch zoom, text selection, highlights or read-aloud for PDFs;
  password-protected PDFs show a notice with "Open in browser". Local file URLs
  shared to the extension are ignored.
- Support box in the reader: when the source has a subscription and/or donation
  page in its content filter (`supportBox` from `GET /articles/{id}`), a note
  "Enjoying this article from …? Consider taking out a subscription or making a
  donation" links to them between two paragraphs, tinted with the accent
  colour. Hidden when a subscription login is active for that site.
- The support box shows the icon of the article's own page as its own column on
  the left (2.5 em wide, no background tile), spanning the full height of the
  box, with title and text beside it, vertically centred
  (`supportBox.iconUrl`, read by the server from the page's
  `apple-touch-icon` / `<link rel="icon">`). An icon that fails to load is
  simply left out. It is not treated as an article image: no lightbox on tap
  and no "image unavailable" placeholder.
  - Retention period (Löschfrist): Merlin for Nextcloud can now delete archived
  articles automatically after a period counted from archiving, with a
  separate period for favorites. Settings has a new "Retention Period"
  section with a slider per type, like the cache slider: 1 day up to the
  maximum set by the server admin, day by day; the right end means "as long
  as allowed" ("Maximum" with an admin limit, otherwise "Never", with the
  slider reaching 365 days). The onboarding tour has a new step
  explaining the periods that apply, and users who already finished the tour
  see a one-time notice when a period is set or shortened (shared with the
  Nextcloud web app, so it is shown only once per change). Standalone servers
  without retention support are unaffected.
- Comments: under "All comments" a sort button orders the threads by their
  newest reply, newest or oldest first, or by their order in the text. The
  choice is remembered.
- Comments: web addresses in comments are tappable links.

### Changed
- Reader: the subscription/donation box is never placed directly before or
  after a quote (block quote, pull quote, or a paragraph that is entirely a
  quotation), like on Nextcloud.
- Reader: the subscription/donation box is never placed directly after a
  heading or a fully bold paragraph (an inline sub-heading); it moves to the
  next fitting paragraph instead, like on Nextcloud.
- Side menu: Pages, Videos and Audio are no longer three stacked groups.
  A segmented control at the top (Text · Video · Audio) picks the media
  type, and only its four views (Continue, Unread/Unseen/Not listened,
  Favorites, Archive with counts) are listed below. Switching tabs does not
  change the list; tapping a view does. When the menu opens, the tab matches
  the current list. Tags, view mode, Reminders, Settings and App Tour stay
  shared below. The app tour's demo menu shows the same control.
- Reader: the placeholder for images that cannot be loaded now reads
  "Bild nicht abrufbar" / "Image unavailable" (previously the hard-coded
  German text "Webseite verhindert Bilddownload") and comes from the
  localization key `articleReader.imagePlaceholder.unavailable`.
- Comments: every author has a color (you are always orange, visitors of the
  share link pick their own). It colors the underline of commented passages,
  the count badge on them and the dot and bar next to each comment. The count
  badge is no longer white on light orange. Deleting is a trash icon at the
  top right of a comment, and the comments sheet has no "Comments on this
  passage" title any more. Needs merlin-nextcloud 1.0.16 for the colors.

### Fixed
- Highlights: a new highlight in a paragraph that already had one before it
  disappeared a moment after it was made (and on every reopen). The reader
  now redraws highlights in the order they were created, like the web
  reader, because each one's position was recorded with the older ones in
  place.
- Reader: 3sat videos play in the native player like ARD, ZDF and Arte
  (needs Merlin for Nextcloud with 3sat support).
- Reader: ARD/ZDF/Arte articles whose stream cannot be loaded (e.g. a film
  that is only available late in the evening, or one that is no longer
  online) show the title image again instead of nothing at the top.
- Quotes: a normal paragraph following a blockquote is no longer styled as the
  quote attribution; only a paragraph consisting solely of a `<cite>` is.
- Comments: the underline of commented passages was black and thin on
  iOS. A trailing `-webkit-text-decoration` shorthand reset its color and
  thickness in WebKit, so it now uses the author color.
- Comments: opening an article always asks the server for the current
  comments first, and coming back from the background reconnects the live
  channel again (it stayed closed before), so new comments show up.
- Comments: several threads on the same passage now sit together under a
  single quote instead of repeating the quote above each thread.

## [0.1.0] - 2026-08-25

Initial public snapshot of the iOS client.

### Added

- Article list with list/grid layouts, filters (unread/all/favorites/archive/videos), search and tag filtering
- Full-screen article reader with adjustable font size, theme and font, saved scroll/reading position, and configurable reading-progress bar
- Highlight system with a JavaScript bridge into the article web view and an in-reader color picker
- Offline-first article and image caching, with automatic replay of queued mutations once back online
- Text-to-speech playback via the Piper TTS pipeline, streamed from the Nextcloud backend
- Reminders for articles with local notifications and deep-link navigation into the reader
- Paywall subscription credential management for supported sites
- Nextcloud Login Flow v2 for setup, with credentials shared between the app and the Share Extension via the iOS Keychain
- Share Extension (`MerlinShare`) for saving articles from the iOS share sheet
- Spotlight-guided onboarding tour for first-time users
