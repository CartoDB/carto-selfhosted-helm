import fs from 'node:fs'
import path from 'node:path'

import { parse, resolveOwningUnits } from './codeowners.mjs'
import { fetchBusyLogins, fetchReviewLoad } from './github-signals.mjs'
import { coveringLogins, removedWhileDraft, selectReviewers } from './select.mjs'

export const COMMENT_MARKER = '<!-- pr-reviewer-assignment -->'
export const LAMBDA = 0.25
export const CODEOWNERS_PATH = '.github/CODEOWNERS'

function formatLogin(login, dryRun) {
  return dryRun ? `\`${login}\`` : `@${login}`
}

export function buildComment({
  selected = [],
  uncoverable = [],
  unitFiles = new Map(),
  dryRun = true,
  loadUnavailable = false,
  searchTruncated = false,
  busySelected = new Set(),
  requestError = null,
}) {
  const lines = [COMMENT_MARKER, '## Reviewer assignment', '']

  if (selected.length === 0 && uncoverable.length === 0) {
    lines.push('No reviewers needed.')
    return lines.join('\n')
  }

  if (selected.length > 0) {
    lines.push(dryRun ? 'Proposed reviewers (dry run):' : 'Requested reviewers:')
    for (const pick of selected) {
      const covers = pick.covers.map((unit) => `\`${unit}\``).join(', ')
      const busyNote = busySelected.has(pick.login) ? ' _(marked busy)_' : ''
      lines.push(`- ${formatLogin(pick.login, dryRun)} — covers ${covers}${busyNote}`)
    }
    lines.push('')
  }

  if (uncoverable.length > 0) {
    lines.push('Uncovered units (no eligible reviewer found):')
    for (const unit of uncoverable) {
      lines.push(`- \`${unit}\``)
    }
    lines.push('')
  }

  if (unitFiles.size > 0) {
    lines.push('<details><summary>Owning units</summary>', '')
    for (const [owner, files] of unitFiles) {
      lines.push(`- \`${owner}\`: ${files.length} file(s)`)
    }
    lines.push('', '</details>', '')
  }

  if (loadUnavailable) {
    lines.push('_Review load unavailable; assignment used coverage only._', '')
  }
  if (searchTruncated) {
    lines.push('_Recent review search was truncated; load may be incomplete._', '')
  }
  if (requestError) {
    lines.push(`_Reviewer request failed: ${requestError}_`, '')
  }

  return lines.join('\n').trimEnd() + '\n'
}

async function upsertComment(github, { owner, repo, issueNumber, body, existing }) {
  let target = existing
  if (target === undefined) {
    const comments = await github.paginate(github.rest.issues.listComments, {
      owner,
      repo,
      issue_number: issueNumber,
      per_page: 100,
    })
    target = comments.find((comment) => comment?.body?.includes(COMMENT_MARKER))
  }

  if (target) {
    await github.rest.issues.updateComment({
      owner,
      repo,
      comment_id: target.id,
      body,
    })
    return { action: 'updated', id: target.id }
  }

  const created = await github.rest.issues.createComment({
    owner,
    repo,
    issue_number: issueNumber,
    body,
  })
  return { action: 'created', id: created.data?.id }
}

async function fetchUnitMembers(github, owner, unit) {
  if (unit.startsWith(`@${owner}/`)) {
    const teamSlug = unit.slice(owner.length + 2)
    const members = await github.paginate(github.rest.teams.listMembersInOrg, {
      org: owner,
      team_slug: teamSlug,
      per_page: 100,
    })
    return new Set(members.map((member) => member.login).filter(Boolean))
  }

  if (unit.startsWith('@') && !unit.includes('/')) {
    return new Set([unit.slice(1)])
  }

  return new Set()
}

