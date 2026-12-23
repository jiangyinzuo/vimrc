if exists("b:current_syntax")
  finish
endif

syntax case match

syntax match pdbPytestHeader /^=\+ test session starts =\+$/
syntax match pdbDebugHeader /^>\+ PDB runcall >\+$/
syntax match pdbPytestSummary /^=\+ .* =\+$/
syntax match pdbPytestProgress /^tests\/.*\%(PASSED\|FAILED\|ERROR\|SKIPPED\|XFAIL\|XPASS\)\s*$/

syntax match pdbPrompt /^\s*(Pdb)\s*/ nextgroup=pdbCommand
syntax match pdbCommand /\S.*/ contained
syntax match pdbTracebackHeader /^Traceback (most recent call last):$/
syntax match pdbException /^\%(\w\+\%(\.\w\+\)*\)\%(: .*$\)\?$/

syntax match pdbFramePrefix /^\s*File "[^"[:space:]]\+", line \d\+/ contains=pdbFramePath,pdbFrameLine
syntax match pdbFramePath /"[^"[:space:]]\+"/ contained
syntax match pdbFrameLine /line \zs\d\+/ contained
let s:frame_ident = '[[:alpha:]_]\%(\n\?[[:alnum:]_]\)*'
let s:frame_special = '<\n\?[[:alpha:]_]\%(\n\?[[:alnum:]_]\)*\n\?>'
let s:frame_segment = '\%(' . s:frame_ident . '\|' . s:frame_special . '\)'
let s:frame_qualname = '\%(' . s:frame_segment . '\n\?\.\n\?\)*' . s:frame_segment
let s:frame_lineno = '(\n\?\d\%(\n\?\d\)*\n\?)'
let s:frame_suffix = s:frame_lineno . '\s*\n\?' . s:frame_qualname . '\n\?('
let s:frame_wrapped_path = '[^[:space:]()]*[/\\][^[:space:]()]*\%(\n[^[:space:]()>][^[:space:]()]*\)\{0,4}'

execute 'syntax match pdbFrame /^\s*>\?\s*[^[:space:]()>].\{-}' . s:frame_suffix . '.*$/ contains=pdbFramePath'
execute 'syntax match pdbFrame /^\%(>\s*\| \+\)' . s:frame_wrapped_path . '\n\?' . s:frame_suffix . '.*$/ contains=pdbFramePath'
execute 'syntax match pdbFramePath /^\s*>\?\s*\zs[^[:space:]()>].\{-}\ze' . s:frame_suffix . '/ contained nextgroup=pdbFrameLineOpen skipnl'
execute 'syntax match pdbFramePath /^\%(>\s*\| \+\)\zs' . s:frame_wrapped_path . '\ze\n\?' . s:frame_suffix . '/ contained nextgroup=pdbFrameLineOpen skipnl'
syntax match pdbFrameLineOpen /(/ contained transparent nextgroup=pdbFrameLine skipnl
syntax match pdbFrameLine /\d\%(\n\?\d\)*/ contained nextgroup=pdbFrameLineClose skipnl
syntax match pdbFrameLineClose /)\s*/ contained transparent nextgroup=pdbFrameClass,pdbFrameFunction skipnl
execute 'syntax match pdbFrameClass /' . s:frame_segment . '\ze\n\?\./ contained nextgroup=pdbFrameDot skipnl'
syntax match pdbFrameDot /\./ contained transparent nextgroup=pdbFrameClass,pdbFrameFunction skipnl
execute 'syntax match pdbFrameFunction /' . s:frame_segment . '\ze\n\?(/ contained'

unlet s:frame_ident s:frame_special s:frame_segment s:frame_qualname s:frame_lineno s:frame_suffix s:frame_wrapped_path
syntax match pdbSourceArrow /^\s*->\s*/ nextgroup=pdbSourceLine
syntax match pdbSourceLine /.*$/ contained
syntax match pdbBreakpoint /^\s*\%(Breakpoint\|Num\|Deleted breakpoint\)\>.*$/
syntax match pdbLocation /\f\+\.py:\d\+/ contains=pdbLocationLine
syntax match pdbLocationLine /:\zs\d\+$/ contained

highlight default link pdbPytestHeader Title
highlight default link pdbDebugHeader Title
highlight default link pdbPytestSummary Title
highlight default link pdbPytestProgress Identifier
highlight default link pdbPrompt PreProc
highlight default link pdbCommand Statement
highlight default link pdbTracebackHeader Exception
highlight default link pdbException Exception
highlight default link pdbFramePrefix Comment
highlight default link pdbFrame Comment
highlight default link pdbFramePath Underlined
highlight default link pdbFrameLine Number
highlight default link pdbFrameClass Type
highlight default link pdbFrameFunction Function
highlight default link pdbSourceArrow Special
highlight default link pdbSourceLine Normal
highlight default link pdbBreakpoint WarningMsg
highlight default link pdbLocation Underlined
highlight default link pdbLocationLine Number

syntax sync minlines=10

let b:current_syntax = "pdb"
