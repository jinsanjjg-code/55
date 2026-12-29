# AI Agent Instructions

These instructions apply to every AI coding agent working in this repository. Read this file before making changes. Also read `CLAUDE.md` for project architecture, implementation conventions, and subsystem-specific guidance when relevant.

For any work in `source/ronaldo/88emu/**`, also read [`doc/88emu/AI-DEVELOPMENT-GUIDE.md`](doc/88emu/AI-DEVELOPMENT-GUIDE.md) before editing code. It contains the hardware evidence hierarchy, SC-8850/SC-88Pro control and audio architecture, current implementation status, regression-test requirements, and explicitly unverified hardware gaps. Keep it updated in the same change as 88emu behavior changes.

## Non-negotiable development environment

1. **GitHub is the source of truth.** Treat this GitHub repository and its branches, commits, pull requests, and Actions runs as the canonical development workspace. Keep implementation changes in the repository; do not rely on uncommitted files or undocumented state on a user's computer.
2. **Windows x64 is the only supported delivery target for this project.** Build, compile, run automated tests, package, and produce deliverables through GitHub Actions on the GitHub-hosted `windows-2022` x64 runner. Do not add Linux, macOS, Windows ARM64, mobile, or other-OS builds or packages unless the user explicitly changes this requirement.
3. **Do not make the user's PC the development server.** Do not make the user install compilers, SDKs, CMake, Ninja, dependencies, or build scripts just to continue routine development. Do not require the user's PC to clone/build the project as the normal workflow. The user's PC is primarily for final hands-on validation of downloaded binaries: launching the application, testing audio/MIDI devices, checking DAW/plugin-host compatibility, and reporting behavior that cannot be validated in CI.
4. **Do not assume self-hosted runners exist.** Prefer GitHub-hosted labels such as `windows-2022`. Use a `self-hosted` runner only after verifying that a matching runner is actually configured and online for this repository. A queued job with no configured runner is not a valid build strategy; switch to an available GitHub-hosted runner.
5. **Use the repository's existing workflows and build configuration first.** Inspect `.github/workflows/`, CMake presets, submodule declarations, and existing scripts before adding a new build path. Avoid duplicating toolchain setup or creating a parallel build system without a concrete need.
6. **Validate on the runner and report evidence.** Check the exact workflow run, job, step results, logs, and uploaded artifact. Never report a build or package as successful merely because a commit was pushed or a workflow was queued. A downloadable deliverable exists only after the package/staging and artifact-upload steps succeed and the artifact is visible.
7. **Follow the repository's Git rules.** In particular, follow the commit/approval rules and remote/branch restrictions in `CLAUDE.md`. Do not publish private or unreleased device work to a public upstream remote.

## Cache-first policy: minimize repeated work everywhere

**Default assumption: an expensive operation should be cached or incrementally reused unless there is a specific correctness or security reason not to do so.** Before running a build or changing CI, inspect the current cache coverage and reuse it. Apply this policy across every relevant workflow and build layer, not only the 88emu workflow.

### Cache the reusable layers

Where applicable to the workflow and platform, actively cache:

