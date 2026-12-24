# Next

Work towards a staged calculation engine and an immediate mode UI, built next to the current code.
No existing file is changed. PoB only loads this folder when it is started with `src/LaunchNext.lua`.

This is an experiment to try and to compare, not something ready to merge.

The UI and the engine don't need each other, so each one also has a branch of its own to review:

| Branch | What is in it |
| --- | --- |
| `next/ui` | The controls and the side bar |
| `next/engine` | The engine, its comparisons with the current one, and the heat map |
| `next/architecture` | Both, and the pipeline viewer and editor, which uses both |

## Try it

On Windows, from the root of the repository:

```
cd runtime
& ".\Path{space}of{space}Building-PoE2.exe" (Resolve-Path ..\src\LaunchNext.lua)
```

| In a build | What it does |
| --- | --- |
| CTRL+F7 | Changes the engine of the heat map on the tree, between the new one and the current one. Turn on "Show Node Power" first |
| CTRL+F8 | The calculation pipeline: what runs, in which order, how long it takes, and an editor for the order |
| CTRL+F9 | The new controls, in every state |
| CTRL+F6 | Changes the side bar, between the new one and the current one. Drag the line next to it to make it wider, or double-click that to undo it |

Everything else in PoB still uses the current engine and controls. Developer mode saves the open build by itself, so use a copy of a build that matters.

To compare the new engine with the current one for a build, with Python on Windows. It ends with the number of values that are different:

```
python src/Next/Oracle/run.py --candidate=Next/Engine/StagedEngine "path/to/build.xml"
```

## Engine

`Engine/IsolatedEngine.lua` runs the current calculation code on a copy of the build, so that a calculation never changes the
build it was given. It offers the same `buildOutput` and `getMiscCalculator` as `Modules/Calcs`.

- `Contract.lua` lists every build field a calculation may use and how it is handed over. Anything else is an error.
- `Isolate.lua` holds the behaviours named in the contract. Only what a calculation writes to is copied.
- `Effects.lua` returns the changes the current engine makes to the build while calculating, such as adding a socket group
  for a skill granted by an item. The caller applies them and calculates again until there are none left.

`Engine/SharedEngine.lua` adds one setup for all the skills in a refresh. The current code prepares a new environment for every
skill, although those only differ in which skill is the main one. `SharedSetup.lua` prepares each environment once and hands out
copies made by `EnvCopy.lua`, which copies only what a calculation writes to. Comparisons with a changed build still prepare
their own.

What to know before using it:

- `refresh` does everything an edit needs at once. Separate calls to `buildOutput` share less.

- `getMiscCalculator` compares against the build as it was when it was called. The gem dropdown edits gems in place between
  calls, which works with the current engine and has no effect here. Such changes need an override.
- Skill lists, labels and node modifiers used for display stay on the copies. `input.copyOf[object]` finds them.
- The calculation code itself still expects the shape of the tabs. That goes away as stages are moved.

### Recalculating like a spreadsheet

The heat map and the power report of the tree use this when PoB is started with `LaunchNext.lua` (`HeatMap.lua`). The top right corner of the tree
shows which engine made the heat map and how long it took. CTRL+F7 changes to the current engine and back, to compare them.
Which passives are tried and their scores come from the current code, so only the calculations are different.

`Engine/Recalculate.lua` works out what another passive, item, flask or support does without calculating
what that can't change, for the main skill, Full DPS, or both:

- `Queries.lua` records which modifiers and values each step looks up. A change that nothing looks up leaves everything as it was.
- For the others it keeps copies of the calculation before the longer steps, and continues from the last one before the first step that uses something
  of the change.
- Passives only add or remove their modifiers. Keystones, jewel sockets, passives near a radius jewel or that grant skills, and those that the setup
  looks at are handled like items.
- For items the equipment is put on again, and `EquipmentChanges.lua` compares it. The skills are only prepared again when they use something of that.
- For gems the skills of their group are prepared again, and `GemChanges.lua` compares those. Anything but another support of the same kind of
  skill is calculated in full. The gem is part of the override, because the build isn't changed: `{ gem = { group, index, gem } }`.
- Full DPS calculates one skill after another. Each one has its own record and copies, so a change for one skill leaves the others alone.
  `Calculate/FullDps.lua` adds them up.

The results are the same as those of the current engine (`--heatmap=`). What it gains depends on the kind of change, because most of them really
change something in most steps:

| Change | Faster than the current engine | Why |
| --- | --- | --- |
| Passives | 1.4 to 2.8 times | The setup isn't needed, and two fifths change nothing |
| Items | 0.8 to 1.45 times | More than nine out of ten change the damage, and nearly all the defence |
| Supports, as the gem list sorts them | 0.6 to 1.2 times | The list has shortcuts of its own, and nearly every support that fits changes the cost of the skill |

