# M5: macOS, iPad and Android

**Checked in CI** on every push: the app builds for all of them. On macOS it also runs the tests, types into 50,000 words, tries the spell checker, and opens a folder. **Nobody has tried it by hand** on a Mac, iPad or Android device yet.

**Choices**, each easy to reverse:

- **No sandbox on macOS.** In a sandbox the app would lose the user's folder at every start, unless it keeps a permission for it. The App Store demands a sandbox, so this changes if the app goes there.
- **The macOS build is not signed.** The first time, it opens with right click and `Open`. Signing needs an Apple developer account.
- **On an iPad or iPhone** the texts are in the app's own folder, which the Files app shows under `On My iPad`. Choosing a folder in iCloud or OneDrive is not there yet.
- **No iPad build to install.** That needs signing with the owner's Apple account.
- **On Android** the texts are in a folder that only the app sees, so they can be got out only by copying. To be solved before anyone writes there in earnest.
