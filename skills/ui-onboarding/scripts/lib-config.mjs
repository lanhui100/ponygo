import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const CONTRACT_PATH = path.resolve(__dirname, '../references/contract.json');

export const PLACEHOLDER_RE = /(<\s*[a-zA-Z0-9_.-]+\s*>|\bTODO\b|\bTBD\b|\bREPLACE_ME\b|\bCHANGEME\b)/;

export const ALLOWED_EXEMPTION_RULES = new Set([
  'contrast',
  'hit-target',
  'reflow-animation',
  'hardcoded-color',
  'magic-radius',
  'transition-all',
  'specimen-not-rendered',
]);

const FORBIDDEN_OBJ_KEYS = new Set(['__proto__', 'constructor', 'prototype']);

export const TAILWIND_CHROMATIC_PALETTES = [
  'red', 'orange', 'amber', 'yellow', 'lime', 'green', 'emerald', 'teal',
  'cyan', 'sky', 'blue', 'indigo', 'violet', 'purple', 'fuchsia', 'pink', 'rose',
];

export const TAILWIND_ALL_PALETTES = [
  ...TAILWIND_CHROMATIC_PALETTES,
  'slate', 'gray', 'zinc', 'neutral', 'stone',
];

const TAILWIND_ALL_PALETTES_SET = new Set(TAILWIND_ALL_PALETTES);


export function loadContract() {
  try {
    return JSON.parse(fs.readFileSync(CONTRACT_PATH, 'utf8'));
  } catch {
    return {
      contract_version: '1.0.0',
      schema_version: 2,
      exemptions: {
        max_count: 20,
        max_ttl_days: 180,
        forbidden_selectors: ['*', 'html', 'body', 'div'],
        max_dom_coverage_ratio: 0.2,
      },
    };
  }
}

function isInsideDir(baseDir, targetPath) {
  const rel = path.relative(baseDir, targetPath);
  if (rel === '') return true;
  if (rel === '..' || rel.startsWith('..' + path.sep) || path.isAbsolute(rel)) {
    return false;
  }
  return true;
}

export function resolveInsideRoot(rootDir, relPath) {
  if (typeof relPath !== 'string' || !relPath.trim()) return null;
  if (path.isAbsolute(relPath)) return null;
  const resolvedRoot = path.resolve(rootDir);
  const resolved = path.resolve(resolvedRoot, relPath);
  if (!isInsideDir(resolvedRoot, resolved)) return null;

  // Symlink escape protection: verify realpath of existing target or nearest existing ancestor
  let realRoot;
  try {
    realRoot = fs.realpathSync(resolvedRoot);
  } catch {
    realRoot = resolvedRoot;
  }
  let probe = resolved;
  while (!fs.existsSync(probe)) {
    const parent = path.dirname(probe);
    if (parent === probe) break;
    probe = parent;
  }
  if (fs.existsSync(probe)) {
    try {
      const realProbe = fs.realpathSync(probe);
      if (!isInsideDir(realRoot, realProbe)) return null;
    } catch {
      return null;
    }
  }
  return resolved;
}

export function findConfigPath(rootDir, explicitPath) {
  if (explicitPath) {
    const abs = path.isAbsolute(explicitPath)
      ? explicitPath
      : path.resolve(rootDir, explicitPath);
    return fs.existsSync(abs) ? abs : null;
  }
  const candidates = [
    'docs/ui-design.yaml',
    'docs/ui-design.yml',
    'docs/ui-design.json',
  ];
  for (const rel of candidates) {
    const abs = path.resolve(rootDir, rel);
    if (fs.existsSync(abs)) return abs;
  }
  return null;
}

function isEscaped(str, index) {
  let backslashes = 0;
  for (let i = index - 1; i >= 0 && str[i] === '\\'; i--) {
    backslashes++;
  }
  return backslashes % 2 === 1;
}

function stripInlineComment(line) {
  let inSingle = false;
  let inDouble = false;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    if (ch === "'" && !inDouble) {
      inSingle = !inSingle;
    } else if (ch === '"' && !inSingle && !isEscaped(line, i)) {
      inDouble = !inDouble;
    } else if (ch === '#' && !inSingle && !inDouble) {
      if (i === 0 || /\s/.test(line[i - 1])) {
        return line.slice(0, i).trimEnd();
      }
    }
  }
  return line.trimEnd();
}

