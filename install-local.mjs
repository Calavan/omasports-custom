#!/usr/bin/env node
// Replaces the installed copy with this checkout, or restores a saved one.
import { execFileSync } from "node:child_process"
import { copyFileSync, cpSync, existsSync, mkdirSync, mkdtempSync, renameSync, rmSync } from "node:fs"
import { homedir } from "node:os"
import { dirname, join, resolve } from "node:path"
import { fileURLToPath } from "node:url"
import { listRuntimeFiles } from "./tests/stage-files.mjs"

const repository = dirname(fileURLToPath(import.meta.url))
const plugins = join(homedir(), ".config/omarchy/plugins")
const installed = join(plugins, "calavan.omasports")
const saved = join(homedir(), ".local/share/omasports-custom")
const [option, folder] = process.argv.slice(2)
if (option && (option !== "--restore" || !folder)) throw new Error("Usage: node install-local.mjs [--restore FOLDER]")
const restore = folder ? resolve(folder) : ""
if (restore && !existsSync(join(restore, "manifest.json"))) throw new Error(`No saved plugin at ${restore}`)

mkdirSync(saved, { recursive: true })
// Prepare the whole copy first, so a failure leaves the installed one alone.
const staged = join(mkdtempSync(join(saved, "staged-")), "calavan.omasports")
if (restore) cpSync(restore, staged, { recursive: true })
else {
  for (const name of [...listRuntimeFiles(repository), "manifest.json", "icon.png", "LICENSE", "THIRD_PARTY_NOTICES.md"]) {
    mkdirSync(dirname(join(staged, name)), { recursive: true })
    copyFileSync(join(repository, name), join(staged, name))
  }
}
execFileSync("omarchy", ["plugin", "validate", staged], { stdio: "inherit" })
if (existsSync(installed)) {
  const backup = join(saved, "previous-" + new Date().toISOString().replace(/[:.]/g, "-"))
  cpSync(installed, backup, { recursive: true, errorOnExist: true })
  renameSync(installed, join(dirname(staged), "replaced"))
  console.log(`Saved the previous copy to ${backup}`)
}
cpSync(staged, installed, { recursive: true })
rmSync(dirname(staged), { recursive: true, force: true })
console.log("Installed. Load it with: omarchy restart shell")
