#!/usr/bin/env node
// Builds an unsigned release IPA with xtool and publishes it to the official
// public FlareStore/AltStore-compatible GitHub repository
// (Prathamesh913/Recto). Source code, README, apps.json and icon.png live on
// main; release IPAs live in GitHub Releases.

import { execFileSync, spawnSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const ROOT = path.resolve(import.meta.dirname, '..');
const DEFAULT_RELEASE_REPO = 'Prathamesh913/Recto';
const APP_NAME = 'Recto';
const RELEASE_IDENTIFIER = 'com.recto.releases';
const TINT_COLOR = 'BC432B';
const MIN_OS = '17.0';

function parseArgs(argv) {
  const opts = {
    repo: DEFAULT_RELEASE_REPO,
    notes: '',
    skipBuild: false,
    dryRun: false,
  };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === '--repo' && argv[i + 1]) {
      opts.repo = argv[++i];
    } else if (arg === '--notes' && argv[i + 1]) {
      opts.notes = argv[++i];
    } else if (arg === '--skip-build') {
      opts.skipBuild = true;
    } else if (arg === '--dry-run') {
      opts.dryRun = true;
    } else if (arg === '-h' || arg === '--help') {
      console.log(
        'Usage: node tools/publish-ipa.mjs [--repo owner/name] [--notes "text"] [--skip-build] [--dry-run]',
      );
      process.exit(0);
    } else {
      throw new Error(`Unknown option: ${arg}`);
    }
  }
  return opts;
}

function run(cmd, args, cwd = ROOT, inherit = true) {
  const res = spawnSync(cmd, args, {
    cwd,
    encoding: 'utf8',
    stdio: inherit ? 'inherit' : 'pipe',
  });
  if (res.status !== 0) {
    const detail = res.stderr || res.stdout || `exit code ${res.status}`;
    throw new Error(`${cmd} ${args.join(' ')} failed: ${detail}`);
  }
  return res;
}

function readPlistString(plist, key, fallback) {
  const match = plist.match(
    new RegExp(`<key>${key}</key>\\s*<string>([^<]+)</string>`),
  );
  if (!match) {
    if (fallback !== undefined) return fallback;
    throw new Error(`Missing ${key} in Info.plist`);
  }
  return match[1].trim();
}

function readYamlScalar(yml, key) {
  const match = yml.match(new RegExp(`^${key}:\\s*(.+)$`, 'm'));
  if (!match) throw new Error(`Missing ${key} in xtool.yml`);
  return match[1].trim();
}

function sha256File(filePath) {
  const hash = crypto.createHash('sha256');
  hash.update(fs.readFileSync(filePath));
  return hash.digest('hex');
}

function buildSourceMetadata({
  releaseRepo,
  bundleID,
  version,
  buildVersion,
  ipaSize,
  ipaSha256,
  tag,
  notes,
  existingVersions,
}) {
  const rawBase = `https://raw.githubusercontent.com/${releaseRepo}/main`;
  const sourceURL = `${rawBase}/apps.json`;
  const iconURL = `${rawBase}/icon.png`;
  const downloadURL = `https://github.com/${releaseRepo}/releases/download/${tag}/Recto.ipa`;
  const releaseDate = new Date().toISOString().slice(0, 10);

  const newEntry = {
    version,
    buildVersion,
    date: releaseDate,
    localizedDescription:
      notes ||
      `Recto ${version} (${buildVersion}) — local-first DRM-free EPUB reader for iOS. Your books. Just the page.`,
    downloadURL,
    size: ipaSize,
    sha256: ipaSha256,
    minOSVersion: MIN_OS,
  };

  const prior = Array.isArray(existingVersions)
    ? existingVersions.filter(
        (v) => !(String(v.version) === String(version) && String(v.buildVersion) === String(buildVersion)),
      )
    : [];

  return {
    name: APP_NAME,
    identifier: RELEASE_IDENTIFIER,
    subtitle: 'Local-first EPUB reader. Your books. Just the page.',
    description:
      'Official FlareStore and AltStore release feed for Recto. Bring your own DRM-free EPUBs: import, organize, read, annotate without limits, and export Markdown, JSON, or CSV. No account, no storefront, no telemetry.',
    iconURL,
    sourceURL,
    tintColor: TINT_COLOR,
    apps: [
      {
        name: APP_NAME,
        bundleIdentifier: bundleID,
        developerName: 'Prathamesh Jadhav',
        subtitle: 'Your books. Just the page.',
        localizedDescription:
          'Recto is a local-first, bring-your-own-EPUB reader for iOS. Import DRM-free EPUBs and CBZ comics from Files or share sheets, organize large libraries with collections, tags, smart rating/completion/review filters, bulk edit, and FTS5 search, tune typography per book across five reading themes, highlight and annotate without limits, and export Markdown, JSON, or CSV. E-Ink comfort controls include app-wide grayscale, a pure white/black theme, high-contrast text, volume-button page turns, keep-screen-awake and image rendering. Bring Goodreads history in or export it back out, keep unmatched to-read titles in a separate attachable Reading List with Open Library covers, and view local Reading Stats / Year in Review. Your library stays on your device: no account, no storefront, no telemetry. If a title has no description, Recto looks one up by title—Open Library for EPUBs, or AniList, comic wikis and Wikipedia for CBZ comics—and saves it locally.',
        iconURL,
        tintColor: TINT_COLOR,
        category: 'productivity',
        size: ipaSize,
        appPermissions: {
          entitlements: [],
          privacy: {},
        },
        versions: [newEntry, ...prior],
      },
    ],
    news: [],
  };
}

