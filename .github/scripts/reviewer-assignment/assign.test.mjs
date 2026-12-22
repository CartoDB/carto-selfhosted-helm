import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import test from 'node:test'

import { COMMENT_MARKER, buildComment, run } from './assign.mjs'
import { fetchBusyLogins, fetchReviewLoad, pendingLoad, requestedCounts } from './github-signals.mjs'
import { coveringLogins, removedWhileDraft, selectReviewers } from './select.mjs'

function makeCore() {
  const messages = { info: [], warning: [] }
  return {
    messages,
    info: (msg) => messages.info.push(msg),
    warning: (msg) => messages.warning.push(msg),
  }
}

test('selectReviewers picks minimum cross-team cover and is deterministic', () => {
  const units = new Map([
    ['@carto/self-hosted-team', new Set(['alice', 'bob'])],
    ['@carto/core-team', new Set(['alice', 'carol'])],
  ])
  const input = {
    units,
    candidates: ['carol', 'alice', 'bob'],
    load: { alice: 1, bob: 0, carol: 0 },
    lambda: 0.25,
    seed: 42,
  }
  const a = selectReviewers(input)
  const b = selectReviewers(input)
  assert.deepEqual(a, b)
  assert.deepEqual(a.selected.map((s) => s.login), ['alice'])
  assert.deepEqual(a.uncoverable, [])
})

test('selectReviewers drops a pick whose units a later pick also covers', () => {
  const units = new Map([
    ['@carto/core-team', new Set(['alice', 'carol'])],
    ['@carto/self-hosted-team', new Set(['alice'])],
  ])
  for (let seed = 1; seed <= 50; seed++) {
    const { selected, uncoverable } = selectReviewers({
      units,
      candidates: ['alice', 'carol'],
      load: { alice: 3, carol: 0 },
      lambda: 0.25,
      seed,
    })
    assert.deepEqual(uncoverable, [])
    assert.equal(selected.length, 1, `seed ${seed}: ${selected.map((s) => s.login)}`)
    assert.deepEqual(selected[0].covers.sort(), ['@carto/core-team', '@carto/self-hosted-team'])
  }
})

test('selectReviewers uses load penalty and seeded tie-break', () => {
  const units = new Map([['@carto/self-hosted-team', new Set(['alice', 'bob'])]])
  const byLoad = selectReviewers({
    units,
    candidates: ['alice', 'bob'],
    load: { alice: 10, bob: 0 },
    lambda: 0.25,
    seed: 1,
  })
  assert.deepEqual(byLoad.selected.map((s) => s.login), ['bob'])

  const tiedA = selectReviewers({
    units,
    candidates: ['alice', 'bob'],
    load: { alice: 0, bob: 0 },
    lambda: 0.25,
    seed: 7,
  })
  const tiedB = selectReviewers({
    units,
    candidates: ['bob', 'alice'],
    load: { alice: 0, bob: 0 },
    lambda: 0.25,
    seed: 7,
  })
  assert.deepEqual(tiedA.selected, tiedB.selected)
  assert.equal(tiedA.selected.length, 1)
})

test('coveringLogins keeps stale-dismissed approval and manual removal covered', () => {
  const covering = coveringLogins({
    requestedReviewers: [],
    reviews: [{ user: { login: 'alice' }, state: 'APPROVED' }],
    timeline: [
      { event: 'review_requested', requested_reviewer: { login: 'bob' }, actor: { type: 'User', login: 'maintainer' } },
      { event: 'review_request_removed', requested_reviewer: { login: 'bob' }, actor: { type: 'User', login: 'maintainer' } },
    ],
  })
  assert.deepEqual([...covering].sort(), ['alice', 'bob'])
})

test('coveringLogins frees bot-removed slot', () => {
  const covering = coveringLogins({
    requestedReviewers: [],
    reviews: [],
    timeline: [
      { event: 'review_requested', requested_reviewer: { login: 'alice' }, actor: { type: 'User', login: 'maintainer' } },
      { event: 'review_request_removed', requested_reviewer: { login: 'alice' }, actor: { type: 'Bot', login: 'github-actions[bot]' } },
    ],
  })
  assert.deepEqual([...covering], [])
})

