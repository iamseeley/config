# Notes in ~/wiki (Mac only; imported from desktop.nix)
{ pkgs, ... }:
{
  programs.neovim = {
    plugins = [ pkgs.vimPlugins.obsidian-nvim ];
    initLua = builtins.readFile ./lua/notes.lua;
  };
}
