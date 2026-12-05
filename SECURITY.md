# Security Policy

## Supported versions

Sard is a young project without formal releases yet. Security fixes are applied
to the latest `main` branch only.

## Scope

Sard is an embeddable scripting language and interpreter. The parts in scope
for a security report are:

- The interpreter and its built-ins in `src/` (lexer, parser, evaluator,
  built-in functions such as `input`, `import`/`run`, string handling).
- The console host (`SardConsole`) and its handling of source files, standard
  input, and the REPL.

Out of scope:

- The Sard scripts themselves (a script doing something unexpected is a language
  behaviour question, not a vulnerability).
- Host applications that embed Sard and the extensions/addons they provide
  (for example file-I/O addons); those are the host's responsibility.
- Denial-of-service via deliberately expensive scripts (a script can always burn
  CPU); report it only if it is triggered by ordinary, non-malicious input.

## Reporting a vulnerability

Please **do not** open a public issue for a security vulnerability.

Report it privately through GitHub's
[private vulnerability reporting](https://docs.github.com/en/code-security/security-advisories/generic-information-about-private-vulnerability-reporting)
for the `zaher/sard` repository, or contact the maintainer directly. Include:

- A description of the issue and its impact.
- Steps to reproduce, ideally a minimal `.sard` script or host snippet.
- The affected component and, if known, the commit.

You will receive an acknowledgement as soon as possible. Once a fix is prepared,
the report (and the fix) may be published as a security advisory crediting you,
unless you prefer to remain anonymous.

## Safe handling

Because Sard executes scripts, treat untrusted `.sard` input as untrusted code:
run it in a sandboxed host, with restricted addons, and with resource limits if
you expose it to users you do not control.