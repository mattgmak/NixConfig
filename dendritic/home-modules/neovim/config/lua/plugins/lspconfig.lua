return {
  'neovim/nvim-lspconfig',
  config = function()
    vim.api.nvim_create_autocmd('LspAttach', {
      callback = function(args)
        local client = vim.lsp.get_client_by_id(args.data.client_id)
        if client and (client.name == 'ts_ls' or client.name == 'tsc' or client.name == 'tsgo') then
          client.server_capabilities.documentFormattingProvider = false
          client.server_capabilities.documentRangeFormattingProvider = false
        end
        vim.keymap.set('n', 'gd', vim.lsp.buf.definition, { buffer = args.buf, remap = false })
      end,
    })
    vim.lsp.enable('stylua')
    vim.lsp.enable('lua_ls')
    vim.lsp.enable('nixd')
    vim.lsp.enable('biome')
    vim.lsp.config('bashls', {
      settings = {
        bashIde = {
          shellcheckPath = 'shellcheck',
          shfmt = {
            path = 'shfmt',
          },
        },
      },
    })
    vim.lsp.enable('bashls')

    vim.lsp.config('tailwindcss', {
      settings = {
        tailwindCSS = {
          classFunctions = { 'cva', 'cn' },
          experimental = {
            classRegex = {
              "[a-zA-Z]*ClassName='([^']+)'",
              '[a-zA-Z]*ClassName="([^"]+)"',
              '[a-zA-Z]*ClassName={`([^`]+)`}',
            },
          },
        },
      },
    })
    vim.lsp.enable('tailwindcss')

    -- TS LSP: tsrs (Rust port) first, then native tsc/tsgo. Local node_modules wins.
    local ts_bin_cache = {}

    local function ts_supports_lsp(bin)
      if vim.fn.executable(bin) ~= 1 then return false end
      local res = vim.system({ bin, '--version' }, { text = true }):wait()
      return res.code == 0 and (tonumber((res.stdout or ''):match('Version (%d+)')) or 0) >= 7
    end

    local function resolve_ts(root)
      if ts_bin_cache[root] ~= nil then return ts_bin_cache[root] end
      ts_bin_cache[root] = false
      for _, name in ipairs({ 'tsrs', 'tsc', 'tsgo' }) do
        for _, bin in ipairs({ vim.fs.joinpath(root, 'node_modules/.bin', name), name }) do
          if ts_supports_lsp(bin) then
            ts_bin_cache[root] = bin
            return bin
          end
        end
      end
      return nil
    end

    vim.lsp.config('tsc', {
      cmd = function(dispatchers, config)
        local root = (config or {}).root_dir or vim.fn.getcwd()
        local bin = resolve_ts(root)
        if not bin then
          vim.notify('TS LSP: no TypeScript 7+ binary (tried tsrs, tsc, tsgo)', vim.log.levels.WARN)
          return
        end
        return vim.lsp.rpc.start({ bin, '--lsp', '--stdio' }, dispatchers)
      end,
    })
    vim.lsp.enable('tsc')

    vim.lsp.enable('zls')
    vim.lsp.enable('yamlls')
  end,
}
