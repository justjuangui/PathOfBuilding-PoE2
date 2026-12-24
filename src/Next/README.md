# Next

An immediate mode UI, built next to the current code. The controls follow the size of the window, and screens are apart from the data they show.
No existing file is changed. PoB only loads this folder when it is started with `src/LaunchNext.lua`.

This is an experiment to try and to compare, not something ready to merge. It has nothing to do with how builds are calculated:
every number still comes from the current engine. The branch `next/engine` has the work on that, and neither needs the other.

## Try it

On Windows, from the root of the repository:

```
cd runtime
& ".\Path{space}of{space}Building-PoE2.exe" (Resolve-Path ..\src\LaunchNext.lua)
```

| In a build | What it does |
| --- | --- |
| CTRL+F6 | Changes the side bar, between the new one and the current one. Drag the line next to it to make it wider, or double-click that to undo it |
| CTRL+F9 | The new controls, in every state |

Everything else in PoB still uses the current controls. Developer mode saves the open build by itself, so use a copy of a build that matters.

## UI

Screens describe themselves again every frame, and keep their own values: `values.level = ui.numberInput("level", values.level, { min = 1, max = 40 })`.
CTRL+F9 shows every control in every state (`UI/Gallery.lua`).

A control brings its look and its behaviour. A screen says what it wants and gets the new value back: `width = ui.resizer("edge", width, { min = 312, max = 560 })`
has the line, the grip, the cursor, dragging, the keyboard and the hint. A screen doesn't measure text, draw, or ask where the mouse is.

### Screens

`Screens/` has the parts of PoB that have been rebuilt with these controls. Each one is split in three:

| File | Knows | Does not know |
| --- | --- | --- |
| `SidebarModel.lua` | What a build has to show, and what can be done with it, as plain data and functions | How anything looks |
| `SidebarView.lua` | How to draw such a model, at any size | What a build is |
| `Sidebar.lua` | How to put it in the place of the current one from outside: input, breakdowns, and the space of the tabs | What is in it |

The model still reads the controls of the current side bar and uses them for every change, so both do the same. `Screens/Check.lua` uses each choice
with the mouse and compares the saved build with the one that the current control leaves. Getting the data and
the changes out of the current controls is the next step, and then only the model changes.

To check the controls and the side bar, without a window and for any builds:

```
python src/Next/Oracle/run.py --screens "path/to/build.xml"
```

### Files

- `Ui.lua`: frame, mouse, keyboard, focus, rows and columns, text, scrolling, long lists, separators, popups, hints, and the tooltips of PoB (`tooltip = function(target) ... end` on any control).
- `Controls.lua`: button, checkbox, tabs, dropdown, slider, section, splitter, resizer, notice, table, dialog and icons. `TextInput.lua`: text and numbers.
- `Theme.lua`: every size and colour. Screens use their names and no numbers of their own.
- `Cursor.lua`: the cursor that all screens share.
- `Layout.lua`: rows wrap or shrink when there is no space. `min`, `max` and `grow` say how. A screen can ask for the size of something in the last frame with `ui.getArea`.
- TAB goes through the controls, ENTER and SPACE use them, and ESCAPE closes what is open before the screen itself.
- `Check.lua` uses the controls with a mouse and a keyboard that it makes up, and `LayoutCheck.lua` finds overlaps at several window sizes. Neither needs a window.
