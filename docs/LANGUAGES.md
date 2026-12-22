# Lenguajes y herramientas

Generado por `tools/gen.py` a partir de `registry/src/` (184 lenguajes, 324 entradas de herramienta). No edites `LANGUAGES.md` a
mano: edita el catálogo y ejecuta `python3 tools/gen.py`.

## Niveles de calidad

Los niveles son acumulativos. Fíjalos en `.quality-rules.json` (`level` arriba del todo, o por
lenguaje).

| Nivel | Qué se ejecuta |
| --- | --- |
| `off` | nada (el lenguaje se ignora) |
| `syntax` | solo comprobaciones de sintaxis (analizador nativo o la comprobación integrada) |
| `format` | + marca identificativa (shebang/modeline) + el formateador |
| `standard` (por defecto) | + linters |
| `strict` | + análisis profundo (comprobadores de tipos, seguridad, complejidad, ortografía) |

## Política sin choques

- **Un formateador por tipo de fichero.** Cada lenguaje tiene exactamente un formateador (o el
  integrado y seguro), así que dos herramientas nunca pelean por el formato.
- **Los linters nunca juzgan el formato que posee el formateador.** Sus reglas de formato están
  desactivadas en las reglas base (yamllint `document-start`, detekt `MaxLineLength`, reglas de
  estilo de SwiftLint, longitud de línea de luacheck, `quotes` de Solhint, reglas de formato de
  PSScriptAnalyzer, `indentation` de gherkin-lint, ...). Cuando un linter y su formateador
  comparten configuración (Ruff, RuboCop, SQLFluff, djLint, markdownlint, vsg, npm-groovy-lint,
  dotenv-linter), el linter *hereda* los ajustes del formateador, de modo que la longitud de línea
  y la sangría solo pueden fijarse una vez.
- **Las herramientas profundas son solo semánticas** (tipos, seguridad, complejidad), nunca de
  estilo.
- **Los subtipos refinan, no añaden un segundo formateador.** Un workflow de GitHub sigue siendo
  YAML (yamlfmt) más actionlint y zizmor; un YAML con plantillas Helm/Jinja no se analiza como
  YAML.
- **Extensiones ambiguas** (`.h`, `.m`, `.pl`, `.v`, `.cls`, `.sh`, `.conf`, `.inc`, `.pp`, `.ts`,
  `.cl`) se resuelven con sondas de contenido; cuando la sonda está segura, el commit añade una
  modeline del editor (o un shebang) para que la siguiente ejecución no tenga que adivinar.
- **Alternativas integradas.** Un lenguaje sin herramienta de sintaxis recibe la comprobación
  integrada (codificación, bytes NUL, marcas de conflicto, equilibrio de corchetes fuera de
  cadenas y comentarios). Un lenguaje sin formateador recibe el formato seguro integrado (solo
  espacios finales y salto de línea final; se conservan los finales de línea, el BOM, las cadenas
  multilínea, los heredocs y las continuaciones con barra invertida). Los formatos donde el
  espacio en blanco es contenido (`.properties`, CSV/TSV, Markdown, ficheros de ignorados, JSONL)
  nunca se reformatean.

## Herramientas opt-in

Las herramientas marcadas **(opt-in)** son pesadas (Emacs, Mermaid, LLVM, la cadena de
herramientas de Go...), ruidosas en código heredado o reescriben más que el formato. Aparecen en
la sección del lenguaje de `.quality-rules.json` con `"enabled": false`. Ponlo en `true` y el
siguiente commit instala la herramienta (una capa más de la imagen) y la ejecuta; hasta entonces
la alternativa integrada cubre ese papel.

## Comprobaciones de todo el repositorio

| Herramienta | Nivel | Notas |
| --- | --- | --- |
| marcas de conflicto de merge | syntax | integrada |
| claves privadas | syntax | integrada |
| CRLF/LF mezclados en un fichero | format | integrada |
| ficheros grandes (512 KB) | standard | integrada, `rules.max_kb` |
| Gitleaks | standard | secretos; reglas integradas, funciona sin conexión |
| typos | strict | ortografía en código y docs |
| editorconfig-checker | strict | solo si el repositorio tiene `.editorconfig` |
| Lizard | strict | complejidad para todos los lenguajes (CCN 12, 80 líneas, 7 parámetros) |

## Matriz

