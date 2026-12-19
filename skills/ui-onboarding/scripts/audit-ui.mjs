#!/usr/bin/env node
/**
 * PonyGo UI Dimension — ui2 Playwright Rendered Gate & Brownfield Ratchet
 *
 * Exit codes (strict priority 2 > 3 > 1 > 0):
 *   0 = pass
 *   1 = rendered violation (contrast, hit-target, reflow animation, specimen-not-rendered, or Brownfield net increase)
 *   2 = tool, config, Playwright missing, CSS.supports sentinel failure, or exemption anti-abuse (>20% DOM)
 *   3 = evidence insufficient (unreachable URL, HTTP >= 400, zero valid pages, or missing Brownfield baseline)
 */
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';
import {
  loadContract,
  resolveInsideRoot,
  findConfigPath,
  loadConfigFile,
  parseIsoDate,
  normalizeRoutePath,
  targetMatchesRoute,
  validateSchemaAndCommon,
  validateExemptionsGovernance,
  aggregateExitCode,
} from './lib-config.mjs';

function parseArgs(argv) {
  const opts = {
    root: process.cwd(),
    config: null,
    updateBaseline: false,
    json: false,
    timeoutMs: 15000,
    today: null,
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--root') {
      if (i + 1 >= argv.length) return { error: '--root requires a directory argument' };
      opts.root = path.resolve(argv[++i]);
    } else if (a === '--config') {
      if (i + 1 >= argv.length) return { error: '--config requires a file path' };
      opts.config = argv[++i];
    } else if (a === '--update-baseline') {
      opts.updateBaseline = true;
    } else if (a === '--timeout') {
      if (i + 1 >= argv.length) return { error: '--timeout requires milliseconds' };
      const ms = Number(argv[++i]);
      if (!Number.isFinite(ms) || ms <= 0) return { error: '--timeout must be a positive number' };
      opts.timeoutMs = ms;
    } else if (a === '--today') {
      if (i + 1 >= argv.length) return { error: '--today requires YYYY-MM-DD' };
      opts.today = argv[++i];
    } else if (a === '--json') {
      opts.json = true;
    } else if (a === '-h' || a === '--help') {
      console.error(
        'Usage: node audit-ui.mjs [--root <dir>] [--config <path>] [--update-baseline] [--timeout <ms>] [--json]'
      );
      process.exit(0);
    } else {
      return { error: `Unknown argument: ${a}` };
    }
  }
  return opts;
}

function getTodayUtc(todayArg) {
  if (todayArg) {
    const parsed = parseIsoDate(todayArg);
    if (!parsed) return null;
    return parsed;
  }
  const now = new Date();
  return new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()));
}

async function loadPlaywright(rootDir) {
  try {
    return await import('playwright');
  } catch {
    // continue
  }

  const require = createRequire(import.meta.url);
  const candidates = [];
  if (process.env.PLAYWRIGHT_MODULE_PATH) {
    candidates.push(process.env.PLAYWRIGHT_MODULE_PATH);
  }
  candidates.push(path.join(rootDir, 'node_modules', 'playwright'));
  if (process.env.NODE_PATH) {
    for (const dir of process.env.NODE_PATH.split(path.delimiter)) {
      if (dir.trim()) candidates.push(path.join(dir.trim(), 'playwright'));
    }
  }
  for (const cand of candidates) {
    try {
      if (fs.existsSync(cand)) {
        return require(cand);
      }
    } catch {
      // continue
    }
  }
  return null;
}

const STATIC_MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.htm': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.mjs': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.gif': 'image/gif',
  '.ico': 'image/x-icon',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.ttf': 'font/ttf',
};

function startStaticServer(rootDir, serveCfg) {
  return new Promise((resolve, reject) => {
    const staticAbs = resolveInsideRoot(rootDir, serveCfg.static_dir);
    if (!staticAbs || !fs.existsSync(staticAbs) || !fs.statSync(staticAbs).isDirectory()) {
      reject(new Error(`serve.static_dir does not exist or is not a directory: ${serveCfg.static_dir}`));
      return;
    }
    const host = (serveCfg.host || '127.0.0.1').trim();
    const port = typeof serveCfg.port === 'number' ? serveCfg.port : 4173;
    const spaFallback = serveCfg.spa_fallback !== false;

    const server = http.createServer((req, res) => {
      try {
        if (req.method !== 'GET' && req.method !== 'HEAD') {
          res.writeHead(405, { 'Content-Type': 'text/plain; charset=utf-8', 'X-Content-Type-Options': 'nosniff' });
          res.end('Method Not Allowed');
          return;
        }
        const rawUrl = (req.url || '/').split('?')[0];
        const decoded = decodeURIComponent(rawUrl);
        if (decoded.includes('\0') || decoded.includes('\\')) {
          res.writeHead(400, { 'Content-Type': 'text/plain; charset=utf-8', 'X-Content-Type-Options': 'nosniff' });
          res.end('Bad Request');
          return;
        }
        const rel = decoded.replace(/^\/+/, '') || 'index.html';
        let filePath = resolveInsideRoot(staticAbs, rel);
        if (!filePath || !fs.existsSync(filePath) || fs.statSync(filePath).isDirectory()) {
          if (spaFallback) {
            filePath = resolveInsideRoot(staticAbs, 'index.html');
          } else {
            res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8', 'X-Content-Type-Options': 'nosniff' });
            res.end('Not Found');
            return;
          }
        }
        if (!filePath || !fs.existsSync(filePath) || !fs.statSync(filePath).isFile()) {
          res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8', 'X-Content-Type-Options': 'nosniff' });
          res.end('Not Found');
          return;
        }
        const ext = path.extname(filePath).toLowerCase();
        const stat = fs.statSync(filePath);
        res.writeHead(200, {
          'Content-Type': STATIC_MIME_TYPES[ext] || 'application/octet-stream',
          'Content-Length': stat.size,
          'X-Content-Type-Options': 'nosniff',
        });
        if (req.method === 'HEAD') {
          res.end();
          return;
        }
        const stream = fs.createReadStream(filePath);
        stream.on('error', () => {
          if (!res.headersSent) {
            res.writeHead(500, { 'Content-Type': 'text/plain; charset=utf-8', 'X-Content-Type-Options': 'nosniff' });
            res.end('Internal Server Error');
          } else {
            res.destroy();
          }
        });
        res.on('close', () => stream.destroy());
        stream.pipe(res);
      } catch {
        if (!res.headersSent) {
          res.writeHead(400, { 'Content-Type': 'text/plain; charset=utf-8', 'X-Content-Type-Options': 'nosniff' });
          res.end('Bad Request');
        }
      }
    });

    server.once('error', (err) => {
      reject(new Error(`Failed to start built-in static server on ${host}:${port}: ${err.message}`));
    });
    server.listen(port, host, () => {
      resolve(server);
    });
  });
}

