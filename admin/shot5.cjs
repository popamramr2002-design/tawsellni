const fs = require('fs');
const { chromium } = require('playwright');
const email = fs.readFileSync('/home/sandbox/.vault/tawsellni-admin-panel-b09b25/username', 'utf8').trim();
const password = fs.readFileSync('/home/sandbox/.vault/tawsellni-admin-panel-b09b25/password', 'utf8').trim();
const base = 'http://localhost:8899/tawsellni/admin';
(async () => {
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, locale: 'ar-EG' });
  const page = await ctx.newPage();
  page.on('pageerror', (e) => console.log('PAGE ERROR:', String(e.message).slice(0, 160)));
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
  await page.goto(`${base}/settings/explained/`, { waitUntil: 'networkidle', timeout: 60000 });
  await page.waitForTimeout(3500);
  console.log(JSON.stringify(await page.evaluate(() => ({ w: document.documentElement.scrollWidth, cw: document.documentElement.clientWidth, rows: document.querySelectorAll('.kv-row').length, tiles: document.querySelectorAll('.metric-tile').length }))));
  await page.screenshot({ path: '/downloads/v4-settings-top.png' });
  const row = page.getByText('عمولة المشاوير').first();
  if (await row.count()) { await row.scrollIntoViewIfNeeded(); await page.waitForTimeout(400); await page.evaluate(() => window.scrollBy(0, -120)); await page.waitForTimeout(300); }
  await page.screenshot({ path: '/downloads/v4-settings-rows.png' });
  const btn = page.getByRole('button', { name: 'التفاصيل' }).first();
  if (await btn.count()) { await btn.click(); await page.waitForTimeout(500); await page.screenshot({ path: '/downloads/v4-settings-detail.png' }); console.log('detail ok'); }
  await browser.close();
})().catch((e) => { console.log('ERR', e.message.slice(0, 160)); process.exit(1); });