| Lenguaje | Sintaxis | Formato | Lint (standard) | Profundo (strict) | Versión |
| --- | --- | --- | --- | --- | --- |
| ABAP | integrada | integrado seguro | abaplint | — | — |
| ActionScript | integrada | integrado seguro | — | — | — |
| Ada | gcc -gnats (syntax only) | GNATformat | — | — | — |
| Agda | agda --only-scope-checking (opt-in) + integrada | integrado seguro | — | — | — |
| Apache httpd config | integrada | integrado seguro | — | — | — |
| Apache Velocity | integrada | integrado seguro | PMD (Velocity rules) | — | — |
| Apex (Salesforce) | tree-sitter parse (apex) | Prettier (Apex) | PMD (Apex rules) | — | — |
| AsciiDoc | asciidoctor (parse, safe mode) | integrado seguro | asciidoctor (warnings) | — | — |
| ASN.1 | asn1tools parse | integrado seguro | — | — | — |
| Assembly | integrada | integrado seguro | NASM source: nasm (parse/assemble to /dev/null) (opt-in) | — | — |
| Astro | integrada | Prettier | ESLint | — | — |
| AWK | gawk parse (no execution) | integrado seguro | — | — | — |
| Azure Bicep | integrada | bicep format | bicep lint | — | — |
| Bash | bash -n | shfmt | ShellCheck | — | — |
| Bats tests | integrada | shfmt | ShellCheck | — | — |
| BibTeX | bibclean (check only) | bibtex-tidy | — | — | — |
| C | integrada | clang-format | Cppcheck (C), clang-tidy | Flawfinder (C/C++ security) | `QS_C_STD` (por defecto 17) |
| C# | integrada | CSharpier | — | — | — |
| C++ | integrada | clang-format | Cppcheck (C++), clang-tidy | Flawfinder (C/C++ security) | `QS_CXX_STD` (por defecto 17) |
| Cabal package files | integrada | cabal-gild | — | — | — |
| Cap'n Proto | capnp compile | integrado seguro | — | — | — |
| Classic ASP / ASP.NET pages | integrada | js-beautify (html, <% %> templates) (opt-in) / integrado seguro | — | — | — |
| Clojure / EDN | tree-sitter parse (clojure) | cljfmt | clj-kondo | — | — |
| CMake | integrada | gersemi | cmake-lint (cmakelang) | — | — |
| COBOL | cobc -fsyntax-only | integrado seguro | cobc -Wextra | — | — |
| CoffeeScript | CoffeeScript compile check | integrado seguro | CoffeeLint | — | — |
| ColdFusion | integrada | integrado seguro | CFLint | — | — |
| Common Lisp | schemat (S-expression parse) | schemat (opt-in) / integrado seguro | — | — | — |
| Coq / Rocq | integrada | integrado seguro | — | — | — |
| Crystal | integrada | crystal tool format | Ameba | — | — |
| CSS | integrada | Prettier | Stylelint | — | — |
| CSV | Built-in csv check | — (el espacio en blanco es significativo) | — | — | — |
| CUDA | integrada | clang-format | — | — | — |
| CUE | integrada | cue fmt | cue vet | — | — |
| Cython | Cython parser | integrado seguro | cython-lint | — | — |
| D | integrada | integrado seguro | — | — | — |
| D2 diagrams | d2 validate | d2 fmt | — | — | — |
| Dart | tree-sitter parse (dart) | dart format | dart analyze | — | `QS_DART_VERSION` (por defecto 3.9) |
| Desktop entries / systemd-like INI | Built-in ini-loose check | integrado seguro | desktop-file-validate | — | — |
| Dockerfile | dockerfile-utils lint | dockerfmt (opt-in) / integrado seguro | hadolint | — | — |
| dotenv | integrada | dotenv-linter fix | dotenv-linter | — | — |
| EJS | ejs-lint | js-beautify (html, <% %> templates) (opt-in) / integrado seguro | — | — | — |
| Elixir | Code.string_to_quoted! | mix format | Credo (opt-in) | — | — |
| Elm | integrada | elm-format | — | — | — |
| Emacs Lisp | schemat (S-expression parse) | integrado seguro | — | — | — |
| ERB (Ruby templates) | ERB compile + ruby -c | Herb formatter (opt-in) / integrado seguro | Herb linter (HTML+ERB) | — | — |
| Erlang | tree-sitter parse (erlang) | erlfmt | erlc -Wall, Elvis (opt-in) | — | — |
| F# | integrada | Fantomas | — | — | — |
| fish | fish --no-execute | fish_indent | — | — | — |
| FlatBuffers | flatc --schema | integrado seguro | — | — | — |
| Forth | integrada | integrado seguro | — | — | — |
| Fortran | gfortran -fsyntax-only | fprettify | Fortitude | — | — |
| FreeMarker | FreeMarker parse | integrado seguro | — | — | — |
| GDScript (Godot 4) | integrada | gdformat | gdlint | — | — |
| Generic .conf | integrada | integrado seguro | — | — | — |
| Gherkin | integrada | gherkin-utils format | gherkin-lint | — | — |
| Git config | git config --list (parse) | integrado seguro | — | — | — |
| Gleam | integrada | gleam format | — | — | — |
| GLSL | glslangValidator | glsl_analyzer --format | — | — | — |
| GLSL (unknown stage) | glsl_analyzer --parse-file | glsl_analyzer --format | — | — | — |
| Go | gofmt -e (parse) | gofmt | golangci-lint | — | `GO_VERSION` (por defecto 1.22) |
| Go module files | go mod edit -json (parse) | go mod edit -fmt | — | — | — |
| Go templates | integrada | djLint (reformat) | djLint (lint) | — | — |
| Godot scenes/resources | integrada | integrado seguro | — | — | — |
| GraphQL | GraphQL parser | Prettier | GraphQL schema (SDL): graphql-schema-linter | — | — |
| Graphviz DOT | Graphviz parse | integrado seguro | — | — | — |
| Groovy / Gradle / Jenkinsfile | integrada | npm-groovy-lint (format) | npm-groovy-lint (CodeNarc) | — | — |
| Haml | Haml parse + compile | integrado seguro | haml-lint (opt-in) | — | — |
| Handlebars / Mustache | Handlebars.parse | djLint (reformat) | djLint (lint) | — | — |
| Haskell | integrada | Fourmolu | HLint | — | — |
| Haxe | integrada | integrado seguro | — | — | — |
| HCL (Packer, Nomad, Terragrunt, ...) | integrada | hclfmt (opt-in) / integrado seguro | — | — | — |
| HLSL | glslangValidator (HLSL front end) (opt-in) + integrada | clang-format (HLSL as C++) | — | — | — |
| HTML | integrada | Prettier | html-validate, ESLint, Stylelint; Server-side template inside .html (Jinja/Django/Nunjucks/Twig/Liquid): djLint (reformat), djLint (lint); Angular component template: Prettier (Angular templates) | — | — |
| Idris | integrada | integrado seguro | — | — | — |
| Ignore / attribute lists | integrada | — (el espacio en blanco es significativo) | — | — | — |
| INI | Built-in ini check | integrado seguro | — | — | — |
| Java | tree-sitter parse (java) | google-java-format | Checkstyle, PMD | — | `PMD_JAVA_VERSION` (por defecto 21) |
| Java properties | Built-in properties check | — (el espacio en blanco es significativo) | Checkstyle Translation (i18n bundles) (opt-in) | — | — |
| JavaScript | TypeScript parser (syntax only) | Prettier | ESLint | — | — |
| Jinja / Django / Nunjucks templates | jinja2 parse | djLint (reformat) | djLint (lint) | — | — |
| JSON | Built-in json check | Prettier | JSON Schema: check-jsonschema (metaschema); Renovate config: check-jsonschema (vendor.renovate); CloudFormation template: cfn-lint (CloudFormation) | — | — |
| JSON Lines | Built-in jsonl check | — (el espacio en blanco es significativo) | — | — | — |
| JSON with comments | Built-in jsonc check | Prettier | — | — | — |
| JSON5 | integrada | Prettier | — | — | — |
| Jsonnet | integrada | jsonnetfmt | jsonnet-lint | — | — |
| JSP | Built-in jsp check | djLint (reformat JSP) (opt-in) / integrado seguro | PMD (JSP rules) | — | — |
| Julia | Julia parser | JuliaFormatter | — | — | — |
| Jupyter notebook | Built-in json check | Ruff formatter (+ import sorting) | Ruff linter | — | `PYTHON_VERSION` (por defecto 3.12) |
| justfile | just --summary (parse) | just --fmt | — | — | — |
| KornShell | ksh -n | shfmt | ShellCheck | — | — |
| Kotlin | integrada | ktlint (format) | detekt | — | — |
| Laravel Blade | integrada | blade-formatter | — | — | — |
| LaTeX | integrada | tex-fmt | ChkTeX | — | — |
| Lean | integrada | integrado seguro | — | — | — |
| Less | integrada | Prettier | Stylelint | — | — |
| Liquid | liquid-html-parser | Prettier | — | — | — |
| LLVM IR | llvmlite parse + verify (opt-in) + integrada | integrado seguro | — | — | — |
| Lua | luac -p | StyLua | luacheck | — | `LUA_VERSION` (por defecto 5.4) |
| Makefile | GNU make parse (dry run) | mbake | checkmake | — | — |
| man pages (roff/mdoc) | mandoc -T lint | integrado seguro | — | — | — |
| Markdown | integrada | markdownlint-cli2 --fix | markdownlint-cli2 | — | — |
| MATLAB / Octave | integrada | MISS_HIT mh_style --fix | MISS_HIT mh_lint | — | — |
| MDX | @mdx-js/mdx compile | Prettier | — | — | — |
| Mermaid | mermaid parser (jsdom) (opt-in) + integrada | integrado seguro | — | — | — |
| Meson | integrada | meson format | — | — | — |
| Metal | integrada | clang-format | — | — | — |
| nginx config | integrada | nginx-config-formatter | gixy (nginx security) | — | — |
| Nim | integrada | nimpretty | nim check | — | — |
| Nix | integrada | nixfmt | — | — | — |
| Objective-C / Objective-C++ | integrada | clang-format | — | — | — |
| OCaml | ocamlc -stop-after parsing | ocp-indent | — | — | — |
| Odin | integrada | odinfmt | — | — | — |
| OpenCL C | integrada | clang-format | — | — | — |
| Org mode | integrada | integrado seguro | org-lint (Emacs batch) (opt-in) | — | — |
| Pascal / Delphi | integrada | pasfmt | Free Pascal (fpc -s) (opt-in) | — | — |
| Perl | perl -c | Perl::Tidy | Perl::Critic, perlimports (opt-in) | — | — |
| PHP | php -l | PHP CS Fixer | PHPStan | — | `PHP_VERSION` (por defecto 8.3) |
| PL/SQL packages | ZPA (PL/SQL parse) | integrado seguro | ZPA (PL/SQL rules) | — | — |
| Plain text | integrada | integrado seguro | — | — | — |
| PlantUML | PlantUML -checkonly | integrado seguro | — | — | — |
| POSIX sh | dash -n (POSIX) | shfmt | ShellCheck | — | — |
| PowerShell | PowerShell parser | Invoke-Formatter (PSScriptAnalyzer) | PSScriptAnalyzer | — | — |
| Prolog | SWI-Prolog read_term | integrado seguro | SWI-Prolog static lint | — | — |
| Protobuf text format | integrada | txtpbfmt (opt-in) / integrado seguro | — | — | — |
| Protocol Buffers | buf build | buf format | buf lint | — | — |
| Pug | integrada | Prettier | pug-lint | — | — |
| Puppet | integrada | puppet-lint --fix | puppet-lint | — | — |
| PureScript | integrada | purs-tidy | — | — | — |
| Python | Python native parser (ast) | Ruff formatter (+ import sorting) | Ruff linter | mypy (types) | `PYTHON_VERSION` (por defecto 3.12) |
| R | R parser | Air (R formatter) | lintr | — | — |
| R Markdown / Quarto | integrada | panache format (opt-in) / — (el espacio en blanco es significativo) | panache lint | — | — |
| Racket | schemat (S-expression parse) | integrado seguro | — | — | — |
| Raku | raku -c (compile only) | integrado seguro | — | — | — |
| Razor | integrada | integrado seguro | — | — | — |
| ReasonML / ReScript | integrada | integrado seguro | ReScript: ReScript bsc -only-parse, rescript format | — | — |
| Rego (OPA) | opa check | opa fmt | Regal | — | — |
| reStructuredText | integrada | rstfmt | rstcheck | — | — |
| Robot Framework | integrada | Robocop format | Robocop check | — | — |
| Ruby | ruby -wc | RuboCop (layout only) | RuboCop (lint) | — | `QS_RUBY_VERSION` (por defecto 3.3) |
| Rust | tree-sitter parse (rust) | rustfmt | Clippy | — | `RUST_EDITION` (por defecto 2021) |
| SaltStack states | integrada | integrado seguro | salt-lint | — | — |
| SAS | integrada | integrado seguro | @sasjs/lint | — | — |
| Sass (indented syntax) | sass-parser (parse only) | sass-formatter | — | — | — |
| Scala | tree-sitter parse (scala) | scalafmt | — | — | `QS_SCALA_VERSION` (por defecto 2.13) |
| Scheme | schemat (S-expression parse) | schemat (opt-in) / integrado seguro | — | — | — |
| SCSS | integrada | Prettier | Stylelint | — | — |
| Slim | Slim precompile + compile | integrado seguro | slim-lint (opt-in) | — | — |
| Smalltalk | integrada | integrado seguro | — | — | — |
| Smarty | Smarty compile | js-beautify (html, smarty) (opt-in) / integrado seguro | — | — | — |
| Solidity | tree-sitter parse (solidity) | Prettier | Solhint | — | — |
| SQL | integrada | SQLFluff (format) | SQLFluff (lint) | — | `SQL_DIALECT` (por defecto oracle) |
| Standard ML | smlfmt --read-only (opt-in) + integrada | smlfmt (opt-in) / integrado seguro | — | — | — |
| Starlark / Bazel | integrada | buildifier | buildifier -lint | — | — |
| Stylus | stylus parser | stylus-supremacy | — | — | — |
| Svelte | integrada | Prettier | ESLint, Stylelint | — | — |
| Swift | integrada | SwiftFormat | SwiftLint | — | `QS_SWIFT_VERSION` (por defecto 5.10) |
| systemd units | Built-in ini-loose check | integrado seguro | systemdlint (opt-in), systemd-analyze verify (opt-in) | — | — |
| SystemVerilog | verible-verilog-syntax | verible-verilog-format | verible-verilog-lint | — | — |
| Tcl | integrada | tclfmt | tclint | — | — |
| Terraform / OpenTofu | integrada | tofu fmt (OpenTofu) | TFLint | — | — |
| Textile / wiki markup | integrada | integrado seguro | — | — | — |
| Thrift | thrift compiler | integrado seguro | — | — | — |
| TOML | Built-in toml check | Taplo (format) | Taplo (lint) | — | — |
| TSV | Built-in tsv check | — (el espacio en blanco es significativo) | — | — | — |
| Twig | Twig parse | djLint (reformat) | djLint (lint), Twig-CS-Fixer | — | — |
| TypeScript | TypeScript parser (syntax only) | Prettier | ESLint | TypeScript compiler (project type check) | — |
| Typst | typst compile (opt-in) + integrada | typstyle | — | — | — |
| V | v -check-syntax | v fmt | v vet (opt-in) | — | — |
| VBA / VB6 | integrada | integrado seguro | — | — | — |
| Verilog | verible-verilog-syntax | verible-verilog-format | verible-verilog-lint | — | — |
| VHDL | ghdl -s | VHDL Style Guide (fix) | VHDL Style Guide | — | `QS_VHDL_STD` (por defecto 08) |
| Vim script | integrada | integrado seguro | Vint | — | — |
| Visual Basic .NET | integrada | dotnet format whitespace | — | — | — |
| Vue SFC | integrada | Prettier | ESLint, Stylelint | — | — |
| WebAssembly Interface Types | wasm-tools component wit | integrado seguro | — | — | — |
| WebAssembly text | wasm-tools parse | integrado seguro | — | — | — |
| WGSL | integrada | integrado seguro | — | — | — |
| Windows Batch | integrada | integrado seguro | Blinter | — | — |
| Wolfram Language | Mathics3 parser (opt-in) + integrada | integrado seguro | — | — | — |
| XML | xmllint (well-formed) | xmllint --format | xmllint (XSD validation) | — | — |
| YAML | Built-in yaml check | yamlfmt | yamllint; Helm chart metadata: helm lint; GitHub Actions workflow: actionlint, zizmor (Actions security); GitHub composite action: check-jsonschema (vendor.github-actions); Dependabot: check-jsonschema (vendor.dependabot); GitLab CI: check-jsonschema (vendor.gitlab-ci); Azure Pipelines: check-jsonschema (vendor.azure-pipelines); Bitbucket Pipelines: check-jsonschema (vendor.bitbucket-pipelines); CircleCI: check-jsonschema (vendor.circle-ci); Taskfile: check-jsonschema (vendor.taskfile); Read the Docs: check-jsonschema (vendor.readthedocs); Travis CI: check-jsonschema (vendor.travis); Woodpecker CI: check-jsonschema (vendor.woodpecker-ci); Drone CI: check-jsonschema (vendor.drone-ci); Google Cloud Build: check-jsonschema (vendor.cloudbuild); Mergify: check-jsonschema (vendor.mergify); Buildkite: check-jsonschema (vendor.buildkite); Codecov: check-jsonschema (vendor.codecov); CITATION.cff: check-jsonschema (vendor.citation-file-format); GitHub issue chooser: check-jsonschema (vendor.github-issue-config); GitHub issue form: check-jsonschema (vendor.github-issue-forms); Snapcraft: check-jsonschema (vendor.snapcraft); Docker Compose: DCLint (Docker Compose); Kubernetes manifest: KubeLinter; OpenAPI / AsyncAPI: Spectral (OpenAPI/AsyncAPI); CloudFormation: cfn-lint (CloudFormation); Ansible: ansible-lint | — | — |
| Zig | zig ast-check | zig fmt | ZLint | — | — |
| Zsh | zsh -n | shfmt | — | — | — |

