const fs = require('fs');
const { chromium } = require('playwright');
const email = fs.readFileSync('/home/sandbox/.vault/tawsellni-admin-panel-b09b25/username', 'utf8').trim();
const password = fs.readFileSync('/home/sandbox/.vault/tawsellni-admin-panel-b09b25/password', 'utf8').trim();
const base = 'http://localhost:8899/tawsellni/admin';
(async () => {
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, locale: 'ar-EG' });
  const page = await ctx.newPage();
  page.on('pageerror', (e) => console.log('PAGE ERROR:', String(e.message).slice(0, 140)));
  await page.goto(`${base}/`, { waitUntil: 'networkidle', timeout: 60000 });
  const em = page.locator('input[type="email"], input[name="email"]').first();
  if (await em.count()) {
    await em.fill(email);
    await page.locator('input[type="password"]').first().fill(password);
    const sb = page.locator('button[type="submit"]').first();
    if (await sb.count()) await sb.click();
    else await page.getByRole('button').filter({ hasText: /دخول/ }).first().click();
    await page.waitForTimeout(8000);
  }
  await page.goto(`${base}/support/`, { waitUntil: 'networkidle', timeout: 60000 });
  await page.waitForTimeout(4000);
  const info = await page.evaluate(() => ({
    w: document.documentElement.scrollWidth, cw: document.documentElement.clientWidth,
    text: document.body.innerText.replace(/\s+/g, ' ').slice(0, 240),
    rows: document.querySelectorAll('.data-row, .kv-row').length,
  }));
  console.log(JSON.stringify(info, null, 1));
  await page.screenshot({ path: '/downloads/local-support.png' });
  await browser.close();
})().catch((e) => { console.log('ERR', e.message.slice(0, 160)); process.exit(1); });
