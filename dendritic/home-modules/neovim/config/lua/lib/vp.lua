-- Vite+ (vp) project integration: format through oxfmt, diagnostics through oxlint.
-- A project qualifies when a vite.config.* root holds node_modules/.bin/vp.
local M = {}

local ns = vim.api.nvim_create_namespace('vp_lint')

local SEVERITY = { error = vim.diagnostic.severity.ERROR, warning = vim.diagnostic.severity.WARN }

local function bin(root) return vim.fs.joinpath(root, 'node_modules/.bin/vp') end

local function root_for(bufnr)
  local name = vim.api.nvim_buf_get_name(bufnr)
  if name == '' or name:match('^%a[%w+.-]*://') then return nil end
  local root = vim.fs.root(name, { 'vite.config.ts', 'vite.config.mts', 'vite.config.js', 'vite.config.mjs' })
  if not root then return nil end
  if vim.fn.executable(bin(root)) ~= 1 then return nil end
  return root
end

---Format the buffer with the project oxfmt config. Returns true when handled.
function M.format(bufnr)
  bufnr = bufnr or 0
  local root = root_for(bufnr)
  if not root then return false end
  local name = vim.api.nvim_buf_get_name(bufnr)
  local stdin = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n') .. '\n'
  local res = vim
    .system({ bin(root), 'fmt', '--stdin-filepath=' .. name }, { cwd = root, stdin = stdin, text = true })
    :wait()
  if res.code ~= 0 then
    vim.notify('vp fmt: ' .. (res.stderr ~= '' and res.stderr or 'format failed'), vim.log.levels.ERROR)
    return true
  end
  local out = res.stdout or ''
  if out == stdin then return true end
  local lines = vim.split(out, '\n', { plain = true })
  if lines[#lines] == '' then table.remove(lines) end
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  return true
end

local function lint(bufnr)
  local root = root_for(bufnr)
  if not root then return end
  local name = vim.api.nvim_buf_get_name(bufnr)
  vim.system({ bin(root), 'lint', '--format', 'json', name }, { cwd = root, text = true }, function(res)
    local diags = {}
    local ok, decoded = pcall(vim.json.decode, res.stdout or '')
    if ok and type(decoded) == 'table' and type(decoded.diagnostics) == 'table' then
      for _, d in ipairs(decoded.diagnostics) do
        local span = d.labels and d.labels[1] and d.labels[1].span
        if span and span.line then
          local lnum = span.line - 1
          local col = (span.column or 1) - 1
          diags[#diags + 1] = {
            lnum = lnum,
            col = col,
            end_lnum = lnum,
            end_col = col + (span.length or 0),
            severity = SEVERITY[d.severity] or vim.diagnostic.severity.INFO,
            source = 'oxlint',
            message = d.message .. (d.code and (' [' .. d.code .. ']') or ''),
          }
        end
      end
    end
    vim.schedule(function()
      if vim.api.nvim_buf_is_valid(bufnr) then vim.diagnostic.set(ns, bufnr, diags) end
    end)
  end)
end

function M.setup()
  vim.api.nvim_create_autocmd({ 'BufReadPost', 'BufWritePost' }, {
    group = vim.api.nvim_create_augroup('vp_lint', { clear = true }),
    callback = function(ev) lint(ev.buf) end,
  })
end

return M
