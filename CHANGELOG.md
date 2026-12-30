# Changes

## 0.0.1 (trial)

- The desk hand as it runs in Woorung, with its helper for Windows.
- An MCP server over stdio with two tools, `hand_start` and `hand_steps`.
- The mount's own check with a stand-in helper (`node test/check.js`).
- Two wordings of what the hand says to the model: English (the default) and the Korean of the Woorung app (`WOORUNG_HAND_LANG=ko`).
- The server says when a task is over: after a `done` line has been sent and `[End]` has come back.
