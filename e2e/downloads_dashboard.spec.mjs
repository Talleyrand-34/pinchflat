// Playwright end-to-end verification of the Downloads dashboard.
//
// Prereqs: a dev server seeded with priv/repo/dashboard_demo_seed.exs, reachable at BASE_URL.
// Run:  BASE_URL=http://localhost:4008 node e2e/downloads_dashboard.spec.mjs
// Screenshots are written to e2e/screenshots/. Exits non-zero if any assertion fails.
import { chromium } from 'playwright'
import { mkdirSync } from 'node:fs'

const BASE_URL = process.env.BASE_URL || 'http://localhost:4008'
const SHOTS = (
  process.env.SHOTS_DIR || new URL('./screenshots/', import.meta.url).pathname
).replace(/\/?$/, '/')
mkdirSync(SHOTS, { recursive: true })

let failures = 0
function check(name, cond) {
  if (cond) {
    console.log(`  ✓ ${name}`)
  } else {
    failures++
    console.error(`  ✗ ${name}`)
  }
}

const browser = await chromium.launch()
const page = await browser.newPage({ viewport: { width: 1440, height: 1000 } })

try {
  // 1. Nav & load
  console.log('1. Nav & load')
  await page.goto(`${BASE_URL}/downloads`, { waitUntil: 'networkidle' })
  await page.waitForSelector('text=Videos on disk')
  await page.screenshot({ path: `${SHOTS}01-loaded.png`, fullPage: true })

  const body = await page.textContent('body')
  check('sidebar has Downloads link', (await page.locator('a[href="/downloads"]').count()) > 0)
  check(
    'shows the four stat cards',
    ['Videos on disk', 'In download queue', 'Downloading now', 'Total on disk'].every((t) =>
      body.includes(t)
    )
  )
  check(
    'renders seeded sources',
    ['Fireship Lab', 'The Analog Archive', 'Deep Field Astronomy'].every((t) => body.includes(t))
  )
  check('shows a concurrency control', (await page.locator('#concurrency-value').count()) === 1)

  // 2. Per-source Start/Stop
  console.log('2. Per-source Start/Stop')
  const toggle = page.locator('button[phx-click="toggle_source"]').first()
  const beforeLabel = (await toggle.textContent()).trim()
  await toggle.click()
  await page.waitForTimeout(400)
  const afterLabel = (await toggle.textContent()).trim()
  check('Start/Stop label flips on click', beforeLabel !== afterLabel)
  await toggle.click() // restore
  await page.waitForTimeout(300)

  // 3. Global Pause / Resume
  console.log('3. Global Pause / Resume')
  const pauseBtn = page.locator('button[phx-click="toggle_pause"]')
  await pauseBtn.click()
  await page.waitForTimeout(400)
  check('header shows Paused after pause', (await pauseBtn.textContent()).includes('Paused'))
  await page.screenshot({ path: `${SHOTS}02-paused.png`, fullPage: true })
  await pauseBtn.click()
  await page.waitForTimeout(400)
  check('header shows running after resume', (await pauseBtn.textContent()).includes('running'))

  // 4. Concurrency +/- with persistence across reload
  console.log('4. Concurrency persistence')
  const readConc = async () =>
    parseInt((await page.locator('#concurrency-value').textContent()).trim(), 10)
  const startConc = await readConc()
  await page.locator('button[phx-click="concurrency"][phx-value-dir="inc"]').click()
  await page.waitForTimeout(400)
  const bumped = await readConc()
  check('concurrency increments', bumped === startConc + 1)
  await page.reload({ waitUntil: 'networkidle' })
  check('concurrency persists across reload', (await readConc()) === bumped)
  // restore
  await page.locator('button[phx-click="concurrency"][phx-value-dir="dec"]').click()
  await page.waitForTimeout(300)

  // 5. Request more
  console.log('5. Request more')
  const form = page.locator('form[phx-submit="request_more"]').first()
  await form.locator('input[name="amount"]').fill('5')
  await form.locator('button').click()
  await page.waitForSelector('text=/Queued .* more/', { timeout: 4000 })
  check(
    "shows a 'Queued N more' confirmation toast",
    (await page.textContent('body')).match(/Queued \d+ more/) != null
  )
  await page.screenshot({ path: `${SHOTS}03-request-more.png`, fullPage: true })

  // 6. Expand + tabs
  console.log('6. Expand + tabs')
  await page.locator('button[phx-click="toggle_expand"]').first().click()
  await page.waitForSelector('button[phx-click="set_tab"]')
  check(
    'expanding shows the tab bar',
    (await page.locator('button[phx-click="set_tab"]').count()) >= 4
  )
  // Default "All" tab lists the source's media (every seeded source has items).
  check('expanded source renders a file table', (await page.locator('table').count()) > 0)
  // Switching tabs re-renders the pane (row set changes; may be empty for some tabs).
  await page.locator('button[phx-value-tab="downloaded"]').first().click()
  await page.waitForTimeout(400)
  const paneText = await page.locator('div[class*="border-t"]').last().textContent()
  check(
    'Downloaded tab re-renders the pane',
    (await page.locator('table').count()) > 0 || paneText.includes('Nothing here')
  )
  await page.screenshot({ path: `${SHOTS}04-expanded-tabs.png`, fullPage: true })
} finally {
  await browser.close()
}

console.log(failures === 0 ? '\nALL PASSED' : `\n${failures} CHECK(S) FAILED`)
process.exit(failures === 0 ? 0 : 1)
