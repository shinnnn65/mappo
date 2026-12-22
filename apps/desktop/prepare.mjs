import { mkdirSync, copyFileSync } from 'node:fs'
import { execFileSync } from 'node:child_process'

const resources = 'src-tauri/resources'
mkdirSync(resources, { recursive: true })
for (const script of ['discover.py', 'hooks.py']) copyFileSync('bridge/' + script, resources + '/' + script)
execFileSync(process.platform === 'win32' ? 'python' : 'python3',
  ['-B', '../../scripts/build_release.py', resources + '/mappo.pyz'], { stdio: 'inherit' })
