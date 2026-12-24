# Consistency Check

**Purpose:** Verifies consistency within and between chapters.
**Executed by:** source-verifier (cross-chapter checks; in the final check Part A and B.2-B.3), orchestrator (the rest of the final check, from the format reports, the scripts and `git status`; without an orchestrator, Claude in the main chat).
**When:** After every second chapter and after the last one, inside that chapter's verification round (B.3 with the conclusion's round, B.2 with the introduction's), plus a final check of the whole work (in a thesis before the A → B transition, in a seminar paper in its closing step F.1); A.2 also in every round whose verbatim report lists runs shared with other chapters (`.claude/agents/source-verifier.md`, "Cross-chapter consistency").

---

## Part A: Cross-chapter consistency (during Phase A)

To be performed by source-verifier after every second chapter and after the last one.

### A.1 Cross-references

- [ ] Does Ch. X correctly refer to definitions from Ch. Y?
- [ ] Are chapter previews in the introduction (if already written) consistent with actual chapters?
- [ ] Do referenced page numbers (e.g., "as shown in Ch. 2.1, p. 5") still apply?
  - After reorderings or cuts: update references
  - Before submission: manually verify all cross-references

### A.2 Self-plagiarism

- [ ] No verbatim overlaps between chapters (except for definitions intentionally repeated)
  - Count: `scripts/verbatim_check.py` with `--chapters` lists the runs of 5 or more words a chapter shares with the other chapters, and its quotations of their text, in the section "Runs shared with other chapters" of the chapter's verbatim report (`.claude/agents/source-verifier.md`, "Cross-chapter consistency")
- [ ] **Especially between introduction and conclusion:** the conclusion must use its own wording, not paraphrase the introduction
- [ ] The research question is quoted verbatim only once (in the introduction); afterwards only referenced

### A.3 Argumentative thread

- [ ] Is a clear thread visible across chapter boundaries?
- [ ] Do transition sentences at chapter ends connect to the next chapter's opening?
- [ ] No content jumps or gaps between chapters?

### A.4 Term usage

- [ ] Are technical terms used **identically** across all chapters?
  - Typical error: Ch. 2 uses "uncertainty", Ch. 3 uses "information asymmetry" — if both mean the same thing, unify the term
- [ ] No contradictory statements between chapters?
  - Typical error: Ch. 2 defines X as Y; Ch. 5 treats X as Z
- [ ] Abbreviations introduced at first occurrence?
- [ ] In an empirical work: what a chapter says about the study (sample, instrument, procedure), and a number of the work's own data it repeats, agree with the methods chapter and the empirical chapter?

### A.5 Edition consistency (for referenced books)

- [ ] Same author/title cited as the same edition across all chapters?
  - Typical error: Ch. 2 cites edition 8 (p. 145), Ch. 5 cites edition 9 (p. 162). Page numbers differ between editions — mixing them invalidates the citation.
- [ ] Bibliography edition number matches the edition actually consulted?
- [ ] No conflicting entries for the same title in the bibliography (two entries, different editions)?
- [ ] E-book and print edition not silently mixed? If both were consulted, decide on one and note in the bibliography.

---

## Part B: Full-document final check (before submission)

In two steps. The source-verifier's part comes first: Part A over all chapters and B.2-B.3, on the chapter files and the reference list, in one call whose answer is saved as `consistency_final.md` beside the verification reports. In a thesis it runs before the A → B transition, once every chapter has passed (introduction, written last): a finding then costs a revision, not a rollback out of the formatting phase. In an empirical work the data-agent's audit of every number of the work's own data in all chapters comes before it, for the same reason. A seminar paper (`seminar_2agent`) has no formatting phase: there it comes before the export, in its closing step F.1. The rest is performed on the exported document, after the formatting phase: in the flat workflows the closing step F.1, in the long-form workflows the submission step. There B.2 and B.3 stand as the source-verifier's check and the rounds after it rated them, once `scripts/verbatim_check.py --wording` shows that each chapter still has the wording and the citations they read, and the reference list its entries; B.1 and B.4 come from the format rounds, B.7 from the user.

### B.1 Indexes

- [ ] **Table of contents** updated (in Word: Ctrl+A then F9, twice: right after opening, Word can number the entries before it has laid out every page)
- [ ] **List of abbreviations:** ONLY abbreviations actually used in the text
  - Automation: `scripts/abbreviations_extract.py`
- [ ] **Bibliography:**
  - All cited sources present
  - No unused entries
  - Automation: `scripts/bibliography_check.py` (minus-test)
- [ ] **List of tables** (if empirical): updated, all tables numbered
- [ ] **List of figures** (if empirical): updated, all figures numbered
- [ ] **List of appendices** (if appendices exist): updated

### B.2 Consistency: introduction <-> body

- [ ] **Introduction reflects the actual content**
  - Research question matches the conclusion? (the question as the introduction words it against the one the conclusion answers; whether the conclusion answers it is B.3)
  - Outline of the work matches the real chapter structure?
  - Methodological framing matches the methods chapter?
- [ ] Introduction contains no claims not delivered later

### B.3 Consistency: body <-> conclusion

