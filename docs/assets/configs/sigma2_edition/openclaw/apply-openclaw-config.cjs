#!/usr/bin/env node
'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');

try {
  if (process.argv.length !== 2) throw new Error('Usage: node apply-openclaw-config.cjs');
  const userHome = os.homedir();
  const dir = path.join(userHome, '.openclaw');
  const expand = value => typeof value === 'string'
    ? value.replaceAll('__HOME__', userHome)
    : Array.isArray(value) ? value.map(expand)
    : value && typeof value === 'object'
      ? Object.fromEntries(Object.entries(value).map(([k, v]) => [k, expand(v)]))
      : value;
  const config = expand(JSON.parse(fs.readFileSync(path.join(__dirname, 'openclaw.json'), 'utf8')));
  const yaml = fs.readFileSync(path.join(__dirname, 'config.yaml'), 'utf8');
  config.gateway.auth.token = crypto.randomBytes(32).toString('hex');
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
  const stamp = new Date().toISOString().replaceAll(':', '-') + '-' + crypto.randomBytes(3).toString('hex');
  for (const name of ['openclaw.json', 'config.yaml']) {
    const file = path.join(dir, name);
    if (fs.existsSync(file)) {
      const backup = `${file}.${stamp}.bak`;
      fs.copyFileSync(file, backup, fs.constants.COPYFILE_EXCL);
      fs.chmodSync(backup, 0o600);
    }
  }
  fs.writeFileSync(path.join(dir, 'openclaw.json'), JSON.stringify(config, null, 2) + '\n', { mode: 0o600 });
  fs.writeFileSync(path.join(dir, 'config.yaml'), yaml, { mode: 0o600 });
  for (const name of ['openclaw.json', 'config.yaml']) fs.chmodSync(path.join(dir, name), 0o600);
  for (const agent of Object.values(config.agents.entries)) {
    for (const folder of [agent.workspace, agent.agentDir]) fs.mkdirSync(folder, { recursive: true });
  }
  console.log('Preconfigured files applied to ' + dir);
  console.log('Existing files were backed up beside the configuration.');
} catch (error) {
  console.error('[ERROR] ' + error.message);
  process.exitCode = 1;
}
