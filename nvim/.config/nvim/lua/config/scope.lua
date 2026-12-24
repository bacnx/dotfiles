-- The named scopes around the cursor, outermost first: { "UserService", "Save" }.
-- Treesitter rather than LSP: the buffer is already parsed for highlighting, so
-- this needs no request and works before a server attaches. Tables and objects
-- count when they have a name, and json/yaml show the key path. if/for blocks
-- and namespaces are left out on purpose.
local M = {}

local separator = " › "

local function set(types)
  local s = {}
  for _, type in ipairs(types) do
    s[type] = true
  end
  return s
end

-- Nodes with a "name" field. Grammars share many type names, so one set serves
-- every language; one that is not covered shows nothing.
local named = set({
  -- go
  "function_declaration", -- also lua, js, ts
  "method_declaration", -- also c_sharp
  "type_spec",
  -- js, ts
  "class_declaration", -- also c_sharp
  "abstract_class_declaration",
  "generator_function_declaration",
  "method_definition",
  "interface_declaration", -- also c_sharp
  "type_alias_declaration",
  "enum_declaration", -- also c_sharp
  -- c_sharp
  "struct_declaration",
  "record_declaration",
  "constructor_declaration",
  "property_declaration",
  "local_function_statement",
  -- rust
  "function_item",
  "function_signature_item",
  "struct_item",
  "enum_item",
  "union_item",
  "trait_item",
  "type_item",
  "macro_definition",
})

-- Values with no name of their own; they take the name they are assigned to.
local anonymous = set({
  "arrow_function", -- js, ts
  "function_expression", -- js, ts
  "func_literal", -- go
  "closure_expression", -- rust
  "function_definition", -- lua
  "table_constructor", -- lua
  "object", -- js, ts
  "array", -- js, ts
})
-- What can hold one, and the field with the name.
local holders = {
  variable_declarator = "name", -- js, ts: const f = () => {}
  public_field_definition = "name", -- ts: class field
  field_definition = "property", -- js: class field
  pair = "key", -- js, ts: { f: () => {} }
  field = "name", -- lua: { f = function() end }
  let_declaration = "pattern", -- rust: let f = || {}
}
-- go and lua wrap the value in an expression_list, and the name comes first.
local list_holders = set({ "assignment_statement", "short_var_declaration", "var_spec" })

-- In data files every key is a level, whatever its value is.
local keys = {
  json = set({ "pair" }),
  yaml = set({ "block_mapping_pair", "flow_pair" }),
}

local function field(node, name)
  return node:field(name)[1]
end

local function name_node(node, lang)
  local type = node:type()
  if keys[lang] then
    return keys[lang][type] and field(node, "key") or nil
  end
  if named[type] then
    return field(node, "name")
  end
  -- rust: an impl block is named after its type, Foo<T> without the <T>.
  if type == "impl_item" then
    local target = field(node, "type")
    return target and target:type() == "generic_type" and field(target, "type") or target
  end
  local parent = anonymous[type] and node:parent()
  if not parent then
    return nil
  end
  if holders[parent:type()] then
    return field(parent, holders[parent:type()])
  end
  local holder = parent:type() == "expression_list" and parent:named_child_count() == 1 and parent:parent()
  return holder and list_holders[holder:type()] and holder:named_child(0) or nil
end

-- A go method sits outside its type, so the type comes from the receiver.
local function receiver_node(node)
  local receiver = node:type() == "method_declaration" and field(node, "receiver")
  local param = receiver and receiver:named_child(0)
  local type = param and field(param, "type")
  while type and type:type() ~= "type_identifier" do
    type = type:named_child(0) -- *T, T[K]
  end
  return type
end

--- Scopes at the cursor of the current window.
---@return string[]
function M.names()
  local buf = vim.api.nvim_get_current_buf()
  local parser = vim.treesitter.get_parser(buf, nil, { error = false })
  if not parser then
    return {}
  end
  local lang = parser:lang()
  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  -- In the indent, use the line's first character: it is the line that counts.
  local indent = #vim.api.nvim_get_current_line():match("^%s*")
  local node = vim.treesitter.get_node({ bufnr = buf, pos = { row - 1, math.max(col, indent) } })

  local names = {}
  local function add(n)
    if n then
      local text = vim.treesitter.get_node_text(n, buf):gsub("%s+", " ")
      text = text:match("^(['\"])(.*)%1$") and text:sub(2, -2) or text -- quoted keys
      table.insert(names, 1, text)
    end
  end
  while node do
    add(name_node(node, lang))
    add(receiver_node(node))
    node = node:parent()
  end
  return names
end

--- The scopes as one line, dropping the outermost ones until it fits.
---@param max_width integer
---@return string
function M.label(max_width)
  local names = M.names()
  local text = table.concat(names, separator)
  while #names > 1 and vim.api.nvim_strwidth(text) > max_width do
    table.remove(names, 1)
    text = "…" .. separator .. table.concat(names, separator)
  end
  return text
end

return M