- **Package-manager and SDK downloads:** operating-system package downloads, vcpkg/Conan package data, SDK/tool downloads, and other package-manager caches. Prefer supported setup actions' built-in cache options when available.
- **CMake dependency downloads:** CMake `FetchContent`, ExternalProject downloads, vendored dependency archives, and other reproducible third-party download caches. Keep the cache location stable and include dependency manifests/revisions in the key.
- **Git/submodule objects:** avoid repeatedly downloading large submodules when a reliable cache or mirror can be used. Preserve exact pinned gitlink commits; never substitute a moving branch or skip a required submodule to get a cache hit.
- **Compiler results:** use `sccache` or `ccache` for C/C++ compilation where the compiler/toolchain supports it. Wire it through `CMAKE_C_COMPILER_LAUNCHER` and `CMAKE_CXX_COMPILER_LAUNCHER` (or the platform's supported equivalent), and persist the compiler-cache directory between runs. Verify MSVC compatibility before enabling it; do not assume a wrapper works with every toolchain.
- **CMake build trees and incremental outputs:** preserve a stable build directory containing the configured CMake tree, generated build files, object files, precompiled headers, and other safe incremental intermediates. Reuse it for subsequent builds on a compatible runner.
- **Code-generation and asset intermediates:** cache expensive generated files when their full inputs and generator/tool versions can be represented safely in the cache key.
- **Test build products:** reuse compiled test targets and test dependencies. Do not blindly reuse test *results* across changed binaries, source, test data, or environment; test-result caching must be keyed on all relevant inputs and justified.

Use `actions/cache@v4` (or an appropriate setup action with equivalent caching) in GitHub Actions. This repository's active build target is Windows x64; keep compatible cache coverage on the single general Windows x64 CMake job and the focused 88emu workflow.

### Cache-key design and restore strategy

- Use a clear cache namespace and an explicit schema/version salt such as `v1`; bump it when the cache layout or compatibility rules change.
- Include all compatibility dimensions that can change generated objects: `runner.os`, `runner.arch`, compiler/toolchain identity and version, CMake/generator version where relevant, generator, build configuration (Debug/Release), target/product and material CMake options.
- Include hashes of the inputs that govern dependency or build configuration: relevant `CMakeLists.txt` files, `CMakePresets.json`, toolchain files, dependency lock/manifests, and `.gitmodules` / pinned submodule revisions where applicable.
- Prefer a commit-specific primary key so a successful run can save a fresh incremental snapshot, with progressively broader `restore-keys` that still stay within the same OS/architecture/toolchain/configuration family. Do not use a broad fallback that can restore incompatible compiler objects or a different target's CMake cache.
- Remember that GitHub Actions cache entries are immutable. Use a new primary key when inputs advance; use restore prefixes to recover the closest compatible previous cache. For workflows that need more control, use separate restore/save steps and design the save key deliberately.
- Keep cache paths stable across runs (for example, a repository-local `build/` directory and a stable compiler/dependency cache path). Do not change paths unnecessarily between workflow edits.
- Partition Windows x64 caches by runner architecture, compiler/toolset, generator, configuration, and incompatible product-option sets. The general CMake workflow uses one Visual Studio 2022 x64 job; the focused 88emu workflow keeps its own cache namespace. Do not add operating-system or architecture cache matrices.

### Build-loop rules

- Prefer incremental CMake builds and target-specific builds over rebuilding every product. Use the smallest target set that validates the change; run broader validation when the change affects shared code or release readiness.
- Do not delete the build directory or force a clean rebuild by default. Clean/reconfigure only when a toolchain, generator, ABI, CMake option set, dependency revision, or cache integrity issue makes reuse unsafe.
- When a cache hit is available, preserve and use it. When there is a cache miss, let the job build normally and save a new compatible cache for future runs.
- Cache is an optimization, never a correctness dependency. A cache miss must not break the build; stale or corrupt cache state must be discardable. Keep a clean-build path available for diagnosis and periodic verification.
- Do not cache secrets, credentials, signing keys, user data, or transient authentication files. Do not use caches as a replacement for GitHub Actions artifacts: cache entries accelerate future jobs, while artifacts deliver binaries/logs to the user.
- Avoid caching huge, easily recreated final archives or duplicate copies of the same output when artifact upload is the correct mechanism. Keep cache size and restore time under control; caching something that takes longer to restore than to recreate is not useful.
- Do not weaken submodule pinning, tests, compiler checks, or packaging validation to make a cache hit possible.
- If a cache causes a failure, capture the logs, invalidate or narrow the affected key, and retry. Do not repeatedly rerun the same broken cache state.

### Required CI/cache review before implementation

Before changing code or workflows:

1. Inspect all workflows that can build or test the affected code, not just the first matching workflow.
2. Identify existing cache paths, cache keys, restore prefixes, compiler-cache setup, dependency caches, and build-directory reuse.
3. Identify expensive uncached steps (dependency download, submodule transfer, configure, compilation, code generation, tests, packaging).
4. Reuse existing cache infrastructure and add missing compatible caches where the task touches those workflows. Do not assume that one workflow's cache covers another workflow or matrix job.
5. Keep the cache key tied to the actual configuration and explain any intentionally uncached step (for example, a cheap operation, sensitive material, or an output that should be uploaded as an artifact).
6. After the workflow change, verify that Actions reports a cache hit or miss as expected and that the job still builds correctly. Report cache behavior only when it is visible in logs or job output.



## Path-filtered CI: run only the builds affected by a change

The repository uses two distinct build workflows. Preserve this split whenever editing CI:

- **General Windows x64 CMake build** — `.github/workflows/cmake.yml`. It validates shared build configuration and the general product set once with the Windows x64 Visual Studio 2022 preset. Its path allowlist intentionally excludes `source/ronaldo/88emu/**`; that product is validated by its dedicated workflow instead. Push validation runs on `main`; feature-branch validation comes from the pull-request event, avoiding duplicate full builds for the same PR push.
- **88emu focused Windows x64 build** — `.github/workflows/88emu-windows-x64.yml`. Run it for `source/ronaldo/88emu/**`, Roland common/custom-chip code, shared framework/CPU/third-party/CMake code used by 88emu, and top-level build configuration changes. Do not run it for unrelated synth code or documentation-only changes.

The Windows-only policy applies to push, pull-request, nightly, and release validation. Do not add non-Windows or non-x64 jobs to these workflows.

### Required trigger-filter rules

- Use explicit `paths:` allowlists for both `push` and `pull_request`; keep the two lists synchronized.
- Documentation-only edits must not start compiler/build/package jobs. This includes Markdown documentation, `README.md`, `AGENTS.md`, `CLAUDE.md`, and content under `doc/**`, unless a future documented generator/build dependency makes a particular file a real build input.
- Keep the 88emu player guide out of compile triggers. A documentation change to `doc/readme/88emuPlayer.md` alone does not require a binary rebuild.
- A change to workflow/build configuration files may trigger the workflow it configures so that CI changes are validated. Source changes should trigger only workflows whose products depend on those source paths.
- Do not use a broad `source/**` allowlist in a product-specific workflow unless the product genuinely depends on every source subtree. List the product's own source plus its shared dependencies explicitly.
- When adding or moving a source dependency, update the relevant workflow path filters in the same change. Base the filter on the actual CMake target/library dependency graph, not on convenience.
- Keep `workflow_dispatch` for intentional manual validation, even when a push/PR path filter does not match.
- If a change is docs-only, verify that no build workflow was triggered and report that no compile was expected. If a source change is made, verify that the appropriate focused Windows x64 workflow was triggered.

This path filtering complements caching: path filters prevent unnecessary jobs from starting; compatible caches shorten the jobs that legitimately run. Do not use caching as a substitute for correct workflow selection.

## Expected completion report

For repository changes, summarize the commit and changed paths, then link the relevant GitHub Actions run. State whether the runner completed checkout, configuration, compilation, tests, packaging, and artifact upload. Mention cache hits/misses only when verified. Link the actual artifact when available; do not substitute an older artifact for a build that has not produced one.

For changes limited to documentation, state that explicitly and do not claim that a compilation or application test was performed.
