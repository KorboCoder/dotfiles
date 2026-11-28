# Dotfiles Cleanup Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILLS: superpowers:dispatching-parallel-agents (waves), superpowers:using-git-worktrees (one worktree per task), agent-skills:doubt-driven-development (adversarial review after every task and every merge), superpowers:verification-before-completion (no claim without check output). Within a task, follow the implementer conventions of superpowers:subagent-driven-development. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Carry out every **checked** item in the spec without regressing anything that works today, as measured by `scripts/check-stability.sh compare`.

**Architecture:** The work is split into lanes that own disjoint files, so tasks in the same wave run in parallel in separate git worktrees. Each task is checked by a fresh-context adversarial reviewer before it merges into `cleanup/integration`. After each wave merges, an integration reviewer looks for cross-lane breakage. Live-system steps (Phase B) run last, one at a time, by the controller, and only with the user's approval.

**Tech Stack:** chezmoi, Home Manager flake (nixos-25.05 + unstable), zsh + p10k, Neovim 0.12 + lazy.nvim + snacks.nvim, Homebrew.

**Spec:** `docs/superpowers/specs/2026-11-28-dotfiles-cleanup-audit.md`. It is binding: **only items marked `[x]` are in scope.** If an item is `[ ]`, its task step is skipped, and the ledger records `Skipped: <ID> unchecked`.

## Global Constraints

- **Stability gate:** `scripts/check-stability.sh compare` must print `== 0 regression(s)` from the task's worktree. The baseline lives at `<main checkout>/.superpowers/stability/baseline.txt` (the script finds it automatically) and is never re-taken during Phase A.
- **Never touch `$HOME` in Phase A.** No `chezmoi apply`, `home-manager switch`, `brew` writes, `:Lazy clean`/`sync`/`update`, and no edits under `~/.config`. The check script already tests the worktree in a sandbox.
- **Edit only the files your task owns** (its **Files** block). A diff outside them gets rejected.
- **nvim cross-file rule:** to change snacks options or keys from a file other than `snacks.lua`, add a spec fragment in your own file, `{ "folke/snacks.nvim", opts = { ... }, keys = { ... } }`. lazy.nvim merges `opts` tables and appends `keys`. Don't edit `snacks.lua` unless your task owns it.
- **Removing a plugin** means deleting its spec and every keymap, `require`, `dependencies` entry, lualine extension and autocommand that names it. Never just set `enabled = false`.
- **A replaced keymap keeps its lhs.** If the spec says "re-map X to Y", the same keys trigger the new action.
- **Don't edit `lazy-lock.json` by hand.** Stale entries get cleaned in B4.
- **Commit style:** each task makes one commit, `cleanup(<ID…>): <summary>`, ending with:

  ```
  Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
  ```
