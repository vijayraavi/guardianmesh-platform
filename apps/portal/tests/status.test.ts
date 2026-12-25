import { test } from "node:test";
import assert from "node:assert/strict";
import { averageAqi, bandFor, neighborhoods, services } from "../lib/status.ts";

test("bandFor maps index ranges", () => {
  assert.equal(bandFor(41), "Good");
  assert.equal(bandFor(50), "Good");
  assert.equal(bandFor(62), "Satisfactory");
  assert.equal(bandFor(148), "Moderate");
});

test("averageAqi rounds and handles empty input", () => {
  assert.equal(averageAqi(neighborhoods), 84);
  assert.equal(averageAqi([]), 0);
});

test("sample neighborhoods have unique ids and a matching band", () => {
  const ids = new Set(neighborhoods.map((n) => n.id));
  assert.equal(ids.size, neighborhoods.length);
  for (const n of neighborhoods) assert.equal(bandFor(n.airQualityIndex), n.band);
});

test("service list names Sustainability and SafeRoute", () => {
  assert.deepEqual(services.map((s) => s.name), ["Sustainability", "SafeRoute"]);
});
