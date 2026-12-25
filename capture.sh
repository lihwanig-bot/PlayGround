#!/usr/bin/env bash
set -euo pipefail

: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to the evidence directory}"
/usr/bin/time -p mkdir -p "$CAPTURE_DIR"
/usr/bin/time -p node --input-type=module <<'NODE'
import { chromium } from '/home/runner/.local/share/omgithub-playwright/node_modules/playwright/index.mjs';
import { mkdirSync } from 'node:fs';
import { join } from 'node:path';

const url = process.env.CAPTURE_URL;
const output = process.env.CAPTURE_DIR;
mkdirSync(output, { recursive: true });
const isTransient = error => {
  const message = String(error?.message || error);
  return error?.name === 'TimeoutError' || /net::ERR_|ECONN|socket hang up|browser.*(closed|disconnected)|target.*closed/i.test(message);
};
let browser;
let defect = false;
try {
  browser = await chromium.launch({ headless: true, args: ['--no-sandbox'] }).catch(error => { error.exitCode = 75; throw error; });
  for (const [name, width, height] of [['desktop', 1280, 800], ['mobile', 390, 844]]) {
    let page;
    try {
      page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 });
      const pageErrors = [];
      page.on('pageerror', error => { pageErrors.push(error.message); console.error(`${name} page error: ${error.message}`); });
      page.on('console', msg => { if (msg.type() === 'error') console.error(`${name} console: ${msg.text()}`); });
      const response = await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 45000 });
      if (!response?.ok()) {
        const error = new Error(`Preview returned HTTP ${response?.status() ?? 'no response'}: ${url}`);
        error.exitCode = response && response.status() >= 500 ? 75 : 1;
        throw error;
      }
      await page.waitForTimeout(1000);
      const rendered = await page.evaluate(() => {
        const body = document.body;
        const root = document.documentElement;
        const text = body?.innerText.trim() || '';
        const visibleGraphic = [...(body?.querySelectorAll('canvas,svg') || [])].some(node => {
          const rect = node.getBoundingClientRect();
          const style = getComputedStyle(node);
          return rect.width > 0 && rect.height > 0 && style.display !== 'none' && style.visibility !== 'hidden';
        });
        const content = Boolean(body && root.clientWidth > 0 && root.clientHeight > 0 && (text.length > 0 || visibleGraphic));
        return { content, title: document.title, text: text.slice(0, 160) };
      });
      if (!rendered.content) {
        console.error(`${name} rendered-content check failed: ${JSON.stringify(rendered)}`);
        defect = true;
      }
      if (pageErrors.length) defect = true;
      await page.screenshot({ path: join(output, `final-${name}.png`), fullPage: true, timeout: 30000 });
      console.log(`Saved ${name} screenshot (${width}x${height}): ${rendered.title}`);
      await page.close();
    } catch (error) {
      console.error(`${name} capture failed:`, error);
      if (error.exitCode === 75 || isTransient(error)) error.exitCode = 75;
      else error.exitCode ||= 1;
      throw error;
    } finally {
      await page?.close().catch(() => {});
    }
  }
} catch (error) {
  console.error(error);
  process.exitCode = error.exitCode || (isTransient(error) ? 75 : 1);
} finally {
  await browser?.close().catch(error => { console.error(error); process.exitCode ||= 75; });
}
if (!process.exitCode && defect) process.exitCode = 1;
NODE
