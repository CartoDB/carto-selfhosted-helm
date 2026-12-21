import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import test from 'node:test'
import { fileURLToPath } from 'node:url'

import { ownersFor, parse, resolveOwningUnits } from './codeowners.mjs'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const repoRoot = path.resolve(__dirname, '../../..')

test('parse ignores comments and blank lines', () => {
  const rules = parse(`
# comment
* @carto/default

/docs/ @carto/docs # inline comment
`)
  assert.deepEqual(
    rules.map((r) => ({ pattern: r.pattern, owners: r.owners })),
    [
      { pattern: '*', owners: ['@carto/default'] },
      { pattern: '/docs/', owners: ['@carto/docs'] },
    ]
  )
})

test('ownersFor applies last-match-wins', () => {
  const rules = parse(`
* @carto/default
/docs/ @carto/docs
/docs/internal.md @carto/internal
`)
  assert.deepEqual(ownersFor(rules, 'docs/readme.md'), ['@carto/docs'])
  assert.deepEqual(ownersFor(rules, 'docs/internal.md'), ['@carto/internal'])
  assert.deepEqual(ownersFor(rules, 'chart/values.yaml'), ['@carto/default'])
})

test('ownersFor handles anchored, directory, wildcard, and double-star patterns', () => {
  const rules = parse(`
* @carto/default
/AGENTS.md @carto/root
chart/ @carto/chart
docs/* @carto/docs
**/templates/** @carto/templates
`)
  assert.deepEqual(ownersFor(rules, 'AGENTS.md'), ['@carto/root'])
  assert.deepEqual(ownersFor(rules, 'sub/AGENTS.md'), ['@carto/default'])
  assert.deepEqual(ownersFor(rules, 'chart/values.yaml'), ['@carto/chart'])
  assert.deepEqual(ownersFor(rules, 'docs/one.md'), ['@carto/docs'])
  assert.deepEqual(ownersFor(rules, 'docs/nested/one.md'), ['@carto/default'])
  assert.deepEqual(ownersFor(rules, 'chart/templates/foo.yaml'), ['@carto/templates'])
})

test('a pattern with no owner clears earlier matches, as on GitHub', () => {
  const rules = parse(`
* @carto/default
/VERSION
`)
  assert.deepEqual(ownersFor(rules, 'VERSION'), [])
  assert.deepEqual(ownersFor(rules, 'chart/values.yaml'), ['@carto/default'])
})

test('resolveOwningUnits groups changed paths by effective owner', () => {
  const rules = parse(`
* @carto/default
/.github/ @carto/core @carto/default
`)
  const units = resolveOwningUnits(rules, ['chart/values.yaml', '.github/workflows/ci.yaml'])
  assert.deepEqual([...units.entries()], [
    ['@carto/default', ['chart/values.yaml', '.github/workflows/ci.yaml']],
    ['@carto/core', ['.github/workflows/ci.yaml']],
  ])
})

test('wildcards match zero-length and mixed wildcard/question-mark runs', () => {
  const fooStar = parse('foo* @carto/foo')
  assert.deepEqual(ownersFor(fooStar, 'foo'), ['@carto/foo'])
  assert.deepEqual(ownersFor(fooStar, 'foobar'), ['@carto/foo'])

  const aStarB = parse('a*b @carto/ab')
  assert.deepEqual(ownersFor(aStarB, 'ab'), ['@carto/ab'])
  assert.deepEqual(ownersFor(aStarB, 'axxb'), ['@carto/ab'])

  const mixed = parse('a*?b @carto/mixed')
  assert.deepEqual(ownersFor(mixed, 'axb'), ['@carto/mixed'])
  assert.deepEqual(ownersFor(mixed, 'ab'), [])
})

test('repeated wildcards do not backtrack catastrophically', () => {
  const rules = parse(`a${'*'.repeat(15)}b @carto/slow`)
  const input = `${'a'.repeat(40)}c`
  const start = Date.now()
  assert.deepEqual(ownersFor(rules, input), [])
  assert.ok(Date.now() - start < 100)
})

test('real CODEOWNERS resolves expected owners', () => {
  const codeowners = fs.readFileSync(path.join(repoRoot, '.github/CODEOWNERS'), 'utf8')
  const rules = parse(codeowners)

  assert.deepEqual(ownersFor(rules, 'chart/values.yaml'), ['@CartoDB/self-hosted-team'])
  assert.deepEqual(ownersFor(rules, 'manifests/kots-config.yaml'), ['@CartoDB/self-hosted-team'])
  assert.deepEqual(ownersFor(rules, 'README.md'), ['@CartoDB/self-hosted-team'])
  assert.deepEqual(ownersFor(rules, 'AGENTS.md'), ['@CartoDB/core-team', '@CartoDB/self-hosted-team'])
  assert.deepEqual(ownersFor(rules, '.github/workflows/pr-reviewer-assignment.yaml'), [
    '@CartoDB/core-team',
    '@CartoDB/self-hosted-team',
  ])
  assert.deepEqual(ownersFor(rules, '.claude/rules/helm-templates.md'), [
    '@CartoDB/core-team',
    '@CartoDB/self-hosted-team',
  ])

  const releaseBump = ['VERSION', 'chart/Chart.yaml', 'manifests/kots-helm.yaml']
  assert.equal(resolveOwningUnits(rules, releaseBump).size, 0)
  assert.deepEqual([...resolveOwningUnits(rules, [...releaseBump, 'chart/values.yaml']).keys()], [
    '@CartoDB/self-hosted-team',
  ])
})
