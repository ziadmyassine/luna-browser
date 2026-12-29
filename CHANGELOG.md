# Changelog

What changed, newest first, under the release that shipped it. Entries not yet
in a release go under Unreleased, grouped by date.

## Unreleased

## 0.4.12 — 2026-12-29

### 2026-12-29

- **Extensions no longer ask for every site you visit**: an extension that lists all websites as optional, as Docta and Darkroom do, showed "wants more access" for sites the page itself was loading, such as addons-pa.clients6.google.com in Google Docs. Luna now asks only when the extension itself requests access, as Chrome does.

## 0.4.11 — 2026-12-24

### 2026-12-24

- **Download on "Download blocked" saves the file**: when Luna stops a download that a frame of another site started, pressing Download asked the page for the file again, and saved nothing when the page had already let go of it, as pages that make a file themselves do. Luna now holds the stopped download while the toast is up, so Download saves that same file. Nothing is written before you choose, and letting the toast go cancels it.

## 0.4.10 — 2026-12-21

### 2026-12-21

- **One Luna Control marker, and you can move it**: while an agent worked on a page, a capsule at the page's foot and the activity pill in its corner said the same thing, and both blocked clicks on the page under them. The capsule is gone: the activity pill now has Take Over and Hand Back, only the pill itself takes clicks, and you can drag it to any corner of the page. Luna remembers the corner.
- **Extensions start only in Spaces you open**: Luna used to start every extension in every Space at launch, so a password manager you use in two Spaces ran twice, even when you had not opened one of the Spaces for days. A Space's extensions now start the first time you show that Space, and keep running until you quit. Measured with copies of Bitwarden and 1Password in two Spaces, one of them shown: 596 MB of extension processes before, 298 MB after.

### 2026-12-19

- **Password managers use less memory**: Luna opened an extension's popup out of sight whenever the extension asked which of its pages were open, which Bitwarden and 1Password do as they start, and never closed it. That kept their background process running between wakes and growing each minute. The popup now opens only when you click its button. Measured with copies of Bitwarden and 1Password in two Spaces for 10 minutes: 931 MB on average before, 389 MB after.
- **Extensions keep working in open tabs after a restart**: when Luna restarted an extension's background to free memory, the extension stopped answering in tabs that were already open until they were reloaded. Luna now leaves an extension running while it is active in a tab you have loaded, and restarts it once that tab is closed or asleep.
- **Closed tabs stay closed after a relaunch**: closing the last tab in a folder, which is what happens each time an agent closes its tab in its own folder, left the tab open on disk, so it came back as a loose tab in the Space every time Luna started. It now goes to the archive like any other closed tab.

## 0.4.9 — 2026-12-19

### 2026-12-19

- **A leaking extension is restarted, for real this time**: 0.4.8's 400 MB limit on an extension's background never took effect, because Luna only looked for the extension's process in the moments its page was loaded, and WebKit unloads idle extension pages every half minute while their process keeps growing. Luna now notes the process whenever the extension talks to it, so Bitwarden's background is restarted at about 400 MB instead of passing 1 GB. The memory line in the log now lists each extension process.

## 0.4.8 — 2026-12-19

### 2026-12-19

- **Keep a tab awake**: right-click a tab and choose Keep Awake to keep it loaded for 1 hour, 4 hours or always, so it does not reload when you go back to it. The submenu says when the tab goes to sleep ("Sleeps in 12 min") and how much memory it uses. A tab you keep awake shows a cup in the sidebar, and is not archived while it is kept. Choosing it for a tab that is already asleep does not reload it: it stays awake from the next time you open it. Also in View ▸ Keep Tab Awake… and the Command Bar. When the Mac runs out of memory, Luna can still put a kept tab to sleep, and the submenu says so.
- **See a tab's memory and sleep time on hover**: rest the pointer on a tab in the sidebar for a moment and a card beside it shows the tab's site, when it goes to sleep, and how much memory it uses.

### 2026-12-18

- **A leaking extension is restarted**: an extension whose background grows past 400 MB is restarted, and when the Mac runs short of memory Luna sends idle extensions away until they are needed. Bitwarden's background grew by about 50 MB a minute until it passed 1 GB.
- **Extensions start when they are needed**: Luna used to start every extension's background at launch, in every Space, and keep it running. Extensions now start when something they listen for happens, as in Chrome, so an idle extension uses no memory.
- **No more crash when a password manager's app quits**: an extension talking to an app on this Mac (1Password, Bitwarden) could crash Luna if it sent a message just after the app had quit or been stopped. The extension now sees the connection close, as in Chrome.
- **Fewer tabs stay awake when the Mac is short of memory**: while memory is free, the tab in front and the 7 you used last stay loaded, and others sleep 30 minutes after you leave them. Once macOS reports memory pressure, only the tab in front and 2 more stay loaded, and others sleep 5 minutes after you leave them, until macOS says memory is back to normal. A sleeping tab reloads when you open it.
- **Tabs an agent opens or works in count toward the same limit**: a Luna Control agent waking or opening a tab used to add one more loaded page on top of yours. Its tabs now count like tabs you open, so the tab you used longest ago goes to sleep instead.
- **Sleeping tabs use less memory**: a sleeping tab kept part of its page's state in memory. It now keeps only its address, history and title, as after a relaunch.

### 2026-12-17

- **Split view** (§10): two tabs side by side in one window. Drag a tab from the sidebar onto the page, choose Split with Current Tab in a tab's menu, or ⌥-click a link. Each pane has its own bar with back, the address, reload, Swap and Close. The split is one row in the sidebar, and it comes back after you quit and reopen Luna.

### 2026-12-14

- **Send a link to Motrix or aria2**: turn on Settings › General › Download manager, pick Motrix or aria2, and paste the app's RPC secret (in Motrix: Settings › Advanced). Right-click a link and choose Send Link to Motrix: the app downloads it with the cookies of the Space you are in, and a toast says it was sent, or that the app isn't running. Luna only talks to the app on this Mac and sends nothing without the secret. A link that redirects is followed first, so the app gets the final address and only that site's cookies. Not offered in private windows.
- **Download a video the page is playing**: File ▸ Download Video… (also in the Command Bar) finds the streamed video on the page, lets you pick a quality such as 1080p, and saves it as one .mp4 in your Downloads folder, using the cookies of the Space the page is in. Copy-protected videos and live streams are not downloaded; a toast says which it is.
- **Download every file a page links to**: File ▸ Download Linked Files… (also in the Command Bar) lists the page's file links by type, such as "PDF (12)" or "ZIP (3)". Switch on the types you want and Luna downloads them, three at a time, into the Downloads list.
- **Retry after a crash continues the download**: a download cut off by a crash or a forced quit used to start again from nothing when you pressed Retry. It now continues from the bytes already on disk, when the server says the file has not changed.
- **Pause downloads, three at a time**: a download in the list has a Pause button, and a paused one picks up from where it stopped when you press Resume. Luna runs three downloads at once; more wait their turn and start, oldest first, as one finishes. A download from a server that can't continue where it left off says "restarts if paused" before you pause it, and runs even when three are already going. A failed download says why in a few words: "Connection lost", "Couldn't save the file", or "Server didn't send the file (403)". A link that answers with an error page no longer saves that page as the file.
- **Download progress in Finder and the Dock**: a file Luna is downloading shows a progress bar on its icon in Finder and on the Downloads stack in the Dock, and cancelling it there cancels the download in Luna.
- **Downloads survive quitting**: quitting Luna in the middle of a download used to throw away what had arrived. Luna now pauses it, and at the next launch a toast offers Resume, which continues from the bytes already on disk when the server allows it. A download cut off by a crash comes back with Retry. Until a file is whole it is written as `name.lunadownload`, so nothing half-downloaded sits under the real name. Retrying a download now uses the cookies of the Space it came from, not the Space in front.
- **Update checks say when GitHub is limiting them**: GitHub allows 60 update checks an hour from one network, and past that Settings › About said "Couldn’t reach GitHub" although GitHub was answering. It now says GitHub is limiting checks and when to try again.
- **Drag files out of Downloads**: press a finished download in the Downloads list and drag it to Finder, the Desktop, Mail or a page's upload field, as in Safari. The file is copied, so it stays in the list. A click still opens it.

