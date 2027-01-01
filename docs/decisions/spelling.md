# M0: spelling on Windows

**Question.** How is spelling checked on Windows, where Flutter's own service does not work?

**Choice.** With the spell checker of Windows itself (`ISpellChecker`), through a small native part of the app. To be built in M1. It works offline, needs no dictionary of ours and knows the words the user has added in Windows.

**Tried** on 2027-01-01 with `tool/spelling/check.cpp`, in CI. It found the one mistake in an English sentence.

**Limit.** It only knows the languages installed in Windows. The test machine has no Spanish, so Spanish was not tried. When the language of a text is missing, the app says so and how to add it, and marks nothing.

**Elsewhere.** macOS and iOS have a spell checker of their own, and Flutter's service covers Android and iOS.

**`correct`** stays as the assistant's word for grammar and punctuation, which this does not check.

**Check by hand.** Run the trial on the owner's PC, with Spanish.
