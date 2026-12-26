# 3D Desktop

3D Desktop turns your real Mac desktop into a 3D space. Your webcam follows your
head, so you can lean to the side and see the windows that are hidden behind
other windows.

<p align="center">
  <img src="./assets/readme/lean.gif" width="100%" alt="Six windows float at different distances in front of a mountain sunset. The view leans left and right, and near windows and far windows move by different amounts.">
  <br><sub>The clips show example windows, drawn with the same 3D math as the app.</sub>
</p>

These are your own windows. You can still click, type, scroll and drag. You don't
need glasses, only the webcam in your Mac.

## Requirements

- A Mac with a webcam and macOS 14 or later.
- Apple's Command Line Tools. To get them, run `xcode-select --install` in
  Terminal.

## Install

Paste this in Terminal:

```sh
git clone https://github.com/mdadfarr/3d-desktop.git
cd 3d-desktop
swift run -c release
```

The first time, macOS asks for three permissions for Terminal. After you allow
them, quit Terminal, open it again and run the last two lines.

- **Camera:** to see where your head is.
- **Screen Recording:** to copy your windows into the 3D space.
- **Accessibility:** to let you click, drag and scroll in it.

Everything stays on your Mac. Camera and window pictures are never saved or sent.

## Features

Click a feature to see it.

<details>
<summary><b>Look behind a window</b></summary>
<br>

On a normal desktop, a window behind another window is hidden until you move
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

## Use it

| Do this | To |
|---|---|
| Lean | Look around |
| Option + scroll | Push or pull a window |
| Drag a window | Move it |
| Drag its edge | Resize it |
| Click a window | Bring it to the front |
| Click the wallpaper | Send the windows back |
| Control + Option + Q | Quit |

The round button with the gear opens the settings.

## Make your own 3D wallpaper

A 3D wallpaper is a folder of pictures. The app stacks them from far to near.
This is **Mountains**, which comes with the app:

<p align="center">
  <img src="./assets/readme/layers.png" width="100%" alt="Seven pictures: 1 Sky, 2 Far peaks, 3 Mountains, 4 Hills, 5 Forest, 6 Trees and 7 Near trees. All except the sky are see-through at the top. The last picture shows them all together.">
</p>

### 1. Open the folder

Open the settings, swipe over the wallpaper picture to the last page, and click
the **plus**. Finder opens with a folder called **My first wallpaper**. It is a
copy of the pictures above, so it already works.

### 2. Try a quick change

Replace `1 Sky.jpg` with a photo of your own that is also called `1 Sky.jpg`. Open
the settings again, find **My first wallpaper**, and click **Apply**. You now have
your own 3D wallpaper.

### 3. Make all the layers

You can draw them, cut them out of a photo, or let an image generator make them.
For an image generator, change the scene in this prompt and paste it:

```text
Make the layers of a 3D parallax wallpaper, as 5 separate pictures, one at a time.
They will be stacked on top of each other, so they must fit together.

Scene: a quiet Japanese village in the snow, at night

Picture 1: only the sky. It fills the whole picture.
Picture 2: far mountains.
Picture 3: hills with a forest.
Picture 4: the village.
Picture 5: a few big trees, very near, at the left and right sides.

Rules:
- All pictures are landscape, 16:9, and exactly the same size.
- All pictures have the same style, light and colors.
- Pictures 2 to 5 are PNG files with a transparent background.
- In pictures 2 to 5, the layer goes from the left edge to the right edge, and it
  is solid all the way down to the bottom edge.
- Each layer starts lower than the one before it, so you can see them all.
- Keep the important things near the middle. The edges only show when you lean.
- No text and no frame.
```

Save the pictures in a new folder inside `Pictures/3D Wallpapers`, and start each
name with its number:

```
Pictures/3D Wallpapers/Snow village/
  1 Sky.png
  2 Mountains.png
  3 Hills.png
  4 Village.png
  5 Trees.png
```

Then choose it in the settings and click **Apply**.

- **A layer hides everything behind it?** Its background is not see-through. Open
  it in Preview and click **Remove Background**.
- **You changed a picture but see the old one?** Apply another wallpaper, and then
  yours again.
- **You can use up to 10 pictures.** 3200 x 1800 is a good size.

## How it works

Your screen becomes a window into a room. Every window in the room has a distance,
and the app knows where your eyes are. So it can draw what you would see from there.

<p align="center">
  <img src="./assets/readme/how.gif" width="100%" alt="Left, from above: a person looks through the screen at a near window and a far window, with lines from the eyes to both. Right: the screen. When the person moves to the side, the lines cross the screen at other places, and the far window comes out from behind the near one.">
</p>

Look at the colored parts on the screen line. When you lean, the far window moves
more than the near one. That difference is what your brain sees as depth.

This happens again and again while you move:

1. **Find your eyes** in the webcam picture. The space between them shows how far
   away you are.
2. **Remove the shaking,** so the picture stays calm when you sit still.
3. **Copy your windows,** live, so a video in a far window keeps playing.
4. **Draw a line from your eyes to each window.** Where it crosses the screen, the
   window is drawn:

   ```
   place on screen = head + (window - head) * z / (z + depth)
   ```

   `z` is how far you are from the screen, and `depth` is how far the window is
   behind it.
5. **Show it behind the window you use.** The window in front is always the real
   one, so typing feels normal.

<details>
<summary><b>Where to find this in the code</b></summary>
<br>

| Step | File |
|---|---|
| Find your eyes | `HeadTracker` |
| Remove the shaking | `HeadFilter`, and `Glide` for the steps between two camera pictures |
| Copy your windows | `WindowStream`, and `Card` for the place of each window |
| Choose the distances | `Layout` |
| Do the math | `Projection` |
| Draw | `Renderer` and `SceneShader`, on the graphics chip |
| Show it | `CoverWindow` |
| Clicks and scrolls | `EventTap` and `Controls` |

</details>

It is written in Swift and Metal, and it uses only Apple's own frameworks.

## License

[MIT](LICENSE). The sunset wallpaper is made from a
[photo of Grand Teton National Park](https://www.nps.gov/grte/learn/news/images/DSC00102_1.jpg)
by the National Park Service.
