import { writeFileSync } from "node:fs";
import { resolve } from "node:path";

const { test, run } = await import(resolve(process.env.LOGOS_QT_MCP, "test-framework/framework.mjs"));

async function object(app, objectName) {
  let match = null;
  await app.waitFor(async () => {
    match = ((await app.findByProperty("objectName", objectName)).matches ?? [])[0];
    if (!match) throw new Error(`no ${objectName}`);
  }, { timeout: 60000, interval: 500, description: `${objectName} to exist` });
  return match;
}

async function read(app, target, expression) {
  const answer = await app.inspector.send("evaluate", { objectId: target.id ?? target.objectId, expression });
  if (answer.error) throw new Error(answer.error);
  return String(answer.result);
}

test("the app opens and reaches its backend", async (app) => {
  const play = await object(app, "play");
  await app.waitFor(async () => {
    if (await read(app, play, "enabled") !== "true") throw new Error("Play is disabled");
  }, { timeout: 60000, interval: 500, description: "Play to be enabled" });
});

test("Play starts the 3D game, which reports back", async (app) => {
  await app.click("Play");
  const status = await object(app, "status");
  await app.waitFor(async () => {
    const text = await read(app, status, "text");
    if (!text.startsWith("Open in its own window")) throw new Error(`status is "${text}"`);
  }, { timeout: 120000, interval: 1000, description: "the game to report its graphics adapter" });
  console.log(await read(app, status, "text"));
});

test("the app shows the state of the Logos network", async (app) => {
  const network = await object(app, "network");
  await app.waitFor(async () => {
    const text = await read(app, network, "text");
    if (!text.includes("waiting for other nodes") && !text.includes("online")) throw new Error(`network is "${text}"`);
  }, { timeout: 60000, interval: 1000, description: "the delivery node to start" });
  console.log(await read(app, network, "text"));
});

test("the page shows its cover", async (app) => {
  const shot = await app.screenshot();
  if (process.env.SHOT) writeFileSync(process.env.SHOT, Buffer.from(shot.image, "base64"));
  if (!(shot.width > 300)) throw new Error("no picture");
});

run();
