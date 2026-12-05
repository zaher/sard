# AI Agents Project Rules

This is a sard a script programming language

## Implementation

* Norice `=` is Assignment statement and  `=`  Value equality in expressions, it is by design.
* Big task split it to subtasks, for not lose the whole quota on one big task, and can continue with next task next day if ranout of quota
* Read documents in `doc/` folder; `grammar.ebnf` is the normative grammar and `GRAMMAR.md` the annotated reference.
* Try to update the documents (README/HELP etc) instead to update the code based on document
* It is new project, so do not make legacy compatible, fix the demo/games/code if necessary
* `grammar.ebnf` is the normative grammar; `GRAMMAR.md` annotates it, and `tests/demos/pass/PASS*.sard` / `tests/demos/err/ERR*.sard` are the executable conformance cases. When the language changes: update `grammar.ebnf` and add a PASS/ERR case, then `GRAMMAR.md`, then the Pascal code in `src/` (the implementation of record). Keep Sard Pascal-only and do not introduce a Java/ANTLR runtime dependency.

## Compile

- Use FPC that exists in the system, do not use Delphi
- Keep code compatible with Delphi

## Libraries

You have full access to the current folder and this relative paths.

- `.\`
- `..\minilib`

## Git Commit Guidelines

- Do not commit without being asked to commit.
- Do not add ignored files.
- Do not add untracked files that you did not generate yourself; leave them untracked.
- Whenever you are asked to make a git commit, you must identify and include your active model name at end of comment and as the git author but do not change email in git.

## Testing Framework Architecture

- Leave test files after finishing.
- When testing game engine all test files must be stored strictly within the `tests/` directory at the root of the repository.
- When testing a game all test files must be stored strictly within the `temp/` directory at the root of the repository.
- Do not create or co-locate test files inside the application source directories.