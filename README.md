# Gr0weth

*A working name. The final one is still to be chosen.*

A quiet, local-first Markdown editor with an assistant that reads and suggests, and never writes for you. The companion of [Scholion](https://github.com/aelena/scholion): there you read and annotate, here you write.

**Status:** early development. It opens a folder of `.md` files, and writes, saves, searches and checks spelling on Windows. Links and the assistant are not built yet.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="test/ui/goldens/writing_wide_dark.png">
  <img src="test/ui/goldens/writing_wide_light.png" alt="The writing screen: texts on the left, the text in the middle, suggestions on the right">
</picture>

- **Your texts are `.md` files** in a folder of your own.
- **The assistant stays in the margin.** Corrections, editorial remarks, quotes and parallel ideas, only when you ask.
- **Texts link to each other** with `[[Title]]`.
- **Windows first**, then macOS, iPad and Android from the same Flutter code.

| Document | Contents |
|---|---|
| [Specification](docs/SPEC.md) | What the app does, its Markdown marks and its rules |
| [Design](docs/DESIGN.md) | How it looks, on top of Scholion's design |
| [Milestones](docs/MILESTONES.md) | Build order and acceptance checks |
| [Decisions](docs/decisions/) | Trials and choices, and why |

## Build

With [Flutter](https://docs.flutter.dev/get-started/install) 3.50.4, on Windows:

```sh
flutter pub get
flutter run -d windows
```

Each CI run keeps a Windows build under **Artifacts**.
