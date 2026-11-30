(comment) @comment
[(string) (raw_string) (heredoc_body)] @string
(variable_name) @variable
(command_name) @function.call
(function_definition name: (word) @function)
["if" "then" "elif" "else" "fi" "for" "in" "do" "done" "while" "case" "esac" "function"] @keyword
