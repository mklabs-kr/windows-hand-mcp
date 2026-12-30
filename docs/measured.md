# How it was measured

Measured on 29 and 30 December 2026, on one Windows 11 computer (2560 x 1440, Korean Windows), with nobody at the keyboard. Three sessions:

1. **30 December, morning: asked in English.** The table in the readme is from this one.
2. **29 December, evening: asked in Korean**, the hand speaking Korean.
3. **30 December, early morning**: this repository's copy against the code in the Woorung app.

## The set-up

- **The agent**: Claude Code 2.1, run headless, with no tools of its own. One MCP server at a time.
- **The model**: Claude Opus 5.5, low effort, for every run.
- **The request**: the same sentence for both servers. Only the name of the server in it differs.
- **The other server**: a widely used open-source MCP server for Windows, its current release, with its screen tools and screenshots on, which is how its makers recommend running it. Its usage statistics were off. The ten seconds it waits before taking control were set to zero, which is in its favour. Its name is left out on purpose; the set-up is given so that the laps can be repeated with a server of your choice.
- **windows-hand-mcp**: this repository's server, started with `--see`.
- **The jobs**: ten, the same files put back before every lap. Each was checked afterwards by reading the saved file, the window or, for Paint, by looking at the picture.
- **The laps**: the servers took turns, two laps each, within the same hour.

The ten jobs: write a line in a new Notepad tab; multiply two numbers in Calculator; add a row to an Excel sheet and save; add a sum formula and save; change one cell and save; open a text file, add a line at its end and save; write a note and save it under a new name; open a folder in File Explorer and select a file; pick the pencil and red in Paint; make a sheet's first row bold and save.

What is typed, the files and the names on the screen were Korean in every session, so the checks are the same ones whatever language a job was asked in.

## Asked in English (30 December)

The jobs were asked in English and the hand spoke its English wording, from this repository's copy as it is here.

| | Right | From the request (s) | After the server is connected (s) | Model (s) | Tools (s) | Tool calls | Model turns | Tokens |
|---|---|---|---|---|---|---|---|---|
| The other server, lap 1 | 10 of 10 | 363.0 | 299.3 | 163.3 | 191.7 | 130 | 140 | 251,502 |
| The other server, lap 2 | 10 of 10 | 326.5 | 262.7 | 149.5 | 163.5 | 118 | 128 | 214,935 |
| windows-hand-mcp, lap 1 | 10 of 10 | 150.7 | 132.0 | 87.8 | 34.5 | 37 | 47 | 88,044 |
| windows-hand-mcp, lap 2 | 10 of 10 | 142.1 | 123.4 | 83.5 | 30.0 | 34 | 44 | 80,817 |

"From the request" counts from the moment the agent is started. "After the server is connected" leaves out the server's own start, which took 6.4 s a job for the other server and 1.9 s for this hand. A server stays connected in normal use, so the second is the fairer number.

Tokens are counted the way a usage limit counts them: input, output and cache writes in full, cache reads at a tenth.

In time the hand is about 2.2 times as fast; it makes under a third of the tool calls and uses under 40% of the tokens.

### Job by job, seconds after the server is connected

| Job | The other server | windows-hand-mcp |
|---|---|---|
| New Notepad tab | 25.3, 27.3 | 11.0, 11.0 |
| Calculator | 46.0, 28.5 | 8.8, 9.0 |
| Excel: add a row | 44.1, 25.8 | 18.4, 17.8 |
| Excel: sum formula | 33.9, 37.2 | 11.6, 11.8 |
| Excel: change a cell | 61.9, 35.4 | 11.4, 14.0 |
| Notepad: add a line to a file | 21.1, 19.2 | 14.6, 14.1 |
| Notepad: save under a new name | 21.6, 33.6 | 19.0, 16.8 |
| File Explorer: select a file | 14.6, 15.7 | 13.3, 12.2 |
| Paint: pencil and red | 9.1, 9.2 | 7.8, 7.5 |
| Excel: bold first row | 21.7, 30.8 | 16.1, 9.2 |

The shop program of the film (below) was run in the same laps as an eleventh job: 20.9 and 16.8 s against 14.7 and 13.8 s, all four right.

