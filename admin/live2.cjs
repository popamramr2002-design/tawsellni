const fs = require('fs');
const { chromium } = require('playwright');
const email = fs.readFileSync('/home/sandbox/.vault/tawsellni-admin-panel-b09b25/username', 'utf8').trim();
const password = fs.readFileSync('/home/sandbox/.vault/tawsellni-admin-panel-b09b25/password', 'utf8').trim();
const base = 'https://popamramr2002-design.github.io/tawsellni/admin';
(async () => {
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, locale: 'ar-EG' });
  const page = await ctx.newPage();
  page.on('pageerror', (e) => console.log('PAGE ERROR:', String(e.message).slice(0, 140)));
  await page.goto(`${base}/`, { waitUntil: 'networkidle', timeout: 90000 });
  await page.waitForTimeout(2000);
  const em = page.locator('input[type="email"], input[name="email"]').first();
  if (await em.count()) {
    console.log('signing in');
    await em.fill(email);
    await page.locator('input[type="password"]').first().fill(password);
    const sb = page.locator('button[type="submit"]').first();
    if (await sb.count()) await sb.click();
    else await page.getByRole('button').filter({ hasText: /دخول/ }).first().click();
    await page.waitForTimeout(9000);
  }
  for (const [route, name] of [['support', 'support'], ['settings/explained', 'settings']]) {
    await page.goto(`${base}/${route}/`, { waitUntil: 'networkidle', timeout: 90000 });
    await page.waitForTimeout(5000);
    const info = await page.evaluate(() => ({
      w: document.documentElement.scrollWidth,
      cw: document.documentElement.clientWidth,
      textLen: document.body.innerText.length,
      head: document.body.innerText.replace(/\s+/g, ' ').slice(0, 200),
      rows: document.querySelectorAll('.data-row').length,
      kv: document.querySelectorAll('.kv-row').length,
      tiles: document.querySelectorAll('.metric-tile').length,
    }));
    console.log(route, JSON.stringify(info));
    await page.screenshot({ path: `/downloads/live-${name}.png` });
  }
  await browser.close();
})().catch((e) => { console.log('ERR', e.message.slice(0, 200)); process.exit(1); });
