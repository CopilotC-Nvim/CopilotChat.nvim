describe('CopilotChat module', function()
  it('should be able to load', function()
    assert.has_no.errors(function()
      require('CopilotChat')
    end)
  end)

  it('keeps unrelated boundary blank lines when accepting a chat diff', function()
    local filename = vim.fn.tempname() .. '.py'
    local original = { '', '', 'value = 1', 'unchanged = 9', '', '' }
    vim.fn.writefile(original, filename)
    vim.cmd.edit(vim.fn.fnameescape(filename))
    local source_buf = vim.api.nvim_get_current_buf()
    local cc = require('CopilotChat')
    cc.setup({ auto_insert_mode = false, window = { layout = 'vertical' } })
    cc.open()
    cc.chat:add_message({
      role = 'assistant',
      content = table.concat({
        '```diff',
        '--- ' .. filename,
        '+++ ' .. filename,
        '@@ -3,1 +3,1 @@',
        '-value = 1',
        '+value = 2',
        '```',
        '',
      }, '\n'),
    })
    vim.api.nvim_set_current_win(cc.chat.winnr)
    vim.api.nvim_win_set_cursor(cc.chat.winnr, { vim.api.nvim_buf_line_count(cc.chat.bufnr), 0 })
    assert.is_not_nil(cc.chat:get_block('assistant', true))
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes('<C-y>', true, false, true), 'mx', false)
    local actual = vim.api.nvim_buf_get_lines(source_buf, 0, -1, false)
    cc.close()
    vim.api.nvim_buf_delete(source_buf, { force = true })
    vim.fn.delete(filename)
    assert.are.same({ '', '', 'value = 2', 'unchanged = 9', '', '' }, actual)
  end)

  it('should be able to set up', function()
    assert.has_no.errors(function()
      require('CopilotChat').setup({})
    end)
    assert.is_not_nil(require('CopilotChat').chat)
  end)
end)
