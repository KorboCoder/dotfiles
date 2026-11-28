{ pkgs, ... }:

{
    home.packages = with pkgs; [
        skhd
        yabai
        sketchybar
        utm
    ];
}