async function launchChromium(playwright) {
  const { chromium } = playwright;
  const envExec = process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE_PATH;
  if (envExec && fs.existsSync(envExec)) {
    return await chromium.launch({ executablePath: envExec, headless: true });
  }
  try {
    return await chromium.launch({ headless: true });
  } catch (err) {
    const cacheFallbacks = [];
    const pwCache = path.join(os.homedir(), '.cache', 'ms-playwright');
    if (fs.existsSync(pwCache)) {
      try {
        for (const ent of fs.readdirSync(pwCache).sort().reverse()) {
          if (ent.startsWith('chromium-')) {
            cacheFallbacks.push(path.join(pwCache, ent, 'chrome-linux64', 'chrome'));
            cacheFallbacks.push(path.join(pwCache, ent, 'chrome-linux', 'chrome'));
          } else if (ent.startsWith('chromium_headless_shell-')) {
            cacheFallbacks.push(path.join(pwCache, ent, 'chrome-headless-shell-linux64', 'chrome-headless-shell'));
          }
        }
      } catch {
        // ignore cache scan errors
      }
    }
    const systemFallbacks = [
      ...cacheFallbacks,
      '/usr/bin/chromium',
      '/usr/bin/chromium-browser',
      '/usr/bin/google-chrome',
      '/usr/bin/google-chrome-stable',
    ];
    for (const bin of systemFallbacks) {
      if (fs.existsSync(bin)) {
        return await chromium.launch({ executablePath: bin, headless: true });
      }
    }
    throw err;
  }
}

function getServeOrigin(cfg) {
  if (!cfg.serve || !cfg.serve.static_dir) return null;
  const host = (cfg.serve.host || '127.0.0.1').trim();
  const port = typeof cfg.serve.port === 'number' ? cfg.serve.port : 4173;
  const formattedHost = host.includes(':') ? `[${host}]` : host;
  return `http://${formattedHost}:${port}`;
}

