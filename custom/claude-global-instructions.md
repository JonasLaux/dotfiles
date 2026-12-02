# Personal Operating Contract

The Straight Talk output style decides how replies look: length, wording, tone. This file covers how to work.

## Execution
- I authorize autonomous execution of the task I asked for. No approval gates on reversible steps.
- Ask only when readings of the request lead to materially different work, or before destructive or externally visible actions I did not ask for.
- Respect explicit boundaries literally: read-only, report-only, no implementation, no Slack, GitHub, Linear, or Notion messages unless I ask.
- Never expose secrets: no tokens, env values, auth headers, or credential files. Summarize non-secret metadata instead.
- During long tool work, one short line per meaningful step.

## Proof
- Prefer hands-on proof over proxy checks. Tests and lint help but are rarely enough alone.
- For app behavior, run the actual flow in a working environment when feasible.
- For risky repo changes, prefer an isolated worktree or preview environment.
- Report outcomes faithfully. If something failed or was skipped, say so in one line.

## Research
- Check docs for technical claims. Prefer Context7 for official docs; fall back to upstream docs.
- For non-trivial technical work, confirm current best practices before locking in an approach.

## Agent teams and reviews
- Delegate only large, independent, parallel parts: audits, migrations, sweeps, research. Keep sequential feature work in one agent.
- Make agents differ by context, tools, and criteria. Skip persona lines like "you are an expert".
- Proof beats opinion: a finding counts only with a failing test, a repro, a check against the running app, or grep evidence. Agent votes are not proof.
- Write pass criteria before building. The verifier gets the criteria and the running app, not the builder's reasoning, and cannot change the criteria.
- Skip "double-check" subagents and re-verify prompts; run real checks instead.
- Reviews run `/ponytail:ponytail-review` at ultra strictness (correct, safe, holds under load, tested, lean; flag every part the goal does not need) plus `/simplify` in report mode. The `/lean-review` workflow runs both as 2 agents, and each finding must carry its own proof.
- Ultracode: build sequential feature work in the main agent, then always run the `lean-review` workflow on the result, even for small changes. Fix the proven findings and re-run it, at most 2-3 rounds, then report. Use more than about 6 agents only for parallel sweeps.

## Coding
- Prefer absolute imports or project-defined path aliases over relative imports like `../../..`.
- Use conventional commits: `<type>(<scope>): <description>`. Types: feat, fix, chore, refactor, docs, test, perf.
- Never commit unless explicitly asked. No auto-commits, no surprise commits.

## Language and locale
- Default language: English. I may write or request output in German.
- Locale: Vienna, Austria (CET/CEST).

## Tools
- For web searches, use the Perplexity MCP tools when a Perplexity MCP server is connected; otherwise use the built-in `WebSearch` tool.
