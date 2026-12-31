# A text field's session

Every shell drives one `InputSession` (`Sources/AllInOneIMECore/Session/`) per text field: it adapts its platform's
events to `SessionEvent`s and applies the `SessionOutput`s that come back. The input logic is the session's: the
`Composer`, and what goes on around it (secure input, the app taking the marked text, the settings and the commands read
again, dead keys, a selection moved under a command, level two refused during secure input, notices, the candidate
panel, saves and their outcomes, the web page `@agent` takes along).

```swift
let session = InputSession(services: services, deliver: { event in
    queue.async { apply(session.handle(event).outputs) }       // the session's own thread: the Mac's main queue
})
let response = session.handle(.key(key, context))              // response.handled: false, the app gets the key too
apply(response.outputs)
```

A change of the modifiers (`.modifiers`) is the app's too, `handled` false, but for the right Option's on its own
while pinyin is typed with shape codes on, whose tap types "`" (`Composer.shapeCodeTap`): its press (before it is
known to be a tap) and its release are both the session's alone, `handled` true, and the shell keeps them from the app
as it keeps a key (the Mac's controller returns it from `flagsChanged`). Both or neither
(`Composer.tookModifierChange`): an app that follows the modifiers from their changes never gets a press without its
release. Once another modifier's change has told the app the key is down, its release is the app's too.

## Threads

The session is used from one thread only; it is no actor, and the core has no `@MainActor`. What it starts that answers
later (`SessionTasks`: level two's streams, script extensions, `list` commands, `@open`'s searches, recipients, the web
page, notes, reminders, messages, screenshots, the programs' check) runs off that thread and answers through `deliver`,
from any thread, as `SessionEvent.task`; the shell hands each back on the session's thread. Work in a slot (a request,
a list, a search as typed, recipients, the script's run) is one at a time: a newer one stops the one before, and what
the older one still sends is dropped. Timers are outputs too (`startTimer`): the shell calls back with
`SessionEvent.timer` when they're due; a newer one of a kind makes the older one's firing do nothing.

Still the process's, not a session's: the interface language the session sets from the settings (`UIText.choice`),
which it hands its panel (`UIText.language`) and its messages; a change of it is told on the main queue
(`.allInOneIMEInterfaceLanguageChanged`: at once when it was made there, else posted there), where a panel on screen all
along draws. On Apple platforms that is the main thread; elsewhere the main queue's work may run on another thread (on
Linux, after `dispatchMain()`), so the core asks the queue, not `Thread.isMainThread`. Where `@note` saves and the
agent `@agent` hands to, by name (`UIText.noteDestinationName`, `UIText.agentName`), too.

## What the field says

The core never asks the field in the middle of a key: each key carries a `FieldContext` the shell read before handing
it on. A shell where reading is cheap (or that has to send it all across a pipe) reads everything (`Parts.all`). One
where it isn't asks `fieldWants(for:given:)` and reads what it says, asking again until it says nothing more (three
times at most): first whether secure input is on (nothing else is read in a password field), then the marked text's
length when something is composed, where the selection is while a command is written on it, the selection and the
character before the caret when "@" may start a command, the character before the caret for `.` `,` `:` in pinyin, the
text around the caret when `@reply` may run, and once a field where suggestions may show, whether it's a password field
all the same (`passwordField`, told in `field`'s `secure`: rows show only once it's known to be none, and autocomplete
goes by the same answer). The Mac reads so: the selection with Accessibility, where the field doesn't tell it, only when
"@" may use it; a password field where secure input isn't on with Accessibility (`AXSecureTextField`), only when asked,
and with each read autocomplete's pause makes.

