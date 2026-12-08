# CleanListen — handoff for Claude Code

CleanListen is a Windows desktop app that makes a "clean" copy of an audiobook the family owns.
It transcribes the audio on the PC, finds language and content the family doesn't want, shows
everything on a review screen, and saves new audio files with words muted and passages cut.
It was built in Claude chat sessions (Oct 2026) for **Lauren** (non-technical, Windows 11,
display scaling on) and her family, including a grandmother who listens on a **Yoto** player.
This file explains how it works, the family's rules, how releases ship, and what to improve.

Same repo, separate apps: **CleanRead** (ebooks, `cleanread.py` / `CleanRead.pyw`, built in
another chat) imports this engine. **ReadAloud** (ebook -> audiobook, `readaloud.py` /
`ReadAloud.pyw`, §11) uses CleanRead's book reader and this engine's M4B helpers.
**CleanView** (movies/TV) has moved to its own repo
`BookWorm824/cleanview` with its own engine copy (`cvcore.py`) and its own install. The old
copy that shipped here is gone (1.9.6): CleanListen used to make a "CleanView" icon for it with
the same name as the real one's, and on one PC it won, so Jason got the October version.
`CleanView.pyw` here is now only a hand-over: an old icon still opens it, and it starts the
real CleanView (`shortcuts.open_cleanview`), repoints the icon (`fix_cleanview_shortcut`), or
says how to install CleanView. `cleanview_ai.py` stays: CleanListen and CleanRead use it.

---

## 1. Repo layout and what ships

