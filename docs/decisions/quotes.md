# M4: quotes from Scholion

**Not tried yet:** a real export, and opening a book from here on Windows. The reading follows Scholion's `json_export.dart` and `deep_link.dart`.

**Choices**, each easy to reverse:

- **`add quotes`** in the margin takes one or more JSON exports. The app keeps its own copy, one for each book, and a newer export of the same book takes its place. Nothing is written back to Scholion.
- **`quotes` works without a provider and offline,** by the words that the text and the highlights share. It does not see beyond the words, so a Spanish text finds no English quotes that way.
- **With a provider,** up to 150 highlights go with the text, the nearest first, and the model chooses among them by number. The quote shown is always the app's own copy, so a model cannot change a letter of it. The notes written on highlights in Scholion are not sent.
- **`insert`** puts the quote under the paragraph with the caret, as a Markdown quote whose last line is the author, title and page with the link to the passage.
- **`open`**, and Ctrl+click on a link in the text, lead out of the app. Only `http`, `https`, `mailto` and `scholion` addresses are opened.
- **The source is an interface** (`PassageSource`), so the local RAG of phase 2 can stand in its place.
