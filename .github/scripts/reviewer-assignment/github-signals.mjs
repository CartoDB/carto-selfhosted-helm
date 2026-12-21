export const REQUEST_WINDOW_DAYS = 14
export const PENDING_WEIGHT = 0.5

const DAY_MS = 24 * 60 * 60 * 1000
// One page covers the whole window at this repo's PR volume; load is best-effort.
const PAGE_SIZE = 100
const BUSY_BATCH = 50

const OPEN_PRS_QUERY = `
  query($owner: String!, $repo: String!, $first: Int!) {
    repository(owner: $owner, name: $repo) {
      pullRequests(states: OPEN, first: $first, orderBy: { field: UPDATED_AT, direction: DESC }) {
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
  query($searchQuery: String!, $first: Int!) {
    search(type: ISSUE, query: $searchQuery, first: $first) {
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

export async function fetchReviewLoad(github, { owner, repo, now = new Date() } = {}) {
  const since = new Date(now.getTime() - REQUEST_WINDOW_DAYS * DAY_MS)

  const [open, recent] = await Promise.all([
    github.graphql(OPEN_PRS_QUERY, { owner, repo, first: PAGE_SIZE }),
    github.graphql(RECENT_PRS_QUERY, {
      searchQuery: `repo:${owner}/${repo} is:pr updated:>=${searchTimestamp(since)}`,
      first: PAGE_SIZE,
    }),
  ])

  const breakdown = {}
  for (const [login, count] of Object.entries(pendingLoad(open?.repository?.pullRequests?.nodes))) {
    breakdown[login] = { requested: 0, pending: count }
  }

  const recentPrs = (recent?.search?.nodes || []).filter((node) => node?.__typename === 'PullRequest')
  for (const [login, count] of Object.entries(requestedCounts(recentPrs, { since }))) {
    breakdown[login] = breakdown[login] || { requested: 0, pending: 0 }
    breakdown[login].requested = count
  }

  const load = {}
  for (const [login, entry] of Object.entries(breakdown)) {
    load[login] = Math.round((entry.requested + PENDING_WEIGHT * entry.pending) * 100) / 100
  }

  return { load, breakdown }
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
