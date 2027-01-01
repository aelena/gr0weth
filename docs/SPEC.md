# Specification

Status: draft. Section 9 lists what the owner has not confirmed yet.

## 1. Product

A local Markdown editor for writing one's own texts, with an assistant that reads and suggests but does not draft. The companion of [Scholion](https://github.com/aelena/scholion), as an app of its own with the same design and links between the two.

| Decision | Value |
|---|---|
| First platform | Windows |
| Later | macOS, iPad, Android, from the same code |
| Framework | Flutter and Dart, as in Scholion |
| Texts | `.md` files in a folder the user chooses |
| Server | None |

## 2. Markdown

CommonMark, with the usual footnotes, tables and task lists. Three working marks and links between texts are added.

| Written | Meaning | On export |
|---|---|---|
| `##phrase##` | This phrase needs revising | The phrase, without marks |
| `??fact??` | Needs a source or a check | The fact, without marks, with a warning |
| `%%note%%` | A note to oneself | Removed |
| `[[Title]]` | Link to another text | An ordinary Markdown link |

**Headings.** [CommonMark](https://spec.commonmark.org/0.30/spec.txt) needs a space or tab after the opening `#` characters. So `## Chapter` is a heading, and `##phrase##` is text, also at the start of a line.

**Rules**
- A mark touches the first and the last character of what it encloses. So `¿¿cómo??` is not a mark.
- A mark opens and closes in the same paragraph and holds no other mark of its kind.
- Nothing inside code is read as a mark.
- `\##` writes the characters themselves.

**Other programs.** Obsidian reads `%%note%%` and `[[Title]]`; `##` and `??` show as characters. Parsers that do not follow CommonMark may take `##phrase##` at the start of a line for a heading.

**Finding marks.** `marks` lists them in this text or the whole folder, by kind, and leads to each. A key sets or removes a mark on the selection.

## 3. Editor

- Markdown shows as it will read while it is written. Its signs appear only in the line with the caret.
- Automatic saving, undo, search in the text and the folder, word count.
- `[[` chooses a text or makes a new one. Each text lists those that link to it. Changing a title updates the links in the other files.
- If another program changes a file, it is reloaded. If both changed it, both versions are kept and the user is told.
- A folder inside OneDrive is enough to share texts between computers.

## 4. Assistant

It acts only when asked, on the selection or the whole text. Answers appear in the right margin, in the language of the text.

| Word | Gives |
|---|---|
| `correct` | Errors of spelling, punctuation and grammar, each with `apply` |
| `edit` | Editorial remarks: repetition, gaps in logic, ambiguity, rhythm. Explains, does not rewrite |
| `quotes` | Quotes related to the passage, with their source |
| `parallels` | Ideas that are near, opposed or from other fields |
| `deepen` | Questions, concepts and reading to go further |

Each suggestion can be dismissed, copied or kept with `keep`. What is kept goes to `title.notes.md` beside the text, with the date, the model and the phrase it refers to.

**Rules that hold always**
1. No action drafts, continues or rewrites a paragraph.
2. A quote is shown as a quote only if it comes from a passage the app holds. What the model remembers is a lead marked `unverified`, without quotation marks.
3. What comes from AI is always told apart from what the user wrote.
4. Nothing is sent without a user action, and each request shows what was sent.

**Providers.** Those planned for Scholion: Anthropic, Gemini, OpenAI-compatible, and Ollama on the device. The user's own key, in the platform's secure storage.

## 5. Sources of quotes

The assistant asks one interface and does not know what is behind it:

    search(query, filters) -> passages
    passage: text, title, authors, place, link, book_id

- **Scholion** comes first. It exports a book's highlights as [JSON](https://github.com/aelena/scholion/blob/main/docs/decisions/json-export.md), with a link that opens the passage.
- **A local RAG** over the user's e-books comes in phase 2, as a service on the user's computer. With Scholion's `book_id`, its quotes open there too.

## 6. Architecture

    screens     texts, writing, assistant margin
    features    texts (marks, links, search), assistant, sources
    data        folder of .md files -> SQLite index, which can be rebuilt

Scholion's tokens, theme and live Markdown are copied at first. Once both apps use them unchanged, they move to a shared package.

## 7. Risks to test first

| Risk | What is known | If it fails |
|---|---|---|
| Long texts | Scholion's live Markdown goes through the whole text on each change. It was made for notes | Recompute only changed paragraphs, or edit by blocks |
| Spelling on Windows | Flutter's own service [supports Android and iOS only](https://api.flutter.dev/flutter/services/DefaultSpellCheckService-class.html) | A bundled dictionary, or leave it to `correct` |
| Folders on the iPad | Access to outside folders is limited | A folder of the app's own, with import and export |

## 8. Quality

Full keyboard use on Windows, text contrast of at least 4.5:1, layout holds at 200% text size, and no visible delay when typing in a text of 50,000 words.

## 9. Open

| Question | Proposal |
|---|---|
| Marks for revising, checking and notes | Section 2 |
| Where kept suggestions live | `title.notes.md` beside the text |
| Language of the interface | English, as in Scholion |
| Final name and application ID | Before the first release |
| Licence | Not chosen. Scholion is GPL-3.0-or-later |

## 10. Not in the first version

Generating or continuing text, general chat, several people editing, a web version, export to Word, and the RAG.