- **Never commit `.superpowers/`** (it's git-ignored).

## Review Focus

These are the failure modes the check script can't see. Every reviewer probes them.

1. **References left behind somewhere else.** A removed plugin, command or binary is still named outside its spec: `remap.lua`, `autocommands.lua`, lualine `extensions`, `dependencies` lists, `which-key` groups, `tmux.conf`, `dot_hammerspoon`, `yabairc`, `skhd`. `compare` only catches `require`s and `<cmd>` keymaps.
2. **Lua-callback keymaps that call a removed module** inside `function() ... end`. These only fail when the key is pressed. The reviewer greps every removed module name.
3. **zsh behaviour that only shows up interactively:** completion for `kubectl`/`jj`/`k`, the `KUBECONFIG` file set, fzf-tab popups. The reviewer compares old and new with `zsh -i -c` one-liners (Task Z2 spells them out).
4. **Nix attributes that exist but are a different tool** (for example `kubectx` packaging both `kubectx` and `kubens`, `lua` being 5.2 where brew has 5.4, or `coreutils` installing unprefixed `ls` that shadows macOS). The reviewer runs `nix eval` on each new attribute's version and compares it with `brew info`.
5. **Things only one user name has.** `flake.nix` builds `danielvallesteros` and `vali`, and an edit must not break `vali`: `nix build path:./dot_config/home-manager#homeConfigurations.vali.activationPackage`.

---

## Execution model (controller reads this first)

```
Wave 0  (controller)  T0 preflight ───────────────────────────────┐
Wave 1  (parallel)    N1 │ Z1 │ H0 │ H1 │ C1                       │ each: worktree → implement → compare
        merge → integration review I1                             │       → adversarial review → fix loop (≤2)
Wave 2  (parallel)    N2 │ N3 │ N4 │ N5 │ N6 │ Z2 │ H2 (+H3 after H2)    │       → merge into cleanup/integration
        merge → whole-branch review I2                            │
Phase B (sequential, user-gated)  B1 → B2 → B3 → B4 → (B5)  ───────┘
```

- **Branches:** `cleanup/integration` is created from `main` in T0. Each task branches from the **current** `cleanup/integration` into `cleanup/<task-id>`, in a worktree at `../chezmoi-wt/<task-id>` (sibling of the repo; see superpowers:using-git-worktrees).
- **Parallel dispatch:** send every task in a wave in one message with the Agent tool (`isolation: "worktree"` is also fine). Each implementer gets: this plan's Global Constraints, its own task section, the spec items it covers, and `scripts/check-stability.sh`. It doesn't get the other tasks.
- **Adversarial review:** after an implementer reports, dispatch a fresh reviewer with `docs/superpowers/plans/2026-11-28-dotfiles-cleanup/adversarial-review-prompt.md`. Give it the task section, the spec items and the diff (`git diff cleanup/integration...cleanup/<task-id>`). **Don't pass on the implementer's summary or claims.** If the reviewer finds Critical/Important issues, send them back to the same implementer (SendMessage). After 2 rounds, park the task: leave it unmerged, record it in the ledger, and carry on.
- **Merge:** merge approved branches one at a time into `cleanup/integration` (`git merge --no-ff`). Run `compare` on integration after each merge. A merge that produces a regression is reverted, and the task goes back into its fix loop.
- **Ledger:** `.superpowers/sdd/<plan>/progress.md` (create it with the subagent-driven-development workspace script). Each task gets one line: `<ID> | branch | commit | review verdict | compare result`, plus a `Ruling:` line for every judgment call.
- **Model choice:** N1, H2, C1, Z1 and N2 are mechanical (fast model). H0, H1, N3–N6 and Z2 need judgment (standard model). The reviewers and I2 need the most capable model.

---

### Task T0: Preflight (controller, not parallel)

**Files:** `.chezmoiignore`, `.gitignore`, `scripts/check-stability.sh`, `docs/**` (all already written, but not committed yet)

- [ ] **Step 1: Make sure the user's WIP is accounted for.** `git status --short` lists 4 modified nvim files the user changed before this plan. **Ask the user** whether to commit them as-is (`wip: nvim remaps`), or stop. Don't stash or discard them.
- [ ] **Step 2: Commit the tooling on `main`:** `git add .chezmoiignore .gitignore scripts docs && git commit -m "chore: add cleanup plan and stability checks"`.
- [ ] **Step 3: Confirm chezmoi ignores the repo-only dirs.** Run `chezmoi managed | grep -E '^(docs|scripts)'`. Expected: no output.
- [ ] **Step 4: Retake the baseline.** Run `scripts/check-stability.sh baseline`. Expected: the FAIL lines match the spec's "Known failures" list exactly. If any FAIL isn't on that list, stop and tell the user.
- [ ] **Step 5:** `git branch cleanup/integration main`, then create the ledger.

---

### Task N1: Delete disabled nvim specs — Wave 1

**Spec:** N1. **Files:** `dot_config/nvim/lua/vali/plugins/{ai,ui,coding,go,navigation,editing,treesitter,misc}.lua`. Delete `plugins/neorg.lua`, `plugins/obsidian.lua`, `ftplugin/norg.vim` and `lua/.DS_Store`.

- [ ] **Step 1: List the targets.** Run `grep -n 'enabled = false' dot_config/nvim/lua/vali/plugins/*.lua`. Every hit must be one of the specs listed in N1. If a hit isn't listed, leave it and record a Ruling.
- [ ] **Step 2: Delete** each listed spec table, plus any helper locals, keymaps or `require`s used only by it in the same file.
- [ ] **Step 3: Verify.** Run `scripts/check-stability.sh --no-hm compare`. Expected:
  - `0 regression(s)`
  - `FIXED` for the 9 `nvim.require.*` entries (harpoon.mark, harpoon.ui, portal, precognition, project_nvim, sniprun, spectre, tiny-inline-diagnostic, ts_context_commentstring.internal)
  - `METRIC nvim.plugins.disabled 22 -> 0`
  - `REMOVED nvim.plugin.*` lines only for N1 plugins
- [ ] **Step 4: Commit** `cleanup(N1): delete disabled plugin specs`.

### Task Z1: zsh dead code — Wave 1

**Spec:** Z1a, Z1b. **Files:** `dot_zshrc` only.

- [ ] **Step 1: Delete** the lines listed under Z1a and the `compinit` line from Z1b. Keep everything else in its current order, including the p10k instant-prompt block at the top.
- [ ] **Step 2: Verify.** Run `scripts/check-stability.sh --no-hm compare`. Expected:
  - `0 regression(s)`
  - every `tool.*` still PASSes (`tool.ruby` still resolves through rbenv, `tool.go` through gvm)
  - `zsh.completion.{compdef,_kubectl,_jj}` still PASS, which proves removing `compinit` was safe
  - `zsh.kubeconfig` not CHANGED
- [ ] **Step 3: Commit** `cleanup(Z1): remove dead shell setup`.

### Task H0: bump the nix inputs — Wave 1

**Spec:** H0. **Files:** `dot_config/home-manager/flake.nix`, `dot_config/home-manager/flake.lock`, `dot_config/home-manager/overlays/neovim.nix` (and `flake.nix`'s `overlays` line, if the overlay is dropped).

- [ ] **Step 1:** Change the `nixpkgs` url to `github:NixOS/nixpkgs/nixos-26.05` and the `home-manager` url to `github:nix-community/home-manager/release-26.05`. Then run `nix flake update --flake path:./dot_config/home-manager`.
- [ ] **Step 2: Check whether the neovim overlay is still needed.** Run `nix eval --raw path:./dot_config/home-manager#homeConfigurations.$USER.pkgs.neovim-unwrapped.version`, and the same against 26.05 with the overlay disabled. If 26.05 ships ≥ 0.12.4, delete the overlay and the `overlays = [...]` line. Otherwise keep it and record a Ruling.
- [ ] **Step 3: Verify.** Run `scripts/check-stability.sh compare`. Expected:
  - `0 regression(s)` and `PASS hm.build`
  - fix every HM option rename or deprecation warning in the build log (`grep -i 'warning\|renamed\|deprecated' `)
  - `nvim --version` from the built generation's `home-path/bin/nvim` is ≥ 0.12.4
- [ ] **Step 4:** Build `vali`, then commit `cleanup(H0): bump nixpkgs/home-manager to 26.05`.

### Task H1: HM shell fixes — Wave 1

**Spec:** H1a, H1b, H1c, (H1d). **Files:** `dot_config/home-manager/modules/shell.nix`, `dot_config/home-manager/modules/docker.nix`.

- [ ] **Step 1: H1a.** In `initContent`, move `export NIX_PREFIX="$HOME/.nix-profile"` above the `export FPATH=...` line.
- [ ] **Step 2: H1b and H1c.** Remove `zsh-autosuggestions`, `zsh-syntax-highlighting` and `zsh-autocomplete` from `home.packages`. Remove `docker` from `docker.nix`. Do H1d (neofetch) only if it's checked.
- [ ] **Step 3: Verify.** Run `scripts/check-stability.sh compare` (with HM). Expected:
  - `0 regression(s)`
  - `PASS hm.build`
  - `tool.docker` CHANGED to `/usr/local/bin/docker` (OrbStack)
  - `zsh.fpath` PASS
  - `METRIC hm.bin_count` may drop
- [ ] **Step 4: Check the built zshrc.** Run `grep -n 'NIX_PREFIX\|FPATH' $(nix build --no-link --print-out-paths path:./dot_config/home-manager#homeConfigurations.$USER.activationPackage)/home-files/.config/zsh/.zshrc`. Expected: the `NIX_PREFIX` export comes before `FPATH`.
- [ ] **Step 5:** Build `vali` as well (Review Focus 5), then commit `cleanup(H1): fix FPATH order, drop redundant zsh/docker pkgs`.

### Task H2: brew → nix packages — Wave 2 (after H0 merges)

**Spec:** H2a, H2b, (H2c). **Files:** create `dot_config/home-manager/modules/cli.nix`; modify `dot_config/home-manager/home.nix` (the imports list) and `dot_config/home-manager/modules/macos.nix`.

**Interfaces:** produces the module `./modules/cli.nix`, in the same shape as `modules/git.nix` (`{ pkgs, ... }: { home.packages = with pkgs; [ ... ]; }`). H2c items come from `pkgs-unstable` and use the argument pattern from `modules/jj.nix`.

- [ ] **Step 1: Confirm each attribute exists and note its version.** For every name in H2a/H2b, run `nix eval --raw path:./dot_config/home-manager#homeConfigurations.$USER.pkgs.<attr>.version`. If that path doesn't work, use `nix eval --raw nixpkgs/<locked rev>#<attr>.version`. Compare against `brew info --json=v2 <formula> | jq -r '.formulae[0].versions.stable'`. If a major version differs, or the attribute is missing, record a Ruling and leave that package on brew. Keep the table in the commit message body.
- [ ] **Step 2: Write `modules/cli.nix`,** add `./modules/cli.nix` to the `imports` in `home.nix`, and add `sketchybar` to `macos.nix`.
- [ ] **Step 3: Verify.** Run `scripts/check-stability.sh compare`. Expected: `0 regression(s)` and `PASS hm.build`. `tool.*` paths don't change yet, because brew still exists and the HM generation isn't active. That's expected.
- [ ] **Step 4: Confirm every binary is in the build.** Run `ls $(nix build --no-link --print-out-paths path:./dot_config/home-manager#homeConfigurations.$USER.activationPackage)/home-path/bin | grep -xE 'gh|shellcheck|gpg|tofu|csvlens|exercism|zig|lua|pipx|ansible|kubectx|kubens|kubectl|kubebuilder|sketchybar|gls'`. Expected: each one appears (coreutils-prefixed supplies `gls`). Also run `ls <out>/home-path/bin | grep -xE "ls|cat|cp|mv|rm|date"`. Expected: no output, so nothing shadows a macOS tool.
- [ ] **Step 5:** Build `vali`, then commit `cleanup(H2): manage CLI tools with home-manager`.

### Task C1: chezmoi orphans — Wave 1

**Spec:** C1, (C2). **Files:** delete `dot_config/{lvim,ranger,wezterm,zellij}`, `dot_config/starship.toml` and `dot_hammerspoon/executable_focus-wezterm.sh`.

- [ ] **Step 1: Look for references** to the removed things anywhere else in the repo: `grep -rn 'lvim\|ranger\|wezterm\|zellij\|starship\|focus-wezterm' --exclude-dir=.git --exclude-dir=docs .`. Expected hits: only commented lines in `dot_hammerspoon/init.lua` and the `WEZTERM_EXECUTABLE` block in `dot_zshrc`. Z1 owns `dot_zshrc`, so leave that block alone and record it in the ledger as a follow-up.
- [ ] **Step 2: `git rm -r`** the paths.
- [ ] **Step 3: Verify.** Run `scripts/check-stability.sh --no-hm compare`. Expected: `0 regression(s)` and `chezmoi.dryrun` PASS.
- [ ] **Step 4: Commit** `cleanup(C1): drop configs for uninstalled tools`.

### Integration I1 (controller, after Wave 1 merges)

- [ ] Run `scripts/check-stability.sh compare` on `cleanup/integration`. Expected: `0 regression(s)`.
- [ ] Dispatch the adversarial reviewer on `git diff main...cleanup/integration` with **contract = all Wave 1 spec items plus the Review Focus list**. Its specific job is cross-lane interactions, for example whether Z1's removals and H1's `initContent` reorder still leave `NIX_PREFIX`, `FPATH` and `compinit` in a working order.

---

### Task N2: coding.lua / test.lua — Wave 2

**Spec:** N2a–N2d. **Files:** `dot_config/nvim/lua/vali/plugins/coding.lua`, `dot_config/nvim/lua/vali/plugins/test.lua`.

- [ ] **Step 1:** Remove Comment.nvim, registers.nvim and FixCursorHold (from the neotest `dependencies`).
- [ ] **Step 2:** Change `<leader>fp` to `function() Snacks.picker.yanky() end`, keeping its desc.
- [ ] **Step 3: Verify.** Run `scripts/check-stability.sh --no-hm compare`. Expected: `0 regression(s)`. The REMOVED lines should be exactly `Comment.nvim`, `registers` and `FixCursorHold.nvim`.
- [ ] **Step 4: Check built-in commenting.** Run `nvim --headless -c 'lua print(vim.fn.maparg("gcc","n") ~= "" and "ok" or "missing")' +qa` with `XDG_CONFIG_HOME=$PWD/dot_config`. Expected: `ok`.
- [ ] **Step 5: Commit** `cleanup(N2): drop superseded editing plugins`.

### Task N3: git.lua — Wave 2

**Spec:** N3a, N3b, (N3c, N3d). **Files:** `dot_config/nvim/lua/vali/plugins/git.lua` only. (If N3d removes fugitive, the `"fugitive"` lualine extension at `ui.lua:203` is removed by **N5**, which owns ui.lua and gets that step added when N3d is checked.)

- [ ] **Step 1:** Remove blame.nvim. Set `<leader>gb` → `<cmd>Gitsigns blame_line<CR>`.
- [ ] **Step 2:** Remove rhubarb and fubitive. Add a snacks spec fragment with `{ "<leader>go", function() Snacks.gitbrowse() end, mode = { "n", "v" }, desc = "Open in browser" }`, and delete the old `<leader>go` key from the fugitive spec.
- [ ] **Step 3: Verify.** Run `scripts/check-stability.sh --no-hm compare`. Expected: `0 regression(s)`, and `nvim.keymaps` stays PASS, so there's no dangling `:GBrowse`/`:BlameToggle`.
- [ ] **Step 4: Commit** `cleanup(N3): consolidate git plugins`.

### Task N4: telescope → snacks — Wave 2

**Spec:** N4a, N4b, (N4c). **Files:** `dot_config/nvim/lua/vali/plugins/telescope.lua` (delete the file if nothing is left in it) and `dot_config/nvim/lua/vali/remap.lua`. **`remap.lua` contains the user's WIP from T0 Step 1. Change only the telescope lines (`remap.lua:54`, `:62`).**

- [ ] **Step 1: Write down the old keys.** In `telescope.lua`, list every key and its action. Each one gets a snacks equivalent added as a snacks spec fragment in `telescope.lua`, or in `remap.lua` if that's where the key was. The exception is `<leader>fg`, which `snacks.lua` already maps.
- [ ] **Step 2:** In `remap.lua`, replace `local builtin = require('telescope.builtin')` and its uses with `Snacks.picker.lines` etc. If you can't map a key, record a Ruling.
- [ ] **Step 3: Verify.** Run `scripts/check-stability.sh --no-hm compare`. Expected: `0 regression(s)`, REMOVED `telescope-fzf-native.nvim`, `telescope-undo.nvim` and `telescope-file-browser.nvim`. `telescope.nvim` itself stays when N4c is unchecked, because yaml-companion depends on it.
- [ ] **Step 4: Compare the keys.** Run this before and after (on `cleanup/integration` and on your branch):

  ```
  nvim --headless -c 'lua for _,m in ipairs(vim.api.nvim_get_keymap("n")) do if m.lhs:match("^ f") then print(m.lhs) end end' +qa
  ```

  Expected: the same set of lhs.
- [ ] **Step 5: Commit** `cleanup(N4): finish telescope→snacks migration`.

### Task N5: ui.lua / ai.lua — Wave 2

**Spec:** N5a, (N5b–N5f). **Files:** `dot_config/nvim/lua/vali/plugins/ui.lua`, `dot_config/nvim/lua/vali/plugins/ai.lua`.

- [ ] **Step 1:** Remove the dressing spec (`ui.lua:5`) and the dressing dependency (`ai.lua:39`). Add `{ "folke/snacks.nvim", opts = { input = { enabled = true } } }` to `ui.lua`.
- [ ] **Step 2:** Do each checked item from N5b–N5f. Each replacement keeps the old lhs.
- [ ] **Step 3: Verify.** Run `scripts/check-stability.sh --no-hm compare`. Expected: `0 regression(s)`. Also run `nvim --headless -c 'lua print(Snacks.config.input.enabled)' +qa` (with `XDG_CONFIG_HOME`). Expected: `true`.
- [ ] **Step 4: Commit** `cleanup(N5): consolidate UI plugins on snacks`.

### Task N6: lsp.lua / misc.lua — Wave 2

**Spec:** N6a, N6b, N6e, (N6c, N6d, N6f). **Files:** `dot_config/nvim/lua/vali/plugins/lsp.lua`, `dot_config/nvim/lua/vali/plugins/misc.lua`, plus `plugins/coding.lua:507-526` **only if N6f is checked.** In that case, run N6 after N2 merges, not in parallel with it.

- [ ] **Step 1:** Remove `rust-tools.nvim` and `omnisharp-extended-lsp.nvim` from the lspconfig `dependencies`, along with any commented-out setup that refers to them.
- [ ] **Step 2: N6e.** Make the `gm` key on markdown-preview `{ "gm", "<cmd>MarkdownPreviewToggle<cr>", ft = "markdown", desc = ... }`.
- [ ] **Step 3: Verify.** Run `scripts/check-stability.sh --no-hm compare`. Expected: `0 regression(s)` and `FIXED nvim.keymap.n:gm->MarkdownPreviewToggle`.
- [ ] **Step 4: Commit** `cleanup(N6): drop archived LSP helpers, scope gm to markdown`.

### Task Z2: zsh startup performance — Wave 2

**Spec:** Z2a, (Z2b). **Files:** `dot_zshrc` only.

**Interfaces:** cache dir `${XDG_CACHE_HOME:-$HOME/.cache}/zsh/`, cache files `_kubectl` and `_jj`. Regenerate a file when it's missing or older than `$(whence -p kubectl)` / `$(whence -p jj)` (zsh `-nt` test).

- [ ] **Step 1: Implement** the caching. Build `KUBECONFIG` with `${(j.:.)${(f)"$(print -l ~/.kube/**/*.(yaml|yml)(N.))"}}`, or something equivalent, and keep the file order the same as `find` produces.
- [ ] **Step 2: Verify.** Run `scripts/check-stability.sh --no-hm compare`. Expected:
  - `0 regression(s)`
  - `METRIC zsh.startup_ms` lower than the baseline
  - `zsh.completion._kubectl` / `_jj` still PASS
  - `zsh.kubeconfig` **not CHANGED** (same files, same order; Review Focus 3)
- [ ] **Step 3: Check that the cache refreshes.** `touch` a newer fake `kubectl` earlier on PATH in a subshell and confirm the cache file is regenerated. The reviewer repeats this.
- [ ] **Step 4: Commit** `cleanup(Z2): cache completions, faster KUBECONFIG`.

### Task H3 (only if H3 is checked): mise — Wave 2, after H2 merges (both edit `home.nix`)

**Spec:** H3. **Files:** `dot_config/home-manager/modules/shell.nix`, `dot_config/home-manager/home.nix`.

- [ ] Add `programs.mise = { enable = true; enableZshIntegration = true; globalConfig.tools = { node = "22"; python = "3.13"; go = "1.26"; ruby = "3.4"; lua = "5.4"; }; };` and remove `pyenv` and `fnm` from `home.packages`.
- [ ] Verify with `compare` (with HM): `0 regression(s)` and `PASS hm.build`. `tool.*` paths only change after B5.
- [ ] Commit `cleanup(H3): add mise`.

### Integration I2: whole-branch review (controller)

- [ ] Run `scripts/check-stability.sh compare` on `cleanup/integration`. Expected: `0 regression(s)`. Every FIXED/REMOVED line should match a checked spec item. Paste the output into the ledger.
- [ ] Dispatch the adversarial reviewer (most capable model) on `git diff main...cleanup/integration`. **Contract:** the whole spec (checked items), the Global Constraints and the Review Focus. Fix loop as above.
- [ ] Give the user a summary: the spec items done, skipped and parked, plus the compare output. **Stop and wait for the user's OK before Phase B.**

---

## Phase B — live system (controller only, sequential, ask before each step)

Each B step:
1. Show the exact commands and what they change.
2. Get an explicit yes.
3. Run them.
4. Run `scripts/check-stability.sh compare` from the **main checkout**.
5. Record the result in the ledger.

A regression stops Phase B. The rollback for each step is listed with it.

- [ ] **B1:** (The live checkout is on `cleanup/integration`.) `git checkout main && git merge --no-ff cleanup/integration`, then `chezmoi diff` (show it to the user), then `chezmoi apply`. Expected: `chezmoi.verify` PASS. Rollback: `git revert -m1 HEAD && chezmoi apply`.
- [ ] **B2:** `home-manager switch --flake ~/.config/home-manager#$USER`. Expected: `0 regression(s)`. `tool.docker` now resolves to OrbStack. Rollback: `home-manager generations`, then activate the previous generation.
- [ ] **B3:** Uninstall in the batches from the spec: B3a, then B3b, then B3c if checked. After B3a, every `tool.*` that used to resolve to `/opt/homebrew/bin` must now resolve to `~/.nix-profile/bin` (CHANGED, not REGRESSION). Run `brew autoremove` last and show its list before confirming. Rollback: `brew install <names>`.
- [ ] **B4:** `nvim --headless "+Lazy! clean" +qa`, then `chezmoi re-add ~/.config/nvim/lazy-lock.json` (lazy writes the lockfile in $HOME, not in the source), then commit it (`cleanup(B4): prune lockfile`). Expected: `compare` shows 0 regressions.
- [ ] **B5** (only if checked): follow the spec. Ask once per directory before each `rm -rf`. Before removing anything, confirm `tool.node/python3/go/ruby` resolve under `~/.local/share/mise`.
- [ ] **Finish:** re-take the baseline (`scripts/check-stability.sh baseline`) so future work starts from the cleaned state. Ask the user before `git push`.

---

## Added during execution (2026-11-28)

These tasks came out of reviews. The controller's rulings are in the ledger.

### Task L1: migrate the lazygit config — Wave 2

**Why:** H0 moved lazygit from 0.53.0 to 0.66.3, and 0.66 rewrites `config.yml` on first launch (`git.paging` → `git.diffRenderers`, plus some reformatting). Every `chezmoi apply` would undo that and lazygit would redo it.
**Files:** `dot_config/lazygit/config.yml` only.

- [ ] **Step 1:** Get the new lazygit binary from the merged generation: `nix build --no-link --print-out-paths path:./dot_config/home-manager#homeConfigurations.$USER.activationPackage` gives `<out>`, and the binary is `<out>/home-path/bin/lazygit`.
- [ ] **Step 2:** Make a sandbox: a temp dir with `XDG_CONFIG_HOME=$T/cfg` holding a copy of the repo `config.yml` at `$T/cfg/lazygit/config.yml`. Inside a throwaway git repo, run lazygit 0.66.3 under a pty, `script` style, and quit it. Then diff the migrated file against the original.
- [ ] **Step 3:** Rewrite the repo `config.yml` into the new schema, with the same settings and meaning. Keep the user's comments. Use the migrated keys, not a byte copy, when the migration loses comments.
- [ ] **Step 4: Verify.** Running lazygit 0.66.3 on the new repo config must leave the file **byte-identical** (no migration happens). Also run `scripts/check-stability.sh --no-hm compare`: 0 regressions.
- [ ] **Step 5:** Commit `cleanup(L1): migrate lazygit config to 0.66 schema`.

### Task H4: shell.nix tidy-ups — Wave 2, after I1

**Why:**
- H1a's premise was wrong. `$NIX_PREFIX/share/zsh-completions` never existed; nixpkgs puts zsh-completions in `share/zsh/site-functions`, which HM already adds to `fpath`.
- HM 26.05 deprecates a relative `programs.zsh.dotDir`.

**Files:** `dot_config/home-manager/modules/shell.nix`, and also `dot_config/home-manager/home.nix` lines 46-47 (dead commented-out imports) as long as H2 has merged first.

- [ ] Delete the `export FPATH="$NIX_PREFIX/share/zsh-completions:$FPATH"` line from `initContent`. Keep `NIX_PREFIX`, since p10k sourcing uses it.
- [ ] Change `dotDir = ".config/zsh";` to `dotDir = "${config.xdg.configHome}/zsh";`, adding `config` to the module's arguments. Check that the built `.zshenv` still exports `ZDOTDIR=$HOME/.config/zsh`, or the same absolute path, and that the build log no longer has the dotDir `trace: warning`.
- [ ] Verify: run `scripts/check-stability.sh compare` (HM): 0 regressions, `zsh.fpath` PASS. Build `vali` too.
- [ ] Commit `cleanup(H4): drop dead FPATH line, absolute zsh dotDir`.

### Z2 additions

`dot_zshrc` also loses the `WEZTERM_EXECUTABLE` block (wezterm isn't installed; C1 removed its config) and the stale `# Fix starship load wrapping issue` comment. Keep the `LC_ALL` export under it.

### Spec corrections found during execution

- **N2d dropped:** `Snacks.picker.yanky` doesn't exist.
- **H1a was a no-op:** handled by H4.
- **ts-comments was actually enabled:** a duplicate `enabled` key.
- **New optional item Y1** (unchecked): migrate `dot_config/yazi` to the yazi 26 schema, then re-pin `nixpkgs-unstable`.
