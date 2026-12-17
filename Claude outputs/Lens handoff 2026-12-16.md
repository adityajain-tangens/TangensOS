# Lens handoff (2026-12-16)

## What we're building

The prototype's lens in the Qt app. The prototype is the zip `Tangens OS V1 2026-12-10`, mainly `app/lens/` plus `renderer.js`, `config.js`, `split.js`, `style.css` and `surface/glow.js`. The Qt app is in `/Users/aj/OSDemo`.

While components are maximized, a small glass ball sits at the bottom left showing the whole workspace. Hovering it turns it into a large sphere. From there you can look around, click a component to switch to it, or drag one out to open it side by side. The lens will become the only way to reach other components while maximized; the old edge previews go away.

## How I like working (rules for the next chat)

* Explain each step before building it, in plain language, with no code. Say what you'll add, where, and roughly how many lines. I say when to build.
* Smallest possible steps, each one something I can see and try. Split big steps up.
* The simplest way that fits the existing architecture. When there's a real choice, give me the pros and cons and a recommendation. Don't add things I didn't ask for; if you think something extra is needed, ask first.
* Match what the prototype actually shows (I can send recordings), not only what its code says. Check the prototype's code yourself before saying how something behaves, and say so when you're not sure.
* Keep the code clean: no leftover experiments, no dead code, no temporary logs left behind, no duplicated logic. Each file should only deal with what it owns.
* Write code in the project's style, with plain-English comments explaining every piece.
* I build and test in Qt Creator on my Mac; you can't build. Check shaders compile with `glslangValidator` before handing over. I commit; don't run git in my folder.
* I pull changes between sessions. Re-read the files you're about to touch before editing.
* If something doesn't behave as expected, find the real cause (temporary logs are fine, removed afterwards) instead of guessing.

## What's done

### The sphere's look (`LensItem.qml`, `shaders/lens.frag`, `LensMath.js`)

