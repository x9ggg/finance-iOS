# Issue tracker: Local Markdown

Issues and specs (also called PRDs) for this repository live as Markdown files in `.scratch/`.

## Conventions

- One feature per directory: `.scratch/<feature-slug>/`
- The spec is `.scratch/<feature-slug>/spec.md`
- Implementation issues are one file per ticket under `.scratch/<feature-slug>/issues/`, numbered from `01`
- Triage state is recorded as a `Status:` line near the top of an issue or spec
- Comments and conversation history append under a `## Comments` heading

## Publishing

When a skill says to publish to the issue tracker, create or update the appropriate file under `.scratch/<feature-slug>/`.

## Fetching

When a skill says to fetch a ticket, read the referenced Markdown file. The caller should normally provide its path or issue number.

## Wayfinding

- Map: `.scratch/<effort>/map.md`
- Child ticket: `.scratch/<effort>/issues/NN-<slug>.md`
- Blocking dependencies use `Blocked by: NN, NN`
- Claim work by setting `Status: claimed`
- Resolve work by adding an `## Answer`, setting `Status: resolved`, and adding a context pointer to the map
