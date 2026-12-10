{ pkgs, ... }:
{
  programs.neovim = {
    plugins = [ pkgs.vimPlugins.render-markdown-nvim ];
    # wiki notes get filetype vimwiki; parse and render them as markdown too
    initLua = ''
      vim.treesitter.language.register('markdown', 'vimwiki')
      require('render-markdown').setup({ file_types = { 'markdown', 'vimwiki' } })
    '';
  };
}
