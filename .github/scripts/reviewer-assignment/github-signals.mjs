export const REQUEST_WINDOW_DAYS = 14
export const PENDING_WEIGHT = 0.5

const DAY_MS = 24 * 60 * 60 * 1000
const PAGE_SIZE = 50
const MIN_PAGE_SIZE = 10
const PAGE_ATTEMPTS = 3
const SEARCH_RESULT_CAP = 1000
const SEARCH_SLICE_DAYS = 7
const LOAD_BUDGET_MS = 4 * 60 * 1000
const BUSY_BATCH = 50

const OPEN_PRS_QUERY = `
  query($owner: String!, $repo: String!, $first: Int!, $after: String) {
    repository(owner: $owner, name: $repo) {
      pullRequests(states: OPEN, first: $first, after: $after, orderBy: { field: UPDATED_AT, direction: DESC }) {
        pageInfo { hasNextPage endCursor }
        nodes {
          number
          reviewRequests(first: 100) {
            nodes {
              requestedReviewer {
                __typename
                ... on User { login }
              }
            }
          }
        }
      }
    }
  }
`

const RECENT_PRS_QUERY = `
  query($searchQuery: String!, $first: Int!, $after: String) {
    search(type: ISSUE, query: $searchQuery, first: $first, after: $after) {
      issueCount
      pageInfo { hasNextPage endCursor }
      nodes {
        __typename
        ... on PullRequest {
          number
          timelineItems(itemTypes: [REVIEW_REQUESTED_EVENT, REVIEW_REQUEST_REMOVED_EVENT], last: 100) {
            nodes {
              __typename
              ... on ReviewRequestedEvent {
                createdAt
                actor { __typename login }
                requestedReviewer {
                  __typename
                  ... on User { login }
                }
              }
              ... on ReviewRequestRemovedEvent {
                createdAt
                actor { __typename login }
                requestedReviewer {
                  __typename
                  ... on User { login }
                }
              }
            }
          }
        }
      }
    }
  }
`

export function isTransientGraphqlError(error) {
  if (!error || typeof error !== 'object') return false
  if (typeof error.status === 'number' && error.status >= 500) return true
  if (Array.isArray(error.errors) && error.errors.length > 0) {
    return error.errors.every((e) => !e?.type)
  }
  return false
}

function defaultSleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms))
}

async function paginateGraphql(github, query, variables, connectionOf, { sleep = defaultSleep, deadline = Infinity } = {}) {
  const nodes = []
  let after = null
  let first = variables.first ?? PAGE_SIZE

  while (true) {
    if (Date.now() >= deadline) break
    let attempt = 0
    let page
    while (true) {
      attempt++
      try {
        page = await github.graphql(query, { ...variables, first, after })
        break
      } catch (error) {
        if (!isTransientGraphqlError(error) || attempt >= PAGE_ATTEMPTS) throw error
        first = Math.max(MIN_PAGE_SIZE, Math.floor(first / 2))
        await sleep(1000 * 2 ** (attempt - 1))
        if (Date.now() >= deadline) return { nodes, truncated: true }
      }
    }

    const connection = connectionOf(page)
    const pageNodes = connection?.nodes || []
    nodes.push(...pageNodes)

    const pageInfo = connection?.pageInfo
    if (!pageInfo?.hasNextPage || !pageInfo?.endCursor) {
      return { nodes, truncated: false, connection }
    }
    after = pageInfo.endCursor
  }

  return { nodes, truncated: true }
}

export function pendingLoad(prs) {
  const load = {}
  for (const pr of prs || []) {
    for (const node of pr?.reviewRequests?.nodes || []) {
      const login = node?.requestedReviewer?.login
      if (!login) continue
      load[login] = (load[login] || 0) + 1
    }
  }
  return load
}

export function requestedCounts(prs, { since }) {
  const counts = {}
  const sinceMs = since.getTime()

  for (const pr of prs || []) {
    const latestByLogin = new Map()
    for (const item of pr?.timelineItems?.nodes || []) {
      const login = item?.requestedReviewer?.login
      if (!login) continue
      const type = item.__typename
      if (type !== 'ReviewRequestedEvent' && type !== 'ReviewRequestRemovedEvent') continue
      const createdAt = Date.parse(item.createdAt)
      if (Number.isNaN(createdAt)) continue
      const prev = latestByLogin.get(login)
      if (!prev || createdAt >= prev.createdAt) {
        latestByLogin.set(login, { type, createdAt })
      }
    }

    for (const [login, event] of latestByLogin) {
      if (event.type === 'ReviewRequestRemovedEvent') continue
      if (event.createdAt < sinceMs) continue
      counts[login] = (counts[login] || 0) + 1
    }
  }

  return counts
}

