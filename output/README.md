# ty

An extremely fast Python type checker and language server, written in Rust
by Astral (the makers of Ruff and uv).

- `ty check` type-checks a project or the given paths. Configuration is read
  from the `[tool.ty]` table in `pyproject.toml`, or from `ty.toml`.
- `ty server` runs the language server for your editor.
- `ty explain rule <RULE>` explains a rule.

This package ships upstream's own release binary with a man page (`man ty`)
and bash, zsh and fish completions. It uses the same package name, command and
file layout as Debian's own `ty` package, so it upgrades it in place. ty has no
self-updater; updates come through apt.

- Upstream: https://github.com/astral-sh/ty
- Documentation: https://docs.astral.sh/ty/
- Packaging: https://github.com/dariogriffo/ty-debian
- Repository: https://deb.griffo.io
