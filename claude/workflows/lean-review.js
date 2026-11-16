export const meta = {
  name: 'lean-review',
  description: 'Review a change with ponytail-review (ultra) and simplify; every finding must carry its own proof',
  whenToUse: 'Reviewing a diff, branch, commit or PR. Args: a target string like "PR 123" or "uncommitted", or {repo, target, goal}.',
  phases: [
    { title: 'Review', detail: 'ponytail-review ultra + simplify, each proves its findings' },
    { title: 'Prove', detail: 'only for findings that came back without evidence' },
  ],
}

const MAX_PER_LENS = 8
const input = typeof args === 'string' ? { target: args } : args || {}
const repoLine = input.repo ? `Work in the repository at ${input.repo} (cd there first).` : 'Work in the current repository.'
const target =
  input.target ||
  'uncommitted changes if any, otherwise the commits on this branch since its merge-base with the default branch'
let agentsUsed = 0
const run = (prompt, opts) => {
  agentsUsed++
  return agent(prompt, opts)
}

const PROOF_KINDS = ['failing_test', 'repro', 'grep', 'trace', 'none']
const FINDINGS = {
  type: 'object',
  properties: {
    skill_loaded: { type: 'boolean' },
    diff_command: { type: 'string' },
    goal: { type: 'string' },
    findings: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          title: { type: 'string' },
          file: { type: 'string' },
          line: { type: 'integer' },
          severity: { enum: ['must', 'should', 'nice'] },
          kind: { enum: ['bug', 'risk', 'scale', 'test', 'perf', 'lean'] },
          case: { type: 'string', description: 'concrete input or situation and the wrong result; for lean, what to delete or reuse and where' },
          fix: { type: 'string', description: 'smallest fix, exact replacement when short' },
          proof_kind: { enum: PROOF_KINDS },
          evidence: { type: 'string', description: 'command run and key output lines, or file:line facts; empty if none' },
        },
        required: ['title', 'file', 'line', 'severity', 'kind', 'case', 'fix', 'proof_kind', 'evidence'],
      },
    },
  },
  required: ['skill_loaded', 'diff_command', 'goal', 'findings'],
}
const PROOF = {
  type: 'object',
  properties: {
    results: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          index: { type: 'integer' },
          status: { enum: ['proven', 'refuted', 'unproven'] },
          proof_kind: { enum: PROOF_KINDS },
          evidence: { type: 'string' },
        },
        required: ['index', 'status', 'proof_kind', 'evidence'],
      },
    },
  },
  required: ['results'],
}

const common = `${repoLine}
Change under review: ${target}. Pin the exact git diff command first and return it as diff_command, with the stated goal from the PR description or commit messages${input.goal ? ` (given: ${input.goal})` : ''}.
Read the diff, then the code it touches: callers of changed functions (also files outside the diff), the functions it calls, the tests, the README for expected load. Report only problems this change introduces or exposes.
Prove every finding before you report it: run a small repro or failing test in a temp dir outside the repository (mktemp -d) that loads the repository code by absolute path, or show grep or file:line evidence. Use proof_kind=trace only when a runnable repro is impractical. Drop findings you cannot prove.
A lean finding must name a concrete cost: lines that can go, a duplicate of existing code, dead code, or real slowness. A choice between two fine designs is not a finding. No style taste, no "consider".
Never create, edit or leave files inside the repository.`

const LENSES = [
  {
    key: 'ponytail',
    prompt: `Use the Skill tool to load \`ponytail:ponytail-review\` and follow it on this change: correct, safe, holds under load, tested, fast, lean. Ultra strictness: also question the change itself and flag every part the stated goal does not need. Set skill_loaded=true only if the skill loaded; otherwise apply the same checklist yourself.`,
  },
  {
    key: 'simplify',
    prompt: `Use the Skill tool to load \`simplify\` and run its review on this change: reuse of existing code, simplification, efficiency, altitude. Skip correctness bugs; another reviewer covers them. Report mode only: do not apply fixes, even if the skill says to. Put the exact replacement in \`fix\`. Set skill_loaded=true only if the skill loaded; otherwise do the same review yourself.`,
  },
]
const rank = { must: 0, should: 1, nice: 2 }

phase('Review')
const reviews = await parallel(
  LENSES.map(lens => () =>
    run(`${common}\n\n${lens.prompt}`, { label: `review:${lens.key}`, phase: 'Review', schema: FINDINGS }).then(r => r && { lens: lens.key, ...r }),
  ),
)
const done = reviews.filter(Boolean)
if (!done.length) return { error: 'both reviewers failed' }

const all = done.flatMap(r => {
  const sorted = [...r.findings].sort((a, b) => rank[a.severity] - rank[b.severity])
  if (sorted.length > MAX_PER_LENS) log(`${r.lens}: kept top ${MAX_PER_LENS} of ${sorted.length} findings`)
  return sorted.slice(0, MAX_PER_LENS).map(f => ({ ...f, lens: r.lens, status: f.proof_kind === 'none' || !f.evidence ? 'unproven' : 'proven' }))
})

const pending = all.filter(f => f.status === 'unproven')
if (pending.length) {
  phase('Prove')
  const proof = await run(
    `${repoLine}
Change under review: \`${done[0].diff_command}\`.
These findings came back without evidence. Prove or refute each one with real evidence, not opinion: a failing test or repro script in a temp dir outside the repository (mktemp -d) that loads the repository code by absolute path, or grep and file:line facts for lean findings. refuted = the evidence shows it is wrong; unproven = you could not show it either way. Never create, edit or leave files inside the repository.
${JSON.stringify(pending.map((f, index) => ({ index, title: f.title, file: f.file, line: f.line, kind: f.kind, case: f.case })), null, 2)}`,
    { label: 'prove', phase: 'Prove', schema: PROOF },
  )
  pending.forEach((f, index) => {
    const p = proof && proof.results.find(r => r.index === index)
    if (p) Object.assign(f, { status: p.status, proof_kind: p.proof_kind, evidence: p.evidence })
  })
}

const merged = []
for (const f of all.filter(x => x.status === 'proven').sort((a, b) => rank[a.severity] - rank[b.severity])) {
  const dup = merged.find(m => m.file === f.file && Math.abs(m.line - f.line) <= 1 && (m.kind === 'lean') === (f.kind === 'lean'))
  if (dup) dup.also_found_by = [...(dup.also_found_by || []), f.lens]
  else merged.push(f)
}
const findings = merged.map((f, i) => ({ n: i + 1, ...f }))
const musts = findings.filter(f => f.severity === 'must').map(f => f.n)
const dropped = all.filter(f => f.status !== 'proven').map(f => `${f.lens} (${f.status}): ${f.title}`)
if (dropped.length) log(`dropped ${dropped.length} findings without proof`)

return {
  scope: { diff_command: done[0].diff_command, goal: done[0].goal },
  skills: Object.fromEntries(LENSES.map(l => {
    const r = done.find(d => d.lens === l.key)
    return [l.key, !r ? 'failed' : r.skill_loaded ? 'loaded' : 'not loaded']
  })),
  findings,
  dropped,
  stats: { agents: agentsUsed, dropped: dropped.length },
  verdict: musts.length ? `Fix ${musts.join(', ')} first.` : 'Ship.',
}
