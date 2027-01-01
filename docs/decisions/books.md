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
- **`open`** asks Scholion for the book only. It has no link to a place yet, and the book must be in its library.

## Later stages

- **Meaning:** Ollama with Qwen3-Embedding 0.6B. Without a graphics card the first indexing may take 6 to 10 hours, so it has to be as easy to stop as stage 1.
- **Vectors** need no database of their own: comparing 170,000 takes 0.12 seconds on one core.