### An earlier session the same morning: a job that came out wrong, and what was changed

About an hour before the table above, the same laps were run with the server as it had been the day before:

| | Right | Ten jobs, after the server is connected (s) | Tool calls | Tokens |
|---|---|---|---|---|
| The other server | 20 of 20 | 317.2, 280.2 | 125, 132 | 239,022, 230,697 |
| windows-hand-mcp | 19 of 20 | 129.4, 138.7 | 35, 38 | 86,269, 87,661 |

The job that came out wrong was to change one cell of a workbook and save. The agent changed the cell, read it back, and then told its user that the file was saved. It had sent neither the save step nor its `done` line. The hand looks at the result when the `done` line comes (did the file named in the task really change?), so that look never ran.

Going back over the records of all laps until then: in 7 of 158 jobs the agent had ended like that, writing to its user with the task still open (3 of the 24 asked in English, 4 of the 134 asked in Korean). Six of the seven were complete all the same.

The server now says when a task is over, in the answer to `hand_start` and in the description of `hand_steps`: a task is over when a `done` line has been sent and `[End]` has come back, and the report to the user is made from what `[End]` says. Both wordings were run again with those sentences, right afterwards, and then the table at the top of this section was measured:

| | Right | Ten jobs, after the server is connected (s) | Tool calls | Tokens | Ended with a `done` line |
|---|---|---|---|---|---|
| English wording, three laps | 30 of 30 | 135.2, 119.3, 128.3 | 36, 32, 33 | 89,360, 76,229, 79,492 | 30 of 30 |
| Korean wording, two laps | 20 of 20 | 127.9, 124.3 | 33, 33 | 101,623, 96,506 | 20 of 20 |

In the two laps of the table at the top every job ended with a `done` line as well. An agent can still stop calling a tool whenever it likes: the sentences make it rare, they cannot make it impossible. A workbook changed without a save step is closed unsaved when the server goes.

### English and Korean wording

What the hand says to the model (its instructions, the names of what it lists, what it answers after a step) comes in two wordings: English, the default here, and the Korean of the Woorung app (`WOORUNG_HAND_LANG=ko`). The English was written against the Korean piece by piece. In the earlier session the Korean wording took turns with the English, asked in Korean: 20 of 20 right, 132.5 and 129.1 s, 36 and 36 tool calls, 107,498 and 99,992 tokens. The two are level in time; the English takes about a sixth fewer tokens.

## Asked in Korean (29 December, evening)

The same ten jobs, asked in Korean, with the hand as it sits in the Woorung app (Korean wording, before the sentences about when a task is over).

| | Right | From the request (s) | After the server is connected (s) | Model (s) | Tools (s) | Tool calls | Model turns | Tokens |
|---|---|---|---|---|---|---|---|---|
| The other server, lap 1 | 10 of 10 | 372.6 | 303.6 | 166.8 | 189.2 | 121 | 131 | 226,350 |
| The other server, lap 2 | 10 of 10 | 377.1 | 307.9 | 157.8 | 212.9 | 124 | 134 | 229,492 |
| windows-hand-mcp, lap 1 | 10 of 10 | 169.6 | 150.1 | 105.3 | 34.6 | 39 | 49 | 109,561 |
| windows-hand-mcp, lap 2 | 10 of 10 | 164.2 | 144.5 | 98.4 | 36.2 | 39 | 49 | 108,337 |

| Job | The other server | windows-hand-mcp |
|---|---|---|
| New Notepad tab | 22.4, 31.2 | 12.9, 11.2 |
| Calculator | 40.3, 41.8 | 9.8, 9.9 |
| Excel: add a row | 33.8, 34.1 | 15.1, 14.6 |
| Excel: sum formula | 35.6, 31.2 | 15.3, 17.8 |
| Excel: change a cell | 51.9, 58.0 | 18.1, 12.5 |
| Notepad: add a line to a file | 25.2, 23.6 | 14.6, 16.1 |
| Notepad: save under a new name | 36.8, 37.3 | 26.6, 28.4 |
| File Explorer: select a file | 11.7, 15.0 | 15.6, 12.3 |
| Paint: pencil and red | 9.3, 10.5 | 9.2, 8.8 |
| Excel: bold first row | 36.6, 25.2 | 12.9, 12.9 |

