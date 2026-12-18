const puppeteer = require('/home/box/.local/lib/node_modules/@mermaid-js/mermaid-cli/node_modules/puppeteer');
const path = require('path');
(async () => {
  const [,, htmlFile, outPng, framesDir, nFrames, scale] = process.argv;
  const browser = await puppeteer.launch({ executablePath: '/usr/bin/google-chrome', headless: 'new', args: ['--no-sandbox', '--font-render-hinting=none'] });
  const page = await browser.newPage();
  const W = 2880, H = 1960;
  await page.setViewport({ width: W, height: H, deviceScaleFactor: Number(scale || 1) });
  await page.goto('file://' + path.resolve(htmlFile), { waitUntil: 'networkidle0' });
  await page.evaluate(() => document.fonts.ready);
  await page.evaluate(() => window.__render(0));
  await page.screenshot({ path: outPng, clip: { x: 0, y: 0, width: W, height: H } });
  const n = Number(nFrames || 0);
  if (n > 0) {
    const fs = require('fs'); fs.mkdirSync(framesDir, { recursive: true });
    for (let i = 0; i < n; i++) {
      await page.evaluate((t) => window.__render(t), i * 3000 / n);
      await page.screenshot({ path: path.join(framesDir, 'f' + String(i).padStart(3, '0') + '.png'), clip: { x: 0, y: 0, width: W, height: H } });
    }
  }
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
