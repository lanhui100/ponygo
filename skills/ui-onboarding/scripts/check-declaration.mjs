#!/usr/bin/env node
/**
 * PonyGo UI Dimension — ui1 Static Declaration & Multi-Stack Scanner
 * Zero external dependencies (Node.js built-ins only).
 *
 * Exit codes (strict priority 2 > 1 > 0):
 *   0 = pass
 *   1 = static rule violation / token drift / invalid reference_page / ADR or TTL violation
 *   2 = tool, schema, config, or exemption anti-abuse error
 */
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import {
  PLACEHOLDER_RE,
  loadContract,
  TAILWIND_CHROMATIC_PALETTES,
  resolveInsideRoot,
  findConfigPath,
  loadConfigFile,
  parseIsoDate,
  validateSchemaAndCommon,
  validateExemptionsGovernance,
  aggregateExitCode,
} from './lib-config.mjs';

const SAFE_GIT_REV_RE = /^(?!-)[A-Za-z0-9._/@^{}~-]+$/;

function parseArgs(argv) {
  const opts = {
    root: process.cwd(),
    config: null,
    base: null,
    json: false,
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
    } else if (a === '--base') {
      if (i + 1 >= argv.length) return { error: '--base requires a git revision' };
      opts.base = argv[++i];
    } else if (a.startsWith('--base=')) {
      opts.base = a.slice('--base='.length);
    } else if (a === '--today') {
      if (i + 1 >= argv.length) return { error: '--today requires YYYY-MM-DD' };
      opts.today = argv[++i];
    } else if (a === '--json') {
      opts.json = true;
    } else if (a === '-h' || a === '--help') {
      console.error(
        'Usage: node check-declaration.mjs [--root <dir>] [--config <path>] [--base <rev>] [--json]'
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

function checkReferencePage(cfg, rootDir, violations) {
  const ref = cfg.reference_page;
  const fileVal = ref && typeof ref.file === 'string' ? ref.file.trim() : '';

  if (cfg.mode === 'greenfield') {
    if (!fileVal) {
      violations.push({
        rule: 'reference-page-required',
        message: 'Greenfield mode requires reference_page.file to be declared.',
      });
      return;
    }
    if (PLACEHOLDER_RE.test(fileVal)) {
      violations.push({
        rule: 'reference-page-placeholder',
        message: `reference_page.file contains unresolved placeholder: ${fileVal}`,
      });
      return;
    }
    const abs = resolveInsideRoot(rootDir, fileVal);
    if (!abs || !fs.existsSync(abs) || !fs.statSync(abs).isFile()) {
      violations.push({
        rule: 'reference-page-missing',
        message: `reference_page.file does not exist inside repo: ${fileVal}`,
      });
    }
  } else if (cfg.mode === 'brownfield') {
    if (fileVal) {
      if (PLACEHOLDER_RE.test(fileVal)) {
        violations.push({
          rule: 'reference-page-placeholder',
          message: `reference_page.file contains unresolved placeholder: ${fileVal}`,
        });
        return;
      }
      const abs = resolveInsideRoot(rootDir, fileVal);
      if (!abs || !fs.existsSync(abs) || !fs.statSync(abs).isFile()) {
        violations.push({
          rule: 'reference-page-missing',
          message: `Brownfield reference_page.file points to nonexistent file: ${fileVal}`,
        });
      }
    }
  }
}

function stripAtRuleBlocks(css, headerRe) {
  let out = '';
  let i = 0;
  while (i < css.length) {
    headerRe.lastIndex = i;
    const m = headerRe.exec(css);
    if (!m) {
      out += css.slice(i);
      break;
    }
    out += css.slice(i, m.index);
    const openBrace = css.indexOf('{', m.index);
    if (openBrace === -1) {
      out += css.slice(m.index);
      break;
    }
    let depth = 0;
    let j = openBrace;
    for (; j < css.length; j++) {
      if (css[j] === '{') depth++;
      else if (css[j] === '}') {
        depth--;
        if (depth === 0) {
          j++;
          break;
        }
      }
    }
    i = j;
  }
  return out;
}

function stripHtmlCommentsLinear(src) {
  let out = '';
  let i = 0;
  while (i < src.length) {
    const start = src.indexOf('<!--', i);
    if (start === -1) {
      out += src.slice(i);
      break;
    }
    const end = src.indexOf('-->', start + 4);
    if (end === -1) {
      out += src.slice(i);
      break;
    }
    out += src.slice(i, start);
    out += src.slice(start, end + 3).replace(/[^\n]/g, ' ');
    i = end + 3;
  }
  return out;
}

function extractRootRuleBodies(css) {
  const bodies = [];
  const ruleRe = /([^{}]+)\{([^{}]*)\}/g;
  let m;
  while ((m = ruleRe.exec(css)) !== null) {
    const selectorList = m[1].split(',');
    if (selectorList.some((sel) => /(?:^|\s):root(?![a-zA-Z0-9_-])/.test(sel.trim()))) {
      bodies.push(m[2]);
    }
  }
  return bodies;
}

function checkTokensDrift(cfg, rootDir, configErrors, violations) {
  const tokensAbs = resolveInsideRoot(rootDir, cfg.tokens_file);
  if (!tokensAbs || !fs.existsSync(tokensAbs) || !fs.statSync(tokensAbs).isFile()) {
    configErrors.push(`tokens_file not found: ${cfg.tokens_file}`);
    return null;
  }

  const css = fs.readFileSync(tokensAbs, 'utf8');
  const cleanCss = css.replace(/\/\*[\s\S]*?\*\//g, '');

  // 1) Check --hit-min matches hit_target.mobile_min_px
  const hitMatch = /--hit-min\s*:\s*([0-9]+(?:\.[0-9]+)?)px\b/.exec(cleanCss);
  if (!hitMatch) {
    violations.push({
      rule: 'token-drift',
      file: cfg.tokens_file,
      message: 'tokens.css is missing --hit-min: <N>px declaration.',
    });
  } else {
    const tokenPx = Number(hitMatch[1]);
    if (tokenPx !== cfg.hit_target.mobile_min_px) {
      violations.push({
        rule: 'token-drift',
        file: cfg.tokens_file,
        message: `tokens.css --hit-min (${tokenPx}px) drifted from hit_target.mobile_min_px (${cfg.hit_target.mobile_min_px}px).`,
      });
    }
  }

  // 2) Check dark_mode.strategy selector exists in tokens.css
  const strategy = cfg.dark_mode.strategy;
  if (strategy === 'media') {
    if (!/@media\s*\(\s*prefers-color-scheme\s*:\s*dark\s*\)/.test(cleanCss)) {
      violations.push({
        rule: 'dark-strategy-mismatch',
        file: cfg.tokens_file,
        message: 'dark_mode.strategy is "media" but tokens.css has no @media (prefers-color-scheme: dark) block.',
      });
    }
  } else if (strategy === 'class') {
    if (!/(^|[\s,{]|html|:root)\.dark(?![a-zA-Z0-9_-])/.test(cleanCss)) {
      violations.push({
        rule: 'dark-strategy-mismatch',
        file: cfg.tokens_file,
        message: 'dark_mode.strategy is "class" but tokens.css has no .dark selector.',
      });
    }
  } else if (strategy === 'data-theme') {
    if (!/\[data-theme\s*=\s*["']?dark["']?\]/.test(cleanCss)) {
      violations.push({
        rule: 'dark-strategy-mismatch',
        file: cfg.tokens_file,
        message: 'dark_mode.strategy is "data-theme" but tokens.css has no [data-theme="dark"] selector.',
      });
    }
  }

  // 3) Check color-scheme consistency when dark_mode.strategy is explicit (class / data-theme)
  if (strategy === 'class' || strategy === 'data-theme') {
    const withoutDarkMedia = stripAtRuleBlocks(cleanCss, /@media\s*\([^)]*prefers-color-scheme\s*:\s*dark[^)]*\)\s*\{/g);
    for (const body of extractRootRuleBodies(withoutDarkMedia)) {
      if (/\bcolor-scheme\s*:\s*(?:light\s+dark|dark\s+light)\b/i.test(body)) {
        violations.push({
          rule: 'color-scheme-mismatch',
          file: cfg.tokens_file,
          message: `dark_mode.strategy is "${strategy}" but :root declares "color-scheme: light dark" (use "color-scheme: light" in :root and "color-scheme: dark" inside .dark / [data-theme="dark"]).`,
        });
        break;
      }
    }
  }

  // 4) Check Tailwind CSS v4 @layer theme reserved token collisions in unlayered :root
  const hasTailwind = Array.isArray(cfg.stack?.styling) &&
    cfg.stack.styling.some((s) => String(s).toLowerCase().includes('tailwind'));
  if (hasTailwind) {
    // Strip arbitrary-depth @layer ... { ... } and @theme { ... } blocks so intentional theme overrides aren't flagged
    const unlayeredCss = stripAtRuleBlocks(cleanCss, /@(?:layer|theme)\b[^{;]*\{/g);
    const twReservedRe = /(--(?:radius-(?:xs|sm|md|lg|xl|2xl|3xl|4xl)|text-(?:xs|sm|base|lg|xl|2xl|3xl|4xl|5xl|6xl|7xl|8xl|9xl)|leading-(?:none|tight|snug|normal|relaxed|loose)|space-[0-9]+|spacing))\s*:/g;
    const collided = new Set();
    for (const body of extractRootRuleBodies(unlayeredCss)) {
      let tm;
      while ((tm = twReservedRe.exec(body)) !== null) {
        collided.add(tm[1]);
      }
    }
    if (collided.size > 0) {
      violations.push({
        rule: 'tailwind-token-collision',
        file: cfg.tokens_file,
        message: `Unlayered :root tokens collide with Tailwind CSS v4 @layer theme variables (${Array.from(collided).slice(0, 6).join(', ')}). Prefix custom scale tokens (e.g. --ds-*) to prevent shadowing Tailwind utilities.`,
      });
    }
  }

  return tokensAbs;
}

const SKIP_DIRS = new Set([
  '.git',
  'node_modules',
  'dist',
  'build',
  '.next',
  '.nuxt',
  '.scratch',
  '.agents',
  '.meta',
  'coverage',
  '.cache',
]);

function getScanExtensions(stylingList) {
  const exts = new Set(['.css']);
  const lower = stylingList.map((s) => s.toLowerCase());
  for (const s of lower) {
    if (s.includes('scss') || s.includes('sass')) {
      exts.add('.scss');
      exts.add('.sass');
    }
    if (s.includes('less')) exts.add('.less');
    if (s.includes('tailwind') || s.includes('uno') || s.includes('css-modules') || s.includes('vanilla')) {
      exts.add('.html');
      exts.add('.vue');
      exts.add('.jsx');
      exts.add('.tsx');
      exts.add('.svelte');
    }
    if (s.includes('styled') || s.includes('emotion')) {
      exts.add('.js');
      exts.add('.ts');
      exts.add('.jsx');
      exts.add('.tsx');
    }
  }
  return exts;
}

function collectFiles(rootDir, baseRev, exts, tokensAbs, configErrors) {
  const files = [];
  const resolvedRoot = path.resolve(rootDir);

  if (baseRev !== null) {
    if (!baseRev || !SAFE_GIT_REV_RE.test(baseRev)) {
      configErrors.push(`Invalid or unsafe --base revision "${baseRev}" (flag injection rejected).`);
      return [];
    }
    let sha = '';
    let gitTop = resolvedRoot;
    try {
      sha = execFileSync('git', ['rev-parse', '--verify', '--end-of-options', `${baseRev}^{commit}`], {
        cwd: resolvedRoot,
        encoding: 'utf8',
        stdio: ['ignore', 'pipe', 'pipe'],
      }).trim();
      gitTop = execFileSync('git', ['rev-parse', '--show-toplevel'], {
        cwd: resolvedRoot,
        encoding: 'utf8',
        stdio: ['ignore', 'pipe', 'pipe'],
      }).trim();
    } catch (err) {
      configErrors.push(`git rev-parse failed for --base "${baseRev}": ${(err.stderr || err.message || '').trim()}`);
      return [];
    }

    let out = '';
    try {
      out = execFileSync(
        'git',
        ['diff', '--name-only', '--diff-filter=ACMR', '--end-of-options', `${sha}...HEAD`, '--'],
        {
          cwd: gitTop,
          encoding: 'utf8',
          stdio: ['ignore', 'pipe', 'pipe'],
        }
      );
    } catch (err) {
      configErrors.push(`git diff failed for --base "${baseRev}": ${(err.stderr || err.message || '').trim()}`);
      return [];
    }

    for (const relFromGit of out.split(/\r?\n/)) {
      const trimmed = relFromGit.trim();
      if (!trimmed) continue;
      const abs = path.resolve(gitTop, trimmed);
      const relToRoot = path.relative(resolvedRoot, abs);
      if (relToRoot === '..' || relToRoot.startsWith('..' + path.sep) || path.isAbsolute(relToRoot)) {
        continue;
      }
      if (tokensAbs && abs === tokensAbs) continue;
      if (!fs.existsSync(abs) || !fs.statSync(abs).isFile()) continue;
      const parts = relToRoot.split(/[\\/]/);
      if (parts.some((p) => SKIP_DIRS.has(p))) continue;
      if (/\.(spec|test)\.[^.]+$/i.test(path.basename(abs))) continue;
      if (exts.has(path.extname(abs).toLowerCase())) {
        files.push({ abs, rel: relToRoot.replace(/\\/g, '/') });
      }
    }
    return files;
  }

  function walk(dir) {
    let entries;
    try {
      entries = fs.readdirSync(dir, { withFileTypes: true });
    } catch {
      return;
    }
    for (const ent of entries) {
      if (ent.isDirectory()) {
        if (SKIP_DIRS.has(ent.name)) continue;
        walk(path.join(dir, ent.name));
      } else if (ent.isFile()) {
        const abs = path.join(dir, ent.name);
        if (tokensAbs && abs === tokensAbs) continue;
        if (/\.(spec|test)\.[^.]+$/i.test(ent.name)) continue;
        if (exts.has(path.extname(ent.name).toLowerCase())) {
          files.push({ abs, rel: path.relative(resolvedRoot, abs).replace(/\\/g, '/') });
        }
      }
    }
  }
  walk(resolvedRoot);
  return files;
}

function checkTailwindV4DarkVariant(cfg, files, tokensAbs, violations) {
  const strategy = cfg.dark_mode?.strategy;
  if (strategy !== 'class' && strategy !== 'data-theme') return;
  const hasTailwind = Array.isArray(cfg.stack?.styling) &&
    cfg.stack.styling.some((s) => String(s).toLowerCase().includes('tailwind'));
  if (!hasTailwind) return;

  const cssPaths = files.filter((f) => f.abs.toLowerCase().endsWith('.css')).map((f) => f.abs);
  if (tokensAbs && !cssPaths.includes(tokensAbs)) cssPaths.push(tokensAbs);

  let twV4ImportFile = null;
  let hasCustomVariantDark = false;
  for (const abs of cssPaths) {
    let raw;
    try {
      raw = fs.readFileSync(abs, 'utf8');
    } catch {
      continue;
    }
    const clean = raw.replace(/\/\*[\s\S]*?\*\//g, '');
    if (/@import\s+["']tailwindcss["']/.test(clean)) {
      twV4ImportFile = abs;
    }
    if (/@custom-variant\s+dark\b/.test(clean)) {
      hasCustomVariantDark = true;
    }
  }

  if (twV4ImportFile && !hasCustomVariantDark) {
    violations.push({
      rule: 'tailwind-dark-variant-missing',
      file: cfg.tokens_file,
      message: `Tailwind CSS v4 (@import "tailwindcss") detected with dark_mode.strategy="${strategy}" but no "@custom-variant dark" directive found. Add "@custom-variant dark (&:where(.dark, .dark *));" (or [data-theme="dark"]) so dark: utilities respond to theme toggling.`,
    });
  }
}

function scanSourceFiles(files, stylingList, violations, allowedRadiiPx = [], strictDarkPairing = false, forbidPaletteUtilities = false) {
  const allowedRadiiSet = new Set(Array.isArray(allowedRadiiPx) ? allowedRadiiPx : []);
  const lowerStack = stylingList.map((s) => s.toLowerCase());
  const hasTailwind = lowerStack.some((s) => s.includes('tailwind'));
  const hasCssInJs = lowerStack.some((s) => s.includes('styled') || s.includes('emotion'));

  const RAW_HEX_CSS_RE = /(?:^|[\s:;,(])#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})(?=$|[\s;,)!])/;
  const RAW_HEX_QUOTED_RE = /['"]#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})['"]/;
  const RAW_FUNC_COLOR_RE = /\b(?:rgba?|hsla?)\s*\(/i;
  const TW_RAW_COLOR_RE = /\b(?:bg|text|border|ring|fill|stroke|from|to|via)-\[(?:#[0-9a-fA-F]{3,8}|rgba?\([^)]+\)|hsla?\([^)]+\))\]/i;
  const MAGIC_RADIUS_CSS_RE = /\bborder(?:-(?:top|bottom)-(?:left|right))?-radius\s*:\s*([0-9]+(?:\.[0-9]+)?)px\b/i;
  const TW_MAGIC_RADIUS_RE = /\brounded(?:-[a-z]+)?-\[([0-9]+(?:\.[0-9]+)?)px\]/i;
  const TRANSITION_ALL_CSS_RE = /\btransition(?:-property)?\s*:\s*[^;]*\ball\b/i;
  const TW_TRANSITION_ALL_RE = /\btransition-all\b/;

  let forbiddenPaletteRe = null;
  if (hasTailwind && forbidPaletteUtilities) {
    const families = forbidPaletteUtilities === true
      ? TAILWIND_CHROMATIC_PALETTES
      : (Array.isArray(forbidPaletteUtilities) ? forbidPaletteUtilities.map((f) => String(f).toLowerCase()) : []);
    if (families.length > 0) {
      const famPat = families.join('|');
      forbiddenPaletteRe = new RegExp(
        `(?:^|[\\s"'\`:!])((?:bg|text|border|ring|outline|fill|stroke|from|via|to|decoration|divide|caret|accent|placeholder|shadow)-(?:${famPat})-(?:50|100|200|300|400|500|600|700|800|900|950)(?:\\/\\d{1,3})?)(?=$|[\\s"'\`!,:;)\\]}])`
      );
    }
  }

  for (const { abs, rel } of files) {
    const raw = fs.readFileSync(abs, 'utf8');
    const ext = path.extname(abs).toLowerCase();
    const isStyleFile = ['.css', '.scss', '.sass', '.less'].includes(ext);
    const isMarkupOrComponent = ['.html', '.vue', '.svelte'].includes(ext);
    let withoutBlockComments = raw.replace(/\/\*[\s\S]*?\*\//g, (m) => m.replace(/[^\n]/g, ' '));
    if (isMarkupOrComponent) {
      withoutBlockComments = stripHtmlCommentsLinear(withoutBlockComments);
    }
    const lines = withoutBlockComments.split(/\r?\n/);
    const isJsOrTs = ['.js', '.ts', '.jsx', '.tsx'].includes(ext);

    let inStyleTag = false;
    let inMaskDecl = false;

    for (let i = 0; i < lines.length; i++) {
      const lineNo = i + 1;
      const line = lines[i].replace(/(^|[^:])\/\/.*$/, '$1');

      if (isMarkupOrComponent) {
        if (/<style\b[^>]*>/i.test(line)) inStyleTag = true;
      }

      const trimmed = line.trim();
      if (trimmed) {
        const sanitizedForHex = line
          .replace(/url\(\s*['"]?#[^)'"]+['"]?\s*\)/gi, '')
          .replace(/\b(?:href|xlink:href)\s*=\s*['"]#[^'"]*['"]/gi, '');

        const isCustomPropDecl = /^\s*--[a-z0-9-]+\s*:/i.test(line);
        const isInlineStyleAttr = /(?:^|[\s:])style\s*=/.test(line);
        const isCssPropLine = /^\s*[a-z-]+\s*:\s*/i.test(line);

        // 1) Hardcoded color check
        if (hasTailwind && TW_RAW_COLOR_RE.test(sanitizedForHex)) {
          violations.push({
            rule: 'hardcoded-color',
            file: rel,
            line: lineNo,
            message: `Hardcoded Tailwind arbitrary color found at ${rel}:${lineNo}`,
          });
        } else if (!isCustomPropDecl && (isStyleFile || inStyleTag)) {
          if (/^\s*(?:-webkit-)?mask(?:-image)?\s*:/i.test(line)) {
            inMaskDecl = true;
          }
          if (!inMaskDecl && (RAW_HEX_CSS_RE.test(sanitizedForHex) || RAW_FUNC_COLOR_RE.test(sanitizedForHex))) {
            violations.push({
              rule: 'hardcoded-color',
              file: rel,
              line: lineNo,
              message: `Hardcoded raw color literal found at ${rel}:${lineNo}`,
            });
          }
        } else if (!isCustomPropDecl && isInlineStyleAttr) {
          if (
            RAW_HEX_CSS_RE.test(sanitizedForHex) ||
            RAW_HEX_QUOTED_RE.test(sanitizedForHex) ||
            RAW_FUNC_COLOR_RE.test(sanitizedForHex)
          ) {
            violations.push({
              rule: 'hardcoded-color',
              file: rel,
              line: lineNo,
              message: `Hardcoded inline style color literal found at ${rel}:${lineNo}`,
            });
          }
        } else if (!isCustomPropDecl && hasCssInJs && isJsOrTs && isCssPropLine) {
          if (
            RAW_HEX_CSS_RE.test(sanitizedForHex) ||
            RAW_HEX_QUOTED_RE.test(sanitizedForHex) ||
            RAW_FUNC_COLOR_RE.test(sanitizedForHex)
          ) {
            violations.push({
              rule: 'hardcoded-color',
              file: rel,
              line: lineNo,
              message: `Hardcoded CSS-in-JS color literal found at ${rel}:${lineNo}`,
            });
          }
        }

        // 2) Magic border-radius check (non-zero px not divisible by 4, excluding 9999px pill)
        const radMatch = MAGIC_RADIUS_CSS_RE.exec(line);
        if (radMatch) {
          const px = Number(radMatch[1]);
          if (px > 0 && px !== 9999 && px % 4 !== 0 && !allowedRadiiSet.has(px)) {
            violations.push({
              rule: 'magic-radius',
              file: rel,
              line: lineNo,
              message: `Magic border-radius (${px}px, off 4px grid) found at ${rel}:${lineNo}`,
            });
          }
        }
        if (hasTailwind) {
          const twRad = TW_MAGIC_RADIUS_RE.exec(line);
          if (twRad) {
            const px = Number(twRad[1]);
            if (px > 0 && px !== 9999 && px % 4 !== 0 && !allowedRadiiSet.has(px)) {
              violations.push({
                rule: 'magic-radius',
                file: rel,
                line: lineNo,
                message: `Magic Tailwind rounded-[${px}px] (off 4px grid) found at ${rel}:${lineNo}`,
              });
            }
          }
        }

        // 3) transition: all check
        if (TRANSITION_ALL_CSS_RE.test(line) || (hasTailwind && TW_TRANSITION_ALL_RE.test(line))) {
          violations.push({
            rule: 'transition-all',
            file: rel,
            line: lineNo,
            message: `Prohibited "transition: all" / "transition-all" found at ${rel}:${lineNo}`,
          });
        }

        // 4) Optional strict dark-mode pairing check (per property category: bg / text / border)
        if (hasTailwind && strictDarkPairing && /\bclass(?:Name)?\s*=/.test(line)) {
          const missingCats = [];
          if (/\b(?:bg-white|bg-(?:slate|gray|zinc|neutral|stone)-(?:50|100))\b/.test(line) && !/\bdark:bg-/.test(line)) {
            missingCats.push('bg');
          }
          if (/\btext-(?:slate|gray|zinc|neutral|stone)-(?:800|900|950)\b/.test(line) && !/\bdark:text-/.test(line)) {
            missingCats.push('text');
          }
          if (/\bborder-(?:slate|gray|zinc|neutral|stone)-(?:100|200)\b/.test(line) && !/\bdark:border-/.test(line)) {
            missingCats.push('border');
          }
          if (missingCats.length > 0) {
            violations.push({
              rule: 'unpaired-light-utility',
              file: rel,
              line: lineNo,
              message: `Light-only Tailwind utility (${missingCats.join(', ')}) without matching dark:${missingCats[0]}-* counterpart at ${rel}:${lineNo} (use semantic CSS variable or add dark: variant).`,
            });
          }
        }

        // 5) Optional forbidden named Tailwind palette utility check (enforces semantic @theme tokens)
        if (forbiddenPaletteRe && !isCustomPropDecl) {
          const palMatch = forbiddenPaletteRe.exec(line);
          if (palMatch) {
            violations.push({
              rule: 'forbidden-palette-utility',
              file: rel,
              line: lineNo,
              message: `Named Tailwind palette utility "${palMatch[1]}" is forbidden at ${rel}:${lineNo}; map semantic tokens from tokens.css via "@theme inline" (e.g. bg-brand, text-brand, border-brand).`,
            });
          }
        }
      }

      if (inMaskDecl && /[;}]/.test(line)) {
        inMaskDecl = false;
      }
      if (isMarkupOrComponent && /<\/style\s*>/i.test(line)) {
        inStyleTag = false;
        inMaskDecl = false;
      }
    }
  }
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (opts.error) {
    console.error(`[ui1] ERROR: ${opts.error}`);
    process.exit(2);
  }

  const todayUtc = getTodayUtc(opts.today);
  if (!todayUtc) {
    console.error(`[ui1] ERROR: invalid --today date: ${opts.today}`);
    process.exit(2);
  }

  const contract = loadContract();
  const configPath = findConfigPath(opts.root, opts.config);
  if (!configPath) {
    const msg = opts.config
      ? `Config file not found: ${opts.config}`
      : 'No docs/ui-design.yaml|yml|json found in repository.';
    if (opts.json) {
      console.log(JSON.stringify({ level: 'ui1', exit_code: 2, config_errors: [msg], violations: [] }));
    }
    console.error(`[ui1] ERROR: ${msg}`);
    process.exit(2);
  }

  let cfg;
  try {
    cfg = loadConfigFile(configPath);
  } catch (err) {
    const msg = `Failed to parse config ${configPath}: ${err.message}`;
    if (opts.json) {
      console.log(JSON.stringify({ level: 'ui1', exit_code: 2, config_errors: [msg], violations: [] }));
    }
    console.error(`[ui1] ERROR: ${msg}`);
    process.exit(2);
  }

  const { configErrors, violations } = validateSchemaAndCommon(cfg, opts.root, contract);
  let tokensAbs = null;

  if (configErrors.length === 0) {
    checkReferencePage(cfg, opts.root, violations);
    tokensAbs = checkTokensDrift(cfg, opts.root, configErrors, violations);

    const exGov = validateExemptionsGovernance(cfg, opts.root, todayUtc, contract);
    configErrors.push(...exGov.configErrors);
    violations.push(...exGov.violations);

    const exts = getScanExtensions(cfg.stack.styling);
    const files = collectFiles(opts.root, opts.base, exts, tokensAbs, configErrors);
    // Only check Tailwind v4 @custom-variant dark on full scans (when CSS entry file is in scope)
    if (opts.base === null) {
      checkTailwindV4DarkVariant(cfg, files, tokensAbs, violations);
    }
    scanSourceFiles(files, cfg.stack.styling, violations, cfg.allowed_radii_px, Boolean(cfg.dark_mode?.strict_pairing), cfg.forbid_palette_utilities);
  }

  const codes = [];
  if (configErrors.length > 0) codes.push(2);
  if (violations.length > 0) codes.push(1);
  const exitCode = aggregateExitCode(codes);

  const report = {
    level: 'ui1',
    mode: cfg?.mode ?? null,
    config: path.relative(opts.root, configPath).replace(/\\/g, '/'),
    base: opts.base,
    exit_code: exitCode,
    config_errors: configErrors,
    violations,
  };

  if (opts.json) {
    console.log(JSON.stringify(report));
  }

  for (const err of configErrors) {
    console.error(`[ui1] CONFIG_ERROR: ${err}`);
  }
  for (const v of violations) {
    console.error(`[ui1] VIOLATION [${v.rule}]: ${v.message}`);
  }
  if (exitCode === 0) {
    console.error(`[ui1] PASS (${report.config}, mode=${report.mode}, 0 violations)`);
    if (report.mode === 'brownfield' && opts.base === null) {
      console.error('[ui1] HINT: Full-repo static scan reached 0 violations. Once ui2 baseline is also 0, graduate to "mode: greenfield" in docs/ui-design.yaml.');
    }
  }

  process.exit(exitCode);
}

main();
