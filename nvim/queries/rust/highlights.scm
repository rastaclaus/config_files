[(line_comment) (block_comment)] @comment
[(string_literal) (raw_string_literal)] @string
(char_literal) @character
(integer_literal) @number
(float_literal) @number.float
(boolean_literal) @boolean
[(type_identifier) (primitive_type)] @type
(function_item name: (identifier) @function)
(call_expression function: (identifier) @function.call)
(macro_invocation macro: (identifier) @function.macro)
["fn" "let" (mutable_specifier) "pub" "use" "mod" "struct" "enum" "impl" "trait" "match" "if" "else" "for" "while" "return"] @keyword
