# Security policy

## Supported versions

Only the latest commit on `main` is supported. Fixes are made there.

## Reporting a vulnerability

Please **do not open a public issue** for a security problem.

Report it privately through GitHub: open the repository's **Security** tab and
choose **Report a vulnerability** (private vulnerability reporting). Include:

- what you found and where (file, route or screen),
- steps to reproduce it,
- the impact you think it has.

You will get a reply as soon as the maintainer can read the report. Please give
a reasonable time to fix it before disclosing it publicly.

## Scope and things that are on purpose

- The development sample account (`dev@example.test` / `Test1234`) and its
  password are public by design. They are created by `db/seeds.rb` **only in the
  `development` environment** and are never created in `test` or `production`.
- Sign-up is closed by default (`config.x.registration_open = false`) and is
  only opened in `development`.
- The repository contains no secrets: the Rails credentials key
  (`config/master.key`) and `.env*` files are git-ignored, and
  `config/credentials.yml.enc` is encrypted.

## What the project already checks

The CI runs Brakeman (static analysis), bundler-audit (vulnerable gems) and
`importmap audit` (vulnerable JavaScript packages) on every push and pull
request, and Dependabot proposes dependency updates weekly.

If you deploy this application yourself, review the production hardening
settings first (`force_ssl`, allowed hosts, a Content-Security-Policy, password
policy) in `config/environments/production.rb` and `config/initializers/`.
