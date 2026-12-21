# Mochi 🐾 — a tiny Persian cat for your Mac

A small, fluffy white Persian cat that wanders around your desktop, a little stress buster while you work.
Native Swift/AppKit, one source file, no dependencies, no network access, no permissions needed.

![Mochi's poses](preview.png)

## Playing with Mochi

- **Drag** Mochi anywhere. They dangle while held, then stay put for a while before wandering off.
- **Pet** them by wiggling your cursor over them: purring, happy eyes and floating hearts.
- **Click** for a meow and a hop. **Double-click** for a nose boop and a slow blink ("I love you" in cat).
- **Click 5 times quickly** for zoomies.
- **Flick your cursor** fast nearby and they may pounce. Rest it nearby and they may come say hi.
  Their eyes follow your cursor.
- On their own they walk, sit, groom, loaf, yawn and nap.

From the paw in the menu bar (or right-click Mochi):

- 🐟 Feed a treat · 🧶 Toss a yarn ball · 🔴 Laser pointer
- 🫧 **Breathe with Mochi**: a 1-minute guided 4-4-6 breathing session
- Gentle self-care reminders every 45–75 minutes (water, stretch, unclench your jaw…)
- Coat (Snow white, Cream, Silver chinchilla, Blue-grey, Black smoke), eye color (incl. odd-eyed),
  accessory (bow, bell collar, flower), size, sounds, "Hide for 30 minutes"

## Build & run

Requires macOS 13+ and the Xcode Command Line Tools (`xcode-select --install`).

```bash
./build.sh
open Mochi.app
```

Copy `Mochi.app` to `/Applications` and add it to **System Settings → General → Login Items** to have Mochi
greet you every day.

Sounds (meows, trills and purring) are synthesized at runtime, so there are no audio files.
