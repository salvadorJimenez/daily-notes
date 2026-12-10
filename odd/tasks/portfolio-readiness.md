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
- [ ] T3 (S8) fresh-clone validation of the quick start with separate databases — route inline — commit: pending (no code, evidence in the Log)
- [ ] T4 (S5) screenshots of the populated app under docs/screenshots — route inline — commit: pending
- [ ] T5 (S5) README rewrite — route inline — commit: pending
- [ ] T6 (S6, S7) CONTRIBUTING.md, SECURITY.md, CI permissions — route inline — commit: pending

## Log
- L1 (user, verbatim): "Si ayudame a hacer el portfolio readiness si quisiera que demas gente pueda usarlo si es que quiere."
- L2: Decisions by the agent within the request: MIT license (the usual choice when the owner wants others to use a portfolio project; changeable before publishing); copyright holder "Salvador Jimenez Mendoza" (already public in the commit metadata); no GitHub owner/repo URL is invented (CI badge left out until the repository exists); screenshots and the fresh-clone test run against separate throwaway databases, never the developer's development database.