function ensureReleaseRepo(releaseRepo) {
  const probe = spawnSync('gh', ['repo', 'view', releaseRepo, '--json', 'name'], {
    encoding: 'utf8',
    stdio: 'pipe',
  });
  if (probe.status === 0) return;

  console.log(`Creating public repo ${releaseRepo}...`);
  run('gh', [
    'repo',
    'create',
    releaseRepo,
    '--public',
    '--description',
    'Local-first, DRM-free EPUB reader for iOS. Source, releases, and FlareStore/AltStore source feed.',
    '--add-readme',
  ]);
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  const plist = fs.readFileSync(path.join(ROOT, 'Sources/Recto/Config/Info.plist'), 'utf8');
  const yml = fs.readFileSync(path.join(ROOT, 'xtool.yml'), 'utf8');

  const version = readPlistString(plist, 'CFBundleShortVersionString', '1.0.0');
  const buildVersion = readPlistString(plist, 'CFBundleVersion', '1');
  const bundleID = readYamlScalar(yml, 'bundleID');
  const iconRelPath = readYamlScalar(yml, 'iconPath');
  const iconAbsPath = path.join(ROOT, iconRelPath);

  if (!opts.skipBuild) {
    console.log(`Building unsigned release IPA for Recto ${version} (${buildVersion})...`);
    run('make', ['blood-ios'], ROOT);
    run('xtool', ['dev', 'build', '-c', 'release', '--ipa']);
  }

  const ipaPath = path.join(ROOT, 'xtool', 'Recto.ipa');
  if (!fs.existsSync(ipaPath)) {
    throw new Error(`Expected IPA at ${ipaPath}`);
  }

  const ipaSize = fs.statSync(ipaPath).size;
  const ipaSha256 = sha256File(ipaPath);
  const tag = `v${version}-b${buildVersion}`;

  if (opts.dryRun) {
    const preview = buildSourceMetadata({
      releaseRepo: opts.repo,
      bundleID,
      version,
      buildVersion,
      ipaSize,
      ipaSha256,
      tag,
      notes: opts.notes,
      existingVersions: [],
    });
    console.log(JSON.stringify(preview, null, 2));
    return;
  }

  ensureReleaseRepo(opts.repo);

  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'recto-releases-'));
  try {
    run('gh', ['repo', 'clone', opts.repo, tmpDir], ROOT);

    const appsJsonPath = path.join(tmpDir, 'apps.json');
    let existingVersions = [];
    if (fs.existsSync(appsJsonPath)) {
      try {
        const existing = JSON.parse(fs.readFileSync(appsJsonPath, 'utf8'));
        existingVersions = existing?.apps?.[0]?.versions ?? [];
      } catch {
        existingVersions = [];
      }
    }

    const sourceData = buildSourceMetadata({
      releaseRepo: opts.repo,
      bundleID,
      version,
      buildVersion,
      ipaSize,
      ipaSha256,
      tag,
      notes: opts.notes,
      existingVersions,
    });

    fs.writeFileSync(appsJsonPath, `${JSON.stringify(sourceData, null, 2)}\n`);
    fs.copyFileSync(iconAbsPath, path.join(tmpDir, 'icon.png'));

    const status = execFileSync('git', ['status', '--porcelain'], {
      cwd: tmpDir,
      encoding: 'utf8',
    }).trim();
    if (status) {
      run('git', ['add', 'apps.json', 'icon.png'], tmpDir);
      run('git', ['commit', '-m', `release: Recto ${version} (${buildVersion})`], tmpDir);
      run('git', ['push', 'origin', 'HEAD'], tmpDir);
    }

    const releaseCheck = spawnSync(
      'gh',
      ['release', 'view', tag, '--repo', opts.repo],
      { encoding: 'utf8', stdio: 'pipe' },
    );
    if (releaseCheck.status === 0) {
      run('gh', ['release', 'upload', tag, ipaPath, '--repo', opts.repo, '--clobber']);
    } else {
      run('gh', [
        'release',
        'create',
        tag,
        ipaPath,
        '--repo',
        opts.repo,
        '--title',
        `Recto ${version} (${buildVersion})`,
        '--notes',
        sourceData.apps[0].versions[0].localizedDescription,
      ]);
    }

    console.log('');
    console.log(`Published ${tag} (${(ipaSize / (1024 * 1024)).toFixed(2)} MB)`);
    console.log(`FlareStore Source URL: ${sourceData.sourceURL}`);
    console.log(`IPA Download URL:      ${sourceData.apps[0].versions[0].downloadURL}`);
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
}

main();