test('removedWhileDraft detects draft removal but not bot removals', () => {
  const timeline = [
    { event: 'review_requested', requested_reviewer: { login: 'alice' }, actor: { type: 'User', login: 'maintainer' } },
    { event: 'convert_to_draft', actor: { type: 'User', login: 'author' } },
    { event: 'review_request_removed', requested_reviewer: { login: 'alice' }, actor: { type: 'User', login: 'maintainer' } },
    { event: 'review_requested', requested_reviewer: { login: 'botuser' }, actor: { type: 'User', login: 'maintainer' } },
    { event: 'review_request_removed', requested_reviewer: { login: 'botuser' }, actor: { type: 'Bot', login: 'github-actions[bot]' } },
  ]
  assert.deepEqual([...removedWhileDraft(timeline, false)].sort(), ['alice'])
})

test('pendingLoad and requestedCounts apply window, removals, and pending weight inputs', () => {
  const now = new Date('2026-05-15T12:00:00Z')
  const since = new Date(now.getTime() - 14 * 24 * 60 * 60 * 1000)
  const prs = [
    {
      number: 1,
      reviewRequests: { nodes: [{ requestedReviewer: { login: 'alice' } }, { requestedReviewer: { login: 'bob' } }] },
      timelineItems: {
        nodes: [
          {
            __typename: 'ReviewRequestedEvent',
            createdAt: '2026-05-10T00:00:00Z',
            actor: { login: 'maintainer' },
            requestedReviewer: { login: 'alice' },
          },
          {
            __typename: 'ReviewRequestedEvent',
            createdAt: '2026-05-10T00:00:00Z',
            actor: { login: 'maintainer' },
            requestedReviewer: { login: 'carol' },
          },
          {
            __typename: 'ReviewRequestRemovedEvent',
            createdAt: '2026-05-11T00:00:00Z',
            actor: { login: 'maintainer' },
            requestedReviewer: { login: 'carol' },
          },
          {
            __typename: 'ReviewRequestedEvent',
            createdAt: '2026-04-01T00:00:00Z',
            actor: { login: 'maintainer' },
            requestedReviewer: { login: 'old' },
          },
        ],
      },
    },
  ]

  assert.deepEqual(pendingLoad(prs), { alice: 1, bob: 1 })
  assert.deepEqual(requestedCounts(prs, { since }), { alice: 1 })
})

test('fetchReviewLoad combines pending requests and recent request events in one query each', async () => {
  const calls = []
  const github = {
    async graphql(query, variables) {
      calls.push({ query, variables })
      if (query.includes('pullRequests')) {
        return {
          repository: {
            pullRequests: {
              pageInfo: { hasNextPage: false, endCursor: null },
              nodes: [{ number: 10, reviewRequests: { nodes: [{ requestedReviewer: { login: 'alice' } }] } }],
            },
          },
        }
      }
      return {
        search: {
          issueCount: 1,
          pageInfo: { hasNextPage: false, endCursor: null },
          nodes: [
            {
              __typename: 'PullRequest',
              number: 10,
              timelineItems: {
                nodes: [
                  {
                    __typename: 'ReviewRequestedEvent',
                    createdAt: '2026-05-10T00:00:00Z',
                    actor: { login: 'maintainer' },
                    requestedReviewer: { login: 'alice' },
                  },
                ],
              },
            },
          ],
        },
      }
    },
  }

  const result = await fetchReviewLoad(github, {
    owner: 'carto',
    repo: 'repo',
    now: new Date('2026-05-15T12:00:00Z'),
  })

  assert.equal(calls.length, 2)
  assert.equal(calls.every((c) => c.variables.first === 100), true)
  assert.deepEqual(result.breakdown.alice, { requested: 1, pending: 1 })
  assert.equal(result.load.alice, 1.5)
})

test('fetchBusyLogins skips bots, reads busy status, and fail-opens on partial errors', async () => {
  const core = makeCore()
  const github = {
    async graphql(query) {
      if (query.includes('$l0: String!') && query.includes('u0: user')) {
        if (query.includes('$l1: String!')) {
          const error = new Error('partial')
          error.data = {
            u0: { login: 'alice', status: { indicatesLimitedAvailability: true } },
            u1: null,
          }
          throw error
        }
        return { u0: { login: 'bob', status: { indicatesLimitedAvailability: false } } }
      }
      return {}
    },
  }

  const busy = await fetchBusyLogins(github, ['alice', 'dependabot[bot]', 'bob'], {
    log: (msg) => core.info(msg),
    warn: (msg) => core.warning(msg),
  })

  assert.deepEqual([...busy].sort(), ['alice'])
  assert.equal(core.messages.warning.some((m) => m.includes('partial GraphQL error')), true)
  assert.equal(core.messages.info.some((m) => m.includes('Busy on GitHub (1): alice')), true)
})

