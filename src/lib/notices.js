'use strict';
// A line for the person at the computer (the hand stopped before a button, a security window is in front). In the app
// this is a notice on the screen; here it goes to the server's error stream, where the agent's host shows it.
const add = (kind, text) => { try { process.stderr.write('[woorung-hand] ' + String(text || '') + '\n'); } catch { /* closed */ } };
module.exports = { add };
