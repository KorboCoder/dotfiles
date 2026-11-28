# Dotfiles Cleanup — Audit & Spec

Audited 2026-11-28 on `danielvallesteros`'s Mac (chezmoi source `~/.local/share/chezmoi`, nix 2.31, Neovim 0.12.4 via HM overlay).

**How to use this file:** every change has an ID and a checkbox. **`[x]` = approved, `[ ]` = not doing it.** Agents implement only checked items. Edit the boxes before running the plan. Pre-checked items are the low-risk recommendations; unchecked ones are taste calls or destructive actions that need your sign-off.

Stability is measured by `scripts/check-stability.sh` (see the plan). The baseline taken on 2026-11-28 is the definition of "currently working": a change is acceptable when `compare` reports 0 regressions.

## Baseline state (2026-11-28)

- **chezmoi is in sync.** `chezmoi verify` passes, `chezmoi status` is empty and the local branch is level with `origin/main`. Before this work, 4 nvim files (`lazy-lock.json`, `autocommands.lua`, `git-utils.lua`, `remap.lua`) were modified but uncommitted.
- **zsh** starts clean, with a median startup of about 650 ms. The `_encode`/`_decode` errors seen in Claude Code's shell come from its shell snapshot, which copies gvm's `cd` override without gvm's helpers. They don't happen in a real zsh.
- **nvim:** 102 plugins are enabled and 22 disabled. All of them load headless and startup takes about 205 ms.
- **Known failures in the baseline** (they're tolerated, and fixing them counts as a win):
  - `nvim.keymap.n:gm->MarkdownPreviewToggle`: `gm` is mapped globally, but the command only exists in markdown buffers.
  - `nvim.require.*` for harpoon, portal, precognition, project_nvim, sniprun, spectre, tiny-inline-diagnostic and ts_context_commentstring: `require`s left inside disabled specs.
  - `nvim.require.nvim-treesitter.configs`: **false positive.** It's guarded by `has('nvim-0.12') == 0`, so it never runs on Neovim 0.12. Leave it unless you're editing that block anyway.

---

## N — Neovim (`dot_config/nvim/`)

### N1 Delete disabled plugin specs
- [x] **N1** Delete every spec with `enabled = false`, together with the config, keymaps and `require`s that only existed for it:
  - `ai.lua`: avante
  - `ui.lua`: barbecue + nvim-navic, mini.animate, precognition, smear-cursor
  - `coding.lua`: codeium, glance, mini.comment, refactoring, sniprun, tiny-inline-diagnostic, ts-context-commentstring, ts-comments
  - `go.lua`: gopher
  - `navigation.lua`: harpoon, portal
  - `neorg.lua`: neorg (delete the file and `ftplugin/norg.vim`)
  - `editing.lua`: nvim-spectre
  - `obsidian.lua`: obsidian (delete the file)
  - `treesitter.lua`: playground
  - `misc.lua`: project.nvim, undotree
  - Also delete `lua/.DS_Store`.

  Acceptance: `nvim.plugins.disabled` is 0, the 9 baseline `nvim.require.*` failures for disabled plugins are FIXED (not `nvim-treesitter.configs`), and any `REMOVED nvim.plugin.*` line names a plugin from this list. Only `ts-comments.nvim` can show up there, because lazy loads it despite `enabled = false`.

### N2 Obsolete / superseded (coding.lua, test.lua)
- [x] **N2a** Remove `numToStr/Comment.nvim`. Neovim ≥0.10 has `gc`/`gcc` built in. Any custom Comment.nvim keymaps must be re-pointed at the built-in `gc` operator.
- [x] **N2b** Remove `tversteeg/registers.nvim`. Yanky plus `Snacks.picker.registers` (`<leader>s"`) cover it.
- [x] **N2c** Remove `antoinemadec/FixCursorHold.nvim` from the neotest dependencies (it hasn't been needed since Neovim 0.8).
- [x] **N2d** Point yank history at `Snacks.picker.yanky()` instead of `telescope.extensions.yank_history` (`<leader>fp`, `coding.lua:286`).

### N3 Git plugins (git.lua)
- [x] **N3a** Remove `blame.nvim`. Re-map `<leader>gb` to `Gitsigns blame_line` (or `Gitsigns blame`).
- [x] **N3b** Remove `vim-rhubarb` and `vim-fubitive`. Re-map `<leader>go` (n, v) to `Snacks.gitbrowse()`, so `<leader>go` and `<leader>gB` do the same thing.
- [ ] **N3c** Replace `lazygit.nvim` with `Snacks.lazygit` (keep the `<leader>gg`-style keys; `<space>gC` → `Snacks.lazygit.log_file()`).
- [ ] **N3d** Remove `diffview.nvim` (keep fugitive's `Gvdiffsplit`).

### N4 Telescope → snacks.picker (telescope.lua, remap.lua)
- [x] **N4a** Delete the telescope spec and its extensions (`fzf-native`, `undo`, `file_browser`) from `telescope.lua`. Telescope may stay installed only as a dependency of `yaml-companion` (`lsp.lua:372`).
- [x] **N4b** Remove the duplicate `<leader>fg` (keep the snacks one, `snacks.lua:47`). Map `<leader>ft` (`remap.lua:62`, `current_buffer_fuzzy_find`) to `Snacks.picker.lines()`. Map telescope-undo to `Snacks.picker.undo()`, keeping its key if it had one. Map file_browser to `oil` or `Snacks.picker.files`.
- [ ] **N4c** Remove `yaml-companion` too, which drops telescope entirely.

### N5 UI consolidation (ui.lua, ai.lua)
- [x] **N5a** Remove `stevearc/dressing.nvim` (archived) from `ui.lua:5` and from the dependency list at `ai.lua:39`. Enable `input = { enabled = true }` in snacks, using a spec fragment in `ui.lua` (see the plan's Global Constraints).
- [ ] **N5b** Replace `zen-mode.nvim` with `Snacks.zen` (`gz` → `Snacks.zen()`).
- [ ] **N5c** Replace `indent-blankline.nvim` with `Snacks.indent`.
- [ ] **N5d** Replace `vim-illuminate` with `Snacks.words` (with `]]`/`[[` jump keys).
- [ ] **N5e** Keep only one of `vimade` / `colorful-winsep`.
- [ ] **N5f** Remove `videre.nvim` and its deps (`xml2lua`, `graph_view_*` parsers).

### N6 LSP / misc (lsp.lua, misc.lua)
- [x] **N6a** Remove `simrat39/rust-tools.nvim` (archived; its setup is already commented out at `lsp.lua:314`).
- [x] **N6b** Remove `Hoffs/omnisharp-extended-lsp.nvim`. `roslyn.nvim` is the C# LSP.
- [ ] **N6c** Remove `fidget.nvim` (noice already shows LSP progress).
- [ ] **N6d** Markdown: remove `glow.nvim`, keeping `render-markdown` and `markdown-preview`.
- [x] **N6e** Fix the global `gm` mapping: make it buffer-local to markdown (`ft = "markdown"` on the key) so it stops being a dead mapping elsewhere. Acceptance: the baseline FAIL `nvim.keymap.n:gm->MarkdownPreviewToggle` is FIXED.
- [ ] **N6f** Remove `wtf.nvim`, `compiler.nvim` + `overseer.nvim`, `nvim-jenkinsfile-linter` and `vim-mustache-handlebars` (only if you don't use them).

---

## Z — zsh (`dot_zshrc`)

- [x] **Z1a** Delete dead code:
  - `source ~/.rvm/scripts/rvm` (rvm has no rubies; rbenv has 3.4.9)
  - the whole `goenv` block (`goenv` isn't on PATH, so it never runs)
  - the `/Users/vali/.gvm` line
  - the nvm block (`/opt/homebrew/opt/nvm` doesn't exist)
  - `export LC_CTYPE="C"` (`LC_ALL` overrides it)
  - `HISTFILESIZE` (a bash variable)
  - the commented-out python aliases and `JAVA_HOME` lines
- [x] **Z1b** Delete the duplicate `autoload -U compinit && compinit -u`. Home Manager runs compinit before it sources `~/.zshrc`, and jj/kubectl completions only need `compdef`.
- [x] **Z2a** Cache slow startup work: `kubectl completion zsh` and `jj util completion zsh` go to files under `${XDG_CACHE_HOME:-$HOME/.cache}/zsh/`, regenerated when the binary is newer than the cache. Build `KUBECONFIG` with a zsh glob instead of `find | xargs`, keeping the same set of files. Acceptance: `zsh.startup_ms` goes down, and `kubectl`/`jj` completion still works.
- [ ] **Z2b** Remove the gvm `source` line (go toolchains then come from mise; see D1).

## H — Home Manager (`dot_config/home-manager/`)

- [x] **H0** Bump the flake from `nixos-25.05`/`release-25.05` (locked September 2025) to `nixos-26.05`/`release-26.05`; both branches exist as of 2026-11-28. Then run `nix flake update`. Leave `home.stateVersion = "25.05"` as it is. **Why:** on the current pin, moving tools off brew would downgrade them (gh 2.72 vs brew 2.103, kubectl 1.33 vs 1.36, gemini-cli 0.1.5 vs 0.6.1). Also check the neovim overlay (`overlays/neovim.nix`, pinned to 0.12.4) still builds, and drop it if 26.05 already ships ≥0.12.4. `crush` isn't in 25.05; check for it in 26.05 or unstable.

- [x] **H1a** `modules/shell.nix` `initContent`: export `NIX_PREFIX` before the line that builds `FPATH` from it. Right now `FPATH` gets `/share/zsh-completions`, and `zsh.fpath` only passes because of entries added elsewhere.
- [x] **H1b** Remove the packages that `programs.zsh` already provides or that are never loaded: `zsh-autosuggestions`, `zsh-syntax-highlighting` and `zsh-autocomplete` (it conflicts with fzf-tab and is never sourced).
- [x] **H1c** Remove `docker` from `modules/docker.nix`. OrbStack provides the docker CLI and compose (`/usr/local/bin/docker`). Keep `lazydocker`.
- [ ] **H1d** Remove `neofetch` (you've moved to fastfetch).
- [x] **H2a** Add a `modules/cli.nix` with the brew formulae being migrated: `gh shellcheck gnupg coreutils-prefixed opentofu csvlens exercism zig lua5_4 pipx kubectx kubectl kubebuilder` (`coreutils-prefixed`, not `coreutils`, which would shadow macOS `ls`/`cat`; `lua5_4`, not `lua`, which is 5.2 in nixpkgs). Import it from `home.nix`.
- [x] **H2b** Add `sketchybar` to `modules/macos.nix`, next to yabai/skhd.
- [ ] **H2c** Add `crush` and `gemini-cli` from `pkgs-unstable`.
- [ ] **H3** **D1 — version managers → mise:** add `programs.mise` (zsh integration on) with a declared global toolset for node 22, python 3.13, go 1.26, ruby 3.4 and lua. Remove `pyenv` and `fnm` from `home.packages`. Pairs with Z2b and B5.

## C — chezmoi repo hygiene

- [x] **C1** Delete source dirs for tools that aren't installed: `dot_config/lvim`, `dot_config/ranger`, `dot_config/wezterm`, `dot_config/zellij`, `dot_config/starship.toml`, plus `dot_hammerspoon/executable_focus-wezterm.sh` (its only caller is commented out). This doesn't delete anything in `$HOME`.
- [ ] **C2** Delete `dot_config/iterm_colors` and `dot_config/itermconfig` (only if you no longer use iTerm).
- [ ] **C3** Bring unmanaged configs under chezmoi: `alacritty sketchybar zed k9s bat lazydocker opencode`. **These must be secret-scanned first.** Any file with tokens, keys or auth becomes a `private_` file without the secret, or is skipped.

## B — Live system (after merge; each step needs your explicit OK at run time)

- [x] **B1** Merge to `main`, then `chezmoi diff` (show it to the user), `chezmoi apply` and `chezmoi verify`.
- [x] **B2** `home-manager switch --flake ~/.config/home-manager#$USER`.
- [x] **B3a** `brew uninstall` the formulae now provided by nix (H2a/H2b): `gh shellcheck gnupg coreutils opentofu csvlens exercism zig lua pipx kubectx kubernetes-cli kubebuilder sketchybar`. Not `ansible`: it stays on brew, because nixpkgs only has ansible-core. Losses noted: brew coreutils also linked unprefixed `shuf`/`ptx` (nix only has `gshuf`/`gptx`), and pipx's brew-python shared venv dangles after `brew autoremove` (no apps are installed). After uninstalling, run `gpgconf --kill all` so no brew-2.5 gpg-agent/keyboxd keeps running.
- [x] **B3b** `brew uninstall` the redundant/unused ones: `rust` (nix `cargo` stays; rustup is optional), `docker-compose`, `omnisharp`, `thefuck`, `tmux-fingers` (commented out in `tmux.conf`). **Leave both gcloud casks alone:** on this machine `gcloud-cli` is a rename shim into `Caskroom/google-cloud-sdk/461.0.0`, so uninstalling `google-cloud-sdk` would remove gcloud/bq/gsutil. Removing `rust` also removes `rustc`/`rustfmt`/`clippy`; `cargo build` still works through nix cargo. Then untap the taps that are now unused (`omnisharp/omnisharp-roslyn`, `morantron/tmux-fingers`, `felixkratz/formulae`) and run `brew autoremove`.
- [ ] **B3c** `brew uninstall` the build tools you asked for directly: `cmake automake autoconf libtool gcc bear pkgconf zlib libyaml lz4 openssl@3`. Use `nix develop` shells per project instead.
- [x] **B4** `nvim --headless "+Lazy! clean" +qa` to delete the plugin dirs of removed specs. Commit the `lazy-lock.json` that results.
- [ ] **B5** **D1 live part:** `mise install`, confirm `tool.node/python3/go/ruby` resolve to mise, then delete `~/.gvm ~/.rvm ~/.goenv ~/.nvm ~/.asdf ~/.rbenv ~/.pyenv` and `brew uninstall asdf rbenv`. **Irreversible.** Ask once per directory.

## Out of scope
- GUI casks stay in brew. Moving to nix-darwin's `homebrew` module is a separate project.
- Anything in `~/.work-zshrc`.