## 0.4.7 — 2026-12-14

### 2026-12-14

- **Hetzner Console opens**: Hetzner's security check reloaded over and over, then blocked the session for 60 seconds. Pages in Luna read the window's size as 0 × 0, which looks like a headless bot; they now read the real window size, as in Safari.

### 2026-12-10

- **An agent's script can `await`** (Luna Control's `javascript`): code with a top-level `await`, such as waiting a moment before reading the page, failed with a syntax error. It now runs; a single expression returns its value, and a longer script returns what it `return`s.
- **An agent can type into Flutter web's text fields** (Luna Control's `type` and `key`): a field focused inside a shadow root, as Flutter web's are, read as "Nothing that takes text has focus". Luna now follows open shadow roots to the focused field.

## 0.4.6 — 2026-11-23

### 2026-11-22

- **Passkeys work** (§14.10): Apple granted Luna the passkey permission, so a Luna signed with NovApps' Developer ID can sign in with passkeys saved in iCloud Keychain, and offers them in sign-in fields. Before, Luna hid passkeys from sites because they could not work.

## 0.4.5 — 2026-11-19

### 2026-11-19

- **Extensions stop asking for sites they never named**: an extension could show "wants more access" for sites like flagsapi.com that it never listed. Luna now asks only about sites and permissions in the extension's manifest, as Chrome does, and quietly refuses the rest.

### 2026-11-16

- **Google Docs is sharp again**: documents were drawn at a quarter of their detail and looked blurry. Luna told sites it was Safari 26.0 on a Mac running a newer Safari, so Docs worked around an old Safari bug that this one doesn't have. Luna now names the Safari installed on your Mac.
- **Sign-in windows close when they are done** (§17): signing in with Google (or anyone else) in a pop-up left its tab open after you were signed in, and you stayed on it. A page that closes itself now closes its tab, and you're back on the page you signed in to.

### 2026-11-07

- **Download Image works** (§15): Download Image, Download Linked File and Download Video in a page's right-click menu did nothing — no file, no question where to save it, nothing in Downloads. They now download the image, link or video you right-clicked, the same way any other download does.

### 2026-11-02

- **A calmer, rounder Web Inspector**: Inspect Element now looks like part of Luna. The page becomes a rounded card, and the inspector sits on the same glass as the sidebar or top bar, whether it is docked below, left or right. Tabs, rows, fields and choices are rounded washes instead of boxes. Code is in SF Mono with softer colours, in light and dark. Elements has a search field across the top, and the element's path sits below the tree. The Styles panel drops the braces and icons, so each rule is easier to read. It opens with a fade once it is ready, so WebKit's old look never flashes first, and on closing it fades out while the page slides back to full size. Every feature is still there.

## 0.4.4 — 2026-11-03

### 2026-11-03

- **1Password works with Luna again**: 0.4.3 had no Developer ID signature, and 1Password refused it as signed in an unsupported way. 0.4.4 is signed with NovApps' Developer ID, which 1Password accepts.

## 0.4.3 — 2026-11-02

### 2026-11-02

- **Extensions can use a Space's sign-ins** (Settings → Extensions, one switch per Space, off by default): an extension that signs in with the sites' own cookies from its background worker, as Docta does with itslearning, never saw them, because a Space's extension pages run in a store of their own. With the switch on, they run in the Space's store and their requests carry its cookies, as in Chrome. The cost is that Luna then also re-registers that Space's websites' service workers at each launch. Takes effect after a relaunch.

## 0.4.2 — 2026-10-30

### 2026-10-29