function makeWorkspace() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'reviewer-assignment-'))
  fs.mkdirSync(path.join(dir, '.github'), { recursive: true })
  fs.writeFileSync(
    path.join(dir, '.github/CODEOWNERS'),
    [
      '* @carto/self-hosted-team',
      '/.github/ @carto/core-team @carto/self-hosted-team',
      '',
    ].join('\n')
  )
  return dir
}

function makeGithub(overrides = {}) {
  const state = {
    pr: {
      number: 7,
      draft: false,
      state: 'open',
      user: { login: 'author' },
      requested_reviewers: [],
    },
    files: [{ filename: 'chart/values.yaml' }],
    reviews: [],
    timeline: [],
    comments: [],
    members: {
      'self-hosted-team': [{ login: 'alice' }, { login: 'bob' }],
      'core-team': [{ login: 'alice' }, { login: 'carol' }],
    },
    requestedReviewersCalls: [],
    createdComments: [],
    updatedComments: [],
    ...overrides.state,
  }

  const github = {
    rest: {
      pulls: {
        get: async () => ({ data: state.pr }),
        listFiles: async () => ({ data: state.files }),
        listReviews: async () => ({ data: state.reviews }),
        requestReviewers: async (args) => {
          state.requestedReviewersCalls.push(args)
          if (state.requestReviewersError) throw state.requestReviewersError
          return { data: {} }
        },
      },
      issues: {
        listEventsForTimeline: async () => ({ data: state.timeline }),
        listComments: async () => ({ data: state.comments }),
        createComment: async (args) => {
          state.createdComments.push(args)
          const comment = { id: 100, body: args.body }
          state.comments.push(comment)
          return { data: comment }
        },
        updateComment: async (args) => {
          state.updatedComments.push(args)
          const comment = state.comments.find((c) => c.id === args.comment_id)
          if (comment) comment.body = args.body
          return { data: comment }
        },
      },
      teams: {
        listMembersInOrg: async ({ team_slug }) => ({ data: state.members[team_slug] || [] }),
      },
    },
    paginate: async (method, args) => {
      if (method === github.rest.pulls.listFiles) return state.files
      if (method === github.rest.pulls.listReviews) return state.reviews
      if (method === github.rest.issues.listEventsForTimeline) return state.timeline
      if (method === github.rest.issues.listComments) return state.comments
      if (method === github.rest.teams.listMembersInOrg) return state.members[args.team_slug] || []
      return []
    },
    graphql: async () => ({
      repository: { pullRequests: { pageInfo: { hasNextPage: false, endCursor: null }, nodes: [] } },
      search: { issueCount: 0, pageInfo: { hasNextPage: false, endCursor: null }, nodes: [] },
    }),
    ...overrides,
  }

  return { github, state }
}

function makeContext() {
  return { repo: { owner: 'carto', repo: 'selfhosted' }, payload: { pull_request: { number: 7 } } }
}

test('run assigns a single reviewer covering overlapping teams', async (t) => {
  const workspace = makeWorkspace()
  t.after(() => fs.rmSync(workspace, { recursive: true, force: true }))
  const core = makeCore()
  const { github, state } = makeGithub({
    state: {
      files: [{ filename: '.github/workflows/pr-reviewer-assignment.yaml' }],
      members: {
        'self-hosted-team': [{ login: 'alice' }, { login: 'bob' }],
        'core-team': [{ login: 'alice' }, { login: 'carol' }],
      },
    },
  })

  const result = await run({
    github,
    context: makeContext(),
    core,
    dryRun: false,
    debug: false,
    workspace,
    now: new Date('2026-05-15T12:00:00Z'),
  })

  assert.deepEqual(result.selected.map((s) => s.login), ['alice'])
  assert.equal(state.requestedReviewersCalls.length, 1)
  assert.deepEqual(state.requestedReviewersCalls[0].reviewers, ['alice'])
})

