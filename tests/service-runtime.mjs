#!/usr/bin/env node
// Runs the real Service.qml offscreen with a scripted worker, to prove that
// alerts, multi-sport polling, saved choices and crash recovery work.
import assert from "node:assert/strict"
import { spawnSync } from "node:child_process"
import { copyFileSync, cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { dirname, join, resolve } from "node:path"
import { fileURLToPath } from "node:url"
import { listRuntimeFiles } from "./stage-files.mjs"

const repository = resolve(dirname(fileURLToPath(import.meta.url)), "..")
const directory = mkdtempSync(join(tmpdir(), "omasports-service-"))
try {
  const systemShell = join(process.env.OMARCHY_PATH || "/usr/share/omarchy", "shell")
  for (const name of ["Commons", "Ui"]) cpSync(join(systemShell, name), join(directory, name), { recursive: true })
  for (const name of listRuntimeFiles(repository)) {
    const target = join(directory, "sports", name)
    mkdirSync(dirname(target), { recursive: true })
    copyFileSync(join(repository, name), target)
  }
  copyFileSync(join(repository, "tests/runtime/fake-worker.py"), join(directory, "sports/worker/omasports_worker.py"))
  copyFileSync(join(repository, "tests/runtime/service-shell.qml"), join(directory, "shell.qml"))
  const env = { ...process.env, HOME: directory, QT_QPA_PLATFORM: "offscreen", QT_QUICK_BACKEND: "software" }
  for (const key of ["WAYLAND_DISPLAY", "DISPLAY", "QS_CONFIG_PATH", "OMASPORTS_MOCK"]) delete env[key]
  const result = spawnSync("quickshell", ["--no-color", "--path", directory], { encoding: "utf8", timeout: 40000, env })
  const output = (result.stdout || "") + (result.stderr || "")
  assert.equal(result.error, undefined, output)
  assert.doesNotMatch(output, /RUNTIME_FAIL|Failed to load configuration|TypeError|ReferenceError|reply handling failed/, output)
  assert.match(output, /RUNTIME_PASS/, output)

  const requests = readFileSync(join(directory, "sports/worker/requests.log"), "utf8").trim().split("\n").map(line => JSON.parse(line))
  const alerts = requests.filter(r => r.op === "notify")
  assert.ok(alerts.length >= 1, "a followed team scored but no alert was sent")
  assert.ok(alerts.every(a => !/&(?!amp;|lt;|gt;)/.test(a.body)), "alert text must be escaped")
  assert.ok(!alerts.some(a => /ncaaf-other/.test(JSON.stringify(a))))
  const saved = requests.filter(r => r.op === "state-write").map(r => JSON.parse(r.payload)).at(-1)
  assert.equal(saved.ncaaf.standingsGroup, "Big 12 Conference")
  assert.deepEqual(saved.nba.teamIds, ["24"])
  console.log(`Service runtime passed (${requests.filter(r => r.op === "fetch-sport").length} fetches, ${alerts.length} alerts)`)
} finally {
  rmSync(directory, { recursive: true, force: true })
}
