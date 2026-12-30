'use strict';
// The app's own model road is not part of this package: the hand is driven by the agent it is mounted on (drive(id, { ask })).
const none = () => { throw new Error('woorung-hand has no model of its own: mount it on an agent (mount/hand-mcp.js) or give drive() an ask function.'); };
module.exports = { text: none, session: none };