test('run dry-run does not request reviewers and debug comment uses backticks', async (t) => {
  const workspace = makeWorkspace()
  t.after(() => fs.rmSync(workspace, { recursive: true, force: true }))
  const core = makeCore()
  const { github, state } = makeGithub()

  const result = await run({
    github,
    context: makeContext(),
    core,
    dryRun: true,
    debug: true,
    workspace,
    now: new Date('2026-05-15T12:00:00Z'),
  })

  assert.equal(result.dryRun, true)
  assert.equal(state.requestedReviewersCalls.length, 0)
  assert.equal(state.createdComments.length, 1)
  assert.match(state.createdComments[0].body, /`alice`|`bob`/)
  assert.doesNotMatch(state.createdComments[0].body, /@alice|@bob/)
  assert.match(state.createdComments[0].body, new RegExp(COMMENT_MARKER))
})

test('run debug=false posts no comment; debug=true updates sticky comment', async (t) => {
  const workspace = makeWorkspace()
  t.after(() => fs.rmSync(workspace, { recursive: true, force: true }))
  const core = makeCore()
  const { github, state } = makeGithub({
    state: {
      comments: [{ id: 55, body: `${COMMENT_MARKER}\nold` }],
    },
  })

  await run({
    github,
    context: makeContext(),
    core,
    dryRun: true,
    debug: false,
    workspace,
    now: new Date('2026-05-15T12:00:00Z'),
  })
  assert.equal(state.createdComments.length, 0)
  assert.equal(state.updatedComments.length, 0)

  await run({
    github,
    context: makeContext(),
    core,
    dryRun: true,
    debug: true,
    workspace,
    now: new Date('2026-05-15T12:00:00Z'),
  })
  assert.equal(state.createdComments.length, 0)
  assert.equal(state.updatedComments.length, 1)
  assert.equal(state.updatedComments[0].comment_id, 55)
})

test('run skips draft and closed PRs unless ignoreDraft is set', async (t) => {
  const workspace = makeWorkspace()
  t.after(() => fs.rmSync(workspace, { recursive: true, force: true }))
  const core = makeCore()

  const draft = makeGithub({ state: { pr: { number: 7, draft: true, state: 'open', user: { login: 'author' }, requested_reviewers: [] } } })
  const draftResult = await run({ github: draft.github, context: makeContext(), core, workspace, dryRun: false })
  assert.equal(draftResult.skipped, 'not-eligible')
  assert.equal(draft.state.requestedReviewersCalls.length, 0)

  const closed = makeGithub({ state: { pr: { number: 7, draft: false, state: 'closed', user: { login: 'author' }, requested_reviewers: [] } } })
  const closedResult = await run({ github: closed.github, context: makeContext(), core, workspace, dryRun: false })
  assert.equal(closedResult.skipped, 'not-eligible')

  const draftIgnored = makeGithub({ state: { pr: { number: 7, draft: true, state: 'open', user: { login: 'author' }, requested_reviewers: [] } } })
  const ignoredResult = await run({ github: draftIgnored.github, context: makeContext(), core, workspace, dryRun: false, ignoreDraft: true })
  assert.notEqual(ignoredResult.skipped, 'not-eligible')
  assert.equal(draftIgnored.state.requestedReviewersCalls.length, 1)
})

test('run skips busy candidate when in-office candidate exists and falls back when all busy', async (t) => {
  const workspace = makeWorkspace()
  t.after(() => fs.rmSync(workspace, { recursive: true, force: true }))

  const office = makeGithub()
  const officeResult = await run({
    github: office.github,
    context: makeContext(),
    core: makeCore(),
    dryRun: false,
    workspace,
    busyLogins: new Set(['alice']),
    now: new Date('2026-05-15T12:00:00Z'),
  })
  assert.deepEqual(officeResult.selected.map((s) => s.login), ['bob'])

  const busy = makeGithub({
    state: {
      members: { 'self-hosted-team': [{ login: 'alice' }], 'core-team': [{ login: 'alice' }] },
    },
  })
  const busyResult = await run({
    github: busy.github,
    context: makeContext(),
    core: makeCore(),
    dryRun: false,
    workspace,
    busyLogins: new Set(['alice']),
    now: new Date('2026-05-15T12:00:00Z'),
  })
  assert.deepEqual(busyResult.selected.map((s) => s.login), ['alice'])
})

