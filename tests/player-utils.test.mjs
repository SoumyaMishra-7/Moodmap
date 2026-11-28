import test from "node:test";
import assert from "node:assert/strict";

function nextIndex(index, length) { return length === 0 ? 0 : (index + 1) % length; }
function previousIndex(index, length) { return length === 0 ? 0 : (index - 1 + length) % length; }

test("queue navigation wraps around", () => {
  assert.equal(nextIndex(4, 5), 0);
  assert.equal(previousIndex(0, 5), 4);
});
