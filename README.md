# windows-hand-mcp

A hand for Windows programs that you mount on your own agent. Your agent says what to do in a program on your computer. The hand reads the window, presses and types, and stops before anything that pays, sends or deletes.

It is the desktop hand of [Woorung (우렁)](https://woorung.mklabs.kr), published as an MCP server so that any agent that speaks MCP can use it: Claude Code, or another host of your choice.

한국어 설명은 [README.ko.md](README.ko.md)에 있습니다.

![The same job done three ways, side by side](media/demo.gif)

Three jobs, each done three ways with the same model: on Claude Code with another MCP tool, on Claude Code with this hand, and inside the Woorung app. The clocks are the measured times. In the film this server is captioned Woorung Hand. A sharper copy is [media/demo.mp4](media/demo.mp4).

## Measured

Ten everyday jobs (Notepad, Calculator, Excel, File Explorer, Paint), asked in English and done twice each way on the same computer, by the same agent (Claude Code) and the same model (Claude Opus 5.5, low effort). The other way is a widely used open-source MCP server for Windows, run as its makers recommend, screenshots on. Every job was checked afterwards by reading the saved file or the window.

| | Right | Time for ten jobs | Tool calls | Tokens |
|---|---|---|---|---|
| Claude Code + another MCP server for Windows | 20 of 20 | 299 s, 263 s | 130, 118 | 252k, 215k |
| Claude Code + windows-hand-mcp | 20 of 20 | 132 s, 123 s | 37, 34 | 88k, 81k |

About 2.2 times as fast, with under a third of the tool calls and under 40% of the tokens.

In an earlier session the same morning one of the hand's 40 jobs came out wrong: the agent told its user that a workbook was saved without having sent the save step. The server now tells the agent when a task is over. After that change 50 of 50 were right, and the table is of the server as it is here.

Asked in Korean the evening before, with the hand speaking Korean: 150 s and 145 s against 304 s and 308 s, both 20 of 20.

Inside the Woorung app the same hand does the ten jobs in 65 to 69 seconds.

How it was measured, what was left out, where the two are level and why the app is faster: [docs/measured.md](docs/measured.md).

## Why it is fast

- **Several steps in one answer.** The agent sends a few lines (`open Calculator`, `keys 1234*56=`) and the hand does them in a row. It comes back to the agent only when the window has changed in a way the agent has not seen.
- **The window as a short list.** Buttons, boxes and tabs come as numbered, named lines read through Windows UI Automation. A picture of the window is added only when it has changed.
- **Old programs too.** A program built with classic Windows controls is read through a second road, so its buttons and boxes still come with names.
- **Excel without the window.** A workbook is read and changed through Excel's own automation, which is quicker and does not depend on what a ribbon looks like.

## What it will not do

The rules are in the hand's code and run before every step. The agent cannot switch them off.

- It does not press a control whose name says it pays, orders, sends, posts, deletes, signs up, agrees or installs. The job ends there and says so.
- It does not type into a password field and does not touch a Windows security window.
- It does not work shells, the registry, the task manager, installers or password managers.
- It stops at once when you touch the mouse or the keyboard yourself.
- It opens files only inside one folder that you name.
- It does not write into a window it has just opened when that window already holds writing. It shows the window to the agent first.

More in [docs/safety.md](docs/safety.md).

## Mounting it

You need Windows 10 or 11 and Node 18 or newer. Nothing is installed besides this folder: the helper is a PowerShell script, and Windows already has everything it needs.

Get the folder:

```
git clone https://github.com/mklabs-kr/windows-hand-mcp.git
```

Add the server to your agent's MCP settings:

```json
{
  "mcpServers": {
    "windows-hand": {
      "command": "node",
      "args": ["C:/path/to/windows-hand-mcp/mount/hand-mcp.js", "--see"],
      "env": { "WOORUNG_HAND_WORK": "C:/path/to/the/folder/it/may/open/files/in" }
    }
  }
}
```

`--see` sends a picture of the window along with the list when the window has changed. Leave it out for text only.

The hand speaks English to the model. `"WOORUNG_HAND_LANG": "ko"` in `env` makes it speak Korean, as it does in the Woorung app. The settings carry the name of the app the hand comes from (`WOORUNG_HAND_…`), and the server calls itself `woorung-hand`.

Two tools appear:

| Tool | What it does |
|---|---|
| `hand_start` | Starts one job: the programs to work in and what to do. Returns how to write steps, and the first window. |
| `hand_steps` | Sends the next steps, a line each. Returns the window after them, or how the job ended. |

A program can be named by a name the hand knows (Excel, Notepad, Calculator, Paint, File Explorer and more), by the title of its open window, or by its name in the Start menu.

Check the mount without touching the screen:

```
node test/check.js
```

## What you should know first

- **The hand speaks to the model in English or in Korean.** English is the default here. Korean is the wording of the Woorung app, and the English was written against it piece by piece. Both were measured: the same speed, a sixth fewer tokens in English. The hand works in programs of any language, and the stop words cover Korean and English.
- **Measured on a Korean Windows.** The names on the screen and the files were Korean in every lap. An English Windows has not been measured yet.
- **Windows only.** macOS is not supported yet.
- **It is a trial release.** It has been measured on one computer, with one agent and one model.
- The talking half of Woorung's Radar (wake word, speech in and out) is not here. This package is the hand.

## Where this comes from

Woorung is a desktop app in which a team of AI staff does the work of a small business, with the person in charge approving what goes out. Its Radar listens, talks and works the programs on the screen. This hand is the part of Radar that works the programs.

## Licence

Apache-2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