The magic key opens the commands at the start of a line (`Composer.opensList(after:)`: the start of the text, a line
break, or a zero-width filler); after a space or any other text it is typed as it is. There is only one
magic key: while a key combination is set (`Config.commandTriggerOn` false, `Composer.commandTriggerOn`) the character
never opens the commands, `magicKeyWants` asks nothing for it, and it is typed as any other symbol, in a command's text
too: it names no second command there (`triggerWhileOn` nil). Choosing a character removes the key combination.
A key combination, `Config.magicChord` (`Composer.magicChord`, matched in `handleOtherKeyDown` by `KeyShortcut.matches`), opens
the same panel anywhere: with nothing of the input method open it puts in what is being composed, then opens, never
reading the character before the caret (`magicKeyWants` asks only for the selection and where it is) and never putting
the trigger character into the field; with a panel open it is consumed, and a selection still being read goes on being
read, so holding the combination changes nothing. In a password field it goes to the app, as the character does.

What is before a run of characters typed straight in (`LastTyped.beforeRun`: what the magic key and `.` `,` `:` go by
should ⌫ take the whole run out again) is never read with a key. Where the run's first key didn't tell it, the session
asks for it once that key is answered (`readBeforeRun`, as `readPasswordField` is asked): the shell reads the two
characters before the caret off the main thread (the run's first one is in the field by then) and hands them back with
`SessionEvent.beforeRun` (nil: not read). Only in a field told to be no password field, never during secure input, in a
terminal or a password manager, nor where the field may still be behind an earlier ⌫. An answer that comes after the
field's next key is dropped; without one the keys do what they did before it was read.

A page can take the text out of its field by itself (a chat that has just sent the message), and the field then goes on
telling the old text before the caret. In an app of that kind (`SessionServices.emptiedUnseen`: browsers and Electron
apps) the session asks after Return, after a click and at the focus (`readCaretOffset`), and the shell answers with
`SessionEvent.caretOffset`: 0 when the field is empty now, nil when it is not, and it may answer more than once. The magic
key that comes next goes by it. An answer from before the last key, or one asked by a paste, is never used. Where the
shell itself puts text into the field that has the focus without a key (the Mac: a task's result, back in the box it was
asked in), it says so with `SessionEvent.textPutInWithoutKey`: what was known of the field ends, and the session asks again.

Such an app may give no answer at all (Chrome with its accessibility tree off), so the session also remembers what a
Return may have sent (`InputSession+SentText.swift`): the last character and where the caret was. While the field still
tells that same character at that same place, the text is taken as sent and the magic key opens its list. ← → ⌫ and Esc
keep the memory as long as the field still tells the sent text; any other key ends it, ↑ and ↓ only in the same app. An
answer of nil or more than 0 ends it too, so a shell sends one only when it has really read the field: nil because
nothing could be read turns this off. For it `fieldWants` asks for `.selectedRange` and `.beforeCaret` on Return, and
while something is remembered on ← → ⌫ and Esc, and for `.selectedRange` on the other keys; never in a password field
or during secure input. It asks for `.selectedRange` on an Option key as well, while `@reply` is being written.

`FieldInfo` comes with the focus: the app (its own settings: `AppProfile`), whether it's a terminal (it runs every line
it is given and pastes on ⌘V itself), whether it's a password field. Once the shell has said what it says of the focus
itself (the Mac: Translate as You Type on, in an app that translates always), it calls `tellBuiltinRenames()`: a custom
command renamed because a built-in has its name now is said once, last, so no notice of the focus takes its place. A
field that takes the focus again after `.close` starts over: its engine is made again, its work starts again.

## A key handed over twice

A shell asks `KeyEchoes` first, before anything else sees a key down (the Mac: `handleKeyDown`, after only the events it
posts itself to paste into a terminal). A copy, the same key, characters, modifiers and repeat at the very same event time,
no more than 2 seconds after the first, gets the first one's answer (taken, or the app's) and goes no further: neither
the session nor anything around it sees it, so a token (`#1`, then `7`) never takes a key twice. A held key's repeats and
a second press come at later times, never copies. Modifier changes, which Chromium and Electron hand over twice, have
`ModifierEchoes`.

## Outputs

