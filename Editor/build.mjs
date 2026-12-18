import { copyFileSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { build } from 'esbuild'

const editorRoot = dirname(fileURLToPath(import.meta.url))
const outputDirectory = resolve(editorRoot, '../Sources/EditorAssets')

rmSync(outputDirectory, { recursive: true, force: true })
mkdirSync(outputDirectory, { recursive: true })

const editor = await build({
  absWorkingDir: editorRoot,
  entryPoints: [resolve(editorRoot, 'src/main.js')],
  outdir: outputDirectory,
  entryNames: 'editor',
  assetNames: 'assets/[name]-[hash]',
  bundle: true,
  format: 'iife',
  target: ['safari16'],
  minify: true,
  legalComments: 'inline',
  metafile: true,
  plugins: [{
    name: 'katex-woff2',
    setup(build) {
      // All supported macOS WebKit versions can load KaTeX's WOFF2 faces.
      build.onLoad({ filter: /\/katex\/dist\/katex\.min\.css$/ }, ({ path }) => ({
        contents: readFileSync(path, 'utf8').replace(
          /(url\([^)]*\.woff2\)\s*format\(["']woff2["']\)),\s*url\([^)]*\.woff\)\s*format\(["']woff["']\),\s*url\([^)]*\.ttf\)\s*format\(["']truetype["']\)/g,
          '$1',
        ),
        loader: 'css',
        resolveDir: dirname(path),
      }))
    },
  }],
  loader: {
    '.woff2': 'file',
    '.woff': 'file',
    '.ttf': 'file',
  },
})

const formatter = await build({
  absWorkingDir: editorRoot,
  entryPoints: [resolve(editorRoot, 'src/markdown-cleanup.mjs')],
  outfile: resolve(outputDirectory, 'markdown-cleanup.js'),
  bundle: true,
  format: 'iife',
  globalName: 'WenyeMarkdownCleanup',
  // JavaScriptCore has no DOM. Use the worker-compatible entity decoder.
  conditions: ['worker'],
  target: ['safari16'],
  minify: true,
  legalComments: 'inline',
  metafile: true,
})

copyFileSync(resolve(editorRoot, 'static/editor.html'), resolve(outputDirectory, 'editor.html'))

const dependencies = new Set()
for (const input of [...Object.keys(editor.metafile.inputs), ...Object.keys(formatter.metafile.inputs)]) {
  const packagePath = input.match(/^(.*node_modules\/(?:@[^/]+\/)?[^/]+)\//)?.[1]
  if (packagePath) dependencies.add(packagePath)
}
const notices = [...dependencies].sort().map((packagePath) => {
  const folder = resolve(editorRoot, packagePath)
  const { name, version, license } = JSON.parse(readFileSync(resolve(folder, 'package.json'), 'utf8'))
  const files = readdirSync(folder).filter((file) => /^(license|licence|copying|notice)([.-]|$)/i.test(file))
  const paths = files.length > 0
    ? files.sort().map((file) => resolve(folder, file))
    : [resolve(editorRoot, 'licenses', `${name}-${version}.txt`)]
  const contents = paths.map((path) => readFileSync(path, 'utf8').trim())
  return [`${name}@${version} (${license})`, ...contents].join('\n\n')
})
writeFileSync(resolve(outputDirectory, 'THIRD_PARTY_NOTICES.txt'), `${notices.join('\n\n' + '-'.repeat(72) + '\n\n')}\n`)
