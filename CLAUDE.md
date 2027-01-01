# Gr0weth

A local-first Markdown editor with an assistant that suggests and never drafts. Flutter. Windows first, then macOS, iPad and Android. Gr0weth is a working name: keep the display name in one constant, and settle the application ID before the first release.

## Read before coding
- `docs/SPEC.md`: what the app does. Section 9 lists what is open, section 10 what is out of scope.
- `docs/DESIGN.md`: how it looks. Binding for every screen.
- `docs/MILESTONES.md`: build order and acceptance checks. Work on the current milestone only.
- `docs/decisions/`: results of trials and decisions. These override the spec where they differ.

## Rules
1. The app is fully usable offline, except for a cloud AI provider. Writing never waits on the network.
2. The `.md` files are the truth. The index can be deleted and rebuilt at any time.
3. Never change a file the user did not change. Never overwrite a change made by another program without saying so.
4. No action drafts, continues or rewrites the user's text. `apply` exists only for spelling, punctuation and grammar.
5. A quote is shown as a quote only if it comes from a source passage the app holds. What a model remembers is marked `unverified`.
6. Nothing is sent to an AI provider without a user action, and every request can be inspected.
7. Secrets go in platform secure storage only: never in files, the index, logs or the repo.
8. All colours, type sizes and spacing come from the design tokens. No literals in widgets, no default Material look.
9. A new dependency must support Windows, macOS, iOS and Android, and is recorded in `docs/decisions/`.

## Commands
- `dart format lib test tool`, `flutter analyze` and `flutter test`: must pass before every push
- Windows builds and the typing measurement run in GitHub Actions
- After a change to the interface: `flutter test --update-goldens test/ui`, and look at the images
