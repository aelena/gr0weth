# M1: texts as files

**Choices**, each easy to reverse:

- **The title** is the first line when that is a `# heading`, and the name of the file otherwise. A new text gets both from the title it is given. Changing the heading does not rename the file.
- **No database yet.** The texts are read into memory when the folder opens, and searched there. The spec plans an SQLite index, which is worth its weight only for folders far larger than one person's texts.
- **Saving** comes one second after typing pauses, every five seconds while it does not, and on changing text, leaving the window and closing. The new file is written beside the old one and then takes its place.
- **A file nobody edited is never written.** An edited one keeps its byte order mark and its kind of line ends. A file with both kinds gets Windows ones.
- **When another program changed the file too,** the text on screen is saved under its own name, and the other version beside it as `… (other version).md`. The app says so.
- **Files that are not UTF-8** are left out of the list and named in a notice, because saving would spoil them.
- **`*.notes.md` and hidden files** are not listed as texts.
- **There is no delete or rename.** Explorer does both, and the list follows.
- **On a phone or tablet** the texts are in a folder of the app's own, until M5.
