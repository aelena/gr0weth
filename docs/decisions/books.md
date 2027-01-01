# Phase 2: the user's books

**Given by the owner:** 300 to 500 books, all EPUB and PDF, up to 15% of the PDFs scanned, categorised by folders. No graphics card for now, perhaps a MacBook later. Everything stays local.

**Measured** on a Linux container with 300 made-up books of 90,000 words, half EPUB and half PDF: read in 60 seconds, 125,000 passages, an index of 330 MB. A search takes 0.3 seconds, and 0.5 for a text of 30,000 letters. Real PDFs are larger and will be slower. **Not tried yet:** real books, and Windows by hand.

## Stage 1: words

- **`books`** in the margin chooses the folder, shows how far the reading is, and lists the files without words to find: scanned, locked or damaged. The app looks for new books at each start.
- **The index is one SQLite file** in the app's own folder. It can be deleted at any time. Paths in it are relative to the folder of books, so that it can be copied to another computer with them, and a book that is known by its hash is not read again.
- **The reading can be stopped** and goes on with the next book. When the folder is out of reach, nothing counts as gone.
- **Passages** have about 220 words and end with a sentence. The place is the chapter of an EPUB, or the page of a PDF by its printed number when the file has it.
- **A quote is the book's text,** with three exceptions for what belongs to the page and not to the words: white space, words cut at the end of a line in a PDF, and the small numbers of footnotes in an EPUB. A word with its own hyphen can lose it if the line ends there.
- **Search by words** uses the 24 words of the text that say most, and gives at most three passages from a book. Only the nearest sentences are shown, about 60 words.
- **With a provider, `quotes` sends up to 40 of these** along with the highlights. The set-up says so, and `sent` shows them. The user asks for it each time.
- **On a phone or tablet** there is no `books`: there is no folder to choose.
- **`open`** leads to the book in Scholion, which must be in its library: see stage 5.

## Stage 2: meaning

**Measured** with random directions for 125,000 passages: a search takes 0.4 seconds for a selection and 1.6 for a long text, and the index is 430 MB. **Not tried yet:** the real model, so neither its speed on the owner's computer nor how well it finds. Thirty questions whose answers the owner knows will tell.

- **Ollama with `qwen3-embedding:0.6b`** (639 MB), always at `127.0.0.1`. The address is not a setting, so the books cannot go anywhere else by mistake. The app offers to let Ollama fetch the model.
- **It begins when the user says so** (`find by meaning`), eight passages at a time, each kept at once. It goes on at the next start until the user presses `stop`. Without a graphics card the first time may take 6 to 10 hours.
- **768 numbers of one byte each** for a passage, compared one by one. No database for vectors is needed at this size.
- **Both ways are mixed by rank:** what is high in both lists comes first. Without Ollama, `quotes` still finds by words.
- **A long text is looked for in up to eight parts,** because one direction for all of it would say little.
- **A passage that shares no word with the text is shown whole,** since nothing says which sentence is meant.

## Stage 3: beside `parallels` and `deepen`, and by folder

- **Up to 12 highlights and 12 passages go along,** only those near the text. The model says by number which one shows what it means, and the app shows its own copy. What the model only remembers stays `unverified`.
- **`correct` and `edit` send nothing from the books.**
- **The folders are the categories.** `books` lists the first ones that divide the library, and a folder around all the others is passed over. None chosen means all. The choice is kept, and the line above the answers names it.
- **Highlights from Scholion are not filtered,** since their exports do not say which folder a book is in.

## Stage 4: scanned PDFs

- **The text recognition of the system** reads them: `Windows.Media.Ocr` and Apple's Vision. Nothing is downloaded, nothing leaves the computer, and it is no new dependency. Linux, Android and iPad have none here.
- **It begins when the user says so** (`read the scans`), goes on at the next start, and keeps each page, so that `stop` loses one page at most.
- **Windows reads the languages that the user has installed** with text recognition. Spanish reads English letters too, though less well. Without any, the app says what to add.
- **A quote from a scan says so** in its reference (`from a scan`), because a letter can be wrong. It should be compared with the page before it is published.
- **The function is called straight from Dart**, in the isolate that reads the books, so a page never passes through the interface.
- **A new version of the index starts again,** also with the scans. Before the first release, later changes should keep what took hours.

## Stage 5: opening the passage

- **A link names the place:** `page` for a PDF, counted in the file, and `find` with the first eight words for an e-book. Scholion understands both from its pull request on links to a place. Before that it opens the book only.
- **Scholion says whether it has the book,** because only Scholion knows its library. While a link is opened, and only then, the app adds where the file is on this computer (`file`), so that Scholion can offer to add the book and go on to the passage. The link in a text never has it: a text can be shared, and the folder can move. Without the file the link opens as before.
- **A passage can run on to the next page,** and the link leads to the page where it begins.