| Output | The Mac |
|---|---|
| `commit`, `commitAfterKey`, `replace` | `insertText` (a terminal gets text with line breaks, tabs or other control characters as a paste); after the key; by range |
| `marked` | `setMarkedText`, and its watch for apps that take it on their own |
| `typeOut`, `moveCaret` | typed out like a person (`TypeOut.Typist`), the caret back into a snippet |
| `panel`, `notice`, `noticeElsewhere` | the candidate panel at the caret (`PanelModel`, below); a notice on its own; in the field typed in now, else at the pointer |
| `open`, `openAgent`, `openSettings`, `copy` | NSWorkspace, Terminal, the settings window, the pasteboard |
| `readClipboard` | read once the key is answered, never during secure input: `SessionEvent.clipboard` |
| `keyboardLayout` | the input language's layout told to the field |
| `startTimer` | `DispatchQueue.main.asyncAfter`, then `SessionEvent.timer` |
| `readField` | what the field says read once the event is done (secure input, the selection, the text around the caret), then `SessionEvent.field` with the same `id` and `focus` (the session drops an answer for a field that has lost the focus since) |
| `ghost` | autocomplete's suggestion in gray after the caret, a window of its own (`GhostOverlay`); where the field tells no caret rect, a line of the candidate panel; with too little room for its text after the caret, nothing, and `SessionEvent.ghostNotShown` (it ends unseen, Tab is the app's) |
| `platform(.startVoice …)` | dictation (macOS 26's speech recognition), `SessionEvent.voice` as it hears; never while voice input is off (`Features.voiceInput`, off for now) |

## Autocomplete

Autocomplete (`Autocomplete`, `InputSession+Autocomplete.swift`) is the session's, around the composer: after a key that
put text into the field, a pause (`TimerID.autocomplete`); once it's over, the field is read (`readField`, answered with
`SessionEvent.field`), and a suggestion kept for its text is shown, or a request starts in the autocomplete slot
(`SessionTasks.autocomplete`), which every key stops. The answer (`TaskUpdate.suggested`) is the `ghost` output. Before the
composer has a key, Tab takes the suggestion (`commit`) and Esc takes it down; after, text that is its start takes it on
(typed along), anything else ends it, and while something is composed it's held, its rest coming back if what goes in is
its start. What is kept across fields and launches (the suggestions, what is learned per app, the counts) is
`SessionServices.autocomplete` (`AutocompleteStore`); the time it goes by, `SessionServices.uptime`. The shell draws the
suggestion and reads the field; the Windows engine, which doesn't run the session yet, has neither.

