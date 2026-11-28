{ pkgs, ... }:

{
    home.packages = with pkgs; [
        gh
        shellcheck
        gnupg
        # prefixed (gls, gcat, ...) so it doesn't shadow the macOS ls/cat/cp
        coreutils-prefixed
        opentofu
        csvlens
        exercism
        # zig_0_14, not zig (0.16): ~/ghostty requires zig 0.14.x (requireZig)
        zig_0_14
        # lua5_4, not lua (5.2 in nixpkgs)
        lua5_4
        pipx
        # ansible stays on brew: nixpkgs `ansible` is ansible-core (no collections)
        kubectx
        kubectl
        kubebuilder
    ];
}
