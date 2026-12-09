; extends

; Docstring: первый строковый литерал модуля, класса или функции. Отдельная
; группа нужна, чтобы тема могла красить документацию иначе, чем обычные
; строки (штатные запросы Arch ловят докстринги просто как @string).
; extends склеивает этот файл с базовым queries/python из /usr/share/tree-sitter.
(module . (expression_statement (string) @string.documentation) (#set! priority 105))
(class_definition body: (block . (expression_statement (string) @string.documentation)) (#set! priority 105))
(function_definition body: (block . (expression_statement (string) @string.documentation)) (#set! priority 105))
