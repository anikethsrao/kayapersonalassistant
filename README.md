# Kaya 🦊

A small desktop fox who briefs you on your tasks (TickTick or Apple Reminders) and today's calendar the first time you use your Mac each day.

## Using her
- **Click** Kaya to open or close today's briefing. **Drag** her anywhere. **Right-click** her, or use the paw icon in the menu bar, for the menu.
- Tick the circle next to a task to complete it in TickTick or Reminders.
- The red badge shows how many tasks are overdue or due today.
- Her moods: ❗ alert (something is overdue), ✨ happy (all done), 💭 thinking (loading), 💤 sleepy (late at night).

## When she briefs you
Once per day, which starts at 4am. She briefs you on whichever happens first: logging in, unlocking, waking the Mac, or your first keyboard/mouse activity of the day. If the network isn't ready yet, she retries a few times.

## Setup
1. **Tasks:** the first time Kaya opens, Settings asks where your tasks live: **TickTick** or **Apple Reminders**. Kaya uses one at a time, and you can switch later.
   - **Apple Reminders:** click Allow access. Kaya shows open reminders from every list and adds new ones to your default list, or to the list picked under "New reminders go to". Name a list when you ask ("add milk to my Groceries list") and it goes there instead.
   - **TickTick:** click **Sign in with TickTick**. Your browser opens, you sign in to your own TickTick account and approve Kaya, and you're connected (the token is stored in your Keychain). This button appears when the build has built-in app keys (see *TickTick app keys* below). "Other ways to connect" (or a build without keys) lets you paste a TickTick API key (TickTick → Settings → Account → API Token) or use your own developer app's Client ID & Secret with the redirect URL `http://localhost:47615/callback`.
2. **Calendar:** TickTick's public API only exposes tasks, so meetings come from Apple Calendar (any account synced to this Mac). Allow access when asked.
3. **Launch at login:** toggle it in Settings.

## Building
```bash
./build.sh            # -> build/Kaya.app
./build.sh install    # also copies to ~/Applications and replaces a running copy
```
Requires the Xcode Command Line Tools (Swift 5.9+), macOS 14+. On-device requests are only compiled in with the macOS 26 SDK (Xcode 26), and only run on macOS 26+ with Apple Intelligence on.
`Kaya --render-preview <dir>` writes PNGs of every mood and a sample briefing.

### TickTick app keys

The one-click sign-in uses one TickTick developer app (redirect URL `http://localhost:47615/callback`). Its keys are kept out of this public repo: `build.sh` reads them from `~/.config/kaya/ticktick.env` (or the file named by `KAYA_TICKTICK_KEYS`) and compiles them in:

```
TICKTICK_CLIENT_ID=...
TICKTICK_CLIENT_SECRET=...
```

Anyone with the built app could extract the secret, so only share builds with people you trust. If it leaks, reset the secret in the TickTick Developer Center and rebuild.

## Talking to Kaya

Say **"Hey Kaya"** and then your question, or press **⌘K** from Kaya's menu, or type in her chat bubble.
By default Kaya hands your words to the local Hermes agent:
`hermes chat -c Kaya --create-if-missing -Q --query-file -`.
One named session ("Kaya") keeps the conversation's memory.
She shows the reply and reads it aloud.

- Speech is recognised **on this Mac**. Kaya won't listen if on-device recognition isn't available.
  Only what follows the wake word goes to Hermes.
- Kaya's chats use Hermes's default model (currently Claude Haiku).
- Kaya sends a short context line with each question: the time, today's open tasks and today's events.
  This lets Hermes answer "what's on my plate?" questions.

