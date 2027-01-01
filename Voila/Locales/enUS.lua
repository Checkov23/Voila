local _, V = ...

-- English is the base: a text without a translation shows as it stands in the code.
V.L = setmetatable({}, { __index = function(_, text) return text end })
