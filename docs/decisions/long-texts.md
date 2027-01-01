# M0: long texts

**Question.** Can a text of 50,000 words be written without visible delay?

**Choice.** An editor of our own, in `lib/writing/`, that lays out one paragraph at a time. Flutter's `TextField` lays out the whole text again for every letter, and so does Scholion's editor, which is built on it.

**Measured** on 2027-01-01 by `tool/measure_typing.dart`, in a release build on a Windows machine of GitHub's without a graphics card. Time the app works on each letter, before the picture is drawn:

| In 50,000 words | Typical | Slowest of 60 |
|---|---|---|
| This editor, at the start, middle and end | 2 ms | 3 ms |
| Plain `TextField`, at the start | 168 ms | 178 ms |

A screen that shows 60 pictures a second leaves 16 ms for each. Opening the text takes about a third of a second. Every CI run measures this again.

**How it works**
- `WritingController` keeps the text as lines that never change. An edit replaces only those it touches.
- `RenderWriting` keeps what it laid out for each line, and draws only what is on screen.
- The system's keyboard is given the lines around the caret, not the whole text.

**What it costs.** What `TextField` does by itself has to be built here. Done: typing, input methods, keys, mouse, clipboard, undo, and the paragraph with the caret for screen readers. The menu on right click came with M1. Missing: selection handles for fingers, dragging text, and scrolling while the mouse selects past the edge.

**Rejected.** `super_editor` and similar packages, which keep a document of their own instead of the Markdown source. Opening and saving could then change a file the user did not edit.

**Check by hand.** Spanish accents and dead keys, and an input method such as Japanese, on a real Windows PC.
