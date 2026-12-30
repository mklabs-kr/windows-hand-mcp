'use strict';
// Where this package keeps its own small files (the list of jobs, a log of numbers), and the one folder whose files the
// hand may open by name. WOORUNG_HAND_HOME (default: .woorung-hand in the user's folder), WOORUNG_HAND_WORK (default:
// work inside it). A file outside the work folder is refused before any step.
const path = require('path'), os = require('os');
const HOME = path.resolve(process.env.WOORUNG_HAND_HOME || path.join(os.homedir(), '.woorung-hand'));
const WORK = path.resolve(process.env.WOORUNG_HAND_WORK || path.join(HOME, 'work'));
const ws = (...p) => (p[0] === 'work' ? path.join(WORK, ...p.slice(1)) : path.join(HOME, ...p));
module.exports = { ws, HOME, WORK };
