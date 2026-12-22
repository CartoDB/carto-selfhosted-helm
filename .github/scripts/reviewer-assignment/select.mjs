function mulberry32(seed) {
  let t = seed >>> 0
  return function next() {
    t += 0x6d2b79f5
    let x = Math.imul(t ^ (t >>> 15), t | 1)
    x ^= x + Math.imul(x ^ (x >>> 7), x | 61)
    return ((x ^ (x >>> 14)) >>> 0) / 4294967296
  }
}

export function selectReviewers({ units, candidates, load = {}, lambda = 0.25, seed = 1 }) {
  const pool = [...new Set(candidates)].sort()
  const uncovered = new Set(units.keys())
  const selected = []
  const rng = mulberry32(seed)

  while (uncovered.size > 0) {
    const scored = []
    for (const login of pool) {
      if (selected.some((s) => s.login === login)) continue
      const covers = [...uncovered].filter((unit) => units.get(unit)?.has(login))
      if (covers.length === 0) continue
      const score = covers.length - lambda * (load[login] || 0)
      scored.push({ login, covers, score, load: load[login] || 0 })
    }
    if (scored.length === 0) break

    const bestScore = Math.max(...scored.map((s) => s.score))
    const shortlist = scored.filter((s) => s.score >= bestScore - lambda - 1e-9)
    const pick = shortlist[Math.floor(rng() * shortlist.length)]
    selected.push({ login: pick.login, covers: pick.covers, load: pick.load })
    for (const unit of pick.covers) uncovered.delete(unit)
  }

  return { selected: dropRedundant(selected, units), uncoverable: [...uncovered] }
}

// A greedy pick can be made redundant by a later one that covers the same units
// as part of a wider cover; keep the request count minimal.
function dropRedundant(selected, units) {
  const kept = [...selected]
  for (let i = 0; i < kept.length; ) {
    const later = kept.slice(i + 1)
    const owner = (unit) => later.find((s) => units.get(unit)?.has(s.login))
    if (kept[i].covers.every(owner)) {
      for (const unit of kept[i].covers) owner(unit).covers.push(unit)
      kept.splice(i, 1)
    } else {
      i++
    }
  }
  return kept
}

export function latestRequestEvents(timeline) {
  const latest = new Map()
  for (const entry of timeline || []) {
    const login = entry?.requested_reviewer?.login
    if (!login) continue
    if (entry.event !== 'review_requested' && entry.event !== 'review_request_removed') continue
    latest.set(login, entry)
  }
  return latest
}

export function removedWhileDraft(timeline, draft = false) {
  let isDraft = draft
  for (const entry of timeline || []) {
    if (entry.event === 'convert_to_draft' || entry.event === 'ready_for_review') {
      isDraft = entry.event === 'ready_for_review'
      break
    }
  }

  const draftRemovalEvents = new Set()
  for (const entry of timeline || []) {
    if (entry.event === 'convert_to_draft') isDraft = true
    if (entry.event === 'ready_for_review') isDraft = false
    if (entry.event === 'review_request_removed' && isDraft) {
      const login = entry?.requested_reviewer?.login
      if (login) draftRemovalEvents.add(entry)
    }
  }

  const removed = new Set()
  for (const [login, event] of latestRequestEvents(timeline)) {
    if (event.event !== 'review_request_removed') continue
    if (event.actor?.type === 'Bot') continue
    if (draftRemovalEvents.has(event)) removed.add(login)
  }
  return removed
}

export function coveringLogins({ requestedReviewers = [], reviews = [], timeline = [] }) {
  const covering = new Set()

  for (const reviewer of requestedReviewers || []) {
    if (reviewer?.login) covering.add(reviewer.login)
  }

  for (const review of reviews || []) {
    const login = review?.user?.login
    if (!login) continue
    if (review.state === 'APPROVED' || review.state === 'CHANGES_REQUESTED') {
      covering.add(login)
    }
  }

  for (const [login, event] of latestRequestEvents(timeline)) {
    if (event.event === 'review_requested' || event.actor?.type !== 'Bot') {
      covering.add(login)
    }
  }

  return covering
}
