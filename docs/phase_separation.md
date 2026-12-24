# Phase Separation: Content (A) -> Form (B)

This document describes how cephalo separates content work from formatting work into two distinct phases, and why this separation matters.

---

## The problem

In a long writing project (bachelor or master thesis), three categories of revisions accumulate over time:

1. **Content revisions** — improving claims, adding sources, sharpening arguments
2. **Format revisions** — adjusting citation format, page layout, bibliography entries
3. **Mixed revisions** — fixing both at once, often introducing new issues

The third category is the most expensive. When the writer-agent (a capable, costly model) is invoked for what turns out to be a comma fix, you pay top model rates for trivial work. When the writer is invoked for content but accidentally re-formats existing prose, you create new format issues.

---

## The solution: phase separation

cephalo splits the project lifecycle into two distinct phases:

### Phase A: Content

- **Active agents:** writer-agent (capable model), source-verifier (capable model), research-agent, orchestrator
- **Script:** `scripts/verbatim_check.py`, run by the orchestrator before each chapter verification: a content check, which counts the verbatim word runs the source-verifier rates in step 8
- **Goal:** content-stable chapters
- **Last step:** the source-verifier's final check of the whole work, across all chapters (criterion 7 below)
- **Start condition:** no open `❓ [content]` items in `styleguide.md` (voice, evaluative wording, citation wording, length); `❓ [format]` items may stay open until the A → B transition
- **Iterations:** typically 30-50 per project
- **Format-verifier role:** flag only critical format errors that would mask content issues; defer the rest

### Phase B: Form

- **Active agents:** format-verifier (fast model), orchestrator, build scripts
- **Goal:** format-compliant final document
- **Iterations:** typically many small passes
- **Writer-agent role:** deactivated; activated only for genuine content corrections that surface during formatting

---

## Why this matters

### Cost reduction

Format work uses fast (cheap) models exclusively, provided Phase B really runs on a fast model (see the next paragraph). A fast model costs a fraction of a capable one; how much this saves on a whole thesis has not been measured. In four long-form trial runs of the versions up to 1.4.12, with one short chapter and one or two format rounds each, the chat with the format rounds cost about 2 USD on Sonnet at list prices, 5 to 8 percent of the run. The submission chat cost between 1 and 5 USD: in those runs the source-verifier's final check still ran there, on the capable model, and where it found something, a revision and a new round followed. Together the two chats were 10 to 21 percent of the run. That check now runs before the transition (criterion 7 below), so its cost and that of a revision it prompts fall into Phase A.

The saving depends on how you run Phase B: `format-verifier` and the orchestrators are defined with `model: inherit`, so they use whatever model the main chat runs. Start Phase B chats on a fast model (for example with `/model`), or pin `format-verifier` to a fast model in its frontmatter; otherwise Phase B runs on your default model. Fast models in this sense are Sonnet and Haiku (`/model sonnet`, `/model haiku`); Phase A needs a capable model such as Opus. The transition itself, with the final check and a revision it may prompt, belongs to the last chat of Phase A: switch to the fast model after it.

### Quality stability

Content work uses capable models because the judgment required (paraphrasing, source fidelity, term selection) genuinely needs them. Format work uses fast models because the judgment required (does this comma match the styleguide?) doesn't.

### Avoiding regression

When the writer is dormant during Phase B, format fixes don't accidentally rewrite content. The number of "fixed one thing, broke another" cycles drops dramatically.

---

## Transition criteria (A -> B)

The orchestrator transitions the project from A to B when:

1. **All chapters complete** — body, conclusion, AND introduction (introduction is always last)
2. **Source verification ✅** — every chapter passed sentence-by-sentence verification
3. **No outstanding ⚠️, ❌ or ❓ content items** — all flagged content issues resolved (a 🟡 polish flag does not block), and no open cross-chapter point rated `–`: once the chapter it waits for is written, the source-verifier checks it. A content item is a status on a chapter's sentence, on a point of a cross-chapter check or on the reference list. A `❓` that the research-agent set in an extract is none by itself: it counts through the sentence that rests on that entry, and an entry no chapter uses holds nothing up
4. **Content has settled** — an indicator, shown with its state like the others, that does not hold the transition up: what the last three commits changed in the chapter files; state, handover and report files aside. Where they touched only styleguide-governed items (citations, typography, spacing), content has stabilized. In a work written straight through they are the chapters themselves, since the format work waits for Phase B: criteria 2 and 3 then carry the transition, and the orchestrator says so and asks only whether more content work is planned. This is not the loop count of the orchestrators, which counts the revisions after findings, each followed by a new verification
5. **All `❓` items in `styleguide.md` resolved** — no open formatting questions
6. **Methods and data consistent** (empirical works only) — the data-agent's last three-way check (raw data, table or figure, text) and the methods-agent's last check of the empirical chapter against the design and the methods chapter leave no open deviation; and neither does the data-agent's audit of every number of the work's own data in all chapters against the raw data, which runs once every chapter has passed, before the final check of criterion 7 (a wrong number found after the formatting phase would be a rollback too)
7. **The final check of the whole work leaves nothing open** — once every chapter has passed, the source-verifier reads all chapters and the reference list in one call (`checklists/consistency.md`, Part A over all chapters, B.2 and B.3), and the orchestrator saves its report as `consistency_final.md`. A finding costs a revision and its verification round here; found after the formatting phase, it would be a rollback, with a new export and a new format round. The check runs once: a chapter whose wording changes later gets a round of its changed sentences. Before submission the orchestrator compares each chapter's two fingerprints (`scripts/verbatim_check.py --wording`) with the lines `Wording:` and `Citations:` of its latest verbatim report, and those of the reference list with the ones kept at the check: the same values show that the formatting phase changed notation, but no word, no cited source or page and no entry of the list

