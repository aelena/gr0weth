# M0: spelling on Windows

**Question.** How is spelling checked on Windows, where Flutter's own service does not work?

**Choice.** With the spell checker of Windows itself (`ISpellChecker`), through a small native part of the app, `windows/runner/spelling.cpp`. It works offline, needs no dictionary of ours and knows the words the user has added in Windows.

**Tried** on 2027-01-01 in CI. It found the one mistake in an English sentence. Every CI run tries it again through the app.

**Language.** Nobody is asked for it. The app takes the installed language that knows most words of the text, and shows it beside the number of words.

**Limit.** It only knows the languages installed in Windows. The test machine has no Spanish, so Spanish was not tried. When the language of a text is missing, the app says `no dictionary for this language` and marks nothing. It is added in the language settings of Windows.

**Elsewhere.** macOS, iPad and iPhone use the spell checker of Apple in the same way. Android has none in the app yet.

**`correct`** stays as the assistant's word for grammar and punctuation, which this does not check.

**Check by hand.** A Spanish text on the owner's PC.