function searchTimestamp(date) {
  return date.toISOString().replace(/\.\d{3}Z$/, 'Z')
}

export async function fetchReviewLoad(
  github,
  { owner, repo, now = new Date(), sleep = defaultSleep, budgetMs = LOAD_BUDGET_MS } = {}
) {
  const since = new Date(now.getTime() - REQUEST_WINDOW_DAYS * DAY_MS)
  const deadline = Date.now() + budgetMs
  const breakdown = {}
  let searchTruncated = false

  const openResult = await paginateGraphql(
    github,
    OPEN_PRS_QUERY,
    { owner, repo, first: PAGE_SIZE },
    (data) => data?.repository?.pullRequests,
    { sleep, deadline }
  )

  const pending = pendingLoad(openResult.nodes)
  for (const [login, count] of Object.entries(pending)) {
    breakdown[login] = { requested: 0, pending: count }
  }

  const seen = new Set()
  const recentPrs = []
  for (let startMs = since.getTime(); startMs < now.getTime(); startMs += SEARCH_SLICE_DAYS * DAY_MS) {
    if (Date.now() >= deadline) {
      searchTruncated = true
      break
    }
    const endMs = Math.min(startMs + SEARCH_SLICE_DAYS * DAY_MS, now.getTime())
    const start = new Date(startMs)
    const end = new Date(endMs)
    const updatedRange =
      endMs >= now.getTime()
        ? `updated:>=${searchTimestamp(start)}`
        : `updated:${searchTimestamp(start)}..${searchTimestamp(end)}`
    const searchQuery = `repo:${owner}/${repo} is:pr ${updatedRange}`

    const searchResult = await paginateGraphql(
      github,
      RECENT_PRS_QUERY,
      { searchQuery, first: PAGE_SIZE },
      (data) => data?.search,
      { sleep, deadline }
    )

    const connection = searchResult.connection
    if (connection?.issueCount > SEARCH_RESULT_CAP) {
      searchTruncated = true
    }

    for (const node of searchResult.nodes || []) {
      if (node?.__typename !== 'PullRequest') continue
      if (seen.has(node.number)) continue
      seen.add(node.number)
      recentPrs.push(node)
    }

    if (searchResult.truncated) searchTruncated = true
  }

  const requested = requestedCounts(recentPrs, { since })
  for (const [login, count] of Object.entries(requested)) {
    breakdown[login] = breakdown[login] || { requested: 0, pending: 0 }
    breakdown[login].requested = count
  }

  const load = {}
  for (const [login, entry] of Object.entries(breakdown)) {
    load[login] = Math.round((entry.requested + PENDING_WEIGHT * entry.pending) * 100) / 100
  }

  return { load, breakdown, searchTruncated }
}

export async function fetchBusyLogins(github, logins, { log = () => {}, warn = log } = {}) {
  const unique = [...new Set((logins || []).filter((login) => login && !login.endsWith('[bot]')))]
  const busy = new Set()
  if (unique.length === 0) return busy

  for (let i = 0; i < unique.length; i += BUSY_BATCH) {
    const batch = unique.slice(i, i + BUSY_BATCH)
    const varDecls = batch.map((_, index) => `$l${index}: String!`).join(', ')
    const fields = batch
      .map((_, index) => `u${index}: user(login: $l${index}) { login status { indicatesLimitedAvailability } }`)
      .join('\n')
    const query = `query(${varDecls}) { ${fields} }`
    const variables = Object.fromEntries(batch.map((login, index) => [`l${index}`, login]))

    let data
    try {
      data = await github.graphql(query, variables)
    } catch (error) {
      const partial = error?.data
      if (partial && typeof partial === 'object') {
        data = partial
        warn(`Busy status query returned a partial GraphQL error; using available data: ${error.message}`)
      } else {
        warn(`Busy status query failed; assuming not busy: ${error.message}`)
        continue
      }
    }

    for (let index = 0; index < batch.length; index++) {
      const user = data?.[`u${index}`]
      if (user?.status?.indicatesLimitedAvailability) {
        busy.add(batch[index])
      }
    }
  }

  if (busy.size > 0) {
    log(`Busy on GitHub (${busy.size}): ${[...busy].sort().join(', ')}`)
  }
  return busy
}