function splitTopLevelCommas(str) {
  const parts = [];
  let cur = '';
  let inSingle = false;
  let inDouble = false;
  let bracketDepth = 0;
  let braceDepth = 0;
  let parenDepth = 0;
  for (let i = 0; i < str.length; i++) {
    const ch = str[i];
    if (ch === "'" && !inDouble) {
      inSingle = !inSingle;
    } else if (ch === '"' && !inSingle && !isEscaped(str, i)) {
      inDouble = !inDouble;
    } else if (!inSingle && !inDouble) {
      if (ch === '[') bracketDepth++;
      else if (ch === ']') bracketDepth = Math.max(0, bracketDepth - 1);
      else if (ch === '{') braceDepth++;
      else if (ch === '}') braceDepth = Math.max(0, braceDepth - 1);
      else if (ch === '(') parenDepth++;
      else if (ch === ')') parenDepth = Math.max(0, parenDepth - 1);
    }
    if (
      ch === ',' &&
      !inSingle &&
      !inDouble &&
      bracketDepth === 0 &&
      braceDepth === 0 &&
      parenDepth === 0
    ) {
      parts.push(cur);
      cur = '';
    } else {
      cur += ch;
    }
  }
  if (cur.trim() !== '') parts.push(cur);
  return parts;
}

function unquoteKey(rawKey) {
  const s = rawKey.trim();
  if ((s.startsWith('"') && s.endsWith('"')) || (s.startsWith("'") && s.endsWith("'"))) {
    if (s.startsWith('"')) {
      try {
        return JSON.parse(s);
      } catch {
        return s.slice(1, -1);
      }
    }
    return s.slice(1, -1).replace(/''/g, "'");
  }
  return s;
}

function setSafeProp(obj, rawKey, val) {
  const key = unquoteKey(rawKey);
  if (FORBIDDEN_OBJ_KEYS.has(key)) {
    throw new Error(`Forbidden YAML/JSON object key: "${key}"`);
  }
  obj[key] = val;
}

function parseScalar(raw) {
  const s = raw.trim();
  if (s === '' || s === 'null' || s === '~') return null;
  if (s === 'true') return true;
  if (s === 'false') return false;
  if (s === '[]') return [];
  if (s === '{}') return {};
  if ((s.startsWith('"') && s.endsWith('"')) || (s.startsWith("'") && s.endsWith("'"))) {
    if (s.startsWith('"')) {
      try {
        return JSON.parse(s);
      } catch {
        return s.slice(1, -1);
      }
    }
    return s.slice(1, -1).replace(/''/g, "'");
  }
  if (s.startsWith('[') && s.endsWith(']')) {
    const inner = s.slice(1, -1).trim();
    if (!inner) return [];
    return splitTopLevelCommas(inner).map((part) => parseScalar(part));
  }
  if (s.startsWith('{') && s.endsWith('}')) {
    const inner = s.slice(1, -1).trim();
    if (!inner) return {};
    const obj = {};
    for (const part of splitTopLevelCommas(inner)) {
      const kv = splitKeyValue(part);
      if (!kv) throw new Error(`Invalid inline mapping entry: ${part}`);
      setSafeProp(obj, kv[0], parseScalar(kv[1]));
    }
    return obj;
  }
  if (/^-?\d+(\.\d+)?$/.test(s)) return Number(s);
  return s;
}

function splitKeyValue(text) {
  let inSingle = false;
  let inDouble = false;
  let bracketDepth = 0;
  let braceDepth = 0;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (ch === "'" && !inDouble) {
      inSingle = !inSingle;
    } else if (ch === '"' && !inSingle && !isEscaped(text, i)) {
      inDouble = !inDouble;
    } else if (!inSingle && !inDouble) {
      if (ch === '[') bracketDepth++;
      else if (ch === ']') bracketDepth = Math.max(0, bracketDepth - 1);
      else if (ch === '{') braceDepth++;
      else if (ch === '}') braceDepth = Math.max(0, braceDepth - 1);
    }
    if (ch === ':' && !inSingle && !inDouble && bracketDepth === 0 && braceDepth === 0) {
      if (i === text.length - 1 || /\s/.test(text[i + 1])) {
        return [text.slice(0, i).trim(), text.slice(i + 1).trim()];
      }
    }
  }
  return null;
}

