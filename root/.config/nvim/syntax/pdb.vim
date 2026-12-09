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
syntax match pdbFrame /^\s*>\?\s*.*(\d\+)\s*[[:alpha:]_][[:alnum:]_]*(.*$/ contains=pdbFramePath,pdbFrameLine,pdbFrameFunction
syntax match pdbFramePath /^\s*>\?\s*\zs.\{-}\ze(\d\+)/ contained
syntax match pdbFrameLine /(\zs\d\+\ze)/ contained
syntax match pdbFrameFunction /)\s*\zs[[:alpha:]_][[:alnum:]_]*\ze(/ contained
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
highlight default link pdbFrameFunction Function
highlight default link pdbSourceArrow Special
highlight default link pdbSourceLine Normal
highlight default link pdbBreakpoint WarningMsg
highlight default link pdbLocation Underlined
highlight default link pdbLocationLine Number

let b:current_syntax = "pdb"