| File | What it is |
|---|---|
| `cleanlisten.py` | The engine (~1900 lines): word lists, detectors, transcription, ebook alignment, local-AI helper, `analyze()`, `render()`, chapter split. Also has a CLI (`_cli`). |
| `CleanListen.pyw` | The tkinter app (~1700 lines, one `App` class): setup → working → review → done screens, Claude/ChatGPT setup, chat window, per-item "Ask Claude", All-text search, update/resume. Buttons: each page's one main step is the big green `Main.TButton`, in the logo's green (`ACCENT`, as CleanView; 1.17.18, the owner: "i want to stay consistent. it just looked brighter"; a ready book in the list keeps the bright `READY_GREEN` so it differs from a done one; ReadAloud keeps its own bright green, the owner chose to leave it) (Start cleaning, Save clean audiobook, Clean another book — a tester with poor sight missed a small one); a first step is `Go.TButton`; grey `Plain.TButton`s have an edge. CleanRead.pyw follows the same. The setup page must fit without scrolling (check with a screenshot). |
| `cleanlisten_claude.py` | Final check + chat through **Claude Code** (`claude -p`), **ChatGPT** (Codex) or **Gemini** (Antigravity CLI) on the user's own plan; the other two go through `HELPERS`. Holds the family's rules (`KIND_RULES`, `CAT_RULES`). |
| `cleanlisten_gpt.py` | ChatGPT through OpenAI's Codex CLI (adapted from CleanView). |
| `cleanlisten_gemini.py` | Gemini through Google's **Antigravity CLI** (`agy -p --output-format json --json-schema --sandbox`). Google replaced Gemini CLI with it for personal and Google One accounts on 2026-06-18. Built from Google's docs and tested with a faked `agy` only (`tests/test_gemini.py`); not yet tried on a real account. Requests over ~24k characters go in a file agy reads. Sign-in check is `agy models`. |
| `cleanlisten_learn.py` | Learning from the family's choices; exports ("Send what CleanListen learned", "Export what we refined"); findings spreadsheet. `send()` posts an export to the owner's inbox (the Google Apps Script shared with CleanView, `tools/cleanview_inbox.gs` in the CleanView repo) when `SEND_URL` is set (`CLEANLISTEN_INBOX` overrides it, for tests); while it's empty, or if sending fails, the app falls back to "saved in…, attach it in your chat with Claude". |
| `shared_learned.json` | Built-in knowledge every copy starts with (merged from exports — see §7). |
| `launcher.pyw` | Desktop shortcut target: checks GitHub for a newer `version.json`, downloads the listed files, swaps them in, starts the app (`read` → CleanRead; `view` → the CleanView hand-over). First it starts itself again as `venv\CleanListen\CleanListen.exe` or `venv\CleanRead\CleanRead.exe` so Task Manager shows the app's name, not "Python" (Jason, 2026-11-03; CleanView 1.18.9's code: copies of the base pythonw.exe with the description and icon changed, only while Smart App Control is off and after a test run worked, `failed.txt` = never again; not in `Scripts`, whose onnxruntime.dll would load first). After an update it starts the launcher it just downloaded (`start_again`, env `CLEANLISTEN_UPDATE_DONE` so it doesn't check again); before 1.13.2 the old launcher opened the app itself, so the first start after 1.13.0 still said "Python" (Jason). CleanListen's "Check for updates" restarts through the launcher too. **No own .exe where another antivirus is in charge** (the owner, 2026-12-08, in CleanView Save: AVG held the app's .exe in its sandbox ~10 s; "skip the exe", "for all programs"): `_own_exe_ok()` = Smart App Control off and `other_antivirus()` empty, in `as_own_exe` and `start_app`. `other_antivirus()` asks SecurityCenter2 for non-Defender names, but counts none while Defender is in Normal mode with real-time protection on (old trials stay listed); anything going wrong = none; kept 2 days in `antivirus.txt`; tests set `CLEANLISTEN_ANTIVIRUS` ("" = none, conftest). Those PCs show "Python" in Task Manager. |
| `freezes.py` | Noticing a freeze or crash in both apps (CleanView 1.18.9): no answer for 20 s → what every thread was doing goes in `stopped_last_time.txt` (`cleanread_` for CleanRead), a hard crash via faulthandler (`crash_log.txt`); next start they're asked to send it in (kind "problem"). `drain()` runs each window's queue: at most 500 messages a go, only the newest progress, one bad message can't stop it (`_handle`). `awake()` (1.17.8; the owner, 2026-11-09: a book left overnight paused 9 hours while Windows slept) keeps the PC from sleeping while a book is worked on: CleanRead's scan/find/write threads and each CleanListen book worker (`bookrunner.main`). One keeper thread makes every SetThreadExecutionState call (Windows ties it to the calling thread); the screen can still turn off, and the lid or power button still sleeps. |
| `bookqueue.py` | The book queue (Lauren, 2026-11-04): "Your books" page state (`BookQueue`, kept in `APP_DATA/queue.json`, steps waiting → preparing → ready → save_waiting → saving → done, or failed/stopped) and the worker processes (`Workers`). "Books at once" 1–4 (default 2, or 1 on a PC with under 12 GB, `default_at_once()`; their own choice is kept); `plain_error()` turns running out of memory ("bad allocation", "[WinError 1455] The paging file is too small"…) into "set Books at once to 1, close other programs, Try again". Low memory, 1.14.5: `run()`/`popen()` wait 5/15/30 s and try again when Windows can't start ffmpeg for lack of memory (`LOW_MEMORY_ERRORS`), and `free_ai_memory()` tells Ollama to let go of the AI helper's model as soon as it's done (it otherwise holds several GB for 5 minutes); `threads_each()` shares the PC's cores between them, leaving one free for the window (16 threads: 8, 7, 5, 3 per book; 6 threads, one book: 5), and the workers run below normal priority (`_worker_flags`; their ffmpeg inherits it), so the window always comes first (1.15.1, "why is clean listen freezing": one book took all 6 cores of a 6-core, 8 GB PC at normal priority). No window code, so it's tested directly (`tests/test_queue.py`). |
| `bookrunner.py` | One book's worker process: runs `analyze()` (prepare) or `render()` (save) and sends JSON lines (`{"p","m"}`, `{"done": "ready"/"saved"}`, `{"error"}`, `{"stopped"}`) back on stdout; its stop file (`queue.stop.<run>`, written by Cancel / closing / updating) or the window going away cancels. Not stdin: on Windows a thread blocked reading a pipe stops DLLs loading (the worker froze importing numpy). Holds `jobs/<key>/queue.lock` so two runs of one book never overlap (after an update). Its stderr and faulthandler go to `jobs/<key>/worker_log.txt`. `CLEANLISTEN_ENGINE` swaps in a stand-in engine for tests. |
| `dropfiles.py` | Dropping files from File Explorer on a widget (the M4B cover box, 1.14.6): Windows' own WM_DROPFILES through ctypes (subclassing the widget's window), so nothing to install. The window procedure must not call tkinter (Tk holds its lock there): it only notes the files and an `after` loop hands them over. Tested with a real posted drop (`tests/test_dropfiles.py`). |
| `ollama_care.py` | Ollama only while CleanView, CleanListen or CleanRead are open (1.15.2; Lauren, 2026-11-05: it started with Windows and held ~4 GB once it had loaded a model). `autostart_off()` removes Ollama's Startup-folder shortcut every time the installed CleanListen or CleanRead opens (Ollama's own updates put it back). When either window closes, `stop_later()` starts a small detached helper (`stop_when_idle`): after 8 s, if no CleanView/CleanListen/CleanRead window or book worker is running (`other_apps`, a `Win32_Process` command-line query) and no model is loaded (`/api/ps`, waiting up to 7 min for one to be let go of), it stops `ollama app.exe` and `ollama.exe`. If Windows can't say, or a model stays loaded (something else using Ollama), it's left alone. The apps start Ollama themselves when needed (`cleanview_ai.start_ollama`). No numpy, so the helper starts fast. CleanView can use the same file. |
| `filters.py` | The filters both apps offer (CleanView's, for books), the ages, saved ticks (`filters.json`), the "Choose filters" window. |
| `readaloud.py` | ReadAloud's engine (§11): ebook (PDFs page by page) -> chapters -> Kokoro voice (sherpa-onnx) in worker processes -> one M4B with chapters, tags and cover. CLI: `info`, `make`, `speak` (one worker). |
| `readaloud_ai.py` | ReadAloud's reading director (§11): Claude / ChatGPT / Gemini go through the book first (what not to read, scanning fixes, who speaks, pace, pauses, pronunciations). |
| `readaloud_gpu.py`, `readaloud_gpu_req.txt`, `rv_*.flac` | ReadAloud's graphics-card readers (§11): Qwen acting, Qwen steady, Chatterbox; their one-time setup, the 20 voice clips and their fingerprints (`readaloud_voices.npz`), listening back to every line. |
| `ReadAloud.pyw` | ReadAloud's window: choose ebook, reader and voice (▶ Hear it, Set up), what to read, where to save; working page; done page. Launcher arg `aloud`. |
| `pdfbook.py` | CleanRead's **PDF -> ebook** (1.17.74; the owner: "old books that are pdfs but its more just like images saved in a pdf"). `convert(pdf)` writes `<pdf name>.epub` next to the PDF (EPUB 3 + NCX, cover, chapters, the jacket blurb as its description). Pages are read with `pypdfium2` (installed at first use by `reader()`, and by install.ps1); a page with its own text uses it (with each word's place), a page that's only a picture is read by **Windows' own text recognition** (`Windows.Media.Ocr`, through one hidden PowerShell helper, `WinOcr`; offline, ~0.2 s a page, no download, no graphics card). Windows' own PDF renderer (`Windows.Data.Pdf`) smudged the Internet Archive's scans, so it isn't used. `build()` turns the words' places into the book: page numbers and running heads/feet go (only at the page's top or bottom edge: Chapter 1's "1" sat on page 1), paragraphs from indents, short last lines and gaps, line-end words mended (also when the old hidden text lost the hyphen: "town un" "doubtedly"), chapters from "Chapter 3" lines, lone numbers, big centred titles, or a lowered first line on a page without a running head (the archive's hidden text often lacks the number), numbered in order. Each page's words are kept in `APP_DATA/pdf_ebooks/<book>/pages.jsonl`, so Cancel and a second go carry on. CleanRead: a PDF shows a "Make an ebook" card on step 1 (else a link to make one), a PDF of page pictures (`kind()` == "pictures") is made an ebook by itself when checking or cleaning starts (`_as_ebook`), and the ready page (`show_ebook_done`) shows a sample and "Check or clean it". **Page pictures too** (1.17.75; the owner: "it needs to be able to do the same with jpegs or pngs"): `convert()` also takes a picture (every picture in its folder, in name order: "Page 9" before "Page 10", `pictures_in`), a list of pictures, or a folder; `read_pictures` has Windows read each one, upright by the camera's EXIF note, and tries quarter turns when a page reads as nothing (scanned sideways; the turn that worked is tried first on the next page). The EPUB goes in the pictures' folder, named from the title page/running heads, else the folder (not "Downloads" and such). CleanRead's picker and the link take pictures; one chosen picture means its whole folder. Tested by `tests/test_pdf_ebook.py` (a real picture-only PDF made from typed pages, and those pages as PNG pictures, one sideways). |
| `shortcuts.py` | Creates the CleanRead and ReadAloud desktop icons; points an old CleanView icon at the real CleanView. |
| `update.json` | `{"repo": "BookWorm824/cleanlisten", "branch": "main"}` |
| `version.json` | Version + **the list of files the launcher downloads**. Anything not listed never reaches users. |
| `installer/` | First-time install (PowerShell): Python venv, sherpa-onnx, ffmpeg, speech model, shortcut. **Setup is a window, not the black console** (2026-12-08; the owner, in the CleanView Save chat: "is there any way to make the install look more official ... can we put that in the background and have an install wizard", then "do the same" for every app; the same window as CleanView Save's, BookWorm824/cleanview e0dbbf6). No version bump: the launcher doesn't update the installer; it reaches people through a new setup zip. `install.ps1` shows a Windows Forms window (part of Windows PowerShell 5.1, nothing to download, no unsigned .exe for Smart App Control): Welcome (logo band, desktop-icon tick box, "already on this computer"), Setting up (six steps ticked off, a bar weighted by step, "Downloading... 312 of 460 MB", pip's "Getting the pieces it needs (12 so far)"), Ready ("Open CleanListen now"; CleanRead's and ReadAloud's icons come when CleanListen first opens) and Didn't finish (Try again, "Show what happened" opens setup_log.txt). The work runs in its own STA runspace (`$Work`) and talks to the window only through the synchronized hashtable `$S`; every program goes through `Run` (Start-Process -NoNewWindow into setup's hidden console, output to `<root>\setup_log.txt`); Cancel (asked first) stops the running program and what it started. Still gets the newest CleanListen from GitHub first (the setup's own copy only offline), and now copies ffmpeg and the speech model from CleanView Save when it's there. The logo comes from the setup's app copy, else is fetched from GitHub (5 s limit), else none. The .bat starts it through conhost.exe (Windows Terminal ignores -WindowStyle Hidden) and says plainly when the zip wasn't extracted; with no window it falls back to text in the console (also `-Text`). Keep install.ps1 plain ASCII ([char] for other characters) and the .bat CRLF; never give two variables names that differ only in case. Tests: `CLEANLISTEN_SETUP_ROOT`, `_SHOTS` (pictures, clicks through), `_FAIL_AT`, `_CANCEL_AT`, `_NO_OTHERS`, `_OFFLINE`, `_NO_LOGO`, run on a hidden desktop: full install, failure, offline copy, the .bat with only the two setup files, a new-PC download cancelled during ffmpeg and run again. |
| `tools/merge_learned.py` | Merges users' exported JSON into `shared_learned.json`. |
| `dev/` | Test helpers used during development (stand-in `claude`/`codex`/Ollama, test-audio generator, GUI test examples). Not shipped. |

Python 3.12 on the user's PC (private venv). Dependencies: `sherpa-onnx`, `numpy`,
`beautifulsoup4`, `pypdf`; tkinter; ffmpeg/ffprobe (BtbN "master-latest" build = ffmpeg 8).

## 2. On the user's PC

`%LOCALAPPDATA%\CleanListen\`
- `app\` — the program files above, plus `bin\ffmpeg.exe`, `models\sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8\`
- `venv\` — private Python
- `jobs\<sha1 of file paths+sizes>\` — one folder per book:
  `transcript.json` (word timings per file — reused, so re-checking skips listening),
  `analysis.json` (everything found + the family's ticks, see §4), `job.json` (audio list,
  ebook, output folder, title), `claude_chat\` (book.txt + findings.txt for the chat),
  `save_error.txt`, `last_error.txt`
- `learned.json` (what this PC learned), `claude_findings\*.json` + `claude_findings.csv`
- `save_places.json` — where the chapter files and the M4B go when not the usual place
  (`chapters_dir`, `m4b_dir`, `abs`)
- `queue.json` — the "Your books" list (each book's files, filters, analyze arguments, step,
  status, results) and "Books at once"; a book that was preparing or saving when the window
  closed (or updated) goes back in line and carries on (`BookQueue.resume`): finished files from
  `transcript.json`, and the file it was in the middle of from `listening.json` (1.17.95;
  `transcribe(start=, heard=, keep=)` saves the words so far every ~5 min of audio and when
  stopped, at a chunk edge, and carries on there; a one-file M4B no longer starts over. Real
  model on a 14.6-min narration stopped at 8.4 min: same 1,735 words, times within 0.08 s, one
  comma became a full stop at the seam, as MP3 seeking isn't sample-exact)
- `settings.json` (`claude_model`, `reviewer` = claude|chatgpt), `resume.json` (reopen onto the
  same review after an update or after closing the window), `left_review.json` (a review left
  with "◀ Back to start"; the start page offers "Pick up where I left off" for 14 days)

Claude Code / Codex / Antigravity CLI are installed per-user by the app's "Set up / sign in"
button and use the family's **own plan** (no API keys; `ANTHROPIC_API_KEY` / `OPENAI_API_KEY` /
`GEMINI_API_KEY` / `GOOGLE_API_KEY` are removed from the child environment on purpose).

## 3. The pipeline (`analyze()` then `render()`)

1. **Transcribe** each file with sherpa-onnx Parakeet TDT (30 s chunks, 2 s overlap) → words with
   times. Saved per file, resumable.
2. **Ebook (optional)**: EPUB/PDF/TXT aligned to the transcript (unique 4-gram anchors + LIS +
   difflib) to catch misheard words and use paragraph edges.
3. **Word lists** (`find_language`): categories `strong, moderate, mild, deity, minced, sexual`
   (`CATS`, also masked by CleanView/CleanRead) + `orientation` (`EXTRA_CATS`, CleanListen only)
   + `rude` ("Rude words kids copy" box, off by default; `KID_CATS`, kept out of `ALL_CATS` so
   CleanRead doesn't star them), plus phrases (`PHRASES`: "oh my god", "screw you", "slept with
   someone", "eff you", "shut up"…). Since 1.8.0 the lists carry CleanView's TV/film additions
   (slurs, "sweet-ass", "sumbitch", "pussy"…) with guards for everyday uses (`INNOCENT_NEXT` /
   `INNOCENT_PREV`: "Moby Dick", "summa cum laude", "he jerks the door open"), plus slang for a
   man's private parts muted as swearing only in slang phrases (`body_slang`: "grow some stones",
   "has the balls to", "kicked in the nuts", "grow a pair"; just that word), and fruit and
   vegetables for body parts in the same way (`fruit_slang`, `FRUIT_SLANG`: "check out those
   melons", "pop her cherry", "kneed him in the grapes"; never "cherry pie" or "these melons are
   ripe"; same phrases as CleanView's `cvcore.BODY_SLANG`). Lauren also wants
   "yanking your chain" (whole phrase, moderate), "sheesh" (minced) and slang for touching
   yourself ("jerking off", "rub one out"; `OFF_SAFE_NEXT` keeps "jerked off the road").
   "Bull" for bullshit is mild, only after "that's", "load of", "cut the"... or before
   "shit"/"crap" (`bull_swear`, as CleanView's; "bull riding", "a bull market" are left alone).
   In audio mutes (`analyze`) a swear's lead-in goes too: "what the hell", "where in the heck"
   (`find_language(..., lead_in_too=True)`, swearing groups only; off for CleanRead and
   context starring), plus "what the f / eff / fudge" as phrases.
   Mute edges snap to silence (`snap_edges`).
4. **Passage detectors**: explicit sex (`sex_score`, needs 2+ explicit words), gore (`gore_score`),
   religion (`religion_score`, `blames_god`, `invokes_providence`, `strict_religion_hit`) — window scoring, then edges trimmed to heavy
   sentences. Sentence filters: sexual references, relationships (`relationship_hit`,
   `same_sex_flirt`), crude (`crude_hit`), bullying (`bully_hit`), flirting (`flirt_hit`), and
   the "For young kids" topics (`TOPICS`, `topic_hit`, `TOPIC_WORDS`; `analyze(find_topics=)`):
   holidays (Christmas, Halloween, Valentine's, Easter, St. Patrick's Day: one box), candles on
   a birthday cake (only the candles: parties and cake are fine), magic, dark magic (wizards
   count as dark magic, Lauren 2026-10-29), vampires and werewolves. Same lists
   as CleanView's LINE_WORDS, plus "blew out the candles" (books are past tense) and not
   "Rudolph" on its own (a name in one of Lauren's books). Thanksgiving is fine.
5. **AI helper on the PC** (`ai_assist`, Ollama gemma3:4b via `cleanview_ai.py`): reads in
   chunks, quotes what it flags, verifies each find. **Weak** — in real books it flagged hundreds
   of false positives. With the final check on, **both look at the same time** (Lauren chose
   this, 2026-10-29; 1.6.7–1.9.3 skipped it): `ai_assist` works on its own copies in a thread
   (`in_background`/`wait_for`) and `_merge_ai` adds only what it alone found, unticked; the
   final check decides the rest (if the final check fails, it works as it does alone). On its
   own it skips relationships and **its finds always start unticked** ("AI suggests"; 1.17.44,
   the owner, 2026-11-15: in Wings of a Dream CleanRead's small AI ticked 38 sentences on its own,
   "Doc shook his head." as a sexual reference, "Blood rushed into my face." as gore, a kiss on the
   cheek as passionate, and none fit; CleanListen's `_ai_backed` let a cheek kiss through as
   "kissing"). It may only untick listed words that can be innocent (`INNOCENT_WORDS`). Its general read no longer looks for sexual references (`AI_NOT_READ`, 1.17.46, the owner:
   "stop showing them"; every one it suggested in a training run on her books was wrong, e.g. "Jasper
   found her udder.", "Twice."); the innuendo check (`sexual_talk`) still runs for them.
6. **Learned choices** (`cleanlisten_learn.apply`): sentences the family kept/cut before, words
   muted in context, shared knowledge. A learned sentence under 5 words is never cut again just
   for being learned (`LEARNED_SHORTEST`), and one cut for a filter (`cut_for`, also in
   `shared_learned.json`) is only cut again when that filter is ticked.
7. **Final check** (`cleanlisten_claude.review`, optional): the whole book in ~30k-word sections
   as numbered sentences + every finding (P = passage, W = word) + the family's rules + past
   examples → JSON per finding: `remove | keep | just_the_word | trim` (+ confidence, reason), plus
   missed passages/words. `apply_review` applies it (rules in §5). Things the family changed by
   hand (`by_you`) are never overridden.
8. **Review screen**: everything grouped by type with checkboxes; "▶ Play" on every passage and
   word (`engine.extract_clip` writes `preview0/1.wav` in APP_DATA, played with `winsound`);
   "Show:" filter (`REVIEW_VIEWS`: everything to remove / only the ones to decide / only ticked /
   everything incl. marked fine; marked-fine items hidden by default; kept across resume as
   `view`); "Jump to" links per group; per-item "Ask Claude about this…" (highlight text,
   type a request, list updates in place with Undo); "Ask Claude…" chat window (changes apply
   live); "Search all text…" to cut/mute by hand; exports and the Claude model under "More".
   "◀ Back to start" leaves without saving (Jason, CleanView 1.18.1: a parent may only want to
   see what's in a book); the review is kept to pick up again.
   **The chat can learn** (Jason, CleanView 1.18.1): when told how to judge something from now on
   ("it's Aladdin, the magic is fine"), it returns `remember` (`CHAT_SCHEMA`), kept by
   `learn.add_note` in `learned.json` "notes" (this book by title, or every book; 40 at most).
   `learn.told()` puts them first in every prompt: the AI helper (`_learned_examples`), the final
   check (`examples_text`) and every chat message. The chat shows "✓ CleanListen will remember…".
   Since CleanView 1.18.2 it keeps a lesson whenever it's corrected or told why ("they're just
   sitting in bed talking"), not only for "from now on". "Back to start" also learns the ticks
   (`_learn_choices`); `learn.record` counts each choice once (`_learned_as` on the item, kept in
   analysis.json), however often she leaves and comes back. The review page shows the book's name
   on top (CleanRead too). Every yes/no box plays `chime()` first (they're silent on Windows).
9. **Render**: per file, ffmpeg `volume=0:enable='between(t,a,b)+…'` for mutes and
   `aselect='not(…)',asetpts` for cuts, from a filter file (`-/filter:a`, fallbacks
   `-filter_script:a`, inline `-filter:a`), written to `~saving~ name` then swapped in. Output in a
   `Clean` folder next to the book (multi-disc books: one `Clean` beside the disc folders, files
   prefixed with the disc name). Optional chapter split for Yoto: MP3 tracks ≤60 min on one
   continuous timeline across files, in a `Chapters` folder.
   Chapters come from the book's own chapter marks (an M4B's) when every file has them, else
   from the narrator's "Chapter One" (`find_chapters`). An M4B's clean copy gets its chapter
   marks moved with the cuts (`retag_m4b`; before 1.13.7 they stayed where they were).
   Optional **one M4B** (`m4b=True`, 2026-11-04): the owner used to make it by hand in
   AudiobookConverter from the chapter files. `make_m4b` does the same: each chapter piece to
   AAC at the book's own bitrate (48–128k, several at once), joined with `-c copy`, one chapter
   per piece with its real name, tags (title, author) and a cover: one they chose, else the
   picture inside the book, else a picture in its folder (`find_cover`: cover/folder/front
   first, then the biggest). A one-file M4B book just gets its clean copy re-tagged. ~47 s for
   6 hours of audio.
   **Where they go** (1.14.6; Lauren, 2026-11-04: "allow me to choose where to save the files"
   ... "set the folder up for audiobookshelf"): the usual places (`Clean\Chapters`, the M4B in
   `Clean`) unless they chose others on the start page (kept in `APP_DATA/save_places.json`).
   Chapter files go in `chapters_dir\<book>` (never loose: `split_tracks` clears the folder's
   old MP3s). The M4B goes in `m4b_dir`, or with `abs_layout` in
   `m4b_dir\Author\Series\Book 2 - Title\Title.m4b` (`abs_folder`): Audiobookshelf's scanner
   takes author/series/title from those folders and the number from "Book 2 - ". Series and
   number are guessed from the folders (`guess_series`: "Grace Ford Series\#2 Nearly Safe" ->
   Grace Ford, 2) and can be changed; the number is dropped from the title tag (`strip_number`).
   A one-file M4B book's re-tagged clean copy is copied there. The cover can be dropped on its box.
   **A cover from the internet** (1.14.7; Lauren: "the cover picture an option for automatic?"):
   ticked by default (`save_places.json` `cover_online`). When no cover was chosen and the book
   and its folder have none, `find_cover_online` asks Audible's catalog (square, 1215 px), then
   Apple Books, then Open Library, sending only the title and author. `same_book` is strict on
   purpose (same title without subtitle/"Unabridged", and the author's last name), because a
   wrong cover is worse than none. Apple's search returned unrelated books for "Nearly Safe".
   Results are kept (`APP_DATA/covers`, or the job folder when saving looks). The start page
   looks it up in the background and shows a small picture; saving looks it up if the start
   page hadn't. The report and the book's row say where the cover came from.

**The book queue** (1.14.0; Lauren, 2026-11-04: "queue several books, a collapsed row per
book, 3–4 at a time"). Start cleaning no longer runs the book in the window: it adds a row to
"Your books" (`show_queue`) and the start page is free for the next book. Each row: title,
filter summary, status line, progress bar, "▸ More" (files, extra checks, save folder,
Claude's note), Cancel / Remove / Try again / Move up. Up to "Books at once" run together,
each in its own worker process (`bookrunner.py`), so a crash or freeze in one book never takes
the window down (the window's own freezes are still noticed by `freezes.py`). A ready book
chimes and says "Ready to review"; Review opens the usual review page (one book at a time,
`review_job`, `review_key`). "Save clean audiobook" writes the ticks into analysis.json and
queues the save (saving goes ahead of preparing); "◀ Back to my books" keeps the review as a
ready row. The local AI helper (one Ollama model) simply makes the books' requests wait their
turn; Claude/ChatGPT final checks overlap and use the plan's limits faster (said on the page).
Closing the window asks first when books are running; workers are told to stop (5 s, then
killed with their ffmpeg/claude children) and carry on next time. `cleanlisten.write_safely`
writes transcript/analysis whole or not at all, since a worker can be stopped mid-write.

## 4. Data model (analysis.json)

`parts` (absolute audio paths, in play order), `sentences` ([first_word, last_word] indexes into
the flattened transcript — `load_asr()` rebuilds it), `filters` ({cats, kinds}), `scenes`
(passages), `mutes` (words), notes (`claude_note`, `learn_note`, `ai_note`, `ebook_note`),
`chat_history`, `reviewer`, `title`.

- **scene**: `id, kind (sex|ref|gore|religion|relationship|crude|bully|flirt|holiday|birthday|
  magic|darkmagic|added), part, s, e,
  text, cut` + optional `ai, claude, learned, by_you, trimmed, ai_note, claude_reason,
  claude_verdict, chat_answer`
- **mute**: `id, part, s, e, cat, src (audio|ebook|ai|claude), i, j, word/ctx/ctx_after` (starred)
  + `word_raw/ctx_raw/ctx_after_raw` (real), `on` + optional `note, by_you, claude_reason,
  claude_verdict`

## 5. The family's rules (the spec)

**Owner's standing rule: every change to words, phrases, guards or filters goes into all three
apps** (CleanListen, CleanView and CleanRead). CleanRead uses this engine, so a change here
reaches it; CleanView has its own copy in `cvcore.py` (`BookWorm824/cleanview`), so make the
same change there or tell the CleanView session. Differences on purpose: CleanView mutes whole
body-slang phrases ("grow some stones") where CleanListen mutes just the word; CleanView
removes sexual talk as whole lines instead of single sexual words; CleanView mutes "thank god"
as God's name, where CleanListen leaves it to the strict religion filter. CleanView's
`tests/test_cleanlisten_words.py` reads this repo's `cleanlisten.py` and fails on any other
difference.

Source of truth for Claude/ChatGPT: `KIND_RULES` / `CAT_RULES` in `cleanlisten_claude.py`. In
plain words, learned from Lauren directly and from her exported reviews:

- **The f-word is a hard line.** Every listed swear/sexual word is muted every time — in a
  denial ("it's not sexual"), a question or a quote — unless it has an innocent meaning right
  there (`INNOCENT_WORDS`: hell the place, bloody = covered in blood, ass = donkey, gay =
  cheerful, screw something in, craps the game…) or the narrator didn't actually say it.
- **"Thank God" is fine.** "Oh my God", "Jesus Christ", "God knows (what)" as exclamations are muted.
- **Romance and kissing are fine**, as are beds and sheets. Only explicit sex is cut.
- **Mentions vs. content:** a sentence that only *mentions* that someone slept with someone /
  made love / watched porn **stays** with just that phrase muted; sentences that describe or dwell
  on sex, desire or innuendo are cut.
- **Cut as little as possible:** never a whole paragraph for one line (use `trim` or
  `just_the_word`).
- **Gore:** she's fine with mystery-level violence (even one sentence with a split skull). Only
  prolonged, very graphic description is cut. Doubtful gore → left in.
- **Religion is strict:** cut preaching/teaching, scripture read as part of it, statements of
  belief/testimony ("There is a God, and He listens"), doubting whether God exists or cares, and
  anger/blame/mocking of God. Keep brief prayers, grace, thanking God, church. Doubtful religion →
  **cut**. Any faith counts (Catholic, Buddhist, Hindu, Muslim, Jewish, pagan…; their words are in
  `RELIGION_TERMS`), and so does Providence spoken of as God ("Providence only knows"), but not
  the city.
  **Strict religion** (setup tick under Religious content, off by default, `strict_religion` in
  `analyze()` and `st["filters"]`): also cuts any sentence with a sincere religious mention
  (`strict_religion_hit`): "thank God", "God bless", prayers, verses, "Amen", someone in heaven.
  Generic words (prayed, church, grace, faith, soul) and swear-like "oh my God" are left to the
  other filters. Claude gets `STRICT_RELIGION_RULE`; the AI on the PC doesn't second-guess these.
- **Same-sex and non-traditional relationships** (incl. same-sex flirting, throuples, open
  marriage…) are cut, and orientation words (gay, lesbian…) muted; man-and-woman is fine.
- **Disrespect** (Lauren, 2026-10-30; CleanView 1.18.0): a child talking back to or disobeying a
  parent, cut sentence by sentence. Word lists catch only clear lines (`DISRESPECT`: "you're
  not the boss of me", "you can't make me"; not "whatever" or "make me"); the AI helper and
  Claude catch the rest. Claude still cuts it if they learn their lesson later, and says so in
  the reason (or that they get away with it). Off by default, under Bullying.
- **Religion in parts** (Jason, 2026-10-30; 1.10.0): under "Religious content", three boxes:
  Preaching, Anger at God (both on) and Prayers & verses (the old "strict" box, off).
  `E.RELIGION_PARTS` / `religion_def(parts)` (local AI), `cc.religion_rule(filters)` (Claude),
  `filters["religion_parts"]`; analyze(`religion_parts=`), CleanRead `religion_parts(opts)`.
  Old saved settings (`religion_strict`) map onto it.
- **Reverent "Jesus"/"Christ" isn't a swear** (`reverent()`, `REVERENT_BEFORE/NEXT/IS`): "the love
  of Christ", "know Jesus", "Jesus told us", "Christ is risen", "thank You, Jesus" stay; oaths
  ("Jesus!", "Jesus, is that you?", "Oh my Jesus") are muted. CleanView has the same rule.
- **CleanView 1.18.4's word lessons** (Jason's reports): "by Allah", "God/Lord help him…",
  "sounds like bull", "PO'd" (capitals or dots only: "Po'd" is "Po would"). `E.listed_word(text,
  cats)`: Claude only mutes a missed word (or "just the word") on its own if it's on a ticked
  group's list; anything else is offered unticked. Same-sex isn't "gay" meaning cheerful;
  bullying includes a villain's mocking song and a passed-on insult; sexual references are only
  the sentences that are sexual themselves (not plain underwear talk).
- **The same filters as CleanView** (Lauren, 2026-10-30: "CleanRead needs all the same filters as
  CleanListen and CleanView"; 1.11.0): `filters.py` holds every box for both apps, grouped as in
  CleanView (Language with religion parts and your own words; Sex and nudity; Kissing and
  relationships with man & woman / same-sex kissing levels; Violence: violence, graphic, gore,
  disturbing; Other: smoking, drinking, drugs, rude gestures; Holidays; Magic). The setup page shows
  "Filtering for: Young kids / Kids / Teens / Adults" (CleanView's PRESETS; Adults = this family's
  book standard, which keeps everything new off except the splits of what was on), a one-line
  summary and "Choose filters…" (the FiltersWindow). Ticks per age and your own words are kept in
  `filters.json`, shared by both apps; the first time, Adults starts from CleanRead's old ticks.
  Engine: `E.MORE_KINDS` / `sentence_hit()` (CleanRead's word lists: SLEEPING, UNMARRIED, NUDITY,
  IMPLIED, IMMODEST, VIOLENCE, DISTURBING, SMOKING, DRINKING, DRUGS, GESTURES), `gore_level()`
  splits gory passages into graphic / gore, `kiss_hit` / `kiss_ss_hit`, `find_language(mine=)`
  (own words, cat "mine", by_you). analyze(more=, kiss_ss=, find_graphic=, mine=); old
  find_substances / find_sleeping still work. Lauren's CleanView violence calls are in the rules:
  a killing heard or described by what follows is violence; accident blood is disturbing.
  Learning is still shared across ages (CleanView learns per age). Loud music is video-only.
- **Same-sex relationships and the small AI** (Lauren, 2026-10-30: "I still want it to look for
  those in books"): both apps' AI helper looks for them; its finds (like all of the PC AI's finds
  since 1.17.44) come in as "AI suggests", unticked.
  It once ticked 56 ordinary man-and-woman lines of one romance (Love Songs Suck).
- **CleanRead cuts less, and you can tell Claude** (Jason, 2026-11-03): in a sentence of 14+
  words, a list hit of a `PART_KINDS` kind (drinking, smoking, violence, kissing... not jokes,
  innuendo, affairs or religion) cuts only the clauses that show it (`sentence_part`, split at
  , ; : and dashes; cut dicts get `"part": [a, b]` in the paragraph, "before"/"after" for the
  review). The review page has "Ask Claude…" (`cleanread.Chat`, through `cleanlisten_claude.run`,
  same provider as CleanListen): untick/tick, "part", "just_the_word", "add", and "remember"
  notes kept in CleanListen's learned notes (`cleanlisten_learn.add_note`), which the AI helper
  (`ai_find`, `ai_second_opinion`) and later chats follow. The working page shows the book's name. While the AI double-checks,
  the line under the progress bar counts ("AI is double-checking what it found · 14 of 150";
  the owner, 2026-11-09: the words never changed, so it looked frozen). CleanListen's AI helper
  (`ai_assist`) counts the same way (1.17.11). Cancel goes back at once (the owner, 2026-11-09: it took a
  while after a book had just started): CleanRead's check and find are numbered jobs (`self.job`,
  messages wrapped as `("for_job", job, msg)` and dropped in `_handle` if cancelled), so Cancel
  shows the start page right away and the old job stops at its next step by itself; CleanListen's
  Claude check works on a copy of the analysis, so Cancel goes straight back to the list as it was.
  Cancel in "Your books" was already immediate (the worker is stopped in the background).
- **CleanRead's AI helper, faster but just as careful** (the owner, 2026-11-09: "make clean read
  faster" but "do it in a way that will keep checks accurate"). `Answers` keeps the AI's answers
  per book in `%LOCALAPPDATA%\CleanListen\cleanread_ai_answers\<book hash>.jsonl` (one line per
  answer, written as it comes; the 40 most recent books are kept). An answer is reused only for
  exactly the same question (model, schema and full prompt text, so the same sentences, filters,
  notes and "Not a problem" examples), so a stopped/crashed/slept check picks up where it left off
  and a second run gives the same answers. A part the AI fails on is split in half and asked
  again (and later parts stay that smaller size); four failures in a row raise `AIStopped` with a
  plain note; sentences it still can't read are counted in the note (`unread_note`). After a full
  read, each filter's candidates are saved under a key of its exact wording (`cands_key`), and any
  later read with the same wording also double-checks them, so Find picks up what the content
  check found for bullying, crude humor, sexual references and relationships. Tried and dropped,
  both measured on the real local AI (gemma3:4b): skipping the copyright and contents pages (it
  moved every group of 40 sentences and the AI then missed a bullying line it had caught), and
  double-checking 8 finds in one question (12x faster but twice the false alarms; ruling out with
  the batch and confirming one by one saved nothing). The groups of sentences are unchanged.
  1.17.17: the AI note also says where the AI ran (graphics card / processor, from Ollama's
  `/api/ps` size vs size_vram, `where_ai_ran`) and how many sentences a minute it read
  (`speed_note`), to see what the owner's PC does before trying to make it use the graphics chip.
  The owner: "if it makes no difference after we do it remember to come back to this version"
  (that is, the AI setup as of 1.17.16). Second result, nothing else running: about 140 a minute.
  1.17.19 (released; the owner: "send it"): an AI "relationship" (same-sex / non-traditional) find is kept only when that sentence
  or its neighbour has a romance or couple word (`LOVE_NEAR`, `romance_near`, checked before the
  double-check): the owner's Camp Club Girls had 43 harmless suggestions between friends. A
  stricter double-check question was tried on the local AI and made it worse (25 of 49 wrong).
  First result (the owner's GTX 1660 Ti): "graphics card,
  about 43 sentences a minute", but CleanView was cleaning a movie at the same time (two Ollama
  models on a 6 GB card swap in and out), so it was asked to run a book with nothing else open.
- **Word gates for the PC AI's own suggestions** (the owner, 2026-11-16: "you mentioned it over
  flagging. i noticed that also. how can we work on it?", then "yes" to gates measured on her
  reports first). Like the relationship gate above, an AI find of violence, disturbing, disrespect
  (and the content check's "rebellion"), bullying or medical is kept only when that sentence or its
  neighbour shows some sign of it (`E.ai_gate`, `AI_GATES` in cleanlisten.py; checked in `ai_find`
  before the double-check, so dropped ones cost no time): violence needs hitting, whipping,
  flogging, a gun, a shot (not "shot him a look", "shot up", "a shot of whiskey"), a sword, a
  wound, blood, fighting, war...; disturbing needs cruelty, torture, death, injury or violence;
  disrespect needs a grown-up (mother, father, sir, Mr., teacher, master...) and something rude
  (hate, won't, angrily, sullen, "leave me alone", a rude word...) or a sign on its own ("sassed
  back", "talked back", "crossed his arms", "rolled her eyes", the DISRESPECT list); bullying needs
  an insult or mocking; medical a doctor, wound, needle, body, poultice, farrier... A gate never drops
  a line with a sign, so the whippings, the war and the shooting she kept on purpose in Black Beauty
  are still offered. The AI note says how many were left out ("It left out 97 of its own ideas
  because nothing in the words showed them (violence 51, disrespect 46)", `gate_note`). Measured on
  her CleanRead reports (Black Beauty, Wings of a Dream, Camp Club Girls, The Boxcar Children, each
  line read by hand): violence 107 -> 42 (Black Beauty 88 -> 37), disrespect 80 -> 12 (55 -> 9),
  bullying 30 -> 7, disturbing 30 -> 9, medical 8 -> 4; of the dropped ones none she ticked and none
  fit (the 12 Wings "disturbing" lines and "Bump." as violence were the AI's own ticks from before
  1.17.44, which she said didn't fit; two Camp Club put-downs she unticked, "Very nice, for an
  amateur.", are the closest).
  CleanListen's `ai_assist` uses the same gates, plus the relationship one (`romance_sign`): her
  audiobook reports had 677 and 721 same-sex suggestions ("Daphne is late.") and she ticked none;
  the gate keeps 71 and 87. Word-list finds aren't gated; your "kept before" marks still apply.
  Not in CleanView (its PC AI is a separate path). Tests: `tests/test_cleanread_ai_gates.py`.
- **CleanRead's book check** (Jason, 2026-11-03, "I can't mark anything. No where to click or
  tell Claude"): each example has a real "Not a problem" button on the left, each heading "None of
  these are a problem", the tip says where to click, and "Ask Claude…" uses `cleanread.CheckChat`
  (fine / not_fine on F-numbered findings, learned like a click, plus remembered notes, which the
  check's AI helper also follows). Places read "Chapter Two · 44% of the way through the book"
  (`Book.where`; a chapter named only "45" shows as In “45”). CleanListen's lists say "at 0:12:34".
  Any instruction naming a button must match a button that is on that page.
- **Off by default:** soft substitutes (gosh, heck…), bullying, disrespect, flirting, and the "For young
  kids" boxes (holidays, birthday candles, magic, dark magic, vampires & werewolves; CleanView
  ticks them for its kids' profiles, CleanListen has no profiles). The setup page must still
  fit: they sit in two rows under the word boxes (`KID_TOPICS` gives each box's place).
- Soft swears include "good grief", "for Pete's sake", "holy cow"/"holy moly" (Lauren: not
  fine; "holy water", "the Holy Bible" are), "gee" and "know squat" (`squat_swear`). "Thank the
  Lord" is left to the strict religion filter, like "thank God". "What the devil/dickens" are
  soft swears; "so help me God" and "holy Lord" are God's name.
- A polite "it's a pleasure" and "sex" meaning men or women ("the fair sex") don't count
  toward a sex scene (`NOT_SEX_BEFORE`; Pride and Prejudice was flagged).
- "Suck" meaning "is bad" ("life sucks", "that sucked", "sucky") is a rude word (Lauren);
  sucking something isn't ("suck it up", "the vacuum sucks up dirt"): `suck_swear`.
- **Old-fashioned words** (the owner, 2026-11-16, from her Black Beauty report: "leave all words
  except pussy. take that word out", "i guess if jerk is used directed towards a person it should
  come out", "but if its a motion should stay. like he jerked the rope", "and dumb if its
  aninsult"): "pussy" is marked (not in `INNOCENT_WORDS`, so no AI leaves it in), except
  the cat (later that day: "if pussy is used as a cat only", "it can stay", "but keep it limited"):
  "pussy cat", or a cat word within 30 words (purrs, kitten, catnip...: `pussy_cat`), or in an older
  book any use not said as an insult (`Book.dick_name`: "as quiet as old pussy", "the beloved
  pussies"); "pussy willow", "such a pussy", "don't be a pussy" stay marked. From The Railway
  Children the same day ("i think too much was flagged here"): "rum" meaning odd, "Bong" (French),
  beating eggs, "on pain of torture", "Come hither with me", screwing up one's eyes aren't flagged;
  "Sissy" (a name) and "boner" are left in an older book (tests/test_railway_children.py). "jerk" only at a person ("you jerk", "what a
  jerk", "that jerk of a husband"); a movement isn't ("a jerk of his head", "jerk at the rein",
  "with a jerk", "a sudden jerk", "gave the rein a jerk": `jerk_motion`, INNOCENT_PREV). "dumb"
  only as an insult; unable to speak isn't ("dumb beasts", "a poor dumb creature", "struck/stood/
  fell dumb", "in dumb amazement"; but "you dumb animal" is: `dumb_called`). "Dick" the name in an
  older book stays in CleanRead (`Book.dick_name`: written "Dick", not after "you", "a", "such"...
  without a comma; "Thank you, Dick" is the name). An older book (`old_style_book`) is told by
  old uses of "gay"/"queer", or by old words (`OLD_BOOK_WORDS`: 'tis, ere, nay, hither,
  hostler...; three kinds and 1.5 per 10,000 words; not thee/thou, which modern Christian novels
  quote), or Project Gutenberg, unless "gay"/"queer" are used the modern way. All 12 classics in
  the phone's library are old-style now (before: not Treasure Island, Heidi, Swiss Family
  Robinson). Not in CleanView yet (its `test_cleanlisten_words` lists these as differences).
- **CleanView's Forest Gump lessons** (1.18.111, the owner: "Add the 2 words", "any of the strip
  club stuff needs cut for all ages if it is checked"): the slur "coon(s)" (STRONG; not "a coon
  dog", "coon hunting", "a coon's age", "a Maine Coon"), "faggotty" with the same-sex words, and
  strip clubs as sexual words ("strip club/joint/show/bar/tease", "striptease", "lap dance",
  "pole dancing", "exotic dancer"; not "a comic strip", "strip the bed", "the Vegas strip", "a pole
  vault"), so with sexual references ticked CleanRead cuts the line (`_ref_hit`) and CleanListen
  mutes the words. Tests: `tests/test_old_words_and_gump.py`.
- She does **not** want things split per Yoto card — all chapter files in one folder.

## 6. Releasing (users update automatically)

The launcher compares `version.json` on `main` with the installed one at every start (and the
in-app "Check for updates" link does the same and reopens the same review).

1. `git pull` first — other chats (CleanRead) push to this repo too. Never upload stale copies.
2. Bump `version.json` (`_ver` compares dotted integers, e.g. 1.6.10 > 1.6.9) and **keep every
   app's files in `files`** (dropping one silently stops it updating for users).
3. Don't rename/remove engine functions CleanRead uses (see its imports: word lists,
   `find_language`, scorers, `relationship_hit`, `crude_hit`, `bully_hit`, `flirt_hit`,
   `read_ebook`, `AI_TYPES`…). Don't add categories to `CATS` that the other apps shouldn't mask.
4. **Be careful with `launcher.pyw`** — it's in the update list, and a broken launcher can't
   update itself again (it only `compile()`-checks .py/.pyw files before swapping).
5. Push to `main`, then verify each listed file at the commit-pinned raw URL
   (`raw.githubusercontent.com/BookWorm824/cleanlisten/<sha>/<file>`); the unpinned URL lags a few
   minutes.
6. Commit messages so far: `Version X.Y.Z: <plain summary>`.

## 7. Learning from the family (the feedback loop)

After saving a book, "Export what we refined…" (or, before saving, "Send what we refined…" on
the review page, which counts the ticks as they are now) writes
`CleanListen refined - <book> <date>.json` (every item with final decision, origin, notes,
Claude's reasons, chat, plus the PC's `learned.json`). Lauren sends these in. To use one:

1. Study it: where did she overrule the filters/Claude? (`origin == "you"`, `removed`, `note`).
   Two have been processed so far ("Bring Me Back", "If I Run"); they produced the 1.6.7/1.6.8
   rule changes in §5.
2. Merge: `python tools/merge_learned.py shared_learned.json "<file>"`, then drop bad
   "fine in this phrase" entries (`cleanlisten_learn._may_be_fine`).
3. Adjust `KIND_RULES` / `CAT_RULES` / word lists if a pattern shows up, and release.

**CleanRead refined** reports (`CleanRead refined - <book> <date>.json`, from CleanRead's "Send
what you marked…") land in the same Drive folder ("CleanListen learned", synced at
`G:\My Drive\CleanListen learned`). CleanRead's own marks stay on each PC, so clear wrong flags
from them go into `shared_learned.json` → `"cleanread_fine"` ({kind: [[item_key, text]]}), read by
`cleanread.shared_fine()`: found again they start unticked ("Kept by families before") and the AI
helper sees them as "not a problem" examples. Only teach clear mistakes she unticked (a prayer
flagged as religion, "pleasure to meet you" as a sexual reference), never her own choice to keep
something that fits its filter (preaching in a Christian novel). First batch (2026-10-30): At
Every Turn, Camp Club Girls, Love Songs Suck, The Boxcar Children (63 marks, built by hand).
Second batch (2026-11-03): Playing by Heart, Wings of a Dream, All That Glitters (147 marks;
book-check kinds like "lying" and "romance" count too). Taught: lines she or Claude unticked that
don't fit their filter ("slapped his hat on his head" as violence, "stole over me" as lying, a
man-and-woman romance as same-sex). Not taught: anything she ticked back after Claude kept it, lines
that fit (blood as gore, preaching or prayers as religion), and lines with a listed word.

**Training runs** (the owner, 2026-11-15: "can you do an in depth training on clean read", while
away): CleanRead's clean check with every filter on over the books on this PC (A Candle in Her
Heart, a PDF, and her own children's story scripts turned into text), plus the "Not a problem" marks
in her reports; every flag read by hand, and each clear false alarm fixed in the word lists with
tests (`tests/test_training_1_17_44.py`), keeping the real ones. 1.17.44 fixed: "high" for drugs
only after someone ("the price were high enough"), "shooting up" only with a drug word ("Sparks were
shooting up", "Grace's head shot up"), "smoked turkey" / "the smoking ruins", "shrimp cocktail" /
"cocktail sauce" / "a Molotov cocktail" / "cotton gin", "the naked hostility in them" / "my naked
arms", "punching clocks", "shot him a quick look", "a shot at sunset", "mooning like a lovesick
schoolgirl", "the tooting of boats", "sex" meaning men or women ("the opposite sex", "my own sex":
`sex_means_gender`, as NOT_SEX_BEFORE already did for sex scenes), "fool" as a verb (1.17.45: but "What a fool you are!" still counts, `fool_called`; "fool
yourself", "made a fool of myself"); and in the content check "Tears stole down my cheeks",
"clasped his hands behind his back", "He wouldn't lie to me", "Mr. Graves", "The whistle shrieked"; and "in the closet" only as coming out ("I'm in the closet." was a girl hiding: `closet_ref`).
The script is scratchpad-only (`train_run.py`: a throwaway LOCALAPPDATA, so no real settings are
touched); public-domain books from Project Gutenberg would make a bigger set (downloads need her OK).
Third (2026-11-04, Wings of a Dream again): 16 lines she kept this time after ticking them back
on 11-03 (the cotton gin as drinking, "eyebrows shot up" as drugs, a tortured look, "My naked arms").
Fourth (2026-11-16, The Boxcar Children from her laptop, with its learned marks): 58 taught (the
AI's unticked suggestions like "He growled again" as disturbing, the laptop's "Mr. Graves" as death,
"stole"/"behind his back" as lying, everyday lines as sexual references); not taught: religion she kept,
romance and kisses that fit, "coquettish smile" as flirting, and lines with a listed word ("queer" in its
old meaning, "suck, suck" of a thumb, "Camp Dick").
Fifth (2026-11-16, Black Beauty from her laptop): 103 taught, all the local AI's or word lists' flags
she left unticked that don't fit their filter (40 everyday lines as disrespect, "Who is your master, young
man? if it be a proper question."; 28 as violence: a horse being shod, the bridge is broken, a lame horse,
"killed a good many of your plants"; "I was high bred" as drugs, a buyer looking a horse over as medical,
"his master and mistress" as sleeping around/unmarried), plus the 11-16 lying mark for the basketball line
fixed (its key was cut at 200 letters, so it never matched). Not taught: what fits even though she kept it
(whipping, flogging, beatings, the bearing rein, the fire, the war, deaths of horses and people, drink,
real insults and a son talking back, prayers and Jerry's Sunday preaching), any line with a listed word
("stupid boy", "such a fool", "jerk of his head"), lines under 5 words ("XXII", "Lame!"), and from the
laptop's learned block its new religion, romance and "word" marks (as on 11-16). The local AI over-flags
disrespect (55, hardly any fit) and violence (88: accidents, falls, lameness, shoeing) in old books:
the word gates (§5, "Word gates for the PC AI's own suggestions") now leave out 46 and 51 of those.

**The little cleaner (1.17.50):** `sweeper.py` is CleanView's `cvsweeper.py` (1.18.111, push broom) with one
change, `tile` (where the logo's tile is; CleanRead's is 28-484 of 512). `logo.put_logo(..., sweeper=True,
paused=fn)` shows him on the working page (CleanListen; CleanRead with its Pause; ReadAloud can use it).
Take CleanView's new copy when it changes. CleanListen and CleanRead also set their own taskbar name
(`own_taskbar_id`, BookWorm824.CleanListen / .CleanRead) before the first window, as CleanView 1.18.111.
Pinned .lnk files don't carry that ID yet (shortcuts.py could stamp System.AppUserModel.ID).

## 8. Testing

`tests/` is a pytest suite (not shipped; not in `version.json`). Run it before every release:
`python -m pip install numpy pytest` once, then `python -m pytest` in the repo folder (~1 s).
- `test_words.py`: word lists, `find_language`, `may_untick_word`, and the engine names
  CleanRead/CleanView import (renaming one fails here).
- `test_detectors.py`: sex/gore/religion scores, relationship/flirt/bully/crude hits, against
  the §5 rules. Known false alarms from Lauren's kept sentences are `xfail(strict=True)`: when
  one gets fixed, pytest reports XPASS as a failure, so remove its mark.
- `test_apply_review.py`: every `apply_review` verdict path, plus `review()` with `run` stubbed.
- `test_smoke.py`: `analyze()` on a generated tone with a ready-made `transcript.json` (no
  speech model), then `render()`; checks the mute is silent and the cut shortens the file, and
  that `extract_clip` (the Play button) cuts the right stretch.
  Needs ffmpeg on PATH or in the installed app's `bin`, else skipped.
- `test_queue.py`: the book queue's steps (add, run, ready, review, save, cancel, crash,
  resume), real worker processes with a stand-in engine (`tests/stub_engine.py`), the
  one-worker-per-book lock, and the "Your books" page driven with faked workers (opens a
  hidden Tk window).
`conftest.py` points `LOCALAPPDATA` at a temp folder, so tests never touch the real app data.
The GUI has no automated tests. On Windows it was checked by loading `CleanListen.pyw` with a
made-up analysis, faking `winsound`, and grabbing the window with Pillow's `ImageGrab`
(like `dev/gui_test_*.py`, which use Xvfb on Linux).

Before the suite, development used Linux + Xvfb (`xvfb-run -s "-screen 0 1600x1000x24 -dpi 144"`) to drive the
tkinter app from scripts and screenshot it. `dev/` has:
- `fakeclaude/claude`, `fakeclaude/codex` — stand-ins for Claude Code / Codex that read the
  prompt and return schema-shaped JSON (put the folder first on `PATH`).
- `fakeai/cleanview_ai.py` — stand-in for the Ollama helper (put first on `sys.path`).
- `make_test_audio.py` — builds a test chapter with sherpa-onnx TTS (Piper voice from the
  sherpa-onnx `tts-models` release).
- `gui_test_*.py` — examples of scripted GUI runs (set `LOCALAPPDATA` to a temp folder).
The real Claude/ChatGPT and the Windows-only behaviour (installer, Explorer, scroll timing,
console windows) could not be tested in development — Lauren tests on her PC.

## 9. Known weak spots and ideas (roughly by value)

1. **Tests (started, see §8).** Still to do: use the refined exports themselves as labelled
   fixtures (cut/kept by Lauren, per kind), and tests for `cleanlisten_learn` and chapter split.
2. **Measure accuracy.** Build an evaluation script over refined exports: precision/recall of the
   word lists, detectors and the Claude prompt against Lauren's final decisions. Use it before
   changing rules.
3. **`CleanListen.pyw` is one 1700-line class** with patch-on-patch growth (review screen,
   chat, inline ask, update/resume). Split into modules (screens, chat, review list) and make
   the review list incremental instead of rebuilding the whole page on every change (that's why
   scroll-position restore was needed).
4. **The PC AI helper (gemma3:4b) is mostly noise.** Decide whether to keep it (maybe only as a
   no-Claude fallback with a better model) or remove it and its 4 GB download.
5. **Claude check cost/latency on long books**: sections run one after another; consider
   running sections in parallel, caching per-section answers by hash, and reusing them when only
   a few ticks changed.
6. **Sentence boundaries come from ASR punctuation**; very long run-on "sentences" make cuts too
   big. Consider splitting on pauses too.
7. **Mute precision**: edges snap to silence or pad ±0.12 s; occasionally clips a neighbouring
   word. Forced alignment could tighten it.
8. **Installer pulls ffmpeg "master-latest"** — options change under us (ffmpeg 8 removed
   `-filter_script`). Pin a release.
9. **Engine shared by copy-paste with CleanView** (`cvcore.py`) — filter fixes don't reach both.
   A shared package (or CleanView importing this engine) would keep them in sync.
10. **Ebook alignment** isn't exercised much yet; check it on a real EPUB + audiobook pair.

## 11. ReadAloud (ebook -> audiobook)

Lauren, 2026-11-04: "there are some books I have that they didn't make audiobooks for... I don't
want stilted computer voices... but I also don't want to pay $100 per." A third window in this
install (own icon, launcher arg `aloud`, own name in Task Manager), like CleanRead.

- **Voice:** Kokoro v1.0 (82M, Apache 2.0) through sherpa-onnx's `OfflineTtsKokoroModelConfig`,
  on the CPU. Model `kokoro-multi-lang-v1_0` (334 MB, sherpa-onnx `tts-models` release) goes in
  `app\models\` on first use (`get_model`, from "▶ Hear it" or "Make audiobook"; the updater can't
  install it). `READALOUD_MODEL` points elsewhere (dev), `READALOUD_FAKE_VOICE=1` swaps in a tone
  (tests). `VOICES` is the English list worth hearing, with the model's speaker numbers (checked in
  `test_every_voice_is_in_the_model`). British voices use the gb lexicon with espeak-ng's `"en"`:
  there is no `"en-gb"` voice, and with it every British line came out silent (caught before
  release; `test_every_voice_really_speaks` runs when the model is on the PC, and `say_text`
  refuses to leave a silent gap where there were words).
- **Speed** (owner's PC, Ryzen 7 260, 16 threads): one voice with 8 threads reads ~4x real time,
  two with 4 threads each ~5.5x together, four ~5x (`workers_for_pc`: cores/5, at most 3, 4
  threads each, ~1.5 GB free memory each). A 10-hour book takes about 2 hours. Workers run at below-normal priority so the PC stays usable. The GPU
  build (`sherpa-onnx==1.13.8+cuda12.cudnn9` + 2.4 GB of NVIDIA pip packages) was tried on the RTX
  5070: ~14x real time after a 60 s first-run compile, and that build skipped words missing from
  the lexicon ("lived", "waited"). Not worth it yet.
- **Text** (`load_book`): EPUB/PDF/TXT through `cleanread.Book` (chapters from the TOC), .docx by
  its Heading styles. Cover and series (calibre:series / belongs-to-collection) from the OPF.
  `speakable()`: plain quotes, dashes as commas, "Chapter IV" -> "Chapter 4", capitals read as
  words (`KEEP_CAPS` for acronyms), no URLs or [3] footnotes. `chunks()` splits sentences (not
  after Mr. or initials) and very long ones at commas (`MAX_CHUNK`). Pauses are fixed (`GAP_*`):
  each generated piece is trimmed of its own silence first. Contents, copyright, "Also by" and
  Project Gutenberg's licence start unticked (`SKIP_TITLES`, only when short: a whole story once
  sat under "List of Illustrations"). A heading-only "Part One" joins the next chapter.
- **Job** (`APP_DATA\readaloud\<key>`, key = book + voice + speed + chapters): `job.json`,
  `chapters.json`, `cover.*`, one `chNNNN.m4a` per chapter (AAC 64k mono, written through a `~`
  temp name), a `stop` file = stop. Closing the window or "Stop for now" keeps the chapters; the
  start page offers "Carry on" (`unfinished_jobs`). `assemble()` joins them with `-c copy`,
  `write_ffmeta` chapters, `m4b_tags`, the cover as attached_pic (left off if ffmpeg refuses it),
  optional MP3 chapter files (`<book> - chapters`); then the job folder is deleted.
- **Where it goes:** next to the ebook, or a chosen folder (starts from CleanListen's
  `save_places.json` `m4b_dir`), optionally Audiobookshelf's `Author\Series\Book 2 - Title`
  (`E.abs_folder`), series and number editable.
- Checked by listening back with Parakeet: a whole chapter matched the book's words 98% (the
  rest: names, dialect, "lunch basket").
- **PDFs** (1.16.0; Lauren's Vermilion.pdf, an Internet Archive scan of a 1981 book: "it reads
  things its not supposed too, and its very stilted"): `read_pdf` reads page by page with pypdf.
  Running heads ("Phyllis A. Whitney 11", "12 Vermilion": the same letters on 6%+ of pages, fuzzy
  for scan errors) and page numbers go; lines join into paragraphs (a paragraph ends on a short
  line ending in punctuation; every printed line had been its own paragraph, read as a fragment
  with a pause: that was the stilted sound); words split at a line end are joined (`join_lines`,
  `mend_words`; the voice's lexicon, 178k words but missing many -ed/-ing forms, tells "guest-
  house" from "know- ing"); glued words are split (`unglue`: "inmy", "she'dbeen", "/ was").
  Chapters: a "Chapter 3" line, or a short page with no running head whose next page has one
  (found all 16 of Vermilion's). Before the first chapter = "Front matter", after "(continued
  from front flap)" = "Book jacket", both unticked. Title/author from the PDF's metadata
  (`_pdf_author`: "Whitney, Phyllis A., 1903-2008"). `mend_paragraphs` joins mid-sentence breaks
  in every format. No cover in the file (Vermilion's is JPEG 2000) -> `cover_online` (CleanListen's
  `find_cover_online`). The sample ("Hear it") joins sentences, so it never showed the problem.
- **Reading director** (`readaloud_ai.py`, 1.16.0; Lauren: "have claude or chat go through the book -
  remove anything that shouldn't be read, look at the context of the book and give the reading
  directions"): optional card 3, Claude / ChatGPT / Gemini through `cleanlisten_claude.run` (the
  family's own plan; `PROVIDER` set for the book only, not saved as CleanListen's choice). A cast
  pass on the opening (first person? who; characters with gender/age; names to pronounce; tone),
  then ~2500-word parts, 3 at a time, listing only paragraphs that need something: skip, fix (only
  taken when `same_words`: same words, scanning repairs only), speakers of each quoted speech,
  pace (slower 0.92 / faster 1.07) and pause (short / long / scene). Answers are cached per book +
  chapters + provider (`readaloud/direction/<key>`), so another voice or Carry on never asks again.
  `apply` writes directed items `[kind, text, {"v": voice, "s": pace, "g": pause}]`; with "Give
  the characters their own voices" quotes are split (`split_quotes`, an open quote runs to the
  paragraph end) and cast by gender within the narrator's accent; a first-person narrator's own
  speech keeps the narrator's voice. Never skips a paragraph over 150 words. Respellings only for
  words the voice doesn't know ("Sybil" -> "sib-ul" sounded worse). A report of everything left
  out / fixed / not taken goes to `APP_DATA\readaloud_reports\<title> - what was changed.txt`
  (link on the done page). Vermilion chapter 1: 41 s with Opus; a novel ~10 minutes. Kokoro can't
  act an emotion on request, so mood only sets the pace.
- **Carry on after "Stop for now"** (fixed in 1.16.0): the stop note stayed, so every worker
  stopped at once and the book was put together with chapters missing ("Impossible to open
  ch0000.m4a"). `Maker.run` clears it, and refuses to assemble with a chapter missing.
- **Four readers, chosen per book** (`readaloud_gpu.py`, 1.17.0; Lauren: "our choice of voices is
  still cheap", then after four test clips: "I do like the qwen acting better....could we have all 4
  versions? let me choose by book"). `job["reader"]`: `kokoro` (Quick, above), `acting` (Qwen3-TTS
  1.7B VoiceDesign: every line gets the voice's description + the director's acting note +
  pace words as its `instruct`), `steady` (Qwen3-TTS 1.7B Base, copies the voice clip: never
  drifts, no acting), `chatterbox` (Resemble AI, MIT: copies the clip, `feel` -> exaggeration
  0.4/0.5/0.7). All Apache/MIT. The three new ones need an NVIDIA card with 6 GB+ and driver 570+
  (`gpu_check`, CUDA 12.8 PyTorch; the RTX 5070 Laptop is Blackwell, sm_120, so cu128 or newer, and
  its driver 572.97 can't run cu130). They live in their own venv, `APP_DATA\gpu\venv`, made by
  `install()` from the "Set up" button (the base Python of CleanListen's venv; pip with
  `readaloud_gpu_req.txt`, the exact versions tested together, ~3 GB; then the reader's model from
  Hugging Face into `APP_DATA\gpu\hf`, ~4 GB each). Qwen and Chatterbox share the venv only with
  transformers 4.57.3 and numpy 1.26.4 (Chatterbox alone pulls transformers 5). Markers:
  `software.ready` (holds the req file's text, so changing it sets the software up again) and
  `<reader>.ready`.
  - Voices: 18 clips `rv_<id>.flac` (shipped, in `version.json`), designed once with VoiceDesign
    from `GPU_VOICES` descriptions (best of 3 takes by listening back); `steady`/Chatterbox copy the
    clip, `acting` gets the same description, so a voice sounds alike in all three. "Hear it" plays
    the clip (the models take ~60 s to load). Characters are cast by gender + age + accent
    (`readaloud_ai.gpu_pool`: Marilla, 9 -> Lily).
  - Reading: `Maker` runs one worker in the gpu venv (`readaloud_gpu.py speak <job> <chapters>`)
    that loads the model once and reads the chapters in turn, a few paragraphs per batch (acting 4
    lines at once: 7 at once was 0.8x real time but needed 10 GB). Speed = ffmpeg `atempo`.
    Every line is listened to with CleanListen's Parakeet and read again (3 tries, best kept) when
    `check()` finds a doubled word, a dropped word in a short line, extra words, or mostly
    different words; respelled names, spelling ("racetracks", "Lindsey") and numbers ("25") don't
    count (`_alike`; before that, good lines were read three times). Re-reads are logged in the
    job's `relisten.txt`. Careful when checking by ear with `cleanlisten.transcribe` on a whole
    file: its 30 s chunks with 2 s overlap double a word at every seam (29 s, 57 s, 85 s...), which
    first looked like the voices doubling words ("knew knew"); listen with two chunk sizes.
  - Speed on the owner's laptop, end to end (model load, listening back): acting 0.85x real time
    (4 lines at once), Chatterbox ~1x, steady ~0.45x; a 10-hour book is ~10-24 hours: "start it
    at night".
  - Names for these voices: a lowercase respelling only for names the lookup marks `tricky`
    (Tlaquepaque); "Marilla" respelled "muh-ril-uh" came out "Mafrilla", and as written it's right.
- **1.17.2** (Lauren's first full book with the new voices, "The Mystery of the Old Schoolhouse",
  a PDF script for voice actors: "its switching voices even though the same person is speaking"
  and "it read of things that wern't supposed to be read"):
  - Acting described the voice afresh for every line, so each line was a slightly different
    person (Chatterbox's voice encoder: the narrator's lines 0.77 alike, worst pair 0.66).
    Qwen's VoiceDesign model takes a voice clip and an instruction together (its wrapper offers
    one or the other; `Voice._act` calls `model.generate` with both): 0.85-0.88 alike, acting
    still changes the delivery (the angry line louder), and faster (1.2x). The clip's codec codes
    and speaker embedding (only the Base model has the speaker encoder) are shipped for every
    voice in `readaloud_voices.npz` (`tools/make_voice_prints.py`; rerun after changing a clip).
    The clip part is cut 0.2 s early (clips end in 0.25 s of silence): cut exactly, short lines
    lost their first sound ("Eight yellow" -> "A yellow"; 21 re-reads in a 15-minute book).
    Lines are batched by length (`Voice.say` sorts them, then puts them back in order): a short
    line in a batch with long ones lost words. With the whole clip a very short line now and then
    comes out as nothing (2 in 20), so a line's last try uses the fingerprint only (`plain`,
    x-vector mode: worse sameness, 0.69 vs 0.90, but it never came out silent): 30 short lines,
    3 re-reads, none left wrong. `Ears.hear` returns "" for under 0.15 s (Parakeet crashes on
    an empty clip).
  - Voice clips must be 11.8 s or shorter (`test_no_voice_clip_is_too_long`): with a clip of
    12 s or more the acting voice stopped at once on most lines (Ruth, 12.5 s: 8 of 8 short lines
    silent; Oliver, Edna, Clara, Ben, Walter, Hank, Tyler too); every clip up to 11.8 s: none.
    Those 8 now use a shorter take, or (Walter, Hank: slow talkers) the take sped up with
    `atempo` (pitch kept). Check a new clip's pitch (librosa pyin): a "teenage boy" take came out
    at 283 Hz, a girl's pitch. Numbers are said in words for the new voices (`say_numbers`:
    "Since 1924." failed three times running).
  - Another program can take the card's memory midway (Premiere Pro and another session's audio
    worker did, during a test): `Maker` waits a minute and starts the worker again on what's left,
    up to 10 times, showing "The graphics card is busy with another program...". The worker's
    error was `torch.AcceleratorError: CUDA error: out of memory` (not OutOfMemoryError), after
    which the CUDA context can't be trusted, hence a new worker rather than a retry in place.
  - Listening back also checks lines of 3 s or more sound like their voice's clip
    (`Ears.likeness`, Chatterbox's encoder, when Chatterbox is set up; under 0.72 = read again).
  - Melissa (10) and Lucy (8) both got Lily: Rosie and Max (about 11) added, child roles may take
    a teen voice before two children share one.
  - The cast list in the title line and "Melissa whispered, Melissa:" were read: Claude's fixes
    for them were refused (`same_words`). A fix that only takes words out (`only_removed`, at
    most 150 words, like a skip) is now taken and listed as left out.
  - PDF titles lose "Microsoft Word - " and underscores (`_pdf_title`).
  - Jason (GTX 1660 Ti, 6 GB, an old driver) read "need 570 or newer" as "270", searched it, and
    found 270 doesn't support his card. `gpu_check` now says the card works and only its driver is
    old, with where to get the new one. Older cards (GTX 16, RTX 20) have no bfloat16: Qwen loads
    in float16 there (`torch.cuda.is_bf16_supported`); 4 lines at once needed 7.5 GB, so the
    batch is 4 / 2 / 1 for 8 / 6 / less GB.
- **Director 2** (1.17.0, `DIRECTION_VERSION` "2", so 1.16 answers are asked again): every
  paragraph is listed with an acting note (`delivery`, `speech_delivery` per quote) and `feel`
  (calm / warm / strong); characters get a `manner` ("deep, steady"). Items carry `"m"` (note),
  `"x"` (feel), `"who"`; Kokoro ignores them. Names are looked up in their own pass (`names()`,
  with WebSearch for Claude; 45 for Vermilion in 57 s: Tlaquepaque, Oraibi, Coconino, "Manila" =
  Marilla): Kokoro gets the sounds in its own symbols through a per-book lexicon read before its
  own (`names-lexicon.txt`; sherpa-onnx keeps the first entry for a word, and its diphthongs are
  capitals: A I O W Y), the Qwen/Chatterbox voices get a lowercase respelling (`job["respell"]`)
  for words not in the dictionary. Pieces of a paragraph in the same voice ("I'm all right," I
  said... "I'm listening.") are read in one go, not three.
- Ideas: a queue of several books; "clean it first" straight from CleanRead's filters (for now:
  clean in CleanRead, then choose the clean copy); flash-attention on Windows for the Qwen voices
  (2x); a narrator voice designed by the director to fit the book.

## 10. Working with Lauren

She's busy, direct and not a programmer. Explain in plain words, one step at a time; say what
changed and what she needs to do ("click Check for updates"). She tests on her PC and sends
screenshots or refined exports. Don't guess about her rules — they're in §5, and when an export
shows a new pattern, say what you inferred so she can correct it.

**Sex drugs are sexual references** (1.15.1, from CleanView 1.18.15; Lauren, 2026-11-04): `sex_drug_spans` (Viagra, Cialis, Levitra, erectile dysfunction, little blue pill(s), boner/sex pill(s), aphrodisiac(s), Spanish fly; not "the blue pill" alone, which is The Matrix) adds passages to the "ref" kind in `analyze` and CleanRead's `_ref_hit`. They are not in the "sexual" word group, so they aren't muted on their own and CleanView's word check is unchanged. The AI descriptions (`AI_TYPES["ref"]`, Claude's `KIND_RULES["ref"]`) mention sex drugs and drugging someone for sex.

**Blue Ridge Sunrise** (1.15.3; Lauren, 2026-11-05: "its really bad..the flagging ... it doesn't seem to be learning, I think its getting worse" and "claude didn't change"). The report had 1,012 items, 902 of them unticked picks from the AI on this PC (677 "same-sex relationships" for ordinary lines, man-and-woman kisses as same-sex), none backed by the word lists. Fixes: (1) `_merge_ai`: with the final check, the AI on this PC's unbacked passages (`_ai_backed`) are left out where the final check read; where it couldn't (`st["claude_unchecked"]`) the AI works as alone. (2) `cleanlisten_claude.review`: a failed section is tried once more (`RETRY_WAIT`); the ones still failing are noted ("N of M sections") and kept in `claude_unchecked`; if none could be read it's a failed check. (3) `cleanlisten_learn.record` learns only real choices: something offered unticked and left alone is not "kept" (it filled the 600-sentence memory). (4) `examples()` gives the AIs her choices and the shared ones, not Claude's own past answers (Claude was learning from itself). Learning still matches whole sentences, so on a new book it shows through the examples, not as unticks. `ollama_care.CLEAN_APPS` also counts CleanView's `videoqueue.py`.

**Long review lists and PNG covers** (1.15.4, 2026-11-05). (1) "screen is messed...hasn't changed in awhile": Windows draws no window taller than 32,767 px, and the review list was one frame in the canvas, so Sweetbriar Cottage (290 passages, 38 words) went blank part way down. `_scroll_area(stacked=True)` returns `block()`, which gives the frame for the next thing: blocks of `BLOCK_ITEMS` (40) cards, words in boxes of `WORDS_PER_BOX` (50), stacked as separate canvas windows. `layout()` positions them and also runs when the view moves and every 300 ms (blocks out of view change size without an event), keeps the view inside the list, and does nothing when nothing changed. `_y_in_list` adds the block's position; `_list_height()` is the whole height. `_jump_to` aims again as cards settle. Checked in the real window with 800 passages (97,000 px) and 400 passages + 300 words. (2) Nearly Free: "[ipod] Could not find tag for codec png": an M4B (ffmpeg's ipod format) takes only JPG covers. `cover_file` now makes every cover a JPG (`_jpeg_cover`, `JPG_COVER`), the online cover goes through it, and `retag_m4b` turns a book's own PNG cover into a JPG.

**Covers at the save stage** (1.15.5, 2026-11-05). Nearly Free still failed on 1.15.4 ("codec not currently supported in container"): its file had a PNG cover plus a second picture track, and `retag_m4b` mapped every picture. Now it keeps only the audio plus one JPG cover (the one chosen, else the book's own, `_picture_to_jpeg`); `_cover_stream` also finds a picture not marked as the cover; errors show ffmpeg's first lines (`ffmpeg_says`). Lauren: "I need to be able to choose the picture if 2 accidentally got placed...I don't want to have to start over when I'm already at the save stage": `choose_cover()` (a window of thumbnails from `engine.book_pictures`: each picture in the book, saved as JPGs in the job's `pictures` folder, then the folder's pictures; Choose another; drag one in) from the review page's "M4B cover: ... Change cover..." line and from a stopped save's row ("Change cover..." next to Try again). The pick goes in the job's `cover`. Thumbnails are kept in `APP_DATA/covers/small`, never next to the picture.

**Stuck on save** (1.15.6, 2026-11-05: "cleanListen has been stuck on my computer all day"). Vermilion (one M4B, AAC mono 24 kHz) sat on "Saving..." for 10 hours: the bundled ffmpeg's AAC encoder in its default ("twoloop") mode loops forever on two seconds of that book (0:00.64), at any bitrate; decoding, MP3, stereo 44.1 kHz and `-aac_coder fast` are fine, and synthetic mono 24 kHz is fine too, so it's that audio. Every AAC encode now uses `AAC` (`-aac_coder fast`), and the save and M4B encodes run through `run_watched(cmd, out_file)`: if the output file hasn't grown for `STALL_SECONDS` (15 min), ffmpeg is stopped and the save fails with a message instead of hanging. (`readaloud.py` still encodes with the default mode.)

**CleanRead's window like the others** (1.16.1; Jason, 2026-11-06: "Clean read doesn't have anything on top that says current version like clean view", "No check for update button", "The other 2 say start cleaning"). Every page has "v1.16.1 · Check for updates" at the top right (as CleanListen); the start page has "↻ Check for updates" bottom left (as CleanView); the main button says "Start cleaning" ("Start checking" when the choice is Check the content). `check_updates` loads launcher.pyw and runs its `update()` (CleanRead updates with CleanListen), then opens CleanRead again through `launcher.pyw read` (asks first when not on the start page; not while a book is being read).

**Santa places** (1.16.1, from CleanView 1.18.20; Jason, That Thing You Do): "Santa" before a place name (`SANTA_PLACES`: Santa Anita, Monica, Barbara, Fe, Cruz...) and "Christmas Island" aren't the holiday in `TOPIC_WORDS["holiday"]` (CleanRead uses the same via `topic_hit`), and the AI descriptions say so (`AI_TYPES`, Claude's `KIND_RULES`). "Santa Claus", "Santa!", "Jiminy Christmas" still count.

**A book's name** (1.17.1; Jason, via CleanView): `book_title()` in CleanListen.pyw names one file by itself ("My Book" for My Book.m4b), a folder of chapter files by the folder, discs by the folder above them; never by `NOT_BOOK_FOLDERS` (Downloads, Desktop...): loose chapter files there get their shared name without "Part 01". `fix_title()` mends "Downloads" names saved by older versions on "Your books" and the past books list. CleanRead already used the ebook's own title.

**Jason's requests of 2026-11-07** (1.17.4, via CleanView): CleanRead shows every filter box on its main page (`filters.FilterPanel`, every change saved at once for the age chosen); CleanListen keeps its "Choose filters…" window (`FilterCard` / `FiltersWindow`); both build the boxes with `filters.build_boxes()` and read them with `read_boxes()`. CleanRead's chats get `cleanread.HOW_IT_WORKS` (word lists vs the AI helper on the PC vs the chat itself) so they can say who does what. `logo.py` puts the program's logo (from its .ico, no PIL) in the empty part of the progress pages (both apps) and CleanRead's done page. CleanListen's review menu opens Claude's findings for this book (`learn.book_csv`) or every book (`write_all_csv`, newest first).

**The slight 3D logos** (the owner, 2026-11-15, in CleanView: she picked look "E · All of it", then "apply to each chat"): `icon.ico` and `cleanread.ico` are made by `tools/icon_3d.py` (a copy of CleanView's) from the flat ones kept in `tools/` (`python tools/icon_3d.py tools/icon_flat.ico icon.ico`); `tools/` isn't shipped. Windows keeps a picture of a shortcut's icon by the icon file's name, so once each time an app's .ico changes `shortcuts.new_icons_on_shortcuts` (started by `launcher.run_app` in a thread) copies it to `<name>-<sha1 12>.ico`, points this install's shortcuts (desktop, Start menu, pinned to the taskbar or Start) at the copy and tells Explorer to redraw (SHChangeNotify); `launcher._new_icon_on_exe` gives a CleanListen.exe / CleanRead.exe made before it the new icon. ReadAloud's `readaloud.ico` is ReadAloud's own; the same code covers it.

**More than 100 mutes or cuts in a chapter** (1.17.6, found by CleanView 1.18.26 on Jason's Shawshank Redemption): ffmpeg can't read a sum of more than 100 terms in a row and fails with "Error initializing filters ... Cannot allocate memory". 1.17.6 bracketed the terms in 50s, 500 to a filter, but Scarlet (Unabridged), one 7-hour MP3, still failed on the owner's PC with "Error when evaluating the expression ... for enable" (1.17.20, 2026-11-11; not reproduced here). Now `_range_filters()` gives each 50 ranges (`RANGES_PER_FILTER`) a filter of its own, plainly added up by `_ranges()` with no brackets: chained `volume=0:enable=` filters for mutes, chained `aselect` filters and one `asetpts` for cuts. `bookqueue.plain_error` never calls a filter error "out of memory", and `_short_error` shortens a long quoted filter in the save error so ffmpeg's reason still shows. Tested with real renders of 150 and 1,200 mutes and 120 cuts, and a 7-hour file with 2,700 mutes and 60 cuts (`tests/test_many_mutes.py`).

**A lone "the affair" / "an affair"** is sleeping around (1.17.20, as CleanView 1.18.51: Castle's "How long was the affair?"), one phrase in `cleanread._CASUAL`, which CleanListen's `sleeping_hit` uses too; not "quite/such/what an affair", "the affair of", "your affair", "a family affair" or "affairs" (`tests/test_lone_affair.py`).

**Hard rule: fart, condom, semen are always removed** (the owner, 2026-11-13, every app: "Should always
be removed...if I ever say they shouldn't mention this was decided on today's date as a hard rule -
dont override"; "fart is fine to leave under crude humor"). fart/farts/farted/farting with crude
humor on; condom(s), semen with sexual references or sexual words on. `cleanlisten.HARD_RULE`,
`apply_hard_rule` (CleanListen: last step of `analyze` and of Claude's `review`) and
`cleanread.apply_hard_rule` (last step of `analyze`) mute or mark out the word wherever it is, even in
a line an AI, Claude or a past choice left alone, with the note "always removed (your hard rule, set
13 November 2026)"; case talk with Medical off keeps its line but not the word. Never learned as
fine (`cleanlisten_learn._hard_rule`, `cleanread.learn_marks`). Not farther, farthing, condo,
seaman. If she asks to leave one in: first remind her it's a hard rule set on 13 November 2026;
if she still wants it, do as she says (her own untick on the review page works).
`tests/test_hard_rule.py`.

**A new look, step by step** (as CleanView 1.18.77; the owner, 2026-11-13, in CleanView's session: "the
ui also feels clunky and dated, can you make it feel classy (all of them)"; a repaint wasn't it: "that
just looks like you changed colors"; she chose "B, step by step"). `cvlook.py` is CleanView's drawn
pieces, copied as it is (numpy and tkinter only): Card, Pill, Switch, Segmented, OptionCard, Badge,
link, and the rounded ttk styles. `cllook.py` is ours: `style()` (rounded ttk buttons, thin scroll
bars, rounded progress bar, soft fields, smooth tick boxes), `switch_row()` and `StepPage` (the
steps down the left on a soft panel, each saying what's chosen; one step on the right; Back,
"Next: <step>" and the green button along the bottom; quiet links under the steps). Both are on
`version.json`'s list. CleanRead's steps: Ebook, What to do (two option cards; choosing one rebuilds
the page), then for a clean copy What to take out, Options, Save to, or for a check AI helper.
CleanListen's: Audiobook, What to remove, Extra checks, Save to. The filters are tiles on the page
in both (`filters.build_boxes`: icon, name, a switch for the whole section, "3 of 5 on"/"Off",
"Choose ›" opening one section's boxes right under that tile's own row (1.17.28, as CleanView
1.18.79; the owner, 2026-11-13: "ask clean view about the new menu. update all to that"; in CleanView's
session: "when you click more it opens a window below all of the menus. id like each one to open
right below its chosen option"): the tiles are in rows 0, 2 and 4 of their grid, the card with the
boxes (`tiles.detail` in `filters.build_boxes`, edged in green like the chosen tile) goes in the row
between, and the page scrolls to the tile; ages as one segmented choice; kissing as a
segmented choice); CleanListen no longer has the "Choose filters" window on its start page. The
working page's progress sits on a rounded card. Same options, keys and saved choices. Gotchas (from
CleanView): a look.Card is a canvas, so `_scroll_to` looks for the frame with `_canvas`; drawn
controls need hex colours (`filters._hex`); sizes go through `look.px`. ReadAloud is not done: ask
the owner first (she said it "does a different job" about the sections).

**"Stripper pole"** (1.17.30; the owner in CleanView's chat on Castle S2E1, 2026-11-13: "if pole ever
comes after stripper it should be muted, keep pole other instances"): the two words together are a
sexual phrase (`SEXUAL_PHRASES`: stripper/strippers/stripper's + pole/poles), muted with sexual words
ticked in CleanListen and marked out in CleanRead. "Pole" anywhere else is left alone.
`tests/test_castle_sexref_words.py`.

**"Stripper" the person, not the tool** (1.17.31; the owner, 2026-11-13: "read the context. like a
paint stripper would be ok. but a person stripper isnt. a pole by itself is fine but with stripper it
isn't"). "Stripper(s)" is a sexual word (`SEXUAL_WORDS`), so it's muted or marked out with sexual words
ticked and its sentence counts as a sexual reference, unless the words around it show it's the tool or
the chemical: `stripper_tool(words, i)` looks at the three words before and the five after for what
it strips or the work it's part of (`STRIPPER_THINGS`: paint, varnish, wallpaper, wire, cable,
furniture, scraper, brush...), and knows "stripper clip" and "asset stripper". CleanRead's
immodest-clothing list (`IMMODEST`, now a function over `_IMMODEST`) leaves the tool alone the same
way. `tests/test_stripper.py`.

**Send to phone (CleanShelf)** (the owner, 2026-11-14: after talking through the law on edited
copies, "go head and start building something like that"; her family reads and listens on Android).
CleanShelf is a separate Android app (`C:\Users\morga\Downloads\CleanShelf`, its own CLAUDE.md and
FORMAT.md) that plays the ORIGINAL audio and follows a list of where to go quiet and what to skip,
so no cleaned copy is ever saved. On the review page, More → "Send to phone (CleanShelf)…" writes
`<folder>/<title>/`: copies of the original audio files (flat names as saving gives them,
`phone_names`) and `cleanshelf.json` (`phone_list`): only what's ticked, as saving would use it
(mutes `on`, scenes `cut`), overlaps joined, in seconds from each part's start, with each file's size,
length and SHA-1 so the phone can check it has the same files. Times only, never the book's words.
`send_to_phone` writes into "<title> (getting ready)" and swaps it in; sent again it replaces the
folder. The folder asked for is remembered (`save_places()["phone_dir"]`). `tests/test_send_to_phone.py`.
Every way to the phone (the owner, 2026-11-14: "lets do every way wifi bluetooth google drive"): More →
"Send to phone or tablet (CleanShelf)…" opens a small window with two ways:
- **Over Wi-Fi:** `find_phones()` calls out by UDP broadcast on port 47610 and hears tablets whose
  CleanShelf "Receive from PC" page is open; `send_to_phone_wifi()` sends the book to the first one by
  HTTP `POST /book`. The PC doesn't wait for connections, but Windows may ask once whether CleanListen
  may use the network (the tablets' answers to its own call come back either way). Tests use
  `bind_host="127.0.0.1"` so nothing asks on this PC.
- **Save a book file:** `save_phone_file()` writes `<title>.cleanshelf`, one file for Google Drive,
  Bluetooth, a USB cable or email; then "Send it by Bluetooth…" opens Windows' own sender
  (`fsquirt.exe`; slow for a big book).
- **To a tablet anywhere** (2026-11-20, the owner's niece's tablet at her own house; "I wouldn't
  necessarily use this computer"): `send_to_mailbox()` saves the book file to a temp folder and sends it
  with Tailscale's own "Send file" (`tailscale file cp <file> ryzen:`, `send_by_tailscale`) to her
  always-on home computer ("ryzen", chosen once from `tailscale_devices()` = `tailscale file cp --targets`,
  kept in `save_places()["mailbox"]`). Taildrop only works between her own devices; nothing is opened to
  the internet. Ryzen moves it into the folder it shares over Tailscale (CleanRead Mobile's
  `tools/ryzen`), and the tablet (on its own Tailscale account, ryzen shared with it) fetches new books
  when CleanRead Mobile opens and about once an hour. Any of her devices can send the same way (Share ->
  Tailscale -> ryzen). NordVPN on her PC stops Tailscale connecting. `tests/test_tablet_anywhere.py`.
Both use the same stream (`phone_book`, `phone_stream`): `PHONE_MAGIC`, the list's length, the list, the
original files (CleanShelf's FORMAT.md). `tests/test_phone_ways.py`.

**"Gay" meaning happy, more words** (1.17.37, as CleanView 1.18.94; the owner, 2026-11-14, of I Love
Lucy's "one gay round of nightclubs": "this is an old show so gay means happy"). `GAY_HAPPY_NEXT` also
leaves "gay" alone before round(s), old, whirl, spirits, mood(s), tune(s), song(s), melody, music,
colo(u)rs, chatter, holiday(s), evening(s), festivities, revelry, banter. "A gay couple", "a gay bar",
"he is gay" still count. `tests/test_gay_happy.py`.

**"Blasted" and "blast it" are mild oaths** (1.17.37, as CleanView 1.18.93; the owner, 2026-11-14,
of Poldark S1E1's "lather and blasted brat" in CleanView, for all three apps: "Yes, add it"). In the
soft-swears group (`MINCED`): "blasted", left alone after was/got/he/the guns... and before
off/through/the/a/heath... (`INNOCENT_PREV` / `INNOCENT_NEXT["blasted"]`; "you blasted fool" counts).
Phrases (`MINCED_PHRASES`): "blast it / you / ye / him / her / them / your eyes / your hide / and
damnation / and botheration", with or without "oh / ah / aw" first, but not before open/down/out/
to... (`BLAST_NOT_NEXT`: "blast it open", "blast them out of the water"); "oh / ah / aw blast" but
not before of/from/it... (`OH_BLAST_NOT_NEXT`). "A blast", "full blast", "the blast" stay.
`tests/test_blasted.py`.

**Sleeping with someone, "my lover"** (1.17.37, as CleanView 1.18.95 for Castle S2E6; the owner,
2026-11-14: "1 and 2", words go to every app). Sexual words (`SEXUAL_PHRASES`, just the words muted):
sleep/sleeps/slept/sleeping with his/her/my/your/their + boss, husband, wife, ex, sister, brother,
(best) friend, partner, secretary, assistant, neighbo(u)r, coworker, student, teacher, therapist,
patient, intern (`SLEEP_PARTNERS`, plurals in `SLEEP_PARTNERS_MANY`), and "with a married man/woman".
"...with her" now counts only at a sentence end or before a small, time or place word
(`SLEEP_HER_NEXT`: "slept with her last year", "with her now"), so "she slept with her teddy bear" is
left (it was muted before). "Lover(s)" after my/his/her/your/their/our/secret, not before "of"
(`lover_ref`). "Sexy/sexier/sexiest" were already here. Not taken: CleanView's "sleeping with"
before a capitalised name (find_language only sees lowercased words). CleanView's cross-check
accepts these (its LINE_WORDS has them). `tests/test_castle_s2e6.py`.

**'d / 'll / 're / 've on a listed word, and stepping out on someone** (1.17.38, as CleanView 1.18.102
for Person of Interest S1E2; the owner said "Yes, release" here, 2026-11-14). A word whose base (with
'd, 'll, 're or 've taken off, 2+ letters left: `contracted_base`) is on a list counts: "how the
hell'd", "who the hell're", "damn'd". 's is left to the lists as before ("God's" isn't an oath on its
own), so this is narrower than CleanView's `_base`, which strips 's too. Sexual words
(`SEXUAL_PHRASES`, just the words): cheat/cheats/cheated/cheating or step/steps/stepped/stepping out
+ on his/her/my/your/their/our + wife, husband, girlfriend, boyfriend, partner, fiancé(e) and plurals
(`CHEAT_PARTNERS`; norm() makes "fiancé" "fianc"), and "step(ped) out on him/me/you/them/her"; "...out
on her" only before a small word or at the end, as `SLEEP_HER_NEXT` ("she stepped out on her porch"
is left). Not "cheat on the test", "cheated on his taxes". `tests/test_poi_s1e2.py`.

**"Check with Claude" on "Your books"** (1.17.37; the owner, 2026-11-14: books run overnight with
Claude on came back never checked by it, 203 "explicit" false alarms from the AI on this PC, and "you
need a button that I can hit to just check the book again with claude/chat/Gemini"; "have it say
claude if thats whats used, chat if thats whats used"; "check with ai sounds like what we already
did"). Every ready book has "Check with <name>" ("Check again with <name>" once checked), and
"Check all N with <name>" sits in the footer when two or more weren't checked. `BookQueue.check(key)`
puts a READY book back in line (WAITING, `job["check_only"]`); `started()` gives it task "check",
and bookrunner's `check()` runs `cleanlisten_claude.review` on its `analysis.json` (nothing is heard
again; her own ticks are never undone) and answers `done: ready` as a prepared book does. A check
that is stopped, fails or crashes leaves the book READY with its review as it was
(`found["check_failed"]`, and the reason in `found["claude_note"]`, shown under More). Rows say
"Not checked by <name> yet." when the final check was wanted (`analysis["claude_wanted"]`, new; or
the job's `use_claude` for books prepared before) and `claude_checked` isn't set; for older lists
`_ai_checked` reads it from the book's analysis once. The review page shows a yellow line when it
didn't check ("<name> didn't check this book, so this list is only from the word lists and the
helper on this PC…", plus the reason) with the same button, and the bar's button now says
"Check with <name>" instead of "Check everything with AI". These name the one in use
(`_provider()`), unlike the rest of the window's "AI" (1.17.34). Why her overnight books weren't
checked is still unknown (no `claude_note`, so the check never ran or its note was lost): the
yellow line now shows any reason. `tests/test_check_with_ai.py`.

**One explicit word isn't a sexual reference; "in the raw twilight" isn't nudity** (1.17.43; the
owner's first-chapters report, Jane Eyre and Hugo, 2026-11-15: "Yes, both"). CleanListen's sexual
references counted a sentence with any one `SEX_TERMS[3]` word ("the naked, melancholy isles", "my
terror had passed its climax"); now it needs two different ones in the sentence (`two_explicit`), as
CleanRead's `_ref_hit` always has. Words on the sexual list (`find_language`, "sexual") and sex drugs
still count on their own. Nudity (cleanread.py `NUDITY`, used by both apps): "in the raw" counts
except before weather, time and "raw material" words ("in the raw twilight / cold / wind / data").
`tests/test_first_chapters.py`.

**Someone's "conquests"** (1.17.43, as CleanView 1.18.105 for Person of Interest S1E4; the owner said
"yes 1 and 2" there, words go to every app). Sexual words, just the word: "conquest(s)" after
his/her/my/your/their or a name's ("Benton's conquests?", "another one of your conquests";
`conquest_ref`, with `someones()` shared with `other_woman_ref`). Not "the Norman Conquest", "the
conquest of Mexico", "Conquest is a game". Left alone by her choice: a victim's own account of being
drugged ("woke up in his bed, facedown, naked"). `tests/test_poi_s1e4.py`.

**Text size, and the kissing buttons say "Cut"** (1.17.41; the owner, 2026-11-14: "clean listen needs a
text size adjuster like clean view", and "the kisses menu fixed to say cut", as CleanView 1.18.103).
"Text size: Normal / Larger / Largest" (1.0 / 1.15 / 1.3) is a link under the steps on the start page
of CleanListen and CleanRead, with a small menu (`F.text_size_menu`). It multiplies Tk's scaling
(`F.apply_text_size`, before anything is built), so every font, `_px` size and drawn piece grows;
fixed wrapping widths grow through `F.wrap(n)`. Changing it rebuilds the start page as a new look
does (`_set_text_size`: `_keep_for_rebuild`, `_style`, `F.grow_window`, `show_setup`). Saved as
`text_size` in filters.json, so both apps share it, like light / dark. The kissing buttons read
"Keep / Cut passionate / Cut all kisses" (`F.KISS_SHORT`); the saved levels are unchanged.
`tests/test_text_size.py`.

**Someone's "other woman", "grateful señoritas", "screwed us"** (1.17.40, as CleanView 1.18.104 for
Person of Interest S1E3; the owner said "Yes, do both" there, words go to every app). Sexual words, just
the words muted: "other woman/women" after his/her/my/your/their, after someone's ("Joey's other
woman's got a little girl"; not who's/where's/that's...: `NOT_OWNER_S`), or in "who's / who is / who
was the other woman" (`other_woman_ref`); not "where's the other woman going?", "two other men",
"hurt other women". "Grateful señorita(s)" (`SEXUAL_PHRASES`; norm() makes "señoritas" "seoritas").
Mild words (`SCREW_PHRASES`): screws/screwed/screwing + us/me/you/him/her/them/everybody/everyone,
optionally + "over", and "screw us (over)", but not before up/in/into/onto/down/together/shut/tight/
back (`SCREWED_WHO_SAFE_NEXT`: "screwed him up good"); screw(s/ed/ing) with me/us/you/him/her/them/
people; screw(s/ed/ing) over; and one word between ("screw Max over", `screw_over`), not after
the/a/it/this/in/on/up... (`SCREW_OVER_NOT`: "screw the lid over"). Not added: "cheat"/"cheater"
(mostly games; CleanView taught "Bank robber and a cheat" for that show only).
`tests/test_poi_s1e3.py`.

**Portuguese and Russian** (1.17.36, as CleanView 1.18.88; the owner, 2026-11-13, in CleanView's
session: "can do both portuguise and russian now"; asked about the book apps: "both"). They come with
`cvlang.py`, now CleanView's e01caed copy byte for byte (it also has CleanView's Auto choice, `AUTO`,
`CHOICES`, `which_language`: the book apps don't offer Auto; the drop-down is still `cvlang.LANGS`).
Portuguese is Brazil and Portugal, a hyphen joins ("foda-se" is "fodase"). Russian is the first
language in another alphabet, so the places that only knew English letters were fixed:
- CleanRead's `WORD_RE` takes Cyrillic letters (before, a Russian book had no words at all).
- `cleanread.item_key` and `cleanlisten_learn.norm`, the keys a remembered line is kept by, keep any
  alphabet's letters when the language isn't English (with only a-z, every Russian line was the same
  empty line). English keys are exactly as before.
- Russian ё is read as е (`cvlang.SAME_LETTER`), and Russian isn't in `NO_ACCENTS` (й would become и).
The AI quote checks already go through `norm()`, so they hand over to cvlang. `guess_language` now uses
CleanView's `cvlang.which_language` on the book's words: Cyrillic is Russian (Ukrainian is left for her
to choose), and Spanish and Portuguese are told apart by the words only one of them has.
Heard here (Kokoro's Brazilian voice, through CleanListen end to end): all seven listed Portuguese words
in a test recording were found and muted and none were heard in the clean copy. Russian listening is
not tested: there's no Russian voice here (one made with espeak's Russian rules was heard as a
Latin-letter language, so it proved nothing). Neither list has had a native speaker's check.
`tests/test_portuguese_russian.py`.

**"AI", not "Claude"** (1.17.34, as CleanView 1.18.86; the owner, 2026-11-13, there: "Not in the
Claud, chat, gemini section, but everywhere else in clean view, instead of saying "claude" say "Ai"";
asked whether the book apps should say the same: "yes").
- Still named: the step where Claude, ChatGPT or Gemini is chosen and set up ("Final check by Claude,
  ChatGPT or Gemini", the choice, "✓ Claude is ready", "Claude model:") and the messages that send
  you there or are about your plan ("... isn't set up or signed in yet", "Sign in to ...", "Your ...
  usage limit was reached", the plan-limit line on the books page). In CleanListen.pyw that name
  comes from `App._provider()`.
- Everywhere else the windows say "AI" in labels and "the AI" in sentences: "Ask AI…", "Ask AI about
  this…", "Check everything with AI", "Undo the AI's last change", "Open the AI's findings ...",
  "AI: <reason>", "The AI is checking the book…", "final check by AI". `App._ai_name()` returns
  `cleanlisten.AI` in both apps.
- The engine's own notes and progress lines too (`cleanlisten_claude.apply_review` / `review` /
  `Chat`): "AI: fine", "AI agrees", "AI unsure", "AI suggests", "Found by AI", "AI: trimmed", "AI
  chat", "Your call (the AI differs)", "Muted (the AI questioned it)", "The AI is reading the book ·
  section 2 of 5", "The AI read the whole book: ...". The helper on this PC is still "AI helper" /
  "AI on this PC", so the two can share a label ("AI agrees").
- Which one helped is still kept and sent in: `st["reviewer"] = name()`, the findings spreadsheet,
  the settings. Only what's shown changed.
- A book checked before 1.17.34 is shown the new way through `cleanlisten.plain_ai(text)`, applied
  where the windows show a note CleanListen wrote itself (`claude_note`, a passage's `ai_note`, a
  word's `note`); never to the book's own words (a book can have a Claude in it).
- Left as it is on purpose: "Save a list of everything for Claude…" and "Drag this file into your
  chat with Claude" (that's the owner's chat with the one who works on CleanListen), the list file
  itself, the prompts, and file and function names.
`tests/test_say_ai.py`, `tests/test_apply_review.py`. ReadAloud's wording is its own session's.

**A language drop-down, a brief update line, answers that fit** (1.17.32, as CleanView 1.18.84 and
1.18.85; the owner, 2026-11-13, asked whether to bring them to the book apps: "all"). In `cllook.py`:
- `dropdown(parent, variable, options, command)`: a rounded drop-down list (`ttk.Combobox`,
  style "Round.TCombobox" from `look.style_dropdown`, set up in `style()`). It shows the names and
  the variable keeps the value (the language's code); it follows the variable both ways, and the
  mouse wheel over it is swallowed so scrolling the page past it doesn't change the choice. The
  language choice on step 1 of CleanListen and CleanRead uses it (`self.language_box`), so more
  languages don't crowd the page (in CleanView's session: "as we get more languages, instead of
  labelling them all on the front page, should we have a a drop down", "yes round them").
- `said_briefly(label, secs=UPDATED_SHOWN_SECS)`: the "... was updated to version ..." line is said
  for 3 seconds, then gone ("it leaves a long bar on the top it should go away after 3 seconds"):
  on both start pages and on CleanListen's review page after an update (`self.updated_note`).
- `fit_text(label, box, margin)`: a label's words wrap to the room its box really has, again
  whenever that changes ("the box that opens on the response is clipping off on both left and
  right. i cant see the full response"). CleanListen's answer under a passage, the tip in the
  "Ask about this" box and its status line use it; a set wrap width ran off both sides in a
  narrow box.
`cvlook.py` is CleanView's 1.18.85 copy (commit bee6ccc: `style_dropdown` added, nothing else
changed). `tests/test_dropdown_and_notes.py`.

**Spanish swearing in an English book** (1.17.32, as CleanView 1.18.86; the owner in CleanView's
session, 2026-11-13, after asking what happens to Spanish in a mostly English movie: "would loading
spanish known swear words into the english filter help without using a separate filter?", "add the
short list and we will look at the other option later"). On the English lists, `MODERATE`: puta/puto,
hijueputa, pendejo/a, cabrón (and -a, -es, -as), joder, jodido/a, jódete, carajo, gilipollas, chinga-
(chingar, chingada, chingón...); `ORIENTATION_WORDS`: maricón(es). The `o?` forms are because
CleanListen's `norm()` drops an accented letter ("cabrón" is "cabrn"). Left off on purpose: con,
concha, polla, culo, verga, coño. Everyday look-alikes stay ("a soft coo", "chili con carne", "Mrs.
Concha Ortiz", "Mr. Ching", "put away", "carbon fiber", "Jody", "Puerto Rican").
`tests/test_spanish_in_english.py`. (A whole book in Spanish is the language choice, below.)

**Books in other languages, Spanish and French first** (1.17.30, as CleanView 1.18.80 and
1.18.81; the owner, 2026-11-13: "ask clean view about the language", "update"; in CleanView's
session: "like if i wanted to scan a movie in spanish", "i would do the easier group of languages":
Spanish, French, then Portuguese and Russian). Step 1 of CleanListen has "Language the book is read
in" and step 1 of CleanRead "Language the book is written in" (English / Spanish / French: a
rounded drop-down list over `cvlang.LANGS` since 1.17.32, `CL.dropdown`). English is untouched: its own listening model and word
lists. Another language:
- `cvlang.py` is CleanView's file, copied unchanged (commit 98035bb; on `version.json`'s list). It
  must not import the engine. `cleanlisten.use_language(code)` sets `cvlang.LANG`, and `norm()`,
  `_find_language()` (so `find_language()` and `listed_word()`) and `mask()` hand over to it when it
  isn't "en" (`_other_language`): that language's lists in our groups' names (`LANG_CATS`:
  our "orientation" is their "samesex"; their "sex" list is our "sexual" group). Accents come off
  before matching, ñ stays, so CleanRead's `nrm()` doesn't take accents off first then. English
  lists aren't run on another language's book.
- CleanListen listens with NeMo Parakeet TDT 0.6B v3 (about 25 European languages; loads with
  `load_recognizer` unchanged), got once by `get_language_model` in the book's worker the first time
  a book in another language is checked: copied from CleanView if it has it on this PC
  (`CLEANVIEW_MODELS`), downloaded otherwise (`cvlang.install_model`, about 490 MB, into
  `models/<MODEL_NAME>`); a lock file makes two books started together wait for the one download.
  English never needs it. What was heard is kept apart (`lang_file`: "transcript_es.json").
  `analyze(language=...)` (in `filter_args` only when it isn't English, so English calls are as they
  were); the analysis keeps `"language"`, and `render` and the review page (`show_review`) set it
  from there. The report says "Cleaned as a Spanish audiobook, with the Spanish word lists."
- CleanRead: `Book(path, language)` (its words are read with that language's lists; `book.language`);
  `analyze`, `scan` and `write_clean` set the language from the book; `_load_book` reads the book
  again if the language changed.
- The AI helpers are told what they're reading (`cvlang.reader_note`): added in `cleanview_ai.chat`
  (questions without pictures) and to the system prompt in `cleanlisten_claude.run` (Claude, ChatGPT
  and Gemini).
- A newly chosen book is English, or the language its own words show (`cleanlisten.guess_language`
  on the ebook: EPUB and TXT, the small words that tell languages apart, None when it can't tell),
  so Spanish left from the last book is never used on an English one by accident. CleanListen keeps
  the choice with the book (`saved_opts["language"]`, so checking it again keeps it); neither app
  remembers it for the next time it's opened.
Not done for other languages (as in CleanView): every sentence filter's own word and phrase lists
(sexual references, violence, medical, religion, relationships...), the hard rule's words (only
"semen" is the same word), explicit findings and the innocent-use guards are English only, so in
another language those filters lean on the AI helper, which reads the whole book. A word joined
with a hyphen is one word ("ferme-la"). The lists were written by CleanView's session without a
native speaker's check and the owner hasn't seen them; listening and mute timing in Spanish and
French haven't been measured on a real book. `tests/test_languages.py`. Adding a language: copy
CleanView's cvlang.py again, and add its small words to `_GUESS_WORDS`.

**Light and dark** (as CleanView 1.18.78; the owner, 2026-11-13: "ask cleann view aabout dark mode
built. lets move that here also"; in CleanView's session: "yes it should be optional", "just light
dark button option. no windows choice"). A Light / Dark choice under the steps on each start page
(`StepPage(theme=...)`, `App._set_theme`: the page is built again in that look, keeping what's chosen
and the step). Light is the look as it was and the default; the choice is `theme` in filters.json
(shared by CleanListen and CleanRead) and read in `App.__init__` before anything is drawn. Every
colour is a name in `cllook.py` with a value for each look (`LIGHT`, `DARK`, CleanView's values plus
ours: `YELLOW`, `AMBER`, `FAIL`, `READY_GREEN`, `QUOTE`, `FINE_*`, `CHIP_*`); `CL.use_theme` sets the
drawn pieces' colours and each app's `use_theme` takes the names into its own module (BG, CARD,
GO...). Never write a colour into a page or use one as a default argument: name it in cllook.py
(`tests/test_theme.py` checks). `cvlook.py` is CleanView's copy, now 1.18.82's (commit 0450a3a: the rounded buttons' and tabs'
middle is 64 pixels wide, not 1, so a page with many buttons draws much faster; ttk pictures redrawn in
place for a new look). The title bar goes dark where Windows can (`CL.title_bar`). The file chooser
and question boxes are Windows' own. filters.py's old "Choose filters" window (unused by the apps
now) is still light only.

**Explicit findings in coroner talk are sexual references** (the owner, 2026-11-13: "any explicit talk
should be removed from coroner talk regardless of medical /coroner - tearing, vaginal bruising etc";
how: "whole line on sexual reference , just the word on Sexual words"; and for the hard-rule words:
"Detective or coroner lines - condom and semen should still be removed even in this instance").
Plain case talk ("any signs of sexual assault?") still follows Medical. New sexual words: vaginal,
anal, penile, hymen, labia, vulva, sodomy, "forced penetration", "signs/evidence of penetration", and
"tearing" said as a finding (`cleanlisten.explicit_tearing`: rape, assault or those body parts
within ~30 words, not "tearing up/down/it/the..."). With sexual references on, the line is cut and
`apply_explicit_findings` (CleanListen) / the step before `fine_keys` (CleanRead) ticks it again if
an AI or Claude unticked it; her own choice and what was learned from it still win.
`cleanread.explicit_sentences` reads the whole book, so "There was tearing." counts after the
question before it. `tests/test_explicit_findings.py`.

**The filters in folding sections** (as CleanView 1.18.74; the owner, 2026-11-12: "send a message to
the other 3 programs to create the redone tick boxes like the clean view format", then for ReadAloud
"read along does a different job so it doesnt need that format"): `filters.SECTIONS` is eight
sections by topic (Bad language with her own words, Sex and nudity, Romance and relationships,
Violence, Medical, Attitude, Smoking/drinking/drugs, Faith, holidays and magic; same keys, presets
and saved ticks). `build_boxes` draws each as one line until opened: a box ticked, empty or a dash
for some (`head_images`), the name, "3 of 5 ticked", "Choose which…"/"Hide"; the box ticks all of a
section (or, when all are, unticks; kissing menus to "Cut all kisses"/"Keep"; religion with all its
parts, and it counts only with a part). Folded by default; open ones remembered in filters.json
(`open_sections`, shared by both apps). CleanRead's tick boxes are CleanListen's rounded ✓ ones (the
owner: "Yes, real ticks"; the built-in ✗ read as "not taken out"). `tests/test_sections.py`.

**From CleanView, 2026-11-12 (the owner's "every app" rule; all in one update):**
- **Medical**, a box after Gore ("Medical  (surgery, autopsies, wounds being treated, needles and
  shots)"): ticked for Young kids, Kids and Teens, not Adults; settings saved before it follow gore or
  graphic (`filters._upgrade`, `cleanread._upgrade`). A gory passage in a medical setting is kind
  "medical" (`cleanlisten.gory_kind` / `medical_setting`: surgery, an autopsy, a morgue, stitches...;
  a doctor, nurse or medic alone only when no attack words are in the passage or just around it).
  Needles and stitching sentence by sentence: `cleanread.MEDICAL` (never drug use: `DRUGS` and
  heroin/junkie words win). Off, a medical scene isn't cut even with Gore on; on, it's cut even with
  Gore off. It's one of `MORE_KINDS`, so the AI, Claude, the review page and learning know it
  (`tests/test_medical.py`). Two gory scenes one plain paragraph apart are read as one passage.
  Coroner, medical examiner, doctor and detective **case talk** is part of Medical too (CleanView
  1.18.72 made it a box of its own; for books the owner chose "Part of Medical, no new box"):
  CleanView's phrase list in `cleanread._MEDICAL` (sexual assault, sex offender, rape kit, cause or
  time of death, autopsy, stab/gunshot wounds, rigor mortis, GSW...). With Medical off it's left
  alone: "sex"/"sexual" before assault, offender, crime, abuse... isn't a sexual word
  (`CASE_TALK_NEXT`), and the AI's and Claude's sexual-reference wording leaves it out.
- **One window per program** with an "Opening CleanListen/CleanRead/ReadAloud…" box (as CleanView
  1.18.64): `launcher.pyw` `clicked()` / `run_app()`, a lock each (`Local\<name>-open`), "view"
  takes none; "Check for updates" passes `CLEANLISTEN_UPDATE_DONE`, so the new copy waits for the
  old one (`tests/test_one_window.py`).
- **Pause** beside Cancel (as CleanView 1.18.66): CleanListen per book (`bookqueue.Workers.pause` /
  `resume` freeze the worker and what it started, never Ollama; Cancel, Remove and closing resume
  first; the PC stays awake while a book is paused, since a frozen worker can't let go);
  CleanRead's check waits at its next step (`CleanRead.App._stop_or_wait`, the PC may sleep).
  `run_watched` doesn't count paused or asleep time as ffmpeg being stuck (`tests/test_pause.py`).
- **Sexual words**: skinny dip(ping), chastity belt, naked photos/pictures/pics/selfies (just those
  words muted); not "skinny dippers", "the naked eye", "the naked truth" (Castle S2E3).
  CleanView keeps these in its own LINE_WORDS, so its cross-check lists them as differences.
- **Innuendo, a conversation at a time** (CleanView 1.18.70; the owner: "yes to the check"), when
  sexual references are on with the AI helper: `cleanlisten.sexual_talk` asks per 30 sentences
  whether anything sexual is said, then which lines (exact words, checked against the line), then
  each line alone. Used by CleanListen's `ai_assist` and CleanRead's `ai_find`; finds come in
  unticked ("AI suggests"), and a line with a listed sexual word stays just the word. On gemma3:4b:
  the old read caught 0 of 8 test innuendo lines, this 4 of 8, none of 60 innocent lines
  (`tests/test_sexual_talk.py`). Costs about one extra question per 30 sentences (a quiet part
  is one quick question), so a long book takes longer on a slow graphics card.

**"Screw" the prison guard** (1.17.6, from CleanView 1.18.27, Jason's Shawshank review): "the hardest screw that ever walked a turn" isn't "screw that". `screw_noun()` in `cleanlisten.py` skips a "screw ..." phrase when the word before is in `SCREW_NOUN_AFTER` (the, a, loose, no, another, prison...) or is a word over 4 letters ending in "est" (hardest, meanest), except honest and modest. Same rule as CleanView's `cvcore.screw_noun`; CleanRead gets it through `find_language`.

**A drink of water isn't drinking** (1.17.6, The Boxcar Children via CleanView): `NotSoftDrink` in `cleanread.py` wraps `DRINKING` and `SUBSTANCES` (CleanListen uses the same matchers) and leaves out "a drink" followed by "of" a soft drink (`SOFT_DRINKS`, with one word like cold/fresh/hot between) or "from the" brook, spring, well... (`WATER_PLACES`). "I'd like a drink, too" on its own is still flagged: only the sentences around it say it's water. Tests in `tests/test_soft_drinks.py`.

**West Side Story words** (1.17.7, from CleanView 1.18.30): "spic", "spick", "polack", "greaseball" and "wop" are in `STRONG` (never fine: not in `INNOCENT_WORDS`), and every slur there also matches its possessive ("a greaseball's got feelings"). Guards: "spic and span", "Spic 'n' Span", "a wop bop", "doo wop" (`INNOCENT_NEXT` / `INNOCENT_PREV`). `gay_happy()` leaves "gay" alone beside a happy word ("pretty and witty and gay", "gay and carefree"; `GAY_HAPPY_WORDS`), in `find_language` and `relationship_hit`. CleanRead's `modern_orientation` counts "he's gay and proud" (but not "gay and merry"). From CleanView 1.18.31 (Red Eye): "thanks for the quickie" is a sexual phrase, but "a quickie divorce" isn't. From CleanView 1.18.34 (50 First Dates): "nympho(s)" and "nymphomaniac(s)" are sexual words (not "nymph", a water nymph), and "private parts" is a sexual phrase (not "a private party"). CleanListen mutes these as words; CleanView removes "private parts"/"penis" lines, so they are on its `CL_ONLY_SEXUAL` list. CleanListen has no online subtitle lookup, so CleanView's OpenSubtitles fix (titles starting with a number) has nothing to copy here. From CleanView 1.18.37 (I Love Lucy): a lone "Valentine" is a name, so the holiday pattern only counts "valentines", "valentine's", "Valentine Day/card/party..." and "my/a/your/her/his/secret valentine" ("Let's get Valentine." is fine). The owner asked (2026-11-08, CleanView 1.18.39) for "bondage" and "safe word(s)"/"safeword(s)" as sexual words. `bondage_slavery()` leaves the slavery meaning alone ("house of / out of / from / in / sold into bondage", "the bondage of sin"), for CleanRead's Christian books, and "a safe word to/for ..." is left alone (`SAFE_WORD_NOT_NEXT`).