/**
 * Zero-dependency YAML subset parser supporting document markers (---/...),
 * nested mappings, same-indent & indented sequences, sequences of mappings,
 * nested inline arrays/objects, quoted keys/scalars, and comments.
 */
export function parseYaml(text) {
  const rawLines = text.replace(/\r\n/g, '\n').split('\n');
  const tokens = [];
  for (let i = 0; i < rawLines.length; i++) {
    const cleaned = stripInlineComment(rawLines[i]);
    const trimmed = cleaned.trim();
    if (!trimmed) continue;
    const indent = cleaned.length - cleaned.trimStart().length;
    if (cleaned.slice(0, indent).includes('\t')) {
      throw new Error(`YAML line ${i + 1}: tab indentation is not allowed`);
    }
    if (indent === 0 && (trimmed === '---' || trimmed === '...')) {
      continue;
    }
    tokens.push({ lineNo: i + 1, indent, content: trimmed });
  }
  if (tokens.length === 0) return {};

  let idx = 0;

  function isSeqTok(tok) {
    return tok.content.startsWith('- ') || tok.content === '-';
  }

  function parseBlock() {
    if (idx >= tokens.length) return null;
    if (isSeqTok(tokens[idx])) {
      const arr = [];
      const seqIndent = tokens[idx].indent;
      while (idx < tokens.length && tokens[idx].indent === seqIndent && isSeqTok(tokens[idx])) {
        const tok = tokens[idx];
        const rest = tok.content === '-' ? '' : tok.content.slice(2).trim();
        idx++;
        if (rest === '') {
          if (idx < tokens.length && tokens[idx].indent > seqIndent) {
            arr.push(parseBlock());
          } else {
            arr.push(null);
          }
        } else {
          const kv = splitKeyValue(rest);
          if (kv) {
            const obj = {};
            const [k, v] = kv;
            if (v === '') {
              if (idx < tokens.length && (tokens[idx].indent > seqIndent || (tokens[idx].indent === seqIndent && isSeqTok(tokens[idx])))) {
                setSafeProp(obj, k, parseBlock());
              } else {
                setSafeProp(obj, k, null);
              }
            } else {
              setSafeProp(obj, k, parseScalar(v));
            }
            while (idx < tokens.length && tokens[idx].indent > seqIndent) {
              const subTok = tokens[idx];
              if (isSeqTok(subTok)) break;
              const subKv = splitKeyValue(subTok.content);
              if (!subKv) {
                throw new Error(`YAML line ${subTok.lineNo}: expected key: value, got "${subTok.content}"`);
              }
              idx++;
              const [sk, sv] = subKv;
              if (sv === '') {
                if (idx < tokens.length && (tokens[idx].indent > subTok.indent || (tokens[idx].indent === subTok.indent && isSeqTok(tokens[idx])))) {
                  setSafeProp(obj, sk, parseBlock());
                } else {
                  setSafeProp(obj, sk, null);
                }
              } else {
                setSafeProp(obj, sk, parseScalar(sv));
              }
            }
            arr.push(obj);
          } else {
            arr.push(parseScalar(rest));
          }
        }
      }
      return arr;
    }

    const obj = {};
    const mapIndent = tokens[idx].indent;
    while (idx < tokens.length && tokens[idx].indent === mapIndent) {
      const tok = tokens[idx];
      if (isSeqTok(tok)) break;
      const kv = splitKeyValue(tok.content);
      if (!kv) {
        throw new Error(`YAML line ${tok.lineNo}: expected key: value, got "${tok.content}"`);
      }
      idx++;
      const [k, v] = kv;
      if (v === '') {
        // Support both indented child blocks and standard same-indent block sequences
        if (
          idx < tokens.length &&
          (tokens[idx].indent > mapIndent ||
            (tokens[idx].indent === mapIndent && isSeqTok(tokens[idx])))
        ) {
          setSafeProp(obj, k, parseBlock());
        } else {
          setSafeProp(obj, k, null);
        }
      } else {
        setSafeProp(obj, k, parseScalar(v));
      }
    }
    return obj;
  }

  const result = parseBlock();
  if (idx < tokens.length) {
    throw new Error(`YAML line ${tokens[idx].lineNo}: unexpected indentation`);
  }
  return result;
}

