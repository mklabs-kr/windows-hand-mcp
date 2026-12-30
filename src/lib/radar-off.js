'use strict';
// In the app the hand may work the app's own screens, and this part holds what it never does there. This package has no
// such screens: nothing is "ours".
module.exports = { ours: () => false, line: () => '', nameStop: () => false, tell: async () => ({ ok: true, refused: [] }) };
