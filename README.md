# 3D Desktop

3D Desktop is a Mac app that turns your real desktop into a 3D space. Your
webcam follows your head, so you can lean to the side and see the windows that
are hidden behind other windows.

<p align="center">
  <img src="./assets/readme/lean.gif" width="100%" alt="Six windows float at different distances in front of a mountain sunset. The view leans left and right, and near windows and far windows move by different amounts.">
</p>

These are your own windows. You can click, type, scroll and drag, and your apps
keep working as normal. You don't need glasses or any extra hardware, only the
webcam in your Mac.

> [!NOTE]
> Early version. You build the app yourself from this repository; there is no
> download. The clips on this page show example windows, drawn with the same 3D
> math as the app.

## Features

Click a feature to see it.

<details>
<summary><b>Look behind a window</b></summary>
<br>

On a normal desktop, a window behind another window is gone until you move
something. Here you lean to the side and look past the front window, like you
do with real things on a desk.

<p align="center">
  <img src="./assets/readme/hidden.gif" width="100%" alt="One code window in the middle, with nothing else in sight. The view leans left and a calendar appears from behind it. The view leans right and a photo window appears on the other side.">
</p>
</details>

<details>
<summary><b>Push and pull windows</b></summary>
<br>

Hold **Option** and scroll on a window to push it back or pull it closer. It
moves straight away from your eyes, so it gets smaller but stays where you look.

<p align="center">
  <img src="./assets/readme/depth.gif" width="100%" alt="The pointer is on a big code window. With Option and scroll, the window moves back until it is behind a photo window, and then it comes back to the front.">
</p>
</details>

<details>
<summary><b>Your desktop opens into a room</b></summary>
<br>

When the app starts, you see your normal flat desktop. Then the wallpaper moves
back, and your windows fly to their own places one by one. Small windows go to
the front and to the sides, big ones go to the back.

<p align="center">
  <img src="./assets/readme/opening.gif" width="100%" alt="A flat pile of six windows. One by one the windows fly back and to the sides, until each one has its own place and distance. Then the view leans a little to each side.">
</p>
</details>

<details>
<summary><b>3D wallpapers</b></summary>
<br>