export function loadConfigFile(configPath) {
  const raw = fs.readFileSync(configPath, 'utf8');
  const ext = path.extname(configPath).toLowerCase();
  if (ext === '.json') {
    const parsed = JSON.parse(raw);
    return parsed;
  }
  return parseYaml(raw);
}

export function normalizeRoutePath(routeOrUrl) {
  if (typeof routeOrUrl !== 'string') return '';
  const trimmed = routeOrUrl.trim();
  if (!trimmed) return '';
  let pathname = trimmed;
  if (/^https?:\/\//i.test(trimmed)) {
    try {
      pathname = new URL(trimmed).pathname;
    } catch {
      return trimmed;
    }
  } else {
    pathname = trimmed.split('?')[0].split('#')[0];
  }
  if (!pathname.startsWith('/')) pathname = '/' + pathname;
  if (pathname.length > 1 && pathname.endsWith('/')) {
    pathname = pathname.replace(/\/+$/, '');
  }
  return pathname;
}

export function targetMatchesRoute(target, route) {
  if (typeof target !== 'string' || typeof route !== 'string') return false;
  const t = target.trim();
  const r = route.trim();
  if (!t || !r) return false;
  if (t === r) return true;
  return normalizeRoutePath(t) === normalizeRoutePath(r);
}

export function parseIsoDate(str) {
  if (typeof str !== 'string') return null;
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(str.trim());
  if (!m) return null;
  const y = Number(m[1]);
  const mo = Number(m[2]);
  const d = Number(m[3]);
  const dt = new Date(Date.UTC(y, mo - 1, d));
  if (dt.getUTCFullYear() !== y || dt.getUTCMonth() !== mo - 1 || dt.getUTCDate() !== d) {
    return null;
  }
  return dt;
}

export function isForbiddenExemptionSelector(selector, forbiddenList = ['*', 'html', 'body', 'div']) {
  if (typeof selector !== 'string') return true;
  // Strip CSS block comments before analysis
  const cleaned = selector.replace(/\/\*[\s\S]*?\*\//g, '').trim();
  if (!cleaned) return true;

  const forbiddenSet = new Set(forbiddenList.map((s) => s.toLowerCase()));

  // Reject any universal wildcard token (*, *|*, :is(*), body *, etc.) outside attribute strings
  const withoutAttrStrings = cleaned.replace(/\[[^\]]*\]/g, '[attr]');
  if (/(^|[\s>+~(,|])\*($|[\s>+~),:|])/i.test(withoutAttrStrings)) {
    return true;
  }

  // Split top-level selector list respecting parentheses
  const parts = splitTopLevelCommas(withoutAttrStrings).map((p) => p.trim().toLowerCase());
  for (const part of parts) {
    if (!part) return true;
    if (forbiddenSet.has(part)) return true;

    // Reject bare :not(...) with no qualifying base selector (e.g., :not(#__never__))
    if (/^:not\([^)]*\)$/.test(part)) return true;

    // Inspect :is(...) / :where(...) arguments for bare forbidden tags
    const pseudoRe = /:(?:is|where)\(([^)]*)\)/g;
    let pm;
    while ((pm = pseudoRe.exec(part)) !== null) {
      const innerParts = splitTopLevelCommas(pm[1]).map((s) => s.trim().toLowerCase());
      if (innerParts.some((ip) => !ip || forbiddenSet.has(ip))) {
        return true;
      }
    }

    // Check final compound selector in combinator chain (e.g., "body div", "html > body")
    // Allow qualified selectors like "div.legacy-card" or "div#chart" or "div[data-x]"
    const segments = part.split(/[\s>+~]+/).filter(Boolean);
    const lastSeg = segments[segments.length - 1];
    if (lastSeg && forbiddenSet.has(lastSeg)) {
      return true;
    }
  }
  return false;
}