* **Globe bend for the large sphere.** The small ball still bends like a marble (crystal ball); the large sphere bends like a globe, true to size in the middle and curving away at the rim. The shader has a `big` value from 0 to 1 that mixes the two. It's 0 or 1 for now; it's meant to slide during the grow animation. The large sphere has no turned-over rim, and only a twentieth of the small ball's colour split.
* `LensMath.globe()` matches the shader's bend. `LensMath.toWorkspace()` uses it to say which workspace spot is under a point in the sphere, so this is right out to the rim.
* **Sharp, live view.** While the sphere is open, two extra live pictures (the workspace, and the maximized components' stand-ins) cover only what the sphere is looking at (`LensMath.sharpArea()`: the on-screen part, out to 85% of the radius), at screen sharpness. The shader blends them over the coarse 1536-pixel photo, fading over a thin band. They're switched off when the sphere closes.

### Glow and components on the workspace (`ComponentFrame.qml`, `Workspace.qml`, `shaders/glow.frag`, `ComponentColors.qml`)

* **The grey group boxes are removed.** Group titles stay where they were.
* **Corners** match the prototype: 32 workspace pixels on components and 10 on pictures (`ImageItem`); 24 screen pixels when maximized. They ease without jumping while growing and shrinking.
* **Resting glow** under every component, using the prototype's fall-off, drawn by `shaders/glow.frag`. All glows live in one glow layer under every component, so no glow covers a neighbour. Each component owns its glow, which follows it. The glow is hidden while the component is maximized.
* **Group colour.** Each group glows in its colour: an area-weighted vote over its members' tab colours, mapped to vivid glow colours worked out with the prototype's maths (`ComponentColors.glowOf()`). A maximized component still counts in its group. The colour eases over 0.4 s.
* **Hover** makes the glow about twice as strong and 30% wider, rising over 0.4 s and settling over 0.47 s with the prototype's curves. There's no hover while dragging or zooming, or on a maximized component. Just after you drop a component, its hover stays off until the pointer leaves it.
* **Held:** a stronger, wider glow while a component (or its group) is dragged.
* Note: I've since added my own lift/snap system (`LiftKeyframes.js`, `SnapManager.qml`, `LiftTimeline.qml`, `SnappingTool.qml`, plus changes in `ComponentFrame.qml` and `Workspace.qml`). Read it before changing those files.

### Hover and click in the sphere

* **Hover:** the component under the pointer gets a strong glow drawn by the sphere's own shader, like the prototype's: almost solid group colour at the edge, about 10–20 screen pixels wide whatever the zoom, bent with the sphere. The maximized component counts too, in its place. Nothing is hovered while dragging or pinching inside the sphere. The real workspace doesn't glow from sphere hover.
* **Click to switch** (`MaximizedViewItem.switchTo()`): a camera flight. The workspace flies to the clicked component using the prototype's timing (1.05 s, curve `[0.55, 0, 0.3, 1]`; `Workspace.fitRect()` now takes a duration and curve). Both components stay glued to their workspace places on every frame, so everything moves as one picture. At the end, the old component goes back to the workspace and the background photo is retaken.
* Clicking the component you're already on just closes the sphere. Clicking empty glass, or the small ball, goes back out to where you were before you first maximized. The small ball's spot always means "back out", even while the sphere is open.
* After a click, the sphere stays closed until the pointer leaves it (`hushed`).

### Drag out to side by side

* **Pick up and put back.** Press-drag on a component in the sphere lifts a flat picture of it (a live `ComponentSnapshotItem`) from where it's seen. It's about 220 pixels on its longer side, at most 1.6× and at least 0.5× the size it appeared, lifting over 0.22 s from 60% opacity. It has the prototype's shadow and a group-colour edge and glow, and the pointer keeps holding the spot it pressed. Its place in the sphere is greyed. When you let go anywhere that isn't a drop, the picture shrinks back into its place over 0.26 s and fades.
* Press-drag on empty glass, on the maximized component, or on the small ball's spot pans the view. The seen rectangle is worked out from the press point; there's no reverse-bend function.
* **Making room** (`MaximizedViewItem.previewDrop()`, split per option 2: the lens only reports "carrying this, pointer here", and the maximized view decides the half). Over the left or right half of the maximized area, an empty slot is added on that side and your component slides into the other half. Only with one component maximized.
* **Placeholder** in the empty slot: a see-through panel with the group-colour glow and the component's name. It grows in from the edge and never overlaps the sliding component.
* **Drop:** letting go over a half calls `dropInRoom()`, and `show(component, from, side)` opens the component there, growing from the picture. `show()` keeps each existing component's real shape (not its half shape).
* **Sphere at half size** while the carried picture is outside it. It's full size again over it (letting go there cancels), and while the picture flies back.

### Maximized area and side by side (`MaximizedSize.qml`, `MaximizedViewItem.qml`)

* **The prototype's maximized area:** 24 px in from the sides, 39 from the top, ending 96 above the bottom (`MaximizedSize.area()`). Single maximized components use it too.
* Side effect: content is laid out at the maximized size and shrunk on the workspace, so text inside components looks smaller on the workspace than before.
* **Two side by side** use halves with a 12 px gap. Everything takes full height and half width, except pictures, which keep their shape, centred. Three or more components still use rows.
* **Slides** between layouts take the prototype's 0.42 s with curve `[0.22, 0.8, 0.24, 1]`; growing and shrinking keep 0.3 s. During a slide, each component's layout is held at its destination size (`ComponentFrame.heldLayout`) and only stretched, so it isn't laid out every frame. The tab bar and X button stay visible during slides.
* **Gotcha we hit:** assigning a component the position it already has does NOT break its binding to its slot. Record positions before changing the layout, then assign them back (a real change). If any move looks like a jump, check this first.

## What's next

1. **The lens growing and shrinking, and other lens changes:**
   * The open, close and half-size changes are instant. The prototype: on hover a small swell, a 90 ms pause, then a spring open; on leaving, a 160 ms pause, then a 0.56 s close (curve `[0.72, 0, 0.38, 1]`). The bend (`big`) should slide with the growth.
   * A veil dimming everything behind the open sphere.
   * The big sphere's bigger, softer shadow.
   * After a click-to-switch, the sphere should close about halfway through the flight, not at the click.
   * The small ball's hover and press feel (the shader's `hover` value is never set yet).
   * Small rules: don't open while a component is growing or shrinking, and leaving the window counts as leaving the sphere.
   * The small ball fading in and out as you maximize and go back.
2. **The old address bar shows up** when switching between web views through the lens, and also in components on the workspace (not maximized). This is the address bar from before the new one that sits above the component with Amrit's glass pieces.
3. **Resizing the two halves of side by side** with a slider between them, like the prototype.
4. **Web views changing size without the glitchy instant zoom** (from resizing, zooming in or out, side by side and so on). It should look smooth; approach to be decided.
5. **App links:** the sphere doesn't open when the maximized component is an external app, because that app is active and Tangens gets no hover. When it closes, the app should come back to the front.
6. **Glow leftovers:** check whether group members need "bridge" glows in the gaps between them (the prototype has them). The prototype's lift when held (grow plus shadow, replacing the purple solo/merge outline) may already be covered by my lift/snap work; check.
7. **Smaller items:**
   * With two already side by side, dropping onto a half to replace that component (left out for now).
   * The maximized component's stand-in in the sphere has smaller corners than its neighbours.
   * The animation polish pass in general.
8. **Cleanup:** delete `MaximizedComponentsViewItem` (the old edge previews) and the `quietArea` plumbing once the lens covers everything, plus the Cmd+Shift+L debug view in `LensItem.qml`.
