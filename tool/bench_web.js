// Measures the web build in a real browser: scrolls the gallery with wheel
// events and reports frame pacing from requestAnimationFrame plus the
// library's own per-frame work counts.
//
//   node tool/bench_web.js <url> <label> [runs]
const puppeteer = require('puppeteer-core');

const URL = process.argv[2] || 'http://127.0.0.1:8080/';
const LABEL = process.argv[3] || 'web';
const RUNS = Number(process.argv[4] || 1);

const CHROME = process.env.CHROME_EXECUTABLE || '/snap/bin/chromium';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function measure(browser) {
  const page = await browser.newPage();
  await page.setViewport({ width: 1280, height: 720, deviceScaleFactor: 1 });

  const work = [];
  page.on('console', (m) => {
    const text = m.text();
    if (text.includes('WEB_WORK')) work.push(text.trim());
  });

  page.on('pageerror', (e) => console.log('PAGE_ERROR ' + e.message));
  page.on('requestfailed', (r) => console.log('REQ_FAILED ' + r.url()));
  await page.goto(URL, { waitUntil: 'domcontentloaded', timeout: 60000 });
  // Flutter swaps in its canvas once the engine starts; wait for it.
  await page
    .waitForFunction(() => !!document.querySelector('canvas') || !!document.querySelector('flt-glass-pane'), {
      timeout: 90000,
    })
    .catch(() => console.log('WARN no canvas'));
  // Let the shader load and the first copies settle.
  await sleep(8000);

  // Sample rAF while scrolling, entirely inside the page.
  const result = await page.evaluate(async () => {
    const frames = [];
    let last = performance.now();
    let running = true;
    const tick = () => {
      const now = performance.now();
      frames.push(now - last);
      last = now;
      if (running) requestAnimationFrame(tick);
    };
    requestAnimationFrame(tick);

    const canvas = document.querySelector('canvas') || document.body;
    // 60 wheel events a second down the page, then back up.
    const step = () => {
      canvas.dispatchEvent(new WheelEvent('wheel', { deltaY: 90, bubbles: true, cancelable: true }));
    };
    const timer = setInterval(step, 16);
    await new Promise((r) => setTimeout(r, 5000));
    clearInterval(timer);
    running = false;
    await new Promise((r) => setTimeout(r, 200));

    // Drop the first few: they include the scroll starting up.
    const kept = frames.slice(5).sort((a, b) => a - b);
    if (kept.length < 10) {
      // Software rendering can be slow enough that 5 s holds a handful of
      // frames; there is nothing to take a percentile of.
      return { frames: kept.length, mean_ms: NaN, p50_ms: NaN, p90_ms: NaN, p99_ms: NaN, over_16_7: 0, over_33: 0 };
    }
    const at = (q) => kept[Math.min(kept.length - 1, Math.floor(q * kept.length))];
    const mean = kept.reduce((a, b) => a + b, 0) / kept.length;
    return {
      frames: kept.length,
      mean_ms: mean,
      p50_ms: at(0.5),
      p90_ms: at(0.9),
      p99_ms: at(0.99),
      over_16_7: kept.filter((f) => f > 16.7).length,
      over_33: kept.filter((f) => f > 33).length,
    };
  });

  await page.close();
  const last = work[work.length - 1] || '';
  if (process.env.VERBOSE) console.log('RAW_WORK ' + work.slice(-3).join(' || '));
  const frosted = /frosted_px=(\d+)/.exec(last);
  const plain = /plain_px=(\d+)/.exec(last);
  const draws = /draws=(\d+)/.exec(last);

  return {
    ...result,
    draws_per_s: draws ? Number(draws[1]) : null,
    plain_MPx_per_s: plain ? Number(plain[1]) / 1e6 : null,
    frosted_MPx_per_s: frosted ? Number(frosted[1]) / 1e6 : null,
  };
}

(async () => {
  const browser = await puppeteer.launch({
    executablePath: CHROME,
    headless: 'new',
    args: [
      '--no-sandbox',
      '--disable-dev-shm-usage',
      '--window-size=1280,720',
      // Software rasterization, so the run measures fragment work rather than
      // whichever GPU the machine happens to have.
      ...(process.env.CHROME_SOFTWARE
        ? ['--disable-gpu', '--use-gl=swiftshader', '--disable-software-rasterizer=false']
        : ['--use-gl=angle', '--use-angle=vulkan', '--enable-features=Vulkan']),
      '--disable-frame-rate-limit',
      '--disable-gpu-vsync',
    ],
  });

  for (let i = 0; i < RUNS; i++) {
    const r = await measure(browser);
    console.log(
      `${LABEL}#${i + 1} frames=${r.frames} mean=${r.mean_ms.toFixed(2)}ms ` +
        `p50=${r.p50_ms.toFixed(2)}ms p90=${r.p90_ms.toFixed(2)}ms p99=${r.p99_ms.toFixed(2)}ms ` +
        `over16.7=${r.over_16_7} over33=${r.over_33} | ` +
        `draws/s=${r.draws_per_s} plain_MPx/s=${r.plain_MPx_per_s} frosted_MPx/s=${r.frosted_MPx_per_s}`
    );
  }

  await browser.close();
})();
