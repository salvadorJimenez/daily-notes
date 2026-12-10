# Portfolio readiness (public repository others can use)
Branch `portfolio-readiness` (off main after the Ruby 3.4.13 upgrade, bd89c61). Make the repository ready to be published on GitHub as a portfolio piece that other people can clone, run and, if they want, reuse.
Verify with: `bundle exec rubocop`, `bin/rspec`, `bin/brakeman`, `bin/bundler-audit`, and a fresh-clone run of the documented quick start (separate databases, never the developer's own).

## Specs
- S1: "Si ayudame a hacer el portfolio readiness si quisiera que demas gente pueda usarlo si es que quiere."
- S2: (from the earlier audit conversation, verbatim) "Lo de openspec y odd dejalo asi ya que quiero que se evidencia el como uso la IA en temas de desarrollo. Y asi quien quiera continuar con desarrollo ya tenga contexto de lo que se hizo. Quiero subir el repo para que sea parte de mi portafolio de desarrollo" and "no quiero que se reescriba mi historial".
- S3: The repository has an open-source LICENSE so other people may use it (MIT unless the user picks another).
- S4: A person who clones the repo can follow the README and get a running, populated app (a fresh `bin/setup` / `bin/rails db:prepare` creates the development sample account WITH sample content; development only, idempotent, never touches an account that already has data).
- S5: The README presents the project (what it is, features, screenshots, stack, quick start, tests, architecture link, how it was built with OpenSpec + ODD, license, contributing) accurately for the real behavior.
- S6: Contributor-facing files: CONTRIBUTING.md (how to run, test, conventions, how work is specified here) and SECURITY.md (how to report a vulnerability).
- S7: CI follows least privilege (`permissions: contents: read`).
- S8: The documented quick start is validated end to end on a fresh clone with separate databases.

## Tasks
- [x] T1 (S3) LICENSE (MIT, holder taken from the git author name) — route inline — commit: "docs: add the MIT license"
- [x] T2 (S4) sample content in db/seeds.rb for the development account when it is empty, test-first — route inline — commit: "feat(seeds): add sample content for the empty development account"
- [x] T3 (S8) fresh-clone validation of the quick start with separate databases — route inline — commit: none (evidence in the Log, L3)
- [x] T4 (S5) screenshots of the populated app under docs/screenshots — route inline — commit: "docs: add screenshots of the populated app"
- [x] T5 (S5) README rewrite — route inline — commit: "docs: rewrite the README and add CONTRIBUTING and SECURITY"
- [x] T6 (S6, S7) CONTRIBUTING.md, SECURITY.md, CI permissions — route inline — commits: "docs: rewrite the README and add CONTRIBUTING and SECURITY", "ci: restrict the workflow token to read-only contents"

## Log
- L1 (user, verbatim): "Si ayudame a hacer el portfolio readiness si quisiera que demas gente pueda usarlo si es que quiere."
- L2: Decisions by the agent within the request: MIT license (the usual choice when the owner wants others to use a portfolio project; changeable before publishing); copyright holder "Salvador Jimenez Mendoza" (already public in the commit metadata); no GitHub owner/repo URL is invented (CI badge left out until the repository exists); screenshots and the fresh-clone test run against separate throwaway databases, never the developer's development database.
- L3: T3 fresh-clone validation (clone of this branch in /tmp, databases dtl_clone_development and dtl_clone_test via DATABASE_URL, the developer's own databases never touched): `bin/setup --skip-server` succeeds on a clone that has no local credentials key file and seeds the dev account (2 folders, 4 notes, 10 blocks covering the 5 block types, 1 board, 4 tasks); running it again changes nothing; the server boots on another port under Ruby 3.4.13 and the sample account signs in; the full suite on the clone passes (587 examples, 0 failures) and rubocop is clean (144 files). Finding: the old README quick start (`bundle install`, `db:create`, `db:migrate`) never seeded the sample account; the README rewrite uses `bin/setup`.
- L4: T4 screenshots taken from the clone's populated database with the app browser (window 924x574 at 2x): note-dark.png (note with breadcrumb, sidebar, search, blocks), board-light.png (kanban, light theme, zoomed to 0.72 for this shot only so the three columns fit), search-dark.png (in-place search filtering the notes tree, open note highlighted). The sample account email is dev@example.test (not personal data).
- L5: T5/T6 done. README rewritten (intro with three screenshots, accurate feature list, quick start through bin/setup, tests plus the four CI-parity checks, architecture links, theme and registration reference kept, "How this was built" pointing to openspec/ and odd/tasks/ as the user asked, security/contributing/license); every local link verified. SECURITY.md uses GitHub private vulnerability reporting (no personal email published; the owner has to enable that feature in the repository settings after creating it). CONTRIBUTING.md documents setup, the CI-parity checks, test-first/small-PR/Conventional-Commits conventions and where the context lives. CI workflow now declares permissions: contents: read (YAML validated, no job needs more).
- L6: Known follow-ups for the owner (not done here): create the GitHub repository and enable private vulnerability reporting, secret scanning and push protection; do not enable the "block pushes that expose my email" setting because the commits carry the author email; push only main; optionally add a CI status badge once the repository URL exists.