export function validateSchemaAndCommon(cfg, rootDir, contract) {
  const configErrors = [];
  const violations = [];

  if (!cfg || typeof cfg !== 'object' || Array.isArray(cfg)) {
    configErrors.push('Config root must be a YAML/JSON object.');
    return { configErrors, violations };
  }

  if (cfg.schema_version !== 2) {
    configErrors.push(`schema_version must be 2 (got ${JSON.stringify(cfg.schema_version)}).`);
  }

  if (cfg.mode !== 'greenfield' && cfg.mode !== 'brownfield') {
    configErrors.push(`mode must be "greenfield" or "brownfield" (got ${JSON.stringify(cfg.mode)}).`);
  }

  if (!cfg.stack || !Array.isArray(cfg.stack.styling) || cfg.stack.styling.length === 0 ||
      !cfg.stack.styling.every((s) => typeof s === 'string' && s.trim().length > 0)) {
    configErrors.push('stack.styling must be a non-empty array of strings.');
  }

  const validDark = ['media', 'class', 'data-theme'];
  if (!cfg.dark_mode || !validDark.includes(cfg.dark_mode.strategy)) {
    configErrors.push(`dark_mode.strategy must be one of ${validDark.join('|')} (got ${JSON.stringify(cfg.dark_mode?.strategy)}).`);
  }

  if (typeof cfg.tokens_file !== 'string' || !cfg.tokens_file.trim()) {
    configErrors.push('tokens_file must be a non-empty relative path.');
  } else if (PLACEHOLDER_RE.test(cfg.tokens_file)) {
    configErrors.push(`tokens_file contains an unresolved placeholder: ${cfg.tokens_file}`);
  } else if (!resolveInsideRoot(rootDir, cfg.tokens_file)) {
    configErrors.push(`tokens_file escapes repository root or is absolute: ${cfg.tokens_file}`);
  }

  if (!Array.isArray(cfg.targets) || cfg.targets.length === 0 ||
      !cfg.targets.every((t) => typeof t === 'string' && t.trim().length > 0)) {
    configErrors.push('targets must be a non-empty array of URLs/routes.');
  } else {
    for (const t of cfg.targets) {
      if (PLACEHOLDER_RE.test(t)) {
        configErrors.push(`targets entry contains unresolved placeholder: ${t}`);
      }
    }
  }

  const vp = cfg.viewports;
  if (!vp || typeof vp !== 'object' || Array.isArray(vp)) {
    configErrors.push('viewports must be an object containing desktop and mobile viewports.');
  } else {
    const d = vp.desktop;
    const m = vp.mobile;
    if (!d || typeof d.width !== 'number' || typeof d.height !== 'number' || d.width <= 0 || d.height <= 0) {
      configErrors.push('viewports.desktop must specify positive numeric width and height.');
    }
    if (!m || typeof m.width !== 'number' || typeof m.height !== 'number' || m.width <= 0 || m.height <= 0) {
      configErrors.push('viewports.mobile must specify positive numeric width and height.');
    }
  }

  const ht = cfg.hit_target;
  if (!ht || typeof ht.mobile_min_px !== 'number' || typeof ht.desktop_min_px !== 'number' ||
      !Number.isFinite(ht.mobile_min_px) || !Number.isFinite(ht.desktop_min_px)) {
    configErrors.push('hit_target.mobile_min_px and hit_target.desktop_min_px must be numbers.');
  } else {
    if (ht.mobile_min_px < 44) {
      violations.push({
        rule: 'hit-target-floor',
        message: `hit_target.mobile_min_px (${ht.mobile_min_px}) is below ergonomic floor 44px.`,
      });
    }
    if (ht.desktop_min_px < 24) {
      violations.push({
        rule: 'hit-target-floor',
        message: `hit_target.desktop_min_px (${ht.desktop_min_px}) is below WCAG 2.5.8 floor 24px.`,
      });
    }
  }

  if (cfg.baseline_file !== undefined && cfg.baseline_file !== null) {
    if (typeof cfg.baseline_file !== 'string' || !cfg.baseline_file.trim()) {
      configErrors.push('baseline_file must be a non-empty relative path when specified.');
    } else if (!resolveInsideRoot(rootDir, cfg.baseline_file)) {
      configErrors.push(`baseline_file escapes repository root or is absolute: ${cfg.baseline_file}`);
    }
  }

  if (cfg.dark_mode && cfg.dark_mode.strict_pairing !== undefined && typeof cfg.dark_mode.strict_pairing !== 'boolean') {
    configErrors.push('dark_mode.strict_pairing must be a boolean when specified.');
  }

  if (cfg.forbid_palette_utilities !== undefined && cfg.forbid_palette_utilities !== null) {
    const fpu = cfg.forbid_palette_utilities;
    if (typeof fpu !== 'boolean') {
      if (!Array.isArray(fpu) || fpu.length === 0) {
        configErrors.push('forbid_palette_utilities must be a boolean or a non-empty array of Tailwind palette names.');
      } else if (fpu.length > 25) {
        configErrors.push(`forbid_palette_utilities exceeds max 25 entries (got ${fpu.length}).`);
      } else {
        for (const entry of fpu) {
          if (typeof entry !== 'string' || !TAILWIND_ALL_PALETTES_SET.has(entry.toLowerCase())) {
            configErrors.push(`forbid_palette_utilities contains unknown Tailwind palette "${entry}".`);
          }
        }
      }
    }
  }

  // Optional built-in loopback static server for ui2
  if (cfg.serve !== undefined && cfg.serve !== null) {
    if (typeof cfg.serve !== 'object' || Array.isArray(cfg.serve)) {
      configErrors.push('serve must be an object.');
    } else {
      if (typeof cfg.serve.static_dir !== 'string' || !cfg.serve.static_dir.trim()) {
        configErrors.push('serve.static_dir is required and must be a non-empty relative path when serve is configured.');
      } else if (PLACEHOLDER_RE.test(cfg.serve.static_dir)) {
        configErrors.push(`serve.static_dir contains an unresolved placeholder: ${cfg.serve.static_dir}`);
      } else if (!resolveInsideRoot(rootDir, cfg.serve.static_dir)) {
        configErrors.push(`serve.static_dir escapes repository root or is absolute: ${cfg.serve.static_dir}`);
      }
      if (cfg.serve.host !== undefined && cfg.serve.host !== null) {
        const allowedHosts = new Set(['127.0.0.1', 'localhost', '::1']);
        if (typeof cfg.serve.host !== 'string' || !allowedHosts.has(cfg.serve.host.trim())) {
          configErrors.push('serve.host must be a loopback address ("127.0.0.1", "localhost", or "::1").');
        }
      }
      if (cfg.serve.port !== undefined && cfg.serve.port !== null) {
        if (typeof cfg.serve.port !== 'number' || !Number.isInteger(cfg.serve.port) || cfg.serve.port < 1 || cfg.serve.port > 65535) {
          configErrors.push(`serve.port must be an integer between 1 and 65535 (got ${JSON.stringify(cfg.serve.port)}).`);
        }
      }
      if (cfg.serve.spa_fallback !== undefined && typeof cfg.serve.spa_fallback !== 'boolean') {
        configErrors.push('serve.spa_fallback must be a boolean when specified.');
      }
    }
  }

  // Optional authentication & API mock hooks for ui2
  if (cfg.auth !== undefined && cfg.auth !== null) {
    if (typeof cfg.auth !== 'object' || Array.isArray(cfg.auth)) {
      configErrors.push('auth must be an object.');
    } else {
      if (cfg.auth.storage_state !== undefined && cfg.auth.storage_state !== null) {
        if (typeof cfg.auth.storage_state !== 'string' || !cfg.auth.storage_state.trim()) {
          configErrors.push('auth.storage_state must be a non-empty relative path when specified.');
        } else if (PLACEHOLDER_RE.test(cfg.auth.storage_state)) {
          configErrors.push(`auth.storage_state contains an unresolved placeholder: ${cfg.auth.storage_state}`);
        } else if (!resolveInsideRoot(rootDir, cfg.auth.storage_state)) {
          configErrors.push(`auth.storage_state escapes repository root or is absolute: ${cfg.auth.storage_state}`);
        }
      }
      for (const mapKey of ['local_storage', 'extra_http_headers']) {
        const m = cfg.auth[mapKey];
        if (m !== undefined && m !== null) {
          if (typeof m !== 'object' || Array.isArray(m)) {
            configErrors.push(`auth.${mapKey} must be a key-value object.`);
          } else {
            const VALID_HEADER_NAME_RE = /^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$/;
            for (const [k, v] of Object.entries(m)) {
              if (mapKey === 'extra_http_headers' && !VALID_HEADER_NAME_RE.test(k)) {
                configErrors.push(`auth.extra_http_headers contains invalid HTTP header name: "${k}".`);
              }
              if (typeof v !== 'string') {
                configErrors.push(`auth.${mapKey}.${k} must be a string.`);
              } else if (PLACEHOLDER_RE.test(v)) {
                configErrors.push(`auth.${mapKey}.${k} contains an unresolved placeholder.`);
              } else if (mapKey === 'extra_http_headers' && /[\r\n]/.test(v)) {
                configErrors.push(`auth.extra_http_headers.${k} contains forbidden CR/LF characters.`);
              }
            }
          }
        }
      }
      if (cfg.auth.mock_routes !== undefined && cfg.auth.mock_routes !== null) {
        if (!Array.isArray(cfg.auth.mock_routes)) {
          configErrors.push('auth.mock_routes must be an array.');
        } else if (cfg.auth.mock_routes.length > 30) {
          configErrors.push(`auth.mock_routes has ${cfg.auth.mock_routes.length} entries (max 30 allowed).`);
        } else {
          cfg.auth.mock_routes.forEach((mr, i) => {
            if (!mr || typeof mr !== 'object' || Array.isArray(mr)) {
              configErrors.push(`auth.mock_routes[${i}] must be an object.`);
              return;
            }
            if (typeof mr.url_pattern !== 'string' || !mr.url_pattern.trim()) {
              configErrors.push(`auth.mock_routes[${i}].url_pattern is required and must be a non-empty string.`);
            }
            if (mr.status !== undefined && (!Number.isInteger(mr.status) || mr.status < 100 || mr.status > 599)) {
              configErrors.push(`auth.mock_routes[${i}].status must be an HTTP status integer (100..599).`);
            }
            if (mr.content_type !== undefined && (typeof mr.content_type !== 'string' || !mr.content_type.trim())) {
              configErrors.push(`auth.mock_routes[${i}].content_type must be a non-empty string.`);
            }
          });
        }
      }
    }
  }

  if (cfg.allowed_radii_px !== undefined && cfg.allowed_radii_px !== null) {
    if (!Array.isArray(cfg.allowed_radii_px)) {
      configErrors.push('allowed_radii_px must be an array of non-negative numbers (0..64, max 8 entries).');
    } else if (cfg.allowed_radii_px.length > 8) {
      configErrors.push(`allowed_radii_px has ${cfg.allowed_radii_px.length} entries (max 8 allowed to preserve grid discipline).`);
    } else {
      for (let i = 0; i < cfg.allowed_radii_px.length; i++) {
        const v = cfg.allowed_radii_px[i];
        if (typeof v !== 'number' || !Number.isFinite(v) || v < 0 || v > 64) {
          configErrors.push(`allowed_radii_px[${i}] must be a finite number between 0 and 64 (got ${JSON.stringify(v)}).`);
        }
      }
    }
  }

  // Exemptions structural & anti-abuse checks (exit 2)
  const exRules = contract?.exemptions || {};
  const maxCount = typeof exRules.max_count === 'number' ? exRules.max_count : 20;
  const forbidden = Array.isArray(exRules.forbidden_selectors)
    ? exRules.forbidden_selectors
    : ['*', 'html', 'body', 'div'];

  if (cfg.exemptions !== undefined && cfg.exemptions !== null) {
    if (!Array.isArray(cfg.exemptions)) {
      configErrors.push('exemptions must be an array.');
    } else {
      if (cfg.exemptions.length > maxCount) {
        configErrors.push(`exemptions count (${cfg.exemptions.length}) exceeds maximum allowed (${maxCount}).`);
      }
      cfg.exemptions.forEach((ex, i) => {
        if (!ex || typeof ex !== 'object' || Array.isArray(ex)) {
          configErrors.push(`exemptions[${i}] must be an object.`);
          return;
        }
        for (const reqKey of ['rule', 'selector', 'adr', 'expires_at']) {
          if (typeof ex[reqKey] !== 'string' || !ex[reqKey].trim()) {
            configErrors.push(`exemptions[${i}].${reqKey} is required and must be a non-empty string.`);
          }
        }
        if (typeof ex.rule === 'string' && ex.rule.trim() && !ALLOWED_EXEMPTION_RULES.has(ex.rule.trim())) {
          configErrors.push(
            `exemptions[${i}].rule "${ex.rule}" is not a recognized rule (allowed: ${Array.from(ALLOWED_EXEMPTION_RULES).join(', ')}).`
          );
        }
        if (typeof ex.selector === 'string' && isForbiddenExemptionSelector(ex.selector, forbidden)) {
          configErrors.push(`exemptions[${i}].selector "${ex.selector}" uses a forbidden wildcard/broad selector.`);
        }
      });
    }
  }

  // reference_page route consistency check (exit 2 if route declared but not in targets)
  if (cfg.reference_page !== undefined && cfg.reference_page !== null) {
    if (typeof cfg.reference_page !== 'object' || Array.isArray(cfg.reference_page)) {
      configErrors.push('reference_page must be an object with optional file and route.');
    } else if (typeof cfg.reference_page.route === 'string' && cfg.reference_page.route.trim()) {
      const route = cfg.reference_page.route.trim();
      if (PLACEHOLDER_RE.test(route)) {
        configErrors.push(`reference_page.route contains unresolved placeholder: ${route}`);
      } else if (Array.isArray(cfg.targets) && !cfg.targets.some((t) => targetMatchesRoute(t, route))) {
        configErrors.push(
          `reference_page.route "${route}" is not matched by any entry in targets (normalized pathname or exact URL).`
        );
      }
    }
  }

  return { configErrors, violations };
}

