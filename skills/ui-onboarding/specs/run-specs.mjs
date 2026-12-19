#!/usr/bin/env node
/**
 * PonyGo UI Dimension — Deterministic Positive/Negative Specs Suite
 * Zero external network dependencies (uses built-in local HTTP server + temp dirs).
 */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';
import assert from 'node:assert/strict';
import { spawn, execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const SKILL_DIR = path.resolve(__dirname, '..');
const CHECK_DECL = path.join(SKILL_DIR, 'scripts', 'check-declaration.mjs');
const AUDIT_UI = path.join(SKILL_DIR, 'scripts', 'audit-ui.mjs');
const TOKENS_SRC = path.join(SKILL_DIR, 'references', 'tokens.css');
const SHOWCASE_SRC = path.join(SKILL_DIR, 'references', 'showcase.example.html');

function runNode(scriptPath, args, cwd) {
  return new Promise((resolve, reject) => {
    const child = spawn(process.execPath, [scriptPath, ...args], {
      cwd,
      env: process.env,
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    let stdout = '';
    let stderr = '';
    child.stdout.on('data', (d) => { stdout += d.toString(); });
    child.stderr.on('data', (d) => { stderr += d.toString(); });
    child.on('error', reject);
    child.on('close', (code) => resolve({ status: code, stdout, stderr }));
  });
}

function startLocalServer(routes) {
  return new Promise((resolve, reject) => {
    const server = http.createServer((req, res) => {
      const urlPath = (req.url || '/').split('?')[0];
      const entry = routes[urlPath];
      if (!entry) {
        res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
        res.end('Not Found');
        return;
      }
      res.writeHead(200, { 'Content-Type': entry.contentType });
      res.end(entry.body);
    });
    server.on('error', reject);
    server.listen(0, '127.0.0.1', () => {
      const addr = server.address();
      resolve({
        server,
        baseUrl: `http://127.0.0.1:${addr.port}`,
      });
    });
  });
}

function makeTempProject(prefix) {
  return fs.mkdtempSync(path.join(os.tmpdir(), `ponygo-ui-spec-${prefix}-`));
}

function writeFile(root, rel, content) {
  const abs = path.join(root, rel);
  fs.mkdirSync(path.dirname(abs), { recursive: true });
  fs.writeFileSync(abs, content, 'utf8');
  return abs;
}

function makeConfig({
  mode = 'greenfield',
  strategy = 'data-theme',
  styling = ['vanilla-css', 'tailwind'],
  tokensFile = 'src/styles/tokens.css',
  refFile = 'src/pages/showcase.html',
  refRoute = '/__ui-kit',
  targets = [],
  exemptions = [],
}) {
  const lines = [
    'schema_version: 2',
    `mode: ${mode}`,
    'stack:',
    '  styling:',
    ...styling.map((s) => `    - ${s}`),
    'dark_mode:',
    `  strategy: ${strategy}`,
    `tokens_file: ${tokensFile}`,
  ];
  if (refFile !== null || refRoute !== null) {
    lines.push('reference_page:');
    if (refFile !== null) lines.push(`  file: ${refFile}`);
    if (refRoute !== null) lines.push(`  route: ${refRoute}`);
  }
  lines.push('targets:');
  for (const t of targets) lines.push(`  - ${t}`);
  lines.push(
    'viewports:',
    '  desktop:',
    '    width: 1440',
    '    height: 900',
    '  mobile:',
    '    width: 390',
    '    height: 844',
    'hit_target:',
    '  mobile_min_px: 44',
    '  desktop_min_px: 24',
    'baseline_file: .agents/ui-baseline.json'
  );
  if (exemptions.length === 0) {
    lines.push('exemptions: []');
  } else {
    lines.push('exemptions:');
    for (const ex of exemptions) {
      lines.push(`  - rule: ${ex.rule}`);
      lines.push(`    selector: "${ex.selector}"`);
      lines.push(`    adr: "${ex.adr}"`);
      lines.push(`    expires_at: "${ex.expires_at}"`);
    }
  }
  return lines.join('\n') + '\n';
}

async function runSpecs() {
  const tokensCss = fs.readFileSync(TOKENS_SRC, 'utf8');
  const showcaseHtml = fs.readFileSync(SHOWCASE_SRC, 'utf8').replace('./tokens.css', '/tokens.css');

  const violatingHtml = `<!doctype html>
<html lang="en" data-theme="light">
<head>
  <meta charset="utf-8" />
  <link rel="stylesheet" href="/tokens.css" />
  <style>
    body { margin: 0; background: var(--surface-canvas); color: var(--text-primary); }
    .tiny-btn { width: 18px; height: 18px; padding: 0; border: none; background: var(--accent-primary); color: var(--text-on-accent); }
    @keyframes badExpand { from { width: 100px; } to { width: 200px; } }
    .anim { animation: badExpand 1s linear; }
  </style>
</head>
<body>
  <button type="button" class="tiny-btn">x</button>
  <div class="anim">Animated</div>
</body>
</html>`;

  const shadowAbuseHtml = `<!doctype html>
<html lang="en" data-theme="light">
<head>
  <meta charset="utf-8" />
  <link rel="stylesheet" href="/tokens.css" />
  <style>body { margin: 0; background: var(--surface-canvas); color: var(--text-primary); }</style>
</head>
<body>
  <div id="host"></div>
  <script>
    const sr = document.getElementById('host').attachShadow({ mode: 'open' });
    sr.innerHTML = '<p class="shadow-exempt">1</p><p class="shadow-exempt">2</p><p class="shadow-exempt">3</p><p class="shadow-exempt">4</p>';
  </script>
</body>
</html>`;

  const opacityContrastHtml = `<!doctype html>
<html lang="en" data-theme="light">
<head>
  <meta charset="utf-8" />
  <link rel="stylesheet" href="/tokens.css" />
  <style>
    body { margin: 0; background: var(--surface-canvas); color: var(--text-primary); }
    .faded { opacity: 0.2; }
    .hidden-wrap { opacity: 0; }
    .hidden-specimen { display: none; }
  </style>
</head>
<body>
  <p class="faded">Barely visible text</p>
  <div class="hidden-wrap"><button style="width:10px;height:10px">ignored</button></div>
  <div data-ui-specimen="card" class="hidden-specimen">Hidden specimen</div>
</body>
</html>`;

  const fixedBackdropHtml = `<!doctype html>
<html lang="en" data-theme="light">
<head>
  <meta charset="utf-8" />
  <link rel="stylesheet" href="/tokens.css" />
  <style>
    body { margin: 0; background: #ffffff; color: #111111; }
    .backdrop { position: fixed; inset: 0; pointer-events: none; background: #020617; }
    .fg-wrap { position: relative; z-index: 10; padding: 32px; }
    .fg-title { color: #ffffff; font-size: 20px; }
    .fg-badge { display: inline-block; padding: 6px 10px; background: rgba(255,255,255,0.12); color: rgba(255,255,255,0.85); font-size: 12px; }
  </style>
</head>
<body>
  <div id="app" style="background:#f4f4f2;min-height:100vh;">
    <div class="backdrop" aria-hidden="true"></div>
    <div class="fg-wrap">
      <h1 class="fg-title">Hero on Fixed Backdrop</h1>
      <span class="fg-badge">LOGO</span>
    </div>
  </div>
</body>
</html>`;

  const noBackdropBadHtml = `<!doctype html>
<html lang="en" data-theme="light">
<head>
  <meta charset="utf-8" />
  <link rel="stylesheet" href="/tokens.css" />
  <style>
    body { margin: 0; background: #ffffff; color: #111111; }
    .fg-title { color: #ffffff; font-size: 20px; }
  </style>
</head>
<body>
  <h1 class="fg-title">Invisible White on White</h1>
</body>
</html>`;

  const { server, baseUrl } = await startLocalServer({
    '/tokens.css': { contentType: 'text/css; charset=utf-8', body: tokensCss },
    '/__ui-kit': { contentType: 'text/html; charset=utf-8', body: showcaseHtml },
    '/bad': { contentType: 'text/html; charset=utf-8', body: violatingHtml },
    '/shadow-abuse': { contentType: 'text/html; charset=utf-8', body: shadowAbuseHtml },
    '/opacity-contrast': { contentType: 'text/html; charset=utf-8', body: opacityContrastHtml },
    '/fixed-backdrop': { contentType: 'text/html; charset=utf-8', body: fixedBackdropHtml },
    '/no-backdrop-bad': { contentType: 'text/html; charset=utf-8', body: noBackdropBadHtml },
  });

  const tempDirs = [];
  let passed = 0;
  const results = [];

  async function testCase(name, fn) {
    try {
      await fn();
      passed++;
      results.push({ name, ok: true });
      console.log(`PASS: ${name}`);
    } catch (err) {
      results.push({ name, ok: false, error: err.message });
      console.error(`FAIL: ${name}\n  ${err.message}`);
    }
  }

  try {
    // Spec 1: Positive pass (ui1 + ui2 => exit 0)
    await testCase('Spec 1: Positive compliant declaration & showcase page (exit 0)', async () => {
      const dir = makeTempProject('s1');
      tempDirs.push(dir);
      writeFile(dir, 'src/styles/tokens.css', tokensCss);
      writeFile(dir, 'src/pages/showcase.html', showcaseHtml);
      writeFile(
        dir,
        'docs/ui-design.yaml',
        makeConfig({
          mode: 'greenfield',
          targets: [`${baseUrl}/__ui-kit`],
        })
      );
      const r1 = await runNode(CHECK_DECL, ['--root', dir, '--today', '2026-12-18'], dir);
      assert.equal(r1.status, 0, `Expected ui1 exit 0, got ${r1.status}:\n${r1.stderr}`);
      const r2 = await runNode(AUDIT_UI, ['--root', dir, '--today', '2026-12-18'], dir);
      assert.equal(r2.status, 0, `Expected ui2 exit 0, got ${r2.status}:\n${r2.stderr}`);
    });

    // Spec 2: Rule violations (hardcoded color across CSS/styled-components/JSX + small hit-target + reflow @keyframes => exit 1)
    await testCase('Spec 2: Rule violations (multi-stack raw color, small hit-target, reflow @keyframes => exit 1)', async () => {
      const dir = makeTempProject('s2');
      tempDirs.push(dir);
      writeFile(dir, 'src/styles/tokens.css', tokensCss);
      writeFile(dir, 'src/pages/showcase.html', showcaseHtml);
      writeFile(dir, 'src/components/bad.css', '.danger { color: #ff0000; border-radius: 7px; transition: all 0.2s; }\n');
      writeFile(dir, 'src/components/Box.tsx', 'const Box = styled.div`\n  color: #123456;\n`;\nexport const A = () => <div style={{ color: "#abcdef" }} />;\n');
      writeFile(dir, 'src/components/Inline.vue', '<template><div /></template>\n<style>.one { color: #ff0000; }</style>\n');
      writeFile(
        dir,
        'docs/ui-design.yaml',
        makeConfig({
          mode: 'greenfield',
          styling: ['vanilla-css', 'tailwind', 'styled-components'],
          targets: [`${baseUrl}/__ui-kit`, `${baseUrl}/bad`],
        })
      );
      const r1 = await runNode(CHECK_DECL, ['--root', dir, '--today', '2026-12-18'], dir);
      assert.equal(r1.status, 1, `Expected ui1 exit 1, got ${r1.status}:\n${r1.stderr}`);
      assert.match(r1.stderr, /bad\.css/);
      assert.match(r1.stderr, /Box\.tsx/);
      assert.match(r1.stderr, /Inline\.vue/);
      assert.match(r1.stderr, /magic-radius/);
      assert.match(r1.stderr, /transition-all/);

      const r2 = await runNode(AUDIT_UI, ['--root', dir, '--today', '2026-12-18'], dir);
      assert.equal(r2.status, 1, `Expected ui2 exit 1, got ${r2.status}:\n${r2.stderr}`);
      assert.match(r2.stderr, /hit-target/);
      assert.match(r2.stderr, /reflow-animation/);
    });

    // Spec 3: Anti-abuse & security errors (wildcard *, :is(*), Shadow DOM >20%, --base flag injection => exit 2)
    await testCase('Spec 3: Anti-abuse & security (wildcard/:is(*), Shadow DOM >20%, --base flag injection => exit 2)', async () => {
      const dirA = makeTempProject('s3a');
      tempDirs.push(dirA);
      writeFile(dirA, 'src/styles/tokens.css', tokensCss);
      writeFile(dirA, 'src/pages/showcase.html', showcaseHtml);
      writeFile(dirA, '.agents/notes/implemented/ui/2026-12-18-ex.md', '# ADR\n\n## Alternatives considered\n- None\n');
      writeFile(
        dirA,
        'docs/ui-design.yaml',
        makeConfig({
          mode: 'greenfield',
          targets: [`${baseUrl}/__ui-kit`],
          exemptions: [
            {
              rule: 'contrast',
              selector: ':is(*)',
              adr: '.agents/notes/implemented/ui/2026-12-18-ex.md',
              expires_at: '2027-02-01',
            },
          ],
        })
      );
      const r1 = await runNode(CHECK_DECL, ['--root', dirA, '--today', '2026-12-18'], dirA);
      assert.equal(r1.status, 2, `Expected ui1 exit 2 for :is(*), got ${r1.status}:\n${r1.stderr}`);

      // Git flag injection via --base
      const rInj = await runNode(CHECK_DECL, ['--root', dirA, '--base=--output=/tmp/should-not-exist', '--today', '2026-12-18'], dirA);
      assert.equal(rInj.status, 2, `Expected exit 2 for --base flag injection, got ${rInj.status}`);

      // Shadow DOM >20% exemption abuse
      const dirB = makeTempProject('s3b');
      tempDirs.push(dirB);
      writeFile(dirB, 'src/styles/tokens.css', tokensCss);
      writeFile(dirB, 'src/pages/showcase.html', showcaseHtml);
      writeFile(dirB, '.agents/notes/implemented/ui/2026-12-18-ex.md', '# ADR\n\n## Alternatives considered\n- None\n');
      writeFile(
        dirB,
        'docs/ui-design.yaml',
        makeConfig({
          mode: 'greenfield',
          targets: [`${baseUrl}/__ui-kit`, `${baseUrl}/shadow-abuse`],
          exemptions: [
            {
              rule: 'contrast',
              selector: '.shadow-exempt',
              adr: '.agents/notes/implemented/ui/2026-12-18-ex.md',
              expires_at: '2027-02-01',
            },
          ],
        })
      );
      const r2 = await runNode(AUDIT_UI, ['--root', dirB, '--today', '2026-12-18'], dirB);
      assert.equal(r2.status, 2, `Expected ui2 exit 2 for Shadow DOM >20% exemption, got ${r2.status}:\n${r2.stderr}`);
    });

    // Spec 4: ADR governance failures (expired exemption & missing Alternatives considered => exit 1 in both ui1 & ui2)
    await testCase('Spec 4: ADR governance failures (expired exemption & missing Alternatives considered => exit 1)', async () => {
      const dir = makeTempProject('s4');
      tempDirs.push(dir);
      writeFile(dir, 'src/styles/tokens.css', tokensCss);
      writeFile(dir, 'src/pages/showcase.html', showcaseHtml);
      writeFile(dir, '.agents/notes/implemented/ui/2026-12-18-bad-adr.md', '# ADR\n\n## Decision\nExempt it.\n');
      writeFile(
        dir,
        'docs/ui-design.yaml',
        makeConfig({
          mode: 'greenfield',
          targets: [`${baseUrl}/__ui-kit`],
          exemptions: [
            {
              rule: 'contrast',
              selector: '.legacy-badge',
              adr: '.agents/notes/implemented/ui/2026-12-18-bad-adr.md',
              expires_at: '2026-01-01',
            },
          ],
        })
      );
      const r1 = await runNode(CHECK_DECL, ['--root', dir, '--today', '2026-12-18'], dir);
      assert.equal(r1.status, 1, `Expected ui1 exit 1, got ${r1.status}:\n${r1.stderr}`);
      assert.match(r1.stderr, /exemption-adr-invalid/);
      assert.match(r1.stderr, /exemption-expired/);

      const r2 = await runNode(AUDIT_UI, ['--root', dir, '--today', '2026-12-18'], dir);
      assert.equal(r2.status, 1, `Expected ui2 exit 1 for expired/invalid exemption, got ${r2.status}:\n${r2.stderr}`);
    });

    // Spec 5: Insufficient evidence (unreachable target URL => exit 3)
    await testCase('Spec 5: Insufficient evidence (unreachable URL => exit 3)', async () => {
      const dir = makeTempProject('s5');
      tempDirs.push(dir);
      writeFile(dir, 'src/styles/tokens.css', tokensCss);
      writeFile(dir, 'src/pages/showcase.html', showcaseHtml);
      writeFile(
        dir,
        'docs/ui-design.yaml',
        makeConfig({
          mode: 'greenfield',
          targets: ['http://127.0.0.1:1/__ui-kit'],
        })
      );
      const r2 = await runNode(AUDIT_UI, ['--root', dir, '--timeout', '3000', '--today', '2026-12-18'], dir);
      assert.equal(r2.status, 3, `Expected ui2 exit 3 for unreachable URL, got ${r2.status}:\n${r2.stderr}`);
    });

    // Spec 6: reference_page positive & negative cases
    await testCase('Spec 6: reference_page (Greenfield missing => 1; Brownfield empty => 0; Brownfield dangling => 1; route not in targets => 2)', async () => {
      const d6a = makeTempProject('s6a');
      tempDirs.push(d6a);
      writeFile(d6a, 'src/styles/tokens.css', tokensCss);
      writeFile(
        d6a,
        'docs/ui-design.yaml',
        makeConfig({
          mode: 'greenfield',
          refFile: null,
          refRoute: null,
          targets: [`${baseUrl}/__ui-kit`],
        })
      );
      const r6a = await runNode(CHECK_DECL, ['--root', d6a, '--today', '2026-12-18'], d6a);
      assert.equal(r6a.status, 1, `Expected Greenfield missing reference_page.file => exit 1, got ${r6a.status}:\n${r6a.stderr}`);

      const d6b = makeTempProject('s6b');
      tempDirs.push(d6b);
      writeFile(d6b, 'src/styles/tokens.css', tokensCss);
      writeFile(
        d6b,
        'docs/ui-design.yaml',
        makeConfig({
          mode: 'brownfield',
          refFile: null,
          refRoute: null,
          targets: [`${baseUrl}/__ui-kit`],
        })
      );
      const r6b = await runNode(CHECK_DECL, ['--root', d6b, '--today', '2026-12-18'], d6b);
      assert.equal(r6b.status, 0, `Expected Brownfield empty reference_page => exit 0, got ${r6b.status}:\n${r6b.stderr}`);

      const d6c = makeTempProject('s6c');
      tempDirs.push(d6c);
      writeFile(d6c, 'src/styles/tokens.css', tokensCss);
      writeFile(
        d6c,
        'docs/ui-design.yaml',
        makeConfig({
          mode: 'brownfield',
          refFile: 'src/pages/DoesNotExist.vue',
          refRoute: null,
          targets: [`${baseUrl}/__ui-kit`],
        })
      );
      const r6c = await runNode(CHECK_DECL, ['--root', d6c, '--today', '2026-12-18'], d6c);
      assert.equal(r6c.status, 1, `Expected Brownfield nonexistent reference_page.file => exit 1, got ${r6c.status}:\n${r6c.stderr}`);

      const d6d = makeTempProject('s6d');
      tempDirs.push(d6d);
      writeFile(d6d, 'src/styles/tokens.css', tokensCss);
      writeFile(d6d, 'src/pages/showcase.html', showcaseHtml);
      writeFile(
        d6d,
        'docs/ui-design.yaml',
        makeConfig({
          mode: 'greenfield',
          refFile: 'src/pages/showcase.html',
          refRoute: '/missing-route',
          targets: [`${baseUrl}/__ui-kit`],
        })
      );
      const r6d = await runNode(CHECK_DECL, ['--root', d6d, '--today', '2026-12-18'], d6d);
      assert.equal(r6d.status, 2, `Expected reference_page.route missing from targets => exit 2, got ${r6d.status}:\n${r6d.stderr}`);
    });

    // Spec 7: Brownfield ratchet + opacity contrast & hidden specimen + YAML same-indent sequence + --base diff
    await testCase('Spec 7: Brownfield ratchet, opacity contrast/specimen, YAML syntax & --base git diff', async () => {
      // 7a: Opacity contrast (0.2 => fail) + hidden ancestor opacity:0 (no hit-target false positive) + hidden data-ui-specimen
      const dOp = makeTempProject('s7op');
      tempDirs.push(dOp);
      writeFile(dOp, 'src/styles/tokens.css', tokensCss);
      writeFile(dOp, 'src/pages/showcase.html', showcaseHtml);
      // Use document marker + same-indent sequence + nested inline object to test YAML parser
      writeFile(
        dOp,
        'docs/ui-design.yaml',
        `---\nschema_version: 2\nmode: greenfield\nstack:\n  styling:\n  - vanilla-css\ndark_mode:\n  strategy: data-theme\ntokens_file: src/styles/tokens.css\nreference_page:\n  file: src/pages/showcase.html\n  route: /__ui-kit\ntargets:\n- ${baseUrl}/__ui-kit\n- ${baseUrl}/opacity-contrast\nviewports: { desktop: { width: 1440, height: 900 }, mobile: { width: 390, height: 844 } }\nhit_target: { mobile_min_px: 44, desktop_min_px: 24 }\nbaseline_file: .agents/ui-baseline.json\nexemptions: []\n...\n`
      );
      const rOp = await runNode(AUDIT_UI, ['--root', dOp, '--today', '2026-12-18'], dOp);
      assert.equal(rOp.status, 1, `Expected exit 1 for low opacity contrast & hidden specimen, got ${rOp.status}:\n${rOp.stderr}`);
      assert.match(rOp.stderr, /contrast/);
      assert.match(rOp.stderr, /specimen-not-rendered/);
      assert.doesNotMatch(rOp.stderr, /hit-target/, 'opacity:0 ancestor button must not trigger hit-target false positive');

      // 7b: Brownfield ratchet + --base git diff
      const dir = makeTempProject('s7');
      tempDirs.push(dir);
      writeFile(dir, 'src/styles/tokens.css', tokensCss);
      writeFile(dir, 'src/legacy.css', '.old { color: #ff0000; }\n');
      writeFile(
        dir,
        'docs/ui-design.yaml',
        makeConfig({
          mode: 'brownfield',
          refFile: null,
          refRoute: null,
          targets: [`${baseUrl}/bad`],
        })
      );
      execFileSync('git', ['init'], { cwd: dir, stdio: 'ignore' });
      execFileSync('git', ['config', 'user.name', 'spec'], { cwd: dir, stdio: 'ignore' });
      execFileSync('git', ['config', 'user.email', 'spec@example.com'], { cwd: dir, stdio: 'ignore' });
      execFileSync('git', ['add', '.'], { cwd: dir, stdio: 'ignore' });
      execFileSync('git', ['commit', '-m', 'base'], { cwd: dir, stdio: 'ignore' });

      // Clean commit touching only a compliant file => --base HEAD~1 passes despite legacy.css!
      writeFile(dir, 'src/clean.css', '.ok { color: var(--text-primary); }\n');
      execFileSync('git', ['add', 'src/clean.css'], { cwd: dir, stdio: 'ignore' });
      execFileSync('git', ['commit', '-m', 'clean'], { cwd: dir, stdio: 'ignore' });
      const rDiffPass = await runNode(CHECK_DECL, ['--root', dir, '--base', 'HEAD~1', '--today', '2026-12-18'], dir);
      assert.equal(rDiffPass.status, 0, `Expected --base HEAD~1 pass on clean commit, got ${rDiffPass.status}:\n${rDiffPass.stderr}`);

      // Missing baseline => exit 3
      const rMissing = await runNode(AUDIT_UI, ['--root', dir, '--today', '2026-12-18'], dir);
      assert.equal(rMissing.status, 3, `Expected missing baseline => exit 3, got ${rMissing.status}`);

      // Update baseline => exit 0
      const rUpdate = await runNode(AUDIT_UI, ['--root', dir, '--update-baseline', '--today', '2026-12-18'], dir);
      assert.equal(rUpdate.status, 0, `Expected --update-baseline => exit 0, got ${rUpdate.status}:\n${rUpdate.stderr}`);

      // Re-run unchanged => exit 0
      const rSame = await runNode(AUDIT_UI, ['--root', dir, '--today', '2026-12-18'], dir);
      assert.equal(rSame.status, 0, `Expected unchanged brownfield => exit 0, got ${rSame.status}:\n${rSame.stderr}`);

      // Simulate net increase => exit 1
      const basePath = path.join(dir, '.agents/ui-baseline.json');
      const baseObj = JSON.parse(fs.readFileSync(basePath, 'utf8'));
      for (const k of Object.keys(baseObj.counts)) baseObj.counts[k] = 0;
      fs.writeFileSync(basePath, JSON.stringify(baseObj, null, 2));

      const rRegress = await runNode(AUDIT_UI, ['--root', dir, '--today', '2026-12-18'], dir);
      assert.equal(rRegress.status, 1, `Expected brownfield net increase => exit 1, got ${rRegress.status}:\n${rRegress.stderr}`);
    });

    // Spec 8: Sibling fixed backdrop contrast resolution & allowed_radii_px governance
    await testCase('Spec 8: Sibling fixed backdrop contrast resolution & allowed_radii_px', async () => {
      // 8a: White text over sibling pointer-events:none fixed dark backdrop => PASS (exit 0)
      const dOk = makeTempProject('s8ok');
      tempDirs.push(dOk);
      writeFile(dOk, 'src/styles/tokens.css', tokensCss);
      writeFile(dOk, 'src/pages/showcase.html', showcaseHtml);
      writeFile(
        dOk,
        'docs/ui-design.yaml',
        makeConfig({
          mode: 'greenfield',
          targets: [`${baseUrl}/__ui-kit`, `${baseUrl}/fixed-backdrop`],
        })
      );
      const rOk = await runNode(AUDIT_UI, ['--root', dOk, '--today', '2026-12-18'], dOk);
      assert.equal(rOk.status, 0, `Expected fixed dark backdrop contrast PASS (exit 0), got ${rOk.status}:\n${rOk.stderr}`);

      // 8b: Positive control — white text on light body without backdrop => MUST still FAIL (exit 1)
      const dBad = makeTempProject('s8bad');
      tempDirs.push(dBad);
      writeFile(dBad, 'src/styles/tokens.css', tokensCss);
      writeFile(dBad, 'src/pages/showcase.html', showcaseHtml);
      writeFile(
        dBad,
        'docs/ui-design.yaml',
        makeConfig({
          mode: 'greenfield',
          targets: [`${baseUrl}/__ui-kit`, `${baseUrl}/no-backdrop-bad`],
        })
      );
      const rBad = await runNode(AUDIT_UI, ['--root', dBad, '--today', '2026-12-18'], dBad);
      assert.equal(rBad.status, 1, `Expected white-on-white without backdrop to FAIL (exit 1), got ${rBad.status}`);
      assert.match(rBad.stderr, /contrast/);

      // 8c: allowed_radii_px permits declared 2px while still flagging undeclared 3px
      const dRad = makeTempProject('s8rad');
      tempDirs.push(dRad);
      writeFile(dRad, 'src/styles/tokens.css', tokensCss);
      writeFile(dRad, 'src/pages/showcase.html', showcaseHtml);
      writeFile(dRad, 'src/comp.css', '.chip { border-radius: 2px; }\n');
      writeFile(
        dRad,
        'docs/ui-design.yaml',
        makeConfig({ mode: 'greenfield', targets: [`${baseUrl}/__ui-kit`] }) + 'allowed_radii_px: [2]\n'
      );
      const rRadOk = await runNode(CHECK_DECL, ['--root', dRad, '--today', '2026-12-18'], dRad);
      assert.equal(rRadOk.status, 0, `Expected allowed_radii_px:[2] to pass 2px, got ${rRadOk.status}:\n${rRadOk.stderr}`);

      writeFile(dRad, 'src/comp.css', '.chip { border-radius: 3px; }\n');
      const rRadFail = await runNode(CHECK_DECL, ['--root', dRad, '--today', '2026-12-18'], dRad);
      assert.equal(rRadFail.status, 1, `Expected undeclared 3px to fail even with allowed_radii_px:[2], got ${rRadFail.status}`);
      assert.match(rRadFail.stderr, /magic-radius/);
    });

    // =========================================================================
    // Spec 9: Tailwind v4 guards, color-scheme, HTML comments, :style, strict_pairing, built-in serve, auth & graduation hint
    // =========================================================================
    await testCase('Spec 9: Tailwind v4 guards, color-scheme, serve/auth hooks & graduation hints', async () => {
      // 9a: Tailwind v4 token collision + color-scheme mismatch + missing @custom-variant dark
      const dTw = makeTempProject('s9tw');
      tempDirs.push(dTw);
      writeFile(
        dTw,
        'src/styles/tokens.css',
        ':root { color-scheme: light dark; --radius-md: 8px; --hit-min: 44px; }\n.dark, [data-theme="dark"] { color-scheme: dark; }\n'
      );
      writeFile(dTw, 'src/style.css', '@import "tailwindcss";\n@import "./styles/tokens.css";\n');
      writeFile(dTw, 'src/pages/showcase.html', showcaseHtml);
      writeFile(
        dTw,
        'docs/ui-design.yaml',
        makeConfig({ mode: 'greenfield', darkStrategy: 'class', targets: [`${baseUrl}/__ui-kit`] })
      );
      const rTwBad = await runNode(CHECK_DECL, ['--root', dTw, '--today', '2026-12-18'], dTw);
      assert.equal(rTwBad.status, 1, `Expected Tailwind v4 guards to FAIL (exit 1), got ${rTwBad.status}`);
      assert.match(rTwBad.stderr, /color-scheme-mismatch/);
      assert.match(rTwBad.stderr, /tailwind-token-collision/);
      assert.match(rTwBad.stderr, /tailwind-dark-variant-missing/);

      // Fix all three => PASS (exit 0)
      writeFile(
        dTw,
        'src/styles/tokens.css',
        ':root { color-scheme: light; --ds-radius-md: 8px; --hit-min: 44px; }\n.dark, [data-theme="dark"] { color-scheme: dark; }\n'
      );
      writeFile(
        dTw,
        'src/style.css',
        '@import "tailwindcss";\n@import "./styles/tokens.css";\n@custom-variant dark (&:where(.dark, .dark *));\n'
      );
      // Also verify HTML comment stripping does not false-positive
      writeFile(dTw, 'src/App.vue', '<template><!-- <div class="transition-all" style="color:#ff0000"></div> --><div class="p-4">ok</div></template>\n');
      const rTwOk = await runNode(CHECK_DECL, ['--root', dTw, '--today', '2026-12-18'], dTw);
      assert.equal(rTwOk.status, 0, `Expected fixed Tailwind v4 project to PASS, got ${rTwOk.status}:\n${rTwOk.stderr}`);

      // 9b: Vue :style object hardcoded color + optional dark_mode.strict_pairing
      writeFile(dTw, 'src/Bad.vue', '<template><div :style="{ color: \'#ff0000\' }" class="bg-white text-slate-900">x</div></template>\n');
      writeFile(
        dTw,
        'docs/ui-design.yaml',
        makeConfig({ mode: 'greenfield', targets: [`${baseUrl}/__ui-kit`] }).replace(
          'strategy: data-theme',
          'strategy: data-theme\n  strict_pairing: true'
        )
      );
      const rStrict = await runNode(CHECK_DECL, ['--root', dTw, '--today', '2026-12-18'], dTw);
      assert.equal(rStrict.status, 1);
      assert.match(rStrict.stderr, /hardcoded-color/);
      assert.match(rStrict.stderr, /unpaired-light-utility/);

      // 9c: Built-in serve.static_dir + auth.local_storage + auth.mock_routes + brownfield graduation hint
      const dServe = makeTempProject('s9serve');
      tempDirs.push(dServe);
      writeFile(dServe, 'src/styles/tokens.css', tokensCss);
      const protectedHtml = `<!doctype html><html><head><link rel="stylesheet" href="/tokens.css"></head>
<body style="margin:0;background:var(--surface-canvas);color:var(--text-primary);padding:16px">
<main id="root"></main>
<script>
(async () => {
  const tok = localStorage.getItem('test_auth_token');
  const r = await fetch('/api/me').then(x => x.json()).catch(() => ({}));
  const root = document.getElementById('root');
  if (tok === 'valid-tok' && r.user === 'alice') {
    root.innerHTML = '<button style="min-width:44px;min-height:44px;background:var(--accent-primary);color:var(--text-on-accent);border:none;border-radius:8px;padding:8px 16px">Welcome Alice</button>';
  } else {
    root.innerHTML = '<a href="#" style="width:10px;height:10px;display:inline-block;color:#ffffff;background:#ffffff">FAIL</a>';
  }
})();
</script></body></html>`;
      writeFile(dServe, 'dist/tokens.css', tokensCss);
      writeFile(dServe, 'dist/index.html', protectedHtml);

      // Pick a free ephemeral port cleanly
      const srvPort = await new Promise((resolve, reject) => {
        const s = http.createServer();
        s.listen(0, '127.0.0.1', () => {
          const { port } = s.address();
          s.close(() => resolve(port));
        });
        s.on('error', reject);
      });

      const serveCfg = [
        'schema_version: 2',
        'mode: brownfield',
        'stack:',
        '  styling:',
        '    - vanilla-css',
        'dark_mode:',
        '  strategy: data-theme',
        'tokens_file: src/styles/tokens.css',
        'targets:',
        `  - http://127.0.0.1:${srvPort}/dashboard`,
        'viewports:',
        '  desktop: { width: 1280, height: 800 }',
        '  mobile: { width: 390, height: 844 }',
        'hit_target:',
        '  mobile_min_px: 44',
        '  desktop_min_px: 24',
        'serve:',
        '  static_dir: dist',
        '  host: 127.0.0.1',
        `  port: ${srvPort}`,
        '  spa_fallback: true',
        'auth:',
        '  local_storage:',
        '    test_auth_token: "valid-tok"',
        '  mock_routes:',
        '    - url_pattern: "**/api/me"',
        '      status: 200',
        '      content_type: "application/json"',
        '      body: \'{"user":"alice"}\'',
        'exemptions: []',
        '',
      ].join('\n');
      writeFile(dServe, 'docs/ui-design.yaml', serveCfg);

      // ui1 full scan in brownfield with 0 violations => PASS + graduation hint
      const rServeUi1 = await runNode(CHECK_DECL, ['--root', dServe, '--today', '2026-12-18'], dServe);
      assert.equal(rServeUi1.status, 0, `Expected ui1 pass, got ${rServeUi1.status}:\n${rServeUi1.stderr}`);
      assert.match(rServeUi1.stderr, /HINT:.*greenfield/);

      // ui2 with built-in serve + auth + mock_routes => PASS + baseline updated to 0 + graduation hint
      const rServeUi2 = await runNode(AUDIT_UI, ['--root', dServe, '--update-baseline', '--today', '2026-12-18'], dServe);
      assert.equal(rServeUi2.status, 0, `Expected ui2 built-in serve+auth pass, got ${rServeUi2.status}:\n${rServeUi2.stderr}`);
      assert.match(rServeUi2.stderr, /total_violations=0/);
      assert.match(rServeUi2.stderr, /HINT:.*greenfield/);

      // 9d: Security — non-loopback serve.host must be rejected (exit 2)
      writeFile(dServe, 'docs/ui-design.yaml', serveCfg.replace('host: 127.0.0.1', 'host: 0.0.0.0'));
      const rHostBad = await runNode(CHECK_DECL, ['--root', dServe, '--today', '2026-12-18'], dServe);
      assert.equal(rHostBad.status, 2, `Expected non-loopback serve.host to exit 2, got ${rHostBad.status}`);

      // 9e: Nested @layer theme { @media (...) { :root { --radius-md: 10px; } } } must NOT false-positive
      const dNested = makeTempProject('s9nested');
      tempDirs.push(dNested);
      writeFile(
        dNested,
        'src/styles/tokens.css',
        '@layer theme {\n  @media (min-width: 640px) {\n    :root { --radius-md: 10px; }\n  }\n}\n:root { color-scheme: light; --hit-min: 44px; }\n.dark, [data-theme="dark"] { color-scheme: dark; }\n'
      );
      writeFile(dNested, 'src/pages/showcase.html', showcaseHtml);
      writeFile(dNested, 'docs/ui-design.yaml', makeConfig({ mode: 'greenfield', targets: [`${baseUrl}/__ui-kit`] }));
      const rNested = await runNode(CHECK_DECL, ['--root', dNested, '--today', '2026-12-18'], dNested);
      assert.equal(rNested.status, 0, `Expected nested @layer theme @media to PASS, got ${rNested.status}:\n${rNested.stderr}`);

      // 9f: Multi-selector :root, :host { color-scheme: light dark; } MUST fail color-scheme-mismatch
      writeFile(
        dNested,
        'src/styles/tokens.css',
        ':root, :host { color-scheme: light dark; --hit-min: 44px; }\n.dark, [data-theme="dark"] { color-scheme: dark; }\n'
      );
      const rMultiRoot = await runNode(CHECK_DECL, ['--root', dNested, '--today', '2026-12-18'], dNested);
      assert.equal(rMultiRoot.status, 1, `Expected :root, :host color-scheme: light dark to FAIL, got ${rMultiRoot.status}`);
      assert.match(rMultiRoot.stderr, /color-scheme-mismatch/);

      // 9g: strict_pairing catches partially paired line (bg-white + dark:border-slate-700 lacks dark:bg-*)
      writeFile(
        dNested,
        'src/styles/tokens.css',
        ':root { color-scheme: light; --hit-min: 44px; }\n.dark, [data-theme="dark"] { color-scheme: dark; }\n'
      );
      writeFile(dNested, 'src/Partial.vue', '<template><div class="bg-white text-slate-900 dark:border-slate-700">x</div></template>\n');
      writeFile(
        dNested,
        'docs/ui-design.yaml',
        makeConfig({ mode: 'greenfield', targets: [`${baseUrl}/__ui-kit`] }).replace('strategy: data-theme', 'strategy: data-theme\n  strict_pairing: true')
      );
      const rPartial = await runNode(CHECK_DECL, ['--root', dNested, '--today', '2026-12-18'], dNested);
      assert.equal(rPartial.status, 1, `Expected partially paired line to FAIL, got ${rPartial.status}`);
      assert.match(rPartial.stderr, /unpaired-light-utility/);

      // 9h: Relative target '/dashboard' resolved via serve.static_dir + missing auth.storage_state fails fast (exit 3)
      const relCfg = serveCfg.replace(`http://127.0.0.1:${srvPort}/dashboard`, '/dashboard');
      writeFile(dServe, 'docs/ui-design.yaml', relCfg);
      const rRelOk = await runNode(AUDIT_UI, ['--root', dServe, '--today', '2026-12-18'], dServe);
      assert.equal(rRelOk.status, 0, `Expected relative target with serve.static_dir to PASS, got ${rRelOk.status}:\n${rRelOk.stderr}`);

      const missingStateCfg = relCfg.replace('auth:\n', 'auth:\n  storage_state: nonexistent-auth.json\n');
      writeFile(dServe, 'docs/ui-design.yaml', missingStateCfg);
      const rMissingState = await runNode(AUDIT_UI, ['--root', dServe, '--today', '2026-12-18'], dServe);
      assert.equal(rMissingState.status, 3, `Expected missing storage_state to exit 3, got ${rMissingState.status}`);
      assert.match(rMissingState.stderr, /auth\.storage_state file not found/);
    });

    await testCase('Spec 10: forbid_palette_utilities enforces semantic @theme tokens (boolean, list, validation)', async () => {
      const dPal = makeTempProject('s10pal');
      tempDirs.push(dPal);
      writeFile(
        dPal,
        'src/styles/tokens.css',
        ':root { color-scheme: light; --raw-orange-600: #ea580c; --accent-primary: var(--raw-orange-600); --hit-min: 44px; }\n.dark, [data-theme="dark"] { color-scheme: dark; }\n'
      );
      writeFile(dPal, 'src/pages/showcase.html', showcaseHtml);
      writeFile(
        dPal,
        'src/App.vue',
        '<template>\n  <!-- bg-orange-500 in comment is ignored -->\n  <button class="bg-brand text-fg hover:bg-orange-500 focus:border-blue-600/80 bg-slate-100">Go</button>\n</template>\n<style>\n:root { --local-orange-500: var(--accent-primary); }\n</style>\n'
      );

      // 10a: Default (unset) allows named Tailwind palette utilities
      writeFile(dPal, 'docs/ui-design.yaml', makeConfig({ mode: 'greenfield', targets: [`${baseUrl}/__ui-kit`] }));
      const rDefault = await runNode(CHECK_DECL, ['--root', dPal, '--today', '2026-12-18'], dPal);
      assert.equal(rDefault.status, 0, `Expected default forbid_palette_utilities to PASS, got ${rDefault.status}:\n${rDefault.stderr}`);

      // 10b: forbid_palette_utilities: true flags chromatic palettes (orange/blue) but allows bg-brand, bg-slate-100, comments, and CSS custom props
      writeFile(
        dPal,
        'docs/ui-design.yaml',
        makeConfig({ mode: 'greenfield', targets: [`${baseUrl}/__ui-kit`] }) + 'forbid_palette_utilities: true\n'
      );
      const rAll = await runNode(CHECK_DECL, ['--root', dPal, '--today', '2026-12-18', '--json'], dPal);
      assert.equal(rAll.status, 1, `Expected forbid_palette_utilities: true to FAIL, got ${rAll.status}`);
      const rAllJson = JSON.parse(rAll.stdout);
      assert.equal(rAllJson.violations.filter((v) => v.rule === 'forbidden-palette-utility').length, 1);

      // 10c: forbid_palette_utilities: [emerald] allows orange/blue, while [orange] flags orange
      writeFile(
        dPal,
        'docs/ui-design.yaml',
        makeConfig({ mode: 'greenfield', targets: [`${baseUrl}/__ui-kit`] }) + 'forbid_palette_utilities: [emerald]\n'
      );
      const rEmerald = await runNode(CHECK_DECL, ['--root', dPal, '--today', '2026-12-18'], dPal);
      assert.equal(rEmerald.status, 0, `Expected [emerald] to allow orange/blue, got ${rEmerald.status}:\n${rEmerald.stderr}`);

      writeFile(
        dPal,
        'docs/ui-design.yaml',
        makeConfig({ mode: 'greenfield', targets: [`${baseUrl}/__ui-kit`] }) + 'forbid_palette_utilities: [orange]\n'
      );
      const rOrange = await runNode(CHECK_DECL, ['--root', dPal, '--today', '2026-12-18'], dPal);
      assert.equal(rOrange.status, 1, `Expected [orange] to flag hover:bg-orange-500, got ${rOrange.status}`);
      assert.match(rOrange.stderr, /forbidden-palette-utility/);

      // 10d: Unknown palette name exits 2 (config error)
      writeFile(
        dPal,
        'docs/ui-design.yaml',
        makeConfig({ mode: 'greenfield', targets: [`${baseUrl}/__ui-kit`] }) + 'forbid_palette_utilities: [notacolor]\n'
      );
      const rBad = await runNode(CHECK_DECL, ['--root', dPal, '--today', '2026-12-18'], dPal);
      assert.equal(rBad.status, 2, `Expected unknown palette name to exit 2, got ${rBad.status}`);
    });
  } finally {
    server.close();
    for (const d of tempDirs) {
      fs.rmSync(d, { recursive: true, force: true });
    }
  }

  console.log(`\nSpecs Summary: ${passed}/${results.length} passed`);
  if (passed !== results.length) {
    process.exit(1);
  }
}

runSpecs().catch((err) => {
  console.error(err);
  process.exit(1);
});
