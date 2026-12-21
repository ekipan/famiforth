
; experiments and studies towards a family forth.
; a goal is to port <https://github.com/ekipan/sss> to it.
; lots of TODO design tradeoffs to consider.

; plan:
;   nes.s - kb, screen drivers, key emit page etc.
;     see inside for full memory map.
;   core.s - stack, memory, arithmetic.
;   interp.s - input, parse, find, execute, compile.

.globalzp L, H, W ; nes.s
.global debug, reset ; nes.s
.global page, cr, emit, key ; nes.s
.global push_a ; forth.s

; MACROS ----------------------------------------------------

.macro COMMA I ; insert a comma before final x or y.
    .local XY
    .define XY .right(1, {I})
    .if .xmatch({XY}, x) || .xmatch({XY}, y) ; N x, N y, (N) y
        .left(.tcount({I}) - 1, {I}), XY
    .elseif .xmatch({.right(2, {I})}, {x)}) ; (N x)
        .left(.tcount({I}) - 2, {I}), x)
    .else ; all other instructions/directives as-is:
        I
    .endif ; eg: COMMA lda $20 x   -> lda $20,x
.endmacro  ; eg: COMMA sta ($40) y -> sta ($40),y

; allows indexed address modes in a macro argument,
; working around the overloaded comma:

.macro _ I,J,K,L,M,N,O,P ; list of instructions.
    .ifnblank I J K L M N O P ; up to 8:
        COMMA I
        _ J,K,L,M,N,O,P
    .endif ; eg: _ pha, txa, pha, tya, pha
.endmacro  ; eg: _ lda $20 x, sta ($40) y, jmp foo

; mesen source view breaks but disassembly view works well: it
; keeps comments and labels. I prefer dense code; less scrolling
; means I can see more context, but it needs a style rule:

; *************************************************
; underscore rule: loads at start, branches at end.
; *************************************************

.macro ALIAS FLAGS, NAME, XT ; assemble NAMES rom entry.
    .pushseg         ; xt execution token = code address
    .segment "NAMES" ; nt name token = flags+len field address
    .byte FLAGS | .strlen(NAME), NAME, <XT, >XT
    .popseg
.endmacro

.macro DEF FLAGS, NAME, REST ; assemble NAME for next address.
    .local XT
    ALIAS FLAGS, NAME, XT
XT:
    REST
.endmacro ; eg: DEF "NOP", 0, nop: rts ; assembles to:
; .segment "NAMES"
;   .byte 3, "NOP", <nop, >nop
; .segment "CODE"
;   nop: rts
