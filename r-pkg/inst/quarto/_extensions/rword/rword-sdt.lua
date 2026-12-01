-- rword-sdt.lua
-- Pandoc Lua filter (compatible with Pandoc >= 2.19 and 3.x) that assigns a
-- deterministic identifier (`rword-tbl-<N>`) and style/binding hooks to any
-- Table lacking an `rword:binding:` ID, without altering visible document text.

local table_idx = 0

function Table(el)
  table_idx = table_idx + 1

  local attr = el.attr or pandoc.Attr()
  local id = attr.identifier or ""
  local has_rword_id = id:match("^rword:binding:") ~= nil

  if not has_rword_id then
    local new_id = id
    if new_id == "" then
      new_id = string.format("rword-tbl-%d", table_idx)
    end

    local attrs = {}
    if attr.attributes then
      for k, v in pairs(attr.attributes) do
        attrs[k] = v
      end
    end
    if not attrs["rword-binding"] then
      attrs["rword-binding"] = string.format("tbl_%d", table_idx)
    end
    if not attrs["custom-style"] then
      attrs["custom-style"] = "rwordTable"
    end
    if el.caption and el.caption.long and #el.caption.long > 0 then
      if not attrs["rword-has-caption"] then
        attrs["rword-has-caption"] = "true"
      end
    end

    el.attr = pandoc.Attr(new_id, attr.classes or {}, attrs)
  end

  return el
end