## No incluidas (y por qué)

Las herramientas que necesitan un servidor o una cuenta en la nube (SonarQube, Snyk, Codacy,
DeepSource, Qodana) y CodeQL (la licencia restringe su uso en código que no es de código abierto)
quedan fuera de alcance por ahora: la suite solo ejecuta herramientas locales, sin conexión.
Candidatas por lenguaje, a la espera de una distribución fiable sin conexión:

- **ActionScript**: Apache Royale linter.jar / formatter.jar (Allman/tab style rewrites AS3 code)
- **Apache httpd config**: apache2 -t on a generated wrapper (false positives on missing certificates/paths)
- **AWK**: gawk --pretty-print (moves comments)
- **C#**: dotnet format style/analyzers (needs the project to restore and build)
- **Coq / Rocq**: coqc -vos (~1.15 GB; writes .vo next to sources)
- **D**: D-Scanner / dfmt (no release binaries; ~4 min build with LDC); ldc2 -o- (186 MB, opt-in deep check)
- **ERB (Ruby templates)**: erb_lint (gem); htmlbeautifier (gem)
- **Forth**: gforth can only run files (no parse-only mode); executing them is unsafe
- **Generic .conf**: a bare .conf has no dialect; apache/nginx files are detected by content
- **Godot scenes/resources**: godot --headless ResourceLoader (146 MB engine + a staged project)
- **Graphviz DOT**: dot -Tcanon (drops comments)
- **Haxe**: haxe --no-output (type-checks: needs the class path and haxelib libraries); haxe-formatter / haxe-checkstyle (no binaries; haxelib server unreachable offline)
- **HCL (Packer, Nomad, Terragrunt, ...)**: hclfmt; packer fmt
- **HLSL**: DXC (reference compiler; 515 MB download, amd64)
- **Idris**: Idris 2 has no packages or binaries for Ubuntu 24.04
- **Ignore / attribute lists**: codeowners-validator (CODEOWNERS only); git ignores malformed lines silently
- **JSP**: Jasper JspC translation (strongest JSP check; needs every taglib jar of the project)
- **Lean**: lean 4 (3 GB toolchain; elaboration runs #eval)
- **Mermaid**: mermaid-cli (renders; needs headless Chromium, ~400 MB)
- **Nix**: statix; deadnix (no prebuilt binaries outside Nix)
- **OCaml**: ocamlformat (opam only; needs a per-project .ocamlformat)
- **Odin**: odin check -vet (~170 MB compiler)
- **Plain text**: plain text: encoding, conflict markers and safe whitespace are the checks
- **Racket**: raco fmt (needs Racket)
- **Razor**: no offline CLI: the Razor compiler runs only inside a dotnet build with a NuGet restore
- **ReasonML / ReScript**: refmt for .re/.rei (Reason 3.6, unmaintained, x64 only)
- **Scala**: scalafix (needs a SemanticDB build)
- **Smalltalk**: GNU Smalltalk is not packaged for Ubuntu 24.04; Pharo/Squeak need a VM image
- **Textile / wiki markup**: pandoc reader (158 MB; catches only gross MediaWiki errors)
- **VBA / VB6**: vba-linter 0.0.x (needs files staged in a directory; flags every LF line ending)
- **WGSL**: naga-cli (validator; cargo build, no release binaries); no safe formatter: @wasm-fmt/wgslfmt corrupted shaders in tests
