'use strict';
// Programs and sites the hand is not sent to at all (a service whose terms forbid automated use, a program you want
// left alone). Yours to fill: hands-off.json in WOORUNG_HAND_HOME, { "programs": ["process name", ...], "sites": ["host", ...] }.
const fs = require('fs'), P = require('./paths.js');
const mine = () => { try { return JSON.parse(fs.readFileSync(P.ws('hands-off.json'), 'utf8')); } catch { return {}; } };
const handsOffProgram = (proc) => { const p = String(proc || '').toLowerCase(); return (mine().programs || []).map(String).find((x) => x.toLowerCase() === p) ? { name: String(proc) } : null; };
const handsOffSite = (host) => { const h = String(host || '').toLowerCase(); const x = (mine().sites || []).map(String).find((s) => h === s.toLowerCase() || h.endsWith('.' + s.toLowerCase())); return x ? { name: x } : null; };
const handsOffWhy = (s) => s.name + (!/^ko/i.test(String(process.env.WOORUNG_HAND_LANG || '')) ? ': listed in hands-off.json, so the hand does not work it.' : ': hands-off.json에 적혀 있어 손으로 다루지 않아요.');
module.exports = { handsOffProgram, handsOffSite, handsOffWhy };
