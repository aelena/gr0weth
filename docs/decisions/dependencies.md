# Dependencies

Every dependency supports Windows, macOS, iOS and Android.

| Dependency | Licence | Why |
|---|---|---|
| Flutter 3.50.4 | BSD-3-Clause | The framework, in the version Scholion uses. Pinned in `.github/workflows/ci.yml` |
| `material_ui` | BSD-3-Clause | App shell and theme. By the Flutter team. Its own look is switched off in `lib/design/theme.dart` |
| `file_picker` 13.6 | MIT | Choosing the folder of texts. As in Scholion |
| `path_provider`, `path` | BSD-3-Clause | Where the app keeps its settings, and joining paths. By the Flutter and Dart teams |
| `flutter_secure_storage` 11.2 | BSD-3-Clause | The key for the assistant, in the secure storage of the system. Needs the ATL part of Visual Studio to build for Windows |
| `url_launcher` 6.3 | BSD-3-Clause | Opening a web address, or a book in Scholion. By the Flutter team |
| `sqlite3` 3.9 | MIT; SQLite itself is public domain | The index of the books. Brings its own SQLite with FTS5. As in Scholion. The build downloads it from the package's GitHub releases |
| `pdfium_flutter`, `pdfium_dart` 0.4, `ffi` | MIT, BSD-3-Clause; PDFium itself is BSD-3-Clause and Apache-2.0 | The text of PDFs. The part of `pdfrx`, which Scholion uses, that is needed without a viewer. The build downloads PDFium |
| `archive` 4.8, `xml` 7.4 | MIT | Reading EPUBs |
| `crypto` | BSD-3-Clause | The `book_id`, as Scholion makes it. By the Dart team |
| `flutter_lints` (development only) | BSD-3-Clause | Analyzer rules |

**Fonts.** Cormorant Garamond, EB Garamond and IBM Plex Mono, under the SIL Open Font License 1.1, copied from Scholion with their licence texts.

**From Scholion.** `lib/design/`, `lib/writing/formatting.dart` and most of `lib/writing/markdown_look.dart` began as copies of its files, which are GPL-3.0-or-later and by the same owner. The licence of this app is still to be chosen.