test('run fails open when review load GraphQL throws', async (t) => {
  const workspace = makeWorkspace()
  t.after(() => fs.rmSync(workspace, { recursive: true, force: true }))
  const core = makeCore()
  const { github, state } = makeGithub()
  github.graphql = async () => {
    throw new Error('graphql down')
  }

  const result = await run({
    github,
    context: makeContext(),
    core,
    dryRun: false,
    debug: true,
    workspace,
    now: new Date('2026-05-15T12:00:00Z'),
  })

  assert.equal(result.loadUnavailable, true)
  assert.equal(state.requestedReviewersCalls.length, 1)
  assert.equal(core.messages.warning.some((m) => m.includes('Review load unavailable')), true)
})

test('run catches requestReviewers 422 without throwing', async (t) => {
  const workspace = makeWorkspace()
  t.after(() => fs.rmSync(workspace, { recursive: true, force: true }))
  const core = makeCore()
  const error = new Error('Validation Failed')
  error.status = 422
  const { github, state } = makeGithub({ state: { requestReviewersError: error } })

  const result = await run({
    github,
    context: makeContext(),
    core,
    dryRun: false,
    debug: true,
    workspace,
    now: new Date('2026-05-15T12:00:00Z'),
  })

  assert.equal(state.requestedReviewersCalls.length, 1)
  assert.equal(result.requestError, 'Validation Failed')
  assert.equal(core.messages.warning.some((m) => m.includes('Reviewer request failed')), true)
})

test('run respects draft removal and never re-requests the removed person', async (t) => {
  const workspace = makeWorkspace()
  t.after(() => fs.rmSync(workspace, { recursive: true, force: true }))
  const core = makeCore()
  const { github, state } = makeGithub({
    state: {
      members: { 'self-hosted-team': [{ login: 'alice' }, { login: 'bob' }], 'core-team': [] },
      timeline: [
        { event: 'review_requested', requested_reviewer: { login: 'alice' }, actor: { type: 'User', login: 'maintainer' } },
        { event: 'convert_to_draft', actor: { type: 'User', login: 'author' } },
        { event: 'review_request_removed', requested_reviewer: { login: 'alice' }, actor: { type: 'User', login: 'maintainer' } },
        { event: 'ready_for_review', actor: { type: 'User', login: 'author' } },
      ],
    },
  })

  const result = await run({
    github,
    context: makeContext(),
    core,
    dryRun: false,
    debug: false,
    workspace,
    now: new Date('2026-05-15T12:00:00Z'),
  })

  assert.deepEqual(result.selected.map((s) => s.login), ['bob'])
  assert.deepEqual(state.requestedReviewersCalls[0].reviewers, ['bob'])
})

test('buildComment annotates busy fallback picks and avoids pings in dry-run', () => {
  const body = buildComment({
    selected: [{ login: 'alice', covers: ['@carto/self-hosted-team'], load: 0 }],
    uncoverable: [],
    unitFiles: new Map([['@carto/self-hosted-team', ['chart/values.yaml']]]),
    dryRun: true,
    busySelected: new Set(['alice']),
  })

  assert.match(body, /`alice`/)
  assert.match(body, /_\(marked busy\)_/)
  assert.doesNotMatch(body, /@alice/)
})

test('buildComment backticks unit names so they never @-mention teams', () => {
  const body = buildComment({
    selected: [{ login: 'alice', covers: ['@carto/core-team', '@carto/self-hosted-team'] }],
    uncoverable: ['@carto/core-team'],
    unitFiles: new Map([['@carto/self-hosted-team', ['a']]]),
    dryRun: true,
  })
  assert.doesNotMatch(body, /(^|[^`])@carto\//m)
})

test('run fails open on API errors instead of throwing', async (t) => {
  const workspace = makeWorkspace()
  t.after(() => fs.rmSync(workspace, { recursive: true, force: true }))
  const core = makeCore()
  const { github } = makeGithub()
  github.rest.pulls.get = async () => {
    throw Object.assign(new Error('Forbidden'), { status: 403 })
  }
  const result = await run({ github, context: makeContext(), core, workspace })
  assert.equal(result.skipped, 'api-error')

  const { github: g2 } = makeGithub()
  const base = g2.paginate
  g2.paginate = async (method, args) => {
    if (method === g2.rest.teams.listMembersInOrg) throw Object.assign(new Error('Forbidden'), { status: 403 })
    return base(method, args)
  }
  const r2 = await run({ github: g2, context: makeContext(), core, workspace })
  assert.equal(r2.skipped, 'api-error')
})