A 3D wallpaper is made of layers, from the sky to the nearest trees, and each
layer has its own distance. Two are included, and you can
[make your own](#make-your-own-3d-wallpaper).

<p align="center">
  <img src="./assets/readme/mountains.gif" width="100%" alt="A drawn landscape in purple and orange. When the view leans, the near trees move a lot and the mountains move only a little.">
</p>
</details>

**Also includes:** moving and resizing windows that are far away, a separate
scene for every macOS desktop, your own Mac wallpaper as a room, a flat mode
that works without the camera, and a short tutorial.

## Requirements

- A Mac with a webcam and macOS 14 or later. Tested on a MacBook Air (M4).
- Apple's Command Line Tools: run `xcode-select --install` in Terminal. You
  don't need Xcode.

## Install

```sh
git clone https://github.com/mdadfarr/3d-desktop.git
cd 3d-desktop
swift run -c release
```

The first build takes a bit longer. macOS then asks for three permissions for
your terminal app:

| Permission | Why |
|---|---|
| **Camera** | To see where your head is. Not needed when 3D is off |
| **Screen Recording** | To copy your windows, so they can be drawn at a distance |
| **Accessibility** | To catch clicks and scrolls, and to bring up or resize the real windows |

After you allow one, quit the terminal and run the last command again.

## Use it

| Do this | To |
|---|---|
| Move your head | Look around |
| Point at a far window | It lights up |
| Option + scroll on a window | Push it back or pull it closer |
| Drag a far window | Move it. Hold it and move your head, and it moves too |
| Drag the edge of a window | Change its size, also when it is far away |
| Click a far window | Bring it to the front. You can bring up as many as you want |
| Click the wallpaper | Send all windows in front back to their places |
| Control + Option + Q | Quit |

Click the **round button with the gear** to open the settings. It starts at the
top right of the screen, and you can drag it anywhere.

| Setting | What it does |
|---|---|
| **The picture at the top** | Your wallpaper. Swipe with two fingers to see the others, and click **Apply** to use one |
| **Movement** | How much you see when you lean |
| **Depth** | How far apart the windows are |
| **Stillness** | How far your head must move before the view moves |
| **3D** | When it is off, the view stays still and the camera is off. You can still push, pull and move windows |
| **Recenter** | Uses where your head is now as the middle |
| **Tutorial** | Plays the tutorial again |
| **Turn off** | Closes the room and turns the camera off, so you have your normal desktop |

## Make your own 3D wallpaper

A 3D wallpaper is a folder of pictures, from far to near:

```
Pictures/3D Wallpapers/
  My wallpaper/
    1 Sky.jpg         the furthest, fills the whole picture
    2 Mountains.png   see-through where the sky must show
    3 Trees.png       the nearest
```

1. In the settings, go to the last page of the picture and click the plus. This
   opens the folder, with an example in it.
2. Copy the example and replace the pictures. Make them all the same size, such
   as 3200 x 1800.
3. Open the settings again and choose your wallpaper.

Only the middle part shows when you sit still. The rest shows when you lean.

## How it works

The app treats your screen as a window into a room. Everything in the room has a
real distance in centimeters, and the app knows where your eyes are.

```
your eyes          the screen              a far window
    o ----------------- x ---------------------- [ ]
    |<------- z ------->|<------- depth -------->|
```

It draws a line from your eyes to every window. Where the line crosses the
screen (`x`), the window is drawn:

```
on screen = head + (window - head) * z / (z + depth)
```

A near window has a small `depth`, so it almost doesn't move when your head
moves. A far window moves a lot. That difference is what looks like 3D.

What happens, in order:

1. **Find the eyes.** `HeadTracker` finds your eyes in the webcam picture with
   Apple's Vision. The space between them tells how far away you are.
2. **Keep it steady.** `HeadFilter` removes the small shaking, and `Glide` fills
   in the steps between two camera pictures.
3. **Copy the windows.** `Desktop` keeps one `Card` for each window: a live copy
   and three numbers (left/right, up/down, depth).
4. **Give them a place.** `Layout` gives every window its own distance, and
   `Projection` does the math above.
5. **Draw.** `Renderer` draws the wallpaper and all windows in one go on the
   graphics chip, and only when something moves.
6. **Show it.** `CoverWindow` puts the result just behind the window you use and
   in front of all others. So the window you work in is always the real one.
7. **Catch your hands.** `EventTap` catches clicks and scrolls, and `Controls`
   turns them into new numbers for a card.

It is written in Swift and Metal, and it uses only Apple's own frameworks.

## Privacy

Everything stays on your Mac. The app makes no internet connections. It uses the
camera and window pictures only while it runs, and it doesn't save them. It saves
your settings, and a small file with its speed (`.build/speed.txt`).

## Known limits

- It works on one screen.
- It shows up to 9 windows on each desktop.
- Desktop icons are not shown.
- In a window that you pushed back, text shows slightly late, because you see a
  copy. The front window is the real one.
- The 3D effect is only right for one person at a time.

## Troubleshooting

- **Nothing happens, or the windows are empty.** Open System Settings › Privacy &
  Security and check the three permissions for your terminal app. Then quit the
  terminal and start again.
- **The view is not in the middle.** Sit how you normally sit, and click
  **Recenter** in the settings.
- **The view moves too much, or shakes.** Turn **Movement** down or **Stillness**
  up.
- **It is slow.** Look at `.build/speed.txt`. The app writes its speed there once
  a second.

## License

[MIT](LICENSE). The sunset wallpaper is made from a
[photo of Grand Teton National Park](https://www.nps.gov/grte/learn/news/images/DSC00102_1.jpg)
by the National Park Service.
