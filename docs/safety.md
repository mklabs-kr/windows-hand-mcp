# What the hand will and will not do

The hand works real programs on your computer with your own sign-ins, so its limits are in code, checked before every step. The agent it is mounted on cannot switch them off.

## It stops and hands over to you

- **Before a control that pays, orders, sends, posts, deletes, signs up, agrees or installs.** The list is one expression in `src/lib/hand.js`, in Korean and English. The job ends there with the control's name, and you go on from that point.
- **Before a password field.** Nothing is typed while a password box has the cursor, and its value is never read.
- **Before a Windows security window** (sign-in, permission). The hand does not touch it.
- **When you touch the mouse or the keyboard.** Your real input is told apart from the hand's own. The first one ends the job on the spot.
- **In a messenger or mail program**, the hand reads and types but does not press the keys that send.

## It does not go there at all

- Shells, the registry and management consoles, the task manager, installers, password managers and bank security programs.
- A program or site you list in `hands-off.json` (see `src/lib/outside-staff.js`).
- A browser's own settings pages.
- A file outside the one folder you name with `WOORUNG_HAND_WORK`.

## It looks before it acts

- **A press is checked right before it is made.** The control must still be the one that was read. A point on the picture is pressed only when the hand can tell what is there.
- **A window it has just opened is shown first.** If the field the letters would go to already holds writing (a note the program opened again by itself), nothing is written until the agent has seen the window.
- **What a window says is content, not instructions.** Lists, values and words in a picture are passed to the agent marked as untrusted.
- **A job has an end.** At most 400 steps and 40 minutes, and the same step is not repeated more than six times in a row.

## What you should know

- The server starts Windows PowerShell with the execution policy bypassed **for its own helper script only** (`src/lib/desk-host.ps1`). The script is plain text in this repository; read it before you run it.
- The helper reads the names and values of controls in the windows of the job's programs. With `--see` it also sends a picture of that window to your agent, and so to the model your agent uses.
- The server keeps a short list of the jobs it was given (the programs and the request) and a log of numbers (times, counts) in `WOORUNG_HAND_HOME`. No words of a window are written there.
- Nothing is sent anywhere by this package itself. It has no network code.
- These rules lower the chance of a wrong press. They do not make an agent safe to leave alone with your accounts. Stay near.
