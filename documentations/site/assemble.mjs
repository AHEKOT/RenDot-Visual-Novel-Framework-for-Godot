import { copyFileSync, cpSync, mkdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs'
import { gzipSync } from 'node:zlib'
import { execFileSync } from 'node:child_process'
import { resolve } from 'node:path'

// Run from documentations/ after tools/pack.py. Only public/ is served.
const app = 'dist/app'
const root = app + '/public'
const docs = root + '/docs'
rmSync(app, { recursive: true, force: true })
mkdirSync(docs, { recursive: true })
for (const name of ['index.html', 'version.json', 'book.json', 'assets', 'web', 'runtime']) {
  cpSync('dist/' + name, docs + '/' + name, { recursive: true })
}
copyFileSync('dist/intro.pck', root + '/intro.pck')
for (const name of ['intro.pck', 'docs/book.json', 'docs/runtime/book.wasm', 'docs/runtime/book.js', 'docs/runtime/book.pck']) {
  const file = root + '/' + name
  if (!statSync(file).size) throw Error('Empty file ' + file)
  writeFileSync(file + '.gz', gzipSync(readFileSync(file)))
}
copyFileSync('site/server.mjs', app + '/server.mjs')
for (const file of ['package.json', 'package-lock.json']) copyFileSync(file, app + '/' + file)
for (const file of ['project.css', 'story.js', 'godot.svg', 'sky.svg', 'hills.svg', 'forest.svg']) {
  copyFileSync('site/' + file, root + '/' + file)
}
copyFileSync('../addons/rendot/editor/branding/book.svg', root + '/book.svg')

// Read the version and the installable files from the same Git snapshot.
function git(...args) {
  return execFileSync('git', args, { cwd: '..', encoding: 'utf8' }).trim()
}
const commit = git('rev-parse', 'HEAD')
const plugin = git('show', commit + ':addons/rendot/plugin.cfg')
const version = plugin.match(/^version="([\w.+-]+)"$/m)?.[1]
if (!version) throw Error('Missing RenDot version in plugin.cfg')
const filename = 'RenDot-' + version + '.zip'
git('archive', '--format=zip', '--output=' + resolve(root, filename), commit, 'addons/rendot')

const repo = process.env.GITHUB_REPOSITORY || 'AHEKOT/RenDot---Visual-Novel-Framework-for-Godot'
const home = readFileSync('site/index.html', 'utf8')
  .replace('{{repository}}', repo)
  .replace('{{download}}', filename)
  .replace('{{version}}', version)
writeFileSync(root + '/index.html', home)
