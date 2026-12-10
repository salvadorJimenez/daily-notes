# Contributing

Thanks for your interest! This is a Rails 8 + Hotwire app (notes and kanban
boards). Issues and pull requests are welcome.

## Set up

```bash
git clone <repository-url> daily-todo-list
cd daily-todo-list
bin/setup --skip-server
bin/rails server
```

Requirements and the development sample account are in the
[README](README.md#quick-start). The tests need PostgreSQL and, for the system
specs, Google Chrome.

## Before you open a pull request

Run the same checks the CI runs:

```bash
bin/rspec                # the whole suite
bundle exec rubocop      # style
bin/brakeman             # static security analysis
bin/bundler-audit        # vulnerable gems
bin/importmap audit      # vulnerable JavaScript packages
```

## How we work

- **Test first.** For a behavior change, write the test, watch it fail for the
  right reason, then make it pass. Cover the rule you change (its examples,
  boundaries and errors) through the public interface.
- **Keep changes small and reviewable**: about 400 changed lines per pull
  request is the target. Tests and docs go in the same pull request as the
  behavior.
- **Commits** follow [Conventional Commits](https://www.conventionalcommits.org/)
  (`feat(notes): ...`, `fix(sidebar): ...`, `docs: ...`).
- **Language**: the user interface is in Spanish; code, comments, commit
  messages and documentation are in English.
- **Conventions you will see in the code**: domain logic lives in POROs and
  concerns rather than controllers or views; specs use FactoryBot; Bullet raises
  on N+1 queries in the test environment; decision points log through the `Log`
  helper (`app/lib/log.rb`).
- **Do not rely on `html_safe` for user data**, and scope every lookup to
  `current_user`.

## Where the context lives

The project keeps its working record in the repository:

- [`openspec/specs/`](openspec/specs/) describes the behavior of each capability.
  If your change alters one, update its spec.
- [`odd/tasks/`](odd/tasks/) has one document per feature with the requests, the
  decisions and the evidence. For a larger change, add a document there (see the
  newest one for the format) and link it from your pull request.
- [`docs/architecture.md`](docs/architecture.md) explains the structure.

## Reporting bugs and security issues

For a bug, open an issue with the steps to reproduce it. For a security problem
**do not** open a public issue; follow [SECURITY.md](SECURITY.md).