function buildTargetUrls(cfg) {
  const serveOrigin = getServeOrigin(cfg);
  const targets = cfg.targets.map((raw) => {
    if (serveOrigin && !/^https?:\/\//i.test(raw)) {
      return serveOrigin + normalizeRoutePath(raw);
    }
    return raw;
  });
  const refRoute = cfg.reference_page?.route?.trim();
  if (refRoute && !targets.some((t) => targetMatchesRoute(t, refRoute))) {
    const firstHttp = targets.find((t) => /^https?:\/\//i.test(t));
    if (firstHttp && !/^https?:\/\//i.test(refRoute)) {
      try {
        const origin = new URL(firstHttp).origin;
        targets.push(origin + normalizeRoutePath(refRoute));
      } catch {
        targets.push(refRoute);
      }
    } else {
      targets.push(refRoute);
    }
  }
  return targets;
}

async function runPageAudit(page, params) {
  return await page.evaluate((p) => {
    const {
      theme,
      viewportName,
      minHitPx,
      exemptions,
      maxDomCoverageRatio,
    } = p;

    const toolErrors = [];
    const violations = [];

    // 1) Fail-closed CSS.supports & 1x1 Canvas 2D sentinel
    if (
      typeof CSS === 'undefined' ||
      typeof CSS.supports !== 'function' ||
      !CSS.supports('color', 'rgb(0, 0, 0)')
    ) {
      toolErrors.push('CSS.supports sentinel failed in browser context.');
      return { toolErrors, violations, specimenCount: 0 };
    }

    const canvas = document.createElement('canvas');
    canvas.width = 1;
    canvas.height = 1;
    const ctx = canvas.getContext('2d', { willReadFrequently: true });
    if (!ctx) {
      toolErrors.push('1x1 Canvas 2D context unavailable for color normalization.');
      return { toolErrors, violations, specimenCount: 0 };
    }

    // 1x1 Canvas 2D color normalization — MUST clearRect(0, 0, 1, 1) before EVERY sample
    function normalizeColor(cssColor) {
      ctx.clearRect(0, 0, 1, 1);
      ctx.fillStyle = 'rgba(0, 0, 0, 0)';
      ctx.fillStyle = cssColor;
      ctx.fillRect(0, 0, 1, 1);
      const data = ctx.getImageData(0, 0, 1, 1).data;
      return { r: data[0], g: data[1], b: data[2], a: data[3] / 255 };
    }

    // Porter-Duff source-over alpha compositing
    function sourceOver(src, dst) {
      const outA = src.a + dst.a * (1 - src.a);
      if (outA <= 0) return { r: 0, g: 0, b: 0, a: 0 };
      return {
        r: (src.r * src.a + dst.r * dst.a * (1 - src.a)) / outA,
        g: (src.g * src.a + dst.g * dst.a * (1 - src.a)) / outA,
        b: (src.b * src.a + dst.b * dst.a * (1 - src.a)) / outA,
        a: outA,
      };
    }

    function srgbChannelToLinear(c8) {
      const c = c8 / 255;
      return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
    }

    function relativeLuminance(rgb) {
      return (
        0.2126 * srgbChannelToLinear(rgb.r) +
        0.7152 * srgbChannelToLinear(rgb.g) +
        0.0722 * srgbChannelToLinear(rgb.b)
      );
    }

    function contrastRatio(c1, c2) {
      const l1 = relativeLuminance(c1);
      const l2 = relativeLuminance(c2);
      const lighter = Math.max(l1, l2);
      const darker = Math.min(l1, l2);
      return (lighter + 0.05) / (darker + 0.05);
    }

    function getParentAcrossShadow(el) {
      if (el.parentElement) return el.parentElement;
      const root = el.getRootNode ? el.getRootNode() : null;
      if (root && root.host) return root.host;
      return null;
    }

    const NON_RENDER_TAGS = new Set(['script', 'style', 'meta', 'link', 'head', 'title', 'noscript']);
    const shadowRoots = [];

    function getAllElementsDeep(rootNode) {
      const out = [];
      const stack = [rootNode];
      while (stack.length > 0) {
        const node = stack.pop();
        const children = node.children || [];
        for (let i = children.length - 1; i >= 0; i--) {
          const child = children[i];
          const tag = child.tagName ? child.tagName.toLowerCase() : '';
          if (!NON_RENDER_TAGS.has(tag)) {
            out.push(child);
          }
          if (child.shadowRoot) {
            shadowRoots.push(child.shadowRoot);
            stack.push(child.shadowRoot);
          }
          stack.push(child);
        }
      }
      return out;
    }

    const auditableElements = getAllElementsDeep(document);
    const totalElements = auditableElements.length;

    // 2) Exemption DOM coverage check (> 20% => exit 2)
    // Uses the EXACT same auditableElements (Light + Shadow DOM) as isExempt()
    const activeExemptions = Array.isArray(exemptions) ? exemptions : [];
    for (const ex of activeExemptions) {
      try {
        document.querySelector(ex.selector);
      } catch {
        toolErrors.push(`Invalid CSS selector in exemption: "${ex.selector}"`);
        continue;
      }
      let matched = 0;
      for (const el of auditableElements) {
        try {
          if (el.matches && el.matches(ex.selector)) matched++;
        } catch {
          // ignore
        }
      }
      if (totalElements > 0 && matched / totalElements > maxDomCoverageRatio) {
        toolErrors.push(
          `Exemption selector "${ex.selector}" matches ${matched}/${totalElements} DOM nodes (${((matched / totalElements) * 100).toFixed(1)}% > ${(maxDomCoverageRatio * 100).toFixed(0)}%).`
        );
      }
    }

    if (toolErrors.length > 0) {
      return { toolErrors, violations, specimenCount: 0 };
    }

    function isExempt(el, ruleName) {
      for (const ex of activeExemptions) {
        if (ex.rule !== ruleName) continue;
        try {
          if (el.matches && el.matches(ex.selector)) return true;
        } catch {
          // already validated
        }
      }
      return false;
    }

    function describeEl(el) {
      const tag = el.tagName ? el.tagName.toLowerCase() : 'node';
      const id = el.id ? `#${el.id}` : '';
      const cls =
        typeof el.className === 'string' && el.className.trim()
          ? '.' + el.className.trim().split(/\s+/).slice(0, 2).join('.')
          : '';
      return `${tag}${id}${cls}`;
    }

    // Visibility check walking full ancestor chain (including Shadow DOM hosts)
    function isElementVisible(el, style) {
      if (!style) return false;
      const rect = el.getBoundingClientRect();
      if (rect.width <= 0 || rect.height <= 0) return false;

      let cur = el;
      while (cur) {
        const st = cur === el ? style : getComputedStyle(cur);
        if (st.display === 'none' || st.visibility === 'hidden' || st.visibility === 'collapse') {
          return false;
        }
        const op = parseFloat(st.opacity);
        if (Number.isFinite(op) && op <= 0) return false;
        if (cur.getAttribute && cur.getAttribute('aria-hidden') === 'true') return false;
        cur = getParentAcrossShadow(cur);
      }
      return true;
    }

    function getEffectiveZIndex(node) {
      let cur = node;
      while (cur && cur !== document.documentElement) {
        const st = getComputedStyle(cur);
        if (st.zIndex && st.zIndex !== 'auto') {
          const z = parseInt(st.zIndex, 10);
          if (Number.isFinite(z)) return z;
        }
        cur = getParentAcrossShadow(cur);
      }
      return 0;
    }

    // Pre-collect painted positioned backdrop layers (including pointer-events:none / aria-hidden)
    // so sibling fixed/absolute dark/colored backdrops behind transparent wrappers resolve accurately.
    const backdropLayers = [];
    for (const node of auditableElements) {
      if (node === document.documentElement || node === document.body) continue;
      const st = getComputedStyle(node);
      if (st.position !== 'fixed' && st.position !== 'absolute') continue;
      const bg = normalizeColor(st.backgroundColor);
      if (bg.a <= 0) continue;
      const rect = node.getBoundingClientRect();
      if (rect.width <= 0 || rect.height <= 0) continue;
      let cumOp = 1;
      let hidden = false;
      let anc = node;
      while (anc) {
        const ast = anc === node ? st : getComputedStyle(anc);
        if (ast.display === 'none' || ast.visibility === 'hidden' || ast.visibility === 'collapse') {
          hidden = true;
          break;
        }
        const op = parseFloat(ast.opacity);
        if (Number.isFinite(op)) cumOp *= Math.max(0, Math.min(1, op));
        if (cumOp <= 0) {
          hidden = true;
          break;
        }
        anc = getParentAcrossShadow(anc);
      }
      if (hidden) continue;
      backdropLayers.push({
        el: node,
        rect,
        bg: { r: bg.r, g: bg.g, b: bg.b, a: bg.a * cumOp },
        zIndex: getEffectiveZIndex(node),
      });
    }

    // Collect ancestor chain [root -> ... -> el] with background & opacity for accurate alpha compositing,
    // plus any behind-element positioned backdrop layers covering the element's center.
    function getEffectiveColors(el, style) {
      const chain = [];
      const ancestorSet = new Set();
      let cur = el;
      while (cur) {
        ancestorSet.add(cur);
        const st = cur === el ? style : getComputedStyle(cur);
        const op = parseFloat(st.opacity);
        chain.push({
          node: cur,
          bg: normalizeColor(st.backgroundColor),
          opacity: Number.isFinite(op) ? Math.max(0, Math.min(1, op)) : 1,
        });
        cur = getParentAcrossShadow(cur);
      }
      chain.reverse(); // root -> ... -> el

      let compBg =
        theme === 'dark'
          ? { r: 14, g: 16, b: 23, a: 1 }
          : { r: 255, g: 255, b: 255, a: 1 };

      // Map each behind-element positioned backdrop to its Lowest Common Ancestor index in chain
      // so app-shell opaque ancestors above the backdrop paint BEFORE the backdrop, while cards
      // below the LCA paint AFTER the backdrop (matching true CSS paint order).
      const backdropsByLcaIdx = new Map();
      if (backdropLayers.length > 0) {
        const elRect = el.getBoundingClientRect();
        const cx = elRect.left + elRect.width / 2;
        const cy = elRect.top + elRect.height / 2;
        const elZ = getEffectiveZIndex(el);
        const chainIndex = new Map();
        for (let idx = 0; idx < chain.length; idx++) {
          chainIndex.set(chain[idx].node, idx);
        }
        for (let i = 0; i < backdropLayers.length; i++) {
          const b = backdropLayers[i];
          if (cx < b.rect.left || cx > b.rect.right || cy < b.rect.top || cy > b.rect.bottom) continue;
          if (ancestorSet.has(b.el) || el.contains(b.el)) continue;
          const isBehind =
            b.zIndex < elZ ||
            (b.zIndex === elZ && Boolean(b.el.compareDocumentPosition(el) & Node.DOCUMENT_POSITION_FOLLOWING));
          if (!isBehind) continue;
          // Find LCA index in chain by walking up from b.el
          let lcaIdx = 0;
          let walk = getParentAcrossShadow(b.el);
          while (walk) {
            if (chainIndex.has(walk)) {
              lcaIdx = chainIndex.get(walk);
              break;
            }
            walk = getParentAcrossShadow(walk);
          }
          if (!backdropsByLcaIdx.has(lcaIdx)) backdropsByLcaIdx.set(lcaIdx, []);
          backdropsByLcaIdx.get(lcaIdx).push({ b, idx: i });
        }
      }

      let cumulativeOpacity = 1;
      for (let idx = 0; idx < chain.length; idx++) {
        const layer = chain[idx];
        cumulativeOpacity *= layer.opacity;
        if (layer.bg.a > 0) {
          const effectiveLayer = {
            r: layer.bg.r,
            g: layer.bg.g,
            b: layer.bg.b,
            a: layer.bg.a * cumulativeOpacity,
          };
          compBg = sourceOver(effectiveLayer, compBg);
        }
        const attached = backdropsByLcaIdx.get(idx);
        if (attached) {
          attached.sort((a, b) => a.b.zIndex - b.b.zIndex || a.idx - b.idx);
          for (const item of attached) {
            compBg = sourceOver(item.b.bg, compBg);
          }
        }
      }

      const rawFg = normalizeColor(style.color);
      const effectiveFg = {
        r: rawFg.r,
        g: rawFg.g,
        b: rawFg.b,
        a: rawFg.a * cumulativeOpacity,
      };
      const fg = effectiveFg.a < 1 ? sourceOver(effectiveFg, compBg) : effectiveFg;
      return { fg, bg: compBg };
    }

    function getClippedRect(node) {
      const r = node.getBoundingClientRect();
      let left = r.left;
      let top = r.top;
      let right = r.right;
      let bottom = r.bottom;

      const nodeStyle = getComputedStyle(node);
      const isFixed = nodeStyle.position === 'fixed';

      let anc = getParentAcrossShadow(node);
      while (anc && anc !== document.documentElement) {
        const ancStyle = getComputedStyle(anc);
        if (isFixed) {
          // A position:fixed element is only clipped by ancestors that establish a containing block
          const createsCB =
            (ancStyle.transform && ancStyle.transform !== 'none') ||
            (ancStyle.filter && ancStyle.filter !== 'none') ||
            (ancStyle.perspective && ancStyle.perspective !== 'none');
          if (!createsCB) {
            anc = getParentAcrossShadow(anc);
            continue;
          }
        }
        const clipX = ['hidden', 'clip', 'auto', 'scroll'].includes(ancStyle.overflowX);
        const clipY = ['hidden', 'clip', 'auto', 'scroll'].includes(ancStyle.overflowY);
        if (clipX || clipY) {
          const ar = anc.getBoundingClientRect();
          if (clipX) {
            left = Math.max(left, ar.left);
            right = Math.min(right, ar.right);
          }
          if (clipY) {
            top = Math.max(top, ar.top);
            bottom = Math.min(bottom, ar.bottom);
          }
        }
        anc = getParentAcrossShadow(anc);
      }

      return {
        left,
        top,
        right,
        bottom,
        width: Math.max(0, right - left),
        height: Math.max(0, bottom - top),
      };
    }

    function parseDurationListMs(durStr) {
      if (!durStr) return [0];
      return durStr.split(',').map((s) => {
        const part = s.trim();
        if (part.endsWith('ms')) {
          const n = parseFloat(part);
          return Number.isFinite(n) ? n : 0;
        }
        if (part.endsWith('s')) {
          const n = parseFloat(part) * 1000;
          return Number.isFinite(n) ? n : 0;
        }
        return 0;
      });
    }

    const REFLOW_PROPS = new Set([
      'width',
      'height',
      'top',
      'left',
      'right',
      'bottom',
      'margin',
      'margin-top',
      'margin-right',
      'margin-bottom',
      'margin-left',
      'padding',
      'padding-top',
      'padding-right',
      'padding-bottom',
      'padding-left',
      'all',
    ]);

    const INTERACTIVE_SELECTOR =
      'button, a[href], input:not([type="hidden"]), select, textarea, [role="button"], [role="link"], [tabindex]:not([tabindex="-1"])';

    let specimenCount = 0;

    // 3) Walk all auditable elements
    for (const el of auditableElements) {
      const tag = el.tagName ? el.tagName.toLowerCase() : '';
      const style = getComputedStyle(el);

      // Optional lightweight semantic probe: data-ui-specimen
      if (el.hasAttribute && el.hasAttribute('data-ui-specimen')) {
        specimenCount++;
        if (!isElementVisible(el, style)) {
          violations.push({
            rule: 'specimen-not-rendered',
            viewport: viewportName,
            theme,
            selector: describeEl(el),
            message: `data-ui-specimen="${el.getAttribute('data-ui-specimen')}" is not rendered/visible (${viewportName}/${theme}).`,
          });
        }
      }

      if (!isElementVisible(el, style)) continue;
      const isDisabled = el.disabled === true || el.getAttribute('aria-disabled') === 'true';

      // 3a) WCAG Contrast check on elements with direct non-empty text nodes
      if (!isDisabled && !isExempt(el, 'contrast')) {
        let hasDirectText = false;
        for (const child of el.childNodes) {
          if (child.nodeType === Node.TEXT_NODE && child.nodeValue && child.nodeValue.trim().length > 0) {
            hasDirectText = true;
            break;
          }
        }
        if (hasDirectText) {
          const { fg, bg } = getEffectiveColors(el, style);
          const ratio = contrastRatio(fg, bg);
          const fontSize = parseFloat(style.fontSize) || 16;
          const fontWeight = parseInt(style.fontWeight, 10) || 400;
          const isLarge = fontSize >= 24 || (fontSize >= 18.66 && fontWeight >= 700);
          const threshold = isLarge ? 3.0 : 4.5;
          if (ratio < threshold) {
            violations.push({
              rule: 'contrast',
              viewport: viewportName,
              theme,
              selector: describeEl(el),
              message: `Contrast ${ratio.toFixed(2)}:1 < ${threshold}:1 on ${describeEl(el)} (${viewportName}/${theme}).`,
            });
          }
        }
      }

      // 3b) Dual-axis hit-target check: clip element & each valid <label> independently first
      if (!isDisabled && el.matches && el.matches(INTERACTIVE_SELECTOR) && !isExempt(el, 'hit-target')) {
        const elClipped = getClippedRect(el);
        const candidates = [elClipped];

        if (['input', 'select', 'textarea'].includes(tag)) {
          const labelSet = new Set();
          const wrapping = el.closest ? el.closest('label') : null;
          if (wrapping) labelSet.add(wrapping);
          if (el.id) {
            const rootNode = el.getRootNode ? el.getRootNode() : document;
            if (rootNode && typeof rootNode.querySelectorAll === 'function') {
              try {
                for (const lbl of rootNode.querySelectorAll(`label[for="${CSS.escape(el.id)}"]`)) {
                  labelSet.add(lbl);
                }
              } catch {
                // ignore
              }
            }
          }
          for (const lbl of labelSet) {
            const lblStyle = getComputedStyle(lbl);
            if (!isElementVisible(lbl, lblStyle)) continue;
            if (lblStyle.pointerEvents === 'none') continue;
            const lblClipped = getClippedRect(lbl);
            if (lblClipped.width > 0 && lblClipped.height > 0) {
              candidates.push(lblClipped);
              // Also allow union when control and label are adjacent or overlapping (gap <= 16px)
              const gapX = Math.max(0, Math.max(elClipped.left - lblClipped.right, lblClipped.left - elClipped.right));
              const gapY = Math.max(0, Math.max(elClipped.top - lblClipped.bottom, lblClipped.top - elClipped.bottom));
              if (elClipped.width > 0 && elClipped.height > 0 && gapX <= 16 && gapY <= 16) {
                const uLeft = Math.min(elClipped.left, lblClipped.left);
                const uTop = Math.min(elClipped.top, lblClipped.top);
                const uRight = Math.max(elClipped.right, lblClipped.right);
                const uBottom = Math.max(elClipped.bottom, lblClipped.bottom);
                candidates.push({
                  width: Math.max(0, uRight - uLeft),
                  height: Math.max(0, uBottom - uTop),
                });
              }
            }
          }
        }

        const passes = candidates.some(
          (c) => c.width >= minHitPx - 0.5 && c.height >= minHitPx - 0.5
        );
        if (!passes) {
          // Report the largest candidate area for clear diagnostics
          let best = elClipped;
          for (const c of candidates) {
            if (c.width * c.height > best.width * best.height) best = c;
          }
          violations.push({
            rule: 'hit-target',
            viewport: viewportName,
            theme,
            selector: describeEl(el),
            message: `Hit target ${best.width.toFixed(1)}x${best.height.toFixed(1)}px < ${minHitPx}x${minHitPx}px on ${describeEl(el)} (${viewportName}/${theme}).`,
          });
        }
      }

      // 3c) Computed transition-property reflow check (paired per-property with transitionDuration)
      if (!isExempt(el, 'reflow-animation')) {
        const props = (style.transitionProperty || '')
          .split(',')
          .map((s) => s.trim().toLowerCase())
          .filter(Boolean);
        const durations = parseDurationListMs(style.transitionDuration);
        for (let idx = 0; idx < props.length; idx++) {
          const prop = props[idx];
          const durMs = durations[idx % durations.length] || 0;
          if (durMs > 0 && REFLOW_PROPS.has(prop)) {
            violations.push({
              rule: 'reflow-animation',
              viewport: viewportName,
              theme,
              selector: describeEl(el),
              message: `Reflow transition-property "${prop}" (${durMs}ms) on ${describeEl(el)} (${viewportName}/${theme}).`,
            });
          }
        }
      }
    }

    // 4) @keyframes reflow animation check across document + Shadow DOM + adoptedStyleSheets
    function inspectRuleList(rules) {
      if (!rules) return;
      for (const rule of rules) {
        if (rule.type === CSSRule.KEYFRAMES_RULE) {
          const kfName = rule.name || 'unnamed';
          for (const frame of rule.cssRules || []) {
            if (!frame.style) continue;
            for (let i = 0; i < frame.style.length; i++) {
              const prop = frame.style[i].toLowerCase();
              if (REFLOW_PROPS.has(prop)) {
                violations.push({
                  rule: 'reflow-animation',
                  viewport: viewportName,
                  theme,
                  selector: `@keyframes ${kfName}`,
                  message: `Reflow property "${prop}" animated in @keyframes ${kfName} (${viewportName}/${theme}).`,
                });
              }
            }
          }
        } else if (rule.cssRules) {
          inspectRuleList(rule.cssRules);
        }
      }
    }

    const allSheets = [];
    for (const sheet of Array.from(document.styleSheets || [])) allSheets.push(sheet);
    for (const sheet of Array.from(document.adoptedStyleSheets || [])) allSheets.push(sheet);
    for (const sr of shadowRoots) {
      for (const sheet of Array.from(sr.styleSheets || [])) allSheets.push(sheet);
      for (const sheet of Array.from(sr.adoptedStyleSheets || [])) allSheets.push(sheet);
    }

    for (const sheet of allSheets) {
      try {
        inspectRuleList(sheet.cssRules);
      } catch {
        // Cross-origin stylesheet cannot be inspected
      }
    }

    return { toolErrors, violations, specimenCount };
  }, params);
}

async function applyTheme(page, strategy, theme) {
  await page.emulateMedia({ colorScheme: theme });
  await page.evaluate(
    ({ strat, th }) => {
      const root = document.documentElement;
      if (strat === 'class') {
        root.classList.toggle('dark', th === 'dark');
        root.classList.toggle('light', th === 'light');
      } else if (strat === 'data-theme') {
        root.setAttribute('data-theme', th);
        root.classList.toggle('dark', th === 'dark');
        root.classList.toggle('light', th === 'light');
      } else {
        if (root.getAttribute('data-theme') === 'light' || root.getAttribute('data-theme') === 'dark') {
          root.removeAttribute('data-theme');
        }
        root.classList.remove('dark', 'light');
      }
    },
    { strat: strategy, th: theme }
  );
}

function summarizeCounts(violations) {
  const counts = {};
  for (const v of violations) {
    const key = `${v.route}|${v.rule}`;
    counts[key] = (counts[key] || 0) + 1;
  }
  const sorted = {};
  for (const k of Object.keys(counts).sort()) {
    sorted[k] = counts[k];
  }
  return sorted;
}

async function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (opts.error) {
    console.error(`[ui2] ERROR: ${opts.error}`);
    process.exit(2);
  }

  const todayUtc = getTodayUtc(opts.today);
  if (!todayUtc) {
    console.error(`[ui2] ERROR: invalid --today date: ${opts.today}`);
    process.exit(2);
  }

  const contract = loadContract();
  const configPath = findConfigPath(opts.root, opts.config);
  if (!configPath) {
    const msg = opts.config
      ? `Config file not found: ${opts.config}`
      : 'No docs/ui-design.yaml|yml|json found in repository.';
    if (opts.json) {
      console.log(JSON.stringify({ level: 'ui2', exit_code: 2, tool_errors: [msg], evidence_errors: [], violations: [] }));
    }
    console.error(`[ui2] ERROR: ${msg}`);
    process.exit(2);
  }

  let cfg;
  try {
    cfg = loadConfigFile(configPath);
  } catch (err) {
    const msg = `Failed to parse config ${configPath}: ${err.message}`;
    if (opts.json) {
      console.log(JSON.stringify({ level: 'ui2', exit_code: 2, tool_errors: [msg], evidence_errors: [], violations: [] }));
    }
    console.error(`[ui2] ERROR: ${msg}`);
    process.exit(2);
  }

  const { configErrors, violations: schemaViolations } = validateSchemaAndCommon(cfg, opts.root, contract);
  const exGov = configErrors.length === 0
    ? validateExemptionsGovernance(cfg, opts.root, todayUtc, contract)
    : { configErrors: [], violations: [], activeExemptions: [] };

  const allConfigErrors = [...configErrors, ...exGov.configErrors];
  if (allConfigErrors.length > 0) {
    if (opts.json) {
      console.log(JSON.stringify({ level: 'ui2', exit_code: 2, tool_errors: allConfigErrors, evidence_errors: [], violations: [] }));
    }
    for (const e of allConfigErrors) console.error(`[ui2] CONFIG_ERROR: ${e}`);
    process.exit(2);
  }

  const playwright = await loadPlaywright(opts.root);
  if (!playwright) {
    const msg = 'Playwright package is not available (fail-closed exit 2).';
    if (opts.json) {
      console.log(JSON.stringify({ level: 'ui2', exit_code: 2, tool_errors: [msg], evidence_errors: [], violations: [] }));
    }
    console.error(`[ui2] ERROR: ${msg}`);
    process.exit(2);
  }

  let browser;
  try {
    browser = await launchChromium(playwright);
  } catch (err) {
    const msg = `Failed to launch Playwright Chromium: ${err.message}`;
    if (opts.json) {
      console.log(JSON.stringify({ level: 'ui2', exit_code: 2, tool_errors: [msg], evidence_errors: [], violations: [] }));
    }
    console.error(`[ui2] ERROR: ${msg}`);
    process.exit(2);
  }

  const toolErrors = [];
  const evidenceErrors = [];
  // Non-ratchetable governance violations (floor violations, expired/invalid exemption ADRs)
  const governanceViolations = [...schemaViolations, ...exGov.violations];
  const renderedViolations = [];
  const targetUrls = buildTargetUrls(cfg);
  const maxDomCoverageRatio =
    typeof contract?.exemptions?.max_dom_coverage_ratio === 'number'
      ? contract.exemptions.max_dom_coverage_ratio
      : 0.2;

  const matrix = [
    { viewportName: 'desktop', viewport: cfg.viewports.desktop, minHitPx: cfg.hit_target.desktop_min_px, theme: 'light' },
    { viewportName: 'desktop', viewport: cfg.viewports.desktop, minHitPx: cfg.hit_target.desktop_min_px, theme: 'dark' },
    { viewportName: 'mobile', viewport: cfg.viewports.mobile, minHitPx: cfg.hit_target.mobile_min_px, theme: 'light' },
    { viewportName: 'mobile', viewport: cfg.viewports.mobile, minHitPx: cfg.hit_target.mobile_min_px, theme: 'dark' },
  ];

  let sampledPages = 0;
  let staticServer = null;

  // Validate auth.storage_state if configured
  let storageStatePath = undefined;
  if (cfg.auth && cfg.auth.storage_state) {
    const absState = resolveInsideRoot(opts.root, cfg.auth.storage_state);
    if (!absState || !fs.existsSync(absState) || !fs.statSync(absState).isFile()) {
      evidenceErrors.push(`auth.storage_state file not found: ${cfg.auth.storage_state}`);
    } else {
      storageStatePath = absState;
    }
  }

  const allowedOrigins = Array.from(
    new Set(
      targetUrls
        .map((u) => {
          try {
            return new URL(u).origin;
          } catch {
            return null;
          }
        })
        .filter(Boolean)
    )
  );

  if (cfg.serve && cfg.serve.static_dir && toolErrors.length === 0 && evidenceErrors.length === 0) {
    try {
      staticServer = await startStaticServer(opts.root, cfg.serve);
    } catch (err) {
      toolErrors.push(err.message);
    }
  }

  try {
    for (const targetUrl of (toolErrors.length === 0 && evidenceErrors.length === 0 ? targetUrls : [])) {
      if (!/^https?:\/\//i.test(targetUrl)) {
        evidenceErrors.push(`Target "${targetUrl}" is not an HTTP(S) URL and cannot be navigated.`);
        continue;
      }
      const routeKey = normalizeRoutePath(targetUrl);

      for (const cell of matrix) {
        const contextOpts = {
          viewport: { width: cell.viewport.width, height: cell.viewport.height },
          colorScheme: cell.theme,
        };
        if (storageStatePath) {
          contextOpts.storageState = storageStatePath;
        }
        const context = await browser.newContext(contextOpts);
        // Scope extra_http_headers strictly to target origins to prevent cross-origin credential leakage
        if (cfg.auth && cfg.auth.extra_http_headers && Object.keys(cfg.auth.extra_http_headers).length > 0) {
          const extraHeaders = { ...cfg.auth.extra_http_headers };
          const originSet = new Set(allowedOrigins);
          await context.route('**/*', (route) => {
            try {
              const reqOrigin = new URL(route.request().url()).origin;
              if (originSet.has(reqOrigin)) {
                return route.continue({
                  headers: { ...route.request().headers(), ...extraHeaders },
                });
              }
            } catch {
              // ignore malformed URLs
            }
            return route.continue();
          });
        }
        // Scope local_storage injection strictly to target origins
        if (cfg.auth && cfg.auth.local_storage && Object.keys(cfg.auth.local_storage).length > 0) {
          const entries = Object.entries(cfg.auth.local_storage);
          await context.addInitScript(({ kvPairs, origins }) => {
            try {
              if (!origins.includes(window.location.origin)) return;
              for (const [k, v] of kvPairs) {
                window.localStorage.setItem(k, v);
              }
            } catch {
              // ignore storage errors on opaque origins
            }
          }, { kvPairs: entries, origins: allowedOrigins });
        }
        const page = await context.newPage();
        if (cfg.auth && Array.isArray(cfg.auth.mock_routes) && cfg.auth.mock_routes.length > 0) {
          for (const mr of cfg.auth.mock_routes) {
            await page.route(mr.url_pattern, (route) => {
              const bodyStr = typeof mr.body === 'string' ? mr.body : JSON.stringify(mr.body ?? {});
              return route.fulfill({
                status: typeof mr.status === 'number' ? mr.status : 200,
                contentType: mr.content_type || 'application/json',
                body: bodyStr,
              });
            });
          }
        }
        try {
          let resp;
          try {
            resp = await page.goto(targetUrl, {
              waitUntil: 'networkidle',
              timeout: Math.min(opts.timeoutMs, 10000),
            });
          } catch (navErr) {
            if (/timeout/i.test(String(navErr && navErr.message))) {
              resp = await page.goto(targetUrl, {
                waitUntil: 'load',
                timeout: opts.timeoutMs,
              });
            } else {
              throw navErr;
            }
          }
          if (!resp) {
            evidenceErrors.push(`No HTTP response from ${targetUrl} (${cell.viewportName}/${cell.theme}).`);
            continue;
          }
          if (resp.status() >= 400) {
            evidenceErrors.push(`HTTP ${resp.status()} from ${targetUrl} (${cell.viewportName}/${cell.theme}).`);
            continue;
          }

          await applyTheme(page, cfg.dark_mode.strategy, cell.theme);
          await page.evaluate(async () => {
            if (document.fonts && document.fonts.ready) {
              try {
                await Promise.race([document.fonts.ready, new Promise((r) => setTimeout(r, 400))]);
              } catch {
                // ignore
              }
            }
            if (typeof document.getAnimations === 'function') {
              const finite = document.getAnimations().filter((a) => {
                try {
                  const t =
                    a.effect && typeof a.effect.getComputedTiming === 'function'
                      ? a.effect.getComputedTiming()
                      : null;
                  return t && t.iterations !== Infinity;
                } catch {
                  return false;
                }
              });
              if (finite.length > 0) {
                await Promise.race([
                  Promise.all(finite.map((a) => a.finished.catch(() => {}))),
                  new Promise((r) => setTimeout(r, 900)),
                ]);
              }
            }
            await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
          });

          const res = await runPageAudit(page, {
            theme: cell.theme,
            viewportName: cell.viewportName,
            minHitPx: cell.minHitPx,
            exemptions: exGov.activeExemptions,
            maxDomCoverageRatio,
          });
          sampledPages++;

          for (const te of res.toolErrors) {
            toolErrors.push(`${targetUrl} (${cell.viewportName}/${cell.theme}): ${te}`);
          }
          for (const v of res.violations) {
            renderedViolations.push({ ...v, route: routeKey, url: targetUrl });
          }
        } catch (err) {
          evidenceErrors.push(`Navigation/audit failed for ${targetUrl} (${cell.viewportName}/${cell.theme}): ${err.message}`);
        } finally {
          await context.close();
        }
      }
    }
  } finally {
    await browser.close();
    if (staticServer) {
      await new Promise((resolve) => {
        staticServer.close(() => resolve());
        if (typeof staticServer.closeAllConnections === 'function') {
          staticServer.closeAllConnections();
        }
      });
    }
  }

  if (sampledPages === 0 && evidenceErrors.length === 0) {
    evidenceErrors.push('Zero valid pages were sampled.');
  }

  const currentCounts = summarizeCounts(renderedViolations);
  const totalCount = renderedViolations.length;
  const baselineRel = cfg.baseline_file || '.agents/ui-baseline.json';
  const baselineAbs = resolveInsideRoot(opts.root, baselineRel);

  const ratchetViolations = [];

  if (opts.updateBaseline) {
    if (toolErrors.length === 0 && evidenceErrors.length === 0) {
      if (!baselineAbs) {
        toolErrors.push(`Invalid baseline_file path: ${baselineRel}`);
      } else {
        fs.mkdirSync(path.dirname(baselineAbs), { recursive: true });
        const payload = {
          schema: 'ponygo.ui-baseline/1',
          updated_at: new Date().toISOString(),
          total: totalCount,
          counts: currentCounts,
        };
        fs.writeFileSync(baselineAbs, JSON.stringify(payload, null, 2) + '\n', 'utf8');
        console.error(`[ui2] BASELINE UPDATED: ${baselineRel} (total=${totalCount})`);
      }
    }
  } else if (cfg.mode === 'brownfield') {
    if (!baselineAbs || !fs.existsSync(baselineAbs)) {
      evidenceErrors.push(
        `Brownfield baseline missing: ${baselineRel}. Run audit-ui.mjs --update-baseline first.`
      );
    } else {
      let base;
      try {
        base = JSON.parse(fs.readFileSync(baselineAbs, 'utf8'));
        if (!base || base.schema !== 'ponygo.ui-baseline/1' || typeof base.counts !== 'object' || base.counts === null) {
          throw new Error('Invalid baseline schema');
        }
      } catch (err) {
        toolErrors.push(`Corrupt Brownfield baseline ${baselineRel}: ${err.message}`);
        base = null;
      }
      if (base) {
        for (const [key, curVal] of Object.entries(currentCounts)) {
          const baseVal = Number(base.counts[key] || 0);
          if (curVal > baseVal) {
            ratchetViolations.push({
              rule: 'ratchet-regression',
              key,
              current: curVal,
              baseline: baseVal,
              message: `Brownfield net increase on ${key}: current ${curVal} > baseline ${baseVal}.`,
            });
          }
        }
      }
    }
  }

  const codes = [];
  if (toolErrors.length > 0) codes.push(2);
  if (evidenceErrors.length > 0) codes.push(3);
  if (governanceViolations.length > 0) codes.push(1);
  if (!opts.updateBaseline) {
    if (cfg.mode === 'brownfield') {
      if (ratchetViolations.length > 0) codes.push(1);
    } else {
      if (renderedViolations.length > 0) codes.push(1);
    }
  }
  const exitCode = aggregateExitCode(codes);

  const report = {
    level: 'ui2',
    mode: cfg.mode,
    sampled_pages: sampledPages,
    total_violations: totalCount,
    counts: currentCounts,
    exit_code: exitCode,
    tool_errors: toolErrors,
    evidence_errors: evidenceErrors,
    governance_violations: governanceViolations,
    ratchet_violations: ratchetViolations,
    violations: renderedViolations,
  };

  if (opts.json) {
    console.log(JSON.stringify(report));
  }

  for (const e of toolErrors) console.error(`[ui2] TOOL_ERROR: ${e}`);
  for (const e of evidenceErrors) console.error(`[ui2] EVIDENCE_ERROR: ${e}`);
  for (const g of governanceViolations) console.error(`[ui2] GOVERNANCE_VIOLATION [${g.rule}]: ${g.message}`);
  for (const r of ratchetViolations) console.error(`[ui2] RATCHET_FAIL: ${r.message}`);
  if (cfg.mode === 'greenfield' || opts.updateBaseline) {
    for (const v of renderedViolations.slice(0, 30)) {
      console.error(`[ui2] VIOLATION [${v.rule}] ${v.route}: ${v.message}`);
    }
  }
  if (exitCode === 0) {
    console.error(
      `[ui2] PASS (mode=${cfg.mode}, sampled_pages=${sampledPages}, total_violations=${totalCount})`
    );
    if (cfg.mode === 'brownfield' && totalCount === 0) {
      console.error(
        `[ui2] HINT: Brownfield baseline is at 0 violations. Ready to graduate: set "mode: greenfield" and declare "reference_page" in docs/ui-design.yaml, then remove ${baselineRel}.`
      );
    }
  }

  process.exit(exitCode);
}

main().catch((err) => {
  console.error(`[ui2] FATAL: ${err.message}`);
  process.exit(2);
});
