# Milestones

One at a time. Each ends with something the owner can install and use on Windows.

## M0. Foundations and risk checks
Flutter project, CI, Scholion's design, and the writing screen with sample texts.

- [x] No visible delay when typing in a text of 50,000 words ([2 ms a letter](decisions/long-texts.md))
- [x] How spelling is checked on Windows is [decided](decisions/spelling.md)
- [ ] The owner has approved the writing screen in light and dark

## M1. Writing
Folder of texts, editor, automatic saving, undo, search, spelling on Windows.

- [x] Killing the app loses the last few seconds at most
- [x] A file changed by another program is never overwritten without notice
- [x] Opening and saving a file without editing it changes no byte
- [ ] By hand: the owner has written a real text from start to end

## M2. Marks and links
The three marks, the `marks` list, `[[` links, backlinks, clean Markdown export.

- [x] `##phrase##` and `## Title` are told apart in every test case
- [x] Changing a title updates the links in the whole folder
- [x] The export holds no marks and no private notes

## M3. Assistant
Providers, `correct`, `edit`, `parallels`, `deepen`, the margin, kept notes.

- [ ] Works with one cloud provider and with Ollama
- [x] Nothing changes the text unless the user presses `apply`
- [x] No key appears in files or logs
- [x] Each request shows what was sent

## M4. Quotes from Scholion
Import of highlights, `quotes`, and inserting a quote with its reference.

- [x] Each quote matches the highlight letter for letter
- [ ] Its link opens the book at the passage

## M5. macOS and iPad
Builds, file access, touch. Android can go in parallel.

- [ ] The same text opens and is edited on Windows, macOS and iPad without differences

## Phase 2. Local RAG
300 to 500 books, EPUB and PDF, categorised by folders. No graphics card at first. Design in `decisions/books.md`. One pull request for each stage:

1. Read the books and search them by words. Works without a model.
2. Search by meaning, with a local model and indexing in the background.
3. Use it from `parallels` and `deepen` too, filtered by folder.
4. Read scanned PDFs.
5. Open the passage in Scholion.

- [x] A scanned page is read on Windows and macOS without a connection
- [x] 300 books are read in the background, and the reading can be stopped and goes on later

- [ ] Each passage shows book, author and place
- [ ] With a local model, no query leaves the computer