- [ ] **Conclusion answers the research question** — does not evade, does not expand the topic
- [ ] Core claims in the conclusion are covered by the body (no new, unsupported assertions)
- [ ] In an empirical work: a number or result of the work's own data that the conclusion repeats is the empirical chapter's (value, base, group), and no claim reaches further than the limits the methods chapter names
- [ ] **No self-plagiarism** between introduction and conclusion

### B.4 Formal compliance

- [ ] Page count within range (styleguide.md -> `document.page_count`)
- [ ] Title page fully filled in (no placeholders!)
- [ ] Pagination matches the styleguide (`pagination.front_matter` / `pagination.main_text` / `pagination.back_matter` / `pagination.position` — see `checklists/format_rules.md`)
- [ ] Hyphenation as specified (styleguide: `document.hyphenation`; in Word: Layout -> Hyphenation)
- [ ] Body alignment matches the styleguide (`body.alignment`)
- [ ] Styleguide check complete (see `checklists/format_rules.md`)

### B.5 Three-way consistency check (presentations only)

- [ ] PPTX <-> PDF export <-> speaker notes contain identical numbers, quotes, statements
- [ ] Pie chart percentages: the labelled values sum to 100% (one decimal, e.g. "0.0%", narrows rounding gaps but does not remove them; note any rounding)
- [ ] Timing test: presentation within the target range your institution or course specifies (check the assignment briefing / styleguide)

### B.6 Git status (long-form / multi-project; ticked last, with Part C)

- [ ] `git status` shows no uncommitted changes (everything committed)
- [ ] Final tag set: e.g., `git tag v_final_<date>` or `work_submitted_<date>`
- [ ] DOCX export in `submissions/` committed (via LFS)

### B.7 Manual final check

- [ ] **Visually review printout / PDF** — character errors and bad line breaks are often invisible in Word
- [ ] Mentally rehearse defending each sentence: "Can I justify this?"
- [ ] Declaration of academic integrity signed (if required)
- [ ] Appendix complete (for empirical work: data extracts, codebook, scripts)

---

## Part C: After submission

- [ ] Project retrospective: what worked? what didn't? The orchestrator asks the user and records the answer in the user's words in the project's feedback log (`00_Feedback_log.md`; flat: `workspace/feedback.md`), in a long-form work before the final commit and the tag, which then hold it; to keep general patterns for the next project, add them to `docs/error_catalog.md` in your cephalo template folder (a framework update replaces the project's copy of `docs/`)
- [ ] Git tag for final state set, as the last step: after the Word steps on the final file, the retrospective and the status line `Submitted`
- [ ] Backup of submission (local + cloud)
- [ ] In multi-project structure: `02_Main_Work/` frozen by its submission tag (`v_final_<date>` or `work_submitted_<date>`, which `03_Defense/` checks): no chat writes there afterwards

---

## Output format

The source-verifier or orchestrator returns a structured report:

```markdown
## Consistency check [Part A / Part B]

**Performed:** [date]
**Scope:** [Ch. 2-4 / full document]

### Results

| Category | Status | Findings |
|----------|--------|----------|
| A.1 Cross-references | ✅ / ⚠️ / ❌ / ❓ / – | ... |
| A.2 Self-plagiarism | ✅ / 🟡 / ⚠️ / ❌ / ❓ / – | ... |
| A.3 Argumentation | ✅ / ⚠️ / ❌ / ❓ / – | ... |
| A.4 Terms | ✅ / ⚠️ / ❌ / ❓ / – | ... |
| A.5 Editions | ✅ / ⚠️ / ❌ / ❓ / – | ... |
| B.2 Introduction ↔ body (when the task prompt names it) | ✅ / 🟡 / ⚠️ / ❌ / ❓ / – | ... |
| B.3 Body ↔ conclusion (when the task prompt names it) | ✅ / 🟡 / ⚠️ / ❌ / ❓ / – | ... |

### Detailed findings

[Per 🟡, ⚠️, ❌ or ❓: precise location, problem description, proposed fix; per –: the chapter it waits for]

### Recommendation

✅ Work can proceed: no ⚠️, ❌ or ❓ left
⚠️ Adjustments required: they go to the revision
❌ Correction required before continuing
❓ Material missing: what, and who supplies it
```

In Part A and B.2-B.3, no status is minor or non-blocking: a ⚠️ or ❌ goes to the revision of the chapter its fix changes, a ❓ to whoever supplies what is missing, and that chapter has not passed while one is left, except a ❓ for bibliographic data the user cannot supply in a seminar paper or presentation (`.claude/agents/orchestrator.md`, "Feedback loop control"; long-form: `orchestrator-longform.md`, "Feedback-loop escalation"). A `–` (an en dash) marks a point that waits for a chapter not yet written: that chapter's verification round takes it up (its task prompt names the report and the point), or else the final check. Inside a chapter's rounds the check runs whole once; the fix goes into the chapter under verification where it can be made there, and a point an earlier report passed is not rated anew without a new reason (`.claude/agents/source-verifier.md`, "Cross-chapter consistency" and "Rounds after a revision").

---

## Reference

- Error catalog: `docs/error_catalog.md`
- Format checklist: `checklists/format_rules.md`
- Plagiarism protection: `checklists/plagiarism_protection.md`