### Picking Kaya's brain (Settings → Brain)
Hermes is the default. You can pick **Apple** (the on-device model: free, private and nothing leaves your Mac, but the least smart, and it sees only the last 6 messages plus your notes), or a cloud model with your own API key:
- **Claude**, two ways (chosen under Claude in Settings → Brain):
  - **Log in with Claude** (default): uses your Claude subscription instead of an API key, through the `claude` (Claude Code) program on your Mac.
  Click **Log in with Claude** and approve in your browser (the page says Claude Code, since that's what signs in). It counts toward your plan's limits
  (and can use paid extra usage if you've turned that on). Kaya never sees the login, ignores any API key, and won't
  run it unless it's signed in with a plan. It's chat only, with every tool off. Haiku by default; Sonnet and Opus are in Settings.
  - **API key**: pay as you go with a key from the Claude Console.
- **Gemini** (Google) or **OpenRouter** (one key for Claude, Gemini, GPT, Llama and more), with an API key.
- Paste the key in Settings → Brain. It's checked, then stored in your Keychain and only sent to that provider.
- The model list is sorted cheapest first, and the cheapest is used until you pick another
  (Claude Haiku, Gemini Flash-Lite, or OpenRouter's cheapest paid model from well-known makers).
  OpenRouter lists every model it offers, with a search box to find one by name.
- OpenRouter can be limited to providers that don't store or train on your messages (on by default).

Apple's model, Claude and the other cloud models forget everything between requests, so Kaya keeps the memory on your Mac in
`~/Library/Application Support/Kaya/memory.json` and sends it along with each message:
- **Recent chat:** the last 20 messages, word for word.
- **Summary:** once there are 30, the oldest are folded into a short summary (under 1,500 characters) that's rewritten as it grows.
- **Notes about you:** up to 25 short facts (routines, people, preferences), updated at the same time.
  You can see and delete them in Settings → Brain, or forget everything.

Chats with Hermes are recorded too, so switching brains keeps the thread going. Hermes also keeps its own memory.

Weather and task requests (add, check, complete) are still handled on your Mac by Apple's model when it can, because they're fast and use real data. Those answers go into the same memory, and a short follow-up ("what about Bengaluru?" after a weather question) is understood from the message before it. Simple questions and chit-chat go to the brain you picked, unless that brain is Apple. Each message also tells the brain your time zone.

### Adding tasks and reminders
Ask "remind me to call the dentist tomorrow at 3" or "add milk to my list" and Kaya adds it to your TickTick Inbox or your Reminders list.
The brain can't reach your task app itself, so it writes a `KAYA_ADD_TASK {...}` line in its reply and Kaya does the adding with her own TickTick key or Reminders access.
In TickTick a timed task gets a reminder at its due time, and an all-day one at 9am that day. In Reminders a timed one alerts at its due time and an all-day one gets Reminders' usual all-day notification.
If the add fails, or Hermes answers without asking Kaya to add anything, Kaya says so in red in the chat.

### Simple requests stay on your Mac
On macOS 26 or later with Apple Intelligence on, Kaya uses Apple's on-device model (Foundation Models) to handle simple requests herself, without Hermes:
- **Add:** "remind me to call mom tomorrow at 5" adds it straight to TickTick or Reminders.
- **Check:** "what's on today?", "anything overdue?", "what do I have Friday?", "what's in my inbox?" reads your tasks (undated ones included).
- **Complete:** "mark call mom as done" finds the task and asks "Mark *Call mom* as done?" first. If a few tasks fit, she lists them and asks which one.
- **Quick questions:** small talk, the date or time, simple math and conversions, word meanings and well-known facts are answered by Apple's model in Kaya's voice. If it isn't confident, or the question needs live information, it goes to Hermes.
- **Weather:** "what's the weather?", "do I need an umbrella tomorrow?", "weather in Montreal on Friday" are answered from [Open-Meteo](https://open-meteo.com) (free, no key; weather data by Open-Meteo.com, CC BY 4.0) in °C and km/h. Your home city is set in Settings → Weather (Toronto by default), and the morning briefing adds a one-line forecast.

Anything else, anything the model isn't sure about, and every Mac without Apple Intelligence goes to Hermes as before.
These turns don't appear in Hermes's conversation memory.

## Kaya's voice (Kokoro)

Kaya speaks with **Kokoro "Bella"**, a voice model that runs entirely on this Mac.
If it isn't installed, Kaya offers it in her bubble ("Want my real voice?") and in Settings → Voice.
Clicking Download runs the copy of `setup-kokoro.sh` inside Kaya.app; you can also run `./setup-kokoro.sh` yourself.
It installs into `~/Library/Application Support/Kaya/kokoro`: a Python venv with `kokoro-onnx` and the ~350 MB model.
If the Mac has no Python 3.11–3.13, it first downloads a private copy of Python (python-build-standalone, ~23 MB,
checked against a pinned SHA-256) into that folder, so nothing else needs installing.

A small helper (`Resources/kokoro_server.py`) does the speaking. It uses about 600 MB of RAM, so Kaya starts it only when
a spoken reply is on its way and quits it after five quiet minutes. The first reply after a break can start a little later.
Replies are spoken sentence by sentence.

Pick another Kokoro or Apple voice in Settings → Voice & Hermes.
If Kokoro is missing or fails, Kaya falls back to an Apple voice.
`Kaya --say "text"` speaks one line in the current voice, for testing.
