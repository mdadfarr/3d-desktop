# 3D Desktop

Turns your Mac desktop into a 3D space. Your webcam follows your head, so you can lean to see windows that are hidden behind other windows.

## Run it

You need macOS 14 or later and Apple's Command Line Tools (`xcode-select --install`). You don't need Xcode.

```
swift run -c release
```

macOS asks for three permissions for your terminal app:

- **Camera**, to see where your head is
- **Screen Recording**, to copy your windows
- **Accessibility**, to catch clicks and scrolls

After you turn one on, quit the terminal and run the command again. Everything stays on your Mac. Nothing is saved or sent.

## Use it

| Do this | To |
|---|---|
| Move your head | Look around |
| Option + scroll on a window | Push it back or pull it closer |
| Drag a far window | Move it |
| Click a far window | Bring it to the front |
| Control + Option + Q | Quit |

The cube in the menu bar lets you pause, set the middle, and change how much your head movement counts.

## How it works

1. `HeadTracker` finds your eyes in the webcam picture.
2. `HeadFilter` turns that into a steady head position.
3. `Desktop` keeps one `Card` for each real window: a live copy and 3 numbers (left/right, up/down, depth).
4. `Projection` draws a line from your eye to each card. Where the line crosses the screen is where the card is drawn.
5. `CoverWindow` shows the result over your real desktop.
6. `EventTap` catches clicks and scrolls, and `Controls` turns them into new numbers for a card.

## Known limits

- It works on one screen.
- Desktop icons are not shown.
- Text you type shows slightly late, because you see a copy.
- The 3D effect is only right for one person at a time.