export function validateExemptionsGovernance(cfg, rootDir, todayUtc, contract) {
  const configErrors = [];
  const violations = [];
  const activeExemptions = [];
  const list = Array.isArray(cfg.exemptions) ? cfg.exemptions : [];
  const maxTtlDays = typeof contract?.exemptions?.max_ttl_days === 'number'
    ? contract.exemptions.max_ttl_days
    : 180;

  list.forEach((ex, i) => {
    if (!ex || typeof ex !== 'object') return;
    let valid = true;

    // 1) ADR file existence + ## Alternatives considered
    if (typeof ex.adr === 'string' && ex.adr.trim()) {
      const adrAbs = resolveInsideRoot(rootDir, ex.adr.trim());
      if (!adrAbs || !fs.existsSync(adrAbs) || !fs.statSync(adrAbs).isFile()) {
        valid = false;
        violations.push({
          rule: 'exemption-adr-missing',
          message: `exemptions[${i}].adr does not exist: ${ex.adr}`,
        });
      } else {
        const md = stripMarkdownCodeFences(fs.readFileSync(adrAbs, 'utf8'));
        if (!/^##\s+Alternatives considered\s*$/im.test(md)) {
          valid = false;
          violations.push({
            rule: 'exemption-adr-invalid',
            file: ex.adr,
            message: `exemptions[${i}].adr is missing required "## Alternatives considered" section.`,
          });
        }
      }
    }

    // 2) expires_at validity, expiry, and <= 180 day TTL
    if (typeof ex.expires_at === 'string' && ex.expires_at.trim()) {
      const expDate = parseIsoDate(ex.expires_at);
      if (!expDate) {
        valid = false;
        configErrors.push(`exemptions[${i}].expires_at is not a valid ISO date (YYYY-MM-DD): ${ex.expires_at}`);
      } else {
        const diffDays = Math.floor((expDate.getTime() - todayUtc.getTime()) / 86400000);
        if (diffDays < 0) {
          valid = false;
          violations.push({
            rule: 'exemption-expired',
            message: `exemptions[${i}] (${ex.rule} / ${ex.selector}) expired on ${ex.expires_at}.`,
          });
        } else if (diffDays > maxTtlDays) {
          valid = false;
          violations.push({
            rule: 'exemption-ttl-exceeded',
            message: `exemptions[${i}] TTL (${diffDays}d) exceeds maximum ${maxTtlDays} days.`,
          });
        }
      }
    }

    if (valid) {
      activeExemptions.push(ex);
    }
  });

  return { configErrors, violations, activeExemptions };
}

export function stripMarkdownCodeFences(mdText) {
  return mdText
    .replace(/```[\s\S]*?```/g, '')
    .replace(/~~~[\s\S]*?~~~/g, '');
}

export function aggregateExitCode(codes) {
  // Strict priority: 2 > 3 > 1 > 0
  if (codes.includes(2)) return 2;
  if (codes.includes(3)) return 3;
  if (codes.includes(1)) return 1;
  return 0;
}
