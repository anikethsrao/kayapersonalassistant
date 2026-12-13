# Kaya 🦊

A small desktop fox who briefs you on your TickTick tasks and today's calendar the first time you use your Mac each day.

## Using her
- **Click** Kaya to open or close today's briefing. **Drag** her anywhere. **Right-click** her, or use the paw icon in the menu bar, for the menu.
- Tick the circle next to a task to complete it in TickTick.
- The red badge shows how many tasks are overdue or due today.
- Her moods: ❗ alert (something is overdue), ✨ happy (all done), 💭 thinking (loading), 💤 sleepy (late at night).

## When she briefs you
Once per day, which starts at 4am. She briefs you on whichever happens first: logging in, unlocking, waking the Mac, or your first keyboard/mouse activity of the day. If the network isn't ready yet, she retries a few times.

## Setup
1. **TickTick:** Settings → paste your TickTick API key (TickTick → Settings → Account → API Token) → Connect. It's checked against TickTick and stored in your Keychain. (Alternatively, "Use a Client ID & Secret instead" walks you through a full sign-in with a registered developer app, using the redirect URL `http://localhost:47615/callback`.)
2. **Calendar:** TickTick's public API only exposes tasks, so meetings come from Apple Calendar (any account synced to this Mac). Allow access when asked.
3. **Launch at login:** toggle it in Settings.

## Building
```bash
./build.sh            # -> build/Kaya.app
./build.sh install    # also copies to ~/Applications and replaces a running copy
```
Requires the Xcode Command Line Tools (Swift 5.9+), macOS 14+. On-device requests are only compiled in with the macOS 26 SDK (Xcode 26), and only run on macOS 26+ with Apple Intelligence on.
`Kaya --render-preview <dir>` writes PNGs of every mood and a sample briefing.

## Talking to Kaya (Hermes)

Say **"Hey Kaya"** and then your question, or press **⌘K** from Kaya's menu, or type in her chat bubble.
Kaya hands your words to the local Hermes agent:
`hermes chat -c Kaya --create-if-missing -Q --query-file -`.
One named session ("Kaya") keeps the conversation's memory.
She shows the reply and reads it aloud.

- Speech is recognised **on this Mac**. Kaya won't listen if on-device recognition isn't available.
  Only what follows the wake word goes to Hermes.
- Kaya's chats use Hermes's default model (currently Claude Haiku).
- Kaya sends a short context line with each question: the time, today's open TickTick tasks and today's events.
  This lets Hermes answer "what's on my plate?" questions.

### Adding tasks and reminders
Ask "remind me to call the dentist tomorrow at 3" or "add milk to my list" and Kaya adds it to your TickTick Inbox.
Hermes can't reach TickTick itself, so it writes a `KAYA_ADD_TASK {...}` line in its reply and Kaya does the adding with her own TickTick key.
A timed task gets a TickTick reminder at its due time, and an all-day one at 9am that day.
If the add fails, or Hermes answers without asking Kaya to add anything, Kaya says so in red in the chat.

### Simple requests stay on your Mac
On macOS 26 or later with Apple Intelligence on, Kaya uses Apple's on-device model (Foundation Models) to handle simple requests herself, without Hermes:
- **Add:** "remind me to call mom tomorrow at 5" adds it straight to TickTick.
- **Check:** "what's on today?", "anything overdue?", "what do I have Friday?", "what's in my inbox?" reads TickTick (undated tasks included).
- **Complete:** "mark call mom as done" finds the task and asks "Mark *Call mom* as done?" first. If a few tasks fit, she lists them and asks which one.
- **Quick questions:** small talk, the date or time, simple math and conversions, word meanings and well-known facts are answered by Apple's model in Kaya's voice. If it isn't confident, or the question needs live information, it goes to Hermes.
- **Weather:** "what's the weather?", "do I need an umbrella tomorrow?", "weather in Montreal on Friday" are answered from [Open-Meteo](https://open-meteo.com) (free, no key; weather data by Open-Meteo.com, CC BY 4.0) in °C and km/h. Your home city is set in Settings → Weather (Toronto by default), and the morning briefing adds a one-line forecast.

Anything else, anything the model isn't sure about, and every Mac without Apple Intelligence goes to Hermes as before.
These turns don't appear in Hermes's conversation memory.

## Kaya's voice (Kokoro)

Kaya speaks with **Kokoro "Bella"**, a voice model that runs entirely on this Mac.
`./setup-kokoro.sh` installs it into `~/Library/Application Support/Kaya/kokoro`.
That folder holds a Python 3.13 venv with `kokoro-onnx` and the ~350 MB model.

Kaya keeps a small helper (`Resources/kokoro_server.py`) running so replies start quickly.
The helper uses roughly 300–500 MB of RAM.
Replies are spoken sentence by sentence.

Pick another Kokoro or Apple voice in Settings → Voice & Hermes.
If Kokoro is missing or fails, Kaya falls back to an Apple voice.
`Kaya --say "text"` speaks one line in the current voice, for testing.