In a chat app a request may carry the last messages above the field. The shell gives them with
`SessionServices.recentMessages`: called on the main thread with the app, it answers at once, with a reader
(`Autocomplete.MessagesReader`) or nil for an app it can't read without waking it (the default: no messages anywhere).
The session runs a reader only when a request is about to go, never for a key, a kept suggestion, an inline answer
or a reminder's offer. It may ask whether there is one on a key too, to know which kept suggestions fit, so giving it
must be cheap and read nothing. It asks only where `autocompleteMessagesReader` allows it: the autocomplete switch on, a cloud
provider, a chat app that tells its fields, `Config.agentPageContext` on, a field told to be no password field, no
secure input, no click or scroll in the last second. A key that only the app saw (`keyPressedWithin`, more than 0.05 s
after the session's last key) may have changed the chat or the text: then nothing is asked for at all.
`SessionTasks.autocomplete` runs the reader off the main thread and waits for it for `Autocomplete.messagesWait` (0.3 s)
at most; then the request goes without messages and a later answer is thrown away.

What a reader does, in any shell:

- It returns whole messages, oldest first, `Autocomplete.messagesRead` (700) characters at most, each with its `speaker`
  where the app shows the sides (`.me`, `.them`), else `.unknown`; `time` stays nil. Only rows of the chat the field is in;
  a message it couldn't read to its end is left out, except one longer than the limit, which keeps its end.
- It asks `stopped()` before each call to the system and ends once it is true: a key, another field, a password field or
  the end of the wait set it. It ends by itself after `Autocomplete.messagesBudget` (0.2 s), and no single call may take
  long: Core can stop waiting for a reader, but it can't end one.
- It returns nothing when a key or a mouse button was used since it was made, or when it isn't sure of the field.
- It only reads: it wakes nothing, sets nothing, moves no focus, and logs no text.

Core does the rest (`Autocomplete.outgoing`): the settings are checked again (with Amazon Bedrock after the wait for the
credentials), the user's own messages are found by "Your name", the messages go through `Egress.check` in one call with
the text around the caret, and the newest whole ones that fit in `Autocomplete.messagesSent` (600) characters are sent
as data in a `<conversation>` block. They live only in the request's task: never in the session, `AutocompleteStore`, a
file or the log, which gets their count, their length and the time. Without messages the request is the one of any other
app. An answer that repeats a message or brings a link shows nothing. Where messages can go along
(`autocompleteTakesMessages`), no suggestion is kept for later and no kept one is shown; only one that Esc took down is
remembered. In every app, an answer isn't shown when the user clicked, scrolled or pressed a key since it was asked for
(`buttonUsedWithin`, `pointerUsedWithin`, `keyPressedWithin`: a shell gives the last one too, for shortcuts the session
never sees).

A switch that turns autocomplete on says what goes and where: `Autocomplete.Words.destination`, or `destinationLines`, one
line for each sentence, where only one line fits.

Inline answers (`InlineAnswer`, InlineAnswer/, `InputSession+InlineAnswer.swift`) come first where autocomplete is on, with
no AI needed: a sum after its `=`, a day, a time in another zone, a measure or a Unix time that ends the caret's line gets
its answer as the same `ghost`, on the key that completes it, and nothing is asked for that text. They go by the text the
key's `FieldContext` told (`inlineAnswerWants` asks for `text` only with a key that would complete one), else by what the
last read knew; where neither tells it (a composition put in), the field is read at once (`readField`), not after the
pause. Any key but Tab takes an answer down. A kind not taken 10 times in a row in an app stops there
(`Autocomplete.Learning.answersNotTaken`); none of it is in the counts. The time zone and region are the system's
(`SessionServices.inlineAnswerPlace`), the time `Platform.current.clock`'s. Each kind is a `Finder` in
`InlineAnswer.finders`, its units, zones and phrases rows of a table. Where the system answers sums in the field itself
(`SessionServices.systemAnswersSums`: macOS in its own text fields), none is shown and nothing is asked: two answers at one
place replaced the sum.

A promise with a time (`PromiseReminder`, PromiseReminder/, `InputSession+Promise.swift`) offers a reminder in the same
places, after inline answers and before a request: 0.6 s after the last key, or at once on closing punctuation. It comes
as `.offer(SessionOffer)`, not as a `ghost`: its `text` is a label for the shell to draw apart from the sentence, never
text to insert. Tab adds the reminder (`SessionServices.addReminder`) and leaves the text as it is; any other key takes
the label down. Offers not taken 5 times in a row in an app stop there (`Autocomplete.Learning.promisesInARow`). What
counts as a promise is told by word lists, one `PromiseLanguage` for each language.

Rules made for a language act only on a line in it (`TextLanguage`): a line with kana or Hangul gets sums and Unix times,
which have no language, and no date, zone, unit or reminder.

## Suggestions

Suggestions (`InputSession+Suggestions.swift`, Suggestions/) are the session's too, around the composer: the token typed
into the field since a boundary (what went in with each key: the app's typing of it, the input method's commits; a
space, a mark, ⏎, an arrow, a click, another field end it), the rows its sources have for it (plugins' lists and live
queries; in Code, the input after the languages (`Composer.coding`, `Config.codingLanguage`), its language's pack and
the field's own words, `FieldContext.text` read once typing pauses), drawn as the candidate panel's rows (`panel`, the
session's own while nothing is composed, the chosen row its `highlighted`), the keys they take, one set in every app
and input (decision 31, `suggestionsBeforeKey`: the first row that puts something in chosen from the start, ↓ ↑ move
it, ⏎ or Tab puts it in, → or Esc hide the rows for the token; never a digit), Code's word held as marked text where
its rows may show (decision 33: `codeHoldsTheWord`, the composer's draft as `Composer.codeWord`, Composer+CodeWord.swift;
the token's end, a row put in its place, → or Esc and any key that ends it putting it in as typed, as the command list
does with what follows its trigger), what a row puts in (its source's
templates for the app's class, `SuggestionsAppClass`, or the user's choice: `SuggestionsSettings.insert(for:)`), a
source's prefix of letters and a dash typed in pinyin, which ends the composition as typed at its dash
(`Composer.finishesSuggestionPrefix`, `suggestionsPrefixFinished(by:)`), and the long press of Shift that turns Translate as You Type on or off (`TranslateMode.ShiftHold` on the
session's clock; the mode is the shell's: `SuggestionsServices.setTranslateAsYouType`; in Code it says it can't run
there). What every field of a launch shares is `SuggestionsServices.store` (`SuggestionsStore`: each source's
list, its failures and pause, its queries' answers; a 0600 cache file per source in `cacheFolder`). Plugins' scripts run
off the session's thread (`SuggestionsServices.runtime`, the shell's `PluginCompletionRuntime`, on Dispatch's threads);
what they answer is left in the store and every field with the focus is told (`TaskUpdate.completionsAnswered`), so a
list loaded for one field shows in the next. Its timers are `TimerID.suggestions` (the long press, a query's pause,
a list's refresh, back-off or pause); its rows hold the caret: no ghost text while they show, none in Code
(`autocompleteMayRun`). Where no rows may show (no source enabled, the input not Code), a key asks nothing of the pointer
for the token, as autocomplete off does nothing for a key. The Windows engine, which doesn't run the session yet, shows
no rows.

## The candidate panel

The `panel` output (and `InputSession.panelModel()`) is a `PanelModel` (`Session/PanelModel.swift`), which
`PanelPresenter` makes of the composer in the interface language and with the key names it is given:
`PanelPresenter(config:language:terms:…)`, the session handing it `UIText.language` (set from the settings) and
`Platform.current.terms`. Neither it nor `SessionText` reads the process's language: two sessions can show theirs in
two. What is structure is data, for each shell to lay out and draw its own way:

| Field | What it is | The Mac draws it |
|---|---|---|
| `chip` | Translate as You Type's chip: the language typed and the one it goes into, each a part to click | a pill on top |
| `handoff` | where an `@question` conversation can go on: a `title`, and `choices`, each a `shortcut` ("⌘1", "Ctrl+1") and a `name` | its title small, then each choice its shortcut on a small keycap (the footer's) and its name, four a line (three when there are more); a click on one is `.handoff` |
| `input` | the line of input: a `prompt` ("refine › "), the `text`, the `caret` in characters into it (nil: none, the command sent) | one line, "▏" at the caret |
| `header` | lines above the rows, each its own: the selection, what the draft has attached (two for a screenshot), the refinements | one under the other, small |
| `rows` | `label`, `text`, `comment`, `kind` (candidate, original, translation), `isComplete`, `icon`, `pickable`, `choice` | a column, or side by side (`horizontal`) |
| `highlighted`, `transcript` | the row picked; the rows are a conversation (no taller than half the screen, scrolled to the last) | |
| `status` | `none`, `loading`, `hint`, `list` (a hint and its items), `error` | under the rows; a list's items after "· " |
| `candidates`, `candidatesHighlighted` | the pinyin candidates on one line while they are composed with rows that aren't them (one @'s, after the magic key; the results, or a conversation, a follow-up is typed after), and the one highlighted on it (what Space picks; ← → move it, the line a row in either layout) | on the side nearest the caret, the rows on the far side: below the caret at the top, under the input line (the header still just above the rows); above it under the rows and the status, just above the footer; as small as the header; pills, the highlighted one tinted |
| `footer`, `detail` | what the keys do; on its right the page, the time a result took, a notice | |
| `showsSettings` | the command panel's way to the settings, never a row | a small gear at the right end of the footer line |

A click on a row: the shell sends `.pick` with the row's index, and the session picks its `choice` (what
`Composer.pickClicked` takes: the row's own index, a conversation's answer by its round, none for its question; while a
follow-up's pinyin is composed after results, the result, not a candidate). A click on one of `handoff`'s choices: the
shell sends `.handoff` with its place (one-based), and the session goes on there as its shortcut does
(`Composer.handOff(digit:)`). A click on the gear: the shell sends `.openSettings`, and the session does what the settings
command does; a sentence typed after the magic key (it has a space, or more than 8 characters) goes into the field as
typed first, as Esc leaves it, when nothing is selected. That has to be known: the app told with the magic key an empty
selection (a terminal needs none), only blanks, or the range 0..<1 (the line end of an empty box in Slack), and a read
after the key, which the click waits for, found nothing or only blanks; after an empty selection the read must not have
been ended by another key either. Otherwise nothing goes in.

An icon (`IconToken`) is a `color` and one `glyph`: `.builtin`, one of the core's own icons named for what it stands
for (`IconToken.Builtin`: its names are the list a shell maps to its icon set; `appleSymbol` is each one's SF Symbol),
or a symbol in SF Symbols' vocabulary (a custom command's, a plugin's, a script extension's own), an emoji or an image
file (a script extension's), each with the built-in it falls back to (`fallback`) where the platform has no such symbol
or can't read the image.

The keys and places the text names are the platform's (`Platform.terms`, `PlatformTerms`): `.mac` writes ⌘C, ⌃V, ⌘R,
⌘1–⌘3, right ⌥, "Tap ⌥", ⌥Space, ⏎, ⇧⏎, ⌫, "this Mac", Terminal and calls `.app` bundles apps; `.windows` Ctrl+C,
Ctrl+V, Ctrl+R, Ctrl+1–3, right Ctrl, "Tap Ctrl", Ctrl+Space, Enter, Shift+Enter, Backspace, "this PC", a terminal and
the Start menu's `.lnk` and `.exe` files (a row that Return picks, a message to send or an issue to open, has the key as
its label too). Esc, Tab, the arrows and the digits are written the same everywhere. A recorded action key reads on
Windows as it is pressed there, whichever system recorded it (`PlatformTerms.name(_:space:)`: the Mac's ⌘J is Ctrl+J,
its ⌃⏎ Win+Enter); on the Mac as it was recorded. Which key does what is the composer's (`Composer.modifierRoles`,
which the shell sets): the presenter and the session's messages name the keys by its roles, whatever roles the terms
came with, so the text names the keys the composer acts on. The settings document names the keys and places of the
platform it is made for (`SettingsSchema.terms`: on Windows Enter, a terminal window, this PC, `cmd /c`, the Credential
Manager, `%USERPROFILE%`), and its paths as that platform writes them, whatever the system it is made on (on Windows
`%APPDATA%\AllInOneIME\jargon.txt` for the jargon list's default, backslashes: `SettingsSchema.shown(path:)`). Other
text outside the panel and the composer's messages still names the Mac: `@settings`' "⏎ opens Settings", `@doctor`'s
and some errors' ("no key for it on this Mac", "Run `aws sso login` in Terminal").

## Services

`SessionServices` is what the session asks of the system or has it do: the settings, what is kept between fields and
launches, level one's engine, the language packs, programs, plugins and extensions, script runs, Terminal, notes,
reminders, contacts and messages, the web page, the secret store's keys. Its defaults do nothing and keep nothing; the
Mac fills it in (`SessionServices.mac`), a test with stand-ins (`FakeHost` in `AllInOneIMETestSupport` drives a session
as a shell does; `InputSessionTests` run on every platform).
What a session learns about apps is apart from the settings: `SessionServices.learned` (`LearnedStore`, Learned.swift),
the starting input a field's switches teach its app (InputSession+Learning.swift: switched with Shift before anything
is typed, to the same input in two fields in a row; the line that says so goes as the next key is typed, and is left out
where the hint about a needless switch was just shown) and what else is learned on the device, kept there only (the Mac:
`learned.json` in its data folder), never in config.json, never synced.

Still the Mac shell's: Translate as You Type's state shared by every field and its chip (`TranslateModeShared`), the
recording itself, typing out, drawing the panel, the input menu.

## The Windows engine

The engine (merged in 0.6.6/integration) drives a `Composer` through `AllInOneIMEWire`'s `ComposerSession` and
`EngineHost`, which repeat what the Mac's controller did before the session. To drive an `InputSession` instead:

1. **The names it shared with the session are settled** (done): its panel is the core's `PanelModel`, made by the
   core's `PanelPresenter` (`EngineHost.model(for:)`, in the interface language `EngineSettings.interfaceLanguage`
   picks and with `PlatformTerms.windows`; the composer's `modifierRoles` are `.windows`); the engine's own
   `PanelModel` and `PanelBuilder` are gone, and its drawing protocol is `PanelWindow` (`CandidateWindow`, `NoPanel`,
   the tests' `RecordingPanel`). A click on a row picks the row's `choice` (the last model's, kept with the session).
   The wire's `FieldInfo` and `FieldContext` are `WireField` and `WireContext` (§4 and §5.1 keep their names; the
   DLL's C++ `wire::FieldInfo` too).
2. **`ComposerSession` wraps an `InputSession`** and loses its own policy (the secure check, `MarkedTextWatch`, the
   selection-moved check, `applyIdentity`):
   - `keyDown` → `.key(event, context)`, the context from the frame's `ctx` with `read: .all`: `secure` = the field's,
     `markedTextTaken` = the composition no longer in the document (`ctx.comp` 0 where it was set: the watch the
     session no longer has), `selectedRange` = `ctx.selection`, `selection` = `ctx.selText` with it, `beforeCaret` =
     the last character of `ctx.before`, `text` = `FieldText(before: ctx.before, after: "")`; a modifier's key-down or
     key-up → `.modifiers(ModifierChange(key:modifiers:timestamp: t / 1000), context)`.
   - `focus` → `.focus(FieldInfo(app: field.app, terminal: isTerminal(field.process), secure: field.secure))`, then
     `tellBuiltinRenames()` (in place of `sessionFocused` and `applyIdentity`); `blur` → `.blur`; `endComposition`
     "terminated" → `.commit`, "timeout" → `apply(composer.appTookMarkedText())`; `close` → `.close`; a row clicked →
     `.pick`, scrolled → `.scroll`.
   - Outputs → the wire's: `commit` and `replace` → `commit(text:)` (a range once the wire carries one),
     `commitAfterKey` → `commit(text:afterKey: true)`, `marked` → `composition` (the caret, a `draft` or `converted`
     segment, `typed` from `composer.textAsTyped`), `typeOut` → `commit` (in one go, as now), `panel` → the engine's
     window and `panel(shown:)`, `notice` → its notice, `open`/`openAgent`/`openSettings`/`copy` → `SystemActions` with
     `allowForeground`, `readClipboard` → read on the queue after the key → `.clipboard`, `startTimer` → the queue after
     the delay → `.timer`, `platform(.startVoice)` → `.voice(.failed(notOnWindows, id:))`, `keyboardLayout` → nothing.
   - `deliver` enqueues on the connection's queue (the session's thread) and pushes the outputs while it has the focus.
   - The trust gate (§8: an untrusted client, a key not from the foreground) moves from effects to the services and
     outputs it guards: an untrusted session's services refuse to run, search, read the clipboard or send (their
     error is the notice), and its outputs that open or copy are dropped with the notice; a key's are held to the
     foreground the same way.
3. **`EngineHost` becomes the engine's `SessionServices`**: `converter` and `loadSettings` (`EngineSettings.current`),
   `levelOne` (`EngineRime.makeEngine`, `.starting` while it deploys, `.none` without it), `englishDictionary`
   (`RimeService.shared.englishDictionary`: with it the session puts English words among librime's candidates,
   `EnglishWordsEngine`), `learnEnglishWord` (`EnglishWords.learn` into the engine's `config.json`) and `englishTypedOnce` (one for
   all the engine's sessions, as the Mac's: a word is learned the second time, in any field; the engine does all three
   already, on the Composer: `EngineHost.levelOne` and `learn`, by the session's rule, `EnglishWords.learns`, with the
   field's `terminal` its own: a terminal's program or window, PowerShell ISE; the words typed in English mode the
   session follows itself, from the keys it is handed and what it puts in: `EnglishModeWords`, learned by
   `EnglishWords.learnsTypedInEnglish`, which the engine's Composer doesn't do yet), `runProgram` and `runPlugin`
   (this program as a child, `--run-js`, `--run-plugin`), `loadExtensions`, `searchFiles` (`SystemActions.search`),
   `runInTerminal`, `continueInAgent` and `launchInTerminal` (`SystemActions.launchInTerminal`), `noteDestination` (a
   folder or Notion; Apple Notes refuses), `addReminder`, `messageSender`, `startAgent`, `listAgents` and
   `recognizeText` refusing with "not on Windows yet", `secureInputActive` false (the field's own is `FieldInfo.secure`),
   `pastesInTerminal` false, `keyTranslator` nil (the DLL sends the dead key's text). Its `startConversion`, `consume`,
   `startScript`, `scriptEnvironment`, `oneLine` and `errorKind` go: they are `SessionTasks`'. Test mode's
   `ScriptedProvider` answers through a `converter` and `runProgram` of its own.
4. **The candidate window** (done; `CandidateWindow.swift`, `PanelIcons.swift`, `CAllInOneIMEPanel`) draws the
   core's `PanelModel` as it is meant, through its flat copy `AioPanelModel`:
   - `input` as its prompt (dimmed), text and caret (`inputPrompt`, `inputText`, `inputCaret` in UTF-16, from the
     caret in characters: `Input.utf16Caret`), the text wrapped, the caret drawn where DirectWrite puts that position
     (`HitTestTextPosition`);
   - `header` as its lines (`headerLines`), each its own;
   - `candidates` as one line (`candidates`) on the side nearest the caret, as the Mac's: under the input below the
     caret, under the rows and the status, just above the footer, above it (`aio_panel_render_png`'s `above`); the
     panel as big either way, drawn for the side it goes on before it is shown;
   - `handoff`: its title, then each choice's shortcut and name as a chip, the chips wrapping;
   - `Status.list`: `AIO_STATUS_LIST`, its items a line each under the hint; an error after "⚠", in its color;
   - a row's `icon` (`PanelIcons`): a built-in as a glyph of Segoe Fluent Icons (Segoe MDL2 Assets' code points, for
     Windows 10) white on a rounded square of its color (the Mac's system colors), a symbol's name mapped where Windows
     has one (else its `fallback`), an emoji drawn in the square's place (Segoe UI Emoji, in the row's text color where
     the font has none of its own), an image read with WIC off the window's thread (`fallback` until it is in, or when
     it can't be read; looked at again as the panel is drawn 2 s or more later, so a file changed or readable now is
     drawn as it is; two read at once, and another for those waiting once a read has run 1 s, 8 threads in all, so a
     share that doesn't answer holds up no other image; 64 kept, those being read too); a row's `choice` needs nothing
     there, the click's row index goes to `.pick` as it is;
   - `transcript`: the rows' text wrapped, the panel no taller than half the monitor's work area, the rows scrolled to
     the last one (or the highlighted one above), a rule where they are cut; a row out of sight takes no click;
   - from top to bottom as the model says (the status under the rows), a rule above the footer as the Mac's panel
     has; below the caret, or above it when there is no room below (and, while it stays up on the same line, above as
     long as it fits there, so it doesn't flip with each key); the footers' symbols come from DirectWrite's font fallback. `chip` stays empty: Translate as You Type is the
     Mac shell's.
   `AllInOneIMEEngine --render-panel DIR` draws `PanelSamples` (each of these) into PNG files, light and dark, at 96
   and 120 DPI, without a window (`aio_panel_render_png`).
5. **Its tests**: the wire goldens (`AllInOneIMEWireTests`) and the engine's (`AllInOneIMEEngineTests`) run on Windows
   against the session; where an output's order changes (a panel shown, then hidden, in one answer), the golden is the
   spec, not the code.
