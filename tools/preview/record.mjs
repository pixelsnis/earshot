// Records one loop of the scene and encodes it. Usage: node record.mjs KIT_FOLDER FRAMES_FOLDER OUTPUT.webp
// Time only moves from frame to frame, so nothing is dropped and several browsers can share the work. A browser can still
// run one frame behind another, so each records one unbroken stretch: alternating frames could flicker.
import { execFileSync } from 'node:child_process'
import { mkdirSync, readFileSync, rmSync, statSync } from 'node:fs'
import { createRequire } from 'node:module'
import { join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'

const [kit, frames, output] = process.argv.slice(2).map((p) => resolve(p))
const FPS = 25, BROWSERS = 5, LIMIT = 60 * FPS
const load = createRequire(join(kit, 'package.json'))
const { transformSync } = createRequire(load.resolve('vite'))('esbuild')
const { createServer } = await import(pathToFileURL(join(kit, 'node_modules/vite/dist/node/index.js')))
const { launch } = await import(pathToFileURL(join(kit, 'scripts/browser.mjs')))

rmSync(frames, { recursive: true, force: true })
mkdirSync(frames, { recursive: true })
const file = (i) => join(frames, `${String(i).padStart(4, '0')}.png`)
const clock = transformSync(readFileSync(join(kit, 'kit/clock.ts'), 'utf8'), { loader: 'ts', format: 'iife', globalName: 'Clock' }).code

/** Plays one loop, saving the frames from first up to end, and returns the loop's length in frames. */
async function record(url, first, end) {
  const browser = await launch()
  try {
    const page = await browser.newPage({ viewport: { width: 760, height: 560 }, deviceScaleFactor: 2 })
    await page.addInitScript(`${clock};Clock.installVirtualClock({ fps: ${FPS}, epoch: 0 })`)
    await page.goto(url)
    await page.waitForSelector('.es-stage .ss-stage', { state: 'attached' })
    await page.addStyleTag({ content: 'html, body, #root, #example { background: transparent !important }' })
    const step = () => page.evaluate(async () => { await window.__stageshow.clock.step(); return document.querySelector('.ss-stage').dataset.mark })
    let mark, i = 0, left = false
    for (let n = 0; mark !== 'home'; n++) { if (n > LIMIT) throw new Error('The scene never started'); mark = await step() }
    const clip = await page.locator('.ss-stage').boundingBox()
    for (; !(left && mark === 'home'); i++) {
      if (i > LIMIT) throw new Error('The scene never came back to its start')
      if (i >= first && i < end) await page.screenshot({ path: file(i), clip, omitBackground: true })
      mark = await step()
      left ||= mark !== 'home'
    }
    return i
  } finally { await browser.close() }
}

const server = await createServer({ root: join(kit, 'playground'), configFile: join(kit, 'playground/vite.config.ts'), server: { host: '127.0.0.1' }, logLevel: 'error' })
await server.listen()
let total
try {
  const { port } = server.httpServer.address()
  const url = `http://127.0.0.1:${port}/?capture=earshot`
  total = await record(url, 0, 0)
  const cut = (n) => Math.round((n * total) / BROWSERS)
  const totals = await Promise.all(Array.from({ length: BROWSERS }, (_, n) => record(url, cut(n), cut(n + 1))))
  if (totals.some((t) => t !== total)) throw new Error(`The browsers disagree on the loop's length: ${total}, ${totals}`)
} finally { await server.close() }

// Still moments become one long frame. Frequent key frames keep faint ghosts of earlier screens out of the black.
const runs = []
for (let i = 0; i < total; i++) {
  const png = readFileSync(file(i)), last = runs.at(-1)
  if (last?.png.equals(png)) last.ms += 1000 / FPS
  else runs.push({ png, path: file(i), ms: 1000 / FPS })
}
execFileSync('img2webp', ['-loop', '0', '-kmin', '7', '-kmax', '12', ...runs.flatMap((r) => ['-lossy', '-q', '90', '-m', '4', '-d', String(r.ms), r.path]), '-o', output], { stdio: 'ignore' })
console.log(`${output}: ${total / FPS} s, ${(statSync(output).size / 1e6).toFixed(1)} MB`)
