# 3D Desktop

Turns your Mac desktop into a 3D space. Your webcam follows your head, so you can lean to see windows that are hidden behind other windows.

## Run it

You need macOS 14 or later and Apple's Command Line Tools (`xcode-select --install`). You don't need Xcode.

```
swift run -c release
```

macOS asks for three permissions for your terminal app:

- **Camera**, to see where your head is. You don't need it when you turn 3D off
- **Screen Recording**, to copy your windows
- **Accessibility**, to catch clicks and scrolls

After you turn one on, quit the terminal and run the command again. Everything stays on your Mac. Nothing is saved or sent.

The first time, a short tutorial shows you what you can do.

## Use it

| Do this | To |
|---|---|
| Move your head | Look around |
| Point at a far window | It lights up |
| Option + scroll on a window | Push it back or pull it closer, away from your eyes |
| Drag the edge of a window | Change its size, also when it is far away |
| Drag a far window | Move it. Hold it and move your head, and it moves too |
| Click a far window | Bring it to the front. You can bring up as many as you want |
| Click the wallpaper | All windows in front go back to their places in the room |
| Control + Option + Q | Quit |

Click the **round button with the gear** to open the settings. It starts at the top right of the screen, and you can drag it anywhere:

- **The picture at the top** is your wallpaper. Swipe over it with two fingers, or click its left or right side, to see the others. Click **Apply**, or double click the picture, to use one. **My Mac wallpaper** turns your normal wallpaper into a room. The last page is a big plus, for your own
- **Movement:** how much you see when you lean
- **Depth:** how far apart the windows are
- **Stillness:** how far your head must move before the view moves
- **3D:** when it is on, the view moves with your head. When it is off, the view stays still and the camera is off, but you can still push, pull and move windows
- **Recenter** uses where your head is now as the middle
- **Tutorial** plays the tutorial again
- **Turn off** closes the room and turns the camera off, so you have your normal desktop. Then you can turn it on again, or quit

## Make your own 3D wallpaper

A 3D wallpaper is a folder of pictures, from far to near:

```
Pictures/3D Wallpapers/
  My wallpaper/
    1 Sky.jpg         the furthest, fills the whole picture
    2 Mountains.png   see-through where the sky must show
    3 Trees.png       the nearest
```

1. In the settings, go to the last page of the picture and click the plus. This opens the folder, with an example in it.
2. Copy the example and replace the pictures. Make them all the same size, such as 3200 x 1800.
3. Open the settings again and choose your wallpaper.

Only the middle part shows when you sit still. The rest shows when you lean.

## How it works

1. `HeadTracker` finds your eyes in the webcam picture.
2. `HeadFilter` turns that into a steady head position, and `Glide` fills in the steps between two camera pictures.
3. `Desktop` keeps one `Card` for each real window: a live copy and 3 numbers (left/right, up/down, depth).
4. `Layout` gives every window its own distance. `Projection` draws a line from your eye to each card. Where the line crosses the screen is where the card is drawn.
5. `Renderer` draws the windows and the wallpaper (`Wall`) in one go on the graphics chip, and only when something moves.
6. `Places` keeps one 3D scene for every macOS desktop, so a scene slides away with its windows.
7. `CoverWindow` shows the result. It sits just behind the window you use, and in front of all others.
8. `EventTap` catches clicks and scrolls on its own thread, and `Controls` turns them into new numbers for a card.

## Known limits

- It works on one screen.
- Desktop icons are not shown.
- In a window that you pushed back, text shows slightly late, because you see a copy. The front window is the real one.
- The 3D effect is only right for one person at a time.

Is it slow? Look at `.build/speed.txt`. The app writes its speed there once a second.