## The three jobs in the film

The film in the readme shows three jobs done three ways, the takes of one lap side by side. They were measured the same way as the ten, two laps each, asked in Korean, in a second session on the night of 29 December. The third program is a small shop's order program made for the film (every order in it is invented): set a new order to "preparing", change its delivery time and save.

Seconds after the server is connected (inside the app: from the request):

| Job | The other server | windows-hand-mcp | Inside Woorung |
|---|---|---|---|
| Calculator | 41.7, 41.2 | 9.8, 11.0 | 7.3, 5.6 |
| Shop program | 19.0, 18.6 | 15.4, 12.7 | 5.7, 4.2 |
| Paint, in a smaller window | 9.6, 9.8 | 8.6, 8.4 | 2.6, 2.3 |

All eighteen takes ended right. In the shop program and in Paint the two mounted servers are close; the large difference is in Calculator.

Two things were left out and are said here. A first take of these laps had three empty command windows behind the test windows, opened by this repository's own check through a mistake that is now fixed; it was thrown away and the laps were run again. And one lap of this hand was cut short after its third job was done: the agent had written its closing words without sending the hand its `done` line, its host closed the server with the job still open, and the bench took that ending for a person's input. The lap was run again, and the server now tells the two apart.

## This repository's copy against the code in the app

The evening's numbers were measured with the hand as it sits in the app. The copy in this repository (the same code with small stand-ins for the parts of the app it does not carry) was then run from a folder outside the app, taking turns with the app's own: the ten jobs and the shop program, two laps each, asked in Korean, early on 30 December.

| | Right | Ten jobs, after the server is connected (s) | Tool calls |
|---|---|---|---|
| This repository's copy | 22 of 22 | 130.6, 130.3 | 37, 37 |
| The code in the app | 22 of 22 | 127.7, 129.5 | 37, 37 |

The same within two percent. These laps were faster than the evening's (150 s and 145 s) for both: nothing was being recorded, and it was another hour of the day.

## Read this before quoting the numbers

- **Where the two are level.** In File Explorer and Paint the two servers took about the same time. The large differences are in Excel and in Calculator.
- **Excel is done differently.** This hand changes a workbook through Excel's own automation, without a window. The other server works the visible window. Without the four Excel jobs the hand is 1.9 times as fast; on the Excel jobs alone, 2.6 times (asked in Korean: 1.7 and 2.6).
- **Screenshots matter for the other server.** An earlier run on 29 December with its pictures turned off took it 724 s and 739 s and got 18 of 20 right. That was not its recommended way and those numbers are not the ones to quote.
- **Its shell and file tools were left out.** With them an agent can write a file without touching the screen, which is another contest.
- **One computer, one agent, one model.** Nothing here says how other agents or models do.
- **A Korean Windows.** The names on the screen, the files and what was typed were Korean in every lap. An English Windows was not measured.
- **The time of day matters.** The model answered about twice as fast in the evening as in the afternoon, for both servers. Only laps that took turns within the same hour are compared.

## Inside Woorung

The same hand, run by the Woorung app with its own model session (the same model), did the ten jobs in 65.4 s and 68.5 s, all right (29 December, evening, asked in Korean). Three things make it faster there than on another agent:

1. **Fewer trips.** Mounted, every job has one call to start it and one more turn to say it is over: 49 model turns for ten jobs against 25 to 29 in the app.
2. **Shorter trips.** The app's session carries only the hand's own short instructions. A general agent carries its own instructions and tool descriptions on every turn (2.0 to 2.2 s a turn against 1.6 to 1.7 s).
3. **Steps start while the answer is being written.** In the app the hand begins the first step as soon as its line is there. Through MCP the tool is called when the whole answer is done.

## Things seen while measuring

- The other server once typed into a Microsoft feedback window that an Office notice had opened over Excel. The agent cancelled it without sending. This hand has a rule that stops it before a button named Submit.
- This hand once typed at the end of a note that was already open in Notepad, erased its own letters and went on in a new tab. That is fixed: it now looks before it writes into a window it has just opened.