async function assign({
  github,
  context,
  core,
  dryRun = true,
  debug = false,
  prNumber,
  ignoreDraft = false,
  workspace = process.env.GITHUB_WORKSPACE || process.cwd(),
  busyLogins,
  now = new Date(),
  loadRetrySleep,
}) {
  const owner = context.repo.owner
  const repo = context.repo.repo
  const pullNumber = prNumber || context.payload.pull_request?.number
  if (!pullNumber) {
    core.info('No pull request number available; skipping.')
    return { skipped: 'no-pr' }
  }

  const { data: pr } = await github.rest.pulls.get({
    owner,
    repo,
    pull_number: pullNumber,
  })

  if ((pr.draft && !ignoreDraft) || pr.state !== 'open') {
    core.info(`Skipping PR #${pr.number}: draft=${pr.draft} state=${pr.state}`)
    return { skipped: 'not-eligible' }
  }

  const codeownersPath = path.join(workspace, CODEOWNERS_PATH)
  if (!fs.existsSync(codeownersPath)) {
    core.warning(`${CODEOWNERS_PATH} not found at ${codeownersPath}; skipping.`)
    return { skipped: 'missing-codeowners' }
  }

  const codeownersContent = fs.readFileSync(codeownersPath, 'utf8')
  const files = await github.paginate(github.rest.pulls.listFiles, {
    owner,
    repo,
    pull_number: pr.number,
    per_page: 100,
  })
  const changedPaths = files.map((file) => file.filename).filter(Boolean)
  const unitFiles = resolveOwningUnits(parse(codeownersContent), changedPaths)

  if (unitFiles.size === 0) {
    core.info('No CODEOWNERS matches for changed files; skipping.')
    return { skipped: 'no-units' }
  }

  const unitMembers = new Map()
  for (const unit of unitFiles.keys()) {
    unitMembers.set(unit, await fetchUnitMembers(github, owner, unit))
  }

  const reviews = await github.paginate(github.rest.pulls.listReviews, {
    owner,
    repo,
    pull_number: pr.number,
    per_page: 100,
  })
  const timeline = await github.paginate(github.rest.issues.listEventsForTimeline, {
    owner,
    repo,
    issue_number: pr.number,
    per_page: 100,
  })

  const covering = coveringLogins({
    requestedReviewers: pr.requested_reviewers || [],
    reviews,
    timeline,
  })
  const live = coveringLogins({
    requestedReviewers: pr.requested_reviewers || [],
    reviews,
  })
  const draftRemoved = removedWhileDraft(timeline, pr.draft)
  const slotCovering = new Set([...covering].filter((member) => live.has(member) || !draftRemoved.has(member)))

  let existingComment
  if (debug) {
    const comments = await github.paginate(github.rest.issues.listComments, {
      owner,
      repo,
      issue_number: pr.number,
      per_page: 100,
    })
    existingComment = comments.find((comment) => comment?.body?.includes(COMMENT_MARKER))
  }

  const uncoveredUnits = new Map()
  for (const [unit, members] of unitMembers) {
    const covered = [...members].some((member) => slotCovering.has(member))
    if (!covered) uncoveredUnits.set(unit, members)
  }

  if (uncoveredUnits.size === 0) {
    core.info('All owning units are already covered.')
    if (debug && existingComment) {
      const body = buildComment({
        selected: [],
        uncoverable: [],
        unitFiles,
        dryRun,
      })
      await github.rest.issues.updateComment({
        owner,
        repo,
        comment_id: existingComment.id,
        body,
      })
    }
    return { skipped: 'already-covered' }
  }

  const eligible = new Set()
  for (const members of uncoveredUnits.values()) {
    for (const member of members) {
      if (member === pr.user?.login) continue
      if (covering.has(member)) continue
      eligible.add(member)
    }
  }

  let busy = busyLogins
  if (!(busy instanceof Set)) {
    busy = await fetchBusyLogins(github, [...eligible], {
      log: (message) => core.info(message),
      warn: (message) => core.warning(message),
    })
  }

  const available = new Set([...eligible].filter((login) => !busy.has(login)))
  const busyCandidates = new Set([...eligible].filter((login) => busy.has(login)))

  let load = {}
  let loadUnavailable = false
  let searchTruncated = false
  try {
    const loadResult = await fetchReviewLoad(github, {
      owner,
      repo,
      now,
      sleep: loadRetrySleep,
    })
    load = loadResult.load || {}
    searchTruncated = Boolean(loadResult.searchTruncated)
  } catch (error) {
    loadUnavailable = true
    core.warning(`Review load unavailable; continuing with coverage only: ${error.message}`)
  }

  const { selected, uncoverable } = selectReviewers({
    units: uncoveredUnits,
    candidates: available,
    load,
    lambda: LAMBDA,
    seed: pr.number,
  })

  const busySelected = new Set()
  if (uncoverable.length > 0 && busyCandidates.size > 0) {
    const remaining = new Map(uncoverable.map((unit) => [unit, uncoveredUnits.get(unit)]))
    const fallback = selectReviewers({
      units: remaining,
      candidates: busyCandidates,
      load,
      lambda: LAMBDA,
      seed: pr.number,
    })
    for (const pick of fallback.selected) {
      selected.push(pick)
      busySelected.add(pick.login)
    }
    uncoverable.splice(0, uncoverable.length, ...fallback.uncoverable)
  }

  let requestError = null
  if (!dryRun && selected.length > 0) {
    try {
      await github.rest.pulls.requestReviewers({
        owner,
        repo,
        pull_number: pr.number,
        reviewers: selected.map((pick) => pick.login),
      })
    } catch (error) {
      requestError = error.message
      core.warning(`Reviewer request failed: ${error.message}`)
    }
  }

  if (debug) {
    const body = buildComment({
      selected,
      uncoverable,
      unitFiles,
      dryRun,
      loadUnavailable,
      searchTruncated,
      busySelected,
      requestError,
    })
    await upsertComment(github, {
      owner,
      repo,
      issueNumber: pr.number,
      existing: existingComment,
      body,
    })
  }

  core.info(
    `Reviewer assignment: selected=${selected.map((s) => s.login).join(',') || 'none'} uncoverable=${uncoverable.join(',') || 'none'} dryRun=${dryRun}`
  )

  return {
    selected,
    uncoverable,
    dryRun,
    loadUnavailable,
    searchTruncated,
    requestError,
  }
}

// A GitHub API failure (for example a missing Members: read permission) must not put a red check on the PR.
export async function run(options) {
  try {
    return await assign(options)
  } catch (error) {
    if (!Number.isInteger(error?.status)) throw error
    options.core.warning(`Reviewer assignment skipped after GitHub API error ${error.status}: ${error.message}`)
    return { skipped: 'api-error' }
  }
}
