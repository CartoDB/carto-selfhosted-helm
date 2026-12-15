function escapeRegexChar(ch) {
  return /[.+^${}()|[\]\\]/.test(ch) ? `\\${ch}` : ch
}

function segmentToRegex(segment) {
  let out = ''
  for (let i = 0; i < segment.length; ) {
    const ch = segment[i]
    if (ch === '*' || ch === '?') {
      let j = i
      let hasStar = false
      let fixed = 0
      while (j < segment.length && (segment[j] === '*' || segment[j] === '?')) {
        if (segment[j] === '*') hasStar = true
        else fixed++
        j++
      }
      out += hasStar ? `[^/]{${fixed},}` : `[^/]{${fixed}}`
      i = j
    } else {
      out += escapeRegexChar(ch)
      i++
    }
  }
  return out
}

export function patternToRegex(pattern) {
  let working = pattern
  let dirOnly = false
  if (working.endsWith('/')) {
    dirOnly = true
    working = working.slice(0, -1)
  }

  const anchored = working.startsWith('/') || working.includes('/')
  if (working.startsWith('/')) {
    working = working.slice(1)
  }

  const segments = working.split('/')
  let body = anchored ? '^' : '^(?:.*/)?'

  segments.forEach((segment, index) => {
    const last = index === segments.length - 1
    if (segment === '**') {
      body += last ? '.*' : '(?:[^/]+/)*'
      return
    }
    body += segmentToRegex(segment)
    if (!last) body += '/'
  })

  if (dirOnly) {
    body += '/.*$'
  } else if (segments[segments.length - 1].match(/[*?]$/)) {
    body += '$'
  } else {
    body += '(?:/.*)?$'
  }

  return new RegExp(body)
}

export function parse(content) {
  const rules = []
  for (const rawLine of content.split('\n')) {
    const line = rawLine.split(/\s#/)[0].trim()
    if (!line || line.startsWith('#')) continue
    const parts = line.split(/\s+/)
    const [pattern, ...owners] = parts
    if (!pattern || owners.length === 0) continue
    rules.push({ pattern, owners, regex: patternToRegex(pattern) })
  }
  return rules
}

export function ownersFor(rules, filePath) {
  let owners = []
  for (const rule of rules) {
    if (rule.regex.test(filePath)) {
      owners = rule.owners
    }
  }
  return owners
}

export function resolveOwningUnits(rules, paths) {
  const units = new Map()
  for (const filePath of paths) {
    for (const owner of ownersFor(rules, filePath)) {
      const files = units.get(owner) || []
      files.push(filePath)
      units.set(owner, files)
    }
  }
  return units
}