- **Exporting comments keeps every earlier export, and each page has its own notes** (#263): Review ▸ Export Comments replaced the site's last export, so 11 comments on one page were deleted by an export of 3 on another while an agent still worked from them. Each export now gets a folder of its own under the site's, named after the page and the time, as in `Comments/localhost-3002/workbench-items-5-2026-10-29-141200/`, and nothing is ever overwritten. Comments are kept per page, so two pages of one site can be commented on at once in two tabs, each exported on its own and both still there after a relaunch. The copied prompt and Reveal point at that export's folder. Notes waiting from before are moved to the page they were made on.
- **1Password's popup stays open** (#88): the 1Password extension's popup closed as soon as it opened, and the extension never reached the 1Password app. WebKit shut the whole extension down each time 1Password asked for a Web Lock, and the extension then started over, about twice a second. Luna now handles those locks for the extension, so it keeps running.

## 0.4.1 — 2026-10-29

### 2026-10-29

- **A site's new favicon shows up** (#243): Luna kept the first icon it saw for a site forever, so one a site changed never appeared. As in Chrome, a page that points at a different icon now gets it on that visit, and an icon at the same address is fetched again once it is a week old. If the site has no icon to give at that moment, the old one stays.
- **A page Luna Control is working in no longer stays on screen** (#244): when the page an agent was reading or typing into stopped answering, Luna kept it in a window of its own for as long as the page did not answer, and that window could end up drawn over everything else, whichever tab you were on. Luna now takes the tab back after 10 seconds without input.

## 0.4.0 — 2026-10-29

### 2026-10-29

- **Comment mode and Hide Something… work on strict sites** (#255): on sites whose security policy forbids page styles, such as docta.dk, the outline, the drag rectangle and the crosshair never appeared, the label sat unstyled in the page's top-left corner, and hidden parts of the page showed anyway. Luna's own styles now reach these pages too.
- **Reload on an error page tries the page again** (#253): when a page failed to load, the address bar showed Luna's error page instead of the address, and Reload (⌘R) only reloaded the error page. The bar now shows the address that failed, Reload and Try Again load it again, and the attempt takes the error page's place in Back and Forward rather than stacking behind it.
- **Close Other Tabs and Close Tabs Below** (#254): right-click a tab in the sidebar to close the rest of today's tabs, or the ones under it. With several tabs selected (⌘-click or ⇧-click), they close around the selection. Favorites and tabs in saved folders stay, as with Close All Tabs, and the tab you right-clicked is the one left on screen. Edit ▸ Undo brings them all back at once, and ⇧⌘T reopens them one by one.
- **A mouse's back and forward buttons work on the page** (#252): the thumb buttons on a mouse such as the MX Master go back and forward in the tab's history, on release, as in Chrome and Firefox. With nothing to go back or forward to, they do nothing.

## 0.3.0 — 2026-10-27

### 2026-10-23

- **Comment mode keeps what you picked marked while you write** (⇧⌘M): the element or area stays outlined with a black and white dashed line while its note is open, stays on it as the page scrolls, and goes when the note closes. It is drawn after the pictures are taken, so it is never in them.
- **Drag to comment on an area** (Review ▸ Comment on Page, ⇧⌘M): press and drag a rectangle, as for a screenshot, and the comment keeps a picture of exactly that area, the element that holds it, and up to 20 of the elements inside it with their text and markup. A click still picks one element. Escape or a scroll while dragging drops the rectangle and leaves comment mode on, and a toast says when an area can't be captured.
- **Hide Something…'s outline shows on any page** (⇧⌘H): it was drawn in Luna's own ink, so in dark mode it was white on a white page. It is now black with a white edge, which reads on light, dark and busy pages alike, and so does its label.
- **Comment on a page for an agent** (Review ▸ Comment on Page, ⇧⌘M): point at an element, ↑ and ↓ to pick its parent or go back, click or press Return, and write a note beside it; a toast says when an element can't be captured. Each comment keeps a picture of the element, its text and markup, the elements around it, and the page's width, scroll and light or dark mode; secret fields are masked and the viewport picture is taken only on pages on this Mac. Review ▸ Export Comments writes one folder per site under Luna's Application Support folder and copies one line to the clipboard that tells an agent to read the front page's site's comments. A toast says the prompt was copied, names any other site written, and Reveal shows the files in Finder. The comments are kept on disk until exported, Edit ▸ Undo brings back an export, and both commands are off in private windows.
- **Report a bug or suggest an idea from Luna** (#237): Help ▸ Report a Bug opens GitHub's bug form in a tab, already filled in with Luna's version and the commit it was built from, macOS's version, the page you were on and what you did before (the last ten commands, the site's switches, the extensions on in the Space, the parts of the page you hid). Its submenu puts a picture on the clipboard to paste into the form: Whole Window (⇧⌘I), Page Only, Pick an Area… or No Screenshot. Password, card and one-time-code fields show as dots in all three. Whole Window and Pick an Area… need Screen Recording; Page Only does not. Help ▸ Suggest an Idea… opens the feature form. Both are dimmed in a private window, and nothing reaches GitHub until you post it.
- **The Command Bar can be read over a white page in a dark window** (§9.1): its glass went light over a white site while its text stayed white, so the address and the results were white on white. The bar now takes light or dark from the page under it when it opens, as the find field and the page bar already do.
- **A pasted image lands in a GitHub issue** (§4.1): pages took the system's "Use smart quotes and dashes", so text a page inserted had its `--` turned into `—`. GitHub marks an upload with `<!-- Uploading "image.png"... -->` and swaps that exact text for the image link, and with the dash changed the field said Uploading for good. Smart quotes, smart dashes and text replacement are now off in pages by default, and Edit ▸ Substitutions turns each back on, as in Safari.

### 2026-10-17

- **A paused fullscreen video no longer turns black** (§3.6): WebKit builds its fullscreen window at no size and grows it to the screen, and the page, which Luna sizes by layout rules, stayed at no size inside it. A playing video is drawn on a layer of its own, so the black only showed once it was paused. The page is now sized by the fullscreen window while it is there, and by Luna's layout again when it comes back.

## 0.2.1 — 2026-10-15

### 2026-10-12

- **Pages an agent opens finish drawing before it reads them** (Luna Control's `page_text`, `read_page`): a tab an agent opened was never on screen, so its page counted itself hidden and stopped its animation frames, and sites built on React or Next.js that reveal streamed content on a frame read back an empty page. Luna now lets a page in the agent's own folder draw for a moment before each page tool, out of sight and without taking focus, and the page sees itself as visible. If a page still cannot draw, the answer says so. The user's own background tabs are left as they were.

## 0.2.0 — 2026-10-11

### 2026-10-11

- **A fullscreen video no longer turns black when the sidebar is toggled** (§3.6): WebKit moves a fullscreen page into a window of its own, and hiding or showing the sidebar meanwhile (⌘S, including while switching Spaces) tried to hold the page in Luna's window, which left it with no height there — the sound played on over black. The sidebar and the agent panel now leave a fullscreen page alone, and it follows the window again once it is back.
- **One blocked pop-up is counted once on a busy Mac** (§17): when Luna was slow to answer, a pop-up refused on a click could be reported twice, so the notice read "2 pop-ups blocked" and the site menu listed it twice. Luna now matches the page's own report to the refusal it repeats, however late it arrives.
- **A PDF an agent reads no longer gets another site's logins** (Luna Control's `pdf_text`): the cookies sent with the fetch were picked by the end of the address, so a PDF at `badexample.com` carried the user's `example.com` cookies, and a cookie meant for one page, one path or HTTPS only went along too. Luna now picks them the way the browser does: the site and its subdomains only where the cookie allows them, under the cookie's path, secure cookies over HTTPS only.
- **An agent reading a PDF behind a sign-in gets in** (Luna Control's `pdf_text`): the PDF was fetched with the cookies of whatever page was on screen — or of WebKit's default jar, which no Space uses, when that tab was asleep — rather than those of the agent's tab's Space, and a Space no page had loaded in since launch read back no cookies at all. It now sends the tab's Space's cookies, read from disk if need be.
- **No dark band down a light page while the sidebar slides** (§4.1): hiding the sidebar widens the page at once, and for the few frames before WebKit painted the new width, the unpainted strip on the page's trailing edge showed the web view's own fill — near-black under dark chrome, whatever the page's colour. That strip now wears the page's colour.
- **Settings › Privacy & Passwords says Luna does not check sites for malware or phishing** (§17.7): a paragraph under the Blocking card says there is no Safe Browsing list and no warning about a dangerous site, and that macOS's XProtect and Gatekeeper still apply. Searching Settings for malware, phishing or Safe Browsing finds it.
- **Custom Colour… is in the Space dot's right-click menu too** (§8.2a): under No Colour, it opens the same colour panel as the colour grids and recolours that Space, and it carries the checkmark while the Space wears a colour of your own.
- **Imported bookmarks keep their folders on the way back out** (§23.2): an import still puts a browser's bookmarks in one sidebar folder, but Luna now remembers which folder each page sat in, and a bookmarks HTML export writes that tree back, nested folders, bookmarks bar and a page filed in two folders included. Importing again adds nothing.
- **Import and export bookmarks from the File menu** (§11.4): Import Bookmarks… reads the bookmarks HTML file any browser exports into a Space named after the file, and importing it again adds only what is new; Export Bookmarks… saves every Space, each as a folder, in the same format for another browser. Both are in the Command Bar and can be given a key in Settings ▸ Shortcuts.
- **Settings › About lists what Luna is built with** (§24.7): an Acknowledgements row opens the third-party notices — GRDB, swift-markdown, cmark-gfm and the extension shim adapted from Search — with their licences, from a copy inside the app. `docs/SYNC.md` now says exactly what iCloud sync carries and what never leaves the Mac (§31.5), and `docs/PRIVACY.md` that Luna does not check addresses against a malware or phishing list.
- **A Space can wear a colour of your own** (§8.2a): the last swatch in every colour grid — Settings ▸ Spaces, the Space pop-out and the new-Space form — is Custom Colour…, which opens the colour panel. The colour you pick is the gradient's first stop; the second sits a little further round the colour wheel at the same lightness, the way the twelve curated pairs are built, so text on it stays readable. It shows on the badge, the dots and the sidebar's wash like any other colour, and it is saved and synced with the Space.

### 2026-10-10

- **Opening Astro in a window with no tab open no longer crashes Luna**: the window kept the closed page's layout rules, and moving the panel or the sidebar put them back on a page that was gone. ⌘E is Show Agent in the shortcuts list now too; Use Selection for Find keeps its menu item without a key.
- **Astro is in early development**: it works, but it is young and needs a lot of continued work — expect rough edges in how it plans, shows its work and recovers from a failed step. The README and `docs/LUNA-CONTROL.md` say so.
- **A Luna Control session's first call is named after it too**: a call can reach Luna a moment before its session has written it down, so Luna waits up to 1.5 s for it rather than naming the first tab's folder "Luna Control".
- **Luna Control is called after the session at work**: the Claude app's agent mode connects once for every conversation and says nothing about which one is calling, so its folder, capsule, pointer, requests and activity all read "Luna Control". Luna now finds the conversation by the call itself — the conversation whose transcript has just written that very call, the same tool with the same arguments — and uses its title ("Main 2"); the folder follows a rename.
- **Astro's field grows smoothly**: it grows over the foot of the conversation instead of pushing it up, so each new line moves one thing rather than re-laying out the whole conversation with its blurred edges; a conversation read to its end scrolls up in the same movement, and the growth is quicker, keeping up with fast typing.
- **Claude's agent mode shows as Luna Control, with Astro**: the Claude app connects in its local agent mode under the name `local-agent-mode-luna`, which Luna showed as "Local Agent Mode Luna". Its folder, capsule and activity are now "Luna Control", with Astro as the icon.
- **Open tabs take up new block lists straight away** (§17.1): a tab only picked up the lists when it was opened or went to a new page, so a site that updates itself in place — a streaming site's search — kept running on lists an update had replaced, and tabs restored at launch could start on old ones. Every open tab now changes to the new lists the moment they are ready.
- **Pages no longer lag under Block ads** (§17.2): every image and script a page loaded was checked against all 45,000 of the lists' element-hiding rules, about 1.2 ms each, so a page sending tracking pixels as you typed fell behind your keys — 1,500 of them took 1.8 s. Those rules are now checked only when a page itself loads, which hides the same things; the same 1,500 take 0.37 s. The lists recompile half a minute after the next launch — a change to how Luna converts the lists now applies then, instead of waiting for the next day's update.
- **Links in Astro's replies look like links**: in Astro's lavender, a weight up from the words round them; under the pointer a rounded lavender glow fades in behind them and the pointer becomes a hand; a click opens the page in a new Luna tab instead of the system's browser. The same in tables and quotes.
- **Astro shows on the tab it works in, not on its folder's line**: the folder keeps its lavender outline, and a raised hand when Astro needs you.
- **Tabs without a favicon wear their kind** (§3.4a): a Markdown document, an HTML file, a PDF, a text file, an image, a video or a sound file has its own icon, and a page from a server on this Mac (localhost, 127.0.0.1, .test, .local) a server's — instead of the globe for all of them.
- **The globe stands level with its tab's name** (§3.4): every symbol was lifted by the amount measured for the plus sign, whose drawing sits low in its box; the globe's is centred, so it stood half a point high. Each symbol is now lifted by where its own drawing sits.
- **Astro's field grows as you write**: it takes another line each time the words wrap, sliding up smoothly with the conversation giving way above it, up to six lines; past that it scrolls, its top and bottom edges fading. Shift-Return or Option-Return starts a new line; Return still sends.
- **New Task is off the ⋯ pop-out**: it has its own button beside ⋯.
- **Astro's New Task button is always there**, and History and ⋯ work on an empty panel: the empty panel's view lay over the three buttons at the top and took their clicks, and New Task hid itself until a task was on show.
- **The page stays still while Astro's panel slides** (§3.2b): the page slid sideways with the panel and jumped back when it stopped, and the page bar's pill and extensions jumped to their new places on the first frame. The page now keeps its left edge, and the bar's controls slide with the page's edge — when the sidebar comes and goes too.

### 2026-10-08

- **Copy a folder's links, and paste links to open them** (§3.4b): right-click a folder › Copy Links puts every page in it on the clipboard, one per line, the way Dia and Arc copy theirs; hold ⌥ for Copy Links as Markdown, one `[title](link)` per line. Press ⌘V in the sidebar, or choose a folder's Paste Links, and each link opens as a tab in the order it was copied; more than 15 asks first. Text with links in it can now be dragged onto the sidebar or into a folder too.
- **Block annoyances leaves cookie pop-ups alone** (§17.2): the list's cookie-consent rules are no longer applied, so a site's cookie banner shows and you answer it yourself. Sites that wait for that answer now work — Planday's sign-in kept its fields switched off behind a banner Luna had hidden. The fix that cleared the cover a hidden pop-up left behind is gone with it.

### 2026-10-06

- **A New Task button in Astro's panel**: beside ⋯ at the top, it clears the panel for the next task and puts the cursor in the field. A task still running carries on and is in History.
- **Astro is livelier while it waits for your first task**: it floats higher with its shadow shrinking under it, looks down at the field and around, says hello with a tilt, flashing ears and a glint, and blinks twice now and then. Its page in Settings does the same.
- **Astro stands above its task pill again**: back on the top row between History and ⋯, with the task's name and what it is doing in the pill under it.
- **Astro shows what it is doing at the foot of the conversation**: a small live Astro beside the words, in the mood for each part of the work — thinking, working in Luna, writing, or waiting for you — instead of a still icon by "Thinking" alone.
- **Astro's replies are easier to read**: more room between lines, paragraphs and list items, a clear gap before each new message of yours, bolder headings, and quotes set beside a lavender rule.
- **Astro's light stays off a docked Web Inspector**: docked beside the panel or along the bottom, the inspector is clear, and the panel's light showed through its corners as blocks of lavender and stopped at its edge in a straight line. It now fades out before the inspector.

### 2026-10-05

- **Downloads a page's own viewer starts now save** (§15.4): a PDF viewer in a frame of the page's own site — a public portal's document viewer — that downloads once the document's data is ready did nothing, because by then WebKit no longer counted the click and Luna stopped downloads from frames without one. A frame of the page's own site may download now. One from another site with no click is still stopped, but says so: a "Download blocked" toast with Download, and a warning in the page's console.
- **Astro can see more of what you are working on** (Luna Control): `folders_list` shows your sidebar folders and their tabs, and `tabs_list` now names the folder each tab is in; `history_search` lets Astro (and only Astro) look through the pages you have visited; `pdf_text` reads a PDF's text, signed in as you, or one in Downloads; and `add_to_calendar` opens an event in Calendar for you to confirm.
- **Sidebar icons sit level with their names** (§3.4): favicons and emoji were centred on the row rather than on the letters beside them and stood about a point low; symbols, a point and a half.
- **Astro's conversation fades out at its edges**: where it scrolls under the task pill and the field, the words blur more and more and fade away instead of being cut off by a hard line.
- **Astro writes up what it finds** (Luna Control): the new `show_document` lets an agent save its findings as a Markdown document and open it in a tab of its folder, in Luna's reader with its type, size and width options; Astro uses it for comparisons, itineraries and anything longer than a few lines.
- **Tables in Astro's replies are tables**: a Markdown table in the panel is a grid on glass with a header row and lines between rows, instead of every cell on a line of its own; code is a box of its own.
- **Luna Control's questions look like Luna's toasts**: a request or a question from an agent is the toast's glass pill under the bar, with its answers as words on it — on one line when it fits, wrapping into the same glass when it does not.
- **Astro's pop-outs stay in its panel**: History's pop-out hangs from its button and ⋯'s ends at its own, so both stay inside the panel.
- **Astro in the sidebar is alive**: it floats, blinks and glances on its folder and on the tab it is working in, and moves from tab to tab as it works; its folder's outline is lighter and only the folder takes an icon — tabs keep their sites' icons. Its panel's light reaches into the page's corners.
- **The agent button lets go of its hover** (§3.2b): it kept its highlight after the panel opened or closed and the button slid out from under the pointer.
- **Astro's folders look like plans** (Luna Control): a task's folder is named after it from the start, with an icon that fits it (✈️ for a trip), a lavender outline that glows and a light that runs round it while Astro works, and Astro or a raised hand at the end of each row. Astro names its tabs for what they are for — "Flights", "Hotels", "Things to do". Any app on Luna Control can do the same: `name_task` takes an icon, and the new `label_tab` names a tab.
- **Astro's panel glows** (Luna Control): lavender light under its header and ice under its field, moving while it works; your messages in a lavender-to-ice bubble; a ring of light that runs round the field while Astro works; its replies set with real headings, lists and code; its steps gathered in one card, each with a spinner, then a tick; and a shimmering "Thinking…" while it works out what to do.
- **Astro has more moods**: it breathes and looks about while it waits, tilts its head with a thought bubble while it thinks, bobs with a light sweeping its visor while it works, rocks and flashes its ears when it needs you, and hops with sparkles when it is done. It is in full colour everywhere now, so it no longer shows as a black shape beside the extensions button.
- **Astro's History and ⋯ are pop-outs**: glass pop-outs on their buttons, like Luna's other ones, with the model switch, Stop, Show Its Folder, Astro Settings and Hide Astro.
- **Search comes first in ⌘T** (§9.1): the search row is always first, even above a quick answer; Ask Astro comes second when what you typed reads as a request.
- **Hand Back is Take Over again after you give control back** (Luna Control): the capsule's button kept "⌘↩" on the end after handing back.
- **Sign the agent in from Luna, on your own plan** (Luna Control): the agent panel and the new Astro page in Settings have **Sign In with Claude** and **Sign In with ChatGPT**, which open the sign-in page in your browser — no Terminal. The agent then runs on your Claude or ChatGPT plan and its limits, through Claude Code or Codex. Choose which one in Settings → Astro or the panel's ⋯ menu; a task keeps the model it started on. A sign-in that runs out brings the sign-in button back.
- **Astro** (Luna Control): the agent's mascot is now Astro, a small moon-white helmet with a glass visor and lights on its ears, in the panel, on its buttons, on agent folders and as the agent's pointer. Settings has a page for it, with your accounts, the model it runs on, its shortcut and Luna Control.
- **The agent's button sits by the extensions button** (§3.2b): on the page bar it is at the end of the extensions cylinder instead of inside the address pill; in the sidebar's pill it stands right beside the extensions button.
- **The agent panel slides like the sidebar**: it comes and goes in the sidebar's own 0.2 s slide, at full strength rather than fading through, and the first show slides in from the edge too. Its buttons now sit on the same line as the browser's own.
- **Luna has an agent** (Luna Control): press ⌘E, or the rover's face in the search bar or the top bar, and a panel opens beside the page. Give it a task — "find the best direct flight to Lisbon on my dates" — and it works in tabs of its own, in a sidebar folder named after the task, while the panel shows what it says and each step it takes; write more while it works, or press Stop. ⌘T offers **Ask your agent** first when what you type reads as a request. Its mascot is a little moon rover that thinks, rolls, smiles and droops along with it. It runs on Claude Code, so it needs Claude Code installed and Luna Control on; the panel says so if either is missing. ⌘E used to be Use Selection for Find, which keeps its menu item; the shortcut can be changed in Settings → Shortcuts.
- **Agents show where they are and when they need you** (Luna Control): an agent's folder and the tab it is working in wear the rover while it works and a raised hand while it waits on you; an agent can ask a quick question with answer buttons ("Claude needs you — Which nights in May?"); its pointer on the page is the rover, which presses in when it clicks; and taking over reads "You're driving", with Hand Back (⌘↩) to let it carry on.
- **Reload brings back a page that went blank** (§4): a tab that went blank after a reload in the middle of a sign-in (it happened on Dinero) now loads the page it was showing when you reload it again, instead of reloading the blank page until the tab is closed.
- **Closing a tab into a closed folder shows where you landed** (§3.4b): when closing a tab moves you to a tab inside a closed folder, or a link opens one there, that tab now shows under the folder, as it does when you go to it yourself.
- **The password list lands under the field at once** (§14.3): on sign-ins that slide their next step in, like Microsoft's, the list now waits for the field to stop moving instead of appearing beside it and jumping across.
- **A finger on Touch ID signs you in** (§14.3): filling from the password list with Touch ID also presses the page's own button — Next on the name step, Sign in on the password step.
- **Choose several tabs at once** (§3.4): ⌘-click tabs to add them to the selection, or ⇧-click to take the whole run from the tab you are on. Drag any of them and they all move together — into a folder, the folder tier at the top, the pinned tiles or another Space — with their number on the tab in your hand. Right-click any of them to add them all to a folder, make a new folder with all of them, pin them or close them; Delete closes them and Escape lets them go. One ⌘Z puts them all back.
- **A folder you drag takes its tabs with it** (§3.4b): an open folder folds while it is in the air, so it can no longer be dropped among its own tabs, and opens again where you put it.
- **A hidden cookie pop-up no longer locks the page** (§17.2): when the annoyance list hides a cookie pop-up and the page stays greyed out and frozen behind it — borger.dk did — Luna clears the empty cover and turns scrolling back on, so the page works. A dialog with anything in it, like a sign-in box, is left alone.
- **The blocking lists' own site fixes now apply** (§17.2): hundreds of "don't hide this on that site" lines in the lists were being dropped; they now keep a hide off the site that asked for it, while it still works everywhere else.
- **Luna Control's JavaScript tool works on strict pages**: on a page whose security rules forbid running text as code, like borger.dk, the code now runs in Luna's own isolated world instead of failing, and the answer says that the page's own variables are not visible there.

### 2026-10-04

- **History's first day sits closer to the header** (§11.3): "Today" now starts 8 pt under the History title and search field, the same gap Downloads leaves, instead of 16; the first page is 26 pt under the header instead of 34.
- **Suggest strong passwords is off until you turn it on** (§14.5): a signup form no longer offers a generated password unless you switch it on in Settings › Passwords. If you had already set it either way, your choice is kept.
- **Luna can ask where to save each download** (§3.5): turn on "Ask where to save each download" in Settings › General › Downloads and every download opens a save panel on its window, with the file's name filled in, starting in your downloads folder or wherever you saved last. Cancel stops the download and leaves nothing behind. Off, which is the default, downloads go straight to your folder as before.
- **Import and export passwords** (§14): Settings › Passwords can add passwords from a CSV file exported by Chrome, Arc, Dia, the Passwords app, 1Password or Bitwarden, and save Luna’s own passwords to a CSV file after Touch ID. A password Luna already has for the same site and account is replaced by the imported one.
- **The page bar wears the painting's sky** (§3.2b): over an error page, the bar across the top is the colour of the painting's sky, pale by day and deep blue by night, instead of plain white or grey.
- **Error pages are moon paintings** (§4.5): each of the six (offline, can't find the site, not private, blocked, not secure, didn't load) is a painted moonscape with its own little scene, by day in light mode and by night in dark, with a big headline set in the sky and one answer under it instead of a box with buttons. Increase Contrast keeps the plain card.
- **An extension's page can send you to its website** (§16): 1Password's Sign in button on its welcome page did nothing; a tab now swaps to the right kind of page view when it crosses between an extension's pages and the web, either way.
- **A tab opened behind says so** (§6.5): ⌘-click a link, or Open Link in New Tab, and a toast says "Opened in a new tab" with the site and Show, which takes you to it.
- **A page finishing its load no longer takes the keyboard from ⌘T's bar** (§9.1): a page that focuses its own search box or sign-in field cannot pull the keyboard out of the Command Bar, Find or a rename; it gets it when you click into it or press Tab.
- **The Web Inspector looks like part of Luna** (§3.9): docked in the card, it is the window's own glass carried on under the page, in light and dark, with pill tabs, round search fields and soft lines instead of WebKit's grey panels and borders.
- **A folder picks an emoji from its name** (§3.4b): name a folder "Running shoes" and it gets 👟, "Gaming" 🎮, "Skole" 🏫. It reads English and Danish words, and any emoji you type in the name. An icon you chose yourself is never replaced. A folder's emoji is drawn a favicon's size, level with its name.
- **Folders sit as close together as tabs** (§3.4b): a closed folder's row is now a tab's height, so a run of folders in Pinned is spaced like the tabs below it.
- **A folder's name and the tab highlight move with the rows** (§3.4b): the name holds still while a folder opens and closes, the highlight on the tab you are on slides with its row instead of trailing it, and the arrow after the name steps aside while you rename the folder instead of sitting under the new name.
- **Choose where Dia's things go before importing** (§23.2): after you tick Dia on first run, a step lists what Dia has — Favorites, bookmarks bar, bookmark folders, history — with how many of each, and you pick Favorites, Pinned folders or Skip for each. Bookmark folders no longer turn into pinned folders unless you leave them set to that, and nested folders keep both names, as "Work / Archive". Dia 1.51 keeps its own pinned tabs and pinned folders in an encrypted database, so Luna cannot bring those across.
- **First run comes before the browser** (§30.17): a fresh install opens on the welcome window alone, and the browser window opens when you finish or close it, already in the theme you chose and with what you imported; a link that launched Luna opens then.
- **The welcome window is readable in Light mode** (§30.17): choosing Light (or Auto on a light Mac) turned the text and Back button dark on a dark left pane; the pane now turns light with them, as you choose.

### 2026-10-03

- **The password list looks like Safari's, and Touch ID fills from it** (§14.3): the first account is chosen in your accent colour with a bold red fingerprint, and a finger on Touch ID fills it with no extra dialog — the fingerprint turns into a green tick, or shakes for a finger it does not know; sites show their own icon or a coloured key. The list now hangs just under the field instead of over it, also on zoomed pages, and its top corners are no longer cut off. It grows out of the field with a short spring and fade instead of flashing in.
- **Saved passwords appear under the sign-in box, as in Safari** (§14.3): also on the name-only first step of Microsoft, Google and Apple sign-ins, and when the page puts the cursor there itself; ↓ and ↑ choose an account, Return fills it, Escape puts the list away. The account you chose on the first step comes first on the password step.
- **Luna asks to save a password only once the sign-in worked** (§14.4): a password the site refused is no longer offered, and a password typed on its own page is saved under the name from the step before, including Microsoft's.
- **Saving a password is a toast** (§14.4): "Save password?" drops from under the bar with your account and the site, and Save or Never; letting it go is Not Now. It replaces the three-button panel in the window's corner.

### 2026-10-01

- **Typing the start of a site you visit takes you there** (§9.3): the Command Bar puts that site on the top row and fills in its address, so Return opens it; "Search … for …" is right under it, and text that starts no site you visit still searches first. Measured on a real history: the right site first for 27 of 30 sites after two letters, up from 15.
- **A page that went blank while the Mac slept is reloaded** (§19.3): Luna checks the tabs in front when it becomes active or the Mac wakes, reloads a page whose process died, and says "Page reloaded".
- **Each window keeps its place per screen setup** (§22.6): Luna remembers where each of its windows was for each arrangement of displays, and never opens a window off screen after a display is unplugged.
- **Tab commands in the menus** (§20.2): Rename Tab, Mute Site (⌃M), Move to Folder, New Folder (⌥⌘N) and Site Settings can be found in the menus and the Command Bar and given shortcuts in Settings.
- **Onboarding asks for a theme and offers to be your default browser** (§23.3): first run lets you choose Light, Dark or Auto, asks macOS to make Luna your default browser when you finish, and can be opened again from Help ▸ Welcome to Luna.
- **Pull a tab out into its own window** (§6.6): drag a tab well clear of the sidebar or the top bar and it opens in a new window without reloading, or drop it into another app to hand over its link; a dashed box shows where a dragged file or link will open.
- **An unread dot on tabs that changed while you were away** (§7.3): a link you opened in the background shows a dot once it has loaded, and so does a tab whose title gains a count (Gmail's "(3) Inbox"); the dot goes when you open the tab.
- **Each site keeps its zoom** (§18.2): Luna opens a site's pages at the zoom you last chose there, on every Mac you sync; Actual Size forgets it.
- **A site can have its own browser identity** (§4.6): the site settings pop-out can make one site see Luna as Safari or Chrome.
- **A website asks before it reads what you copied** (§18.8): a toast asks, like the camera, and the answer is kept for that site in each Space.
- **How much was blocked on the page** (§17.4): the site settings pop-out says how many ads and trackers were blocked, and from which sites.
- **One "Clear Website Data"** (§17.5): replaces Clear Cache and Clear Cookies in the site pop-out and removes everything the site stored in this Space.
- **Saved web links open in Luna** (§22.2): .webloc, .inetloc and .url files open from Finder, a drop on the window or Open File, and macOS files Luna under Productivity.
- **Services ▸ Open in Luna and Search with Luna** (§22.4): select a link or some text in any app to open it in a new tab.
- **Help ▸ Luna Help opens Luna's FAQ in a tab** (§22.5) instead of saying help isn't available.
- **VoiceOver reads the window in order** (§21.1): sidebar or top bar, then the page bar, then the page, with named groups for Favorites, tabs and the controls around them.
- **History by day, and deleting from it** (§11.3): ⌘Y groups pages by day; ⌘-click or ⇧-click several and delete them, clear the last hour, today or everything, or forget a site including its cookies and website data.
- **Sums and conversions in the Command Bar** (§9.2): "5*12" or "5 km in miles" shows the answer on the top row and Return copies it; "clear cookies" clears the current site's cookies.
- **A keystroke reaches the Command Bar's rows faster** (§9.7): the result rows are refilled in place rather than rebuilt, about 6 ms off the slowest keystrokes.
- **Print with ⌘P, and PDFs you can download** (§15.5): File ▸ Print works on every page; a PDF in a tab offers Download PDF and Print in the site pop-out, and a big or slow PDF shows a toast with Download.
- **Mute all tabs, and Picture in Picture for embedded videos** (§18.4a): View ▸ Mute All Tabs; PiP reaches videos in embedded players and its "back to tab" goes to the right tab; the play/pause keys keep reaching music paused in a background tab.
- **Every http link is tried over https first** (§17.6): as Chrome does, and quietly — if the site's https fails or has not answered in 3 seconds, the http address loads instead, and that site is not tried over https again until Luna restarts. A site that answers only on https (mitsdu.dk) used to hang until the connection timed out. HTTPS-Only Mode still shows a warning page instead of falling back.
- **Folders sit evenly in the sidebar** (§3.4b): a folder's row is 4 pt taller, so its icon has a little more room than a tab's favicon, and an open folder's plate keeps as much room over the folder as under its last tab, and as much beside its tabs as under them; an open folder's name sits close over its first tab and stays put when the folder folds, and the plate's corners nest round the tabs inside. The foot was twice the head.
- **Find on a page with ⌘F** (§18.1): a glass field in the page's top-right corner, with the count ("3 of 12"), Return and Shift-Return or ⌘G and ⇧⌘G to step, ⌘E to find the selection, and Escape to close. In Settings, ⌘F still searches the settings.
- **A Space's site answers are its own** (§5.9): Allow or Don't Allow for the camera, microphone, location, local network and pop-ups now counts only in the Space where you gave it, so a work account's camera does not carry over to a personal one. Answers given before are copied into every Space. Zoom, the ad blocker's exceptions and "never save passwords here" stay the same in every Space. A private window asks again.
- **A new extension runs in every Space** (§16.6) and can be switched off in any of them in Settings. A Space made later copies the others: an extension switched off everywhere stays off there too.
- **An extension card's warning keeps its words** (SETTINGS-SPEC §3.8): beside a card without a warning, the red line shrank to its triangle alone.
- **A new Luna starts with no colour** (§5.11): the first Space is named Personal in No Colour, and its dot wears no ring while it is the only Space.
- **Spaces no longer have a picture** (§5): the Picture row in Settings ▸ Spaces is gone.
- **Pages open sooner from the command bar** (§19): while the bar completes the address of a site you have been to, that page loads out of sight, and Return opens it already loaded (measured: BBC 513 → 5 ms, Apple 568 → 6 ms, GitHub 349 → 5 ms from Return to loaded). A guess you do not choose is dropped when the bar closes. Luna also keeps one web view ready for the next new tab, so a page it did not guess starts 20–35 ms sooner.
- **Fewer tabs reload when you go back to them** (§19.2): eight tabs stay awake instead of four, a tab you left sleeps after 30 minutes instead of 5, counted from when you left it rather than when you opened it, and a first memory warning keeps your three most recent tabs instead of only the one in front.
- **Websites can ask for the camera, microphone and location** (§17.8): a toast asks "Use the camera?" with the site's name, and Allow or Don't Allow is remembered for that site. The tab shows a camera or microphone while one is on, and clicking it turns them off. The site settings pop-out has a switch for each answer you have given. Before this, every request was refused without a word. Location needs macOS 27.
- **Only one Luna runs at a time** (§19.7): opening Luna again, or a second copy of it, brings the running one forward instead of starting a second window that could not open your data. If the data still cannot open, Luna says so in plain words instead of showing SQLite's error.
- **The Chrome Web Store's own button says "Add to Luna"** (docs/EXTENSIONS.md §4, UI-SPEC §5b): the store is shown a Chrome user agent so Google's "Add to Chrome" button stays live, and Luna relabels it and runs its own install when it is pressed. Where the button cannot be found — a Google redesign, the page not yet rendered — the toast offers Add as it did before. Either way the install prompt still asks.
- **A tab opened from a page opens right above it** (§6.5): in its folder if it has one, and to its right under the top bar. Closing it goes back to the page it came from, instead of the new tab going to the top of the list.
- **A native messaging host that answers quickly is heard** (§16): a reply that arrived before Luna was listening for it was dropped, and `sendNativeMessage` waited for good.
- **A docked inspector's top really is below the page bar now** (UI-SPEC §3.2b): WebKit reset the cover every time it docked or sized the inspector, so the fix of 2026-09-30 never held.

### 2026-09-30

- **The plan moved to GitHub issues**: every task in `TODO.md` is an issue on the [project board](https://github.com/users/ziadmyassine/projects/2), titled with its plan number, and the rest of the file became `docs/ARCHITECTURE.md`, `docs/DECISIONS.md`, `docs/RESEARCH.md` and this changelog. New: `CONTRIBUTING.md`, `SECURITY.md`, `CODE_OF_CONDUCT.md`, `docs/PRIVACY.md`, `docs/FAQ.md`, issue forms and Dependabot.
- **The app's code lives in `Luna/`**: `App`, `UI`, `Features`, `Design` and `Helpers` moved in, and the signing and CloudKit files into `Config/`. The unused formatter config is gone.
- **Add an extension from its Chrome Web Store page** (UI-SPEC §5b): a toast offers Add, which goes through the usual install prompt.
- **Extension cards drop their reach line** (SETTINGS-SPEC §3.8): only an extension that cannot work in Luna keeps a line there, in red.
- **A docked inspector starts below the page bar** (UI-SPEC §3.2b): docked beside the page, its toolbar was under the bar.
- **The Aa button only on reading pages** (UI-SPEC §3.2b): Reader and Markdown, where its settings change the page; not ordinary sites.
- **Extensions get native messaging, sign-in flows and the Chrome APIs WebKit lacks** (§16), and one Remove menu on every extension button.
- **One Escape ends hiding mode, fullscreen or not** (UI-SPEC §3.1): The picker heard Escape only while the page had focus; from the sidebar or a pop-out the press reached the window, which in fullscreen took it for the first of the two that leave. The window now ends hiding mode first.
- **Two Escapes to leave fullscreen** (UI-SPEC §3.1): One Escape nothing else took left fullscreen (`NSWindow.cancelOperation`). The first now shows a toast, "Press Esc again to exit full screen", and a second within 1.6 s leaves. Video fullscreen is unchanged.
- **Site settings keep their rows on a page that is not a site** (UI-SPEC §3.2a): On the new tab page, `about:blank` or a local file the pop-out was its heading alone, and glass that small is drawn lighter than every other pop-out (measured: full thickness from 107 pt tall). It now keeps the actions that need no site — Reader and Hide where they work, Share and Copy Link for a file, More Settings — and is at least 107 pt.
- **The bar finds a page's colour as the page finishes loading** (UI-SPEC §3.2b): The colour was sampled once at document end, before most sites paint their header, and not again until a scroll. It is asked again at `load`, 0.25, 1 and 2.5 s later, and when the document changes size.
- **Pictures beside a Markdown file load, and CI's render budget fits CI** (READING-PLAN): A Markdown page is a simulated load for its history entry, and a simulated load cannot read its folder, so `![](dot.png)` beside a README showed nothing (`MarkdownPageTests` failed on every push). Local pictures in the document's folder and below now go into the page as `data:` URLs, PNG, JPEG, GIF and WebP up to 8 MB. The 5,000-line render test's limit goes from 100 to 200 ms of CPU time: debug builds measured 70–133 ms across machines, release 35 ms.
- **The bar keeps its colour while a page cannot be hit** (UI-SPEC §3.2b): Netflix switches hit testing off while it scrolls, so the sample found only `<html>` and the bar went grey for most of every scroll. A body missing from the hit test now means "cannot see": the bar keeps its last colour and the page is asked again every 250 ms until it can be hit.
- **The bar hears the page on the tab Luna opens on** (UI-SPEC §3.2b): At launch the selected tab's page is made after the bar looks for it, with no change in the session to make it look again, so the bar wore the document's colour (Netflix's grey) until the selection moved. It now hooks up on the tab's first state as well, and follows the tab's controller rather than only its id.
- **The bar reads shading over the page** (UI-SPEC §3.2b): See-through layers and top-to-bottom gradients are mixed over the colour behind them instead of skipped, so Netflix's bar is black like its menu (`5,5,5`, not the body's `20,20,20`). Nothing behind a JPEG or a video is mixed in. Checked against the screen on ten sites in a real `WKWebView`: getroosta.app is now right over its white horizon where it had said dark.
- **A folder goes with its last tab** (UI-SPEC §3.4b): Closed, dragged out, pinned or moved to another Space, the last tab takes its folder with it, agents' folders included; a saved folder waits until its dimmed row is let go too. Undo and ⌘⇧T bring the folder back. Only *New Folder* makes an empty one. The pointer left on a row the folder took with it no longer crashes the sidebar when it moves on.
- **An extension's tab no longer crashes Luna** (§16): An extension asking for a tab's web view in another Space got it, and WebKit stopped the app; it is now given only the web views of its own Space.
- **Pinned tabs in Safari's Favorites** (§31.10): Off by default. Safari's own iCloud sync carries them to the iPhone; Luna has a hidden Safari make the one edit that starts an upload.
- **The page bar has one state** (UI-SPEC §3.2b): The compact state that slid in as the page scrolled is gone: it was the bar's lag. The search bar stays full size, and the line left of the extensions button is gone.

### 2026-09-28

- **`⌘W` on a fullscreen video no longer quits Luna** (§19.2): Closing a tab while its page was fullscreen (a YouTube video, say) let go of the page while WebKit was still leaving fullscreen, and WebKit stopped the app. A closed tab's page is now kept until it is out of fullscreen and WebKit has answered, then let go a second later (`FullscreenTabCloseTests`).
- **Drop files and links on the window** (§6.6): A file or web link dropped anywhere but the page (sidebar, top bar, page bar, an empty window) opens as a new tab in that window. Dropped on the page, the page takes it if it has an upload area; otherwise WebKit opens it in that tab, as Safari does. Takes what Open With takes.
- **Reader, and hide anything for good** (§18.3): ⇧⌘R shows the article alone, in Luna's colours; Force Refresh moved to ⌥⌘R. ⇧⌘H turns the pointer into a picker: click a banner, sidebar or overlay and it is gone on that site for good, before the page draws on later visits. ⌘Z brings the last one back, Esc stops. Show Reader and Hide Something… are in the site settings pop-out. There is no list of hidden things: ⌘Z brings each one back, and once the undo list is empty — after a restart, say — it brings back the latest thing hidden on the page in front, one per press. While hiding, the pointer is a crosshair everywhere on the page and a toast says ⌘Z brings each one back. Kept per site in the database; a private window keeps its own in memory. Reader, hiding and ⇧⌘P Picture in Picture each say what they did in a page toast. ⌘Z first found nothing: a browser window answers `undo:` itself with a list of its own, so each window now uses its session's list (which also brings back ⌘Z for a closed tab), and the site settings pop-out gives the keyboard back when it closes.

### 2026-09-27

- **Bundle ID is `dev.novapps.luna`** (§31.1): Was `dk.novapps.luna`. The App ID and iCloud container were registered under `dev.novapps.luna`. Nothing was released, so there is no migration code.
- **Luna opens files, names them, and keeps what they saved in Dia**: A file opened in Luna shows its name in the search bar (it was blank). Luna claims PDFs, images, text, Markdown, JSON, CSV, code, SVG, XML, web archives, and MP4/MOV/WebM/MP3/AAC/WAV/FLAC/OGG — each measured as one WebKit shows (`LocalFileTypes`); a text file WebKit has no viewer for (YAML, TOML) shows as text instead of being copied to Downloads; File ▸ Open File… (⌘O). What a file page saved with `localStorage` in Dia, Arc or Chrome is copied into Luna the first time a file page opens, once (`FileStorageSeed`, `ChromiumLocalStorage` reads Chromium's LevelDB): the Roosta deck board opened with its Dia ticks. Luna was saving file pages' storage all along; the ticks were in Dia.

### 2026-09-24

- **The Downloads list a download opens does not block the page** (§15.3): A click beside it closes it and still reaches the page, so files can be downloaded one after another. A list opened with the button still catches the click.
- **The page runs under §3.2b's bar** (§30.27): Reverses "above the page, not over it": the web view fills the pane and WebKit is told the bar's height, so opening and closing the bar no longer resizes the page.
- **Clear is the only glass material** (§30.29): Removes the Clear / Opaque setting from Appearance.
- **Windows can wear macOS's corner** (§30.30): Settings ▸ Appearance ▸ Match macOS corners: 16 pt instead of the default 25. The page's corners follow.
- **The sidebar's foot: the Space pill instead of the avatar** (§30.9, UI-SPEC §3.5): The Space's name, in its own pill, takes the Profile avatar's place at the bottom left, and the caption over the dots goes. The dots lose their glass pill.
- **A top-bar folder shuts in one movement** (UI-SPEC §4): Its plate morphs down to the name while the run slides, and the tabs fade in 0.10 s so their titles are gone before the plate passes them. It used to hold its full width until the fade was over and then snap, which read as lag.
- **`⌘W` with no tab open closes the window** (UI-SPEC §8): Close Tab was dimmed with nothing open, which swallowed the keystroke.
- **Settings › About, with updates from GitHub releases** (SETTINGS-SPEC §3.10): Icon, name and version, starting where the card starts (no inset); Check Now; install on its own (on by default); Install / Restart / Download for a newer release. Reads the repo's latest release once a day, checks the zip's SHA-256 and that it is a newer Luna, swaps it in, and Restart opens it. Only builds from the new `release.yml` workflow (run by pushing a `v…` tag) install; a Mac-built copy only links to the release. Not yet checked: the signer — that waits on Developer ID (§24.4).
- **Layout in Settings is a picture of each layout** (SETTINGS-SPEC §3.2): Two small drawn windows — tabs in a sidebar, tabs in a top bar — chosen by clicking, instead of a Sidebar · Top bar segment.
- **Double-click rename on the selected top-bar tab is instant** (UI-SPEC §4): The Command Bar the first click opened now closes at once and the name field is up on the second click. It used to wait for the bar to fold, and the page could take the keyboard back from the field.
- **Site settings stand centred on their button; icon tabs get them on right-click** (UI-SPEC §3.2a, §4): The pop-out is centred across the glyph instead of hanging from its left edge. A kept tile's right-click menu has *Site Settings…*, which selects the tab first if needed. The sliders and × on a tab now line up by their ink (they were 0.75 pt apart).
- **Every switch is the macOS Liquid Glass switch** (SETTINGS-SPEC §1.2): Settings and the site settings pop-out use `NSSwitch` (`SystemSwitch`) instead of Luna's hand-drawn 36 × 20 copy.
- **Site settings are a pop-out, and the top bar has them on the selected tab** (UI-SPEC §3.2a, §4): The site menu (`NSMenu`) is now a glass pop-out like History and Downloads, from the sidebar's pill, the page bar's and the top bar. Header says whether the connection is secure (green); Block Ads & Trackers, Automatic Picture-in-Picture and Local Network are switches; Share, Copy Link, Clear Cache, Clear Cookies and More Settings are rows. The selected top-bar tab shows the sliders glyph next to its close ×.
- **Top bar: History and Downloads open 5 pt off the capsule, as in the sidebar** (UI-SPEC §4): The gap was measured from the button, which sits 4 pt inside its capsule, so the list stood 9 pt off the glass.
- **Top bar: 50 pt tall, tabs 4 pt apart** (UI-SPEC §4): The same 7 pt above and below a tab (it was 7 and 9). Open tabs stand Dia's 4 pt apart instead of 8.
- **Top bar: a Space switch morphs instead of jumping** (UI-SPEC §4): The Space capsule changes width to the new name, and the buttons beside it and the tabs' edge move with it; the pinned-tabs plate changes width too. A click switch fades the old tabs out and the new ones in.
- **The top bar's Space name slides with a swipe** (UI-SPEC §4, §30.9): The name slides out with the tabs and in from the other side. No haptic: one was added and taken out the same day.
- **Luna opens HTML files, in the Luna that is running**: `Info.plist` claims HTML documents (as an alternate handler, not the default) and a file opened with Luna opens as a tab; before, it was dropped. A second copy of Luna started by macOS to open a file hands it to the running one and quits instead of opening a second window on the same database.
- **Every top bar tab is one width** (UI-SPEC §4): 172 pt, Dia's, measured; a longer title fades. Tabs were as wide as their titles, 120–180 pt. Folder headers still fit their names.
- **Top bar: Space swipes move the tabs; new tabs stay in view; the Command Bar stays inside the window** (UI-SPEC §4): The run of tabs slides with a Space swipe and the next Space's slides in; a new tab is followed as its title widens it; an opened Command Bar never rises past the window's top edge, from the tab or from either pill.
- **The Command Bar opens from a tab at once, and morphs** (UI-SPEC §4, §9.1): A click on the tab on screen opens it immediately instead of after the double-click wait; a second click folds it back and renames. The bar grows out of the tab's own frame and corner (width, place, height together, 0.26 s) and folds back into it; the sidebar and page-bar pills morph the same way.
- **Top bar: the page's top corners are rounded, and the bar has no glass of its own** (UI-SPEC §3.6, §4): Reverses §4's "flush full-bleed, no inset card": the page rounds its two top corners against the bar, as it does against the sidebar. The bar's own glass sheet (and the line along its bottom) is gone; it sits on the window's glass.
- **Top bar: back and forward before the tabs, the Space on the right** (UI-SPEC §4): The Space's name moves from the head of the pinned plate to its own capsule after History and Downloads; the profile button is gone.
- **No page bar under the top bar** (§30.27, UI-SPEC §4): Clicking the tab on screen edits its address in the Command Bar, which grows out of the tab the way it grows out of the sidebar's address bar; double-clicking a tab renames it.
- **A peeked sidebar stays out while its Downloads or History list is open** (§7.2): Until the list is closed, not until the pointer leaves the sidebar. The list never brings a hidden sidebar out by itself.
- **The hidden sidebar peeks the way Dia's does** (§7.2): 4 pt from the window's edge or anywhere past it, instead of 44 pt in; the screen's edge and the menu bar in fullscreen.
- **The Command Bar's search row leads when the query reads as a search** (§9.3): Changes §9.3's "adaptive matches rank above all": a learned page now sits one row below the search unless the query is the start of its address.
- **P3's tab switcher shows at most 10 tabs, only ones in use**: Two rows of five, centred on the window. Tabs past the tenth, unopened pinned tabs and Favorites are reached from the sidebar.
- **The Release build is stripped** (§24.10): The app is 14.5 MB instead of 24.4. Debug builds are unchanged; crash reports need the dSYM.
- **Extensions are in scope now**: Reverses §32's "extensions v2". §16 is no longer gated on a separate go-ahead.
- **Luna gets its own password manager**: Reverses §0.2 and §14's goal line. The Keychain bridge stays and becomes its storage or its fallback — P2.1 decides.
- **Top priorities: iCloud sync, Luna's own password manager, a tab switcher, extensions** — in that order (★): They come before the rest of M2–M4.