When all criteria are met, the orchestrator:
- Sets `00_Status.md` (long-form) or `workspace/state.md` (flat) -> phase: B
- Deactivates the writer-agent
- Activates the format-verifier as the lead agent
- Begins phase 08_Formal_Review (long-form) or the flat workflow's Phase B steps (`phase_B_form`, then its closing checklist)

### Waiving a criterion

The user may waive criterion 1 (all chapters complete) for chapters the work will not contain, for example the introduction of a practice work, but not for chapters still to be written; and criterion 5 (styleguide questions) for a reason of their own. Criterion 4 needs no waiver, since it does not hold the transition up. The orchestrator asks for that reason and proposes none: the waiver is the user's decision, and a reason ready to accept turns it into the orchestrator's. It then records in the decision log (`00_Decisions.md`; flat: `workspace/state.md`) which criteria are waived and why, and transitions. Open `❓ [format]` items in `styleguide.md` are answered at the start of Phase B, before any format work. Criteria 2 (source verification) and 3 (open content items) cannot be waived, nor criterion 7 (the final check), nor, in empirical works, criterion 6 (methods and data consistent): while any chapter has an open ⚠️, ❌ or ❓, the project stays in Phase A.

---

## When to roll back from B to A

Sometimes a format pass surfaces a real content issue (e.g., a missing citation reveals a missing claim in the source). When this happens:

1. Pause Phase B
2. Re-activate the writer-agent for the specific fix
3. Run `scripts/verbatim_check.py` on the chapter, then source-verifier on the affected passage
4. Document the rollback in `00_Decisions.md` (long-form) or `workspace/state.md` (flat)
5. Resume Phase B

Rollbacks should be rare. If they happen often, the project transitioned to B prematurely — the criteria above were not actually met.

---

## What "format-only" means

In Phase B, the format-verifier handles:

- Bibliography minus-test (`scripts/bibliography_check.py`)
- List-of-abbreviations derivation (`scripts/abbreviations_extract.py`)
- Repeated citations, each pair listed with its chapter file and line (`scripts/repeated_citations.py`)
- Pronoun and forbidden-wording checks
- Page-range notation consistency
- Et al. rule consistency
- Edition number consistency across the document
- The hyphenation flag of the export, only if the styleguide's `document.hyphenation` is automatic (the orchestrator sets it with `scripts/docx_postprocess.sh` right after each export)
- The sections of the export, only if the front matter is numbered unlike the main text (Roman, counted but not shown or none), the main text starts at 1, or the back matter (the reference list, an appendix) is numbered unlike the main text, as `pagination.back_matter` says (the orchestrator sets them with `scripts/docx_pagination.py` right after each export)

What it does NOT do:
- Add or remove citations
- Reformulate sentences
- Fix factual errors

These remain Phase A operations.

---

## Practical phase markers

In `00_Status.md`, mark the current phase explicitly:

```markdown
- **Current overall phase:** A
```

becomes

```markdown
- **Current overall phase:** B (transitioned 2026-04-15)
```

This tells the next chat (and the agents within it) immediately what to do and what not to do.

---

## Common errors around phase separation

### Premature transition to B

Symptom: many B -> A rollbacks within the first week of Phase B.
Cause: criteria 1-3 were not actually met, or content was still moving (criterion 4); the writer was tired and pushed for transition.
Fix: hold off on transition. Spend more time in A until criteria 1-3 hold and no more content work is planned.

### Resisting transition

Symptom: project stays in A for weeks past the actual stability point. Cost compounds.
Cause: writer feels content could always be slightly better; perfectionism.
Fix: trust the criteria. If they're met, transition. Polish work is a Phase B concern.

### Mixing in Phase B

Symptom: format passes accidentally include sentence rewrites.
Cause: format-verifier overstepping its role, or user prompting for content changes during a format pass.
Fix: keep prompts narrowly scoped to format. If a content issue surfaces, document it, finish the format pass, then handle the content issue in a dedicated A-rollback chat.
