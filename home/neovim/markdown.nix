{ pkgs, ... }:
{
  programs.neovim = {
    plugins = [ pkgs.vimPlugins.render-markdown-nvim ];
    initLua = ''
      require('render-markdown').setup({})
    '';
  };
}
