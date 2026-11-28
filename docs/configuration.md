# Project configuration

XZLS automatically finds `xzls.json` in the parent directories of a source file.
You can check the file into your repository; editor-specific settings are optional.
Put shared defaults at the project root and use nested files for subdirectories.

```json
{
    "$schema": "https://raw.githubusercontent.com/pparaxan/xzls/master/schema.json",
    "Diagnostics": {
        "EnableChecks": true,
        "UnsafeUndefined": true,
        "Orphans": false,
        "SuppressedErrors": true
    },
    "Completion": {
        "Snippets": true,
        "ArgumentPlaceholders": true,
        "LabelDetails": true
    },
    "Hover": { "ShowMemoryLayout": true },
    "InlayHints": {
        "VariableTypes": true,
        "ParameterNames": true,
        "ExcludeSingleArgument": false
    },
    "SemanticTokens": { "Level": "full" },
    "Build": { "OnSave": false },
    "Overrides": [
        {
            "If": {
                "PathMatch": ["generated/**", "vendor/**"],
                "PathExclude": ["vendor/our_code/**"]
            },
            "Diagnostics": {
                "UnsafeUndefined": false,
                "Orphans": false
            },
            "InlayHints": { "ParameterNames": false }
        }
    ]
}
```

`PathMatch` and `PathExclude` contain **glob patterns**, relative to the directory
containing that configuration file. `*` matches within one directory, `**` spans
directories, and `?` matches one non-separator character. Paths use `/` on all
platforms. A rule matches any `PathMatch` pattern and none of its `PathExclude`
patterns. An omitted `PathMatch` matches all files; an empty array matches none.
These are glob patterns, rather than clangd's regular expressions.

Within a file, ordinary settings apply first, followed by matching `Overrides`
in array order. Parent files apply before child files, so more local configuration
wins. Omitted values inherit the preceding setting; arrays replace rather than
append. Existing flat settings such as `"unsafe_undefined": false` remain valid.
Using both a flat key and its grouped equivalent in the same block is an error.
Unknown settings and invalid values are reported instead of silently ignored.
JSON comments and trailing commas are not accepted; use standard JSON.

The overall order is built-in/global settings, editor settings, project files
(outer to inner), then an explicit `--config-path` file. Project files deliberately
override editor defaults. `--config-path` remains available when you want to force
a particular configuration. Global discovery uses the correctly named `xzls.json`
in the OS configuration directories.

## Available controls

The schema contains descriptions and values for every supported flat setting and
these groups:

| Group | Controls |
| --- | --- |
| `Diagnostics` | Checks, undefined warnings, unused declarations, error handling, style, eager diagnostics and AST checking |
| `Completion` | Snippets, argument placeholders and label details |
| `Hover` | Memory layout information |
| `InlayHints` | Variable/field types, parameter names, builtins and redundant-name filtering |
| `SemanticTokens` | `full`, `partial`, or `none` highlighting |
| `Build` | Build-on-save and its arguments |
| `Paths` | Zig executable/library, builtin module and cache |

`Build.Arguments` supplies arguments to build-on-save. For example,
`"Arguments": ["check", "-Doptimize=debug"]`.

Paths are relative to the configuration file that declares them. For example:

```json
{
    "Paths": {
        "Zig": "toolchains/zig/zig",
        "Builtin": "generated/builtin.zig"
    }
}
```

Compiler paths configure the entire running server, so put them in the workspace
root configuration and use a separate server for projects needing different Zig
toolchains. Build settings apply to workspace roots. Neither compiler paths nor
build-process settings are allowed in file-specific `Overrides`. The flat
`force_autofix` compatibility option is also process-wide. Completion, hover,
inlay hints, semantic tokens and live analysis checks support path overrides.
This does not introduce diagnostic-code suppression or new compiler flags.

## Reloading

XZLS reads feature settings on requests and caches parsed files by content hash.
When an editor reports a change, creation or deletion of `xzls.json`, XZLS reloads
workspace settings and refreshes open-file diagnostics. Removing a configuration
file restores inherited settings. Restarting the language server is not required.
Editors without file-watch support pick up feature settings on the next request;
they need a restart for process-wide compiler/build settings.

## Ignoring extra checks

Create `.xzlsignore` at the project root, with one path or glob per line:

```gitignore
# Generated and third-party sources
src/generated.zig
generated/
vendor/**

# Keep checks enabled for this file
!vendor/our_code.zig
```

Matching files skip XZLS's extra diagnostics: undefined-initialization checks,
unused-declaration checks, swallowed-error checks, resource warnings, style hints,
and eager semantic checks. Syntax/AST diagnostics and compiler/build errors remain
visible. Hover, completion, navigation and indexing remain enabled.

Rules are relative to the directory containing `.xzlsignore`. A basename such as
`generated.zig` matches at any depth; a leading `/` anchors a rule to that directory.
Patterns containing `/` are also relative to that directory. A trailing `/` matches
directories and their contents. `*`, `**`, and `?` have the same glob meanings as
configuration path overrides. Blank lines and lines beginning with `#` are ignored;
use `\#` or `\!` to start a literal filename with those characters. Surrounding
whitespace is trimmed. Character classes and other gitignore escapes are not supported.
Patterns are case-sensitive.
Use `/` as the path separator on every platform.

The last matching rule wins. `!pattern` re-enables checks, including files inside an
ignored directory. Nested `.xzlsignore` files apply after parent files. Updates and
deletion take effect on the next check; file-watch notifications also clear or
restore existing diagnostics in open files automatically.

## JSON autocomplete and validation

The `$schema` line in the example tells your **JSON language server** where to find
XZLS's schema. That provides key completion, enum values, documentation and error
checking; XZLS does not act as a JSON language server.

Use the published URL above, or point `$schema` at a local checkout's `schema.json`
while developing. For example, a sibling checkout can use `"../xzls/schema.json"`.
Gram/Zed needs a running JSON language server. The VS Code extension bundles the
schema and associates it with `xzls.json`, so it also works without a `$schema`
entry or a network connection.
