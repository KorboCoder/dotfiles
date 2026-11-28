#!/usr/bin/env bash
# Stability checks for the dotfiles cleanup.
#
# Every check prints one line:  STATUS ID DETAIL
#   STATUS is PASS, FAIL, INFO or METRIC (DETAIL is a number for METRIC).
# `baseline` saves a run; `compare` re-runs and fails only on regressions
# against that baseline, so known-broken things don't block anyone.
#
# Usage: scripts/check-stability.sh [options] <command>
#   commands: all chezmoi hm zsh nvim brew baseline compare
#   --source DIR      chezmoi source tree to test (default: this repo/worktree)
#   --baseline FILE   baseline file (default: <main checkout>/.superpowers/stability/baseline.txt)
#   --no-hm           skip the home-manager build; zsh then uses the live HM zshrc
#   --allow REGEX     in compare, treat regressions whose ID matches REGEX as expected
#
# Works on macOS bash 3.2. Never modifies $HOME: zsh and nvim run against the
# source tree via a temporary ZDOTDIR and XDG_CONFIG_HOME.

set -uo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
SOURCE=$(cd "$SCRIPT_DIR/.." && pwd)
BASELINE=""
RUN_HM=1
ALLOW='^$'
TMP=$(mktemp -d "${TMPDIR:-/tmp}/stability.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
OUT="$TMP/results.txt"
: > "$OUT"
HM_OUT=""

REQUIRED_TOOLS="git nvim tmux jj lazygit fzf rg fd bat eza zoxide atuin yazi kubectl docker gh chezmoi home-manager node python3 go ruby cargo shellcheck tofu ansible gcloud"
VERSIONED_TOOLS="python3 node go ruby cargo nvim tmux zig gpg"
REQUIRED_ALIASES="gg ll ls k kctx kns nvimdiff zshconfig nconfig zshreload standups scratch sshls tmuxconfig preview"
REQUIRED_FUNCTIONS="gch gcha get-millis is_nvim_term"

res() { printf '%s %s %s\n' "$1" "$2" "${3:-}" | tee -a "$OUT"; }

# Run a command with a timeout (macOS has no `timeout` by default).
with_timeout() { local secs=$1; shift; perl -e 'alarm shift; exec @ARGV' "$secs" "$@"; }

now_ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time*1000'; }

default_baseline() {
  local common
  common=$(git -C "$SOURCE" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || common="$SOURCE/.git"
  printf '%s/.superpowers/stability/baseline.txt\n' "$(dirname "$common")"
}

# ---------------------------------------------------------------- chezmoi
check_chezmoi() {
  if chezmoi --source "$SOURCE" managed 2>/dev/null | grep -qE '^(docs|scripts)(/|$)'; then
    res FAIL chezmoi.ignore "docs/ or scripts/ would be applied to \$HOME (fix .chezmoiignore)"
  else
    res PASS chezmoi.ignore "repo-only dirs are ignored"
  fi

  if chezmoi --source "$SOURCE" apply --dry-run --no-tty --force >/dev/null 2>"$TMP/cz.err"; then
    res PASS chezmoi.dryrun "source renders cleanly"
  else
    res FAIL chezmoi.dryrun "$(head -1 "$TMP/cz.err")"
  fi

  local live
  live=$(chezmoi source-path 2>/dev/null)
  if [ "$SOURCE" = "$live" ]; then
    if chezmoi verify >/dev/null 2>&1; then
      res PASS chezmoi.verify "\$HOME matches source"
    else
      res FAIL chezmoi.verify "\$HOME differs from source (run: chezmoi status)"
    fi
  else
    res INFO chezmoi.verify "skipped: $SOURCE is not the live source"
  fi
  res METRIC chezmoi.pending "$(chezmoi --source "$SOURCE" status 2>/dev/null | wc -l | tr -d ' ')"
}

# ---------------------------------------------------------------- home-manager
check_hm() {
  local flake="$SOURCE/dot_config/home-manager"
  if HM_OUT=$(with_timeout 900 nix build --no-link --print-out-paths \
      "path:$flake#homeConfigurations.$USER.activationPackage" 2>"$TMP/hm.err"); then
    res PASS hm.build "$HM_OUT"
    res METRIC hm.bin_count "$(ls "$HM_OUT/home-path/bin" 2>/dev/null | wc -l | tr -d ' ')"
  else
    HM_OUT=""
    res FAIL hm.build "$(grep -m1 -i 'error' "$TMP/hm.err" || tail -1 "$TMP/hm.err")"
  fi
}

# ---------------------------------------------------------------- zsh
# Build a ZDOTDIR whose .zshrc is the HM zshrc (freshly built, or live) with
# the `source "$HOME/.zshrc"` line pointed at $SOURCE/dot_zshrc instead.
render_zsh() {
  ZD="$TMP/zdot"
  mkdir -p "$ZD"
  local rc env
  if [ -n "$HM_OUT" ]; then
    rc="$HM_OUT/home-files/.config/zsh/.zshrc"
    env="$HM_OUT/home-files/.config/zsh/.zshenv"
  else
    rc="$HOME/.config/zsh/.zshrc"
    env="$HOME/.config/zsh/.zshenv"
  fi
  sed "s|\"\$HOME/.zshrc\"|\"$SOURCE/dot_zshrc\"|g" "$rc" > "$ZD/.zshrc"
  grep -v '^export ZDOTDIR=' "$env" > "$ZD/.zshenv"
  if grep -q "$SOURCE/dot_zshrc" "$ZD/.zshrc"; then
    res PASS zsh.render "using $( [ -n "$HM_OUT" ] && echo built || echo live ) HM zshrc"
    return 0
  fi
  res FAIL zsh.render "HM zshrc no longer sources \"\$HOME/.zshrc\"; cannot test dot_zshrc"
  return 1
}

zsh_i() { XDG_CACHE_HOME="$TMP/cache" ZDOTDIR="$ZD" with_timeout 30 zsh -i -c "$1" 2>/dev/null; }

check_zsh() {
  render_zsh || return

  # Startup (plus a `cd`, which runs cd hooks) under a real tty so p10k
  # warnings show up. Sandboxed agents may get no tty from `script`; then fall
  # back to plain stderr and drop the noise that only a missing tty causes.
  local errs mode=tty
  XDG_CACHE_HOME="$TMP/cache" ZDOTDIR="$ZD" with_timeout 30 script -q "$TMP/tty.log" zsh -i -c 'cd /tmp; exit' >/dev/null 2>&1
  if [ ! -s "$TMP/tty.log" ]; then
    mode=no-tty
    XDG_CACHE_HOME="$TMP/cache" ZDOTDIR="$ZD" with_timeout 30 zsh -i -c 'cd /tmp; exit' >/dev/null 2>"$TMP/tty.log"
  fi
  errs=$(perl -pe 's/\e\[[0-9;?]*[a-zA-Z]//g; s/\r//g' "$TMP/tty.log" \
    | grep -iE 'command not found|no such file|parse error|bad (pattern|substitution)|permission denied|not found:|warning|error' \
    | grep -vE "can't change option: monitor|gitstatus failed to initialize|for extra diagnostics on error|GITSTATUS_LOG_LEVEL" | sort -u)
  if [ -z "$errs" ]; then
    res PASS zsh.stderr_clean "no errors or warnings at startup ($mode)"
  else
    res FAIL zsh.stderr_clean "$(printf '%s' "$errs" | head -3 | tr '\n' '|')"
  fi

  local samples="" t0
  for _ in 1 2 3 4 5; do
    t0=$(now_ms); XDG_CACHE_HOME="$TMP/cache" ZDOTDIR="$ZD" with_timeout 30 zsh -i -c exit >/dev/null 2>&1
    samples="$samples $(( $(now_ms) - t0 ))"
  done
  res METRIC zsh.startup_ms "$(printf '%s\n' $samples | sort -n | sed -n 3p)"

  # _golang ships in nixpkgs zsh-completions; finding it on $fpath proves the
  # nix completions dir is wired up (a string match on FPATH proved nothing).
  if zsh_i 'print -l -- $^fpath/_golang(N)' | grep -q '/_golang$'; then
    res PASS zsh.fpath "nix zsh-completions resolvable on fpath"
  else
    res FAIL zsh.fpath "_golang (nix zsh-completions) not found on fpath"
  fi

  local c comps
  comps=$(zsh_i 'for c in compdef _kubectl _jj; do print @@C $c $(whence -w $c | cut -d" " -f2); done' | grep '^@@C')
  for c in compdef _kubectl _jj; do
    if printf '%s\n' "$comps" | grep -q "^@@C $c function"; then res PASS "zsh.completion.$c" "defined"
    else res FAIL "zsh.completion.$c" "not defined in interactive shell"; fi
  done
  # A CHANGED detail here means the set of kubeconfigs differs; that is a defect
  # unless ~/.kube itself changed.
  res PASS zsh.kubeconfig "$(zsh_i 'print -r -- @@K $KUBECONFIG' | grep '^@@K' | shasum | cut -c1-12)"

  # HISTFILE must point at the existing history; a moved default (HM 26.05
  # changed it) would silently start an empty history.
  local hist
  hist=$(zsh_i 'print -r -- @@H $HISTFILE' | grep '^@@H' | cut -d' ' -f2-)
  if [ -n "$hist" ] && [ -s "$hist" ]; then res PASS zsh.histfile "$hist"
  else res FAIL zsh.histfile "HISTFILE=${hist:-unset} missing or empty"; fi

  local a f name path
  zsh_i "for a in $REQUIRED_ALIASES; do (( \$+aliases[\$a] )) && print @@A \$a ok || print @@A \$a missing; done
         for f in $REQUIRED_FUNCTIONS; do (( \$+functions[\$f] )) && print @@F \$f ok || print @@F \$f missing; done" \
    | grep '^@@' > "$TMP/defs"
  for a in $REQUIRED_ALIASES; do
    grep -q "^@@A $a ok" "$TMP/defs" && res PASS "zsh.alias.$a" || res FAIL "zsh.alias.$a" "alias missing"
  done
  for f in $REQUIRED_FUNCTIONS; do
    grep -q "^@@F $f ok" "$TMP/defs" && res PASS "zsh.func.$f" || res FAIL "zsh.func.$f" "function missing"
  done

  zsh_i "for t in $REQUIRED_TOOLS; do print @@T \$t \$(whence -p \$t || print -); done" \
    | grep '^@@T' > "$TMP/tools"
  while read -r _ name path; do
    if [ "$path" = "-" ]; then res FAIL "tool.$name" "not on PATH"; else res PASS "tool.$name" "$path"; fi
  done < "$TMP/tools"

  # Runtime versions: the major.minor is part of the ID, so a silent switch
  # (e.g. python3 falling back to the macOS 3.9) makes the old ID disappear,
  # which compare reports as a regression.
  local ver out
  for name in $VERSIONED_TOOLS; do
    # go/zig use `version`, tmux uses `-V`; take the first form that prints a version.
    out=$(zsh_i "{ $name --version || $name version || $name -V } 2>/dev/null | grep -m1 -E '[0-9]+\.[0-9]+'")
    ver=$(printf '%s' "$out" | grep -oE '[0-9]+\.[0-9]+' | head -1)
    [ -n "$ver" ] && res PASS "toolver.$name.$ver" "$out"
  done
}

# ---------------------------------------------------------------- nvim
check_nvim() {
  cat > "$TMP/hook.lua" <<'EOF'
_G.__stab = { errors = {}, deprecated = 0 }
local notify = vim.notify
vim.notify = function(msg, level, ...)
  msg = tostring(msg)
  if level == vim.log.levels.ERROR then table.insert(_G.__stab.errors, msg) end
  if msg:lower():find("deprecated") then _G.__stab.deprecated = _G.__stab.deprecated + 1 end
  return notify(msg, level, ...)
end
EOF
  cat > "$TMP/check.lua" <<'EOF'
local out, emit = {}, nil
emit = function(s, id, d) table.insert(out, s .. " " .. id .. " " .. (d or "")) end
local function done() vim.fn.writefile(out, vim.env.STAB_OUT); vim.cmd("qa!") end

if vim.v.errmsg ~= "" then table.insert(_G.__stab.errors, vim.v.errmsg) end
local ok, Config = pcall(require, "lazy.core.config")
if not ok then emit("FAIL", "nvim.lazy", "lazy.nvim did not load"); return done() end
emit("PASS", "nvim.lazy", "lazy.nvim loaded")

local names = vim.tbl_keys(Config.plugins)
emit("METRIC", "nvim.plugins.enabled", tostring(#names))
emit("METRIC", "nvim.plugins.disabled", tostring(vim.tbl_count(Config.spec.disabled or {})))
table.sort(names)
for _, name in ipairs(names) do emit("INFO", "nvim.plugin." .. name, "enabled") end

local load_err = {}
for _, name in ipairs(names) do
  local before = #_G.__stab.errors
  local lok, err = pcall(require("lazy").load, { plugins = { name } })
  if not lok then table.insert(load_err, name .. ": " .. tostring(err)) end
  if #_G.__stab.errors > before then table.insert(load_err, name .. ": " .. _G.__stab.errors[#_G.__stab.errors]) end
end
local startup_errs = #_G.__stab.errors - #load_err
if #load_err == 0 then emit("PASS", "nvim.loadall", "all " .. #names .. " plugins load")
else emit("FAIL", "nvim.loadall", table.concat(load_err, " | "):gsub("\n", " "):sub(1, 400)) end
emit("METRIC", "nvim.deprecated_warnings", tostring(_G.__stab.deprecated))

-- Every keymap that runs an Ex command must point at a command that exists.
local bad = {}
for _, mode in ipairs({ "n", "v", "x", "o", "i", "t" }) do
  for _, m in ipairs(vim.api.nvim_get_keymap(mode)) do
    local rhs = m.rhs or ""
    local cmd = rhs:match("^<[Cc][Mm][Dd]>%s*(%u[%w]*)") or rhs:match("^:%s*(%u[%w]*)")
    if cmd and vim.fn.exists(":" .. cmd) ~= 2 then
      table.insert(bad, mode .. ":" .. m.lhs:gsub("%s", "<Space>") .. "->" .. cmd)
    end
  end
end
if #bad == 0 then emit("PASS", "nvim.keymaps", "all <cmd> mappings resolve")
else for _, b in ipairs(bad) do emit("FAIL", "nvim.keymap." .. b:gsub("[^%w:<>_-]", "_"), b) end end

-- Every require("x") in the config must resolve on the runtimepath.
local seen = {}
local cfg = vim.fn.stdpath("config")
for _, file in ipairs(vim.fn.globpath(cfg, "**/*.lua", false, true)) do
  for line in io.lines(file) do
    if not line:match("^%s*%-%-") then
      for mod in line:gmatch("require%s*%(?%s*[\"']([%w%._%-]+)[\"']") do seen[mod] = seen[mod] or file:sub(#cfg + 2) end
    end
  end
end
local builtin = { ffi = 1, bit = 1, jit = 1, string = 1, table = 1, math = 1, os = 1, io = 1 }
local mods = vim.tbl_keys(seen); table.sort(mods)
local missing = 0
for _, mod in ipairs(mods) do
  local top = mod:match("^[^.]+")
  local path = mod:gsub("%.", "/")
  local found = builtin[top] or package.loaded[mod] or package.preload[mod]
    or #vim.api.nvim_get_runtime_file("lua/" .. path .. ".lua", false) > 0
    or #vim.api.nvim_get_runtime_file("lua/" .. path .. "/init.lua", false) > 0
  if not found then missing = missing + 1; emit("FAIL", "nvim.require." .. mod, "required in " .. seen[mod]) end
end
if missing == 0 then emit("PASS", "nvim.requires", #mods .. " required modules resolve") end
emit("METRIC", "nvim.startup_errors", tostring(math.max(startup_errs, 0)))
done()
EOF
  # Point nvim at the source config through a symlink in a temp XDG dir, so
  # plugins that write under XDG_CONFIG_HOME (copilot) can't drop files in the repo.
  local cfg_home="$TMP/xdg"
  mkdir -p "$cfg_home"
  ln -s "$SOURCE/dot_config/nvim" "$cfg_home/nvim"
  STAB_OUT="$TMP/nvim.txt" XDG_CONFIG_HOME="$cfg_home" with_timeout 180 \
    nvim --headless --cmd "luafile $TMP/hook.lua" -c "luafile $TMP/check.lua" >"$TMP/nvim.log" 2>&1
  if [ -s "$TMP/nvim.txt" ]; then
    tee -a "$OUT" < "$TMP/nvim.txt"
  else
    res FAIL nvim.loadall "headless check did not finish: $(tr '\n' ' ' < "$TMP/nvim.log" | cut -c1-200)"
  fi

  XDG_CONFIG_HOME="$cfg_home" with_timeout 60 nvim --headless --startuptime "$TMP/st.log" +qa >/dev/null 2>&1
  res METRIC nvim.startup_ms "$(grep 'NVIM STARTED' "$TMP/st.log" 2>/dev/null | tail -1 | awk '{printf "%d", $1}')"
}

# ---------------------------------------------------------------- brew
# Informational only: brew changes are planned, so removals never regress.
check_brew() {
  local f
  for f in $(brew leaves --installed-on-request 2>/dev/null); do res INFO "brew.formula.$f" "on-request"; done
  for f in $(brew list --cask 2>/dev/null); do res INFO "brew.cask.$f" "installed"; done
  for f in $(brew tap 2>/dev/null); do res INFO "brew.tap.$f" "tapped"; done
}

run_all() {
  check_chezmoi
  if [ "$RUN_HM" = 1 ]; then check_hm; fi
  check_zsh
  check_nvim
  check_brew
}

# ---------------------------------------------------------------- compare
compare() {
  [ -f "$BASELINE" ] || { echo "no baseline at $BASELINE (run: $0 baseline)"; exit 2; }
  run_all > /dev/null
  echo "== compare against $BASELINE"
  awk -v allow="$ALLOW" -v skip="$( [ "$RUN_HM" = 1 ] && echo "^$" || echo "^hm\\." )" '
    function verdict(kind, id, msg) {
      if (kind == "REGRESSION" && id ~ allow) kind = "ALLOWED"
      printf "%-10s %s %s\n", kind, id, msg
      if (kind == "REGRESSION") bad++
    }
    FNR == NR { bs[$2] = $1; bd[$2] = substr($0, length($1) + length($2) + 3); next }
    {
      id = $2; st = $1; d = substr($0, length($1) + length($2) + 3); seen[id] = 1
      if (!(id in bs)) {
        if (st == "FAIL") verdict("REGRESSION", id, "new failure: " d)
        else if (st != "INFO") verdict("NEW", id, d)
        else if (id ~ /^(brew|nvim\.plugin)\./) verdict("ADDED", id, d)
        next
      }
      if (st == "METRIC") {
        if (id ~ /_ms$/ && d > bd[id] * 1.3 && d - bd[id] > 50) verdict("REGRESSION", id, bd[id] " -> " d " (slower)")
        else if (id ~ /(_errors|_warnings)$/ && d + 0 > bd[id] + 0) verdict("REGRESSION", id, bd[id] " -> " d " (more errors)")
        else if (d != bd[id]) verdict("METRIC", id, bd[id] " -> " d)
      } else if (bs[id] == "PASS" && st == "FAIL") verdict("REGRESSION", id, d)
      else if (bs[id] == "FAIL" && st == "PASS") verdict("FIXED", id, d)
      else if (d != bd[id]) verdict("CHANGED", id, bd[id] " -> " d)
    }
    END {
      for (id in bs) if (!(id in seen) && id !~ skip) {
        if (bs[id] == "FAIL") verdict("FIXED", id, "check no longer applies")
        else if (bs[id] == "PASS") verdict("REGRESSION", id, "check disappeared")
        else if (id ~ /^(brew|nvim\.plugin)\./) verdict("REMOVED", id, bd[id])
      }
      printf "== %d regression(s)\n", bad
      exit (bad > 0)
    }' "$BASELINE" "$OUT"
}

# ---------------------------------------------------------------- main
while [ $# -gt 0 ]; do
  case "$1" in
    --source) SOURCE=$(cd "$2" && pwd); shift 2 ;;
    --baseline) BASELINE=$2; shift 2 ;;
    --no-hm) RUN_HM=0; shift ;;
    --allow) ALLOW=$2; shift 2 ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) break ;;
  esac
done
[ -n "$BASELINE" ] || BASELINE=$(default_baseline)

case "${1:-all}" in
  all) run_all; ! grep -q '^FAIL' "$OUT" ;;
  chezmoi) check_chezmoi ;;
  hm) check_hm ;;
  zsh) [ "$RUN_HM" = 1 ] && check_hm >/dev/null; check_zsh ;;
  nvim) check_nvim ;;
  brew) check_brew ;;
  baseline)
    run_all > /dev/null
    mkdir -p "$(dirname "$BASELINE")"
    cp "$OUT" "$BASELINE"
    echo "baseline saved to $BASELINE"
    grep -E '^(FAIL|METRIC)' "$BASELINE"
    ;;
  compare) compare ;;
  *) echo "unknown command: $1"; exit 2 ;;
esac