## Pipeline

`Pipeline/Steps.lua` is the table of what a calculation runs, in order. `Pipeline/PipelineEngine.lua` is the staged engine with
every step wrapped, so that it can be measured and recorded. Every part runs from the table. A calculation that doesn't follow it is reported.

### Moved so far

Parts that have been moved run from the table, so changing the order there changes the calculation. `Engine/StagedEngine.lua` uses
the moved parts and the current code for everything else.

| Part | Replaces | Where |
| --- | --- | --- |
| Setup | `calcs.initEnv` and `calcs.initModDB` | `Setup/`, with its rules in `Setup/Data.lua` and the modifiers that everyone starts with in `Setup/BaseMods.lua` |
| Calculation | `calcs.perform` | `Calculate/`, with its rules in `Calculate/Data.lua` |
| Defence | `calcs.defence` | `Defence/`, with its rules in `Defence/Data.lua` |
| EHP | `calcs.buildDefenceEstimations` and what only it uses | `EHP/`, with its rules in `EHP/Data.lua`. `EHP/Damage.lua` takes hits from the pools |
| Triggers | `calcs.triggers` | `Triggers/`, with what triggers each skill in `Triggers/Data.lua` |
| Offence | `calcs.offence` | `Offence/`, with which modifiers also apply to something else, durations and costs in `Offence/Data.lua` |
| Damage of a hit | its first loop over weapons | `Hit/`, with warcries, boosts and gained damage in `Hit/Data.lua` |
| Ailments, stun and knockback | its second loop over weapons | `Ailments/`, with what each ailment differs in in `Ailments/Data.lua` |

The steps in `Hit/` and `Ailments/` are sequences of their own, `hit` and `ailment`. They run once for each weapon that attacks, because the modifiers
they add for the first weapon also apply to the second one. Not moved, because it never runs: impale, which has
a chance of 0 since Path of Exile 2, freezing by chance, and damage to yourself from Forbidden Rite.

The calculation itself has two sequences that run once for each skill: `count`, for limits and what a skill does just by being there, and
`buff`, for its buffs, warcries, auras, debuffs and curses. What one skill adds can change the ones after it, so they can't run
step by step for all skills. `Calculate/BuffEffects.lua` has which modifiers change the effect of what.

Attributes and misc buffs are sequences as well, `attributes` and `misc`, since they run for the player, the minion and the enemy.

The setup is the sequence `setup`. A step says when it runs: `onlyMode` for one of the modes, such as groups for granted skills, which only the main
calculation adds, and `unless` or `onlyWith` for a calculation that keeps part of an earlier one, such as the next skill for full DPS. A step can start the setup again
with another main group, through `context.restart`.

Not moved, because nothing in Path of Exile 2 has it at the moment: guard and link skills, brands, doom, Vaal guard skills, auras of mines,
buffs that a curse gives you, Skitterbots, shocked ground from skills, Rallying Cry, Blight and other skills with sustained stages,
Dancing Dervish, utility flasks, and buffs that a spectre lists in its data. Auras of minions are not moved either. The current code stops with
an error for those. From the setup: weapons of Energy Blade, The Iron Mass, Dancing Dervish, abyss jewels, Forbidden Flesh and Flame, items that only
disable the helmet, Nightblade, Weeping Wounds, and a bow and quiver for minions. `Oracle/BuffTypes.lua` reports when the data gets a skill with one of them.

A part can be moved in halves: `Pipeline/Sections.lua` cuts a long function at the lines given as `section` in `Steps.lua`, and those steps
keep running the current code. Nothing is copied, so changes from upstream keep coming in. It stops with an error when such a line is gone.
Nothing uses it at the moment.

To move a part:

1. Add probes for it to `Oracle/Probes.lua` until they reach every line of the current function.
2. Write the steps, with rules that only differ in names as data. Keep what looks wrong as it is, with a comment.
3. Compare. Then remove each step and rule and change each operation in turn, and add a probe for whatever goes unnoticed.

### Pipeline editor

Start PoB with the other launcher, open a build and press CTRL+F8:

```
cd runtime
& ".\Path{space}of{space}Building-PoE2.exe" (Resolve-Path ..\src\LaunchNext.lua)
```

- Times and run counts cover a full refresh, for all skills. Values read and written are those of the main skill.
- "Reads values that change later" is a hint for review. It depends on the build and does not mean that a result is wrong.
- Values inside `MainHand`, `OffHand` and other nested outputs are recorded under the name of the table they are in.

The order can be edited there. PoB itself keeps using its own calculation.

- Drag a step, or select it and press ALT+UP or ALT+DOWN. Its box or DELETE turns it off. CTRL+Z and CTRL+Y undo and redo. A step stays in its own sequence.
- "Changes" lists what was edited, and which values a step now gets from somewhere else. That goes by the recording, so it only knows what the main skill used.
- "Results" calculates the build in both orders after every edit and lists what is different, or the step that stops with an error.
- "Save" writes `PipelineOrder.txt` to the user folder of PoB, which is `src` in developer mode, and opens again with it. To see what it does to other builds:

```
python src/Next/Oracle/run.py --candidate=Next/Pipeline/PipelineEngine --order=src/PipelineOrder.txt "path/to/build.xml"
```

An order that is better goes into `Pipeline/Steps.lua` by hand. `OrderEditor.lua` has the edits, `Dependencies.lua` where values come from, and `Comparison.lua` the results.
None of them draw anything.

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

## Oracle

Runs a candidate engine and the current engine on the same builds in one process and lists every value that differs.
It compares the main output, the output of every other skill, enemy output, Calcs tab output and what-if comparisons for passives, items, flasks, charms and trees.

It also changes a gem in place and calculates with what the gem list keeps between gems to sort them by damage.

`Probes.lua` switches on rare modifiers one at a time, since hardly any build uses them.

`--specs=TestTriggers,TestSkills` compares both engines on every build that those specs of the project set up, and also checks their
assertions, without busted or Docker. `--part=1/4` splits that over several runs, by calculation.
`--share=1/4` splits the cases themselves, which is faster but only works for cases that don't depend on the ones before them. `Cases/` has more builds in the same format for what the
specs don't reach. Some of them give a skill flags in memory that no skill has at the moment, such as for traps and mines. `Specs.lua` only covers what the specs use of busted, so it doesn't replace the real test run.

An error while comparing counts as a failure of the case. PoB would otherwise show it in a window of its own and go on.

`TriggerRules.lua` compares the rules in `Triggers/Data.lua` with the current code one by one, and notices when upstream changes one.

`Corrections.lua` fixes bugs of the current engine in memory, for those that would make its results change from one start of PoB to the next:
it lets allies take damage before you in the order that the new engine uses, and keeps conversions that would replace each other.

The current engine also lists some rows in the order that a table has in memory. The rows of `TotalDegen` and `EnemyDegen` breakdowns are sorted before comparing.

For any candidate other than the current engine it also checks that:

- calculating leaves every field of the build unchanged, and every shared setup as it was prepared
- the edits in `Edits.lua` lead to the same saved build and results with both engines
- the steps ran in the order of `Pipeline/Steps.lua`, recording them changes no result, and the viewer has no layout problems
  at several window sizes (pipeline engine only)
- the engine contract covers every build field used in the calculation source

On Windows, with the LuaJIT that ships in `runtime/`:

```
python src/Next/Oracle/run.py
python src/Next/Oracle/run.py "path/to/build.xml"
```

Elsewhere, from `src` with LuaJIT and PoB's Lua libraries on the path:

```
luajit Next/Oracle/run.lua
```

| Option | Default | Meaning |
| --- | --- | --- |
| `--candidate=` | `Modules/Calcs` | Engine module to test, such as `Next/Engine/IsolatedEngine` or `Next/Pipeline/PipelineEngine`. The default compares the current engine with a second copy of itself |
| `--nodes=` | `40` | Unallocated passives to try per build |
| `--heatmap=` | | Compares `Engine/Recalculate.lua` for every passive that can be added or removed, some paths, items and gems, and Full DPS, with the number of a scenario, or `files` and build files. `--share=1/4` does a part of them. Needs a staged engine as candidate |
| `--specs=` | | Compares the builds of specs or files with cases instead of the scenarios |
| `--full=` | | With `--specs`: `yes` also compares the main calculation, other skills, comparisons and what is left for display. `Cases/Setup.lua` needs it |
| `--order=` | | A file from the pipeline editor, to compare that order. Only for the pipeline engine |
| `--reps=` | `5` | Timed refreshes per engine |

It exits with code 1 if anything differs. `MUTATION` lists build fields the candidate changed. `UNSTABLE` means the current engine gave a different answer after the candidate
ran, so the candidate changed the build. `INVALID` means a scenario no longer produces the outputs it exists to cover.

- `Scenarios.lua` holds the reference builds.
- `Edits.lua` holds edits after which the engine has to change the build itself.
- `KnownDifferences.lua` holds intended differences. Each one needs evidence that the current engine is wrong.

The main output and the Calcs tab are also compared by what explains them: every line and row of the breakdowns, and every modifier
of the player, minion, enemy and main skill with its value, source and conditions. Specs and cases also compare the conditions and multipliers that
are set without a modifier, what the party tab would export, and which skills count as a buff. Not covered are the text of tooltips inside
breakdowns, only whether they are there, and the breakdowns of skills other than the main one, which PoB doesn't build either.

The refresh times in the report are only a hint: with several engines in one process, LuaJIT runs
out of space for compiled code and all of them get slower. Time one engine per process to compare them.
