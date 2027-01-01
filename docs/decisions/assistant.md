# M3: the assistant

**Not tried yet:** a real provider. The requests follow each provider's documentation of December 2026 and are tested against a server that answers in their shapes. Ask each one once with a real key before the release.

**Choices**, each easy to reverse:

- **`ask`** (Ctrl+J) opens the margin. Its words `correct`, `edit`, `parallels` and `deepen` ask about the selection, or else the whole text. `quotes` comes with M4.
- **What is sent** is that text, the task and nothing else: no title, no other texts. Private notes (`%%`) are left out. `sent` shows the whole request except the key.
- **The rules are kept by the app, not only by the prompt.**
  - Only `correct` has `apply`. A correction is left out when its words are not in the text, or when it changes more than about 40 letters or adds more than 12.
  - `apply` works while the passage stands in the text just once, and Ctrl+Z takes it back.
  - Quotation marks are taken from anything that is not in the user's own text, because nobody checked it.
  - Who or what to read is always marked `unverified`.
- **`keep`** adds the suggestion to `<file>.notes.md` beside the text, with the date, the model and the passage.
- **Default models** are only what the field starts with: `claude-opus-5-6`, `gemini-3.8-flash` and `gpt-6.3-astra`. Ollama has none, because it depends on what the user has installed.
- **The key** is kept for each service and address, so a new address never gets the key of another. It is only sent over https, or to the user's own computer. Redirects are not followed.

**Worth knowing**

- Claude Opus 5.6 needs an account that lets Anthropic keep data for 30 days. With zero data retention, choose `claude-opus-5-5`.
- When an Anthropic model declines a harmless text by mistake, Anthropic lets another of its models answer (`fallbacks`). The note kept names the model that answered.
- Gemini is asked through `generateContent`, which Google now calls legacy but still documents.
- On macOS the secure storage needs a signed app, which comes with M5.
